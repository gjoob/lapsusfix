import AppKit

// Bundle IDs that need per-app handling. Apple Terminal does not replace a
// visual selection on Cmd+V (selection in Terminal is a copy-only highlight,
// not an editable range) — both AX silent-writes and Shift+Left-then-paste
// trickery leave the original text behind, producing duplicates. We treat it
// as a dedicated branch in ClipboardFallback and skip AX entirely. c.
enum AppContext {
    static let terminalBundleID = "com.apple.Terminal"
    static let libreOfficeBundleID = "org.libreoffice.script"
    static let markTextBundleID = "com.github.marktext.marktext"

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
    // MarkText edits markdown *source*, where "\n\n" is two literal newlines
    // (a paragraph separator in the source text), not a Slate-duplicated break.
    // Current MarkText builds surface org.chromium.* pasteboard types (observed
    // 2026-07; earlier builds exposed only Cocoa types), so it classifies as
    // Chromium and would otherwise get the collapse. c.
    static let chromiumAppsSkippingNewlineCollapse: Set<String> = [
        markTextBundleID,
    ]

    static var frontmostBundleID: String? {
        return NSWorkspace.shared.frontmostApplication?.bundleIdentifier
    }

    static var isTerminal: Bool {
        return frontmostBundleID == terminalBundleID
    }

    static var isLibreOffice: Bool {
        return frontmostBundleID == libreOfficeBundleID
    }

    static var isMarkText: Bool {
        return frontmostBundleID == markTextBundleID
    }

    static var shouldCollapseMiddleNewlines: Bool {
        guard let id = frontmostBundleID else { return false }
        return !chromiumAppsSkippingNewlineCollapse.contains(id)
    }
}
