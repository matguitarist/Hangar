import AppKit
import HangarKit

/// The library keeps up by itself (S-049, S-050): games opened elsewhere, drives, and what changed
/// while Hangar was in the background. A test run watches nothing: it calls each step itself.
extension AppModel {
    /// Coming back to Hangar scans again when the last scan is older than this.
    static let scanAge: TimeInterval = 60

    func startWatching() {
        guard !Store.isOverridden, !isWatching else { return }
        isWatching = true
        let workspace = NSWorkspace.shared.notificationCenter
        workspace.addObserver(forName: NSWorkspace.didLaunchApplicationNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookForOpenGames() }
        }
        for name in [NSWorkspace.didMountNotification, NSWorkspace.didUnmountNotification] {
            workspace.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.refreshByItself() }
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshIfOld() }
        }
        lookForOpenGames()
    }

    func refreshIfOld(now: Date = Date()) {
        guard let lastScan, now.timeIntervalSince(lastScan) > Self.scanAge else { return }
        refreshByItself()
    }

    /// Not during a scan, nor while a bottle is copied: half a bottle would show its games.
    private func refreshByItself() {
        guard !isScanning, copyingBottle == nil else { return }
        Task { await refresh() }
    }

    /// An app opened. Several often open together (Steam, then the game), so one look follows them all.
    private func lookForOpenGames() {
        openGamesLook?.cancel()
        openGamesLook = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            await followOpenGames()
        }
    }
}
