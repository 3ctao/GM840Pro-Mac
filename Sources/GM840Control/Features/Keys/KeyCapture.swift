// SPDX-License-Identifier: MIT
import AppKit

/// macOS 虚拟键码 → Windows 虚拟键码（GMKeyLayout 的 scancode 存的是 Windows VK）
enum VKKeyMap {
    static func vk(for code: UInt16) -> UInt16? {
        switch code {
        case 0: return 0x41      // A
        case 1: return 0x53      // S
        case 2: return 0x44      // D
        case 3: return 0x46      // F
        case 4: return 0x48      // H
        case 5: return 0x47      // G
        case 6: return 0x5A      // Z
        case 7: return 0x58      // X
        case 8: return 0x43      // C
        case 9: return 0x56      // V
        case 11: return 0x42     // B
        case 12: return 0x51     // Q
        case 13: return 0x57     // W
        case 14: return 0x45     // E
        case 15: return 0x52     // R
        case 16: return 0x59     // Y
        case 17: return 0x54     // T
        case 18: return 0x31     // 1
        case 19: return 0x32     // 2
        case 20: return 0x33     // 3
        case 21: return 0x34     // 4
        case 22: return 0x36     // 6
        case 23: return 0x35     // 5
        case 24: return 0xBB     // =
        case 25: return 0x39     // 9
        case 26: return 0x37     // 7
        case 27: return 0xBD     // -
        case 28: return 0x38     // 8
        case 29: return 0x30     // 0
        case 30: return 0xDD     // ]
        case 31: return 0x4F     // O
        case 32: return 0x55     // U
        case 33: return 0xDB     // [
        case 34: return 0x49     // I
        case 35: return 0x50     // P
        case 36: return 0x0D     // Return
        case 37: return 0x4C     // L
        case 38: return 0x4A     // J
        case 39: return 0xDE     // '
        case 40: return 0x4B     // K
        case 41: return 0xBA     // ;
        case 42: return 0xDC     // \
        case 43: return 0xBC     // ,
        case 44: return 0xBF     // /
        case 45: return 0x4E     // N
        case 46: return 0x4D     // M
        case 47: return 0xBE     // .
        case 48: return 0x09     // Tab
        case 49: return 0x20     // Space
        case 50: return 0xC0     // `
        case 51: return 0x08     // Backspace
        case 53: return 0x1B     // Esc
        case 55: return 0xA4     // 左 Cmd（物理左 Alt/cmd 键）
        case 54: return 0xA5     // 右 Cmd（物理右 Alt/cmd 键）
        case 56: return 0xA0     // 左 Shift
        case 57: return 0x14     // CapsLock
        case 58: return 0x5B     // 左 Opt（物理左 Win/opt 键）
        case 59: return 0xA2     // 左 Ctrl
        case 60: return 0xA1     // 右 Shift
        // 这把 84 键没有独立的右 Opt，61 不映射
        case 62: return 0xA3     // 右 Ctrl
        case 63: return 0xFA     // Fn
        case 96: return 0x74     // F5
        case 97: return 0x75     // F6
        case 98: return 0x76     // F7
        case 99: return 0x72     // F3
        case 100: return 0x77    // F8
        case 101: return 0x78    // F9
        case 103: return 0x7A    // F11
        case 105: return 0x2C    // F13 位置：这把键盘的 PrtSc
        case 107: return 0x91    // F14 位置：这把键盘的 ScrLk
        case 109: return 0x79    // F10
        case 111: return 0x7B    // F12
        case 114: return 0x2D    // Insert
        case 115: return 0x24    // Home
        case 116: return 0x21    // PageUp
        case 117: return 0x2E    // Delete
        case 118: return 0x73    // F4
        case 119: return 0x23    // End
        case 120: return 0x71    // F2
        case 121: return 0x22    // PageDown
        case 122: return 0x70    // F1
        case 123: return 0x25    // ←
        case 124: return 0x27    // →
        case 125: return 0x28    // ↓
        case 126: return 0x26    // ↑
        default: return nil
        }
    }
}

/// 改键“按键盘选目标”的本地事件监听（App 在前台时可用，无需输入监控授权）
final class KeyCaptureMonitor {
    static let shared = KeyCaptureMonitor()
    private var monitor: Any?

    func start(handler: @escaping (UInt16, Bool, Bool) -> Bool) {
        stop()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            let isModifier = event.type == .flagsChanged
            let pressed: Bool
            switch event.keyCode {
            case 56, 60: pressed = event.modifierFlags.contains(.shift)
            case 59, 62: pressed = event.modifierFlags.contains(.control)
            case 58, 61: pressed = event.modifierFlags.contains(.option)
            case 55, 54: pressed = event.modifierFlags.contains(.command)
            case 57: pressed = event.modifierFlags.contains(.capsLock)
            case 63: pressed = event.modifierFlags.contains(.function)
            default: pressed = true
            }
            return handler(event.keyCode, isModifier, pressed) ? nil : event
        }
    }

    func stop() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }
}
