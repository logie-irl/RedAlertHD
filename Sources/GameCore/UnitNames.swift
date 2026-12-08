import Foundation

/// Gives every unit its own name, drawn from divisions that really served on the Western Front.
/// The division names are historical; which company is which on the board is the game's own invention.
public enum UnitNames {
    public static let britishDivisions = [
        "Guards Division", "1st Division", "2nd Division", "7th Division", "9th (Scottish) Division",
        "10th (Irish) Division", "12th (Eastern) Division", "14th (Light) Division", "15th (Scottish) Division",
        "16th (Irish) Division", "18th (Eastern) Division", "29th Division", "36th (Ulster) Division",
        "38th (Welsh) Division", "46th (North Midland) Division", "47th (London) Division",
        "51st (Highland) Division", "56th (London) Division", "63rd (Royal Naval) Division",
    ]

    public static let germanDivisions = [
        "1. Garde-Infanterie-Division", "2. Garde-Infanterie-Division", "3. Garde-Infanterie-Division",
        "4. Garde-Infanterie-Division", "5. Infanterie-Division", "6. Infanterie-Division", "12. Infanterie-Division",
        "26. Reserve-Division", "27. Infanterie-Division", "28. Reserve-Division", "52. Infanterie-Division",
        "111. Infanterie-Division", "117. Infanterie-Division", "185. Infanterie-Division",
        "1. Bayerische Infanterie-Division", "6. Bayerische Reserve-Division", "10. Bayerische Infanterie-Division",
        "18. Reserve-Division",
    ]

    /// Units of one division on the board at most; a larger force draws on another division.
    static let unitsPerDivision = 6

    /// Name every unit that has no name yet. Uses its own generator, seeded from the battle's seed,
    /// so the names are the same every time a battle is replayed and no dice are disturbed.
    public static let frenchDivisions = [
        "5e Division d'Infanterie", "6e Division d'Infanterie", "14e Division d'Infanterie", "20e Division d'Infanterie",
        "37e Division d'Infanterie", "38e Division d'Infanterie", "39e Division d'Infanterie", "51e Division d'Infanterie",
        "72e Division d'Infanterie", "74e Division d'Infanterie", "133e Division d'Infanterie", "153e Division d'Infanterie",
        "Division Marocaine",
    ]

    /// The four divisions of the Canadian Corps, which fought side by side at Vimy.
    public static let canadianDivisions = [
        "1st Canadian Division", "2nd Canadian Division", "3rd Canadian Division", "4th Canadian Division",
    ]

    public static func divisions(of nation: Nation) -> [String] {
        switch nation {
        case .british: return britishDivisions
        case .german: return germanDivisions
        case .french: return frenchDivisions
        case .canadian: return canadianDivisions
        }
    }

    public static func assign(to units: inout [BattleUnit], seed: UInt64, nations: [String: Nation]? = nil) {
        var rng = SeededRNG(seed: seed ^ 0x5EED_0F_4A_11_ED)
        for side in Side.allCases {
            let nation = nations?[side.rawValue] ?? Nation.standard(for: side)
            var pool = divisions(of: nation)
            // Fisher-Yates shuffle with the private generator.
            for i in stride(from: pool.count - 1, to: 0, by: -1) {
                pool.swapAt(i, Int(rng.next() % UInt64(i + 1)))
            }
            var count: [String: Int] = [:]      // "division|kind" -> how many named so far
            var slot = 0
            for i in units.indices where units[i].side == side && units[i].title == nil {
                if let tank = units[i].tank {
                    // Tanks belonged to their own corps, not to an infantry division.
                    let key = "tanks|" + side.rawValue
                    let n = count[key, default: 0]
                    count[key] = n + 1
                    switch nation.parent {
                    case .canadian, .british: units[i].title = "\(tank.model.spec.name) No. \(n + 1), Tank Corps"
                    case .german: units[i].title = "\(tank.model.spec.name) Nr. \(n + 1), Sturm-Panzerkraftwagen-Abteilung"
                    case .french: units[i].title = "\(tank.model.spec.name) No \(n + 1), Artillerie Spéciale"
                    }
                    continue
                }
                let division = pool[(slot / unitsPerDivision) % pool.count]
                slot += 1
                let key = division + "|" + units[i].kind.rawValue
                let n = count[key, default: 0]
                count[key] = n + 1
                units[i].title = title(nation: nation, kind: units[i].kind, number: n) + ", " + division
            }
        }
    }

    /// The sub-unit part of a name: company letters for the British, numbered Kompanien and compagnies for the others.
    static func title(nation: Nation, kind: UnitKind, number n: Int) -> String {
        switch (nation.parent, kind) {
        case (.canadian, _):
            return "Unit \(n + 1)"      // never reached: Canadians are named as British units
        case (.british, .infantry):
            let letters = ["A", "B", "C", "D", "E", "F", "G", "H"]
            return n < letters.count ? "\(letters[n]) Company" : "No. \(n + 1) Company"
        case (.british, .machineGun):
            return n == 0 ? "Machine Gun Company" : "No. \(n + 1) Machine Gun Section"
        case (.british, .mortar):
            return n == 0 ? "Trench Mortar Battery" : "No. \(n + 1) Trench Mortar Battery"
        case (.german, .infantry):
            return "\(n + 1). Kompanie"
        case (.german, .machineGun):
            return n == 0 ? "MG-Kompanie" : "\(n + 1). MG-Kompanie"
        case (.german, .mortar):
            return n == 0 ? "Minenwerfer-Kompanie" : "\(n + 1). Minenwerfer-Kompanie"
        case (.french, .infantry):
            return n == 0 ? "1re Compagnie" : "\(n + 1)e Compagnie"
        case (.french, .machineGun):
            return n == 0 ? "Compagnie de mitrailleuses" : "\(n + 1)e Compagnie de mitrailleuses"
        case (.french, .mortar):
            return n == 0 ? "Batterie de mortiers de tranchée" : "\(n + 1)e Batterie de mortiers de tranchée"
        case (.british, .fieldArtillery):
            return n == 0 ? "Field Battery, Royal Field Artillery" : "No. \(n + 1) Field Battery"
        case (.german, .fieldArtillery):
            return "\(n + 1). Batterie, Feldartillerie"
        case (.french, .fieldArtillery):
            return n == 0 ? "1re Batterie de 75" : "\(n + 1)e Batterie de 75"
        case (.british, .tank):
            return "Tank No. \(n + 1)"
        case (.german, .tank):
            return "Panzer Nr. \(n + 1)"
        case (.french, .tank):
            return "Char No \(n + 1)"
        }
    }
}

/// A unit wiped out during the battle, kept for the roll of honour.
public struct FallenUnit: Codable, Sendable, Equatable, Identifiable {
    public let id: Int
    public let side: Side
    public let kind: UnitKind
    public let name: String
    public let turn: Int
    public let position: HexCoord
}
