import SwiftUI

struct StartView: View {
    @MainActor private func loadCount() async {
        let n = await withCheckedContinuation { c in SessionFiles.io.async { c.resume(returning: SessionFiles.count()) } }
        sessionCount = n
    }

    @EnvironmentObject private var manager: WorkoutManager
    @EnvironmentObject private var link: PhoneLink
    @State private var sessionCount: Int?       // (1.18.5) read off the main thread, not on every redraw
    @AppStorage(WatchSettings.Keys.team) private var team = Team.none.rawValue

    private var teamValue: Team { Team(rawValue: team) ?? .none }

    private func iconFill(_ kind: ActivityKind) -> Color {
        if kind.isAirsoft { return teamValue == Team.none ? Color.white.opacity(0.16) : teamValue.color }
        return accent(kind).opacity(0.22)
    }

    private func iconInk(_ kind: ActivityKind) -> Color {
        if kind.isAirsoft { return teamValue == Team.none ? Color.white : Color.black }
        return accent(kind)
    }

    private func subtitle(_ kind: ActivityKind) -> String? {
        switch kind {
        case .airsoft: return teamValue == Team.none ? "GPS route" : "Team \(teamValue.title)"
        case .indoor: return teamValue == Team.none ? "No GPS · steps" : "\(teamValue.title) · no GPS"
        case .fishing: return "Casts · reeling · fish"
        default: return nil
        }
    }

    private func accent(_ kind: ActivityKind) -> Color {
        switch kind {
        case .airsoft: return teamValue == .none ? .yellow : teamValue.color
        case .indoor: return teamValue == .none ? .orange : teamValue.color
        case .fishing: return .teal
        case .walk: return .green
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(ActivityKind.shown) { kind in
                        Button {
                            manager.start(kind)
                        } label: {
                            // (1.13.0) calm glass rows: the colour is only in the round icon (your team's, when chosen)
                            HStack(spacing: 10) {
                                Image(systemName: kind.symbol)
                                    .font(.system(size: 16, weight: .bold))
                                    .foregroundStyle(iconInk(kind))
                                    .frame(width: 34, height: 34)
                                    .background { Circle().fill(iconFill(kind)) }
                                VStack(alignment: .leading, spacing: 0) {
                                    Text(tr(kind.title))
                                        .font(.system(size: 16, weight: .semibold, design: .rounded))
                                        .foregroundStyle(.primary)
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.75)
                                    if let sub = subtitle(kind) {
                                        Text(tr(sub)).font(.system(size: 11)).foregroundStyle(.primary.opacity(0.7)).lineLimit(1)
                                    }
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "play.fill").font(.system(size: 10, weight: .bold)).foregroundStyle(.primary.opacity(0.45))
                            }
                            .padding(.vertical, 3)
                        }
                        .modifier(StartRowLook())
                    }
                }

                Section {
                    TeamSwitcher()
                        .listRowInsets(EdgeInsets())
                        .listRowBackground(Color.clear)
                }

                if let error = manager.errorMessage {
                    Section {
                        Text(error).font(.footnote).foregroundStyle(.red)
                    }
                }

                Section {
                    NavigationLink {
                        WatchSettingsView()
                    } label: {
                        Label("Settings", systemImage: "gearshape")
                    }
                    NavigationLink {
                        WatchSessionsView()
                    } label: {
                        // (1.17.1) how many sessions are on the watch; "sending" only when some are still on their way
                        HStack {
                            Label("Sessions", systemImage: "list.bullet")
                            Spacer(minLength: 4)
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(sessionCount.map(String.init) ?? "–")
                                    .font(.system(size: 15, weight: .semibold, design: .rounded)).monospacedDigit()
                                if link.pendingTransfers > 0 {
                                    Text("\(link.pendingTransfers) sending")
                                        .font(.system(size: 10, weight: .semibold))
                                        .foregroundStyle(.orange)
                                }
                            }
                        }
                    }
                }

                Section {
                    Text("\(AppInfo.name) \(AppInfo.versionWithBuild)")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("AVM Tracker")
            .toolbar {
                // (1.17.2) the app's logo in the top bar
                ToolbarItem(placement: .topBarLeading) {
                    Image("AppLogo")
                        .resizable()
                        .frame(width: 28, height: 28)
                        .accessibilityHidden(true)
                }
            }
        }
        .task(id: link.pendingTransfers) { await loadCount() }
        .onAppear { Task { await loadCount() } }
    }
}

/// (1.13.0) Start buttons: plain Liquid Glass on watchOS 26 (no colour wash); a soft dark row before.
struct StartRowLook: ViewModifier {
    func body(content: Content) -> some View {
        if #available(watchOS 26.0, *) {
            content
                .buttonStyle(.glass)
                .buttonBorderShape(.roundedRectangle(radius: 20))
                .listRowInsets(EdgeInsets(top: 2, leading: 0, bottom: 2, trailing: 0))
                .listRowBackground(Color.clear)
        } else {
            content.listRowBackground(
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.white.opacity(0.1))
            )
        }
    }
}
