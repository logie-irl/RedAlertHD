import Foundation
import AppKit
import UniformTypeIdentifiers
import GameCore

/// Finds the scenarios available on this Mac.
///
/// The built-in demonstration is original. Scenarios transcribed from a rulebook the user owns are
/// personal content: they live in local folders that are never committed to the repository.
enum ScenarioLibrary {
    /// ~/Library/Application Support/RedAlert/Scenarios
    static var userFolder: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("RedAlert/Scenarios", isDirectory: true)
    }

    /// ~/RedAlertHD/LocalContent/Scenarios (next to the project, git-ignored).
    static var projectFolder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("RedAlertHD/LocalContent/Scenarios", isDirectory: true)
    }

    private(set) static var loadErrors: [String] = []

    /// The demo first, then the book's scenarios in book order. Later folders win on duplicate ids.
    static func all() -> [ScenarioDefinition] {
        loadErrors = []
        var byKey: [String: ScenarioDefinition] = [:]
        for folder in [projectFolder, userFolder] {
            guard let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { continue }
            for url in files where url.pathExtension.lowercased() == "json" {
                do {
                    let s = try JSONDecoder().decode(ScenarioDefinition.self, from: Data(contentsOf: url))
                    byKey[s.id ?? s.name] = s
                } catch {
                    loadErrors.append("\(url.lastPathComponent): \(error.localizedDescription)")
                }
            }
        }
        let loaded = byKey.values.sorted { ($0.number ?? 999, $0.name) < ($1.number ?? 999, $1.name) }
        return [Scenarios.demo] + loaded
    }

    /// Copy scenario files chosen by the user into the Application Support folder.
    @MainActor
    static func importWithPanel() -> Int {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.message = "Choose scenario files (.json) to add to Red Alert"
        guard panel.runModal() == .OK else { return 0 }
        try? FileManager.default.createDirectory(at: userFolder, withIntermediateDirectories: true)
        var n = 0
        for url in panel.urls {
            let dest = userFolder.appendingPathComponent(url.lastPathComponent)
            try? FileManager.default.removeItem(at: dest)
            if (try? FileManager.default.copyItem(at: url, to: dest)) != nil { n += 1 }
        }
        return n
    }

    @MainActor
    static func revealFolder() {
        try? FileManager.default.createDirectory(at: userFolder, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([userFolder])
    }
}
