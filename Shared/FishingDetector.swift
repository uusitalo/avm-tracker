import Foundation

// (1.14.0) Fishing: casts and reeling from the wrist's movement.
//
// Fed ten times a second with the body movement of the wrist (see RecoilDetector: `act` RMS and its signed mean, in g).
//  • A cast is one hard swing: movement over the threshold, then nothing like it for 3 s.
//  • Reeling is a steady turning of the hand: the signed movement repeats itself 0.8–3.3 times a second for a while,
//    while you are not walking (steps look the same to the wrist). Turns ≈ time × how fast it repeats.
// The watch on the casting arm counts casts best; on the hand that turns the reel it counts reeling best.

/// (1.16.0) Learned from you: a few casts and some reeling (the watch's Settings › Fishing › Teach).
public struct FishingTeaching: Codable, Equatable {
    public var castLimit: Double       // g: a cast counts from here
    public var castPeaks: [Double]     // your casts, as taught
    public var reelPeak: Double        // the hardest movement while reeling
    public var reelLevel: Double       // the reeling's steady strength on the axis that turns
    public var date: Double
    public var note: String

    /// From what was recorded: 0.1 s windows of (movement in every direction, movement along x, y, z).
    public static func learn(casts: [(rms: Double, x: Double, y: Double, z: Double)],
                             reeling: [(rms: Double, x: Double, y: Double, z: Double)], now: Double) -> FishingTeaching? {
        // the casts: the strongest bursts, at least 1.5 s apart
        var peaks: [Double] = []
        var i = 0
        let r = casts.map(\.rms)
        while i < r.count {
            let hi = min(r.count, i + 15)
            if let m = r[i..<hi].max(), m >= 0.12, let at = r[i..<hi].firstIndex(of: m) {
                // a peak, when nothing stronger follows within 1.5 s
                let after = r[at..<min(r.count, at + 15)].max() ?? m
                if after <= m { peaks.append(m); i = at + 15; continue }
                i = at + 1
            } else { i = hi }
        }
        peaks.sort(by: >)
        let best = Array(peaks.prefix(5))
        guard let weakest = best.last, !best.isEmpty else { return nil }
        var reelPeak = 0.0, level = 0.0
        if reeling.count >= 20 {
            let sorted = reeling.map(\.rms).sorted()
            reelPeak = sorted[Int(Double(sorted.count - 1) * 0.95)]
            for axis in 0..<3 {
                let v = reeling.map { axis == 0 ? $0.x : axis == 1 ? $0.y : $0.z }
                let m = v.reduce(0, +) / Double(v.count)
                let sd = (v.reduce(0) { $0 + ($1 - m) * ($1 - m) } / Double(v.count)).squareRoot()
                level = max(level, sd)
            }
        }
        // half-way (weighted to the reeling side) between your reeling and your weakest cast
        var limit = weakest * 0.6
        var note = "Casts \(best.map { String(format: "%.2f", $0) }.joined(separator: ", ")) g"
        if reelPeak > 0 {
            note += String(format: " · reeling up to %.2f g", reelPeak)
            if reelPeak * 1.3 < weakest * 0.9 {
                limit = max(limit, reelPeak * 1.3)
            } else {
                limit = weakest * 0.8
                note += " – your reeling is almost as strong as your casts on this wrist: the count leans on a cast being one burst"
            }
        }
        return FishingTeaching(castLimit: min(2.5, max(0.1, limit)), castPeaks: best, reelPeak: reelPeak, reelLevel: level, date: now, note: note)
    }
}

public struct ReelSpell: Equatable, Identifiable {
    public var id: Double { start }
    public var start: Double
    public var end: Double
    public var turns: Double
    public var duration: Double { end - start }
}

public struct CastEvent: Equatable { public var t: Double; public var g: Double; public var by: String? }

public final class FishingDetector {
    public struct Config {
        public var castThreshold = 0.9      // g (RMS of body movement in a 0.1 s window)
        public var castGap = 3.0            // s between casts
        public var reelMin = 0.03           // g: less is a still hand
        public var reelMax = 0.55           // g: more is not reeling
        public var periodic = 0.5           // how well the movement must repeat itself (0…1)
        public var castStandOut = 2.5       // a cast is this many times the movement just before it
        public init() {}

