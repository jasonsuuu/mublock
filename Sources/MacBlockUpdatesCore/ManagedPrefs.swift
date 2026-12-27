import Foundation

/// 托管偏好层（核心生效机制）。
///
/// 系统真正读取的是 `/Library/Managed Preferences/` 下的托管偏好文件，不是描述文件本体。
/// 直接写这三个 plist（root:wheel, 0644）即可压制大版本升级并消除小红点，
/// 无需描述文件、无需 GUI 确认。
public enum ManagedPrefs {
    // MARK: - 字典构造

    public static func softwareUpdateDictionary(delayDays: Int) -> [String: Any] {
        var dict: [String: Any] = [:]
        dict["forceDelayedMajorSoftwareUpdates"] = true
        dict["MajorOSManagedDeferredInstallDelay"] = delayDays
        for flag in MBConstants.suFlags {
            dict[flag] = false
        }
        dict["AutoInstallProductKeys"] = [String]()
        return dict
    }

    public static func applicationAccessDictionary(delayDays: Int) -> [String: Any] {
        return [
            "forceDelayedMajorSoftwareUpdates": true,
            "enforcedSoftwareUpdateMajorOSDeferredInstallDelay": delayDays
        ]
    }

    public static func setupAssistantDictionary() -> [String: Any] {
        return ["SkipSetupItems": ["SoftwareUpdate", "UpdateCompleted"]]
    }

    /// 恢复时使用的中性值：必须显式写 forceDelayed=false。
    /// 只删文件不够——softwareupdated 会保留之前的判定缓存。
    public static func neutralSoftwareUpdateDictionary() -> [String: Any] {
        return [
            "forceDelayedMajorSoftwareUpdates": false,
            "MajorOSManagedDeferredInstallDelay": 0
        ]
    }

    public static func neutralSetupAssistantDictionary() -> [String: Any] {
        return ["SkipSetupItems": [String]()]
    }

    public static func xmlData(_ dict: [String: Any]) throws -> Data {
        return try PropertyListSerialization.data(fromPropertyList: dict, format: .xml, options: 0)
    }

    // MARK: - 解析与判定（纯函数，便于测试）

    public static func dictionary(from data: Data) -> [String: Any]? {
        guard let plist = try? PropertyListSerialization.propertyList(from: data, options: [], format: nil) else {
            return nil
        }
        return plist as? [String: Any]
    }

    /// 返回当前生效的延迟天数；未生效返回 nil。
    public static func activeDelay(in data: Data) -> Int? {
        guard let dict = dictionary(from: data) else { return nil }
        guard let forced = dict["forceDelayedMajorSoftwareUpdates"] as? NSNumber, forced.boolValue else {
            return nil
        }
        guard let delay = dict["MajorOSManagedDeferredInstallDelay"] as? NSNumber else {
            return nil
        }
        return delay.intValue
    }

    public static func badgeSuppressed(in data: Data) -> Bool {
        guard let dict = dictionary(from: data),
              let items = dict["SkipSetupItems"] as? [Any] else {
            return false
        }
        return items.contains { ($0 as? String) == "SoftwareUpdate" }
    }

    // MARK: - 真实文件读取

    public static func activeDelay(atPath path: String = MBConstants.mpSoftwareUpdate) -> Int? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        return activeDelay(in: data)
    }

    public static func badgeSuppressed(atPath path: String = MBConstants.mpSetupAssistant) -> Bool {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return false }
        return badgeSuppressed(in: data)
    }

    public static func readDictionary(atPath path: String) -> [String: Any]? {
        guard let data = try? Data(contentsOf: URL(fileURLWithPath: path)) else { return nil }
        return dictionary(from: data)
    }

    public static func deferralActiveValue() -> Int? {
        activeDelay(atPath: MBConstants.mpSoftwareUpdate)
    }

    public static func deferralActive() -> Bool {
        deferralActiveValue() != nil
    }

    /// 小红点压制是否真正生效：配置层已写入 SkipSetupItems，且系统设置偏好里没有激活的更新角标。
    public static func badgeSuppressed() -> Bool {
        guard badgeSuppressed(atPath: MBConstants.mpSetupAssistant) else { return false }
        return !BadgeCleaner.hasActiveUpdateBadges()
    }

    // MARK: - 真实文件写入（需要 root）

    private static func write(_ dict: [String: Any], to path: String) throws {
        let data = try xmlData(dict)
        try SystemFiles.write(data, to: path, mode: 0o644, owner: 0, group: 0, createParentDirectory: true)
    }

    public static func writeSoftwareUpdate(delayDays: Int) throws {
        try write(softwareUpdateDictionary(delayDays: delayDays), to: MBConstants.mpSoftwareUpdate)
    }

    public static func writeApplicationAccess(delayDays: Int) throws {
        try write(applicationAccessDictionary(delayDays: delayDays), to: MBConstants.mpApplicationAccess)
    }

    public static func writeSetupAssistant() throws {
        try write(setupAssistantDictionary(), to: MBConstants.mpSetupAssistant)
    }

    /// 写入全部托管偏好（SoftwareUpdate + applicationaccess + SetupAssistant）。
    public static func writeAll(delayDays: Int) throws {
        try writeSoftwareUpdate(delayDays: delayDays)
        try writeApplicationAccess(delayDays: delayDays)
        try writeSetupAssistant()
    }

    /// 置为中性状态：明确关闭延迟，清空 SkipSetupItems。
    public static func writeNeutral() throws {
        let neutral = neutralSoftwareUpdateDictionary()
        try write(neutral, to: MBConstants.mpSoftwareUpdate)
        try write(neutral, to: MBConstants.mpApplicationAccess)
        try write(neutralSetupAssistantDictionary(), to: MBConstants.mpSetupAssistant)
    }
}
