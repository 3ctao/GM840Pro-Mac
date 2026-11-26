// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

/// CLT 下 SwiftUI 的 @State 宏不可用，橡皮擦开关改走 ObservableObject。
private final class PerKeyLeftClickState: ObservableObject {
    @Published var eraserActive = false
}

/// 逐键颜色撤销栈：一次鼠标按下/拖动只记一个快照，撤销时整笔回退。
@MainActor
private final class PerKeyUndoState: ObservableObject {
    @Published private(set) var snapshots: [[Int: Color]] = []
    private let limit = 40

    var canUndo: Bool { !snapshots.isEmpty }

    func begin(_ colors: [Int: Color]) {
        snapshots.append(colors)
        if snapshots.count > limit {
            snapshots.removeFirst(snapshots.count - limit)
        }
    }

    func record(_ colors: [Int: Color]) {
        begin(colors)
    }

    func undo(into model: KeyboardModel) {
        guard let previous = snapshots.popLast() else { return }
        model.perKeyColors = previous
    }
}

/// 逐键颜色编辑器（写入报告 11，灯效 19 生效；协议已实测验证）
struct PerKeyColorView: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.dismiss) var dismiss

    @StateObject private var leftClickState = PerKeyLeftClickState()
    @StateObject private var undoState = PerKeyUndoState()

    var body: some View {
        VStack(spacing: 12) {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                        .fill(LinearGradient(colors: [Color.gmAccent, Color.gmAccent.opacity(0.72)],
                                             startPoint: .top, endPoint: .bottom))
                        .frame(width: 32, height: 32)
                    Image(systemName: "square.grid.3x3.fill")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundStyle(.white)
                }
                Text("逐键颜色").font(.system(size: 14, weight: .semibold))
                Spacer()
                Button("应用") { model.applyPerKeyColors() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
                    .disabled(model.busy)
                Button {
                    undoState.undo(into: model)
                } label: {
                    Label("撤销", systemImage: "arrow.uturn.backward")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(!undoState.canUndo)
                .keyboardShortcut("z", modifiers: .command)
                .help("撤销上一笔逐键上色/擦除；⌘Z")
                Button("清空") {
                    undoState.record(model.perKeyColors)
                    model.perKeyColors = [:]
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                Button("关闭") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }

            HStack(spacing: 8) {
                PerKeyToolChip(isActive: leftClickState.eraserActive,
                               title: "橡皮擦", icon: "eraser.fill") {
                    leftClickState.eraserActive.toggle()
                }
                .help("选中后左键变橡皮擦，拖动可连续擦除；再次点击取消并恢复左键画笔")

                PerKeyMouseHint(color: model.paintColor,
                                title: "左键画笔",
                                isDimmed: leftClickState.eraserActive)
                    .help("左键用画笔颜色上色；选中橡皮擦时左键临时变成橡皮擦")

                PerKeyMouseHint(color: model.perKeyMainColor,
                                title: "右键主色",
                                isDimmed: false)
                    .help("在键帽上点按鼠标右键即可使用逐键主色")

                Spacer(minLength: 12)

                RGBColorPicker(color: $model.paintColor, diameter: 24,
                               help: "鼠标左键画笔使用的颜色")

                RGBColorPicker(color: $model.perKeyMainColor, diameter: 24,
                               help: "鼠标右键使用的逐键主色，独立于灯效颜色区的自定义颜色")
            }

            KeyBoardView(
                label: { model.macKeyLabel($0) },
                fill: { k in
                    model.perKeyColors[k.id] ?? Color.primary.opacity(0.06)
                },
                onTap: { k in paint(k) },
                onSecondaryTap: { k in paintMain(k) },
                onStrokeBegin: { undoState.begin(model.perKeyColors) },
                dragEnabled: true
            )
        }
        .padding(18)
        .frame(minWidth: 700, minHeight: 420)
        .onDisappear {
            // 关闭窗口时立刻落盘，不依赖 150ms 防抖任务是否来得及执行。
            model.persistPerKeyColorState()
            model.persistPerKeyMainColor()
            model.persistPerKeyPaintColor()
        }
    }

    /// 键盘左键：默认画笔；橡皮擦选中时改为擦除。只改内存草稿，写键盘仍由「应用」触发。
    private func paint(_ key: GMKey) {
        if leftClickState.eraserActive {
            var colors = model.perKeyColors
            colors.removeValue(forKey: key.id)
            model.perKeyColors = colors
        } else {
            model.perKeyColors[key.id] = model.paintColor
        }
    }

    /// 鼠标右键：不切换工具，直接用逐键主色上色（同样只改本机草稿）。
    private func paintMain(_ key: GMKey) {
        model.perKeyColors[key.id] = model.perKeyMainColor
    }
}

/// 左右键颜色提示：圆点 + 文案，和逐键编辑器的操作对应。
private struct PerKeyMouseHint: View {
    let color: Color
    let title: String
    let isDimmed: Bool

    var body: some View {
        HStack(spacing: 5) {
            Circle()
                .fill(color)
                .frame(width: 8, height: 8)
                .overlay(Circle().strokeBorder(Color.white.opacity(0.28), lineWidth: 0.6))
            Text(title)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .opacity(isDimmed ? 0.5 : 1)
    }
}

private struct PerKeyToolChip: View {
    let isActive: Bool
    let title: String
    var icon: String? = nil
    var swatch: Color? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let swatch {
                    Circle()
                        .fill(swatch)
                        .frame(width: 10, height: 10)
                        .overlay(
                            Circle().strokeBorder(Color.white.opacity(0.35), lineWidth: 0.7)
                        )
                } else if let icon {
                    Image(systemName: icon)
                        .font(.system(size: 9.5, weight: .semibold))
                }
                Text(title)
                    .font(.system(size: 11, weight: .medium))
                    .lineLimit(1)
            }
            .foregroundStyle(Color.primary.opacity(isActive ? 1 : 0.70))
            .padding(.horizontal, 9)
            .frame(height: 24)
            .background(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(isActive
                          ? Color.gmAccent.opacity(0.18)
                          : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(isActive
                                  ? Color.gmAccent.opacity(0.65)
                                  : Color.primary.opacity(0.07),
                                  lineWidth: 0.9)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}
