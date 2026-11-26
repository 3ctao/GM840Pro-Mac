// SPDX-License-Identifier: MIT
import Foundation

/// GM840 Pro 灯控协议（基于对官方 Windows 驱动 OemDrv.exe 的逆向 + 真机黑盒验证 + USBPcap 抓包）
public struct GM840State {
    /// 报告 10 读回（41B，剥掉报告 ID）：
    /// [0]=固件灯效索引(0=关,1-19) [1]=固件提交标记(01/09，非速度) [2]=颜色(0-4) [3]=亮度(0-5) [4..]=0
    public var params: [UInt8]
    /// 报告 9（504B）：键位映射表（126 键 × 4B）
    public var colors: [UInt8]

    public init() {
        params = []
        colors = []
    }

    /// 固件灯效索引（0=关，1-19）
    public var hwEffect: Int { params.count > 1 ? Int(params[0]) : 0 }
    /// 界面灯效编号（1-20，20=关）
    public var uiEffect: Int { GM840Effects.hwToUI[hwEffect] ?? 0 }
    /// 亮度 0-5（5=最亮）
    public var brightness: Int { params.count > 4 ? Int(params[3]) : 0 }
    /// 颜色索引 0-4（2=出厂默认绿）
    public var colorIndex: Int { params.count > 3 ? Int(params[2]) : 0 }
}

/// 驱动 text.xml 中的灯效列表（编号 1-20，1-based）
public enum GM840Effects {
    public static let names = [
        1: "随波逐流", 2: "彩虹轮盘", 3: "川流不息",
        4: "RGB 扩散", 5: "涟漪扩散", 6: "一触即发",
        7: "旋转风暴", 8: "跑马灯", 9: "花开富贵",
        10: "蛇形跑马", 11: "繁星点点", 12: "穿插对跑",
        13: "斜拉变化", 14: "正弦光波", 15: "常亮",
        16: "呼吸模式", 17: "踏雪无痕", 18: "霓虹",
        19: "自定义", 20: "关闭",
    ]

    /// 历史验证集合：早期只确认这些效果无需额外颜色配置即可显示；
    /// 当前 1–20 已全部可用，本集合不再用于 UI 门控。
    public static let workingEffects: Set<Int> = [1, 2, 3, 4, 18, 19]

    /// 实测置换表：写入 data[0]=界面灯效编号 → 固件索引
    public static let uiToHW: [Int: Int] = [
        1: 6, 2: 8, 3: 10, 4: 12, 5: 7, 6: 5, 7: 15, 8: 14, 9: 13,
        10: 16, 11: 11, 12: 17, 13: 18, 14: 9, 15: 1, 16: 2, 17: 4, 18: 3, 19: 19,
    ]
    /// 固件索引 → 界面编号（0=关）
    public static let hwToUI: [Int: Int] = {
        var m: [Int: Int] = [0: 20]
        for (ui, hw) in uiToHW { m[hw] = ui }
        return m
    }()
}

/// R9 宏条目的循环模式。
/// GM840 Pro 真机实测：
/// b2=01 指定次数（b3=1–255）；b2=04 按住循环（b3=1）。
/// b2=04 的松开检测在整轮结束；松手后当前轮会播完，不能逐事件立即中断。
/// b2=02/03/05 均不会启动宏；b2=02 不是可用的按住模式。
public enum GM840MacroLoopMode: UInt8 {
    case fixed = 0
    case untilRelease = 1

    /// R9 条目第三字节（b2）的硬件模式值。
    public var hardwareModeByte: UInt8 {
        switch self {
        case .fixed: return 0x01
        case .untilRelease: return 0x04
        }
    }
}

public final class GM840Protocol {
    private let usb: GM840USB

    public init(usb: GM840USB) { self.usb = usb }

    public func readState() throws -> GM840State {
        var s = GM840State()
        // 传输帧首字节是报告 ID，访问器按无 ID 布局索引 → 剥掉
        s.params = Array(try usb.getReport(0x0A, length: 42).dropFirst())
        s.colors = Array(try usb.getReport(0x09, length: 505).dropFirst())
        return s
    }

