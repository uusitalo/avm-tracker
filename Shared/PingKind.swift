import SwiftUI

/// (1.33.0) A call to the team. Contact, Need help and Regroup are sent where you are;
/// (1.34.0) Enemy and Go here are marked at any spot on the iPhone's team map.
enum PingKind: String, CaseIterable, Identifiable {
    case contact, help, regroup, enemy, move
    var id: String { rawValue }

    /// The calls sent at your own position (the watch's picker, the iPhone game's buttons).
    static let atMe: [PingKind] = [.contact, .help, .regroup]
    /// The calls for a spot marked on the map.
    static let onMap: [PingKind] = [.enemy, .contact, .move, .regroup, .help]

    var title: LocalizedStringKey {
        switch self {
        case .contact: return "Contact"
        case .help: return "Need help"
        case .regroup: return "Regroup"
        case .enemy: return "Enemy"
        case .move: return "Go here"
        }
    }
    var symbol: String {
        switch self {
        case .contact: return "exclamationmark.triangle.fill"
        case .help: return "cross.circle.fill"
        case .regroup: return "arrow.triangle.merge"
        case .enemy: return "binoculars.fill"
        case .move: return "flag.fill"
        }
    }
    var color: Color {
        switch self {
        case .contact: return .red
        case .help: return .orange
        case .regroup: return .green
        case .enemy: return .purple
        case .move: return .cyan
        }
    }
}
