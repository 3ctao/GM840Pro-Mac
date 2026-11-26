// SPDX-License-Identifier: MIT
import Foundation

/// GM840 当前固件的宏编码器（3B 事件格式，真机验证）。
///
/// 每条宏按 **192B 区**写入 R12，区起始偏移 = `(宏号-1) × 192`；R9 条目为
/// `02 (宏号-1) 01 循环次数`。区内最多 62 条事件（186B）+ 3B 结束词。
///
/// 每个事件 3 字节（普通键，官方抓包 2026-11-25 确认）：
/// - `b0`：bit7=1 表示松开；低 7 位 = 时长低 7 位。
/// - `b1`：bit0 = 时长第 8 位；普通键其余位为 0。
/// - `b2`：HID 键 usage（a=0x04、b=0x05、z=0x1D）。
///
/// **延时单位是 10ms，b0 低 7 位 + b1 bit0 = 8 位时长，最大 255 格 = 2550ms**。
/// 官方 `macro-A` 200ms 实测 `14 00 04`，`macro-long` 1500ms 实测 `16 01 04`，
/// `macro-gap-long` 1500ms 间隔实测 `96 01 04`。
/// 槽内最多 10 条事件；最后一条是松开事件时，不需要额外的 `80 00 00` 结束词。
/// 循环次数不在 R12 里，而是在 R9 指派条目的 b3（`02 00 宏号 循环次数`）。
/// 独立修饰键按标准 HID 0xE0–0xE7 编码；多步组合键的修饰键嵌套尚未验证，
/// 单步组合键仍走 R9。
public enum GMMacroHardware {
    public static let slotCount = 64
    public static let slotSize = 30
    public static let eventSize = 3
    /// 延时单位：10ms。
    public static let tickMs = 10
    /// b0 低 7 位 + b1 bit0 组成的最大延时格数（8 位时长）。
    public static let maxTicks = 255
    /// 单条事件可表达的最大等待/按住时长（255 格 × 10ms）。
    public static let maxHoldMs = maxTicks * tickMs
    /// 一个槽最多 10 条事件。
    public static let maxEvents = slotSize / eventSize

    /// 10 条宏在 R12 里按 192B 分区（真机确认：R9 b1=N 时从偏移 N×192 开始）。
    public static let macroRegionCount = 10
    public static let regionSize = 192
    /// 区尾留 3B 结束词，保证下一条宏的数据不会被上一条读进去。
    /// 192B 区内最多 62 条事件（186B）+ 3B `80 00 00` = 189B。
    public static let maxRegionEvents = 62
    /// 每条宏最多 31 个“按下/松开”步骤；长等待垫片会额外占事件。
    public static let maxRegionSteps = maxRegionEvents / 2

    /// 一个宏事件。时序语义（真机确认）：
    /// - `isDown == true`：`delay` 是 UI 的“之前等待”，编码时会挪到上一个键的松开事件；
    /// - `isDown == false`：`delay` 是 UI 的“按住”，编码时写入按下事件的 8 位时长。
    public struct Step: Equatable {
        public let usage: UInt8
        public let isDown: Bool
        public let delay: Int

        public init(usage: UInt8, isDown: Bool, delay: Int) {
            self.usage = usage
            self.isDown = isDown
            self.delay = delay
        }
    }

    /// UI 层的一步：主键 + 修饰键 + 等待/按住。
    /// modifiers 是 App 的 macOS 语义：1=Ctrl，2=Opt，4=Shift，8=Cmd；
    /// 宏编码会拒绝修饰键，单步组合键由 App 转成 R9 掩码（1=Ctrl，2=Shift，4=Opt，8=Cmd）。
    public struct ChordStep: Equatable {
        public let usage: UInt8
        public let modifiers: UInt8
        public let delayBefore: Int
        public let hold: Int

        public init(usage: UInt8, modifiers: UInt8, delayBefore: Int, hold: Int) {
            self.usage = usage
            self.modifiers = modifiers
            self.delayBefore = delayBefore
            self.hold = hold
        }
    }

    private static let modifierBits: [UInt8] = [0x01, 0x02, 0x04, 0x08]

