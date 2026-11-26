// SPDX-License-Identifier: MIT
import SwiftUI

/// 宏步骤里的时间值。
/// 默认只画文字，点击后才创建 TextField；写满 30/31 步时不会再一次性生成 60 个输入框。
struct MacroTimeField: View {
    let value: Int
    var fontSize: CGFloat = 9.5
    var textWidth: CGFloat = 30
    var totalWidth: CGFloat = 58
    var horizontalPadding: CGFloat = 4
    var verticalPadding: CGFloat = 3
    var showsStroke: Bool = false
    var isEditable: Bool = true
    var helpText: String = "点击编辑"
    let onCommit: (Int) -> Void

    // 不用 @State：当前 Command Line Tools 的 SwiftUI 宏插件不完整，@State 会编译失败。
    @StateObject private var edit = MacroTimeFieldState()
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 2) {
            if edit.isEditing {
                TextField("", text: $edit.draft)
                    .textFieldStyle(.plain)
                    .font(.system(size: fontSize, design: .monospaced))
                    .multilineTextAlignment(.trailing)
                    .frame(width: textWidth)
                    .focused($focused)
                    .onSubmit { commit() }
                    .onChange(of: focused) { newValue in
                        if !newValue { commit() }
                    }
                    .onExitCommand { commit() }
            } else {
                Text("\(value)")
                    .font(.system(size: fontSize, design: .monospaced))
                    .foregroundStyle(.primary)
                    .frame(width: textWidth, alignment: .trailing)
                    .contentShape(Rectangle())
                    .onTapGesture { if isEditable { beginEdit() } }
                    .help(helpText)
                    .opacity(isEditable ? 1 : 0.72)
            }

            Text("ms")
                .font(.system(size: fontSize - 1, design: .monospaced))
                .foregroundStyle(.tertiary)
        }
        .padding(.horizontal, horizontalPadding)
        .padding(.vertical, verticalPadding)
        .frame(width: totalWidth, alignment: .trailing)
        .background(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .fill(Color.primary.opacity(0.045))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 5, style: .continuous)
                .strokeBorder(Color.primary.opacity(showsStroke ? 0.06 : 0), lineWidth: 0.5)
        )
    }

    private func beginEdit() {
        edit.draft = "\(value)"
        edit.isEditing = true
        DispatchQueue.main.async { focused = true }
    }

    private func commit() {
        guard edit.isEditing else { return }
        let text = edit.draft.trimmingCharacters(in: .whitespacesAndNewlines)
        let parsed = Int(text) ?? value
        let clamped = min(9999, max(0, parsed))
        edit.isEditing = false
        focused = false
        if clamped != value { onCommit(clamped) }
    }
}

private final class MacroTimeFieldState: ObservableObject {
    @Published var isEditing = false
    @Published var draft = ""
}
