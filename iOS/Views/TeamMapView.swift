import SwiftUI
import MapKit
import CoreLocation

/// (1.34.0) Team map on the iPhone: you, your teammates and the team's calls on a satellite map.
/// Tap the map to mark a spot – Enemy, Contact, Go here, Regroup, Need help – and your
/// teammates' watches buzz and show it.
/// Everyone with the same team code is shown, each in the colour of the side they chose.
struct TeamMapView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var team = TeamShare.shared
    @State private var position: MapCameraPosition = .userLocation(followsHeading: false, fallback: .automatic)
    @State private var spot: CLLocationCoordinate2D?
    @State private var seen: Set<String> = []
    @State private var banner: TeamShare.Ping?
    @State private var showInfo = false
    /// (1.34.3) when the map was last moved away from me (by hand, or to a teammate or a call);
    /// after `backToMe` seconds it follows me again
    @State private var lookedAway: Date?
    private static let backToMe: TimeInterval = 20
    /// (1.35.7) the height I chose with + / − or by pinching: the map follows me at it.
    /// nil = Apple's own following (the location arrow), at Apple's own zoom
    @State private var followHeight: Double?
    @State private var followedAt: CLLocationCoordinate2D?
    /// the camera right now and when fingers last moved it – kept outside the view's state so
    /// a moving map does not redraw the page on every frame
    @State private var cam = CameraBox()
    private static let heights: ClosedRange<Double> = 80...3_000_000

    var body: some View {
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 5)) { ctx in
                MapReader { proxy in
                    Map(position: $position) {
                        // a dashed line from me to the spot being marked
                        if let s = spot, let me = team.myLocation {
                            MapPolyline(coordinates: [me, s])
                                .stroke(.white, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 6]))
                        }
                        UserAnnotation()
                        ForEach(team.mates) { m in
                            Annotation("", coordinate: CLLocationCoordinate2D(latitude: m.lat, longitude: m.lon), anchor: .center) {
                                MateMarker(name: m.name, color: Self.color(m.side), heading: m.heading,
                                           age: ctx.date.timeIntervalSince(m.at))
                            }
                        }
                        ForEach(calls(ctx.date)) { p in
                            if let k = PingKind(rawValue: p.kind) {
                                Annotation("", coordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), anchor: .bottom) {
                                    CallMarker(kind: k, who: p.id.hasPrefix("me@") ? String(localized: "You") : p.name,
                                               age: ctx.date.timeIntervalSince(p.at))
                                }
                            }
                        }
                        if let s = spot {
                            Annotation("", coordinate: s, anchor: .center) {
                                SpotMarker(distance: distance(to: s).map(Self.metres))
                            }
                        }
                    }
                    .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
                    .onMapCameraChange(frequency: .continuous) { ctx in
                        cam.camera = ctx.camera
                        if position.positionedByUser { cam.touched = Date() }
                    }
                    .onMapCameraChange(frequency: .onEnd) { ctx in
                        cam.camera = ctx.camera
                        // moved by hand: away from me (only zoomed in or out = still on me)
                        guard position.positionedByUser else { return }
                        // (1.35.7) a pinch chooses the zoom, like the buttons do
                        followHeight = min(max(ctx.camera.distance, Self.heights.lowerBound), Self.heights.upperBound)
                        let c = ctx.camera.centerCoordinate
                        if let me = team.myLocation, Self.gap(c, me) < max(60, ctx.camera.distance * 0.12) {
                            lookedAway = nil
                        } else {
                            lookedAway = Date()
                        }
                    }
                    .onChange(of: position.followsUserLocation) { _, on in
                        // the map's own location arrow: Apple's following, at Apple's zoom
                        if on { followHeight = nil; lookedAway = nil; followedAt = nil }
                    }
                    .onReceive(team.$myLocation) { me in follow(me) }
                    .mapControls {
                        MapUserLocationButton()
                        MapCompass()
                        MapScaleView()
                    }
                    .onTapGesture { point in
                        guard team.running, let c = proxy.convert(point, from: .local) else { return }
                        withAnimation(.snappy) { spot = c }
                        UISelectionFeedbackGenerator().selectionChanged()
                    }
                }
                .overlay(alignment: .top) { topBar(ctx.date) }
                .overlay(alignment: .trailing) { zoomButtons }
                .safeAreaInset(edge: .bottom) { panel(ctx.date) }
            }
            .navigationTitle("Team map")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showInfo = true } label: { Image(systemName: "info.circle") }
                        .accessibilityLabel("Who is on the map")
                }
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .alert("Who is on the map", isPresented: $showInfo) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Everyone using your team code, each in the colour of the side they chose. To see only your own side, use a code only your side knows. Calls go to everyone with the same code.")
            }
            .toolbarBackground(.visible, for: .navigationBar)
        }
        .tint(Tech.orange)
        .onAppear {
            seen = Set(team.pings.map(\.id))
            UIApplication.shared.isIdleTimerDisabled = true
        }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
        .task {
            // (1.34.3) back to following me 20 s after the map was moved away – not while marking a spot
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if let t = lookedAway, spot == nil, Date().timeIntervalSince(t) > Self.backToMe {
                    lookedAway = nil
                    if let h = followHeight, let me = team.myLocation {
                        // (1.35.7) back to me at the zoom I chose
                        followedAt = me
                        withAnimation(.easeInOut(duration: 0.8)) { position = camera(at: me, height: h) }
                    } else {
                        withAnimation(.easeInOut(duration: 0.8)) { position = .userLocation(followsHeading: false, fallback: .automatic) }
                    }
                }
            }
        }
        .onChange(of: team.pings.map(\.id)) { _, ids in
            // a teammate's new call: buzz and show it for a moment
            if let p = team.pings.first(where: { !seen.contains($0.id) }) {
                withAnimation(.spring) { banner = p }
                UINotificationFeedbackGenerator().notificationOccurred(p.kind == "help" ? .error : .warning)
            }
            seen.formUnion(ids)
        }
    }

    /// Teammates' calls and my own, newest first.
    private func calls(_ now: Date) -> [TeamShare.Ping] {
        team.sentPings.filter { now.timeIntervalSince($0.at) < TeamShare.pingFresh } + team.pings
    }

    // MARK: top: status, the team, the newest call

    @ViewBuilder private func topBar(_ now: Date) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 7) {
                Rectangle().fill(team.running ? Color.green : Tech.dim).frame(width: 7, height: 7)
                    .shadow(color: team.running ? .green : .clear, radius: 3)
                Text(team.running ? "\(String(localized: String.LocalizationValue(team.status))) · \(team.code)"
                                  : String(localized: "Team map starts when a game is recording"))
                    .lineLimit(1).minimumScaleFactor(0.7)
            }
            .font(.footnote.weight(.semibold))
            .foregroundStyle(.white)
            .padding(.leading, 13).padding(.trailing, 12).padding(.vertical, 8)
            .techChip(team.running ? .green : Tech.dim)
            .padding(.horizontal, 58)          // clear of the map's own buttons on the right

            if !team.mates.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(team.mates) { m in rosterChip(m, now: now) }
                    }
                    .padding(.horizontal)
                }
                .padding(.trailing, 52)        // clear of the map's own buttons on the right
            }

            if let p = banner, let k = PingKind(rawValue: p.kind) {
                callBanner(p, k)
            }
        }
        .padding(.top, 8)
    }

    /// One teammate: colour, name, how far and which way. Tap to find them on the map.
    private func rosterChip(_ m: TeamShare.Mate, now: Date) -> some View {
        let c = CLLocationCoordinate2D(latitude: m.lat, longitude: m.lon)
        let stale = now.timeIntervalSince(m.at) > 30
        return Button {
            withAnimation { position = .camera(MapCamera(centerCoordinate: c, distance: 500)) }
            lookedAway = Date()
        } label: {
            HStack(spacing: 5) {
                Text(String(m.name.prefix(1)).uppercased())
                    .font(Tech.mono(12, .heavy)).foregroundStyle(.black)
                    .frame(width: 20, height: 20)
                    .background(Self.color(m.side), in: ChamferShape(cut: 4))
                Text(m.name).font(.caption.weight(.bold)).foregroundStyle(.white).lineLimit(1)
                if let d = distance(to: c) {
                    if let b = bearing(to: c) {
                        Image(systemName: "location.north.fill").font(.system(size: 9, weight: .bold))
                            .rotationEffect(.degrees(b)).foregroundStyle(Tech.label)
                    }
                    Text(Self.metres(d)).font(Tech.mono(11.5, .semibold)).foregroundStyle(Tech.label)
                }
            }
            .padding(.leading, 8).padding(.trailing, 10).padding(.vertical, 5)
            .techChip(Self.color(m.side))
            .opacity(stale ? 0.55 : 1)
        }
        .buttonStyle(.plain)
    }

    private func callBanner(_ p: TeamShare.Ping, _ k: PingKind) -> some View {
        HStack(spacing: 12) {
            Image(systemName: k.symbol)
                .font(.title2.weight(.bold))
                .frame(width: 44, height: 44)
                .overlay { Rectangle().stroke(Color.black, lineWidth: 2) }
            VStack(alignment: .leading, spacing: 1) {
                Text(k.title).font(.system(size: 18, weight: .heavy)).textCase(.uppercase).tracking(0.5)
                Text(p.name + (distanceText(to: p).map { " · \($0)" } ?? "")).font(Tech.mono(13, .bold))
            }
            Spacer(minLength: 0)
            Image(systemName: "location.magnifyingglass").font(.title3.weight(.bold))
        }
        .foregroundStyle(.black)
        .padding(.horizontal, 12).padding(.vertical, 10)
        .background { TechHero(color: k.color, cut: 12) }
        .shadow(color: .black.opacity(0.5), radius: 8, y: 3)
        .padding(.horizontal, Tech.gutter)
        .onTapGesture {
            withAnimation {
                position = .camera(MapCamera(centerCoordinate: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon), distance: 600))
                banner = nil
                lookedAway = Date()
            }
        }
        .task(id: p.id) {
            try? await Task.sleep(nanoseconds: 6_000_000_000)
            if banner?.id == p.id { withAnimation { banner = nil } }
        }
        .transition(.move(edge: .top).combined(with: .opacity))
    }

    // MARK: bottom panel

    @ViewBuilder private func panel(_ now: Date) -> some View {
        VStack(spacing: 12) {
            if !team.running {
                Label {
                    Text(team.isOn ? "Start a game on the watch or with Game on iPhone. Your teammates appear here when they share too."
                                   : "Turn Team map on in Settings › Team map and use the same team code as your teammates.")
                } icon: { Image(systemName: "person.3.fill") }
                    .font(.footnote).foregroundStyle(Tech.label)
                    .frame(maxWidth: .infinity, alignment: .leading)      // the plate is as wide in every state
            } else if let s = spot {
                HStack(alignment: .firstTextBaseline) {
                    Text("Mark this spot").font(.system(size: 18, weight: .heavy)).textCase(.uppercase).tracking(0.5).foregroundStyle(.white)
                    if let d = distance(to: s) {
                        Text(Self.metres(d)).font(Tech.mono(15, .bold)).foregroundStyle(Tech.orange)
                    }
                    Spacer()
                    Button { withAnimation { spot = nil } } label: {
                        Image(systemName: "xmark").font(.subheadline.weight(.bold)).foregroundStyle(.white)
                            .frame(width: 32, height: 32).background(Color.white.opacity(0.14), in: ChamferShape(cut: 5))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Cancel")
                }
                HStack(spacing: 8) {
                    ForEach(PingKind.onMap) { k in
                        Button { send(k, at: s) } label: { CallTile(kind: k, big: true) }
                            .buttonStyle(PressStyle())
                    }
                }
            } else {
                HStack(spacing: 8) {
                    Image(systemName: "hand.tap.fill").foregroundStyle(Tech.orange)
                    Text("Tap the map to mark a spot – your team's watches buzz and show it.")
                        .font(.footnote.weight(.medium)).foregroundStyle(Tech.label)
                    Spacer(minLength: 0)
                }
                HStack(spacing: 8) {
                    ForEach(PingKind.atMe) { k in
                        Button { send(k, at: nil) } label: { CallTile(kind: k, big: false) }
                            .buttonStyle(PressStyle())
                    }
                }
                ForEach(team.sentPings.filter { now.timeIntervalSince($0.at) < TeamShare.pingFresh }) { mine in
                  if let k = PingKind(rawValue: mine.kind) {
                    HStack(spacing: 8) {
                        Image(systemName: k.symbol).font(.footnote.weight(.bold)).foregroundStyle(.black)
                            .frame(width: 26, height: 26).background(k.color, in: ChamferShape(cut: 5))
                        (Text("You sent: ") + Text(k.title) + Text(" · \(Self.ago(now.timeIntervalSince(mine.at)))"))
                            .font(.footnote.weight(.semibold)).foregroundStyle(.white)
                        Spacer()
                        Button("Remove", role: .destructive) { team.clearPing(mine.id) }.font(.footnote.weight(.semibold))
                    }
                  }
                }
            }
        }
        .padding(.leading, 17).padding(.trailing, 14).padding(.vertical, 14)
        .background {
            TechPlate(accent: Tech.orange, cut: 14)
                .overlay { ChamferShape(cut: 14).stroke(Color.white.opacity(0.14), lineWidth: 1) }
        }
        .shadow(color: .black.opacity(0.5), radius: 14, y: 4)
        .padding(.horizontal, Tech.gutter)
        .padding(.bottom, 4)
    }

    // MARK: zoom (1.35.7)

    private var zoomButtons: some View {
        VStack(spacing: 8) {
            zoomButton("plus", "Zoom in") { zoom(0.5) }
            zoomButton("minus", "Zoom out") { zoom(2) }
        }
        .padding(.trailing, 8)
    }

    private func zoomButton(_ symbol: String, _ label: LocalizedStringKey, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 19, weight: .heavy)).foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .background(Color.black.opacity(0.74), in: ChamferShape(cut: 8))
                .overlay { ChamferShape(cut: 8).stroke(Tech.orange.opacity(0.85), lineWidth: 1.5) }
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityLabel(label)
    }

    private func camera(at c: CLLocationCoordinate2D, height: Double) -> MapCameraPosition {
        .camera(MapCamera(centerCoordinate: c, distance: height,
                          heading: cam.camera?.heading ?? 0, pitch: cam.camera?.pitch ?? 0))
    }

    /// Closer (0.5) or further (2). On me while the map follows me, else around what I am looking at.
    private func zoom(_ factor: Double) {
        // presses in a row count from the height just asked for, not from a half-finished animation
        let from = (Date().timeIntervalSince(cam.zoomed) < 0.5 ? followHeight : nil) ?? cam.camera?.distance ?? 600
        let h = min(max(from * factor, Self.heights.lowerBound), Self.heights.upperBound)
        let onMe = lookedAway == nil
        guard let c = (onMe ? team.myLocation : nil) ?? cam.camera?.centerCoordinate ?? team.myLocation else { return }
        cam.zoomed = Date()
        followHeight = h
        if onMe { followedAt = team.myLocation } else { lookedAway = Date() }
        withAnimation(.easeInOut(duration: 0.25)) { position = camera(at: c, height: h) }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
    }

    /// Keep me in the middle at the zoom I chose – not while fingers are on the map, and not
    /// while I am looking at something else.
    private func follow(_ me: CLLocationCoordinate2D?) {
        guard let h = followHeight, lookedAway == nil, let me, !position.followsUserLocation,
              Date().timeIntervalSince(cam.touched) > 1.2 else { return }
        if !position.positionedByUser, let f = followedAt, Self.gap(f, me) < 4 { return }
        followedAt = me
        withAnimation(.easeInOut(duration: 0.6)) { position = camera(at: me, height: h) }
    }

    static func gap(_ a: CLLocationCoordinate2D, _ b: CLLocationCoordinate2D) -> Double {
        CLLocation(latitude: a.latitude, longitude: a.longitude).distance(from: CLLocation(latitude: b.latitude, longitude: b.longitude))
    }

    // MARK: helpers

    private func send(_ k: PingKind, at s: CLLocationCoordinate2D?) {
        team.ping(k.rawValue, at: s)
        UINotificationFeedbackGenerator().notificationOccurred(.success)
        withAnimation(.snappy) { spot = nil }
    }

    private func distance(to c: CLLocationCoordinate2D) -> Double? {
        guard let me = team.myLocation else { return nil }
        return CLLocation(latitude: me.latitude, longitude: me.longitude).distance(from: CLLocation(latitude: c.latitude, longitude: c.longitude))
    }
    private func bearing(to c: CLLocationCoordinate2D) -> Double? {
        guard let me = team.myLocation else { return nil }
        let d = TeamShare.offset(from: me, to: c)
        return atan2(d.east, d.north) * 180 / .pi
    }
    private func distanceText(to p: TeamShare.Ping) -> String? {
        distance(to: CLLocationCoordinate2D(latitude: p.lat, longitude: p.lon)).map(Self.metres)
    }

    static func metres(_ d: Double) -> String {
        d >= 1000 ? String(format: "%.1f km", d / 1000) : "\(Int(d.rounded())) m"
    }
    static func ago(_ s: TimeInterval) -> String {
        let t = Int(max(0, s))
        return t < 60 ? "\(t) s" : "\(t / 60) min"
    }
    static func color(_ side: String) -> Color {
        switch side {
        case "red": return .red
        case "yellow": return .yellow
        case "blue": return .blue
        default: return .green
        }
    }
}

