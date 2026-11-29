import AVFoundation
import AudioToolbox
import UIKit
import Vision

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

/// The look in docs/UI_SPEC.md.
enum Look {
    static let green = UIColor(red: 0x1F / 255, green: 0x6B / 255, blue: 0x47 / 255, alpha: 1)
    static let greenPale = UIColor(red: 0xE7 / 255, green: 0xF1 / 255, blue: 0xEB / 255, alpha: 1)
    static let text = UIColor(red: 0x14 / 255, green: 0x14 / 255, blue: 0x14 / 255, alpha: 1)
    static let secondary = UIColor(red: 0x6B / 255, green: 0x6B / 255, blue: 0x66 / 255, alpha: 1)
    static let surface = UIColor(red: 0xF6 / 255, green: 0xF6 / 255, blue: 0xF3 / 255, alpha: 1)
    static let hairline = UIColor(red: 0xE4 / 255, green: 0xE4 / 255, blue: 0xDE / 255, alpha: 1)
    static let warning = UIColor(red: 0xB4 / 255, green: 0x69 / 255, blue: 0x1F / 255, alpha: 1)
    static let danger = UIColor(red: 0xB3 / 255, green: 0x26 / 255, blue: 0x1E / 255, alpha: 1)

    static func font(_ size: CGFloat, _ weight: UIFont.Weight = .regular) -> UIFont { .systemFont(ofSize: size, weight: weight) }
    static func numbers(_ size: CGFloat, _ weight: UIFont.Weight = .semibold) -> UIFont { .monospacedDigitSystemFont(ofSize: size, weight: weight) }

    static func card(_ view: UIView, radius: CGFloat = 16) {
        view.backgroundColor = .white
        view.layer.cornerRadius = radius
        view.layer.borderWidth = 0.5
        view.layer.borderColor = hairline.cgColor
        view.clipsToBounds = true
    }

    static func label(_ text: String = "", _ font: UIFont, _ color: UIColor = Look.text) -> UILabel {
        let l = UILabel()
        l.text = text
        l.font = font
        l.textColor = color
        l.translatesAutoresizingMaskIntoConstraints = false
        return l
    }
}

/// Settings a golfer can change. Stored in UserDefaults.
enum Prefs {
    static var sound: Bool {
        get { UserDefaults.standard.object(forKey: "pref.sound") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "pref.sound") }
    }
    static var haptics: Bool {
        get { UserDefaults.standard.object(forKey: "pref.haptics") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "pref.haptics") }
    }
    /// The hitting area as x, y, w, h fractions of the upright frame (y down), or nil for the whole frame.
    static var area: CGRect? {
        get { VisionPose.parseArea(UserDefaults.standard.string(forKey: "pref.area")) }
        set { UserDefaults.standard.set(newValue.map { "\($0.minX),\($0.minY),\($0.width),\($0.height)" }, forKey: "pref.area") }
    }
}

/// Setup, recording and the end card. Launch options for the tests still work: `-video name.mp4 -session id`
/// (file test), `-queue list.txt`, `-remove a,b`, `-area x,y,w,h`, `-portrait YES` (forces portrait).
final class CaptureViewController: UIViewController {
    private let previewHost = UIView()
    private let areaView = AreaView()
    private let topPill = UIView()
    private let topText = Look.label("", Look.font(15, .medium))
    private let heatDot = UIView()
    private let gear = UIButton(type: .system)
    private let pauseButton = UIButton(type: .system) // top left while recording from the camera
    private let pausedCard = UIView()
    private let pausedDetail = Look.label("", Look.font(14, .regular), Look.secondary)
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0
    private let history = UIButton(type: .system) // the "Sessions" handle at the bottom; a swipe up opens it too
    private let startStop = UIButton(type: .custom)
    private let phaseStrip = PhaseStrip()
    private let savedCard = UIView()
    private let savedTitle = Look.label("", Look.font(17, .semibold))
    private let savedTempo = Look.label("", Look.numbers(15, .medium), Look.green)
    private let replayCard = UIView()
    private var replayPlayer: AVQueuePlayer?
    private var replayLooper: AVPlayerLooper?
    private var replayLayer: AVPlayerLayer?
    private var endCard: EndCard?

    private var pipeline: Pipeline?
    private var camera: CameraSource?
    private var setupCamera: CameraSource?
    private var file: FileSource?
    private var preview: AVCaptureVideoPreviewLayer?
    private var tick: Timer?
    private var phaseTick: Timer?
    private var queue: [String] = []
    private var lockedOrientation: UIInterfaceOrientationMask?
    private var startedAt = Date()
    private var startBattery: Float?
    private var peakHeat = ProcessInfo.ThermalState.nominal
    private var setupBusy = false
    private var lastSetupCheck = Date.distantPast
    private let bodyRequest = VNDetectHumanBodyPoseRequest()
    private let forcedPortrait = UserDefaults.standard.bool(forKey: "portrait")
    private var frameSize = CGSize(width: 1920, height: 1080) // the upright frame the camera gives, for the hitting area