    private static func modifierUsage(for bit: UInt8) -> UInt8? {
        switch bit {
        case 0x01: return 0xE0   // 左 Ctrl
        case 0x02: return 0xE3   // 左 Win 位置，Mac 模式下是 Opt
        case 0x04: return 0xE1   // 左 Shift
        case 0x08: return 0xE2   // 左 Alt 位置，Mac 模式下是 Cmd
        default: return nil
        }
    }

    /// 把 ChordStep 展开为宏事件。独立修饰键步骤（modifiers 为空、usage 为 E0–E7）
    /// 会生成一对按下/松开事件；组合键步骤仍会展开成 E0–E7 修饰事件，
    /// 但多步组合键的嵌套时序尚未在真机验证。
    /// 主键按下事件带 `delayBefore`，松开事件带 `hold`；编码器负责把前者挪到上一步的松开事件。
    public static func expand(steps: [ChordStep]) -> [Step] {
        var result: [Step] = []
        var held: UInt8 = 0

        for step in steps {
            let target = step.modifiers
            let release = modifierBits.filter { held & $0 != 0 && target & $0 == 0 }
            let press = modifierBits.filter { held & $0 == 0 && target & $0 != 0 }
            var isFirstEvent = true

            for bit in release {
                guard let usage = modifierUsage(for: bit) else { continue }
                result.append(.init(usage: usage, isDown: false, delay: isFirstEvent ? step.delayBefore : 0))
                isFirstEvent = false
            }
            for bit in press {
                guard let usage = modifierUsage(for: bit) else { continue }
                result.append(.init(usage: usage, isDown: true, delay: isFirstEvent ? step.delayBefore : 0))
                isFirstEvent = false
            }

            result.append(.init(usage: step.usage, isDown: true, delay: isFirstEvent ? step.delayBefore : 0))
            result.append(.init(usage: step.usage, isDown: false, delay: step.hold))
            held = target
        }

        for bit in modifierBits where held & bit != 0 {
            guard let usage = modifierUsage(for: bit) else { continue }
            result.append(.init(usage: usage, isDown: false, delay: 3))
        }
        return result
    }

    /// 把若干宏槽拼成完整 R12 负载（64 槽 × 30B = 1920B）。
    /// 空槽写零；任一非空槽超过 30B 时返回 nil，避免写出半截宏。
    public static func buildBlock(slots: [[UInt8]]) -> [UInt8]? {
        var block = [UInt8](repeating: 0, count: slotCount * slotSize)
        for (index, stream) in slots.prefix(slotCount).enumerated() {
            guard stream.count <= slotSize else { return nil }
            let start = index * slotSize
            block.replaceSubrange(start..<start + stream.count, with: stream)
        }
        return block
    }

    private static func isValidKeyUsage(_ usage: UInt8) -> Bool {
        // 普通键 + 独立修饰键（0xE0–0xE7）。官方 Windows 编辑器能录入 Alt/Win
        // 独立事件，这里先按标准 HID 修饰键 usage 编码；是否回放由真机验证。
        if (0x04...0x65).contains(usage) || (0xE0...0xE7).contains(usage) {
            return true
        }
        // F13–F24：GM840 顶部只有 F1–F12，但宏可以发 F14/F15 触发 macOS 原生亮度快捷键。
        return (0x68...0x73).contains(usage)
    }

