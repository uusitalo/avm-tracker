import Foundation
import Combine
import CoreBluetooth
import CoreLocation

/// (1.18.0) Action cameras as Bluetooth remotes: DJI Osmo Action (4 / 5 Pro / 6, Osmo 360) and GoPro (HERO9+).
/// Finds them, connects, starts / stops recording, adds GoPro HiLights, and sends the phone's GPS to DJI cameras
/// (10 times a second, as DJI's GPS remote does – the camera puts it in the video). Every byte in and out is logged.
final class CameraLink: NSObject, ObservableObject {
    static let shared = CameraLink()

    enum Brand: String, Codable { case dji, gopro }

    final class Camera: ObservableObject, Identifiable {
        let id: UUID
        let brand: Brand
        @Published var name: String
        @Published var rssi: Int = 0
        @Published var state = "found"              // saved, found, connecting, pairing, ready, failed, disconnected
        // (1.35.8) telling my own camera from everyone else's
        @Published var mine = false                 // connected from this phone before
        @Published var nick = ""                    // my own name for it
        @Published var quiet = false                // not heard for a while during a search (off, or gone)
        @Published var sortRSSI = -100              // the signal the list is ordered by – moves in 5 dB steps, so rows do not jump
        var smooth: Double?
        var seen = Date.distantPast
        /// My own name for it, or the name the camera gives itself.
        var title: String { nick.isEmpty ? name : nick }
        @Published var model = ""
        @Published var recording = false
        @Published var recordSeconds = 0
        @Published var battery: Int?
        @Published var mode = ""
        @Published var lastReply = ""
        // (1.19.3) what the camera says about itself
        @Published var remainingSeconds: Int?        // video time left on the card
        @Published var remainingMB: Int?             // card space left
        @Published var video = ""                     // "4K 60 · RockSteady"
        @Published var hot = false
        var query: CBCharacteristic?                  // GoPro status query
        var qBuffer: [UInt8] = []
        var qExpect = 0
        @Published var pairingCode: String?         // DJI: the number the camera shows when it asks to allow the remote
        var peripheral: CBPeripheral?
        var write: CBCharacteristic?                // DJI FFF5 / GoPro command
        var notify: CBCharacteristic?               // DJI FFF4
        var settings: CBCharacteristic?             // GoPro settings
        var buffer: [UInt8] = []
        var deviceID: UInt32 = 0
        var waitingConnectReply = false
        var wantRecording: Bool?                    // (1.19.2) what the last Record / Stop asked for

        init(id: UUID, brand: Brand, name: String) { self.id = id; self.brand = brand; self.name = name }
        var isReady: Bool { state == "ready" }
        /// Being connected, or connected.
        var busy: Bool { state == "connecting" || state == "pairing" || state == "ready" }
    }

    @Published private(set) var cameras: [Camera] = []
    @Published private(set) var scanning = false
    @Published private(set) var bluetooth = "starting"
    @Published private(set) var log: [String] = []
    @Published var sendGPS = UserDefaults.standard.object(forKey: "camGPS") as? Bool ?? true {
        didSet { UserDefaults.standard.set(sendGPS, forKey: "camGPS"); updateGPS() }
    }
    /// Start / stop recording on the connected cameras when the watch starts / ends a recording.
    @Published var followWatch = UserDefaults.standard.bool(forKey: "camFollowWatch") {
        didSet { UserDefaults.standard.set(followWatch, forKey: "camFollowWatch") }
    }

