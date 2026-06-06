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

// Last letter wins: scan scalars, ignore non-letters, return alphabet of last letter found. c.
func detectAlphabet(of string: String) -> Alphabet {
    var last: Alphabet = .none
    for scalar in string.unicodeScalars {
        if let cls = classify(scalar) {
            last = cls
        }
    }
    return last
}
