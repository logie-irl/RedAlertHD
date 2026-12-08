import SpriteKit
import GameCore

/// Shell craters: irregular bowls with thrown-up spoil, darkened centres, clods and debris.
enum CraterArt {
    static let earthLight = SKColor(red: 0.56, green: 0.49, blue: 0.35, alpha: 1)
    static let earthDark = SKColor(red: 0.26, green: 0.20, blue: 0.13, alpha: 1)
    static let clod = SKColor(red: 0.30, green: 0.24, blue: 0.16, alpha: 1)
    static let water = SKColor(red: 0.34, green: 0.39, blue: 0.40, alpha: 1)

    static func addCrater(to parent: SKNode, radius: CGFloat, at point: CGPoint, rng: SeededRNGBox, subtle: Bool = false) {
        let c = SKNode()
        c.position = point
        c.zRotation = rng.spread(0.5)
        let strength: CGFloat = subtle ? 0.45 : 1

        // Thrown-up spoil ring.
        let spoil = SKShapeNode(path: Blob.path(radius: radius * 1.4, squash: 0.74, jag: 0.35, points: 16, rng: rng))
        spoil.fillColor = earthLight.withAlphaComponent(0.55 * strength)
        spoil.strokeColor = .clear
        c.addChild(spoil)

        // Clods scattered beyond the rim.
        for _ in 0..<(subtle ? 4 : 9) {
            let a = rng.unit() * .pi * 2
            let d = radius * (1.25 + rng.unit() * 0.55)
            let r = 0.8 + rng.unit() * (subtle ? 1.2 : 2.0)
            let n = SKShapeNode(path: Blob.path(radius: r, squash: 0.8, jag: 0.5, points: 6, rng: rng))
            n.position = CGPoint(x: cos(a) * d, y: sin(a) * d * 0.74)
            n.fillColor = clod.withAlphaComponent(0.85 * strength)
            n.strokeColor = .clear
            c.addChild(n)
        }

        // The bowl, a lit lip on the far edge, and a dark centre.
        let bowlPath = Blob.path(radius: radius, squash: 0.72, jag: 0.28, points: 14, rng: rng)
        let bowl = SKShapeNode(path: bowlPath)
        bowl.fillColor = earthDark.withAlphaComponent(0.9 * strength + 0.1)
        bowl.strokeColor = earthLight.withAlphaComponent(0.5 * strength)
        bowl.lineWidth = 1.4
        c.addChild(bowl)
        let shade = SoftTextures.sprite(SoftTextures.shade, color: SKColor(red: 0.06, green: 0.05, blue: 0.03, alpha: 1),
                                        diameter: radius * 1.5, alpha: 0.75 * strength)
        shade.yScale = 0.7
        shade.position = CGPoint(x: radius * 0.05, y: -radius * 0.08)
        c.addChild(shade)

        if !subtle && rng.chance(0.4) {
            let puddle = SKShapeNode(path: Blob.path(radius: radius * 0.38, squash: 0.6, jag: 0.3, points: 10, rng: rng))
            puddle.fillColor = water.withAlphaComponent(0.8)
            puddle.strokeColor = SKColor(white: 0.85, alpha: 0.22)
            puddle.lineWidth = 0.6
            puddle.position = CGPoint(x: radius * 0.06, y: -radius * 0.12)
            c.addChild(puddle)
        }
        if !subtle && rng.chance(0.55) {
            // A splintered timber or picket blown into the crater.
            let splinter = SKShapeNode(rect: CGRect(x: -radius * 0.45, y: -0.9, width: radius * 0.9, height: 1.8), cornerRadius: 0.6)
            splinter.fillColor = SoldierArt.wood
            splinter.strokeColor = SKColor(white: 0, alpha: 0.5)
            splinter.lineWidth = 0.5
            splinter.zRotation = rng.spread(1.2)
            splinter.position = CGPoint(x: rng.spread(radius * 0.6), y: radius * 0.75)
            c.addChild(splinter)
        }
        parent.addChild(c)
    }
}

