// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core
import UniformTypeIdentifiers

private final class MacroDragState: ObservableObject {
    @Published var stepID: UUID?
    @Published var hoverIndex: Int?
}

/// 手动插入事件的弹层状态；避开当前 SwiftUI 宏插件对 @State 的兼容问题。
final class MacroInsertState: ObservableObject {
    @Published var isPresented = false
    @Published var selectedKeyID: Int?
    @Published var delayBefore = 0
    @Published var hold = 20
    /// 插入到第几条事件之前：0=开头，steps.count=末尾。
    @Published var insertAt = 0
    @Published var errorText: String?
}

/// 清空宏草稿的二次确认状态。
private final class MacroClearConfirmState: ObservableObject {
    @Published var isPresented = false
}

private struct MacroStepDropDelegate: DropDelegate {
    let targetIndex: Int
    let model: KeyboardModel
    let dragState: MacroDragState

    func dropEntered(info: DropInfo) { moveIfNeeded() }

    func dropExited(info: DropInfo) {
        if dragState.hoverIndex == targetIndex {
            dragState.hoverIndex = nil
        }
    }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        moveIfNeeded()
        return DropProposal(operation: .move)
    }

    func performDrop(info: DropInfo) -> Bool {
        withAnimation(.easeOut(duration: 0.12)) {
            dragState.stepID = nil
            dragState.hoverIndex = nil
        }
        return true
    }

    /// 拖到哪一行就立即换到哪，松手前顺序已经变化。
    private func moveIfNeeded() {
        guard let id = dragState.stepID else { return }
        guard dragState.hoverIndex != targetIndex else { return }
        dragState.hoverIndex = targetIndex
        withAnimation(.easeOut(duration: 0.12)) {
            model.moveMacroStep(id: id, to: targetIndex)
        }
    }
}

// 概念图版按键页：左侧宏录制总览，右侧宏步骤 / 改键 / 多媒体编辑。
// 键盘舞台由 ConceptStage 提供，本页只负责底部两块白色面板。
// MARK: - 主视图
struct ConceptKeysView: View {
    @EnvironmentObject var model: KeyboardModel
    @EnvironmentObject var macroSession: MacroRecordingSession
    @Environment(\.colorScheme) private var scheme
    // 当前 CLT 的 SwiftUI State 宏不可用，用 StateObject 保存拖拽中的步骤。
    @StateObject private var dragState = MacroDragState()
    @StateObject private var insertState = MacroInsertState()
    @StateObject private var clearConfirmState = MacroClearConfirmState()

    private struct MacroMetrics {
        let handleWidth: CGFloat
        let handleIconSize: CGFloat
        let indexWidth: CGFloat
        let keyWidth: CGFloat
        let timeWidth: CGFloat
        let timeTextWidth: CGFloat
        let deleteWidth: CGFloat
        let itemSpacing: CGFloat
        let columnSpacing: CGFloat
        let headerFont: CGFloat
        let keyFont: CGFloat
        let timeFont: CGFloat
        let deleteIconSize: CGFloat
    }

    var body: some View {
        ConceptPanel(padding: 11, showsSurface: false) {
            editorPanel
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .sheet(isPresented: $model.showKeyPicker) {
            if let k = model.selectedKey {
                KeyPickerSheet(key: k).environmentObject(model)
            }
        }
        .sheet(isPresented: $model.showComboPicker) {
            ComboKeyPickerSheet().environmentObject(model)
        }
        .sheet(isPresented: $model.showMacroPartitionSheet) {
            MacroPartitionSheet().environmentObject(model)
        }
        .sheet(isPresented: $insertState.isPresented) {
            MacroInsertEventSheet(state: insertState).environmentObject(model)
        }
        .alert("一键配置 Mac 布局？", isPresented: $model.showMacLayoutConfirm) {
            Button("取消", role: .cancel) {}
            Button("继续配置") { model.applyMacLayout() }
        } message: {
            Text("将按妙控键盘配置 F1–F12，并把 PrtSc 配成截屏 ⇧⌘3、ScrLk 配成锁屏 ⌃⌘Q，同时把右侧 Control 改成纯 Option。\n\n这个布局按键盘已切到 Mac 模式配置：请先按 Fn + ScrLk 切到 Mac 模式。右侧 Control 现在写入 Option 语义（0x04），不再写 Command 的 0x08。\n\n亮度键通过 F14/F15 触发 macOS 原生亮度快捷键，不会发送多媒体亮度报告。请先确认「系统设置 → 键盘 → 键盘快捷键 → 显示器」中：降低亮度 = F14，提高亮度 = F15，且两项都勾选。\n\n听写和勿扰需要先在「系统设置 → 键盘 → 键盘快捷键」中配置：F5 听写使用 ⌃⌥D，F6 勿扰使用 ⌃⌥N。")
        }
        .alert("恢复出厂布局？", isPresented: $model.showFactoryLayoutConfirm) {
            Button("取消", role: .cancel) {}
            Button("恢复出厂布局", role: .destructive) { model.restoreFactoryLayout() }
        } message: {
            Text("将把改键、多媒体键和宏恢复为出厂布局，灯效与颜色不变。")
        }
        .alert("清空宏 \(model.macroSlot + 1) 的草稿？", isPresented: $clearConfirmState.isPresented) {
            Button("取消", role: .cancel) {}
            Button("清空", role: .destructive) { model.clearMacroDraft() }
        } message: {
            Text("只清空本机的宏草稿，不会立即清除键盘上已写入的宏；下次写入键盘后才会生效。清空后不可撤销。")
        }
        .onAppear {
            if model.comboModifiers == 0 && model.comboKeyUsage == nil && model.selectedKey == nil {
                model.keyPageMode = 2
            }
        }
        .onChange(of: model.keyPageMode) { _ in
            model.cancelComboKeyCapture()
        }
        // 录制步骤由独立会话以约 30Hz 刷新；这行建立依赖，避免整页跟着 KeyboardModel 高频重算。
        .onChange(of: macroSession.revision) { _ in }
        .onDisappear {
            // 页面被卸载时兜底收掉所有监听；正常切页已经在 tab.didSet 里处理。
            model.leaveKeysPage()
        }
    }

    // MARK: - 左：宏录制总览

    private var macroOverview: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Image(systemName: "record.circle")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(Color.gmAccent)
                Text("宏录制")
                    .font(.system(size: 13, weight: .semibold))
                Spacer()
            }

