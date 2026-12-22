import AppKit
import Foundation
import HangarKit
import ProcessKit
import SwiftUI

/// Playing: start a game, follow it until it quits, stop it, and count its playtime.
extension LaunchError {
    var reason: String {
        switch self {
        case .crossOverMissing: String(localized: "CrossOver isn't installed.")
        case .runnerMissing: String(localized: "Its runner isn't installed anymore.")
        case .filesMissing: String(localized: "The game's files aren't at this location anymore.")
        case .noBottle: String(localized: "It has no bottle.")
        case .heroicMissing: String(localized: "Heroic isn't installed.")
        }
    }
}

extension AppModel {
    /// Starts a game through its runner. Running and playtime then follow its own process.
    /// A Steam game in a signed-out bottle asks to sign in first, unless the person plays anyway (S-037).
    func play(_ id: String, anyway: Bool = false) {
        guard let game = game(id), running[id] == nil else { return }
        notices[id] = nil
        if !anyway, needsSteamSignIn(game), let bottle = game.bottle {
            notices[id] = .signInFirst(bottle)
            log.post(.warning, "\(game.title) waits: Steam in the bottle \(bottle) is signed out", source: "Launch")
            return
        }
        var plan: LaunchPlan
        let battery: BatteryProfile?
        do {
            (plan, battery) = try launchPlan(for: game)
        } catch {
            let reason = error.reason
            notices[id] = .didntStart(reason)
            recordLaunch(id, .didntStart)
            log.post(.error, "\(game.title) didn't start: \(reason)", source: "Launch")
            return
        }
        if game.isWindows {
            // Wine's messages go to the game's own log, read if it quits within a minute (S-024).
            let wineLog = wineLogURL(id)
            try? FileManager.default.createDirectory(at: wineLog.deletingLastPathComponent(), withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: wineLog)
            plan = plan.loggingWine(to: wineLog)
        }
        if let snapshot = takeSnapshot(id, reason: .launch) { launchSnapshots[id] = snapshot }
        running[id] = LaunchState(launched: Date(), slowStart: game.isWindows || game.source == .steam)
        if let battery { applyBatteryProfile(game, battery) }
        log.post(.info, "Starting \(game.title): \(plan.executable.lastPathComponent) \(plan.arguments.joined(separator: " "))", source: "Launch")
        if !plan.environment.isEmpty {
            log.post(.info, "With \(plan.environment.keys.sorted().joined(separator: ", "))", source: "Launch")
        }
        // The saves are copied before the game can change them (S-022).
        Task {
            await backUpSaves(id, reason: .launch)
            guard running[id] != nil else { return }
            launch(id, plan: plan)
        }
    }

    /// Starts the launch command, once the saves are backed up.
    private func launch(_ id: String, plan: LaunchPlan) {
        if plan.executable.path == "/usr/bin/open", plan.arguments.count == 1, let app = plan.arguments.first, app.hasSuffix(".app") {
            // A Mac app: open it through Launch Services, which gives its process id at once.
            let configuration = NSWorkspace.OpenConfiguration()
            configuration.createsNewApplicationInstance = false
            configuration.environment = plan.environment
            configuration.arguments = plan.appArguments
            NSWorkspace.shared.openApplication(at: URL(fileURLWithPath: app), configuration: configuration) { app, error in
                let pid = app?.processIdentifier
                let message = error?.localizedDescription
                Task { @MainActor in self.launched(id, pid: pid, error: message) }
            }
        } else {
            let process = Process()
            process.executableURL = plan.executable
            process.arguments = plan.arguments
            process.environment = ProcessInfo.processInfo.environment.merging(plan.environment) { $1 }
            if let folder = plan.workingDirectory { process.currentDirectoryURL = folder }
            if let prefix = plan.environment["WINEPREFIX"] {
                try? FileManager.default.createDirectory(atPath: prefix, withIntermediateDirectories: true)
            }
            if let file = plan.outputFile, FileManager.default.createFile(atPath: file.path, contents: nil),
               let handle = try? FileHandle(forWritingTo: file) {
                process.standardOutput = handle
                process.standardError = handle
            } else {
                process.standardOutput = FileHandle.nullDevice
                process.standardError = FileHandle.nullDevice
            }
            do { try process.run() } catch { launched(id, pid: nil, error: error.localizedDescription) }
        }
        startMonitor()
    }

