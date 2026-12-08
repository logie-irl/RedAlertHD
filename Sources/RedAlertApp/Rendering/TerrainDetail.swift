import SpriteKit
import GameCore

/// Richer terrain drawing (GraphicsOptions.terrain) and map dressing (GraphicsOptions.dressing).
/// Original vector art; decoration only, it never changes what a hex is.
enum TerrainDetail {
    private static func blob(_ radius: CGFloat, at p: CGPoint, fill: SKColor, stroke: SKColor = .clear, squash: CGFloat = 0.9,
                             jag: CGFloat = 0.3, box: SeededRNGBox) -> SKShapeNode {
        let n = SKShapeNode(path: Blob.path(radius: radius, squash: squash, jag: jag, points: 12, rng: box))
        n.position = p
        n.fillColor = fill
        n.strokeColor = stroke
        n.lineWidth = 0.8
        return n
    }

    private static func box(_ r: CGRect, fill: SKColor, stroke: SKColor = SKColor(white: 0.08, alpha: 0.8), corner: CGFloat = 1) -> SKShapeNode {
        let n = SKShapeNode(rect: r, cornerRadius: corner)
        n.fillColor = fill
        n.strokeColor = stroke
        n.lineWidth = 0.8
        return n
    }

    private static func line(_ a: CGPoint, _ b: CGPoint, _ color: SKColor, _ width: CGFloat) -> SKShapeNode {
        let p = CGMutablePath()
        p.move(to: a)
        p.addLine(to: b)
        let n = SKShapeNode(path: p)
        n.strokeColor = color
        n.lineWidth = width
        n.lineCap = .round
        return n
    }

