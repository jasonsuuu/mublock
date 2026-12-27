import Foundation

/// 全部子命令的实现。
public enum Commands {

    // MARK: - 状态辅助

    private static func recordOriginalPrefsIfNeeded() {
        let store = StateStore.shared
        for flag in MBConstants.suFlags {
            let value = SystemDomainPrefs.read(flag) ?? "__unset__"
            try? store.saveIfAbsent(key: "prefs_\(flag)", value: value)
        }
    }

    private static func restoreOriginalPrefs() {
        let store = StateStore.shared
        for flag in MBConstants.suFlags {
            guard let recorded = store.string(forKey: "prefs_\(flag)") else { continue }
            if recorded == "__unset__" {
                // 原值是「未设置」→ 删掉这个键，而不是删整个 domain 文件
                SystemDomainPrefs.delete(flag)
            } else {
                let value = SystemDomainPrefs.boolValue(recorded) ?? false
                SystemDomainPrefs.setBool(flag, value)
            }
        }
    }

    /// major-only：保留次要/安全更新。只压大版本，不拦网络。
    private static func allowSecurityUpdates() {
        for flag in MBConstants.suFlags {
            let current = SystemDomainPrefs.read(flag)
            switch flag {
            case "AutomaticallyInstallMacOSUpdates":
                // 绝不自动安装 macOS 大版本
                SystemDomainPrefs.setBool(flag, false)
            default:
                // 未设置时打开检查，这样次要/安全更新能正常收到；已设置则保持原值
                if current == nil {
                    SystemDomainPrefs.setBool(flag, true)
                }
            }
        }
        // 显式确认检查与下载处于开启状态
        SystemDomainPrefs.setBool("AutomaticCheckEnabled", true)
        SystemDomainPrefs.setBool("AutomaticDownload", true)
        SoftwareUpdateChecker.schedule(on: true)
    }

    private static func removeDownloadedUpdates() {
        let directory = "/Library/Updates"
        guard let items = try? FileManager.default.contentsOfDirectory(atPath: directory) else { return }
        for item in items {
            try? FileManager.default.removeItem(atPath: directory + "/" + item)
        }
    }

    private static func describeManagedPrefs() {
        if let dict = ManagedPrefs.readDictionary(atPath: MBConstants.mpSoftwareUpdate) {
            let forced = (dict["forceDelayedMajorSoftwareUpdates"] as? NSNumber)?.boolValue ?? false
            let delay = (dict["MajorOSManagedDeferredInstallDelay"] as? NSNumber)?.intValue
            Output.dim("    com.apple.SoftwareUpdate.plist: forceDelayedMajorSoftwareUpdates=\(forced), MajorOSManagedDeferredInstallDelay=\(delay.map(String.init) ?? "—")")
        } else {
            Output.dim("    com.apple.SoftwareUpdate.plist: 缺失")
        }

        if let dict = ManagedPrefs.readDictionary(atPath: MBConstants.mpApplicationAccess) {
            let forced = (dict["forceDelayedMajorSoftwareUpdates"] as? NSNumber)?.boolValue ?? false
            let delay = (dict["enforcedSoftwareUpdateMajorOSDeferredInstallDelay"] as? NSNumber)?.intValue
            Output.dim("    com.apple.applicationaccess.plist: forceDelayedMajorSoftwareUpdates=\(forced), enforcedSoftwareUpdateMajorOSDeferredInstallDelay=\(delay.map(String.init) ?? "—")")
        } else {
            Output.dim("    com.apple.applicationaccess.plist: 缺失")
        }

        if let dict = ManagedPrefs.readDictionary(atPath: MBConstants.mpSetupAssistant),
           let items = dict["SkipSetupItems"] as? [Any] {
            let names = items.compactMap { $0 as? String }
            Output.dim("    com.apple.SetupAssistant.managed.plist: SkipSetupItems=[\(names.joined(separator: ", "))]")
        } else {
            Output.dim("    com.apple.SetupAssistant.managed.plist: 缺失")
        }
    }

    private static func printConclusion(_ status: EffectiveStatus) {
        switch status.conclusion {
        case .effective:
            Output.ok("结论：屏蔽生效")
        case .degraded:
            Output.warn("结论：延迟层已生效，但网络层同时拦截，无法交叉验证（不是故障）")
        case .inactive:
            Output.fail("结论：屏蔽未生效")
        }
    }

    // MARK: - status

