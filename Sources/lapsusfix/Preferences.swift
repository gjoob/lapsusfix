import Foundation

// User preferences persisted in `~/Library/Preferences/io.github.gjoob.lapsusfix.plist`
// via UserDefaults.standard. Single source of truth for everything user-tunable
// from the status bar. c.
enum Preferences {
    private static let defaults = UserDefaults.standard

    private enum Keys {
        static let enabled = "enabled"
        static let enInputSourceID = "enInputSourceID"
        static let ruInputSourceID = "ruInputSourceID"
        static let chords = "chords"
        static let verboseLogging = "verboseLogging"
    }

    private enum Defaults {
        static let enabled = true
        static let enInputSourceID = "com.apple.keylayout.ABC"
        static let ruInputSourceID = "com.apple.keylayout.Russian"
        static let chords: [Chord] = [.defaultRightOpt]
        static let verboseLogging = false
    }

    // `object(forKey:) as? Bool` (not `bool(forKey:)`) — distinguishes "absent"
    // from "false" so a fresh install gets the intended default. c.
    static var enabled: Bool {
        get { defaults.object(forKey: Keys.enabled) as? Bool ?? Defaults.enabled }
        set { defaults.set(newValue, forKey: Keys.enabled) }
    }

    // Same absent-vs-false handling as `enabled`. c.
    static var verboseLogging: Bool {
        get { defaults.object(forKey: Keys.verboseLogging) as? Bool ?? Defaults.verboseLogging }
        set { defaults.set(newValue, forKey: Keys.verboseLogging) }
    }

    static var enInputSourceID: String {
        get { defaults.string(forKey: Keys.enInputSourceID) ?? Defaults.enInputSourceID }
        set { defaults.set(newValue, forKey: Keys.enInputSourceID) }
    }

    static var ruInputSourceID: String {
        get { defaults.string(forKey: Keys.ruInputSourceID) ?? Defaults.ruInputSourceID }
        set { defaults.set(newValue, forKey: Keys.ruInputSourceID) }
    }

    // Stored as JSON Data — UserDefaults can't hold an array of structs with
    // associated-value enums directly. Decode failure falls back to default
    // rather than wiping the user's setting silently. c.
    static var chords: [Chord] {
        get {
            guard let data = defaults.data(forKey: Keys.chords) else { return Defaults.chords }
            do {
                return try JSONDecoder().decode([Chord].self, from: data)
            } catch {
                Logger.log("Preferences.chords decode failed: \(error). Using defaults.")
                return Defaults.chords
            }
        }
        set {
            do {
                let data = try JSONEncoder().encode(newValue)
                defaults.set(data, forKey: Keys.chords)
            } catch {
                Logger.log("Preferences.chords encode failed: \(error)")
            }
        }
    }
}
