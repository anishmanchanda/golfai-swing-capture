import AVFoundation
import UIKit

/// What a golfer or coach decides about each swing: keep or discard, a star, and drawings.
/// Saved as review.json in the session folder, keyed by swing number; the pipeline's own files are never touched.
struct SwingReview: Codable {
    struct Mark: Codable {
        var kind: String       // line, shaft, angle, circle
        var color: String      // green, white, red
        var points: [CGPoint]  // 0–1 across the video picture, so drawings survive rotation and resizing
    }
    var keep: Bool?            // nil = not decided
    var star = false
    var marks: [Mark] = []
}

final class ReviewStore {
    private let file: URL
    private(set) var reviews: [String: SwingReview]

    init(sessionDir: URL) {
        file = sessionDir.appendingPathComponent("review.json")
        reviews = (try? JSONDecoder().decode([String: SwingReview].self, from: Data(contentsOf: file))) ?? [:]
    }

    subscript(number: Int) -> SwingReview {
        get { reviews["swing_\(number)"] ?? SwingReview() }
        set {
            reviews["swing_\(number)"] = newValue
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
            try? encoder.encode(reviews).write(to: file, options: .atomic)
        }
    }
}

let markColors: [String: UIColor] = [
    "green": UIColor(red: 0x4C / 255, green: 0xC3 / 255, blue: 0x8A / 255, alpha: 1),
    "white": .white,
    "red": UIColor(red: 0xE5 / 255, green: 0x48 / 255, blue: 0x4D / 255, alpha: 1),
]

