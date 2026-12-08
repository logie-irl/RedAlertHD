import SpriteKit
import GameCore

/// Original vector figures in a chunky, slightly exaggerated "little soldier" style:
/// big helmets, small bodies, bold outlines. British are seen from behind (they face up the
/// board towards the Germans); Germans are seen from the front, faces towards the viewer.
enum SoldierArt {
    struct Uniform {
        let tunic: SKColor, trousers: SKColor, helmet: SKColor, kit: SKColor, boots: SKColor
    }

    static let skin = SKColor(red: 0.93, green: 0.76, blue: 0.62, alpha: 1)
    static let outline = SKColor(red: 0.09, green: 0.08, blue: 0.06, alpha: 0.95)
    static let steel = SKColor(red: 0.24, green: 0.25, blue: 0.24, alpha: 1)
    static let wood = SKColor(red: 0.42, green: 0.27, blue: 0.14, alpha: 1)
    static let brass = SKColor(red: 0.85, green: 0.68, blue: 0.30, alpha: 1)

    static func uniform(_ side: Side) -> Uniform {
        switch Palette.nation(side).parent {
        case .french:
            if Palette.groundYear <= 1914 {
                // 1914: dark blue greatcoat, red trousers, red kepi.
                return Uniform(tunic: SKColor(red: 0.20, green: 0.26, blue: 0.45, alpha: 1),
                               trousers: SKColor(red: 0.72, green: 0.17, blue: 0.15, alpha: 1),
                               helmet: SKColor(red: 0.70, green: 0.16, blue: 0.14, alpha: 1),
                               kit: SKColor(red: 0.25, green: 0.18, blue: 0.11, alpha: 1),
                               boots: SKColor(red: 0.12, green: 0.10, blue: 0.08, alpha: 1))
            }
            // From 1915: horizon blue from helmet to puttees.
            return Uniform(tunic: SKColor(red: 0.50, green: 0.62, blue: 0.78, alpha: 1),
                           trousers: SKColor(red: 0.44, green: 0.56, blue: 0.72, alpha: 1),
                           helmet: SKColor(red: 0.40, green: 0.50, blue: 0.64, alpha: 1),
                           kit: SKColor(red: 0.36, green: 0.27, blue: 0.17, alpha: 1),
                           boots: SKColor(red: 0.15, green: 0.12, blue: 0.09, alpha: 1))
        case .british, .canadian:
            return Uniform(tunic: SKColor(red: 0.58, green: 0.51, blue: 0.32, alpha: 1),
                           trousers: SKColor(red: 0.50, green: 0.44, blue: 0.28, alpha: 1),
                           helmet: SKColor(red: 0.40, green: 0.41, blue: 0.27, alpha: 1),
                           kit: SKColor(red: 0.74, green: 0.69, blue: 0.50, alpha: 1),
                           boots: SKColor(red: 0.28, green: 0.19, blue: 0.11, alpha: 1))
        case .german:
            return Uniform(tunic: SKColor(red: 0.48, green: 0.52, blue: 0.47, alpha: 1),
                           trousers: SKColor(red: 0.37, green: 0.40, blue: 0.37, alpha: 1),
                           helmet: SKColor(red: 0.33, green: 0.37, blue: 0.34, alpha: 1),
                           kit: SKColor(red: 0.22, green: 0.17, blue: 0.12, alpha: 1),
                           boots: SKColor(red: 0.13, green: 0.11, blue: 0.09, alpha: 1))
        }
    }

    // MARK: Primitives

    static func shape(_ path: CGPath, _ fill: SKColor, line: CGFloat = 0.9, stroke: SKColor = outline) -> SKShapeNode {
        let n = SKShapeNode(path: path)
        n.fillColor = fill
        n.strokeColor = line > 0 ? stroke : .clear
        n.lineWidth = line
        n.isAntialiased = true
        return n
    }

    static func rect(_ r: CGRect, _ fill: SKColor, corner: CGFloat = 1, line: CGFloat = 0.9) -> SKShapeNode {
        shape(CGPath(roundedRect: r, cornerWidth: corner, cornerHeight: corner, transform: nil), fill, line: line)
    }

    static func ellipse(_ r: CGRect, _ fill: SKColor, line: CGFloat = 0.9) -> SKShapeNode {
        shape(CGPath(ellipseIn: r, transform: nil), fill, line: line)
    }

