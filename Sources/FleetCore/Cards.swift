import Foundation

/// What a command card lets a player order.
public enum OrderSpec: Equatable, Sendable {
    /// So many units in each sector.
    case sectors(left: Int, centre: Int, right: Int)
    /// So many units anywhere.
    case anySector(Int)
    /// Units of one class, as many as the command cards held when the card is played
    /// (itself included); one unit of any kind if the fleet has none of that class.
    case shipClass(ShipClass)
    /// Battle Line: any group of units joined hex to hex.
    case line
    /// Command Vessel: the flagship and up to so many units joined to it hex to hex;
    /// one unit of any kind if the fleet has no flagship.
    case flagshipGroup(Int)
    /// Direct from Star Base: one unit for each star spent.
    case perStar
    /// I'm in Command: whatever the dice gave when the card was played.
    case rolled
    /// So many units, none of them beside an enemy.
    case apart(Int)
    /// Every unit beside an enemy.
    case engaged
    /// Up to so many units of one class; one unit of any kind if the fleet has none.
    case classOrOne(ShipClass, Int)
}

/// How the card in play bends the normal rules for the units it orders.
public struct TurnRules: Equatable, Sendable {
    /// Movement in place of the unit's own (light speed, warp).
    public var moveSet: Int? = nil
    /// A ceiling on movement (0 means the units hold position).
    public var moveCap: Int? = nil
    public var passFriends = false
    public var noCombat = false
    public var noRanged = false
    public var rangedOnly = false
    /// Two ranged combats per unit.
    public var twoVolleys = false
    /// A second move after the unit's combat.
    public var secondMove = false
    public var closeBonus = 0
    public var closeBonusSkipsFighters = false
    public var allBonus = 0

    public init() {}
}

/// The command cards: all 30 titles (Data/command-cards.json). First Strike is the odd one
/// out: it is held and played in the opponent's turn, when a close-quarters combat is declared.
public enum CommandKind: String, Codable, CaseIterable, Sendable {
    case probeLeft, probeCentre, probeRight
    case advanceLeft, advanceCentre, advanceRight
    case assaultLeft, assaultCentre, assaultRight
    case scout, reconInForce, forward, outflanked
    case echelonLeft, echelonRight, coordinatedAdvance
    case orderCapital, orderStrike, orderFighter
    case battleLine, commandVessel, counterAttack, directFromStarBase, imInCommand
    case lightSpeed, lightUpTheStars, moveCombatMove, pointBlank, warpCharge
    case firstStrike

    public var title: String {
        switch self {
        case .probeLeft: return "Probe Left Wing"
        case .probeCentre: return "Probe Centre"
        case .probeRight: return "Probe Right Wing"
        case .advanceLeft: return "Advance Left Wing"
        case .advanceCentre: return "Advance Centre"
        case .advanceRight: return "Advance Right Wing"
        case .assaultLeft: return "Assault Left Wing"
        case .assaultCentre: return "Assault Centre"
        case .assaultRight: return "Assault Right Wing"
        case .scout: return "Scout"
        case .reconInForce: return "Recon in Force"
        case .forward: return "Forward"
        case .outflanked: return "Outflanked"
        case .echelonLeft: return "Echelon Left"
        case .echelonRight: return "Echelon Right"
        case .coordinatedAdvance: return "Coordinated Advance"
        case .orderCapital: return "Order Capital Ships"
        case .orderStrike: return "Order Strike Ships"
        case .orderFighter: return "Order Fighter Ships"
        case .battleLine: return "Battle Line"
        case .commandVessel: return "Command Vessel"
        case .counterAttack: return "Counter-Attack"
        case .directFromStarBase: return "Direct from Star Base"
        case .imInCommand: return "I'm in Command"
        case .lightSpeed: return "Light Speed"
        case .lightUpTheStars: return "Light Up the Stars"
        case .moveCombatMove: return "Move, Combat, Move"
        case .pointBlank: return "Point Blank"
        case .warpCharge: return "Warp Charge"
        case .firstStrike: return "First Strike"
        }
    }

    /// Copies in the 60-card deck (Data/command-cards.json).
    public var copies: Int {
        switch self {
        case .probeCentre, .advanceCentre, .echelonRight: return 4
        case .probeLeft, .probeRight, .advanceLeft, .advanceRight, .scout, .orderStrike, .commandVessel: return 3
        case .outflanked, .battleLine, .counterAttack, .directFromStarBase, .lightUpTheStars, .moveCombatMove, .warpCharge: return 2
        default: return 1
        }
    }

