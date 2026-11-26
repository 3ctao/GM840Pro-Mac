// SPDX-License-Identifier: MIT
import SwiftUI
import GM840Core

private final class MacroPartitionDraft: ObservableObject {
    @Published var heads: [Int]? = nil
}

/// 宏槽分区调整：像磁盘分区一样把相邻两个宏槽合成一条长宏。
/// 本窗口只编辑预览；点「保存」后才写回真实分区。
struct MacroPartitionSheet: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.dismiss) private var dismiss

    private let slotWidth: CGFloat = 52
    private let handleWidth: CGFloat = 20
    private let barWidth: CGFloat = 700

    /// nil 表示尚未进入预览；进入后与主界面分区解耦，只有保存才提交。
    @StateObject private var draft = MacroPartitionDraft()

    private struct PartitionGroup: Identifiable {
        let head: Int
        let slots: [Int]
        var id: Int { head }
    }

    private var heads: [Int] {
        draft.heads ?? model.macroMergedHeads
    }

    private var isDirty: Bool {
        heads != model.macroMergedHeads
    }

    private var groups: [PartitionGroup] {
        var result: [PartitionGroup] = []
        var index = 0
        while index < KeyboardModel.macroSlotCount {
            if heads.contains(index), index + 1 < KeyboardModel.macroSlotCount {
                result.append(PartitionGroup(head: index, slots: [index, index + 1]))
                index += 2
            } else {
                result.append(PartitionGroup(head: index, slots: [index]))
                index += 1
            }
        }
        return result
    }

    /// 已存在于真实分区、但在预览里被拆掉、且保存时需要清空的头槽。
    private var pendingClearHeads: [Int] {
        model.macroSplitClearHeads.filter { !heads.contains($0) }
    }

    private var pendingClearWarning: String? {
        let clears = pendingClearHeads
        guard !clears.isEmpty else { return nil }
        let names = clears.map { "宏 \($0 + 1) 与宏 \($0 + 2)" }.joined(separator: "、")
        return "\(names) 的宏超过 \(GMMacroHardware.maxRegionSteps) 步、含修饰键或无法单独放进独立槽；保存后会先清空这些宏，再应用分区。"
    }

    private var allSplitNeedsClear: Bool {
        !model.macroSplitClearHeads.isEmpty
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            Divider()
            previewBanner

            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    Text("宏槽分区")
                        .font(.system(size: 12, weight: .semibold))
                    Text("\(heads.count) 对合并")
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(heads.isEmpty ? Color.secondary : Color.gmAccent)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(
                            Capsule()
                                .fill(heads.isEmpty
                                      ? Color.primary.opacity(0.06)
                                      : Color.gmAccent.opacity(0.10))
                        )
                    Spacer()
                }

                partitionBar

                if let warning = pendingClearWarning {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(Color.red)
                        Text(warning)
                            .font(.system(size: 10.5))
                            .foregroundStyle(Color.red.opacity(0.85))
                            .fixedSize(horizontal: false, vertical: true)
                        Spacer()
                    }
                    .padding(.horizontal, 2)
                }

                HStack(spacing: 16) {
                    legendDot(color: .secondary, text: "独立槽 · 31 步")
                    legendDot(color: Color.gmAccent, text: "合并槽 · 42 步")
                    legendIcon("scissors", text: "剪刀拆分")
                    legendIcon("trash", text: "垃圾桶清拆")
                    legendIcon("link", text: "点链接合并")
                    Spacer()
                }
            }

            summary

            HStack(spacing: 10) {
                Button {
                    draft.heads = []
                } label: {
                    Label(allSplitNeedsClear ? "全部清拆" : "全部拆分",
                          systemImage: allSplitNeedsClear ? "trash" : "scissors")
                        .foregroundStyle(allSplitNeedsClear ? Color.red : Color.primary)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .disabled(heads.isEmpty || model.isRecordingMacro)
                .help(allSplitNeedsClear
                      ? "保存时会先清空超限宏，再把所有合并槽拆回独立槽"
                      : "把所有合并槽拆回独立槽，保存后生效")

                Text("最多同时 5 对；只允许相邻两槽合并，已合并的槽不能继续向外合并。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.tertiary)

                Spacer()

                Button {
                    if isDirty {
                        model.applyMacroPartition(heads)
                    }
                    dismiss()
                } label: {
                    Text("保存")
                        .font(.system(size: 12, weight: .semibold))
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.regular)
                .keyboardShortcut(.defaultAction)
                .disabled(model.isRecordingMacro)
                .help(isDirty ? "保存并应用当前预览分区" : "没有改动，关闭窗口")
            }
        }
        .padding(24)
        .frame(width: 780)
        .background(Color(nsColor: .windowBackgroundColor))
        .onAppear {
            if draft.heads == nil {
                draft.heads = model.macroMergedHeads
            }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                Text("调整宏槽分区")
                    .font(.system(size: 18, weight: .semibold))
                Text("预览模式：先在这里调整分区，点保存后才会真正应用。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button {
                dismiss()
            } label: {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 22, height: 22)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("关闭并放弃未保存的预览")
        }
    }

    private var previewBanner: some View {
        HStack(spacing: 8) {
            Image(systemName: "eye")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.gmAccent)
            Text("这只是预览；主界面和本机保存的分区不会改变，直到点「保存」。")
                .font(.system(size: 10.5))
                .foregroundStyle(.secondary)
            Spacer()
            Text(isDirty ? "未保存" : "与当前一致")
                .font(.system(size: 10, weight: .medium))
                .foregroundStyle(isDirty ? Color.orange : Color.secondary)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(
                    Capsule()
                        .fill((isDirty ? Color.orange : Color.primary).opacity(0.08))
                )
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.gmAccent.opacity(0.06))
        )
    }

    private var partitionBar: some View {
        HStack(spacing: 0) {
            ForEach(groups) { group in
                partitionGroup(group)
                if group.id != groups.last?.id {
                    mergeHandle(after: group)
                }
            }
        }
        .frame(width: barWidth, height: 82, alignment: .center)
        .padding(6)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.8)
        )
        .animation(.easeOut(duration: 0.16), value: heads)
    }

    private func partitionGroup(_ group: PartitionGroup) -> some View {
        let merged = group.slots.count == 2
        let selected = model.macroSlot == group.head
        return HStack(spacing: 0) {
            ForEach(group.slots, id: \.self) { slot in
                slotTile(slot, merged: merged)
                if slot != group.slots.last {
                    splitHandle(group: group)
                }
            }
        }
        .frame(width: merged ? slotWidth * 2 + handleWidth : slotWidth, height: 72)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(merged ? Color.gmAccent.opacity(0.07) : Color.clear)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(
                    selected
                        ? Color.gmAccent.opacity(0.9)
                        : (merged ? Color.gmAccent.opacity(0.28) : Color.clear),
                    lineWidth: selected ? 1.5 : 1
                )
        )
        .contentShape(Rectangle())
        .onTapGesture {
            // 已合并的区域整体选中；预览中新合并、尚未保存的组不改变主界面选择。
            if model.isMergedHead(group.head) || group.slots.count == 1 {
                model.macroSlot = group.head
            }
        }
    }

    private func slotTile(_ slot: Int, merged: Bool) -> some View {
        let selected = model.macroSlot == slot
        let count = model.macroDrafts.indices.contains(slot) ? model.macroDrafts[slot].steps.count : 0
        let capacity = merged ? KeyboardModel.macroMergedMaxSteps : GMMacroHardware.maxRegionSteps
        let overCapacity = count > capacity
        return VStack(spacing: 6) {
            Text("宏 \(slot + 1)")
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(merged ? Color.gmAccent : Color.primary)
            Text(count == 0 ? "空" : "\(count)/\(capacity)")
                .font(.system(size: 9.5, weight: .medium))
                .foregroundStyle(count == 0
                                 ? Color.secondary
                                 : (overCapacity ? Color.red
                                    : (merged ? Color.gmAccent : Color.secondary)))
                .monospacedDigit()
            Capsule()
                .fill(selected ? Color.gmAccent : Color.clear)
                .frame(width: 18, height: 2)
        }
        .frame(width: slotWidth, height: 72)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(merged ? Color.clear : Color.primary.opacity(0.055))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .strokeBorder(
                    selected ? Color.gmAccent.opacity(0.85) : Color.primary.opacity(merged ? 0 : 0.08),
                    lineWidth: selected ? 1.5 : 0.6
                )
        )
    }

    private func splitHandle(group: PartitionGroup) -> some View {
        let canSplit = !model.isRecordingMacro && heads.contains(group.head)
        let needsClear = model.isMergedHead(group.head) && model.macroSplitNeedsClear(head: group.head)
        let stepCount = model.macroDrafts.indices.contains(group.head)
            ? model.macroDrafts[group.head].steps.count : 0
        return Button {
            draft.heads = heads.filter { $0 != group.head }
        } label: {
            VStack(spacing: 3) {
                Image(systemName: needsClear ? "trash" : "scissors")
                    .font(.system(size: 10, weight: .semibold))
                Text(needsClear ? "清拆" : "拆")
                    .font(.system(size: 8, weight: .medium))
            }
            .foregroundStyle(needsClear ? Color.red : (canSplit ? Color.gmAccent : Color.secondary.opacity(0.5)))
            .frame(width: handleWidth, height: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canSplit)
        .help(needsClear
              ? "当前宏有 \(stepCount) 步；保存时会先清空当前宏，再拆回两个空槽"
              : "把宏 \(group.head + 1) 和宏 \(group.head + 2) 拆回独立槽，保存后生效")
        .overlay(alignment: .leading) {
            Rectangle()
                .fill(needsClear ? Color.red.opacity(0.35) : Color.gmAccent.opacity(0.18))
                .frame(width: 1, height: 46)
        }
    }

    private func mergeHandle(after group: PartitionGroup) -> some View {
        let head = group.head
        let canMerge = model.canMergeMacroSlots(head: head, in: heads)
        return Button {
            guard canMerge else { return }
            draft.heads = KeyboardModel.normalizeMergedHeads(heads + [head])
        } label: {
            VStack(spacing: 3) {
                Image(systemName: canMerge ? "link" : "lock.fill")
                    .font(.system(size: 10, weight: .semibold))
                Text(canMerge ? "合" : "锁")
                    .font(.system(size: 8, weight: .medium))
            }
            .foregroundStyle(canMerge ? Color.gmAccent : Color.secondary.opacity(0.5))
            .frame(width: handleWidth, height: 72)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!canMerge || model.isRecordingMacro)
        .help(mergeHelp(after: group, canMerge: canMerge))
    }

    private func mergeHelp(after group: PartitionGroup, canMerge: Bool) -> String {
        let head = group.head
        if canMerge {
            return "把宏 \(head + 1) 和宏 \(head + 2) 合并成一条长宏，保存后生效"
        }
        if heads.contains(head) {
            return "宏 \(head + 1) 已在合并分区里"
        }
        if head > 0, heads.contains(head - 1) {
            return "宏 \(head + 1) 是合并组的尾槽，不能单独合并"
        }
        if heads.contains(head + 1) || heads.contains(head + 2) {
            return "右侧宏槽已属于另一对合并，不能跨过去合并"
        }
        if model.macroDrafts.indices.contains(head + 1),
           !model.macroDrafts[head + 1].steps.isEmpty {
            return "宏 \(head + 2) 不是空槽，先清空它才能合并"
        }
        return "当前两个槽不能合并"
    }

    private func legendDot(color: Color, text: String) -> some View {
        HStack(spacing: 5) {
            Circle().fill(color).frame(width: 6, height: 6)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private func legendIcon(_ icon: String, text: String) -> some View {
        HStack(spacing: 5) {
            Image(systemName: icon)
                .font(.system(size: 9, weight: .semibold))
                .foregroundStyle(Color.gmAccent)
            Text(text)
                .font(.system(size: 10))
                .foregroundStyle(.secondary)
        }
    }

    private var summary: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "info.circle")
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(Color.gmAccent)
                .padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(model.macroPartitionSummary(for: heads))
                    .font(.system(size: 11.5, weight: .medium))
                Text(isDirty
                     ? "以上是预览摘要；点「保存」后才会应用到主界面、容量与本机分区。"
                     : "当前没有未保存改动；点「保存」只会关闭窗口。")
                    .font(.system(size: 10.5))
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                .fill(Color.primary.opacity(0.035))
        )
    }
}
