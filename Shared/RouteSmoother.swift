import Foundation

/// Smooths a GPS track with a constant-velocity Kalman filter plus a backward
/// (Rauch–Tung–Striebel) pass. Each fix is weighted by its own accuracy, so a
/// 3 m fix pulls hard and a 25 m fix barely moves the line. Timestamps are kept,
/// so heart rate and markers still line up with the video.
public enum RouteSmoother {

    /// - Parameters:
    ///   - accel: how quickly speed can change, m/s². Walking/running with gear ≈ 1.5–2.5.
    ///   - outlierSigma: fixes further than this many standard deviations from the
    ///     prediction are dropped.
    public static func smooth(_ input: [LocSample], accel: Double = 2.0, outlierSigma: Double = 4.0) -> [LocSample] {
        let pts = input.filter { $0.ha > 0 }
        guard pts.count >= 3 else { return pts }

        // local flat projection around the first point (metres)
        let lat0 = pts[0].lat * .pi / 180
        let mPerDegLat = Geo.earthRadius * .pi / 180
        let mPerDegLon = mPerDegLat * cos(lat0)
        func toXY(_ p: LocSample) -> (Double, Double) {
            ((p.lon - pts[0].lon) * mPerDegLon, (p.lat - pts[0].lat) * mPerDegLat)
        }

        struct State { var x: Double; var v: Double; var p00: Double; var p01: Double; var p11: Double }

        let q = accel * accel
        var kept: [LocSample] = []
        var fx: [State] = [], fy: [State] = []       // filtered
        var px: [State] = [], py: [State] = []       // predicted (for RTS)
        var dts: [Double] = []

        for p in pts {
            let (mx, my) = toXY(p)
            let r = max(1.0, p.ha * p.ha)
            guard let lastX = fx.last, let lastY = fy.last, let lastT = kept.last?.t else {
                let s0x = State(x: mx, v: 0, p00: r, p01: 0, p11: 25)
                let s0y = State(x: my, v: 0, p00: r, p01: 0, p11: 25)
                kept.append(p); fx.append(s0x); fy.append(s0y); px.append(s0x); py.append(s0y); dts.append(0)
                continue
            }
            let dt = p.t - lastT
            if dt <= 0 { continue }

            func predict(_ s: State) -> State {
                let dt2 = dt * dt, dt3 = dt2 * dt, dt4 = dt3 * dt
                return State(x: s.x + s.v * dt,
                             v: s.v,
                             p00: s.p00 + 2 * dt * s.p01 + dt2 * s.p11 + q * dt4 / 4,
                             p01: s.p01 + dt * s.p11 + q * dt3 / 2,
                             p11: s.p11 + q * dt2)
            }
            let prX = predict(lastX), prY = predict(lastY)

            // outlier gate on 2D innovation (skip the gate after long gaps)
            let ix = mx - prX.x, iy = my - prY.x
            let sx = prX.p00 + r, sy = prY.p00 + r
            let d2 = ix * ix / sx + iy * iy / sy
            if dt < 20 && d2 > outlierSigma * outlierSigma * 2 { continue }

            func update(_ s: State, _ m: Double) -> State {
                let sInv = 1 / (s.p00 + r)
                let k0 = s.p00 * sInv, k1 = s.p01 * sInv
                let inn = m - s.x
                return State(x: s.x + k0 * inn,
                             v: s.v + k1 * inn,
                             p00: (1 - k0) * s.p00,
                             p01: (1 - k0) * s.p01,
                             p11: s.p11 - k1 * s.p01)
            }
            kept.append(p)
            px.append(prX); py.append(prY)
            fx.append(update(prX, mx)); fy.append(update(prY, my))
            dts.append(dt)
        }

        // RTS backward pass
        func rts(_ f: [State], _ pr: [State]) -> [Double] {
            var xs = f.map(\.x)
            var vs = f.map(\.v)
            guard f.count > 1 else { return xs }
            for i in stride(from: f.count - 2, through: 0, by: -1) {
                let dt = dts[i + 1]
                let fi = f[i], pn = pr[i + 1]
                // C = P_f * F^T * P_pred^-1   (2x2)
                let a00 = fi.p00 + fi.p01 * dt, a01 = fi.p01
                let a10 = fi.p01 + fi.p11 * dt, a11 = fi.p11
                let det = pn.p00 * pn.p11 - pn.p01 * pn.p01
                guard abs(det) > 1e-9 else { continue }
                let i00 = pn.p11 / det, i01 = -pn.p01 / det, i11 = pn.p00 / det
                let c00 = a00 * i00 + a01 * i01, c01 = a00 * i01 + a01 * i11
                let c10 = a10 * i00 + a11 * i01, c11 = a10 * i01 + a11 * i11
                let dx = xs[i + 1] - pn.x, dv = vs[i + 1] - pn.v
                xs[i] = fi.x + c00 * dx + c01 * dv
                vs[i] = fi.v + c10 * dx + c11 * dv
            }
            return xs
        }
        let sx = rts(fx, px), sy = rts(fy, py)

        var out = kept
        for i in out.indices {
            out[i].lon = pts[0].lon + sx[i] / mPerDegLon
            out[i].lat = pts[0].lat + sy[i] / mPerDegLat
        }
        return out
    }

