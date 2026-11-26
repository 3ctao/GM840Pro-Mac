// SPDX-License-Identifier: MIT
import Foundation
import GM840Core

// gm840ctl — GM840 Pro 灯控命令行工具
// 用法:
//   gm840ctl status                读取状态
//   gm840ctl effect <1-20>         切换灯效（20=关）
//   gm840ctl brightness <0-5>      亮度
//   gm840ctl color <0-4>           颜色（5 个预设：红/黄/绿/蓝/紫）
//   gm840ctl rgb <R> <G> <B>       任意 RGB 颜色（0-255）
//   gm840ctl off                   关灯

let args = CommandLine.arguments
let usb = GM840USB()
let proto = GM840Protocol(usb: usb)

let presets: [(UInt8, UInt8, UInt8)] = [(0xff, 0x00, 0x00), (0xff, 0xff, 0x00), (0x00, 0xff, 0x00), (0x00, 0x00, 0xff), (0xff, 0x00, 0xff)]

func fail(_ msg: String) -> Never {
    fputs("错误: \(msg)\n", stderr)
    exit(1)
}

do {
    try usb.open()
    defer { usb.close() }
    let state = try proto.readState()

    let cmd = args.count > 1 ? args[1] : "status"
    switch cmd {
    case "status":
        print("连接: OK")
        print("灯效: \(state.uiEffect) (\(GM840Effects.names[state.uiEffect] ?? "未知"))")
        print("亮度: \(state.brightness)/5")
        print("速度回显寄存器: \(state.colorIndex)")
    case "effect":
        guard args.count > 2, let e = Int(args[2]) else { fail("用法: effect <1-20>") }
        try proto.applyEffect(e, brightness: state.brightness)
        print("已应用灯效 \(e): \(GM840Effects.names[e] ?? "未知")")
    case "speed":
        guard args.count > 2, let level = Int(args[2]), (1...5).contains(level) else { fail("用法: speed <1-5>（1=慢，5=快）") }
        let e = state.uiEffect == 20 ? 1 : state.uiEffect
        try proto.applyEffect(e, brightness: state.brightness, speed: UInt8(level - 1))
        print("速度 -> \(level)/5")
    case "brightness":
        guard args.count > 2, let b = Int(args[2]) else { fail("用法: brightness <0-5>") }
        let e = state.uiEffect == 20 ? 1 : state.uiEffect
        try proto.applyEffect(e, brightness: b)
        print("亮度 -> \(b)")
    case "rawbright":
        guard args.count >= 3, let b = Int(args[2]), b >= 0, b <= 5 else { fail("用法: rawbright <亮度0-5> [data0] [data1] [data2]") }
        var p10 = [UInt8](repeating: 0, count: 41)
        p10[0] = args.count > 3 ? UInt8(args[3], radix: 16) ?? 0x0F : 0x0F
        p10[1] = args.count > 4 ? UInt8(args[4], radix: 16) ?? 0x01 : 0x01
        p10[2] = args.count > 5 ? UInt8(args[5], radix: 16) ?? 0x01 : 0x01
        p10[3] = UInt8(b)
        p10[4] = 0
        p10[5] = 0xff
        p10[6] = 0x00
        p10[7] = 0x00
        try usb.setReport(0x0A, data: p10)
        Thread.sleep(forTimeInterval: 0.15)
        let after = try proto.readState()
        print("rawbright -> 亮度 \(b), 灯效 \(after.uiEffect) (\(GM840Effects.names[after.uiEffect] ?? "未知")), hw \(after.hwEffect), 亮度回读 \(after.brightness), params[0..4]=\(after.params.prefix(5).map { String(format: "%02x", $0) }.joined(separator: " "))")
    case "color":
        guard args.count > 2, let c = Int(args[2]) else { fail("用法: color <0-4>") }
        let e = state.uiEffect == 20 ? 1 : state.uiEffect
        let (r, g, b) = presets[max(0, min(4, c))]
        try proto.applyRGB((r, g, b), uiEffect: e, brightness: state.brightness)
        print("颜色 -> 预设 \(c) RGB(\(r), \(g), \(b))")
    case "rgb":
        guard args.count > 4,
              let r = UInt8(args[2]), let g = UInt8(args[3]), let b = UInt8(args[4]) else { fail("用法: rgb <R> <G> <B>（0-255）") }
        let e = state.uiEffect == 20 ? 1 : state.uiEffect
        try proto.applyRGB((r, g, b), uiEffect: e, brightness: state.brightness)
        print("颜色 -> RGB(\(r), \(g), \(b))")
    case "rawrgb":
        // 只写报告 10 两次，不走 R11/R9 提交；用于快速试色，避免完整序列在 CLI 里崩溃。
        guard args.count > 4,
              let r = UInt8(args[2]), let g = UInt8(args[3]), let b = UInt8(args[4]) else { fail("用法: rawrgb <R> <G> <B>（0-255）") }
        var p10 = [UInt8](repeating: 0, count: 41)
        p10[0] = UInt8(clamping: state.uiEffect == 20 ? 1 : state.uiEffect)
        p10[1] = 1
        p10[2] = 1
        p10[3] = UInt8(clamping: state.brightness)
        p10[4] = 0
        p10[5] = r
        p10[6] = g
        p10[7] = b
        try usb.setReport(0x0A, data: p10)
        print("rawrgb -> RGB(\(r), \(g), \(b))，灯效 \(state.uiEffect)，亮度 \(state.brightness)")
    case "perkey-range":
        // 二分定位用：只把 [start, end) 槽位写成指定颜色，其余全零
        guard args.count > 6,
              let r = UInt8(args[2]), let g = UInt8(args[3]), let b = UInt8(args[4]),
              let s = Int(args[5]), let e = Int(args[6]), s >= 0, e <= 126, s < e else { fail("用法: perkey-range <R> <G> <B> <start> <end>（槽位区间）") }
        var table = [UInt8](repeating: 0, count: 378)
        for i in s..<e { table[i * 3] = r; table[i * 3 + 1] = g; table[i * 3 + 2] = b }
        try proto.applyEffect(19, rgb: (r, g, b), brightness: 5)
        Thread.sleep(forTimeInterval: 0.2)
        try usb.setReport(0x0B, data: [0x09] + Array(table[0..<377]))
        Thread.sleep(forTimeInterval: 0.2)
        try proto.applyEffect(19, rgb: (r, g, b), brightness: 5)
        print("已写槽位区间 [\(s), \(e)) = RGB(\(r), \(g), \(b))，其余全零，灯效 19")
    case "perkeyrgb":
        // 真机验证：perkeyrgb <槽位> <RRGGBB> [<槽位> <RRGGBB> ...]，未指定的槽位全灭
        guard args.count > 3 && (args.count - 2) % 2 == 0 else { fail("用法: perkeyrgb <槽位> <RRGGBB> ...") }
        var colors: [Int: (UInt8, UInt8, UInt8)] = [:]
        var i = 2
        while i + 1 < args.count {
            guard let slot = Int(args[i]), slot >= 0, slot < 126,
                  let hex = UInt32(args[i + 1], radix: 16) else { fail("参数错误: \(args[i]) \(args[i + 1])") }
            colors[slot] = (UInt8((hex >> 16) & 0xFF), UInt8((hex >> 8) & 0xFF), UInt8(hex & 0xFF))
            i += 2
        }
        try proto.applyEffect(19, rgb: (255, 0, 0), brightness: 5)
        Thread.sleep(forTimeInterval: 0.2)
        try proto.setPerKeyColors(ledColors: colors, fallback: (0, 0, 0))
        Thread.sleep(forTimeInterval: 0.2)
        try proto.applyEffect(19, rgb: (255, 0, 0), brightness: 5)
        print("已写入逐键 RGB：\(colors.map { "槽\($0.key)=\(String(format: "%02X%02X%02X", $0.value.0, $0.value.1, $0.value.2))" }.joined(separator: " "))")
    case "perkeyat":
        // 按偏移探针：perkeyat <offset> <hex...> — 在表偏移 offset 起写字节；同时点亮槽位6（F1）做观察目标
        guard args.count > 3, let off = Int(args[2]), off >= 0, off < 377 else { fail("用法: perkeyat <offset 0-376> <hex> ...") }
        var vals: [UInt8] = []
        for a in args[3...] {
            guard let v = UInt8(a, radix: 16) else { fail("非法十六进制: \(a)") }
            vals.append(v)
        }
        var table = [UInt8](repeating: 0, count: 378)
        table[6] = 0xff   // F1 常亮做观察目标
        for (i, v) in vals.enumerated() where off + i < 378 { table[off + i] = v }
        try proto.applyEffect(19, rgb: (255, 0, 0), brightness: 5)
        Thread.sleep(forTimeInterval: 0.2)
        try usb.setReport(0x0B, data: [0x09] + Array(table[0..<377]))
        Thread.sleep(forTimeInterval: 0.2)
        try proto.applyEffect(19, rgb: (255, 0, 0), brightness: 5)
        print("已写入：槽位6(F1)=FF，表偏移 \(off) 起: \(vals.map { String(format: "%02x", $0) }.joined(separator: " "))")
    case "custom":
        // 探针：切换灯效刷新自定义模式颜色。custom <R> <G> <B> → 常亮色→自定义色（不动逐键表）
        guard args.count > 4,
              let r = UInt8(args[2]), let g = UInt8(args[3]), let b = UInt8(args[4]) else { fail("用法: custom <R> <G> <B>") }
        try proto.applyEffect(1, rgb: (r, g, b), brightness: 5)
        Thread.sleep(forTimeInterval: 0.3)
        try proto.applyEffect(19, rgb: (r, g, b), brightness: 5)
        print("已切换：常亮 RGB(\(r),\(g),\(b)) → 自定义 RGB(\(r),\(g),\(b))")
    case "perkeyx":
        // 原始字节探针：perkeyx <R> <G> <B> <hex> <hex> ... 把字节写到表偏移 2..2+n，其余全零
        guard args.count > 5,
              let cr = UInt8(args[2]), let cg = UInt8(args[3]), let cb = UInt8(args[4]) else { fail("用法: perkeyx <R> <G> <B> <hex> ...") }
        var vals: [UInt8] = []
        for a in args[5...] {
            guard let v = UInt8(a, radix: 16) else { fail("非法十六进制: \(a)") }
            vals.append(v)
        }
        var table = [UInt8](repeating: 0, count: 378)
        for (i, v) in vals.enumerated() where i < 378 { table[i] = v }
        try proto.applyEffect(19, rgb: (cr, cg, cb), brightness: 5)
        Thread.sleep(forTimeInterval: 0.2)
        try usb.setReport(0x0B, data: [0x09] + Array(table[0..<377]))
        Thread.sleep(forTimeInterval: 0.2)
        try proto.applyEffect(19, rgb: (cr, cg, cb), brightness: 5)
        print("已写入 全局色(\(cr),\(cg),\(cb))，表偏移 2..\(2 + vals.count - 1): \(vals.map { String(format: "%02x", $0) }.joined(separator: " "))，其余全零")
    case "perkey":
        // 逐键颜色测试：官方结构 [0B][09][377B]（126 槽 × [R][G][B]，尾部截 1B）
        // perkey <R> <G> <B>          全部槽位同色
        // perkey <R> <G> <B> <slot>   只写指定槽位，其余全零
        guard args.count > 4,
              let r = UInt8(args[2]), let g = UInt8(args[3]), let b = UInt8(args[4]) else { fail("用法: perkey <R> <G> <B> [slot]（0-255 / 0-125）") }
        var table = [UInt8](repeating: 0, count: 378)
        if args.count > 5, let slot = Int(args[5]), slot >= 0, slot < 126 {
            table[slot * 3] = r; table[slot * 3 + 1] = g; table[slot * 3 + 2] = b
        } else {
            for i in 0..<126 { table[i * 3] = r; table[i * 3 + 1] = g; table[i * 3 + 2] = b }
        }
        try proto.applyEffect(19, rgb: (r, g, b), brightness: 5)
        Thread.sleep(forTimeInterval: 0.2)
        try usb.setReport(0x0B, data: [0x09] + Array(table[0..<377]))
        Thread.sleep(forTimeInterval: 0.2)
        try proto.applyEffect(19, rgb: (r, g, b), brightness: 5)
        print("已按官方顺序写入 R10→R11([0B][09][377B])→R10，灯效 19" + (args.count > 5 ? "，仅槽位 \(args[5])" : "，全部槽位"))
    case "off":
        try proto.applyEffect(20)
        print("已关灯")
    case "scan":
        // 只读扫描：看看用户键位表是否藏在别的报告号里（危险动作：仅 GET）
        for id in 1...20 {
            do {
                let d = try usb.getReport(UInt8(id), length: 512)
                let head = d.prefix(12).map { String(format: "%02x", $0) }.joined(separator: " ")
                print("报告\(id): len=\(d.count) \(head)")
                if d.count >= 92 {
                    let e = d[(88..<92)].map { String(format: "%02x", $0) }.joined(separator: " ")
                    print("    led22 条目: \(e)")
                }
            } catch {
                print("报告\(id): 失败")
            }
        }
    case "vendortest":
        let first: [UInt8] = [0x39, 0x20, 0x06, 0x00, 0x01, 0x00, 0x00, 0x00, 0x00]
        for (bm, idx) in [(0x20, 0), (0x20, 1), (0x40, 0), (0x40, 1), (0x21, 0), (0x21, 1)] {
            do {
                try usb.controlTransfer(bmRequestType: UInt8(bm), bRequest: 0, wValue: 0, wIndex: UInt16(idx), data: first)
                print("bm=0x\(String(bm, radix: 16)) idx=\(idx): OK")
            } catch {
                print("bm=0x\(String(bm, radix: 16)) idx=\(idx): \(error.localizedDescription)")
            }
        }
    case "getreport":
        guard args.count > 3, let id = UInt8(args[2]), let len = Int(args[3]) else { fail("用法: getreport <id> <len>") }
        let d = try usb.getReport(id, length: len)
        print("报告\(id) len=\(d.count): " + d.map { String(format: "%02x", $0) }.joined(separator: " "))
    case "dump11":
        // 调试用：尝试读回报告 11（逐键颜色表）
        let raw = try usb.getReport(0x0B, length: 380)
        let nz = raw.enumerated().filter { $0.element != 0 }.map { "\($0.offset):\(String(format: "%02x", $0.element))" }
        print("报告 11 长度: \(raw.count)")
        print("非零字节: \(nz.prefix(40).joined(separator: " "))")
        print("头 16B: \(Array(raw.prefix(16)).map { String(format: "%02x", $0) }.joined(separator: " "))")
    case "dump9":
        // 调试用：打印报告 9 键位表（126 条 × 4B）
        let raw = try usb.getReport(0x09, length: 505)
        let t = Array(raw.dropFirst())
        print("报告 9 长度: \(t.count)")
        for i in 0..<t.count / 4 {
            let e = Array(t[i * 4..<min(i * 4 + 4, t.count)])
            print(String(format: "%3d: %02x %02x %02x %02x", i, e.count > 0 ? e[0] : 0, e.count > 1 ? e[1] : 0, e.count > 2 ? e[2] : 0, e.count > 3 ? e[3] : 0))
        }
    case "labels":
        // 打印整块键盘的显示名（UI 用），核对是否有异常键名
        for k in GMKeyLayout.keys {
            print(String(format: "id %2d  led %3d  %@", k.id, k.led, GMKeyDisplay.name(for: k)))
        }
    case "raw9":
        // 调试：直接写某 LED 条目的完整 4 字节（走内存模型，带 ESC 修复）
        guard args.count > 6,
              let led = Int(args[2]),
              led >= 0, led < 126,
              let b0 = UInt8(args[3], radix: 16), let b1 = UInt8(args[4], radix: 16),
              let b2 = UInt8(args[5], radix: 16), let b3 = UInt8(args[6], radix: 16) else { fail("用法: raw9 <led> <b0> <b1> <b2> <b3>（十六进制）") }
        var t = try proto.keymapModel()
        t[led * 4 + 0] = b0; t[led * 4 + 1] = b1; t[led * 4 + 2] = b2; t[led * 4 + 3] = b3
        try proto.writeKeymap(t)
        print("led \(led) 条目已写入: \(String(format: "%02x %02x %02x %02x", b0, b1, b2, b3))")
    case "remap":
        // 调试/自测：把 LED 索引 led 的键改成输出 usage（改 b2；usage=00 不合法，请用 restore）
        guard args.count > 3, let led = Int(args[2]), let u = UInt8(args[3], radix: 16) else { fail("用法: remap <led> <usage十六进制>") }
        try proto.remapKey(led: led, outputUsage: u)
        print("改键已写入: led \(led) → usage 0x\(String(u, radix: 16))")
    case "media":
        // 调试/自测：指派多媒体键（16 位 consumer usage）。
        // 亮度特殊：macOS 原生亮度绑在 F14/F15 系统快捷键上，这里改发键盘 usage。
        guard args.count > 3, let led = Int(args[2]), let u = UInt16(args[3], radix: 16) else { fail("用法: media <led> <usage十六进制>") }
        if u == 0x0070 {
            try proto.remapKey(led: led, outputUsage: 0x69)
            print("亮度−已写入: led \(led) → F14（系统亮度快捷键）")
        } else if u == 0x006F {
            try proto.remapKey(led: led, outputUsage: 0x6A)
            print("亮度+已写入: led \(led) → F15（系统亮度快捷键）")
        } else {
            try proto.assignMediaKey(led: led, consumerUsage: u)
            print("多媒体已写入: led \(led) → usage 0x\(String(u, radix: 16))")
        }
    case "restore":
        // 调试/自测：把 led 键条目恢复为出厂 4 字节
        guard args.count > 2, let led = Int(args[2]) else { fail("用法: restore <led>") }
        try proto.restoreKey(led: led)
        print("led \(led) 已恢复出厂条目")
    case "macro-raw":
        // 调试/实验：把原始 3B 指令字节直接写进槽位 0（不经过编码器），并指派给 led
        guard args.count > 3, let led = Int(args[2]) else { fail("用法: macro-raw <led> <原始字节十六进制...>") }
        let raw = args[3...].compactMap { UInt8($0, radix: 16) }
        guard raw.count <= 30 else { fail("槽位容量 30B（10 条指令）") }
        var stream = [UInt8](repeating: 0, count: 1920)
        stream.replaceSubrange(0..<raw.count, with: raw)
        try proto.writeMacroSlot(0, instructions: stream)
        Thread.sleep(forTimeInterval: 0.1)
        try proto.assignMacro(led: led, macroNumber: 1)
        print("原始宏已写入槽位 0 并指派给 led \(led)")
    case "macroslot":
        // 调试：只写报告 12 槽位 0（不碰报告 9），用于隔离排查
        guard args.count > 2 else { fail("用法: macroslot <原始字节十六进制...>") }
        let raw = args[2...].compactMap { UInt8($0, radix: 16) }
        guard raw.count <= 30 else { fail("槽位容量 30B") }
        var stream = [UInt8](repeating: 0, count: 1920)
        stream.replaceSubrange(0..<raw.count, with: raw)
        try proto.writeMacroSlot(0, instructions: stream)
        print("仅写入槽位 0（\(raw.count)B），未动报告 9")
    case "macroslot-at":
        // 调试：写到指定槽位（0 起），不碰报告 9；用于不覆盖槽位 0 的试验
        guard args.count > 3, let slot = Int(args[2]), slot >= 0, slot < 64 else { fail("用法: macroslot-at <slot> <原始字节十六进制...>") }
        let raw = args[3...].compactMap { UInt8($0, radix: 16) }
        guard raw.count <= 30 else { fail("槽位容量 30B") }
        try proto.writeMacroSlot(slot, instructions: raw)
        print("已写入槽位 \(slot)（\(raw.count)B），未动报告 9")
    case "assignmacro":
        // 调试：只改报告 9，把 led 指派到指定宏编号；可选第 5 参数是循环次数
        guard args.count > 3, let led = Int(args[2]), let n = Int(args[3]) else { fail("用法: assignmacro <led> <宏编号> [循环次数]") }
        let loop = args.count > 4 ? (Int(args[4]) ?? 1) : 1
        try proto.assignMacro(led: led, macroNumber: n, loopCount: loop)
        print("led \(led) 已指派到宏 \(n)，循环 \(loop) 次")
    case "assignmacros":
        // 一次写完整 R9，避免多次写之间读回损坏导致互相覆盖
        // 用法: assignmacros <led>:<宏编号>[:<循环次数>] [...]
        guard args.count > 2 else { fail("用法: assignmacros <led>:<宏编号>[:<循环次数>] [...]") }
        var assignments: [(led: Int, macroNumber: Int, loopCount: Int)] = []
        for arg in args[2...] {
            let parts = arg.split(separator: ":")
            guard parts.count >= 2, let led = Int(parts[0]), let n = Int(parts[1]) else {
                fail("指派参数错误: \(arg)")
            }
            let loop = parts.count > 2 ? (Int(parts[2]) ?? 1) : 1
            assignments.append((led: led, macroNumber: n, loopCount: loop))
        }
        try proto.assignMacros(assignments)
        print("已一次写入 R9：" + assignments.map { "led \($0.led)→宏 \($0.macroNumber)（\($0.loopCount) 次）" }.joined(separator: "，"))
    case "maccode":
        // 调试：按 3B 格式生成 30B 宏，只打印不写键盘
        // 用法: maccode <旧 loopMode> <旧 loopCount> <HID usage> <按下前等待ms> <按住ms>
        // 循环次数现在写在 R9 的 b3。
        guard args.count > 6,
              let _ = Int(args[2]), let _ = Int(args[3]),
              let usage = UInt8(args[4], radix: 16),
              let downDelay = Int(args[5]), let upDelay = Int(args[6]) else {
            fail("用法: maccode <loopMode> <loopCount> <usage十六进制> <按下前等待ms> <按住ms>")
        }
        let steps = [
            GMMacroHardware.Step(usage: usage, isDown: true, delay: downDelay),
            GMMacroHardware.Step(usage: usage, isDown: false, delay: upDelay),
        ]
        guard let data = GMMacroHardware.encode3B(steps: steps) else {
            fail("无法编码：超过 30B 或键码不可用")
        }
        print("\(data.count)B: " + data.map { String(format: "%02x", $0) }.joined(separator: " "))
    case "macro-expand":
        // 调试：验证组合键展开与编码，不写键盘
        // 用法: macro-expand <mods> <usage> <delayBefore> <hold> [<mods> <usage> <delayBefore> <hold> ...]
        guard args.count > 5, (args.count - 2) % 4 == 0 else {
            fail("用法: macro-expand <mods> <usage> <delayBefore> <hold> [...]（mods 位：01 Ctrl, 02 Opt, 04 Shift, 08 Cmd）")
        }
        var chordSteps: [GMMacroHardware.ChordStep] = []
        var i = 2
        while i + 3 < args.count {
            guard let mods = UInt8(args[i], radix: 16),
                  let usage = UInt8(args[i + 1], radix: 16),
                  let delay = Int(args[i + 2]), let hold = Int(args[i + 3]) else {
                fail("参数错误: \(args[i...min(i + 3, args.count - 1)].joined(separator: " "))")
            }
            chordSteps.append(.init(usage: usage, modifiers: mods, delayBefore: delay, hold: hold))
            i += 4
        }
        let expanded = GMMacroHardware.expand(steps: chordSteps)
        print("展开 \(expanded.count) 个事件:")
        for (index, step) in expanded.enumerated() {
            print("  \(index): \(step.isDown ? "↓" : "↑") usage=0x\(String(format: "%02x", step.usage)) delay=\(step.delay)ms")
        }
        if let data = GMMacroHardware.encode3B(steps: expanded) {
            print("单次 \(data.count)B: " + data.map { String(format: "%02x", $0) }.joined(separator: " "))
        } else {
            print("3B 编码失败：超过 10 条事件、超过 30B，或含修饰键（固件宏播放器不支持修饰键）")
        }
    case "macro-explicit":
        // 调试：按官方事件列表编码，每个三元组是 usage / 1=按下或0=松开 / 等待ms
        guard args.count > 4, (args.count - 2) % 3 == 0 else {
            fail("用法: macro-explicit <usage> <1|0> <delayMs> [...]")
        }
        var explicitSteps: [GMMacroHardware.Step] = []
        var j = 2
        while j + 2 < args.count {
            guard let usage = UInt8(args[j], radix: 16),
                  let down = Int(args[j + 1]), down == 0 || down == 1,
                  let delay = Int(args[j + 2]) else {
                fail("事件参数错误: \(args[j...min(j + 2, args.count - 1)].joined(separator: " "))")
            }
            explicitSteps.append(.init(usage: usage, isDown: down == 1, delay: delay))
            j += 3
        }
        if let data = GMMacroHardware.encode3BRegion(steps: explicitSteps, explicitEvents: true) {
            print("\(data.count)B: " + data.map { String(format: "%02x", $0) }.joined(separator: " "))
        } else {
            fail("显式事件编码失败")
        }
    case "macro-chain":
        // 实验：写槽位 0 + 槽位 1，指派 b2=1、b3=2，测试固件是否连播两个槽
        // 用法: macro-chain <led> <槽0字节...> -- <槽1字节...>
        guard args.count > 4, let led = Int(args[2]) else { fail("用法: macro-chain <led> <槽0十六进制...> -- <槽1十六进制...>") }
        guard let sep = args[3...].firstIndex(of: "--") else { fail("需要 -- 分隔两个槽") }
        let raw0 = args[3..<sep].compactMap { UInt8($0, radix: 16) }
        let raw1 = args[(sep + 1)...].compactMap { UInt8($0, radix: 16) }
        guard raw0.count <= 30, raw1.count <= 30 else { fail("每个槽最多 30B") }
        var s0 = [UInt8](repeating: 0, count: 1920)
        var s1 = [UInt8](repeating: 0, count: 1920)
        s0.replaceSubrange(0..<raw0.count, with: raw0)
        s1.replaceSubrange(0..<raw1.count, with: raw1)
        try proto.writeMacroSlot(0, instructions: s0)
        Thread.sleep(forTimeInterval: 0.1)
        try proto.writeMacroSlot(1, instructions: s1)
        Thread.sleep(forTimeInterval: 0.1)
        var t = try proto.keymapModel()
        t[led * 4 + 0] = 0x02
        t[led * 4 + 1] = 0x00
        t[led * 4 + 2] = 0x01
        t[led * 4 + 3] = 0x02
        try proto.writeKeymap(t)
        print("槽 0+1 已写入，led \(led) 指派 b2=01 b3=02")
    case "report6":
        // 实验：官方宏通道 report 0x06，payload = 05 00 00 40 00 <arg> 00 + 1024B
        // 用法: report6 <argHex> <byte,byte...> [out|feature]
        guard args.count > 3 else { fail("用法: report6 <argHex> <byte,byte...> [out|feature]") }
        guard let arg = UInt8(args[2], radix: 16) else { fail("arg 必须是十六进制字节") }
        var block = args[3].split(separator: ",").compactMap { UInt8($0, radix: 16) }
        guard !block.isEmpty, block.count <= 1024 else { fail("block 长度必须 1...1024") }
        block += [UInt8](repeating: 0, count: 1024 - block.count)
        let header: [UInt8] = [0x05, 0x00, 0x00, 0x40, 0x00, arg, 0x00]
        let type: UInt16 = (args.count > 4 && args[4] == "feature") ? 0x03 : 0x02
        try usb.setReportRaw(0x06, data: header + block, reportType: type)
        print("report6 已发送 arg=\(arg) type=\(type) 总长=\(header.count + block.count)")
    case "macro-block":
        // 调试：一次写入多个 R12 槽，参数形如 0=00,01,03,04,94,04
        guard args.count > 2 else { fail("用法: macro-block <slot=hex,hex...> [...]") }
        var slots = [[UInt8]](repeating: [], count: GMMacroHardware.slotCount)
        for arg in args[2...] {
            let parts = arg.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let slot = Int(parts[0]), slot >= 0, slot < GMMacroHardware.slotCount else {
                fail("槽位参数错误: \(arg)")
            }
            let raw = parts[1].split(separator: ",").compactMap { UInt8($0, radix: 16) }
            guard !raw.isEmpty, raw.count <= GMMacroHardware.slotSize else { fail("槽 \(slot) 字节数错误") }
            slots[slot] = raw
        }
        try proto.writeMacroSlots(slots)
        print("R12 已写入 \(slots.filter { !$0.isEmpty }.count) 个槽")
    case "macro-layout":
        // 实验：按任意字节偏移写 R12，验证官方 1920B 的真实槽布局
        // 用法: macro-layout <offset=hex,hex...> [...]
        guard args.count > 2 else { fail("用法: macro-layout <offset=hex,hex...> [...]") }
        var block = [UInt8](repeating: 0, count: GMMacroHardware.slotCount * GMMacroHardware.slotSize)
        var written = 0
        for arg in args[2...] {
            let parts = arg.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let offset = Int(parts[0]), offset >= 0 else {
                fail("偏移参数错误: \(arg)")
            }
            let raw = parts[1].split(separator: ",").compactMap { UInt8($0, radix: 16) }
            guard !raw.isEmpty, offset + raw.count <= block.count else { fail("偏移/长度越界: \(arg)") }
            block.replaceSubrange(offset..<offset + raw.count, with: raw)
            written += 1
        }
        try proto.writeMacroBlock(block)
        print("R12 已按偏移写入 \(written) 段")
    case "macro-multi":
        // 实验：每 5 个 UI 步骤切一个 30B 槽，验证固件连续非空槽连播
        // 用法: macro-multi <led> <usage1> <usage2> ...
        guard args.count > 3, let led = Int(args[2]) else { fail("用法: macro-multi <led> <usage1> <usage2> ...") }
        let usages = args[3...].compactMap { UInt8($0, radix: 16) }
        guard !usages.isEmpty else { fail("没有有效 usage") }
        var slots: [[UInt8]] = []
        var index = 0
        while index < usages.count {
            let group = usages[index..<min(index + 5, usages.count)]
            var steps: [GMMacroHardware.Step] = []
            for (offset, usage) in group.enumerated() {
                steps.append(.init(usage: usage, isDown: true, delay: offset == 0 ? 0 : 20))
                steps.append(.init(usage: usage, isDown: false, delay: 20))
            }
            guard let stream = GMMacroHardware.encode3B(steps: steps) else {
                fail("第 \(slots.count + 1) 段编码失败")
            }
            slots.append(stream)
            index += 5
        }
        try proto.writeMacroSlots(slots)
        try proto.assignMacro(led: led, macroNumber: 1, loopCount: 1)
        print("已写入 \(slots.count) 个槽并指派 led \(led) 到宏 1（1 次）")
    case "merge-probe":
        // 实验：把一条宏跨过 192B 区边界连续写入，验证固件是否越界读下一区。
        // 用法: merge-probe <led> <起始区0-8> <usage1> <usage2> ...
        guard args.count > 4,
              let led = Int(args[2]),
              let region = Int(args[3]),
              region >= 0, region < GMMacroHardware.macroRegionCount - 1 else {
            fail("用法: merge-probe <led> <起始区0-8> <usage1> <usage2> ...")
        }
        let usages = args[4...].compactMap { UInt8($0, radix: 16) }
        guard !usages.isEmpty else { fail("没有有效 usage") }
        let base = try proto.keymapModel()
        var block = [UInt8](repeating: 0, count: GMMacroHardware.slotCount * GMMacroHardware.slotSize)
        var offset = region * GMMacroHardware.regionSize
        for usage in usages {
            guard offset + 6 <= block.count else { fail("测试宏超出 R12 总长度") }
            // 按下 100ms，松开后 0ms；每个普通步固定两条 3B 事件。
            block.replaceSubrange(offset..<offset + 3, with: [0x0a, 0x00, usage])
            block.replaceSubrange(offset + 3..<offset + 6, with: [0x80, 0x00, usage])
            offset += 6
        }
        guard offset + 3 <= block.count else { fail("结束词越界") }
        block.replaceSubrange(offset..<offset + 3, with: [0x80, 0x00, 0x00])
        let bytes = offset + 3 - region * GMMacroHardware.regionSize
        try proto.writeMacroBlock(block)
        try proto.assignMacros([(led: led, macroNumber: region + 1, loopCount: 1)], baseTable: base)
        print("合并探针已写入区 \(region + 1) 起，共 \(bytes)B / \(usages.count) 步，指派 LED \(led)")
    case "region-probe":
        // 对照实验：在单个 192B 区内写普通短宏，验证按键触发路径本身是否正常。
        // 用法: region-probe <led> <区0-9> <usage1> <usage2> ...
        guard args.count > 4,
              let led = Int(args[2]),
              let region = Int(args[3]),
              region >= 0, region < GMMacroHardware.macroRegionCount else {
            fail("用法: region-probe <led> <区0-9> <usage1> <usage2> ...")
        }
        let usages = args[4...].compactMap { UInt8($0, radix: 16) }
        guard !usages.isEmpty else { fail("没有有效 usage") }
        let base = try proto.keymapModel()
        var block = [UInt8](repeating: 0, count: GMMacroHardware.slotCount * GMMacroHardware.slotSize)
        var offset = region * GMMacroHardware.regionSize
        let regionEnd = offset + GMMacroHardware.regionSize
        for usage in usages {
            guard offset + 6 <= regionEnd - 3 else { fail("对照宏超出单区容量") }
            block.replaceSubrange(offset..<offset + 3, with: [0x0a, 0x00, usage])
            block.replaceSubrange(offset + 3..<offset + 6, with: [0x8a, 0x00, usage])
            offset += 6
        }
        block.replaceSubrange(offset..<offset + 3, with: [0x80, 0x00, 0x00])
        try proto.writeMacroBlock(block)
        try proto.assignMacros([(led: led, macroNumber: region + 1, loopCount: 1)], baseTable: base)
        print("对照宏已写入区 \(region + 1)，\(usages.count) 步，指派 LED \(led)")
    case "macro-clear":
        // 清空 R12，同时用当前 R9 表重写，避免写 R12 后 ESC 等键被重置。
        let base = try proto.keymapModel()
        try proto.writeMacroBlock([UInt8](repeating: 0, count: 1920))
        try proto.assignMacros([], baseTable: base)
        print("R12 已清空，R9 已按当前表恢复")
    case "macro":
        // 调试/自测：按键序列（usage 十六进制）→ 编码器生成按下/松开/结束指令，写槽位 0 并指派给 led
        guard args.count > 3, let led = Int(args[2]) else { fail("用法: macro <led> <usage1> <usage2> ...") }
        let keys = args[3...].compactMap { UInt8($0, radix: 16) }
        guard let stream = GMRemapReport.encode(keys: keys) else { fail("序列超出固件容量（10 条指令）") }
        try proto.writeMacroSlot(0, instructions: stream)
        try proto.assignMacro(led: led, macroNumber: 1)
        print("宏已写入槽位 0 并指派给 led \(led)（\(stream.count / 3) 条指令）")
    default:
        fail("未知命令: \(cmd)")
    }
} catch {
    fail(error.localizedDescription)
}
