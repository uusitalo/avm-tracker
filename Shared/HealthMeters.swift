import Foundation

// MARK: - Health meters (1.36.0)
//
// What was measured during a game besides heart rate, for the video editor's "Health meters":
//  • read from Apple Health when the game ends (`hx` lines, src hk): blood oxygen, breathing rate, heart-rate
//    variability, noise level, effort, and - when the Watch made them - running power, speed, stride length,
//    ground contact time and vertical oscillation;
//  • the workout's own weather note, when it has one (src workout): temperature and humidity;
//  • from the tracker's own sensors: floors climbed (step sensor, else the barometer), and running speed and
//    stride length (GPS speed and step rhythm) when Health has none.
// HealthKit itself is kept out of this file: the widgets use the Shared folder too.

/// One reading of a health meter. Values are in the meter's own unit (see `HealthMeter.all`).
public struct HealthReading: Equatable {
    public var t: Double      // start (Unix)
    public var e: Double      // end
    public var m: String      // meter key
    public var v: Double
    public var src: String    // hk (Apple Health) / workout (the workout's weather) / ped / baro / calc (GPS + steps)

    public init(t: Double, e: Double, m: String, v: Double, src: String) {
        self.t = t; self.e = e; self.m = m; self.v = v; self.src = src
    }
}

public struct HealthMeter: Equatable {
    public let key: String
    public let title: String
    /// The unit of the value in the log and in health.csv.
    public let unit: String
    /// Apple's Health export: the record type, its unit, and what the log value is multiplied by.
    public let healthType: String?
    public let exportUnit: String
    public let exportScale: Double
    /// Added up over time (floors) instead of a reading.
    public let counted: Bool

    public static let all: [HealthMeter] = [
        HealthMeter(key: "floors", title: "Floors climbed", unit: "count", healthType: "HKQuantityTypeIdentifierFlightsClimbed", exportUnit: "count", exportScale: 1, counted: true),
        HealthMeter(key: "spo2", title: "Blood oxygen", unit: "%", healthType: "HKQuantityTypeIdentifierOxygenSaturation", exportUnit: "%", exportScale: 0.01, counted: false),
        HealthMeter(key: "resp", title: "Breathing rate", unit: "/min", healthType: "HKQuantityTypeIdentifierRespiratoryRate", exportUnit: "count/min", exportScale: 1, counted: false),
        HealthMeter(key: "hrv", title: "Heart-rate variability", unit: "ms", healthType: "HKQuantityTypeIdentifierHeartRateVariabilitySDNN", exportUnit: "ms", exportScale: 1, counted: false),
        HealthMeter(key: "noise", title: "Noise level", unit: "dB", healthType: "HKQuantityTypeIdentifierEnvironmentalAudioExposure", exportUnit: "dBASPL", exportScale: 1, counted: false),
        HealthMeter(key: "effort", title: "Effort", unit: "MET", healthType: "HKQuantityTypeIdentifierPhysicalEffort", exportUnit: "kcal/hr·kg", exportScale: 1, counted: false),
        HealthMeter(key: "power", title: "Running power", unit: "W", healthType: "HKQuantityTypeIdentifierRunningPower", exportUnit: "W", exportScale: 1, counted: false),
        HealthMeter(key: "runSpeed", title: "Running speed", unit: "m/s", healthType: "HKQuantityTypeIdentifierRunningSpeed", exportUnit: "km/hr", exportScale: 3.6, counted: false),
        HealthMeter(key: "stride", title: "Stride length", unit: "m", healthType: "HKQuantityTypeIdentifierRunningStrideLength", exportUnit: "m", exportScale: 1, counted: false),
        HealthMeter(key: "gct", title: "Ground contact", unit: "ms", healthType: "HKQuantityTypeIdentifierRunningGroundContactTime", exportUnit: "ms", exportScale: 1, counted: false),
        HealthMeter(key: "vosc", title: "Vertical oscillation", unit: "cm", healthType: "HKQuantityTypeIdentifierRunningVerticalOscillation", exportUnit: "cm", exportScale: 1, counted: false),
        // (the workout's weather: written as the workout's metadata, not as records)
        HealthMeter(key: "temp", title: "Temperature", unit: "°C", healthType: nil, exportUnit: "degC", exportScale: 1, counted: false),
        HealthMeter(key: "hum", title: "Humidity", unit: "%", healthType: nil, exportUnit: "%", exportScale: 1, counted: false),
    ]

