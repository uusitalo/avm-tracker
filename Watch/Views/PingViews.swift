import SwiftUI
import WatchKit

// (1.33.0) Pings: a quick call to the team – Contact, Need help, Regroup – shown on teammates' watches with where you are.

/// "80 m · 2h" (clock direction when the iPhone compass gives the facing, else N/NE/E…)
func pingWhere(distance d: Double, bearing: Double, heading: Double?) -> String {
    let dist = d >= 1000 ? String(format: "%.1f km", d / 1000) : "\(Int(d.rounded())) m"
    if let h = heading {
        var rel = (bearing - h).truncatingRemainder(dividingBy: 360)
        if rel < 0 { rel += 360 }
        var clock = Int((rel / 30).rounded()) % 12
        if clock == 0 { clock = 12 }
        return "\(dist) · \(clock)h"
    }
    let names = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]
    return "\(dist) \(names[Int((bearing / 45).rounded()) % 8])"
}

/// The three calls, big enough to hit with gloves.
struct PingPicker: View {
    @Environment(\.dismiss) private var dismiss
    var sent: (PingKind) -> Void

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                ForEach(PingKind.atMe) { k in
                    Button {
                        sent(k)
                        dismiss()
                    } label: {
                        Label(k.title, systemImage: k.symbol)
                            .font(.system(.headline, design: .rounded))
                            .frame(maxWidth: .infinity, minHeight: 44)
                    }
                    .tint(k.color)
                    .buttonStyle(.borderedProminent)
                }
                Text("Your teammates' watches buzz and show where you are.")
                    .font(.caption2).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
        }
        .navigationTitle("Ping team")
    }
}

/// A new ping from a teammate, big on whatever page is showing, for 6 seconds (tap to close).
struct PingAlertOverlay: View {
    @ObservedObject private var radar = TeamRadar.shared

    var body: some View {
        if let p = radar.alert, let k = PingKind(rawValue: p.kind) {
            VStack(spacing: 2) {
                Image(systemName: k.symbol).font(.system(size: 28, weight: .bold))
                Text(p.name).font(.system(.headline, design: .rounded)).lineLimit(1)
                Text(k.title).font(.system(.subheadline, design: .rounded).bold())
                Text(pingWhere(distance: p.distance, bearing: p.bearing, heading: radar.heading))
                    .font(.caption2).monospacedDigit()
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 12).padding(.vertical, 8)
            .background(RoundedRectangle(cornerRadius: 16).fill(k.color.opacity(0.92)))
            .shadow(radius: 6)
            .onTapGesture { withAnimation { radar.alert = nil } }
            .task(id: p.id) {
                try? await Task.sleep(nanoseconds: 6_000_000_000)
                if radar.alert?.id == p.id { withAnimation { radar.alert = nil } }
            }
            .transition(.scale.combined(with: .opacity))
        }
    }
}
