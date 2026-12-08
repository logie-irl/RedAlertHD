import AppKit
import SpriteKit
import SwiftUI
import GameCore

/// National emblems, drawn in code: the Union Jack for the British and the Iron Cross for the Germans.
/// Both designs are public domain. Rendered once to images and shared by SpriteKit and SwiftUI.
enum Emblems {
    /// The British flag (2:1).
    static let unionJack: NSImage = render(size: CGSize(width: 60, height: 30), scale: 4) { ctx, r in drawUnionJack(ctx, r) }
    /// The Iron Cross on its own (square, transparent background).
    static let ironCross: NSImage = render(size: CGSize(width: 40, height: 40), scale: 4) { ctx, r in drawIronCross(ctx, r) }
    /// A German field flag: the Iron Cross on white (2:1, to match the British flag on the battlefield).
    static let germanFlag: NSImage = render(size: CGSize(width: 60, height: 30), scale: 4) { ctx, r in
        ctx.setFillColor(CGColor(red: 0.94, green: 0.93, blue: 0.88, alpha: 1))
        ctx.fill(r)
        drawIronCross(ctx, CGRect(x: r.midX - 13, y: r.midY - 13, width: 26, height: 26))
        ctx.setStrokeColor(CGColor(gray: 0.3, alpha: 0.6))
        ctx.setLineWidth(0.8)
        ctx.stroke(r.insetBy(dx: 0.4, dy: 0.4))
    }

    /// The French tricolour (drawn 2:1 to match the other flags on the battlefield).
    static let tricolour: NSImage = render(size: CGSize(width: 60, height: 30), scale: 4) { ctx, r in
        let bands: [CGColor] = [CGColor(red: 0.05, green: 0.20, blue: 0.55, alpha: 1), CGColor(red: 0.96, green: 0.95, blue: 0.92, alpha: 1),
                                CGColor(red: 0.82, green: 0.12, blue: 0.14, alpha: 1)]
        for (i, c) in bands.enumerated() {
            ctx.setFillColor(c)
            ctx.fill(CGRect(x: r.minX + CGFloat(i) * r.width / 3, y: r.minY, width: r.width / 3, height: r.height))
        }
    }

    /// The Canadian Red Ensign as flown in the war: red, the Union Jack in the canton, a shield in the fly.
    /// The shield is simplified to four coloured quarters.
    static let redEnsign: NSImage = render(size: CGSize(width: 60, height: 30), scale: 4) { ctx, r in
        ctx.setFillColor(CGColor(red: 0.78, green: 0.06, blue: 0.18, alpha: 1))
        ctx.fill(r)
        drawUnionJack(ctx, CGRect(x: r.minX, y: r.midY, width: r.width / 2, height: r.height / 2))
        // The shield: flat top, pointed foot, quartered.
        let cx = r.minX + r.width * 0.75, top = r.midY + 7.5, w: CGFloat = 11, h: CGFloat = 14
        let shield = CGMutablePath()
        shield.move(to: CGPoint(x: cx - w / 2, y: top))
        shield.addLine(to: CGPoint(x: cx + w / 2, y: top))
        shield.addLine(to: CGPoint(x: cx + w / 2, y: top - h * 0.55))
        shield.addQuadCurve(to: CGPoint(x: cx, y: top - h), control: CGPoint(x: cx + w / 2, y: top - h * 0.9))
        shield.addQuadCurve(to: CGPoint(x: cx - w / 2, y: top - h * 0.55), control: CGPoint(x: cx - w / 2, y: top - h * 0.9))
        shield.closeSubpath()
        ctx.saveGState()
        ctx.addPath(shield)
        ctx.clip()
        let quarters: [(CGFloat, CGFloat, CGColor)] = [
            (0, 0, CGColor(red: 0.93, green: 0.90, blue: 0.80, alpha: 1)), (1, 0, CGColor(red: 0.12, green: 0.25, blue: 0.58, alpha: 1)),
            (0, 1, CGColor(red: 0.86, green: 0.70, blue: 0.22, alpha: 1)), (1, 1, CGColor(red: 0.18, green: 0.45, blue: 0.24, alpha: 1)),
        ]
        for (qx, qy, colour) in quarters {
            ctx.setFillColor(colour)
            ctx.fill(CGRect(x: cx - w / 2 + qx * w / 2, y: top - h / 2 - qy * h / 2, width: w / 2, height: h / 2))
        }
        ctx.restoreGState()
        ctx.addPath(shield)
        ctx.setStrokeColor(CGColor(gray: 0.1, alpha: 0.9))
        ctx.setLineWidth(0.6)
        ctx.strokePath()
    }

