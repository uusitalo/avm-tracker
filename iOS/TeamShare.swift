import Foundation
import CloudKit
import CoreLocation
import WatchConnectivity

/// (1.21.0) Team map. While a game is recording and Team map is on, the iPhone
/// puts your position in iCloud every few seconds under your team code, reads
/// your teammates' positions back and sends them to the watch, which draws them
/// on its Team page.
///
/// Uses the app's iCloud public database (record type `TeamPos`, one record
/// per player and team code). Only records from the last two minutes are
/// read, and your own record is deleted when the game ends.
final class TeamShare: ObservableObject {
    static let shared = TeamShare()

    enum Keys {
        static let on = "teamShareOn"
        static let code = "teamCode"
        static let name = "teamPlayerName"
        static let player = "teamPlayerID"
        static let viewers = "teamViewers"        // (1.23.0) also heart rate, shots, round and the game for AVM Live (Apple TV)
    }

    struct Mate: Identifiable {
        let id: String
        let name: String
        let side: String          // Team raw value: none, red, yellow, blue
        let lat: Double
        let lon: Double
        let heading: Double?
        let at: Date
    }

    @Published private(set) var mates: [Mate] = []

    /// (1.33.0) A teammate's call: "contact", "help" or "regroup", where they were when they sent it.
    struct Ping: Identifiable {
        let id: String            // record + time: each ping once
        let name: String
        let side: String
        let kind: String
        let lat: Double
        let lon: Double
        let at: Date
        /// (1.34.3) my own call: marked on the map (true) or sent where I am (false)
        var placed = false
    }
    /// (1.34.0) + "enemy" and "move" (Go here), usually marked on the iPhone's team map at any spot
    static let pingKinds = ["contact", "help", "regroup", "enemy", "move"]
    /// Pings are shown for 2 minutes.
    static let pingFresh: TimeInterval = 120
    @Published private(set) var pings: [Ping] = []
    private var clearPingNext = false
    /// (1.34.0) my calls, for the iPhone team map. (1.34.3) Two at a time: one marked on the map
    /// (Enemy, Go here…) and one where I am (Contact, Need help, Regroup) – a Contact no longer takes
    /// my Go here off the map. A new call replaces only the one of its own kind of place.
    @Published private(set) var sentPings: [Ping] = []
    /// (1.34.0) where I am, for the iPhone team map
    @Published private(set) var myLocation: CLLocationCoordinate2D?
    @Published private(set) var status = "Off"
    @Published private(set) var running = false

    static let recordType = "TeamPos"
    private static let interval: TimeInterval = 4
    private static let freshFor: TimeInterval = 120

    private lazy var db = CKContainer.default().publicCloudDatabase
    private var timer: Timer?
    private var last: CLLocation?
    private var heading: Double?
    private(set) var side = Team.none.rawValue
    private var saving = false
    private var fetching = false
    private var savedOnce = false
    private var logged: [String: Date] = [:]
    private var game: (name: String, place: String, url: String)?     // (1.23.0) the kuulaportti game here now
    private var gameChecked: Date?      // (1.22.0) newest position already in the log, per teammate

    var isOn: Bool { UserDefaults.standard.bool(forKey: Keys.on) }

    /// Lower-case, no spaces: "Conmando 6mm" and "conmando6mm" are the same team.
    static func clean(_ s: String) -> String {
        s.lowercased().filter { $0.isLetter || $0.isNumber || $0 == "-" }
    }
    var code: String { Self.clean(UserDefaults.standard.string(forKey: Keys.code) ?? "") }
    var myName: String {
        let n = (UserDefaults.standard.string(forKey: Keys.name) ?? "").trimmingCharacters(in: .whitespaces)
        return n.isEmpty ? "Player" : String(n.prefix(20))
    }
    private var playerID: String {
        if let p = UserDefaults.standard.string(forKey: Keys.player) { return p }
        let p = UUID().uuidString.lowercased()
        UserDefaults.standard.set(p, forKey: Keys.player)
        return p
    }
    private var recordID: CKRecord.ID { CKRecord.ID(recordName: "\(code)_\(playerID)") }

    // MARK: Start / stop (with the iPhone recording)

    func start() {
        DispatchQueue.main.async {
            guard self.isOn, !self.code.isEmpty, self.timer == nil else {
                if !self.isOn { self.status = "Off" } else if self.code.isEmpty { self.status = "Set a team code" }
                return
            }
            self.running = true
            self.savedOnce = false
            self.logged = [:]
            self.status = "Starting…"
            self.timer = Timer.scheduledTimer(withTimeInterval: Self.interval, repeats: true) { [weak self] _ in self?.tick() }
            self.timer?.tolerance = 0.5
            self.tick()
        }
    }

