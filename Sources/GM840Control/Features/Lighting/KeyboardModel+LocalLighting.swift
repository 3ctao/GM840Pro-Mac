// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

/// 本机保存的当前灯光快照。插回键盘时用它把当前灯效、亮度、速度、颜色和随机色写回键盘。
/// 亮度是全局统一值；除亮度外的每个灯效参数另存在 `EffectLightingProfile` 中。
struct LocalLightingProfile: Codable, Equatable {
    var effect: Int
    var brightness: Int
    var speed: Int
    var rgb: [Int]
    var randomColor: Bool
}

/// 单个灯效的本机独立参数。亮度不放在这里，所有灯效共用全局亮度。
struct EffectLightingProfile: Codable, Equatable {
    var rgb: [Int]
    var speed: Int
    var randomColor: Bool
}

extension KeyboardModel {
    static let localLightingKey = "gm840.lighting.profile.v1"
    static let effectLightingKey = "gm840.lighting.effects.v1"

    /// 固件/界面灯效编号统一到 1–20；未知或关闭按 20 处理。
    static func normalizedEffect(_ e: Int) -> Int {
        (1...20).contains(e) ? e : 20
    }

    /// 与现有灯效切换逻辑保持一致：这些灯效没有可见的颜色调节。
    static func supportsColor(_ effect: Int) -> Bool {
        !((1...4).contains(effect) || effect == 18 || effect == 19 || effect == 20)
    }

    /// 与现有灯效切换逻辑保持一致：这些灯效没有可见的混色开关。
    static func supportsRandomColor(_ effect: Int) -> Bool {
        supportsColor(effect)
    }

    /// 与界面 7 个颜色色块一致的 RGB。选中框和实际写入共用这一份，避免两边色值漂移。
    static let lightingPresetRGB: [(UInt8, UInt8, UInt8)] = [
        (0xff, 0x00, 0x00),
        (0xff, 0x7a, 0x00),
        (0xff, 0xff, 0x00),
        (0x00, 0xff, 0x00),
        (0x00, 0xff, 0xff),
        (0x00, 0x00, 0xff),
        (0xff, 0x00, 0xff)
    ]

    static func lightingPresetIndex(rgb: (UInt8, UInt8, UInt8)) -> Int? {
        lightingPresetRGB.firstIndex {
            $0.0 == rgb.0 && $0.1 == rgb.1 && $0.2 == rgb.2
        }
    }

    static func lightingPresetIndex(rgb: [Int]) -> Int? {
        guard rgb.count == 3 else { return nil }
        return lightingPresetIndex(rgb: (
            UInt8(clamping: rgb[0]),
            UInt8(clamping: rgb[1]),
            UInt8(clamping: rgb[2])
        ))
    }

    static func colorFromRGB(_ rgb: [Int]) -> Color? {
        guard rgb.count == 3 else { return nil }
        return Color(.sRGB,
                     red: Double(max(0, min(255, rgb[0]))) / 255.0,
                     green: Double(max(0, min(255, rgb[1]))) / 255.0,
                     blue: Double(max(0, min(255, rgb[2]))) / 255.0,
                     opacity: 1)
    }

    static func loadLocalLightingProfile() -> LocalLightingProfile? {
        guard let data = UserDefaults.standard.data(forKey: localLightingKey) else { return nil }
        return try? JSONDecoder().decode(LocalLightingProfile.self, from: data)
    }

    static func loadEffectLightingProfiles() -> [String: EffectLightingProfile] {
        guard let data = UserDefaults.standard.data(forKey: effectLightingKey) else { return [:] }
        return (try? JSONDecoder().decode([String: EffectLightingProfile].self, from: data)) ?? [:]
    }

    static func saveEffectLightingProfiles(_ profiles: [String: EffectLightingProfile]) {
        guard let data = try? JSONEncoder().encode(profiles) else { return }
        UserDefaults.standard.set(data, forKey: effectLightingKey)
    }

    static func loadEffectLightingProfile(effect: Int) -> EffectLightingProfile? {
        loadEffectLightingProfiles()[String(normalizedEffect(effect))]
    }

    static func saveEffectLightingProfile(effect: Int, profile: EffectLightingProfile) {
        var profiles = loadEffectLightingProfiles()
        profiles[String(normalizedEffect(effect))] = profile
        saveEffectLightingProfiles(profiles)
    }

