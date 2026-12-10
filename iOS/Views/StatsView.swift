import SwiftUI
import Charts

/// All games together: totals, kills and hits, records, fields and months.
struct StatsView: View {
    @EnvironmentObject private var store: SessionStore
    @State private var period: Period = .all
    @State private var airsoftOnly = true

    enum Period: String, CaseIterable, Identifiable {
        case all = "All time", year = "This year", days90 = "90 days"
        var id: String { rawValue }
    }

    private var filtered: [SessionItem] {
        let now = Date()
        let cal = Calendar.current
        return store.items.filter { item in
            guard let s = item.summary else { return false }
            if airsoftOnly && !(ActivityKind(rawValue: s.activity)?.isAirsoft ?? false) { return false }
            switch period {
            case .all: return true
            case .year: return cal.component(.year, from: item.start) == cal.component(.year, from: now)
            case .days90: return item.start >= now.addingTimeInterval(-90 * 86400)
            }
        }
    }

    var body: some View {
        let items = filtered
        let names = Dictionary(items.map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        let stats = AllStats(items.compactMap(\.summary), names: names)
        List {
            Section {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Airsoft only", isOn: $airsoftOnly)
            }

            if stats.games == 0 {
                Text("No games for this choice yet.").foregroundStyle(.secondary)
            } else {
                Section("Totals") {
                    totals(stats)
                }

                Section("Kills and hits") {
                    HStack(spacing: 0) {
                        big("\(stats.kills)", "Kills", .orange)
                        big("\(stats.hits)", "Hits", .red)
                        big(stats.killsPerHit.map { String(format: "%.2f", $0) } ?? "–", "Kills per hit", .yellow)
                    }
                    Text("From the Kill and Hit markers you set on the watch.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }

                if stats.months.count > 1 {
                    Section("Hours played per month") {
                        Chart(stats.months) { m in
                            BarMark(x: .value("Month", Date(timeIntervalSince1970: m.start), unit: .month),
                                    y: .value("Hours", m.seconds / 3600))
                                .foregroundStyle(Color.yellow.gradient)
                                .cornerRadius(5)
                        }
                        .chartXAxis {
                            AxisMarks(values: .stride(by: .month)) { _ in
                                AxisValueLabel(format: .dateTime.month(.abbreviated), centered: true)
                            }
                        }
                        .frame(height: 170)
                    }
                }

                if stats.points.filter({ $0.hrAvg != nil }).count > 1 {
                    Section("Heart rate per game") {
                        Chart(stats.points) { p in
                            if let a = p.hrAvg {
                                LineMark(x: .value("Date", Date(timeIntervalSince1970: p.date)), y: .value("BPM", a),
                                         series: .value("Kind", "Average"))
                                    .foregroundStyle(.red)
                                    .interpolationMethod(.monotone)
                                    .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round))
                                PointMark(x: .value("Date", Date(timeIntervalSince1970: p.date)), y: .value("BPM", a))
                                    .foregroundStyle(.red)
                            }
                            if let m = p.hrMax {
                                LineMark(x: .value("Date", Date(timeIntervalSince1970: p.date)), y: .value("BPM", m),
                                         series: .value("Kind", "Max"))
                                    .foregroundStyle(.orange.opacity(0.7))
                                    .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 3]))
                            }
                        }
                        .frame(height: 170)
                        Text("Solid: average · dashed: max").font(.caption2).foregroundStyle(.secondary)
                    }
                }

                Section("Heart-rate zones, all games") {
                    zones(stats)
                }

                if !stats.records.isEmpty {
                    Section("Records") {
                        ForEach(stats.records) { r in
                            NavigationLink(value: Route.session(r.sessionID)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(tr(r.title)).font(.subheadline)
                                        Text("\(r.sessionName) · \(Date(timeIntervalSince1970: r.date).formatted(date: .abbreviated, time: .omitted))")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(r.value).font(.headline).monospacedDigit()
                                }
                            }
                        }
                    }
                }

                if !stats.places.isEmpty {
                    Section("Fields") {
                        ForEach(stats.places) { p in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(p.name).font(.subheadline.bold())
                                    Spacer()
                                    Text("\(p.games) \(p.games == 1 ? "game" : "games")").font(.caption).foregroundStyle(.secondary)
                                }
                                Text("\(Fmt.duration(p.seconds)) · \(Fmt.km(p.distance)) · ♥ \(Fmt.bpm(p.hrAvg)) · \(p.kills) kills / \(p.hits) hits")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Statistics")
    }

    private func totals(_ s: AllStats) -> some View {
        let cols = [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())]
        return LazyVGrid(columns: cols, alignment: .leading, spacing: 14) {
            cell("Games", "\(s.games)")
            cell("Time", Fmt.duration(s.totalSeconds))
            cell("In game", Fmt.duration(s.inGameSeconds))
            cell("Distance", Fmt.km(s.distance))
            cell("Avg HR", Fmt.bpm(s.hrAvg), .red)
            cell("Avg max HR", Fmt.bpm(s.avgMaxHR), .red)
            cell("Avg game", Fmt.duration(s.avgDuration))
            cell("Avg distance", Fmt.km(s.avgDistance))
            cell("Rounds", "\(s.rounds)")
            cell("Active", "\(Int(s.kcal)) kcal")
            cell("Sprints", "\(s.sprints)")
            cell("Climb", String(format: "%.0f m", s.climb))
            cell("Highlights", "\(s.highlights)")
            cell("Wrist shots", "\(s.wristShots)")
        }
        .padding(.vertical, 4)
    }

    private func zones(_ s: AllStats) -> some View {
        let total = max(1, s.zoneSeconds.reduce(0, +))
        return VStack(alignment: .leading, spacing: 4) {
            ForEach((0..<s.zoneSeconds.count).reversed(), id: \.self) { z in
                HStack(spacing: 8) {
                    Text(HRZones.name(z)).font(.caption).frame(width: 52, alignment: .leading)
                    GeometryReader { geo in
                        ZStack(alignment: .leading) {
                            Capsule().fill(PhoneColors.zone(z).opacity(0.15))
                            Capsule().fill(PhoneColors.zone(z).gradient)
                                .frame(width: max(4, geo.size.width * s.zoneSeconds[z] / total))
                        }
                    }
                    .frame(height: 10)
                    Text(String(format: "%.0f %%", s.zoneSeconds[z] / total * 100))
                        .font(.caption).monospacedDigit().frame(width: 44, alignment: .trailing)
                }
            }
        }
    }

    private func cell(_ title: String, _ value: String, _ color: Color = .primary) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(tr(title)).font(.caption2).foregroundStyle(.secondary)
            Text(tr(value)).font(.headline).monospacedDigit().foregroundStyle(color)
        }
    }

    private func big(_ value: String, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(tr(value)).font(.system(.title, design: .rounded).bold()).monospacedDigit().foregroundStyle(color)
            Text(tr(title)).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity)
    }
}