    override var prefersStatusBarHidden: Bool { true }
    override var prefersHomeIndicatorAutoHidden: Bool { true }
    override var supportedInterfaceOrientations: UIInterfaceOrientationMask {
        if forcedPortrait { return .portrait }
        return lockedOrientation ?? [.portrait, .landscapeLeft, .landscapeRight]
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        UIApplication.shared.isIdleTimerDisabled = true
        UIDevice.current.isBatteryMonitoringEnabled = true
        if let area = VisionPose.parseArea(UserDefaults.standard.string(forKey: "area")) { Prefs.area = area }
        buildViews()
        WatchLink.shared.onCommand = { [weak self] command in
            guard let self, UIApplication.shared.applicationState == .active, !self.isTestRun else { return }
            if command == "start", self.pipeline == nil, self.startStop.isEnabled { self.startCamera() }
            if command == "stop", self.pipeline != nil { self.stop() }
            if command == "status" { self.sendWatchStatus() }
        }
        WatchLink.shared.activate()

        // The camera can't film from the background, so the session ends rather than silently recording nothing.
        NotificationCenter.default.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            if self?.camera != nil { self?.stop() }
        }

        removeRequestedFiles()
        if let list = UserDefaults.standard.string(forKey: "queue") { startQueue(list) }
        else if let video = UserDefaults.standard.string(forKey: "video") { startFile(video) }
        else { requestCamera { [weak self] in self?.startSetupCamera() } }
    }

    // MARK: Layout

    private func buildViews() {
        for v in [previewHost, areaView, topPill, gear, pauseButton, history, savedCard, replayCard, phaseStrip, startStop, pausedCard] {
            v.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(v)
        }
        areaView.onChange = { rect in Prefs.area = rect }

        topPill.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        topPill.layer.cornerRadius = 20
        heatDot.translatesAutoresizingMaskIntoConstraints = false
        heatDot.layer.cornerRadius = 5
        heatDot.isHidden = true
        topText.textAlignment = .center
        topPill.addSubview(topText)
        topPill.addSubview(heatDot)

        gear.setImage(UIImage(systemName: "gearshape", withConfiguration: UIImage.SymbolConfiguration(pointSize: 18, weight: .medium)), for: .normal)
        gear.tintColor = Look.text
        gear.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        gear.layer.cornerRadius = 20
        gear.addAction(UIAction { [weak self] _ in self?.showSettings() }, for: .touchUpInside)

        pauseButton.setImage(UIImage(systemName: "pause.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        pauseButton.tintColor = Look.text
        pauseButton.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        pauseButton.layer.cornerRadius = 20
        pauseButton.accessibilityLabel = "Pause"
        pauseButton.isHidden = true
        pauseButton.addAction(UIAction { [weak self] _ in self?.pauseOrResume() }, for: .touchUpInside)

        Look.card(pausedCard)
        pausedCard.isHidden = true
        let pausedTitle = Look.label("Paused", Look.font(20, .semibold))
        var viewConfig = UIButton.Configuration.filled()
        viewConfig.title = "View swings"
        viewConfig.baseBackgroundColor = Look.green
        viewConfig.cornerStyle = .capsule
        let viewSwings = UIButton(configuration: viewConfig)
        viewSwings.addAction(UIAction { [weak self] _ in self?.showCurrentSwings() }, for: .touchUpInside)
        var resumeConfig = UIButton.Configuration.gray()
        resumeConfig.title = "Resume"
        resumeConfig.cornerStyle = .capsule
        let resumeButton = UIButton(configuration: resumeConfig)
        resumeButton.addAction(UIAction { [weak self] _ in self?.pauseOrResume() }, for: .touchUpInside)
        let pausedStack = UIStackView(arrangedSubviews: [pausedTitle, pausedDetail, viewSwings, resumeButton])
        pausedStack.axis = .vertical
        pausedStack.alignment = .fill
        pausedStack.spacing = 10
        pausedStack.setCustomSpacing(18, after: pausedDetail)
        pausedTitle.textAlignment = .center
        pausedDetail.textAlignment = .center
        pausedDetail.numberOfLines = 0
        pausedStack.translatesAutoresizingMaskIntoConstraints = false
        pausedCard.addSubview(pausedStack)
        NSLayoutConstraint.activate([
            pausedStack.leadingAnchor.constraint(equalTo: pausedCard.leadingAnchor, constant: 20),
            pausedStack.trailingAnchor.constraint(equalTo: pausedCard.trailingAnchor, constant: -20),
            pausedStack.topAnchor.constraint(equalTo: pausedCard.topAnchor, constant: 20),
            pausedStack.bottomAnchor.constraint(equalTo: pausedCard.bottomAnchor, constant: -20),
            viewSwings.heightAnchor.constraint(equalToConstant: 46),
            resumeButton.heightAnchor.constraint(equalToConstant: 46),
        ])

        var handle = UIButton.Configuration.plain()
        handle.image = UIImage(systemName: "chevron.compact.up", withConfiguration: UIImage.SymbolConfiguration(pointSize: 15, weight: .bold))
        handle.title = "Sessions"
        handle.imagePlacement = .leading
        handle.imagePadding = 6
        handle.baseForegroundColor = Look.text
        handle.background.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        handle.cornerStyle = .capsule
        handle.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { $0.merging(AttributeContainer([.font: Look.font(12, .semibold)])) }
        history.configuration = handle
        history.addAction(UIAction { [weak self] _ in self?.showSessions() }, for: .touchUpInside)
        let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swipedUp))
        swipe.direction = .up
        swipe.delegate = self
        view.addGestureRecognizer(swipe)
        areaView.gestureRecognizers?.forEach { $0.require(toFail: swipe) }

        startStop.layer.cornerRadius = 38
        startStop.titleLabel?.font = Look.font(17, .semibold)
        startStop.addAction(UIAction { [weak self] _ in self?.startOrStop() }, for: .touchUpInside)
        setButton(running: false)

        Look.card(savedCard)
        savedCard.alpha = 0
        let savedStack = UIStackView(arrangedSubviews: [savedTitle, savedTempo])
        savedStack.axis = .vertical
        savedStack.spacing = 2
        savedStack.translatesAutoresizingMaskIntoConstraints = false
        savedCard.addSubview(savedStack)

        Look.card(replayCard)
        replayCard.backgroundColor = .black
        replayCard.alpha = 0

        phaseStrip.alpha = 0

        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            previewHost.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            previewHost.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            previewHost.topAnchor.constraint(equalTo: view.topAnchor),
            previewHost.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            areaView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            areaView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            areaView.topAnchor.constraint(equalTo: view.topAnchor),
            areaView.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            topPill.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            topPill.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            topPill.heightAnchor.constraint(equalToConstant: 40),
            topPill.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -120),
            topText.leadingAnchor.constraint(equalTo: heatDot.trailingAnchor, constant: 8),
            topText.trailingAnchor.constraint(equalTo: topPill.trailingAnchor, constant: -18),
            topText.centerYAnchor.constraint(equalTo: topPill.centerYAnchor),
            heatDot.leadingAnchor.constraint(equalTo: topPill.leadingAnchor, constant: 16),
            heatDot.centerYAnchor.constraint(equalTo: topPill.centerYAnchor),
            heatDot.widthAnchor.constraint(equalToConstant: 10),
            heatDot.heightAnchor.constraint(equalToConstant: 10),

            pauseButton.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            pauseButton.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            pauseButton.widthAnchor.constraint(equalToConstant: 40),
            pauseButton.heightAnchor.constraint(equalToConstant: 40),
            pausedCard.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            pausedCard.centerYAnchor.constraint(equalTo: safe.centerYAnchor),
            pausedCard.widthAnchor.constraint(equalToConstant: 280),
            gear.topAnchor.constraint(equalTo: safe.topAnchor, constant: 12),
            gear.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            gear.widthAnchor.constraint(equalToConstant: 40),
            gear.heightAnchor.constraint(equalToConstant: 40),
            history.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -16),
            history.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),

            startStop.bottomAnchor.constraint(equalTo: safe.bottomAnchor, constant: -20),
            startStop.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            startStop.widthAnchor.constraint(equalToConstant: 76),
            startStop.heightAnchor.constraint(equalToConstant: 76),

            phaseStrip.bottomAnchor.constraint(equalTo: startStop.topAnchor, constant: -16),
            phaseStrip.centerXAnchor.constraint(equalTo: safe.centerXAnchor),
            phaseStrip.widthAnchor.constraint(lessThanOrEqualTo: safe.widthAnchor, constant: -32),

            savedCard.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            savedCard.bottomAnchor.constraint(equalTo: startStop.bottomAnchor),
            savedCard.trailingAnchor.constraint(lessThanOrEqualTo: startStop.leadingAnchor, constant: -12),
            savedStack.leadingAnchor.constraint(equalTo: savedCard.leadingAnchor, constant: 16),
            savedStack.trailingAnchor.constraint(equalTo: savedCard.trailingAnchor, constant: -16),
            savedStack.topAnchor.constraint(equalTo: savedCard.topAnchor, constant: 12),
            savedStack.bottomAnchor.constraint(equalTo: savedCard.bottomAnchor, constant: -12),

            replayCard.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            replayCard.bottomAnchor.constraint(equalTo: startStop.bottomAnchor),
            replayCard.widthAnchor.constraint(equalToConstant: 110),
            replayCard.heightAnchor.constraint(equalToConstant: 160),
        ])
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = previewHost.bounds
        replayLayer?.frame = replayCard.bounds
        areaView.videoRect = videoRect()
    }

    override func viewWillTransition(to size: CGSize, with coordinator: UIViewControllerTransitionCoordinator) {
        super.viewWillTransition(to: size, with: coordinator)
        coordinator.animate(alongsideTransition: nil) { [weak self] _ in
            guard let self, self.pipeline == nil, self.file == nil, self.endCard == nil else { return }
            self.startSetupCamera() // the setup preview follows how the phone is held
        }
    }

    private func setButton(running: Bool) {
        startStop.setTitle(running ? "Stop" : "Start", for: .normal)
        history.isHidden = running
        startStop.setTitleColor(running ? Look.danger : .white, for: .normal)
        startStop.backgroundColor = running ? .white : Look.green
        startStop.layer.borderWidth = running ? 1 : 0
        startStop.layer.borderColor = Look.hairline.cgColor
    }

    private func showTop(_ text: String, color: UIColor = Look.text, heat: Bool = false) {
        topText.text = text
        topText.textColor = color
        heatDot.isHidden = !heat
    }

    // MARK: Camera orientation

    private var heldOrientation: UIInterfaceOrientation { view.window?.windowScene?.interfaceOrientation ?? .portrait }

    private var captureOrientation: AVCaptureVideoOrientation {
        if forcedPortrait { return .portrait }
        switch heldOrientation {
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return .portrait
        }
    }

    /// Where the camera picture sits inside the screen (the preview keeps its aspect ratio).
    private func videoRect() -> CGRect {
        let bounds = previewHost.bounds
        guard bounds.width > 0, frameSize.width > 0 else { return bounds }
        let scale = min(bounds.width / frameSize.width, bounds.height / frameSize.height)
        let size = CGSize(width: frameSize.width * scale, height: frameSize.height * scale)
        return CGRect(x: (bounds.width - size.width) / 2, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
    }

    private func attachPreview(_ session: AVCaptureSession, orientation: AVCaptureVideoOrientation) {
        preview?.removeFromSuperlayer()
        let layer = AVCaptureVideoPreviewLayer(session: session)
        layer.videoGravity = .resizeAspect
        layer.frame = previewHost.bounds
        layer.connection?.videoOrientation = orientation
        previewHost.layer.addSublayer(layer)
        preview = layer
        let portrait = orientation == .portrait || orientation == .portraitUpsideDown
        frameSize = portrait ? CGSize(width: 1080, height: 1920) : CGSize(width: 1920, height: 1080)
        areaView.videoRect = videoRect()
        areaView.area = Prefs.area
    }

    // MARK: Setup

    private func requestCamera(_ then: @escaping () -> Void) {
        AVCaptureDevice.requestAccess(for: .video) { granted in
            DispatchQueue.main.async {
                if granted { then() } else { self.showTop("Camera access is needed to film", color: Look.danger) }
            }
        }
    }

    /// Preview and the setup helper before Start. No recording.
    private func startSetupCamera() {
        setupCamera?.stop(then: {})
        let orientation = captureOrientation
        guard let source = try? CameraSource(pipeline: nil, orientation: orientation, onFrame: { [weak self] pixels in
            self?.checkSetup(pixels)
        }) else { showTop("No camera", color: Look.danger); return }
        setupCamera = source
        attachPreview(source.session, orientation: orientation)
        areaView.isEditable = true
        phaseStrip.alpha = 0
        showTop("Looking for the golfer…", color: Look.secondary)
        source.start()
    }

    /// Twice a second: is a whole body in the frame? Only for the hint; it never blocks Start.
    private func checkSetup(_ pixels: CVPixelBuffer) {
        guard !setupBusy, Date().timeIntervalSince(lastSetupCheck) > 0.5 else { return }
        setupBusy = true
        lastSetupCheck = Date()
        try? VNImageRequestHandler(cvPixelBuffer: pixels).perform([bodyRequest])
        var message = "Looking for the golfer…", ready = false
        for body in bodyRequest.results ?? [] {
            guard let points = try? body.recognizedPoints(.all) else { continue }
            func seen(_ j: VNHumanBodyPoseObservation.JointName) -> Bool { (points[j]?.confidence ?? 0) > 0.3 }
            guard seen(.leftHip) || seen(.rightHip) else { continue }
            if seen(.leftAnkle) || seen(.rightAnkle) { message = "Ready"; ready = true; break }
            message = "Step back, your feet aren't in frame"
        }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.setupBusy = false
            guard self.pipeline == nil, self.setupCamera != nil, self.endCard == nil else { return }
            self.showTop(message, color: ready ? Look.green : Look.text)
        }
    }

    // MARK: Start and stop

    private func startOrStop() {
        if pipeline != nil { stop() } else { startCamera() }
    }

    private func startCamera() {
        endCard?.removeFromSuperview()
        endCard = nil
        let orientation = captureOrientation
        lockedOrientation = maskFor(heldOrientation)
        setNeedsUpdateOfSupportedInterfaceOrientations()
        areaView.isEditable = false
        let begin = { [self] in
            do {
                let current = try Pipeline(id: sessionId(), videoName: "camera", logPose: false, area: Prefs.area ?? CGRect(x: 0, y: 0, width: 1, height: 1))
                let source = try CameraSource(pipeline: current, orientation: orientation)
                attachPreview(source.session, orientation: orientation)
                camera = source
                began(current)
                source.start()
            } catch {
                showTop(error.localizedDescription, color: Look.danger)
            }
        }
        if let setup = setupCamera {
            setupCamera = nil
            setup.stop(then: { DispatchQueue.main.async(execute: begin) })
        } else {
            begin()
        }
    }

    private func maskFor(_ o: UIInterfaceOrientation) -> UIInterfaceOrientationMask {
        switch o {
        case .landscapeLeft: return .landscapeLeft
        case .landscapeRight: return .landscapeRight
        default: return .portrait
        }
    }

    private func sessionId(forFileTest: Bool = false) -> String {
        // Only the file test uses the launch argument: a camera run after it must not overwrite its results.
        if forFileTest, let id = UserDefaults.standard.string(forKey: "session") { return id }
        let format = DateFormatter()
        format.dateFormat = "'s'yyyyMMdd-HHmmss"
        return format.string(from: Date())
    }

    private func began(_ current: Pipeline) {
        pipeline = current
        startedAt = Date()
        startBattery = UIDevice.current.batteryLevel >= 0 ? UIDevice.current.batteryLevel : nil
        peakHeat = ProcessInfo.processInfo.thermalState
        current.onSwingSaved = { [weak self] number, clip, tempo in self?.swingSaved(number, clip, tempo) }
        setButton(running: true)
        pausedTotal = 0
        pausedAt = nil
        pauseButton.isHidden = camera == nil // pause is for the live camera, not the video-file tests
        setPauseIcon(paused: false)
        UIView.animate(withDuration: 0.22) { self.phaseStrip.alpha = 1 }
        tick = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.refresh() }
        phaseTick = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, let p = self.pipeline else { return }
            self.phaseStrip.phase = p.phase
            if p.phase != self.watchPhase {
                self.watchPhase = p.phase
                self.sendWatchStatus()
            }
        }
        refresh()
    }

    private func refresh() {
        guard let pipeline else { return }
        let level = UIDevice.current.batteryLevel
        if level >= 0 { pipeline.batteryPct = Double(level) * 100 } // iOS reports this in steps of about 5%
        let heat = ProcessInfo.processInfo.thermalState
        if heat.rawValue > peakHeat.rawValue { peakHeat = heat }
        let seconds = Int(activeSeconds)
        let swings = pipeline.summary.swings
        if pausedAt != nil {
            let clock = String(format: "%d:%02d", seconds / 60, seconds % 60)
            showTop("Paused  ·  \(clock)  ·  \(swings) \(swings == 1 ? "swing" : "swings")", color: Look.secondary)
            pausedDetail.text = "\(swings) \(swings == 1 ? "swing" : "swings") so far  ·  \(clock) filmed"
            sendWatchStatus()
            return
        }
        let battery = level >= 0 ? "  ·  \(Int((level * 100).rounded()))%" : ""
        let clock = String(format: "%d:%02d", seconds / 60, seconds % 60)
        showTop("\(clock)  ·  \(swings) \(swings == 1 ? "swing" : "swings")\(battery)", heat: true)
        heatDot.backgroundColor = heatColor(heat)
        sendWatchStatus()
    }

    // MARK: Pause

    /// Seconds filmed, without time spent paused.
    private var activeSeconds: TimeInterval {
        Date().timeIntervalSince(startedAt) - pausedTotal - (pausedAt.map { Date().timeIntervalSince($0) } ?? 0)
    }

    private func setPauseIcon(paused: Bool) {
        pauseButton.setImage(UIImage(systemName: paused ? "play.fill" : "pause.fill",
                                     withConfiguration: UIImage.SymbolConfiguration(pointSize: 16, weight: .semibold)), for: .normal)
        pauseButton.accessibilityLabel = paused ? "Resume" : "Pause"
    }

    /// Pause stops the camera (saving battery) once any clip still being finished is saved; the swings so far
    /// can then be viewed. Resume carries on in the same session.
    private func pauseOrResume() {
        guard let current = pipeline, let source = camera else { return }
        if let at = pausedAt {
            pausedTotal += Date().timeIntervalSince(at)
            pausedAt = nil
            pausedCard.isHidden = true
            setPauseIcon(paused: false)
            current.resume()
            source.start()
            UIView.animate(withDuration: 0.22) { self.phaseStrip.alpha = 1 }
            refresh()
            return
        }
        guard !current.isPaused else { return }
        pauseButton.isEnabled = false
        showTop("Pausing…", color: Look.secondary)
        current.pause { [weak self] in
            source.stop(then: {
                DispatchQueue.main.async {
                    guard let self, self.pipeline === current else { return }
                    self.pauseButton.isEnabled = true
                    self.pausedAt = Date()
                    self.setPauseIcon(paused: true)
                    self.phaseStrip.phase = "idle"
                    self.phaseStrip.alpha = 0
                    self.pausedCard.isHidden = false
                    self.refresh()
                }
            })
        }
    }

    private func showCurrentSwings() {
        guard let current = pipeline, presentedViewController == nil else { return }
        guard let session = SavedSession.load(current.dir), !session.swings.isEmpty else {
            pausedDetail.text = "No swings saved yet."
            return
        }
        let nav = UINavigationController(rootViewController: SessionViewController(session))
        nav.navigationBar.tintColor = Look.green
        let close = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak nav] _ in nav?.dismiss(animated: true) })
        nav.viewControllers.first?.navigationItem.rightBarButtonItem = close
        present(nav, animated: true)
    }

    // MARK: Apple Watch

    private var watchPhase = "idle"

    /// Live status for the companion watch app. `ended` is the session that just stopped.
    private func sendWatchStatus(ended: Pipeline? = nil) {
        var m: [String: AnyHashable] = ["type": "status", "running": pipeline != nil,
                                        "heat": ProcessInfo.processInfo.thermalState.rawValue]
        if let p = pipeline ?? ended {
            m["swings"] = p.summary.swings
            m["secs"] = Int(activeSeconds)
        }
        if let p = pipeline { m["phase"] = pausedAt != nil ? "paused" : p.phase }
        let level = UIDevice.current.batteryLevel
        if level >= 0 { m["battery"] = Int((level * 100).rounded()) }
        WatchLink.shared.send(m)
    }

    private func heatColor(_ s: ProcessInfo.ThermalState) -> UIColor {
        switch s {
        case .serious: return Look.warning
        case .critical: return Look.danger
        default: return Look.green
        }
    }

    private func swingSaved(_ number: Int, _ clip: URL, _ tempo: Double?) {
        savedTitle.text = "Swing \(number) saved"
        savedTempo.text = tempo.map { String(format: "Tempo ≈ %.1f : 1", $0) } ?? ""
        savedTempo.isHidden = tempo == nil
        if Prefs.haptics { UINotificationFeedbackGenerator().notificationOccurred(.success) }
        if Prefs.sound { AudioServicesPlaySystemSound(1104) }
        var watch: [String: AnyHashable] = ["type": "swing", "n": number]
        if let tempo { watch["tempo"] = tempo }
        WatchLink.shared.send(watch)
        savedCard.transform = CGAffineTransform(translationX: 0, y: 16)
        UIView.animate(withDuration: 0.22, delay: 0, options: .curveEaseOut) {
            self.savedCard.alpha = 1
            self.savedCard.transform = .identity
        }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideSaved), object: nil)
        perform(#selector(hideSaved), with: nil, afterDelay: 3)
        replay(clip)
    }

    @objc private func hideSaved() {
        UIView.animate(withDuration: 0.25) { self.savedCard.alpha = 0 }
    }

    /// Instant replay (bonus B1): the saved clip loops muted at half speed in a corner for about 6 s.
    private func replay(_ clip: URL) {
        replayPlayer?.pause()
        replayLayer?.removeFromSuperlayer()
        let player = AVQueuePlayer()
        player.isMuted = true
        replayLooper = AVPlayerLooper(player: player, templateItem: AVPlayerItem(url: clip))
        let layer = AVPlayerLayer(player: player)
        layer.videoGravity = .resizeAspectFill
        layer.frame = replayCard.bounds
        replayCard.layer.addSublayer(layer)
        replayLayer = layer
        replayPlayer = player
        player.playImmediately(atRate: 0.5)
        UIView.animate(withDuration: 0.22) { self.replayCard.alpha = 1 }
        NSObject.cancelPreviousPerformRequests(withTarget: self, selector: #selector(hideReplay), object: nil)
        perform(#selector(hideReplay), with: nil, afterDelay: 6)
    }

    @objc private func hideReplay() {
        UIView.animate(withDuration: 0.3, animations: { self.replayCard.alpha = 0 }) { _ in
            self.replayPlayer?.pause()
            self.replayLayer?.removeFromSuperlayer()
            self.replayPlayer = nil
            self.replayLooper = nil
            self.replayLayer = nil
        }
    }

    private func stop(_ message: String? = nil) {
        guard let current = pipeline else { return }
        pipeline = nil
        tick?.invalidate()
        phaseTick?.invalidate()
        watchPhase = "idle"
        sendWatchStatus(ended: current)
        pausedAt = nil
        pauseButton.isHidden = true
        pausedCard.isHidden = true
        phaseStrip.phase = "idle"
        setButton(running: false)
        startStop.isEnabled = false
        showTop("Saving…", color: Look.secondary)
        file?.stop()
        file = nil
        let endBattery = UIDevice.current.batteryLevel
        let finish = { [weak self] in
            current.finish { [weak self] in
                guard let self else { return }
                self.startStop.isEnabled = true
                if self.isTestRun {
                    self.showTop(message ?? "Saved in \(current.id)")
                    self.runNextInQueue()
                    return
                }
                self.lockedOrientation = nil
                self.setNeedsUpdateOfSupportedInterfaceOrientations()
                self.showEndCard(current, endBattery: endBattery)
            }
        }
        if let source = camera {
            camera = nil
            source.stop(then: finish)
        } else {
            finish()
        }
    }

    private var isTestRun: Bool { UserDefaults.standard.string(forKey: "queue") != nil || UserDefaults.standard.string(forKey: "video") != nil }

    // MARK: End card

    private func showEndCard(_ session: Pipeline, endBattery: Float) {
        let s = session.summary
        let clipBytes = (try? FileManager.default.contentsOfDirectory(at: session.dir.appendingPathComponent("clips"), includingPropertiesForKeys: [.fileSizeKey]))?
            .filter { $0.lastPathComponent.hasPrefix("swing_") }
            .compactMap { try? $0.resourceValues(forKeys: [.fileSizeKey]).fileSize }.reduce(0, +) ?? 0
        let tempo = s.tempos.isEmpty ? "–" : String(format: "%.1f : 1", s.tempos.reduce(0, +) / Double(s.tempos.count))
        let battery = startBattery.flatMap { start in endBattery >= 0 ? "\(Int(((start - endBattery) * 100).rounded()))%" : nil } ?? "–"
        let share = s.fullMb > 0 ? String(format: "%.0f of %.0f MB", Double(clipBytes) / 1e6, s.fullMb) : "–"
        let card = EndCard(stats: [
            ("Swings", "\(s.swings)"),
            ("Duration", String(format: "%d:%02d", Int(s.seconds) / 60, Int(s.seconds) % 60)),
            ("Average tempo", tempo),
            ("Battery used", battery),
            ("Peak heat", heatName(peakHeat)),
            ("Clips kept", share),
        ])
        card.onShare = { [weak self, weak card] in
            guard let self, let card else { return }
            let image = UIGraphicsImageRenderer(bounds: card.panel.bounds).image { card.panel.layer.render(in: $0.cgContext) }
            let sheet = UIActivityViewController(activityItems: [image], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = card.panel
            self.present(sheet, animated: true)
        }
        card.onNew = { [weak self] in
            self?.endCard?.removeFromSuperview()
            self?.endCard = nil
            self?.startSetupCamera()
        }
        card.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(card)
        NSLayoutConstraint.activate([
            card.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            card.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            card.topAnchor.constraint(equalTo: view.topAnchor),
            card.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        endCard = card
        showTop("Session saved", color: Look.green)
        card.alpha = 0
        UIView.animate(withDuration: 0.25) { card.alpha = 1 }
    }

    private func heatName(_ s: ProcessInfo.ThermalState) -> String {
        switch s {
        case .nominal: return "Normal"
        case .fair: return "Fair"
        case .serious: return "Serious"
        case .critical: return "Critical"
        @unknown default: return "–"
        }
    }

    // MARK: Settings

    private func showSessions() {
        guard pipeline == nil, presentedViewController == nil else { return }
        let nav = UINavigationController(rootViewController: SessionsViewController())
        nav.navigationBar.prefersLargeTitles = true
        nav.navigationBar.tintColor = Look.green
        present(nav, animated: true)
    }

    @objc private func swipedUp() { showSessions() }

    private func showSettings() {
        let sheet = SettingsViewController()
        sheet.onResetArea = { [weak self] in
            Prefs.area = nil
            self?.areaView.area = nil
        }
        if let s = sheet.sheetPresentationController { s.detents = [.medium()]; s.prefersGrabberVisible = true }
        present(sheet, animated: true)
    }

    // MARK: File tests (tools/run_sessions.sh)

    private var documents: URL { FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0] }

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
            showTop("All videos finished")
        }
    }

    private func startFile(_ name: String, session: String? = nil, area: CGRect? = nil) {
        do {
            let current = try Pipeline(id: session ?? sessionId(forFileTest: true), videoName: name, logPose: true,
                                       area: area ?? VisionPose.parseArea(UserDefaults.standard.string(forKey: "area")) ?? CGRect(x: 0, y: 0, width: 1, height: 1))
            let source = FileSource()
            file = source
            began(current)
            source.start(documents.appendingPathComponent(name), pipeline: current) { error in
                DispatchQueue.main.async { self.stop(error.map { "File test failed: \($0)" } ?? "File test finished") }
            }
        } catch {
            showTop(error.localizedDescription, color: Look.danger)
        }
    }
}

// MARK: - Pieces

/// Address · Backswing · Top · Downswing · Finish, lit from the swing rule's phase.
final class PhaseStrip: UIView {
    private let names = ["Address", "Backswing", "Top", "Downswing", "Finish"]
    private var chips: [UILabel] = []

    var phase = "idle" {
        didSet {
            guard phase != oldValue else { return }
            let lit: Int
            switch phase {
            case "backswing": lit = 2
            case "downswing": lit = 4
            case "follow": lit = 5
            default: lit = 0
            }
            UIView.animate(withDuration: 0.15) {
                for (i, chip) in self.chips.enumerated() {
                    let on = i < lit
                    chip.backgroundColor = on ? Look.green : Look.surface
                    chip.textColor = on ? .white : Look.secondary
                }
            }
        }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = UIColor.white.withAlphaComponent(0.94)
        layer.cornerRadius = 22
        let stack = UIStackView()
        stack.spacing = 6
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        for name in names {
            let chip = PaddedLabel()
            chip.text = name
            chip.font = Look.font(13, .medium)
            chip.textColor = Look.secondary
            chip.backgroundColor = Look.surface
            chip.layer.cornerRadius = 14
            chip.clipsToBounds = true
            chip.textAlignment = .center
            chip.adjustsFontSizeToFitWidth = true
            chip.minimumScaleFactor = 0.7
            chips.append(chip)
            stack.addArrangedSubview(chip)
        }
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
            heightAnchor.constraint(equalToConstant: 44),
        ])
    }

    required init?(coder: NSCoder) { fatalError() }
}

