import SwiftUI
import MapKit
import CoreLocation
import WatchKit

/// Swipe up/down (or turn the crown) between pages while recording.
struct SessionPagerView: View {
    @EnvironmentObject private var manager: WorkoutManager
    @State private var page = 0

    var body: some View {
        TabView(selection: $page) {
            // (1.14.0) fishing has its own pages: casts and reeling, fish and bites
            // (1.19.1) every page knows whether it is on screen: hidden ones stop drawing, so swiping stays smooth
            if manager.activity == .fishing {
                FishingPage(isVisible: page == 0).tag(0)
                FishingMarkersPage().tag(1)
            } else {
                MetricsPage(isVisible: page == 0).tag(0)
                MarkersPage().tag(1)
            }
            MapPage().tag(2)
            if manager.activity != .fishing { TeamPage(isVisible: page == 5).tag(5) }   // (1.21.0) teammates
            SyncClockPage(isVisible: page == 3).tag(3)
            ControlsPage().tag(4)
        }
        .tabViewStyle(.verticalPage)
        .overlay(alignment: .bottom) {
            // (1.32.0) the log could not be written: say so now, not after the game
            if manager.logNotSaving {
                Label("Not saving – watch storage full?", systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12, weight: .semibold, design: .rounded))
                    .lineLimit(2)
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Capsule().fill(Color.red.opacity(0.9)))
                    .padding(.bottom, 2)
                    .allowsHitTesting(false)
                    .transition(.opacity)
            }
        }
        .overlay { PingAlertOverlay() }              // (1.33.0) a teammate's ping, on whatever page is showing
        .overlay { CameraAlertOverlay() }            // (1.33.0) a camera stopped, dropped out or runs low
        // (1.33.0) the cameras are checked all through the game (every 5 s with cameras, 20 s without), not only while
        // a page that shows them is on screen – so a camera that stops is noticed
        .onAppear {
            CameraRemote.shared.resetAlerts(); CameraRemote.shared.begin()
            #if DEBUG
            // for screenshots in the simulator (taps do not reach the game pages there):
            // `defaults write <bundle id> demoArmStep 2` freezes the start countdown at that step (4 = ARM:ed)
            let demo = UserDefaults.standard.integer(forKey: "demoArmStep")
            if demo > 0 { ArmCountdown.shared.step = demo }
            // `demoStop 3` shows the hold-to-end countdown at that number
            if UserDefaults.standard.integer(forKey: "demoRadar") > 0 { TeamRadar.shared.demo() }
        let stop = UserDefaults.standard.integer(forKey: "demoStop")
            if stop > 0 { StopCountdown.shared.title = "End & save"; StopCountdown.shared.cancellable = true; StopCountdown.shared.count = stop }
            // `demoAsk 1` shows the "End & save?" question of a hold (1.36.2), as a long press cannot be made in the simulator
            if UserDefaults.standard.integer(forKey: "demoAsk") > 0 { StopCountdown.shared.ask { manager.end(by: "hold") } }
            #endif
        }
        .onDisappear { CameraRemote.shared.end(); CameraRemote.shared.alert = nil }
        .overlay { StopCountdownOverlay() }          // (1.13.0) 5…0 big on the screen before stopping
        .overlay { ArmCountdownOverlay() }           // (1.35.4) GAME ON: 1 · 2 · 3 · ARM:ed
        .overlay {
            if manager.phase == .ending {
                ZStack {
                    Rectangle().fill(.ultraThinMaterial).ignoresSafeArea()
                    VStack(spacing: 8) {
                        ProgressView().tint(.yellow)
                        Text("Saving…").font(.system(.headline, design: .rounded))
                    }
                }
                .transition(.opacity)
            }
        }
    }
}

// MARK: - Metrics

struct MetricsPage: View {
    var isVisible = true
    @EnvironmentObject private var manager: WorkoutManager
    @Environment(\.isLuminanceReduced) private var dimmed
    @AppStorage(WatchSettings.Keys.team) private var team = Team.none.rawValue
    @AppStorage(WatchSettings.Keys.doubleTap) private var quickMarker = MarkerType.highlight.rawValue

    private var quick: MarkerType { MarkerType(rawValue: quickMarker) ?? .highlight }
    private var hasTeam: Bool { (Team(rawValue: team) ?? Team.none) != Team.none }
    private var teamColor: Color {
        let t = Team(rawValue: team) ?? Team.none
        return t == Team.none ? .white : t.color
    }

    @AppStorage(WatchTheme.key) private var themeRaw = WatchTheme.fallback.rawValue
    private var theme: WatchTheme { WatchTheme(rawValue: themeRaw) ?? .fallback }

    /// (1.20.0) Each theme has its own layout; Glass is the original.
    var body: some View {
        if theme == .glass {
            glassLayout
        } else {
            TimelineView(.periodic(from: .now, by: isVisible ? 1 : 30)) { ctx in
                switch theme {
                case .tech: techLayout(ctx.date)
                case .hud: hudLayout(ctx.date)
                case .stack: stackLayout(ctx.date)
                case .arm: armLayout(ctx.date)
                default: nightLayout(ctx.date)
                }
            }
            .doubleTapHighlight()
        }
    }