            HStack(spacing: 7) {
                Text("宏槽")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 28, alignment: .leading)

                macroSlotSelector

                Button {
                    model.showMacroPartitionSheet = true
                } label: {
                    Image(systemName: "link")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(Color.gmAccent)
                        .frame(width: 24, height: 24)
                        .background(Circle().fill(Color.gmAccent.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(model.busy || model.isRecordingMacro)
                .help("调整宏槽分区：相邻两槽可合并成一条长宏")
            }

            HStack(spacing: 7) {
                Button {
                    withAnimation(.easeOut(duration: 0.15)) {
                        if model.isRecordingMacro {
                            model.stopMacroRecording()
                        } else {
                            model.startMacroRecording()
                        }
                    }
                } label: {
                    Text(model.isRecordingMacro ? "结束录制" : "开始录制")
                }
                .buttonStyle(ConceptPillButtonStyle(kind: model.isRecordingMacro ? .danger : .primary))
                .disabled(model.busy && !model.isRecordingMacro)

                Button("写入到按键") {
                    if let k = model.selectedKey { model.applyMacroToKeyboard(key: k) }
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .primary))
                .disabled(model.busy || !model.connected || model.macroSteps.isEmpty || model.selectedKey == nil)
                .help("把宏 1–10 写入键盘，并把当前键指派到这个宏")


                if model.keyPageMode == 2,
                   let k = model.selectedKey,
                   case .macro = model.keyAssignments[k.id] {
                    Button("取消此键宏") { model.clearMacroAssignment(key: k) }
                        .buttonStyle(ConceptPillButtonStyle(kind: .danger))
                        .disabled(model.busy || model.isRecordingMacro)
                        .help("把这个键恢复为出厂键，并清除它的宏指派")
                }

                Spacer(minLength: 0)
            }
            .padding(.leading, 37)
            .frame(height: 24, alignment: .leading)

            HStack(spacing: 7) {
                Text("循环")
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .frame(width: 30, alignment: .leading)

                macroLoopModeSelector

                if model.macroLoopMode == 0 {
                    MacroLoopCountField(value: $model.macroLoopCount)
                        .frame(width: 76, alignment: .leading)
                } else {
                    Text("松开停止")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.secondary)
                        .frame(width: 76, alignment: .leading)
                }

                Spacer(minLength: 0)
                macroCapacityLabel
            }

            Divider().opacity(0.35)

