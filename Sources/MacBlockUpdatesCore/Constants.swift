import Foundation

/// 全局常量。路径与键名与原 Shell/Python 版保持完全一致，
/// 两个版本可以混用而无缝恢复（state 文件格式也兼容）。
public enum MBConstants {
    public static let version = "3.0.0"

    // MARK: - 托管偏好（核心生效机制）

    public static let managedPrefsDir = "/Library/Managed Preferences"
    public static let mpSoftwareUpdate = managedPrefsDir + "/com.apple.SoftwareUpdate.plist"
    public static let mpApplicationAccess = managedPrefsDir + "/com.apple.applicationaccess.plist"
    public static let mpSetupAssistant = managedPrefsDir + "/com.apple.SetupAssistant.managed.plist"

    // MARK: - 系统域偏好

    public static let suDomain = "/Library/Preferences/com.apple.SoftwareUpdate"

    /// 需要关闭的自动更新开关
    public static let suFlags: [String] = [
        "AutomaticCheckEnabled",
        "AutomaticDownload",
        "AutomaticallyInstallMacOSUpdates",
        "CriticalUpdateInstall",
        "ConfigDataInstall"
    ]

    // MARK: - hosts 层

    public static let hostsFile = "/etc/hosts"

    public static let hostsBegin = "# >>> mac-block-updates hosts block >>>"
    public static let hostsEnd = "# <<< mac-block-updates hosts block <<<"

    /// SwitchHosts（write_mode=append）接管标记：它的重写逻辑只保留该标记之前的内容，
    /// 所以屏蔽块必须插在它【之前】。
    public static let switchHostsMarker = "# --- SWITCHHOSTS_CONTENT_START ---"

    /// 需要指向 127.0.0.1 的更新服务器
    public static let blockDomains: [String] = [
        "swscan.apple.com",
        "swdist.apple.com",
        "swcdn.apple.com",
        "gdmf.apple.com",
        "mesu.apple.com",
        "xp.apple.com",
        "swdownload.apple.com",
        "updates-http.cdn-apple.com",
        "updates.cdn-apple.com"
    ]

    /// 早期 mublock 工具留下的块标记与 v1 脚本的注释
    public static let legacyBlockBegin = "# >>> mublock hosts block >>>"
    public static let legacyBlockEnd = "# <<< mublock hosts block <<<"
    public static let legacyHostsComment = "屏蔽macOS"

    // MARK: - 延迟

    /// 延迟天数默认值（实测 3650 天被系统接受并生效，90 天不是硬上限）
    public static let defaultDelay = 3650

    // MARK: - 状态文件

    /// key=value 文本格式，记录改动前的原值，供 restore 精确还原。
    /// 与 Shell 版共用同一路径，可互相恢复。
    public static let stateDir = "/var/db/mac-block-updates"

    // MARK: - launchd 定期复查

    public static let launchdLabel = "local.mac-block-updates.watch"
    public static let launchdPlist = "/Library/LaunchDaemons/\(launchdLabel).plist"
    public static let watchBinaryPath = "/usr/local/libexec/mac-block-updates-watch"
    public static let watchLogPath = "/var/log/mac-block-updates.log"
    public static let legacyWatchAwkPath = "/usr/local/libexec/mac-block-updates-hosts-filter.awk"
    public static let legacyPythonAgentLabel = "local.mublock.watch"

    // MARK: - 描述文件（备用查看路径）

    public static let profileIdentifier = "local.mublock.profile"
    public static let profileDisplayName = "Mublock: macOS Update Shield"
    public static let profileFileName = "mublock.mobileconfig"

    // MARK: - 进程路径（全部用绝对路径，避免 PATH 被劫持或 osascript 环境过简）

    public static let softwareUpdateTool = "/usr/sbin/softwareupdate"
    public static let defaultsTool = "/usr/bin/defaults"
    public static let sqlite3Tool = "/usr/bin/sqlite3"
    public static let sudoTool = "/usr/bin/sudo"
    public static let launchctlTool = "/bin/launchctl"
    public static let profilesTool = "/usr/bin/profiles"
    public static let dscacheutilTool = "/usr/bin/dscacheutil"
    public static let killallTool = "/usr/bin/killall"
    public static let openTool = "/usr/bin/open"
    public static let osascriptTool = "/usr/bin/osascript"
    public static let installTool = "/usr/bin/install"
    public static let swVersTool = "/usr/bin/sw_vers"
}
