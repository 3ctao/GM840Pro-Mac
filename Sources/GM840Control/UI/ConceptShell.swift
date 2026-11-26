// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

// MARK: - 冷雾蓝概念图外壳
//
// 只负责 App 的“壳”：左侧导航、顶部标题与连接状态、中间的键盘舞台、
// 底部双面板的通用卡片样式。3D 模型与镜头转场仍由独立的 GM840StagePrototype
// 承载，本轮不并进主 App；主 App 里先使用真实 84 键的 2D 键盘舞台。

struct ConceptBackground: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        ZStack {
            LinearGradient(
                colors: scheme == .dark
                    ? [GMTheme.Dark.canvasTop, GMTheme.Dark.canvasBottom]
                    : [GMTheme.Light.canvasTop, GMTheme.Light.canvasBottom],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            RadialGradient(
                colors: scheme == .dark
                    ? [GMTheme.Dark.canvasGlow.opacity(0.20), .clear]
                    : [Color.white.opacity(0.62), .clear],
                center: .topTrailing,
                startRadius: 0,
                endRadius: 760
            )
            if scheme == .dark {
                RadialGradient(
                    colors: [Color.white.opacity(0.035), .clear],
                    center: .topLeading,
                    startRadius: 0,
                    endRadius: 420
                )
            } else {
                // 概念图的光不是均匀纸白：右下与左下带一层很淡的冷灰暗角。
                RadialGradient(
                    colors: [GMTheme.Light.canvasVignette.opacity(0.10), .clear],
                    center: .bottomTrailing,
                    startRadius: 80,
                    endRadius: 820
                )
                RadialGradient(
                    colors: [GMTheme.Light.canvasVignette.opacity(0.07), .clear],
                    center: .bottomLeading,
                    startRadius: 120,
                    endRadius: 700
                )
            }
        }
        .ignoresSafeArea()
    }
}

struct ConceptSidebar: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button {
                model.showKeyProfileMenu.toggle()
            } label: {
                ZStack {
                    RoundedRectangle(cornerRadius: 12, style: .continuous)
                        .fill(LinearGradient(colors: scheme == .dark
                                             ? [GMTheme.Dark.sidebarSelected, GMTheme.Dark.accent]
                                             : [GMTheme.Light.accent, GMTheme.Light.accentDeep],
                                             startPoint: .topLeading,
                                             endPoint: .bottomTrailing))
                        .frame(width: 42, height: 42)
                        .shadow(color: (scheme == .dark ? GMTheme.Dark.accent : Color.gmAccent).opacity(0.28),
                                radius: 10, y: 4)
                    Image(systemName: "keyboard")
                        .font(.system(size: 18, weight: .semibold))
                        .foregroundStyle(.white)
                }
                .frame(width: 48, height: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help("配置与设备")
            .background(
                AnchoredPopover(isPresented: $model.showKeyProfileMenu,
                                preferredEdge: .maxX,
                                openOffset: 10) {
                    KeyProfileMenuView().environmentObject(model)
                }
                .frame(width: 48, height: 48)
            )

            Text("GM840")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(.primary)
                .padding(.top, 16)
            Text("Newmen")
                .font(.system(size: 10.5, weight: .medium))
                .tracking(0.8)
                .foregroundStyle(.secondary)
                .padding(.top, 1)

            VStack(alignment: .leading, spacing: 7) {
                sidebarItem("灯效", icon: "sparkles", tag: 0)
                sidebarItem("按键", icon: "keyboard", tag: 1)
            }
            .padding(.top, 34)

            Spacer(minLength: 20)

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(model.connected ? Color.green : Color.red)
                        .frame(width: 5, height: 5)
                    Text(model.connected ? "84 键 · USB 已连接" : "84 键 · 等待连接")
                        .font(.system(size: 10.5))
                        .foregroundStyle(.secondary)
                }
                Text("GM840 Pro Control")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.tertiary)
            }
        }
        .padding(.leading, 18)
        .padding(.trailing, 14)
        .padding(.top, 42)
        .padding(.bottom, 18)
        .frame(width: 184, alignment: .leading)
        .background(
            ZStack {
                (scheme == .dark ? GMTheme.Dark.sidebar : GMTheme.Light.sidebar.opacity(0.94))
                LinearGradient(colors: [Color.white.opacity(scheme == .dark ? 0 : 0.24), .clear],
                               startPoint: .top, endPoint: .bottom)
            }
            .overlay(alignment: .trailing) {
                Rectangle()
                    .fill(scheme == .dark ? GMTheme.Dark.sidebarDivider : GMTheme.Light.sidebarDivider.opacity(0.75))
                    .frame(width: 1)
            }
            .ignoresSafeArea()
        )
    }

    private func sidebarItem(_ title: String, icon: String, tag: Int) -> some View {
        Button {
            model.tab = tag
        } label: {
            HStack(spacing: 8) {
                Image(systemName: icon)
                    .font(.system(size: 12, weight: .semibold))
                    .frame(width: 17)
                    .opacity(model.tab == tag ? 1 : 0.52)
                Text(title)
                    .font(.system(size: 14, weight: model.tab == tag ? .semibold : .medium))
                Spacer(minLength: 0)
            }
            .foregroundStyle(model.tab == tag ? Color.white : Color.primary.opacity(0.66))
            .padding(.horizontal, 12)
            .frame(height: 38)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(model.tab == tag
                        ? (scheme == .dark ? GMTheme.Dark.sidebarSelected
                                           : GMTheme.Light.sidebarSelected)
                        : Color.clear)
                    .shadow(color: model.tab == tag ? Color.gmAccent.opacity(scheme == .dark ? 0.10 : 0.18) : .clear,
                            radius: 8, y: 3)
            )
            .animation(.easeOut(duration: 0.18), value: model.tab)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

struct ConceptHeader: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme
    @Binding var theme: String

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 1) {
                Text("GM840 Pro")
                    .font(.system(size: 18, weight: .semibold))
                if let toast = model.toast {
                    Text(toast)
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.72)
                        .frame(maxWidth: 430, alignment: .leading)
                        .help(toast)
                } else {
                    Text("Newmen 灯效与按键控制")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, 20)

            Spacer(minLength: 12)

            Menu {
                Picker("外观", selection: $theme) {
                    Text("跟随系统").tag("system")
                    Text("浅色").tag("light")
                    Text("深色").tag("dark")
                }
                .pickerStyle(.inline)
            } label: {
                Image(systemName: "circle.lefthalf.filled")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 26, height: 26)
                    .background(Circle().fill(scheme == .dark ? GMTheme.Dark.controlFill
                                                              : Color.primary.opacity(0.045)))
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help("外观：跟随系统 / 浅色 / 深色")

            ConceptStatusPill()
        }
        .padding(.horizontal, 22)
        .padding(.top, 22)
        .padding(.bottom, 12)
    }
}