    /// 普通键 3B 编码：`[b0, b1, usage]`。
    ///
    /// 官方抓包（2026-11-25）确认的时序语义：
    /// - 按下事件：b0 低 7 位 + b1 bit0 = **按住时长**（10ms 一格，最大 255 格）。
    /// - 松开事件：b0 bit7=1，低 7 位 + b1 bit0 = **松开后的间隔**。
    /// - b1 其余位保持 0。
    ///
    /// 输入 `Step` 由 `expand` 生成：按下事件的 delay 是 UI 的“之前等待”，
    /// 松开事件的 delay 是 UI 的“按住”。编码时按“按下 + 松开”配对：
    /// - 按下写当前步的按住时长；
    /// - 松开写下一步的“之前等待”；
    /// - 超过 2550ms 的间隔才拆成多段，每段最多 255 格；
    /// - 最后一步的松开间隔为 0，不再追加 `80 00 00`。
    /// 官方 Windows 驱动对「纯修饰键」使用的 3B 事件格式（已由 USB 抓包确认）：
    /// `[时长][0xF0 或 0xF1][修饰掩码]`。
    ///
    /// - 按下且时长 ≤1270ms：`b0 = 格数`，`b1 = 0xF0`。
    /// - 按下且时长 >1270ms：`b0 = 格数 & 0x7F`，`b1 = 0xF1`（官方 Alt 1500ms 实测 `16 f1 04`）。
    /// - 松开且间隔 ≤1270ms：`b0 = 0x80 | 格数`，`b1 = 0xF0`。
    /// - 松开且间隔 >1270ms：`b0 = 格数`（128…255，bit7 仍为松开标志），`b1 = 0xF1`。
    /// - `b2`：Ctrl=0x01，Shift=0x02，Alt/Option=0x04，Win/Command=0x08。
    ///
    /// 官方 `000.mcf` 的 10 个事件编码为：
    /// `15 f0 04 b3 f0 04 1a f0 04 ba f1 04 14 f0 01 c6 f0 01 17 f0 02 c9 f1 02 0e f0 01 80 f0 01`。
    /// 纯修饰键宏整体使用这种格式；但官方混合宏会**逐事件混用**：
    /// `macro-ctrl-a` = `01 f0 01 14 00 04 81 f0 01 80 00 04`
    /// （Ctrl 用纯修饰格式，A 用普通键格式），因此两种 3B 格式可以在同一条流里共存。
    private static func isPureModifierUsage(_ usage: UInt8) -> Bool {
        (0xE0...0xE7).contains(usage)
    }

    private static func modifierMask(for usage: UInt8) -> UInt8? {
        switch usage {
        case 0xE0, 0xE4: return 0x01 // Ctrl
        case 0xE1, 0xE5: return 0x02 // Shift
        case 0xE2, 0xE6: return 0x04 // Alt / Option
        case 0xE3, 0xE7: return 0x08 // Win / Command
        default: return nil
        }
    }

    /// 纯修饰键宏：每个按下/松开只写一条 3B，不再把长间隔拆成多个垫片事件。
    /// 返回的流不追加 `80 00 00` 结束词，和官方 30B 负载一致。
    private static func encodePureModifierEvents(steps: [Step], eventLimit: Int) -> [UInt8]? {
        guard !steps.isEmpty else { return nil }

        struct Pair {
            let usage: UInt8
            let delayBefore: Int
            let hold: Int
        }

        var pairs: [Pair] = []
        var pendingDown: Step?
        for step in steps {
            if step.isDown {
                if let previous = pendingDown {
                    pairs.append(.init(usage: previous.usage, delayBefore: previous.delay, hold: 0))
                }
                pendingDown = step
            } else if let down = pendingDown, down.usage == step.usage {
                pairs.append(.init(usage: down.usage, delayBefore: down.delay, hold: step.delay))
                pendingDown = nil
            } else {
                // 孤立松开事件：保留，按 0 间隔处理。
                pairs.append(.init(usage: step.usage, delayBefore: 0, hold: 0))
            }
        }
        if let down = pendingDown {
            pairs.append(.init(usage: down.usage, delayBefore: down.delay, hold: 0))
        }
        guard !pairs.isEmpty else { return nil }
        guard pairs.count * 2 <= eventLimit else { return nil }

        var out: [UInt8] = []
        out.reserveCapacity(pairs.count * 2 * eventSize)

        func ticks(_ ms: Int) -> Int {
            max(0, min(255, ms / tickMs))
        }

        for (index, pair) in pairs.enumerated() {
            guard let mask = modifierMask(for: pair.usage) else { return nil }
            // 按下：按住时长；官方用整数除法，不使用四舍五入。
            // 超过 127 格时用 b1=0xF1 表示时长第 8 位；官方 Alt 1500ms 实测 `16 f1 04`。
            let downTicks = min(255, ticks(pair.hold))
            if downTicks <= 127 {
                out.append(UInt8(downTicks))
                out.append(0xF0)
            } else {
                out.append(UInt8(downTicks & 0x7F))
                out.append(0xF1)
            }
            out.append(mask)

            // 松开：到下一个按下之间的间隔；长间隔用 0xF1 标记 8 位时长。
            let gapMs = index + 1 < pairs.count ? pairs[index + 1].delayBefore : 0
            let gapTicks = ticks(gapMs)
            if gapTicks <= 127 {
                out.append(0x80 | UInt8(gapTicks))
                out.append(0xF0)
            } else {
                out.append(UInt8(gapTicks))
                out.append(0xF1)
            }
            out.append(mask)
        }
        return out
    }

