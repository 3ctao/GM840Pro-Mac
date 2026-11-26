// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

@MainActor
extension KeyboardModel {
    func autoConnectIfNeeded() {
        guard !hasAutoConnected, !connected, !busy else { return }
        hasAutoConnected = true
        connect()
    }

    /// IORegistry 收到设备插入通知。首次插入和拔插后重插都会走这里。
    func handleUSBMatched() {
        guard !connected else { return }
        if busy {
            // 上一次连接/刷新还没收尾，等它结束后再试一次。
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { [weak self] in
                guard let self, !self.connected, !self.busy else { return }
                self.hasAutoConnected = true
                self.connect()
            }
            return
        }
        hasAutoConnected = true
        // 给 IOKit/libusb 的插入枚举留一点落定时间，避免刚插上就枚举不到。
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
            guard let self, !self.connected, !self.busy else { return }
            self.connect()
        }
    }

    /// 拔掉键盘后立刻把界面置为断开，并把旧句柄丢弃到设备队列里。
    /// 这样不会出现“侧栏还显示已连接，直到下一次写入才报错”的状态。
    func handleUSBRemoved() {
        guard connected || busy else { return }
        connectionEpoch += 1
        leaveKeysPage()
        connected = false
        busy = false
        statusText = "USB 已断开，等待重新插入…"
        ioQueue.async {
            // 拔线期间不能调用 libusb_close/exit：libusb 的热插拔线程
            // 正在处理 detach，会和句柄释放互锁。只丢弃旧指针。
            self.usb.abandonDeviceHandle()
        }
    }

    func connect() {
        let shouldRestore = autoRestoreProfile
        let localProfile = loadLocalProfile()
        let localLighting = KeyboardModel.loadLocalLightingProfile()
        KeyboardModel.migrateEffectLightingProfilesIfNeeded(from: localLighting)
        connectionEpoch += 1
        let epoch = connectionEpoch
        busy = true
        statusText = "连接中…"
        ioQueue.async {
            do {
                // 重插时旧句柄已在拔线路径丢弃，这里直接用保留的 libusb 上下文重新枚举。
                try self.usb.open()
                self.proto.invalidateKeymapCache()
                // 只走 HID 报告通道（灯效/颜色/亮度/逐键都靠它）。
                // 厂商握手已废弃：实测无功能收益，且会把控制通道卡死（超时报错根源）。
                var s = try self.proto.readState()
                let deviceTable = try self.proto.keymapModel(forceReload: true)
                var finalKeymap = deviceTable
                // 首次连接且键盘里已有非出厂改键时，先把它们收成本机配置，
                // 避免第一次改键时基于出厂表写入、抹掉这些已有改键。
                if localProfile == nil, deviceTable != GM840Protocol.factoryKeymap {
                    self.saveLocalProfile(deviceTable)
                }
                var restoredKeymap = false
                var keymapError: String?
                if shouldRestore, let localProfile, localProfile.count == 504, localProfile != deviceTable {
                    do {
                        try self.proto.writeKeymap(localProfile)
                        self.proto.invalidateKeymapCache()
                        finalKeymap = localProfile
                        if let reloaded = try? self.proto.keymapModel(forceReload: true) {
                            finalKeymap = reloaded
                        }
                        restoredKeymap = true
                    } catch {
                        keymapError = error.localizedDescription
                    }
                }
                // 灯效和键位分开恢复：灯效走 R10/R11，不依赖 R9 键位表。
                var restoredLighting = false
                var lightingError: String?
                if shouldRestore, let localLighting {
                    do {
                        try self.applyLocalLighting(localLighting)
                        s = try self.proto.readState()
                        restoredLighting = true
                    } catch {
                        lightingError = error.localizedDescription
                    }
                }
                DispatchQueue.main.async {
                    guard epoch == self.connectionEpoch else { return }
                    self.state = s
                    self.connected = true
                    self.busy = false
                    if restoredLighting, let localLighting {
                        if let c = KeyboardModel.colorFromRGB(localLighting.rgb) {
                            self.appliedColor = c
                            if KeyboardModel.supportsColor(KeyboardModel.normalizedEffect(localLighting.effect)),
                               KeyboardModel.lightingPresetIndex(rgb: localLighting.rgb) == nil {
                                self.customColor = c
                            }
                        }
                        self.randomColor = localLighting.randomColor
                            && KeyboardModel.supportsRandomColor(localLighting.effect)
                    }
                    if localLighting == nil {
                        // 第一次连接没有本机灯光快照时，用当前固件状态作为基线；
                        // 之后用户改灯会自动更新它。
                        self.saveLocalLightingProfile()
                    }
                    if restoredKeymap && restoredLighting {
                        self.statusText = "已连接 · 已应用本机配置"
                    } else if restoredKeymap {
                        self.statusText = "已连接 · 已应用本机按键配置"
                    } else if restoredLighting {
                        self.statusText = "已连接 · 已应用本机灯效"
                    } else if let keymapError {
                        self.statusText = "已连接，按键配置应用失败: \(keymapError)"
                    } else if let lightingError {
                        self.statusText = "已连接，灯效应用失败: \(lightingError)"
                    } else {
                        self.statusText = "已连接"
                    }
                    self.publishKeymap(finalKeymap)
                }
            } catch {
                // 失败可能来自拔线；此时不能碰 libusb 句柄，只丢弃指针。
                self.usb.abandonDeviceHandle()
                DispatchQueue.main.async {
                    guard epoch == self.connectionEpoch else { return }
                    self.connected = false
                    self.busy = false
                    let msg = error.localizedDescription
                    self.statusText = msg.contains("timed out") || msg.contains("超时")
                        ? "\(msg)\n提示：请重插 USB 线（C 口有方向，插到能打字的一面）后点「刷新」。"
                        : msg
                }
            }
        }
    }

    /// 写速度字节：state.colorIndex 是固件回读速度，UI 档位 = 5 - colorIndex。
    var currentSpeedByte: UInt8 {
        UInt8(clamping: max(0, min(4, 4 - state.colorIndex)))
    }

    func applyEffect(_ e: Int) {
        let effect = KeyboardModel.normalizedEffect(e)

        // 先把即将离开的灯效颜色/速度/随机色存成独立条目；
        // 亮度是全局统一值，不随灯效切换。
        saveCurrentEffectLightingParameters()

        // 记录切换前的完整 UI/硬件参数，供灯效 19 写入失败时回滚。
        let previousEffect = KeyboardModel.normalizedEffect(state.uiEffect)
        let previousAppliedColor = appliedColor
        let previousCustomColor = customColor
        let previousRandomColor = randomColor
        let previousRGB = rgbOf(appliedColor)
        let previousSpeed = currentSpeedByte
        let previousBrightness = state.brightness

        // 目标灯效之前存过独立参数就恢复它；没有条目时沿用当前参数作为第一次基线。
        let target = KeyboardModel.loadEffectLightingProfile(effect: effect)
        let fallbackRGB = rgbOf(appliedColor)
        let rgb: (UInt8, UInt8, UInt8) = {
            guard let target, target.rgb.count == 3 else { return fallbackRGB }
            return (UInt8(clamping: target.rgb[0]),
                    UInt8(clamping: target.rgb[1]),
                    UInt8(clamping: target.rgb[2]))
        }()
        let speed = UInt8(clamping: max(0, min(4, target?.speed ?? Int(currentSpeedByte))))
        let random = KeyboardModel.supportsRandomColor(effect)
            ? (target?.randomColor ?? randomColor)
            : false

        let targetColor = KeyboardModel.colorFromRGB([Int(rgb.0), Int(rgb.1), Int(rgb.2)]) ?? appliedColor
        appliedColor = targetColor
        // 目标灯效用的是自定义色时，让取色器也显示当前颜色，选中框才能落在正确的色块上。
        if KeyboardModel.supportsColor(effect), KeyboardModel.lightingPresetIndex(rgb: rgb) == nil {
            customColor = targetColor
        }
        randomColor = random

        // 灯效 19 就是逐键颜色模式：本地存过逐键表时自动恢复，
        // 避免用户每次切回来都要重新涂一遍。速度按该灯效独立条目恢复，亮度用全局值。
        if effect == 19, !perKeyColors.isEmpty {
            let rollback = PerKeyRollback(
                effect: previousEffect,
                rgb: previousRGB,
                speed: previousSpeed,
                brightness: previousBrightness,
                random: previousRandomColor,
                appliedColor: previousAppliedColor,
                customColor: previousCustomColor)
            applyPerKeyColors(
                speed: speed,
                brightness: state.brightness,
                statusText: "已应用：\(GM840Effects.names[effect] ?? "")",
                rollback: rollback)
            return
        }

        busy = true
        ioQueue.async {
            do {
                try self.proto.applyEffect(effect,
                                           rgb: rgb,
                                           brightness: self.state.brightness,
                                           speed: speed,
                                           reversed: random)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.saveLocalLightingProfile()
                    self.statusText = "已应用：\(GM840Effects.names[effect] ?? "")"
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func applyColor(_ c: Int) {
        // 7 个彩虹预设色：红 / 橙 / 黄 / 绿 / 青 / 蓝 / 紫
        let presets = KeyboardModel.lightingPresetRGB
        let (r, g, b) = presets[max(0, min(presets.count - 1, c))]
        // 预设色只更新“当前写入色”，不能覆盖用户保存的自定义颜色。
        applyRGB(red: r, green: g, blue: b)
    }

    func applyRGB(red: UInt8, green: UInt8, blue: UInt8) {
        appliedColor = Color(.sRGB,
                             red: Double(red) / 255.0,
                             green: Double(green) / 255.0,
                             blue: Double(blue) / 255.0,
                             opacity: 1)
        // 选择任何固定色都意味着退出混色，否则按钮上的选中框会残留，
        // 之后切换灯效还会把 randomColor 状态带到新灯效。
        randomColor = false
        pendingColor = (red, green, blue)
        startColorWriteIfIdle()
    }

    /// 颜色写入串行化；写入期间的新点击只更新 pendingColor，完成后自动补写最新一次。
    func startColorWriteIfIdle() {
        guard connected, !busy, !colorWriteActive, let (r, g, b) = pendingColor else { return }
        pendingColor = nil
        colorWriteActive = true
        busy = true
        let eff = state.uiEffect == 20 ? 1 : state.uiEffect
        ioQueue.async {
            do {
                try self.proto.applyRGB((r, g, b), uiEffect: eff, brightness: self.state.brightness, speed: self.currentSpeedByte)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.colorWriteActive = false
                    self.saveLocalLightingProfile()
                    self.statusText = String(format: "颜色 RGB(%d, %d, %d)", r, g, b)
                    self.startColorWriteIfIdle()
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.colorWriteActive = false
                    self.statusText = error.localizedDescription
                    self.startColorWriteIfIdle()
                }
            }
        }
    }

    /// 把取色器当前颜色写入键盘（走官方驱动的 RGB 三步序列）
    func applyCustomRGB() {
        let (r, g, b) = rgbOf(customColor)
        applyRGB(red: r, green: g, blue: b)
    }

    func toggleBrightness() {
        guard connected, !busy else { return }
        if state.brightness == 0 {
            applyBrightness(max(1, min(5, lastNonZeroBrightness)))
        } else {
            lastNonZeroBrightness = state.brightness
            applyBrightness(0)
        }
    }

    func applyBrightness(_ b: Int) {
        if b > 0 { lastNonZeroBrightness = b }
        busy = true
        let eff = state.uiEffect == 20 ? 1 : state.uiEffect
        let (r, g, bl) = rgbOf(appliedColor)
        ioQueue.async {
            do {
                try self.proto.applyEffect(eff, rgb: (r, g, bl), brightness: b, speed: self.currentSpeedByte, reversed: self.randomColor)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.saveLocalLightingProfile()
                    self.statusText = "亮度 \(b)"
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func applySpeed(_ level: Int) {
        let lv = max(1, min(5, level))
        busy = true
        let eff = state.uiEffect == 20 ? 1 : state.uiEffect
        let (r, g, bl) = rgbOf(appliedColor)
        let speedByte = UInt8(lv - 1)
        ioQueue.async {
            do {
                try self.proto.applyEffect(eff, rgb: (r, g, bl), brightness: self.state.brightness, speed: speedByte, reversed: self.randomColor)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.speedPreview = nil
                    self.saveLocalLightingProfile()
                    self.statusText = "速度 \(lv)/5"
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.speedPreview = nil
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func applyRandomColor(_ on: Bool) {
        busy = true
        let eff = state.uiEffect == 20 ? 1 : state.uiEffect
        let (r, g, b) = rgbOf(appliedColor)
        ioQueue.async {
            do {
                try self.proto.applyEffect(eff, rgb: (r, g, b), brightness: self.state.brightness, speed: self.currentSpeedByte, reversed: on)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.saveLocalLightingProfile()
                    self.statusText = on ? "随机颜色：开" : "随机颜色：关"
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func applyPerKeyMainColor() {
        // 整板应用逐键主色，同样应退出混色模式。
        randomColor = false
        busy = true
        let mainColor = perKeyMainColor
        appliedColor = mainColor
        let (r, g, b) = rgbOf(mainColor)
        let brightness = state.brightness
        var allKeys: [Int: Color] = [:]
        for k in GMKeyLayout.keys {
            allKeys[k.id] = mainColor
        }
        ioQueue.async {
            do {
                try self.proto.setPerKeyColors(ledColors: [:], fallback: (r, g, b))
                // 377B 颜色表已经由 setPerKeyColors 的控制传输等到固件接收完成；
                // 官方抓包里的 0.8s 是保守回放间隔，实测 20ms 足够让固件提交这一帧。
                Thread.sleep(forTimeInterval: 0.02)
                try self.proto.applyEffect(19, rgb: (r, g, b), brightness: brightness, speed: self.currentSpeedByte)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    // 整板应用后把逐键编辑器的内存表同步成同一主色，避免打开编辑器时又变成空白。
                    self.perKeyColors = allKeys
                    self.perKeyMainColor = mainColor
                    self.persistPerKeyColorState()
                    self.busy = false
                    self.saveLocalLightingProfile()
                    self.statusText = "主色已应用到全部按键（灯效 19）"
                }
            } catch {
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = error.localizedDescription
                }
            }
        }
    }

    func refresh() {
        busy = true
        ioQueue.async {
            do {
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.busy = false
                    self.statusText = "灯效 \(s.uiEffect) · 亮度 \(s.brightness)"
                    self.refreshKeymap()
                }
            } catch {
                // 失败可能来自拔线；此时不能碰 libusb 句柄，只丢弃指针。
                self.usb.abandonDeviceHandle()
                DispatchQueue.main.async {
                    self.connected = false
                    self.busy = false
                    self.statusText = "连接已断开，点「USB连接」重连"
                }
            }
        }
    }

    /// 恢复出厂（Windows 官方驱动 F1 抓包实锤的完整写入序列）
    func factoryReset() {
        busy = true
        ioQueue.async {
            do {
                try self.proto.factoryReset()
                self.proto.invalidateKeymapCache()
                self.saveLocalProfile(GM840Protocol.factoryKeymap)
                let s = try self.proto.readState()
                DispatchQueue.main.async {
                    self.state = s
                    self.perKeyColors = [:]
                    self.persistPerKeyColorState()
                    KeyboardModel.clearEffectLightingProfiles()
                    self.busy = false
                    self.saveLocalLightingProfile()
                    self.statusText = "已恢复出厂（灯效 1 · 亮度 5）"
                    self.refreshKeymap()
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
