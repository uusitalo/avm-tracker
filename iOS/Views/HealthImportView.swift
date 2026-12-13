import UniformTypeIdentifiers
import SwiftUI
import HealthKit

struct HealthImportView: View {
    @EnvironmentObject private var store: SessionStore
    @Environment(\.dismiss) private var dismiss

    @State private var workouts: [HKWorkout] = []
    @State private var loading = true
    @State private var error: String?
    @State private var importing: UUID?

    var body: some View {
        NavigationStack {
            List {
                if let error {
                    Text(error).foregroundStyle(.red).techRows(.red)
                }
                if !loading && workouts.isEmpty && error == nil {
                    Text("No workouts found in Health.").foregroundStyle(Tech.label).techRows()
                }
                ForEach(workouts, id: \.uuid) { w in
                    let imported = store.item("health-\(w.uuid.uuidString)") != nil
                    Button {
                        importWorkout(w)
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(HealthImporter.typeName(w.workoutActivityType)).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                                Text(w.startDate.formatted(date: .abbreviated, time: .shortened))
                                    .font(Tech.mono(11.5)).textCase(.uppercase)
                                    .foregroundStyle(Tech.label)
                                Text("\(Fmt.duration(w.duration)) · \(w.sourceRevision.source.name)")
                                    .font(.caption)
                                    .foregroundStyle(Tech.label)
                            }
                            Spacer()
                            if importing == w.uuid {
                                ProgressView()
                            } else if imported {
                                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
                            } else {
                                Image(systemName: "square.and.arrow.down")
                            }
                        }
                    }
                    .disabled(importing != nil)
                    .techRows(imported ? .green : Tech.dim)
                }
            }
            .techList()
            .overlay { if loading { ProgressView("Reading Health…") } }
            .navigationTitle("Import from Health")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .task { await load() }
        }
        .tint(Tech.orange)
    }

    private func load() async {
        guard HealthImporter.shared.isAvailable else {
            error = "Health isn't available on this device."
            loading = false
            return
        }
        do {
            try await HealthImporter.shared.authorize()
            workouts = try await HealthImporter.shared.recentWorkouts()
        } catch {
            self.error = error.localizedDescription
        }
        loading = false
    }

    private func importWorkout(_ w: HKWorkout) {
        importing = w.uuid
        Task {
            do {
                let url = try await HealthImporter.shared.importWorkout(w)
                store.added(url, message: String(localized: "Imported \(HealthImporter.typeName(w.workoutActivityType)) \(w.startDate.formatted(date: .abbreviated, time: .omitted))"))
                if PhoneSettings.kuulaportti {
                    let st = store
                    Task {
                        let r = await KuulaportiService.shared.nameSession(at: url)
                        st.announce(r)
                    }
                }
                importing = nil
                dismiss()
            } catch {
                importing = nil
                self.error = "Import failed: \(error.localizedDescription)"
            }
        }
    }
}

