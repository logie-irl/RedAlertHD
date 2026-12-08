import SpriteKit

/// Time of day and weather over the battlefield (GraphicsOptions.lighting). Chosen from the
/// battle's name and year so a battle always looks the same; purely decorative.
enum Atmosphere {
    enum TimeOfDay { case dawn, day, overcast, dusk }
    enum Weather { case clear, rain, mist }

    static func hash(_ s: String) -> UInt64 {
        var h: UInt64 = 5381
        for u in s.unicodeScalars { h = (h &* 33) ^ UInt64(u.value) }
        return h
    }

    static func timeOfDay(seed: String) -> TimeOfDay {
        switch hash(seed) % 4 {
        case 0: return .day
        case 1: return .dawn
        case 2: return .overcast
        default: return .dusk
        }
    }

    /// Mud years are wetter.
    static func weather(seed: String, year: Int) -> Weather {
        switch (hash(seed) / 4) % 5 {
        case 0: return .rain
        case 1: return .mist
        case 2: return year >= 1917 ? .rain : .clear
        default: return .clear
        }
    }

    static func label(seed: String, year: Int) -> String {
        let t: String
        switch timeOfDay(seed: seed) {
        case .dawn: t = "dawn"
        case .day: t = "midday"
        case .overcast: t = "overcast"
        case .dusk: t = "dusk"
        }
        switch weather(seed: seed, year: year) {
        case .clear: return t
        case .rain: return "\(t), rain"
        case .mist: return "\(t), mist"
        }
    }

    /// A screen-space overlay to hang on the camera.
    static func build(seed: String, year: Int) -> SKNode {
        let root = SKNode()
        root.zPosition = 500

        let tint: SKColor
        switch timeOfDay(seed: seed) {
        case .dawn: tint = SKColor(red: 1.0, green: 0.72, blue: 0.50, alpha: 0.10)
        case .day: tint = SKColor(red: 1.0, green: 0.97, blue: 0.86, alpha: 0.04)
        case .overcast: tint = SKColor(red: 0.42, green: 0.48, blue: 0.56, alpha: 0.13)
        case .dusk: tint = SKColor(red: 0.30, green: 0.22, blue: 0.42, alpha: 0.16)
        }
        let wash = SKSpriteNode(color: tint, size: CGSize(width: 9000, height: 9000))
        root.addChild(wash)

        switch weather(seed: seed, year: year) {
        case .clear:
            break
        case .rain:
            let grey = SKSpriteNode(color: SKColor(red: 0.30, green: 0.34, blue: 0.40, alpha: 0.08), size: wash.size)
            root.addChild(grey)
            for i in 0..<110 {
                let streak = SKSpriteNode(color: SKColor(white: 0.88, alpha: 0.20), size: CGSize(width: 1.1, height: CGFloat.random(in: 14...26)))
                streak.zRotation = -0.13
                streak.position = CGPoint(x: CGFloat.random(in: -1500...1500), y: CGFloat.random(in: -500...1400))
                let t = Double.random(in: 0.55...0.8)
                let fall = SKAction.sequence([.moveBy(x: -110, y: -900, duration: t), .moveBy(x: 110, y: 900, duration: 0)])
                streak.run(.sequence([.wait(forDuration: Double(i % 20) * 0.04), .repeatForever(fall)]))
                root.addChild(streak)
            }
        case .mist:
            for i in 0..<7 {
                let bank = SoftTextures.sprite(SoftTextures.puff, color: SKColor(white: 0.92, alpha: 1), diameter: CGFloat.random(in: 620...900), alpha: 0.085)
                bank.yScale = 0.45
                bank.position = CGPoint(x: CGFloat(i - 3) * 380 + CGFloat.random(in: -80...80), y: CGFloat.random(in: -420...420))
                let d = Double.random(in: 22...34)
                let drift = SKAction.sequence([.moveBy(x: 260, y: 0, duration: d), .moveBy(x: -260, y: 0, duration: d)])
                drift.timingMode = .easeInEaseOut
                bank.run(.repeatForever(drift))
                root.addChild(bank)
            }
        }
        return root
    }
}
