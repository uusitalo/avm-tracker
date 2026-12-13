import SwiftUI

// MARK: - The look of the iPhone app
//
// Every page is the technical look of the menu page (below): a dark grid, angled graphite plates with a colour
// stripe, monospace readouts, "// SECTION" headers and AVM orange as the accent. The helpers here turn a List,
// Form or ScrollView into such a page; the shared tiles of a session are here too.

extension View {
    /// A page in the technical look: the dark grid behind, orange accent, always dark.
    func techPage() -> some View {
        self.scrollContentBackground(.hidden)
            .background { TechBackground() }
            .tint(Tech.orange)
            .environment(\.colorScheme, .dark)
    }

    /// A List or Form in the technical look. Give its sections `techRows()`.
    func techList() -> some View {
        self.listStyle(.grouped)
            .listSectionSpacing(6)
            .environment(\.defaultMinListHeaderHeight, 0)
            .contentMargins(.top, 4, for: .scrollContent)
            .techPage()
    }

    /// The rows of a section (or one row), each on its own plate.
    func techRows(_ accent: Color = Tech.dim, flash: Double = 0) -> some View {
        self.listRowBackground(
                TechPlate(accent: accent, cut: 8, flash: flash)
                    .padding(.horizontal, Tech.gutter).padding(.vertical, 2)
            )
            .listRowInsets(EdgeInsets(top: 11, leading: Tech.gutter + 15, bottom: 11, trailing: Tech.gutter + 12))
            .listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)
    }

    /// A row that draws its own plates (tile grids, maps, the main button): no plate behind it.
    func techBare() -> some View {
        self.listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 2, leading: Tech.gutter, bottom: 2, trailing: Tech.gutter))
            .listRowSeparator(.hidden)
            .listSectionSeparator(.hidden)
    }

    /// A plate behind content that is not a list row.
    func techCard(_ accent: Color = Tech.dim, cut: CGFloat = 10, flash: Double = 0) -> some View {
        self.background { TechPlate(accent: accent, cut: cut, flash: flash) }
    }

    /// A small plate floating over a map or a list (status, messages).
    func techChip(_ accent: Color = Tech.dim) -> some View {
        self.background {
            TechPlate(accent: accent, cut: 6)
                .overlay { ChamferShape(cut: 6).stroke(Color.white.opacity(0.16), lineWidth: 1) }
                .shadow(color: .black.opacity(0.5), radius: 6, y: 2)
        }
    }

    /// The main action of a page: a solid colour plate.
    func techButton(_ color: Color = Tech.orange, compact: Bool = false) -> some View {
        self.buttonStyle(TechButton(color: color, filled: true, compact: compact))
    }

    /// A secondary action: an outlined plate in its colour.
    func techOutlineButton(_ color: Color = Tech.orange, compact: Bool = false) -> some View {
        self.buttonStyle(TechButton(color: color, filled: false, compact: compact))
    }
}

/// The dark background with the faint grid.
struct TechBackground: View {
    var body: some View {
        Tech.bg
            .overlay { TechGrid().opacity(0.5) }
            .ignoresSafeArea()
    }
}

/// "// ROUTE" style section header. The text is the page's own string, shown in capitals.
struct TechHeader: View {
    private let text: Text
    init(_ key: LocalizedStringKey) { text = Text(key) }
    init(text: Text) { self.text = text }

    var body: some View {
        HStack(spacing: 6) {
            Text(verbatim: "//").foregroundStyle(Tech.orange.opacity(0.85))
            text.lineLimit(1).minimumScaleFactor(0.7)
        }
        .font(Tech.mono(12, .semibold))
        .textCase(.uppercase)
        .foregroundStyle(Tech.label)
        .padding(.top, 6)
    }
}

/// A section of a technical List: its rows on plates, the title as a "// TITLE" header, the footer in readable grey.
/// A row inside can still choose its own plate with `techRows(_:)` or none with `techBare()`.
struct TechSection<Content: View, Footer: View>: View {
    private let header: Text?
    private let accent: Color
    private let content: Content
    private let footer: Footer

    init(_ title: LocalizedStringKey, accent: Color = Tech.dim, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.header = Text(title); self.accent = accent; self.content = content(); self.footer = footer()
    }
    init(header: Text?, accent: Color = Tech.dim, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.header = header; self.accent = accent; self.content = content(); self.footer = footer()
    }
    init(accent: Color = Tech.dim, @ViewBuilder content: () -> Content, @ViewBuilder footer: () -> Footer) {
        self.header = nil; self.accent = accent; self.content = content(); self.footer = footer()
    }

