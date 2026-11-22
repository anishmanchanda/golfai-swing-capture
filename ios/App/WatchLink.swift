import WatchConnectivity

/// Talks to the companion Apple Watch app: sends live status and a message per saved swing
/// (the watch taps the wrist), and receives start/stop commands. Does nothing without a paired watch.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()
    var onCommand: ((String) -> Void)?
    private var lastContext: [String: AnyHashable] = [:]

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    /// Live message if the watch app is awake, plus the latest state as application context
    /// so the watch shows it as soon as it opens. Values must be plist types (no nil).
    func send(_ message: [String: AnyHashable]) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isPaired, s.isWatchAppInstalled else { return }
        if s.isReachable { s.sendMessage(message, replyHandler: nil, errorHandler: nil) }
        var context = message
        context.removeValue(forKey: "secs") // the clock changes every second; the rest only on events
        if context != lastContext {
            lastContext = context
            try? s.updateApplicationContext(message)
        }
    }

    func session(_ session: WCSession, activationDidCompleteWith state: WCSessionActivationState, error: Error?) {}
    func sessionDidBecomeInactive(_ session: WCSession) {}
    func sessionDidDeactivate(_ session: WCSession) { session.activate() } // the user switched watches

    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        guard let command = message["cmd"] as? String else { return }
        DispatchQueue.main.async { self.onCommand?(command) }
    }
}
