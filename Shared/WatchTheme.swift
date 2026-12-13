import Foundation

/// (1.20.0) How the watch's first game page looks. Each one has its own layout, not just other colours.
/// Chosen on the watch (Settings › Theme) or on the iPhone (Settings › Watch theme); the two stay in step.
public enum WatchTheme: String, CaseIterable, Identifiable, Codable {
    case tech, glass, hud, stack, night, arm

    public var id: String { rawValue }
    public static let key = "watchTheme"

    public var title: String {
        switch self {
        case .tech: return "Tech"
        case .glass: return "Glass"
        case .hud: return "Tactical"
        case .stack: return "Tiles"
        case .night: return "Night ring"
        case .arm: return "Matriarkka ARM"
        }
    }

    public var blurb: String {
        switch self {
        case .tech: return "Graphite and orange: the clock, heart-rate zones and angled plates, matching the menus."
        case .glass: return "Liquid Glass over the live heartbeat line, heart rate big in the middle."
        case .hud: return "Dark green with a soft glow: the round clock big in the middle, heart rate and distance on cards below."
        case .stack: return "Four big tiles – time, heart rate, distance, shots. Nothing moves: the lightest on the battery."
        case .night: return "Dark red for night games: heart rate inside a glowing ring that fills up towards your max."
        case .arm: return "Black and ARM cyan with the Airsoft Rental Matriarkka logo and its bracket frames."
        }
    }

    public var icon: String {
        switch self {
        case .tech: return "cpu.fill"
        case .glass: return "drop.fill"
        case .hud: return "viewfinder"
        case .stack: return "square.grid.2x2.fill"
        case .night: return "moon.fill"
        case .arm: return "a.square.fill"
        }
    }

    /// (1.35.4) the theme of a watch that has never chosen one
    public static let fallback: WatchTheme = .tech

    public static var current: WatchTheme {
        WatchTheme(rawValue: UserDefaults.standard.string(forKey: key) ?? "") ?? fallback
    }
}
