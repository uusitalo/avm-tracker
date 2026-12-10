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
                    .foregroundStyle(recorder.isRecording ? Color.yellow : Color.secondary)
                    .rotationEffect(.degrees(recorder.liveHeading ?? 0))
                VStack(alignment: .leading, spacing: 1) {
                    Text("iPhone compass").font(.headline)
                    Text(tr(statusLine)).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button(recorder.isRecording ? "Stop" : "Start") {
                    if recorder.isRecording {
                        recorder.stop()
                    } else {
                        recorder.requestPermission()
                        recorder.start()
                    }
                }
                .primaryGlassButton(recorder.isRecording ? Color.red : Color.yellow)
            }

            if recorder.isRecording {
                HStack {
                    if let h = recorder.liveHeading {
                        Text(String(format: "%03.0f°", h)).font(.title3.monospacedDigit().bold())
                    }
                    Text(tr(recorder.calibration)).font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    if let since = recorder.startedAt {
                        Text(since, style: .timer).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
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
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }

    private var statusLine: String {
        if recorder.isRecording {
            if let name = recorder.linkedName { return "Recording with \(name)" }
            return "Recording"
        }
        return withWatch ? "Starts with the watch" : "Off"
    }
}
