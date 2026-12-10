import Foundation

// Moments worth showing, found without GPS (so they work indoors too):
// sprints (fast steps), pushes (hard body movement), shot bursts (wrist
// recoil), heart-rate spikes, and quiet spells (for cutting out waiting).

public struct ActionMoment: Equatable, Identifiable {
    public var id: String { "\(kind)-\(Int(start * 10))" }
    public var start: Double
    public var end: Double
    public var kind: String      // sprint, push, shots, effort, quiet
    public var score: Double     // 0...1, how strong
    public var duration: Double { end - start }

    public var title: String {
        switch kind {
        case "sprint": return "Sprint"
        case "push": return "Push"
        case "shots": return "Shot burst"
        case "effort": return "Heart rate spike"
        case "quiet": return "Quiet"
        default: return kind.capitalized
        }
    }
}

public extension Session {

    /// Body movement per second (mean of the 10 windows), g. Empty for logs without it.
    func activityPerSecond() -> [(t: Double, act: Double)] {
        motion.compactMap { w in
            guard let a = w.act, !a.isEmpty else { return nil }
            return (w.t, a.reduce(0, +) / Double(a.count))
        }
    }

    /// Steps per minute at time t (the latest pedometer reading within 8 s).
    func cadence(at t: Double) -> Double? {
        let p = pedometer
        guard let first = p.first, first.t <= t else { return nil }
        var lo = 0, hi = p.count - 1
        while lo < hi {
            let mid = (lo + hi + 1) / 2
            if p[mid].t <= t { lo = mid } else { hi = mid - 1 }
        }
        guard t - p[lo].t <= 8, let c = p[lo].cad else { return nil }
        return c * 60
    }

    func actionMoments() -> [ActionMoment] {
        let a = max(startTime, heartRate.first?.t ?? startTime, pedometer.first?.t ?? startTime, motion.first?.t ?? startTime)
        let b = endTime
        guard b > a else { return [] }
        var out: [ActionMoment] = []

        // runs of seconds where a test holds
        func runs(_ test: (Double) -> Double?, minLength: Double, kind: String, score: ([Double]) -> Double) {
            var start: Double?
            var values: [Double] = []
            var t = a.rounded(.down)
            while t <= b + 1 {
                if t <= b, let v = test(t) {
                    if start == nil { start = t; values = [] }
                    values.append(v)
                } else if let s = start {
                    if t - s >= minLength { out.append(ActionMoment(start: s, end: t, kind: kind, score: min(1, max(0, score(values))))) }
                    start = nil
                }
                t += 1
            }
        }

        // sprints: 150+ steps a minute for 3 s or more
        runs({ t in
            guard let c = cadence(at: t), c >= 150 else { return nil }
            return c
        }, minLength: 3, kind: "sprint") { v in
            (v.reduce(0, +) / Double(v.count) - 140) / 50 + Double(v.count) / 20
        }

        // pushes: hard body movement for 2 s or more (needs a log with body movement)
        let act = activityPerSecond()
        if !act.isEmpty {
            var byS: [Int: Double] = [:]
            for x in act { byS[Int(x.t), default: 0] = max(byS[Int(x.t)] ?? 0, x.act) }
            runs({ t in
                guard let v = byS[Int(t)], v >= 0.45 else { return nil }
                return v
            }, minLength: 2, kind: "push") { v in
                (v.reduce(0, +) / Double(v.count) - 0.45) / 0.6 + 0.3
            }
            // quiet: almost still for 30 s or more, during a round (time to cut)
            let inGame = inGameChecker()
            runs({ t in
                guard inGame(t), let v = byS[Int(t)], v < 0.06, (cadence(at: t) ?? 0) < 20 else { return nil }
                return v
            }, minLength: 30, kind: "quiet") { _ in 0.2 }
        }

        // shot bursts: 3+ wrist shots with no gap over 5 s
        var burst: [RecoilEvent] = []
        func flushBurst() {
            if burst.count >= 3, let f = burst.first, let l = burst.last {
                out.append(ActionMoment(start: f.t - 1, end: l.t + 1, kind: "shots", score: min(1, Double(burst.count) / 10)))
            }
            burst = []
        }
        for r in recoils {
            if let last = burst.last, r.t - last.t > 5 { flushBurst() }
            burst.append(r)
        }
        flushBurst()

        // heart-rate spikes: up 15+ bpm within 30 s
        if heartRate.count > 10 {
            var t = a + 30
            var lastSpike = -Double.infinity
            while t <= b {
                if let now = heartRate(at: t) {
                    var low = now
                    var s = t - 30
                    while s < t { if let v = heartRate(at: s) { low = min(low, v) }; s += 3 }
                    let rise = now - low
                    if rise >= 15 && t - lastSpike > 30 {
                        out.append(ActionMoment(start: t - 20, end: t + 5, kind: "effort", score: min(1, rise / 40)))
                        lastSpike = t
                    }
                }
                t += 2
            }
        }
        return out.sorted { $0.start < $1.start }
    }
}
