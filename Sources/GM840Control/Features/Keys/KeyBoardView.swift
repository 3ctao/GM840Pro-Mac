// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

/// 通用键盘视图：按 GMKeyLayout 几何摆放 84 键，每键带显示名标签
/// 用于改键页、逐键上色页、改键/组合键目标键选择器
///
/// 驱动 UI 坐标不是严格网格（键宽 0.582u、间隙忽大忽小、Tab/回车宽度不规范），
/// 直接缩放会出现杂乱键缝。这里把每个键吸附到 0.25u 网格并按同行下一个键的位置
/// 推出真实跨度（Tab 1.5u、回车 2.25u、右 Shift 1.75u、空格 6.25u…），
/// 得到 16u × 6u 的画布（≈2.67:1，与真实 84 键键盘一致）和完全均匀的键缝。
struct KeyBoardView: View {
    @Environment(\.colorScheme) private var colorScheme
    /// 键面标签
    var label: (GMKey) -> String
    /// 可选键面图标（多媒体键用 SF Symbol，替代文字标签）
    var glyph: (GMKey) -> String? = { _ in nil }
    /// 改键后的主字符；非 nil 时键帽显示「蓝色新字符 + 左下角原字符」
    var remapLabel: (GMKey) -> String? = { _ in nil }
    /// 键帽右上角状态灯颜色；nil 表示不显示
    var indicatorColor: (GMKey) -> Color? = { _ in nil }
    /// 键面底色
    var fill: (GMKey) -> Color
    /// 是否可点（不可点的会变暗）
    var isEnabled: (GMKey) -> Bool = { _ in true }
    /// 是否为当前选中键（轻微上浮 + 主色描边）
    var isSelected: (GMKey) -> Bool = { _ in false }
    /// 点击回调
    var onTap: (GMKey) -> Void
    /// 鼠标右键回调（逐键颜色编辑器用：右键直接使用主色）
    var onSecondaryTap: ((GMKey) -> Void)? = nil
    /// 一次按下/拖动开始前的回调（逐键撤销用：每次笔画只记一个快照）
    var onStrokeBegin: (() -> Void)? = nil
    /// 按住拖动时连续触发 onTap（逐键上色/擦除用）
    var dragEnabled: Bool = false
    /// 是否绘制自带的卡片底板。概念图的键盘舞台由外层亚克力框承载，这里关掉。
    var showsPanel: Bool = true

    // 驱动坐标基准：1u = 26×30，节距 44.67×45，原点 (13,12)
    private static let pitchX: CGFloat = 44.67
    private static let pitchY: CGFloat = 45.0
    private static let originX: CGFloat = 13.0
    private static let originY: CGFloat = 12.0

    private static let cols: CGFloat = 16.0
    private static let rows: CGFloat = 6.0
    /// 键帽相对格子的内缩（单位 u），两侧各 0.075 → 键缝统一为 0.15u ≈ 真实键盘的 1mm 缝
    private static let inset: CGFloat = 0.075

    private struct Cell {
        var col: CGFloat
        var row: CGFloat
        var span: CGFloat
    }

    /// 由 GMKeyLayout 吸附出的网格布局（按 id 索引）
    private static let cells: [Int: Cell] = {
        var byRow: [Int: [GMKey]] = [:]
        for k in GMKeyLayout.keys {
            let r = Int(((CGFloat(k.y1) - originY) / pitchY).rounded())
            byRow[r, default: []].append(k)
        }
        var out: [Int: Cell] = [:]
        for (row, keys) in byRow {
            let sorted = keys.sorted { $0.x1 < $1.x1 }
            for (i, k) in sorted.enumerated() {
                let col = ((CGFloat(k.x1) - originX) / pitchX * 4).rounded() / 4
                let span: CGFloat
                if i + 1 < sorted.count {
                    let nextCol = ((CGFloat(sorted[i + 1].x1) - originX) / pitchX * 4).rounded() / 4
                    span = max(1, nextCol - col)
                } else {
                    span = max(1, ((CGFloat(k.x2 - k.x1) / pitchX) * 4).rounded() / 4)
                }
                out[k.id] = Cell(col: col, row: CGFloat(row), span: span)
            }
        }
        return out
    }()

