// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

/// 应用窗口生命周期管理：
/// - 关闭最后一个窗口时直接退出应用，避免进程后台空挂、Dock 图标无法唤回窗口的问题
/// - 若应用仍在运行且没有窗口，点击 Dock 图标时重新打开主窗口（兜底）
final class AppDelegate: NSObject, NSApplicationDelegate {
    /// 供主界面注入「重新打开窗口」的动作
    static weak var shared: AppDelegate?
    var openMainWindow: (() -> Void)?
    private var clickOutsideMonitor: Any?

    override init() {
        super.init()
        AppDelegate.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // 点击输入框以外的任何位置时，主动结束文字编辑。
        // SwiftUI 的 TextField 在点击非焦点区域时不一定退出 field editor，
        // 会出现光标一直闪、看起来还在输入的问题（循环次数、配置名称等都有）。
        clickOutsideMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { event in
            Self.endTextEditing(ifClickOutside: event)
            return event
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let clickOutsideMonitor {
            NSEvent.removeMonitor(clickOutsideMonitor)
        }
    }

    private static func endTextEditing(ifClickOutside event: NSEvent) {
        for window in NSApp.windows where window.isVisible {
            guard let editor = window.firstResponder as? NSTextView else { continue }
            if event.window === window, isPointInsideEditingField(event.locationInWindow, editor: editor) {
                continue
            }
            window.makeFirstResponder(nil)
        }
    }

    /// 点击区域仍在当前编辑框内时保留焦点（例如在框内拖动选择文字）。
    private static func isPointInsideEditingField(_ point: NSPoint, editor: NSTextView) -> Bool {
        if let field = editor.delegate as? NSTextField {
            let rectInWindow = field.convert(field.bounds, to: nil)
            if rectInWindow.contains(point) { return true }
        }
        let editorRect = editor.convert(editor.bounds, to: nil)
        return editorRect.contains(point)
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        true
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard !flag else { return true }
        // Cmd+H 隐藏或最小化后，优先恢复已有主窗口。
        // 不能直接 openWindow(id:)：SwiftUI 会重新走一遍窗口/视图构建，
        // 正好叠在系统唤出动画上，表现为掉帧甚至窗口闪一下。
        if let window = NSApp.windows.first(where: {
            $0.canBecomeMain && $0.title == "GM840 Pro 灯控"
        }) {
            NSApp.unhide(nil)
            if window.isMiniaturized { window.deminiaturize(nil) }
            window.makeKeyAndOrderFront(nil)
            return false
        }
        openMainWindow?()
        return true
    }
}

@main
struct GM840ControlApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @Environment(\.openWindow) private var openWindow
    @StateObject private var model = KeyboardModel()

    var body: some Scene {
        WindowGroup("GM840 Pro 灯控", id: "main") {
            ContentView().environmentObject(model)
                .frame(minWidth: 1180, minHeight: 820)
                .ignoresSafeArea()
                .onAppear {
                    AppDelegate.shared?.openMainWindow = {
                        openWindow(id: "main")
                    }
                }
        }
        .defaultSize(width: 1280, height: 860)
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
    }
}
