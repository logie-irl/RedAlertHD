import SwiftUI
import AppKit
import GameCore

// MARK: - Illustration

/// Which original illustration a command card uses, derived from its definition id.
enum CardArtKind {
    case recon, probe, attack, assault, reconInForce, forward, outFlanked, tactic, generic

    init(card: CommandCard) {
        self = card.isTactic ? .tactic : CardArtKind(definitionID: card.definitionID)
    }

    init(definitionID id: String) {
        switch true {
        case id == "recon_in_force": self = .reconInForce
        case id.hasPrefix("recon"): self = .recon
        case id.hasPrefix("probe"): self = .probe
        case id.hasPrefix("attack"): self = .attack
        case id.hasPrefix("assault"): self = .assault
        case id == "forward": self = .forward
        case id == "out_flanked": self = .outFlanked
        default: self = .generic
        }
    }

    var category: String {
        switch self {
        case .recon, .probe, .attack, .assault: return "SECTION"
        case .reconInForce, .forward, .outFlanked: return "SECTION"
        case .tactic: return "TACTIC"
        case .generic: return "COMMAND"
        }
    }
}

/// Original painted-style vignettes drawn with SwiftUI Canvas: dusk sky, broken horizon,
/// wire and figures in silhouette. No external artwork.
struct CardIllustration: View {
    let kind: CardArtKind
    let sectors: [Sector]

    private static let ink = Color(red: 0.09, green: 0.08, blue: 0.06)
    private static let brass = Color(red: 0.86, green: 0.70, blue: 0.38)

    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height
            let horizon = h * 0.64

