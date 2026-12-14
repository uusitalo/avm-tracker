import Foundation
import HealthKit
import CoreLocation

/// Reads workouts straight from Health on the iPhone, so older games (recorded
/// with Apple's Workout app) can be exported the same way — no more
/// "Export All Health Data" and AirDropping a huge zip.
final class HealthImporter {
    static let shared = HealthImporter()

    let store = HKHealthStore()
    private let bpmUnit = HKUnit.count().unitDivided(by: .minute())

    var isAvailable: Bool { HKHealthStore.isHealthDataAvailable() }

    func authorize() async throws {
        let basic: Set<HKObjectType> = [
            HKObjectType.workoutType(),
            HKSeriesType.workoutRoute(),
            HKQuantityType(.heartRate),
            HKQuantityType(.activeEnergyBurned),
            HKQuantityType(.distanceWalkingRunning),
        ]
        // (1.36.0) and the other readings of a game: blood oxygen, effort, noise level…
        try await store.requestAuthorization(toShare: [], read: basic.union(HealthExtrasReader.readTypes))
    }

    // MARK: Workouts

    func recentWorkouts(limit: Int = 150) async throws -> [HKWorkout] {
        try await withCheckedThrowingContinuation { cont in
            let sort = NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
            let q = HKSampleQuery(sampleType: .workoutType(), predicate: nil, limit: limit, sortDescriptors: [sort]) { _, samples, error in
                if let error { cont.resume(throwing: error); return }
                cont.resume(returning: (samples as? [HKWorkout]) ?? [])
            }
            store.execute(q)
        }
    }

    static func typeName(_ type: HKWorkoutActivityType) -> String {
        switch type {
        case .hiking: return "Hiking"
        case .walking: return "Walking"
        case .running: return "Running"
        case .fishing: return "Fishing"
        case .hunting: return "Hunting"
        case .cycling: return "Cycling"
        case .paddleSports: return "Paddling"
        case .mixedCardio: return "Mixed Cardio"
        case .functionalStrengthTraining: return "Functional Strength"
        case .traditionalStrengthTraining: return "Strength"
        case .highIntensityIntervalTraining: return "HIIT"
        case .crossTraining: return "Cross Training"
        case .play: return "Play"
        case .other: return "Other"
        default: return "Workout"
        }
    }

    static func activity(_ type: HKWorkoutActivityType) -> ActivityKind {
        switch type {
        case .fishing: return .fishing
        case .walking: return .walk
        default: return .airsoft
        }
    }

    // MARK: Import

