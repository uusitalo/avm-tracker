import Foundation

// kuulaportti.fi games: finds the game a session was played at, from where
// (GPS) and when it was recorded, using the site's public event list – the
// same JSON its own pages and AVM Swift use. Foundation only.

public struct KPFaction: Codable, Equatable {
    public var key: String
    public var name: String
    public var color: String      // "#337ab7" or ""
}

public struct KPEvent: Codable, Equatable, Identifiable {
    public var id: Int
    public var name: String
    public var location: String
    public var locationID: Int?
    public var organizer: String
    public var address: String
    public var start: Double      // Unix time
    public var end: Double
    public var lat: Double?
    public var lon: Double?
    public var factions: [KPFaction]

    public var url: String { "https://kuulaportti.fi/index.php?page=event&id=\(id)" }

    public var cancelled: Bool {
        let n = name.uppercased()
        return n.contains("PERUTTU") || n.contains("CANCELLED") || n.contains("CANCELED")
    }
}

public struct KPParticipant: Equatable {
    public var username: String
    public var faction: String
    public var color: String
    public var team: String
}

public struct KPMatch: Equatable {
    public var event: KPEvent
    public var km: Double
    public var overlap: Double     // seconds the session and the game overlap
    public var score: Double
}

public enum Kuulaportti {
    public static let eventsURL = URL(string: "https://kuulaportti.fi/ajax.php?request=events&type=&subtype=&id=")!

    public static func participantsURL(_ id: Int) -> URL {
        URL(string: "https://kuulaportti.fi/ajax.php?request=event_participants&id=\(id)")!
    }

    static func str(_ v: Any?) -> String {
        if let s = v as? String { return s.trimmingCharacters(in: .whitespacesAndNewlines) }
        if let n = v as? NSNumber { return n.stringValue }
        if let i = v as? Int { return String(i) }
        if let d = v as? Double { return String(d) }
        return ""
    }

    static func num(_ v: Any?) -> Double? {
        if let d = v as? Double { return d }
        if let i = v as? Int { return Double(i) }
        if let n = v as? NSNumber { return n.doubleValue }
        if let s = v as? String { return Double(s.trimmingCharacters(in: .whitespaces)) }
        return nil
    }

    /// The events list (`{"data": [...]}`).
    public static func parseEvents(_ data: Data) -> [KPEvent] {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = j["data"] as? [[String: Any]] else { return [] }
        return list.compactMap { e in
            guard let idD = num(e["id"]), let start = num(e["event_start"]) else { return nil }
            var factions: [KPFaction] = []
            if let players = e["players"] as? [String: Any] {
                for k in players.keys.sorted() {
                    guard let p = players[k] as? [String: Any] else { continue }
                    let c = str(p["color"]).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
                    factions.append(KPFaction(key: k, name: str(p["name"]), color: c.count == 6 ? "#" + c.lowercased() : ""))
                }
            }
            let end = num(e["event_end"]) ?? start + 6 * 3600
            var lat = num(e["lat"]), lon = num(e["lng"])
            if lat == 0 && lon == 0 { lat = nil; lon = nil }
            return KPEvent(id: Int(idD), name: str(e["name"]), location: str(e["location_name"]),
                           locationID: num(e["location_id"]).map { Int($0) }, organizer: str(e["team_name"]),
                           address: str(e["address"]), start: start, end: max(end, start),
                           lat: lat, lon: lon, factions: factions)
        }
    }

    public static func parseParticipants(_ data: Data) -> [KPParticipant] {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = j["data"] as? [[String: Any]] else { return [] }
        return list.map { p in
            let c = str(p["faction_color"]).trimmingCharacters(in: CharacterSet(charactersIn: "#"))
            return KPParticipant(username: str(p["username"]), faction: str(p["faction"]),
                                 color: c.count == 6 ? "#" + c.lowercased() : "", team: str(p["team_name"]))
        }
    }