    /// 切换灯效（Windows 官方驱动抓包实锤，2026-11-17 RGB 抓包确认）：
    /// 帧 = [0a][UI灯效 1-19/0=关][01][X][亮度 0-5][Y 随机色 00/08][R][G][B][00×33]
    /// - R/G/B 三通道在帧第 7~9 字节（此前误判为「ff 应用标记」，实际 ff = 红色通道 255）
    /// - 实测：红=ff 00 00、黄绿=5b ff 00、纯绿=00 ff 00、蓝=00 00 ff
    /// - X 字节 = 速度（官方驱动恒写 1，速度靠键盘 FN+←→ 调节，驱动不写）
    /// - Y 字节 = 随机颜色开关（00=固定色 08=随机彩）
    public func applyEffect(_ uiEffect: Int, rgb: (UInt8, UInt8, UInt8) = (0xff, 0, 0), brightness: Int = 5, speed: UInt8 = 1, reversed: Bool = false) throws {
        var payload = [UInt8](repeating: 0, count: 41)
        payload[0] = UInt8(clamping: uiEffect == 20 ? 0 : uiEffect)
        payload[1] = 1
        payload[2] = UInt8(clamping: speed)
        payload[3] = UInt8(clamping: brightness)
        payload[4] = reversed ? 0x08 : 0x00
        payload[5] = rgb.0
        payload[6] = rgb.1
        payload[7] = rgb.2
        try usb.setReport(0x0A, data: payload)
    }

    /// 换颜色（按官方驱动抓包序列：报告10 连写两遍 → 报告11 提交帧 → 报告9 读改写回）
    /// RGB 三通道写在报告 10 的第 7~9 字节（RGB 抓包 52.9s/57.3s 帧实锤）
    public func applyRGB(_ rgb: (UInt8, UInt8, UInt8), uiEffect: Int, brightness: Int, speed: UInt8 = 1) throws {
        var p10 = [UInt8](repeating: 0, count: 41)
        p10[0] = UInt8(clamping: uiEffect == 20 ? 0 : uiEffect)
        p10[1] = 1
        p10[2] = UInt8(clamping: speed)
        p10[3] = UInt8(clamping: brightness)
        p10[4] = 0
        p10[5] = rgb.0
        p10[6] = rgb.1
        p10[7] = rgb.2
        try usb.setReport(0x0A, data: p10)
        Thread.sleep(forTimeInterval: 0.05)
        try usb.setReport(0x0A, data: p10)
        Thread.sleep(forTimeInterval: 0.05)
        try usb.setReport(0x0B, data: [0x09] + [UInt8](repeating: 0, count: 377))
        Thread.sleep(forTimeInterval: 0.05)
        // 读-改-写：先读回键盘当前键位表，再原样写回（不覆盖用户改键）
        let r9 = try usb.getReport(0x09, length: 505)
        if r9.count == 505 {
            try usb.setReport(0x09, data: Array(r9.dropFirst()))
        }
    }

    /// 恢复出厂（F1 抓包实锤完整序列，t=2385.5s）
    public func factoryReset() throws {
        // 1. 灯效=自定义(19)，亮度=0
        var p1 = [UInt8](repeating: 0, count: 41)
        p1[0] = 0x13; p1[1] = 0x01; p1[2] = 0x03; p1[3] = 0x00
        try usb.setReport(0x0A, data: p1)
        Thread.sleep(forTimeInterval: 0.05)
        // 2. 逐键颜色表清零
        try usb.setReport(0x0B, data: [UInt8](repeating: 0, count: 378))
        Thread.sleep(forTimeInterval: 0.05)
        // 3. 灯效回到 1（常亮，亮度 5）
        var p2 = [UInt8](repeating: 0, count: 41)
        p2[0] = 0x01; p2[1] = 0x01; p2[2] = 0x01; p2[3] = 0x05; p2[4] = 0x00; p2[5] = 0xff
        try usb.setReport(0x0A, data: p2)
        Thread.sleep(forTimeInterval: 0.05)
        // 4. 键位映射表回出厂基线（504B，抓包提取）
        try usb.setReport(0x09, data: Self.factoryKeymap)
    }

