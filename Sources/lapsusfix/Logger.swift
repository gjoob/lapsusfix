import Foundation

// Thread-safe append-only logger to ~/Library/Logs/lapsusfix/agent.log and stderr. c.
enum Logger {
    private static let lock = NSLock()

    private static let logURL: URL = {
        let dir = FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Logs/lapsusfix", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("agent.log")
    }()

    private static let isoFormatter: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static var _isVerbose = false

    // Verbose gate. Getter/setter take and FULLY release `lock`, so verbose() reads the
    // flag with the lock down before calling write() (which re-takes the non-recursive
    // lock) — sequential, not nested, so no deadlock. c.
    static var isVerbose: Bool {
        get { lock.lock(); defer { lock.unlock() }; return _isVerbose }
        set { lock.lock(); _isVerbose = newValue; lock.unlock() }
    }

    // Log file location, exposed for "Reveal log in Finder". c.
    static var fileURL: URL { logURL }

    // Always written: startup/quit/errors. c.
    static func log(_ message: String) {
        write(message)
    }

    // Written only when verbose logging is enabled. c.
    static func verbose(_ message: String) {
        guard isVerbose else { return }
        write(message)
    }

    private static func write(_ message: String) {
        let line = "\(isoFormatter.string(from: Date())) \(message)\n"
        let data = Data(line.utf8)

        lock.lock()
        defer { lock.unlock() }

        FileHandle.standardError.write(data)

        let path = logURL.path
        if !FileManager.default.fileExists(atPath: path) {
            FileManager.default.createFile(atPath: path, contents: nil)
        }
        if let handle = try? FileHandle(forWritingTo: logURL) {
            handle.seekToEndOfFile()
            handle.write(data)
            handle.closeFile() // 10.14-compatible. c.
        }
    }

    // Startup-only rotation (main thread, no other loggers running yet → no lock needed):
    // if agent.log exceeds 5 MB, drop old agent.log.1, move current to agent.log.1, and
    // let the next write start a fresh agent.log. c.
    static func rotateIfNeeded() {
        let fm = FileManager.default
        guard let attrs = try? fm.attributesOfItem(atPath: logURL.path),
              let size = attrs[.size] as? UInt64, size > 5 * 1024 * 1024 else { return }
        let backupURL = logURL.deletingLastPathComponent().appendingPathComponent("agent.log.1")
        try? fm.removeItem(at: backupURL)
        try? fm.moveItem(at: logURL, to: backupURL)
    }
}
