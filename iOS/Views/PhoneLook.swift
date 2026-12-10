import SwiftUI

// MARK: - (1.9.0) The modern look of the iPhone app
//
// Liquid Glass (iOS 26+) on the controls only: buttons and the floating banner. The bars, sheets and menus are the
// system's own glass. Content – cards, tiles, charts, rows – stays solid, as Apple's design rules ask.
// On iOS 17–18 the same screens use the bordered buttons and materials they had.

extension View {
    /// The one main action of a screen.
    @ViewBuilder
    func primaryGlassButton(_ tint: Color) -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glassProminent).tint(tint)
        } else {
            self.buttonStyle(.borderedProminent).tint(tint)
        }
    }

    /// A secondary action.
    @ViewBuilder
    func secondaryGlassButton() -> some View {
        if #available(iOS 26.0, *) {
            self.buttonStyle(.glass)
        } else {
            self.buttonStyle(.bordered)
        }
    }

    /// A message floating over the list.
    @ViewBuilder
    func floatingGlass() -> some View {
        if #available(iOS 26.0, *) {
            self.glassEffect(.regular, in: Capsule())
        } else {
            self.background(.thinMaterial, in: Capsule())
        }
    }

    /// A content card (solid, never glass).
    func contentCard(_ radius: CGFloat = 20) -> some View {
        self.background {
            RoundedRectangle(cornerRadius: radius, style: .continuous).fill(Color(.secondarySystemGroupedBackground))
        }
    }
}

/// A coloured stat tile: icon + label on top, the value big.
struct StatTile: View {
    let icon: String
    let title: String
    let value: String
    var color: Color = .accentColor

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.caption.weight(.bold)).foregroundStyle(color)
                Text(tr(title)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Text(tr(value))
                .font(.system(.title3, design: .rounded).weight(.semibold))
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background { RoundedRectangle(cornerRadius: 16, style: .continuous).fill(color.opacity(0.12)) }
    }
}

/// The top of a session: the team colour as a soft glow, the three numbers that matter, and the time in zones as one bar.
struct SessionHero: View {
    let summary: SessionSummary
    let date: Date

    private var color: Color {
        let c = PhoneColors.team(summary.team)
        return summary.team == nil ? .yellow : c
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Image(systemName: (ActivityKind(rawValue: summary.activity) ?? .airsoft).symbol)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background { Circle().fill(color.gradient) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(summary.name).font(.system(.title3, design: .rounded).weight(.bold)).lineLimit(2)
                    Text(date.formatted(date: .complete, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                }
            }
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                big(Fmt.duration(summary.duration), "time", .primary)
                big(Fmt.bpm(summary.hrAvg), "avg bpm", .red)
                big(Fmt.km(summary.distanceGPS), "distance", .cyan)
            }
            ZoneStrip(zoneSeconds: summary.zoneSeconds)
        }
        .padding(16)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(LinearGradient(colors: [color.opacity(0.38), color.opacity(0.08)], startPoint: .topLeading, endPoint: .bottomTrailing))
        }
    }

    private func big(_ value: String, _ label: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr(value)).font(.system(size: 30, weight: .bold, design: .rounded)).monospacedDigit()
                .foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.5)
            Text(tr(label)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

/// Time in each heart-rate zone as one segmented bar.
struct ZoneStrip: View {
    let zoneSeconds: [Double]

    var body: some View {
        let total = max(1, zoneSeconds.reduce(0, +))
        GeometryReader { geo in
            HStack(spacing: 2) {
                ForEach(zoneSeconds.indices, id: \.self) { z in
                    if zoneSeconds[z] / total > 0.005 {
                        Capsule().fill(PhoneColors.zone(z))
                            .frame(width: max(3, (geo.size.width - 10) * zoneSeconds[z] / total))
                    }
                }
            }
        }
        .frame(height: 8)
        .accessibilityLabel("Time in heart-rate zones")
    }
}

/// The strip above the list: all games in three numbers.
struct TotalsStrip: View {
    let items: [SessionItem]

    var body: some View {
        let sums = items.compactMap(\.summary)
        HStack(spacing: 10) {
            StatTile(icon: "flag.checkered", title: "Games", value: "\(sums.count)", color: .yellow)
            StatTile(icon: "clock.fill", title: "Hours", value: String(format: "%.1f", sums.reduce(0) { $0 + $1.duration } / 3600), color: .orange)
            StatTile(icon: "figure.walk", title: "Distance", value: Fmt.km(sums.reduce(0) { $0 + $1.distanceGPS }), color: .cyan)
        }
    }
}
