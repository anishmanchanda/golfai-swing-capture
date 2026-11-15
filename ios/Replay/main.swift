import Foundation
import SwingCore

// replay <landmarks.csv> <result.json>: the swing rule over cached pose, same arguments as the Kotlin replay.
let args = CommandLine.arguments
guard args.count == 3 else { fatalError("usage: replay <landmarks.csv> <result.json>") }

var meta: [String: String] = [:]
var frames: [PoseFrame] = []
// .newlines, not "\n": Python writes CRLF, and Swift treats CRLF as one character, so "\n" never matches it.
for line in try String(contentsOfFile: args[1], encoding: .utf8).components(separatedBy: .newlines) where !line.isEmpty {
    if line.hasPrefix("#") {
        let parts = line.dropFirst().trimmingCharacters(in: .whitespaces).split(separator: "=", maxSplits: 1)
        if parts.count == 2 { meta[String(parts[0])] = String(parts[1]) }
        continue
    }
    if line.hasPrefix("t_ms") { continue }
    let cols = line.split(separator: ",", omittingEmptySubsequences: false)
    precondition(cols.count == 13, "expected 13 columns: \(line)")
    let v = cols.dropFirst().compactMap { Double($0) }
    guard v.count == 12, let t = Int64(cols[0]) else { continue } // a blank means no usable pose on that frame
    frames.append(PoseFrame(
        tMs: t,
        leftWrist: Pt(v[0], v[1]), rightWrist: Pt(v[2], v[3]),
        leftShoulder: Pt(v[4], v[5]), rightShoulder: Pt(v[6], v[7]),
        leftHip: Pt(v[8], v[9]), rightHip: Pt(v[10], v[11])
    ))
}

let detector = SwingDetector()
var swings = frames.compactMap { detector.onFrame($0) }
if let last = detector.flush() { swings.append(last) }

let result = SessionResult(
    video: meta["video"] ?? URL(fileURLWithPath: args[1]).deletingPathExtension().lastPathComponent,
    fps: meta["fps"].flatMap(Double.init),
    durationMs: meta["duration_ms"].flatMap { Int64($0) },
    swings: swings.enumerated().map { SwingResult(swingId: $0.offset + 1, swing: $0.element) }
)
try result.toJson().write(to: URL(fileURLWithPath: args[2]))
let fps = result.fps
try result.toSwingsJson { t in fps.map { Int64((Double(t) * $0 / 1000).rounded()) } }
    .write(to: URL(fileURLWithPath: args[2]).deletingLastPathComponent().appendingPathComponent("swings.json"))
