import Foundation

// Allocate a unique temp dir under the system /tmp, ensure cleanup. c.
private func makeTempDir() throws -> URL {
    let dir = URL(fileURLWithPath: NSTemporaryDirectory())
        .appendingPathComponent("lapsusfix_test_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    return dir
}

private func removeDir(_ url: URL) {
    try? FileManager.default.removeItem(at: url)
}

let layoutStorageTests: [TestCase] = [
    TestCase(name: "storage_load_returns_nil_when_no_file") {
        let dir = try makeTempDir()
        defer { removeDir(dir) }
        let storage = LayoutStorage(baseDir: dir)
        try expect(storage.load() == nil)
    },

    TestCase(name: "storage_load_returns_nil_when_file_is_corrupt") {
        let dir = try makeTempDir()
        defer { removeDir(dir) }
        let storage = LayoutStorage(baseDir: dir)
        try "not json at all".write(to: storage.fileURL, atomically: true, encoding: .utf8)
        try expect(storage.load() == nil)
    },

    TestCase(name: "storage_load_returns_nil_when_shape_is_wrong") {
        let dir = try makeTempDir()
        defer { removeDir(dir) }
        let storage = LayoutStorage(baseDir: dir)
        // Valid JSON but missing en_to_ru. c.
        try "{\"other\": 1}".write(to: storage.fileURL, atomically: true, encoding: .utf8)
        try expect(storage.load() == nil)
    },

    TestCase(name: "storage_load_returns_nil_when_entries_are_multichar") {
        let dir = try makeTempDir()
        defer { removeDir(dir) }
        let storage = LayoutStorage(baseDir: dir)
        try "{\"en_to_ru\": {\"qq\": \"й\"}}".write(to: storage.fileURL, atomically: true, encoding: .utf8)
        try expect(storage.load() == nil)
    },

    TestCase(name: "storage_save_creates_dir_and_file") {
        let parent = try makeTempDir()
        defer { removeDir(parent) }
        // Use a non-existent subdirectory to verify save creates it. c.
        let dir = parent.appendingPathComponent("nested", isDirectory: true)
        let storage = LayoutStorage(baseDir: dir)
        try storage.save(LayoutMap.default)
        try expect(FileManager.default.fileExists(atPath: storage.fileURL.path))
    },

    TestCase(name: "storage_roundtrip_default_map") {
        let dir = try makeTempDir()
        defer { removeDir(dir) }
        let storage = LayoutStorage(baseDir: dir)
        try storage.save(LayoutMap.default)
        guard let loaded = storage.load() else {
            throw TestFailure.assertion("load() returned nil after save")
        }
        try expectEqual(loaded.enToRu, LayoutMap.default.enToRu)
        try expectEqual(loaded.ruToEn, LayoutMap.default.ruToEn)
    },

    TestCase(name: "storage_roundtrip_preserves_special_chars") {
        // Backslash, quote, backtick — chars that need JSON escaping. c.
        let dir = try makeTempDir()
        defer { removeDir(dir) }
        let storage = LayoutStorage(baseDir: dir)
        try storage.save(LayoutMap.default)
        let loaded = storage.load()!
        try expectEqual(loaded.applyEnToRu("\\"), "ё")
        try expectEqual(loaded.applyEnToRu("\""), "Э")
        try expectEqual(loaded.applyEnToRu("`"), "]")
    },
]
