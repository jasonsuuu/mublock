import Foundation

/// 系统域偏好 `/Library/Preferences/com.apple.SoftwareUpdate` 的读写。
/// 通过系统自带的 `defaults` 工具操作，与系统行为保持一致（并自动通知 cfprefsd）。
public enum SystemDomainPrefs {
    public static func read(_ flag: String, domain: String = MBConstants.suDomain) -> String? {
        let result = Shell.run(MBConstants.defaultsTool, ["read", domain, flag], timeout: 5)
        guard result.succeeded else { return nil }
        let value = result.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        return value.isEmpty ? nil : value
    }

    @discardableResult
    public static func setBool(_ flag: String, _ value: Bool, domain: String = MBConstants.suDomain) -> Bool {
        let result = Shell.run(
            MBConstants.defaultsTool,
            ["write", domain, flag, "-bool", value ? "true" : "false"],
            timeout: 5
        )
        return result.succeeded
    }

    @discardableResult
    public static func delete(_ flag: String, domain: String = MBConstants.suDomain) -> Bool {
        let result = Shell.run(MBConstants.defaultsTool, ["delete", domain, flag], timeout: 5)
        return result.succeeded
    }

    /// 将 `defaults read` 的输出值翻译为布尔值（无法识别返回 nil）。
    public static func boolValue(_ raw: String?) -> Bool? {
        guard let raw else { return nil }
        switch raw.lowercased() {
        case "1", "true", "yes": return true
        case "0", "false", "no": return false
        default: return nil
        }
    }

    /// 状态展示文本：关闭 / 开启 / 未设置
    public static func stateLabel(_ raw: String?) -> String {
        guard let value = boolValue(raw) else { return "未设置" }
        return value ? "开启" : "关闭"
    }

    public static func readAll() -> [(flag: String, value: String?)] {
        MBConstants.suFlags.map { ($0, read($0)) }
    }
}
