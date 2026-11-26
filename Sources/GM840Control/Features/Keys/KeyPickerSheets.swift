// SPDX-License-Identifier: MIT
import SwiftUI
import GM840Core

// 改键 / 组合键共用的按键选择器。旧 KeysView 的其余界面已废弃。
// MARK: - 普通键选择器

struct KeyPickerSheet: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.dismiss) var dismiss
    let key: GMKey

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("选择目标键").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text("把 \(model.macKeyLabel(key)) 改成…").font(.system(size: 15, weight: .semibold))
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            KeyBoardView(
                label: { model.macKeyLabel($0) },
                fill: { k in
                    model.pendingRemapTargetLED == k.led ? Color.gmAccent.opacity(0.35) : Color.primary.opacity(0.055)
                },
                isEnabled: { k in
                    if model.comboModifiers != 0 {
                        return GMKeyUsages.defaultUsage(led: k.led) != nil
                    }
                    return model.canRemapTarget(k)
                },
                onTap: { target in
                    model.pendingRemapTargetLED = target.led
                    model.comboKeyUsage = GMKeyUsages.defaultUsage(led: target.led)
                    dismiss()
                }
            )
        }
        .padding(18)
        .frame(width: 600, height: 400)
    }
}

// MARK: - 组合键主键选择器

struct ComboKeyPickerSheet: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("组合键").font(.system(size: 11)).foregroundStyle(.secondary)
                    Text("选择主键").font(.system(size: 15, weight: .semibold))
                }
                Spacer()
                Button("取消") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
            }
            KeyBoardView(
                label: { model.macKeyLabel($0) },
                fill: { k in
                    model.comboKeyUsage == GMKeyUsages.defaultUsage(led: k.led)
                        ? Color.gmAccent.opacity(0.35)
                        : Color.primary.opacity(0.055)
                },
                isEnabled: { GMKeyUsages.defaultUsage(led: $0.led) != nil },
                onTap: { k in
                    if let u = GMKeyUsages.defaultUsage(led: k.led) {
                        model.comboKeyUsage = u
                    }
                    dismiss()
                }
            )
        }
        .padding(18)
        .frame(width: 600, height: 400)
    }
}