            if !macroAssignedKeys.isEmpty {
                Text("已指派到宏 \(model.macroSlot + 1)：\(macroAssignedKeys.map { model.macKeyLabel($0) }.joined(separator: "、"))")
                    .font(.system(size: 9.5))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var macroCapacityLabel: some View {
        if let bytes = model.macroEncodedBytes {
            Text("\(bytes)/\(model.currentMacroIsMergedHead ? GMMacroHardware.maxMergedBytes : GMMacroHardware.regionSize)B")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(bytes > (model.currentMacroIsMergedHead ? GMMacroHardware.maxMergedBytes : GMMacroHardware.regionSize)
                                 ? Color.red : Color.secondary)
        } else if !model.macroSteps.isEmpty {
            Text("超出 \(model.currentMacroMaxEvents) 条事件")
                .font(.system(size: 9, design: .monospaced))
                .foregroundStyle(.red)
        }
    }



    /// 循环模式是互斥的“单选”，不是两个动作按钮；这里沿用上方宏槽选择器的
    /// 分段胶囊样式，让高度、圆角、选中主色与上方按钮一致。
    private var macroLoopModeSelector: some View {
        HStack(spacing: 1) {
            loopModeButton("按住循环", mode: 1)
            loopModeButton("指定次数", mode: 0)
        }
        .padding(.horizontal, 2)
        .padding(.vertical, 1)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .fixedSize(horizontal: true, vertical: false)
        .help("按住循环：按住宏键时反复执行，松开立即停止，循环次数不生效；指定次数：按下方次数执行后停止")
    }

    private func loopModeButton(_ title: String, mode: Int) -> some View {
        let selected = model.macroLoopMode == mode
        return Button {
            var transaction = Transaction()
            transaction.disablesAnimations = true
            withTransaction(transaction) { model.macroLoopMode = mode }
        } label: {
            Text(title)
                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.65))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(width: 60, height: 20)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(selected ? Color.gmAccent : Color.clear)
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
    }

    private var macroSlotSelector: some View {
        let groups = model.macroSlotGroups
        return HStack(spacing: 1) {
            ForEach(groups, id: \.self) { group in
                let head = group.first ?? 0
                let selected = model.macroSlot == head
                let merged = group.count > 1
                Button {
                    var transaction = Transaction()
                    transaction.disablesAnimations = true
                    withTransaction(transaction) { model.macroSlot = head }
                } label: {
                    Group {
                        if merged {
                            HStack(spacing: 2) {
                                Text("\(group[0] + 1)")
                                    .monospacedDigit()
                                Image(systemName: "link")
                                    .font(.system(size: 9, weight: .semibold))
                                Text("\(group[1] + 1)")
                                    .monospacedDigit()
                            }
                            .font(.system(size: 9.5, weight: selected ? .semibold : .regular))
                        } else {
                            Text("\(head + 1)")
                                .font(.system(size: 10, weight: selected ? .semibold : .regular))
                                .monospacedDigit()
                        }
                    }
                    .foregroundStyle(selected ? Color.white : Color.primary.opacity(0.65))
                    .lineLimit(1)
                    .minimumScaleFactor(0.65)
                    .frame(width: CGFloat(group.count) * 25, height: 23)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(selected ? Color.gmAccent : Color.clear)
                    )
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(merged
                      ? "宏 \(group[0] + 1) 和宏 \(group[1] + 1) 合并成一条长宏"
                      : "选中宏 \(head + 1)")
                .accessibilityLabel(merged ? "合并宏槽" : "宏 \(head + 1)")
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 7, style: .continuous)
                .fill(Color.primary.opacity(0.055))
        )
        .fixedSize(horizontal: true, vertical: false)
    }

    // MARK: - 右：编辑区

    private var editorPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            cardHeader

            Divider().opacity(0.3)

            keySelectionHeader

            if model.keyPageMode == 2 {
                macroWorkspace
            } else {
                ScrollView(.vertical) {
                    Group {
                        switch model.keyPageMode {
                        case 0: remapEditor
                        case 1: mediaEditor
                        default: EmptyView()
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                }
                .scrollIndicators(.hidden)
            }
        }
    }

