import AVFoundation
import Foundation
import SwingCore

// visionpose <video> <landmarks.csv>: Vision pose on every frame, in the same format as tools/extract_pose.py.
let args = CommandLine.arguments
guard (3...4).contains(args.count) else { fatalError("usage: visionpose <video> <landmarks.csv> [x,y,w,h]") }

let asset = AVURLAsset(url: URL(fileURLWithPath: args[1]))
let track = try await asset.loadTracks(withMediaType: .video)[0]
let fps = try await track.load(.nominalFrameRate)
let duration = try await asset.load(.duration)

let reader = try AVAssetReader(asset: asset)
let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
    kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_420YpCbCr8BiPlanarFullRange,
])
reader.add(output)
reader.startReading()

FileManager.default.createFile(atPath: args[2], contents: nil)
let out = try FileHandle(forWritingTo: URL(fileURLWithPath: args[2]))
func write(_ text: String) { out.write(Data((text + "\n").utf8)) }
write("# video=\(URL(fileURLWithPath: args[1]).lastPathComponent)")
write("# fps=\(fps)")
write("# duration_ms=\(Int64(duration.seconds * 1000))")
write("t_ms,lwx,lwy,rwx,rwy,lsx,lsy,rsx,rsy,lhx,lhy,rhx,rhy")

let pose = args.count == 4 ? VisionPose(area: VisionPose.parseArea(args[3])!) : VisionPose()
var seen = 0, found = 0
let started = Date()
while let sample = output.copyNextSampleBuffer() {
    guard let pixels = CMSampleBufferGetImageBuffer(sample) else { continue }
    seen += 1
    let tMs = Int64(CMSampleBufferGetPresentationTimeStamp(sample).seconds * 1000)
    if let frame = try pose.frame(pixels, tMs: tMs) {
        write(frame.csvRow)
        found += 1
    }
    if seen % 1000 == 0 { print("\(seen) frames, \(found) with pose, \(Int(Double(seen) / -started.timeIntervalSinceNow)) fps") }
}
print("done: \(seen) frames, \(found) with pose (\(found * 100 / max(seen, 1))%), reader status \(reader.status.rawValue)")
