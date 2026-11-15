import Foundation
import SwingCore

// swingnetcheck <models dir> <fixture dir> [<clip.mp4> <fps> <left> <top> <side>]
// Checks the Swift SwingNet code against PyTorch on the Mac, with the files tools/swingnet_export.py writes:
// the Core ML image layers on one image, and the sequence layers and v6 decoding on one real clip's features.
// With a clip, also runs the whole runner on it and prints the event frames, to compare with swingnet_propose.py --v6.
let args = CommandLine.arguments
guard args.count == 3 || args.count == 8 else { fatalError("usage: swingnetcheck <models dir> <fixture dir> [<clip> <fps> <left> <top> <side>]") }
let models = URL(fileURLWithPath: args[1]), fixture = URL(fileURLWithPath: args[2])

func floats(_ name: String) -> [Float] {
    let data = try! Data(contentsOf: fixture.appendingPathComponent(name))
    return data.withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
}

guard let runner = SwingNetRunner(modelsDir: models) else { fatalError("no SwingNet files in \(models.path)") }
let expected = floats("fixture_features.bin")
let got = try runner.features(image: floats("fixture_image.bin"))
let scale = expected.map(abs).max()!
let worst = zip(got, expected).map { abs($0 - $1) }.max()! / scale
print("image layers: worst difference \(worst) of the largest value")
precondition(worst < 1e-3, "Core ML image layers don't match PyTorch")

let seq = SwingNetEvents(weights: try Data(contentsOf: models.appendingPathComponent("swingnet_seq.bin")))!
let flat = floats("fixture_feats.bin")
let feats = stride(from: 0, to: flat.count, by: SwingNetEvents.inSize).map { Array(flat[$0..<$0 + SwingNetEvents.inSize]) }
let lines = try String(contentsOf: fixture.appendingPathComponent("fixture_expected.txt"), encoding: .utf8).split(separator: "\n")
let rows = lines.dropFirst(2).map { $0.split(separator: " ").map { Double($0)! } }
precondition(rows.count == feats.count && feats.count > 64)
let started = Date()
let base = seq.baseProbs(feats), tuned = seq.tunedProbs(feats)
print("sequence layers: \(feats.count) frames in \(Int(-started.timeIntervalSinceNow * 1000)) ms on this machine")
var worstProb = 0.0
for t in feats.indices { for o in 0..<9 { worstProb = max(worstProb, abs(base[t][o] - rows[t][o]), abs(tuned[t][o] - rows[t][9 + o])) } }
print("probabilities: worst difference \(worstProb)")
precondition(worstProb < 1e-4, "sequence layers don't match PyTorch")
let frames = seq.events(feats, fps: Double(lines[0])!)
precondition(frames == lines[1].split(separator: " ").map { Int($0)! }, "v6 frames \(frames) don't match PyTorch's \(lines[1])")
print("v6 frames match PyTorch: \(frames)")

if args.count == 8 {
    let fps = Double(args[4])!
    let box = args[5...7].map { Double($0)! }
    // Frame times at a steady rate, so the events come back as frame numbers.
    let found = runner.run(clip: URL(fileURLWithPath: args[3]), timesMs: (0..<100_000).map { Int64((Double($0) * 1000 / fps).rounded()) }, box: box[2] > 0 ? box : nil)
    print("clip: \(found.frames) frames, decode \(found.decodeMs) ms, image layers \(found.cnnMs) ms, sequence \(found.seqMs) ms, error \(found.error ?? "none")")
    if let events = found.eventsMs { print("clip event frames: \(events.map { Int((Double($0) * fps / 1000).rounded()) })") }
}
