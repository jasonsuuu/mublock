import Foundation
import Observation
import SwiftUI
import AppKit
import MacBlockUpdatesCore

// MARK: - 快照

struct FlagState: Identifiable, Sendable {
    let flag: String
    let raw: String?

    var id: String { flag }

    var label: String {
        switch flag {
        case "AutomaticCheckEnabled": return "自动检查更新"
        case "AutomaticDownload": return "自动下载更新"
        case "AutomaticallyInstallMacOSUpdates": return "自动安装 macOS 更新"
        case "CriticalUpdateInstall": return "关键更新自动安装"
        case "ConfigDataInstall": return "配置数据自动安装"
        default: return flag
        }
    }

    var stateText: String { SystemDomainPrefs.stateLabel(raw) }
    var boolValue: Bool? { SystemDomainPrefs.boolValue(raw) }
}

struct ManagedLayerState: Sendable {
    let softwareUpdate: Bool
    let applicationAccess: Bool
    let setupAssistant: Bool

    var count: Int { [softwareUpdate, applicationAccess, setupAssistant].filter { $0 }.count }
}

/// 某一时刻从系统读取到的完整状态（纯值，可跨线程传递）。
struct StatusSnapshot: Sendable {
    let osVersion: String
    let architecture: String
    let conclusion: Conclusion
    let deferralInstalled: Bool
    let delayDays: Int?
    let badgeSuppressed: Bool
    let hostsPresent: Bool
    let hostsPosition: HostsBlockPosition
    let hostsEffective: Bool
    let catalogReachable: Bool
    let recordedMode: String?
    let recordedDelay: Int?
    let flags: [FlagState]
    let watchInstalled: Bool
    let switchHostsPresent: Bool
    let switchHostsMode: String
    let managed: ManagedLayerState
    let isRoot: Bool
    let adobeManagedEntries: Int
    let adobeCachedTotal: Int?
    let adobeCovered: Int?
    let adobeBlockedTotal: Int
    let adobeCacheUpdated: Date?

    /// 采集一次真实系统状态。内含若干子进程调用，请在后台线程执行。
    static func load() -> StatusSnapshot {
        let delay = ManagedPrefs.deferralActiveValue()
        let badge = ManagedPrefs.badgeSuppressed()
        let hostsText = try? HostsManager.readHosts()
        let hostsContent = hostsText ?? ""
        let resolverBlocked = Resolver.hostsActuallyBlocking()
        let evaluated = StatusEvaluator.evaluate(
            deferralDelay: delay,
            badgeSuppressed: badge,
            hostsText: hostsText,
            resolverBlocked: resolverBlocked
        )
        let store = StateStore(directory: URL(fileURLWithPath: MBConstants.stateDir))
        let managed = ManagedLayerState(
            softwareUpdate: ManagedPrefs.readDictionary(atPath: MBConstants.mpSoftwareUpdate) != nil,
            applicationAccess: ManagedPrefs.readDictionary(atPath: MBConstants.mpApplicationAccess) != nil,
            setupAssistant: ManagedPrefs.readDictionary(atPath: MBConstants.mpSetupAssistant) != nil
        )
        let adobeStatus = AdobeBlocklist.status(in: hostsContent)
        let adobeCache = AdobeBlocklist.loadCache()
        let adobeBlockedCount = adobeCache.map {
            AdobeBlocklist.blockedDomains(in: hostsContent, domains: $0.domains)
        } ?? adobeStatus.managedEntries
        return StatusSnapshot(
            osVersion: SystemInfo.macOSVersion(),
            architecture: SystemInfo.architecture(),
            conclusion: evaluated.conclusion,
            deferralInstalled: evaluated.deferralInstalled,
            delayDays: evaluated.delayDays,
            badgeSuppressed: evaluated.badgeSuppressed,
            hostsPresent: evaluated.hostsPresent,
            hostsPosition: evaluated.hostsPosition,
            hostsEffective: evaluated.hostsEffective,
            catalogReachable: evaluated.catalogReachable,
            recordedMode: store.mode,
            recordedDelay: store.delay,
            flags: SystemDomainPrefs.readAll().map { FlagState(flag: $0.flag, raw: $0.value) },
            watchInstalled: FileManager.default.fileExists(atPath: MBConstants.launchdPlist),
            switchHostsPresent: SwitchHostsDetector.isPresent(),
            switchHostsMode: SwitchHostsDetector.writeMode(),
            managed: managed,
            isRoot: SystemInfo.isRoot(),
            adobeManagedEntries: adobeStatus.managedEntries,
            adobeCachedTotal: adobeCache?.domains.count,
            adobeCovered: adobeCache.map { AdobeBlocklist.coverage(in: hostsContent, domains: $0.domains) },
            adobeBlockedTotal: adobeBlockedCount,
            adobeCacheUpdated: adobeCache?.updated
        )
    }

