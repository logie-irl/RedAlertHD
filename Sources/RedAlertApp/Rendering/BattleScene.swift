import SpriteKit
import AppKit
import GameCore

/// Renders a GameState. Never mutates game state; reports clicks via `onHexClick`.
final class BattleScene: SKScene {
    static let hexSize: CGFloat = 46

    var onHexClick: ((HexCoord) -> Void)?
    /// Shift-click (adds a machine gun to a cross fire).
    var onHexShiftClick: ((HexCoord) -> Void)?
    var onHexHover: ((HexCoord?) -> Void)?
    var showGrid = true { didSet { updateGridAlpha() } }
    var animationSpeed: Double = 1.0      // 0 = animations off
    /// True while a cinematic (the opening bombardment) is playing; clicks are ignored.
    private(set) var inputLocked = false

    private let world = SKNode()
    private let terrainLayer = SKNode()
    private let wildlifeLayer = SKNode()  // hares and rats, on the ground under the units
    private let skyLayer = SKNode()       // birds, over everything on the field
    private var wildlife = Wildlife()
    private let tokenLayer = SKNode()     // wire and shell crater tokens
    private let labelLayer = SKNode()     // place names printed on the map
    private let templateLayer = SKNode()  // reserve artillery template preview
    private let decalLayer = SKNode()     // persistent marks: blood
    private let corpseLayer = SKNode()    // the fallen stay where they fell
    private let sectorLayer = SKNode()
    private let gridLayer = SKNode()
    private let sectorLineLayer = SKNode()
    private let highlightLayer = SKNode()
    private let objectiveLayer = SKNode()
    private let unitLayer = SKNode()
    private let fxLayer = SKNode()
    private let cam = SKCameraNode()
    private var unitNodes: [Int: UnitNode] = [:]
    /// Units carried off (Stretcher Bearer) fade away instead of falling.
    private var evacuated: Set<Int> = []
    private var map: BattleMap?
    private var selecting = false
    private var lastHover: HexCoord?
    /// Unit changes (casualties, retreats, removals) wait until this time so dice land first.
    private var holdUntil: TimeInterval = 0
    /// Screen edges covered by floating panels; the map is framed in the remaining area.
    private var insetLeft: CGFloat = 0
    private var insetRight: CGFloat = 0
    /// Once the player pans or zooms, stop auto-framing until they reset the camera.
    private var userMovedCamera = false
    private var mapRect: CGRect = .zero
    /// Printed on the map border and used to pick the battle's light and weather.
    var mapTitle: String = ""
    private var atmosphere: SKNode?

    /// Seconds until queued dice and casualty animations have finished.
    var busyRemaining: TimeInterval { max(0, holdUntil - CACurrentMediaTime()) }

    override init(size: CGSize) {
        super.init(size: size)
        scaleMode = .resizeFill
        backgroundColor = SKColor(red: 0.10, green: 0.11, blue: 0.09, alpha: 1)
        addChild(world)
        for (z, layer) in [terrainLayer, tokenLayer, decalLayer, corpseLayer, wildlifeLayer, labelLayer, sectorLayer, gridLayer, sectorLineLayer, objectiveLayer, highlightLayer, templateLayer, unitLayer, fxLayer].enumerated() {
            layer.zPosition = CGFloat(z * 10)
            world.addChild(layer)
        }
        skyLayer.zPosition = fxLayer.zPosition - 2     // above the units, below shells and flashes
        world.addChild(skyLayer)
        addChild(cam)
        camera = cam
    }

    required init?(coder: NSCoder) { fatalError("not supported") }

