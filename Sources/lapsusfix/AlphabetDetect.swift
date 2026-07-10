import Foundation

enum Alphabet {
    case latin
    case cyrillic
    case none
}

// Classify a single scalar; non-letters return nil so caller can skip them. c.
private func classify(_ scalar: Unicode.Scalar) -> Alphabet? {
    switch scalar.value {
    case 0x0041...0x005A, 0x0061...0x007A:
        return .latin
    case 0x0400...0x04FF:
        return .cyrillic
    default:
        return nil
    }
}

// Classify a whole Character: a letter of exactly one alphabet, or nil for
// anything else (non-letters, mixed-scalar clusters like decomposed accents).
// The conversion core builds run extraction and selection segmentation on this. c.
func letterAlphabet(_ c: Character) -> Alphabet? {
    var detected: Alphabet? = nil
    for scalar in c.unicodeScalars {
        guard let cls = classify(scalar) else { return nil }
        if let prev = detected, prev != cls { return nil }
        detected = cls
    }
    return detected
}

// Last letter wins: scan scalars, ignore non-letters, return alphabet of last letter found.
// Not used by the conversion pipeline itself (that works per-Character via
// letterAlphabet); kept as the string-level classifier for tests and diagnostics. c.
func detectAlphabet(of string: String) -> Alphabet {
    var last: Alphabet = .none
    for scalar in string.unicodeScalars {
        if let cls = classify(scalar) {
            last = cls
        }
    }
    return last
}