    // MARK: 文案派生

    var modeTitle: String {
        switch recordedMode {
        case "block": return "全部屏蔽更新"
        case "major-only": return "仅屏蔽大版本"
        case "badge": return "仅清除小红点"
        default: return deferralInstalled ? "已配置（策略未记录）" : "未启用防护"
        }
    }

    var conclusionTitle: String {
        switch conclusion {
        case .effective: return "屏蔽已生效"
        case .degraded: return "延迟层已生效"
        case .inactive: return "尚未屏蔽更新"
        }
    }

    var conclusionSubtitle: String {
        switch conclusion {
        case .effective:
            return "大版本升级已被压制，更新目录可达，可交叉验证。"
        case .degraded:
            return "延迟层已生效，但 hosts 层同时拦截，无法交叉验证——这不是故障。"
        case .inactive:
            if deferralInstalled { return "托管偏好已写入但尚未生效，可尝试重新应用。" }
            return "系统仍可能自动升级大版本。建议开启「只屏蔽大版本」。"
        }
    }

    var hostsStateTitle: String {
        switch hostsPosition {
        case .before: return "在位 · 位置正确"
        case .after: return "位置错误"
        case .none: return "未写入"
        }
    }

    var hostsStateDetail: String {
        if !hostsPresent { return "9 个 Apple 更新域名未被拦截" }
        if hostsPosition == .after { return "SwitchHosts 刷新后会被抹掉" }
        return hostsEffective ? "解析器实测：解析到回环地址" : "解析器实测：仍走 DNS"
    }

    // MARK: Adobe 屏蔽文案

    var adobeIsFullyCovered: Bool {
        guard let total = adobeCachedTotal, let covered = adobeCovered else { return false }
        return total > 0 && covered == total
    }

    var adobeIsActive: Bool { adobeBlockedTotal > 0 || adobeManagedEntries > 0 }

    var adobeTitle: String {
        if adobeBlockedTotal == 0 {
            return adobeCachedTotal == nil ? "尚未应用" : "未拦截"
        }
        if adobeManagedEntries > 0 {
            return "已应用 · 托管 \(adobeManagedEntries) 条"
        }
        if let total = adobeCachedTotal, total > 0 {
            return "拦截中 · \(adobeBlockedTotal) / \(total) 条"
        }
        return "拦截中 · \(adobeBlockedTotal) 条"
    }

    var adobeDetail: String {
        if adobeBlockedTotal == 0 {
            if adobeCachedTotal == nil {
                return "从 macwk.cn 下载 Adobe 遥测域名列表，把缺失项以 0.0.0.0 写入 hosts；可随时恢复正常。"
            }
            return "当前 hosts 中没有 Adobe 域名的拦截记录，Adobe 服务联网正常；点「应用 / 更新」可重新写入。"
        }
        let otherCount = max(0, adobeBlockedTotal - min(adobeManagedEntries, adobeBlockedTotal))
        if adobeManagedEntries > 0 {
            if otherCount > 0 {
                return "当前共拦截 \(adobeBlockedTotal) 条 Adobe 域名：mublock 托管 \(adobeManagedEntries) 条，其它工具或手工 \(otherCount) 条；点「恢复正常」可全部解除。"
            }
            return "mublock 托管块在位（\(adobeManagedEntries) 条）；点「恢复正常」解除全部拦截，或点「移除」只清理托管块。"
        }
        if let total = adobeCachedTotal, total > 0 {
            return "当前 \(adobeBlockedTotal) / \(total) 条 Adobe 域名被其它工具或手工写入的 hosts 条目拦截；点「恢复正常」可一并解除（不影响其它域名）。"
        }
        return "当前拦截 \(adobeBlockedTotal) 条 Adobe 域名；点「恢复正常」可解除拦截。"
    }
}

