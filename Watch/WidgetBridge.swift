import Foundation
import WidgetKit

/// Keeps the complication's data up to date and asks it to redraw when it changes.
enum WidgetBridge {
    static func update(_ change: (inout WidgetSnapshot) -> Void) {
        if WidgetSnapshot.update(change) {
            WidgetCenter.shared.reloadAllTimelines()
        }
    }
}