/// Connected trench lines: zig-zag fire bays, sandbag parapets, timber revetments, duckboards,
/// with the occasional dugout entrance and scaling ladder.
enum TrenchArt {
    static let sand = SKColor(red: 0.70, green: 0.63, blue: 0.46, alpha: 1)
    static let cut = SKColor(red: 0.16, green: 0.12, blue: 0.08, alpha: 1)
    static let wall = SKColor(red: 0.25, green: 0.19, blue: 0.13, alpha: 1)
    static let duckboard = SKColor(red: 0.52, green: 0.39, blue: 0.23, alpha: 1)
    static let spoil = SKColor(red: 0.53, green: 0.46, blue: 0.32, alpha: 1)

    static func isTrench(_ t: Terrain) -> Bool { t == .trench || t == .communicationTrench }

    /// Draws all trench hexes as one network. `center` maps a hex to its scene position.
    static func network(map: BattleMap, hexSize: CGFloat, center: (HexCoord) -> CGPoint) -> SKNode {
        let root = SKNode()
        let rng = SeededRNGBox(seed: 0x7E2C4)
        let halfWidth = sqrt(3) * hexSize / 2

        for c in map.allCoords where isTrench(map.terrain(at: c)) {
            let main = map.terrain(at: c) == .trench
            let p = center(c)
            // Which way is the enemy? Trenches in the top half face down the board and vice versa.
            // The enemy is up the screen for trenches in the lower half as drawn; with the board
            // turned round that is the other half of the rows.
            let enemyUp: CGFloat = (c.row >= map.height / 2) != Palette.boardFlipped ? 1 : -1
            // Each army dug in its own way: the trench shows whose it is.
            let builder = Builder(Palette.nation(c.row >= map.height / 2 ? .british : .german))
            let links = c.neighbors().filter { map.contains($0) && isTrench(map.terrain(at: $0)) }
            var segments: [(CGPoint, CGPoint)] = []
            for n in links where (n.row, n.col) > (c.row, c.col) {
                segments.append((p, center(n)))
            }
            let sameRow = links.filter { $0.row == c.row }
            if sameRow.isEmpty || c.col == 0 || c.col == map.width - 1 {
                // Run the line to the hex edge so trench ends don't stop abruptly mid-hex.
                // Lower columns are to the left, unless the board is turned round.
                let lowerSide: CGFloat = Palette.boardFlipped ? 1 : -1
                if !sameRow.contains(where: { $0.col < c.col }) {
                    segments.append((CGPoint(x: p.x + lowerSide * halfWidth * 0.95, y: p.y), p))
                }
                if !sameRow.contains(where: { $0.col > c.col }) {
                    segments.append((p, CGPoint(x: p.x - lowerSide * halfWidth * 0.95, y: p.y)))
                }
            }
            for (a, b) in segments {
                root.addChild(segment(from: a, to: b, enemyUp: enemyUp, main: main, rng: rng, builder: builder))
            }
            if main && rng.chance(0.3) {
                root.addChild(dugout(at: CGPoint(x: p.x + rng.spread(hexSize * 0.35), y: p.y - enemyUp * 15), enemyUp: enemyUp, builder: builder))
            }
            if main && rng.chance(0.3) {
                root.addChild(ladder(at: CGPoint(x: p.x + rng.spread(hexSize * 0.45), y: p.y + enemyUp * 6), enemyUp: enemyUp))
            }
            // The things that make one stretch of trench different from the next.
            if GraphicsOptions.terrain {
                if main && rng.chance(0.16) {
                    root.addChild(shelter(at: CGPoint(x: p.x + rng.spread(hexSize * 0.3), y: p.y), builder: builder, rng: rng))
                }
                if main && rng.chance(0.14) {
                    root.addChild(sap(from: p, enemyUp: enemyUp, rng: rng))
                }
                if !main && rng.chance(0.3) {
                    root.addChild(signboard(at: CGPoint(x: p.x + rng.spread(hexSize * 0.3), y: p.y + 13)))
                }
                // Late in the war the line has been knocked about: stretches blown in.
                if rng.chance(0.30 * Palette.groundWear) {
                    root.addChild(collapse(at: CGPoint(x: p.x + rng.spread(hexSize * 0.5), y: p.y + rng.spread(3)), rng: rng))
                }
            }
        }
        return root
    }

