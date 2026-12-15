import Foundation
import CoreLocation
import CoreMotion

/// All non-HealthKit sensors: GPS, compass, barometer, steps and wrist motion.
/// Everything is written straight to the session log with its own timestamp.
final class SensorHub: NSObject, CLLocationManagerDelegate {

    struct Options {
        var gpsBest = true          // every fix (≈1 s) vs. battery saver
        var wristShots = true       // accelerometer recoil detection
        var sensitivity = 1         // 0 low, 1 normal, 2 high
        var indoor = false          // indoor game: one rough fix for the name, then GPS off
        var fishing = false         // (1.14.0) count casts and reeling from the wrist
        var watchOnRodHand = true   // (1.15.0) fishing: the watch is on the hand that holds the rod
        var twoHandCast = true
        var castLevel = 3
        var taught: FishingTeaching?
        var micShots = false        // (1.19.0) shots heard by the microphone, paired with the wrist kick
        var gun: GunProfile?        // (1.19.0) the gun the watch learned (nil: kicks decide, sound is extra)
    }

    var writer: LogWriter?
    /// Main queue. Every raw fix.
    var onLocation: ((CLLocation) -> Void)?
    /// Main queue. Fixes good enough for the Health route.
    var onRouteLocations: (([CLLocation]) -> Void)?
    /// Main queue. (time, peak g)
    var onRecoil: ((Double, Double) -> Void)?
    /// (1.14.0) Main queue. Fishing: a cast (time, peak g); reeling started / stopped; a finished reeling spell.
    var onCast: ((Double, Double) -> Void)?
    var onReeling: ((Bool, Double) -> Void)?
    var onReelEnd: ((ReelSpell) -> Void)?
    var onSwing: ((Double, Double) -> Void)?
    /// (1.16.0) Motion queue. Every 0.1 s window (movement, x, y, z) – the teaching mode listens here during a recording.
    var onBodyWindow: ((Double, Double, Double, Double) -> Void)?

    /// (1.16.0) New limits from the teaching mode, in use at once.
    func applyTaught(_ t: FishingTeaching) {
        motionQueue.addOperation { [weak self] in self?.fishing?.config.apply(taught: t) }
    }
    private var fishing: FishingDetector?
    // (1.18.1) wrist shots wait a second here, so that the jolt of tapping the screen is not counted as a shot
    // (1.19.0) the kicks and the microphone's sounds wait here together and are paired a second later
    private var fusion = ShotFusion(gun: nil, micOn: false)
    private var mic: ShotMic?
    private var touches: [Double] = []
    /// (1.19.0) Main thread. Is the microphone listening right now?
    var micListening: Bool { mic?.running ?? false }

    /// (1.19.0) Main thread, app on screen: the microphone starts again after Siri or a call stopped it.
    func resumeMic() { mic?.resumeIfNeeded() }

    /// Main thread: the screen was tapped just now (a button, a marker, a double tap).
    func noteTouch() {
        let t = Date().timeIntervalSince1970
        motionQueue.addOperation { [weak self] in
            guard let self else { return }
            self.touches.append(t)
            self.touches.removeAll { $0 < t - 10 }
        }
    }

    /// Motion queue: writes the held-back shots older than `limit`, leaving out those right around a tap.
    private func releaseRecoils(before limit: Double) {
        for e in fusion.release(before: limit) {
            switch e {
            case .shot(let t, let g, let db):
                // a double tap's first touch is ~0.3 s before the second; a button press lands within a few tenths
                // (a shot that was heard is a shot, tap or not)
                if db == nil, touches.contains(where: { t >= $0 - 0.8 && t <= $0 + 0.3 }) {
                    writer?.write(JSONLine("state", t: t).str("state", "tap-not-shot").num("g", g, 2))
                    continue
                }
                let src = g != nil && db != nil ? "both" : (db != nil ? "mic" : "kick")
                writer?.write(JSONLine("rec", t: t).num("g", g, 2).num("db", db, 1).str("src", fusion.micOn ? src : nil))
                let gg = g ?? 0
                DispatchQueue.main.async { self.onRecoil?(t, gg) }
            case .kickOnly(let t, let g):
                writer?.write(JSONLine("state", t: t).str("state", "kick-not-heard").num("g", g, 2))
            case .bang(let t, let db):
                // a loud sound that was not your shot (someone near you, a hit) – kept for the editor
                writer?.write(JSONLine("bang", t: t).num("db", db, 1))
            }
        }
    }
    private var fishingMode = false

