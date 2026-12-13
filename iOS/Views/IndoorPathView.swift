import SwiftUI

enum ActionMomentStyle {
    static func symbol(_ kind: String) -> String {
        switch kind {
        case "sprint": return "figure.run"
        case "push": return "bolt.fill"
        case "shots": return "scope"
        case "effort": return "heart.fill"
        case "quiet": return "pause.circle"
        default: return "star"
        }
    }
    static func color(_ kind: String) -> Color {
        switch kind {
        case "sprint": return .orange
        case "push": return .yellow
        case "shots": return .red
        case "effort": return .pink
        default: return .gray
        }
    }
}

/// The step path, fitted to the box, one colour per floor.
struct IndoorPathView: View {
    let points: [IndoorPoint]
    private let floorColors: [Color] = [.cyan, .orange, .green, .purple, .pink]

    var body: some View {
        Canvas { ctx, size in
            guard let minX = points.map(\.x).min(), let maxX = points.map(\.x).max(),
                  let minY = points.map(\.y).min(), let maxY = points.map(\.y).max() else { return }
            let span = max(maxX - minX, maxY - minY, 5)
            let scale = (min(size.width, size.height) - 24) / span
            let cx = (minX + maxX) / 2, cy = (minY + maxY) / 2
            func pt(_ p: IndoorPoint) -> CGPoint {
                CGPoint(x: size.width / 2 + (p.x - cx) * scale, y: size.height / 2 - (p.y - cy) * scale)
            }
            // 5 m grid
            var grid = Path()
            let step = 5 * scale
            if step > 6 {
                var x = size.width / 2 - ((cx.truncatingRemainder(dividingBy: 5)) * scale)
                while x > 0 { x -= step }
                while x < size.width { grid.move(to: CGPoint(x: x, y: 0)); grid.addLine(to: CGPoint(x: x, y: size.height)); x += step }
                var y = size.height / 2 + ((cy.truncatingRemainder(dividingBy: 5)) * scale)
                while y > 0 { y -= step }
                while y < size.height { grid.move(to: CGPoint(x: 0, y: y)); grid.addLine(to: CGPoint(x: size.width, y: y)); y += step }
                ctx.stroke(grid, with: .color(.gray.opacity(0.18)), lineWidth: 0.5)
            }
            var i = 1
            while i < points.count {
                let f = points[i].floor
                var path = Path()
                path.move(to: pt(points[i - 1]))
                while i < points.count && points[i].floor == f { path.addLine(to: pt(points[i])); i += 1 }
                let c = floorColors[((f % floorColors.count) + floorColors.count) % floorColors.count]
                ctx.stroke(path, with: .color(c), style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
            }
            if let a = points.first {
                let p = pt(a)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.green))
            }
            if let b = points.last {
                let p = pt(b)
                ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.red))
            }
        }
        .overlay(alignment: .bottomTrailing) {
            let floors = Set(points.map(\.floor)).sorted()
            if floors.count > 1 {
                HStack(spacing: 8) {
                    ForEach(floors, id: \.self) { f in
                        Label("Floor \(f >= 0 ? "+" : "")\(f)", systemImage: "square.fill")
                            .foregroundStyle(floorColors[((f % floorColors.count) + floorColors.count) % floorColors.count])
                    }
                }
                .font(Tech.mono(11, .semibold))
                .textCase(.uppercase)
                .padding(6)
            }
        }
    }
}