    func stop() {
        DispatchQueue.main.async {
            let wasRunning = self.timer != nil
            self.timer?.invalidate()
            self.timer = nil
            self.running = false
            self.mates = []
            self.pings = []
            self.sentPings = []
            self.status = self.isOn ? "Waiting for a game" : "Off"
            self.sendToWatch(off: true)
            // take my position off the map
            if wasRunning, !self.code.isEmpty {
                self.db.delete(withRecordID: self.recordID) { _, _ in }
            }
        }
    }

    /// The Settings switch or code changed in the middle of a game.
    func settingsChanged() {
        DispatchQueue.main.async {
            if self.timer != nil { self.stop() }
            if PhoneRecorder.shared.isRecording { self.start() }
            else { self.status = self.isOn ? (self.code.isEmpty ? "Set a team code" : "Waiting for a game") : "Off" }
        }
    }

    // MARK: Inputs

    func update(location l: CLLocation) {
        guard l.horizontalAccuracy >= 0, l.horizontalAccuracy < 60 else { return }
        DispatchQueue.main.async { self.last = l; self.myLocation = l.coordinate }
    }
    func update(heading h: Double) { DispatchQueue.main.async { self.heading = h } }
    /// (1.34.0) take my call off the map. (1.34.3) one of them, by id
    func clearPing(_ id: String) {
        DispatchQueue.main.async {
            guard self.sentPings.contains(where: { $0.id == id }) else { return }
            self.sentPings.removeAll { $0.id == id }
            if self.freshSent.isEmpty { self.clearPingNext = true }
            self.saving = false
            self.save()
        }
    }
    func update(side s: String) { DispatchQueue.main.async { if Team(rawValue: s) != nil { self.side = s } } }

    // MARK: Pings (1.33.0)

    /// (1.34.3) my calls that are still on the map, newest first
    var freshSent: [Ping] { sentPings.filter { Date().timeIntervalSince($0.at) < Self.pingFresh } }

    /// Sends a call to the team: "contact", "help" or "regroup", at my position now. From the watch or the iPhone game.
    /// (1.34.0) `at`: a spot marked on the iPhone's team map ("enemy here", "go here") instead of my position.
    func ping(_ kind: String, at spot: CLLocationCoordinate2D? = nil) {
        DispatchQueue.main.async {
            guard Self.pingKinds.contains(kind), self.timer != nil else { return }
            guard let c = spot ?? self.last?.coordinate else { return }
            let now = Date()
            let placed = spot != nil
            self.sentPings.removeAll { $0.placed == placed || now.timeIntervalSince($0.at) >= Self.pingFresh }
            self.sentPings.insert(Ping(id: "me@\(Int(now.timeIntervalSince1970))@\(kind)", name: self.myName, side: self.side,
                                       kind: kind, lat: c.latitude, lon: c.longitude, at: now, placed: placed), at: 0)
            self.saving = false          // don't wait for the next 4-second turn
            self.save()
        }
    }

    // MARK: Loop

    private func tick() {
        save()
        fetch()
    }

