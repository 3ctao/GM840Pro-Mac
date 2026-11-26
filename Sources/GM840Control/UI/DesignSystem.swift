// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import QuartzCore
import Darwin

// MARK: - 设计系统（macOS 系统设置风）

extension Color {
    /// 冷雾蓝主色：比系统蓝更安静，和概念图的亚克力/雾面底色一致。
    static let gmAccent = Color(red: 0.455, green: 0.545, blue: 0.725)
    static let gmAccentDeep = Color(red: 0.345, green: 0.435, blue: 0.625)
    /// 危险胶囊的哑光砖红：降低饱和度，避免纯系统红在深色底上过跳。
    static let gmDanger = Color(red: 0.72, green: 0.30, blue: 0.29)
}

/// 「月光石墨」深色主题的一组固定色值。
/// 只在 dark appearance 下使用，浅色仍沿用原来的冷雾蓝纸张色。
// MARK: - 主题
enum GMTheme {
    /// 浅色不是纯白纸面：概念图是带冷灰玻璃层次的银白，卡片略暗于键帽。
    enum Light {
        static let canvasTop = Color(red: 0.929, green: 0.941, blue: 0.957)      // #EDF0F4
        static let canvasBottom = Color(red: 0.824, green: 0.859, blue: 0.902)   // #D2DBE6
        static let canvasVignette = Color(red: 0.15, green: 0.23, blue: 0.34)

        static let sidebar = Color(red: 0.914, green: 0.925, blue: 0.945)        // #E9ECF1
        static let sidebarDivider = Color(red: 0.784, green: 0.816, blue: 0.859) // #C8D0DB
        static let sidebarSelected = Color(red: 0.427, green: 0.478, blue: 0.647) // #6D7AA5

        static let panelTop = Color(red: 0.957, green: 0.965, blue: 0.976)       // #F4F6F9
        static let panelBottom = Color(red: 0.910, green: 0.925, blue: 0.945)    // #E8ECF1
        static let panelBorder = Color(red: 0.55, green: 0.62, blue: 0.70).opacity(0.20)
        static let panelShadow = Color(red: 0.12, green: 0.18, blue: 0.28).opacity(0.18)

        static let stageTop = Color(red: 0.945, green: 0.957, blue: 0.973)
        static let stageBottom = Color(red: 0.624, green: 0.686, blue: 0.761)    // #9FAFC2
        static let stageBorder = Color.white.opacity(0.98)
        static let stageShadow = Color(red: 0.08, green: 0.13, blue: 0.22).opacity(0.26)

        static let keyTop = Color(red: 0.933, green: 0.945, blue: 0.961)          // #EEF1F5
        static let keyBottom = Color(red: 0.847, green: 0.875, blue: 0.910)       // #D8DFE8
        static let keyStroke = Color(red: 0.490, green: 0.545, blue: 0.620).opacity(0.40)
        static let selectedKeyStroke = Color(red: 0.145, green: 0.180, blue: 0.235).opacity(0.58)

        static let controlFill = Color.white.opacity(0.66)
        static let controlBorder = Color(red: 0.72, green: 0.76, blue: 0.82).opacity(0.42)

        static let accent = Color(red: 0.455, green: 0.529, blue: 0.690)
        static let accentDeep = Color(red: 0.365, green: 0.435, blue: 0.600)
    }

    enum Dark {
        static let canvasTop = Color(red: 0.082, green: 0.102, blue: 0.153)      // #151A27
        static let canvasBottom = Color(red: 0.114, green: 0.141, blue: 0.196)   // #1D2432
        static let canvasGlow = Color(red: 0.34, green: 0.44, blue: 0.60)

        static let sidebar = Color(red: 0.133, green: 0.149, blue: 0.192)        // #222631
        static let sidebarDivider = Color.white.opacity(0.07)
        static let sidebarSelected = Color(red: 0.467, green: 0.514, blue: 0.651) // #7783A6

