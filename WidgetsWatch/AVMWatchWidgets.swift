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

/// (1.35.4) The app icon's GPS pin with the house in its head, as one shape for the watch face.
struct PinGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let r = min(rect.width * 0.5, rect.height * 0.40)
        let c = CGPoint(x: rect.midX, y: rect.minY + r)
        let tip = CGPoint(x: rect.midX, y: rect.maxY)
        let d = max(1.05, (tip.y - c.y) / r)
        let cosT = 1 / d, sinT = (1 - cosT * cosT).squareRoot()
        var p = Path()
        // the pin: a circle with two tangent lines down to the tip
        p.move(to: tip)
        p.addLine(to: CGPoint(x: c.x - sinT * r, y: c.y + cosT * r))
        let a0 = Angle(radians: Double(atan2(cosT, -sinT))), a1 = Angle(radians: Double(atan2(cosT, sinT)))
        p.addArc(center: c, radius: r, startAngle: a0, endAngle: a1, clockwise: false)
        p.closeSubpath()
        // the hole in its head
        let h = r * 0.74
        p.addEllipse(in: CGRect(x: c.x - h, y: c.y - h, width: h * 2, height: h * 2))
        // the house inside the hole
        p.move(to: CGPoint(x: c.x - h * 0.62, y: c.y - h * 0.02))
        p.addLine(to: CGPoint(x: c.x, y: c.y - h * 0.62))
        p.addLine(to: CGPoint(x: c.x + h * 0.62, y: c.y - h * 0.02))
        p.closeSubpath()
        p.addRect(CGRect(x: c.x - h * 0.42, y: c.y - h * 0.02, width: h * 0.84, height: h * 0.50))
        return p
    }
}

struct PinIcon: View {
    var size: CGFloat
    var body: some View {
        PinGlyph().fill(style: FillStyle(eoFill: true)).frame(width: size * 0.78, height: size)
            .accessibilityHidden(true)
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
                            .font(.system(size: 10, weight: .bold, design: .monospaced))
                            .monospacedDigit()
                            .multilineTextAlignment(.center)
                    }
                } else {
                    PinIcon(size: 30)
                }
            }
        case .accessoryCorner:
            Group {
                if start == nil { PinIcon(size: 24) } else { Image(systemName: "record.circle").font(.title3) }
            }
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
                    Text(entry.snap.recordingName ?? "Recording").font(.system(.headline, design: .monospaced)).lineLimit(1)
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
                    HStack(spacing: 4) { PinIcon(size: 15); Text("AVM Tracker").font(.system(.headline, design: .monospaced)) }
                    Text(g.name).lineLimit(1)
                    Text("\(Fmt.duration(g.duration)) · ♥ \(Fmt.bpm(g.hrAvg))").foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 4) { PinIcon(size: 15); Text("AVM Tracker").font(.system(.headline, design: .monospaced)) }
                    Text("Tap to start a game")
                }
            }
            .font(.system(.caption, design: .monospaced))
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