            // Sky and ground.
            ctx.fill(Path(CGRect(x: 0, y: 0, width: w, height: horizon + 2)),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.25, green: 0.25, blue: 0.24),
                                                             Color(red: 0.55, green: 0.45, blue: 0.31),
                                                             Color(red: 0.72, green: 0.55, blue: 0.33)]),
                                           startPoint: .zero, endPoint: CGPoint(x: 0, y: horizon)))
            ctx.fill(Path(CGRect(x: 0, y: horizon, width: w, height: h - horizon)),
                     with: .linearGradient(Gradient(colors: [Color(red: 0.27, green: 0.22, blue: 0.15),
                                                             Color(red: 0.13, green: 0.11, blue: 0.08)]),
                                           startPoint: CGPoint(x: 0, y: horizon), endPoint: CGPoint(x: 0, y: h)))

            // Drifting smoke banks.
            ctx.drawLayer { layer in
                layer.addFilter(.blur(radius: w * 0.05))
                for (i, x) in [0.18, 0.55, 0.85].enumerated() {
                    let r = CGRect(x: w * x - w * 0.22, y: horizon - h * (0.18 + Double(i) * 0.06), width: w * 0.44, height: h * 0.16)
                    layer.fill(Path(ellipseIn: r), with: .color(Color(white: 0.85, opacity: 0.18)))
                }
            }
            // Shattered tree stumps on the horizon.
            for (x, th) in [(0.08, 0.20), (0.27, 0.12), (0.64, 0.24), (0.9, 0.14)] {
                var p = Path()
                p.move(to: CGPoint(x: w * x, y: horizon))
                p.addLine(to: CGPoint(x: w * x + 1, y: horizon - h * th))
                p.move(to: CGPoint(x: w * x + 1, y: horizon - h * th * 0.6))
                p.addLine(to: CGPoint(x: w * x + w * 0.04, y: horizon - h * th * 0.78))
                ctx.stroke(p, with: .color(Self.ink.opacity(0.75)), lineWidth: max(1.4, w * 0.012))
            }
            // Ground undulation.
            var ridge = Path()
            ridge.move(to: CGPoint(x: 0, y: horizon))
            ridge.addCurve(to: CGPoint(x: w, y: horizon - h * 0.02),
                           control1: CGPoint(x: w * 0.3, y: horizon - h * 0.06), control2: CGPoint(x: w * 0.7, y: horizon + h * 0.05))
            ridge.addLine(to: CGPoint(x: w, y: h)); ridge.addLine(to: CGPoint(x: 0, y: h)); ridge.closeSubpath()
            ctx.fill(ridge, with: .color(Color(red: 0.19, green: 0.16, blue: 0.11).opacity(0.85)))

            let ground = horizon + h * 0.08
            func soldier(_ x: Double, _ y: Double, _ s: Double, lean: Double = 0, kneel: Bool = false, flip: Bool = false) {
                drawSoldier(&ctx, at: CGPoint(x: x, y: y), scale: s, lean: lean, kneel: kneel, flip: flip)
            }

            switch kind {
            case .recon:
                flare(&ctx, CGPoint(x: w * 0.78, y: h * 0.16), r: w * 0.16)
                wire(&ctx, y: ground + h * 0.05, w: w, h: h)
                parapet(&ctx, w: w, h: h)
                binoculars(&ctx, center: CGPoint(x: w * 0.5, y: h * 0.80), w: w)
            case .probe:
                wire(&ctx, y: ground, w: w, h: h)
                soldier(w * 0.36, ground + h * 0.14, h * 0.20, lean: 0.9, kneel: true)
                soldier(w * 0.62, ground + h * 0.18, h * 0.22, lean: 0.8, kneel: true)
            case .attack:
                flare(&ctx, CGPoint(x: w * 0.2, y: h * 0.14), r: w * 0.12)
                for (i, x) in [0.22, 0.5, 0.78].enumerated() {
                    soldier(w * x, ground + h * (0.16 + Double(i % 2) * 0.05), h * 0.27, lean: 0.35)
                }
            case .assault:
                flare(&ctx, CGPoint(x: w * 0.52, y: h * 0.12), r: w * 0.2)
                for x in [0.12, 0.3, 0.7, 0.88] { soldier(w * x, ground + h * 0.03, h * 0.16, lean: 0.4) }
                parapet(&ctx, w: w, h: h)
                ladder(&ctx, base: CGPoint(x: w * 0.5, y: h), top: CGPoint(x: w * 0.55, y: h * 0.66), w: w)
                soldier(w * 0.54, h * 0.82, h * 0.26, lean: 0.25)
            case .reconInForce:
                for x in [0.18, 0.5, 0.82] { soldier(w * x, ground + h * 0.1, h * 0.19, lean: 0.7, kneel: true) }
                arrows(&ctx, from: [0.18, 0.5, 0.82].map { CGPoint(x: w * $0, y: h * 0.62) }, dy: -h * 0.28, w: w)
            case .forward:
                for (i, x) in [0.1, 0.3, 0.5, 0.7, 0.9].enumerated() {
                    soldier(w * x, ground + h * (0.12 + Double(i % 2) * 0.06), h * 0.22, lean: 0.4)
                }
                arrows(&ctx, from: [CGPoint(x: w * 0.5, y: h * 0.5)], dy: -h * 0.3, w: w)
            case .outFlanked:
                // Enemy trench in the middle, two arrows sweeping round the flanks.
                var trench = Path()
                trench.move(to: CGPoint(x: w * 0.3, y: horizon - h * 0.04))
                for i in 1...6 { trench.addLine(to: CGPoint(x: w * (0.3 + Double(i) * 0.067), y: horizon - h * (i % 2 == 0 ? 0.04 : 0.07))) }
                ctx.stroke(trench, with: .color(Self.ink), lineWidth: w * 0.03)
                for flip in [false, true] {
                    var a = Path()
                    let sx = flip ? w * 0.92 : w * 0.08
                    a.move(to: CGPoint(x: sx, y: h * 0.92))
                    a.addCurve(to: CGPoint(x: w * 0.5 + (flip ? w * 0.06 : -w * 0.06), y: h * 0.26),
                               control1: CGPoint(x: sx, y: h * 0.4), control2: CGPoint(x: flip ? w * 0.75 : w * 0.25, y: h * 0.22))
                    ctx.stroke(a, with: .color(Self.brass.opacity(0.9)), style: StrokeStyle(lineWidth: w * 0.025, lineCap: .round, dash: [w * 0.05, w * 0.03]))
                }
                soldier(w * 0.15, h * 0.9, h * 0.18, lean: 0.4)
                soldier(w * 0.85, h * 0.9, h * 0.18, lean: -0.4, flip: true)
            case .generic:
                flare(&ctx, CGPoint(x: w * 0.5, y: h * 0.18), r: w * 0.15)
                wire(&ctx, y: ground, w: w, h: h)
            case .tactic:
                // A headquarters dugout at dusk: map table lamp glow and a field telephone line.
                flare(&ctx, CGPoint(x: w * 0.82, y: h * 0.2), r: w * 0.1)
                var line = Path()
                line.move(to: CGPoint(x: 0, y: h * 0.45))
                line.addCurve(to: CGPoint(x: w, y: h * 0.4), control1: CGPoint(x: w * 0.3, y: h * 0.55), control2: CGPoint(x: w * 0.7, y: h * 0.3))
                ctx.stroke(line, with: .color(Self.ink.opacity(0.8)), lineWidth: 1)
                parapet(&ctx, w: w, h: h)
                soldier(w * 0.22, h * 0.86, h * 0.2, lean: 0.1)
            }

            // Sector emphasis: a faint brass glow over the part of the scene this card commands.
            if sectors.count == 1, let s = sectors.first {
                let x: CGFloat = s == .left ? 0 : (s == .centre ? w / 3 : w * 2 / 3)
                ctx.fill(Path(CGRect(x: x, y: 0, width: w / 3, height: h)),
                         with: .linearGradient(Gradient(colors: [Self.brass.opacity(0.16), .clear]),
                                               startPoint: CGPoint(x: 0, y: h), endPoint: CGPoint(x: 0, y: 0)))
            }
            // Vignette.
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(Gradient(colors: [.clear, Color.black.opacity(0.55)]),
                                           center: CGPoint(x: w / 2, y: h / 2), startRadius: min(w, h) * 0.35, endRadius: max(w, h) * 0.75))
        }
    }

    // MARK: Drawing helpers

    private func drawSoldier(_ ctx: inout GraphicsContext, at p: CGPoint, scale s: Double, lean: Double, kneel: Bool, flip: Bool) {
        var g = ctx
        g.translateBy(x: p.x, y: p.y)
        if flip { g.scaleBy(x: -1, y: 1) }
        g.rotate(by: .radians(lean * 0.35))
        let u = s / 10
        var body = Path()
        // Legs
        if kneel {
            body.addRect(CGRect(x: -2.2 * u, y: -3 * u, width: 6 * u, height: 2 * u))
            body.addRect(CGRect(x: 2 * u, y: -3 * u, width: 2 * u, height: 3 * u))
        } else {
            body.move(to: CGPoint(x: -1.6 * u, y: -4 * u)); body.addLine(to: CGPoint(x: -3 * u, y: 0))
            body.addLine(to: CGPoint(x: -1.6 * u, y: 0)); body.addLine(to: CGPoint(x: 0, y: -3 * u))
            body.addLine(to: CGPoint(x: 1.8 * u, y: 0)); body.addLine(to: CGPoint(x: 3.2 * u, y: 0))
            body.addLine(to: CGPoint(x: 1.6 * u, y: -4 * u)); body.closeSubpath()
        }
        let torsoBottom = kneel ? -2.5 * u : -3.8 * u
        body.addRoundedRect(in: CGRect(x: -2 * u, y: torsoBottom - 4.6 * u, width: 4.2 * u, height: 5 * u), cornerSize: CGSize(width: u, height: u))
        body.addEllipse(in: CGRect(x: -1.3 * u, y: torsoBottom - 6.6 * u, width: 2.6 * u, height: 2.6 * u))
        // Helmet brim
        body.addEllipse(in: CGRect(x: -2.4 * u, y: torsoBottom - 7.1 * u, width: 4.8 * u, height: 1.6 * u))
        g.fill(body, with: .color(Self.ink))
        // Rifle and bayonet
        var rifle = Path()
        rifle.move(to: CGPoint(x: -1.5 * u, y: torsoBottom - 1 * u))
        rifle.addLine(to: CGPoint(x: 5.5 * u, y: torsoBottom - 6.5 * u))
        g.stroke(rifle, with: .color(Self.ink), lineWidth: max(1, 0.7 * u))
        var bayonet = Path()
        bayonet.move(to: CGPoint(x: 5.5 * u, y: torsoBottom - 6.5 * u))
        bayonet.addLine(to: CGPoint(x: 7 * u, y: torsoBottom - 7.7 * u))
        g.stroke(bayonet, with: .color(Color(white: 0.75)), lineWidth: max(0.7, 0.35 * u))
    }

    private func flare(_ ctx: inout GraphicsContext, _ c: CGPoint, r: Double) {
        ctx.fill(Path(ellipseIn: CGRect(x: c.x - r, y: c.y - r, width: r * 2, height: r * 2)),
                 with: .radialGradient(Gradient(colors: [Color(red: 1, green: 0.95, blue: 0.8), Color(red: 1, green: 0.8, blue: 0.45).opacity(0.5), .clear]),
                                       center: c, startRadius: 0, endRadius: r))
        var trail = Path()
        trail.move(to: CGPoint(x: c.x, y: c.y))
        trail.addQuadCurve(to: CGPoint(x: c.x - r * 1.2, y: c.y + r * 2.8), control: CGPoint(x: c.x - r * 0.2, y: c.y + r))
        ctx.stroke(trail, with: .color(Color.white.opacity(0.25)), lineWidth: 1)
    }

    private func wire(_ ctx: inout GraphicsContext, y: Double, w: Double, h: Double) {
        var pickets = Path()
        for i in stride(from: 0.06, through: 0.96, by: 0.15) {
            pickets.move(to: CGPoint(x: w * i, y: y + h * 0.05)); pickets.addLine(to: CGPoint(x: w * i + 2, y: y - h * 0.08))
        }
        ctx.stroke(pickets, with: .color(Self.ink), lineWidth: max(1.2, w * 0.01))
        var coil = Path()
        coil.move(to: CGPoint(x: 0, y: y - h * 0.02))
        var x = 0.0
        while x < w {
            coil.addCurve(to: CGPoint(x: x + w * 0.05, y: y - h * 0.02),
                          control1: CGPoint(x: x, y: y - h * 0.08), control2: CGPoint(x: x + w * 0.06, y: y - h * 0.08))
            x += w * 0.035
        }
        ctx.stroke(coil, with: .color(Self.ink.opacity(0.85)), lineWidth: 0.8)
    }

    private func parapet(_ ctx: inout GraphicsContext, w: Double, h: Double) {
        let bagW = w / 7
        for row in 0..<2 {
            for i in 0..<9 {
                let x = Double(i) * bagW - (row == 1 ? bagW / 2 : 0) - bagW * 0.2
                let r = CGRect(x: x, y: h * (0.86 + Double(row) * 0.08), width: bagW * 0.96, height: h * 0.08)
                ctx.fill(Path(roundedRect: r, cornerRadius: h * 0.03),
                         with: .color(Color(red: 0.46 + Double(i % 3) * 0.03, green: 0.40, blue: 0.28)))
                ctx.stroke(Path(roundedRect: r, cornerRadius: h * 0.03), with: .color(Self.ink.opacity(0.6)), lineWidth: 0.7)
            }
        }
    }

    private func binoculars(_ ctx: inout GraphicsContext, center c: CGPoint, w: Double) {
        let r = w * 0.11
        for dx in [-r * 1.05, r * 1.05] {
            let lens = CGRect(x: c.x + dx - r, y: c.y - r * 1.5, width: r * 2, height: r * 2.6)
            ctx.fill(Path(roundedRect: lens, cornerRadius: r * 0.7), with: .color(Self.ink))
            ctx.fill(Path(ellipseIn: CGRect(x: c.x + dx - r * 0.7, y: c.y - r * 1.4, width: r * 1.4, height: r * 0.9)),
                     with: .color(Color(red: 0.45, green: 0.55, blue: 0.6).opacity(0.55)))
        }
        ctx.fill(Path(CGRect(x: c.x - r * 0.4, y: c.y - r * 0.6, width: r * 0.8, height: r * 0.7)), with: .color(Self.ink))
    }

    private func ladder(_ ctx: inout GraphicsContext, base: CGPoint, top: CGPoint, w: Double) {
        let off = w * 0.05
        var rails = Path()
        rails.move(to: CGPoint(x: base.x - off, y: base.y)); rails.addLine(to: CGPoint(x: top.x - off, y: top.y))
        rails.move(to: CGPoint(x: base.x + off, y: base.y)); rails.addLine(to: CGPoint(x: top.x + off, y: top.y))
        for t in stride(from: 0.15, through: 0.9, by: 0.2) {
            let x = base.x + (top.x - base.x) * t, y = base.y + (top.y - base.y) * t
            rails.move(to: CGPoint(x: x - off, y: y)); rails.addLine(to: CGPoint(x: x + off, y: y))
        }
        ctx.stroke(rails, with: .color(Color(red: 0.36, green: 0.25, blue: 0.14)), lineWidth: max(1.5, w * 0.018))
    }

    private func arrows(_ ctx: inout GraphicsContext, from starts: [CGPoint], dy: Double, w: Double) {
        for s in starts {
            var a = Path()
            a.move(to: s)
            a.addLine(to: CGPoint(x: s.x, y: s.y + dy))
            ctx.stroke(a, with: .color(Self.brass.opacity(0.9)), style: StrokeStyle(lineWidth: w * 0.025, lineCap: .round, dash: [w * 0.05, w * 0.03]))
            var head = Path()
            head.move(to: CGPoint(x: s.x - w * 0.045, y: s.y + dy + w * 0.05))
            head.addLine(to: CGPoint(x: s.x, y: s.y + dy))
            head.addLine(to: CGPoint(x: s.x + w * 0.045, y: s.y + dy + w * 0.05))
            ctx.stroke(head, with: .color(Self.brass), style: StrokeStyle(lineWidth: w * 0.025, lineCap: .round, lineJoin: .round))
        }
    }
}