    var body: some View {
        GeometryReader { geo in
            let u = geo.size.width / Self.cols
            ForEach(GMKeyLayout.keys) { k in
                let cell = Self.cells[k.id] ?? Cell(col: 0, row: 0, span: 1)
                let sel = isSelected(k)
                let w = max(10, (cell.span - Self.inset * 2) * u)
                let h = max(10, (1 - Self.inset * 2) * u)
                Button {
                    onTap(k)
                } label: {
                    // 扁平键帽：只保留底色 + 细描边（去掉渐变高光与逐键阴影——
                    // 84 个视图各自投影会让滚动时每帧做 84 次离屏渲染）
                    Group {
                        if let remapped = remapLabel(k) {
                            RemapKeyCapLabel(primary: remapped,
                                             secondary: label(k),
                                             height: h)
                                .frame(width: w, height: h)
                        } else if let symbol = glyph(k) {
                            Image(systemName: symbol)
                                .font(.system(size: min(13.5, max(8.5, h * 0.32)), weight: .regular))
                                .foregroundStyle(.primary)
                                .frame(width: w, height: h)
                                .offset(y: -max(1, h * 0.05))
                                .overlay(alignment: .bottom) {
                                    Text(label(k))
                                        .font(.system(size: min(7.5, max(5.5, h * 0.17)),
                                                      weight: .medium, design: .rounded))
                                        .foregroundStyle(.primary.opacity(0.68))
                                        .lineLimit(1)
                                        .minimumScaleFactor(0.6)
                                        .padding(.bottom, 2)
                                }
                        } else {
                            MacKeyCapLabel(text: label(k), height: h)
                                .frame(width: w, height: h)
                        }
                    }
                    .background(
                        RoundedRectangle(cornerRadius: DS.keyRadius, style: .continuous)
                            .fill(fill(k))
                    )
                        .overlay {
                            if colorScheme == .dark {
                                RoundedRectangle(cornerRadius: DS.keyRadius, style: .continuous)
                                    .strokeBorder(
                                        LinearGradient(
                                            colors: [Color.white.opacity(0.16), Color.white.opacity(0.03)],
                                            startPoint: .top,
                                            endPoint: .bottom
                                        ),
                                        lineWidth: 0.8
                                    )
                                    .allowsHitTesting(false)
                            }
                        }
                        .overlay(
                            RoundedRectangle(cornerRadius: DS.keyRadius, style: .continuous)
                                .strokeBorder(sel
                                    ? (colorScheme == .dark ? GMTheme.Dark.selectedKeyStroke : GMTheme.Light.selectedKeyStroke)
                                    : (colorScheme == .dark ? GMTheme.Dark.keyStroke : GMTheme.Light.keyStroke),
                                    lineWidth: sel ? 1.25 : 0.9)
                        )
                        .shadow(color: sel ? Color.black.opacity(0.28) : .clear,
                                radius: sel ? 4 : 0, x: 0, y: sel ? 3 : 0)
                        .overlay(alignment: .topTrailing) {
                            if let indicator = indicatorColor(k) {
                                Circle()
                                    .fill(indicator)
                                    .frame(width: max(2.8, min(4.4, h * 0.08)),
                                           height: max(2.8, min(4.4, h * 0.08)))
                                    .padding(.top, max(4, h * 0.08))
                                    .padding(.trailing, max(4, h * 0.08))
                            }
                        }
                        .overlay {
                            if !isEnabled(k) {
                                RoundedRectangle(cornerRadius: DS.keyRadius, style: .continuous)
                                    .fill(Color.black.opacity(0.18))
                            }
                        }
                }
                .frame(width: w, height: h)
                .scaleEffect(sel ? 1.045 : 1.0, anchor: .bottom)
                .offset(y: sel ? -2.5 : 0)
                .zIndex(sel ? 1 : 0)
                .position(x: (cell.col + cell.span / 2) * u,
                          y: (cell.row + 0.5) * u)
                .buttonStyle(.plain)
                .allowsHitTesting(!dragEnabled)
            }
        }
        .aspectRatio(Self.cols / Self.rows, contentMode: .fit)
        .padding(12)
        .background {
            if showsPanel {
                PanelBackground()
            }
        }
        .overlay {
            if showsPanel {
                RoundedRectangle(cornerRadius: DS.cardRadius, style: .continuous)
                    .strokeBorder(Color.primary.opacity(0.06), lineWidth: 1)
            }
        }
        .overlay {
            if dragEnabled {
                GeometryReader { geo in
                    let innerWidth = min(max(1, geo.size.width - 24),
                                         max(1, geo.size.height - 24) * Self.cols / Self.rows)
                    let innerHeight = innerWidth / Self.cols * Self.rows
                    KeyPaintSurface(onPrimary: onTap,
                                    onSecondary: onSecondaryTap,
                                    onStrokeBegin: onStrokeBegin)
                        .frame(width: innerWidth, height: innerHeight)
                        .position(x: geo.size.width / 2, y: geo.size.height / 2)
                }
            }
        }
    }

