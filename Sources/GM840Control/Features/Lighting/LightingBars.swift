// SPDX-License-Identifier: MIT
import SwiftUI
import AppKit
import GM840Core

struct SnailGlyph: View {
    let color: Color

    var body: some View {
        Canvas { context, size in
            let w = size.width
            let h = size.height
            let line = max(1.0, min(w, h) / 16)

            var bodyPath = Path()
            bodyPath.move(to: CGPoint(x: w * 0.08, y: h * 0.72))
            bodyPath.addCurve(to: CGPoint(x: w * 0.88, y: h * 0.70),
                              control1: CGPoint(x: w * 0.30, y: h * 0.86),
                              control2: CGPoint(x: w * 0.68, y: h * 0.86))
            context.stroke(bodyPath, with: .color(color), lineWidth: line)

            var neck = Path()
            neck.move(to: CGPoint(x: w * 0.82, y: h * 0.72))
            neck.addCurve(to: CGPoint(x: w * 0.92, y: h * 0.34),
                          control1: CGPoint(x: w * 0.94, y: h * 0.60),
                          control2: CGPoint(x: w * 0.94, y: h * 0.46))
            context.stroke(neck, with: .color(color), lineWidth: line)

            var antenna = Path()
            antenna.move(to: CGPoint(x: w * 0.92, y: h * 0.34))
            antenna.addLine(to: CGPoint(x: w * 0.96, y: h * 0.18))
            context.stroke(antenna, with: .color(color), lineWidth: line * 0.85)
            context.fill(
                Path(ellipseIn: CGRect(x: w * 0.94, y: h * 0.13, width: line * 1.6, height: line * 1.6)),
                with: .color(color)
            )

            let center = CGPoint(x: w * 0.46, y: h * 0.46)
            var spiral = Path()
            for i in 0...72 {
                let t = Double(i) / 72
                let angle = t * Double.pi * 4.6
                let radius = CGFloat(w * 0.28) * CGFloat(1 - 0.62 * t)
                let point = CGPoint(x: center.x + CGFloat(cos(angle)) * radius,
                                    y: center.y + CGFloat(sin(angle)) * radius)
                if i == 0 { spiral.move(to: point) } else { spiral.addLine(to: point) }
            }
            context.stroke(spiral, with: .color(color), lineWidth: line * 0.95)
        }
        .frame(width: 20, height: 20)
        .accessibilityHidden(true)
    }
}

struct SpeedLevelBar: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme

    private var enabled: Bool { model.connected && !model.busy }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fill = model.speedPreview ?? (5 - model.state.colorIndex)
            HStack(spacing: 1) {
                ForEach(1...5, id: \.self) { level in
                    Rectangle()
                        .fill(level <= fill
                            ? (scheme == .dark ? GMTheme.Dark.accentSoft : Color.gmAccent)
                            : (scheme == .dark ? GMTheme.Dark.track : Color.primary.opacity(0.07)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                    .strokeBorder(scheme == .dark ? GMTheme.Dark.controlBorder
                                                  : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard enabled else { return }
                        let level = level(at: value.location.x, width: width)
                        if model.speedPreview != level {
                            model.speedPreview = level
                        }
                    }
                    .onEnded { value in
                        guard enabled else {
                            model.speedPreview = nil
                            return
                        }
                        let level = level(at: value.location.x, width: width)
                        model.speedPreview = nil
                        if level != (5 - model.state.colorIndex) {
                            model.applySpeed(level)
                        }
                    }
            )
            .help("点击或拖动调节速度，按 1–5 档吸附")
            .accessibilityLabel("速度")
            .accessibilityValue("\(fill)/5")
        }
        .frame(width: 200, height: 22)
        .opacity(enabled ? 1 : 0.5)
        .allowsHitTesting(enabled)
    }

    private func level(at x: CGFloat, width: CGFloat) -> Int {
        let clamped = min(max(x, 0), width - 0.001)
        return min(5, max(1, Int(floor(clamped / (width / 5))) + 1))
    }
}

struct BrightnessLevelBar: View {
    @EnvironmentObject var model: KeyboardModel
    @Environment(\.colorScheme) private var scheme

    private var enabled: Bool { model.connected && !model.busy }

    var body: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fill = model.brightnessPreview ?? model.state.brightness
            HStack(spacing: 1) {
                ForEach(1...5, id: \.self) { level in
                    Rectangle()
                        .fill(level <= fill
                            ? (scheme == .dark ? GMTheme.Dark.accentSoft : Color.gmAccent)
                            : (scheme == .dark ? GMTheme.Dark.track : Color.primary.opacity(0.07)))
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: DS.controlRadius, style: .continuous)
                    .strokeBorder(scheme == .dark ? GMTheme.Dark.controlBorder
                                                  : Color.primary.opacity(0.08), lineWidth: 1)
            )
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0, coordinateSpace: .local)
                    .onChanged { value in
                        guard enabled else { return }
                        let level = level(at: value.location.x, width: width)
                        if model.brightnessPreview != level {
                            model.brightnessPreview = level
                        }
                    }
                    .onEnded { value in
                        guard enabled else {
                            model.brightnessPreview = nil
                            return
                        }
                        let level = level(at: value.location.x, width: width)
                        model.brightnessPreview = nil
                        if level != model.state.brightness {
                            model.applyBrightness(level)
                        }
                    }
            )
            .help("点击或拖动调节亮度，按 1–5 档吸附")
            .accessibilityLabel("亮度")
            .accessibilityValue("\(fill)/5")
        }
        .frame(width: 200, height: 22)
        .opacity(enabled ? 1 : 0.5)
        .allowsHitTesting(enabled)
    }

    private func level(at x: CGFloat, width: CGFloat) -> Int {
        let clamped = min(max(x, 0), width - 0.001)
        return min(5, max(1, Int(floor(clamped / (width / 5))) + 1))
    }
}
