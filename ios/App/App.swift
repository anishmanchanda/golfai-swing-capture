import AVFoundation
import UIKit

@main
final class AppDelegate: UIResponder, UIApplicationDelegate {}

/// Current iOS stops an app at launch unless it uses scenes.
final class SceneDelegate: UIResponder, UIWindowSceneDelegate {
    var window: UIWindow?

    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options: UIScene.ConnectionOptions) {
        guard let scene = scene as? UIWindowScene else { return }
        window = UIWindow(windowScene: scene)
        window?.rootViewController = CaptureViewController()
        window?.makeKeyAndVisible()
    }
}

/// Start, Stop and Test clip. Launch with `-video name.mp4 -session id` for the file test (the video goes in Documents).
final class CaptureViewController: UIViewController {
    private let previewHost = UIView()
    private let status = UILabel()
    private let startStop = UIButton(type: .system)
    private let testClip = UIButton(type: .system)
    private var pipeline: Pipeline?
    private var camera: CameraSource?
    private var file: FileSource?
    private var preview: AVCaptureVideoPreviewLayer?
    private var tick: Timer?
    private var queue: [String] = []

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    private let portrait = UserDefaults.standard.bool(forKey: "portrait")
    // Landscape (charging port right) unless launched with -portrait YES, when the whole screen stands upright too.
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask { portrait ? .portrait : .landscapeRight }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true

        startStop.setTitle("Start", for: .normal)
        startStop.addAction(UIAction { [weak self] _ in self?.startOrStop() }, for: .touchUpInside)
        testClip.setTitle("Test clip (last 3 s)", for: .normal)
        testClip.addAction(UIAction { [weak self] _ in self?.pipeline?.saveTestClip() }, for: .touchUpInside)
        for button in [startStop, testClip] {
            button.titleLabel?.font = .boldSystemFont(ofSize: 18)
            button.backgroundColor = .darkGray
            button.tintColor = .white
            button.layer.cornerRadius = 8
            button.heightAnchor.constraint(equalToConstant: 48).isActive = true
        }
        status.textColor = .white
        status.font = .monospacedSystemFont(ofSize: 13, weight: .regular)
        status.numberOfLines = 0

