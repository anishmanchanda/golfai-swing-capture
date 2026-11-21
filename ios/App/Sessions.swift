import AVKit
import UIKit

/// The sessions page: every saved session, its swings, and each swing with its 8 events.
/// Reads the swings.json the pipeline already writes; changes nothing but deleting a session.

let eventKeys = ["address", "toe_up", "mid_backswing", "top", "mid_downswing", "impact", "mid_follow_through", "finish"]
let eventNames = ["Address", "Toe-up", "Mid-back", "Top", "Mid-down", "Impact", "Follow", "Finish"]

struct SavedSession {
    struct Swing {
        let number: Int
        let clip: URL
        let startMs: Int64
        let tempo: Double?
        let shortFinish: Bool
        let events: [Int64?]   // session time, in eventKeys order
        let swingNet: [Int64?]?

        /// Seconds into the clip file: the clip starts at startMs.
        func clipTime(_ ms: Int64) -> Double { Double(ms - startMs) / 1000 }
        var impactClipTime: Double { events[5].map(clipTime) ?? 0 }
    }
    let dir: URL
    let date: Date
    let durationMs: Int64
    let swings: [Swing]

    static func all() -> [SavedSession] {
        let root = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("sessions")
        let dirs = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.creationDateKey])) ?? []
        return dirs.compactMap(load).sorted { $0.date > $1.date }
    }

    static func load(_ dir: URL) -> SavedSession? {
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("swings.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        func ms(_ v: Any?) -> Int64? { (v as? NSNumber)?.int64Value }
        let swings = zip(0..., json["swings"] as? [[String: Any]] ?? []).compactMap { i, s -> Swing? in
            guard let clip = s["clip_path"] as? String else { return nil }
            let id = (s["swing_id"] as? String).flatMap { Int($0.filter(\.isNumber)) } ?? (i + 1)
            let events = s["events"] as? [String: [String: Any]] ?? [:]
            let net = ((s["x_swingnet"] as? [String: Any])?["events_ms"] as? [String: Any]).map { e in eventKeys.map { ms(e[$0]) } }
            return Swing(number: id, clip: dir.appendingPathComponent(clip), startMs: ms(s["start_ms"]) ?? 0,
                         tempo: s["x_tempo"] as? Double, shortFinish: s["x_short_finish"] as? Bool ?? false,
                         events: eventKeys.map { ms(events[$0]?["t_ms"]) }, swingNet: net)
        }
        let date = (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        return SavedSession(dir: dir, date: date, durationMs: ms(json["duration_ms"]) ?? 0, swings: swings)
    }

    var averageTempo: Double? {
        let t = swings.compactMap(\.tempo)
        return t.isEmpty ? nil : t.reduce(0, +) / Double(t.count)
    }
}

private func clock(_ ms: Int64) -> String { String(format: "%d:%02d", Int(ms / 60000), Int(ms / 1000) % 60) }
private func tempoText(_ t: Double?) -> String { t.map { String(format: "%.1f : 1", $0) } ?? "–" }
private let dateFormat: DateFormatter = {
    let f = DateFormatter()
    f.dateStyle = .medium
    f.timeStyle = .short
    return f
}()

/// Frame at a clip time, cached.
enum Thumbs {
    private static let cache = NSCache<NSString, UIImage>()
    static func load(_ url: URL, at seconds: Double, into view: UIImageView) {
        let key = "\(url.path)#\(seconds)" as NSString
        if let hit = cache.object(forKey: key) { view.image = hit; return }
        let gen = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        gen.appliesPreferredTrackTransform = true
        gen.maximumSize = CGSize(width: 480, height: 480)
        gen.requestedTimeToleranceBefore = .zero
        gen.requestedTimeToleranceAfter = CMTime(value: 1, timescale: 30)
        let time = NSValue(time: CMTime(seconds: max(0, seconds), preferredTimescale: 600))
        view.accessibilityIdentifier = key as String
        gen.generateCGImagesAsynchronously(forTimes: [time]) { _, image, _, _, _ in
            guard let image else { return }
            let ui = UIImage(cgImage: image)
            cache.setObject(ui, forKey: key)
            DispatchQueue.main.async { if view.accessibilityIdentifier == key as String { view.image = ui } }
        }
    }
}

// MARK: Sessions list

final class SessionsViewController: UITableViewController {
    private var sessions: [SavedSession] = []

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Sessions"
        navigationItem.largeTitleDisplayMode = .always
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        view.tintColor = Look.green
        tableView.backgroundColor = Look.surface
        tableView.rowHeight = 84
        sessions = SavedSession.all()
        if sessions.isEmpty {
            let empty = Look.label("No sessions yet. Press Start to record one.", Look.font(15), Look.secondary)
            empty.textAlignment = .center
            tableView.backgroundView = empty
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sessions.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let s = sessions[indexPath.row]
        let cell = UITableViewCell(style: .subtitle, reuseIdentifier: nil)
        var config = cell.defaultContentConfiguration()
        config.text = dateFormat.string(from: s.date)
        config.textProperties.font = Look.font(17, .semibold)
        config.secondaryText = "\(s.swings.count) swings  ·  \(clock(s.durationMs))  ·  tempo \(tempoText(s.averageTempo))"
        config.secondaryTextProperties.color = Look.secondary
        config.secondaryTextProperties.font = Look.numbers(14, .regular)
        config.textToSecondaryTextVerticalPadding = 6
        config.image = UIImage(systemName: "figure.golf")
        config.imageProperties.tintColor = Look.green
        config.imageProperties.reservedLayoutSize = CGSize(width: 44, height: 44)
        cell.contentConfiguration = config
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        navigationController?.pushViewController(SessionViewController(sessions[indexPath.row]), animated: true)
    }

    override func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? {
        let delete = UIContextualAction(style: .destructive, title: "Delete") { [weak self] _, _, done in
            guard let self else { return done(false) }
            let alert = UIAlertController(title: "Delete this session?", message: "Its clips are removed from the phone.", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "Cancel", style: .cancel) { _ in done(false) })
            alert.addAction(UIAlertAction(title: "Delete", style: .destructive) { _ in
                try? FileManager.default.removeItem(at: self.sessions[indexPath.row].dir)
                self.sessions.remove(at: indexPath.row)
                tableView.deleteRows(at: [indexPath], with: .automatic)
                done(true)
            })
            self.present(alert, animated: true)
        }
        return UISwipeActionsConfiguration(actions: [delete])
    }
}