    static func stroke(_ from: CGPoint, _ to: CGPoint, _ color: SKColor, width: CGFloat) -> SKShapeNode {
        let p = CGMutablePath()
        p.move(to: from)
        p.addLine(to: to)
        let n = SKShapeNode(path: p)
        n.strokeColor = color
        n.lineWidth = width
        n.lineCap = .round
        return n
    }

    static func shadow(width: CGFloat, y: CGFloat) -> SKShapeNode {
        let s = ellipse(CGRect(x: -width / 2, y: y - 2, width: width, height: 4.5), SKColor(white: 0, alpha: 0.35), line: 0)
        return s
    }

    // MARK: Soldiers

    /// A standing rifleman. `pose` varies rifle angle and lean so a squad doesn't look cloned.
    static func rifleman(_ side: Side, pose: Int, advancing: Bool = false) -> SKNode {
        let u = uniform(side)
        let front = Palette.atTop(side)        // the army at the top of the screen faces the viewer
        let n = SKNode()
        n.addChild(shadow(width: 13, y: -11))

        // Legs and boots (a slight stride on odd poses).
        let stride: CGFloat = advancing ? 1.7 : (pose % 2 == 0 ? 0 : 0.8)
        for (i, x) in [-2.2, 0.4].enumerated() {
            let dy = i == 0 ? stride : -stride
            n.addChild(rect(CGRect(x: x, y: -9.5 + dy, width: 2.6, height: 6), u.trousers, corner: 0.8))
            n.addChild(rect(CGRect(x: x - 0.2, y: -11 + dy, width: 3, height: 2), u.boots, corner: 0.8))
        }

        // Body with webbing.
        let body = rect(CGRect(x: -4.6, y: -4.2, width: 9.2, height: 9.4), u.tunic, corner: 3)
        n.addChild(body)
        n.addChild(rect(CGRect(x: -4.4, y: -2.2, width: 8.8, height: 1.4), u.kit, corner: 0.5, line: 0.5))
        if front {
            n.addChild(stroke(CGPoint(x: -3.6, y: 4.6), CGPoint(x: 2.6, y: -1), u.kit, width: 1.2))   // cross strap
        } else {
            n.addChild(rect(CGRect(x: -3.2, y: -1, width: 6.4, height: 5.2), u.kit, corner: 1.4, line: 0.7)) // pack
            n.addChild(rect(CGRect(x: -2.2, y: 3.6, width: 4.4, height: 1.8), u.helmet, corner: 0.8, line: 0.5)) // bedroll
        }

        // Rifle with bayonet; angle varies with pose.
        let angles: [CGFloat] = [0.95, 0.75, 1.1, 0.85]
        let a = advancing ? 0.5 : angles[pose % angles.count]     // advancing: rifle lowered to the charge
        let butt = CGPoint(x: -5.5, y: -5)
        let muzzle = CGPoint(x: butt.x + cos(a) * 15, y: butt.y + sin(a) * 15)
        let tip = CGPoint(x: muzzle.x + cos(a) * 4.5, y: muzzle.y + sin(a) * 4.5)
        n.addChild(stroke(butt, muzzle, wood, width: 1.8))
        n.addChild(stroke(muzzle, tip, SKColor(white: 0.86, alpha: 1), width: 1.0))
        // Hands on the rifle.
        n.addChild(ellipse(CGRect(x: butt.x + cos(a) * 4 - 1.4, y: butt.y + sin(a) * 4 - 1.4, width: 2.8, height: 2.8), skin, line: 0.5))
        n.addChild(ellipse(CGRect(x: butt.x + cos(a) * 9 - 1.4, y: butt.y + sin(a) * 9 - 1.4, width: 2.8, height: 2.8), skin, line: 0.5))

        // Oversized head and helmet.
        n.addChild(head(side, front: front, y: 8.4, variant: pose))
        n.zRotation = advancing ? -0.13 : (pose == 3 ? -0.06 : (pose == 1 ? 0.05 : 0))
        return n
    }

