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
            .padding(Tech.gutter)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background { TechBackground() }
            .environment(\.colorScheme, .dark)
            #if DEBUG
            // for screenshots: `defaults write <bundle id> demoArmStep 2` freezes the start count at that step (4 = ARM:ed)
            .onAppear { let d = UserDefaults.standard.integer(forKey: "demoArmStep"); if d > 0 { PhoneArmCountdown.shared.step = d } }
            #endif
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
        .overlay { PhoneArmCountdownOverlay() }
        .tint(Tech.orange)
        .interactiveDismissDisabled(game.running)
    }

    // MARK: before

    private var ready: some View {
        VStack(spacing: 14) {
            Text("For players without an Apple Watch. The iPhone records the route and which way you face; heart rate comes from a Garmin watch with Broadcast Heart Rate on, or a chest strap.")
                .font(.callout).foregroundStyle(Tech.label)
                .frame(maxWidth: .infinity, alignment: .leading)
            TextField("Name (optional)", text: $name)
                .font(.system(size: 17, weight: .semibold))
                .padding(.leading, 17).padding(.trailing, 14).padding(.vertical, 14)
                .techCard(Tech.orange)
            Button { showSensor = true } label: {
                HStack {
                    Image(systemName: "heart.fill").foregroundStyle(.red)
                    Text(sensor.rememberedName ?? "Choose heart-rate sensor").font(.system(size: 16, weight: .semibold))
                    Spacer()
                    Text(sensor.connectedName == nil ? "" : "connected").font(Tech.mono(12, .semibold)).textCase(.uppercase).foregroundStyle(.green)
                    Image(systemName: "chevron.right").font(.system(size: 14, weight: .bold)).foregroundStyle(Tech.dim)
                }
                .foregroundStyle(.white)
                .padding(.leading, 17).padding(.trailing, 14).padding(.vertical, 14)
                .techCard(.red)
            }
            .buttonStyle(TechPress())
            if TeamShare.shared.isOn {
                Label("Team map on – code \(TeamShare.shared.code)", systemImage: "person.3.fill").font(.footnote).foregroundStyle(Tech.label)
            }
            Spacer()
            Button { game.begin(name: name) } label: {
                Text("Start recording").font(.system(size: 22, weight: .heavy)).frame(maxWidth: .infinity).padding(.vertical, 10)
            }
            .techButton(.green)
            .disabled(PhoneRecorder.shared.isRecording)
            if PhoneRecorder.shared.isRecording {
                Text("The iPhone is already recording with your Apple Watch.").font(.footnote).foregroundStyle(Tech.orange)
            }
        }
    }

    // MARK: during

    private var running: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            VStack(spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    if let s = game.start {
                        Text(Self.clock(ctx.date.timeIntervalSince(s))).font(Tech.mono(44, .heavy)).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.6)
                    }
                    Spacer()
                    if let b = sensor.bpm, let t = sensor.bpmTime, ctx.date.timeIntervalSince(t) < 15 {
                        Label("\(Int(b))", systemImage: "heart.fill").font(Tech.mono(30, .heavy)).foregroundStyle(.red)
                    } else {
                        Label("–", systemImage: "heart.slash").font(.title2).foregroundStyle(Tech.label)
                    }
                }
                Text(tr(sensor.status)).font(.footnote).foregroundStyle(Tech.label).frame(maxWidth: .infinity, alignment: .trailing)

                Button {
                    // (1.35.5) GAME ON counts 1 · 2 · 3 · ARM:ed like the watch; GAME OVER is immediate
                    if game.inRound { game.roundCall(start: false) }
                    else { PhoneArmCountdown.shared.run { game.roundCall(start: true) } }
                } label: {
                    VStack(spacing: 4) {
                        Text(game.inRound ? "GAME OVER" : "GAME ON").font(.system(size: 34, weight: .heavy)).tracking(1)
                        if game.inRound, let rs = game.roundStart {
                            Text("Round \(game.round) · \(Self.clock(ctx.date.timeIntervalSince(rs)))").font(Tech.mono(16, .bold)).textCase(.uppercase)
                        } else {
                            Text(game.round == 0 ? "Tap when the round starts" : "Between rounds").font(Tech.mono(14, .bold)).textCase(.uppercase)
                                .lineLimit(1).minimumScaleFactor(0.6)
                        }
                    }
                    .foregroundStyle(.black)
                    .frame(maxWidth: .infinity).padding(.vertical, 26).padding(.horizontal, 12)
                    .background { TechHero(color: game.inRound ? .red : .green, cut: 14) }
                }
                .buttonStyle(TechPress())

                Grid(horizontalSpacing: 8, verticalSpacing: 8) {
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
                    Label(team.status, systemImage: "person.3.fill").font(.footnote).foregroundStyle(Tech.label)
                    // (1.33.0) ping the team, and the teammates' latest call
                    HStack(spacing: 8) {
                        ForEach(PingKind.atMe) { k in pingButton(k.rawValue, k.title, k.symbol, k.color) }
                    }
                    Button { showTeamMap = true } label: {
                        Label("Team map – mark enemy", systemImage: "map.fill")
                            .frame(maxWidth: .infinity).padding(.vertical, 2)
                    }
                    .techOutlineButton(.purple)
                    if let p = team.pings.first {
                        Label("\(p.name): \(String(localized: String.LocalizationValue(Self.pingTitle(p.kind)))) · \(Int(ctx.date.timeIntervalSince(p.at))) s",
                              systemImage: "dot.radiowaves.left.and.right")
                            .font(.subheadline.bold()).foregroundStyle(Tech.orange)
                    }
                }
                Spacer()
                Button(role: .destructive) { confirmEnd = true } label: {
                    Text("End game").frame(maxWidth: .infinity).padding(.vertical, 2)
                }
                .techOutlineButton(.red)
            }
        }
    }

    private func markButton(_ type: String, _ title: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        Button { game.mark(type) } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).font(.system(size: 22, weight: .bold)).foregroundStyle(color).frame(width: 30)
                Text(title).font(.system(size: 16, weight: .heavy)).textCase(.uppercase).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
                Spacer(minLength: 0)
                Text("\(game.markers[type] ?? 0)").font(Tech.mono(24, .heavy)).foregroundStyle(color)
            }
            .padding(.leading, 15).padding(.trailing, 12)
            .frame(maxWidth: .infinity, minHeight: 64)
            .techCard(color, cut: 10)
        }
        .buttonStyle(TechPress())
    }

    private func pingButton(_ kind: String, _ title: LocalizedStringKey, _ icon: String, _ color: Color) -> some View {
        Button {
            TeamShare.shared.ping(kind)
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } label: {
            VStack(spacing: 3) {
                Image(systemName: icon).font(.system(size: 16, weight: .bold)).foregroundStyle(color)
                Text(title).font(.system(size: 11.5, weight: .heavy)).textCase(.uppercase).foregroundStyle(.white)
                    .lineLimit(1).minimumScaleFactor(0.6)
            }
            .frame(maxWidth: .infinity).padding(.vertical, 9).padding(.horizontal, 4)
            .techCard(color, cut: 7)
        }
        .buttonStyle(TechPress())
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
                TechSection(accent: .red) {
                    Text("Garmin (fēnix, epix, Forerunner, Venu…): hold the middle-left button › Watch Settings › Health & Wellness › Wrist Heart Rate › Broadcast Heart Rate. A chest strap: just put it on. Then tap Look for sensors.")
                        .font(.footnote).foregroundStyle(Tech.label)
                    Button(sensor.scanning ? "Looking…" : "Look for sensors") { sensor.scan() }.disabled(sensor.scanning)
                    LabeledContent("Now", value: sensor.status)
                    if let b = sensor.bpm { LabeledContent("Heart rate", value: "\(Int(b)) bpm") }
                }
                if !sensor.found.isEmpty {
                    TechSection("Found") {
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
                    TechSection { Button("Forget \(sensor.rememberedName ?? "sensor")", role: .destructive) { sensor.forget() } }
                }
            }
            .techList()
            .navigationTitle("Heart-rate sensor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .onAppear { if sensor.rememberedName != nil && sensor.connectedName == nil { sensor.connect() } }
        }
        .tint(Tech.orange)
    }
}

