import AppKit

// Bundle IDs that need per-app handling. Apple Terminal does not replace a
// visual selection on Cmd+V (selection in Terminal is a copy-only highlight,
// not an editable range) — both AX silent-writes and Shift+Left-then-paste
// trickery leave the original text behind, producing duplicates. We treat it
// as a dedicated branch in ClipboardFallback and skip AX entirely. c.
enum AppContext {
    static let terminalBundleID = "com.apple.Terminal"
    static let libreOfficeBundleID = "org.libreoffice.script"

    // Slate-style composers (and most rich-text Chromium editors) parse plain
    // text paste with "\n\n" as two paragraph breaks, not one. When our
    // replacement preserves a paragraph boundary that was inside the captured
    // selection, the second "\n" creates a duplicate break → extra blank line.
    // Collapsing middle "\n\n" → "\n" in the replacement avoids this.
    //
    // Default is on for all Chromium apps (Claude Desktop confirmed; Slack/
    // Discord/Obsidian/VSCode likely the same family). If an app turns out to
    // parse plain "\n" as soft break and needs "\n\n" preserved, add its
    // bundle ID to this set — those apps then fall back to verbatim paste. c.
    static let chromiumAppsSkippingNewlineCollapse: Set<String> = []

    static var frontmostBundleID: String? {
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    static var isTerminal: Bool {
        return frontmostBundleID == terminalBundleID
    }

    static var isLibreOffice: Bool {
        return frontmostBundleID == libreOfficeBundleID
    }

    static var shouldCollapseMiddleNewlines: Bool {
        guard let id = frontmostBundleID else { return false }
        return !chromiumAppsSkippingNewlineCollapse.contains(id)
    }
}