    private var glassLayout: some View {
        TimelineView(.periodic(from: .now, by: isVisible ? 1 : 30)) { ctx in
            ZStack {
                // (1.11.0) behind everything: the live heartbeat line, in the zone's colour
                if !dimmed {
                    WatchLook.backdrop(hrColor)
                    HeartbeatBackdrop(bpm: manager.heartRate, color: .red, trend: isVisible ? LiveFeed.shared.recentHR(300) : [], active: isVisible)
                        .ignoresSafeArea()
                }
                VStack(alignment: .leading, spacing: 4) {
                    // (1.20.1) the top bar: round, timer, kills/hits – and the cameras
                    topBar(ctx.date)
                    // in a round the round's own time is the big one; the game time sits beside it
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        if hasTeam { Circle().fill(teamColor).frame(width: 9, height: 9) }
                        Text(manager.inRound ? roundClock(ctx.date) : elapsedText(ctx.date))
                            .font(.system(size: 26, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(manager.phase == .paused ? Color.orange : (manager.inRound ? timerColor(ctx.date) : teamColor))
                        Spacer(minLength: 2)
                        VStack(alignment: .trailing, spacing: 1) {
                            cameraPill(ctx.date)          // (1.20.2) the cameras here, clear of the system clock
                            if manager.phase == .paused {
                                Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                            } else if manager.inRound {
                                Text(elapsedText(ctx.date))
                                    .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }

                    Spacer(minLength: 0)

                    // heart rate
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Image(systemName: "heart.fill")
                            .foregroundStyle(hrColor)
                            .font(.system(size: 18))
                            .symbolEffect(.pulse, isActive: !dimmed && manager.heartRate > 0)
                        Text(manager.heartRate > 0 ? Fmt.bpm(manager.heartRate) : "--")
                            .font(.system(size: 46, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                            .shadow(color: .black.opacity(0.6), radius: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("BPM").font(.system(size: 10, weight: .semibold)).foregroundStyle(.secondary)
                            Text(tr(zoneText)).font(.system(size: 11, weight: .heavy)).foregroundStyle(hrColor)
                        }
                        Spacer(minLength: 0)
                    }
                    ZoneBar(bpm: manager.heartRate, maxHR: manager.maxHR)

                    Spacer(minLength: 0)

                    GlassGroup(spacing: 2) {
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                GlassStat(icon: manager.activity.isIndoor ? "building.2.fill" : "figure.walk",
                                          value: Fmt.km(manager.healthDistance), color: .cyan)
                                if WatchSettings.wristShots {
                                    GlassStat(icon: "burst.fill", value: manager.inRound ? "\(manager.roundWristShots)/\(manager.wristShots)" : "\(manager.wristShots)", color: .red)
                                } else {
                                    GlassStat(icon: "flame.fill", value: "\(Int(manager.activeEnergy))", color: .orange)
                                }
                            }
                            if !dimmed {
                                MainActionButton(quick: quick, teamColor: hasTeam ? teamColor : nil)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .doubleTapHighlight()
        }
    }

    private var hrColor: Color { ZoneColor.color(bpm: manager.heartRate, maxHR: manager.maxHR) }

    private var zoneText: String {
        manager.heartRate > 0 ? "ZONE \(HRZones.zone(bpm: manager.heartRate, maxHR: manager.maxHR))" : ""
    }

    private func elapsedText(_ date: Date) -> String {
        let e = manager.elapsed(at: date)
        if dimmed {
            // always-on screen updates rarely: hide the seconds
            let m = Int(e) / 60
            return String(format: "%d:%02d", m / 60, m % 60)
        }
        return Fmt.duration(e)
    }

    private func roundText(_ date: Date) -> String {
        if manager.inRound {
            if manager.timerEnd != nil { return "● ROUND \(manager.roundNumber) · ⏱\(manager.timerMinutes)" }
            return "● ROUND \(manager.roundNumber)"
        }
        guard manager.roundNumber > 0 else { return "OFF GAME" }
        let won = manager.liveRounds.filter { $0.result == "won" }.count
        let lost = manager.liveRounds.filter { $0.result == "lost" }.count
        return won + lost > 0 ? "OFF GAME · \(won)–\(lost)" : "OFF GAME · \(manager.roundNumber) PLAYED"
    }

    /// (1.19.0) green while the round runs; with a round timer yellow under a minute, red when time is up.
    private func timerColor(_ date: Date) -> Color {
        guard let left = manager.timerLeft(at: date) else { return .green }
        return left <= 0 ? .red : (left <= 60 ? .yellow : .green)
    }

    private func roundClock(_ date: Date) -> String {
        // (1.19.0) with a round timer the big clock counts down (and on, as over-time, in red)
        if let left = manager.timerLeft(at: date) {
            let s = Int(left.rounded(.up))
            if dimmed { return s > 0 ? "\(s / 60 + (s % 60 > 0 ? 1 : 0)) min" : "TIME" }
            return s >= 0 ? Fmt.duration(Double(s)) : "+" + Fmt.duration(Double(-s))
        }
        guard let start = manager.roundStart else { return "0:00" }
        let d = max(0, date.timeIntervalSince(start))
        if dimmed { return "\(Int(d) / 60) min" }
        return Fmt.duration(d)
    }
}

/// (1.12.0) The big button of the recording page.
///  • Airsoft, no round going: GAME ON (was PELI KÄY; starts the round).  • In a round (and other activities): your quick marker.
///  • Held down: counts 5…0 and then ends the round (in a round) or ends and saves the recording (between rounds).
///    Letting go before 0 cancels.
struct MainActionButton: View {
    let quick: MarkerType
    let teamColor: Color?
    @EnvironmentObject private var manager: WorkoutManager
    @State private var pressBegan: Date?
    @State private var lastRelease: Date?
    @State private var pressing = false
    @State private var held = false
    @State private var count: Int?          // 5…1 while held

    private var startsRound: Bool { manager.activity.isAirsoft && !manager.inRound }
    @AppStorage(WatchTheme.key) private var themeRaw = WatchTheme.fallback.rawValue
    private var theme: WatchTheme { WatchTheme(rawValue: themeRaw) ?? .fallback }
    /// (1.35.2) every theme but Glass gets the hard, chamfered button
    private var techLook: Bool { theme != .glass }
    /// (1.35.4) Night ring keeps everything dim red – also GAME ON and the countdown – to save night vision
    private var buttonTint: Color? {
        if theme == .night {
            return count != nil ? Color(red: 0.78, green: 0.10, blue: 0.08) : Color(red: 0.55, green: 0.07, blue: 0.07)
        }
        if theme == .arm, count == nil, startsRound { return ArmLook.cyan }     // GAME ON in the shop's cyan
        return count != nil ? Color.red : (startsRound ? Color.green : teamColor)
    }

    var body: some View {
        Button {
            guard !heldLong() else { return }
            if startsRound { ArmCountdown.shared.run(ready: { manager.canToggleRound }) { manager.toggleRound() } } else { manager.mark(quick, by: "quick") }
        } label: {
            label
                .font(techLook ? Tech.mono(15, .heavy) : .system(size: 15, weight: .semibold, design: .rounded))
                .frame(maxWidth: .infinity)
        }
        // (1.28.3) no extra gesture on the button any more: the hold is read from the button's own pressed state,
        // which the system lets go of as soon as the finger starts a swipe – so the page always scrolls from here
        .buttonStyle(HoldReportingStyle(tint: buttonTint, pressed: $held,
                                        tech: techLook, accent: quick.color))
        .modifier(PrimaryActionShortcut())
        .onChange(of: held) { _, down in
            if down {
                pressing = true
                pressBegan = Date()
            } else {
                pressing = false
                lastRelease = Date()
                count = nil
                if !StopCountdown.shared.cancellable { StopCountdown.shared.count = nil }
            }
        }
        .task(id: pressing) {
            guard pressing else { return }
            // a short touch is a tap; the count starts after half a second of holding
            try? await Task.sleep(nanoseconds: 500_000_000)
            if Task.isCancelled { return }
            StopCountdown.shared.title = manager.inRound ? "Game over" : "End & save"
            StopCountdown.shared.cancellable = false
            for n in stride(from: 5, through: 1, by: -1) {
                count = n
                StopCountdown.shared.count = n
                WKInterfaceDevice.current().play(.click)
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { StopCountdown.shared.count = nil; return }
            }
            count = nil
            StopCountdown.shared.count = nil
            pressing = false
            lastRelease = Date()
            // (1.36.2) a hold alone never ends the whole game – a sleeve or a glove resting on the screen can hold too.
            // It asks, and only a separate tap on End & save ends it.
            if manager.inRound { manager.toggleRound() } else { StopCountdown.shared.ask { manager.end(by: "hold") } }
        }
        .accessibilityHint(manager.inRound ? "Hold five seconds to end the round" : "Hold five seconds, then confirm, to end and save")
    }

    @ViewBuilder private var label: some View {
        if let n = count {
            Label(manager.inRound ? "Game over in \(n)" : "End & save in \(n)", systemImage: "stop.fill")
                .monospacedDigit()
        } else if startsRound {
            Label("GAME ON", systemImage: "play.fill")
        } else {
            Label {
                Text(tr(quick.title))
            } icon: {
                // (1.35.4) on a coloured plate the icon takes the text's colour, so the two always match
                Image(systemName: quick.symbol)
                    .foregroundStyle(teamColor == nil ? AnyShapeStyle(quick.color) : (techLook ? AnyShapeStyle(.foreground) : AnyShapeStyle(Color.primary)))
            }
        }
    }

    /// The touch that is ending (or just ended) was a hold, not a tap.
    private func heldLong() -> Bool {
        guard let b = pressBegan else { return false }
        let now = Date()
        if let r = lastRelease, r >= b { return now.timeIntervalSince(r) < 0.5 && r.timeIntervalSince(b) > 0.7 }
        return now.timeIntervalSince(b) > 0.7
    }
}

// MARK: - Markers and rounds

/// GAME ON / GAME OVER (was PELI KÄY / PELI OHI): the page's primary action.
struct RoundToggleButton: View {
    @EnvironmentObject private var manager: WorkoutManager

    var body: some View {
        // (1.35.0) the technical look: a solid green (start) or red (end) plate with fine lines
        Button {
            // (1.35.4) starting counts 1 · 2 · 3 · ARM:ed first; ending is immediate
            if manager.inRound { manager.toggleRound() } else { ArmCountdown.shared.run(ready: { manager.canToggleRound }) { manager.toggleRound() } }
        } label: {
            label
                .padding(.vertical, 7)
                .padding(.horizontal, 10)
                .foregroundStyle(.black)
                .background { TechHero(color: manager.inRound ? Color.red : Color.green, cut: 10) }
        }
        .buttonStyle(.plain)
    }

    private var label: some View {
        HStack(spacing: 8) {
            Image(systemName: manager.inRound ? "stop.fill" : "play.fill")
                .font(.system(size: 18, weight: .bold))
            VStack(alignment: .leading, spacing: 0) {
                Text(manager.inRound ? "GAME OVER" : "GAME ON")
                    .font(.system(size: 17, weight: .heavy))
                Text(manager.inRound ? "End round \(manager.roundNumber)" : "Start round \(manager.roundNumber + 1)" + (manager.team == Team.none ? "" : " · \(manager.team.title)"))
                    .font(.caption2)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity)
    }
}

/// One marker button: interactive glass on watchOS 26 (the colour is in the icon), a tinted tile before.
struct MarkerTile: View {
    let type: MarkerType
    let count: Int
    let action: () -> Void
    @State private var flash = false            // (1.33.0) a short flash: it registered

    var body: some View {
        Button {
            action()
            withAnimation(.easeOut(duration: 0.08)) { flash = true }
            withAnimation(.easeOut(duration: 0.35).delay(0.12)) { flash = false }
        } label: {
            // (1.35.0) the technical look: a graphite plate with the marker's colour stripe and a digital count
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text(tr(type.title)).textCase(.uppercase)
                        .font(Tech.mono(10, .semibold)).foregroundStyle(Tech.dim)
                        .lineLimit(1).minimumScaleFactor(0.6)
                    Spacer(minLength: 2)
                    Image(systemName: type.symbol).font(.system(size: 13, weight: .bold)).foregroundStyle(type.color)
                }
                Text(String(format: "%02d", count))
                    .font(Tech.mono(28, .heavy))
                    .foregroundStyle(count > 0 ? type.color : Color.white.opacity(0.3))
                    .contentTransition(.numericText())
            }
            .padding(.leading, 11).padding(.trailing, 7).padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 62, alignment: .leading)
            .background { TechPlate(accent: type.color, flash: flash ? 0.45 : 0) }
            .scaleEffect(flash ? 0.93 : 1)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(tr(type.title)) \(count)")
    }
}

struct MarkersPage: View {
    @EnvironmentObject private var manager: WorkoutManager

    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                RoundToggleButton()
                RoundFollowUp()

                GlassGroup(spacing: 4) {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(MarkerType.list(for: manager.activity)) { type in
                            MarkerTile(type: type, count: manager.markerCounts[type.rawValue] ?? 0) { manager.mark(type) }
                        }
                    }
                }

                if let last = manager.lastMarkerText {
                    Text(tr(last)).font(.caption2).foregroundStyle(.secondary)
                }

                TeamSwitcher()
                RoundHistory()
            }
        }
    }
}

/// (1.10.0) Right after a round button press: Undo (15 s) – and after a round ended, how it went.
struct RoundFollowUp: View {
    @EnvironmentObject private var manager: WorkoutManager

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 5) {
                if let u = manager.roundUndo, ctx.date.timeIntervalSince(u.at) <= 15 {
                    Button {
                        manager.undoRound()
                    } label: {
                        Label(u.started ? "Undo start" : "Undo end – round goes on", systemImage: "arrow.uturn.backward")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryGlassButton()
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                }
                if !manager.inRound, let last = manager.liveRounds.last, last.end != nil {
                    HStack(spacing: 4) {
                        Text("R\(last.n)").font(.system(size: 12, weight: .heavy, design: .rounded)).foregroundStyle(.secondary)
                        resultButton(last, "won", "Won", .green)
                        resultButton(last, "lost", "Lost", .red)
                        resultButton(last, "draw", "Draw", .gray)
                    }
                }
            }
        }
    }

