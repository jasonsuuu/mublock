import Foundation

/// 「更新小红点」清理器。
///
/// macOS 14+ 的更新角标由两层决定：
/// 1. `~/Library/Preferences/com.apple.systempreferences.plist`（以及容器内副本）里的
///    `AttentionPrefBundleIDs` —— Dock / 系统设置实际渲染出的红点数字；
/// 2. `~/Library/CoreFollowUp/items.db` 里的软件更新 FollowUp 条目 —— 持续提示并可能把角标写回
///    `AttentionPrefBundleIDs` 的根源；该目录受隐私保护，读取需要「完全磁盘访问权限」。
///
/// 清理顺序：先删 FollowUp 条目（失败不致命）→ 清 `AttentionPrefBundleIDs` 里的更新键 →
/// 清更新缓存 → 通知 followupd / 系统设置扩展 / Dock 重新加载。
public enum BadgeCleaner {

    // MARK: - 常量

    public static let attentionPrefKey = "AttentionPrefBundleIDs"
    public static let followUpSettingsExtensionID = "com.apple.FollowUpSettings.FollowUpSettingsExtension"

    public static let followUpMatchColumns = [
        "uuid", "client_identifier", "extension_identifier",
        "group_identifier", "target_bundle_identifier", "type_id"
    ]

    public static let followUpMatchPatterns = ["%softwareupdate%", "%software-update%"]

    // MARK: - 纯逻辑：键匹配与 plist 解析

    /// 判断 `AttentionPrefBundleIDs` 里的某个键是否代表「软件更新 / FollowUp 引导」角标。
    public static func isUpdateAttentionKey(_ key: String) -> Bool {
        let lower = key.lowercased()
        return lower.contains("softwareupdate")
            || lower.contains("software-update")
            || key == followUpSettingsExtensionID
    }

    /// 取出 plist 里 `AttentionPrefBundleIDs` 的全部条目（供诊断与清理使用）。
    public static func attentionPrefs(inPlistData data: Data?) -> [String: Int] {
        guard let data,
              let dict = ManagedPrefs.dictionary(from: data),
              let attention = dict[attentionPrefKey] as? [String: Any] else {
            return [:]
        }
        var result: [String: Int] = [:]
        for (key, value) in attention {
            if let number = value as? NSNumber {
                result[key] = number.intValue
            } else if let string = value as? String, let number = Int(string) {
                result[key] = number
            }
        }
        return result
    }

    /// 当前仍处于激活状态（值 > 0）的更新角标条目。
    public static func activeUpdateBadges(inPlistData data: Data?) -> [String: Int] {
        attentionPrefs(inPlistData: data).filter { $0.value > 0 && isUpdateAttentionKey($0.key) }
    }

    /// 清掉更新相关键后应保留的其它角标条目；为空表示可以把整个键删掉。
    public static func remainingAttention(inPlistData data: Data?) -> [String: Int] {
        attentionPrefs(inPlistData: data).filter { !isUpdateAttentionKey($0.key) }
    }

    /// 构造 `defaults` 参数：保留其它角标时只重写剩余字典，否则整键删除。
    public static func defaultsArguments(target: String, remaining: [String: Int]) -> [String] {
        if remaining.isEmpty {
            return ["delete", target, attentionPrefKey]
        }
        var args = ["write", target, attentionPrefKey, "-dict"]
        for key in remaining.keys.sorted() {
            args += [key, "-int", String(remaining[key] ?? 0)]
        }
        return args
    }

    // MARK: - 纯逻辑：FollowUp 数据库 SQL 构造

    /// 解析 `PRAGMA table_info(items)` 的输出，取出列名。
    public static func parseTableColumns(_ pragmaOutput: String) -> [String] {
        var columns: [String] = []
        for line in pragmaOutput.split(separator: "\n", omittingEmptySubsequences: true) {
            let parts = line.split(separator: "|", omittingEmptySubsequences: false)
            if parts.count >= 2 {
                columns.append(String(parts[1]).trimmingCharacters(in: .whitespaces))
            }
        }
        return columns
    }

