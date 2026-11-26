// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

@MainActor
extension KeyboardModel {
    // MARK: - 宏录制

    /// 宏修饰键（macOS 语义）。编码时映射到键盘的物理键位：
    /// Cmd/⌘ 在 Mac 模式下是左 Alt 位置，Opt/⌥ 是左 Win 位置。
    struct MacroModifiers: OptionSet, Hashable, Codable {
        let rawValue: UInt8

        init(rawValue: UInt8) { self.rawValue = rawValue }

        static let control = MacroModifiers(rawValue: 1 << 0)
        static let option  = MacroModifiers(rawValue: 1 << 1)
        static let shift   = MacroModifiers(rawValue: 1 << 2)
        static let command = MacroModifiers(rawValue: 1 << 3)

        static let ordered: [MacroModifiers] = [.control, .option, .shift, .command]

        init(eventFlags: NSEvent.ModifierFlags) {
            var raw: UInt8 = 0
            if eventFlags.contains(.control) { raw |= Self.control.rawValue }
            if eventFlags.contains(.option)  { raw |= Self.option.rawValue }
            if eventFlags.contains(.shift)   { raw |= Self.shift.rawValue }
            if eventFlags.contains(.command) { raw |= Self.command.rawValue }
            self.init(rawValue: raw)
        }

        var symbols: String {
            var s = ""
            if contains(.control) { s += "⌃" }
            if contains(.option)  { s += "⌥" }
            if contains(.shift)   { s += "⇧" }
            if contains(.command) { s += "⌘" }
            return s
        }

        var names: String {
            var parts: [String] = []
            if contains(.control) { parts.append("Ctrl") }
            if contains(.option)  { parts.append("Opt") }
            if contains(.shift)   { parts.append("Shift") }
            if contains(.command) { parts.append("Cmd") }
            return parts.joined(separator: "+")
        }

        /// 转成 R9 组合键的硬件修饰掩码：1=Ctrl，2=Shift，4=Opt，8=Cmd。
        var hardwareMask: UInt8 {
            var mask: UInt8 = 0
            if contains(.control) { mask |= 0x01 }
            if contains(.shift)   { mask |= 0x02 }
            if contains(.option)  { mask |= 0x04 }
            if contains(.command) { mask |= 0x08 }
            return mask
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.singleValueContainer()
            self.init(rawValue: try container.decode(UInt8.self))
        }

        func encode(to encoder: Encoder) throws {
            var container = encoder.singleValueContainer()
            try container.encode(rawValue)
        }
    }

    /// 录制草稿的一步：按下哪个键、同时按住哪些修饰键，之前等待多久、按住多久。
    struct MacroStep: Identifiable, Equatable, Codable {
        let id: UUID
        var usage: UInt8
        var modifiers: MacroModifiers
        var delayBefore: Int
        var hold: Int
        /// nil 表示旧版“组合步骤”（按下/松开由编码器自动配对）；
        /// true/false 表示官方事件列表中的单条按下/松开事件。
        var isDown: Bool?

        init(id: UUID = UUID(),
             usage: UInt8,
             modifiers: MacroModifiers = [],
             delayBefore: Int = 0,
             hold: Int = 20,
             isDown: Bool? = nil) {
            self.id = id
            self.usage = usage
            self.modifiers = modifiers
            self.delayBefore = delayBefore
            self.hold = hold
            self.isDown = isDown
        }

        private enum CodingKeys: String, CodingKey {
            case id, usage, modifiers, delayBefore, hold, isDown
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
            usage = try c.decode(UInt8.self, forKey: .usage)
            modifiers = try c.decodeIfPresent(MacroModifiers.self, forKey: .modifiers) ?? []
            delayBefore = try c.decodeIfPresent(Int.self, forKey: .delayBefore) ?? 0
            hold = try c.decodeIfPresent(Int.self, forKey: .hold) ?? 20
            isDown = try c.decodeIfPresent(Bool.self, forKey: .isDown)
        }
    }

    /// 一个宏槽的完整草稿。GM840 支持宏 1–10（R12 槽 0–9）。
    struct MacroDraft: Codable, Equatable {
        var steps: [MacroStep] = []
        var loopMode: Int = 0       // 0=指定次数；1=按住循环，松开停止；编码时 b3=0
        var loopCount: Int = 1
        /// 最近一次真正写入键盘时的摘要；修改草稿后会清空。
        var writtenSummary: [String] = []
        /// 最近一次真正写入键盘的 3B 字节；用于重写 R12 时保留其他槽。
        var writtenBytes: [UInt8] = []

        init() {}

        private enum CodingKeys: String, CodingKey {
            case steps, loopMode, loopCount, writtenSummary, writtenBytes
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            steps = try c.decodeIfPresent([MacroStep].self, forKey: .steps) ?? []
            loopMode = try c.decodeIfPresent(Int.self, forKey: .loopMode) ?? 0
            loopCount = try c.decodeIfPresent(Int.self, forKey: .loopCount) ?? 1
            writtenSummary = try c.decodeIfPresent([String].self, forKey: .writtenSummary) ?? []
            writtenBytes = try c.decodeIfPresent([UInt8].self, forKey: .writtenBytes) ?? []
        }
    }

    static let macroSlotCount = 10
    static let macroMergedMaxSteps = 42
    /// 真机实测：按住事件约多 18ms，间隔事件约多 25ms；分开补偿。
    static let macroHoldOverheadMs: Double = 18
    static let macroGapOverheadMs: Double = 25
    /// 逐档微调：在 18/25ms 基础上，对已实测的目标值加减 1 个 10ms tick。
    static let macroHoldTrimByMs: [Int: Int] = [500: -1, 112: 1, 101: 1]
    static let macroGapTrimByMs: [Int: Int] = [1305: -1, 228: 1, 1445: 1]
    static let macroDraftsKey = "gm840.macro.drafts.v1"
    static let macroSlotKey = "gm840.macro.slot"
    static let macroMergedHeadsKey = "gm840.macro.mergedHeads"
    static let legacyMacroMergedHeadKey = "gm840.macro.mergedHead"


    // MARK: - 宏草稿状态
    var currentMacroDraft: MacroDraft? {
        guard macroDrafts.indices.contains(macroSlot) else { return nil }
        return macroDrafts[macroSlot]
    }

