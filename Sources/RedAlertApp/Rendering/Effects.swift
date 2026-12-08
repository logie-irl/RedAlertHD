import SpriteKit
import GameCore

/// Transient battlefield effects. Purely cosmetic: they never read or change game state.
/// Effects use Swift's own randomness (not the game RNG) so replays stay deterministic.
enum Effects {
    static let flashColor = SKColor(red: 1.0, green: 0.86, blue: 0.55, alpha: 1)
    static let smokeColor = SKColor(red: 0.36, green: 0.35, blue: 0.32, alpha: 1)
    static let dustColor = SKColor(red: 0.58, green: 0.51, blue: 0.38, alpha: 1)

    // MARK: Weapon fire

    static func fire(_ kind: UnitKind, from a: CGPoint, to b: CGPoint, in layer: SKNode, speed: Double) {
        switch kind {
        case .infantry: rifleVolley(from: a, to: b, in: layer, speed: speed)
        case .machineGun: machineGunBurst(from: a, to: b, in: layer, speed: speed)
        case .mortar: mortarRound(from: a, to: b, in: layer, speed: speed)
        case .fieldArtillery:
            muzzleFlash(at: a, delay: 0, size: 40, in: layer, speed: speed)
            mortarRound(from: a, to: b, in: layer, speed: speed)
        case .tank:
            // Hull machine guns, and the flash of a cannon.
            machineGunBurst(from: a, to: b, in: layer, speed: speed)
            muzzleFlash(at: a, delay: 0, size: 34, in: layer, speed: speed)
        }
    }

    static func rifleVolley(from a: CGPoint, to b: CGPoint, in layer: SKNode, speed: Double) {
        for i in 0..<5 {
            tracer(from: jitter(a, 10), to: jitter(b, 12), delay: Double(i) * 0.07 / speed, width: 1.3, in: layer, speed: speed)
            muzzleFlash(at: jitter(a, 10), delay: Double(i) * 0.07 / speed, size: 14, in: layer, speed: speed)
        }
        layer.run(.sequence([.wait(forDuration: 0.3 / speed), .run { dust(at: b, in: layer, speed: speed, amount: 5) }]))
    }

    /// Long rapid stream of tracers walking across the target.
    static func machineGunBurst(from a: CGPoint, to b: CGPoint, in layer: SKNode, speed: Double) {
        for i in 0..<14 {
            let walk = CGPoint(x: b.x + CGFloat(i - 7) * 2.2, y: b.y + CGFloat.random(in: -6...6))
            tracer(from: a, to: walk, delay: Double(i) * 0.035 / speed, width: 1.1, in: layer, speed: speed)
            if i % 2 == 0 { muzzleFlash(at: a, delay: Double(i) * 0.035 / speed, size: 18, in: layer, speed: speed) }
            if i % 3 == 0 {
                layer.run(.sequence([.wait(forDuration: (0.12 + Double(i) * 0.035) / speed),
                                     .run { dust(at: walk, in: layer, speed: speed, amount: 2) }]))
            }
        }
    }

