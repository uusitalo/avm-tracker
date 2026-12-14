import SwiftUI

/// (1.18.0) Action cameras: find, connect, record, HiLight, GPS – with the full Bluetooth log for testing.
struct CamerasView: View {
    @ObservedObject private var link = CameraLink.shared
    @State private var showLog = false
    @State private var showAll = false
    /// how many of other people's cameras are listed before "Show all"
    private static let shortList = 3

    var body: some View {
        List {
            TechSection {
                HStack {
                    Label("Bluetooth", systemImage: "antenna.radiowaves.left.and.right")
                    Spacer()
                    Text(link.bluetooth).font(Tech.mono(13)).textCase(.uppercase).foregroundStyle(Tech.label).lineLimit(1)
                }
                Button {
                    link.scan()
                } label: {
                    HStack {
                        Label(link.scanning ? "Looking for cameras…" : "Look for cameras", systemImage: "magnifyingglass")
                        if link.scanning { Spacer(); ProgressView() }
                    }
                }
                .disabled(link.scanning)
            } footer: {
                Text("DJI: turn the camera on (Osmo Action 4 / 5 Pro / 6, Osmo 360). The first time it asks on its screen whether to allow the remote – allow it. GoPro (HERO9 or newer): the first time, put it in pairing mode (Preferences › Connections › Connect Device › GoPro Quik app), then iOS asks to pair.")
            }

            if link.cameras.isEmpty {
                TechSection { Text("No cameras found yet.").foregroundStyle(Tech.label) }
            }
            // (1.35.8) my own cameras first, then the others – nearest on top
            let mine = link.cameras.filter(\.mine)
            let others = link.cameras.filter { !$0.mine }
            ForEach(mine) { cam in
                CameraRow(cam: cam, header: cam.id == mine.first?.id ? Text("My cameras") : nil,
                          isDefault: link.isDefault(cam), canBeDefault: mine.count > 1)
            }
            // (1.36.1) once a camera of mine is saved, other people's cameras stay out of the way until asked for
            let short = mine.isEmpty ? Self.shortList : 0
            ForEach(showAll ? others : Array(others.prefix(short))) { cam in
                CameraRow(cam: cam,
                          header: cam.id == others.first?.id ? Text(mine.isEmpty ? "Cameras nearby – nearest first" : "Other cameras nearby – nearest first") : nil,
                          first: cam.id == others.first?.id, crowd: others.count > 1,
                          clear: Self.clearlyClosest(others))
            }
            if !others.isEmpty {
                Section {
                    if others.count > short {
                        Button { withAnimation { showAll.toggle() } } label: {
                            if mine.isEmpty {
                                Label(showAll ? "Show only the nearest" : "Show all \(others.count) cameras", systemImage: showAll ? "chevron.up" : "chevron.down")
                                    .font(.footnote.weight(.semibold))
                            } else {
                                Label(showAll ? "Hide other cameras" : "Show other cameras nearby (\(others.count))", systemImage: showAll ? "chevron.up" : "chevron.down")
                                    .font(.footnote.weight(.semibold))
                            }
                        }
                    }
                    if mine.isEmpty || showAll {
                        Label {
                            Text("Many cameras around? Hold the phone right against your own camera and press Look for cameras – yours comes to the top with full bars. Still not sure: turn your camera off, and the one that goes grey is yours. Once connected it is kept under My cameras and connects by itself.")
                        } icon: { Image(systemName: "dot.radiowaves.left.and.right").foregroundStyle(Tech.orange) }
                            .font(.footnote).foregroundStyle(Tech.label)
                    }
                }
                .techBare()
            }

            if link.cameras.contains(where: { $0.isReady }) {
                Section {
                    HStack(spacing: 8) {
                        Button { link.recordAll(start: true) } label: {
                            Label("Start all", systemImage: "record.circle").frame(maxWidth: .infinity)
                        }
                        .techButton(.red)
                        Button { link.recordAll(start: false) } label: {
                            Label("Stop all", systemImage: "stop.circle").frame(maxWidth: .infinity)
                        }
                        .techOutlineButton(Tech.label)
                    }
                    .techBare()
                }
            }

            TechSection {
                Toggle("Connect my cameras when the app opens", isOn: $link.autoFind)
            } footer: {
                Text("A camera you have connected once is saved under My cameras. With this on, the app looks for them every time it opens, and they connect by themselves – no need to come to this page. The first one you save is the default: it is listed first, here and on the watch.")
            }

            TechSection {
                Toggle("Start and stop with the watch", isOn: $link.followWatch)
                Toggle("Send GPS to DJI cameras", isOn: $link.sendGPS)
            } footer: {
                Text("With the first one on, GAME ON-style starts work for the cameras too: starting a recording on the watch starts the connected cameras, ending it stops them (keep this app open or in the background). DJI cameras get the phone's GPS 10 times a second and put it in the video, as with DJI's own GPS remote.")
            }

            TechSection {
                DisclosureGroup("Bluetooth log (\(link.log.count))", isExpanded: $showLog) {
                    ScrollView {
                        Text(link.logText.isEmpty ? "Nothing yet." : link.logText)
                            .font(.system(size: 10, design: .monospaced))
                            .foregroundStyle(Color.white.opacity(0.85))
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textSelection(.enabled)
                    }
                    .frame(maxHeight: 300)
                    HStack {
                        ShareLink(item: link.logText) { Label("Share log", systemImage: "square.and.arrow.up") }
                        Spacer()
                        Button("Clear") { link.clearLog() }
                    }
                }
            } footer: {
                Text("If something does not work, share this log – it shows every byte the camera sent and got.")
            }
        }
        .techList()
        .navigationTitle("Action cameras")
        .onAppear { link.start() }
    }

