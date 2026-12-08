import Foundation

// MARK: - Combat card model

/// When a combat card may be played.
public enum CombatTiming: String, Codable, Sendable, CaseIterable {
    // On your own turn
    case withCommand             // committed with your Command card, before orders
    case beforeOwnCloseCombat    // declared with one of your close combats (Hand Grenade)
    case beforeOwnCombat         // declared with one of your combats (Lice)
    case afterOwnCloseCombat     // after one of your close combats succeeds (Battle Fury)
    case afterMovement           // after your units have moved (Wire Cutters)
    case endOfTurn               // when taking HQ at the end of your turn (Improved Logistics)
    // On the opponent's turn (reactions)
    case onEnemyCommand          // when the opponent plays their Command card
    case onEnemyCloseCombatDeclared // after an enemy declares close combat, before it rolls
    case onEnemyMove             // while an enemy unit is moving
    case onEnemyRangedRoll       // after an enemy rolls ranged fire, before results
    case afterEnemyCloseCombat   // after an enemy close combat is resolved
    case afterEnemyRangedCombat  // after an enemy ranged attack is resolved
    case onEnemyArtillery        // after the enemy declares reserve-artillery targeting dice

    public var isReaction: Bool {
        switch self {
        case .onEnemyCommand, .onEnemyCloseCombatDeclared, .onEnemyMove, .onEnemyRangedRoll,
             .afterEnemyCloseCombat, .afterEnemyRangedCombat, .onEnemyArtillery: return true
        default: return false
        }
    }

    public var label: String {
        switch self {
        case .withCommand: return "Play with your Command card"
        case .beforeOwnCloseCombat: return "Play with a close combat"
        case .beforeOwnCombat: return "Play with an attack"
        case .afterOwnCloseCombat: return "After a successful close combat"
        case .afterMovement: return "After movement"
        case .endOfTurn: return "End of turn"
        case .onEnemyCommand: return "Reaction · enemy Command card"
        case .onEnemyCloseCombatDeclared: return "Reaction · enemy declares close combat"
        case .onEnemyMove: return "Reaction · enemy unit moves"
        case .onEnemyRangedRoll: return "Reaction · enemy ranged roll"
        case .afterEnemyCloseCombat: return "Reaction · after enemy close combat"
        case .afterEnemyRangedCombat: return "Reaction · after enemy ranged fire"
        case .onEnemyArtillery: return "Reaction · enemy artillery"
        }
    }
}

/// What a combat card does. One case per title in the base-game Combat deck.
public enum CombatEffect: String, Codable, Sendable, CaseIterable {
    case advanceOverTheTop, battleFury, bodyArmour, boxBarrage, buttAndBayonet
    case espionage, counterIntelligence, gasAttack, handGrenade, holdAtAllCosts
    case improvedLogistics, lice, lostMessenger, machineGunBarrage, mataHari
    case messengerPigeons, mortarBarrage, physician, reposition, returnFire
    case shellShortage, shortSupply, stretcherBearer, surpriseAmbush, tactician
    case threeOnAMatch, trenchFoot, trenchRaid, wireCutters
    // House cards: this game's own additions, in the deck only when the players switch them on.
    case strafingRun

    /// What the player must pick when playing the card.
    public enum Target: Sendable { case none, unit, sector, discardCard, unitAndAmount }

    public var target: Target {
        switch self {
        case .threeOnAMatch, .shortSupply, .stretcherBearer, .trenchRaid, .strafingRun: return .unit
        case .physician: return .unitAndAmount
        case .tactician: return .sector
        case .counterIntelligence: return .discardCard
        default: return .none
        }
    }

    /// Cards that need a unit chosen as their target when played.
    public var targetsUnit: Bool { target == .unit || target == .unitAndAmount }
}

public struct CombatCardDefinition: Codable, Sendable {
    public var id: String
    public var name: String
    public var text: String
    public var hqCost: Int
    public var maxHQCost: Int?          // variable cost (Physician: 1 HQ per figure, up to 3)
    public var copies: Int
    public var timing: CombatTiming
    public var effect: CombatEffect
    public var aliases: [String]?       // other printed titles for the same card
    public var hqCostVerified: Bool?    // false: the HQ cost is a placeholder still to be checked
    public var targetVerified: Bool?    // false: target eligibility is a placeholder still to be checked
}