    /// A biplane seen from above crosses the field, its shadow beneath it, and walks a line of
    /// machine-gun fire across the target as it passes over.
    static func strafingPass(from start: CGPoint, over target: CGPoint, to end: CGPoint, in layer: SKNode, speed: Double) {
        let heading = atan2(end.y - start.y, end.x - start.x)
        func aircraft(_ fill: SKColor, stroke: SKColor) -> SKNode {
            let plane = SKNode()
            func part(_ rect: CGRect, corner: CGFloat) {
                let n = SKShapeNode(rect: rect, cornerRadius: corner)
                n.fillColor = fill
                n.strokeColor = stroke
                n.lineWidth = 0.8
                plane.addChild(n)
            }
            part(CGRect(x: -30, y: -3.5, width: 56, height: 7), corner: 3)        // fuselage, nose to the right
            part(CGRect(x: 4, y: -34, width: 13, height: 68), corner: 3)          // wings
            part(CGRect(x: -30, y: -13, width: 8, height: 26), corner: 2)         // tailplane
            return plane
        }
        let shadow = aircraft(SKColor(white: 0, alpha: 0.28), stroke: .clear)
        let plane = aircraft(SKColor(red: 0.42, green: 0.40, blue: 0.30, alpha: 1), stroke: SKColor(white: 0.08, alpha: 0.9))
        let disc = SKShapeNode(circleOfRadius: 11)                                // the propeller, a blur
        disc.position = CGPoint(x: 28, y: 0)
        disc.fillColor = SKColor(white: 0.9, alpha: 0.18)
        disc.strokeColor = SKColor(white: 0.9, alpha: 0.3)
        plane.addChild(disc)
        let duration = 1.15 / speed
        for (node, drop) in [(shadow, CGPoint(x: 26, y: -30)), (plane, CGPoint.zero)] {
            node.zRotation = heading
            node.zPosition = 60
            node.setScale(1.5)
            node.position = CGPoint(x: start.x + drop.x, y: start.y + drop.y)
            layer.addChild(node)
            let over = SKAction.move(to: CGPoint(x: target.x + drop.x, y: target.y + drop.y), duration: duration * 0.55)
            let away = SKAction.move(to: CGPoint(x: end.x + drop.x, y: end.y + drop.y), duration: duration * 0.45)
            node.run(.sequence([over, away, .fadeOut(withDuration: 0.2 / speed), .removeFromParent()]))
        }
        // The burst: tracers from where the aircraft is as it closes, walked through the target.
        let dx = cos(heading), dy = sin(heading)
        for i in 0..<16 {
            let t = Double(i) / 15
            let delay = duration * (0.28 + 0.24 * t)
            let along = CGFloat(t - 0.5) * 60
            let gun = CGPoint(x: start.x + (target.x - start.x) * CGFloat(0.5 + 0.4 * t), y: start.y + (target.y - start.y) * CGFloat(0.5 + 0.4 * t))
            let hit = CGPoint(x: target.x + dx * along + CGFloat.random(in: -5...5), y: target.y + dy * along + CGFloat.random(in: -5...5))
            tracer(from: gun, to: hit, delay: delay, width: 1.2, in: layer, speed: 1)
            if i % 2 == 0 {
                layer.run(.sequence([.wait(forDuration: delay + 0.06), .run { dust(at: hit, in: layer, speed: speed, amount: 2) }]))
            }
        }
    }

    /// High-arcing bomb that drops on the target.
    static func mortarRound(from a: CGPoint, to b: CGPoint, in layer: SKNode, speed: Double) {
        muzzleFlash(at: a, delay: 0, size: 22, in: layer, speed: speed)
        puff(at: a, in: layer, speed: speed, count: 3, color: smokeColor, rise: 14)
        let shell = SKShapeNode(ellipseOf: CGSize(width: 4, height: 6))
        shell.fillColor = SKColor(white: 0.12, alpha: 1)
        shell.strokeColor = .clear
        shell.position = a
        shell.zPosition = 30
        layer.addChild(shell)
        let path = CGMutablePath()
        path.move(to: a)
        let apex = CGPoint(x: (a.x + b.x) / 2, y: max(a.y, b.y) + 120)
        path.addQuadCurve(to: b, control: apex)
        let fly = SKAction.follow(path, asOffset: false, orientToPath: false, duration: 0.75 / speed)
        fly.timingMode = .easeIn
        shell.run(.sequence([.group([fly, .sequence([.scale(to: 1.8, duration: 0.37 / speed), .scale(to: 1, duration: 0.38 / speed)])]),
                             .run { explosion(at: b, in: layer, speed: speed, scale: 0.7) },
                             .removeFromParent()]))
    }

    // MARK: Building blocks

    static func jitter(_ p: CGPoint, _ r: CGFloat) -> CGPoint {
        CGPoint(x: p.x + .random(in: -r...r), y: p.y + .random(in: -r * 0.7...r * 0.7))
    }

    static func tracer(from a: CGPoint, to b: CGPoint, delay: Double, width: CGFloat, in layer: SKNode, speed: Double) {
        let path = CGMutablePath()
        path.move(to: a)
        path.addLine(to: b)
        let t = SKShapeNode(path: path)
        t.strokeColor = SKColor(red: 1, green: 0.88, blue: 0.55, alpha: 0.95)
        t.lineWidth = width
        t.glowWidth = 2
        t.alpha = 0
        layer.addChild(t)
        t.run(.sequence([.wait(forDuration: delay), .fadeIn(withDuration: 0.02),
                         .fadeOut(withDuration: 0.22 / speed), .removeFromParent()]))
    }

    static func muzzleFlash(at p: CGPoint, delay: Double, size: CGFloat, in layer: SKNode, speed: Double) {
        let f = SoftTextures.sprite(SoftTextures.glow, color: flashColor, diameter: size)
        f.position = p
        f.alpha = 0
        f.blendMode = .add
        layer.addChild(f)
        f.run(.sequence([.wait(forDuration: delay), .fadeIn(withDuration: 0.01),
                         .group([.fadeOut(withDuration: 0.16 / speed), .scale(to: 1.4, duration: 0.16 / speed)]),
                         .removeFromParent()]))
    }