    /// 顶部标签与布局操作。宏、改键、多媒体共用同一张卡片，不再拆成左右两块。
    private var cardHeader: some View {
        HStack(spacing: 8) {
            HStack(spacing: 2) {
                editorTab("宏", tag: 2)
                editorTab("改键", tag: 0)
                editorTab("多媒体", tag: 1)
            }
            .padding(2)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )

            Spacer(minLength: 6)

            Button("一键配置 Mac 布局") { model.showMacLayoutConfirm = true }
                .buttonStyle(ConceptPillButtonStyle(kind: .primary))
                .disabled(model.busy || !model.connected)
                .help("把常用键位改成 macOS 习惯布局")

            Button("恢复出厂布局") { model.showFactoryLayoutConfirm = true }
                .buttonStyle(ConceptPillButtonStyle(kind: .danger))
                .disabled(model.busy || !model.connected)
                .help("把键位恢复为键盘出厂布局")
        }
    }

    /// 宏页：录制参数和步骤表放进同一张卡片，中间只留一条细线。
    private var macroWorkspace: some View {
        HStack(alignment: .top, spacing: 16) {
            macroOverview
                .frame(width: 350, alignment: .topLeading)

            Rectangle()
                .fill(Color.primary.opacity(scheme == .dark ? 0.14 : 0.10))
                .frame(width: 1)
                .frame(maxHeight: .infinity)

            ScrollView(.vertical) {
                macroStepEditor
                    .frame(maxWidth: .infinity, alignment: .topLeading)
            }
            .scrollIndicators(.hidden)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 三个标签共用同一条选中键头部：标签行下面、内容分栏之前，全宽显示当前键。
    private var keySelectionHeader: some View {
        HStack(spacing: 10) {
            if let k = model.selectedKey {
                Text(model.macKeyLabel(k))
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(Color.gmAccent)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            } else {
                Text("在键盘上点击以选中按键")
                    .font(.system(size: 15.5, weight: .semibold))
                    .foregroundStyle(Color.gmAccent)
            }
            Spacer(minLength: 0)
        }
        .frame(height: 24, alignment: .leading)
    }

    private func editorTab(_ title: String, tag: Int) -> some View {
        Button {
            withAnimation(.easeOut(duration: 0.15)) { model.keyPageMode = tag }
        } label: {
            Text(title)
                .font(.system(size: 11, weight: model.keyPageMode == tag ? .semibold : .regular))
                .foregroundStyle(model.keyPageMode == tag ? Color.white : Color.primary.opacity(0.62))
                .padding(.horizontal, 13)
                .frame(height: 24)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(model.keyPageMode == tag ? Color.gmAccent : Color.clear)
                )
                .contentShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private var macroStepEditor: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 7) {
                Text("\(model.macroDisplaySteps.count)/\(model.currentMacroMaxSteps)")
                    .font(.system(size: 10.5, weight: .medium, design: .monospaced))
                    .foregroundStyle(model.macroDisplaySteps.count >= model.currentMacroMaxSteps ? Color.red : Color.secondary)
                Spacer()
                Button {
                    insertState.selectedKeyID = nil
                    insertState.delayBefore = 0
                    insertState.hold = 20
                    insertState.insertAt = model.macroSteps.count
                    insertState.errorText = nil
                    insertState.isPresented = true
                } label: {
                    Label("插入事件", systemImage: "plus")
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .primary))
                .disabled(model.isRecordingMacro)
                .help("手动插入一条按键事件：可设置等待、按住时长与插入位置")
                Button("清空") {
                    clearConfirmState.isPresented = true
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .danger))
                .disabled(model.isRecordingMacro || model.macroDisplaySteps.isEmpty)
                .help("清空当前宏槽的本地草稿")
            }
            .frame(height: 22, alignment: .leading)

            if model.macroDisplaySteps.isEmpty {
                VStack(spacing: 8) {
                    Image(systemName: "waveform.path")
                        .font(.system(size: 20, weight: .light))
                        .foregroundStyle(Color.gmAccent.opacity(0.65))
                    Text(model.isRecordingMacro ? "正在等待第一个按键…" : "还没有录制内容")
                        .font(.system(size: 12, weight: .medium))
                    Text(model.isRecordingMacro ? "直接敲键盘，时间会从 0ms 开始记录" : "点左侧「开始录制」，或先选中一个键作为宏目标")
                        .font(.system(size: 10))
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                let displaySteps = model.macroDisplaySteps
                VStack(spacing: 0) {
                    HStack(spacing: macroMetrics.columnSpacing) {
                        ForEach(0..<macroColumnCount, id: \.self) { column in
                            macroStepHeader
                            if column < macroColumnCount - 1 {
                                // 只为保持列宽；真正的贯穿细线由表格 overlay 统一绘制。
                                Color.clear.frame(width: 1, height: 10)
                            }
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 2)

                    Divider().opacity(0.2)

                    // 宏步骤最多 42 步，分栏后行数有限，用普通 VStack 排版，
                    // 避免 List 默认行距/滚动条把最后一行裁掉。
                    VStack(spacing: 0) {
                        ForEach(0..<macroRowCount, id: \.self) { row in
                            HStack(spacing: macroMetrics.columnSpacing) {
                                ForEach(0..<macroColumnCount, id: \.self) { column in
                                    macroStepCell(row + column * macroRowCount, steps: displaySteps)
                                    if column < macroColumnCount - 1 {
                                        Color.clear.frame(width: 1, height: 16)
                                    }
                                }
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, macroRowHeight > 16 ? 3 : 0)
                            .background(row % 2 == 0 ? Color.clear : Color.primary.opacity(0.016))
                        }
                    }
                    .frame(height: CGFloat(macroRowCount) * macroRowHeight + 2)
                    .transaction { $0.animation = nil }
                    .animation(nil, value: displaySteps.count)
                    .id("\(model.macroSlot)-\(macroColumnCount)")
                }
                .overlay(alignment: .topLeading) {
                    GeometryReader { proxy in
                        let ruleCount = macroColumnCount - 1
                        let gap = macroMetrics.columnSpacing
                        let usableWidth = proxy.size.width
                            - 12
                            - CGFloat(ruleCount) * (1 + 2 * gap)
                        let columnWidth = usableWidth / CGFloat(macroColumnCount)
                        ForEach(0..<ruleCount, id: \.self) { index in
                            Rectangle()
                                .fill(Color.primary.opacity(scheme == .dark ? 0.22 : 0.14))
                                .frame(width: 1, height: proxy.size.height)
                                .position(
                                    x: 6
                                        + CGFloat(index + 1) * columnWidth
                                        + CGFloat(index)
                                        + CGFloat(2 * index + 1) * gap
                                        + 0.5,
                                    y: proxy.size.height / 2
                                )
                        }
                    }
                    .allowsHitTesting(false)
                }
                .padding(.vertical, 3)
                .background(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Color.primary.opacity(0.028))
                )
            }

            if !model.isRecordingMacro,
               model.macroSteps.contains(where: { $0.hold > GMMacroHardware.maxHoldMs }) {
                HStack(spacing: 8) {
                    Spacer()
                    Text("按住上限 \(GMMacroHardware.maxHoldMs)ms")
                        .font(.system(size: 9))
                        .foregroundStyle(.orange)
                }
            }
        }
    }

    /// 固定按“录满”的三栏布局排版，录制时不再随步骤数量从两栏跳到三栏。
    private var macroColumnCount: Int {
        3
    }

    /// 行数也按当前宏的最大容量固定：独立宏 31 步 → 11 行；合并宏 42 步 → 14 行。
    /// 录制过程中只填空位，不改变分栏和行高。
    private var macroRowCount: Int {
        max(1, (model.currentMacroMaxSteps + macroColumnCount - 1) / macroColumnCount)
    }

    /// 录满时的紧凑行高；固定使用，避免步骤少时行高变大、录着录着又缩回去。
    private var macroRowHeight: CGFloat {
        16
    }

    private var macroMetrics: MacroMetrics {
        if macroColumnCount == 3 {
            return MacroMetrics(
                handleWidth: 13, handleIconSize: 9.5,
                indexWidth: 15, keyWidth: 46,
                timeWidth: 31, timeTextWidth: 17,
                deleteWidth: 9, itemSpacing: 2, columnSpacing: 8,
                headerFont: 8, keyFont: 9.0, timeFont: 7.8,
                deleteIconSize: 8
            )
        }
        return MacroMetrics(
            handleWidth: 14, handleIconSize: 10.5,
            indexWidth: 17, keyWidth: 68,
            timeWidth: 38, timeTextWidth: 22,
            deleteWidth: 10, itemSpacing: 3, columnSpacing: 14,
            headerFont: 8.5, keyFont: 10.5, timeFont: 8.5,
            deleteIconSize: 9.5
        )
    }

    private var macroStepHeader: some View {
        let metrics = macroMetrics
        let eventRows = model.macroDisplayUsesEventRows
        return HStack(spacing: metrics.itemSpacing) {
            Text("#").frame(width: metrics.indexWidth, alignment: .leading)
            Text("按键").frame(width: metrics.keyWidth, alignment: .leading)
            Text(eventRows ? "距上行" : "等待")
                .frame(width: metrics.timeWidth, alignment: .trailing)
                .help(eventRows ? "距上一条事件的时间：↓ 是按下前等待，↑ 是按住时长" : "按下前的等待")
            if !eventRows {
                Text("按住").frame(width: metrics.timeWidth, alignment: .trailing)
            }
            Color.clear.frame(width: metrics.handleWidth)
            Color.clear.frame(width: metrics.deleteWidth)
            Spacer(minLength: 0)
        }
        .font(.system(size: metrics.headerFont))
        .foregroundStyle(.tertiary)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func macroStepCell(_ index: Int, steps: [KeyboardModel.MacroStep]) -> some View {
        let metrics = macroMetrics
        return Group {
            if steps.indices.contains(index) {
                let step = steps[index]
                HStack(spacing: metrics.itemSpacing) {
                    Text("\(index + 1)")
                        .font(.system(size: 8.5, design: .monospaced))
                        .foregroundStyle(.tertiary)
                        .frame(width: metrics.indexWidth, alignment: .leading)

                    Text(model.macroStepName(step))
                        .font(.system(size: metrics.keyFont, weight: .semibold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                        .frame(width: metrics.keyWidth, alignment: .leading)

                    MacroTimeField(value: step.delayBefore,
                                   fontSize: metrics.timeFont,
                                   textWidth: metrics.timeTextWidth,
                                   totalWidth: metrics.timeWidth,
                                   horizontalPadding: metrics.timeWidth < 40 ? 1.5 : 2,
                                   verticalPadding: 2,
                                   isEditable: !(model.macroDisplayUsesEventRows && index == 0),
                                   helpText: model.macroDisplayUsesEventRows
                                       ? (index == 0
                                           ? "首条事件没有前序，间隔不参与编码"
                                           : (step.isDown == true ? "距上一条事件的时间：按下前等待" : "距上一条事件的时间：按住时长"))
                                       : "点击编辑") { newValue in
                        model.setMacroStepTime(step, delayBefore: newValue)
                    }
                    if !model.macroDisplayUsesEventRows {
                        MacroTimeField(value: step.hold,
                                       fontSize: metrics.timeFont,
                                       textWidth: metrics.timeTextWidth,
                                       totalWidth: metrics.timeWidth,
                                       horizontalPadding: metrics.timeWidth < 40 ? 1.5 : 2,
                                       verticalPadding: 2) { newValue in
                            model.setMacroStepTime(step, hold: newValue)
                        }
                    }

                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: metrics.handleIconSize, weight: .semibold))
                        .foregroundStyle(Color.secondary.opacity(0.55))
                        .frame(width: metrics.handleWidth, height: 16)

                    Image(systemName: "minus.circle.fill")
                        .font(.system(size: metrics.deleteIconSize))
                        .foregroundStyle(Color.secondary.opacity(0.5))
                        .frame(width: metrics.deleteWidth, height: 16)
                        .contentShape(Rectangle())
                        .onTapGesture { model.removeMacroStep(step) }
                }
                .padding(.horizontal, 2)
                .frame(maxWidth: .infinity, alignment: .leading)
                .frame(height: 16)
                .background(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(dragState.hoverIndex == index ? Color.gmAccent.opacity(0.10) : Color.clear)
                )
                .contentShape(Rectangle())
                .allowsHitTesting(!model.isRecordingMacro)
                .onDrag {
                    dragState.stepID = step.id
                    dragState.hoverIndex = index
                    return NSItemProvider(object: step.id.uuidString as NSString)
                } preview: {
                    Color.clear.frame(width: 1, height: 1)
                }
                .accessibilityLabel("第 \(index + 1) 步 \(model.macroStepName(step))，拖动整行调整顺序")
                .onDrop(of: [UTType.text],
                        delegate: MacroStepDropDelegate(targetIndex: index,
                                                        model: model,
                                                        dragState: dragState))
            } else {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: 16)
                    .contentShape(Rectangle())
                    .onDrop(of: [UTType.text],
                            delegate: MacroStepDropDelegate(targetIndex: index,
                                                            model: model,
                                                            dragState: dragState))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var remapEditor: some View {
        let k = model.selectedKey
        return VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 8) {
                Button {
                    model.startComboKeyCapture()
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: model.isCapturingComboKey ? "keyboard" : "scope")
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.gmAccent)
                        Text(model.isCapturingComboKey ? "请按下目标键" : remapTargetLabel)
                            .font(.system(size: 10.5))
                            .foregroundStyle(model.isCapturingComboKey ? Color.secondary : Color.primary)
                        if model.isCapturingComboKey {
                            Text("Esc 取消").font(.system(size: 9.5)).foregroundStyle(.tertiary)
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(model.isCapturingComboKey ? Color.gmAccent.opacity(0.08) : Color.primary.opacity(0.04))
                    )
                }
                .buttonStyle(.plain)
                .fixedSize(horizontal: true, vertical: false)
                .disabled(model.busy || !model.connected || k == nil)
                .opacity(k == nil ? 0.55 : 1)

                if model.isCapturingComboKey {
                    Button("改为点选") {
                        model.cancelComboKeyCapture()
                        model.showKeyPicker = true
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    Button("取消") { model.cancelComboKeyCapture() }
                        .buttonStyle(.borderless)
                        .controlSize(.mini)
                }

                Spacer(minLength: 8)

                Button("应用") {
                    if let k { model.applyPendingRemap(key: k) }
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .primary))
                .disabled(model.busy || !model.connected || k == nil || !canApplyPendingRemap)
                Button("禁用此键") {
                    if let k { model.disableKey(key: k) }
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .secondary))
                Button("恢复默认") {
                    if let k { model.applyRestore(key: k) }
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .secondary))
            }
            .frame(height: 26, alignment: .center)
            .disabled(model.busy || !model.connected)

            HStack(spacing: 5) {
                ForEach(modifierOptions, id: \.0) { item in
                    Button {
                        model.comboModifiers ^= item.1
                    } label: {
                        HStack(spacing: 4) {
                            Text(item.2)
                                .font(.system(size: 10.5, weight: .semibold))
                            Text(item.0)
                                .font(.system(size: 10))
                        }
                        .foregroundStyle(model.comboModifiers & item.1 != 0 ? Color.gmAccent : Color.primary.opacity(0.62))
                        .padding(.horizontal, 9)
                        .frame(height: 26)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(model.comboModifiers & item.1 != 0 ? Color.gmAccent.opacity(0.13) : Color.primary.opacity(0.045))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(model.comboModifiers & item.1 != 0 ? Color.gmAccent.opacity(0.55) : Color.clear, lineWidth: 1)
                        )
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .disabled(model.busy || !model.connected || k == nil)
            .opacity(k == nil ? 0.55 : 1)

            Divider().opacity(0.3)

            remapKeyPreview(k: k)

            Spacer(minLength: 0)
        }
    }

    private func remapKeyPreview(k: GMKey?) -> some View {
        let pendingTitle = pendingRemapPreviewTitle
        let resultTitle = pendingTitle ?? (k.map { model.assignmentTitle($0) } ?? "—")
        let resultAccent = pendingTitle != nil || (k.map { remapIsChanged($0) } ?? false)
        let statusText = pendingTitle != nil ? "待应用" : (k.map { remapStatusText($0) } ?? "未选中")
        let statusColor = pendingTitle != nil ? Color.gmAccent : (k.map { remapStatusColor($0) } ?? .secondary)
        return HStack(spacing: 14) {
            previewKeyCap(k.map { model.macKeyLabel($0) } ?? "—", caption: "原键", accent: false)

            Image(systemName: "arrow.right")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(Color.gmAccent.opacity(0.65))

            previewKeyCap(resultTitle,
                          caption: "映射结果",
                          accent: resultAccent)

            Spacer(minLength: 8)

            VStack(alignment: .trailing, spacing: 3) {
                Text(statusText)
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(statusColor)
                    .padding(.horizontal, 8)
                    .frame(height: 20)
                    .background(
                        Capsule()
                            .fill(statusColor.opacity(0.10))
                    )
                if pendingTitle != nil {
                    Text("按「应用」写入")
                        .font(.system(size: 9))
                        .foregroundStyle(.tertiary)
                }
            }
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.gmAccent.opacity(scheme == .dark ? 0.08 : 0.045))
                .overlay(
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .strokeBorder(scheme == .dark ? GMTheme.Dark.panelBorder : Color.white.opacity(0.7),
                                      lineWidth: 1)
                )
        )
        .opacity(k == nil ? 0.58 : 1)
    }

    private func previewKeyCap(_ text: String, caption: String, accent: Bool) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(caption)
                .font(.system(size: 8.5))
                .foregroundStyle(.tertiary)
            Text(text)
                .font(.system(size: 13, weight: .semibold, design: .rounded))
                .foregroundStyle(accent ? Color.gmAccent : Color.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.65)
                .frame(minWidth: 62, maxWidth: 150, minHeight: 38)
                .padding(.horizontal, 9)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(scheme == .dark ? GMTheme.Dark.keyFill : GMTheme.Light.keyTop)
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(accent ? Color.gmAccent.opacity(0.45)
                                                     : (scheme == .dark ? GMTheme.Dark.keyStroke
                                                                        : Color.primary.opacity(0.10)),
                                              lineWidth: 1)
                        )
                )
        }
    }

    private func remapIsChanged(_ k: GMKey) -> Bool {
        switch model.keyAssignments[k.id] {
        case .none, .some(.default): return false
        default: return true
        }
    }

    private func remapStatusText(_ k: GMKey) -> String {
        switch model.keyAssignments[k.id] {
        case .some(.disabled): return "已禁用"
        case .some(.remapped), .some(.modifier), .some(.combination): return "已改键"
        case .some(.media): return "多媒体"
        case .some(.macro): return "已指派宏"
        default: return "默认映射"
        }
    }

    private func remapStatusColor(_ k: GMKey) -> Color {
        switch model.keyAssignments[k.id] {
        case .some(.disabled): return .red
        case .some(.remapped), .some(.modifier), .some(.combination): return Color(red: 0.32, green: 0.52, blue: 0.82)
        case .some(.media): return Color(red: 0.30, green: 0.62, blue: 0.50)
        case .some(.macro): return Color(red: 0.82, green: 0.58, blue: 0.30)
        default: return .secondary
        }
    }

    private var mediaEditor: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Spacer(minLength: 8)
                Button("恢复默认") {
                    if let k = model.selectedKey { model.applyRestore(key: k) }
                }
                .buttonStyle(ConceptPillButtonStyle(kind: .secondary))
                .disabled(model.busy || !model.connected || model.selectedKey == nil)
                .opacity(model.selectedKey == nil ? 0 : 1)
                .disabled(model.busy || !model.connected || model.selectedKey == nil)
                .opacity(model.selectedKey == nil ? 0 : 1)
            }
            .frame(height: 24, alignment: .leading)

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 126), spacing: 8)], spacing: 8) {
                ForEach(GMRemapMedia.pickerItems) { item in
                    Button {
                        if let k = model.selectedKey {
                            model.applyMedia(key: k, usage: item.usage)
                        }
                    } label: {
                        VStack(spacing: 5) {
                            Image(systemName: item.symbol)
                                .font(.system(size: 16, weight: .regular))
                            Text(item.name)
                                .font(.system(size: 9.5))
                                .lineLimit(1)
                                .minimumScaleFactor(0.7)
                        }
                        .frame(maxWidth: .infinity)
                        .frame(height: 56)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(Color.primary.opacity(item.enabled ? 0.045 : 0.02))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Color.primary.opacity(0.055), lineWidth: 0.6)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(model.busy || !model.connected || !item.enabled || model.selectedKey == nil)
                    .opacity(model.selectedKey == nil ? 0.75 : (item.enabled ? 1 : 0.35))
                }
            }

            Spacer(minLength: 0)
        }
    }

    private var macroAssignedKeys: [GMKey] {
        GMKeyLayout.keys.filter {
            if case .macro(let n) = model.keyAssignments[$0.id] {
                return n == model.macroSlot + 1
            }
            return false
        }
    }

    private var modifierOptions: [(String, UInt8, String)] {
        [("Ctrl", 0x01, "⌃"), ("Shift", 0x02, "⇧"), ("Opt", 0x04, "⌥"), ("Cmd", 0x08, "⌘")]
    }

    private var selectedModifierSymbols: String {
        modifierOptions.reduce(into: "") { result, item in
            if model.comboModifiers & item.1 != 0 { result += item.2 }
        }
    }

    private var remapTargetLabel: String {
        guard let target = model.pendingRemapTargetKey else { return "选择目标键" }
        let prefix = model.comboModifiers == 0 ? "" : selectedModifierSymbols
        return "目标键：\(prefix)\(model.macKeyLabel(target))"
    }

    private var canApplyPendingRemap: Bool {
        guard let target = model.pendingRemapTargetKey else { return false }
        if model.comboModifiers == 0 {
            return target.id != model.selectedKey?.id
        }
        return GMKeyUsages.defaultUsage(led: target.led) != nil
    }

    private var pendingRemapPreviewTitle: String? {
        guard let target = model.pendingRemapTargetKey else { return nil }
        let prefix = model.comboModifiers == 0 ? "" : selectedModifierSymbols
        return "\(prefix)\(model.macKeyLabel(target))"
    }
}

