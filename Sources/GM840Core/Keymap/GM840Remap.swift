// SPDX-License-Identifier: MIT
import Foundation

/// 修饰键掩码
public struct GMModifiers: OptionSet {
    public let rawValue: UInt8
    public init(rawValue: UInt8) { self.rawValue = rawValue }
    public static let ctrl = GMModifiers(rawValue: 0x01)
    public static let shift = GMModifiers(rawValue: 0x02)
    public static let alt = GMModifiers(rawValue: 0x04)
    public static let win = GMModifiers(rawValue: 0x08)
}

/// 宏事件
public struct GMMacroEvent: Equatable {
    public enum Kind: Equatable { case keyDown(UInt16), keyUp(UInt16), delay(Int) }
    public let kind: Kind
}

/// 报告 12（宏通道）构建器 —— 2026-11-17 真机 13 轮字节探针实锤
/// 指令 = 3B：[op][00][key]
///   op=0x00 → 按下 key（key=HID usage，0x00=宏结束）
///   op=0x8a → 松开 key（b2=要松开的键）
///   op=0x8c → 松开 key 并结束宏（b2=要松开的键）
/// 固件宏播放器：只积累按键、绝不自行松开；重复键因 HID 位图去重不会产生新事件，
/// 因此宏内必须显式松开。结尾必须松开全部按住的键，否则残留状态污染下一次触发。
public enum GMRemapReport {
    /// 报告 12 = 64 槽 × 30B（10 条指令 × 3B），槽位 0 = 宏 1
    public static let slotCount = 64
    public static let slotSize = 30
    public static let maxInstructions = 10

    public static let opPress: UInt8 = 0x00        // 按下（key=usage）
    public static let opRelease: UInt8 = 0x8a      // 松开（key=usage）
    public static let opReleaseEnd: UInt8 = 0x8c   // 松开 + 宏结束（key=usage）

    /// 按键序列（HID usage 数组，允许重复）→ 3B 指令流。
    /// 重复按同一键时自动插入松开；结尾自动松开全部并按 8c 结束。
    /// 超出 10 条指令容量时返回 nil（例如交替两键最多 5 个字符）。
    public static func encode(keys: [UInt8]) -> [UInt8]? {
        guard !keys.isEmpty else { return nil }
        var instr: [[UInt8]] = []
        var held: [UInt8] = []          // 当前按住的键（按按下顺序）
        var last: UInt8? = nil
        for k in keys {
            if held.contains(k) {
                instr.append([opRelease, 0x00, k])
                held.removeAll { $0 == k }
            }
            instr.append([opPress, 0x00, k])
            held.append(k)
            last = k
        }
        guard let lk = last else { return nil }
        // 结尾：先松开其余按住键，最后一条 = 松开 + 结束
        for k in held where k != lk {
            instr.append([opRelease, 0x00, k])
        }
        instr.append([opReleaseEnd, 0x00, lk])
        guard instr.count <= maxInstructions else { return nil }
        return instr.flatMap { $0 }
    }
}

/// 键的当前指派（从报告 9 键位表解码，偏移已修正）
public enum GMKeyAssignment: Equatable {
    case `default`          // 出厂状态
    case disabled           // 禁用：b3 = 1
    case remapped(UInt8)    // 普通改键：b2 = 输出 usage
    case modifier(UInt8)    // 纯修饰键改键：b1 = 修饰掩码，b2 = 0
    case combination(UInt8, UInt8)  // 组合键：b1 = 修饰掩码，b2 = 主键 usage
    case media(UInt16)      // 多媒体：b0=01，usage = b2<<8 | b3
    case macro(Int)         // 宏：b0=02，区索引 = b1，编号 = b1 + 1
}

public enum GMKeyAssignmentDecode {
    /// 从 504B 键位表解码某键（LED 索引）的当前指派
    public static func decode(_ table: [UInt8], led: Int) -> GMKeyAssignment {
        guard table.count >= 504, led >= 0, (led + 1) * 4 <= table.count else { return .default }
        let b0 = table[led * 4 + 0]
        let b1 = table[led * 4 + 1]
        let b2 = table[led * 4 + 2]
        let b3 = table[led * 4 + 3]
        if b0 == 0x00, b1 == 0x00, b2 == 0x00, b3 == 0x01 { return .disabled }
        if b0 == 0x01 { return .media(UInt16(b2) << 8 | UInt16(b3)) }
        if b0 == 0x02 { return .macro(Int(b1) + 1) }
        // 组合键：b0=00、b1≠0 且 b2≠0（2018-11-18 抓包实锤 00 01 06 00 = Ctrl+C）
        if b0 == 0x00, b1 != 0, b2 != 0 { return .combination(b1, b2) }
        // 纯修饰键：b0=00、b1≠0、b2=00；和出厂修饰掩码不同才算改键
        if b0 == 0x00, b1 != 0, b2 == 0 {
            let e = led * 4
            let factoryMask = (e + 1 < GM840Protocol.factoryKeymap.count)
                ? GM840Protocol.factoryKeymap[e + 1] : 0
            return b1 == factoryMask ? .default : .modifier(b1)
        }
        if b1 == 0x00, b0 == 0x00 {
            let e = led * 4
            let f0 = (e + 0 < GM840Protocol.factoryKeymap.count) ? GM840Protocol.factoryKeymap[e + 0] : 0
            let f1 = (e + 1 < GM840Protocol.factoryKeymap.count) ? GM840Protocol.factoryKeymap[e + 1] : 0
            let f2 = (e + 2 < GM840Protocol.factoryKeymap.count) ? GM840Protocol.factoryKeymap[e + 2] : 0
            let factoryWasPlainNormal = (f0 == 0x00 && f1 == 0x00 && f2 != 0x00)
            if factoryWasPlainNormal {
                if b2 != f2 { return .remapped(b2) }
            } else if b2 != 0x00 {
                // 出厂是修饰键 / 多媒体 / 宏，现在被写成普通键，必然算改键
                return .remapped(b2)
            }
        }
        return .default
    }
}