    static func puff(at p: CGPoint, in layer: SKNode, speed: Double, count: Int, color: SKColor, rise: CGFloat,
                     size: ClosedRange<CGFloat> = 14...24, life: Double = 1.4) {
        for _ in 0..<count {
            let s = SoftTextures.sprite(SoftTextures.puff, color: color, diameter: .random(in: size), alpha: 0.75)
            s.position = jitter(p, 8)
            s.setScale(0.5)
            layer.addChild(s)
            let t = life * Double.random(in: 0.8...1.2) / speed
            s.run(.sequence([.group([.moveBy(x: .random(in: -10...10), y: rise, duration: t),
                                     .scale(to: .random(in: 1.6...2.4), duration: t),
                                     .fadeOut(withDuration: t)]),
                             .removeFromParent()]))
        }
    }

    static func dust(at p: CGPoint, in layer: SKNode, speed: Double, amount: Int = 6) {
        puff(at: p, in: layer, speed: speed, count: amount, color: dustColor, rise: 10, size: 8...16, life: 0.9)
    }

    static func smokePuff(at p: CGPoint, in layer: SKNode, speed: Double) {
        puff(at: p, in: layer, speed: speed, count: 8, color: smokeColor, rise: 34, size: 18...30, life: 1.8)
    }

    /// A shell burst: flash, shock ring, thrown earth, smoke column and a lingering scorch mark.
    static func explosion(at p: CGPoint, in layer: SKNode, speed: Double, scale k: CGFloat = 1) {
        let flash = SoftTextures.sprite(SoftTextures.glow, color: flashColor, diameter: 70 * k)
        flash.position = p
        flash.blendMode = .add
        flash.setScale(0.3)
        flash.zPosition = 20
        layer.addChild(flash)
        flash.run(.sequence([.group([.scale(to: 1.3, duration: 0.08 / speed), .fadeAlpha(to: 1, duration: 0.05)]),
                             .group([.fadeOut(withDuration: 0.3 / speed), .scale(to: 1.7, duration: 0.3 / speed)]),
                             .removeFromParent()]))

        let ring = SKShapeNode(ellipseOf: CGSize(width: 20 * k, height: 14 * k))
        ring.position = p
        ring.strokeColor = SKColor(white: 1, alpha: 0.5)
        ring.lineWidth = 2
        ring.fillColor = .clear
        layer.addChild(ring)
        ring.run(.sequence([.group([.scale(to: 4, duration: 0.35 / speed), .fadeOut(withDuration: 0.35 / speed)]),
                            .removeFromParent()]))

        let scorch = SoftTextures.sprite(SoftTextures.shade, color: SKColor(red: 0.08, green: 0.06, blue: 0.04, alpha: 1),
                                         diameter: 46 * k, alpha: 0.55)
        scorch.position = p
        scorch.yScale = 0.7
        scorch.zPosition = -5
        layer.addChild(scorch)
        scorch.run(.sequence([.wait(forDuration: 2.5 / speed), .fadeOut(withDuration: 2.5 / speed), .removeFromParent()]))

        // Clods of earth thrown up and falling back.
        for _ in 0..<Int(12 * k) {
            let c = SKShapeNode(rectOf: CGSize(width: .random(in: 1.5...3.5), height: .random(in: 1.5...3)), cornerRadius: 0.8)
            c.fillColor = CraterArt.clod
            c.strokeColor = .clear
            c.position = p
            c.zPosition = 25
            layer.addChild(c)
            let dx = CGFloat.random(in: -34...34) * k
            let up = CGFloat.random(in: 22...56) * k
            let t = Double.random(in: 0.45...0.75) / speed
            let rise = SKAction.moveBy(x: dx / 2, y: up, duration: t / 2)
            rise.timingMode = .easeOut
            let fall = SKAction.moveBy(x: dx / 2, y: -up + .random(in: -8...4), duration: t / 2)
            fall.timingMode = .easeIn
            c.run(.sequence([rise, fall, .fadeOut(withDuration: 0.4 / speed), .removeFromParent()]))
        }
        puff(at: p, in: layer, speed: speed, count: Int(5 * k) + 2, color: smokeColor, rise: 40 * k, size: 20...34, life: 2.0)
        layer.run(.sequence([.wait(forDuration: 0.1 / speed), .run { dust(at: p, in: layer, speed: speed, amount: Int(7 * k) + 2) }]))
    }

    // MARK: Optional extras (GraphicsOptions.effects / .lighting)