    // (1.36.1) the default camera: the one of mine that is listed first, here and on the watch
    @Published private(set) var defaultID: String? = UserDefaults.standard.string(forKey: "camDefault")
    /// Look for my saved cameras as soon as the app opens, so they connect without visiting the Cameras page.
    @Published var autoFind = UserDefaults.standard.object(forKey: "camAutoFind") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoFind, forKey: "camAutoFind") }
    }

    private var central: CBCentralManager?
    private var seq: UInt16 = UInt16.random(in: 1...30000)
    private let location = CLLocationManager()
    private var lastFix: CLLocation?
    private var gpsTimer: Timer?
    private var keepAliveTimer: Timer?
    private let knownKey = "camKnown"                 // [peripheral uuid: brand] connected before (DJI: no pairing pop-up)
    private let nickKey = "camNicks"                  // (1.35.8) [peripheral uuid: my name for it]
    private let nameKey = "camNames"                  // (1.35.8) [peripheral uuid: the name the camera gave itself]
    private var known: [String: String] { UserDefaults.standard.dictionary(forKey: knownKey) as? [String: String] ?? [:] }
    private var scanID = 0
    private var scanTimer: Timer?
    private var needsSort = false
    /// A made-up "MAC address" this phone gives itself towards DJI cameras (kept, so the camera remembers the pairing).
    private lazy var myMAC: [UInt8] = {
        if let d = UserDefaults.standard.data(forKey: "camMAC"), d.count == 6 { return [UInt8](d) }
        var m = (0..<6).map { _ in UInt8.random(in: 0...255) }
        m[0] = (m[0] & 0xFE) | 0x02                   // a locally administered address
        UserDefaults.standard.set(Data(m), forKey: "camMAC")
        return m
    }()
    private let myDeviceID: UInt32 = 0x1234_5678       // (DJI's demo remote uses this)

    override init() {
        super.init()
        location.delegate = self
        location.desiredAccuracy = kCLLocationAccuracyBest
        location.distanceFilter = kCLDistanceFilterNone
    }

    // MARK: log

    private func say(_ s: String) {
        let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"
        let line = "\(f.string(from: Date()))  \(s)"
        DispatchQueue.main.async {
            self.log.append(line)
            if self.log.count > 600 { self.log.removeFirst(self.log.count - 600) }
        }
    }
    private func hex(_ b: [UInt8]) -> String { b.map { String(format: "%02X", $0) }.joined(separator: " ") }
    var logText: String { log.joined(separator: "\n") }
    func clearLog() { log.removeAll() }

    // MARK: scanning

    func start(quiet: Bool = false) {
        #if DEBUG
        // demo list for the simulator (no Bluetooth there): defaults write … demoCameras -int 1
        if UserDefaults.standard.integer(forKey: "demoCameras") > 0, cameras.isEmpty {
            func fake(_ name: String, _ brand: Brand, _ rssi: Int, state: String = "found", mine: Bool = false, nick: String = "") -> Camera {
                let c = Camera(id: UUID(), brand: brand, name: name)
                c.rssi = rssi; c.sortRSSI = rssi; c.state = state; c.mine = mine; c.nick = nick; c.seen = Date()
                return c
            }
            let helmet = fake("OsmoAction5Pro-3F2A", .dji, -52, state: "ready", mine: true, nick: "Helmet")
            helmet.model = "Osmo Action 5 Pro"; helmet.battery = 84; helmet.video = "4K 60 · RockSteady"; helmet.remainingSeconds = 5400
            let gone = fake("OsmoAction4-22D8", .dji, -88); gone.quiet = true
            defaultID = helmet.id.uuidString          // (not saved: the demo list is new every time)
            cameras = [helmet, fake("GoPro 4471", .gopro, -70, state: "saved", mine: true, nick: "Gun"),
                       fake("OsmoAction5Pro-91C4", .dji, -46), fake("OsmoAction5Pro-7B10", .dji, -63),
                       fake("OsmoAction5Pro-C0D2", .dji, -71), fake("GoPro 8830", .gopro, -79), gone]
            bluetooth = "on"
            return
        }
        #endif
        if central == nil {
            // (opened by itself: no "turn Bluetooth on" pop-up from iOS)
            central = CBCentralManager(delegate: self, queue: nil, options: [CBCentralManagerOptionShowPowerAlertKey: !quiet])
        } else if central?.state == .poweredOn {
            scan()
        }
    }

    /// (1.36.1) The app came to the front: look for my saved cameras, so the default one connects by itself.
    func appOpened() {
        guard autoFind, !known.isEmpty, !scanning else { return }
        // everything of mine is connected already (or being connected): nothing to look for
        let mine = cameras.filter(\.mine)
        if !mine.isEmpty, mine.allSatisfy(\.busy), mine.count >= known.count { return }
        start(quiet: true)
    }

    func scan() {
        guard let c = central, c.state == .poweredOn else { return }
        loadSaved()
        // (1.35.8) a fresh list: other people's cameras from the last search go, the ones still here come back at once
        cameras.removeAll { !$0.mine && !$0.busy }
        for cam in cameras { cam.quiet = false; cam.seen = Date() }
        scanning = true
        scanID += 1
        let id = scanID
        say("Scanning for DJI and GoPro cameras…")
        // (1.35.8) every advert, not just the first: the signal strength stays live, so the nearest camera can be told
        c.scanForPeripherals(withServices: nil, options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
        scanTimer?.invalidate()
        scanTimer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in self?.scanTick() }
        DispatchQueue.main.asyncAfter(deadline: .now() + 30) { [weak self] in
            guard let self, self.scanID == id else { return }
            self.stopScan()
        }
    }

    func stopScan() {
        guard scanning else { return }
        central?.stopScan()
        scanning = false
        scanTimer?.invalidate(); scanTimer = nil
        sortCameras()
        say("Scan stopped")
    }

    // MARK: whose camera is it (1.35.8)

    /// My cameras (connected from this phone before) are listed even before they are heard.
    private func loadSaved() {
        guard let c = central else { return }
        let nicks = UserDefaults.standard.dictionary(forKey: nickKey) as? [String: String] ?? [:]
        let names = UserDefaults.standard.dictionary(forKey: nameKey) as? [String: String] ?? [:]
        pickDefault()
        let missing = known.keys.compactMap(UUID.init).filter { id in !cameras.contains { $0.id == id } }
        for p in c.retrievePeripherals(withIdentifiers: missing) {
            let key = p.identifier.uuidString
            let brand = Brand(rawValue: known[key] ?? "") ?? .dji
            let cam = Camera(id: p.identifier, brand: brand, name: names[key] ?? p.name ?? (brand == .dji ? "DJI camera" : "GoPro"))
            cam.peripheral = p
            cam.state = "saved"
            cam.mine = true
            cam.nick = nicks[key] ?? ""
            p.delegate = self
            cameras.append(cam)
        }
        sortCameras()
    }

    /// A camera was heard: its signal, smoothed.
    private func heard(_ cam: Camera, _ rssi: Int) {
        guard rssi < 0 else { return }               // 127 = no reading
        cam.seen = Date()
        if cam.quiet { cam.quiet = false; needsSort = true }
        let s = cam.smooth.map { $0 * 0.7 + Double(rssi) * 0.3 } ?? Double(rssi)
        cam.smooth = s
        let r = Int(s.rounded())
        if abs(r - cam.rssi) >= 2 { cam.rssi = r }
        if abs(r - cam.sortRSSI) >= 5 { cam.sortRSSI = r; needsSort = true }
    }

    /// Once a second during a search: which cameras went silent, and the order.
    private func scanTick() {
        let now = Date()
        for cam in cameras {
            // (a camera being connected is not advertising: that is not "gone")
            let q = !cam.busy && now.timeIntervalSince(cam.seen) > 8
            if cam.quiet != q { cam.quiet = q; needsSort = true }
        }
        if needsSort { sortCameras() }
    }

    /// Mine first, then the strongest signal first; the ones that went silent last.
    private func sortCameras() {
        needsSort = false
        let sorted = cameras.sorted { a, b in
            if a.mine != b.mine { return a.mine }
            if isDefault(a) != isDefault(b) { return isDefault(a) }      // (1.36.1) the default one on top
            if a.busy != b.busy { return a.busy }
            if a.quiet != b.quiet { return !a.quiet }
            if a.sortRSSI != b.sortRSSI { return a.sortRSSI > b.sortRSSI }
            return a.id.uuidString < b.id.uuidString
        }
        // (the page also shows whose they are and which is nearest: redraw even when the order stays)
        if sorted.map(\.id) != cameras.map(\.id) { cameras = sorted } else { objectWillChange.send() }
    }

    /// My own name for a camera ("Helmet", "Gun").
    func rename(_ cam: Camera, to name: String) {
        let n = String(name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(24))
        cam.nick = n
        var d = UserDefaults.standard.dictionary(forKey: nickKey) as? [String: String] ?? [:]
        d[cam.id.uuidString] = n.isEmpty ? nil : n
        UserDefaults.standard.set(d, forKey: nickKey)
    }

    // MARK: the default camera (1.36.1)

    func isDefault(_ cam: Camera) -> Bool { cam.mine && cam.id.uuidString == defaultID }

    /// Make one of my cameras the default: first in the list here and on the watch.
    func makeDefault(_ cam: Camera) {
        guard cam.mine else { return }
        setDefault(cam.id.uuidString)
        say("\(cam.title): now the default camera")
        sortCameras()
    }

    private func setDefault(_ id: String?) {
        defaultID = id
        UserDefaults.standard.set(id, forKey: "camDefault")
    }

    /// With one saved camera it is the default by itself; a default that was forgotten is dropped.
    private func pickDefault() {
        let k = known
        if let d = defaultID, k[d] == nil { setDefault(nil) }
        if defaultID == nil, k.count == 1 { setDefault(k.keys.first) }
    }

    /// Not my camera after all: disconnect, and never connect to it by itself again.
    func forgetCamera(_ cam: Camera) {
        var k = known
        k[cam.id.uuidString] = nil
        UserDefaults.standard.set(k, forKey: knownKey)
        if defaultID == cam.id.uuidString { setDefault(nil) }
        pickDefault()
        rename(cam, to: "")
        cam.mine = false
        say("\(cam.name): forgotten – it will not connect by itself any more")
        if cam.busy { disconnect(cam) }
        if cam.state == "saved" { cameras.removeAll { $0.id == cam.id } }
        sortCameras()
    }

    private func camera(_ p: CBPeripheral) -> Camera? { cameras.first { $0.id == p.identifier } }

    // MARK: connecting

    func connect(_ cam: Camera) {
        guard let p = cam.peripheral, let c = central else { return }
        cam.state = "connecting"
        say("\(cam.name): connecting…")
        c.connect(p, options: nil)
    }

    func disconnect(_ cam: Camera) {
        guard let p = cam.peripheral else { return }
        central?.cancelPeripheralConnection(p)
        // (1.35.8) cancelled before Bluetooth had connected: nothing else says so
        if cam.state == "connecting" { cam.state = "disconnected"; say("\(cam.name): connecting cancelled") }
    }

    private func nextSeq() -> UInt16 { seq = seq &+ 1; if seq == 0 { seq = 1 }; return seq }

    private func sendDJI(_ cam: Camera, cmdType: UInt8, cmdSet: UInt8, cmdID: UInt8, payload: [UInt8], seq: UInt16? = nil, quiet: Bool = false) {
        guard let p = cam.peripheral, let w = cam.write else { say("\(cam.name): not ready to send"); return }
        let f = DJIRSDK.frame(cmdType: cmdType, seq: seq ?? nextSeq(), cmdSet: cmdSet, cmdID: cmdID, payload: payload)
        if !quiet { say("→ \(cam.name) \(String(format: "%02X%02X", cmdSet, cmdID)): \(hex(f))") }
        let type: CBCharacteristicWriteType = w.properties.contains(.writeWithoutResponse) ? .withoutResponse : .withResponse
        let max = p.maximumWriteValueLength(for: type)
        var i = 0
        while i < f.count {
            p.writeValue(Data(f[i..<min(f.count, i + max)]), for: w, type: type)
            i += max
        }
    }

    private func sendGoPro(_ cam: Camera, _ bytes: [UInt8], toSettings: Bool = false, quiet: Bool = false) {
        guard let p = cam.peripheral, let w = toSettings ? cam.settings : cam.write else { say("\(cam.name): not ready to send"); return }
        if !quiet { say("→ \(cam.name): \(hex(bytes))") }
        p.writeValue(Data(bytes), for: w, type: .withResponse)
    }

    /// DJI: the four-step connection (DJI's docs): our request → camera's reply → camera's own request → our answer.
    private func djiHandshake(_ cam: Camera) {
        let known = self.known[cam.id.uuidString] != nil
        let code = UInt16.random(in: 0...9999)
        cam.pairingCode = known ? nil : String(format: "%04d", code)
        cam.state = "pairing"
        cam.waitingConnectReply = true
        say("\(cam.name): asking to connect" + (known ? " (paired before)" : " – allow it on the camera, code \(cam.pairingCode ?? "")"))
        sendDJI(cam, cmdType: DJIRSDK.cmdWaitResult, cmdSet: 0x00, cmdID: 0x19,
                payload: DJIRSDK.connectionRequest(deviceID: myDeviceID, mac: myMAC, verifyMode: known ? 0 : 1, verifyData: code))
    }

    private func handleDJI(_ cam: Camera, _ f: DJIRSDK.Frame) {
        let key = String(format: "%02X%02X", f.cmdSet, f.cmdID)
        switch (f.cmdSet, f.cmdID) {
        case (0x00, 0x19):
            if f.isResponse {
                // step 2: the camera got our request
                let ret = f.payload.count > 4 ? f.payload[4] : 0xFF
                say("← \(cam.name) connection reply: \(ret == 0 ? "ok, waiting for the camera to allow" : "code \(ret)")")
            } else {
                // step 3: the camera's own request; verify_data 0 = allowed
                guard f.payload.count >= 29 else { return }
                let did = UInt32(f.payload[0]) | UInt32(f.payload[1]) << 8 | UInt32(f.payload[2]) << 16 | UInt32(f.payload[3]) << 24
                let allowed = f.payload[27] == 0 && f.payload[28] == 0
                cam.deviceID = did
                cam.model = DJIRSDK.model(did)
                if allowed {
                    sendDJI(cam, cmdType: DJIRSDK.ackNoResponse, cmdSet: 0x00, cmdID: 0x19,
                            payload: DJIRSDK.connectionResponse(deviceID: myDeviceID), seq: f.seq)
                    cam.state = "ready"
                    cam.pairingCode = nil
                    cam.waitingConnectReply = false
                    remember(cam)
                    say("✓ \(cam.name): connected – \(cam.model)")
                    sendDJI(cam, cmdType: DJIRSDK.cmdNoResponse, cmdSet: 0x1D, cmdID: 0x05, payload: DJIRSDK.statusSubscription())
                    updateGPS()
                } else {
                    cam.state = "failed"
                    say("✗ \(cam.name): the camera said no")
                    disconnect(cam)
                }
            }
        case (0x1D, 0x02):
            if let s = DJIRSDK.status(f.payload) {
                cam.recording = s.isRecording
                cam.recordSeconds = s.recordSeconds
                cam.battery = s.battery
                cam.mode = s.modeName
                cam.remainingSeconds = s.remainingSeconds
                cam.remainingMB = s.remainingMB
                cam.video = s.videoText
                cam.hot = s.hot
            }
        case (0x1D, 0x03):
            // (1.19.2) a refused record command: the camera's own status says what really happened,
            // and if it is not recording (or stopping) as asked, the remote's record button is pressed instead
            let ret = f.payload.first ?? 0xFF
            if ret == 0 {
                cam.lastReply = "ok"
                say("← \(cam.name) record: ok")
            } else {
                say("← \(cam.name) record refused, code \(ret) (0x\(String(format: "%02X", ret))) – payload \(hex(f.payload))")
                cam.lastReply = "refused (\(ret)) – checking"
                let want = cam.wantRecording
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self, weak cam] in
                    guard let self, let cam, let want else { return }
                    if cam.recording == want {
                        cam.lastReply = want ? "recording" : "stopped"
                        self.say("✓ \(cam.name): \(cam.lastReply) all the same")
                    } else {
                        cam.lastReply = "refused – pressed its record button"
                        self.say("→ \(cam.name): record button press (key 1)")
                        self.sendDJI(cam, cmdType: DJIRSDK.cmdResponseOrNot, cmdSet: 0x00, cmdID: 0x11, payload: DJIRSDK.keyReport(key: 1))
                        DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self, weak cam] in
                            guard let self, let cam else { return }
                            cam.lastReply = cam.recording == want ? (want ? "recording" : "stopped")
                                : "camera said no – check it is on the video screen with a card in"
                            self.say("← \(cam.name): \(cam.lastReply)")
                        }
                    }
                }
            }
        case (0x00, 0x11):
            let ret = f.payload.first ?? 0xFF
            say("← \(cam.name) record button: \(ret == 0 ? "ok" : "code \(ret)")")
        case (0x00, 0x17):
            break                                   // GPS acks
        default:
            say("← \(cam.name) \(key)\(f.isResponse ? " reply" : ""): \(hex(f.payload))")
        }
    }

    private func remember(_ cam: Camera) {
        var k = known
        k[cam.id.uuidString] = cam.brand.rawValue
        UserDefaults.standard.set(k, forKey: knownKey)
        var n = UserDefaults.standard.dictionary(forKey: nameKey) as? [String: String] ?? [:]
        n[cam.id.uuidString] = cam.name
        UserDefaults.standard.set(n, forKey: nameKey)
        cam.mine = true                              // (1.35.8)
        if defaultID == nil { setDefault(cam.id.uuidString) }      // (1.36.1) the first camera saved is the default
        sortCameras()
    }

    /// Forget a DJI pairing (the next connect asks the camera again).
    func forget(_ cam: Camera) {
        var k = UserDefaults.standard.dictionary(forKey: knownKey) as? [String: String] ?? [:]
        k[cam.id.uuidString] = nil
        UserDefaults.standard.set(k, forKey: knownKey)
        cam.mine = false
        sortCameras()
        say("\(cam.name): pairing forgotten on this phone")
    }

    // MARK: commands

    func record(_ cam: Camera, start: Bool) {
        guard cam.isReady else { say("\(cam.name): not connected"); return }
        cam.wantRecording = start
        // (1.19.2) the camera is already doing it: nothing to send (DJI refuses a start while recording)
        if cam.brand == .dji && cam.recording == start {
            cam.lastReply = start ? "already recording" : "already stopped"
            say("\(cam.name): \(cam.lastReply)")
            return
        }
        switch cam.brand {
        case .dji:
            sendDJI(cam, cmdType: DJIRSDK.cmdResponseOrNot, cmdSet: 0x1D, cmdID: 0x03, payload: DJIRSDK.recordControl(start: start))
        case .gopro:
            sendGoPro(cam, OpenGoPro.shutter(start))
        }
        PhoneCameraEvents.log(start ? "start" : "stop", camera: cam)
    }

    func hilight(_ cam: Camera) {
        guard cam.isReady, cam.brand == .gopro else { return }
        sendGoPro(cam, OpenGoPro.hilight)
        PhoneCameraEvents.log("hilight", camera: cam)
    }

    func recordAll(start: Bool) {
        let ready = cameras.filter(\.isReady)
        if !ready.isEmpty { say((start ? "Start" : "Stop") + " recording on \(ready.count) camera(s)") }
        for c in ready { record(c, start: start) }
    }

    /// (from the watch) The Highlight button adds a GoPro HiLight too.
    func hilightAll() { for c in cameras where c.isReady && c.brand == .gopro { hilight(c) } }

    // MARK: GPS to DJI cameras (10 Hz) and GoPro keep-alive

    private func updateGPS() {
        let needGPS = sendGPS && cameras.contains { $0.isReady && $0.brand == .dji }
        if needGPS {
            location.startUpdatingLocation()
            if gpsTimer == nil {
                gpsTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in self?.pushGPS() }
            }
        } else {
            gpsTimer?.invalidate(); gpsTimer = nil
            location.stopUpdatingLocation()
        }
        let needKeepAlive = cameras.contains { $0.isReady && $0.brand == .gopro }
        if needKeepAlive && keepAliveTimer == nil {
            keepAliveTimer = Timer.scheduledTimer(withTimeInterval: 3, repeats: true) { [weak self] _ in
                guard let self else { return }
                for c in self.cameras where c.isReady && c.brand == .gopro { self.sendGoPro(c, OpenGoPro.keepAlive, toSettings: true, quiet: true) }
                // (1.19.3) battery and card space every 12 s
                self.keepAliveTicks += 1
                if self.keepAliveTicks % 4 == 0 { for c in self.cameras where c.isReady && c.brand == .gopro { self.queryGoPro(c) } }
            }
        } else if !needKeepAlive {
            keepAliveTimer?.invalidate(); keepAliveTimer = nil
        }
    }

    private var keepAliveTicks = 0

    /// (1.19.3) Asks a GoPro for its battery, card space, video time left and heat.
    func queryGoPro(_ cam: Camera) {
        guard cam.isReady, cam.brand == .gopro, let q = cam.query, let p = cam.peripheral else { return }
        p.writeValue(Data(OpenGoPro.statusQuery), for: q, type: .withResponse)
    }

    private func pushGPS() {
        guard let l = lastFix, Date().timeIntervalSince(l.timestamp) < 5, l.horizontalAccuracy >= 0 else { return }
        let course = l.course >= 0 ? l.course * .pi / 180 : 0
        let speed = max(0, l.speed)
        let payload = DJIRSDK.gps(date: Date(), lat: l.coordinate.latitude, lon: l.coordinate.longitude, altitudeM: l.altitude,
                                  vNorth: speed * cos(course), vEast: speed * sin(course), vDown: 0,
                                  hAccM: l.horizontalAccuracy, vAccM: max(0, l.verticalAccuracy),
                                  speedAccMS: max(0.1, l.speedAccuracy), satellites: l.horizontalAccuracy <= 10 ? 12 : 6)
        for c in cameras where c.isReady && c.brand == .dji {
            sendDJI(c, cmdType: DJIRSDK.cmdNoResponse, cmdSet: 0x00, cmdID: 0x17, payload: payload, quiet: true)
        }
    }
}

