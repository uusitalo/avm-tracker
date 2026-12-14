import Foundation

// AVM Tracker session log (.avmlog)
//
// One JSON object per line (NDJSON). Every line has "k" (kind) and most have "t"
// (Unix time in seconds, millisecond precision). The Watch appends lines while
// recording, so a log is usable even if the app or watch dies mid-game.
// Full description: FORMAT.md. This file has no Apple-only imports so the same
// code builds in the Watch app, the iPhone app and AVM Swift on the Mac.

public enum AVMLogFormat {
    public static let version = 1
    public static let fileExtension = "avmlog"
}

// MARK: - Writing lines

/// Builds one compact JSON line. Numbers are rounded to the given decimals.
public struct JSONLine {
    private var parts: [String]

    public init(_ kind: String, t: Double? = nil) {
        parts = ["\"k\":\"\(JSONLine.escape(kind))\""]
        if let t, t.isFinite { parts.append("\"t\":" + JSONLine.number(t, 3)) }
    }

    public func num(_ key: String, _ value: Double?, _ decimals: Int = 2) -> JSONLine {
        guard let value, value.isFinite else { return self }
        var copy = self
        copy.parts.append("\"\(key)\":" + JSONLine.number(value, decimals))
        return copy
    }

    public func int(_ key: String, _ value: Int?) -> JSONLine {
        guard let value else { return self }
        var copy = self
        copy.parts.append("\"\(key)\":\(value)")
        return copy
    }

    public func str(_ key: String, _ value: String?) -> JSONLine {
        guard let value else { return self }
        var copy = self
        copy.parts.append("\"\(key)\":\"\(JSONLine.escape(value))\"")
        return copy
    }

    public func bool(_ key: String, _ value: Bool?) -> JSONLine {
        guard let value else { return self }
        var copy = self
        copy.parts.append("\"\(key)\":\(value ? "true" : "false")")
        return copy
    }

    public func nums(_ key: String, _ values: [Double], _ decimals: Int = 3) -> JSONLine {
        var copy = self
        let body = values.map { $0.isFinite ? JSONLine.number($0, decimals) : "0" }.joined(separator: ",")
        copy.parts.append("\"\(key)\":[\(body)]")
        return copy
    }

    public var text: String { "{" + parts.joined(separator: ",") + "}" }

    /// Fixed decimals with trailing zeros removed ("142.00" -> "142", "1.50" -> "1.5").
    public static func number(_ value: Double, _ decimals: Int) -> String {
        var s = String(format: "%.\(max(0, decimals))f", value)
        if s.contains(".") {
            while s.hasSuffix("0") { s.removeLast() }
            if s.hasSuffix(".") { s.removeLast() }
        }
        if s == "-0" { s = "0" }
        return s
    }

    public static func escape(_ s: String) -> String {
        var out = ""
        out.reserveCapacity(s.count)
        for scalar in s.unicodeScalars {
            switch scalar {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if scalar.value < 0x20 {
                    out += String(format: "\\u%04x", scalar.value)
                } else {
                    out.unicodeScalars.append(scalar)
                }
            }
        }
        return out
    }
}

// MARK: - Parsed session

public struct SessionHeader: Codable, Equatable {
    public var id: String
    public var app: String?
    public var device: String?
    public var model: String?
    public var os: String?
    public var activity: String        // airsoft, fishing, walk, other
    public var name: String
    public var team: String?           // red, yellow, blue
    public var start: Double
    public var tz: String?             // e.g. Europe/Helsinki
    public var tzOffset: Int?          // seconds east of UTC at start
    public var maxHR: Double?
    public var source: String?         // "watch" or "health"
    public var motion: String?         // "batched800", "motion100" or "off"
    public var indoor: Bool?           // played inside (GPS off; route from steps)

    public init(id: String, activity: String, name: String, start: Double) {
        self.id = id
        self.activity = activity
        self.name = name
        self.start = start
    }
}

public struct HRSample: Equatable {
    public var t: Double
    public var e: Double
    public var bpm: Double
    public var src: String    // "series" (full Health series) > "hk" (Health sample) > "live" (on-watch reading)
}

public struct LocSample: Equatable {
    public var t: Double
    public var lat: Double
    public var lon: Double
    public var alt: Double?
    public var ha: Double      // horizontal accuracy, m (negative = invalid)
    public var va: Double?
    public var spd: Double?    // m/s, negative = unknown
    public var sa: Double?
    public var crs: Double?    // degrees, negative = unknown
    public var ca: Double?
}

