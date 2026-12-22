import Foundation
import SteamKit

/// What Steam counted for a game, on every computer the account played on (S-047).
public struct SteamPlay: Sendable, Equatable {
    public var seconds: TimeInterval
    public var lastPlayed: Date?
}

/// Playtime from Steam's own file, userdata/<account>/config/localconfig.vdf: no network, no key.
/// UserLocalConfigStore › Software › Valve › Steam › apps › <app id> › Playtime (minutes), LastPlayed (Unix time).
public enum SteamPlaytime {
    /// By app id, for the account that signed in last; without one that has a folder, the most any account played.
    public static func read(_ steam: Steam) -> [String: SteamPlay] {
        var folders = steam.userdataFolders()
        if let account = steam.users().first?.accountID, let own = folders.first(where: { $0.lastPathComponent == String(account) }) {
            folders = [own]
        }
        var result: [String: SteamPlay] = [:]
        for folder in folders {
            guard let file = KeyValues.read(folder.appending(path: "config/localconfig.vdf")) else { continue }
            for (id, play) in plays(file) {
                let other = result[id]
                result[id] = SteamPlay(seconds: max(play.seconds, other?.seconds ?? 0),
                                       lastPlayed: [play.lastPlayed, other?.lastPlayed].compactMap(\.self).max())
            }
        }
        return result
    }

    static func plays(_ file: KeyValues) -> [String: SteamPlay] {
        let apps = file["UserLocalConfigStore"]?["Software"]?["Valve"]?["Steam"]?["apps"]
        var result: [String: SteamPlay] = [:]
        for (id, app) in apps?.pairs ?? [] {
            let minutes = max(app["Playtime"]?.int ?? 0, 0)
            // Steam writes 0 or a day in 1970 for "never".
            let last = app["LastPlayed"]?.int64.flatMap { $0 > 1_000_000_000 ? Date(timeIntervalSince1970: TimeInterval($0)) : nil }
            if minutes > 0 || last != nil { result[id] = SteamPlay(seconds: TimeInterval(minutes) * 60, lastPlayed: last) }
        }
        return result
    }
}

extension Game {
    /// The same game with what Steam counted for it.
    func counted(by plays: [String: SteamPlay]) -> Game {
        guard let play = steamID.flatMap({ plays[$0] }) else { return self }
        var game = self
        game.steamPlaytime = play.seconds
        game.steamLastPlayed = play.lastPlayed
        return game
    }
}
