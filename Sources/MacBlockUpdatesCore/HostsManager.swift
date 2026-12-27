import Foundation

/// 屏蔽块相对 SwitchHosts 标记的位置。
public enum HostsBlockPosition: String, Sendable {
    case before
    case after
    case none
}

public enum HostsMode: Sendable {
    case apply
    case remove
}

/// `/etc/hosts` 屏蔽块的纯文本处理逻辑。
///
/// 这是原项目 `lib/hosts-filter.awk` 的逐行等价实现：
///   - 幂等删除旧块（含早期 mublock 的块与 v1 脚本遗留的裸条目/注释）
///   - apply 时把块插在 SwitchHosts 标记【之前】（标记之后的内容会被 SwitchHosts 刷新抹掉）
///   - 没有 SwitchHosts 标记则追加到末尾
///   - remove 时只删屏蔽痕迹，其它内容原样保留
public enum HostsManager {
    public static let domains: [String] = MBConstants.blockDomains

    private static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        // awk 不会为结尾换行多产生一条空记录
        if lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    private static func fields(of line: String) -> [String] {
        line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }

    public static func blockLines() -> [String] {
        var lines = [MBConstants.hostsBegin]
        lines.append(contentsOf: domains.map { "127.0.0.1\t\($0)" })
        lines.append(MBConstants.hostsEnd)
        return lines
    }

    public static func blockText() -> String {
        blockLines().joined(separator: "\n") + "\n"
    }

    /// 对 hosts 文本应用 apply/remove 逻辑，返回新文本。
    public static func render(_ original: String, mode: HostsMode) -> String {
        let targetDomains = Set(domains)
        var output: [String] = []
        var inBlock = false
        var inserted = false

        for line in splitLines(original) {
            if line.contains(MBConstants.hostsBegin) { inBlock = true; continue }
            if line.contains(MBConstants.hostsEnd) { inBlock = false; continue }
            if line.contains(MBConstants.legacyBlockBegin) { inBlock = true; continue }
            if line.contains(MBConstants.legacyBlockEnd) { inBlock = false; continue }
            if inBlock { continue }

            // v1 脚本残留的裸屏蔽条目：整行删除
            let fs = fields(of: line)
            if let first = fs.first, first == "127.0.0.1" || first == "0.0.0.0" {
                if fs.dropFirst().contains(where: { targetDomains.contains($0) }) {
                    continue
                }
            }
            // v1 脚本的注释行（仅以 # 开头的行）
            if line.hasPrefix("#") && line.contains(MBConstants.legacyHostsComment) {
                continue
            }

            if mode == .apply && !inserted && line.contains(MBConstants.switchHostsMarker) {
                output.append(contentsOf: blockLines())
                output.append("")
                inserted = true
            }
            output.append(line)
        }

        if mode == .apply && !inserted {
            output.append("")
            output.append(contentsOf: blockLines())
        }

        guard !output.isEmpty else { return "" }
        return output.joined(separator: "\n") + "\n"
    }

    public static func hasBlock(_ text: String) -> Bool {
        text.contains(MBConstants.hostsBegin)
    }

    /// hosts 中是否存在任何我们需要清理的痕迹（新块 / 旧块 / v1 裸条目 / v1 注释）。
    public static func hasAnyArtifacts(_ text: String) -> Bool {
        if hasBlock(text) || text.contains(MBConstants.legacyBlockBegin) {
            return true
        }
        if splitLines(text).contains(where: { $0.hasPrefix("#") && $0.contains(MBConstants.legacyHostsComment) }) {
            return true
        }
        let targets = Set(domains)
        return splitLines(text).contains { line in
            let fs = fields(of: line)
            guard let first = fs.first, first == "127.0.0.1" || first == "0.0.0.0" else { return false }
            return fs.dropFirst().contains { targets.contains($0) }
        }
    }

    /// 判断屏蔽块是否位于 SwitchHosts 标记之前。
    public static func blockPosition(_ text: String) -> HostsBlockPosition {
        guard hasBlock(text) else { return .none }
        let lines = splitLines(text)
        guard let blockIndex = lines.firstIndex(where: { $0.contains(MBConstants.hostsBegin) }) else {
            return .none
        }
        guard let markerIndex = lines.firstIndex(where: { $0.contains(MBConstants.switchHostsMarker) }) else {
            return .before
        }
        return blockIndex < markerIndex ? .before : .after
    }

    // MARK: - 恢复默认 hosts

    /// macOS 默认的 `/etc/hosts` 内容（仅 localhost / broadcasthost / ::1）。
    public static let defaultHostsContent: String = [
        "##",
        "# Host Database",
        "#",
        "# localhost is used to configure the loopback interface",
        "# when the system is booting.  Do not change this entry.",
        "##",
        "127.0.0.1\tlocalhost",
        "255.255.255.255\tbroadcasthost",
        "::1             localhost"
    ].joined(separator: "\n") + "\n"

    public static func isDefaultHosts(_ text: String) -> Bool {
        text == defaultHostsContent
    }

    // MARK: - 真实 /etc/hosts 读写

    public static func readHosts(at path: String = MBConstants.hostsFile) throws -> String {
        try SystemFiles.readString(at: path)
    }

    public static func writeHosts(_ content: String, to path: String = MBConstants.hostsFile) throws {
        try SystemFiles.write(Data(content.utf8), to: path, mode: 0o644, owner: 0, group: 0)
    }
}
