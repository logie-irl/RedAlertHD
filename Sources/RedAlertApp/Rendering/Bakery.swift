import SpriteKit

/// Turns art that is drawn in code into textures, once, so the game then moves pictures about
/// instead of re-drawing thousands of vector shapes every frame. The drawing code is unchanged:
/// each piece is still built from shapes, but only the first time it is needed.
///
/// A figure is keyed by everything that changes how it looks (army, year, pose, which way it
/// faces), so a battle needs only a few dozen small textures however many units are on the field.
enum Bakery {
    /// The view that renders the textures. Set when the battlefield comes on screen; until then
    /// (and if baking is switched off) pieces stay as live shapes.
    static weak var view: SKView?

    static let key = "gfx.baked"
    static var enabled: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }

    /// Figures are small on screen and the player can zoom in, so they are rendered large.
    private static let figureScale: CGFloat = 4

    private static var cache: [String: (texture: SKTexture, frame: CGRect)] = [:]

    /// Forget every baked figure (after a change of art that the keys do not capture).
    static func reset() { cache.removeAll() }

    static var count: Int { cache.count }

    /// A sprite showing what `build` draws, placed so the node's own origin stays where it was.
    /// Falls back to the live shapes whenever a texture cannot be made.
    static func figure(_ key: String, build: () -> SKNode) -> SKNode {
        guard enabled, let view else { return build() }
        if let hit = cache[key] { return sprite(hit.texture, hit.frame) }
        let node = build()
        let frame = node.calculateAccumulatedFrame().insetBy(dx: -2, dy: -2)
        guard frame.width > 1, frame.height > 1, frame.width < 400, frame.height < 400 else { return node }
        let holder = SKNode()
        holder.addChild(node)
        node.setScale(figureScale)
        let crop = CGRect(x: frame.minX * figureScale, y: frame.minY * figureScale,
                          width: frame.width * figureScale, height: frame.height * figureScale)
        guard let texture = render(holder, crop: crop, in: view) else {
            node.removeFromParent()
            node.setScale(1)
            return node
        }
        texture.filteringMode = .linear
        cache[key] = (texture, frame)
        return sprite(texture, frame)
    }

    /// Carries values that are only ever touched on the main thread across the actor check below.
    private struct Carried<T>: @unchecked Sendable { let value: T }

    /// Ask the view for a picture of a node. Views belong to the main actor; all drawing here
    /// already happens on the main thread, which this states (and checks) explicitly.
    private static func render(_ node: SKNode, crop: CGRect, in view: SKView) -> SKTexture? {
        let input = Carried(value: (view, node))
        let output: Carried<SKTexture?> = MainActor.assumeIsolated {
            Carried(value: input.value.0.texture(from: input.value.1, crop: crop))
        }
        return output.value
    }

    private static func sprite(_ texture: SKTexture, _ frame: CGRect) -> SKSpriteNode {
        let s = SKSpriteNode(texture: texture)
        s.size = frame.size
        // The shapes were drawn around the node's origin; keep the origin where it was.
        s.anchorPoint = CGPoint(x: -frame.minX / frame.width, y: -frame.minY / frame.height)
        return s
    }

    /// Replace everything in a layer with one picture of it. Returns false, leaving the layer as it
    /// was, when no view is ready or the picture cannot be made.
    @discardableResult
    static func flatten(_ layer: SKNode, margin: CGFloat) -> Bool {
        guard enabled, let view, layer.children.count > 1 else { return false }
        let bounds = layer.calculateAccumulatedFrame().insetBy(dx: -margin, dy: -margin)
        guard bounds.width > 10, bounds.height > 10, bounds.width < 5000, bounds.height < 5000 else { return false }
        let pieces = layer.children
        let holder = SKNode()
        for p in pieces { p.removeFromParent(); holder.addChild(p) }
        guard let texture = render(holder, crop: bounds, in: view) else {
            for p in pieces { p.removeFromParent(); layer.addChild(p) }
            return false
        }
        let picture = SKSpriteNode(texture: texture)
        picture.size = bounds.size
        picture.position = CGPoint(x: bounds.midX, y: bounds.midY)
        picture.name = "baked"
        layer.addChild(picture)
        return true
    }
}
