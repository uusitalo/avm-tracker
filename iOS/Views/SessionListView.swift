import SwiftUI

struct SessionListView: View {
    @EnvironmentObject private var store: SessionStore
    @State private var showImport = false
    @State private var showSettings = false
    @State private var showPhoneGame = false
    @State private var showTeamGames = false      // (1.27.0)
    @State private var showTeamMap = false     // (1.34.0)
    @State private var path: [Route] = []
    @ObservedObject private var live = LiveSession.shared

    var body: some View {
        NavigationStack(path: $path) {
            List {
                if live.hasGame {
                    Section {
                        NavigationLink(value: Route.live) { LiveBanner() }
                            .techRows(.red, flash: 0.08)
                    }
                }
                if !store.items.isEmpty {
                    Section {
                        TotalsStrip(items: store.items)
                            .techBare()
                    }
                }
                Section {
                    PhoneCompassCard()
                    NavigationLink {
                        CamerasView()
                    } label: {
                        Label("Action cameras", systemImage: "camera.on.rectangle")
                            .font(.system(size: 15, weight: .bold)).textCase(.uppercase)
                    }
                    .techRows(.green)
                }
                if store.items.isEmpty && !store.isLoading {
                    ContentUnavailableView {
                        Label("No sessions yet", systemImage: "applewatch")
                    } description: {
                        Text("Start Airsoft in AVM Tracker on your Apple Watch. When you end it, the session comes here by itself. You can also import older workouts from Health.")
                    } actions: {
                        Button("Import from Health") { showImport = true }
                            .techOutlineButton()
                    }
                    .techBare()
                }
                Section {
                    ForEach(store.items) { item in
                        NavigationLink(value: Route.session(item.id)) {
                            SessionRow(item: item)
                        }
                        .techRows(item.summary?.team == nil ? Tech.dim : PhoneColors.team(item.summary?.team))
                    }
                    .onDelete { offsets in
                        let targets = offsets.map { store.items[$0] }
                        for item in targets { store.delete(item) }
                    }
                } header: {
                    if !store.items.isEmpty { TechHeader("Games") }
                }
            }
            .techList()
            .navigationTitle("AVM Tracker")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                // (1.17.2) the app's logo next to its name
                ToolbarItem(placement: .principal) {
                    HStack(spacing: 8) {
                        Image("AppLogo")
                            .resizable()
                            .frame(width: 28, height: 28)
                            .accessibilityHidden(true)
                        Text("AVM Tracker").font(.system(size: 16, weight: .heavy)).tracking(1).textCase(.uppercase)
                    }
                }
            }
            .navigationDestination(for: Route.self) { route in
                switch route {
                case .session(let id):
                    if let item = store.item(id) {
                        SessionDetailView(item: item)
                    } else {
                        Text("Session not found")
                    }
                case .stats:
                    StatsView()
                case .live:
                    LiveView()
                case .menu:
                    MenuPage { action in
                        switch action {
                        case .phoneGame: showPhoneGame = true
                        case .teamMap: showTeamMap = true
                        case .teamGames: showTeamGames = true
                        case .importHealth: showImport = true
                        case .settings: showSettings = true
                        case .cameras: path.append(.cameras)
                        case .live: path.append(.live)
                        case .stats: path.append(.stats)
                        }
                    }
                case .cameras:
                    CamerasView()
                }
            }
            .toolbar {
                // (1.18.4) version badge removed from the top bar – it is in Settings › About
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        path.append(.live)
                    } label: {
                        Image(systemName: "waveform.path.ecg")
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        path.append(.stats)
                    } label: {
                        Image(systemName: "chart.bar.xaxis")
                    }
                    .disabled(store.items.isEmpty)
                }
                ToolbarItem(placement: .topBarTrailing) {
                    // (1.35.0) the menu is its own page now
                    Button { path.append(.menu) } label: {
                        Image(systemName: "square.grid.2x2.fill")
                    }
                    .accessibilityLabel("Menu")
                }
            }
            .refreshable { store.reload() }
            .overlay {
                if store.isLoading && store.items.isEmpty { ProgressView() }
            }
            .overlay(alignment: .bottom) {
                if let banner = store.banner {
                    Text(banner)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 10)
                        .techChip(Tech.orange)
                        .padding(.horizontal, Tech.gutter)
                        .padding(.bottom, 12)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                        .task {
                            try? await Task.sleep(nanoseconds: 3_000_000_000)
                            withAnimation { store.banner = nil }
                        }
                }
            }
            .animation(.default, value: store.banner)
            .sheet(isPresented: $showImport) { HealthImportView().environmentObject(store) }
            .sheet(isPresented: $showSettings) { PhoneSettingsView() }
            .fullScreenCover(isPresented: $showPhoneGame) { PhoneGameView() }      // (1.24.0)
            .fullScreenCover(isPresented: $showTeamMap) { TeamMapView() }          // (1.34.0)
            .sheet(isPresented: $showTeamGames) {                                  // (1.27.0)
                NavigationStack {
                    TeamGamesView().toolbar {
                        ToolbarItem(placement: .confirmationAction) { Button("Done") { showTeamGames = false } }
                    }
                }
                .tint(Tech.orange)
            }
        }
        .tint(Tech.orange)
        .onAppear { store.reload() }
        .onChange(of: store.openSessionID) { _, id in
            guard let id else { return }
            path = [.session(id)]
            store.openSessionID = nil
        }
        .onChange(of: store.openLive) { _, open in
            guard open else { return }
            path = [.live]
            store.openLive = false
        }
    }
}

