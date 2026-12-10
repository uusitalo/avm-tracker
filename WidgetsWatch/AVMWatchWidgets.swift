import WidgetKit
import SwiftUI

// Watch face complication / Smart Stack widget. Tap opens AVM Tracker; while a
// game is recording it shows the running time (and the round's time).

struct WatchEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot
}

struct WatchProvider: TimelineProvider {
    func placeholder(in context: Context) -> WatchEntry {
        WatchEntry(date: Date(), snap: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (WatchEntry) -> Void) {
        completion(WatchEntry(date: Date(), snap: context.isPreview ? .sample : .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<WatchEntry>) -> Void) {
        // the app asks for a redraw when a game or round starts or ends
        completion(Timeline(entries: [WatchEntry(date: Date(), snap: .load())], policy: .never))
    }
}

struct AVMStatusView: View {
    @Environment(\.widgetFamily) private var family
    let entry: WatchEntry

    private var start: Date? {
        guard entry.snap.recording, let s = entry.snap.recordingStart else { return nil }
        return Date(timeIntervalSince1970: s)
    }

    private var roundStart: Date? {
        guard entry.snap.recording, entry.snap.inRound, let s = entry.snap.roundStart else { return nil }
        return Date(timeIntervalSince1970: s)
    }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                if let start {
                    VStack(spacing: 0) {
                        Image(systemName: "record.circle").foregroundStyle(.red)
                        Text(start, style: .timer)
                            .font(.system(size: 10, weight: .semibold))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                    }
                } else {
                    Image(systemName: "scope").font(.title2)
                }
            }
        case .accessoryCorner:
            Image(systemName: start == nil ? "scope" : "record.circle")
                .font(.title3)
                .widgetLabel {
                    if let start {
                        Text(start, style: .timer)
                    } else {
                        Text("AVM")
                    }
                }
        case .accessoryInline:
            if let start {
                Text("● AVM ") + Text(start, style: .timer)
            } else {
                Text("AVM Tracker")
            }
        default:
            VStack(alignment: .leading, spacing: 1) {
                if let start {
                    Text(entry.snap.recordingName ?? "Recording").font(.headline).lineLimit(1)
                    HStack(spacing: 4) {
                        Image(systemName: "record.circle").foregroundStyle(.red)
                        Text(start, style: .timer).monospacedDigit()
                    }
                    if let roundStart {
                        (Text("Round \(entry.snap.roundNumber) · ") + Text(roundStart, style: .timer))
                            .foregroundStyle(.green)
                    } else {
                        Text("Off game").foregroundStyle(.secondary)
                    }
                } else if let g = entry.snap.last {
                    Text("AVM Tracker").font(.headline)
                    Text(g.name).lineLimit(1)
                    Text("\(Fmt.duration(g.duration)) · ♥ \(Fmt.bpm(g.hrAvg))").foregroundStyle(.secondary)
                } else {
                    Text("AVM Tracker").font(.headline)
                    Text("Tap to start a game")
                }
            }
            .font(.caption)
        }
    }
}

struct AVMStatusWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "AVMStatus", provider: WatchProvider()) { entry in
            AVMStatusView(entry: entry)
                .containerBackground(for: .widget) { Color.clear }
        }
        .configurationDisplayName("AVM Tracker")
        .description("Start a game, or see the running one.")
        .supportedFamilies([.accessoryCircular, .accessoryRectangular, .accessoryCorner, .accessoryInline])
    }
}

@main
struct AVMWatchWidgets: WidgetBundle {
    var body: some Widget {
        AVMStatusWidget()
    }
}
