import ApplicationServices
import CoreGraphics
import Foundation

// Virtual keycodes for the US ANSI keyboard. These index physical positions, not
// characters; system keyboard shortcuts (Cmd+C, Cmd+V, Shift+Option+Left) are
// keyed by physical position regardless of the current input source. Source:
// HIToolbox/Events.h kVK_* constants. c.
enum KeyCode {
    static let a:          CGKeyCode = 0x00
    static let c:          CGKeyCode = 0x08
    static let v:          CGKeyCode = 0x09
    static let delete:     CGKeyCode = 0x33  // Backspace (kVK_Delete). Used by the Terminal branch in ClipboardFallback. c.
    static let leftArrow:  CGKeyCode = 0x7B
    static let rightArrow: CGKeyCode = 0x7C
}

// Send a single keystroke (down + up) with the given modifier flags. Flags are
// applied to both the keydown and keyup events directly, rather than emitted as
// separate modifier-change events — this is the simpler and more reliable
// pattern for synthetic shortcuts (Cliclick, Karabiner do it the same way). We
// post into the HID event tap so the system's shortcut router sees the event
// the same way it would see real hardware input. c.
func sendKey(_ keyCode: CGKeyCode, modifiers: CGEventFlags = []) {
    let source = CGEventSource(stateID: .combinedSessionState)
    guard
        let down = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true),
        let up   = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)
    else {
        Logger.log("sendKey: CGEvent creation failed keyCode=\(keyCode) modifiers=\(modifiers.rawValue)")
        return
    }
    down.flags = modifiers
    up.flags = modifiers
    down.post(tap: .cghidEventTap)
    up.post(tap: .cghidEventTap)
}
