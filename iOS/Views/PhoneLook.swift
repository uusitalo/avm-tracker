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
// MARK: - (1.35.0) the technical look: angled plates, monospace readouts, AVM orange

enum Tech {
    static let orange = Color(red: 1, green: 0.54, blue: 0)
    static let plateTop = Color(red: 0.115, green: 0.125, blue: 0.14)
    static let plateBottom = Color(red: 0.08, green: 0.085, blue: 0.1)
    static let dim = Color(red: 0.42, green: 0.44, blue: 0.48)
    static func mono(_ size: CGFloat, _ weight: Font.Weight = .medium) -> Font { .system(size: size, weight: weight, design: .monospaced) }
}

/// A plate with two cut corners (top left, bottom right).
struct ChamferShape: Shape {
    var cut: CGFloat = 8
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX + cut, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.maxY - cut))
        p.addLine(to: CGPoint(x: r.maxX - cut, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.maxY))
        p.addLine(to: CGPoint(x: r.minX, y: r.minY + cut))
        p.closeSubpath()
        return p
    }
}

/// Graphite plate, a colour stripe on the left edge, a thin light line on top.
struct TechPlate: View {
    var accent: Color = Tech.dim
    var cut: CGFloat = 8
    var flash: Double = 0
    var body: some View {
        ChamferShape(cut: cut)
            .fill(LinearGradient(colors: [Tech.plateTop, Tech.plateBottom], startPoint: .top, endPoint: .bottom))
            .overlay(alignment: .leading) { Rectangle().fill(accent).frame(width: 3) }
            .overlay(alignment: .top) { Rectangle().fill(Color.white.opacity(0.16)).frame(height: 1) }
            .overlay { ChamferShape(cut: cut).fill(accent.opacity(flash)) }
            .clipShape(ChamferShape(cut: cut))
    }
}

/// A solid colour plate with fine vertical lines: the main button of a page.
struct TechHero: View {
    var color: Color = Tech.orange
    var cut: CGFloat = 12
    var body: some View {
        ChamferShape(cut: cut)
            .fill(color)
            .overlay {
                Canvas { ctx, size in
                    var x: CGFloat = 0
                    while x < size.width {
                        ctx.fill(Path(CGRect(x: x, y: 0, width: 1, height: size.height)), with: .color(.black.opacity(0.09)))
                        x += 7
                    }
                }
            }
            .overlay { LinearGradient(colors: [.white.opacity(0.22), .clear, .black.opacity(0.1)], startPoint: .top, endPoint: .bottom) }
            .clipShape(ChamferShape(cut: cut))
    }
}


/// (1.35.0) What the menu page opens.
enum MenuAction { case phoneGame, teamMap, teamGames, cameras, live, stats, importHealth, settings }

/// (1.35.0) The menu as its own page (was the ⋯ drop-down): numbered plates with what each one is doing right now.
struct MenuPage: View {
    let open: (MenuAction) -> Void
    @EnvironmentObject private var store: SessionStore
    @ObservedObject private var live = LiveSession.shared
    @ObservedObject private var team = TeamShare.shared

