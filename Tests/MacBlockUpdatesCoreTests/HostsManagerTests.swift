import Testing
import Foundation
@testable import MacBlockUpdatesCore

private let beginMarker = MBConstants.hostsBegin
private let endMarker = MBConstants.hostsEnd
private let switchHostsMarker = MBConstants.switchHostsMarker

private func lines(_ text: String) -> [String] {
    text.components(separatedBy: "\n")
}

private func domainRecordLines(_ text: String) -> [String] {
    lines(text).filter { line in
        let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
        return parts.count == 2 && parts[0] == "127.0.0.1" && MBConstants.blockDomains.contains(parts[1])
    }
}

private func occurrences(of needle: String, in text: String) -> Int {
    lines(text).filter { $0.contains(needle) }.count
}

private func lineIndex(of needle: String, in text: String) -> Int? {
    lines(text).firstIndex { $0.contains(needle) }
}

@Suite("HostsManager")
struct HostsManagerTests {

    // A1：有 SwitchHosts 时块必须落在标记之前
    @Test func blockInsertedBeforeSwitchHostsMarker() {
        let fixture = """
        ##
        # Host Database
        127.0.0.1\tlocalhost

        # --- SWITCHHOSTS_CONTENT_START ---

        127.0.0.1 adobe.io
        """ + "\n"
        let out = HostsManager.render(fixture, mode: .apply)

        guard let blockIndex = lineIndex(of: beginMarker, in: out),
              let markerIndex = lineIndex(of: switchHostsMarker, in: out) else {
            Issue.record("屏蔽块或 SwitchHosts 标记缺失")
            return
        }
        #expect(blockIndex < markerIndex)
        #expect(domainRecordLines(out).count == 9)
        #expect(out.contains("127.0.0.1 adobe.io"))
        #expect(out.contains("127.0.0.1\tlocalhost"))
    }

    // A2：没有 SwitchHosts 时追加到末尾
    @Test func appendWithoutSwitchHosts() {
        let fixture = "##\n# Host Database\n127.0.0.1\tlocalhost\n"
        let out = HostsManager.render(fixture, mode: .apply)
        #expect(domainRecordLines(out).count == 9)
        #expect(out.contains("127.0.0.1\tlocalhost"))
        #expect(lineIndex(of: beginMarker, in: out) != nil)
        #expect(lineIndex(of: switchHostsMarker, in: out) == nil)
    }

    // A3：幂等性
    @Test func repeatedApplyIsIdempotent() {
        let fixture = "##\n# Host Database\n127.0.0.1\tlocalhost\n\n# --- SWITCHHOSTS_CONTENT_START ---\n\n127.0.0.1 adobe.io\n"
        var text = HostsManager.render(fixture, mode: .apply)
        for _ in 0..<5 {
            text = HostsManager.render(text, mode: .apply)
        }
        #expect(occurrences(of: beginMarker, in: text) == 1)
        #expect(occurrences(of: endMarker, in: text) == 1)
        #expect(domainRecordLines(text).count == 9)
    }

    // A4：迁移——早期 mublock 块被替换而非叠加
    @Test func legacyMublockBlockReplaced() {
        let fixture = """
        ##
        # Host Database
        127.0.0.1\tlocalhost

        \(MBConstants.legacyBlockBegin)
        127.0.0.1\tswscan.apple.com
        127.0.0.1\tmesu.apple.com
        \(MBConstants.legacyBlockEnd)

        # --- SWITCHHOSTS_CONTENT_START ---

        127.0.0.1 adobe.io
        """ + "\n"
        let out = HostsManager.render(fixture, mode: .apply)

        #expect(!out.contains("mublock hosts block"))
        #expect(domainRecordLines(out).count == 9)
        #expect(occurrences(of: beginMarker, in: out) == 1)
    }

