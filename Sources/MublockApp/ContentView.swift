import SwiftUI
import MacBlockUpdatesCore

// MARK: - 根视图

struct ContentView: View {
    @Bindable var model: AppModel
    @AppStorage("forceApproxGlass") private var forceApproxGlass = false
    @Environment(\.appTheme) private var theme
    @Environment(\.flatSnapshotRender) private var flatSnapshotRender

    var body: some View {
        ZStack(alignment: .top) {
            AppBackground()

            VStack(spacing: theme.spacing.section) {
                HeaderBar(model: model, forceApproxGlass: $forceApproxGlass)

                HStack(alignment: .top, spacing: theme.spacing.section) {
                    HeroPanel(model: model)
                        .frame(width: theme.layout.heroWidth)

                    rightColumn
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .glassGroup(spacing: theme.spacing.section)
            }
            .padding(.horizontal, theme.spacing.screenEdge)
            .padding(.top, theme.layout.windowTopInset)
            .padding(.bottom, theme.spacing.lg)

            if let toast = model.toast {
                ToastView(toast: toast)
                    .padding(.top, theme.spacing.sm)
                    .transition(.move(edge: .top).combined(with: .opacity))
            }

            if model.showHostsSheet {
                ModalOverlay(onDismiss: { model.closeHostsSheet() }) {
                    HostsSheet(model: model)
                }
            }

            if model.showAdobeSettings {
                ModalOverlay(onDismiss: { model.closeAdobeSettings() }) {
                    AdobeSettingsSheet(model: model)
                }
            }
        }
        .frame(minWidth: theme.layout.windowMinWidth, minHeight: theme.layout.windowMinHeight)
        .background(WindowAccessor())
        .preferredColorScheme(.light)
        .environment(\.forceApproxGlass, forceApproxGlass)
        .tint(theme.colors.accent)
        .task { await model.bootstrap() }
        .confirmationDialog("恢复系统更新？", isPresented: $model.showRestoreConfirm, titleVisibility: .visible) {
            Button("恢复系统更新", role: .destructive) {
                Task { await model.run(.restore) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将把托管偏好、系统域偏好与 hosts 恢复为改动前的状态，并清除本地状态记录。")
        }
        .confirmationDialog("全部屏蔽更新？", isPresented: $model.showBlockConfirm, titleVisibility: .visible) {
            Button("屏蔽全部更新") {
                Task { await model.run(.block(days: model.selectedDelay)) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("会写入 hosts 屏蔽块（9 个 Apple 更新域名指向 127.0.0.1）并关闭自动更新，隐藏的更新可能无法下载。")
        }
        .confirmationDialog("全部恢复默认？", isPresented: $model.showResetAllConfirm, titleVisibility: .visible) {
            Button("全部恢复默认", role: .destructive) {
                Task { await model.run(.resetAll) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("只撤销 mublock 自己写入的修改：停用定期复查，解除托管偏好与系统更新设置、移除 hosts 更新屏蔽块（含旧版 mublock 条目）和 mublock 的 Adobe 托管块，并把 Adobe 清单地址、延迟档位与对照调试选项恢复默认。其它应用（如 MacDomainBlock）对 hosts 的修改保持不变；如需把 hosts 彻底重置为 macOS 默认内容，请用「hosts 清单」里的「hosts 恢复默认」。")
        }
        .confirmationDialog("hosts 恢复默认？", isPresented: $model.showHostsResetConfirm, titleVisibility: .visible) {
            Button("恢复默认 hosts", role: .destructive) {
                Task { await model.run(.hostsReset) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将把 /etc/hosts 重置为 macOS 默认内容（仅 localhost / broadcasthost / ::1），移除所有工具与手工写入的屏蔽条目（包括 MacDomainBlock、mublock、SwitchHosts 等其它应用的条目），并刷新 DNS 缓存。写入前会自动备份原文件到 /var/db/mublock-hosts-backup。")
        }
        .confirmationDialog("恢复正常（解除 Adobe 拦截）？", isPresented: $model.showAdobeRestoreConfirm, titleVisibility: .visible) {
            Button("恢复正常", role: .destructive) {
                Task { await model.run(.adobeRestore(url: model.adobeListURL)) }
            }
            Button("取消", role: .cancel) {}
        } message: {
            Text("将移除 hosts 中所有 Adobe 遥测域名的拦截记录（包括其它工具写入的条目），并刷新 DNS 缓存；macOS 更新屏蔽与其它域名不受影响。")
        }
    }

    @ViewBuilder
    private var rightColumn: some View {
        if flatSnapshotRender {
            panels.fixedSize(horizontal: false, vertical: true)
        } else {
            ScrollView(.vertical, showsIndicators: false) {
                panels
            }
        }
    }

    private var panels: some View {
        VStack(spacing: theme.spacing.section) {
            StrategyPanel(model: model)
            LayersPanel(model: model)
            AdobePanel(model: model)
            FlagsPanel(snapshot: model.snapshot)
            LogPanel(model: model)
        }
        .padding(.bottom, theme.spacing.xxs)
    }
}

// MARK: - 顶栏

struct HeaderBar: View {
    @Bindable var model: AppModel
    @Binding var forceApproxGlass: Bool
    @Environment(\.appTheme) private var theme
    @Environment(\.flatSnapshotRender) private var flatSnapshotRender

    var body: some View {
        HStack(spacing: theme.spacing.item) {
            appMark

            VStack(alignment: .leading, spacing: 0) {
                Text("mublock")
                    .font(theme.typography.pageTitle)
                    .foregroundStyle(theme.colors.labelPrimary)
                Text("macOS 更新屏蔽")
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
            }

            Spacer(minLength: theme.spacing.sm)

            if let snap = model.snapshot {
                TagLabel(text: "macOS \(snap.osVersion)", systemImage: "desktopcomputer", tint: theme.colors.labelSecondary)
            }

            Button {
                model.openHostsSheet()
            } label: {
                Label("hosts 清单", systemImage: "doc.text")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .help("查看 /etc/hosts 清单内容（只读预览，可在文本编辑中打开，或把 hosts 恢复默认）")

            Button {
                model.openAdobeSettings()
            } label: {
                Label("Adobe 清单地址", systemImage: "link")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .help("设置 Adobe 遥测域名列表的地址；「全部恢复默认」只撤销 mublock 自身的屏蔽")

            Button {
                Task { await model.run(.verify) }
            } label: {
                Label("验证效果", systemImage: "checkmark.seal")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .disabled(model.isBusy)
            .help("运行 mublock verify，检查延迟层、hosts 层与 softwareupdate --list 的实际效果")

            Button {
                Task { await model.refresh() }
            } label: {
                Image(systemName: "arrow.clockwise")
            }
            .buttonStyle(GlassIconButtonStyle())
            .disabled(model.isBusy)
            .accessibilityLabel("刷新状态")
            .help("刷新状态")

            if flatSnapshotRender {
                IconButtonLabel(systemName: "ellipsis")
                    .help("更多操作")
            } else {
                Menu {
                    Button("诊断信息（doctor）") {
                        Task { await model.run(.doctor) }
                    }
                    Divider()
                    if model.snapshot?.watchInstalled == true {
                        Button("停用定期复查") {
                            Task { await model.run(.watchUninstall) }
                        }
                    } else {
                        Button("启用定期复查（每小时检查）") {
                            Task { await model.run(.watchInstall) }
                        }
                    }
                    Divider()
                    Button("全部恢复默认（仅 mublock 自身）") {
                        model.requestResetAllDefaults()
                    }
                    Button("hosts 恢复默认（重置 hosts 默认内容）") {
                        model.requestHostsResetDefaults()
                    }
                    Divider()
                    Toggle("对照调试：普通卡片", isOn: $forceApproxGlass)
                } label: {
                    IconButtonLabel(systemName: "ellipsis")
                }
                .menuStyle(.borderlessButton)
                .menuIndicator(.hidden)
                .fixedSize()
                .disabled(model.isBusy)
                .accessibilityLabel("更多操作")
                .help("更多操作")
            }
        }
    }

    /// 小号应用标志：品牌橙圆角方块 + 白色盾牌
    private var appMark: some View {
        Image(systemName: "shield.lefthalf.filled")
            .font(theme.typography.iconMark)
            .foregroundStyle(.white)
            .frame(width: theme.layout.appMarkSize, height: theme.layout.appMarkSize)
            .background(
                RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                    .fill(theme.colors.accent)
            )
            .accessibilityHidden(true)
    }
}

// MARK: - 左侧主状态面板

struct HeroPanel: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme

    private var snap: StatusSnapshot? { model.snapshot }

    var body: some View {
        VStack(spacing: theme.spacing.md) {
            if let snap {
                statusMark(snap)

                VStack(spacing: theme.spacing.xxs) {
                    Text(snap.conclusionTitle)
                        .font(theme.typography.pageTitle)
                        .foregroundStyle(theme.colors.labelPrimary)
                    Text(snap.conclusionSubtitle)
                        .font(theme.typography.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                }

                HStack(spacing: theme.spacing.xs) {
                    TagLabel(text: snap.modeTitle, systemImage: "shield.lefthalf.filled")
                    if let days = snap.delayDays {
                        TagLabel(text: "延迟 \(days) 天", systemImage: "clock")
                    }
                }

                Rectangle()
                    .fill(theme.colors.separator)
                    .frame(height: theme.border.hairline)
                    .padding(.vertical, theme.spacing.xxs)

                VStack(alignment: .leading, spacing: theme.spacing.xs) {
                    infoRow("策略", snap.modeTitle)
                    infoRow("延迟层", snap.delayDays.map { "生效 · \($0) 天" } ?? "未生效")
                    infoRow("小红点压制", snap.badgeSuppressed ? "已生效" : "未生效")
                    infoRow("定期复查", snap.watchInstalled ? "已启用" : "未启用")
                    if let last = model.lastRefresh {
                        infoRow("刷新时间", last.formatted(date: .omitted, time: .shortened))
                    }
                }

                Panel(padding: theme.spacing.md) {
                    VStack(alignment: .leading, spacing: theme.spacing.xxs) {
                        HStack(spacing: theme.spacing.xxs) {
                            Image(systemName: "info.circle")
                                .font(theme.typography.iconSmall)
                            Text("说明")
                                .font(theme.typography.captionSemibold)
                        }
                        .foregroundStyle(theme.colors.labelSecondary)
                        Text(hintText(snap))
                            .font(theme.typography.callout)
                            .foregroundStyle(theme.colors.labelSecondary)
                            .lineSpacing(theme.typography.bodyLineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }

                Spacer(minLength: theme.spacing.sm)

                VStack(spacing: theme.spacing.compactItem) {
                    if snap.deferralInstalled {
                        Button {
                            model.showRestoreConfirm = true
                        } label: {
                            Label("恢复系统更新", systemImage: "arrow.uturn.backward")
                        }
                        .buttonStyle(GlassButtonStyle(role: .destructive, fullWidth: true))
                        .disabled(model.isBusy)
                    } else {
                        Button {
                            Task { await model.run(.majorOnly(days: model.selectedDelay)) }
                        } label: {
                            Label("只屏蔽大版本（推荐）", systemImage: "shield.lefthalf.filled")
                        }
                        .buttonStyle(GlassProminentButtonStyle(fullWidth: true))
                        .disabled(model.isBusy)

                        Button {
                            model.showBlockConfirm = true
                        } label: {
                            Label("全部屏蔽更新", systemImage: "shield.slash.fill")
                        }
                        .buttonStyle(GlassButtonStyle(fullWidth: true))
                        .disabled(model.isBusy)
                    }
                }

                HStack(spacing: theme.spacing.xxs) {
                    Image(systemName: "lock.fill")
                        .font(theme.typography.iconSmall)
                    Text("修改系统设置时需管理员授权")
                        .font(theme.typography.caption)
                }
                .foregroundStyle(theme.colors.labelSecondary)
            } else {
                Spacer()
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.colors.accent)
                Text("正在读取状态…")
                    .font(theme.typography.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
                Spacer()
            }
        }
        .padding(theme.card.padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .cardSurface()
    }

    private func statusMark(_ snap: StatusSnapshot) -> some View {
        let color = statusColor(for: snap.conclusion)
        return ZStack {
            Circle().fill(color.opacity(theme.opacity.statusFill))
            Circle().strokeBorder(color.opacity(theme.opacity.pressedSecondary), lineWidth: theme.border.hairline)
            Image(systemName: symbolName(for: snap.conclusion))
                .font(theme.typography.iconLarge)
                .foregroundStyle(color)
        }
        .frame(width: theme.layout.statusMarkSize, height: theme.layout.statusMarkSize)
    }

    private func statusColor(for conclusion: Conclusion) -> Color {
        switch conclusion {
        case .effective: return theme.colors.success
        case .degraded: return theme.colors.warning
        case .inactive: return theme.colors.destructive
        }
    }

    private func symbolName(for conclusion: Conclusion) -> String {
        switch conclusion {
        case .effective: return "checkmark.shield.fill"
        case .degraded: return "shield.lefthalf.filled"
        case .inactive: return "exclamationmark.shield.fill"
        }
    }

    private func infoRow(_ key: String, _ value: String) -> some View {
        HStack(spacing: theme.spacing.sm) {
            Text(key)
                .font(theme.typography.callout)
                .foregroundStyle(theme.colors.labelSecondary)
            Spacer(minLength: theme.spacing.sm)
            Text(value)
                .font(theme.typography.bodyMedium)
                .foregroundStyle(theme.colors.labelPrimary)
        }
    }

    private func hintText(_ snap: StatusSnapshot) -> String {
        guard snap.deferralInstalled else {
            return "尚未应用屏蔽。选择「只屏蔽大版本」可在保留安全更新的同时阻止大版本升级。"
        }
        let isFullBlock = snap.recordedMode == "block" || snap.modeTitle.contains("全部")
        let base = isFullBlock
            ? "全部更新通道已屏蔽，恢复后会重新接收系统更新。"
            : "仅压制大版本升级，次要更新与安全更新照常可用。"
        if let days = snap.delayDays {
            return base + "当前延迟 \(days) 天，可在右侧切换。"
        }
        return base
    }
}

// MARK: - 保护策略

struct StrategyPanel: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme

    private var columns: [GridItem] {
        [
            GridItem(.flexible(), spacing: theme.spacing.item),
            GridItem(.flexible(), spacing: theme.spacing.item)
        ]
    }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.item) {
                HStack(alignment: .center, spacing: theme.spacing.item) {
                    SectionHeader(title: "保护策略", icon: "slider.horizontal.3")
                    Spacer()
                    HStack(spacing: theme.spacing.xs) {
                        Text("延迟")
                            .font(theme.typography.callout)
                            .foregroundStyle(theme.colors.labelSecondary)
                        GlassSegmentedControl(
                            options: AppModel.delayPresets.map { .init(value: $0.days, label: $0.label) },
                            selection: $model.selectedDelay
                        )
                        .frame(width: theme.layout.delayPickerWidth)
                    }
                }

                LazyVGrid(columns: columns, spacing: theme.spacing.item) {
                    ActionTile(
                        icon: "shield.lefthalf.filled",
                        title: "只屏蔽大版本",
                        caption: "压制大版本升级，次要 / 安全更新照常",
                        tint: theme.colors.accent,
                        badge: "推荐"
                    ) {
                        Task { await model.run(.majorOnly(days: model.selectedDelay)) }
                    }

                    ActionTile(
                        icon: "shield.slash.fill",
                        title: "全部屏蔽更新",
                        caption: "额外写入 hosts，拦截更新服务器",
                        tint: theme.colors.blue,
                        badge: nil
                    ) {
                        model.showBlockConfirm = true
                    }

                    ActionTile(
                        icon: "sparkles",
                        title: "清除更新小红点",
                        caption: "清除系统设置角标与更新缓存，立即去掉 Dock 红点",
                        tint: theme.colors.purple,
                        badge: nil
                    ) {
                        Task { await model.run(.badge) }
                    }

                    ActionTile(
                        icon: "arrow.uturn.backward.circle.fill",
                        title: "恢复系统更新",
                        caption: "还原到改动前的原始状态",
                        tint: theme.colors.destructive,
                        badge: nil
                    ) {
                        model.showRestoreConfirm = true
                    }
                }
                .disabled(model.isBusy)
                .opacity(model.isBusy ? theme.opacity.disabled : theme.opacity.full)
            }
        }
    }
}

struct ActionTile: View {
    let icon: String
    let title: String
    let caption: String
    let tint: Color
    let badge: String?
    let action: () -> Void

    @Environment(\.appTheme) private var theme
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(alignment: .top, spacing: theme.spacing.md) {
                Image(systemName: icon)
                    .font(theme.typography.icon)
                    .foregroundStyle(tint)
                    .frame(width: theme.layout.actionIconSize, height: theme.layout.actionIconSize)
                    .background(
                        RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                            .fill(theme.colors.fillSubtle)
                    )

                VStack(alignment: .leading, spacing: theme.spacing.xxs) {
                    HStack(spacing: theme.spacing.xs) {
                        Text(title)
                            .font(theme.typography.bodySemibold)
                            .foregroundStyle(theme.colors.labelPrimary)
                        if let badge {
                            TagLabel(text: badge, tint: theme.colors.accent)
                        }
                    }
                    Text(caption)
                        .font(theme.typography.caption)
                        .foregroundStyle(theme.colors.labelSecondary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Spacer(minLength: 0)
            }
            .padding(theme.spacing.md)
            .frame(maxWidth: .infinity, minHeight: theme.layout.actionTileMinHeight, alignment: .topLeading)
            .background {
                let shape = RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                shape
                    .fill(hovering ? theme.colors.fillHover : theme.colors.fillSubtle)
                    .overlay(shape.strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
                    .shadow(
                        color: hovering ? theme.shadow.card.color : .clear,
                        radius: theme.shadow.card.radius,
                        x: theme.shadow.card.x,
                        y: theme.shadow.card.y
                    )
            }
            .contentShape(RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .animation(theme.motion.quick, value: hovering)
    }
}

// MARK: - 防护层状态

struct LayersPanel: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.item) {
                SectionHeader(title: "防护层状态", icon: "square.3.layers.3d")

                if let snap = model.snapshot {
                    HStack(alignment: .top, spacing: theme.spacing.item) {
                        LayerCard(
                            icon: "doc.text.fill",
                            title: "托管偏好层",
                            state: snap.deferralInstalled ? "生效 · 延迟 \(snap.delayDays ?? 0) 天" : "未生效",
                            detail: "小红点压制：\(snap.badgeSuppressed ? "已开启" : "未开启") · plist \(snap.managed.count)/3",
                            tint: snap.deferralInstalled ? theme.colors.success : theme.colors.labelSecondary,
                            actionTitle: nil,
                            action: nil
                        )

                        LayerCard(
                            icon: "network",
                            title: "hosts 拦截层",
                            state: snap.hostsStateTitle,
                            detail: snap.hostsStateDetail + switchHostsNote(snap),
                            tint: hostsTint(snap),
                            actionTitle: nil,
                            action: nil
                        )

                        LayerCard(
                            icon: "clock.arrow.circlepath",
                            title: "定期复查",
                            state: snap.watchInstalled ? "已启用" : "未启用",
                            detail: "每小时自动检查并修复异常",
                            tint: snap.watchInstalled ? theme.colors.success : theme.colors.labelSecondary,
                            actionTitle: snap.watchInstalled ? "停用" : "启用",
                            action: {
                                Task {
                                    await model.run(snap.watchInstalled ? .watchUninstall : .watchInstall)
                                }
                            }
                        )
                    }
                    .disabled(model.isBusy)
                } else {
                    Text("正在读取…")
                        .font(theme.typography.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
            }
        }
    }

    private func hostsTint(_ snap: StatusSnapshot) -> Color {
        switch snap.hostsPosition {
        case .before: return snap.hostsEffective ? theme.colors.success : theme.colors.warning
        case .after: return theme.colors.warning
        case .none: return theme.colors.labelSecondary
        }
    }

    private func switchHostsNote(_ snap: StatusSnapshot) -> String {
        guard snap.switchHostsPresent else { return "" }
        return " · 检测到 SwitchHosts（\(snap.switchHostsMode)）"
    }
}

struct LayerCard: View {
    let icon: String
    let title: String
    let state: String
    let detail: String
    let tint: Color
    let actionTitle: String?
    let action: (() -> Void)?

    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xs) {
            HStack(spacing: theme.spacing.xs) {
                Image(systemName: icon)
                    .font(theme.typography.iconSmall)
                    .foregroundStyle(tint)
                    .frame(width: theme.layout.layerIconSize, height: theme.layout.layerIconSize)
                    .background(
                        RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                            .fill(theme.colors.fillSubtle)
                    )

                Text(title)
                    .font(theme.typography.caption)
                    .foregroundStyle(theme.colors.labelSecondary)
                Spacer(minLength: 0)
            }

            HStack(spacing: theme.spacing.xs) {
                Circle()
                    .fill(tint)
                    .frame(width: theme.tag.dotSize, height: theme.tag.dotSize)
                Text(state)
                    .font(theme.typography.bodySemibold)
                    .foregroundStyle(theme.colors.labelPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Text(detail)
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)

            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(GlassButtonStyle(compact: true))
                    .padding(.top, theme.spacing.xxs)
            }
        }
        .padding(theme.spacing.md)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .panelSurface()
    }
}

// MARK: - Adobe 遥测屏蔽

struct AdobePanel: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme

    private var snap: StatusSnapshot? { model.snapshot }

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.item) {
                HStack(spacing: theme.spacing.compactItem) {
                    SectionHeader(title: "Adobe 遥测屏蔽", icon: "bolt.slash.fill")
                    Spacer()
                    if let snap {
                        TagLabel(text: snap.adobeTitle, tint: stateColor(snap))
                    }
                }

                if let snap {
                    Panel(padding: theme.spacing.md) {
                        HStack(alignment: .center, spacing: theme.spacing.item) {
                            VStack(alignment: .leading, spacing: theme.spacing.xxs) {
                                Text(snap.adobeDetail)
                                    .font(theme.typography.callout)
                                    .foregroundStyle(theme.colors.labelSecondary)
                                    .lineSpacing(theme.typography.bodyLineSpacing)
                                    .fixedSize(horizontal: false, vertical: true)
                                if let updated = snap.adobeCacheUpdated {
                                    Text("列表缓存更新于 " + updated.formatted(date: .abbreviated, time: .shortened))
                                        .font(theme.typography.caption)
                                        .foregroundStyle(theme.colors.labelSecondary)
                                }
                                HStack(spacing: theme.spacing.xxs) {
                                    Image(systemName: "link")
                                        .font(theme.typography.iconSmall)
                                    Text(model.adobeListURL == AdobeBlocklist.defaultListURL ? "清单地址：\(model.adobeListURL)（默认）" : "清单地址：\(model.adobeListURL)")
                                        .font(theme.typography.monoSmall)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                }
                                .foregroundStyle(theme.colors.labelSecondary)
                                .help("可在右上角「Adobe 清单地址」中修改或恢复默认")
                            }

                            Spacer(minLength: theme.spacing.sm)

                            HStack(spacing: theme.spacing.sm) {
                                Button {
                                    Task { await model.run(.adobeApply(url: model.adobeListURL)) }
                                } label: {
                                    Label("应用 / 更新", systemImage: "arrow.down.circle")
                                }
                                .buttonStyle(GlassButtonStyle(compact: true))
                                .disabled(model.isBusy)
                                .help("下载 macwk 列表，把 hosts 中缺失的域名以 0.0.0.0 写入 mublock 托管块")

                                if snap.adobeManagedEntries > 0 {
                                    Button("移除") {
                                        Task { await model.run(.adobeRemove) }
                                    }
                                    .buttonStyle(GlassButtonStyle(role: .borderless, compact: true))
                                    .disabled(model.isBusy)
                                    .help("只移除 mublock 写入的 Adobe 托管块，其它工具写入的条目保持不变")
                                }

                                if snap.adobeBlockedTotal > 0 {
                                    Button("恢复正常") {
                                        model.showAdobeRestoreConfirm = true
                                    }
                                    .buttonStyle(GlassButtonStyle(role: .destructive, compact: true))
                                    .disabled(model.isBusy)
                                    .help("解除 hosts 中所有 Adobe 遥测域名的拦截（含其它工具写入的条目），恢复 Adobe 服务正常联网")
                                }
                            }
                            .fixedSize()
                        }
                    }
                } else {
                    Text("正在读取…")
                        .font(theme.typography.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
            }
        }
    }

    private func stateColor(_ snap: StatusSnapshot) -> Color {
        if snap.adobeBlockedTotal > 0 {
            if let total = snap.adobeCachedTotal, total > 0, snap.adobeBlockedTotal < total {
                return theme.colors.warning
            }
            return theme.colors.success
        }
        return theme.colors.labelSecondary
    }
}

// MARK: - 系统域偏好

struct FlagsPanel: View {
    let snapshot: StatusSnapshot?
    @Environment(\.appTheme) private var theme

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.compactItem) {
                HStack(alignment: .firstTextBaseline) {
                    SectionHeader(title: "系统域偏好", icon: "gearshape.fill")
                    Spacer()
                    Text(MBConstants.suDomain)
                        .font(theme.typography.monoSmall)
                        .foregroundStyle(theme.colors.labelSecondary)
                }

                if let snapshot {
                    VStack(spacing: 0) {
                        ForEach(Array(snapshot.flags.enumerated()), id: \.element.id) { index, flag in
                            flagRow(flag)
                            if index < snapshot.flags.count - 1 {
                                Rectangle()
                                    .fill(theme.colors.separator)
                                    .frame(height: theme.border.hairline)
                            }
                        }
                    }
                } else {
                    Text("正在读取…")
                        .font(theme.typography.callout)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
            }
        }
    }

    private func flagRow(_ flag: FlagState) -> some View {
        HStack(spacing: theme.spacing.sm) {
            Text(flag.label)
                .font(theme.typography.bodyMedium)
                .foregroundStyle(theme.colors.labelPrimary)
            Text(flag.flag)
                .font(theme.typography.monoSmall)
                .foregroundStyle(theme.colors.labelTertiary)
            Spacer(minLength: theme.spacing.sm)
            statusPill(flag)
        }
        .padding(.vertical, theme.spacing.xs)
    }

    private func statusPill(_ flag: FlagState) -> some View {
        let text: String
        let color: Color
        switch flag.boolValue {
        case .some(true):
            text = "开启"
            color = theme.colors.success
        case .some(false):
            text = "关闭"
            color = theme.colors.labelSecondary
        case .none:
            text = "未设置"
            color = theme.colors.warning
        }
        return TagLabel(text: text, tint: color)
    }
}

// MARK: - 操作日志

struct LogPanel: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    @Environment(\.flatSnapshotRender) private var flatSnapshotRender

    var body: some View {
        Card {
            VStack(alignment: .leading, spacing: theme.spacing.item) {
                HStack(spacing: theme.spacing.sm) {
                    SectionHeader(title: "操作日志", icon: "terminal.fill")
                    Spacer()
                    if model.isBusy {
                        HStack(spacing: theme.spacing.xs) {
                            ProgressView()
                                .controlSize(.mini)
                                .tint(theme.colors.accent)
                            Text("正在执行：\(model.busyLabel)")
                                .font(theme.typography.caption)
                                .foregroundStyle(theme.colors.labelSecondary)
                        }
                    }
                    Button("清空") { model.clearLog() }
                        .buttonStyle(GlassButtonStyle(role: .borderless, compact: true))
                        .disabled(model.isBusy || model.log.isEmpty)
                }

                if flatSnapshotRender {
                    logRows
                        .frame(height: theme.layout.logHeight, alignment: .top)
                        .panelSurface()
                } else {
                    ScrollViewReader { proxy in
                        ScrollView(.vertical, showsIndicators: true) {
                            logRows
                        }
                        .frame(height: theme.layout.logHeight)
                        .panelSurface()
                        .onChange(of: model.log.count) { _, _ in
                            if let last = model.log.last {
                                withAnimation(theme.motion.quick) {
                                    proxy.scrollTo(last.id, anchor: .bottom)
                                }
                            }
                        }
                    }
                }
            }
        }
    }

    private var logRows: some View {
        LazyVStack(alignment: .leading, spacing: theme.spacing.xxs) {
            ForEach(model.log) { entry in
                LogRow(entry: entry).id(entry.id)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(theme.spacing.md)
    }
}

struct LogRow: View {
    let entry: LogEntry
    @Environment(\.appTheme) private var theme

    private static let timeFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateFormat = "HH:mm:ss"
        return formatter
    }()

    var body: some View {
        HStack(alignment: .top, spacing: theme.spacing.compactItem) {
            Text(Self.timeFormatter.string(from: entry.date))
                .font(theme.typography.monoSmall)
                .foregroundStyle(theme.colors.labelTertiary)
            Circle()
                .fill(levelColor)
                .frame(width: theme.tag.dotSize, height: theme.tag.dotSize)
                .padding(.top, theme.spacing.xxs)
            Text(entry.text)
                .font(entry.level == .command ? theme.typography.monoStrong : theme.typography.mono)
                .foregroundStyle(theme.colors.labelPrimary)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
    }

    private var levelColor: Color {
        switch entry.level {
        case .command: return theme.colors.accent
        case .info: return theme.colors.labelSecondary
        case .success: return theme.colors.success
        case .warning: return theme.colors.warning
        case .error: return theme.colors.destructive
        }
    }
}

// MARK: - 弹层容器（hosts 清单 / Adobe 清单地址设置）

struct ModalOverlay<Content: View>: View {
    let onDismiss: () -> Void
    let content: Content
    @Environment(\.appTheme) private var theme

    init(onDismiss: @escaping () -> Void, @ViewBuilder content: () -> Content) {
        self.onDismiss = onDismiss
        self.content = content()
    }

    var body: some View {
        ZStack {
            theme.colors.scrim
                .ignoresSafeArea()
                .onTapGesture(perform: onDismiss)

            content
                .background {
                    let shape = RoundedRectangle(cornerRadius: theme.radius.xl, style: .continuous)
                    shape
                        .fill(theme.colors.surface)
                        .overlay(shape.strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
                        .shadow(
                            color: theme.shadow.overlay.color,
                            radius: theme.shadow.overlay.radius,
                            x: theme.shadow.overlay.x,
                            y: theme.shadow.overlay.y
                        )
                }
        }
        .transition(.opacity)
    }
}

struct HostsSheet: View {
    @Bindable var model: AppModel
    @Environment(\.appTheme) private var theme
    @Environment(\.flatSnapshotRender) private var flatSnapshotRender

    private var lines: [String] { model.hostsLines }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.item) {
            header

            HStack(spacing: theme.spacing.xs) {
                TagLabel(text: "共 \(lines.count) 行", systemImage: "list.number", tint: theme.colors.accent)
                TagLabel(
                    text: model.hostsHasUpdateBlock ? "更新屏蔽块在位" : "更新屏蔽块未写入",
                    systemImage: "shield.lefthalf.filled",
                    tint: model.hostsHasUpdateBlock ? theme.colors.success : theme.colors.labelSecondary
                )
                if let snap = model.snapshot {
                    TagLabel(
                        text: "Adobe 托管 \(snap.adobeManagedEntries) 条",
                        systemImage: "shippingbox.fill",
                        tint: snap.adobeManagedEntries > 0 ? theme.colors.accent : theme.colors.labelSecondary
                    )
                    TagLabel(
                        text: "Adobe 拦截 \(snap.adobeBlockedTotal) 条",
                        systemImage: "bolt.slash.fill",
                        tint: snap.adobeBlockedTotal > 0 ? theme.colors.warning : theme.colors.labelSecondary
                    )
                }
                Spacer(minLength: 0)
            }

            content

            footer
        }
        .padding(theme.spacing.xl)
        .frame(width: theme.layout.hostsSheetWidth, height: theme.layout.hostsSheetHeight)
    }

    private var header: some View {
        PageHeader(
            title: "hosts 清单",
            subtitle: "\(MBConstants.hostsFile) · 只读预览",
            icon: "doc.text.fill",
            subtitleFont: theme.typography.mono
        ) {
            HStack(spacing: theme.spacing.compactItem) {
                if model.hostsLoading {
                    ProgressView()
                        .controlSize(.small)
                        .tint(theme.colors.accent)
                }

                Button {
                    model.reloadHosts()
                } label: {
                    Image(systemName: "arrow.clockwise")
                }
                .buttonStyle(GlassIconButtonStyle())
                .disabled(model.hostsLoading)
                .accessibilityLabel("重新读取 /etc/hosts")
                .help("重新读取 /etc/hosts")

                Button {
                    model.closeHostsSheet()
                } label: {
                    Image(systemName: "xmark")
                }
                .buttonStyle(GlassIconButtonStyle())
                .accessibilityLabel("关闭")
                .help("关闭")
            }
        }
    }

    @ViewBuilder
    private var content: some View {
        if model.hostsLoading && model.hostsText == nil {
            VStack(spacing: theme.spacing.sm) {
                ProgressView()
                    .controlSize(.small)
                    .tint(theme.colors.accent)
                Text("正在读取 hosts…")
                    .font(theme.typography.callout)
                    .foregroundStyle(theme.colors.labelSecondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .panelSurface()
        } else if let error = model.hostsError, model.hostsText == nil {
            EmptyStateView(
                systemImage: "exclamationmark.triangle.fill",
                title: "读取 hosts 失败",
                message: error
            )
            .panelSurface()
        } else if flatSnapshotRender {
            codeRows
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .panelSurface()
        } else {
            ScrollView(.vertical, showsIndicators: true) {
                codeRows
            }
            .panelSurface()
        }
    }

    private var codeRows: some View {
        LazyVStack(alignment: .leading, spacing: theme.layout.hostsLineSpacing) {
            ForEach(Array(lines.enumerated()), id: \.offset) { index, line in
                HStack(alignment: .firstTextBaseline, spacing: theme.spacing.sm) {
                    Text(String(index + 1))
                        .font(theme.typography.monoSmall)
                        .foregroundStyle(theme.colors.labelTertiary)
                        .frame(width: theme.layout.hostsLineNumberWidth, alignment: .trailing)
                    Text(line.isEmpty ? " " : line)
                        .font(isMarkerLine(line) ? theme.typography.monoStrong : theme.typography.mono)
                        .foregroundStyle(lineColor(line))
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .padding(theme.layout.hostsCodePadding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
    }

    private var footer: some View {
        HStack(spacing: theme.spacing.compactItem) {
            Button {
                model.openHostsInTextEdit()
            } label: {
                Label("在文本编辑中打开", systemImage: "square.and.pencil")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .help("用系统「文本编辑」打开 /etc/hosts（保存时需管理员授权）")

            Button {
                model.revealHostsInFinder()
            } label: {
                Label("在访达中显示", systemImage: "folder")
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .help("在访达中定位 /private/etc/hosts")

            Spacer()

            Button {
                model.requestHostsResetDefaults()
            } label: {
                Label("hosts 恢复默认", systemImage: "arrow.counterclockwise")
            }
            .buttonStyle(GlassButtonStyle(role: .destructive, compact: true))
            .help("把 /etc/hosts 重置为 macOS 默认内容，移除所有工具写入的屏蔽条目（含其它应用；写入前自动备份）")

            Button("关闭") {
                model.closeHostsSheet()
            }
            .buttonStyle(GlassButtonStyle(compact: true))
            .keyboardShortcut(.cancelAction)
        }
    }

    private func isMarkerLine(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        return trimmed.contains(MBConstants.hostsBegin)
            || trimmed.contains(MBConstants.hostsEnd)
            || trimmed.contains(AdobeBlocklist.blockBegin)
            || trimmed.contains(AdobeBlocklist.blockEnd)
    }

    private func lineColor(_ line: String) -> Color {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty { return theme.colors.labelSecondary }
        if isMarkerLine(line) { return theme.colors.labelPrimary }
        if trimmed.hasPrefix("#") { return theme.colors.labelSecondary }
        return theme.colors.labelPrimary
    }
}

struct AdobeSettingsSheet: View {
    @Bindable var model: AppModel
    @FocusState private var urlFocused: Bool
    @Environment(\.appTheme) private var theme

    private var trimmedDraft: String {
        model.adobeURLDraft.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private var isDefaultDraft: Bool {
        trimmedDraft == AdobeBlocklist.defaultListURL
    }

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.item) {
            PageHeader(
                title: "设置 Adobe 清单地址",
                subtitle: "下载 Adobe 遥测域名列表时使用的地址",
                icon: "link"
            ) {
                EmptyView()
            }

            Panel(padding: theme.spacing.md) {
                VStack(alignment: .leading, spacing: theme.spacing.xs) {
                    HStack {
                        Text("清单地址")
                            .font(theme.typography.captionSemibold)
                            .foregroundStyle(theme.colors.labelSecondary)
                        Spacer()
                        TagLabel(
                            text: isDefaultDraft ? "默认地址" : "自定义地址",
                            tint: isDefaultDraft ? theme.colors.labelSecondary : theme.colors.accent
                        )
                    }

                    TextField(AdobeBlocklist.defaultListURL, text: $model.adobeURLDraft)
                        .textFieldStyle(.plain)
                        .font(theme.typography.textField)
                        .foregroundStyle(theme.colors.labelPrimary)
                        .focused($urlFocused)
                        .padding(.horizontal, theme.textField.paddingH)
                        .padding(.vertical, theme.textField.paddingV)
                        .background {
                            let shape = RoundedRectangle(cornerRadius: theme.textField.radius, style: .continuous)
                            shape
                                .fill(theme.colors.surface)
                                .overlay(
                                    shape.strokeBorder(
                                        urlFocused ? theme.colors.accent : theme.colors.hairline,
                                        lineWidth: urlFocused ? theme.textField.focusBorderWidth : theme.textField.borderWidth
                                    )
                                )
                        }
                        .onSubmit { model.saveAdobeSettings() }
                        .onChange(of: model.adobeURLDraft) { _, _ in
                            model.adobeURLError = nil
                        }

                    if let error = model.adobeURLError {
                        ErrorBanner(message: error)
                    } else {
                        Text("默认：\(AdobeBlocklist.defaultListURL) · 支持 http / https 链接，可填写自建镜像或其它托管列表；保存后「应用 / 更新」与「恢复正常」都会使用该地址。")
                            .font(theme.typography.caption)
                            .foregroundStyle(theme.colors.labelSecondary)
                            .lineSpacing(theme.typography.bodyLineSpacing)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }

            HStack(spacing: theme.spacing.compactItem) {
                Button("全部恢复默认") {
                    model.requestResetAllDefaults()
                }
                .buttonStyle(GlassButtonStyle(compact: true))
                .help("把 mublock 写入的 Apple 更新屏蔽、Adobe 托管块与应用设置恢复默认（不改其它应用的 hosts 修改）")

                Spacer()

                Button("取消") {
                    model.closeAdobeSettings()
                }
                .buttonStyle(GlassButtonStyle(role: .borderless, compact: true))
                .keyboardShortcut(.cancelAction)

                Button("保存") {
                    model.saveAdobeSettings()
                }
                .buttonStyle(GlassButtonStyle(role: .prominent, compact: true))
                .keyboardShortcut(.defaultAction)
            }

            Text("「全部恢复默认」只撤销 mublock 自身写入的 Apple 更新屏蔽与 Adobe 托管块（其它应用的 hosts 修改保持不变），停用定期复查，并把 Adobe 清单地址、延迟档位与对照调试选项恢复默认；需要管理员授权。要把 hosts 彻底恢复为 macOS 默认内容，请到「hosts 清单」点「hosts 恢复默认」。")
                .font(theme.typography.caption)
                .foregroundStyle(theme.colors.labelSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(theme.spacing.xl)
        .frame(width: theme.layout.adobeSheetWidth)
        .onAppear { urlFocused = true }
    }
}

// MARK: - Toast

struct ToastView: View {
    let toast: ToastMessage
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.compactItem) {
            Image(systemName: icon)
                .font(theme.typography.icon)
                .foregroundStyle(color)
            Text(toast.text)
                .font(theme.typography.bodyMedium)
                .foregroundStyle(theme.colors.labelPrimary)
        }
        .padding(.horizontal, theme.spacing.lg)
        .padding(.vertical, theme.spacing.sm)
        .cardSurface(elevated: true)
    }

    private var color: Color {
        switch toast.style {
        case .success: return theme.colors.success
        case .warning: return theme.colors.warning
        case .error: return theme.colors.destructive
        case .info: return theme.colors.accent
        }
    }

    private var icon: String {
        switch toast.style {
        case .success: return "checkmark.circle.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .error: return "xmark.octagon.fill"
        case .info: return "info.circle.fill"
        }
    }
}

// MARK: - 背景

struct AppBackground: View {
    @Environment(\.appTheme) private var theme

    var body: some View {
        theme.colors.background
            .ignoresSafeArea()
    }
}

#Preview {
    ContentView(model: AppModel())
        .frame(width: 1080, height: 760)
        .environment(\.appTheme, .system)
}
