import SpriteKit
import FleetCore

/// What the battle screen wants picked out on the star-field.
struct FleetHighlights {
    var orderable: Set<Hex> = []
    var chosen: Set<Hex> = []
    var ordered: Set<Hex> = []
    var selected: Hex? = nil
    var reach: Set<Hex> = []
    var targets: Set<Hex> = []
    var retreat: Set<Hex> = []
}

/// The star-field. Everything is drawn in code; nothing here knows the rules.
final class FleetScene: SKScene {
    static let radius: CGFloat = 40
    static var hexWidth: CGFloat { radius * 1.7320508 }

    var onTap: ((Hex) -> Void)?
    /// Height in points along the bottom that the hand of cards covers: the board is fitted above it.
    var bottomInset: CGFloat = 0 {
        didSet { fitCamera() }
    }

    private let world = SKNode()
    private let gridLayer = SKNode()
    private let featureLayer = SKNode()
    private let highlightLayer = SKNode()
    private let unitLayer = SKNode()
    private let effectLayer = SKNode()
    private let cam = SKCameraNode()

    private var board = Board()
    private var builtGrid = false
    private var drawnFeatures: [Hex: Feature] = [:]
    private var unitNodes: [Int: SKNode] = [:]
    private var signatures: [Int: String] = [:]

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = SKColor(red: 0.015, green: 0.02, blue: 0.05, alpha: 1)
        addChild(world)
        let layers = [gridLayer, featureLayer, highlightLayer, unitLayer, effectLayer]
        for (i, layer) in layers.enumerated() {
            layer.zPosition = CGFloat(i * 10)
            world.addChild(layer)
        }
        addChild(cam)
        camera = cam
    }

    required init?(coder aDecoder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: Geometry

    static func center(_ h: Hex) -> CGPoint {
        let shift: CGFloat = (h.row & 1) == 1 ? 0.5 : 0
        return CGPoint(x: (CGFloat(h.col) + shift) * hexWidth, y: -CGFloat(h.row) * 1.5 * radius)
    }

    static func addHex(_ path: CGMutablePath, at c: CGPoint, radius r: CGFloat) {
        for k in 0..<6 {
            let a = CGFloat.pi / 6 + CGFloat(k) * CGFloat.pi / 3
            let p = CGPoint(x: c.x + r * cos(a), y: c.y + r * sin(a))
            if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
    }

    private var boardRect: CGRect {
        let w = FleetScene.hexWidth, r = FleetScene.radius
        let width = CGFloat(board.width - 1) * w + w
        let height = CGFloat(board.height - 1) * 1.5 * r + 2 * r
        return CGRect(x: -w / 2, y: -CGFloat(board.height - 1) * 1.5 * r - r, width: width, height: height)
    }

    private func fitCamera() {
        guard size.width > 10, size.height > 10 else { return }
        let rect = boardRect
        let room = max(80, size.height - bottomInset)
        let scale = max(rect.width * 1.05 / size.width, rect.height * 1.05 / room)
        cam.setScale(scale)
        cam.position = CGPoint(x: rect.midX, y: rect.midY - bottomInset * scale / 2)
    }

    override func didMove(to view: SKView) {
        fitCamera()
    }

    override func didChangeSize(_ oldSize: CGSize) {
        fitCamera()
    }

    override func mouseDown(with event: NSEvent) {
        if let h = hex(at: event.location(in: world)) { onTap?(h) }
    }

    /// The hex the pointer is over right now (used when a card is dropped on the field).
    func hexUnderMouse() -> Hex? {
        guard let view = self.view, let window = view.window else { return nil }
        let inView = view.convert(window.mouseLocationOutsideOfEventStream, from: nil)
        return hex(at: convertPoint(fromView: inView))
    }

    private func hex(at p: CGPoint) -> Hex? {
        var best: Hex? = nil
        var bestDistance = FleetScene.radius * 0.95
        for h in board.allHexes {
            let c = FleetScene.center(h)
            let d = hypot(c.x - p.x, c.y - p.y)
            if d < bestDistance {
                bestDistance = d
                best = h
            }
        }
        return best
    }

    // MARK: Drawing the field

    private func buildGrid() {
        gridLayer.removeAllChildren()
        let rect = boardRect.insetBy(dx: -400, dy: -300)
        var rng = FleetRNG(seed: 20261208)
        func unit() -> CGFloat { CGFloat(rng.next() % 10_000) / 10_000 }
        // Three sheets of stars: many faint, some brighter, a few large.
        let sheets: [(count: Int, size: CGFloat, alpha: CGFloat)] = [(420, 1.1, 0.35), (140, 1.7, 0.6), (30, 2.6, 0.85)]
        for sheet in sheets {
            let path = CGMutablePath()
            for _ in 0..<sheet.count {
                let x = rect.minX + unit() * rect.width
                let y = rect.minY + unit() * rect.height
                path.addEllipse(in: CGRect(x: x, y: y, width: sheet.size, height: sheet.size))
            }
            let node = SKShapeNode(path: path)
            node.fillColor = SKColor(white: 1, alpha: sheet.alpha)
            node.strokeColor = .clear
            node.zPosition = -3
            gridLayer.addChild(node)
        }
        // Each side's baseline row, faintly tinted in its colour.
        for faction in Faction.allCases {
            let path = CGMutablePath()
            let row = board.baselineRow(for: faction)
            for col in 0..<board.rowWidth(row) {
                FleetScene.addHex(path, at: FleetScene.center(Hex(col, row)), radius: FleetScene.radius - 1)
            }
            let node = SKShapeNode(path: path)
            node.fillColor = FleetScene.color(faction).withAlphaComponent(0.10)
            node.strokeColor = .clear
            node.zPosition = -2
            gridLayer.addChild(node)
        }
        let grid = CGMutablePath()
        for h in board.allHexes { FleetScene.addHex(grid, at: FleetScene.center(h), radius: FleetScene.radius - 0.5) }
        let lines = SKShapeNode(path: grid)
        lines.strokeColor = SKColor(white: 1, alpha: 0.13)
        lines.lineWidth = 1
        lines.fillColor = .clear
        lines.zPosition = -1
        gridLayer.addChild(lines)
        // The two sector lines run through hexes 4 and 8 of the full rows.
        let third = (board.width - 1) / 3
        for col in [third, board.width - 1 - third] {
            let x = CGFloat(col) * FleetScene.hexWidth
            let line = CGMutablePath()
            line.move(to: CGPoint(x: x, y: boardRect.maxY))
            line.addLine(to: CGPoint(x: x, y: boardRect.minY))
            let dashed = line.copy(dashingWithPhase: 0, lengths: [10, 9])
            let node = SKShapeNode(path: dashed)
            node.strokeColor = SKColor(white: 1, alpha: 0.42)
            node.lineWidth = 2
            gridLayer.addChild(node)
        }
    }

    private func redrawFeatures(_ features: [Hex: Feature]) {
        featureLayer.removeAllChildren()
        drawnFeatures = features
        for (h, feature) in features {
            let c = FleetScene.center(h)
            var rng = FleetRNG(seed: UInt64(h.col * 131 + h.row * 17 + 7))
            func unit() -> CGFloat { CGFloat(rng.next() % 10_000) / 10_000 }
            switch feature {
            case .planet:
                let body = SKShapeNode(circleOfRadius: FleetScene.radius * 0.80)
                body.position = c
                body.fillColor = SKColor(red: 0.62, green: 0.36, blue: 0.26, alpha: 1)
                body.strokeColor = SKColor(red: 0.95, green: 0.70, blue: 0.50, alpha: 0.7)
                body.lineWidth = 2
                featureLayer.addChild(body)
                let light = SKShapeNode(circleOfRadius: FleetScene.radius * 0.42)
                light.position = CGPoint(x: -FleetScene.radius * 0.22, y: FleetScene.radius * 0.24)
                light.fillColor = SKColor(red: 0.85, green: 0.58, blue: 0.42, alpha: 0.55)
                light.strokeColor = .clear
                body.addChild(light)
            case .asteroid, .debris:
                let rocks = feature == .asteroid ? 7 : 9
                let reach = FleetScene.radius * 0.62
                for _ in 0..<rocks {
                    let centre = CGPoint(x: c.x + (unit() - 0.5) * 2 * reach, y: c.y + (unit() - 0.5) * 2 * reach)
                    let size = feature == .asteroid ? 5 + unit() * 9 : 2 + unit() * 5
                    let path = CGMutablePath()
                    let corners = feature == .asteroid ? 7 : 3
                    for k in 0..<corners {
                        let a = CGFloat(k) / CGFloat(corners) * 2 * CGFloat.pi
                        let r = size * (0.65 + unit() * 0.5)
                        let p = CGPoint(x: centre.x + r * cos(a), y: centre.y + r * sin(a))
                        if k == 0 { path.move(to: p) } else { path.addLine(to: p) }
                    }
                    path.closeSubpath()
                    let rock = SKShapeNode(path: path)
                    if feature == .asteroid {
                        rock.fillColor = SKColor(red: 0.42, green: 0.30, blue: 0.27, alpha: 1)
                        rock.strokeColor = SKColor(red: 0.70, green: 0.50, blue: 0.42, alpha: 0.9)
                    } else {
                        rock.fillColor = SKColor(white: 0.55, alpha: 0.9)
                        rock.strokeColor = SKColor(white: 0.85, alpha: 0.9)
                    }
                    rock.lineWidth = 1
                    featureLayer.addChild(rock)
                }
            }
        }
    }

    private func outline(_ hexes: Set<Hex>, fill: SKColor, stroke: SKColor, width: CGFloat, inset: CGFloat) {
        guard !hexes.isEmpty else { return }
        let path = CGMutablePath()
        for h in hexes { FleetScene.addHex(path, at: FleetScene.center(h), radius: FleetScene.radius - inset) }
        let node = SKShapeNode(path: path)
        node.fillColor = fill
        node.strokeColor = stroke
        node.lineWidth = width
        highlightLayer.addChild(node)
    }

    private func drawHighlights(_ h: FleetHighlights) {
        highlightLayer.removeAllChildren()
        let gold = SKColor(red: 0.95, green: 0.80, blue: 0.35, alpha: 1)
        outline(h.ordered, fill: gold.withAlphaComponent(0.10), stroke: gold.withAlphaComponent(0.55), width: 1.5, inset: 3)
        outline(h.orderable, fill: .clear, stroke: gold.withAlphaComponent(0.85), width: 2, inset: 3)
        outline(h.chosen, fill: gold.withAlphaComponent(0.28), stroke: gold, width: 3, inset: 3)
        outline(h.reach, fill: SKColor(red: 0.35, green: 0.65, blue: 1, alpha: 0.20), stroke: SKColor(red: 0.5, green: 0.75, blue: 1, alpha: 0.7), width: 1.5, inset: 4)
        outline(h.targets, fill: SKColor(red: 1, green: 0.25, blue: 0.2, alpha: 0.20), stroke: SKColor(red: 1, green: 0.35, blue: 0.3, alpha: 1), width: 3, inset: 3)
        outline(h.retreat, fill: SKColor(red: 1, green: 0.6, blue: 0.1, alpha: 0.28), stroke: SKColor(red: 1, green: 0.7, blue: 0.2, alpha: 1), width: 3, inset: 3)
        if let s = h.selected {
            outline([s], fill: .clear, stroke: SKColor(white: 1, alpha: 0.95), width: 3, inset: 1.5)
        }
    }

    // MARK: Ships

    static func color(_ f: Faction) -> SKColor {
        f == .commonwealth ? SKColor(red: 0.88, green: 0.27, blue: 0.32, alpha: 1)
                           : SKColor(red: 0.27, green: 0.80, blue: 0.52, alpha: 1)
    }

    /// Hull outlines, nose up.
    private static func hull(_ type: ShipType) -> [CGPoint] {
        func pts(_ raw: [(CGFloat, CGFloat)]) -> [CGPoint] { raw.map { CGPoint(x: $0.0, y: $0.1) } }
        switch type {
        case .fighter:
            return pts([(0, 7), (5, -5), (0, -2), (-5, -5)])
        case .destroyer:
            return pts([(0, 10), (4, 2), (7, -8), (0, -5), (-7, -8), (-4, 2)])
        case .cruiser:
            return pts([(0, 12), (5, 4), (5, -3), (10, -9), (0, -6), (-10, -9), (-5, -3), (-5, 4)])
        case .battleship:
            return pts([(0, 14), (6, 7), (8, -4), (12, -11), (4, -8), (0, -11), (-4, -8), (-12, -11), (-8, -4), (-6, 7)])
        case .flagship:
            return pts([(0, 20), (7, 11), (9, 0), (15, -6), (15, -14), (6, -11), (0, -16), (-6, -11), (-15, -14), (-15, -6), (-9, 0), (-7, 11)])
        }
    }

    private static func ship(_ type: ShipType, faction: Faction, scale: CGFloat) -> SKShapeNode {
        let path = CGMutablePath()
        let points = hull(type)
        for (i, p) in points.enumerated() {
            let q = CGPoint(x: p.x * scale, y: p.y * scale)
            if i == 0 { path.move(to: q) } else { path.addLine(to: q) }
        }
        path.closeSubpath()
        let node = SKShapeNode(path: path)
        node.fillColor = color(faction).withAlphaComponent(0.9)
        node.strokeColor = SKColor(white: 1, alpha: 0.8)
        node.lineWidth = 1
        // The fleet along the top edge faces down the board.
        if faction.baselineAtTop { node.zRotation = CGFloat.pi }
        return node
    }

    private func build(_ u: FleetUnit, into node: SKNode) {
        node.removeAllChildren()
        if u.type == .flagship {
            node.addChild(FleetScene.ship(.flagship, faction: u.faction, scale: 1))
            let side: CGFloat = u.faction.baselineAtTop ? 1 : -1
            let spots = [CGPoint(x: -22, y: 12 * side), CGPoint(x: 22, y: 12 * side), CGPoint(x: 0, y: 26 * side)]
            for i in 0..<min(u.capFighters, spots.count) {
                let cap = FleetScene.ship(.fighter, faction: u.faction, scale: 0.9)
                cap.position = spots[i]
                node.addChild(cap)
            }
        } else {
            let spots: [CGPoint]
            switch u.ships {
            case 1: spots = [CGPoint(x: 0, y: 0)]
            case 2: spots = [CGPoint(x: -12, y: 0), CGPoint(x: 12, y: 0)]
            case 3: spots = [CGPoint(x: 0, y: 11), CGPoint(x: -13, y: -9), CGPoint(x: 13, y: -9)]
            default: spots = [CGPoint(x: -12, y: 11), CGPoint(x: 12, y: 11), CGPoint(x: -12, y: -11), CGPoint(x: 12, y: -11)]
            }
            let scale: CGFloat = u.type == .battleship ? 0.82 : (u.type == .cruiser ? 0.9 : 1)
            for spot in spots {
                let s = FleetScene.ship(u.type, faction: u.faction, scale: scale)
                s.position = spot
                node.addChild(s)
            }
        }
        // A cloaked unit is drawn faint, inside a pale ring.
        node.alpha = u.cloaked ? 0.45 : 1
        if u.cloaked {
            let veil = SKShapeNode(circleOfRadius: FleetScene.radius * 0.74)
            veil.strokeColor = SKColor(red: 0.5, green: 0.95, blue: 0.9, alpha: 0.9)
            veil.lineWidth = 1.5
            veil.fillColor = SKColor(red: 0.3, green: 0.9, blue: 0.85, alpha: 0.12)
            veil.zPosition = -1
            node.addChild(veil)
        }
        if u.redAlertMarker {
            let ring = SKShapeNode(circleOfRadius: FleetScene.radius * 0.80)
            ring.strokeColor = SKColor(red: 1, green: 0.15, blue: 0.1, alpha: 0.95)
            ring.lineWidth = 2.5
            ring.fillColor = SKColor(red: 1, green: 0, blue: 0, alpha: 0.10)
            ring.zPosition = -1
            node.addChild(ring)
            let label = SKLabelNode(text: "RED ALERT")
            label.fontName = "Helvetica-Bold"
            label.fontSize = 8
            label.fontColor = SKColor(red: 1, green: 0.4, blue: 0.35, alpha: 1)
            label.position = CGPoint(x: 0, y: -FleetScene.radius * 0.72)
            node.addChild(label)
        }
    }

    // MARK: Keeping up with the game

    func sync(_ state: FleetState, highlights: FleetHighlights) {
        board = state.board
        if !builtGrid {
            buildGrid()
            builtGrid = true
            fitCamera()
        }
        if drawnFeatures != state.board.features { redrawFeatures(state.board.features) }
        drawHighlights(highlights)
        var alive: Set<Int> = []
        for u in state.units {
            alive.insert(u.id)
            let target = FleetScene.center(u.position)
            let node: SKNode
            if let existing = unitNodes[u.id] {
                node = existing
            } else {
                node = SKNode()
                node.position = target
                unitLayer.addChild(node)
                unitNodes[u.id] = node
            }
            let signature = "\(u.type.rawValue)|\(u.ships)|\(u.redAlertMarker)|\(u.cloaked)"
            if signatures[u.id] != signature {
                build(u, into: node)
                signatures[u.id] = signature
            }
            if hypot(node.position.x - target.x, node.position.y - target.y) > 0.5 {
                node.removeAction(forKey: "move")
                let move = SKAction.move(to: target, duration: 0.3)
                move.timingMode = .easeInEaseOut
                node.run(move, withKey: "move")
            }
        }
        for id in Array(unitNodes.keys) where !alive.contains(id) {
            if let node = unitNodes[id] {
                node.run(SKAction.sequence([SKAction.fadeOut(withDuration: 0.35), SKAction.removeFromParent()]))
            }
            unitNodes[id] = nil
            signatures[id] = nil
        }
    }

    /// A shot from one hex to another.
    func beam(from a: Hex, to b: Hex, faction: Faction) {
        let path = CGMutablePath()
        path.move(to: FleetScene.center(a))
        path.addLine(to: FleetScene.center(b))
        let node = SKShapeNode(path: path)
        node.strokeColor = FleetScene.color(faction)
        node.lineWidth = 3
        node.glowWidth = 5
        effectLayer.addChild(node)
        node.run(SKAction.sequence([SKAction.wait(forDuration: 0.12), SKAction.fadeOut(withDuration: 0.45), SKAction.removeFromParent()]))
    }

    /// A ship or squadron going up.
    func burst(at h: Hex) {
        let node = SKShapeNode(circleOfRadius: 8)
        node.position = FleetScene.center(h)
        node.fillColor = SKColor(red: 1, green: 0.75, blue: 0.3, alpha: 0.9)
        node.strokeColor = SKColor(red: 1, green: 0.95, blue: 0.7, alpha: 1)
        node.glowWidth = 6
        effectLayer.addChild(node)
        let grow = SKAction.group([SKAction.scale(to: 5, duration: 0.5), SKAction.fadeOut(withDuration: 0.5)])
        node.run(SKAction.sequence([grow, SKAction.removeFromParent()]))
    }
}