    public static func parseTableNames(_ output: String) -> Set<String> {
        Set(output.split(separator: "\n")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty })
    }

    /// 软件更新 FollowUp 条目的匹配条件；schema 对不上时返回 nil（宁可不删也不误删）。
    public static func followUpMatchClause(availableColumns: [String]) -> String? {
        let available = Set(availableColumns)
        let columns = followUpMatchColumns.filter { available.contains($0) }
        guard !columns.isEmpty else { return nil }
        var clauses: [String] = []
        for column in columns {
            for pattern in followUpMatchPatterns {
                clauses.append("lower(coalesce(\(column), '')) LIKE '\(pattern)'")
            }
        }
        return "(" + clauses.joined(separator: " OR ") + ")"
    }

    /// 一条事务内先删子表再删 items；外键未开启时也能清干净。
    public static func followUpCleanupSQL(availableColumns: [String], tables: Set<String>) -> String? {
        guard tables.contains("items"),
              let clause = followUpMatchClause(availableColumns: availableColumns) else {
            return nil
        }
        var lines = ["PRAGMA busy_timeout=5000;", "BEGIN IMMEDIATE;"]
        for child in ["notifications", "actions"] where tables.contains(child) {
            lines.append("DELETE FROM \(child) WHERE item_id IN (SELECT id FROM items WHERE \(clause));")
        }
        lines.append("DELETE FROM items WHERE \(clause);")
        lines.append("COMMIT;")
        return lines.joined(separator: "\n")
    }

    // MARK: - 路径

    /// `defaults` 的目标（名称或绝对路径）与对应的 plist 文件。
    /// 沙盒应用有两份偏好：容器内副本（`defaults` 用域名时命中它）和非容器副本（需用路径形式）。
    public static func systemPreferencesTargets(home: String) -> [(target: String, path: String)] {
        let containerDir = home + "/Library/Containers/com.apple.systempreferences/Data/Library/Preferences"
        return [
            (home + "/Library/Preferences/com.apple.systempreferences",
             home + "/Library/Preferences/com.apple.systempreferences.plist"),
            (containerDir + "/com.apple.systempreferences",
             containerDir + "/com.apple.systempreferences.plist")
        ]
    }

    public static func followUpDatabasePath(home: String) -> String {
        home + "/Library/CoreFollowUp/items.db"
    }

    // MARK: - 真实状态检测

    /// 两份 systempreferences plist 中仍激活的更新角标（合并）。
    public static func activeUpdateBadges(home: String = UserEnvironment.homeDirectory) -> [String: Int] {
        var merged: [String: Int] = [:]
        for entry in systemPreferencesTargets(home: home) {
            guard let data = FileManager.default.contents(atPath: entry.path) else { continue }
            for (key, value) in activeUpdateBadges(inPlistData: data) {
                merged[key] = max(merged[key] ?? 0, value)
            }
        }
        return merged
    }

    public static func hasActiveUpdateBadges(home: String = UserEnvironment.homeDirectory) -> Bool {
        !activeUpdateBadges(home: home).isEmpty
    }

    // MARK: - 以目标用户身份执行

    private static func isRoot() -> Bool {
        geteuid() == 0
    }

    /// 以登录用户（而非 root）身份运行，避免在用户目录里写出 root 属主的文件，
    /// 同时确保 `defaults` 访问的是该用户的 cfprefsd。
    private static func runAsTargetUser(_ executable: String, _ arguments: [String], timeout: TimeInterval = 30) -> CommandResult {
        if isRoot() {
            let user = UserEnvironment.userName
            if !user.isEmpty && user != "root" {
                return Shell.run(MBConstants.sudoTool, ["-u", user, "-H", executable] + arguments, timeout: timeout)
            }
        }
        return Shell.run(executable, arguments, timeout: timeout)
    }

    private static func ownerKillArguments(_ names: [String], signal: String? = nil) -> [String] {
        var args: [String] = []
        if let signal { args.append(signal) }
        if isRoot() {
            let user = UserEnvironment.userName
            if !user.isEmpty && user != "root" {
                args += ["-u", user]
            }
        }
        return args + names
    }

    // MARK: - 清理 AttentionPrefBundleIDs

    /// 清掉两份 systempreferences plist 里更新相关的角标键。
    public static func clearAttention(home: String = UserEnvironment.homeDirectory) -> (removedKeys: [String], failedPaths: [String]) {
        var removed = Set<String>()
        var failed: [String] = []
        for entry in systemPreferencesTargets(home: home) {
            guard let data = FileManager.default.contents(atPath: entry.path) else { continue }
            let attention = attentionPrefs(inPlistData: data)
            let updateKeys = attention.keys.filter { isUpdateAttentionKey($0) }
            guard !updateKeys.isEmpty else { continue }
            let remaining = attention.filter { !isUpdateAttentionKey($0.key) }
            let args = defaultsArguments(target: entry.target, remaining: remaining)
            let result = runAsTargetUser(MBConstants.defaultsTool, args, timeout: 30)
            if result.succeeded {
                removed.formUnion(updateKeys)
            } else {
                failed.append(entry.path)
            }
        }
        return (removed.sorted(), failed)
    }

    // MARK: - 清理 FollowUp items.db

    public enum FollowUpOutcome: Equatable, Sendable {
        /// 没有 FollowUp 数据库（从未产生过跟进条目）
        case absent
        /// 已删除 N 条软件更新跟进条目
        case cleaned(Int)
        /// 数据库存在，但没有软件更新条目
        case nothingToClean
        /// 被系统隐私保护（TCC）拒绝访问
        case inaccessible
        case failed(String)
    }

    private enum PathProbe {
        case exists
        case missing
        case denied
        case error(Int32)
    }

    private static func probe(_ path: String) -> PathProbe {
        var info = stat()
        if stat(path, &info) == 0 { return .exists }
        switch errno {
        case ENOENT, ENOTDIR: return .missing
        case EPERM, EACCES: return .denied
        default: return .error(errno)
        }
    }

    private static func classifySQLiteFailure(_ result: CommandResult) -> FollowUpOutcome {
        if result.timedOut { return .failed("sqlite3 超时") }
        let message = (result.stderr + "\n" + result.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        let lower = message.lowercased()
        if lower.contains("authorization denied")
            || lower.contains("unable to open database")
            || lower.contains("operation not permitted")
            || lower.contains("not authorized") {
            return .inaccessible
        }
        return .failed(message.isEmpty ? "sqlite3 退出码 \(result.status)" : message)
    }

    /// 删除 FollowUp 数据库里的软件更新跟进条目（连同 notifications / actions）。
    /// 目录受 TCC 保护时返回 `.inaccessible`，由调用方决定如何提示。
    public static func clearFollowUp(home: String = UserEnvironment.homeDirectory) -> FollowUpOutcome {
        let dbPath = followUpDatabasePath(home: home)
        switch probe(dbPath) {
        case .missing:
            return .absent
        case .denied:
            return .inaccessible
        case .error(let code):
            return .failed(String(cString: strerror(code)))
        case .exists:
            break
        }

        let columnsResult = runAsTargetUser(MBConstants.sqlite3Tool, [dbPath, "PRAGMA table_info(items);"])
        guard columnsResult.succeeded else { return classifySQLiteFailure(columnsResult) }
        let columns = parseTableColumns(columnsResult.stdout)

        let tablesResult = runAsTargetUser(MBConstants.sqlite3Tool, [dbPath, "SELECT name FROM sqlite_master WHERE type='table';"])
        guard tablesResult.succeeded else { return classifySQLiteFailure(tablesResult) }
        let tables = parseTableNames(tablesResult.stdout)

        guard let clause = followUpMatchClause(availableColumns: columns), tables.contains("items") else {
            return .nothingToClean
        }

        let countResult = runAsTargetUser(MBConstants.sqlite3Tool, [dbPath, "SELECT count(*) FROM items WHERE \(clause);"])
        guard countResult.succeeded else { return classifySQLiteFailure(countResult) }
        let count = Int(countResult.stdout.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 0
        guard count > 0 else { return .nothingToClean }

        guard let sql = followUpCleanupSQL(availableColumns: columns, tables: tables) else {
            return .nothingToClean
        }
        let deleteResult = runAsTargetUser(MBConstants.sqlite3Tool, [dbPath, sql], timeout: 30)
        guard deleteResult.succeeded else { return classifySQLiteFailure(deleteResult) }
        return .cleaned(count)
    }

    // MARK: - 清理缓存与重置界面进程

    /// 清掉已下载/已缓存的更新数据；`/Library/Updates` 只删内容、保留目录本身。
    public static func clearUpdateCaches(home: String = UserEnvironment.homeDirectory) -> Int {
        let fm = FileManager.default
        var removed = 0

        let updatesDir = "/Library/Updates"
        if let items = try? fm.contentsOfDirectory(atPath: updatesDir) {
            for item in items {
                do {
                    try fm.removeItem(atPath: updatesDir + "/" + item)
                    removed += 1
                } catch {}
            }
        }

        let paths = [
            home + "/Library/Caches/com.apple.preferences.softwareupdate",
            home + "/Library/Caches/com.apple.softwareupdate",
            "/Library/Caches/com.apple.softwareupdate",
            "/private/var/db/com.apple.softwareupdate"
        ]
        for path in paths where fm.fileExists(atPath: path) {
            do {
                try fm.removeItem(atPath: path)
                removed += 1
            } catch {}
        }
        return removed
    }

    /// 让 followupd 重新读库、系统设置扩展重算侧栏角标。
    /// followupd 会忽略 SIGTERM（killall 默认信号），必须用 SIGKILL 才能让它被 launchd 重新拉起。
    public static func restartFollowUpProcesses() {
        _ = Shell.run(MBConstants.killallTool, ownerKillArguments(["followupd"], signal: "-9"), timeout: 10)
        _ = Shell.run(MBConstants.killallTool, ownerKillArguments(["FollowUpSettingsExtension"], signal: "-9"), timeout: 10)
    }

    /// 在 FollowUp 进程之外，再让 Dock 刷新显示。
    public static func restartUIProcesses() {
        restartFollowUpProcesses()
        _ = Shell.run(MBConstants.killallTool, ownerKillArguments(["Dock"]), timeout: 10)
    }

    // MARK: - 全流程

    public struct ClearReport: Sendable {
        public var followUp: FollowUpOutcome = .absent
        public var clearedAttentionKeys: [String] = []
        public var failedAttentionPaths: [String] = []
        public var removedCacheEntries: Int = 0
        public var remainingActiveBadges: [String: Int] = [:]

        public var badgeCleared: Bool { remainingActiveBadges.isEmpty }
    }

    /// 完整清理一遍；调用方负责写 `SkipSetupItems` 与状态记录。
    /// `includeFollowUp` 为 false 时跳过 `~/Library/CoreFollowUp`（GUI 会先用用户身份单独清理，
    /// 这样 TCC 才归属到 Mublock.app 自身）。
    public static func clearAll(home: String = UserEnvironment.homeDirectory, includeFollowUp: Bool = true) -> ClearReport {
        var report = ClearReport()
        if includeFollowUp {
            report.followUp = clearFollowUp(home: home)
        }
        let attention = clearAttention(home: home)
        report.clearedAttentionKeys = attention.removedKeys
        report.failedAttentionPaths = attention.failedPaths
        report.removedCacheEntries = clearUpdateCaches(home: home)
        restartUIProcesses()
        report.remainingActiveBadges = activeUpdateBadges(home: home)
        return report
    }
}
