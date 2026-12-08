import Foundation

// MARK: - Command cards

/// What a Command card does when it is played. Section cards order units by section; each
/// Tactic card has its own effect.
public enum CommandEffect: String, Codable, CaseIterable, Sendable {
    case section
    case artilleryBombard, bigShow, counterAttack, directFromHQ, infantryAssault
    case replacements, rushAndRotation, stormOfFire, strikeFirst, whistlesAndBugleCalls
}

/// The family of a Section card (several cards share a family, e.g. Probe Left/Centre/Right).
public enum SectionFamily: String, Codable, CaseIterable, Sendable {
    case recon, probe, attack, assault, reconInForce, forward, outFlanked

    /// Guess the family from a card id such as "probe_left" (used for user decks and tests).
    public static func infer(fromID id: String) -> SectionFamily? {
        switch true {
        case id == "recon_in_force": return .reconInForce
        case id.hasPrefix("recon"): return .recon
        case id.hasPrefix("probe"): return .probe
        case id.hasPrefix("attack"): return .attack
        case id.hasPrefix("assault"): return .assault
        case id == "forward": return .forward
        case id == "out_flanked": return .outFlanked
        default: return nil
        }
    }
}

/// Reserve Artillery Bombard: which of its two modes the player chose.
public enum BombardMode: String, Codable, Sendable, Equatable {
    case artilleryTwice      // the reserve artillery attacks twice, paying HQ for one attack
    case orderOneUnit        // order any one unit instead
}

/// Choices made when a Command card is played (only some cards need them).
public struct CardPlayOptions: Codable, Sendable, Equatable {
    public var sector: Sector? = nil          // Infantry Assault: the section ordered
    public var bombardMode: BombardMode? = nil
    public init(sector: Sector? = nil, bombardMode: BombardMode? = nil) {
        self.sector = sector
        self.bombardMode = bombardMode
    }
}

/// One title in the Command deck. `copies` physical cards are made from it.
public struct CardDefinition: Codable, Sendable {
    public var id: String
    public var name: String
    public var text: String
    public var effect: CommandEffect
    public var family: SectionFamily?
    public var sectors: [Sector]
    public var count: Int                 // units ordered (99 = all); per section when `perSector`
    public var copies: Int
    public var perSector: Bool
    public var battlefieldOnly: Bool      // cannot order the reserve artillery

    public init(id: String, name: String, text: String, effect: CommandEffect = .section, family: SectionFamily? = nil,
                sectors: [Sector] = [], count: Int = 0, copies: Int = 1, perSector: Bool = false,
                battlefieldOnly: Bool? = nil) {
        self.id = id
        self.name = name
        self.text = text
        self.effect = effect
        let fam = family ?? (effect == .section ? SectionFamily.infer(fromID: id) : nil)
        self.family = fam
        self.sectors = sectors
        self.count = count
        self.copies = copies
        self.perSector = perSector
        self.battlefieldOnly = battlefieldOnly ?? (effect == .section && (count >= 99 || fam == .forward || fam == .assault))
    }

    enum CodingKeys: String, CodingKey { case id, name, text, effect, family, sectors, count, copies, perSector, battlefieldOnly }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(String.self, forKey: .id),
                  name: try c.decode(String.self, forKey: .name),
                  text: try c.decodeIfPresent(String.self, forKey: .text) ?? "",
                  effect: try c.decodeIfPresent(CommandEffect.self, forKey: .effect) ?? .section,
                  family: try c.decodeIfPresent(SectionFamily.self, forKey: .family),
                  sectors: try c.decodeIfPresent([Sector].self, forKey: .sectors) ?? [],
                  count: try c.decodeIfPresent(Int.self, forKey: .count) ?? 0,
                  copies: try c.decodeIfPresent(Int.self, forKey: .copies) ?? 1,
                  perSector: try c.decodeIfPresent(Bool.self, forKey: .perSector) ?? false,
                  battlefieldOnly: try c.decodeIfPresent(Bool.self, forKey: .battlefieldOnly))
    }
}

