import Foundation
import Testing
@testable import HangarKit

/// Against the real Steam store and TheGamesDB, only when asked:
///   HANGAR_LIVE_TGDB_KEY=<key> swift test --filter LiveDetails
private let liveKey = ProcessInfo.processInfo.environment["HANGAR_LIVE_TGDB_KEY"]

@Test(.enabled(if: liveKey != nil)) func liveDetailsFromSteamAndTheGamesDB() async throws {
    let folder = FileManager.default.temporaryDirectory.appending(path: "hangar-live-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = GameDetailsCache(folder: folder, key: liveKey)
    let steam = try #require(await cache.details(steamID: "367520", language: "french"))
    #expect(steam.developers == ["Team Cherry"])
    #expect(!steam.summary.isEmpty && !steam.genres.isEmpty)
    let tgdb = try #require(await cache.details(title: "Hollow Knight", mac: false))
    #expect(tgdb.source == .theGamesDB)
    #expect(tgdb.developers.contains("Team Cherry"))
    #expect(!tgdb.genres.isEmpty)
    let pcgw = GameDataCache(folder: folder.appending(path: "pcgw"))
    let data = try #require(await pcgw.data(for: "Hollow Knight"))
    #expect(data.entries(isWindows: false, onSteam: true).contains { $0.kind == .saves })
    print("LIVE pcgw:", data.entries.filter { $0.kind == .saves }.map(\.platform))
    print("LIVE steam:", steam.genres, steam.releaseText ?? "-", "| tgdb:", tgdb.developers, tgdb.publishers, tgdb.genres, tgdb.releaseDate.map { "\($0)" } ?? "-")
}

/// AppleGamingWiki for real: exact titles, a title written differently, and a game with no page.
@Test(.enabled(if: liveKey != nil)) func liveAppleGamingWikiFindsPages() async {
    let folder = FileManager.default.temporaryDirectory.appending(path: "HangarLiveAGW-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = CompatibilityCache(folder: folder, search: CompatibilityCache.networkSearch, history: CompatibilityCache.networkHistory)
    #expect(await cache.compatibility(for: "Bloodstained: Ritual of the Night")?.entries.contains { $0.since != nil } == true)
    #expect(await cache.compatibility(for: "Baldur's Gate 3")?.entries.isEmpty == false)
    #expect(await cache.compatibility(for: "Stardew Valley")?.entries.isEmpty == false)
    #expect(await cache.compatibility(for: "HOLLOW KNIGHT")?.page == "Hollow_Knight")
    #expect(await cache.compatibility(for: "Blue Prince") == nil)
}

/// Steam's platforms and the Mac App Store for real: Blue Prince has a Mac version on both.
@Test(.enabled(if: liveKey != nil)) func liveMacVersionFromSteamAndTheAppStore() async {
    let folder = FileManager.default.temporaryDirectory.appending(path: "HangarLiveMac-\(UUID().uuidString)")
    defer { try? FileManager.default.removeItem(at: folder) }
    let cache = GameDetailsCache(folder: folder)
    #expect(await cache.details(steamID: "1569580", language: "english")?.hasMacVersion == true)
    #expect(await cache.appStore(title: "Blue Prince", country: "ca")?.bundleID == "com.rawfury.blueprince")
}
