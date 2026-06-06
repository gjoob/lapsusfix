import AppKit

// Modal recorder. Shows an NSAlert with a live-updating prompt; finalizes the
// chord when the user releases every modifier they pressed. Trigger = the last
// modifier pressed; held = whichever modifiers were already down at that press.
//
// Bound to a parent window so it presents as a sheet. The caller passes a
// completion that receives the recorded chord or nil (on cancel). c.
final class HotkeyRecorder {
    private let window: NSWindow
    private let completion: (Chord?) -> Void
    private let alert: NSAlert
    private let promptField: NSTextField

    private var pressBuffer: [(modifier: ModifierKey, held: ModifierFlagSet)] = []
    private var currentlyPressed: Set<UInt16> = []
    private var monitor: Any?
    private var finished = false

    init(window: NSWindow, completion: @escaping (Chord?) -> Void) {
        self.window = window
        self.completion = completion

        self.alert = NSAlert()
        alert.messageText = "Record hotkey"
        alert.informativeText = "Hold any extra modifiers, then press the trigger modifier. Release all keys to confirm."
        alert.addButton(withTitle: "Cancel")

        self.promptField = NSTextField(labelWithString: "Waiting for input…")
        promptField.font = NSFont.systemFont(ofSize: 18, weight: .semibold)
        promptField.alignment = .center
        promptField.frame = NSRect(x: 0, y: 0, width: 320, height: 36)
        alert.accessoryView = promptField
    }

    func run() {
        // Local monitor — only delivered while our app is key. Modal sheet makes
        // it key for its lifetime, so .flagsChanged from the user gets to us. c.
        monitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] event in
            self?.handle(event)
            return event
        }

        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self = self else { return }
            if let m = self.monitor {
                NSEvent.removeMonitor(m)
                self.monitor = nil
            }
            // The Cancel button is the only one; if recording already finalized
            // we ignore the response and keep the chord we delivered already. c.
            if !self.finished {
                self.completion(nil)
            }
        }
    }

    private func handle(_ event: NSEvent) {
        guard !finished else { return }
        let kc = event.keyCode
        let currentFlags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        let currentSet = ModifierFlagSet.from(currentFlags)

        if currentlyPressed.contains(kc) {
            currentlyPressed.remove(kc)
            updatePrompt(currentSet: currentSet)
            if currentlyPressed.isEmpty && currentSet == [] {
                finalize()
            }
            return
        }

        guard let modifier = ModifierKey.from(keyCode: kc) else {
            return  // some non-modifier key reported as flagsChanged — ignore
        }
        currentlyPressed.insert(kc)
        var held = currentSet
        held.remove(ModifierFlagSet.from(modifier))
        pressBuffer.append((modifier: modifier, held: held))
        updatePrompt(currentSet: currentSet)
    }

    private func updatePrompt(currentSet: ModifierFlagSet) {
        if let last = pressBuffer.last {
            let chord = Chord(trigger: .modifierPress(last.modifier), heldModifiers: last.held)
            promptField.stringValue = chord.displayName + "  (release to confirm)"
        } else {
            promptField.stringValue = "Waiting for input…"
        }
    }

    private func finalize() {
        guard let last = pressBuffer.last else { return }
        finished = true
        let chord = Chord(trigger: .modifierPress(last.modifier), heldModifiers: last.held)
        completion(chord)
        window.endSheet(alert.window)
    }
}
