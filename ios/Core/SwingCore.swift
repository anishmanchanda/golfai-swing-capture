import Foundation

// Swift port of shared/src/main/kotlin/golfai. Keep the two in step: tools/compare_results.py diffs their output.

public struct Settings {
    public var stillSpeed = 0.4
    public var minRise = 0.5
    public var riseWindowMs: Int64 = 1500
    public var wakeRise = 0.15
    public var settleBand = 0.1
    public var minUpright = 0.65
    public var topNearFraction = 0.85
    public var minTopFall = 0.3
    public var minAddressHeight = -1.0
    public var impactBand = 0.2
    public var reversalFraction = 0.6
    public var bandImpactLag = 0.33 // see Settings.kt
    public var reversalImpactLag = 0.57
    public var fullRateGapMs: Int64 = 33
    public var minBackswingMs: Int64 = 250
    public var maxBackswingMs: Int64 = 4000
    public var maxDownswingMs: Int64 = 700
    public var minDownSpeed = 2.5
    public var maxHipShift = 0.8
    public var maxGapMs: Int64 = 500
    public var speedWindowMs: Int64 = 200
    public var minFollowRise = 0.8
    public var followWaitMs: Int64 = 1200
    public var shortFinishTopRise = 0.95 // see Settings.kt
    public var relaxedRise = 0.3
    public var relaxedHoldMs: Int64 = 500
    public var gapMinRise = 1.0
    public var finishStillMs: Int64 = 300
    public var maxFinishHoldMs: Int64 = 1500
    public var maxFollowMs: Int64 = 2500
    public var prePadMs: Int64 = 750 // see Settings.kt
    public var postPadMs: Int64 = 250
    public var faceOnShoulderSpan = 0.55
    public var downLineShoulderSpan = 0.35
    public var handOffset = 0.2
    public var idlePoseIntervalMs: Int64 = 200
    public var motionThreshold = 0.012
    public var detectionDelayMs: Int64 = 1000
    public var bufferMs: Int64 = 11000
    public init() {}
}

public struct Pt {
    public var x: Double, y: Double
    public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
}

/// One frame of body points in pixels, with y pointing down.
public struct PoseFrame {
    public var tMs: Int64
    public var leftWrist, rightWrist, leftShoulder, rightShoulder, leftHip, rightHip: Pt

    public init(tMs: Int64, leftWrist: Pt, rightWrist: Pt, leftShoulder: Pt, rightShoulder: Pt, leftHip: Pt, rightHip: Pt) {
        self.tMs = tMs
        self.leftWrist = leftWrist; self.rightWrist = rightWrist
        self.leftShoulder = leftShoulder; self.rightShoulder = rightShoulder
        self.leftHip = leftHip; self.rightHip = rightHip
    }

    private func mid(_ a: Pt, _ b: Pt) -> Pt { Pt((a.x + b.x) / 2, (a.y + b.y) / 2) }
    var hands: Pt { mid(leftWrist, rightWrist) }
    var hips: Pt { mid(leftHip, rightHip) }
    /// Shoulders above hips as a share of the torso: about 1 standing, near 0 bent over.
    var upright: Double { torso > 0 ? (hips.y - mid(leftShoulder, rightShoulder).y) / torso : 0 }
    var torso: Double {
        let shoulders = mid(leftShoulder, rightShoulder)
        return hypot(shoulders.x - hips.x, shoulders.y - hips.y)
    }
}

public struct DetectedSwing {
    public var addressMs, topMs, impactMs, finishMs, clipStartMs, clipEndMs: Int64
    public var confidence: Double
    public var midBackswingMs, midDownswingMs: Int64?
    public var view, handedness: String?
    public var shortFinish = false
    public var tempo: Double? { impactMs > topMs ? Double(topMs - addressMs) / Double(impactMs - topMs) : nil }
}

