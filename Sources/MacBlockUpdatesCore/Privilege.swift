import Foundation

/// 提权：需要 root 的命令在非 root 环境下自动请求授权。
///
/// 路径按「打扰程度」从低到高：
///   1. 已经是 root → 直接继续
///   2. sudo 凭据已缓存（sudo -n 可用）→ 无感以 root 重跑自身
///   3. 交互式终端 → 用 sudo 重跑自身（密码提示打在终端里）
///   4. 非交互环境 → osascript `with administrator privileges` 弹系统密码框（带超时）
public enum Privilege {
    public static func currentExecutablePath() -> String {
        if let path = Bundle.main.executablePath, FileManager.default.isExecutableFile(atPath: path) {
            return path
        }
        let arg0 = CommandLine.arguments.first ?? "mublock"
        if arg0.contains("/") {
            return URL(fileURLWithPath: arg0).standardizedFileURL.path
        }
        return arg0
    }

    /// 若需要提权且当前不是 root：以 root 重跑自身并返回子进程退出码；否则返回 nil。
    public static func escalateIfNeeded(requiresRoot: Bool, rawArgs: [String]) -> Int32? {
        guard requiresRoot, !SystemInfo.isRoot() else { return nil }

        let executable = currentExecutablePath()
        Output.step("需要管理员权限，正在请求授权…")

        // 2) 缓存的 sudo 凭据
        let cached = Shell.run("/usr/bin/sudo", ["-n", "true"], timeout: 5)
        if cached.succeeded {
            return runWithInheritedStdio("/usr/bin/sudo", ["-n", executable] + rawArgs)
        }

        // 3) 交互式终端：sudo 正常提示密码
        if SystemInfo.isInteractiveTerminal() {
            let code = runWithInheritedStdio("/usr/bin/sudo", [executable] + rawArgs)
            if code != 127 {
                return code
            }
            // sudo 本身不可用（受限环境）时继续走 GUI 通道
        }

        // 4) 非交互环境：osascript 管理员密码框
        return runViaOsascript(executable: executable, arguments: rawArgs)
    }

    private static func runWithInheritedStdio(_ executable: String, _ arguments: [String]) -> Int32 {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardInput = FileHandle.standardInput
        process.standardOutput = FileHandle.standardOutput
        process.standardError = FileHandle.standardError
        do {
            try process.run()
        } catch {
            return 127
        }
        process.waitUntilExit()
        return process.terminationStatus
    }

    private static func shellQuote(_ value: String) -> String {
        if value.isEmpty { return "''" }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    private static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func runViaOsascript(executable: String, arguments: [String]) -> Int32 {
        let command = ([executable] + arguments).map(shellQuote).joined(separator: " ") + " 2>&1"
        let script = "do shell script \"\(appleScriptEscape(command))\" with administrator privileges"
        let result = Shell.run(MBConstants.osascriptTool, ["-e", script], timeout: 180)

        if !result.stdout.isEmpty {
            FileHandle.standardOutput.write(Data(result.stdout.utf8))
        }
        if result.timedOut {
            Output.fail("提权超时（180s）——系统密码框未被确认")
            return 124
        }
        if result.status != 0 {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            if !message.isEmpty {
                Output.fail("提权失败：\(message)")
            } else {
                Output.fail("提权失败（可能已取消授权）")
            }
            return 1
        }
        return 0
    }
}