        static let panelTop = Color(red: 0.169, green: 0.196, blue: 0.251)       // #2B3240
        static let panelBottom = Color(red: 0.141, green: 0.169, blue: 0.220)    // #242B38
        static let panelBorder = Color.white.opacity(0.08)
        static let panelShadow = Color.black.opacity(0.22)

        static let stageTop = Color(red: 0.165, green: 0.204, blue: 0.259)       // #2A3442
        static let stageBottom = Color(red: 0.106, green: 0.125, blue: 0.188)    // #1B2030
        static let stageBorder = Color.white.opacity(0.12)
        static let stageShadow = Color.black.opacity(0.26)

        static let keyFill = Color(red: 0.184, green: 0.223, blue: 0.278)        // #2F3947
        static let keyStroke = Color.white.opacity(0.10)
        static let selectedKeyStroke = Color(red: 0.510, green: 0.600, blue: 0.745) // #8299BE

        static let accent = Color(red: 0.431, green: 0.518, blue: 0.659)         // #6E84A8
        static let accentSoft = Color(red: 0.510, green: 0.600, blue: 0.745)     // #8299BE

        static let controlFill = Color(red: 0.153, green: 0.192, blue: 0.247)    // #27313F
        static let controlBorder = Color.white.opacity(0.09)
        static let track = Color(red: 0.169, green: 0.208, blue: 0.271)          // #2B3545
        static let effectIdle = Color(red: 0.165, green: 0.192, blue: 0.243)     // #2A313E
        static let effectSelected = Color(red: 0.169, green: 0.200, blue: 0.255) // #2B3341
        static let effectBorder = Color(red: 0.510, green: 0.600, blue: 0.745)   // #8299BE
        static let statusFill = Color(red: 0.157, green: 0.188, blue: 0.231)     // #28303B
        static let tipFill = Color(red: 0.157, green: 0.184, blue: 0.235)        // #282F3C
        static let footerFill = Color(red: 0.145, green: 0.176, blue: 0.227)     // #252D3A
        static let textPrimary = Color(red: 0.906, green: 0.933, blue: 0.973)    // #E7EEF8
        static let textSecondary = Color(red: 0.651, green: 0.710, blue: 0.776)  // #A6B5C6
        static let textTertiary = Color(red: 0.427, green: 0.486, blue: 0.557)   // #6D7C8E
    }
}

// MARK: - 设计变量
enum DS {
    /// 外层卡片
    static let cardRadius: CGFloat = 14
    /// 普通控件、按钮、输入框、列表行、滑条
    static let controlRadius: CGFloat = 8
    /// 键帽（独立物理隐喻，不跟卡片同半径）
    static let keyRadius: CGFloat = 5
    /// 图例小方块等微型标记
    static let dotRadius: CGFloat = 2
    static let cardPadding: CGFloat = 14
    static let sectionSpacing: CGFloat = 14
}

