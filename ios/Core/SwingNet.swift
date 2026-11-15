import AVFoundation
import Accelerate
import CoreML

// Experimental: SwingNet (v6) on a saved clip, after the swing, for the 8 event times. The Swift twin of
// SwingNetEvents.kt and SwingNetRunner.kt; keep them in step. Only used when the app is built with ios/Models/
// (SwingNetCNN.mlmodelc and swingnet_seq.bin; not in git). SwingNet is CC BY-NC 4.0 (github.com/wmcnally/golfdb).

/// What SwingNet found on one clip, and what it cost. eventsMs follows eventRules' order.
public struct NetEvents {
    public var eventsMs: [Int64]?
    public var frames: Int
    public var decodeMs, cnnMs, seqMs: Int
    public var error: String?
}

/// SwingNet's and our fine-tuned sequence layers, events forced into order, and the timing prior on address and finish,
/// as tools/swingnet_propose.py --v6 decodes them. Weights come from tools/swingnet_export.py.
public final class SwingNetEvents {
    private struct Lstm { var wih, whh, bias: [Float] }
    private struct Head { var fwd, rev: Lstm; var w, b: [Float] }
    public static let inSize = 1280
    private static let h = 256, out = 9, chunk = 64
    // weight, typical gap (ms) and spread (ms): address before toe-up, finish after mid-follow-through
    private static let prior: [(event: Int, weight: Double, gapMs: Double, spreadMs: Double)] = [(0, 4, 490, 104), (7, 8, 480, 128)]

    private let base: Head, tuned: Head

    public init?(weights: Data) {
        let H = SwingNetEvents.h, I = SwingNetEvents.inSize, O = SwingNetEvents.out
        let perLstm = 4 * H * I + 4 * H * H + 4 * H
        guard weights.count == 4 * 2 * (2 * perLstm + O * 2 * H + O) else { return nil }
        let all = weights.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) } // little-endian float32, as iOS and the Mac are
        var at = 0
        func take(_ n: Int) -> [Float] { defer { at += n }; return Array(all[at..<at + n]) }
        func lstm() -> Lstm { Lstm(wih: take(4 * H * I), whh: take(4 * H * H), bias: take(4 * H)) }
        func head() -> Head { Head(fwd: lstm(), rev: lstm(), w: take(O * 2 * H), b: take(O)) }
        base = head()
        tuned = head()
    }

    /// Frame index of each of the 8 events, in order. feats is one row of 1280 per clip frame.
    public func events(_ feats: [[Float]], fps: Double) -> [Int] {
        var p = probs(base, feats)
        let pt = probs(tuned, feats)
        for t in p.indices { for e in 0..<3 { p[t][e] = pt[t][e] } } // tuned model for address, toe-up, mid-backswing
        return SwingNetEvents.heldPrior(p, SwingNetEvents.orderedFrames(p), fps)
    }

    public func baseProbs(_ feats: [[Float]]) -> [[Double]] { probs(base, feats) }
    public func tunedProbs(_ feats: [[Float]]) -> [[Double]] { probs(tuned, feats) }

    /// Per-frame probabilities of the 8 events and "no event", in 64-frame chunks as SwingNet was trained.
    private func probs(_ m: Head, _ feats: [[Float]]) -> [[Double]] {
        let H = SwingNetEvents.h, O = SwingNetEvents.out
        var out = [[Double]](repeating: [], count: feats.count)
        for from in stride(from: 0, to: feats.count, by: SwingNetEvents.chunk) {
            let to = min(from + SwingNetEvents.chunk, feats.count)
            let hf = run(m.fwd, feats, Array(from..<to), from)
            let hr = run(m.rev, feats, Array((from..<to).reversed()), from)
            for t in from..<to {
                let both = hf[t - from] + hr[t - from]
                var logit = [Float](repeating: 0, count: O)
                vDSP_mmul(m.w, 1, both, 1, &logit, 1, vDSP_Length(O), 1, vDSP_Length(2 * H))
                let l = zip(logit, m.b).map { Double($0 + $1) }
                let top = l.max()!
                let sum = l.reduce(0) { $0 + exp($1 - top) }
                out[t] = l.map { exp($0 - top) / sum }
            }
        }
        return out
    }

    /// One LSTM direction over the frames in the given order; the hidden state at each frame, indexed from `first`.
    private func run(_ l: Lstm, _ feats: [[Float]], _ order: [Int], _ first: Int) -> [[Float]] {
        let H = SwingNetEvents.h, I = SwingNetEvents.inSize
        var out = [[Float]](repeating: [], count: order.count)
        var h = [Float](repeating: 0, count: H), c = h
        var a = [Float](repeating: 0, count: 4 * H), b = a
        func sigmoid(_ x: Float) -> Float { 1 / (1 + exp(-x)) }
        for t in order {
            vDSP_mmul(l.wih, 1, feats[t], 1, &a, 1, vDSP_Length(4 * H), 1, vDSP_Length(I))
            vDSP_mmul(l.whh, 1, h, 1, &b, 1, vDSP_Length(4 * H), 1, vDSP_Length(H))
            for k in 0..<H { // PyTorch's gate order: input, forget, cell, output
                func gate(_ g: Int) -> Float { a[g * H + k] + b[g * H + k] + l.bias[g * H + k] }
                c[k] = sigmoid(gate(1)) * c[k] + sigmoid(gate(0)) * tanh(gate(2))
                h[k] = sigmoid(gate(3)) * tanh(c[k])
            }
            out[t - first] = h
        }
        return out
    }

    /// The most likely frames for the 8 events given that they happen in order.
    static func orderedFrames(_ p: [[Double]]) -> [Int] {
        let n = p.count
        var score = (0..<n).map { log(p[$0][0] + 1e-9) }
        var back = [[Int]](repeating: [Int](repeating: 0, count: n), count: 8)
        for e in 1...7 {
            var next = [Double](repeating: 0, count: n)
            var best = 0
            for i in 0..<n {
                if score[i] > score[best] { best = i }
                back[e][i] = best
                next[i] = score[best] + log(p[i][e] + 1e-9)
            }
            score = next
        }
        var path = [Int](repeating: 0, count: 8)
        path[7] = firstMax(0..<n) { score[$0] }
        for e in stride(from: 7, to: 0, by: -1) { path[e - 1] = back[e][path[e]] }
        return path
    }

    /// Re-picks address and finish: the model's probability, pulled towards the usual gap from the neighbouring event.
    static func heldPrior(_ p: [[Double]], _ frames: [Int], _ fps: Double) -> [Int] {
        var best = frames
        for (e, weight, gapMs, spreadMs) in prior {
            let lo = e == 0 ? 0 : best[6] + 1, hi = e == 0 ? best[1] - 1 : p.count - 1
            if hi < lo { continue }
            best[e] = firstMax(lo..<hi + 1) { f in
                let gap = Double(e == 0 ? best[1] - f : f - best[6]) * 1000 / fps
                let z = (gap - gapMs) / spreadMs
                return log(p[f][e] + 1e-4) - weight * 0.5 * z * z
            }
        }
        return best
    }

    private static func firstMax(_ range: Range<Int>, _ value: (Int) -> Double) -> Int {
        var best = range.lowerBound, top = value(best)
        for i in range.dropFirst() { let v = value(i); if v > top { best = i; top = v } }
        return best
    }
}