    static func clearEffectLightingProfiles() {
        UserDefaults.standard.removeObject(forKey: effectLightingKey)
    }

    /// 老版本只有一份当前灯光快照。首次启动新版本时，把它迁移成当前灯效的独立条目；
    /// 其它灯效还没有条目，第一次切换过去时会从当前灯光参数生成。
    static func migrateEffectLightingProfilesIfNeeded(from active: LocalLightingProfile?) {
        guard let active else { return }
        guard loadEffectLightingProfiles().isEmpty else { return }
        let effect = normalizedEffect(active.effect)
        saveEffectLightingProfile(
            effect: effect,
            profile: EffectLightingProfile(
                rgb: active.rgb,
                speed: active.speed,
                randomColor: active.randomColor && supportsRandomColor(effect)))
    }

    /// 保存当前灯效参数到本机。调用点必须在 `state` 已经是目标灯效之后。
    func saveLocalLightingProfile() {
        guard state.params.count >= 8 else { return }
        let effect = KeyboardModel.normalizedEffect(state.uiEffect)
        let (r, g, b) = rgbOf(appliedColor)
        let speed = Int(currentSpeedByte)
        let random = randomColor && KeyboardModel.supportsRandomColor(effect)
        let profile = LocalLightingProfile(
            effect: effect,
            brightness: state.brightness,
            speed: speed,
            rgb: [Int(r), Int(g), Int(b)],
            randomColor: random)
        guard let data = try? JSONEncoder().encode(profile) else { return }
        UserDefaults.standard.set(data, forKey: Self.localLightingKey)
        KeyboardModel.saveEffectLightingProfile(
            effect: effect,
            profile: EffectLightingProfile(rgb: profile.rgb, speed: speed, randomColor: random))
    }

    /// 切换灯效前，把即将离开的灯效的颜色/速度/随机色单独存下来。
    /// 亮度是全局值，不在这里存。
    func saveCurrentEffectLightingParameters() {
        guard state.params.count >= 8 else { return }
        let effect = KeyboardModel.normalizedEffect(state.uiEffect)
        let (r, g, b) = rgbOf(appliedColor)
        let profile = EffectLightingProfile(
            rgb: [Int(r), Int(g), Int(b)],
            speed: Int(currentSpeedByte),
            randomColor: randomColor && KeyboardModel.supportsRandomColor(effect))
        KeyboardModel.saveEffectLightingProfile(effect: effect, profile: profile)
    }

    /// 按本机快照恢复灯光。调用方负责保证已连接，并最后重新读一次状态。
    func applyLocalLighting(_ p: LocalLightingProfile) throws {
        let effect = (1...20).contains(p.effect) ? p.effect : 20
        let rgb: (UInt8, UInt8, UInt8)
        if p.rgb.count == 3 {
            rgb = (UInt8(clamping: p.rgb[0]), UInt8(clamping: p.rgb[1]), UInt8(clamping: p.rgb[2]))
        } else {
            let c = rgbOf(appliedColor)
            rgb = c
        }
        let brightness = max(0, min(5, p.brightness))
        let speed = UInt8(clamping: max(0, min(4, p.speed)))
        let random = p.randomColor && !((1...4).contains(effect) || effect == 18 || effect == 19 || effect == 20)

        // 灯效 19 是逐键模式：必须 R10 → R11 → R10，不能只写 R10。
        if effect == 19, !perKeyColors.isEmpty {
            var ledMap: [Int: (UInt8, UInt8, UInt8)] = [:]
            for (keyId, c) in perKeyColors {
                if let key = GMKeyLayout.keys.first(where: { $0.id == keyId }) {
                    ledMap[key.led] = rgbOf(c)
                }
            }
            try proto.applyEffect(19, rgb: (0, 0, 0), brightness: brightness, speed: speed, reversed: false)
            Thread.sleep(forTimeInterval: 0.02)
            try proto.setPerKeyColors(ledColors: ledMap, fallback: (0, 0, 0))
            Thread.sleep(forTimeInterval: 0.02)
            try proto.applyEffect(19, rgb: (0, 0, 0), brightness: brightness, speed: speed, reversed: false)
        } else {
            try proto.applyEffect(effect, rgb: rgb, brightness: brightness, speed: speed, reversed: random)
        }
    }
}