/// 按键页里的紧凑操作按钮：和灯效页「应用」同一套体量，
/// 统一高度/圆角/内边距，不再混用 borderedProminent 与纯文字按钮。
/// 主色/危险色只做单色平铺，不用渐变、描边或投影，保持纯平。
struct ConceptPillButtonStyle: ButtonStyle {
    enum Kind { case primary, secondary, danger }
    var kind: Kind = .secondary

    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.colorScheme) private var scheme

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 10.5, weight: .medium))
            .lineLimit(1)
            .minimumScaleFactor(0.85)
            .foregroundStyle(foreground)
            .padding(.horizontal, 10)
            .frame(height: 22)
            .background(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .fill(backgroundStyle)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6.5, style: .continuous)
                    .strokeBorder(borderColor, lineWidth: 0.8)
            )
            .contentShape(RoundedRectangle(cornerRadius: 6.5, style: .continuous))
            .opacity(configuration.isPressed ? 0.86 : 1)
            .animation(.easeOut(duration: 0.1), value: configuration.isPressed)
    }

    private var backgroundStyle: AnyShapeStyle {
        if !isEnabled {
            return AnyShapeStyle(Color.primary.opacity(scheme == .dark ? 0.060 : 0.030))
        }
        switch kind {
        case .primary:
            // 与选中标签同一枚冷雾蓝，纯平实色。
            return AnyShapeStyle(Color.gmAccent)
        case .danger:
            return AnyShapeStyle(Color.gmDanger)
        case .secondary:
            return AnyShapeStyle(scheme == .dark
                ? Color.white.opacity(0.075)
                : Color.primary.opacity(0.060))
        }
    }

    private var foreground: Color {
        if !isEnabled { return Color.primary.opacity(scheme == .dark ? 0.56 : 0.62) }
        switch kind {
        case .primary, .danger: return .white
        case .secondary: return Color.primary.opacity(scheme == .dark ? 0.82 : 0.78)
        }
    }

    private var borderColor: Color {
        guard kind == .secondary else { return .clear }
        if !isEnabled { return Color.primary.opacity(scheme == .dark ? 0.05 : 0.06) }
        return Color.primary.opacity(scheme == .dark ? 0.07 : 0.10)
    }
}

// MARK: - 面板

/// 卡片底：macOS「系统设置」式实底卡片（不做实时毛玻璃/液态玻璃采样——
/// 滚动时每帧重新采样背景正是掉帧的根源）
struct PanelBackground: View {
    var radius: CGFloat = DS.cardRadius

    var body: some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color(nsColor: .controlBackgroundColor))
    }
}


/// 主题切换时盖在整窗内容上的旧外观快照。
/// 页面和键盘在同一张位图里一起淡出，不会出现各走一套动画、速度不一致。
/// 它只负责这 0.18 秒的视觉过渡，不接收点击，也不进入辅助功能树。
final class PassthroughSnapshotView: NSImageView {
    override func hitTest(_ point: NSPoint) -> NSView? { nil }
}

/// 窗口配置：标准「系统设置」式不透明窗口（实底背景，滚动时不重建全窗模糊），
/// 内容仍扩展到标题栏下方，标题栏与内容同色。
/// 外观直接写 NSApp.appearance（不用 SwiftUI preferredColorScheme，后者回到「跟随系统」时会卡在旧外观）：
/// 深色=darkAqua、浅色=aqua、跟随系统=nil 并监听系统外观切换。
/// 主题切换不复制 SwiftUI 视图，只把切换前的整窗内容截成一张位图；
/// 页面与键盘被同一张快照覆盖，再以同一个时长和曲线一起淡出。
struct WindowConfigurator: NSViewRepresentable {
    var theme: String = "system"

    private static let snapshotID = NSUserInterfaceItemIdentifier("gmThemeSnapshot")

    private typealias CGWindowCapture = @convention(c) (
        CGRect, CGWindowListOption, CGWindowID, CGWindowImageOption
    ) -> CGImage?

    /// `CGWindowListCreateImage` 在 macOS 15 标记为废弃，但 WindowServer 的读取路径仍然可用。
    /// 自己窗口的快照由 WindowServer 直接给，比 `cacheDisplay` 走一遍 SwiftUI 绘制快得多。
    private static let captureWindow: CGWindowCapture? = {
        guard let handle = dlopen(
            "/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics",
            RTLD_LAZY
        ), let symbol = dlsym(handle, "CGWindowListCreateImage") else {
            return nil
        }
        return unsafeBitCast(symbol, to: CGWindowCapture.self)
    }()

    final class Coordinator {
        var theme = "system"
        var appliedTheme: String?
        weak var window: NSWindow?
        private var systemObserver: NSObjectProtocol?

