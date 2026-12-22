import FileKit
import Foundation

/// Where Hangar found a game.
public enum GameSource: String, Codable, Sendable, CaseIterable {
    case steam, crossOver, macApp, addedByHand
    /// Installed by Heroic: Epic, GOG, or added to Heroic by hand (S-036).
    case heroic
}

/// What runs a game.
public enum RunnerKind: String, Codable, Sendable {
    /// A Mac app, started with open.
    case native
    /// A Windows program in a CrossOver bottle.
    case crossOver
    /// A Windows program run by a Wine build in a prefix of its own.
    case wine
    /// A Windows program run by Apple's Game Porting Toolkit in a prefix of its own.
    case gamePortingToolkit
    /// MacRunner, found on the Runners page.
    case macRunner
    /// A Windows game Heroic installed, started through Heroic with its own Wine settings (S-036).
    case heroic
}

/// A game in the library: a Mac app, a Steam game, or a Windows program in a bottle.
/// Every field after source has a default, so older libraries still open.
public struct Game: Codable, Sendable, Identifiable, Hashable {
    /// Stable across scans: the source and the store id or path.
    public var id: String
    public var title: String
    public var source: GameSource
    public var runner: RunnerKind = .native
    /// The Steam app id, for Steam games (on the Mac or in a bottle).
    public var steamID: String?
    /// The game's folder or .app on this Mac.
    public var path: String = ""
    /// For a Windows game: what to run, as a Windows path ("C:/…/Game.exe") or a shortcut to start.
    public var exe: String?
    /// For a Windows game: start it with wine --start (a .lnk shortcut) instead of --cx-app.
    public var startsShortcut: Bool = false
    /// The CrossOver bottle a Windows game lives in.
    public var bottle: String?
    /// Words that find the game's own process in the process list (its folder, its exe name).
    public var processHints: [String] = []
    /// Seconds played from Hangar.
    public var playtime: TimeInterval = 0
    public var lastPlayed: Date?
    /// Seconds played and the last time, as Steam counts them on every computer (S-047). Read again by each scan.
    public var steamPlaytime: TimeInterval = 0
    public var steamLastPlayed: Date?
    /// Each time it was played from Hangar, oldest first (S-044).
    public var sessions: [PlaySession] = []
    /// How the last launch went, and how many launches there were (S-045).
    public var lastLaunch: LaunchRecord?
    public var launches = 0
    /// An image the person chose, or nil for the automatic cover.
    public var customCover: String?
    public var added: Date = Date(timeIntervalSince1970: 0)
    /// What the person set on the game's Settings tab.
    public var options = GameOptions()
    /// For a game Heroic installed: how Heroic names it (S-036).
    public var heroic: HeroicGame?

    public init(id: String, title: String, source: GameSource, runner: RunnerKind = .native,
                steamID: String? = nil, path: String = "", exe: String? = nil, bottle: String? = nil,
                processHints: [String] = []) {
        self.id = id
        self.title = title
        self.source = source
        self.runner = runner
        self.steamID = steamID
        self.path = path
        self.exe = exe
        self.bottle = bottle
        self.processHints = processHints
    }