    var body: some View {
        Section {
            content.techRows(accent)
        } header: {
            if let header { TechHeader(text: header) }
        } footer: {
            footer.font(.footnote).foregroundStyle(Tech.label)
        }
    }
}

extension TechSection where Footer == EmptyView {
    init(_ title: LocalizedStringKey, accent: Color = Tech.dim, @ViewBuilder content: () -> Content) {
        self.init(title, accent: accent, content: content, footer: { EmptyView() })
    }
    init(header: Text?, accent: Color = Tech.dim, @ViewBuilder content: () -> Content) {
        self.init(header: header, accent: accent, content: content, footer: { EmptyView() })
    }
    init(accent: Color = Tech.dim, @ViewBuilder content: () -> Content) {
        self.init(accent: accent, content: content, footer: { EmptyView() })
    }
}

/// A thin line between the parts of a plate.
struct TechRule: View {
    var body: some View { Rectangle().fill(Color.white.opacity(0.1)).frame(height: 1) }
}

/// Buttons as plates: solid colour with black text (the main action) or an outline in its colour.
struct TechButton: ButtonStyle {
    var color: Color = Tech.orange
    var filled = true
    var compact = false

    func makeBody(configuration: Configuration) -> some View {
        Face(configuration: configuration, color: color, filled: filled, compact: compact)
    }

    private struct Face: View {
        let configuration: Configuration
        let color: Color
        let filled: Bool
        let compact: Bool
        @Environment(\.isEnabled) private var enabled

        var body: some View {
            configuration.label
                .font(.system(size: compact ? 12.5 : 15, weight: .heavy))
                .textCase(.uppercase)
                .tracking(0.5)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // A compact button is one short word: it keeps its size, or a Spacer beside it takes half its room
                // and the word shrinks although the row has space (seen with Finnish "ALOITA").
                .fixedSize(horizontal: compact, vertical: false)
                .foregroundStyle(filled ? Color.black : Color.white)
                .padding(.horizontal, compact ? 12 : 14)
                .padding(.vertical, compact ? 8 : 12)
                .background {
                    if filled {
                        TechHero(color: color, cut: compact ? 6 : 9)
                    } else {
                        ChamferShape(cut: compact ? 6 : 9).fill(color.opacity(0.16))
                            .overlay { ChamferShape(cut: compact ? 6 : 9).stroke(color.opacity(0.85), lineWidth: 1.2) }
                    }
                }
                .contentShape(Rectangle())
                .opacity(enabled ? 1 : 0.4)
                .scaleEffect(configuration.isPressed ? 0.96 : 1)
                .brightness(configuration.isPressed ? 0.08 : 0)
                .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
        }
    }
}

/// A stat tile: a plate with the stat's colour as its stripe, the label small in capitals, the value as a readout.
struct StatTile: View {
    let icon: String
    let title: String
    let value: String
    var color: Color = Tech.orange

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(alignment: .top, spacing: 5) {
                Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color).frame(height: 14)
                TechTileLabel(title)
            }
            Spacer(minLength: 0)
            Text(tr(value))
                .font(Tech.mono(18, .bold))
                .foregroundStyle(.white)
                .lineLimit(1)
                .minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.leading, 13).padding(.trailing, 8).padding(.vertical, 10)
        .background { TechPlate(accent: color, cut: 8) }
    }
}

/// The small label of a tile, in capitals. A long one (Finnish) goes on two lines when it has two words;
/// one long word is made a little smaller instead of being cut in the middle.
struct TechTileLabel: View {
    let key: String
    var alignment: TextAlignment = .leading
    init(_ key: String, alignment: TextAlignment = .leading) { self.key = key; self.alignment = alignment }

    var body: some View {
        let words = String(localized: String.LocalizationValue(key)).contains(" ")
        Text(tr(key)).font(Tech.mono(10.5, .semibold)).textCase(.uppercase).foregroundStyle(Tech.label)
            .lineLimit(words ? 2 : 1).minimumScaleFactor(words ? 0.85 : 0.7)
            .multilineTextAlignment(alignment)
            .fixedSize(horizontal: false, vertical: true)
    }
}

/// Tiles in equal columns; every tile of a row is as tall as the tallest one, so the plates line up.
struct TechTileGrid: Layout {
    var columns = 3
    var spacing: CGFloat = 8

    private func columnWidth(_ width: CGFloat) -> CGFloat {
        max(0, (width - spacing * CGFloat(columns - 1)) / CGFloat(columns))
    }

