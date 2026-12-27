import Foundation

/// Adobe 遥测屏蔽：把 MacWk 列表中的域名以 `0.0.0.0 <domain>` 写入 hosts。
///
/// 来源脚本的核心语义：
///   - 跳过空行与注释行，支持 `0.0.0.0 domain`、`127.0.0.1 domain` 以及裸域名格式
///   - 已在 hosts 中出现的域名不重复写入
///   - 仅追加缺失项，不破坏其它条目
///
/// 本实现额外提供：
///   - 把 mublock 新增的条目包进独立托管块（`# >>> mublock adobe block >>>`），
///     便于幂等更新、准确移除，并与 macOS 更新屏蔽块互不影响
///   - 存在 SwitchHosts 标记时插入到标记之前，避免被刷新抹掉
///   - 下载成功后缓存域名列表，用于只读状态/覆盖统计
public enum AdobeBlocklist {
    public static let defaultListURL = "https://macwk.cn/list.txt"

    public static let blockBegin = "# >>> mublock adobe block >>>"
    public static let blockEnd = "# <<< mublock adobe block <<<"

    public static let cacheDirectory = "/var/db/mublock-adobe"
    public static let cacheFile = cacheDirectory + "/domains.txt"

    // MARK: - 数据结构

    public struct ApplyResult: Sendable {
        /// 应用后的完整 hosts 文本。
        public let text: String
        /// 列表中去重后的有效域名总数。
        public let total: Int
        /// 本次写入托管块的新增域名（按列表顺序）。
        public let added: [String]
        /// 已存在于 hosts（托管块之外）而被跳过的数量。
        public let alreadyPresent: Int
        /// 应用前托管块中的条目数。
        public let previousManaged: Int

        public var changed: Bool { !added.isEmpty || previousManaged > 0 }
    }

    public struct RemoveResult: Sendable {
        public let text: String
        /// 移除的托管块记录条数（仅统计 0.0.0.0 记录）。
        public let removed: Int
    }

    public struct HostsStatus: Sendable, Equatable {
        public let managedEntries: Int

        public var hasManagedBlock: Bool { managedEntries > 0 }
    }

    public struct Cache: Sendable, Equatable {
        public let domains: [String]
        public let url: String?
        public let updated: Date?
    }

    public enum FetchError: Error, LocalizedError {
        case invalidURL(String)
        case network(String)
        case badStatus(Int)
        case emptyBody
        case timedOut

        public var errorDescription: String? {
            switch self {
            case .invalidURL(let value): return "无效的列表地址：\(value)"
            case .network(let message): return "网络请求失败：\(message)"
            case .badStatus(let code): return "服务器返回 HTTP \(code)"
            case .emptyBody: return "下载到的列表为空"
            case .timedOut: return "下载超时"
            }
        }
    }

    // MARK: - 解析

