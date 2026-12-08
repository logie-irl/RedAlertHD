import Foundation

/// Tanks Expansion (PSC Games, 2015): the tank models and the rules that only tanks use.
/// Rules are paraphrased from the expansion rulebook (pp. 8-17); see docs/expansions/tanks-plan.md.
///
/// A tank is a `BattleUnit` of kind `.tank` carrying a `TankState`. Its `strength` is its tank
/// tokens plus one: each confirmed hit removes a token, and the hit after the last token removes the model.
public enum TankModel: String, Codable, CaseIterable, Sendable {
    case markIVMale, markIVFemale, a7v
    case markIMale, markIFemale, whippet
    case schneider, saintChamond       // French Army Expansion scenarios 55-58

    public var spec: TankSpec {
        switch self {
        case .markIVMale:
            return TankSpec(name: "Mark IV (male)", tokens: 1, male: true, female: false, recoveryDice: 1)
        case .markIVFemale:
            return TankSpec(name: "Mark IV (female)", tokens: 1, male: false, female: true, recoveryDice: 1)
        case .a7v:
            return TankSpec(name: "A7V", tokens: 2, male: true, female: true, recoveryDice: 1)
        // Tanks rulebook p.14: the 1916 machines bog on every hex and get no free recovery die.
        case .markIMale:
            return TankSpec(name: "Mark I (male)", tokens: 1, male: true, female: false, recoveryDice: 0, bogEveryHex: true)
        case .markIFemale:
            return TankSpec(name: "Mark I (female)", tokens: 1, male: false, female: true, recoveryDice: 0, bogEveryHex: true)
        // p.15: the Whippet is faster, machine guns only, and frees itself more easily.
        case .whippet:
            return TankSpec(name: "Whippet", tokens: 1, male: false, female: true, recoveryDice: 2, moveAllowance: 3, closeDice: 3)
        // French tanks. The French Army rulebook deploys them without printing their figures; these are
        // the published unit specifications (commandsandcolors.net unit pages, supplied by the owner).
        // Both bog on every hex, get no free recovery die and may join a Machine Gun Barrage.
        case .schneider:        // [3] - 3 - 2 - 1, Deadly sides hit at 2 hexes
            return TankSpec(name: "Schneider CA1", tokens: 1, male: true, female: true, recoveryDice: 0, bogEveryHex: true, closeDice: 3)
        case .saintChamond:     // [4] - 3 - 2 - 1 - 1, Deadly sides hit at 2 and 3 hexes
            return TankSpec(name: "Saint-Chamond", tokens: 1, male: true, female: true, recoveryDice: 0, bogEveryHex: true,
                            rangedDice: [3, 2, 1, 1], deadlyReach: 3)
        }
    }

    /// Mark I and Mark IV share a hull shape.
    public var isRhomboid: Bool {
        switch self {
        case .markIVMale, .markIVFemale, .markIMale, .markIFemale: return true
        case .a7v, .whippet, .schneider, .saintChamond: return false
        }
    }
}

public struct TankSpec: Sendable {
    public let name: String
    /// Tank tokens placed with the model at set-up.
    public let tokens: Int
    /// Carries cannon: Deadly sides also hit at range 2, and its hits on a tank get an extra confirmation die.
    public let male: Bool
    /// Machine guns only (or as well): may take its bonus combat at range.
    public let female: Bool
    /// Recovery dice gained when the bogged tank is ordered.
    public let recoveryDice: Int
    /// A bog die for every hex moved, the first included (Mark I).
    public let bogEveryHex: Bool
    /// Hexes it may move in a turn.
    public let moveAllowance: Int
    /// Dice in close combat.
    public let closeDice: Int
    /// Dice at 2 hexes, 3 hexes and so on; its length sets the range.
    public let rangedDice: [Int]
    /// Farthest range at which Deadly sides also hit (1 = close combat only).
    public let deadlyReach: Int

    public init(name: String, tokens: Int, male: Bool, female: Bool, recoveryDice: Int,
                bogEveryHex: Bool = false, moveAllowance: Int = 2, closeDice: Int = 4,
                rangedDice: [Int] = [3, 2, 1], deadlyReach: Int? = nil) {
        self.rangedDice = rangedDice
        self.deadlyReach = deadlyReach ?? (male ? 2 : 1)
        self.name = name
        self.tokens = tokens
        self.male = male
        self.female = female
        self.recoveryDice = recoveryDice
        self.bogEveryHex = bogEveryHex
        self.moveAllowance = moveAllowance
        self.closeDice = closeDice
    }
}

public enum TankCondition: String, Codable, Sendable {
    case operational, boggedDown, ditched
}

