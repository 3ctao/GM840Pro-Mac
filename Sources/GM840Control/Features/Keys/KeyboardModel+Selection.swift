// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

@MainActor
extension KeyboardModel {
    // MARK: - 按键选中

    /// 离开按键页时收掉所有会吞键盘的监听。
    /// 按键页是常驻视图，不能依赖 SwiftUI 的 onDisappear。
    func leaveKeysPage() {
        if isRecordingMacro { stopMacroRecording() }
        if isCapturingComboKey { cancelComboKeyCapture() }
        if isDetectingMode { stopModeDetection() }
        KeyCaptureMonitor.shared.stop()
    }

    func selectKey(_ k: GMKey) {
        if isCapturingComboKey { cancelComboKeyCapture() }
        comboModifiers = 0
        comboKeyUsage = nil
        pendingRemapTargetLED = nil
        // 再次点按已选中的键：取消选中，键帽放下，面板回到未选择状态。
        if selectedKey?.id == k.id {
            selectedKey = nil
            return
        }
        selectedKey = k
    }

    // MARK: - 按键页：敲物理键盘直接选中键

    /// 录制宏、组合键捕键和硬件模式检测时，各自有更优先的事件监听；
    /// 这些状态下停掉选键监听，避免一次按键被两个功能同时消费。
    func refreshKeySelectionMonitor() {
        if let m = keySelectionMonitor {
            NSEvent.removeMonitor(m)
            keySelectionMonitor = nil
        }
        resetModifierTapState()
        guard tab == 1,
              !isRecordingMacro,
              !isCapturingComboKey,
              !isDetectingMode else { return }

        keySelectionMonitor = NSEvent.addLocalMonitorForEvents(
            matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] event in
            guard let self else { return event }
            return self.handleKeySelectionEvent(event)
        }
    }

    func handleKeySelectionEvent(_ event: NSEvent) -> NSEvent? {
        if event.type == .flagsChanged {
            return handleModifierTap(event)
        }
        if event.type == .leftMouseDown || event.type == .rightMouseDown || event.type == .otherMouseDown {
            // 按住修饰键再点鼠标时，不要让松开修饰键又改一次选中。
            resetModifierTapState()
            return event
        }
        guard event.type == .keyDown else { return event }
        guard keySelectionContextIsValid else {
            resetModifierTapState()
            return event
        }

        // CapsLock 短按要留给系统切换输入法，不参与按键直选。
        if event.keyCode == 57 { return event }

        // 修饰键本身走 flagsChanged，不在这里重复处理。
        if Self.selectionModifierKeyCodes.contains(event.keyCode) {
            pendingModifierTapCode = nil
            return event
        }

        // 任何普通键按下都终止正在等待的修饰键“单击”候选；
        // 带 ⌘⌃⌥⇧ 的按键随后直接放行，快捷键仍然优先。
        pendingModifierTapCode = nil
        if event.modifierFlags.intersection(Self.selectionChordModifiers).isEmpty {
            heldSelectionModifierCodes = []
        }
        if event.isARepeat { return nil }

        let blockedModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift]
        guard event.modifierFlags.intersection(blockedModifiers).isEmpty else { return event }

        guard let vk = VKKeyMap.vk(for: event.keyCode),
              let target = GMKeyLayout.keys.first(where: { $0.scancode == vk }) else {
            return event
        }

        selectKey(target)
        return nil
    }

    var keySelectionContextIsValid: Bool {
        guard tab == 1,
              !isRecordingMacro,
              !isCapturingComboKey,
              !isDetectingMode else { return false }

        // 弹窗、sheet、宏时间输入框等编辑状态优先，不能把输入抢成选键。
        if NSApp.modalWindow != nil { return false }
        if let window = NSApp.keyWindow,
           window.attachedSheet != nil || window.sheetParent != nil {
            return false
        }
        if let responder = NSApp.keyWindow?.firstResponder,
           responder is NSTextView || responder is NSTextField {
            return false
        }
        return true
    }

    func handleModifierTap(_ event: NSEvent) -> NSEvent? {
        // flagsChanged 必须原样放行，否则系统/App 收不到真实的修饰键状态，快捷键会坏掉。
        guard keySelectionContextIsValid else {
            resetModifierTapState()
            return event
        }
        guard let flag = modifierSelectionFlag(for: event.keyCode) else {
            // 非标准修饰键不参与；不要让它们留下半截候选。
            resetModifierTapState()
            return event
        }

        let pressed = event.modifierFlags.contains(flag)
        let otherFlags = event.modifierFlags
            .intersection(Self.selectionChordModifiers)
            .subtracting(flag)
        if pressed {
            heldSelectionModifierCodes.insert(event.keyCode)
            if pendingModifierTapCode == nil,
               heldSelectionModifierCodes.subtracting([event.keyCode]).isEmpty,
               otherFlags.isEmpty {
                pendingModifierTapCode = event.keyCode
            } else {
                // 已经有别的修饰键按着，这是一组组合键，不是单击。
                pendingModifierTapCode = nil
            }
        } else {
            heldSelectionModifierCodes.remove(event.keyCode)
            let wasTap = pendingModifierTapCode == event.keyCode
            pendingModifierTapCode = nil
            if wasTap, heldSelectionModifierCodes.isEmpty, otherFlags.isEmpty,
               let vk = VKKeyMap.vk(for: event.keyCode),
               let target = GMKeyLayout.keys.first(where: { $0.scancode == vk }) {
                selectKey(target)
            }
        }
        return event
    }

    func modifierSelectionFlag(for keyCode: UInt16) -> NSEvent.ModifierFlags? {
        switch keyCode {
        case 55, 54: return .command
        case 56, 60: return .shift
        case 58: return .option
        case 59, 62: return .control
        case 63: return .function
        default: return nil
        }
    }

    func resetModifierTapState() {
        pendingModifierTapCode = nil
        heldSelectionModifierCodes = []
    }

    // MARK: - 键盘硬件模式检测

    /// 让用户按左下角标着 Win 的物理键，读取 macOS 实际收到的键码。
    /// 硬件 Mac 模式下这颗键输出 Option；Windows 模式下输出 Command。
    func startModeDetection() {
        cancelComboKeyCapture()
        modeDetectionResult = nil
        modeDetectionDetail = "等待按键…"
        isDetectingMode = true
        NSApp.activate(ignoringOtherApps: true)
        KeyCaptureMonitor.shared.start { [weak self] code, isModifier, pressed in
            guard let self else { return false }
            return self.handleModeProbe(code: code, isModifier: isModifier, pressed: pressed)
        }
    }

    func stopModeDetection() {
        guard isDetectingMode else { return }
        isDetectingMode = false
        KeyCaptureMonitor.shared.stop()
    }

    func handleModeProbe(code: UInt16, isModifier: Bool, pressed: Bool) -> Bool {
        guard isDetectingMode else { return false }
        // 只处理按下修饰键，松开事件忽略。
        guard isModifier, pressed else { return false }
        switch code {
        case 58:
            finishModeDetection(result: "Mac 模式",
                                detail: "左侧 Win 键输出 ⌥ Option（键码 58）")
            return true
        case 55:
            finishModeDetection(result: "Windows 模式",
                                detail: "左侧 Win 键输出 ⌘ Command（键码 55）")
            return true
        default:
            modeDetectionDetail = "捕获到键码 \(code)，不是左侧 Win 键。请按左下角第二颗、键帽写着 Win 的键。"
            return true
        }
    }

    func finishModeDetection(result: String, detail: String) {
        isDetectingMode = false
        KeyCaptureMonitor.shared.stop()
        modeDetectionResult = result
        modeDetectionDetail = detail
    }

    // MARK: - 组合键：直接按键盘选主键

    func startComboKeyCapture() {
        guard connected, !busy, selectedKey != nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        isCapturingComboKey = true
        KeyCaptureMonitor.shared.start { [weak self] code, isModifier, pressed in
            guard let self else { return false }
            return self.handleComboCapturedKey(code: code, isModifier: isModifier, pressed: pressed)
        }
    }

    func cancelComboKeyCapture() {
        guard isCapturingComboKey else { return }
        isCapturingComboKey = false
        KeyCaptureMonitor.shared.stop()
    }

    func handleComboCapturedKey(code: UInt16, isModifier: Bool, pressed: Bool) -> Bool {
        guard isCapturingComboKey else { return false }
        if isModifier && !pressed { return false }
        if !isModifier && code == 53 {
            cancelComboKeyCapture()
            statusText = "已取消选目标键"
            return true
        }
        guard let vk = VKKeyMap.vk(for: code),
              let target = GMKeyLayout.keys.first(where: { $0.scancode == vk }) else {
            statusText = "这个键捕获不到，请点键盘选择"
            return true
        }
        let usage = GMKeyUsages.defaultUsage(led: target.led)
        if comboModifiers != 0, usage == nil {
            statusText = "修饰键不能作为组合键主键，请点键盘选择"
            return true
        }
        cancelComboKeyCapture()
        pendingRemapTargetLED = target.led
        comboKeyUsage = usage
        statusText = "目标键已选为 \(macKeyLabel(target))"
        return true
    }

    /// 返回 true 表示本次按键被消费（不再送给 App）
}