    public static func status() -> Int32 {
        let osVersion = SystemInfo.macOSVersion()
        Output.say("")
        Output.say(String(repeating: "=", count: 62))
        Output.say(" mublock 状态报告   macOS \(osVersion)")
        Output.say(String(repeating: "=", count: 62))

        let delay = ManagedPrefs.deferralActiveValue()
        let badge = ManagedPrefs.badgeSuppressed()
        let hostsText = try? HostsManager.readHosts()
        let resolverBlocked = Resolver.hostsActuallyBlocking()
        let st = StatusEvaluator.evaluate(
            deferralDelay: delay,
            badgeSuppressed: badge,
            hostsText: hostsText,
            resolverBlocked: resolverBlocked
        )

        // [1] 托管偏好层
        Output.say("")
        Output.say("[1] 托管偏好（核心：压制大版本升级）")
        if let delay {
            Output.ok("已生效，延迟 \(delay) 天")
        } else {
            Output.warn("未生效")
        }
        if badge {
            Output.ok("小红点压制已生效（Dock / 系统设置无更新角标）")
        } else {
            let active = BadgeCleaner.activeUpdateBadges()
            if active.isEmpty {
                Output.warn("小红点压制未生效（未写入 SkipSetupItems，可运行 sudo mublock badge）")
            } else {
                let keys = active.keys.sorted().joined(separator: ", ")
                Output.warn("小红点压制未生效（仍检测到更新角标：\(keys)）")
            }
        }
        describeManagedPrefs()

        // [2] hosts 层
        Output.say("")
        Output.say("[2] hosts 层（网络层拦截）")
        switch st.hostsPosition {
        case .before:
            Output.ok("屏蔽块在位，且位于 SwitchHosts 标记之前（刷新后仍存活）")
        case .after:
            Output.warn("屏蔽块在位但位置错误 —— SwitchHosts 刷新后会抹掉，请重跑一次 apply")
        case .none:
            Output.warn("屏蔽块不存在")
        }
        if st.hostsPresent {
            if resolverBlocked {
                Output.ok("解析器实测：屏蔽已生效（解析到回环地址）")
            } else {
                Output.warn("解析器实测：屏蔽未生效（解析器仍走 DNS）")
            }
        }
        if SwitchHostsDetector.isPresent() {
            Output.dim("    检测到 SwitchHosts（write_mode=\(SwitchHostsDetector.writeMode())）")
            Output.dim("    → 屏蔽块必须放在 SWITCHHOSTS_CONTENT_START 标记之前")
        } else {
            Output.dim("    未检测到 SwitchHosts")
        }

        // [3] 系统域偏好
        Output.say("")
        Output.say("[3] 系统域偏好（SoftwareUpdate）")
        for item in SystemDomainPrefs.readAll() {
            let padded = item.flag.padding(toLength: 34, withPad: " ", startingAt: 0)
            Output.say("    \(padded)\(SystemDomainPrefs.stateLabel(item.value))")
        }

        // [4] 定期复查
        Output.say("")
        Output.say("[4] 定期复查")
        if FileManager.default.fileExists(atPath: MBConstants.launchdPlist) {
            Output.ok("已启用（每小时检查一次，异常自动修复）")
        } else {
            Output.dim("    未启用。想要自动修复请运行：sudo mublock watch --install")
        }

        // [5] 实际效果
        Output.say("")
        Output.say("[5] 实际效果")
        Output.say("    延迟层已安装：\(st.deferralInstalled ? "是" : "否")" + (st.delayDays.map { "（\($0) 天）" } ?? ""))
        Output.say("    更新目录可达：\(st.catalogReachable ? "是" : "否")")
        if !st.catalogReachable {
            Output.dim("    （目录不可达，本项无法交叉验证——hosts 层正在起作用）")
        }
        Output.say("")
        printConclusion(st)
        Output.say("")

        // [6] Adobe 遥测屏蔽
        Output.say("[6] Adobe 遥测屏蔽（hosts 0.0.0.0 托管块）")
        let hostsContent = hostsText ?? ""
        let adobeStatus = AdobeBlocklist.status(in: hostsContent)
        if adobeStatus.managedEntries > 0 {
            Output.ok("mublock 托管块在位：\(adobeStatus.managedEntries) 条")
        } else {
            Output.dim("    无 mublock 写入的 Adobe 托管块")
        }
        if let cache = AdobeBlocklist.loadCache() {
            let covered = AdobeBlocklist.coverage(in: hostsContent, domains: cache.domains)
            let blocked = AdobeBlocklist.blockedDomains(in: hostsContent, domains: cache.domains)
            if blocked == 0 {
                Output.ok("列表缓存 \(cache.domains.count) 条，hosts 未拦截 Adobe 域名（正常状态）")
            } else if blocked == cache.domains.count {
                Output.warn("列表缓存 \(cache.domains.count) 条，hosts 拦截 \(blocked) 条（sudo mublock adobe restore 可恢复正常）")
            } else {
                Output.warn("列表缓存 \(cache.domains.count) 条，hosts 拦截 \(blocked) 条、覆盖 \(covered) 条（sudo mublock adobe restore 可恢复正常）")
            }
        } else {
            Output.dim("    尚无列表缓存；运行 sudo mublock adobe 下载并写入缺失域名")
        }
        Output.say("")
        return 0
    }

    // MARK: - verify