public struct TankState: Codable, Sendable, Equatable {
    public var model: TankModel
    public var condition: TankCondition = .operational
    /// A captured tank fights for the other side; only its marker differs.
    public var captured = false
    /// This turn: a recovery roll was made and failed (the tank may battle at -1 die, or be ditched).
    public var recoveryFailed = false
    /// This turn: the one bonus combat after taking ground has been used.
    public var bonusUsed = false
    /// Scenario rules (optional so older saves load): stuck for the whole battle; ordered every
    /// turn on top of the command card; each token lost is a medal to the opponent.
    public var immobile: Bool? = nil
    public var alwaysOrdered: Bool? = nil
    public var tokenMedals: Bool? = nil

    public init(model: TankModel) { self.model = model }

    /// Victory Medals for destroying it.
    public var medalValue: Int { condition == .ditched ? 1 : 2 }
}

public extension BattleUnit {
    var isTank: Bool { kind == .tank }
    /// Tank tokens left on the model.
    var tankTokens: Int { max(0, strength - 1) }
}

extension GameEngine {
    public static let tankMoveAllowance = 2
    public static let maxBoughtRecoveryDice = 3

    // MARK: Bogging down

    /// Terrain that adds a bog die when a tank enters it.
    public static func isBogTerrain(_ h: HexCoord, in s: GameState) -> Bool {
        if s.map.hasCrater(h) { return true }
        switch s.map.terrain(at: h) {
        case .woods, .building, .fortifiedBuilding, .church, .bunker, .ruins, .trench, .communicationTrench, .crater, .mineCrater:
            return true
        default:
            return false
        }
    }

    /// A trench in the tank's own trench lines needs no bog roll.
    /// ⚠ The scenarios do not record which trenches belong to whom, so this takes every trench hex
    /// on the tank's own half of the board as friendly.
    public static func isFriendlyTrench(_ h: HexCoord, for side: Side, in s: GameState) -> Bool {
        let t = s.map.terrain(at: h)
        guard t == .trench || t == .communicationTrench else { return false }
        let middle = Double(s.map.height - 1) / 2
        return side.baselineAtTop ? Double(h.row) < middle : Double(h.row) > middle
    }

    /// Bog dice for one step. `step` is the number of hexes moved this turn including this one.
    /// The dice are cumulative: one for each hex after the first, one for difficult ground,
    /// one for taking ground after a close combat.
    public static func tankBogDice(step: Int, entering h: HexCoord, takingGround: Bool, side: Side, in s: GameState,
                                   everyHex: Bool = false) -> Int {
        var dice = 0
        if step >= 2 || everyHex { dice += 1 }
        if isBogTerrain(h, in: s) && !isFriendlyTrench(h, for: side, in: s) { dice += 1 }
        if takingGround { dice += 1 }
        return dice
    }

    /// Roll to bog. Any Deadly side bogs the tank down. Returns true if it bogged.
    @discardableResult
    static func rollBog(_ uid: Int, dice: Int, _ s: inout GameState, _ e: inout [GameEvent]) -> Bool {
        guard dice > 0, let i = s.units.firstIndex(where: { $0.id == uid }), s.units[i].tank != nil else { return false }
        var rolls: [Int] = []
        for _ in 0..<dice { rolls.append(s.rng.rollDie()) }
        let bogged = rolls.contains { DieFace(roll: $0) == .deadly }
        e.append(.tankBogRolled(id: uid, faces: rolls, bogged: bogged))
        if bogged { s.units[i].tank?.condition = .boggedDown }
        return bogged
    }

    // MARK: Movement

    /// A tank moves one hex at a time (each step makes its own bog roll), up to its allowance.
    static func tankMoves(_ u: BattleUnit, in s: GameState) -> [HexCoord: Int] {
        guard let t = u.tank, t.condition == .operational, t.immobile != true, !s.battleStarted,
              s.orderPlan.mode == .normal || s.orderPlan.mode == .infantryAssault else { return [:] }
        let steps = s.moved[u.id] ?? 0
        guard steps < t.model.spec.moveAllowance else { return [:] }
        // Terrain that ends movement ends the tank's move too (wire does not: the tank crushes it).
        if steps > 0 && s.map.rules(at: u.position).stopsMovement { return [:] }
        var out: [HexCoord: Int] = [:]
        for n in u.position.neighbors() where s.map.contains(n) && s.unit(at: n) == nil
            && !s.map.terrain(at: n).isImpassable(for: .tank) {
            out[n] = steps + 1
        }
        return out
    }

