// SPDX-License-Identifier: MIT
import SwiftUI
import GM840Core

/// 手动插入一条按键事件：在键盘图上选键，设置“之前等待”“按住”和插入位置。
/// 会生成按下/松开两条官方事件，仍由当前宏统一写入键盘。
struct MacroInsertEventSheet: View {
    @EnvironmentObject var model: KeyboardModel
    @ObservedObject var state: MacroInsertState
    @Environment(\.colorScheme) private var scheme

    private var selectedKey: GMKey? {
        guard let id = state.selectedKeyID else { return nil }
        return GMKeyLayout.keys.first { $0.id == id }
    }

    private var stepCount: Int { model.macroSteps.count }

    private var clampedInsertAt: Int {
        min(max(0, state.insertAt), stepCount)
    }

    private var insertAtBinding: Binding<Int> {
        Binding(
            get: { clampedInsertAt },
            set: { value in
                state.insertAt = value
                state.errorText = nil
            }
        )
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center) {
                Text("插入按键事件")
                    .font(.system(size: 17, weight: .semibold))
                Spacer()
                Button("取消") { state.isPresented = false }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
            }

            keyboardStage

            HStack(spacing: 12) {
                timeControl("之前等待", value: state.delayBefore) { state.delayBefore = $0 }
                timeControl("按住", value: state.hold) { state.hold = $0 }
                positionControl

                Spacer(minLength: 6)

                if let key = selectedKey {
                    Text(model.macKeyLabel(key))
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(.primary)
                        .padding(.horizontal, 9)
                        .frame(height: 24)
                        .background(
                            Capsule().fill(Color.gmAccent.opacity(scheme == .dark ? 0.22 : 0.12))
                        )
                        .overlay(
                            Capsule().strokeBorder(Color.gmAccent.opacity(0.24), lineWidth: 0.5)
                        )
                }

                Button("插入") { insert() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.regular)
                    .disabled(selectedKey == nil)
                    .help("插入到所选位置")
            }
            .padding(.horizontal, 10)
            .frame(height: 44)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(Color.primary.opacity(scheme == .dark ? 0.055 : 0.04))
            )

            if let error = state.errorText {
                Text(error)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.red.opacity(0.85))
            }
        }
        .padding(18)
        .frame(width: 700)
        .fixedSize(horizontal: false, vertical: true)
        .background(.regularMaterial)
    }

    /// 和逐键颜色编辑器一样，直接用 KeyBoardView 自带的中性底板：
    /// 有外框、无阴影、无蓝色背景，键盘居中。
    private var keyboardStage: some View {
        KeyBoardView(
            label: { model.macKeyLabel($0) },
            glyph: { model.mediaSymbol(for: $0) },
            indicatorColor: { model.keyStatusColor($0) },
            fill: { _ in Color.primary.opacity(0.06) },
            isEnabled: { GMKeyUsages.defaultUsage(led: $0.led) != nil },
            isSelected: { $0.id == state.selectedKeyID },
            onTap: { key in
                state.selectedKeyID = state.selectedKeyID == key.id ? nil : key.id
                state.errorText = nil
            }
        )
        .frame(maxWidth: .infinity)
    }

    private var positionControl: some View {
        HStack(spacing: 6) {
            Text("插入到")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)

            Picker("", selection: insertAtBinding) {
                if stepCount == 0 {
                    Text("开头").tag(0)
                } else {
                    Text("开头").tag(0)
                    if stepCount > 1 {
                        ForEach(1..<stepCount, id: \.self) { index in
                            Text("第 \(index) 步后").tag(index)
                        }
                    }
                    Text("末尾").tag(stepCount)
                }
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .controlSize(.small)
            .frame(width: 88)
            .help("插入到当前宏的开头、某一步之后或末尾")
        }
    }

    private func timeControl(_ title: String, value: Int,
                             onChange: @escaping (Int) -> Void) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.secondary)
            MacroTimeField(value: value,
                           fontSize: 10,
                           textWidth: 30,
                           totalWidth: 64,
                           horizontalPadding: 6,
                           verticalPadding: 4,
                           onCommit: onChange)
        }
    }

    private func insert() {
        guard let key = selectedKey else { return }
        guard let usage = GMKeyUsages.defaultUsage(led: key.led) else {
            state.errorText = "这个键没有可写入的 HID usage，换一个键试试。"
            return
        }
        if model.insertMacroEvent(usage: usage,
                                  delayBefore: state.delayBefore,
                                  hold: state.hold,
                                  at: clampedInsertAt) {
            state.isPresented = false
        } else {
            state.errorText = "当前宏已满（31/42 条事件或 192B 容量），先删掉几步再插入。"
        }
    }
}
