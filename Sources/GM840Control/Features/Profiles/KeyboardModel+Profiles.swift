// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

/// 灯效 19 写入失败时恢复到切换前的灯光参数。
struct PerKeyRollback {
    let effect: Int
    let rgb: (UInt8, UInt8, UInt8)
    let speed: UInt8
    let brightness: Int
    let random: Bool
    let appliedColor: Color
    let customColor: Color
}

@MainActor
extension KeyboardModel {
    func refreshProfiles() {
        profiles = GMProfileStore.shared.list()
    }

    func saveCurrentProfile() {
        guard connected, !busy else {
            statusText = "连接键盘后才能保存配置"
            return
        }
        let name = profileName.isEmpty ? "配置 \(profiles.count + 1)" : profileName
        let effect = state.uiEffect == 20 ? 1 : state.uiEffect
        let brightness = state.brightness
        let perKey = perKeyColors
        let macroJSON = try? JSONEncoder().encode(macroDrafts)
        let mergedHeads = macroMergedHeads
        let stateRGB: [Int] = {
            if state.params.count > 7, state.params[5] != 0 || state.params[6] != 0 || state.params[7] != 0 {
                return [Int(state.params[5]), Int(state.params[6]), Int(state.params[7])]
            }
            let c = rgbOf(appliedColor)
            return [Int(c.0), Int(c.1), Int(c.2)]
        }()
        let speedByte = max(0, min(4, 4 - state.colorIndex))
        busy = true
        ioQueue.async {
            do {
                let km = try self.proto.keymapModel()
                guard km.count == 504 else {
                    throw NSError(domain: "GM840Profile", code: 1,
                                  userInfo: [NSLocalizedDescriptionKey: "键位表读取不完整，未保存配置"])
                }
                var colors: [Int: [Int]] = [:]
                for (keyId, c) in perKey {
                    let (r, g, b) = self.rgbOf(c)
                    colors[keyId] = [Int(r), Int(g), Int(b)]
                }
                let p = GM840Profile(
                    name: name,
                    effect: effect,
                    brightness: brightness,
                    color: 2,
                    perKeyColors: colors,
                    speed: speedByte,
                    rgb: stateRGB,
                    keymap: km,
                    macroDraftsJSON: macroJSON,
                    macroMergedHeads: mergedHeads)
                GMProfileStore.shared.save(p)
                self.saveLocalProfile(km)
                DispatchQueue.main.async {
                    self.refreshProfiles()
                    self.persistPerKeyColorState()
                    self.saveLocalLightingProfile()
                    self.busy = false
                    self.statusText = "已保存配置：\(p.name)（灯光、键位与宏）"
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "保存配置失败：\(error.localizedDescription)"
                }
            }
        }
    }

