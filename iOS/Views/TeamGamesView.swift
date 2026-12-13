import SwiftUI

/// (1.27.0) Games shared by everyone with the same team code: download a teammate's game
/// (it goes to iCloud Drive › AVM Tracker › Team games for the video editors, and can be sent anywhere),
/// or take your own off the list.
struct TeamGamesView: View {
    @ObservedObject private var tg = TeamGames.shared
    @State private var shareFile: ShareFile?
    @State private var message: String?

    private var others: [TeamGames.Game] { tg.games.filter { !$0.mine } }
    private var mine: [TeamGames.Game] { tg.games.filter(\.mine) }

    var body: some View {
        List {
            if !tg.hasCode {
                ContentUnavailableView {
                    Label("No team code", systemImage: "person.3")
                } description: {
                    Text("Set the same team code as your teammates in ⋯ › Settings › Team map. Then games shared by the team show up here.")
                }
                .techBare()
            } else {
                TechSection(header: Text("From teammates · \(tg.code)"), accent: .blue) {
                    if others.isEmpty {
                        Text(tg.loading ? tr("Loading…") : tr("No games from teammates yet.")).foregroundStyle(Tech.label)
                    }
                    ForEach(others) { g in row(g) }
                } footer: {
                    Text("Download puts the game in iCloud Drive › \(CloudDrop.folderName ?? "AVM Tracker") › Team games, where AVM Swift, Windows and Linux use it as a teammate (their route, heart rate and dot on your video's map). Then you can also send it anywhere – AirDrop to a computer, Files, mail.")
                }
                TechSection("Shared by you", accent: Tech.orange) {
                    if mine.isEmpty { Text("You haven't shared a game yet. Open a game and tap Share with team.").foregroundStyle(Tech.label) }
                    ForEach(mine) { g in
                        VStack(alignment: .leading, spacing: 3) {
                            Text(g.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                            Text(subtitle(g)).font(Tech.mono(11.5)).textCase(.uppercase).foregroundStyle(Tech.label)
                        }
                        .swipeActions {
                            Button(role: .destructive) {
                                tg.remove(g) { err in if let err { message = err } }
                            } label: { Label("Take off", systemImage: "trash") }
                        }
                    }
                } footer: {
                    Text("Swipe left to take a game off. Shared games come off by themselves after \(Int(TeamGames.keepDays)) days. Everyone with the team code can download them.")
                }
            }
            if !tg.status.isEmpty && tg.hasCode {
                Text(tr(tg.status)).font(.footnote).foregroundStyle(Tech.label).techBare()
            }
        }
        .techList()
        .navigationTitle("Team games")
        .refreshable { tg.refresh() }
        .onAppear { tg.refresh() }
        .sheet(item: $shareFile) { f in ShareSheet(items: [f.url]) }
        .alert(message ?? "", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        }
    }

    private func row(_ g: TeamGames.Game) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 3) {
                Text(g.owner).font(Tech.mono(12, .bold)).textCase(.uppercase).foregroundStyle(Color.blue)
                Text(g.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(2)
                Text(subtitle(g)).font(Tech.mono(11.5)).textCase(.uppercase).foregroundStyle(Tech.label)
            }
            Spacer()
            if tg.busy.contains(g.id) {
                ProgressView()
            } else {
                Button {
                    tg.download(g) { url, err in
                        if let url { shareFile = ShareFile(url: url) } else { message = err ?? "Download failed." }
                    }
                } label: {
                    Image(systemName: tg.isDownloaded(g) ? "checkmark.circle.fill" : "arrow.down.circle.fill")
                        .font(.title2)
                        .foregroundStyle(tg.isDownloaded(g) ? Color.green : Tech.orange)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(tg.isDownloaded(g) ? Text("Download again") : Text("Download"))
            }
        }
    }

    private func subtitle(_ g: TeamGames.Game) -> String {
        var parts = [g.start.formatted(date: .abbreviated, time: .shortened)]
        if let e = g.end { parts.append(Fmt.duration(e.timeIntervalSince(g.start))) }
        if g.size > 0 { parts.append(ByteCountFormatter.string(fromByteCount: Int64(g.size), countStyle: .file)) }
        return parts.joined(separator: " · ")
    }
}
