import SwiftUI
import MapKit
import UIKit

/// (1.33.0) One picture of a game to share – Instagram, WhatsApp, the team chat: the route on the satellite map in
/// heart-rate colours, the numbers that matter and the heart-rate line. 1080 × 1350 (Instagram's portrait size).
enum GameCardMaker {
    static let size = CGSize(width: 1080, height: 1350)
    static let mapHeight: CGFloat = 640

    struct Failed: LocalizedError { var errorDescription: String? { String(localized: "The picture could not be made.") } }

    @MainActor
    static func make(session s: Session, summary sum: SessionSummary, track: [LocSample], name: String) async throws -> URL {
        var map: UIImage?
        if track.count >= 2 {
            map = try? await mapImage(session: s, track: track, size: CGSize(width: size.width, height: mapHeight))
        }
        let card = GameCardView(summary: sum, name: name, place: s.event?.place ?? sum.place, map: map, hr: hrLine(s),
                                rounds: roundSpans(s), marks: s.markers.filter { $0.type == "kill" || $0.type == "hit" }.map { ($0.t, $0.type) })
            .frame(width: size.width, height: size.height)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: card)
        renderer.scale = 1
        guard let data = renderer.uiImage?.jpegData(compressionQuality: 0.9) else { throw Failed() }
        var named = s
        named.header.name = name
        let url = SessionStore.exportsDir.appendingPathComponent("\(Exporter.baseName(named))_card.jpg")
        try data.write(to: url, options: .atomic)
        return url
    }

    /// Rounds as (start, end, number), for the shading on the heart-rate chart.
    static func roundSpans(_ s: Session) -> [(start: Double, end: Double, n: Int)] {
        var out: [(Double, Double, Int)] = []
        var open: (Double, Int)?
        for r in s.rounds.sorted(by: { $0.t < $1.t }) {
            if r.state == "start" { open = (r.t, r.n) }
            else if r.state == "end", let o = open { out.append((o.0, r.t, o.1)); open = nil }
        }
        if let o = open { out.append((o.0, s.endTime, o.1)) }
        return out
    }

    /// Heart rate for the line, about 240 points over the game.
    static func hrLine(_ s: Session) -> [(t: Double, bpm: Double, zone: Int)] {
        let hr = s.heartRate
        guard hr.count > 1 else { return [] }
        let step = max(1, hr.count / 240)
        return stride(from: 0, to: hr.count, by: step).map {
            (hr[$0].t, hr[$0].bpm, HRZones.zone(bpm: hr[$0].bpm, maxHR: s.maxHR))
        }
    }

    /// The satellite map around the route, with the route drawn on it in heart-rate zone colours.
    static func mapImage(session s: Session, track: [LocSample], size: CGSize) async throws -> UIImage {
        // the route's box on the flat map, with room around it…
        let mps = track.map { MKMapPoint(CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon)) }
        guard let x0 = mps.map(\.x).min(), let x1 = mps.map(\.x).max(),
              let y0 = mps.map(\.y).min(), let y1 = mps.map(\.y).max() else { throw Failed() }
        let minSide = MKMapPointsPerMeterAtLatitude(track[0].lat) * 150          // at least ~150 m across
        var w = max(x1 - x0, minSide) * 1.3, h = max(y1 - y0, minSide) * 1.3
        // …shaped like the part of the picture that is not under the name (the bottom 230 px fade into the text)
        let reserve: CGFloat = 250
        let visibleAspect = Double(size.width / (size.height - reserve))
        if w / h > visibleAspect { h = w / visibleAspect } else { w = h * visibleAspect }
        let cx = (x0 + x1) / 2, cy = (y0 + y1) / 2
        let fullH = h * Double(size.height / (size.height - reserve))
        let options = MKMapSnapshotter.Options()
        options.mapRect = MKMapRect(x: cx - w / 2, y: cy - h / 2, width: w, height: fullH)
        options.size = size
        options.scale = 1
        options.preferredConfiguration = MKImageryMapConfiguration(elevationStyle: .flat)
        let snap = try await MKMapSnapshotter(options: options).start()

        let step = max(1, track.count / 2500)
        let pts = stride(from: 0, to: track.count, by: step).map { track[$0] }
        return UIGraphicsImageRenderer(size: size, format: { let f = UIGraphicsImageRendererFormat(); f.scale = 1; return f }()).image { ctx in
            snap.image.draw(at: .zero)
            let g = ctx.cgContext
            g.setLineCap(.round)
            g.setLineJoin(.round)
            // a dark edge under the whole line, so it shows on any ground
            g.setStrokeColor(UIColor.black.withAlphaComponent(0.75).cgColor)
            g.setLineWidth(13)
            g.beginPath()
            var lastT: Double?
            for p in pts {
                let xy = snap.point(for: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))
                if let lt = lastT, p.t - lt <= 60 { g.addLine(to: xy) } else { g.move(to: xy) }
                lastT = p.t
            }
            g.strokePath()
            // the line in heart-rate zone colours
            g.setLineWidth(7)
            for i in 1..<pts.count {
                let a = pts[i - 1], b = pts[i]
                guard b.t - a.t <= 60 else { continue }
                let z = s.heartRate(at: b.t).map { HRZones.zone(bpm: $0, maxHR: s.maxHR) } ?? 0
                g.setStrokeColor(UIColor(GameCardView.zoneColor(z)).cgColor)
                g.move(to: snap.point(for: CLLocationCoordinate2D(latitude: a.lat, longitude: a.lon)))
                g.addLine(to: snap.point(for: CLLocationCoordinate2D(latitude: b.lat, longitude: b.lon)))
                g.strokePath()
            }
            // kills and hits where they happened
            for m in s.markers where m.type == "kill" || m.type == "hit" {
                guard let near = pts.min(by: { abs($0.t - m.t) < abs($1.t - m.t) }), abs(near.t - m.t) < 30 else { continue }
                let xy = snap.point(for: CLLocationCoordinate2D(latitude: near.lat, longitude: near.lon))
                let r: CGFloat = 11
                let dot = CGRect(x: xy.x - r, y: xy.y - r, width: r * 2, height: r * 2)
                g.setFillColor((m.type == "kill" ? UIColor.orange : UIColor.red).cgColor)
                g.fillEllipse(in: dot)
                g.setStrokeColor(UIColor.white.cgColor)
                g.setLineWidth(3)
                g.strokeEllipse(in: dot)
            }
            // start and finish
            for (p, color) in [(pts.first!, UIColor.systemGreen), (pts.last!, UIColor.white)] {
                let xy = snap.point(for: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon))
                let dot = CGRect(x: xy.x - 13, y: xy.y - 13, width: 26, height: 26)
                g.setFillColor(color.cgColor)
                g.fillEllipse(in: dot)
                g.setStrokeColor(UIColor.black.cgColor)
                g.setLineWidth(4)
                g.strokeEllipse(in: dot)
            }
        }
    }
}

