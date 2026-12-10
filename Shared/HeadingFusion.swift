import Foundation

// Which way you are facing, for the HUD compass.
//
// Sources, best first:
//  1. iPhone (in a chest pouch / vest): gyro + compass fusion at 10 Hz. Steady,
//     and it turns with your body, not your arm.
//  2. GPS course while you move (direction of travel; useless when standing).
//  3. Apple Watch compass (follows the wrist, so it swings with the arm).
//
// The phone can sit in the pouch any way round. Its "forward" is found
// automatically: the axis that lies most level is used, and the angle between
// that axis and your walking direction is measured from the GPS course every
// time you walk (in 10-minute blocks, so a phone that shifts in the pouch is
// followed). No calibration step is needed.

public struct HeadingPoint: Equatable {
    public var t: Double
    public var deg: Double          // 0 = north, 90 = east
    public var source: String       // phone, gps, watch
}

public struct HeadingReport: Equatable {
    public var points: [HeadingPoint] = []
    public var phoneCalibrated = false
    public var phoneFit: Double?    // 0...1, how well phone heading matched walking direction
    public var phoneOffset: Double? // degrees added to the raw phone axis
    public var shares: [String: Double] = [:]   // fraction of time per source
}

public enum HeadingMath {

    public static func norm360(_ d: Double) -> Double {
        var x = d.truncatingRemainder(dividingBy: 360)
        if x < 0 { x += 360 }
        return x
    }

    /// Signed smallest difference a - b in degrees (-180...180).
    public static func diff(_ a: Double, _ b: Double) -> Double {
        var d = (a - b).truncatingRemainder(dividingBy: 360)
        if d > 180 { d -= 360 }
        if d < -180 { d += 360 }
        return d
    }

    /// Circular mean (degrees) and resultant length 0...1.
    public static func circularMean(_ degs: [Double]) -> (mean: Double, r: Double)? {
        guard !degs.isEmpty else { return nil }
        var sx = 0.0, sy = 0.0
        for d in degs {
            sx += cos(d * .pi / 180)
            sy += sin(d * .pi / 180)
        }
        let n = Double(degs.count)
        return (norm360(atan2(sy, sx) * 180 / .pi), (sx * sx + sy * sy).squareRoot() / n)
    }

    /// Rotation matrix of quaternion [x, y, z, w] (rotates vectors: v' = q v q*).
    static func matrix(_ q: [Double]) -> [[Double]] {
        let x = q[0], y = q[1], z = q[2], w = q[3]
        return [
            [1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)],
        ]
    }

    static func apply(_ m: [[Double]], _ v: [Double], transpose: Bool) -> [Double] {
        if transpose {
            return (0..<3).map { i in m[0][i] * v[0] + m[1][i] * v[1] + m[2][i] * v[2] }
        }
        return (0..<3).map { i in m[i][0] * v[0] + m[i][1] * v[1] + m[i][2] * v[2] }
    }

    /// Works out how a recording's quaternions map phone axes to the world:
    /// the right way round makes the measured gravity point straight down.
    /// Returns (transpose, zUp) or nil if there is too little data.
    public static func frameConvention(_ samples: [PhoneMotion]) -> (transpose: Bool, zUp: Bool)? {
        guard !samples.isEmpty else { return nil }
        let step = max(1, samples.count / 400)
        var scoreA = 0.0, scoreB = 0.0, zA = 0.0, zB = 0.0, n = 0.0
        for i in stride(from: 0, to: samples.count, by: step) {
            let s = samples[i]
            let len = (s.gv[0] * s.gv[0] + s.gv[1] * s.gv[1] + s.gv[2] * s.gv[2]).squareRoot()
            guard len > 0.5 else { continue }
            let g = s.gv.map { $0 / len }
            let m = matrix(s.q)
            let a = apply(m, g, transpose: false), b = apply(m, g, transpose: true)
            scoreA += abs(a[2]); scoreB += abs(b[2])
            zA += a[2]; zB += b[2]
            n += 1
        }
        guard n > 0 else { return nil }
        let useB = scoreB > scoreA
        let z = useB ? zB : zA
        return (useB, z < 0)    // gravity pointing to -Z means Z is up
    }

    /// Raw heading (degrees) of one phone axis, plus how level that axis is (0...1).
    public static func axisHeading(_ s: PhoneMotion, axis: [Double], convention: (transpose: Bool, zUp: Bool)) -> (deg: Double, level: Double) {
        let v = apply(matrix(s.q), axis, transpose: convention.transpose)
        let north = v[0]
        let east = convention.zUp ? -v[1] : v[1]     // right-handed: Z up -> Y west, Z down -> Y east
        let level = (north * north + east * east).squareRoot()
        return (norm360(atan2(east, north) * 180 / .pi), level)
    }
}

