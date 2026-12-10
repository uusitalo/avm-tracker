import SwiftUI
import MapKit

/// (1.23.0) AVM Live – the Apple TV app. For family and friends at home: the team's
/// players on the map with their way of the last 10 minutes, the kuulaportti.fi game
/// they are at, and (for those who allow it) heart rate, shots, hits, kills and round.
@main
struct AVMLiveApp: App {
    @StateObject private var store = LiveStore()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            Group {
                if store.code.isEmpty { CodeView() } else { LiveView() }
            }
            .environmentObject(store)
            .onAppear { store.start() }
            .onChange(of: phase) { _, p in
                if p == .active { store.start() } else { store.stop() }
            }
        }
    }
}

enum LiveColors {
    static func side(_ s: String) -> Color {
        switch s {
        case "red": return Color(red: 0.97, green: 0.30, blue: 0.30)
        case "yellow": return Color(red: 0.98, green: 0.80, blue: 0.08)
        case "blue": return Color(red: 0.22, green: 0.62, blue: 0.97)
        default: return Color(red: 0.40, green: 0.85, blue: 0.40)
        }
    }
    /// Heart-rate zone colour (the same five zones as the watch).
    static func zone(_ bpm: Double, max: Double?) -> Color {
        let p = bpm / Swift.max(120, max ?? 190)
        switch p {
        case ..<0.6: return .gray
        case ..<0.7: return .blue
        case ..<0.8: return .green
        case ..<0.9: return .orange
        default: return .red
        }
    }
    static let olive = Color(red: 74 / 255, green: 90 / 255, blue: 47 / 255)
}

/// Type the team code the players use in the iPhone app (Settings › Team map).
struct CodeView: View {
    @EnvironmentObject private var store: LiveStore
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""

    var body: some View {
        VStack(spacing: 40) {
            Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 90)).foregroundStyle(.green)
            Text("AVM Live").font(.largeTitle.bold())
            Text("Follow an airsoft team live: where everyone is on the map, the game they play, and their heart rate and shots.\nType the team code the players use in the AVM Tracker iPhone app (Settings › Team map).")
                .font(.title3).foregroundStyle(.secondary).multilineTextAlignment(.center).frame(maxWidth: 1300)
            TextField("Team code", text: $text)
                .frame(width: 700)
                .onSubmit { if !LiveStore.clean(text).isEmpty { store.follow(text); dismiss() } }
            Button("Follow") { store.follow(text); dismiss() }
                .disabled(LiveStore.clean(text).isEmpty)

        }
        .padding(80)
    }
}

struct LiveView: View {
    @EnvironmentObject private var store: LiveStore
    @State private var camera: MapCameraPosition = .automatic
    @State private var askCode = false
    @State private var fitted = false
    @State private var lastFit = Date.distantPast
    @State private var lastCount = 0
    @ObservedObject private var ads = ShopAds.shared      // (1.30.0) new products from ARM

