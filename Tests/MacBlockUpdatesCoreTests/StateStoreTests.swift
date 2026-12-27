import Testing
import Foundation
@testable import MacBlockUpdatesCore

@Suite("StateStore")
struct StateStoreTests {
    private func makeTempDirectory() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("mb-state-test-\(UUID().uuidString)", isDirectory: true)
    }

    @Test func saveIfAbsentKeepsFirstValue() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)

        try store.saveIfAbsent(key: "prefs_AutomaticCheckEnabled", value: "1")
        try store.saveIfAbsent(key: "prefs_AutomaticCheckEnabled", value: "0")
        try store.saveIfAbsent(key: "prefs_AutomaticDownload", value: "__unset__")

        #expect(store.string(forKey: "prefs_AutomaticCheckEnabled") == "1")
        #expect(store.string(forKey: "prefs_AutomaticDownload") == "__unset__")
        #expect(store.string(forKey: "prefs_Missing") == nil)
    }

    @Test func statePersistsAcrossInstances() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }

        let first = StateStore(directory: dir)
        try first.saveIfAbsent(key: "prefs_CriticalUpdateInstall", value: "0")
        first.recordMode("block", delay: 3650)

        let second = StateStore(directory: dir)
        #expect(second.string(forKey: "prefs_CriticalUpdateInstall") == "0")
        #expect(second.mode == "block")
        #expect(second.delay == 3650)
    }

    @Test func upsertOverwritesModeAndDelay() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)

        store.recordMode("block", delay: 3650)
        store.recordMode("major-only", delay: 90)

        #expect(store.mode == "major-only")
        #expect(store.delay == 90)
        let all = store.readAll()
        #expect(all.keys.filter { $0 == "mode" }.count == 1)
        #expect(all.keys.filter { $0 == "delay" }.count == 1)
    }

    @Test func recordModeIfAbsentDoesNotOverride() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)

        store.recordModeIfAbsent("badge", delay: 3650)
        #expect(store.mode == "badge")
        store.recordModeIfAbsent("block", delay: 3650)
        #expect(store.mode == "badge")
    }

    @Test func readsShellCompatibleFormatWithDuplicatesAndUnknownLines() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let content = """
        prefs_AutomaticCheckEnabled=1
        prefs_AutomaticCheckEnabled=0
        no-equals-sign-line
        mode=block
        weird_key=value=with=equals
        """
        try Data(content.utf8).write(to: dir.appendingPathComponent("state"))

        let store = StateStore(directory: dir)
        #expect(store.string(forKey: "prefs_AutomaticCheckEnabled") == "1")
        #expect(store.string(forKey: "mode") == "block")
        #expect(store.string(forKey: "weird_key") == "value=with=equals")
        #expect(store.string(forKey: "no-equals-sign-line") == nil)
    }

    @Test func upsertPreservesOtherKeys() throws {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)

        try store.saveIfAbsent(key: "prefs_AutomaticDownload", value: "__unset__")
        store.recordMode("block", delay: 3650)
        store.recordMode("major-only", delay: 3650)

        #expect(store.string(forKey: "prefs_AutomaticDownload") == "__unset__")
        #expect(store.mode == "major-only")
    }

    @Test func removeAllDeletesDirectory() {
        let dir = makeTempDirectory()
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)

        store.recordMode("block", delay: 3650)
        #expect(FileManager.default.fileExists(atPath: dir.path))
        store.removeAll()
        #expect(!FileManager.default.fileExists(atPath: dir.path))
        #expect(store.readAll().isEmpty)
    }
}
