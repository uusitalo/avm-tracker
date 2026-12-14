import Foundation
import Combine
import HealthKit
import CoreLocation
import CoreMotion
import WatchKit

/// Runs one recording ("game day"): the HealthKit workout session that keeps the
/// app alive and the heart-rate sensor in workout mode, plus every other sensor,
/// all written to one crash-safe log file.
final class WorkoutManager: NSObject, ObservableObject {
    static let shared = WorkoutManager()

    enum Phase: Equatable { case idle, starting, running, paused, ending, summary }

    // MARK: Published state for the UI

    @Published private(set) var phase: Phase = .idle
    @Published private(set) var activity: ActivityKind = .airsoft
    @Published private(set) var sessionName = ""
    @Published private(set) var sessionID: String?
    @Published private(set) var startDate: Date?
    @Published private(set) var heartRate: Double = 0
    @Published private(set) var heartRateDate: Date?
    @Published private(set) var activeEnergy: Double = 0
    @Published private(set) var healthDistance: Double = 0
    @Published private(set) var gpsAccuracy: Double?
    @Published private(set) var lastFixDate: Date?
    // (1.19.1) the full route is not published (it changed every second and redrew every page);
    // the map gets a light copy (≤ 500 points) every 5 s instead
    private(set) var track: [CLLocationCoordinate2D] = []
    @Published private(set) var mapTrack: [CLLocationCoordinate2D] = []
    /// (1.35.6) where you are now, for the map's own zoom (the map centres here at the chosen height)
    @Published private(set) var mapCenter: CLLocationCoordinate2D?
    private var mapTrackAt = Date.distantPast
    @Published private(set) var inRound = false
    @Published private(set) var roundNumber = 0
    @Published private(set) var roundStart: Date?
    @Published private(set) var wristShots = 0
    @Published private(set) var roundWristShots = 0
    @Published private(set) var markerCounts: [String: Int] = [:]
    @Published private(set) var lastMarkerText: String?
    @Published private(set) var summary: SessionSummary?
    /// (1.33.0) For the summary's heart-rate line: the readings, the rounds, the kills and hits.
    struct SummaryChart {
        var hr: [(t: Double, bpm: Double, zone: Int)] = []
        var rounds: [(start: Double, end: Double, n: Int)] = []
        var marks: [(t: Double, type: String)] = []
    }
    @Published private(set) var summaryChart: SummaryChart?

    /// (1.33.0) The map's route in pieces, each in the heart-rate zone you were in there; and where kills and hits were.
    struct MapRun: Identifiable { let id: Int; let zone: Int; let coords: [CLLocationCoordinate2D] }
    struct MapMark: Identifiable { let id: Int; let type: MarkerType; let coord: CLLocationCoordinate2D }
    @Published private(set) var mapRuns: [MapRun] = []
    @Published private(set) var mapMarks: [MapMark] = []
    private var trackZones: [Int] = []
    @Published var errorMessage: String?
    /// (1.32.0) The log could not be written (watch storage full?) – shown on the recording pages until it saves again.
    @Published private(set) var logNotSaving = false
    // (1.10.0) rounds and team while recording
    @Published private(set) var liveRounds: [LiveRound] = []
    @Published private(set) var team: Team = .none
    @Published private(set) var roundUndo: RoundUndo?
    // (1.19.0) round timer ("Hey Siri, round timer 40 minutes in AVM Tracker")
    @Published private(set) var timerEnd: Date?
    @Published private(set) var timerMinutes = 0
    private var timerTick: Timer?
    private var timerAlerted: Set<Int> = []
    /// (1.17.0) Battery at the start of the recording and now (0…1; nil when the watch does not tell).
    @Published private(set) var batteryStart: Double?
    @Published private(set) var batteryNow: Double?
    private var lastBatteryLog = Date.distantPast

    private func readBattery() -> Double? {
        let d = WKInterfaceDevice.current()
        d.isBatteryMonitoringEnabled = true
        let v = Double(d.batteryLevel)
        return v >= 0 ? v : nil
    }

    /// Every 5 minutes: the battery level into the log.
    private func logBattery(force: Bool = false) {
        guard force || Date().timeIntervalSince(lastBatteryLog) >= 300 else { return }
        lastBatteryLog = Date()
        guard let v = readBattery() else { return }
        batteryNow = v
        if batteryStart == nil { batteryStart = v }
        writer?.write(JSONLine("bat", t: Date().timeIntervalSince1970).num("level", v, 2))
    }
    // (1.14.0) fishing
    @Published private(set) var casts = 0
    @Published private(set) var lastCast: Date?
    @Published private(set) var reelSeconds = 0.0          // finished reeling spells
    @Published private(set) var reelTurns = 0.0
    @Published private(set) var reelingSince: Date?        // reeling right now
    @Published private(set) var swing: Double = 0          // (1.15.1) the hardest movement of the last second, g
    @Published private(set) var swingBest: Double = 0      // … of the last 10 s
    @Published private(set) var castLimit: Double = 0.55
    private var swingHistory: [Double] = []

    /// One round as the watch shows it.
    struct LiveRound: Identifiable, Equatable {
        var n: Int
        var start: Date
        var end: Date?
        var team: Team
        var result: String?         // won, lost, draw
        var kills = 0
        var hits = 0
        var shots = 0
        var id: Int { n }
    }

    /// The last round button press, for "Undo" (15 s).
    struct RoundUndo: Equatable {
        var started: Bool           // true: a round was started; false: one was ended
        var n: Int
        var at: Date
    }

    var maxHR: Double { Double(WatchSettings.maxHR) }

    // MARK: Internals

