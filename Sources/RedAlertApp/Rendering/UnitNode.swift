import SpriteKit
import GameCore

/// A unit drawn as a small formation of individual figures on a base.
/// Infantry: four riflemen. Weapon teams: the gun or mortar plus three kneeling crew; crew fall first.
final class UnitNode: SKNode {
    let unitID: Int
    let side: Side
    let kind: UnitKind
    private(set) var strength: Int = 0
    private let figuresLayer = SKNode()
    private var figures: [SKNode] = []
    private let ring: SKShapeNode
    private let orderedMark: SKShapeNode
    /// Where fallen figures are left lying (the battlefield's corpse layer).
    weak var corpseLayer: SKNode?
    private var flagStaff: SKNode?
    /// Tanks Expansion: the model and condition last drawn.
    private var tankState: TankState?
    /// The way the hull faces after its last drive (nil until it first moves: then it faces the enemy).
    private var tankHeading: CGFloat?
    private var bomberFigure: SKNode?

    /// Formation slots (index 0 is the weapon for weapon teams).
    private static let infantrySlots: [CGPoint] = [CGPoint(x: -11, y: 7), CGPoint(x: 10, y: 8), CGPoint(x: -9, y: -9), CGPoint(x: 12, y: -8)]
    private static let gunCrewSlots: [CGPoint] = [CGPoint(x: -16, y: -3), CGPoint(x: 16, y: -3), CGPoint(x: -8, y: -15), CGPoint(x: 8, y: -15)]
    private static let teamSlots: [CGPoint] = [CGPoint(x: 0, y: 2), CGPoint(x: -15, y: -6), CGPoint(x: 15, y: -6), CGPoint(x: 0, y: -14)]

