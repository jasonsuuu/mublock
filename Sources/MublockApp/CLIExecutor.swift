import Foundation
import MacBlockUpdatesCore

/// 一次 `mublock` 子命令的执行结果。
struct CLIExecutionResult: Sendable {
    let exitCode: Int32
    let output: String
    let cancelled: Bool
    let timedOut: Bool

    var ok: Bool { !cancelled && !timedOut && exitCode == 0 }
}

/// GUI 与内置 `mublock` 命令行之间的桥。
///
/// 所有修改系统状态的操作都通过 `osascript ... with administrator privileges`
/// 触发系统原生的管理员密码框，命令输出被完整回收后在界面日志里展示。
enum CLIExecutor {
    static let exitMarker = "__MUBLOCK_RC__="

    /// 定位内置的 mublock 可执行文件：App 包内固定为 Contents/Helpers/mublock；
    /// 未打包的开发态退到可执行文件同目录的小写 `mublock`（如 .build/debug/mublock）。
    /// 注意：APFS 默认大小写不敏感，不能把 `Contents/MacOS/mublock` 当作回退候选（会撞上 `Mublock` 自身）。
    static func helperURL() -> URL? {
        let fm = FileManager.default
        let bundleURL = Bundle.main.bundleURL
        let bundled = bundleURL.appendingPathComponent("Contents/Helpers/mublock")
        if fm.isExecutableFile(atPath: bundled.path) {
            return bundled
        }
        // 处于 .app 包内却找不到 Helpers → 不回退，直接报缺失，避免误把自己当 CLI 执行。
        if bundleURL.pathExtension.lowercased() == "app" {
            return nil
        }
        if let exe = Bundle.main.executableURL {
            let sibling = exe.deletingLastPathComponent().appendingPathComponent("mublock")
            if fm.isExecutableFile(atPath: sibling.path) { return sibling }
        }
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath)
        for sub in [".build/debug/mublock", ".build/release/mublock"] {
            let candidate = cwd.appendingPathComponent(sub)
            if fm.isExecutableFile(atPath: candidate.path) { return candidate }
        }
        return nil
    }

    // MARK: - 转义

    static func shellQuote(_ value: String) -> String {
        if value.isEmpty { return "''" }
        return "'" + value.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    static func appleScriptEscape(_ value: String) -> String {
        value
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
    }

    // MARK: - 管理员脚本构造/解析（纯函数，便于单测）

    static func buildAdminScript(executablePath: String, args: [String], prompt: String) -> String {
        let command = ([executablePath] + args).map(shellQuote).joined(separator: " ")
        let marker = exitMarker
        let wrapped = "{ \(command) 2>&1; }; rc=$?; printf '\\n\(marker)%s\\n' \"$rc\"; exit 0"
        return "do shell script \"\(appleScriptEscape(wrapped))\" with prompt \"\(appleScriptEscape(prompt))\" with administrator privileges"
    }

    static func parseAdminOutput(_ raw: String) -> (exitCode: Int32, output: String) {
        let lines = raw.components(separatedBy: "\n")
        var code: Int32 = 0
        var found = false
        var kept: [String] = []
        for line in lines {
            if line.hasPrefix(exitMarker) {
                let value = line.dropFirst(exitMarker.count).trimmingCharacters(in: .whitespaces)
                code = Int32(value) ?? 1
                found = true
            } else {
                kept.append(line)
            }
        }
        if !found { code = 0 }
        return (code, keeptrim(kept.joined(separator: "\n")))
    }

    private static func keeptrim(_ text: String) -> String {
        var out = text
        while out.hasSuffix("\n") || out.hasSuffix("\r") { out.removeLast() }
        return out
    }

    // MARK: - 执行

    static func runDirect(executablePath: String, args: [String], timeout: TimeInterval = 90) async -> CLIExecutionResult {
        await withCheckedContinuation { (continuation: CheckedContinuation<CLIExecutionResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Shell.run(executablePath, args, timeout: timeout)
                var output = result.stdout
                let err = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                if !err.isEmpty {
                    output += (output.isEmpty ? "" : "\n") + err
                }
                continuation.resume(returning: CLIExecutionResult(
                    exitCode: result.status,
                    output: keeptrim(output),
                    cancelled: false,
                    timedOut: result.timedOut
                ))
            }
        }
    }

    static func runAsAdmin(executablePath: String, args: [String], prompt: String, timeout: TimeInterval = 300) async -> CLIExecutionResult {
        let script = buildAdminScript(executablePath: executablePath, args: args, prompt: prompt)
        return await withCheckedContinuation { (continuation: CheckedContinuation<CLIExecutionResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let result = Shell.run(MBConstants.osascriptTool, ["-e", script], timeout: timeout)
                if result.timedOut {
                    continuation.resume(returning: CLIExecutionResult(
                        exitCode: 124,
                        output: "请求管理员授权超时（\(Int(timeout)) 秒）",
                        cancelled: false,
                        timedOut: true
                    ))
                    return
                }
                if result.status != 0 {
                    let err = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
                    let lower = err.lowercased()
                    let cancelled = err.contains("-128") || lower.contains("cancel") || err.contains("取消")
                    let message = err.isEmpty ? "无法请求管理员权限（osascript 退出码 \(result.status)）" : err
                    continuation.resume(returning: CLIExecutionResult(
                        exitCode: result.status,
                        output: message,
                        cancelled: cancelled,
                        timedOut: false
                    ))
                    return
                }
                let parsed = parseAdminOutput(result.stdout)
                continuation.resume(returning: CLIExecutionResult(
                    exitCode: parsed.exitCode,
                    output: parsed.output,
                    cancelled: false,
                    timedOut: false
                ))
            }
        }
    }
}

/// 从命令行输出中剥离 ANSI 颜色码（防御性处理）。
enum OutputSanitizer {
    static func stripANSI(_ text: String) -> String {
        var result = ""
        var iterator = text.unicodeScalars.makeIterator()
        var pending: [Unicode.Scalar] = []
        var inEscape = false
        while let scalar = iterator.next() {
            if inEscape {
                pending.append(scalar)
                if scalar.value >= 0x40 && scalar.value <= 0x7E {
                    inEscape = false
                    pending.removeAll()
                }
                continue
            }
            if scalar.value == 0x1B {
                inEscape = true
                pending.removeAll()
                continue
            }
            result.unicodeScalars.append(scalar)
        }
        return result
    }
}