        init() {
            systemObserver = DistributedNotificationCenter.default().addObserver(
                forName: NSNotification.Name("AppleInterfaceThemeChangedNotification"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                guard let self, self.theme == "system", let w = self.window else { return }
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) {
                    WindowConfigurator.applyAppearance("system", to: w, animated: false)
                }
            }
        }

        deinit {
            if let systemObserver {
                DistributedNotificationCenter.default().removeObserver(systemObserver)
            }
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> NSView {
        let v = NSView()
        let coordinator = context.coordinator
        coordinator.theme = theme
        DispatchQueue.main.async {
            guard let w = v.window else { return }
            coordinator.window = w
            w.styleMask.insert(.fullSizeContentView)
            w.titlebarAppearsTransparent = true
            w.titleVisibility = .hidden
            w.titlebarSeparatorStyle = .none
            w.isOpaque = true
            w.backgroundColor = NSColor(name: nil) { appearance in
                if appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua {
                    return NSColor(calibratedRed: 0.082, green: 0.102, blue: 0.153, alpha: 1)
                }
                return NSColor(calibratedRed: 0.965, green: 0.976, blue: 0.992, alpha: 1)
            }
            w.isMovableByWindowBackground = false
            if !UserDefaults.standard.bool(forKey: "conceptWindowFrameV2") {
                var frame = w.frame
                frame.size = NSSize(width: 1280, height: 888)
                w.setFrame(frame, display: true)
                w.center()
                UserDefaults.standard.set(true, forKey: "conceptWindowFrameV2")
            }
            Self.applyAppearance(theme, to: w, animated: false)
            coordinator.appliedTheme = theme
        }
        return v
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        let coordinator = context.coordinator
        coordinator.theme = theme
        coordinator.window = nsView.window
        guard let w = nsView.window else { return }
        guard coordinator.appliedTheme != theme else { return }
        Self.applyAppearance(theme, to: w, animated: true)
        coordinator.appliedTheme = theme
    }

    private static func applyAppearance(_ theme: String, to window: NSWindow, animated: Bool) {
        let target: NSAppearance? = {
            switch theme {
            case "dark": return NSAppearance(named: .darkAqua)
            case "light": return NSAppearance(named: .aqua)
            default: return nil
            }
        }()

        if let target {
            if NSApp.appearance?.name == target.name && window.appearance == nil { return }
        } else if NSApp.appearance == nil && window.appearance == nil {
            return
        }

        // 先把旧外观的整窗内容截成一张位图盖上去，再切 appearance。
        // 页面和键盘天然在同一张图里，后面只淡这一张图，两者速度完全一致。
        var snapshotView: NSImageView?
        if animated,
           !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion,
           let contentView = window.contentView {
            contentView.subviews
                .filter { $0.identifier == Self.snapshotID }
                .forEach { $0.removeFromSuperview() }

            if let snapshot = Self.snapshotImage(of: window, contentView: contentView) {
                let overlay = PassthroughSnapshotView(frame: contentView.bounds)
                overlay.identifier = Self.snapshotID
                overlay.image = snapshot
                overlay.imageScaling = .scaleAxesIndependently
                overlay.autoresizingMask = [.width, .height]
                overlay.setAccessibilityElement(false)
                overlay.setAccessibilityHidden(true)
                overlay.wantsLayer = true
                contentView.addSubview(overlay)
                snapshotView = overlay
            }
        }

        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0
        NSAnimationContext.current.allowsImplicitAnimation = false
        NSApp.appearance = target
        window.appearance = nil
        NSAnimationContext.endGrouping()

        // 等新外观在下一轮绘制里就位后，再用同一段 0.18s 曲线淡出旧快照。
        // 页面与键盘始终由同一张快照承载，不再各跑一套补间。
        if let snapshotView {
            DispatchQueue.main.async {
                NSAnimationContext.runAnimationGroup { context in
                    context.duration = 0.18
                    context.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
                    context.allowsImplicitAnimation = true
                    snapshotView.animator().alphaValue = 0
                } completionHandler: {
                    snapshotView.removeFromSuperview()
                }
            }
        }
        // 不在点击回调里同步 displayIfNeeded：让 SwiftUI 在下一帧异步重绘，
        // 避免把整树布局/绘制的耗时塞进主线程。
    }

    private static func snapshotImage(of window: NSWindow, contentView: NSView) -> NSImage? {
        let windowNumber = window.windowNumber
        if windowNumber > 0, let capture = captureWindow,
           let cgImage = capture(.null, .optionIncludingWindow, CGWindowID(windowNumber),
                                 [.boundsIgnoreFraming, .bestResolution]) {
            return NSImage(cgImage: cgImage, size: contentView.bounds.size)
        }

        // 没有屏幕读取权限时退回视图缓存绘制；较慢，但不会让过渡直接消失。
        guard contentView.bounds.width > 0, contentView.bounds.height > 0,
              let rep = contentView.bitmapImageRepForCachingDisplay(in: contentView.bounds) else {
            return nil
        }
        contentView.cacheDisplay(in: contentView.bounds, to: rep)
        let image = NSImage(size: contentView.bounds.size)
        image.addRepresentation(rep)
        return image
    }
}

/// 通用的小浮层锚点：原生 NSPopover + 自己控制的 0.18s 淡入/位移。
/// 视觉效果和色板一致：从图标方向“放出来”，关闭时缩短淡出。
// MARK: - 弹层
struct AnchoredPopover<Content: View>: NSViewRepresentable {
    @Binding var isPresented: Bool
    var preferredEdge: NSRectEdge
    var openOffset: CGFloat
    var content: Content

