import SwiftUI
import Charts
import MapKit

/// (1.6.0) What the watch and the iPhone are recording right now.
struct LiveView: View {
    @ObservedObject private var live = LiveSession.shared
    @ObservedObject private var recorder = PhoneRecorder.shared
    @ObservedObject private var team = TeamShare.shared
    @State private var showTeamMap = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            ScrollView {
                VStack(spacing: 14) {
                    header(ctx.date)
                    heartCard(ctx.date)
                    statGrid(ctx.date)
                    if live.route.count > 1 { routeCard }
                    phoneCard
                    if !live.isLive(at: ctx.date) { offlineNote(ctx.date) }
                }
                .padding()
            }
            .background(Color(.systemGroupedBackground))
        }
        .navigationTitle("Live")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            // (1.34.0) the team map: mark enemies and spots for the team's watches
            if team.isOn {
                ToolbarItem(placement: .topBarTrailing) {
                    Button { showTeamMap = true } label: { Label("Team map", systemImage: "map.fill") }
                }
            }
        }
        .fullScreenCover(isPresented: $showTeamMap) { TeamMapView() }
        .onAppear { UIApplication.shared.isIdleTimerDisabled = true }
        .onDisappear { UIApplication.shared.isIdleTimerDisabled = false }
    }

    // MARK: parts

    private func header(_ now: Date) -> some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 2) {
                Text(live.name.isEmpty ? "Waiting for the watch…" : live.name).font(.headline).lineLimit(1)
                HStack(spacing: 6) {
                    Circle().fill(live.isLive(at: now) ? (live.paused ? Color.orange : Color.red) : Color.gray)
                        .frame(width: 8, height: 8)
                    Text(live.ended ? "Ended" : live.isLive(at: now) ? (live.paused ? "Paused" : "Recording") : "Not connected")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let s = live.start {
                Text(Fmt.duration(now.timeIntervalSince(s)))
                    .font(.system(.title, design: .rounded).weight(.semibold).monospacedDigit())
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func heartCard(_ now: Date) -> some View {
        let color = PhoneColors.zone(live.zone)
        return VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Image(systemName: "heart.fill").foregroundStyle(color)
                    .symbolEffect(.pulse, isActive: live.isLive(at: now))
                Text(live.bpm > 0 ? "\(Int(live.bpm))" : "--")
                    .font(.system(size: 56, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(color)
                    .contentTransition(.numericText())
                Text("bpm").font(.title3).foregroundStyle(.secondary)
                Spacer()
                VStack(alignment: .trailing, spacing: 2) {
                    Text(HRZones.name(live.zone)).font(.subheadline.weight(.semibold)).foregroundStyle(color)
                    if let t = live.bpmTime {
                        Text("\(Int(max(0, now.timeIntervalSince(t)))) s ago").font(.caption2).foregroundStyle(.secondary)
                    }
                }
            }
            if live.heartRate.count > 1 {
                Chart {
                    ForEach(Array(HRZones.bounds.enumerated()), id: \.offset) { item in
                        RuleMark(y: .value("Zone", item.element * live.maxHR))
                            .foregroundStyle(PhoneColors.zone(item.offset + 1).opacity(0.35))
                            .lineStyle(StrokeStyle(lineWidth: 0.5, dash: [3, 3]))
                    }
                    ForEach(live.heartRate) { p in
                        LineMark(x: .value("Time", Date(timeIntervalSince1970: p.t)), y: .value("bpm", p.bpm))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(color.gradient)
                            .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                        AreaMark(x: .value("Time", Date(timeIntervalSince1970: p.t)), yStart: .value("low", (live.minHR ?? 60) - 10), yEnd: .value("bpm", p.bpm))
                            .interpolationMethod(.monotone)
                            .foregroundStyle(LinearGradient(colors: [color.opacity(0.35), color.opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    }
                }
                .chartYScale(domain: ((live.minHR ?? 60) - 10)...max((live.topHR ?? 150) + 10, (live.minHR ?? 60) + 30))
                .chartXAxis { AxisMarks(values: .stride(by: .minute, count: 5)) { _ in AxisGridLine(); AxisValueLabel(format: .dateTime.hour().minute()) } }
                .frame(height: 170)
                HStack {
                    miniStat("Low", live.minHR.map { "\(Int($0))" } ?? "--")
                    Spacer()
                    miniStat("Avg", live.avgHR.map { "\(Int($0.rounded()))" } ?? "--")
                    Spacer()
                    miniStat("High", live.topHR.map { "\(Int($0))" } ?? "--")
                    Spacer()
                    Text("last 15 min").font(.caption2).foregroundStyle(.secondary)
                }
            } else {
                Text("The heart-rate line appears after the first readings.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func statGrid(_ now: Date) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
            tile("flag.checkered", live.inRound ? "Round \(live.round)" : (live.round > 0 ? "Between rounds" : "No round yet"),
                 live.inRound ? (live.roundStart.map { Fmt.duration(now.timeIntervalSince($0)) } ?? "--") : "\(live.round) played",
                 live.inRound ? .green : .secondary)
            tile("scope", "Wrist shots", live.inRound ? "\(live.roundShots) / \(live.shots)" : "\(live.shots)", .red)
            tile("flame.fill", "Energy", "\(Int(live.kcal)) kcal", .orange)
            tile("figure.walk", "Distance", Fmt.km(live.distance), .cyan)
            tile("location.fill", "Watch GPS",
                 live.activity == ActivityKind.indoor.rawValue ? "Indoor (off)" : (live.gpsAccuracy.map { "±\(Int($0)) m" } ?? "No fix"),
                 gpsColor)
            tile("star.fill", "Markers", markerText, .yellow)
            // (1.28.0) the watch's battery
            tile(batterySymbol, "Watch battery", live.watchBattery.map { "\(Int(($0 * 100).rounded())) %" + (live.watchCharging ? " ⚡︎" : "") } ?? "–", batteryColor)
        }
    }

    private var batterySymbol: String {
        guard let b = live.watchBattery else { return "battery.0percent" }
        if live.watchCharging { return "battery.100percent.bolt" }
        switch b { case ..<0.13: return "battery.0percent"; case ..<0.38: return "battery.25percent"
                   case ..<0.63: return "battery.50percent"; case ..<0.88: return "battery.75percent"; default: return "battery.100percent" }
    }
    private var batteryColor: Color {
        guard let b = live.watchBattery else { return .secondary }
        return b < 0.2 ? .red : (b < 0.4 ? .yellow : .green)
    }

    // (1.26.2) the map follows your position (zoomed to the play area); drag it to look around, Follow brings it back
    @State private var mapPosition: MapCameraPosition = .automatic
    @State private var following = true

    @State private var followedAt: CLLocationCoordinate2D?

    /// (1.34.4) Where I am now: the watch's newest fix, or the iPhone's own GPS when the watch's is older than 10 s
    /// (the watch's points stop coming when the phone app is in the background or the message is lost).
    private var hereNow: CLLocationCoordinate2D? {
        let watchFresh = live.lastFix.map { Date().timeIntervalSince($0) < 10 } ?? false
        if watchFresh, let w = live.route.last { return w }
        return team.myLocation ?? live.route.last
    }

    private func followLast(animated: Bool = true) {
        guard following, let here = hereNow else { return }
        // only when I have moved a bit – no camera jumps every second
        if let f = followedAt, animated,
           CLLocation(latitude: f.latitude, longitude: f.longitude)
               .distance(from: CLLocation(latitude: here.latitude, longitude: here.longitude)) < 8 { return }
        followedAt = here
        let cam = MapCameraPosition.camera(MapCamera(centerCoordinate: here, distance: 700))
        if animated { withAnimation(.easeInOut(duration: 0.8)) { mapPosition = cam } } else { mapPosition = cam }
    }

    private var routeCard: some View {
        Map(position: $mapPosition) {
            MapPolyline(coordinates: live.route)
                .stroke(.black.opacity(0.75), style: StrokeStyle(lineWidth: 8, lineCap: .round, lineJoin: .round))   // (1.27.1)
            MapPolyline(coordinates: live.route)
                .stroke(live.zone == 0 ? Color.white : PhoneColors.zone(live.zone), style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))
            if let last = live.route.last {
                Annotation("", coordinate: last) {
                    Circle().fill(.white).frame(width: 14, height: 14).overlay(Circle().stroke(.blue, lineWidth: 4))
                }
            }
            UserAnnotation()          // (1.34.4) the iPhone's own position, live even when the watch's points pause
        }
        .mapStyle(.hybrid(elevation: .flat, pointsOfInterest: .excludingAll))
        .onMapCameraChange(frequency: .onEnd) { _ in
            if mapPosition.positionedByUser { following = false }
        }
        .onChange(of: live.route.count) { _, _ in followLast() }
        .onAppear { followLast(animated: false) }
        .task {
            // (1.34.4) keep following every few seconds, also on the iPhone's own GPS
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 3_000_000_000)
                followLast()
            }
        }
        .overlay(alignment: .bottomTrailing) {
            // (1.34.4) say when the watch's route has not come for a while
            if let f = live.lastFix, !live.ended {
                let age = Date().timeIntervalSince(f)
                if age > 20 {
                    Text("Watch route \(Int(age / 60) > 0 ? "\(Int(age / 60)) min" : "\(Int(age)) s") old")
                        .font(.caption2.weight(.semibold))
                        .padding(.horizontal, 8).padding(.vertical, 4)
                        .background(.ultraThinMaterial, in: Capsule())
                        .padding(8)
                }
            }
        }
        .overlay(alignment: .topTrailing) {
            if !following {
                Button {
                    following = true
                    followLast()
                } label: {
                    Label("Follow", systemImage: "location.fill")
                        .font(.footnote.bold())
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(.ultraThinMaterial, in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(10)
            }
        }
        .frame(height: 240)
        .clipShape(RoundedRectangle(cornerRadius: 18))
    }

    private var phoneCard: some View {
        HStack(spacing: 12) {
            Image(systemName: "location.north.line.fill")
                .font(.title2)
                .rotationEffect(.degrees(recorder.liveHeading ?? 0))
                .foregroundStyle(recorder.isRecording ? .blue : .secondary)
                .frame(width: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text("iPhone compass").font(.subheadline.weight(.semibold))
                if recorder.isRecording {
                    Text(recorder.liveHeading.map { "Facing \(Int($0))° · \(recorder.calibration)" } ?? "Starting…")
                        .font(.caption).foregroundStyle(.secondary)
                } else {
                    Text("Not recording – turn on “Record with the watch” to save the facing direction too.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
        .padding()
        .background(RoundedRectangle(cornerRadius: 18).fill(Color(.secondarySystemGroupedBackground)))
    }

    private func offlineNote(_ now: Date) -> some View {
        Text(live.ended ? "The game has ended. It appears in the list when the watch sends it."
             : "Start Airsoft on the watch. Live data comes while this screen is open and the watch is near the phone.")
            .font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            .padding(.horizontal)
    }

    // MARK: helpers

    private var gpsColor: Color {
        guard let a = live.gpsAccuracy else { return .secondary }
        return a <= 10 ? .green : a <= 25 ? .yellow : .orange
    }

    private var markerText: String {
        let order = MarkerType.allCases
        let parts = order.compactMap { t -> String? in
            guard let n = live.markers[t.rawValue], n > 0 else { return nil }
            return "\(n) \(t.title.lowercased())"
        }
        return parts.isEmpty ? "None" : parts.joined(separator: " · ")
    }

    private func miniStat(_ label: String, _ value: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(tr(label)).font(.caption2).foregroundStyle(.secondary)
            Text(tr(value)).font(.subheadline.weight(.semibold).monospacedDigit())
        }
    }

    private func tile(_ icon: String, _ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(title, systemImage: icon).font(.caption).foregroundStyle(color).lineLimit(1)
            Text(tr(value)).font(.system(.title3, design: .rounded).weight(.semibold).monospacedDigit())
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(RoundedRectangle(cornerRadius: 16).fill(Color(.secondarySystemGroupedBackground)))
    }
}

/// The banner at the top of the list while a game is being recorded.
struct LiveBanner: View {
    @ObservedObject private var live = LiveSession.shared

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            HStack(spacing: 12) {
                Image(systemName: "heart.fill")
                    .font(.title2)
                    .foregroundStyle(PhoneColors.zone(live.zone))
                    .symbolEffect(.pulse, isActive: live.isLive(at: ctx.date))
                VStack(alignment: .leading, spacing: 2) {
                    Text(live.name).font(.headline).lineLimit(1)
                    Text(live.isLive(at: ctx.date) ? "Recording now – tap for live view" : "Watch not connected")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                VStack(alignment: .trailing, spacing: 0) {
                    Text(live.bpm > 0 ? "\(Int(live.bpm))" : "--").font(.system(.title2, design: .rounded).weight(.bold).monospacedDigit())
                    if let s = live.start {
                        Text(Fmt.duration(ctx.date.timeIntervalSince(s))).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