    public static func verify() -> Int32 {
        Output.say("=== mublock verify ===")
        Output.say("macOS \(SystemInfo.macOSVersion())")
        Output.say("")
        let st = StatusEvaluator.current()

        Output.say("1) 托管偏好（延迟层）是否生效：" + (st.deferralInstalled ? "是，延迟 \(st.delayDays ?? 0) 天" : "否"))
        Output.say("2) 小红点是否压制：" + (st.badgeSuppressed ? "是" : "否"))

        if !st.hostsPresent {
            Output.say("3) hosts 层：无屏蔽块")
        } else if st.hostsPosition != .before {
            Output.say("3) hosts 层：屏蔽块位置错误（\(st.hostsPosition.rawValue)）")
        } else if st.hostsEffective {
            Output.say("3) hosts 层：屏蔽块在位、位置正确、解析器实测生效")
        } else {
            Output.say("3) hosts 层：屏蔽块在位、位置正确，但解析器实测未生效（仍走 DNS）")
        }

        Output.say("4) 更新目录可达性：" + (st.catalogReachable ? "可达" : "不可达（网络层在拦截）"))
        Output.say("5) softwareupdate --list：")

        if !st.catalogReachable {
            Output.dim("    跳过——目录不可达时会挂起，且结果无法区分「延迟生效」与「网络被堵」")
        } else {
            let outcome = SoftwareUpdateChecker.probe(timeout: 20)
            switch outcome {
            case .updates(let list):
                Output.warn("    仍能看到以下更新：")
                for item in list {
                    Output.say("    - \(item)")
                }
            case .noUpdates:
                Output.ok("    无可用更新")
            case .networkBlocked:
                Output.dim("    更新目录不可达（网络层拦截或网络异常），无法判定")
            case .timeout:
                Output.dim("    超时（20 秒）——更新目录可能被网络层拦截")
            }
        }

        Output.say("")
        switch st.conclusion {
        case .effective:
            Output.ok("结论：屏蔽生效")
            return 0
        case .degraded:
            Output.warn("结论：延迟层生效，但网络层同时拦截，无法交叉验证")
            return 0
        case .inactive:
            Output.fail("结论：屏蔽未生效")
            return 1
        }
    }

    // MARK: - doctor

    public static func doctor() -> Int32 {
        Output.say("=== mublock doctor ===")
        Output.say("macOS \(SystemInfo.macOSVersion())  (\(SystemInfo.architecture()))")
        Output.say("")

        Output.say("[1] 提权能力")
        if SystemInfo.isRoot() {
            Output.ok("当前就是 root")
        } else {
            let cached = Shell.run("/usr/bin/sudo", ["-n", "true"], timeout: 5)
            if cached.succeeded {
                Output.ok("sudo 凭据已缓存，可无感提权")
            } else if SystemInfo.isInteractiveTerminal() {
                Output.ok("交互式终端 —— sudo 会正常提示密码")
            } else {
                Output.warn("非交互环境且无缓存凭据：提权会尝试弹 GUI 密码框")
                Output.say("    → 建议改在终端里直接跑 mublock apply")
            }
        }

        Output.say("")
        Output.say("[2] 描述文件安装通道（备用路径，非必需）")
        let profilesList = Shell.run(MBConstants.profilesTool, ["list", "-type", "configuration"], timeout: 10)
        Output.say("    profiles 工具可用：\(profilesList.succeeded ? "是" : "否")")
        let profilesVersion = Shell.run(MBConstants.profilesTool, ["version"], timeout: 5)
        let versionText = profilesVersion.stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        if profilesVersion.succeeded && !versionText.isEmpty {
            Output.say("    版本：\(versionText)")
        }
        Output.say("    macOS 26 已移除 `profiles install` → 只能走 open 通道")
        Output.say("    且系统里只要已有任何一个配置描述文件，新文件就会进")
        Output.say("    「待确认」队列需人工点确认 → 所以本工具默认不走这条路")

        Output.say("")
        Output.say("[3] hosts 层")
        if SwitchHostsDetector.isPresent() {
            let mode = SwitchHostsDetector.writeMode()
            Output.say("    检测到 SwitchHosts（write_mode=\(mode)）")
            if mode == "append" {
                Output.say("    → append 模式只保留标记之前的内容，屏蔽块必须放在标记【之前】")
            } else {
                Output.say("    → 非 append 模式，屏蔽块位置不受此限制")
            }
        } else {
            Output.say("    未检测到 SwitchHosts")
        }
        do {
            let text = try HostsManager.readHosts()
            switch HostsManager.blockPosition(text) {
            case .before:
                Output.ok("屏蔽块在位且位置正确")
            case .after:
                Output.warn("屏蔽块位置错误（在 SwitchHosts 标记之后，刷新会被抹掉）")
            case .none:
                Output.say("    尚无屏蔽块")
            }
        } catch {
            Output.warn("无法读取 hosts：\(error)")
        }

        Output.say("")
        Output.say("[4] 解析器实际行为")
        if Resolver.catalogReachable() {
            Output.ok("更新目录可达（hosts 未拦截）")
        } else {
            Output.ok("更新目录被 hosts 拦截（解析到回环地址）")
        }

        Output.say("")
        Output.say("[5] 当前屏蔽状态")
        let st = StatusEvaluator.current()
        if let days = st.delayDays {
            Output.say("    延迟层：已生效 \(days) 天")
        } else {
            Output.say("    延迟层：未生效")
        }
        Output.say("    目录可达：\(st.catalogReachable ? "是" : "否")")
        Output.say("    结论：\(st.conclusion.rawValue)")
        Output.say("")
        return 0
    }

    // MARK: - block / apply