/// (1.35.7) The map's camera as it moves, and when it was last touched or zoomed.
private final class CameraBox {
    var camera: MapCamera?
    var touched = Date.distantPast
    var zoomed = Date.distantPast
}

// MARK: - Map markers

/// A teammate: a cone the way they face, a round badge with their initial and a name tag.
private struct MateMarker: View {
    let name: String
    let color: Color
    let heading: Double?
    let age: TimeInterval

    var body: some View {
        ZStack {
            if let h = heading {
                ViewCone()
                    .fill(RadialGradient(colors: [color.opacity(0.75), color.opacity(0)], center: .center, startRadius: 6, endRadius: 46))
                    .frame(width: 92, height: 92)
                    .rotationEffect(.degrees(h))
            }
            Circle().fill(color.gradient)
                .overlay(Circle().stroke(.white, lineWidth: 2.5))
                .overlay(Text(String(name.prefix(1)).uppercased()).font(.system(size: 14, weight: .heavy, design: .rounded)).foregroundStyle(.white))
                .frame(width: 30, height: 30)
                .shadow(color: .black.opacity(0.5), radius: 3, y: 1)
        }
        .frame(width: 92, height: 92)
        .overlay(alignment: .bottom) {
            Text(age > 30 ? "\(name) · \(TeamMapView.ago(age))" : name)
                .font(.caption2.weight(.bold)).lineLimit(1).fixedSize()
                .foregroundStyle(.white)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(.black.opacity(0.65), in: Capsule())
                .overlay(Capsule().stroke(color.opacity(0.8), lineWidth: 1))
                .offset(y: -10)
        }
        .opacity(age > 30 ? 0.5 : 1)
    }
}

