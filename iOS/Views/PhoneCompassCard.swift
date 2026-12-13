import SwiftUI
import CoreLocation

/// Top of the session list: the iPhone compass recording.
struct PhoneCompassCard: View {
    @ObservedObject private var recorder = PhoneRecorder.shared
    @AppStorage(PhoneSettings.Keys.phoneCompass) private var withWatch = true

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 10) {
                Image(systemName: recorder.isRecording ? "location.north.circle.fill" : "location.north.circle")
                    .font(.title2)
                    .foregroundStyle(recorder.isRecording ? Tech.orange : Tech.label)
                    .rotationEffect(.degrees(recorder.liveHeading ?? 0))
                VStack(alignment: .leading, spacing: 2) {
                    Text("iPhone compass").font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    // Full size whenever it fits; made smaller only when it truly does not (a long linked name).
                    ViewThatFits(in: .horizontal) {
                        status.fixedSize()
                        status.minimumScaleFactor(0.7)
                    }
                }
                .layoutPriority(1)       // the words get the room before the spacer does
                Spacer(minLength: 0)
                Button(recorder.isRecording ? "Stop" : "Start") {
                    if recorder.isRecording {
                        recorder.stop()
                    } else {
                        recorder.requestPermission()
                        recorder.start()
                    }
                }
                .techButton(recorder.isRecording ? Color.red : Tech.orange, compact: true)
            }

            if recorder.isRecording {
                HStack {
                    if let h = recorder.liveHeading {
                        Text(String(format: "%03.0f°", h)).font(Tech.mono(20, .heavy)).foregroundStyle(.white)
                    }
                    Text(tr(recorder.calibration)).font(.caption).foregroundStyle(Tech.label)
                    Spacer()
                    if let since = recorder.startedAt {
                        Text(since, style: .timer).font(Tech.mono(13, .semibold)).foregroundStyle(Tech.label)
                    }
                }
            } else if withWatch && recorder.authorization != .authorizedAlways {
                Button {
                    recorder.requestPermission()
                } label: {
                    Label("Allow location “Always” so the watch can start it", systemImage: "location")
                        .font(.caption)
                }
            }

            Text("Phone upright in a chest pouch = best. Its forward direction is learned from your walking, so any way round works.")
                .font(.caption)
                .foregroundStyle(Tech.label)
        }
        .padding(.vertical, 2)
        .techRows(recorder.isRecording ? Tech.orange : Tech.dim)
    }

    private var status: some View {
        Text(tr(statusLine)).font(Tech.mono(11.5)).textCase(.uppercase)
            .foregroundStyle(recorder.isRecording ? Tech.orange : Tech.label)
            .lineLimit(1)
    }

    private var statusLine: String {
        if recorder.isRecording {
            if let name = recorder.linkedName { return "Recording with \(name)" }
            return "Recording"
        }
        return withWatch ? "Starts with the watch" : "Off"
    }
}