    private func resultButton(_ r: WorkoutManager.LiveRound, _ key: String, _ title: String, _ color: Color) -> some View {
        Button {
            manager.setRoundResult(r.n, key)
        } label: {
            Text(tr(title))
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(r.result == key ? Color.black : color)
                .frame(maxWidth: .infinity, minHeight: 28)
                .background { Capsule().fill(r.result == key ? color : color.opacity(0.2)) }
        }
        .buttonStyle(.plain)
    }
}

/// (1.10.0) Your team right now – tap to change, also in the middle of a recording (the next round is played for it).
struct TeamSwitcher: View {
    @EnvironmentObject private var manager: WorkoutManager

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("TEAM").font(Tech.mono(10, .heavy)).foregroundStyle(Tech.dim)
            HStack(spacing: 6) {
                ForEach(Team.allCases) { t in
                    Button {
                        manager.setTeam(t)
                    } label: {
                        ZStack {
                            Circle().fill(t == Team.none ? Color.gray.opacity(0.35) : t.color)
                            if t == Team.none { Image(systemName: "slash.circle").font(.system(size: 13)).foregroundStyle(.white) }
                            if manager.team == t {
                                Circle().strokeBorder(.white, lineWidth: 2.5)
                                if t != Team.none { Image(systemName: "checkmark").font(.system(size: 12, weight: .heavy)).foregroundStyle(.black) }
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 32)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(t.title)
                }
            }
        }
        .padding(8)
        .background { TechPlate(cut: 8) }
    }
}

/// (1.10.0) The rounds so far: time, team, kills / hits, result. Tap one to set how it went.
struct RoundHistory: View {
    @EnvironmentObject private var manager: WorkoutManager

    var body: some View {
        if !manager.liveRounds.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("ROUNDS").font(Tech.mono(10, .heavy)).foregroundStyle(Tech.dim)
                    Spacer()
                    Text(tr(score)).font(.system(size: 11, weight: .bold, design: .rounded)).monospacedDigit()
                }
                ForEach(manager.liveRounds.reversed()) { r in
                    Button {
                        guard r.end != nil else { return }
                        // tap goes round: won → lost → draw → nothing
                        let next = r.result == nil ? "won" : r.result == "won" ? "lost" : r.result == "lost" ? "draw" : "draw"
                        manager.setRoundResult(r.n, next)
                    } label: {
                        HStack(spacing: 6) {
                            Circle().fill(r.team == Team.none ? Color.gray : r.team.color).frame(width: 8, height: 8)
                            Text("R\(r.n)").font(.system(size: 13, weight: .heavy, design: .rounded))
                            Text(r.end.map { Fmt.duration($0.timeIntervalSince(r.start)) } ?? "now")
                                .font(.system(size: 12)).monospacedDigit()
                                .foregroundStyle(r.end == nil ? Color.green : Color.secondary)
                            Spacer(minLength: 0)
                            if r.kills + r.hits > 0 {
                                Text("\(r.kills)K \(r.hits)H").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(.orange)
                            }
                            Text(badge(r.result))
                                .font(.system(size: 11, weight: .heavy))
                                .foregroundStyle(.black)
                                .frame(width: 18, height: 18)
                                .background { Circle().fill(badgeColor(r.result)) }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
            .background { TechPlate(cut: 8) }
        }
    }

    private var score: String {
        let w = manager.liveRounds.filter { $0.result == "won" }.count
        let l = manager.liveRounds.filter { $0.result == "lost" }.count
        let d = manager.liveRounds.filter { $0.result == "draw" }.count
        return w + l + d == 0 ? "" : "W \(w) · L \(l)" + (d > 0 ? " · D \(d)" : "")
    }

    private func badge(_ r: String?) -> String {
        switch r { case "won": return "W"; case "lost": return "L"; case "draw": return "="; default: return "·" }
    }

    private func badgeColor(_ r: String?) -> Color {
        switch r { case "won": return .green; case "lost": return .red; case "draw": return .gray; default: return Color.white.opacity(0.25) }
    }
}

// MARK: - Fishing (1.14.0)

/// The recording page while fishing: casts, reeling, fish.
struct FishingPage: View {
    var isVisible = true
    @EnvironmentObject private var manager: WorkoutManager
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        TimelineView(.periodic(from: .now, by: isVisible ? 1 : 30)) { ctx in
            ZStack {
                if !dimmed {
                    WatchLook.backdrop(.teal)
                    HeartbeatBackdrop(bpm: manager.heartRate, color: .red, trend: isVisible ? LiveFeed.shared.recentHR(300) : [], active: isVisible)
                        .ignoresSafeArea()
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(dimmed ? shortTime(manager.elapsed(at: ctx.date)) : Fmt.duration(manager.elapsed(at: ctx.date)))
                            .font(.system(size: 22, weight: .semibold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(manager.phase == .paused ? Color.orange : Color.white)
                        Spacer(minLength: 2)
                        Label(manager.heartRate > 0 ? Fmt.bpm(manager.heartRate) : "--", systemImage: "heart.fill")
                            .font(.system(size: 14, weight: .semibold, design: .rounded)).monospacedDigit()
                            .foregroundStyle(ZoneColor.color(bpm: manager.heartRate, maxHR: manager.maxHR))
                    }

                    Spacer(minLength: 0)

                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(manager.casts)")
                            .font(.system(size: 52, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                            .shadow(color: .black.opacity(0.6), radius: 3)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("CASTS").font(.system(size: 11, weight: .heavy)).foregroundStyle(.secondary)
                            Text(statusText(ctx.date))
                                .font(.system(size: 12, weight: .bold)).monospacedDigit()
                                .foregroundStyle(manager.reelingSince != nil ? Color.green : Color.primary.opacity(0.8))
                        }
                        Spacer(minLength: 0)
                    }

                    Spacer(minLength: 0)

                    GlassGroup(spacing: 2) {
                        VStack(spacing: 4) {
                            HStack(spacing: 4) {
                                GlassStat(icon: "arrow.triangle.2.circlepath", value: Fmt.duration(reelTotal(ctx.date)), color: .green)
                                GlassStat(icon: "fish.fill", value: "\(manager.markerCounts[MarkerType.fish.rawValue] ?? 0)", color: .cyan)
                            }
                            if !dimmed {
                                MainActionButton(quick: .fish, teamColor: nil)
                                    .frame(maxWidth: .infinity, alignment: .center)
                            }
                        }
                    }
                }
                .padding(.horizontal, 6)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .doubleTapHighlight()
        }
    }

    private func shortTime(_ e: TimeInterval) -> String {
        let m = Int(e) / 60
        return String(format: "%d:%02d", m / 60, m % 60)
    }

    private func reelTotal(_ now: Date) -> Double {
        manager.reelSeconds + (manager.reelingSince.map { max(0, now.timeIntervalSince($0)) } ?? 0)
    }

    private func statusText(_ now: Date) -> String {
        if let r = manager.reelingSince { return "● REELING " + Fmt.duration(max(0, now.timeIntervalSince(r))) }
        if let c = manager.lastCast { return "last " + Fmt.duration(max(0, now.timeIntervalSince(c))) + " ago" }
        return "cast to start"
    }
}

/// How hard the wrist moved in the last second against the cast limit.
struct SwingMeter: View {
    let now: Double
    let best: Double
    let limit: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            GeometryReader { geo in
                let full = max(limit * 2, 0.6)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(now >= limit ? Color.green : Color.teal)
                        .frame(width: max(3, min(1, now / full) * geo.size.width))
                    Rectangle().fill(.white).frame(width: 2).offset(x: min(1, limit / full) * geo.size.width - 1)
                    Circle().fill(.orange).frame(width: 5, height: 5).offset(x: min(1, best / full) * geo.size.width - 2.5)
                }
            }
            .frame(height: 8)
            Text(String(format: "now %.2f g · best of 10 s %.2f · counts from %.2f", now, best, limit))
                .font(.system(size: 9)).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}

/// Fish, bites and fixing the cast count.
struct FishingMarkersPage: View {
    @EnvironmentObject private var manager: WorkoutManager
    @State private var showTeach = false
    private let columns = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                GlassGroup(spacing: 4) {
                    LazyVGrid(columns: columns, spacing: 6) {
                        ForEach(MarkerType.list(for: .fishing)) { type in
                            MarkerTile(type: type, count: manager.markerCounts[type.rawValue] ?? 0) { manager.mark(type) }
                        }
                    }
                }
                if let last = manager.lastMarkerText {
                    Text(tr(last)).font(.caption2).foregroundStyle(.secondary)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Text("CASTS").font(.system(size: 10, weight: .heavy)).foregroundStyle(.secondary)
                    HStack(spacing: 6) {
                        Button { manager.adjustCasts(-1) } label: { Image(systemName: "minus").frame(maxWidth: .infinity) }
                            .secondaryGlassButton()
                        Text("\(manager.casts)").font(.system(size: 22, weight: .bold, design: .rounded)).monospacedDigit()
                            .frame(minWidth: 44)
                        Button { manager.adjustCasts(1) } label: { Image(systemName: "plus").frame(maxWidth: .infinity) }
                            .secondaryGlassButton()
                    }
                    // (1.15.1) see what the watch feels: swing your arm and watch the bar pass the line
                    SwingMeter(now: manager.swing, best: manager.swingBest, limit: manager.castLimit)
                    Button {
                        showTeach = true
                    } label: {
                        Label(WatchSettings.taught == nil ? "Teach my casts…" : "Taught ✓ – teach again…", systemImage: "graduationcap.fill")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                    }
                    .secondaryGlassButton()
                    .sheet(isPresented: $showTeach) {
                        NavigationStack { FishingTeachView() }.environmentObject(manager)
                    }
                    Text("Watch on your \(WorkoutManager.wristName) wrist = \(WorkoutManager.watchOnRodHand ? "rod" : "reel") hand, \(WatchSettings.twoHandCast ? "two-hand" : "one-hand") casts (Settings › Fishing). Fix the count here if it missed one or counted a wave.")
                        .font(.system(size: 10)).foregroundStyle(.secondary)
                }
                .padding(8)
                .background { TechPlate(cut: 8) }

