import Foundation

// Swift port of shared/src/main/kotlin/golfai. Keep the two in step: tools/compare_results.py diffs their output.

public struct Settings {
    public var addressStillMs: Int64 = 250
    public var stillSpeed = 0.4
    public var minRise = 0.5
    public var topDropFraction = 0.15
    public var impactBand = 0.2
    public var reversalFraction = 0.6
    public var minBackswingMs: Int64 = 250
    public var maxBackswingMs: Int64 = 2500
    public var maxDownswingMs: Int64 = 700
    public var minDownSpeed = 2.5
    public var maxHipShift = 0.8
    public var maxGapMs: Int64 = 500
    public var speedWindowMs: Int64 = 200
    public var finishStillMs: Int64 = 300
    public var maxFinishHoldMs: Int64 = 1500
    public var maxFollowMs: Int64 = 2500
    public var prePadMs: Int64 = 250
    public var postPadMs: Int64 = 250
    public var faceOnShoulderSpan = 0.55
    public var downLineShoulderSpan = 0.35
    public var handOffset = 0.2
    public var idlePoseIntervalMs: Int64 = 200
    public var motionThreshold = 0.012
    public var detectionDelayMs: Int64 = 1000
    public var bufferMs: Int64 = 9000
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
    private enum State { case idle, backswing, downswing, follow }

    private let s: Settings
    private var state = State.idle
    private var last: PoseFrame?
    private var recent: [PoseFrame] = []
    private var stillSince: Int64 = -1
    private var addressMs: Int64 = 0
    private var addressY = 0.0, addressHipX = 0.0, addressHipY = 0.0, peakRise = 0.0
    private var topMs: Int64 = 0
    private var peakDownSpeed = 0.0
    private var impactMs: Int64 = 0
    private var followStillSince: Int64 = -1
    private var addressFrame: PoseFrame?
    private var topFrame: PoseFrame?
    private var armLevelUp: [Int64?] = [nil, nil]   // left, right
    private var armLevelDown: [Int64?] = [nil, nil]

    public init(_ settings: Settings = Settings()) { s = settings }

    public var active: Bool { state != .idle }

    public func onFrame(_ f: PoseFrame) -> DetectedSwing? {
        let previous = last
        last = f
        let torso = f.torso
        guard let prev = previous, f.tMs > prev.tMs, torso > 0 else { return nil }

        let gapMs = f.tMs - prev.tMs
        if gapMs > s.maxGapMs {
            if state == .follow {
                let swing = complete(prev.tMs, finishSeen: false)
                reset()
                return swing
            }
            reset()
            return nil
        }

        let dt = Double(gapMs) / 1000
        let isStill = handSpeed(f, torso) < s.stillSpeed

        switch state {
        case .idle: return idle(f, prev, isStill)
        case .backswing:
            noteArmLevel(prev, f, &armLevelUp, rising: true)
            return backswing(f, prev, isStill, torso, dt)
        case .downswing:
            noteArmLevel(prev, f, &armLevelDown, rising: false)
            return downswing(f, prev, torso, dt)
        case .follow: return follow(f, isStill)
        }
    }

    /// Call at the end of a session, so a swing still in its follow-through isn't lost.
    public func flush() -> DetectedSwing? {
        guard let end = last?.tMs, state == .follow else { return nil }
        let swing = complete(end, finishSeen: false)
        reset()
        return swing
    }

    private func handSpeed(_ f: PoseFrame, _ torso: Double) -> Double {
        recent.append(f)
        while recent.count > 2 && f.tMs - recent[1].tMs >= s.speedWindowMs { recent.removeFirst() }
        let from = recent[0]
        let seconds = Double(f.tMs - from.tMs) / 1000
        return seconds > 0 ? hypot(f.hands.x - from.hands.x, f.hands.y - from.hands.y) / torso / seconds : 0
    }

    private func idle(_ f: PoseFrame, _ prev: PoseFrame, _ isStill: Bool) -> DetectedSwing? {
        if isStill {
            if stillSince < 0 { stillSince = prev.tMs }
            return nil
        }
        if stillSince >= 0 && prev.tMs - stillSince >= s.addressStillMs {
            state = .backswing
            addressMs = prev.tMs
            addressY = prev.hands.y
            addressHipX = prev.hips.x
            addressHipY = prev.hips.y
            peakRise = 0
            topMs = f.tMs
            addressFrame = prev
            topFrame = f
            armLevelUp = [nil, nil]
            armLevelDown = [nil, nil]
        }
        stillSince = -1
        return nil
    }

