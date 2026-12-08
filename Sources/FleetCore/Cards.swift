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
}

/// The command cards built so far: every sector card and the three class cards. The eleven
/// tactic titles still to come are listed in Data/command-cards.json.
public enum CommandKind: String, Codable, CaseIterable, Sendable {
    case probeLeft, probeCentre, probeRight
    case advanceLeft, advanceCentre, advanceRight
    case assaultLeft, assaultCentre, assaultRight
    case scout, reconInForce, forward, outflanked
    case echelonLeft, echelonRight, coordinatedAdvance
    case orderCapital, orderStrike, orderFighter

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
        }
    }

    /// Copies in the 60-card deck (Data/command-cards.json).
    public var copies: Int {
        switch self {
        case .probeCentre, .advanceCentre, .echelonRight: return 4
        case .probeLeft, .probeRight, .advanceLeft, .advanceRight, .scout, .orderStrike: return 3
        case .outflanked: return 2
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
        }
    }

    /// A short description in the project's own words.
    public var summary: String {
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
    /// The cards built so far, in a fixed order (41 of the 60).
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
