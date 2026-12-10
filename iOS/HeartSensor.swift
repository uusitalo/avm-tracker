import Foundation
import CoreBluetooth

/// (1.24.0) A Bluetooth heart-rate sensor: a Garmin watch with "Broadcast Heart Rate" on
/// (fēnix, Forerunner, epix, Venu…), a chest strap (Polar H10, Garmin HRM…), Powerbeats Pro 2 –
/// anything with the standard Bluetooth Heart Rate service. Used by the iPhone-only game
/// (no Apple Watch). The chosen sensor is remembered and found again by itself.
@MainActor
final class HeartSensor: NSObject, ObservableObject {
    static let shared = HeartSensor()
    static let rememberedKey = "heartSensorID"
    static let rememberedNameKey = "heartSensorName"

    struct Found: Identifiable, Equatable {
        let id: UUID
        let name: String
        var rssi: Int
    }

    @Published private(set) var found: [Found] = []
    @Published private(set) var scanning = false
    @Published private(set) var connectedName: String?
    @Published private(set) var bpm: Double?
    @Published private(set) var bpmTime: Date?
    @Published private(set) var status = "Not connected"

    /// Every reading (bpm, time) goes here as well (the iPhone-only game writes it to its log).
    var onReading: ((Double, Date) -> Void)?

    private static let hrService = CBUUID(string: "180D")
    private static let hrMeasurement = CBUUID(string: "2A37")
    private var central: CBCentralManager?
    private var peripheral: CBPeripheral?
    private var wantConnect = false

    var rememberedName: String? { UserDefaults.standard.string(forKey: Self.rememberedNameKey) }
    private var rememberedID: UUID? { UserDefaults.standard.string(forKey: Self.rememberedKey).flatMap(UUID.init) }

    private func ensureCentral() {
        if central == nil { central = CBCentralManager(delegate: self, queue: .main) }
    }

    /// Look for sensors nearby (Settings › Heart-rate sensor).
    func scan() {
        ensureCentral()
        found = []
        scanning = true
        status = "Looking… (Garmin: Broadcast Heart Rate on)"
        if central?.state == .poweredOn { central?.scanForPeripherals(withServices: [Self.hrService]) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in self?.stopScan() }
    }

    func stopScan() {
        central?.stopScan()
        scanning = false
        if peripheral == nil { status = found.isEmpty ? "None found" : "Choose one" }
    }

    func choose(_ f: Found) {
        UserDefaults.standard.set(f.id.uuidString, forKey: Self.rememberedKey)
        UserDefaults.standard.set(f.name, forKey: Self.rememberedNameKey)
        stopScan()
        connect()
    }

    func forget() {
        disconnect()
        UserDefaults.standard.removeObject(forKey: Self.rememberedKey)
        UserDefaults.standard.removeObject(forKey: Self.rememberedNameKey)
        status = "Not connected"
    }

    /// Connect to the remembered sensor (kept trying until disconnect()).
    func connect() {
        ensureCentral()
        wantConnect = true
        guard let c = central, c.state == .poweredOn, let id = rememberedID else {
            status = rememberedID == nil ? "Choose a sensor in Settings" : "Waiting for Bluetooth"
            return
        }
        if let p = c.retrievePeripherals(withIdentifiers: [id]).first {
            peripheral = p
            p.delegate = self
            status = "Connecting to \(rememberedName ?? "sensor")…"
            c.connect(p)
        } else {
            // not known to this iPhone yet: find it by scanning
            c.scanForPeripherals(withServices: [Self.hrService])
        }
    }

    func disconnect() {
        wantConnect = false
        if let p = peripheral { central?.cancelPeripheralConnection(p) }
        peripheral = nil
        connectedName = nil
        bpm = nil
        status = "Not connected"
    }

    /// Heart Rate Measurement (0x2A37): flags, then 8- or 16-bit bpm.
    nonisolated static func parse(_ d: Data) -> Double? {
        let b = [UInt8](d)
        guard b.count >= 2 else { return nil }
        if b[0] & 0x01 == 0 { return Double(b[1]) }
        guard b.count >= 3 else { return nil }
        return Double(UInt16(b[1]) | UInt16(b[2]) << 8)
    }
}

extension HeartSensor: CBCentralManagerDelegate, CBPeripheralDelegate {
    nonisolated func centralManagerDidUpdateState(_ c: CBCentralManager) {
        MainActor.assumeIsolated {
            switch c.state {
            case .poweredOn:
                if scanning { c.scanForPeripherals(withServices: [Self.hrService]) }
                if wantConnect { connect() }
            case .unauthorized: status = "Allow Bluetooth for AVM Tracker in Settings"
            case .poweredOff: status = "Bluetooth is off"
            default: break
            }
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didDiscover p: CBPeripheral, advertisementData: [String: Any], rssi: NSNumber) {
        MainActor.assumeIsolated {
            let name = p.name ?? (advertisementData[CBAdvertisementDataLocalNameKey] as? String) ?? "Heart-rate sensor"
            if let i = found.firstIndex(where: { $0.id == p.identifier }) {
                found[i].rssi = rssi.intValue
            } else {
                found.append(Found(id: p.identifier, name: name, rssi: rssi.intValue))
            }
            // the remembered one, found again
            if wantConnect, p.identifier == rememberedID, peripheral == nil {
                c.stopScan()
                peripheral = p
                p.delegate = self
                c.connect(p)
            }
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didConnect p: CBPeripheral) {
        MainActor.assumeIsolated {
            connectedName = p.name ?? rememberedName
            status = "Connected: \(connectedName ?? "sensor")"
            p.discoverServices([Self.hrService])
        }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didFailToConnect p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated { status = "Could not connect – retrying"; retry() }
    }

    nonisolated func centralManager(_ c: CBCentralManager, didDisconnectPeripheral p: CBPeripheral, error: Error?) {
        MainActor.assumeIsolated {
            connectedName = nil
            status = wantConnect ? "Lost the sensor – reconnecting" : "Not connected"
            if wantConnect { retry() }
        }
    }

    private func retry() {
        guard wantConnect, let c = central, let p = peripheral else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { c.connect(p) }   // connect() waits until it is in range again
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverServices error: Error?) {
        MainActor.assumeIsolated {
            for s in p.services ?? [] where s.uuid == Self.hrService { p.discoverCharacteristics([Self.hrMeasurement], for: s) }
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didDiscoverCharacteristicsFor s: CBService, error: Error?) {
        MainActor.assumeIsolated {
            for ch in s.characteristics ?? [] where ch.uuid == Self.hrMeasurement { p.setNotifyValue(true, for: ch) }
        }
    }

    nonisolated func peripheral(_ p: CBPeripheral, didUpdateValueFor ch: CBCharacteristic, error: Error?) {
        guard let d = ch.value, let v = Self.parse(d), v > 20, v < 250 else { return }
        MainActor.assumeIsolated {
            let now = Date()
            bpm = v
            bpmTime = now
            onReading?(v, now)
        }
    }
}