struct GameCardView: View {
    let summary: SessionSummary
    let name: String
    let place: String?
    let map: UIImage?
    let hr: [(t: Double, bpm: Double, zone: Int)]
    var rounds: [(start: Double, end: Double, n: Int)] = []
    var marks: [(t: Double, type: String)] = []

    static func zoneColor(_ z: Int) -> Color {
        switch z {
        case 1: return Color(red: 0.35, green: 0.62, blue: 1.0)
        case 2: return Color(red: 0.25, green: 0.85, blue: 0.45)
        case 3: return Color(red: 1.0, green: 0.84, blue: 0.2)
        case 4: return Color(red: 1.0, green: 0.55, blue: 0.15)
        case 5: return Color(red: 1.0, green: 0.25, blue: 0.3)
        default: return Color(white: 0.75)
        }
    }

    private let pad: CGFloat = 56
    private var kind: ActivityKind { ActivityKind(rawValue: summary.activity) ?? .airsoft }
    private var accent: Color {
        switch summary.team {
        case "red": return Color(red: 1.0, green: 0.3, blue: 0.3)
        case "blue": return Color(red: 0.3, green: 0.55, blue: 1.0)
        default: return Color(red: 1.0, green: 0.8, blue: 0.2)
        }
    }

    // MARK: numbers

    private struct Hero { let icon: String; let value: String; let label: String; let color: Color }