    /// Draws the detailed version of a terrain. Returns false when this terrain has none (the plain art is used).
    static func decorate(_ tile: SKNode, terrain: Terrain, box rng: SeededRNGBox, size: CGFloat, wear: CGFloat) -> Bool {
        switch terrain {
        case .woods:
            // Layered canopies, back row first. Late in the war shellfire leaves stumps and fallen trunks.
            var spots: [CGPoint] = []
            for _ in 0..<7 { spots.append(CGPoint(x: rng.spread(size * 0.5), y: rng.spread(size * 0.42))) }
            spots.sort { $0.y > $1.y }
            let broken = max(0, wear - 0.4) * 1.3
            for p in spots {
                if rng.chance(broken) {
                    tile.addChild(line(CGPoint(x: p.x - 7, y: p.y - 2), CGPoint(x: p.x + 6, y: p.y + 1),
                                       SKColor(red: 0.23, green: 0.17, blue: 0.11, alpha: 1), 2.4))       // fallen trunk
                    let stump = SKShapeNode(circleOfRadius: 3)
                    stump.position = p
                    stump.fillColor = SKColor(red: 0.50, green: 0.40, blue: 0.26, alpha: 1)
                    stump.strokeColor = SKColor(red: 0.20, green: 0.14, blue: 0.09, alpha: 1)
                    tile.addChild(stump)
                    tile.addChild(line(CGPoint(x: p.x - 1, y: p.y + 2), CGPoint(x: p.x - 2, y: p.y + 7),
                                       SKColor(red: 0.20, green: 0.14, blue: 0.09, alpha: 1), 1.2))       // splintered spar
                    continue
                }
                let r = 9.5 + rng.spread(2)
                let green = 0.25 + rng.spread(0.04) - wear * 0.05
                tile.addChild(blob(r, at: CGPoint(x: p.x + 5, y: p.y - 5), fill: SKColor(white: 0, alpha: 0.28), box: rng))
                tile.addChild(blob(r, at: p, fill: SKColor(red: 0.13, green: green - 0.07, blue: 0.10, alpha: 1),
                                   stroke: SKColor(red: 0.08, green: 0.13, blue: 0.06, alpha: 1), box: rng))
                tile.addChild(blob(r * 0.68, at: CGPoint(x: p.x - 2, y: p.y + 2), fill: SKColor(red: 0.20, green: green + 0.03, blue: 0.14, alpha: 1), box: rng))
                tile.addChild(blob(r * 0.34, at: CGPoint(x: p.x - 3.6, y: p.y + 3.6), fill: SKColor(red: 0.32, green: green + 0.15, blue: 0.20, alpha: 0.9), box: rng))
            }
            return true

        case .building:
            // A farmhouse seen from above and slightly in front: pitched roof, chimney, front wall.
            let slate = rng.chance(0.4)
            let lit = slate ? SKColor(red: 0.45, green: 0.47, blue: 0.50, alpha: 1) : SKColor(red: 0.66, green: 0.38, blue: 0.27, alpha: 1)
            let dark = slate ? SKColor(red: 0.31, green: 0.33, blue: 0.36, alpha: 1) : SKColor(red: 0.48, green: 0.26, blue: 0.19, alpha: 1)
            tile.addChild(box(CGRect(x: -11, y: -17, width: 32, height: 26), fill: SKColor(white: 0, alpha: 0.32), stroke: .clear, corner: 2))
            tile.addChild(box(CGRect(x: -16, y: -14, width: 32, height: 7), fill: SKColor(red: 0.74, green: 0.69, blue: 0.58, alpha: 1)))   // wall
            tile.addChild(box(CGRect(x: -2, y: -14, width: 4, height: 5.5), fill: SKColor(red: 0.25, green: 0.17, blue: 0.10, alpha: 1), corner: 0.4))
            for x in [-11.5, 7.5] as [CGFloat] {
                tile.addChild(box(CGRect(x: x, y: -12, width: 4, height: 3.4), fill: SKColor(red: 0.13, green: 0.15, blue: 0.18, alpha: 1), corner: 0.3))
            }
            tile.addChild(box(CGRect(x: -17, y: -7, width: 34, height: 10), fill: dark))
            tile.addChild(box(CGRect(x: -17, y: 3, width: 34, height: 10), fill: lit))
            tile.addChild(line(CGPoint(x: -17, y: 3), CGPoint(x: 17, y: 3), SKColor(white: 0.08, alpha: 0.9), 1.2))                         // ridge
            for x in stride(from: CGFloat(-12), through: 12, by: 6) {
                tile.addChild(line(CGPoint(x: x, y: -6), CGPoint(x: x, y: 12), SKColor(white: 0, alpha: 0.10), 0.6))                       // tile courses
            }
            tile.addChild(box(CGRect(x: 8, y: 5, width: 4.5, height: 5), fill: SKColor(red: 0.42, green: 0.30, blue: 0.24, alpha: 1), corner: 0.4))
            tile.addChild(box(CGRect(x: 9.2, y: 6.4, width: 2, height: 2), fill: SKColor(white: 0.05, alpha: 1), stroke: .clear, corner: 0.3))
            return true

        case .ruins:
            // Roofless shell: broken wall stubs round a rubble-strewn floor, one charred beam.
            let stone = SKColor(red: 0.62, green: 0.57, blue: 0.48, alpha: 1)
            tile.addChild(blob(21, at: CGPoint(x: 0, y: -1), fill: SKColor(red: 0.20, green: 0.17, blue: 0.14, alpha: 0.75), squash: 0.72, box: rng))
            let corners = [CGPoint(x: -16, y: 10), CGPoint(x: 16, y: 10), CGPoint(x: 16, y: -11), CGPoint(x: -16, y: -11)]
            for i in 0..<4 {
                let a = corners[i], b = corners[(i + 1) % 4]
                // Each wall survives as one or two stubs with a gap.
                let cut1 = 0.25 + rng.unit() * 0.2, cut2 = 0.6 + rng.unit() * 0.25
                func at(_ t: CGFloat) -> CGPoint { CGPoint(x: a.x + (b.x - a.x) * t, y: a.y + (b.y - a.y) * t) }
                for (from, to) in [(CGFloat(0), cut1), (cut2, CGFloat(1))] {
                    tile.addChild(line(CGPoint(x: at(from).x + 2, y: at(from).y - 2), CGPoint(x: at(to).x + 2, y: at(to).y - 2), SKColor(white: 0, alpha: 0.3), 4))
                    tile.addChild(line(at(from), at(to), SKColor(white: 0.08, alpha: 0.9), 4.6))
                    tile.addChild(line(at(from), at(to), stone, 3.2))
                }
            }
            for _ in 0..<9 {
                let s = 2 + rng.unit() * 3.5
                let bit = box(CGRect(x: -s / 2, y: -s / 2, width: s, height: s * 0.8), fill: SKColor(white: 0.40 + rng.unit() * 0.2, alpha: 1),
                              stroke: SKColor(white: 0, alpha: 0.4), corner: 0.6)
                bit.position = CGPoint(x: rng.spread(20), y: rng.spread(13))
                bit.zRotation = rng.spread(1.2)
                tile.addChild(bit)
            }
            tile.addChild(line(CGPoint(x: -10, y: -6), CGPoint(x: 9, y: 5), SKColor(red: 0.10, green: 0.08, blue: 0.07, alpha: 1), 2))
            return true

        case .bunker:
            // Poured concrete under banked earth, with dark firing slits.
            tile.addChild(blob(27, at: CGPoint(x: 0, y: -2), fill: SKColor(red: 0.40, green: 0.36, blue: 0.25, alpha: 0.8), squash: 0.72, box: rng))
            tile.addChild(box(CGRect(x: -13, y: -15, width: 36, height: 24), fill: SKColor(white: 0, alpha: 0.32), stroke: .clear, corner: 6))
            tile.addChild(box(CGRect(x: -18, y: -11, width: 36, height: 23), fill: SKColor(white: 0.50, alpha: 1), corner: 6))
            tile.addChild(box(CGRect(x: -16, y: -2, width: 32, height: 12.5), fill: SKColor(white: 0.62, alpha: 1), stroke: .clear, corner: 5))  // lit roof
            for y in [-8.5, 9.0] as [CGFloat] {
                tile.addChild(box(CGRect(x: -9, y: y - 1.3, width: 18, height: 2.6), fill: SKColor(white: 0.04, alpha: 1), stroke: .clear, corner: 1))
            }
            for _ in 0..<5 {     // weather stains
                tile.addChild(line(CGPoint(x: rng.spread(14), y: 8), CGPoint(x: rng.spread(14), y: 8 - rng.unit() * 7 - 2), SKColor(white: 0.2, alpha: 0.25), 0.8))
            }
            return true

        default:
            return false
        }
    }