    private let locationManager = CLLocationManager()
    private let altimeter = CMAltimeter()
    private let pedometer = CMPedometer()
    private let motionManager = CMMotionManager()
    private var batchedManager: CMBatchedSensorManager?
    private let sensorQueue = OperationQueue()
    private let motionQueue = OperationQueue()
    private var detector: RecoilDetector?
    private var motionRMS: [Double] = []
    private var motionRMSStart = 0.0
    private var motionAct: [Double] = []
    private var indoor = false
    private var locationStarted = 0.0
    private var lastHeadingLog = 0.0
    private var routeBatch: [CLLocation] = []
    /// (1.36.3) The sensors' own time stamps are turned into clock time by measuring the gap from the readings
    /// themselves, all through the game (see SensorClock). Before, the gap was worked out once when the app opened;
    /// on real watches it had gone two hours wrong by game time, so wrist shots and motion were written too early.
    private var motionClock = SensorClock()     // motion queue
    private var altClock = SensorClock()        // sensor queue
    /// What the old way would have used – only written to the log, to show how far off it was.
    private let launchOffset = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime

    /// Writes a line when a sensor's clock is set for the first time or set anew by a second or more.
    private func logClock(_ change: SensorClock.Change, _ clock: SensorClock, sensor: String, now: Double) {
        switch change {
        case .none: return
        case .first:
            writer?.write(JSONLine("state", t: now).str("state", "sensor-clock").str("note", sensor)
                .num("old", (clock.offset ?? 0) - launchOffset, 1))
        case .moved(let by):
            guard abs(by) >= 1 else { return }
            writer?.write(JSONLine("state", t: now).str("state", "sensor-clock").str("note", sensor).num("by", by, 1))
        }
    }

    private(set) var isRunning = false
    private(set) var motionMode = "off"

    override init() {
        super.init()
        locationManager.delegate = self
        sensorQueue.maxConcurrentOperationCount = 1
        sensorQueue.qualityOfService = .utility
        motionQueue.maxConcurrentOperationCount = 1
        motionQueue.qualityOfService = .userInitiated
    }

    var locationAuthorized: Bool {
        let s = locationManager.authorizationStatus
        return s == .authorizedWhenInUse || s == .authorizedAlways
    }

    func requestLocationPermission() {
        if locationManager.authorizationStatus == .notDetermined {
            locationManager.requestWhenInUseAuthorization()
        }
    }

    // MARK: Start / stop