                VStack(spacing: 3) {
                    row("Reeling", Fmt.duration(manager.reelSeconds))
                    row("Reel turns (about)", "\(Int(manager.reelTurns.rounded()))")
                    let fish = manager.markerCounts[MarkerType.fish.rawValue] ?? 0
                    row("Casts per fish", fish > 0 ? String(format: "%.0f", Double(manager.casts) / Double(fish)) : "–")
                }
                .padding(8)
                .background { TechPlate(cut: 8) }
            }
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

// MARK: - Map

struct MapPage: View {
    @EnvironmentObject private var manager: WorkoutManager
    @ObservedObject private var radar = TeamRadar.shared          // (1.21.1) teammates on the map
    @State private var position: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)
    /// (1.35.6) zoom with the + and − buttons: how high the camera is, in metres. The last step shows the whole route.
    @AppStorage("mapZoomStep") private var zoomStep = MapPage.defaultStep
    static let heights: [Double] = [120, 250, 500, 1000, 2000, 4000, 8000]
    static let defaultStep = 2
    private var step: Int { min(max(zoomStep, 0), Self.heights.count) }
    private var showsAll: Bool { step == Self.heights.count }
    /// before the first GPS fix: where the map itself put you
    @State private var seenCenter: CLLocationCoordinate2D?
    @State private var systemFollow = true
    private func aim(_ here: CLLocationCoordinate2D? = nil, animated: Bool = true) {
        let p: MapCameraPosition
        if showsAll {
            p = .automatic; systemFollow = false
        } else if let c = here ?? manager.mapCenter ?? manager.mapTrack.last ?? seenCenter {
            p = .camera(MapCamera(centerCoordinate: c, distance: Self.heights[step])); systemFollow = false
        } else {
            p = .userLocation(followsHeading: false, fallback: .automatic); systemFollow = true
        }
        if animated { withAnimation(.easeInOut(duration: 0.3)) { position = p } } else { position = p }
    }

    var body: some View {
        // not draggable, so swiping still moves between pages
        Map(position: $position, interactionModes: []) {
            // (1.33.0) the route: a dark edge, then each stretch in the heart-rate zone you were in there
            if manager.mapTrack.count > 1 {
                MapPolyline(coordinates: manager.mapTrack)
                    .stroke(.black.opacity(0.7), style: StrokeStyle(lineWidth: 7, lineCap: .round, lineJoin: .round))
            }
            ForEach(manager.mapRuns) { run in
                MapPolyline(coordinates: run.coords)
                    .stroke(run.zone == 0 ? Color.white.opacity(0.85) : WatchLook.zoneColor(run.zone),
                            style: StrokeStyle(lineWidth: 4, lineCap: .round, lineJoin: .round))
            }
            if let first = manager.mapTrack.first {
                Annotation("", coordinate: first, anchor: .center) {
                    Circle().fill(.green).overlay(Circle().stroke(.black, lineWidth: 2)).frame(width: 11, height: 11)
                }
            }
            // kills and hits where they happened
            ForEach(manager.mapMarks) { m in
                Annotation("", coordinate: m.coord, anchor: .center) {
                    ZStack {
                        Circle().fill(m.type.color)
                        Circle().stroke(.white, lineWidth: 1.5)
                        Image(systemName: m.type.symbol).font(.system(size: 6, weight: .heavy)).foregroundStyle(.black)
                    }
                    .frame(width: 12, height: 12)
                }
            }
            // (1.21.1) teammates from Team map: dot in their team colour with their initial
            ForEach(radar.mates.filter { $0.lat != nil && $0.lon != nil }) { m in
                Annotation("", coordinate: CLLocationCoordinate2D(latitude: m.lat!, longitude: m.lon!), anchor: .center) {
                    ZStack {
                        Circle().fill((Team(rawValue: m.side) ?? .none).mateColor)
                        Circle().stroke(.black.opacity(0.6), lineWidth: 1)
                        Text(String(m.name.prefix(1)).uppercased())
                            .font(.system(size: 9, weight: .bold)).foregroundStyle(.white)
                    }
                    .frame(width: 16, height: 16)
                    .opacity(m.age > 30 ? 0.45 : 1)
                }
            }
            // (1.34.0) team calls where they were marked (enemy, go here…)
            ForEach(radar.pings.filter { $0.lat != nil && $0.lon != nil }) { p in
                if let k = PingKind(rawValue: p.kind) {
                    Annotation("", coordinate: CLLocationCoordinate2D(latitude: p.lat!, longitude: p.lon!), anchor: .center) {
                        ZStack {
                            Circle().fill(k.color)
                            Circle().stroke(.white, lineWidth: 1.5)
                            Image(systemName: k.symbol).font(.system(size: 9, weight: .heavy)).foregroundStyle(.white)
                        }
                        .frame(width: 20, height: 20)
                    }
                }
            }
            UserAnnotation()
        }
        .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
        .overlay(alignment: .topLeading) {
            // kills and hits so far (left, clear of the system clock)
            let k = manager.markerCounts[MarkerType.kill.rawValue] ?? 0, h = manager.markerCounts[MarkerType.hit.rawValue] ?? 0
            if manager.activity.isAirsoft && k + h > 0 {
                HStack(spacing: 8) {
                    Label("\(k)", systemImage: MarkerType.kill.symbol).foregroundStyle(MarkerType.kill.color)
                    Label("\(h)", systemImage: MarkerType.hit.symbol).foregroundStyle(MarkerType.hit.color)
                }
                .font(.system(size: 12, weight: .heavy, design: .rounded)).monospacedDigit()
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background { Capsule().fill(.black.opacity(0.6)) }
                .padding(.top, 2).padding(.leading, 6)
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // (1.35.6) zoom: + closer, − further; the furthest step fits the whole route
            VStack(spacing: 6) {
                zoomButton("plus", "Zoom in", enabled: step > 0) { zoomStep = step - 1 }
                zoomButton("minus", "Zoom out", enabled: !showsAll) { zoomStep = step + 1 }
            }
            .padding(.trailing, 5).padding(.bottom, 30)
        }
        .onAppear { aim(animated: false) }
        .onChange(of: zoomStep) { _, _ in aim() }
        .onReceive(manager.$mapCenter) { c in if !showsAll, let c { aim(c) } }      // follow you at the chosen height
        .onChange(of: manager.mapTrack.count) { _, _ in if !showsAll, manager.mapCenter == nil { aim() } }   // indoor: the path from steps
        .onMapCameraChange(frequency: .onEnd) { ctx in if systemFollow { seenCenter = ctx.camera.centerCoordinate } }
        .overlay(alignment: .bottom) {
            Label(tr(showsAll ? "Whole route" : gpsText), systemImage: showsAll ? "arrow.up.left.and.arrow.down.right" : (manager.activity.isIndoor ? "building.2.fill" : "location.fill"))
                .font(.caption2.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background { Capsule().fill(.ultraThinMaterial) }
        }
    }

    private func zoomButton(_ symbol: String, _ label: LocalizedStringKey, enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button {
            action()
            WKInterfaceDevice.current().play(.click)
        } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .heavy))
                .foregroundStyle(enabled ? Tech.orange : Color.white.opacity(0.3))
                .frame(width: 38, height: 34)
                .background { ChamferShape(cut: 7).fill(.black.opacity(0.72)) }
                .overlay { ChamferShape(cut: 7).stroke(enabled ? Tech.orange.opacity(0.8) : Color.white.opacity(0.2), lineWidth: 1.2) }
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
    }

