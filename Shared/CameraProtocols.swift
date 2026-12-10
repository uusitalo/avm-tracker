import Foundation

// MARK: - (1.18.0) Action-camera remote control: the bytes
//
// DJI (Osmo Action 4 / 5 Pro / 6, Osmo 360): the "DJI R SDK" protocol that DJI's own GPS Bluetooth remote speaks, as
// published by DJI (github.com/dji-sdk/Osmo-GPS-Controller-Demo, docs/protocol.md). BLE service FFF0: notify FFF4,
// write FFF5 (write without response).
// GoPro (HERO9 and newer): the Open GoPro BLE API (gopro.github.io/OpenGoPro). Service FEA6: command GP-0072,
// command response GP-0073, settings GP-0074, settings response GP-0075.
// Only the bytes live here (no Bluetooth), so they can be checked against the makers' own examples.

public enum DJIRSDK {
    // ---- checksums (reflected polynomials, start value 0x3AA3, no final xor – as in DJI's demo) ----
    static let crc16Table: [UInt16] = (0..<256).map { i -> UInt16 in
        var c = UInt16(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xA001 : c >> 1 }
        return c
    }
    static let crc32Table: [UInt32] = (0..<256).map { i -> UInt32 in
        var c = UInt32(i)
        for _ in 0..<8 { c = (c & 1) != 0 ? (c >> 1) ^ 0xEDB8_8320 : c >> 1 }
        return c
    }
    public static func crc16(_ d: [UInt8]) -> UInt16 {
        var c: UInt16 = 0x3AA3
        for b in d { c = crc16Table[Int((c ^ UInt16(b)) & 0xFF)] ^ (c >> 8) }
        return c
    }
    public static func crc32(_ d: [UInt8]) -> UInt32 {
        var c: UInt32 = 0x3AA3
        for b in d { c = crc32Table[Int((c ^ UInt32(b)) & 0xFF)] ^ (c >> 8) }
        return c
    }

    // ---- CmdType ----
    public static let cmdNoResponse: UInt8 = 0x00
    public static let cmdResponseOrNot: UInt8 = 0x01
    public static let cmdWaitResult: UInt8 = 0x02
    public static let ackNoResponse: UInt8 = 0x20

    /// The camera's device id in commands (DJI's demo uses this for every camera model).
    public static let commandDeviceID: UInt32 = 0x33FF_0000

    public struct Frame: Equatable {
        public var cmdType: UInt8
        public var seq: UInt16
        public var cmdSet: UInt8
        public var cmdID: UInt8
        public var payload: [UInt8]
        public var isResponse: Bool { cmdType & 0x20 != 0 }
    }

    /// One whole frame: SOF, length, CmdType, ENC, RES, SEQ, CRC-16, DATA (CmdSet, CmdID, payload), CRC-32.
    public static func frame(cmdType: UInt8, seq: UInt16, cmdSet: UInt8, cmdID: UInt8, payload: [UInt8]) -> [UInt8] {
        let length = 12 + 2 + payload.count + 4
        let lo = UInt8(length & 0xFF), hi = UInt8((length >> 8) & 0x03)
        var f: [UInt8] = [0xAA, lo, hi, cmdType, 0x00, 0x00, 0x00, 0x00, UInt8(seq & 0xFF), UInt8(seq >> 8)]
        let c16 = crc16(f)
        f.append(UInt8(c16 & 0xFF)); f.append(UInt8(c16 >> 8))
        f.append(cmdSet); f.append(cmdID)
        f.append(contentsOf: payload)
        f.append(contentsOf: le32(crc32(f)))
        return f
    }

    /// Takes whole frames out of what arrived (notifications can split or join frames). Bad bytes are skipped.
    public static func takeFrames(_ buffer: inout [UInt8]) -> [Frame] {
        var out: [Frame] = []
        while true {
            if let i = buffer.firstIndex(of: 0xAA), i > 0 { buffer.removeFirst(i) }
            guard buffer.count >= 12, buffer[0] == 0xAA else {
                if !buffer.isEmpty && buffer[0] != 0xAA { buffer.removeAll() }
                return out
            }
            let length = Int(buffer[1]) | (Int(buffer[2] & 0x03) << 8)
            guard length >= 18 else { buffer.removeFirst(); continue }
            if crc16(Array(buffer[0..<10])) != UInt16(buffer[10]) | (UInt16(buffer[11]) << 8) { buffer.removeFirst(); continue }
            guard buffer.count >= length else { return out }
            let f = Array(buffer[0..<length])
            buffer.removeFirst(length)
            let g0 = UInt32(f[length - 4]), g1 = UInt32(f[length - 3]) << 8
            let g2 = UInt32(f[length - 2]) << 16, g3 = UInt32(f[length - 1]) << 24
            let got: UInt32 = g0 | g1 | g2 | g3
            guard crc32(Array(f[0..<(length - 4)])) == got else { continue }
            out.append(Frame(cmdType: f[3], seq: UInt16(f[8]) | (UInt16(f[9]) << 8), cmdSet: f[12], cmdID: f[13],
                             payload: Array(f[14..<(length - 4)])))
        }
    }