func classifyView(_ address: PoseFrame?, _ top: PoseFrame?, _ s: Settings) -> (view: String?, handedness: String?) {
    guard let address, let top, address.torso > 0 else { return (nil, nil) }
    func handedness(_ offset: Double) -> String? {
        offset >= s.handOffset ? "right" : offset <= -s.handOffset ? "left" : nil
    }
    let span = abs(address.leftShoulder.x - address.rightShoulder.x) / address.torso
    if span >= s.faceOnShoulderSpan { return ("face_on", handedness(-(top.hands.x - top.hips.x) / top.torso)) }
    if span <= s.downLineShoulderSpan { return ("down_the_line", handedness((address.hands.x - address.hips.x) / address.torso)) }
    return (nil, nil)
}

public final class SwingDetector {
    private enum State { case seek, backswing, downswing, follow }
    private struct Low { let frame: PoseFrame; let height: Double }

    private let s: Settings
    private var state = State.seek
    private var last: PoseFrame?
    private var lastHeight = 0.0
    private var recent: [PoseFrame] = []
    private var torsos: [Double] = []
    private var lows: [Low] = []
    private var rising = false
    private var addressMs: Int64 = 0
    private var addressHeight = 0.0, addressHipX = 0.0, addressHipY = 0.0, peakRise = 0.0
    private var topMs: Int64 = 0
    private var nearTopMs: Int64 = 0
    private var peakDownSpeed = 0.0
    private var impactMs: Int64 = 0
    private var reportedImpactMs: Int64 = 0
    private var followRisen = false
    private var followStillSince: Int64 = -1
    private var relaxedSince: Int64 = -1
    private var addressFrame: PoseFrame?
    private var topFrame: PoseFrame?
    private var armLevelUp: [Int64?] = [nil, nil]   // left, right
    private var armLevelDown: [Int64?] = [nil, nil]

    public init(_ settings: Settings = Settings()) { s = settings }

    public var active: Bool { state != .seek || rising }

    /// For the app's phase strip only: reads the state, changes nothing. "idle", "backswing", "downswing" or "follow".
    public var phase: String {
        switch state { case .seek: return "idle"; case .backswing: return "backswing"; case .downswing: return "downswing"; case .follow: return "follow" }
    }

    public func onFrame(_ f: PoseFrame) -> DetectedSwing? {
        let previous = last
        if let previous, f.tMs <= previous.tMs { return nil }
        guard f.torso > 0 else { return nil }
        last = f
        let torso = smoothTorso(f.torso)
        let height = (f.hips.y - f.hands.y) / torso
        let prevHeight = lastHeight
        lastHeight = height
        guard let prev = previous else { return nil }

        let gapMs = f.tMs - prev.tMs
        if gapMs > s.maxGapMs {
            let swing = state == .follow && (followRisen || peakRise >= s.gapMinRise) ? complete(prev.tMs, finishSeen: false) : nil
            reset()
            return swing
        }

        let isStill = handSpeed(f, torso) < s.stillSpeed
        let dt = Double(gapMs) / 1000
        switch state {
        case .seek:
            seek(f, prev, height, torso)
            return nil
        case .backswing:
            noteArmLevel(prev, f, &armLevelUp, rising: true)
            backswing(f, prev, height, prevHeight, torso, dt)
            return nil
        case .downswing:
            noteArmLevel(prev, f, &armLevelDown, rising: false)
            downswing(f, prev, height, prevHeight, torso, dt)
            return nil
        case .follow:
            return follow(f, height, isStill)
        }
    }

    /// Call at the end of a session, so a swing still in its follow-through isn't lost.
    public func flush() -> DetectedSwing? {
        guard let end = last?.tMs, state == .follow, followRisen || peakRise >= s.gapMinRise else { return nil }
        return finish(end, seen: false)
    }

    private func smoothTorso(_ torso: Double) -> Double {
        torsos.append(torso)
        if torsos.count > 9 { torsos.removeFirst() }
        return torsos.sorted()[torsos.count / 2]
    }