    static func performTankMove(_ u: BattleUnit, _ to: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard !s.battleStarted else { throw RuleError.battleStarted }
        guard let step = tankMoves(u, in: s)[to] else { throw RuleError.illegalMove }
        order(u.id, &s, &e)
        relocate(u.id, to: to, &s)
        s.moved[u.id] = step
        e.append(.unitMoved(id: u.id, from: u.position, to: to))
        enterHex(u.id, to, step: step, takingGround: false, &s, &e)
    }

    /// Everything that happens when a tank arrives on a hex: wire is crushed, buildings stop it
    /// battling this turn, and it rolls to bog.
    static func enterHex(_ uid: Int, _ to: HexCoord, step: Int, takingGround: Bool,
                                  _ s: inout GameState, _ e: inout [GameEvent]) {
        guard let u = s.unit(uid) else { return }
        if s.map.hasWire(to) { removeWire(at: to, &s, &e) }
        let terrain = s.map.terrain(at: to)
        if terrain == .building || terrain == .fortifiedBuilding || terrain == .church { s.noBattle.insert(uid) }
        let dice = tankBogDice(step: step, entering: to, takingGround: takingGround, side: u.side, in: s,
                               everyHex: u.tank?.model.spec.bogEveryHex ?? false)
        if rollBog(uid, dice: dice, &s, &e) {
            // Bogged while moving: no more movement and no battle this turn.
            s.moved[uid] = 99
            s.noBattle.insert(uid)
            s.tankBonus?.remove(uid)
        }
    }

    // MARK: Hits on a tank

    /// Resolve a roll made against a tank. Soldiers do nothing. Bursts, and Deadly sides where
    /// they would normally hit, are rolled again together: each Burst on that second roll is a
    /// confirmed hit. The tank ignores its first Flag and never retreats; each further Flag adds a die.
    /// Returns true if the tank was destroyed.
    @discardableResult
    static func resolveAgainstTank(_ tid: Int, faces: [DieFace], deadlyHits: Bool, ignoreFlags: Int,
                                            attacker: BattleUnit?, artillery: Bool, by side: Side,
                                            _ s: inout GameState, _ e: inout [GameEvent]) -> Bool {
        guard let target = s.unit(tid), let state = target.tank else { return false }
        let candidates = faces.filter { $0 == .burst }.count + (deadlyHits ? faces.filter { $0 == .deadly }.count : 0)
        // ⚠ The rulebook adds dice for Flags "to the confirmation roll"; with nothing to confirm there is no roll.
        guard candidates > 0 else { return false }
        var dice = candidates + max(0, faces.filter { $0 == .flag }.count - ignoreFlags)
        if state.condition != .operational { dice += 1 }
        if artillery { dice += 1 }
        if let a = attacker, a.tank?.model.spec.male == true { dice += 1 }
        var rolls: [Int] = []
        for _ in 0..<dice { rolls.append(s.rng.rollDie()) }
        let hits = rolls.filter { DieFace(roll: $0) == .burst }.count
        e.append(.tankConfirmRolled(id: tid, faces: rolls, hits: hits))
        guard hits > 0 else { return false }
        return inflict(tid, hits, by: side, &s, &e)
    }

    /// Chance figures for the attack preview against a tank: (expected confirmed hits, 0, chance to destroy).
    static func tankOdds(dice: Int, deadlyHits: Bool, strength: Int) -> (Double, Double, Double) {
        // A die is a candidate with chance 1/6 (Burst) or 2/6 (Burst or Deadly), and a candidate confirms with 1/6.
        let p = (deadlyHits ? 2.0 : 1.0) / 6.0 / 6.0
        let n = max(0, dice)
        let expected = Double(n) * p
        // P(at least `strength` confirmed hits), binomial.
        var below = 0.0
        if strength > 0 {
            for k in 0..<min(strength, n + 1) {
                var c = 1.0
                if k > 0 { for j in 0..<k { c *= Double(n - j) / Double(j + 1) } }
                below += c * pow(p, Double(k)) * pow(1 - p, Double(n - k))
            }
        }
        return (expected, 0, strength > n ? 0 : max(0, 1 - below))
    }

    // MARK: Taking ground and the bonus combat

    /// After a close combat that empties the hex, a tank must take the ground, rolls to bog there,
    /// and, if it did not bog, may make one bonus combat this turn.
    static func tankTakesGround(_ uid: Int, to: HexCoord, _ s: inout GameState, _ e: inout [GameEvent]) {
        guard let u = s.unit(uid), let t = u.tank, t.condition == .operational, t.immobile != true,
              s.unit(at: to) == nil, !s.map.terrain(at: to).isImpassable(for: .tank) else { return }
        // A tank that entered terrain this turn that stops movement stays where it is.
        if (s.moved[uid] ?? 0) > 0 && s.map.rules(at: u.position).stopsMovement { return }
        relocate(uid, to: to, &s)
        e.append(.unitAdvanced(id: uid, from: u.position, to: to, battleFury: false))
        enterHex(uid, to, step: 1, takingGround: true, &s, &e)
        guard let after = s.unit(uid)?.tank, after.condition == .operational, !after.bonusUsed,
              !s.noBattle.contains(uid) else { return }
        var bonus = s.tankBonus ?? []
        bonus.insert(uid)
        s.tankBonus = bonus
    }