// MARK: - 日志 / 提示

struct LogEntry: Identifiable, Sendable {
    enum Level: Sendable {
        case command, info, success, warning, error
    }

    let id = UUID()
    let date: Date
    let level: Level
    let text: String
}

struct ToastMessage: Identifiable, Equatable {
    enum Style { case success, warning, error, info }

    let id = UUID()
    let text: String
    let style: Style
}

// MARK: - 动作

enum UserAction: Sendable {
    case majorOnly(days: Int)
    case block(days: Int)
    case restore
    case badge
    case verify
    case doctor
    case watchInstall
    case watchUninstall
    case adobeApply(url: String)
    case adobeRemove
    case adobeRestore(url: String)
    case resetAll
    case hostsReset

    var arguments: [String] {
        switch self {
        case .majorOnly(let days): return ["major-only", String(days)]
        case .block(let days): return ["block", String(days)]
        case .restore: return ["restore"]
        case .badge: return ["badge"]
        case .verify: return ["verify"]
        case .doctor: return ["doctor"]
        case .watchInstall: return ["watch", "--install"]
        case .watchUninstall: return ["watch", "--uninstall"]
        case .adobeApply(let url): return ["adobe", "apply", "--url", url]
        case .adobeRemove: return ["adobe", "remove"]
        case .adobeRestore(let url): return ["adobe", "restore", "--url", url]
        case .resetAll: return ["defaults"]
        case .hostsReset: return ["hosts", "reset"]
        }
    }

    var requiresAdmin: Bool {
        switch self {
        case .verify, .doctor: return false
        default: return true
        }
    }

    var title: String {
        switch self {
        case .majorOnly: return "只屏蔽大版本"
        case .block: return "全部屏蔽更新"
        case .restore: return "恢复系统更新"
        case .badge: return "清除更新小红点"
        case .verify: return "验证屏蔽效果"
        case .doctor: return "诊断"
        case .watchInstall: return "启用定期复查"
        case .watchUninstall: return "停用定期复查"
        case .adobeApply: return "更新 Adobe 屏蔽规则"
        case .adobeRemove: return "移除 Adobe 屏蔽块"
        case .adobeRestore: return "恢复正常（解除 Adobe 拦截）"
        case .resetAll: return "全部恢复默认"
        case .hostsReset: return "hosts 恢复默认"
        }
    }

    var prompt: String {
        switch self {
        case .majorOnly: return "mublock 需要管理员权限来压制大版本升级"
        case .block: return "mublock 需要管理员权限来屏蔽系统更新"
        case .restore: return "mublock 需要管理员权限来恢复系统更新设置"
        case .badge: return "mublock 需要管理员权限来清除更新小红点"
        case .watchInstall: return "mublock 需要管理员权限来安装定期复查任务"
        case .watchUninstall: return "mublock 需要管理员权限来移除定期复查任务"
        case .adobeApply: return "mublock 需要管理员权限来更新 hosts 中的 Adobe 屏蔽规则"
        case .adobeRemove: return "mublock 需要管理员权限来移除 hosts 中的 Adobe 屏蔽块"
        case .adobeRestore: return "mublock 需要管理员权限来解除 hosts 中的 Adobe 域名拦截"
        case .resetAll: return "mublock 需要管理员权限来解除自身写入的 Apple 更新与 Adobe 屏蔽，并恢复默认设置"
        case .hostsReset: return "mublock 需要管理员权限来把 /etc/hosts 重置为 macOS 默认内容"
        default: return "mublock 需要管理员权限"
        }
    }

