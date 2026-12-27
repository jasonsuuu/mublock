import Foundation

/// 一次外部命令执行的结果。
public struct CommandResult: Sendable {
    public let status: Int32
    public let stdout: String
    public let stderr: String
    public let timedOut: Bool

    public var combined: String { stdout + stderr }
    public var succeeded: Bool { !timedOut && status == 0 }

    public init(status: Int32, stdout: String, stderr: String, timedOut: Bool = false) {
        self.status = status
        self.stdout = stdout
        self.stderr = stderr
        self.timedOut = timedOut
    }
}

private final class DataAccumulator: @unchecked Sendable {
    private let lock = NSLock()
    private var buffer = Data()

    func append(_ chunk: Data) {
        lock.lock()
        buffer.append(chunk)
        lock.unlock()
    }

    func snapshot() -> Data {
        lock.lock()
        defer { lock.unlock() }
        return buffer
    }
}

/// 子进程执行封装：并发读取 stdout/stderr 防止管道写满死锁，支持超时与超时杀进程。
public enum Shell {
    @discardableResult
    public static func run(
        _ executable: String,
        _ arguments: [String] = [],
        timeout: TimeInterval? = nil,
        environment: [String: String]? = nil
    ) -> CommandResult {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments

        if let environment {
            var env = ProcessInfo.processInfo.environment
            for (key, value) in environment {
                env[key] = value
            }
            process.environment = env
        }

        let outPipe = Pipe()
        let errPipe = Pipe()
        process.standardOutput = outPipe
        process.standardError = errPipe
        process.standardInput = FileHandle.nullDevice

        do {
            try process.run()
        } catch {
            return CommandResult(
                status: 127,
                stdout: "",
                stderr: "无法执行 \(executable): \(error.localizedDescription)",
                timedOut: false
            )
        }

        // 父进程不再需要写端，关掉后读端在子进程退出时会收到 EOF。
        try? outPipe.fileHandleForWriting.close()
        try? errPipe.fileHandleForWriting.close()

        let outAcc = DataAccumulator()
        let errAcc = DataAccumulator()
        let group = DispatchGroup()

        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = outPipe.fileHandleForReading.readDataToEndOfFile()
            outAcc.append(data)
            group.leave()
        }
        group.enter()
        DispatchQueue.global(qos: .userInitiated).async {
            let data = errPipe.fileHandleForReading.readDataToEndOfFile()
            errAcc.append(data)
            group.leave()
        }

        var timedOut = false
        if let timeout {
            let deadline = Date().addingTimeInterval(timeout)
            while process.isRunning && Date() < deadline {
                Thread.sleep(forTimeInterval: 0.05)
            }
            if process.isRunning {
                timedOut = true
                process.terminate()
                var waited: TimeInterval = 0
                while process.isRunning && waited < 1.0 {
                    Thread.sleep(forTimeInterval: 0.05)
                    waited += 0.05
                }
                if process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }

        process.waitUntilExit()
        // 有界等待：避免极少数情况下后代进程继承了写端导致读线程一直不返回。
        _ = group.wait(timeout: .now() + 2.0)

        return CommandResult(
            status: timedOut ? 124 : process.terminationStatus,
            stdout: String(decoding: outAcc.snapshot(), as: UTF8.self),
            stderr: String(decoding: errAcc.snapshot(), as: UTF8.self),
            timedOut: timedOut
        )
    }
}

/// 系统文件读写。写入采用「同目录临时文件 + rename」保证原子性，并设置权限与属主。
public enum SystemFiles {
    public struct WriteError: Error, CustomStringConvertible {
        public let message: String
        public var description: String { message }
    }

    public static func readString(at path: String) throws -> String {
        let data = try Data(contentsOf: URL(fileURLWithPath: path))
        return String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
    }

    /// 以 root 权限写受保护文件（调用方需已提权）。
    public static func write(
        _ data: Data,
        to path: String,
        mode: mode_t = 0o644,
        owner: uid_t? = nil,
        group: gid_t? = nil,
        createParentDirectory: Bool = false
    ) throws {
        let fileManager = FileManager.default
        let directory = (path as NSString).deletingLastPathComponent
        let baseName = (path as NSString).lastPathComponent

        if createParentDirectory {
            try? fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true)
        }

        let tmpPath = directory + "/." + baseName + ".mb.\(getpid()).tmp"
        unlink(tmpPath)

        let fd = open(tmpPath, O_WRONLY | O_CREAT | O_TRUNC, mode)
        guard fd >= 0 else {
            throw WriteError(message: "无法创建临时文件 \(tmpPath): \(String(cString: strerror(errno)))")
        }

        var writeFailed = false
        var writeErrno: Int32 = 0
        data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            guard let base = raw.baseAddress else { return }
            var offset = 0
            while offset < raw.count {
                let n = Darwin.write(fd, base.advanced(by: offset), raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    writeFailed = true
                    writeErrno = errno
                    break
                }
                offset += n
            }
        }
        close(fd)

        if writeFailed {
            unlink(tmpPath)
            throw WriteError(message: "写入 \(tmpPath) 失败: \(String(cString: strerror(writeErrno)))")
        }

        chmod(tmpPath, mode)
        if let owner {
            chown(tmpPath, owner, group ?? 0)
        }

        if rename(tmpPath, path) != 0 {
            let renameErrno = errno
            // 极端环境下 rename 可能被拦截或跨卷失败：退化为原地截断写入。
            let directFD = open(path, O_WRONLY | O_TRUNC)
            if directFD >= 0 {
                data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
                    if let base = raw.baseAddress, raw.count > 0 {
                        _ = Darwin.write(directFD, base, raw.count)
                    }
                }
                close(directFD)
                chmod(path, mode)
                if let owner {
                    chown(path, owner, group ?? 0)
                }
                unlink(tmpPath)
                return
            }
            unlink(tmpPath)
            throw WriteError(message: "无法写入 \(path): \(String(cString: strerror(renameErrno)))")
        }
    }
}
