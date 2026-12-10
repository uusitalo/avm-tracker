import Foundation

// Numbers and helpers built from a parsed Session. Platform-neutral (Foundation only).

public struct RoundInterval: Equatable, Identifiable {
    public var n: Int
    public var start: Double
    public var end: Double
    public var team: String? = nil       // (1.10.0) red / yellow / blue / none
    public var result: String? = nil     // (1.10.0) won / lost / draw
    public var id: Int { n }
    public var duration: Double { max(0, end - start) }
}

public struct HRZones {
    /// Lower bounds as a fraction of max HR for zones 1...5.
    public static let bounds: [Double] = [0.5, 0.6, 0.7, 0.8, 0.9]

    /// 0 = below zone 1, 1...5 = zones.
    public static func zone(bpm: Double, maxHR: Double) -> Int {
        guard maxHR > 0 else { return 0 }
        let f = bpm / maxHR
        var z = 0
        for (i, b) in bounds.enumerated() where f >= b { z = i + 1 }
        return z
    }

    public static func name(_ zone: Int) -> String {
        zone == 0 ? "Rest" : "Zone \(zone)"
    }
}

public struct SessionSummary: Codable, Equatable {
    public var id: String
    public var name: String
    public var activity: String
    public var team: String?
    public var start: Double
    public var end: Double
    public var duration: Double
    public var hrSamples: Int
    public var hrAvg: Double?
    public var hrMax: Double?
    public var hrMin: Double?
    public var hrMedianGap: Double?          // typical seconds between readings
    public var zoneSeconds: [Double]         // index 0 = rest, 1...5 = zones
    public var maxHR: Double
    public var gpsPoints: Int
    public var gpsMedianAccuracy: Double?
    public var distanceGPS: Double           // metres, cleaned route
    public var distanceHealth: Double?       // metres, from HealthKit
    public var kcal: Double?
    public var maxSpeed: Double?             // m/s over 5 s
    public var sprints: Int                  // >= 4 m/s for >= 3 s
    public var climb: Double?                // metres up (barometer if available)
    public var steps: Double?
    public var rounds: Int
    public var inGameSeconds: Double
    public var markers: [String: Int]
    public var wristShots: Int
    public var wristShotsInGame: Int
    public var source: String
    public var complete: Bool                // false = log was cut short (crash/battery)
    public var place: String?                // field, from the kuulaportti match
    public var eventID: Int?
}

public extension Session {

    var maxHR: Double { header.maxHR ?? 190 }

    // MARK: Rounds

    /// Start/end pairs. An open round runs to the end of the session.
    var roundIntervals: [RoundInterval] {
        var result: [RoundInterval] = []
        var open: RoundEvent?
        var results: [Int: String] = [:]
        for r in rounds {
            switch r.state {
            case "start":
                if let o = open { result.append(RoundInterval(n: o.n, start: o.t, end: r.t, team: o.team)) }
                open = r
            case "end":
                if let o = open {
                    result.append(RoundInterval(n: o.n, start: o.t, end: r.t, team: o.team))
                    open = nil
                }
            case "cancel-start":            // (undo: that round never started)
                if let o = open, o.n == r.n { open = nil }
            case "cancel-end":              // (undo: that round goes on)
                if open == nil, let last = result.last, last.n == r.n {
                    result.removeLast()
                    open = RoundEvent(t: last.start, state: "start", n: last.n, team: last.team)
                }
            case "result":
                results[r.n] = (r.result ?? "").isEmpty ? nil : r.result
            default:
                break
            }
        }
        if let o = open { result.append(RoundInterval(n: o.n, start: o.t, end: endTime, team: o.team)) }
        for i in result.indices { result[i].result = results[result[i].n] }
        return result
    }

    /// The team at a moment: the last change before it, else the header's.
    func team(at t: Double) -> String? {
        var team = header.team
        for c in teamChanges where c.t <= t { team = c.team == "none" ? nil : c.team }
        return team
    }

    func isInGame(_ t: Double) -> Bool {
        roundIntervals.contains { t >= $0.start && t <= $0.end }
    }

    /// Fast in-game check for many timestamps.
    func inGameChecker() -> (Double) -> Bool {
        let iv = roundIntervals
        return { t in iv.contains { t >= $0.start && t <= $0.end } }
    }

    /// Route used for distance and speed: cleaned and smoothed.
    func smoothedTrack() -> [LocSample] {
        RouteSmoother.smooth(cleanedLocations())
    }

    // MARK: Heart rate

