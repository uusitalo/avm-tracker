import Foundation
import HealthKit

/// (1.36.0) Reads what Apple Health holds for a game's time besides heart rate - blood oxygen, breathing rate,
/// heart-rate variability, noise level, effort and the running readings - as `hx` log lines (see FORMAT.md).
/// Health only has what the Watch itself measured: a meter with no reading gives no lines.
///
/// The same file is in the Watch and the iOS folder: HealthKit is kept out of Shared, which the widgets use too.
enum HealthExtrasReader {
    struct Meter {
        let key: String
        let id: HKQuantityTypeIdentifier
        let unit: HKUnit
        let scale: Double
        let decimals: Int
        /// How long before the game a reading still counts (the Watch takes these only now and then).
        let lead: TimeInterval
    }

    static let meters: [Meter] = [
        Meter(key: "spo2", id: .oxygenSaturation, unit: .percent(), scale: 100, decimals: 1, lead: 3600),
        Meter(key: "resp", id: .respiratoryRate, unit: HKUnit.count().unitDivided(by: .minute()), scale: 1, decimals: 1, lead: 900),
        Meter(key: "hrv", id: .heartRateVariabilitySDNN, unit: .secondUnit(with: .milli), scale: 1, decimals: 1, lead: 3600),
        Meter(key: "noise", id: .environmentalAudioExposure, unit: .decibelAWeightedSoundPressureLevel(), scale: 1, decimals: 1, lead: 0),
        Meter(key: "effort", id: .physicalEffort,
              unit: HKUnit.kilocalorie().unitDivided(by: HKUnit.gramUnit(with: .kilo).unitMultiplied(by: .hour())), scale: 1, decimals: 2, lead: 0),
        Meter(key: "power", id: .runningPower, unit: .watt(), scale: 1, decimals: 0, lead: 0),
        Meter(key: "runSpeed", id: .runningSpeed, unit: HKUnit.meter().unitDivided(by: .second()), scale: 1, decimals: 2, lead: 0),
        Meter(key: "stride", id: .runningStrideLength, unit: .meter(), scale: 1, decimals: 2, lead: 0),
        Meter(key: "gct", id: .runningGroundContactTime, unit: .secondUnit(with: .milli), scale: 1, decimals: 0, lead: 0),
        Meter(key: "vosc", id: .runningVerticalOscillation, unit: .meterUnit(with: .centi), scale: 1, decimals: 1, lead: 0),
    ]

    /// What to ask Health's permission to read.
    static var readTypes: Set<HKObjectType> { Set(meters.map { HKQuantityType($0.id) }) }

    /// Every reading in the span (each value inside Health's series samples too). Always answers, on the main
    /// queue, at the latest after `timeout` - with what it has by then.
    static func read(_ store: HKHealthStore, from: Date, to: Date, timeout: TimeInterval = 12,
                     then: @escaping ([JSONLine]) -> Void) {
        let lock = NSLock()
        var lines: [JSONLine] = []
        var finished = false
        let complete: () -> Void = {
            lock.lock()
            if finished { lock.unlock(); return }
            finished = true
            let out = lines
            lock.unlock()
            then(out)
        }
        let group = DispatchGroup()
        for m in meters {
            group.enter()
            var left = false
            let leave: () -> Void = {
                lock.lock()
                let already = left
                left = true
                lock.unlock()
                if !already { group.leave() }
            }
            let predicate = HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-m.lead - 5),
                                                        end: to.addingTimeInterval(5), options: [])
            let query = HKQuantitySeriesSampleQuery(quantityType: HKQuantityType(m.id), predicate: predicate) {
                _, quantity, interval, _, done, error in
                if let quantity, let interval, quantity.is(compatibleWith: m.unit) {
                    let v = quantity.doubleValue(for: m.unit) * m.scale
                    lock.lock()
                    if !finished {
                        lines.append(JSONLine("hx", t: interval.start.timeIntervalSince1970)
                            .num("e", interval.end.timeIntervalSince1970, 3)
                            .str("m", m.key)
                            .num("val", v, m.decimals)
                            .str("src", "hk"))
                    }
                    lock.unlock()
                }
                if done || error != nil { leave() }
            }
            store.execute(query)
        }
        group.notify(queue: .main) { complete() }
        DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { complete() }
    }

    /// The weather a workout noted when it started (Apple's Workout app does; other apps' workouts may not).
    static func weather(of workout: HKWorkout) -> [JSONLine] {
        var out: [JSONLine] = []
        let t = workout.startDate.timeIntervalSince1970, e = workout.endDate.timeIntervalSince1970
        let celsius = HKUnit.degreeCelsius()
        if let q = workout.metadata?[HKMetadataKeyWeatherTemperature] as? HKQuantity, q.is(compatibleWith: celsius) {
            out.append(JSONLine("hx", t: t).num("e", e, 3).str("m", "temp").num("val", q.doubleValue(for: celsius), 1).str("src", "workout"))
        }
        if let q = workout.metadata?[HKMetadataKeyWeatherHumidity] as? HKQuantity, q.is(compatibleWith: .percent()) {
            // (Health keeps 88 % as the number 88 in its "percent" unit, where 1 would mean 100 %)
            let v = q.doubleValue(for: .percent())
            out.append(JSONLine("hx", t: t).num("e", e, 3).str("m", "hum").num("val", v <= 1 ? v * 100 : v, 0).str("src", "workout"))
        }
        return out
    }
}
