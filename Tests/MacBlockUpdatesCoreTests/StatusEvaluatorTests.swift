import Testing
@testable import MacBlockUpdatesCore

private let blockedHostsText = "127.0.0.1\tlocalhost\n\n# >>> mac-block-updates hosts block >>>\n127.0.0.1\tswscan.apple.com\n# <<< mac-block-updates hosts block <<<\n"

@Suite("StatusEvaluator")
struct StatusEvaluatorTests {
    // 反假阳性：hosts 挡着但延迟层没开时，不能判定为成功
    @Test func noDeferralIsInactiveEvenWhenHostsBlocked() {
        let status = StatusEvaluator.evaluate(
            deferralDelay: nil,
            badgeSuppressed: false,
            hostsText: blockedHostsText,
            resolverBlocked: true
        )
        #expect(!status.deferralInstalled)
        #expect(status.hostsPresent)
        #expect(status.hostsEffective)
        #expect(!status.catalogReachable)
        #expect(status.conclusion == .inactive)
    }

    @Test func deferralWithBlockedHostsIsDegraded() {
        let status = StatusEvaluator.evaluate(
            deferralDelay: 3650,
            badgeSuppressed: true,
            hostsText: blockedHostsText,
            resolverBlocked: true
        )
        #expect(status.deferralInstalled)
        #expect(status.delayDays == 3650)
        #expect(status.hostsEffective)
        #expect(!status.catalogReachable)
        #expect(status.conclusion == .degraded)
    }

    @Test func deferralWithReachableCatalogIsEffective() {
        let status = StatusEvaluator.evaluate(
            deferralDelay: 3650,
            badgeSuppressed: true,
            hostsText: blockedHostsText,
            resolverBlocked: false
        )
        // 块在文件里，但解析器没在用 → hosts 层不算生效，目录仍可达
        #expect(status.hostsPresent)
        #expect(!status.hostsEffective)
        #expect(status.catalogReachable)
        #expect(status.conclusion == .effective)
    }

    @Test func deferralWithoutHostsIsEffective() {
        let status = StatusEvaluator.evaluate(
            deferralDelay: 3650,
            badgeSuppressed: false,
            hostsText: "127.0.0.1\tlocalhost\n",
            resolverBlocked: false
        )
        #expect(!status.hostsPresent)
        #expect(status.hostsPosition == .none)
        #expect(status.catalogReachable)
        #expect(status.conclusion == .effective)
    }

    @Test func hostsPositionPropagated() {
        let after = "127.0.0.1\tlocalhost\n# --- SWITCHHOSTS_CONTENT_START ---\n# >>> mac-block-updates hosts block >>>\n127.0.0.1\tswscan.apple.com\n# <<< mac-block-updates hosts block <<<\n"
        let status = StatusEvaluator.evaluate(
            deferralDelay: 3650,
            badgeSuppressed: false,
            hostsText: after,
            resolverBlocked: false
        )
        #expect(status.hostsPresent)
        #expect(status.hostsPosition == .after)
    }

    @Test func nilHostsTextTreatedAsAbsent() {
        let status = StatusEvaluator.evaluate(
            deferralDelay: nil,
            badgeSuppressed: false,
            hostsText: nil,
            resolverBlocked: true
        )
        #expect(!status.hostsPresent)
        #expect(!status.hostsEffective)
        #expect(status.catalogReachable)
        #expect(status.conclusion == .inactive)
    }
}