    /// Fire-bay zig-zag between two points.
    static func bays(from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(hypot(dx, dy), 0.001)
        let nx = -dy / len, ny = dx / len
        let profile: [(CGFloat, CGFloat)] = [(0, 0), (0.12, 3.5), (0.38, 3.5), (0.5, -3.2), (0.8, -3.2), (0.92, 0), (1, 0)]
        return profile.map { t, off in CGPoint(x: a.x + dx * t + nx * off, y: a.y + dy * t + ny * off) }
    }

    static func polyline(_ pts: [CGPoint]) -> CGPath {
        let p = CGMutablePath()
        p.addLines(between: pts)
        return p
    }

    static func line(_ path: CGPath, color: SKColor, width: CGFloat) -> SKShapeNode {
        let n = SKShapeNode(path: path)
        n.strokeColor = color
        n.lineWidth = width
        n.lineCap = .round
        n.lineJoin = .round
        return n
    }

    /// How an army built its trenches. British (and Canadian): sandbag parapets and duckboards.
    /// German: wider and deeper, planked walls, a wattle-faced parapet and concrete dugouts.
    /// French: wicker gabions along the lip and log revetments.
    enum Builder {
        case british, german, french
        init(_ nation: Nation) {
            switch nation.parent {
            case .german: self = .german
            case .french: self = .french
            default: self = .british
            }
        }
    }

    static let concrete = SKColor(red: 0.60, green: 0.60, blue: 0.56, alpha: 1)
    static let wicker = SKColor(red: 0.58, green: 0.47, blue: 0.27, alpha: 1)
    static let plank = SKColor(red: 0.33, green: 0.22, blue: 0.12, alpha: 1)

    /// A communication trench winds; it has no fire bays.
    static func winding(from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        let dx = b.x - a.x, dy = b.y - a.y
        let len = max(hypot(dx, dy), 0.001)
        let nx = -dy / len, ny = dx / len
        return (0...12).map { i in
            let t = CGFloat(i) / 12
            let off = sin(t * .pi * 2) * 3.6
            return CGPoint(x: a.x + dx * t + nx * off, y: a.y + dy * t + ny * off)
        }
    }