    init(isPresented: Binding<Bool>,
         preferredEdge: NSRectEdge = .maxY,
         openOffset: CGFloat = 8,
         @ViewBuilder content: () -> Content) {
        self._isPresented = isPresented
        self.preferredEdge = preferredEdge
        self.openOffset = openOffset
        self.content = content()
    }

    final class AnchorView: NSView {
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }

    final class Coordinator: NSObject, NSPopoverDelegate {
        var isPresented: Binding<Bool>
        var content: Content
        var preferredEdge: NSRectEdge
        var openOffset: CGFloat
        weak var anchor: NSView?
        var popover: NSPopover?
        private var closing = false
        private var allowClose = false
        private var closeRequestedByState = false

        init(isPresented: Binding<Bool>, content: Content, preferredEdge: NSRectEdge, openOffset: CGFloat) {
            self.isPresented = isPresented
            self.content = content
            self.preferredEdge = preferredEdge
            self.openOffset = openOffset
        }

        func prepareIfNeeded() {
            guard popover == nil else { return }
            let pop = NSPopover()
            pop.behavior = .transient
            pop.animates = false
            pop.delegate = self
            let host = NSHostingController(rootView: content)
            pop.contentViewController = host
            host.view.layoutSubtreeIfNeeded()
            let fit = host.view.fittingSize
            pop.contentSize = NSSize(width: max(230, fit.width), height: max(1, fit.height))
            popover = pop
        }

        func update(presented: Bool) {
            if presented {
                present()
            } else if let pop = popover, pop.isShown {
                closeRequestedByState = true
                pop.performClose(nil)
            }
        }

        func present() {
            guard let anchor else { return }
            prepareIfNeeded()
            guard let pop = popover, !pop.isShown else { return }
            pop.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: preferredEdge)
            guard let window = pop.contentViewController?.view.window else { return }
            let finalFrame = window.frame
            var startFrame = finalFrame
            startFrame.origin.y += openOffset
            window.setFrame(startFrame, display: false)
            window.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(finalFrame, display: true)
                window.animator().alphaValue = 1
            }
        }

