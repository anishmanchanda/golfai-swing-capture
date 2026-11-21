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
        /// The times shown everywhere: SwingNet's (better on GolfDB: 73.6% against 48.6%) where it has one, else the rule's.
        var best: [Int64?] { swingNet.map { net in zip(net, events).map { $0 ?? $1 } } ?? events }
        var impactClipTime: Double { best[5].map(clipTime) ?? 0 }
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

    private lazy var store = ReviewStore(sessionDir: session.dir)
    private var filter = 0 // All, Starred, Kept, Discarded
    /// Confident swings first, then the unsure ones (short finish: the app's own flag; in the blind check 6 of 37 weren't swings,
    /// against 1 of 60 random clips). Each part keeps swing order and numbers.
    private var sections: [[SavedSession.Swing]] { [shown.filter { !$0.shortFinish }, shown.filter { $0.shortFinish }] }
    private var ordered: [SavedSession.Swing] { sections[0] + sections[1] }
    private var shown: [SavedSession.Swing] {
        session.swings.filter { s in
            let r = store[s.number]
            switch filter {
            case 1: return r.star
            case 2: return r.keep == true
            case 3: return r.keep == false
            default: return true
            }
        }
    }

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
        let layout = UICollectionViewCompositionalLayout { sectionIndex, env in
            let columns = env.container.effectiveContentSize.width > 600 ? 4 : 2
            let item = NSCollectionLayoutItem(layoutSize: .init(widthDimension: .fractionalWidth(1 / CGFloat(columns)), heightDimension: .estimated(230)))
            item.contentInsets = NSDirectionalEdgeInsets(top: 6, leading: 6, bottom: 6, trailing: 6)
            let group = NSCollectionLayoutGroup.horizontal(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(230)), subitems: Array(repeating: item, count: columns))
            let section = NSCollectionLayoutSection(group: group)
            section.contentInsets = NSDirectionalEdgeInsets(top: 8, leading: 14, bottom: 24, trailing: 14)
            let header = NSCollectionLayoutBoundarySupplementaryItem(layoutSize: .init(widthDimension: .fractionalWidth(1), heightDimension: .estimated(sectionIndex == 0 ? 160 : 56)),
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
        collection.register(UnsureHeader.self, forSupplementaryViewOfKind: UICollectionView.elementKindSectionHeader, withReuseIdentifier: "unsure")
        view.addSubview(collection)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        store = ReviewStore(sessionDir: session.dir) // a swing page may have changed it
        collection.reloadData()
    }

    func numberOfSections(in collectionView: UICollectionView) -> Int { 2 }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { sections[section].count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "swing", for: indexPath) as! SwingCell
        let s = sections[indexPath.section][indexPath.item]
        cell.show(s, review: store[s.number])
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, viewForSupplementaryElementOfKind kind: String, at indexPath: IndexPath) -> UICollectionReusableView {
        if indexPath.section == 1 {
            let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "unsure", for: indexPath) as! UnsureHeader
            header.isHidden = sections[1].isEmpty
            return header
        }
        let header = collectionView.dequeueReusableSupplementaryView(ofKind: kind, withReuseIdentifier: "stats", for: indexPath) as! StatsHeader
        let kept = session.swings.filter { store[$0.number].keep == true }.count
        header.show([("Swings", "\(session.swings.count)"), ("Kept", "\(kept)"), ("Duration", clock(session.durationMs)), ("Avg tempo", tempoText(session.averageTempo))])
        header.filter.selectedSegmentIndex = filter
        header.onFilter = { [weak self] i in
            guard let self else { return }
            self.filter = i
            self.collection.reloadData()
        }
        return header
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        navigationController?.pushViewController(SwingViewController(ordered, index: indexPath.section == 0 ? indexPath.item : sections[0].count + indexPath.item, store: store), animated: true)
    }
}

private final class UnsureHeader: UICollectionReusableView {
    override init(frame: CGRect) {
        super.init(frame: frame)
        let title = Look.label("Unsure", Look.font(17, .semibold))
        let note = Look.label("Short finishes. Some may not be full swings.", Look.font(13), Look.secondary)
        let stack = UIStackView(arrangedSubviews: [title, note])
        stack.axis = .vertical
        stack.spacing = 2
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            stack.topAnchor.constraint(equalTo: topAnchor, constant: 18),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -6),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }
}