    private let columns = [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .lastTextBaseline) {
                    VStack(alignment: .leading, spacing: 0) {
                        Text("// CONTROL").font(Tech.mono(11)).foregroundStyle(Tech.dim)
                        Text("MENU").font(.system(size: 30, weight: .heavy)).tracking(1)
                    }
                    Spacer()
                    Text(AppInfo.version).font(Tech.mono(11)).foregroundStyle(Tech.dim)
                }
                Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1)

                Button { open(.phoneGame) } label: {
                    HStack(spacing: 14) {
                        Image(systemName: "play.fill").font(.system(size: 20, weight: .bold))
                            .frame(width: 44, height: 44)
                            .overlay { Rectangle().stroke(Color.black, lineWidth: 2) }
                        VStack(alignment: .leading, spacing: 1) {
                            Text("MODE // NO WATCH").font(Tech.mono(10, .bold))
                            Text("START ON iPHONE").font(.system(size: 19, weight: .heavy)).tracking(0.5)
                        }
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.system(size: 17, weight: .bold))
                    }
                    .foregroundStyle(.black)
                    .padding(14)
                    .background { TechHero() }
                }
                .buttonStyle(TechPress())

                LazyVGrid(columns: columns, spacing: 10) {
                    tile("01", "map.fill", "Team map", Tech.orange, team.mates.isEmpty ? Text("OPEN") : Text("\(team.mates.count) LIVE"), led: !team.mates.isEmpty) { open(.teamMap) }
                    tile("02", "person.3.fill", "Team games", .blue, Text("SHARED"), led: false) { open(.teamGames) }
                    tile("03", "camera.fill", "Cameras", .green, Text("GOPRO"), led: false) { open(.cameras) }
                    tile("04", "waveform.path.ecg", "Live", .red, live.hasGame ? Text("REC") : Text("NO GAME"), led: live.hasGame) { open(.live) }
                    tile("05", "chart.bar.xaxis", "Stats", Tech.dim, Text("\(store.items.count) GAMES"), led: false) { open(.stats) }
                    tile("06", "square.and.arrow.down.on.square", "Import", Tech.dim, Text("FROM HEALTH"), led: false) { open(.importHealth) }
                }

                Button { open(.settings) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "slider.horizontal.3").foregroundStyle(Tech.dim)
                        Text("SETTINGS").font(.system(size: 14, weight: .bold)).tracking(0.5)
                        Spacer()
                        Text("CONFIG ›").font(Tech.mono(11)).foregroundStyle(Tech.dim)
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 13)
                    .background { TechPlate(accent: Color.white.opacity(0.25)) }
                }
                .buttonStyle(TechPress())
            }
            .padding(16)
        }
        .background {
            Color(red: 0.03, green: 0.035, blue: 0.04)
                .overlay { TechGrid().opacity(0.5) }
                .ignoresSafeArea()
        }
        .environment(\.colorScheme, .dark)
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func tile(_ no: String, _ icon: String, _ title: LocalizedStringKey, _ accent: Color, _ status: Text, led: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Image(systemName: icon).font(.system(size: 20, weight: .semibold)).foregroundStyle(accent == Tech.dim ? Color.white.opacity(0.8) : accent)
                    Spacer()
                    Text(verbatim: no).font(Tech.mono(10)).foregroundStyle(Tech.dim)
                }
                Spacer(minLength: 6)
                Text(title).font(.system(size: 14, weight: .bold)).textCase(.uppercase).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.7)
                HStack(spacing: 5) {
                    if led { Rectangle().fill(accent).frame(width: 6, height: 6).shadow(color: accent, radius: 3) }
                    status.font(Tech.mono(11)).foregroundStyle(accent == Tech.dim ? Color.white.opacity(0.55) : accent).lineLimit(1)
                }
            }
            .padding(.leading, 14).padding(.trailing, 10).padding(.vertical, 11)
            .frame(maxWidth: .infinity, minHeight: 92, alignment: .leading)
            .background { TechPlate(accent: accent, cut: 10) }
        }
        .buttonStyle(TechPress())
    }
}

/// Pressed plates sink a little.
struct TechPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .brightness(configuration.isPressed ? 0.08 : 0)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

/// The faint square grid behind the technical pages.
struct TechGrid: View {
    var body: some View {
        Canvas { ctx, size in
            let step: CGFloat = 14
            var x: CGFloat = 0
            while x < size.width { ctx.fill(Path(CGRect(x: x, y: 0, width: 0.5, height: size.height)), with: .color(.white.opacity(0.05))); x += step }
            var y: CGFloat = 0
            while y < size.height { ctx.fill(Path(CGRect(x: 0, y: y, width: size.width, height: 0.5)), with: .color(.white.opacity(0.05))); y += step }
        }
        .allowsHitTesting(false)
    }
}
