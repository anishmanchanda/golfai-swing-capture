import AVFoundation
import UIKit
import VideoToolbox

/// One recording. Every frame goes to the encoder; pose takes the newest frame whenever it's free,
/// as a live camera would, so a slow phone loses pose frames and that loss shows in the numbers.
final class Pipeline {
    let id: String
    let dir: URL
    private let clipsDir: URL
    private let videoName: String
    private let settings = Settings()
    private let logPose: Bool

    private let lock = NSLock()
    private var buffer: RollingBuffer<CMSampleBuffer>
    private var waiting: [(swing: DetectedSwing, test: Bool)] = []
    private var results: [SwingResult] = []
    private var encoder: VTCompressionSession?
    private var firstPtsUs: Int64?
    private var newestPtsUs: Int64 = 0
    private var poseBusy = false
    private var swingCount = 0, testClips = 0
    private var finished = false
    private var frameMs: [Int64] = [] // every frame's time, for real frame numbers in swings.json
    private var currentPhase = "idle"
    // Pause: frames are ignored while paused. A clip still waiting for its last frames finishes before the pause starts.
    private var paused = false
    private var pausePending: (() -> Void)?
    private var resumeMs: Int64 = 0        // clips never start before the last resume (the first frame after it is a keyframe)
    private var resumeNext = false
    private var pausedUs: Int64 = 0        // time spent paused, left out of the filmed time and frame rates
    private var pausedAtUs: Int64?

    /// For the UI: called on the main queue after each swing clip is saved (number, file, tempo).
    var onSwingSaved: ((Int, URL, Double?) -> Void)?
    /// The swing rule's phase, for the UI's phase strip. Read only.
    var phase: String { lock.lock(); defer { lock.unlock() }; return currentPhase }
    /// For the end card: seconds filmed, swings saved, their tempos, the full video's size in MB.
    var summary: (seconds: Double, swings: Int, tempos: [Double], fullMb: Double) {
        lock.lock(); defer { lock.unlock() }
        let saved = results.filter { $0.clip != nil }
        return (Double(newestPtsUs - (firstPtsUs ?? newestPtsUs) - pausedUs) / 1e6, saved.count, saved.compactMap { $0.swing.tempo }, Double(totalBytes) / 1e6)
    }

    private(set) var framesSeen = 0, framesDropped = 0, framesAnalysed = 0, poseRuns = 0, lostClips = 0, totalBytes = 0
    private var poseNs: UInt64 = 0
    private var startBattery: Double?
    var batteryPct: Double? { didSet { if startBattery == nil { startBattery = batteryPct } } }

    private let poseQueue = DispatchQueue(label: "pose", qos: .userInitiated)
    private let writer = DispatchQueue(label: "clip-writer")
    // Experimental SwingNet step: nil unless the app was built with ios/Models. Its own queue, so a slow clip never holds up saving the next.
    private let net = SwingNetRunner(modelsDir: Bundle.main.bundleURL.appendingPathComponent("Models"))
    private let netQueue = DispatchQueue(label: "swingnet", qos: .utility)
    private var poses: [(t: Int64, x: Double, y: Double, torso: Double)] = [] // recent hips and torso, in units of the frame's width
    private let pose: VisionPose
    private let gate = MotionGate()
    private let scheduler: PoseScheduler
    private let detector: SwingDetector
    private var poseLog: FileHandle?
    private var telemetry: DispatchSourceTimer?
    private let telemetryFile: URL
    private let startedAt = Date()

    init(id: String, videoName: String, logPose: Bool, area: CGRect) throws {
        pose = VisionPose(area: area)
        self.id = id
        self.videoName = videoName
        self.logPose = logPose
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
        dir = documents.appendingPathComponent("sessions/\(id)")
        clipsDir = dir.appendingPathComponent("clips")
        try FileManager.default.createDirectory(at: clipsDir, withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: dir.appendingPathComponent("DONE"))
        buffer = RollingBuffer(windowUs: settings.bufferMs * 1000)
        scheduler = PoseScheduler(settings)
        detector = SwingDetector(settings)
        telemetryFile = dir.appendingPathComponent("telemetry.csv")
        try Data("elapsed_s,battery_pct,thermal_state,frames_seen,frames_analysed,pose_runs,frames_dropped,clips,lost_clips,buffer_mb,pose_ms\n".utf8).write(to: telemetryFile)
        if logPose {
            let file = dir.appendingPathComponent("landmarks.csv")
            try Data("# video=\(videoName)\nt_ms,lwx,lwy,rwx,rwy,lsx,lsy,rsx,rsy,lhx,lhy,rhx,rhy\n".utf8).write(to: file)
            poseLog = try FileHandle(forWritingTo: file)
            _ = try poseLog?.seekToEnd()
        }
        let timer = DispatchSource.makeTimerSource(queue: writer)
        timer.schedule(deadline: .now() + 30, repeating: 30)
        timer.setEventHandler { [weak self] in
            self?.logTelemetry()
            self?.writeResult()
        }
        timer.resume()
        telemetry = timer
    }

