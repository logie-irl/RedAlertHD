import Foundation

/// Special personnel (French Army Expansion p. 9-11; first printed as a rule update in Tanks p. 17).
/// One extra figure attached to a unit for the whole battle. It is never taken as a loss, but each
/// time its unit loses figures the opponent rolls one die and a Deadly removes it, and its ability with it.
/// Rules are paraphrased; see docs/expansions/french-army-plan.md.
public enum Specialist: String, Codable, CaseIterable, Sendable {
    case bomber, elite, engineer, flamethrower, heavyWeapons, lightMachineGun, marksman, officer, spotter

    public var displayName: String {
        switch self {
        case .bomber: return "Bomber"
        case .elite: return "Elite"
        case .engineer: return "Engineer"
        case .flamethrower: return "Flame-thrower"
        case .heavyWeapons: return "Heavy Weapons Loader"
        case .lightMachineGun: return "Light Machine Gun"
        case .marksman: return "Marksman"
        case .officer: return "Officer"
        case .spotter: return "Spotter"
        }
    }

    /// What the figure gives its unit, for the unit panel and the set-up chooser.
    public var summary: String {
        switch self {
        case .bomber: return "+1 die in close combat; Deadly sides also hit at range 2."
        case .elite: return "May move 2 hexes and still battle."
        case .engineer: return "Infantry: clears wire on entering it and may still battle; may fortify its own or an adjacent hex for 2 HQ instead of moving and battling. Tank: 1 more recovery die."
        case .flamethrower: return "Its close-combat target may not ignore Flags."
        case .heavyWeapons: return "Machine gun: 4 dice at range 2-3. Mortar: 3 dice at range 2-3."
        case .lightMachineGun: return "Rolls 4 dice in close combat and 3 at range 2; may cross fire with machine guns."
        case .marksman: return "+1 die in ranged combat if the unit has not moved."
        case .officer: return "Moves 1 and battles, or 3 without battling; after a successful close combat may gain ground and close-combat again."
        case .spotter: return "Mortar: a hit at range marks the target, and mortars then roll 1 more die at it with Deadly sides hitting. Infantry (Forward Observer): the reserve artillery's first targeting die is free against an enemy unit it can see within 5 hexes."
        }
    }

    /// The kinds of unit the figure may join.
    public var hosts: [UnitKind] {
        switch self {
        case .heavyWeapons: return [.machineGun, .mortar]
        case .spotter: return [.mortar, .infantry]
        case .engineer: return [.infantry, .tank]
        default: return [.infantry]
        }
    }

    public func canJoin(_ kind: UnitKind) -> Bool { hosts.contains(kind) }

    /// Abilities the engine applies today. The others can be placed but do nothing yet.
    public var implemented: Bool { true }

    /// Figures each army owns (French p. 9). The British have no flame-thrower.
    public static func available(to nation: Nation) -> [Specialist] {
        nation.parent == .british ? allCases.filter { $0 != .flamethrower } : allCases
    }

    /// Dice by range when the figure changes its unit's table (nil = the unit's own table).
    func dice(for kind: UnitKind, range: Int) -> Int? {
        switch (self, kind) {
        case (.lightMachineGun, .infantry):
            return [4, 3, 1, 1][min(max(range, 1), 4) - 1]
        case (.heavyWeapons, .machineGun) where range == 2 || range == 3:
            return 4
        case (.heavyWeapons, .mortar) where range == 2 || range == 3:
            return 3
        default:
            return nil
        }
    }
}

/// Which army sits in a seat. The engine has two sides (`Side.british` plays from the bottom of
/// the board, `Side.german` from the top); the nation only decides how that side looks and sounds
/// and which special personnel it owns.
public enum Nation: String, Codable, CaseIterable, Sendable {
    case british, german, french
    /// The Canadian Corps: the British army in every rule, with its own flag and names.
    case canadian

    /// The army whose rules, uniforms and equipment this one shares.
    public var parent: Nation { self == .canadian ? .british : self }

    public var displayName: String {
        switch self {
        case .british: return "British Army"
        case .german: return "Imperial German Army"
        case .french: return "French Army"
        case .canadian: return "Canadian Corps"
        }
    }

    /// "British", "German", "French".
    public var adjective: String {
        switch self {
        case .british: return "British"
        case .german: return "German"
        case .french: return "French"
        case .canadian: return "Canadian"
        }
    }

    public var shortCode: String {
        switch self {
        case .british: return "Br"
        case .german: return "Ge"
        case .french: return "Fr"
        case .canadian: return "Ca"
        }
    }

    public static func standard(for side: Side) -> Nation { side == .british ? .british : .german }
}

public extension BattleUnit {
    /// Machine Gun Cross Fire: machine gun units, and infantry carrying a Light Machine Gun.
    var canCrossFire: Bool { kind.canCrossFire || specialist == .lightMachineGun }
}
