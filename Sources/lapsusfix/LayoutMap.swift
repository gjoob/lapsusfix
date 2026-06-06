import Foundation

// Positional QWERTY <-> Mac Russian map. Letters + signs that differ between layouts.
// Signs identical in both layouts (digits, !, (, ), _, +, ?) are intentionally omitted —
// apply(_:) returns them unchanged via passthrough. c.
struct LayoutMap {
    let enToRu: [Character: Character]
    let ruToEn: [Character: Character]

    func applyEnToRu(_ c: Character) -> Character {
        return enToRu[c] ?? c
    }

    func applyRuToEn(_ c: Character) -> Character {
        return ruToEn[c] ?? c
    }

    // Whether the character appears as a key in either direction of the conversion
    // table. Used by extractRun to treat anything outside the table as a run-stopper
    // (whitespace, digits, '!', '(', ')', emoji, etc. — none of these belong in a
    // word the user mistyped in the wrong layout). c.
    func isKnown(_ c: Character) -> Bool {
        return enToRu[c] != nil || ruToEn[c] != nil
    }

    // Build from a flat list of (en, ru) pairs. ruToEn inverted with first-write-wins
    // so that if a user calibrates a layout with duplicate ru values, the earlier
    // entry is the one that survives in the reverse direction. c.
    init(pairs: [(Character, Character)]) {
        var en2ru: [Character: Character] = [:]
        var ru2en: [Character: Character] = [:]
        for (en, ru) in pairs {
            en2ru[en] = ru
            if ru2en[ru] == nil {
                ru2en[ru] = en
            }
        }
        self.enToRu = en2ru
        self.ruToEn = ru2en
    }

    init(enToRu: [Character: Character]) {
        var ru2en: [Character: Character] = [:]
        for (en, ru) in enToRu {
            if ru2en[ru] == nil {
                ru2en[ru] = en
            }
        }
        self.enToRu = enToRu
        self.ruToEn = ru2en
    }

    // Default: Apple stock "Russian" Mac layout (not "Russian — PC").
    // Entries with identical en/ru characters (digits, !, (, ), _, +, /, ?) are omitted —
    // apply(_:) returns them unchanged via passthrough. c.
    static let `default`: LayoutMap = LayoutMap(pairs: [
        // top row
        ("`", "]"), ("~", "["),
        ("@", "\""),
        ("#", "№"),
        ("$", "%"),
        ("%", ":"),
        ("^", ","),
        ("&", "."),
        ("*", ";"),

        // q-row unshifted
        ("q", "й"), ("w", "ц"), ("e", "у"), ("r", "к"), ("t", "е"),
        ("y", "н"), ("u", "г"), ("i", "ш"), ("o", "щ"), ("p", "з"),
        ("[", "х"), ("]", "ъ"), ("\\", "ё"),
        // q-row shifted
        ("Q", "Й"), ("W", "Ц"), ("E", "У"), ("R", "К"), ("T", "Е"),
        ("Y", "Н"), ("U", "Г"), ("I", "Ш"), ("O", "Щ"), ("P", "З"),
        ("{", "Х"), ("}", "Ъ"), ("|", "Ё"),

        // a-row unshifted
        ("a", "ф"), ("s", "ы"), ("d", "в"), ("f", "а"), ("g", "п"),
        ("h", "р"), ("j", "о"), ("k", "л"), ("l", "д"),
        (";", "ж"), ("'", "э"),
        // a-row shifted
        ("A", "Ф"), ("S", "Ы"), ("D", "В"), ("F", "А"), ("G", "П"),
        ("H", "Р"), ("J", "О"), ("K", "Л"), ("L", "Д"),
        (":", "Ж"), ("\"", "Э"),

        // z-row unshifted
        ("z", "я"), ("x", "ч"), ("c", "с"), ("v", "м"), ("b", "и"),
        ("n", "т"), ("m", "ь"),
        (",", "б"), (".", "ю"),
        // z-row shifted
        ("Z", "Я"), ("X", "Ч"), ("C", "С"), ("V", "М"), ("B", "И"),
        ("N", "Т"), ("M", "Ь"),
        ("<", "Б"), (">", "Ю"),
    ])
}
