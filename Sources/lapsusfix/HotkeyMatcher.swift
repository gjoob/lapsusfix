import AppKit

// Per-event state for the matcher. `pressedKeys` is keyed by physical keyCode
// so L/R variants of the same modifier are tracked independently — needed
// because both Left and Right Shift collapse to the .shift flag. c.
struct HotkeyMatcherState {
    var pressedKeys: Set<UInt16> = []
}

enum ModifierTransition: Equatable {
    case pressed(ModifierKey)
    case released(ModifierKey)
}

struct HotkeyMatchResult {
    let transition: ModifierTransition?
    let chord: Chord?
}

// Examines a .flagsChanged event and returns both the modifier transition and
// the chord that matched a press-transition, if any. c.
func matchHotkeyEvent(
    event: NSEvent,
    state: inout HotkeyMatcherState,
    chords: [Chord]
) -> HotkeyMatchResult {
    guard event.type == .flagsChanged else {
        return HotkeyMatchResult(transition: nil, chord: nil)
    }
    let kc = event.keyCode

    if state.pressedKeys.contains(kc) {
        state.pressedKeys.remove(kc)
        return HotkeyMatchResult(
            transition: ModifierKey.from(keyCode: kc).map { .released($0) },
            chord: nil
        )
    }
    state.pressedKeys.insert(kc)

    guard let pressedModifier = ModifierKey.from(keyCode: kc) else {
        return HotkeyMatchResult(transition: nil, chord: nil)
    }

    let current = ModifierFlagSet.from(event.modifierFlags.intersection(.deviceIndependentFlagsMask))
    var held = current
    held.remove(ModifierFlagSet.from(pressedModifier))

    for chord in chords {
        if case .modifierPress(let m) = chord.trigger,
           m == pressedModifier,
           chord.heldModifiers == held {
            return HotkeyMatchResult(transition: .pressed(pressedModifier), chord: chord)
        }
    }
    return HotkeyMatchResult(transition: .pressed(pressedModifier), chord: nil)
}

// Compatibility wrapper for tests and simple callers that only care whether a
// modifier press fired immediately. c.
func matchHotkey(
    event: NSEvent,
    state: inout HotkeyMatcherState,
    chords: [Chord]
) -> Chord? {
    matchHotkeyEvent(event: event, state: &state, chords: chords).chord
}