    private func save() {
        guard let l = last, !saving else { return }
        saving = true
        let r = CKRecord(recordType: Self.recordType, recordID: recordID)
        r["team"] = code as CKRecordValue
        r["name"] = myName as CKRecordValue
        r["side"] = side as CKRecordValue
        r["lat"] = l.coordinate.latitude as CKRecordValue
        r["lon"] = l.coordinate.longitude as CKRecordValue
        if let h = heading { r["hdg"] = h as CKRecordValue }
        r["at"] = Date() as CKRecordValue
        // (1.23.0) for viewers on AVM Live (Apple TV): heart rate, shots, hits, kills, round and the game – only when allowed
        let live = LiveSession.shared
        let fresh = live.bpmTime.map { Date().timeIntervalSince($0) < 60 } ?? false
        if UserDefaults.standard.bool(forKey: Keys.viewers) {
            r["hr"] = (fresh ? live.bpm : -1) as CKRecordValue
            r["maxhr"] = live.maxHR as CKRecordValue
            r["shots"] = Double(live.shots) as CKRecordValue
            r["hits"] = Double(live.markers["hit"] ?? 0) as CKRecordValue
            r["kills"] = Double(live.markers["kill"] ?? 0) as CKRecordValue
            r["round"] = Double(live.round) as CKRecordValue
            r["inround"] = (live.inRound ? 1.0 : 0.0) as CKRecordValue
            r["event"] = (game?.name ?? "") as CKRecordValue
            r["place"] = (game?.place ?? "") as CKRecordValue
            r["url"] = (game?.url ?? "") as CKRecordValue
            // (1.28.0) the watch's battery for AVM Live; left out after iCloud refused it (older iCloud setup), tried again next day
            let noBattUntil = UserDefaults.standard.double(forKey: "teamNoBattUntil")
            if Date().timeIntervalSince1970 > noBattUntil, fresh, let b = live.watchBattery {
                r["batt"] = (b * 100).rounded() as CKRecordValue
            }
        }   // (off: the extra fields are left out altogether, so Team map works even where iCloud does not know them yet)
        // (1.33.0) my ping, sent with every save for 2 minutes so teammates who look a bit later still get it
        let noPingUntil = UserDefaults.standard.double(forKey: "teamNoPingUntil")
        let mine = freshSent
        if let p = mine.first, Date().timeIntervalSince1970 > noPingUntil {
            // (1.34.3) the newest call in the ping fields; the other one on a second line of "ping":
            // "kind,time,lat,lon" (no new iCloud fields needed)
            r["ping"] = ([p.kind] + mine.dropFirst().map {
                "\($0.kind),\($0.at.timeIntervalSince1970),\(String(format: "%.6f", $0.lat)),\(String(format: "%.6f", $0.lon))"
            }).joined(separator: "\n") as CKRecordValue
            r["pingAt"] = p.at as CKRecordValue
            r["pingLat"] = p.lat as CKRecordValue
            r["pingLon"] = p.lon as CKRecordValue
        } else if clearPingNext, Date().timeIntervalSince1970 > noPingUntil {
            r["ping"] = "" as CKRecordValue          // (1.34.0) taken off the map: an empty call is ignored
            clearPingNext = false
        }
        checkGame(near: l)
        let op = CKModifyRecordsOperation(recordsToSave: [r], recordIDsToDelete: nil)
        op.savePolicy = .allKeys               // one record per player: overwrite it
        op.qualityOfService = .userInitiated
        op.modifyRecordsResultBlock = { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.saving = false
                switch result {
                case .success: self.savedOnce = true
                case .failure(let e):
                    self.status = Self.describe(e)
                    if r["batt"] != nil, "\(e)".lowercased().contains("batt") {
                        UserDefaults.standard.set(Date().timeIntervalSince1970 + 86400, forKey: "teamNoBattUntil")
                    }
                    // (1.33.0) iCloud does not know the ping fields yet (schema not deployed): positions go on without
                    // pings, tried again the next day
                    if r["ping"] != nil, "\(e)".lowercased().contains("ping") {
                        UserDefaults.standard.set(Date().timeIntervalSince1970 + 86400, forKey: "teamNoPingUntil")
                        self.status = "Pings need the iCloud update – positions still shared"
                    }
                }
            }
        }
        db.add(op)
    }

    private func fetch() {
        guard !fetching, !code.isEmpty else { return }
        fetching = true
        let since = Date().addingTimeInterval(-Self.freshFor) as NSDate
        let q = CKQuery(recordType: Self.recordType, predicate: NSPredicate(format: "team == %@ AND at > %@", code, since))
        let me = playerID
        db.fetch(withQuery: q, inZoneWith: nil, desiredKeys: nil, resultsLimit: 60) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                self.fetching = false
                guard self.timer != nil else { return }
                switch result {
                case .success(let page):
                    let list: [Mate] = page.matchResults.compactMap { id, r in
                        guard !id.recordName.hasSuffix("_\(me)"), let rec = try? r.get(),
                              let lat = rec["lat"] as? Double, let lon = rec["lon"] as? Double,
                              let at = rec["at"] as? Date else { return nil }
                        return Mate(id: id.recordName, name: (rec["name"] as? String) ?? "?",
                                    side: (rec["side"] as? String) ?? "none", lat: lat, lon: lon,
                                    heading: rec["hdg"] as? Double, at: at)
                    }
                    self.mates = list.sorted { $0.name < $1.name }
                    // (1.33.0) teammates' pings from the last 2 minutes
                    let now = Date()
                    self.pings = page.matchResults.flatMap { id, r -> [Ping] in
                        guard !id.recordName.hasSuffix("_\(me)"), let rec = try? r.get(),
                              let text = rec["ping"] as? String else { return [] }
                        let name = (rec["name"] as? String) ?? "?", side = (rec["side"] as? String) ?? "none"
                        var out: [Ping] = []
                        let lines = text.split(separator: "\n").map(String.init)
                        // first line: the kind, with pingAt / pingLat / pingLon
                        if let kind = lines.first, Self.pingKinds.contains(kind),
                           let at = rec["pingAt"] as? Date, let lat = rec["pingLat"] as? Double, let lon = rec["pingLon"] as? Double {
                            out.append(Ping(id: "\(id.recordName)@\(Int(at.timeIntervalSince1970))@\(kind)", name: name, side: side,
                                            kind: kind, lat: lat, lon: lon, at: at))
                        }
                        // (1.34.3) a second call: "kind,time,lat,lon"
                        for l in lines.dropFirst() {
                            let f = l.split(separator: ",").map(String.init)
                            guard f.count == 4, Self.pingKinds.contains(f[0]), let t = Double(f[1]),
                                  let lat = Double(f[2]), let lon = Double(f[3]) else { continue }
                            let at = Date(timeIntervalSince1970: t)
                            out.append(Ping(id: "\(id.recordName)@\(Int(t))@\(f[0])", name: name, side: side,
                                            kind: f[0], lat: lat, lon: lon, at: at))
                        }
                        return out.filter { now.timeIntervalSince($0.at) < Self.pingFresh }
                    }.sorted { $0.at > $1.at }
                    // (1.22.0) teammates' paths go into this game's log for the video editor
                    for m in list where (self.logged[m.id] ?? .distantPast) < m.at {
                        self.logged[m.id] = m.at
                        PhoneRecorder.shared.logTeammate(id: String(m.id.split(separator: "_").last ?? "").prefix(8).description,
                                                         name: m.name, side: m.side, lat: m.lat, lon: m.lon,
                                                         heading: m.heading, at: m.at)
                    }
                    if self.savedOnce || self.last == nil {
                        self.status = self.last == nil ? "Waiting for GPS" : "Sharing · \(list.count) teammate\(list.count == 1 ? "" : "s")"
                    }
                    self.sendToWatch()
                case .failure(let e):
                    self.status = Self.describe(e)
                }
            }
        }
    }

    /// (1.23.0) Which kuulaportti.fi game is on here now (checked every 10 minutes, from the cached event list).
    private func checkGame(near l: CLLocation) {
        guard UserDefaults.standard.bool(forKey: Keys.viewers) else { return }
        if let c = gameChecked, Date().timeIntervalSince(c) < 600 { return }
        gameChecked = Date()
        Task {
            guard let list = try? await KuulaportiService.shared.events().events else { return }
            let now = Date().timeIntervalSince1970
            let here = list.filter { !$0.cancelled && $0.start - 3 * 3600 <= now && now <= $0.end + 3600 }
                .compactMap { e -> (KPEvent, Double)? in
                    guard let lat = e.lat, let lon = e.lon else { return nil }
                    let d = l.distance(from: CLLocation(latitude: lat, longitude: lon))
                    return d < 5000 ? (e, d) : nil
                }
                .min { $0.1 < $1.1 }?.0
            await MainActor.run {
                self.game = here.map { (name: $0.name, place: $0.location, url: $0.url) }
            }
        }
    }

    // MARK: To the watch

    /// Positions relative to me (metres east, metres north), so the watch only draws.
    private func sendToWatch(off: Bool = false) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        var m: [String: Any] = ["mates": [] as [[Any]], "teamT": Date().timeIntervalSince1970]
        if off { m["teamOff"] = true }
        if !off, let me = last {
            let now = Date()
            m["mates"] = mates.map { mate -> [Any] in
                let d = Self.offset(from: me.coordinate, to: CLLocationCoordinate2D(latitude: mate.lat, longitude: mate.lon))
                // (1.21.1) also the real position, for the watch's Map page
                return [mate.name, mate.side, (d.east * 10).rounded() / 10, (d.north * 10).rounded() / 10,
                        now.timeIntervalSince(mate.at).rounded(), mate.heading ?? -1, mate.lat, mate.lon]
            }
            if let h = heading { m["hdg"] = h }
            m["code"] = code
            // (1.33.0) pings: who, what, where (relative to me, like the teammates), how old, and an id to buzz once
            m["pings"] = pings.map { p -> [Any] in
                let d = Self.offset(from: me.coordinate, to: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))
                return [p.name, p.side, p.kind, (d.east * 10).rounded() / 10, (d.north * 10).rounded() / 10,
                        now.timeIntervalSince(p.at).rounded(), p.id, p.lat, p.lon]     // (1.34.0) + where, for the Map page
            }
        }
        WCSession.default.sendMessage(m, replyHandler: nil, errorHandler: nil)
    }

    static func offset(from a: CLLocationCoordinate2D, to b: CLLocationCoordinate2D) -> (east: Double, north: Double) {
        let r = 6_371_000.0
        let north = (b.latitude - a.latitude) * .pi / 180 * r
        let east = (b.longitude - a.longitude) * .pi / 180 * r * cos(a.latitude * .pi / 180)
        return (east, north)
    }

    private static func describe(_ e: Error) -> String {
        guard let ck = e as? CKError else { return "Error: \(e.localizedDescription)" }
        switch ck.code {
        case .notAuthenticated: return "Sign in to iCloud on this iPhone"
        case .networkUnavailable, .networkFailure: return "No network – retrying"
        case .requestRateLimited, .zoneBusy, .serviceUnavailable: return "iCloud busy – retrying"
        case .quotaExceeded: return "iCloud full"
        default: return "iCloud: \(ck.localizedDescription)"
        }
    }
}