        public static func forSensitivity(_ s: Int) -> Config {
            var c = Config()
            switch s {
            case 0: c.periodic = 0.6
            case 2: c.periodic = 0.42
            default: break
            }
            return c
        }

        /// (1.15.1) The cast limit for a sensitivity 1 (only hard casts) … 5 (gentle flicks too), in g.
        public static func castLimit(_ level: Int) -> Double {
            [1.0, 0.75, 0.55, 0.4, 0.28][max(1, min(5, level)) - 1]
        }

        /// (1.15.0) For how you fish: is the watch on the hand that holds the rod (else on the hand that turns the reel),
        /// and do you cast with two hands.
        public static func forSetup(sensitivity: Int, watchOnRodHand: Bool, twoHanded: Bool, castLevel: Int = 3) -> Config {
            var c = forSensitivity(sensitivity)
            c.castThreshold = castLimit(castLevel)
            if twoHanded {
                c.castThreshold *= 0.9              // both wrists swing, a little less each than one arm alone
            } else if !watchOnRodHand {
                c.castThreshold *= 0.55             // a one-hand cast barely moves the other hand
            }
            if watchOnRodHand {
                // the rod hand only feels the reel's turning as a small steady shake
                c.reelMin = 0.012
                c.reelMax = 0.3
                c.periodic = max(0.35, c.periodic - 0.08)
            }
            return c
        }

        /// (1.16.0) What teaching found: your casts' strength and your reeling's strength (g). Replaces the guesses.
        public mutating func apply(taught: FishingTeaching) {
            castThreshold = taught.castLimit
            if taught.reelLevel > 0 {
                reelMin = max(0.008, taught.reelLevel * 0.35)
                reelMax = max(reelMin * 3, taught.reelLevel * 2.5)
            }
        }
    }

    public var onCast: ((Double, Double) -> Void)?              // (time, peak g)
    public var onReeling: ((Bool, Double) -> Void)?             // (started / stopped, time)
    public var onReelEnd: ((ReelSpell) -> Void)?
    /// (1.15.1) Once a second: the hardest movement of that second (g) and the cast limit – so you can see why a
    /// cast was or was not counted.
    public var onSwing: ((Double, Double) -> Void)?
    private var swingPeak = 0.0
    private var swingT = -Double.infinity
    public var castThreshold: Double { config.castThreshold }
    /// Set from the step counter: steps per second now (walking looks like reeling to the wrist).
    public var stepsPerSecond = 0.0

    public var config: Config
    private var axes: [[Double]] = [[], [], []]
    private var times: [Double] = []
    private var lastWalk = -Double.infinity
    private var recent: [Double] = []          // the movement of the last 2.5 s
    private var afterCast: [Double] = []       // the movement 0.5–1.3 s after a burst
    private var lastCast = -Double.infinity
    private var castPeak: (t: Double, g: Double)?
    private var lastEval = -Double.infinity
    private var yes = 0, no = 0
    private var reelStart: Double?
    private var turns = 0.0
    public private(set) var isReeling = false

    public init(config: Config = Config()) { self.config = config }

