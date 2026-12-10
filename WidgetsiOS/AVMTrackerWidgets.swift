import WidgetKit
import SwiftUI

// iPhone home-screen and lock-screen widgets.

struct SnapshotEntry: TimelineEntry {
    let date: Date
    let snap: WidgetSnapshot
}

struct SnapshotProvider: TimelineProvider {
    func placeholder(in context: Context) -> SnapshotEntry {
        SnapshotEntry(date: Date(), snap: .sample)
    }

    func getSnapshot(in context: Context, completion: @escaping (SnapshotEntry) -> Void) {
        completion(SnapshotEntry(date: Date(), snap: context.isPreview ? .sample : .load()))
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<SnapshotEntry>) -> Void) {
        // the app asks for a redraw whenever something changes
        completion(Timeline(entries: [SnapshotEntry(date: Date(), snap: .load())], policy: .never))
    }
}

// MARK: - Last game

struct LastGameView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    var body: some View {
        if let g = entry.snap.last {
            switch family {
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text(g.name).font(.headline).lineLimit(1)
                    Text("\(Fmt.duration(g.duration)) · ♥ \(Fmt.bpm(g.hrAvg))/\(Fmt.bpm(g.hrMax))")
                    Text("\(Fmt.km(g.distance)) · \(g.rounds) rounds")
                }
                .font(.caption)
            case .systemMedium:
                HStack(alignment: .top, spacing: 14) {
                    VStack(alignment: .leading, spacing: 4) {
                        Label("Last game", systemImage: "scope").font(.caption2).foregroundStyle(.yellow)
                        Text(g.name).font(.headline).lineLimit(2)
                        Text(Date(timeIntervalSince1970: g.start), style: .date).font(.caption).foregroundStyle(.secondary)
                        Spacer(minLength: 0)
                        Text(Fmt.duration(g.duration)).font(.title2.bold()).monospacedDigit()
                    }
                    Spacer(minLength: 0)
                    VStack(alignment: .leading, spacing: 6) {
                        stat("heart.fill", "\(Fmt.bpm(g.hrAvg)) / \(Fmt.bpm(g.hrMax))", .red)
                        stat("point.topleft.down.to.point.bottomright.curvepath", Fmt.km(g.distance), .yellow)
                        stat("flag.checkered", "\(g.rounds) rounds", .green)
                        stat("star.fill", "\(g.markers) markers", .orange)
                        if g.shots > 0 { stat("burst", "\(g.shots) shots", .white) }
                    }
                }
            default:
                VStack(alignment: .leading, spacing: 3) {
                    Label("Last game", systemImage: "scope").font(.caption2).foregroundStyle(.yellow)
                    Text(g.name).font(.subheadline.bold()).lineLimit(2)
                    Spacer(minLength: 0)
                    Text(Fmt.duration(g.duration)).font(.title3.bold()).monospacedDigit()
                    HStack(spacing: 4) {
                        Image(systemName: "heart.fill").foregroundStyle(.red)
                        Text("\(Fmt.bpm(g.hrAvg))/\(Fmt.bpm(g.hrMax))").monospacedDigit()
                    }
                    .font(.caption)
                    Text(Fmt.km(g.distance)).font(.caption).foregroundStyle(.secondary)
                }
            }
        } else {
            VStack(spacing: 6) {
                Image(systemName: "applewatch")
                Text("No games yet").font(.caption)
            }
        }
    }

    private func stat(_ symbol: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 6) {
            Image(systemName: symbol).foregroundStyle(color).frame(width: 16)
            Text(tr(text)).monospacedDigit()
        }
        .font(.caption)
    }
}

struct LastGameWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "LastGame", provider: SnapshotProvider()) { entry in
            LastGameView(entry: entry)
                .widgetURL(URL(string: "avmtracker://session/\(entry.snap.last?.id ?? "")"))
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("Last game")
        .description("Your newest AVM Tracker session: time, heart rate, distance and rounds.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular])
    }
}

// MARK: - iPhone compass

struct CompassView: View {
    @Environment(\.widgetFamily) private var family
    let entry: SnapshotEntry

    private var since: Date? { entry.snap.compassSince.map { Date(timeIntervalSince1970: $0) } }

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                VStack(spacing: 0) {
                    Image(systemName: entry.snap.compassOn ? "location.north.circle.fill" : "location.north.circle")
                        .font(.title3)
                    if let since, entry.snap.compassOn {
                        Text(since, style: .timer).font(.system(size: 9)).monospacedDigit().multilineTextAlignment(.center)
                    } else {
                        Text("Off").font(.system(size: 10))
                    }
                }
            }
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 1) {
                Label("iPhone compass", systemImage: "location.north.circle").font(.headline)
                if let since, entry.snap.compassOn {
                    Text(since, style: .timer).monospacedDigit()
                } else {
                    Text("Off – tap to start")
                }
            }
            .font(.caption)
        default:
            VStack(alignment: .leading, spacing: 6) {
                Image(systemName: entry.snap.compassOn ? "location.north.circle.fill" : "location.north.circle")
                    .font(.largeTitle)
                    .foregroundStyle(entry.snap.compassOn ? Color.yellow : Color.secondary)
                Text("iPhone compass").font(.subheadline.bold())
                if let since, entry.snap.compassOn {
                    Text(since, style: .timer).font(.title3.bold()).monospacedDigit()
                    Text("Tap to stop").font(.caption2).foregroundStyle(.secondary)
                } else {
                    Text("Tap to start").font(.caption).foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct CompassWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "PhoneCompass", provider: SnapshotProvider()) { entry in
            CompassView(entry: entry)
                .widgetURL(URL(string: "avmtracker://compass/toggle"))
                .containerBackground(for: .widget) { Color.black }
        }
        .configurationDisplayName("iPhone compass")
        .description("Shows if the phone compass is recording. Tap to start or stop it.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

@main
struct AVMTrackerWidgets: WidgetBundle {
    var body: some Widget {
        LastGameWidget()
        CompassWidget()
        GameActivityWidget()          // (1.33.0) lock screen / Dynamic Island
    }
}
