import Foundation

// Indoor games: no GPS, so the path comes from steps and the direction you
// face (dead reckoning), and floors from the barometer. It drifts a few metres
// a minute – good for a mini-map on the hall's floor plan, not for metres.

public struct IndoorPoint: Equatable {
    public var t: Double
    public var x: Double        // metres east of the start
    public var y: Double        // metres north of the start
    public var floor: Int       // 0 = the floor you started on
    public var heading: Double  // degrees
}

public extension Session {

    var isIndoor: Bool { header.indoor ?? false }

    /// Floor changes from the barometer: a level is about `height` metres; it
    /// changes only after the height has moved well past the middle (no flicker).
    func floors(height: Double = 3.0) -> [(t: Double, floor: Int)] {
        guard let first = altitudes.first else { return [] }
        var out: [(t: Double, floor: Int)] = [(first.t, 0)]
        var current = 0
        for a in altitudes {
            let level = a.rel / height
            if level > Double(current) + 0.7 || level < Double(current) - 0.7 {
                current = Int(level.rounded())
                out.append((a.t, current))
            }
        }
        return out
    }

    /// Facing for the step path: the iPhone (steady, gyro-held) or else the watch, in degrees.
    /// Indoors the phone's own frame is used as it is: the path's shape is right,
    /// its turn on the floor plan is set in the video editor.
    func pathHeadings() -> [(t: Double, deg: Double)] {
        if isIndoor {
            let raw = phoneRawHeadings()
            if raw.count > 10 { return raw }
        }
        let report = headingReport(hz: 4)
        if !report.points.isEmpty { return report.points.map { ($0.t, $0.deg) } }
        return headings.map { ($0.t, ($0.tru ?? -1) >= 0 ? $0.tru! : $0.mag) }
    }

    /// The path from steps × stride along the facing direction.
    func indoorPath(defaultStride: Double = 0.72, slice: Double = 0.25) -> [IndoorPoint] {
        let heads = pathHeadings()
        let peds = pedometer.filter { $0.steps >= 0 }
        guard !heads.isEmpty, peds.count >= 2 else { return [] }
        let fl = floors()

        func heading(at t: Double) -> Double? {
            var lo = 0, hi = heads.count - 1
            if t <= heads[0].t { return heads[0].t - t <= 2 ? heads[0].deg : nil }
            if t >= heads[hi].t { return t - heads[hi].t <= 2 ? heads[hi].deg : nil }
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if heads[mid].t <= t { lo = mid } else { hi = mid }
            }
            let a = heads[lo], b = heads[hi]
            return (t - a.t) <= (b.t - t) ? a.deg : b.deg
        }
        func floor(at t: Double) -> Int {
            var f = 0
            for x in fl where x.t <= t { f = x.floor }
            return f
        }

        var x = 0.0, y = 0.0
        var lastH = heads[0].deg
        var out: [IndoorPoint] = [IndoorPoint(t: peds[0].t, x: 0, y: 0, floor: floor(at: peds[0].t), heading: lastH)]
        for i in 1..<peds.count {
            let a = peds[i - 1], b = peds[i]
            let dt = b.t - a.t
            let steps = b.steps - a.steps
            guard dt > 0 else { continue }
            if steps <= 0 {
                out.append(IndoorPoint(t: b.t, x: x, y: y, floor: floor(at: b.t), heading: heading(at: b.t) ?? lastH))
                continue
            }
            var stride = defaultStride
            if let d0 = a.dist, let d1 = b.dist, d1 > d0 { stride = min(1.4, max(0.4, (d1 - d0) / steps)) }
            let dist = steps * stride
            // walking happens over the whole interval (updates come every few seconds)
            let n = max(1, Int((dt / slice).rounded(.up)))
            let part = dist / Double(n)
            for k in 0..<n {
                let tm = a.t + (Double(k) + 0.5) * dt / Double(n)
                let h = heading(at: tm) ?? lastH
                lastH = h
                x += part * sin(h * .pi / 180)
                y += part * cos(h * .pi / 180)
                out.append(IndoorPoint(t: a.t + Double(k + 1) * dt / Double(n), x: x, y: y, floor: floor(at: tm), heading: h))
            }
        }
        return out
    }
}
