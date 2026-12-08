import Foundation

public enum Phase: String, Codable, Sendable {
    case playCard   // 1. play a Command Card
    case act        // 2-4. order, move and resolve combat (interleaved per unit)
    case setup      // scenario set-up choices (e.g. placing Bombers) before the first turn
}

public struct MatchRules: Codable, Sendable {
    public var handSize: Int
    public var handSizes: [Side: Int] = [:]          // per side, from the scenario's starting assets
    public var medalsToWin: Int
    public var firstSide: Side
    public var combatHandLimit: Int = 5

    public func handLimit(for side: Side) -> Int { handSizes[side] ?? handSize }
}

/// The complete, authoritative, serialisable game state.
public struct GameState: Codable, Sendable {
    public var scenarioName: String
    public var map: BattleMap
    public var units: [BattleUnit]
    public var rules: MatchRules
    public var activeSide: Side
    public var turn: Int
    public var phase: Phase
    public var hands: [Side: [CommandCard]]
    public var decks: [Side: [CommandCard]]
    public var discards: [Side: [CommandCard]]
    public var activeCard: CommandCard?
    public var ordered: Set<Int>
    public var orderEntries: [OrderEntry] = []     // orders issued this turn (units, and the artillery at its target)
    public var orderPlan = OrderPlan()             // what the Command card in play may order
    public var moved: [Int: Int]          // unit id -> hexes moved this turn
    public var attacked: Set<Int>
    public var pendingAdvance: PendingAdvance? = nil
    public var battleFury: Set<Int> = []    // units entitled to one bonus close combat
    public var medals: [Side: Int]
    public var objectives: [MedalObjective] = []
    public var objectiveHolders: [Int: Side] = [:]   // objective index -> side currently credited
    /// Units counted for each per-unit objective (optional so older saves load).
    public var objectiveCounts: [Int: Int]? = nil
    public var hq: [Side: Int]
    // Combat cards: one shared deck and discard pile; each side keeps a hidden hand.
    public var combatHands: [Side: [CombatCard]] = [:]
    public var combatDeck: [CombatCard] = []
    public var combatDiscard: [CombatCard] = []
    public var combatPlayedOnOwnTurn = false     // the active side has played its one card this turn
    public var combatPlayedOnEnemyTurn = false   // the other side has played its one reaction this turn
    public var effects: Set<CombatEffect> = []   // card effects active for the rest of this turn
    public var attackCount: [Int: Int] = [:]     // attacks made this turn (barrages allow two)
    public var pendingReaction: PendingReaction? = nil
    // Scenario rules, reserve artillery and set-up.
    public var scenarioRules = ScenarioRules()
    public var artilleryFired = false              // the reserve artillery fired this turn (battle phase has begun)
    public var pendingReconDraw: [CommandCard] = []    // Recon: two cards drawn, the player keeps one
    public var pendingBombers: [BomberPlacement] = [] // set-up: Bombers still to be placed, in order
    public var exitedUnits: [Int] = []             // units that broke through off the enemy baseline
    public var commandDeck: [CommandCard] = []      // one command deck shared by both players
    public var commandDiscard: [CommandCard] = []
    // Card play this turn.
    public var lastPlays: [Side: PlayedCommand] = [:]   // each side's last Command card as resolved (Counter Attack)
    public var commandWindowDone = false            // the defender has had the chance to answer the Command card
    public var holdAtAllCosts: Side? = nil          // this side's units ignore every Flag for the turn
    public var shellShortage = false                // the active side rolls 2 fewer targeting dice this turn
    public var artilleryShots = 0                   // reserve-artillery attacks made this turn
    public var artilleryDicePaid = 0                // targeting dice paid for so far (Artillery Bombard pays once)
    public var pendingArtillery: PendingArtillery? = nil
    public var attackInProgress: AttackInProgress? = nil
    public var pendingChoice: PendingChoice? = nil
    public var pendingReplacements: ReplacementPool? = nil
    public var pendingExtraMove: ExtraMove? = nil   // Advance Over the Top
    public var trenchRaid: TrenchRaid? = nil
    public var repositioned: Set<Int> = []          // Reposition: units that made their move after battling
    /// Units wiped out so far, in order, for the roll of honour (optional so older saves load).
    public var fallen: [FallenUnit]? = nil
    /// Tanks Expansion: tanks entitled to their one bonus combat after taking ground (optional so older saves load).
    public var tankBonus: Set<Int>? = nil
    /// Units whose bonus close combat comes from their Officer, not from a Battle Fury card.
    public var officerFury: Set<Int>? = nil
    /// Tanks Expansion: concealed tanks have shown themselves by battling (optional so older saves load).
    public var tanksRevealed: Bool? = nil
    /// The other hex the unit that retreated last could have gone to (cleared by the next command).
    public var retreatChoice: RetreatChoice? = nil
    /// French Army: units a Spotter has ranged, with the hex each stood on (the mark goes when the unit leaves it).
    public var rangeMarks: [Int: HexCoord]? = nil

    /// True while a Spotter's range marker lies on this unit.
    public func isRanged(_ u: BattleUnit) -> Bool { rangeMarks?[u.id] == u.position }
    public var noBattle: Set<Int> = []              // units that may not battle this turn
    public var furyAttacks: [Int: Int] = [:]        // Battle Fury bonus attacks made this turn
    public var bonusCombatCardID: String? = nil     // Counter Intelligence: may still be played this turn
    public var strikeFirstSide: Side? = nil         // played Strike First this turn: draws first at the end
    public var rng: SeededRNG
    public var log: [String]
    public var history: [Command]         // full command record for replays
    public var seed: UInt64
    /// The battle was started with the house cards in the Combat deck (nil in battles without them).
    public var houseCards: Bool? = nil
    public var winner: Side?

    public func unit(_ id: Int) -> BattleUnit? { units.first { $0.id == id } }
    public func unit(at c: HexCoord) -> BattleUnit? { units.first { $0.position == c } }
    public func hand(_ side: Side) -> [CommandCard] { hands[side] ?? [] }
    public func medalCount(_ side: Side) -> Int { medals[side] ?? 0 }
    /// Medals a side holds from objectives at the moment (the rest are for units wiped out and exits).
    public func objectiveMedals(_ side: Side) -> Int {
        objectives.indices.filter { objectiveHolders[$0] == side }.reduce(0) { total, i in
            let o = objectives[i]
            return total + o.value * (o.kind == .perUnit ? (objectiveCounts?[i] ?? 0) : 1)
        }
    }
    /// The army playing a side in this battle.
    public func nation(of side: Side) -> Nation { scenarioRules.nations?[side.rawValue] ?? Nation.standard(for: side) }
    public func hqCount(_ side: Side) -> Int { hq[side] ?? 0 }
    public func combatHand(_ side: Side) -> [CombatCard] { combatHands[side] ?? [] }

    /// Battle (phase 4) has begun this turn: no more movement.
    public var battleStarted: Bool { !attacked.isEmpty || artilleryFired }

    /// The side currently making a set-up or end-of-turn choice (may differ from the active side).
    public var choosingSide: Side {
        if let b = pendingBombers.first { return b.side }
        if let r = pendingReaction { return r.side }
        if let c = pendingChoice { return c.side }
        return activeSide
    }

    public func sideName(_ side: Side) -> String {
        scenarioRules.sideNames[side] ?? nation(of: side).adjective
    }

    public func sectors(of c: HexCoord, for side: Side) -> [Sector] {
        Sector.allCases.filter { $0.contains(c, mapWidth: map.width, for: side) }
    }
}