    /// The three big ones.
    private var heroes: [Hero] {
        let m = summary.markers
        if kind.isAirsoft {
            return [Hero(icon: "scope", value: "\(m["kill"] ?? 0)", label: "kills", color: .orange),
                    Hero(icon: "cross.case.fill", value: "\(m["hit"] ?? 0)", label: "hits", color: Color(red: 1, green: 0.3, blue: 0.3)),
                    Hero(icon: "burst.fill", value: "\(summary.wristShots)", label: "shots", color: .yellow)]
        }
        if kind == .fishing {
            return [Hero(icon: "fish.fill", value: "\(m["fish"] ?? 0)", label: "fish", color: .green),
                    Hero(icon: "water.waves", value: "\(m["bite"] ?? 0)", label: "bites", color: .cyan),
                    Hero(icon: "flame.fill", value: summary.kcal.map { "\(Int($0))" } ?? "–", label: "kcal", color: .orange)]
        }
        return [Hero(icon: "point.topleft.down.to.point.bottomright.curvepath", value: Fmt.km(summary.distanceGPS), label: "distance", color: .cyan),
                Hero(icon: "flame.fill", value: summary.kcal.map { "\(Int($0))" } ?? "–", label: "kcal", color: .orange),
                Hero(icon: "figure.run", value: "\(summary.sprints)", label: "sprints", color: .green)]
    }

    /// The smaller row under them.
    private var facts: [(icon: String, value: String, label: String)] {
        var f: [(String, String, String)] = [("clock.fill", Fmt.duration(summary.duration), "time")]
        if kind.isAirsoft || kind == .fishing { f.append(("point.topleft.down.to.point.bottomright.curvepath", Fmt.km(summary.distanceGPS), "distance")) }
        f.append(("heart.fill", Fmt.bpm(summary.hrAvg), "avg bpm"))
        f.append(("bolt.heart.fill", Fmt.bpm(summary.hrMax), "max bpm"))
        return f
    }

    // MARK: layout

    var body: some View {
        ZStack(alignment: .top) {
            Color(red: 0.035, green: 0.04, blue: 0.05)
            RadialGradient(colors: [accent.opacity(0.22), .clear], center: .bottomTrailing, startRadius: 0, endRadius: 900)
            VStack(spacing: 0) {
                mapArea
                VStack(alignment: .leading, spacing: 0) {
                    title
                    heroRow.padding(.top, 30)
                    factRow.padding(.top, 26)
                    if hr.count > 1 {
                        chart.frame(height: 200).padding(.top, 26)
                        zoneBar.padding(.top, 22)
                    }
                    Spacer(minLength: 24)
                    footer
                }
                .padding(.horizontal, pad)
                .padding(.top, map == nil ? 40 : -128)
                .padding(.bottom, 40)
            }
        }
        .foregroundStyle(.white)
    }

    @ViewBuilder private var mapArea: some View {
        if let map {
            Image(uiImage: map)
                .resizable()
                .frame(width: GameCardMaker.size.width, height: GameCardMaker.mapHeight)
                .overlay {
                    LinearGradient(stops: [.init(color: .black.opacity(0.45), location: 0), .init(color: .clear, location: 0.18),
                                           .init(color: .clear, location: 0.55), .init(color: Color(red: 0.035, green: 0.04, blue: 0.05), location: 1)],
                                   startPoint: .top, endPoint: .bottom)
                }
                .overlay(alignment: .top) { topBar.padding(.horizontal, 40).padding(.top, 36) }
        } else {
            topBar.padding(.horizontal, 40).padding(.top, 36).padding(.bottom, 60)
        }
    }

    private var topBar: some View {
        HStack(spacing: 14) {
            HStack(spacing: 12) {
                Image(systemName: kind.symbol).font(.system(size: 26, weight: .bold)).foregroundStyle(.black)
                    .frame(width: 52, height: 52).background(Circle().fill(accent))
                Text(LocalizedStringKey(kind.isAirsoft ? "AIRSOFT" : kind == .fishing ? "FISHING" : "WALK"))
                    .font(.system(size: 26, weight: .heavy, design: .rounded)).tracking(3)
                    .padding(.trailing, 10)
            }
            .padding(6)
            .background(Capsule().fill(.black.opacity(0.6)))
            Spacer()
            if summary.rounds > 0 {
                Text("\(summary.rounds) rounds").font(.system(size: 26, weight: .bold, design: .rounded))
                    .padding(.horizontal, 22).padding(.vertical, 14)
                    .background(Capsule().fill(.black.opacity(0.6)))
            }
        }
    }

