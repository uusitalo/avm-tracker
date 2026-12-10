import Foundation
import Combine
import CoreLocation

/// (1.6.0) The game the watch is recording now, as the watch streams it while this app is open.
final class LiveSession: ObservableObject {
    static let shared = LiveSession()

    struct Point: Identifiable, Equatable {
        var id: Double { t }
        var t: Double
        var bpm: Double
    }

    @Published private(set) var id: String?
    @Published private(set) var name = ""
    @Published private(set) var activity = "airsoft"
    @Published private(set) var start: Date?
    @Published private(set) var updated: Date?
    @Published private(set) var paused = false
    @Published private(set) var ended = false
    @Published private(set) var bpm: Double = 0
    @Published private(set) var bpmTime: Date?
    @Published private(set) var maxHR: Double = 190
    @Published private(set) var kcal: Double = 0
    @Published private(set) var distance: Double = 0
    @Published private(set) var inRound = false
    @Published private(set) var round = 0
    @Published private(set) var roundStart: Date?
    @Published private(set) var shots = 0
    @Published private(set) var roundShots = 0
    @Published private(set) var markers: [String: Int] = [:]
    @Published private(set) var lastMarker: String?
    @Published private(set) var gpsAccuracy: Double?
    @Published private(set) var lastFix: Date?
    @Published private(set) var heartRate: [Point] = []
    @Published private(set) var watchBattery: Double?      // (1.28.0) 0…1
    @Published private(set) var watchCharging = false
    @Published private(set) var route: [CLLocationCoordinate2D] = []
    private var routeTimes: [Double] = []
    /// (1.34.5) how often the watch sends: 2 s, or 30 s with the watch's battery saver
    @Published private(set) var every: Double = 2

    /// Something came from the watch in the last 20 s.
    func isLive(at now: Date = Date()) -> Bool {
        guard let u = updated, !ended else { return false }
        return now.timeIntervalSince(u) < max(20, every + 15)
    }

    /// A game has been seen (also after the watch stopped sending), and it isn't over.
    var hasGame: Bool { id != nil && !ended }

    func receive(_ p: [String: Any]) {
        let t = (p["t"] as? Double) ?? Date().timeIntervalSince1970
        if p["ended"] as? Bool == true {
            if let i = p["id"] as? String, let id, i != id { return }
            ended = true
            updated = Date(timeIntervalSince1970: t)
            GameLiveActivity.shared.update(from: self)        // (1.33.0)
            return
        }
        let newID = p["id"] as? String
        if newID != id {
            // a new game: start clean
            id = newID
            heartRate = []
            route = []
            routeTimes = []
            ended = false
        }
        ended = false
        updated = Date()
        name = (p["name"] as? String) ?? name
        activity = (p["activity"] as? String) ?? activity
        paused = (p["paused"] as? Bool) ?? false
        every = (p["every"] as? Double) ?? 2
        if let s = p["start"] as? Double { start = Date(timeIntervalSince1970: s) }
        bpm = (p["bpm"] as? Double) ?? bpm
        if let b = p["bpmT"] as? Double { bpmTime = Date(timeIntervalSince1970: b) }
        if let m = p["maxHR"] as? Double, m > 0 { maxHR = m }
        kcal = (p["kcal"] as? Double) ?? kcal
        if let b = p["batt"] as? Double { watchBattery = b >= 0 ? b : nil }      // (1.28.0)
        watchCharging = (p["charging"] as? Bool) ?? false
        distance = (p["dist"] as? Double) ?? distance
        inRound = (p["inRound"] as? Bool) ?? false
        round = (p["round"] as? Int) ?? round
        roundStart = (p["roundStart"] as? Double).map { Date(timeIntervalSince1970: $0) }
        shots = (p["shots"] as? Int) ?? shots
        roundShots = (p["roundShots"] as? Int) ?? roundShots
        markers = (p["markers"] as? [String: Int]) ?? markers
        lastMarker = p["lastMarker"] as? String
        gpsAccuracy = p["gpsAcc"] as? Double
        lastFix = (p["fixT"] as? Double).map { Date(timeIntervalSince1970: $0) }

        // heart-rate points: merged by time, the last 15 minutes kept
        if let ts = p["hrT"] as? [Double], let vs = p["hrV"] as? [Double], ts.count == vs.count, !ts.isEmpty {
            var byT: [Double: Double] = [:]
            for x in heartRate { byT[x.t] = x.bpm }
            for (a, b) in zip(ts, vs) { byT[a] = b }
            let cut = t - 15 * 60
            heartRate = byT.filter { $0.key >= cut }.map { Point(t: $0.key, bpm: $0.value) }.sorted { $0.t < $1.t }
        }
        // route: new points after the last one we have (all of it on a full update)
        if let la = p["fixLat"] as? [Double], let lo = p["fixLon"] as? [Double], let ft = p["fixTs"] as? [Double],
           la.count == lo.count, la.count == ft.count, !la.isEmpty {
            let full = (p["full"] as? Bool) ?? false
            if full && ft.count >= routeTimes.count {
                route = zip(la, lo).map { CLLocationCoordinate2D(latitude: $0, longitude: $1) }
                routeTimes = ft
            } else {
                let last = routeTimes.last ?? 0
                for i in ft.indices where ft[i] > last {
                    route.append(CLLocationCoordinate2D(latitude: la[i], longitude: lo[i]))
                    routeTimes.append(ft[i])
                }
            }
        }
        GameLiveActivity.shared.update(from: self)            // (1.33.0) lock screen / Dynamic Island
    }

    var zone: Int { HRZones.zone(bpm: bpm, maxHR: maxHR) }
    var minHR: Double? { heartRate.map(\.bpm).min() }
    var topHR: Double? { heartRate.map(\.bpm).max() }
    var avgHR: Double? { heartRate.isEmpty ? nil : heartRate.map(\.bpm).reduce(0, +) / Double(heartRate.count) }
}
