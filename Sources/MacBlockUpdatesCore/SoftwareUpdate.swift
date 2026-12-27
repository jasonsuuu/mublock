import Foundation

/// `softwareupdate --list` 的探测结果。
public enum SoftwareUpdateOutcome: Equatable {
    case noUpdates
    case updates([String])
    /// 退出码非 0 且不是超时：典型是网络层拦截（TLS/连接失败）
    case networkBlocked
    case timeout
}

public enum SoftwareUpdateChecker {
    /// 纯函数解析 `softwareupdate --list` 的输出。
    public static func parse(stdout: String, stderr: String, status: Int32, timedOut: Bool) -> SoftwareUpdateOutcome {
        if timedOut {
            return .timeout
        }
        let combined = stdout + stderr
        if combined.contains("No new software available") {
            return .noUpdates
        }
        if status != 0 {
            return .networkBlocked
        }
        let updates = stdout
            .split(separator: "\n", omittingEmptySubsequences: false)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { $0.hasPrefix("Title:") }
        if updates.isEmpty {
            return .noUpdates
        }
        return .updates(updates)
    }

    /// 实际运行 `softwareupdate --list`。超时后杀掉子进程。
    public static func probe(timeout: TimeInterval = 25) -> SoftwareUpdateOutcome {
        let result = Shell.run(MBConstants.softwareUpdateTool, ["--list"], timeout: timeout)
        return parse(stdout: result.stdout, stderr: result.stderr, status: result.status, timedOut: result.timedOut)
    }

    /// 开关系统自动检查计划（softwareupdate --schedule on/off）。
    @discardableResult
    public static func schedule(on: Bool) -> Bool {
        let result = Shell.run(MBConstants.softwareUpdateTool, ["--schedule", on ? "on" : "off"], timeout: 20)
        return result.succeeded
    }
}