    var successText: String {
        switch self {
        case .majorOnly: return "已设置为只屏蔽大版本"
        case .block: return "已屏蔽全部系统更新"
        case .restore: return "已恢复系统更新"
        case .badge: return "已清除更新小红点"
        case .verify: return "验证完成"
        case .doctor: return "诊断完成"
        case .watchInstall: return "定期复查已启用"
        case .watchUninstall: return "定期复查已停用"
        case .adobeApply: return "Adobe 屏蔽规则已更新"
        case .adobeRemove: return "已移除 mublock 写入的 Adobe 屏蔽"
        case .adobeRestore: return "已恢复正常：Adobe 域名已解除拦截"
        case .resetAll: return "已全部恢复默认：mublock 的屏蔽已解除，其它应用的 hosts 修改保持不变"
        case .hostsReset: return "hosts 已恢复为 macOS 默认内容"
        }
    }
}

// MARK: - 模型

@MainActor
@Observable
final class AppModel {
    static let delayPresets: [(days: Int, label: String)] = [
        (365, "1 年"),
        (1095, "3 年"),
        (3650, "10 年")
    ]

    var snapshot: StatusSnapshot?
    var isLoading = true
    var isBusy = false
    var busyLabel = ""
    var log: [LogEntry] = []
    var toast: ToastMessage?
    var selectedDelay: Int = MBConstants.defaultDelay
    var lastRefresh: Date?
    var showRestoreConfirm = false
    var showBlockConfirm = false
    var showAdobeRestoreConfirm = false
    var showResetAllConfirm = false
    var showHostsResetConfirm = false

    // MARK: hosts 清单 / 设置面板

    /// 当前生效的 Adobe 清单地址（来自设置文件，默认 macwk）。
    var adobeListURL: String = SettingsStore.load().adobeListURL
    var showHostsSheet = false
    var hostsText: String?
    var hostsError: String?
    var hostsLoading = false
    var showAdobeSettings = false
    var adobeURLDraft = ""
    var adobeURLError: String?

    private var didInitializeDelay = false
    private var toastTask: Task<Void, Never>?
    private let forceApproxGlassKey = "forceApproxGlass"

    init() {
        log.append(LogEntry(date: Date(), level: .info, text: "就绪。修改系统设置时会弹出管理员授权框。"))
    }

    func bootstrap() async {
        await refresh()
        // 调试：启动时直接打开指定弹层（MUBLOCK_OPEN_PANEL=hosts|adobe）
        switch ProcessInfo.processInfo.environment["MUBLOCK_OPEN_PANEL"] {
        case "hosts": openHostsSheet()
        case "adobe": openAdobeSettings()
        default: break
        }
    }

    func refresh() async {
        if snapshot == nil { isLoading = true }
        let snap = await Task.detached(priority: .userInitiated) { StatusSnapshot.load() }.value
        snapshot = snap
        lastRefresh = Date()
        isLoading = false
        if !didInitializeDelay {
            didInitializeDelay = true
            if let recorded = snap.recordedDelay, Self.delayPresets.contains(where: { $0.days == recorded }) {
                selectedDelay = recorded
            }
        }
    }

    // MARK: 执行动作

