import Foundation
import Testing
@testable import HangarKit

private func temporaryFolder() throws -> URL {
    let url = FileManager.default.temporaryDirectory.appending(path: "hangar-safety-\(UUID().uuidString)")
    try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    return url
}

private func setMode(_ mode: Int, _ url: URL) throws {
    try FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path)
}

// FIXLOG 2026-12-22: the copy made before a restore pushed out the backup being restored.
@Test func restoringTheOldestBackupKeepsIt() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "slot.sav")
    let store = SaveBackupStore(root: dir.appending(path: "Backups"))
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for n in 0..<SaveBackupStore.keep {
        try Data("save \(n)".utf8).write(to: file)
        try store.backUp("g", saves: [file], reason: .launch, now: start + Double(n))
    }
    let oldest = try #require(store.list("g").last)
    try Data("the current one".utf8).write(to: file)
    try store.backUp("g", saves: [file], reason: .beforeRestore, keeping: oldest.id, now: start + 100)
    try store.restore(oldest, gameID: "g")
    #expect(try String(contentsOf: file, encoding: .utf8) == "save 0")
    // The next one goes back to ten.
    try store.backUp("g", saves: [file], reason: .launch, now: start + 200)
    #expect(store.list("g").count == SaveBackupStore.keep)
}

@Test func backupsInTheSameSecondKeepTheirOrder() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let file = dir.appending(path: "slot.sav")
    let store = SaveBackupStore(root: dir.appending(path: "Backups"))
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    var made: [String] = []
    for n in 0..<9 {
        try Data("save \(n)".utf8).write(to: file)
        made.append(try #require(try store.backUp("g", saves: [file], reason: .launch, now: start + Double(n) / 10)).id)
    }
    #expect(store.list("g").map(\.id) == made.reversed())
}

@Test func aRestoreMissingAFileChangesNoSave() throws {
    let dir = try temporaryFolder()
    defer { try? FileManager.default.removeItem(at: dir) }
    let files = ["one.sav", "two.sav"].map { dir.appending(path: $0) }
    for file in files { try Data("old".utf8).write(to: file) }
    let store = SaveBackupStore(root: dir.appending(path: "Backups"))
    let backup = try #require(try store.backUp("g", saves: files, reason: .launch))
    for file in files { try Data("current".utf8).write(to: file) }
    try FileManager.default.removeItem(at: store.location(of: backup, gameID: "g").appending(path: backup.items[1].stored))
    #expect(throws: (any Error).self) { try store.restore(backup, gameID: "g") }
    #expect(try files.map { try String(contentsOf: $0, encoding: .utf8) } == ["current", "current"])
    #expect(try FileManager.default.contentsOfDirectory(atPath: dir.path).filter { $0.hasPrefix(".hangar-restore") }.isEmpty)
}

@Test func restoringTheOldestSnapshotKeepsIt() throws {
    let snapshots = SnapshotStore(folder: try temporaryFolder())
    defer { try? FileManager.default.removeItem(at: snapshots.folder) }
    var game = Game(id: "app:/x", title: "X", source: .macApp)
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    for n in 0..<SnapshotStore.keep {
        game.options.arguments = "-\(n)"
        try snapshots.take(game, bottle: nil, reason: .launch, now: start + Double(n))
    }
    let oldest = try #require(snapshots.list(game.id).last)
    game.options.arguments = "-current"
    try snapshots.take(game, bottle: nil, reason: .restore, keeping: oldest.id, now: start + 100)
    #expect(snapshots.list(game.id).contains { $0.id == oldest.id })
}

@Test func aRegistryThatCantBeReadIsNeverReplaced() throws {
    let roots = try fixtureRoots()
    let bottle = roots.bottles.appending(path: "Steam")
    let registry = BottleSettings.userReg(bottle), conf = BottleSettings.conf(bottle)
    let before = try [registry, conf].map { try Data(contentsOf: $0) }
    try setMode(0, registry)
    var settings = BottleSettings.read(bottle: bottle)
    settings.highResolution = true
    settings.graphics = .wined3d
    #expect(throws: BottleFileError.unreadable("user.reg")) { try settings.write(bottle: bottle) }
    var recipe = Recipe(id: "x", title: "X", match: .init(title: "X"))
    recipe.dllOverrides = ["dinput8": "native"]
    #expect(throws: BottleFileError.unreadable("user.reg")) { try recipe.apply(to: Game(id: "x", title: "X", source: .crossOver), bottle: bottle) }
    try setMode(0o644, registry)
    #expect(try [registry, conf].map { try Data(contentsOf: $0) } == before)
    // A bottle without one gets a new registry, as before.
    try FileManager.default.removeItem(at: registry)
    try settings.write(bottle: bottle)
    #expect(BottleSettings.read(bottle: bottle).highResolution)
}

@Test func aSnapshotDoesntNoteAnUnreadableFileAsMissing() throws {
    let roots = try fixtureRoots()
    let bottle = roots.bottles.appending(path: "Steam")
    let registry = BottleSettings.userReg(bottle)
    let snapshots = SnapshotStore(folder: try temporaryFolder())
    try setMode(0, registry)
    #expect(throws: (any Error).self) { try snapshots.take(Game(id: "x", title: "X", source: .crossOver), bottle: bottle, reason: .settings) }
    try setMode(0o644, registry)
    #expect(snapshots.list("x").isEmpty)
}

/// Holds a lock the way Wine's server does, from another process: a process doesn't see its own locks.
private func holdLock(_ file: URL) throws -> Process {
    try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
    let process = Process(), ready = Pipe()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
    process.arguments = ["-I", "-c", "import fcntl,sys\nf=open(sys.argv[1],'w')\nfcntl.lockf(f,fcntl.LOCK_EX)\nprint('held',flush=True)\nsys.stdin.read()", file.path]
    process.standardInput = Pipe()
    process.standardOutput = ready
    try process.run()
    #expect(!ready.fileHandleForReading.availableData.isEmpty)
    return process
}

@Test func aBottleIsOpenWhileWinesServerHoldsItsLock() throws {
    let bottle = try temporaryFolder(), temporary = try temporaryFolder()
    defer { for folder in [bottle, temporary] { try? FileManager.default.removeItem(at: folder) } }
    #expect(!WineServer.isRunning(bottle, temporary: temporary))
    // CrossOver's place, in the bottle, then Wine's, in /tmp.
    for folder in [bottle.appending(path: ".wineserver"), try #require(WineServer.folders(bottle, temporary: temporary).last)] {
        let holder = try holdLock(folder.appending(path: "lock"))
        #expect(WineServer.isRunning(bottle, temporary: temporary))
        holder.terminate()
        holder.waitUntilExit()
        // A lock file left behind by a server that quit isn't an open bottle.
        #expect(!WineServer.isRunning(bottle, temporary: temporary))
    }
}
