import XCTest
@testable import MacBlockUpdatesCore

/// 用 XCTest 框架验证与原始 Shell 项目（tests/test-update-blocker.sh A 组）对齐的核心行为。
/// 这台机器原先只有 Command Line Tools、缺 XCTest 模块；安装 Xcode 26.3 后该套件可用。
final class XCTestCompatibilityTests: XCTestCase {

    private let marker = "# --- SWITCHHOSTS_CONTENT_START ---"

    private func blockRecordCount(_ text: String) -> Int {
        let targets = Set(MBConstants.blockDomains)
        return text.split(separator: "\n").filter { line in
            let parts = line.split(whereSeparator: { $0 == " " || $0 == "\t" }).map(String.init)
            guard parts.count >= 2, parts[0] == "127.0.0.1" else { return false }
            return targets.contains(parts[1])
        }.count
    }

    // A1：有 SwitchHosts 标记时块必须落在标记之前
    func testBlockInsertedBeforeSwitchHostsMarker() {
        let original = "127.0.0.1 localhost\n\(marker)\n# user content\n"
        let rendered = HostsManager.render(original, mode: .apply)

        XCTAssertEqual(blockRecordCount(rendered), 9)
        XCTAssertTrue(rendered.contains("127.0.0.1 localhost"))

        let blockRange = rendered.range(of: MBConstants.hostsBegin)
        let markerRange = rendered.range(of: marker)
        XCTAssertNotNil(blockRange)
        XCTAssertNotNil(markerRange)
        if let blockRange, let markerRange {
            XCTAssertTrue(blockRange.lowerBound < markerRange.lowerBound, "屏蔽块必须在 SwitchHosts 标记之前")
        }
    }

    // A2：没有标记时追加到末尾
    func testAppendWhenNoMarker() {
        let original = "127.0.0.1 localhost\n"
        let rendered = HostsManager.render(original, mode: .apply)
        XCTAssertEqual(blockRecordCount(rendered), 9)
        XCTAssertTrue(rendered.hasPrefix("127.0.0.1 localhost\n"))
        XCTAssertEqual(HostsManager.blockPosition(rendered), .before)
    }

    // A3：幂等性（与原 awk 行为一致：块不重复、9 条记录、原有内容不丢）
    func testApplyIsIdempotent() {
        let base = "127.0.0.1 localhost\n\(marker)\n"
        let once = HostsManager.render(base, mode: .apply)
        let twice = HostsManager.render(once, mode: .apply)
        XCTAssertEqual(once.components(separatedBy: MBConstants.hostsBegin).count - 1, 1)
        XCTAssertEqual(twice.components(separatedBy: MBConstants.hostsBegin).count - 1, 1)
        XCTAssertEqual(blockRecordCount(once), 9)
        XCTAssertEqual(blockRecordCount(twice), 9)
        XCTAssertTrue(twice.contains("127.0.0.1 localhost"))
        XCTAssertEqual(HostsManager.blockPosition(twice), .before)
    }

    // A4：迁移早期 mublock 旧块
    func testLegacyBlockReplaced() {
        let legacy = """
        127.0.0.1 localhost
        \(MBConstants.legacyBlockBegin)
        127.0.0.1\tswscan.apple.com
        \(MBConstants.legacyBlockEnd)
        """
        let rendered = HostsManager.render(legacy, mode: .apply)
        XCTAssertFalse(rendered.contains(MBConstants.legacyBlockBegin))
        XCTAssertFalse(rendered.contains(MBConstants.legacyBlockEnd))
        XCTAssertEqual(blockRecordCount(rendered), 9)
        XCTAssertEqual(rendered.components(separatedBy: MBConstants.hostsBegin).count - 1, 1)
    }

    // A5 + A6：清除 v1 遗留裸条目，同时不误伤其它 hosts 条目
    func testMigrationClearsLegacyEntriesWithoutTouchingOtherHosts() {
        let v1 = """
        127.0.0.1 localhost
        # 屏蔽macOS
        127.0.0.1 swscan.apple.com
        0.0.0.0 updates.cdn-apple.com
        127.0.0.1 myapp.local
        0.0.0.0 some-other-service.com
        """
        let rendered = HostsManager.render(v1, mode: .apply)
        XCTAssertEqual(blockRecordCount(rendered), 9)
        XCTAssertFalse(rendered.contains(MBConstants.legacyHostsComment))
        XCTAssertTrue(rendered.contains("127.0.0.1 myapp.local"))
        XCTAssertTrue(rendered.contains("0.0.0.0 some-other-service.com"))
    }

