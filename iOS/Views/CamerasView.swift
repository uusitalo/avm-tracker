import SwiftUI

/// (1.18.0) Action cameras: find, connect, record, HiLight, GPS – with the full Bluetooth log for testing.
struct CamerasView: View {
    @ObservedObject private var link = CameraLink.shared
    @State private var showLog = true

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
            ForEach(link.cameras) { cam in
                CameraRow(cam: cam)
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
}

private struct CameraRow: View {
    @ObservedObject var cam: CameraLink.Camera
    private let link = CameraLink.shared

    var body: some View {
        TechSection(accent: cam.recording ? .red : (cam.isReady ? .green : Tech.dim)) {
            HStack(spacing: 12) {
                Image(systemName: cam.brand == .dji ? "camera.fill" : "camera.aperture")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(cam.recording ? Color.black : Color.white.opacity(0.85))
                    .frame(width: 42, height: 42)
                    .background { ChamferShape(cut: 7).fill(cam.recording ? Color.red : Color.white.opacity(0.11)) }
                VStack(alignment: .leading, spacing: 3) {
                    Text(cam.name).font(.system(size: 16, weight: .bold)).foregroundStyle(.white).lineLimit(1)
                    Text(tr(statusLine)).font(.caption).foregroundStyle(stateColor)
                    // (1.19.3) what the camera says: resolution, card time / space left, heat
                    if cam.isReady, !cardLine.isEmpty {
                        Text(cardLine).font(.caption).foregroundStyle(cardLow ? Tech.orange : Tech.label)
                    }
                    if cam.hot {
                        Label("Camera is hot", systemImage: "thermometer.high").font(.caption.weight(.semibold)).foregroundStyle(.red)
                    }
                }
                Spacer()
                if let b = cam.battery { Label("\(b)%", systemImage: "battery.75").font(Tech.mono(12, .semibold)).foregroundStyle(Tech.label) }
            }
            if let code = cam.pairingCode, cam.state == "pairing" {
                Label("Allow the remote on the camera's screen (code \(code))", systemImage: "hand.tap")
                    .font(.footnote).foregroundStyle(Tech.orange)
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
                Button("Connect") { link.connect(cam) }
            }
            if cam.brand == .dji && (cam.state == "failed" || cam.state == "disconnected") {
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
        if !cam.lastReply.isEmpty { parts.append("last: \(cam.lastReply)") }
        return parts.joined(separator: " · ")
    }

    private var stateText: String {
        switch cam.state {
        case "found": return "Found (\(cam.rssi) dBm)"
        case "connecting": return "Connecting…"
        case "pairing": return "Waiting for the camera…"
        case "ready": return "Connected"
        case "failed": return "Did not connect – see the log"
        case "disconnected": return "Disconnected"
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