/// One physical Command card.
public struct CommandCard: Codable, Identifiable, Sendable, Equatable {
    public var id: String          // unique instance id, e.g. "probe_left#1"
    public var name: String
    public var text: String
    public var effect: CommandEffect
    public var family: SectionFamily?
    public var sectors: [Sector]
    public var count: Int
    public var perSector: Bool
    public var battlefieldOnly: Bool

    public init(id: String, name: String, text: String, effect: CommandEffect = .section, family: SectionFamily? = nil,
                sectors: [Sector] = [], count: Int = 0, perSector: Bool = false, battlefieldOnly: Bool = false) {
        self.id = id
        self.name = name
        self.text = text
        self.effect = effect
        self.family = family
        self.sectors = sectors
        self.count = count
        self.perSector = perSector
        self.battlefieldOnly = battlefieldOnly
    }

    /// The card definition id this copy came from (used to look up card art).
    public var definitionID: String { String(id.split(separator: "#").first ?? Substring(id)) }
    public var isTactic: Bool { effect != .section }
    public var ordersAll: Bool { count >= 99 }
    /// Maximum units a Section card orders in total.
    public var totalOrders: Int { perSector ? count * sectors.count : count }
    /// A Recon Left/Centre/Right card (draw two, keep one at the end of the turn).
    public var isRecon: Bool { family == .recon }
    /// Names exactly one section (Recon, Probe, Attack, Assault).
    public var isSingleSection: Bool { effect == .section && sectors.count == 1 && !perSector }

    /// The same card seen from the opponent's side of the table (Counter Attack): Left and Right swap.
    public var mirrored: CommandCard {
        var c = self
        c.sectors = sectors.map(\.mirrored)
        if sectors.count == 1, let s = sectors.first, s != .centre {
            let from = s == .left ? "Left" : "Right", to = s == .left ? "Right" : "Left"
            c.name = name.replacingOccurrences(of: from, with: to)
            c.text = text.replacingOccurrences(of: from, with: to)
        }
        return c
    }
}

