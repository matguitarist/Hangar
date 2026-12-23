import AppKit
import Foundation
import HangarKit
import PictureKitUI
import SwiftUI
import UniformTypeIdentifiers

/// What people do with games: add, remove, collections, covers.
extension AppModel {
    // MARK: Other apps

    /// Opens Steam in a bottle, to sign in.
    func openSteam(bottle: String) {
        do {
            let plan = try LaunchPlanner.openSteam(bottle: bottle, roots: roots)
            let process = Process()
            process.executableURL = plan.executable
            process.arguments = plan.arguments
            try process.run()
            log.post(.info, "Opening Steam in the bottle \(bottle)", source: "Launch")
        } catch {
            let reason = (error as? LaunchError)?.reason ?? error.localizedDescription
            problem = ActionProblem(title: String(localized: "Steam didn't open in the bottle \(bottle)"), reason: reason)
            log.post(.error, "Steam didn't open in the bottle \(bottle): \(reason)", source: "Launch")
        }
    }

    /// Open in Heroic: where a Heroic game's settings live (S-036). A test run records it instead.
    func openHeroic() {
        guard let app = roots.heroicApp else { return }
        if Store.isOverridden { openedURLs.append(app); return }
        NSWorkspace.shared.open(app)
    }

    // MARK: Adding and removing

    /// A dropped or chosen file: an .app joins at once, anything else asks for the bottle.
    func add(files: [URL]) {
        for url in files where url.pathExtension.lowercased() == "app" { addApp(url) }
        if let other = files.first(where: { $0.pathExtension.lowercased() != "app" }) { addRequest = AddRequest(file: other) }
    }

    func addApp(_ url: URL) {
        if let existing = library.games.first(where: { $0.path == url.path }) {
            reveal(existing.id)
            return
        }
        let info = NSDictionary(contentsOf: url.appending(path: "Contents/Info.plist")) as? [String: Any]
        let title = (info?["CFBundleDisplayName"] as? String) ?? (info?["CFBundleName"] as? String) ?? url.deletingPathExtension().lastPathComponent
        let game = Game(id: "hand:\(url.path)", title: title, source: .addedByHand, runner: .native, path: url.path, processHints: [url.path + "/"])
        insert(game)
    }

    func addWindowsGame(_ url: URL, bottle: String) {
        if let existing = library.games.first(where: { $0.path == url.path }) {
            reveal(existing.id)
            return
        }
        let exe = url.lastPathComponent
        let game = Game(id: "hand:\(url.path)", title: url.deletingPathExtension().lastPathComponent, source: .addedByHand, runner: .crossOver,
                        path: url.path, exe: LaunchPlanner.windowsPath(for: url, bottle: roots.bottles.appending(path: bottle)),
                        bottle: bottle, processHints: ["\\" + exe, "/" + exe])
        insert(game)
    }

    private func insert(_ game: Game) {
        let added = library.add(game)
        log.post(.info, "Added \(added.title)", source: "Library")
        reveal(added.id)
        undoManager?.registerUndo(withTarget: self) { model in
            model.library.games.removeAll { $0.id == added.id }
        }
        undoManager?.setActionName(String(localized: "Add Game"))
    }

    /// Shows a game in All Games and selects it.
    func reveal(_ id: String) {
        if case .collection = sidebar {} else if sidebar != .allGames, !games(for: sidebar ?? .allGames).contains(where: { $0.id == id }) {
            sidebar = .allGames
        }
        selectedGameID = id
    }

    /// Remove from Library: the game's files stay on disk; Settings › Library can bring it back.
    func remove(_ id: String) {
        guard game(id) != nil else { return }
        library.remove(id: id)
        if selectedGameID == id { selectedGameID = nil }
        undoManager?.registerUndo(withTarget: self) { model in model.restore(id) }
        undoManager?.setActionName(String(localized: "Remove from Library"))
    }