        let side = UIStackView(arrangedSubviews: [startStop, testClip, status, UIView()])
        side.axis = .vertical
        side.spacing = 12
        for child in [previewHost, side] {
            child.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(child)
        }
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            previewHost.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            previewHost.topAnchor.constraint(equalTo: view.topAnchor),
            previewHost.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            previewHost.widthAnchor.constraint(equalTo: safe.widthAnchor, multiplier: 0.68),
            side.leadingAnchor.constraint(equalTo: previewHost.trailingAnchor, constant: 12),
            side.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -8),
            side.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            side.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -8),
        ])

        // The camera can't film from the background, so the session ends rather than silently recording nothing.
        NotificationCenter.default.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            if self?.camera != nil { self?.stop("Stopped: the app left the screen.") }
        }

        removeRequestedFiles()
        if let list = UserDefaults.standard.string(forKey: "queue") { startQueue(list) }
        else if let video = UserDefaults.standard.string(forKey: "video") { startFile(video) }
    }

    /// -remove a.mp4,sessions/a frees space after tools/run_sessions.sh has pulled a session; the Mac has no way to delete
    /// files in the app. Paths stay inside Documents.
    private func removeRequestedFiles() {
        for path in (UserDefaults.standard.string(forKey: "remove") ?? "").split(separator: ",") where !path.contains("..") {
            try? FileManager.default.removeItem(at: documents.appendingPathComponent(String(path)))
        }
    }

    /// An unattended run: each line of the file in Documents is "session|video.mp4|x,y,w,h" (the area is optional).
    /// Finished sessions are skipped, so launching again after a crash carries on from the next unfinished one.
    private func startQueue(_ list: String) {
        let text = (try? String(contentsOf: documents.appendingPathComponent(list), encoding: .utf8)) ?? ""
        queue = text.components(separatedBy: .newlines).filter { !$0.isEmpty }
        runNextInQueue()
    }

    private func runNextInQueue() {
        while !queue.isEmpty {
            let parts = queue.removeFirst().components(separatedBy: "|")
            guard parts.count >= 2 else { continue }
            let done = documents.appendingPathComponent("sessions/\(parts[0])/DONE").path
            if FileManager.default.fileExists(atPath: done) { continue }
            startFile(parts[1], session: parts[0], area: parts.count > 2 ? VisionPose.parseArea(parts[2]) : nil)
            return
        }
        if UserDefaults.standard.string(forKey: "queue") != nil {
            FileManager.default.createFile(atPath: documents.appendingPathComponent("QUEUE_DONE").path, contents: nil)
            status.text = "All videos finished."
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = previewHost.bounds
    }

    private func startOrStop() {
        if pipeline != nil { stop("Stopped.") } else { requestCameraThenStart() }
    }

    private func requestCameraThenStart() {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                if granted { self.startCamera() } else { self.status.text = "Camera permission is needed to film." }
            }
        }
    }

    // ponytail: launch argument only (-area x,y,w,h). Add the drag-to-mark overlay when filming with others in frame.
    private func hittingArea() -> CGRect {
        VisionPose.parseArea(UserDefaults.standard.string(forKey: "area")) ?? CGRect(x: 0, y: 0, width: 1, height: 1)
    }

    private func sessionId(forFileTest: Bool = false) -> String {
        // Only the file test uses the launch argument: a camera run after it must not overwrite its results.
        if forFileTest, let id = UserDefaults.standard.string(forKey: "session") { return id }
        let format = DateFormatter()
        format.dateFormat = "'s'yyyyMMdd-HHmmss"
        return format.string(from: Date())
    }

    private func startCamera() {
        do {
            let current = try Pipeline(id: sessionId(), videoName: "camera", logPose: false, area: hittingArea())
            let source = try CameraSource(pipeline: current, portrait: portrait)
            let layer = AVCaptureVideoPreviewLayer(session: source.session)
            layer.videoGravity = .resizeAspect
            layer.frame = previewHost.bounds
            layer.connection?.videoOrientation = portrait ? .portrait : .landscapeRight
            previewHost.layer.addSublayer(layer)
            preview = layer
            camera = source
            began(current)
            source.start()
        } catch {
            status.text = error.localizedDescription
        }
    }

    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

    private func startFile(_ name: String, session: String? = nil, area: CGRect? = nil) {
        do {
            let current = try Pipeline(id: session ?? sessionId(forFileTest: true), videoName: name, logPose: true, area: area ?? hittingArea())
            let source = FileSource()
            file = source
            began(current)
            source.start(documents.appendingPathComponent(name), pipeline: current) { error in
                DispatchQueue.main.async { self.stop(error.map { "File test failed: \($0)" } ?? "File test finished.") }
            }
        } catch {
            status.text = error.localizedDescription
        }
    }

    private func began(_ current: Pipeline) {
        pipeline = current
        startStop.setTitle("Stop", for: .normal)
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        refresh()
    }

    private func refresh() {
        guard let pipeline else { return }
        let level = UIDevice.current.batteryLevel
        if level >= 0 { pipeline.batteryPct = Double(level) * 100 } // iOS reports this in steps of about 5%
        status.text = pipeline.status
    }

    private func stop(_ message: String) {
        guard let current = pipeline else { return }
        pipeline = nil
        tick?.invalidate()
        let summary = current.status
        startStop.setTitle("Start", for: .normal)
        status.text = "\(message) Saving...\n\(summary)"
        file?.stop()
        file = nil
        let finish = {
            current.finish { [weak self] in
                self?.status.text = "\(message) Saved in \(current.id).\n\(summary)"
                self?.runNextInQueue()
            }
        }
        if let source = camera {
            camera = nil
            source.stop(then: finish)
        } else {
            finish()
        }
        preview?.removeFromSuperlayer()
        preview = nil
    }
}
