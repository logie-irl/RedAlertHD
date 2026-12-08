import SpriteKit
import GameCore

/// Tanks drawn in code, seen from above with the nose up the screen (original art, no external assets).
enum TankArt {
    static func paint(_ side: Side) -> (hull: SKColor, dark: SKColor, light: SKColor) {
        switch side {
        case .british:
            return (SKColor(red: 0.42, green: 0.40, blue: 0.27, alpha: 1), SKColor(red: 0.28, green: 0.27, blue: 0.18, alpha: 1),
                    SKColor(red: 0.54, green: 0.52, blue: 0.36, alpha: 1))
        case .german:
            return (SKColor(red: 0.44, green: 0.46, blue: 0.43, alpha: 1), SKColor(red: 0.29, green: 0.31, blue: 0.29, alpha: 1),
                    SKColor(red: 0.56, green: 0.58, blue: 0.54, alpha: 1))
        }
    }

    private static func box(_ r: CGRect, _ fill: SKColor, corner: CGFloat = 1.5, line: CGFloat = 0.9) -> SKShapeNode {
        SoldierArt.rect(r, fill, corner: corner, line: line)
    }

    /// The tank model for a unit. `state.captured` paints a Mark IV in its captor's colours.
    static func hull(_ side: Side, state: TankState) -> SKNode {
        let n = SKNode()
        let c = paint(side)
        let track = SKColor(red: 0.16, green: 0.15, blue: 0.13, alpha: 1)
        let ditched = state.condition == .ditched

        // Ground shadow, and churned mud under a tank that has bogged.
        n.addChild(SoldierArt.ellipse(CGRect(x: -17, y: -24, width: 40, height: 44), SKColor(white: 0, alpha: 0.30), line: 0))
        if state.condition != .operational {
            let mud = SKShapeNode(ellipseOf: CGSize(width: 54, height: 48))
            mud.fillColor = SKColor(red: 0.24, green: 0.18, blue: 0.11, alpha: 0.85)
            mud.strokeColor = SKColor(red: 0.14, green: 0.10, blue: 0.06, alpha: 0.7)
            mud.position = CGPoint(x: 0, y: -2)
            n.addChild(mud)
        }

        let body = SKNode()
        switch state.model {
        case .markIVMale, .markIVFemale, .markIMale, .markIFemale:
            drawRhomboid(body, side: side, model: state.model, c: c, track: track)
        case .whippet:
            drawWhippet(body, side: side, c: c, track: track)
        case .a7v:
            drawA7V(body, side: side, c: c, track: track)
        case .schneider:
            drawSchneider(body, side: side, track: track)
        case .saintChamond:
            drawSaintChamond(body, side: side, track: track)
        }
        if ditched {
            // Hatches thrown open and the hull blackened: abandoned.
            body.addChild(box(CGRect(x: -4, y: 3, width: 8, height: 7), SKColor(white: 0.03, alpha: 1), corner: 1, line: 0.4))
            let soot = SKShapeNode(ellipseOf: CGSize(width: 30, height: 36))
            soot.fillColor = SKColor(white: 0, alpha: 0.38)
            soot.strokeColor = .clear
            body.addChild(soot)
        }
        if state.condition != .operational {
            // Mud over the track ends and thrown up the hull: the tank has sunk to its belly.
            let mudColour = SKColor(red: 0.27, green: 0.20, blue: 0.12, alpha: 1)
            for (x, y, w, h) in [(-12.0, -19.0, 12.0, 9.0), (10.0, -18.0, 12.0, 9.0), (-11.0, 17.0, 11.0, 8.0), (11.0, 18.0, 11.0, 7.0), (0.0, -20.0, 16.0, 7.0)] as [(CGFloat, CGFloat, CGFloat, CGFloat)] {
                let splash = SKShapeNode(ellipseOf: CGSize(width: w, height: h))
                splash.position = CGPoint(x: x, y: y)
                splash.fillColor = mudColour
                splash.strokeColor = SKColor(red: 0.13, green: 0.09, blue: 0.05, alpha: 0.8)
                splash.lineWidth = 0.6
                body.addChild(splash)
            }
            for (x, y) in [(-4.0, -9.0), (5.0, 4.0), (-6.0, 9.0), (3.0, -14.0)] as [(CGFloat, CGFloat)] {
                let spot = SKShapeNode(circleOfRadius: 1.4)
                spot.position = CGPoint(x: x, y: y)
                spot.fillColor = mudColour
                spot.strokeColor = .clear
                body.addChild(spot)
            }
        }
        // A bogged tank sits nose down and askew.
        body.zRotation = state.condition == .operational ? 0 : (state.condition == .ditched ? 0.22 : 0.12)
        n.addChild(body)
        return n
    }