    private var gpsText: String {
        if manager.activity.isIndoor { return "Indoor: path from steps" }
        guard let acc = manager.gpsAccuracy else { return "GPS: searching" }
        return String(format: "GPS ±%.0f m", acc)
    }
}

// MARK: - Sync clock

/// Point the camera at this page for a second. The screen flashes white exactly
/// at every full second of the watch clock, and shows that second, so the
/// editor can line the video up with the data to within one frame.
struct SyncClockPage: View {
    let isVisible: Bool
    @EnvironmentObject private var manager: WorkoutManager
    @Environment(\.isLuminanceReduced) private var dimmed

    private static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 60.0, paused: !isVisible || dimmed)) { ctx in
            let t = ctx.date.timeIntervalSince1970
            let flash = !dimmed && (t - t.rounded(.down)) < 0.12
            ZStack {
                (flash ? Color.white : Color.black).ignoresSafeArea()
                VStack(spacing: 4) {
                    Text(Self.clock.string(from: ctx.date))
                        .font(.system(size: 40, weight: .heavy, design: .monospaced))
                        .minimumScaleFactor(0.5)
                        .foregroundStyle(flash ? Color.black : Color.white)
                    Label("SYNC · flash = new second", systemImage: "camera.viewfinder")
                        .font(.system(size: 10, weight: .semibold, design: .rounded))
                        .foregroundStyle(.gray)
                }
            }
        }
        .onChange(of: isVisible) { _, visible in
            manager.logSync(open: visible)
        }
    }
}

// MARK: - Controls

struct ControlsPage: View {
    @EnvironmentObject private var manager: WorkoutManager
    @State private var confirmEnd = false
    @State private var showTimer = false

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                GlassGroup(spacing: 4) {
                HStack(spacing: 6) {
                    RoundControl(title: manager.phase == .paused ? "Resume" : "Pause",
                                 icon: manager.phase == .paused ? "play.fill" : "pause.fill", color: .yellow) {
                        if manager.phase == .paused { manager.resume() } else { manager.pause() }
                    }
                    RoundControl(title: "End", icon: "xmark", color: .red) {
                        StopCountdown.shared.run(title: "End & save") { manager.end(by: "end-button") }
                    }
                    RoundControl(title: "Lock", icon: "drop.fill", color: .cyan) {
                        WKInterfaceDevice.current().enableWaterLock()
                    }
                }
                }

                // (1.19.0) round timer – also "Hey Siri, round timer 40 minutes in AVM Tracker"
                if manager.activity.isAirsoft {
                    Button { showTimer = true } label: {
                        HStack {
                            Image(systemName: "timer").foregroundStyle(.yellow)
                            Text(manager.timerEnd == nil ? "Round timer" : "Timer \(manager.timerMinutes) min")
                            Spacer()
                            if manager.timerEnd != nil { Image(systemName: "checkmark.circle.fill").foregroundStyle(.green) }
                        }
                        .font(.system(size: 15, weight: .semibold))
                        .padding(.horizontal, 12).padding(.vertical, 10)
                        .background { TechPlate(accent: .yellow, cut: 8) }
                    }
                    .buttonStyle(.plain)
                    CameraRow()
                }

                VStack(alignment: .leading, spacing: 4) {
                    Text(manager.sessionName).font(.caption.bold()).lineLimit(2)
                    HStack(spacing: 4) {
                        StatChip(icon: "location.fill", value: gpsShort, color: .green)
                        StatChip(icon: "flame.fill", value: "\(Int(manager.activeEnergy)) kcal", color: .orange)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background { TechPlate(cut: 8) }
            }
        }
        .sheet(isPresented: $showTimer) { RoundTimerSheet() }
        .confirmationDialog("End and save this session?", isPresented: $confirmEnd, titleVisibility: .visible) {
            Button("End & save", role: .destructive) { manager.end(by: "dialog") }
            Button("Keep recording", role: .cancel) {}
        }
    }

    private var gpsShort: String {
        if manager.activity.isIndoor { return "Indoor" }
        guard let acc = manager.gpsAccuracy else { return "No fix" }
        return String(format: "±%.0f m", acc)
    }
}


/// (1.19.0) Set the round timer: turn the Digital Crown, then Start. Starting it also starts a round if none is going.
struct RoundTimerSheet: View {
    @EnvironmentObject private var manager: WorkoutManager
    @Environment(\.dismiss) private var dismiss
    @State private var minutes = Double(max(5, WatchSettings.roundMinutes > 0 ? WatchSettings.roundMinutes : 30))

