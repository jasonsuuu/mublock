import Testing
import Foundation
@testable import MacBlockUpdatesCore

@Suite("ProfileGenerator")
struct ProfileGeneratorTests {
    @Test func generatedProfileStructure() throws {
        let data = try ProfileGenerator.generate(delayDays: 3650)
        let plist = try PropertyListSerialization.propertyList(from: data, options: [], format: nil)
        let profile = try #require(plist as? [String: Any])

        #expect(profile["PayloadType"] as? String == "Configuration")
        #expect(profile["PayloadIdentifier"] as? String == "local.mublock.profile")
        #expect(profile["PayloadDisplayName"] as? String == "Mublock: macOS Update Shield")
        #expect(profile["PayloadScope"] as? String == "System")
        #expect((profile["PayloadVersion"] as? NSNumber)?.intValue == 1)
        #expect((profile["PayloadRemovalDisallowed"] as? NSNumber)?.boolValue == false)

        let payloads = try #require(profile["PayloadContent"] as? [[String: Any]])
        #expect(payloads.count == 3)

        let identifiers = payloads.compactMap { $0["PayloadIdentifier"] as? String }
        #expect(identifiers == [
            "local.mublock.restrictions",
            "local.mublock.setupassistant",
            "local.mublock.softwareupdate"
        ])

        let restrictions = payloads[0]
        #expect(restrictions["PayloadType"] as? String == "com.apple.applicationaccess")
        #expect((restrictions["forceDelayedMajorSoftwareUpdates"] as? NSNumber)?.boolValue == true)
        #expect((restrictions["enforcedSoftwareUpdateMajorOSDeferredInstallDelay"] as? NSNumber)?.intValue == 3650)

        let setup = payloads[1]
        #expect(setup["PayloadType"] as? String == "com.apple.SetupAssistant.managed")
        #expect(setup["SkipSetupItems"] as? [String] == ["SoftwareUpdate", "UpdateCompleted"])

        let softwareUpdate = payloads[2]
        #expect(softwareUpdate["PayloadType"] as? String == "com.apple.SoftwareUpdate")
        for flag in MBConstants.suFlags {
            #expect((softwareUpdate[flag] as? NSNumber)?.boolValue == false)
        }

        let uuids = payloads.compactMap { $0["PayloadUUID"] as? String }
        #expect(Set(uuids).count == 3)
        #expect(profile["PayloadUUID"] as? String != nil)
    }

    @Test func generatedProfilePassesPlutilLint() throws {
        let data = try ProfileGenerator.generate(delayDays: 90)
        let path = NSTemporaryDirectory() + "mb-profile-\(UUID().uuidString).mobileconfig"
        defer { try? FileManager.default.removeItem(atPath: path) }
        try data.write(to: URL(fileURLWithPath: path))
        let result = Shell.run("/usr/bin/plutil", ["-lint", path], timeout: 10)
        #expect(result.succeeded, "\(result.combined)")
    }
}