    /// Heart rate at time t. Linear between readings up to `maxGap` seconds apart,
    /// otherwise the nearest reading if it is within `nearest` seconds.
    func heartRate(at t: Double, maxGap: Double = 15, nearest: Double = 5) -> Double? {
        let hr = heartRate
        guard !hr.isEmpty else { return nil }
        var lo = 0, hi = hr.count - 1
        if t <= hr[0].t { return hr[0].t - t <= nearest ? hr[0].bpm : nil }
        if t >= hr[hi].t { return t - hr[hi].t <= nearest ? hr[hi].bpm : nil }
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if hr[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = hr[lo], b = hr[hi]
        let gap = b.t - a.t
        if gap <= maxGap, gap > 0 {
            let f = (t - a.t) / gap
            return a.bpm + (b.bpm - a.bpm) * f
        }
        let da = t - a.t, db = b.t - t
        if min(da, db) <= nearest { return da <= db ? a.bpm : b.bpm }
        return nil
    }

    /// Heart rate once per second (linear between readings, empty over long gaps).
    /// Gives a smooth graph for overlays.
    func heartRatePerSecond(maxGap: Double = 15) -> [(t: Double, bpm: Double?)] {
        guard let first = heartRate.first?.t, let last = heartRate.last?.t, last > first else {
            return heartRate.map { ($0.t, Optional($0.bpm)) }
        }
        var out: [(t: Double, bpm: Double?)] = []
        var t = first.rounded(.up)
        out.reserveCapacity(Int(last - first) + 2)
        while t <= last {
            out.append((t, heartRate(at: t, maxGap: maxGap, nearest: 2)))
            t += 1
        }
        return out
    }

    // MARK: Location

    /// Location at time t (linear between fixes up to 10 s apart).
    func location(at t: Double, in track: [LocSample]? = nil, maxGap: Double = 10) -> LocSample? {
        let locs = track ?? locations
        guard !locs.isEmpty else { return nil }
        if t <= locs[0].t { return locs[0].t - t <= maxGap ? locs[0] : nil }
        if t >= locs[locs.count - 1].t { return t - locs[locs.count - 1].t <= maxGap ? locs[locs.count - 1] : nil }
        var lo = 0, hi = locs.count - 1
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if locs[mid].t <= t { lo = mid } else { hi = mid }
        }
        let a = locs[lo], b = locs[hi]
        let gap = b.t - a.t
        if gap > maxGap || gap <= 0 { return (t - a.t) <= (b.t - t) ? a : b }
        let f = (t - a.t) / gap
        var r = a
        r.t = t
        r.lat = a.lat + (b.lat - a.lat) * f
        r.lon = a.lon + (b.lon - a.lon) * f
        if let aa = a.alt, let ba = b.alt { r.alt = aa + (ba - aa) * f }
        return r
    }

    /// Fixes good enough for a route: valid accuracy, no impossible jumps.
    /// Watch and iPhone fixes together (the smoother weighs each by its accuracy).
    func cleanedLocations(maxAccuracy: Double = 30, maxSpeed: Double = 12) -> [LocSample] {
        var out: [LocSample] = []
        let all = phoneLocations.isEmpty ? locations : (locations + phoneLocations).sorted { $0.t < $1.t }
        for l in all where l.ha >= 0 && l.ha <= maxAccuracy {
            if let prev = out.last {
                let dt = l.t - prev.t
                if dt <= 0 { continue }
                let d = Geo.distance(prev.lat, prev.lon, l.lat, l.lon)
                // allow a jump after a long gap, otherwise drop spikes
                if dt < 30 && d / dt > maxSpeed { continue }
            }
            out.append(l)
        }
        return out
    }

    // MARK: Summary