    /// More points per second between real fixes, for smooth movement on video.
    /// Follows a curve (cubic Hermite) that matches each fix's position and the
    /// direction of travel around it, on a fixed time grid (e.g. every 0.1 s).
    /// Gaps longer than `maxGap` seconds are left empty, not invented.
    /// Points made this way have `ha` = the larger accuracy of the two fixes
    /// around them; speed and course come from the curve.
    public static func densify(_ track: [LocSample], hz: Double, maxGap: Double = 5) -> [LocSample] {
        guard hz > 0, track.count >= 2 else { return track }
        let lat0 = track[0].lat * .pi / 180
        let mLat = Geo.earthRadius * .pi / 180
        let mLon = mLat * cos(lat0)
        let xs = track.map { ($0.lon - track[0].lon) * mLon }
        let ys = track.map { ($0.lat - track[0].lat) * mLat }
        let ts = track.map(\.t)
        let n = track.count

        // tangent (m/s) at each fix, ignoring neighbours across a gap
        func tangent(_ i: Int) -> (Double, Double) {
            let prevOK = i > 0 && ts[i] - ts[i - 1] <= maxGap && ts[i] > ts[i - 1]
            let nextOK = i < n - 1 && ts[i + 1] - ts[i] <= maxGap && ts[i + 1] > ts[i]
            let a = prevOK ? i - 1 : i, b = nextOK ? i + 1 : i
            let dt = ts[b] - ts[a]
            guard dt > 0 else { return (0, 0) }
            return ((xs[b] - xs[a]) / dt, (ys[b] - ys[a]) / dt)
        }
        let tangents = (0..<n).map(tangent)

        let step = 1 / hz
        var out: [LocSample] = []
        out.reserveCapacity(Int((ts[n - 1] - ts[0]) * hz) + 2)
        for i in 0..<(n - 1) {
            let t0 = ts[i], t1 = ts[i + 1], dt = t1 - t0
            guard dt > 0 else { continue }
            var t = (t0 / step).rounded(.up) * step
            if dt > maxGap {
                // a gap: keep only the fix itself (on the grid if it is on it)
                if abs(t - t0) < 1e-6 || t0 == ts[0] { out.append(track[i]) }
                continue
            }
            let (mx0, my0) = tangents[i], (mx1, my1) = tangents[i + 1]
            while t < t1 - 1e-9 {
                let u = (t - t0) / dt, u2 = u * u, u3 = u2 * u
                let h00 = 2 * u3 - 3 * u2 + 1, h10 = u3 - 2 * u2 + u
                let h01 = -2 * u3 + 3 * u2, h11 = u3 - u2
                let x = h00 * xs[i] + h10 * dt * mx0 + h01 * xs[i + 1] + h11 * dt * mx1
                let y = h00 * ys[i] + h10 * dt * my0 + h01 * ys[i + 1] + h11 * dt * my1
                // derivative for speed and course
                let d00 = 6 * u2 - 6 * u, d10 = 3 * u2 - 4 * u + 1
                let d01 = -6 * u2 + 6 * u, d11 = 3 * u2 - 2 * u
                let vx = (d00 * xs[i] + d01 * xs[i + 1]) / dt + d10 * mx0 + d11 * mx1
                let vy = (d00 * ys[i] + d01 * ys[i + 1]) / dt + d10 * my0 + d11 * my1
                let speed = (vx * vx + vy * vy).squareRoot()
                var p = track[i]
                p.t = t
                p.lon = track[0].lon + x / mLon
                p.lat = track[0].lat + y / mLat
                if let a0 = track[i].alt, let a1 = track[i + 1].alt { p.alt = a0 + (a1 - a0) * u }
                p.ha = max(track[i].ha, track[i + 1].ha)
                p.spd = speed
                p.crs = speed > 0.3 ? HeadingMath.norm360(atan2(vx, vy) * 180 / .pi) : -1
                p.sa = nil
                p.ca = nil
                out.append(p)
                t += step
            }
        }
        // last fix
        if let last = track.last, abs((last.t / step).rounded() * step - last.t) < 1e-6 { out.append(last) }
        return out
    }
}