extension CommandEffect {
    /// Symbol shown on Tactic cards.
    var symbol: String {
        switch self {
        case .section: return "flag.fill"
        case .artilleryBombard: return "scope"
        case .bigShow: return "dice.fill"
        case .counterAttack: return "arrow.uturn.backward"
        case .directFromHQ: return "phone.fill"
        case .infantryAssault: return "figure.run"
        case .replacements: return "person.2.fill"
        case .rushAndRotation: return "arrow.left.arrow.right"
        case .stormOfFire: return "flame.fill"
        case .strikeFirst: return "bolt.shield.fill"
        case .whistlesAndBugleCalls: return "megaphone.fill"
        }
    }
}

// MARK: - Card face

/// A command card: title band, illustration, order medallion, sector strip and effect text.
/// If the player has supplied a photo of their own card, that is shown instead.
struct CardFace: View {
    let card: CommandCard
    var highlighted = false

    static let size = CGSize(width: 150, height: 214)
    private static let brass = Color(red: 0.86, green: 0.70, blue: 0.38)
    private static let brassDark = Color(red: 0.50, green: 0.38, blue: 0.18)
    private static let parchment = Color(red: 0.92, green: 0.86, blue: 0.72)

    private var kind: CardArtKind { CardArtKind(card: card) }
    private static let steel = Color(red: 0.62, green: 0.74, blue: 0.84)
    /// Section cards are brass; Tactic cards are steel-blue so the two families never get confused.
    private var accent: Color { card.isTactic ? Self.steel : Self.brass }
    private var orderLabel: String {
        if card.count >= 99 { return "ALL" }
        return card.perSector ? "\(card.count)×\(card.sectors.count)" : "\(card.count)"
    }