    // MARK: Frames

    /// Called for every video frame, on the source's thread.
    func feed(_ pixels: CVPixelBuffer, pts: CMTime) {
        let ptsUs = Int64(pts.seconds * 1_000_000)
        lock.lock()
        if finished || paused { lock.unlock(); return }
        if firstPtsUs == nil { firstPtsUs = ptsUs }
        let keyframe = resumeNext
        if resumeNext {
            resumeNext = false
            resumeMs = (ptsUs - firstPtsUs!) / 1000
            if let at = pausedAtUs { pausedUs += max(0, ptsUs - at); pausedAtUs = nil }
        }
        frameMs.append((ptsUs - firstPtsUs!) / 1000)
        framesSeen += 1
        let takePose = !poseBusy
        if takePose { poseBusy = true } else { framesDropped += 1 }
        lock.unlock()

        encode(pixels, pts: pts, keyframe: keyframe)
        guard takePose else { return }
        poseQueue.async { [self] in
            analyse(pixels, ptsUs: ptsUs)
            lock.lock(); poseBusy = false; lock.unlock()
        }
    }

    /// First use of Vision after install took about 10 s on the iPad. Blocks until the model is loaded.
    func warmUp() { poseQueue.sync { pose.warmUp() } }

    func noteDroppedByCamera() { lock.lock(); framesDropped += 1; lock.unlock() }

    private func encode(_ pixels: CVPixelBuffer, pts: CMTime, keyframe: Bool = false) {
        if encoder == nil { encoder = makeEncoder(CVPixelBufferGetWidth(pixels), CVPixelBufferGetHeight(pixels)) }
        guard let encoder else { return }
        let props = keyframe ? [kVTEncodeFrameOptionKey_ForceKeyFrame: kCFBooleanTrue] as CFDictionary : nil
        VTCompressionSessionEncodeFrame(encoder, imageBuffer: pixels, presentationTimeStamp: pts, duration: .invalid,
                                        frameProperties: props, infoFlagsOut: nil) { [weak self] status, _, sample in
            if status == noErr, let sample { self?.onEncoded(sample) }
        }
    }

    private func makeEncoder(_ width: Int, _ height: Int) -> VTCompressionSession? {
        var made: VTCompressionSession?
        guard VTCompressionSessionCreate(allocator: nil, width: Int32(width), height: Int32(height),
                                         codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
                                         imageBufferAttributes: nil, compressedDataAllocator: nil,
                                         outputCallback: nil, refcon: nil, compressionSessionOut: &made) == noErr,
              let made else { return nil }
        VTSessionSetProperty(made, key: kVTCompressionPropertyKey_RealTime, value: kCFBooleanTrue)
        VTSessionSetProperty(made, key: kVTCompressionPropertyKey_ProfileLevel, value: kVTProfileLevel_H264_High_AutoLevel)
        VTSessionSetProperty(made, key: kVTCompressionPropertyKey_AllowFrameReordering, value: kCFBooleanFalse) // clips cut cleanly
        VTSessionSetProperty(made, key: kVTCompressionPropertyKey_AverageBitRate, value: 10_000_000 as CFNumber)
        VTSessionSetProperty(made, key: kVTCompressionPropertyKey_MaxKeyFrameIntervalDuration, value: 1 as CFNumber)
        VTSessionSetProperty(made, key: kVTCompressionPropertyKey_ExpectedFrameRate, value: 30 as CFNumber)
        VTCompressionSessionPrepareToEncodeFrames(made)
        return made
    }