public struct AltSample: Equatable { public var t: Double; public var rel: Double; public var p: Double? }
public struct HeadingSample: Equatable { public var t: Double; public var mag: Double; public var tru: Double?; public var acc: Double? }
public struct PedSample: Equatable { public var t: Double; public var steps: Double; public var dist: Double?; public var cad: Double?; public var pace: Double?; public var floors: Double? = nil }
/// Wrist motion, 10 windows a second: `rms` = sharp kicks (high-passed), `act` = body movement (g).
public struct MotionWindow: Equatable { public var t: Double; public var hz: Double; public var rms: [Double]; public var act: [Double]? }
public struct RecoilEvent: Equatable { public var t: Double; public var g: Double }
public struct StatSample: Equatable { public var t: Double; public var kcal: Double?; public var dist: Double? }

/// iPhone attitude (10 Hz): quaternion [x, y, z, w] in a north-referenced frame,
/// gravity [x, y, z] in the phone's own axes, magnetometer calibration (-1...2).
public struct PhoneMotion: Equatable { public var t: Double; public var q: [Double]; public var gv: [Double]; public var macc: Int? }

public struct SessionMarker: Equatable, Identifiable {
    public var t: Double
    public var type: String    // hit, kill, highlight, note, (health) marker
    public var by: String?     // button, doubletap, health
    public var note: String?
    public var id: Double { t }

    public var title: String {
        switch type {
        case "hit": return "Hit"
        case "kill": return "Kill"
        case "highlight": return "Highlight"
        case "note": return "Note"
        default: return type.capitalized
        }
    }
}

/// `state`: start, end, cancel-start / cancel-end (undo on the watch), result (with `result` won / lost / draw).
public struct RoundEvent: Equatable {
    public var t: Double; public var state: String; public var n: Int
    public var team: String? = nil      // (1.10.0) the team you played the round for (on start)
    public var result: String? = nil    // (1.10.0) won, lost, draw (state "result")
}
/// (1.10.0) You changed team during the recording.
public struct TeamChange: Equatable { public var t: Double; public var team: String }
public struct StateEvent: Equatable { public var t: Double; public var state: String } // paused, running, recovered, sync-open, sync-close

/// The kuulaportti.fi game the session was matched to (iPhone app, after the game).
public struct KPLink: Equatable {
    public var id: Int
    public var name: String
    public var place: String?
    public var organizer: String?
    public var url: String?
    public var lat: Double?
    public var lon: Double?
    public var start: Double?
    public var end: Double?
    public var km: Double?
    public var side: String?
    public var color: String?
    public var signedUp: Bool
}

public struct SessionEnd: Equatable {
    public var t: Double
    public var kcal: Double?
    public var dist: Double?
    public var workout: String?
    public var recovered: Bool
}

/// (1.22.0) A teammate's position from Team map.
public struct TeammateSample: Equatable {
    public var t: Double
    public var id: String
    public var name: String
    public var side: String
    public var lat: Double
    public var lon: Double
    public var heading: Double?
}

public struct Session {
    public var header: SessionHeader
    public var heartRate: [HRSample] = []     // best available, sorted, de-duplicated
    public var locations: [LocSample] = []
    public var altitudes: [AltSample] = []
    public var headings: [HeadingSample] = []
    public var pedometer: [PedSample] = []
    public var motion: [MotionWindow] = []
    public var recoils: [RecoilEvent] = []
    public var markers: [SessionMarker] = []
    public var rounds: [RoundEvent] = []
    public var states: [StateEvent] = []
    public var teamChanges: [TeamChange] = []
    public var battery: [(t: Double, level: Double)] = []   // (1.17.0) the watch's battery, every 5 min (0…1)
    public var casts: [CastEvent] = []           // (1.14.0) fishing
    public var reels: [ReelSpell] = []
    public var stats: [StatSample] = []
    public var health: [HealthReading] = []      // (1.36.0) what Health measured besides heart rate (`hx` lines)
    public var phoneMotion: [PhoneMotion] = []
    public var phoneHeadings: [HeadingSample] = []
    public var phoneLocations: [LocSample] = []
    /// (1.22.0) teammates' positions from Team map (about every 4 s each)
    public var teammates: [TeammateSample] = []
    public var phoneDevice: String?
    public var phoneFrame: String?
    public var event: KPLink?
    /// Name from the first line, before any rename line.
    public var originalName: String?
    /// "kuulaportti" or "place" when the name was set by the game lookup.
    public var namedBy: String?
    public var end: SessionEnd?
    public var lineCount = 0
    public var badLines = 0

