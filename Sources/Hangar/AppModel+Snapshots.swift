import Foundation
import HangarKit

/// Snapshots of a game's settings and bottle files: taken before changes and launches, restored on request.
extension AppModel {
    /// "CrossOver 26.3", "Wine Stable 10.0", or nil for a Mac game.
    func runnerVersion(_ game: Game) -> String? {
        let runner: InstalledRunner?
        if let path = game.options.runner, game.runner == .crossOver, game.steamID == nil {
            runner = runners.first { $0.path == path }
        } else if game.runner == .crossOver {
            runner = runners.first { $0.kind == .crossOver }
        } else {
            runner = nil
        }
        return runner.map { r in r.version.map { "\(r.name) \($0)" } ?? r.name }
    }

    /// Saves the game's settings and bottle files. Returns nil (and logs why) when it can't: a launch goes on without.
    @discardableResult
    func takeSnapshot(_ id: String, reason: SettingsSnapshot.Reason) -> SettingsSnapshot? {
        guard let game = game(id) else { return nil }
        return try? saveSnapshot(game, reason: reason)
    }

    /// The same before a change, which stops when it throws. `keeping` is the snapshot about to be restored.
    @discardableResult
    func saveSnapshot(_ game: Game, reason: SettingsSnapshot.Reason, extraFiles: [String] = [], detail: String? = nil,
                      keeping: SettingsSnapshot.ID? = nil) throws -> SettingsSnapshot {
        let bottle = game.runner == .crossOver ? game.bottle.map(bottleURL) : nil
        do {
            let snapshot = try snapshots.take(game, bottle: bottle, extraFiles: extraFiles, reason: reason, detail: detail,
                                              runner: runnerVersion(game), keeping: keeping)
            snapshotGeneration += 1
            return snapshot
        } catch {
            log.post(.error, "Can't save a snapshot of \(game.title): \(error.localizedDescription)", source: "Snapshots")
            throw error
        }
    }

    func noSnapshotReason(_ error: Error) -> String {
        String(localized: "Hangar couldn't save a snapshot first, so it changed nothing. \(error.localizedDescription)")
    }

    func snapshotList(_ id: String) -> [SettingsSnapshot] {
        _ = snapshotGeneration
        return snapshots.list(id)
    }

    /// "It Worked" after a game ran: labels the snapshot taken when it started.
    func markWorked(_ id: String) {
        notices[id] = nil
        guard let snapshot = launchSnapshots[id] ?? snapshots.list(id).first else { return }
        do {
            try snapshots.markWorked(snapshot)
            snapshotGeneration += 1
            log.post(.info, "\(game(id)?.title ?? id) worked with the snapshot of \(snapshot.date.formatted())", source: "Snapshots")
        } catch {
            log.post(.error, "Can't label the snapshot: \(error.localizedDescription)", source: "Snapshots")
        }
    }

    /// Puts a game's settings and bottle files back. The current ones are saved first, so this can be undone.
    /// False when it couldn't: an alert says why.
    @discardableResult
    func restore(_ snapshot: SettingsSnapshot) -> Bool {
        guard let game = game(snapshot.gameID) else { return false }
        let title = String(localized: "Hangar couldn't restore the snapshot of \(game.title)")
        if game.runner == .crossOver, let bottle = snapshot.bottle ?? game.bottle, bottleIsBusyNow(bottle) {
            problem = ActionProblem(title: title, reason: busyReason(bottle))
            return false
        }
        defer { settingsGeneration += 1; snapshotGeneration += 1 }
        do {
            try saveSnapshot(game, reason: .restore, extraFiles: snapshot.files.map(\.path), keeping: snapshot.id)
        } catch {
            problem = ActionProblem(title: title, reason: noSnapshotReason(error))
            return false
        }
        let bottle = game.runner == .crossOver ? (snapshot.bottle ?? game.bottle).map(bottleURL) : nil
        do {
            let options = try snapshots.restore(snapshot, bottle: bottle)
            setOptions(game.id) { $0 = options }
            log.post(.info, "Restored \(game.title) to the snapshot of \(snapshot.date.formatted())", source: "Snapshots")
            return true
        } catch {
            problem = ActionProblem(title: title, reason: error.localizedDescription)
            log.post(.error, "Can't restore \(game.title): \(error.localizedDescription)", source: "Snapshots")
            return false
        }
    }
}

extension SettingsSnapshot {
    /// "Worked on 12 Nov 2026" or "24 Nov 2026 at 14:05".
    var title: String {
        if let worked {
            return String(localized: "Worked on \(worked.formatted(date: .abbreviated, time: .omitted))")
        }
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    var reasonText: String {
        switch reason {
        case .settings: String(localized: "Before changing settings")
        case .launch: String(localized: "Before playing")
        case .recipe: String(localized: "Before applying \(detail ?? "a recipe")")
        case .restore: String(localized: "Before restoring an earlier snapshot")
        }
    }
}