    var body: some View {
        Group {
            if let photo = CardArt.shared.image(for: card.definitionID) {
                Image(nsImage: photo).resizable().interpolation(.high).aspectRatio(contentMode: .fill)
            } else {
                drawn
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 10))
        .overlay(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(LinearGradient(colors: highlighted ? [Color.white, accent] : [accent, Self.brassDark],
                                             startPoint: .top, endPoint: .bottom), lineWidth: highlighted ? 2.5 : 1.6)
        )
        .shadow(color: highlighted ? Self.brass.opacity(0.7) : .black.opacity(0.55), radius: highlighted ? 12 : 5, y: 3)
    }

    private var drawn: some View {
        VStack(spacing: 0) {
            Text(card.name.uppercased())
                .font(.system(size: 11.5, weight: .heavy, design: .serif))
                .tracking(0.6)
                .foregroundStyle(Self.parchment)
                .lineLimit(1).minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(LinearGradient(colors: card.isTactic
                                           ? [Color(red: 0.14, green: 0.18, blue: 0.22), Color(red: 0.07, green: 0.09, blue: 0.11)]
                                           : [Color(red: 0.22, green: 0.19, blue: 0.13), Color(red: 0.12, green: 0.10, blue: 0.07)],
                                           startPoint: .top, endPoint: .bottom))
                .overlay(alignment: .bottom) { Rectangle().fill(accent.opacity(0.8)).frame(height: 1) }

            ZStack(alignment: .bottomLeading) {
                CardIllustration(kind: kind, sectors: card.sectors)
                    .frame(height: card.isTactic ? 72 : 90)
                    .clipped()
                    .overlay {
                        if card.isTactic {
                            Image(systemName: card.effect.symbol)
                                .font(.system(size: 30, weight: .bold))
                                .foregroundStyle(Self.parchment.opacity(0.9))
                                .shadow(color: .black, radius: 4)
                        }
                    }
                // Order medallion.
                ZStack {
                    Circle().fill(RadialGradient(colors: [Color(red: 0.30, green: 0.25, blue: 0.15), Color(red: 0.12, green: 0.10, blue: 0.06)],
                                                 center: .center, startRadius: 0, endRadius: 18))
                    Circle().strokeBorder(accent, lineWidth: 1.6)
                    if card.isTactic {
                        Text("T").font(.system(size: 13, weight: .black, design: .serif)).foregroundStyle(Self.parchment)
                    } else {
                        Text(orderLabel).font(.system(size: orderLabel.count > 2 ? 9 : 12, weight: .black, design: .serif))
                            .foregroundStyle(Self.parchment)
                    }
                }
                .frame(width: 32, height: 32)
                .offset(x: 6, y: 14)
            }
            .zIndex(1)

            Group {
                if card.isTactic {
                    Text("TACTIC CARD")
                        .font(.system(size: 7.5, weight: .heavy, design: .serif)).tracking(1.2)
                        .foregroundStyle(Color.black.opacity(0.8))
                        .frame(maxWidth: .infinity).padding(.vertical, 2.5)
                        .background(RoundedRectangle(cornerRadius: 2).fill(Self.steel))
                } else {
                    sectorDiagram
                }
            }
            .padding(.top, 18).padding(.horizontal, 8)

            Text(card.text)
                .font(.system(size: card.isTactic ? 9.5 : 11, weight: .regular, design: .serif))
                .foregroundStyle(Self.parchment.opacity(0.95))
                .multilineTextAlignment(.center)
                .minimumScaleFactor(0.55)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, 8).padding(.vertical, 3)

            HStack {
                Text("COMMAND"); Spacer(); Text(kind.category)
            }
            .font(.system(size: 7, weight: .bold, design: .serif)).tracking(0.8)
            .foregroundStyle(accent.opacity(0.75))
            .padding(.horizontal, 9).padding(.bottom, 6)
        }
        .background(
            LinearGradient(colors: [Color(red: 0.20, green: 0.17, blue: 0.12), Color(red: 0.09, green: 0.08, blue: 0.06)],
                           startPoint: .top, endPoint: .bottom)
        )
    }

    /// A small battlefield: Left, Centre and Right, with the orders this card gives in each.
    private var sectorDiagram: some View {
        let each = card.ordersAll ? "ALL" : "\(card.count)"
        return HStack(spacing: 2) {
            ForEach(Sector.allCases, id: \.self) { s in
                let on = card.sectors.contains(s)
                VStack(spacing: 0) {
                    Text(on ? each : "–").font(.system(size: 10, weight: .black, design: .serif))
                    Text(s.displayName.uppercased()).font(.system(size: 6.5, weight: .bold, design: .serif))
                }
                .foregroundStyle(on ? Color.black.opacity(0.85) : Self.parchment.opacity(0.3))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 2)
                .background(RoundedRectangle(cornerRadius: 2)
                    .fill(on ? AnyShapeStyle(LinearGradient(colors: [Self.brass, Self.brassDark], startPoint: .top, endPoint: .bottom))
                             : AnyShapeStyle(Color.white.opacity(0.06))))
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 3).strokeBorder(Self.brass.opacity(0.45), lineWidth: 0.8))
        .accessibilityLabel(card.sectors.isEmpty ? "No sections"
            : "Orders \(card.ordersAll ? "all units" : "\(card.count)")\(card.perSector ? " in each of" : " in") "
              + card.sectors.map(\.displayName).joined(separator: ", "))
    }
}