    private func onEncoded(_ sample: CMSampleBuffer) {
        let ptsUs = Int64(CMSampleBufferGetPresentationTimeStamp(sample).seconds * 1_000_000)
        let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: false) as? [[CFString: Any]]
        let isKey = !(attachments?.first?[kCMSampleAttachmentKey_NotSync] as? Bool ?? false)
        let size = CMSampleBufferGetTotalSampleSize(sample)
        lock.lock()
        buffer.add(.init(ptsUs: ptsUs, isKey: isKey, bytes: size, sample: sample))
        newestPtsUs = max(newestPtsUs, ptsUs)
        totalBytes += size
        let newestMs = (newestPtsUs - (firstPtsUs ?? ptsUs)) / 1000
        let ready = waiting.filter { $0.swing.clipEndMs <= newestMs }
        waiting.removeAll { $0.swing.clipEndMs <= newestMs }
        let pauseNow = pausePending != nil && waiting.isEmpty ? pausePending : nil
        if pauseNow != nil { beginPause() }
        lock.unlock()
        for item in ready { writer.async { self.writeClip(item.swing, test: item.test) } }
        if let pauseNow { pauseDone(pauseNow) }
    }

    // MARK: Pause

    /// Stops taking frames once any clip still waiting for frames is complete, writes swings.json,
    /// then calls `then` on the main queue. The session's clips can be viewed while paused.
    func pause(then: @escaping () -> Void) {
        lock.lock()
        guard !paused, !finished else { lock.unlock(); DispatchQueue.main.async(execute: then); return }
        if waiting.isEmpty {
            beginPause()
            lock.unlock()
            pauseDone(then)
        } else {
            pausePending = then
            lock.unlock()
        }
    }

    /// Takes frames again. The swing rule starts fresh, and no clip reaches back before this moment.
    func resume() {
        poseQueue.async { [self] in
            detector.restart()
            lock.lock()
            currentPhase = detector.phase
            paused = false
            resumeNext = true
            lock.unlock()
        }
    }

    var isPaused: Bool { lock.lock(); defer { lock.unlock() }; return paused || pausePending != nil }

    private func beginPause() { // call with the lock held
        paused = true
        pausePending = nil
        pausedAtUs = newestPtsUs
    }

    private func pauseDone(_ then: @escaping () -> Void) {
        writer.async { // after any clip queued before it
            self.writeResult()
            DispatchQueue.main.async(execute: then)
        }
    }

    // MARK: Pose

    private func analyse(_ pixels: CVPixelBuffer, ptsUs: Int64) {
        lock.lock()
        let t = (ptsUs - (firstPtsUs ?? ptsUs)) / 1000
        framesAnalysed += 1
        lock.unlock()
        guard scheduler.shouldRun(tMs: t, motion: gate.update(smallLuma(pixels)), swingActive: detector.active) else { return }

        let started = DispatchTime.now().uptimeNanoseconds
        let frame = try? pose.frame(pixels, tMs: t)
        let spent = DispatchTime.now().uptimeNanoseconds - started
        lock.lock()
        poseNs += spent
        poseRuns += 1
        lock.unlock()
        guard let frame else { return }
        if net != nil {
            let w = Double(CVPixelBufferGetWidth(pixels))
            lock.lock()
            poses.append((t, frame.hips.x / w, frame.hips.y / w, frame.torso / w))
            if let first = poses.first, first.t < t - 60_000 { poses.removeAll { $0.t < t - 30_000 } }
            lock.unlock()
        }
        if let log = poseLog {
            // The old FileHandle.write raises an exception that ends the app (iPad, pro27, 10:40). The log is for checking only: lose it, keep filming.
            do { try log.write(contentsOf: Data((frame.csvRow + "\n").utf8)) } catch {
                poseLog = nil
                noteError("landmarks.csv at \(t) ms: \(error)")
            }
        }
        if let swing = detector.onFrame(frame) { addSwing(swing) }
        let now = detector.phase
        lock.lock(); currentPhase = now; lock.unlock()
    }

    /// A 64x36 greyscale sample of the frame for the motion check.
    private func smallLuma(_ pixels: CVPixelBuffer) -> [UInt8] {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddressOfPlane(pixels, 0)?.assumingMemoryBound(to: UInt8.self) else { return [] }
        let stride = CVPixelBufferGetBytesPerRowOfPlane(pixels, 0)
        let width = CVPixelBufferGetWidthOfPlane(pixels, 0), height = CVPixelBufferGetHeightOfPlane(pixels, 0)
        var out = [UInt8](repeating: 0, count: 64 * 36)
        for row in 0..<36 {
            for col in 0..<64 { out[row * 64 + col] = base[(row * height / 36) * stride + col * width / 64] }
        }
        return out
    }

    private func addSwing(_ swing: DetectedSwing) {
        lock.lock(); waiting.append((swing, false)); lock.unlock()
    }

    // MARK: Clips

    /// The buffer test: saves the last 3 seconds on demand. Kept out of the results.
    func saveTestClip() {
        lock.lock()
        let now = (newestPtsUs - (firstPtsUs ?? newestPtsUs)) / 1000
        let start = max(now - 3000, 0)
        waiting.append((DetectedSwing(addressMs: start, topMs: start, impactMs: start, finishMs: now,
                                      clipStartMs: start, clipEndMs: now, confidence: 0), true))
        lock.unlock()
    }

    private func writeClip(_ swing: DetectedSwing, test: Bool) {
        lock.lock()
        let base = firstPtsUs ?? 0
        let entries = buffer.from(base + max(swing.clipStartMs, resumeMs) * 1000, to: base + swing.clipEndMs * 1000)
        let number = swingCount + 1
        if test { testClips += 1 }
        let tests = testClips
        lock.unlock()

        let name = test ? String(format: "test_%03d.mp4", tests) : String(format: "swing_%03d.mp4", number)
        let file = clipsDir.appendingPathComponent(name)
        guard let entries, !entries.isEmpty, writeMp4(file, entries) else {
            // The start has already left the buffer, or the write failed. Say so rather than save a bad clip.
            NSLog("SwingCapture: lost clip \(name)")
            lock.lock()
            if !test {
                lostClips += 1
                swingCount += 1
                results.append(SwingResult(swingId: swingCount, swing: swing))
            }
            lock.unlock()
            writeResult()
            return
        }
        guard !test else { return }

        // Report where the file really starts and ends, since it starts on a keyframe.
        var actual = swing
        actual.clipStartMs = (entries.first!.ptsUs - base) / 1000
        actual.clipEndMs = (entries.last!.ptsUs - base) / 1000
        lock.lock()
        swingCount += 1
        results.append(SwingResult(swingId: swingCount, swing: actual, clip: "clips/\(name)"))
        let swingId = swingCount
        // The square tools/swingnet_propose.py cuts: 5.5 torsos wide around the median hips during the clip.
        let window = poses.filter { $0.t >= actual.clipStartMs && $0.t <= actual.clipEndMs && $0.torso > 0 }
        lock.unlock()
        writeResult()
        if let saved = onSwingSaved { let tempo = actual.tempo; DispatchQueue.main.async { saved(swingId, file, tempo) } }
        guard let net else { return }
        func median(_ v: [Double]) -> Double { let s = v.sorted(); return (s[(s.count - 1) / 2] + s[s.count / 2]) / 2 }
        let side = window.isEmpty ? 0 : 5.5 * median(window.map(\.torso))
        let box = window.isEmpty ? nil : [median(window.map(\.x)) - side / 2, median(window.map(\.y)) - 0.6 * side, side]
        let times = entries.map { ($0.ptsUs - base) / 1000 }
        netQueue.async { [self] in
            let found = net.run(clip: file, timesMs: times, box: box)
            NSLog("SwingCapture: SwingNet \(name): \(found.frames) frames, decode \(found.decodeMs) ms, cnn \(found.cnnMs) ms, seq \(found.seqMs) ms \(found.error ?? "")")
            lock.lock()
            if let i = results.firstIndex(where: { $0.swingId == swingId }) { results[i].net = found }
            lock.unlock()
            writer.async { self.writeResult() }
        }
    }

    private func writeMp4(_ file: URL, _ entries: [RollingBuffer<CMSampleBuffer>.Entry]) -> Bool {
        try? FileManager.default.removeItem(at: file)
        guard let hint = CMSampleBufferGetFormatDescription(entries[0].sample),
              let output = try? AVAssetWriter(outputURL: file, fileType: .mp4) else { return false }
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: hint)
        output.add(input)
        guard output.startWriting() else { return false }
        output.startSession(atSourceTime: CMSampleBufferGetPresentationTimeStamp(entries[0].sample))
        for entry in entries {
            while !input.isReadyForMoreMediaData { usleep(2000) }
            guard input.append(entry.sample) else { return false }
        }
        input.markAsFinished()
        let done = DispatchSemaphore(value: 0)
        output.finishWriting { done.signal() }
        done.wait()
        return output.status == .completed
    }

    // MARK: Results

    private func writeResult() {
        lock.lock()
        let ms = (newestPtsUs - (firstPtsUs ?? newestPtsUs)) / 1000
        let activeMs = ms - pausedUs / 1000
        let swings = results
        let seen = framesSeen, runs = poseRuns, bytes = totalBytes
        let used = startBattery.flatMap { start in batteryPct.map { start - $0 } }
        let frames = frameMs.sorted()
        lock.unlock()
        let result = SessionResult(
            video: videoName,
            fps: activeMs > 0 ? Double(seen) * 1000 / Double(activeMs) : nil,
            durationMs: ms,
            device: DeviceReport(model: Pipeline.model, fpsProcessed: activeMs > 0 ? Double(runs) * 1000 / Double(activeMs) : nil,
                                 batteryUsedPct: used, fullVideoMb: Double(bytes) / 1e6),
            swings: swings
        )
        try? result.toJson().write(to: dir.appendingPathComponent("result.json"), options: .atomic)
        try? result.toSwingsJson { Pipeline.nearest(frames, $0) }.write(to: dir.appendingPathComponent("swings.json"), options: .atomic)
    }

    /// Zero-based index of the frame nearest t in sorted frame times, or nil before any frame.
    static func nearest(_ frames: [Int64], _ t: Int64) -> Int64? {
        guard !frames.isEmpty else { return nil }
        var lo = 0, hi = frames.count
        while lo < hi { let mid = (lo + hi) / 2; if frames[mid] < t { lo = mid + 1 } else { hi = mid } }
        if lo == 0 { return 0 }
        if lo == frames.count { return Int64(frames.count - 1) }
        return Int64(t - frames[lo - 1] <= frames[lo] - t ? lo - 1 : lo)
    }

    private func logTelemetry() {
        lock.lock()
        let cells: [String] = [
            String(Int(-startedAt.timeIntervalSinceNow)), batteryPct.map { String($0) } ?? "",
            Pipeline.thermalName, String(framesSeen), String(framesAnalysed), String(poseRuns), String(framesDropped),
            String(results.filter { $0.clip != nil }.count), String(lostClips), String(format: "%.1f", Double(buffer.bytes) / 1e6),
            String(poseMs),
        ]
        lock.unlock()
        guard let file = try? FileHandle(forWritingTo: telemetryFile) else { return }
        _ = try? file.seekToEnd()
        do { try file.write(contentsOf: Data((cells.joined(separator: ",") + "\n").utf8)) } catch { noteError("telemetry.csv: \(error)") }
        try? file.close()
    }

    /// errors.txt holds the last write failure, with the free space then. It may fail too if the disk is full.
    private func noteError(_ text: String) {
        let free = (try? dir.resourceValues(forKeys: [.volumeAvailableCapacityKey]))?.volumeAvailableCapacity ?? -1
        try? "\(text), free bytes \(free)\n".write(to: dir.appendingPathComponent("errors.txt"), atomically: false, encoding: .utf8)
    }

    private var poseMs: Int { poseRuns > 0 ? Int(poseNs / UInt64(poseRuns) / 1_000_000) : 0 }

    var status: String {
        lock.lock(); defer { lock.unlock() }
        let seconds = max(Double(newestPtsUs - (firstPtsUs ?? newestPtsUs)) / 1e6, 0.001)
        return """
        run: \(Int(seconds)) s
        video: \(String(format: "%.1f", Double(framesSeen) / seconds)) fps
        pose: \(String(format: "%.1f", Double(poseRuns) / seconds)) fps (\(poseMs) ms)
        swings saved: \(results.filter { $0.clip != nil }.count)
        lost: \(lostClips)
        buffer: \(String(format: "%.1f", Double(buffer.bytes) / 1e6)) MB
        heat: \(Pipeline.thermalName)
        """
    }

    /// Finishes anything in progress, writes the final result and marks the session done.
    func finish(completion: @escaping () -> Void) {
        lock.lock()
        finished = true
        lock.unlock()
        telemetry?.cancel()
        if let encoder { VTCompressionSessionCompleteFrames(encoder, untilPresentationTimeStamp: .invalid) }
        poseQueue.async { [self] in
            if let swing = detector.flush() { addSwing(swing) }
            try? poseLog?.close()
            lock.lock()
            let remaining = waiting
            waiting = []
            lock.unlock()
            writer.async { [self] in
                remaining.forEach { writeClip($0.swing, test: $0.test) }
                netQueue.sync {} // every clip has been handed over by now; wait for SwingNet's backlog
                logTelemetry()
                writeResult()
                if let encoder { VTCompressionSessionInvalidate(encoder) }
                FileManager.default.createFile(atPath: dir.appendingPathComponent("DONE").path, contents: nil)
                DispatchQueue.main.async(execute: completion)
            }
        }
    }

    private static var thermalName: String {
        switch ProcessInfo.processInfo.thermalState {
        case .nominal: return "nominal"
        case .fair: return "fair"
        case .serious: return "serious"
        case .critical: return "critical"
        @unknown default: return "unknown"
        }
    }

    private static let model: String = {
        var info = utsname()
        uname(&info)
        return withUnsafeBytes(of: &info.machine) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
    }()
}

