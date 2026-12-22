import Foundation
import SteamKit
import Testing
@testable import HangarKit

// S-047
@Test func steamsPlaytimeComesFromItsOwnFile() throws {
    let games = SteamScanner.scan(steamRoot: try fixtureRoots().steam).games
    let knight = try #require(games.first { $0.steamID == "367520" })
    #expect(knight.steamPlaytime == 180_000 && knight.steamLastPlayed == Date(timeIntervalSince1970: 1_700_000_000))
    // Never played: Steam writes a day in 1970.
    let stardew = try #require(games.first { $0.steamID == "413150" })
    #expect(stardew.totalPlaytime == 0 && stardew.latestPlayed == nil)
}

@Test func theLastAccountSignedInCountsNotTheOthers() throws {
    let root = try fixtureRoots().steam
    func write(_ minutes: Int, account: UInt32) throws {
        let folder = root.appending(path: "userdata/\(account)/config")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try #""UserLocalConfigStore" { "Software" { "Valve" { "Steam" { "apps" { "7" { "Playtime" "\#(minutes)" } } } } } }"#
            .write(to: folder.appending(path: "localconfig.vdf"), atomically: true, encoding: .utf8)
    }
    try write(5, account: 11)
    try write(90, account: 22)
    #expect(SteamPlaytime.read(Steam(root: root))["7"]?.seconds == 5400.0)
    try SteamFixture(root: root).signIn(steamID: String(76_561_197_960_265_728 + 11))
    #expect(SteamPlaytime.read(Steam(root: root))["7"]?.seconds == 300.0)
}

@Test func hangarsAndSteamsPlaytimeAreNeverAdded() {
    var game = Game(id: "steam:1", title: "A", source: .steam)
    game.playtime = 100
    game.steamPlaytime = 300
    game.lastPlayed = Date(timeIntervalSince1970: 20)
    game.steamLastPlayed = Date(timeIntervalSince1970: 10)
    #expect(game.totalPlaytime == 300 && game.latestPlayed == Date(timeIntervalSince1970: 20))
    #expect(!GameFilter.neverPlayed.matches(game))
}

// S-048
@Test func aGameInstalledAgainGetsItsPlaytimeCoverAndSettingsBack() throws {
    let game = Game(id: "steam:1", title: "A", source: .steam, path: "/s/A")
    var library = LibraryFile()
    library.merge(scanned: [game, Game(id: "steam:2", title: "Untouched", source: .steam)])
    library.games[0].playtime = 500
    library.games[0].options.arguments = "-x"
    library.games[0].customCover = "/c.heic"
    let before = library.games[0]
    library.merge(scanned: [])
    #expect(library.games.isEmpty && library.away.map(\.id) == ["steam:1"])
    // It survives the file too.
    library = try JSONDecoder().decode(LibraryFile.self, from: JSONEncoder().encode(library))
    library.merge(scanned: [game])
    #expect(library.games == [before] && library.away.isEmpty)
}

@Test func gamesInAnUnreadableBottleStay() throws {
    let roots = try fixtureRoots()
    var library = LibraryFile()
    let first = CrossOverScanner.scan(bottles: roots.bottles)
    library.merge(scanned: first.games, unreachable: first.unreachable)
    try FileManager.default.moveItem(at: roots.bottles.appending(path: "Classics/drive_c"), to: roots.bottles.appending(path: "Classics/gone"))
    let second = CrossOverScanner.scan(bottles: roots.bottles)
    #expect(second.notes.contains(.bottleUnreadable(name: "Classics")))
    library.merge(scanned: second.games, unreachable: second.unreachable)
    #expect(library.games.contains { $0.title == "Moonlit Harbor" })
}

@Test func anUnpluggedDriveKeepsOnlyItsOwnGames() {
    var library = LibraryFile(games: [Game(id: "a", title: "A", source: .steam, path: "/Volumes/Data/A"),
                                      Game(id: "b", title: "B", source: .steam, path: "/Volumes/Data 2/B")])
    library.merge(scanned: [], unreachable: ["/Volumes/Data"])
    #expect(library.games.map(\.id) == ["a"])
}

@Test func addingARemovedGameAgainBringsBackItsPlaytime() {
    var library = LibraryFile()
    let game = Game(id: "hand:/a.app", title: "A", source: .addedByHand, path: "/a.app")
    library.add(game)
    library.games[0].playtime = 60
    library.remove(id: game.id)
    library.add(game)
    #expect(library.games.first?.playtime == 60 && library.removed.isEmpty)
}

// S-049
@Test func findsGamesStartedOutsideHangar() {
    let knight = Game(id: "knight", title: "Knight", source: .steam, path: "/S/common/Knight", processHints: ["/S/common/Knight/"])
    let vernal = Game(id: "vernal", title: "Vernal", source: .crossOver, runner: .crossOver, processHints: [#"steamapps\common\Vernal\"#])
    let one = Game(id: "one", title: "One", source: .addedByHand, runner: .crossOver, processHints: [#"\Game.exe"#])
    let two = Game(id: "two", title: "Two", source: .addedByHand, runner: .crossOver, processHints: [#"\Game.exe"#])
    let wine = "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver/lib/wine/wineloader"
    let processes = [
        RunningProcess(pid: 10, path: "/S/common/Knight/knight.app/Contents/MacOS/knight", arguments: []),
        RunningProcess(pid: 11, path: "/S/common/Knight/knight.app/Contents/PlugIns/w.appex/Contents/MacOS/w", arguments: []),
        RunningProcess(pid: 12, path: "/opt/homebrew/bin/vim", arguments: ["vim", "/S/common/Knight/readme.txt"]),
        RunningProcess(pid: 20, path: wine, arguments: [#"C:\Program Files (x86)\Steam\steamapps\common\Vernal\V.exe"#]),
        RunningProcess(pid: 21, path: "/opt/homebrew/bin/vim", arguments: ["vim", #"steamapps\common\Vernal\notes"#]),
        RunningProcess(pid: 30, path: wine, arguments: [#"C:\Game.exe"#]),
    ]
    let games = [knight, vernal, one, two]
    #expect(ProcessList.openGames(games, in: processes) == ["knight": [10], "vernal": [20]])
    #expect(ProcessList.openGames(games, in: processes, ignoring: [10]) == ["vernal": [20]])
}

@Test func timeAsleepIsntPlaytime() {
    let t0 = Date(timeIntervalSince1970: 1000)
    var state = LaunchState(launched: t0)
    _ = LaunchTracker.launched(&state, pid: 7, now: t0, uptime: 500)
    // An hour on the clock, ten minutes awake.
    #expect(LaunchTracker.step(&state, hints: [], processes: [], now: t0.addingTimeInterval(3600), uptime: 1100)
            == .finished(played: 600, quitRightAway: false))
}

@Test func theProcessListIsOnlyReadWhenAGameStartsOrItsProcessesAreGone() {
    var state = LaunchState(launched: Date())
    #expect(LaunchTracker.needsProcessList(state) { _ in true })
    _ = LaunchTracker.launched(&state, pid: 7, now: Date())
    #expect(!LaunchTracker.needsProcessList(state) { $0 == 7 })
    #expect(LaunchTracker.needsProcessList(state) { _ in false })
    #expect(ProcessList.isAlive(getpid()) && !ProcessList.isAlive(0))
}
