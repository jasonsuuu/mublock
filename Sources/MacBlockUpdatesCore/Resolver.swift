import Foundation
import Darwin

/// DNS 解析与 hosts 生效性检测。
///
/// 写完 `/etc/hosts` 必须刷新解析器缓存，否则 getaddrinfo 仍返回旧 IP，
/// 看起来像「屏蔽没生效」。这里提供逐级升级 + 实测验证的刷新逻辑。
public enum Resolver {
    /// 解析域名并返回所有 IP 字符串（IPv4/IPv6）。
    public static func resolveAddresses(host: String, port: String = "443") -> [String] {
        var hints = addrinfo()
        hints.ai_family = AF_UNSPEC
        hints.ai_socktype = SOCK_STREAM

        var result: UnsafeMutablePointer<addrinfo>?
        let rc = getaddrinfo(host, port, &hints, &result)
        guard rc == 0, let first = result else { return [] }
        defer { freeaddrinfo(result) }

        var addresses: [String] = []
        var current: UnsafeMutablePointer<addrinfo>? = first
        while let pointer = current {
            var hostBuffer = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            let info = pointer.pointee
            let status = getnameinfo(
                info.ai_addr,
                info.ai_addrlen,
                &hostBuffer,
                socklen_t(hostBuffer.count),
                nil,
                0,
                NI_NUMERICHOST
            )
            if status == 0 {
                addresses.append(String(cString: hostBuffer))
            }
            current = info.ai_next
        }
        return addresses
    }

    /// hosts 层是否真的被解析器采用：swscan.apple.com 全部解析到回环地址。
    public static func hostsActuallyBlocking(host: String = "swscan.apple.com") -> Bool {
        let addresses = resolveAddresses(host: host)
        guard !addresses.isEmpty else { return false }
        return addresses.allSatisfy { $0.hasPrefix("127.") || $0 == "::1" }
    }

    /// 更新目录是否可达（hosts 未拦截时才算可达）。
    public static func catalogReachable() -> Bool {
        !hostsActuallyBlocking()
    }

    /// 刷新解析器。`verify` 为 true 时逐级升级并实测是否生效：
    ///   1) dscacheutil -flushcache + killall -HUP mDNSResponder
    ///   2) dscacheutil -flushcache + killall -9 mDNSResponder
    @discardableResult
    public static func flush(verify: Bool = true, sleepSeconds: TimeInterval = 2.0) -> Bool {
        let steps: [[String]] = [
            ["HUP"],
            ["-9"]
        ]
        for signal in steps {
            _ = Shell.run(MBConstants.dscacheutilTool, ["-flushcache"], timeout: 10)
            _ = Shell.run(MBConstants.killallTool, [signal[0], "mDNSResponder"], timeout: 10)
            if !verify {
                return true
            }
            if sleepSeconds > 0 {
                Thread.sleep(forTimeInterval: sleepSeconds)
            }
            if hostsActuallyBlocking() {
                return true
            }
        }
        return !verify
    }
}
