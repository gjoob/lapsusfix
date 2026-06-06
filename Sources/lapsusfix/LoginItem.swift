import Foundation

// "Launch at login" via a per-user LaunchAgent plist. Works back to 10.14;
// SMAppService (Ventura+) would be cleaner but doesn't cover the deployment
// floor. Source of truth is the file on disk — if the user removes it manually
// from ~/Library/LaunchAgents/, our UI reflects that on next menu open. c.
enum LoginItem {
    private static let label = "io.github.gjoob.lapsusfix"

    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static var isEnabled: Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func enable() throws {
        guard let execURL = Bundle.main.executableURL else {
            throw NSError(domain: "LoginItem", code: 1, userInfo: [NSLocalizedDescriptionKey: "no executableURL"])
        }
        let dict: [String: Any] = [
            "Label": label,
            "ProgramArguments": [execURL.path],
            "RunAtLoad": true
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
        let dir = plistURL.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try data.write(to: plistURL, options: .atomic)
        Logger.verbose("LoginItem enabled path=\(plistURL.path) exec=\(execURL.path)")
    }

    static func disable() throws {
        guard FileManager.default.fileExists(atPath: plistURL.path) else { return }
        try FileManager.default.removeItem(at: plistURL)
        Logger.verbose("LoginItem disabled")
    }

    // If the plist exists but points at a stale executable path (app moved or
    // renamed since last launch), rewrite it. Called at startup. c.
    static func refreshPathIfStale() {
        guard isEnabled, let execURL = Bundle.main.executableURL else { return }
        let storedPath: String? = {
            guard
                let data = try? Data(contentsOf: plistURL),
                let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) as? [String: Any],
                let args = plist["ProgramArguments"] as? [String]
            else { return nil }
            return args.first
        }()
        if storedPath == execURL.path { return }
        do {
            try enable()
            Logger.verbose("LoginItem refreshed stale=\(storedPath ?? "nil") now=\(execURL.path)")
        } catch {
            Logger.log("LoginItem refresh failed: \(error)")
        }
    }
}