        func popoverShouldClose(_ popover: NSPopover) -> Bool {
            if allowClose {
                allowClose = false
                closeRequestedByState = false
                isPresented.wrappedValue = false
                return true
            }
            // 原生 transient 弹层会把“点击锚点按钮”也当成点外面。
            // 如果这次关闭是按钮 mouseDown 触发的，先拒绝自动关闭，
            // 让按钮自己的 mouseUp 去 toggle，避免松手慢时关闭后又被重新打开。
            if !closeRequestedByState, isMouseInsideAnchor() {
                return false
            }
            closeRequestedByState = false
            guard !closing else { return false }
            closing = true
            guard let window = popover.contentViewController?.view.window else {
                isPresented.wrappedValue = false
                closing = false
                return true
            }
            var endFrame = window.frame
            endFrame.origin.y += openOffset - 2
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().setFrame(endFrame, display: true)
                window.animator().alphaValue = 0
            } completionHandler: {
                self.allowClose = true
                popover.performClose(nil)
                self.closing = false
            }
            return false
        }

        private func isMouseInsideAnchor() -> Bool {
            guard let anchor, let window = anchor.window else { return false }
            let rectInWindow = anchor.convert(anchor.bounds, to: nil)
            let rectOnScreen = window.convertToScreen(rectInWindow)
            return rectOnScreen.contains(NSEvent.mouseLocation)
        }

        func popoverDidClose(_ notification: Notification) {
            closing = false
            closeRequestedByState = false
        }
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isPresented: $isPresented, content: content, preferredEdge: preferredEdge, openOffset: openOffset)
    }

    func makeNSView(context: Context) -> AnchorView {
        let view = AnchorView()
        context.coordinator.anchor = view
        context.coordinator.prepareIfNeeded()
        return view
    }

    func updateNSView(_ nsView: AnchorView, context: Context) {
        context.coordinator.anchor = nsView
        context.coordinator.update(presented: isPresented)
    }
}

/// 说明文字（次要、小号）
struct NoteText: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: 11))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }
}

private final class RGBSlidersState: ObservableObject {
    @Published var red: Double = 0
    @Published var green: Double = 0
    @Published var blue: Double = 0
}

/// 仅 R/G/B 三通道的圆形取色器；亮度由灯光页单独控制。
/// 使用关闭动画的 NSPopover，自己控制短淡入淡出，避免系统 popover 的慢动画。
// MARK: - 取色器
struct RGBColorPicker: View {
    @Binding var color: Color
    var diameter: CGFloat = 28
    var help: String = "RGB 取色"
    var isEnabled: Bool = true

    var body: some View {
        ColorCircleControl(color: $color,
                           diameter: diameter,
                           isEnabled: isEnabled)
            .frame(width: diameter + 4, height: diameter + 4)
            .help(help)
    }
}

private final class ColorCircleButton: NSButton {
    var diameter: CGFloat = 28
    private let circleLayer = CALayer()

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        isBordered = false
        title = ""
        focusRingType = .none
        wantsLayer = true
        layer?.masksToBounds = false
        circleLayer.masksToBounds = false
        layer?.addSublayer(circleLayer)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func update(color: Color) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        let ns = NSColor(color).usingColorSpace(.deviceRGB) ?? .red
        circleLayer.frame = bounds.insetBy(dx: 2, dy: 2)
        circleLayer.cornerRadius = diameter / 2
        circleLayer.backgroundColor = ns.cgColor
        circleLayer.borderWidth = 1
        circleLayer.borderColor = NSColor.labelColor.withAlphaComponent(0.15).cgColor
        circleLayer.shadowColor = ns.cgColor
        circleLayer.shadowOpacity = 0.30
        circleLayer.shadowRadius = 3
        circleLayer.shadowOffset = CGSize(width: 0, height: -1)
        circleLayer.shadowPath = CGPath(ellipseIn: circleLayer.bounds, transform: nil)
        CATransaction.commit()
    }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        circleLayer.frame = bounds.insetBy(dx: 2, dy: 2)
        circleLayer.cornerRadius = diameter / 2
        circleLayer.shadowPath = CGPath(ellipseIn: circleLayer.bounds, transform: nil)
        CATransaction.commit()
    }

    /// 圆形边缘/右下角有时会差一个像素不响应，扩大 2pt 命中区。
    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return super.hitTest(point) }
        let local = convert(point, from: superview)
        if bounds.insetBy(dx: -2, dy: -2).contains(local) { return self }
        return super.hitTest(point)
    }
}