/// 宏循环次数：可直接输入 1–255，也可以继续用右侧步进器微调。
/// 用 ObservableObject 保存编辑文本，避开当前 SwiftUI 宏插件对 @State 的兼容问题。
// MARK: - 辅助视图
private struct MacroLoopCountField: View {
    @Binding var value: Int
    @StateObject private var edit = MacroLoopCountState()
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 4) {
            if edit.isEditing {
                TextField("", text: $edit.text)
                    .textFieldStyle(.plain)
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .multilineTextAlignment(.center)
                    .frame(width: 32, height: 18)
                    .padding(.horizontal, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .focused($focused)
                    .onSubmit { endEdit() }
                    .onChange(of: focused) { isFocused in
                        if isFocused {
                            // 进入编辑时全选，直接打字即可覆盖旧次数。
                            DispatchQueue.main.async {
                                NSApp.sendAction(#selector(NSText.selectAll(_:)), to: nil, from: nil)
                            }
                        } else {
                            endEdit()
                        }
                    }
                    .onChange(of: edit.text) { newText in
                        apply(newText)
                    }
            } else {
                Text("\(value)")
                    .font(.system(size: 10.5, weight: .medium))
                    .monospacedDigit()
                    .frame(width: 32, height: 18)
                    .padding(.horizontal, 3)
                    .background(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .fill(Color.primary.opacity(0.045))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 5, style: .continuous)
                            .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
                    )
                    .contentShape(Rectangle())
                    .onTapGesture { beginEdit() }
                    .help("点击后输入 1–255 次，也可以用右侧加减")
            }

            Text("次")
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(.secondary)

            Stepper("", value: $value, in: 1...255)
                .labelsHidden()
                .controlSize(.mini)
                .help("循环次数 1–255")
        }
        .onChange(of: value) { newValue in
            // 步进器、切换宏槽等外部变化也要回填到编辑文本。
            if edit.isEditing, Int(edit.text) == newValue {
                return
            }
            edit.text = "\(newValue)"
        }
    }

    private func beginEdit() {
        edit.text = "\(value)"
        edit.isEditing = true
        DispatchQueue.main.async { focused = true }
    }

    private func endEdit() {
        guard edit.isEditing else { return }
        normalize()
        edit.isEditing = false
        focused = false
    }

    private func apply(_ text: String) {
        let filtered = text.filter(\.isNumber)
        if filtered != text {
            edit.text = filtered
            return
        }
        guard !filtered.isEmpty, let number = Int(filtered) else { return }

        let clamped = min(255, max(1, number))
        if clamped != number {
            edit.text = "\(clamped)"
        }
        if value != clamped {
            value = clamped
        }
    }

    private func normalize() {
        guard !edit.text.isEmpty, let number = Int(edit.text) else {
            edit.text = "\(value)"
            return
        }
        let clamped = min(255, max(1, number))
        edit.text = "\(clamped)"
        if value != clamped {
            value = clamped
        }
    }
}

// MARK: - 循环输入状态
private final class MacroLoopCountState: ObservableObject {
    @Published var isEditing = false
    @Published var text = ""
}