    /// Rounds that miss kick up spurts of earth around the target.
    static func dirtKicks(around p: CGPoint, count: Int, delay: Double, in layer: SKNode, speed: Double) {
        guard speed > 0 else { return }
        for i in 0..<count {
            let at = jitter(p, 22)
            layer.run(.sequence([.wait(forDuration: delay + Double(i) * 0.06 / speed), .run {
                for _ in 0..<4 {
                    let c = SKShapeNode(rectOf: CGSize(width: .random(in: 1.2...2.6), height: .random(in: 1.2...2.4)), cornerRadius: 0.6)
                    c.fillColor = CraterArt.clod
                    c.strokeColor = .clear
                    c.position = at
                    c.zPosition = 22
                    layer.addChild(c)
                    let dx = CGFloat.random(in: -9...9), up = CGFloat.random(in: 8...18)
                    let t = Double.random(in: 0.25...0.4) / speed
                    let rise = SKAction.moveBy(x: dx / 2, y: up, duration: t / 2)
                    rise.timingMode = .easeOut
                    let fall = SKAction.moveBy(x: dx / 2, y: -up, duration: t / 2)
                    fall.timingMode = .easeIn
                    c.run(.sequence([rise, fall, .fadeOut(withDuration: 0.25 / speed), .removeFromParent()]))
                }
                puff(at: at, in: layer, speed: speed, count: 1, color: dustColor, rise: 7, size: 6...10, life: 0.6)
            }]))
        }
    }

    /// Thin powder smoke hanging over a firing line.
    static func powderSmoke(at p: CGPoint, in layer: SKNode, speed: Double) {
        guard speed > 0 else { return }
        puff(at: CGPoint(x: p.x, y: p.y + 8), in: layer, speed: speed, count: 3,
             color: SKColor(white: 0.82, alpha: 1), rise: 16, size: 8...14, life: 1.3)
    }

    /// A scorch mark that stays on the ground for the rest of the battle.
    static func scorchMark(at p: CGPoint, in layer: SKNode, scale k: CGFloat = 1) {
        guard layer.children.count < 600 else { return }
        let scorch = SoftTextures.sprite(SoftTextures.shade, color: SKColor(red: 0.07, green: 0.055, blue: 0.04, alpha: 1),
                                         diameter: 50 * k, alpha: 0)
        scorch.position = CGPoint(x: p.x + .random(in: -6...6), y: p.y + .random(in: -4...4))
        scorch.yScale = 0.7
        scorch.zRotation = .random(in: -0.5...0.5)
        layer.addChild(scorch)
        scorch.run(.fadeAlpha(to: 0.5, duration: 0.25))
    }

    /// Smoke that hangs over a shelled hex for a while and drifts with the wind.
    static func lingeringSmoke(at p: CGPoint, in layer: SKNode, speed: Double) {
        guard speed > 0 else { return }
        for i in 0..<3 {
            let s = SoftTextures.sprite(SoftTextures.puff, color: smokeColor, diameter: .random(in: 46...70), alpha: 0)
            s.position = jitter(CGPoint(x: p.x, y: p.y + 10), 12)
            s.zPosition = 15
            layer.addChild(s)
            let life = Double.random(in: 9...14)
            s.run(.sequence([.wait(forDuration: 0.5 + Double(i) * 0.4),
                             .fadeAlpha(to: 0.30, duration: 1.2),
                             .group([.moveBy(x: .random(in: 20...46), y: .random(in: 8...20), duration: life),
                                     .scale(to: 1.9, duration: life),
                                     .sequence([.wait(forDuration: life * 0.45), .fadeOut(withDuration: life * 0.55)])]),
                             .removeFromParent()]))
        }
    }

    /// An incoming artillery shell: a bright streak dropping in from off-map, then an explosion.
    static func incomingShell(to p: CGPoint, delay: Double, in layer: SKNode, speed: Double, onImpact: @escaping () -> Void) {
        let start = CGPoint(x: p.x - 160, y: p.y + 340)
        let streak = SKShapeNode(rectOf: CGSize(width: 2.2, height: 16), cornerRadius: 1)
        streak.fillColor = SKColor(red: 1, green: 0.9, blue: 0.7, alpha: 1)
        streak.strokeColor = .clear
        streak.glowWidth = 3
        streak.position = start
        streak.zRotation = atan2(p.y - start.y, p.x - start.x) - .pi / 2
        streak.alpha = 0
        streak.zPosition = 40
        layer.addChild(streak)
        let fly = SKAction.move(to: p, duration: 0.32 / speed)
        fly.timingMode = .easeIn
        streak.run(.sequence([.wait(forDuration: delay / speed), .fadeIn(withDuration: 0.02), fly,
                              .run { explosion(at: p, in: layer, speed: speed); onImpact() },
                              .removeFromParent()]))
    }
}
