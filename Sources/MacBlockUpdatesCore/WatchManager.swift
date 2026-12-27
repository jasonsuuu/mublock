import Foundation

/// 定期复查（launchd LaunchDaemon，每小时一次）。
///
/// 与 Shell 版的区别：不再安装额外脚本，而是把 Swift 可执行文件自身复制到
/// `/usr/local/libexec/mac-block-updates-watch`，由 launchd 以 root 身份调用
/// `watch --once`，因此修复时无需再次提权。
/// 复查依据状态文件里记录的模式（block / major-only / badge）只修复该模式应有的层，
/// 不会像旧版那样在 major-only 模式下误把 hosts 屏蔽加回去。
public enum WatchManager {
    private static func timestamp() -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss"
        return formatter.string(from: Date())
    }

    private static func log(_ message: String) {
        Output.say("\(timestamp()) \(message)")
    }

    // MARK: - 安装 / 卸载

    private static func writeWatcherBinary() throws {
        let source = Privilege.currentExecutablePath()
        let destination = MBConstants.watchBinaryPath
        guard source != destination else { return }

        try? FileManager.default.createDirectory(atPath: "/usr/local/libexec", withIntermediateDirectories: true)

        let result = Shell.run(
            MBConstants.installTool,
            ["-m", "755", "-o", "root", "-g", "wheel", source, destination],
            timeout: 30
        )
        if result.succeeded { return }

        // 退化路径：直接读原二进制并原子写出
        let data = try Data(contentsOf: URL(fileURLWithPath: source))
        try SystemFiles.write(data, to: destination, mode: 0o755, owner: 0, group: 0)
    }

    private static func writeLaunchdPlist() throws {
        let plist: [String: Any] = [
            "Label": MBConstants.launchdLabel,
            "ProgramArguments": [MBConstants.watchBinaryPath, "watch", "--once"],
            "StartInterval": 3600,
            "RunAtLoad": true,
            "StandardOutPath": MBConstants.watchLogPath,
            "StandardErrorPath": MBConstants.watchLogPath
        ]
        let data = try PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0)
        try SystemFiles.write(data, to: MBConstants.launchdPlist, mode: 0o644, owner: 0, group: 0)
    }

    public static func install() -> Bool {
        Output.step("正在安装定期复查任务（每小时一次）…")
        do {
            try writeWatcherBinary()
            try writeLaunchdPlist()
        } catch {
            Output.warn("安装定期复查失败：\(error)")
            return false
        }

        _ = Shell.run(MBConstants.launchctlTool, ["bootout", "system/\(MBConstants.launchdLabel)"], timeout: 10)
        let bootstrap = Shell.run(MBConstants.launchctlTool, ["bootstrap", "system", MBConstants.launchdPlist], timeout: 15)
        if !bootstrap.succeeded {
            _ = Shell.run(MBConstants.launchctlTool, ["load", "-w", MBConstants.launchdPlist], timeout: 15)
        }

        if FileManager.default.fileExists(atPath: MBConstants.launchdPlist) {
            Output.ok("定期复查已启用（每小时一次，异常自动修复）")
            Output.dim("    日志：\(MBConstants.watchLogPath)")
            return true
        }
        Output.warn("launchd 加载失败，可稍后手动执行：sudo launchctl bootstrap system \(MBConstants.launchdPlist)")
        return false
    }

    public static func uninstall() {
        let plist = MBConstants.launchdPlist
        if FileManager.default.fileExists(atPath: plist) {
            _ = Shell.run(MBConstants.launchctlTool, ["bootout", "system/\(MBConstants.launchdLabel)"], timeout: 10)
            _ = Shell.run(MBConstants.launchctlTool, ["unload", plist], timeout: 10)
            try? FileManager.default.removeItem(atPath: plist)
            Output.ok("定期复查已停用")
        }
        try? FileManager.default.removeItem(atPath: MBConstants.legacyWatchAwkPath)
    }

    // MARK: - 复查一次

    public static func runOnce() -> Int32 {
        let store = StateStore.shared
        let mode = store.mode ?? "block"
        let delay = store.delay ?? MBConstants.defaultDelay

        var issues: [String] = []
        var needManagedPrefs = false
        var needBadge = false
        var needHosts = false

        let delayActive = ManagedPrefs.deferralActiveValue()
        let badgeActive = ManagedPrefs.badgeSuppressed()

        switch mode {
        case "badge":
            if !badgeActive {
                issues.append("小红点压制失效")
                needBadge = true
            }
        case "major-only":
            if delayActive == nil {
                issues.append("托管偏好丢失或未生效")
                needManagedPrefs = true
            }
            if !badgeActive {
                issues.append("小红点压制失效")
                needBadge = true
            }
        default: // "block" 及未知模式（兼容旧版安装）
            if delayActive == nil {
                issues.append("托管偏好丢失或未生效")
                needManagedPrefs = true
            }
            if !badgeActive {
                issues.append("小红点压制失效")
                needBadge = true
            }
            do {
                let text = try HostsManager.readHosts()
                if !HostsManager.hasBlock(text) {
                    issues.append("hosts 屏蔽块丢失")
                    needHosts = true
                } else if HostsManager.blockPosition(text) != .before {
                    issues.append("hosts 屏蔽块位置错误（被 SwitchHosts 挤到标记之后）")
                    needHosts = true
                }
            } catch {
                issues.append("hosts 无法读取")
            }
        }

        guard !issues.isEmpty else {
            log("一切正常")
            return 0
        }

        log("发现问题：\(issues.joined(separator: "；"))")

        guard SystemInfo.isRoot() else {
            Output.warn("修复需要管理员权限，请用 sudo 运行：mublock watch --once")
            return 1
        }

        if needBadge && UserEnvironment.uid == 0 {
            log("未找到图形登录用户，无法清理更新小红点")
            needBadge = false
        }

        do {
            if needManagedPrefs {
                try ManagedPrefs.writeAll(delayDays: delay)
            } else if needBadge {
                if mode == "major-only" {
                    // 顺带确保延迟层偏好完整
                    try ManagedPrefs.writeAll(delayDays: delay)
                } else if !ManagedPrefs.badgeSuppressed(atPath: MBConstants.mpSetupAssistant) {
                    try ManagedPrefs.writeSetupAssistant()
                }
            }
        } catch {
            log("写入托管偏好失败：\(error)")
            return 1
        }

        if needBadge {
            let report = BadgeCleaner.clearAll()
            if report.badgeCleared {
                log("已清理更新小红点")
            } else {
                let keys = report.remainingActiveBadges.keys.sorted().joined(separator: ", ")
                log("小红点清理后仍检测到更新角标：\(keys)")
            }
        }

        if needHosts {
            do {
                let original = try HostsManager.readHosts()
                let updated = HostsManager.render(original, mode: .apply)
                try HostsManager.writeHosts(updated)
                _ = Resolver.flush(verify: false)
            } catch {
                log("写入 hosts 失败：\(error)")
                return 1
            }
        }

        log("已修复")
        return 1
    }
}