    /// 混合宏编码：保留 `expand` 的事件顺序，按绝对时间计算每个事件到下个事件的间隔。
    /// 修饰键事件写 `[时长][F0/F1][mask]`，普通键写 `[b0][b1][usage]`，两种格式可逐事件共存。
    /// 官方 `Ctrl+A` / `Ctrl+A→Ctrl+B` 抓包证明混合流成立。
    private static func encodeMixedEvents(steps: [Step], eventLimit: Int) -> [UInt8]? {
        guard !steps.isEmpty else { return nil }

        struct TimedEvent {
            let usage: UInt8
            let isDown: Bool
            let timeMs: Double
            let seq: Int
        }

        var pendingDown: [UInt8: Double] = [:]
        var currentMs: Double = 0
        var events: [TimedEvent] = []

        for (seq, step) in steps.enumerated() {
            guard isValidKeyUsage(step.usage) else { return nil }
            let delay = Double(max(0, step.delay))
            if step.isDown {
                let t = currentMs + delay
                pendingDown[step.usage] = t
                events.append(.init(usage: step.usage, isDown: true, timeMs: t, seq: seq))
                currentMs = max(currentMs, t)
            } else if let downAt = pendingDown.removeValue(forKey: step.usage) {
                // 正常按住：按下时刻 + 按住时长。若已经被后续事件超过，按“清理松开”的间隔处理。
                let candidate = downAt + delay
                let t = candidate >= currentMs ? candidate : currentMs + delay
                events.append(.init(usage: step.usage, isDown: false, timeMs: t, seq: seq))
                currentMs = max(currentMs, t)
            } else {
                let t = currentMs + delay
                events.append(.init(usage: step.usage, isDown: false, timeMs: t, seq: seq))
                currentMs = max(currentMs, t)
            }
        }

        events.sort { a, b in
            if a.timeMs == b.timeMs { return a.seq < b.seq }
            return a.timeMs < b.timeMs
        }
        guard events.count <= eventLimit else { return nil }

        var out: [UInt8] = []
        out.reserveCapacity(events.count * eventSize)
        for index in events.indices {
            let event = events[index]
            let nextMs = index + 1 < events.count ? events[index + 1].timeMs : event.timeMs
            let ticks = max(0, min(255, Int(((nextMs - event.timeMs) / Double(tickMs)).rounded())))

            if let mask = modifierMask(for: event.usage) {
                let low = UInt8(ticks & 0x7F)
                if event.isDown {
                    out.append(ticks <= 127 ? UInt8(ticks) : low)
                    out.append(ticks <= 127 ? 0xF0 : 0xF1)
                } else {
                    out.append(ticks <= 127 ? (0x80 | low) : UInt8(ticks))
                    out.append(ticks <= 127 ? 0xF0 : 0xF1)
                }
                out.append(mask)
            } else {
                var b0: UInt8 = event.isDown ? 0x00 : 0x80
                b0 |= low(ticks)
                out.append(b0)
                out.append(UInt8((ticks >> 7) & 0x01))
                out.append(event.usage)
            }
        }
        return out
    }

    private static func low(_ ticks: Int) -> UInt8 { UInt8(ticks & 0x7F) }

    /// 官方事件列表模式：每个 Step 是一条独立的按下/松开事件，`delay` 是该事件之前的等待。
    /// 3B 的时长字段表示“当前事件到下一事件”的间隔，因此用下一条事件的 delay 编码。
    private static func encodeExplicitEvents(steps: [Step], eventLimit: Int) -> [UInt8]? {
        guard !steps.isEmpty, steps.count <= eventLimit else { return nil }
        for step in steps {
            guard isValidKeyUsage(step.usage) else { return nil }
        }

        var out: [UInt8] = []
        out.reserveCapacity(steps.count * eventSize)
        for index in steps.indices {
            let event = steps[index]
            let nextDelay = index + 1 < steps.count ? max(0, steps[index + 1].delay) : 0
            let ticks = min(255, nextDelay / tickMs)

            if let mask = modifierMask(for: event.usage) {
                let low = UInt8(ticks & 0x7F)
                if event.isDown {
                    out.append(ticks <= 127 ? UInt8(ticks) : low)
                    out.append(ticks <= 127 ? 0xF0 : 0xF1)
                } else {
                    out.append(ticks <= 127 ? (0x80 | low) : UInt8(ticks))
                    out.append(ticks <= 127 ? 0xF0 : 0xF1)
                }
                out.append(mask)
            } else {
                var b0: UInt8 = event.isDown ? 0x00 : 0x80
                b0 |= UInt8(ticks & 0x7F)
                out.append(b0)
                out.append(UInt8((ticks >> 7) & 0x01))
                out.append(event.usage)
            }
        }
        return out
    }

