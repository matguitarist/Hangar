import AppKit
import HangarKit

/// Recipes: the known-good setup for a game, previewed, applied after a snapshot, and undone.
extension AppModel {
    func loadRecipes() -> RecipeManifest {
        guard let url = Store.recipesURL, let data = try? Data(contentsOf: url) else { return RecipeManifest() }
        let manifest = RecipeManifest.parse(data)
        for problem in manifest.skipped {
            log.post(.warning, "Skipped a recipe: \(problem)", source: "Recipes")
        }
        return manifest
    }

    /// The recipe for a game Hangar can set up: a CrossOver game in a bottle.
    func recipe(for game: Game) -> Recipe? {
        guard game.runner == .crossOver, game.bottle != nil else { return nil }
        return recipes.recipe(for: game)
    }

    /// Why the recipe can't be applied now, or nil.
    func recipeProblem(_ recipe: Recipe, game: Game) -> String? {
        guard let bottle = game.bottle else { return nil }
        if bottleIsBusy(bottle) { return busyReason(bottle) }
        do {
            try recipe.check(game: game, bottle: bottleURL(bottle))
        } catch {
            switch error {
            case .noGameFolder:
                return String(localized: "Hangar can't find the game's folder in its bottle. Choose its program in Settings › Launch Options, then try again.")
            case let .missingFile(path):
                return String(localized: "The recipe needs \(path), which isn't in the bottle.")
            }
        }
        return nil
    }

    /// Saves a snapshot, then writes the recipe into the game's bottle. False when it couldn't: an alert says why.
    @discardableResult
    func applyRecipe(_ id: String) -> Bool {
        guard let game = game(id), let recipe = recipe(for: game), let name = game.bottle else { return false }
        let title = String(localized: "Hangar couldn't apply the recommended setup to \(game.title)")
        _ = bottleIsBusyNow(name)
        if let reason = recipeProblem(recipe, game: game) {
            problem = ActionProblem(title: title, reason: reason)
            return false
        }
        let bottle = bottleURL(name)
        let snapshot: SettingsSnapshot
        do {
            snapshot = try saveSnapshot(game, reason: .recipe, extraFiles: recipe.touchedFiles(game: game, bottle: bottle), detail: recipe.title)
        } catch {
            problem = ActionProblem(title: title, reason: noSnapshotReason(error))
            return false
        }
        defer { settingsGeneration += 1 }
        do {
            let options = try recipe.apply(to: game, bottle: bottle)
            setOptions(id) { $0 = options }
            recipeUndo[id] = snapshot
            log.post(.info, "Applied the recipe \(recipe.id) to \(game.title) in the bottle \(name)", source: "Recipes")
            return true
        } catch {
            log.post(.error, "Can't apply the recipe \(recipe.id) to \(game.title): \(error.localizedDescription)", source: "Recipes")
            // Put back whatever was written before the failure.
            do {
                _ = try snapshots.restore(snapshot, bottle: bottle)
                problem = ActionProblem(title: title, reason: String(localized: "\(error.localizedDescription) The bottle is as it was before."))
            } catch let second {
                log.post(.error, "Can't put the bottle \(name) back: \(second.localizedDescription)", source: "Recipes")
                problem = ActionProblem(title: title, reason: String(localized: "\(error.localizedDescription) Some files changed: restore the newest snapshot in Settings › Snapshots."))
            }
            return false
        }
    }

    /// The game's setup as a recipe: settings only, never paths or the user name.
    func sharedRecipe(_ id: String) -> Recipe? {
        guard let game = game(id) else { return nil }
        return RecipeShare.recipe(for: game, settings: bottleSettings(for: game), runner: runnerVersion(game))
    }

    /// Copies the recipe and opens a new issue on Hangar's GitHub with it. Nothing is sent until the person submits it.
    func shareRecipe(_ id: String) {
        sharingRecipe = nil
        guard let recipe = sharedRecipe(id) else { return }
        copy(RecipeShare.json(recipe))
        open(RecipeShare.issueURL(recipe))
        log.post(.info, "Opened a new recipe issue for \(recipe.title) on GitHub", source: "Recipes")
    }

    func copy(_ text: String) {
        if Store.isOverridden { copiedText = text; return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }

    /// Opens a web page, or in a test run only notes it.
    func open(_ url: URL) {
        if Store.isOverridden { openedURLs.append(url); return }
        NSWorkspace.shared.open(url)
    }

    /// Puts back every file the recipe changed, and the game's options.
    func undoRecipe(_ id: String) {
        guard let snapshot = recipeUndo[id] else { return }
        if restore(snapshot) { recipeUndo[id] = nil }
    }
}
