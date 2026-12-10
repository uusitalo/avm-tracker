import SwiftUI

/// (1.18.0) Action cameras: find, connect, record, HiLight, GPS – with the full Bluetooth log for testing.
struct CamerasView: View {
    @ObservedObject private var link = CameraLink.shared
    @State private var showLog = true

    var body: some View {
        List {
            Section {
                HStack {
                    Label("Bluetooth", systemImage: "antenna.radiowaves.left.and.right")
                    Spacer()
                    Text(link.bluetooth).foregroundStyle(.secondary).lineLimit(1)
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
                Section { Text("No cameras found yet.").foregroundStyle(.secondary) }
            }
            ForEach(link.cameras) { cam in
                CameraRow(cam: cam)
            }

            if link.cameras.contains(where: { $0.isReady }) {
                Section {
                    HStack(spacing: 10) {
                        Button { link.recordAll(start: true) } label: {
                            Label("Start all", systemImage: "record.circle").frame(maxWidth: .infinity)
                        }
                        .primaryGlassButton(.red)
                        Button { link.recordAll(start: false) } label: {
                            Label("Stop all", systemImage: "stop.circle").frame(maxWidth: .infinity)
                        }
                        .secondaryGlassButton()
                    }
                    .listRowBackground(Color.clear)
                }
            }

            Section {
                Toggle("Start and stop with the watch", isOn: $link.followWatch)
                Toggle("Send GPS to DJI cameras", isOn: $link.sendGPS)
            } footer: {
                Text("With the first one on, GAME ON-style starts work for the cameras too: starting a recording on the watch starts the connected cameras, ending it stops them (keep this app open or in the background). DJI cameras get the phone's GPS 10 times a second and put it in the video, as with DJI's own GPS remote.")
            }

            Section {
                DisclosureGroup("Bluetooth log (\(link.log.count))", isExpanded: $showLog) {
                    ScrollView {
                        Text(link.logText.isEmpty ? "Nothing yet." : link.logText)
                            .font(.system(size: 10, design: .monospaced))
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
        .navigationTitle("Action cameras")
        .onAppear { link.start() }
    }
}

private struct CameraRow: View {
    @ObservedObject var cam: CameraLink.Camera
    private let link = CameraLink.shared

    var body: some View {
        Section {
            HStack(spacing: 12) {
                Image(systemName: cam.brand == .dji ? "camera.fill" : "camera.aperture")
                    .font(.title3)
                    .foregroundStyle(.white)
                    .frame(width: 40, height: 40)
                    .background { RoundedRectangle(cornerRadius: 11, style: .continuous).fill(cam.recording ? Color.red : Color.gray.opacity(0.5)) }
                VStack(alignment: .leading, spacing: 2) {
                    Text(cam.name).font(.headline).lineLimit(1)
                    Text(tr(statusLine)).font(.caption).foregroundStyle(stateColor)
                    // (1.19.3) what the camera says: resolution, card time / space left, heat
                    if cam.isReady, !cardLine.isEmpty {
                        Text(cardLine).font(.caption).foregroundStyle(cardLow ? Color.orange : Color.secondary)
                    }
                    if cam.hot {
                        Label("Camera is hot", systemImage: "thermometer.high").font(.caption.weight(.semibold)).foregroundStyle(.red)
                    }
                }
                Spacer()
                if let b = cam.battery { Label("\(b)%", systemImage: "battery.75").font(.caption).foregroundStyle(.secondary) }
            }
            if let code = cam.pairingCode, cam.state == "pairing" {
                Label("Allow the remote on the camera's screen (code \(code))", systemImage: "hand.tap")
                    .font(.footnote).foregroundStyle(.orange)
            }
            if cam.isReady {
                HStack(spacing: 10) {
                    Button { link.record(cam, start: !cam.recording) } label: {
                        Label(cam.recording ? "Stop" : "Record", systemImage: cam.recording ? "stop.fill" : "record.circle")
                            .frame(maxWidth: .infinity)
                    }
                    .primaryGlassButton(cam.recording ? .gray : .red)
                    if cam.brand == .gopro {
                        Button { link.hilight(cam) } label: {
                            Label("HiLight", systemImage: "star.fill").frame(maxWidth: .infinity)
                        }
                        .secondaryGlassButton()
                    }
                }
                .listRowBackground(Color.clear)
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
        case "failed": return .orange
        default: return .secondary
        }
    }
}