    private static func encode3BEvents(steps: [Step], eventLimit: Int,
                                  holdOverheadMs: Double = 0,
                                  gapOverheadMs: Double = 0,
                                  holdTrimByMs: [Int: Int] = [:],
                                  gapTrimByMs: [Int: Int] = [:]) -> [UInt8]? {
        guard !steps.isEmpty else { return nil }
        for step in steps {
            guard isValidKeyUsage(step.usage) else { return nil }
        }

        struct Pair {
            let usage: UInt8
            let delayBefore: Int
            let hold: Int
        }

        // 把按下/松开配成对；宏面板每步只有一个主键，正常情况下严格成对。
        var pairs: [Pair] = []
        var pendingDown: Step?
        for step in steps {
            if step.isDown {
                if let previous = pendingDown {
                    // 未配对的按下：按 0 按住收尾，避免丢键。
                    pairs.append(.init(usage: previous.usage, delayBefore: previous.delay, hold: 0))
                }
                pendingDown = step
            } else if let down = pendingDown, down.usage == step.usage {
                pairs.append(.init(usage: down.usage, delayBefore: down.delay, hold: step.delay))
                pendingDown = nil
            } else {
                // 修饰键清理等孤立松开事件：只作为间隔事件处理。
                pairs.append(.init(usage: step.usage, delayBefore: 0, hold: 0))
            }
        }
        if let down = pendingDown {
            pairs.append(.init(usage: down.usage, delayBefore: down.delay, hold: 0))
        }
        guard !pairs.isEmpty else { return nil }

        var out: [UInt8] = []
        out.reserveCapacity(eventLimit * eventSize)

        func appendEvent(_ usage: UInt8, isDown: Bool, ticks: Int) {
            let clamped = max(0, min(maxTicks, ticks))
            // 官方普通键格式：b0 bit7=松开，b0 低 7 位 = 时长低 7 位；
            // b1 bit0 = 时长的第 8 位；b2 = HID usage。
            var b0: UInt8 = isDown ? 0x00 : 0x80
            b0 |= UInt8(clamped & 0x7F)
            out.append(b0)
            out.append(UInt8((clamped >> 7) & 0x01))
            out.append(usage)
        }

        func appendGap(_ usage: UInt8, milliseconds: Int, trimTicks: Int = 0) -> Bool {
            let target = max(0, milliseconds)
            if gapOverheadMs <= 0 {
                var ticks = max(0, Int((Double(target) / Double(tickMs)).rounded()))
                if ticks == 0 {
                    guard out.count / eventSize + 1 <= eventLimit else { return false }
                    appendEvent(usage, isDown: false, ticks: 0)
                    return true
                }
                while ticks > maxTicks {
                    guard out.count / eventSize + 1 <= eventLimit else { return false }
                    appendEvent(usage, isDown: false, ticks: maxTicks)
                    ticks -= maxTicks
                }
                guard out.count / eventSize + 1 <= eventLimit else { return false }
                appendEvent(usage, isDown: false, ticks: ticks)
                return true
            }

            // 实测每个事件在 macOS HID 层会多出约 20–22ms。
            // 按事件数量反推编码时长，让目标等待扣除这部分固定开销。
            let maxEventSpan = Double(maxTicks) * Double(tickMs) + gapOverheadMs
            let eventCount = max(1, Int(ceil(Double(target) / maxEventSpan)))
            guard out.count / eventSize + eventCount <= eventLimit else { return false }
            let encodedTotal = max(0, Double(target) - Double(eventCount) * gapOverheadMs)
            let baseTicks = max(0, Int((encodedTotal / Double(tickMs)).rounded()))
            let totalTicks = min(eventCount * maxTicks, max(0, baseTicks + trimTicks))
            let base = totalTicks / eventCount
            let remainder = totalTicks % eventCount
            for index in 0..<eventCount {
                appendEvent(usage, isDown: false, ticks: base + (index < remainder ? 1 : 0))
            }
            return true
        }

        // 第一步的“之前等待”：用该键自己的松开事件垫在按下之前（键此时未按下，安全）。
        if pairs[0].delayBefore > 0 {
            guard appendGap(pairs[0].usage, milliseconds: pairs[0].delayBefore,
                            trimTicks: gapTrimByMs[pairs[0].delayBefore] ?? 0) else { return nil }
        }

        for index in pairs.indices {
            let pair = pairs[index]
            let targetHold = min(max(0, pair.hold), maxHoldMs)
            let encodedHold = holdOverheadMs > 0 ? max(0, Double(targetHold) - holdOverheadMs) : Double(targetHold)
            let baseHoldTicks = max(0, Int((encodedHold / Double(tickMs)).rounded()))
            let holdTicks = min(maxTicks, max(0, baseHoldTicks + (holdTrimByMs[pair.hold] ?? 0)))
            guard out.count / eventSize + 1 <= eventLimit else { return nil }
            appendEvent(pair.usage, isDown: true, ticks: holdTicks)

            let gap = index + 1 < pairs.count ? pairs[index + 1].delayBefore : 0
            guard appendGap(pair.usage, milliseconds: gap,
                            trimTicks: gapTrimByMs[gap] ?? 0) else { return nil }
        }

        return out
    }

