import ApplicationServices
import Foundation

// Public outcome of one Ctrl-Fn invocation through the Accessibility path.
// `applied` — text was replaced and read-back-verified. `sourceAlphabet` is the alphabet
//   we converted *from*; caller flips the system input source to its opposite.
// `nothingToConvert` — the conversion core returned nil (no letter left of cursor, or
//   empty selection with no letters). Hotkey was effectively a no-op.
// `needsClipboardFallback` — the AX path can't handle this app/context (no focus,
//   focused is a window, read-back mismatched the write, etc). The clipboard path
//   retries via synthesized Cmd+C / Cmd+V.
// `failed` — fatal, nothing more to try (e.g. AX permission revoked at runtime). c.
enum AXOperationOutcome {
    case applied(sourceAlphabet: Alphabet)
    case nothingToConvert
    case needsClipboardFallback(reason: String)
    case failed(reason: String)
}

// Per-element messaging timeout. Fixed at ~150 ms — worst-case chain of
// 3-4 AX calls per hotkey press stays under ~600 ms. c.
private let kAXMessagingTimeout: Float = 0.15

// Roles we know how to read/write text from. Everything else short-circuits to
// clipboard fallback so we don't burn ~150 ms × N timeouts probing AX attributes
// that are guaranteed absent. The role is always logged on miss so we can add
// real-world examples here as they surface. c.
//
// AXSecureTextField is intentionally absent: passwords would end up in the read-back
// log, and most apps disable clipboard paste in secure fields anyway — we refuse
// outright instead of escalating to the clipboard path. c.
private let textRoleWhitelist: Set<String> = [
    "AXTextArea",     // multi-line: TextEdit, Notes, code editors
    "AXTextField",    // single-line: URL bars, generic inputs
    "AXComboBox",     // editable combo box
    "AXScrollArea",   // Pages quirk — real AXTextArea sits one child level deeper
    "AXSearchField",  // search inputs
]

// Read a string attribute; nil on any AX error or type mismatch. c.
private func axCopyString(_ element: AXUIElement, _ attribute: String) -> String? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    guard err == .success, let s = value as? String else { return nil }
    return s
}

// Read an AXUIElement-typed attribute (focused element, children entry, etc). c.
private func axCopyElement(_ element: AXUIElement, _ attribute: String) -> AXUIElement? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    guard err == .success, let raw = value else { return nil }
    // Guard the CF type instead of force-casting data from another process — a
    // misbehaving app returning the wrong type would otherwise crash the agent. c.
    guard CFGetTypeID(raw) == AXUIElementGetTypeID() else { return nil }
    return (raw as! AXUIElement)
}

// Read a CFRange-typed AXValue attribute (selected-text range, visible char range, ...). c.
private func axCopyCFRange(_ element: AXUIElement, _ attribute: String) -> CFRange? {
    var value: CFTypeRef?
    let err = AXUIElementCopyAttributeValue(element, attribute as CFString, &value)
    guard err == .success, let raw = value else { return nil }
    // Guard against an unexpected CF type before treating it as AXValue. c.
    guard CFGetTypeID(raw) == AXValueGetTypeID() else { return nil }
    let axValue = raw as! AXValue
    guard AXValueGetType(axValue) == .cfRange else { return nil }
    var range = CFRange()
    guard AXValueGetValue(axValue, .cfRange, &range) else { return nil }
    return range
}

// List all AX attribute names exposed by `element`. Used for diagnostics when the
// usual children-based descent fails. c.
private func axAttributeNames(_ element: AXUIElement) -> [String] {
    var names: CFArray?
    let err = AXUIElementCopyAttributeNames(element, &names)
    guard err == .success, let arr = names as? [String] else { return [] }
    return arr
}

// Text roles we'll accept as the descent target. Wider than the focus whitelist
// because here we're looking *inside* a container — once we find a text element by
// any name, the regular branches will take over. c.
private let descentTextRoles: Set<String> = ["AXTextArea", "AXTextField", "AXComboBox"]

