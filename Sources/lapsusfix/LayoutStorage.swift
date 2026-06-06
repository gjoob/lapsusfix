import Foundation

// Persists LayoutMap as ~/Library/Application Support/lapsusfix/layout.json.
// JSON shape: {"en_to_ru": {"q": "й", ...}}. ruToEn is derived at load time. c.
struct LayoutStorage {
    let baseDir: URL

    init(baseDir: URL? = nil) {
        if let b = baseDir {
            self.baseDir = b
        } else {
            let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
                ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
            self.baseDir = appSupport.appendingPathComponent("lapsusfix", isDirectory: true)
        }
    }

    var fileURL: URL {
        return baseDir.appendingPathComponent("layout.json")
    }

    // Returns nil if file is absent, unreadable, malformed, or contains entries
    // whose keys/values are not exactly one Character. c.
    func load() -> LayoutMap? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        guard let raw = try? JSONSerialization.jsonObject(with: data),
              let root = raw as? [String: Any],
              let enToRuDict = root["en_to_ru"] as? [String: String]
        else { return nil }

        var enToRu: [Character: Character] = [:]
        for (k, v) in enToRuDict {
            guard k.count == 1, v.count == 1 else { return nil }
            enToRu[k.first!] = v.first!
        }
        return LayoutMap(enToRu: enToRu)
    }

    func save(_ map: LayoutMap) throws {
        try FileManager.default.createDirectory(at: baseDir, withIntermediateDirectories: true)
        var enToRuDict: [String: String] = [:]
        for (k, v) in map.enToRu {
            enToRuDict[String(k)] = String(v)
        }
        let root: [String: Any] = ["en_to_ru": enToRuDict]
        let data = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try data.write(to: fileURL, options: .atomic)
    }
}