struct PhoneSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    @AppStorage(PhoneSettings.Keys.smoothRoute) private var smoothRoute = true
    @AppStorage(PhoneSettings.Keys.healthStyle) private var healthStyle = true
    @AppStorage(PhoneSettings.Keys.motionCSV) private var motionCSV = true
    @AppStorage(PhoneSettings.Keys.autoExport) private var autoExport = true
    @AppStorage(PhoneSettings.Keys.maxHR) private var maxHR = 190
    @AppStorage(PhoneSettings.Keys.phoneCompass) private var phoneCompass = true
    @AppStorage(PhoneSettings.Keys.liveActivity) private var liveActivity = true      // (1.33.0)
    @AppStorage(PhoneSettings.Keys.kuulaportti) private var kuulaportti = true
    @AppStorage(PhoneSettings.Keys.kuulaporttiUser) private var kpUser = "uusitalo"
    @AppStorage(PhoneSettings.Keys.gpxHz) private var gpxHz = 10
    @AppStorage(PhoneSettings.Keys.iCloudDrop) private var iCloudDrop = true
    @AppStorage(WatchTheme.key) private var watchTheme = WatchTheme.fallback.rawValue
    @AppStorage(PhoneArmCountdown.key) private var phoneStartCountdown = true     // (1.35.5)
    @AppStorage(AppLanguage.key) private var language = AppLanguage.system.rawValue   // (1.25.0)
    @AppStorage(TeamShare.Keys.on) private var teamOn = false              // (1.21.0)
    @AppStorage(TeamShare.Keys.code) private var teamCode = ""
    @AppStorage(TeamShare.Keys.name) private var teamName = ""
    @AppStorage(TeamShare.Keys.viewers) private var teamViewers = false     // (1.23.0)
    @AppStorage(TeamGames.Keys.autoShare) private var teamAutoShare = false  // (1.27.0)
    @ObservedObject private var team = TeamShare.shared
    @State private var uploading = false
    @State private var uploadResult: String?
    @State private var pickFolder = false
    @State private var folderName = CloudDrop.folderName

    var body: some View {
        NavigationStack {
            Form {
                TechSection("Exports") {
                    Toggle("Smooth the route", isOn: $smoothRoute)
                    Picker("GPX route points", selection: $gpxHz) {
                        Text("Every GPS fix").tag(0)
                        Text("5 per second").tag(5)
                        Text("10 per second").tag(10)
                    }
                    Toggle("Include Apple Health style files", isOn: $healthStyle)
                    Toggle("Include motion.csv", isOn: $motionCSV)
                    Toggle("Make the package when a session arrives", isOn: $autoExport)
                } footer: {
                    Text("Smoothing removes GPS jitter and jumps but keeps every timestamp, so heart rate and markers stay in sync with the video. 5 or 10 points per second fills in between GPS fixes along a smooth curve, so the map moves smoothly on video (a 4-hour game at 10/s is about 30 MB of GPX). The raw log is never changed.")
                }

                TechSection("AVM Swift on the Mac") {
                    Button {
                        pickFolder = true
                    } label: {
                        HStack {
                            Label("Folder", systemImage: "folder")
                            Spacer()
                            Text(folderName ?? "Choose…").foregroundStyle(folderName == nil ? Tech.orange : Tech.label)
                        }
                    }
                    .fileImporter(isPresented: $pickFolder, allowedContentTypes: [.folder]) { result in
                        if case .success(let url) = result, CloudDrop.choose(url) { folderName = CloudDrop.folderName }
                    }
                    Toggle("Send each game there", isOn: $iCloudDrop)
                    Button {
                        uploading = true
                        uploadResult = nil
                        Task {
                            let n = await SessionStore.shared.uploadToICloud()
                            uploading = false
                            uploadResult = CloudDrop.isAvailable ? "\(n) games sent" : "Choose the folder first"
                        }
                    } label: {
                        HStack {
                            Text("Send all games now")
                            Spacer()
                            if uploading { ProgressView() } else if let r = uploadResult { Text(r).foregroundStyle(Tech.label) }
                        }
                    }
                    .disabled(uploading)
                } footer: {
                    Text("Choose a folder in iCloud Drive once – make one called “AVM Tracker” in the picker. When a game arrives from the watch, its package goes there, and AVM Swift on your Mac finds it by itself: heart rate, the 10 Hz route, wrist shots, markers, action moments and the indoor path. Nothing to AirDrop.")
                }

                TechSection("kuulaportti.fi") {
                    Toggle("Name sessions from kuulaportti.fi", isOn: $kuulaportti)
                    TextField("Your kuulaportti username", text: $kpUser)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                } footer: {
                    Text("When a session arrives, the game played where and when you recorded is looked up on kuulaportti.fi, and the session is named after it (e.g. “Häämäki – Häämäen lauantaipelit”). If two games fit, the one you signed up for wins and your side is saved too. No game that day: the field's name is used.")
                }

                // (1.25.0) language: system, English or Finnish (the watch follows)
                TechSection {
                    Picker("Language", selection: $language) {
                        ForEach(AppLanguage.allCases) { l in Text(l.title).tag(l.rawValue) }
                    }
                    .onChange(of: language) { _, v in
                        let l = AppLanguage(rawValue: v) ?? .system
                        AppLanguage.apply(l)
                        WatchLink.shared.sendLanguage(l.rawValue)
                    }
                } footer: {
                    Text("Restart AVM Tracker to change the language (close it from the app switcher and open it again). The watch changes too.")
                }

                // (1.20.0) the watch's game page look – the watch follows at once (or when it is next in reach)
                TechSection("Watch theme") {
                    ForEach(WatchTheme.allCases) { t in
                        Button {
                            watchTheme = t.rawValue
                            WatchLink.shared.sendTheme(t.rawValue)
                        } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: t.icon).frame(width: 26)
                                    .foregroundStyle(t == .night ? Color.red : (t == .hud ? Color.green : (t == .stack ? Color.white : Color.cyan)))
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(tr(t.title)).fontWeight(.semibold).foregroundStyle(.white)
                                    Text(tr(t.blurb)).font(.caption).foregroundStyle(Tech.label)
                                }
                                Spacer()
                                if watchTheme == t.rawValue { Image(systemName: "checkmark").fontWeight(.bold).foregroundStyle(Tech.orange) }
                            }
                        }
                        .techRows(watchTheme == t.rawValue ? Tech.orange : Tech.dim)
                    }
                } footer: {
                    Text("The look of the watch's first page in a game. Each has its own layout. It can be changed on the watch too (Settings › Theme); the two stay in step.")
                }

                TechSection("Team map") {
                    Toggle("Share with my team", isOn: $teamOn)
                        .onChange(of: teamOn) { _, _ in TeamShare.shared.settingsChanged() }
                    TextField("Your name on the map", text: $teamName)
                        .textInputAutocapitalization(.words)
                        .onSubmit { TeamShare.shared.settingsChanged() }
                    HStack {
                        TextField("Team code", text: $teamCode)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onSubmit { TeamShare.shared.settingsChanged() }
                        Button("New") {
                            teamCode = "team-" + String(UUID().uuidString.prefix(6)).lowercased()
                            TeamShare.shared.settingsChanged()
                        }
                        .techOutlineButton(compact: true)
                        if !teamCode.isEmpty {
                            ShareLink(item: "Join my team in AVM Tracker: iPhone › Settings › Team map › Team code: \(TeamShare.clean(teamCode))") {
                                Image(systemName: "square.and.arrow.up")
                            }
                        }
                    }
                    Toggle("Show me on AVM Live (Apple TV)", isOn: $teamViewers)      // (1.23.0)
                    Toggle("Share every game with the team", isOn: $teamAutoShare)   // (1.27.0)
                    LabeledContent("Now", value: team.status)
                    if team.running && !team.mates.isEmpty {
                        Text(team.mates.map(\.name).joined(separator: ", ")).font(.footnote).foregroundStyle(Tech.label)
                    }
                } footer: {
                    Text("While a game is recording, your position goes to iCloud every few seconds under the team code, and your teammates appear on the watch's Team page (swipe down from the map). Everyone uses the same code. Needs mobile data and iCloud on the iPhone. Your position is taken off when the game ends. Check the game's rules: some games don't allow live positions. Show me on AVM Live: people watching the team code on an Apple TV also see your heart rate, shots, hits, kills, round and the kuulaportti.fi game you are at. Share every game with the team: each finished game's package goes to the team's list (⋯ › Team games), where teammates can download it for their video editor; you can also share games one by one from the game's page.")
                }

                // (1.35.5) the 1 · 2 · 3 · ARM:ed count when a round is started on the iPhone
                TechSection("Game on iPhone") {
                    Toggle("Start countdown", isOn: $phoneStartCountdown)
                } footer: {
                    Text("GAME ON counts 1 · 2 · 3 and then shows ARM:ed as the round starts. Tap during the count to cancel.")
                }

                TechSection("iPhone compass") {
                    Toggle("Start with the watch", isOn: $phoneCompass)
                        .onChange(of: phoneCompass) { _, on in if on { PhoneRecorder.shared.requestPermission() } }
                } footer: {
                    Text("When a watch session starts, the iPhone records its compass and GPS too (location access “Always” needed). Put the phone upright in a chest pouch: it turns with your body, so the HUD compass is steadier than the watch's.")
                }

                // (1.33.0) the game on the lock screen and in the Dynamic Island
                TechSection("Live Activity") {
                    Toggle("Game on the lock screen", isOn: $liveActivity)
                        .onChange(of: liveActivity) { _, on in
                            if on { GameLiveActivity.shared.update(from: LiveSession.shared) } else { GameLiveActivity.shared.endAll() }
                        }
                } footer: {
                    Text("While the watch records, the lock screen and the Dynamic Island show the game and round time, heart rate, kills, hits and shots. iOS lets it start only with the app open: open AVM Tracker once during the game (or start the game with it open) and it stays until the game ends.")
                }

                TechSection("Heart-rate zones") {
                    Stepper("Max HR \(maxHR)", value: $maxHR, in: 140...220)
                } footer: {
                    Text("Used for sessions imported from Health. Watch sessions use the max HR set on the watch.")
                }

                TechSection("Where files are") {
                    Text("Files app › On My iPhone › AVM Tracker › Exports (packages) and › Sessions (raw logs). AirDrop to the Mac from the share button on any session.")
                        .font(.footnote)
                }

                TechSection {
                    HStack {
                        Text("Version")
                        Spacer()
                        Text(AppInfo.versionWithBuild).font(Tech.mono(14)).foregroundStyle(Tech.label)
                    }
                }
            }
            .techList()
            .contentMargins(.horizontal, 0, for: .scrollContent)      // a Form sets its rows in; the plates go to the same gutter as on the other pages
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .tint(Tech.orange)
    }
}