    // A7：移除后不残留任何屏蔽痕迹，其它内容保留
    func testRemoveClearsEverythingAndKeepsUserContent() {
        let base = """
        127.0.0.1 localhost
        127.0.0.1 myapp.local
        \(marker)
        # adobe.io
        """
        let applied = HostsManager.render(base, mode: .apply)
        let removed = HostsManager.render(applied, mode: .remove)

        XCTAssertFalse(removed.contains(MBConstants.hostsBegin))
        XCTAssertFalse(removed.contains(MBConstants.hostsEnd))
        XCTAssertEqual(blockRecordCount(removed), 0)
        XCTAssertTrue(removed.contains(marker))
        XCTAssertTrue(removed.contains("127.0.0.1 myapp.local"))
        XCTAssertTrue(removed.contains("# adobe.io"))
        XCTAssertFalse(HostsManager.hasAnyArtifacts(removed))
    }

    // A10：块若在标记之后，位置判定必须是 .after
    func testBlockPositionDetectsAfterMarker() {
        let wrong = """
        \(marker)
        \(MBConstants.hostsBegin)
        127.0.0.1\tswscan.apple.com
        \(MBConstants.hostsEnd)
        """
        XCTAssertEqual(HostsManager.blockPosition(wrong), .after)
    }

    func testStatusEvaluatorConclusions() {
        let effective = StatusEvaluator.evaluate(deferralDelay: 3650, badgeSuppressed: true, hostsText: "127.0.0.1 localhost\n", resolverBlocked: false)
        XCTAssertEqual(effective.conclusion, .effective)
        XCTAssertTrue(effective.catalogReachable)

        let degraded = StatusEvaluator.evaluate(deferralDelay: 3650, badgeSuppressed: true, hostsText: HostsManager.render("", mode: .apply), resolverBlocked: true)
        XCTAssertEqual(degraded.conclusion, .degraded)
        XCTAssertFalse(degraded.catalogReachable)

        let inactive = StatusEvaluator.evaluate(deferralDelay: nil, badgeSuppressed: false, hostsText: nil, resolverBlocked: false)
        XCTAssertEqual(inactive.conclusion, .inactive)
    }

    func testSoftwareUpdateParser() {
        XCTAssertEqual(
            SoftwareUpdateChecker.parse(stdout: "Software Update Tool\nNo new software available.\n", stderr: "", status: 0, timedOut: false),
            .noUpdates
        )
        XCTAssertEqual(
            SoftwareUpdateChecker.parse(stdout: "Software Update Tool\n*\nTitle: macOS Tahoe 27.0\n", stderr: "", status: 0, timedOut: false),
            .updates(["Title: macOS Tahoe 27.0"])
        )
        XCTAssertEqual(SoftwareUpdateChecker.parse(stdout: "", stderr: "", status: 0, timedOut: true), .timeout)
        XCTAssertEqual(SoftwareUpdateChecker.parse(stdout: "", stderr: "TLS error", status: 1, timedOut: false), .networkBlocked)
    }

    func testManagedPrefsParseAndRoundtrip() throws {
        let data = try ManagedPrefs.xmlData(ManagedPrefs.softwareUpdateDictionary(delayDays: 3650))
        XCTAssertEqual(ManagedPrefs.activeDelay(in: data), 3650)
        XCTAssertFalse(ManagedPrefs.badgeSuppressed(in: data))

        let setup = try ManagedPrefs.xmlData(ManagedPrefs.setupAssistantDictionary())
        XCTAssertTrue(ManagedPrefs.badgeSuppressed(in: setup))

        let neutral = try ManagedPrefs.xmlData(ManagedPrefs.neutralSoftwareUpdateDictionary())
        XCTAssertNil(ManagedPrefs.activeDelay(in: neutral))
    }

    func testStateStoreKeepsFirstRecordedValue() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("mublock-xctest-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: dir) }
        let store = StateStore(directory: dir)
        try store.saveIfAbsent(key: "prefs_AutomaticDownload", value: "1")
        try store.saveIfAbsent(key: "prefs_AutomaticDownload", value: "0")
        XCTAssertEqual(store.string(forKey: "prefs_AutomaticDownload"), "1")
        store.recordMode("major-only", delay: 3650)
        XCTAssertEqual(store.mode, "major-only")
        XCTAssertEqual(store.delay, 3650)
    }
}