    /// A rifleman down on one knee, rifle levelled at the enemy (up the board for the British, down for the Germans).
    static func kneelingRifleman(_ side: Side, pose: Int) -> SKNode {
        let u = uniform(side)
        let front = Palette.atTop(side)        // the army at the top of the screen faces the viewer
        let n = SKNode()
        n.addChild(shadow(width: 14, y: -8))
        n.addChild(rect(CGRect(x: -5, y: -8, width: 7, height: 2.6), u.trousers, corner: 1))       // folded leg
        n.addChild(rect(CGRect(x: 1, y: -8.5, width: 2.8, height: 4.5), u.trousers, corner: 0.8))  // knee
        n.addChild(rect(CGRect(x: -6, y: -8.6, width: 2.8, height: 2), u.boots, corner: 0.8))
        n.addChild(rect(CGRect(x: -4.4, y: -5.6, width: 8.8, height: 8.6), u.tunic, corner: 3))
        n.addChild(rect(CGRect(x: -4.2, y: -3.6, width: 8.4, height: 1.3), u.kit, corner: 0.5, line: 0.5))
        if !front { n.addChild(rect(CGRect(x: -2.8, y: -2.4, width: 5.6, height: 4.2), u.kit, corner: 1.2, line: 0.6)) }
        let dir: CGFloat = front ? -1 : 1
        let lean: CGFloat = pose % 2 == 0 ? 0.22 : -0.12
        let butt = CGPoint(x: 5.0, y: -1.5 * dir)
        let muzzle = CGPoint(x: butt.x + lean * 8, y: butt.y + 13 * dir)
        let tip = CGPoint(x: muzzle.x + lean * 2.4, y: muzzle.y + 4 * dir)
        let grip = CGPoint(x: butt.x + lean * 3, y: butt.y + 5 * dir)
        n.addChild(stroke(butt, muzzle, wood, width: 1.8))
        n.addChild(stroke(muzzle, tip, SKColor(white: 0.86, alpha: 1), width: 1.0))
        n.addChild(stroke(CGPoint(x: 2.6, y: 0.4), grip, u.tunic, width: 2.4))                      // supporting arm
        n.addChild(ellipse(CGRect(x: grip.x - 1.3, y: grip.y - 1.3, width: 2.6, height: 2.6), skin, line: 0.5))
        n.addChild(head(side, front: front, y: 6.6, variant: pose))
        return n
    }

    /// Sergeant's stripes, worn on the sleeve of each unit's NCO.
    static func chevrons(at p: CGPoint) -> SKNode {
        let path = CGMutablePath()
        for i in 0..<3 {
            let y = p.y - CGFloat(i) * 1.4
            path.move(to: CGPoint(x: p.x - 1.6, y: y))
            path.addLine(to: CGPoint(x: p.x, y: y - 1.2))
            path.addLine(to: CGPoint(x: p.x + 1.6, y: y))
        }
        let s = SKShapeNode(path: path)
        s.strokeColor = SKColor(white: 0.97, alpha: 0.95)
        s.lineWidth = 0.75
        s.fillColor = .clear
        return s
    }

    /// A kneeling crewman for weapon teams.
    static func crewman(_ side: Side, pose: Int) -> SKNode {
        let u = uniform(side)
        let front = Palette.atTop(side)        // the army at the top of the screen faces the viewer
        let n = SKNode()
        n.addChild(shadow(width: 13, y: -8))
        n.addChild(rect(CGRect(x: -5, y: -8, width: 7, height: 2.6), u.trousers, corner: 1))       // folded leg
        n.addChild(rect(CGRect(x: 1, y: -8.5, width: 2.8, height: 4.5), u.trousers, corner: 0.8))  // knee
        n.addChild(rect(CGRect(x: -6, y: -8.6, width: 2.8, height: 2), u.boots, corner: 0.8))
        n.addChild(rect(CGRect(x: -4.4, y: -5.6, width: 8.8, height: 8.6), u.tunic, corner: 3))
        n.addChild(rect(CGRect(x: -4.2, y: -3.6, width: 8.4, height: 1.3), u.kit, corner: 0.5, line: 0.5))
        if !front { n.addChild(rect(CGRect(x: -2.8, y: -2.4, width: 5.6, height: 4.2), u.kit, corner: 1.2, line: 0.6)) }
        // Arms reaching forward (towards the weapon).
        let reach: CGFloat = pose % 2 == 0 ? 1 : -1
        n.addChild(stroke(CGPoint(x: 3.5 * reach, y: 0), CGPoint(x: 6.5 * reach, y: 2.5), u.tunic, width: 2.4))
        n.addChild(ellipse(CGRect(x: 6.5 * reach - 1.3, y: 1.3, width: 2.6, height: 2.6), skin, line: 0.5))
        n.addChild(head(side, front: front, y: 6.6, variant: pose))
        return n
    }

