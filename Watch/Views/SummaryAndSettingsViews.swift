import SwiftUI

struct SummaryView: View {
    @EnvironmentObject private var manager: WorkoutManager
    @EnvironmentObject private var link: PhoneLink
    @State private var details = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                // (1.33.0) the new look: the game's numbers big, like the iPhone's game card
                VStack(alignment: .leading, spacing: 1) {
                    Text(manager.sessionName).font(.system(size: 17, weight: .heavy, design: .rounded)).lineLimit(2)
                    if let s = manager.summary {
                        Text(Date(timeIntervalSince1970: s.start).formatted(date: .abbreviated, time: .shortened))
                            .font(.system(size: 11, weight: .medium)).foregroundStyle(.secondary)
                    }
                }

                if let s = manager.summary {
                    heroRow(s)
                    factGrid(s)
                    if let c = manager.summaryChart, c.hr.count > 1 {
                        SummaryHRChart(chart: c).frame(height: 62)
                    }
                    WatchZoneStrip(zoneSeconds: s.zoneSeconds)

                    sendStatus.font(.footnote)

                    if let e = manager.errorMessage {
                        Text(e).font(.caption2).foregroundStyle(.orange)
                    }

                    // (1.18.2) full width and centred, with an icon
                    Button { manager.dismissSummary() } label: {
                        Label("Done", systemImage: "checkmark")
                            .font(.system(size: 17, weight: .semibold, design: .rounded))
                            .frame(maxWidth: .infinity)
                    }
                    .buttonBorderShape(.capsule)
                    .primaryGlassButton(.yellow)
                    .frame(maxWidth: .infinity, alignment: .center)

                    // the rest, folded away
                    Button { withAnimation { details.toggle() } } label: {
                        HStack {
                            Text("Details").font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Image(systemName: details ? "chevron.up" : "chevron.down").font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 4)
                    if details { detailRows(s) }
                } else {
                    ProgressView().frame(maxWidth: .infinity)
                    sendStatus.font(.footnote)
                    Button { manager.dismissSummary() } label: {
                        Label("Done", systemImage: "checkmark").frame(maxWidth: .infinity)
                    }
                    .buttonBorderShape(.capsule)
                    .primaryGlassButton(.yellow)
                }
            }
        }
        .background { WatchLook.backdrop(heroColor).opacity(0.7) }
    }

    private var heroColor: Color {
        let t = manager.team
        return t == .none ? .yellow : t.color
    }

    private struct Hero { let icon: String; let value: String; let label: String; let color: Color }

    private func heroes(_ s: SessionSummary) -> [Hero] {
        let m = s.markers
        if manager.activity.isAirsoft {
            return [Hero(icon: MarkerType.kill.symbol, value: "\(m["kill"] ?? 0)", label: "kills", color: .orange),
                    Hero(icon: MarkerType.hit.symbol, value: "\(m["hit"] ?? 0)", label: "hits", color: .red),
                    Hero(icon: "burst.fill", value: "\(s.wristShots)", label: "shots", color: .yellow)]
        }
        if manager.activity == .fishing {
            return [Hero(icon: "fish.fill", value: "\(m["fish"] ?? 0)", label: "fish", color: .green),
                    Hero(icon: "water.waves", value: "\(m["bite"] ?? 0)", label: "bites", color: .cyan),
                    Hero(icon: "arrow.up.forward", value: "\(manager.casts)", label: "casts", color: .orange)]
        }
        return [Hero(icon: "flame.fill", value: s.kcal.map { "\(Int($0))" } ?? "–", label: "kcal", color: .orange),
                Hero(icon: "figure.run", value: "\(s.sprints)", label: "sprints", color: .green),
                Hero(icon: "flag.fill", value: "\(s.rounds)", label: "rounds", color: .yellow)]
    }

    private func heroRow(_ s: SessionSummary) -> some View {
        HStack(spacing: 0) {
            ForEach(Array(heroes(s).enumerated()), id: \.offset) { i, h in
                if i > 0 { Rectangle().fill(.white.opacity(0.15)).frame(width: 1, height: 38) }
                VStack(spacing: 0) {
                    Image(systemName: h.icon).font(.system(size: 13, weight: .bold)).foregroundStyle(h.color)
                    Text(h.value).font(Tech.mono(26, .heavy)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.5)
                        .padding(.horizontal, 3)
                    Text(tr(h.label)).font(.system(size: 9, weight: .bold)).textCase(.uppercase)
                        .foregroundStyle(h.color.opacity(0.9))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 6)
        .background { TechPlate(cut: 9) }
    }

    private func factGrid(_ s: SessionSummary) -> some View {
        Grid(horizontalSpacing: 6, verticalSpacing: 4) {
            GridRow {
                fact("clock.fill", Fmt.duration(s.duration), .yellow)
                fact("point.topleft.down.to.point.bottomright.curvepath", Fmt.km(s.distanceHealth ?? s.distanceGPS), .cyan)
            }
            GridRow {
                fact("heart.fill", Fmt.bpm(s.hrAvg), ZoneColor.color(bpm: s.hrAvg ?? 0, maxHR: manager.maxHR), suffix: "avg")
                fact("bolt.heart.fill", Fmt.bpm(s.hrMax), .red, suffix: "max")
            }
        }
    }

    private func fact(_ icon: String, _ value: String, _ color: Color, suffix: String? = nil) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
            Text(tr(value)).font(.system(size: 15, weight: .bold, design: .rounded)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.6)
            if let suffix { Text(tr(suffix)).font(.system(size: 9, weight: .semibold)).foregroundStyle(.secondary) }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func detailRows(_ s: SessionSummary) -> some View {
        VStack(spacing: 3) {
            row("HR readings", "\(s.hrSamples)")
            if let kcal = s.kcal { row("Active", "\(Int(kcal)) kcal") }
            row("Rounds", "\(s.rounds)")
            row("Markers", "\(s.markers.values.reduce(0, +))")
            if s.wristShots > 0 { row("Wrist shots", "\(s.wristShotsInGame) in game") }
            if let a = manager.batteryStart, let b = manager.batteryNow {
                let used = max(0, a - b) * 100
                let hours = s.duration / 3600
                row("Battery used", String(format: "%.0f %%", used) + (hours > 0.25 && used >= 1 ? String(format: " · %.0f %%/h", used / hours) : ""))
            }
            if manager.activity == .fishing {
                row("Reeling", Fmt.duration(manager.reelSeconds))
            }
        }
        .padding(8)
        .background { TechPlate(cut: 8) }
    }

    @ViewBuilder private var sendStatus: some View {
        if let id = manager.sessionID {
            let sent = link.isSent(id)
            HStack(spacing: 6) {
                if sent {
                    Image(systemName: "checkmark.circle.fill")
                } else {
                    ProgressView().controlSize(.mini).tint(.orange)
                }
                Text(sent ? "On iPhone" : "Sending to iPhone…")
            }
            .font(.system(size: 13, weight: .semibold))
            .foregroundStyle(sent ? Color.green : Color.orange)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background { Capsule().fill((sent ? Color.green : Color.orange).opacity(0.15)) }
            .frame(maxWidth: .infinity, alignment: .center)
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(tr(title)).foregroundStyle(.secondary)
            Spacer()
            Text(tr(value)).monospacedDigit()
        }
        .font(.footnote)
    }
}

/// (1.15.3) A number on one line with small − / + buttons (the system stepper took most of the screen).
struct CompactStepper: View {
    let title: String
    let icon: String
    let color: Color
    @Binding var value: Int
    let range: ClosedRange<Int>
    var suffix = ""

    var body: some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 13)).foregroundStyle(color).frame(width: 18)
            VStack(alignment: .leading, spacing: 0) {
                Text(tr(title)).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(1)
                Text("\(value)\(suffix)").font(.system(size: 17, weight: .semibold, design: .rounded)).monospacedDigit()
            }
            Spacer(minLength: 2)
            step("minus", -1)
            step("plus", 1)
        }
    }

    private func step(_ symbol: String, _ d: Int) -> some View {
        Button {
            value = min(range.upperBound, max(range.lowerBound, value + d))
        } label: {
            Image(systemName: symbol)
                .font(.system(size: 13, weight: .bold))
                .frame(width: 32, height: 30)
                .background { ChamferShape(cut: 4).fill(Color.white.opacity(0.14)) }
        }
        .buttonStyle(.plain)
    }
}

