import Testing
import Foundation
@testable import MacBlockUpdatesCore

@Suite("BadgeCleaner")
struct BadgeCleanerTests {

    // MARK: - 纯逻辑

    @Test func updateAttentionKeyMatching() {
        #expect(BadgeCleaner.isUpdateAttentionKey("com.apple.preferences.softwareupdate"))
        #expect(BadgeCleaner.isUpdateAttentionKey("com.apple.Software-Update-Settings.extension"))
        #expect(BadgeCleaner.isUpdateAttentionKey("com.apple.FollowUpSettings.FollowUpSettingsExtension"))
        #expect(!BadgeCleaner.isUpdateAttentionKey("com.apple.preferences.users"))
        #expect(!BadgeCleaner.isUpdateAttentionKey("com.apple.Accessibility-Settings.extension"))
    }

    @Test func parseAttentionPlist() throws {
        let dict: [String: Any] = [
            "AttentionPrefBundleIDs": [
                BadgeCleaner.followUpSettingsExtensionID: 1,
                "com.apple.preferences.softwareupdate": 0,
                "com.apple.other.badge": 2
            ],
            "recentPanes": ["x"]
        ]
        let data = try ManagedPrefs.xmlData(dict)
        let all = BadgeCleaner.attentionPrefs(inPlistData: data)
        #expect(all.count == 3)
        let active = BadgeCleaner.activeUpdateBadges(inPlistData: data)
        #expect(active == [BadgeCleaner.followUpSettingsExtensionID: 1])
        let remaining = BadgeCleaner.remainingAttention(inPlistData: data)
        #expect(remaining == ["com.apple.other.badge": 2])

        // 没有 AttentionPrefBundleIDs / 非法数据
        #expect(BadgeCleaner.activeUpdateBadges(inPlistData: try ManagedPrefs.xmlData(["a": 1])).isEmpty)
        #expect(BadgeCleaner.activeUpdateBadges(inPlistData: Data("garbage".utf8)).isEmpty)
        #expect(BadgeCleaner.activeUpdateBadges(inPlistData: nil).isEmpty)
    }

