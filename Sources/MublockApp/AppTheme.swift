import SwiftUI
import AppKit

// MARK: - 刻度 token

struct AppSpacing {
    let xxs: CGFloat = 4
    let xs: CGFloat = 6
    let sm: CGFloat = 8
    let md: CGFloat = 12
    let lg: CGFloat = 16
    let xl: CGFloat = 20
    let xxl: CGFloat = 24
    let xxxl: CGFloat = 32
    let huge: CGFloat = 40
    let massive: CGFloat = 48

    let screenEdge: CGFloat = 24
    let section: CGFloat = 20
    let item: CGFloat = 12
    let compactItem: CGFloat = 8
}

struct AppRadius {
    let md: CGFloat = 8
    let lg: CGFloat = 12
    let xl: CGFloat = 16
    let continuous: CGFloat = 20
}

struct AppBorder {
    let hairline: CGFloat = 1
}

struct AppOpacity {
    let full: Double = 1.0
    let disabled: Double = 0.45
    let subtleFill: Double = 0.06
    let hoverFill: Double = 0.10
    let pressedSecondary: Double = 0.16
    let statusFill: Double = 0.12
    let labelOnAccentSecondary: Double = 0.72
}

struct AppMotion {
    let quick: Animation = .easeOut(duration: 0.16)
}

struct AppTypography {
    let pageTitle: Font = .title2.weight(.semibold)
    let sectionTitle: Font = .headline
    let body: Font = .body
    let bodyMedium: Font = .body.weight(.medium)
    let bodySemibold: Font = .body.weight(.semibold)
    let callout: Font = .callout
    let caption: Font = .caption
    let captionSemibold: Font = .caption.weight(.semibold)
    let button: Font = .system(size: 13, weight: .medium)
    let buttonSmall: Font = .system(size: 12, weight: .medium)
    let tag: Font = .system(size: 10.5, weight: .semibold)
    let textField: Font = .system(size: 13, design: .monospaced)
    let mono: Font = .system(size: 11, design: .monospaced)
    let monoStrong: Font = .system(size: 11, weight: .semibold, design: .monospaced)
    let monoSmall: Font = .system(size: 10, design: .monospaced)
    let icon: Font = .system(size: 13, weight: .semibold)
    let iconSmall: Font = .system(size: 11, weight: .semibold)
    let iconMark: Font = .system(size: 15, weight: .semibold)
    let iconLarge: Font = .system(size: 30, weight: .semibold)
    let bodyLineSpacing: CGFloat = 2
}

struct AppShadow {
    let color: Color
    let radius: CGFloat
    let x: CGFloat
    let y: CGFloat
}

struct AppShadowTokens {
    let card = AppShadow(color: Color.black.opacity(0.06), radius: 12, x: 0, y: 4)
    let overlay = AppShadow(color: Color.black.opacity(0.16), radius: 24, x: 0, y: 10)
    let toast = AppShadow(color: Color.black.opacity(0.10), radius: 14, x: 0, y: 6)
}

struct AppCardTokens {
    let radius: CGFloat = 12
    let padding: CGFloat = 16
    let innerRadius: CGFloat = 8
}

struct AppButtonTokens {
    let radius: CGFloat = 8
    let paddingH: CGFloat = 16
    let paddingV: CGFloat = 8
    let compactPaddingH: CGFloat = 12
    let compactPaddingV: CGFloat = 6
}

struct AppTextFieldTokens {
    let radius: CGFloat = 8
    let paddingH: CGFloat = 12
    let paddingV: CGFloat = 8
    let borderWidth: CGFloat = 1
    let focusBorderWidth: CGFloat = 1.5
}

struct AppAlertTokens {
    let padding: CGFloat = 12
    let radius: CGFloat = 12
    let borderWidth: CGFloat = 1
}

struct AppTagTokens {
    let font: Font
    let paddingH: CGFloat = 8
    let paddingV: CGFloat = 4
    let dotSize: CGFloat = 6
}

struct AppPageHeaderTokens {
    let titleSubtitleSpacing: CGFloat = 4
}

struct AppLayout {
    let heroWidth: CGFloat = 280
    let windowDefaultWidth: CGFloat = 1060
    let windowDefaultHeight: CGFloat = 700
    let windowMinWidth: CGFloat = 940
    let windowMinHeight: CGFloat = 620
    let windowTopInset: CGFloat = 36
    let appMarkSize: CGFloat = 32
    let iconButtonSize: CGFloat = 28
    let statusMarkSize: CGFloat = 72
    let actionIconSize: CGFloat = 28
    let layerIconSize: CGFloat = 24
    let sheetIconSize: CGFloat = 32
    let emptyStateIconSize: CGFloat = 48
    let actionTileMinHeight: CGFloat = 64
    let delayPickerWidth: CGFloat = 168
    let logHeight: CGFloat = 140
    let hostsSheetWidth: CGFloat = 780
    let hostsSheetHeight: CGFloat = 524
    let adobeSheetWidth: CGFloat = 560
    let hostsLineNumberWidth: CGFloat = 42
    let hostsCodePadding: CGFloat = 8
    let hostsLineSpacing: CGFloat = 2
}