    static func segment(from a: CGPoint, to b: CGPoint, enemyUp: CGFloat, main: Bool, rng: SeededRNGBox, builder: Builder = .british) -> SKNode {
        let node = SKNode()
        let pts = main ? bays(from: a, to: b) : winding(from: a, to: b)
        let path = polyline(pts)
        // German front trenches were dug wider and deeper; communication trenches are narrow.
        let w: CGFloat = main ? (builder == .german ? 1.14 : 1) : 0.66
        let earth = builder == .german ? spoil.blended(withFraction: 0.18, of: .black) ?? spoil : spoil

        node.addChild(line(path, color: earth.withAlphaComponent(0.55), width: 22 * w))   // parapet / parados earth
        if main {
            switch builder {
            case .british:
                // Sandbags along both lips; a second course on the side facing the enemy.
                for (i, (p, angle)) in samples(pts, spacing: 5.6).enumerated() {
                    let nx = -sin(angle), ny = cos(angle)
                    let enemySign: CGFloat = ny * enemyUp >= 0 ? 1 : -1
                    var offsets: [CGFloat] = [8.4, -8.4]
                    offsets.append(11.6 * enemySign)
                    for off in offsets {
                        if off == 11.6 * enemySign && i % 2 == 1 { continue }
                        let bag = SKShapeNode(rect: CGRect(x: -2.6, y: -1.7, width: 5.2, height: 3.4), cornerRadius: 1.4)
                        let tone = 0.9 + rng.unit() * 0.2
                        bag.fillColor = SKColor(red: 0.70 * tone, green: 0.63 * tone, blue: 0.46 * tone, alpha: 1)
                        bag.strokeColor = SKColor(white: 0, alpha: 0.45)
                        bag.lineWidth = 0.5
                        bag.position = CGPoint(x: p.x + nx * off, y: p.y + ny * off)
                        bag.zRotation = angle + rng.spread(0.15)
                        node.addChild(bag)
                    }
                }
            case .german:
                // A wattle hurdle faces the parapet towards the enemy, with stakes driven through it;
                // the rear lip is plain turned earth.
                for (i, (p, angle)) in samples(pts, spacing: 4.2).enumerated() {
                    let nx = -sin(angle), ny = cos(angle)
                    let enemySign: CGFloat = ny * enemyUp >= 0 ? 1 : -1
                    let weave = SKShapeNode(rect: CGRect(x: -2.2, y: -1.3, width: 4.4, height: 2.6), cornerRadius: 0.5)
                    let tone = 0.85 + rng.unit() * 0.25
                    weave.fillColor = SKColor(red: 0.58 * tone, green: 0.47 * tone, blue: 0.27 * tone, alpha: 1)
                    weave.strokeColor = SKColor(white: 0, alpha: 0.5)
                    weave.lineWidth = 0.4
                    weave.position = CGPoint(x: p.x + nx * 9.8 * enemySign, y: p.y + ny * 9.8 * enemySign)
                    weave.zRotation = angle
                    node.addChild(weave)
                    if i % 3 == 0 {
                        let stake = SKShapeNode(circleOfRadius: 0.9)
                        stake.fillColor = plank
                        stake.strokeColor = .clear
                        stake.position = CGPoint(x: p.x + nx * 11.6 * enemySign, y: p.y + ny * 11.6 * enemySign)
                        node.addChild(stake)
                    }
                }
            case .french:
                // Wicker gabions, earth-filled, stand along both lips; a few have slumped.
                for (p, angle) in samples(pts, spacing: 6.4) {
                    let nx = -sin(angle), ny = cos(angle)
                    for off in [9.0, -9.0] as [CGFloat] {
                        if rng.chance(0.12) { continue }
                        let gabion = SKShapeNode(circleOfRadius: 2.7)
                        let tone = 0.85 + rng.unit() * 0.25
                        gabion.fillColor = SKColor(red: 0.58 * tone, green: 0.47 * tone, blue: 0.27 * tone, alpha: 1)
                        gabion.strokeColor = SKColor(red: 0.28, green: 0.20, blue: 0.10, alpha: 0.9)
                        gabion.lineWidth = 0.7
                        gabion.position = CGPoint(x: p.x + nx * off + rng.spread(0.6), y: p.y + ny * off + rng.spread(0.6))
                        node.addChild(gabion)
                        let fill = SKShapeNode(circleOfRadius: 1.4)
                        fill.fillColor = spoil
                        fill.strokeColor = .clear
                        fill.position = gabion.position
                        node.addChild(fill)
                    }
                }
            }
        }
        if GraphicsOptions.terrain {
            // The sunlit lip throws a shadow into the cut, which gives the trench its depth.
            let shade = line(path, color: SKColor(white: 0, alpha: 0.32), width: 12.5 * w)
            shade.position = CGPoint(x: 1.8, y: -1.8)
            node.addChild(shade)
        }
        node.addChild(line(path, color: cut, width: 11 * w))
        node.addChild(line(path, color: wall, width: 7.5 * w))
        if GraphicsOptions.terrain {
            let lit = line(path, color: SKColor(red: 0.42, green: 0.33, blue: 0.22, alpha: 0.55), width: 1.4 * w)
            lit.position = CGPoint(x: -2.4 * w, y: 2.4 * w)
            node.addChild(lit)
        }
        // The walls: timber posts (British), close planking (German), round logs (French).
        let postSpacing: CGFloat = builder == .german ? 3.4 : (builder == .french ? 6.5 : 11)
        for (p, angle) in samples(pts, spacing: main ? postSpacing : 11) {
            let nx = -sin(angle), ny = cos(angle)
            for off in [4.6 * w, -4.6 * w] {
                let post: SKShapeNode
                if main && builder == .french {
                    post = SKShapeNode(circleOfRadius: 1.2)
                    post.fillColor = SoldierArt.wood
                } else if main && builder == .german {
                    post = SKShapeNode(rect: CGRect(x: -1.5, y: -0.7, width: 3.0, height: 1.4))
                    post.fillColor = plank
                } else {
                    post = SKShapeNode(rect: CGRect(x: -0.8, y: -1.4, width: 1.6, height: 2.8))
                    post.fillColor = SoldierArt.wood
                }
                post.strokeColor = .clear
                post.position = CGPoint(x: p.x + nx * off, y: p.y + ny * off)
                post.zRotation = angle
                node.addChild(post)
            }
        }
        if main {
            // The fire-step: a ledge along the wall nearer the enemy, where the men stand to shoot.
            var step: [CGPoint] = []
            for (p, angle) in samples(pts, spacing: 3) {
                let nx = -sin(angle), ny = cos(angle)
                let enemySign: CGFloat = ny * enemyUp >= 0 ? 1 : -1
                step.append(CGPoint(x: p.x + nx * 2.9 * w * enemySign, y: p.y + ny * 2.9 * w * enemySign))
            }
            if step.count > 1 {
                node.addChild(line(polyline(step), color: SKColor(red: 0.40, green: 0.31, blue: 0.20, alpha: 0.9), width: 1.6 * w))
            }
        }
        // The floor: duckboards (planks laid across), darker and closer in a German trench; a
        // communication trench has a single narrow run of them.
        let boards = SKShapeNode(path: path.copy(dashingWithPhase: 0, lengths: builder == .german && main ? [1.6, 1.0] : [2.2, 2.0]))
        boards.strokeColor = builder == .german && main ? duckboard.blended(withFraction: 0.25, of: .black) ?? duckboard : duckboard
        boards.lineWidth = (main ? 3.4 : 2.6) * w
        node.addChild(boards)
        return node
    }

