import SwiftUI
import MapKit
import Charts

struct ShareFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct SessionDetailView: View {
    let item: SessionItem
    @EnvironmentObject private var store: SessionStore

    @State private var session: Session?
    @State private var track: [LocSample] = []
    @State private var summary: SessionSummary?
    @State private var heading: HeadingReport?
    @State private var actions: [ActionMoment] = []
    @State private var indoorPath: [IndoorPoint] = []
    @State private var loadError: String?
    @State private var busy: String?
    @State private var shareFile: ShareFile?
    @State private var message: String?
    @State private var renaming = false
    @State private var newName = ""
    @ObservedObject private var tg = TeamGames.shared       // (1.27.0)

    var body: some View {
        List {
            if let s = session, let sum = summary {
                Section {
                    SessionHero(summary: sum, date: Date(timeIntervalSince1970: sum.start))
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }
                Section {
                    StatsGrid(summary: sum)
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if !track.isEmpty {
                    Section("Route") {
                        RouteMapView(session: s, track: track)
                            .frame(height: 300)
                            .listRowInsets(EdgeInsets())
                        Text("Line colour = heart-rate zone. Pins = markers.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if s.isFishing {
                    Section("Fishing") {
                        let f = s.fishing
                        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
                            StatTile(icon: "figure.fishing", title: "Casts", value: "\(f.casts)", color: .teal)
                            StatTile(icon: "fish.fill", title: "Fish", value: "\(f.fish)", color: .green)
                            StatTile(icon: "water.waves", title: "Bites", value: "\(f.bites)", color: .cyan)
                            StatTile(icon: "arrow.triangle.2.circlepath", title: "Reeling", value: Fmt.duration(f.reelSeconds), color: .orange)
                            StatTile(icon: "dial.medium", title: "Reel turns", value: "≈ \(Int(f.reelTurns.rounded()))", color: .orange)
                            StatTile(icon: "divide", title: "Casts per fish", value: f.castsPerFish.map { String(format: "%.0f", $0) } ?? "–", color: .gray)
                        }
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                        Text("Casts come from the swing of your arm, reeling from the steady turning of your hand. Wear the watch on the casting arm for casts, on the reel hand for reeling.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                if indoorPath.count > 1 {
                    Section(s.isIndoor ? "Indoor path (steps × facing)" : "Path from steps") {
                        IndoorPathView(points: indoorPath)
                            .frame(height: 260)
                            .padding(.vertical, 6)
                        Text("Drawn from steps and the direction you faced – shape is right, it drifts a few metres. Floors from the barometer.")
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                    }
                }

                if !actions.isEmpty {
                    Section("Action moments") {
                        ForEach(actions) { a in
                            HStack {
                                Image(systemName: ActionMomentStyle.symbol(a.kind))
                                    .foregroundStyle(ActionMomentStyle.color(a.kind))
                                    .frame(width: 24)
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(tr(a.title)).font(.subheadline)
                                    Text("\(Fmt.duration(a.start - s.startTime)) · \(Int(a.duration.rounded())) s")
                                        .font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                ProgressView(value: a.score).frame(width: 50)
                            }
                        }
                        Text("Sprints, pushes, shot bursts and heart-rate spikes are kept by the video editor's Auto edit; quiet spells are cut.")
                            .font(.caption2).foregroundStyle(.secondary)
                    }
                }

                if !s.heartRate.isEmpty {
                    Section("Heart rate") {
                        HRChartView(session: s)
                            .frame(height: 210)
                            .padding(.vertical, 6)
                        ZoneBars(summary: sum)
                    }
                }

                if !s.roundIntervals.isEmpty {
                    Section("Rounds (Game on → Game over)") {
                        ForEach(s.roundIntervals) { r in
                            RoundRow(session: s, round: r)
                        }
                    }
                }

                if !s.markers.isEmpty {
                    Section("Markers") {
                        ForEach(s.markers) { m in
                            HStack {
                                Image(systemName: PhoneColors.markerSymbol(m.type))
                                    .foregroundStyle(PhoneColors.marker(m.type))
                                    .frame(width: 24)
                                Text(tr(m.title))
                                Spacer()
                                Text(Fmt.duration(m.t - s.startTime))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                                Text(Date(timeIntervalSince1970: m.t).formatted(date: .omitted, time: .standard))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            .font(.subheadline)
                        }
                    }
                }

                Section("kuulaportti.fi") {
                    if let e = s.event {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(e.name).font(.headline)
                            Text([e.place, e.organizer].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            if let side = e.side, !side.isEmpty {
                                HStack(spacing: 6) {
                                    Circle().fill(Color(hex: e.color) ?? .gray).frame(width: 10, height: 10)
                                    Text("Your side: \(side)").font(.caption)
                                }
                            } else if !e.signedUp {
                                Text("You weren't on the sign-up list").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        if let u = e.url, let link = URL(string: u) {
                            Link(destination: link) {
                                Label("Open the game on kuulaportti.fi", systemImage: "safari")
                            }
                        }
                    } else {
                        Text(s.namedBy == "place" ? "No kuulaportti game that day – named after the field." : "No game found yet.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    Button {
                        findGame()
                    } label: {
                        Label("Find the game again", systemImage: "magnifyingglass")
                    }
                    .disabled(busy != nil)
                }

                // (1.33.0) one picture of the game to share
                Section {
                    Button { makeCard() } label: {
                        Label("Share game card", systemImage: "photo.on.rectangle.angled")
                    }
                    .disabled(busy != nil)
                } footer: {
                    Text("One picture with the route on the map, time, distance, heart rate, kills, hits and shots – for Instagram, WhatsApp or the team chat.")
                }

                Section {
                    ForEach(ExportKind.allCases) { kind in
                        if kind == ExportKind.allCases.first {
                            Button {
                                export(kind)
                            } label: {
                                Label(kind.title, systemImage: kind.symbol)
                                    .font(.headline)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 4)
                            }
                            .primaryGlassButton(.yellow)
                            .foregroundStyle(.black)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                            .disabled(busy != nil)
                        } else {
                            Button {
                                export(kind)
                            } label: {
                                Label(kind.title, systemImage: kind.symbol)
                            }
                            .disabled(busy != nil)
                        }
                    }
                } header: {
                    Text("Export for the video editor")
                } footer: {
                    Text("The package has everything: GPX with heart rate, CSV files (heart rate per reading and per second, route, markers, rounds, wrist shots), summary.json, the raw log, and an apple_health_export folder that reads like Health's own export. Copies are also kept in Files › On My iPhone › AVM Tracker › Exports.")
                }

                // (1.27.0) share this game with everyone on the same team code
                Section {
                    if tg.busy.contains(item.id) {
                        HStack { ProgressView(); Text("Sending to the team…").foregroundStyle(.secondary) }
                    } else if tg.isShared(item.id) {
                        Label("Shared with team \(tg.code)", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                        Button(role: .destructive) {
                            tg.unshare(sessionID: item.id) { err in message = err }
                        } label: { Label("Take off the team list", systemImage: "xmark.circle") }
                    } else {
                        Button { shareWithTeam() } label: {
                            Label("Share with team", systemImage: "person.3.fill")
                        }
                        .disabled(busy != nil || !tg.hasCode)
                    }
                    NavigationLink { TeamGamesView() } label: {
                        Label("Team games", systemImage: "tray.and.arrow.down")
                    }
                } header: {
                    Text("Team")
                } footer: {
                    Text(tg.hasCode
                         ? "Everyone with team code \(tg.code) can download this game's package (route, heart rate, rounds, markers) to their own video editor."
                         : "Set a team code in ⋯ › Settings › Team map to share games with your team.")
                }

                Section("Data") {
                    Button {
                        refreshHR()
                    } label: {
                        Label("Refresh heart rate from Health", systemImage: "arrow.clockwise.heart")
                    }
                    .disabled(busy != nil)
                    info("Heart-rate readings", "\(sum.hrSamples)")
                    if let gap = sum.hrMedianGap { info("Typical gap", String(format: "%.1f s", gap)) }
                    info("GPS fixes", "\(sum.gpsPoints)")
                    if let acc = sum.gpsMedianAccuracy { info("GPS accuracy (median)", String(format: "±%.0f m", acc)) }
                    info("Wrist motion", motionText(s.header.motion))
                    info("Compass", compassText(s))
                    if let d = s.header.device { info("Recorded on", d) }
                    if let a = s.header.app { info("App", a) }
                    if s.badLines > 0 { info("Damaged lines skipped", "\(s.badLines)") }
                }
            } else if let loadError {
                Text(loadError).foregroundStyle(.red)
            } else {
                HStack { Spacer(); ProgressView("Reading session…"); Spacer() }
            }
        }
        .navigationTitle(store.item(item.id)?.name ?? item.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    newName = store.item(item.id)?.name ?? item.name
                    renaming = true
                } label: {
                    Image(systemName: "pencil")
                }
            }
        }
        .alert("Rename session", isPresented: $renaming) {
            TextField("Name", text: $newName)
            Button("Save") {
                store.rename(item, to: newName)
                Task { await load() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .overlay {
            if let busy {
                VStack(spacing: 10) {
                    ProgressView()
                    Text(busy).font(.footnote)
                }
                .padding(20)
                .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 16))
            }
        }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
        .sheet(item: $shareFile) { file in
            ShareSheet(items: [file.url])
        }
        .task { await load() }
    }

    // MARK: Actions

    private func load() async {
        let current = store.item(item.id) ?? item
        let st = store
        do {
            let result = try await Task.detached(priority: .userInitiated) { () -> (Session, [LocSample], SessionSummary, HeadingReport?, [ActionMoment], [IndoorPoint]) in
                let s = try st.loadSession(current)
                let track = s.smoothedTrack()
                let heading: HeadingReport? = s.phoneMotion.isEmpty ? nil : s.headingReport(hz: 1)
                let path = (s.isIndoor || track.count < 30) ? s.indoorPath() : []
                return (s, track, s.summary(distanceTrack: track), heading, s.actionMoments(), path)
            }.value
            session = result.0
            track = result.1
            summary = result.2
            heading = result.3
            actions = result.4
            indoorPath = result.5
        } catch {
            loadError = error.localizedDescription
        }
    }

    private func shareWithTeam() {
        busy = "Packing the game for the team…"
        let current = store.item(item.id) ?? item
        let st = store
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try st.export(.package, item: current)
                }.value
                busy = nil
                guard let s = session else { return }
                TeamGames.shared.share(zip: url, session: s) { err in
                    message = err ?? "Shared with team \(TeamGames.shared.code)."
                }
            } catch {
                busy = nil
                message = "Packing failed: \(error.localizedDescription)"
            }
        }
    }

    /// (1.33.0) The game card: made here (it needs the map and the main thread), then the share sheet.
    private func makeCard() {
        guard let s = session, let sum = summary else { return }
        busy = String(localized: "Making the card…")
        let name = store.item(item.id)?.name ?? sum.name
        Task {
            do {
                let url = try await GameCardMaker.make(session: s, summary: sum, track: track, name: name)
                busy = nil
                shareFile = ShareFile(url: url)
            } catch {
                busy = nil
                message = error.localizedDescription
            }
        }
    }

    private func export(_ kind: ExportKind) {
        busy = "Building \(kind.title)…"
        let current = store.item(item.id) ?? item
        let st = store
        Task {
            do {
                let url = try await Task.detached(priority: .userInitiated) {
                    try st.export(kind, item: current)
                }.value
                busy = nil
                shareFile = ShareFile(url: url)
            } catch {
                busy = nil
                message = "Export failed: \(error.localizedDescription)"
            }
        }
    }

    private func findGame() {
        busy = "Looking on kuulaportti.fi…"
        let current = store.item(item.id) ?? item
        let st = store
        Task {
            let r = await KuulaportiService.shared.nameSession(at: current.url, force: true)
            busy = nil
            switch r {
            case .game(let n): message = "Found: \(n)"
            case .place(let n): message = "No game listed for that time and place. Named “\(n)”."
            case .nothing: message = "No kuulaportti game or field near this session's GPS route."
            case .offline: message = "kuulaportti.fi isn't reachable right now. It will be tried again when the app opens."
            }
            st.reload()
            await load()
        }
    }

    private func refreshHR() {
        busy = "Reading heart rate from Health…"
        let current = store.item(item.id) ?? item
        Task {
            do {
                try await HealthImporter.shared.authorize()
                let n = try await HealthImporter.shared.refreshHeartRate(for: current)
                busy = nil
                message = n > 0 ? "Read \(n) heart-rate values from Health." : "Health has no heart-rate values for this time."
                store.reload()
                await load()
            } catch {
                busy = nil
                message = "Health: \(error.localizedDescription)"
            }
        }
    }

    // MARK: Helpers

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(tr(title))
            Spacer()
            Text(tr(value)).foregroundStyle(.secondary).multilineTextAlignment(.trailing)
        }
        .font(.subheadline)
    }

    private func compassText(_ s: Session) -> String {
        if s.phoneMotion.isEmpty { return s.headings.isEmpty ? "GPS course only" : "Watch" }
        guard let r = heading else { return "iPhone" }
        let pct = Int(((r.shares["phone"] ?? 0) * 100).rounded())
        if r.phoneCalibrated { return "iPhone \(pct) % of the time" }
        return "iPhone (not enough walking to set its direction)"
    }

    private func motionText(_ mode: String?) -> String {
        switch mode {
        case "batched800": return "800 Hz"
        case "motion100": return "100 Hz"
        default: return "Off"
        }
    }
}

// MARK: - Stats

struct StatsGrid: View {
    let summary: SessionSummary

    var body: some View {
        let cols = [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)]
        LazyVGrid(columns: cols, alignment: .leading, spacing: 8) {
            StatTile(icon: "flag.checkered", title: "In game", value: Fmt.duration(summary.inGameSeconds), color: .green)
            StatTile(icon: "repeat", title: "Rounds", value: "\(summary.rounds)", color: .green)
            StatTile(icon: "star.fill", title: "Markers", value: "\(summary.markers.values.reduce(0, +))", color: .yellow)
            StatTile(icon: "heart.fill", title: "Max HR", value: Fmt.bpm(summary.hrMax), color: .red)
            StatTile(icon: "heart", title: "Min HR", value: Fmt.bpm(summary.hrMin), color: .pink)
            StatTile(icon: "flame.fill", title: "Active", value: summary.kcal.map { "\(Int($0)) kcal" } ?? "–", color: .orange)
            StatTile(icon: "speedometer", title: "Top speed", value: summary.maxSpeed.map { String(format: "%.1f km/h", $0 * 3.6) } ?? "–", color: .cyan)
            StatTile(icon: "figure.run", title: "Sprints", value: "\(summary.sprints)", color: .cyan)
            StatTile(icon: "mountain.2.fill", title: "Climb", value: summary.climb.map { String(format: "%.0f m", $0) } ?? "–", color: .teal)
            StatTile(icon: "shoeprints.fill", title: "Steps", value: summary.steps.map { "\(Int($0))" } ?? "–", color: .teal)
            StatTile(icon: "scope", title: "Wrist shots", value: "\(summary.wristShotsInGame)", color: .red)
            StatTile(icon: "clock.fill", title: "Time", value: Fmt.duration(summary.duration), color: .gray)
        }
    }
}

struct ZoneBars: View {
    let summary: SessionSummary