    private var title: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(name).font(.system(size: 64, weight: .black, design: .rounded)).lineLimit(2).minimumScaleFactor(0.55)
                .shadow(color: .black.opacity(0.6), radius: 10)
            HStack(spacing: 10) {
                Image(systemName: "calendar").foregroundStyle(accent)
                Text(subtitle).lineLimit(1)
            }
            .font(.system(size: 28, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.75))
        }
    }

    private var subtitle: String {
        let d = Date(timeIntervalSince1970: summary.start).formatted(date: .long, time: .shortened)
        if let place, !place.isEmpty, !name.localizedCaseInsensitiveContains(place) { return "\(d) · \(place)" }
        return d
    }

    private var heroRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(heroes.enumerated()), id: \.offset) { i, h in
                if i > 0 { Rectangle().fill(.white.opacity(0.12)).frame(width: 2, height: 130) }
                VStack(spacing: 4) {
                    HStack(spacing: 10) {
                        Image(systemName: h.icon).font(.system(size: 30, weight: .bold)).foregroundStyle(h.color)
                        Text(LocalizedStringKey(h.label)).font(.system(size: 26, weight: .bold, design: .rounded))
                            .textCase(.uppercase).tracking(2).foregroundStyle(.white.opacity(0.7))
                    }
                    Text(h.value).font(.system(size: 104, weight: .black, design: .rounded)).monospacedDigit()
                        .lineLimit(1).minimumScaleFactor(0.4)
                        .foregroundStyle(LinearGradient(colors: [.white, h.color.opacity(0.85)], startPoint: .top, endPoint: .bottom))
                }
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.vertical, 22)
        .background(RoundedRectangle(cornerRadius: 32, style: .continuous).fill(.white.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 32, style: .continuous).stroke(.white.opacity(0.1), lineWidth: 2))
    }

    private var factRow: some View {
        HStack(spacing: 0) {
            ForEach(Array(facts.enumerated()), id: \.offset) { _, f in
                VStack(spacing: 4) {
                    HStack(spacing: 8) {
                        Image(systemName: f.icon).font(.system(size: 22, weight: .bold)).foregroundStyle(accent)
                        Text(f.value).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Text(LocalizedStringKey(f.label)).font(.system(size: 22, weight: .medium)).foregroundStyle(.white.opacity(0.55))
                }
                .frame(maxWidth: .infinity)
            }
        }
    }

    /// Heart rate over the game: zone-coloured line over a soft fill, rounds shaded, kills and hits marked.
    private var chart: some View {
        Canvas { ctx, size in
            guard let t0 = hr.first?.t, let t1 = hr.last?.t, t1 > t0 else { return }
            let labelW: CGFloat = 70
            let top: CGFloat = 34                       // room for the round labels
            let w = size.width - labelW, h = size.height - 30
            let bpms = hr.map(\.bpm)
            let lo = max(40, (bpms.min() ?? 60) - 8), hi = (bpms.max() ?? 180) + 6
            func x(_ t: Double) -> CGFloat { labelW + CGFloat((t - t0) / (t1 - t0)) * w }
            func y(_ b: Double) -> CGFloat { h - CGFloat((b - lo) / max(1, hi - lo)) * (h - top) }

            // rounds
            for r in rounds {
                let a = x(max(t0, r.start)), b = x(min(t1, r.end))
                guard b > a else { continue }
                ctx.fill(Path(roundedRect: CGRect(x: a, y: 0, width: b - a, height: h), cornerRadius: 10),
                         with: .color(.white.opacity(0.06)))
                ctx.draw(Text("ROUND \(r.n)").font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundColor(.white.opacity(0.5)),
                         at: CGPoint(x: a + 14, y: 17), anchor: .leading)
            }
            // grid + labels
            for b in [lo + (hi - lo) * 0.15, hi - (hi - lo) * 0.12] {
                var g = Path(); g.move(to: CGPoint(x: labelW, y: y(b))); g.addLine(to: CGPoint(x: size.width, y: y(b)))
                ctx.stroke(g, with: .color(.white.opacity(0.12)), style: StrokeStyle(lineWidth: 1.5, dash: [6, 8]))
                ctx.draw(Text("\(Int(b.rounded()))").font(.system(size: 20, weight: .semibold, design: .rounded)).foregroundColor(.white.opacity(0.5)),
                         at: CGPoint(x: labelW - 12, y: y(b)), anchor: .trailing)
            }
            // fill
            var area = Path()
            area.move(to: CGPoint(x: x(t0), y: h))
            for p in hr { area.addLine(to: CGPoint(x: x(p.t), y: y(p.bpm))) }
            area.addLine(to: CGPoint(x: x(t1), y: h))
            area.closeSubpath()
            ctx.fill(area, with: .linearGradient(Gradient(colors: [Color.red.opacity(0.35), Color.orange.opacity(0.12), .clear]),
                                                 startPoint: CGPoint(x: 0, y: 0), endPoint: CGPoint(x: 0, y: h)))
            // line
            for i in 1..<hr.count {
                var seg = Path()
                seg.move(to: CGPoint(x: x(hr[i - 1].t), y: y(hr[i - 1].bpm)))
                seg.addLine(to: CGPoint(x: x(hr[i].t), y: y(hr[i].bpm)))
                ctx.stroke(seg, with: .color(Self.zoneColor(hr[i].zone)), style: StrokeStyle(lineWidth: 5, lineCap: .round))
            }
            // kills and hits, on the line
            for m in marks where m.t >= t0 && m.t <= t1 {
                let near = hr.min(by: { abs($0.t - m.t) < abs($1.t - m.t) })?.bpm ?? lo
                let pt = CGPoint(x: x(m.t), y: y(near))
                let c: Color = m.type == "kill" ? .orange : Color(red: 1, green: 0.3, blue: 0.3)
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 11, y: pt.y - 11, width: 22, height: 22)), with: .color(.black))
                ctx.fill(Path(ellipseIn: CGRect(x: pt.x - 8, y: pt.y - 8, width: 16, height: 16)), with: .color(c))
            }
            // time axis
            let mins = (t1 - t0) / 60
            let step: Double = mins > 150 ? 60 : mins > 60 ? 30 : mins > 25 ? 15 : 5
            var m = step
            while m < mins - step * 0.4 {
                ctx.draw(Text("\(Int(m)) min").font(.system(size: 19, weight: .medium)).foregroundColor(.white.opacity(0.4)),
                         at: CGPoint(x: x(t0 + m * 60), y: h + 18))
                m += step
            }
        }
    }

    /// Share of the game in each heart-rate zone.
    @ViewBuilder private var zoneBar: some View {
        let z = Array(summary.zoneSeconds.dropFirst().prefix(5))
        let total = z.reduce(0, +)
        if total > 0 {
            VStack(alignment: .leading, spacing: 10) {
                GeometryReader { g in
                    HStack(spacing: 4) {
                        ForEach(0..<z.count, id: \.self) { i in
                            if z[i] > 0 {
                                RoundedRectangle(cornerRadius: 6).fill(Self.zoneColor(i + 1))
                                    .frame(width: max(6, (g.size.width - 16) * z[i] / total))
                            }
                        }
                    }
                }
                .frame(height: 20)
                let shown = (0..<z.count).filter { z[$0] / total >= 0.005 }
                HStack(spacing: 0) {
                    ForEach(shown, id: \.self) { i in
                        HStack(spacing: 6) {
                            Circle().fill(Self.zoneColor(i + 1)).frame(width: 14, height: 14)
                            Text("Z\(i + 1) \(Int((z[i] / total * 100).rounded())) %")
                                .font(.system(size: 21, weight: .semibold, design: .rounded)).monospacedDigit()
                                .foregroundStyle(.white.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity, alignment: i == shown.first ? .leading : i == shown.last ? .trailing : .center)
                    }
                }
            }
        }
    }

    private var footer: some View {
        HStack(spacing: 12) {
            Image(systemName: "scope").font(.system(size: 28, weight: .bold)).foregroundStyle(accent)
            Text("AVM Tracker").font(.system(size: 30, weight: .heavy, design: .rounded))
            Spacer()
            Text("Airsoft Video Machine").font(.system(size: 22, weight: .semibold, design: .rounded))
                .tracking(1).foregroundStyle(.white.opacity(0.45))
        }
    }
}