    public init(header: SessionHeader) { self.header = header }

    public var startTime: Double { header.start }

    /// End time: the end line, or the last timestamp seen if the log was cut short.
    public var endTime: Double {
        let cap = header.start + 3 * 86400
        if let end, end.t >= header.start, end.t <= cap { return end.t }
        var last = header.start
        if let v = heartRate.last?.t { last = max(last, v) }
        if let v = locations.last?.t { last = max(last, v) }
        if let v = stats.last?.t { last = max(last, v) }
        if let v = motion.last?.t { last = max(last, v + 1) }
        if let v = markers.last?.t { last = max(last, v) }
        return min(last, cap)
    }

    public var duration: Double { max(0, endTime - startTime) }

    /// (1.8.2) Logs from 1.0–1.8.1 on watches with the 800 Hz sensor: the wrist motion and wrist shots were written
    /// years in the future (the sensor counts seconds since 2001, the app added the boot time). They are moved back so
    /// the first window is at the start of the recording – the video editor then lines the shots up to the sound itself.
    mutating func repairMotionClock() {
        let limit = header.start + 3 * 86400
        guard let first = (motion.map(\.t) + recoils.map(\.t)).min(), first > limit else { return }
        let shift = first - (header.start + 0.5)
        for i in motion.indices where motion[i].t > limit { motion[i].t -= shift }
        for i in recoils.indices where recoils[i].t > limit { recoils[i].t -= shift }
    }
}

// MARK: - Parsing

private struct RawLine: Decodable {
    var k: String
    var t: Double?
    var e: Double?
    // header
    var v: Int?
    var id: String?
    var app: String?
    var device: String?
    var model: String?
    var os: String?
    var activity: String?
    var name: String?
    var team: String?
    var start: Double?
    var tz: String?
    var tzOffset: Int?
    var maxHR: Double?
    var source: String?
    var motion: String?
    var indoor: Bool?
    var act: [Double]?
    // samples
    var bpm: Double?
    var src: String?
    var lat: Double?
    var lon: Double?
    var alt: Double?
    var ha: Double?
    var va: Double?
    var spd: Double?
    var sa: Double?
    var crs: Double?
    var ca: Double?
    var rel: Double?
    var p: Double?
    var mag: Double?
    var tru: Double?
    var hdg: Double?            // (1.22.0) pmate
    var acc: Double?
    var steps: Double?
    var dist: Double?
    var cad: Double?
    var pace: Double?
    var floors: Double?         // (1.36.0) ped
    var m: String?              // (1.36.0) hx: the meter
    var val: Double?            // (1.36.0) hx: its value
    var hz: Double?
    var rms: [Double]?
    var g: Double?
    var type: String?
    var by: String?
    var note: String?
    var state: String?
    var n: Int?
    var result: String?
    var d: Double?
    var turns: Double?
    var level: Double?
    var kcal: Double?
    var workout: String?
    var recovered: Bool?
    // iPhone sensors
    var q: [Double]?
    var gv: [Double]?
    var macc: Int?
    var frame: String?
    // kuulaportti match
    var eid: Int?
    var end: Double?
    var place: String?
    var organizer: String?
    var url: String?
    var km: Double?
    var side: String?
    var color: String?
    var signedUp: Bool?
}

public enum SessionParseError: Error, LocalizedError {
    case noHeader
    public var errorDescription: String? { "The file is not an AVM Tracker session (no header line)." }
}

public extension Session {
    static func load(from url: URL) throws -> Session {
        let data = try Data(contentsOf: url)
        return try parse(data: data)
    }

    static func parse(data: Data) throws -> Session {
        let text = String(decoding: data, as: UTF8.self)
        return try parse(text: text)
    }

