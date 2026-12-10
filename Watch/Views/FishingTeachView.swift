import SwiftUI
import CoreMotion
import WatchKit

/// (1.16.0) Teaching mode: you cast a few times, then reel, and the watch sets its limits from your own movement.
final class FishingTeacher: ObservableObject {
    enum Step { case intro, casts, reeling, done, failed }
    @Published var step: Step = .intro
    @Published var left = 0
    @Published var level = 0.0            // the movement right now, g
    @Published var result: FishingTeaching?

    private let motion = CMMotionManager()
    private let queue = OperationQueue()
    private var detector: RecoilDetector?
    private var casts: [(rms: Double, x: Double, y: Double, z: Double)] = []
    private var reeling: [(rms: Double, x: Double, y: Double, z: Double)] = []
    private var recordingCasts = false
    private var recordingReel = false
    private var task: Task<Void, Never>?

    private var live = false
    private let lock = NSLock()

    private func take(_ rms: Double, _ x: Double, _ y: Double, _ z: Double) {
        lock.lock()
        if recordingCasts { casts.append((rms, x, y, z)) }
        if recordingReel { reeling.append((rms, x, y, z)) }
        lock.unlock()
        DispatchQueue.main.async { self.level = rms }
    }

    @MainActor func start() {
        casts = []; reeling = []
        queue.maxConcurrentOperationCount = 1
        live = WorkoutManager.shared.isFishingNow
        if live {
            // during a fishing recording: the recording's own sensor (it keeps running with the wrist down)
            WorkoutManager.shared.tapBody { [weak self] rms, x, y, z in self?.take(rms, x, y, z) }
        } else {
            guard motion.isAccelerometerAvailable else { step = .failed; return }
            let det = RecoilDetector(config: .forRate(100))
            det.onBody = { [weak self] _, rms, x, y, z in self?.take(rms, x, y, z) }
            detector = det
            let boot = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
            motion.accelerometerUpdateInterval = 1.0 / 100.0
            motion.startAccelerometerUpdates(to: queue) { d, _ in
                guard let d else { return }
                det.process(t: boot + d.timestamp, x: d.acceleration.x, y: d.acceleration.y, z: d.acceleration.z)
            }
        }
        task = Task { @MainActor in
            // 1. casts: 25 s, as many as you like (three is enough)
            self.step = .casts
            self.lock.withLock { self.recordingCasts = true }
            WKInterfaceDevice.current().play(.start)
            if await self.count(25) { return }
            self.lock.withLock { self.recordingCasts = false }
            // 2. reeling: 3 s to get going, then 12 s recorded
            self.step = .reeling
            WKInterfaceDevice.current().play(.directionUp)
            if await self.count(3) { return }
            self.lock.withLock { self.recordingReel = true }
            if await self.count(12) { return }
            let (c, r) = self.lock.withLock {
                self.recordingReel = false
                return (self.casts, self.reeling)
            }
            self.stopSensors()
            if let t = FishingTeaching.learn(casts: c, reeling: r, now: Date().timeIntervalSince1970) {
                WatchSettings.taught = t
                if self.live { WorkoutManager.shared.applyTaught(t) }
                self.result = t
                self.step = .done
                WKInterfaceDevice.current().play(.success)
            } else {
                self.step = .failed
                WKInterfaceDevice.current().play(.failure)
            }
        }
    }

    /// Counts seconds down; true when cancelled.
    @MainActor private func count(_ seconds: Int) async -> Bool {
        for n in stride(from: seconds, through: 1, by: -1) {
            left = n
            try? await Task.sleep(nanoseconds: 1_000_000_000)
            if Task.isCancelled { return true }
        }
        return false
    }

    @MainActor private func stopSensors() {
        if live { WorkoutManager.shared.tapBody(nil) }
        if motion.isAccelerometerActive { motion.stopAccelerometerUpdates() }
    }

    @MainActor func stop() {
        task?.cancel()
        task = nil
        stopSensors()
    }
}

struct FishingTeachView: View {
    @StateObject private var teacher = FishingTeacher()
    @EnvironmentObject private var manager: WorkoutManager
    @State private var taught = WatchSettings.taught

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                switch teacher.step {
                case .intro:
                    Text("Teach the watch your casts").font(.system(.headline, design: .rounded))
                    Text("With the rod in your hands and the watch where you wear it: first cast three times or more (25 s), then reel steadily (15 s). The watch ticks when to change.")
                        .font(.caption2).foregroundStyle(.secondary)
                    if let t = taught {
                        Text(String(format: "Taught: a cast counts from %.2f g", t.castLimit)).font(.caption2.bold())
                        Text(t.note).font(.system(size: 10)).foregroundStyle(.secondary)
                    }
                    Button { teacher.start() } label: { Text("Start").frame(maxWidth: .infinity) }
                        .primaryGlassButton(.teal)
                        .disabled(!manager.isFishingNow && manager.phase != .idle && manager.phase != .summary)
                    if !manager.isFishingNow {
                        Text("Best done during a Fishing recording (its second page has this too): then the sensor keeps running when your wrist is down. Here the screen must stay awake.")
                            .font(.system(size: 10)).foregroundStyle(.orange)
                    }
                    if taught != nil {
                        Button { WatchSettings.taught = nil; taught = nil } label: { Text("Forget the teaching").frame(maxWidth: .infinity) }
                            .secondaryGlassButton()
                    }
                case .casts:
                    phase("CAST NOW", "Three casts or more, a couple of seconds apart", .teal)
                case .reeling:
                    phase("REEL NOW", "Steady turns, as when bringing the lure in", .green)
                case .done:
                    Label("Learned", systemImage: "checkmark.circle.fill").font(.headline).foregroundStyle(.green)
                    if let t = teacher.result {
                        Text(String(format: "A cast counts from %.2f g", t.castLimit)).font(.footnote.bold())
                        Text(t.note).font(.caption2).foregroundStyle(.secondary)
                    }
                    Text("In use now when taught during a recording, else from the next one. Teach again any time – a new rod or lure can feel different.")
                        .font(.caption2).foregroundStyle(.secondary)
                case .failed:
                    Label("No casts felt", systemImage: "xmark.circle.fill").font(.headline).foregroundStyle(.orange)
                    Text("The watch did not feel a clear swing. Try again with real casts, or use the Cast sensitivity setting.")
                        .font(.caption2).foregroundStyle(.secondary)
                    Button { teacher.start() } label: { Text("Try again").frame(maxWidth: .infinity) }.primaryGlassButton(.teal)
                }
            }
            .padding(.horizontal, 4)
        }
        .navigationTitle("Teach")
        .dynamicTypeSize(...DynamicTypeSize.large)
        .onDisappear { teacher.stop(); taught = WatchSettings.taught }
    }

    private func phase(_ title: String, _ sub: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text(tr(title)).font(.system(size: 22, weight: .heavy, design: .rounded)).foregroundStyle(color)
                Spacer()
                Text("\(teacher.left)").font(.system(size: 26, weight: .bold, design: .rounded)).monospacedDigit()
            }
            Text(tr(sub)).font(.caption2).foregroundStyle(.secondary)
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.white.opacity(0.12))
                    Capsule().fill(color).frame(width: max(4, min(1, teacher.level / 2.0) * geo.size.width))
                }
            }
            .frame(height: 10)
            Text(String(format: "%.2f g", teacher.level)).font(.caption2).monospacedDigit().foregroundStyle(.secondary)
        }
    }
}