    /// The emblem used in the interface for a nation.
    static func emblem(_ nation: Nation) -> NSImage {
        switch nation {
        case .british: return unionJack
        case .german: return ironCross
        case .french: return tricolour
        case .canadian: return redEnsign
        }
    }
    static func emblem(_ side: Side) -> NSImage { emblem(Palette.nation(side)) }
    /// The flag a unit carries on the battlefield.
    static func flag(_ side: Side) -> NSImage {
        switch Palette.nation(side) {
        case .british: return unionJack
        case .german: return germanFlag
        case .french: return tricolour
        case .canadian: return redEnsign
        }
    }

    static let unionJackTexture = SKTexture(image: unionJack)
    static let germanFlagTexture = SKTexture(image: germanFlag)
    static let tricolourTexture = SKTexture(image: tricolour)
    static let redEnsignTexture = SKTexture(image: redEnsign)
    static func flagTexture(_ side: Side) -> SKTexture {
        switch Palette.nation(side) {
        case .british: return unionJackTexture
        case .german: return germanFlagTexture
        case .french: return tricolourTexture
        case .canadian: return redEnsignTexture
        }
    }

    // MARK: Drawing

    private static func render(size: CGSize, scale: CGFloat, draw: @escaping (CGContext, CGRect) -> Void) -> NSImage {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size.width * scale), pixelsHigh: Int(size.height * scale),
                                   bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        rep.size = size
        NSGraphicsContext.saveGraphicsState()
        if let g = NSGraphicsContext(bitmapImageRep: rep) {
            NSGraphicsContext.current = g
            draw(g.cgContext, CGRect(origin: .zero, size: size))
            g.flushGraphics()
        }
        NSGraphicsContext.restoreGraphicsState()
        let image = NSImage(size: size)
        image.addRepresentation(rep)
        return image
    }

    /// Union Jack on a 60×30 grid: blue field, white saltire with counterchanged red saltire,
    /// white-fimbriated red cross.
    private static func drawUnionJack(_ ctx: CGContext, _ r: CGRect) {
        let sx = r.width / 60, sy = r.height / 30
        func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * sx, y: r.minY + y * sy) }
        let blue = CGColor(red: 0.00, green: 0.14, blue: 0.41, alpha: 1)
        let red = CGColor(red: 0.78, green: 0.06, blue: 0.18, alpha: 1)
        let white = CGColor(red: 1, green: 1, blue: 1, alpha: 1)
        ctx.saveGState()
        ctx.clip(to: r)
        ctx.setFillColor(blue)
        ctx.fill(r)
        // White saltire.
        ctx.setStrokeColor(white)
        ctx.setLineWidth(6 * sy)
        ctx.strokeLineSegments(between: [pt(0, 0), pt(60, 30), pt(0, 30), pt(60, 0)])
        // Red saltire, offset in each quarter (counterchanged), clipped to that quarter.
        let centre = pt(30, 15)
        for corner in [pt(0, 0), pt(60, 0), pt(60, 30), pt(0, 30)] {
            ctx.saveGState()
            ctx.clip(to: CGRect(x: min(corner.x, centre.x), y: min(corner.y, centre.y),
                                width: abs(corner.x - centre.x), height: abs(corner.y - centre.y)))
            let dx = corner.x - centre.x, dy = corner.y - centre.y
            let len = max(0.001, hypot(dx, dy))
            // Rotate the offset the same way in every quarter: a pinwheel, as on the real flag.
            let off = CGPoint(x: -dy / len * sy, y: dx / len * sy)   // y-up: hoist-top red sits below the diagonal
            ctx.setStrokeColor(red)
            ctx.setLineWidth(2 * sy)
            ctx.strokeLineSegments(between: [CGPoint(x: centre.x + off.x - dx, y: centre.y + off.y - dy),
                                             CGPoint(x: corner.x + off.x + dx, y: corner.y + off.y + dy)])
            ctx.restoreGState()
        }
        // White cross, then red cross.
        ctx.setFillColor(white)
        ctx.fill(CGRect(x: r.minX + 25 * sx, y: r.minY, width: 10 * sx, height: r.height))
        ctx.fill(CGRect(x: r.minX, y: r.minY + 10 * sy, width: r.width, height: 10 * sy))
        ctx.setFillColor(red)
        ctx.fill(CGRect(x: r.minX + 27 * sx, y: r.minY, width: 6 * sx, height: r.height))
        ctx.fill(CGRect(x: r.minX, y: r.minY + 12 * sy, width: r.width, height: 6 * sy))
        ctx.restoreGState()
    }

    /// Cross pattée: black arms flaring from a narrow centre, with a white border.
    private static func drawIronCross(_ ctx: CGContext, _ r: CGRect) {
        func cross(scale k: CGFloat) -> CGPath {
            let c = CGPoint(x: r.midX, y: r.midY)
            let L = r.width * 0.5 * k          // arm length
            let inner = r.width * 0.08 * k     // half-width at the centre
            let outer = r.width * 0.25 * k     // half-width at the end
            let p = CGMutablePath()
            // Build one arm pointing up, then rotate it four times.
            for i in 0..<4 {
                let t = CGAffineTransform(translationX: c.x, y: c.y).rotated(by: CGFloat(i) * .pi / 2)
                let arm = CGMutablePath()
                arm.move(to: CGPoint(x: -inner, y: inner))
                arm.addQuadCurve(to: CGPoint(x: -outer, y: L), control: CGPoint(x: -inner * 1.1, y: L * 0.75))
                arm.addLine(to: CGPoint(x: outer, y: L))
                arm.addQuadCurve(to: CGPoint(x: inner, y: inner), control: CGPoint(x: inner * 1.1, y: L * 0.75))
                arm.closeSubpath()
                p.addPath(arm, transform: t)
            }
            p.addRect(CGRect(x: c.x - inner, y: c.y - inner, width: inner * 2, height: inner * 2))
            return p
        }
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 0)
        ctx.addPath(cross(scale: 1))
        ctx.setFillColor(CGColor(red: 0.96, green: 0.95, blue: 0.90, alpha: 1))
        ctx.fillPath()
        ctx.addPath(cross(scale: 0.80))
        ctx.setFillColor(CGColor(red: 0.06, green: 0.06, blue: 0.06, alpha: 1))
        ctx.fillPath()
        ctx.restoreGState()
    }
}

/// SwiftUI view of a side's emblem. The Union Jack is drawn 2:1; the Iron Cross square.
struct SideEmblem: View {
    let side: Side
    var height: CGFloat = 14
    /// Set when no battle is open (the scenario picker); otherwise the battle's own nation is used.
    var nation: Nation? = nil

    private var army: Nation { nation ?? Palette.nation(side) }

    var body: some View {
        let isFlag = army != .german
        Image(nsImage: Emblems.emblem(army))
            .resizable()
            .interpolation(.high)
            .frame(width: isFlag ? height * 2 : height * 1.15, height: isFlag ? height : height * 1.15)
            .overlay {
                if isFlag { Rectangle().strokeBorder(Color.black.opacity(0.4), lineWidth: 0.5) }
            }
            .shadow(color: .black.opacity(0.5), radius: 1, y: 0.5)
            .accessibilityLabel(army == .british ? "Union Jack" : (army == .german ? "Iron Cross" : (army == .canadian ? "Canadian Red Ensign" : "French tricolour")))
    }
}