    func loadProfile(_ p: GM840Profile) {
        busy = true
        let restoredDrafts: [MacroDraft]? = {
            guard let data = p.macroDraftsJSON,
                  var drafts = try? JSONDecoder().decode([MacroDraft].self, from: data) else {
                return nil
            }
            if drafts.count < Self.macroSlotCount {
                drafts.append(contentsOf: Array(repeating: MacroDraft(), count: Self.macroSlotCount - drafts.count))
            }
            return Array(drafts.prefix(Self.macroSlotCount))
        }()
        let restoredHeads = p.macroMergedHeads.map { Self.normalizeMergedHeads($0) }
        let restoredMacroBlock: [UInt8]? = restoredDrafts.flatMap {
            macroBlock(for: $0, mergedHeads: restoredHeads ?? [])
        }
        var macroWarning: String?
        ioQueue.async {
            do {
                // 1. 灯光参数：新配置带 RGB，老配置回退到 5 个预设色
                let presets: [(UInt8, UInt8, UInt8)] = [(0xff, 0, 0), (0xff, 0xff, 0), (0, 0xff, 0), (0, 0, 0xff), (0xff, 0, 0xff)]
                let pr: (UInt8, UInt8, UInt8)
                if let rgb = p.rgb, rgb.count == 3 {
                    pr = (UInt8(clamping: rgb[0]), UInt8(clamping: rgb[1]), UInt8(clamping: rgb[2]))
                } else {
                    pr = presets[max(0, min(4, p.color))]
                }
                let speed = UInt8(clamping: p.speed ?? 1)
                try self.proto.applyEffect(p.effect, rgb: pr, brightness: p.brightness, speed: speed)
                // 2. 逐键颜色
                if !p.perKeyColors.isEmpty {
                    // 逐键表里没有的槽位按关闭处理，不能再用主色补齐。
                    let fallback: (UInt8, UInt8, UInt8) = (0, 0, 0)
                    var ledMap: [Int: (UInt8, UInt8, UInt8)] = [:]
                    for (keyId, rgb) in p.perKeyColors {
                        if let k = GMKeyLayout.keys.first(where: { $0.id == keyId }), rgb.count == 3 {
                            ledMap[k.led] = (UInt8(clamping: rgb[0]), UInt8(clamping: rgb[1]), UInt8(clamping: rgb[2]))
                        }
                    }
                    try self.proto.setPerKeyColors(ledColors: ledMap, fallback: fallback)
                }
                // 3. 宏内容：R12 必须在 R9 之前写，因为写 R12 会把 R9 重置成固件默认表。
                var didWriteMacro = false
                if restoredDrafts != nil, let block = restoredMacroBlock {
                    if let km = p.keymap, km.count == 504 {
                        try self.proto.writeMacroBlock(block)
                        Thread.sleep(forTimeInterval: 0.1)
                        didWriteMacro = true
                    } else {
                        macroWarning = "配置缺少键位表，未写入宏内容"
                    }
                } else if restoredDrafts != nil {
                    macroWarning = "宏内容编码失败，未写入；键位已加载"
                }
                // 4. 改键/组合键/宏指派与灯光一起恢复
                var loadedKeymap: [UInt8]?
                if let km = p.keymap, km.count == 504 {
                    try self.proto.writeKeymap(km)
                    self.proto.invalidateKeymapCache()
                    self.saveLocalProfile(km)
                    loadedKeymap = (try? self.proto.keymapModel(forceReload: true)) ?? km
                }
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.customColor = Color(.sRGB,
                                             red: Double(pr.0) / 255.0,
                                             green: Double(pr.1) / 255.0,
                                             blue: Double(pr.2) / 255.0,
                                             opacity: 1)
                    self.appliedColor = self.customColor
                    // 命名配置不记录混色开关，按关闭处理，避免把上一个灯效的随机色带进来。
                    self.randomColor = false
                    // 同步界面
                    var colors: [Int: Color] = [:]
                    for (keyId, rgb) in p.perKeyColors where rgb.count == 3 {
                        colors[keyId] = Color(red: Double(rgb[0]) / 255, green: Double(rgb[1]) / 255, blue: Double(rgb[2]) / 255)
                    }
                    self.perKeyColors = colors
                    self.persistPerKeyColorState()
                    self.saveLocalLightingProfile()
                    if let drafts = restoredDrafts, didWriteMacro {
                        self.macroDrafts = drafts
                        self.macroMergedHeads = restoredHeads ?? []
                        self.saveMacroDrafts()
                    }
                    self.busy = false
                    var scope = p.keymap == nil ? "仅灯光" : "灯光与键位"
                    if didWriteMacro { scope = "灯光、键位与宏" }
                    if let macroWarning { scope += "（\(macroWarning)）" }
                    self.statusText = "已加载配置：\(p.name)（\(scope)）"
                    if let loadedKeymap { self.publishKeymap(loadedKeymap) }
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func deleteProfile(_ p: GM840Profile) {
        GMProfileStore.shared.delete(id: p.id)
        refreshProfiles()
    }

    func renameProfile(_ p: GM840Profile, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard !profiles.contains(where: { $0.id != p.id && $0.name == trimmed }) else {
            statusText = "已有同名配置「\(trimmed)」"
            return
        }
        if GMProfileStore.shared.rename(id: p.id, to: trimmed) {
            if profileName == p.name { profileName = trimmed }
            refreshProfiles()
            statusText = "配置已重命名为「\(trimmed)」"
        }
    }

    func rgbOf(_ c: Color) -> (UInt8, UInt8, UInt8) {
        let ns = NSColor(c).usingColorSpace(.deviceRGB) ?? .red
        return (UInt8(clamping: Int(ns.redComponent * 255)),
                UInt8(clamping: Int(ns.greenComponent * 255)),
                UInt8(clamping: Int(ns.blueComponent * 255)))
    }

    func applyPerKeyColors(speed: UInt8? = nil,
                           brightness: Int? = nil,
                           statusText: String? = nil,
                           rollback: PerKeyRollback? = nil) {
        busy = true
        let speedByte = speed ?? currentSpeedByte
        let brightnessValue = max(0, min(5, brightness ?? state.brightness))
        var ledMap: [Int: (UInt8, UInt8, UInt8)] = [:]
        for (keyId, c) in perKeyColors {
            if let k = GMKeyLayout.keys.first(where: { $0.id == keyId }) {
                ledMap[k.led] = rgbOf(c)
            }
        }
        // 清空或擦除后，未上色的槽位必须写黑（关闭）；用主色补齐会让键盘继续亮着主色。
        let fallback: (UInt8, UInt8, UInt8) = (0, 0, 0)
        ioQueue.async {
            do {
                // 官方顺序：R10(切到灯效19) → R11(三页颜色表) → R10(再刷一次)。
                // 每次控制传输本身会等固件完成，原来的 0.2s 等待是抓包回放时的保守间隔，
                // 切灯效时会白等 0.4s；这里只留 20ms 让固件处理上一帧。
                try self.proto.applyEffect(19, rgb: fallback, brightness: brightnessValue, speed: speedByte)
                Thread.sleep(forTimeInterval: 0.02)
                try self.proto.setPerKeyColors(ledColors: ledMap, fallback: fallback)
                Thread.sleep(forTimeInterval: 0.02)
                try self.proto.applyEffect(19, rgb: fallback, brightness: brightnessValue, speed: speedByte)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.persistPerKeyColorState()
                    self.saveLocalLightingProfile()
                    self.statusText = statusText ?? "逐键颜色已写入（\(ledMap.count) 个键），灯效 19"
                }
            } catch {
                let failure = error.localizedDescription
                guard let rollback else {
                    DispatchQueue.main.async {
                        self.busy = false
                        self.statusText = failure
                    }
                    return
                }
                // 第一帧 R10 已经切到灯效 19；如果 R11 或第二帧 R10 失败，
                // 键盘可能停在灯效 19 且逐键表只写了一半，必须把原灯效刷回去。
                var restored = false
                var restoredState: GM840State?
                do {
                    try self.proto.applyEffect(
                        rollback.effect,
                        rgb: rollback.rgb,
                        brightness: rollback.brightness,
                        speed: rollback.speed,
                        reversed: rollback.random)
                    restored = true
                    restoredState = try? self.proto.readState()
                } catch {
                    // 回滚本身也失败（例如 USB 已经断开），下面统一报错。
                }
                DispatchQueue.main.async {
                    self.busy = false
                    if let restoredState {
                        self.state = restoredState
                    }
                    // 恢复切换前的 UI 颜色/随机色，避免界面停在新灯效但键盘停在旧灯效。
                    self.appliedColor = rollback.appliedColor
                    self.customColor = rollback.customColor
                    self.randomColor = rollback.random
                    self.saveLocalLightingProfile()
                    self.statusText = restored
                        ? "切换自定义失败，已恢复原灯效：\(failure)"
                        : "切换自定义失败，恢复原灯效也失败：\(failure)"
                }
            }
        }
    }

}
