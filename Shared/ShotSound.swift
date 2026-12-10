import Foundation

// (1.19.0) Shots from the watch's microphone, together with the wrist kick.
//
// The microphone is the sensor closest to the gun: the crack of a shot reaches it
// a few milliseconds after the gun fires, even from an HPA rifle that barely kicks.
// SoundOnsetDetector finds the sharp start of a loud sound in the audio stream;
// ShotFusion pairs those sounds with the wrist kicks and decides what was your shot.

/// A gun the watch has learned (Settings › Guns › Teach a new gun).
public struct GunProfile: Codable, Hashable, Identifiable {
    public var id: String
    public var name: String
    /// Median loudness of your own shots at the watch, dB below full scale (e.g. -6).
    public var soundDB: Double
    /// Share of the taught shots that also kicked the wrist (0…1). Low = HPA / AEG, high = gas blowback.
    public var kickRate: Double
    /// Median time from the wrist kick to the sound reaching the microphone, s (audio latency included).
    public var delay: Double
    public var shotsTaught: Int
    public var taught: Date

    public init(id: String = UUID().uuidString, name: String, soundDB: Double, kickRate: Double, delay: Double, shotsTaught: Int, taught: Date = Date()) {
        self.id = id; self.name = name; self.soundDB = soundDB; self.kickRate = kickRate
        self.delay = delay; self.shotsTaught = shotsTaught; self.taught = taught
    }

    /// Kicks are trusted only when most taught shots kicked.
    public var kicks: Bool { kickRate >= 0.6 }
    /// A sound at least this loud counts as your gun.
    public var soundMinDB: Double { min(-3, soundDB - 8) }
    public var kindText: String { kicks ? "sound + kick" : "sound" }

    /// Learns a profile from what was heard and felt while you fired your shots.
    /// The loudest sounds are your gun; quieter ones (echo, other players) are left out.
    public static func learn(name: String, sounds: [(t: Double, db: Double)], kicks: [Double]) -> GunProfile? {
        guard let loudest = sounds.map(\.db).max() else { return nil }
        let mine = sounds.filter { $0.db >= loudest - 15 }
        guard mine.count >= 5 else { return nil }
        let levels = mine.map(\.db).sorted()
        let median = levels[levels.count / 2]
        var delays: [Double] = []
        for s in mine {
            if let k = kicks.min(by: { abs(s.t - $0) < abs(s.t - $1) }), abs(s.t - k) <= 0.12 { delays.append(s.t - k) }
        }
        delays.sort()
        let delay = delays.isEmpty ? 0 : delays[delays.count / 2]
        return GunProfile(name: name, soundDB: median, kickRate: Double(delays.count) / Double(mine.count),
                          delay: delay, shotsTaught: mine.count)
    }
}

/// Finds the sharp starts of loud sounds (a shot's crack) in microphone samples.
public final class SoundOnsetDetector {
    /// (time, peak level dBFS) of each onset
    public var onOnset: ((Double, Double) -> Void)?
    public var ratio: Double = 7          // the crack must stand out ×7 (≈17 dB) over the last 0.3 s
    public var floorDB: Double = -38      // and be at least this loud
    public var refractory: Double = 0.04  // s between two onsets (fastest full-auto is ~25 shots/s)

    private var slow: Double = 0
    private var fast: Double = 0
    private var inPeak = false
    private var peak: Double = 0
    private var onsetT: Double = 0
    private var nextAllowed = -Double.infinity
    private var started = false

    public init() {}

    /// samples: mono, -1…1. t0: time of the first sample (unix s).
    public func process(_ samples: UnsafeBufferPointer<Float>, sampleRate: Double, t0: Double) {
        guard sampleRate > 0 else { return }
        let dt = 1 / sampleRate
        let ks = dt / 0.3
        let kr = exp(-dt / 0.003)
        let floorAmp = pow(10, floorDB / 20)
        for (i, v) in samples.enumerated() {
            let a = Double(abs(v))
            if !started { slow = a; started = true }
            fast = max(a, fast * kr)
            let t = t0 + Double(i) * dt
            if inPeak {
                peak = max(peak, a)
                if t - onsetT >= 0.008 {
                    inPeak = false
                    onOnset?(onsetT, 20 * log10(max(peak, 1e-6)))
                }
            } else if t >= nextAllowed && fast > floorAmp && fast > slow * ratio {
                inPeak = true
                peak = fast
                onsetT = t
                nextAllowed = t + refractory
            }
            slow += (a - slow) * ks
        }
    }
}