    /// How a soldier wears his face, by army and year. The British Army required a moustache until
    /// October 1916; the French "poilu" was named for his beard; German fashion ran from the upturned
    /// Kaiser moustache to none. Beards thinned out on every side once gas masks had to seal.
    enum FacialHair: Equatable {
        case none, trimmed, full, upturned, goatee, beard
    }

    static func facialHair(for nation: Nation, year: Int, variant: Int) -> FacialHair {
        let v = ((variant % 4) + 4) % 4
        let late = year >= 1917
        let styles: [FacialHair]
        switch nation.parent {
        case .french: styles = late ? [.beard, .full, .trimmed, .full] : [.beard, .full, .beard, .goatee]
        case .german: styles = late ? [.trimmed, .none, .none, .full] : [.upturned, .full, .none, .goatee]
        default: styles = late ? [.trimmed, .none, .none, .none] : [.trimmed, .full, .trimmed, .none]
        }
        return styles[v]
    }

    static func head(_ side: Side, front: Bool, y: CGFloat, variant: Int = 0) -> SKNode {
        let n = SKNode()
        n.position = CGPoint(x: 0, y: y)
        n.addChild(ellipse(CGRect(x: -4, y: -4, width: 8, height: 8), skin, line: 0.9))
        let hairs: [SKColor] = [SKColor(red: 0.30, green: 0.19, blue: 0.10, alpha: 1), SKColor(red: 0.13, green: 0.10, blue: 0.08, alpha: 1),
                                SKColor(red: 0.52, green: 0.38, blue: 0.20, alpha: 1), SKColor(red: 0.42, green: 0.40, blue: 0.38, alpha: 1)]
        let hair = hairs[((variant % 4) + 4) % 4]
        let style = facialHair(for: Palette.nation(side), year: Palette.groundYear, variant: variant)
        if !front {
            // Seen from behind, a man's whiskers still show: the ends of a big moustache past his
            // cheeks, the fringe of a beard under his jaw, side-whiskers below the cap.
            switch style {
            case .full, .upturned:
                let lift: CGFloat = style == .upturned ? 1.1 : -0.7
                n.addChild(stroke(CGPoint(x: -3.7, y: -1.9), CGPoint(x: -5.3, y: -1.9 + lift), hair, width: 1.1))
                n.addChild(stroke(CGPoint(x: 3.7, y: -1.9), CGPoint(x: 5.3, y: -1.9 + lift), hair, width: 1.1))
            case .beard:
                let fringe = CGMutablePath()
                fringe.move(to: CGPoint(x: -4.3, y: -0.6))
                fringe.addQuadCurve(to: CGPoint(x: 4.3, y: -0.6), control: CGPoint(x: 0, y: -8.2))
                fringe.addQuadCurve(to: CGPoint(x: -4.3, y: -0.6), control: CGPoint(x: 0, y: -6.4))
                n.addChild(shape(fringe, hair, line: 0.4))
            case .trimmed, .goatee:
                n.addChild(stroke(CGPoint(x: -3.9, y: 0.4), CGPoint(x: -3.6, y: -1.8), hair, width: 0.9))
                n.addChild(stroke(CGPoint(x: 3.9, y: 0.4), CGPoint(x: 3.6, y: -1.8), hair, width: 0.9))
            case .none:
                break
            }
        }
        if front {
            // A beard goes on first, so the eyes and moustache sit over it.
            if style == .beard {
                let jaw = CGMutablePath()
                jaw.move(to: CGPoint(x: -3.7, y: -1.6))
                jaw.addQuadCurve(to: CGPoint(x: 3.7, y: -1.6), control: CGPoint(x: 0, y: -7.4))
                jaw.addQuadCurve(to: CGPoint(x: -3.7, y: -1.6), control: CGPoint(x: 0, y: -3.4))
                n.addChild(shape(jaw, hair, line: 0.4))
            }
            if style == .goatee {
                n.addChild(ellipse(CGRect(x: -1.1, y: -4.5, width: 2.2, height: 1.7), hair, line: 0.3))
            }
            for x in [-1.6, 1.6] as [CGFloat] {
                n.addChild(ellipse(CGRect(x: x - 0.7, y: -1.6, width: 1.4, height: 1.6), outline, line: 0))
            }
            switch style {
            case .none:
                n.addChild(stroke(CGPoint(x: -0.9, y: -3.0), CGPoint(x: 0.9, y: -3.0), SKColor(red: 0.55, green: 0.33, blue: 0.26, alpha: 1), width: 0.6))   // a mouth
            case .trimmed, .goatee:
                n.addChild(stroke(CGPoint(x: -1.4, y: -2.9), CGPoint(x: 1.4, y: -2.9), hair, width: 1.0))
            case .full, .beard:
                n.addChild(stroke(CGPoint(x: -2.1, y: -2.8), CGPoint(x: 2.1, y: -2.8), hair, width: 1.4))
                n.addChild(stroke(CGPoint(x: -2.1, y: -2.8), CGPoint(x: -2.6, y: -3.6), hair, width: 1.0))
                n.addChild(stroke(CGPoint(x: 2.1, y: -2.8), CGPoint(x: 2.6, y: -3.6), hair, width: 1.0))
            case .upturned:
                n.addChild(stroke(CGPoint(x: -1.7, y: -2.9), CGPoint(x: 1.7, y: -2.9), hair, width: 1.2))
                n.addChild(stroke(CGPoint(x: -1.7, y: -2.9), CGPoint(x: -2.8, y: -1.7), hair, width: 0.9))
                n.addChild(stroke(CGPoint(x: 1.7, y: -2.9), CGPoint(x: 2.8, y: -1.7), hair, width: 0.9))
            }
        }
        n.addChild(headgear(side, front: front))
        return n
    }

