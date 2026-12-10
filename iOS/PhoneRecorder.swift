import Foundation
import Combine
import CoreLocation
import CoreMotion
import UIKit

/// Records the iPhone's compass (gyro + magnetometer fusion, 10 Hz) and GPS
/// while you play. With the phone upright in a chest pouch this gives a much
/// steadier "which way am I facing" than the watch on your wrist.
///
/// Starts by itself when the watch starts a session (needs location access
/// "Always"), or by hand from the app. When it stops, its data is added to the
/// matching watch session's log.
final class PhoneRecorder: NSObject, ObservableObject, CLLocationManagerDelegate {
    static let shared = PhoneRecorder()

    @Published private(set) var isRecording = false
    @Published private(set) var startedAt: Date?
    @Published private(set) var liveHeading: Double?
    @Published private(set) var calibration = ""
    @Published private(set) var linkedName: String?
    @Published private(set) var authorization: CLAuthorizationStatus = .notDetermined

    private let locationManager = CLLocationManager()
    private let motion = CMMotionManager()
    private let motionQueue = OperationQueue()
    private var writer: LogWriter?
    private var linkedID: String?
    private var lastHeadingLog = 0.0
    private var lastUI = 0.0
    private var convention: (transpose: Bool, zUp: Bool)?
    private var conventionSamples: [PhoneMotion] = []
    private var stopTimer: Timer?