    var body: some View {
        let total = max(1, summary.zoneSeconds.reduce(0, +))
        VStack(alignment: .leading, spacing: 4) {
            ForEach((0..<summary.zoneSeconds.count).reversed(), id: \.self) { z in
                let secs = summary.zoneSeconds[z]
                HStack(spacing: 8) {
                    Text(HRZones.name(z)).font(.caption).frame(width: 52, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(PhoneColors.zone(z).opacity(0.15))
                            Capsule().fill(PhoneColors.zone(z).gradient)
                                .frame(width: max(4, geo.size.width * secs / total))
                        }
                    }
                    .frame(height: 10)
                    Text(Fmt.duration(secs)).font(.caption).monospacedDigit().frame(width: 56, alignment: .trailing)
                }
            }
            Text("Zones from max HR \(Int(summary.maxHR))")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
    }
}

struct RoundRow: View {
    let session: Session
    let round: RoundInterval

    var body: some View {
        let hr = session.heartRate.filter { $0.t >= round.start && $0.t <= round.end }.map(\.bpm)
        let shots = session.recoils.filter { $0.t >= round.start && $0.t <= round.end }.count
        let marks = session.markers.filter { $0.t >= round.start && $0.t <= round.end }.count
        HStack {
            Circle().fill(PhoneColors.team(round.team ?? session.team(at: round.start))).frame(width: 10, height: 10)
            Text("Round \(round.n)").font(.subheadline.bold())
            if let r = round.result, !r.isEmpty {
                Text(r == "won" ? "W" : r == "lost" ? "L" : "=")
                    .font(.caption2.weight(.heavy))
                    .foregroundStyle(.black)
                    .frame(width: 20, height: 20)
                    .background { Circle().fill(r == "won" ? Color.green : r == "lost" ? Color.red : Color.gray) }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text("\(Fmt.duration(round.duration)) · from \(Date(timeIntervalSince1970: round.start).formatted(date: .omitted, time: .shortened))")
                Text("HR \(Fmt.bpm(hr.isEmpty ? nil : hr.reduce(0, +) / Double(hr.count)))/\(Fmt.bpm(hr.max())) · \(marks) markers · \(shots) shots")
                    .foregroundStyle(.secondary)
            }
            .font(.caption)
            .monospacedDigit()
        }
    }
}

// MARK: - Map

struct RouteMapView: View {
    let session: Session
    let track: [LocSample]

