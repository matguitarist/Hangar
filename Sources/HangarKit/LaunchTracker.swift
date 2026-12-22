import Foundation
import ProcessKit

/// A game Hangar started, from the launch until its own process quits.
public struct LaunchState: Sendable, Equatable {
    public enum Phase: Sendable, Equatable { case starting, running }
    public var phase: Phase = .starting
    public var launched: Date
    public var started: Date?
    public var pids: [pid_t] = []
    public var stoppedByUser = false
    /// Steam and Windows games take longer to appear: Steam or the bottle starts first.
    public var slowStart = false
    /// Found already open, started outside Hangar (S-049): it counts playtime, not a launch.
    public var startedElsewhere = false
    /// The Mac's uptime when the game started. Uptime stands still while the Mac sleeps.
    public var startedUptime: TimeInterval?

    /// Seconds played until now, without the time the Mac slept.
    public func played(now: Date, uptime: TimeInterval?) -> TimeInterval {
        let elapsed = max(0, now.timeIntervalSince(started ?? now))
        guard let uptime, let startedUptime else { return elapsed }
        return min(elapsed, max(0, uptime - startedUptime))
    }

    public init(phase: Phase = .starting, launched: Date, started: Date? = nil, pids: [pid_t] = [], slowStart: Bool = false) {
        self.phase = phase
        self.launched = launched
        self.started = started
        self.pids = pids
        self.slowStart = slowStart
    }
}

/// What a step of the tracker found.
public enum LaunchEvent: Sendable, Equatable {
    case started
    /// The game quit; quitRightAway when it ran under ten seconds and nobody stopped it.
    case finished(played: TimeInterval, quitRightAway: Bool)
    case didntStart
}

/// The rules that follow a launched game through the process list. The launch command
/// itself exits at once (open, CrossOver's wine), so running and playtime follow the
/// game's own process, found by its hints.
public enum LaunchTracker {
    public static let quickQuit: TimeInterval = 10

    public static func startTimeout(slow: Bool) -> TimeInterval { slow ? 120 : 30 }

    /// Whether a look at every process is needed: while a game starts, and once none of the processes it
    /// had is left (it quit, or its launcher handed over to the game). In between, asking the system
    /// about those few is enough, and leaves the processor to the game.
    public static func needsProcessList(_ state: LaunchState, isAlive: (pid_t) -> Bool = ProcessList.isAlive) -> Bool {
        state.phase == .starting || !state.pids.contains(where: isAlive)
    }

    /// Launch Services gave a process id at once.
    public static func launched(_ state: inout LaunchState, pid: pid_t, now: Date, uptime: TimeInterval? = nil) -> LaunchEvent? {
        guard state.phase == .starting else { return nil }
        state.phase = .running
        state.started = now
        state.startedUptime = uptime
        state.pids = [pid]
        return .started
    }

    /// One look at the process list. Returns what changed, if anything; a finished or
    /// unstarted game is done and its state can be dropped.
    public static func step(_ state: inout LaunchState, hints: [String], processes: [RunningProcess], now: Date,
                            uptime: TimeInterval? = nil) -> LaunchEvent? {
        let alive = Set(processes.map(\.pid))
        let found = ProcessList.find(hints, in: processes).map(\.pid)
        let pids = Array(Set(found + state.pids.filter(alive.contains))).sorted()
        switch state.phase {
        case .starting:
            if !pids.isEmpty {
                state.phase = .running
                state.started = now
                state.startedUptime = uptime
                state.pids = pids
                return .started
            }
            return now.timeIntervalSince(state.launched) > startTimeout(slow: state.slowStart) ? .didntStart : nil
        case .running:
            if pids.isEmpty {
                let played = state.played(now: now, uptime: uptime)
                return .finished(played: played, quitRightAway: played < quickQuit && !state.stoppedByUser)
            }
            state.pids = pids
            return nil
        }
    }
}
