import Foundation
import HangarKit

/// The game page's Settings tab: bottle settings, and later launch options and runners.
enum GamePageTab: String, CaseIterable {
    case overview, settings

    var title: String {
        switch self {
        case .overview: String(localized: "Overview")
        case .settings: String(localized: "Settings")
        }
    }
}

extension AppModel {
    func bottleURL(_ name: String) -> URL { roots.bottles.appending(path: name) }

    /// The bottle settings of a Windows game in a CrossOver bottle, read from its files.
    func bottleSettings(for game: Game) -> BottleSettings? {
        guard game.runner == .crossOver, let bottle = game.bottle else { return nil }
        return BottleSettings.read(bottle: bottleURL(bottle))
    }

    /// True while a game or another program, such as Steam, is open in the bottle: Wine would write over a
    /// changed registry when it quits. For views: it's as fresh as the last look (`followsOpenBottles`).
    func bottleIsBusy(_ name: String) -> Bool {
        openBottles.contains(name) || running.keys.contains { game($0)?.bottle == name }
    }

    /// The same, looked up now: before changing a bottle.
    func bottleIsBusyNow(_ name: String) -> Bool {
        if WineServer.isRunning(bottleURL(name)) { openBottles.insert(name) } else { openBottles.remove(name) }
        return bottleIsBusy(name)
    }

    func lookAtBottles() async {
        let bottles = Set(library.games.filter { $0.runner == .crossOver }.compactMap(\.bottle)).map { ($0, bottleURL($0)) }
        let open = await Task.detached { Set(bottles.filter { WineServer.isRunning($0.1) }.map(\.0)) }.value
        if open != openBottles { openBottles = open }
    }

    func busyReason(_ bottle: String) -> String {
        String(localized: "Quit what is open in the bottle \(bottle) first, such as Steam or a game.")
    }

    /// The other games in a game's bottle, which a settings change would change too.
    func bottleMates(of game: Game) -> [Game] {
        guard let bottle = game.bottle, game.runner == .crossOver else { return [] }
        return library.games.filter { $0.id != game.id && $0.bottle == bottle && $0.source == .crossOver }
            .sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }

    /// Copies a game's bottle and moves the game to the copy, so its settings change it alone.
    /// The other games found in the copy stay out of the library (Settings › Removed Games).
    func giveOwnBottle(_ id: String) async {
        guard let game = game(id), let bottle = game.bottle else { return }
        if bottleIsBusyNow(bottle) { notices[id] = .didntCopy(busyReason(bottle)); return }
        let name = BottleCopy.name(for: game.title, from: bottle, in: roots.bottles)
        copyingBottle = id
        defer { copyingBottle = nil }
        do {
            try await BottleCopy.copy(bottleURL(bottle), to: bottleURL(name))
        } catch {
            log.post(.error, "Can't copy the bottle \(bottle): \(error.localizedDescription)", source: "Settings")
            notices[id] = .didntCopy(error.localizedDescription)
            return
        }
        log.post(.info, "Copied the bottle \(bottle) to \(name) for \(game.title)", source: "Settings")
        await refresh()
        let newID = id.replacingOccurrences(of: "bottle:\(bottle):", with: "bottle:\(name):")
        guard library.games.contains(where: { $0.id == newID }) else {
            log.post(.error, "\(game.title) wasn't found in the copied bottle \(name)", source: "Settings")
            return
        }
        library.moveGame(from: id, to: newID)
        selectedGameID = newID
        settingsGeneration += 1
    }

    /// Asks AppleGamingWiki (or its cache) how well a game runs, once per game while the app is open.
    func loadCompatibility(_ id: String) async {
        guard compatibility[id] == nil, let title = game(id)?.title else { return }
        compatibilityUnreachable.remove(id)
        switch await compatibilityCache.answer(for: title) {
        case let .found(result): compatibility[id] = .some(result)
        case .missing: compatibility[id] = .some(nil)
        case .unreachable: compatibilityUnreachable.insert(id)
        }
    }

    /// "CrossOver, bottle Steam", or the Wine build the person chose.
    func runnerLabel(_ game: Game) -> String {
        guard let path = game.options.runner, game.runner == .crossOver, game.steamID == nil else { return game.runnerLabel }
        return runners.first { $0.path == path }?.name ?? String(localized: "A runner that isn't installed anymore")
    }

    /// Changes a game's own options (Settings tab): kept in the library, used at the next launch.
    func setOptions(_ id: String, _ change: (inout GameOptions) -> Void) {
        guard let index = library.games.firstIndex(where: { $0.id == id }) else { return }
        change(&library.games[index].options)
    }

    /// Writes a bottle's settings, for a game's Settings tab. False when it couldn't: an alert says why.
    @discardableResult
    func changeBottleSettings(_ id: String, to settings: BottleSettings) -> Bool {
        guard let game = game(id), let bottle = game.bottle else { return false }
        // The Settings tab reads the bottle again either way, so a switch never shows a change that didn't happen.
        defer { settingsGeneration += 1 }
        let title = String(localized: "Hangar couldn't change the settings of \(game.title)")
        if bottleIsBusyNow(bottle) {
            problem = ActionProblem(title: title, reason: busyReason(bottle))
            return false
        }
        do {
            try saveSnapshot(game, reason: .settings)
        } catch {
            problem = ActionProblem(title: title, reason: noSnapshotReason(error))
            return false
        }
        do {
            let changed = try settings.write(bottle: bottleURL(bottle))
            if !changed.isEmpty {
                log.post(.info, "Changed the settings of the bottle \(bottle) for \(game.title): graphics \(settings.graphics.title), MSync \(settings.msync), high resolution \(settings.highResolution), MetalFX \(settings.metalFX), AVX \(settings.avx)", source: "Settings")
            }
            return true
        } catch {
            problem = ActionProblem(title: title, reason: error.localizedDescription)
            log.post(.error, "Can't change the settings of the bottle \(bottle): \(error.localizedDescription)", source: "Settings")
            return false
        }
    }
}
