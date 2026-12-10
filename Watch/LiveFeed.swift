import Foundation
import WatchConnectivity
import WatchKit

/// (1.6.0) Streams what the watch is recording to the iPhone app while it is open:
/// heart rate (with the last 15 minutes for the graph), time, round, shots,
/// markers, energy, distance and the GPS position. Only sent while the iPhone
/// app is reachable (on screen), so it costs nothing otherwise.
final class LiveFeed {
    static let shared = LiveFeed()

    private var hr: [(t: Double, bpm: Double)] = []
    private var fixes: [(t: Double, lat: Double, lon: Double)] = []
    private var lastSend = 0.0
    private var lastFull = 0.0
    private var wasReachable = false

    /// Heart rate of the last `seconds` (for the watch's own little graph).
    func recentHR(_ seconds: Double = 300) -> [(t: Double, bpm: Double)] {
        let cut = Date().timeIntervalSince1970 - seconds
        return hr.filter { $0.t >= cut }.sorted { $0.t < $1.t }
    }

    func reset() {
        hr.removeAll()
        fixes.removeAll()
        lastSend = 0
        lastFull = 0
    }

    func addHeartRate(_ bpm: Double, at t: Double) {
        if let last = hr.last, abs(last.t - t) < 0.5 { return }
        hr.append((t, bpm))
        let cut = Date().timeIntervalSince1970 - 15 * 60
        if let first = hr.first, first.t < cut { hr.removeAll { $0.t < cut } }
    }

    func addFix(lat: Double, lon: Double, at t: Double) {
        if let last = fixes.last, t - last.t < 2 { return }
        fixes.append((t, lat, lon))
        if fixes.count > 2400 { fixes.removeFirst(fixes.count - 2400) }   // (≈ 80 min at one point per 2 s)
    }

    /// Called every second by the workout timer.
    func tick(_ m: WorkoutManager, force: Bool = false) {
        guard WatchSettings.liveFeed, WCSession.isSupported() else { return }      // (1.17.0) Settings › Power
        let s = WCSession.default
        guard s.activationState == .activated else { return }
        let reachable = s.isReachable
        defer { wasReachable = reachable }
        guard reachable else { return }
        let now = Date().timeIntervalSince1970
        guard force || now - lastSend >= 2 else { return }
        // everything again every 15 s, and as soon as the phone app opens
        let full = force || !wasReachable || now - lastFull >= 15
        lastSend = now
        if full { lastFull = now }
        s.sendMessage(["live": payload(m, full: full, now: now)], replyHandler: nil, errorHandler: nil)
    }

    func sendEnded(id: String?) {
        guard WCSession.isSupported(), WCSession.default.activationState == .activated, WCSession.default.isReachable else { return }
        var p: [String: Any] = ["ended": true, "t": Date().timeIntervalSince1970]
        if let id { p["id"] = id }
        WCSession.default.sendMessage(["live": p], replyHandler: nil, errorHandler: nil)
    }

    private func payload(_ m: WorkoutManager, full: Bool, now: Double) -> [String: Any] {
        var p: [String: Any] = [
            "t": now,
            "name": m.sessionName,
            "activity": m.activity.rawValue,
            "paused": m.phase == .paused,
            "bpm": m.heartRate,
            "kcal": m.activeEnergy,
            "dist": m.healthDistance,
            "inRound": m.inRound,
            "round": m.roundNumber,
            "shots": m.wristShots,
            "roundShots": m.roundWristShots,
            "markers": m.markerCounts,
            "maxHR": m.maxHR,
            "team": m.team.rawValue,           // (1.21.0) colour on teammates' team maps
            "batt": Double(WKInterfaceDevice.current().batteryLevel),   // (1.28.0) 0…1, -1 unknown
            "charging": WKInterfaceDevice.current().batteryState == .charging || WKInterfaceDevice.current().batteryState == .full,
            "full": full,
        ]
        if let id = m.sessionID { p["id"] = id }
        if let d = m.startDate { p["start"] = d.timeIntervalSince1970 }
        if let d = m.heartRateDate { p["bpmT"] = d.timeIntervalSince1970 }
        if let d = m.roundStart { p["roundStart"] = d.timeIntervalSince1970 }
        if let a = m.gpsAccuracy { p["gpsAcc"] = a }
        if let d = m.lastFixDate { p["fixT"] = d.timeIntervalSince1970 }
        if let marker = m.lastMarkerText { p["lastMarker"] = marker }
        // heart rate: all of the last 15 min now and then, otherwise the last 20 s
        let hrPart = full ? hr : hr.filter { $0.t >= now - 20 }
        p["hrT"] = hrPart.map { ($0.t * 10).rounded() / 10 }
        p["hrV"] = hrPart.map { $0.bpm.rounded() }
        let fixPart = full ? fixes : fixes.filter { $0.t >= now - 20 }
        p["fixLat"] = fixPart.map(\.lat)
        p["fixLon"] = fixPart.map(\.lon)
        p["fixTs"] = fixPart.map(\.t)
        return p
    }
}
