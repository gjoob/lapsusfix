import AppKit

// Per-event state for the matcher. `pressedKeys` is keyed by physical keyCode
// so L/R variants of the same modifier are tracked independently — needed
// because both Left and Right Shift collapse to the .shift flag. c.
struct HotkeyMatcherState {
    var pressedKeys: Set<UInt16> = []
}

// Examines a .flagsChanged event and returns the chord that fired, if any.
// Fires only on press-transition of a modifier (release returns nil). c.
func matchHotkey(
    event: NSEvent,
    state: inout HotkeyMatcherState,
    chords: [Chord]
) -> Chord? {
    guard event.type == .flagsChanged else { return nil }
    let kc = event.keyCode

    if state.pressedKeys.contains(kc) {
        state.pressedKeys.remove(kc)
        return nil
    }
    state.pressedKeys.insert(kc)

    guard let pressedModifier = ModifierKey.from(keyCode: kc) else { return nil }

    let current = ModifierFlagSet.from(event.modifierFlags.intersection(.deviceIndependentFlagsMask))
    var held = current
    held.remove(ModifierFlagSet.from(pressedModifier))

    for chord in chords {
        if case .modifierPress(let m) = chord.trigger,
           m == pressedModifier,
           chord.heldModifiers == held {
            return chord
        }
    }
    return nil
}