    enum CodingKeys: String, CodingKey {
        case id, title, source, runner, steamID, path, exe, startsShortcut, bottle, processHints
        case playtime, lastPlayed, customCover, added, options, heroic, sessions, lastLaunch, launches
        case steamPlaytime, steamLastPlayed
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        source = try c.decodeIfPresent(GameSource.self, forKey: .source) ?? .addedByHand
        runner = try c.decodeIfPresent(RunnerKind.self, forKey: .runner) ?? .native
        steamID = try c.decodeIfPresent(String.self, forKey: .steamID)
        path = try c.decodeIfPresent(String.self, forKey: .path) ?? ""
        exe = try c.decodeIfPresent(String.self, forKey: .exe)
        startsShortcut = try c.decodeIfPresent(Bool.self, forKey: .startsShortcut) ?? false
        bottle = try c.decodeIfPresent(String.self, forKey: .bottle)
        processHints = try c.decodeIfPresent([String].self, forKey: .processHints) ?? []
        playtime = try c.decodeIfPresent(TimeInterval.self, forKey: .playtime) ?? 0
        lastPlayed = try c.decodeIfPresent(Date.self, forKey: .lastPlayed)
        customCover = try c.decodeIfPresent(String.self, forKey: .customCover)
        added = try c.decodeIfPresent(Date.self, forKey: .added) ?? Date(timeIntervalSince1970: 0)
        options = try c.decodeIfPresent(GameOptions.self, forKey: .options) ?? GameOptions()
        heroic = try c.decodeIfPresent(HeroicGame.self, forKey: .heroic)
        sessions = try c.decodeIfPresent([PlaySession].self, forKey: .sessions) ?? []
        lastLaunch = try c.decodeIfPresent(LaunchRecord.self, forKey: .lastLaunch)
        launches = try c.decodeIfPresent(Int.self, forKey: .launches) ?? 0
        steamPlaytime = try c.decodeIfPresent(TimeInterval.self, forKey: .steamPlaytime) ?? 0
        steamLastPlayed = try c.decodeIfPresent(Date.self, forKey: .steamLastPlayed)
    }

    /// What the person did with the game, which a rescan or a move to its own bottle keeps.
    /// Every new field of that kind goes here, so no caller forgets one.
    public mutating func keepPersonalData(from other: Game) {
        playtime = other.playtime
        lastPlayed = other.lastPlayed
        sessions = other.sessions
        lastLaunch = other.lastLaunch
        launches = other.launches
        customCover = other.customCover
        options = other.options
        added = other.added
        // A scan's own answer from Steam wins; without one (Steam signed out, its file gone), the last one stays.
        if steamPlaytime == 0 { steamPlaytime = other.steamPlaytime }
        if steamLastPlayed == nil { steamLastPlayed = other.steamLastPlayed }
    }

    /// The playtime people see. Steam also counts the plays Hangar starts through it, so the two are
    /// never added: the higher one is the total.
    public var totalPlaytime: TimeInterval { max(playtime, steamPlaytime) }

    /// The last time it was played, from Hangar or anywhere Steam saw it.
    public var latestPlayed: Date? { [lastPlayed, steamLastPlayed].compactMap(\.self).max() }

    /// True when the person did something with the game that would be lost with its entry.
    var hasPersonalData: Bool {
        playtime > 0 || lastPlayed != nil || launches > 0 || customCover != nil || options != GameOptions()
    }

    /// A Windows game (one that runs through a runner other than Mac).
    public var isWindows: Bool { runner != .native }

    /// A game Heroic runs: its Wine settings live in Heroic, not in a CrossOver bottle.
    public var isHeroic: Bool { heroic != nil }
}

/// A game's own settings, kept across scans. Every field has a default, so older libraries open.
public struct GameOptions: Codable, Sendable, Hashable {
    /// Metal's performance HUD over the game (MTL_HUD_ENABLED=1).
    public var metalHUD = false
    /// Launch arguments as typed, split like a shell would ("-windowed -name 'Big Map'").
    public var arguments = ""
    /// Environment variables the person added.
    public var variables: [EnvironmentVariable] = []
    /// For a Windows program: another exe to run, as a Windows path.
    public var exe: String?
    /// For a Windows program: a Wine build or Game Porting Toolkit to run it with (its path on the
    /// Runners page) instead of CrossOver. Nil runs it in its bottle.
    public var runner: String?
    /// Other settings on battery (S-025); nil uses the same settings everywhere.
    public var battery: BatteryProfile?
    /// A frame rate limit for DXVK games (S-038): nil none, 0 the display's rate.
    public var frameCap: Int?