    func start(options: Options, stepsSince: Date) {
        guard !isRunning else { return }
        isRunning = true

        // GPS: every fix, no distance filter, so the route has a point per second.
        // Indoors: only a rough fix (for the game's name), then GPS goes off to save battery.
        indoor = options.indoor
        locationStarted = Date().timeIntervalSince1970
        // (1.36.3) every game measures the sensors' clocks afresh
        motionQueue.addOperation { [weak self] in self?.motionClock = SensorClock() }
        sensorQueue.addOperation { [weak self] in self?.altClock = SensorClock() }
        locationManager.activityType = .fitness
        if indoor {
            locationManager.desiredAccuracy = kCLLocationAccuracyHundredMeters
            locationManager.distanceFilter = kCLDistanceFilterNone
        } else {
            locationManager.desiredAccuracy = options.gpsBest ? kCLLocationAccuracyBest : kCLLocationAccuracyNearestTenMeters
            locationManager.distanceFilter = options.gpsBest ? kCLDistanceFilterNone : 5
        }
        locationManager.allowsBackgroundLocationUpdates = true
        locationManager.startUpdatingLocation()

        // Compass (where the watch points; GPS course is where you move).
        if CLLocationManager.headingAvailable() {
            locationManager.headingFilter = 3
            locationManager.startUpdatingHeading()
        }

        // Barometer: height changes accurate to ~10 cm, far better than GPS height.
        if CMAltimeter.isRelativeAltitudeAvailable() {
            altimeter.startRelativeAltitudeUpdates(to: sensorQueue) { [weak self] data, _ in
                guard let self, let data else { return }
                // (1.36.3) this sensor counts from another year than the wrist sensor; its clock is measured by itself
                let now = Date().timeIntervalSince1970
                let change = self.altClock.note(ts: data.timestamp, now: now)
                self.logClock(change, self.altClock, sensor: "alt", now: now)
                let t = self.altClock.unix(data.timestamp)
                self.writer?.write(JSONLine("alt", t: t)
                    .num("rel", data.relativeAltitude.doubleValue, 2)
                    .num("p", data.pressure.doubleValue, 3))
            }
        }

        // Steps and cadence.
        if CMPedometer.isStepCountingAvailable() {
            pedometer.startUpdates(from: stepsSince) { [weak self] data, _ in
                guard let self, let data else { return }
                if let fd = self.fishing {
                    let cad = data.currentCadence?.doubleValue ?? 0
                    self.motionQueue.addOperation { fd.stepsPerSecond = cad }
                }
                self.writer?.write(JSONLine("ped", t: data.endDate.timeIntervalSince1970)
                    .num("steps", data.numberOfSteps.doubleValue, 0)
                    .num("dist", data.distance?.doubleValue, 1)
                    .num("cad", data.currentCadence?.doubleValue, 3)
                    .num("pace", data.currentPace?.doubleValue, 3)
                    .num("floors", data.floorsAscended?.doubleValue, 0))     // (1.36.0)
            }
        }

        // (indoors the wrist motion is also the action finder, so it runs even without wrist shots)
        fishingMode = options.fishing
        if options.fishing {
            var cfg = FishingDetector.Config.forSetup(sensitivity: options.sensitivity, watchOnRodHand: options.watchOnRodHand,
                                                      twoHanded: options.twoHandCast, castLevel: options.castLevel)
            if let t = options.taught { cfg.apply(taught: t) }          // (1.16.0) learned from your own casts and reeling
            let fd = FishingDetector(config: cfg)
            fd.onSwing = { [weak self] peak, limit in DispatchQueue.main.async { self?.onSwing?(peak, limit) } }
            fd.onCast = { [weak self] t, g in
                self?.writer?.write(JSONLine("cast", t: t).num("g", g, 2))
                DispatchQueue.main.async { self?.onCast?(t, g) }
            }
            fd.onReeling = { [weak self] on, t in DispatchQueue.main.async { self?.onReeling?(on, t) } }
            fd.onReelEnd = { [weak self] r in
                self?.writer?.write(JSONLine("reel", t: r.start).num("d", r.duration, 1).num("turns", r.turns, 0))
                DispatchQueue.main.async { self?.onReelEnd?(r) }
            }
            fishing = fd
        } else {
            fishing = nil
        }
        if options.wristShots || options.indoor || options.fishing {
            startMotion(sensitivity: options.sensitivity)
        }
        // (1.19.0) the microphone: only for shots, and only when asked for
        let useMic = options.micShots && options.wristShots && !options.fishing && ShotMic.permission == .granted
        fusion = ShotFusion(gun: options.gun, micOn: useMic)
        if useMic {
            let m = ShotMic()
            m.onSound = { [weak self] t, db in
                self?.motionQueue.addOperation { self?.fusion.addSound(t: t, db: db) }
            }
            mic = m
            let gun = options.gun
            m.start { [weak self] ok, _ in
                self?.writer?.write(JSONLine("state", t: Date().timeIntervalSince1970).str("state", ok ? "mic-on" : "mic-failed")
                    .str("gun", gun?.name).str("mode", gun?.kindText).num("gunDB", gun?.soundDB, 1))
            }
        }
    }

    func stop() {
        guard isRunning else { return }
        isRunning = false
        locationManager.stopUpdatingLocation()
        locationManager.stopUpdatingHeading()
        locationManager.allowsBackgroundLocationUpdates = false
        altimeter.stopRelativeAltitudeUpdates()
        pedometer.stopUpdates()
        batchedManager?.stopAccelerometerUpdates()
        batchedManager = nil
        if motionManager.isAccelerometerActive { motionManager.stopAccelerometerUpdates() }
        mic?.stop()
        mic = nil
        motionQueue.addOperation { [weak self] in
            self?.fishing?.finish(at: Date().timeIntervalSince1970)
            self?.releaseRecoils(before: .infinity)
            self?.flushMotion()
        }
        motionQueue.waitUntilAllOperationsAreFinished()
        flushRouteBatch()
    }

    // MARK: Wrist motion

    private func startMotion(sensitivity: Int) {
        // 800 Hz on Series 8 / Ultra and newer (needs a running workout session).
        // (1.17.0) Settings › Power › Fast wrist sensor off: 100 readings a second instead of 800
        if WatchSettings.fastMotion && CMBatchedSensorManager.isAccelerometerSupported {
            let manager = CMBatchedSensorManager()
            batchedManager = manager
            let det = makeDetector(hz: 800, sensitivity: sensitivity)
            motionMode = "batched800"
            manager.startAccelerometerUpdates { [weak self] batch, _ in
                guard let self, let batch else { return }
                let now = Date().timeIntervalSince1970      // when the batch arrived, before it waits in the queue
                self.motionQueue.addOperation {
                    // (1.36.3) the newest reading of the batch arrived with the least delay: it sets the clock.
                    // The detector itself runs on the sensor's own stamps; what it finds is turned into clock time.
                    if let last = batch.last {
                        let change = self.motionClock.note(ts: last.timestamp, now: now)
                        self.logClock(change, self.motionClock, sensor: "motion", now: now)
                    }
                    for d in batch {
                        det.process(t: d.timestamp, x: d.acceleration.x, y: d.acceleration.y, z: d.acceleration.z)
                    }
                }
            }
        } else if motionManager.isAccelerometerAvailable {
            let det = makeDetector(hz: 100, sensitivity: sensitivity)
            motionMode = "motion100"
            motionManager.accelerometerUpdateInterval = 1.0 / 100.0
            motionManager.startAccelerometerUpdates(to: motionQueue) { [weak self] d, _ in
                guard let self, let d else { return }
                let now = Date().timeIntervalSince1970
                let change = self.motionClock.note(ts: d.timestamp, now: now)
                self.logClock(change, self.motionClock, sensor: "motion", now: now)
                det.process(t: d.timestamp, x: d.acceleration.x, y: d.acceleration.y, z: d.acceleration.z)
            }
        }
    }