    // A5：迁移——v1 脚本遗留的裸条目与注释被清掉
    @Test func legacyBareEntriesRemoved() {
        let fixture = """
        ##
        # Host Database
        127.0.0.1\tlocalhost

        # 屏蔽macOS系统更新服务器
        127.0.0.1 swscan.apple.com
        127.0.0.1 swdist.apple.com
        127.0.0.1 gdmf.apple.com
        127.0.0.1 mesu.apple.com
        127.0.0.1 xp.apple.com
        127.0.0.1 swdownload.apple.com
        127.0.0.1 swcdn.apple.com
        127.0.0.1 updates-http.cdn-apple.com
        127.0.0.1 updates.cdn-apple.com

        # --- SWITCHHOSTS_CONTENT_START ---

        127.0.0.1 adobe.io
        """ + "\n"
        let out = HostsManager.render(fixture, mode: .apply)

        #expect(domainRecordLines(out).count == 9)
        #expect(!out.contains("# 屏蔽macOS系统更新服务器"))
        #expect(out.contains("127.0.0.1 adobe.io"))
    }

    // A6：不误伤其它 127.0.0.1 / 0.0.0.0 条目
    @Test func unrelatedEntriesPreserved() {
        let fixture = """
        ##
        # Host Database
        127.0.0.1\tlocalhost
        127.0.0.1 myapp.local
        127.0.0.1 some-other-service.com
        0.0.0.0 ads.example.net

        # --- SWITCHHOSTS_CONTENT_START ---
        """ + "\n"
        let out = HostsManager.render(fixture, mode: .apply)

        #expect(out.contains("127.0.0.1 myapp.local"))
        #expect(out.contains("127.0.0.1 some-other-service.com"))
        #expect(out.contains("0.0.0.0 ads.example.net"))
        #expect(domainRecordLines(out).count == 9)
    }

    // A7：移除后不能残留任何屏蔽痕迹
    @Test func removeLeavesNoTrace() {
        let fixture = """
        ##
        # Host Database
        127.0.0.1\tlocalhost

        # 屏蔽macOS系统更新服务器
        127.0.0.1 swscan.apple.com
        127.0.0.1 swdist.apple.com

        # --- SWITCHHOSTS_CONTENT_START ---

        127.0.0.1 adobe.io
        """ + "\n"
        let applied = HostsManager.render(fixture, mode: .apply)
        let removed = HostsManager.render(applied, mode: .remove)

        #expect(domainRecordLines(removed).isEmpty)
        #expect(!removed.contains("mac-block-updates hosts block"))
        #expect(!removed.contains("mublock hosts block"))
        #expect(removed.contains(switchHostsMarker))
        #expect(removed.contains("127.0.0.1 adobe.io"))
        #expect(removed.contains("127.0.0.1\tlocalhost"))
    }