    /// 出厂基线键位映射（504B = 126 键 × 4B，Windows 官方驱动 F1 实拍）
    public static let factoryKeymap: [UInt8] = [
        0x00, 0x00, 0x29, 0x00, 0x00, 0x00, 0x35, 0x00, 0x00, 0x00, 0x2b, 0x00, 0x00, 0x00, 0x39, 0x00, 0x00, 0x02, 0x00, 0x00, 0x00, 0x01, 0x00,
        0x00, 0x00, 0x00, 0x3a, 0x00, 0x00, 0x00, 0x1e, 0x00, 0x00, 0x00, 0x14, 0x00, 0x00, 0x00, 0x04, 0x00, 0x00, 0x00, 0x1d, 0x00, 0x00, 0x08, 0x00,
        0x00, 0x00, 0x00, 0x3b, 0x00, 0x00, 0x00, 0x1f, 0x00, 0x00, 0x00, 0x1a, 0x00, 0x00, 0x00, 0x16, 0x00, 0x00, 0x00, 0x1b, 0x00, 0x00, 0x04, 0x00,
        0x00, 0x00, 0x00, 0x3c, 0x00, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x08, 0x00, 0x00, 0x00, 0x07, 0x00, 0x00, 0x00, 0x06, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x3d, 0x00, 0x00, 0x00, 0x21, 0x00, 0x00, 0x00, 0x15, 0x00, 0x00, 0x00, 0x09, 0x00, 0x00, 0x00, 0x19, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x3e, 0x00, 0x00, 0x00, 0x22, 0x00, 0x00, 0x00, 0x17, 0x00, 0x00, 0x00, 0x0a, 0x00, 0x00, 0x00, 0x05, 0x00, 0x00, 0x00, 0x2c,
        0x00, 0x00, 0x00, 0x3f, 0x00, 0x00, 0x00, 0x23, 0x00, 0x00, 0x00, 0x1c, 0x00, 0x00, 0x00, 0x0b, 0x00, 0x00, 0x00, 0x11, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x40, 0x00, 0x00, 0x00, 0x24, 0x00, 0x00, 0x00, 0x18, 0x00, 0x00, 0x00, 0x0d, 0x00, 0x00, 0x00, 0x10, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x41, 0x00, 0x00, 0x00, 0x25, 0x00, 0x00, 0x00, 0x0c, 0x00, 0x00, 0x00, 0x0e, 0x00, 0x00, 0x00, 0x36, 0x00, 0x00, 0x40, 0x00,
        0x00, 0x00, 0x00, 0x42, 0x00, 0x00, 0x00, 0x26, 0x00, 0x00, 0x00, 0x12, 0x00, 0x00, 0x00, 0x0f, 0x00, 0x00, 0x00, 0x37, 0x00, 0x00, 0x10, 0x00,
        0x00, 0x00, 0x00, 0x43, 0x00, 0x00, 0x00, 0x27, 0x00, 0x00, 0x00, 0x13, 0x00, 0x00, 0x00, 0x33, 0x00, 0x00, 0x00, 0x38, 0x00, 0x00, 0x00, 0xb0,
        0x00, 0x00, 0x00, 0x44, 0x00, 0x00, 0x00, 0x2d, 0x00, 0x00, 0x00, 0x2f, 0x00, 0x00, 0x00, 0x34, 0x00, 0x00, 0x00, 0x87, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x45, 0x00, 0x00, 0x00, 0x2e, 0x00, 0x00, 0x00, 0x30, 0x00, 0x00, 0x00, 0x32, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x46, 0x00, 0x00, 0x00, 0x2a, 0x00, 0x00, 0x00, 0x31, 0x00, 0x00, 0x00, 0x28, 0x00, 0x00, 0x20, 0x00, 0x00, 0x00, 0x00, 0x50,
        0x00, 0x00, 0x00, 0x47, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x52, 0x00, 0x00, 0x00, 0x51,
        0x00, 0x00, 0x00, 0x4c, 0x00, 0x00, 0x00, 0x4a, 0x00, 0x00, 0x00, 0x4b, 0x00, 0x00, 0x00, 0x4e, 0x00, 0x00, 0x00, 0x4d, 0x00, 0x00, 0x00, 0x4f,
        0x00, 0x00, 0x00, 0x53, 0x00, 0x00, 0x00, 0x55, 0x00, 0x00, 0x00, 0x60, 0x00, 0x00, 0x00, 0x5d, 0x00, 0x00, 0x00, 0x5a, 0x00, 0x00, 0x00, 0x62,
        0x00, 0x00, 0x00, 0x56, 0x00, 0x00, 0x00, 0x57, 0x00, 0x00, 0x00, 0x61, 0x00, 0x00, 0x00, 0x5e, 0x00, 0x00, 0x00, 0x5b, 0x00, 0x00, 0x00, 0x63,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x54, 0x00, 0x00, 0x00, 0x60, 0x00, 0x00, 0x00, 0x5d, 0x00, 0x00, 0x00, 0x5a, 0x00, 0x00, 0x00, 0x00,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x55, 0x00, 0x00, 0x00, 0x61, 0x00, 0x00, 0x00, 0x5e, 0x00, 0x00, 0x00, 0x5b, 0x00, 0x00, 0x00, 0x63,
        0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00, 0x56, 0x00, 0x00, 0x00, 0x57, 0x00, 0x00, 0x00, 0x85, 0x00, 0x00, 0x00, 0x58, 0x00, 0x00, 0x00, 0x00,
        0x00,
    ]