// MARK: - Hand

/// The player's hand as a cascade in the side panel. Each card shows its title band; hovering
/// shows the full card large over the map. Resting the pointer on a card (after a
/// short pause) reports it through `hovered` for a large preview. Click brings a card to the
/// front; drag it onto the map to play it, or within the hand to reorder.
struct HandColumn: View {
    let cards: [CommandCard]
    let enabled: Bool
    let selectedID: String?
    let draggingID: String?
    /// Slot where a dragged card would be dropped back into the hand (shows a gold line).
    let insertionIndex: Int?
    let coordinateSpace: String
    @Binding var hovered: CommandCard?
    let onSelect: (CommandCard) -> Void
    let onPlay: (CommandCard) -> Void
    let onDragChanged: (CommandCard, CGPoint) -> Void
    let onDragEnded: (CommandCard, CGPoint) -> Void
    @State private var hoverTask: Task<Void, Never>?
    @FocusState private var focusedID: String?

    static let step: CGFloat = 54

    private var selectedIndex: Int? { cards.firstIndex { $0.id == selectedID } }

    /// Vertical position of card i in the cascade. (The full card is shown over the map on hover,
    /// so the hand stays compact; `selectedIndex` is kept for callers but no longer changes layout.)
    static func y(_ i: Int, selectedIndex: Int?) -> CGFloat {
        CGFloat(i) * step
    }
    private func y(_ i: Int) -> CGFloat { Self.y(i, selectedIndex: selectedIndex) }

