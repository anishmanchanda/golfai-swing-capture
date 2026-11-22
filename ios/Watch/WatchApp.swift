import HealthKit
import SwiftUI
import WatchConnectivity
import WatchKit

/// Companion watch app for debugging live capture on the phone: a wrist tap on every saved swing,
/// the session's live status, and start/stop from the wrist. An optional golf workout keeps the app
/// running with the wrist down, which watchOS otherwise suspends (and the taps would be missed).
@main
struct SwingWatchApp: App {
    @StateObject private var model = WatchModel()
    var body: some Scene {
        WindowGroup { ContentView().environmentObject(model) }
    }
}

final class WatchModel: NSObject, ObservableObject, WCSessionDelegate, HKWorkoutSessionDelegate {
    @Published var reachable = false
    @Published var running = false
    @Published var secs = 0
    @Published var swings = 0
    @Published var phase = "idle"
    @Published var battery: Int?
    @Published var heat = 0
    @Published var lastTempo: Double?
    @Published var lastSwingAt: Date?
    @Published var awake = false          // golf workout running
    @Published var note = ""

    private var tapped = 0                // highest swing number already tapped this session
    private let health = HKHealthStore()
    private var workout: HKWorkoutSession?

    override init() {
        super.init()
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    // MARK: Messages from the phone

    private func apply(_ m: [String: Any]) {
        DispatchQueue.main.async { [self] in
            let type = m["type"] as? String
            if type == "swing", let n = m["n"] as? Int {
                lastTempo = m["tempo"] as? Double
                tap(upTo: n)
                return
            }
            let wasRunning = running
            running = m["running"] as? Bool ?? false
            if running && !wasRunning { tapped = 0; swings = 0; lastTempo = nil; lastSwingAt = nil }
            secs = m["secs"] as? Int ?? secs
            phase = m["phase"] as? String ?? "idle"
            battery = m["battery"] as? Int
            heat = m["heat"] as? Int ?? 0
            if let n = m["swings"] as? Int {
                if running { tap(upTo: n) }   // catches a swing message that didn't arrive
                swings = n
            }
        }
    }

    private func tap(upTo n: Int) {
        swings = max(swings, n)
        guard n > tapped else { return }
        tapped = n
        lastSwingAt = Date()
        WKInterfaceDevice.current().play(.notification)
    }

    func send(_ command: String) {
        guard WCSession.default.isReachable else {
            note = "Open Swing Capture on the iPhone"
            WKInterfaceDevice.current().play(.failure)
            return
        }
        note = ""
        WCSession.default.sendMessage(["cmd": command], replyHandler: nil) { [weak self] error in
            DispatchQueue.main.async { self?.note = error.localizedDescription }
        }
        WKInterfaceDevice.current().play(.click)
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async { self.reachable = session.isReachable }
        if !session.receivedApplicationContext.isEmpty { apply(session.receivedApplicationContext) }
        if session.isReachable { session.sendMessage(["cmd": "status"], replyHandler: nil, errorHandler: nil) }
    }

    func sessionReachabilityDidChange(_ session: WCSession) {
        DispatchQueue.main.async { self.reachable = session.isReachable }
        if session.isReachable { session.sendMessage(["cmd": "status"], replyHandler: nil, errorHandler: nil) }
    }

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { apply(message) }
    func session(_ session: WCSession, didReceiveApplicationContext context: [String: Any]) { apply(context) }

    // MARK: Golf workout, to stay awake

    func toggleAwake() {
        if let workout {
            workout.end()
            self.workout = nil
            awake = false
            return
        }
        let types: Set = [HKObjectType.workoutType()]
        health.requestAuthorization(toShare: types, read: nil) { [weak self] ok, error in
            DispatchQueue.main.async {
                guard let self else { return }
                guard ok else { self.note = error?.localizedDescription ?? "Health access denied"; return }
                let config = HKWorkoutConfiguration()
                config.activityType = .golf
                config.locationType = .outdoor
                do {
                    let session = try HKWorkoutSession(healthStore: self.health, configuration: config)
                    session.delegate = self
                    session.startActivity(with: Date())
                    self.workout = session
                    self.awake = true
                    self.note = ""
                } catch {
                    self.note = error.localizedDescription
                }
            }
        }
    }

    func workoutSession(_ s: HKWorkoutSession, didChangeTo to: HKWorkoutSessionState, from: HKWorkoutSessionState, date: Date) {
        if to == .ended || to == .stopped {
            DispatchQueue.main.async { self.awake = false; self.workout = nil }
        }
    }

    func workoutSession(_ s: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.awake = false; self.workout = nil; self.note = error.localizedDescription }
    }
}

