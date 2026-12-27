import Foundation

/// 状态存储：记录改动前的原值（供 restore 精确还原）以及当前屏蔽模式。
///
/// 文件格式与原 Shell 版完全一致：每行 `key=value`，同一个 key 以第一次写入为准。
/// 额外增加的 `mode=` / `delay=` 键原 Shell 版会忽略，因此两个版本可安全混用。
public final class StateStore {
    public static let shared = StateStore()

    public let directory: URL
    private let fileManager = FileManager.default

    public init(directory: URL = URL(fileURLWithPath: MBConstants.stateDir)) {
        self.directory = directory
    }

    public var fileURL: URL {
        directory.appendingPathComponent("state")
    }

    /// 读取全部键值；重复键以首次出现的值为准。
    public func readAll() -> [String: String] {
        guard let text = try? String(contentsOf: fileURL, encoding: .utf8) else {
            return [:]
        }
        var result: [String: String] = [:]
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq])
            let value = String(line[line.index(after: eq)...])
            if result[key] == nil {
                result[key] = value
            }
        }
        return result
    }

    public func string(forKey key: String) -> String? {
        readAll()[key]
    }

    private func ensureFile() throws {
        try fileManager.createDirectory(at: directory, withIntermediateDirectories: true)
        if !fileManager.fileExists(atPath: fileURL.path) {
            fileManager.createFile(atPath: fileURL.path, contents: Data())
        }
    }

    /// 仅在 key 不存在时写入（等价于 Shell 版 state_save 的「同一 key 只记第一次」）。
    public func saveIfAbsent(key: String, value: String) throws {
        try ensureFile()
        if readAll()[key] != nil { return }
        let handle = try FileHandle(forWritingTo: fileURL)
        defer { try? handle.close() }
        try handle.seekToEnd()
        handle.write(Data("\(key)=\(value)\n".utf8))
    }

    /// 覆盖写入（用于 mode / delay 这类需要反映最新一次操作的键）。
    public func upsert(key: String, value: String) throws {
        try ensureFile()
        var lines = (try? String(contentsOf: fileURL, encoding: .utf8))?
            .components(separatedBy: "\n") ?? []
        if lines.last == "" {
            lines.removeLast()
        }
        lines.removeAll { $0.hasPrefix(key + "=") }
        lines.append("\(key)=\(value)")
        let text = lines.joined(separator: "\n") + "\n"
        try Data(text.utf8).write(to: fileURL, options: .atomic)
    }

    public func removeAll() {
        try? fileManager.removeItem(at: directory)
    }

    // MARK: - 语义化辅助

    public var mode: String? {
        string(forKey: "mode")
    }

    public var delay: Int? {
        string(forKey: "delay").flatMap(Int.init)
    }

    public func recordMode(_ mode: String, delay: Int? = nil) {
        try? upsert(key: "mode", value: mode)
        if let delay {
            try? upsert(key: "delay", value: String(delay))
        }
    }

    public func recordModeIfAbsent(_ mode: String, delay: Int? = nil) {
        if self.mode == nil {
            recordMode(mode, delay: delay)
        }
    }
}