    /// A roofed stretch: corrugated iron (British), a concrete slab (German), logs under earth (French).
    static func shelter(at p: CGPoint, builder: Builder, rng: SeededRNGBox) -> SKNode {
        let n = SKNode()
        n.position = p
        n.zRotation = rng.spread(0.12)
        let size = CGSize(width: 17, height: 14)
        let roof = SKShapeNode(rectOf: size, cornerRadius: builder == .german ? 1 : 2)
        roof.strokeColor = SKColor(white: 0, alpha: 0.55)
        roof.lineWidth = 0.7
        switch builder {
        case .british:
            roof.fillColor = SKColor(red: 0.50, green: 0.52, blue: 0.52, alpha: 1)
            n.addChild(roof)
            for i in -3...3 {       // the ribs of the iron
                let x = CGFloat(i) * 2.3
                n.addChild(SoldierArt.stroke(CGPoint(x: x, y: -6.4), CGPoint(x: x, y: 6.4), SKColor(white: 0.25, alpha: 0.55), width: 0.6))
            }
            for x in [-6.0, 0, 6.0] as [CGFloat] {      // sandbags to hold it down
                let bag = SKShapeNode(rect: CGRect(x: x - 2.4, y: 5.2, width: 4.8, height: 3.0), cornerRadius: 1.2)
                bag.fillColor = sand
                bag.strokeColor = SKColor(white: 0, alpha: 0.45)
                bag.lineWidth = 0.5
                n.addChild(bag)
            }
        case .german:
            roof.fillColor = concrete
            n.addChild(roof)
            let slit = SKShapeNode(rect: CGRect(x: -5, y: -1, width: 10, height: 2))        // an observation slit
            slit.fillColor = SKColor(white: 0.05, alpha: 0.9)
            slit.strokeColor = .clear
            n.addChild(slit)
            n.addChild(SoldierArt.stroke(CGPoint(x: -8.5, y: 4.5), CGPoint(x: 8.5, y: 4.5), SKColor(white: 0.3, alpha: 0.5), width: 0.5))   // the shuttering line
        case .french:
            roof.fillColor = spoil
            n.addChild(roof)
            for i in -3...3 {       // log ends showing under the earth
                let log = SKShapeNode(circleOfRadius: 1.3)
                log.fillColor = SoldierArt.wood
                log.strokeColor = SKColor(white: 0, alpha: 0.5)
                log.lineWidth = 0.4
                log.position = CGPoint(x: CGFloat(i) * 2.4, y: -6.2)
                n.addChild(log)
            }
        }
        return n
    }

