import SpriteKit
import GameCore

/// Procedural vector decoration for terrain hexes (original art, no external assets).
enum TerrainArt {
    static func decorate(_ tile: SKShapeNode, terrain: Terrain, rng: inout SeededRNG, size: CGFloat) {
        func r(_ spread: CGFloat) -> CGFloat { CGFloat(rng.next() % 1000) / 1000 * spread * 2 - spread }

        // Ground speckle on every hex for texture.
        for _ in 0..<6 {
            let d = SKShapeNode(circleOfRadius: CGFloat(1 + rng.next() % 3))
            d.position = CGPoint(x: r(size * 0.6), y: r(size * 0.5))
            d.fillColor = SKColor(white: 0, alpha: 0.10)
            d.strokeColor = .clear
            tile.addChild(d)
        }

        // Fields and hedgerows go under everything else; ruts and crater water are added after the plain art.
        let dressing = GraphicsOptions.dressing
        let dressBox = SeededRNGBox(seed: rng.next())
        if dressing, terrain == .open {
            TerrainDetail.dress(tile, terrain: terrain, box: dressBox, size: size, wear: Palette.groundWear)
        }
        defer {
            if dressing, terrain != .open {
                TerrainDetail.dress(tile, terrain: terrain, box: dressBox, size: size, wear: Palette.groundWear)
            }
        }
        if GraphicsOptions.terrain,
           TerrainDetail.decorate(tile, terrain: terrain, box: SeededRNGBox(seed: rng.next()), size: size, wear: Palette.groundWear) {
            return
        }

        switch terrain {
        case .woods:
            for _ in 0..<5 {
                let shadow = SKShapeNode(circleOfRadius: 10)
                let tree = SKShapeNode(circleOfRadius: 10 + r(2))
                let p = CGPoint(x: r(size * 0.45), y: r(size * 0.4))
                shadow.position = CGPoint(x: p.x + 4, y: p.y - 4)
                shadow.fillColor = SKColor(white: 0, alpha: 0.3); shadow.strokeColor = .clear
                tree.position = p
                tree.fillColor = SKColor(red: 0.18, green: 0.27 + r(0.04), blue: 0.13, alpha: 1)
                tree.strokeColor = SKColor(red: 0.12, green: 0.18, blue: 0.08, alpha: 1)
                tile.addChild(shadow); tile.addChild(tree)
            }
        case .hills:
            for (i, s) in [CGFloat(0.8), 0.55, 0.3].enumerated() {
                let e = SKShapeNode(ellipseOf: CGSize(width: size * 1.5 * s, height: size * 1.0 * s))
                e.position = CGPoint(x: CGFloat(i) * 2, y: CGFloat(i) * 3)
                e.fillColor = SKColor(white: 1, alpha: 0.06)
                e.strokeColor = SKColor(white: 0, alpha: 0.18)
                tile.addChild(e)
            }
        case .trench, .communicationTrench:
            break   // drawn as a connected network by TrenchArt.network(...)
        case .crater:
            let box = SeededRNGBox(seed: rng.next())
            CraterArt.addCrater(to: tile, radius: size * 0.36, at: CGPoint(x: box.spread(size * 0.12), y: box.spread(size * 0.1)), rng: box)
            if box.chance(0.6) {
                CraterArt.addCrater(to: tile, radius: size * 0.2,
                                    at: CGPoint(x: box.spread(size * 0.4), y: box.spread(size * 0.3)), rng: box)
            }
        case .wire:
            // Coiled entanglement strung between timber pickets.
            for row in [-0.22, 0.18] as [CGFloat] {
                let y0 = size * row
                var x = -size * 0.72
                while x <= size * 0.72 {
                    let stake = SKShapeNode(rect: CGRect(x: x - 1, y: y0 - 3, width: 2, height: 9))
                    stake.fillColor = SKColor(red: 0.30, green: 0.21, blue: 0.12, alpha: 1)
                    stake.strokeColor = .clear
                    tile.addChild(stake)
                    x += size * 0.36
                }
                let path = CGMutablePath()
                path.move(to: CGPoint(x: -size * 0.72, y: y0))
                x = -size * 0.72
                while x < size * 0.72 {
                    path.addCurve(to: CGPoint(x: x + 7, y: y0),
                                  control1: CGPoint(x: x + 0.5, y: y0 + 7),
                                  control2: CGPoint(x: x + 8, y: y0 + 7))
                    x += 5
                }
                let w = SKShapeNode(path: path)
                w.strokeColor = SKColor(white: 0.16, alpha: 0.95)
                w.lineWidth = 1.1
                tile.addChild(w)
                let glint = SKShapeNode(path: path)
                glint.strokeColor = SKColor(white: 0.75, alpha: 0.18)
                glint.lineWidth = 0.5
                glint.position = CGPoint(x: 0.6, y: 0.6)
                tile.addChild(glint)
            }
        case .mineCrater:
            // A huge blast crater: wide raised lip of thrown chalk and a deep dark bowl.
            let box = SeededRNGBox(seed: rng.next())
            let lip = SKShapeNode(path: Blob.path(radius: size * 0.82, squash: 0.8, jag: 0.25, points: 18, rng: box))
            lip.fillColor = SKColor(red: 0.70, green: 0.66, blue: 0.55, alpha: 0.55)
            lip.strokeColor = .clear
            tile.addChild(lip)
            CraterArt.addCrater(to: tile, radius: size * 0.55, at: .zero, rng: box)
            let pit = SKShapeNode(ellipseOf: CGSize(width: size * 0.5, height: size * 0.34))
            pit.fillColor = SKColor(white: 0.05, alpha: 0.55)
            pit.strokeColor = .clear
            tile.addChild(pit)
        case .sunkenLane:
            // A lane cut below the fields, with grassy banks either side.
            let lane = SKShapeNode(rectOf: CGSize(width: size * 2, height: size * 0.5))
            lane.fillColor = SKColor(red: 0.28, green: 0.23, blue: 0.15, alpha: 0.9)
            lane.strokeColor = .clear
            tile.addChild(lane)
            for y in [size * 0.3, -size * 0.3] {
                let bank = SKShapeNode(rectOf: CGSize(width: size * 2, height: 5))
                bank.position = CGPoint(x: 0, y: y)
                bank.fillColor = SKColor(red: 0.30, green: 0.36, blue: 0.20, alpha: 0.9)
                bank.strokeColor = SKColor(white: 0, alpha: 0.25)
                tile.addChild(bank)
            }
        case .fortifiedBuilding:
            for (dx, dy) in [(-9.0, 7.0), (10.0, 4.0), (-2.0, -9.0)] as [(CGFloat, CGFloat)] {
                let shadow = SKShapeNode(rectOf: CGSize(width: 16, height: 13), cornerRadius: 1)
                shadow.position = CGPoint(x: dx + 3, y: dy - 3)
                shadow.fillColor = SKColor(white: 0, alpha: 0.35); shadow.strokeColor = .clear
                tile.addChild(shadow)
                let b = SKShapeNode(rectOf: CGSize(width: 16, height: 13), cornerRadius: 1)
                b.position = CGPoint(x: dx, y: dy)
                b.fillColor = SKColor(red: 0.50, green: 0.40, blue: 0.33, alpha: 1)
                b.strokeColor = SKColor(white: 0.1, alpha: 0.8)
                tile.addChild(b)
            }
            // Sandbag ring.
            let ring = SKShapeNode(ellipseOf: CGSize(width: size * 1.45, height: size * 1.1))
            ring.strokeColor = SKColor(red: 0.62, green: 0.55, blue: 0.40, alpha: 0.9)
            ring.lineWidth = 4
            ring.fillColor = .clear
            tile.addChild(ring)
        case .building, .bunker, .ruins:
            let w: CGFloat = terrain == .bunker ? 34 : 30
            let shadow = SKShapeNode(rectOf: CGSize(width: w, height: 22), cornerRadius: 2)
            shadow.position = CGPoint(x: 5, y: -5)
            shadow.fillColor = SKColor(white: 0, alpha: 0.35); shadow.strokeColor = .clear
            tile.addChild(shadow)
            let b = SKShapeNode(rectOf: CGSize(width: w, height: 22), cornerRadius: terrain == .bunker ? 6 : 1)
            b.fillColor = terrain == .bunker ? SKColor(white: 0.55, alpha: 1)
                        : SKColor(red: 0.52, green: 0.38, blue: 0.30, alpha: terrain == .ruins ? 0.6 : 1)
            b.strokeColor = SKColor(white: 0.1, alpha: 0.8)
            tile.addChild(b)
            if terrain == .ruins {
                for _ in 0..<4 {
                    let rubble = SKShapeNode(rectOf: CGSize(width: 5, height: 4))
                    rubble.position = CGPoint(x: r(18), y: r(14))
                    rubble.fillColor = SKColor(white: 0.45, alpha: 1); rubble.strokeColor = .clear
                    tile.addChild(rubble)
                }
            }
        case .church:
            // A nave and transept seen from above, with a square tower at the west end.
            let stone = SKColor(red: 0.66, green: 0.63, blue: 0.56, alpha: 1)
            let roof = SKColor(red: 0.36, green: 0.38, blue: 0.42, alpha: 1)
            for (rect, fill) in [(CGRect(x: -15, y: -7, width: 34, height: 13), roof), (CGRect(x: -2, y: -14, width: 11, height: 27), roof),
                                 (CGRect(x: -23, y: -6, width: 11, height: 11), stone)] {
                let shadow = SKShapeNode(rect: rect.offsetBy(dx: 4, dy: -4), cornerRadius: 1)
                shadow.fillColor = SKColor(white: 0, alpha: 0.32); shadow.strokeColor = .clear
                tile.addChild(shadow)
                let part = SKShapeNode(rect: rect, cornerRadius: 1)
                part.fillColor = fill
                part.strokeColor = SKColor(white: 0.1, alpha: 0.8)
                tile.addChild(part)
            }
            let ridge = SKShapeNode(rectOf: CGSize(width: 32, height: 1))
            ridge.position = CGPoint(x: 2, y: -0.5)
            ridge.fillColor = SKColor(white: 0.85, alpha: 0.35); ridge.strokeColor = .clear
            tile.addChild(ridge)
            for (w, h) in [(7.0, 1.6), (1.6, 7.0)] as [(CGFloat, CGFloat)] {     // the cross on the tower
                let arm = SKShapeNode(rectOf: CGSize(width: w, height: h))
                arm.position = CGPoint(x: -17.5, y: -0.5)
                arm.fillColor = SKColor(white: 0.15, alpha: 0.9); arm.strokeColor = .clear
                tile.addChild(arm)
            }
        case .stream:
            // A narrow winding brook.
            let path = CGMutablePath()
            path.move(to: CGPoint(x: -size, y: r(4)))
            path.addCurve(to: CGPoint(x: size, y: r(4)), control1: CGPoint(x: -size * 0.3, y: 12), control2: CGPoint(x: size * 0.3, y: -12))
            let bank = SKShapeNode(path: path)
            bank.strokeColor = SKColor(red: 0.20, green: 0.26, blue: 0.16, alpha: 0.9)
            bank.lineWidth = 13
            bank.lineCap = .round
            tile.addChild(bank)
            let water = SKShapeNode(path: path)
            water.strokeColor = SKColor(red: 0.30, green: 0.47, blue: 0.56, alpha: 1)
            water.lineWidth = 8
            water.lineCap = .round
            tile.addChild(water)
        case .waterway, .river, .bridge, .footbridge:
            // Water across the whole hex, with a few ripples; a ford shows its stony bed.
            for i in 0..<4 {
                let y = -size * 0.5 + CGFloat(i) * size * 0.33 + r(3)
                let ripple = CGMutablePath()
                ripple.move(to: CGPoint(x: -size * 0.55, y: y))
                ripple.addQuadCurve(to: CGPoint(x: 0, y: y), control: CGPoint(x: -size * 0.28, y: y + 4))
                ripple.addQuadCurve(to: CGPoint(x: size * 0.55, y: y), control: CGPoint(x: size * 0.28, y: y - 4))
                let wave = SKShapeNode(path: ripple)
                wave.strokeColor = SKColor(white: 0.85, alpha: terrain == .river ? 0.22 : 0.14)
                wave.lineWidth = 1
                tile.addChild(wave)
            }
            if terrain == .waterway {
                for _ in 0..<6 {
                    let stone = SKShapeNode(ellipseOf: CGSize(width: 5, height: 3.4))
                    stone.position = CGPoint(x: r(size * 0.5), y: r(size * 0.4))
                    stone.fillColor = SKColor(red: 0.50, green: 0.48, blue: 0.42, alpha: 0.7)
                    stone.strokeColor = .clear
                    tile.addChild(stone)
                }
            }
            if terrain == .bridge || terrain == .footbridge {
                // Deck running up the board (the way the armies face), planked, with a parapet each side.
                let w: CGFloat = terrain == .bridge ? 22 : 9
                let deck = SKShapeNode(rectOf: CGSize(width: w, height: size * 1.9))
                deck.fillColor = terrain == .bridge ? SKColor(red: 0.52, green: 0.48, blue: 0.40, alpha: 1)
                                                    : SKColor(red: 0.45, green: 0.33, blue: 0.20, alpha: 1)
                deck.strokeColor = SKColor(white: 0.08, alpha: 0.8)
                deck.name = "span"
                tile.addChild(deck)
                var y = -size * 0.85
                while y < size * 0.85 {
                    let plank = SKShapeNode(rectOf: CGSize(width: w - 2, height: 0.8))
                    plank.position = CGPoint(x: 0, y: y)
                    plank.fillColor = SKColor(white: 0, alpha: 0.25)
                    plank.strokeColor = .clear
                    plank.name = "span"
                    tile.addChild(plank)
                    y += 6
                }
            }
        case .road:
            let road = SKShapeNode(rectOf: CGSize(width: 14, height: size * 2))
            road.fillColor = SKColor(red: 0.58, green: 0.53, blue: 0.40, alpha: 0.8)
            road.strokeColor = .clear
            tile.addChild(road)
        case .open:
            // Occasional small, low-contrast shell hole so open ground reads as churned no-man's land.
            let box = SeededRNGBox(seed: rng.next())
            if box.chance(0.3) {
                CraterArt.addCrater(to: tile, radius: size * (0.1 + box.unit() * 0.08),
                                    at: CGPoint(x: box.spread(size * 0.45), y: box.spread(size * 0.35)), rng: box, subtle: true)
            }
        }
    }
}