final class PaddedLabel: UILabel {
    override var intrinsicContentSize: CGSize {
        let s = super.intrinsicContentSize
        return CGSize(width: s.width + 20, height: 28)
    }
}

/// Drag to mark where the golfer stands. Stored as fractions of the upright frame.
final class AreaView: UIView {
    var videoRect = CGRect.zero { didSet { setNeedsDisplay() } }
    var area: CGRect? { didSet { setNeedsDisplay() } }
    var isEditable = false { didSet { isUserInteractionEnabled = isEditable; setNeedsDisplay() } }
    var onChange: ((CGRect?) -> Void)?
    private var dragStart: CGPoint?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .clear
        contentMode = .redraw
        isUserInteractionEnabled = false
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(pan(_:))))
    }

    required init?(coder: NSCoder) { fatalError() }

    @objc private func pan(_ g: UIPanGestureRecognizer) {
        guard videoRect.width > 0 else { return }
        let p = g.location(in: self)
        switch g.state {
        case .began: dragStart = CGPoint(x: p.x - g.translation(in: self).x, y: p.y - g.translation(in: self).y)
        case .changed, .ended:
            guard let start = dragStart else { return }
            let r = CGRect(x: min(start.x, p.x), y: min(start.y, p.y), width: abs(p.x - start.x), height: abs(p.y - start.y))
                .intersection(videoRect)
            guard r.width > 20, r.height > 20 else { return }
            area = CGRect(x: (r.minX - videoRect.minX) / videoRect.width, y: (r.minY - videoRect.minY) / videoRect.height,
                          width: r.width / videoRect.width, height: r.height / videoRect.height)
            if g.state == .ended { onChange?(area) }
        default: break
        }
    }

    override func draw(_ rect: CGRect) {
        guard let area, videoRect.width > 0 else { return }
        let r = CGRect(x: videoRect.minX + area.minX * videoRect.width, y: videoRect.minY + area.minY * videoRect.height,
                       width: area.width * videoRect.width, height: area.height * videoRect.height)
        let path = UIBezierPath(roundedRect: r, cornerRadius: 12)
        path.lineWidth = 2
        if isEditable { path.setLineDash([8, 6], count: 2, phase: 0) }
        UIColor.white.withAlphaComponent(0.9).setStroke()
        path.stroke()
    }
}