private final class StatsHeader: UICollectionReusableView {
    private let stack = UIStackView()
    let filter = UISegmentedControl(items: ["All", "Starred", "Kept", "Discarded"])
    var onFilter: ((Int) -> Void)?
    override init(frame: CGRect) {
        super.init(frame: frame)
        filter.selectedSegmentTintColor = Look.greenPale
        filter.translatesAutoresizingMaskIntoConstraints = false
        filter.addAction(UIAction { [weak self] _ in self.map { $0.onFilter?($0.filter.selectedSegmentIndex) } }, for: .valueChanged)
        addSubview(filter)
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
            filter.topAnchor.constraint(equalTo: stack.bottomAnchor, constant: 14),
            filter.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            filter.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
            filter.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -10),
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
    private let marks = UILabel()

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
        marks.backgroundColor = UIColor.white.withAlphaComponent(0.94)
        marks.layer.cornerRadius = 12
        marks.clipsToBounds = true
        marks.textAlignment = .center
        for v in [thumb, text, badge, marks] as [UIView] { v.translatesAutoresizingMaskIntoConstraints = false; contentView.addSubview(v) }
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
            marks.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 8),
            marks.trailingAnchor.constraint(equalTo: contentView.trailingAnchor, constant: -8),
            marks.heightAnchor.constraint(equalToConstant: 24),
            marks.widthAnchor.constraint(greaterThanOrEqualToConstant: 24),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ s: SavedSession.Swing, review: SwingReview) {
        let icons = NSMutableAttributedString()
        func add(_ name: String, _ color: UIColor) {
            let a = NSTextAttachment(image: UIImage(systemName: name, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .bold))!.withTintColor(color, renderingMode: .alwaysOriginal))
            icons.append(NSAttributedString(string: icons.length == 0 ? " " : "  "))
            icons.append(NSAttributedString(attachment: a))
        }
        if review.star { add("star.fill", Look.warning) }
        if review.keep == true { add("checkmark", Look.green) }
        if review.keep == false { add("xmark", Look.danger) }
        if icons.length > 0 { icons.append(NSAttributedString(string: " ")) }
        marks.attributedText = icons
        marks.isHidden = icons.length == 0
        contentView.alpha = review.keep == false ? 0.5 : 1
        thumb.image = nil
        Thumbs.load(s.clip, at: s.impactClipTime, into: thumb)
        title.text = "Swing \(s.number)"
        detail.text = "\(clock(s.best[5] ?? s.startMs))  ·  \(tempoText(s.tempo))"
        badge.isHidden = true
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
    private let info = Look.label("", Look.numbers(14, .regular), Look.secondary)
    private var chips: [UIButton] = []
    private var observer: Any?
    private let store: ReviewStore
    private let drawing = DrawingView()
    private let tools = UISegmentedControl(items: ["hand.point.up.left", "line.diagonal", "line.diagonal.arrow", "angle", "circle"].map { UIImage(systemName: $0)! })
    private let colorButton = UIButton(type: .system)
    private let keepButton = UIButton(type: .system)
    private let discardButton = UIButton(type: .system)
    private let starButton = UIButton(type: .system)
    private let posterButton = UIButton(type: .system)
    private let pageHint = Look.label("Swipe up for coach tools", Look.font(12, .medium), Look.secondary)
    private let pager = UIScrollView()
    fileprivate var pagerView: UIScrollView { pager }
    fileprivate var isDrawing: Bool { drawing.tool != nil }
    private var playing = true
    private let rates: [Float] = [0.25, 0.5, 1]

    private var events: [Int64?] { swing.best }

    init(_ swings: [SavedSession.Swing], index: Int, store: ReviewStore) {
        self.swings = swings
        self.index = index
        self.store = store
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
        let tap = UITapGestureRecognizer(target: self, action: #selector(videoTapped))
        tap.cancelsTouchesInView = false // the drawing layer needs its taps too
        videoHost.addGestureRecognizer(tap)
        videoHost.addSubview(drawing)
        drawing.onChange = { [weak self] marks in
            guard let self else { return }
            self.store[self.swing.number].marks = marks
        }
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

        let eventsTitle = Look.label("Events", Look.font(17, .semibold))
        let eventsHeader = UIStackView(arrangedSubviews: [eventsTitle, UIView()])
        eventsHeader.alignment = .center

        // Drawing: tools (none, line, shaft line, angle, circle), colour, undo, clear.
        tools.selectedSegmentIndex = 0
        tools.selectedSegmentTintColor = Look.greenPale
        tools.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let kinds: [DrawingView.Tool?] = [nil, .line, .shaft, .angle, .circle]
            self.drawing.tool = kinds[self.tools.selectedSegmentIndex]
            if self.drawing.tool != nil, self.playing { self.togglePlay() }
        }, for: .valueChanged)
        colorButton.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let order = ["green", "white", "red"]
            self.drawing.color = order[((order.firstIndex(of: self.drawing.color) ?? 0) + 1) % order.count]
            self.paintColorButton()
        }, for: .touchUpInside)
        colorButton.widthAnchor.constraint(equalToConstant: 36).isActive = true
        paintColorButton()
        let undo = iconButton("arrow.uturn.backward") { [weak self] in
            guard let self, !self.drawing.marks.isEmpty else { return }
            self.drawing.marks.removeLast()
            self.store[self.swing.number].marks = self.drawing.marks
        }
        let clear = iconButton("trash") { [weak self] in
            guard let self else { return }
            self.drawing.marks = []
            self.store[self.swing.number].marks = []
        }
        let drawBar = UIStackView(arrangedSubviews: [tools, colorButton, undo, clear])
        drawBar.alignment = .center
        drawBar.spacing = 6

        // Keep, discard, star, and the sequence poster.
        func pill(_ b: UIButton, _ title: String, _ icon: String, _ action: @escaping () -> Void) {
            var c = UIButton.Configuration.gray()
            c.title = title
            c.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            c.imagePadding = 6
            c.cornerStyle = .capsule
            c.baseForegroundColor = Look.text
            c.baseBackgroundColor = Look.surface
            c.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { $0.merging(AttributeContainer([.font: Look.font(14, .semibold)])) }
            b.configuration = c
            b.addAction(UIAction { _ in action() }, for: .touchUpInside)
        }
        pill(keepButton, "Keep", "checkmark") { [weak self] in self?.decide(keep: true) }
        pill(discardButton, "Discard", "xmark") { [weak self] in self?.decide(keep: false) }
        pill(starButton, "Star", "star") { [weak self] in
            guard let self else { return }
            self.store[self.swing.number].star.toggle()
            self.paintActions()
        }
        pill(posterButton, "Sequence poster", "square.grid.2x2") { [weak self] in
            guard let self else { return }
            let nav = UINavigationController(rootViewController: PosterViewController(self.swing, events: self.events))
            self.pause()
            self.present(nav, animated: true)
        }
        let actions = UIStackView(arrangedSubviews: [keepButton, discardButton, starButton])
        actions.spacing = 8
        actions.distribution = .fillEqually

        // Two pages under the video: the swing (decide, events) and the coach (drawing, poster). Swipe or tap to switch.
        let swingPage = UIStackView(arrangedSubviews: [info, actions, eventsHeader, grid])
        swingPage.axis = .vertical
        swingPage.spacing = 12
        swingPage.setCustomSpacing(20, after: actions)
        let hint = Look.label("Pick a tool, then draw on the video. Angle: tap three points, the corner second. Shaft line: drag from the hands down the club.", Look.font(13), Look.secondary)
        hint.numberOfLines = 0
        posterButton.setContentHuggingPriority(.required, for: .vertical)
        let coachPage = UIStackView(arrangedSubviews: [drawBar, hint, posterButton])
        coachPage.axis = .vertical
        coachPage.spacing = 14
        coachPage.alignment = .fill

        pageHint.textAlignment = .center

        // Up and down: the swing page and the coach page. Left and right (below): the previous and next swing.
        pager.isPagingEnabled = true
        pager.showsVerticalScrollIndicator = false
        pager.delegate = self
        let pages = UIStackView()
        pages.axis = .vertical
        pages.translatesAutoresizingMaskIntoConstraints = false
        pager.addSubview(pages)
        var pageConstraints: [NSLayoutConstraint] = []
        for content in [swingPage, coachPage] {
            let page = UIView()
            page.clipsToBounds = true
            content.translatesAutoresizingMaskIntoConstraints = false
            page.addSubview(content)
            pages.addArrangedSubview(page)
            pageConstraints += [
                page.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor),
                page.heightAnchor.constraint(equalTo: pager.frameLayoutGuide.heightAnchor),
                content.topAnchor.constraint(equalTo: page.topAnchor, constant: 12),
                content.bottomAnchor.constraint(lessThanOrEqualTo: page.bottomAnchor, constant: -12),
                content.leadingAnchor.constraint(equalTo: page.leadingAnchor, constant: 16),
                content.trailingAnchor.constraint(equalTo: page.trailingAnchor, constant: -16),
            ]
        }

        let top = UIStackView(arrangedSubviews: [videoHost, timeline, controls, pageHint])
        top.axis = .vertical
        top.spacing = 8
        top.setCustomSpacing(4, after: videoHost)
        top.translatesAutoresizingMaskIntoConstraints = false
        pager.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(top)
        view.addSubview(pager)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate(pageConstraints + [
            top.topAnchor.constraint(equalTo: safe.topAnchor, constant: 8),
            top.leadingAnchor.constraint(equalTo: safe.leadingAnchor, constant: 16),
            top.trailingAnchor.constraint(equalTo: safe.trailingAnchor, constant: -16),
            pager.topAnchor.constraint(equalTo: top.bottomAnchor),
            pager.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            pager.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            pager.bottomAnchor.constraint(equalTo: view.bottomAnchor),
            pages.topAnchor.constraint(equalTo: pager.contentLayoutGuide.topAnchor),
            pages.bottomAnchor.constraint(equalTo: pager.contentLayoutGuide.bottomAnchor),
            pages.leadingAnchor.constraint(equalTo: pager.contentLayoutGuide.leadingAnchor),
            pages.trailingAnchor.constraint(equalTo: pager.contentLayoutGuide.trailingAnchor),
            pages.widthAnchor.constraint(equalTo: pager.frameLayoutGuide.widthAnchor),
            videoHost.heightAnchor.constraint(equalTo: safe.heightAnchor, multiplier: 0.48),
            timeline.heightAnchor.constraint(equalToConstant: 32),
            grid.heightAnchor.constraint(equalToConstant: 116),
            posterButton.heightAnchor.constraint(equalToConstant: 44),
        ])

        for direction in [UISwipeGestureRecognizer.Direction.left, .right] {
            let swipe = UISwipeGestureRecognizer(target: self, action: #selector(swiped(_:)))
            swipe.direction = direction
            swipe.delegate = self
            view.addGestureRecognizer(swipe)
        }
        let up = UIBarButtonItem(image: UIImage(systemName: "chevron.left"), primaryAction: UIAction { [weak self] _ in self?.slide(-1) })
        let down = UIBarButtonItem(image: UIImage(systemName: "chevron.right"), primaryAction: UIAction { [weak self] _ in self?.slide(1) })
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
        drawing.frame = videoHost.bounds
        drawing.videoRect = playerLayer.videoRect
    }

    fileprivate func pageChanged(_ page: Int) {
        pageHint.text = page == 0 ? "Swipe up for coach tools" : "Swipe down for the swing"
        if page == 0, drawing.tool != nil { // drawing only on the coach page; the video tap plays again
            tools.selectedSegmentIndex = 0
            drawing.tool = nil
        }
    }

    @objc private func swiped(_ g: UISwipeGestureRecognizer) { slide(g.direction == .left ? 1 : -1) }

    /// Moves to the next (1) or previous (-1) swing with a slide, like turning a page.
    private func slide(_ delta: Int) {
        let target = index + delta
        guard target >= 0, target < swings.count else { return }
        let t = CATransition()
        t.type = .push
        t.subtype = delta > 0 ? .fromRight : .fromLeft
        t.duration = 0.25
        t.timingFunction = CAMediaTimingFunction(name: .easeOut)
        videoHost.layer.add(t, forKey: "slide")
        pager.layer.add(t, forKey: "slide")
        show(delta)
    }

    @objc private func videoTapped() {
        if drawing.tool == nil { togglePlay() }
    }

    private func paintColorButton() {
        colorButton.setImage(UIImage(systemName: "circle.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 22))?
            .withTintColor(markColors[drawing.color] ?? .white, renderingMode: .alwaysOriginal), for: .normal)
        colorButton.layer.borderColor = Look.hairline.cgColor
    }

    private func decide(keep: Bool) {
        let current = store[swing.number].keep
        store[swing.number].keep = current == keep ? nil : keep // tapping again undoes it
        UISelectionFeedbackGenerator().selectionChanged()
        paintActions()
    }

    private func paintActions() {
        let r = store[swing.number]
        func set(_ b: UIButton, on: Bool, color: UIColor, icon: String) {
            var c = b.configuration
            c?.baseBackgroundColor = on ? color : Look.surface
            c?.baseForegroundColor = on ? .white : Look.text
            c?.image = UIImage(systemName: icon, withConfiguration: UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold))
            b.configuration = c
        }
        set(keepButton, on: r.keep == true, color: Look.green, icon: "checkmark")
        set(discardButton, on: r.keep == false, color: Look.danger, icon: "xmark")
        set(starButton, on: r.star, color: Look.warning, icon: r.star ? "star.fill" : "star")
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
        let text = "\(clock(swing.best[5] ?? swing.startMs)) into the session  ·  tempo \(tempoText(swing.tempo))"
        info.text = text
        player.replaceCurrentItem(with: AVPlayerItem(url: swing.clip))
        drawing.marks = store[swing.number].marks
        paintActions()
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
        if drawing.videoRect != playerLayer.videoRect { drawing.videoRect = playerLayer.videoRect }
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

extension SwingViewController: UIScrollViewDelegate, UIGestureRecognizerDelegate {
    func scrollViewDidEndDecelerating(_ scrollView: UIScrollView) {
        guard scrollView === pagerView, scrollView.bounds.height > 0 else { return }
        pageChanged(Int((scrollView.contentOffset.y / scrollView.bounds.height).rounded()))
    }

    /// Swiping to the next swing must not start from the scrubber, a speed control, or while drawing.
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldReceive touch: UITouch) -> Bool {
        guard g is UISwipeGestureRecognizer else { return true }
        var v = touch.view
        while let current = v {
            if current is Timeline || current is UISegmentedControl || (current is DrawingView && isDrawing) { return false }
            v = current.superview
        }
        return true
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
}
