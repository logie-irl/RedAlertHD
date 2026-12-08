import Foundation

/// Optional graphics, each behind its own switch (gear menu → Graphics) so they can be tried one at a time.
/// All are on until switched off.
enum GraphicsOptions {
    enum Feature: String, CaseIterable, Identifiable {
        case figures, terrain, lighting, effects, dressing, interface, chatter

        var id: String { rawValue }
        var key: String { "gfx.\(rawValue)" }

        var title: String {
            switch self {
            case .figures: return "Figures: poses, marching, NCOs"
            case .terrain: return "Terrain depth: woods, buildings, trench shadow"
            case .lighting: return "Lighting and weather"
            case .effects: return "Combat effects: dirt, shake, scorch marks"
            case .dressing: return "Map dressing: fields, ruts, water, border"
            case .interface: return "Interface polish: cards, medals, dice"
            case .chatter: return "Soldiers' remarks: speech bubbles"
            }
        }
    }

    static func isOn(_ f: Feature) -> Bool { UserDefaults.standard.object(forKey: f.key) as? Bool ?? true }
    static func set(_ f: Feature, _ on: Bool) { UserDefaults.standard.set(on, forKey: f.key) }

    static var figures: Bool { isOn(.figures) }
    static var terrain: Bool { isOn(.terrain) }
    static var lighting: Bool { isOn(.lighting) }
    static var effects: Bool { isOn(.effects) }
    static var dressing: Bool { isOn(.dressing) }
    static var interface: Bool { isOn(.interface) }
    static var chatter: Bool { isOn(.chatter) }
}