    func run(_ action: UserAction) async {
        guard !isBusy else { return }
        guard let helper = CLIExecutor.helperURL() else {
            append(.error, "找不到内置的 mublock 可执行文件（应位于 App 包 Contents/Helpers/mublock）")
            showToast("缺少内置命令行组件", style: .error)
            return
        }

        isBusy = true
        busyLabel = action.title

        let executablePath = helper.path
        var result: CLIExecutionResult
        var followUpNeedsAccess = false

        if case .badge = action {
            // 两步执行：先由管理员步骤清系统角标/缓存（跳过 TCC 受限的 FollowUp 数据库），
            // 再以 Mublock 自身身份直接清理 FollowUp 数据库；后者需要用户给 Mublock 授予完全磁盘访问权限。
            append(.command, "$ mublock badge --skip-followup")
            let adminPrompt = action.prompt
            result = await Task.detached(priority: .userInitiated) {
                await CLIExecutor.runAsAdmin(executablePath: executablePath, args: ["badge", "--skip-followup"], prompt: adminPrompt)
            }.value
            ingest(result)

            if !result.cancelled && !result.timedOut {
                append(.command, "$ mublock badge --followup-only")
                let followUp = await Task.detached(priority: .userInitiated) {
                    await CLIExecutor.runDirect(executablePath: executablePath, args: ["badge", "--followup-only"], timeout: 90)
                }.value
                ingest(followUp)
                followUpNeedsAccess = followUp.output.contains("完全磁盘访问权限")
            }
        } else {
            append(.command, "$ mublock " + action.arguments.joined(separator: " "))
            let arguments = action.arguments
            let admin = action.requiresAdmin
            let prompt = action.prompt
            result = await Task.detached(priority: .userInitiated) {
                if admin {
                    return await CLIExecutor.runAsAdmin(executablePath: executablePath, args: arguments, prompt: prompt)
                }
                return await CLIExecutor.runDirect(executablePath: executablePath, args: arguments, timeout: 90)
            }.value
            ingest(result)
        }

        isBusy = false
        busyLabel = ""

        var localResetFailed = false
        if case .resetAll = action, !result.cancelled, !result.timedOut {
            localResetFailed = !applyLocalDefaults()
        }

        await refresh()

        if result.cancelled {
            showToast("已取消授权，未做任何更改", style: .warning)
        } else if result.timedOut {
            showToast("执行超时", style: .error)
        } else if localResetFailed {
            showToast("系统屏蔽已尝试解除，但应用设置重置失败", style: .error)
        } else if result.ok {
            if followUpNeedsAccess {
                showToast("角标已清除；授予「完全磁盘访问权限」后可移除侧栏更新提示", style: .warning)
                openFullDiskAccessSettings()
            } else {
                showToast(action.successText, style: .success)
            }
        } else {
            showToast("操作未完全成功（退出码 \(result.exitCode)）", style: .error)
        }
    }

