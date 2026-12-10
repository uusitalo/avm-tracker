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
                    }
                }
                if !store.items.isEmpty {
                    Section {
                        TotalsStrip(items: store.items)
                            .listRowInsets(EdgeInsets())
                            .listRowBackground(Color.clear)
                    }
                }
                Section {
                    PhoneCompassCard()
                    NavigationLink {
                        CamerasView()
                    } label: {
                        Label("Action cameras", systemImage: "camera.on.rectangle")
                    }
                }
                if store.items.isEmpty && !store.isLoading {
                    ContentUnavailableView {
                        Label("No sessions yet", systemImage: "applewatch")
                    } description: {
                        Text("Start Airsoft in AVM Tracker on your Apple Watch. When you end it, the session comes here by itself. You can also import older workouts from Health.")
                    } actions: {
                        Button("Import from Health") { showImport = true }
                    }
                }
                ForEach(store.items) { item in
                    NavigationLink(value: Route.session(item.id)) {
                        SessionRow(item: item)
                    }
                }
                .onDelete { offsets in
                    let targets = offsets.map { store.items[$0] }
                    for item in targets { store.delete(item) }
                }
            }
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
                        Text("AVM Tracker").font(.headline)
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
                    Menu {
                        Button { showPhoneGame = true } label: {          // (1.24.0)
                            Label("Game on iPhone only (Garmin / no watch)", systemImage: "iphone.radiowaves.left.and.right")
                        }
                        Button { showTeamMap = true } label: {            // (1.34.0)
                            Label("Team map", systemImage: "map.fill")
                        }
                        Button { showTeamGames = true } label: {          // (1.27.0)
                            Label("Team games", systemImage: "person.3.fill")
                        }
                        Button { showImport = true } label: {
                            Label("Import from Health", systemImage: "heart.text.square")
                        }
                        Button { showSettings = true } label: {
                            Label("Settings", systemImage: "gearshape")
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                    }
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
                        .padding(.horizontal, 14)
                        .padding(.vertical, 10)
                        .floatingGlass()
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
            }
        }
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
}

struct SessionRow: View {
    let item: SessionItem

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            Image(systemName: icon)
                .font(.headline.weight(.bold))
                .foregroundStyle(item.summary?.team == nil ? Color.primary : Color.black)
                .frame(width: 46, height: 46)
                .background {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(item.summary?.team == nil ? AnyShapeStyle(Color.gray.opacity(0.25)) : AnyShapeStyle(teamColor.gradient))
                }
            VStack(alignment: .leading, spacing: 4) {
                Text(item.name).font(.system(.headline, design: .rounded)).lineLimit(1)
                Text(item.start.formatted(date: .abbreviated, time: .shortened))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let s = item.summary {
                    HStack(spacing: 6) {
                        pill("clock", Fmt.duration(s.duration), .secondary)
                        pill("heart.fill", "\(Fmt.bpm(s.hrAvg))/\(Fmt.bpm(s.hrMax))", .red)
                        pill("figure.walk", Fmt.km(s.distanceGPS), .cyan)
                    }
                    ZoneStrip(zoneSeconds: s.zoneSeconds).frame(height: 4).opacity(0.9)
                    if !s.complete {
                        Text("Cut short – saved up to the last reading")
                            .font(.caption2)
                            .foregroundStyle(.orange)
                    }
                }
            }
        }
        .padding(.vertical, 4)
    }

    private func pill(_ icon: String, _ text: String, _ color: Color) -> some View {
        HStack(spacing: 3) {
            Image(systemName: icon).font(.system(size: 9, weight: .bold)).foregroundStyle(color)
            Text(tr(text)).font(.caption.weight(.medium)).monospacedDigit().lineLimit(1)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 3)
        .background { Capsule().fill(Color.primary.opacity(0.07)) }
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