    static var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let dir = base.appendingPathComponent("PhoneSensors", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    override init() {
        super.init()
        locationManager.delegate = self
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.qualityOfService = .userInitiated
        authorization = locationManager.authorizationStatus
    }

    /// "Always" lets the watch start the phone while the app is closed.
    func requestPermission() {
        switch locationManager.authorizationStatus {
        case .notDetermined: locationManager.requestWhenInUseAuthorization()
        case .authorizedWhenInUse: locationManager.requestAlwaysAuthorization()
        default: break
        }
    }

    var canStartFromWatch: Bool { locationManager.authorizationStatus == .authorizedAlways }

    // MARK: Start / stop

    func start(linkedTo id: String? = nil, name: String? = nil, indoor: Bool = false) {
        if isRecording {
            if let id { linkedID = id; linkedName = name }
            return
        }
        let pid = id ?? "phone-\(UUID().uuidString)"
        let url = Self.directory.appendingPathComponent("\(pid).phone.\(AVMLogFormat.fileExtension)")
        guard let w = try? LogWriter(url: url) else { return }
        writer = w
        linkedID = id
        linkedName = name
        convention = nil
        conventionSamples = []

        let frames = CMMotionManager.availableAttitudeReferenceFrames()
        let frame: CMAttitudeReferenceFrame
        let frameName: String
        if indoor && frames.contains(.xArbitraryCorrectedZVertical) {
            // (1.5.0) indoors steel and wiring bend the compass: gyro only, steady turns
            frame = .xArbitraryCorrectedZVertical; frameName = "xArbitraryCorrectedZVertical"
        } else if frames.contains(.xTrueNorthZVertical) {
            frame = .xTrueNorthZVertical; frameName = "xTrueNorthZVertical"
        } else if frames.contains(.xMagneticNorthZVertical) {
            frame = .xMagneticNorthZVertical; frameName = "xMagneticNorthZVertical"
        } else {
            frame = .xArbitraryCorrectedZVertical; frameName = "xArbitraryCorrectedZVertical"
        }
        w.write(JSONLine("phead", t: Date().timeIntervalSince1970)
            .str("id", pid)
            .str("link", id)
            .str("device", Self.hardwareModel())
            .str("os", "iOS \(UIDevice.current.systemVersion)")
            .str("frame", frameName)
            .bool("indoor", indoor ? true : nil)
            .str("app", "\(AppInfo.name) \(AppInfo.versionWithBuild)"))
        w.flush()

        // GPS (also needed for true north) – keeps running in the background
        locationManager.activityType = .fitness
        locationManager.desiredAccuracy = indoor ? kCLLocationAccuracyHundredMeters : kCLLocationAccuracyBest
        locationManager.distanceFilter = kCLDistanceFilterNone
        locationManager.pausesLocationUpdatesAutomatically = false
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.showsBackgroundLocationIndicator = true
        locationManager.startUpdatingLocation()
        if CLLocationManager.headingAvailable() {
            locationManager.headingFilter = 1
            locationManager.startUpdatingHeading()
        }

        // attitude 10 Hz
        let boot = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
        motion.deviceMotionUpdateInterval = 0.1
        motion.showsDeviceMovementDisplay = true
        motion.startDeviceMotionUpdates(using: frame, to: motionQueue) { [weak self] dm, _ in
            guard let self, let dm else { return }
            let t = boot + dm.timestamp
            let q = dm.attitude.quaternion
            let g = dm.gravity
            let acc = Int(dm.magneticField.accuracy.rawValue)
            let sample = PhoneMotion(t: t, q: [q.x, q.y, q.z, q.w], gv: [g.x, g.y, g.z], macc: acc)
            self.writer?.write(JSONLine("pmo", t: t).nums("q", sample.q, 5).nums("gv", sample.gv, 3).int("macc", acc))
            self.updateLive(sample)
        }

        isRecording = true
        startedAt = Date()
        WidgetBridge.update { $0.compassOn = true; $0.compassSince = Date().timeIntervalSince1970 }
        // safety: never run for more than 12 hours
        stopTimer?.invalidate()
        stopTimer = Timer.scheduledTimer(withTimeInterval: 12 * 3600, repeats: false) { [weak self] _ in self?.stop() }
        TeamShare.shared.start()             // (1.21.0) team map, if it is on
    }

    func stop(onlyIfLinkedTo id: String? = nil) {
        guard isRecording else { return }
        if let id, linkedID != id { return }     // the watch only stops what it started
        motion.stopDeviceMotionUpdates()
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
        locationManager.allowsBackgroundLocationUpdates = false
        stopTimer?.invalidate()
        motionQueue.waitUntilAllOperationsAreFinished()
        writer?.write(JSONLine("pend", t: Date().timeIntervalSince1970))
        writer?.close()
        writer = nil
        isRecording = false
        startedAt = nil
        WidgetBridge.update { $0.compassOn = false; $0.compassSince = nil }
        liveHeading = nil
        linkedID = nil
        linkedName = nil
        SessionStore.shared.mergePhoneLogs()
        TeamShare.shared.stop()              // (1.21.0)
    }

    // MARK: Live readout

    private func updateLive(_ s: PhoneMotion) {
        if convention == nil {
            conventionSamples.append(s)
            if conventionSamples.count >= 20 { convention = HeadingMath.frameConvention(conventionSamples) }
        }
        guard s.t - lastUI >= 0.5, let conv = convention else { return }
        lastUI = s.t
        let back = HeadingMath.axisHeading(s, axis: [0, 0, -1], convention: conv)
        let top = HeadingMath.axisHeading(s, axis: [0, 1, 0], convention: conv)
        let h = back.level >= top.level ? back.deg : top.deg
        let cal: String
        switch s.macc ?? -1 {
        case 2: cal = "compass calibrated"
        case 1: cal = "compass OK"
        case 0: cal = "compass: move the phone in a figure 8"
        default: cal = "compass not calibrated"
        }
        TeamShare.shared.update(heading: h)     // (1.21.0)
        DispatchQueue.main.async {
            self.liveHeading = h
            self.calibration = cal
        }
    }

    /// (1.22.0) A teammate's position from Team map, kept in the game's log so the
    /// video editor can draw your teammates' paths afterwards.
    func logTeammate(id: String, name: String, side: String, lat: Double, lon: Double, heading: Double?, at: Date) {
        writer?.write(JSONLine("pmate", t: at.timeIntervalSince1970)
            .str("id", id).str("name", name).str("side", side)
            .num("lat", lat, 7).num("lon", lon, 7)
            .num("hdg", heading, 0))
    }

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        if let l = locations.last { TeamShare.shared.update(location: l) }     // (1.21.0)
        if !locations.isEmpty { Task { @MainActor in for l in locations { PhoneGame.shared.location(l) } } }   // (1.24.0) iPhone-only game
        for l in locations {
            writer?.write(JSONLine("ploc", t: l.timestamp.timeIntervalSince1970)
                .num("lat", l.coordinate.latitude, 7)
                .num("lon", l.coordinate.longitude, 7)
                .num("alt", l.verticalAccuracy >= 0 ? l.altitude : nil, 1)
                .num("ha", l.horizontalAccuracy, 1)
                .num("va", l.verticalAccuracy, 1)
                .num("spd", l.speed, 2)
                .num("sa", l.speedAccuracy, 2)
                .num("crs", l.course, 1)
                .num("ca", l.courseAccuracy, 1))
        }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let t = newHeading.timestamp.timeIntervalSince1970
        guard t - lastHeadingLog >= 0.5, newHeading.headingAccuracy >= 0 else { return }
        lastHeadingLog = t
        writer?.write(JSONLine("phdg", t: t)
            .num("mag", newHeading.magneticHeading, 1)
            .num("tru", newHeading.trueHeading >= 0 ? newHeading.trueHeading : nil, 1)
            .num("acc", newHeading.headingAccuracy, 1))
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let s = manager.authorizationStatus
        DispatchQueue.main.async { self.authorization = s }
    }

    static func hardwareModel() -> String {
        var info = utsname()
        uname(&info)
        let bytes = Mirror(reflecting: info.machine).children.compactMap { child -> UInt8? in
            guard let v = child.value as? Int8, v != 0 else { return nil }
            return UInt8(bitPattern: v)
        }
        return String(decoding: bytes, as: UTF8.self)
    }
}