// MARK: - start countdown (1.35.5)

/// The watch's start count on the iPhone: GAME ON counts 1, 2, 3 big on the screen, then shows the ARM logo ("ARM:ed")
/// as the round begins. A tap during the count cancels it. Settings › Game on iPhone › Start countdown turns it off.
final class PhoneArmCountdown: ObservableObject {
    static let shared = PhoneArmCountdown()
    static let key = "phoneStartCountdown"
    static var isOn: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
    /// 1, 2, 3 while counting; 4 = armed (the round has started)
    @Published var step: Int?
    private var task: Task<Void, Never>?

    @MainActor func run(then start: @escaping () -> Void) {
        guard Self.isOn else { start(); return }
        guard step == nil else { return }          // already counting
        task = Task { @MainActor in
            for n in 1...3 {
                withAnimation(.easeOut(duration: 0.15)) { self.step = n }
                UIImpactFeedbackGenerator(style: .rigid).impactOccurred()
                try? await Task.sleep(nanoseconds: 800_000_000)
                if Task.isCancelled { return }
            }
            start()                                  // the round starts exactly when the screen says ARM:ed
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            withAnimation(.spring(duration: 0.3)) { self.step = 4 }
            try? await Task.sleep(nanoseconds: 1_300_000_000)
            withAnimation(.easeIn(duration: 0.25)) { self.step = nil }
            self.task = nil
        }
    }