// MARK: - Bluetooth

extension CameraLink: CBCentralManagerDelegate, CBPeripheralDelegate {
    func centralManagerDidUpdateState(_ c: CBCentralManager) {
        switch c.state {
        case .poweredOn: bluetooth = "on"; scan()
        case .poweredOff: bluetooth = "off"
        case .unauthorized: bluetooth = "not allowed – Settings › AVM Tracker › Bluetooth"
        case .unsupported: bluetooth = "not supported"
        default: bluetooth = "starting"
        }
        say("Bluetooth: \(bluetooth)")
    }

    func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData ad: [String: Any], rssi: NSNumber) {
        let name = (ad[CBAdvertisementDataLocalNameKey] as? String) ?? p.name ?? ""
        let mfg = (ad[CBAdvertisementDataManufacturerDataKey] as? Data).map { [UInt8]($0) } ?? []
        let services = (ad[CBAdvertisementDataServiceUUIDsKey] as? [CBUUID]) ?? []
        var brand: Brand?
        if DJIRSDK.isCameraAdvert(mfg) || name.lowercased().contains("osmo") { brand = .dji }
        if services.contains(CBUUID(string: OpenGoPro.service)) || name.lowercased().hasPrefix("gopro") { brand = .gopro }
        guard let brand else { return }
        if let cam = camera(p) {
            heard(cam, rssi.intValue)
            if !name.isEmpty, cam.name != name { cam.name = name }
            // (1.35.8) one of mine, listed before it was heard: now it is here
            if cam.state == "saved" {
                cam.peripheral = p
                p.delegate = self
                cam.state = "found"
                say("Found \(cam.name) (mine, \(rssi) dBm)")
                connect(cam)
            }
            return
        }
        let cam = Camera(id: p.identifier, brand: brand, name: name.isEmpty ? (brand == .dji ? "DJI camera" : "GoPro") : name)
        cam.peripheral = p
        heard(cam, rssi.intValue)
        cam.rssi = cam.smooth.map { Int($0.rounded()) } ?? -100
        cam.sortRSSI = cam.rssi
        cam.mine = known[p.identifier.uuidString] != nil
        cam.nick = (UserDefaults.standard.dictionary(forKey: nickKey) as? [String: String])?[p.identifier.uuidString] ?? ""
        p.delegate = self
        cameras.append(cam)
        needsSort = true
        say("Found \(cam.name) (\(brand == .dji ? "DJI" : "GoPro"), \(rssi) dBm)")
        // connect by itself to a camera connected before
        if cam.mine { connect(cam) }
    }

    func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        guard let cam = camera(p) else { return }
        say("\(cam.name): Bluetooth connected, looking for its services…")
        p.discoverServices(cam.brand == .dji ? [CBUUID(string: "FFF0")] : [CBUUID(string: OpenGoPro.service)])
    }

    func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        guard let cam = camera(p) else { return }
        cam.state = "failed"
        say("✗ \(cam.name): could not connect – \(error?.localizedDescription ?? "?")")
    }

    func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        guard let cam = camera(p) else { return }
        cam.state = "disconnected"
        cam.write = nil; cam.notify = nil; cam.settings = nil; cam.query = nil; cam.buffer = []
        say("\(cam.name): disconnected" + (error.map { " – \($0.localizedDescription)" } ?? ""))
        updateGPS()
    }

    func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        guard let cam = camera(p) else { return }
        guard let services = p.services, !services.isEmpty else {
            cam.state = "failed"
            say("✗ \(cam.name): no remote-control service found" + (error.map { " – \($0.localizedDescription)" } ?? ""))
            return
        }
        for s in services { p.discoverCharacteristics(nil, for: s) }
    }

    func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        guard let cam = camera(p), let chars = s.characteristics else { return }
        switch cam.brand {
        case .dji:
            guard chars.contains(where: { $0.uuid == CBUUID(string: "FFF5") }) else { return }
            cam.write = chars.first { $0.uuid == CBUUID(string: "FFF5") }
            cam.notify = chars.first { $0.uuid == CBUUID(string: "FFF4") }
            guard let n = cam.notify, cam.write != nil else { say("✗ \(cam.name): FFF4 / FFF5 missing"); cam.state = "failed"; return }
            p.setNotifyValue(true, for: n)
        case .gopro:
            cam.write = chars.first { $0.uuid == CBUUID(string: OpenGoPro.command) } ?? cam.write
            cam.settings = chars.first { $0.uuid == CBUUID(string: OpenGoPro.settings) } ?? cam.settings
            cam.query = chars.first { $0.uuid == CBUUID(string: OpenGoPro.query) } ?? cam.query
            for c in chars where c.uuid == CBUUID(string: OpenGoPro.commandResponse) || c.uuid == CBUUID(string: OpenGoPro.settingsResponse)
                || c.uuid == CBUUID(string: OpenGoPro.queryResponse) {
                p.setNotifyValue(true, for: c)      // (encrypted: the first time iOS asks to pair)
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateNotificationStateFor ch: CBCharacteristic, error: Error?) {
        guard let cam = camera(p) else { return }
        if let error {
            say("✗ \(cam.name): could not listen to \(ch.uuid) – \(error.localizedDescription)" + (cam.brand == .gopro ? " (put the GoPro in pairing mode: Connections › Connect Device)" : ""))
            cam.state = "failed"
            return
        }
        switch cam.brand {
        case .dji:
            if ch.uuid == CBUUID(string: "FFF4") { djiHandshake(cam) }
        case .gopro:
            if ch.uuid == CBUUID(string: OpenGoPro.commandResponse), cam.state != "ready" {
                cam.state = "ready"
                cam.model = "GoPro"
                remember(cam)
                say("✓ \(cam.name): connected")
                sendGoPro(cam, OpenGoPro.setDateTime(Date()))          // the camera's clock = the phone's (clips line up)
                updateGPS()
                DispatchQueue.main.asyncAfter(deadline: .now() + 1) { [weak self] in self?.queryGoPro(cam) }
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let cam = camera(p), let v = ch.value else { return }
        let bytes = [UInt8](v)
        switch cam.brand {
        case .dji:
            cam.buffer += bytes
            for f in DJIRSDK.takeFrames(&cam.buffer) { handleDJI(cam, f) }
            if cam.buffer.count > 4096 { cam.buffer.removeAll() }
        case .gopro:
            // (1.19.3) the status values: battery, card space, video time left, heat, recording
            if ch.uuid == CBUUID(string: OpenGoPro.queryResponse) {
                if let msg = OpenGoPro.assemble(&cam.qBuffer, expect: &cam.qExpect, packet: bytes), let v = OpenGoPro.statusValues(msg) {
                    if let b = v[70] { cam.battery = b }
                    if let kb = v[54] { cam.remainingMB = kb / 1024 }
                    if let s = v[35] { cam.remainingSeconds = s }
                    if let h = v[6] { cam.hot = h != 0 }
                    if let r = v[10] { cam.recording = r != 0 }
                    if let s = v[13] { cam.recordSeconds = s }
                }
                return
            }
            if let r = OpenGoPro.response(bytes) {
                cam.lastReply = "\(String(format: "0x%02X", r.id)) \(OpenGoPro.statusText(r.status))"
                if r.id == 0x01 && r.status == 0 { cam.recording.toggle() }
                if r.id != 0x5B { say("← \(cam.name): \(cam.lastReply)") }
            } else {
                say("← \(cam.name): \(hex(bytes))")
            }
        }
    }

    func peripheral(_ p: CBPeripheral, didWriteValueFor ch: CBCharacteristic, error: Error?) {
        if let error, let cam = camera(p) { say("✗ \(cam.name): write failed – \(error.localizedDescription)") }
    }
}

extension CameraLink: CLLocationManagerDelegate {
    func locationManager(_ m: CLLocationManager, didUpdateLocations locations: [CLLocation]) { lastFix = locations.last }
}

/// When the cameras were told to start / stop (and HiLights): kept on the phone, so the video editor can line the clips up.
enum PhoneCameraEvents {
    static var url: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("camera_events.csv")
    }

    static func log(_ what: String, camera: CameraLink.Camera) {
        let line = String(format: "%.3f", Date().timeIntervalSince1970) + ",\(what),\(camera.brand.rawValue),\(camera.name.replacingOccurrences(of: ",", with: " "))\n"
        if let h = try? FileHandle(forWritingTo: url) {
            h.seekToEndOfFile(); h.write(Data(line.utf8)); try? h.close()
        } else {
            try? ("unix,event,brand,camera\n" + line).write(to: url, atomically: true, encoding: .utf8)
        }
    }
}
