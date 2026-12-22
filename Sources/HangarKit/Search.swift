import Foundation

/// Finds games by part of their name: words in any order ("knight hollow"), and initials ("bg3").
public enum GameSearch {
    public static func matches(_ query: String, title: String) -> Bool {
        matches(words(query), title: title)
    }

    private static func matches(_ tokens: [String], title: String) -> Bool {
        guard !tokens.isEmpty else { return true }
        let titleWords = words(title)
        let joined = titleWords.joined()
        let initials = String(titleWords.compactMap(\.first))
        return tokens.allSatisfy { token in
            titleWords.contains { $0.hasPrefix(token) } || joined.contains(token) || initials.contains(token)
        }
    }

    /// The games a query finds, in the same order. Reads the query once, not once per game.
    public static func filter(_ games: [Game], by query: String) -> [Game] {
        let tokens = words(query)
        return tokens.isEmpty ? games : games.filter { matches(tokens, title: $0.title) }
    }

    /// Lowercased words without accents or punctuation; "Baldur's" is one word, "baldurs".
    static func words(_ text: String) -> [String] {
        let folded = text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
            .replacingOccurrences(of: "'", with: "").replacingOccurrences(of: "’", with: "")
        return folded.components(separatedBy: CharacterSet.alphanumerics.inverted).filter { !$0.isEmpty }
    }
}

public enum GameSort: String, Sendable, CaseIterable {
    case name, recentlyPlayed, playtime

    public func sorted(_ games: [Game]) -> [Game] {
        let byName: (Game, Game) -> Bool = { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        switch self {
        case .name:
            return games.sorted(by: byName)
        case .recentlyPlayed:
            return games.sorted { a, b in
                switch (a.latestPlayed, b.latestPlayed) {
                case let (x?, y?): x == y ? byName(a, b) : x > y
                case (.some, nil): true
                case (nil, .some): false
                case (nil, nil): byName(a, b)
                }
            }
        case .playtime:
            return games.sorted { $0.totalPlaytime == $1.totalPlaytime ? byName($0, $1) : $0.totalPlaytime > $1.totalPlaytime }
        }
    }
}

/// "3 h 20 min", "45 min", in English and French alike.
public enum PlaytimeText {
    public static func short(_ seconds: TimeInterval) -> String {
        let minutes = Int(seconds / 60)
        if minutes < 60 { return "\(max(minutes, seconds > 0 ? 1 : 0)) min" }
        let rest = minutes % 60
        return rest == 0 ? "\(minutes / 60) h" : "\(minutes / 60) h \(rest) min"
    }
}