    public init(metalHUD: Bool = false, arguments: String = "", variables: [EnvironmentVariable] = [], exe: String? = nil) {
        self.metalHUD = metalHUD
        self.arguments = arguments
        self.variables = variables
        self.exe = exe
    }

    enum CodingKeys: String, CodingKey { case metalHUD, arguments, variables, exe, runner, battery, frameCap }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        metalHUD = try c.decodeIfPresent(Bool.self, forKey: .metalHUD) ?? false
        arguments = try c.decodeIfPresent(String.self, forKey: .arguments) ?? ""
        variables = try c.decodeIfPresent([EnvironmentVariable].self, forKey: .variables) ?? []
        exe = try c.decodeIfPresent(String.self, forKey: .exe)
        runner = try c.decodeIfPresent(String.self, forKey: .runner)
        battery = try c.decodeIfPresent(BatteryProfile.self, forKey: .battery)
        frameCap = try c.decodeIfPresent(Int.self, forKey: .frameCap)
    }

    /// The environment variables a launch adds.
    public var environment: [String: String] {
        var env: [String: String] = [:]
        if metalHUD { env["MTL_HUD_ENABLED"] = "1" }
        for variable in variables {
            let name = variable.name.trimmingCharacters(in: .whitespaces)
            if !name.isEmpty { env[name] = variable.value }
        }
        return env
    }

    /// The launch arguments, one per word.
    public var argumentList: [String] { ShellWords.split(arguments) }
}

/// NAME=value for a launch.
public struct EnvironmentVariable: Codable, Sendable, Hashable, Identifiable {
    public var id = UUID()
    public var name: String
    public var value: String

    public init(name: String, value: String) {
        self.name = name
        self.value = value
    }
}

/// Splits typed launch arguments the way a shell does: spaces separate words,
/// quotes keep spaces, a backslash keeps the next character.
public enum ShellWords {
    public static func split(_ text: String) -> [String] {
        var words: [String] = []
        var word = ""
        var inWord = false
        var quote: Character?
        var escaped = false
        for c in text {
            if escaped { word.append(c); escaped = false; inWord = true; continue }
            if c == "\\", quote != "'" { escaped = true; inWord = true; continue }
            if let q = quote {
                if c == q { quote = nil } else { word.append(c) }
                continue
            }
            if c == "\"" || c == "'" { quote = c; inWord = true; continue }
            if c.isWhitespace {
                if inWord { words.append(word); word = ""; inWord = false }
                continue
            }
            word.append(c)
            inWord = true
        }
        if inWord { words.append(word) }
        return words
    }
}

/// A list of games the person makes.
public struct GameCollection: Codable, Sendable, Identifiable, Hashable {
    public var id: UUID
    public var name: String
    public var gameIDs: [String]

    public init(id: UUID = UUID(), name: String, gameIDs: [String] = []) {
        self.id = id
        self.name = name
        self.gameIDs = gameIDs
    }
}

/// Everything Hangar saves: library.json.
public struct LibraryFile: Codable, Sendable, Equatable {
    public var games: [Game] = []
    public var collections: [GameCollection] = []
    /// Games the person removed; a scan doesn't bring them back.
    public var removed: [Game] = []
    /// Games a scan no longer finds (uninstalled, or not on this Mac yet after an import), kept for
    /// what the person did with them. They come back with it when a scan finds them again (S-048).
    public var away: [Game] = []
    /// A Steam folder the person chose, when Steam isn't in its usual place.
    public var steamFolder: String?

    public init(games: [Game] = [], collections: [GameCollection] = [], removed: [Game] = [], steamFolder: String? = nil) {
        self.games = games
        self.collections = collections
        self.removed = removed
        self.steamFolder = steamFolder
    }