    /// One 0.1 s window: its start time, the RMS of the body movement (g) and the mean movement along x, y, z (g).
    public func process(t: Double, rms: Double, x: Double, y: Double, z: Double) {
        if rms > swingPeak { swingPeak = rms }
        if t - swingT >= 1 { onSwing?(swingPeak, config.castThreshold); swingPeak = 0; swingT = t }
        // casts: the peak of a hard swing
        if var p = castPeak {
            if t - p.t < 0.5 { if rms > p.g { p.g = rms; castPeak = p } } else { afterCast.append(rms) }
            if t - p.t >= 1.3 {
                // (1.16.0) a cast dies away; the start of reeling looks the same for a moment but then carries on
                let sorted = afterCast.sorted()
                let after = sorted.isEmpty ? 0 : sorted[sorted.count / 2]
                if after <= p.g * 0.5 {
                    onCast?(p.t, p.g)
                    lastCast = p.t
                    endReel(at: p.t)
                }
                castPeak = nil
                afterCast.removeAll()
            }
        } else if rms >= config.castThreshold, t - lastCast >= config.castGap, !isReeling, yes == 0, standsOut(rms) {
            castPeak = (t, rms)
        }
        recent.append(rms)
        if recent.count > 25 { recent.removeFirst(recent.count - 25) }
        if stepsPerSecond > 0.7 { lastWalk = t }

        axes[0].append(x); axes[1].append(y); axes[2].append(z)
        times.append(t)
        if times.count > 30 {
            for k in 0..<3 { axes[k].removeFirst(axes[k].count - 30) }
            times.removeFirst(times.count - 30)
        }
        guard times.count == 30, t - lastEval >= 0.5 else { return }
        // a gap in the data: start over
        if let f = times.first, t - f > 4 { axes = [[], [], []]; times.removeAll(); return }
        lastEval = t

        // the axis that moves the most carries the turning
        var sd = 0.0, best = 0.0, bestLag = 0
        for k in 0..<3 {
            let m = axes[k].reduce(0, +) / 30
            let d = axes[k].map { $0 - m }
            let v = d.reduce(0) { $0 + $1 * $1 } / 30
            guard v > sd * sd else { continue }
            sd = v.squareRoot()
            best = 0; bestLag = 0
            for lag in 3...12 {
                var acc = 0.0
                for i in lag..<30 { acc += d[i] * d[i - lag] }
                let r = acc / (v * Double(30 - lag))
                if r > best { best = r; bestLag = lag }
            }
        }
        let walking = t - lastWalk < 4
        let periodic = sd >= config.reelMin && sd <= config.reelMax && best >= config.periodic
            && !walking && castPeak == nil && t - lastCast > 1.0
        if periodic {
            yes += 1; no = 0
            if isReeling { turns += 0.5 * 10 / Double(max(1, bestLag)) }
            if !isReeling && yes >= 2 {
                isReeling = true
                reelStart = t - 1.0
                turns = 1.0 * 10 / Double(max(1, bestLag))
                onReeling?(true, t - 1.0)
            }
        } else {
            no += 1; yes = 0
            if isReeling && no >= 3 { endReel(at: t - 2.5) }
        }
    }

    /// (1.16.0) A cast is one burst out of calm: at least `castStandOut` times the usual movement of the 2 s before it
    /// (the last 0.3 s, the backswing, left out). Reeling is the same strength all the time, so it never stands out.
    private func standsOut(_ rms: Double) -> Bool {
        let before = recent.dropLast(3)
        guard before.count >= 8 else { return true }
        let sorted = before.sorted()
        let median = sorted[sorted.count / 2]
        return rms >= max(median, 0.02) * config.castStandOut
    }

    private func endReel(at t: Double) {
        guard isReeling, let s = reelStart else { return }
        isReeling = false
        reelStart = nil
        yes = 0; no = 0
        let end = max(s, t)
        onReeling?(false, end)
        if end - s >= 2 { onReelEnd?(ReelSpell(start: s, end: end, turns: turns)) }
        turns = 0
    }

    /// Call when the recording stops.
    public func finish(at t: Double) { endReel(at: t) }
}

public struct FishingSummary: Equatable {
    public var casts = 0
    public var reelSeconds = 0.0
    public var reelTurns = 0.0
    public var reels = 0
    public var fish = 0
    public var bites = 0
    public var castsPerFish: Double? { fish > 0 ? Double(casts) / Double(fish) : nil }
}

public extension Session {
    var isFishing: Bool { header.activity == ActivityKind.fishing.rawValue }

    var fishing: FishingSummary {
        var f = FishingSummary()
        f.casts = casts.count
        f.reels = reels.count
        f.reelSeconds = reels.reduce(0) { $0 + $1.duration }
        f.reelTurns = reels.reduce(0) { $0 + $1.turns }
        f.fish = markers.filter { $0.type == MarkerType.fish.rawValue }.count
        f.bites = markers.filter { $0.type == MarkerType.bite.rawValue }.count
        return f
    }
}