public enum CardLibrary {
    /// The base-game Command deck: 58 cards, 25 titles (40 Section cards, 18 Tactic cards).
    /// Titles are the published card names, used as identifiers. Rules text is our own paraphrase.
    static let json = #"""
    [
     {"id":"recon_left","name":"Recon Left","text":"Order 1 unit in your Left section. At the end of your turn draw two Command cards and keep one.","sectors":["left"],"count":1,"copies":2},
     {"id":"recon_centre","name":"Recon Centre","text":"Order 1 unit in your Centre section. At the end of your turn draw two Command cards and keep one.","sectors":["centre"],"count":1,"copies":2},
     {"id":"recon_right","name":"Recon Right","text":"Order 1 unit in your Right section. At the end of your turn draw two Command cards and keep one.","sectors":["right"],"count":1,"copies":2},
     {"id":"probe_left","name":"Probe Left","text":"Order 2 units in your Left section.","sectors":["left"],"count":2,"copies":3},
     {"id":"probe_centre","name":"Probe Centre","text":"Order 2 units in your Centre section.","sectors":["centre"],"count":2,"copies":4},
     {"id":"probe_right","name":"Probe Right","text":"Order 2 units in your Right section.","sectors":["right"],"count":2,"copies":3},
     {"id":"attack_left","name":"Attack Left","text":"Order 3 units in your Left section.","sectors":["left"],"count":3,"copies":3},
     {"id":"attack_centre","name":"Attack Centre","text":"Order 3 units in your Centre section.","sectors":["centre"],"count":3,"copies":4},
     {"id":"attack_right","name":"Attack Right","text":"Order 3 units in your Right section.","sectors":["right"],"count":3,"copies":3},
     {"id":"assault_left","name":"Assault Left","text":"Order every battlefield unit in your Left section.","sectors":["left"],"count":99,"copies":2,"battlefieldOnly":true},
     {"id":"assault_centre","name":"Assault Centre","text":"Order every battlefield unit in your Centre section.","sectors":["centre"],"count":99,"copies":2,"battlefieldOnly":true},
     {"id":"assault_right","name":"Assault Right","text":"Order every battlefield unit in your Right section.","sectors":["right"],"count":99,"copies":2,"battlefieldOnly":true},
     {"id":"recon_in_force","name":"Recon in Force","text":"Order 1 unit in each section: Left, Centre and Right.","sectors":["left","centre","right"],"count":1,"copies":4,"perSector":true},
     {"id":"forward","name":"Forward","text":"Order 2 battlefield units in each section: Left, Centre and Right.","sectors":["left","centre","right"],"count":2,"copies":2,"perSector":true,"battlefieldOnly":true},
     {"id":"out_flanked","name":"Out Flanked","text":"Order 2 units in your Left section and 2 units in your Right section.","sectors":["left","right"],"count":2,"copies":2,"perSector":true},

     {"id":"artillery_bombard","name":"Artillery Bombard","text":"Either your reserve artillery attacks twice and you pay HQ for only one of the attacks, or order any 1 unit.","effect":"artilleryBombard","copies":2},
     {"id":"big_show","name":"Big Show","text":"Roll 1 die per Command card in your hand, this one included. Soldier: order 1 infantry. Deadly: order 1 machine gun or mortar. Flag: order any 1 battlefield unit. HQ: gain 1 HQ token. Ordered units roll +1 die this turn. Then shuffle both decks with their discards.","effect":"bigShow","copies":1},
     {"id":"counter_attack","name":"Counter Attack","text":"Play the Command card your opponent played on their last turn, as your own. Their Left becomes your Right, their Right your Left; Centre stays Centre.","effect":"counterAttack","copies":2},
     {"id":"direct_from_hq","name":"Direct From HQ","text":"Pay 1 HQ token for each battlefield unit you order, anywhere on the battlefield. Your dice earn no HQ tokens this turn.","effect":"directFromHQ","copies":3},
     {"id":"infantry_assault","name":"Infantry Assault","text":"Choose a section and order all your infantry there. Each may move 2 hexes and battle, or 3 hexes without battling. With no infantry on the battlefield, order any 1 unit instead.","effect":"infantryAssault","copies":3},
     {"id":"replacements","name":"Replacements","text":"Roll 1 die per Command card in your hand, this one included. Soldier: 1 figure back to an infantry unit. Flag or HQ: 1 figure back to any battlefield unit. No unit beyond its starting strength. Units that recover a figure may be ordered.","effect":"replacements","copies":1},
     {"id":"rush_and_rotation","name":"Rush & Rotation","text":"Order up to 4 infantry, machine-gun or mortar units. Each may move up to 6 hexes, through friendly units and any passable terrain, ending next to a friendly unit. They may not battle.","effect":"rushAndRotation","copies":1},
     {"id":"storm_of_fire","name":"Storm of Fire","text":"Order up to 4 battlefield units that are not next to an enemy. They stay where they are and fire with 1 extra die.","effect":"stormOfFire","copies":3},
     {"id":"strike_first","name":"Strike First","text":"Play when the enemy declares a close combat on one of your units, before they roll: your unit battles first. The attack goes ahead only if the attacker survives and holds its ground. Draw your replacement first at the end of that turn.","effect":"strikeFirst","copies":1},
     {"id":"whistles_and_bugle_calls","name":"Whistles & Bugle Calls","text":"Order one connected group of your battlefield units: every unit touches another unit of the group.","effect":"whistlesAndBugleCalls","copies":1}
    ]
    """#

    public static var standard: [CardDefinition] {
        guard let data = json.data(using: .utf8),
              let defs = try? JSONDecoder().decode([CardDefinition].self, from: data) else { return [] }
        return defs
    }

    /// Load a user-supplied deck (e.g. one matching the user's own physical cards).
    public static func load(from url: URL) throws -> [CardDefinition] {
        let defs = try JSONDecoder().decode([CardDefinition].self, from: Data(contentsOf: url))
        guard !defs.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return defs
    }

    /// One instance per physical copy, with a unique id ("probe_left#1", "probe_left#2", …).
    public static func makeDeck(from defs: [CardDefinition]) -> [CommandCard] {
        defs.flatMap { d in
            (1...max(1, d.copies)).map { n in
                CommandCard(id: "\(d.id)#\(n)", name: d.name, text: d.text, effect: d.effect, family: d.family,
                            sectors: d.sectors, count: d.count, perSector: d.perSector, battlefieldOnly: d.battlefieldOnly)
            }
        }
    }
}
