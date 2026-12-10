import Foundation
import Combine
import WatchConnectivity

/// Sends finished session logs to the iPhone app. Transfers are queued by the
/// system and continue in the background, also if the phone is out of range
/// for a while.
final class PhoneLink: NSObject, ObservableObject, WCSessionDelegate {
    static let shared = PhoneLink()

    @Published private(set) var pendingTransfers = 0
    @Published private(set) var sentIDs: Set<String> = []
    @Published private(set) var lastError: String?
    /// (1.32.0) Sessions whose last send failed (after the automatic retries) – the Sessions list offers "tap to retry".
    @Published private(set) var failedIDs: Set<String> = []
    private var retries: [String: Int] = [:]
    private static let maxRetries = 3

    private var waitingForActivation: [(URL, String, String)] = []
    private let sentKey = "sentIDs"

    override init() {
        super.init()
        sentIDs = Set(UserDefaults.standard.stringArray(forKey: sentKey) ?? [])
    }

    func activate() {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        s.delegate = self
        s.activate()
    }

    func send(_ url: URL, id: String, name: String) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else {
            waitingForActivation.append((url, id, name))
            activate()
            return
        }
        // don't queue the same session twice
        if s.outstandingFileTransfers.contains(where: { ($0.file.metadata?["id"] as? String) == id }) { return }
        failedIDs.remove(id)
        s.transferFile(url, metadata: ["id": id, "name": name, "kind": AVMLogFormat.fileExtension])
        refresh()
    }

    /// Tells the iPhone a session started/ended so its compass recording follows.
    /// sendMessage wakes the iPhone app in the background; if the phone isn't
    /// reachable the message is queued instead.
    func sendCommand(_ cmd: String, id: String, name: String, indoor: Bool = false) {
        guard WCSession.isSupported() else { return }
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        var msg: [String: Any] = ["cmd": cmd, "id": id, "name": name, "t": Date().timeIntervalSince1970]
        if indoor { msg["indoor"] = true }
        // (1.9.0) also as the "state now": it reaches the phone even when the message above was missed, and the phone
        // app reads it whenever it opens – so the iPhone compass starts with the recording however late the phone wakes
        try? s.updateApplicationContext(["cmd": cmd, "id": id, "name": name, "t": Date().timeIntervalSince1970, "indoor": indoor])
        if s.isReachable {
            s.sendMessage(msg, replyHandler: nil) { _ in
                WCSession.default.transferUserInfo(msg)
            }
        } else {
            s.transferUserInfo(msg)
        }
    }

    /// (1.19.0) Action cameras through the iPhone: "status", "rec", "stop", "hilight". reply(nil): the phone did not answer.
    func camera(_ action: String, reply: (([String: Any]?) -> Void)? = nil) {
        guard WCSession.isSupported() else { reply?(nil); return }
        let s = WCSession.default
        guard s.activationState == .activated, s.isReachable else { reply?(nil); return }
        s.sendMessage(["cam": action], replyHandler: { r in
            DispatchQueue.main.async { reply?(r) }
        }, errorHandler: { _ in
            DispatchQueue.main.async { reply?(nil) }
        })
    }

    /// (1.33.0) A call to the team ("contact", "help", "regroup"): the iPhone puts it on the team map with my position.
    /// Returns false when the iPhone can't be reached right now.
    @discardableResult
    func sendPing(_ kind: String) -> Bool {
        guard WCSession.isSupported() else { return false }
        let s = WCSession.default
        guard s.activationState == .activated else { return false }
        let msg: [String: Any] = ["ping": kind, "t": Date().timeIntervalSince1970]
        if s.isReachable {
            s.sendMessage(msg, replyHandler: nil) { _ in WCSession.default.transferUserInfo(msg) }
            return true
        }
        s.transferUserInfo(msg)          // (dropped by the iPhone if it arrives more than a minute late)
        return false
    }

    func isSent(_ id: String) -> Bool { sentIDs.contains(id) }
    func hasFailed(_ id: String) -> Bool { failedIDs.contains(id) }

    /// (1.32.0) A tap in the Sessions list: start over with a fresh set of automatic retries.
    func resend(_ url: URL, id: String, name: String) {
        retries[id] = nil
        forget(id)
        send(url, id: id, name: name)
    }

    /// (1.18.5) ids on their way, read from the transfer queue once.
    func sendingIDs() -> Set<String> {
        guard WCSession.isSupported() else { return [] }
        return Set(WCSession.default.outstandingFileTransfers.compactMap { $0.file.metadata?["id"] as? String })
    }

    func isSending(_ id: String) -> Bool {
        guard WCSession.isSupported() else { return false }
        return WCSession.default.outstandingFileTransfers.contains { ($0.file.metadata?["id"] as? String) == id }
    }

    func forget(_ id: String) {
        sentIDs.remove(id)
        UserDefaults.standard.set(Array(sentIDs), forKey: sentKey)
    }

    private func refresh() {
        let count = WCSession.isSupported() ? WCSession.default.outstandingFileTransfers.count : 0
        DispatchQueue.main.async { self.pendingTransfers = count }
    }

    // MARK: Theme (1.20.0) – the same choice on the watch and on the iPhone

    /// The watch's Settings changed the theme: tell the iPhone (queued if it is away).
    func sendTheme(_ raw: String) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(["theme": raw])
    }

    private func receive(_ m: [String: Any]) {
        if m["mates"] != nil { TeamRadar.shared.receive(m); return }      // (1.21.0) team map from the iPhone
        if let t = m["theme"] as? String, WatchTheme(rawValue: t) != nil {
            DispatchQueue.main.async { UserDefaults.standard.set(t, forKey: WatchTheme.key) }
        }
        // (1.25.0) the iPhone's language choice (used from the watch app's next start)
        if let l = m["lang"] as? String, let lang = AppLanguage(rawValue: l) {
            DispatchQueue.main.async { AppLanguage.apply(lang) }
        }
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) { receive(userInfo) }
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) { receive(message) }
    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) { receive(applicationContext) }

    // MARK: WCSessionDelegate

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        DispatchQueue.main.async {
            let waiting = self.waitingForActivation
            self.waitingForActivation.removeAll()
            if activationState == .activated {
                for (url, id, name) in waiting { self.send(url, id: id, name: name) }
            }
            if let error { self.lastError = error.localizedDescription }
        }
        refresh()
    }

    func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        let id = fileTransfer.file.metadata?["id"] as? String
        let name = fileTransfer.file.metadata?["name"] as? String ?? "Session"
        DispatchQueue.main.async {
            if let error {
                self.lastError = error.localizedDescription
                if let id { self.retryLater(id, name: name) }
            } else if let id {
                self.sentIDs.insert(id)
                UserDefaults.standard.set(Array(self.sentIDs), forKey: self.sentKey)
                self.failedIDs.remove(id)
                self.retries[id] = nil
                self.lastError = nil
            }
        }
        refresh()
    }

    /// (1.32.0) A failed send is tried again by itself after 1, 2 and 4 minutes (before, only the next time the app
    /// opened). After that the Sessions list shows it as not sent, with a tap to try again.
    private func retryLater(_ id: String, name: String) {
        let n = retries[id, default: 0]
        guard n < Self.maxRetries else { failedIDs.insert(id); return }
        retries[id] = n + 1
        let delay = 60.0 * pow(2.0, Double(n))
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, !self.sentIDs.contains(id), !self.isSending(id) else { return }
            let url = SessionFiles.url(for: id)
            guard FileManager.default.fileExists(atPath: url.path) else { return }   // deleted meanwhile
            self.send(url, id: id, name: name)
        }
    }
}