    /// 单槽编码：事件不能超过 10 条；超过时返回 nil。
    public static func encode3B(steps: [Step]) -> [UInt8]? {
        if !steps.isEmpty, steps.allSatisfy({ isPureModifierUsage($0.usage) }) {
            guard let out = encodePureModifierEvents(steps: steps, eventLimit: maxEvents),
                  out.count <= slotSize else { return nil }
            return out
        }
        if steps.contains(where: { isPureModifierUsage($0.usage) }) {
            guard let out = encodeMixedEvents(steps: steps, eventLimit: maxEvents),
                  out.count <= slotSize else { return nil }
            return out
        }
        guard let out = encode3BEvents(steps: steps, eventLimit: maxEvents),
              out.count <= slotSize else { return nil }
        return out
    }

    /// 单条宏按 192B 区编码。末尾补 `80 00 00`，让播放器在本区结束前停下，
    /// 不会把下一条宏的数据接进来。最多 62 条事件 / 31 个普通步骤。
    /// - Parameter overheadMs: 实测每个事件额外的固定开销；0 表示不补偿。
    public static func encode3BRegion(steps: [Step], holdOverheadMs: Double = 0,
                                     gapOverheadMs: Double = 0,
                                     holdTrimByMs: [Int: Int] = [:],
                                     gapTrimByMs: [Int: Int] = [:],
                                     explicitEvents: Bool = false) -> [UInt8]? {
        if explicitEvents {
            guard let out = encodeExplicitEvents(steps: steps, eventLimit: maxRegionEvents),
                  out.count + eventSize <= regionSize else { return nil }
            // 显式事件流同样必须以 80 00 00 收尾；否则固件会继续读到下一个宏区，
            // 表现为固定次数/按住循环都停不下来。
            return out + [0x80, 0x00, 0x00]
        }
        // 纯修饰键走官方 3B 格式，内容与官方驱动抓包一致。
        if !steps.isEmpty, steps.allSatisfy({ isPureModifierUsage($0.usage) }) {
            guard let out = encodePureModifierEvents(steps: steps, eventLimit: maxRegionEvents) else { return nil }
            guard out.count <= regionSize else { return nil }
            return out
        }
        if steps.contains(where: { isPureModifierUsage($0.usage) }) {
            guard let out = encodeMixedEvents(steps: steps, eventLimit: maxRegionEvents),
                  out.count <= regionSize else { return nil }
            return out
        }
        guard let out = encode3BEvents(steps: steps, eventLimit: maxRegionEvents,
                                       holdOverheadMs: holdOverheadMs,
                                       gapOverheadMs: gapOverheadMs,
                                       holdTrimByMs: holdTrimByMs,
                                       gapTrimByMs: gapTrimByMs) else { return nil }
        guard out.count + eventSize <= regionSize else { return nil }
        return out + [0x80, 0x00, 0x00]
    }