struct WatchSettingsView: View {
    @AppStorage(WatchSettings.Keys.team) private var team = Team.none.rawValue
    @AppStorage(WatchSettings.Keys.maxHR) private var maxHR = 190
    @AppStorage(WatchSettings.Keys.gpsMode) private var gpsMode = "best"
    @AppStorage(WatchSettings.Keys.wristShots) private var wristShots = true
    @AppStorage(WatchSettings.Keys.shotSensitivity) private var sensitivity = 1
    @AppStorage(WatchSettings.Keys.doubleTap) private var quick = MarkerType.highlight.rawValue
    @AppStorage(WatchSettings.Keys.phoneCompass) private var phoneCompass = true
    @AppStorage(WatchSettings.Keys.rodHand) private var rodHand = "right"
    @AppStorage(WatchSettings.Keys.twoHandCast) private var twoHandCast = true
    @AppStorage(WatchSettings.Keys.castLevel) private var castLevel = 3
    @AppStorage(WatchSettings.Keys.batterySaver) private var batterySaver = false
    @AppStorage(WatchSettings.Keys.screenDoubleTap) private var screenDoubleTap = true
    @AppStorage(WatchSettings.Keys.screenDoubleTapAction) private var screenTapAction = WatchSettings.screenDoubleTapAction
    @AppStorage(WatchSettings.Keys.liveHeartbeat) private var liveHeartbeat = true
    @AppStorage(WatchSettings.Keys.liveFeed) private var liveFeed = true
    @AppStorage(WatchSettings.Keys.fastMotion) private var fastMotion = true
    @AppStorage(WatchSettings.Keys.roundMinutes) private var roundMinutes = 0
    @AppStorage(WatchSettings.Keys.cameraHighlight) private var cameraHighlight = true
    @AppStorage(WatchSettings.Keys.startCountdown) private var startCountdown = true
    @AppStorage(WatchTheme.key) private var theme = WatchTheme.fallback.rawValue