/// Pairs wrist kicks with microphone sounds and decides which were your shots.
public final class ShotFusion {
    public enum Event: Equatable {
        /// your shot: time, kick g (if felt), sound dB (if heard)
        case shot(t: Double, g: Double?, db: Double?)
        /// a kick with no sound of your gun – a bump, not a shot (only when the gun is known to kick and be heard)
        case kickOnly(t: Double, g: Double)
        /// a loud sound that was not your shot – someone near you, a hit, a door
        case bang(t: Double, db: Double)
    }

    public let gun: GunProfile?
    public let micOn: Bool
    private var kicks: [(t: Double, g: Double)] = []
    private var sounds: [(t: Double, db: Double)] = []

    public init(gun: GunProfile?, micOn: Bool) {
        self.gun = micOn ? gun : nil
        self.micOn = micOn
    }

    public func addKick(t: Double, g: Double) { kicks.append((t, g)) }
    public func addSound(t: Double, db: Double) { sounds.append((t, db)) }

    /// Decides everything older than `limit` (call with now − 1 s; .infinity at the end).
    public func release(before limit: Double) -> [Event] {
        let delay = gun?.delay ?? 0
        let window = gun == nil ? 0.1 : 0.06
        let cut = limit == .infinity ? limit : limit - window - abs(delay)
        let ks = kicks.filter { $0.t < cut }
        guard !ks.isEmpty || sounds.contains(where: { $0.t < cut }) else { return [] }
        kicks.removeAll { $0.t < cut }
        // sounds a little newer than `cut` may still pair with the kicks being decided
        let reach = limit == .infinity ? limit : cut + window + abs(delay)
        let ss = sounds.filter { $0.t < reach }
        var used = Set<Int>()
        var events: [Event] = []
        for k in ks {
            var best: Int?
            for (i, s) in ss.enumerated() where !used.contains(i) {
                let err = abs(s.t - k.t - delay)
                if err <= window, best.map({ err < abs(ss[$0].t - k.t - delay) }) ?? true { best = i }
            }
            let snd = best.map { ss[$0] }
            if let b = best { used.insert(b) }
            if let gun {
                if gun.kicks {
                    if let snd, snd.db >= gun.soundMinDB { events.append(.shot(t: k.t, g: k.g, db: snd.db)) }
                    else { events.append(.kickOnly(t: k.t, g: k.g)); if let snd { events.append(.bang(t: snd.t, db: snd.db)) } }
                } else {
                    // a gun that hardly kicks: the sound decides, the kick is extra
                    if let snd, snd.db >= gun.soundMinDB { events.append(.shot(t: k.t, g: k.g, db: snd.db)) }
                    else if let snd { events.append(.bang(t: snd.t, db: snd.db)) }
                    // an unheard kick from such a gun is a bump: left out
                }
            } else {
                events.append(.shot(t: k.t, g: k.g, db: snd?.db))
            }
        }
        var spent: [(t: Double, db: Double)] = used.map { ss[$0] }
        for (i, s) in ss.enumerated() where !used.contains(i) && s.t < cut {
            spent.append(s)
            if let gun, !gun.kicks, s.db >= gun.soundMinDB {
                events.append(.shot(t: s.t - delay, g: nil, db: s.db))
            } else {
                events.append(.bang(t: s.t, db: s.db))
            }
        }
        sounds.removeAll { x in spent.contains { $0.t == x.t && $0.db == x.db } }
        return events.sorted { Self.time($0) < Self.time($1) }
    }

    static func time(_ e: Event) -> Double {
        switch e {
        case .shot(let t, _, _): return t
        case .kickOnly(let t, _): return t
        case .bang(let t, _): return t
        }
    }
}
