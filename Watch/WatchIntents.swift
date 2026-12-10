import Foundation
import AppIntents

// Shortcuts actions on the watch. Put one on the Action button (Ultra), a
// Smart Stack shortcut, or run it with Siri.

enum MarkerAppEnum: String, AppEnum, CaseIterable {
    case hit, kill, highlight, note

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Marker"
    static let caseDisplayRepresentations: [MarkerAppEnum: DisplayRepresentation] = [
        .hit: "Hit", .kill: "Kill", .highlight: "Highlight", .note: "Note",
    ]

    var marker: MarkerType { MarkerType(rawValue: rawValue) ?? .highlight }
}

enum WatchIntentError: Error, CustomLocalizedStringResourceConvertible {
    case notRecording
    var localizedStringResource: LocalizedStringResource { "Start an airsoft game in AVM Tracker first." }
}

/// (1.19.0) Round lengths Siri understands: "round timer 40 minutes".
enum RoundLengthAppEnum: Int, AppEnum, CaseIterable {
    case m5 = 5, m10 = 10, m15 = 15, m20 = 20, m25 = 25, m30 = 30, m35 = 35, m40 = 40, m45 = 45
    case m50 = 50, m60 = 60, m75 = 75, m90 = 90, m120 = 120

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Round length"
    static let caseDisplayRepresentations: [RoundLengthAppEnum: DisplayRepresentation] = [
        .m5: "5 minutes", .m10: "10 minutes", .m15: "15 minutes", .m20: "20 minutes", .m25: "25 minutes",
        .m30: "30 minutes", .m35: "35 minutes", .m40: "40 minutes", .m45: "45 minutes", .m50: "50 minutes",
        .m60: "60 minutes", .m75: "75 minutes", .m90: "90 minutes", .m120: "120 minutes",
    ]
}

/// (1.19.0) "Hey Siri, round timer 40 minutes in AVM Tracker" – starts the timer (and GAME ON if no round is going).
struct RoundTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Round Timer"
    static let description = IntentDescription("Starts a round timer. If no round is going, the round starts too (GAME ON). The watch buzzes at 5 and 1 minutes left, counts the last 10 seconds and buzzes three times at zero.")

    @Parameter(title: "Length", requestValueDialog: "How many minutes?")
    var length: RoundLengthAppEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = WorkoutManager.shared
        guard m.phase == .running || m.phase == .paused else { throw WatchIntentError.notRecording }
        m.setRoundTimer(minutes: length.rawValue, by: "siri")
        return .result(dialog: "Round \(m.roundNumber): \(length.rawValue) minutes")
    }
}

/// (1.19.0) "Hey Siri, time left in AVM Tracker"
struct TimeLeftIntent: AppIntent {
    static let title: LocalizedStringResource = "Round Time Left"
    static let description = IntentDescription("Says how much is left on the round timer.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = WorkoutManager.shared
        guard m.phase == .running || m.phase == .paused else { throw WatchIntentError.notRecording }
        guard let left = m.timerLeft() else { return .result(dialog: "No round timer is running.") }
        let s = Int(left.rounded(.up))
        if s <= 0 { return .result(dialog: "Time is up.") }
        let text = s >= 60 ? "\(s / 60) minutes \(s % 60) seconds left" : "\(s) seconds left"
        return .result(dialog: "\(text)")
    }
}

/// (1.19.0) "Hey Siri, stop round timer in AVM Tracker"
struct StopRoundTimerIntent: AppIntent {
    static let title: LocalizedStringResource = "Stop Round Timer"
    static let description = IntentDescription("Stops the round timer. The round goes on.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = WorkoutManager.shared
        guard m.phase == .running || m.phase == .paused else { throw WatchIntentError.notRecording }
        m.stopRoundTimer(by: "siri")
        return .result(dialog: "Round timer stopped")
    }
}

struct StartAirsoftIntent: AppIntent {
    static let title: LocalizedStringResource = "Start Airsoft"
    static let description = IntentDescription("Starts recording an airsoft game in AVM Tracker.")
    static let openAppWhenRun = true

    @MainActor
    func perform() async throws -> some IntentResult {
        let m = WorkoutManager.shared
        if m.phase == .idle || m.phase == .summary { m.start(.airsoft) }
        return .result()
    }
}

struct AddMarkerIntent: AppIntent {
    static let title: LocalizedStringResource = "Add Marker"
    static let description = IntentDescription("Adds a Hit, Kill, Highlight or Note marker to the running game.")

    @Parameter(title: "Marker", default: .highlight)
    var marker: MarkerAppEnum

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = WorkoutManager.shared
        guard m.phase == .running || m.phase == .paused else { throw WatchIntentError.notRecording }
        m.mark(marker.marker, by: "shortcut")
        return .result(dialog: "\(marker.marker.title)")
    }
}

struct ToggleRoundIntent: AppIntent {
    static let title: LocalizedStringResource = "Start or End Round"
    static let description = IntentDescription("Game on / Game over: starts the next round, or ends the running one.")

    @MainActor
    func perform() async throws -> some IntentResult & ProvidesDialog {
        let m = WorkoutManager.shared
        guard m.phase == .running || m.phase == .paused else { throw WatchIntentError.notRecording }
        m.toggleRound()
        let text = m.inRound ? "Game on – round \(m.roundNumber)" : "Game over"
        return .result(dialog: "\(text)")
    }
}

struct AVMWatchShortcuts: AppShortcutsProvider {
    static var appShortcuts: [AppShortcut] {
        AppShortcut(intent: StartAirsoftIntent(),
                    phrases: ["Start airsoft in \(.applicationName)", "Start \(.applicationName)"],
                    shortTitle: "Start Airsoft", systemImageName: "scope")
        AppShortcut(intent: AddMarkerIntent(),
                    phrases: ["Mark it in \(.applicationName)", "Add \(.applicationName) marker"],
                    shortTitle: "Add marker", systemImageName: "star.fill")
        AppShortcut(intent: ToggleRoundIntent(),
                    phrases: ["Round in \(.applicationName)", "Game on in \(.applicationName)", "Peli käy in \(.applicationName)"],
                    shortTitle: "Start/end round", systemImageName: "flag.checkered")
        AppShortcut(intent: RoundTimerIntent(),
                    phrases: ["Round timer \(\.$length) in \(.applicationName)",
                              "\(.applicationName) round timer \(\.$length)",
                              "Start \(.applicationName) timer \(\.$length)",
                              "Round timer in \(.applicationName)"],
                    shortTitle: "Round timer", systemImageName: "timer")
        AppShortcut(intent: TimeLeftIntent(),
                    phrases: ["Time left in \(.applicationName)", "How much time left in \(.applicationName)"],
                    shortTitle: "Time left", systemImageName: "hourglass")
        AppShortcut(intent: StopRoundTimerIntent(),
                    phrases: ["Stop round timer in \(.applicationName)", "Stop \(.applicationName) timer"],
                    shortTitle: "Stop timer", systemImageName: "timer.circle")
    }
}
