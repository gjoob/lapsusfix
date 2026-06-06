import AppKit
import ApplicationServices

enum AccessibilityCheck {
    // Returns current trust state. If untrusted, shows guide alert and opens the pane. c.
    @discardableResult
    static func ensureAccessibility() -> Bool {
        let trusted = AXIsProcessTrusted()
        if trusted { return true }

        let alert = NSAlert()
        alert.messageText = "LapsusFix needs Accessibility access"
        alert.informativeText = """
        Open System Settings → Privacy & Security → Accessibility.
        Click the + button, choose LapsusFix.app, and enable the toggle.
        The hotkey does nothing until access is granted.
        """
        alert.alertStyle = .warning
        alert.addButton(withTitle: "Open Settings")
        alert.addButton(withTitle: "Later")

        let response = alert.runModal()
        if response == .alertFirstButtonReturn {
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
                NSWorkspace.shared.open(url)
            }
        }
        return false
    }
}
