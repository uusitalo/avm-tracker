import SwiftUI

/// (1.24.0) The iPhone-only game screen: big buttons you can hit with gloves on.
struct PhoneGameView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var game = PhoneGame.shared
    @ObservedObject private var sensor = HeartSensor.shared
    @ObservedObject private var team = TeamShare.shared
    @State private var name = ""
    @State private var confirmEnd = false
    @State private var showSensor = false
    @State private var showTeamMap = false     // (1.34.0)

    var body: some View {
        NavigationStack {
            Group {
                if game.running { running } else { ready }
            }
            .padding()
            .navigationTitle(game.running ? game.name : "Game on iPhone")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if !game.running {
                    ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                }
            }
            .sheet(isPresented: $showSensor) { HeartSensorView() }
            .fullScreenCover(isPresented: $showTeamMap) { TeamMapView() }
            .confirmationDialog("End the game?", isPresented: $confirmEnd, titleVisibility: .visible) {
                Button("End and save", role: .destructive) { game.end(); dismiss() }
            }
        }
        .interactiveDismissDisabled(game.running)
    }

    // MARK: before

    private var ready: some View {
        VStack(spacing: 22) {
            Text("For players without an Apple Watch. The iPhone records the route and which way you face; heart rate comes from a Garmin watch with Broadcast Heart Rate on, or a chest strap.")
                .font(.callout).foregroundStyle(.secondary)
            TextField("Name (optional)", text: $name).textFieldStyle(.roundedBorder)
            Button { showSensor = true } label: {
                HStack {
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                    Text(sensor.rememberedName ?? "Choose heart-rate sensor")
                    Spacer()
                    Text(sensor.connectedName == nil ? "" : "connected").foregroundStyle(.green).font(.footnote)
                    Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                }
                .padding().background(.thinMaterial, in: RoundedRectangle(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            if TeamShare.shared.isOn {
                Label("Team map on – code \(TeamShare.shared.code)", systemImage: "person.3.fill").font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            Button { game.begin(name: name) } label: {
                Text("Start recording").font(.title2.bold()).frame(maxWidth: .infinity).padding(.vertical, 18)
            }
            .buttonStyle(.borderedProminent).tint(.green)
            .disabled(PhoneRecorder.shared.isRecording)
            if PhoneRecorder.shared.isRecording {
                Text("The iPhone is already recording with your Apple Watch.").font(.footnote).foregroundStyle(.orange)
            }
        }
    }

    // MARK: during

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 16) {
                HStack(alignment: .firstTextBaseline) {
                    if let s = game.start {
                        Text(Self.clock(ctx.date.timeIntervalSince(s))).font(.system(size: 44, weight: .bold, design: .rounded)).monospacedDigit()
                    }
                    Spacer()
                    if let b = sensor.bpm, let t = sensor.bpmTime, ctx.date.timeIntervalSince(t) < 15 {
                        Label("\(Int(b))", systemImage: "heart.fill").font(.title.bold()).foregroundStyle(.red).monospacedDigit()
                    } else {
                        Label("–", systemImage: "heart.slash").font(.title2).foregroundStyle(.secondary)
                    }
                }
                Text(tr(sensor.status)).font(.footnote).foregroundStyle(.secondary).frame(maxWidth: .infinity, alignment: .trailing)

                Button { game.roundCall(start: !game.inRound) } label: {
                    VStack(spacing: 4) {
                        Text(game.inRound ? "GAME OVER" : "GAME ON").font(.system(size: 34, weight: .heavy))
                        if game.inRound, let rs = game.roundStart {
                            Text("Round \(game.round) · \(Self.clock(ctx.date.timeIntervalSince(rs)))").font(.headline).monospacedDigit()
                        } else {
                            Text(game.round == 0 ? "Tap when the round starts" : "Between rounds").font(.headline)
                        }
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 26)
                }
                .buttonStyle(.borderedProminent).tint(game.inRound ? .red : .green)

                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        markButton("highlight", "Highlight", "star.fill", .yellow)
                        markButton("kill", "Kill", "scope", .orange)
                    }
                    GridRow {
                        markButton("hit", "Hit", "cross.case.fill", .red)
                        markButton("note", "Note", "note.text", .teal)
                    }
                }
                if team.running {
                    Label(team.status, systemImage: "person.3.fill").font(.footnote).foregroundStyle(.secondary)
                    // (1.33.0) ping the team, and the teammates' latest call
                    HStack(spacing: 8) {
                        ForEach(PingKind.atMe) { k in pingButton(k.rawValue, k.title, k.symbol, k.color) }
                    }
                    Button { showTeamMap = true } label: {
                        Label("Team map – mark enemy", systemImage: "map.fill").font(.headline)
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.bordered).tint(.purple)
                    if let p = team.pings.first {
                        Label("\(p.name): \(String(localized: String.LocalizationValue(Self.pingTitle(p.kind)))) · \(Int(ctx.date.timeIntervalSince(p.at))) s",
                              systemImage: "dot.radiowaves.left.and.right")
                            .font(.subheadline.bold()).foregroundStyle(.orange)
                    }
                }
                Spacer()
                Button(role: .destructive) { confirmEnd = true } label: {
                    Text("End game").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 12)
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private func markButton(_ type: String, _ title: String, _ icon: String, _ color: Color) -> some View {
        Button { game.mark(type) } label: {
            VStack(spacing: 4) {
                Image(systemName: icon).font(.title2)
                Text("\(title) \(game.markers[type] ?? 0)").font(.headline).monospacedDigit()
            }
            .frame(maxWidth: .infinity).padding(.vertical, 16)
        }
        .buttonStyle(.bordered).tint(color)
    }

    private func pingButton(_ kind: String, _ title: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        Button {
            TeamShare.shared.ping(kind)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } label: {
            VStack(spacing: 2) {
                Image(systemName: icon)
                Text(title).font(.caption.bold()).lineLimit(1).minimumScaleFactor(0.7)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 8)
        }
        .buttonStyle(.bordered).tint(color)
    }

    static func pingTitle(_ kind: String) -> String {
        switch kind {
        case "contact": return "Contact"
        case "help": return "Need help"
        case "enemy": return "Enemy"
        case "move": return "Go here"
        default: return "Regroup"
        }
    }

    static func clock(_ s: Double) -> String {
        let t = Int(max(0, s))
        return t >= 3600 ? String(format: "%d:%02d:%02d", t / 3600, t / 60 % 60, t % 60) : String(format: "%d:%02d", t / 60, t % 60)
    }
}

/// Choose the heart-rate sensor: a Garmin with Broadcast Heart Rate on, or a chest strap.
struct HeartSensorView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var sensor = HeartSensor.shared

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("Garmin (fēnix, epix, Forerunner, Venu…): hold the middle-left button › Watch Settings › Health & Wellness › Wrist Heart Rate › Broadcast Heart Rate. A chest strap: just put it on. Then tap Look for sensors.")
                        .font(.footnote).foregroundStyle(.secondary)
                    Button(sensor.scanning ? "Looking…" : "Look for sensors") { sensor.scan() }.disabled(sensor.scanning)
                    LabeledContent("Now", value: sensor.status)
                    if let b = sensor.bpm { LabeledContent("Heart rate", value: "\(Int(b)) bpm") }
                }
                if !sensor.found.isEmpty {
                    Section("Found") {
                        ForEach(sensor.found) { f in
                            Button { sensor.choose(f) } label: {
                                HStack {
                                    Text(f.name)
                                    Spacer()
                                    if f.name == sensor.rememberedName { Image(systemName: "checkmark") }
                                }
                            }
                        }
                    }
                }
                if sensor.rememberedName != nil {
                    Section { Button("Forget \(sensor.rememberedName ?? "sensor")", role: .destructive) { sensor.forget() } }
                }
            }
            .navigationTitle("Heart-rate sensor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { if sensor.rememberedName != nil && sensor.connectedName == nil { sensor.connect() } }
        }
    }
}
