import Foundation

/// 生成 `.mobileconfig` 配置描述文件。
///
/// 描述文件不是必需的——真正生效的是托管偏好文件本身。
/// 保留这个功能是因为描述文件在「系统设置 → 描述文件」里可见、可被用户查看和移除。
public enum ProfileGenerator {
    private static func uuid() -> String {
        UUID().uuidString.uppercased()
    }

    public static func profileDictionary(delayDays: Int, withSetupAssistant: Bool = true, withSoftwareUpdate: Bool = true) -> [String: Any] {
        var payloads: [[String: Any]] = []

        payloads.append([
            "PayloadType": "com.apple.applicationaccess",
            "PayloadVersion": 1,
            "PayloadIdentifier": "local.mublock.restrictions",
            "PayloadUUID": uuid(),
            "PayloadEnabled": true,
            "PayloadDisplayName": "Mublock: Major Upgrade Deferral",
            "forceDelayedMajorSoftwareUpdates": true,
            "enforcedSoftwareUpdateMajorOSDeferredInstallDelay": delayDays
        ])

        if withSetupAssistant {
            payloads.append([
                "PayloadType": "com.apple.SetupAssistant.managed",
                "PayloadVersion": 1,
                "PayloadIdentifier": "local.mublock.setupassistant",
                "PayloadUUID": uuid(),
                "PayloadEnabled": true,
                "PayloadDisplayName": "Mublock: Suppress Software Update Badge",
                "SkipSetupItems": ["SoftwareUpdate", "UpdateCompleted"]
            ])
        }

        if withSoftwareUpdate {
            var su: [String: Any] = [
                "PayloadType": "com.apple.SoftwareUpdate",
                "PayloadVersion": 1,
                "PayloadIdentifier": "local.mublock.softwareupdate",
                "PayloadUUID": uuid(),
                "PayloadEnabled": true,
                "PayloadDisplayName": "Mublock: Disable Automatic Update"
            ]
            for flag in MBConstants.suFlags {
                su[flag] = false
            }
            su["AutoInstallProductKeys"] = [String]()
            payloads.append(su)
        }

        return [
            "PayloadContent": payloads,
            "PayloadType": "Configuration",
            "PayloadVersion": 1,
            "PayloadIdentifier": MBConstants.profileIdentifier,
            "PayloadUUID": uuid(),
            "PayloadDisplayName": MBConstants.profileDisplayName,
            "PayloadDescription": "Defer major macOS upgrades, suppress the update badge, and disable automatic update checking/downloading.",
            "PayloadOrganization": "mublock",
            "PayloadScope": "System",
            "PayloadRemovalDisallowed": false
        ]
    }

    public static func generate(delayDays: Int) throws -> Data {
        let dict = profileDictionary(delayDays: delayDays)
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }
}
