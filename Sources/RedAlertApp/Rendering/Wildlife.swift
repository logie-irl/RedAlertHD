import SpriteKit
import GameCore

/// The animals that share the battlefield: crows crossing overhead, a hare breaking from cover in
/// no-man's-land, rats along the trenches, songbirds bursting out of a wood when a shell lands.
/// Decoration only. It uses its own random numbers, never the game's, and touches no rule.
///
/// What appears follows the year: hares and songbirds in the green fields of 1914 and 1915; by
/// 1917 it is mostly crows and rats.
struct Wildlife {
    static let key = "gfx.wildlife"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    private var open: [CGPoint] = []          // open country, for hares
    private var woods: [CGPoint] = []         // where songbirds roost
    private var trenchRuns: [(CGPoint, CGPoint)] = []   // neighbouring trench hexes, for rats
    private var bounds: CGRect = .zero
    private var year = 1916

    /// Learn the ground: where the open country, woods and trenches are.
    mutating func configure(map: BattleMap, bounds: CGRect, year: Int, centre: (HexCoord) -> CGPoint) {
        self.bounds = bounds
        self.year = year
        open = map.allCoords.filter { map.terrain(at: $0) == .open && $0.row > 1 && $0.row < map.height - 2 }.map(centre)
        woods = map.allCoords.filter { map.terrain(at: $0) == .woods }.map(centre)
        trenchRuns = []
        for c in map.allCoords where map.terrain(at: c) == .trench || map.terrain(at: c) == .communicationTrench {
            for n in c.neighbors() where map.contains(n) && (n.row, n.col) > (c.row, c.col)
                && (map.terrain(at: n) == .trench || map.terrain(at: n) == .communicationTrench) {
                trenchRuns.append((centre(c), centre(n)))
            }
        }
    }

    // MARK: What happens now and then

    /// One small event, chosen for the year. `occupied` is where the units stand, so nothing runs
    /// through a section of infantry. `calm` halves how much is on the move (Save energy).
    func stir(ground: SKNode, sky: SKNode, occupied: [CGPoint], calm: Bool) {
        guard Self.enabled, bounds.width > 0 else { return }
        guard ground.children.count < (calm ? 2 : 4), sky.children.filter({ $0.name == "bird" }).count < (calm ? 4 : 9) else { return }
        // 0 in 1914, 1 in 1918: how far the war has stripped the country.
        let ruin = Double(min(1918, max(1914, year)) - 1914) / 4
        let roll = Double.random(in: 0..<1)
        if roll < 0.40 + 0.20 * ruin {
            crows(in: sky, count: calm ? 2 : Int.random(in: 2...(ruin > 0.5 ? 6 : 4)))
        } else if roll < 0.40 + 0.20 * ruin + 0.30 * (1 - ruin) {
            hare(in: ground, occupied: occupied)
        } else if roll < 0.85, !trenchRuns.isEmpty {
            rat(in: ground)
        } else if !woods.isEmpty, ruin < 0.8 {
            songbirds(from: woods.randomElement() ?? .zero, in: sky, count: Int.random(in: 2...4), alarmed: false)
        } else {
            crows(in: sky, count: 2)
        }
    }

    /// A shell has landed or guns have opened up: everything nearby bolts, and birds burst from
    /// any wood within earshot.
    func startle(at p: CGPoint, ground: SKNode, sky: SKNode) {
        guard Self.enabled else { return }
        for animal in ground.children where animal.name == "hare" || animal.name == "rat" {
            let dx = animal.position.x - p.x, dy = animal.position.y - p.y
            let d = max(1, hypot(dx, dy))
            guard d < 320 else { continue }
            animal.removeAllActions()
            animal.zRotation = atan2(dy, dx)
            animal.run(.sequence([.group([.moveBy(x: dx / d * 260, y: dy / d * 260, duration: 0.7), .fadeOut(withDuration: 0.7)]), .removeFromParent()]))
        }
        guard sky.children.filter({ $0.name == "bird" }).count < 14 else { return }
        for wood in woods where hypot(wood.x - p.x, wood.y - p.y) < 420 {
            songbirds(from: wood, in: sky, count: Int.random(in: 3...5), alarmed: true)
            break
        }
    }

    // MARK: The animals

