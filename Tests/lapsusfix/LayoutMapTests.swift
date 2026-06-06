import Foundation

let layoutMapTests: [TestCase] = [
    TestCase(name: "layout_en_to_ru_lowercase_letter") {
        try expectEqual(LayoutMap.default.applyEnToRu("q"), "й")
    },
    TestCase(name: "layout_en_to_ru_uppercase_letter") {
        try expectEqual(LayoutMap.default.applyEnToRu("Q"), "Й")
    },
    TestCase(name: "layout_en_to_ru_slash_passthrough") {
        // '/' is identical in both layouts. c.
        try expectEqual(LayoutMap.default.applyEnToRu("/"), "/")
    },
    TestCase(name: "layout_en_to_ru_ampersand_to_period") {
        // Shift+7 is the only source of '.' in this Russian layout. c.
        try expectEqual(LayoutMap.default.applyEnToRu("&"), ".")
    },
    TestCase(name: "layout_en_to_ru_comma_to_b") {
        try expectEqual(LayoutMap.default.applyEnToRu(","), "б")
    },
    TestCase(name: "layout_en_to_ru_backtick_to_bracket") {
        try expectEqual(LayoutMap.default.applyEnToRu("`"), "]")
    },
    TestCase(name: "layout_en_to_ru_backslash_to_yo") {
        try expectEqual(LayoutMap.default.applyEnToRu("\\"), "ё")
    },
    TestCase(name: "layout_en_to_ru_passthrough_digit") {
        try expectEqual(LayoutMap.default.applyEnToRu("1"), "1")
    },
    TestCase(name: "layout_en_to_ru_passthrough_space") {
        try expectEqual(LayoutMap.default.applyEnToRu(" "), " ")
    },
    TestCase(name: "layout_en_to_ru_passthrough_question") {
        try expectEqual(LayoutMap.default.applyEnToRu("?"), "?")
    },
    TestCase(name: "layout_ru_to_en_letter") {
        try expectEqual(LayoutMap.default.applyRuToEn("й"), "q")
    },
    TestCase(name: "layout_ru_to_en_uppercase_letter") {
        try expectEqual(LayoutMap.default.applyRuToEn("Ё"), "|")
    },
    TestCase(name: "layout_ru_to_en_period_to_ampersand") {
        // ru '.' comes from Shift+7 only — reverse must produce '&'. c.
        try expectEqual(LayoutMap.default.applyRuToEn("."), "&")
    },
    TestCase(name: "layout_ru_to_en_slash_passthrough") {
        try expectEqual(LayoutMap.default.applyRuToEn("/"), "/")
    },
    TestCase(name: "layout_ru_to_en_bracket_to_backtick") {
        try expectEqual(LayoutMap.default.applyRuToEn("]"), "`")
    },
    TestCase(name: "layout_ru_to_en_passthrough_digit") {
        try expectEqual(LayoutMap.default.applyRuToEn("1"), "1")
    },
    TestCase(name: "layout_default_covers_all_letters_both_directions") {
        // Roundtrip every (en, ru) lowercase letter pair from the q/a/z rows. c.
        let pairs: [(Character, Character)] = [
            ("q","й"),("w","ц"),("e","у"),("r","к"),("t","е"),
            ("y","н"),("u","г"),("i","ш"),("o","щ"),("p","з"),
            ("a","ф"),("s","ы"),("d","в"),("f","а"),("g","п"),
            ("h","р"),("j","о"),("k","л"),("l","д"),
            ("z","я"),("x","ч"),("c","с"),("v","м"),("b","и"),
            ("n","т"),("m","ь"),
        ]
        for (en, ru) in pairs {
            try expectEqual(LayoutMap.default.applyEnToRu(en), ru)
            try expectEqual(LayoutMap.default.applyRuToEn(ru), en)
        }
    },
]