/// 键的显示名（UI 用）：修饰键按修饰掩码、普通键按出厂 usage、其余回退编号
public enum GMKeyDisplay {
    public static func name(for k: GMKey) -> String {
        let f = GM840Protocol.factoryKeymap
        let e = k.led * 4
        guard e + 3 < f.count else { return k.name }
        let b1 = f[e + 1]
        let b2 = f[e + 2]
        if b1 != 0, b2 == 0 {
            switch b1 {
            case 0x01: return "Ctrl"
            case 0x02: return "Shift"
            case 0x04: return "Opt"
            case 0x08: return "Cmd"
            case 0x10: return "Ctrl"
            case 0x20: return "Shift"
            case 0x40: return "Opt"
            default: return "M\(b1)"
            }
        }
        if b2 != 0 { return GMKeyUsages.name(of: b2) }
        return "#\(k.id)"
    }
}

/// 修饰掩码 → 显示名（macOS 称呼：Alt=Opt、Win=Cmd）
public enum GMModifierNames {
    public static func describe(_ mask: UInt8) -> String {
        var parts: [String] = []
        if mask & 0x01 != 0 { parts.append("Ctrl") }
        if mask & 0x02 != 0 { parts.append("Shift") }
        if mask & 0x04 != 0 { parts.append("Opt") }
        if mask & 0x08 != 0 { parts.append("Cmd") }
        if mask & 0x10 != 0 { parts.append("右Ctrl") }
        if mask & 0x20 != 0 { parts.append("右Shift") }
        if mask & 0x40 != 0 { parts.append("右Opt") }
        return parts.isEmpty ? "无" : parts.joined(separator: "+")
    }
}

/// 键的默认 HID usage = 出厂表 b2 字节（条目索引 = LED 索引，逐键核对过）
public enum GMKeyUsages {
    public static func defaultUsage(led: Int) -> UInt8? {
        guard led >= 0, led * 4 + 2 < GM840Protocol.factoryKeymap.count else { return nil }
        let u = GM840Protocol.factoryKeymap[led * 4 + 2]
        return u == 0 ? nil : u
    }

    /// usage → 显示名（常见 HID usage）
    public static func name(of usage: UInt8) -> String {
        switch usage {
        case 0x04...0x1D: return String(UnicodeScalar(0x41 + Int(usage) - 0x04) ?? "?")
        case 0x27: return "0"
        case 0x1E...0x26: return String(usage - 0x1E + 1)
        case 0x29: return "ESC"
        case 0x2A: return "Backspace"
        case 0x2B: return "TAB"
        case 0x2C: return "Space"
        case 0x2D: return "-"
        case 0x2E: return "="
        case 0x2F: return "["
        case 0x30: return "]"
        case 0x31: return "\\"
        case 0x33: return ";"
        case 0x34: return "'"
        case 0x35: return "`"
        case 0x36: return ","
        case 0x37: return "."
        case 0x38: return "/"
        case 0x39: return "CapsLock"
        case 0x3A...0x45: return "F\(usage - 0x3A + 1)"
        case 0x68...0x73: return "F\(usage - 0x68 + 13)"
        case 0x46: return "PrtSc"
        case 0x47: return "ScrLk"
        case 0xB0: return "Fn"
        case 0x49: return "Insert"
        case 0x4A: return "Home"
        case 0x4B: return "PgUp"
        case 0x4C: return "Del"
        case 0x4D: return "End"
        case 0x4E: return "PgDn"
        case 0x4F: return "→"
        case 0x50: return "←"
        case 0x51: return "↓"
        case 0x52: return "↑"
        case 0x28: return "Return"
        case 0xE0: return "左Ctrl"
        case 0xE1: return "左Shift"
        case 0xE2: return "左Alt"
        case 0xE3: return "左Win"
        case 0xE4: return "右Ctrl"
        case 0xE5: return "右Shift"
        case 0xE6: return "右Alt"
        case 0xE7: return "右Win"
        default: return "0x\(String(usage, radix: 16))"
        }
    }
}

