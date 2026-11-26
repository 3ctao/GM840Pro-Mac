// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

@MainActor
extension KeyboardModel {
    // MARK: - 改键 / 媒体键 / 布局

    var pendingRemapTargetKey: GMKey? {
        guard let led = pendingRemapTargetLED else { return nil }
        return GMKeyLayout.keys.first(where: { $0.led == led })
    }

    static func loadStoredColor(_ key: String) -> Color? {
        guard let raw = UserDefaults.standard.array(forKey: key) as? [NSNumber],
              raw.count == 3 else {
            return nil
        }
        return Color(.sRGB,
                     red: raw[0].doubleValue / 255.0,
                     green: raw[1].doubleValue / 255.0,
                     blue: raw[2].doubleValue / 255.0,
                     opacity: 1)
    }

    static func loadCustomColor() -> Color {
        loadStoredColor(customColorKey) ?? .red
    }

    /// 首次启动还没有 appliedColor 时，用自定义颜色作为当前色。
    static func loadAppliedColor() -> Color {
        loadStoredColor(appliedColorKey) ?? loadCustomColor()
    }

    func persistCustomColor() {
        let (r, g, b) = rgbOf(customColor)
        UserDefaults.standard.set([Int(r), Int(g), Int(b)], forKey: Self.customColorKey)
    }