    /// 打开「系统设置 → 隐私与安全性 → 完全磁盘访问权限」，方便用户给 Mublock 授权后重试。
    func openFullDiskAccessSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
            NSWorkspace.shared.open(url)
        }
    }

    func clearLog() {
        log.removeAll()
        append(.info, "日志已清空。")
    }

    // MARK: - hosts 清单面板

    var hostsLines: [String] {
        guard let hostsText else { return [] }
        var lines = hostsText.components(separatedBy: "\n")
        if lines.last == "" { lines.removeLast() }
        return lines
    }

    var hostsHasUpdateBlock: Bool {
        guard let hostsText else { return false }
        return hostsText.contains(MBConstants.hostsBegin)
            || hostsText.contains(MBConstants.legacyBlockBegin)
    }

    func openHostsSheet() {
        showHostsSheet = true
        Task { await loadHosts() }
    }

    func closeHostsSheet() {
        showHostsSheet = false
    }

    func reloadHosts() {
        Task { await loadHosts() }
    }

    func loadHosts() async {
        hostsLoading = true
        hostsError = nil
        let loaded: (text: String?, error: String?) = await Task.detached(priority: .userInitiated) {
            do {
                return (try HostsManager.readHosts(), nil)
            } catch {
                return (nil, error.localizedDescription)
            }
        }.value
        hostsText = loaded.text
        hostsError = loaded.error
        hostsLoading = false
    }

    /// 用系统「文本编辑」打开 /etc/hosts（保存时系统会要求管理员授权）。
    func openHostsInTextEdit() {
        let fileURL = URL(fileURLWithPath: MBConstants.hostsFile)
        let candidates = ["/System/Applications/TextEdit.app", "/Applications/TextEdit.app"]
        if let appPath = candidates.first(where: { FileManager.default.fileExists(atPath: $0) }) {
            let configuration = NSWorkspace.OpenConfiguration()
            NSWorkspace.shared.open(
                [fileURL],
                withApplicationAt: URL(fileURLWithPath: appPath),
                configuration: configuration
            ) { [weak self] _, error in
                guard let error else { return }
                Task { @MainActor in
                    self?.append(.error, "打开文本编辑失败：\(error.localizedDescription)")
                }
            }
        } else {
            NSWorkspace.shared.open(fileURL)
        }
    }

    /// 在访达中显示 /etc/hosts（/etc 是符号链接，这里定位到 /private/etc）。
    func revealHostsInFinder() {
        let resolved = (MBConstants.hostsFile as NSString).resolvingSymlinksInPath
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: resolved)])
    }

    // MARK: - Adobe 清单地址设置

    func openAdobeSettings() {
        adobeURLDraft = adobeListURL
        adobeURLError = nil
        showAdobeSettings = true
    }

    func closeAdobeSettings() {
        showAdobeSettings = false
        adobeURLError = nil
    }

    func saveAdobeSettings() {
        let trimmed = adobeURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let normalized = SettingsStore.normalizedAdobeURL(trimmed) else {
            adobeURLError = "请输入有效的 http / https 地址（不含空格）"
            return
        }
        var settings = SettingsStore.load()
        settings.adobeListURL = normalized
        do {
            try SettingsStore.save(settings)
        } catch {
            adobeURLError = "保存设置失败：\(error)"
            return
        }
        adobeListURL = normalized
        adobeURLDraft = normalized
        adobeURLError = nil
        showAdobeSettings = false
        append(.info, "已保存 Adobe 清单地址：\(normalized)")
        showToast(normalized == AdobeBlocklist.defaultListURL ? "已恢复默认 Adobe 清单地址" : "已保存 Adobe 清单地址", style: .success)
    }

    /// 请求「全部恢复默认」：先关掉设置弹层，再弹出管理员确认框。
    func requestResetAllDefaults() {
        showAdobeSettings = false
        adobeURLError = nil
        showResetAllConfirm = true
    }

    /// 请求「hosts 恢复默认」：先关掉 hosts 清单弹层，再弹出确认框。
    func requestHostsResetDefaults() {
        showHostsSheet = false
        showHostsResetConfirm = true
    }

    /// 全部恢复默认的本地部分：Adobe 清单地址、延迟档位、对照调试选项恢复默认值。
    /// 系统层面的 Apple 更新屏蔽与 Adobe 屏蔽解除由 `mublock defaults` 完成。
    @discardableResult
    func applyLocalDefaults() -> Bool {
        do {
            try SettingsStore.reset()
        } catch {
            append(.error, "恢复默认设置失败：\(error)")
            return false
        }
        adobeListURL = AdobeBlocklist.defaultListURL
        adobeURLDraft = AdobeBlocklist.defaultListURL
        adobeURLError = nil
        showAdobeSettings = false
        selectedDelay = MBConstants.defaultDelay
        UserDefaults.standard.set(false, forKey: forceApproxGlassKey)
        append(.info, "应用设置已恢复默认（Adobe 清单地址、延迟档位、对照调试选项）")
        return true
    }

    func showToast(_ text: String, style: ToastMessage.Style) {
        toastTask?.cancel()
        withAnimation(.spring(response: 0.32, dampingFraction: 0.82)) {
            toast = ToastMessage(text: text, style: style)
        }
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.8))
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self, self.toast?.text == text else { return }
                withAnimation(.easeOut(duration: 0.25)) { self.toast = nil }
            }
        }
    }

    // MARK: 输出解析

    private func ingest(_ result: CLIExecutionResult) {
        let clean = OutputSanitizer.stripANSI(result.output)
        let lines = clean.components(separatedBy: "\n")
        var emitted = false
        for rawLine in lines {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            emitted = true
            if line.hasPrefix("[ok]") {
                append(.success, String(line.dropFirst(4)).trimmingCharacters(in: .whitespaces))
            } else if line.hasPrefix("[warn]") {
                append(.warning, String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces))
            } else if line.hasPrefix("[fail]") {
                append(.error, String(line.dropFirst(6)).trimmingCharacters(in: .whitespaces))
            } else if line.hasPrefix("==>") {
                append(.info, String(line.dropFirst(3)).trimmingCharacters(in: .whitespaces))
            } else {
                append(.info, line)
            }
        }
        if result.cancelled {
            append(.warning, "已取消管理员授权")
        } else if result.timedOut {
            append(.error, "命令执行超时")
        } else if !result.ok {
            if !emitted {
                append(.error, "命令失败，退出码 \(result.exitCode)")
            } else {
                append(.error, "命令退出码 \(result.exitCode)")
            }
        }
    }

    func append(_ level: LogEntry.Level, _ text: String) {
        log.append(LogEntry(date: Date(), level: level, text: text))
    }
}