    var body: some View {
        VStack(spacing: 6) {
            Text("\(Int(minutes))")
                .font(.system(size: 48, weight: .heavy, design: .rounded)).monospacedDigit()
                .focusable()
                .digitalCrownRotation($minutes, from: 1, through: 180, by: 1, sensitivity: .medium, isContinuous: false, isHapticFeedbackEnabled: true)
            Text("minutes").font(.footnote).foregroundStyle(.secondary)
            Button {
                let m = Int(minutes)
                if manager.inRound { manager.setRoundTimer(minutes: m) } else { ArmCountdown.shared.run(ready: { manager.canToggleRound }) { manager.setRoundTimer(minutes: m) } }
                dismiss()
            } label: { Label(manager.inRound ? "Start timer" : "GAME ON + timer", systemImage: "timer").frame(maxWidth: .infinity) }
                .buttonBorderShape(.capsule)
                .primaryGlassButton(.green)
            if manager.timerEnd != nil {
                Button { manager.stopRoundTimer(); dismiss() } label: { Text("Stop timer").frame(maxWidth: .infinity) }
                    .buttonBorderShape(.capsule)
                    .secondaryGlassButton()
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}


/// (1.19.0) The action cameras, through the iPhone (its Action cameras screen connects them).
final class CameraRemote: ObservableObject {
    /// (1.19.4) one for the whole app: the first page and the Controls page show the same cameras
    static let shared = CameraRemote()

    @Published var ready = 0
    @Published var known = 0
    @Published var recording = false
    @Published var names: [String] = []
    @Published var reachable = true
    @Published var busy = false
    @Published var battery = -1          // (1.19.3) lowest battery of the cameras, %
    @Published var left = -1             // shortest video time left, s
    @Published var hot = false
    @Published var recordingSince: Date?  // (1.19.4) from the camera's own record time, counted on between asks
    private var timer: Timer?
    private var users = 0

    /// (1.33.0) Something went wrong with a camera during the game: shown big, with a buzz, once.
    struct Alert: Identifiable, Equatable {
        let id = UUID()
        let title: String
        let detail: String
        let symbol: String
        let urgent: Bool          // stopped / lost (red, strong buzz) – or running low (orange)
    }
    @Published var alert: Alert?
    /// The last answer that came back, to compare the next one with.
    private var lastGood: (ready: Int, recording: Bool, names: [String])?
    private var pendingCheck = false              // a drop seen once: asked again before telling
    private var lastOwnCommand = Date.distantPast // Record/Stop pressed on the watch: not a surprise
    private var warnedBattery = false
    private var warnedCard = false
    private var warnedHot = false

    /// A page that shows the cameras came on screen (asks now, then every 5 s – every 20 s while none is connected).
    func begin() {
        users += 1
        refresh()
        schedule()
    }
    func end() {
        users = max(0, users - 1)
        if users == 0 { timer?.invalidate(); timer = nil }
    }
    private func schedule() {
        timer?.invalidate()
        guard users > 0 else { timer = nil; return }
        timer = Timer.scheduledTimer(withTimeInterval: ready > 0 ? 5 : 20, repeats: false) { [weak self] _ in
            self?.refresh()
            self?.schedule()
        }
    }

    func refresh() { send("status") }

    func send(_ action: String) {
        if action != "status" { busy = true }
        if action == "rec" || action == "stop" { lastOwnCommand = Date() }
        PhoneLink.shared.camera(action) { [weak self] r in
            guard let self else { return }
            self.busy = false
            guard let r else { self.reachable = false; return }
            self.reachable = true
            let before = self.lastGood
            self.ready = r["ready"] as? Int ?? 0
            self.known = r["known"] as? Int ?? 0
            self.recording = r["rec"] as? Bool ?? false
            self.names = r["names"] as? [String] ?? []
            self.battery = r["bat"] as? Int ?? -1
            self.left = r["left"] as? Int ?? -1
            self.hot = r["hot"] as? Bool ?? false
            if self.recording {
                if let sec = r["recSec"] as? Int, sec >= 0 {
                    let since = Date().addingTimeInterval(-Double(sec))
                    // keep the running clock steady: only move it when the camera's time differs by more than 2 s
                    if let old = self.recordingSince, abs(old.timeIntervalSince(since)) < 2 {} else { self.recordingSince = since }
                } else if self.recordingSince == nil {
                    self.recordingSince = Date()
                }
            } else {
                self.recordingSince = nil
            }
            if action == "rec" || action == "stop" { WKInterfaceDevice.current().play(.click) }
            self.check(before: before)
        }
    }

    // MARK: Alerts (1.33.0)

    /// Compares this answer with the last one: a camera that stopped recording or dropped out, or one running low.
    private func check(before: (ready: Int, recording: Bool, names: [String])?) {
        defer { if !pendingCheck { lastGood = (ready, recording, names) } }
        guard users > 0, let b = before else { return }
        let surprise = Date().timeIntervalSince(lastOwnCommand) > 8
        let stopped = b.recording && !recording && surprise
        let lost = ready < b.ready
        if stopped || lost {
            if !pendingCheck {
                // one odd answer can be a hiccup: ask again in 3 s and tell only if it is still so
                pendingCheck = true
                DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in self?.refresh() }
                return
            }
            pendingCheck = false
            let gone = b.names.filter { !names.contains($0) }
            let who = gone.isEmpty ? "" : gone.joined(separator: ", ")
            if lost {
                raise(Alert(title: ready == 0 ? String(localized: "Cameras lost") : String(localized: "Camera lost"),
                            detail: ready == 0 ? (who.isEmpty ? String(localized: "No camera answers") : who)
                                               : String(localized: "\(ready) of \(b.ready) still connected") + (who.isEmpty ? "" : " · \(who)"),
                            symbol: "video.slash.fill", urgent: true))
            } else {
                raise(Alert(title: String(localized: "Camera stopped recording"),
                            // the likely reason first, then what to do
                            detail: [[hot ? String(localized: "Too hot") : nil,
                                      battery >= 0 && battery < 10 ? String(localized: "Battery empty?") : nil,
                                      left >= 0 && left < 60 ? String(localized: "Card full?") : nil].compactMap { $0 }.joined(separator: " · "),
                                     String(localized: "Record again on the Pause / End page")]
                                .filter { !$0.isEmpty }.joined(separator: "\n"),
                            symbol: "stop.circle.fill", urgent: true))
            }
            return
        }
        pendingCheck = false
        guard ready > 0 else { return }
        // running low: once, and again only after it has recovered (a new battery, a new card)
        if battery >= 0 {
            if battery < 15 && !warnedBattery {
                warnedBattery = true
                raise(Alert(title: String(localized: "Camera battery low"), detail: "\(battery) %", symbol: "battery.25percent", urgent: false))
            } else if battery > 30 { warnedBattery = false }
        }
        if left >= 0 {
            if left < 600 && !warnedCard {
                warnedCard = true
                raise(Alert(title: String(localized: "Camera card almost full"),
                            detail: String(localized: "\(max(1, left / 60)) min left"), symbol: "sdcard.fill", urgent: false))
            } else if left > 1800 { warnedCard = false }
        }
        if hot && !warnedHot {
            warnedHot = true
            raise(Alert(title: String(localized: "Camera too hot"), detail: String(localized: "It may stop recording soon"),
                        symbol: "thermometer.high", urgent: false))
        } else if !hot { warnedHot = false }
    }

    private func raise(_ a: Alert) {
        alert = a
        let d = WKInterfaceDevice.current()
        if a.urgent {
            d.play(.failure)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { d.play(.failure) }    // twice: hard to miss
        } else {
            d.play(.notification)
        }
    }

    /// A new game: forget the last game's warnings.
    func resetAlerts() {
        alert = nil
        lastGood = nil
        pendingCheck = false
        warnedBattery = false; warnedCard = false; warnedHot = false
    }
}

/// (1.33.0) A camera problem, big on whatever page is showing, until tapped (urgent) or for 8 seconds (running low).
struct CameraAlertOverlay: View {
    @ObservedObject private var remote = CameraRemote.shared

    var body: some View {
        if let a = remote.alert {
            let color: Color = a.urgent ? .red : .orange
            VStack(spacing: 3) {
                Image(systemName: a.symbol).font(.system(size: 26, weight: .bold))
                Text(a.title).font(.system(size: 16, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
                if !a.detail.isEmpty {
                    Text(a.detail).font(.system(size: 12, weight: .semibold)).multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if a.urgent {
                    Text("Tap to close").font(.system(size: 10, weight: .medium)).opacity(0.75).padding(.top, 2)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 10)
            .frame(maxWidth: .infinity)
            .background(ChamferShape(cut: 12).fill(color.opacity(0.94)))
            .overlay(ChamferShape(cut: 12).stroke(.white.opacity(0.5), lineWidth: 1.5))
            .shadow(radius: 8)
            .padding(.horizontal, 6)
            .onTapGesture { withAnimation { remote.alert = nil } }
            .task(id: a.id) {
                guard !a.urgent else { return }
                try? await Task.sleep(nanoseconds: 8_000_000_000)
                if remote.alert?.id == a.id { withAnimation { remote.alert = nil } }
            }
            .transition(.scale.combined(with: .opacity))
        }
    }
}

/// (1.19.4) The cameras at the top of the first page: a pulsing red dot and the time while recording, and the battery.
struct CameraStatusPill: View {
    let date: Date
    var isVisible = true
    @ObservedObject private var remote = CameraRemote.shared
    @Environment(\.isLuminanceReduced) private var dimmed

    var body: some View {
        // (1.20.2) a zero-size anchor keeps onAppear firing while no camera is connected (an empty view never appears)
        ZStack {
            Color.clear.frame(width: 0, height: 0)
            if remote.ready > 0 {
                HStack(spacing: 4) {
                    if remote.recording {
                        Circle().fill(.red).frame(width: 7, height: 7)
                            .modifier(PulseIf(on: !dimmed && isVisible))
                        Text(tr(recText)).foregroundStyle(.red)
                    } else {
                        Image(systemName: "video.fill").foregroundStyle(.secondary)
                    }
                    if remote.battery >= 0 {
                        Text("\(remote.battery)%").foregroundStyle(remote.battery < 20 ? Color.orange : Color.secondary)
                    }
                    if remote.hot { Image(systemName: "thermometer.high").foregroundStyle(.red) }
                }
                .font(.system(size: 11, weight: .bold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .glassChip()
            }
        }
        .onAppear { CameraRemote.shared.begin() }
        .onDisappear { CameraRemote.shared.end() }
    }

    private var recText: String {
        guard let since = remote.recordingSince else { return "REC" }
        let s = max(0, Int(date.timeIntervalSince(since)))
        if dimmed { return "\(s / 60) min" }
        return s >= 3600 ? String(format: "%d:%02d:%02d", s / 3600, (s % 3600) / 60, s % 60) : String(format: "%d:%02d", s / 60, s % 60)
    }
}

/// A soft pulse (fades in and out once a second) while `on`.
struct PulseIf: ViewModifier {
    let on: Bool
    @State private var dim = false
    func body(content: Content) -> some View {
        content
            .opacity(on && dim ? 0.25 : 1)
            .animation(on ? .easeInOut(duration: 0.6).repeatForever(autoreverses: true) : .default, value: dim)
            .onAppear { dim = on }
            .onChange(of: on) { _, v in dim = v }
    }
}

struct CameraRow: View {
    @ObservedObject private var remote = CameraRemote.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "camera.fill").foregroundStyle(remote.recording ? .red : .yellow)
                Text(tr(title)).font(.system(size: 15, weight: .semibold)).lineLimit(1)
                Spacer(minLength: 0)
                if remote.recording { Circle().fill(.red).frame(width: 8, height: 8) }
            }
            if !remote.names.isEmpty {
                Text(remote.names.joined(separator: ", ")).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            // (1.19.3) battery and card time left
            if remote.ready > 0 && (remote.battery >= 0 || remote.left > 0) {
                HStack(spacing: 8) {
                    if remote.battery >= 0 {
                        Label("\(remote.battery)%", systemImage: "battery.50percent")
                            .foregroundStyle(remote.battery < 20 ? Color.orange : Color.secondary)
                    }
                    if remote.left > 0 {
                        Label(remote.left >= 3600 ? "\(remote.left / 3600)h\(String(format: "%02d", (remote.left % 3600) / 60))" : "\(remote.left / 60) min",
                              systemImage: "sdcard.fill")
                            .foregroundStyle(remote.left < 600 ? Color.orange : Color.secondary)
                    }
                    if remote.hot { Image(systemName: "thermometer.high").foregroundStyle(.red) }
                }
                .font(.caption2.weight(.semibold)).monospacedDigit()
            }
            if remote.ready > 0 {
                HStack(spacing: 6) {
                    Button { remote.send(remote.recording ? "stop" : "rec") } label: {
                        Label(remote.recording ? "Stop" : "Record", systemImage: remote.recording ? "stop.fill" : "record.circle")
                            .font(.system(size: 13, weight: .semibold)).frame(maxWidth: .infinity)
                    }
                    .buttonBorderShape(.capsule)
                    .primaryGlassButton(remote.recording ? .gray : .red)
                    Button { remote.send("hilight") } label: {
                        Image(systemName: "star.fill").font(.system(size: 13, weight: .semibold))
                    }
                    .buttonBorderShape(.capsule)
                    .secondaryGlassButton()
                    .frame(width: 48)
                }
                .disabled(remote.busy)
            } else {
                Text(remote.reachable ? "Connect them in the iPhone app › Action cameras." : "iPhone not reachable.")
                    .font(.caption2).foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background { TechPlate(cut: 8) }
        .onAppear { remote.begin() }
        .onDisappear { remote.end() }
    }

    private var title: String {
        if !remote.reachable { return "Cameras" }
        if remote.ready == 0 { return "No cameras" }
        return remote.recording ? "Recording · \(remote.ready)" : "\(remote.ready) camera\(remote.ready == 1 ? "" : "s") ready"
    }
}


// MARK: - (1.20.1) Theme layouts for the first page – modern, each its own layout

extension MetricsPage {
    private func bigClock(_ d: Date) -> String { manager.inRound ? roundClock(d) : elapsedText(d) }
    private var shotsText: String { manager.inRound ? "\(manager.roundWristShots)/\(manager.wristShots)" : "\(manager.wristShots)" }
    private var hrText: String { manager.heartRate > 0 ? Fmt.bpm(manager.heartRate) : "--" }
    private var hrFraction: Double { manager.maxHR > 0 ? min(1, max(0, manager.heartRate / Double(manager.maxHR))) : 0 }
    private var clockColor: (Date) -> Color { { manager.phase == .paused ? .orange : (manager.inRound ? timerColor($0) : (hasTeam ? teamColor : .white)) } }

    /// (1.20.1) The bar at the top of every theme: ▶ ROUND 3 · ⏱40 · 2K 1H on the left.
    /// (1.20.2) Only on the left: the watch's own clock (and the microphone dot) sit at the top right,
    /// so the cameras moved down into each layout.
    @ViewBuilder func topBar(_ date: Date, tint: Color = .green) -> some View {
        HStack(spacing: 4) {
            Text(roundText(date).replacingOccurrences(of: "● ", with: "▶ "))
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .foregroundStyle(manager.inRound ? tint : Color.secondary)
                .lineLimit(1).minimumScaleFactor(0.7)
            // (1.20.3) kills / hits are not shown here (they are on the Markers page)
            Spacer(minLength: 0)
        }
        .padding(.trailing, 44)          // keep clear of the system clock
    }

    @ViewBuilder func cameraPill(_ date: Date) -> some View {
        if isVisible { CameraStatusPill(date: date, isVisible: isVisible) }
    }

    /// (1.35.2) A chamfered tech plate with the tint as its edge stripe.
    private func card<C: View>(_ tint: Color, @ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(.leading, 10).padding(.trailing, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background { TechPlate(accent: tint, cut: 8) }
    }

    // TECH (1.35.4, the default): graphite and orange – clock, heart-rate zones and angled plates, like the menus
    @ViewBuilder func techLayout(_ date: Date) -> some View {
        let accent: Color = hasTeam ? teamColor : Tech.orange
        ZStack {
            LinearGradient(colors: [Color(red: 0.11, green: 0.12, blue: 0.14), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 4) {
                topBar(date, tint: accent)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(bigClock(date))
                        .font(Tech.mono(34, .heavy)).monospacedDigit()
                        .minimumScaleFactor(0.6).lineLimit(1)
                        .foregroundStyle(manager.phase == .paused ? Color.orange : (manager.inRound ? timerColor(date) : accent))
                        .contentTransition(.numericText())
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 1) {
                        cameraPill(date)
                        if manager.phase == .paused {
                            Image(systemName: "pause.circle.fill").foregroundStyle(.orange)
                        } else if manager.inRound {
                            Text("GAME \(elapsedText(date))").font(Tech.mono(9, .semibold)).foregroundStyle(Tech.dim)
                        }
                    }
                }
                ZoneBar(bpm: manager.heartRate, maxHR: manager.maxHR)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    card(hrColor == .gray ? accent : hrColor) {
                        VStack(alignment: .leading, spacing: -2) {
                            Label(zoneText.isEmpty ? "HR" : zoneText, systemImage: "heart.fill")
                                .font(Tech.mono(9, .bold)).foregroundStyle(hrColor == .gray ? accent : hrColor)
                            Text(hrText).font(Tech.mono(24, .heavy)).monospacedDigit().contentTransition(.numericText())
                        }
                    }
                    card(.cyan) {
                        VStack(alignment: .leading, spacing: -2) {
                            Label(WatchSettings.wristShots ? shotsText : "km", systemImage: WatchSettings.wristShots ? "burst.fill" : "figure.walk")
                                .font(Tech.mono(9, .bold)).foregroundStyle(.cyan)
                            Text(Fmt.km(manager.healthDistance)).font(Tech.mono(17, .heavy)).monospacedDigit()
                                .minimumScaleFactor(0.7).lineLimit(1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if !dimmed {
                    MainActionButton(quick: quick, teamColor: hasTeam ? teamColor : nil)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    // MATRIARKKA ARM (1.35.4): black and the shop's cyan, the ARM logo beside the clock, cards in the logo's bracket frame
    @ViewBuilder func armLayout(_ date: Date) -> some View {
        let cyan = ArmLook.cyan
        ZStack {
            Color.black.ignoresSafeArea()
            RadialGradient(colors: [cyan.opacity(0.16), .clear], center: .init(x: 0.25, y: 0.3), startRadius: 2, endRadius: 130)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 4) {
                topBar(date, tint: cyan)
                HStack(alignment: .center, spacing: 4) {
                    VStack(alignment: .leading, spacing: -2) {
                        Text(bigClock(date))
                            .font(Tech.mono(34, .heavy)).monospacedDigit()
                            .minimumScaleFactor(0.6).lineLimit(1)
                            .foregroundStyle(manager.phase == .paused ? Color.orange : (manager.inRound && timerColor(date) != .green ? timerColor(date) : cyan))
                            .shadow(color: cyan.opacity(0.45), radius: 6)
                            .contentTransition(.numericText())
                        if manager.inRound {
                            Text("GAME \(elapsedText(date))").font(Tech.mono(9, .semibold)).foregroundStyle(cyan.opacity(0.65))
                        }
                    }
                    Spacer(minLength: 2)
                    VStack(alignment: .trailing, spacing: 3) {
                        Image("ARMLogo").resizable().scaledToFit().frame(width: 46).accessibilityLabel("ARM")
                        cameraPill(date)
                    }
                }
                ZoneBar(bpm: manager.heartRate, maxHR: manager.maxHR)
                Spacer(minLength: 0)
                HStack(spacing: 6) {
                    armCard {
                        VStack(alignment: .leading, spacing: -2) {
                            Label(zoneText.isEmpty ? "HR" : zoneText, systemImage: "heart.fill")
                                .font(Tech.mono(9, .bold)).foregroundStyle(hrColor == .gray ? cyan : hrColor)
                            Text(hrText).font(Tech.mono(24, .heavy)).monospacedDigit().contentTransition(.numericText())
                        }
                    }
                    armCard {
                        VStack(alignment: .leading, spacing: -2) {
                            Label(WatchSettings.wristShots ? shotsText : "km", systemImage: WatchSettings.wristShots ? "burst.fill" : "figure.walk")
                                .font(Tech.mono(9, .bold)).foregroundStyle(cyan)
                            Text(Fmt.km(manager.healthDistance)).font(Tech.mono(17, .heavy)).monospacedDigit()
                                .minimumScaleFactor(0.7).lineLimit(1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if !dimmed {
                    MainActionButton(quick: quick, teamColor: hasTeam ? teamColor : nil)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    private func armCard<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        c()
            .padding(.horizontal, 8).padding(.vertical, 5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .background { ArmFrame().stroke(ArmLook.cyan, style: StrokeStyle(lineWidth: 1.6, lineCap: .square)).background(Color.white.opacity(0.05)) }
    }

    // TACTICAL: green-tinted, the round clock big in a soft glow, heart rate and distance on cards underneath
    @ViewBuilder func hudLayout(_ date: Date) -> some View {
        let g = Color(red: 0.42, green: 0.95, blue: 0.45)
        ZStack {
            LinearGradient(colors: [Color(red: 0.03, green: 0.16, blue: 0.06), .black], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
            RadialGradient(colors: [g.opacity(0.22), .clear], center: .init(x: 0.5, y: 0.38), startRadius: 2, endRadius: 110)
                .ignoresSafeArea()
            VStack(spacing: 4) {
                topBar(date, tint: g)
                Spacer(minLength: 0)
                Text(bigClock(date))
                    .font(Tech.mono(40, .heavy)).monospacedDigit()
                    .minimumScaleFactor(0.6).lineLimit(1)
                    .foregroundStyle(manager.inRound && timerColor(date) != .green ? timerColor(date) : g)
                    .shadow(color: g.opacity(0.5), radius: 8)
                    .contentTransition(.numericText())
                Text(manager.inRound ? "GAME \(elapsedText(date))" : "GAME TIME")
                    .font(Tech.mono(10, .semibold)).foregroundStyle(g.opacity(0.7))
                cameraPill(date)
                Spacer(minLength: 0)
                HStack(spacing: 5) {
                    card(hrColor == .gray ? g : hrColor) {
                        VStack(alignment: .leading, spacing: -2) {
                            Label(zoneText.isEmpty ? "HR" : zoneText, systemImage: "heart.fill")
                                .font(Tech.mono(9, .bold)).foregroundStyle(hrColor == .gray ? g : hrColor)
                            Text(hrText).font(Tech.mono(24, .heavy)).monospacedDigit()
                        }
                    }
                    card(g) {
                        VStack(alignment: .leading, spacing: -2) {
                            Label(WatchSettings.wristShots ? shotsText : "km", systemImage: WatchSettings.wristShots ? "burst.fill" : "figure.walk")
                                .font(Tech.mono(9, .bold)).foregroundStyle(g)
                            Text(Fmt.km(manager.healthDistance)).font(Tech.mono(17, .heavy)).monospacedDigit()
                                .minimumScaleFactor(0.7).lineLimit(1)
                        }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                if !dimmed {
                    MainActionButton(quick: quick, teamColor: hasTeam ? teamColor : nil)
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 6)
        }
    }

    // TILES: four big tiles in a grid – time, heart rate, distance, shots. Nothing moves: lightest on the battery.
    @ViewBuilder func stackLayout(_ date: Date) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 4) {
                topBar(date)
            }
            HStack { cameraPill(date); Spacer(minLength: 0) }
            Grid(horizontalSpacing: 5, verticalSpacing: 5) {
                GridRow {
                    tile(icon: manager.inRound ? "timer" : "clock.fill", label: manager.inRound ? "ROUND" : "GAME",
                         value: bigClock(date), color: clockColor(date))
                    tile(icon: "heart.fill", label: zoneText.isEmpty ? "BPM" : zoneText, value: hrText, color: hrColor == .gray ? .red : hrColor)
                }
                GridRow {
                    tile(icon: manager.activity.isIndoor ? "building.2.fill" : "figure.walk", label: "KM",
                         value: Fmt.km(manager.healthDistance).replacingOccurrences(of: " km", with: ""), color: .cyan)
                    if WatchSettings.wristShots {
                        tile(icon: "burst.fill", label: "SHOTS", value: shotsText, color: .orange)
                    } else {
                        tile(icon: "flame.fill", label: "KCAL", value: "\(Int(manager.activeEnergy))", color: .orange)
                    }
                }
            }
            if !dimmed {
                MainActionButton(quick: quick, teamColor: hasTeam ? teamColor : nil)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.black.ignoresSafeArea())
    }

    private func tile(icon: String, label: String, value: String, color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 3) {
                Image(systemName: icon)
                Text(tr(label)).lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(Tech.mono(9, .heavy)).foregroundStyle(color)
            Spacer(minLength: 0)
            Text(tr(value))
                .font(Tech.mono(24, .heavy)).monospacedDigit()
                .lineLimit(1).minimumScaleFactor(0.5)
                .contentTransition(.numericText())
        }
        .padding(7).padding(.leading, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background { TechPlate(accent: color, cut: 9) }
    }

    // NIGHT RING: a thick gradient ring that fills up to your max heart rate, dim and red for night games
    @ViewBuilder func nightLayout(_ date: Date) -> some View {
        let red = Color(red: 1.0, green: 0.23, blue: 0.19)
        ZStack {
            RadialGradient(colors: [Color(red: 0.22, green: 0.02, blue: 0.03), .black], center: .center, startRadius: 5, endRadius: 140)
                .ignoresSafeArea()
            VStack(spacing: 3) {
                topBar(date, tint: red)
                ZStack {
                    Circle().stroke(red.opacity(0.16), lineWidth: 11)
                    Circle().trim(from: 0, to: max(0.01, hrFraction))
                        .stroke(AngularGradient(colors: [red.opacity(0.45), red, Color(red: 1, green: 0.5, blue: 0.35)],
                                                center: .center, startAngle: .degrees(0), endAngle: .degrees(360 * max(0.01, hrFraction))),
                                style: StrokeStyle(lineWidth: 11, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .shadow(color: red.opacity(0.6), radius: 5)
                        .animation(.easeInOut(duration: 0.6), value: hrFraction)
                    VStack(spacing: -3) {
                        Text(hrText).font(.system(size: 34, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                        Text(zoneText.isEmpty ? "BPM" : zoneText).font(.system(size: 9, weight: .heavy)).foregroundStyle(red)
                    }
                }
                .frame(width: 96, height: 96)
                HStack(spacing: 5) {
                    Label(bigClock(date), systemImage: manager.inRound ? "timer" : "clock")
                        .foregroundStyle(manager.inRound ? clockColor(date) : .white)
                    Label(Fmt.km(manager.healthDistance), systemImage: "figure.walk")
                    if WatchSettings.wristShots { Label(shotsText, systemImage: "burst.fill") }
                }
                .font(.system(size: 11, weight: .semibold, design: .rounded)).monospacedDigit()
                .labelStyle(.titleAndIcon).lineLimit(1).minimumScaleFactor(0.6)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(Capsule().fill(red.opacity(0.14)))
                cameraPill(date)
                Spacer(minLength: 0)
                if !dimmed {
                    MainActionButton(quick: quick, teamColor: Color(red: 0.55, green: 0.07, blue: 0.07))
                        .frame(maxWidth: .infinity, alignment: .center)
                }
            }
            .padding(.horizontal, 6)
            .foregroundStyle(.white)
            .opacity(0.92)
        }
    }
}

/// Corner brackets of the Tactical HUD.
struct HUDFrame: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let l: CGFloat = 16
        for (x, y, dx, dy) in [(r.minX, r.minY, 1.0, 1.0), (r.maxX, r.minY, -1.0, 1.0), (r.minX, r.maxY, 1.0, -1.0), (r.maxX, r.maxY, -1.0, -1.0)] {
            p.move(to: CGPoint(x: x + dx * l, y: y))
            p.addLine(to: CGPoint(x: x, y: y))
            p.addLine(to: CGPoint(x: x, y: y + dy * l))
        }
        return p
    }
}


/// (1.28.3) The big button's look (Liquid Glass capsule on watchOS 26, a tinted capsule before) as a button style that
/// also tells whether it is held down. Being a plain button style, it adds no gesture, so swipes scroll the page.
struct HoldReportingStyle: ButtonStyle {
    let tint: Color?
    @Binding var pressed: Bool
    var tech = false
    var accent: Color = Tech.orange

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .padding(.vertical, 12)
            .padding(.horizontal, 10)
            .frame(maxWidth: .infinity)
            .modifier(HoldGlass(tint: tint, tech: tech, accent: accent))
            .scaleEffect(configuration.isPressed ? 0.96 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
            .contentShape(Capsule())
            .onChange(of: configuration.isPressed) { _, p in pressed = p }
    }
}

private struct HoldGlass: ViewModifier {
    let tint: Color?
    var tech = false
    var accent: Color = Tech.orange
    func body(content: Content) -> some View {
        if tech {
            // (1.35.2) solid hero plate when coloured (GAME ON, countdown, team), graphite plate otherwise
            if let tint {
                // (1.35.4) white text on dark plates (Night ring, dark team colours), black on bright ones
                content.font(Tech.mono(15, .heavy)).textCase(.uppercase).foregroundStyle(tint.isDarkPlate ? Color.white : Color.black)
                    .background { TechHero(color: tint, cut: 10) }
            } else {
                content.font(Tech.mono(15, .heavy)).textCase(.uppercase)
                    .background { TechPlate(accent: accent, cut: 10) }
            }
        } else if #available(watchOS 26.0, *) {
            let glass: Glass = tint.map { Glass.regular.tint($0.opacity(0.8)) } ?? Glass.regular
            content.glassEffect(glass, in: Capsule())
        } else {
            content.background(Capsule().fill((tint ?? Color.gray).opacity(tint == nil ? 0.25 : 0.85)))
        }
    }
}
