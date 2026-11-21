import AVKit
import UIKit

/// Past sessions: reads each Documents/sessions/<id>/result.json the pipeline already writes. Read-only apart from delete.
struct SavedSession {
    struct Swing { let number: Int; let clip: URL; let startMs: Int64; let tempo: Double? }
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
        guard let data = try? Data(contentsOf: dir.appendingPathComponent("result.json")),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let swings = (json["swings"] as? [[String: Any]] ?? []).compactMap { s -> Swing? in
            guard let clip = s["clip"] as? String, let id = s["swing_id"] as? Int else { return nil }
            return Swing(number: id, clip: dir.appendingPathComponent(clip),
                         startMs: (s["start_ms"] as? NSNumber)?.int64Value ?? 0, tempo: s["tempo"] as? Double)
        }
        let date = (try? dir.resourceValues(forKeys: [.creationDateKey]).creationDate) ?? .distantPast
        return SavedSession(dir: dir, date: date, durationMs: (json["duration_ms"] as? NSNumber)?.int64Value ?? 0, swings: swings)
    }

    var averageTempo: Double? {
        let t = swings.compactMap(\.tempo)
        return t.isEmpty ? nil : t.reduce(0, +) / Double(t.count)
    }
}

private func clock(_ ms: Int64) -> String { String(format: "%d:%02d", Int(ms / 60000), Int(ms / 1000) % 60) }

final class SessionsViewController: UITableViewController {
    private var sessions: [SavedSession] = []
    private let dateFormat: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .medium
        f.timeStyle = .short
        return f
    }()

    init() { super.init(style: .insetGrouped) }
    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "Past sessions"
        navigationItem.rightBarButtonItem = UIBarButtonItem(systemItem: .done, primaryAction: UIAction { [weak self] _ in self?.dismiss(animated: true) })
        view.tintColor = Look.green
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
        cell.textLabel?.text = dateFormat.string(from: s.date)
        cell.textLabel?.font = Look.font(17, .semibold)
        var detail = "\(s.swings.count) swings · \(clock(s.durationMs))"
        if let t = s.averageTempo { detail += String(format: " · tempo %.1f : 1", t) }
        cell.detailTextLabel?.text = detail
        cell.detailTextLabel?.textColor = Look.secondary
        cell.accessoryType = .disclosureIndicator
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        navigationController?.pushViewController(SwingsViewController(sessions[indexPath.row], title: dateFormat.string(from: sessions[indexPath.row].date)), animated: true)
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

final class SwingsViewController: UITableViewController {
    private let session: SavedSession

    init(_ session: SavedSession, title: String) {
        self.session = session
        super.init(style: .insetGrouped)
        self.title = title
    }
    required init?(coder: NSCoder) { fatalError() }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { session.swings.count }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let s = session.swings[indexPath.row]
        let cell = UITableViewCell(style: .value1, reuseIdentifier: nil)
        cell.textLabel?.text = "Swing \(s.number)  ·  \(clock(s.startMs))"
        cell.detailTextLabel?.text = s.tempo.map { String(format: "%.1f : 1", $0) }
        cell.detailTextLabel?.textColor = Look.green
        cell.imageView?.image = UIImage(systemName: "play.circle")
        cell.imageView?.tintColor = Look.green
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        let player = AVPlayerViewController()
        player.player = AVPlayer(url: session.swings[indexPath.row].clip)
        present(player, animated: true) { player.player?.play() }
    }
}