    /// Extra dressing on top of the normal art: field patterns and hedgerows early in the war,
    /// ruts on roads, standing water in craters once the ground has turned to mud.
    static func dress(_ tile: SKNode, terrain: Terrain, box rng: SeededRNGBox, size: CGFloat, wear: CGFloat) {
        switch terrain {
        case .open where wear < 0.3:
            let kind = rng.unit()
            if kind < 0.45 {
                // Ploughed furrows or a standing crop, in strips across the hex.
                let angle = [CGFloat(0), .pi / 3, -.pi / 3][Int(rng.next() % 3)]
                let crop = rng.chance(0.5)
                let colour = crop ? SKColor(red: 0.78, green: 0.70, blue: 0.34, alpha: 0.22) : SKColor(red: 0.30, green: 0.22, blue: 0.12, alpha: 0.20)
                let strips = SKNode()
                for i in -4...4 {
                    let y = CGFloat(i) * size * 0.15
                    let half = sqrt(max(0, pow(size * 0.74, 2) - y * y))
                    strips.addChild(line(CGPoint(x: -half, y: y), CGPoint(x: half, y: y), colour, crop ? 3.2 : 1.4))
                }
                strips.zRotation = angle
                tile.addChild(strips)
            }
            if rng.chance(0.28) {
                // A hedgerow along one edge of the hex.
                let i = Int(rng.next() % 6)
                func corner(_ k: Int) -> CGPoint {
                    let a = CGFloat.pi / 180 * (60 * CGFloat(k) - 30)
                    return CGPoint(x: cos(a) * size * 0.9, y: sin(a) * size * 0.9)
                }
                let a = corner(i), b = corner(i + 1)
                for k in 0...7 {
                    let t = CGFloat(k) / 7
                    let p = CGPoint(x: a.x + (b.x - a.x) * t + rng.spread(1.2), y: a.y + (b.y - a.y) * t + rng.spread(1.2))
                    let shade = SKShapeNode(circleOfRadius: 3.6)
                    shade.position = CGPoint(x: p.x + 1.8, y: p.y - 1.8)
                    shade.fillColor = SKColor(white: 0, alpha: 0.22)
                    shade.strokeColor = .clear
                    tile.addChild(shade)
                    let bush = SKShapeNode(circleOfRadius: 3.2 + rng.unit() * 1.2)
                    bush.position = p
                    bush.fillColor = SKColor(red: 0.17, green: 0.29 + rng.spread(0.04), blue: 0.13, alpha: 1)
                    bush.strokeColor = SKColor(red: 0.09, green: 0.15, blue: 0.07, alpha: 0.9)
                    bush.lineWidth = 0.6
                    tile.addChild(bush)
                }
            }
        case .road:
            // Wheel ruts, deeper and wetter as the war goes on.
            for x in [-3.6, 3.6] as [CGFloat] {
                let p = CGMutablePath()
                p.move(to: CGPoint(x: x, y: -size))
                var y = -size
                while y < size {
                    y += size * 0.25
                    p.addLine(to: CGPoint(x: x + rng.spread(0.9), y: y))
                }
                let rut = SKShapeNode(path: p)
                rut.strokeColor = SKColor(red: 0.26, green: 0.21, blue: 0.14, alpha: 0.45 + wear * 0.3)
                rut.lineWidth = 1.6 + wear * 0.8
                tile.addChild(rut)
            }
            let crown = line(CGPoint(x: 0, y: -size), CGPoint(x: 0, y: size), SKColor(red: 0.74, green: 0.69, blue: 0.54, alpha: 0.22), 2.2)
            tile.addChild(crown)
        case .crater, .mineCrater:
            if wear >= 0.7 { addWater(to: tile, radius: size * (terrain == .mineCrater ? 0.34 : 0.22), at: .zero, box: rng) }
        default:
            break
        }
    }

