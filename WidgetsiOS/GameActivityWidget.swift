import ActivityKit
import WidgetKit
import SwiftUI

// (1.33.0) The game on the lock screen and in the Dynamic Island.

private typealias GameState = GameActivityAttributes.ContentState

private func zoneColor(_ z: Int) -> Color {
    switch z {
    case 1: return .blue
    case 2: return .green
    case 3: return .yellow
    case 4: return .orange
    case 5: return .red
    default: return .white
    }
}

private func teamColor(_ raw: String?) -> Color {
    switch raw {
    case "red": return .red
    case "blue": return .blue
    case "yellow": return .yellow
    default: return .yellow
    }
}

/// The big clock: the round's time in a round, else the game's. Runs by itself; frozen (with a pause sign) when paused.
private struct GameClock: View {
    let state: GameState
    var body: some View {
        let from = state.inRound ? (state.roundStart ?? state.start) : state.start
        if state.paused || state.ended {
            Text(Fmt.duration(max(0, Date().timeIntervalSince(from))))
        } else {
            Text(timerInterval: from...Date.distantFuture, countsDown: false)
        }
    }
}

private struct HeartLabel: View {
    let state: GameState
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: "heart.fill").foregroundStyle(.red)
            Text(state.bpm > 0 ? "\(state.bpm)" : "–").foregroundStyle(zoneColor(state.zone))
        }
        .monospacedDigit()
    }
}

private struct Counter: View {
    let symbol: String
    let value: Int
    let color: Color
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: symbol).foregroundStyle(color)
            Text("\(value)").monospacedDigit()
        }
    }
}

private struct LockScreenView: View {
    let context: ActivityViewContext<GameActivityAttributes>

    var body: some View {
        let s = context.state
        let accent = teamColor(context.attributes.team)
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: "scope").foregroundStyle(accent)
                Text(context.attributes.name).font(.subheadline.bold()).lineLimit(1)
                Spacer(minLength: 4)
                if s.ended {
                    Text("Game over").font(.caption.bold()).foregroundStyle(.secondary)
                } else if s.paused {
                    Label("Paused", systemImage: "pause.fill").font(.caption.bold()).foregroundStyle(.orange)
                } else if s.inRound {
                    Text("Round \(s.round)").font(.caption.bold()).foregroundStyle(.green)
                } else if context.isStale {
                    Text("No update").font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline) {
                GameClock(state: s)
                    .font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                    .foregroundStyle(s.paused ? .orange : .white)
                Spacer(minLength: 8)
                HeartLabel(state: s).font(.system(size: 24, weight: .semibold, design: .rounded))
            }
            HStack(spacing: 16) {
                Counter(symbol: "scope", value: s.kills, color: .orange)
                Counter(symbol: "cross.case.fill", value: s.hits, color: .red)
                Counter(symbol: "burst.fill", value: s.shots, color: .yellow)
                Spacer(minLength: 0)
                if s.inRound { Text("Game \(Fmt.duration(max(0, Date().timeIntervalSince(s.start))))").foregroundStyle(.secondary) }
            }
            .font(.footnote.weight(.semibold))
        }
        .padding(14)
        .activityBackgroundTint(.black.opacity(0.75))
        .activitySystemActionForegroundColor(.yellow)
    }
}

struct GameActivityWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: GameActivityAttributes.self) { context in
            LockScreenView(context: context)
                .widgetURL(URL(string: "avmtracker://live"))
        } dynamicIsland: { context in
            let s = context.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(s.inRound ? "Round \(s.round)" : "Game").font(.caption2).foregroundStyle(.secondary)
                        GameClock(state: s).font(.title2.bold()).monospacedDigit()
                            .foregroundStyle(s.paused ? .orange : .white)
                    }
                }
                DynamicIslandExpandedRegion(.trailing) {
                    HeartLabel(state: s).font(.title2.bold())
                }
                DynamicIslandExpandedRegion(.bottom) {
                    HStack(spacing: 18) {
                        Counter(symbol: "scope", value: s.kills, color: .orange)
                        Counter(symbol: "cross.case.fill", value: s.hits, color: .red)
                        Counter(symbol: "burst.fill", value: s.shots, color: .yellow)
                        Spacer(minLength: 0)
                        Text(context.attributes.name).lineLimit(1).foregroundStyle(.secondary)
                    }
                    .font(.footnote.weight(.semibold))
                }
            } compactLeading: {
                HeartLabel(state: s).font(.caption.bold())
            } compactTrailing: {
                GameClock(state: s).font(.caption.bold()).monospacedDigit()
                    .frame(maxWidth: 52)
                    .foregroundStyle(s.inRound ? .green : .white)
            } minimal: {
                Image(systemName: "scope").foregroundStyle(teamColor(context.attributes.team))
            }
            .widgetURL(URL(string: "avmtracker://live"))
            .keylineTint(teamColor(context.attributes.team))
        }
    }
}
