import Foundation

// Totals, averages and records over many sessions (from their summaries).

public struct StatsRecord: Identifiable, Equatable {
    public var id: String { title }
    public var title: String
    public var value: String
    public var sessionID: String
    public var sessionName: String
    public var date: Double
}

public struct PlaceStats: Identifiable, Equatable {
    public var id: String { name }
    public var name: String
    public var games: Int
    public var seconds: Double
    public var distance: Double
    public var hrAvg: Double?
    public var kills: Int
    public var hits: Int
}

public struct MonthStats: Identifiable, Equatable {
    public var id: Double { start }
    public var start: Double          // first day of the month, Unix time
    public var games: Int
    public var seconds: Double
    public var distance: Double
}

public struct GamePoint: Identifiable, Equatable {
    public var id: String
    public var date: Double
    public var hrAvg: Double?
    public var hrMax: Double?
    public var distance: Double
}

public struct AllStats: Equatable {
    public var games = 0
    public var totalSeconds = 0.0
    public var inGameSeconds = 0.0
    public var distance = 0.0
    public var kcal = 0.0
    public var rounds = 0
    public var kills = 0
    public var hits = 0
    public var highlights = 0
    public var wristShots = 0
    public var sprints = 0
    public var climb = 0.0
    public var zoneSeconds = Array(repeating: 0.0, count: 6)
    public var hrAvg: Double?          // weighted by game length
    public var avgMaxHR: Double?
    public var records: [StatsRecord] = []
    public var places: [PlaceStats] = []
    public var months: [MonthStats] = []
    public var points: [GamePoint] = []

    public var killsPerHit: Double? { hits > 0 ? Double(kills) / Double(hits) : nil }
    public var avgDuration: Double { games > 0 ? totalSeconds / Double(games) : 0 }
    public var avgDistance: Double { games > 0 ? distance / Double(games) : 0 }

    static func dist(_ s: SessionSummary) -> Double {
        s.distanceGPS > 0 ? s.distanceGPS : (s.distanceHealth ?? 0)
    }

    /// - Parameter names: display names by session id (your renames); the summary's name otherwise.
    public init(_ summaries: [SessionSummary], names: [String: String] = [:], timeZone: TimeZone = .current) {
        games = summaries.count
        guard !summaries.isEmpty else { return }
        func name(_ s: SessionSummary) -> String { names[s.id] ?? s.name }

        var hrWeighted = 0.0, hrWeight = 0.0, maxSum = 0.0, maxCount = 0.0
        for s in summaries {
            totalSeconds += s.duration
            inGameSeconds += s.inGameSeconds
            distance += Self.dist(s)
            kcal += s.kcal ?? 0
            rounds += s.rounds
            kills += s.markers["kill"] ?? 0
            hits += s.markers["hit"] ?? 0
            highlights += s.markers["highlight"] ?? 0
            wristShots += s.wristShotsInGame
            sprints += s.sprints
            climb += s.climb ?? 0
            for (i, z) in s.zoneSeconds.enumerated() where i < zoneSeconds.count { zoneSeconds[i] += z }
            if let a = s.hrAvg { hrWeighted += a * s.duration; hrWeight += s.duration }
            if let m = s.hrMax { maxSum += m; maxCount += 1 }
            points.append(GamePoint(id: s.id, date: s.start, hrAvg: s.hrAvg, hrMax: s.hrMax, distance: Self.dist(s)))
        }
        hrAvg = hrWeight > 0 ? hrWeighted / hrWeight : nil
        avgMaxHR = maxCount > 0 ? maxSum / maxCount : nil
        points.sort { $0.date < $1.date }

        // records
        func record(_ title: String, _ value: (SessionSummary) -> Double?, _ text: (Double) -> String) {
            guard let best = summaries.compactMap({ s in value(s).map { (s, $0) } }).filter({ $0.1 > 0 }).max(by: { $0.1 < $1.1 }) else { return }
            records.append(StatsRecord(title: title, value: text(best.1), sessionID: best.0.id, sessionName: name(best.0), date: best.0.start))
        }
        record("Highest heart rate", { $0.hrMax }) { "\(Int($0.rounded())) bpm" }
        record("Longest game", { $0.duration }) { Fmt.duration($0) }
        record("Most distance", { Self.dist($0) }) { Fmt.km($0) }
        record("Top speed", { $0.maxSpeed }) { String(format: "%.1f km/h", $0 * 3.6) }
        record("Most sprints", { Double($0.sprints) }) { "\(Int($0))" }
        record("Most climb", { $0.climb }) { String(format: "%.0f m", $0) }
        record("Most kills", { Double($0.markers["kill"] ?? 0) }) { "\(Int($0))" }
        record("Most rounds", { Double($0.rounds) }) { "\(Int($0))" }
        record("Most wrist shots", { Double($0.wristShotsInGame) }) { "\(Int($0))" }

        // fields
        var byPlace: [String: [SessionSummary]] = [:]
        for s in summaries { byPlace[s.place ?? "Unknown place", default: []].append(s) }
        places = byPlace.map { place, list in
            let w = list.compactMap { s in s.hrAvg.map { ($0 * s.duration, s.duration) } }
            let ws = w.reduce(0) { $0 + $1.1 }
            return PlaceStats(name: place, games: list.count, seconds: list.reduce(0) { $0 + $1.duration },
                              distance: list.reduce(0) { $0 + Self.dist($1) },
                              hrAvg: ws > 0 ? w.reduce(0) { $0 + $1.0 } / ws : nil,
                              kills: list.reduce(0) { $0 + ($1.markers["kill"] ?? 0) },
                              hits: list.reduce(0) { $0 + ($1.markers["hit"] ?? 0) })
        }
        .sorted { ($0.games, $0.seconds) > ($1.games, $1.seconds) }

        // months
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = timeZone
        var byMonth: [Double: MonthStats] = [:]
        for s in summaries {
            let d = Date(timeIntervalSince1970: s.start)
            let comps = cal.dateComponents([.year, .month], from: d)
            guard let first = cal.date(from: comps)?.timeIntervalSince1970 else { continue }
            var m = byMonth[first] ?? MonthStats(start: first, games: 0, seconds: 0, distance: 0)
            m.games += 1
            m.seconds += s.duration
            m.distance += Self.dist(s)
            byMonth[first] = m
        }
        months = byMonth.values.sorted { $0.start < $1.start }
    }
}