    /// 把拖拽点映射到键位；用完整格子而不是键帽 inset 做命中，
    /// 这样划过键缝时也不会中断。
    fileprivate static func key(at point: CGPoint, u: CGFloat) -> GMKey? {
        guard u > 0,
              point.x >= 0, point.x < Self.cols * u,
              point.y >= 0, point.y < Self.rows * u else { return nil }

        for key in GMKeyLayout.keys {
            guard let cell = Self.cells[key.id] else { continue }
            let minX = cell.col * u
            let maxX = (cell.col + cell.span) * u
            let minY = cell.row * u
            let maxY = (cell.row + 1) * u
            if point.x >= minX, point.x < maxX,
               point.y >= minY, point.y < maxY {
                return key
            }
        }
        return nil
    }

}

/// 键区上的透明输入层：左键画笔/橡皮擦、右键主色都直接在这里处理。
/// 相比 SwiftUI DragGesture，AppKit 能可靠区分左右键，也能拿到精确的键区坐标。
private struct KeyPaintSurface: NSViewRepresentable {
    let onPrimary: (GMKey) -> Void
    let onSecondary: ((GMKey) -> Void)?
    let onStrokeBegin: (() -> Void)?

    func makeNSView(context: Context) -> KeyPaintSurfaceView {
        let view = KeyPaintSurfaceView()
        view.onPrimary = onPrimary
        view.onSecondary = onSecondary
        view.onStrokeBegin = onStrokeBegin
        return view
    }

    func updateNSView(_ nsView: KeyPaintSurfaceView, context: Context) {
        nsView.onPrimary = onPrimary
        nsView.onSecondary = onSecondary
        nsView.onStrokeBegin = onStrokeBegin
    }
}

private final class KeyPaintSurfaceView: NSView {
    var onPrimary: ((GMKey) -> Void)?
    var onSecondary: ((GMKey) -> Void)?
    var onStrokeBegin: (() -> Void)?

    private enum Button {
        case primary
        case secondary
    }

    private var lastPoint: CGPoint?
    private var paintedIDs = Set<Int>()

    override var acceptsFirstResponder: Bool { true }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func mouseDown(with event: NSEvent) {
        if event.modifierFlags.contains(.control) {
            begin(event, button: .secondary)
        } else {
            begin(event, button: .primary)
        }
    }

    override func mouseDragged(with event: NSEvent) {
        drag(event, button: .primary)
    }

    override func mouseUp(with event: NSEvent) {
        reset()
    }

    override func rightMouseDown(with event: NSEvent) {
        begin(event, button: .secondary)
    }

    override func rightMouseDragged(with event: NSEvent) {
        drag(event, button: .secondary)
    }

