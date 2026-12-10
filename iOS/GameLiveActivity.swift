import Foundation
import ActivityKit

/// (1.33.0) Keeps the game on the lock screen and in the Dynamic Island while the watch records.
///
/// Fed from LiveSession (what the watch streams every couple of seconds, also with the app in the background) and
/// from an iPhone-only game. iOS starts a Live Activity only while the app is open, so it appears the first time the
/// app is on screen during a game – or straight away when the game is started with the app open – and then stays
/// until the game ends. The game and round clocks run by themselves; the rest is updated when it changes (at most
/// every 5 s, or at once for kills, hits and rounds).
final class GameLiveActivity {
    static let shared = GameLiveActivity()

    private var activity: Activity<GameActivityAttributes>?
    private var lastState: GameActivityAttributes.ContentState?
    private var lastPush = Date.distantPast

    var enabled: Bool { UserDefaults.standard.bool(forKey: PhoneSettings.Keys.liveActivity) }

    init() {
        // after an app restart: take over the one still showing
        activity = Activity<GameActivityAttributes>.activities.first { $0.activityState == .active }
    }

    /// Call on the main thread whenever LiveSession changed.
    func update(from live: LiveSession) {
        guard let id = live.id, let start = live.start else { return }
        if live.ended { end(gameID: id); return }
        guard enabled, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let fresh = live.bpmTime.map { Date().timeIntervalSince($0) < 60 } ?? false
        let state = GameActivityAttributes.ContentState(
            start: start, paused: live.paused, inRound: live.inRound, round: live.round, roundStart: live.roundStart,
            bpm: fresh ? Int(live.bpm.rounded()) : 0, zone: fresh ? live.zone : 0,
            kills: live.markers["kill"] ?? 0, hits: live.markers["hit"] ?? 0, shots: live.shots, ended: false)

        if let a = activity, a.attributes.gameID != id || a.activityState != .active {
            // another game's (or a dismissed) activity: close it, start this one
            end(gameID: a.attributes.gameID)
        }
        if activity == nil {
            let attrs = GameActivityAttributes(gameID: id, name: live.name, activity: live.activity,
                                               team: TeamShare.shared.side == Team.none.rawValue ? nil : TeamShare.shared.side)
            do {
                activity = try Activity.request(attributes: attrs, content: content(state), pushType: nil)
                lastState = state
                lastPush = Date()
            } catch {
                // the app is in the background: iOS only starts one while the app is open – tried again then
            }
            return
        }
        guard state != lastState else { return }
        let important = state.kills != lastState?.kills || state.hits != lastState?.hits
            || state.inRound != lastState?.inRound || state.round != lastState?.round || state.paused != lastState?.paused
        guard important || Date().timeIntervalSince(lastPush) >= 5 else { return }
        lastState = state
        lastPush = Date()
        let a = activity
        Task { await a?.update(content(state)) }
    }

    /// The game ended (or arrived on the iPhone): show the final numbers for a while, then go.
    func end(gameID: String) {
        guard let a = activity, a.attributes.gameID == gameID else { return }
        activity = nil
        var final = lastState
        final?.ended = true
        let finalContent = final.map { ActivityContent(state: $0, staleDate: nil) }
        lastState = nil
        Task { await a.end(finalContent, dismissalPolicy: .after(Date().addingTimeInterval(15 * 60))) }
    }

    /// The switch in Settings was turned off.
    func endAll() {
        activity = nil
        lastState = nil
        Task {
            for a in Activity<GameActivityAttributes>.activities { await a.end(nil, dismissalPolicy: .immediate) }
        }
    }

    private func content(_ s: GameActivityAttributes.ContentState) -> ActivityContent<GameActivityAttributes.ContentState> {
        // shown as old ("stale") when nothing has come from the watch for 2 minutes
        ActivityContent(state: s, staleDate: Date().addingTimeInterval(120))
    }
}
