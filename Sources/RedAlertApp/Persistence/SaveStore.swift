import Foundation
import GameCore

/// One saved battle: the position, the scenario it is played on (so generated and edited battles
/// load too) and how it was being played. The command history inside `state` is the replay.
struct SaveFile: Codable {
    var title: String
    var savedAt: Date
    var scenario: ScenarioDefinition
    var state: GameState
    var humanSide: Side
    var hotseat: Bool
    var difficulty: AIDifficulty?
    /// Set when the battle is being fought for a campaign.
    var campaign: CampaignLink? = nil
}

/// Saved battles live in Application Support/RedAlert: one autosave, and the player's own saves in Saves/.
enum SaveStore {
    static var base: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
            .appendingPathComponent("RedAlert", isDirectory: true)
    }
    static var autosaveURL: URL { base.appendingPathComponent("autosave.json") }
    static var folder: URL { base.appendingPathComponent("Saves", isDirectory: true) }

    static func write(_ file: SaveFile, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(file).write(to: url, options: .atomic)
    }

    static func read(_ url: URL) -> SaveFile? {
        guard let data = try? Data(contentsOf: url) else { return nil }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        if let file = try? decoder.decode(SaveFile.self, from: data) { return file }
        // An autosave from before save files carried their scenario: the bare position.
        guard let state = try? SaveGame.decode(data) else { return nil }
        let scenario = ScenarioLibrary.all().first { $0.name == state.scenarioName } ?? Scenarios.demo
        let side = UserDefaults.standard.string(forKey: "game.humanSide").flatMap(Side.init(rawValue:)) ?? .british
        return SaveFile(title: state.scenarioName, savedAt: Date(), scenario: scenario, state: state,
                        humanSide: side, hotseat: false, difficulty: nil)
    }

    /// A new file name for a save made now: the battle's name and the time, safe for a file system.
    static func newSlotURL(for file: SaveFile) -> URL {
        let stamp = DateFormatter()
        stamp.dateFormat = "yyyy-MM-dd HH.mm.ss"
        let safe = file.scenario.name.map { $0.isLetter || $0.isNumber || $0 == " " ? $0 : "-" }
        return folder.appendingPathComponent("\(String(safe)) \(stamp.string(from: file.savedAt)).json")
    }

    /// The player's saves, newest first.
    static func list() -> [(url: URL, file: SaveFile)] {
        let urls = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return urls.filter { $0.pathExtension.lowercased() == "json" }
            .compactMap { url in read(url).map { (url, $0) } }
            .sorted { $0.file.savedAt > $1.file.savedAt }
    }

    static func delete(_ url: URL) { try? FileManager.default.removeItem(at: url) }
}