    public static func block(delay: Int) -> Int32 {
        Output.step("正在屏蔽 macOS 系统更新（延迟 \(delay) 天）…")

        recordOriginalPrefsIfNeeded()
        StateStore.shared.recordMode("block", delay: delay)

        do {
            try ManagedPrefs.writeAll(delayDays: delay)
        } catch {
            Output.fail("写入托管偏好失败：\(error)")
            return 1
        }

        if ManagedPrefs.deferralActiveValue() == delay {
            Output.ok("托管偏好已写入（大版本升级已压制 + 小红点已压制）")
        } else {
            Output.fail("托管偏好写入后校验失败：读不到生效的延迟配置")
            return 1
        }

        for flag in MBConstants.suFlags {
            SystemDomainPrefs.setBool(flag, false)
        }
        SoftwareUpdateChecker.schedule(on: false)
        Output.ok("自动检查/下载/安装已关闭")

        do {
            let original = try HostsManager.readHosts()
            let rendered = HostsManager.render(original, mode: .apply)
            try HostsManager.writeHosts(rendered)
            Output.ok("hosts 屏蔽块已写入")
            Resolver.flush(verify: false)
        } catch {
            Output.warn("hosts 写入失败（不影响主机制）：\(error)")
        }

        removeDownloadedUpdates()

        Output.ok("✅ 屏蔽完成")
        Output.say("")
        return status()
    }

    // MARK: - major-only

    public static func majorOnly(delay: Int) -> Int32 {
        Output.step("正在设置为：只屏蔽大版本升级，保留次要/安全更新…")

        recordOriginalPrefsIfNeeded()
        StateStore.shared.recordMode("major-only", delay: delay)

        do {
            try ManagedPrefs.writeAll(delayDays: delay)
        } catch {
            Output.fail("写入托管偏好失败：\(error)")
            return 1
        }

        if ManagedPrefs.deferralActiveValue() == delay {
            Output.ok("大版本升级已压制（延迟 \(delay) 天），小红点已压制")
        } else {
            Output.fail("托管偏好写入后校验失败：读不到生效的延迟配置")
            return 1
        }

        // 若此前启用过 block（写过 hosts 屏蔽块），这里一并清掉，否则安全更新仍会被拦
        if let original = try? HostsManager.readHosts(), HostsManager.hasAnyArtifacts(original) {
            let cleaned = HostsManager.render(original, mode: .remove)
            if cleaned != original {
                do {
                    try HostsManager.writeHosts(cleaned)
                    Resolver.flush(verify: false)
                    Output.ok("已清理 hosts 屏蔽块（次要/安全更新通道恢复）")
                } catch {
                    Output.warn("清理 hosts 屏蔽块失败：\(error)")
                }
            }
        }

        // 关键：不写 hosts 层，且明确打开自动检查 —— 次要/安全更新照常收到
        allowSecurityUpdates()
        Output.ok("自动检查已开启，次要与安全更新照常可用")
        Output.ok("✅ 设置完成")
        Output.say("")
        return status()
    }

    // MARK: - badge

    /// 以当前用户身份（不需要管理员权限）清理 FollowUp 数据库里的软件更新条目。
    /// GUI 直接派生该命令，让 TCC 把访问归因到 Mublock 自身（授予完全磁盘访问权限后才可读）。
    public static func badgeFollowUpOnly() -> Int32 {
        Output.step("正在清理 FollowUp 更新提醒条目…")
        let outcome = BadgeCleaner.clearFollowUp()
        switch outcome {
        case .absent:
            Output.dim("    FollowUp 通知数据库：不存在，跳过")
        case .nothingToClean:
            Output.ok("FollowUp 更新提醒条目：无残留")
        case .cleaned(let count):
            Output.ok("已清理 FollowUp 更新提醒条目 \(count) 条")
        case .inaccessible:
            Output.warn("无法清理 FollowUp 通知数据库：需要「完全磁盘访问权限」")
            Output.dim("    系统设置 → 隐私与安全性 → 完全磁盘访问权限 → 打开 Mublock，然后重新点击「清除更新小红点」")
        case .failed(let message):
            Output.warn("清理 FollowUp 通知数据库失败：\(message)")
        }
        BadgeCleaner.restartFollowUpProcesses()
        return 0
    }