    private func handSpeed(_ f: PoseFrame, _ torso: Double) -> Double {
        recent.append(f)
        while recent.count > 2 && f.tMs - recent[1].tMs >= s.speedWindowMs { recent.removeFirst() }
        let from = recent[0]
        let seconds = Double(f.tMs - from.tMs) / 1000
        return seconds > 0 ? hypot(f.hands.x - from.hands.x, f.hands.y - from.hands.y) / torso / seconds : 0
    }

    private func seek(_ f: PoseFrame, _ prev: PoseFrame, _ height: Double, _ torso: Double) {
        lows.append(Low(frame: f, height: height))
        while f.tMs - lows[0].frame.tMs > s.riseWindowMs { lows.removeFirst() }
        let lowest = lows.map(\.height).min()!
        rising = height - lowest >= s.wakeRise
        if height - lowest < s.minRise { return }
        let base = lows.last { $0.height <= lowest + s.settleBand }!
        if base.height < s.minAddressHeight || base.frame.upright < s.minUpright { return }

        addressFrame = base.frame
        addressMs = base.frame.tMs
        addressHeight = base.height
        addressHipX = base.frame.hips.x
        addressHipY = base.frame.hips.y
        peakRise = height - addressHeight
        topMs = f.tMs
        nearTopMs = f.tMs
        topFrame = f
        armLevelUp = [nil, nil]
        armLevelDown = [nil, nil]
        noteArmLevel(prev, f, &armLevelUp, rising: true)
        if hipShift(f, torso) > s.maxHipShift { reset() } else { state = .backswing }
    }

    private func backswing(_ f: PoseFrame, _ prev: PoseFrame, _ height: Double, _ prevHeight: Double, _ torso: Double, _ dt: Double) {
        let rise = height - addressHeight
        if rise > peakRise {
            peakRise = rise
            topMs = f.tMs
            topFrame = f
        }
        let nearTop = rise >= peakRise * s.topNearFraction || peakRise - rise < s.minTopFall
        if nearTop { nearTopMs = f.tMs }
        if hipShift(f, torso) > s.maxHipShift || f.tMs - addressMs > s.maxBackswingMs {
            reset()
            return
        }
        if peakRise >= s.minRise && !nearTop {
            if topMs - addressMs < s.minBackswingMs && nearTopMs - addressMs < s.minBackswingMs {
                reset()
                return
            }
            state = .downswing
            peakDownSpeed = 0
            noteArmLevel(prev, f, &armLevelDown, rising: false)
            downswing(f, prev, height, prevHeight, torso, dt)
        }
    }

    private func downswing(_ f: PoseFrame, _ prev: PoseFrame, _ height: Double, _ prevHeight: Double, _ torso: Double, _ dt: Double) {
        peakDownSpeed = max(peakDownSpeed, (prevHeight - height) / dt)
        if f.tMs - nearTopMs > s.maxDownswingMs || hipShift(f, torso) > s.maxHipShift {
            reset()
            return
        }
        let impactHeight = addressHeight + s.impactBand
        let reachedBand = height <= impactHeight
        let prevRise = prevHeight - addressHeight
        let reversed = height > prevHeight && prevRise < peakRise * s.reversalFraction
        if !reachedBand && !reversed { return }
        if peakDownSpeed < s.minDownSpeed {
            reset()
            return
        }
        if reachedBand {
            let span = prevHeight - height
            let fraction = span > 0 ? min(max((prevHeight - impactHeight) / span, 0), 1) : 1
            impactMs = Int64(Double(prev.tMs) + Double(f.tMs - prev.tMs) * fraction + s.impactBand / peakDownSpeed * 1000)
        } else {
            impactMs = min(prev.tMs + Int64(max(prevRise, 0) / peakDownSpeed * 1000), f.tMs)
        }
        // See SwingDetector.kt: only the reported time moves, so detection is unchanged.
        let lag = reachedBand ? s.bandImpactLag : s.reversalImpactLag
        reportedImpactMs = impactMs - Int64(lag * Double(max(f.tMs - prev.tMs - s.fullRateGapMs, 0)))
        followRisen = false
        followStillSince = -1
        relaxedSince = -1
        state = .follow
    }