    static func parse(text: String) throws -> Session {
        let decoder = JSONDecoder()
        var session: Session?
        var pendingBeforeHeader: [RawLine] = []
        var hrByKey: [Int64: HRSample] = [:]
        var lines = 0
        var bad = 0

        func priority(_ src: String) -> Int {
            switch src {
            case "series": return 3
            case "hk": return 2
            default: return 1
            }
        }

        func apply(_ r: RawLine, to s: inout Session) {
            switch r.k {
            case "hr", "hrl":
                guard let t = r.t, let bpm = r.bpm, bpm > 0 else { return }
                let src = r.k == "hrl" ? "live" : (r.src ?? "hk")
                let sample = HRSample(t: t, e: r.e ?? t, bpm: bpm, src: src)
                let key = Int64((t * 10).rounded())   // same 0.1 s = same reading
                if let old = hrByKey[key], priority(old.src) > priority(src) { return }
                hrByKey[key] = sample
            case "loc":
                guard let t = r.t, let lat = r.lat, let lon = r.lon else { return }
                s.locations.append(LocSample(t: t, lat: lat, lon: lon, alt: r.alt, ha: r.ha ?? -1, va: r.va,
                                             spd: r.spd, sa: r.sa, crs: r.crs, ca: r.ca))
            case "alt":
                guard let t = r.t, let rel = r.rel else { return }
                s.altitudes.append(AltSample(t: t, rel: rel, p: r.p))
            case "hdg":
                guard let t = r.t, let mag = r.mag else { return }
                s.headings.append(HeadingSample(t: t, mag: mag, tru: r.tru, acc: r.acc))
            case "ped":
                guard let t = r.t, let steps = r.steps else { return }
                s.pedometer.append(PedSample(t: t, steps: steps, dist: r.dist, cad: r.cad, pace: r.pace, floors: r.floors))
            case "hx":
                guard let t = r.t, let m = r.m, let v = r.val, v.isFinite else { return }
                s.health.append(HealthReading(t: t, e: max(t, r.e ?? t), m: m, v: v, src: r.src ?? "hk"))
            case "mot":
                guard let t = r.t, let rms = r.rms else { return }
                s.motion.append(MotionWindow(t: t, hz: r.hz ?? 10, rms: rms, act: r.act))
            case "rec":
                guard let t = r.t, let g = r.g else { return }
                s.recoils.append(RecoilEvent(t: t, g: g))
            case "mark":
                guard let t = r.t else { return }
                s.markers.append(SessionMarker(t: t, type: r.type ?? "note", by: r.by, note: r.note))
            case "round":
                guard let t = r.t, let state = r.state else { return }
                s.rounds.append(RoundEvent(t: t, state: state, n: r.n ?? 0, team: r.team, result: r.result))
            case "bat":
                guard let t = r.t, let v = r.level else { return }
                s.battery.append((t, v))
            case "cast":
                guard let t = r.t else { return }
                s.casts.append(CastEvent(t: t, g: r.g ?? 0, by: r.by))
            case "reel":
                guard let t = r.t, let d = r.d else { return }
                s.reels.append(ReelSpell(start: t, end: t + d, turns: r.turns ?? 0))
            case "team":
                guard let t = r.t, let team = r.team else { return }
                s.teamChanges.append(TeamChange(t: t, team: team))
            case "state":
                guard let t = r.t, let state = r.state else { return }
                s.states.append(StateEvent(t: t, state: state))
            case "stat":
                guard let t = r.t else { return }
                s.stats.append(StatSample(t: t, kcal: r.kcal, dist: r.dist))
            case "pmo":
                guard let t = r.t, let q = r.q, q.count == 4, let gv = r.gv, gv.count == 3 else { return }
                s.phoneMotion.append(PhoneMotion(t: t, q: q, gv: gv, macc: r.macc))
            case "phdg":
                guard let t = r.t, let mag = r.mag else { return }
                s.phoneHeadings.append(HeadingSample(t: t, mag: mag, tru: r.tru, acc: r.acc))
            case "ploc":
                guard let t = r.t, let lat = r.lat, let lon = r.lon else { return }
                s.phoneLocations.append(LocSample(t: t, lat: lat, lon: lon, alt: r.alt, ha: r.ha ?? -1, va: r.va,
                                                  spd: r.spd, sa: r.sa, crs: r.crs, ca: r.ca))
            case "pmate":
                guard let t = r.t, let lat = r.lat, let lon = r.lon, let id = r.id else { return }
                s.teammates.append(TeammateSample(t: t, id: id, name: r.name ?? "?", side: r.side ?? "none",
                                                  lat: lat, lon: lon, heading: r.hdg))
            case "phead":
                s.phoneDevice = r.device ?? s.phoneDevice
                s.phoneFrame = r.frame ?? s.phoneFrame
            case "event":
                guard let eid = r.eid else { return }
                s.event = KPLink(id: eid, name: r.name ?? "", place: r.place, organizer: r.organizer, url: r.url,
                                 lat: r.lat, lon: r.lon, start: r.start, end: r.end, km: r.km, side: r.side,
                                 color: r.color, signedUp: r.signedUp ?? false)
            case "name":
                guard let n = r.name?.trimmingCharacters(in: .whitespacesAndNewlines), !n.isEmpty else { return }
                if s.originalName == nil { s.originalName = s.header.name }
                s.header.name = n
                s.namedBy = r.by
            case "end":
                guard let t = r.t else { return }
                s.end = SessionEnd(t: t, kcal: r.kcal, dist: r.dist, workout: r.workout, recovered: r.recovered ?? false)
            default:
                break   // unknown kinds from newer versions are ignored
            }
        }

        for line in text.split(whereSeparator: { $0 == "\n" || $0 == "\r" }) {
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            guard !trimmed.isEmpty else { continue }
            lines += 1
            guard let raw = try? decoder.decode(RawLine.self, from: Data(trimmed.utf8)) else {
                bad += 1      // e.g. a half-written last line after a crash
                continue
            }
            if raw.k == "head" {
                if session == nil {
                    var h = SessionHeader(id: raw.id ?? UUID().uuidString,
                                          activity: raw.activity ?? "other",
                                          name: raw.name ?? "Session",
                                          start: raw.start ?? raw.t ?? 0)
                    h.app = raw.app; h.device = raw.device; h.model = raw.model; h.os = raw.os
                    h.team = raw.team; h.tz = raw.tz; h.tzOffset = raw.tzOffset; h.maxHR = raw.maxHR
                    h.source = raw.source; h.motion = raw.motion; h.indoor = raw.indoor
                    var s = Session(header: h)
                    for p in pendingBeforeHeader { apply(p, to: &s) }
                    pendingBeforeHeader.removeAll()
                    session = s
                }
                continue
            }
            if session == nil {
                pendingBeforeHeader.append(raw)
            } else {
                apply(raw, to: &session!)
            }
        }

        guard var s = session else { throw SessionParseError.noHeader }
        // Health samples are the real readings; the on-watch live values only
        // fill gaps (e.g. after a crash) where no Health sample is within 4 s.
        let sorted = hrByKey.values.sorted { $0.t < $1.t }
        let good = sorted.filter { $0.src != "live" }.map(\.t)
        if good.isEmpty {
            s.heartRate = sorted
        } else {
            var j = 0
            s.heartRate = sorted.filter { h in
                guard h.src == "live" else { return true }
                while j + 1 < good.count && good[j + 1] <= h.t { j += 1 }
                let near = abs(good[j] - h.t) <= 4 || (j + 1 < good.count && abs(good[j + 1] - h.t) <= 4)
                return !near
            }
        }
        s.locations.sort { $0.t < $1.t }
        s.altitudes.sort { $0.t < $1.t }
        s.headings.sort { $0.t < $1.t }
        s.pedometer.sort { $0.t < $1.t }
        // (1.36.0) the same reading can be in the log twice (read again from Health on the iPhone): keep one
        var seenHealth = Set<String>()
        s.health = s.health.sorted { $0.t < $1.t }.filter { seenHealth.insert("\($0.m)|\(Int64(($0.t * 10).rounded()))").inserted }
        s.repairMotionClock()
        s.motion.sort { $0.t < $1.t }
        s.recoils.sort { $0.t < $1.t }
        s.markers.sort { $0.t < $1.t }
        s.rounds.sort { $0.t < $1.t }
        s.casts.sort { $0.t < $1.t }
        // (a cast taken back on the watch removes the newest one before it)
        var kept: [CastEvent] = []
        for c in s.casts { if c.by == "undo" { if !kept.isEmpty { kept.removeLast() } } else { kept.append(c) } }
        s.casts = kept
        s.reels.sort { $0.start < $1.start }
        s.states.sort { $0.t < $1.t }
        s.stats.sort { $0.t < $1.t }
        s.phoneMotion.sort { $0.t < $1.t }
        s.phoneHeadings.sort { $0.t < $1.t }
        s.phoneLocations.sort { $0.t < $1.t }
        s.lineCount = lines
        s.badLines = bad
        return s
    }
}

// MARK: - Header line helper

public extension SessionHeader {
    var line: JSONLine {
        JSONLine("head", t: start)
            .int("v", AVMLogFormat.version)
            .str("id", id)
            .str("app", app)
            .str("device", device)
            .str("model", model)
            .str("os", os)
            .str("activity", activity)
            .str("name", name)
            .str("team", team)
            .num("start", start, 3)
            .str("tz", tz)
            .int("tzOffset", tzOffset)
            .num("maxHR", maxHR, 0)
            .str("source", source)
            .str("motion", motion)
            .bool("indoor", indoor)
    }
}
