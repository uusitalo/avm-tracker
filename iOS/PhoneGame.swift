import Foundation
import CoreLocation
import UIKit

/// (1.24.0) A game recorded on the iPhone alone – for players without an Apple Watch (Garmin
/// fēnix, a chest strap or no heart rate at all). The iPhone's GPS and compass (PhoneRecorder)
/// and the Bluetooth heart rate (HeartSensor) go into a session log in the same format as a
/// watch game, so everything else works the same: the game list, kuulaportti.fi naming, export
/// for AVM Swift / Windows, Team map and AVM Live.
@MainActor
final class PhoneGame: ObservableObject {
    static let shared = PhoneGame()

    @Published private(set) var running = false
    @Published private(set) var start: Date?
    @Published private(set) var inRound = false
    @Published private(set) var round = 0
    @Published private(set) var roundStart: Date?
    @Published private(set) var markers: [String: Int] = [:]
    @Published private(set) var lastMarker: String?

    private(set) var id = ""
    private(set) var name = ""
    private var writer: LogWriter?
    private var url: URL?
    private var timer: Timer?
    private var lastLoc = 0.0

    /// Start: the log, the iPhone's GPS + compass, the heart-rate sensor.
    func begin(name: String = "", team: String = "none") {
        guard !running, !PhoneRecorder.shared.isRecording else { return }
        let now = Date()
        id = UUID().uuidString
        self.name = name.isEmpty ? Self.defaultName(now) : name
        let u = PhoneRecorder.directory.appendingPathComponent("\(id).game.\(AVMLogFormat.fileExtension)")
        url = u
        guard let w = try? LogWriter(url: u) else { return }
        writer = w
        var h = SessionHeader(id: id, activity: "airsoft", name: self.name, start: now.timeIntervalSince1970)
        h.app = "AVMTracker-iPhone \(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "")"
        h.device = UIDevice.current.name
        h.model = Self.model
        h.os = "iOS \(UIDevice.current.systemVersion)"
        h.team = team
        h.tz = TimeZone.current.identifier
        h.tzOffset = TimeZone.current.secondsFromGMT(for: now)
        h.maxHR = PhoneSettings.maxHR
        h.source = "phone"
        h.motion = "off"
        w.write(h.line)
        start = now
        running = true
        inRound = false
        round = 0
        roundStart = nil
        markers = [:]
        lastMarker = nil
        lastLoc = 0
        // the iPhone's own sensors (merged into this game at the end, like with a watch)
        PhoneRecorder.shared.start(linkedTo: id, name: self.name)
        let hs = HeartSensor.shared
        hs.onReading = { [weak self] bpm, t in self?.heart(bpm, at: t) }
        hs.connect()
        timer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.tick() }
        }
        tick()
    }

    /// End: closes the log and hands it to the game list (exports, kuulaportti, iCloud as usual).
    func end() {
        guard running, let w = writer, let u = url else { return }
        if inRound { roundCall(start: false) }
        w.write(JSONLine("end", t: Date().timeIntervalSince1970))
        w.close()
        writer = nil
        timer?.invalidate()
        timer = nil
        running = false
        HeartSensor.shared.onReading = nil
        HeartSensor.shared.disconnect()
        LiveSession.shared.receive(["ended": true, "id": id, "t": Date().timeIntervalSince1970])
        SessionStore.shared.receive(fileAt: u, metadata: ["id": id, "name": name, "phone": true])   // also stops and merges the iPhone sensors
    }

    func roundCall(start: Bool) {
        guard running else { return }
        let t = Date().timeIntervalSince1970
        if start {
            round += 1
            inRound = true
            roundStart = Date()
        } else {
            inRound = false
            roundStart = nil
        }
        writer?.write(JSONLine("round", t: t).str("state", start ? "start" : "end").int("n", round))
        tick()
    }

    /// hit / kill / highlight / note
    func mark(_ type: String) {
        guard running else { return }
        writer?.write(JSONLine("mark", t: Date().timeIntervalSince1970).str("type", type).str("by", "phone"))
        markers[type, default: 0] += 1
        lastMarker = type
        tick()
    }

    // MARK: inputs

    private func heart(_ bpm: Double, at t: Date) {
        guard running else { return }
        let s = t.timeIntervalSince1970
        writer?.write(JSONLine("hr", t: s).num("e", s, 3).num("bpm", bpm, 0).str("src", "ble"))
    }

    /// Every fix of the iPhone's GPS (≈1 s) as the game's route ("loc", like the watch's).
    func location(_ l: CLLocation) {
        guard running, l.horizontalAccuracy >= 0 else { return }
        let t = l.timestamp.timeIntervalSince1970
        guard t - lastLoc >= 0.9 else { return }
        lastLoc = t
        writer?.write(JSONLine("loc", t: t)
            .num("lat", l.coordinate.latitude, 7).num("lon", l.coordinate.longitude, 7)
            .num("alt", l.verticalAccuracy >= 0 ? l.altitude : nil, 1)
            .num("ha", l.horizontalAccuracy, 1).num("va", l.verticalAccuracy, 1)
            .num("spd", l.speed, 2).num("sa", l.speedAccuracy, 2)
            .num("crs", l.course, 1).num("ca", l.courseAccuracy, 1))
    }

    /// What the watch would send: keeps the Live page, Team map and AVM Live going.
    private func tick() {
        guard running else { return }
        writer?.flushIfDue()
        let hs = HeartSensor.shared
        var p: [String: Any] = [
            "id": id, "t": Date().timeIntervalSince1970, "name": name, "activity": "airsoft",
            "inRound": inRound, "round": round, "markers": markers, "maxHR": PhoneSettings.maxHR,
            "shots": 0, "roundShots": 0, "full": false,
        ]
        if let s = start { p["start"] = s.timeIntervalSince1970 }
        if let rs = roundStart { p["roundStart"] = rs.timeIntervalSince1970 }
        if let b = hs.bpm, let bt = hs.bpmTime { p["bpm"] = b; p["bpmT"] = bt.timeIntervalSince1970 }
        if let m = lastMarker { p["lastMarker"] = m }
        LiveSession.shared.receive(p)
    }

    static func defaultName(_ d: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "EEE d.M. HH:mm"
        return "Airsoft " + f.string(from: d)
    }

    private static var model: String {
        var s = utsname()
        uname(&s)
        return withUnsafeBytes(of: &s.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
    }
}
