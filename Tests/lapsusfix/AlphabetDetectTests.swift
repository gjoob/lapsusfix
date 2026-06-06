import Foundation

let alphabetDetectTests: [TestCase] = [
    TestCase(name: "detect_empty_is_none") {
        try expectEqual(detectAlphabet(of: ""), .none)
    },
    TestCase(name: "detect_only_punctuation_is_none") {
        try expectEqual(detectAlphabet(of: ",.!"), .none)
    },
    TestCase(name: "detect_latin_word") {
        try expectEqual(detectAlphabet(of: "abc"), .latin)
    },
    TestCase(name: "detect_cyrillic_word") {
        try expectEqual(detectAlphabet(of: "абв"), .cyrillic)
    },
    TestCase(name: "detect_latin_with_trailing_punct") {
        try expectEqual(detectAlphabet(of: "abc, "), .latin)
    },
    TestCase(name: "detect_cyrillic_with_digits") {
        try expectEqual(detectAlphabet(of: "абв 123"), .cyrillic)
    },
    TestCase(name: "detect_mixed_last_letter_wins") {
        try expectEqual(detectAlphabet(of: "hello мир"), .cyrillic)
    },
    TestCase(name: "detect_mixed_reversed_last_letter_wins") {
        try expectEqual(detectAlphabet(of: "мир hello"), .latin)
    },
    TestCase(name: "detect_uppercase_latin") {
        try expectEqual(detectAlphabet(of: "ABC"), .latin)
    },
    TestCase(name: "detect_uppercase_cyrillic") {
        try expectEqual(detectAlphabet(of: "ЯЁ"), .cyrillic)
    },
]