    // ---- payloads ----
    static func le32(_ v: UInt32) -> [UInt8] {
        let a = UInt8(v & 0xFF), b = UInt8((v >> 8) & 0xFF), c = UInt8((v >> 16) & 0xFF), d = UInt8(v >> 24)
        return [a, b, c, d]
    }
    static func le32(_ v: Int32) -> [UInt8] { le32(UInt32(bitPattern: v)) }
    static func le16(_ v: UInt16) -> [UInt8] { [UInt8(v & 0xFF), UInt8(v >> 8)] }
    static func leF(_ v: Float) -> [UInt8] { le32(v.bitPattern) }

    /// Connection request (00 19). verifyMode 1 = first pairing (the camera asks you to allow it), 0 = paired before.
    public static func connectionRequest(deviceID: UInt32, mac: [UInt8], verifyMode: UInt8, verifyData: UInt16) -> [UInt8] {
        var m: [UInt8] = Array(mac.prefix(16)); while m.count < 16 { m.append(0) }
        var p: [UInt8] = le32(deviceID)
        p.append(UInt8(min(mac.count, 16)))
        p.append(contentsOf: m)
        p.append(contentsOf: le32(UInt32(0)))
        p.append(0x00)
        p.append(verifyMode)
        p.append(contentsOf: le16(verifyData))
        p.append(contentsOf: [0, 0, 0, 0] as [UInt8])
        return p
    }

    /// The remote's answer to the camera's own connection request (00 19, response frame).
    public static func connectionResponse(deviceID: UInt32, cameraNumber: UInt8 = 0) -> [UInt8] {
        var p: [UInt8] = le32(deviceID)
        p.append(contentsOf: [0x00, cameraNumber, 0, 0, 0] as [UInt8])
        return p
    }

    /// Start (true) / stop recording (1D 03).
    public static func recordControl(start: Bool) -> [UInt8] {
        var p: [UInt8] = le32(commandDeviceID)
        p.append(contentsOf: [start ? 0x00 : 0x01, 0, 0, 0, 0] as [UInt8])
        return p
    }

    /// Status pushes twice a second and on every change (1D 05).
    public static func statusSubscription() -> [UInt8] { [0x03, 20, 0, 0, 0, 0] }

    /// A key press (00 11): 1 record, 2 quick switch, 3 snapshot; event 0 short press.
    public static func keyReport(key: UInt8, event: UInt16 = 0) -> [UInt8] {
        var p: [UInt8] = [key, 0x01]
        p.append(contentsOf: le16(event))
        return p
    }

    /// GPS (00 17), sent 10 times a second while connected. The time is UTC with 8 added to the hour (as the remote does).
    public static func gps(date: Date, lat: Double, lon: Double, altitudeM: Double, vNorth: Double, vEast: Double, vDown: Double,
                           hAccM: Double, vAccM: Double, speedAccMS: Double, satellites: Int) -> [UInt8] {
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let c = cal.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        let year: Int = c.year ?? 2000, month: Int = c.month ?? 1, day: Int = c.day ?? 1
        let hour: Int = c.hour ?? 0, minute: Int = c.minute ?? 0, second: Int = c.second ?? 0
        let ymdInt: Int = year * 10000 + month * 100 + day
        let hmsInt: Int = (hour + 8) * 10000 + minute * 100 + second
        let ymd = Int32(ymdInt), hms = Int32(hmsInt)
        let lonI = Int32((lon * 1e7).rounded()), latI = Int32((lat * 1e7).rounded()), hI = Int32((altitudeM * 1000).rounded())
        let fN = Float(vNorth * 100), fE = Float(vEast * 100), fD = Float(vDown * 100)
        let va = UInt32(max(0, vAccM * 1000)), ha = UInt32(max(0, hAccM * 1000)), sa = UInt32(max(0, speedAccMS * 100))
        let sats = UInt32(max(0, satellites))
        var p: [UInt8] = []
        for part: [UInt8] in [le32(ymd), le32(hms), le32(lonI), le32(latI), le32(hI), leF(fN), leF(fE), leF(fD), le32(va), le32(ha), le32(sa), le32(sats)] {
            p.append(contentsOf: part)
        }
        return p
    }

