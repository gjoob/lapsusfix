import Carbon
import Foundation

struct InputSourceInfo {
    let id: String
    let name: String
    let languages: [String]
}

// BCP-47 primary tags of languages that use Latin script in Apple keyboard
// layouts. Stem-based: "en", "en-GB" both match via prefix. Pragmatic list —
// covers practical cases; rare scripts can be added on request. c.
private let latinLanguageWhitelist: Set<String> = [
    "en", "fr", "de", "es", "it", "pt", "nl", "sv", "da", "no", "nb", "nn",
    "fi", "is", "et", "lv", "lt", "pl", "cs", "sk", "sl", "hu", "ro", "hr",
    "sq", "tr", "mt", "ga", "eu", "ca", "gl", "vi", "cy", "gd", "br", "lb",
    "fo", "af", "id", "ms", "sw", "tl", "fil"
]

private let cyrillicLanguageWhitelist: Set<String> = [
    "ru", "uk", "be", "bg", "mk", "kk", "ky", "tg", "mn", "tt", "ba", "cv"
]

// All enabled physical keyboard layouts (excludes IME input modes). c.
func availableKeyboardLayouts() -> [InputSourceInfo] {
    guard
        let list = TISCreateInputSourceList(nil, false)?.takeRetainedValue() as? [TISInputSource]
    else { return [] }
    return list.compactMap(makeInputSourceInfo)
}

// Filters available layouts to those whose primary language uses the requested
// script. Serbian-Latin/Cyrillic disambiguated by the explicit `-Latn`/`-Cyrl`
// suffix in the language tag. c.
func keyboardLayouts(matching alphabet: Alphabet) -> [InputSourceInfo] {
    return availableKeyboardLayouts().filter { info in
        guard let primary = info.languages.first else { return false }
        if primary.contains("Latn") { return alphabet == .latin }
        if primary.contains("Cyrl") { return alphabet == .cyrillic }
        let stem = primary.split(separator: "-").first.map(String.init) ?? ""
        let whitelist = alphabet == .latin ? latinLanguageWhitelist : cyrillicLanguageWhitelist
        return whitelist.contains(stem)
    }
}

private func makeInputSourceInfo(_ source: TISInputSource) -> InputSourceInfo? {
    guard
        let categoryPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceCategory),
        let typePtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceType),
        let idPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceID)
    else { return nil }

    let category = Unmanaged<CFString>.fromOpaque(categoryPtr).takeUnretainedValue() as String
    let type = Unmanaged<CFString>.fromOpaque(typePtr).takeUnretainedValue() as String
    guard
        category == (kTISCategoryKeyboardInputSource as String),
        type == (kTISTypeKeyboardLayout as String)
    else { return nil }

    let id = Unmanaged<CFString>.fromOpaque(idPtr).takeUnretainedValue() as String

    let name: String
    if let namePtr = TISGetInputSourceProperty(source, kTISPropertyLocalizedName) {
        name = Unmanaged<CFString>.fromOpaque(namePtr).takeUnretainedValue() as String
    } else {
        name = id
    }

    let languages: [String]
    if let langsPtr = TISGetInputSourceProperty(source, kTISPropertyInputSourceLanguages) {
        languages = (Unmanaged<CFArray>.fromOpaque(langsPtr).takeUnretainedValue() as? [String]) ?? []
    } else {
        languages = []
    }

    return InputSourceInfo(id: id, name: name, languages: languages)
}

// Switches system keyboard layout. Global by design (no public per-field API).
//
// TSM (TISCreateInputSourceList / TISSelectInputSource) is main-thread-only on
// macOS 15+; calling from a background queue trips dispatch_assert_queue and
// crashes the process. Callers run on workQueue, so we hop to main. Async is
// safe because nothing in the caller depends on the result — the log line was
// already written. c.
func switchInputSource(to id: String) {
    let work = {
        let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
        guard
            let list = TISCreateInputSourceList(filter, false)?.takeRetainedValue() as? [TISInputSource],
            let source = list.first
        else {
            Logger.log("switchInputSource: source not found id=\(id)")
            return
        }
        let status = TISSelectInputSource(source)
        if status != noErr {
            Logger.log("switchInputSource: TISSelectInputSource failed status=\(status) id=\(id)")
            return
        }
        Logger.verbose("switchInputSource: ok id=\(id)")
    }
    if Thread.isMainThread {
        work()
    } else {
        DispatchQueue.main.async(execute: work)
    }
}

// Maps the alphabet we converted FROM to the layout we should switch TO.
// Reads current IDs from Preferences each call so status-bar changes take effect
// without a restart. c.
func targetInputSourceID(forSourceAlphabet sourceAlphabet: Alphabet) -> String {
    return sourceAlphabet == .latin ? Preferences.ruInputSourceID : Preferences.enInputSourceID
}