private struct ColorCircleControl: NSViewRepresentable {
    @Binding var color: Color
    var diameter: CGFloat
    var isEnabled: Bool = true

    final class Coordinator: NSObject, NSPopoverDelegate {
        var color: Binding<Color>
        var popover: NSPopover?
        private var closing = false
        private var allowClose = false

        init(color: Binding<Color>) {
            self.color = color
        }

        /// 预创建 popover 和 SwiftUI 内容，避免第一次点击时才构建视图。
        func prepareIfNeeded() {
            guard popover == nil else { return }
            let pop = NSPopover()
            pop.behavior = .transient
            pop.animates = false
            pop.delegate = self
            let root = RGBSlidersView(color: color)
                .environment(\.isEnabled, true)
            let host = NSHostingController(rootView: root)
            pop.contentViewController = host
            pop.contentSize = NSSize(width: 280, height: 132)
            popover = pop
        }

        @objc func clicked(_ sender: ColorCircleButton) {
            if let pop = popover, pop.isShown {
                pop.performClose(nil)
                return
            }
            prepareIfNeeded()
            // 每次打开都用当前 Binding 重建内容，避免复用上次的滑块状态。
            if let pop = popover {
                pop.contentViewController = NSHostingController(rootView: RGBSlidersView(color: color)
                    .environment(\.isEnabled, true))
            }
            popover?.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
            guard let window = popover?.contentViewController?.view.window else { return }
            // 最终位置只上移一点点，刚好避开圆形按钮和鼠标落点。
            var finalFrame = window.frame
            finalFrame.origin.y += 22
            var startFrame = finalFrame
            startFrame.origin.y -= 8
            window.setFrame(startFrame, display: false)
            window.alphaValue = 0
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.18
                context.timingFunction = CAMediaTimingFunction(name: .easeOut)
                window.animator().setFrame(finalFrame, display: true)
                window.animator().alphaValue = 1
            }
        }

        /// 关闭时走同样的短过渡，避免直接闪现消失。
        func popoverShouldClose(_ popover: NSPopover) -> Bool {
            if allowClose {
                allowClose = false
                return true
            }
            guard !closing else { return false }
            closing = true
            guard let window = popover.contentViewController?.view.window else { return true }
            var endFrame = window.frame
            endFrame.origin.y -= 6
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.12
                context.timingFunction = CAMediaTimingFunction(name: .easeIn)
                window.animator().setFrame(endFrame, display: true)
                window.animator().alphaValue = 0
            } completionHandler: {
                self.allowClose = true
                popover.performClose(nil)
                self.closing = false
            }
            return false
        }
    }

    func makeCoordinator() -> Coordinator { Coordinator(color: $color) }

    func makeNSView(context: Context) -> ColorCircleButton {
        let button = ColorCircleButton()
        button.frame = NSRect(x: 0, y: 0, width: diameter + 4, height: diameter + 4)
        button.diameter = diameter
        button.isEnabled = isEnabled
        button.target = context.coordinator
        button.action = #selector(Coordinator.clicked(_:))
        button.update(color: color)
        context.coordinator.prepareIfNeeded()
        return button
    }

    func updateNSView(_ button: ColorCircleButton, context: Context) {
        button.diameter = diameter
        button.isEnabled = isEnabled
        context.coordinator.color = $color
        button.update(color: color)
    }
}

private struct RGBSlidersView: View {
    @Binding var color: Color
    @StateObject private var state = RGBSlidersState()