    var macroSteps: [MacroStep] {
        get {
            if isRecordingMacro, let buffer = macroSession.buffer { return buffer }
            return currentMacroDraft?.steps ?? []
        }
        set {
            guard !isRecordingMacro else {
                macroSession.buffer = newValue
                macroSession.publish(force: true)
                return
            }
            guard macroDrafts.indices.contains(macroSlot) else { return }
            macroDrafts[macroSlot].steps = newValue
            macroDrafts[macroSlot].writtenSummary = []
            saveMacroDrafts()
        }
    }

    var currentMacroIsMergedHead: Bool {
        isMergedHead(macroSlot)
    }

    /// 某个槽是否是合并对的头部。
    func isMergedHead(_ slot: Int) -> Bool {
        macroMergedHeads.contains(slot)
    }

    /// 某个槽是否是合并对的尾部（属于前一个头槽的跨区空间）。
    func isMergedTail(_ slot: Int) -> Bool {
        slot > 0 && macroMergedHeads.contains(slot - 1)
    }

    /// 如果这个槽是尾部，返回它的头槽；独立槽或头槽返回 nil。
    func mergedHead(for slot: Int) -> Int? {
        isMergedTail(slot) ? slot - 1 : nil
    }

    var currentMacroMaxSteps: Int {
        currentMacroIsMergedHead ? Self.macroMergedMaxSteps : GMMacroHardware.maxRegionSteps
    }

    var currentMacroMaxEvents: Int {
        currentMacroIsMergedHead ? GMMacroHardware.maxMergedEvents : GMMacroHardware.maxRegionEvents
    }

    var macroLoopCount: Int {
        get { currentMacroDraft?.loopCount ?? 1 }
        set {
            guard macroDrafts.indices.contains(macroSlot) else { return }
            macroDrafts[macroSlot].loopCount = max(1, min(255, newValue))
            macroDrafts[macroSlot].writtenSummary = []
            saveMacroDrafts()
        }
    }

    /// 0=指定循环次数；1=按住宏键持续循环，松开停止。
    var macroLoopMode: Int {
        get { currentMacroDraft?.loopMode ?? 0 }
        set {
            guard macroDrafts.indices.contains(macroSlot) else { return }
            macroDrafts[macroSlot].loopMode = max(0, min(1, newValue))
            macroDrafts[macroSlot].writtenSummary = []
            saveMacroDrafts()
        }
    }

    var macroWrittenSummary: [String] {
        currentMacroDraft?.writtenSummary ?? []
    }

    func macroStepName(_ step: MacroStep) -> String {
        // 独立修饰键按“Mac 语义 + 物理键位”显示，避免把 Command 看成 Alt。
        // E2 是物理左 Alt；键盘在 Mac 模式下它输出 Command。
        let base: String
        if let name = macroModifierStepName(step.usage) {
            base = name
        } else {
            base = step.modifiers.symbols + GMKeyUsages.name(of: step.usage)
        }
        if let isDown = step.isDown {
            return base + (isDown ? " ↓" : " ↑")
        }
        return base
    }

    var macroUsesEventRows: Bool {
        !macroSteps.isEmpty && macroSteps.allSatisfy { $0.isDown != nil }
    }

    /// 录制直接产生事件行，界面不再做“组合步骤预览”，避免提前画出松开事件。
    var macroDisplaySteps: [MacroStep] {
        macroSteps
    }

    var macroDisplayUsesEventRows: Bool {
        macroUsesEventRows
    }

    var macroCanSplitIntoEvents: Bool {
        !macroSteps.isEmpty && macroSteps.contains { $0.isDown == nil }
    }

    private func macroModifierStepName(_ usage: UInt8) -> String? {
        // 宏列表按 macOS 语义显示，不再混入物理键位名（左Alt/左Win）。
        // 右侧修饰键才加“右”前缀，左侧保持裸名字。
        switch usage {
        case 0xE0: return "Control"
        case 0xE4: return "右Control"
        case 0xE1: return "Shift"
        case 0xE5: return "右Shift"
        case 0xE2: return "Command"
        case 0xE6: return "右Command"
        case 0xE3: return "Option"
        case 0xE7: return "右Option"
        default: return nil
        }
    }

    /// 当前草稿按 3B 格式编码后的字节数；编码失败返回 nil。
    var macroEncodedBytes: Int? {
        guard let draft = currentMacroDraft, !draft.steps.isEmpty else { return nil }
        return encodeMacroDraft(draft, at: macroSlot)?.count
    }

    // MARK: - 编码
    func encodeMacroDraft(_ draft: MacroDraft, at slot: Int, merged: Bool? = nil) -> [UInt8]? {
        let isMerged = merged ?? isMergedHead(slot)
        let steps = hardwareSteps(for: draft)
        let explicitEvents = draft.steps.allSatisfy { $0.isDown != nil }
        if isMerged {
            return GMMacroHardware.encode3BMerged(
                steps: steps,
                holdOverheadMs: Self.macroHoldOverheadMs,
                gapOverheadMs: Self.macroGapOverheadMs,
                holdTrimByMs: Self.macroHoldTrimByMs,
                gapTrimByMs: Self.macroGapTrimByMs,
                explicitEvents: explicitEvents
            )
        }
        return GMMacroHardware.encode3BRegion(
            steps: steps,
            holdOverheadMs: Self.macroHoldOverheadMs,
            gapOverheadMs: Self.macroGapOverheadMs,
            holdTrimByMs: Self.macroHoldTrimByMs,
            gapTrimByMs: Self.macroGapTrimByMs,
            explicitEvents: explicitEvents
        )
    }

    /// 用给定的草稿与分区生成完整 R12 块，不依赖当前 UI 的 macroSlot。
    /// 加载配置时先算出块，再在后台写键盘，避免中途改动界面状态。
    func macroBlock(for drafts: [MacroDraft], mergedHeads: [Int]) -> [UInt8]? {
        var streams: [Int: [UInt8]] = [:]
        for index in 0..<min(Self.macroSlotCount, drafts.count) {
            // 合并对的尾部属于头槽的跨区空间，不能单独写。
            if mergedHeads.contains(index - 1) { continue }
            let draft = drafts[index]
            guard !draft.steps.isEmpty || !draft.writtenBytes.isEmpty else { continue }
            if let stream = encodeMacroDraft(draft, at: index, merged: mergedHeads.contains(index)) {
                streams[index] = stream
            } else if !draft.writtenBytes.isEmpty {
                streams[index] = draft.writtenBytes
            } else {
                return nil
            }
        }
        return buildMacroBlock(streams: streams)
    }