    override func rightMouseUp(with event: NSEvent) {
        reset()
    }

    private func begin(_ event: NSEvent, button: Button) {
        guard let point = keyPoint(for: event) else { return }
        onStrokeBegin?()
        lastPoint = point
        paintedIDs.removeAll()
        apply(from: point, to: point, button: button)
    }

    private func drag(_ event: NSEvent, button: Button) {
        guard let point = keyPoint(for: event) else { return }
        apply(from: lastPoint ?? point, to: point, button: button)
    }

    private func keyPoint(for event: NSEvent) -> CGPoint? {
        let local = convert(event.locationInWindow, from: nil)
        let point = CGPoint(x: local.x, y: bounds.height - local.y)
        let u = bounds.width / 16
        guard u > 0,
              point.x >= 0, point.x < 16 * u,
              point.y >= 0, point.y < 6 * u else { return nil }
        return point
    }

    private func apply(from start: CGPoint, to end: CGPoint, button: Button) {
        let u = bounds.width / 16
        guard u > 0 else { return }

        let dx = end.x - start.x
        let dy = end.y - start.y
        let distance = (dx * dx + dy * dy).squareRoot()
        let step = max(3, u / 2)
        let count = max(1, Int((distance / step).rounded(.up)))

        for index in 0...count {
            let t = CGFloat(index) / CGFloat(count)
            let point = CGPoint(x: start.x + dx * t, y: start.y + dy * t)
            guard let key = KeyBoardView.key(at: point, u: u) else { continue }
            guard !paintedIDs.contains(key.id) else { continue }
            paintedIDs.insert(key.id)
            switch button {
            case .primary:
                onPrimary?(key)
            case .secondary:
                onSecondary?(key)
            }
        }
        lastPoint = end
    }

    private func reset() {
        lastPoint = nil
        paintedIDs.removeAll()
    }
}

/// 改键键帽：改后的键名居中显示为蓝色，原键名缩小放到左下角。
private struct RemapKeyCapLabel: View {
    let primary: String
    let secondary: String
    let height: CGFloat

    var body: some View {
        // 主字符与左下角原字符分成上下两个区域：主字符在剩余空间内居中，
        // 原字符占底部固定留白，避免两行主字符（如 ⌥ option）压到原字符上。
        VStack(spacing: 0) {
            MacKeyCapLabel(text: primary, height: height * 0.84, color: .blue)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

            Text(secondary)
                .font(.system(size: min(7.6, max(5.2, height * 0.16)),
                              weight: .medium, design: .rounded))
                .foregroundStyle(.primary.opacity(0.55))
                .lineLimit(1)
                .minimumScaleFactor(0.5)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.leading, 5)
                .padding(.bottom, 2.5)
        }
    }
}

/// 原生 Mac 键帽写法：按照妙控键盘的位置关系排版。
/// esc 左下、tab/shift 左侧符号、delete/return 右侧符号、caps lock 左下并带指示灯点，
/// 数字与标点用“上档符号 + 主字符”的双行键帽；字母保持居中。
private struct MacKeyCapLabel: View {
    let text: String
    let height: CGFloat
    var color: Color = .primary