    public var spec: OrderSpec {
        switch self {
        case .probeLeft: return .sectors(left: 2, centre: 0, right: 0)
        case .probeCentre: return .sectors(left: 0, centre: 2, right: 0)
        case .probeRight: return .sectors(left: 0, centre: 0, right: 2)
        case .advanceLeft: return .sectors(left: 3, centre: 0, right: 0)
        case .advanceCentre: return .sectors(left: 0, centre: 3, right: 0)
        case .advanceRight: return .sectors(left: 0, centre: 0, right: 3)
        case .assaultLeft: return .sectors(left: 4, centre: 0, right: 0)
        case .assaultCentre: return .sectors(left: 0, centre: 4, right: 0)
        case .assaultRight: return .sectors(left: 0, centre: 0, right: 4)
        case .scout: return .anySector(1)
        case .reconInForce: return .sectors(left: 1, centre: 1, right: 1)
        case .forward: return .sectors(left: 2, centre: 2, right: 2)
        case .outflanked: return .sectors(left: 2, centre: 0, right: 2)
        case .echelonLeft: return .sectors(left: 2, centre: 1, right: 0)
        case .echelonRight: return .sectors(left: 0, centre: 1, right: 2)
        case .coordinatedAdvance: return .sectors(left: 1, centre: 2, right: 1)
        case .orderCapital: return .shipClass(.capital)
        case .orderStrike: return .shipClass(.strike)
        case .orderFighter: return .shipClass(.fighter)
        case .battleLine: return .line
        case .commandVessel: return .flagshipGroup(4)
        case .counterAttack: return .anySector(1)
        case .directFromStarBase: return .perStar
        case .imInCommand: return .rolled
        case .lightSpeed: return .anySector(4)
        case .lightUpTheStars: return .apart(3)
        case .moveCombatMove: return .classOrOne(.fighter, 3)
        case .pointBlank: return .engaged
        case .warpCharge: return .anySector(3)
        case .firstStrike: return .anySector(0)
        }
    }

    /// First Strike cannot be played as the turn's command card.
    public var isReaction: Bool { self == .firstStrike }

    /// Battle Plan may be added to these cards only.
    public var acceptsBattlePlan: Bool {
        switch self {
        case .scout, .probeLeft, .probeCentre, .probeRight, .advanceLeft, .advanceCentre, .advanceRight: return true
        default: return false
        }
    }

    public var turnRules: TurnRules {
        var r = TurnRules()
        switch self {
        case .battleLine:
            r.moveCap = 1
        case .lightSpeed:
            r.moveSet = 5
            r.passFriends = true
            r.noCombat = true
        case .lightUpTheStars:
            r.moveCap = 0
            r.rangedOnly = true
            r.twoVolleys = true
        case .moveCombatMove:
            r.secondMove = true
        case .pointBlank:
            r.moveCap = 0
            r.noRanged = true
            r.closeBonus = 2
            r.closeBonusSkipsFighters = true
        case .warpCharge:
            r.moveSet = 3
            r.noRanged = true
            r.closeBonus = 1
        case .imInCommand:
            r.allBonus = 1
        default:
            break
        }
        return r
    }

    /// A short description in the project's own words.
    public var summary: String {
        switch self {
        case .battleLine: return "Order every unit in one group joined hex to hex. They may move only 1 hex."
        case .commandVessel: return "Order the flagship and up to 4 units joined to it hex to hex. No flagship: order any 1 unit."
        case .counterAttack: return "Acts as the card your opponent played last turn, with the wings swapped."
        case .directFromStarBase: return "Order 1 unit for each star you spend. No stars from combat rolls this turn."
        case .imInCommand: return "Roll a die per command card held. Each class symbol orders a unit of that class, a blast any unit, a star gives 2 stars. Ordered units roll 1 extra die. Decks are reshuffled."
        case .lightSpeed: return "Order up to 4 units. They move up to 5 hexes, through friends, and may not combat."
        case .lightUpTheStars: return "Order up to 3 units not beside an enemy. They hold position and make two ranged combats each."
        case .moveCombatMove: return "Order up to 3 fighter units (none: any 1 unit). Each may move, combat, then move again."
        case .pointBlank: return "Order every unit beside an enemy. No moves, no ranged combat; 2 extra dice at close quarters (not fighters)."
        case .warpCharge: return "Order up to 3 units. They move up to 3 hexes and roll 1 extra die at close quarters. No ranged combat."
        case .firstStrike: return "Hold this card. When the enemy declares a close-quarters combat, play it: your unit battles first. You draw a replacement at the end of that turn."
        default: break
        }
        switch spec {
        case .sectors(let l, let c, let r):
            var parts: [String] = []
            if l > 0 { parts.append("\(l) on the left wing") }
            if c > 0 { parts.append("\(c) in the centre") }
            if r > 0 { parts.append("\(r) on the right wing") }
            return "Order " + parts.joined(separator: ", ") + "."
        case .anySector(let n):
            let base = "Order \(n) unit\(n == 1 ? "" : "s") anywhere."
            return self == .scout ? base + " Take 2 stars now; at the end of the turn draw two cards and keep one." : base
        case .shipClass(let cls):
            return "Order \(cls.rawValue) units, as many as the command cards you hold. With none of that class, order any 1 unit."
        default:
            return ""
        }
    }
}

public struct CommandCard: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let kind: CommandKind

    public init(id: String, kind: CommandKind) {
        self.id = id
        self.kind = kind
    }
}

public enum CommandDeck {
    /// All 60 cards, in a fixed order.
    public static func standard() -> [CommandCard] {
        var out: [CommandCard] = []
        for kind in CommandKind.allCases {
            for n in 1...kind.copies {
                out.append(CommandCard(id: "\(kind.rawValue)#\(n)", kind: kind))
            }
        }
        return out
    }
}