/// Decodes a saved clip, cuts the same 160x160 square around the golfer as tools/swingnet_propose.py, runs the image
/// layers on each frame and hands the features to SwingNetEvents.
public final class SwingNetRunner {
    private static let size = 160
    private let model: MLModel
    private let seq: SwingNetEvents

    /// nil when the folder doesn't hold the SwingNet files, which is the normal build.
    public init?(modelsDir: URL) {
        let cnn = modelsDir.appendingPathComponent("SwingNetCNN.mlmodelc")
        guard FileManager.default.fileExists(atPath: cnn.path),
              let weights = try? Data(contentsOf: modelsDir.appendingPathComponent("swingnet_seq.bin")),
              let seq = SwingNetEvents(weights: weights), let model = try? MLModel(contentsOf: cnn) else { return nil }
        self.model = model
        self.seq = seq
    }

    /// The image layers on one normalised 1x3x160x160 image; for checking the converted model.
    public func features(image: [Float]) throws -> [Float] {
        let array = try MLMultiArray(shape: [1, 3, 160, 160], dataType: .float32)
        image.withUnsafeBufferPointer { array.dataPointer.copyMemory(from: $0.baseAddress!, byteCount: image.count * 4) }
        return try features(array)
    }

    private func features(_ array: MLMultiArray) throws -> [Float] {
        let found = try model.prediction(from: MLDictionaryFeatureProvider(dictionary: ["image": array]))
        guard let out = found.featureValue(for: "features")?.multiArrayValue, out.count == SwingNetEvents.inSize else {
            throw NSError(domain: "SwingNet", code: 1, userInfo: [NSLocalizedDescriptionKey: "unexpected model output"])
        }
        return (0..<out.count).map { out[$0].floatValue }
    }