    private func follow(_ f: PoseFrame, _ height: Double, _ isStill: Bool) -> DetectedSwing? {
        let rise = height - addressHeight
        if !followRisen {
            if rise >= s.minFollowRise {
                followRisen = true
            } else if f.tMs - impactMs > s.followWaitMs {
                // A full backswing with a short finish is a swing (GolfAI); a waggle or a bend never gets this high.
                let swing = peakRise >= s.shortFinishTopRise ? complete(f.tMs, finishSeen: false, shortFinish: true) : nil
                reset()
                return swing
            }
            return nil
        }
        if rise <= s.relaxedRise {
            if relaxedSince < 0 { relaxedSince = f.tMs }
            if f.tMs - relaxedSince >= s.relaxedHoldMs { return finish(relaxedSince, seen: true) }
        } else {
            relaxedSince = -1
        }
        if isStill {
            if followStillSince < 0 { followStillSince = f.tMs }
            if f.tMs - followStillSince >= s.maxFinishHoldMs { return finish(f.tMs, seen: true) }
            return nil
        }
        if followStillSince >= 0 && f.tMs - followStillSince >= s.finishStillMs { return finish(f.tMs, seen: true) }
        followStillSince = -1
        if f.tMs - impactMs > s.maxFollowMs { return finish(f.tMs, seen: false) }
        return nil
    }

    private func finish(_ tMs: Int64, seen: Bool) -> DetectedSwing {
        let swing = complete(tMs, finishSeen: seen)
        reset()
        return swing
    }

    private func complete(_ finishMs: Int64, finishSeen: Bool, shortFinish: Bool = false) -> DetectedSwing {
        let riseScore = min(peakRise / 1.5, 1)
        let speedScore = min(peakDownSpeed / (2 * s.minDownSpeed), 1)
        let pathScore = shortFinish ? 0.5 : finishSeen ? 1.0 : 0.7
        let confidence = pathScore * (0.5 + 0.25 * riseScore + 0.25 * speedScore)
        let look = classifyView(addressFrame, topFrame, s)
        let lead: Int? = look.handedness == "right" ? 0 : look.handedness == "left" ? 1 : nil
        return DetectedSwing(
            addressMs: addressMs, topMs: topMs, impactMs: reportedImpactMs, finishMs: finishMs,
            clipStartMs: max(0, addressMs - s.prePadMs), clipEndMs: finishMs + s.postPadMs,
            confidence: confidence,
            midBackswingMs: lead.flatMap { armLevelUp[$0] },
            midDownswingMs: lead.flatMap { armLevelDown[$0] },
            view: look.view, handedness: look.handedness, shortFinish: shortFinish
        )
    }

    private func noteArmLevel(_ prev: PoseFrame, _ f: PoseFrame, _ into: inout [Int64?], rising: Bool) {
        func check(_ side: Int, _ prevWrist: Pt, _ prevShoulder: Pt, _ wrist: Pt, _ shoulder: Pt) {
            guard into[side] == nil else { return }
            let before = prevWrist.y - prevShoulder.y // positive means the wrist is below the shoulder
            let after = wrist.y - shoulder.y
            if rising ? (before > 0 && after <= 0) : (before < 0 && after >= 0) {
                into[side] = prev.tMs + Int64(Double(f.tMs - prev.tMs) * before / (before - after))
            }
        }
        check(0, prev.leftWrist, prev.leftShoulder, f.leftWrist, f.leftShoulder)
        check(1, prev.rightWrist, prev.rightShoulder, f.rightWrist, f.rightShoulder)
    }

    private func hipShift(_ f: PoseFrame, _ torso: Double) -> Double {
        max(abs(f.hips.x - addressHipX), abs(f.hips.y - addressHipY)) / torso
    }

    /// Forget any swing in progress, after a pause: the rule must see a fresh still address.
    public func restart() { reset() }