    // MARK: Headgear (follows the year of the battle)

    /// What each army actually wore on its head in a given year of the war.
    enum Headgear: Equatable {
        case serviceCap      // British stiff peaked cap, 1914-15
        case brodie          // British steel helmet, general issue from 1916
        case pickelhaube     // German spiked leather helmet under its cloth cover, 1914-15
        case stahlhelm       // German M1916 steel helmet
        case kepi            // French red kepi, 1914
        case adrian          // French M1915 steel helmet

        var name: String {
            switch self {
            case .serviceCap: return "service dress cap"
            case .brodie: return "Brodie steel helmet"
            case .pickelhaube: return "Pickelhaube with field cover"
            case .stahlhelm: return "Stahlhelm M1916"
            case .kepi: return "kepi"
            case .adrian: return "Adrian helmet M1915"
            }
        }
    }

    /// Steel helmets reached the line in numbers during 1916: the Brodie after first issues
    /// in late 1915, the Stahlhelm from Verdun onwards. Before that both armies wore cloth and leather.
    static func headgear(for side: Side, year: Int) -> Headgear {
        headgear(for: Palette.nation(side), year: year)
    }

    /// The French took to the Adrian helmet during 1915, a year ahead of the other two armies.
    static func headgear(for nation: Nation, year: Int) -> Headgear {
        switch nation.parent {
        case .british, .canadian: return year >= 1916 ? .brodie : .serviceCap
        case .german: return year >= 1916 ? .stahlhelm : .pickelhaube
        case .french: return year >= 1915 ? .adrian : .kepi
        }
    }