struct ContentView: View {
    @EnvironmentObject var m: WatchModel
    @Environment(\.isLuminanceReduced) private var dimmed   // Always On, wrist down
    @State private var autoStarted = false

    var body: some View {
        Group { if dimmed { dimmedView } else { fullView } }
            .onAppear {
                // Opening the app starts the golf workout, so it stays frontmost and in Always On
                // like the Workout app until "Stay awake" is turned off.
                guard !autoStarted else { return }
                autoStarted = true
                if !m.awake { m.toggleAwake() }
            }
    }

    /// Always On: only what can be read at a glance; no buttons.
    private var dimmedView: some View {
        VStack(spacing: 2) {
            if m.running { Text(clock).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
            Text("\(m.swings)")
                .font(.system(size: 60, weight: .medium, design: .rounded).monospacedDigit())
            Text(m.running ? (m.phase == "idle" ? "Watching" : m.phase.capitalized) : "Not recording")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private var fullView: some View {
        ScrollView {
            VStack(spacing: 6) {
                HStack {
                    Circle().fill(m.reachable ? Color.green : Color.gray).frame(width: 7, height: 7)
                    Text(m.reachable ? "iPhone" : "Not connected").font(.caption2).foregroundStyle(.secondary)
                    Spacer()
                    if m.running { Text(clock).font(.caption2.monospacedDigit()) }
                }
                Text("\(m.swings)")
                    .font(.system(size: 52, weight: .semibold, design: .rounded).monospacedDigit())
                Text(m.swings == 1 ? "swing" : "swings").font(.caption).foregroundStyle(.secondary)
                if m.running {
                    Text(m.phase == "idle" ? "Watching" : m.phase.capitalized).font(.headline).foregroundStyle(phaseColor)
                }
                if let tempo = m.lastTempo {
                    Text(String(format: "Last tempo %.1f : 1", tempo)).font(.caption2)
                }
                if let at = m.lastSwingAt {
                    (Text("Last swing ") + Text(at, style: .relative) + Text(" ago")).font(.caption2)
                }
                HStack(spacing: 8) {
                    if let b = m.battery { Label("\(b)%", systemImage: "battery.75") }
                    Circle().fill(heatColor).frame(width: 8, height: 8)
                }
                .font(.caption2).foregroundStyle(.secondary)

                Button(m.running ? "Stop" : "Start") { m.send(m.running ? "stop" : "start") }
                    .tint(m.running ? .red : .green)
                Toggle("Stay awake", isOn: Binding(get: { m.awake }, set: { _ in m.toggleAwake() }))
                    .font(.caption)
                Button("Test tap") { WKInterfaceDevice.current().play(.notification) }
                    .font(.caption)
                if !m.note.isEmpty { Text(m.note).font(.caption2).foregroundStyle(.orange) }
            }
        }
    }

    private var clock: String { String(format: "%d:%02d", m.secs / 60, m.secs % 60) }
    private var phaseColor: Color { m.phase == "idle" ? .secondary : .green }
    private var heatColor: Color { m.heat >= 3 ? .red : m.heat == 2 ? .orange : .green }
}