    let healthStore = HKHealthStore()
    private var session: HKWorkoutSession?
    private var builder: HKLiveWorkoutBuilder?
    private var routeBuilder: HKWorkoutRouteBuilder?
    private let routeGroup = DispatchGroup()
    private var hrQuery: HKAnchoredObjectQuery?
    private let sensors = SensorHub()
    private var writer: LogWriter?
    private var timer: Timer?
    private var lastStatLog = Date.distantPast
    private var lastTrackFix: CLLocation?
    private var housekeepingDone = false
    private let bpmUnit = HKUnit.count().unitDivided(by: .minute())

    override init() {
        super.init()
        team = WatchSettings.team
        sensors.onLocation = { [weak self] loc in self?.handleLocation(loc) }
        sensors.onRouteLocations = { [weak self] locs in self?.addRouteLocations(locs) }
        sensors.onCast = { [weak self] t, _ in
            guard let self else { return }
            self.casts += 1
            self.lastCast = Date(timeIntervalSince1970: t)
            WKInterfaceDevice.current().play(.click)
        }
        sensors.onSwing = { [weak self] peak, limit in
            guard let self else { return }
            self.swing = peak
            self.castLimit = limit
            self.swingHistory.append(peak)
            if self.swingHistory.count > 10 { self.swingHistory.removeFirst() }
            self.swingBest = self.swingHistory.max() ?? 0
        }
        sensors.onReeling = { [weak self] on, t in self?.reelingSince = on ? Date(timeIntervalSince1970: t) : nil }
        sensors.onReelEnd = { [weak self] r in
            self?.reelSeconds += r.duration
            self?.reelTurns += r.turns
        }
        sensors.onRecoil = { [weak self] _, _ in
            guard let self else { return }
            self.wristShots += 1
            if self.inRound { self.roundWristShots += 1 }
        }
    }

    // MARK: Authorization

    private func requestAuthorization() async {
        let share: Set<HKSampleType> = [HKObjectType.workoutType(), HKSeriesType.workoutRoute()]
        let basic: Set<HKObjectType> = [
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
        ]
        // (1.36.0) what else the Watch measures during a game: blood oxygen, effort, noise level…
        let read: Set<HKObjectType> = basic.union(HealthExtrasReader.readTypes)
        do {
            try await healthStore.requestAuthorization(toShare: share, read: read)
        } catch {
            await MainActor.run { self.errorMessage = String(localized: "Health access: \(error.localizedDescription)") }
        }
    }

    // MARK: Start

    func start(_ kind: ActivityKind) {
        guard phase == .idle || phase == .summary else { return }
        phase = .starting
        errorMessage = nil
        summary = nil
        sensors.requestLocationPermission()
        Task { @MainActor in
            await self.requestAuthorization()
            do {
                try self.beginSession(kind)
            } catch {
                self.errorMessage = error.localizedDescription
                self.phase = .idle
            }
        }
    }

    private func beginSession(_ kind: ActivityKind) throws {
        let config = HKWorkoutConfiguration()
        config.activityType = Self.healthType(kind)
        config.locationType = kind.isIndoor ? .indoor : .outdoor

        let session = try HKWorkoutSession(healthStore: healthStore, configuration: config)
        let builder = session.associatedWorkoutBuilder()
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: config)
        session.delegate = self
        builder.delegate = self

        let start = Date()
        let id = UUID().uuidString
        let writer = try LogWriter(url: SessionFiles.url(for: id))
        let name = Self.defaultName(kind, start)

        var h = SessionHeader(id: id, activity: kind.rawValue, name: name, start: start.timeIntervalSince1970)
        let device = WKInterfaceDevice.current()
        h.app = "\(AppInfo.name) \(AppInfo.versionWithBuild)"
        h.device = device.name
        h.model = Self.hardwareModel()
        h.os = "watchOS \(device.systemVersion)"
        let team = WatchSettings.team
        h.team = team == .none ? nil : team.rawValue
        h.tz = TimeZone.current.identifier
        h.tzOffset = TimeZone.current.secondsFromGMT(for: start)
        h.maxHR = maxHR
        h.source = "watch"
        if kind.isIndoor { h.indoor = true }
        if kind == .fishing {
            writer.write(JSONLine("state", t: start.timeIntervalSince1970).str("state", "fishing-setup")
                .str("note", "watch \(Self.wristName), rod \(WatchSettings.rodHand), \(WatchSettings.twoHandCast ? "two-hand" : "one-hand") cast"))
        }
        if WatchSettings.wristShots || kind.isIndoor || kind == .fishing {
            h.motion = CMBatchedSensorManager.isAccelerometerSupported ? "batched800" : "motion100"
        } else {
            h.motion = "off"
        }
        writer.write(h.line)
        writer.flush()

        self.session = session
        self.builder = builder
        self.writer = writer
        sensors.writer = writer
        UserDefaults.standard.set(id, forKey: WatchSettings.Keys.activeSession)

        resetLiveState()
        self.team = WatchSettings.team
        sessionID = id
        sessionName = name
        activity = kind
        startDate = start

