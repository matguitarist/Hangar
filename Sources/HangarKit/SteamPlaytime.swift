import SteamKit

extension Game {
    /// The same game with what Steam counted for it, on every computer the account played on (S-047).
    func counted(by plays: [String: SteamPlaytime]) -> Game {
        guard let play = steamID.flatMap({ plays[$0] }) else { return self }
        var game = self
        game.steamPlaytime = play.seconds
        game.steamLastPlayed = play.lastPlayed
        return game
    }
}