struct ConceptStatusPill: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Button {
            if model.connected { model.refresh() } else { model.connect() }
        } label: {
            HStack(spacing: 7) {
                if model.busy {
                    ProgressView()
                        .controlSize(.small)
                        .scaleEffect(0.62)
                        .frame(width: 9, height: 9)
                } else {
                    Circle()
                        .fill(model.connected ? Color.green : Color.red)
                        .frame(width: 7, height: 7)
                        .shadow(color: (model.connected ? Color.green : Color.red).opacity(0.5),
                                radius: 3)
                }
                Text(model.connected ? "USB 已连接" : "USB 连接")
                    .font(.system(size: 11, weight: .medium))
                if model.connected && !model.busy {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 11)
            .frame(height: 30)
            .background(
                Capsule()
                    .fill(scheme == .dark ? GMTheme.Dark.statusFill : Color.white.opacity(0.78))
            )
            .overlay(
                Capsule()
                    .strokeBorder(scheme == .dark ? GMTheme.Dark.controlBorder : Color.white.opacity(0.75),
                                  lineWidth: 1)
            )
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .help(model.busy ? "正在通信…" : (model.connected ? "点击刷新键盘状态" : "点击连接键盘"))
    }
}

/// 键盘主题切换的临时状态。CLT 的 SwiftUI `@State` 宏不可用，这里和项目里
/// 其他临时状态一样走 `ObservableObject`，不引入宏展开。
/// 键盘舞台：用真实 84 键布局，外面套一层透明亚克力感底板。
/// 这里不模拟 3D 视角，也没有镜头转场；等 3D 原型验收后再替换。
struct ConceptStage: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme

    /// 键盘底板高度随主窗口高度收缩；图例与间距由外层固定。
    var keyboardHeight: CGFloat = 430

    var body: some View {
        VStack(spacing: 10) {
            ZStack {
                RoundedRectangle(cornerRadius: 22, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: scheme == .dark
                                ? [GMTheme.Dark.stageTop, GMTheme.Dark.stageBottom]
                                : [GMTheme.Light.stageTop.opacity(0.78), GMTheme.Light.stageBottom.opacity(0.78)],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        )
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 22, style: .continuous)
                            .strokeBorder(scheme == .dark ? GMTheme.Dark.stageBorder : GMTheme.Light.stageBorder,
                                          lineWidth: 1)
                    )
                    .shadow(color: scheme == .dark ? GMTheme.Dark.stageShadow : GMTheme.Light.stageShadow,
                            radius: 24, y: 14)

                if scheme == .dark {
                    ZStack {
                        RadialGradient(
                            colors: [Color(red: 0.32, green: 0.40, blue: 0.56).opacity(0.30), .clear],
                            center: .topLeading,
                            startRadius: 0,
                            endRadius: 760
                        )
                        RadialGradient(
                            colors: [Color(red: 0.27, green: 0.33, blue: 0.47).opacity(0.28), .clear],
                            center: .topTrailing,
                            startRadius: 0,
                            endRadius: 620
                        )
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .allowsHitTesting(false)
                }

                // 亚克力边缘的冷光
                RoundedRectangle(cornerRadius: 21, style: .continuous)
                    .strokeBorder(
                        LinearGradient(
                            colors: scheme == .dark
                                ? [Color.white.opacity(0.13), GMTheme.Dark.accent.opacity(0.10), .clear]
                                : [Color.white.opacity(0.88), GMTheme.Light.accent.opacity(0.14), .clear],
                            startPoint: .topLeading, endPoint: .bottomTrailing
                        ),
                        lineWidth: 1
                    )
                    .padding(1)
                    .allowsHitTesting(false)

                Ellipse()
                    .fill(scheme == .dark
                        ? Color.black.opacity(0.42)
                        : Color(red: 0.20, green: 0.27, blue: 0.37).opacity(0.16))
                    .frame(width: 660, height: 42)
                    .blur(radius: 18)
                    .offset(y: 86)

                keyboard(for: scheme)
                    .frame(maxWidth: 1000, maxHeight: 375)
                    .shadow(color: scheme == .dark ? Color.black.opacity(0.30)
                                                  : Color(red: 0.18, green: 0.24, blue: 0.33).opacity(0.16),
                            radius: 20, y: 12)
            }
            .frame(maxWidth: .infinity)
            .frame(height: keyboardHeight)
            .padding(.horizontal, 8)

            HStack(spacing: 14) {
                stageLegend(Color.primary.opacity(0.28), "默认")
                stageLegend(Color(red: 0.32, green: 0.52, blue: 0.82), "已改键")
                stageLegend(Color(red: 0.30, green: 0.62, blue: 0.50), "已改多媒体键")
                stageLegend(Color(red: 0.82, green: 0.58, blue: 0.30), "已指派宏")
                stageLegend(Color(red: 0.82, green: 0.30, blue: 0.30), "已禁用键")
                Spacer()
            }
            .padding(.horizontal, 6)
        }
    }

    /// 键盘本体。外观显式传入，主题切换时整块键盘由外层旧快照统一带走。
    private func keyboard(for appearance: ColorScheme) -> some View {
        KeyBoardView(
            label: { model.macKeyLabel($0) },
            glyph: { model.mediaSymbol(for: $0) },
            remapLabel: { model.keycapRemapLabel($0) },
            indicatorColor: { model.keyStatusColor($0) },
            fill: { _ in
                appearance == .dark ? GMTheme.Dark.keyFill : GMTheme.Light.keyTop
            },
            isSelected: { model.tab == 1 && $0.id == model.selectedKey?.id },
            onTap: { key in
                if model.tab == 1 { model.selectKey(key) }
            },
            showsPanel: false
        )
        .environment(\.colorScheme, appearance)
        .frame(maxWidth: 1000, maxHeight: 375)
        // 84 个键帽各自是独立图层；合成一个组后，Dock 缩放只处理一层。
        // 不用 drawingGroup：那张 Metal 纹理的更新独立于页面，曾被整窗过渡漏掉。
        .compositingGroup()
    }

    private func stageLegend(_ color: Color, _ text: String) -> some View {
        HStack(spacing: 4) {
            Circle().fill(color).frame(width: 5.5, height: 5.5)
            Text(text)
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
        }
    }
}