/// The end-of-session card.
final class EndCard: UIView {
    let panel = UIView()
    var onShare: (() -> Void)?
    var onNew: (() -> Void)?

    init(stats: [(String, String)]) {
        super.init(frame: .zero)
        backgroundColor = UIColor.black.withAlphaComponent(0.35)
        Look.card(panel, radius: 24)
        panel.translatesAutoresizingMaskIntoConstraints = false
        addSubview(panel)

        let title = Look.label("Session saved", Look.font(22, .semibold))
        let sub = Look.label(DateFormatter.localizedString(from: Date(), dateStyle: .medium, timeStyle: .short), Look.font(13), Look.secondary)
        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 12
        for pair in stride(from: 0, to: stats.count, by: 2) {
            let row = UIStackView()
            row.distribution = .fillEqually
            row.spacing = 12
            for (name, value) in stats[pair..<min(pair + 2, stats.count)] {
                let box = UIView()
                box.backgroundColor = Look.surface
                box.layer.cornerRadius = 14
                let n = Look.label(name, Look.font(12), Look.secondary)
                let v = Look.label(value, Look.numbers(name == "Swings" ? 34 : 20), name == "Swings" ? Look.green : Look.text)
                v.adjustsFontSizeToFitWidth = true
                v.minimumScaleFactor = 0.6
                box.addSubview(n)
                box.addSubview(v)
                NSLayoutConstraint.activate([
                    n.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
                    n.topAnchor.constraint(equalTo: box.topAnchor, constant: 12),
                    v.leadingAnchor.constraint(equalTo: box.leadingAnchor, constant: 14),
                    v.trailingAnchor.constraint(equalTo: box.trailingAnchor, constant: -14),
                    v.topAnchor.constraint(equalTo: n.bottomAnchor, constant: 4),
                    v.bottomAnchor.constraint(equalTo: box.bottomAnchor, constant: -12),
                ])
                row.addArrangedSubview(box)
            }
            grid.addArrangedSubview(row)
        }
        let share = pill("Share", filled: true) { [weak self] in self?.onShare?() }
        let again = pill("New session", filled: false) { [weak self] in self?.onNew?() }
        let buttons = UIStackView(arrangedSubviews: [again, share])
        buttons.distribution = .fillEqually
        buttons.spacing = 12

        let stack = UIStackView(arrangedSubviews: [title, sub, grid, buttons])
        stack.axis = .vertical
        stack.spacing = 6
        stack.setCustomSpacing(20, after: sub)
        stack.setCustomSpacing(20, after: grid)
        stack.translatesAutoresizingMaskIntoConstraints = false
        panel.addSubview(stack)
        NSLayoutConstraint.activate([
            panel.centerXAnchor.constraint(equalTo: centerXAnchor),
            panel.centerYAnchor.constraint(equalTo: centerYAnchor),
            panel.widthAnchor.constraint(equalToConstant: 340),
            stack.leadingAnchor.constraint(equalTo: panel.leadingAnchor, constant: 22),
            stack.trailingAnchor.constraint(equalTo: panel.trailingAnchor, constant: -22),
            stack.topAnchor.constraint(equalTo: panel.topAnchor, constant: 22),
            stack.bottomAnchor.constraint(equalTo: panel.bottomAnchor, constant: -22),
            buttons.heightAnchor.constraint(equalToConstant: 48),
        ])
    }