    /// A sap: a short narrow cut pushed out towards the enemy, ending in a listening post.
    static func sap(from p: CGPoint, enemyUp: CGFloat, rng: SeededRNGBox) -> SKNode {
        let n = SKNode()
        let start = CGPoint(x: p.x + rng.spread(14), y: p.y + enemyUp * 6)
        let end = CGPoint(x: start.x + rng.spread(7), y: start.y + enemyUp * 19)
        let mid = CGPoint(x: (start.x + end.x) / 2 + rng.spread(3.5), y: (start.y + end.y) / 2)
        let path = polyline([start, mid, end])
        n.addChild(line(path, color: spoil.withAlphaComponent(0.55), width: 9))
        n.addChild(line(path, color: cut, width: 4.6))
        n.addChild(line(path, color: wall, width: 2.8))
        let post = SKShapeNode(circleOfRadius: 4.2)
        post.position = end
        post.fillColor = wall
        post.strokeColor = cut
        post.lineWidth = 1.4
        n.addChild(post)
        for a in [0.4, 1.57, 2.74] as [CGFloat] {       // three sandbags round the head of it
            let bag = SKShapeNode(rect: CGRect(x: -2.2, y: -1.4, width: 4.4, height: 2.8), cornerRadius: 1.2)
            bag.fillColor = sand
            bag.strokeColor = SKColor(white: 0, alpha: 0.45)
            bag.lineWidth = 0.5
            bag.position = CGPoint(x: end.x + cos(a) * 6.0, y: end.y + enemyUp * sin(a) * 6.0)
            bag.zRotation = a + .pi / 2
            n.addChild(bag)
        }
        return n
    }

    /// A trench name board on a post, as stood at every junction.
    static func signboard(at p: CGPoint) -> SKNode {
        let n = SKNode()
        n.position = p
        let post = SKShapeNode(rect: CGRect(x: -0.6, y: -5, width: 1.2, height: 6))
        post.fillColor = SoldierArt.wood
        post.strokeColor = .clear
        n.addChild(post)
        let board = SKShapeNode(rect: CGRect(x: -5, y: 0.5, width: 10, height: 3.6), cornerRadius: 0.4)
        board.fillColor = SKColor(red: 0.86, green: 0.82, blue: 0.68, alpha: 1)
        board.strokeColor = SKColor(white: 0, alpha: 0.6)
        board.lineWidth = 0.5
        n.addChild(board)
        n.addChild(SoldierArt.stroke(CGPoint(x: -3.6, y: 2.3), CGPoint(x: 3.6, y: 2.3), SKColor(white: 0.1, alpha: 0.8), width: 0.6))    // the lettering
        return n
    }