    private func reset() {
        state = .seek
        lows.removeAll()
        rising = false
    }
}

/// Share of brightness that changed between two small greyscale frames, from 0 to 1.
public final class MotionGate {
    private var previous: [UInt8]?
    public init() {}

    public func update(_ luma: [UInt8]) -> Double {
        defer { previous = luma }
        guard let before = previous, before.count == luma.count, !luma.isEmpty else { return 1 }
        var total = 0
        for i in luma.indices { total += abs(Int(luma[i]) - Int(before[i])) }
        return Double(total) / (Double(luma.count) * 255)
    }
}

/// Full-rate pose during movement or a swing, low-rate otherwise. Never off: the rule must see the still address.
public final class PoseScheduler {
    private let s: Settings
    private var lastRunMs = Int64.min / 2
    public init(_ settings: Settings = Settings()) { s = settings }

    public func shouldRun(tMs: Int64, motion: Double, swingActive: Bool) -> Bool {
        let due = swingActive || motion >= s.motionThreshold || tMs - lastRunMs >= s.idlePoseIntervalMs
        if due { lastRunMs = tMs }
        return due
    }
}

/// Keeps the last stretch of encoded video in memory. Clips can only start on a keyframe,
/// so the oldest sample held is always a keyframe at or before the start of the window.
public struct RollingBuffer<Sample> {
    public struct Entry {
        public let ptsUs: Int64, isKey: Bool, bytes: Int, sample: Sample
        public init(ptsUs: Int64, isKey: Bool, bytes: Int, sample: Sample) {
            self.ptsUs = ptsUs; self.isKey = isKey; self.bytes = bytes; self.sample = sample
        }
    }

    private let windowUs: Int64
    private var entries: [Entry] = []
    public private(set) var bytes = 0

    public init(windowUs: Int64) { self.windowUs = windowUs }

    public mutating func add(_ entry: Entry) {
        if entries.isEmpty && !entry.isKey { return } // nothing is decodable until a keyframe
        entries.append(entry)
        bytes += entry.bytes
        let cutoff = entry.ptsUs - windowUs
        while let next = entries.dropFirst().firstIndex(where: { $0.isKey }), entries[next].ptsUs <= cutoff {
            bytes -= entries[..<next].reduce(0) { $0 + $1.bytes }
            entries.removeFirst(next)
        }
    }

    /// Samples from the last keyframe at or before startUs; the clip may start early, never late.
    /// nil if that moment has already left the buffer, so a late clip can't pass unnoticed.
    public func from(_ startUs: Int64, to endUs: Int64 = .max) -> [Entry]? {
        guard let start = entries.lastIndex(where: { $0.isKey && $0.ptsUs <= startUs }) else { return nil }
        return entries[start...].filter { $0.ptsUs <= endUs }
    }
}

public struct DeviceReport {
    public var model: String
    public var fpsProcessed, batteryUsedPct, uploadedMb, fullVideoMb: Double?
    public init(model: String, fpsProcessed: Double? = nil, batteryUsedPct: Double? = nil, uploadedMb: Double? = nil, fullVideoMb: Double? = nil) {
        self.model = model; self.fpsProcessed = fpsProcessed; self.batteryUsedPct = batteryUsedPct
        self.uploadedMb = uploadedMb; self.fullVideoMb = fullVideoMb
    }
}

public struct SwingResult {
    public var swingId: Int
    public var swing: DetectedSwing
    public var clip: String?
    public var net: NetEvents? // experimental: SwingNet on the saved clip
    public init(swingId: Int, swing: DetectedSwing, clip: String? = nil) {
        self.swingId = swingId; self.swing = swing; self.clip = clip
    }
}

/// The 8 events from the rule's anchors; same table as EVENTS in ResultFile.kt.
public struct EventRule {
    public let name: String, anchor: (DetectedSwing) -> Int64, offsetMs: Int64, confidence: Double, method: String
}

