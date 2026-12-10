import Foundation

/// What the widgets show, shared between each app and its widgets through the
/// App Group (the watch and the iPhone each keep their own copy).
public struct WidgetSnapshot: Codable, Equatable {
    public static let appGroup = "group.fi.osku.avmtracker"
    static let key = "widgetSnapshot"

    public struct Game: Codable, Equatable {
        public var id: String
        public var name: String
        public var start: Double
        public var duration: Double
        public var hrAvg: Double?
        public var hrMax: Double?
        public var distance: Double
        public var kcal: Double?
        public var rounds: Int
        public var markers: Int
        public var shots: Int

        public init(id: String, name: String, start: Double, duration: Double, hrAvg: Double?, hrMax: Double?,
                    distance: Double, kcal: Double?, rounds: Int, markers: Int, shots: Int) {
            self.id = id; self.name = name; self.start = start; self.duration = duration
            self.hrAvg = hrAvg; self.hrMax = hrMax; self.distance = distance; self.kcal = kcal
            self.rounds = rounds; self.markers = markers; self.shots = shots
        }

        public init(_ s: SessionSummary, name: String? = nil) {
            self.init(id: s.id, name: name ?? s.name, start: s.start, duration: s.duration, hrAvg: s.hrAvg, hrMax: s.hrMax,
                      distance: s.distanceHealth ?? s.distanceGPS, kcal: s.kcal, rounds: s.rounds,
                      markers: s.markers.values.reduce(0, +), shots: s.wristShotsInGame)
        }
    }

    public var last: Game?
    // iPhone compass
    public var compassOn = false
    public var compassSince: Double?
    // watch recording
    public var recording = false
    public var recordingStart: Double?
    public var recordingName: String?
    public var inRound = false
    public var roundNumber = 0
    public var roundStart: Double?
    public var updated: Double = 0

    public init() {}

    static var defaults: UserDefaults? { UserDefaults(suiteName: appGroup) }

    public static func load() -> WidgetSnapshot {
        guard let data = defaults?.data(forKey: key),
              let s = try? JSONDecoder().decode(WidgetSnapshot.self, from: data) else { return WidgetSnapshot() }
        return s
    }

    /// Changes the stored snapshot. Returns true if anything changed.
    @discardableResult
    public static func update(_ change: (inout WidgetSnapshot) -> Void) -> Bool {
        var s = load()
        let before = s
        change(&s)
        guard s != before else { return false }
        s.updated = Date().timeIntervalSince1970
        if let data = try? JSONEncoder().encode(s) { defaults?.set(data, forKey: key) }
        return true
    }

    public static var sample: WidgetSnapshot {
        var s = WidgetSnapshot()
        s.last = Game(id: "sample", name: "Häämäki – Häämäen lauantaipelit", start: Date().timeIntervalSince1970 - 86400,
                      duration: 3 * 3600 + 1200, hrAvg: 128, hrMax: 176, distance: 6400, kcal: 980, rounds: 6, markers: 9, shots: 140)
        return s
    }
}