    public static func badge(skipFollowUp: Bool = false) -> Int32 {
        Output.step("正在清除更新小红点…")

        do {
            try ManagedPrefs.writeSetupAssistant()
        } catch {
            Output.fail("写入 SkipSetupItems 失败：\(error)")
            return 1
        }
        StateStore.shared.recordModeIfAbsent("badge", delay: MBConstants.defaultDelay)
        Output.ok("已写入 SkipSetupItems（跳过软件更新引导页）")

        // 防止后台自动检查在清理后立刻把更新与角标写回来；major-only 依赖自动检查收安全更新，不能关。
        if StateStore.shared.mode == "major-only" {
            Output.dim("    当前为 major-only 模式，保留自动检查（次要/安全更新需要它）")
        } else if SoftwareUpdateChecker.schedule(on: false) {
            Output.ok("已关闭系统自动检查计划（restore 会重新开启）")
        }

        let report = BadgeCleaner.clearAll(includeFollowUp: !skipFollowUp)

        if !skipFollowUp {
            switch report.followUp {
            case .absent:
                Output.dim("    FollowUp 通知数据库：不存在，跳过")
            case .nothingToClean:
                Output.ok("FollowUp 更新提醒条目：无残留")
            case .cleaned(let count):
                Output.ok("已清理 FollowUp 更新提醒条目 \(count) 条")
            case .inaccessible:
                Output.warn("无法清理 FollowUp 通知数据库（系统隐私保护拒绝访问 ~/Library/CoreFollowUp）")
                Output.dim("    角标仍会被清除；可在「系统设置 → 隐私与安全性 → 完全磁盘访问权限」中授权 Mublock 后重试")
            case .failed(let message):
                Output.warn("清理 FollowUp 通知数据库失败：\(message)")
            }
        }

        if !report.clearedAttentionKeys.isEmpty {
            Output.ok("已清除系统设置角标（\(report.clearedAttentionKeys.joined(separator: ", "))）")
        } else if !report.failedAttentionPaths.isEmpty {
            Output.warn("清除系统设置角标失败：\(report.failedAttentionPaths.joined(separator: ", "))")
        } else {
            Output.dim("    系统设置角标：无更新相关残留")
        }

        if report.removedCacheEntries > 0 {
            Output.ok("已清理更新缓存（\(report.removedCacheEntries) 项）")
        }
        Output.ok("已通知 Dock / FollowUp 重新加载")

        if !report.badgeCleared {
            let keys = report.remainingActiveBadges.keys.sorted().joined(separator: ", ")
            Output.fail("清理后仍检测到更新角标：\(keys)（若系统设置正开着，请先退出后重试）")
            return 1
        }

        Output.ok("✅ 小红点已清除")
        return 0
    }

    // MARK: - restore

    public static func restore(keepHosts: Bool) -> Int32 {
        Output.step("正在恢复系统更新…")

        do {
            try ManagedPrefs.writeNeutral()
        } catch {
            Output.warn("写入中性托管偏好失败：\(error)")
        }
        if ManagedPrefs.deferralActive() {
            Output.warn("托管偏好未能完全清除（系统仍可能压制大版本升级），请手动检查")
        } else {
            Output.ok("托管偏好已置为中性（大版本升级不再被压制）")
        }

        restoreOriginalPrefs()
        SoftwareUpdateChecker.schedule(on: true)
        Output.ok("系统域偏好已还原为改动前的值")

        if keepHosts {
            Output.dim("[skip] hosts 屏蔽块：按 --keep-hosts 保留")
        } else {
            do {
                let original = try HostsManager.readHosts()
                let cleaned = HostsManager.render(original, mode: .remove)
                if HostsManager.hasAnyArtifacts(original) && cleaned != original {
                    try HostsManager.writeHosts(cleaned)
                    Output.ok("hosts 屏蔽块已移除（mublock 写入的；其它应用的条目保持不变）")
                } else {
                    Output.ok("hosts 中没有 mublock 写入的屏蔽条目（其它应用的条目保持不变）")
                }
                Resolver.flush(verify: false)
            } catch {
                Output.warn("hosts 清理失败：\(error)")
            }
        }

        // 重新启用后台更新服务，并重启它以清掉延迟期的缓存
        Shell.run(MBConstants.launchctlTool, ["enable", "system/com.apple.softwareupdated"], timeout: 10)
        Shell.run(MBConstants.killallTool, ["cfprefsd"], timeout: 10)
        Shell.run(MBConstants.killallTool, ["-9", "softwareupdated"], timeout: 10)

        StateStore.shared.removeAll()

        Output.ok("✅ 恢复完成")
        Output.say("")
        Output.dim("提示：macOS 26 上「设置 → 通用 → 软件更新」里的自动更新开关可能仍需手动确认一次。")
        return 0
    }

    // MARK: - uninstall

    public static func uninstall() -> Int32 {
        Output.step("正在卸载 mac-block-updates…")

        _ = restore(keepHosts: false)
        WatchManager.uninstall()

        // 清理 mublock 写入的 Adobe 屏蔽块与列表缓存（其它工具写入的条目保持不动）
        if let original = try? HostsManager.readHosts() {
            let cleaned = AdobeBlocklist.remove(original)
            if cleaned.text != original {
                try? HostsManager.writeHosts(cleaned.text)
                Resolver.flush(verify: false)
                Output.ok("已移除 mublock 写入的 Adobe 屏蔽条目 \(cleaned.removed) 条")
            }
        }
        AdobeBlocklist.removeCache()
        try? FileManager.default.removeItem(atPath: AdobeBlocklist.cacheDirectory)

        let fileManager = FileManager.default
        try? fileManager.removeItem(atPath: MBConstants.watchBinaryPath)
        try? fileManager.removeItem(atPath: MBConstants.legacyWatchAwkPath)

        // 旧 Python 版的 LaunchAgent
        let pythonAgent = UserEnvironment.homeDirectory + "/Library/LaunchAgents/\(MBConstants.legacyPythonAgentLabel).plist"
        if fileManager.fileExists(atPath: pythonAgent) {
            let uid = String(getuid())
            Shell.run(MBConstants.launchctlTool, ["bootout", "gui/\(uid)/\(MBConstants.legacyPythonAgentLabel)"], timeout: 10)
            Shell.run(MBConstants.launchctlTool, ["unload", pythonAgent], timeout: 10)
            try? fileManager.removeItem(atPath: pythonAgent)
        }

        StateStore.shared.removeAll()
        Output.ok("✅ 已完全卸载")
        return 0
    }