    // ---- what the camera says ----
    public struct Status: Equatable {
        public var mode: UInt8
        public var state: UInt8            // 3 = recording or taking a photo, 0 = screen off, 1 = live view…
        public var recordSeconds: Int
        public var battery: Int?
        public var remainingSeconds: Int?
        // (1.19.3) more of the status push: card space, resolution, frame rate, stabilisation, heat
        public var remainingMB: Int? = nil
        public var resolution: UInt8 = 0
        public var fpsIndex: UInt8 = 0
        public var eis: UInt8 = 0
        public var tempOver: UInt8 = 0
        public var hot: Bool { tempOver != 0 }
        public var resolutionName: String? {
            switch resolution {
            case 10: return "1080p"
            case 16: return "4K"
            case 45: return "2.7K"
            case 66: return "1080p 9:16"
            case 67: return "2.7K 9:16"
            case 95: return "2.7K 4:3"
            case 103: return "4K 4:3"
            default: return nil
            }
        }
        public var fps: Int? {
            switch fpsIndex {
            case 1: return 24; case 2: return 25; case 3: return 30; case 4: return 48; case 5: return 50
            case 6: return 60; case 7: return 120; case 8: return 240; case 10: return 100; case 19: return 200
            default: return nil
            }
        }
        public var eisName: String? {
            switch eis { case 0: return "Stab. off"; case 1: return "RockSteady"; case 2: return "HorizonSteady"
            case 3: return "RockSteady+"; case 4: return "HorizonBalancing"; default: return nil }
        }
        /// e.g. "4K 60 · RockSteady"
        public var videoText: String {
            var v = [resolutionName, fps.map { "\($0)" }].compactMap { $0 }.joined(separator: " ")
            if let e = eisName { v += v.isEmpty ? e : " · \(e)" }
            return v
        }
        public var isRecording: Bool { state == 0x03 || state == 0x05 }
        public var modeName: String {
            switch mode {
            case 0x00: return "Slow motion"
            case 0x01: return "Video"
            case 0x02: return "Timelapse"
            case 0x05: return "Photo"
            case 0x0A: return "Hyperlapse"
            case 0x1A, 0x23: return "Live stream"
            case 0x28: return "SuperNight"
            case 0x34: return "Subject tracking"
            default: return String(format: "Mode 0x%02X", mode)
            }
        }
    }

    /// Camera status push (1D 02).
    public static func status(_ p: [UInt8]) -> Status? {
        guard p.count >= 7 else { return nil }
        let rec = Int(p[5]) | (Int(p[6]) << 8)
        var remain: Int?
        if p.count >= 27 {
            let r0 = Int(p[23]), r1 = Int(p[24]) << 8, r2 = Int(p[25]) << 16, r3 = Int(p[26]) << 24
            remain = r0 | r1 | r2 | r3
        }
        var s = Status(mode: p[0], state: p[1], recordSeconds: rec, battery: p.count >= 38 ? Int(p[37]) : nil, remainingSeconds: remain)
        // (1.19.3) the rest of the push (DJI's camera_status_push layout)
        if p.count >= 5 { s.resolution = p[2]; s.fpsIndex = p[3]; s.eis = p[4] }
        if p.count >= 19 { s.remainingMB = Int(p[15]) | Int(p[16]) << 8 | Int(p[17]) << 16 | Int(p[18]) << 24 }
        if p.count >= 31 { s.tempOver = p[30] }
        return s
    }

    public static func model(_ deviceID: UInt32) -> String {
        switch deviceID & 0xFFFF {
        case 0xFF33: return "Osmo Action 4"
        case 0xFF44: return "Osmo Action 5 Pro"
        case 0xFF55: return "Osmo Action 6"
        case 0xFF66: return "Osmo 360"
        default: return String(format: "DJI camera 0x%04X", deviceID & 0xFFFF)
        }
    }

    /// A DJI camera's advertisement (manufacturer data AA 08 .. .. FA …).
    public static func isCameraAdvert(_ manufacturerData: [UInt8]) -> Bool {
        manufacturerData.count >= 5 && manufacturerData[0] == 0xAA && manufacturerData[1] == 0x08 && manufacturerData[4] == 0xFA
    }
}