/// A 70° wedge pointing up (north), turned to the teammate's heading.
private struct ViewCone: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        p.move(to: c)
        p.addArc(center: c, radius: r.width / 2, startAngle: .degrees(-90 - 35), endAngle: .degrees(-90 + 35), clockwise: false)
        p.closeSubpath()
        return p
    }
}

/// A team call: a pin in the call's colour, pulsing while it is new, with who sent it and how long ago.
private struct CallMarker: View {
    let kind: PingKind
    let who: String
    let age: TimeInterval
    @State private var pulse = false

    var body: some View {
        VStack(spacing: 3) {
            Text("\(who) · \(TeamMapView.ago(age))")
                .font(.caption2.weight(.bold)).lineLimit(1).fixedSize()
                .foregroundStyle(.white)
                .padding(.horizontal, 7).padding(.vertical, 2)
                .background(.black.opacity(0.7), in: Capsule())
            ZStack {
                if age < 20 {
                    Circle().stroke(kind.color, lineWidth: 3)
                        .frame(width: 42, height: 42)
                        .scaleEffect(pulse ? 2.0 : 1)
                        .opacity(pulse ? 0 : 0.9)
                }
                PinShape()
                    .fill(kind.color.gradient)
                    .overlay(PinShape().stroke(.white, lineWidth: 2.5))
                    .frame(width: 42, height: 52)
                    .offset(y: 5)
                    .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
                Image(systemName: kind.symbol).font(.system(size: 18, weight: .bold)).foregroundStyle(.white)
            }
            .frame(width: 42, height: 52, alignment: .top)
        }
        .opacity(age > 90 ? 0.65 : 1)
        .onAppear {
            withAnimation(.easeOut(duration: 1.4).repeatForever(autoreverses: false)) { pulse = true }
        }
    }
}