public extension Session {

    /// The phone's raw heading series using its most level axis (before the
    /// mounting offset). Also used for the live readout on the phone.
    func phoneRawHeadings() -> [(t: Double, deg: Double)] {
        guard let conv = HeadingMath.frameConvention(phoneMotion) else { return [] }
        // pick the axis that lies most level over the recording: back (z) when the
        // phone stands upright, top (y) when it lies flat
        let axes: [[Double]] = [[0, 0, -1], [0, 1, 0]]
        var best = axes[0]
        var bestLevel = -1.0
        let step = max(1, phoneMotion.count / 400)
        for a in axes {
            var levels: [Double] = []
            for i in stride(from: 0, to: phoneMotion.count, by: step) {
                levels.append(HeadingMath.axisHeading(phoneMotion[i], axis: a, convention: conv).level)
            }
            levels.sort()
            let median = levels.isEmpty ? 0 : levels[levels.count / 2]
            if median > bestLevel { bestLevel = median; best = a }
        }
        return phoneMotion.compactMap { s in
            let h = HeadingMath.axisHeading(s, axis: best, convention: conv)
            return h.level > 0.35 ? (s.t, h.deg) : nil      // axis pointing up/down: no heading
        }
    }

    /// Walking direction samples: (time, course) when moving steadily.
    func walkingCourses(minSpeed: Double = 1.0) -> [(t: Double, deg: Double)] {
        (locations + phoneLocations).compactMap { l in
            guard let c = l.crs, c >= 0, let v = l.spd, v >= minSpeed, l.ha >= 0, l.ha <= 25 else { return nil }
            if let ca = l.ca, ca > 25 || ca < 0 { return nil }
            return (l.t, c)
        }.sorted { $0.t < $1.t }
    }

    /// Fits a raw heading series to the walking direction. Tries the series as-is
    /// and mirrored (a safety net for axis conventions) and keeps the better fit.
    static func fitOffsets(raw: [(t: Double, deg: Double)], courses: [(t: Double, deg: Double)], block: Double = 600)
        -> (mirror: Bool, global: Double, fit: Double, blocks: [(t: Double, off: Double)])? {
        guard raw.count > 10, courses.count >= 15 else { return nil }
        func value(at t: Double) -> Double? {
            var lo = 0, hi = raw.count - 1
            if t < raw[lo].t - 0.5 || t > raw[hi].t + 0.5 { return nil }
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if raw[mid].t <= t { lo = mid } else { hi = mid }
            }
            let near = abs(raw[lo].t - t) <= abs(raw[hi].t - t) ? raw[lo] : raw[hi]
            return abs(near.t - t) <= 0.6 ? near.deg : nil
        }
        var pairs: [(t: Double, h: Double, c: Double)] = []
        for c in courses { if let h = value(at: c.t) { pairs.append((c.t, h, c.deg)) } }
        guard pairs.count >= 15 else { return nil }

        let normal = HeadingMath.circularMean(pairs.map { HeadingMath.diff($0.c, $0.h) })!
        let mirrored = HeadingMath.circularMean(pairs.map { HeadingMath.diff($0.c, -$0.h) })!
        let mirror = mirrored.r > normal.r + 0.1
        let global = mirror ? mirrored : normal

