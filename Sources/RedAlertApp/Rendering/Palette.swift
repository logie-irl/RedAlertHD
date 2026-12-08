import SpriteKit
import SwiftUI
import GameCore

enum Palette {
    /// The year of the battle being drawn (1914–1918). Early in the war the ground is green
    /// farmland; by 1918 it is brown, churned and scarred. Set before the terrain is drawn.
    static var groundYear = 1916

    /// The ground year the players chose for battles without a historical date.
    static var chosenGroundYear: Int {
        let y = UserDefaults.standard.integer(forKey: "ground.year")
        return (1914...1918).contains(y) ? y : 1916
    }

    /// The year of a historical scenario, read from its date or campaign ("Loos 1915"); nil if it has none.
    static func historicalYear(of s: ScenarioDefinition) -> Int? {
        for text in [s.date, s.campaign].compactMap({ $0 }) {
            for y in 1914...1918 where text.contains(String(y)) { return y }
        }
        return nil
    }

    static func groundLabel(_ year: Int) -> String {
        switch year {
        case ...1914: return "1914 · green fields"
        case 1915: return "1915 · trampled pasture"
        case 1916: return "1916 · worn and muddy"
        case 1917: return "1917 · churned mud"
        default: return "1918 · scarred wasteland"
        }
    }

    /// 0 (untouched, 1914) … 1 (devastated, 1918).
    static var groundWear: CGFloat { CGFloat(min(max(groundYear, 1914), 1918) - 1914) / 4 }

    /// Terrain colour for the current ground year.
    static func terrainFill(_ t: Terrain) -> SKColor {
        let base = baseFill(t)
        let wear = groundWear
        let natural: CGFloat
        switch t {
        case .open, .hills, .woods, .wire: natural = 1
        case .road, .sunkenLane, .crater, .mineCrater: natural = 0.5
        default: natural = 0.25      // trenches, buildings and rubble change little
        }
        if wear < 0.5 {
            let green = t == .woods ? SKColor(red: 0.17, green: 0.36, blue: 0.14, alpha: 1)
                                    : SKColor(red: 0.33, green: 0.47, blue: 0.21, alpha: 1)
            return base.blended(withFraction: (0.5 - wear) * 1.5 * natural, of: green) ?? base
        }
        let mud = SKColor(red: 0.27, green: 0.21, blue: 0.14, alpha: 1)
        return base.blended(withFraction: (wear - 0.5) * 0.9 * natural, of: mud) ?? base
    }

    private static func baseFill(_ t: Terrain) -> SKColor {
        switch t {
        case .open: return SKColor(red: 0.42, green: 0.40, blue: 0.27, alpha: 1)
        case .trench, .communicationTrench: return SKColor(red: 0.33, green: 0.27, blue: 0.18, alpha: 1)
        case .wire: return SKColor(red: 0.40, green: 0.37, blue: 0.27, alpha: 1)
        case .crater: return SKColor(red: 0.36, green: 0.32, blue: 0.22, alpha: 1)
        case .woods: return SKColor(red: 0.24, green: 0.31, blue: 0.18, alpha: 1)
        case .hills: return SKColor(red: 0.50, green: 0.47, blue: 0.32, alpha: 1)
        case .building: return SKColor(red: 0.40, green: 0.36, blue: 0.30, alpha: 1)
        case .ruins: return SKColor(red: 0.37, green: 0.34, blue: 0.29, alpha: 1)
        case .bunker: return SKColor(red: 0.35, green: 0.35, blue: 0.31, alpha: 1)
        case .road: return SKColor(red: 0.47, green: 0.43, blue: 0.32, alpha: 1)
        case .mineCrater: return SKColor(red: 0.38, green: 0.31, blue: 0.21, alpha: 1)
        case .sunkenLane: return SKColor(red: 0.36, green: 0.31, blue: 0.21, alpha: 1)
        case .fortifiedBuilding: return SKColor(red: 0.36, green: 0.32, blue: 0.27, alpha: 1)
        case .waterway, .bridge, .footbridge: return SKColor(red: 0.24, green: 0.33, blue: 0.36, alpha: 1)
        case .river: return SKColor(red: 0.17, green: 0.27, blue: 0.33, alpha: 1)
        case .stream: return SKColor(red: 0.30, green: 0.38, blue: 0.34, alpha: 1)
        case .church: return SKColor(red: 0.42, green: 0.39, blue: 0.33, alpha: 1)
        }
    }

    /// The army in each seat for the battle on screen (set by the view model). The engine has two
    /// sides; this only decides how each one is drawn.
    static var nations: [Side: Nation] = [:]
    static func nation(_ s: Side) -> Nation { nations[s] ?? Nation.standard(for: s) }

    static func sideColor(_ s: Side) -> SKColor {
        switch nation(s).parent {
        case .british, .canadian: return SKColor(red: 0.66, green: 0.58, blue: 0.38, alpha: 1)
        case .german: return SKColor(red: 0.50, green: 0.54, blue: 0.55, alpha: 1)
        case .french: return SKColor(red: 0.38, green: 0.52, blue: 0.76, alpha: 1)
        }
    }

    static let panel = Color.black.opacity(0.62)
    static let accent = Color(red: 0.80, green: 0.70, blue: 0.45)
    static let text = Color(red: 0.90, green: 0.87, blue: 0.78)
    static let dim = Color(red: 0.62, green: 0.60, blue: 0.53)
    static let british = Color(red: 0.66, green: 0.58, blue: 0.38)
    static let german = Color(red: 0.55, green: 0.60, blue: 0.62)
    static let french = Color(red: 0.42, green: 0.57, blue: 0.82)
    static func side(_ s: Side) -> Color {
        switch nation(s).parent {
        case .british, .canadian: return british
        case .german: return german
        case .french: return french
        }
    }

    /// Serif, stencil-like military feel without bundling a font.
    /// "Germans at the bottom": the battlefield is drawn turned half a circle. Display only.
    static var boardFlipped: Bool = UserDefaults.standard.bool(forKey: "view.flipped")
    /// Whether a side is drawn along the top edge of the screen (and so faces the viewer).
    static func atTop(_ side: Side) -> Bool { (side == .german) != boardFlipped }

    /// "Save energy" (gear menu and main menu; on unless switched off): the game draws at half
    /// the frame rate. Everything also slows right down while the game is not the front window,
    /// and Low Power Mode on the Mac switches the saving on by itself.
    static let saveEnergyKey = "power.saver"
    static func frameRate(saving: Bool, active: Bool, full: Int = 60) -> Int {
        if !active { return 5 }
        return saving || ProcessInfo.processInfo.isLowPowerModeEnabled ? full / 2 : full
    }

    /// The player's text size: every interface font is multiplied by it (cards and the map keep their own sizes).
    static let textScaleKey = "ui.textScale"
    static let textSizes: [(name: String, scale: Double)] = [("Small", 0.9), ("Standard", 1.0), ("Large", 1.15), ("Extra large", 1.3)]
    static var textScale: CGFloat = {
        let stored = UserDefaults.standard.double(forKey: textScaleKey)
        return stored >= 0.8 && stored <= 1.6 ? CGFloat(stored) : 1
    }()
    static func title(_ size: CGFloat) -> Font { .system(size: size * textScale, weight: .heavy, design: .serif) }
    static func body(_ size: CGFloat) -> Font { .system(size: size * textScale, weight: .regular, design: .serif) }
}
