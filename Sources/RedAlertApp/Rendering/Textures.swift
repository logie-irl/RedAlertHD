import SpriteKit
import AppKit

/// Small procedurally generated textures (white, alpha-shaped) that are tinted per use.
/// Generated once at launch; no external image assets.
enum SoftTextures {
    /// Soft round puff for smoke, dust and dirt.
    static let puff = radial(size: 96, stops: [(0, 1.0), (0.35, 0.75), (0.7, 0.25), (1, 0)])
    /// Hot glow for muzzle flashes and shell bursts.
    static let glow = radial(size: 96, stops: [(0, 1.0), (0.2, 0.9), (0.5, 0.35), (1, 0)])
    /// Darkening used for crater centres and scorch marks.
    static let shade = radial(size: 96, stops: [(0, 0.95), (0.5, 0.6), (1, 0)])

    static func radial(size: Int, stops: [(CGFloat, CGFloat)]) -> SKTexture {
        let space = CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            return SKTexture()
        }
        let colors = stops.map { CGColor(red: 1, green: 1, blue: 1, alpha: $0.1) } as CFArray
        let locations = stops.map(\.0)
        guard let gradient = CGGradient(colorsSpace: space, colors: colors, locations: locations) else { return SKTexture() }
        let c = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
        ctx.drawRadialGradient(gradient, startCenter: c, startRadius: 0, endCenter: c, endRadius: CGFloat(size) / 2, options: [])
        guard let image = ctx.makeImage() else { return SKTexture() }
        return SKTexture(cgImage: image)
    }

    /// A tinted sprite using one of the textures above.
    static func sprite(_ texture: SKTexture, color: SKColor, diameter: CGFloat, alpha: CGFloat = 1) -> SKSpriteNode {
        let s = SKSpriteNode(texture: texture, size: CGSize(width: diameter, height: diameter))
        s.color = color
        s.colorBlendFactor = 1
        s.alpha = alpha
        return s
    }
}

/// Irregular closed shapes for craters, earth spoil and debris.
enum Blob {
    static func path(radius: CGFloat, squash: CGFloat = 0.72, jag: CGFloat = 0.22, points: Int = 14,
                     rng: SeededRNGBox) -> CGPath {
        let p = CGMutablePath()
        var pts: [CGPoint] = []
        for i in 0..<points {
            let a = CGFloat(i) / CGFloat(points) * .pi * 2
            let r = radius * (1 - jag / 2 + rng.unit() * jag)
            pts.append(CGPoint(x: cos(a) * r, y: sin(a) * r * squash))
        }
        // Smooth closed curve through midpoints.
        func mid(_ a: CGPoint, _ b: CGPoint) -> CGPoint { CGPoint(x: (a.x + b.x) / 2, y: (a.y + b.y) / 2) }
        p.move(to: mid(pts[points - 1], pts[0]))
        for i in 0..<points {
            p.addQuadCurve(to: mid(pts[i], pts[(i + 1) % points]), control: pts[i])
        }
        p.closeSubpath()
        return p
    }
}

/// Reference-type wrapper around the game's deterministic RNG for cosmetic use in rendering,
/// so decoration is stable between launches without touching game state.
final class SeededRNGBox {
    private var state: UInt64
    init(seed: UInt64) { state = seed }
    func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
    /// 0..<1
    func unit() -> CGFloat { CGFloat(next() % 10_000) / 10_000 }
    /// -spread...spread
    func spread(_ s: CGFloat) -> CGFloat { (unit() * 2 - 1) * s }
    func chance(_ p: CGFloat) -> Bool { unit() < p }
}