    struct Segment: Identifiable {
        let id: Int
        let coords: [CLLocationCoordinate2D]
        let color: Color
    }

    struct Pin: Identifiable {
        let id: Int
        let title: String
        let symbol: String
        let color: Color
        let coord: CLLocationCoordinate2D
    }

    var body: some View {
        Map(initialPosition: .automatic) {
            // (1.27.1) a dark edge under the line, and white for the resting zone: grey on the satellite map could not be seen
            ForEach(segments) { seg in
                MapPolyline(coordinates: seg.coords)
                    .stroke(.black.opacity(0.75), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))
            }
            ForEach(segments) { seg in
                MapPolyline(coordinates: seg.coords)
                    .stroke(seg.color == .gray ? .white : seg.color, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            }
            ForEach(pins) { pin in
                Marker(pin.title, systemImage: pin.symbol, coordinate: pin.coord)
                    .tint(pin.color)
            }
        }
        .mapStyle(.hybrid(pointsOfInterest: .excludingAll))
    }

    /// Route split where the heart-rate zone changes.
    private var segments: [Segment] {
        let step = max(1, track.count / 3000)
        var result: [Segment] = []
        var coords: [CLLocationCoordinate2D] = []
        var zone = -1
        var lastT: Double?
        for i in stride(from: 0, to: track.count, by: step) {
            let p = track[i]
            let c = CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)
            let z = session.heartRate(at: p.t).map { HRZones.zone(bpm: $0, maxHR: session.maxHR) } ?? 0
            let gap = lastT.map { p.t - $0 > 60 } ?? false
            lastT = p.t
            if gap {
                if coords.count > 1 { result.append(Segment(id: result.count, coords: coords, color: PhoneColors.zone(zone))) }
                coords = [c]
                zone = z
                continue
            }
            if z != zone && !coords.isEmpty {
                coords.append(c)
                if coords.count > 1 { result.append(Segment(id: result.count, coords: coords, color: PhoneColors.zone(zone))) }
                coords = [c]
            } else {
                coords.append(c)
            }
            zone = z
        }
        if coords.count > 1 { result.append(Segment(id: result.count, coords: coords, color: PhoneColors.zone(zone))) }
        return result
    }