// MARK: - 颜色 token

struct AppColors {
    let accent: Color
    let destructive: Color
    let success: Color
    let blue: Color
    let purple: Color
    let teal: Color
    let warning: Color

    let labelPrimary: Color
    let labelSecondary: Color
    let labelTertiary: Color

    let background: Color
    let surface: Color
    let fillSubtle: Color
    let fillHover: Color
    let fillPressed: Color
    let hairline: Color
    let separator: Color
    let scrim: Color

    init(opacity: AppOpacity) {
        accent = Color(red: 0.90, green: 0.44, blue: 0.08)
        destructive = Color(red: 0.88, green: 0.26, blue: 0.22)
        success = Color(red: 0.16, green: 0.63, blue: 0.36)
        blue = Color(red: 0.21, green: 0.47, blue: 0.90)
        purple = Color(red: 0.52, green: 0.36, blue: 0.86)
        teal = Color(red: 0.09, green: 0.60, blue: 0.62)
        warning = Color(red: 0.72, green: 0.46, blue: 0.02)

        labelPrimary = Color.primary
        labelSecondary = Color.primary.opacity(0.78)
        labelTertiary = Color.primary.opacity(0.60)

        background = Color(nsColor: .windowBackgroundColor)
        surface = Color(nsColor: .controlBackgroundColor)

        fillSubtle = Color.primary.opacity(opacity.subtleFill)
        fillHover = Color.primary.opacity(opacity.hoverFill)
        fillPressed = Color.primary.opacity(opacity.pressedSecondary)

        hairline = appDynamicColor(
            light: NSColor.black.withAlphaComponent(0.07),
            dark: NSColor.white.withAlphaComponent(0.16)
        )
        separator = appDynamicColor(
            light: NSColor.black.withAlphaComponent(0.08),
            dark: NSColor.white.withAlphaComponent(0.18)
        )
        scrim = Color.black.opacity(0.18)
    }
}

private func appDynamicColor(light: NSColor, dark: NSColor) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
    })
}

// MARK: - AppTheme

/// 全应用唯一视觉 token 来源；视图只读 token，不写死颜色、间距、圆角、字号。
struct AppTheme {
    let colors: AppColors
    let spacing: AppSpacing
    let radius: AppRadius
    let border: AppBorder
    let opacity: AppOpacity
    let motion: AppMotion
    let typography: AppTypography
    let card: AppCardTokens
    let button: AppButtonTokens
    let textField: AppTextFieldTokens
    let alert: AppAlertTokens
    let tag: AppTagTokens
    let pageHeader: AppPageHeaderTokens
    let shadow: AppShadowTokens
    let layout: AppLayout

    init() {
        let opacity = AppOpacity()
        let typography = AppTypography()
        self.colors = AppColors(opacity: opacity)
        self.spacing = AppSpacing()
        self.radius = AppRadius()
        self.border = AppBorder()
        self.opacity = opacity
        self.motion = AppMotion()
        self.typography = typography
        self.card = AppCardTokens()
        self.button = AppButtonTokens()
        self.textField = AppTextFieldTokens()
        self.alert = AppAlertTokens()
        self.tag = AppTagTokens(font: typography.tag)
        self.pageHeader = AppPageHeaderTokens()
        self.shadow = AppShadowTokens()
        self.layout = AppLayout()
    }

    static let system = AppTheme()
}

private struct AppThemeKey: EnvironmentKey {
    static let defaultValue: AppTheme = .system
}

extension EnvironmentValues {
    var appTheme: AppTheme {
        get { self[AppThemeKey.self] }
        set { self[AppThemeKey.self] = newValue }
    }
}

// MARK: - 调试开关

private struct ForceApproxGlassKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 在 macOS 26 上也强制使用普通卡片（对照调试用）。
    var forceApproxGlass: Bool {
        get { self[ForceApproxGlassKey.self] }
        set { self[ForceApproxGlassKey.self] = newValue }
    }
}

private struct FlatSnapshotRenderKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// 离屏快照时展开滚动容器与 AppKit 控件（仅用于 ImageRenderer 调试）。
    var flatSnapshotRender: Bool {
        get { self[FlatSnapshotRenderKey.self] }
        set { self[FlatSnapshotRenderKey.self] = newValue }
    }
}

// MARK: - 窗口配置

/// 把 SwiftUI 窗口配置成系统浅色外观、透明标题栏、可拖动背景的样式。
struct WindowAccessor: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        let theme = AppTheme.system
        DispatchQueue.main.async {
            guard let window = view.window else { return }
            window.appearance = NSAppearance(named: .aqua)
            window.titlebarAppearsTransparent = true
            window.titleVisibility = .hidden
            window.isMovableByWindowBackground = true
            window.backgroundColor = NSColor.windowBackgroundColor
            window.isOpaque = true
            window.hasShadow = true
            window.minSize = NSSize(width: theme.layout.windowMinWidth, height: theme.layout.windowMinHeight)
        }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {}
}