/// Live camera: one 1080p30 stream, upright for the phone held with its charging port on the right.
final class CameraSource: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera", qos: .userInteractive)
    private let pipeline: Pipeline?
    private let onFrame: ((CVPixelBuffer) -> Void)?

    init(pipeline: Pipeline?, orientation: AVCaptureVideoOrientation = .landscapeRight, onFrame: ((CVPixelBuffer) -> Void)? = nil) throws {
        self.pipeline = pipeline
        self.onFrame = onFrame
        super.init()
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) else {
            throw NSError(domain: "SwingCapture", code: 1, userInfo: [NSLocalizedDescriptionKey: "No back camera."])
        }
        session.beginConfiguration()
        session.sessionPreset = .hd1920x1080
        session.addInput(try AVCaptureDeviceInput(device: device))
        let output = AVCaptureVideoDataOutput()
        output.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange]
        output.alwaysDiscardsLateVideoFrames = true
        output.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(output)
        // Frames come out upright for how the phone is held at Start (portrait gives 1080x1920).
        output.connection(with: .video)?.videoOrientation = orientation
        session.commitConfiguration()
        try device.lockForConfiguration()
        device.activeVideoMinFrameDuration = CMTime(value: 1, timescale: 30)
        device.activeVideoMaxFrameDuration = CMTime(value: 1, timescale: 30)
        device.unlockForConfiguration()
    }

    func start() { queue.async { self.session.startRunning() } }
    func stop(then: @escaping () -> Void) { queue.async { self.session.stopRunning(); then() } }

    func captureOutput(_ output: AVCaptureOutput, didOutput sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        guard let pixels = CMSampleBufferGetImageBuffer(sample) else { return }
        if let pipeline { pipeline.feed(pixels, pts: CMSampleBufferGetPresentationTimeStamp(sample)) } else { onFrame?(pixels) }
    }

    func captureOutput(_ output: AVCaptureOutput, didDrop sample: CMSampleBuffer, from connection: AVCaptureConnection) {
        pipeline?.noteDroppedByCamera()
    }
}