// Containers to probe, in order. AXChildren is the obvious one; AXContents is what
// Pages uses (AXChildren there holds only scrollbars); AXChildrenInNavigationOrder
// is a backup some Apple apps expose. All three are siblings at the same level —
// this is still one-level descent, not recursion. c.
private let descentContainers: [String] = [
    kAXChildrenAttribute as String,
    "AXContents",
    "AXChildrenInNavigationOrder",
]

// Find a text element one level below `element` by probing known container
// attributes. Returns nil if none of them yield a text-role child. Logs every
// container miss so we can extend `descentContainers`/`descentTextRoles` against
// real app data. c.
private func axDescendToTextElement(_ element: AXUIElement) -> AXUIElement? {
    for attr in descentContainers {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attr as CFString, &value)
        guard err == .success, let raw = value else { continue }
        guard let elements = raw as? [AXUIElement] else { continue }
        var seenRoles: [String] = []
        for child in elements {
            let r = axCopyString(child, kAXRoleAttribute as String) ?? "<unknown>"
            if descentTextRoles.contains(r) {
                Logger.verbose("ax descend hit via \(attr) role=\(r)")
                return child
            }
            seenRoles.append(r)
        }
        Logger.verbose("ax descend via \(attr) miss: roles=\(seenRoles)")
    }
    Logger.verbose("ax descend exhausted, parent_attrs=\(axAttributeNames(element))")
    return nil
}

// Read kAXValueAttribute with one retry after ~50 ms on nil. LibreOffice quirk:
// the first read on a cold focus sometimes returns noValue even when
// text is clearly present; an immediate retry succeeds. Cost on a real miss is
// one extra 50 ms sleep, acceptable. c.
private func axCopyValueWithRetry(_ element: AXUIElement) -> String? {
    if let s = axCopyString(element, kAXValueAttribute as String) {
        return s
    }
    Thread.sleep(forTimeInterval: 0.05)
    if let s = axCopyString(element, kAXValueAttribute as String) {
        Logger.verbose("ax value retry succeeded after 50ms")
        return s
    }
    return nil
}

// Verify that the focused element's value contains `expected` at the given UTF16
// range. Used after every write to catch apps where AX returns .success but the
// write was silently dropped (Safari web inputs, Apple Terminal, Telegram Lite,
// WhatsApp). Returns (ok, detail) so caller can log the
// mismatch verbatim for diagnostics. c.
private func axReadBackVerify(
    _ focused: AXUIElement,
    expectedRange: CFRange,
    expected: String
) -> (ok: Bool, detail: String) {
    guard let fullText = axCopyString(focused, kAXValueAttribute as String) else {
        return (false, "value re-read failed")
    }
    let utf16Len = fullText.utf16.count
    let endLoc = expectedRange.location + expectedRange.length
    guard expectedRange.location >= 0, endLoc <= utf16Len else {
        return (false, "range [\(expectedRange.location),\(endLoc)) out of utf16 len \(utf16Len)")
    }
    let startIdx = String.Index(utf16Offset: expectedRange.location, in: fullText)
    let endIdx = String.Index(utf16Offset: endLoc, in: fullText)
    let actual = String(fullText[startIdx..<endIdx])
    if actual == expected {
        return (true, "")
    }
    // Truncate to 30 chars so a failed read-back can't dump a whole field of
    // user text into verbose logs (matches the captured-prefix cap). c.
    return (false, "expected=\(expected.prefix(30).debugDescription) actual=\(actual.prefix(30).debugDescription)")
}

