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
            TechSection {
                Picker("Period", selection: $period) {
                    ForEach(Period.allCases) { Text(tr($0.rawValue)).tag($0) }
                }
                .pickerStyle(.segmented)
                Toggle("Airsoft only", isOn: $airsoftOnly)
            }

            if stats.games == 0 {
                Text("No games for this choice yet.").foregroundStyle(Tech.label).techRows()
            } else {
                TechSection("Totals") {
                    totals(stats)
                        .techBare()
                }

                TechSection("Kills and hits", accent: Tech.orange) {
                    HStack(alignment: .top, spacing: 0) {
                        big("\(stats.kills)", "Kills", Tech.orange)
                        big("\(stats.hits)", "Hits", .red)
                        big(stats.killsPerHit.map { String(format: "%.2f", $0) } ?? "–", "Kills per hit", .yellow)
                    }
                    Text("From the Kill and Hit markers you set on the watch.")
                        .font(.caption)
                        .foregroundStyle(Tech.label)
                }

                if stats.months.count > 1 {
                    TechSection("Hours played per month") {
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
                    TechSection("Heart rate per game", accent: .red) {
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
                        Text("Solid: average · dashed: max").font(.caption).foregroundStyle(Tech.label)
                    }
                }

                TechSection("Heart-rate zones, all games") {
                    zones(stats)
                }

                if !stats.records.isEmpty {
                    TechSection("Records", accent: .yellow) {
                        ForEach(stats.records) { r in
                            NavigationLink(value: Route.session(r.sessionID)) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(tr(r.title)).font(Tech.mono(11.5, .semibold)).textCase(.uppercase).foregroundStyle(Tech.label)
                                            .lineLimit(1).minimumScaleFactor(0.7)
                                        Text("\(r.sessionName) · \(Date(timeIntervalSince1970: r.date).formatted(date: .abbreviated, time: .omitted))")
                                            .font(.footnote)
                                            .foregroundStyle(.white)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Text(r.value).font(Tech.mono(17, .bold)).foregroundStyle(.white)
                                }
                            }
                        }
                    }
                }

                if !stats.places.isEmpty {
                    TechSection("Fields", accent: .green) {
                        ForEach(stats.places) { p in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Text(p.name).font(.system(size: 15, weight: .bold))
                                    Spacer()
                                    Text("\(p.games) \(p.games == 1 ? "game" : "games")").font(Tech.mono(12)).textCase(.uppercase).foregroundStyle(Tech.label)
                                }
                                Text("\(Fmt.duration(p.seconds)) · \(Fmt.km(p.distance)) · ♥ \(Fmt.bpm(p.hrAvg)) · \(p.kills) kills / \(p.hits) hits")
                                    .font(.caption)
                                    .foregroundStyle(Tech.label)
                                    .monospacedDigit()
                            }
                        }
                    }
                }
            }
        }
        .techList()
        .navigationTitle("Statistics")
    }

    private func totals(_ s: AllStats) -> some View {
        TechTileGrid {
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
    }

    private func zones(_ s: AllStats) -> some View {
        let total = max(1, s.zoneSeconds.reduce(0, +))
        return VStack(alignment: .leading, spacing: 5) {
            ForEach((0..<s.zoneSeconds.count).reversed(), id: \.self) { z in
                ZoneBarRow(zone: z, share: s.zoneSeconds[z] / total,
                           value: String(format: "%.0f %%", s.zoneSeconds[z] / total * 100), valueWidth: 48)
            }
        }
    }

    /// One total: a small plate, the label in capitals, the value as a readout.
    private func cell(_ title: String, _ value: String, _ color: Color = .white) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TechTileLabel(title)
            Spacer(minLength: 0)
            Text(tr(value)).font(Tech.mono(17, .bold)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.55)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .padding(.leading, 13).padding(.trailing, 8).padding(.vertical, 9)
        .background { TechPlate(accent: color == .white ? Tech.dim : color, cut: 8) }
    }

    private func big(_ value: String, _ title: String, _ color: Color) -> some View {
        VStack(spacing: 2) {
            Text(tr(value)).font(Tech.mono(30, .heavy)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.5)
            TechTileLabel(title, alignment: .center)
        }
        .frame(maxWidth: .infinity)
    }
}