    private var pins: [Pin] {
        var out: [Pin] = []
        for m in session.markers {
            guard let l = session.location(at: m.t, in: track, maxGap: 30) else { continue }
            out.append(Pin(id: out.count, title: m.title, symbol: PhoneColors.markerSymbol(m.type),
                           color: PhoneColors.marker(m.type), coord: CLLocationCoordinate2D(latitude: l.lat, longitude: l.lon)))
        }
        for r in session.roundIntervals {
            if let l = session.location(at: r.start, in: track, maxGap: 30) {
                out.append(Pin(id: out.count, title: "R\(r.n) start", symbol: "play.fill", color: .green,
                               coord: CLLocationCoordinate2D(latitude: l.lat, longitude: l.lon)))
            }
        }
        return out
    }
}

// MARK: - Heart-rate chart

struct HRChartView: View {
    let session: Session

    struct Point: Identifiable {
        let id: Int
        let date: Date
        let bpm: Double
    }

    var body: some View {
        let pts = points
        let lo = max(40, (pts.map(\.bpm).min() ?? 60) - 10)
        let hi = (pts.map(\.bpm).max() ?? 180) + 10
        Chart {
            ForEach(session.roundIntervals) { r in
                RectangleMark(xStart: .value("Start", Date(timeIntervalSince1970: r.start)),
                              xEnd: .value("End", Date(timeIntervalSince1970: r.end)),
                              yStart: .value("Low", lo),
                              yEnd: .value("High", hi))
                    .foregroundStyle(.green.opacity(0.13))
            }
            ForEach(pts) { p in
                LineMark(x: .value("Time", p.date), y: .value("BPM", p.bpm))
                    .foregroundStyle(.red)
                    .interpolationMethod(.monotone)
            }
            ForEach(session.markers) { m in
                RuleMark(x: .value("Marker", Date(timeIntervalSince1970: m.t)))
                    .foregroundStyle(PhoneColors.marker(m.type).opacity(0.8))
                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [3, 2]))
            }
        }
        .chartYScale(domain: lo...hi)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisGridLine()
                AxisValueLabel(format: .dateTime.hour().minute())
            }
        }
    }

    /// Averaged into at most ~1500 points so long game days draw fast.
    private var points: [Point] {
        let hr = session.heartRate
        guard hr.count > 1500 else {
            return hr.enumerated().map { Point(id: $0.offset, date: Date(timeIntervalSince1970: $0.element.t), bpm: $0.element.bpm) }
        }
        let bucket = Int(ceil(Double(hr.count) / 1500))
        var out: [Point] = []
        var i = 0
        while i < hr.count {
            let slice = hr[i..<min(hr.count, i + bucket)]
            let t = slice.map(\.t).reduce(0, +) / Double(slice.count)
            let b = slice.map(\.bpm).reduce(0, +) / Double(slice.count)
            out.append(Point(id: out.count, date: Date(timeIntervalSince1970: t), bpm: b))
            i += bucket
        }
        return out
    }
}

// MARK: - Share sheet

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }

    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

extension Color {
    /// "#337ab7" → Color
    init?(hex: String?) {
        guard var h = hex?.trimmingCharacters(in: .whitespaces) else { return nil }
        if h.hasPrefix("#") { h.removeFirst() }
        guard h.count == 6, let v = UInt32(h, radix: 16) else { return nil }
        self.init(red: Double((v >> 16) & 0xff) / 255, green: Double((v >> 8) & 0xff) / 255, blue: Double(v & 0xff) / 255)
    }
}