    /// 写入逐键颜色（报告 11，2026-11-17 真机实锤）：
    /// 帧 = [0B][09] + 377B 表，表 = 三页平面：R 页(槽0-125) + G 页(槽0-125) + B 页(槽0-124，末字节被截)
    /// 槽位 = 列×6+行（与报告 9 的 LED 索引完全一致，槽 0=Esc、槽 6=F1、槽 9=A）
    /// ledColors: LED 索引 → (R, G, B)；未指定的槽位用 fallback
    public func setPerKeyColors(ledColors: [Int: (UInt8, UInt8, UInt8)],
                                fallback: (UInt8, UInt8, UInt8)) throws {
        var table = [UInt8](repeating: 0, count: 378)
        for slot in 0..<126 {
            let (r, g, b) = ledColors[slot] ?? fallback
            table[slot] = r
            table[126 + slot] = g
            table[252 + slot] = b
        }
        try usb.setReport(0x0B, data: [0x09] + Array(table[0..<377]))
    }

    // MARK: - 键位映射（报告 9）

    /// 读键位映射表（504B = 126 条 × 4B，剥掉报告 ID）。仅供调试/dump 用；
    /// 写操作一律走 keymapModel()（固件在收到报告 12 宏写入后，GET 报告 9 会把
    /// ESC 条目清零——直接读改写会把脏数据写回去，见 keymapModel 的修复逻辑）。
    public func readKeymap() throws -> [UInt8] {
        Array(try usb.getReport(0x09, length: 505).dropFirst())
    }

    /// 写键位映射表（504B）。⚠ 必须基于 GET 读回的表做修改后写回（读-改-写）
    public func writeKeymap(_ table: [UInt8]) throws {
        guard table.count == 504 else { throw GM840Error.transfer("键位表长度必须 504B（当前 \(table.count)）") }
        try usb.setReport(0x09, data: table)
    }

    /// 键位表内存模型（避免读-改-写把固件的脏读回写回去）
    private var keymapModelCache: [UInt8]?

    /// 取键位表模型：首次 GET 读回并修复「被报告 12 写坏」的条目，之后用内存副本。
    /// 修复规则：条目 4B 全零且出厂表 b2 非零（usage=0 不合法，必为损坏）→ 还原出厂条目。
    public func keymapModel(forceReload: Bool = false) throws -> [UInt8] {
        if !forceReload, let c = keymapModelCache { return c }
        var t = try readKeymap()
        let f = GM840Protocol.factoryKeymap
        guard t.count == 504, f.count == 504 else { throw GM840Error.transfer("键位表长度异常: \(t.count)") }
        for i in 0..<126 {
            let e = i * 4
            if t[e] == 0, t[e + 1] == 0, t[e + 2] == 0, t[e + 3] == 0, f[e + 2] != 0 {
                t[e] = f[e]; t[e + 1] = f[e + 1]; t[e + 2] = f[e + 2]; t[e + 3] = f[e + 3]
            }
        }
        keymapModelCache = t
        return t
    }

