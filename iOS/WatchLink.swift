import Foundation
import WatchConnectivity

/// Receives session logs from the Apple Watch app.
final class WatchLink: NSObject, WCSessionDelegate {
    static let shared = WatchLink()

    func activate() {
        guard WCSession.isSupported() else { return }
        WCSession.default.delegate = self
        WCSession.default.activate()
    }

    func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        // (1.9.0) the watch's state when this app starts: a recording that began while the phone app was closed
        let ctx = session.receivedApplicationContext
        if !ctx.isEmpty { handle(ctx) }
    }

    func session(_ session: WCSession, didReceiveApplicationContext applicationContext: [String: Any]) {
        handle(applicationContext)
    }

    func sessionDidBecomeInactive(_ session: WCSession) {}

    func sessionDidDeactivate(_ session: WCSession) {
        // switching to another paired watch
        WCSession.default.activate()
    }

    func session(_ session: WCSession, didReceive file: WCSessionFile) {
        SessionStore.shared.receive(fileAt: file.fileURL, metadata: file.metadata)
    }

    // The watch says when a session starts and ends, so the iPhone compass
    // recording can start and stop with it (even with the app closed).
    func session(_ session: WCSession, didReceiveMessage message: [String: Any]) {
        handle(message)
    }

    /// (1.19.0) The watch's Cameras row: status, record / stop, HiLight. The reply is the cameras' state.
    func session(_ session: WCSession, didReceiveMessage message: [String: Any], replyHandler: @escaping ([String: Any]) -> Void) {
        guard let action = message["cam"] as? String else { handle(message); replyHandler([:]); return }
        DispatchQueue.main.async {
            let link = CameraLink.shared
            link.start()                       // (woken in the background: Bluetooth up, remembered cameras reconnect)
            switch action {
            case "rec": link.recordAll(start: true)
            case "stop": link.recordAll(start: false)
            case "hilight": link.hilightAll()
            default: break
            }
            replyHandler(Self.cameraStatus(optimisticRecording: action == "rec" ? true : (action == "stop" ? false : nil)))
        }
    }

    /// What the watch shows: how many cameras are connected and whether any is recording.
    static func cameraStatus(optimisticRecording: Bool? = nil) -> [String: Any] {
        let link = CameraLink.shared
        let ready = link.cameras.filter(\.isReady)
        return ["ready": ready.count,
                "known": link.cameras.filter { $0.mine || $0.isReady }.count,      // (1.35.8) mine, not everyone's nearby
                "rec": optimisticRecording ?? ready.contains { $0.recording },
                "names": ready.map(\.title),
                "bt": link.bluetooth,
                // (1.19.3) the lowest battery and the shortest video time left among them, and any too hot
                "bat": ready.compactMap(\.battery).min() ?? -1,
                "left": ready.compactMap(\.remainingSeconds).filter { $0 > 0 }.min() ?? -1,
                "hot": ready.contains { $0.hot },
                // (1.19.4) how long the longest-running camera has been recording, s
                "recSec": ready.filter(\.recording).map(\.recordSeconds).max() ?? -1]
    }

    func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        handle(userInfo)
    }

    /// (1.20.0) The iPhone's Settings changed the watch theme: send it to the watch (queued if it is away).
    func sendTheme(_ raw: String) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        let s = WCSession.default
        if s.isReachable { s.sendMessage(["theme": raw], replyHandler: nil) { _ in s.transferUserInfo(["theme": raw]) } }
        else { s.transferUserInfo(["theme": raw]) }
    }

    /// (1.25.0) The language chosen in Settings: the watch uses it from its next start.
    func sendLanguage(_ raw: String) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else { return }
        WCSession.default.transferUserInfo(["lang": raw])
    }

    private func handle(_ m: [String: Any]) {
        // (1.33.0) a ping from the watch's Team page
        if let kind = m["ping"] as? String {
            let t = (m["t"] as? Double) ?? Date().timeIntervalSince1970
            if Date().timeIntervalSince1970 - t < 60 { TeamShare.shared.ping(kind) }       // (not one queued long ago)
            return
        }
        // (1.20.0) the watch's Settings changed the theme
        if let t = m["theme"] as? String, WatchTheme(rawValue: t) != nil {
            DispatchQueue.main.async { UserDefaults.standard.set(t, forKey: WatchTheme.key) }
            return
        }
        // (1.6.0) what the watch is recording right now (only while this app is open)
        if let live = m["live"] as? [String: Any] {
            if let side = live["team"] as? String { TeamShare.shared.update(side: side) }     // (1.21.0)
            DispatchQueue.main.async {
                LiveSession.shared.receive(live)
                // (1.13.0) the watch stopped: the iPhone compass stops too (also when the stop message was missed)
                if live["ended"] as? Bool == true, let id = live["id"] as? String { PhoneRecorder.shared.stop(onlyIfLinkedTo: id) }
                // (1.9.0) the watch is recording and the compass is not: start it (the start message was missed)
                if PhoneSettings.phoneCompass, live["ended"] as? Bool != true, live["paused"] as? Bool != true,
                   let id = live["id"] as? String, !PhoneRecorder.shared.isRecording {
                    PhoneRecorder.shared.requestPermission()
                    PhoneRecorder.shared.start(linkedTo: id, name: live["name"] as? String,
                                               indoor: (live["activity"] as? String) == ActivityKind.indoor.rawValue)
                }
            }
            return
        }
        guard let cmd = m["cmd"] as? String, let id = m["id"] as? String else { return }
        let sent = (m["t"] as? Double) ?? Date().timeIntervalSince1970
        let name = m["name"] as? String
        DispatchQueue.main.async {
            switch cmd {
            case "start":
                // ignore old queued starts (phone was away for the whole game)
                guard PhoneSettings.phoneCompass, Date().timeIntervalSince1970 - sent < 12 * 3600 else { return }
                if SessionStore.shared.item(id) != nil { return }      // (that game already ended and arrived)
                PhoneRecorder.shared.start(linkedTo: id, name: name, indoor: (m["indoor"] as? Bool) ?? false)
                if CameraLink.shared.followWatch { CameraLink.shared.recordAll(start: true) }          // (1.18.0)
            case "stop":
                PhoneRecorder.shared.stop(onlyIfLinkedTo: id)
                if CameraLink.shared.followWatch { CameraLink.shared.recordAll(start: false) }         // (1.18.0)
            default:
                break
            }
        }
    }
}