    // MARK: - profile

    public static func profile(action: String, delay: Int) -> Int32 {
        let outputPath = FileManager.default.currentDirectoryPath + "/" + MBConstants.profileFileName

        switch action {
        case "generate":
            do {
                let data = try ProfileGenerator.generate(delayDays: delay)
                try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
            } catch {
                Output.fail("生成描述文件失败：\(error)")
                return 1
            }
            Output.ok("已生成 \(outputPath)")
            Output.say("")
            Output.say("双击安装。注意：系统里若已有其它配置描述文件，")
            Output.say("它会进「待确认」队列，需去系统设置里手动点一次确认。")
            return 0

        case "install":
            do {
                let data = try ProfileGenerator.generate(delayDays: delay)
                try data.write(to: URL(fileURLWithPath: outputPath), options: .atomic)
            } catch {
                Output.fail("生成描述文件失败：\(error)")
                return 1
            }
            let result = Shell.run(MBConstants.openTool, [outputPath], timeout: 20)
            if !result.succeeded {
                Output.fail("open 失败：\(result.stderr.trimmingCharacters(in: .whitespacesAndNewlines))")
                return 1
            }
            Output.ok("已触发安装。若 30 秒后仍未生效，请到")
            Output.say("  系统设置 → 通用 → 隐私与安全性 → 描述文件 → 选中 → 安装")
            return 0

        case "remove":
            Shell.run(
                MBConstants.profilesTool,
                ["remove", "-type", "configuration", "-identifier", MBConstants.profileIdentifier, "-forced"],
                timeout: 30
            )
            Output.ok("已移除描述文件（若存在）")
            return 0

        default:
            Output.fail("未知的 profile 动作：\(action)（可用：generate / install / remove）")
            return 2
        }
    }

    // MARK: - Adobe 遥测屏蔽

    /// 下载 MacWk 列表，并把 hosts 中缺失的域名以 `0.0.0.0 <domain>` 写入托管块。
    public static func adobeApply(url: String = AdobeBlocklist.defaultListURL) -> Int32 {
        Output.step("正在下载 Adobe 屏蔽列表：\(url)…")

        let text: String
        do {
            text = try AdobeBlocklist.fetchListText(urlString: url)
        } catch {
            Output.fail("下载列表失败：\(error.localizedDescription)")
            return 1
        }

        let domains = AdobeBlocklist.parseDomains(text)
        guard !domains.isEmpty else {
            Output.fail("列表中没有可用的域名（内容可能异常）")
            return 1
        }
        Output.ok("列表解析完成：\(domains.count) 个有效域名")

        let original: String
        do {
            original = try HostsManager.readHosts()
        } catch {
            Output.fail("读取 hosts 失败：\(error)")
            return 1
        }

        let result = AdobeBlocklist.apply(original, domains: domains)
        if result.changed {
            do {
                try HostsManager.writeHosts(result.text)
            } catch {
                Output.fail("写入 hosts 失败：\(error)")
                return 1
            }
            Resolver.flush(verify: false)
        }

        do {
            try AdobeBlocklist.saveCache(domains: domains, url: url)
        } catch {
            Output.warn("写入列表缓存失败（不影响 hosts 屏蔽）：\(error)")
        }

        if result.added.isEmpty {
            if result.previousManaged > 0 {
                Output.ok("列表中的 \(domains.count) 个域名已全部存在于 hosts，已移除旧的 \(result.previousManaged) 条冗余托管条目")
            } else {
                Output.ok("列表中的 \(domains.count) 个域名已全部存在于 hosts，无需新增")
            }
        } else {
            Output.ok("已写入 \(result.added.count) 条 Adobe 屏蔽条目（0.0.0.0），另有 \(result.alreadyPresent) 条已存在")
            if result.previousManaged > 0 {
                Output.dim("    原托管块（\(result.previousManaged) 条）已按最新列表刷新")
            }
        }
        Output.ok("✅ Adobe 屏蔽规则已更新")
        return 0
    }

    /// 移除 mublock 写入的 Adobe 托管块；其它工具或手工添加的条目原样保留。
    public static func adobeRemove() -> Int32 {
        Output.step("正在移除 mublock 写入的 Adobe 屏蔽条目…")

        let original: String
        do {
            original = try HostsManager.readHosts()
        } catch {
            Output.fail("读取 hosts 失败：\(error)")
            return 1
        }

        let result = AdobeBlocklist.remove(original)
        guard result.text != original else {
            Output.ok("hosts 中没有 mublock 写入的 Adobe 屏蔽块（其它工具添加的条目保持不变）")
            return 0
        }

        do {
            try HostsManager.writeHosts(result.text)
        } catch {
            Output.fail("写入 hosts 失败：\(error)")
            return 1
        }
        Resolver.flush(verify: false)
        if result.removed > 0 {
            Output.ok("已移除 mublock 写入的 Adobe 屏蔽条目 \(result.removed) 条（其它工具添加的条目保持不变）")
        } else {
            Output.ok("已清理空的 Adobe 托管块（其它条目保持不变）")
        }
        Output.ok("✅ Adobe 屏蔽块已清理")
        return 0
    }

