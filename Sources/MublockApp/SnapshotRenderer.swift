import SwiftUI
import AppKit
import MacBlockUpdatesCore

extension StatusSnapshot {
    /// 离屏快照调试用：构造一份已生效的演示状态。
    static func demo() -> StatusSnapshot {
        StatusSnapshot(
            osVersion: "15.8.3",
            architecture: "arm64",
            conclusion: .effective,
            deferralInstalled: true,
            delayDays: 3650,
            badgeSuppressed: true,
            hostsPresent: false,
            hostsPosition: .none,
            hostsEffective: false,
            catalogReachable: true,
            recordedMode: "major-only",
            recordedDelay: 3650,
            flags: MBConstants.suFlags.map { FlagState(flag: $0, raw: "0") },
            watchInstalled: true,
            switchHostsPresent: true,
            switchHostsMode: "append",
            managed: ManagedLayerState(softwareUpdate: true, applicationAccess: true, setupAssistant: true),
            isRoot: false,
            adobeManagedEntries: 12,
            adobeCachedTotal: 3295,
            adobeCovered: 3295,
            adobeBlockedTotal: 3295,
            adobeCacheUpdated: Date()
        )
    }
}

/// 无界面渲染：`MUBLOCK_RENDER_SNAPSHOT=/path/out.png ./Mublock` 输出界面 PNG 后退出。
/// 用于开发期核对布局与配色（不依赖屏幕录制权限）。
/// 可选调试变量：`MUBLOCK_RENDER_REAL=1` 读取真实状态；`MUBLOCK_RENDER_PANEL=hosts|adobe`
/// 渲染对应弹层；`MUBLOCK_RENDER_FLAT=1` 展开 ImageRenderer 无法绘制的 ScrollView / Menu
/// （配合 `MUBLOCK_RENDER_HEIGHT` 调高画布查看完整右侧面板）。
enum SnapshotRenderer {
    @MainActor
    static func runIfRequested() {
        guard let path = ProcessInfo.processInfo.environment["MUBLOCK_RENDER_SNAPSHOT"], !path.isEmpty else {
            return
        }
        let model = AppModel()
        model.snapshot = StatusSnapshot.demo()
        model.lastRefresh = Date()
        model.isLoading = false
        model.selectedDelay = 3650
        // 弹层调试：MUBLOCK_RENDER_PANEL=hosts|adobe 渲染对应弹层
        switch ProcessInfo.processInfo.environment["MUBLOCK_RENDER_PANEL"] {
        case "hosts":
            model.hostsText = [
                "##",
                "# Host Database",
                "#",
                "127.0.0.1\tlocalhost",
                "255.255.255.255\tbroadcasthost",
                "::1             localhost",
                "",
                "# >>> mac-block-updates hosts block >>>",
                "127.0.0.1\tswscan.apple.com",
                "127.0.0.1\tswdist.apple.com",
                "127.0.0.1\tswcdn.apple.com",
                "127.0.0.1\tgdmf.apple.com",
                "127.0.0.1\tmesu.apple.com",
                "127.0.0.1\txp.apple.com",
                "127.0.0.1\tswdownload.apple.com",
                "127.0.0.1\tupdates-http.cdn-apple.com",
                "127.0.0.1\tupdates.cdn-apple.com",
                "# <<< mac-block-updates hosts block <<<",
                "",
                "# >>> mublock adobe block >>>",
                "0.0.0.0\ta.adobestats.io",
                "0.0.0.0\tb.adobestats.io",
                "0.0.0.0\tpaddle.com",
                "# <<< mublock adobe block <<<",
                ""
            ].joined(separator: "\n")
            model.showHostsSheet = true
        case "adobe":
            model.adobeURLDraft = model.adobeListURL
            model.showAdobeSettings = true
        default:
            break
        }
        model.log = [
            LogEntry(date: Date(), level: .command, text: "$ mublock major-only 3650"),
            LogEntry(date: Date(), level: .info, text: "正在设置为：只屏蔽大版本升级，保留次要/安全更新…"),
            LogEntry(date: Date(), level: .success, text: "大版本升级已压制（延迟 3650 天），小红点已压制"),
            LogEntry(date: Date(), level: .success, text: "自动检查已开启，次要与安全更新照常可用"),
            LogEntry(date: Date(), level: .success, text: "设置完成")
        ]
        let renderHeight = Double(ProcessInfo.processInfo.environment["MUBLOCK_RENDER_HEIGHT"] ?? "")
            .map { CGFloat($0) } ?? AppTheme.system.layout.windowDefaultHeight
        let view = ContentView(model: model)
            .frame(width: AppTheme.system.layout.windowDefaultWidth, height: renderHeight)
            .environment(\.colorScheme, .light)
            .environment(\.appTheme, AppTheme.system)
            .environment(\.forceApproxGlass, ProcessInfo.processInfo.environment["MUBLOCK_RENDER_NATIVE"] != "1")
            .environment(\.flatSnapshotRender, ProcessInfo.processInfo.environment["MUBLOCK_RENDER_FLAT"] == "1")
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let cgImage = renderer.cgImage else {
            fputs("render failed: no cgImage\n", stderr)
            exit(1)
        }
        let rep = NSBitmapImageRep(cgImage: cgImage)
        guard let data = rep.representation(using: .png, properties: [:]) else {
            fputs("render failed: png encode\n", stderr)
            exit(1)
        }
        do {
            try data.write(to: URL(fileURLWithPath: path))
            print("snapshot written: \(path)")
        } catch {
            fputs("snapshot write failed: \(error)\n", stderr)
            exit(1)
        }
        exit(0)
    }
}