public struct CombatCard: Codable, Identifiable, Sendable, Equatable {
    public var id: String          // instance id, e.g. "hand_grenade#1"
    public var name: String
    public var text: String
    public var hqCost: Int
    public var maxHQCost: Int?
    public var timing: CombatTiming
    public var effect: CombatEffect
    public var hqCostVerified: Bool

    public init(id: String, name: String, text: String, hqCost: Int, maxHQCost: Int? = nil,
                timing: CombatTiming, effect: CombatEffect, hqCostVerified: Bool = true) {
        self.id = id
        self.name = name
        self.text = text
        self.hqCost = hqCost
        self.maxHQCost = maxHQCost
        self.timing = timing
        self.effect = effect
        self.hqCostVerified = hqCostVerified
    }

    public var definitionID: String { String(id.split(separator: "#").first ?? Substring(id)) }
    /// The HQ cost as printed on the badge ("1–3" for a variable cost, "?" suffix when unverified).
    public var costLabel: String {
        let base = maxHQCost.map { "\(hqCost)–\($0)" } ?? "\(hqCost)"
        return hqCostVerified ? base : base + "?"
    }
}

public enum CombatLibrary {
    /// The base-game Combat deck: 40 cards, 29 titles. Titles are the published card names, used as
    /// identifiers; rules text is our own paraphrase.
    /// Every cost and target was read from the owner's cards (Three on a Match last, 2026-12-01).
    static let json = #"""
    [
     {"id":"advance_over_the_top","name":"Advance Over the Top","text":"After each ordered soldier unit makes its normal move, roll 2 dice: each Soldier lets it move 1 more hex. Whether it may battle depends on its first move only.","hqCost":1,"copies":3,"timing":"withCommand","effect":"advanceOverTheTop"},
     {"id":"battle_fury","name":"Battle Fury","text":"After one of your units wins a close combat (the enemy is wiped out or driven out of its hex), it may gain ground and close combat again with 1 extra die. If that bonus attack also succeeds, it may gain ground and attack a second time.","hqCost":1,"copies":1,"timing":"afterOwnCloseCombat","effect":"battleFury"},
     {"id":"body_armour","name":"Body Armour","text":"After an enemy battlefield unit rolls ranged fire at one of your soldier units: ignore the Soldier hits in that roll.","hqCost":1,"copies":1,"timing":"onEnemyRangedRoll","effect":"bodyArmour"},
     {"id":"box_barrage","name":"Box Barrage","text":"This turn your reserve artillery ignores terrain protection, its Deadly results also hit, and its targets must take every Flag.","hqCost":2,"copies":2,"timing":"withCommand","effect":"boxBarrage"},
     {"id":"butt_and_bayonet","name":"Butt & Bayonet","text":"After an enemy close combat on one of your units: if your unit survived without retreating, it battles back at once with 1 extra die.","hqCost":2,"copies":5,"timing":"afterEnemyCloseCombat","effect":"buttAndBayonet"},
     {"id":"combat_card_espionage","name":"Combat Card Espionage","text":"Before orders: draw up to 3 cards at random from your opponent's Combat hand. Give one back; discard the rest.","hqCost":2,"copies":1,"timing":"withCommand","effect":"espionage","aliases":["Espionage"]},
     {"id":"counter_intelligence","name":"Counter Intelligence","text":"Before orders: take any card from the Combat discard pile into your hand. You may play it this turn as well, at its normal timing and cost.","hqCost":3,"copies":1,"timing":"withCommand","effect":"counterIntelligence"},
     {"id":"gas_attack","name":"Gas Attack","text":"This turn, enemy soldier units you attack with ranged fire must take every Flag rolled against them.","hqCost":3,"copies":1,"timing":"withCommand","effect":"gasAttack"},
     {"id":"hand_grenade","name":"Hand Grenade","text":"Before one of your soldier units rolls for close combat: it rolls 2 extra dice.","hqCost":2,"copies":1,"timing":"beforeOwnCloseCombat","effect":"handGrenade"},
     {"id":"hold_at_all_costs","name":"Hold at All Costs","text":"When your opponent plays their Command card: all your battlefield units may ignore every Flag during that turn.","hqCost":2,"copies":1,"timing":"onEnemyCommand","effect":"holdAtAllCosts"},
     {"id":"improved_logistics","name":"Improved Logistics","text":"At the end of your turn, when you take HQ instead of a card: take 4 HQ tokens instead of 2.","hqCost":0,"copies":1,"timing":"endOfTurn","effect":"improvedLogistics"},
     {"id":"lice","name":"Lice","text":"Before one of your units rolls to attack: the enemy soldier unit it attacks must take every Flag from that attack.","hqCost":3,"copies":1,"timing":"beforeOwnCombat","effect":"lice"},
     {"id":"lost_messenger","name":"Lost Messenger","text":"When your opponent plays a Probe, an Attack or Infantry Assault: they may order only 1 battlefield unit and no reserve artillery. A Combat card they played with it goes back to their hand, HQ refunded.","hqCost":4,"copies":1,"timing":"onEnemyCommand","effect":"lostMessenger"},
     {"id":"machine_gun_barrage","name":"Machine Gun Barrage","text":"Each ordered machine gun may attack twice with 1 extra die, at range or in close combat. Barraging machine guns may not move or gain ground.","hqCost":2,"copies":3,"timing":"withCommand","effect":"machineGunBarrage"},
     {"id":"mata_hari_spy","name":"Mata Hari Spy","text":"Before orders: take 3 cards at random from your opponent's Command hand. Discard two and give one back. They draw an extra card each turn until their hand is full again.","hqCost":2,"copies":1,"timing":"withCommand","effect":"mataHari"},
     {"id":"messenger_pigeons","name":"Messenger Pigeons","text":"With a Recon, Probe or Attack that names one section: also order 1 battlefield unit in each of the other two sections.","hqCost":2,"copies":1,"timing":"withCommand","effect":"messengerPigeons"},
     {"id":"mortar_barrage","name":"Mortar Barrage","text":"Each ordered mortar may make two ranged attacks this turn with 1 extra die.","hqCost":2,"copies":2,"timing":"withCommand","effect":"mortarBarrage"},
     {"id":"physician","name":"Physician","text":"During orders: choose one ordered soldier unit. Pay 1 HQ per figure to return up to 3 lost figures, never beyond its starting strength.","hqCost":1,"maxHQCost":3,"copies":1,"timing":"withCommand","effect":"physician"},
     {"id":"reposition","name":"Reposition","text":"Each ordered machine gun or mortar may move up to 3 hexes without battling, or battle and then move up to 2 hexes.","hqCost":2,"copies":1,"timing":"withCommand","effect":"reposition"},
     {"id":"return_fire","name":"Return Fire","text":"After an enemy unit fires on one of yours: if your unit survived, held its ground and is not next to an enemy, it fires back at once with 2 extra dice.","hqCost":2,"copies":2,"timing":"afterEnemyRangedCombat","effect":"returnFire"},
     {"id":"shell_shortage","name":"Shell Shortage","text":"After the enemy declares their reserve-artillery targeting dice, before they roll: they roll 2 fewer targeting dice this turn.","hqCost":2,"copies":1,"timing":"onEnemyArtillery","effect":"shellShortage"},
     {"id":"short_supply","name":"Short Supply","text":"Before orders: choose any battlefield unit. Its owner moves it to an empty hex on their own baseline in the same section. If it was your own unit, it may not battle this turn.","hqCost":3,"copies":1,"timing":"withCommand","effect":"shortSupply"},
     {"id":"stretcher_bearer","name":"Stretcher Bearer","text":"Before orders: remove any soldier unit that is down to its last figure. An enemy unit removed this way gives no medal.","hqCost":2,"copies":1,"timing":"withCommand","effect":"stretcherBearer"},
     {"id":"surprise_ambush","name":"Surprise Ambush","text":"When an enemy declares close combat on one of your soldier units, before it rolls: your unit battles first with 1 extra die. The attack goes ahead only if the attacker survives and holds its ground.","hqCost":2,"copies":1,"timing":"onEnemyCloseCombatDeclared","effect":"surpriseAmbush"},
     {"id":"tactician","name":"Tactician","text":"With a Probe, Attack or Assault that names a section: before orders, change that section to any section you like. The number of orders stays the same.","hqCost":3,"copies":1,"timing":"withCommand","effect":"tactician"},
     {"id":"three_on_a_match","name":"Three on a Match","text":"Before orders: choose an enemy soldier unit and roll 1 die. A Soldier or a Burst scores 1 hit.","hqCost":1,"copies":1,"timing":"withCommand","effect":"threeOnAMatch"},
     {"id":"trench_foot","name":"Trench Foot","text":"While an enemy soldier unit is moving: send it back to the hex it started from. It may not move or battle this turn.","hqCost":3,"copies":1,"timing":"onEnemyMove","effect":"trenchFoot"},
     {"id":"trench_raid","name":"Trench Raid","text":"Choose one infantry unit to order. It may move up to 4 hexes, ignoring terrain that would stop it, and close combat with 1 extra die. Afterwards it may stay or return to its starting hex if empty.","hqCost":2,"copies":1,"timing":"withCommand","effect":"trenchRaid"},
     {"id":"wire_cutters","name":"Wire Cutters","text":"After movement: your ordered infantry standing in wire remove it and may still battle.","hqCost":1,"copies":1,"timing":"afterMovement","effect":"wireCutters"}
    ]
    """#

    /// House cards: not part of the published game. Added to the Combat deck only when the players
    /// switch "House cards" on before a battle.
    static let houseJSON = #"""
    [
     {"id":"strafing_run","name":"Strafing Run","text":"Before orders: an aircraft attacks any one enemy soldier unit on the battlefield. Roll 4 dice as ranged fire. No line of sight is needed; terrain protects as usual.","hqCost":2,"copies":3,"timing":"withCommand","effect":"strafingRun"}
    ]
    """#

    public static var house: [CombatCardDefinition] {
        guard let data = houseJSON.data(using: .utf8),
              let defs = try? JSONDecoder().decode([CombatCardDefinition].self, from: data) else { return [] }
        return defs
    }

    /// Dice an aircraft rolls on a strafing run.
    public static let strafingDice = 4

    public static var standard: [CombatCardDefinition] {
        guard let data = json.data(using: .utf8),
              let defs = try? JSONDecoder().decode([CombatCardDefinition].self, from: data) else { return [] }
        return defs
    }

    public static func load(from url: URL) throws -> [CombatCardDefinition] {
        let defs = try JSONDecoder().decode([CombatCardDefinition].self, from: Data(contentsOf: url))
        guard !defs.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        return defs
    }

    public static func makeDeck(from defs: [CombatCardDefinition]) -> [CombatCard] {
        defs.flatMap { d in
            (1...max(1, d.copies)).map { n in
                CombatCard(id: "\(d.id)#\(n)", name: d.name, text: d.text, hqCost: d.hqCost, maxHQCost: d.maxHQCost,
                           timing: d.timing, effect: d.effect, hqCostVerified: d.hqCostVerified ?? true)
            }
        }
    }
}

// MARK: - Attack modifiers

/// Modifiers to one attack from cards (or from a reaction).
public struct AttackModifiers: Codable, Sendable, Hashable {
    public var extraDice = 0
    public var extraCloseDice = 0          // only if the attack is a close combat (Hand Grenade)
    public var flagsCannotBeIgnored = false
    public var notes: [String] = []
    public init(extraDice: Int = 0, extraCloseDice: Int = 0, flagsCannotBeIgnored: Bool = false, notes: [String] = []) {
        self.extraDice = extraDice
        self.extraCloseDice = extraCloseDice
        self.flagsCannotBeIgnored = flagsCannotBeIgnored
        self.notes = notes
    }

    public static func forCard(_ e: CombatEffect?) -> AttackModifiers {
        switch e {
        case .handGrenade: return AttackModifiers(extraCloseDice: 2, notes: ["Hand Grenade: +2 dice in close combat."])
        case .lice: return AttackModifiers(flagsCannotBeIgnored: true, notes: ["Lice: the target must take every Flag."])
        default: return AttackModifiers()
        }
    }
}

// MARK: - Reactions, choices and turn state

/// A decision point where the non-active player may answer with a card (or pass).
public struct PendingReaction: Codable, Sendable, Equatable {
    public enum Window: String, Codable, Sendable {
        case commandPlayed        // Hold at All Costs, Lost Messenger
        case closeCombatDeclared  // Surprise Ambush, Strike First (Command card)
        case unitMoved            // Trench Foot
        case rangedRolled         // Body Armour
        case closeCombatResolved  // Butt & Bayonet
        case rangedResolved       // Return Fire
        case artilleryDeclared    // Shell Shortage

        public var prompt: String {
            switch self {
            case .commandPlayed: return "The enemy has played their Command card."
            case .closeCombatDeclared: return "The enemy declares a close combat on your unit."
            case .unitMoved: return "An enemy unit is moving."
            case .rangedRolled: return "The enemy has rolled ranged fire at your unit."
            case .closeCombatResolved: return "Your unit held its ground in close combat."
            case .rangedResolved: return "Your unit held its ground under fire."
            case .artilleryDeclared: return "The enemy reserve artillery is about to fire."
            }
        }
    }
    public var window: Window
    public var side: Side             // the side that may react (never the active side)
    public var attackerID: Int?       // the enemy unit acting (the attacker, or the moving unit)
    public var defenderID: Int?       // the reacting side's unit concerned
    public var options: [String]      // card ids that may be played now (combat or command cards)
    public var deferred: Command?     // the active player's command waiting on this window
    public var fromHex: HexCoord?     // Trench Foot: where the moving unit started

    public init(window: Window, side: Side, attackerID: Int? = nil, defenderID: Int? = nil, options: [String],
                deferred: Command? = nil, fromHex: HexCoord? = nil) {
        self.window = window
        self.side = side
        self.attackerID = attackerID
        self.defenderID = defenderID
        self.options = options
        self.deferred = deferred
        self.fromHex = fromHex
    }

    /// The first card offered (most windows offer a single card).
    public var cardID: String { options.first ?? "" }
}

/// A choice one player must make before play continues.
public struct PendingChoice: Codable, Sendable, Equatable {
    public enum Kind: String, Codable, Sendable {
        case espionage     // choose one sampled enemy Combat card to give back; the rest are discarded
        case mataHari      // choose one sampled enemy Command card to give back; the rest are discarded
        case shortSupply   // the unit's owner chooses a baseline hex for it
    }
    public var kind: Kind
    public var side: Side
    public var cards: [String] = []
    public var unitID: Int? = nil
    public var hexes: [HexCoord] = []
}

/// Choices made when a combat card is played.
public struct CardChoice: Codable, Sendable, Equatable {
    public var unitID: Int? = nil
    public var sector: Sector? = nil
    public var amount: Int? = nil
    public var cardID: String? = nil
    public init(unitID: Int? = nil, sector: Sector? = nil, amount: Int? = nil, cardID: String? = nil) {
        self.unitID = unitID
        self.sector = sector
        self.amount = amount
        self.cardID = cardID
    }
}

/// Replacements: figures rolled, waiting for the player to hand them out.
public struct ReplacementPool: Codable, Sendable, Equatable {
    public var infantry: Int          // Soldier results: infantry units only
    public var any: Int               // Flag and HQ results: any battlefield unit
    public var recovered: [Int] = []  // units that got at least one figure back
}

/// Trench Raid: the raiding unit and its starting hex.
public struct TrenchRaid: Codable, Sendable, Equatable {
    public var unitID: Int
    public var origin: HexCoord
    public var returned = false
}

/// Advance Over the Top: bonus hexes a unit may move straight after its normal move.
public struct ExtraMove: Codable, Sendable, Equatable {
    public var unitID: Int
    public var hexes: Int
}

/// Reserve artillery waiting for the defender's Shell Shortage decision.
public struct PendingArtillery: Codable, Sendable, Equatable {
    public var target: HexCoord
    public var dice: Int
}

/// The player's end-of-turn choice.
public struct EndTurnChoice: Codable, Sendable, Equatable {
    public var takeHQ: Bool                 // false: draw a combat card instead
    public var turnInCardID: String?        // discard a combat card for 1 HQ (only if none played this turn)
    public var logisticsCardID: String?     // Improved Logistics: take 4 HQ instead of 2
    public init(takeHQ: Bool, turnInCardID: String? = nil, logisticsCardID: String? = nil) {
        self.takeHQ = takeHQ
        self.turnInCardID = turnInCardID
        self.logisticsCardID = logisticsCardID
    }
}

/// The Command card a side played on its last turn, as resolved (for Counter Attack).
public struct PlayedCommand: Codable, Sendable, Equatable {
    public var card: CommandCard
    public var options: CardPlayOptions
}