public enum OpenGoPro {
    public static let service = "FEA6"
    public static func uuid(_ short: String) -> String { "B5F9\(short)-AA8D-11E3-9046-0002A5D5C51B" }
    public static let command = uuid("0072"), commandResponse = uuid("0073")
    public static let settings = uuid("0074"), settingsResponse = uuid("0075")
    /// (1.19.3) Query / query response: the camera's status values (battery, card space, heat)
    public static let query = uuid("0076"), queryResponse = uuid("0077")

    /// Status ids: 70 battery %, 54 card space left (kB), 35 video time left (s), 6 too hot, 10 recording,
    /// (1.19.4) 13 seconds recorded so far.
    public static let statusQuery: [UInt8] = [6, 0x13, 70, 54, 35, 6, 10, 13]

    /// Joins the packets of one response (general / extended headers, 0x80 continuations).
    /// Returns the message when it is complete.
    public static func assemble(_ buffer: inout [UInt8], expect: inout Int, packet: [UInt8]) -> [UInt8]? {
        guard let b0 = packet.first else { return nil }
        if b0 & 0x80 != 0 {
            guard expect > 0 else { return nil }
            buffer += packet.dropFirst()
        } else {
            switch b0 >> 5 {
            case 0: expect = Int(b0 & 0x1F); buffer = Array(packet.dropFirst())
            case 1: guard packet.count >= 2 else { return nil }; expect = Int(b0 & 0x1F) << 8 | Int(packet[1]); buffer = Array(packet.dropFirst(2))
            case 2: guard packet.count >= 3 else { return nil }; expect = Int(packet[1]) << 8 | Int(packet[2]); buffer = Array(packet.dropFirst(3))
            default: return nil
            }
        }
        guard expect > 0, buffer.count >= expect else { return nil }
        let msg = Array(buffer.prefix(expect))
        buffer = []; expect = 0
        return msg
    }

    /// A Get Status Values reply (0x13, status, then id, length, value …) → [id: value].
    public static func statusValues(_ msg: [UInt8]) -> [UInt8: Int]? {
        guard msg.count >= 2, msg[0] == 0x13 || msg[0] == 0x93, msg[1] == 0 else { return nil }
        var out: [UInt8: Int] = [:]
        var i = 2
        while i + 1 < msg.count {
            let id = msg[i], n = Int(msg[i + 1])
            guard i + 2 + n <= msg.count else { break }
            var v = 0
            for b in msg[(i + 2)..<(i + 2 + n)] { v = v << 8 | Int(b) }       // big-endian
            out[id] = v
            i += 2 + n
        }
        return out
    }

    /// A TLV command in one packet: length, id, parameters (each as length + value).
    public static func tlv(_ id: UInt8, _ params: [[UInt8]] = []) -> [UInt8] {
        var body: [UInt8] = [id]
        for p in params { body.append(UInt8(p.count)); body.append(contentsOf: p) }
        var out: [UInt8] = [UInt8(body.count)]
        out.append(contentsOf: body)
        return out
    }
    public static func shutter(_ on: Bool) -> [UInt8] { tlv(0x01, [[on ? 1 : 0]]) }
    public static let sleep: [UInt8] = tlv(0x05)
    public static let hilight: [UInt8] = tlv(0x18)
    /// Keeps the camera awake while connected (sent to the Settings characteristic every few seconds).
    public static let keepAlive: [UInt8] = tlv(0x5B, [[0x42]])
    public static func setDateTime(_ d: Date) -> [UInt8] {
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d)
        let y = UInt16(c.year ?? 2000)
        let v: [UInt8] = [UInt8(y >> 8), UInt8(y & 0xFF), UInt8(c.month ?? 1), UInt8(c.day ?? 1),
                          UInt8(c.hour ?? 0), UInt8(c.minute ?? 0), UInt8(c.second ?? 0)]
        return tlv(0x0D, [v])
    }

    /// A one-packet response: (command id, status – 0 = success).
    public static func response(_ d: [UInt8]) -> (id: UInt8, status: UInt8)? {
        guard d.count >= 3, d[0] & 0x80 == 0 else { return nil }
        return (d[1], d[2])
    }
    public static func statusText(_ s: UInt8) -> String {
        switch s { case 0: return "ok"; case 1: return "error"; case 2: return "invalid parameter"; default: return "status \(s)" }
    }
}