/// The brief's file test: releases a video's frames on the wall clock, through the same pipeline as the camera.
final class FileSource {
    private var stopped = false

    func stop() { stopped = true }

    func start(_ url: URL, pipeline: Pipeline, done: @escaping (String?) -> Void) {
        Thread.detachNewThread { [self] in
            let asset = AVURLAsset(url: url)
            guard let track = asset.tracks(withMediaType: .video).first, let reader = try? AVAssetReader(asset: asset) else {
                return done("Can't read \(url.lastPathComponent)")
            }
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
            ])
            reader.add(output)
            reader.startReading()
            var first: CMTime?
            pipeline.warmUp() // otherwise the first frames go by while Vision loads its model
            let startedAt = Date()
            while !stopped {
                let more: Bool = autoreleasepool {
                    guard let sample = output.copyNextSampleBuffer(), let pixels = CMSampleBufferGetImageBuffer(sample) else { return false }
                    let pts = CMSampleBufferGetPresentationTimeStamp(sample)
                    let offset = (pts - (first ?? pts)).seconds
                    if first == nil { first = pts }
                    let wait = offset + startedAt.timeIntervalSinceNow
                    if wait > 0 { Thread.sleep(forTimeInterval: wait) }
                    pipeline.feed(pixels, pts: pts)
                    return true
                }
                if !more { break }
            }
            done(reader.status == .failed ? reader.error?.localizedDescription : nil)
        }
    }
}