    private static let ipv4Pattern = try? NSRegularExpression(pattern: #"^\d{1,3}(\.\d{1,3}){3}$"#)
    private static let domainPattern = try? NSRegularExpression(pattern: #"^[A-Za-z0-9]([A-Za-z0-9._-]*[A-Za-z0-9])?$"#)

    private static func isIPLike(_ token: String) -> Bool {
        // 0.0.0.0 / 127.0.0.1 / ::1 / :: 等 hosts 首列地址
        if token.contains(":") { return true }
        let range = NSRange(token.startIndex..<token.endIndex, in: token)
        return ipv4Pattern?.firstMatch(in: token, range: range) != nil
    }

    private static func isValidDomain(_ token: String) -> Bool {
        guard !token.isEmpty, token.count <= 253, token.contains(".") else { return false }
        let range = NSRange(token.startIndex..<token.endIndex, in: token)
        return domainPattern?.firstMatch(in: token, range: range) != nil
    }

    /// 从列表文本提取去重后的域名（保持顺序）。
    public static func parseDomains(_ text: String) -> [String] {
        var result: [String] = []
        var seen = Set<String>()

        for rawLine in text.split(whereSeparator: \.isNewline) {
            var line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.hasPrefix("\u{FEFF}") {
                line.removeFirst()
                line = line.trimmingCharacters(in: .whitespaces)
            }
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            // 行内注释
            if let hash = line.firstIndex(of: "#") {
                line = String(line[..<hash]).trimmingCharacters(in: .whitespaces)
            }
            guard !line.isEmpty else { continue }

            let fields = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard let first = fields.first else { continue }

            let candidate: String
            if fields.count >= 2 && isIPLike(first) {
                candidate = fields[1]
            } else {
                // 单列地址（0.0.0.0 / 127.0.0.1 / ::）不是域名
                if fields.count < 2 && isIPLike(first) { continue }
                candidate = first
            }

            let normalized = candidate.lowercased()
            guard isValidDomain(normalized) else { continue }
            if seen.insert(normalized).inserted {
                result.append(normalized)
            }
        }
        return result
    }

    // MARK: - hosts 文本处理

    private static func splitLines(_ text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        var lines = text.components(separatedBy: "\n")
        if lines.last == "" {
            lines.removeLast()
        }
        return lines
    }

    private static func fields(of line: String) -> [String] {
        line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
    }

    /// 提取 hosts 文本中已经出现的域名集合（忽略注释行、去掉行内注释）。
    private static func hostDomains(in lines: [String]) -> Set<String> {
        var result = Set<String>()
        for raw in lines {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            if let hash = line.firstIndex(of: "#") {
                line = String(line[..<hash]).trimmingCharacters(in: .whitespaces)
            }
            let fs = fields(of: line)
            guard !fs.isEmpty else { continue }
            if fs.count >= 2 && isIPLike(fs[0]) {
                for value in fs.dropFirst() {
                    result.insert(value.lowercased())
                }
            } else {
                result.insert(fs[0].lowercased())
            }
        }
        return result
    }

    /// 统计 hosts 中已存在（不区分是否由 mublock 写入）的域名数量。
    public static func coverage(in hostsText: String, domains: [String]) -> Int {
        let present = hostDomains(in: splitLines(hostsText))
        var count = 0
        for domain in domains where present.contains(domain.lowercased()) {
            count += 1
        }
        return count
    }

    private static func blockLines(for domains: [String]) -> [String] {
        var lines = [blockBegin]
        lines.append(contentsOf: domains.map { "0.0.0.0 \($0)" })
        lines.append(blockEnd)
        return lines
    }

    /// 应用列表：先移除旧托管块，再把 hosts 中尚不存在的域名写入新托管块。
    public static func apply(_ original: String, domains: [String]) -> ApplyResult {
        // 规范化输入（去重、小写、过滤非法项）
        var normalized: [String] = []
        var seen = Set<String>()
        for raw in domains {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard isValidDomain(value), seen.insert(value).inserted else { continue }
            normalized.append(value)
        }

        let originalLines = splitLines(original)
        var base: [String] = []
        var previousManaged = 0
        var inBlock = false

        for line in originalLines {
            if line.contains(blockBegin) {
                inBlock = true
                continue
            }
            if line.contains(blockEnd) {
                inBlock = false
                continue
            }
            if inBlock {
                previousManaged += 1
                continue
            }
            base.append(line)
        }

        let present = hostDomains(in: base)
        var added: [String] = []
        var alreadyPresent = 0
        for domain in normalized {
            if present.contains(domain) {
                alreadyPresent += 1
            } else {
                added.append(domain)
            }
        }

        if added.isEmpty && previousManaged == 0 {
            return ApplyResult(
                text: original,
                total: normalized.count,
                added: [],
                alreadyPresent: alreadyPresent,
                previousManaged: 0
            )
        }

        var output = base
        if !added.isEmpty {
            let block = blockLines(for: added)
            if let markerIndex = output.firstIndex(where: { $0.contains(MBConstants.switchHostsMarker) }) {
                output.insert(contentsOf: block + [""], at: markerIndex)
            } else {
                if let last = output.last, !last.trimmingCharacters(in: .whitespaces).isEmpty {
                    output.append("")
                }
                output.append(contentsOf: block)
            }
        }

        let text: String
        if output.isEmpty {
            text = ""
        } else {
            text = output.joined(separator: "\n") + "\n"
        }

        return ApplyResult(
            text: text,
            total: normalized.count,
            added: added,
            alreadyPresent: alreadyPresent,
            previousManaged: previousManaged
        )
    }

    /// 移除 mublock 写入的 Adobe 托管块（其它工具或手工添加的条目原样保留）。
    public static func remove(_ original: String) -> RemoveResult {
        let originalLines = splitLines(original)
        var output: [String] = []
        var removed = 0
        var inBlock = false
        var sawBlock = false

        for line in originalLines {
            if line.contains(blockBegin) {
                inBlock = true
                sawBlock = true
                continue
            }
            if line.contains(blockEnd) {
                inBlock = false
                continue
            }
            if inBlock {
                let fs = fields(of: line)
                if fs.count >= 2 && (fs[0] == "0.0.0.0" || fs[0] == "::") {
                    removed += 1
                }
                continue
            }
            output.append(line)
        }

        guard sawBlock else {
            return RemoveResult(text: original, removed: 0)
        }

        let text: String
        if output.isEmpty {
            text = ""
        } else {
            text = output.joined(separator: "\n") + "\n"
        }
        return RemoveResult(text: text, removed: removed)
    }

    /// 读取 hosts 中 mublock 托管的 Adobe 块状态。
    public static func status(in hostsText: String) -> HostsStatus {
        var inBlock = false
        var entries = 0
        for line in splitLines(hostsText) {
            if line.contains(blockBegin) {
                inBlock = true
                continue
            }
            if line.contains(blockEnd) {
                inBlock = false
                continue
            }
            if inBlock {
                let fs = fields(of: line)
                if fs.count >= 2 && (fs[0] == "0.0.0.0" || fs[0] == "::") {
                    entries += 1
                }
            }
        }
        return HostsStatus(managedEntries: entries)
    }

    /// 统计 hosts 中被拦截（映射到未指定 / 回环地址）的 Adobe 域名数量（去重，覆盖托管块与其它工具条目）。
    public static func blockedDomains(in hostsText: String, domains: [String]) -> Int {
        let targets = targetSet(from: domains)
        guard !targets.isEmpty else { return 0 }
        var found = Set<String>()
        for raw in splitLines(hostsText) {
            var line = raw.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, !line.hasPrefix("#") else { continue }
            if let hash = line.firstIndex(of: "#") {
                line = String(line[..<hash]).trimmingCharacters(in: .whitespaces)
            }
            let fs = fields(of: line)
            guard fs.count >= 2, isBlockingAddress(fs[0]) else { continue }
            for name in fs.dropFirst() {
                let value = name.lowercased()
                if targets.contains(value) { found.insert(value) }
            }
        }
        return found.count
    }

    private static func targetSet(from domains: [String]) -> Set<String> {
        var targets = Set<String>()
        for raw in domains {
            let value = raw.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            if isValidDomain(value) { targets.insert(value) }
        }
        return targets
    }

    /// 地址列是否为拦截用途（未指定地址或回环地址）。
    private static func isBlockingAddress(_ token: String) -> Bool {
        let value = token.lowercased()
        if value == "0.0.0.0" || value == "::" || value == "::0" || value == "::1" { return true }
        if value.hasPrefix("127.") && !value.contains(":") { return true }
        if value == "0:0:0:0:0:0:0:0" || value == "0:0:0:0:0:0:0:1" { return true }
        return false
    }

    /// 其它工具常用的屏蔽块起止标记（`# >>> ...` / `# <<< ...`）。
    private static func isGenericBlockBegin(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("# >>>")
    }

    private static func isGenericBlockEnd(_ line: String) -> Bool {
        line.trimmingCharacters(in: .whitespaces).hasPrefix("# <<<")
    }

    private static func isBlankOrComment(_ line: String) -> Bool {
        let t = line.trimmingCharacters(in: .whitespaces)
        return t.isEmpty || t.hasPrefix("#")
    }

    private enum LineFilterOutcome {
        case unchanged
        case removed([String])
        /// 一行还映射了其它（非 Adobe）域名：保留该行，仅移除命中的域名字段。
        case trimmed(String, [String])
    }

    private static func filterAdobeTargets(from line: String, targets: Set<String>) -> LineFilterOutcome {
        guard !targets.isEmpty else { return .unchanged }
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("#") else { return .unchanged }

        var code = line
        var comment: String?
        if let hash = code.firstIndex(of: "#") {
            let head = code[..<hash].trimmingCharacters(in: .whitespaces)
            if head.isEmpty { return .unchanged }
            comment = String(code[hash...])
            code = String(code[..<hash])
        }

        let tokens = fields(of: code)
        guard tokens.count >= 2, isBlockingAddress(tokens[0]) else { return .unchanged }
        let names = Array(tokens.dropFirst())
        let matched = names.filter { targets.contains($0.lowercased()) }
        guard !matched.isEmpty else { return .unchanged }
        let remaining = names.filter { !targets.contains($0.lowercased()) }
        let uniqueMatched = Array(Set(matched.map { $0.lowercased() })).sorted()

        if remaining.isEmpty {
            return .removed(uniqueMatched)
        }
        var rebuilt = ([tokens[0]] + remaining).joined(separator: " ")
        if let comment {
            rebuilt += " " + comment.trimmingCharacters(in: .whitespaces)
        }
        return .trimmed(rebuilt, uniqueMatched)
    }

    // MARK: - 恢复正常（解除全部 Adobe 拦截）

    public struct RestoreResult: Sendable {
        public let text: String
        /// 被解除拦截的 Adobe 域名数量（去重）。
        public let unblockedDomains: Int
        /// 从 mublock Adobe 托管块中移除的行数。
        public let removedManagedLines: Int
        /// 从其它位置（其它工具屏蔽块、手工条目、混合行裁剪）移除或改写的行数。
        public let removedOtherLines: Int
        /// 因内容全部被移除而清理掉的空屏蔽块标记对数。
        public let cleanedEmptyBlocks: Int

        public var removedLines: Int { removedManagedLines + removedOtherLines }
        public var changed: Bool {
            removedManagedLines > 0 || removedOtherLines > 0 || cleanedEmptyBlocks > 0
        }
    }

    /// 恢复正常：解除 hosts 中所有 Adobe 遥测域名的拦截（不区分由哪个工具写入）。
    ///
    /// - 整块移除 mublock 自己的 Adobe 托管块（含起止标记）
    /// - 移除其它工具屏蔽块 / 手工条目中映射到 `0.0.0.0` / `::` / `127.0.0.1` 等拦截地址的 Adobe 域名
    /// - 同一行还映射其它域名时只裁剪 Adobe 域名、保留其它域名与行内注释
    /// - 其它工具的屏蔽块若因此没有任何有效记录，连同起止标记一并清理
    /// - 不触碰非 Adobe 域名，也不影响 macOS 更新屏蔽块
    public static func restore(_ original: String, domains: [String]) -> RestoreResult {
        let targets = targetSet(from: domains)
        let originalLines = splitLines(original)

        // 第一步：剥离 mublock 自己的 Adobe 托管块
        var lines: [String] = []
        var inManaged = false
        var removedManagedLines = 0
        var unblocked = Set<String>()
        for line in originalLines {
            if line.contains(blockBegin) {
                inManaged = true
                continue
            }
            if line.contains(blockEnd) {
                inManaged = false
                continue
            }
            if inManaged {
                removedManagedLines += 1
                let fs = fields(of: line)
                if fs.count >= 2, isBlockingAddress(fs[0]) {
                    for name in fs.dropFirst() {
                        let value = name.lowercased()
                        if isValidDomain(value) { unblocked.insert(value) }
                    }
                }
                continue
            }
            lines.append(line)
        }

        // 第二步：处理其它位置的 Adobe 拦截记录，同时跟踪其它工具的屏蔽块
        struct Frame {
            let beginLine: String
            var keptLines: [String]
            var removedAny: Bool
        }
        var frames: [Frame] = []
        var output: [String] = []
        var removedOtherLines = 0
        var cleanedEmptyBlocks = 0

        func emit(_ produced: [String]) {
            if let last = frames.indices.last {
                frames[last].keptLines.append(contentsOf: produced)
            } else {
                output.append(contentsOf: produced)
            }
        }

        for line in lines {
            if isGenericBlockBegin(line) {
                frames.append(Frame(beginLine: line, keptLines: [], removedAny: false))
                continue
            }
            if isGenericBlockEnd(line) {
                if let frame = frames.popLast() {
                    if frame.removedAny && frame.keptLines.allSatisfy({ isBlankOrComment($0) }) {
                        cleanedEmptyBlocks += 1
                    } else {
                        emit([frame.beginLine] + frame.keptLines + [line])
                    }
                } else {
                    emit([line])
                }
                continue
            }

            switch filterAdobeTargets(from: line, targets: targets) {
            case .unchanged:
                emit([line])
            case .removed(let dropped):
                unblocked.formUnion(dropped)
                removedOtherLines += 1
                if !frames.isEmpty {
                    frames[frames.count - 1].removedAny = true
                }
            case .trimmed(let kept, let dropped):
                unblocked.formUnion(dropped)
                removedOtherLines += 1
                if !frames.isEmpty {
                    frames[frames.count - 1].removedAny = true
                    frames[frames.count - 1].keptLines.append(kept)
                } else {
                    output.append(kept)
                }
            }
        }

        // 未闭合的块原样保留
        for frame in frames {
            output.append(frame.beginLine)
            output.append(contentsOf: frame.keptLines)
        }

        let changed = removedManagedLines > 0 || removedOtherLines > 0 || cleanedEmptyBlocks > 0
        guard changed else {
            return RestoreResult(
                text: original,
                unblockedDomains: 0,
                removedManagedLines: 0,
                removedOtherLines: 0,
                cleanedEmptyBlocks: 0
            )
        }

        // 整理空行：连续空行最多保留 2 行，去掉尾部空行
        var cleaned: [String] = []
        var blankRun = 0
        for line in output {
            if line.trimmingCharacters(in: .whitespaces).isEmpty {
                blankRun += 1
                if blankRun > 2 { continue }
            } else {
                blankRun = 0
            }
            cleaned.append(line)
        }
        while let last = cleaned.last, last.trimmingCharacters(in: .whitespaces).isEmpty {
            cleaned.removeLast()
        }

        let text: String
        if cleaned.isEmpty {
            text = ""
        } else {
            let trailingNewline = original.hasSuffix("\n") || original.isEmpty
            text = cleaned.joined(separator: "\n") + (trailingNewline ? "\n" : "")
        }

        return RestoreResult(
            text: text,
            unblockedDomains: unblocked.count,
            removedManagedLines: removedManagedLines,
            removedOtherLines: removedOtherLines,
            cleanedEmptyBlocks: cleanedEmptyBlocks
        )
    }

    // MARK: - 下载

    /// 同步下载列表文本（命令行工具场景）。优先 URLSession，网络栈异常时回退系统 curl。
    public static func fetchListText(urlString: String, timeout: TimeInterval = 30) throws -> String {
        guard let url = URL(string: urlString), let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https" else {
            throw FetchError.invalidURL(urlString)
        }

        do {
            return try fetchWithURLSession(url: url, timeout: timeout)
        } catch {
            // 某些受限环境中 URLSession 的系统代理配置不可用，退化到 /usr/bin/curl。
            if let fallback = try? fetchWithCurl(urlString: urlString, timeout: timeout),
               !fallback.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                return fallback
            }
            throw error
        }
    }