    /// True if this tank may make its bonus combat now.
    public static func hasTankBonus(_ uid: Int, in s: GameState) -> Bool { s.tankBonus?.contains(uid) ?? false }

    static func useTankBonus(_ uid: Int, _ s: inout GameState) {
        s.tankBonus?.remove(uid)
        if let i = s.units.firstIndex(where: { $0.id == uid }) { s.units[i].tank?.bonusUsed = true }
    }

    // MARK: Recovery and ditching

    /// A bogged tank that could be ordered to try to recover now.
    public static func canRecoverTank(_ unitID: Int, in s: GameState) -> Bool {
        guard let u = s.unit(unitID), let t = u.tank, t.condition == .boggedDown, !t.recoveryFailed, t.immobile != true,
              canAct(u, in: s), nothingPending(s), s.pendingAdvance == nil,
              s.moved[u.id] == nil, !s.attacked.contains(u.id) else { return false }
        // A Mark I gets no free recovery die: it needs an HQ token to buy one.
        if t.model.spec.recoveryDice == 0 && u.specialist != .engineer {
            let orderCost = s.ordered.contains(u.id) ? 0 : s.orderPlan.hqPerUnit
            if s.hqCount(u.side) - orderCost < 1 { return false }
        }
        return true
    }

    /// After a failed recovery the owner may ditch the tank.
    public static func canDitchTank(_ unitID: Int, in s: GameState) -> Bool {
        guard let u = s.unit(unitID), let t = u.tank, t.condition == .boggedDown, t.recoveryFailed,
              u.side == s.activeSide, nothingPending(s), s.pendingAdvance == nil else { return false }
        return true
    }

    static func recoverTank(_ uid: Int, hqDice: Int, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        let u = try actingUnit(uid, in: s)
        guard canRecoverTank(uid, in: s), let t = u.tank else { throw RuleError.tankCannotRecover }
        guard (0...maxBoughtRecoveryDice).contains(hqDice) else { throw RuleError.tankCannotRecover }
        guard s.hqCount(u.side) >= hqDice + s.orderPlan.hqPerUnit * (s.ordered.contains(uid) ? 0 : 1) else { throw RuleError.notEnoughHQ }
        let dice = t.model.spec.recoveryDice + hqDice + (u.specialist == .engineer ? 1 : 0)     // Engineers: 1 more die
        guard dice > 0 else { throw RuleError.tankCannotRecover }
        order(uid, &s, &e)
        if hqDice > 0 {
            s.hq[u.side, default: 0] -= hqDice
            e.append(.hqSpent(side: u.side, amount: hqDice))
        }
        var rolls: [Int] = []
        for _ in 0..<dice { rolls.append(s.rng.rollDie()) }
        // Any HQ side frees the tank. No HQ tokens are collected from this roll.
        let free = rolls.contains { DieFace(roll: $0) == .hq }
        e.append(.tankRecoverRolled(id: uid, faces: rolls, recovered: free))
        guard let i = s.units.firstIndex(where: { $0.id == uid }) else { return }
        if free {
            s.units[i].tank?.condition = .operational
        } else {
            s.units[i].tank?.recoveryFailed = true
        }
    }

    static func ditchTank(_ uid: Int, _ s: inout GameState, _ e: inout [GameEvent]) throws {
        guard canDitchTank(uid, in: s), let i = s.units.firstIndex(where: { $0.id == uid }) else { throw RuleError.tankCannotRecover }
        s.units[i].tank?.condition = .ditched
        s.noBattle.insert(uid)
        s.tankBonus?.remove(uid)
        e.append(.tankDitched(id: uid))
    }

    /// End of turn: forget what only lasted for the turn.
    static func resetTanks(_ s: inout GameState) {
        s.tankBonus = nil
        for i in s.units.indices where s.units[i].tank != nil {
            s.units[i].tank?.recoveryFailed = false
            s.units[i].tank?.bonusUsed = false
        }
    }
}

public extension BattleUnit {
    /// How far the unit can battle: its type's range, or its tank model's.
    var reach: Int { tank.map { $0.model.spec.rangedDice.count + 1 } ?? kind.def.range }
}