    /// 恢复正常：解除 hosts 中所有 Adobe 遥测域名的拦截（不区分写入者，不影响其它域名与更新屏蔽）。
    public static func adobeRestore(url: String = AdobeBlocklist.defaultListURL) -> Int32 {
        Output.step("正在恢复正常（解除 hosts 中的 Adobe 域名拦截）…")

        let original: String
        do {
            original = try HostsManager.readHosts()
        } catch {
            Output.fail("读取 hosts 失败：\(error)")
            return 1
        }

        var domains: [String] = []
        var sourceLabel = ""
        do {
            let text = try AdobeBlocklist.fetchListText(urlString: url)
            domains = AdobeBlocklist.parseDomains(text)
            guard !domains.isEmpty else {
                Output.fail("列表中没有可用的域名（内容可能异常）")
                return 1
            }
            sourceLabel = "在线列表"
            try? AdobeBlocklist.saveCache(domains: domains, url: url)
        } catch {
            if let cache = AdobeBlocklist.loadCache() {
                domains = cache.domains
                sourceLabel = "本地列表缓存"
                Output.warn("下载列表失败（\(error.localizedDescription)），改用本地缓存 \(domains.count) 条")
            } else if AdobeBlocklist.status(in: original).managedEntries > 0 {
                Output.warn("下载列表失败（\(error.localizedDescription)），且无本地缓存；仅清理 mublock 托管块")
            } else {
                Output.fail("无法获取 Adobe 域名列表（下载失败且无本地缓存）：\(error.localizedDescription)")
                return 1
            }
        }

        let result = AdobeBlocklist.restore(original, domains: domains)
        guard result.changed else {
            Output.ok("hosts 中没有需要解除的 Adobe 屏蔽条目（Adobe 已处于正常状态）")
            return 0
        }

        do {
            try HostsManager.writeHosts(result.text)
        } catch {
            Output.fail("写入 hosts 失败：\(error)")
            return 1
        }
        Resolver.flush(verify: false)

        if !sourceLabel.isEmpty {
            Output.dim("    依据：\(sourceLabel) \(domains.count) 条")
        }
        if result.unblockedDomains > 0 {
            Output.ok("已解除 \(result.unblockedDomains) 个 Adobe 域名的拦截（处理 \(result.removedLines) 行）")
        }
        if result.removedManagedLines > 0 {
            Output.dim("    其中 mublock 托管块 \(result.removedManagedLines) 行")
        }
        if result.removedOtherLines > 0 {
            Output.dim("    其中其它工具 / 手工条目 \(result.removedOtherLines) 行")
        }
        if result.cleanedEmptyBlocks > 0 {
            Output.dim("    清理空的屏蔽块 \(result.cleanedEmptyBlocks) 个")
        }
        if result.unblockedDomains == 0 && result.removedManagedLines > 0 {
            Output.ok("已清理 mublock 的 Adobe 托管块（\(result.removedManagedLines) 行）")
        }
        Output.ok("✅ 已恢复正常：Adobe 域名不再被 hosts 拦截")
        return 0
    }

    /// 全部恢复默认（只撤销 mublock 自己的修改，不动其它应用写入 hosts 的条目）：
    /// 停用定期复查，解除 mublock 的 Apple 更新屏蔽，移除 mublock 的 Adobe 托管块。
    /// 应用设置由 GUI 侧另行重置；hosts 彻底恢复默认内容请用 `hostsReset`。
    public static func resetAllDefaults() -> Int32 {
        Output.step("正在全部恢复默认（仅撤销 mublock 自身写入的屏蔽）…")

        // 先停用定期复查，避免 restore 清空状态后复查任务又把屏蔽写回去
        WatchManager.uninstall()

        let restoreCode = restore(keepHosts: false)
        let adobeCode = adobeRemove()

        if restoreCode != 0 || adobeCode != 0 {
            Output.warn("部分步骤未完成（系统更新恢复：\(restoreCode)，Adobe 托管块清理：\(adobeCode)）")
            return 1
        }
        Output.ok("✅ 已全部恢复默认：mublock 的 Apple 更新屏蔽与 Adobe 托管块已解除（其它应用的 hosts 修改保持不变）")
        return 0
    }