    /// 取色器拖动时每帧都会改颜色，150ms 防抖后才写 UserDefaults。
    func scheduleCustomColorPersist() {
        customColorPersistTask?.cancel()
        customColorPersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.persistCustomColor()
        }
    }

    func persistAppliedColor() {
        let (r, g, b) = rgbOf(appliedColor)
        UserDefaults.standard.set([Int(r), Int(g), Int(b)], forKey: Self.appliedColorKey)
    }

    static func loadPerKeyMainColor() -> Color {
        loadStoredColor(perKeyMainColorKey) ?? loadCustomColor()
    }

    func persistPerKeyMainColor() {
        let (r, g, b) = rgbOf(perKeyMainColor)
        UserDefaults.standard.set([Int(r), Int(g), Int(b)], forKey: Self.perKeyMainColorKey)
    }

    func schedulePerKeyMainColorPersist() {
        perKeyMainColorPersistTask?.cancel()
        perKeyMainColorPersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.persistPerKeyMainColor()
        }
    }

    static func loadPerKeyPaintColor() -> Color {
        loadStoredColor(perKeyPaintColorKey) ?? .red
    }

    func persistPerKeyPaintColor() {
        let (r, g, b) = rgbOf(paintColor)
        UserDefaults.standard.set([Int(r), Int(g), Int(b)], forKey: Self.perKeyPaintColorKey)
    }

    func schedulePerKeyPaintColorPersist() {
        perKeyPaintColorPersistTask?.cancel()
        perKeyPaintColorPersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.persistPerKeyPaintColor()
        }
    }

    // MARK: - 逐键颜色本机缓存

    /// R11 只能写、不能读回，所以本机保存最后一次成功写入的逐键颜色，
    /// 避免重开 App 后编辑器空白而键盘里仍有颜色。
    static func loadPerKeyColors() -> [Int: Color] {
        guard let data = UserDefaults.standard.data(forKey: perKeyColorsKey),
              let raw = try? JSONDecoder().decode([String: [Int]].self, from: data) else {
            return [:]
        }
        var result: [Int: Color] = [:]
        for (key, rgb) in raw {
            guard let id = Int(key), rgb.count == 3 else { continue }
            result[id] = Color(.sRGB,
                               red: Double(rgb[0]) / 255.0,
                               green: Double(rgb[1]) / 255.0,
                               blue: Double(rgb[2]) / 255.0,
                               opacity: 1)
        }
        return result
    }

    /// 只在“逐键颜色真正写入键盘成功”或“加载配置成功”后调用，
    /// 避免把未应用的草稿当成键盘当前状态。
    func persistPerKeyColorState() {
        var raw: [String: [Int]] = [:]
        for (id, color) in perKeyColors {
            let (r, g, b) = rgbOf(color)
            raw[String(id)] = [Int(r), Int(g), Int(b)]
        }
        guard let data = try? JSONEncoder().encode(raw) else { return }
        UserDefaults.standard.set(data, forKey: Self.perKeyColorsKey)
    }

    /// 画笔每拖动一次都会改字典，做 150ms 防抖，避免频繁写盘。
    func schedulePerKeyColorPersist() {
        perKeyPersistTask?.cancel()
        perKeyPersistTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 150_000_000)
            guard !Task.isCancelled else { return }
            self?.persistPerKeyColorState()
        }
    }

    func loadLocalProfile() -> [UInt8]? {
        guard let data = UserDefaults.standard.data(forKey: Self.profileKey), data.count == 504 else { return nil }
        return [UInt8](data)
    }

    func saveLocalProfile(_ table: [UInt8]) {
        guard table.count == 504 else { return }
        UserDefaults.standard.set(Data(table), forKey: Self.profileKey)
    }

    /// 把协议内存里的当前整表存成本机配置（只在写入成功后调用）
    func rememberKeymapProfile() {
        guard let t = try? proto.keymapModel() else { return }
        saveLocalProfile(t)
    }

    func refreshKeymap() {
        ioQueue.async {
            do {
                // 只有手动刷新 / 连接时才真正读设备
                let t = try self.proto.keymapModel(forceReload: true)
                self.publishKeymap(t)
            } catch {
                DispatchQueue.main.async {
                    self.statusText = "键位表读取失败: \(error.localizedDescription)"
                }
            }
        }
    }

    /// 写入成功后用协议内存里的整表刷新界面，避免每次点击都走一次 USB GET。
    /// 手动“刷新键位表”仍然走 refreshKeymap() 的强制读取。
    func refreshKeymapFromCache() {
        ioQueue.async {
            do {
                let t = try self.proto.keymapModel()
                self.publishKeymap(t)
            } catch {
                DispatchQueue.main.async {
                    self.statusText = "键位表读取失败: \(error.localizedDescription)"
                }
            }
        }
    }

    func publishKeymap(_ t: [UInt8]) {
        DispatchQueue.main.async {
            var assign: [Int: GMKeyAssignment] = [:]
            for k in GMKeyLayout.keys {
                assign[k.id] = GMKeyAssignmentDecode.decode(t, led: k.led)
            }
            self.keymapSnapshot = KeymapSnapshot(table: t, assignments: assign)
        }
    }

    /// 只在“当前是多媒功能、且与出厂键位不同”时亮灯；原生多媒体键不亮。
    func isModifiedMediaLike(_ k: GMKey) -> Bool {
        guard isMediaLike(k), let current = keyAssignments[k.id] else { return false }
        let factory = GMKeyAssignmentDecode.decode(GM840Protocol.factoryKeymap, led: k.led)
        return current != factory
    }

    /// 键盘视图右上角状态灯颜色：宏=橙，改键（含组合键）=蓝，已改多媒体=绿。
    func keyStatusColor(_ k: GMKey) -> Color? {
        if isMediaLike(k) {
            return isModifiedMediaLike(k) ? Color.green : nil
        }
        switch keyAssignments[k.id] {
        case .macro: return Color.orange
        case .disabled: return Color.red
        case .remapped, .modifier, .combination: return Color.blue
        default: return nil
        }
    }

    /// 键盘视图使用的物理键名：按 GM840 键帽在 Mac 模式下的副标显示。
    /// 左 Win 键副标是 opt，左 Alt / 右 Alt 副标是 cmd；右 Ctrl 保持 control。
    func macKeyLabel(_ k: GMKey) -> String {
        let e = k.led * 4
        guard e + 1 < GM840Protocol.factoryKeymap.count else {
            return GMKeyDisplay.name(for: k)
        }
        switch GM840Protocol.factoryKeymap[e + 1] {
        case 0x08: return "Opt"   // 物理 Win
        case 0x04: return "Cmd"   // 物理左 Alt
        case 0x40: return "Cmd"   // 物理右 Alt
        default:   return GMKeyDisplay.name(for: k)
        }
    }

    /// 键盘视图里的多媒体键（包含 Mac 原生的三个组合键快捷功能）。
    func isMediaLike(_ k: GMKey) -> Bool {
        switch keyAssignments[k.id] {
        case .media:
            return true
        case .remapped(let u) where u == 0x69 || u == 0x6A:
            // 亮度键走 macOS 的 F14/F15 系统快捷键，不再发 Consumer 亮度。
            return true
        case .combination:
            return mediaSymbol(for: k) != nil
        default:
            return false
        }
    }

    /// 键盘视图顶部媒体图标；只有确实配置成媒体/原生媒体快捷键的键才返回符号。
    func mediaSymbol(for k: GMKey) -> String? {
        switch keyAssignments[k.id] {
        case .media(let u):
            return GMRemapMedia.symbol(of: u)
        case .remapped(let u) where u == 0x69:
            return "sun.min"
        case .remapped(let u) where u == 0x6A:
            return "sun.max"
        case .combination(let m, let u):
            if m == GMModifiers.ctrl.rawValue && u == 0x52 { return "rectangle.3.group" }
            if m == (GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue) && u == 0x07 { return "mic" }
            if m == (GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue) && u == 0x11 { return "moon" }
            if m == GMRemapMedia.screenshotModifiers && u == GMRemapMedia.screenshotKeyUsage { return "camera.viewfinder" }
            if m == GMRemapMedia.lockScreenModifiers && u == GMRemapMedia.lockScreenKeyUsage { return "lock" }
            return nil
        default:
            return nil
        }
    }

    /// 已写入的纯修饰键显示名。R9 的修饰掩码是**输出语义**：
    /// 0x04 = Option，0x08 = Command，不是出厂表里的物理 Alt/Win 位置。
    func macModifierLabel(_ mask: UInt8) -> String {
        switch mask {
        case 0x04: return "Opt"
        case 0x08: return "Cmd"
        case 0x40: return "Opt"
        case 0x01, 0x10: return "Ctrl"
        case 0x02, 0x20: return "Shift"
        default: return GMModifierNames.describe(mask)
        }
    }

    /// 键帽上的改键主字符；多媒体/宏不进入这里，保留原图标或状态灯。
    func keycapRemapLabel(_ k: GMKey) -> String? {
        switch keyAssignments[k.id] {
        case .remapped(let u) where u == 0x69 || u == 0x6A:
            // F14/F15 在 Mac 布局里代表亮度，保留太阳图标，不写 F14/F15 文字。
            return nil
        case .remapped(let u):
            return GMKeyUsages.name(of: u)
        case .modifier(let m):
            return macModifierLabel(m)
        case .combination(let m, let u):
            // 调度中心 / 听写 / 勿扰仍用多媒体图标，不覆盖成文字。
            if mediaSymbol(for: k) != nil { return nil }
            let mods = GMModifierNames.describe(m)
            return mods.isEmpty ? GMKeyUsages.name(of: u) : "\(mods)+\(GMKeyUsages.name(of: u))"
        default:
            return nil
        }
    }

    func assignmentTitle(_ k: GMKey) -> String {
        switch keyAssignments[k.id] {
        case .remapped(let u) where u == 0x69:
            return "亮度−（F14 系统快捷键）"
        case .remapped(let u) where u == 0x6A:
            return "亮度+（F15 系统快捷键）"
        case .remapped(let u): return "改键 → \(GMKeyUsages.name(of: u))"
        case .modifier(let m): return "改键 → \(macModifierLabel(m))"
        case .combination(let m, let u) where m == GMModifiers.ctrl.rawValue && u == 0x52:
            return "调度中心（Ctrl+↑）"
        case .combination(let m, let u) where m == (GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue) && u == 0x07:
            return "听写（⌃⌥D）"
        case .combination(let m, let u) where m == (GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue) && u == 0x11:
            return "勿扰（⌃⌥N）"
        case .combination(let m, let u) where m == GMRemapMedia.screenshotModifiers && u == GMRemapMedia.screenshotKeyUsage:
            return "截屏（⇧⌘3）"
        case .combination(let m, let u) where m == GMRemapMedia.lockScreenModifiers && u == GMRemapMedia.lockScreenKeyUsage:
            return "锁屏（⌃⌘Q）"
        case .combination(let m, let u): return "组合键 \(GMModifierNames.describe(m))+\(GMKeyUsages.name(of: u))"
        case .media(let u): return "多媒体 · \(GMRemapMedia.name(of: u))"
        case .macro(let n): return "宏 #\(n)"
        case .disabled: return "已禁用"
        default: return "默认"
        }
    }

    func applyCombo(key: GMKey) {
        guard connected, !busy else { return }
        let mask = comboModifiers
        guard mask != 0, let u = comboKeyUsage else {
            statusText = "请至少选一个修饰键并选目标键"
            return
        }
        busy = true
        ioQueue.async {
            do {
                try self.proto.remapCombination(led: key.led, modifiers: mask, keyUsage: u)
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "\(GMKeyDisplay.name(for: key)) → 组合键 \(GMModifierNames.describe(mask))+\(GMKeyUsages.name(of: u)) 已写入"
                    self.comboModifiers = 0
                    self.comboKeyUsage = nil
                    self.pendingRemapTargetLED = nil
                    self.refreshKeymapFromCache()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    /// 统一应用：没有修饰键时写单键；有修饰键时写组合键。
    func applyPendingRemap(key: GMKey) {
        guard connected, !busy else { return }
        guard let target = pendingRemapTargetKey else {
            statusText = "请先选择目标键"
            return
        }
        if comboModifiers == 0 {
            guard target.id != key.id else {
                statusText = "目标键和当前键相同"
                return
            }
            pendingRemapTargetLED = nil
            comboKeyUsage = nil
            applyRemap(key: key, target: target)
            return
        }
        guard let usage = GMKeyUsages.defaultUsage(led: target.led) else {
            statusText = "修饰键不能作为组合键主键"
            return
        }
        comboKeyUsage = usage
        pendingRemapTargetLED = nil
        applyCombo(key: key)
    }

    /// 目标键若是出厂修饰键，返回要写入 R9 的**输出掩码**；普通键返回 nil。
    /// 出厂表记录的是物理位置（0x04 左Alt、0x08 左Win），而 R9 掩码是 macOS 语义
    /// （0x04=Option、0x08=Command）。牌面 Opt 的物理 Win 键要写 0x04 才真的出 Option；
    /// 牌面 Cmd 的物理 Alt 键要写 0x08 才真的出 Command。
    func targetModifierMask(for k: GMKey) -> UInt8? {
        let e = k.led * 4
        guard e + 2 < GM840Protocol.factoryKeymap.count else { return nil }
        let b1 = GM840Protocol.factoryKeymap[e + 1]
        let b2 = GM840Protocol.factoryKeymap[e + 2]
        guard b1 != 0, b2 == 0 else { return nil }
        switch b1 {
        case 0x08: return 0x04
        case 0x04: return 0x08
        default: return b1
        }
    }

    /// 改键目标既可以是普通键，也可以是修饰键。
    func canRemapTarget(_ k: GMKey) -> Bool {
        GMKeyUsages.defaultUsage(led: k.led) != nil || targetModifierMask(for: k) != nil
    }

    func applyRemap(key: GMKey, target: GMKey) {
        guard connected, !busy else { return }
        let usage = GMKeyUsages.defaultUsage(led: target.led)
        let modifierMask = targetModifierMask(for: target)
        guard usage != nil || modifierMask != nil else {
            statusText = "目标键不可用"
            return
        }
        let sourceName = macKeyLabel(key)
        let targetName = macKeyLabel(target)
        busy = true
        ioQueue.async {
            do {
                if let usage {
                    try self.proto.remapKey(led: key.led, outputUsage: usage)
                } else if let modifierMask {
                    try self.proto.assignModifier(led: key.led, modifierMask: modifierMask)
                }
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "\(sourceName) → \(targetName) 已写入"
                    self.pendingRemapTargetLED = nil
                    self.refreshKeymapFromCache()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func applyMedia(key: GMKey, usage: UInt16) {
        guard connected, !busy else { return }
        let isScreenshot = (usage == GMRemapMedia.screenshotUsage)
        let isLockScreen = (usage == GMRemapMedia.lockScreenUsage)
        // macOS 不响应 Consumer Usage 0x029F（AC Desktop Show All Windows），
        // 改为发送系统原生的 Mission Control 快捷键 Ctrl+↑。
        let isDispatchCenter = (usage == 0x029F)
        // 听写/勿扰没有第三方键盘可用的 Consumer Usage，改为发送系统快捷键。
        // 这两个快捷键需要在系统设置里设成同样的组合：听写 ⌃⌥D，勿扰 ⌃⌥N。
        let nativeShortcutKey: UInt8? = usage == 0xFFFE ? 0x07 : (usage == 0xFFFF ? 0x11 : nil)
        let nativeShortcutName = usage == 0xFFFE ? "⌃⌥D" : "⌃⌥N"
        // 亮度不要发 Consumer 0x6F/0x70；macOS 原生把它们绑在 F14/F15 系统快捷键上。
        // 用普通改键发 F14/F15，任何键盘都能触发系统亮度 HUD，不需要后台代理。
        let brightnessShortcutKey: UInt8? = usage == 0x0070 ? 0x69 : (usage == 0x006F ? 0x6A : nil)
        let brightnessShortcutName = usage == 0x0070 ? "F14" : "F15"
        busy = true
        ioQueue.async {
            do {
                if isScreenshot {
                    try self.proto.remapCombination(led: key.led,
                                                    modifiers: GMRemapMedia.screenshotModifiers,
                                                    keyUsage: GMRemapMedia.screenshotKeyUsage)
                } else if isLockScreen {
                    try self.proto.remapCombination(led: key.led,
                                                    modifiers: GMRemapMedia.lockScreenModifiers,
                                                    keyUsage: GMRemapMedia.lockScreenKeyUsage)
                } else if isDispatchCenter {
                    try self.proto.remapCombination(led: key.led, modifiers: GMModifiers.ctrl.rawValue, keyUsage: 0x52)
                } else if let nativeShortcutKey {
                    try self.proto.remapCombination(led: key.led,
                                                    modifiers: GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue,
                                                    keyUsage: nativeShortcutKey)
                } else if let brightnessShortcutKey {
                    try self.proto.remapKey(led: key.led, outputUsage: brightnessShortcutKey)
                } else {
                    try self.proto.assignMediaKey(led: key.led, consumerUsage: usage)
                }
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    if isScreenshot {
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → 截屏（⇧⌘3）已写入"
                    } else if isLockScreen {
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → 锁屏（⌃⌘Q）已写入"
                    } else if isDispatchCenter {
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → 调度中心（Ctrl+↑）已写入"
                    } else if nativeShortcutKey != nil {
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → \(GMRemapMedia.name(of: usage))（\(nativeShortcutName)）已写入"
                    } else if brightnessShortcutKey != nil {
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → \(GMRemapMedia.name(of: usage))（\(brightnessShortcutName) 系统快捷键）已写入"
                    } else {
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → \(GMRemapMedia.name(of: usage)) 已写入"
                    }
                    self.refreshKeymapFromCache()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    /// 只恢复出厂按键布局（改键/多媒体/宏），不改灯效、亮度、速度与颜色。
    func restoreFactoryLayout() {
        guard connected, !busy else { return }
        busy = true
        ioQueue.async {
            do {
                try self.proto.writeKeymap(GM840Protocol.factoryKeymap)
                self.proto.invalidateKeymapCache()
                let table = try self.proto.keymapModel(forceReload: true)
                self.saveLocalProfile(GM840Protocol.factoryKeymap)
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "已恢复出厂布局（灯效未改变）"
                    self.publishKeymap(table)
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "恢复出厂布局失败: \(error.localizedDescription)"
                }
            }
        }
    }

    /// 一键把物理 F1–F12 依次配成 Mac 原版顶部 12 键，同时把 PrtSc / ScrLk
    /// 配成 macOS 截屏 ⇧⌘3 / 锁屏 ⌃⌘Q，并把右侧 Control 改成 Opt。
    /// F1/F2 发 F14/F15 触发 macOS 原生亮度快捷键；F3 调度中心用 Ctrl+↑；
    /// F5 听写用 ⌃⌥D；F6 勿扰用 ⌃⌥N；其余走 Consumer Usage。
    /// 此布局按键盘已切到 Mac 模式（Fn + ScrLk）配置；Windows 模式下 0x08 会输出左 Command。
    func applyMacLayout() {
        guard connected, !busy else { return }
        let targets = GMKeyLayout.keys.filter { (2...13).contains($0.id) }
        guard targets.count == 12, GMRemapMedia.macRow.count == 12 else {
            statusText = "找不到完整的 F1–F12"
            return
        }
        busy = true
        ioQueue.async {
            do {
                for (index, key) in targets.enumerated() {
                    let item = GMRemapMedia.macRow[index]
                    switch item.usage {
                    case 0x0070:
                        // 亮度−：发 F14，走 macOS「键盘快捷键 → 显示器」原生亮度。
                        try self.proto.remapKey(led: key.led, outputUsage: 0x69)
                    case 0x006F:
                        // 亮度+：发 F15。
                        try self.proto.remapKey(led: key.led, outputUsage: 0x6A)
                    case 0x029F:
                        try self.proto.remapCombination(led: key.led,
                                                        modifiers: GMModifiers.ctrl.rawValue,
                                                        keyUsage: 0x52)
                    case 0xFFFE:
                        try self.proto.remapCombination(led: key.led,
                                                        modifiers: GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue,
                                                        keyUsage: 0x07)
                    case 0xFFFF:
                        try self.proto.remapCombination(led: key.led,
                                                        modifiers: GMModifiers.ctrl.rawValue | GMModifiers.alt.rawValue,
                                                        keyUsage: 0x11)
                    default:
                        try self.proto.assignMediaKey(led: key.led, consumerUsage: item.usage)
                    }
                    DispatchQueue.main.async {
                        self.statusText = "正在配置 F\(index + 1)…"
                    }
                }

                // 右侧 Control 改成纯 Opt。R9 修饰掩码是输出语义，0x04=Option；
                // 之前写 0x08 实际是 Command（用户真机已复现）。
                if let rightCtrl = GMKeyLayout.keys.first(where: {
                    $0.led * 4 + 1 < GM840Protocol.factoryKeymap.count &&
                    GM840Protocol.factoryKeymap[$0.led * 4 + 1] == 0x10
                }) {
                    try self.proto.assignModifier(led: rightCtrl.led, modifierMask: 0x04)
                }

                // 两个媒体面板系统快捷键也纳入 Mac 布局：PrtSc → 截屏，ScrLk → 锁屏。
                // 按出厂 usage 定位物理键，不依赖 K14 / K15 的编号。
                if let prtsc = GMKeyLayout.keys.first(where: { GMKeyUsages.defaultUsage(led: $0.led) == 0x46 }) {
                    try self.proto.remapCombination(led: prtsc.led,
                                                    modifiers: GMRemapMedia.screenshotModifiers,
                                                    keyUsage: GMRemapMedia.screenshotKeyUsage)
                }
                if let scrlk = GMKeyLayout.keys.first(where: { GMKeyUsages.defaultUsage(led: $0.led) == 0x47 }) {
                    try self.proto.remapCombination(led: scrlk.led,
                                                    modifiers: GMRemapMedia.lockScreenModifiers,
                                                    keyUsage: GMRemapMedia.lockScreenKeyUsage)
                }

                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "F1–F12、PrtSc / ScrLk 与右 Ctrl → Opt 已配置（需键盘 Mac 模式）"
                    self.refreshKeymapFromCache()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func applyRestore(key: GMKey) {
        guard connected, !busy else { return }
        busy = true
        ioQueue.async {
            do {
                try self.proto.restoreKey(led: key.led)
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "\(GMKeyDisplay.name(for: key)) 已恢复默认"
                    self.refreshKeymapFromCache()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    /// 禁用键：R9 写 [00 00 00 01]，固件不再输出该键。
    func disableKey(key: GMKey) {
        guard connected, !busy else { return }
        busy = true
        ioQueue.async {
            do {
                try self.proto.disableKey(led: key.led)
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "\(GMKeyDisplay.name(for: key)) 已禁用"
                    self.refreshKeymapFromCache()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

}
