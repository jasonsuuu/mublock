// Mublock 应用图标渲染器
// 风格：纯白连续圆角底板 + 黑色线条画 —— 圆头粗线盾牌，内含两条圆头暂停竖线，寓意「阻断系统更新」
// 用法：scripts/make-icon.sh 会编译本文件并输出 1024 PNG 与 AppIcon.icns

import SwiftUI
import AppKit

// MARK: - 颜色与描边

private let ink = Color(red: 0.07, green: 0.07, blue: 0.07)
private let glyphStroke = StrokeStyle(lineWidth: 72, lineCap: .round, lineJoin: .round)

// MARK: - 盾牌轮廓

private struct ShieldShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
            CGPoint(x: rect.minX + x * w, y: rect.minY + y * h)
        }
        var path = Path()
        path.move(to: p(0.5, 0.015))
        path.addCurve(to: p(0.955, 0.155), control1: p(0.66, 0.10), control2: p(0.82, 0.14))
        path.addLine(to: p(0.955, 0.43))
        path.addCurve(to: p(0.5, 0.985), control1: p(0.955, 0.72), control2: p(0.80, 0.90))
        path.addCurve(to: p(0.045, 0.43), control1: p(0.20, 0.90), control2: p(0.045, 0.72))
        path.addLine(to: p(0.045, 0.155))
        path.addCurve(to: p(0.5, 0.015), control1: p(0.18, 0.14), control2: p(0.34, 0.10))
        path.closeSubpath()
        return path
    }
}

private struct PauseBar: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        return path
    }
}

// MARK: - 图标主体

private struct MublockIcon: View {
    private let canvas: CGFloat = 1024
    private let plateSize: CGFloat = 824
    private let cornerRadius: CGFloat = 185.4

    var body: some View {
        ZStack {
            plate
            glyph
        }
        .frame(width: canvas, height: canvas)
    }

    // 纯白连续圆角底板，只留一圈极淡的灰边与轻投影，保证在浅色背景上仍有轮廓
    private var plate: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .strokeBorder(Color.black.opacity(0.06), lineWidth: 3)
            )
            .frame(width: plateSize, height: plateSize)
            .shadow(color: Color.black.opacity(0.12), radius: 22, x: 0, y: 12)
    }

    // 黑色线条：盾牌外轮廓 + 两条圆头竖线组成的暂停符号
    private var glyph: some View {
        ZStack {
            ShieldShape()
                .stroke(ink, style: glyphStroke)
                .frame(width: 500, height: 590)

            HStack(spacing: 54) {
                PauseBar()
                    .stroke(ink, style: glyphStroke)
                    .frame(width: 72, height: 118)
                PauseBar()
                    .stroke(ink, style: glyphStroke)
                    .frame(width: 72, height: 118)
            }
            .offset(y: 8)
        }
    }
}

// MARK: - 输出

let args = CommandLine.arguments
let outputPath = args.count > 1 ? args[1] : "Resources/AppIcon-1024.png"

@MainActor
private func renderIcon(to outputPath: String) {
    let renderer = ImageRenderer(
        content: MublockIcon()
            .frame(width: 1024, height: 1024)
            .environment(\.colorScheme, .light)
    )
    renderer.scale = 1.0
    renderer.isOpaque = false
    renderer.proposedSize = ProposedViewSize(width: 1024, height: 1024)

    guard let cgImage = renderer.cgImage else {
        FileHandle.standardError.write(Data("图标渲染失败\n".utf8))
        exit(1)
    }

    let rep = NSBitmapImageRep(cgImage: cgImage)
    guard let png = rep.representation(using: .png, properties: [:]) else {
        FileHandle.standardError.write(Data("PNG 编码失败\n".utf8))
        exit(1)
    }
    let url = URL(fileURLWithPath: outputPath)
    try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
    do {
        try png.write(to: url)
        print("已输出 \(outputPath) (\(cgImage.width)×\(cgImage.height))")
    } catch {
        FileHandle.standardError.write(Data("写入失败: \(error)\n".utf8))
        exit(1)
    }
}

MainActor.assumeIsolated {
    renderIcon(to: outputPath)
}