/// 多媒体键（Consumer usage，16 位，编码 b2=高字节/b3=低字节，抓包实锤）
public struct GMMediaKey: Identifiable {
    public let name: String
    public let usage: UInt16
    public let symbol: String
    public let enabled: Bool
    public var id: String { name }
}

public enum GMRemapMedia {
    /// Mac 键盘顶部功能键（从左到右）。
    /// 亮度−/亮度+ 的 Consumer usage 仅作标识；写入时 App 会改发 F14/F15，
    /// 触发 macOS「键盘快捷键 → 显示器」的原生亮度。
    public static let macRow: [GMMediaKey] = [
        GMMediaKey(name: "亮度−", usage: 0x0070, symbol: "sun.min", enabled: true),
        GMMediaKey(name: "亮度+", usage: 0x006F, symbol: "sun.max", enabled: true),
        GMMediaKey(name: "调度中心", usage: 0x029F, symbol: "rectangle.3.group", enabled: true),
        GMMediaKey(name: "聚焦", usage: 0x0221, symbol: "magnifyingglass", enabled: true),
        GMMediaKey(name: "听写", usage: 0xFFFE, symbol: "mic", enabled: true),
        GMMediaKey(name: "勿扰", usage: 0xFFFF, symbol: "moon", enabled: true),
        GMMediaKey(name: "上一曲", usage: 0x00B6, symbol: "backward", enabled: true),
        GMMediaKey(name: "播放/暂停", usage: 0x00CD, symbol: "playpause", enabled: true),
        GMMediaKey(name: "下一曲", usage: 0x00B5, symbol: "forward", enabled: true),
        GMMediaKey(name: "静音", usage: 0x00E2, symbol: "speaker.slash", enabled: true),
        GMMediaKey(name: "音量−", usage: 0x00EA, symbol: "speaker.wave.1", enabled: true),
        GMMediaKey(name: "音量+", usage: 0x00E9, symbol: "speaker.wave.3", enabled: true),
    ]

    /// 锁屏不是 Consumer Usage，而是 macOS 的 ⌃⌘Q 系统快捷键。
    /// 用一个不会与真实媒体 usage 冲突的哨兵值表示，写入时改走 R9 组合键。
    public static let lockScreenUsage: UInt16 = 0xFFFD
    public static let lockScreenModifiers: UInt8 = GMModifiers.ctrl.rawValue | GMModifiers.win.rawValue
    public static let lockScreenKeyUsage: UInt8 = 0x14  // Q

    /// 截屏同样是 macOS 系统快捷键 ⇧⌘3，写 R9 组合键而不是 Consumer Usage。
    public static let screenshotUsage: UInt16 = 0xFFFC
    public static let screenshotModifiers: UInt8 = GMModifiers.shift.rawValue | GMModifiers.win.rawValue
    public static let screenshotKeyUsage: UInt8 = 0x20  // 3

    /// 媒体面板额外提供的系统快捷键项；不放进 macRow，避免影响 F1–F12 Mac 布局。
    public static let systemShortcuts: [GMMediaKey] = [
        GMMediaKey(name: "截屏", usage: screenshotUsage, symbol: "camera.viewfinder", enabled: true),
        GMMediaKey(name: "锁屏", usage: lockScreenUsage, symbol: "lock", enabled: true),
    ]

    /// 媒体键面板实际展示的全部项目（macRow 仍只保留 F1–F12 对应的 12 项）。
    public static let pickerItems: [GMMediaKey] = macRow + systemShortcuts

    public static let items: [(String, UInt16)] = [
        ("音量+", 0x00E9), ("音量−", 0x00EA), ("静音", 0x00E2),
        ("播放/暂停", 0x00CD), ("下一曲", 0x00B5), ("上一曲", 0x00B6),
        ("计算器", 0x0192), ("邮件", 0x018A), ("我的电脑", 0x0194),
        ("截屏", screenshotUsage), ("锁屏", lockScreenUsage),
    ]

    public static func name(of usage: UInt16) -> String {
        if usage == screenshotUsage { return "截屏" }
        if usage == lockScreenUsage { return "锁屏" }
        if let m = macRow.first(where: { $0.usage == usage }) { return m.name }
        return items.first(where: { $0.1 == usage })?.0 ?? "0x\(String(usage, radix: 16))"
    }

    /// 给键盘视图用的 SF Symbol；未知的多媒体键返回 nil 时退回键名。
    public static func symbol(of usage: UInt16) -> String? {
        if usage == screenshotUsage { return "camera.viewfinder" }
        if usage == lockScreenUsage { return "lock" }
        if let m = macRow.first(where: { $0.usage == usage }) { return m.symbol }
        switch usage {
        case 0x0192: return "function"
        case 0x018A: return "envelope"
        case 0x0194: return "desktopcomputer"
        default: return nil
        }
    }
}