    public static let byKey: [String: HealthMeter] = Dictionary(uniqueKeysWithValues: all.map { ($0.key, $0) })
}

public extension Session {
    /// Floors climbed, one reading per floor or group of floors: the step sensor's own count, else Health's,
    /// else the barometer (every 3 m gained).
    func floorReadings() -> [HealthReading] {
        var out: [HealthReading] = []
        var prevT = startTime, prevFloors = 0.0
        for p in pedometer {
            guard let f = p.floors else { continue }
            if f > prevFloors, p.t > prevT {
                out.append(HealthReading(t: prevT, e: p.t, m: "floors", v: f - prevFloors, src: "ped"))
            }
            // (the count can start again after a crash: go on from the new number)
            prevFloors = f
            prevT = max(prevT, p.t)
        }
        if !out.isEmpty || pedometer.contains(where: { $0.floors != nil }) { return out }
        let fromHealth = health.filter { $0.m == "floors" && $0.v > 0 }
        if !fromHealth.isEmpty { return fromHealth }
        guard var low = altitudes.first else { return [] }
        for a in altitudes {
            if a.rel < low.rel { low = a; continue }
            let gained = ((a.rel - low.rel) / 3).rounded(.down)
            if gained >= 1 {
                out.append(HealthReading(t: low.t, e: max(a.t, low.t + 1), m: "floors", v: gained, src: "baro"))
                low = AltSample(t: a.t, rel: low.rel + gained * 3, p: a.p)
            }
        }
        return out
    }

    /// Running speed (m/s) and stride length (m) from the tracker's own sensors, only while running: a step rhythm of
    /// 140+ steps a minute and moving 6.5+ km/h. The speed is the GPS's (good fixes only); with no GPS - indoors -
    /// the step sensor's own pace.
    func runningReadings() -> [HealthReading] {
        var out: [HealthReading] = []
        let fixes = locations.filter { $0.ha >= 0 && $0.ha <= 30 && ($0.spd ?? -1) >= 0 }
        var j = 0
        var prevT = startTime
        for p in pedometer {
            defer { prevT = p.t }
            guard let cad = p.cad, cad >= 2.33, cad <= 5 else { continue }
            var speed: Double?
            if !fixes.isEmpty {
                while j + 1 < fixes.count && fixes[j + 1].t <= p.t { j += 1 }
                var best = fixes[j]
                if j + 1 < fixes.count, abs(fixes[j + 1].t - p.t) < abs(best.t - p.t) { best = fixes[j + 1] }
                if abs(best.t - p.t) <= 3 { speed = best.spd }
            }
            if speed == nil, fixes.count < 30, let pace = p.pace, pace > 0 { speed = 1 / pace }
            guard let v = speed, v >= 1.8, v <= 10 else { continue }
            let from = max(prevT, p.t - 3)
            guard p.t > from else { continue }
            out.append(HealthReading(t: from, e: p.t, m: "runSpeed", v: v, src: "calc"))
            let stride = v / cad
            if stride >= 0.5, stride <= 2.5 {
                out.append(HealthReading(t: from, e: p.t, m: "stride", v: stride, src: "calc"))
            }
        }
        return out
    }

    /// Every health-meter reading of the game, by time: Health's, the floors, and the tracker's own running speed
    /// and stride length where Health has none.
    func healthReadings() -> [HealthReading] {
        var out = health.filter { $0.m != "floors" && HealthMeter.byKey[$0.m] != nil }
        out += floorReadings()
        let have = Set(out.map(\.m))
        out += runningReadings().filter { !have.contains($0.m) }
        return out.sorted { ($0.t, $0.m) < ($1.t, $1.m) }
    }
}
