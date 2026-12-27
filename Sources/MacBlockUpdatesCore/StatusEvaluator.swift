import Foundation

public enum Conclusion: String, Sendable {
    /// 延迟层生效，且更新目录可达（可二次交叉验证）
    case effective
    /// 延迟层生效，但 hosts 层同时拦住了更新目录，无法交叉验证。不是故障。
    case degraded
    /// 延迟层没有生效
    case inactive
}

public struct EffectiveStatus: Sendable {
    public let deferralInstalled: Bool
    public let delayDays: Int?
    public let badgeSuppressed: Bool
    public let hostsPresent: Bool
    public let hostsPosition: HostsBlockPosition
    public let hostsEffective: Bool
    public let catalogReachable: Bool
    public let conclusion: Conclusion
}

/// 屏蔽效果判定（纯逻辑，不产生假阳性）。
///
/// 关键点：当 hosts 层把更新目录拦死时，「看不到大版本」并不能证明延迟层生效，
/// 所以必须要求延迟层本身处于开启状态；只有延迟层开启且目录可达才判定 effective，
/// 延迟层开启但目录被拦判定 degraded（不是故障），延迟层未开启一律 inactive。
public enum StatusEvaluator {
    public static func evaluate(
        deferralDelay: Int?,
        badgeSuppressed: Bool,
        hostsText: String?,
        resolverBlocked: Bool
    ) -> EffectiveStatus {
        let hostsPresent: Bool
        let hostsPosition: HostsBlockPosition
        if let hostsText {
            hostsPresent = HostsManager.hasBlock(hostsText)
            hostsPosition = HostsManager.blockPosition(hostsText)
        } else {
            hostsPresent = false
            hostsPosition = .none
        }

        let hostsEffective = hostsPresent && resolverBlocked
        let reachable = !hostsEffective

        let conclusion: Conclusion
        if deferralDelay == nil {
            conclusion = .inactive
        } else if !reachable {
            conclusion = .degraded
        } else {
            conclusion = .effective
        }

        return EffectiveStatus(
            deferralInstalled: deferralDelay != nil,
            delayDays: deferralDelay,
            badgeSuppressed: badgeSuppressed,
            hostsPresent: hostsPresent,
            hostsPosition: hostsPosition,
            hostsEffective: hostsEffective,
            catalogReachable: reachable,
            conclusion: conclusion
        )
    }

    /// 从真实系统读取并判定。
    public static func current() -> EffectiveStatus {
        let delay = ManagedPrefs.deferralActiveValue()
        let badge = ManagedPrefs.badgeSuppressed()
        let hostsText = try? HostsManager.readHosts()
        let blocked = Resolver.hostsActuallyBlocking()
        return evaluate(
            deferralDelay: delay,
            badgeSuppressed: badge,
            hostsText: hostsText,
            resolverBlocked: blocked
        )
    }
}