    var body: some View {
        VStack(alignment: .leading, spacing: 11) {
            HStack {
                Text("RGB").font(.system(size: 13, weight: .semibold))
                Spacer()
                Circle()
                    .fill(color.gradient)
                    .frame(width: 22, height: 22)
                    .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
            }
            channel("R", value: $state.red, tint: .red)
            channel("G", value: $state.green, tint: .green)
            channel("B", value: $state.blue, tint: .blue)
        }
        .padding(14)
        .frame(width: 280)
        .onAppear { loadFromColor() }
        .onChange(of: color) { _ in loadFromColor() }
    }

    private func channel(_ label: String, value: Binding<Double>, tint: Color) -> some View {
        HStack(spacing: 8) {
            Text(label)
                .font(.system(size: 12, weight: .semibold, design: .monospaced))
                .foregroundStyle(tint)
                .frame(width: 12, alignment: .leading)
            Slider(value: Binding(
                get: { value.wrappedValue },
                set: { newValue in
                    value.wrappedValue = newValue.rounded()
                    commit()
                }
            ), in: 0...255)
            .tint(tint)
            Text("\(Int(value.wrappedValue))")
                .font(.system(size: 10.5, design: .monospaced))
                .foregroundStyle(.secondary)
                .frame(width: 30, alignment: .trailing)
        }
    }

    private func loadFromColor() {
        let ns = NSColor(color).usingColorSpace(.deviceRGB) ?? .red
        state.red = (ns.redComponent * 255).rounded()
        state.green = (ns.greenComponent * 255).rounded()
        state.blue = (ns.blueComponent * 255).rounded()
    }

    /// 仅写入 sRGB 三通道，透明度固定 1，不引入 HSV/灰度等其他取色方式。
    private func commit() {
        color = Color(.sRGB,
                      red: state.red / 255.0,
                      green: state.green / 255.0,
                      blue: state.blue / 255.0,
                      opacity: 1)
    }
}

struct RandomColorButton: View {
    let isOn: Bool
    var help: String = "随机彩色"
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(AngularGradient(
                    colors: [.red, .orange, .yellow, .green, .cyan, .blue, .purple, .pink, .red],
                    center: .center))
                .frame(width: 28, height: 28)
                .overlay(
                    Circle().strokeBorder(isOn ? Color.gmAccent : Color.primary.opacity(0.15),
                                          lineWidth: isOn ? 2 : 1)
                )
                .shadow(color: isOn ? Color.gmAccent.opacity(0.35) : Color.black.opacity(0.12),
                        radius: isOn ? 4 : 2, y: 1)
        }
        .buttonStyle(.plain)
        .help(help)
        .accessibilityLabel("随机彩色")
        .accessibilityValue(isOn ? "开" : "关")
    }
}

struct ColorSelectionRing: View {
    var diameter: CGFloat = 32

    var body: some View {
        ZStack {
            Circle()
                .strokeBorder(Color.gmAccent, lineWidth: 2)
                .frame(width: diameter, height: diameter)
            Circle()
                .strokeBorder(Color.primary.opacity(0.55), lineWidth: 1)
                .frame(width: diameter - 2, height: diameter - 2)
        }
    }
}

struct SwatchButton: View {
    let color: Color
    let help: String
    var isSelected: Bool = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Circle()
                .fill(color.gradient)
                .frame(width: 28, height: 28)
                .overlay(Circle().strokeBorder(Color.primary.opacity(0.15), lineWidth: 1))
                .shadow(color: color.opacity(0.35), radius: 3, y: 1)
                .overlay(
                    ColorSelectionRing()
                        .opacity(isSelected ? 1 : 0)
                )
                .animation(.easeInOut(duration: 0.18), value: isSelected)
        }
        .buttonStyle(.plain)
        .help(isSelected ? "\(help)（当前颜色）" : help)
        .accessibilityValue(isSelected ? "当前颜色" : "")
    }
}
