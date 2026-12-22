import AppTestKit
import Foundation
import HangarKit
import ProcessKit

extension SelfTest {
    /// M8: the library keeps up.
    static func m8Checks(_ model: AppModel) async {
        guard ProcessInfo.processInfo.environment["APP_FIXTURES"] != nil else { return }
        model.running = [:]
        func find(_ title: String) -> Game? { model.library.games.first { $0.title == title } }

        // S-047
        let knight = find("Hollow Knight")
        check("S-047 Steam's playtime shows", knight?.totalPlaytime == 180_000 && knight?.latestPlayed != nil, "\(knight?.totalPlaytime ?? -1)")

        // S-048: Tiny Tactics is uninstalled, then installed again.
        let folder = model.roots.appFolders[0]
        let app = folder.appending(path: "Games/Tiny Tactics.app"), aside = Store.runFile("Tiny Tactics.app")
        if let index = model.library.games.firstIndex(where: { $0.title == "Tiny Tactics" }) {
            model.library.games[index].playtime = 4321
            model.library.games[index].options.arguments = "-tiny"
            try? FileManager.default.moveItem(at: app, to: aside)
            await model.refresh()
            check("S-048 an uninstalled game leaves the library", find("Tiny Tactics") == nil)
            try? FileManager.default.moveItem(at: aside, to: app)
            // S-050: coming back to Hangar finds it, but not right after a scan.
            model.refreshIfOld()
            check("S-050 coming back at once doesn't scan again", !model.isScanning && find("Tiny Tactics") == nil)
            model.refreshIfOld(now: Date().addingTimeInterval(AppModel.scanAge + 1))
            await check("S-050 coming back later finds a new game", within: .seconds(5)) { find("Tiny Tactics") != nil }
            check("S-048 installed again, it has its playtime and settings", find("Tiny Tactics")?.playtime == 4321 && find("Tiny Tactics")?.options.arguments == "-tiny")
        } else {
            check("S-048 Tiny Tactics is there", false)
        }

        // S-049: Starfall Arcade, started the way the Dock would, not by Hangar.
        guard let starfall = find("Starfall Arcade") else { check("S-049 Starfall Arcade is there", false); return }
        let program = URL(fileURLWithPath: starfall.path).appending(path: "Contents/MacOS/run")
        let process = Process()
        process.executableURL = program
        do { try process.run() } catch { check("S-049 the sample game opens", false, error.localizedDescription); return }
        await model.followOpenGames([RunningProcess(pid: process.processIdentifier, path: program.path, arguments: [])])
        check("S-049 a game started outside Hangar shows as running", model.running[starfall.id]?.startedElsewhere == true)
        try? await Task.sleep(for: .seconds(3))
        check("S-049 it stays running while it plays", model.running[starfall.id] != nil)
        model.stop(starfall.id)
        await check("S-049 it ends when the game quits", within: .seconds(10)) { model.running[starfall.id] == nil }
        let after = find("Starfall Arcade")
        check("S-049 its playtime counts", (after?.playtime ?? 0) > starfall.playtime + 2 && after?.sessions.count == starfall.sessions.count + 1,
              "\(starfall.playtime) → \(after?.playtime ?? 0)")
        check("S-049 it isn't one of Hangar's launches", after?.launches == starfall.launches && model.notices[starfall.id] == nil)

        // Hangar quits while a game plays on.
        model.running[starfall.id] = LaunchState(phase: .running, launched: Date(), started: Date().addingTimeInterval(-600))
        model.countRunningGames()
        check("S-049 quitting Hangar keeps the time played so far", (find("Starfall Arcade")?.playtime ?? 0) >= (after?.playtime ?? 0) + 600)
    }
}
