// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

// KeyboardModel 的共享状态与通用逻辑。
// 按键选中、改键、宏、配置和灯光分别放在 KeyboardModel+*.swift。

/// 键位表与解码结果放在一个快照里，避免一次刷新分两次通知视图。
struct KeymapSnapshot {
    var table: [UInt8]
    var assignments: [Int: GMKeyAssignment]

    static let empty = KeymapSnapshot(table: [], assignments: [:])
}

/// 宏录制期间的高频步骤缓存。它单独成为一个 ObservableObject，
/// 这样 30Hz 的步骤刷新不会让整个 KeyboardModel 的所有观察者一起重算。
final class MacroRecordingSession: ObservableObject {
    @Published private(set) var revision = 0
    var buffer: [KeyboardModel.MacroStep]?
    private var lastPublishTime: TimeInterval = 0

    func begin() {
        buffer = []
        lastPublishTime = 0
        revision &+= 1
    }

    func append(_ step: KeyboardModel.MacroStep) {
        if buffer == nil { buffer = [] }
        buffer?.append(step)
        publish()
    }

    func publish(force: Bool = false) {
        let now = ProcessInfo.processInfo.systemUptime
        if !force, now - lastPublishTime < 0.033 { return }
        lastPublishTime = now
        revision &+= 1
    }

    func finish() -> [KeyboardModel.MacroStep] {
        let steps = buffer ?? []
        buffer = nil
        revision &+= 1
        return steps
    }
}

@MainActor
final class KeyboardModel: ObservableObject {
    @Published var connected = false
    @Published var statusText = "未连接"
    @Published var state = GM840State()
    /// 拖动亮度条时的临时档位；松手后清空。
    @Published var brightnessPreview: Int? = nil
    /// 拖动速度条时的临时档位；松手后清空。
    @Published var speedPreview: Int? = nil
    var lastNonZeroBrightness = 5
    @Published var busy = false
    /// 颜色写入进行中时，颜色区保持可点，连点按“最新颜色”排队。
    @Published var colorWriteActive = false
    var pendingColor: (UInt8, UInt8, UInt8)?
    static let customColorKey = "gm840.customColor.rgb"
    static let appliedColorKey = "gm840.appliedColor.rgb"
    static let perKeyColorsKey = "gm840.perKeyColors.v1"
    static let perKeyMainColorKey = "gm840.perKeyMainColor.rgb"
    static let perKeyPaintColorKey = "gm840.perKeyPaintColor.rgb"
    @Published var customColor: Color = KeyboardModel.loadCustomColor() {
        didSet { scheduleCustomColorPersist() }
    }
    /// 最近一次真正写到键盘的颜色。预设色只更新它，不覆盖 customColor。
    @Published var appliedColor: Color = KeyboardModel.loadAppliedColor() {
        didSet { persistAppliedColor() }
    }
    @Published var selectedKey: GMKey?
    @Published var tab = 0 {
        didSet {
            if tab != 1 { leaveKeysPage() }
            refreshKeySelectionMonitor()
        }
    }
    @Published var perKeyColors: [Int: Color] = KeyboardModel.loadPerKeyColors() {
        didSet { schedulePerKeyColorPersist() }
    }
    /// 逐键「主色画笔」是独立工具色，不跟随灯效颜色区的自定义颜色。
    @Published var perKeyMainColor: Color = KeyboardModel.loadPerKeyMainColor() {
        didSet { schedulePerKeyMainColorPersist() }
    }
    /// 逐键「画笔」颜色，也独立于灯效颜色区的自定义颜色。
    @Published var paintColor: Color = KeyboardModel.loadPerKeyPaintColor() {
        didSet { schedulePerKeyPaintColorPersist() }
    }
    var perKeyPersistTask: Task<Void, Never>?
    var customColorPersistTask: Task<Void, Never>?
    var perKeyMainColorPersistTask: Task<Void, Never>?
    var perKeyPaintColorPersistTask: Task<Void, Never>?
    @Published var showPerKeyEditor = false
    @Published var randomColor = false
    @Published var profiles: [GM840Profile] = []
    @Published var profileName = ""
    @Published var showKeyPicker = false
    /// 按键页模式：0 改键（含组合键）/ 1 多媒体键 / 2 宏
    @Published var keyPageMode = 0
    /// 底部临时提示（原底栏状态文字，底栏已移除）
    @Published var toast: String?
    @Published var showKeyProfileMenu = false
    @Published var showFactoryResetConfirm = false
    /// 一键配置 Mac 布局前的确认窗口。
    @Published var showMacLayoutConfirm = false
    /// 恢复出厂布局前的确认窗口。
    @Published var showFactoryLayoutConfirm = false
    /// 检测键盘硬件 Mac / Windows 模式的弹窗。
    @Published var showModeDetection = false
    @Published var isDetectingMode = false {
        didSet { refreshKeySelectionMonitor() }
    }
    @Published var isCapturingComboKey = false {
        didSet { refreshKeySelectionMonitor() }
    }
    @Published var modeDetectionResult: String?
    @Published var modeDetectionDetail: String?
    var toastTask: Task<Void, Never>?
    var keySelectionMonitor: Any?
    /// 所有 USB / protocol 调用都必须走这一条串行队列，避免多步读写被插队。
    let ioQueue = DispatchQueue(label: "local.gm840.control.device", qos: .userInitiated)
    let usbMonitor = USBConnectionMonitor()
    /// 修饰键按下后先不选，只有“单独按下又单独松开”才当作一次敲击；
    /// 中途按下别的键或另一个修饰键，就取消这次候选，避免抢 ⌘C 这类快捷键。
    var pendingModifierTapCode: UInt16?
    var heldSelectionModifierCodes: Set<UInt16> = []
    static let selectionChordModifiers: NSEvent.ModifierFlags = [.command, .control, .option, .shift, .function]
    static let selectionModifierKeyCodes: Set<UInt16> = [54, 55, 56, 58, 59, 60, 62, 63]