    @Test func defaultsArguments() {
        #expect(BadgeCleaner.defaultsArguments(target: "com.apple.systempreferences", remaining: [:])
            == ["delete", "com.apple.systempreferences", "AttentionPrefBundleIDs"])
        let args = BadgeCleaner.defaultsArguments(
            target: "/tmp/x/com.apple.systempreferences",
            remaining: ["com.apple.b": 3, "com.apple.a": 12]
        )
        #expect(args == ["write", "/tmp/x/com.apple.systempreferences", "AttentionPrefBundleIDs",
                         "-dict", "com.apple.a", "-int", "12", "com.apple.b", "-int", "3"])
    }

    @Test func followUpSQLConstruction() {
        #expect(BadgeCleaner.parseTableColumns("0|id|INTEGER|0||1\n1|uuid|TEXT|0||0\n") == ["id", "uuid"])
        #expect(BadgeCleaner.parseTableNames("items\n\nactions\nnotifications\n") == ["items", "actions", "notifications"])

        let all = ["id", "uuid", "client_identifier", "extension_identifier", "group_identifier",
                   "target_bundle_identifier", "type_id", "title"]
        let clause = BadgeCleaner.followUpMatchClause(availableColumns: all)
        #expect(clause != nil)
        #expect(clause!.contains("lower(coalesce(uuid, '')) LIKE '%softwareupdate%'"))
        #expect(clause!.contains("lower(coalesce(type_id, '')) LIKE '%software-update%'"))
        #expect(!clause!.contains("title"))

        #expect(BadgeCleaner.followUpMatchClause(availableColumns: ["id", "title"]) == nil)

        let sql = BadgeCleaner.followUpCleanupSQL(availableColumns: all, tables: ["items", "actions", "notifications"])
        #expect(sql != nil)
        let notificationsRange = sql!.range(of: "DELETE FROM notifications")
        let actionsRange = sql!.range(of: "DELETE FROM actions")
        let itemsRange = sql!.range(of: "DELETE FROM items WHERE")
        #expect(notificationsRange != nil && actionsRange != nil && itemsRange != nil)
        #expect(notificationsRange!.lowerBound < itemsRange!.lowerBound)
        #expect(actionsRange!.lowerBound < itemsRange!.lowerBound)
        #expect(sql!.hasPrefix("PRAGMA busy_timeout=5000;\nBEGIN IMMEDIATE;"))
        #expect(sql!.hasSuffix("COMMIT;"))

        // 没有子表时只删 items；没有 items 表时拒绝构造
        let minimal = BadgeCleaner.followUpCleanupSQL(availableColumns: all, tables: ["items"])
        #expect(minimal != nil && !minimal!.contains("DELETE FROM notifications"))
        #expect(BadgeCleaner.followUpCleanupSQL(availableColumns: all, tables: ["actions"]) == nil)
        #expect(BadgeCleaner.followUpCleanupSQL(availableColumns: ["id"], tables: ["items"]) == nil)
    }

    // MARK: - 真实 defaults / sqlite 流程（临时目录）

    /// 注意：`defaults` 对 /var/folders 下的路径不生效，临时目录统一放 /tmp。
    private func makeTempHome() throws -> String {
        let home = "/tmp/mb-badge-test-\(UUID().uuidString)"
        try FileManager.default.createDirectory(atPath: home + "/Library/Preferences", withIntermediateDirectories: true)
        return home
    }

    @Test func clearAttentionKeepsOtherKeys() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(atPath: home) }
        let path = home + "/Library/Preferences/com.apple.systempreferences.plist"
        let dict: [String: Any] = [
            "AttentionPrefBundleIDs": [
                BadgeCleaner.followUpSettingsExtensionID: 1,
                "com.apple.preferences.softwareupdate": 1,
                "com.apple.other.badge": 2
            ],
            "recentPanes": ["com.apple.Wallpaper-Settings.extension"]
        ]
        try ManagedPrefs.xmlData(dict).write(to: URL(fileURLWithPath: path))

        let before = BadgeCleaner.activeUpdateBadges(home: home)
        #expect(before.count == 2)

        let result = BadgeCleaner.clearAttention(home: home)
        #expect(result.failedPaths.isEmpty)
        #expect(Set(result.removedKeys) == Set([BadgeCleaner.followUpSettingsExtensionID, "com.apple.preferences.softwareupdate"]))

        #expect(BadgeCleaner.activeUpdateBadges(home: home).isEmpty)
        let after = ManagedPrefs.dictionary(from: try Data(contentsOf: URL(fileURLWithPath: path)))
        let attention = try #require(after?["AttentionPrefBundleIDs"] as? [String: Any])
        #expect(attention.count == 1)
        #expect((attention["com.apple.other.badge"] as? NSNumber)?.intValue == 2)
        #expect(after?["recentPanes"] != nil)
    }

    @Test func clearAttentionDeletesWholeKeyWhenOnlyUpdateEntries() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(atPath: home) }
        let path = home + "/Library/Preferences/com.apple.systempreferences.plist"
        let dict: [String: Any] = [
            "AttentionPrefBundleIDs": [BadgeCleaner.followUpSettingsExtensionID: 1],
            "recentPanes": ["x"]
        ]
        try ManagedPrefs.xmlData(dict).write(to: URL(fileURLWithPath: path))

        let result = BadgeCleaner.clearAttention(home: home)
        #expect(result.failedPaths.isEmpty)
        #expect(result.removedKeys == [BadgeCleaner.followUpSettingsExtensionID])

        let after = ManagedPrefs.dictionary(from: try Data(contentsOf: URL(fileURLWithPath: path)))
        #expect(after?["AttentionPrefBundleIDs"] == nil)
        #expect(after?["recentPanes"] != nil)
    }

    @Test func clearFollowUpRemovesOnlySoftwareUpdateItems() throws {
        let home = try makeTempHome()
        defer { try? FileManager.default.removeItem(atPath: home) }

        // 数据库不存在
        #expect(BadgeCleaner.clearFollowUp(home: home) == .absent)

        let dir = home + "/Library/CoreFollowUp"
        try FileManager.default.createDirectory(atPath: dir, withIntermediateDirectories: true)
        let db = dir + "/items.db"
        let setup = """
        CREATE TABLE items (id INTEGER PRIMARY KEY, uuid TEXT, client_identifier TEXT, extension_identifier TEXT, group_identifier TEXT, target_bundle_identifier TEXT, type_id TEXT, title TEXT);
        CREATE TABLE actions (id INTEGER PRIMARY KEY, item_id INTEGER, label TEXT);
        CREATE TABLE notifications (id INTEGER PRIMARY KEY, item_id INTEGER, title TEXT);
        INSERT INTO items VALUES (1, 'com.apple.SoftwareUpdateServices.followup', 'com.apple.softwareupdate', NULL, NULL, NULL, NULL, '有软件更新可用');
        INSERT INTO items VALUES (2, 'com.apple.AppleIDSettings.followup', 'com.apple.AppleAccount', NULL, NULL, NULL, NULL, '更新 Apple ID 设置');
        INSERT INTO actions VALUES (10, 1, '更新');
        INSERT INTO actions VALUES (20, 2, '设置');
        INSERT INTO notifications VALUES (100, 1, '有软件更新可用');
        INSERT INTO notifications VALUES (200, 2, '更新 Apple ID 设置');
        """
        let create = Shell.run(MBConstants.sqlite3Tool, [db, setup], timeout: 20)
        #expect(create.succeeded, "建库失败：\(create.combined)")

        #expect(BadgeCleaner.clearFollowUp(home: home) == .cleaned(1))
        // 再清一次应无事可做
        #expect(BadgeCleaner.clearFollowUp(home: home) == .nothingToClean)

        func query(_ sql: String) -> String {
            Shell.run(MBConstants.sqlite3Tool, [db, sql], timeout: 20)
                .stdout.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        #expect(query("SELECT group_concat(id) FROM items;") == "2")
        #expect(query("SELECT group_concat(id) FROM actions;") == "20")
        #expect(query("SELECT group_concat(id) FROM notifications;") == "200")
        #expect(query("SELECT uuid FROM items;") == "com.apple.AppleIDSettings.followup")
    }
}