// MARK: One session: summary and a grid of swings

final class SessionViewController: UIViewController, UICollectionViewDataSource, UICollectionViewDelegate {
    private let session: SavedSession
    private var collection: UICollectionView!

    init(_ session: SavedSession) {
        self.session = session
        super.init(nibName: nil, bundle: nil)
        title = dateFormat.string(from: session.date)
        navigationItem.largeTitleDisplayMode = .never
    }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = Look.surface
        let layout = UICollectionViewCompositionalLayout { _, env in
            let columns = env.container.effectiveContentSize.width > 600 ? 4 : 2
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .estimated(230)))
            item.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(230)), subitems: Array(repeating: item, count: columns))
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 24, trailing: 14)
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(110)),
                                                                     elementKind: UICollectionView.elementKindSectionHeader, alignment: .top)
            section.boundarySupplementaryItems = [header]
            return section
        }
        collection = UICollectionView(frame: view.bounds, collectionViewLayout: layout)
        collection.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        collection.backgroundColor = Look.surface
        collection.dataSource = self
        collection.delegate = self
        collection.register(SwingCell.self, forCellWithReuseIdentifier: "swing")
        collection.register(StatsHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "stats")
        view.addSubview(collection)
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { session.swings.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "swing", for: indexPath) as! SwingCell
        cell.show(session.swings[indexPath.item])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "stats", for: indexPath) as! StatsHeader
        header.show([("Swings", "\(session.swings.count)"), ("Duration", clock(session.durationMs)), ("Avg tempo", tempoText(session.averageTempo))])
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        navigationController?.pushViewController(SwingViewController(session.swings, index: indexPath.item), animated: true)
    }
}

private final class StatsHeader: UICollectionReusableView {
    private let stack = UIStackView()
    override init(frame: CGRect) {
        super.init(frame: frame)
        Look.card(stack)
        stack.distribution = .fillEqually
        stack.isLayoutMarginsRelativeArrangement = true
        stack.directionalLayoutMargins = NSDirectionalEdgeInsets(top: 16, leading: 8, bottom: 16, trailing: 8)
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 4),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ stats: [(String, String)]) {
        stack.arrangedSubviews.forEach { $0.removeFromSuperview() }
        for (name, value) in stats {
            let v = Look.label(value, Look.numbers(26))
            let n = Look.label(name, Look.font(12), Look.secondary)
            let col = UIStackView(arrangedSubviews: [v, n])
            col.axis = .vertical
            col.alignment = .center
            col.spacing = 2
            stack.addArrangedSubview(col)
        }
    }
}

