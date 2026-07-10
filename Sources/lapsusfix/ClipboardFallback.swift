import AppKit
import CoreGraphics
import Foundation

// Outcome of the clipboard-based conversion path. Symmetric to AXOperationOutcome
// in spirit but doesn't escalate further — clipboard is the last resort. c.
enum ClipboardOutcome {
    case applied(sourceAlphabet: Alphabet)
    case nothingToConvert
    case failed(reason: String)
}

// Give the user a moment to release the hotkey modifiers before we start
// synthesizing Cmd+C / Cmd+V. If our synthetic events fire while they are
// still physically held, the focused app may see them merged into the shortcut
// (e.g. Ctrl+Cmd+Fn+C instead of plain Cmd+C), which is unreliable. 80 ms is a
// comfortable margin for a normal tap. c.
private let kHotkeyReleaseDelay: TimeInterval = 0.08

// How long to wait for the focused app to consume our synthesized Cmd+V before
// we overwrite the clipboard with the user's snapshot. Fixed (we have no signal
// to wait on — the paste itself doesn't bump changeCount). Picked generously
// because the failure mode is silent and ugly: if restore happens BEFORE the
// app reads the paste, the app sees an empty clipboard and replaces the
// selection with nothing — the user's word "vanishes". Observed in Safari
// web-inputs right after window switching, when WebKit is cold. c.
private let kPostPasteSettleDelay: TimeInterval = 0.2