    var body: some View {
        // (1.29.0) full-screen map with a floating glass panel on the right (was a solid black column)
        ZStack(alignment: .topLeading) {
            // (1.28.1) the map follows the players by itself; it no longer takes the remote's focus,
            // so the sidebar's buttons are always reachable
            map.disabled(true)
                .safeAreaPadding(.trailing, 560)    // the players are fitted in the part the panel does not cover
                .safeAreaPadding(.top, 60)
            HStack(alignment: .top, spacing: 0) {
                liveBadge
                Spacer(minLength: 0)
                sidebar
                    .frame(width: 500)
                    .liveGlass(RoundedRectangle(cornerRadius: 34, style: .continuous))
                    .focusSection()
            }
            .padding(.horizontal, 48)
            .padding(.vertical, 40)
        }
        .ignoresSafeArea()
        .overlay(alignment: .bottomLeading) {
            // (1.30.0) a new product from the ARM shop, every 3 minutes for 8 seconds
            if let p = ads.showing {
                ShopAdToast(p: p)
                    .padding(.leading, 48).padding(.bottom, 48)
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
        }
        .onAppear {
            ads.start()
            UIApplication.shared.isIdleTimerDisabled = true     // (1.30.2) no screen saver / sleep while AVM Live is watched
        }
        .onDisappear {
            ads.stop()
            UIApplication.shared.isIdleTimerDisabled = false
        }
        .onPlayPauseCommand { askCode = true }
        .onAppear {
            if store.players.isEmpty, let a = UserDefaults.standard.array(forKey: "lastArea") as? [Double], a.count == 4 {
                camera = .region(MKCoordinateRegion(center: CLLocationCoordinate2D(latitude: a[0], longitude: a[1]),
                                                    span: MKCoordinateSpan(latitudeDelta: a[2], longitudeDelta: a[3])))
            }
        }      // (1.28.1) Play/Pause on the remote: change the team code
        .onChange(of: store.players) { _, list in
            // follow the players: zoom to fit everyone when someone joins or leaves, and every 30 s (not on every step)
            if !fitted || list.count != lastCount || Date().timeIntervalSince(lastFit) > 30 { fit(list) }
            lastCount = list.count
        }
        .sheet(isPresented: $askCode) { CodeView() }
    }

    private var map: some View {
        Map(position: $camera) {
            ForEach(store.players) { p in
                if let t = store.trails[p.id], t.count > 1 {
                    MapPolyline(coordinates: t).stroke(LiveColors.side(p.side).opacity(0.7), lineWidth: 5)
                }
                Annotation(p.name, coordinate: p.coordinate, anchor: .center) {
                    let old = Date().timeIntervalSince(p.at) > 30
                    ZStack {
                        Circle().fill(LiveColors.side(p.side)).frame(width: 34, height: 34)
                        Circle().stroke(.white, lineWidth: 3).frame(width: 34, height: 34)
                        Text(String(p.name.prefix(1)).uppercased()).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
                    }
                    .opacity(old ? 0.45 : 1)
                }
            }
        }
        .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
    }

    private func fit(_ list: [LiveStore.Player]) {
        guard !list.isEmpty else { return }
        let lats = list.map(\.lat), lons = list.map(\.lon)
        let c = CLLocationCoordinate2D(latitude: (lats.min()! + lats.max()!) / 2, longitude: (lons.min()! + lons.max()!) / 2)
        // (1.30.2) closer: about 200 m across at the least (was about 450 m), and less room around the team
        let span = MKCoordinateSpan(latitudeDelta: max(0.0018, (lats.max()! - lats.min()!) * 1.3),
                                    longitudeDelta: max(0.0028, (lons.max()! - lons.min()!) * 1.3))
        withAnimation(.easeInOut(duration: fitted ? 1.5 : 0)) { camera = .region(MKCoordinateRegion(center: c, span: span)) }
        // (1.28.2) remembered: when no one is sharing, the map opens on the team's last area, not the whole country
        UserDefaults.standard.set([c.latitude, c.longitude, span.latitudeDelta, span.longitudeDelta], forKey: "lastArea")
        fitted = true
        lastFit = Date()
    }

    /// LIVE · code · players, floating over the map's top-left corner.
    private var liveBadge: some View {
        HStack(spacing: 12) {
            Circle().fill(.red).frame(width: 12, height: 12)
                .shadow(color: .red, radius: 6)
            Text("LIVE").font(.system(size: 20, weight: .heavy, design: .rounded)).foregroundStyle(.red)
            Text(store.code).font(.system(size: 20, weight: .medium, design: .monospaced)).foregroundStyle(.white.opacity(0.85))
            if !store.players.isEmpty {
                Text("·").foregroundStyle(.secondary)
                Label("\(store.players.count)", systemImage: "person.2.fill")
                    .font(.system(size: 19, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.85))
            }
        }
        .padding(.horizontal, 20).padding(.vertical, 12)
        .liveGlass(Capsule())
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack(spacing: 10) {
                Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 20, weight: .semibold)).foregroundStyle(.green)
                Text("AVM Live").font(.system(size: 24, weight: .bold, design: .rounded))
                Spacer()
                Button("Change") { askCode = true }
                    .font(.system(size: 18, weight: .semibold)).lineLimit(1).fixedSize()
                    .buttonStyle(.bordered)
            }
            if let g = store.game {
                VStack(alignment: .leading, spacing: 4) {
                    Text(g.name).font(.system(size: 22, weight: .semibold)).lineLimit(2)
                    if let place = g.place {
                        Label(place, systemImage: "mappin.and.ellipse").font(.system(size: 17)).foregroundStyle(.secondary)
                    }
                }
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(LiveColors.olive.opacity(0.55), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            ScrollView {
                VStack(spacing: 12) {
                    ForEach(store.players) { PlayerRow(p: $0) }
                    if store.players.isEmpty {
                        VStack(alignment: .leading, spacing: 10) {
                            Label("Waiting for players", systemImage: "hourglass").font(.system(size: 20, weight: .semibold))
                            Text("Waiting for players with the code “\(store.code)”.\nOn the iPhone: Settings › Team map › Share with my team, the same code, and a game recording on the watch.")
                                .font(.system(size: 17)).foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .padding(18)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                    }
                }
            }
            Spacer(minLength: 0)
            Button { askCode = true } label: {
                Label("Change team code", systemImage: "person.3").font(.system(size: 19, weight: .semibold))
            }
            Text("Or press ⏯ on the remote.").font(.system(size: 15)).foregroundStyle(.secondary)
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                Text(footer(ctx.date)).font(.system(size: 15)).foregroundStyle(.secondary)
            }
        }
        .padding(28)
    }