private final class SwingCell: UICollectionViewCell {
    private let thumb = UIImageView()
    private let title = Look.label("", Look.font(15, .semibold))
    private let detail = Look.label("", Look.numbers(13, .regular), Look.secondary)
    private let badge = Look.label("", Look.font(11, .medium), Look.secondary)

    override init(frame: CGRect) {
        super.init(frame: frame)
        Look.card(contentView)
        contentView.clipsToBounds = true
        thumb.contentMode = .scaleAspectFill
        thumb.clipsToBounds = true
        thumb.backgroundColor = Look.hairline
        badge.backgroundColor = Look.surface
        badge.layer.cornerRadius = 8
        badge.clipsToBounds = true
        badge.textAlignment = .center
        let text = UIStackView(arrangedSubviews: [title, detail])
        text.axis = .vertical
        text.spacing = 2
        for v in [thumb, text, badge] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
        NSLayoutConstraint.activate([
            thumb.topAnchor.constraint(equalTo: contentView.topAnchor),
            thumb.leadingAnchor.constraint(equalTo: contentView.leadingAnchor),
            thumb.trailingAnchor.constraint(equalTo: contentView.trailingAnchor),
            thumb.heightAnchor.constraint(equalTo: thumb.widthAnchor, multiplier: 1.25),
            text.topAnchor.constraint(equalTo: thumb.bottomAnchor, constant: 10),
            text.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 12),
            text.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -12),
            text.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -12),
            badge.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            badge.leadingAnchor.constraint(equalTo: contentView.leadingAnchor, constant: 8),
            badge.heightAnchor.constraint(equalToConstant: 20),
            badge.widthAnchor.constraint(equalToConstant: 86),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ s: SavedSession.Swing) {
        thumb.image = nil
        Thumbs.load(s.clip, at: s.impactClipTime, into: thumb)
        title.text = "Swing \(s.number)"
        detail.text = "\(clock(s.events[5] ?? s.startMs))  ·  \(tempoText(s.tempo))"
        badge.text = "Short finish"
        badge.isHidden = !s.shortFinish
    }
}

// MARK: One swing: the clip with its 8 events

final class SwingViewController: UIViewController {
    private let swings: [SavedSession.Swing]
    private var index: Int
    private var swing: SavedSession.Swing { swings[index] }
    private let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    private let videoHost = UIView()
    private let timeline = Timeline()
    private let playButton = UIButton(type: .system)
    private let speed = UISegmentedControl(items: ["0.25×", "0.5×", "1×"])
    private let source = UISegmentedControl(items: ["Rule", "SwingNet"])
    private let info = Look.label("", Look.numbers(14, .regular), Look.secondary)
    private var chips: [UIButton] = []
    private var observer: Any?
    private var playing = true
    private let rates: [Float] = [0.25, 0.5, 1]

    private var events: [Int64?] { source.selectedSegmentIndex == 1 ? (swing.swingNet ?? swing.events) : swing.events }

    init(_ swings: [SavedSession.Swing], index: Int) {
        self.swings = swings
        self.index = index
        super.init(nibName: nil, bundle: nil)
        navigationItem.largeTitleDisplayMode = .never
    }
    required init?(coder: NSCoder) { fatalError() }

    deinit { if let observer { player.removeTimeObserver(observer) } }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .white
        view.tintColor = Look.green