// Entry point for the AX path. Runs synchronously on the caller's queue; caller MUST
// dispatch off the hotkey callback thread (AX calls block, can stall up to the messaging
// timeout per call, ~150 ms × N calls worst-case). c.
func performConversionViaAX(map: LayoutMap) -> AXOperationOutcome {
    // AccessibilityCheck gates startup, but the grant can be revoked at
    // runtime (Sequoia ad-hoc quirk, user toggling in System Settings). Re-check here. c.
    guard AXIsProcessTrusted() else {
        return .failed(reason: "no AX permission")
    }

    // Apple Terminal occasionally exposes an AXTextArea, but every write is a
    // silent no-op (selection in Terminal is read-only highlight, not editable).
    // Worse, AX leaves a residual selection that the clipboard path then mistakes
    // for a real user selection. Skip AX entirely for Terminal — the clipboard
    // path has a dedicated BS×N branch that handles it correctly. c.
    if AppContext.isTerminal {
        return .needsClipboardFallback(reason: "Terminal — skip AX")
    }

    // LibreOffice's AX surface is fundamentally broken for our needs: multi-line
    // selections are reported as if they were single-line (kAXSelectedText returns
    // only the first line, kAXSelectedTextRange length matches that truncated
    // text). AX-write then "succeeds" with read-back matching, but only the first
    // line gets replaced visually — the rest stays as a ghost selection that no
    // longer corresponds to an editable range. No cheap AX signal distinguishes
    // multi-line from single-line, so skip AX entirely. Clipboard's Cmd+C reads
    // the full visual selection correctly. Trade-off: a Pages-like beep on no-
    // selection because the first Cmd+C lands on an empty selection. c.
    if AppContext.isLibreOffice {
        return .needsClipboardFallback(reason: "LibreOffice — skip AX")
    }

    let systemWide = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(systemWide, kAXMessagingTimeout)

    // Short-circuit 1: nothing has focus (e.g. Finder with no text field active).
    // `kAXFocusedUIElementAttribute` returns noValue → axCopyElement gives nil.
    // One retry after 50 ms — LibreOffice is flaky here too: first seen on
    // kAXValueAttribute, the same happens on the focused query itself. c.
    let focused: AXUIElement
    if let f = axCopyElement(systemWide, kAXFocusedUIElementAttribute as String) {
        focused = f
    } else {
        Thread.sleep(forTimeInterval: 0.05)
        guard let f = axCopyElement(systemWide, kAXFocusedUIElementAttribute as String) else {
            return .needsClipboardFallback(reason: "no focused element (after retry)")
        }
        Logger.verbose("ax focused retry succeeded after 50ms")
        focused = f
    }
    AXUIElementSetMessagingTimeout(focused, kAXMessagingTimeout)

    let role = axCopyString(focused, kAXRoleAttribute as String) ?? "<unknown>"
    Logger.verbose("ax focused role=\(role)")

    // Hard refusal: never touch password fields. c.
    if role == "AXSecureTextField" {
        return .failed(reason: "secure text field — refusing to operate")
    }

    // Short-circuit: role is not in the text whitelist. Escalate immediately rather
    // than probe AX attributes that won't exist. Log already captured `role` so we
    // can extend the whitelist if a real-world text input shows up here. c.
    if !textRoleWhitelist.contains(role) {
        return .needsClipboardFallback(reason: "non-text role: \(role)")
    }

    // Pages quirk: focus stays on AXScrollArea; the real text element sits one
    // level below — via AXChildren in some apps, AXContents in Pages. One descent,
    // no recursion. From here on, work with `workingElement`. c.
    let workingElement: AXUIElement
    if role == "AXScrollArea" {
        guard let child = axDescendToTextElement(focused) else {
            return .needsClipboardFallback(reason: "scroll area: no text child found")
        }
        AXUIElementSetMessagingTimeout(child, kAXMessagingTimeout)
        workingElement = child
    } else {
        workingElement = focused
    }

    // Selection branch. Empty string and noValue both mean "no selection"; in either
    // case we fall through to the no-selection branch (substep 5). c.
    if let selection = axCopyString(workingElement, kAXSelectedTextAttribute as String), !selection.isEmpty {
        Logger.verbose("ax selection len=\(selection.count)")
        // Capture the selection range up-front — we need its location to verify the
        // write afterwards (the new selection range after a set may collapse). c.
        guard let selectionRange = axCopyCFRange(workingElement, kAXSelectedTextRangeAttribute as String) else {
            return .needsClipboardFallback(reason: "selection range unavailable")
        }
        let chars = Array(selection)
        guard let conv = selectionConversion(chars, map: map) else {
            // Selection had no letters at all (only punctuation/digits/spaces). c.
            return .nothingToConvert
        }
        let newString = String(conv.result)
        let setErr = AXUIElementSetAttributeValue(
            workingElement,
            kAXSelectedTextAttribute as CFString,
            newString as CFString
        )
        guard setErr == .success else {
            // Write rejected outright (rare — usually AX lies via .success and we'd
            // catch it via read-back instead). c.
            return .needsClipboardFallback(reason: "set selected text failed: \(setErr.rawValue)")
        }
        // Read-back: replacement now occupies [selectionRange.location, +newString.utf16.count). c.
        let expectedRange = CFRange(location: selectionRange.location, length: newString.utf16.count)
        let verdict = axReadBackVerify(workingElement, expectedRange: expectedRange, expected: newString)
        if !verdict.ok {
            Logger.verbose("ax read-back fail (selection): \(verdict.detail)")
            // Leave residual selection intact: in AX-silent-write apps (WhatsApp et al.)
            // it is the user's real editable selection, which the clipboard path needs
            // to pick up via Cmd+C. Terminal-class apps never reach here (skipped at
            // the top of this function). c.
            return .needsClipboardFallback(reason: "read-back mismatch (selection)")
        }
        return .applied(sourceAlphabet: conv.sourceAlphabet)
    }

    // No-selection branch: read the full value + cursor position, compute the run
    // in Character coordinates via the core, then translate back to UTF16 to drive
    // AX's range-based replacement. Value read uses 1-retry helper for LibreOffice. c.
    guard let fullText = axCopyValueWithRetry(workingElement) else {
        return .needsClipboardFallback(reason: "value attribute unavailable (after retry)")
    }
    guard let cursorRange = axCopyCFRange(workingElement, kAXSelectedTextRangeAttribute as String) else {
        return .needsClipboardFallback(reason: "selected range unavailable")
    }
    let cursorUtf16 = cursorRange.location

    // UTF16 offset → Character index. The initializer is non-failable and clamps to
    // endIndex on overflow, so range-check explicitly. cursorUtf16 == utf16.count is
    // valid (cursor at end-of-text). c.
    let utf16Len = fullText.utf16.count
    guard cursorUtf16 >= 0, cursorUtf16 <= utf16Len else {
        return .needsClipboardFallback(reason: "cursor utf16 offset \(cursorUtf16) out of bounds (len=\(utf16Len))")
    }
    let cursorIdx = String.Index(utf16Offset: cursorUtf16, in: fullText)
    let cursorCharIdx = fullText.distance(from: fullText.startIndex, to: cursorIdx)
    let chars = Array(fullText)

    guard let conv = runConversion(chars: chars, cursor: cursorCharIdx, map: map) else {
        // No letter to the left of cursor → nothing to convert. c.
        return .nothingToConvert
    }

    // Character index range → UTF16 offset range. utf16Offset(in:) is total chars
    // walked through utf16 view; safe for any String content including emoji. c.
    let startCharIdx = conv.replaceFrom
    let endCharIdx = conv.replaceFrom + conv.replaceLength
    let startIdx = fullText.index(fullText.startIndex, offsetBy: startCharIdx)
    let endIdx = fullText.index(fullText.startIndex, offsetBy: endCharIdx)
    let startUtf16 = startIdx.utf16Offset(in: fullText)
    let endUtf16 = endIdx.utf16Offset(in: fullText)
    var runRange = CFRange(location: startUtf16, length: endUtf16 - startUtf16)

    Logger.verbose("ax run utf16=[\(startUtf16),\(endUtf16)) chars=[\(startCharIdx),\(endCharIdx))")

    // Stage 1: select the run via kAXSelectedTextRangeAttribute. c.
    guard let rangeAX = AXValueCreate(.cfRange, &runRange) else {
        return .needsClipboardFallback(reason: "AXValueCreate failed")
    }
    let setRangeErr = AXUIElementSetAttributeValue(
        workingElement,
        kAXSelectedTextRangeAttribute as CFString,
        rangeAX
    )
    guard setRangeErr == .success else {
        return .needsClipboardFallback(reason: "set range failed: \(setRangeErr.rawValue)")
    }

    // Stage 2: write the replacement into the now-selected range. c.
    let replacementString = String(conv.replacement)
    let setTextErr = AXUIElementSetAttributeValue(
        workingElement,
        kAXSelectedTextAttribute as CFString,
        replacementString as CFString
    )
    guard setTextErr == .success else {
        return .needsClipboardFallback(reason: "set selected text failed: \(setTextErr.rawValue)")
    }

    // Read-back: replacement now occupies [startUtf16, +replacementString.utf16.count). c.
    let expectedRange = CFRange(location: startUtf16, length: replacementString.utf16.count)
    let verdict = axReadBackVerify(workingElement, expectedRange: expectedRange, expected: replacementString)
    if !verdict.ok {
        Logger.verbose("ax read-back fail (no-selection): \(verdict.detail)")
        // Leave residual selection intact: SetSelectedTextRange may have succeeded
        // even though SetSelectedText silently failed, leaving our synthetic run
        // selected. The clipboard path can then pick it up via Cmd+C as a normal
        // selection. Worst case (range also didn't apply) clipboard falls through
        // to prefix-extract, which still handles the trailing-cursor case. c.
        return .needsClipboardFallback(reason: "read-back mismatch (no-selection)")
    }
    return .applied(sourceAlphabet: conv.sourceAlphabet)
}

