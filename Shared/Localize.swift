import SwiftUI

/// (1.25.0) Finnish / English. Text that comes from a variable (a tile's title, a status line) is looked up in the
/// string catalog too, so it is translated like the fixed texts. Names and numbers simply stay as they are.
func tr<S: StringProtocol>(_ s: S) -> LocalizedStringKey { LocalizedStringKey(String(s)) }
func tr(_ k: LocalizedStringKey) -> LocalizedStringKey { k }

/// The app's language: system, English or Finnish (iPhone › Settings › Language; the watch follows the iPhone).
enum AppLanguage: String, CaseIterable, Identifiable {
    case system, en, fi
    var id: String { rawValue }
    static let key = "appLanguage"
    static var current: AppLanguage { AppLanguage(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? .system }
    /// Saves the choice; it takes effect the next time the app starts.
    static func apply(_ l: AppLanguage) {
        let d = UserDefaults.standard
        d.set(l.rawValue, forKey: key)
        if l == .system { d.removeObject(forKey: "AppleLanguages") } else { d.set([l.rawValue], forKey: "AppleLanguages") }
    }
    var title: LocalizedStringKey {
        switch self {
        case .system: return "System"
        case .en: return "English"
        case .fi: return "Suomi"
        }
    }
}
