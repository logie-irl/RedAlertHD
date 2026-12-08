import SwiftUI

/// The main-menu backdrop: a drifting star-field, the limb of a planet, a patrol of ships in
/// silhouette and a slow red pulse. Drawn in code; holds still under Reduce Motion.
struct StarfieldBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState
    @AppStorage(Palette.saveEnergyKey) private var saveEnergy = true

    private struct Star {
        var x: Double
        var y: Double
        var size: Double
        var depth: Double
    }

    private static let stars: [Star] = {
        var seed: UInt64 = 0x5EED_1234
        func next() -> Double {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Double((seed >> 33) % 100_000) / 100_000
        }
        var out: [Star] = []
        for _ in 0..<260 {
            let depth = 0.25 + next() * 0.75
            out.append(Star(x: next(), y: next(), size: 0.6 + depth * 1.8, depth: depth))
        }
        return out
    }()

    var body: some View {
        let rate = Palette.frameRate(saving: saveEnergy, active: windowState != .inactive, full: 30)
        TimelineView(.animation(minimumInterval: 1.0 / Double(rate), paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = reduceMotion ? 5.0 : timeline.date.timeIntervalSinceReferenceDate
                draw(&ctx, size: size, t: t)
            }
        }
        .background(Color(red: 0.015, green: 0.02, blue: 0.05))
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = Double(size.width), h = Double(size.height)
        // Stars drift slowly to the left; nearer ones move faster.
        for s in StarfieldBackdrop.stars {
            var x = (s.x - t * 0.004 * s.depth).truncatingRemainder(dividingBy: 1)
            if x < 0 { x += 1 }
            let twinkle = 0.55 + 0.45 * sin(t * (0.6 + s.depth) + s.x * 40)
            let rect = CGRect(x: x * w, y: s.y * h, width: s.size, height: s.size)
            ctx.fill(Path(ellipseIn: rect), with: .color(Color.white.opacity(0.25 + 0.6 * s.depth * twinkle)))
        }
        // The planet's limb, lower right, with a thin lit edge.
        let radius = h * 0.95
        let centre = CGPoint(x: w * 0.92, y: h + radius * 0.62)
        let planet = Path(ellipseIn: CGRect(x: centre.x - radius, y: centre.y - radius, width: radius * 2, height: radius * 2))
        ctx.fill(planet, with: .radialGradient(
            Gradient(colors: [Color(red: 0.32, green: 0.12, blue: 0.10), Color(red: 0.10, green: 0.04, blue: 0.05)]),
            center: CGPoint(x: centre.x - radius * 0.3, y: centre.y - radius * 0.7), startRadius: radius * 0.2, endRadius: radius * 1.1))
        ctx.stroke(planet, with: .color(Color(red: 1.0, green: 0.45, blue: 0.35).opacity(0.55)), lineWidth: 2)
        // A patrol crossing left to right, far off.
        let patrol: [(dx: Double, dy: Double, scale: Double)] = [(0, 0, 1.0), (-70, 26, 0.6), (-64, -30, 0.6), (-140, 4, 0.45)]
        let span = w + 400
        let lead = (t * 14).truncatingRemainder(dividingBy: span) - 200
        for p in patrol {
            let origin = CGPoint(x: lead + p.dx, y: h * 0.30 + p.dy + sin(t * 0.3 + p.dx) * 4)
            ctx.fill(hull(at: origin, scale: p.scale), with: .color(Color(red: 0.03, green: 0.04, blue: 0.07)))
            ctx.stroke(hull(at: origin, scale: p.scale), with: .color(Color(red: 0.9, green: 0.3, blue: 0.28).opacity(0.55)), lineWidth: 1)
        }
        // The alert: a slow red pulse from the top edge.
        let pulse = 0.10 + 0.08 * (0.5 + 0.5 * sin(t * 1.6))
        ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: h)), with: .linearGradient(
            Gradient(colors: [Color(red: 0.9, green: 0.1, blue: 0.08).opacity(pulse), Color.clear]),
            startPoint: CGPoint(x: w / 2, y: 0), endPoint: CGPoint(x: w / 2, y: h * 0.55)))
    }

    /// A long wedge of a ship, nose to the right.
    private func hull(at o: CGPoint, scale s: Double) -> Path {
        let points: [(Double, Double)] = [(60, 0), (20, -9), (-20, -12), (-48, -22), (-40, -6), (-56, 0), (-40, 6), (-48, 22), (-20, 12), (20, 9)]
        var path = Path()
        for (i, p) in points.enumerated() {
            let q = CGPoint(x: o.x + p.0 * s, y: o.y + p.1 * s)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        return path
    }
}