    /// A bird seen from above, heading right: body, head, and wings that beat.
    private static func bird(length: CGFloat, colour: SKColor, beat: TimeInterval) -> SKNode {
        let n = SKNode()
        n.name = "bird"
        let wings = SKNode()
        for side in [1, -1] as [CGFloat] {
            let path = CGMutablePath()
            path.move(to: CGPoint(x: length * 0.20, y: 0))
            path.addQuadCurve(to: CGPoint(x: -length * 0.10, y: side * length * 0.95), control: CGPoint(x: length * 0.28, y: side * length * 0.60))
            path.addQuadCurve(to: CGPoint(x: -length * 0.22, y: 0), control: CGPoint(x: -length * 0.26, y: side * length * 0.45))
            path.closeSubpath()
            let wing = SKShapeNode(path: path)
            wing.fillColor = colour
            wing.strokeColor = .clear
            wings.addChild(wing)
        }
        let flap = SKAction.sequence([.scaleY(to: 0.22, duration: beat), .scaleY(to: 1, duration: beat)])
        flap.timingMode = .easeInEaseOut
        wings.run(.sequence([.wait(forDuration: .random(in: 0...beat)), .repeatForever(flap)]))
        n.addChild(wings)
        let body = SKShapeNode(ellipseOf: CGSize(width: length, height: length * 0.34))
        body.fillColor = colour
        body.strokeColor = .clear
        n.addChild(body)
        let tail = SKShapeNode(ellipseOf: CGSize(width: length * 0.42, height: length * 0.22))
        tail.position = CGPoint(x: -length * 0.55, y: 0)
        tail.fillColor = colour
        tail.strokeColor = .clear
        n.addChild(tail)
        return n
    }

    /// Fly a bird from one point to another, with its shadow on the ground below.
    private func fly(_ bird: SKNode, from a: CGPoint, to b: CGPoint, duration: TimeInterval, in sky: SKNode, height: CGFloat) {
        bird.position = a
        bird.zRotation = atan2(b.y - a.y, b.x - a.x)
        bird.zPosition = 40
        let shadow = SKShapeNode(ellipseOf: CGSize(width: 9, height: 5))
        shadow.fillColor = SKColor(white: 0, alpha: 0.22)
        shadow.strokeColor = .clear
        shadow.zPosition = -30                       // under the units' own effects, over the ground
        shadow.position = CGPoint(x: a.x + height * 0.5, y: a.y - height)
        sky.addChild(shadow)
        sky.addChild(bird)
        let leave = SKAction.sequence([.move(to: b, duration: duration), .removeFromParent()])
        bird.run(leave)
        shadow.run(.sequence([.move(to: CGPoint(x: b.x + height * 0.5, y: b.y - height), duration: duration), .removeFromParent()]))
    }

    /// A ragged line of crows crossing the whole field.
    private func crows(in sky: SKNode, count: Int) {
        let leftToRight = Bool.random()
        let y0 = CGFloat.random(in: bounds.minY + bounds.height * 0.15...bounds.maxY - bounds.height * 0.15)
        let drift = CGFloat.random(in: -bounds.height * 0.35...bounds.height * 0.35)
        let black = SKColor(red: 0.05, green: 0.05, blue: 0.06, alpha: 0.95)
        for i in 0..<max(1, count) {
            let lag = CGFloat(i) * CGFloat.random(in: 26...44)
            let offset = CGFloat(i % 2 == 0 ? 1 : -1) * CGFloat((i + 1) / 2) * CGFloat.random(in: 14...24)
            let start = CGPoint(x: (leftToRight ? bounds.minX - 80 - lag : bounds.maxX + 80 + lag), y: y0 + offset)
            let end = CGPoint(x: (leftToRight ? bounds.maxX + 120 : bounds.minX - 120), y: y0 + drift + offset)
            fly(Self.bird(length: 13, colour: black, beat: .random(in: 0.20...0.26)), from: start, to: end,
                duration: .random(in: 9...12), in: sky, height: 46)
        }
    }

    /// Small birds leaving a wood: a lazy pair on a quiet day, a burst in all directions when alarmed.
    private func songbirds(from wood: CGPoint, in sky: SKNode, count: Int, alarmed: Bool) {
        let brown = SKColor(red: 0.36, green: 0.27, blue: 0.18, alpha: 0.95)
        let heading = CGFloat.random(in: 0..<(2 * .pi))
        for i in 0..<count {
            let angle = alarmed ? CGFloat.random(in: 0..<(2 * .pi)) : heading + CGFloat.random(in: -0.5...0.5)
            let reach = CGFloat.random(in: 420...700)
            let start = CGPoint(x: wood.x + .random(in: -14...14), y: wood.y + .random(in: -12...12))
            let bird = Self.bird(length: 7, colour: brown, beat: alarmed ? 0.07 : 0.10)
            bird.alpha = 0
            fly(bird, from: start, to: CGPoint(x: start.x + cos(angle) * reach, y: start.y + sin(angle) * reach),
                duration: alarmed ? .random(in: 2.2...3.2) : .random(in: 4.5...6.5), in: sky, height: 30)
            bird.run(.sequence([.wait(forDuration: Double(i) * (alarmed ? 0.05 : 0.35)), .fadeIn(withDuration: 0.2)]))
        }
    }