    /// The hand slot under a point `localY` pixels from the top of the column.
    static func slot(atLocalY localY: CGFloat, count: Int, selectedIndex: Int?) -> Int {
        guard count > 0 else { return 0 }
        var slot = 0
        for i in 0..<count where y(i, selectedIndex: selectedIndex) <= localY { slot = i }
        // Below the middle of the last card means "after it".
        if localY > y(count - 1, selectedIndex: selectedIndex) + CardFace.size.height / 2 { slot = count }
        return slot
    }

    @State private var dealt = false
    private var shown: Bool { dealt || !GraphicsOptions.interface }

    var body: some View {
        ZStack(alignment: .topLeading) {
            ForEach(Array(cards.enumerated()), id: \.element.id) { i, card in
                let lifted = hovered?.id == card.id
                let selected = selectedID == card.id
                // Order matters: the hit area and gestures are attached to the card first and the
                // offset is applied after, so each card is clickable where it is drawn. (Attaching
                // contentShape/gestures after .offset left every card's target at the top slot.)
                CardFace(card: card, highlighted: selected)
                    .opacity(draggingID == card.id ? 0.3 : 1)
                    .saturation(enabled ? 1 : 0.55)
                    .brightness(enabled ? 0 : -0.08)
                    .contentShape(Rectangle())
                    .onHover { inside in hover(card, inside) }
                    .onTapGesture { onSelect(card) }          // bring to the front of the hand
                    .focusable()
                    .focused($focusedID, equals: card.id)
                    .onKeyPress(.return) { onPlay(card); return .handled }
                    .gesture(
                        // Always draggable: drop in the hand to reorder, on the map to play.
                        DragGesture(minimumDistance: 6, coordinateSpace: .named(coordinateSpace))
                            .onChanged { g in hoverTask?.cancel(); hovered = nil; onDragChanged(card, g.location) }
                            .onEnded { g in onDragEnded(card, g.location) }
                    )
                    .help("Click to bring to the front · drag onto the map to play")
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(card.name). \(card.text)")
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                    .offset(x: selected ? 8 : (lifted ? 4 : 0), y: y(i))
                    // Dealt in from below, one after another; a newly drawn card slides in the same way.
                    .offset(y: shown ? 0 : 260)
                    .opacity(shown ? 1 : 0)
                    .animation(GraphicsOptions.interface ? Animation.spring(response: 0.5, dampingFraction: 0.78).delay(Double(i) * 0.06) : nil, value: dealt)
                    .transition(GraphicsOptions.interface
                                ? AnyTransition.asymmetric(insertion: AnyTransition.move(edge: .bottom).combined(with: .opacity), removal: .opacity)
                                : AnyTransition.identity)
                    .zIndex(Double(i))
            }
            if let slot = insertionIndex, !cards.isEmpty {
                let lineY = slot >= cards.count ? y(cards.count - 1) + CardFace.size.height + 3 : y(slot) - 4
                Capsule()
                    .fill(Color(red: 0.95, green: 0.80, blue: 0.40))
                    .frame(width: CardFace.size.width + 8, height: 4)
                    .shadow(color: Color(red: 0.95, green: 0.8, blue: 0.4).opacity(0.8), radius: 5)
                    .offset(y: lineY)
                    .zIndex(1000)
                    .allowsHitTesting(false)
            }
            if cards.isEmpty {
                RoundedRectangle(cornerRadius: 8).strokeBorder(Color.white.opacity(0.15), style: StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    .frame(width: CardFace.size.width, height: 60)
                    .overlay(Text("Hand hidden").font(.system(size: 10, design: .serif)).foregroundStyle(.secondary))
            }
        }
        .frame(width: CardFace.size.width + 8,
               height: cards.isEmpty ? 60 : y(cards.count - 1) + CardFace.size.height,
               alignment: .topLeading)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: hovered?.id)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: selectedID)
        .animation(.spring(response: 0.25, dampingFraction: 0.85), value: cards.map(\.id))
        .background(GeometryReader { g in
            Color.clear.preference(key: HandFrameKey.self, value: g.frame(in: .named(coordinateSpace)))
        })
        .onAppear { dealt = true }
        .onDisappear { hoverTask?.cancel(); hovered = nil }
        .onChange(of: focusedID) { _, id in
            // Keyboard focus raises a card just as hovering does (Tab between cards, Return to play).
            if let id { hovered = cards.first { $0.id == id } } else if hovered.map({ c in !cards.contains { $0.id == c.id } }) ?? false { hovered = nil }
        }
    }

    /// Hover intent: only preview a card after the pointer rests on it briefly.
    private func hover(_ card: CommandCard, _ inside: Bool) {
        hoverTask?.cancel()
        if inside {
            hoverTask = Task { @MainActor in
                try? await Task.sleep(nanoseconds: 80_000_000)
                if !Task.isCancelled { hovered = card }
            }
        } else if hovered?.id == card.id {
            hovered = nil
        }
    }
}

