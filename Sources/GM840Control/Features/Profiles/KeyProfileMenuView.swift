// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

private final class ProfileRenameState: ObservableObject {
    @Published var target: GM840Profile?
    @Published var text = ""
}

/// 用 ObservableObject 保存“名称输入框是否展开”，
/// 避免当前 Command Line Tools 环境下 @State 宏插件缺失导致编译失败。
private final class ProfileNameEditState: ObservableObject {
    @Published var editing = false
}

struct KeyProfileMenuView: View {
    @EnvironmentObject var model: KeyboardModel
    @StateObject private var renameState = ProfileRenameState()
    @StateObject private var nameEdit = ProfileNameEditState()
    @FocusState private var nameFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text("配置")
                    .font(.system(size: 13, weight: .semibold))
                Text("灯光、逐键颜色与改键")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            HStack(spacing: 8) {
                profileNameField
                Button("保存当前") { model.saveCurrentProfile() }
                    .buttonStyle(ConceptPillButtonStyle(kind: .primary))
                    .disabled(!model.connected || model.busy)
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 5) {
                    if model.profiles.isEmpty {
                        Text("暂无配置")
                            .font(.system(size: 11))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    } else {
                        ForEach(model.profiles) { p in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(p.name).font(.system(size: 12, weight: .medium))
                                    Text("灯效 \(p.effect) · 亮度 \(p.brightness)\(p.keymap == nil ? " · 仅灯光" : " · 含改键")")
                                        .font(.system(size: 10))
                                        .foregroundStyle(.secondary)
                                }
                                Spacer(minLength: 4)
                                Button {
                                    renameState.text = p.name
                                    renameState.target = p
                                } label: {
                                    Image(systemName: "pencil")
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                                .help("重命名 \(p.name)")
                                Button {
                                    model.loadProfile(p)
                                    model.showKeyProfileMenu = false
                                } label: {
                                    Image(systemName: "play.fill")
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                                .help("加载 \(p.name)")
                                .disabled(!model.connected || model.busy)
                                Button {
                                    model.deleteProfile(p)
                                } label: {
                                    Image(systemName: "trash")
                                }
                                .buttonStyle(.borderless)
                                .controlSize(.mini)
                                .help("删除 \(p.name)")
                            }
                            .padding(.horizontal, 8)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                                .fill(Color.primary.opacity(0.04)))
                        }
                    }
                }
            }
            .frame(height: 120)

            Toggle("连接时应用本机配置", isOn: $model.autoRestoreProfile)
                .toggleStyle(.switch)
                .controlSize(.small)
                .help("把本机保存的灯效、颜色、逐键颜色和键位写回键盘")

            Button {
                model.showKeyProfileMenu = false
                model.showModeDetection = true
            } label: {
                Label("检测键盘模式", systemImage: "keyboard")
            }
            .buttonStyle(.plain)
            .help("按键盘左下角 Win 键，检测当前是 Mac 还是 Windows 模式")

            Divider()

            Button {
                model.showFactoryResetConfirm = true
            } label: {
                Label("恢复出厂设置", systemImage: "arrow.counterclockwise")
                    .foregroundStyle(Color.red)
            }
            .buttonStyle(.plain)
            .disabled(!model.connected || model.busy)
            .help("重置键盘灯效、改键和宏；本机保存的配置不会删除")
        }
        .padding(14)
        .frame(width: 300, alignment: .leading)
        .onAppear { model.refreshProfiles() }
        .alert("恢复出厂设置？", isPresented: $model.showFactoryResetConfirm) {
            Button("取消", role: .cancel) {}
            Button("恢复出厂", role: .destructive) {
                model.factoryReset()
                model.showKeyProfileMenu = false
            }
        } message: {
            Text("会重置键盘的灯效、改键和宏。本机保存的配置不会被删除，之后仍可手动加载。")
        }
        .alert("重命名配置", isPresented: Binding(
            get: { renameState.target != nil },
            set: { if !$0 { renameState.target = nil } }
        )) {
            TextField("新名称", text: $renameState.text)
            Button("取消", role: .cancel) { renameState.target = nil }
            Button("重命名") {
                if let target = renameState.target {
                    model.renameProfile(target, to: renameState.text)
                }
                renameState.target = nil
            }
        } message: {
            Text("只改本机保存的显示名，不会写入键盘。")
        }
    }

    /// 默认只显示名称，点击后才创建输入框，避免弹层一打开就抢焦点、闪光标。
    @ViewBuilder
    private var profileNameField: some View {
        if nameEdit.editing {
            TextField("配置名称", text: $model.profileName)
                .textFieldStyle(.roundedBorder)
                .controlSize(.small)
                .focused($nameFocused)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .onAppear {
                    DispatchQueue.main.async { nameFocused = true }
                }
                .onSubmit { nameEdit.editing = false }
                .onChange(of: nameFocused) { focused in
                    if !focused { nameEdit.editing = false }
                }
        } else {
            Text(model.profileName.isEmpty ? "配置名称" : model.profileName)
                .font(.system(size: 11))
                .foregroundStyle(model.profileName.isEmpty ? Color.secondary : Color.primary)
                .lineLimit(1)
                .truncationMode(.tail)
                .frame(maxWidth: .infinity, minHeight: 22, alignment: .leading)
                .padding(.horizontal, 6)
                .background(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .fill(Color(nsColor: .textBackgroundColor))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.14), lineWidth: 0.5)
                )
                .contentShape(Rectangle())
                .onTapGesture { nameEdit.editing = true }
                .help("点击编辑配置名称")
        }
    }
}