    @MainActor func cancel() {
        guard let s = step, s < 4 else { return }   // once armed the round is on
        task?.cancel()
        task = nil
        step = nil
        UINotificationFeedbackGenerator().notificationOccurred(.warning)
    }
}

struct PhoneArmCountdownOverlay: View {
    @ObservedObject private var arm = PhoneArmCountdown.shared
    private let cyan = Color(red: 0, green: 1, blue: 1)

    var body: some View {
        if let step = arm.step {
            ZStack {
                Color.black.ignoresSafeArea()
                if step < 4 {
                    VStack(spacing: 18) {
                        Text("GAME ON").font(Tech.mono(22, .heavy)).tracking(2).foregroundStyle(Tech.label)
                        Text(verbatim: "\(step)")
                            .font(Tech.mono(260, .heavy)).foregroundStyle(Tech.orange)
                            .minimumScaleFactor(0.4).lineLimit(1)
                            .shadow(color: Tech.orange.opacity(0.45), radius: 26)
                            .contentTransition(.numericText())
                            .id(step).transition(.scale(scale: 1.35).combined(with: .opacity))
                        HStack(spacing: 10) {
                            ForEach(1...3, id: \.self) { i in
                                ChamferShape(cut: 5).fill(i <= step ? Tech.orange : Color.white.opacity(0.16))
                                    .frame(width: 64, height: 14)
                            }
                        }
                        Text("Tap to cancel").font(.system(size: 17, weight: .semibold)).foregroundStyle(Tech.label).padding(.top, 14)
                    }
                    .padding(24)
                } else {
                    VStack(spacing: 20) {
                        HStack(alignment: .center, spacing: 8) {
                            Image("ARMLogo").resizable().scaledToFit().frame(width: 230)
                            Text(verbatim: ":ed").font(.system(size: 64, weight: .heavy)).foregroundStyle(cyan)
                                .shadow(color: cyan.opacity(0.7), radius: 12)
                        }
                        Text("GAME ON").font(Tech.mono(26, .heavy)).tracking(2).foregroundStyle(.green)
                    }
                    .transition(.scale(scale: 0.8).combined(with: .opacity))
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Armed. Game on.")
                }
            }
            .contentShape(Rectangle())
            .onTapGesture { arm.cancel() }
            .transition(.opacity)
        }
    }
}