    func restore(_ id: String) {
        library.restore(id: id)
        undoManager?.registerUndo(withTarget: self) { model in model.remove(id) }
    }

    /// Locate…: the game's files moved; point the game at the new place.
    func locate(_ id: String, at url: URL) {
        guard let index = library.games.firstIndex(where: { $0.id == id }) else { return }
        library.games[index].path = url.path
        if library.games[index].runner == .native { library.games[index].processHints = [url.path + "/"] }
    }

    // MARK: Collections

    /// File › New Collection: added to the sidebar with its name ready to type.
    func newCollection(with gameIDs: [String] = []) {
        let collection = GameCollection(name: String(localized: "New Collection"), gameIDs: gameIDs)
        library.collections.append(collection)
        sidebar = .collection(collection.id)
        renamingCollection = collection.id
        undoManager?.registerUndo(withTarget: self) { model in model.deleteCollection(collection.id) }
        undoManager?.setActionName(String(localized: "New Collection"))
    }

    func renameCollection(_ id: UUID, to name: String) {
        guard let index = library.collections.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty { library.collections[index].name = trimmed }
        renamingCollection = nil
    }

    func deleteCollection(_ id: UUID) {
        guard let index = library.collections.firstIndex(where: { $0.id == id }) else { return }
        let collection = library.collections.remove(at: index)
        if sidebar == .collection(id) { sidebar = .allGames }
        undoManager?.registerUndo(withTarget: self) { model in
            model.library.collections.insert(collection, at: min(index, model.library.collections.count))
        }
        undoManager?.setActionName(String(localized: "Delete Collection"))
    }

    func addToCollection(_ gameIDs: [String], _ id: UUID) {
        guard let index = library.collections.firstIndex(where: { $0.id == id }) else { return }
        let new = gameIDs.filter { !library.collections[index].gameIDs.contains($0) }
        guard !new.isEmpty else { return }
        library.collections[index].gameIDs += new
        undoManager?.registerUndo(withTarget: self) { model in model.removeFromCollection(new, id) }
        undoManager?.setActionName(String(localized: "Add to Collection"))
    }

    func removeFromCollection(_ gameIDs: [String], _ id: UUID) {
        guard let index = library.collections.firstIndex(where: { $0.id == id }) else { return }
        library.collections[index].gameIDs.removeAll { gameIDs.contains($0) }
        undoManager?.registerUndo(withTarget: self) { model in model.addToCollection(gameIDs, id) }
        undoManager?.setActionName(String(localized: "Remove from Collection"))
    }

    // MARK: Covers

    /// Choose Cover…: stored next to the library as a compact HEIC cover, so it stays if the original moves.
    func chooseCover(_ id: String, image: URL) {
        guard let index = library.games.firstIndex(where: { $0.id == id }) else { return }
        let previous = library.games[index].customCover
        let base = Store.coversFolder.appending(path: "custom-\(UUID().uuidString)")
        do {
            let stored = try PictureFile.copy(image, to: base, style: .cover, replaced: .trash)
            library.games[index].customCover = stored.path
            if let previous { PictureCache.shared.forget(URL(fileURLWithPath: previous)) }
            PictureCache.shared.forget(stored)
        } catch {
            log.post(.error, "Can't use that image as a cover: \(error.localizedDescription)", source: "Library")
        }
        syncMenu()
    }

    func resetCover(_ id: String) {
        guard let index = library.games.firstIndex(where: { $0.id == id }) else { return }
        if let previous = library.games[index].customCover {
            PictureCache.shared.forget(URL(fileURLWithPath: previous))
        }
        library.games[index].customCover = nil
        syncMenu()
    }

    // MARK: Finder and store

    func showInFinder(_ id: String) {
        guard let game = game(id) else { return }
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: game.path)])
    }

    func openStorePage(_ id: String) {
        guard let url = game(id)?.storeURL else { return }
        NSWorkspace.shared.open(url)
    }
}
