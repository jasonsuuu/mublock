import Foundation

/// 应用设置（由 mublock 安装目录之外的用户配置保存，CLI 与 GUI 共用）。
public struct MublockSettings: Codable, Equatable, Sendable {
    /// 下载 Adobe 遥测域名列表使用的地址。
    public var adobeListURL: String

    public init(adobeListURL: String = AdobeBlocklist.defaultListURL) {
        self.adobeListURL = adobeListURL
    }

    public static let `default` = MublockSettings()

    public var usesDefaultAdobeListURL: Bool {
        adobeListURL == AdobeBlocklist.defaultListURL
    }
}

/// 读写 `~/Library/Application Support/mublock/settings.json`。
///
/// 以 root 运行的 CLI（例如由 GUI 通过 osascript 提权）不会写这个文件，
/// 只会读取；定位用户主目录时按 SUDO_USER → 控制台登录用户 → 当前 HOME 的顺序解析。
public enum SettingsStore {
    public static var settingsDirectory: String {
        userHomeDirectory + "/Library/Application Support/mublock"
    }

    public static var settingsFile: String {
        settingsDirectory + "/settings.json"
    }

    /// 原始登录用户的主目录。
    public static var userHomeDirectory: String {
        if let sudoUser = ProcessInfo.processInfo.environment["SUDO_USER"],
           !sudoUser.isEmpty,
           sudoUser != "root",
           let pw = getpwnam(sudoUser) {
            return String(cString: pw.pointee.pw_dir)
        }
        if geteuid() == 0,
           let attributes = try? FileManager.default.attributesOfItem(atPath: "/dev/console"),
           let owner = attributes[.ownerAccountID] as? NSNumber,
           owner.uint32Value != 0,
           let pw = getpwnam(owner.stringValue) ?? getpwuid(owner.uint32Value) {
            return String(cString: pw.pointee.pw_dir)
        }
        return NSHomeDirectory()
    }

    /// 校验并规范化 Adobe 清单地址；无效时返回 nil。
    public static func normalizedAdobeURL(_ raw: String) -> String? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(where: { $0.isWhitespace }) else { return nil }
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host,
              !host.isEmpty else {
            return nil
        }
        return trimmed
    }

    /// 读取设置；文件不存在或内容损坏时回退默认值。
    public static func load(from path: String = settingsFile) -> MublockSettings {
        guard let data = FileManager.default.contents(atPath: path),
              let decoded = try? JSONDecoder().decode(MublockSettings.self, from: data) else {
            return .default
        }
        if let url = normalizedAdobeURL(decoded.adobeListURL) {
            return MublockSettings(adobeListURL: url)
        }
        return .default
    }

    /// 保存设置（自动创建父目录并校验地址）。
    public static func save(_ settings: MublockSettings, to path: String = settingsFile) throws {
        let url = normalizedAdobeURL(settings.adobeListURL) ?? AdobeBlocklist.defaultListURL
        let normalized = MublockSettings(adobeListURL: url)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        var data = try encoder.encode(normalized)
        data.append(0x0A)
        try SystemFiles.write(data, to: path, mode: 0o644, createParentDirectory: true)
    }

    /// 全部恢复默认设置。
    public static func reset(to path: String = settingsFile) throws {
        try save(.default, to: path)
    }
}