    private func launched(_ id: String, pid: pid_t?, error: String?) {
        guard var state = running[id] else { return }
        log.post(.debug, "Launch answered for \(game(id)?.title ?? id): pid \(pid.map(String.init) ?? "none")", source: "Launch")
        if let error {
            running[id] = nil
            notices[id] = .didntStart(error)
            recordLaunch(id, .didntStart)
            log.post(.error, "\(game(id)?.title ?? id) didn't start: \(error)", source: "Launch")
            return
        }
        guard let pid, pid > 0 else {
            // Launch Services had no app to give back: it opened and quit before it could.
            running[id] = nil
            notices[id] = .quitRightAway
            recordLaunch(id, .quitRightAway)
            log.post(.warning, "\(game(id)?.title ?? id) quit right away", source: "Launch")
            return
        }
        if LaunchTracker.launched(&state, pid: pid, now: Date(), uptime: ProcessInfo.processInfo.systemUptime) == .started {
            running[id] = state
            announceRunning(id)
        }
    }

    /// Stop asks first (unsaved progress may be lost); this is the confirmed action.
    func stop(_ id: String) {
        guard var state = running[id], let game = game(id) else { return }
        state.stoppedByUser = true
        running[id] = state
        for pid in state.pids { kill(pid, SIGTERM) }
        log.post(.info, "Stopped \(game.title)", source: "Launch")
        // A launcher that opened the game since the last look at every process: the game itself stops too.
        let known = Set(state.pids)
        Task {
            let others = ProcessList.find(game.processHints, in: await ProcessList.snapshot()).map(\.pid).filter { !known.contains($0) }
            guard running[id]?.stoppedByUser == true else { return }
            for pid in others { kill(pid, SIGTERM) }
        }
    }

    /// Watches running games every second and a half until none is left. Reading every process takes some
    /// 15 ms of processor time, so while the games just play, only their own processes are checked, and the
    /// whole list is read every tenth time (a launcher that opened the game).
    func startMonitor() {
        guard monitor == nil else { return }
        monitor = Task { [weak self] in
            var round = 0
            while let self, !self.running.isEmpty, !Task.isCancelled {
                if round % 10 == 0 || self.running.values.contains(where: { LaunchTracker.needsProcessList($0) }) {
                    self.update(with: await ProcessList.snapshot())
                }
                round += 1
                try? await Task.sleep(for: .milliseconds(1500))
            }
            self?.monitor = nil
        }
    }

    private func update(with processes: [RunningProcess]) {
        let now = Date()
        let uptime = ProcessInfo.processInfo.systemUptime
        for (id, var state) in running {
            guard let game = game(id) else { running[id] = nil; continue }
            let event = LaunchTracker.step(&state, hints: game.processHints, processes: processes, now: now, uptime: uptime)
            switch event {
            case .started:
                running[id] = state
                announceRunning(id)
            case let .finished(played, quitRightAway):
                finish(id, played: played, quitRightAway: quitRightAway, at: now)
            case .didntStart:
                running[id] = nil
                notices[id] = .didntStart(String(localized: "Its window never opened."))
                recordLaunch(id, .didntStart)
                log.post(.error, "\(game.title) didn't start in time", source: "Launch")
            case nil:
                if state != running[id] { running[id] = state }
            }
        }
    }

