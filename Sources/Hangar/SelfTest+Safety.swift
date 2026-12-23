import AppTestKit
import Foundation
import HangarKit

/// Holds a sample bottle's lock from another process, as Wine's server does while Steam is open in it.
final class SampleWineServer {
    private let process = Process()

    init?(bottle: URL) {
        guard Store.isOverridden else { return nil }
        let folder = bottle.appending(path: ".wineserver"), ready = Pipe()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            process.executableURL = URL(fileURLWithPath: "/usr/bin/python3")
            // It ends with this app too: its input closes.
            process.arguments = ["-I", "-c", "import fcntl,sys\nf=open(sys.argv[1],'w')\nfcntl.lockf(f,fcntl.LOCK_EX)\nprint('held',flush=True)\nsys.stdin.read()",
                                 folder.appending(path: "lock").path]
            process.standardInput = Pipe()
            process.standardOutput = ready
            try process.run()
        } catch { return nil }
        guard !ready.fileHandleForReading.availableData.isEmpty else { return nil }
    }

    func quit() {
        process.terminate()
        process.waitUntilExit()
    }
}

/// What the person has is never lost, and a change that fails says so (FIXLOG 2026-12-22), on the sample library.
extension SelfTest {
    static func safetyChecks(_ model: AppModel) async {
        guard ProcessInfo.processInfo.environment["APP_FIXTURES"] != nil else { return }
        func find(_ title: String) -> Game? { model.library.games.first { $0.title == title } }
        func mode(_ mode: Int, _ url: URL) { try? FileManager.default.setAttributes([.posixPermissions: mode], ofItemAtPath: url.path) }
        model.running = [:]
        model.problem = nil

        if let starfall = find("Starfall Arcade") {
            let save = model.roots.home.appending(path: "Library/Application Support/Starfall Arcade/Saves/profile.sav")
            func saved() -> String { (try? String(contentsOf: save, encoding: .utf8)) ?? "missing" }
            // Ten backups, then the oldest goes back.
            for n in 0..<SaveBackupStore.keep {
                try? Data("safety \(n)\n".utf8).write(to: save)
                await model.backUpSaves(starfall.id, reason: .byHand)
            }
            try? Data("current\n".utf8).write(to: save)
            if let oldest = model.backupList(starfall.id).last {
                await model.restoreBackup(oldest, gameID: starfall.id)
                check("the oldest of ten save backups can be restored", saved() == "safety 0\n" && model.problem == nil, saved())
            }
            // No room for the copy made first: nothing changes, and an alert says why.
            try? Data("precious\n".utf8).write(to: save)
            if let newest = model.backupList(starfall.id).first {
                let folder = model.saveBackups.location(of: newest, gameID: starfall.id).deletingLastPathComponent()
                mode(0o555, folder)
                await model.restoreBackup(newest, gameID: starfall.id)
                check("a restore stops when the current saves can't be backed up", saved() == "precious\n" && model.problem != nil, saved())
                model.problem = nil
                await model.backUpNow(starfall.id)
                check("Back Up Now says when it fails", model.problem != nil)
                mode(0o755, folder)
                model.problem = nil
            }
        }

        if let kynseed = find("Kynseed"), let name = kynseed.bottle, var settings = model.bottleSettings(for: kynseed) {
            let bottle = model.bottleURL(name)
            // The oldest of twenty snapshots.
            for n in 0..<(SnapshotStore.keep + 1) {
                model.setOptions(kynseed.id) { $0.arguments = "-safety \(n)" }
                model.takeSnapshot(kynseed.id, reason: .launch)
            }
            model.setOptions(kynseed.id) { $0.arguments = "-current" }
            if let oldest = model.snapshotList(kynseed.id).last(where: { $0.worked == nil }) {
                let restored = model.restore(oldest)
                check("the oldest snapshot can be restored", restored && model.game(kynseed.id)?.options.arguments == oldest.options.arguments,
                      model.game(kynseed.id)?.options.arguments ?? "")
            }
            model.setOptions(kynseed.id) { $0.arguments = "" }

            settings = model.bottleSettings(for: kynseed) ?? settings
            let before = settings
            settings.highResolution.toggle()
            let registry = BottleSettings.userReg(bottle)
            let content = try? Data(contentsOf: registry)
            mode(0, registry)
            let changed = model.changeBottleSettings(kynseed.id, to: settings)
            mode(0o644, registry)
            check("a registry that can't be read is left alone, and an alert says so",
                  !changed && model.problem != nil && content != nil && (try? Data(contentsOf: registry)) == content)
            model.problem = nil

            if let steam = SampleWineServer(bottle: bottle) {
                await model.lookAtBottles()
                check("a bottle with Steam open counts as open", model.bottleIsBusy(name) && model.running.isEmpty)
                check("its settings don't change meanwhile, and an alert says why", !model.changeBottleSettings(kynseed.id, to: settings)
                      && model.bottleSettings(for: kynseed) == before && model.problem?.reason == model.busyReason(name))
                model.problem = nil
                steam.quit()
                check("once Steam quits they do", model.changeBottleSettings(kynseed.id, to: settings) && model.bottleSettings(for: kynseed) == settings
                      && !model.bottleIsBusy(name))
                model.changeBottleSettings(kynseed.id, to: before)
            } else {
                check("the sample Wine server starts", false)
            }
        }
    }
}
