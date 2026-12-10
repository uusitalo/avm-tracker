import SwiftUI
import CoreMotion
import WatchKit

/// (1.19.0) Teaches the watch one of your guns: you fire about ten shots, the microphone
/// learns how loud your gun is at your wrist and the wrist sensor learns whether it kicks.
/// An HPA rifle that hardly kicks is then counted from its sound; a gas blowback from sound + kick.
final class GunTeacher: ObservableObject {
    enum Step { case intro, listening, done, failed }
    @Published var step: Step = .intro
    @Published var heard = 0
    @Published var felt = 0
    @Published var lastDB: Double?
    @Published var secondsLeft = 30
    @Published var result: GunProfile?
    @Published var problem = ""

    private let mic = ShotMic()
    private let motion = CMMotionManager()
    private let queue = OperationQueue()
    private var detector: RecoilDetector?
    private var sounds: [(t: Double, db: Double)] = []
    private var kicks: [Double] = []
    private let lock = NSLock()
    private var task: Task<Void, Never>?
    var name = "Gun"

    @MainActor func start() {
        guard ShotMic.permission == .granted else {
            ShotMic.askPermission { ok in
                Task { @MainActor in
                    if ok { self.start() } else { self.problem = "Allow the microphone for AVM Tracker in the watch's Settings › Privacy."; self.step = .failed }
                }
            }
            return
        }
        sounds = []; kicks = []; heard = 0; felt = 0; lastDB = nil
        queue.maxConcurrentOperationCount = 1
        mic.onSound = { [weak self] t, db in
            guard let self else { return }
            self.lock.lock(); self.sounds.append((t, db)); self.lock.unlock()
            DispatchQueue.main.async {
                // only the loud ones are counted on screen (your gun, not talk or footsteps)
                if db > -25 { self.heard += 1 }
                self.lastDB = db
            }
        }
        // (1.20.5) the microphone starts off the main thread; carry on when it is on
        mic.start { [weak self] ok, why in
            guard let self else { return }
            Task { @MainActor in
                guard ok else { self.problem = why ?? "The microphone did not start."; self.step = .failed; return }
                self.startListening()
            }
        }
    }

    @MainActor private func startListening() {
        if motion.isAccelerometerAvailable {
            let det = RecoilDetector(config: .forRate(100))
            det.onRecoil = { [weak self] t, _ in
                guard let self else { return }
                self.lock.lock(); self.kicks.append(t); self.lock.unlock()
                DispatchQueue.main.async { self.felt += 1 }
            }
            detector = det
            let boot = Date().timeIntervalSince1970 - ProcessInfo.processInfo.systemUptime
            motion.accelerometerUpdateInterval = 1.0 / 100.0
            motion.startAccelerometerUpdates(to: queue) { d, _ in
                guard let d else { return }
                det.process(t: boot + d.timestamp, x: d.acceleration.x, y: d.acceleration.y, z: d.acceleration.z)
            }
        }
        step = .listening
        WKInterfaceDevice.current().play(.start)
        task = Task { @MainActor in
            secondsLeft = 30
            while secondsLeft > 0 {
                try? await Task.sleep(nanoseconds: 1_000_000_000)
                if Task.isCancelled { return }
                secondsLeft -= 1
                if heard >= 12 { break }          // enough shots: finish early
            }
            finish()
        }
    }

    @MainActor func finish() {
        task?.cancel()
        mic.stop()
        motion.stopAccelerometerUpdates()
        lock.lock(); let s = sounds, k = kicks; lock.unlock()
        if let p = GunProfile.learn(name: name, sounds: s, kicks: k) {
            result = p
            step = .done
            WKInterfaceDevice.current().play(.success)
        } else {
            problem = "Heard \(s.filter { $0.db > -25 }.count) loud shots – at least 5 are needed. Try again a little closer, outdoors."
            step = .failed
            WKInterfaceDevice.current().play(.failure)
        }
    }

    @MainActor func cancel() {
        task?.cancel()
        mic.stop()
        motion.stopAccelerometerUpdates()
    }
}