    func summary(distanceTrack: [LocSample]? = nil) -> SessionSummary {
        let hr = heartRate
        let bpms = hr.map(\.bpm)
        let max = maxHR

        // time in zones: each reading counts until the next one (max 15 s)
        var zoneSeconds = Array(repeating: 0.0, count: 6)
        for (i, s) in hr.enumerated() {
            let next = i + 1 < hr.count ? hr[i + 1].t : s.t + 5
            let dt = Swift.min(15, Swift.max(0, next - s.t))
            zoneSeconds[HRZones.zone(bpm: s.bpm, maxHR: max)] += dt
        }

        var gaps: [Double] = []
        for i in 1..<Swift.max(1, hr.count) { gaps.append(hr[i].t - hr[i - 1].t) }
        gaps.sort()

        let clean = distanceTrack ?? smoothedTrack()
        let inGame = inGameChecker()
        var dist = 0.0
        for i in 1..<Swift.max(1, clean.count) {
            let a = clean[i - 1], b = clean[i]
            if b.t - a.t > 120 { continue }       // don't bridge long GPS gaps
            dist += Geo.distance(a.lat, a.lon, b.lat, b.lon)
        }

        // speed over ~5 s windows
        var maxSpeed: Double?
        var sprints = 0
        var sprintStart: Double?
        var j = 0
        for i in 0..<clean.count {
            while j < i && clean[i].t - clean[j].t > 5 { j += 1 }
            let dt = clean[i].t - clean[j].t
            guard dt >= 3 else { continue }
            var d = 0.0
            if j < i { for k in (j + 1)...i { d += Geo.distance(clean[k - 1].lat, clean[k - 1].lon, clean[k].lat, clean[k].lon) } }
            let v = d / dt
            maxSpeed = Swift.max(maxSpeed ?? 0, v)
            if v >= 4 {
                if sprintStart == nil { sprintStart = clean[i].t }
            } else if let s = sprintStart {
                if clean[i].t - s >= 3 { sprints += 1 }
                sprintStart = nil
            }
        }
        if let s = sprintStart, (clean.last?.t ?? s) - s >= 3 { sprints += 1 }

        // climb: barometer if present, else GPS altitude (smoothed by 10 m steps)
        var climb: Double?
        if altitudes.count > 1 {
            climb = Session.ascent(altitudes.map(\.rel), step: 1.0)
        } else {
            let alts = clean.compactMap(\.alt)
            if alts.count > 1 { climb = Session.ascent(alts, step: 5.0) }
        }

        let accs = locations.map(\.ha).filter { $0 >= 0 }.sorted()
        let intervals = roundIntervals
        var markerCounts: [String: Int] = [:]
        for m in markers { markerCounts[m.type, default: 0] += 1 }

        let lastStat = stats.last
        let steps = pedometer.last?.steps

        return SessionSummary(
            id: header.id,
            name: header.name,
            activity: header.activity,
            team: header.team,
            start: startTime,
            end: endTime,
            duration: duration,
            hrSamples: hr.count,
            hrAvg: bpms.isEmpty ? nil : bpms.reduce(0, +) / Double(bpms.count),
            hrMax: bpms.max(),
            hrMin: bpms.min(),
            hrMedianGap: gaps.isEmpty ? nil : gaps[gaps.count / 2],
            zoneSeconds: zoneSeconds,
            maxHR: max,
            gpsPoints: locations.count,
            gpsMedianAccuracy: accs.isEmpty ? nil : accs[accs.count / 2],
            distanceGPS: dist,
            distanceHealth: end?.dist ?? lastStat?.dist,
            kcal: end?.kcal ?? lastStat?.kcal,
            maxSpeed: maxSpeed,
            sprints: sprints,
            climb: climb,
            steps: steps,
            rounds: intervals.count,
            inGameSeconds: intervals.reduce(0) { $0 + $1.duration },
            markers: markerCounts,
            wristShots: recoils.count,
            wristShotsInGame: recoils.filter { inGame($0.t) }.count,
            source: header.source ?? "watch",
            complete: end != nil && !(end?.recovered ?? false),
            place: event?.place ?? (namedBy == "place" ? header.name.components(separatedBy: " – ").first : nil),
            eventID: event?.id
        )
    }

    /// Total ascent, ignoring wiggles smaller than `step` metres.
    static func ascent(_ values: [Double], step: Double) -> Double {
        guard var ref = values.first else { return 0 }
        var up = 0.0
        for v in values.dropFirst() {
            if v - ref >= step { up += v - ref; ref = v }
            else if ref - v >= step { ref = v }
        }
        return up
    }
}

// MARK: - Geo

public enum Geo {
    public static let earthRadius = 6_371_000.0

    /// Haversine distance in metres.
    public static func distance(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180, p2 = lat2 * .pi / 180
        let dp = (lat2 - lat1) * .pi / 180, dl = (lon2 - lon1) * .pi / 180
        let a = sin(dp / 2) * sin(dp / 2) + cos(p1) * cos(p2) * sin(dl / 2) * sin(dl / 2)
        return 2 * earthRadius * atan2(sqrt(a), sqrt(1 - a))
    }
}

// MARK: - Formatting helpers (shared by both apps)

public enum Fmt {
    public static func duration(_ s: Double) -> String {
        let total = Int(s.rounded(.down))
        let h = total / 3600, m = (total % 3600) / 60, sec = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }

    public static func km(_ metres: Double) -> String {
        metres >= 1000 ? String(format: "%.2f km", metres / 1000) : String(format: "%.0f m", metres)
    }

    public static func bpm(_ v: Double?) -> String {
        guard let v else { return "–" }
        return String(format: "%.0f", v)
    }
}