    /// Builds an .avmlog from a Health workout and saves it next to the watch sessions.
    func importWorkout(_ w: HKWorkout) async throws -> URL {
        let start = w.startDate, end = w.endDate
        let hr = try await heartRate(from: start, to: end)
        let locations = try await route(for: w)

        let id = "health-\(w.uuid.uuidString)"
        let kind = Self.activity(w.workoutActivityType)
        let df = DateFormatter()
        df.dateFormat = "d.M.yyyy"
        var h = SessionHeader(id: id, activity: kind.rawValue,
                              name: "\(Self.typeName(w.workoutActivityType)) \(df.string(from: start))",
                              start: start.timeIntervalSince1970)
        h.app = "\(AppInfo.name) \(AppInfo.versionWithBuild) (Health import)"
        h.device = w.sourceRevision.source.name
        h.model = w.device?.model
        let v = w.sourceRevision.operatingSystemVersion
        h.os = "\(v.majorVersion).\(v.minorVersion).\(v.patchVersion)"
        h.tz = (w.metadata?[HKMetadataKeyTimeZone] as? String) ?? TimeZone.current.identifier
        h.tzOffset = (TimeZone(identifier: h.tz ?? "") ?? .current).secondsFromGMT(for: start)
        h.maxHR = PhoneSettings.maxHR
        h.source = "health"
        h.motion = "off"

        var lines: [String] = [h.line.text]
        for s in hr {
            lines.append(JSONLine("hr", t: s.start.timeIntervalSince1970)
                .num("e", s.end.timeIntervalSince1970, 3).num("bpm", s.bpm, 1).str("src", "series").text)
        }
        for l in locations {
            lines.append(JSONLine("loc", t: l.timestamp.timeIntervalSince1970)
                .num("lat", l.coordinate.latitude, 7)
                .num("lon", l.coordinate.longitude, 7)
                .num("alt", l.verticalAccuracy >= 0 ? l.altitude : nil, 1)
                .num("ha", l.horizontalAccuracy, 1)
                .num("va", l.verticalAccuracy, 1)
                .num("spd", l.speed, 2)
                .num("crs", l.course, 1).text)
        }
        var roundN = 0
        for e in w.workoutEvents ?? [] {
            let t = e.dateInterval.start.timeIntervalSince1970
            switch e.type {
            case .marker:
                let type = (e.metadata?["AVMMarker"] as? String) ?? "note"
                lines.append(JSONLine("mark", t: t).str("type", type).str("by", "health").text)
            case .segment:
                roundN += 1
                let n = (e.metadata?["AVMRound"] as? NSNumber)?.intValue ?? roundN
                lines.append(JSONLine("round", t: t).str("state", "start").int("n", n).text)
                lines.append(JSONLine("round", t: e.dateInterval.end.timeIntervalSince1970).str("state", "end").int("n", n).text)
            case .pause, .motionPaused:
                lines.append(JSONLine("state", t: t).str("state", "paused").text)
            case .resume, .motionResumed:
                lines.append(JSONLine("state", t: t).str("state", "running").text)
            default:
                break
            }
        }
        // (1.36.0) everything else Health measured during the workout, and the weather the workout noted
        for l in await extras(from: start, to: end) { lines.append(l.text) }
        for l in HealthExtrasReader.weather(of: w) { lines.append(l.text) }
        let kcal = w.statistics(for: HKQuantityType(.activeEnergyBurned))?.sumQuantity()?.doubleValue(for: .kilocalorie())
        let dist = w.statistics(for: HKQuantityType(.distanceWalkingRunning))?.sumQuantity()?.doubleValue(for: .meter())
        lines.append(JSONLine("end", t: end.timeIntervalSince1970).num("kcal", kcal, 1).num("dist", dist, 1)
            .str("workout", w.uuid.uuidString).text)

        let url = SessionStore.logURL(for: id)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url, options: .atomic)
        return url
    }

    /// Re-reads heart rate from Health for a session's time span and appends any
    /// values to its log (the original lines stay; duplicates are merged when read).
    func refreshHeartRate(for item: SessionItem) async throws -> Int {
        let s = try Session.load(from: item.url)
        let hr = try await heartRate(from: Date(timeIntervalSince1970: s.startTime),
                                     to: Date(timeIntervalSince1970: s.endTime))
        // (1.36.0) and the other readings of that time (blood oxygen, effort, noise level…): the ones that reached
        // Health after the game ended come along here
        let more = await extras(from: Date(timeIntervalSince1970: s.startTime), to: Date(timeIntervalSince1970: s.endTime))
        guard !hr.isEmpty || !more.isEmpty else { return 0 }
        let text = (hr.map {
            JSONLine("hr", t: $0.start.timeIntervalSince1970)
                .num("e", $0.end.timeIntervalSince1970, 3).num("bpm", $0.bpm, 1).str("src", "series").text
        } + more.map(\.text)).joined(separator: "\n") + "\n"
        let handle = try FileHandle(forWritingTo: item.url)
        defer { try? handle.close() }
        try handle.seekToEnd()
        try handle.write(contentsOf: Data(text.utf8))
        return hr.count
    }

    // MARK: Queries

    /// (1.36.0) Health's other readings in a span, as `hx` log lines.
    func extras(from: Date, to: Date) async -> [JSONLine] {
        await withCheckedContinuation { cont in
            HealthExtrasReader.read(store, from: from, to: to) { cont.resume(returning: $0) }
        }
    }

    struct HRValue { var start: Date; var end: Date; var bpm: Double }

    /// Every heart-rate value in the span, with series samples expanded to
    /// their individual readings.
    func heartRate(from: Date, to: Date) async throws -> [HRValue] {
        let predicate = HKQuery.predicateForSamples(withStart: from.addingTimeInterval(-5), end: to.addingTimeInterval(5), options: [])
        let unit = bpmUnit
        return try await withCheckedThrowingContinuation { cont in
            var values: [HRValue] = []
            var resumed = false
            let q = HKQuantitySeriesSampleQuery(quantityType: HKQuantityType(.heartRate), predicate: predicate) {
                _, quantity, interval, _, done, error in
                if resumed { return }
                if let error {
                    resumed = true
                    cont.resume(throwing: error)
                    return
                }
                if let quantity, let interval {
                    values.append(HRValue(start: interval.start, end: interval.end, bpm: quantity.doubleValue(for: unit)))
                }
                if done {
                    resumed = true
                    cont.resume(returning: values.sorted { $0.start < $1.start })
                }
            }
            store.execute(q)
        }
    }

    func route(for workout: HKWorkout) async throws -> [CLLocation] {
        let routes: [HKWorkoutRoute] = try await withCheckedThrowingContinuation { cont in
            let q = HKSampleQuery(sampleType: HKSeriesType.workoutRoute(), predicate: HKQuery.predicateForObjects(from: workout),
                                  limit: HKObjectQueryNoLimit, sortDescriptors: nil) { _, samples, error in
                if let error { cont.resume(throwing: error); return }
                cont.resume(returning: (samples as? [HKWorkoutRoute]) ?? [])
            }
            store.execute(q)
        }
        var all: [CLLocation] = []
        for r in routes {
            let locs: [CLLocation] = try await withCheckedThrowingContinuation { cont in
                var collected: [CLLocation] = []
                var resumed = false
                let q = HKWorkoutRouteQuery(route: r) { _, batch, done, error in
                    if resumed { return }
                    if let error {
                        resumed = true
                        cont.resume(throwing: error)
                        return
                    }
                    if let batch { collected.append(contentsOf: batch) }
                    if done {
                        resumed = true
                        cont.resume(returning: collected)
                    }
                }
                store.execute(q)
            }
            all.append(contentsOf: locs)
        }
        return all.sorted { $0.timestamp < $1.timestamp }
    }
}