        videoHost.backgroundColor = .black
        videoHost.layer.cornerRadius = 16
        videoHost.clipsToBounds = true
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        videoHost.layer.addSublayer(playerLayer)
        videoHost.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(togglePlay)))
        player.isMuted = true

        timeline.onScrub = { [weak self] fraction in self?.scrub(to: fraction) }

        func iconButton(_ name: String, _ action: @escaping () -> Void) -> UIButton {
            let b = UIButton(type: .system)
            b.setImage(UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 20, weight: .semibold)), for: .normal)
            b.tintColor = Look.text
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
            b.widthAnchor.constraint(equalToConstant: 44).isActive = true
            return b
        }
        playButton.tintColor = Look.text
        playButton.addAction(UIAction { [weak self] _ in self?.togglePlay() }, for: .touchUpInside)
        playButton.widthAnchor.constraint(equalToConstant: 44).isActive = true
        speed.selectedSegmentIndex = 1
        speed.selectedSegmentTintColor = Look.greenPale
        speed.addAction(UIAction { [weak self] _ in self?.applyRate() }, for: .valueChanged)
        let back = iconButton("backward.frame.fill") { [weak self] in self?.step(-1) }
        let forward = iconButton("forward.frame.fill") { [weak self] in self?.step(1) }
        let controls = UIStackView(arrangedSubviews: [back, playButton, forward, UIView(), speed])
        controls.alignment = .center
        controls.spacing = 4

        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 8
        grid.distribution = .fillEqually
        for row in 0..<2 {
            let line = UIStackView()
            line.spacing = 8
            line.distribution = .fillEqually
            for col in 0..<4 {
                let i = row * 4 + col
                let chip = UIButton(type: .custom)
                chip.layer.cornerRadius = 12
                chip.titleLabel?.numberOfLines = 2
                chip.titleLabel?.textAlignment = .center
                chip.addAction(UIAction { [weak self] _ in self?.jump(to: i) }, for: .touchUpInside)
                chips.append(chip)
                line.addArrangedSubview(chip)
            }
            grid.addArrangedSubview(line)
        }

        source.selectedSegmentIndex = 0
        source.addAction(UIAction { [weak self] _ in self?.refreshEvents() }, for: .valueChanged)
        let eventsTitle = Look.label("Events", Look.font(17, .semibold))
        let eventsHeader = UIStackView(arrangedSubviews: [eventsTitle, UIView(), source])
        eventsHeader.alignment = .center

        let stack = UIStackView(arrangedSubviews: [videoHost, timeline, controls, info, eventsHeader, grid])
        stack.axis = .vertical
        stack.spacing = 12
        stack.setCustomSpacing(4, after: videoHost)
        stack.setCustomSpacing(20, after: info)
        stack.translatesAutoresizingMaskIntoConstraints = false
        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        view.addSubview(scroll)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor, constant: 8),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor, constant: -24),
            stack.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            stack.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            videoHost.heightAnchor.constraint(equalTo: safe.heightAnchor, multiplier: 0.52),
            timeline.heightAnchor.constraint(equalToConstant: 36),
            grid.heightAnchor.constraint(equalToConstant: 116),
        ])

        let up = UIBarButtonItem(image: UIImage(systemName: "chevron.up"), primaryAction: UIAction { [weak self] _ in self?.show(-1) })
        let down = UIBarButtonItem(image: UIImage(systemName: "chevron.down"), primaryAction: UIAction { [weak self] _ in self?.show(1) })
        let share = UIBarButtonItem(systemItem: .action, primaryAction: UIAction { [weak self] _ in
            guard let self else { return }
            let sheet = UIActivityViewController(activityItems: [self.swing.clip], applicationActivities: nil)
            sheet.popoverPresentationController?.sourceView = self.videoHost
            self.present(sheet, animated: true)
        })
        navigationItem.rightBarButtonItems = [share, down, up]

        observer = player.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 30), queue: .main) { [weak self] _ in self?.tick() }
        NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: nil, queue: .main) { [weak self] note in
            guard let self, (note.object as? AVPlayerItem) === self.player.currentItem, self.playing else { return }
            self.player.seek(to: .zero)
            self.applyRate()
        }
        show(0)
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        playerLayer.frame = videoHost.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        player.pause()
    }

    /// Shows the swing `delta` away from the current one (0 = the current one).
    private func show(_ delta: Int) {
        index = min(max(index + delta, 0), swings.count - 1)
        title = "Swing \(swing.number)"
        navigationItem.rightBarButtonItems?[2].isEnabled = index > 0
        navigationItem.rightBarButtonItems?[1].isEnabled = index < swings.count - 1
        source.isHidden = swing.swingNet == nil
        if swing.swingNet == nil { source.selectedSegmentIndex = 0 }
        var text = "\(clock(swing.events[5] ?? swing.startMs)) into the session  ·  tempo \(tempoText(swing.tempo))"
        if swing.shortFinish { text += "  ·  short finish" }
        info.text = text
        player.replaceCurrentItem(with: AVPlayerItem(url: swing.clip))
        playing = true
        applyRate()
        refreshEvents()
    }

    private func refreshEvents() {
        let impact = events[5]
        for (i, chip) in chips.enumerated() {
            let time: String
            if let t = events[i], let impact { time = t == impact ? "0.00 s" : String(format: "%+.2f s", Double(t - impact) / 1000) } else { time = "–" }
            let title = NSMutableAttributedString(string: eventNames[i] + "\n", attributes: [.font: Look.font(12, .medium)])
            title.append(NSAttributedString(string: time, attributes: [.font: Look.numbers(13, .regular)]))
            chip.setAttributedTitle(title, for: .normal)
            chip.isEnabled = events[i] != nil
        }
        let duration = player.currentItem?.asset.duration.seconds ?? 0
        timeline.marks = events.compactMap { $0 }.map { swing.clipTime($0) / max(duration, 0.001) }
        tick()
    }

    private func tick() {
        let now = player.currentTime().seconds
        let duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite, duration > 0 {
            timeline.progress = now / duration
            if timeline.marks.isEmpty || timeline.durationSeen != duration {
                timeline.durationSeen = duration
                timeline.marks = events.compactMap { $0 }.map { swing.clipTime($0) / duration }
            }
        }
        // The current event is the last one the playhead has passed.
        let current = events.lastIndex { t in t.map { swing.clipTime($0) <= now + 0.017 } ?? false } // not enumerated().last: that needs iOS 26's Swift library and crashed the XR (iOS 18)
        for (i, chip) in chips.enumerated() {
            let on = i == current
            chip.backgroundColor = on ? Look.green : Look.surface
            chip.setTitleColor(on ? .white : Look.text, for: .normal)
            if let title = chip.attributedTitle(for: .normal) {
                let t = NSMutableAttributedString(attributedString: title)
                t.addAttribute(.foregroundColor, value: on ? UIColor.white : Look.text, range: NSRange(location: 0, length: t.length))
                chip.setAttributedTitle(t, for: .normal)
            }
        }
        playButton.setImage(UIImage(systemName: playing ? "pause.fill" : "play.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22, weight: .semibold)), for: .normal)
    }

    private func applyRate() {
        if playing { player.playImmediately(atRate: rates[speed.selectedSegmentIndex]) } else { player.pause() }
        tick()
    }

    @objc private func togglePlay() {
        playing.toggle()
        applyRate()
    }

    private func pause() {
        playing = false
        player.pause()
    }

    private func seek(_ seconds: Double) {
        player.seek(to: CMTime(seconds: max(0, seconds), preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in self?.tick() }
    }

    private func jump(to i: Int) {
        guard let t = events[i] else { return }
        pause()
        seek(swing.clipTime(t))
        UISelectionFeedbackGenerator().selectionChanged()
    }

    private func step(_ frames: Int) {
        pause()
        player.currentItem?.step(byCount: frames)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { self.tick() }
    }

    private func scrub(to fraction: Double) {
        pause()
        let duration = player.currentItem?.duration.seconds ?? 0
        if duration.isFinite { seek(fraction * duration) }
    }
}

/// A track with a dot at each event and a playhead; drag to scrub.
private final class Timeline: UIView {
    var marks: [Double] = [] { didSet { setNeedsDisplay() } }
    var progress: Double = 0 { didSet { setNeedsDisplay() } }
    var durationSeen: Double = 0
    var onScrub: ((Double) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = .white
        isOpaque = true
        addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(drag(_:))))
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func drag(_ g: UIGestureRecognizer) {
        let inset: CGFloat = 8
        onScrub?(Double(min(max((g.location(in: self).x - inset) / (bounds.width - 2 * inset), 0), 1)))
    }

    override func draw(_ rect: CGRect) {
        let inset: CGFloat = 8
        let y = bounds.midY
        let w = bounds.width - 2 * inset
        let track = UIBezierPath(roundedRect: CGRect(x: inset, y: y - 2, width: w, height: 4), cornerRadius: 2)
        Look.hairline.setFill(); track.fill()
        let p = CGFloat(min(max(progress, 0), 1))
        Look.green.setFill()
        UIBezierPath(roundedRect: CGRect(x: inset, y: y - 2, width: w * p, height: 4), cornerRadius: 2).fill()
        for m in marks {
            let x = inset + w * CGFloat(min(max(m, 0), 1))
            let dot = UIBezierPath(ovalIn: CGRect(x: x - 4, y: y - 4, width: 8, height: 8))
            (Double(x - inset) <= Double(w * p) ? Look.green : Look.secondary).setFill()
            dot.fill()
            UIColor.white.setStroke(); dot.lineWidth = 1.5; dot.stroke()
        }
        let head = UIBezierPath(ovalIn: CGRect(x: inset + w * p - 7, y: y - 7, width: 14, height: 14))
        UIColor.white.setFill(); head.fill()
        Look.green.setStroke(); head.lineWidth = 2; head.stroke()
    }
}