/// Reports the hand column's frame so drops can be recognised as reorders.
struct HandFrameKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) {
        let n = nextValue()
        if n != .zero { value = n }
    }
}

// MARK: - Dice readout

/// The last roll as a row of small dice in the side panel, coloured by effect.
struct DiceReadout: View {
    let faces: [DieFace]
    let close: Bool

    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(faces.enumerated()), id: \.offset) { _, f in
                VStack(spacing: 2) {
                    ZStack {
                        RoundedRectangle(cornerRadius: 6).fill(Color(red: 0.94, green: 0.90, blue: 0.80))
                        RoundedRectangle(cornerRadius: 6).strokeBorder(glow(f), lineWidth: 2.5)
                        Image(systemName: symbol(f)).font(.system(size: 14, weight: .bold)).foregroundStyle(ink(f))
                    }
                    .frame(width: 30, height: 30)
                    Text(f.symbol).font(.system(size: 8, weight: .semibold, design: .serif)).foregroundStyle(.secondary)
                }
                .help(meaning(f))
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Dice: " + faces.map(\.symbol).joined(separator: ", "))
    }

    private func symbol(_ f: DieFace) -> String {
        switch f {
        case .soldier: return "person.fill"
        case .burst: return "burst.fill"
        case .hq: return "star.fill"
        case .flag: return "flag.fill"
        case .deadly: return "xmark.octagon.fill"
        }
    }
    private func ink(_ f: DieFace) -> Color {
        switch f {
        case .soldier: return Color(red: 0.12, green: 0.11, blue: 0.09)
        case .burst: return Color(red: 0.85, green: 0.38, blue: 0.10)
        case .hq: return Color(red: 0.75, green: 0.58, blue: 0.15)
        case .flag: return Color(red: 0.20, green: 0.32, blue: 0.55)
        case .deadly: return Color(red: 0.72, green: 0.13, blue: 0.10)
        }
    }
    private func hits(_ f: DieFace) -> Bool { f == .soldier || f == .burst || (f == .deadly && close) }
    private func glow(_ f: DieFace) -> Color {
        if hits(f) { return Color(red: 0.9, green: 0.2, blue: 0.15) }
        if f == .flag { return Color(red: 0.95, green: 0.7, blue: 0.2) }
        if f == .hq { return Color(red: 0.9, green: 0.8, blue: 0.4) }
        return .clear
    }
    private func meaning(_ f: DieFace) -> String {
        switch f {
        case .soldier: return "Soldier: a hit (terrain may ignore some)"
        case .burst: return "Burst: a hit"
        case .hq: return "HQ: gain an HQ token"
        case .flag: return "Flag: retreat one hex (terrain may ignore some)"
        case .deadly: return close ? "Deadly: a hit in close combat" : "Deadly: no effect at range"
        }
    }
}