    /// 丢弃内存里的键位表，下次读取重新走设备（拔插/外部改键后必须刷新）
    public func invalidateKeymapCache() {
        keymapModelCache = nil
    }

    /// 普通改键：把 LED 索引为 led 的键改成只输出 usage 的普通键。
    /// 必须同时清掉 b0/b1/b3：否则在 Control/Shift/Alt/Cmd 这类修饰键上改键时，
    /// 原来的修饰位会保留，按下去会变成「Control + 目标键」的组合键。
    /// 普通键出厂条目本身就是 `00 00 <usage> 00`，因此这项清理对普通键无副作用。
    public func remapKey(led: Int, outputUsage: UInt8) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        t[led * 4 + 0] = 0x00
        t[led * 4 + 1] = 0x00
        t[led * 4 + 2] = outputUsage
        t[led * 4 + 3] = 0x00
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 组合键：把 LED 索引为 led 的键改成「修饰键 + 主键」。
    /// 抓包实锤（2026-11-18 v3 抓包，led 72/F12 = Ctrl+C）：条目 = `00 <修饰掩码> <主键usage> 00`。
    /// 修饰掩码：01=Ctrl、02=Shift、04=Alt、08=Win（右侧修饰键 10=右Ctrl、20=右Shift、40=右Alt，官方 UI 不提供）。
    public func remapCombination(led: Int, modifiers: UInt8, keyUsage: UInt8) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        t[led * 4 + 0] = 0x00
        t[led * 4 + 1] = modifiers
        t[led * 4 + 2] = keyUsage
        t[led * 4 + 3] = 0x00
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 指派纯修饰键（Cmd / Opt / Ctrl / Shift）。条目格式与出厂修饰键一致：
    /// `00 <修饰掩码> 00 00`，不依赖 b2 主键。
    public func assignModifier(led: Int, modifierMask: UInt8) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        t[led * 4 + 0] = 0x00
        t[led * 4 + 1] = modifierMask
        t[led * 4 + 2] = 0x00
        t[led * 4 + 3] = 0x00
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 禁用键：条目 = `00 00 00 01`。b3=1 是禁用标记；
    /// 不能写全零，固件/读回逻辑会把全零当作损坏条目并还原出厂。
    public func disableKey(led: Int) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        t[led * 4 + 0] = 0x00
        t[led * 4 + 1] = 0x00
        t[led * 4 + 2] = 0x00
        t[led * 4 + 3] = 0x01
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 指派多媒体键。抓包实锤（t=1534.9-1594.0s，偏移已修正）：
    /// 同一条目 b0=01、b1=00、b2=consumer 高字节、b3=低字节。
    /// G=0x00E9 音量+、H=0x00CD 播放暂停、J=0x00E2 静音、K=0x0192 计算器。
    public func assignMediaKey(led: Int, consumerUsage: UInt16) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        t[led * 4 + 0] = 0x01
        t[led * 4 + 1] = 0x00
        t[led * 4 + 2] = UInt8(consumerUsage >> 8)
        t[led * 4 + 3] = UInt8(consumerUsage & 0xFF)
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 指派宏。条目格式：`02 (宏区-1) 模式 循环次数`。
    /// 宏 1 从 R12 偏移 0 开始，宏 2 从 192，…，宏 10 从 1728 开始。
    /// `.fixed` → b2=01、b3=次数；`.untilRelease` → b2=04、b3=1。
    public func assignMacro(led: Int, macroNumber: Int, loopCount: Int = 1,
                            loopMode: GM840MacroLoopMode = .fixed) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        let region = UInt8(clamping: max(0, min(GMMacroHardware.macroRegionCount - 1, macroNumber - 1)))
        let loops = UInt8(clamping: max(1, min(255, loopCount)))
        t[led * 4 + 0] = 0x02
        t[led * 4 + 1] = region
        t[led * 4 + 2] = loopMode.hardwareModeByte
        t[led * 4 + 3] = loopMode == .fixed ? loops : 1
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 一次写入多个宏指派（R9）。写 R12 会把 R9 重置成 Mac 默认表（ESC 会变成音量+），
    /// 所以写 R12 后必须用完整基准表重写整张 R9；调用方可传 `baseTable`（本机配置），
    /// 不传时退回当前缓存表。
    public func assignMacros(_ assignments: [(led: Int, macroNumber: Int, loopCount: Int)],
                             baseTable: [UInt8]? = nil) throws {
        try assignMacrosWithModes(assignments.map {
            (led: $0.led, macroNumber: $0.macroNumber, loopCount: $0.loopCount, loopMode: .fixed)
        }, baseTable: baseTable)
    }