    init(unit: BattleUnit) {
        unitID = unit.id
        side = unit.side
        kind = unit.kind
        ring = SKShapeNode(ellipseOf: CGSize(width: 58, height: 36))
        orderedMark = SKShapeNode(circleOfRadius: 5)
        super.init()

        let base = SKShapeNode(ellipseOf: CGSize(width: 56, height: 34))
        base.fillColor = SKColor(white: 0, alpha: 0.18)
        base.strokeColor = .clear
        base.position = CGPoint(x: 0, y: -4)
        addChild(base)

        if GraphicsOptions.lighting {
            // A soft shadow thrown down and to the right, matching the terrain's light.
            let cast = SoftTextures.sprite(SoftTextures.shade, color: .black, diameter: 66, alpha: 0.42)
            cast.yScale = 0.5
            cast.position = CGPoint(x: 7, y: -10)
            cast.zPosition = -2
            addChild(cast)
        }

        ring.strokeColor = Palette.sideColor(side).withAlphaComponent(0.75)
        ring.lineWidth = 1.6
        ring.fillColor = .clear
        ring.position = CGPoint(x: 0, y: -4)
        addChild(ring)

        // The unit's colours on a short staff behind the formation: Union Jack or Iron Cross flag.
        let staff = SKShapeNode(rect: CGRect(x: -0.6, y: 0, width: 1.2, height: 30))
        staff.fillColor = SKColor(red: 0.30, green: 0.22, blue: 0.13, alpha: 1)
        staff.strokeColor = .clear
        staff.position = CGPoint(x: 3, y: 2)
        staff.zPosition = -1
        addChild(staff)
        let flag = SKSpriteNode(texture: Emblems.flagTexture(side), size: CGSize(width: 16, height: 8))
        flag.anchorPoint = CGPoint(x: 0, y: 1)
        flag.position = CGPoint(x: 0.6, y: 30)
        flag.zPosition = 0.1
        staff.addChild(flag)
        let wave = SKAction.sequence([.scaleX(to: 0.86, duration: 0.8), .scaleX(to: 1.0, duration: 0.8)])
        wave.timingMode = .easeInEaseOut
        flag.run(.sequence([.wait(forDuration: Double(unit.id % 7) * 0.13), .repeatForever(wave)]))
        flagStaff = staff

        addChild(figuresLayer)

        let badge = SoldierArt.badge(kind, side: side)
        badge.position = CGPoint(x: -26, y: 13)
        badge.zPosition = 5
        addChild(badge)

        orderedMark.fillColor = SKColor(red: 0.95, green: 0.80, blue: 0.30, alpha: 1)
        orderedMark.strokeColor = .black
        orderedMark.position = CGPoint(x: 26, y: 13)
        orderedMark.zPosition = 5
        orderedMark.isHidden = true
        addChild(orderedMark)

        tankState = unit.tank
        buildFigures(count: unit.strength)
        strength = unit.strength
        setSpecialist(unit.specialist)
        update(unit: unit, ordered: false, eligible: false)
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    private func buildFigures(count: Int) {
        let hadBomber = bomberFigure != nil
        bomberFigure = nil
        figuresLayer.removeAllChildren()
        figures = []
        restAngle = [:]
        if kind == .tank {
            // The model itself, and one disc for each tank token still on it.
            let hull = TankArt.hull(side, state: tankState ?? TankState(model: .markIVMale))
            hull.zRotation = tankHeading ?? (Palette.atTop(side) ? .pi : 0)      // keeps the way it last drove
            hull.position = CGPoint(x: 0, y: 2)
            figuresLayer.addChild(hull)
            figures.append(hull)
            for i in 0..<max(0, count - 1) {
                let token = TankArt.token()
                token.position = CGPoint(x: 22, y: -12 + CGFloat(i) * 9)
                token.zPosition = 1
                figuresLayer.addChild(token)
                figures.append(token)
            }
            // A tank that cannot move says so in words: a plate under the hull, pulsing while it can still be recovered.
            if let condition = tankState?.condition, condition != .operational {
                let tag = TankArt.statusTag(condition)
                tag.position = CGPoint(x: 0, y: -27)
                tag.zPosition = 3
                figuresLayer.addChild(tag)
            }
            return
        }
        let had = specialistShown
        specialistShown = nil
        defer { if hadBomber { setSpecialist(had) } }
        let slots = kind == .infantry ? Self.infantrySlots : (kind == .fieldArtillery ? Self.gunCrewSlots : Self.teamSlots)
        // Weapons face the enemy: British fire up the board, Germans down.
        let weaponFacing: CGFloat = Palette.atTop(side) ? .pi : 0
        if kind == .fieldArtillery {
            // The gun stays while any crew are left; each hit takes a crewman.
            let gun = SoldierArt.fieldGun(side)
            gun.zRotation = weaponFacing
            gun.position = CGPoint(x: 0, y: 5)
            figuresLayer.addChild(gun)
        }
        for i in 0..<min(max(count, 0), slots.count) {
            let f: SKNode
            // Everything that changes how a figure looks goes into its key, so each distinct
            // figure is drawn once and shared by every unit that shows it.
            let look = "\(side.rawValue)-\(Palette.nation(side).rawValue)-\(Palette.groundYear)-\(Palette.atTop(side) ? "t" : "b")-\(GraphicsOptions.figures ? "d" : "p")"
            let nation = side
            switch (kind, i) {
            case (.machineGun, 0): f = Bakery.figure("mg-\(look)") { SoldierArt.machineGun(nation) }; f.zRotation = weaponFacing
            case (.mortar, 0): f = Bakery.figure("mortar-\(look)") { SoldierArt.mortar(nation) }; f.zRotation = weaponFacing
            case (.infantry, _):
                if GraphicsOptions.figures {
                    // A mixed section: most standing, one or two kneeling to fire or leaning into the advance.
                    let style = (i * 5 + unitID * 7) % 6
                    let pose = (i + unitID) % 4
                    // The first man is the section's NCO.
                    let nco = i == 0
                    f = Bakery.figure("inf-\(look)-\(style == 1 ? "k" : (style == 4 ? "a" : "s"))-\(pose)-\(nco)") {
                        let man = style == 1 ? SoldierArt.kneelingRifleman(nation, pose: pose) : SoldierArt.rifleman(nation, pose: pose, advancing: style == 4)
                        if nco { man.addChild(SoldierArt.chevrons(at: CGPoint(x: 3.3, y: style == 1 ? 0.6 : 2.4))) }
                        return man
                    }
                } else {
                    let pose = (i + unitID) % 4
                    f = Bakery.figure("inf-\(look)-plain-\(pose)") { SoldierArt.rifleman(nation, pose: pose) }
                }
            default:
                let pose = i % 4
                f = Bakery.figure("crew-\(look)-\(pose)") { SoldierArt.crewman(nation, pose: pose) }
            }
            f.position = slots[i]
            f.zPosition = -slots[i].y / 100     // lower figures overlap higher ones
            figuresLayer.addChild(f)
            figures.append(f)
            // Subtle idle life: a small breathing bob, out of step between figures.
            let bob = SKAction.sequence([.moveBy(x: 0, y: 0.7, duration: 0.9), .moveBy(x: 0, y: -0.7, duration: 0.9)])
            bob.timingMode = .easeInEaseOut
            f.run(.sequence([.wait(forDuration: Double((i * 37 + unitID * 13) % 10) / 10),
                             .repeatForever(bob)]))
        }
    }

    /// Ordered dot and eligibility ring only (no change to figures or position).
    func setMarks(ordered: Bool, eligible: Bool) {
        orderedMark.isHidden = !ordered
        ring.glowWidth = eligible ? 4 : 0
        ring.lineWidth = eligible ? 2.4 : 1.6
        ring.strokeColor = eligible ? SKColor(red: 0.95, green: 0.85, blue: 0.45, alpha: 1)
                                    : Palette.sideColor(side).withAlphaComponent(0.75)
    }

    private var specialistShown: Specialist?
    /// The special personnel figure currently drawn with the unit.
    var specialist: Specialist? { specialistShown }

    func setBomber(_ on: Bool) { setSpecialist(on ? .bomber : nil) }

    private var rangeMarker: SKNode?
    /// A Spotter's range marker: a small red cross-hair pegged beside the unit.
    func setRanged(_ on: Bool) {
        guard on != (rangeMarker != nil) else { return }
        rangeMarker?.removeFromParent()
        rangeMarker = nil
        guard on else { return }
        let m = SKNode()
        m.position = CGPoint(x: -21, y: 17)
        m.zPosition = 4
        let red = SKColor(red: 0.86, green: 0.16, blue: 0.12, alpha: 1)
        let disc = SKShapeNode(circleOfRadius: 5.5)
        disc.fillColor = SKColor(white: 0.97, alpha: 0.95)
        disc.strokeColor = red
        disc.lineWidth = 1.4
        m.addChild(disc)
        m.addChild(SoldierArt.stroke(CGPoint(x: -8, y: 0), CGPoint(x: 8, y: 0), red, width: 1.1))
        m.addChild(SoldierArt.stroke(CGPoint(x: 0, y: -8), CGPoint(x: 0, y: 8), red, width: 1.1))
        addChild(m)
        rangeMarker = m
    }

    /// The special personnel figure: an extra man on a square base, with a marker for what he is.
    func setSpecialist(_ type: Specialist?) {
        guard type != specialistShown || (type != nil && bomberFigure == nil) else { return }
        bomberFigure?.removeFromParent()
        bomberFigure = nil
        specialistShown = type
        guard let type else { return }
        let n = SKNode()
        n.position = CGPoint(x: 1, y: -1)
        n.zPosition = 0.05
        let base = SKShapeNode(rectOf: CGSize(width: 10, height: 6), cornerRadius: 1)
        base.position = CGPoint(x: 0, y: -9)
        base.fillColor = SKColor(white: 0.92, alpha: 0.9)
        base.strokeColor = SKColor(white: 0, alpha: 0.6)
        n.addChild(base)
        n.addChild(SoldierArt.crewman(side, pose: 2))
        if type == .bomber {
            let grenade = SKShapeNode(circleOfRadius: 2.2)
            grenade.position = CGPoint(x: 7, y: 9)
            grenade.fillColor = SKColor(white: 0.15, alpha: 1)
            grenade.strokeColor = SKColor(white: 0.6, alpha: 0.6)
            n.addChild(grenade)
        } else {
            // A small disc with the figure's initial, readable at any zoom.
            let disc = SKShapeNode(circleOfRadius: 4.6)
            disc.position = CGPoint(x: 8, y: 9)
            disc.fillColor = type == .flamethrower ? SKColor(red: 0.85, green: 0.42, blue: 0.10, alpha: 1) : SKColor(white: 0.10, alpha: 0.95)
            disc.strokeColor = SKColor(red: 0.90, green: 0.80, blue: 0.50, alpha: 0.95)
            disc.lineWidth = 0.8
            let letter = SKLabelNode(fontNamed: "Georgia-Bold")
            letter.text = Self.initial(of: type)
            letter.fontSize = 6.5
            letter.fontColor = .white
            letter.verticalAlignmentMode = .center
            letter.horizontalAlignmentMode = .center
            disc.addChild(letter)
            n.addChild(disc)
        }
        figuresLayer.addChild(n)
        bomberFigure = n
    }

    static func initial(of type: Specialist) -> String {
        switch type {
        case .bomber: return "B"
        case .elite: return "E"
        case .engineer: return "En"
        case .flamethrower: return "F"
        case .heavyWeapons: return "H"
        case .lightMachineGun: return "L"
        case .marksman: return "M"
        case .officer: return "O"
        case .spotter: return "S"
        }
    }

    func update(unit: BattleUnit, ordered: Bool, eligible: Bool) {
        setMarks(ordered: ordered, eligible: eligible)
        if kind == .tank {
            guard unit.strength != strength || unit.tank != tankState else { return }
            let hit = unit.strength < strength
            tankState = unit.tank
            strength = unit.strength
            buildFigures(count: unit.strength)
            if hit {
                run(.sequence([.moveBy(x: 3, y: 0, duration: 0.04), .moveBy(x: -6, y: 0, duration: 0.06),
                               .moveBy(x: 3, y: 0, duration: 0.04)]))
            }
            return
        }
        setSpecialist(unit.specialist)
        guard unit.strength != strength else { return }
        if unit.strength < strength {
            // Topple the lost figures (last in the list first, so weapon teams lose crew before the gun).
            let lost = figures.suffix(from: max(0, unit.strength))
            for f in lost { topple(f) }
            figures.removeLast(lost.count)
            run(.sequence([.moveBy(x: 3, y: 0, duration: 0.04), .moveBy(x: -6, y: 0, duration: 0.06),
                           .moveBy(x: 3, y: 0, duration: 0.04)]))
        } else {
            buildFigures(count: unit.strength)
        }
        strength = unit.strength
    }

    /// Each figure's resting angle while it marches, so the sway always returns to it.
    private var restAngle: [ObjectIdentifier: CGFloat] = [:]

    /// A tank swings its hull round to face the way it is about to drive, by the shorter arc.
    /// Returns how long the turn takes, so the drive can wait for it.
    func turnTank(toward dest: CGPoint, within time: TimeInterval) -> TimeInterval {
        guard kind == .tank, strength > 0, let hull = figures.first else { return 0 }
        let dx = dest.x - position.x, dy = dest.y - position.y
        guard abs(dx) + abs(dy) > 1 else { return 0 }
        // The hull is drawn nose-up, so "up the board" is angle 0.
        var delta = (atan2(dy, dx) - .pi / 2 - hull.zRotation).truncatingRemainder(dividingBy: 2 * .pi)
        if delta > .pi { delta -= 2 * .pi }
        if delta < -.pi { delta += 2 * .pi }
        let heading = hull.zRotation + delta
        tankHeading = heading
        hull.removeAction(forKey: "turn")
        guard abs(delta) > 0.03, time > 0.1 else {
            hull.zRotation = heading
            return 0
        }
        let turn = min(time * 0.6, 0.14 + Double(abs(delta)) * 0.14)
        let swing = SKAction.rotate(toAngle: heading, duration: turn)
        swing.timingMode = .easeInEaseOut
        hull.run(swing, withKey: "turn")
        return turn
    }

    /// The men step out while the unit moves: a quick sway, out of step with one another.
    /// The sway is to fixed angles and never restarts mid-stride, so however often the unit is
    /// redrawn during a move the figures end exactly as they began.
    func march(duration: TimeInterval) {
        guard GraphicsOptions.figures, duration > 0.1, kind != .tank else { return }
        let steps = max(2, Int(duration / 0.14))
        let d = duration / Double(steps)
        for (i, f) in figures.enumerated() {
            if kind != .infantry && i == 0 { continue }      // the gun or mortar is carried, it does not walk
            guard f.action(forKey: "march") == nil else { continue }
            let key = ObjectIdentifier(f)
            let rest = restAngle[key] ?? f.zRotation
            restAngle[key] = rest
            let sway: CGFloat = i % 2 == 0 ? 0.08 : -0.08
            let stride = SKAction.sequence([.rotate(toAngle: rest + sway, duration: d / 2, shortestUnitArc: true),
                                            .rotate(toAngle: rest - sway, duration: d / 2, shortestUnitArc: true)])
            f.run(.sequence([.repeat(stride, count: steps),
                             .rotate(toAngle: rest, duration: 0.08, shortestUnitArc: true)]), withKey: "march")
        }
    }

    /// Every remaining figure falls (the unit was wiped out).
    func fallAll() {
        if kind == .tank {
            // A knocked-out tank stays on the field as a wreck.
            figuresLayer.removeAllChildren()
            figures.removeAll()
            if let layer = corpseLayer {
                let wreck = TankArt.wreck()
                wreck.position = position
                wreck.zRotation = (Palette.atTop(side) ? .pi : 0) + 0.15
                layer.addChild(wreck)
            }
            strength = 0
            ring.isHidden = true
            orderedMark.isHidden = true
            flagStaff?.run(.fadeAlpha(to: 0, duration: 0.8))
            return
        }
        if let b = bomberFigure { topple(b); bomberFigure = nil }
        for f in figures { topple(f) }
        figures.removeAll()
        strength = 0
        ring.isHidden = true
        // The colours fall with the last man.
        flagStaff?.run(.group([.rotate(byAngle: -.pi / 2.2, duration: 0.5), .fadeAlpha(to: 0.0, duration: 1.2)]))
        orderedMark.isHidden = true
    }

    /// A figure is hit: it jerks back and falls, and the body stays on the battlefield.
    private func topple(_ f: SKNode) {
        f.removeAction(forKey: "march")       // a falling man stops marching
        f.removeAllActions()
        let side: CGFloat = f.position.x >= 0 ? -1 : 1
        let jerk = SKAction.moveBy(x: side * -2, y: 3, duration: 0.06)
        let fall = SKAction.group([.rotate(byAngle: side * .pi / 2 * .random(in: 0.85...1.1), duration: 0.35),
                                   .moveBy(x: -side * 5, y: -6, duration: 0.35)])
        fall.timingMode = .easeIn
        guard let layer = corpseLayer else {
            f.run(.sequence([jerk, fall, .wait(forDuration: 0.9), .fadeOut(withDuration: 0.6), .removeFromParent()]))
            return
        }
        f.run(.sequence([jerk, fall, .run { [weak f, weak layer] in
            guard let f, let layer, f.parent != nil else { return }
            f.move(toParent: layer)
            f.zPosition = 0
            f.alpha = 0.78
            let pool = SKShapeNode(ellipseOf: CGSize(width: CGFloat.random(in: 10...16), height: CGFloat.random(in: 5...8)))
            pool.fillColor = BloodArt.blood.withAlphaComponent(0.7)
            pool.strokeColor = .clear
            pool.position = CGPoint(x: f.position.x + .random(in: -3...3), y: f.position.y - 3)
            pool.setScale(0.2)
            layer.addChild(pool)
            f.removeFromParent()
            layer.addChild(f)          // body on top of its own pool
            pool.run(.scale(to: 1, duration: 1.4))
            // Keep the field readable: the oldest bodies fade once there are many.
            while layer.children.count > 160 { layer.children.first?.removeFromParent() }
        }]))
    }
}
