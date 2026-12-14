import Foundation

// Files written for the video editor. All plain text so every AVM version
// (Swift Mac, C# Windows/Linux, Python) and other tools can read them.
//
//   session.avmlog          raw log, everything (see FORMAT.md)
//   <name>.gpx              route with heart rate (Garmin TrackPointExtension), markers as waypoints
//   heartrate.csv           every heart-rate reading
//   heartrate_1hz.csv       heart rate once per second, for smooth graphs
//   track.csv               route with speed, course, accuracy, heart rate, barometric height
//   track_10hz.csv          route 10 times a second (filled in between fixes) with facing and heart rate
//   markers.csv / rounds.csv / wrist_shots.csv / motion.csv
//   summary.json            totals
//   apple_health_export/    same layout as iPhone's "Export All Health Data", so
//                           importers made for that export read it unchanged

public struct ExportOptions {
    public var smoothRoute: Bool
    public var includeHealthStyle: Bool
    public var includeMotion: Bool
    /// Route points per second in the GPX: 0 = every real fix, else e.g. 5 or 10
    /// (filled in between fixes along a smooth curve).
    public var gpxPointsPerSecond: Int

    public init(smoothRoute: Bool = true, includeHealthStyle: Bool = true, includeMotion: Bool = true,
                gpxPointsPerSecond: Int = 10) {
        self.smoothRoute = smoothRoute
        self.includeHealthStyle = includeHealthStyle
        self.includeMotion = includeMotion
        self.gpxPointsPerSecond = gpxPointsPerSecond
    }
}

public enum Exporter {

    // MARK: Time formats

    static func formatter(_ format: String, _ tz: TimeZone) -> DateFormatter {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.calendar = Calendar(identifier: .gregorian)
        f.timeZone = tz
        f.dateFormat = format
        return f
    }

    static let isoMs = formatter("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", TimeZone(identifier: "UTC")!)
    static let isoSec = formatter("yyyy-MM-dd'T'HH:mm:ss'Z'", TimeZone(identifier: "UTC")!)

    public static func iso(_ t: Double) -> String { isoMs.string(from: Date(timeIntervalSince1970: t)) }

    public static func timeZone(of s: Session) -> TimeZone {
        if let id = s.header.tz, let tz = TimeZone(identifier: id) { return tz }
        if let off = s.header.tzOffset, let tz = TimeZone(secondsFromGMT: off) { return tz }
        return TimeZone.current
    }

    /// "2026-11-30 Häämäki" style folder/file base name, safe for every OS.
    public static func baseName(_ s: Session) -> String {
        let day = formatter("yyyy-MM-dd_HHmm", timeZone(of: s)).string(from: Date(timeIntervalSince1970: s.startTime))
        let name = safeFileName(s.header.name)
        return name.isEmpty ? "AVM_\(day)" : "AVM_\(day)_\(name)"
    }