    private static func fetchWithURLSession(url: URL, timeout: TimeInterval) throws -> String {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.timeoutIntervalForResource = timeout
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.waitsForConnectivity = false
        let session = URLSession(configuration: configuration)

        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("mublock/\(MBConstants.version) (macOS)", forHTTPHeaderField: "User-Agent")

        let semaphore = DispatchSemaphore(value: 0)
        var resultData: Data?
        var resultError: Error?
        var statusCode: Int?

        let task = session.dataTask(with: request) { data, response, error in
            resultData = data
            resultError = error
            statusCode = (response as? HTTPURLResponse)?.statusCode
            semaphore.signal()
        }
        task.resume()

        if semaphore.wait(timeout: .now() + timeout + 5) == .timedOut {
            task.cancel()
            session.invalidateAndCancel()
            throw FetchError.timedOut
        }
        session.finishTasksAndInvalidate()

        if let error = resultError {
            throw FetchError.network(error.localizedDescription)
        }
        if let statusCode, !(200...299).contains(statusCode) {
            throw FetchError.badStatus(statusCode)
        }
        guard let data = resultData, !data.isEmpty else {
            throw FetchError.emptyBody
        }
        return decodeListData(data)
    }

    private static func fetchWithCurl(urlString: String, timeout: TimeInterval) throws -> String {
        let result = Shell.run(
            "/usr/bin/curl",
            ["-fsSL", "--max-time", String(Int(timeout)), urlString],
            timeout: timeout + 5
        )
        if result.timedOut { throw FetchError.timedOut }
        guard result.succeeded else {
            let message = result.stderr.trimmingCharacters(in: .whitespacesAndNewlines)
            throw FetchError.network(message.isEmpty ? "curl 退出码 \(result.status)" : message)
        }
        guard !result.stdout.isEmpty else { throw FetchError.emptyBody }
        return result.stdout
    }

