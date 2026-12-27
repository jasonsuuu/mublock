import SwiftUI

// MARK: - 卡片与面板表面

struct CardSurfaceModifier: ViewModifier {
    var elevated: Bool = false
    @Environment(\.appTheme) private var theme
    @Environment(\.forceApproxGlass) private var plainCards
    @State private var hovering = false

    @ViewBuilder
    func body(content: Content) -> some View {
        let radius = theme.card.radius
        if #available(macOS 26.0, *), !plainCards {
            content.glassEffect(.regular, in: RoundedRectangle(cornerRadius: radius, style: .continuous))
        } else {
            content
                .background {
                    let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
                    shape.fill(theme.colors.surface)
                        .overlay(shape.strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
                        .shadow(
                            color: (elevated || hovering) ? theme.shadow.card.color : .clear,
                            radius: theme.shadow.card.radius,
                            x: theme.shadow.card.x,
                            y: theme.shadow.card.y
                        )
                }
                .onHover { hovering = $0 }
                .animation(theme.motion.quick, value: hovering)
        }
    }
}

struct GlassCardModifier: ViewModifier {
    var elevated: Bool = false

    func body(content: Content) -> some View {
        content.modifier(CardSurfaceModifier(elevated: elevated))
    }
}

struct PanelSurfaceModifier: ViewModifier {
    var radius: CGFloat?
    @Environment(\.appTheme) private var theme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: radius ?? theme.card.innerRadius, style: .continuous)
        content.background {
            shape.fill(theme.colors.fillSubtle)
                .overlay(shape.strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
        }
    }
}

struct GlassGroupModifier: ViewModifier {
    let spacing: CGFloat
    @Environment(\.forceApproxGlass) private var plainCards

    @ViewBuilder
    func body(content: Content) -> some View {
        if #available(macOS 26.0, *), !plainCards {
            GlassEffectContainer(spacing: spacing) { content }
        } else {
            content
        }
    }
}

extension View {
    func cardSurface(elevated: Bool = false) -> some View {
        modifier(GlassCardModifier(elevated: elevated))
    }

    func panelSurface(radius: CGFloat? = nil) -> some View {
        modifier(PanelSurfaceModifier(radius: radius))
    }

    func glassGroup(spacing: CGFloat) -> some View {
        modifier(GlassGroupModifier(spacing: spacing))
    }
}

// MARK: - 容器组件

struct Card<Content: View>: View {
    @Environment(\.appTheme) private var theme
    var padding: CGFloat?
    let content: Content

    init(padding: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding ?? theme.card.padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .cardSurface()
    }
}

struct Panel<Content: View>: View {
    @Environment(\.appTheme) private var theme
    var padding: CGFloat
    let content: Content

    init(padding: CGFloat? = nil, @ViewBuilder content: () -> Content) {
        self.padding = padding ?? 0
        self.content = content()
    }

    var body: some View {
        content
            .padding(padding)
            .panelSurface()
    }
}

// MARK: - 标题与标题栏

struct SectionHeader: View {
    let title: String
    let icon: String
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xs) {
            Image(systemName: icon)
                .font(theme.typography.iconSmall)
                .foregroundStyle(theme.colors.accent)
            Text(title)
                .font(theme.typography.sectionTitle)
                .foregroundStyle(theme.colors.labelPrimary)
        }
    }
}

struct PageHeader<Trailing: View>: View {
    let title: String
    let subtitle: String
    var icon: String?
    var subtitleFont: Font?
    let trailing: Trailing
    @Environment(\.appTheme) private var theme

    init(
        title: String,
        subtitle: String,
        icon: String? = nil,
        subtitleFont: Font? = nil,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.subtitle = subtitle
        self.icon = icon
        self.subtitleFont = subtitleFont
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .center, spacing: theme.spacing.md) {
            if let icon {
                Image(systemName: icon)
                    .font(theme.typography.icon)
                    .foregroundStyle(theme.colors.accent)
                    .frame(width: theme.layout.sheetIconSize, height: theme.layout.sheetIconSize)
                    .background(
                        RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                            .fill(theme.colors.fillSubtle)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                            .strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline)
                    )
            }
            VStack(alignment: .leading, spacing: theme.pageHeader.titleSubtitleSpacing) {
                Text(title)
                    .font(theme.typography.pageTitle)
                    .foregroundStyle(theme.colors.labelPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(subtitle)
                    .font(subtitleFont ?? theme.typography.body)
                    .foregroundStyle(theme.colors.labelSecondary)
                    .lineLimit(2)
                    .truncationMode(.middle)
            }
            Spacer(minLength: theme.spacing.compactItem)
            trailing
        }
    }
}

