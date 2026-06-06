import Foundation

// Helper: assert (start, run, detected) tuple equality for extractRun results. c.
private func expectRun(
    _ actual: (start: Int, run: [Character], detected: Alphabet)?,
    start: Int, run: String, detected: Alphabet,
    file: String = #file, line: Int = #line
) throws {
    guard let actual = actual else {
        throw TestFailure.assertion("\(file):\(line) expected non-nil run, got nil")
    }
    try expectEqual(actual.start, start, file: file, line: line)
    try expectEqual(String(actual.run), run, file: file, line: line)
    try expectEqual(actual.detected, detected, file: file, line: line)
}

let conversionCoreTests: [TestCase] = [
    TestCase(name: "extractRun_empty_string_is_nil") {
        try expect(extractRun(chars: [], cursor: 0, map: LayoutMap.default) == nil)
    },
    TestCase(name: "extractRun_cursor_at_start_is_nil") {
        try expect(extractRun(chars: Array("abc"), cursor: 0, map: LayoutMap.default) == nil)
    },
    TestCase(name: "extractRun_simple_latin_word") {
        try expectRun(
            extractRun(chars: Array("abc"), cursor: 3, map: LayoutMap.default),
            start: 0, run: "abc", detected: .latin
        )
    },
    TestCase(name: "extractRun_simple_cyrillic_word") {
        try expectRun(
            extractRun(chars: Array("абв"), cursor: 3, map: LayoutMap.default),
            start: 0, run: "абв", detected: .cyrillic
        )
    },
    TestCase(name: "extractRun_only_punctuation_is_nil") {
        try expect(extractRun(chars: Array(",.!"), cursor: 3, map: LayoutMap.default) == nil)
    },
    TestCase(name: "extractRun_only_digits_is_nil") {
        try expect(extractRun(chars: Array("123"), cursor: 3, map: LayoutMap.default) == nil)
    },
    TestCase(name: "extractRun_only_spaces_is_nil") {
        try expect(extractRun(chars: Array("   "), cursor: 3, map: LayoutMap.default) == nil)
    },
    TestCase(name: "extractRun_trailing_punct_in_run") {
        try expectRun(
            extractRun(chars: Array("abc,"), cursor: 4, map: LayoutMap.default),
            start: 0, run: "abc,", detected: .latin
        )
    },
    TestCase(name: "extractRun_cursor_between_letter_and_punct") {
        try expectRun(
            extractRun(chars: Array("abc,"), cursor: 3, map: LayoutMap.default),
            start: 0, run: "abc", detected: .latin
        )
    },
    TestCase(name: "extractRun_trailing_space_eaten_to_letter") {
        // Fedor's extension: whitespace/punct to the right of the last letter is
        // skipped while searching for the letter and included in the run. c.
        try expectRun(
            extractRun(chars: Array("abc, "), cursor: 5, map: LayoutMap.default),
            start: 0, run: "abc, ", detected: .latin
        )
    },
    TestCase(name: "extractRun_digits_then_space_eaten_to_letter") {
        try expectRun(
            extractRun(chars: Array("абв 123"), cursor: 7, map: LayoutMap.default),
            start: 0, run: "абв 123", detected: .cyrillic
        )
    },
    TestCase(name: "extractRun_stop_on_space_to_previous_word") {
        try expectRun(
            extractRun(chars: Array("hello мир"), cursor: 9, map: LayoutMap.default),
            start: 6, run: "мир", detected: .cyrillic
        )
    },
    TestCase(name: "extractRun_stop_on_opposite_alphabet_letter") {
        try expectRun(
            extractRun(chars: Array("пhello"), cursor: 6, map: LayoutMap.default),
            start: 1, run: "hello", detected: .latin
        )
    },
    TestCase(name: "extractRun_leading_spaces_excluded") {
        try expectRun(
            extractRun(chars: Array("   abc"), cursor: 6, map: LayoutMap.default),
            start: 3, run: "abc", detected: .latin
        )
    },
    TestCase(name: "extractRun_mixed_word_takes_tail") {
        try expectRun(
            extractRun(chars: Array("абвgh"), cursor: 5, map: LayoutMap.default),
            start: 3, run: "gh", detected: .latin
        )
    },
    TestCase(name: "extractRun_tab_stops_run_on_left") {
        // Tab acts as a word separator on the left side just like a regular space. c.
        try expectRun(
            extractRun(chars: Array("hello\tмир"), cursor: 9, map: LayoutMap.default),
            start: 6, run: "мир", detected: .cyrillic
        )
    },
    TestCase(name: "extractRun_nbsp_stops_run_on_left") {
        // U+00A0 NBSP is whitespace per CharacterSet and must stop the run too. c.
        try expectRun(
            extractRun(chars: Array("hello\u{00A0}мир"), cursor: 9, map: LayoutMap.default),
            start: 6, run: "мир", detected: .cyrillic
        )
    },
    TestCase(name: "extractRun_tab_eaten_to_letter_on_right") {
        // Tab between cursor and last letter is skipped in phase 1, included in run. c.
        try expectRun(
            extractRun(chars: Array("abc\t"), cursor: 4, map: LayoutMap.default),
            start: 0, run: "abc\t", detected: .latin
        )
    },
    TestCase(name: "extractRun_excl_mark_outside_map_stops_run") {
        // '!' is identical in both layouts and intentionally absent from LayoutMap,
        // so per the "anything outside the table is a stopper" rule it must break the run. c.
        try expectRun(
            extractRun(chars: Array("abc!def"), cursor: 7, map: LayoutMap.default),
            start: 4, run: "def", detected: .latin
        )
    },
    TestCase(name: "extractRun_digit_inside_word_stops_run") {
        // A digit between two letters of the same alphabet still stops the run
        // because digits are outside the conversion table. c.
        try expectRun(
            extractRun(chars: Array("hello1мир"), cursor: 9, map: LayoutMap.default),
            start: 6, run: "мир", detected: .cyrillic
        )
    },

    // convertRun

    TestCase(name: "convertRun_latin_to_russian_letters") {
        let result = convertRun(Array("abc"), map: LayoutMap.default, direction: .latin)
        try expectEqual(String(result), "фис")
    },
    TestCase(name: "convertRun_cyrillic_to_latin_letters") {
        // ruToEn is inverted from enToRu pairs: а→f, б→`,`, в→d. c.
        let result = convertRun(Array("абв"), map: LayoutMap.default, direction: .cyrillic)
        try expectEqual(String(result), "f,d")
    },
    TestCase(name: "convertRun_passthrough_missing_in_map") {
        // en→ru: a→ф, cyrillic б missing in enToRu → stays as is, c→с. c.
        let result = convertRun(Array("aбc"), map: LayoutMap.default, direction: .latin)
        try expectEqual(String(result), "фбс")
    },
    TestCase(name: "convertRun_punct_in_run_converted") {
        // comma is in enToRu as ",→б" (z-row key). c.
        let result = convertRun(Array("abc,"), map: LayoutMap.default, direction: .latin)
        try expectEqual(String(result), "фисб")
    },
    TestCase(name: "convertRun_direction_none_is_passthrough") {
        let result = convertRun(Array("abc"), map: LayoutMap.default, direction: .none)
        try expectEqual(String(result), "abc")
    },
    TestCase(name: "convertRun_empty_run_is_empty") {
        let result = convertRun([], map: LayoutMap.default, direction: .latin)
        try expect(result.isEmpty)
    },

    // runConversion

    TestCase(name: "runConversion_cursor_at_start_is_nil") {
        try expect(runConversion(chars: Array("hello"), cursor: 0, map: LayoutMap.default) == nil)
    },
    TestCase(name: "runConversion_only_spaces_is_nil") {
        try expect(runConversion(chars: Array("   "), cursor: 3, map: LayoutMap.default) == nil)
    },
    TestCase(name: "runConversion_latin_word") {
        // h→р, e→у, l→д, l→д, o→щ. c.
        guard let r = runConversion(chars: Array("hello"), cursor: 5, map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(r.replaceFrom, 0)
        try expectEqual(r.replaceLength, 5)
        try expectEqual(String(r.replacement), "руддщ")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "runConversion_mixed_word_takes_only_tail") {
        // "пhello" cursor=6: scan finds 'o' (.latin), extends left and stops at 'п'. c.
        guard let r = runConversion(chars: Array("пhello"), cursor: 6, map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(r.replaceFrom, 1)
        try expectEqual(r.replaceLength, 5)
        try expectEqual(String(r.replacement), "руддщ")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "runConversion_trailing_space_in_run_converted") {
        // Per new spec: trailing space/punct is eaten while searching for the letter
        // and included in the run. ",→б" by map, space passthrough. c.
        guard let r = runConversion(chars: Array("abc, "), cursor: 5, map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(r.replaceFrom, 0)
        try expectEqual(r.replaceLength, 5)
        try expectEqual(String(r.replacement), "фисб ")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "runConversion_second_press_eats_whole_word") {
        // Scenario: user typed "abc" in latin, switched layout, typed "hello" in russian
        // (came out as "руддщ"). Text is now "abcруддщ" with cursor at end.
        // First press: cyrillic tail "руддщ" → "hello". Result text: "abchello". c.
        guard let first = runConversion(chars: Array("abcруддщ"), cursor: 8, map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(first.replaceFrom, 3)
        try expectEqual(first.replaceLength, 5)
        try expectEqual(String(first.replacement), "hello")
        try expectEqual(first.sourceAlphabet, .cyrillic)

        var chars = Array("abcруддщ")
        chars.replaceSubrange(first.replaceFrom..<(first.replaceFrom + first.replaceLength), with: first.replacement)
        try expectEqual(String(chars), "abchello")

        // Second press on now-homogenous "abchello" eats the whole word in one shot. c.
        guard let second = runConversion(chars: chars, cursor: chars.count, map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(second.replaceFrom, 0)
        try expectEqual(second.replaceLength, 8)
        // a→ф, b→и, c→с, h→р, e→у, l→д, l→д, o→щ. c.
        try expectEqual(String(second.replacement), "фисруддщ")
        try expectEqual(second.sourceAlphabet, .latin)
    },

    // selectionConversion

    TestCase(name: "selectionConversion_empty_is_nil") {
        try expect(selectionConversion([], map: LayoutMap.default) == nil)
    },
    TestCase(name: "selectionConversion_only_punctuation_is_nil") {
        try expect(selectionConversion(Array(",.!"), map: LayoutMap.default) == nil)
    },
    TestCase(name: "selectionConversion_only_spaces_is_nil") {
        try expect(selectionConversion(Array("   "), map: LayoutMap.default) == nil)
    },
    TestCase(name: "selectionConversion_only_digits_is_nil") {
        try expect(selectionConversion(Array("123"), map: LayoutMap.default) == nil)
    },
    TestCase(name: "selectionConversion_pure_latin") {
        guard let r = selectionConversion(Array("hello"), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "руддщ")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "selectionConversion_pure_cyrillic") {
        guard let r = selectionConversion(Array("руддщ"), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "hello")
        try expectEqual(r.sourceAlphabet, .cyrillic)
    },
    TestCase(name: "selectionConversion_two_segments_last_alphabet_wins") {
        // "абвgh" → segments [абв](cyr) + [gh](lat). Last colored = lat. c.
        // cyr→en: а→f, б→',', в→d  ⇒  "f,d"
        // lat→ru: g→п, h→р              ⇒  "пр"
        guard let r = selectionConversion(Array("абвgh"), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "f,dпр")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "selectionConversion_neutrals_stick_left_at_alphabet_border") {
        // "abc, абв" → segments [abc, ](lat) + [абв](cyr). c.
        // lat→ru: a→ф, b→и, c→с, ,→б, space stays  ⇒  "фисб "
        // cyr→en: f,d
        guard let r = selectionConversion(Array("abc, абв"), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "фисб f,d")
        try expectEqual(r.sourceAlphabet, .cyrillic)
    },
    TestCase(name: "selectionConversion_leading_neutrals_attach_to_first_colored") {
        // ". hello" → single segment, attached to lat. c.
        // .→ю, space stays, h→р, e→у, l→д, l→д, o→щ  ⇒  "ю руддщ"
        guard let r = selectionConversion(Array(". hello"), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "ю руддщ")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "selectionConversion_trailing_neutrals_attach_to_last_segment") {
        // "hello, " → single lat segment. c.
        // h→р, e→у, l→д, l→д, o→щ, ,→б, space stays  ⇒  "руддщб "
        guard let r = selectionConversion(Array("hello, "), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "руддщб ")
        try expectEqual(r.sourceAlphabet, .latin)
    },
    TestCase(name: "selectionConversion_tab_inside_segment_passthrough") {
        // "абв\tмир" — one cyr segment (tab is non-letter, sticks). Tab not in map → passthrough. c.
        // а→f, б→',', в→d, \t→\t, м→v, и→b, р→h
        guard let r = selectionConversion(Array("абв\tмир"), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), "f,d\tvbh")
        try expectEqual(r.sourceAlphabet, .cyrillic)
    },
    TestCase(name: "selectionConversion_big_mixed_example") {
        // Two-segment example from the spec discussion. c.
        // Seg 1 (cyr): "руддщ . пщщвинуб " → ru→en
        //   р→h у→e д→l д→l щ→o space . . →&  space  п→g щ→o щ→o в→d и→b н→y у→e б→,  space
        //   ⇒ "hello & goodbye, "
        // Seg 2 (lat): "vbh^ - crfpfk gj'n&" → en→ru
        //   v→м b→и h→р ^→, space -→- space c→с r→к f→а p→з f→а k→л space g→п j→о '→э n→т &→.
        //   ⇒ "мир, - сказал поэт."
        let input = "руддщ . пщщвинуб vbh^ - crfpfk gj'n&"
        let expected = "hello & goodbye, мир, - сказал поэт."
        guard let r = selectionConversion(Array(input), map: LayoutMap.default) else {
            throw TestFailure.assertion("expected non-nil")
        }
        try expectEqual(String(r.result), expected)
        try expectEqual(r.sourceAlphabet, .latin)
    },
]
