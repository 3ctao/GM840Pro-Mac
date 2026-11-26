// SPDX-License-Identifier: MIT
import SwiftUI

/// 下方卡片区的“接缝开合”外壳。
/// progress = 0 时是灯效页的两张卡，progress = 1 时是按键页的一张整卡。
/// 只改变接缝宽度和两个内侧圆角，外壳外缘和整体占位始终不动。
struct SeamPanelShape: Shape, Animatable {
    var progress: CGFloat
    var leftWidth: CGFloat = 486
    var gap: CGFloat = 14
    var corner: CGFloat = 14
    var forceSplit: Bool = false

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        guard rect.width > 0, rect.height > 0 else { return Path() }
        let seam = max(0, gap * (1 - progress))
        let mid = leftWidth + gap / 2

        if !forceSplit && seam <= 0.01 {
            return roundedCardPath(
                in: CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height),
                topLeading: corner, topTrailing: corner,
                bottomTrailing: corner, bottomLeading: corner
            )
        }

        // 接缝极窄时让两张卡轻微重叠，避免填充在接缝处出现一条抗锯齿亮线。
        var leftRight = mid - seam / 2
        var rightLeft = mid + seam / 2
        if seam < 0.6 {
            leftRight = mid + 0.5
            rightLeft = mid - 0.5
        }

        let leftRect = CGRect(x: rect.minX, y: rect.minY,
                              width: max(0, leftRight - rect.minX), height: rect.height)
        let rightRect = CGRect(x: rightLeft, y: rect.minY,
                               width: max(0, rect.maxX - rightLeft), height: rect.height)
        let inner = min(seam, min(leftRect.width, rightRect.width) / 2, rect.height / 2)

        var path = Path()
        path.addPath(roundedCardPath(
            in: leftRect,
            topLeading: corner, topTrailing: inner,
            bottomTrailing: inner, bottomLeading: corner
        ))
        path.addPath(roundedCardPath(
            in: rightRect,
            topLeading: inner, topTrailing: corner,
            bottomTrailing: corner, bottomLeading: inner
        ))
        return path
    }

    private func roundedCardPath(in rect: CGRect,
                                 topLeading: CGFloat,
                                 topTrailing: CGFloat,
                                 bottomTrailing: CGFloat,
                                 bottomLeading: CGFloat) -> Path {
        var path = Path()
        guard rect.width > 0, rect.height > 0 else { return path }

        let maxRadius = min(rect.width, rect.height) / 2
        let tl = min(max(0, topLeading), maxRadius)
        let tr = min(max(0, topTrailing), maxRadius)
        let br = min(max(0, bottomTrailing), maxRadius)
        let bl = min(max(0, bottomLeading), maxRadius)

        path.move(to: CGPoint(x: rect.minX + tl, y: rect.minY))
        path.addLine(to: CGPoint(x: rect.maxX - tr, y: rect.minY))
        if tr > 0 {
            path.addArc(center: CGPoint(x: rect.maxX - tr, y: rect.minY + tr),
                        radius: tr,
                        startAngle: .degrees(-90),
                        endAngle: .degrees(0),
                        clockwise: false)
        }
        path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY - br))
        if br > 0 {
            path.addArc(center: CGPoint(x: rect.maxX - br, y: rect.maxY - br),
                        radius: br,
                        startAngle: .degrees(0),
                        endAngle: .degrees(90),
                        clockwise: false)
        }
        path.addLine(to: CGPoint(x: rect.minX + bl, y: rect.maxY))
        if bl > 0 {
            path.addArc(center: CGPoint(x: rect.minX + bl, y: rect.maxY - bl),
                        radius: bl,
                        startAngle: .degrees(90),
                        endAngle: .degrees(180),
                        clockwise: false)
        }
        path.addLine(to: CGPoint(x: rect.minX, y: rect.minY + tl))
        if tl > 0 {
            path.addArc(center: CGPoint(x: rect.minX + tl, y: rect.minY + tl),
                        radius: tl,
                        startAngle: .degrees(180),
                        endAngle: .degrees(270),
                        clockwise: false)
        }
        path.closeSubpath()
        return path
    }
}

/// 外壳填充、描边和阴影。填充始终是一块连续渐变，
/// 接缝只是形状上的开口，不会在中间留下第二条渐变或第二层阴影。
struct SeamPanelSurface: View {
    @Environment(\.colorScheme) private var scheme
    var progress: CGFloat

    var body: some View {
        SeamPanelShape(progress: progress)
            .fill(
                LinearGradient(
                    colors: scheme == .dark
                        ? [GMTheme.Dark.panelTop, GMTheme.Dark.panelBottom]
                        : [GMTheme.Light.panelTop, GMTheme.Light.panelBottom],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing
                )
            )
            .shadow(
                color: scheme == .dark
                    ? GMTheme.Dark.panelShadow
                    : Color(red: 0.30, green: 0.39, blue: 0.52).opacity(0.07),
                radius: 14,
                y: 6
            )
            .overlay {
                // 用 AnimatableModifier 逐帧计算描边透明度：
                // 普通 body 只会在动画两端重算，中段两层描边会同时半透明。
                Color.clear
                    .modifier(SeamBorderModifier(progress: progress, dark: scheme == .dark))
            }
    }
}

/// 描边只在接缝几乎闭合时硬切一次，避免两层描边在中间同时半透明产生幽灵边。
private struct SeamBorderModifier: ViewModifier, Animatable {
    var progress: CGFloat
    var dark: Bool

    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func body(content: Content) -> some View {
        let splitBorder = SeamPanelShape(progress: progress, forceSplit: true)
        let mergedBorder = RoundedRectangle(cornerRadius: 14, style: .continuous)
        let merged = progress >= 0.995
        let color = dark ? GMTheme.Dark.panelBorder : GMTheme.Light.panelBorder

        ZStack {
            splitBorder
                .stroke(color, lineWidth: 1)
                .opacity(merged ? 0 : 1)
            mergedBorder
                .strokeBorder(color, lineWidth: 1)
                .opacity(merged ? 1 : 0)
        }
    }
}

/// 内容层跟着外壳形状裁切：接缝打开时内容不会跨过中间的空白。
struct SeamContentMask: View {
    var progress: CGFloat

    var body: some View {
        SeamPanelShape(progress: progress)
            .fill(Color.white)
    }
}