    private func makeDetector(hz: Double, sensitivity: Int) -> RecoilDetector {
        let det = RecoilDetector(config: .forRate(hz, sensitivity: sensitivity))
        // (1.36.3) the detector works in the sensor's own time; each thing it reports is turned into clock time here
        det.onBody = { [weak self] ts, rms, x, y, z in
            guard let self else { return }
            self.fishing?.process(t: self.motionClock.unix(ts), rms: rms, x: x, y: y, z: z)
            self.onBodyWindow?(rms, x, y, z)
        }
        det.onRecoil = { [weak self] ts, g in
            guard let self else { return }
            if self.fishingMode { return }          // (a cast is not a shot)
            let t = self.motionClock.unix(ts)
            // (1.18.1) held back a second: a tap on the screen jolts the watch like a shot, and is then left out
            // (1.19.0) and paired with the microphone's sound of the shot
            self.fusion.addKick(t: t, g: g)
        }
        det.onWindow = { [weak self] ts, rms, act in
            // runs on motionQueue: ten 0.1 s windows per log line
            guard let self else { return }
            let t = self.motionClock.unix(ts)
            self.releaseRecoils(before: t - 1.0)
            if self.motionRMS.isEmpty { self.motionRMSStart = t; self.motionAct.removeAll(keepingCapacity: true) }
            self.motionRMS.append(rms)
            self.motionAct.append(act)
            if self.motionRMS.count >= 10 { self.flushMotion() }
        }
        detector = det
        return det
    }

    private func flushMotion() {
        guard !motionRMS.isEmpty else { return }
        writer?.write(JSONLine("mot", t: motionRMSStart).num("hz", 10, 0).nums("rms", motionRMS, 3).nums("act", motionAct, 3))
        motionRMS.removeAll(keepingCapacity: true)
        motionAct.removeAll(keepingCapacity: true)
    }

    // MARK: CLLocationManagerDelegate

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        for l in locations {
            writer?.write(JSONLine("loc", t: l.timestamp.timeIntervalSince1970)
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
        if indoor {
            // one usable fix (or two minutes of trying) is enough indoors
            let usable = locations.contains { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 250 }
            if usable || Date().timeIntervalSince1970 - locationStarted > 120 {
                manager.stopUpdatingLocation()
                writer?.write(JSONLine("state", t: Date().timeIntervalSince1970).str("state", "gps-off").str("note", "indoor"))
            }
            return
        }
        let good = locations.filter { $0.horizontalAccuracy >= 0 && $0.horizontalAccuracy <= 50 }
        routeBatch.append(contentsOf: good)
        if routeBatch.count >= 10 { flushRouteBatch() }
        if let last = locations.last {
            DispatchQueue.main.async { self.onLocation?(last) }
        }
    }

    private func flushRouteBatch() {
        guard !routeBatch.isEmpty else { return }
        let batch = routeBatch
        routeBatch.removeAll()
        DispatchQueue.main.async { self.onRouteLocations?(batch) }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateHeading newHeading: CLHeading) {
        let t = newHeading.timestamp.timeIntervalSince1970
        guard t - lastHeadingLog >= 0.5, newHeading.headingAccuracy >= 0 else { return }
        lastHeadingLog = t
        writer?.write(JSONLine("hdg", t: t)
            .num("mag", newHeading.magneticHeading, 1)
            .num("tru", newHeading.trueHeading >= 0 ? newHeading.trueHeading : nil, 1)
            .num("acc", newHeading.headingAccuracy, 1))
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        // kCLErrorLocationUnknown is temporary; anything else is logged
        if let e = error as? CLError, e.code == .locationUnknown { return }
        writer?.write(JSONLine("state", t: Date().timeIntervalSince1970).str("state", "gps-error").str("note", error.localizedDescription))
    }
}