    /// A hare breaks from cover, runs in bounds with a pause to listen, and is gone.
    private func hare(in ground: SKNode, occupied: [CGPoint]) {
        let free = open.filter { p in !occupied.contains { hypot($0.x - p.x, $0.y - p.y) < 70 } }
        guard let start = free.randomElement() else { return }
        let n = SKNode()
        n.name = "hare"
        let fur = SKColor(red: 0.52, green: 0.42, blue: 0.28, alpha: 1)
        let body = SKShapeNode(ellipseOf: CGSize(width: 9, height: 4.6))
        body.fillColor = fur
        body.strokeColor = SoldierArt.outline
        body.lineWidth = 0.5
        n.addChild(body)
        let head = SKShapeNode(circleOfRadius: 1.9)
        head.position = CGPoint(x: 5, y: 0)
        head.fillColor = fur
        head.strokeColor = SoldierArt.outline
        head.lineWidth = 0.5
        n.addChild(head)
        for y in [1.0, -1.0] as [CGFloat] {
            n.addChild(SoldierArt.stroke(CGPoint(x: 4.4, y: y), CGPoint(x: 1.2, y: y * 2.1), fur, width: 1.1))     // ears laid back
        }
        let scut = SKShapeNode(circleOfRadius: 1.1)
        scut.position = CGPoint(x: -4.8, y: 0)
        scut.fillColor = SKColor(white: 0.95, alpha: 1)
        scut.strokeColor = .clear
        n.addChild(scut)
        n.position = start
        n.alpha = 0
        ground.addChild(n)
        // Two runs of bounds with a pause between, jinking as it goes.
        var steps: [SKAction] = [.fadeIn(withDuration: 0.3), .wait(forDuration: .random(in: 0.6...1.6))]
        var heading = CGFloat.random(in: 0..<(2 * .pi))
        for run in 0..<2 {
            for _ in 0..<Int.random(in: 4...7) {
                heading += CGFloat.random(in: -0.5...0.5)
                let hop = CGFloat.random(in: 16...24)
                let leap = SKAction.group([.moveBy(x: cos(heading) * hop, y: sin(heading) * hop, duration: 0.15),
                                           .sequence([.scaleX(to: 1.25, duration: 0.07), .scaleX(to: 1, duration: 0.08)]),
                                           .rotate(toAngle: heading, duration: 0.05, shortestUnitArc: true)])
                steps.append(leap)
                steps.append(.wait(forDuration: 0.04))
            }
            if run == 0 { steps.append(.wait(forDuration: .random(in: 0.9...2.0))) }
        }
        steps.append(.fadeOut(withDuration: 0.4))
        steps.append(.removeFromParent())
        n.run(.sequence(steps))
    }

    /// A rat runs a stretch of trench in short dashes and slips out of sight.
    private func rat(in ground: SKNode) {
        guard var (a, b) = trenchRuns.randomElement() else { return }
        if Bool.random() { swap(&a, &b) }
        let n = SKNode()
        n.name = "rat"
        let grey = SKColor(red: 0.22, green: 0.20, blue: 0.18, alpha: 1)
        let body = SKShapeNode(ellipseOf: CGSize(width: 5, height: 2.4))
        body.fillColor = grey
        body.strokeColor = .clear
        n.addChild(body)
        n.addChild(SoldierArt.stroke(CGPoint(x: -2.4, y: 0), CGPoint(x: -6.2, y: 0.8), grey, width: 0.6))        // tail
        n.position = CGPoint(x: a.x + .random(in: -6...6), y: a.y - 3)
        n.zRotation = atan2(b.y - a.y, b.x - a.x)
        n.alpha = 0
        ground.addChild(n)
        let mid = CGPoint(x: (a.x + b.x) / 2 + .random(in: -4...4), y: (a.y + b.y) / 2 - 3)
        n.run(.sequence([.fadeIn(withDuration: 0.2), .move(to: mid, duration: 0.55), .wait(forDuration: .random(in: 0.3...0.9)),
                         .move(to: CGPoint(x: b.x, y: b.y - 3), duration: 0.5), .fadeOut(withDuration: 0.25), .removeFromParent()]))
    }
}