    /// 两区合并后的安全容量：固件跨过 192B 边界后最多读到约 258B。
    /// 84 条事件 =252B，加 `80 00 00` 结束词 =255B；43 步会到 261B，超过上限。
    public static let maxMergedBytes = 258
    public static let maxMergedEvents = 84

    /// 两区合并宏：允许写入 255B（跨过第一个 192B 区边界），末尾仍补结束词。
    public static func encode3BMerged(steps: [Step], holdOverheadMs: Double = 0,
                                     gapOverheadMs: Double = 0,
                                     holdTrimByMs: [Int: Int] = [:],
                                     gapTrimByMs: [Int: Int] = [:],
                                     explicitEvents: Bool = false) -> [UInt8]? {
        if explicitEvents {
            guard let out = encodeExplicitEvents(steps: steps, eventLimit: maxMergedEvents),
                  out.count + eventSize <= maxMergedBytes else { return nil }
            // 合并区同样补结束词，防止播放器越过 258B 安全边界。
            return out + [0x80, 0x00, 0x00]
        }
        if !steps.isEmpty, steps.allSatisfy({ isPureModifierUsage($0.usage) }) {
            guard let out = encodePureModifierEvents(steps: steps, eventLimit: maxMergedEvents) else { return nil }
            guard out.count <= maxMergedBytes else { return nil }
            return out
        }
        if steps.contains(where: { isPureModifierUsage($0.usage) }) {
            guard let out = encodeMixedEvents(steps: steps, eventLimit: maxMergedEvents),
                  out.count <= maxMergedBytes else { return nil }
            return out
        }
        guard let out = encode3BEvents(steps: steps, eventLimit: maxMergedEvents,
                                       holdOverheadMs: holdOverheadMs,
                                       gapOverheadMs: gapOverheadMs,
                                       holdTrimByMs: holdTrimByMs,
                                       gapTrimByMs: gapTrimByMs) else { return nil }
        guard out.count + eventSize <= maxMergedBytes else { return nil }
        return out + [0x80, 0x00, 0x00]
    }

    /// 兼容旧调用点的包装；循环次数已移到 R9，宏槽本身不再携带循环头。
    public static func encode(steps: [Step], loopMode: Int, loopCount: Int) -> [UInt8]? {
        _ = loopMode
        _ = loopCount
        return encode3B(steps: steps)
    }

    /// 把 UI 的“按下 + 延时 + 松开”事件数组转成 3B 硬件事件。
    /// `GMMacroEvent.delay` 表示该事件之前的等待；没有显式 delay 的按键默认按下后 20ms 松开。
    public static func encode(events: [GMMacroEvent], loopMode: Int, loopCount: Int) -> [UInt8]? {
        var steps: [Step] = []
        var pendingDelay = 0
        var lastDown: (usage: UInt8, at: Int)?

        for event in events {
            switch event.kind {
            case .delay(let ms):
                pendingDelay += max(0, ms)
            case .keyDown(let raw):
                guard let usage = UInt8(exactly: raw) else { return nil }
                steps.append(Step(usage: usage, isDown: true, delay: pendingDelay))
                pendingDelay = 0
                lastDown = (usage, steps.count - 1)
            case .keyUp(let raw):
                guard let usage = UInt8(exactly: raw) else { return nil }
                // 松开事件前的显式 delay 优先；没写 delay 时默认按下后 20ms 松开。
                let delay = pendingDelay > 0 ? pendingDelay : 20
                steps.append(Step(usage: usage, isDown: false, delay: delay))
                pendingDelay = 0
                if lastDown?.usage == usage { lastDown = nil }
            }
        }
        // 若最后一个键没有松开，补一个 20ms 后的松开，避免宏结束时仍按住。
        if let last = lastDown {
            steps.append(Step(usage: last.usage, isDown: false, delay: 20))
        }
        return encode(steps: steps, loopMode: loopMode, loopCount: loopCount)
    }
}