        var blocks: [(t: Double, off: Double)] = []
        if let first = pairs.first?.t, let last = pairs.last?.t {
            var b = first
            while b <= last {
                let inBlock = pairs.filter { $0.t >= b && $0.t < b + block }
                if inBlock.count >= 15,
                   let m = HeadingMath.circularMean(inBlock.map { HeadingMath.diff($0.c, mirror ? -$0.h : $0.h) }), m.r >= 0.6 {
                    blocks.append((b + block / 2, m.mean))
                }
                b += block
            }
        }
        return (mirror, global.mean, global.r, blocks)
    }

    static func offset(at t: Double, blocks: [(t: Double, off: Double)], global: Double) -> Double {
        guard let first = blocks.first, let last = blocks.last else { return global }
        if t <= first.t { return first.off }
        if t >= last.t { return last.off }
        for i in 1..<blocks.count where blocks[i].t >= t {
            let a = blocks[i - 1], b = blocks[i]
            let f = (t - a.t) / max(1, b.t - a.t)
            return HeadingMath.norm360(a.off + HeadingMath.diff(b.off, a.off) * f)
        }
        return global
    }

    /// Best heading through the session, `hz` points per second.
    func headingReport(hz: Double = 5) -> HeadingReport {
        var report = HeadingReport()
        let courses = walkingCourses()

        // phone
        let phoneRaw = phoneRawHeadings()
        var phone: [(t: Double, deg: Double)] = []
        if let fit = Session.fitOffsets(raw: phoneRaw, courses: courses), fit.fit >= 0.5 {
            report.phoneCalibrated = true
            report.phoneFit = fit.fit
            report.phoneOffset = fit.global
            phone = phoneRaw.map { p in
                let h = fit.mirror ? -p.deg : p.deg
                return (p.t, HeadingMath.norm360(h + Session.offset(at: p.t, blocks: fit.blocks, global: fit.global)))
            }
        } else if !phoneRaw.isEmpty {
            report.phoneFit = Session.fitOffsets(raw: phoneRaw, courses: courses)?.fit
        }

        // watch compass (true north when known)
        let watchRaw = headings.map { (t: $0.t, deg: ($0.tru ?? -1) >= 0 ? $0.tru! : $0.mag) }
        var watch: [(t: Double, deg: Double)] = []
        if let fit = Session.fitOffsets(raw: watchRaw, courses: courses, block: 900), fit.fit >= 0.3 {
            watch = watchRaw.map { p in
                (p.t, HeadingMath.norm360((fit.mirror ? -p.deg : p.deg) + Session.offset(at: p.t, blocks: fit.blocks, global: fit.global)))
            }
        } else {
            watch = watchRaw
        }

        // GPS course while moving
        let moving = (locations + phoneLocations).compactMap { l -> (t: Double, deg: Double)? in
            guard let c = l.crs, c >= 0, let v = l.spd, v >= 1.2, l.ha >= 0, l.ha <= 30 else { return nil }
            return (l.t, c)
        }.sorted { $0.t < $1.t }

        func nearest(_ series: [(t: Double, deg: Double)], _ t: Double, within: Double) -> Double? {
            guard !series.isEmpty else { return nil }
            var lo = 0, hi = series.count - 1
            if t <= series[0].t { return series[0].t - t <= within ? series[0].deg : nil }
            if t >= series[hi].t { return t - series[hi].t <= within ? series[hi].deg : nil }
            while hi - lo > 1 {
                let mid = (lo + hi) / 2
                if series[mid].t <= t { lo = mid } else { hi = mid }
            }
            let a = series[lo], b = series[hi]
            let best = (t - a.t) <= (b.t - t) ? a : b
            return abs(best.t - t) <= within ? best.deg : nil
        }

        guard endTime > startTime, !(phone.isEmpty && watch.isEmpty && moving.isEmpty) else { return report }
        var counts: [String: Double] = [:]
        var t = startTime
        let step = 1 / max(0.2, hz)
        report.points.reserveCapacity(Int((endTime - startTime) * hz) + 1)
        while t <= endTime {
            if report.phoneCalibrated, let d = nearest(phone, t, within: 0.6) {
                report.points.append(HeadingPoint(t: t, deg: d, source: "phone"))
                counts["phone", default: 0] += 1
            } else if let d = nearest(moving, t, within: 2) {
                report.points.append(HeadingPoint(t: t, deg: d, source: "gps"))
                counts["gps", default: 0] += 1
            } else if let d = nearest(watch, t, within: 2) {
                report.points.append(HeadingPoint(t: t, deg: d, source: "watch"))
                counts["watch", default: 0] += 1
            }
            t += step
        }
        let total = max(1, counts.values.reduce(0, +))
        report.shares = counts.mapValues { $0 / total }
        return report
    }
}