    /// (1.35.8) The top one stands out: a strong signal, and well ahead of the next one.
    static func clearlyClosest(_ others: [CameraLink.Camera]) -> Bool {
        guard let first = others.first, !first.quiet, first.sortRSSI >= -62 else { return false }
        guard others.count > 1 else { return true }
        return others[1].quiet || first.sortRSSI - others[1].sortRSSI >= 8
    }
}

private struct CameraRow: View {
    @ObservedObject var cam: CameraLink.Camera
    var header: Text? = nil
    /// (1.35.8) the strongest signal among other people's cameras, and whether it is clearly the strongest
    var first = false
    var crowd = false
    var clear = false
    /// (1.36.1) my default camera, and whether there are several of mine to choose the default from
    var isDefault = false
    var canBeDefault = false
    private var closest: Bool { first && crowd && !cam.quiet }
    private let link = CameraLink.shared
    @State private var askFar = false
    @State private var renaming = false
    @State private var draft = ""

    /// 4 = right against the phone … 1 = far away
    private var bars: Int { cam.rssi >= -50 ? 4 : (cam.rssi >= -65 ? 3 : (cam.rssi >= -80 ? 2 : 1)) }
    private var nearText: String {
        switch bars {
        case 4: return String(localized: "Right here")
        case 3: return String(localized: "Near")
        case 2: return String(localized: "Further away")
        default: return String(localized: "Far away")
        }
    }
    private var waiting: Bool { ["found", "saved", "failed", "disconnected"].contains(cam.state) }

