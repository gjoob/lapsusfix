import AppKit
import Foundation

// L/R-aware modifier identification. We resolve from `event.keyCode` of a
// .flagsChanged event — `modifierFlags` alone collapses L/R into one bit. c.
enum ModifierKey: String, Codable, Hashable, CaseIterable {
    case fn
    case capsLock
    case leftShift, rightShift
    case leftCtrl, rightCtrl
    case leftOpt, rightOpt
    case leftCmd, rightCmd

    var keyCode: UInt16 {
        switch self {
        case .leftCmd: return 55
        case .rightCmd: return 54
        case .capsLock: return 57
        case .leftShift: return 56
        case .rightShift: return 60
        case .leftCtrl: return 59
        case .rightCtrl: return 62
        case .leftOpt: return 58
        case .rightOpt: return 61
        case .fn: return 63
        }
    }

    static func from(keyCode: UInt16) -> ModifierKey? {
        return ModifierKey.allCases.first { $0.keyCode == keyCode }
    }

    // The aggregate flag this physical key contributes to .modifierFlags. c.
    var aggregateFlag: NSEvent.ModifierFlags {
        switch self {
        case .leftCmd, .rightCmd: return .command
        case .leftOpt, .rightOpt: return .option
        case .leftShift, .rightShift: return .shift
        case .leftCtrl, .rightCtrl: return .control
        case .fn: return .function
        case .capsLock: return .capsLock
        }
    }

    var displayName: String {
        switch self {
        case .fn: return "Fn"
        case .capsLock: return "⇪ Caps Lock"
        case .leftShift: return "Left ⇧"
        case .rightShift: return "Right ⇧"
        case .leftCtrl: return "Left ⌃"
        case .rightCtrl: return "Right ⌃"
        case .leftOpt: return "Left ⌥"
        case .rightOpt: return "Right ⌥"
        case .leftCmd: return "Left ⌘"
        case .rightCmd: return "Right ⌘"
        }
    }
}

// L/R-agnostic representation of "modifiers held at the moment the trigger
// modifier was pressed". Encoded as Int so it survives UserDefaults via JSON. c.
struct ModifierFlagSet: OptionSet, Codable, Hashable {
    let rawValue: Int

    static let command  = ModifierFlagSet(rawValue: 1 << 0)
    static let option   = ModifierFlagSet(rawValue: 1 << 1)
    static let shift    = ModifierFlagSet(rawValue: 1 << 2)
    static let control  = ModifierFlagSet(rawValue: 1 << 3)
    static let function = ModifierFlagSet(rawValue: 1 << 4)
    static let capsLock = ModifierFlagSet(rawValue: 1 << 5)

    static func from(_ flags: NSEvent.ModifierFlags) -> ModifierFlagSet {
        var s: ModifierFlagSet = []
        if flags.contains(.command)  { s.insert(.command) }
        if flags.contains(.option)   { s.insert(.option) }
        if flags.contains(.shift)    { s.insert(.shift) }
        if flags.contains(.control)  { s.insert(.control) }
        if flags.contains(.function) { s.insert(.function) }
        if flags.contains(.capsLock) { s.insert(.capsLock) }
        return s
    }

    static func from(_ key: ModifierKey) -> ModifierFlagSet {
        switch key.aggregateFlag {
        case .command:  return .command
        case .option:   return .option
        case .shift:    return .shift
        case .control:  return .control
        case .function: return .function
        case .capsLock: return .capsLock
        default: return []
        }
    }

    // Conventional Apple ordering for shortcut display. c.
    var symbols: String {
        var s = ""
        if contains(.control)  { s += "⌃" }
        if contains(.option)   { s += "⌥" }
        if contains(.shift)    { s += "⇧" }
        if contains(.command)  { s += "⌘" }
        if contains(.function) { s += "Fn+" }
        if contains(.capsLock) { s += "⇪" }
        return s
    }
}

enum ChordTrigger: Hashable {
    case modifierPress(ModifierKey)
}

extension ChordTrigger: Codable {
    enum CodingKeys: String, CodingKey { case kind, modifier }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .modifierPress(let m):
            try c.encode("modifierPress", forKey: .kind)
            try c.encode(m, forKey: .modifier)
        }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kind = try c.decode(String.self, forKey: .kind)
        switch kind {
        case "modifierPress":
            self = .modifierPress(try c.decode(ModifierKey.self, forKey: .modifier))
        default:
            throw DecodingError.dataCorruptedError(
                forKey: .kind, in: c,
                debugDescription: "unknown ChordTrigger kind \(kind)")
        }
    }
}

struct Chord: Codable, Hashable {
    let id: UUID
    let trigger: ChordTrigger
    let heldModifiers: ModifierFlagSet

    init(id: UUID = UUID(), trigger: ChordTrigger, heldModifiers: ModifierFlagSet) {
        self.id = id
        self.trigger = trigger
        self.heldModifiers = heldModifiers
    }

    var displayName: String {
        switch trigger {
        case .modifierPress(let m):
            return heldModifiers.symbols + m.displayName
        }
    }

    var isBareModifierPress: Bool {
        if case .modifierPress = trigger {
            return heldModifiers.isEmpty
        }
        return false
    }

    static var defaultCtrlFn: Chord {
        Chord(trigger: .modifierPress(.fn), heldModifiers: [.control])
    }
}