    private func footer(_ now: Date) -> String {
        guard let u = store.updated else { return store.status }
        let s = Int(now.timeIntervalSince(u))
        return s > 15 ? "\(store.status) · no update for \(s) s" : store.status
    }
}

struct PlayerRow: View {
    let p: LiveStore.Player

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            let age = Int(ctx.date.timeIntervalSince(p.at))
            VStack(alignment: .leading, spacing: 10) {
                // name, heart rate, watch battery
                HStack(spacing: 12) {
                    Circle().fill(LiveColors.side(p.side)).frame(width: 14, height: 14)
                        .shadow(color: LiveColors.side(p.side).opacity(0.8), radius: 5)
                    Text(p.name).font(.system(size: 24, weight: .semibold, design: .rounded)).lineLimit(1)
                    Spacer(minLength: 8)
                    if let b = p.battery {      // (1.28.0) watch battery
                        Label("\(b)%", systemImage: b < 20 ? "battery.25percent" : (b < 60 ? "battery.50percent" : "battery.100percent"))
                            .font(.system(size: 15, weight: .medium).monospacedDigit())
                            .foregroundStyle(b < 20 ? .red : .secondary)
                    }
                    if let hr = p.hr {
                        HStack(spacing: 6) {
                            Image(systemName: "heart.fill").font(.system(size: 18))
                            Text("\(Int(hr))").font(.system(size: 26, weight: .bold, design: .rounded).monospacedDigit())
                        }
                        .foregroundStyle(LiveColors.zone(hr, max: p.maxHR))
                        .padding(.horizontal, 12).padding(.vertical, 4)
                        .background(LiveColors.zone(hr, max: p.maxHR).opacity(0.18), in: Capsule())
                    } else if p.sharesStats {
                        // (1.26.0) the place for heart rate stays, so it is clear what is missing
                        Label("–", systemImage: "heart").font(.system(size: 22, weight: .bold, design: .rounded))
                            .foregroundStyle(.secondary)
                    }
                }
                if p.sharesStats {
                    // (1.26.0) round, shots, kills and hits always shown, with names
                    Group {
                        if let r = p.round, r > 0 {
                            Text(p.inRound == true ? "Round \(r)" : "Between rounds")
                                .foregroundStyle(p.inRound == true ? .green : .secondary)
                        } else {
                            Text("Waiting for GAME ON").foregroundStyle(.secondary)
                        }
                    }
                    .font(.system(size: 16, weight: .semibold))
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(.white.opacity(0.08), in: Capsule())
                    HStack(spacing: 8) {
                        stat("scope", p.shots ?? 0, "shots")
                        stat("star.fill", p.kills ?? 0, "kills")
                        stat("cross.case.fill", p.hits ?? 0, "hits")
                    }
                    if p.hr == nil {
                        Text("No heart rate: start the game on the watch (or connect a heart-rate sensor on the iPhone).")
                            .font(.system(size: 14)).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                    }
                } else {
                    Text("Location only – turn on “Show me on AVM Live” in the iPhone's Team map settings for heart rate and shots.")
                        .font(.system(size: 14)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                if age > 30 {
                    Text("Last seen \(age) s ago").font(.system(size: 14, weight: .medium)).foregroundStyle(.orange)
                }
            }
            .padding(16)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
            .opacity(age > 60 ? 0.6 : 1)
        }
    }

    /// A small tile: icon, number and what it counts.
    private func stat(_ icon: String, _ n: Int, _ what: LocalizedStringKey) -> some View {
        VStack(spacing: 2) {
            HStack(spacing: 5) {
                Image(systemName: icon).font(.system(size: 14))
                Text("\(n)").font(.system(size: 22, weight: .bold, design: .rounded).monospacedDigit())
            }
            Text(what).font(.system(size: 13)).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 8)
        .background(.white.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}


extension View {
    /// (1.29.0) Liquid Glass on tvOS 26, a dark frosted material before.
    @ViewBuilder
    func liveGlass<S: Shape>(_ shape: S) -> some View {
        if #available(tvOS 26.0, *) {
            self.glassEffect(.regular.tint(.black.opacity(0.35)), in: shape)
        } else {
            self.background(.ultraThinMaterial, in: shape)
                .background(Color.black.opacity(0.35), in: shape)
        }
    }
}
