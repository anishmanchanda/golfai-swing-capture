import CoreVideo
import ImageIO
import Vision

/// Apple Vision body pose, as the iOS stand-in for MediaPipe. Used by the iPhone app and by the Mac comparison tool.
public final class VisionPose {
    private let request = VNDetectHumanBodyPoseRequest()
    // Vision's confidence isn't MediaPipe's visibility, so these aren't the same numbers as on Android. Tune on labels.
    private let minTorsoConfidence: Float = 0.3
    private let minWristConfidence: Float = 0.1

    /// The hitting area as x, y, w, h fractions with y pointing down. Only a body with its hips inside it counts,
    /// because the largest body in frame is often a caddie or the next bay, not the golfer (ref 10: 69% of frames).
    private let area: CGRect

    public init(area: CGRect = CGRect(x: 0, y: 0, width: 1, height: 1)) { self.area = area }

    /// Loads the model by running it once on an empty frame.
    public func warmUp() {
        var blank: CVPixelBuffer?
        CVPixelBufferCreate(nil, 640, 360, kCVPixelFormatType_32BGRA, nil, &blank)
        if let blank { try? VNImageRequestHandler(cvPixelBuffer: blank).perform([request]) }
    }

    /// "x,y,w,h" as fractions, or nil if it isn't that.
    public static func parseArea(_ text: String?) -> CGRect? {
        let v = text?.split(separator: ",").compactMap { Double($0) } ?? []
        return v.count == 4 ? CGRect(x: v[0], y: v[1], width: v[2], height: v[3]) : nil
    }

    /// nil when no usable body is seen. Points are in pixels of the upright frame, with y pointing down.
    public func frame(_ pixels: CVPixelBuffer, tMs: Int64, orientation: CGImagePropertyOrientation = .up) throws -> PoseFrame? {
        try VNImageRequestHandler(cvPixelBuffer: pixels, orientation: orientation).perform([request])
        var width = Double(CVPixelBufferGetWidth(pixels))
        var height = Double(CVPixelBufferGetHeight(pixels))
        if [.left, .right, .leftMirrored, .rightMirrored].contains(orientation) { swap(&width, &height) }

        var best: (frame: PoseFrame, torso: Double)?
        for body in request.results ?? [] {
            guard let f = try? read(body, tMs, width, height), f.torso > (best?.torso ?? 0),
                  area.contains(CGPoint(x: f.hips.x / width, y: f.hips.y / height)) else { continue }
            best = (f, f.torso) // the nearest body inside the hitting area
        }
        return best?.frame
    }

    private func read(_ body: VNHumanBodyPoseObservation, _ tMs: Int64, _ width: Double, _ height: Double) throws -> PoseFrame? {
        let points = try body.recognizedPoints(.all)
        func torsoPoint(_ name: VNHumanBodyPoseObservation.JointName) -> Pt? {
            guard let p = points[name], p.confidence >= minTorsoConfidence else { return nil }
            return Pt(Double(p.location.x) * width, (1 - Double(p.location.y)) * height)
        }
        func wrist(_ name: VNHumanBodyPoseObservation.JointName) -> Pt? {
            guard let p = points[name], p.confidence >= minWristConfidence else { return nil }
            return Pt(Double(p.location.x) * width, (1 - Double(p.location.y)) * height)
        }
        guard let ls = torsoPoint(.leftShoulder), let rs = torsoPoint(.rightShoulder),
              let lh = torsoPoint(.leftHip), let rh = torsoPoint(.rightHip) else { return nil }
        // In a grip one wrist can hide the other. MediaPipe still guesses it; Vision reports nothing, so use the other wrist.
        let left = wrist(.leftWrist), right = wrist(.rightWrist)
        guard let lw = left ?? right, let rw = right ?? left else { return nil }
        return PoseFrame(tMs: tMs, leftWrist: lw, rightWrist: rw, leftShoulder: ls, rightShoulder: rs, leftHip: lh, rightHip: rh)
    }
}

extension PoseFrame {
    /// A landmarks.csv row, in the same columns as tools/extract_pose.py.
    public var csvRow: String {
        let points = [leftWrist, rightWrist, leftShoulder, rightShoulder, leftHip, rightHip]
        return "\(tMs)," + points.map { "\($0.x),\($0.y)" }.joined(separator: ",")
    }
}