    enum CodingKeys: String, CodingKey { case games, collections, removed, away, steamFolder }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        games = try c.decodeIfPresent([Game].self, forKey: .games) ?? []
        collections = try c.decodeIfPresent([GameCollection].self, forKey: .collections) ?? []
        removed = try c.decodeIfPresent([Game].self, forKey: .removed) ?? []
        away = try c.decodeIfPresent([Game].self, forKey: .away) ?? []
        steamFolder = try c.decodeIfPresent(String.self, forKey: .steamFolder)
    }

    /// library.json as Hangar has always written it: ISO 8601 dates, indented, sorted keys.
    public static func file(at url: URL) -> JSONFile<LibraryFile> {
        JSONFile(url, dates: .iso8601, pretty: true)
    }

    /// Folds a scan into the library: new games join, found games get fresh paths but keep
    /// what the person did (playtime, cover), games added by hand stay, removed games stay out.
    /// Games a scan no longer finds leave the library (an app moved to the Trash); what the person did
    /// with them waits in `away` until they're installed again.
    /// Games under an unreachable folder (an unplugged drive) stay, so they come back with the drive.
    public mutating func merge(scanned: [Game], unreachable: [String] = [], now: Date = Date()) {
        let removedIDs = Set(removed.map(\.id))
        let old = Dictionary(games.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        var seen = Set<String>()
        var result: [Game] = []
        for var game in scanned where !removedIDs.contains(game.id) && seen.insert(game.id).inserted {
            if let previous = old[game.id] {
                game.keepPersonalData(from: previous)
            } else if let index = away.firstIndex(where: { $0.id == game.id }) {
                game.keepPersonalData(from: away.remove(at: index))
            } else {
                game.added = now
            }
            result.append(game)
        }
        for game in games where !seen.contains(game.id) {
            if game.source == .addedByHand || unreachable.contains(where: { Self.isInside(game.path, folder: $0) }) {
                result.append(game)
            } else if game.hasPersonalData {
                away.removeAll { $0.id == game.id }
                away.append(game)
            }
        }
        games = result
    }

    /// "/Volumes/Data/x" is inside "/Volumes/Data", "/Volumes/Data 2/x" isn't.
    static func isInside(_ path: String, folder: String) -> Bool {
        !folder.isEmpty && (path == folder || path.hasPrefix(folder.hasSuffix("/") ? folder : folder + "/"))
    }

    /// Adds a game by hand. Returns the game already in the library when the path is known.
    @discardableResult
    public mutating func add(_ game: Game, now: Date = Date()) -> Game {
        if let existing = games.first(where: { $0.path == game.path && $0.exe == game.exe }) { return existing }
        var game = game
        // Added again after it was removed: its playtime, cover and settings come back too.
        if let before = removed.first(where: { $0.id == game.id }) { game.keepPersonalData(from: before) }
        game.added = now
        removed.removeAll { $0.id == game.id }
        games.append(game)
        return game
    }

    /// Takes a game out of the library; its files stay on disk.
    public mutating func remove(id: String) {
        guard let index = games.firstIndex(where: { $0.id == id }) else { return }
        removed.removeAll { $0.id == id }
        removed.append(games.remove(at: index))
    }

    /// After a game's bottle was copied for it (S-011): the copy's entry takes over what the person
    /// did with the game (playtime, cover, options, collections); the old entry and the other games
    /// found in the copy leave the library (Settings › Removed Games).
    public mutating func moveGame(from oldID: String, to newID: String) {
        guard let old = games.first(where: { $0.id == oldID }), let index = games.firstIndex(where: { $0.id == newID }) else { return }
        games[index].keepPersonalData(from: old)
        for c in collections.indices {
            collections[c].gameIDs = collections[c].gameIDs.map { $0 == oldID ? newID : $0 }
        }
        let bottle = games[index].bottle
        for other in games where other.bottle == bottle && other.id != newID { remove(id: other.id) }
        remove(id: oldID)
    }

    /// Brings a removed game back.
    public mutating func restore(id: String) {
        guard let index = removed.firstIndex(where: { $0.id == id }) else { return }
        games.append(removed.remove(at: index))
    }
}