/// Pages the session list can open.
enum Route: Hashable {
    case session(String)
    case stats
    case live
    case menu       // (1.35.0)
    case cameras    // (1.35.0)
}

struct SessionRow: View {
    let item: SessionItem

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 17, weight: .bold))
                .foregroundStyle(item.summary?.team == nil ? Color.white.opacity(0.85) : Color.black)
                .frame(width: 44, height: 44)
                .background {
                    ChamferShape(cut: 7)
                        .fill(item.summary?.team == nil ? Color.white.opacity(0.11) : teamColor)
                }
            VStack(alignment: .leading, spacing: 5) {
                Text(item.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                Text(item.start.formatted(date: .abbreviated, time: .shortened))
                    .font(Tech.mono(11.5))
                    .textCase(.uppercase)
                    .foregroundStyle(Tech.label)
                    .lineLimit(1)
                if let s = item.summary {
                    HStack(spacing: 12) {
                        pill("clock", Fmt.duration(s.duration), Tech.label)
                        pill("heart.fill", "\(Fmt.bpm(s.hrAvg))/\(Fmt.bpm(s.hrMax))", .red)
                        pill("figure.walk", Fmt.km(s.distanceGPS), .cyan)
                    }
                    ZoneStrip(zoneSeconds: s.zoneSeconds).frame(height: 4).opacity(0.9)
                    if !s.complete {
                        Text("Cut short – saved up to the last reading")
                            .font(.caption2)
                            .foregroundStyle(Tech.orange)
                    }
                }
            }
        }
        .padding(.vertical, 2)
    }

    /// One readout of the row: a small coloured symbol and the value in monospace.
    private func pill(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 4) {
            Image(systemName: icon).font(.system(size: 10, weight: .bold)).foregroundStyle(color)
            Text(tr(text)).font(Tech.mono(13, .semibold)).foregroundStyle(.white).lineLimit(1).minimumScaleFactor(0.75)
        }
    }

    private var icon: String {
        guard let s = item.summary else { return "questionmark" }
        if s.source == "health" { return "heart.text.square" }
        return (ActivityKind(rawValue: s.activity) ?? .airsoft).symbol
    }

    private var teamColor: Color {
        PhoneColors.team(item.summary?.team)
    }
}

enum PhoneColors {
    static func team(_ raw: String?) -> Color {
        switch raw {
        case "red": return .red
        case "yellow": return .yellow
        case "blue": return .blue
        default: return .gray
        }
    }

    static func zone(_ z: Int) -> Color {
        switch z {
        case 0: return .gray
        case 1: return .blue
        case 2: return .green
        case 3: return .yellow
        case 4: return .orange
        default: return .red
        }
    }

    static func marker(_ type: String) -> Color {
        switch type {
        case "hit": return .red
        case "kill": return .orange
        case "highlight": return .yellow
        case "fish": return .green
        case "bite": return .cyan
        default: return .teal
        }
    }

    static func markerSymbol(_ type: String) -> String {
        MarkerType(rawValue: type)?.symbol ?? "flag.fill"
    }
}