    private func backswing(_ f: PoseFrame, _ prev: PoseFrame, _ isStill: Bool, _ torso: Double, _ dt: Double) -> DetectedSwing? {
        let rise = (addressY - f.hands.y) / torso
        if rise > peakRise {
            peakRise = rise
            topMs = f.tMs
            topFrame = f
        }
        let walked = hipShift(f, torso) > s.maxHipShift
        let tooSlow = f.tMs - addressMs > s.maxBackswingMs
        let settledLow = isStill && peakRise < s.minRise
        let fellBackLow = peakRise < s.minRise && rise <= 0 && f.tMs - addressMs > s.minBackswingMs
        if walked || tooSlow || settledLow || fellBackLow {
            restartFromStill(f, isStill)
            return nil
        }
        if peakRise >= s.minRise && rise <= peakRise * (1 - s.topDropFraction) {
            if topMs - addressMs < s.minBackswingMs {
                restartFromStill(f, isStill)
                return nil
            }
            state = .downswing
            peakDownSpeed = 0
            noteArmLevel(prev, f, &armLevelDown, rising: false)
            return downswing(f, prev, torso, dt)
        }
        return nil
    }

    private func downswing(_ f: PoseFrame, _ prev: PoseFrame, _ torso: Double, _ dt: Double) -> DetectedSwing? {
        peakDownSpeed = max(peakDownSpeed, (f.hands.y - prev.hands.y) / torso / dt)
        if f.tMs - topMs > s.maxDownswingMs || hipShift(f, torso) > s.maxHipShift {
            reset()
            return nil
        }
        let impactY = addressY - s.impactBand * torso
        if f.hands.y >= impactY {
            if peakDownSpeed < s.minDownSpeed {
                reset()
                return nil
            }
            let span = f.hands.y - prev.hands.y
            let fraction = span > 0 ? min(max((impactY - prev.hands.y) / span, 0), 1) : 1
            let crossingMs = Double(prev.tMs) + Double(f.tMs - prev.tMs) * fraction
            impactMs = Int64(crossingMs + s.impactBand / peakDownSpeed * 1000)
            followStillSince = -1
            state = .follow
            return nil
        }
        let prevRise = (addressY - prev.hands.y) / torso
        if f.hands.y < prev.hands.y && prevRise < peakRise * s.reversalFraction && peakDownSpeed >= s.minDownSpeed {
            let toAddressMs = max(prevRise, 0) / peakDownSpeed * 1000
            impactMs = min(prev.tMs + Int64(toAddressMs), f.tMs)
            followStillSince = -1
            state = .follow
        }
        return nil
    }

    private func follow(_ f: PoseFrame, _ isStill: Bool) -> DetectedSwing? {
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

    private func complete(_ finishMs: Int64, finishSeen: Bool) -> DetectedSwing {
        let riseScore = min(peakRise / 1.5, 1)
        let speedScore = min(peakDownSpeed / (2 * s.minDownSpeed), 1)
        let confidence = (finishSeen ? 1.0 : 0.7) * (0.5 + 0.25 * riseScore + 0.25 * speedScore)
        let look = classifyView(addressFrame, topFrame, s)
        let lead: Int? = look.handedness == "right" ? 0 : look.handedness == "left" ? 1 : nil
        return DetectedSwing(
            addressMs: addressMs, topMs: topMs, impactMs: impactMs, finishMs: finishMs,
            clipStartMs: max(0, addressMs - s.prePadMs), clipEndMs: finishMs + s.postPadMs,
            confidence: confidence,
            midBackswingMs: lead.flatMap { armLevelUp[$0] },
            midDownswingMs: lead.flatMap { armLevelDown[$0] },
            view: look.view, handedness: look.handedness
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

    private func restartFromStill(_ f: PoseFrame, _ isStill: Bool) {
        reset()
        if isStill { stillSince = f.tMs }
    }

    private func reset() {
        state = .idle
        stillSince = -1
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
    public init(swingId: Int, swing: DetectedSwing, clip: String? = nil) {
        self.swingId = swingId; self.swing = swing; self.clip = clip
    }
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