/// A map pin: a circle with a point at the bottom.
private struct PinShape: Shape {
    func path(in r: CGRect) -> Path {
        let radius = r.width / 2
        let c = CGPoint(x: r.midX, y: r.minY + radius)
        var p = Path()
        p.addArc(center: c, radius: radius, startAngle: .degrees(140), endAngle: .degrees(40), clockwise: false)
        p.addLine(to: CGPoint(x: r.midX, y: r.maxY))
        p.closeSubpath()
        return p
    }
}

/// The spot being marked: a sight with the distance.
private struct SpotMarker: View {
    let distance: String?
    @State private var breathe = false

    var body: some View {
        ZStack {
            Circle().fill(.white.opacity(0.15)).frame(width: 56, height: 56)
            Circle().stroke(.white, lineWidth: 2.5).frame(width: 40, height: 40)
            ForEach(0..<4) { i in
                Capsule().fill(.white).frame(width: 2.5, height: 12)
                    .offset(y: -26)
                    .rotationEffect(.degrees(Double(i) * 90))
            }
            Circle().fill(.white).frame(width: 6, height: 6)
        }
        .scaleEffect(breathe ? 1.08 : 0.94)
        .shadow(color: .black.opacity(0.7), radius: 3)
        .frame(width: 70, height: 70)
        .overlay(alignment: .bottom) {
            if let d = distance {
                Text(d).font(.caption.weight(.bold)).monospacedDigit().fixedSize()
                    .foregroundStyle(.black)
                    .padding(.horizontal, 8).padding(.vertical, 2)
                    .background(.white, in: Capsule())
                    .offset(y: 14)
            }
        }
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { breathe = true } }
    }
}

// MARK: - Buttons

/// A call button: the symbol in a circle on the call's colour.
private struct CallTile: View {
    let kind: PingKind
    let big: Bool

    var body: some View {
        VStack(spacing: big ? 6 : 4) {
            Image(systemName: kind.symbol)
                .font(.system(size: big ? 22 : 17, weight: .bold))
                .frame(width: big ? 40 : 30, height: big ? 36 : 26)
            Text(kind.title)
                .font(.system(size: big ? 11 : 12, weight: .heavy))
                .lineLimit(1).minimumScaleFactor(0.6)       // not in capitals: five of these share the row, and capitals are wider
        }
        .foregroundStyle(.black)
        .frame(maxWidth: .infinity)
        .padding(.vertical, big ? 12 : 9).padding(.horizontal, 3)
        .background { TechHero(color: kind.color, cut: 8) }
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.92 : 1)
            .brightness(configuration.isPressed ? 0.12 : 0)
            .animation(.snappy(duration: 0.15), value: configuration.isPressed)
    }
}