public let eventRules: [EventRule] = [
    EventRule(name: "address", anchor: { $0.addressMs }, offsetMs: -266, confidence: 0.29, method: "rule address - 266 ms"),
    EventRule(name: "toe_up", anchor: { $0.addressMs }, offsetMs: 167, confidence: 0.43, method: "rule address + 167 ms"),
    EventRule(name: "mid_backswing", anchor: { $0.topMs }, offsetMs: -240, confidence: 0.58, method: "rule top - 240 ms"),
    EventRule(name: "top", anchor: { $0.topMs }, offsetMs: 0, confidence: 0.75, method: "rule top (hands highest)"),
    EventRule(name: "mid_downswing", anchor: { $0.impactMs }, offsetMs: -66, confidence: 0.75, method: "rule impact - 66 ms"),
    EventRule(name: "impact", anchor: { $0.impactMs }, offsetMs: 33, confidence: 0.63, method: "rule impact + 33 ms"),
    EventRule(name: "mid_follow_through", anchor: { $0.impactMs }, offsetMs: 114, confidence: 0.32, method: "rule impact + 114 ms"),
    EventRule(name: "finish", anchor: { $0.impactMs }, offsetMs: 674, confidence: 0.48, method: "rule impact + 674 ms"),
]

/// The 8 times kept in order and inside the clip (same as Kotlin's orderedEventTimes). The rule's own top (index 3) stays put.
public func orderedEventTimes(_ raw: [Int64], clipStartMs: Int64, clipEndMs: Int64) -> [Int64] {
    var t = raw
    for i in stride(from: 2, through: 0, by: -1) { t[i] = min(t[i], t[i + 1]) }
    for i in 4..<t.count { t[i] = max(t[i], t[i - 1]) }
    return t.map { min(max($0, clipStartMs), clipEndMs) }
}

/// The brief's result file. Anything unknown is left out, as the brief requires.
public struct SessionResult {
    public var video: String
    public var fps: Double?
    public var durationMs: Int64?
    public var device: DeviceReport?
    public var swings: [SwingResult]

    public init(video: String, fps: Double? = nil, durationMs: Int64? = nil, device: DeviceReport? = nil, swings: [SwingResult] = []) {
        self.video = video; self.fps = fps; self.durationMs = durationMs; self.device = device; self.swings = swings
    }

    public func toJson() throws -> Data {
        var out: [String: Any] = ["video": video, "swings": swings.map(swingJson)]
        out["fps"] = fps
        out["duration_ms"] = durationMs
        if let device {
            var d: [String: Any] = ["model": device.model]
            d["fps_processed"] = device.fpsProcessed
            d["battery_used_pct"] = device.batteryUsedPct
            d["uploaded_mb"] = device.uploadedMb
            d["full_video_mb"] = device.fullVideoMb
            out["device"] = d
        }
        return try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    }

