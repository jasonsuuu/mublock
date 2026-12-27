import Foundation
import Testing
@testable import MacBlockUpdatesCore

@Suite("应用设置（SettingsStore）")
struct SettingsStoreTests {

    private func tempPath(_ name: String = "settings.json") -> String {
        let dir = NSTemporaryDirectory() + "/mublock-settings-tests-\(UUID().uuidString)"
        return dir + "/" + name
    }

    @Test func defaultSettingsUseMacwkListURL() {
        let settings = MublockSettings.default
        #expect(settings.adobeListURL == AdobeBlocklist.defaultListURL)
        #expect(settings.usesDefaultAdobeListURL)
        #expect(AdobeBlocklist.defaultListURL == "https://macwk.cn/list.txt")
    }

    @Test func loadMissingFileReturnsDefault() {
        let path = tempPath()
        #expect(SettingsStore.load(from: path) == .default)
    }

    @Test func saveAndLoadRoundTripCustomURL() throws {
        let path = tempPath()
        var settings = MublockSettings.default
        settings.adobeListURL = "https://mirror.example.com/adobe/list.txt"
        try SettingsStore.save(settings, to: path)

        let loaded = SettingsStore.load(from: path)
        #expect(loaded.adobeListURL == "https://mirror.example.com/adobe/list.txt")
        #expect(!loaded.usesDefaultAdobeListURL)
    }

    @Test func saveTrimsWhitespaceAndNormalizesDefaults() throws {
        let path = tempPath()
        try SettingsStore.save(MublockSettings(adobeListURL: "  https://example.org/list.txt \n"), to: path)
        #expect(SettingsStore.load(from: path).adobeListURL == "https://example.org/list.txt")

        // 无效地址保存时回退默认值
        try SettingsStore.save(MublockSettings(adobeListURL: "ftp://example.org/list.txt"), to: path)
        #expect(SettingsStore.load(from: path) == .default)
    }

    @Test func resetRestoresDefaults() throws {
        let path = tempPath()
        try SettingsStore.save(MublockSettings(adobeListURL: "https://example.org/list.txt"), to: path)
        #expect(SettingsStore.load(from: path).usesDefaultAdobeListURL == false)

        try SettingsStore.reset(to: path)
        #expect(SettingsStore.load(from: path).usesDefaultAdobeListURL)
        #expect(SettingsStore.load(from: path).adobeListURL == AdobeBlocklist.defaultListURL)
    }

    @Test func loadCorruptedOrInvalidFileFallsBackToDefault() throws {
        let path = tempPath()
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent,
            withIntermediateDirectories: true
        )
        try Data("not json".utf8).write(to: URL(fileURLWithPath: path))
        #expect(SettingsStore.load(from: path) == .default)

        try Data(#"{"adobeListURL":"javascript:alert(1)"}"#.utf8).write(to: URL(fileURLWithPath: path))
        #expect(SettingsStore.load(from: path) == .default)
    }

    @Test func normalizedAdobeURLAcceptsOnlyHTTPAndHTTPS() {
        #expect(SettingsStore.normalizedAdobeURL("https://macwk.cn/list.txt") == "https://macwk.cn/list.txt")
        #expect(SettingsStore.normalizedAdobeURL("  http://127.0.0.1:8080/list.txt  ") == "http://127.0.0.1:8080/list.txt")
        #expect(SettingsStore.normalizedAdobeURL("") == nil)
        #expect(SettingsStore.normalizedAdobeURL("   ") == nil)
        #expect(SettingsStore.normalizedAdobeURL("macwk.cn/list.txt") == nil)
        #expect(SettingsStore.normalizedAdobeURL("ftp://macwk.cn/list.txt") == nil)
        #expect(SettingsStore.normalizedAdobeURL("https://macwk.cn/list .txt") == nil)
        #expect(SettingsStore.normalizedAdobeURL("https:///list.txt") == nil)
    }
}