    var body: some View {
        List {
          Section {
            Picker(selection: $team) {
                ForEach(Team.allCases) { t in Text(tr(t.title)).tag(t.rawValue) }
            } label: {
                Label { Text("Team") } icon: { Image(systemName: "flag.fill").foregroundStyle((Team(rawValue: team) ?? Team.none).color) }
            }
            .techRow((Team(rawValue: team) ?? Team.none).color)

            // (1.20.0) the look of the first game page – also from the iPhone
            Picker(selection: $theme) {
                ForEach(WatchTheme.allCases) { t in Text(tr(t.title)).tag(t.rawValue) }
            } label: {
                Label { Text("Theme") } icon: { Image(systemName: (WatchTheme(rawValue: theme) ?? .fallback).icon).foregroundStyle(.purple) }
            }
            .onChange(of: theme) { _, t in PhoneLink.shared.sendTheme(t) }
            .techRow(.purple)

            CompactStepper(title: "Max HR", icon: "heart.fill", color: .red, value: $maxHR, range: 140...220)
                .techRow(.red)
          } header: { TechHeader("Unit") }

          Section {

            Picker(selection: $gpsMode) {
                Text("Every second").tag("best")
                Text("Battery saver").tag("saver")
            } label: {
                Label { Text("GPS") } icon: { Image(systemName: "location.fill").foregroundStyle(.green) }
            }
            .techRow(.green)

            Toggle(isOn: $phoneCompass) {
                Label { Text("iPhone compass") } icon: { Image(systemName: "location.north.line.fill").foregroundStyle(.blue) }
            }
            .techRow(.blue)

            Toggle(isOn: $wristShots) {
                Label { Text("Wrist shots") } icon: { Image(systemName: "burst.fill").foregroundStyle(.orange) }
            }
            .techRow(.orange)

            if wristShots {
                Picker(selection: $sensitivity) {
                    Text("Low").tag(0)
                    Text("Normal").tag(1)
                    Text("High").tag(2)
                } label: {
                    Label { Text("Shot sens.") } icon: { Image(systemName: "dial.medium.fill").foregroundStyle(.orange) }
                }
                .techRow(.orange)
            }

          } header: { TechHeader("Sensors") }

            GunSettingsSection()            // (1.19.0) hear shots with the microphone, learned guns

          Section {
            // (1.19.0) every GAME ON starts a timer of this length
            Picker(selection: $roundMinutes) {
                Text("Off").tag(0)
                ForEach([10, 15, 20, 25, 30, 40, 45, 60, 90], id: \.self) { m in Text("\(m) min").tag(m) }
            } label: {
                Label { Text("Round timer") } icon: { Image(systemName: "timer").foregroundStyle(.yellow) }
            }
            .techRow(.yellow)

            // (1.31.0) what a double tap on the screen does (was on/off for Highlight)
            Picker(selection: $screenTapAction) {
                Text("Off").tag("off")
                ForEach(MarkerType.list(for: .airsoft)) { t in Text(tr(t.title)).tag(t.rawValue) }
                Text("Big button").tag("big")
            } label: {
                Label { Text("Double-tap screen") } icon: { Image(systemName: "hand.tap.fill").foregroundStyle(.yellow) }
            }
            .onChange(of: screenTapAction) { _, a in screenDoubleTap = a != "off" }
            .techRow(.yellow)

            // (1.35.4) GAME ON counts 1 · 2 · 3 and shows ARM:ed before the round starts
            Toggle(isOn: $startCountdown) {
                Label { Text("Start countdown") } icon: { Image(systemName: "3.circle.fill").foregroundStyle(.yellow) }
            }
            .techRow(.yellow)

            // (1.19.0) Highlight on the watch = HiLight on the GoPro (through the iPhone)
            Toggle(isOn: $cameraHighlight) {
                Label { Text("Highlight → cameras") } icon: { Image(systemName: "camera.fill").foregroundStyle(.yellow) }
            }
            .techRow(.yellow)

            Picker(selection: $quick) {
                ForEach(MarkerType.list(for: .airsoft)) { t in Text(tr(t.title)).tag(t.rawValue) }
            } label: {
                Label { Text("Quick button") } icon: { Image(systemName: "star.fill").foregroundStyle(.yellow) }
            }
            .techRow(.yellow)
          } header: { TechHeader("Game") }

            // (1.17.0) what uses the battery
            Section {
                Toggle(isOn: $batterySaver) {
                    Label { Text("Battery saver") } icon: { Image(systemName: "battery.50percent").foregroundStyle(.yellow) }
                }
                .techRow(batterySaver ? Tech.orange : Tech.dim)
                if !batterySaver {
                    Toggle(isOn: $liveHeartbeat) {
                        Label { Text("Heartbeat line") } icon: { Image(systemName: "waveform.path.ecg").foregroundStyle(.red) }
                    }
                    .techRow(.red)
                    Toggle(isOn: $liveFeed) {
                        Label { Text("Live to iPhone") } icon: { Image(systemName: "iphone.radiowaves.left.and.right").foregroundStyle(.blue) }
                    }
                    .techRow(.blue)
                    Toggle(isOn: $fastMotion) {
                        Label { Text("Fast sensor") } icon: { Image(systemName: "bolt.fill").foregroundStyle(.orange) }
                    }
                    .techRow(.orange)
                }
                Text(batterySaver
                     ? "On: the heartbeat line stands still, live data goes to the iPhone only every 30 seconds, the wrist sensor reads 100 times a second instead of 800, and GPS saves battery. Heart rate, rounds, markers and the route are recorded as always."
                     : "Fast wrist sensor off: wrist shots are found less sharply (100 readings a second). GPS and the iPhone compass have their own switches above. The summary shows how much battery a recording used.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } header: {
                TechHeader("Power")
            }

            // (1.15.0) how you fish – (1.34.2) hidden along with the Fishing activity
            if ActivityKind.shown.contains(.fishing) { Section {
                Picker(selection: $rodHand) {
                    Text("Left").tag("left")
                    Text("Right").tag("right")
                } label: {
                    Label { Text("Rod hand") } icon: { Image(systemName: "figure.fishing").foregroundStyle(.teal) }
                }
                Toggle(isOn: $twoHandCast) {
                    Label { Text("Two-hand casts") } icon: { Image(systemName: "hands.clap.fill").foregroundStyle(.teal) }
                }
                CompactStepper(title: "Cast sens.", icon: "dial.medium.fill", color: .teal, value: $castLevel, range: 1...5, suffix: "/5")
                NavigationLink {
                    FishingTeachView()
                } label: {
                    Label { Text(WatchSettings.taught == nil ? "Teach my casts…" : "Taught ✓ – teach again…") } icon: { Image(systemName: "graduationcap.fill").foregroundStyle(.teal) }
                }
                Text("Watch on your \(WorkoutManager.wristName) wrist (from the watch's own settings) = your \(WorkoutManager.watchOnRodHand ? "rod hand" : "reel hand"). \(WorkoutManager.watchOnRodHand ? "Reeling is felt as a small shake through the rod, so its time is rougher." : "Reeling is measured directly.")")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            } header: {
                Text("Fishing")
            } }

            Section {
                Text("iPhone compass: keep the phone upright in a chest pouch; it records which way you face. Wrist shots work best with gas blowback guns (recoil). Settings apply from the next session.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text("\(AppInfo.name) \(AppInfo.versionWithBuild)")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Settings")
        .tint(Tech.orange)
        .dynamicTypeSize(...DynamicTypeSize.large)          // (1.17.1) the rows fit with large text sizes too
    }
}

struct WatchSessionsView: View {
    @EnvironmentObject private var link: PhoneLink
    @EnvironmentObject private var manager: WorkoutManager
    @State private var rows: [SessionFiles.Row] = []
    @State private var loaded = false

    var body: some View {
        let sending = link.sendingIDs()          // (1.18.5) once per redraw, not per row
        List {
            if !loaded {
                ProgressView()
            } else if rows.isEmpty {
                Text("No sessions on the watch.").foregroundStyle(.secondary)
            }
            ForEach(rows) { row in
                let id = row.id, url = row.url
                let info: (name: String, start: Date)? = row.name.map { ($0, row.start ?? Date()) }
                Button {
                    link.resend(url, id: id, name: info?.name ?? "Session")
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: link.isSent(id) ? "checkmark.circle.fill" : "iphone.and.arrow.forward")
                            .font(.system(size: 18))
                            .foregroundStyle(link.isSent(id) ? Color.green : Color.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(info?.name ?? id.prefix(8).description).font(.system(.footnote, design: .rounded).bold())
                            if let d = info?.start {
                                Text(d, style: .date).font(.caption2).foregroundStyle(.secondary)
                            }
                            Text(tr(status(id, sending)))           // (1.32.0) translated (was always English)
                                .font(.caption2)
                                .foregroundStyle(link.isSent(id) ? Color.green : Color.orange)
                        }
                    }
                }
                .disabled(id == manager.sessionID && manager.phase != .idle && manager.phase != .summary)
            }
            .onDelete { offsets in
                let targets = offsets.map { rows[$0].url }
                for url in targets {
                    let id = SessionFiles.id(of: url)
                    if id == manager.sessionID && manager.phase != .idle && manager.phase != .summary { continue }
                    try? FileManager.default.removeItem(at: url)
                    link.forget(id)
                }
                reload()
            }

            Section {
                Text("Tap a session to send it to the iPhone again. Swipe left to delete it from the watch (keep it until the iPhone has it). Games the iPhone has are removed from the watch by themselves after 14 days.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .navigationTitle("Sessions")
        .dynamicTypeSize(...DynamicTypeSize.large)          // (1.17.1) readable with large text sizes too
        .onAppear(perform: reload)
    }

    private func status(_ id: String, _ sending: Set<String>) -> String {
        if link.isSent(id) { return "On iPhone" }
        if sending.contains(id) { return "Sending…" }
        if link.hasFailed(id) { return "Not sent – tap to retry" }
        return "Not sent – tap to send"
    }

    private func reload() {
        SessionFiles.io.async {
            let r = SessionFiles.rows()
            DispatchQueue.main.async { rows = r; loaded = true }
        }
    }
}

/// (1.33.0) The game's heart rate on the summary: zone-coloured line, rounds shaded, kills and hits as dots.
struct SummaryHRChart: View {
    let chart: WorkoutManager.SummaryChart

    var body: some View {
        Canvas { ctx, size in
            let hr = chart.hr
            guard let t0 = hr.first?.t, let t1 = hr.last?.t, t1 > t0 else { return }
            let h = size.height - 2
            let lo = max(40, (hr.map(\.bpm).min() ?? 60) - 6), hi = (hr.map(\.bpm).max() ?? 180) + 4
            func x(_ t: Double) -> CGFloat { CGFloat((t - t0) / (t1 - t0)) * size.width }
            func y(_ b: Double) -> CGFloat { 1 + h - CGFloat((b - lo) / max(1, hi - lo)) * h }
            for r in chart.rounds {
                let a = x(max(t0, r.start)), b = x(min(t1, r.end))
                guard b > a else { continue }
                ctx.fill(Path(roundedRect: CGRect(x: a, y: 0, width: b - a, height: size.height), cornerRadius: 4),
                         with: .color(.white.opacity(0.08)))
            }
            var area = Path()
            area.move(to: CGPoint(x: 0, y: size.height))
            for p in hr { area.addLine(to: CGPoint(x: x(p.t), y: y(p.bpm))) }
            area.addLine(to: CGPoint(x: size.width, y: size.height))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [Color.red.opacity(0.35), .clear]),
                                                 startPoint: .zero, endPoint: CGPoint(x: 0, y: size.height)))
            for i in 1..<hr.count {
                var seg = Path()
                seg.move(to: CGPoint(x: x(hr[i - 1].t), y: y(hr[i - 1].bpm)))
                seg.addLine(to: CGPoint(x: x(hr[i].t), y: y(hr[i].bpm)))
                ctx.stroke(seg, with: .color(WatchLook.zoneColor(hr[i].zone)), style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
            }
            for m in chart.marks where m.t >= t0 && m.t <= t1 {
                let b = hr.min(by: { abs($0.t - m.t) < abs($1.t - m.t) })?.bpm ?? lo
                let pt = CGPoint(x: x(m.t), y: y(b))
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 4.5, y: pt.y - 4.5, width: 9, height: 9)), with: .color(.black))
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 3.5, y: pt.y - 3.5, width: 7, height: 7)),
                         with: .color(m.type == "kill" ? .orange : .red))
            }
        }
    }
}