/// 概念图里的白玻璃卡片。轻量、不采样实时毛玻璃，避免滚动掉帧。
struct ConceptPanel<Content: View>: View {
    @Environment(\.colorScheme) private var scheme
    var padding: CGFloat = 14
    var showsSurface: Bool = true
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                if showsSurface {
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(
                            scheme == .dark
                                ? LinearGradient(colors: [GMTheme.Dark.panelTop, GMTheme.Dark.panelBottom],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)
                                : LinearGradient(colors: [GMTheme.Light.panelTop, GMTheme.Light.panelBottom],
                                                 startPoint: .topLeading, endPoint: .bottomTrailing)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 14, style: .continuous)
                                .strokeBorder(scheme == .dark ? GMTheme.Dark.panelBorder : GMTheme.Light.panelBorder,
                                              lineWidth: 1)
                        )
                        .shadow(color: scheme == .dark ? GMTheme.Dark.panelShadow
                                                      : Color(red: 0.30, green: 0.39, blue: 0.52).opacity(0.07),
                                radius: 14, y: 6)
                }
            }
    }
}

struct ConceptPanelTitle: View {
    let icon: String
    let title: String
    var subtitle: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.gmAccent)
                .frame(width: 16)
            Text(title)
                .font(.system(size: 13, weight: .semibold))
            if let subtitle {
                Text(subtitle)
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
    }
}