    var body: some View {
        Group {
            switch text {
            case "Ctrl":      centeredLegend("⌃", "control")
            case "Opt":       centeredLegend("⌥", "option")
            case "Cmd":       centeredLegend("⌘", "command")
            case "Shift":     leadingSymbol("⇧")
            case "Fn":        fnLabel
            case "Return":    trailingSymbol("↩")
            case "Backspace": trailingSymbol("⌫")
            case "TAB":       leadingSymbol("⇥")
            case "CapsLock":  capsLockLabel
            case "Space":     Color.clear
            case "ESC":       bottomLeadingText("esc")
            case "PrtSc":     legacyText
            case "ScrLk":     legacyText
            case "PgUp":      legacyText
            case "PgDn":      legacyText
            case "Home":      legacyText
            case "End":       legacyText
            case "Insert":    legacyText
            case "Del":       legacyText
            case "←", "→", "↑", "↓":
                Text(text)
                    .font(.system(size: min(12.5, max(8, height * 0.31)), weight: .regular, design: .rounded))
                    .foregroundStyle(color)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            default:
                if let dual = dualLegend {
                    VStack(spacing: 1) {
                        Text(dual.shift)
                            .font(.system(size: min(7.5, max(5.6, height * 0.19)), weight: .regular, design: .rounded))
                            .foregroundStyle(color)
                        Text(dual.primary)
                            .font(.system(size: min(12, max(7, height * 0.31)), weight: .medium, design: .rounded))
                            .foregroundStyle(color)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text(text)
                        .font(.system(size: min(12, max(6.8, height * 0.31)), weight: .medium, design: .rounded))
                        .foregroundStyle(color)
                        .lineLimit(1)
                        .minimumScaleFactor(0.55)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    // MARK: 位置化标签

    private func centeredLegend(_ symbol: String, _ word: String) -> some View {
        VStack(spacing: 0.5) {
            Text(symbol)
                .font(.system(size: min(11.5, max(7.5, height * 0.24)), weight: .regular, design: .rounded))
                .foregroundStyle(color)
            Text(word)
                .font(.system(size: min(9, max(6.2, height * 0.18)), weight: .medium, design: .rounded))
                .foregroundStyle(color)
                .lineLimit(1)
                .minimumScaleFactor(0.52)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private func leadingSymbol(_ symbol: String) -> some View {
        Text(symbol)
            .font(.system(size: min(12.5, max(8.5, height * 0.31)), weight: .regular, design: .rounded))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .padding(.leading, 5)
    }

    private func trailingSymbol(_ symbol: String) -> some View {
        Text(symbol)
            .font(.system(size: min(12.5, max(8.5, height * 0.31)), weight: .regular, design: .rounded))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .padding(.trailing, 6)
    }

    private func bottomLeadingText(_ word: String) -> some View {
        Text(word)
            .font(.system(size: min(9, max(6.2, height * 0.20)), weight: .medium, design: .rounded))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.52)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.leading, 5)
            .padding(.bottom, 4)
    }

    private var fnLabel: some View {
        Text("fn")
            .font(.system(size: min(9, max(6.2, height * 0.20)), weight: .medium, design: .rounded))
            .foregroundStyle(color)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    /// 这把 GM840 的 Caps Lock 没有指示灯，只保留左下角文字。
    private var capsLockLabel: some View {
        Text("caps lock")
            .font(.system(size: min(9, max(6.2, height * 0.18)), weight: .medium, design: .rounded))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.52)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomLeading)
            .padding(.leading, 5)
            .padding(.bottom, 4)
    }

    /// Del 是这把 84 键键盘自己的键，妙控键盘没有，保持原来的居中写法。
    private var legacyText: some View {
        Text(text)
            .font(.system(size: min(11.5, max(6.8, height * 0.31)), weight: .regular, design: .rounded))
            .foregroundStyle(color)
            .lineLimit(1)
            .minimumScaleFactor(0.55)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var dualLegend: (shift: String, primary: String)? {
        switch text {
        case "1": return ("!", "1")
        case "2": return ("@", "2")
        case "3": return ("#", "3")
        case "4": return ("$", "4")
        case "5": return ("%", "5")
        case "6": return ("^", "6")
        case "7": return ("&", "7")
        case "8": return ("*", "8")
        case "9": return ("(", "9")
        case "0": return (")", "0")
        case "-": return ("_", "-")
        case "=": return ("+", "=")
        case "`": return ("~", "`")
        case "[": return ("{", "[")
        case "]": return ("}", "]")
        case "\\": return ("|", "\\")
        case ";": return (":", ";")
        case "'": return ("\"", "'")
        case ",": return ("<", ",")
        case ".": return (">", ".")
        case "/": return ("?", "/")
        default: return nil
        }
    }
}
