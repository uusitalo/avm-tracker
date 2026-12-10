import Foundation
import CloudKit
import CoreLocation

/// (1.23.0) AVM Live on Apple TV: follows one team code. Every 4 seconds it reads the
/// players' positions from iCloud (the same records the iPhones write for Team map),
/// and keeps each player's way of the last 10 minutes for the map.
/// Heart rate, shots, hits, kills, round and the game come only from players who
/// switched on "Show me on AVM Live" in the iPhone app.
@MainActor
final class LiveStore: ObservableObject {
    static let codeKey = "liveTeamCode"

    struct Player: Identifiable, Equatable {
        let id: String
        var name: String
        var side: String
        var lat: Double
        var lon: Double
        var heading: Double?
        var at: Date
        var hr: Double?
        var maxHR: Double?
        var shots: Int?
        var hits: Int?
        var kills: Int?
        var round: Int?
        var inRound: Bool?
        var event: String?
        var place: String?
        var battery: Int?          // (1.28.0) the watch's battery, %
        var coordinate: CLLocationCoordinate2D { CLLocationCoordinate2D(latitude: lat, longitude: lon) }
        var sharesStats: Bool { hr != nil || shots != nil }
    }

    @Published var code: String = UserDefaults.standard.string(forKey: LiveStore.codeKey) ?? ""
    @Published private(set) var players: [Player] = []
    @Published private(set) var trails: [String: [CLLocationCoordinate2D]] = [:]
    @Published private(set) var status = ""
    @Published private(set) var updated: Date?

    private var history: [String: [(t: Date, c: CLLocationCoordinate2D)]] = [:]
    private var timer: Timer?
    private var busy = false
    private lazy var db = CKContainer.default().publicCloudDatabase

    /// Same cleaning as the iPhone app: "Conmando 6mm" and "conmando6mm" are the same team.
    static func clean(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" } }

    func follow(_ newCode: String) {
        let c = Self.clean(newCode)
        code = c
        UserDefaults.standard.set(c, forKey: Self.codeKey)
        players = []
        trails = [:]
        history = [:]
        updated = nil
        start()
    }

    func start() {
        timer?.invalidate()
        guard !code.isEmpty else { status = "Enter the team code"; return }
        status = "Looking for players…"
        timer = Timer.scheduledTimer(withTimeInterval: 4, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.poll() }
        }
        poll()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func poll() {
        guard !busy, !code.isEmpty else { return }
        busy = true
        let since = Date().addingTimeInterval(-120) as NSDate
        let q = CKQuery(recordType: "TeamPos", predicate: NSPredicate(format: "team == %@ AND at > %@", code, since))
        let asked = code
        db.fetch(withQuery: q, inZoneWith: nil, desiredKeys: nil, resultsLimit: 100) { [weak self] result in
            Task { @MainActor in
                guard let self else { return }
                self.busy = false
                guard asked == self.code else { return }
                switch result {
                case .success(let page):
                    let list: [Player] = page.matchResults.compactMap { id, r in
                        guard let rec = try? r.get(), let lat = rec["lat"] as? Double, let lon = rec["lon"] as? Double,
                              let at = rec["at"] as? Date else { return nil }
                        func num(_ k: String) -> Double? { (rec[k] as? NSNumber)?.doubleValue }
                        let hr = num("hr").flatMap { $0 > 0 ? $0 : nil }
                        let event = (rec["event"] as? String).flatMap { $0.isEmpty ? nil : $0 }
                        return Player(id: id.recordName, name: (rec["name"] as? String) ?? "?", side: (rec["side"] as? String) ?? "none",
                                      lat: lat, lon: lon, heading: num("hdg"), at: at,
                                      hr: hr, maxHR: num("maxhr"),
                                      shots: num("shots").map { Int($0) }, hits: num("hits").map { Int($0) },
                                      kills: num("kills").map { Int($0) }, round: num("round").map { Int($0) },
                                      inRound: num("inround").map { $0 > 0.5 },
                                      event: event, place: (rec["place"] as? String).flatMap { $0.isEmpty ? nil : $0 },
                                      battery: num("batt").map { Int($0) })
                    }
                    self.take(list)
                case .failure(let e):
                    self.status = (e as? CKError)?.code == .networkUnavailable ? "No network – retrying" : "iCloud: \(e.localizedDescription)"
                }
            }
        }
    }

    private func take(_ list: [Player]) {
        let now = Date()
        for p in list {
            var h = history[p.id] ?? []
            if h.last?.t != p.at { h.append((p.at, p.coordinate)) }
            h.removeAll { now.timeIntervalSince($0.t) > 600 }
            history[p.id] = h
        }
        // players gone for over 2 minutes drop off; their trail goes with them
        let ids = Set(list.map(\.id))
        history = history.filter { ids.contains($0.key) }
        trails = history.mapValues { $0.map(\.c) }
        players = list.sorted { $0.name.lowercased() < $1.name.lowercased() }
        updated = now
        status = list.isEmpty ? "No one is sharing with this code right now" : "\(list.count) player\(list.count == 1 ? "" : "s") live"
    }

    /// The game most players are at (from kuulaportti.fi).
    var game: (name: String, place: String?)? {
        let named = players.compactMap { p in p.event.map { ($0, p.place) } }
        guard !named.isEmpty else { return nil }
        let counts = Dictionary(grouping: named, by: { $0.0 })
        guard let best = counts.max(by: { $0.value.count < $1.value.count }) else { return nil }
        return (best.key, best.value.first?.1 ?? nil)
    }
}