    // A8：反证——v1 的 sed 只删注释会留下裸条目，remove 能清掉残留
    @Test func removeCleansOrphanBareEntries() {
        let fixture = "# 屏蔽macOS系统更新服务器\n127.0.0.1 swscan.apple.com\n"
        let out = HostsManager.render(fixture, mode: .remove)
        #expect(domainRecordLines(out).isEmpty)
        #expect(out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    // A9：模拟 SwitchHosts 的 jt() 重写，验证块能存活
    @Test func blockSurvivesSwitchHostsRewrite() {
        let fixture = "##\n127.0.0.1\tlocalhost\n\n\(switchHostsMarker)\n\n127.0.0.1 adobe.io\n"
        let applied = HostsManager.render(fixture, mode: .apply)

        let allLines = lines(applied)
        guard let markerIndex = allLines.firstIndex(where: { $0.contains(switchHostsMarker) }) else {
            Issue.record("标记缺失")
            return
        }
        let head = allLines[..<markerIndex]
        let rewritten = (head + ["", switchHostsMarker, "", "127.0.0.1 new-from-remote-list.example.com"])
            .joined(separator: "\n") + "\n"

        #expect(occurrences(of: beginMarker, in: rewritten) == 1)
        #expect(domainRecordLines(rewritten).count == 9)
        #expect(rewritten.contains("new-from-remote-list.example.com"))
    }

    // A10：反证——块若在标记之后，SwitchHosts 刷新后必然丢失
    @Test func blockAfterMarkerIsLostOnRewrite() {
        let after = "##\n127.0.0.1\tlocalhost\n\n\(switchHostsMarker)\n\n127.0.0.1 adobe.io\n\n\(beginMarker)\n127.0.0.1\tswscan.apple.com\n\(endMarker)\n"
        #expect(HostsManager.blockPosition(after) == .after)

        let allLines = lines(after)
        guard let markerIndex = allLines.firstIndex(where: { $0.contains(switchHostsMarker) }) else {
            Issue.record("标记缺失")
            return
        }
        let head = allLines[..<markerIndex].joined(separator: "\n")
        #expect(!head.contains(beginMarker))
    }

    @Test func blockPositionDetection() {
        #expect(HostsManager.blockPosition("127.0.0.1\tlocalhost\n") == .none)

        let before = HostsManager.render("127.0.0.1\tlocalhost\n", mode: .apply)
        #expect(HostsManager.blockPosition(before) == .before)

        let after = "\(switchHostsMarker)\n\n\(beginMarker)\n127.0.0.1\tswscan.apple.com\n\(endMarker)\n"
        #expect(HostsManager.blockPosition(after) == .after)
    }

    @Test func exactOutputForSimpleFixture() {
        let fixture = "##\n127.0.0.1\tlocalhost\n"
        let expected = "##\n127.0.0.1\tlocalhost\n\n" + HostsManager.blockLines().joined(separator: "\n") + "\n"
        #expect(HostsManager.render(fixture, mode: .apply) == expected)
    }

    @Test func renderKeepsTrailingBlankLinesOnRemove() {
        let fixture = "##\n127.0.0.1\tlocalhost\n\n"
        #expect(HostsManager.render(fixture, mode: .remove) == fixture)
    }

    @Test func applyOnEmptyFileProducesLeadingBlankLineLikeAwk() {
        let out = HostsManager.render("", mode: .apply)
        #expect(out.hasPrefix("\n" + beginMarker + "\n"))
        #expect(domainRecordLines(out).count == 9)
        #expect(HostsManager.render("", mode: .remove) == "")
    }

    @Test func blockContainsAllNineDomainsInOrder() {
        let out = HostsManager.render("", mode: .apply)
        let records = domainRecordLines(out).map { line -> String in
            line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)[1]
        }
        #expect(records == MBConstants.blockDomains)
    }

    @Test func artifactDetection() {
        #expect(!HostsManager.hasAnyArtifacts("127.0.0.1\tlocalhost\n127.0.0.1 myapp.local\n"))
        #expect(HostsManager.hasAnyArtifacts(HostsManager.render("127.0.0.1\tlocalhost\n", mode: .apply)))
        #expect(HostsManager.hasAnyArtifacts("# >>> mublock hosts block >>>\n# <<< mublock hosts block <<<\n"))
        #expect(HostsManager.hasAnyArtifacts("# 屏蔽macOS系统更新服务器\n"))
        #expect(HostsManager.hasAnyArtifacts("127.0.0.1 swscan.apple.com\n"))
        #expect(!HostsManager.hasAnyArtifacts("127.0.0.1 swscan.apple.com.example.test\n"))
    }

    @Test func defaultHostsContentIsCanonicalMacOSDefault() {
        let content = HostsManager.defaultHostsContent
        #expect(content.hasSuffix("\n"))
        #expect(!content.hasSuffix("\n\n"))
        let lines = content.split(separator: "\n", omittingEmptySubsequences: false).dropLast().map(String.init)
        #expect(lines.count == 9)
        #expect(lines[0] == "##")
        #expect(lines[1] == "# Host Database")
        #expect(lines[5] == "##")
        #expect(lines[6] == "127.0.0.1\tlocalhost")
        #expect(lines[7] == "255.255.255.255\tbroadcasthost")
        #expect(lines[8] == "::1             localhost")
        #expect(HostsManager.isDefaultHosts(content))
        #expect(!HostsManager.isDefaultHosts(content + "\n"))
        #expect(!HostsManager.isDefaultHosts("127.0.0.1 localhost\n"))
        #expect(!HostsManager.isDefaultHosts(HostsManager.render(content, mode: .apply)))
        #expect(!content.contains("swscan.apple.com"))
        #expect(!content.contains("adobestats.io"))
    }
}