    /// timesMs is each clip frame's time from the start of the session, in order. box is the square around the golfer
    /// (left, top, side) in units of the frame's width, or nil to squash the whole frame.
    public func run(clip: URL, timesMs: [Int64], box: [Double]?) -> NetEvents {
        func ms(_ from: UInt64, _ to: UInt64) -> Int { Int((to - from) / 1_000_000) }
        let started = DispatchTime.now().uptimeNanoseconds
        var cnnNs: UInt64 = 0
        var feats: [[Float]] = []
        var error: String?
        do {
            let array = try MLMultiArray(shape: [1, 3, 160, 160], dataType: .float32)
            let asset = AVURLAsset(url: clip)
            guard let track = asset.tracks(withMediaType: .video).first else { throw NSError(domain: "SwingNet", code: 2, userInfo: [NSLocalizedDescriptionKey: "no video track"]) }
            let reader = try AVAssetReader(asset: asset)
            let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
            reader.add(output)
            reader.startReading()
            while let sample = output.copyNextSampleBuffer() {
                guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
                try autoreleasepool {
                    fill(array, pixels, box)
                    let t = DispatchTime.now().uptimeNanoseconds
                    feats.append(try features(array))
                    cnnNs += DispatchTime.now().uptimeNanoseconds - t
                }
            }
            if reader.status == .failed { throw reader.error ?? NSError(domain: "SwingNet", code: 3) }
        } catch let e { error = "\(e)" }
        let decoded = DispatchTime.now().uptimeNanoseconds
        let n = min(feats.count, timesMs.count)
        if error == nil, n < 8 || timesMs[n - 1] <= timesMs[0] { error = "only \(n) frames" }
        var events: [Int64]?
        if error == nil {
            let fps = Double(n - 1) * 1000 / Double(timesMs[n - 1] - timesMs[0])
            events = seq.events(Array(feats[0..<n]), fps: fps).map { timesMs[$0] }
        }
        let done = DispatchTime.now().uptimeNanoseconds
        return NetEvents(eventsMs: events, frames: n, decodeMs: ms(started, decoded) - Int(cnnNs / 1_000_000),
                         cnnMs: Int(cnnNs / 1_000_000), seqMs: ms(decoded, done), error: error)
    }

    /// Writes the normalised crop of a BGRA frame into the model's input, channels first as PyTorch has them.
    private func fill(_ array: MLMultiArray, _ pixels: CVPixelBuffer, _ box: [Double]?) {
        CVPixelBufferLockBaseAddress(pixels, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixels, .readOnly) }
        let size = SwingNetRunner.size, plane = size * size
        let out = array.dataPointer.assumingMemoryBound(to: Float.self)
        guard let base = CVPixelBufferGetBaseAddress(pixels)?.assumingMemoryBound(to: UInt8.self) else { return }
        let stride = CVPixelBufferGetBytesPerRow(pixels)
        let w = CVPixelBufferGetWidth(pixels), h = CVPixelBufferGetHeight(pixels)
        // Sampled exactly as tools/swingnet_propose.py does, because the fine-tune was trained on those crops: OpenCV's
        // warpAffine, which is bilinear at the mapped point (no averaging), with SwingNet's grey outside the picture.
        // With no box it is cv2.resize, which is bilinear at pixel centres.
        let stepX = (box.map { $0[2] * Double(w) } ?? Double(w)) / Double(size)
        let stepY = (box.map { $0[2] * Double(w) } ?? Double(h)) / Double(size)
        let left = box.map { $0[0] * Double(w) } ?? 0.5 * stepX - 0.5
        let top = box.map { $0[1] * Double(w) } ?? 0.5 * stepY - 0.5
        let grey: [Double] = [0.485 * 255, 0.456 * 255, 0.406 * 255] // r, g, b
        let mean: [Float] = [0.485, 0.456, 0.406], std: [Float] = [0.229, 0.224, 0.225]
        func pixel(_ x: Int, _ y: Int, _ c: Int) -> Double { // c: 0 r, 1 g, 2 b; BGRA in memory
            x < 0 || y < 0 || x >= w || y >= h ? grey[c] : Double(base[y * stride + x * 4 + 2 - c])
        }
        for oy in 0..<size {
            let sy = top + Double(oy) * stepY
            let y0 = Int(sy.rounded(.down)), fy = sy - Double(y0)
            for ox in 0..<size {
                let sx = left + Double(ox) * stepX
                let x0 = Int(sx.rounded(.down)), fx = sx - Double(x0)
                for c in 0..<3 {
                    let v = (pixel(x0, y0, c) * (1 - fx) + pixel(x0 + 1, y0, c) * fx) * (1 - fy)
                        + (pixel(x0, y0 + 1, c) * (1 - fx) + pixel(x0 + 1, y0 + 1, c) * fx) * fy
                    out[c * plane + oy * size + ox] = (Float(v.rounded()) / 255 - mean[c]) / std[c]
                }
            }
        }
    }
}