    /// Where the session was played: the median of its good GPS fixes.
    public static func sessionPoint(_ s: Session) -> (lat: Double, lon: Double)? {
        var good = (s.locations + s.phoneLocations).filter { $0.ha >= 0 && $0.ha <= 50 }
        // indoors: the rough fixes from the door / car park are better than none
        if good.isEmpty { good = (s.locations + s.phoneLocations).filter { $0.ha >= 0 && $0.ha <= 250 } }
        guard !good.isEmpty else { return nil }
        let lats = good.map(\.lat).sorted(), lons = good.map(\.lon).sorted()
        return (lats[lats.count / 2], lons[lons.count / 2])
    }

    /// Games that fit the session, best first: not cancelled, within `maxKm` of
    /// where you were, and overlapping the time you recorded (±2 h for
    /// briefings, arriving early and staying late).
    public static func candidates(for s: Session, events: [KPEvent], maxKm: Double = 2) -> [KPMatch] {
        guard let p = sessionPoint(s) else { return [] }
        let a = s.startTime, b = max(s.endTime, s.startTime + 60)
        var out: [KPMatch] = []
        for e in events where !e.cancelled {
            guard let lat = e.lat, let lon = e.lon else { continue }
            let overlap = min(b, e.end + 2 * 3600) - max(a, e.start - 2 * 3600)
            guard overlap > 0 else { continue }
            let km = Geo.distance(p.lat, p.lon, lat, lon) / 1000
            guard km <= maxKm else { continue }
            let frac = overlap / max(60, b - a)
            out.append(KPMatch(event: e, km: km, overlap: overlap, score: min(1, frac) * 2 - km / maxKm))
        }
        return out.sorted { $0.score > $1.score }
    }

    /// The nearest kuulaportti field (any game ever played there), for days
    /// with no listed game.
    public static func nearestPlace(for s: Session, events: [KPEvent], maxKm: Double = 1.5) -> (name: String, km: Double)? {
        guard let p = sessionPoint(s) else { return nil }
        var best: (String, Double)?
        var seen = Set<String>()
        for e in events {
            guard let lat = e.lat, let lon = e.lon, !e.location.isEmpty else { continue }
            let key = "\(e.locationID ?? -1)|\(e.location)"
            if seen.contains(key) { continue }
            seen.insert(key)
            let km = Geo.distance(p.lat, p.lon, lat, lon) / 1000
            if km <= maxKm && km < (best?.1 ?? .infinity) { best = (e.location, km) }
        }
        return best.map { (name: $0.0, km: $0.1) }
    }

    static func fold(_ s: String) -> String {
        s.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .lowercased()
            .filter { $0.isLetter || $0.isNumber }
    }

    /// "Häämäki – Häämäen lauantaipelit": the field first, then the game
    /// (just the game's name when it already contains the field's name).
    public static func sessionName(for e: KPEvent) -> String {
        let name = e.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let place = e.location.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !place.isEmpty, fold(place).count >= 3 else { return name }
        return fold(name).contains(fold(place)) ? name : "\(place) – \(name)"
    }

    /// The log lines that record the match (appended to the session's .avmlog).
    public static func logLines(event e: KPEvent, km: Double, me: KPParticipant?, name: String, now: Double) -> [String] {
        let side = me.flatMap { p in e.factions.first { $0.key == p.faction } }
        let color = me?.color.isEmpty == false ? me?.color : side?.color
        let ev = JSONLine("event", t: now)
            .int("eid", e.id)
            .str("name", e.name)
            .str("place", e.location)
            .str("organizer", e.organizer)
            .str("url", e.url)
            .num("lat", e.lat, 6)
            .num("lon", e.lon, 6)
            .num("start", e.start, 0)
            .num("end", e.end, 0)
            .num("km", km, 2)
            .str("side", side?.name.trimmingCharacters(in: .whitespaces))
            .str("color", color)
            .bool("signedUp", me != nil)
        let n = JSONLine("name", t: now).str("name", name).str("by", "kuulaportti")
        return [ev.text, n.text]
    }
}