struct GunTeachView: View {
    @StateObject private var teacher = GunTeacher()
    @EnvironmentObject private var manager: WorkoutManager
    @Environment(\.dismiss) private var dismiss
    @State private var name = "Gun \(WatchSettings.guns.count + 1)"
    private let presets = ["HPA", "AEG", "GBB", "Sniper", "Pistol", "Shotgun"]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                switch teacher.step {
                case .intro:
                    Text("Teach a gun").font(.headline)
                    if manager.phase == .running || manager.phase == .paused {
                        Text("End the game first – the microphone is busy listening for shots.")
                            .font(.footnote).foregroundStyle(.orange)
                    } else {
                        TextField("Name", text: $name)
                        ScrollView(.horizontal) {
                            HStack(spacing: 6) {
                                ForEach(presets, id: \.self) { p in
                                    Button(p) { name = p }
                                        .font(.caption2.weight(.semibold))
                                        .buttonStyle(.bordered)
                                        .buttonBorderShape(.capsule)
                                }
                            }
                        }
                        .scrollIndicators(.hidden)
                        Text("Wear the watch as in a game and hold the gun as you shoot. Fire 10 single shots, a second apart, somewhere quiet.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button {
                            teacher.name = name.isEmpty ? "Gun" : name
                            teacher.start()
                        } label: {
                            Label("Listen", systemImage: "mic.fill").frame(maxWidth: .infinity)
                        }
                        .buttonBorderShape(.capsule)
                        .primaryGlassButton(.orange)
                    }
                case .listening:
                    Text("Fire 10 shots").font(.headline)
                    HStack(alignment: .firstTextBaseline) {
                        Text("\(teacher.heard)").font(.system(size: 44, weight: .heavy, design: .rounded)).monospacedDigit()
                        Text("heard").foregroundStyle(.secondary)
                        Spacer()
                        Text("\(teacher.secondsLeft) s").font(.footnote).foregroundStyle(.secondary).monospacedDigit()
                    }
                    Text("Wrist kicks: \(teacher.felt)").font(.footnote).foregroundStyle(.secondary)
                    if let db = teacher.lastDB {
                        ProgressView(value: max(0, min(1, (db + 40) / 40))).tint(db > -25 ? .orange : .gray)
                    }
                    Button { teacher.finish() } label: { Text("Done").frame(maxWidth: .infinity) }
                        .buttonBorderShape(.capsule)
                        .secondaryGlassButton()
                case .done:
                    if let p = teacher.result {
                        Label(p.name, systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(.green)
                        Text("\(p.shotsTaught) shots, \(Int(p.soundDB)) dB at the wrist. Kicked in \(Int((p.kickRate * 100).rounded())) %.")
                            .font(.footnote)
                        Text(p.kicks ? "Shots are counted when the sound and the wrist kick come together – bumps and other players' shots are left out."
                                     : "It hardly kicks, so shots are counted from the sound. Quieter shots (other players) are left out.")
                            .font(.footnote).foregroundStyle(.secondary)
                        Button {
                            var all = WatchSettings.guns
                            all.append(p)
                            WatchSettings.guns = all
                            UserDefaults.standard.set(p.id, forKey: WatchSettings.Keys.activeGun)
                            dismiss()
                        } label: { Text("Save & use").frame(maxWidth: .infinity) }
                            .buttonBorderShape(.capsule)
                            .primaryGlassButton(.green)
                    }
                case .failed:
                    Text("Didn't learn it").font(.headline).foregroundStyle(.orange)
                    Text(tr(teacher.problem)).font(.footnote)
                    Button { teacher.start() } label: { Text("Try again").frame(maxWidth: .infinity) }
                        .buttonBorderShape(.capsule)
                        .secondaryGlassButton()
                }
            }
        }
        .navigationTitle("Gun")
        .dynamicTypeSize(...DynamicTypeSize.large)
        .onDisappear { teacher.cancel() }
    }
}

/// (1.19.0) Settings › Guns: the microphone switch, the learned guns and which one is in use.
struct GunSettingsSection: View {
    @AppStorage(WatchSettings.Keys.micShots) private var micShots = true
    @AppStorage(WatchSettings.Keys.activeGun) private var activeGun = ""
    @State private var guns = WatchSettings.guns

    var body: some View {
        Section {
            Toggle(isOn: $micShots) {
                Label { Text("Hear shots") } icon: { Image(systemName: "mic.fill").foregroundStyle(.orange) }
            }
            .techRow(.orange)
            if micShots {
                Button { activeGun = "" } label: {
                    HStack {
                        Text("Any gun")
                        Spacer()
                        if activeGun.isEmpty || !guns.contains(where: { $0.id == activeGun }) { Image(systemName: "checkmark").foregroundStyle(.orange) }
                    }
                }
                ForEach(guns) { g in
                    Button { activeGun = g.id } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 1) {
                                Text(g.name)
                                Text(g.kindText).font(.caption2).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if g.id == activeGun { Image(systemName: "checkmark").foregroundStyle(.orange) }
                        }
                    }
                }
                .onDelete { idx in
                    guns.remove(atOffsets: idx)
                    WatchSettings.guns = guns
                }
                NavigationLink {
                    GunTeachView()
                } label: {
                    Label { Text("Teach a gun…") } icon: { Image(systemName: "graduationcap.fill").foregroundStyle(.orange) }
                }
            }
            Text(micShots
                 ? "The microphone listens for the crack of your shots (nothing is recorded). Any gun: the wrist kick counts, the sound is added. A taught gun: an HPA is counted from its sound, a gas blowback from sound + kick, and other players' shots are left out."
                 : "Off: shots are counted from the wrist kick only.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        } header: {
            TechHeader("Guns")
        }
        .onAppear { guns = WatchSettings.guns }
    }
}