// MARK: - 标签、徽标、错误横幅、空状态

struct TagLabel: View {
    let text: String
    var systemImage: String?
    var tint: Color?
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xxs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(theme.typography.iconSmall)
                    .foregroundStyle(tint ?? theme.colors.labelSecondary)
            } else if let tint {
                Circle()
                    .fill(tint)
                    .frame(width: theme.tag.dotSize, height: theme.tag.dotSize)
            }
            Text(text)
                .font(theme.tag.font)
                .foregroundStyle(theme.colors.labelPrimary)
                .lineLimit(1)
        }
        .padding(.horizontal, theme.tag.paddingH)
        .padding(.vertical, theme.tag.paddingV)
        .background(Capsule().fill(theme.colors.fillSubtle))
        .overlay(Capsule().strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
    }
}

struct ErrorBanner: View {
    let message: String
    var onDismiss: (() -> Void)?
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(alignment: .top, spacing: theme.spacing.compactItem) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(theme.typography.iconSmall)
                .foregroundStyle(theme.colors.destructive)
            Text(message)
                .font(theme.typography.callout)
                .foregroundStyle(theme.colors.labelPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
            if let onDismiss {
                Button {
                    onDismiss()
                } label: {
                    Image(systemName: "xmark")
                        .font(theme.typography.iconSmall)
                        .foregroundStyle(theme.colors.labelSecondary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("关闭提示")
            }
        }
        .padding(theme.alert.padding)
        .background(
            RoundedRectangle(cornerRadius: theme.alert.radius, style: .continuous)
                .fill(theme.colors.destructive.opacity(theme.opacity.subtleFill))
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.alert.radius, style: .continuous)
                .strokeBorder(theme.colors.destructive.opacity(theme.opacity.pressedSecondary), lineWidth: theme.alert.borderWidth)
        )
    }
}

struct EmptyStateView: View {
    let systemImage: String
    let title: String
    let message: String
    var actionTitle: String?
    var action: (() -> Void)?
    @Environment(\.appTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.item) {
            Image(systemName: systemImage)
                .font(theme.typography.iconLarge)
                .foregroundStyle(theme.colors.labelSecondary)
                .frame(width: theme.layout.emptyStateIconSize, height: theme.layout.emptyStateIconSize)
                .background(Circle().fill(theme.colors.fillSubtle))
                .overlay(Circle().strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
            Text(title)
                .font(theme.typography.sectionTitle)
                .foregroundStyle(theme.colors.labelPrimary)
            Text(message)
                .font(theme.typography.callout)
                .foregroundStyle(theme.colors.labelSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .buttonStyle(GlassButtonStyle(role: .secondary, compact: true))
            }
        }
        .padding(theme.spacing.xxl)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

// MARK: - 按钮样式

enum AppButtonRole {
    case prominent
    case secondary
    case borderless
    case destructive
}

struct GlassButtonStyle: ButtonStyle {
    var role: AppButtonRole = .secondary
    var compact: Bool = false
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, role: role, compact: compact, fullWidth: fullWidth)
    }
}