    private func rowHeights(_ subviews: Subviews, column: CGFloat) -> [CGFloat] {
        stride(from: 0, to: subviews.count, by: columns).map { start in
            subviews[start..<min(start + columns, subviews.count)]
                .map { $0.sizeThatFits(ProposedViewSize(width: column, height: nil)).height }
                .max() ?? 0
        }
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 320
        let heights = rowHeights(subviews, column: columnWidth(width))
        return CGSize(width: width, height: heights.reduce(0, +) + spacing * CGFloat(max(0, heights.count - 1)))
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let column = columnWidth(bounds.width)
        let heights = rowHeights(subviews, column: column)
        var y = bounds.minY
        for (row, height) in heights.enumerated() {
            for c in 0..<columns {
                let i = row * columns + c
                guard i < subviews.count else { break }
                subviews[i].place(at: CGPoint(x: bounds.minX + CGFloat(c) * (column + spacing), y: y),
                                  proposal: ProposedViewSize(width: column, height: height))
            }
            y += height + spacing
        }
    }
}

/// The top of a session: the team colour as the stripe, the three numbers that matter, and the time in zones as one bar.
struct SessionHero: View {
    let summary: SessionSummary
    let date: Date

    private var color: Color {
        let c = PhoneColors.team(summary.team)
        return summary.team == nil ? Tech.orange : c
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            HStack(spacing: 12) {
                Image(systemName: (ActivityKind(rawValue: summary.activity) ?? .airsoft).symbol)
                    .font(.system(size: 19, weight: .bold))
                    .foregroundStyle(.black)
                    .frame(width: 44, height: 44)
                    .background { ChamferShape(cut: 7).fill(color) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(summary.name).font(.system(size: 19, weight: .heavy)).foregroundStyle(.white).lineLimit(2)
                    Text(date.formatted(date: .complete, time: .shortened))
                        .font(Tech.mono(11.5)).textCase(.uppercase).foregroundStyle(Tech.label)
                        .lineLimit(2)
                }
            }
            TechRule()
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                big(Fmt.duration(summary.duration), "time", .white)
                big(Fmt.bpm(summary.hrAvg), "avg bpm", .red)
                big(Fmt.km(summary.distanceGPS), "distance", .cyan)
            }
            ZoneStrip(zoneSeconds: summary.zoneSeconds)
        }
        .padding(.leading, 17).padding(.trailing, 14).padding(.vertical, 15)
        .background { TechPlate(accent: color, cut: 12, flash: 0.06) }
    }

    private func big(_ value: String, _ label: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 1) {
            Text(tr(value)).font(Tech.mono(25, .heavy))
                .foregroundStyle(c).lineLimit(1).minimumScaleFactor(0.5)
            TechTileLabel(label)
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
                        Rectangle().fill(PhoneColors.zone(z))
                            .frame(width: max(3, (geo.size.width - 10) * zoneSeconds[z] / total))
                    }
                }
            }
        }
        .frame(height: 8)
        .accessibilityLabel("Time in heart-rate zones")
    }
}

/// One heart-rate zone as a bar: name, share of the time, the value on the right.
struct ZoneBarRow: View {
    let zone: Int
    let share: Double
    let value: String
    var valueWidth: CGFloat = 60

    var body: some View {
        HStack(spacing: 8) {
            Text(zoneLabel(zone)).font(Tech.mono(12, .semibold)).textCase(.uppercase).foregroundStyle(Tech.label)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(width: 58, alignment: .leading)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Rectangle().fill(PhoneColors.zone(zone).opacity(0.15))
                    Rectangle().fill(PhoneColors.zone(zone))
                        .frame(width: max(4, geo.size.width * share))
                }
            }
            .frame(height: 10)
            Text(value).font(Tech.mono(12.5, .semibold)).foregroundStyle(.white)
                .frame(width: valueWidth, alignment: .trailing)
        }
    }
}

/// The strip above the list: all games in three numbers.
struct TotalsStrip: View {
    let items: [SessionItem]

    var body: some View {
        let sums = items.compactMap(\.summary)
        TechTileGrid {
            StatTile(icon: "flag.checkered", title: "Games", value: "\(sums.count)", color: Tech.orange)
            StatTile(icon: "clock.fill", title: "Hours", value: String(format: "%.1f", sums.reduce(0) { $0 + $1.duration } / 3600), color: .yellow)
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
    /// The page behind the plates.
    static let bg = Color(red: 0.03, green: 0.035, blue: 0.04)
    /// Small labels that must be read (dates, units, captions on plates): lighter than `dim`.
    static let label = Color(red: 0.64, green: 0.66, blue: 0.7)
    /// From the screen's edge to a plate.
    static let gutter: CGFloat = 14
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

/// (1.35.5) A heart-rate zone's name, looked up in the string catalog ("Rest", "Zone 3").
func zoneLabel(_ zone: Int) -> LocalizedStringKey { zone == 0 ? "Rest" : "Zone \(zone)" }