    private func pill(_ title: String, filled: Bool, _ action: @escaping () -> Void) -> UIButton {
        let b = UIButton(type: .system)
        b.setTitle(title, for: .normal)
        b.titleLabel?.font = Look.font(16, .semibold)
        b.setTitleColor(filled ? .white : Look.text, for: .normal)
        b.backgroundColor = filled ? Look.green : Look.surface
        b.layer.cornerRadius = 24
        b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        return b
    }

    required init?(coder: NSCoder) { fatalError() }
}

/// Sound, haptics, hitting area.
final class SettingsViewController: UIViewController {
    var onResetArea: (() -> Void)?

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        let title = Look.label("Settings", Look.font(22, .semibold))
        let sound = row("Sound when a swing is saved", Prefs.sound) { Prefs.sound = $0 }
        let haptics = row("Vibrate when a swing is saved", Prefs.haptics) { Prefs.haptics = $0 }
        let reset = UIButton(type: .system)
        reset.setTitle("Reset hitting area", for: .normal)
        reset.titleLabel?.font = Look.font(16, .medium)
        reset.setTitleColor(Look.green, for: .normal)
        reset.contentHorizontalAlignment = .leading
        reset.addAction(UIAction { [weak self] _ in self?.onResetArea?(); self?.dismiss(animated: true) }, for: .touchUpInside)
        let hint = Look.label("Before Start, drag on the picture to mark where the golfer stands.", Look.font(13), Look.secondary)
        hint.numberOfLines = 0
        let stack = UIStackView(arrangedSubviews: [title, sound, haptics, reset, hint])
        stack.axis = .vertical
        stack.spacing = 18
        stack.setCustomSpacing(24, after: title)
        stack.setCustomSpacing(4, after: reset)
        stack.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.leadingAnchor, constant: 24),
            stack.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -24),
            stack.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 28),
        ])
    }

    private func row(_ text: String, _ on: Bool, _ changed: @escaping (Bool) -> Void) -> UIView {
        let label = Look.label(text, Look.font(16))
        let toggle = UISwitch()
        toggle.isOn = on
        toggle.onTintColor = Look.green
        toggle.addAction(UIAction { _ in changed(toggle.isOn) }, for: .valueChanged)
        let row = UIStackView(arrangedSubviews: [label, toggle])
        row.alignment = .center
        return row
    }
}

/// A swipe up opens the sessions page, but only from the lower part of the screen, so it doesn't fight
/// drawing the hitting area, and only before Start.
extension CaptureViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        g is UISwipeGestureRecognizer ? touch.location(in: view).y > view.bounds.height * 0.7 : true
    }
}