    /// UTF-8 优先，失败时按 GB18030 解码（部分镜像站列表为 GBK 编码）。
    private static func decodeListData(_ data: Data) -> String {
        if let text = String(data: data, encoding: .utf8) {
            return text
        }
        let gbEncoding = String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.GB_18030_2000.rawValue)))
        if let text = String(data: data, encoding: gbEncoding) {
            return text
        }
        return String(decoding: data, as: UTF8.self)
    }

    // MARK: - 列表缓存（用于只读统计）

    public static func saveCache(
        domains: [String],
        url: String,
        updated: Date = Date(),
        to path: String = AdobeBlocklist.cacheFile
    ) throws {
        let formatter = ISO8601DateFormatter()
        var lines = [
            "# mublock adobe list cache v1",
            "# url=\(url)",
            "# updated=\(formatter.string(from: updated))"
        ]
        lines.append(contentsOf: domains)
        let text = lines.joined(separator: "\n") + "\n"
        try SystemFiles.write(Data(text.utf8), to: path, mode: 0o644, createParentDirectory: true)
    }

    public static func loadCache(from path: String = AdobeBlocklist.cacheFile) -> Cache? {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else { return nil }
        var url: String?
        var updated: Date?
        var domains: [String] = []
        let formatter = ISO8601DateFormatter()

        for raw in text.split(whereSeparator: \.isNewline) {
            let line = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("#") {
                let content = line.dropFirst().trimmingCharacters(in: .whitespaces)
                if content.hasPrefix("url=") {
                    url = String(content.dropFirst(4))
                } else if content.hasPrefix("updated=") {
                    updated = formatter.date(from: String(content.dropFirst(8)))
                }
                continue
            }
            let value = line.lowercased()
            if isValidDomain(value) {
                domains.append(value)
            }
        }
        guard !domains.isEmpty else { return nil }
        return Cache(domains: domains, url: url, updated: updated)
    }

    public static func removeCache(at path: String = AdobeBlocklist.cacheFile) {
        try? FileManager.default.removeItem(atPath: path)
    }
}