    func showToast(_ text: String) {
        toast = text
        toastTask?.cancel()
        toastTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            guard !Task.isCancelled else { return }
            await MainActor.run { self?.toast = nil }
        }
    }

    // MARK: - 改键 / 宏（报告 9 + 报告 12）

    /// 键位表和 84 键解码结果一次发布；视图刷新时只触发一次 objectWillChange。
    @Published var keymapSnapshot = KeymapSnapshot.empty
    var keymap: [UInt8] { keymapSnapshot.table }
    /// keyId → 当前指派（从键盘键位表解码）
    var keyAssignments: [Int: GMKeyAssignment] { keymapSnapshot.assignments }
    /// 组合键编辑状态（修饰掩码 + 主键 usage）
    @Published var comboModifiers: UInt8 = 0
    @Published var comboKeyUsage: UInt8? = nil
    /// 统一改键目标：未选修饰键时写单键，选了修饰键时写组合键。
    @Published var pendingRemapTargetLED: Int? = nil
    @Published var showComboPicker = false
    @Published var showMacroPartitionSheet = false

    // MARK: - 本机键位配置（整表 504B，按 Mac 保存）

    static let profileKey = "gm840.keymap.profile"
    static let autoRestoreKey = "gm840.keymap.autoRestore"

    /// 连接键盘后，是否用本机保存的配置覆盖键盘：灯效、颜色、逐键颜色和键位
    @Published var autoRestoreProfile: Bool = (UserDefaults.standard.object(forKey: "gm840.keymap.autoRestore") as? Bool) ?? true {
        didSet { UserDefaults.standard.set(autoRestoreProfile, forKey: Self.autoRestoreKey) }
    }
    init() {
        // 如果上次停在某个合并槽的尾部，启动时回到对应的合并头。
        if let head = mergedHead(for: macroSlot) {
            macroSlot = head
        }
        // 宏列表默认就是官方独立事件行；旧版组合步骤在启动时一次性展开。
        normalizeMacroDraftsToEventRows()
        // 逐键主色/画笔色首次启动时从当前值落盘，之后与灯效颜色区的自定义色完全独立。
        if UserDefaults.standard.object(forKey: Self.perKeyMainColorKey) == nil {
            persistPerKeyMainColor()
        }
        if UserDefaults.standard.object(forKey: Self.perKeyPaintColorKey) == nil {
            persistPerKeyPaintColor()
        }
        usbMonitor.onDeviceMatched = { [weak self] in self?.handleUSBMatched() }
        usbMonitor.onDeviceRemoved = { [weak self] in self?.handleUSBRemoved() }
        usbMonitor.start()
    }
    // MARK: - 宏状态

    @Published var macroDrafts: [MacroDraft] = KeyboardModel.loadMacroDrafts()
    @Published var macroSlot: Int = min(9, max(0, UserDefaults.standard.integer(forKey: KeyboardModel.macroSlotKey))) {
        didSet {
            let clamped = min(Self.macroSlotCount - 1, max(0, macroSlot))
            if clamped != macroSlot {
                macroSlot = clamped
                return
            }
            // 合并槽的尾部不能单独选中；选中尾部时自动回到合并头。
            if let head = mergedHead(for: clamped) {
                macroSlot = head
                return
            }
            UserDefaults.standard.set(macroSlot, forKey: Self.macroSlotKey)
        }
    }
    /// 所有已合并槽的头部索引。每对只允许相邻两槽，多个互不重叠的对可同时存在。
    @Published var macroMergedHeads: [Int] = KeyboardModel.loadMacroMergedHeads() {
        didSet {
            let normalized = Self.normalizeMergedHeads(macroMergedHeads)
            if normalized != macroMergedHeads {
                macroMergedHeads = normalized
                return
            }
            UserDefaults.standard.set(normalized, forKey: Self.macroMergedHeadsKey)
            // 旧版只认识单个 mergedHead；新格式写入后清掉旧值，避免回退时误读。
            UserDefaults.standard.set(-1, forKey: Self.legacyMacroMergedHeadKey)
            // 防止当前停在某个尾槽；同步回到对应的头槽。
            if let head = mergedHead(for: macroSlot) {
                macroSlot = head
            }
        }
    }
    @Published var isRecordingMacro = false {
        didSet { refreshKeySelectionMonitor() }
    }

    /// 录制中的步骤由独立会话缓存，模型本身不再逐事件发通知。
    let macroSession = MacroRecordingSession()
    var macroMonitor: Any?
    var macroLastEventTime: TimeInterval = 0
    /// 当前物理按住的修饰键：key 是 NSEvent.ModifierFlags.rawValue，值是实际 usage 和按下时间。
    var macroActiveModifiers: [UInt: (usage: UInt8, downTime: TimeInterval)] = [:]
    /// 当前物理按住的普通键 usage，用来忽略开始录制前就按住的键的松开。
    var macroActiveKeys: Set<UInt16> = []
    /// 修饰键轮询兜底：某些输入路径只更新全局 modifierFlags，不发 flagsChanged。
    var macroModifierTimer: DispatchSourceTimer?
    var macroPreviousModifierFlags: NSEvent.ModifierFlags = []
    // MARK: - USB / 灯光状态

    let usb = GM840USB()
    lazy var proto = GM840Protocol(usb: usb)

    var hasAutoConnected = false
    /// 每次连接/拔插递增；旧连接的后台结果带着旧 epoch 回来时直接丢弃。
    var connectionEpoch = 0
}