// Defense-in-depth for the clipboard path: positively identify a password field
// so a secure input never receives a synthetic Cmd+C. performConversionViaAX
// already refuses AXSecureTextField, but it can escalate to clipboard on an
// "unknown role" read miss; this re-checks before any event is synthesized.
// Returns true ONLY on a confirmed AXSecureTextField — any AX error returns
// false (can't confirm secure → let the normal path proceed; the system still
// blocks Cmd+C in real secure fields). c.
func focusedElementIsSecure() -> Bool {
    guard AXIsProcessTrusted() else { return false }
    let systemWide = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(systemWide, kAXMessagingTimeout)
    guard let focused = axCopyElement(systemWide, kAXFocusedUIElementAttribute as String) else {
        return false
    }
    AXUIElementSetMessagingTimeout(focused, kAXMessagingTimeout)
    return axCopyString(focused, kAXRoleAttribute as String) == "AXSecureTextField"
}

// Unified read-only conversion result for the Terminal path. AX in Terminal
// supports reads (value, cursor, selection) but writes silently fail, and the
// usual Cmd+C probe beeps on empty selection. So we resolve everything via AX
// up front and hand the caller a single instruction: delete N characters
// (Backspace), then paste `replacement`. c.
struct TerminalAXResult {
    let charactersToDelete: Int
    let replacement: String
    let sourceAlphabet: Alphabet
}