    /// The curveball's manifest; see toSwingsJson in ResultFile.kt. Keep the two in step.
    public func toSwingsJson(frameOf: (Int64) -> Int64?) throws -> Data {
        let noFrames = "frame times weren't available for this run (a replay of cached pose); t_ms is exact"
        func value(_ v: Any?) -> Any { v ?? NSNull() }
        var out: [String: Any] = [
            "video_id": (video as NSString).deletingPathExtension, "source_video": video,
            "time_base": "t_ms is milliseconds from the first frame of the source video, also for trimmed clips; frame is the zero-based index of the decoded frame nearest that time",
            "fps": value(fps), "duration_ms": value(durationMs),
            "calibration": [
                "swing_confidence": "a 0-1 score from backswing height, downswing speed and how the swing ended; not a calibrated probability",
                "event_confidence": "share of swings whose event fell within 2 frames of one person's mark: 56 held-out swings, 4 videos, iPad pose (results/swingnet_ft/rule_event_times.md); the same for every swing; finish is optimistic",
            ],
            "x_device": NSNull(),
        ]
        if fps == nil { out["fps_reason"] = "no video frames were recorded" }
        if durationMs == nil { out["duration_ms_reason"] = "no video frames were recorded" }
        if let device {
            var d: [String: Any] = ["model": device.model]
            d["fps_processed"] = device.fpsProcessed
            d["battery_used_pct"] = device.batteryUsedPct
            d["full_video_mb"] = device.fullVideoMb
            out["x_device"] = d
        }
        out["swings"] = swings.map { r -> [String: Any] in
            let s = r.swing
            var o: [String: Any] = [
                "swing_id": String(format: "swing_%03d", r.swingId), "order": r.swingId,
                "start_ms": s.clipStartMs, "end_ms": s.clipEndMs,
                "start_frame": value(frameOf(s.clipStartMs)), "end_frame": value(frameOf(s.clipEndMs)),
                "confidence": s.confidence,
                "classification": "unknown",
                "classification_reason": "shot or practice needs ball contact, which body pose can't see",
                "clip_path": value(r.clip), "camera_view": value(s.view), "handedness": value(s.handedness),
                "review": ["status": "unreviewed", "by": NSNull(), "note": "a person's accept or reject goes here; it never changes the AI fields"],
                "x_tempo": value(s.tempo), "x_short_finish": s.shortFinish,
            ]
            if frameOf(s.clipStartMs) == nil { o["frames_reason"] = noFrames }
            if r.clip == nil { o["clip_path_reason"] = "clip not saved: its start had left the buffer, or writing it failed" }
            if s.view == nil { o["camera_view_reason"] = "shoulder width at address was between face-on and down-the-line" }
            if s.handedness == nil { o["handedness_reason"] = "the hands were too close to the body's midline to tell" }
            var events: [String: Any] = [:]
            let raw = eventRules.map { $0.anchor(s) + $0.offsetMs }
            let times = orderedEventTimes(raw, clipStartMs: s.clipStartMs, clipEndMs: s.clipEndMs)
            for (i, e) in eventRules.enumerated() {
                let t = times[i]
                let moved = t != raw[i]
                var ev: [String: Any] = ["t_ms": t, "frame": value(frameOf(t)), "confidence": e.confidence,
                                         "status": e.offsetMs == 0 && !moved ? "detected" : "estimated",
                                         "x_method": moved ? e.method + "; moved to keep the 8 events in order and inside the clip" : e.method]
                if moved { ev["x_moved"] = true }
                if frameOf(t) == nil { ev["frame_reason"] = noFrames }
                events[e.name] = ev
            }
            o["events"] = events
            if let n = r.net {
                var x: [String: Any] = [
                    "note": "experimental: SwingNet v6 on the saved clip, on the device (CC BY-NC 4.0); the events above are still the rule's",
                    "events_ms": NSNull(), "error": value(n.error),
                    "frames": n.frames, "decode_ms": n.decodeMs, "cnn_ms": n.cnnMs, "seq_ms": n.seqMs,
                ]
                if let t = n.eventsMs { x["events_ms"] = Dictionary(uniqueKeysWithValues: zip(eventRules.map(\.name), t)) }
                o["x_swingnet"] = x
            }
            return o
        }
        return try JSONSerialization.data(withJSONObject: out, options: [.sortedKeys])
    }

    private func swingJson(_ r: SwingResult) -> [String: Any] {
        var events: [String: Any] = ["address": r.swing.addressMs, "top": r.swing.topMs, "impact": r.swing.impactMs, "finish": r.swing.finishMs]
        events["mid_backswing"] = r.swing.midBackswingMs
        events["mid_downswing"] = r.swing.midDownswingMs
        var out: [String: Any] = [
            "swing_id": r.swingId, "start_ms": r.swing.clipStartMs, "end_ms": r.swing.clipEndMs,
            "confidence": r.swing.confidence, "events_ms": events,
        ]
        out["clip"] = r.clip
        out["view"] = r.swing.view
        out["handedness"] = r.swing.handedness
        out["tempo"] = r.swing.tempo
        return out
    }
}