    /// 支持“按住循环”的多宏指派；一次写完整张 R9，避免逐条写时读回表互相覆盖。
    public func assignMacrosWithModes(
        _ assignments: [(led: Int, macroNumber: Int, loopCount: Int, loopMode: GM840MacroLoopMode)],
        baseTable: [UInt8]? = nil
    ) throws {
        var t: [UInt8]
        if let baseTable, baseTable.count == 504 {
            t = baseTable
        } else {
            t = try keymapModel()
        }
        for item in assignments {
            let led = item.led
            guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
            let region = UInt8(clamping: max(0, min(GMMacroHardware.macroRegionCount - 1, item.macroNumber - 1)))
            let loops = UInt8(clamping: max(1, min(255, item.loopCount)))
            t[led * 4 + 0] = 0x02
            t[led * 4 + 1] = region
            t[led * 4 + 2] = item.loopMode.hardwareModeByte
            t[led * 4 + 3] = item.loopMode == .fixed ? loops : 1
        }
        try writeKeymap(t)
        keymapModelCache = t
    }

    /// 恢复默认：把该条目 4 字节整体还原为出厂表（b0/b1/b2/b3 全部）。
    /// 出厂表 factoryKeymap 系真机出厂状态逐字节抓取（504B，diff=0 验证过）。
    public func restoreKey(led: Int) throws {
        var t = try keymapModel()
        guard led >= 0, led * 4 + 3 < t.count else { throw GM840Error.transfer("LED 索引越界: \(led)") }
        let f = GM840Protocol.factoryKeymap
        guard led * 4 + 3 < f.count else { throw GM840Error.transfer("出厂表越界: \(led)") }
        t[led * 4 + 0] = f[led * 4 + 0]
        t[led * 4 + 1] = f[led * 4 + 1]
        t[led * 4 + 2] = f[led * 4 + 2]
        t[led * 4 + 3] = f[led * 4 + 3]
        try writeKeymap(t)
        keymapModelCache = t
    }

    // MARK: - 宏（报告 12）

    /// 写完整 R12 负载。帧 = [0c] + 1920B = 64 槽 × 30B。
    /// 注意：R12 不能回读，发送一次会整体覆盖键盘里的全部宏槽。
    public func writeMacroBlock(_ block: [UInt8]) throws {
        guard block.count == 1920 else {
            throw GM840Error.transfer("宏块长度必须是 1920B，实际 \(block.count)B")
        }
        try usb.setReport(0x0C, data: block)
    }

    /// 写单个宏槽。为兼容旧 CLI 保留；会把其余槽位清零。
    public func writeMacroSlot(_ slot: Int, instructions: [UInt8]) throws {
        guard slot >= 0, slot < GMMacroHardware.slotCount else { throw GM840Error.transfer("宏槽位越界: \(slot)") }
        guard instructions.count <= GMMacroHardware.slotSize else {
            throw GM840Error.transfer("宏槽超过 30B")
        }
        var block = [UInt8](repeating: 0, count: GMMacroHardware.slotCount * GMMacroHardware.slotSize)
        let start = slot * GMMacroHardware.slotSize
        block.replaceSubrange(start..<start + instructions.count, with: instructions)
        try writeMacroBlock(block)
    }

    /// 一次写入多个槽（槽 0..9 对应宏 1..10）。空槽清零。
    public func writeMacroSlots(_ slots: [[UInt8]]) throws {
        guard let block = GMMacroHardware.buildBlock(slots: slots) else {
            throw GM840Error.transfer("有宏槽超过 30B")
        }
        try writeMacroBlock(block)
    }

}

extension UInt8 {
    init(clamping v: Int) { self = v < 0 ? 0 : (v > 255 ? 255 : UInt8(v)) }
}