/// Drawing on top of the video. With no tool chosen it lets touches through, so a tap still plays and pauses.
final class DrawingView: UIView {
    enum Tool: String { case line, shaft, angle, circle }
    var tool: Tool? { didSet { isUserInteractionEnabled = tool != nil; pending = nil; setNeedsDisplay() } }
    var color = "green"
    var videoRect = CGRect.zero { didSet { setNeedsDisplay() } }
    var marks: [SwingReview.Mark] = [] { didSet { setNeedsDisplay() } }
    var onChange: (([SwingReview.Mark]) -> Void)?
    private var pending: SwingReview.Mark?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        isOpaque = false
        isUserInteractionEnabled = false
        contentMode = .redraw
    }
    required init?(coder: NSCoder) { fatalError() }

    private func norm(_ p: CGPoint) -> CGPoint {
        guard videoRect.width > 0, videoRect.height > 0 else { return .zero }
        return CGPoint(x: (p.x - videoRect.minX) / videoRect.width, y: (p.y - videoRect.minY) / videoRect.height)
    }
    private func view(_ p: CGPoint) -> CGPoint { CGPoint(x: videoRect.minX + p.x * videoRect.width, y: videoRect.minY + p.y * videoRect.height) }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard let tool, let p = touches.first?.location(in: self) else { return }
        let n = norm(p)
        if tool == .angle {
            // Three taps: one end, the corner, the other end.
            var m = pending ?? SwingReview.Mark(kind: tool.rawValue, color: color, points: [])
            m.points.append(n)
            if m.points.count == 3 { commit(m) } else { pending = m }
        } else {
            pending = SwingReview.Mark(kind: tool.rawValue, color: color, points: [n, n])
        }
        setNeedsDisplay()
    }

    override func touchesMoved(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard tool != .angle, var m = pending, let p = touches.first?.location(in: self) else { return }
        m.points[1] = norm(p)
        pending = m
        setNeedsDisplay()
    }

    override func touchesEnded(_ touches: Set<UITouch>, with event: UIEvent?) {
        guard tool != .angle, let m = pending else { return }
        let a = view(m.points[0]), b = view(m.points[1])
        if hypot(a.x - b.x, a.y - b.y) > 8 { commit(m) } else { pending = nil; setNeedsDisplay() }
    }

    override func touchesCancelled(_ touches: Set<UITouch>, with event: UIEvent?) {
        if tool != .angle { pending = nil; setNeedsDisplay() }
    }

    private func commit(_ m: SwingReview.Mark) {
        pending = nil
        marks.append(m)
        onChange?(marks)
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    override func draw(_ rect: CGRect) {
        for m in marks + (pending.map { [$0] } ?? []) { draw(m) }
    }

    private func draw(_ m: SwingReview.Mark) {
        let c = markColors[m.color] ?? .white
        c.setStroke(); c.setFill()
        let p = m.points.map(view)
        let path = UIBezierPath()
        path.lineWidth = 3
        path.lineCapStyle = .round
        path.lineJoinStyle = .round
        switch m.kind {
        case "circle" where p.count == 2:
            let r = hypot(p[1].x - p[0].x, p[1].y - p[0].y)
            path.append(UIBezierPath(arcCenter: p[0], radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: true))
            path.stroke()
        case "angle":
            for (i, q) in zip(0..., p) { if i == 0 { path.move(to: q) } else { path.addLine(to: q) } }
            path.stroke()
            for q in p { UIBezierPath(arcCenter: q, radius: 4, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill() }
            if p.count == 3 { label(String(format: "%.0f°", degrees(p[0], p[1], p[2])), at: p[1], color: c) }
        default: // line, shaft
            guard p.count == 2 else { return }
            path.move(to: p[0]); path.addLine(to: p[1]); path.stroke()
            if m.kind == "shaft" { UIBezierPath(arcCenter: p[0], radius: 7, startAngle: 0, endAngle: .pi * 2, clockwise: true).fill() }
        }
    }

    private func degrees(_ a: CGPoint, _ v: CGPoint, _ b: CGPoint) -> Double {
        let a1 = atan2(Double(a.y - v.y), Double(a.x - v.x)), a2 = atan2(Double(b.y - v.y), Double(b.x - v.x))
        var d = abs(a1 - a2) * 180 / .pi
        if d > 180 { d = 360 - d }
        return d
    }

    private func label(_ text: String, at p: CGPoint, color: UIColor) {
        let attrs: [NSAttributedString.Key: Any] = [.font: UIFont.monospacedDigitSystemFont(ofSize: 15, weight: .semibold), .foregroundColor: UIColor.black]
        let size = (text as NSString).size(withAttributes: attrs)
        let box = CGRect(x: p.x + 10, y: p.y - size.height - 12, width: size.width + 14, height: size.height + 6)
        color.setFill()
        UIBezierPath(roundedRect: box, cornerRadius: box.height / 2).fill()
        (text as NSString).draw(at: CGPoint(x: box.minX + 7, y: box.minY + 3), withAttributes: attrs)
    }
}

/// The 8 event frames of one swing, side by side, as one image to save or share.
final class PosterViewController: UIViewController {
    private let swing: SavedSession.Swing
    private let events: [Int64?]
    private let imageView = UIImageView()
    private let spinner = UIActivityIndicatorView(style: .large)
    private var poster: UIImage?

    init(_ swing: SavedSession.Swing, events: [Int64?]) {
        self.swing = swing
        self.events = events
        super.init(nibName: nil, bundle: nil)
        title = "Swing \(swing.number) sequence"
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Look.surface
        view.tintColor = Look.green
        navigationItem.leftBarButtonItem = UIBarButtonItem(systemItem: .close, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        let share = UIBarButtonItem(systemItem: .action, primaryAction: UIAction { [weak self] _ in
            guard let self, let poster = self.poster else { return }
            let sheet = UIActivityViewController(activityItems: [poster], applicationActivities: nil)
            sheet.popoverPresentationController?.barButtonItem = self.navigationItem.rightBarButtonItem
            self.present(sheet, animated: true)
        })
        share.isEnabled = false
        navigationItem.rightBarButtonItem = share
        imageView.contentMode = .scaleAspectFit
        for v in [imageView, spinner] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; view.addSubview(v) }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            imageView.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 12),
            imageView.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -12),
            imageView.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            imageView.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -12),
            spinner.centerXAnchor.constraint(equalTo: view.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: view.centerYAnchor),
        ])
        spinner.startAnimating()
        Self.frames(swing, events: events) { [weak self] frames in
            guard let self else { return }
            self.poster = Self.compose(frames, title: "Swing \(self.swing.number)")
            self.imageView.image = self.poster
            self.spinner.stopAnimating()
            share.isEnabled = self.poster != nil
        }
    }

    /// The frame at each event, in order; nil where an event has no time.
    static func frames(_ swing: SavedSession.Swing, events: [Int64?], done: @escaping ([UIImage?]) -> Void) {
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: swing.clip))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 720, height: 720)
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = .zero
        var out = [UIImage?](repeating: nil, count: events.count)
        let wanted = events.indices.filter { events[$0] != nil }
        var left = wanted.count
        if left == 0 { DispatchQueue.main.async { done(out) }; return }
        let times = wanted.map { NSValue(time: CMTime(seconds: max(0, swing.clipTime(events[$0]!)), preferredTimescale: 600)) }
        gen.generateCGImagesAsynchronously(forTimes: times) { requested, image, _, _, _ in
            DispatchQueue.main.async {
                if let k = times.firstIndex(where: { CMTimeCompare($0.timeValue, requested) == 0 }), let image { out[wanted[k]] = UIImage(cgImage: image) }
                left -= 1
                if left == 0 { done(out) }
            }
        }
    }

    /// 4 across and 2 down, each frame labelled with its event, on white.
    static func compose(_ frames: [UIImage?], title: String) -> UIImage? {
        guard let sample = frames.compactMap({ $0 }).first else { return nil }
        let cellW: CGFloat = 360
        let cellH = cellW * sample.size.height / max(sample.size.width, 1)
        let gap: CGFloat = 16, labelH: CGFloat = 34, top: CGFloat = 70
        let size = CGSize(width: gap + 4 * (cellW + gap), height: top + 2 * (cellH + labelH + gap) + gap)
        return UIGraphicsImageRenderer(size: size).image { _ in
            UIColor.white.setFill(); UIRectFill(CGRect(origin: .zero, size: size))
            (title as NSString).draw(at: CGPoint(x: gap, y: 18), withAttributes: [.font: UIFont.systemFont(ofSize: 30, weight: .semibold), .foregroundColor: Look.text])
            ("Swing Capture" as NSString).draw(at: CGPoint(x: size.width - 200, y: 26), withAttributes: [.font: UIFont.systemFont(ofSize: 20, weight: .medium), .foregroundColor: Look.green])
            for i in 0..<min(8, frames.count) {
                let x = gap + CGFloat(i % 4) * (cellW + gap), y = top + CGFloat(i / 4) * (cellH + labelH + gap)
                let cell = CGRect(x: x, y: y, width: cellW, height: cellH)
                let clip = UIBezierPath(roundedRect: cell, cornerRadius: 12)
                Look.hairline.setFill(); clip.fill()
                if let f = frames[i] {
                    UIGraphicsGetCurrentContext()?.saveGState(); clip.addClip(); f.draw(in: cell); UIGraphicsGetCurrentContext()?.restoreGState()
                }
                (eventNames[i] as NSString).draw(at: CGPoint(x: x + 4, y: y + cellH + 6), withAttributes: [.font: UIFont.systemFont(ofSize: 20, weight: .medium), .foregroundColor: Look.text])
            }
        }
    }
}
