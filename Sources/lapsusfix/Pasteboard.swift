import AppKit
import Foundation

// Two independent limits on the clipboard fallback's buffer handling:
//
// kConversionLimitBytes: the text we captured via Cmd+C (the user's selection or
// a word we extended). If it exceeds the limit, we skip conversion entirely —
// a "block" that large is almost certainly an accidental Cmd+A in a huge document,
// not a wrong-layout typo, and we don't want to risk freezing the system.
//
// kSnapshotLimitBytes: the text already sitting in the user's clipboard that we
// politely try to preserve across our operation. Generous on purpose — keeping
// an in-memory snapshot of a string costs almost nothing, and losing the user's
// clipboard is unkind. Non-text payloads (images, files) and oversized text are
// not preserved: after our op the clipboard is cleared. c.
let kConversionLimitBytes = 100 * 1024
let kSnapshotLimitBytes   = 500 * 1024

// Returns the current clipboard text if it qualifies for restore (text and
// ≤ kSnapshotLimitBytes), nil otherwise. A nil return is the caller's signal to
// clear the clipboard after the operation instead of restoring. c.
func pasteboardSnapshotText() -> String? {
    let pb = NSPasteboard.general
    guard
        let saved = pb.string(forType: .string),
        saved.utf8.count <= kSnapshotLimitBytes
    else {
        return nil
    }
    return saved
}

// Restore (or clear) the clipboard after our operation. Always calls clearContents
// first — passing nil leaves the clipboard empty, which is the policy for the
// "couldn't snapshot" case. c.
func pasteboardRestoreText(_ saved: String?) {
    let pb = NSPasteboard.general
    pb.clearContents()
    if let saved = saved {
        pb.setString(saved, forType: .string)
    }
}

// Wait until NSPasteboard.changeCount moves past initialCount, polling every
// `step` seconds up to `timeout`. Returns true if it changed within the budget,
// false on timeout. Used both as a sync barrier after synthetic Cmd+C and as a
// detector for "was there a selection at all?" — see ClipboardFallback. c.
func pasteboardWaitForChange(initialCount: Int,
                             timeout: TimeInterval = 0.2,
                             step: TimeInterval = 0.01) -> Bool {
    let deadline = Date().addingTimeInterval(timeout)
    while Date() < deadline {
        if NSPasteboard.general.changeCount != initialCount {
            return true
        }
        Thread.sleep(forTimeInterval: step)
    }
    return false
}

// Put a string into the clipboard, replacing whatever was there. Used after
// conversion to write the result that the next synthetic Cmd+V will paste. c.
func pasteboardSetString(_ s: String) {
    let pb = NSPasteboard.general
    pb.clearContents()
    pb.setString(s, forType: .string)
}
