import Foundation
import WidgetKit

/// Keeps the widgets' data up to date and asks them to redraw when it changes.
enum WidgetBridge {
    static func update(_ change: (inout WidgetSnapshot) -> Void) {
        if WidgetSnapshot.update(change) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}

/// avmtracker://compass/start | stop | toggle   and   avmtracker://session/<id>
enum DeepLinks {
    static func handle(_ url: URL, store: SessionStore) {
        guard url.scheme == "avmtracker" else { return }
        switch url.host {
        case "compass":
            let action = url.lastPathComponent
            let recorder = PhoneRecorder.shared
            if action == "start" || (action == "toggle" && !recorder.isRecording) {
                recorder.requestPermission()
                recorder.start()
            } else if action == "stop" || action == "toggle" {
                recorder.stop()
            }
        case "session":
            store.openSessionID = url.lastPathComponent
        case "live":                                    // (1.33.0) from the Live Activity
            store.openLive = true
        default:
            break
        }
    }
}
