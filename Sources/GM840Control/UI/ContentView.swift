// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

private struct InlineTextButtonStyle: ButtonStyle {
    var prominent: Bool = false
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 11, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.82)
            .foregroundStyle(prominent ? Color.white : Color.primary)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                    .fill(prominent ? Color.gmAccent : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                    .strokeBorder(prominent ? Color.clear : Color.secondary.opacity(0.18), lineWidth: 1)
            )
            .opacity(isEnabled ? 1 : 0.45)
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .animation(.easeOut(duration: 0.12), value: configuration.isPressed)
    }
}

private final class SeamAnimationState: ObservableObject {
    @Published var progress: CGFloat = 0
}

/// 按键页按需挂载：启动停在灯效页时，不构建 84 键整页。
private final class PageMountState: ObservableObject {
    @Published var keysMounted = false
    /// 不用 @State 存 DispatchWorkItem，避免 SwiftUI 宏在命令行工具链下不可用。
    var unmountWorkItem: DispatchWorkItem?
}

struct ContentView: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme
    @StateObject private var seamState = SeamAnimationState()
    @StateObject private var pageMount = PageMountState()
    private var seam: CGFloat { seamState.progress }

    var body: some View {
        HStack(spacing: 0) {
            ConceptSidebar()

            VStack(spacing: 0) {
                ConceptHeader(theme: $theme)

                GeometryReader { proxy in
                    let availableHeight = max(0, proxy.size.height - 4 - 18)
                    // 各页共用同一键盘高度，和灯效页一致；按键页底部卡片填满剩余空间。
                    let stageHeight = min(430, max(280, availableHeight * 0.50))

                    VStack(spacing: 14) {
                        ConceptStage(keyboardHeight: stageHeight)
                        pageDeck
                    }
                    .padding(.horizontal, 22)
                    .padding(.top, 4)
                    .padding(.bottom, 18)
                    .frame(width: proxy.size.width,
                           height: proxy.size.height,
                           alignment: .top)
                }
            }
        }
        .tint(Color.gmAccent)
        .ignoresSafeArea()
        .sheet(isPresented: $model.showModeDetection) {
            ModeDetectionView().environmentObject(model)
        }
        .background(ConceptBackground())
        .background(WindowConfigurator(theme: theme).frame(width: 0, height: 0))
        .onChange(of: model.statusText) { newValue in
            guard !["未连接", "已连接"].contains(newValue),
                  !newValue.hasPrefix("连接中"),
                  !newValue.hasPrefix("灯效 ") else { return }
            model.showToast(newValue)
        }
        .onAppear {
            model.refreshProfiles()
            model.autoConnectIfNeeded()
            seamState.progress = model.tab == 0 ? 0 : 1
            if model.tab != 0 { pageMount.keysMounted = true }
        }
        .onChange(of: model.tab) { newValue in
            seamState.progress = newValue == 0 ? 0 : 1
            if newValue != 0 {
                pageMount.unmountWorkItem?.cancel()
                pageMount.unmountWorkItem = nil
                pageMount.keysMounted = true
            } else {
                // 合上接缝并从按键页切走后，再卸载整页；切回时重新挂载。
                pageMount.unmountWorkItem?.cancel()
                let mounted = pageMount
                let item = DispatchWorkItem { [weak mounted] in
                    guard let mounted else { return }
                    guard model.tab == 0 else { return }
                    mounted.keysMounted = false
                    mounted.unmountWorkItem = nil
                }
                mounted.unmountWorkItem = item
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.32, execute: item)
            }
        }
        // 不在 didBecomeActive 里强读键位表：
        // 从 Dock 唤回时恰好是窗口缩放动画，USB 读取完成后 84 键整树重绘会直接卡一帧。
        // 键位表只在本机配置变化或连接完成时发布，切页不再额外刷新。
    }

    @AppStorage("appThemeV2") private var theme: String = "light"

    // MARK: - 灯光页

    private func lightingView(seam progress: CGFloat) -> some View {
        let t = min(max(progress, 0), 1)
        let seamGap = 14 * (1 - t)
        let leftWidth = 486 + (14 - seamGap) / 2

        return HStack(alignment: .top, spacing: seamGap) {
            ConceptPanel(showsSurface: false) {
                VStack(alignment: .leading, spacing: 12) {
                    ConceptPanelTitle(icon: "sparkles", title: "灯效", subtitle: "20 种模式")
                    effectGrid
                    Spacer(minLength: 0)
                }
            }
            .frame(width: leftWidth)

            ConceptPanel(showsSurface: false) {
                VStack(alignment: .leading, spacing: 13) {
                    ConceptPanelTitle(icon: "slider.horizontal.3", title: "颜色与参数")

                    lightingControlRow("亮度") { brightnessInline }
                    lightingControlRow("速度") { speedInline }

                    Divider().opacity(0.35)

                    lightingControlRow("颜色") { colorSidePanel }

                    Divider().opacity(0.35)

                    lightingControlRow("逐键") { perKeyInline }

                    Spacer(minLength: 0)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var showsKeysContent: Bool {
        seam >= 0.995
    }

    /// 灯效页两张卡 ↔ 按键页一张整卡：只让接缝和内侧圆角开合。
    /// 内容不交叉淡化：卡片完全合上/刚开始打开时才换页，避免两套内容重叠。
    private var pageDeck: some View {
        ZStack(alignment: .topLeading) {
            SeamPanelSurface(progress: seam)
                .animation(.easeInOut(duration: 0.24), value: seam)

            ZStack(alignment: .topLeading) {
                lightingView(seam: seam)
                    .animation(.easeInOut(duration: 0.24), value: seam)
                    .opacity(showsKeysContent ? 0 : 1)
                    .allowsHitTesting(!showsKeysContent)
                    .accessibilityHidden(showsKeysContent)

                if pageMount.keysMounted {
                    ConceptKeysView()
                        .environmentObject(model)
                        .environmentObject(model.macroSession)
                        .opacity(showsKeysContent ? 1 : 0)
                        .allowsHitTesting(showsKeysContent)
                        .accessibilityHidden(!showsKeysContent)
                }
            }
            .mask(
                SeamContentMask(progress: seam)
                    .animation(.easeInOut(duration: 0.24), value: seam)
            )
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var effectGrid: some View {
        VStack(alignment: .leading, spacing: 8) {
            ForEach(0..<5, id: \.self) { row in
                HStack(spacing: 8) {
                    ForEach(0..<4, id: \.self) { col in
                        effectCard(row * 4 + col + 1)
                    }
                }
            }
        }
    }

    private func lightingControlRow<Content: View>(_ title: String,
                                                   @ViewBuilder content: () -> Content) -> some View {
        HStack(alignment: .center, spacing: 10) {
            Text(title)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)
                .frame(width: 32, alignment: .leading)
            content()
            Spacer(minLength: 0)
        }
    }

    private func effectCard(_ i: Int) -> some View {
        let selected = model.state.uiEffect == i
        return Button {
            model.applyEffect(i)
        } label: {
            HStack(spacing: 8) {
                Text("\(i)")
                    .font(.system(size: 10, weight: .semibold, design: .monospaced))
                    .foregroundStyle(selected ? Color.white : Color.secondary)
                    .frame(width: 20, height: 20)
                    .background(Circle().fill(selected
                        ? (scheme == .dark ? GMTheme.Dark.accent : Color.gmAccent)
                        : (scheme == .dark ? GMTheme.Dark.controlFill : Color.primary.opacity(0.08))))
                Text(effectName(i))
                    .font(.system(size: 12))
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .frame(width: 104, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                .fill(selected
                    ? (scheme == .dark ? GMTheme.Dark.effectSelected : Color.gmAccent.opacity(0.14))
                    : (scheme == .dark ? GMTheme.Dark.effectIdle : Color.primary.opacity(0.04))))
            .overlay(RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                .strokeBorder(selected
                    ? (scheme == .dark ? GMTheme.Dark.effectBorder : Color.gmAccent.opacity(0.55))
                    : Color.clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .disabled(model.busy || !model.connected)
    }

    private var currentEffectSupportsColor: Bool {
        KeyboardModel.supportsColor(model.state.uiEffect)
    }

    private var currentEffectSupportsBrightness: Bool {
        model.state.uiEffect != 20
    }

    private var currentEffectSupportsSpeed: Bool {
        model.state.uiEffect != 15 && model.state.uiEffect != 19 && model.state.uiEffect != 20
    }

    private var currentEffectSupportsPerKey: Bool {
        model.state.uiEffect == 19
    }

    private var colorControlsEnabled: Bool {
        model.connected && !(model.busy && !model.colorWriteActive) && currentEffectSupportsColor
    }

    /// 当前灯效实际写入的颜色对应哪个预设色块；随机彩色和彩虹类灯效返回 nil。
    private var selectedPresetIndex: Int? {
        guard currentEffectSupportsColor, !model.randomColor else { return nil }
        return KeyboardModel.lightingPresetIndex(rgb: model.rgbOf(model.appliedColor))
    }

    /// 当前灯效用的是自定义色时，选中框落在自定义取色器上。
    private var customColorIsSelected: Bool {
        guard currentEffectSupportsColor, !model.randomColor, selectedPresetIndex == nil else { return false }
        let applied = model.rgbOf(model.appliedColor)
        let custom = model.rgbOf(model.customColor)
        return applied.0 == custom.0 && applied.1 == custom.1 && applied.2 == custom.2
    }

    private var customColorIsLight: Bool {
        let (r, g, b) = model.rgbOf(model.customColor)
        let luminance = 0.2126 * Double(r) + 0.7152 * Double(g) + 0.0722 * Double(b)
        return luminance > 127.5
    }

    private var customColorWell: some View {
        ZStack {
            RGBColorPicker(color: $model.customColor,
                           help: "自定义颜色：单击调整 RGB",
                           isEnabled: currentEffectSupportsColor)
            Image(systemName: "eyedropper")
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(customColorIsLight ? Color.black : Color.white)
                .shadow(color: customColorIsLight ? Color.white.opacity(0.16) : Color.black.opacity(0.30),
                        radius: 0.8, x: 0, y: 0.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
        .frame(width: 33, height: 32)
        .overlay(
            ColorSelectionRing(diameter: 34)
                .opacity(customColorIsSelected ? 1 : 0)
        )
        .animation(.easeInOut(duration: 0.18), value: customColorIsSelected)
        .help(customColorIsSelected
              ? "自定义颜色：当前颜色 · 单击调整 RGB"
              : "自定义颜色：单击调整 RGB")
    }

    private var customColorGroup: some View {
        HStack(spacing: 4) {
            customColorWell
            Button("应用") { model.applyCustomRGB() }
                .buttonStyle(InlineTextButtonStyle(prominent: true))
                .frame(width: 36, height: 28)
                .disabled(!colorControlsEnabled)
        }
        .padding(.horizontal, 2)
        .frame(width: 77, height: 32)
        .background(
            RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                .fill(scheme == .dark ? GMTheme.Dark.controlFill : Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                .strokeBorder(scheme == .dark ? GMTheme.Dark.controlBorder : Color.secondary.opacity(0.25),
                              lineWidth: 1)
        )
    }

    private var colorSidePanel: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "paintpalette")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.secondary)
                .frame(width: 28, height: 32)
                .help(currentEffectSupportsColor ? "调节灯效颜色" : "此灯效不支持颜色调节")

            VStack(alignment: .leading, spacing: 8) {
                HStack(spacing: 5) {
                    RandomColorButton(isOn: model.randomColor,
                                      help: model.randomColor ? "混色已开启，点击恢复固定颜色" : "混色：开启随机彩色") {
                        let on = !model.randomColor
                        model.randomColor = on
                        model.applyRandomColor(on)
                    }
                    .frame(width: 36, height: 32)
                    .disabled(!colorControlsEnabled)

                    ForEach(0..<4, id: \.self) { c in
                        SwatchButton(color: swatchColor(c),
                                     help: presetName(c),
                                     isSelected: selectedPresetIndex == c) {
                            model.applyColor(c)
                        }
                        .frame(width: 36, height: 32)
                        .disabled(!colorControlsEnabled)
                    }
                }

                HStack(spacing: 5) {
                    ForEach(4..<7, id: \.self) { c in
                        SwatchButton(color: swatchColor(c),
                                     help: presetName(c),
                                     isSelected: selectedPresetIndex == c) {
                            model.applyColor(c)
                        }
                        .frame(width: 36, height: 32)
                        .disabled(!colorControlsEnabled)
                    }

                    customColorGroup
                }
            }
            .frame(height: 72, alignment: .top)
        }
        .opacity(currentEffectSupportsColor ? 1 : 0.35)
    }

    private var brightnessInline: some View {
        HStack(spacing: 10) {
            Button { model.toggleBrightness() } label: {
                Image(systemName: sunlightSymbol)
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(Color.secondary)
                    .frame(width: 28, height: 24)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(currentEffectSupportsBrightness
                  ? (displayBrightness == 0 ? "恢复上次亮度" : "亮度调到 0")
                  : "关闭模式下亮度不可调")
            .disabled(model.busy || !model.connected)

            BrightnessLevelBar()
        }
        .opacity(currentEffectSupportsBrightness ? (model.connected && !model.busy ? 1 : 0.5) : 0.35)
        .allowsHitTesting(model.connected && !model.busy && currentEffectSupportsBrightness)
    }

    private var speedInline: some View {
        HStack(spacing: 10) {
            speedGlyph
                .frame(width: 28, height: 24)
            SpeedLevelBar()
        }
        .help(currentEffectSupportsSpeed ? "点击或拖动调节速度：慢 → 快" : "此灯效不支持速度调节")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("速度")
        .accessibilityValue("\(displaySpeed)/5")
        .opacity(currentEffectSupportsSpeed ? (model.connected && !model.busy ? 1 : 0.5) : 0.35)
        .allowsHitTesting(model.connected && !model.busy && currentEffectSupportsSpeed)
    }

    private var speedGlyph: some View {
        ZStack {
            SnailGlyph(color: .secondary)
                .opacity(displaySpeed == 1 ? 1 : 0)
                .scaleEffect(displaySpeed == 1 ? 1 : 0.86)
            Image(systemName: "tortoise")
                .opacity(displaySpeed == 2 || displaySpeed == 3 ? 1 : 0)
                .scaleEffect(displaySpeed == 2 || displaySpeed == 3 ? 1 : 0.86)
            Image(systemName: "hare")
                .opacity(displaySpeed >= 4 ? 1 : 0)
                .scaleEffect(displaySpeed >= 4 ? 1 : 0.86)
        }
        .font(.system(size: 16, weight: .semibold))
        .foregroundStyle(.secondary)
        .animation(.easeInOut(duration: 0.22), value: displaySpeed)
    }

    private var displaySpeed: Int {
        model.speedPreview ?? (5 - model.state.colorIndex)
    }

    private var displayBrightness: Int {
        model.brightnessPreview ?? model.state.brightness
    }

    private var sunlightSymbol: String {
        switch displayBrightness {
        case 0: return "sun.min"
        case 1...2: return "sun.min.fill"
        case 3...4: return "sun.max"
        default: return "sun.max.fill"
        }
    }


    private var perKeyInline: some View {
        HStack(spacing: 10) {
            Image(systemName: "square.grid.3x3")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.secondary)
                .frame(width: 28, height: 24)
                .help(currentEffectSupportsPerKey ? "逐键颜色（灯效 19）" : "逐键颜色仅在灯效 19 可用")

            HStack(spacing: 5) {
                RGBColorPicker(color: $model.perKeyMainColor,
                               diameter: 28,
                               help: "逐键主色（独立于灯效颜色区的自定义颜色）",
                               isEnabled: currentEffectSupportsPerKey)
                    .frame(width: 36, height: 32)

                Button { model.applyPerKeyMainColor() } label: {
                    Text("整板应用主色")
                }
                .buttonStyle(InlineTextButtonStyle())
                .frame(width: 77, height: 32)
                .disabled(model.busy || !model.connected)

                Button { model.showPerKeyEditor = true } label: {
                    Text("编辑逐键颜色")
                }
                .buttonStyle(InlineTextButtonStyle())
                .frame(width: 77, height: 32)
            }
            .frame(width: 200, height: 32)
        }
        .opacity(currentEffectSupportsPerKey ? 1 : 0.35)
        .allowsHitTesting(currentEffectSupportsPerKey)
        .sheet(isPresented: $model.showPerKeyEditor) {
            PerKeyColorView().environmentObject(model)
        }
    }

    private func effectName(_ i: Int) -> String {
        GM840Effects.names[i] ?? "未知"
    }

    private func presetName(_ i: Int) -> String {
        switch i {
        case 0: return "预设 1 · 红 FF0000"
        case 1: return "预设 2 · 橙 FF7A00"
        case 2: return "预设 3 · 黄 FFFF00"
        case 3: return "预设 4 · 绿 00FF00"
        case 4: return "预设 5 · 青 00FFFF"
        case 5: return "预设 6 · 蓝 0000FF"
        default: return "预设 7 · 紫 FF00FF"
        }
    }

    private func swatchColor(_ i: Int) -> Color {
        switch i {
        case 0: return .red
        case 1: return .orange
        case 2: return .yellow
        case 3: return .green
        case 4: return .cyan
        case 5: return .blue
        default: return .purple
        }
    }
}