        session.startActivity(with: start)
        builder.beginCollection(withStart: start) { [weak self] ok, error in
            if !ok, let error {
                DispatchQueue.main.async { self?.errorMessage = error.localizedDescription }
            }
        }
        routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)
        startHeartRateQuery(from: start)
        startTimer()
        if WatchSettings.phoneCompass { PhoneLink.shared.sendCommand("start", id: id, name: name, indoor: kind.isIndoor) }
        WidgetBridge.update {
            $0.recording = true
            $0.recordingStart = start.timeIntervalSince1970
            $0.recordingName = name
            $0.inRound = false
            $0.roundNumber = 0
            $0.roundStart = nil
        }
        WKInterfaceDevice.current().play(.start)
    }

    private func resetLiveState() {
        LiveFeed.shared.reset()
        logNotSaving = false
        heartRate = 0
        heartRateDate = nil
        activeEnergy = 0
        healthDistance = 0
        gpsAccuracy = nil
        lastFixDate = nil
        track = []
        trackZones = []
        mapTrack = []
        mapCenter = nil
        mapRuns = []
        mapMarks = []
        mapTrackAt = .distantPast
        lastTrackFix = nil
        inRound = false
        roundNumber = 0
        roundStart = nil
        wristShots = 0
        roundWristShots = 0
        markerCounts = [:]
        lastMarkerText = nil
        liveRounds = []
        roundUndo = nil
        batteryStart = nil
        batteryNow = nil
        lastBatteryLog = .distantPast
        casts = 0
        lastCast = nil
        reelSeconds = 0
        reelTurns = 0
        reelingSince = nil
        summary = nil
        summaryChart = nil
        lastStatLog = Date()
        clearTimer()
    }

    private func sensorOptions() -> SensorHub.Options {
        SensorHub.Options(gpsBest: WatchSettings.gpsBest,
                          wristShots: WatchSettings.wristShots,
                          sensitivity: WatchSettings.shotSensitivity,
                          indoor: activity.isIndoor,
                          fishing: activity == .fishing,
                          watchOnRodHand: Self.watchOnRodHand,
                          twoHandCast: WatchSettings.twoHandCast,
                          castLevel: WatchSettings.castLevel,
                          taught: WatchSettings.taught,
                          micShots: WatchSettings.micShots,
                          gun: WatchSettings.activeGun)
    }

    // MARK: Live controls

    func elapsed(at date: Date) -> TimeInterval {
        builder?.elapsedTime(at: date) ?? 0
    }

    func pause() { session?.pause() }
    func resume() { session?.resume() }

    func mark(_ type: MarkerType, by: String = "button") {
        sensors.noteTouch()          // (1.18.1) a tap jolts the watch: not a wrist shot
        guard phase == .running || phase == .paused else { return }
        let now = Date()
        writer?.write(JSONLine("mark", t: now.timeIntervalSince1970).str("type", type.rawValue).str("by", by))
        markerCounts[type.rawValue, default: 0] += 1
        if type == .kill || type == .hit, let c = track.last {
            mapMarks.append(MapMark(id: mapMarks.count, type: type, coord: c))
        }
        if inRound, let i = liveRounds.indices.last, liveRounds[i].end == nil {
            if type == .kill { liveRounds[i].kills += 1 }
            if type == .hit { liveRounds[i].hits += 1 }
        }
        lastMarkerText = "\(type.title) · \(Self.clock.string(from: now))"
        // (1.19.0) a Highlight also marks the action cameras (GoPro HiLight), through the iPhone
        if type == .highlight && WatchSettings.cameraHighlight { PhoneLink.shared.camera("hilight") }
        WKInterfaceDevice.current().play(type == .hit ? .failure : .click)
        let event = HKWorkoutEvent(type: .marker, dateInterval: DateInterval(start: now, duration: 0),
                                   metadata: ["AVMMarker": type.rawValue])
        builder?.addWorkoutEvents([event]) { _, _ in }
    }

    // MARK: Round timer (1.19.0)

    /// Seconds left on the round timer (negative: over time); nil when no timer runs.
    func timerLeft(at date: Date = Date()) -> TimeInterval? { timerEnd.map { $0.timeIntervalSince(date) } }

    /// Starts a round timer of `minutes`. If no round is going, GAME ON starts one too.
    func setRoundTimer(minutes: Int, by: String = "button") {
        guard phase == .running || phase == .paused, minutes > 0 else { return }
        if !inRound { toggleRound(timer: false) }
        let now = Date()
        timerMinutes = minutes
        timerEnd = now.addingTimeInterval(Double(minutes) * 60)
        timerAlerted = []
        writer?.write(JSONLine("timer", t: now.timeIntervalSince1970).int("min", minutes).int("n", roundNumber).str("by", by))
        startTimerTick()
        WKInterfaceDevice.current().play(.start)
    }

    func stopRoundTimer(by: String = "button") {
        guard timerEnd != nil else { return }
        writer?.write(JSONLine("timer", t: Date().timeIntervalSince1970).int("min", 0).int("n", roundNumber).str("by", by))
        clearTimer()
    }

    private func clearTimer() {
        timerEnd = nil
        timerMinutes = 0
        timerTick?.invalidate()
        timerTick = nil
    }

    private func startTimerTick() {
        timerTick?.invalidate()
        let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in self?.timerStep() }
        RunLoop.main.add(t, forMode: .common)
        timerTick = t
    }

    /// Buzzes at 5 min and 1 min left, every second of the last 10, and three long ones at zero.
    private func timerStep() {
        guard let left = timerLeft() else { return }
        let s = Int(left.rounded(.up))
        func once(_ key: Int, _ f: () -> Void) { if !timerAlerted.contains(key) { timerAlerted.insert(key); f() } }
        let dev = WKInterfaceDevice.current()
        if s == 300 && timerMinutes > 5 { once(300) { dev.play(.notification) } }
        if s == 60 && timerMinutes > 1 { once(60) { dev.play(.notification); DispatchQueue.main.asyncAfter(deadline: .now() + 0.7) { dev.play(.notification) } } }
        if s <= 10 && s >= 1 { once(s) { dev.play(.click) } }
        if s <= 0 {
            once(0) {
                writer?.write(JSONLine("timer", t: Date().timeIntervalSince1970).str("state", "time-up").int("n", roundNumber))
                for i in 0..<3 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.9) { dev.play(.stop) } }
            }
            // the timer stays on screen as over-time until GAME OVER; the tick is no longer needed
            if s < -2 { timerTick?.invalidate(); timerTick = nil }
        }
    }

    func toggleRound() { toggleRound(timer: true) }

    /// (1.35.5) A round can only start once the session is really running (a second or so after the start).
    var canToggleRound: Bool { phase == .running || phase == .paused }

    /// "Game on" / "Game over" (Finnish: "Peli käy" / "Peli ohi").
    private func toggleRound(timer: Bool) {
        sensors.noteTouch()          // (1.18.1) a tap jolts the watch: not a wrist shot
        guard phase == .running || phase == .paused else { return }
        let now = Date()
        if inRound, let start = roundStart {
            writer?.write(JSONLine("round", t: now.timeIntervalSince1970).str("state", "end").int("n", roundNumber))
            let event = HKWorkoutEvent(type: .segment, dateInterval: DateInterval(start: start, end: max(start, now)),
                                       metadata: ["AVMRound": roundNumber])
            builder?.addWorkoutEvents([event]) { _, _ in }
            inRound = false
            roundStart = nil
            if let i = liveRounds.indices.last, liveRounds[i].end == nil {
                liveRounds[i].end = now
                liveRounds[i].shots = roundWristShots
            }
            roundUndo = RoundUndo(started: false, n: roundNumber, at: now)
            WidgetBridge.update { $0.inRound = false; $0.roundStart = nil }
            WKInterfaceDevice.current().play(.stop)
            clearTimer()             // (1.19.0) the round's timer ends with it
        } else {
            roundNumber += 1
            roundStart = now
            inRound = true
            roundWristShots = 0
            writer?.write(JSONLine("round", t: now.timeIntervalSince1970).str("state", "start").int("n", roundNumber)
                .str("team", team.rawValue))
            liveRounds.append(LiveRound(n: roundNumber, start: now, end: nil, team: team, result: nil))
            roundUndo = RoundUndo(started: true, n: roundNumber, at: now)
            let n = roundNumber
            WidgetBridge.update { $0.inRound = true; $0.roundNumber = n; $0.roundStart = now.timeIntervalSince1970 }
            WKInterfaceDevice.current().play(.start)
            // (1.19.0) Settings › Round length: every round gets its timer
            if timer, WatchSettings.roundMinutes > 0 { setRoundTimer(minutes: WatchSettings.roundMinutes, by: "default") }
        }
    }

    /// (1.15.0) The wrist the watch is worn on, from the watch's own settings (Settings › General › Orientation).
    static var wristName: String { WKInterfaceDevice.current().wristLocation == .left ? "left" : "right" }
    static var watchOnRodHand: Bool { wristName == WatchSettings.rodHand }

    /// (1.16.0) The teaching mode during a fishing recording: listens to the wrist's movement, then puts the new limits in use.
    var isFishingNow: Bool { activity == .fishing && (phase == .running || phase == .paused) }
    func tapBody(_ f: ((Double, Double, Double, Double) -> Void)?) { sensors.onBodyWindow = f }
    func applyTaught(_ t: FishingTeaching) { sensors.applyTaught(t) }

    /// (1.14.0) Fishing: a cast the watch missed (+1) or counted wrongly (−1, the newest one).
    func adjustCasts(_ delta: Int) {
        sensors.noteTouch()          // (1.18.1) a tap jolts the watch: not a wrist shot
        guard phase == .running || phase == .paused else { return }
        let now = Date()
        if delta > 0 {
            writer?.write(JSONLine("cast", t: now.timeIntervalSince1970).num("g", 0, 2).str("by", "manual"))
            casts += 1
            lastCast = now
        } else if casts > 0 {
            writer?.write(JSONLine("cast", t: now.timeIntervalSince1970).num("g", 0, 2).str("by", "undo"))
            casts -= 1
        }
        WKInterfaceDevice.current().play(.click)
    }

    /// (1.10.0) Takes back the last round button press (a wrong tap): the round never started, or it goes on.
    func undoRound() {
        sensors.noteTouch()          // (1.18.1) a tap jolts the watch: not a wrist shot
        guard let u = roundUndo, phase == .running || phase == .paused, Date().timeIntervalSince(u.at) <= 15 else { roundUndo = nil; return }
        let now = Date().timeIntervalSince1970
        if u.started, inRound, roundNumber == u.n {
            clearTimer()             // (1.19.0) an undone round takes its timer with it
            writer?.write(JSONLine("round", t: now).str("state", "cancel-start").int("n", u.n))
            if liveRounds.last?.n == u.n { liveRounds.removeLast() }
            roundNumber = max(0, u.n - 1)
            inRound = false
            roundStart = nil
            let n = roundNumber
            WidgetBridge.update { $0.inRound = false; $0.roundStart = nil; $0.roundNumber = n }
        } else if !u.started, !inRound, let i = liveRounds.indices.last, liveRounds[i].n == u.n {
            writer?.write(JSONLine("round", t: now).str("state", "cancel-end").int("n", u.n))
            liveRounds[i].end = nil
            liveRounds[i].result = nil
            let start = liveRounds[i].start
            inRound = true
            roundStart = start
            WidgetBridge.update { $0.inRound = true; $0.roundNumber = u.n; $0.roundStart = start.timeIntervalSince1970 }
        }
        roundUndo = nil
        WKInterfaceDevice.current().play(.retry)
    }

    /// (1.10.0) How a round went: "won", "lost" or "draw" (the same again takes it away).
    func setRoundResult(_ n: Int, _ result: String) {
        sensors.noteTouch()          // (1.18.1) a tap jolts the watch: not a wrist shot
        guard phase == .running || phase == .paused, let i = liveRounds.firstIndex(where: { $0.n == n }) else { return }
        let new: String? = liveRounds[i].result == result ? nil : result
        liveRounds[i].result = new
        writer?.write(JSONLine("round", t: Date().timeIntervalSince1970).str("state", "result").int("n", n).str("result", new ?? ""))
        WKInterfaceDevice.current().play(.click)
    }

    /// (1.10.0) Change team while recording (teams are often mixed between rounds). Also the team for next time.
    func setTeam(_ t: Team) {
        sensors.noteTouch()          // (1.18.1) a tap jolts the watch: not a wrist shot
        guard t != team else { return }
        team = t
        UserDefaults.standard.set(t.rawValue, forKey: WatchSettings.Keys.team)
        if phase == .running || phase == .paused {
            writer?.write(JSONLine("team", t: Date().timeIntervalSince1970).str("team", t.rawValue))
            // a round already going is played for the new team from now on
            if inRound, let i = liveRounds.indices.last, liveRounds[i].end == nil { liveRounds[i].team = t }
        }
        WKInterfaceDevice.current().play(.click)
    }

    /// Logged when the sync clock page is shown/hidden, so the editor knows
    /// where to look for the flashes in the footage.
    func logSync(open: Bool) {
        guard phase == .running || phase == .paused else { return }
        writer?.write(JSONLine("state", t: Date().timeIntervalSince1970).str("state", open ? "sync-open" : "sync-close"))
    }

    // MARK: End

    /// `by` (1.36.2): what asked for the end ("hold", "end-button"…) – written in the log, so a game that ended by
    /// surprise can be explained afterwards.
    func end(by: String = "app") {
        guard session != nil, phase == .running || phase == .paused else { return }
        if inRound { toggleRound() }
        writer?.write(JSONLine("state", t: Date().timeIntervalSince1970).str("state", "end-by").str("note", by))
        phase = .ending
        sensors.stop()
        if let id = sessionID { PhoneLink.shared.sendCommand("stop", id: id, name: sessionName) }
        LiveFeed.shared.sendEnded(id: sessionID)
        session?.end()
    }

    /// (1.33.0) About 120 heart-rate points, the rounds and the kills/hits of a finished game.
    static func chart(of s: Session) -> SummaryChart {
        var c = SummaryChart()
        let hr = s.heartRate
        if hr.count > 1 {
            let step = max(1, hr.count / 120)
            c.hr = stride(from: 0, to: hr.count, by: step).map { (hr[$0].t, hr[$0].bpm, HRZones.zone(bpm: hr[$0].bpm, maxHR: s.maxHR)) }
        }
        var open: (Double, Int)?
        for r in s.rounds.sorted(by: { $0.t < $1.t }) {
            if r.state == "start" { open = (r.t, r.n) }
            else if r.state == "end", let o = open { c.rounds.append((o.0, r.t, o.1)); open = nil }
        }
        if let o = open { c.rounds.append((o.0, s.endTime, o.1)) }
        c.marks = s.markers.filter { $0.type == "kill" || $0.type == "hit" }.map { ($0.t, $0.type) }
        return c
    }

    func dismissSummary() {
        phase = .idle
        summary = nil
    }

    private func finish(endDate: Date) {
        guard let builder else { return }
        stopTimer()
        if let q = hrQuery { healthStore.stop(q); hrQuery = nil }
        let start = startDate ?? endDate
        builder.endCollection(withEnd: endDate) { [weak self] _, _ in
            builder.finishWorkout { workout, error in
                guard let self else { return }
                if let error {
                    DispatchQueue.main.async { self.errorMessage = String(localized: "Workout not saved to Health: \(error.localizedDescription)") }
                }
                self.finishRoute(workout: workout) {
                    self.fetchFinalHeartRate(from: start, to: endDate) {
                        // (1.36.0) and everything else Health measured during the game, for the video's health meters
                        HealthExtrasReader.read(self.healthStore, from: start, to: endDate, timeout: 8) { lines in
                            for l in lines { self.writer?.write(l) }
                            if let workout { for l in HealthExtrasReader.weather(of: workout) { self.writer?.write(l) } }
                            self.closeLog(endDate: endDate, workout: workout)
                        }
                    }
                }
            }
        }
    }

    private func finishRoute(workout: HKWorkout?, then: @escaping () -> Void) {
        guard let workout, let rb = routeBuilder else { then(); return }
        routeGroup.notify(queue: .main) {
            rb.finishRoute(with: workout, metadata: nil) { _, _ in then() }
        }
    }

    /// After the workout, read every heart-rate value Health stored for it —
    /// including the individual values inside series samples, which the live
    /// readings and Health's own export can miss.
    private func fetchFinalHeartRate(from: Date, to: Date, then: @escaping () -> Void) {
        let predicate = HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-5), end: to.addingTimeInterval(5), options: [])
        var lines: [JSONLine] = []
        var finished = false
        let lock = NSLock()
        let complete: () -> Void = { [weak self] in
            lock.lock()
            if finished { lock.unlock(); return }
            finished = true
            let out = lines
            lock.unlock()
            for l in out { self?.writer?.write(l) }
            then()
        }
        let query = HKQuantitySeriesSampleQuery(quantityType: HKQuantityType(.heartRate), predicate: predicate) {
            [weak self] _, quantity, interval, _, done, error in
            guard let self else { complete(); return }
            if let quantity, let interval {
                let bpm = quantity.doubleValue(for: self.bpmUnit)
                lock.lock()
                lines.append(JSONLine("hr", t: interval.start.timeIntervalSince1970)
                    .num("e", interval.end.timeIntervalSince1970, 3)
                    .num("bpm", bpm, 1)
                    .str("src", "series"))
                lock.unlock()
            }
            if done || error != nil { complete() }
        }
        healthStore.execute(query)
        // never hang the end screen on Health
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { complete() }
    }

    private func closeLog(endDate: Date, workout: HKWorkout?) {
        // (1.18.5) the last write + flush of a long log and the summary are done
        // in the background, so the summary and its Done button react at once.
        let w = writer
        let endLine = JSONLine("end", t: endDate.timeIntervalSince1970)
            .num("kcal", activeEnergy > 0 ? activeEnergy : nil, 1)
            .num("dist", healthDistance > 0 ? healthDistance : nil, 1)
            .str("workout", workout?.uuid.uuidString)
        let url = w?.url
        writer = nil
        sensors.writer = nil
        logNotSaving = false
        session = nil
        builder = nil
        routeBuilder = nil
        UserDefaults.standard.removeObject(forKey: WatchSettings.Keys.activeSession)
        phase = .summary
        WKInterfaceDevice.current().play(.success)
        // (1.36.2) and two more, so a game that ended without you meaning it is felt on the wrist
        for i in 1...2 { DispatchQueue.main.asyncAfter(deadline: .now() + Double(i) * 0.9) { WKInterfaceDevice.current().play(.stop) } }
        WidgetBridge.update { $0.recording = false; $0.inRound = false; $0.roundStart = nil }

        let id = sessionID, name = sessionName
        SessionFiles.io.async {
            w?.write(endLine)
            w?.close()
            guard let url, let id else { return }
            DispatchQueue.main.async { PhoneLink.shared.send(url, id: id, name: name) }
            let session = try? Session.load(from: url)
            let s = session?.summary()
            let chart = session.map(Self.chart(of:))
            DispatchQueue.main.async {
                // only if the summary for this game is still on screen
                if self.sessionID == id, self.phase == .summary { self.summary = s; self.summaryChart = chart }
                if let s { WidgetBridge.update { $0.last = WidgetSnapshot.Game(s) } }
            }
        }
    }

    // MARK: Recovery after a crash / app restart during a workout

    func recover() {
        healthStore.recoverActiveWorkoutSession { [weak self] session, _ in
            guard let self, let session else { return }
            DispatchQueue.main.async { self.attachRecovered(session) }
        }
    }

    private func attachRecovered(_ session: HKWorkoutSession) {
        let builder = session.associatedWorkoutBuilder()
        session.delegate = self
        builder.delegate = self
        builder.dataSource = HKLiveWorkoutDataSource(healthStore: healthStore, workoutConfiguration: session.workoutConfiguration)
        self.session = session
        self.builder = builder
        resetLiveState()

        let start = session.startDate ?? Date()
        startDate = start
        var id = UserDefaults.standard.string(forKey: WatchSettings.Keys.activeSession)
        if let existing = id, let w = try? LogWriter(url: SessionFiles.url(for: existing)) {
            writer = w
            if let s = try? Session.load(from: w.url) {
                // restore what the UI showed before the crash
                sessionName = s.header.name
                activity = ActivityKind(rawValue: s.header.activity) ?? .airsoft
                // (1.10.0) rounds with undo, results and teams, as the log has them
                let ivs = s.roundIntervals
                let openN = Self.openRound(s.rounds)
                roundNumber = ivs.map(\.n).max() ?? 0
                team = Team(rawValue: s.team(at: Date().timeIntervalSince1970) ?? "") ?? Team.none
                liveRounds = ivs.map { iv in
                    LiveRound(n: iv.n, start: Date(timeIntervalSince1970: iv.start),
                              end: iv.n == openN ? nil : Date(timeIntervalSince1970: iv.end),
                              team: Team(rawValue: iv.team ?? "") ?? Team.none, result: iv.result,
                              kills: s.markers.filter { $0.type == "kill" && $0.t >= iv.start && $0.t <= iv.end }.count,
                              hits: s.markers.filter { $0.type == "hit" && $0.t >= iv.start && $0.t <= iv.end }.count,
                              shots: s.recoils.filter { $0.t >= iv.start && $0.t <= iv.end }.count)
                }
                if let n = openN, let r = liveRounds.first(where: { $0.n == n }) {
                    inRound = true
                    roundStart = r.start
                }
                for m in s.markers { markerCounts[m.type, default: 0] += 1 }
                wristShots = s.recoils.count
                casts = s.casts.count
                lastCast = s.casts.last.map { Date(timeIntervalSince1970: $0.t) }
                reelSeconds = s.reels.reduce(0) { $0 + $1.duration }
                reelTurns = s.reels.reduce(0) { $0 + $1.turns }
            }
        } else {
            let newID = UUID().uuidString
            id = newID
            let w = try? LogWriter(url: SessionFiles.url(for: newID))
            var h = SessionHeader(id: newID, activity: ActivityKind.airsoft.rawValue,
                                  name: "Recovered \(Self.dayFormatter.string(from: start))", start: start.timeIntervalSince1970)
            h.app = "\(AppInfo.name) \(AppInfo.versionWithBuild)"
            h.source = "watch"
            h.tz = TimeZone.current.identifier
            h.tzOffset = TimeZone.current.secondsFromGMT(for: start)
            h.maxHR = maxHR
            w?.write(h.line)
            writer = w
            sessionName = h.name
            UserDefaults.standard.set(newID, forKey: WatchSettings.Keys.activeSession)
        }
        sessionID = id
        sensors.writer = writer
        writer?.write(JSONLine("state", t: Date().timeIntervalSince1970).str("state", "recovered"))
        routeBuilder = HKWorkoutRouteBuilder(healthStore: healthStore, device: nil)
        startHeartRateQuery(from: start)
        startTimer()
        let name = sessionName, round = inRound, n = roundNumber, rs = roundStart
        WidgetBridge.update {
            $0.recording = true
            $0.recordingStart = start.timeIntervalSince1970
            $0.recordingName = name
            $0.inRound = round
            $0.roundNumber = n
            $0.roundStart = rs?.timeIntervalSince1970
        }
        switch session.state {
        case .running:
            sensors.start(options: sensorOptions(), stepsSince: start)
            phase = .running
        case .paused:
            sensors.start(options: sensorOptions(), stepsSince: start)
            phase = .paused
        default:
            phase = .running
        }
    }

    // MARK: Launch housekeeping

    /// Closes logs left open by a dead session and (re)sends anything the
    /// iPhone hasn't confirmed yet.
    /// (1.19.0) The app is on screen again: the microphone can start again if Siri or a call stopped it.
    func screenCameBack() {
        if phase == .running || phase == .paused { sensors.resumeMic() }
    }

    func launchHousekeeping() {
        guard !housekeepingDone else { return }
        housekeepingDone = true
        // give workout recovery a moment to claim its log first
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { self.sendPending(closeOrphans: true) }
    }

    func sendPending(closeOrphans: Bool) {
        // (1.18.5) the file checks run on a background queue – before, this
        // froze the screen for a few seconds right after the app opened.
        let active = UserDefaults.standard.string(forKey: WatchSettings.Keys.activeSession)
        let busy = phase == .starting || phase == .running || phase == .paused || phase == .ending
        let current = sessionID
        let sent = PhoneLink.shared.sentIDs
        let sending = PhoneLink.shared.sendingIDs()
        SessionFiles.io.async {
            var toSend: [(URL, String, String)] = []
            for url in SessionFiles.all() {
                let id = SessionFiles.id(of: url)
                if busy && id == current { continue }
                if !SessionFiles.isFinished(url) {
                    guard closeOrphans else { continue }
                    SessionFiles.closeOrphan(url)
                    if id == active && !busy { UserDefaults.standard.removeObject(forKey: WatchSettings.Keys.activeSession) }
                }
                if !sent.contains(id) && !sending.contains(id) {
                    toSend.append((url, id, SessionFiles.headerInfo(url)?.name ?? "Session"))
                }
            }
            // (1.32.0) games the iPhone has had for 14 days leave the watch
            let keep = Set([current, active].compactMap { $0 })
            let removed = SessionFiles.removeOldSent(sent: sent, keep: keep)
            if !removed.isEmpty {
                DispatchQueue.main.async { for id in removed { PhoneLink.shared.forget(id) } }
            }
            guard !toSend.isEmpty else { return }
            DispatchQueue.main.async {
                for (url, id, name) in toSend { PhoneLink.shared.send(url, id: id, name: name) }
            }
        }
    }

    // MARK: Heart rate (every sample Health stores, as it arrives)

    private func startHeartRateQuery(from start: Date) {
        let predicate = HKQuery.predicateForSamples(withStart: start.addingTimeInterval(-5), end: nil, options: [])
        let handler: (HKAnchoredObjectQuery, [HKSample]?, [HKDeletedObject]?, HKQueryAnchor?, Error?) -> Void = {
            [weak self] _, samples, _, _, _ in
            guard let self, let samples else { return }
            for case let s as HKQuantitySample in samples {
                let bpm = s.quantity.doubleValue(for: self.bpmUnit)
                self.writer?.write(JSONLine("hr", t: s.startDate.timeIntervalSince1970)
                    .num("e", s.endDate.timeIntervalSince1970, 3)
                    .num("bpm", bpm, 1)
                    .str("src", "hk"))
                let t = s.startDate.timeIntervalSince1970
                DispatchQueue.main.async { LiveFeed.shared.addHeartRate(bpm, at: t) }
            }
        }
        let query = HKAnchoredObjectQuery(type: HKQuantityType(.heartRate), predicate: predicate, anchor: nil,
                                          limit: HKObjectQueryNoLimit, resultsHandler: handler)
        query.updateHandler = handler
        healthStore.execute(query)
        hrQuery = query
    }

    // MARK: Location for the UI map and the Health route

    private func handleLocation(_ loc: CLLocation) {
        gpsAccuracy = loc.horizontalAccuracy >= 0 ? loc.horizontalAccuracy : nil
        lastFixDate = loc.timestamp
        if loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 65 {
            // only when you have moved a little, so the map is not redrawn for nothing
            let moved = mapCenter.map { CLLocation(latitude: $0.latitude, longitude: $0.longitude).distance(from: loc) } ?? .infinity
            if moved >= 3 { mapCenter = loc.coordinate }
        }
        guard loc.horizontalAccuracy >= 0, loc.horizontalAccuracy <= 25 else { return }
        if let last = lastTrackFix, loc.distance(from: last) < 4 { return }
        lastTrackFix = loc
        track.append(loc.coordinate)
        trackZones.append(heartRate > 0 && Date().timeIntervalSince(heartRateDate ?? .distantPast) < 30
                          ? HRZones.zone(bpm: heartRate, maxHR: maxHR) : 0)
        LiveFeed.shared.addFix(lat: loc.coordinate.latitude, lon: loc.coordinate.longitude, at: loc.timestamp.timeIntervalSince1970)
        if track.count > 4000 {
            // keep the map light: drop every second point of the older half
            let half = track.count / 2
            var thinned: [CLLocationCoordinate2D] = []
            var zones: [Int] = []
            for (i, c) in track.enumerated() where i >= half || i % 2 == 0 {
                thinned.append(c)
                zones.append(i < trackZones.count ? trackZones[i] : 0)
            }
            track = thinned
            trackZones = zones
        }
        if Date().timeIntervalSince(mapTrackAt) >= 5 || mapTrack.count < 2 {
            mapTrackAt = Date()
            let step = max(1, track.count / 500)
            var light: [CLLocationCoordinate2D] = []
            light.reserveCapacity(track.count / step + 1)
            for i in stride(from: 0, to: track.count, by: step) { light.append(track[i]) }
            if let lastC = track.last, step > 1 { light.append(lastC) }
            mapTrack = light
            // (1.33.0) the same points cut into runs of one zone (each run starts where the last one ended)
            var idx = Array(stride(from: 0, to: track.count, by: step))
            if step > 1, track.count > 0 { idx.append(track.count - 1) }
            var runs: [MapRun] = []
            var cur: [CLLocationCoordinate2D] = []
            var curZone = -1
            for i in idx {
                let z = i < trackZones.count ? trackZones[i] : 0
                if z != curZone, !cur.isEmpty {
                    cur.append(track[i])
                    if cur.count > 1 { runs.append(MapRun(id: runs.count, zone: curZone, coords: cur)) }
                    cur = []
                }
                curZone = z
                cur.append(track[i])
            }
            if cur.count > 1 { runs.append(MapRun(id: runs.count, zone: curZone, coords: cur)) }
            mapRuns = runs
        }
    }

    private func addRouteLocations(_ locs: [CLLocation]) {
        guard let rb = routeBuilder, !locs.isEmpty else { return }
        routeGroup.enter()
        rb.insertRouteData(locs) { [weak self] _, _ in self?.routeGroup.leave() }
    }

    // MARK: Timer (flushes the log, writes totals every 30 s)

    private func startTimer() {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.writer?.flushIfDue()
            self.checkLogSaving()
            self.logBattery()
            LiveFeed.shared.tick(self)
            if Date().timeIntervalSince(self.lastStatLog) >= 30 {
                self.lastStatLog = Date()
                self.writer?.write(JSONLine("stat", t: Date().timeIntervalSince1970)
                    .num("kcal", self.activeEnergy, 1)
                    .num("dist", self.healthDistance, 1))
            }
        }
    }

    /// (1.32.0) Warn once (with a buzz) when the log stops saving; the warning goes away when it saves again.
    private func checkLogSaving() {
        let failing = writer?.isFailing ?? false
        guard failing != logNotSaving else { return }
        logNotSaving = failing
        if failing { WKInterfaceDevice.current().play(.failure) }
    }

    private func stopTimer() {
        timer?.invalidate()
        timer = nil
    }

    // MARK: Helpers

    /// The number of the round still going at the end of a log (nil: none).
    static func openRound(_ events: [RoundEvent]) -> Int? {
        var open: Int?
        for e in events {
            switch e.state {
            case "start": open = e.n
            case "end": open = nil
            case "cancel-start": if open == e.n { open = nil }
            case "cancel-end": open = e.n
            default: break
            }
        }
        return open
    }

    static func healthType(_ kind: ActivityKind) -> HKWorkoutActivityType {
        switch kind {
        case .airsoft, .indoor: return .hiking       // distance + elevation
        case .fishing: return .fishing
        case .walk: return .walking
        }
    }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "d.M.yyyy"
        return f
    }()

    static let clock: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "HH:mm:ss"
        return f
    }()

    static func defaultName(_ kind: ActivityKind, _ date: Date) -> String {
        "\(kind.title) \(dayFormatter.string(from: date))"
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

// MARK: - HKWorkoutSessionDelegate

extension WorkoutManager: HKWorkoutSessionDelegate {
    func workoutSession(_ workoutSession: HKWorkoutSession, didChangeTo toState: HKWorkoutSessionState,
                        from fromState: HKWorkoutSessionState, date: Date) {
        DispatchQueue.main.async {
            switch toState {
            case .running:
                if !self.sensors.isRunning {
                    self.sensors.start(options: self.sensorOptions(), stepsSince: self.startDate ?? date)
                }
                if fromState == .paused {
                    self.writer?.write(JSONLine("state", t: date.timeIntervalSince1970).str("state", "running"))
                }
                if self.phase != .ending { self.phase = .running }
            case .paused:
                self.writer?.write(JSONLine("state", t: date.timeIntervalSince1970).str("state", "paused"))
                if self.phase != .ending { self.phase = .paused }
            case .ended:
                // (1.36.2) ended without this app's own End: watchOS did it (another workout was started, or the system closed it)
                if self.phase != .ending {
                    self.writer?.write(JSONLine("state", t: date.timeIntervalSince1970).str("state", "end-by").str("note", "system"))
                }
                if self.sensors.isRunning { self.sensors.stop() }
                self.phase = .ending
                self.finish(endDate: date)
            default:
                break
            }
        }
    }

    func workoutSession(_ workoutSession: HKWorkoutSession, didFailWithError error: Error) {
        DispatchQueue.main.async { self.errorMessage = error.localizedDescription }
    }
}

// MARK: - HKLiveWorkoutBuilderDelegate

extension WorkoutManager: HKLiveWorkoutBuilderDelegate {
    func workoutBuilder(_ workoutBuilder: HKLiveWorkoutBuilder, didCollectDataOf collectedTypes: Set<HKSampleType>) {
        for type in collectedTypes {
            guard let qt = type as? HKQuantityType, let stats = workoutBuilder.statistics(for: qt) else { continue }
            switch qt.identifier {
            case HKQuantityTypeIdentifier.heartRate.rawValue:
                guard let q = stats.mostRecentQuantity(), let iv = stats.mostRecentQuantityDateInterval() else { continue }
                let bpm = q.doubleValue(for: bpmUnit)
                writer?.write(JSONLine("hrl", t: iv.start.timeIntervalSince1970).num("bpm", bpm, 0))
                DispatchQueue.main.async {
                    self.heartRate = bpm
                    self.heartRateDate = iv.start
                    LiveFeed.shared.addHeartRate(bpm, at: iv.start.timeIntervalSince1970)
                }
            case HKQuantityTypeIdentifier.activeEnergyBurned.rawValue:
                let kcal = stats.sumQuantity()?.doubleValue(for: .kilocalorie()) ?? 0
                DispatchQueue.main.async { self.activeEnergy = kcal }
            case HKQuantityTypeIdentifier.distanceWalkingRunning.rawValue:
                let m = stats.sumQuantity()?.doubleValue(for: .meter()) ?? 0
                DispatchQueue.main.async { self.healthDistance = m }
            default:
                break
            }
        }
    }

    func workoutBuilderDidCollectEvent(_ workoutBuilder: HKLiveWorkoutBuilder) {}
}