// AX-only conversion lookup for Terminal-class apps. Tries the selection first
// (covers mouse selections in Terminal's prompt area), falls back to
// runConversion on value+cursor (the typical "I just mistyped" case). Returns
// nil only when AX reads fail outright — caller treats nil as "give up
// silently, user can try mouse selection". c.
func axReadForTerminal(map: LayoutMap) -> TerminalAXResult? {
    guard AXIsProcessTrusted() else { return nil }

    let systemWide = AXUIElementCreateSystemWide()
    AXUIElementSetMessagingTimeout(systemWide, kAXMessagingTimeout)

    let focused: AXUIElement
    if let f = axCopyElement(systemWide, kAXFocusedUIElementAttribute as String) {
        focused = f
    } else {
        Thread.sleep(forTimeInterval: 0.05)
        guard let f = axCopyElement(systemWide, kAXFocusedUIElementAttribute as String) else {
            Logger.verbose("ax-read: no focused element (after retry)")
            return nil
        }
        focused = f
    }
    AXUIElementSetMessagingTimeout(focused, kAXMessagingTimeout)

    let role = axCopyString(focused, kAXRoleAttribute as String) ?? "<unknown>"
    Logger.verbose("ax-read focused role=\(role)")
    if role == "AXSecureTextField" { return nil }
    if !textRoleWhitelist.contains(role) {
        Logger.verbose("ax-read: non-text role \(role)")
        return nil
    }

    let workingElement: AXUIElement
    if role == "AXScrollArea" {
        guard let child = axDescendToTextElement(focused) else {
            Logger.verbose("ax-read: scroll area: no text child found")
            return nil
        }
        AXUIElementSetMessagingTimeout(child, kAXMessagingTimeout)
        workingElement = child
    } else {
        workingElement = focused
    }

    // Selection first. If AX exposes a non-empty selection (mouse-drag in
    // Terminal's prompt area), convert it as a multi-segment selection — same
    // semantics as the standard AX selection branch. c.
    if let selection = axCopyString(workingElement, kAXSelectedTextAttribute as String), !selection.isEmpty {
        Logger.verbose("ax-read selection len=\(selection.count)")
        // BS×N deletes at the keyboard cursor, not at the selection. A mouse
        // selection in the scrollback or mid-command would not be replaced —
        // the input line's tail would be eaten and the paste would land at the
        // cursor. Only proceed when nothing but whitespace follows the
        // selection in the buffer, i.e. the selection ends where the typed
        // input (and the cursor) ends. Refusing is the safe default — caller
        // gives up silently. Known limitation: a non-whitespace right prompt
        // (zsh RPROMPT) would make this guard refuse valid selections too. c.
        guard let fullText = axCopyValueWithRetry(workingElement),
              let selRange = axCopyCFRange(workingElement, kAXSelectedTextRangeAttribute as String),
              selRange.location >= 0,
              selRange.location + selRange.length <= fullText.utf16.count
        else {
            Logger.verbose("ax-read: can't verify selection position — refusing")
            return nil
        }
        let tailStart = String.Index(utf16Offset: selRange.location + selRange.length, in: fullText)
        guard fullText[tailStart...].allSatisfy({ $0.isWhitespace }) else {
            Logger.verbose("ax-read: selection doesn't end at input tail — refusing")
            return nil
        }
        guard let conv = selectionConversion(Array(selection), map: map) else { return nil }
        return TerminalAXResult(
            charactersToDelete: selection.count,
            replacement: String(conv.result),
            sourceAlphabet: conv.sourceAlphabet
        )
    }

    // No selection: full value + cursor → run from cursor backwards. c.
    guard let fullText = axCopyValueWithRetry(workingElement) else {
        Logger.verbose("ax-read: value attribute unavailable (after retry)")
        return nil
    }
    guard let cursorRange = axCopyCFRange(workingElement, kAXSelectedTextRangeAttribute as String) else {
        Logger.verbose("ax-read: selected range unavailable")
        return nil
    }
    let cursorUtf16 = cursorRange.location
    let utf16Len = fullText.utf16.count
    guard cursorUtf16 >= 0, cursorUtf16 <= utf16Len else {
        Logger.verbose("ax-read: cursor utf16 offset \(cursorUtf16) out of bounds (len=\(utf16Len))")
        return nil
    }
    let cursorIdx = String.Index(utf16Offset: cursorUtf16, in: fullText)
    let cursorCharIdx = fullText.distance(from: fullText.startIndex, to: cursorIdx)
    guard let run = runConversion(chars: Array(fullText), cursor: cursorCharIdx, map: map) else {
        return nil
    }
    return TerminalAXResult(
        charactersToDelete: run.replaceLength,
        replacement: String(run.replacement),
        sourceAlphabet: run.sourceAlphabet
    )
}