func performConversionViaClipboard(map: LayoutMap) -> ClipboardOutcome {
    // Defense-in-depth: refuse a password field before synthesizing Cmd+C, in
    // case the AX path escalated here on an unread role rather than refusing. c.
    if focusedElementIsSecure() {
        Logger.verbose("clipboard: focused is secure field — refusing")
        return .failed(reason: "secure text field")
    }
    let pb = NSPasteboard.general

    // 1. Snapshot the user's clipboard per buffer policy (500 KB / text-only). c.
    let saved = pasteboardSnapshotText()
    Logger.verbose("clipboard snapshot=\(saved.map { "text(\($0.utf8.count)B)" } ?? "skip(non-text or >500KB)")")

    // 2. Let modifiers from the hotkey settle. c.
    Thread.sleep(forTimeInterval: kHotkeyReleaseDelay)

    // Terminal short-circuit: skip the Cmd+C probe entirely. Cmd+C on empty
    // selection in Terminal triggers the system beep, and arrow keys would
    // inject ANSI escape garbage into the shell. AX reads, however, work fine
    // in Terminal — selection (if any) or value+cursor. Compute the run via AX,
    // delete with BS×N, paste via clipboard. c.
    if AppContext.isTerminal {
        return terminalEntry(snapshot: saved, map: map)
    }

    // 3. First Cmd+C. If changeCount doesn't bump, there's no selection AND we're
    //    not in a Chromium app (which would phantom-copy the line). Go to the
    //    prefix-extract branch (our own extractRun on the line prefix). c.
    let cnt1 = pb.changeCount
    sendKey(KeyCode.c, modifiers: .maskCommand)
    let hadCopy = pasteboardWaitForChange(initialCount: cnt1)

    if !hadCopy {
        Logger.verbose("clipboard no-selection: extracting via prefix+runConversion")
        return noSelectionViaPrefix(snapshot: saved, map: map)
    }

    // 4. Cmd+C bumped changeCount. captured1 is in the pasteboard. Some apps
    //    (older MarkText builds; current ones don't bump at all on empty
    //    selection) bump changeCount on Cmd+C even with no
    //    selection, but the plain-text payload is empty — treat that as
    //    "no selection" and re-route to prefix-extract. In Chromium
    //    Electron apps (Obsidian, VSCode, Slack, Discord) Cmd+C without a
    //    selection "phantom-copies" the whole current line, so changeCount bumps
    //    even when the user had no selection. The pasteboard contents alone
    //    can't distinguish phantom from a real multi-word selection (HTML is
    //    wrapped in <p> in both cases). We probe behaviourally with Shift+Left. c.
    let captured1 = pb.string(forType: .string) ?? ""
    let types = pb.types?.map { $0.rawValue } ?? []
    // Apps where Cmd+C without a selection phantom-copies the current word/line.
    // Each identifies itself with its own custom UTI:
    //   - Chromium-Electron (Claude Desktop, Obsidian, VSCode, ...): `org.chromium.*`
    //   - Zed (native Rust): `zed-*`
    //   - Sublime Text (native, code editor): `sublime-text-extra` (and a `dyn.*`
    //     dynamic UTI alongside, which we ignore — dynamic UTIs are unstable).
    // All three need the Shift+Left probe to tell a real selection from a phantom
    // copy. Middle-`\n\n` collapse, however, is Slate-composer-specific (Chromium-
    // only) — Zed and Sublime treat `\n\n` as two real newlines, not a paragraph
    // break, so it must not be collapsed there. c.
    let isChromiumApp    = types.contains { $0.hasPrefix("org.chromium.") }
    let isZedApp         = types.contains { $0.hasPrefix("zed-") }
    let isSublimeTextApp = types.contains { $0.hasPrefix("sublime-") }
    let needsProbe       = isChromiumApp || isZedApp || isSublimeTextApp
    Logger.verbose("clipboard first Cmd+C: len=\(captured1.count) chromium=\(isChromiumApp) zed=\(isZedApp) sublime=\(isSublimeTextApp) types=\(types)")

    if captured1.isEmpty {
        Logger.verbose("clipboard: bump but empty plain-text → prefix-extract")
        return noSelectionViaPrefix(snapshot: saved, map: map)
    }

    if !needsProbe {
        return convertAndPaste(captured1, snapshot: saved, map: map, collapseMiddleNewlines: false)
    }

    // 5. Chromium probe via Shift+Left. Distinguishes real selection from
    //    phantom whole-line copy via *substring containment* of captured2
    //    relative to captured1.
    //
    //    Two real-selection cases (geometry of Shift+Left under the two
    //    possible anchor positions):
    //    - Anchor right, focus left (typical drag from start to end of word):
    //      Shift+Left moves focus further left, *extending* selection by N
    //      chars at the front. N is usually 1, but in Claude Desktop's Slate
    //      composer it can be 2+ when focus is already at the start of a
    //      paragraph (Shift+Left jumps over "\n\n" + any markdown indent in
    //      one keystroke). So captured2 ends with captured1, length grows by
    //      N. Signal: captured2.hasSuffix(captured1) && diff > 0.
    //    - Anchor left, focus right (rarer, drag right-to-left): Shift+Left
    //      moves focus left, *shrinking* selection by 1 char from the right.
    //      captured2 is a strict prefix of captured1, length shrinks by 1.
    //      Signal: captured1.hasPrefix(captured2) && diff == -1. Restricted to
    //      ±1 specifically to avoid false-positives where a phantom 1-char
    //      capture (captured2="h") happens to match the first char of a long
    //      phantom-copied line (captured1="hello world").
    //
    //    Phantom whole-line (Chromium copies the whole logical line without
    //    a real selection): captured2 is a new 1-char synthetic selection
    //    near the cursor, structurally unrelated to captured1. Neither
    //    hasSuffix nor hasPrefix holds (or only by accident, excluded by the
    //    length checks above).
    //
    //    Restore: Shift+Right × |diff|. One Shift+Right per char the focus
    //    advanced — in cases where focus extends by 2/6/2 due to
    //    Claude's paragraph-boundary jump, a single Shift+Right would leave
    //    "\n" trailing in the selection and Cmd+V would eat a newline. c.
    let L1 = captured1.count
    sendKey(KeyCode.leftArrow, modifiers: .maskShift)
    let cntProbe = pb.changeCount
    sendKey(KeyCode.c, modifiers: .maskCommand)
    // If the probe Cmd+C doesn't bump changeCount (e.g. Shift+Left shrank a
    // 1-char selection to nothing and the app doesn't copy an empty selection —
    // MarkText), captured2 is a stale re-read of captured1. That routes through
    // the equality path below into probe 2, whose Shift+Right undoes the
    // shrink — the correct outcome. Logged so misbehaving apps stay visible. c.
    let bumped2 = pasteboardWaitForChange(initialCount: cntProbe)
    let captured2 = pb.string(forType: .string) ?? ""
    let L2 = captured2.count
    Logger.verbose("clipboard chromium probe captured: bump=\(bumped2) c1=\"\(captured1.prefix(30))\" c2=\"\(captured2.prefix(30))\"")

    let isExtendLeft  = captured1 != captured2 && captured2.hasSuffix(captured1)
    let isShrinkRight = captured1 != captured2 && captured1.hasPrefix(captured2) && (L1 - L2 == 1)

    if isExtendLeft || isShrinkRight {
        // Restore is *always* a single Shift+Right, regardless of diff.
        //
        // For diff=1 (typical char-step extension or shrink) one Shift+Right
        // moves focus one char and restores captured1 exactly.
        //
        // For diff>1 caused by Slate's atomic paragraph-boundary jump
        // (Shift+Left over "\n\n" + any indent counts as one keystroke and
        // moves focus past the whole boundary), one Shift+Right is also one
        // atomic jump *back* — focus lands precisely at the start of the
        // current paragraph, restoring captured1. Multiple Shift+Right would
        // overshoot: the first jumps the boundary, the second starts eating
        // chars off the front of captured1.
        //
        // Pasting captured1's conversion over captured1 selection avoids
        // touching the structural boundary at all — Slate replaces text-only
        // and keeps the paragraph break intact. Middle-paragraph collapse
        // (handled in convertAndPaste) deals with internal "\n\n" inside
        // multi-line captures. c.
        Logger.verbose("clipboard chromium probe: L1=\(L1) L2=\(L2) → real selection, restoring via Shift+Right×1")
        sendKey(KeyCode.rightArrow, modifiers: .maskShift)
        return convertAndPaste(captured1, snapshot: saved, map: map, collapseMiddleNewlines: isChromiumApp && AppContext.shouldCollapseMiddleNewlines)
    }

    // Second probe — only if Shift+Left was a verbatim no-op (captured1==captured2).
    // This catches real selections whose upper bound is at the absolute left edge
    // of the document or the current logical line in editors that refuse to
    // extend focus leftward beyond it (Evernote, both for
    // selection-to-start-of-line and for multi-line selections where focus is at
    // bottom-line end). Shift+Right then either shrinks-from-left (anchor right,
    // focus left at edge) or extends-right (anchor left, focus right). A phantom
    // whole-line, having no real selection, won't react in the same way — Cmd+C
    // copies the same content again. c.
    if captured1 == captured2 {
        let cntProbe2 = pb.changeCount
        sendKey(KeyCode.rightArrow, modifiers: .maskShift)
        sendKey(KeyCode.c, modifiers: .maskCommand)
        // No-bump here means the Shift+Right selection was empty too (or the
        // app is slow to serve the copy). The stale re-read then equals c1, so
        // the shrink/extend matches below can't false-positive — it lands in
        // the both-no-op branch, where pasting over the original selection is
        // still the right action. c.
        let bumped3 = pasteboardWaitForChange(initialCount: cntProbe2)
        let captured3 = pb.string(forType: .string) ?? ""
        let L3 = captured3.count
        Logger.verbose("clipboard chromium probe2: bump=\(bumped3) c1=\"\(captured1.prefix(30))\" c3=\"\(captured3.prefix(30))\"")

        let isShrinkLeft  = captured1 != captured3 && captured1.hasSuffix(captured3) && (L1 - L3 == 1)
        let isExtendRight = captured1 != captured3 && captured3.hasPrefix(captured1) && (L3 - L1 == 1)

        if isShrinkLeft || isExtendRight {
            Logger.verbose("clipboard chromium probe2: L1=\(L1) L3=\(L3) → real selection, restoring via Shift+Left×1")
            sendKey(KeyCode.leftArrow, modifiers: .maskShift)
            return convertAndPaste(captured1, snapshot: saved, map: map, collapseMiddleNewlines: isChromiumApp && AppContext.shouldCollapseMiddleNewlines)
        }

        // Both Shift+Left and Shift+Right are verbatim no-ops: the editor refuses
        // to move focus in either direction. Strong signal of a real selection
        // whose bounds touch absolute edges (start-of-document, or end-of-logical-
        // line in editors like Evernote that don't propagate focus across those
        // boundaries). Phantom whole-line copy in Slate-like editors does move
        // focus normally, so a double verbatim no-op virtually rules out phantom.
        // No restore needed — neither arrow key moved anything. c.
        if captured1 == captured3 {
            Logger.verbose("clipboard chromium probe2: both arrows no-op → edge-case real selection")
            return convertAndPaste(captured1, snapshot: saved, map: map, collapseMiddleNewlines: isChromiumApp && AppContext.shouldCollapseMiddleNewlines)
        }
        // Shift+Right did something unexpected — fall through to phantom path. c.
    }

    Logger.verbose("clipboard chromium probe: L1=\(L1) L2=\(L2) → phantom whole-line, falling back to prefix-extract")
    // Collapse the probe selection. Right Arrow puts the cursor back at the
    // original position (right edge of the 1-char Shift+Left selection). c.
    sendKey(KeyCode.rightArrow)
    return noSelectionViaPrefix(snapshot: saved, map: map)
}

