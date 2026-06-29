import AppKit

private func flagsChangedEvent(keyCode: UInt16, flags: NSEvent.ModifierFlags) -> NSEvent {
    NSEvent.keyEvent(
        with: .flagsChanged,
        location: .zero,
        modifierFlags: flags,
        timestamp: 0,
        windowNumber: 0,
        context: nil,
        characters: "",
        charactersIgnoringModifiers: "",
        isARepeat: false,
        keyCode: keyCode
    )!
}

let hotkeyMatcherTests: [TestCase] = [
    TestCase(name: "hotkey_matcher_reports_bare_fn_press_and_release") {
        var state = HotkeyMatcherState()
        let chord = Chord(trigger: .modifierPress(.fn), heldModifiers: [])

        let press = matchHotkeyEvent(
            event: flagsChangedEvent(keyCode: ModifierKey.fn.keyCode, flags: [.function]),
            state: &state,
            chords: [chord]
        )
        try expectEqual(press.transition, .pressed(.fn))
        try expectEqual(press.chord, chord)

        let release = matchHotkeyEvent(
            event: flagsChangedEvent(keyCode: ModifierKey.fn.keyCode, flags: []),
            state: &state,
            chords: [chord]
        )
        try expectEqual(release.transition, .released(.fn))
        try expect(release.chord == nil)
    },

    TestCase(name: "hotkey_matcher_matches_ctrl_fn_on_fn_press") {
        var state = HotkeyMatcherState()
        let chord = Chord.defaultCtrlFn

        let press = matchHotkeyEvent(
            event: flagsChangedEvent(keyCode: ModifierKey.fn.keyCode, flags: [.control, .function]),
            state: &state,
            chords: [chord]
        )
        try expectEqual(press.transition, .pressed(.fn))
        try expectEqual(press.chord, chord)
    },
]
