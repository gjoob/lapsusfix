import Foundation

// Pure conversion core: no AX, no I/O, no system calls. Caller hands us [Character]
// plus integer cursor/selection; we return what to replace and with what. c.

// Result for the "no selection" case: index range to replace, replacement chars,
// and which alphabet the source run was in (caller switches system layout to opposite). c.
struct RunConversionResult: Equatable {
    let replaceFrom: Int
    let replaceLength: Int
    let replacement: [Character]
    let sourceAlphabet: Alphabet
}

// Classify a Character as a letter of one alphabet, or nil if not a single-alphabet letter. c.
private func letterAlphabet(_ c: Character) -> Alphabet? {
    var detected: Alphabet? = nil
    for scalar in c.unicodeScalars {
        let cls: Alphabet?
        switch scalar.value {
        case 0x0041...0x005A, 0x0061...0x007A:
            cls = .latin
        case 0x0400...0x04FF:
            cls = .cyrillic
        default:
            cls = nil
        }
        guard let cls = cls else { return nil }
        if let prev = detected, prev != cls { return nil }
        detected = cls
    }
    return detected
}

// Scan left from cursor and extract the run to convert. Two phases:
//   phase 1: walk left through any non-letters (whitespace, digits, punct, emoji, ...)
//            until the first letter — that letter sets `detected`. If none found, nil.
//   phase 2: from that letter walk left, extending the run through letters of the same
//            alphabet and through symbols *present in the conversion table* (`map.isKnown`).
//            Stop on: an opposite-alphabet letter, any character not in the table
//            (whitespace, digits, '!', '(', ')', emoji, ...), or start-of-string.
// Cursor convention: 0...chars.count, "position before chars[cursor]". c.
// Returns nil if cursor is at start, out of range, or no letter found left of it.
func extractRun(chars: [Character], cursor: Int, map: LayoutMap) -> (start: Int, run: [Character], detected: Alphabet)? {
    if cursor <= 0 || cursor > chars.count { return nil }

    var letterIdx = -1
    var detected: Alphabet = .none
    var i = cursor - 1
    while i >= 0 {
        if let alpha = letterAlphabet(chars[i]) {
            letterIdx = i
            detected = alpha
            break
        }
        i -= 1
    }
    if letterIdx < 0 { return nil }

    var start = letterIdx
    i = letterIdx - 1
    while i >= 0 {
        let c = chars[i]
        if let alpha = letterAlphabet(c) {
            if alpha != detected { break }
        } else if !map.isKnown(c) {
            break
        }
        start = i
        i -= 1
    }

    return (start: start, run: Array(chars[start..<cursor]), detected: detected)
}

// Apply LayoutMap character-by-character in the given direction. c.
// direction == .latin  → enToRu (source was latin, convert to russian)
// direction == .cyrillic → ruToEn
// direction == .none    → passthrough (shouldn't be called, but safe).
func convertRun(_ run: [Character], map: LayoutMap, direction: Alphabet) -> [Character] {
    switch direction {
    case .latin:
        return run.map { map.applyEnToRu($0) }
    case .cyrillic:
        return run.map { map.applyRuToEn($0) }
    case .none:
        return run
    }
}

// Composite of extractRun + convertRun. nil if nothing to convert. c.
func runConversion(chars: [Character], cursor: Int, map: LayoutMap) -> RunConversionResult? {
    guard let (start, run, detected) = extractRun(chars: chars, cursor: cursor, map: map) else {
        return nil
    }
    let replacement = convertRun(run, map: map, direction: detected)
    return RunConversionResult(
        replaceFrom: start,
        replaceLength: run.count,
        replacement: replacement,
        sourceAlphabet: detected
    )
}

// Convert a selection by segmenting it into alphabet-colored chunks (non-letters
// stick to the current open chunk; greedy-left on boundary), then converting each
// colored chunk to the opposite layout. Returns the rebuilt string and the alphabet
// of the *last* colored segment (caller switches system layout to its opposite). c.
// Returns nil if selection has no letters at all.
func selectionConversion(_ selection: [Character], map: LayoutMap) -> (result: [Character], sourceAlphabet: Alphabet)? {
    var result: [Character] = []
    var current: [Character] = []
    var currentAlpha: Alphabet = .none
    var lastColored: Alphabet = .none

    func flush() {
        if current.isEmpty { return }
        if currentAlpha == .none {
            result.append(contentsOf: current)
        } else {
            result.append(contentsOf: convertRun(current, map: map, direction: currentAlpha))
            lastColored = currentAlpha
        }
        current.removeAll(keepingCapacity: true)
    }

    for c in selection {
        if let alpha = letterAlphabet(c) {
            if currentAlpha == .none {
                currentAlpha = alpha
                current.append(c)
            } else if alpha == currentAlpha {
                current.append(c)
            } else {
                // Opposite-alphabet letter: close current segment (with its trailing
                // non-letters greedy-left), start a fresh one. c.
                flush()
                currentAlpha = alpha
                current.append(c)
            }
        } else {
            // Non-letter sticks to whatever segment is currently open. c.
            current.append(c)
        }
    }
    flush()

    if lastColored == .none {
        return nil
    }
    return (result: result, sourceAlphabet: lastColored)
}