    public static func safeFileName(_ s: String) -> String {
        let bad = CharacterSet(charactersIn: "/\\:*?\"<>|\n\r\t")
        let cleaned = s.unicodeScalars.map { bad.contains($0) ? "-" : String($0) }.joined()
        return cleaned.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: " ", with: "_")
    }

    static func xml(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
            .replacingOccurrences(of: "\"", with: "&quot;")
    }

    static func n(_ v: Double?, _ d: Int) -> String {
        guard let v, v.isFinite else { return "" }
        return JSONLine.number(v, d)
    }

    static func csvField(_ s: String) -> String {
        if s.contains(",") || s.contains("\"") || s.contains("\n") {
            return "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }
        return s
    }

    /// The track used for exports: cleaned and (optionally) smoothed.
    public static func exportTrack(_ s: Session, smooth: Bool) -> [LocSample] {
        let clean = s.cleanedLocations()
        return smooth ? RouteSmoother.smooth(clean) : clean
    }

    static func baroHeight(_ s: Session, at t: Double) -> Double? {
        let a = s.altitudes
        guard !a.isEmpty else { return nil }
        var lo = 0, hi = a.count - 1
        if t <= a[0].t { return a[0].t - t < 5 ? a[0].rel : nil }
        if t >= a[hi].t { return t - a[hi].t < 5 ? a[hi].rel : nil }
        while hi - lo > 1 {
            let mid = (lo + hi) / 2
            if a[mid].t <= t { lo = mid } else { hi = mid }
        }
        let x = a[lo], y = a[hi]
        if y.t - x.t > 10 { return nil }
        return x.rel + (y.rel - x.rel) * (t - x.t) / max(0.001, y.t - x.t)
    }

    static func cadence(_ s: Session, at t: Double) -> Double? {
        // pedometer updates every few seconds; take the latest one within 10 s
        let ped = s.pedometer
        guard let first = ped.first, first.t <= t else { return nil }
        var lo = 0, hi = ped.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if ped[mid].t <= t { lo = mid } else { hi = mid - 1 }
        }
        let p = ped[lo]
        guard t - p.t <= 10, let c = p.cad else { return nil }
        return c * 60   // steps per minute
    }

    // MARK: GPX (full precision)

    public static func gpx(_ s: Session, track: [LocSample], appName: String, heading: HeadingReport? = nil) -> String {
        let headingAt = headingLookup(heading)
        var o = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="\(xml(appName))" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xmlns:gpxtpx="http://www.garmin.com/xmlschemas/TrackPointExtension/v2" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd http://www.garmin.com/xmlschemas/TrackPointExtension/v2 http://www.garmin.com/xmlschemas/TrackPointExtensionv2.xsd">
          <metadata>
            <name>\(xml(s.header.name))</name>\(s.event?.url.map { "\n    <link href=\"\(xml($0))\"><text>kuulaportti.fi</text></link>" } ?? "")
            <time>\(iso(s.startTime))</time>
          </metadata>

        """
        // markers and round calls as waypoints
        var wpts: [(t: Double, name: String, type: String)] = s.markers.map { ($0.t, $0.title, $0.type) }
        for r in s.rounds {
            wpts.append((r.t, r.state == "start" ? "Round \(r.n) start (Game on)" : "Round \(r.n) end (Game over)", "round-\(r.state)"))
        }
        wpts.sort { $0.t < $1.t }
        for w in wpts {
            guard let l = s.location(at: w.t, in: track, maxGap: 30) else { continue }
            o += "  <wpt lat=\"\(n(l.lat, 7))\" lon=\"\(n(l.lon, 7))\">"
            if let alt = l.alt { o += "<ele>\(n(alt, 1))</ele>" }
            o += "<time>\(iso(w.t))</time><name>\(xml(w.name))</name><type>\(xml(w.type))</type></wpt>\n"
        }

        o += "  <trk>\n    <name>\(xml(s.header.name))</name>\n    <type>\(xml(s.header.activity))</type>\n    <trkseg>\n"
        var prevT: Double?
        for l in track {
            if let p = prevT, l.t - p > 60 { o += "    </trkseg>\n    <trkseg>\n" }
            prevT = l.t
            o += "      <trkpt lat=\"\(n(l.lat, 7))\" lon=\"\(n(l.lon, 7))\">"
            if let alt = l.alt { o += "<ele>\(n(alt, 1))</ele>" }
            o += "<time>\(iso(l.t))</time>"
            let hr = s.heartRate(at: l.t)
            let spd = (l.spd ?? -1) >= 0 ? l.spd : nil
            let crs = (l.crs ?? -1) >= 0 ? l.crs : nil
            let facing = headingAt(l.t)
            if hr != nil || spd != nil || crs != nil || facing != nil {
                o += "<extensions><gpxtpx:TrackPointExtension>"
                if let hr { o += "<gpxtpx:hr>\(Int(hr.rounded()))</gpxtpx:hr>" }
                if let spd { o += "<gpxtpx:speed>\(n(spd, 2))</gpxtpx:speed>" }
                if let crs { o += "<gpxtpx:course>\(n(crs, 1))</gpxtpx:course>" }
                if let facing { o += "<gpxtpx:bearing>\(n(facing, 1))</gpxtpx:bearing>" }
                o += "</gpxtpx:TrackPointExtension></extensions>"
            }
            o += "</trkpt>\n"
        }
        o += "    </trkseg>\n  </trk>\n</gpx>\n"
        return o
    }

    /// Fast "heading at time t" from a report (nearest point within 1 s).
    static func headingLookup(_ report: HeadingReport?) -> (Double) -> Double? {
        guard let pts = report?.points, !pts.isEmpty else { return { _ in nil } }
        return { t in
            var lo = 0, hi = pts.count - 1
            if t <= pts[0].t { return pts[0].t - t <= 1 ? pts[0].deg : nil }
            if t >= pts[hi].t { return t - pts[hi].t <= 1 ? pts[hi].deg : nil }
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if pts[mid].t <= t { lo = mid } else { hi = mid }
            }
            let best = (t - pts[lo].t) <= (pts[hi].t - t) ? pts[lo] : pts[hi]
            return abs(best.t - t) <= 1 ? best.deg : nil
        }
    }

    /// The route 10 times a second, on an exact 0.1 s grid, for smooth map
    /// movement on video. Points between GPS fixes are calculated (see
    /// RouteSmoother.densify); `fix` = 1 marks a real GPS fix.
    public static func track10HzCSV(_ s: Session, track: [LocSample], heading: HeadingReport?) -> String {
        let dense = RouteSmoother.densify(track, hz: 10)
        let facing = headingLookup(heading)
        let fixTimes = Set(track.map { Int64(($0.t * 10).rounded()) })
        var o = "time_utc,unix,lat,lon,ele_m,speed_ms,course_deg,facing_deg,bpm,fix\n"
        for p in dense {
            let isFix = fixTimes.contains(Int64((p.t * 10).rounded()))
            let crs = (p.crs ?? -1) >= 0 ? p.crs : nil
            o += [iso(p.t), n(p.t, 3), n(p.lat, 7), n(p.lon, 7), n(p.alt, 1), n(p.spd, 2), n(crs, 1),
                  n(facing(p.t), 1), n(s.heartRate(at: p.t), 1), isFix ? "1" : "0"].joined(separator: ",") + "\n"
        }
        return o
    }

    /// Facing direction 5 times a second (0 = north, 90 = east) and where it came from.
    public static func headingCSV(_ report: HeadingReport) -> String {
        var o = "time_utc,unix,heading_deg,source\n"
        for p in report.points { o += "\(iso(p.t)),\(n(p.t, 3)),\(n(p.deg, 1)),\(p.source)\n" }
        return o
    }

    // MARK: CSV

    public static func heartRateCSV(_ s: Session) -> String {
        var o = "time_utc,unix,bpm,end_unix,source,zone,in_game\n"
        let inGame = s.inGameChecker()
        for h in s.heartRate {
            o += "\(iso(h.t)),\(n(h.t, 3)),\(n(h.bpm, 1)),\(n(h.e, 3)),\(h.src),\(HRZones.zone(bpm: h.bpm, maxHR: s.maxHR)),\(inGame(h.t) ? 1 : 0)\n"
        }
        return o
    }

    public static func heartRate1HzCSV(_ s: Session) -> String {
        var o = "time_utc,unix,bpm\n"
        for p in s.heartRatePerSecond() {
            o += "\(iso(p.t)),\(n(p.t, 0)),\(n(p.bpm, 1))\n"
        }
        return o
    }

    public static func trackCSV(_ s: Session, track: [LocSample]) -> String {
        var o = "time_utc,unix,lat,lon,gps_alt_m,baro_rel_m,speed_ms,course_deg,h_acc_m,v_acc_m,bpm,cadence_spm,in_game\n"
        let inGame = s.inGameChecker()
        for l in track {
            let spd = (l.spd ?? -1) >= 0 ? l.spd : nil
            let crs = (l.crs ?? -1) >= 0 ? l.crs : nil
            o += [iso(l.t), n(l.t, 3), n(l.lat, 7), n(l.lon, 7), n(l.alt, 1), n(baroHeight(s, at: l.t), 2),
                  n(spd, 2), n(crs, 1), n(l.ha, 1), n(l.va, 1), n(s.heartRate(at: l.t), 1),
                  n(cadence(s, at: l.t), 0), inGame(l.t) ? "1" : "0"].joined(separator: ",") + "\n"
        }
        return o
    }

    public static func markersCSV(_ s: Session, track: [LocSample]) -> String {
        var o = "time_utc,unix,type,title,by,note,lat,lon,bpm,round\n"
        let rounds = s.roundIntervals
        for m in s.markers {
            let l = s.location(at: m.t, in: track, maxGap: 30)
            let r = rounds.first { m.t >= $0.start && m.t <= $0.end }
            o += [iso(m.t), n(m.t, 3), m.type, csvField(m.title), m.by ?? "", csvField(m.note ?? ""),
                  n(l?.lat, 7), n(l?.lon, 7), n(s.heartRate(at: m.t), 0), r.map { String($0.n) } ?? ""].joined(separator: ",") + "\n"
        }
        return o
    }

    public static func roundsCSV(_ s: Session, track: [LocSample]) -> String {
        var o = "round,start_utc,start_unix,end_utc,end_unix,duration_s,avg_bpm,max_bpm,distance_m,wrist_shots,team,result,kills,hits\n"
        let clean = track
        for r in s.roundIntervals {
            let hr = s.heartRate.filter { $0.t >= r.start && $0.t <= r.end }.map(\.bpm)
            let pts = clean.filter { $0.t >= r.start && $0.t <= r.end }
            var d = 0.0
            for i in 1..<max(1, pts.count) { d += Geo.distance(pts[i - 1].lat, pts[i - 1].lon, pts[i].lat, pts[i].lon) }
            let shots = s.recoils.filter { $0.t >= r.start && $0.t <= r.end }.count
            let avg: Double? = hr.isEmpty ? nil : hr.reduce(0, +) / Double(hr.count)
            let inRound = s.markers.filter { $0.t >= r.start && $0.t <= r.end }
            let kills = inRound.filter { $0.type == "kill" }.count
            let hits = inRound.filter { $0.type == "hit" }.count
            let team: String = r.team ?? s.team(at: r.start) ?? ""
            var cols: [String] = [String(r.n), iso(r.start), n(r.start, 3), iso(r.end), n(r.end, 3), n(r.duration, 0)]
            cols += [n(avg, 0), n(hr.max(), 0), n(d, 0), String(shots)]
            cols += [team, r.result ?? "", String(kills), String(hits)]
            o += cols.joined(separator: ",") + "\n"
        }
        return o
    }

    public static func wristShotsCSV(_ s: Session) -> String {
        var o = "time_utc,unix,peak_g,in_game\n"
        let inGame = s.inGameChecker()
        for r in s.recoils { o += "\(iso(r.t)),\(n(r.t, 3)),\(n(r.g, 2)),\(inGame(r.t) ? 1 : 0)\n" }
        return o
    }

    public static func motionCSV(_ s: Session) -> String {
        var o = "time_utc,unix,intensity_g,movement_g\n"
        for w in s.motion {
            let step = 1.0 / max(1, w.hz)
            for (i, v) in w.rms.enumerated() {
                let t = w.t + Double(i) * step
                let a = w.act.flatMap { i < $0.count ? n($0[i], 3) : nil } ?? ""
                o += "\(iso(t)),\(n(t, 3)),\(n(v, 3)),\(a)\n"
            }
        }
        return o
    }

    /// Fishing: casts, reeling spells, fish and bites, in time order.
    /// (1.36.0) Every health-meter reading besides heart rate: floors, blood oxygen, effort, noise level…
    public static func healthCSV(_ s: Session, readings: [HealthReading]? = nil) -> String {
        var o = "time_utc,unix,end_unix,meter,value,unit,source\n"
        for r in readings ?? s.healthReadings() {
            let unit = HealthMeter.byKey[r.m]?.unit ?? ""
            o += "\(iso(r.t)),\(JSONLine.number(r.t, 3)),\(JSONLine.number(r.e, 3)),\(r.m),\(JSONLine.number(r.v, 3)),\(unit),\(r.src)\n"
        }
        return o
    }

    public static func fishingCSV(_ s: Session) -> String {
        var rows: [(Double, String)] = []
        for c in s.casts { rows.append((c.t, "\(iso(c.t)),\(n(c.t, 2)),cast,,\(n(c.g, 2)),")) }
        for r in s.reels { rows.append((r.start, "\(iso(r.start)),\(n(r.start, 2)),reel,\(n(r.duration, 1)),,\(n(r.turns, 0))")) }
        for m in s.markers where m.type == "fish" || m.type == "bite" { rows.append((m.t, "\(iso(m.t)),\(n(m.t, 2)),\(m.type),,,")) }
        return "time_utc,unix,kind,duration_s,peak_g,turns\n" + rows.sorted { $0.0 < $1.0 }.map { $0.1 + "\n" }.joined()
    }

    /// Moments to show (and quiet spells to cut), found without GPS.
    public static func actionsCSV(_ s: Session, actions: [ActionMoment]? = nil) -> String {
        var o = "start_utc,start_unix,end_unix,duration_s,kind,score,in_game\n"
        let inGame = s.inGameChecker()
        for a in actions ?? s.actionMoments() {
            o += "\(iso(a.start)),\(n(a.start, 1)),\(n(a.end, 1)),\(n(a.duration, 1)),\(a.kind),\(n(a.score, 2)),\(inGame((a.start + a.end) / 2) ? 1 : 0)\n"
        }
        return o
    }

    /// The step path indoors: metres from the start (x east, y north in the path's own turn), floor, facing.
    public static func indoorPathCSV(_ path: [IndoorPoint]) -> String {
        var o = "time_utc,unix,x_m,y_m,floor,heading\n"
        for p in path { o += "\(iso(p.t)),\(n(p.t, 2)),\(n(p.x, 2)),\(n(p.y, 2)),\(p.floor),\(n(p.heading, 1))\n" }
        return o
    }

    public static func summaryJSON(_ s: Session, track: [LocSample], appName: String, heading: HeadingReport? = nil) -> Data {
        let summary = s.summary(distanceTrack: track)
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        struct HeadingInfo: Encodable {
            var sources: [String: Double]
            var phoneCalibrated: Bool
            var phoneFit: Double?
            var phoneDevice: String?
        }
        struct EventInfo: Encodable {
            var id: Int
            var name: String
            var place: String?
            var organizer: String?
            var url: String?
            var side: String?
            var color: String?
            var signedUp: Bool
        }
        struct Wrapper: Encodable {
            var app: String
            var format: Int
            var summary: SessionSummary
            var rounds: [[String: Double]]
            var heading: HeadingInfo?
            var kuulaportti: EventInfo?
            var indoor: Bool
            var actions: [String: Int]
            var fishing: [String: Double]?
            var watchBatteryUsed: Double?
        }
        let hi = heading.map { HeadingInfo(sources: $0.shares, phoneCalibrated: $0.phoneCalibrated, phoneFit: $0.phoneFit, phoneDevice: s.phoneDevice) }
        let w = Wrapper(app: appName, format: AVMLogFormat.version, summary: summary,
                        rounds: s.roundIntervals.map { ["n": Double($0.n), "start": $0.start, "end": $0.end] },
                        heading: hi,
                        kuulaportti: s.event.map { EventInfo(id: $0.id, name: $0.name, place: $0.place, organizer: $0.organizer,
                                                             url: $0.url, side: $0.side, color: $0.color, signedUp: $0.signedUp) },
                        indoor: s.isIndoor,
                        actions: Dictionary(grouping: s.actionMoments(), by: \.kind).mapValues(\.count),
                        fishing: s.isFishing ? ["casts": Double(s.fishing.casts), "reel_seconds": s.fishing.reelSeconds,
                                                "reel_turns": s.fishing.reelTurns.rounded(), "fish": Double(s.fishing.fish),
                                                "bites": Double(s.fishing.bites)] : nil,
                        watchBatteryUsed: s.battery.count > 1 ? max(0, (s.battery.first?.level ?? 0) - (s.battery.last?.level ?? 0)) : nil)
        return (try? enc.encode(w)) ?? Data()
    }

    // MARK: Apple Health export layout

    static func healthDateFormatter(_ tz: TimeZone) -> DateFormatter {
        formatter("yyyy-MM-dd HH:mm:ss Z", tz)
    }

    public static func healthRouteFileName(_ s: Session) -> String {
        let f = formatter("yyyy-MM-dd_h.mma", timeZone(of: s))
        f.amSymbol = "am"
        f.pmSymbol = "pm"
        return "route_\(f.string(from: Date(timeIntervalSince1970: s.startTime))).gpx"
    }

    static func healthActivityType(_ activity: String) -> String {
        switch activity {
        case "airsoft", "airsoft-indoor": return "HKWorkoutActivityTypeHiking"
        case "fishing": return "HKWorkoutActivityTypeFishing"
        case "walk": return "HKWorkoutActivityTypeWalking"
        default: return "HKWorkoutActivityTypeOther"
        }
    }

    /// Route file in the exact style of Health's workout-routes/*.gpx.
    public static func healthRouteGPX(_ s: Session) -> String {
        let tz = timeZone(of: s)
        let routeName = formatter("yyyy-MM-dd h:mma", tz)
        routeName.amSymbol = "am"
        routeName.pmSymbol = "pm"
        var o = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="Apple Health Export" xmlns="http://www.topografix.com/GPX/1/1" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance" xsi:schemaLocation="http://www.topografix.com/GPX/1/1 http://www.topografix.com/GPX/1/1/gpx.xsd">
          <metadata>
            <time>\(isoSec.string(from: Date(timeIntervalSince1970: s.endTime)))</time>
          </metadata>
          <trk>
            <name>Route \(routeName.string(from: Date(timeIntervalSince1970: s.startTime)))</name>
            <trkseg>

        """
        for l in s.locations where l.ha >= 0 && l.ha <= 50 {
            o += "<trkpt lon=\"\(n(l.lon, 6))\" lat=\"\(n(l.lat, 6))\">"
            o += "<ele>\(n(l.alt ?? 0, 6))</ele><time>\(isoSec.string(from: Date(timeIntervalSince1970: l.t)))</time>"
            o += "<extensions><speed>\(n(l.spd ?? -1, 6))</speed><course>\(n(l.crs ?? -1, 6))</course>"
            o += "<hAcc>\(n(l.ha, 6))</hAcc><vAcc>\(n(l.va ?? -1, 6))</vAcc></extensions></trkpt>\n"
        }
        o += "    </trkseg>\n  </trk>\n</gpx>\n"
        return o
    }

    /// export.xml in the style of Health's export, containing only this session.
    public static func healthExportXML(_ s: Session, appName: String, appVersion: String, track: [LocSample]? = nil) -> String {
        let track = track ?? s.smoothedTrack()
        let tz = timeZone(of: s)
        let hdf = healthDateFormatter(tz)
        func healthDate(_ t: Double, _ tz: TimeZone) -> String { hdf.string(from: Date(timeIntervalSince1970: t)) }
        let source = xml("Apple Watch (\(appName))")
        let device = xml(s.header.model ?? "Apple Watch")
        let start = healthDate(s.startTime, tz), end = healthDate(s.endTime, tz)
        var o = """
        <?xml version="1.0" encoding="UTF-8"?>
        <HealthData locale="en_FI">
         <ExportDate value="\(healthDate(Date().timeIntervalSince1970, tz))"/>
         <Me HKCharacteristicTypeIdentifierDateOfBirth="" HKCharacteristicTypeIdentifierBiologicalSex="HKBiologicalSexNotSet" HKCharacteristicTypeIdentifierBloodType="HKBloodTypeNotSet" HKCharacteristicTypeIdentifierFitzpatrickSkinType="HKFitzpatrickSkinTypeNotSet" HKCharacteristicTypeIdentifierCardioFitnessMedicationsUse="None"/>

        """
        for h in s.heartRate {
            let st = healthDate(h.t, tz)
            o += " <Record type=\"HKQuantityTypeIdentifierHeartRate\" sourceName=\"\(source)\" sourceVersion=\"\(xml(appVersion))\" device=\"\(device)\" unit=\"count/min\" creationDate=\"\(healthDate(h.e, tz))\" startDate=\"\(st)\" endDate=\"\(healthDate(h.e, tz))\" value=\"\(n(h.bpm, 0))\">\n"
            o += "  <MetadataEntry key=\"HKMetadataKeyHeartRateMotionContext\" value=\"2\"/>\n </Record>\n"
        }
        // counted values as small Records, like the Watch writes them
        func countRecord(_ type: String, _ unit: String, _ t0: Double, _ t1: Double, _ v: Double, _ d: Int) {
            guard v > 0, t1 > t0 else { return }
            o += " <Record type=\"\(type)\" sourceName=\"\(source)\" sourceVersion=\"\(xml(appVersion))\" device=\"\(device)\" unit=\"\(unit)\" creationDate=\"\(healthDate(t1, tz))\" startDate=\"\(healthDate(t0, tz))\" endDate=\"\(healthDate(t1, tz))\" value=\"\(n(v, d))\"/>\n"
        }
        var prevSteps: PedSample?
        for p in s.pedometer {
            if let a = prevSteps { countRecord("HKQuantityTypeIdentifierStepCount", "count", a.t, p.t, p.steps - a.steps, 0) }
            prevSteps = p
        }
        var prevStat: StatSample?
        for st in s.stats {
            if let a = prevStat {
                if let k0 = a.kcal, let k1 = st.kcal { countRecord("HKQuantityTypeIdentifierActiveEnergyBurned", "kcal", a.t, st.t, k1 - k0, 3) }
                if let d0 = a.dist, let d1 = st.dist { countRecord("HKQuantityTypeIdentifierDistanceWalkingRunning", "km", a.t, st.t, (d1 - d0) / 1000, 5) }
            }
            prevStat = st
        }
        // (1.36.0) the other health meters, as the records Apple's own export has for them: floors climbed, blood
        // oxygen, breathing rate, heart-rate variability, noise level, effort and the running readings
        let readings = s.healthReadings()
        for r in readings {
            guard let m = HealthMeter.byKey[r.m], let type = m.healthType else { continue }
            let v = r.v * m.exportScale
            guard v.isFinite, !m.counted || v > 0 else { continue }
            o += " <Record type=\"\(type)\" sourceName=\"\(source)\" sourceVersion=\"\(xml(appVersion))\" device=\"\(device)\" unit=\"\(xml(m.exportUnit))\" creationDate=\"\(healthDate(r.e, tz))\" startDate=\"\(healthDate(r.t, tz))\" endDate=\"\(healthDate(r.e, tz))\" value=\"\(n(v, m.counted ? 0 : 3))\"/>\n"
        }
        let minutes = s.duration / 60
        o += " <Workout workoutActivityType=\"\(healthActivityType(s.header.activity))\" duration=\"\(n(minutes, 6))\" durationUnit=\"min\" sourceName=\"\(source)\" sourceVersion=\"\(xml(appVersion))\" device=\"\(device)\" creationDate=\"\(end)\" startDate=\"\(start)\" endDate=\"\(end)\">\n"
        o += "  <MetadataEntry key=\"HKIndoorWorkout\" value=\"0\"/>\n"
        // (1.36.0) the weather the workout noted, written the way Health's export does ("11.3 degC", "8800 %")
        if let w = readings.first(where: { $0.m == "temp" }) {
            o += "  <MetadataEntry key=\"HKWeatherTemperature\" value=\"\(n(w.v, 1)) degC\"/>\n"
        }
        if let w = readings.first(where: { $0.m == "hum" }) {
            o += "  <MetadataEntry key=\"HKWeatherHumidity\" value=\"\(n(w.v * 100, 0)) %\"/>\n"
        }
        for m in s.markers {
            o += "  <WorkoutEvent type=\"HKWorkoutEventTypeMarker\" date=\"\(healthDate(m.t, tz))\" duration=\"0\" durationUnit=\"min\"/>\n"
        }
        for r in s.roundIntervals {
            o += "  <WorkoutEvent type=\"HKWorkoutEventTypeSegment\" date=\"\(healthDate(r.start, tz))\" duration=\"\(n(r.duration / 60, 6))\" durationUnit=\"min\"/>\n"
        }
        for st in s.states where st.state == "paused" || st.state == "running" {
            let type = st.state == "paused" ? "HKWorkoutEventTypePause" : "HKWorkoutEventTypeResume"
            o += "  <WorkoutEvent type=\"\(type)\" date=\"\(healthDate(st.t, tz))\"/>\n"
        }
        let sum = s.summary(distanceTrack: track)
        if let kcal = sum.kcal {
            o += "  <WorkoutStatistics type=\"HKQuantityTypeIdentifierActiveEnergyBurned\" startDate=\"\(start)\" endDate=\"\(end)\" sum=\"\(n(kcal, 3))\" unit=\"kcal\"/>\n"
        }
        let dist = sum.distanceHealth ?? sum.distanceGPS
        o += "  <WorkoutStatistics type=\"HKQuantityTypeIdentifierDistanceWalkingRunning\" startDate=\"\(start)\" endDate=\"\(end)\" sum=\"\(n(dist / 1000, 6))\" unit=\"km\"/>\n"
        if let avg = sum.hrAvg, let mn = sum.hrMin, let mx = sum.hrMax {
            o += "  <WorkoutStatistics type=\"HKQuantityTypeIdentifierHeartRate\" startDate=\"\(start)\" endDate=\"\(end)\" average=\"\(n(avg, 3))\" minimum=\"\(n(mn, 0))\" maximum=\"\(n(mx, 0))\" unit=\"count/min\"/>\n"
        }
        if !s.locations.isEmpty {
            o += "  <WorkoutRoute sourceName=\"\(source)\" sourceVersion=\"\(xml(appVersion))\" creationDate=\"\(end)\" startDate=\"\(start)\" endDate=\"\(end)\">\n"
            o += "   <FileReference path=\"/workout-routes/\(healthRouteFileName(s))\"/>\n  </WorkoutRoute>\n"
        }
        o += " </Workout>\n</HealthData>\n"
        return o
    }

    // MARK: Package

    // MARK: (1.22.0) teammates from Team map

    public struct TeammateTrack {
        public var id: String
        public var name: String
        public var side: String
        public var points: [TeammateSample]
    }

    /// Each teammate's positions in time order (a player who renamed keeps the newest name).
    public static func teammateTracks(_ s: Session) -> [TeammateTrack] {
        var byID: [String: [TeammateSample]] = [:]
        for m in s.teammates { byID[m.id, default: []].append(m) }
        return byID.map { id, pts in
            let sorted = pts.sorted { $0.t < $1.t }
            return TeammateTrack(id: id, name: sorted.last?.name ?? "?", side: sorted.last?.side ?? "none", points: sorted)
        }
        .filter { $0.points.count >= 2 }
        .sorted { $0.name.lowercased() < $1.name.lowercased() }
    }

    static func fileSafe(_ s: String) -> String {
        let f = s.filter { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return f.isEmpty ? "player" : String(f.prefix(24))
    }

    public static func teammateGPX(_ m: TeammateTrack, appName: String) -> String {
        var o = """
        <?xml version="1.0" encoding="UTF-8"?>
        <gpx version="1.1" creator="\(xml(appName))" xmlns="http://www.topografix.com/GPX/1/1">
          <metadata><name>\(xml(m.name))</name><desc>AVM Tracker Team map: team \(xml(m.side)), player \(xml(m.id))</desc></metadata>
          <trk><name>\(xml(m.name))</name><type>teammate</type><trkseg>

        """
        for p in m.points {
            o += "      <trkpt lat=\"\(JSONLine.number(p.lat, 7))\" lon=\"\(JSONLine.number(p.lon, 7))\"><time>\(iso(p.t))</time></trkpt>\n"
        }
        o += "    </trkseg></trk>\n</gpx>\n"
        return o
    }

    public static func teammatesCSV(_ s: Session) -> String {
        var o = "time_utc,unix,id,name,side,lat,lon,heading\n"
        for m in s.teammates.sorted(by: { $0.t < $1.t }) {
            let name = m.name.replacingOccurrences(of: ",", with: " ")
            o += "\(iso(m.t)),\(JSONLine.number(m.t, 3)),\(m.id),\(name),\(m.side),\(JSONLine.number(m.lat, 7)),\(JSONLine.number(m.lon, 7)),\(m.heading.map { JSONLine.number($0, 0) } ?? "")\n"
        }
        return o
    }

    /// Writes the full export folder. Returns the folder URL.
    @discardableResult
    public static func writePackage(_ s: Session, rawLog: URL?, to parent: URL, options: ExportOptions,
                                    appName: String, appVersion: String) throws -> URL {
        let fm = FileManager.default
        let dir = parent.appendingPathComponent(baseName(s), isDirectory: true)
        if fm.fileExists(atPath: dir.path) { try fm.removeItem(at: dir) }
        try fm.createDirectory(at: dir, withIntermediateDirectories: true)

        func write(_ name: String, _ text: String) throws {
            try Data(text.utf8).write(to: dir.appendingPathComponent(name), options: .atomic)
        }

        let track = exportTrack(s, smooth: options.smoothRoute)
        let app = "\(appName) \(appVersion)"
        let heading = s.headingReport()

        if let rawLog { try fm.copyItem(at: rawLog, to: dir.appendingPathComponent("session.\(AVMLogFormat.fileExtension)")) }
        let gpxTrack = options.gpxPointsPerSecond > 0
            ? RouteSmoother.densify(track, hz: Double(options.gpxPointsPerSecond)) : track
        try write("\(baseName(s)).gpx", gpx(s, track: gpxTrack, appName: app, heading: heading))
        if !track.isEmpty { try write("track_10hz.csv", track10HzCSV(s, track: track, heading: heading)) }
        try write("heartrate.csv", heartRateCSV(s))
        try write("heartrate_1hz.csv", heartRate1HzCSV(s))
        try write("track.csv", trackCSV(s, track: track))
        try write("markers.csv", markersCSV(s, track: track))
        try write("rounds.csv", roundsCSV(s, track: track))
        try write("wrist_shots.csv", wristShotsCSV(s))
        if options.includeMotion && !s.motion.isEmpty { try write("motion.csv", motionCSV(s)) }
        if !heading.points.isEmpty { try write("heading.csv", headingCSV(heading)) }
        // (1.36.0) the health meters besides heart rate
        let health = s.healthReadings()
        if !health.isEmpty { try write("health.csv", healthCSV(s, readings: health)) }
        // (1.5.0) action moments (sprints, pushes, shot bursts, heart-rate spikes, quiet spells) and the indoor step path
        // (1.14.0) fishing: every cast and reeling spell
        if !s.casts.isEmpty || !s.reels.isEmpty { try write("fishing.csv", fishingCSV(s)) }
        let actions = s.actionMoments()
        if !actions.isEmpty { try write("actions.csv", actionsCSV(s, actions: actions)) }
        if s.isIndoor || s.locations.filter({ $0.ha >= 0 && $0.ha <= 50 }).count < 30 {
            let path = s.indoorPath()
            if path.count > 1 { try write("indoor_path.csv", indoorPathCSV(path)) }
        }
        // (1.22.0) teammates' paths from Team map: one GPX per teammate, for the video editor's friends
        for (i, mate) in teammateTracks(s).enumerated() {
            try write("teammate_\(i + 1)_\(fileSafe(mate.name)).gpx", teammateGPX(mate, appName: app))
        }
        if !s.teammates.isEmpty { try write("teammates.csv", teammatesCSV(s)) }
        try summaryJSON(s, track: track, appName: app, heading: heading).write(to: dir.appendingPathComponent("summary.json"), options: .atomic)

        if options.includeHealthStyle {
            try writeHealthExport(s, to: dir, appName: appName, appVersion: appVersion, track: track)
        }
        return dir
    }

    /// Writes <parent>/apple_health_export/{export.xml, workout-routes/route_….gpx}.
    @discardableResult
    public static func writeHealthExport(_ s: Session, to parent: URL, appName: String, appVersion: String,
                                         track: [LocSample]? = nil) throws -> URL {
        let fm = FileManager.default
        let root = parent.appendingPathComponent("apple_health_export", isDirectory: true)
        if fm.fileExists(atPath: root.path) { try fm.removeItem(at: root) }
        let routes = root.appendingPathComponent("workout-routes", isDirectory: true)
        try fm.createDirectory(at: routes, withIntermediateDirectories: true)
        try Data(healthExportXML(s, appName: appName, appVersion: appVersion, track: track).utf8)
            .write(to: root.appendingPathComponent("export.xml"), options: .atomic)
        if !s.locations.isEmpty {
            try Data(healthRouteGPX(s).utf8).write(to: routes.appendingPathComponent(healthRouteFileName(s)), options: .atomic)
        }
        return root
    }
}