    // MARK: The machines, each drawn to its own plan (nose up the screen)

    private static func pt(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: x, y: y) }

    private static func poly(_ points: [CGPoint], _ fill: SKColor, line: CGFloat = 0.9) -> SKShapeNode {
        let path = CGMutablePath()
        path.addLines(between: points)
        path.closeSubpath()
        let n = SKShapeNode(path: path)
        n.fillColor = fill
        n.strokeColor = SKColor(white: 0.07, alpha: 0.9)
        n.lineWidth = line
        n.lineJoin = .round
        return n
    }

    /// One run of track with its plates.
    private static func trackRun(_ body: SKNode, x: CGFloat, y0: CGFloat, y1: CGFloat, width: CGFloat, colour: SKColor) {
        body.addChild(box(CGRect(x: x, y: y0, width: width, height: y1 - y0), colour, corner: min(2.6, width / 2)))
        var y = y0 + 2
        while y < y1 - 1 {
            body.addChild(SoldierArt.stroke(pt(x + 0.7, y), pt(x + width - 0.7, y), SKColor(white: 0.38, alpha: 0.8), width: 0.6))
            y += 3.2
        }
    }

    private static func barrel(_ body: SKNode, _ from: CGPoint, _ to: CGPoint, _ width: CGFloat) {
        body.addChild(SoldierArt.stroke(from, to, SKColor(white: 0.06, alpha: 0.9), width: width + 0.9))
        body.addChild(SoldierArt.stroke(from, to, SoldierArt.steel, width: width))
    }

    /// Disruptive patches of paint, kept inside the hull by the caller's choice of places.
    private static func patches(_ body: SKNode, _ spots: [(CGFloat, CGFloat, CGFloat, CGFloat, SKColor)]) {
        for (x, y, w, h, colour) in spots {
            let blot = SKShapeNode(ellipseOf: CGSize(width: w, height: h))
            blot.position = pt(x, y)
            blot.fillColor = colour.withAlphaComponent(0.85)
            blot.strokeColor = SKColor(white: 0.05, alpha: 0.45)
            blot.lineWidth = 0.4
            body.addChild(blot)
        }
    }

    private static func recognitionStripes(_ body: SKNode, x: CGFloat, y: CGFloat, width: CGFloat, height: CGFloat) {
        for (i, colour) in [SKColor.white, SKColor(red: 0.72, green: 0.12, blue: 0.10, alpha: 1), SKColor.white].enumerated() {
            body.addChild(box(CGRect(x: x + CGFloat(i) * width / 3, y: y, width: width / 3, height: height), colour, corner: 0, line: 0.3))
        }
    }

    private static let ochre = SKColor(red: 0.64, green: 0.53, blue: 0.30, alpha: 1)
    private static let earth = SKColor(red: 0.37, green: 0.25, blue: 0.16, alpha: 1)
    private static let timber = SKColor(red: 0.47, green: 0.34, blue: 0.20, alpha: 1)
    /// French armour of 1917: green with ochre and red-brown patches.
    private static let french = (hull: SKColor(red: 0.36, green: 0.42, blue: 0.29, alpha: 1), dark: SKColor(red: 0.22, green: 0.27, blue: 0.19, alpha: 1),
                                 light: SKColor(red: 0.46, green: 0.52, blue: 0.37, alpha: 1))

    /// Mark I and Mark IV: the lozenge. Tracks run right round the hull and reach ahead of it as two
    /// horns; a driver's cab sits between them; a sponson hangs on each side (6-pounder and a machine
    /// gun for a male, two machine guns for a female). The Mark I trails a pair of steering wheels;
    /// the Mark IV carries its unditching beam on rails over the roof.
    private static func drawRhomboid(_ body: SKNode, side: Side, model: TankModel,
                                     c: (hull: SKColor, dark: SKColor, light: SKColor), track: SKColor) {
        let markI = model == .markIMale || model == .markIFemale
        let male = model.spec.male
        if markI {
            // Steering tail: a frame and two iron wheels behind the hull.
            for dir in [-1.0, 1.0] as [CGFloat] {
                body.addChild(SoldierArt.stroke(pt(dir * 2.5, -19), pt(dir * 4.5, -27), SKColor(white: 0.12, alpha: 1), width: 1.4))
                body.addChild(box(CGRect(x: dir * 4.5 - 1.3, y: -31, width: 2.6, height: 7), SKColor(white: 0.14, alpha: 1), corner: 1.2, line: 0.5))
            }
            body.addChild(SoldierArt.stroke(pt(-4.5, -27.5), pt(4.5, -27.5), SKColor(white: 0.12, alpha: 1), width: 1.2))
        }
        trackRun(body, x: -12, y0: -21, y1: 21, width: 6.5, colour: track)
        trackRun(body, x: 5.5, y0: -21, y1: 21, width: 6.5, colour: track)
        body.addChild(box(CGRect(x: -6, y: -18.5, width: 12, height: 34), c.hull, corner: 1.2))                 // hull between the tracks
        body.addChild(poly([pt(-6, 15.5), pt(6, 15.5), pt(5, 19), pt(-5, 19)], c.dark, line: 0.6))             // sloping nose plate
        // Sponsons.
        for dir in [-1.0, 1.0] as [CGFloat] {
            if male {
                body.addChild(poly([pt(dir * 12, -5), pt(dir * 17.5, -3.5), pt(dir * 17.5, 5.5), pt(dir * 12, 8)], c.hull))
                barrel(body, pt(dir * 15.5, 4.5), pt(dir * (markI ? 20.5 : 19), markI ? 18.5 : 14), 2.0)      // 6-pounder (long in the Mark I)
                barrel(body, pt(dir * 16, -1.5), pt(dir * 20, -3), 1.0)
            } else {
                body.addChild(poly([pt(dir * 12, -4), pt(dir * 16.5, -3), pt(dir * 16.5, 4.5), pt(dir * 12, 6.5)], c.hull))
                barrel(body, pt(dir * 15, 3.5), pt(dir * 19, 8.5), 1.0)
                barrel(body, pt(dir * 15, -1), pt(dir * 19.5, -3), 1.0)
            }
        }
        // Driver's cab with its two flaps, the roof manhole and the exhaust.
        body.addChild(box(CGRect(x: -4.6, y: 7.5, width: 9.2, height: 7.5), c.light, corner: 1, line: 0.7))
        for x in [-2.3, 2.3] as [CGFloat] {
            body.addChild(box(CGRect(x: x - 1.3, y: 13, width: 2.6, height: 1.3), SKColor(white: 0.05, alpha: 1), corner: 0.3, line: 0))
        }
        body.addChild(SoldierArt.ellipse(CGRect(x: -2.2, y: 0.5, width: 4.4, height: 4.4), c.dark, line: 0.6))
        body.addChild(box(CGRect(x: -1.1, y: -13, width: 2.2, height: 10), SKColor(red: 0.20, green: 0.17, blue: 0.14, alpha: 1), corner: 0.8, line: 0.4))
        if markI {
            patches(body, [(-3, 4, 6, 7, ochre), (3, -8, 5, 8, earth), (-3.5, -14, 5, 5, c.light), (3.5, 11, 4, 4, earth),
                           (-14.5, 2, 4, 6, ochre), (14.5, 1, 4, 6, earth)])
        } else {
            // Unditching rails along the roof, and the beam chained across the stern.
            for x in [-5.0, 5.0] as [CGFloat] {
                body.addChild(SoldierArt.stroke(pt(x, -20), pt(x, 14.5), SKColor(white: 0.16, alpha: 1), width: 0.9))
            }
            body.addChild(box(CGRect(x: -11.5, y: -17.5, width: 23, height: 2.8), timber, corner: 0.6, line: 0.5))
        }
        if side == .british {
            if !markI { recognitionStripes(body, x: -4.8, y: 15.9, width: 9.6, height: 2.6) }
        } else {
            body.addChild(cross(at: pt(0, 17.2), size: 4))
            body.addChild(cross(at: pt(0, -8), size: 5))
        }
    }

    /// Medium A "Whippet": two low tracks, a long bonnet over the engines, the fuel tank in the
    /// nose and a fixed many-sided cab at the back with a Hotchkiss on each face.
    private static func drawWhippet(_ body: SKNode, side: Side, c: (hull: SKColor, dark: SKColor, light: SKColor), track: SKColor) {
        trackRun(body, x: -12.5, y0: -19, y1: 19, width: 5.5, colour: track)
        trackRun(body, x: 7, y0: -19, y1: 19, width: 5.5, colour: track)
        body.addChild(box(CGRect(x: -6.5, y: 12.5, width: 13, height: 5.5), c.hull, corner: 1))                 // armoured fuel tank
        body.addChild(box(CGRect(x: -5.5, y: -4, width: 11, height: 16.5), c.hull, corner: 0.8))               // bonnet
        var y: CGFloat = -1
        while y < 11 {                                                                                         // louvres
            body.addChild(SoldierArt.stroke(pt(-3.6, y), pt(3.6, y), c.dark, width: 0.7))
            y += 2.2
        }
        for x in [-6.4, 6.4] as [CGFloat] {                                                                    // exhaust pipes
            body.addChild(SoldierArt.stroke(pt(x, -2), pt(x, 11), SKColor(red: 0.30, green: 0.20, blue: 0.14, alpha: 1), width: 1.1))
        }
        barrel(body, pt(0, -5), pt(0, 1), 1.0)                                                                 // forward gun, over the bonnet
        barrel(body, pt(-7, -11), pt(-13.5, -10), 1.0)
        barrel(body, pt(7, -11), pt(13.5, -10), 1.0)
        barrel(body, pt(0, -18), pt(0, -23), 1.0)
        body.addChild(poly([pt(-7.5, -16), pt(-4, -18.5), pt(4, -18.5), pt(7.5, -16), pt(7.5, -6.5), pt(4, -4), pt(-4, -4), pt(-7.5, -6.5)], c.light))
        body.addChild(SoldierArt.ellipse(CGRect(x: -2.3, y: -13.5, width: 4.6, height: 4.6), c.hull, line: 0.6))    // roof hatch
        if side == .british {
            recognitionStripes(body, x: -5.4, y: 13.6, width: 10.8, height: 3.2)
        } else {
            body.addChild(cross(at: pt(0, 15.2), size: 4.5))
        }
    }

    /// A7V: a slab-sided armoured box with its corners cut back, a raised cupola amidships, the
    /// 57 mm gun in the nose and six machine guns, two a side and two astern.
    private static func drawA7V(_ body: SKNode, side: Side, c: (hull: SKColor, dark: SKColor, light: SKColor), track: SKColor) {
        body.addChild(box(CGRect(x: -10.5, y: -19, width: 21, height: 38), track, corner: 2))                   // running gear, just showing
        for dir in [-1.0, 1.0] as [CGFloat] {
            for y in [9.0, -8.0] as [CGFloat] { barrel(body, pt(dir * 11, y), pt(dir * 17, y + 1.2), 1.0) }
            barrel(body, pt(dir * 5, -20), pt(dir * 6, -26), 1.0)
        }
        barrel(body, pt(0, 18), pt(0, 28.5), 2.3)
        body.addChild(poly([pt(-8, 21.5), pt(8, 21.5), pt(12.5, 15), pt(12.5, -15), pt(8, -21.5), pt(-8, -21.5), pt(-12.5, -15), pt(-12.5, 15)], c.hull))
        body.addChild(box(CGRect(x: -2.8, y: 17.5, width: 5.6, height: 3.6), c.dark, corner: 0.8, line: 0.5))  // gun mantlet
        // Roof: ventilation grilles fore and aft of the cupola.
        for y0 in [6.5, -13.5] as [CGFloat] {
            body.addChild(box(CGRect(x: -5.5, y: y0, width: 11, height: 7), c.dark, corner: 0.6, line: 0.5))
            for i in 0..<3 {
                body.addChild(SoldierArt.stroke(pt(-4.2, y0 + 1.6 + CGFloat(i) * 1.9), pt(4.2, y0 + 1.6 + CGFloat(i) * 1.9), SKColor(white: 0.05, alpha: 0.7), width: 0.6))
            }
        }
        body.addChild(box(CGRect(x: -6.5, y: -5.5, width: 13, height: 11), c.light, corner: 1, line: 0.7))     // cupola
        body.addChild(SoldierArt.stroke(pt(-6.5, 0), pt(6.5, 0), SKColor(white: 0.1, alpha: 0.5), width: 0.5))
        body.addChild(SoldierArt.stroke(pt(0, -5.5), pt(0, 5.5), SKColor(white: 0.1, alpha: 0.5), width: 0.5))
        if side == .german {
            body.addChild(cross(at: pt(-9, 0), size: 4.2))
            body.addChild(cross(at: pt(9, 0), size: 4.2))
        } else {
            recognitionStripes(body, x: -5, y: -19.5, width: 10, height: 3)
        }
    }

    /// Schneider CA1: a narrow box on a tractor chassis with a pointed prow and wire-cutting beam,
    /// a short 75 mm gun in the right front corner, a machine gun in a ball mount on each side, a
    /// raised roof lantern and two skids at the tail.
    private static func drawSchneider(_ body: SKNode, side: Side, track: SKColor) {
        let c = french
        trackRun(body, x: -11, y0: -15, y1: 12, width: 4, colour: track)
        trackRun(body, x: 7, y0: -15, y1: 12, width: 4, colour: track)
        for dir in [-1.0, 1.0] as [CGFloat] {                                                                  // tail skids
            body.addChild(SoldierArt.stroke(pt(dir * 4.5, -17), pt(dir * 5.5, -24), SKColor(white: 0.14, alpha: 1), width: 1.6))
            barrel(body, pt(dir * 9, -2), pt(dir * 14.5, -0.5), 1.0)                                           // Hotchkiss, one a side
        }
        body.addChild(SoldierArt.stroke(pt(0, 22), pt(0, 28), SoldierArt.steel, width: 1.4))                  // wire cutter
        barrel(body, pt(6.5, 9), pt(12.5, 19.5), 2.4)                                                          // 75 mm Blockhaus gun
        body.addChild(poly([pt(0, 24), pt(7.5, 15.5), pt(9.2, 13), pt(9.2, -17.5), pt(-9.2, -17.5), pt(-9.2, 13), pt(-7.5, 15.5)], c.hull))
        patches(body, [(-4.5, 9, 7, 8, ochre), (4, -1, 6, 9, earth), (-5, -11, 6, 8, earth), (4.5, -13, 5, 6, ochre), (0.5, 17, 5, 5, earth)])
        body.addChild(SoldierArt.ellipse(CGRect(x: 4.2, y: 6.6, width: 5.4, height: 5.4), c.dark, line: 0.6)) // gun barbette
        for dir in [-1.0, 1.0] as [CGFloat] {
            body.addChild(SoldierArt.ellipse(CGRect(x: dir * 8.2 - 1.8, y: -3.8, width: 3.6, height: 3.6), c.dark, line: 0.5))
        }
        body.addChild(box(CGRect(x: -4.8, y: -13, width: 9.6, height: 17), c.light, corner: 1, line: 0.7))     // roof lantern
        body.addChild(SoldierArt.stroke(pt(0, -13), pt(0, 4), SKColor(white: 0.1, alpha: 0.5), width: 0.5))
        body.addChild(box(CGRect(x: -3, y: -18.3, width: 6, height: 2), c.dark, corner: 0.4, line: 0.4))       // rear doors
        if side == .german { body.addChild(cross(at: pt(0, -4.5), size: 5)) }
    }

    /// Saint-Chamond: a very long hull overhanging a short tracked chassis at both ends, with the
    /// long 75 mm field gun in the nose, two small cupolas at the front of a pitched roof, and
    /// machine guns in the bow, on each side and astern.
    private static func drawSaintChamond(_ body: SKNode, side: Side, track: SKColor) {
        let c = french
        trackRun(body, x: -11.5, y0: -10, y1: 9, width: 4, colour: track)                                      // the short tracks amidships
        trackRun(body, x: 7.5, y0: -10, y1: 9, width: 4, colour: track)
        for dir in [-1.0, 1.0] as [CGFloat] { barrel(body, pt(dir * 9.5, 2), pt(dir * 15, 3.2), 1.0) }
        barrel(body, pt(0, -22), pt(0, -27), 1.0)
        barrel(body, pt(5, 21), pt(6.4, 26), 1.0)                                                              // bow machine gun
        barrel(body, pt(0, 20), pt(0, 33), 2.4)                                                                // the 75
        body.addChild(poly([pt(-5, 23.5), pt(5, 23.5), pt(9.6, 15), pt(9.6, -17.5), pt(6, -22.5), pt(-6, -22.5), pt(-9.6, -17.5), pt(-9.6, 15)], c.hull))
        patches(body, [(-4.5, 8, 7, 10, ochre), (4.5, -3, 6, 10, earth), (-4.5, -13, 7, 8, earth), (4, -16, 5, 6, ochre), (3.5, 12, 5, 6, earth)])
        body.addChild(SoldierArt.stroke(pt(0, -19), pt(0, 12), c.light, width: 1.3))                           // roof ridge
        for i in 0..<4 {                                                                                       // roof plates
            let y = -15 + CGFloat(i) * 8
            body.addChild(SoldierArt.stroke(pt(-9.6, y), pt(9.6, y), SKColor(white: 0.05, alpha: 0.35), width: 0.5))
        }
        for x in [-4.6, 4.6] as [CGFloat] {
            body.addChild(SoldierArt.ellipse(CGRect(x: x - 2.4, y: 13.2, width: 4.8, height: 4.8), c.light, line: 0.6))
        }
        body.addChild(box(CGRect(x: -2.6, y: 20, width: 5.2, height: 3.2), c.dark, corner: 0.6, line: 0.5))    // gun shield
        if side == .german { body.addChild(cross(at: pt(0, -4), size: 5)) }
    }

    /// A plain straight-armed cross, as painted on German armour in 1918.
    static func cross(at p: CGPoint, size: CGFloat) -> SKNode {
        let n = SKNode()
        n.position = p
        for (w, colour) in [(CGFloat(2.6), SKColor.white), (CGFloat(1.6), SKColor(white: 0.05, alpha: 1))] {
            n.addChild(SoldierArt.stroke(CGPoint(x: -size / 2, y: 0), CGPoint(x: size / 2, y: 0), colour, width: w))
            n.addChild(SoldierArt.stroke(CGPoint(x: 0, y: -size / 2), CGPoint(x: 0, y: size / 2), colour, width: w))
        }
        return n
    }

    /// A plate naming a tank's condition: amber "BOGGED" (pulsing), dark red "DITCHED".
    static func statusTag(_ condition: TankCondition) -> SKNode {
        let n = SKNode()
        let bogged = condition == .boggedDown
        let label = SKLabelNode(fontNamed: "Georgia-Bold")
        label.text = bogged ? "BOGGED" : "DITCHED"
        label.fontSize = 8.5
        label.fontColor = bogged ? SKColor(white: 0.06, alpha: 1) : .white
        label.verticalAlignmentMode = .center
        label.horizontalAlignmentMode = .center
        let plate = SKShapeNode(rectOf: CGSize(width: label.frame.width + 12, height: 13), cornerRadius: 3)
        plate.fillColor = bogged ? SKColor(red: 0.95, green: 0.68, blue: 0.16, alpha: 1) : SKColor(red: 0.55, green: 0.10, blue: 0.08, alpha: 1)
        plate.strokeColor = SKColor(white: 0, alpha: 0.85)
        plate.lineWidth = 1
        n.addChild(plate)
        n.addChild(label)
        if bogged {
            n.run(.repeatForever(.sequence([.fadeAlpha(to: 0.55, duration: 0.7), .fadeAlpha(to: 1, duration: 0.7)])))
        }
        return n
    }

    /// One tank token, shown beside the model: a brass disc with a track pattern.
    static func token() -> SKNode {
        let n = SKNode()
        n.addChild(SoldierArt.ellipse(CGRect(x: -3.6, y: -3.6, width: 7.2, height: 7.2), SoldierArt.brass, line: 0.8))
        n.addChild(SoldierArt.stroke(CGPoint(x: -1.8, y: 0), CGPoint(x: 1.8, y: 0), SKColor(white: 0.1, alpha: 0.8), width: 1.2))
        return n
    }

    /// What is left on the field when a tank is destroyed.
    static func wreck() -> SKNode {
        let n = SKNode()
        let burnt = SKColor(red: 0.10, green: 0.09, blue: 0.08, alpha: 1)
        n.addChild(SoldierArt.ellipse(CGRect(x: -22, y: -20, width: 44, height: 40), SKColor(white: 0, alpha: 0.35), line: 0))
        n.addChild(box(CGRect(x: -13, y: -19, width: 26, height: 38), burnt, corner: 3))
        n.addChild(box(CGRect(x: -7, y: -15, width: 14, height: 30), SKColor(red: 0.17, green: 0.14, blue: 0.11, alpha: 1), corner: 2, line: 0.5))
        n.addChild(SoldierArt.stroke(CGPoint(x: -9, y: 6), CGPoint(x: 6, y: -9), SKColor(white: 0.02, alpha: 1), width: 2.2))   // split armour
        n.alpha = 0.92
        return n
    }
}
