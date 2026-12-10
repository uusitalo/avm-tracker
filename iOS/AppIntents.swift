import Foundation
import AppIntents

// Shortcuts actions and Siri phrases for the iPhone app.

struct SessionEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "AVM session"
    static let defaultQuery = SessionQuery()

    let id: String
    let name: String
    let date: Date

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(title: "\(name)", subtitle: "\(date.formatted(date: .abbreviated, time: .shortened))")
    }

    init(_ item: SessionItem) {
        id = item.id
        name = item.name
        date = item.start
    }
}

struct SessionQuery: EntityQuery {
    func entities(for identifiers: [SessionEntity.ID]) async throws -> [SessionEntity] {
        SessionStore.shared.itemsNow().filter { identifiers.contains($0.id) }.map(SessionEntity.init)
    }

    func suggestedEntities() async throws -> [SessionEntity] {
        SessionStore.shared.itemsNow().prefix(20).map(SessionEntity.init)
    }
}

enum ExportTypeAppEnum: String, AppEnum, CaseIterable {
    case package, gpx, health, raw

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Export type"
    static let caseDisplayRepresentations: [ExportTypeAppEnum: DisplayRepresentation] = [
        .package: "AVM package (.zip)",
        .gpx: "GPX with heart rate",
        .health: "Apple Health style export.zip",
        .raw: "Raw log (.avmlog)",
    ]

    var kind: ExportKind { ExportKind(rawValue: rawValue) ?? .package }
}

enum AVMIntentError: Error, CustomLocalizedStringResourceConvertible {
    case noSessions
    var localizedStringResource: LocalizedStringResource { "There are no AVM Tracker sessions yet." }
}

private func pickSession(_ entity: SessionEntity?) throws -> SessionItem {
    let items = SessionStore.shared.itemsNow()
    if let entity, let item = items.first(where: { $0.id == entity.id }) { return item }
    guard let newest = items.first else { throw AVMIntentError.noSessions }
    return newest
}

/// Makes the export file. In a shortcut, follow it with AirDrop, Save File
/// (e.g. iCloud Drive) or Share.
struct ExportSessionIntent: AppIntent {
    static let title: LocalizedStringResource = "Export AVM Session"
    static let description = IntentDescription("Makes the files for the video editor from an AVM Tracker session – the newest one if you don't choose.")

    @Parameter(title: "Session")
    var session: SessionEntity?

    @Parameter(title: "Type", default: .package)
    var type: ExportTypeAppEnum

    static var parameterSummary: some ParameterSummary {
        Summary("Export \(\.$session) as \(\.$type)")
    }

    func perform() async throws -> some IntentResult & ReturnsValue<IntentFile> {
        let item = try pickSession(session)
        let url = try SessionStore.shared.export(type.kind, item: item)
        return .result(value: IntentFile(fileURL: url, filename: url.lastPathComponent, type: nil))
    }
}

struct LastGameIntent: AppIntent {
    static let title: LocalizedStringResource = "Get Last Game"
    static let description = IntentDescription("Tells the newest session's time, heart rate, distance and rounds.")

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let item = try pickSession(nil)
        var text = item.name
        if let s = item.summary {
            text += ": \(Fmt.duration(s.duration)), heart rate \(Fmt.bpm(s.hrAvg)) average and \(Fmt.bpm(s.hrMax)) max, \(Fmt.km(s.distanceGPS)), \(s.rounds) rounds"
        }
        return .result(value: text, dialog: "\(text)")
    }
}

struct FindGameIntent: AppIntent {
    static let title: LocalizedStringResource = "Find kuulaportti Game"
    static let description = IntentDescription("Looks up the kuulaportti.fi game for a session (the newest if you don't choose) and names the session after it.")

    @Parameter(title: "Session")
    var session: SessionEntity?

    func perform() async throws -> some IntentResult & ReturnsValue<String> & ProvidesDialog {
        let item = try pickSession(session)
        let result = await KuulaportiService.shared.nameSession(at: item.url, force: true)
        SessionStore.shared.reload()
        let text: String
        switch result {
        case .game(let n): text = n
        case .place(let n): text = n
        case .nothing: text = "No kuulaportti game near this session."
        case .offline: text = "kuulaportti.fi isn't reachable."
        }
        return .result(value: text, dialog: "\(text)")
    }
}

struct StartCompassIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Phone Compass"
    static let description = IntentDescription("Starts recording the phone's compass and GPS for AVM Tracker.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        PhoneRecorder.shared.start()
        return .result(dialog: "Phone compass is recording.")
    }
}

struct StopCompassIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Phone Compass"
    static let description = IntentDescription("Stops the phone compass recording and adds it to its session.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        PhoneRecorder.shared.stop()
        return .result(dialog: "Phone compass stopped.")
    }
}

struct AVMTrackerShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: ExportSessionIntent(),
                    phrases: ["Export my last game in \(.applicationName)", "Export \(.applicationName) session"],
                    shortTitle: "Export last game", systemImageName: "shippingbox")
        AppShortcut(intent: LastGameIntent(),
                    phrases: ["How was my last game in \(.applicationName)", "\(.applicationName) last game"],
                    shortTitle: "Last game", systemImageName: "heart.text.square")
        AppShortcut(intent: StartCompassIntent(),
                    phrases: ["Start \(.applicationName) compass"],
                    shortTitle: "Start compass", systemImageName: "location.north.circle")
        AppShortcut(intent: StopCompassIntent(),
                    phrases: ["Stop \(.applicationName) compass"],
                    shortTitle: "Stop compass", systemImageName: "stop.circle")
        AppShortcut(intent: FindGameIntent(),
                    phrases: ["Find the kuulaportti game in \(.applicationName)"],
                    shortTitle: "Find kuulaportti game", systemImageName: "magnifyingglass")
    }
}
