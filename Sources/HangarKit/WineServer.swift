import Darwin
import Foundation

/// Whether a bottle is open: Wine's server runs for as long as any program in it does (a game, Steam, an installer).
/// It keeps the registry in memory and writes it over the files later, so a change made meanwhile is lost.
public enum WineServer {
    /// The server holds a lock on a file named "lock" in its folder. Asking who holds it disturbs nothing.
    public static func isRunning(_ bottle: URL, temporary: URL = URL(fileURLWithPath: "/tmp")) -> Bool {
        folders(bottle, temporary: temporary).contains { isLocked($0.appending(path: "lock")) }
    }

    /// CrossOver keeps the server's folder in the bottle, as .wineserver; Wine in /tmp, named after the device and
    /// file number of the bottle's folder.
    static func folders(_ bottle: URL, temporary: URL) -> [URL] {
        let inside = bottle.appending(path: ".wineserver")
        let names = (try? FileManager.default.contentsOfDirectory(atPath: inside.path)) ?? []
        var folders = [inside] + names.filter { $0.hasPrefix("server-") }.map { inside.appending(path: $0) }
        var info = stat()
        if stat(bottle.path, &info) == 0 {
            let name = "server-" + String(UInt32(bitPattern: info.st_dev), radix: 16) + "-" + String(info.st_ino, radix: 16)
            folders.append(temporary.appending(path: ".wine-\(getuid())/\(name)"))
        }
        return folders
    }

    static func isLocked(_ file: URL) -> Bool {
        let descriptor = open(file.path, O_RDONLY | O_NONBLOCK)
        guard descriptor >= 0 else { return false }
        defer { close(descriptor) }
        var lock = flock()
        lock.l_type = Int16(F_WRLCK)
        lock.l_whence = Int16(SEEK_SET)
        guard fcntl(descriptor, F_GETLK, &lock) == 0 else { return false }
        return lock.l_type != Int16(F_UNLCK)
    }
}