    /// The headgear alone, drawn around a head centred on the origin.
    static func headgear(_ side: Side, front: Bool, year: Int = Palette.groundYear) -> SKNode {
        let u = uniform(side)
        let n = SKNode()
        switch headgear(for: side, year: year) {
        case .brodie:
            // Wide shallow brim with a low dome.
            n.addChild(ellipse(CGRect(x: -6.6, y: 0.4, width: 13.2, height: 4.6), u.helmet))
            n.addChild(ellipse(CGRect(x: -3.6, y: 1.6, width: 7.2, height: 4.6), u.helmet))
            n.addChild(stroke(CGPoint(x: -2.4, y: 4.6), CGPoint(x: 1.6, y: 5.4), SKColor(white: 1, alpha: 0.25), width: 0.8))
        case .serviceCap:
            // Khaki cloth cap: flat crown wider than the band, brown leather peak, brass badge.
            let cloth = SKColor(red: 0.56, green: 0.49, blue: 0.30, alpha: 1)
            let band = SKColor(red: 0.47, green: 0.41, blue: 0.25, alpha: 1)
            n.addChild(ellipse(CGRect(x: -5.6, y: 1.8, width: 11.2, height: 4.6), cloth))
            n.addChild(rect(CGRect(x: -4.3, y: 0.3, width: 8.6, height: 2.4), band, corner: 0.9))
            if front {
                n.addChild(ellipse(CGRect(x: -3.9, y: -0.9, width: 7.8, height: 1.9), u.boots, line: 0.6))
                n.addChild(ellipse(CGRect(x: -0.9, y: 1.9, width: 1.8, height: 1.8), brass, line: 0.4))
            }
        case .stahlhelm:
            // Rounded crown with a flared skirt over the ears.
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -6, y: -1.2))
            p.addLine(to: CGPoint(x: -4.6, y: 0.6))
            p.addCurve(to: CGPoint(x: 4.6, y: 0.6), control1: CGPoint(x: -4.8, y: 8.2), control2: CGPoint(x: 4.8, y: 8.2))
            p.addLine(to: CGPoint(x: 6, y: -1.2))
            p.addLine(to: CGPoint(x: 4.2, y: -0.6))
            p.addLine(to: CGPoint(x: -4.2, y: -0.6))
            p.closeSubpath()
            n.addChild(shape(p, u.helmet))
            n.addChild(stroke(CGPoint(x: -2.4, y: 4.4), CGPoint(x: 1.2, y: 5.2), SKColor(white: 1, alpha: 0.22), width: 0.8))
        case .pickelhaube:
            // Leather helmet hidden under the reed-green field cover, spike and all.
            let cover = SKColor(red: 0.50, green: 0.51, blue: 0.39, alpha: 1)
            let spike = CGMutablePath()
            spike.move(to: CGPoint(x: -1.1, y: 5.2))
            spike.addLine(to: CGPoint(x: 0, y: 9.6))
            spike.addLine(to: CGPoint(x: 1.1, y: 5.2))
            spike.closeSubpath()
            n.addChild(shape(spike, cover, line: 0.7))
            n.addChild(ellipse(CGRect(x: -5.5, y: -0.5, width: 11, height: 2.4), cover))      // visor and neck guard
            let dome = CGMutablePath()
            dome.move(to: CGPoint(x: -4.5, y: 0.5))
            dome.addCurve(to: CGPoint(x: 4.5, y: 0.5), control1: CGPoint(x: -4.6, y: 7.6), control2: CGPoint(x: 4.6, y: 7.6))
            dome.closeSubpath()
            n.addChild(shape(dome, cover))
            if front {
                // Regimental number stencilled on the cover.
                n.addChild(stroke(CGPoint(x: -0.9, y: 2.6), CGPoint(x: 0.9, y: 2.6), SKColor(red: 0.50, green: 0.14, blue: 0.10, alpha: 1), width: 1.0))
            }
            n.addChild(stroke(CGPoint(x: -2.2, y: 4.0), CGPoint(x: 0.8, y: 4.8), SKColor(white: 1, alpha: 0.16), width: 0.8))
        case .adrian:
            // A round crown with a narrow brim all round and the raised comb running front to back.
            n.addChild(ellipse(CGRect(x: -5.6, y: 0.2, width: 11.2, height: 3.4), u.helmet))
            let crown = CGMutablePath()
            crown.move(to: CGPoint(x: -4.2, y: 1.4))
            crown.addCurve(to: CGPoint(x: 4.2, y: 1.4), control1: CGPoint(x: -4.4, y: 7.6), control2: CGPoint(x: 4.4, y: 7.6))
            crown.closeSubpath()
            n.addChild(shape(crown, u.helmet))
            n.addChild(stroke(CGPoint(x: 0, y: 3.2), CGPoint(x: 0, y: 6.9), SKColor(white: 0.08, alpha: 0.8), width: 1.6))        // comb
            n.addChild(stroke(CGPoint(x: 0, y: 3.4), CGPoint(x: 0, y: 6.7), u.helmet, width: 0.9))
            if front { n.addChild(ellipse(CGRect(x: -0.9, y: 1.8, width: 1.8, height: 1.6), brass, line: 0.3)) }                   // flaming-grenade badge
            n.addChild(stroke(CGPoint(x: -2.4, y: 4.2), CGPoint(x: -1.0, y: 5.4), SKColor(white: 1, alpha: 0.22), width: 0.8))
        case .kepi:
            // Red crown, dark blue band, small leather peak.
            let red = SKColor(red: 0.72, green: 0.16, blue: 0.14, alpha: 1)
            let band = SKColor(red: 0.16, green: 0.20, blue: 0.38, alpha: 1)
            n.addChild(rect(CGRect(x: -3.9, y: 1.6, width: 7.8, height: 4.6), red, corner: 1.4))
            n.addChild(ellipse(CGRect(x: -3.6, y: 5.0, width: 7.2, height: 2.2), red))
            n.addChild(rect(CGRect(x: -4.0, y: 0.6, width: 8.0, height: 2.0), band, corner: 0.7))
            if front { n.addChild(ellipse(CGRect(x: -3.4, y: -0.5, width: 6.8, height: 1.7), u.boots, line: 0.5)) }
        }
        return n
    }

    // MARK: Weapons (drawn pointing up the screen; rotated for the side that faces down)

    static func machineGun(_ side: Side) -> SKNode {
        let n = SKNode()
        n.addChild(shadow(width: 22, y: -8))
        // Sandbag crescent in front of the gun.
        let sand = SKColor(red: 0.69, green: 0.62, blue: 0.45, alpha: 1)
        for i in 0..<5 {
            let a = CGFloat.pi * (0.2 + CGFloat(i) * 0.15)
            let bag = rect(CGRect(x: -3.6, y: -2, width: 7.2, height: 4), sand, corner: 2, line: 0.7)
            bag.position = CGPoint(x: cos(a) * 13, y: sin(a) * 9 + 2)
            bag.zRotation = a - .pi / 2
            n.addChild(bag)
        }
        // Tripod.
        for (dx, dy) in [(-6.0, -7.0), (6.0, -7.0), (0.0, -9.5)] as [(CGFloat, CGFloat)] {
            n.addChild(stroke(.zero, CGPoint(x: dx, y: dy), steel, width: 1.4))
        }
        // Receiver, water jacket and muzzle.
        n.addChild(rect(CGRect(x: -3.2, y: -4.5, width: 6.4, height: 7), steel, corner: 1.2))
        n.addChild(rect(CGRect(x: -2.2, y: 2, width: 4.4, height: 10), SKColor(red: 0.34, green: 0.35, blue: 0.32, alpha: 1), corner: 2))
        n.addChild(rect(CGRect(x: -1, y: 11.5, width: 2, height: 3), steel, corner: 0.6, line: 0.6))
        // Ammunition box and brass belt.
        n.addChild(rect(CGRect(x: 4, y: -5, width: 5, height: 4), uniform(side).helmet, corner: 0.8))
        for i in 0..<4 {
            n.addChild(ellipse(CGRect(x: 3.2 - CGFloat(i) * 1.6, y: -1.2 + CGFloat(i) * 0.4, width: 1.3, height: 1.3), brass, line: 0))
        }
        return n
    }

    static func mortar(_ side: Side) -> SKNode {
        let n = SKNode()
        n.addChild(shadow(width: 18, y: -7))
        n.addChild(ellipse(CGRect(x: -6.5, y: -7, width: 13, height: 5), steel))          // baseplate
        n.addChild(stroke(CGPoint(x: 1, y: 3), CGPoint(x: -4, y: -4), steel, width: 1.3))  // bipod
        n.addChild(stroke(CGPoint(x: 1, y: 3), CGPoint(x: 5, y: -4), steel, width: 1.3))
        let tube = rect(CGRect(x: -2.2, y: -2, width: 4.4, height: 15), SKColor(red: 0.30, green: 0.31, blue: 0.29, alpha: 1), corner: 1.6)
        tube.position = CGPoint(x: 0, y: -4)
        tube.zRotation = -0.35
        n.addChild(tube)
        // Ammunition crate with shell noses.
        n.addChild(rect(CGRect(x: -12, y: -6.5, width: 6.5, height: 5), wood, corner: 0.8))
        for i in 0..<3 {
            n.addChild(ellipse(CGRect(x: -11.4 + CGFloat(i) * 2, y: -2.4, width: 1.6, height: 2.2), brass, line: 0.4))
        }
        return n
    }

    /// A field gun seen from above: barrel, shield, two spoked wheels and a split trail.
    static func fieldGun(_ side: Side) -> SKNode {
        let n = SKNode()
        n.addChild(shadow(width: 30, y: -6))
        n.addChild(stroke(CGPoint(x: 0, y: -1), CGPoint(x: -5, y: -13), wood, width: 1.8))     // trail
        n.addChild(stroke(CGPoint(x: 0, y: -1), CGPoint(x: 5, y: -13), wood, width: 1.8))
        for x in [-10.0, 10.0] as [CGFloat] {                                                // wheels
            n.addChild(rect(CGRect(x: x - 1.6, y: -6, width: 3.2, height: 12), wood, corner: 1.4))
            n.addChild(stroke(CGPoint(x: x - 1.6, y: 0), CGPoint(x: x + 1.6, y: 0), steel, width: 0.8))
        }
        n.addChild(stroke(CGPoint(x: -9, y: 0), CGPoint(x: 9, y: 0), steel, width: 1.4))       // axle
        n.addChild(rect(CGRect(x: -1.7, y: -3, width: 3.4, height: 19), SKColor(red: 0.30, green: 0.31, blue: 0.29, alpha: 1), corner: 1.4))  // barrel
        n.addChild(rect(CGRect(x: -7.5, y: 1.5, width: 15, height: 2.6), SKColor(red: 0.36, green: 0.38, blue: 0.34, alpha: 1), corner: 0.6))  // shield
        // Shells stacked by the trail.
        for i in 0..<3 {
            n.addChild(ellipse(CGRect(x: 8 + CGFloat(i) * 2.2, y: -13, width: 1.8, height: 4.4), brass, line: 0.4))
        }
        return n
    }

    // MARK: Type badges (shown on the unit's base so types read at a glance)

    static func badge(_ kind: UnitKind, side: Side) -> SKNode {
        let n = SKNode()
        let disc = ellipse(CGRect(x: -7, y: -7, width: 14, height: 14), SKColor(white: 0.08, alpha: 0.85), line: 1.2)
        disc.strokeColor = Palette.sideColor(side)
        n.addChild(disc)
        let ink = SKColor(red: 0.95, green: 0.88, blue: 0.66, alpha: 1)
        switch kind {
        case .infantry:   // crossed rifles
            n.addChild(stroke(CGPoint(x: -3.5, y: -3.5), CGPoint(x: 3.5, y: 3.5), ink, width: 1.4))
            n.addChild(stroke(CGPoint(x: -3.5, y: 3.5), CGPoint(x: 3.5, y: -3.5), ink, width: 1.4))
        case .machineGun: // three rounds
            for x in [-3.2, 0, 3.2] as [CGFloat] {
                n.addChild(ellipse(CGRect(x: x - 1.2, y: -1.2, width: 2.4, height: 2.4), ink, line: 0))
            }
        case .mortar:     // high arc
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -4, y: -3))
            p.addQuadCurve(to: CGPoint(x: 4, y: -3), control: CGPoint(x: 0, y: 7))
            let arc = SKShapeNode(path: p)
            arc.strokeColor = ink
            arc.lineWidth = 1.4
            n.addChild(arc)
            n.addChild(ellipse(CGRect(x: 2.6, y: -4.4, width: 2.6, height: 2.6), ink, line: 0))
        case .fieldArtillery:   // a gun on its wheel
            n.addChild(ellipse(CGRect(x: -4.6, y: -4.2, width: 5.6, height: 5.6), .clear, line: 1.2))
            n.addChild(stroke(CGPoint(x: -2.4, y: -0.6), CGPoint(x: 4.8, y: 3.4), ink, width: 1.7))
            n.addChild(stroke(CGPoint(x: -2.0, y: -1.6), CGPoint(x: -5.0, y: -4.2), ink, width: 1.1))
        case .tank:       // a tracked lozenge
            // A tank from the side: the rhomboid track run, wheels inside it, a sponson gun.
            let run = CGMutablePath()
            run.move(to: CGPoint(x: -5.2, y: -1.2))
            run.addLine(to: CGPoint(x: -3.0, y: 2.6))
            run.addLine(to: CGPoint(x: 3.6, y: 2.6))
            run.addLine(to: CGPoint(x: 5.4, y: -0.4))
            run.addLine(to: CGPoint(x: 4.0, y: -2.8))
            run.addLine(to: CGPoint(x: -4.0, y: -2.8))
            run.closeSubpath()
            let track = SKShapeNode(path: run)
            track.fillColor = .clear
            track.strokeColor = ink
            track.lineWidth = 1.2
            track.lineJoin = .round
            n.addChild(track)
            for x in [-2.6, 0.0, 2.6] as [CGFloat] {
                n.addChild(ellipse(CGRect(x: x - 0.8, y: -1.9, width: 1.6, height: 1.6), ink, line: 0))
            }
            n.addChild(stroke(CGPoint(x: 0.4, y: 0.9), CGPoint(x: 4.4, y: 1.5), ink, width: 1.0))
        }
        return n
    }
}