// Terminal-only path: AX read (selection or run), then delete N chars + paste.
// Bypasses the Cmd+C probe so we don't trip the system beep on empty selection.
// If AX returns nil (Terminal flaky, no focused element), silently give up. c.
private func terminalEntry(snapshot: String?, map: LayoutMap) -> ClipboardOutcome {
    guard let r = axReadForTerminal(map: map) else {
        Logger.verbose("clipboard: Terminal AX-read returned nil — giving up silently")
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    if r.replacement.utf8.count > kConversionLimitBytes {
        Logger.verbose("clipboard: Terminal result=\(r.replacement.utf8.count)B > limit; skipping")
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    for _ in 0..<r.charactersToDelete {
        sendKey(KeyCode.delete)
    }
    pasteboardSetString(r.replacement)
    sendKey(KeyCode.v, modifiers: .maskCommand)
    Thread.sleep(forTimeInterval: kPostPasteSettleDelay)
    pasteboardRestoreText(snapshot)
    Logger.verbose("clipboard: Terminal applied source=\(r.sourceAlphabet) delete=\(r.charactersToDelete) result=\(r.replacement.utf8.count)B")
    return .applied(sourceAlphabet: r.sourceAlphabet)
}

// No-selection / phantom path: capture the line *prefix* (from cursor to start
// of line) via Shift+Cmd+Left, run our own extractRun on it (so punctuation
// listed in LayoutMap stays inside the run — system Shift+Option+Left stops
// on commas/colons, ours doesn't), then re-select exactly the run length via
// Shift+Left ×N before pasting. Works in any app, replaces the previous
// Shift+Option+Left-based logic. c.
private func noSelectionViaPrefix(snapshot: String?, map: LayoutMap) -> ClipboardOutcome {
    let pb = NSPasteboard.general

    sendKey(KeyCode.leftArrow, modifiers: [.maskShift, .maskCommand])
    let cnt = pb.changeCount
    sendKey(KeyCode.c, modifiers: .maskCommand)
    let copied = pasteboardWaitForChange(initialCount: cnt)
    if !copied {
        // Empty line / app didn't honour Shift+Cmd+Left. Try to undo our
        // selection move just in case something did get selected. c.
        Logger.verbose("clipboard prefix-extract: nothing copied")
        sendKey(KeyCode.rightArrow)
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    let prefix = pb.string(forType: .string) ?? ""
    if prefix.utf8.count > kConversionLimitBytes {
        Logger.verbose("clipboard prefix=\(prefix.utf8.count)B > limit \(kConversionLimitBytes)B; skipping")
        sendKey(KeyCode.rightArrow)
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    let prefixChars = Array(prefix)
    guard let run = runConversion(chars: prefixChars, cursor: prefixChars.count, map: map) else {
        Logger.verbose("clipboard prefix-extract: no convertible run in prefix=\(prefix.utf8.count)B")
        sendKey(KeyCode.rightArrow)
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    // Three strategies for replacing only the trailing run inside the Shift+Cmd+Left
    // selection — apps disagree on what stays alive after Cmd+C and on how
    // faithfully Cmd+C serializes the selection:
    //
    // - **Arrow-cycle (default).** Right Arrow collapses to the right edge of the
    //   prefix selection, Shift+Left × runLength re-selects exactly the run,
    //   Cmd+V replaces it. Works in every Cocoa/web/Electron app we've checked
    //   (Firefox, WhatsApp, Evernote, Pages, TextEdit, Claude Desktop,
    //   Zed, Sublime, Notes, ...) — most of them either collapse selection on
    //   Cmd+C or keep it but still let Shift+Left re-grow it from the right
    //   edge. Correct only while the capture length matches the on-screen
    //   selection length.
    //
    // - **Full-prefix replace (LibreOffice).** LibreOffice's Right Arrow
    //   collapses Shift+Cmd+Left selection to the *left* edge (start of line)
    //   instead of the right, so the arrow cycle bleeds into the previous line.
    //   Workaround: build a new full prefix (unchanged head + converted run) and
    //   Cmd+V the lot — the still-active Shift+Cmd+Left selection covers the
    //   whole prefix, so Cmd+V replaces it cleanly. LibreOffice's selection
    //   doesn't collapse on Cmd+C, so this path is safe there specifically.
    //
    // - **Cmd+Backspace + full-prefix paste (MarkText).** MarkText trims trailing
    //   whitespace while serializing the copy, so the capture can be shorter
    //   than the on-screen selection; arrow-cycle counts derived from the
    //   capture then re-select a range shifted right by the trimmed amount,
    //   corrupting the run head (the "аforest" bug). Selection state after the
    //   capture is untrustworthy, too: a re-issued Shift+Cmd+Left (first fix
    //   attempt) deselected the still-alive prefix selection instead of
    //   no-op'ing, and Cmd+V landed at the collapsed cursor. So don't depend
    //   on selection state at all: Cmd+Backspace deletes the prefix from
    //   either state — the live selection (which IS the prefix) if one
    //   survives, or to start of visual line (the same boundary Shift+Cmd+Left
    //   selects by) if collapsed — both semantics hand-verified in MarkText
    //   2026-07-10. Then Cmd+V inserts the rebuilt full prefix. The trimmed
    //   whitespace is absent from every pasteboard flavor (checked plain +
    //   Chromium types, 2026-07), so it stays eaten — same tolerable loss as
    //   MarkText's real-selection path. c.
    let result: String
    if AppContext.isLibreOffice {
        let unchangedCount = prefixChars.count - run.replaceLength
        let unchanged = String(prefixChars.prefix(unchangedCount))
        result = unchanged + String(run.replacement)
        Logger.verbose("clipboard prefix-extract: LibreOffice full-prefix replace")
    } else if AppContext.isMarkText {
        let unchangedCount = prefixChars.count - run.replaceLength
        let unchanged = String(prefixChars.prefix(unchangedCount))
        result = unchanged + String(run.replacement)
        sendKey(KeyCode.delete, modifiers: .maskCommand)
        Logger.verbose("clipboard prefix-extract: MarkText Cmd+BS + full-prefix paste")
    } else {
        sendKey(KeyCode.rightArrow)
        for _ in 0..<run.replaceLength {
            sendKey(KeyCode.leftArrow, modifiers: .maskShift)
        }
        result = String(run.replacement)
    }
    pasteboardSetString(result)
    sendKey(KeyCode.v, modifiers: .maskCommand)
    Thread.sleep(forTimeInterval: kPostPasteSettleDelay)
    pasteboardRestoreText(snapshot)
    Logger.verbose("clipboard prefix-extract: applied source=\(run.sourceAlphabet) prefix=\(prefix.utf8.count)B runLen=\(run.replaceLength) result=\(result.utf8.count)B")
    return .applied(sourceAlphabet: run.sourceAlphabet)
}

// Conversion+paste tail used when we already have the right selection in place
// (real-selection branches). Runs the multi-segment selectionConversion on the
// text we captured.
//
// collapseMiddleNewlines: Slate-composer fix. Plain-text paste in Slate-based
// editors (Claude Desktop, likely Slack/Discord/Obsidian) treats every "\n"
// as a paragraph break, so a paste of "foo\n\nbar" produces *two* breaks (one
// extra blank line). Collapsing internal "\n\n" → "\n" in the replacement
// before pasting matches Slate's parser. Leading "\n" run is preserved
// untouched (replacing the leading boundary would shift text into the previous
// paragraph). Per-app opt-out via AppContext.chromiumAppsSkippingNewlineCollapse. c.
private func convertAndPaste(
    _ text: String,
    snapshot: String?,
    map: LayoutMap,
    collapseMiddleNewlines: Bool
) -> ClipboardOutcome {
    if text.isEmpty {
        Logger.verbose("clipboard: empty capture, nothing to convert")
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    if text.utf8.count > kConversionLimitBytes {
        Logger.verbose("clipboard: capture=\(text.utf8.count)B > limit \(kConversionLimitBytes)B; skipping")
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    guard let conv = selectionConversion(Array(text), map: map) else {
        Logger.verbose("clipboard: selectionConversion returned nil (no letters in capture)")
        pasteboardRestoreText(snapshot)
        return .nothingToConvert
    }
    var result = String(conv.result)
    if collapseMiddleNewlines && result.contains("\n\n") {
        // Preserve leading newline run, collapse "\n\n" → "\n" only in the
        // body. Leading newlines (if any) replace the boundary that Slate
        // consumed along with the captured selection — they need to stay
        // verbatim or Slate joins the result into the previous paragraph. c.
        let leadEnd = result.firstIndex(where: { !$0.isNewline }) ?? result.endIndex
        let leading = String(result[..<leadEnd])
        let body = String(result[leadEnd...]).replacingOccurrences(of: "\n\n", with: "\n")
        result = leading + body
    }
    // Known limitation: some sites and apps trim leading whitespace from
    // pasted plain text on their side (e.g. JS input handlers on google.com,
    // some search/URL fields). Our pasteboard always contains the correct
    // string with the leading space; the receiver eats it. Workaround would
    // be to put public.html alongside plain text with white-space:pre, which
    // we may add later if this becomes a real-world problem. c.
    pasteboardSetString(result)
    sendKey(KeyCode.v, modifiers: .maskCommand)
    Thread.sleep(forTimeInterval: kPostPasteSettleDelay)
    pasteboardRestoreText(snapshot)
    Logger.verbose("clipboard: applied source=\(conv.sourceAlphabet) capture=\(text.utf8.count)B result=\(result.utf8.count)B collapseNL=\(collapseMiddleNewlines)")
    return .applied(sourceAlphabet: conv.sourceAlphabet)
}
