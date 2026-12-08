import SwiftUI

/// Animated main-menu backdrop in black silhouette: British biplanes and German triplanes
/// swooping across a smoky dusk sky, smoke rising from the battlefield, distant gun flashes,
/// and the occasional artillery shell streaking down to burst in a bright, swelling fireball
/// (a nod to arcade missile-defence games). Entirely procedural (original art).
/// Honours Reduce Motion with a still frame.
struct MenuBackdrop: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.controlActiveState) private var windowState
    @AppStorage(Palette.saveEnergyKey) private var saveEnergy = true
    /// True where the backdrop sits dimmed behind another screen: it then moves at a crawl.
    var dimmed = false

    private static let ink = Color(red: 0.02, green: 0.02, blue: 0.02)

    var body: some View {
        // Thirty frames a second is plenty for drifting smoke and distant aircraft; fifteen when saving
        // energy or when it is only a dimmed background; next to nothing when the window is not in front.
        let rate = Palette.frameRate(saving: saveEnergy || dimmed, active: windowState != .inactive, full: 30)
        TimelineView(.animation(minimumInterval: 1.0 / Double(rate), paused: reduceMotion)) { timeline in
            Canvas { ctx, size in
                let t = reduceMotion ? 7.0 : timeline.date.timeIntervalSinceReferenceDate
                draw(&ctx, size: size, t: t)
            }
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }

    /// Deterministic pseudo-random number in 0..<1 for (n, salt), so the scene is stable.
    private static func rnd(_ n: Int, _ salt: Int) -> Double {
        var z = UInt64(bitPattern: Int64(n &* 7919 &+ salt &* 104_729)) &+ 0x9E3779B97F4A7C15
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        z ^= z >> 31
        return Double(z % 1_000_000) / 1_000_000
    }

    /// Gently rolling ground line.
    private static func groundY(_ x: Double, horizon: Double) -> Double {
        horizon + 6 + 7 * sin(x * 0.0041 + 0.7) + 3 * sin(x * 0.0127 + 2.1)
    }

    // MARK: Artillery strikes

    private struct Strike {
        let start: CGPoint
        let target: CGPoint
        let launch: Double      // time the shell appears
        let flight: Double      // seconds in the air
        let size: Double        // fireball radius
    }

    private static let strikePeriod = 5.5
    private static let explosionLength = 1.6

    /// Shells whose flight or explosion overlaps time t.
    private static func strikes(near t: Double, w: Double, horizon: Double) -> [Strike] {
        let cycle = Int(floor(t / strikePeriod))
        var out: [Strike] = []
        for c in (cycle - 1)...cycle {
            let count = 1 + (rnd(c, 1) > 0.55 ? 1 : 0) + (rnd(c, 2) > 0.85 ? 1 : 0)
            for i in 0..<count {
                let tx = w * (0.06 + 0.88 * rnd(c, 20 + i))
                let sx = tx + (rnd(c, 30 + i) - 0.5) * w * 0.7
                out.append(Strike(start: CGPoint(x: sx, y: -30),
                                  target: CGPoint(x: tx, y: groundY(tx, horizon: horizon) - 4),
                                  launch: Double(c) * strikePeriod + rnd(c, 10 + i) * 2.2,
                                  flight: 1.0 + rnd(c, 40 + i) * 0.5,
                                  size: 70 + rnd(c, 50 + i) * 60))
            }
        }
        return out
    }

    // MARK: Scene

    private func draw(_ ctx: inout GraphicsContext, size: CGSize, t: Double) {
        let w = Double(size.width), h = Double(size.height)
        let horizon: Double = h * 0.78
        let strikes = Self.strikes(near: t, w: w, horizon: horizon)

        // How bright the sky is lit by bursting shells right now (0...1).
        var light = 0.0
        for s in strikes {
            let e = t - s.launch - s.flight
            if e >= 0 && e < 0.6 { light = max(light, 1 - e / 0.6) }
        }

        // Sky: smoky dusk fading to black at the top.
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .linearGradient(Gradient(colors: [Color(red: 0.03, green: 0.03, blue: 0.03),
                                                         Color(red: 0.13, green: 0.12, blue: 0.10),
                                                         Color(red: 0.30, green: 0.24, blue: 0.16)]),
                                       startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
        if light > 0 {
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .linearGradient(Gradient(colors: [.clear, Color(red: 1, green: 0.72, blue: 0.4).opacity(0.32 * light)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
        }

        // Distant gun flashes (dim, constant rumble beyond the horizon).
        for k in 0..<5 {
            let phase = (t * 0.17 + Double(k) * 0.379).truncatingRemainder(dividingBy: 1)
            guard phase < 0.05 else { continue }
            let strength: Double = 1 - phase / 0.05
            let x: Double = w * (0.1 + Double((k * 47) % 80) / 100)
            let r: Double = w * 0.16
            ctx.fill(Path(ellipseIn: CGRect(x: x - r, y: horizon - r * 0.45, width: r * 2, height: r * 0.9)),
                     with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.75, blue: 0.4).opacity(0.28 * strength), .clear]),
                                           center: CGPoint(x: x, y: horizon), startRadius: 0, endRadius: r))
        }

        drawSmoke(&ctx, w: w, h: h, horizon: horizon, t: t, strikes: strikes)
        drawPlanes(&ctx, w: w, h: h, t: t)
        drawShellsAndBursts(&ctx, strikes: strikes, t: t)
        drawForeground(&ctx, w: w, h: h, horizon: horizon)

        // Vignette.
        ctx.fill(Path(CGRect(origin: .zero, size: size)),
                 with: .radialGradient(Gradient(colors: [.clear, Color.black.opacity(0.65)]),
                                       center: CGPoint(x: w * 0.55, y: h * 0.55),
                                       startRadius: CGFloat(min(w, h) * 0.35), endRadius: CGFloat(max(w, h) * 0.8)))
    }

    // MARK: Smoke

    private func drawSmoke(_ ctx: inout GraphicsContext, w: Double, h: Double, horizon: Double, t: Double, strikes: [Strike]) {
        ctx.drawLayer { layer in
            layer.addFilter(.blur(radius: 14))
            let plumes: [(x: Double, drift: Double, rate: Double)] = [(0.13, 0.9, 1.0), (0.36, 0.6, 0.8), (0.61, 1.1, 1.15), (0.85, 0.7, 0.9)]
            for (k, plume) in plumes.enumerated() {
                let bx: Double = w * plume.x
                let by: Double = Self.groundY(bx, horizon: horizon)
                let flicker: Double = 0.75 + 0.25 * sin(t * 9 + Double(k) * 2.1) * sin(t * 3.7 + Double(k))
                layer.fill(Path(ellipseIn: CGRect(x: bx - 40, y: by - 26, width: 80, height: 40)),
                           with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.45, blue: 0.12).opacity(0.45 * flicker), .clear]),
                                                 center: CGPoint(x: bx, y: by), startRadius: 0, endRadius: 40))
                let count = 14
                let life: Double = 16.0 / plume.rate
                for j in 0..<count {
                    let age: Double = (t + Double(j) * life / Double(count) + Double(k) * 3.3).truncatingRemainder(dividingBy: life) / life
                    let rise: Double = age * h * 0.62
                    let sway: Double = sin(age * 5 + Double(k) + t * 0.3) * 14 * age
                    let spread: Double = age * age * w * 0.12 * plume.drift
                    let r: Double = 16 + age * 95
                    let fadeIn: Double = age < 0.08 ? age / 0.08 : 1
                    let opacity: Double = fadeIn * (1 - age) * 0.85
                    let shade: Double = 0.05 + 0.10 * (1 - age)
                    layer.fill(Path(ellipseIn: CGRect(x: bx + spread + sway - r, y: by - rise - r * 0.8, width: r * 2, height: r * 1.6)),
                               with: .color(Color(red: shade * 1.05, green: shade, blue: shade * 0.9).opacity(opacity)))
                }
            }
            // Smoke left behind by recent shell bursts.
            for s in strikes {
                let e: Double = t - s.launch - s.flight
                guard e > 0.2 && e < 5 else { continue }
                let age: Double = (e - 0.2) / 4.8
                for j in 0..<3 {
                    let r: Double = s.size * (0.3 + age * 0.6) * (1 - Double(j) * 0.2)
                    let y: Double = Double(s.target.y) - age * 140 - Double(j) * 26
                    layer.fill(Path(ellipseIn: CGRect(x: Double(s.target.x) - r + Double(j) * 9, y: y - r * 0.7, width: r * 2, height: r * 1.4)),
                               with: .color(Color(white: 0.07).opacity(0.75 * (1 - age))))
                }
            }
        }
    }

    // MARK: Shells and bursts

    private func drawShellsAndBursts(_ ctx: inout GraphicsContext, strikes: [Strike], t: Double) {
        for s in strikes {
            let tau: Double = t - s.launch
            guard tau >= 0 else { continue }
            if tau < s.flight {
                // Incoming shell: a glowing head with a fading trail back towards where it came from.
                let f: Double = tau / s.flight
                let hx: Double = Double(s.start.x) + (Double(s.target.x) - Double(s.start.x)) * f
                let hy: Double = Double(s.start.y) + (Double(s.target.y) - Double(s.start.y)) * f
                let tailF: Double = max(0, f - 0.35)
                let tx: Double = Double(s.start.x) + (Double(s.target.x) - Double(s.start.x)) * tailF
                let ty: Double = Double(s.start.y) + (Double(s.target.y) - Double(s.start.y)) * tailF
                var trail = Path()
                trail.move(to: CGPoint(x: tx, y: ty))
                trail.addLine(to: CGPoint(x: hx, y: hy))
                ctx.stroke(trail, with: .linearGradient(Gradient(colors: [.clear, Color(red: 1, green: 0.78, blue: 0.45).opacity(0.85)]),
                                                        startPoint: CGPoint(x: tx, y: ty), endPoint: CGPoint(x: hx, y: hy)),
                           style: StrokeStyle(lineWidth: 2, lineCap: .round))
                ctx.fill(Path(ellipseIn: CGRect(x: hx - 9, y: hy - 9, width: 18, height: 18)),
                         with: .radialGradient(Gradient(colors: [Color.white, Color(red: 1, green: 0.8, blue: 0.4).opacity(0.6), .clear]),
                                               center: CGPoint(x: hx, y: hy), startRadius: 0, endRadius: 9))
            } else {
                // Burst: a fireball that swells then collapses, with a white-hot core.
                let e: Double = tau - s.flight
                guard e < Self.explosionLength else { continue }
                let p: Double = e / Self.explosionLength
                let swell: Double = p < 0.35 ? sin(p / 0.35 * .pi / 2) : cos((p - 0.35) / 0.65 * .pi / 2)
                let r: Double = s.size * max(swell, 0.02)
                let c = s.target
                let heat: Double = 1 - p
                ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r * 2.2, y: Double(c.y) - r * 1.6, width: r * 4.4, height: r * 3.2)),
                         with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.6, blue: 0.25).opacity(0.35 * heat), .clear]),
                                               center: c, startRadius: 0, endRadius: CGFloat(r * 2.2)))
                ctx.fill(Path(ellipseIn: CGRect(x: Double(c.x) - r, y: Double(c.y) - r, width: r * 2, height: r * 2)),
                         with: .radialGradient(Gradient(colors: [Color.white.opacity(0.95 * heat + 0.05),
                                                                 Color(red: 1, green: 0.85, blue: 0.45).opacity(0.9 * heat),
                                                                 Color(red: 0.95, green: 0.4, blue: 0.1).opacity(0.7 * heat),
                                                                 .clear]),
                                               center: c, startRadius: 0, endRadius: CGFloat(r)))
                // A ring of thrown earth silhouetted against the light.
                if p < 0.6 {
                    for k in 0..<9 {
                        let a: Double = Double(k) / 9 * .pi + .pi + Self.rnd(Int(s.launch * 10), k) * 0.3
                        let d: Double = r * (0.6 + p * 0.9)
                        let px: Double = Double(c.x) + cos(a) * d
                        let py: Double = Double(c.y) + sin(a) * d * 0.9
                        let cr: Double = 2.4 + Self.rnd(Int(s.launch * 10), 20 + k) * 3
                        ctx.fill(Path(ellipseIn: CGRect(x: px - cr, y: py - cr, width: cr * 2, height: cr * 2)), with: .color(Self.ink))
                    }
                }
            }
        }
    }

    // MARK: Planes

    private enum Nation { case british, german }

    private func drawPlanes(_ ctx: inout GraphicsContext, w: Double, h: Double, t: Double) {
        // (period, time offset, altitude, dive depth, size, flying right?, nation, part of the pass in which it fires)
        let flights: [(Double, Double, Double, Double, Double, Bool, Nation, ClosedRange<Double>?)] = [
            (19, 0.0, 0.26, 0.10, 1.0, true, .german, nil),            // a dogfight: the triplane is chased...
            (19, -2.7, 0.27, 0.10, 1.0, true, .british, 0.10...0.90),  // ...by a Camel a few lengths behind, firing bursts
            (24, 6, 0.150, 0.05, 0.6, false, .british, 0.22...0.46),   // a head-on pass higher up: both fire as they close,
            (24, 6, 0.185, 0.05, 0.6, true, .german, 0.22...0.46),     // then slip past above and below each other
            (23, 15, 0.38, 0.13, 0.8, false, .german, nil),
            (31, 4, 0.09, 0.04, 0.45, true, .british, nil)
        ]
        for (period, offset, altitude, dip, size, rightward, nation, fireWindow) in flights {
            let p: Double = ((t + offset) / period + 100).truncatingRemainder(dividingBy: 1)
            let u: Double = rightward ? p : 1 - p
            let x: Double = -0.15 * w + u * 1.3 * w
            // A swoop: dive in the middle of the pass, then climb away, with a weave of its own.
            let weave: Double = offset * 1.7
            let y: Double = h * altitude + h * dip * sin(p * .pi) + h * 0.02 * sin(p * .pi * 5 + weave)
            let dy: Double = h * dip * .pi * cos(p * .pi) + h * 0.02 * .pi * 5 * cos(p * .pi * 5 + weave)
            let angle: Double = atan2(dy, 1.3 * w) * (rightward ? 1 : -1)
            let scale: Double = size * min(w, 1400) / 1400 * 1.6
            // Short bursts, not a continuous stream.
            let inWindow = fireWindow.map { $0.contains(p) } ?? false
            let firing = inWindow && sin(t * 2.3 + offset) > 0.25
            plane(&ctx, nation, at: CGPoint(x: x, y: y), scale: scale, angle: angle, facingRight: rightward, t: t, firing: firing)
        }
    }

    private func plane(_ ctx: inout GraphicsContext, _ nation: Nation, at p: CGPoint, scale s: Double,
                       angle: Double, facingRight: Bool, t: Double, firing: Bool = false) {
        var g = ctx
        g.translateBy(x: p.x, y: p.y)
        g.rotate(by: .radians(angle))
        g.scaleBy(x: facingRight ? s : -s, y: s)

        if firing {
            // Twin guns over the engine: a flickering muzzle flash and tracer rounds streaking ahead.
            let flick = (sin(t * 47) + 1) / 2
            let tracer = Color(red: 1.0, green: 0.86, blue: 0.45)
            for k in 0..<4 {
                let d = ((t * 5.5 + Double(k) * 0.25).truncatingRemainder(dividingBy: 1)) * 150 + 38
                var dash = Path()
                dash.move(to: CGPoint(x: d, y: -4.5)); dash.addLine(to: CGPoint(x: d + 11, y: -4.5))
                g.stroke(dash, with: .color(tracer.opacity(0.9 - d / 260)), style: StrokeStyle(lineWidth: 1.1, lineCap: .round))
            }
            if flick > 0.35 {
                let r = 3.0 + flick * 3.5
                var star = Path()
                for i in 0..<8 {
                    let a = Double(i) / 8 * 2 * .pi
                    let rr = i % 2 == 0 ? r : r * 0.4
                    let pt = CGPoint(x: 35 + cos(a) * rr * 1.4, y: -4.5 + sin(a) * rr)
                    if i == 0 { star.move(to: pt) } else { star.addLine(to: pt) }
                }
                star.closeSubpath()
                g.fill(star, with: .color(Color(red: 1.0, green: 0.78, blue: 0.28).opacity(0.95)))
                g.fill(Path(ellipseIn: CGRect(x: 33.5, y: -6, width: 3.4, height: 3)), with: .color(.white.opacity(0.9)))
            }
        }

        var body = Path()
        var struts = Path()
        switch nation {
        case .british:
            // Camel-style biplane: long humped fuselage, two wings.
            body.move(to: CGPoint(x: 30, y: -3)); body.addLine(to: CGPoint(x: 33, y: 0)); body.addLine(to: CGPoint(x: 30, y: 4))
            body.addLine(to: CGPoint(x: 6, y: 5)); body.addLine(to: CGPoint(x: -30, y: 2)); body.addLine(to: CGPoint(x: -32, y: -1))
            body.addLine(to: CGPoint(x: -8, y: -4)); body.addLine(to: CGPoint(x: 0, y: -7)); body.addLine(to: CGPoint(x: 8, y: -5))
            body.closeSubpath()
            body.addRoundedRect(in: CGRect(x: -6, y: -16, width: 26, height: 3.2), cornerSize: CGSize(width: 1.5, height: 1.5))
            body.addRoundedRect(in: CGRect(x: -3, y: 4, width: 22, height: 2.8), cornerSize: CGSize(width: 1.2, height: 1.2))
            body.move(to: CGPoint(x: -26, y: -1)); body.addQuadCurve(to: CGPoint(x: -36, y: -10), control: CGPoint(x: -30, y: -11))
            body.addLine(to: CGPoint(x: -34, y: 0)); body.closeSubpath()
            body.addRect(CGRect(x: -36, y: 0, width: 12, height: 2))
            for sx in [0.0, 14.0] { struts.move(to: CGPoint(x: sx, y: -13)); struts.addLine(to: CGPoint(x: sx + 1, y: 4)) }
        case .german:
            // Fokker-style triplane: short deep fuselage, three stacked wings, triangular tail.
            body.move(to: CGPoint(x: 26, y: -4)); body.addLine(to: CGPoint(x: 29, y: 0)); body.addLine(to: CGPoint(x: 26, y: 5))
            body.addLine(to: CGPoint(x: 4, y: 6)); body.addLine(to: CGPoint(x: -26, y: 2)); body.addLine(to: CGPoint(x: -28, y: -1))
            body.addLine(to: CGPoint(x: -6, y: -5)); body.addLine(to: CGPoint(x: 2, y: -8)); body.addLine(to: CGPoint(x: 8, y: -5))
            body.closeSubpath()
            body.addRoundedRect(in: CGRect(x: -2, y: -19, width: 20, height: 3), cornerSize: CGSize(width: 1.4, height: 1.4))
            body.addRoundedRect(in: CGRect(x: 0, y: -10, width: 18, height: 2.8), cornerSize: CGSize(width: 1.3, height: 1.3))
            body.addRoundedRect(in: CGRect(x: 1, y: 5, width: 16, height: 2.6), cornerSize: CGSize(width: 1.2, height: 1.2))
            body.move(to: CGPoint(x: -22, y: -1)); body.addLine(to: CGPoint(x: -30, y: -11)); body.addLine(to: CGPoint(x: -32, y: 0))
            body.closeSubpath()
            body.addRect(CGRect(x: -32, y: 0, width: 11, height: 2))
            for sx in [4.0, 13.0] { struts.move(to: CGPoint(x: sx, y: -17)); struts.addLine(to: CGPoint(x: sx + 1, y: 5)) }
        }
        // Undercarriage and wheel.
        body.addEllipse(in: CGRect(x: 9, y: 11, width: 6, height: 6))
        struts.move(to: CGPoint(x: 8, y: 5)); struts.addLine(to: CGPoint(x: 12, y: 12))
        struts.move(to: CGPoint(x: 18, y: 5)); struts.addLine(to: CGPoint(x: 12, y: 12))
        g.fill(body, with: .color(Self.ink))
        g.stroke(struts, with: .color(Self.ink), lineWidth: 1.2)

        // National markings: the one splash of colour on the silhouettes.
        switch nation {
        case .british:
            let c = CGPoint(x: -12, y: 0.5)
            for (r, col) in [(3.4, Color(red: 0.15, green: 0.25, blue: 0.6)), (2.3, Color.white), (1.2, Color(red: 0.75, green: 0.12, blue: 0.12))] {
                g.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)), with: .color(col))
            }
            // Rudder stripes.
            let colours = [Color(red: 0.15, green: 0.25, blue: 0.6), Color.white, Color(red: 0.75, green: 0.12, blue: 0.12)]
            for (i, col) in colours.enumerated() {
                g.fill(Path(CGRect(x: -35 + Double(i) * 1.6, y: -7, width: 1.6, height: 6)), with: .color(col))
            }
        case .german:
            for c in [CGPoint(x: -12, y: 0), CGPoint(x: -28, y: -4)] {
                g.fill(Path(CGRect(x: c.x - 3.2, y: c.y - 3.2, width: 6.4, height: 6.4)), with: .color(.white))
                var cross = Path()
                cross.addRect(CGRect(x: c.x - 0.9, y: c.y - 2.8, width: 1.8, height: 5.6))
                cross.addRect(CGRect(x: c.x - 2.8, y: c.y - 0.9, width: 5.6, height: 1.8))
                g.fill(cross, with: .color(Self.ink))
            }
        }

        // Spinning propeller: a faint disc that shimmers.
        let nose: Double = nation == .british ? 33 : 29
        let shimmer: Double = 0.25 + 0.15 * sin(t * 40)
        g.fill(Path(ellipseIn: CGRect(x: nose, y: -11, width: 3, height: 22)), with: .color(Self.ink.opacity(shimmer)))
    }

    // MARK: Foreground

    private func drawForeground(_ ctx: inout GraphicsContext, w: Double, h: Double, horizon: Double) {
        // Rolling ground.
        var ground = Path()
        ground.move(to: CGPoint(x: 0, y: h))
        var gx = 0.0
        while gx <= w + 12 {
            ground.addLine(to: CGPoint(x: gx, y: Self.groundY(gx, horizon: horizon)))
            gx += 12
        }
        ground.addLine(to: CGPoint(x: w, y: h))
        ground.closeSubpath()
        ctx.fill(ground, with: .color(Self.ink))

        // Shattered trees of different kinds at irregular, natural spacing.
        var x = 20.0
        var i = 0
        while x < w {
            let kind = Int(Self.rnd(i, 1) * 5)
            let height: Double = 45 + Self.rnd(i, 2) * 85
            let lean: Double = (Self.rnd(i, 3) - 0.5) * 0.5
            tree(&ctx, kind: kind, root: CGPoint(x: x, y: Self.groundY(x, horizon: horizon) + 2), height: height, lean: lean, seed: i)
            // Clumps and open stretches: mostly 40–110 px apart, sometimes a wide gap.
            x += Self.rnd(i, 4) < 0.18 ? 160 + Self.rnd(i, 5) * 180 : 38 + Self.rnd(i, 6) * 75
            i += 1
        }

        // Wire pickets at irregular intervals, with coiled wire between them.
        var pickets = Path()
        var px = 8.0
        var k = 0
        while px < w {
            let base: Double = Self.groundY(px, horizon: horizon)
            pickets.move(to: CGPoint(x: px, y: base))
            pickets.addLine(to: CGPoint(x: px + (Self.rnd(k, 7) - 0.5) * 4, y: base - 16 - Self.rnd(k, 8) * 8))
            px += 45 + Self.rnd(k, 9) * 70
            k += 1
        }
        ctx.stroke(pickets, with: .color(Self.ink), lineWidth: 1.8)
        var wire = Path()
        var wx = 0.0
        wire.move(to: CGPoint(x: 0, y: Self.groundY(0, horizon: horizon) - 9))
        while wx < w {
            let y: Double = Self.groundY(wx + 6, horizon: horizon) - 9
            wire.addCurve(to: CGPoint(x: wx + 12, y: y),
                          control1: CGPoint(x: wx + 1, y: y - 9), control2: CGPoint(x: wx + 13, y: y - 9))
            wx += 9
        }
        ctx.stroke(wire, with: .color(Self.ink.opacity(0.9)), lineWidth: 1)
    }

    private func tree(_ ctx: inout GraphicsContext, kind: Int, root: CGPoint, height hgt: Double, lean: Double, seed: Int) {
        var g = ctx
        g.translateBy(x: root.x, y: root.y)
        g.rotate(by: .radians(lean))
        let ink = GraphicsContext.Shading.color(Self.ink)
        func limb(_ from: CGPoint, _ to: CGPoint, _ width: Double) {
            var p = Path(); p.move(to: from); p.addLine(to: to)
            g.stroke(p, with: ink, style: StrokeStyle(lineWidth: width, lineCap: .round))
        }
        func r(_ salt: Int) -> Double { Self.rnd(seed, 100 + salt) }

        switch kind {
        case 0:
            // Splintered trunk with a jagged, torn top.
            var trunk = Path()
            trunk.move(to: CGPoint(x: -5, y: 0))
            trunk.addLine(to: CGPoint(x: -2.5, y: -hgt * 0.85))
            trunk.addLine(to: CGPoint(x: -1, y: -hgt))
            trunk.addLine(to: CGPoint(x: 0.5, y: -hgt * 0.88))
            trunk.addLine(to: CGPoint(x: 2, y: -hgt * 0.97))
            trunk.addLine(to: CGPoint(x: 3, y: -hgt * 0.84))
            trunk.addLine(to: CGPoint(x: 5, y: 0))
            trunk.closeSubpath()
            g.fill(trunk, with: ink)
            limb(CGPoint(x: 0, y: -hgt * 0.55), CGPoint(x: 9 + r(1) * 8, y: -hgt * 0.68), 1.6)
        case 1:
            // Dead tree with bare, forked branches.
            limb(.zero, CGPoint(x: 0, y: -hgt), 4.5)
            for b in 0..<4 {
                let y: Double = -hgt * (0.45 + Double(b) * 0.14)
                let side: Double = b % 2 == 0 ? 1 : -1
                let len: Double = hgt * (0.35 - Double(b) * 0.05) * (0.7 + r(b) * 0.6)
                let tip = CGPoint(x: side * len, y: y - len * 0.6)
                limb(CGPoint(x: 0, y: y), tip, 2.2 - Double(b) * 0.3)
                limb(CGPoint(x: tip.x * 0.6, y: y - len * 0.36), CGPoint(x: tip.x * 0.75, y: y - len * 0.95), 1)
            }
        case 2:
            // Snapped trunk with the broken top hanging down beside it.
            limb(.zero, CGPoint(x: 0, y: -hgt * 0.62), 5)
            limb(CGPoint(x: 0, y: -hgt * 0.62), CGPoint(x: hgt * 0.28, y: -hgt * 0.3), 3.5)
            limb(CGPoint(x: hgt * 0.2, y: -hgt * 0.4), CGPoint(x: hgt * 0.32, y: -hgt * 0.5), 1.2)
        case 3:
            // Low blasted stump with one stick-like branch.
            var stump = Path()
            stump.move(to: CGPoint(x: -7, y: 0))
            stump.addLine(to: CGPoint(x: -5, y: -hgt * 0.32))
            stump.addLine(to: CGPoint(x: -1, y: -hgt * 0.38))
            stump.addLine(to: CGPoint(x: 2, y: -hgt * 0.3))
            stump.addLine(to: CGPoint(x: 6, y: -hgt * 0.36))
            stump.addLine(to: CGPoint(x: 7, y: 0))
            stump.closeSubpath()
            g.fill(stump, with: ink)
            limb(CGPoint(x: 0, y: -hgt * 0.3), CGPoint(x: -hgt * 0.25, y: -hgt * 0.72), 1.8)
        default:
            // Tall thin poplar-like pole, stripped, leaning with two stubs.
            limb(.zero, CGPoint(x: 0, y: -hgt * 1.1), 3)
            limb(CGPoint(x: 0, y: -hgt * 0.7), CGPoint(x: -7, y: -hgt * 0.78), 1.4)
            limb(CGPoint(x: 0, y: -hgt * 0.88), CGPoint(x: 6, y: -hgt * 0.96), 1.2)
        }
    }
}