    override func didMove(to view: SKView) {
        view.window?.acceptsMouseMovedEvents = true
        let area = NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeInKeyWindow, .inVisibleRect],
                                  owner: view, userInfo: nil)
        view.addTrackingArea(area)
        installGestureMonitor(for: view)
        // Now there is a view to render with: turn the ground into one picture, and drop the units
        // so they are rebuilt from baked figures on the redraw that `onReady` asks for.
        Bakery.view = view
        Bakery.flatten(terrainLayer, margin: 30)
        if Bakery.enabled {
            for node in unitNodes.values { node.removeFromParent() }
            unitNodes.removeAll()
            DispatchQueue.main.async { [weak self] in self?.onReady?() }
        }
    }

    /// Called once the battlefield is on screen, so the owner can draw the units again.
    var onReady: (() -> Void)?

    /// Switch baked drawing on or off (gear menu) and draw everything again that way.
    func setBaked(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Bakery.key)
        Bakery.reset()
        refreshGround()
    }

    // MARK: Geometry

    /// "Germans at the bottom" (gear menu): the battlefield is drawn turned half a circle, so the
    /// upper army sits at the foot of the screen. Display only: hexes, rules and saves are unchanged.
    /// The setting itself lives in `Palette.boardFlipped`, where the figure drawing can read it too.
    /// The board being drawn, for turning it about its middle.
    private static var boardSize = (width: 12, height: 11)

    static func center(_ c: HexCoord) -> CGPoint {
        let w = sqrt(3) * hexSize
        let x = w * (CGFloat(c.col) + ((c.row & 1) == 1 ? 0.5 : 0))
        let y = -hexSize * 1.5 * CGFloat(c.row)
        guard Palette.boardFlipped else { return CGPoint(x: x, y: y) }
        return CGPoint(x: w * (CGFloat(boardSize.width) - 0.5) - x, y: -hexSize * 1.5 * CGFloat(boardSize.height - 1) - y)
    }

    /// Turn the board round and draw everything again from the other side.
    func setFlipped(_ on: Bool) {
        guard on != Palette.boardFlipped else { return }
        Palette.boardFlipped = on
        UserDefaults.standard.set(on, forKey: "view.flipped")
        for node in unitNodes.values { node.removeFromParent() }
        unitNodes.removeAll()
        if let m = map { configure(map: m, labels: currentLabels) }
    }
    private var currentLabels: [MapLabel] = []

    static func hexPath(radius: CGFloat) -> CGPath {
        let p = CGMutablePath()
        for i in 0..<6 {
            let a = CGFloat.pi / 180 * (60 * CGFloat(i) - 30)
            let pt = CGPoint(x: radius * cos(a), y: radius * sin(a))
            if i == 0 { p.move(to: pt) } else { p.addLine(to: pt) }
        }
        p.closeSubpath()
        return p
    }

    func hex(at worldPoint: CGPoint) -> HexCoord? {
        guard let map else { return nil }
        var best: (HexCoord, CGFloat)?
        for c in map.allCoords {
            let p = Self.center(c)
            let d = hypot(p.x - worldPoint.x, p.y - worldPoint.y)
            if best == nil || d < best!.1 { best = (c, d) }
        }
        guard let b = best, b.1 < Self.hexSize else { return nil }
        return b.0
    }

    // MARK: Map

    func configure(map: BattleMap, labels: [MapLabel] = []) {
        self.map = map
        Self.boardSize = (map.width, map.height)
        currentLabels = labels
        decalLayer.removeAllChildren()
        corpseLayer.removeAllChildren()
        drawTerrain(map)
        drawTokens(map)
        drawLabels(labels)
        drawSectorLines(map: map)
        applyAtmosphere()
        chatter.reset()
        startIdleChatter()
        startWildlife(on: map)
        userMovedCamera = false
        fitCamera(animated: false)
        updateGridAlpha()
    }

    /// Redraw the ground after the ground year changes.
    func refreshGround() {
        if let m = map { drawTerrain(m); drawTokens(m) }
        applyAtmosphere()
        // Uniform details follow the year too (caps and spiked helmets early, steel helmets later):
        // drop the figures so the next sync draws them afresh.
        for node in unitNodes.values { node.removeFromParent() }
        unitNodes.removeAll()
    }

    /// Light and weather over the whole view (GraphicsOptions.lighting).
    private func applyAtmosphere() {
        atmosphere?.removeFromParent()
        atmosphere = nil
        guard GraphicsOptions.lighting else { return }
        let node = Atmosphere.build(seed: mapTitle, year: Palette.groundYear)
        cam.addChild(node)
        atmosphere = node
    }

    /// Tiles, half-hexes on the board edge, the trench network and the board frame.
    private func drawTerrain(_ map: BattleMap) {
        terrainLayer.removeAllChildren()
        gridLayer.removeAllChildren()
        var rng = SeededRNG(seed: 0xC0FFEE)
        for c in map.allCoords {
            let t = map.terrain(at: c)
            let p = Self.center(c)
            let tile = SKShapeNode(path: Self.hexPath(radius: Self.hexSize + 0.5))
            tile.position = p
            let jitter = CGFloat(rng.next() % 100) / 100 * 0.06 - 0.03
            tile.fillColor = Palette.terrainFill(t).blended(withFraction: abs(jitter) * 4,
                                                            of: jitter > 0 ? .white : .black) ?? Palette.terrainFill(t)
            tile.strokeColor = .clear
            terrainLayer.addChild(tile)
            TerrainArt.decorate(tile, terrain: t, rng: &rng, size: Self.hexSize)
            // A road, or the deck of a bridge, turned from its usual run up the board.
            let turn = map.rotation(at: c)
            if turn != 0, t == .road || t == .bridge || t == .footbridge {
                let holder = SKNode()
                holder.zRotation = -CGFloat(turn) * .pi / 6
                for child in tile.children where t == .road || child.name == "span" {
                    child.removeFromParent()
                    holder.addChild(child)
                }
                tile.addChild(holder)
            }

            let g = SKShapeNode(path: Self.hexPath(radius: Self.hexSize))
            g.position = p
            g.strokeColor = SKColor(white: 0.95, alpha: 0.6)
            g.lineWidth = 1
            g.fillColor = .clear
            gridLayer.addChild(g)
        }
        // Late-war ground: shell pocks and scorched patches on open country (decoration only; real
        // craters are tokens). None in 1914, many by 1918.
        let wear = Palette.groundWear
        if wear > 0.3 {
            var scars = SeededRNG(seed: 0x5CA2)
            for c in map.allCoords where map.terrain(at: c) == .open || map.terrain(at: c) == .hills {
                let count = Int((wear - 0.25) * 5 * CGFloat(scars.next() % 100) / 100 + 0.35)
                for _ in 0..<count {
                    let w = CGFloat(5 + scars.next() % 9), h = w * (0.55 + CGFloat(scars.next() % 30) / 100)
                    let pock = SKShapeNode(ellipseOf: CGSize(width: w, height: h))
                    let dx = CGFloat(scars.next() % 100) / 100 - 0.5, dy = CGFloat(scars.next() % 100) / 100 - 0.5
                    pock.position = CGPoint(x: Self.center(c).x + dx * Self.hexSize * 1.1, y: Self.center(c).y + dy * Self.hexSize * 1.0)
                    pock.fillColor = SKColor(red: 0.13, green: 0.10, blue: 0.07, alpha: 0.22 + wear * 0.2)
                    pock.strokeColor = SKColor(red: 0.42, green: 0.35, blue: 0.24, alpha: 0.35)
                    pock.lineWidth = 0.8
                    pock.zPosition = 1
                    terrainLayer.addChild(pock)
                }
            }
        }
        // Half-hexes at the ends of the offset rows: part of the board, never played on.
        // Drawn as plain half-hex polygons (inner half only) rather than with a crop node.
        let r = Self.hexSize + 0.5
        let halfW = sqrt(3) * r / 2
        for h in map.halfHexes {
            // Left edge: keep the right half; right edge: the left half. With the board turned
            // round, the hex beyond column 0 is on the right.
            let inward: CGFloat = (h.col < 0) != Palette.boardFlipped ? 1 : -1
            let path = CGMutablePath()
            path.move(to: CGPoint(x: 0, y: r))
            path.addLine(to: CGPoint(x: inward * halfW, y: r / 2))
            path.addLine(to: CGPoint(x: inward * halfW, y: -r / 2))
            path.addLine(to: CGPoint(x: 0, y: -r))
            path.closeSubpath()
            let half = SKShapeNode(path: path)
            half.position = Self.center(h)
            half.fillColor = Palette.terrainFill(.open).blended(withFraction: 0.45, of: .black) ?? .darkGray
            half.strokeColor = SKColor(white: 0, alpha: 0.3)
            terrainLayer.addChild(half)
        }
        // Trenches are drawn as one connected network over the tiles.
        let trenches = TrenchArt.network(map: map, hexSize: Self.hexSize) { Self.center($0) }
        trenches.zPosition = 2
        terrainLayer.addChild(trenches)

        // Vignette-ish lighting: a soft dark border around the map.
        // Corner to corner whichever way round the board is drawn.
        let cornerA = Self.center(HexCoord(0, 0)), cornerB = Self.center(HexCoord(map.width - 1, map.height - 1))
        let minX = min(cornerA.x, cornerB.x), maxX = max(cornerA.x, cornerB.x)
        let minY = min(cornerA.y, cornerB.y), maxY = max(cornerA.y, cornerB.y)
        let rect = CGRect(x: minX - Self.hexSize * 2, y: minY - Self.hexSize * 2,
                          width: maxX - minX + Self.hexSize * 4, height: maxY - minY + Self.hexSize * 4)
        let frame = SKShapeNode(rect: rect, cornerRadius: 12)
        frame.strokeColor = SKColor(white: 0, alpha: 0.5)
        frame.lineWidth = 18
        frame.glowWidth = 20
        frame.zPosition = 5
        terrainLayer.addChild(frame)
        if GraphicsOptions.dressing { drawBorder(rect) }
        mapRect = rect.insetBy(dx: Self.hexSize * 1.2, dy: Self.hexSize * 0.7)
        drawnCells = map.cells
        // The ground does not move: from here on it is a single picture.
        Bakery.flatten(terrainLayer, margin: 30)
    }

    /// A printed-map border: fine double rule, corner ticks and the battle's name on a plate.
    private func drawBorder(_ rect: CGRect) {
        let ink = SKColor(red: 0.90, green: 0.84, blue: 0.66, alpha: 0.62)
        for (inset, width) in [(CGFloat(-2), CGFloat(1.6)), (CGFloat(4), CGFloat(0.7))] {
            let rule = SKShapeNode(rect: rect.insetBy(dx: inset, dy: inset), cornerRadius: 10)
            rule.strokeColor = ink
            rule.lineWidth = width
            rule.fillColor = .clear
            rule.zPosition = 6
            terrainLayer.addChild(rule)
        }
        // Scale ticks along the top and bottom rules, as on a trench map.
        let ticks = CGMutablePath()
        var x = rect.minX + 30
        while x < rect.maxX - 30 {
            for y in [rect.maxY + 2, rect.minY - 2] {
                ticks.move(to: CGPoint(x: x, y: y - 3))
                ticks.addLine(to: CGPoint(x: x, y: y + 3))
            }
            x += Self.hexSize * sqrt(3) / 2
        }
        let tickNode = SKShapeNode(path: ticks)
        tickNode.strokeColor = ink.withAlphaComponent(0.4)
        tickNode.lineWidth = 0.7
        tickNode.zPosition = 6
        terrainLayer.addChild(tickNode)

        guard !mapTitle.isEmpty else { return }
        let label = SKLabelNode(fontNamed: "Georgia-Bold")
        label.text = "\(mapTitle.uppercased())  ·  \(Palette.groundYear)"
        label.fontSize = 13
        label.fontColor = SKColor(red: 0.96, green: 0.91, blue: 0.74, alpha: 0.95)
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        label.position = CGPoint(x: rect.midX, y: rect.maxY + 1)
        label.zPosition = 8
        let plate = SKShapeNode(rectOf: CGSize(width: label.frame.width + 28, height: 20), cornerRadius: 4)
        plate.position = label.position
        plate.fillColor = SKColor(red: 0.13, green: 0.12, blue: 0.09, alpha: 0.96)
        plate.strokeColor = ink
        plate.lineWidth = 1
        plate.zPosition = 7
        terrainLayer.addChild(plate)
        terrainLayer.addChild(label)
    }

    private var drawnCells: [Terrain] = []
    private var drawnWire: Set<HexCoord> = []
    private var drawnCraters: Set<HexCoord> = []

    /// Wire and shell-crater tokens on top of the tiles.
    /// Crater token nodes by hex, so the opening barrage can reveal them as its shells land.
    private var craterNodes: [HexCoord: SKNode] = [:]

    private func drawTokens(_ map: BattleMap) {
        tokenLayer.removeAllChildren()
        craterNodes = [:]
        var rng = SeededRNG(seed: 0xBA4BED)
        for h in map.craters.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            let n = SKNode()
            n.position = Self.center(h)
            let box = SeededRNGBox(seed: rng.next())
            // A big main crater with a scorched ring, and a smaller one beside it: clearly a shell hole.
            let scorch = SKShapeNode(path: Blob.path(radius: Self.hexSize * 0.62, squash: 0.75, jag: 0.4, points: 14, rng: box))
            scorch.fillColor = SKColor(red: 0.13, green: 0.10, blue: 0.07, alpha: 0.38)
            scorch.strokeColor = .clear
            n.addChild(scorch)
            CraterArt.addCrater(to: n, radius: Self.hexSize * 0.42, at: CGPoint(x: box.spread(5), y: box.spread(3)), rng: box)
            CraterArt.addCrater(to: n, radius: Self.hexSize * 0.2, at: CGPoint(x: box.spread(Self.hexSize * 0.45), y: box.spread(Self.hexSize * 0.3)), rng: box)
            if GraphicsOptions.dressing, Palette.groundWear >= 0.7 {
                TerrainDetail.addWater(to: n, radius: Self.hexSize * 0.24, at: CGPoint(x: box.spread(3), y: box.spread(2) - 2), box: box)
            }
            tokenLayer.addChild(n)
            craterNodes[h] = n
        }
        // Fortified positions: a horseshoe of sandbags facing the enemy on both sides of the hex.
        for h in (map.fortified ?? []).sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            let n = SKNode()
            n.position = Self.center(h)
            n.zPosition = 2
            for i in 0..<12 {
                let a = CGFloat(i) / 12 * 2 * .pi + 0.2
                let bag = SKShapeNode(rectOf: CGSize(width: 12, height: 7), cornerRadius: 3)
                bag.position = CGPoint(x: cos(a) * Self.hexSize * 0.66, y: sin(a) * Self.hexSize * 0.52)
                bag.zRotation = a + .pi / 2
                bag.fillColor = SKColor(red: 0.70, green: 0.63, blue: 0.45, alpha: 1)
                bag.strokeColor = SKColor(red: 0.25, green: 0.20, blue: 0.12, alpha: 0.9)
                bag.lineWidth = 0.8
                n.addChild(bag)
            }
            tokenLayer.addChild(n)
        }
        for h in map.wire.sorted(by: { ($0.row, $0.col) < ($1.row, $1.col) }) {
            let n = SKShapeNode(path: Self.hexPath(radius: Self.hexSize * 0.98))
            n.position = Self.center(h)
            n.fillColor = .clear
            n.strokeColor = .clear
            TerrainArt.decorate(n, terrain: .wire, rng: &rng, size: Self.hexSize)
            tokenLayer.addChild(n)
        }
        drawnWire = map.wire
        drawnCraters = map.craters
    }

    private func drawLabels(_ labels: [MapLabel]) {
        labelLayer.removeAllChildren()
        for l in labels {
            let t = SKLabelNode(fontNamed: "Georgia-Bold")
            t.text = l.text
            t.fontSize = 13
            t.fontColor = SKColor(red: 0.97, green: 0.93, blue: 0.80, alpha: 0.82)
            t.verticalAlignmentMode = .center
            let p = Self.center(HexCoord(l.col, l.row))
            t.position = CGPoint(x: p.x, y: p.y - Self.hexSize * 0.55)
            let shadow = t.copy() as! SKLabelNode
            shadow.fontColor = SKColor(white: 0, alpha: 0.7)
            shadow.position = CGPoint(x: t.position.x + 1, y: t.position.y - 1)
            labelLayer.addChild(shadow)
            labelLayer.addChild(t)
        }
    }

    /// Reserve artillery template preview: the target hex and the six numbered hexes around it.
    func showTemplate(target: HexCoord?, ring: [HexCoord]) {
        templateLayer.removeAllChildren()
        guard let target else { return }
        let centre = SKShapeNode(path: Self.hexPath(radius: Self.hexSize - 3))
        centre.position = Self.center(target)
        centre.fillColor = SKColor(red: 0.9, green: 0.3, blue: 0.1, alpha: 0.28)
        centre.strokeColor = SKColor(red: 1, green: 0.55, blue: 0.2, alpha: 0.95)
        centre.lineWidth = 3
        templateLayer.addChild(centre)
        let cross = SKLabelNode(text: "✛")
        cross.fontSize = 26
        cross.fontColor = SKColor(red: 1, green: 0.85, blue: 0.6, alpha: 0.9)
        cross.verticalAlignmentMode = .center
        cross.position = Self.center(target)
        templateLayer.addChild(cross)
        for (i, h) in ring.enumerated() {
            let hex = SKShapeNode(path: Self.hexPath(radius: Self.hexSize - 4))
            hex.position = Self.center(h)
            hex.fillColor = SKColor(red: 0.85, green: 0.45, blue: 0.1, alpha: 0.12)
            hex.strokeColor = SKColor(red: 1, green: 0.6, blue: 0.25, alpha: 0.6)
            hex.lineWidth = 1.5
            templateLayer.addChild(hex)
            let n = SKLabelNode(fontNamed: "Georgia-Bold")
            n.text = "\(i + 1)"
            n.fontSize = 15
            n.fontColor = SKColor(red: 1, green: 0.9, blue: 0.7, alpha: 0.95)
            n.verticalAlignmentMode = .center
            n.position = Self.center(h)
            templateLayer.addChild(n)
        }
    }

    /// Dashed section boundaries. Each line runs through the hexes shared by a flank and the
    /// centre (those hexes belong to both). Labels sit along each player's own edge.
    private func drawSectorLines(map: BattleMap) {
        sectorLineLayer.removeAllChildren()
        let w = sqrt(3) * Self.hexSize
        let third = map.width / 3
        let edgeYs = [Self.center(HexCoord(0, 0)).y, Self.center(HexCoord(0, map.height - 1)).y]
        let top = (edgeYs.max() ?? 0) + Self.hexSize * 1.05
        let bottom = (edgeYs.min() ?? 0) - Self.hexSize * 1.05
        // Average column offset of odd/even rows is +0.25 hex width.
        // The lines pass between columns 3|4 and 7|8 of the full rows and through the middle of
        // hexes 3 and 7 of the offset rows: x = (third - 0.5) and (2 * third - 0.5) hex widths.
        // With the board turned round the lines turn with it.
        let boundaries = [CGFloat(third) - 0.5, CGFloat(2 * third) - 0.5].map { $0 * w }
            .map { Palette.boardFlipped ? w * (CGFloat(map.width) - 0.5) - $0 : $0 }.sorted()
        for x in boundaries {
            let p = CGMutablePath()
            p.move(to: CGPoint(x: x, y: top))
            p.addLine(to: CGPoint(x: x, y: bottom))
            let dashed = p.copy(dashingWithPhase: 0, lengths: [14, 10])
            let shadow = SKShapeNode(path: dashed)
            shadow.strokeColor = SKColor(white: 0, alpha: 0.28)
            shadow.lineWidth = 3.2
            shadow.position = CGPoint(x: 1, y: -1)
            sectorLineLayer.addChild(shadow)
            let line = SKShapeNode(path: dashed)
            line.strokeColor = SKColor(red: 0.95, green: 0.90, blue: 0.75, alpha: 0.42)
            line.lineWidth = 1.8
            line.lineCap = .round
            sectorLineLayer.addChild(line)
        }
        // Flank labels from each side's point of view (the top player's are upside down,
        // as they would read across a real table).
        let edgeXs = [Self.center(HexCoord(0, 0)).x, Self.center(HexCoord(map.width - 1, 0)).x]
        let left = edgeXs.min() ?? 0, right = edgeXs.max() ?? 0
        let xs = [(left + boundaries[0]) / 2, (boundaries[0] + boundaries[1]) / 2, (boundaries[1] + right) / 2]
        let names = ["LEFT FLANK", "CENTRE", "RIGHT FLANK"]
        for (i, x) in xs.enumerated() {
            for topEdge in [false, true] {
                let l = SKLabelNode(fontNamed: "Georgia-Bold")
                l.text = topEdge ? names[2 - i] : names[i]
                l.fontSize = 11
                l.fontColor = SKColor(red: 0.95, green: 0.90, blue: 0.75, alpha: 0.38)
                l.verticalAlignmentMode = .center
                l.position = CGPoint(x: x, y: topEdge ? top + 6 : bottom - 6)
                if topEdge { l.zRotation = .pi }
                sectorLineLayer.addChild(l)
            }
        }
    }

    private func updateGridAlpha() {
        let target: CGFloat = showGrid ? (selecting ? 0.45 : 0.12) : (selecting ? 0.3 : 0)
        gridLayer.run(.fadeAlpha(to: target, duration: 0.2))
    }

    // MARK: Sync with state

    func sync(state: GameState, moves: Set<HexCoord>, targets: Set<HexCoord>, selected: HexCoord?, sectors: [Sector],
              sectorSide: Side? = nil, previewUnits: Set<Int> = []) {
        if state.map.cells != drawnCells { drawTerrain(state.map) }
        if state.map.wire != drawnWire || state.map.craters != drawnCraters {
            // Tokens change after the dice land (artillery craters, wire cut).
            let wait = busyRemaining
            if wait > 0 {
                let m = state.map
                tokenLayer.run(.sequence([.wait(forDuration: wait), .run { [weak self] in self?.drawTokens(m) }]), withKey: "tokens")
                drawnWire = m.wire
                drawnCraters = m.craters
            } else {
                drawTokens(state.map)
            }
        }
        let eligible = Set(GameEngine.eligibleUnits(in: state).map(\.id)).union(previewUnits)
        let live = Set(state.units.map(\.id))
        let wait = busyRemaining
        for (id, node) in unitNodes where !live.contains(id) {
            if evacuated.remove(id) != nil {
                node.run(.sequence([.wait(forDuration: wait),
                                    .group([.fadeOut(withDuration: dur(0.8)), .moveBy(x: 0, y: -20, duration: dur(0.8))]),
                                    .removeFromParent()]), withKey: "sync")
            } else {
                // Wiped out: every remaining figure falls and is left lying on the field.
                node.run(.sequence([.wait(forDuration: wait), .run { [weak node] in node?.fallAll() },
                                    .wait(forDuration: 0.8), .removeFromParent()]), withKey: "sync")
            }
            unitNodes[id] = nil
        }
        for u in state.units {
            let node: UnitNode
            if let n = unitNodes[u.id] {
                node = n
            } else {
                node = UnitNode(unit: u)
                node.corpseLayer = corpseLayer
                node.position = Self.center(u.position)
                unitLayer.addChild(node)
                unitNodes[u.id] = node
            }
            let ordered = state.ordered.contains(u.id), isEligible = eligible.contains(u.id)
            let dest = Self.center(u.position)
            let apply: () -> Void = { [weak self, weak node] in
                guard let self, let node else { return }
                node.update(unit: u, ordered: ordered, eligible: isEligible)
                node.setRanged(state.isRanged(u))
                node.zPosition = -dest.y / 1000      // lower rows draw in front (2.5D)
                if node.position != dest {
                    let time = self.dur(GraphicsOptions.figures ? 0.6 : 0.35)
                    let a = SKAction.move(to: dest, duration: time)
                    a.timingMode = .easeInEaseOut
                    // A tank turns to face its road first, then drives.
                    let turn = node.turnTank(toward: dest, within: time)
                    node.run(turn > 0 ? .sequence([.wait(forDuration: turn), a]) : a, withKey: "move")
                    node.march(duration: time)
                }
            }
            node.removeAction(forKey: "sync")
            if wait > 0 {
                // Keep highlight rings current now; strength and position change once the dice settle.
                node.setMarks(ordered: ordered, eligible: isEligible)
                node.run(.sequence([.wait(forDuration: wait), .run(apply)]), withKey: "sync")
            } else {
                apply()
            }
        }

        highlightLayer.removeAllChildren()
        sectorLayer.removeAllChildren()
        objectiveLayer.removeAllChildren()
        for (i, o) in state.objectives.enumerated() {
            let holder = state.objectiveHolders[i]
            let ringColor = holder.map(Palette.sideColor) ?? SKColor(red: 0.9, green: 0.8, blue: 0.45, alpha: 1)
            // Groups (trench lines, hills, towns) get a thinner ring on every hex.
            for h in o.hexes {
                let ring = SKShapeNode(path: Self.hexPath(radius: Self.hexSize - (o.hexes.count > 1 ? 7 : 5)))
                ring.position = Self.center(h)
                ring.strokeColor = ringColor.withAlphaComponent(o.hexes.count > 1 ? 0.55 : 1)
                ring.lineWidth = o.hexes.count > 1 ? 1.6 : 3
                ring.glowWidth = o.hexes.count > 1 ? 0 : 2
                ring.fillColor = ringColor.withAlphaComponent(o.hexes.count > 1 ? 0.04 : 0.10)
                objectiveLayer.addChild(ring)
            }
            // One medal marker per objective, on its first hex, showing its value.
            let anchor = Self.center(o.coord)
            let medal = SKShapeNode(circleOfRadius: 8)
            medal.position = CGPoint(x: anchor.x + (o.hexes.count > 1 ? Self.hexSize * 0.5 : 0), y: anchor.y + Self.hexSize * 0.62)
            medal.fillColor = ringColor
            medal.strokeColor = SKColor(white: 0, alpha: 0.7)
            medal.lineWidth = 1.5
            objectiveLayer.addChild(medal)
            let star = SKLabelNode(text: o.value > 1 ? "\(o.value)" : (o.kind == .permanent ? "P" : "★"))
            star.fontName = "Georgia-Bold"
            star.fontSize = 10
            star.fontColor = .black
            star.verticalAlignmentMode = .center
            star.position = medal.position
            objectiveLayer.addChild(star)
        }
        if let map {
            for c in map.allCoords where state.sectors(of: c, for: sectorSide ?? state.activeSide).contains(where: { sectors.contains($0) }) {
                let s = SKShapeNode(path: Self.hexPath(radius: Self.hexSize - 1))
                s.position = Self.center(c)
                s.fillColor = SKColor(red: 0.95, green: 0.85, blue: 0.5, alpha: 0.09)
                s.strokeColor = .clear
                sectorLayer.addChild(s)
            }
        }
        for m in moves { addHighlight(m, fill: SKColor(red: 0.45, green: 0.75, blue: 0.4, alpha: 0.30), stroke: .clear) }
        for t in targets { addHighlight(t, fill: SKColor(red: 0.85, green: 0.2, blue: 0.15, alpha: 0.30),
                                        stroke: SKColor(red: 1, green: 0.3, blue: 0.2, alpha: 0.9)) }
        if let sel = selected {
            addHighlight(sel, fill: .clear, stroke: SKColor(red: 1, green: 0.9, blue: 0.5, alpha: 1), width: 3)
        }
        selecting = selected != nil
        updateGridAlpha()
    }

    private func addHighlight(_ c: HexCoord, fill: SKColor, stroke: SKColor, width: CGFloat = 2) {
        let h = SKShapeNode(path: Self.hexPath(radius: Self.hexSize - 3))
        h.position = Self.center(c)
        h.fillColor = fill
        h.strokeColor = stroke
        h.lineWidth = width
        highlightLayer.addChild(h)
    }

    private func dur(_ t: Double) -> TimeInterval { animationSpeed <= 0 ? 0 : t / animationSpeed }

    // MARK: Sound

    /// Stereo position of a battlefield point relative to the camera (−1 left … 1 right).
    private func pan(_ p: CGPoint) -> Float {
        let sp = convert(p, from: world)
        let half = max(1, size.width * cam.xScale / 2)
        return Float(max(-1, min(1, (sp.x - cam.position.x) / half))) * 0.8
    }

    private func sfx(_ e: SoundFX.Effect, at p: CGPoint, volume: Float = 1, delay: Double = 0) {
        SoundFX.shared.play(e, volume: volume, pan: pan(p), delay: delay)
    }

    /// The firing sound for each weapon, timed to the tracers and shells.
    private func weaponSound(_ kind: UnitKind, from a: CGPoint, to b: CGPoint, speed: Double) {
        let k = max(speed, 0.0001)
        switch kind {
        case .infantry:
            for (i, v) in [Float(1), 0.8, 0.65].enumerated() { sfx(.rifle, at: a, volume: v, delay: Double(i) * 0.09 / k) }
        case .machineGun:
            sfx(.machineGun, at: a)
        case .mortar:
            sfx(.mortarLaunch, at: a)
            if speed > 0 {
                sfx(.whistle, at: b, volume: 0.5, delay: 0.1 / k)
                sfx(.explosion, at: b, volume: 0.75, delay: 0.75 / k)
            }
        case .fieldArtillery:
            sfx(.distantBoom, at: a)
            if speed > 0 { sfx(.explosion, at: b, volume: 0.85, delay: 0.35 / k) }
        case .tank:
            sfx(.machineGun, at: a)
            sfx(.distantBoom, at: a, volume: 0.7, delay: 0.05 / k)
        }
    }

    // MARK: Event effects (called before sync so nodes are still at their old positions)

    /// Running delay for the shells of one artillery strike (each hex lands in turn).
    private var artilleryClock = 0.0

    // MARK: Soldiers' remarks

    private let chatter = ChatterDirector()

    /// Show a speech bubble over a unit for a few seconds.
    private func say(_ line: ChatterLine, over node: UnitNode, after delay: TimeInterval = 0.5) {
        let bubble = ChatterArt.bubble(line)
        // Keep it readable when the view is zoomed out.
        let size = min(2.4, max(1, cam.xScale))
        // The bubble belongs to the unit, so it travels with the men when they move, advance or fall back
        // and is never left hanging over the hex they have just left.
        bubble.position = CGPoint(x: 0, y: 30)
        bubble.zPosition = 60
        bubble.setScale(0.1)
        bubble.alpha = 0
        node.addChild(bubble)
        let pop = SKAction.group([.scale(to: size, duration: 0.16), .fadeIn(withDuration: 0.12)])
        pop.timingMode = .easeOut
        bubble.run(.sequence([.wait(forDuration: delay), pop, .wait(forDuration: 3.2),
                              .group([.fadeOut(withDuration: 0.5), .moveBy(x: 0, y: 8, duration: 0.5)]), .removeFromParent()]))
    }

    /// Pick at most one remark from what has just happened.
    private func remark(on events: [GameEvent]) {
        guard GraphicsOptions.chatter, animationSpeed > 0 else { return }
        // (weight, unit, moment): the weightiest thing that happened is the one worth a word.
        var found: [(Int, UnitNode, ChatterMoment)] = []
        for e in events {
            switch e {
            case .unitOrdered(let id):
                guard let n = unitNodes[id] else { continue }
                if n.kind == .tank { found.append((1, n, .tankOrdered)) }
                else if n.specialist == .officer { found.append((1, n, .officerOrder)) }
                else {
                    let mood: ChatterMoment = Int.random(in: 0..<4) == 0 ? .reluctant : .ordered
                    found.append((1, n, mood))
                }
            case .diceRolled(let a, _, _):
                guard let n = unitNodes[a] else { continue }
                switch n.kind {
                case .tank: found.append((1, n, .tankFire))
                case .machineGun: found.append((1, n, .mgAfter))
                case .mortar, .fieldArtillery: found.append((1, n, .mortarAfter))
                case .infantry: found.append((1, n, .fire))
                }
            case .unitHit(let id, _, let remaining):
                guard let n = unitNodes[id], n.kind != .tank, remaining > 0 else { continue }
                if remaining == 1 { found.append((4, n, .lastMan)) } else { found.append((2, n, .losses)) }
            case .unitRetreated(let id, _, _):
                if let n = unitNodes[id] { found.append((2, n, .retreat)) }
            case .unitAdvanced(let id, _, _, _):
                if let n = unitNodes[id], n.kind != .tank { found.append((3, n, .wonClose)) }
            case .shellsLanded(let hex, _, _):
                if let n = unitNodes.values.first(where: { self.hex(at: $0.position) == hex }), n.kind != .tank { found.append((2, n, .shellfire)) }
            case .unitMoved(let id, _, let to):
                guard let n = unitNodes[id] else { continue }
                if n.kind == .tank {
                    // The first enemy to see a tank close by has something to say about it.
                    let watcher = unitNodes.values
                        .filter { $0.side != n.side && $0.kind != .tank }
                        .compactMap { w in self.hex(at: w.position).map { (w, $0.distance(to: to)) } }
                        .filter { $0.1 <= 3 }
                        .min { $0.1 < $1.1 }
                    if let w = watcher?.0, chatter.firstSightOfTank(by: w.side) { found.append((5, w, .seesTank)) }
                } else if map?.hasWire(to) == true {
                    found.append((3, n, .wire))
                }
            case .tankBogRolled(let id, _, let bogged):
                if bogged, let n = unitNodes[id] { found.append((5, n, .tankBog)) }
            case .tankRecoverRolled(let id, _, let free):
                if free, let n = unitNodes[id] { found.append((5, n, .tankFree)) }
            default:
                break
            }
        }
        guard let top = found.max(by: { $0.0 < $1.0 }) else { return }
        // Routine moments only draw a remark now and then.
        if top.0 <= 1 && Int.random(in: 0..<3) != 0 { return }
        guard let line = chatter.line(for: top.2, nation: Palette.nation(top.1.side), urgent: top.0 >= 4) else { return }
        say(line, over: top.1, after: top.0 >= 2 ? 0.9 : 0.4)
    }

    /// Animals come and go while the battle is quiet (gear menu: Wildlife).
    private func startWildlife(on map: BattleMap) {
        removeAction(forKey: "wildlife")
        wildlifeLayer.removeAllChildren()
        skyLayer.removeAllChildren()
        wildlife.configure(map: map, bounds: mapRect, year: Palette.groundYear) { Self.center($0) }
        let tick = SKAction.run { [weak self] in
            guard let self, Wildlife.enabled, self.animationSpeed > 0, !self.inputLocked else { return }
            let calm = UserDefaults.standard.object(forKey: Palette.saveEnergyKey) as? Bool ?? true
            self.wildlife.stir(ground: self.wildlifeLayer, sky: self.skyLayer, occupied: self.unitNodes.values.map(\.position), calm: calm)
        }
        run(.repeatForever(.sequence([.wait(forDuration: 9, withRange: 8), tick])), withKey: "wildlife")
    }

    /// A shell or a burst of fire at a point: the animals near it bolt.
    private func startleWildlife(at p: CGPoint) {
        wildlife.startle(at: p, ground: wildlifeLayer, sky: skyLayer)
    }

    /// Switch the animals on or off (gear menu).
    func setWildlife(_ on: Bool) {
        UserDefaults.standard.set(on, forKey: Wildlife.key)
        if !on { wildlifeLayer.removeAllChildren(); skyLayer.removeAllChildren() }
    }

    /// In quiet moments, now and then, someone passes a remark about the food or the mud.
    private func startIdleChatter() {
        removeAction(forKey: "idleChatter")
        let tick = SKAction.run { [weak self] in
            guard let self, GraphicsOptions.chatter, self.animationSpeed > 0, !self.inputLocked,
                  self.busyRemaining == 0, self.chatter.quietFor > 26, Int.random(in: 0..<3) == 0,
                  let speaker = self.unitNodes.values.filter({ $0.kind != .tank }).randomElement(),
                  let line = self.chatter.line(for: .idle, nation: Palette.nation(speaker.side), urgent: false) else { return }
            self.say(line, over: speaker, after: 0)
        }
        run(.repeatForever(.sequence([.wait(forDuration: 8, withRange: 4), tick])), withKey: "idleChatter")
    }

    func play(events: [GameEvent]) {
        remark(on: events)
        let speed = animationSpeed
        var settle = 0.0
        artilleryClock = 0
        var lastShooter = CGPoint.zero
        for e in events {
            switch e {
            case .crossFire(let guns, let t, _):
                // The supporting guns open up with the lead gun (whose fire comes with the dice roll).
                guard let tn = unitNodes[t] else { continue }
                for (i, id) in guns.dropFirst().enumerated() {
                    guard let gn = unitNodes[id] else { continue }
                    sfx(.machineGun, at: gn.position, volume: 0.8, delay: speed > 0 ? Double(i + 1) * 0.08 / speed : 0)
                    if speed > 0 {
                        Effects.fire(.machineGun, from: gn.position, to: tn.position, in: fxLayer, speed: speed)
                        if GraphicsOptions.effects { Effects.powderSmoke(at: gn.position, in: fxLayer, speed: speed) }
                    }
                }
            case .tankBogRolled(let id, let rolls, let bogged):
                // Bog dice tumble beside the tank; mud flies if it sticks.
                guard let n = unitNodes[id] else { continue }
                if speed > 0 {
                    sfx(.diceRattle, at: n.position, volume: 0.6)
                    DiceArt.roll(rolls, from: CGPoint(x: n.position.x, y: n.position.y + 70), to: n.position, close: true, in: fxLayer, speed: speed)
                    if bogged { Effects.dust(at: n.position, in: fxLayer, speed: speed, amount: 10) }
                    holdUntil = max(holdUntil, CACurrentMediaTime() + DiceArt.settleTime(speed: speed) * 0.6)
                }
            case .tankConfirmRolled(let id, let rolls, let hits):
                guard let n = unitNodes[id] else { continue }
                let p = n.position, layer = fxLayer
                let wait = settle
                fxLayer.run(.sequence([.wait(forDuration: wait), .run { [weak self] in
                    if speed > 0 {
                        DiceArt.roll(rolls, from: CGPoint(x: p.x, y: p.y + 90), to: p, close: false, in: layer, speed: speed)
                        if hits > 0 { Effects.explosion(at: p, in: layer, speed: speed, scale: 0.7); self?.startleWildlife(at: p) }
                    }
                    self?.sfx(hits > 0 ? .explosion : .impact, at: p, volume: hits > 0 ? 0.8 : 0.5)
                }]))
                settle = wait + (speed > 0 ? DiceArt.settleTime(speed: speed) : 0)
                holdUntil = max(holdUntil, CACurrentMediaTime() + settle)
            case .tankRecoverRolled(let id, let rolls, _):
                guard let n = unitNodes[id], speed > 0 else { continue }
                sfx(.diceRattle, at: n.position, volume: 0.6)
                DiceArt.roll(rolls, from: CGPoint(x: n.position.x, y: n.position.y + 70), to: n.position, close: false, in: fxLayer, speed: speed)
            case .diceRolled(let a, let t, let rolls):
                guard let an = unitNodes[a], let tn = unitNodes[t] else { continue }
                lastShooter = an.position
                weaponSound(an.kind, from: an.position, to: tn.position, speed: speed)
                if speed > 0 { sfx(.diceRattle, at: tn.position, volume: 0.8, delay: 0.3 / speed) }
                if speed > 0 {
                    Effects.fire(an.kind, from: an.position, to: tn.position, in: fxLayer, speed: speed)
                    let close = hex(at: an.position).flatMap { ah in hex(at: tn.position).map { ah.distance(to: $0) == 1 } } ?? false
                    if GraphicsOptions.effects {
                        // Powder smoke over the firers, earth kicked up by the rounds that miss, a jolt in a melee.
                        Effects.powderSmoke(at: an.position, in: fxLayer, speed: speed)
                        let misses = rolls.filter { let f = DieFace(roll: $0); return !(f == .soldier || f == .burst || (close && f == .deadly)) }.count
                        if !close, an.kind != .mortar, misses > 0 {
                            Effects.dirtKicks(around: tn.position, count: min(4, misses + 1), delay: 0.25 / speed, in: fxLayer, speed: speed)
                        }
                        if close { shake(1.6) }
                    }
                    DiceArt.roll(rolls, from: an.position, to: tn.position, close: close, in: fxLayer, speed: speed)
                    settle = DiceArt.settleTime(speed: speed) + 0.15 / speed
                    holdUntil = max(holdUntil, CACurrentMediaTime() + settle)
                }
            case .unitHit(let id, let hits, _):
                // Blood sprays away from the shooter and pools where the unit was hit.
                guard let n = unitNodes[id] else { continue }
                let p = n.position
                let dir = CGVector(dx: p.x - lastShooter.x, dy: p.y - lastShooter.y)
                let decals = decalLayer, fx = fxLayer
                sfx(.impact, at: p, volume: min(1, 0.5 + Float(hits) * 0.2), delay: settle)
                decalLayer.run(.sequence([.wait(forDuration: settle), .run {
                    BloodArt.spray(at: p, hits: hits, away: dir, in: fx, speed: speed)
                    BloodArt.splatter(at: p, amount: hits, in: decals)
                }]))
            case .unitDestroyed(let id, _):
                if let n = unitNodes[id] {
                    sfx(.medal, at: n.position, volume: 0.8, delay: settle + 0.35)
                    let p = n.position, layer = fxLayer, decals = decalLayer, side = n.side
                    fxLayer.run(.sequence([.wait(forDuration: settle), .run {
                        BloodArt.gore(at: p, in: layer, decals: decals, speed: speed)
                        BloodArt.droppedHelmet(side, at: p, in: decals)
                        if speed > 0 { Effects.smokePuff(at: p, in: layer, speed: speed) }
                    }]))
                }
            case .unitRemoved(let id):
                evacuated.insert(id)
            case .unitExited(let id, _):
                // Broke through: marches off the far edge.
                evacuated.insert(id)
                if let n = unitNodes[id] {
                    let dy: CGFloat = Palette.atTop(n.side) ? -160 : 160
                    n.run(.group([.moveBy(x: 0, y: dy, duration: dur(1.0)), .fadeOut(withDuration: dur(1.0))]))
                }
            case .artilleryFired(let side, let target, _, _):
                // Distant guns, then shells whistle in on the template.
                SoundFX.shared.play(.distantBoom, volume: 0.6)
                if speed > 0 {
                    let p = Self.center(target)
                    for k in 0..<3 {
                        Effects.incomingShell(to: CGPoint(x: p.x + .random(in: -30...30), y: p.y + .random(in: -20...20)),
                                              delay: 0.2 + Double(k) * 0.12, in: fxLayer, speed: speed) {}
                    }
                    sfx(.whistle, at: p, volume: 0.5)
                    _ = side
                    artilleryClock = 0.75 / speed
                    holdUntil = max(holdUntil, CACurrentMediaTime() + artilleryClock)
                }
            case .shellsLanded(let hex, let faces, let onTarget):
                let p = Self.center(hex)
                let delay = artilleryClock
                artilleryClock += speed > 0 ? 0.55 / speed : 0
                let layer = fxLayer
                fxLayer.run(.sequence([.wait(forDuration: delay), .run { [weak self] in
                    if speed > 0 {
                        Effects.explosion(at: p, in: layer, speed: speed, scale: onTarget ? 1.1 : 0.8)
                        self?.startleWildlife(at: p)
                        DiceArt.roll(faces, from: CGPoint(x: p.x, y: p.y + 120), to: p, close: onTarget, in: layer, speed: speed)
                    }
                    self?.sfx(.explosion, at: p, volume: onTarget ? 0.9 : 0.65)
                    let extras = GraphicsOptions.effects
                    self?.shake(extras ? (onTarget ? 7 : 3.5) : (onTarget ? 4 : 2))
                    if extras, let decals = self?.decalLayer { Effects.scorchMark(at: p, in: decals, scale: onTarget ? 1.1 : 0.8) }
                    if GraphicsOptions.lighting { Effects.lingeringSmoke(at: p, in: layer, speed: speed) }
                    if GraphicsOptions.terrain, let t = self?.map?.terrain(at: hex), t == .building || t == .fortifiedBuilding,
                       let decals = self?.decalLayer {
                        TerrainDetail.shellDamage(at: p, in: decals)
                    }
                }]))
                settle = delay + (speed > 0 ? DiceArt.settleTime(speed: speed) : 0)
                holdUntil = max(holdUntil, CACurrentMediaTime() + settle)
            case .objectiveTaken:
                SoundFX.shared.play(.medal, volume: 0.7, delay: settle + 0.2)
            case .gameWon(let side):
                // Each army has its own victory music.
                let fanfare: SoundFX.Effect = Palette.nation(side) == .french ? .victoryFrench : (Palette.nation(side).parent == .british ? .victoryBritish : .victoryGerman)
                SoundFX.shared.play(fanfare, volume: 0.9, delay: settle + 0.9)
            case .cardPlayed, .combatCardPlayed, .commandCardReaction:
                SoundFX.shared.play(.cardPlay, volume: 0.8)
            case .tacticRolled, .extraMoveRolled:
                SoundFX.shared.play(.diceRattle, volume: 0.7)
            case .unitReturned(let id, _, _), .unitRelocated(let id, _, _):
                if speed > 0, let n = unitNodes[id] {
                    Effects.puff(at: n.position, in: fxLayer, speed: speed, count: 4,
                                 color: SKColor(red: 0.55, green: 0.5, blue: 0.42, alpha: 1), rise: 12, size: 8...12)
                }
            case .unitRecovered(let id, _):
                if speed > 0, let n = unitNodes[id] {
                    Effects.puff(at: n.position, in: fxLayer, speed: speed, count: 5,
                                 color: SKColor(red: 0.95, green: 0.95, blue: 0.9, alpha: 1), rise: 24, size: 10...16)
                }
            case .combatCardRolled(let cardName, let t, let rolls) where rolls.count >= CombatLibrary.strafingDice && cardName == "Strafing Run":
                // An aircraft crosses the field from the attacker's side, firing as it passes over.
                guard let tn = unitNodes[t] else { continue }
                let fromTop = !Palette.atTop(tn.side)     // it flies in from behind the side that sent it
                let start = CGPoint(x: tn.position.x - 420, y: tn.position.y + (fromTop ? 520 : -520))
                let end = CGPoint(x: tn.position.x + 300, y: tn.position.y + (fromTop ? -380 : 380))
                lastShooter = CGPoint(x: tn.position.x - 110, y: tn.position.y + (fromTop ? 135 : -135))
                if speed > 0 {
                    Effects.strafingPass(from: start, over: tn.position, to: end, in: fxLayer, speed: speed)
                    sfx(.machineGun, at: tn.position, volume: 1, delay: 0.45 / speed)
                    sfx(.diceRattle, at: tn.position, volume: 0.6, delay: 0.75 / speed)
                    let gun = lastShooter, field = fxLayer, aim = tn.position
                    fxLayer.run(.sequence([.wait(forDuration: 0.55 / speed), .run {
                        DiceArt.roll(rolls, from: gun, to: aim, close: false, in: field, speed: speed)
                    }]))
                    settle = 0.55 / speed + DiceArt.settleTime(speed: speed) + 0.15 / speed
                    holdUntil = max(holdUntil, CACurrentMediaTime() + settle)
                } else {
                    sfx(.machineGun, at: tn.position, volume: 0.9)
                }
            case .combatCardRolled(_, let t, let rolls):
                // Three on a Match: a sniper's single die thrown at the target.
                guard let tn = unitNodes[t] else { continue }
                lastShooter = CGPoint(x: tn.position.x, y: tn.position.y + (Palette.atTop(tn.side) ? 200 : -200))
                sfx(.rifle, at: tn.position, volume: 0.9)
                if speed > 0 { sfx(.diceRattle, at: tn.position, volume: 0.6, delay: 0.3 / speed) }
                if speed > 0 {
                    Effects.tracer(from: lastShooter, to: tn.position, delay: 0, width: 1.2, in: fxLayer, speed: speed)
                    DiceArt.roll(rolls, from: lastShooter, to: tn.position, close: false, in: fxLayer, speed: speed)
                    settle = DiceArt.settleTime(speed: speed) + 0.15 / speed
                    holdUntil = max(holdUntil, CACurrentMediaTime() + settle)
                }
            default: break
            }
        }
    }

    // MARK: Input: click, hover, scroll-pan, pinch-zoom

    // A click selects; a press that travels is a drag that slides the map.
    private var pressPoint: CGPoint?
    private var dragging = false

    /// "Drag units to move" (gear menu): press on one of your units and let go on the hex it should
    /// move to or the enemy it should attack. Clicking still works; dragging empty ground still pans.
    static var dragUnits: Bool {
        get { UserDefaults.standard.bool(forKey: "control.dragUnits") }
        set { UserDefaults.standard.set(newValue, forKey: "control.dragUnits") }
    }
    /// Asked when a drag might begin on a hex: true if a unit there was picked up.
    var onUnitDragBegin: ((HexCoord) -> Bool)?
    private var unitDragFrom: HexCoord?
    private var dragLine: SKShapeNode?

    private func endUnitDrag() {
        unitDragFrom = nil
        dragLine?.removeFromParent()
        dragLine = nil
    }

    override func mouseDown(with event: NSEvent) {
        pressPoint = event.locationInWindow
        dragging = false
        endUnitDrag()
        if Self.dragUnits, !inputLocked, !event.modifierFlags.contains(.shift),
           let c = hex(at: event.location(in: world)), onUnitDragBegin?(c) == true {
            unitDragFrom = c
        }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let start = pressPoint else { return }
        let now = event.locationInWindow
        if !dragging && hypot(now.x - start.x, now.y - start.y) > 5 { dragging = true }
        guard dragging else { return }
        if let from = unitDragFrom {
            // A line from the unit to the pointer shows where it is being sent.
            let here = event.location(in: world)
            let path = CGMutablePath()
            path.move(to: Self.center(from))
            path.addLine(to: here)
            path.addEllipse(in: CGRect(x: here.x - 7, y: here.y - 7, width: 14, height: 14))
            if dragLine == nil {
                let line = SKShapeNode()
                line.strokeColor = SKColor(red: 0.95, green: 0.85, blue: 0.50, alpha: 0.95)
                line.lineWidth = 3
                line.lineCap = .round
                line.zPosition = 70
                fxLayer.addChild(line)
                dragLine = line
            }
            dragLine?.path = path
            let c = hex(at: here)
            if c != lastHover { lastHover = c; onHexHover?(c) }
            return
        }
        pan(dx: -event.deltaX, dy: event.deltaY)
    }

    override func mouseUp(with event: NSEvent) {
        if let from = unitDragFrom {
            let wasDragged = dragging
            endUnitDrag()
            pressPoint = nil
            dragging = false
            // Let go on another hex: the same as clicking it with the unit selected.
            if wasDragged, !inputLocked, let c = hex(at: event.location(in: world)), c != from { onHexClick?(c) }
            return
        }
        defer { pressPoint = nil; dragging = false }
        guard !dragging, pressPoint != nil, !inputLocked else { return }
        guard let c = hex(at: event.location(in: world)) else { return }
        if event.modifierFlags.contains(.shift), let shift = onHexShiftClick { shift(c) } else { onHexClick?(c) }
    }

    override func mouseMoved(with event: NSEvent) {
        let c = hex(at: event.location(in: world))
        if c != lastHover { lastHover = c; onHexHover?(c) }
    }

    // Trackpad and wheel events do not reliably reach a scene hosted in SwiftUI, so they are
    // picked up from the window while the pointer is over the battlefield.
    private var gestureMonitor: Any?

    private func installGestureMonitor(for view: SKView) {
        removeGestureMonitor()
        gestureMonitor = NSEvent.addLocalMonitorForEvents(matching: [.scrollWheel, .magnify, .smartMagnify]) { [weak self, weak view] event in
            guard let self, let view, let window = view.window, event.window === window,
                  let hit = window.contentView?.hitTest(event.locationInWindow),
                  hit === view || hit.isDescendant(of: view) else { return event }
            let point = self.convertPoint(fromView: view.convert(event.locationInWindow, from: nil))
            switch event.type {
            case .magnify:
                self.zoom(by: 1 - event.magnification, around: point)
            case .smartMagnify:
                // Two-finger double tap: jump in on the spot, or back out to the whole board.
                if self.cam.xScale > self.fitScale * 0.75 { self.zoom(by: 0.5, around: point) } else { self.fitCamera(animated: true); self.userMovedCamera = false }
            case .scrollWheel:
                if event.hasPreciseScrollingDeltas {
                    self.pan(dx: -event.scrollingDeltaX, dy: event.scrollingDeltaY)     // two fingers slide the map
                } else if event.scrollingDeltaY != 0 {
                    self.zoom(by: 1 - max(-0.3, min(0.3, event.scrollingDeltaY * 0.06)), around: point)   // mouse wheel zooms
                }
            default:
                return event
            }
            return nil
        }
    }

    private func removeGestureMonitor() {
        if let m = gestureMonitor { NSEvent.removeMonitor(m) }
        gestureMonitor = nil
    }

    override func willMove(from view: SKView) {
        removeGestureMonitor()
    }

    /// Slide the view by a distance given in screen points.
    private func pan(dx: CGFloat, dy: CGFloat) {
        userMovedCamera = true
        cam.removeAllActions()
        let s = cam.xScale
        cam.position = clamped(CGPoint(x: cam.position.x + dx * s, y: cam.position.y + dy * s))
    }

    /// The camera scale that shows the whole board (larger = further out).
    private var fitScale: CGFloat {
        guard mapRect.width > 0, size.width > 0, size.height > 0 else { return 1 }
        return max(mapRect.width / size.width, mapRect.height / size.height)
    }

    /// Keep the centre of the view over the board, so the map can never be lost off screen.
    private func clamped(_ p: CGPoint) -> CGPoint {
        guard mapRect.width > 0 else { return p }
        return CGPoint(x: min(max(p.x, mapRect.minX), mapRect.maxX), y: min(max(p.y, mapRect.minY), mapRect.maxY))
    }

    /// Zoom, keeping the given scene point (the one under the fingers) where it is on screen.
    func zoom(by factor: CGFloat, around anchor: CGPoint? = nil) {
        userMovedCamera = true
        cam.removeAllActions()
        let old = cam.xScale
        let s = min(max(3.0, fitScale * 1.3), max(0.3, old * factor))
        guard s != old else { return }
        cam.setScale(s)
        if let a = anchor {
            let k = s / old
            cam.position = clamped(CGPoint(x: a.x + (cam.position.x - a.x) * k, y: a.y + (cam.position.y - a.y) * k))
        }
    }

    /// Zoom in or out one step from the buttons or keyboard, keeping the view centred on the
    /// hex under the pointer when there is one. (Camera scale: smaller = closer.)
    func zoomStep(closer: Bool) {
        userMovedCamera = true
        cam.removeAllActions()
        let s = min(3.0, max(0.35, cam.xScale * (closer ? 0.8 : 1.25)))
        var actions: [SKAction] = [.scale(to: s, duration: 0.18)]
        if closer, let h = lastHover {
            let p = Self.center(h)
            let target = CGPoint(x: cam.position.x + (p.x - cam.position.x) * 0.35, y: cam.position.y + (p.y - cam.position.y) * 0.35)
            actions.append(.move(to: target, duration: 0.18))
        }
        cam.run(.group(actions))
    }

    // MARK: Opening bombardment

    /// A short preparatory barrage over no-man's land when a new battle starts.
    /// Cosmetic only; calls `completion` (on the main thread) when the player may act.
    func playOpeningBombardment(craters: [HexCoord] = [], completion: @escaping () -> Void) {
        guard let map, animationSpeed > 0 else { completion(); return }
        inputLocked = true
        let speed = max(animationSpeed, 1)
        let rows = Array(max(1, map.height / 2 - 3)...min(map.height - 2, map.height / 2 + 3))
        var targets: [(CGPoint, Double)] = []
        // The No-Man's-Land shelling digs its craters as the shells land: hide them until then.
        let shelled = craters.shuffled()
        for h in shelled { craterNodes[h]?.alpha = 0 }
        var hexFor: [Int: HexCoord] = [:]
        for i in 0..<max(20, shelled.count) {
            let c = i < shelled.count ? shelled[i]
                : HexCoord(Int.random(in: 0..<map.width - 1), rows.randomElement() ?? map.height / 2)
            if i < shelled.count { hexFor[i] = c }
            let p = Self.center(c)
            let jittered = i < shelled.count ? p : CGPoint(x: p.x + .random(in: -20...20), y: p.y + .random(in: -14...14))
            // Two loose salvos with a ragged tail.
            let t = i < 8 ? Double(i) * 0.11 : 0.95 + Double(i - 8) * 0.12 + .random(in: 0...0.08)
            targets.append((jittered, t))
        }
        // Darken the sky a touch while the guns fire.
        let dim = SKSpriteNode(color: .black, size: CGSize(width: 6000, height: 6000))
        dim.alpha = 0
        dim.position = cam.position
        dim.zPosition = fxLayer.zPosition - 1     // below the shells and flashes, above the units
        world.addChild(dim)
        dim.run(.sequence([.fadeAlpha(to: 0.18, duration: 0.3), .wait(forDuration: 2.4 / speed),
                           .fadeOut(withDuration: 0.6), .removeFromParent()]))
        for (i, (p, t)) in targets.enumerated() {
            // Every shell whistles in; every third whistle is heard (twenty at once is just noise).
            if i % 3 == 0 { sfx(.whistle, at: p, volume: 0.35, delay: max(0, (t + 0.32) / speed - 0.9)) }
            let crater = hexFor[i]
            Effects.incomingShell(to: p, delay: t, in: fxLayer, speed: speed) { [weak self] in
                guard let self else { return }
                self.shake(3)
                self.startleWildlife(at: p)
                self.sfx(.explosion, at: p, volume: Float.random(in: 0.45...0.8))
                if let h = crater, let node = self.craterNodes[h] {
                    // The crater opens where the shell struck.
                    node.setScale(0.3)
                    node.run(.group([.fadeIn(withDuration: 0.25), .scale(to: 1, duration: 0.3)]))
                } else {
                    // Shells that leave no crater (the rules place none there) still scorch the ground.
                    BloodArt.scorch(at: p, in: self.decalLayer)
                }
            }
        }
        let total = (targets.map(\.1).max() ?? 0) / speed + 1.2
        run(.sequence([.wait(forDuration: total), .run { [weak self] in
            self?.inputLocked = false
            DispatchQueue.main.async(execute: completion)
        }]), withKey: "bombardment")
    }

    /// Shakes the battlefield (not the camera), always settling back to rest.
    private func shake(_ amount: CGFloat) {
        world.removeAction(forKey: "shake")
        if GraphicsOptions.effects, animationSpeed > 0 {
            // A rolling, dying shudder rather than a single twitch.
            var steps: [SKAction] = []
            for i in 0..<6 {
                let k = amount * CGFloat(6 - i) / 6
                let sign: CGFloat = i % 2 == 0 ? 1 : -1
                steps.append(.move(to: CGPoint(x: sign * k, y: -sign * k * 0.6), duration: 0.035))
            }
            steps.append(.move(to: .zero, duration: 0.05))
            world.run(.sequence(steps), withKey: "shake")
            return
        }
        world.run(.sequence([.move(to: CGPoint(x: amount, y: -amount * 0.6), duration: 0.03),
                             .move(to: CGPoint(x: -amount * 0.6, y: amount * 0.5), duration: 0.05),
                             .move(to: .zero, duration: 0.05)]), withKey: "shake")
    }

    func resetCamera() {
        userMovedCamera = false
        fitCamera(animated: true)
    }

    // MARK: Framing

    func setInsets(left: CGFloat, right: CGFloat) {
        insetLeft = left
        insetRight = right
        if !userMovedCamera { fitCamera(animated: true) }
    }

    override func didChangeSize(_ oldSize: CGSize) {
        super.didChangeSize(oldSize)
        if !userMovedCamera { fitCamera(animated: false) }
    }

    /// Scale and centre the camera so the whole map fills the area not covered by panels.
    private func fitCamera(animated: Bool) {
        guard mapRect.width > 0, size.width > 0, size.height > 0 else { return }
        let visibleW = max(size.width - insetLeft - insetRight, size.width * 0.4)
        let scale = max(mapRect.width / visibleW, mapRect.height / size.height)
        // Shift the centre so the map sits in the uncovered part of the view.
        let shift = (insetRight - insetLeft) / 2 * scale
        let target = CGPoint(x: mapRect.midX + shift, y: mapRect.midY)
        if animated {
            cam.run(.group([.move(to: target, duration: 0.25), .scale(to: scale, duration: 0.25)]))
        } else {
            cam.position = target
            cam.setScale(scale)
        }
    }
}