    func buildMacroBlock(streams: [Int: [UInt8]]) -> [UInt8]? {
        var block = [UInt8](repeating: 0, count: GMMacroHardware.macroRegionCount * GMMacroHardware.regionSize)
        for (slot, stream) in streams {
            guard slot >= 0, slot < Self.macroSlotCount else { return nil }
            let start = slot * GMMacroHardware.regionSize
            guard start + stream.count <= block.count else { return nil }
            block.replaceSubrange(start..<start + stream.count, with: stream)
        }
        return block
    }

    /// 当前草稿是否含旧版组合步骤的修饰键。单步组合键走 R9；
    /// 多步组合/混合宏按官方事件流写 R12。
    var currentMacroIsSingleCombo: Bool {
        macroSteps.count == 1 && macroSteps[0].modifiers.rawValue != 0
    }

    var currentMacroHasModifiers: Bool {
        macroSteps.contains { $0.modifiers.rawValue != 0 }
    }

    /// 把“步骤”展开成官方事件流。相邻步骤共用修饰键时不会反复松开/按下。
    func hardwareSteps(for draft: MacroDraft) -> [GMMacroHardware.Step] {
        if draft.steps.allSatisfy({ $0.isDown != nil }) {
            return draft.steps.map {
                GMMacroHardware.Step(usage: $0.usage, isDown: $0.isDown!, delay: $0.delayBefore)
            }
        }
        return GMMacroHardware.expand(steps: draft.steps.map {
            GMMacroHardware.ChordStep(
                usage: $0.usage,
                modifiers: $0.modifiers.rawValue,
                delayBefore: $0.delayBefore,
                hold: $0.hold
            )
        })
    }

    /// 把任意输入整理成合法的互不重叠相邻对：头部必须在 0–8，且不能与已有对重叠。
    static func normalizeMergedHeads(_ heads: [Int]) -> [Int] {
        var result: [Int] = []
        for head in heads.sorted() {
            guard (0..<(macroSlotCount - 1)).contains(head) else { continue }
            guard !result.contains(where: { $0 == head || $0 + 1 == head || $0 == head + 1 }) else { continue }
            result.append(head)
        }
        return result
    }

    static func loadMacroMergedHeads() -> [Int] {
        // 新格式：数组，可同时保存多对。
        if let stored = UserDefaults.standard.array(forKey: macroMergedHeadsKey) {
            let values = stored.compactMap { item -> Int? in
                if let number = item as? NSNumber { return number.intValue }
                if let value = item as? Int { return value }
                if let text = item as? String { return Int(text) }
                return nil
            }
            return normalizeMergedHeads(values)
        }
        // 兼容旧版单个 mergedHead。
        let legacy = UserDefaults.standard.object(forKey: legacyMacroMergedHeadKey) as? Int ?? -1
        return normalizeMergedHeads(legacy >= 0 ? [legacy] : [])
    }

    static func loadMacroDrafts() -> [MacroDraft] {
        var drafts: [MacroDraft]
        if let data = UserDefaults.standard.data(forKey: macroDraftsKey),
           let decoded = try? JSONDecoder().decode([MacroDraft].self, from: data) {
            drafts = decoded
        } else {
            drafts = []
        }
        if drafts.count < macroSlotCount {
            drafts.append(contentsOf: Array(repeating: MacroDraft(), count: macroSlotCount - drafts.count))
        }
        // 兼容旧摘要：旧版把用户填的 500ms 原样写进摘要，但实际编码只有 310ms。
        for index in drafts.indices {
            guard !drafts[index].writtenSummary.isEmpty else { continue }
            for stepIndex in drafts[index].steps.indices {
                let step = drafts[index].steps[stepIndex]
                guard step.hold > GMMacroHardware.maxHoldMs,
                      drafts[index].writtenSummary.indices.contains(stepIndex) else { continue }
                let old = "/\(step.hold)ms"
                let replacement = "/\(GMMacroHardware.maxHoldMs)ms（原填 \(step.hold)ms）"
                drafts[index].writtenSummary[stepIndex] = drafts[index].writtenSummary[stepIndex]
                    .replacingOccurrences(of: old, with: replacement)
            }
        }
        return Array(drafts.prefix(macroSlotCount))
    }

    func saveMacroDrafts() {
        guard let data = try? JSONEncoder().encode(macroDrafts) else { return }
        // 录制过程中不再每按一个键写盘；停止录制、编辑步骤和切换槽位时各保存一次。
        UserDefaults.standard.set(data, forKey: Self.macroDraftsKey)
    }

    /// 录制结束时一次性把缓冲区合并进草稿并落盘。
    private func commitMacroRecording(_ steps: [MacroStep]) {
        guard macroDrafts.indices.contains(macroSlot) else { return }
        macroDrafts[macroSlot].steps = steps
        macroDrafts[macroSlot].writtenSummary = []
        saveMacroDrafts()
    }

    /// 旧宏默认迁移成官方事件行；找不到 UI 上的“拆分”按钮也不需要手动操作。
    /// 超出当前宏 31/42 行的事件会被截断，但原草稿会先备份，避免静默丢数据。
    func normalizeMacroDraftsToEventRows() {
        var changed = false
        for index in macroDrafts.indices {
            let draft = macroDrafts[index]
            guard !draft.steps.isEmpty else { continue }
            let needsExpand = draft.steps.contains(where: { $0.isDown == nil })
            let events: [GMMacroHardware.Step]
            if needsExpand {
                events = GMMacroHardware.expand(steps: draft.steps.map {
                    GMMacroHardware.ChordStep(
                        usage: $0.usage,
                        modifiers: $0.modifiers.rawValue,
                        delayBefore: $0.delayBefore,
                        hold: $0.hold
                    )
                })
            } else {
                events = draft.steps.map {
                    GMMacroHardware.Step(usage: $0.usage, isDown: $0.isDown ?? false, delay: $0.delayBefore)
                }
            }
            let limit = isMergedHead(index) ? Self.macroMergedMaxSteps : GMMacroHardware.maxRegionSteps
            let safeEvents = Self.safeEventPrefix(events, limit: limit)
            guard needsExpand || safeEvents.count != events.count else { continue }
            if safeEvents.count < events.count {
                Self.backupMacroDraftsBeforeEventMigrationIfNeeded()
            }
            var next = draft
            next.steps = safeEvents.map { event in
                MacroStep(usage: event.usage, delayBefore: event.delay, hold: 0, isDown: event.isDown)
            }
            next.writtenSummary = []
            macroDrafts[index] = next
            changed = true
        }
        if changed { saveMacroDrafts() }
    }