    /// hosts 恢复默认：把 `/etc/hosts` 重置为 macOS 默认内容（仅 localhost 等基础条目），
    /// 移除所有工具 / 手工写入的屏蔽条目（不区分写入者），写入前自动备份原文件。
    public static func hostsReset() -> Int32 {
        Output.step("正在把 hosts 恢复默认…")

        let original: String
        do {
            original = try HostsManager.readHosts()
        } catch {
            Output.fail("读取 hosts 失败：\(error)")
            return 1
        }

        if HostsManager.isDefaultHosts(original) {
            Output.ok("hosts 已是 macOS 默认内容，无需修改")
            return 0
        }

        // 写入前备份当前 hosts，便于误操作时找回
        let backupDir = "/var/db/mublock-hosts-backup"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyyMMdd-HHmmss"
        let backupPath = backupDir + "/hosts-" + formatter.string(from: Date()) + ".bak"
        do {
            try SystemFiles.write(Data(original.utf8), to: backupPath, mode: 0o600, createParentDirectory: true)
            Output.dim("    已备份原 hosts：\(backupPath)")
        } catch {
            Output.warn("备份原 hosts 失败（仍继续恢复默认）：\(error)")
        }

        let removedLines = original.components(separatedBy: "\n").count - 1
        do {
            try HostsManager.writeHosts(HostsManager.defaultHostsContent)
        } catch {
            Output.fail("写入 hosts 失败：\(error)")
            return 1
        }
        Resolver.flush(verify: false)

        Output.ok("hosts 已重置为 macOS 默认内容（原 \(max(0, removedLines)) 行 → 默认 \(HostsManager.defaultHostsContent.components(separatedBy: "\n").count - 1) 行）")
        Output.ok("✅ hosts 已恢复默认")
        return 0
    }

    /// 只读查看 Adobe 托管块与列表覆盖情况。
    public static func adobeStatus() -> Int32 {
        Output.say("=== Adobe 遥测屏蔽状态 ===")
        let settings = SettingsStore.load()
        Output.say("    清单地址：\(settings.adobeListURL)（\(settings.usesDefaultAdobeListURL ? "默认" : "自定义")）")
        let hostsText = (try? HostsManager.readHosts()) ?? ""
        let status = AdobeBlocklist.status(in: hostsText)
        if status.managedEntries > 0 {
            Output.ok("mublock 托管块在位：\(status.managedEntries) 条（0.0.0.0）")
        } else {
            Output.dim("    无 mublock 写入的 Adobe 托管块")
        }

        if let cache = AdobeBlocklist.loadCache() {
            let covered = AdobeBlocklist.coverage(in: hostsText, domains: cache.domains)
            let blocked = AdobeBlocklist.blockedDomains(in: hostsText, domains: cache.domains)
            let formatter = DateFormatter()
            formatter.dateFormat = "yyyy-MM-dd HH:mm"
            let updatedText = cache.updated.map { formatter.string(from: $0) } ?? "未知时间"
            Output.say("    列表缓存：\(cache.domains.count) 条，更新于 \(updatedText)")
            if let url = cache.url {
                Output.say("    来源：\(url)")
            }
            if blocked == 0 {
                Output.ok("hosts 拦截：0 条（Adobe 处于正常状态）；覆盖 \(covered) 条")
            } else if blocked == cache.domains.count {
                Output.warn("hosts 拦截：\(blocked) 条（sudo mublock adobe restore 可恢复正常）")
            } else {
                Output.warn("hosts 拦截：\(blocked) 条，覆盖 \(covered) 条（sudo mublock adobe restore 可恢复正常）")
            }
        } else {
            Output.dim("    尚无列表缓存。运行 `sudo mublock adobe` 下载并应用")
        }
        return 0
    }

    // MARK: - 交互菜单

    public static func menu() -> Int32 {
        let options: [(title: String, args: [String])] = [
            ("🔒 屏蔽所有系统更新（block）", ["block"]),
            ("🛡️ 只屏蔽大版本，保留安全更新（major-only）", ["major-only"]),
            ("🧹 清除更新小红点（badge）", ["badge"]),
            ("🚫 屏蔽 Adobe 遥测域名（adobe）", ["adobe"]),
            ("🧽 移除 mublock 写入的 Adobe 屏蔽（adobe remove）", ["adobe", "remove"]),
            ("♻️ 恢复正常：解除全部 Adobe 域名拦截（adobe restore）", ["adobe", "restore"]),
            ("📋 查看当前状态（status）", ["status"]),
            ("✅ 验证屏蔽效果（verify）", ["verify"]),
            ("🔓 恢复系统更新（restore）", ["restore"]),
            ("🔄 全部恢复默认（仅撤销 mublock 自身屏蔽）", ["defaults"]),
            ("🧨 hosts 恢复默认（重置为 macOS 默认内容，含其它应用条目）", ["hosts", "reset"])
        ]

        Output.say("")
        Output.say("macOS 更新屏蔽工具（mublock Swift v\(MBConstants.version)）")
        Output.say("")
        for (index, option) in options.enumerated() {
            Output.say("  \(index + 1)) \(option.title)")
        }
        Output.say("  0) 退出")
        Output.say("")
        Output.say("请选择 [0-\(options.count)]：")

        guard let line = readLine() else { return 0 }
        let trimmed = line.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let choice = Int(trimmed), choice >= 1, choice <= options.count else {
            Output.say("已取消。")
            return 0
        }

        let selected = options[choice - 1]
        let executable = CommandLine.arguments.first ?? "mublock"
        Output.say("")
        return CLI.run([executable] + selected.args)
    }
}
