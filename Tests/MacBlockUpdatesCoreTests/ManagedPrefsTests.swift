import Testing
import Foundation
@testable import MacBlockUpdatesCore

@Suite("ManagedPrefs")
struct ManagedPrefsTests {
    @Test func softwareUpdatePlistStructure() throws {
        let data = try ManagedPrefs.xmlData(ManagedPrefs.softwareUpdateDictionary(delayDays: 3650))
        let dict = try #require(ManagedPrefs.dictionary(from: data))

        #expect((dict["forceDelayedMajorSoftwareUpdates"] as? NSNumber)?.boolValue == true)
        #expect((dict["MajorOSManagedDeferredInstallDelay"] as? NSNumber)?.intValue == 3650)
        for flag in MBConstants.suFlags {
            #expect((dict[flag] as? NSNumber)?.boolValue == false, "\(flag) 应为 false")
        }
        let keys = try #require(dict["AutoInstallProductKeys"] as? [Any])
        #expect(keys.isEmpty)
    }

    @Test func generatedPlistPassesPlutilLint() throws {
        let data = try ManagedPrefs.xmlData(ManagedPrefs.softwareUpdateDictionary(delayDays: 3650))
        let path = NSTemporaryDirectory() + "mb-test-\(UUID().uuidString).plist"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try data.write(to: URL(fileURLWithPath: path))
        let result = Shell.run("/usr/bin/plutil", ["-lint", path], timeout: 10)
        #expect(result.succeeded, "plutil -lint 失败：\(result.combined)")
    }

    @Test func applicationAccessPlistStructure() throws {
        let data = try ManagedPrefs.xmlData(ManagedPrefs.applicationAccessDictionary(delayDays: 3650))
        let dict = try #require(ManagedPrefs.dictionary(from: data))
        #expect((dict["forceDelayedMajorSoftwareUpdates"] as? NSNumber)?.boolValue == true)
        #expect((dict["enforcedSoftwareUpdateMajorOSDeferredInstallDelay"] as? NSNumber)?.intValue == 3650)
    }

    @Test func setupAssistantPlistStructure() throws {
        let data = try ManagedPrefs.xmlData(ManagedPrefs.setupAssistantDictionary())
        let dict = try #require(ManagedPrefs.dictionary(from: data))
        let items = try #require(dict["SkipSetupItems"] as? [String])
        #expect(items == ["SoftwareUpdate", "UpdateCompleted"])
    }

    @Test func activeDelayRoundTrip() throws {
        for delay in [1, 90, 365, 3650] {
            let data = try ManagedPrefs.xmlData(ManagedPrefs.softwareUpdateDictionary(delayDays: delay))
            #expect(ManagedPrefs.activeDelay(in: data) == delay)
        }
    }

    @Test func activeDelayIsNilForNeutralPlist() throws {
        let data = try ManagedPrefs.xmlData(ManagedPrefs.neutralSoftwareUpdateDictionary())
        #expect(ManagedPrefs.activeDelay(in: data) == nil)
    }

    @Test func activeDelayRequiresTrueFlagAndIntegerDelay() throws {
        // force 缺失
        let missingFlag: [String: Any] = ["MajorOSManagedDeferredInstallDelay": 3650]
        #expect(ManagedPrefs.activeDelay(in: try ManagedPrefs.xmlData(missingFlag)) == nil)

        // force 为 false
        let flagFalse: [String: Any] = [
            "forceDelayedMajorSoftwareUpdates": false,
            "MajorOSManagedDeferredInstallDelay": 3650
        ]
        #expect(ManagedPrefs.activeDelay(in: try ManagedPrefs.xmlData(flagFalse)) == nil)

        // 延迟缺失
        let missingDelay: [String: Any] = ["forceDelayedMajorSoftwareUpdates": true]
        #expect(ManagedPrefs.activeDelay(in: try ManagedPrefs.xmlData(missingDelay)) == nil)

        // 延迟类型不是整数
        let stringDelay: [String: Any] = [
            "forceDelayedMajorSoftwareUpdates": true,
            "MajorOSManagedDeferredInstallDelay": "3650"
        ]
        #expect(ManagedPrefs.activeDelay(in: try ManagedPrefs.xmlData(stringDelay)) == nil)

        // 不是合法 plist
        #expect(ManagedPrefs.activeDelay(in: Data("not a plist".utf8)) == nil)
    }

    @Test func badgeSuppressedParsing() throws {
        let setupData = try ManagedPrefs.xmlData(ManagedPrefs.setupAssistantDictionary())
        #expect(ManagedPrefs.badgeSuppressed(in: setupData))

        let neutralData = try ManagedPrefs.xmlData(ManagedPrefs.neutralSetupAssistantDictionary())
        #expect(!ManagedPrefs.badgeSuppressed(in: neutralData))

        let otherItems: [String: Any] = ["SkipSetupItems": ["Siri", "Privacy"]]
        #expect(!ManagedPrefs.badgeSuppressed(in: try ManagedPrefs.xmlData(otherItems)))

        #expect(!ManagedPrefs.badgeSuppressed(in: Data("garbage".utf8)))
    }
}