    /// A stretch blown in by shellfire: earth slumped into the cut and splintered timber.
    static func collapse(at p: CGPoint, rng: SeededRNGBox) -> SKNode {
        let n = SKNode()
        n.position = p
        for _ in 0..<3 {
            let clod = SKShapeNode(ellipseOf: CGSize(width: 9 + rng.unit() * 7, height: 6 + rng.unit() * 4))
            clod.fillColor = spoil.blended(withFraction: rng.unit() * 0.3, of: .black) ?? spoil
            clod.strokeColor = SKColor(white: 0, alpha: 0.3)
            clod.lineWidth = 0.4
            clod.position = CGPoint(x: rng.spread(6), y: rng.spread(4))
            clod.zRotation = rng.spread(0.8)
            n.addChild(clod)
        }
        for _ in 0..<3 {
            let from = CGPoint(x: rng.spread(7), y: rng.spread(5))
            n.addChild(SoldierArt.stroke(from, CGPoint(x: from.x + rng.spread(6), y: from.y + rng.spread(6)), plank, width: 1.1))
        }
        return n
    }

    /// Points along a polyline at a fixed spacing, with the local direction angle.
    static func samples(_ pts: [CGPoint], spacing: CGFloat) -> [(CGPoint, CGFloat)] {
        var out: [(CGPoint, CGFloat)] = []
        var carry: CGFloat = spacing / 2
        for i in 0..<(pts.count - 1) {
            let a = pts[i], b = pts[i + 1]
            let len = hypot(b.x - a.x, b.y - a.y)
            guard len > 0.01 else { continue }
            let ang = atan2(b.y - a.y, b.x - a.x)
            var d = carry
            while d < len {
                out.append((CGPoint(x: a.x + (b.x - a.x) * d / len, y: a.y + (b.y - a.y) * d / len), ang))
                d += spacing
            }
            carry = d - len
        }
        return out
    }

    static func dugout(at p: CGPoint, enemyUp: CGFloat, builder: Builder = .british) -> SKNode {
        let n = SKNode()
        n.position = p
        let roof = SKShapeNode(rect: CGRect(x: -8, y: -5, width: 16, height: 10), cornerRadius: 2)
        roof.fillColor = builder == .german ? concrete : spoil           // German dugouts were concrete
        roof.strokeColor = SKColor(white: 0, alpha: 0.35)
        n.addChild(roof)
        let door = SKShapeNode(rect: CGRect(x: -4, y: -3, width: 8, height: 6), cornerRadius: 0.5)
        door.fillColor = SKColor(red: 0.05, green: 0.04, blue: 0.03, alpha: 1)
        door.strokeColor = builder == .german ? SKColor(white: 0.35, alpha: 1) : SoldierArt.wood
        door.lineWidth = 1.6
        n.addChild(door)
        let lintel = SKShapeNode(rect: CGRect(x: -5.5, y: 2.4, width: 11, height: 1.8))
        lintel.fillColor = SoldierArt.wood
        lintel.strokeColor = .clear
        n.addChild(lintel)
        for x in [-6.5, 6.5] as [CGFloat] {
            let bag = SKShapeNode(rect: CGRect(x: x - 2.4, y: 3.5, width: 4.8, height: 3.2), cornerRadius: 1.3)
            bag.fillColor = sand
            bag.strokeColor = SKColor(white: 0, alpha: 0.45)
            bag.lineWidth = 0.5
            n.addChild(bag)
        }
        n.zRotation = enemyUp > 0 ? 0 : .pi
        return n
    }

    static func ladder(at p: CGPoint, enemyUp: CGFloat) -> SKNode {
        let n = SKNode()
        n.position = p
        for x in [-2.4, 2.4] as [CGFloat] {
            let rail = SKShapeNode(rect: CGRect(x: x - 0.7, y: -5, width: 1.4, height: 12))
            rail.fillColor = SoldierArt.wood
            rail.strokeColor = SKColor(white: 0, alpha: 0.4)
            rail.lineWidth = 0.4
            n.addChild(rail)
        }
        for y in [-3.0, 0.5, 4.0] as [CGFloat] {
            let rung = SKShapeNode(rect: CGRect(x: -2.4, y: y - 0.5, width: 4.8, height: 1))
            rung.fillColor = SKColor(red: 0.55, green: 0.40, blue: 0.24, alpha: 1)
            rung.strokeColor = .clear
            n.addChild(rung)
        }
        n.zRotation = (enemyUp > 0 ? 0 : .pi) + 0.15
        return n
    }
}