    var body: some View {
        TechSection(header: header, accent: cam.recording ? .red : (cam.isReady ? .green : (closest && clear ? Tech.orange : Tech.dim))) {
            HStack(spacing: 12) {
                Image(systemName: cam.brand == .dji ? "camera.fill" : "camera.aperture")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(cam.recording ? Color.black : Color.white.opacity(0.85))
                    .frame(width: 42, height: 42)
                    .background { ChamferShape(cut: 7).fill(cam.recording ? Color.red : Color.white.opacity(0.11)) }
                VStack(alignment: .leading, spacing: 3) {
                    if closest {
                        Text("NEAREST").font(Tech.mono(10, .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(clear ? Tech.orange : Tech.label, in: ChamferShape(cut: 3))
                    }
                    if isDefault {
                        Text("DEFAULT").font(Tech.mono(10, .heavy)).foregroundStyle(.black)
                            .padding(.horizontal, 5).padding(.vertical, 2)
                            .background(Tech.orange, in: ChamferShape(cut: 3))
                    }
                    HStack(spacing: 6) {
                        if cam.mine { Image(systemName: "star.fill").font(.system(size: 11, weight: .bold)).foregroundStyle(Tech.orange) }
                        // the end of the name is what tells two of the same model apart: never cut it off
                        Text(cam.title).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                            .lineLimit(1).minimumScaleFactor(0.75).truncationMode(.head)
                    }
                    if !cam.nick.isEmpty { Text(cam.name).font(Tech.mono(11)).foregroundStyle(Tech.label).lineLimit(1) }
                    Text(statusLine).font(.caption).foregroundStyle(stateColor)
                    // (1.19.3) what the camera says: resolution, card time / space left, heat
                    if cam.isReady, !cardLine.isEmpty {
                        Text(cardLine).font(.caption).foregroundStyle(cardLow ? Tech.orange : Tech.label)
                    }
                    if cam.hot {
                        Label("Camera is hot", systemImage: "thermometer.high").font(.caption.weight(.semibold)).foregroundStyle(.red)
                    }
                }
                Spacer()
                if cam.isReady, let b = cam.battery { Label("\(b)%", systemImage: "battery.75").font(Tech.mono(12, .semibold)).foregroundStyle(Tech.label) }
                if !cam.isReady, cam.state != "saved" { SignalBars(level: cam.quiet ? 0 : bars) }
                if cam.mine {
                    Menu {
                        if canBeDefault && !isDefault {
                            Button { link.makeDefault(cam) } label: { Label("Make this the default", systemImage: "star.circle") }
                        }
                        Button { draft = cam.nick; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                        Button(role: .destructive) { link.forgetCamera(cam) } label: { Label("Not my camera – forget it", systemImage: "trash") }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 16, weight: .bold)).foregroundStyle(Tech.label)
                            .frame(width: 34, height: 34).contentShape(Rectangle())
                    }
                    .accessibilityLabel("More")
                }
            }
            .opacity(cam.quiet && waiting ? 0.5 : 1)
            .alert("Name this camera", isPresented: $renaming) {
                TextField("Helmet, gun, chest…", text: $draft)
                Button("Save") { link.rename(cam, to: draft) }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Your own name for it. Leave it empty to use the camera's own name.")
            }
            if let code = cam.pairingCode, cam.state == "pairing" {
                // (1.35.8) the code tells my camera from the neighbour's
                Label("Your camera's screen now asks to allow the remote and shows code \(code). Nothing on your camera's screen? Then this is someone else's camera – cancel.", systemImage: "hand.tap")
                    .font(.footnote).foregroundStyle(Tech.orange)
            }
            if cam.state == "connecting" || cam.state == "pairing" {
                Button("Cancel", role: .destructive) { link.disconnect(cam) }
            }
            if cam.isReady {
                HStack(spacing: 8) {
                    Button { link.record(cam, start: !cam.recording) } label: {
                        Label(cam.recording ? "Stop" : "Record", systemImage: cam.recording ? "stop.fill" : "record.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .techButton(cam.recording ? Tech.label : .red)
                    if cam.brand == .gopro {
                        Button { link.hilight(cam) } label: {
                            Label("HiLight", systemImage: "star.fill").frame(maxWidth: .infinity)
                        }
                        .techOutlineButton(.yellow)
                    }
                }
                .techBare()
                Button("Disconnect", role: .destructive) { link.disconnect(cam) }
            } else if cam.state != "connecting" && cam.state != "pairing" {
                Button(cam.mine ? "Connect" : "This is my camera – connect") {
                    // (1.35.8) a stranger's camera with a weak signal, or not the nearest: ask first
                    // (only when there are several to choose from)
                    if !cam.mine && crowd && (cam.quiet || bars <= 2 || (!first && bars < 4)) { askFar = true } else { link.connect(cam) }
                }
                .confirmationDialog("Is this really your camera?", isPresented: $askFar, titleVisibility: .visible) {
                    Button("Connect anyway") { link.connect(cam) }
                    Button("Cancel", role: .cancel) {}
                } message: {
                    Text("Its signal is weak or another camera is nearer, so it may be someone else's. Hold the phone against your own camera and look again – yours comes to the top.")
                }
            }
            if cam.brand == .dji && cam.mine && (cam.state == "failed" || cam.state == "disconnected") {
                Button("Forget pairing and ask the camera again") { link.forget(cam); link.connect(cam) }
                    .font(.footnote)
            }
        }
    }

    private var cardLine: String {
        var parts: [String] = []
        if !cam.video.isEmpty { parts.append(cam.video) }
        if let s = cam.remainingSeconds, s > 0 { parts.append("\(Self.timeLeft(s)) left") }
        if let mb = cam.remainingMB, mb > 0 { parts.append(mb >= 1024 ? String(format: "%.1f GB free", Double(mb) / 1024) : "\(mb) MB free") }
        return parts.joined(separator: " · ")
    }

    /// Under 10 minutes of video left on the card.
    private var cardLow: Bool { (cam.remainingSeconds.map { $0 > 0 && $0 < 600 }) ?? false }

    static func timeLeft(_ s: Int) -> String {
        s >= 3600 ? "\(s / 3600) h \(String(format: "%02d", (s % 3600) / 60)) min" : "\(max(1, s / 60)) min"
    }

    private var statusLine: String {
        var parts: [String] = []
        parts.append(cam.recording ? "● REC \(Fmt.duration(Double(cam.recordSeconds)))" : stateText)
        if !cam.model.isEmpty { parts.append(cam.model) }
        if !cam.mode.isEmpty { parts.append(cam.mode) }
        if cam.isReady, !cam.lastReply.isEmpty { parts.append("last: \(cam.lastReply)") }
        return parts.joined(separator: " · ")
    }

    /// (1.35.8) how near it is, in words, while it is not connected
    private var signalText: String { cam.quiet ? String(localized: "No signal now – off or gone") : "\(nearText) · \(cam.rssi) dBm" }

    private var stateText: String {
        switch cam.state {
        case "saved": return String(localized: "Not found yet – is it on?")
        case "found": return signalText
        case "connecting": return String(localized: "Connecting…")
        case "pairing": return String(localized: "Waiting for the camera…")
        case "ready": return String(localized: "Connected")
        case "failed": return String(localized: "Did not connect – see the log") + " · " + signalText
        case "disconnected": return String(localized: "Disconnected") + " · " + signalText
        default: return cam.state
        }
    }

    private var stateColor: Color {
        switch cam.state {
        case "ready": return cam.recording ? .red : .green
        case "failed": return Tech.orange
        default: return Tech.label
        }
    }
}

/// (1.35.8) Signal strength as four bars: full = right against the phone.
private struct SignalBars: View {
    let level: Int
    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(1...4, id: \.self) { i in
                Rectangle()
                    .fill(i <= level ? (level >= 3 ? Color.green : Tech.orange) : Color.white.opacity(0.16))
                    .frame(width: 5, height: CGFloat(5 + i * 4))
            }
        }
        .accessibilityLabel("Signal")
        .accessibilityValue("\(level) / 4")
    }
}
