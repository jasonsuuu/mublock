import Foundation
import Testing
@testable import MacBlockUpdatesCore

@Suite("Adobe 遥测屏蔽")
struct AdobeBlocklistTests {

    private let marker = "# --- SWITCHHOSTS_CONTENT_START ---"

    private func adobeRecordLines(_ text: String) -> [String] {
        var result: [String] = []
        var inBlock = false
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            let s = String(line)
            if s.contains(AdobeBlocklist.blockBegin) { inBlock = true; continue }
            if s.contains(AdobeBlocklist.blockEnd) { inBlock = false; continue }
            if inBlock, !s.trimmingCharacters(in: .whitespaces).isEmpty {
                result.append(s)
            }
        }
        return result
    }

    // MARK: - 解析

    @Test func parseHandlesPrefixesCommentsDedupeAndInvalidTokens() {
        let list = """
        # 注释：最后更新 2025-11-11
        BOM-HEADER
        0.0.0.0 a.adobestats.io
        127.0.0.1 paddle.com   # 行内注释
        b.adobestats.io
        0.0.0.0 199.7.52.190:80
        0.0.0.0 A.adobestats.io

        0.0.0.0 192.150.14.69
        """
        // 去掉首行模拟 BOM 前缀的情况
        let normalized = list.replacingOccurrences(of: "BOM-HEADER\n", with: "\u{FEFF}0.0.0.0 bom.adobe.com\n")
        let domains = AdobeBlocklist.parseDomains(normalized)

        #expect(domains == ["bom.adobe.com", "a.adobestats.io", "paddle.com", "b.adobestats.io", "192.150.14.69"])
        #expect(!domains.contains("199.7.52.190:80"))
    }

    @Test func parseSkipsBareAddressesAndEmptyInput() {
        #expect(AdobeBlocklist.parseDomains("").isEmpty)
        #expect(AdobeBlocklist.parseDomains("# only comment\n\n").isEmpty)
        #expect(AdobeBlocklist.parseDomains("0.0.0.0\n127.0.0.1\n::\n::1\n").isEmpty)
    }

    // MARK: - 应用

    @Test func applyAppendsManagedBlockAtEnd() {
        let base = "127.0.0.1 localhost\n"
        let result = AdobeBlocklist.apply(base, domains: ["a.example.com", "b.example.com"])

        #expect(result.changed)
        #expect(result.added == ["a.example.com", "b.example.com"])
        #expect(result.alreadyPresent == 0)
        #expect(adobeRecordLines(result.text) == ["0.0.0.0 a.example.com", "0.0.0.0 b.example.com"])
        #expect(result.text.hasPrefix("127.0.0.1 localhost\n"))
        #expect(result.text.contains(AdobeBlocklist.blockBegin))
        #expect(result.text.contains(AdobeBlocklist.blockEnd))
    }

    @Test func applyInsertsBeforeSwitchHostsMarker() {
        let base = "127.0.0.1 localhost\n\(marker)\n# user content\n"
        let result = AdobeBlocklist.apply(base, domains: ["a.example.com"])

        let beginRange = result.text.range(of: AdobeBlocklist.blockBegin)
        let markerRange = result.text.range(of: marker)
        #expect(beginRange != nil)
        #expect(markerRange != nil)
        if let beginRange, let markerRange {
            #expect(beginRange.lowerBound < markerRange.lowerBound)
        }
        #expect(result.text.contains("# user content"))
    }

    @Test func applySkipsDomainsAlreadyPresentInHosts() {
        let base = """
        127.0.0.1 localhost
        0.0.0.0 existing.example.com
        :: ipv6.example.com
        ::1 localhost
        127.0.0.1\tupdate.apple.com
        """
        let result = AdobeBlocklist.apply(
            base,
            domains: ["existing.example.com", "ipv6.example.com", "update.apple.com", "new.example.com"]
        )

        #expect(result.added == ["new.example.com"])
        #expect(result.alreadyPresent == 3)
        #expect(result.total == 4)
        #expect(adobeRecordLines(result.text) == ["0.0.0.0 new.example.com"])
        #expect(result.text.contains("0.0.0.0 existing.example.com"))
        #expect(result.text.contains(":: ipv6.example.com"))
    }

    @Test func applyIsIdempotent() {
        let base = "127.0.0.1 localhost\n"
        let domains = ["a.example.com", "b.example.com"]
        let once = AdobeBlocklist.apply(base, domains: domains)
        let twice = AdobeBlocklist.apply(once.text, domains: domains)

        #expect(once.text == twice.text)
        #expect(twice.changed)
        #expect(twice.added == domains)
        #expect(twice.previousManaged == 2)
        #expect(adobeRecordLines(twice.text).count == 2)
        #expect(once.text.components(separatedBy: AdobeBlocklist.blockBegin).count - 1 == 1)
    }

    @Test func reapplyRefreshesManagedBlock() {
        let base = "127.0.0.1 localhost\n"
        let first = AdobeBlocklist.apply(base, domains: ["old.example.com", "keep.example.com"])
        let second = AdobeBlocklist.apply(first.text, domains: ["keep.example.com", "new.example.com"])

        #expect(second.previousManaged == 2)
        #expect(second.added == ["keep.example.com", "new.example.com"])
        #expect(second.alreadyPresent == 0)
        #expect(adobeRecordLines(second.text) == ["0.0.0.0 keep.example.com", "0.0.0.0 new.example.com"])
        #expect(!second.text.contains("old.example.com"))
    }

    @Test func applyNoOpWhenAllDomainsAlreadyPresent() {
        let base = "127.0.0.1 localhost\n0.0.0.0 a.example.com\n"
        let result = AdobeBlocklist.apply(base, domains: ["a.example.com"])

        #expect(!result.changed)
        #expect(result.added.isEmpty)
        #expect(result.text == base)
        #expect(!result.text.contains(AdobeBlocklist.blockBegin))
    }

    @Test func applyDropsRedundantManagedBlockWhenBaseAlreadyCoversDomains() {
        let first = AdobeBlocklist.apply("127.0.0.1 localhost\n", domains: ["a.example.com"])
        // 其它工具后来也写入了同一个域名
        let base = "127.0.0.1 localhost\n0.0.0.0 a.example.com\n" + first.text
        let result = AdobeBlocklist.apply(base, domains: ["a.example.com"])

        #expect(result.previousManaged == 1)
        #expect(result.added.isEmpty)
        #expect(result.alreadyPresent == 1)
        #expect(!result.text.contains(AdobeBlocklist.blockBegin))
        #expect(result.text.contains("0.0.0.0 a.example.com"))
    }

    // MARK: - 移除

    @Test func removeDropsOnlyManagedBlock() {
        let base = "127.0.0.1 localhost\n0.0.0.0 raw.example.com\n\(marker)\n"
        let applied = AdobeBlocklist.apply(base, domains: ["managed.example.com"])
        let removed = AdobeBlocklist.remove(applied.text)

        #expect(removed.removed == 1)
        #expect(!removed.text.contains(AdobeBlocklist.blockBegin))
        #expect(!removed.text.contains("managed.example.com"))
        #expect(removed.text.contains("0.0.0.0 raw.example.com"))
        #expect(removed.text.contains(marker))
        #expect(removed.text.hasPrefix("127.0.0.1 localhost\n"))
    }

    @Test func removeNoOpWhenNoManagedBlock() {
        let original = "127.0.0.1 localhost\n0.0.0.0 raw.example.com\n"
        let result = AdobeBlocklist.remove(original)
        #expect(result.removed == 0)
        #expect(result.text == original)
    }

    // MARK: - 与系统更新屏蔽块互不影响

    @Test func coexistsWithUpdateBlock() {
        let base = "127.0.0.1 localhost\n"
        let withUpdate = HostsManager.render(base, mode: .apply)
        let withAdobe = AdobeBlocklist.apply(withUpdate, domains: ["a.example.com"]).text

        #expect(HostsManager.hasBlock(withAdobe))
        #expect(HostsManager.blockPosition(withAdobe) == .before)
        #expect(adobeRecordLines(withAdobe) == ["0.0.0.0 a.example.com"])

        // 移除更新屏蔽块时不得动到 Adobe 托管块
        let afterRemoveUpdate = HostsManager.render(withAdobe, mode: .remove)
        #expect(!HostsManager.hasBlock(afterRemoveUpdate))
        #expect(afterRemoveUpdate.contains("0.0.0.0 a.example.com"))
        #expect(afterRemoveUpdate.contains(AdobeBlocklist.blockBegin))

        // 移除 Adobe 块时不得动到更新屏蔽块
        let afterRemoveAdobe = AdobeBlocklist.remove(withAdobe).text
        #expect(HostsManager.hasBlock(afterRemoveAdobe))
        #expect(!afterRemoveAdobe.contains("a.example.com"))
    }

    @Test func adobeOnlyEntriesAreNotTreatedAsUpdateArtifacts() {
        let base = "127.0.0.1 localhost\n"
        let applied = AdobeBlocklist.apply(base, domains: ["a.example.com"]).text
        #expect(!HostsManager.hasAnyArtifacts(applied))
        #expect(HostsManager.blockPosition(applied) == .none)
    }

    // MARK: - 统计

    @Test func statusCountsOnlyManagedBlock() {
        let base = "127.0.0.1 localhost\n0.0.0.0 raw.example.com\n"
        let applied = AdobeBlocklist.apply(base, domains: ["a.example.com", "b.example.com"]).text
        let status = AdobeBlocklist.status(in: applied)
        #expect(status.managedEntries == 2)
        #expect(status.hasManagedBlock)
        #expect(AdobeBlocklist.status(in: base).managedEntries == 0)
    }

    @Test func coverageCountsExistingHostsEntries() {
        let hosts = """
        127.0.0.1 localhost
        0.0.0.0 a.example.com
        :: b.example.com
        127.0.0.1\tc.example.com
        # 0.0.0.0 comment.example.com
        """
        let coverage = AdobeBlocklist.coverage(
            in: hosts,
            domains: ["a.example.com", "b.example.com", "c.example.com", "comment.example.com", "missing.example.com"]
        )
        #expect(coverage == 3)
    }

    // MARK: - 缓存与下载

    @Test func cacheRoundTrip() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mublock-adobe-test-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let path = dir.appendingPathComponent("domains.txt").path
        let updated = Date(timeIntervalSince1970: 1_764_000_000)

        try AdobeBlocklist.saveCache(domains: ["a.example.com", "b.example.com"], url: "https://example.com/list.txt", updated: updated, to: path)
        let cache = AdobeBlocklist.loadCache(from: path)

        #expect(cache?.domains == ["a.example.com", "b.example.com"])
        #expect(cache?.url == "https://example.com/list.txt")
        #expect(cache?.updated == updated)

        AdobeBlocklist.removeCache(at: path)
        #expect(AdobeBlocklist.loadCache(from: path) == nil)
    }

    @Test func loadCacheReturnsNilForMissingFile() {
        #expect(AdobeBlocklist.loadCache(from: "/tmp/mublock-adobe-missing-\(UUID().uuidString).txt") == nil)
    }

    @Test func fetchRejectsInvalidURL() {
        #expect(throws: AdobeBlocklist.FetchError.self) {
            _ = try AdobeBlocklist.fetchListText(urlString: "file:///etc/hosts")
        }
        #expect(throws: AdobeBlocklist.FetchError.self) {
            _ = try AdobeBlocklist.fetchListText(urlString: "not a url")
        }
    }

    // MARK: - 恢复正常

    @Test func restoreUnblocksManagedOtherBlocksAndManualEntries() {
        let hosts = """
        127.0.0.1 localhost

        # >>> MacDomainBlock begin | 2026-12-23 10:44 | MacWk.cn | ipv6=1
        0.0.0.0 a.adobestats.io
        :: a.adobestats.io
        0.0.0.0 keep.example.com
        :: keep.example.com
        # <<< MacDomainBlock end

        # >>> MacDomainBlock pad begin
        0.0.0.0 b.adobestats.io
        :: b.adobestats.io
        # <<< MacDomainBlock pad end

        # >>> MacDomainBlock sysupd begin
        :: swscan.apple.com
        # <<< MacDomainBlock sysupd end

        # >>> mublock adobe block >>>
        0.0.0.0 c.adobestats.io
        # <<< mublock adobe block <<<

        127.0.0.1\td.adobestats.io
        0.0.0.0 e.adobestats.io keep2.example.com # note
        """
        let domains = ["a.adobestats.io", "b.adobestats.io", "c.adobestats.io", "d.adobestats.io", "e.adobestats.io"]
        let result = AdobeBlocklist.restore(hosts + "\n", domains: domains)
        let text = result.text

        #expect(result.changed)
        #expect(result.unblockedDomains == 5)
        #expect(result.removedManagedLines == 1)
        #expect(result.removedOtherLines == 6) // a×2、b×2、d×1、e（裁剪后保留）1
        #expect(result.cleanedEmptyBlocks == 1)

        for gone in domains {
            #expect(!text.contains(gone))
        }
        #expect(!text.contains("mublock adobe block"))
        #expect(!text.contains("MacDomainBlock pad"))
        #expect(text.contains("0.0.0.0 keep.example.com"))
        #expect(text.contains(":: keep.example.com"))
        #expect(text.contains(":: swscan.apple.com"))
        #expect(text.contains("# >>> MacDomainBlock sysupd begin"))
        #expect(text.contains("# >>> MacDomainBlock begin"))
        #expect(text.contains("0.0.0.0 keep2.example.com # note"))
        #expect(text.hasSuffix("\n"))
    }

    @Test func restoreLeavesNonBlockingMappingsAndUnrelatedEntries() {
        let hosts = """
        127.0.0.1 localhost
        1.2.3.4 cdn.adobestats.io
        0.0.0.0 other.example.com
        # 0.0.0.0 comment.adobestats.io
        """
        let result = AdobeBlocklist.restore(hosts, domains: ["cdn.adobestats.io", "comment.adobestats.io"])
        #expect(!result.changed)
        #expect(result.unblockedDomains == 0)
        #expect(result.text == hosts)
        #expect(AdobeBlocklist.blockedDomains(in: hosts, domains: ["cdn.adobestats.io", "comment.adobestats.io", "other.example.com"]) == 1)
    }

    @Test func restoreWithoutDomainsOnlyRemovesManagedBlock() {
        let hosts = """
        127.0.0.1 localhost
        # >>> MacDomainBlock begin
        0.0.0.0 a.adobestats.io
        # <<< MacDomainBlock end

        # >>> mublock adobe block >>>
        0.0.0.0 b.adobestats.io
        # <<< mublock adobe block <<<
        """
        let result = AdobeBlocklist.restore(hosts, domains: [])
        #expect(result.removedManagedLines == 1)
        #expect(result.removedOtherLines == 0)
        #expect(result.cleanedEmptyBlocks == 0)
        #expect(result.unblockedDomains == 1)
        #expect(!result.text.contains("mublock adobe block"))
        #expect(result.text.contains("0.0.0.0 a.adobestats.io"))
        #expect(result.text.contains("# >>> MacDomainBlock begin"))
        #expect(result.text.contains("# <<< MacDomainBlock end"))
    }

    @Test func blockedDomainsCountsAcrossWriters() {
        let hosts = """
        127.0.0.1 localhost
        # >>> MacDomainBlock begin
        0.0.0.0 a.adobestats.io
        :: a.adobestats.io
        0.0.0.0 keep.example.com
        # <<< MacDomainBlock end
        # >>> mublock adobe block >>>
        0.0.0.0 b.adobestats.io
        # <<< mublock adobe block <<<
        127.0.0.1\tc.adobestats.io
        1.2.3.4 real.adobestats.io
        # 0.0.0.0 commented.adobestats.io
        """
        let all = ["a.adobestats.io", "b.adobestats.io", "c.adobestats.io", "real.adobestats.io", "commented.adobestats.io", "keep.example.com"]
        #expect(AdobeBlocklist.blockedDomains(in: hosts, domains: all) == 4)
        #expect(AdobeBlocklist.blockedDomains(in: hosts, domains: []) == 0)
        #expect(AdobeBlocklist.blockedDomains(in: "127.0.0.1 localhost\n", domains: all) == 0)
    }

    @Test func restoreIsIdempotent() {
        let hosts = "127.0.0.1 localhost\n# >>> mublock adobe block >>>\n0.0.0.0 a.adobestats.io\n# <<< mublock adobe block <<<\n"
        let once = AdobeBlocklist.restore(hosts, domains: ["a.adobestats.io"])
        let twice = AdobeBlocklist.restore(once.text, domains: ["a.adobestats.io"])
        #expect(!twice.changed)
        #expect(twice.text == once.text)
        #expect(AdobeBlocklist.blockedDomains(in: once.text, domains: ["a.adobestats.io"]) == 0)
    }
}
