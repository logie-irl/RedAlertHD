import AppKit
import GameCore

/// User-supplied card pictures and deck, loaded from
/// ~/Library/Application Support/RedAlert/CardArt/
///
///   <card-id>.png / .jpg / .jpeg / .heic   picture for that card definition
///   command-deck.json                       optional Command deck replacing the built-in 58-card deck
///   (an older cards.json from the 40-card prototype is ignored, so it can't shrink the deck)
///
/// These files stay on the user's Mac and are never bundled or committed (see ASSET_LICENSES.md).
@MainActor
final class CardArt {
    static let shared = CardArt()

    let folder: URL
    private(set) var deck: [CardDefinition] = CardLibrary.standard
    private(set) var deckNote: String = "Built-in base-game deck (58 cards)"
    private var cache: [String: NSImage] = [:]
    private var missing: Set<String> = []

    private init() {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        folder = base.appendingPathComponent("RedAlert/CardArt", isDirectory: true)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        reload()
    }

    func reload() {
        cache = [:]
        missing = []
        let url = folder.appendingPathComponent("command-deck.json")
        if FileManager.default.fileExists(atPath: url.path) {
            do {
                deck = try CardLibrary.load(from: url)
                deckNote = "Custom deck: \(deck.count) card types from command-deck.json"
            } catch {
                deck = CardLibrary.standard
                deckNote = "command-deck.json could not be read (\(error.localizedDescription)); using the built-in deck"
            }
        } else {
            deck = CardLibrary.standard
            deckNote = "Built-in base-game deck (58 cards)"
        }
    }

    func image(for definitionID: String) -> NSImage? {
        if let img = cache[definitionID] { return img }
        if missing.contains(definitionID) { return nil }
        for ext in ["png", "jpg", "jpeg", "heic"] {
            let url = folder.appendingPathComponent("\(definitionID).\(ext)")
            if let img = NSImage(contentsOf: url) {
                cache[definitionID] = img
                return img
            }
        }
        missing.insert(definitionID)
        return nil
    }

    func revealFolder() {
        NSWorkspace.shared.activateFileViewerSelecting([folder])
    }

    /// Writes a starter cards.json listing the current deck so the user can edit ids/names/counts.
    func exportTemplate() {
        let url = folder.appendingPathComponent("cards.template.json")
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? enc.encode(deck) { try? data.write(to: url) }
        revealFolder()
    }
}