    /// 截断事件时不要停在“只按下、没松开”的中间状态。
    /// 返回不超过 limit、并且所有按下的键/修饰键都已松开的最后一个前缀。
    private static func safeEventPrefix(_ events: [GMMacroHardware.Step],
                                        limit: Int) -> [GMMacroHardware.Step] {
        let capped = Array(events.prefix(limit))
        var held = Set<UInt8>()
        var lastReleasedIndex = 0
        for (index, event) in capped.enumerated() {
            if event.isDown {
                held.insert(event.usage)
            } else {
                held.remove(event.usage)
            }
            if held.isEmpty { lastReleasedIndex = index + 1 }
        }
        if lastReleasedIndex > 0 {
            return Array(capped.prefix(lastReleasedIndex))
        }
        return capped
    }

    /// 迁移前保留原始组合草稿，避免事件上限截断后无法回溯。
    private static func backupMacroDraftsBeforeEventMigrationIfNeeded() {
        let key = "gm840.macro.drafts.preEventBackup.v1"
        if UserDefaults.standard.data(forKey: key) != nil { return }
        guard let data = UserDefaults.standard.data(forKey: macroDraftsKey) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    // MARK: - 录制流程
    func startMacroRecording() {
        guard !isRecordingMacro else { return }
        macroSession.begin()
        isRecordingMacro = true
        macroLastEventTime = 0
        macroActiveKeys.removeAll()
        macroActiveModifiers.removeAll()
        macroPreviousModifierFlags = NSEvent.modifierFlags.intersection([.control, .shift, .option, .command])
        startMacroModifierPolling()
        statusText = "宏 \(macroSlot + 1)\(currentMacroIsMergedHead ? "（合并）" : "") 录制中：请直接在键盘上敲按键，事件会按按下/松开实时显示"
        macroMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .flagsChanged]) { [weak self] event in
            self?.handleMacroEvent(event)
            return nil  // 吞掉事件，避免录进 App 的输入框
        }
    }

    func stopMacroRecording(limitReached: Bool = false) {
        guard isRecordingMacro else { return }
        if let m = macroMonitor { NSEvent.removeMonitor(m) }
        macroMonitor = nil
        macroModifierTimer?.cancel()
        macroModifierTimer = nil
        finalizeExplicitRecording()
        let stepCount = macroSteps.count
        let recordedSteps = macroSession.finish()
        commitMacroRecording(recordedSteps)
        isRecordingMacro = false
        if limitReached {
            statusText = "宏已到上限：\(stepCount) 个事件，录制自动停止"
        } else if stepCount == 0 {
            statusText = "宏录制已取消（没有按键事件）"
        } else {
            statusText = "录制完成：宏 \(macroSlot + 1)，\(stepCount) 个事件，选一个键写入"
        }
    }

    /// 录制直接写官方事件行：修饰键按下/松开、普通键按下/松开都按真实时间落行。
    /// 不再从组合步骤倒推，所以不会在 Command 还没松开时先凭空出现 Command ↑。
    func handleMacroEvent(_ e: NSEvent) {
        guard isRecordingMacro else { return }
        guard let usage = Self.hidUsage(macKeyCode: Int(e.keyCode)) else { return }
        guard usage > 0, usage <= 0xFF else { return }
        let usage8 = UInt8(usage)

        switch e.type {
        case .flagsChanged:
            handleMacroModifierEvent(e, usage: usage8)
        case .keyDown:
            guard !e.isARepeat else { return }
            guard ensureModifierEvents(flags: e.modifierFlags, at: e.timestamp) else {
                stopMacroRecording(limitReached: true)
                return
            }
            macroActiveKeys.insert(UInt16(usage8))
            guard appendExplicitEvent(usage: usage8, isDown: true, at: e.timestamp) else {
                stopMacroRecording(limitReached: true)
                return
            }
            if macroSteps.count >= currentMacroMaxSteps {
                stopMacroRecording(limitReached: true)
            }
        case .keyUp:
            guard macroActiveKeys.contains(UInt16(usage8)) else { return }
            macroActiveKeys.remove(UInt16(usage8))
            guard appendExplicitEvent(usage: usage8, isDown: false, at: e.timestamp) else {
                stopMacroRecording(limitReached: true)
                return
            }
            if macroSteps.count >= currentMacroMaxSteps {
                stopMacroRecording(limitReached: true)
            }
        default:
            break
        }
    }

    /// 事件延迟 = 距上一条事件的时间；第一行没有前序，固定为 0。
    @discardableResult
    private func appendExplicitEvent(usage: UInt8, isDown: Bool,
                                     at timestamp: TimeInterval) -> Bool {
        guard macroSteps.count < currentMacroMaxSteps else { return false }
        let delay = macroLastEventTime > 0
            ? max(0, Int((timestamp - macroLastEventTime) * 1000))
            : 0
        let step = MacroStep(
            usage: usage,
            delayBefore: delay,
            hold: 0,
            isDown: isDown
        )
        if isRecordingMacro {
            macroSession.append(step)
        } else {
            macroSteps.append(step)
        }
        macroLastEventTime = timestamp
        return true
    }

    /// 普通键按下时，把当前按住的修饰键补成真实的按下事件。
    /// 这样即使修饰键的 flagsChanged 没投递，组合键也会先有 Command ↓。
    @discardableResult
    private func ensureModifierEvents(flags: NSEvent.ModifierFlags,
                                      at timestamp: TimeInterval) -> Bool {
        let current = flags.intersection([.control, .shift, .option, .command])
        let tracked: [(NSEvent.ModifierFlags, UInt8)] = [
            (.control, 0xE0), (.shift, 0xE1), (.command, 0xE2), (.option, 0xE3)
        ]
        for (flag, usage) in tracked where current.contains(flag) {
            guard macroActiveModifiers[flag.rawValue] == nil else { continue }
            guard appendExplicitEvent(usage: usage, isDown: true, at: timestamp) else {
                return false
            }
            macroActiveModifiers[flag.rawValue] = (usage, timestamp)
        }
        return true
    }

    private func handleMacroModifierEvent(_ e: NSEvent, usage: UInt8) {
        let current = e.modifierFlags.intersection([.control, .shift, .option, .command])
        if let flag = modifierFlag(for: usage) {
            let key = flag.rawValue
            if current.contains(flag) {
                if macroActiveModifiers[key] == nil {
                    if appendExplicitEvent(usage: usage, isDown: true, at: e.timestamp) {
                        macroActiveModifiers[key] = (usage, e.timestamp)
                    } else {
                        stopMacroRecording(limitReached: true)
                        return
                    }
                }
            } else if let active = macroActiveModifiers[key] {
                macroActiveModifiers.removeValue(forKey: key)
                if !appendExplicitEvent(usage: active.usage, isDown: false, at: e.timestamp) {
                    stopMacroRecording(limitReached: true)
                    return
                }
            }
        }
        macroPreviousModifierFlags = current
        if macroSteps.count >= currentMacroMaxSteps {
            stopMacroRecording(limitReached: true)
        }
    }

    /// 停止录制时如果用户还按着键，补一个收尾松开事件，保证宏不以悬空按下结束。
    private func finalizeExplicitRecording() {
        let now = ProcessInfo.processInfo.systemUptime
        for usage in macroActiveKeys where macroSteps.count < currentMacroMaxSteps {
            appendExplicitEvent(usage: UInt8(usage), isDown: false, at: now)
        }
        macroActiveKeys.removeAll()
        for (_, active) in macroActiveModifiers where macroSteps.count < currentMacroMaxSteps {
            appendExplicitEvent(usage: active.usage, isDown: false, at: now)
        }
        macroActiveModifiers.removeAll()
    }

    private func startMacroModifierPolling() {
        macroModifierTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .milliseconds(20), leeway: .milliseconds(5))
        timer.setEventHandler { [weak self] in
            // 计时器本身就在 main queue，直接调用即可。
            self?.pollMacroModifierFlags()
        }
        timer.resume()
        macroModifierTimer = timer
    }

    /// 兜底：部分输入路径只更新全局 modifierFlags，不投递 flagsChanged。
    /// 轮询只能分辨左右合并后的修饰键状态，因此统一按左侧 usage 记录。
    private func pollMacroModifierFlags() {
        guard isRecordingMacro else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let current = NSEvent.modifierFlags.intersection([.control, .shift, .option, .command])
        let tracked: [(NSEvent.ModifierFlags, UInt8)] = [
            (.control, 0xE0), (.shift, 0xE1), (.command, 0xE2), (.option, 0xE3)
        ]

        for (flag, usage) in tracked {
            let wasDown = macroPreviousModifierFlags.contains(flag)
            let isDown = current.contains(flag)
            let key = flag.rawValue
            if isDown && !wasDown && macroActiveModifiers[key] == nil {
                if appendExplicitEvent(usage: usage, isDown: true, at: now) {
                    macroActiveModifiers[key] = (usage, now)
                } else {
                    stopMacroRecording(limitReached: true)
                    return
                }
            } else if !isDown && wasDown, let active = macroActiveModifiers[key] {
                macroActiveModifiers.removeValue(forKey: key)
                if !appendExplicitEvent(usage: active.usage, isDown: false, at: now) {
                    stopMacroRecording(limitReached: true)
                    return
                }
            }
        }
        macroPreviousModifierFlags = current
        if macroSteps.count >= currentMacroMaxSteps {
            stopMacroRecording(limitReached: true)
        }
    }

    private func modifierFlag(for usage: UInt8) -> NSEvent.ModifierFlags? {
        switch usage {
        case 0xE0, 0xE4: return .control
        case 0xE1, 0xE5: return .shift
        case 0xE2, 0xE6: return .command
        case 0xE3, 0xE7: return .option
        default: return nil
        }
    }

    /// 估算加入下一步后，是否仍能压进当前宏区，并且事件行不超过 UI 的 31/42 行。
    /// 组合键会展开成多个事件，必须按展开后的事件数判断，不能按“按了几次键”判断。
    func macroStepFits(_ step: MacroStep) -> Bool {
        var draft = MacroDraft()
        draft.steps = macroSteps + [step]
        guard !draft.steps.isEmpty else { return false }
        let events = hardwareSteps(for: draft)
        guard events.count <= currentMacroMaxSteps else { return false }
        return encodeMacroDraft(draft, at: macroSlot) != nil
    }

    /// 主界面宏槽选择器用：合并槽作为一个整体，不再单独显示尾槽。
    // MARK: - 槽位分区
    var macroSlotGroups: [[Int]] {
        var result: [[Int]] = []
        var index = 0
        while index < Self.macroSlotCount {
            if isMergedHead(index), index + 1 < Self.macroSlotCount {
                result.append([index, index + 1])
                index += 2
            } else {
                result.append([index])
                index += 1
            }
        }
        return result
    }

    func macroPartitionSummary(for heads: [Int]) -> String {
        let normalized = Self.normalizeMergedHeads(heads)
        guard !normalized.isEmpty else {
            return "10 个独立宏槽，每条最多 \(GMMacroHardware.maxRegionSteps) 步"
        }
        let pairs = normalized
            .map { "宏 \($0 + 1) 与宏 \($0 + 2)" }
            .joined(separator: "、")
        let independentCount = Self.macroSlotCount - normalized.count * 2
        return "\(Self.macroSlotCount - normalized.count) 个分区：\(pairs) 合并（\(Self.macroMergedMaxSteps) 步），其余 \(independentCount) 个独立（\(GMMacroHardware.maxRegionSteps) 步）"
    }

    var macroPartitionSummary: String {
        macroPartitionSummary(for: macroMergedHeads)
    }

    func macroHasModifiers(slot: Int) -> Bool {
        guard macroDrafts.indices.contains(slot) else { return false }
        return macroDrafts[slot].steps.contains { $0.modifiers.rawValue != 0 }
    }

    /// 两个相邻独立空槽可以合并；头部保持自己的宏，尾部必须是空槽且未被指派。
    func canMergeMacroSlots(head: Int) -> Bool {
        canMergeMacroSlots(head: head, in: macroMergedHeads)
    }

    /// 预览用：按给定分区数组判断某一对能否合并，不改动真实分区。
    func canMergeMacroSlots(head: Int, in heads: [Int]) -> Bool {
        let heads = Self.normalizeMergedHeads(heads)
        guard !isRecordingMacro,
              (0..<(Self.macroSlotCount - 1)).contains(head),
              !heads.contains(head),
              !(head > 0 && heads.contains(head - 1)),
              !heads.contains(head + 1) else { return false }
        guard macroDrafts.indices.contains(head + 1),
              macroDrafts[head + 1].steps.isEmpty,
              !macroIsAssigned(slot: head + 1),
              !macroHasModifiers(slot: head) else { return false }
        return true
    }

    /// 当前合并宏如果直接拆，是否必须先清空草稿。
    func macroSplitNeedsClear(head: Int) -> Bool {
        guard isMergedHead(head), macroDrafts.indices.contains(head) else { return false }
        let draft = macroDrafts[head]
        if draft.steps.isEmpty { return false }
        if macroHasModifiers(slot: head) { return true }
        if draft.steps.count > GMMacroHardware.maxRegionSteps { return true }
        return GMMacroHardware.encode3BRegion(
            steps: hardwareSteps(for: draft),
            holdOverheadMs: Self.macroHoldOverheadMs,
            gapOverheadMs: Self.macroGapOverheadMs,
            holdTrimByMs: Self.macroHoldTrimByMs,
            gapTrimByMs: Self.macroGapTrimByMs
        ) == nil
    }

    var macroSplitClearHeads: [Int] {
        macroMergedHeads.filter { macroSplitNeedsClear(head: $0) }
    }

    /// 预览窗口点「保存」后才真正应用分区；拆分超限宏时在这里统一清空。
    func applyMacroPartition(_ proposedHeads: [Int]) {
        guard !isRecordingMacro else {
            statusText = "录制中不能调整宏槽分区"
            return
        }
        let newHeads = Self.normalizeMergedHeads(proposedHeads)
        guard newHeads != macroMergedHeads else {
            statusText = "宏槽分区没有改动"
            return
        }

        let removedHeads = macroMergedHeads.filter { !newHeads.contains($0) }
        let addedHeads = newHeads.filter { !macroMergedHeads.contains($0) }
        let oldTailHead = mergedHead(for: macroSlot)
        var clearedHeads: [Int] = []

        for head in removedHeads {
            if macroSplitNeedsClear(head: head), macroDrafts.indices.contains(head) {
                macroDrafts[head] = MacroDraft()
                clearedHeads.append(head)
            }
            if macroDrafts.indices.contains(head + 1) {
                macroDrafts[head + 1] = MacroDraft()
            }
        }
        for head in addedHeads where macroDrafts.indices.contains(head + 1) {
            // 合并要求尾槽为空；保存时再清一次，避免预览期间数据变动。
            macroDrafts[head + 1] = MacroDraft()
        }

        macroMergedHeads = newHeads
        if let oldTailHead, !newHeads.contains(oldTailHead) {
            macroSlot = oldTailHead
        } else if let head = mergedHead(for: macroSlot) {
            macroSlot = head
        }
        saveMacroDrafts()

        let summary = macroPartitionSummary
        if clearedHeads.isEmpty {
            statusText = "宏槽分区已保存：\(summary)"
        } else {
            let names = clearedHeads.map { "\($0 + 1)" }.joined(separator: "、")
            statusText = "宏槽分区已保存：\(summary)；宏 \(names) 无法放进独立 31 步槽，已清空。键盘里的旧宏要下次写入 R12 才会被覆盖"
        }
    }

    func macroIsAssigned(slot: Int) -> Bool {
        let number = slot + 1
        return keyAssignments.values.contains { assignment in
            if case .macro(let n) = assignment { return n == number }
            return false
        }
    }

    /// 把旧版组合步骤拆成官方事件列表：每个修饰键/主键的按下、松开各占一行。
    @discardableResult
    func splitMacroIntoEvents(announce: Bool = true) -> Bool {
        guard !macroSteps.isEmpty, macroCanSplitIntoEvents else { return false }
        let draft = currentMacroDraft ?? MacroDraft()
        let events = hardwareSteps(for: draft)
        let limit = currentMacroMaxSteps
        let safeEvents = Self.safeEventPrefix(events, limit: limit)
        let truncated = safeEvents.count < events.count
        let split = safeEvents.map { event in
            MacroStep(usage: event.usage, delayBefore: event.delay, hold: 0, isDown: event.isDown)
        }
        if truncated {
            Self.backupMacroDraftsBeforeEventMigrationIfNeeded()
        }
        macroSteps = split
        if announce {
            statusText = truncated
                ? "已展开前 \(split.count) 条事件；原 \(events.count) 条中 \(events.count - split.count) 条超出当前宏上限，未保留"
                : "已拆成 \(split.count) 个事件：修饰键和主键的按下/松开各占一行"
        }
        return true
    }

    // MARK: - 步骤编辑
    func removeMacroStep(_ step: MacroStep) {
        var steps = macroSteps
        steps.removeAll { $0.id == step.id }
        macroSteps = steps
    }

    func moveMacroStep(_ step: MacroStep, offset: Int) {
        guard let index = macroSteps.firstIndex(where: { $0.id == step.id }) else { return }
        let target = index + offset
        guard macroSteps.indices.contains(target) else { return }
        var steps = macroSteps
        steps.swapAt(index, target)
        macroSteps = steps
    }

    /// 拖动排序：把指定步骤移动到目标位置；目标越界时收到最后一步。
    func moveMacroStep(id: UUID, to targetIndex: Int) {
        guard let source = macroSteps.firstIndex(where: { $0.id == id }),
              !macroSteps.isEmpty else { return }
        let target = min(max(0, targetIndex), macroSteps.count - 1)
        guard source != target else { return }
        var steps = macroSteps
        let moved = steps.remove(at: source)
        steps.insert(moved, at: target)
        macroSteps = steps
    }

    func toggleMacroModifier(_ step: MacroStep, modifier: MacroModifiers) {
        guard let index = macroSteps.firstIndex(where: { $0.id == step.id }) else { return }
        var steps = macroSteps
        if steps[index].modifiers.contains(modifier) {
            steps[index].modifiers.remove(modifier)
        } else {
            steps[index].modifiers.insert(modifier)
        }
        macroSteps = steps
    }

    /// 修改某一步的等待/按住时间；走 `macroSteps` setter，顺带清空已写入摘要并保存草稿。
    func setMacroStepTime(_ step: MacroStep, delayBefore: Int? = nil, hold: Int? = nil) {
        guard let index = macroSteps.firstIndex(where: { $0.id == step.id }) else { return }
        var steps = macroSteps
        if let delayBefore {
            steps[index].delayBefore = min(9999, max(0, delayBefore))
        }
        if let hold {
            steps[index].hold = min(9999, max(0, hold))
        }
        macroSteps = steps
    }

    /// 手动插入一条按键事件：按下 + 松开，分别在“之前等待”和“按住”后触发。
    /// `index` 是插入到第几条事件之前：0=开头，steps.count=末尾。
    /// 返回 false 表示会超出当前宏的 31/42 事件或 192B 容量，UI 需要提示。
    func canInsertMacroEvent(usage: UInt8, delayBefore: Int, hold: Int, at index: Int) -> Bool {
        guard macroDrafts.indices.contains(macroSlot) else { return false }
        var draft = macroDrafts[macroSlot]
        let position = min(max(0, index), draft.steps.count)
        draft.steps.insert(contentsOf: [
            MacroStep(usage: usage, delayBefore: max(0, min(9999, delayBefore)),
                      hold: 0, isDown: true),
            MacroStep(usage: usage, delayBefore: max(0, min(9999, hold)),
                      hold: 0, isDown: false),
        ], at: position)
        guard draft.steps.count <= currentMacroMaxSteps else { return false }
        return encodeMacroDraft(draft, at: macroSlot) != nil
    }

    @discardableResult
    func insertMacroEvent(usage: UInt8, delayBefore: Int, hold: Int, at index: Int) -> Bool {
        let position = min(max(0, index), macroSteps.count)
        guard canInsertMacroEvent(usage: usage, delayBefore: delayBefore, hold: hold, at: position) else {
            statusText = "插入失败：当前宏已达到 \(currentMacroMaxSteps) 条事件或容量上限"
            return false
        }
        let beforeCount = macroSteps.count
        var steps = macroSteps
        steps.insert(contentsOf: [
            MacroStep(usage: usage, delayBefore: max(0, min(9999, delayBefore)),
                      hold: 0, isDown: true),
            MacroStep(usage: usage, delayBefore: max(0, min(9999, hold)),
                      hold: 0, isDown: false),
        ], at: position)
        macroSteps = steps
        let positionText: String
        if position == 0 {
            positionText = "开头"
        } else if position >= beforeCount {
            positionText = "末尾"
        } else {
            positionText = "第 \(position) 步后"
        }
        statusText = "已插入按键事件：\(GMKeyUsages.name(of: usage))，位置：\(positionText)，等待 \(delayBefore)ms，按住 \(hold)ms"
        return true
    }

    func clearMacroDraft() {
        guard macroDrafts.indices.contains(macroSlot) else { return }
        macroDrafts[macroSlot] = MacroDraft()
        saveMacroDrafts()
        statusText = "宏 \(macroSlot + 1) 草稿已清空；写入键盘后才会清除对应槽"
    }

    /// 把 10 个宏槽整体写入 R12，再按目标键指派当前宏（先 R12 后 R9）。
    /// 单步带修饰键的宏改走 R9 组合键；独立修饰键/多步混合宏按官方混合 3B 流写入 R12。
    // MARK: - 写入
    func applyMacroToKeyboard(key: GMKey) {
        guard !macroSteps.isEmpty else {
            statusText = "请先录制宏"
            return
        }

        let slot = macroSlot
        let macroNumber = slot + 1

        if currentMacroHasModifiers, currentMacroIsSingleCombo {
            let step = macroSteps[0]
            let mask = step.modifiers.hardwareMask
            guard mask != 0 else {
                statusText = "组合键修饰掩码为空"
                return
            }
            guard macroLoopCount == 1 else {
                statusText = "单步组合键只能单次触发；循环请改用普通宏"
                return
            }
            busy = true
            ioQueue.async {
                do {
                    try self.proto.remapCombination(led: key.led, modifiers: mask, keyUsage: step.usage)
                    self.rememberKeymapProfile()
                    DispatchQueue.main.async {
                        self.busy = false
                        self.statusText = "\(GMKeyDisplay.name(for: key)) → 组合键 \(GMModifierNames.describe(mask))+\(GMKeyUsages.name(of: step.usage)) 已写入（单步组合键走 R9）"
                        self.refreshKeymapFromCache()
                    }
                } catch {
                    DispatchQueue.main.async {
                        self.busy = false
                        self.statusText = error.localizedDescription
                    }
                }
            }
            return
        }

        guard macroSteps.count <= currentMacroMaxSteps else {
            statusText = "宏最多 \(currentMacroMaxSteps) 步（\(currentMacroIsMergedHead ? "合并两槽 258B" : "每条宏 192B")，可放 \(currentMacroMaxEvents) 条事件，长等待还要占垫片事件）"
            return
        }
        guard let currentStream = encodeMacroDraft(currentMacroDraft ?? MacroDraft(), at: slot) else {
            statusText = "当前宏编码失败：事件超过 \(currentMacroMaxEvents) 条，或键码/延时无效"
            return
        }

        var regionStreams: [Int: [UInt8]] = [:]
        var newBytes: [Int: [UInt8]] = [:]
        var warnings: [String] = []
        let cappedHolds = macroSteps.filter { $0.hold > GMMacroHardware.maxHoldMs }
        if !cappedHolds.isEmpty {
            warnings.append("有 \(cappedHolds.count) 步按住超过 \(GMMacroHardware.maxHoldMs)ms，已截到 \(GMMacroHardware.maxHoldMs)ms；摘要按实际写入值显示")
        }
        for index in 0..<min(Self.macroSlotCount, macroDrafts.count) {
            // 合并槽的尾部属于前一条宏的跨区空间，不能单独写入。
            if isMergedTail(index) { continue }
            let draft = macroDrafts[index]
            if draft.steps.isEmpty {
                newBytes[index] = []
                continue
            }
            if let stream = encodeMacroDraft(draft, at: index) {
                regionStreams[index] = stream
                newBytes[index] = stream
            } else if !draft.writtenBytes.isEmpty {
                // 含修饰键或超过区容量的旧宏无法重新编码，沿用上次写入的区内容，避免直接清空。
                regionStreams[index] = draft.writtenBytes
                warnings.append("宏 \(index + 1) 无法重新编码（修饰键或超过容量），沿用上次写入")
            } else {
                warnings.append("宏 \(index + 1) 无法编码（修饰键或超过容量），已跳过")
            }
        }
        regionStreams[slot] = currentStream
        newBytes[slot] = currentStream

        guard let block = buildMacroBlock(streams: regionStreams) else {
            statusText = "宏块生成失败：合并宏超出 R12 范围"
            return
        }

        let loopText = macroLoopMode == 1 ? "按住循环（松开停止）" : (macroLoopCount <= 1 ? "单次" : "循环 \(macroLoopCount) 次")
        let written = macroSteps.enumerated().map { i, step in
            if step.isDown != nil {
                return "\(i + 1). \(macroStepName(step)) \(step.delayBefore)ms"
            }
            let actualHold = min(max(0, step.hold), GMMacroHardware.maxHoldMs)
            let holdText: String
            if step.hold > GMMacroHardware.maxHoldMs {
                holdText = "\(step.delayBefore)/\(actualHold)ms（原填 \(step.hold)ms，截到上限）"
            } else {
                holdText = "\(step.delayBefore)/\(step.hold)ms"
            }
            return "\(i + 1). \(macroStepName(step)) \(holdText)"
        }
        let summary = written + ["\(loopText)，\(currentStream.count)B"]

        // R12 写入会重置 R9 的宏指派；先把现有宏键记下来，写完 R12 后统一恢复。
        var macroByLED: [Int: (number: Int, loop: Int, mode: GM840MacroLoopMode)] = [:]
        for (keyID, assignment) in keyAssignments {
            if case .macro(let n) = assignment,
               !isMergedTail(n - 1),
               let existingKey = GMKeyLayout.keys.first(where: { $0.id == keyID }) {
                let draft = macroDrafts.indices.contains(n - 1) ? macroDrafts[n - 1] : MacroDraft()
                let mode: GM840MacroLoopMode = draft.loopMode == 1 ? .untilRelease : .fixed
                macroByLED[existingKey.led] = (n, max(1, min(255, draft.loopCount)), mode)
            }
        }
        let currentMode: GM840MacroLoopMode = macroLoopMode == 1 ? .untilRelease : .fixed
        macroByLED[key.led] = (macroNumber, max(1, min(255, macroLoopCount)), currentMode)
        let assignments = macroByLED.map {
            (led: $0.key, macroNumber: $0.value.number,
             loopCount: $0.value.loop, loopMode: $0.value.mode)
        }
        // R12 写入会把 R9 重置成 Mac 默认表（ESC 会变音量+）。
        // 用本机保存的完整键位表作为基准，写完 R12 后整表重写，而不是只补宏键。
        let baseKeymap = loadLocalProfile() ?? GM840Protocol.factoryKeymap

        busy = true
        ioQueue.async {
            do {
                try self.proto.writeMacroBlock(block)
                Thread.sleep(forTimeInterval: 0.1)
                try self.proto.assignMacrosWithModes(assignments, baseTable: baseKeymap)
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    for (index, bytes) in newBytes where self.macroDrafts.indices.contains(index) {
                        self.macroDrafts[index].writtenBytes = bytes
                    }
                    if self.macroDrafts.indices.contains(slot) {
                        self.macroDrafts[slot].writtenSummary = summary
                    }
                    self.saveMacroDrafts()
                    var status = "宏 \(macroNumber) 已写入并指派给 \(GMKeyDisplay.name(for: key))（\(summary.last ?? "")）"
                    if !warnings.isEmpty {
                        status += "；" + warnings.prefix(2).joined(separator: "；")
                    }
                    self.statusText = status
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

    /// 取消某个键的宏指派，恢复该键的出厂条目。
    func clearMacroAssignment(key: GMKey) {
        guard case .macro = keyAssignments[key.id] else { return }
        busy = true
        ioQueue.async {
            do {
                try self.proto.restoreKey(led: key.led)
                self.rememberKeymapProfile()
                DispatchQueue.main.async {
                    self.busy = false
                    self.statusText = "\(GMKeyDisplay.name(for: key)) 的宏指派已取消"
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

    /// macOS keyCode → USB HID usage（ANSI 布局常用键，v1 覆盖打字区+功能键+方向键）
    static func hidUsage(macKeyCode: Int) -> UInt16? {
        switch macKeyCode {
        case 0: return 0x04   // A
        case 1: return 0x16   // S
        case 2: return 0x07   // D
        case 3: return 0x09   // F
        case 4: return 0x0B   // H
        case 5: return 0x0A   // G
        case 6: return 0x1D   // Z
        case 7: return 0x1B   // X
        case 8: return 0x06   // C
        case 9: return 0x19   // V
        case 11: return 0x05  // B
        case 12: return 0x14  // Q
        case 13: return 0x1A  // W
        case 14: return 0x08  // E
        case 15: return 0x15  // R
        case 16: return 0x1C  // Y
        case 17: return 0x17  // T
        case 18: return 0x1E  // 1
        case 19: return 0x1F  // 2
        case 20: return 0x20  // 3
        case 21: return 0x21  // 4
        case 22: return 0x23  // 6
        case 23: return 0x22  // 5
        case 24: return 0x2E  // =
        case 25: return 0x26  // 9
        case 26: return 0x24  // 7
        case 27: return 0x2D  // -
        case 28: return 0x25  // 8
        case 29: return 0x27  // 0
        case 30: return 0x30  // ]
        case 31: return 0x12  // O
        case 32: return 0x18  // U
        case 33: return 0x2F  // [
        case 34: return 0x0C  // I
        case 35: return 0x13  // P
        case 36: return 0x28  // 回车
        case 37: return 0x0F  // L
        case 38: return 0x0D  // J
        case 39: return 0x34  // '
        case 40: return 0x0E  // K
        case 41: return 0x33  // ;
        case 42: return 0x31  // \
        case 43: return 0x36  // ,
        case 44: return 0x38  // /
        case 45: return 0x11  // N
        case 46: return 0x10  // M
        case 47: return 0x37  // .
        case 48: return 0x2B  // TAB
        case 49: return 0x2C  // 空格
        case 50: return 0x35  // `
        case 51: return 0x2A  // 退格
        case 53: return 0x29  // ESC
        case 55: return 0xE2  // 左 Cmd → 物理左 Alt 位置
        case 54: return 0xE6  // 右 Cmd → 物理右 Alt 位置
        case 56: return 0xE1  // 左 Shift
        case 60: return 0xE5  // 右 Shift
        case 59: return 0xE0  // 左 Ctrl
        case 62: return 0xE4  // 右 Ctrl
        case 58: return 0xE3  // 左 Opt → 物理左 Win 位置
        case 61: return 0xE7  // 右 Opt → 物理右 Win 位置
        case 57: return 0x39  // CapsLock
        case 65: return 0x3A  // F1 (逗号=数字小键盘), 忽略 numpad 细节
        case 122: return 0x3A
        case 120: return 0x3B
        case 99: return 0x3C
        case 118: return 0x3D
        case 96: return 0x3E
        case 97: return 0x3F
        case 98: return 0x40
        case 100: return 0x41
        case 101: return 0x42
        case 109: return 0x43
        case 103: return 0x44
        case 111: return 0x45
        case 123: return 0x50  // ←
        case 124: return 0x4F  // →
        case 125: return 0x51  // ↓
        case 126: return 0x52  // ↑
        default: return nil
        }
    }

}