    /// Standing water in the bottom of a shell hole.
    static func addWater(to parent: SKNode, radius: CGFloat, at p: CGPoint, box rng: SeededRNGBox) {
        let pool = blob(radius, at: p, fill: SKColor(red: 0.30, green: 0.36, blue: 0.38, alpha: 0.78),
                        stroke: SKColor(red: 0.12, green: 0.11, blue: 0.09, alpha: 0.6), squash: 0.66, jag: 0.18, box: rng)
        parent.addChild(pool)
        let glint = line(CGPoint(x: p.x - radius * 0.45, y: p.y + radius * 0.14), CGPoint(x: p.x + radius * 0.1, y: p.y + radius * 0.2),
                         SKColor(white: 1, alpha: 0.30), 0.9)
        parent.addChild(glint)
    }

    /// A building that has taken a shell: a hole through the roof, soot and thrown rubble. Stays for the battle.
    static func shellDamage(at p: CGPoint, in layer: SKNode) {
        let rng = SeededRNGBox(seed: UInt64(abs(Int(p.x * 31 + p.y * 17))) &+ UInt64(layer.children.count) &+ 7)
        let n = SKNode()
        n.position = CGPoint(x: p.x + rng.spread(9), y: p.y + rng.spread(6))
        n.addChild(blob(11, at: .zero, fill: SKColor(red: 0.06, green: 0.05, blue: 0.04, alpha: 0.62), squash: 0.75, jag: 0.45, box: rng))
        n.addChild(blob(5.5, at: CGPoint(x: rng.spread(2), y: rng.spread(2)), fill: SKColor(white: 0.02, alpha: 0.85), squash: 0.75, jag: 0.5, box: rng))
        for _ in 0..<7 {
            let s = 1.6 + rng.unit() * 2.6
            let bit = box(CGRect(x: -s / 2, y: -s / 2, width: s, height: s * 0.8), fill: SKColor(white: 0.42 + rng.unit() * 0.2, alpha: 1),
                          stroke: SKColor(white: 0, alpha: 0.4), corner: 0.5)
            bit.position = CGPoint(x: rng.spread(17), y: rng.spread(12))
            bit.zRotation = rng.spread(1.3)
            n.addChild(bit)
        }
        n.alpha = 0
        layer.addChild(n)
        n.run(.fadeIn(withDuration: 0.3))
    }
}