    private func finish(_ id: String, played: TimeInterval, quitRightAway: Bool, at now: Date) {
        let state = running[id]
        let stoppedByUser = state?.stoppedByUser == true
        running[id] = nil
        restoreDisplay(after: id)
        if notices[id] == .lowPowerModeOff { notices[id] = nil }
        guard let index = library.games.firstIndex(where: { $0.id == id }) else { return }
        countPlaytime(index, played: played, started: state?.started, at: now)
        refreshCouchRows()
        Task { await loadAchievements(id, force: true) }
        // From the sofa, Hangar comes back when the game quits (S-029).
        if couchMode, !Store.isOverridden { NSApp.activate() }
        let title = library.games[index].title
        if state?.startedElsewhere == true {
            // Not Hangar's launch: how it started and ended says nothing about Hangar's settings (S-049).
            log.post(.info, "\(title) quit after \(Int(played)) seconds", source: "Launch")
            return
        }
        if library.games[index].isWindows, played < CrashReadout.window, !stoppedByUser {
            // A Windows game that quit within a minute: its Wine log may say why (S-024).
            log.post(.warning, "\(title) quit after \(Int(played)) seconds", source: "Launch")
            readCrash(id)
            recordLaunch(id, .crashed, played: played, at: now)
        } else if quitRightAway {
            notices[id] = .quitRightAway
            recordLaunch(id, .quitRightAway, played: played, at: now)
            log.post(.warning, "\(title) quit after \(Int(played)) seconds", source: "Launch")
        } else {
            log.post(.info, "\(title) quit after \(Int(played)) seconds", source: "Launch")
            recordLaunch(id, .worked, played: played, at: now)
            // A real session: ask whether it worked, to label the snapshot taken at launch.
            if played >= 60 { notices[id] = .askWorked }
        }
    }

    private func countPlaytime(_ index: Int, played: TimeInterval, started: Date?, at now: Date) {
        library.games[index].playtime += played
        library.games[index].lastPlayed = now
        guard played > 0 else { return }
        library.games[index].sessions = PlayHistory.adding(PlaySession(start: started ?? now.addingTimeInterval(-played), length: played),
                                                           to: library.games[index].sessions)
    }

    /// Hangar is quitting and a game plays on: its time until now counts. Opened again meanwhile, Hangar
    /// finds the game running and counts the rest (S-049).
    func countRunningGames() {
        let now = Date()
        for (id, state) in running where state.phase == .running {
            guard let index = library.games.firstIndex(where: { $0.id == id }) else { continue }
            countPlaytime(index, played: state.played(now: now, uptime: ProcessInfo.processInfo.systemUptime), started: state.started, at: now)
        }
        running = [:]
    }

    /// Follows library games that are open though Hangar didn't start them: from Steam, the Dock, or
    /// before Hangar opened (S-049). `processes` is what runs now, read here unless a test gives it.
    func followOpenGames(_ processes: [RunningProcess]? = nil) async {
        let all: [RunningProcess]
        if let processes { all = processes } else { all = await ProcessList.snapshot() }
        let games = library.games
        let known = Set(running.values.flatMap(\.pids))
        let open = await Task.detached { ProcessList.openGames(games, in: all, ignoring: known) }.value
        // A game Hangar is starting shows up here too: its launch already follows it.
        for (id, pids) in open where running[id] == nil && !running.values.contains(where: { $0.phase == .starting }) {
            guard let game = game(id) else { continue }
            var state = LaunchState(phase: .running, launched: Date(), started: Date(), pids: pids)
            state.startedElsewhere = true
            state.startedUptime = ProcessInfo.processInfo.systemUptime
            running[id] = state
            log.post(.info, "\(game.title) is open, started outside Hangar", source: "Launch")
        }
        if !running.isEmpty { startMonitor() }
    }

    /// Keeps how the launch went with the game (S-045).
    func recordLaunch(_ id: String, _ outcome: LaunchRecord.Outcome, played: TimeInterval = 0, at date: Date = Date()) {
        guard let index = library.games.firstIndex(where: { $0.id == id }) else { return }
        library.games[index].record(outcome, at: date, played: played)
    }

    private func announceRunning(_ id: String) {
        guard let title = game(id)?.title else { return }
        log.post(.info, "\(title) is running", source: "Launch")
        AccessibilityNotification.Announcement(String(localized: "\(title) is running")).post()
    }
}
