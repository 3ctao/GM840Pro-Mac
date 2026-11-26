// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

struct ModeDetectionView: View {
    @EnvironmentObject var model: KeyboardModel

    private var probeKey: GMKey? {
        GMKeyLayout.keys.first(where: { $0.id == 76 })
    }

    private var probeIsRemapped: Bool {
        guard let k = probeKey, let current = model.keyAssignments[k.id] else { return false }
        let factory = GMKeyAssignmentDecode.decode(GM840Protocol.factoryKeymap, led: k.led)
        return current != factory
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("检测键盘模式")
                    .font(.system(size: 16, weight: .semibold))
                Spacer()
                Button {
                    model.showModeDetection = false
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("关闭")
            }

            VStack(alignment: .leading, spacing: 5) {
                Text("请按键盘左下角第二颗键：键帽上写着 Win，下方小字是 opt。")
                    .font(.system(size: 12.5))
                Text("驱动只读取 macOS 实际收到的键码，不依赖软件改键表。")
                    .font(.system(size: 11))
                    .foregroundStyle(.secondary)
            }

            if probeIsRemapped {
                Label("左侧 Win 键已被改键，检测结果可能不准；请先恢复该键默认。",
                      systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(.orange)
            }

            VStack(alignment: .leading, spacing: 6) {
                if let result = model.modeDetectionResult {
                    HStack(spacing: 8) {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(Color.green)
                        Text(result)
                            .font(.system(size: 18, weight: .semibold))
                    }
                    Text(model.modeDetectionDetail ?? "")
                        .font(.system(size: 11.5))
                        .foregroundStyle(.secondary)
                } else {
                    HStack(spacing: 8) {
                        ProgressView().controlSize(.small)
                        Text(model.modeDetectionDetail ?? "等待按键…")
                            .font(.system(size: 12))
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(12)
            .background(
                RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                    .fill(Color.primary.opacity(0.055))
            )

            HStack {
                Button("重新检测") { model.startModeDetection() }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                Spacer()
                Button("关闭") { model.showModeDetection = false }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }
        }
        .padding(18)
        .frame(width: 420)
        .onAppear { model.startModeDetection() }
        .onDisappear { model.stopModeDetection() }
    }
}
