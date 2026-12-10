#if os(iOS) && canImport(ActivityKit)
import ActivityKit
import Foundation

/// (1.33.0) The game on the iPhone's lock screen and Dynamic Island (Live Activity). The app fills it from what the
/// watch streams (LiveSession); the clocks run by themselves on the lock screen, so it is only updated when a number
/// changes.
public struct GameActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        public var start: Date
        public var paused: Bool
        public var inRound: Bool
        public var round: Int
        public var roundStart: Date?
        public var bpm: Int            // 0 = no reading
        public var zone: Int           // 0 rest … 5
        public var kills: Int
        public var hits: Int
        public var shots: Int
        public var ended: Bool

        public init(start: Date, paused: Bool, inRound: Bool, round: Int, roundStart: Date?, bpm: Int, zone: Int,
                    kills: Int, hits: Int, shots: Int, ended: Bool) {
            self.start = start; self.paused = paused; self.inRound = inRound; self.round = round
            self.roundStart = roundStart; self.bpm = bpm; self.zone = zone; self.kills = kills; self.hits = hits
            self.shots = shots; self.ended = ended
        }
    }

    public var gameID: String
    public var name: String
    public var activity: String        // ActivityKind raw value
    public var team: String?           // red / yellow / blue

    public init(gameID: String, name: String, activity: String, team: String?) {
        self.gameID = gameID; self.name = name; self.activity = activity; self.team = team
    }
}
#endif