private struct GlassButtonBody: View {
    let configuration: ButtonStyleConfiguration
    let role: AppButtonRole
    let compact: Bool
    let fullWidth: Bool
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        configuration.label
            .font(compact ? theme.typography.buttonSmall : theme.typography.button)
            .foregroundStyle(foreground)
            .frame(maxWidth: fullWidth ? .infinity : nil)
            .padding(.vertical, compact ? theme.button.compactPaddingV : theme.button.paddingV)
            .padding(.horizontal, compact ? theme.button.compactPaddingH : theme.button.paddingH)
            .background(background)
            .contentShape(RoundedRectangle(cornerRadius: theme.button.radius, style: .continuous))
            .opacity(isEnabled ? theme.opacity.full : theme.opacity.disabled)
            .onHover { hovering = $0 }
            .animation(theme.motion.quick, value: hovering)
            .animation(theme.motion.quick, value: configuration.isPressed)
    }

    private var foreground: Color {
        switch role {
        case .prominent:
            return .white
        case .secondary:
            return theme.colors.labelPrimary
        case .borderless:
            return theme.colors.labelSecondary
        case .destructive:
            return theme.colors.destructive
        }
    }

    @ViewBuilder
    private var background: some View {
        let shape = RoundedRectangle(cornerRadius: theme.button.radius, style: .continuous)
        switch role {
        case .prominent:
            shape.fill(theme.colors.accent.opacity(configuration.isPressed ? 0.85 : (hovering ? 0.92 : 1)))
        case .secondary:
            shape.fill(fillColor)
                .overlay(shape.strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline))
        case .destructive:
            shape.fill(fillColor)
                .overlay(shape.strokeBorder(theme.colors.destructive.opacity(theme.opacity.pressedSecondary), lineWidth: theme.border.hairline))
        case .borderless:
            shape.fill(configuration.isPressed ? theme.colors.fillPressed : (hovering ? theme.colors.fillSubtle : .clear))
        }
    }

    private var fillColor: Color {
        if configuration.isPressed {
            return theme.colors.fillPressed
        }
        return hovering ? theme.colors.fillHover : theme.colors.fillSubtle
    }
}

struct GlassProminentButtonStyle: ButtonStyle {
    var compact: Bool = false
    var fullWidth: Bool = false

    func makeBody(configuration: Configuration) -> some View {
        GlassButtonBody(configuration: configuration, role: .prominent, compact: compact, fullWidth: fullWidth)
    }
}

struct IconButtonLabel: View {
    let systemName: String
    @Environment(\.appTheme) private var theme
    @State private var hovering = false

    var body: some View {
        Image(systemName: systemName)
            .font(theme.typography.icon)
            .foregroundStyle(theme.colors.labelSecondary)
            .frame(width: theme.layout.iconButtonSize, height: theme.layout.iconButtonSize)
            .background(Circle().fill(hovering ? theme.colors.fillSubtle : .clear))
            .contentShape(Circle())
            .onHover { hovering = $0 }
            .animation(theme.motion.quick, value: hovering)
    }
}

struct GlassIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        GlassIconButtonBody(configuration: configuration)
    }
}

private struct GlassIconButtonBody: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.appTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovering = false

    var body: some View {
        let shape = Circle()
        configuration.label
            .font(theme.typography.icon)
            .foregroundStyle(theme.colors.labelSecondary)
            .frame(width: theme.layout.iconButtonSize, height: theme.layout.iconButtonSize)
            .background(
                shape.fill(
                    configuration.isPressed
                        ? theme.colors.fillPressed
                        : (hovering ? theme.colors.fillSubtle : .clear)
                )
            )
            .contentShape(shape)
            .opacity(isEnabled ? theme.opacity.full : theme.opacity.disabled)
            .onHover { hovering = $0 }
            .animation(theme.motion.quick, value: hovering)
    }
}

// MARK: - 分段控件

struct GlassSegmentedControl<Value: Hashable>: View {
    struct Option: Identifiable {
        let value: Value
        let label: String
        var id: Value { value }
    }

    let options: [Option]
    @Binding var selection: Value
    @Namespace private var namespace
    @Environment(\.appTheme) private var theme

    var body: some View {
        HStack(spacing: 0) {
            ForEach(options) { option in
                Button {
                    withAnimation(theme.motion.quick) {
                        selection = option.value
                    }
                } label: {
                    Text(option.label)
                        .font(theme.typography.buttonSmall)
                        .foregroundStyle(selection == option.value ? theme.colors.labelPrimary : theme.colors.labelSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, theme.spacing.xs)
                        .padding(.horizontal, theme.spacing.xs)
                        .background {
                            if selection == option.value {
                                RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                                    .fill(theme.colors.surface)
                                    .overlay(
                                        RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                                            .strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline)
                                    )
                                    .matchedGeometryEffect(id: "segment", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(option.label)
                .accessibilityAddTraits(selection == option.value ? [.isSelected] : [])
                .accessibilityValue(selection == option.value ? "已选中" : "未选中")
            }
        }
        .padding(theme.spacing.xxs)
        .background(
            RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                .fill(theme.colors.fillSubtle)
        )
        .overlay(
            RoundedRectangle(cornerRadius: theme.radius.md, style: .continuous)
                .strokeBorder(theme.colors.hairline, lineWidth: theme.border.hairline)
        )
        .accessibilityElement(children: .contain)
        .accessibilityLabel("延迟天数")
    }
}
