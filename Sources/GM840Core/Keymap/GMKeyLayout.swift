// SPDX-License-Identifier: MIT
// GM840 Pro 84 键布局，坐标与 LED 索引按官方驱动布局整理
public struct GMKey: Identifiable {
    public let id: Int            // K1..K84
    public let name: String
    public let scancode: UInt16   // USB HID 扫描码
    public let led: Int           // LED 索引 0-95（列优先）
    public let x1: Int, y1: Int, x2: Int, y2: Int  // 驱动 UI 坐标
    public var id_num: Int { id }
}

public enum GMKeyLayout {
    public static let keys: [GMKey] = [
        GMKey(id: 1, name: "K1", scancode: 0x001B, led: 0, x1: 14, y1: 12, x2: 40, y2: 42),
        GMKey(id: 2, name: "K2", scancode: 0x0070, led: 6, x1: 59, y1: 12, x2: 85, y2: 42),
        GMKey(id: 3, name: "K3", scancode: 0x0071, led: 12, x1: 103, y1: 12, x2: 129, y2: 42),
        GMKey(id: 4, name: "K4", scancode: 0x0072, led: 18, x1: 147, y1: 12, x2: 173, y2: 42),
        GMKey(id: 5, name: "K5", scancode: 0x0073, led: 24, x1: 192, y1: 12, x2: 218, y2: 42),
        GMKey(id: 6, name: "K6", scancode: 0x0074, led: 30, x1: 238, y1: 13, x2: 264, y2: 43),
        GMKey(id: 7, name: "K7", scancode: 0x0075, led: 36, x1: 280, y1: 13, x2: 306, y2: 43),
        GMKey(id: 8, name: "K8", scancode: 0x0076, led: 42, x1: 326, y1: 13, x2: 352, y2: 43),
        GMKey(id: 9, name: "K9", scancode: 0x0077, led: 48, x1: 371, y1: 13, x2: 397, y2: 43),
        GMKey(id: 10, name: "K10", scancode: 0x0078, led: 54, x1: 415, y1: 14, x2: 441, y2: 44),
        GMKey(id: 11, name: "K11", scancode: 0x0079, led: 60, x1: 456, y1: 14, x2: 482, y2: 44),
        GMKey(id: 12, name: "K12", scancode: 0x007A, led: 66, x1: 500, y1: 14, x2: 526, y2: 44),
        GMKey(id: 13, name: "K13", scancode: 0x007B, led: 72, x1: 550, y1: 14, x2: 576, y2: 44),
        GMKey(id: 14, name: "K14", scancode: 0x002C, led: 78, x1: 592, y1: 12, x2: 618, y2: 42),
        GMKey(id: 15, name: "K15", scancode: 0x0091, led: 84, x1: 637, y1: 12, x2: 663, y2: 42),
        GMKey(id: 16, name: "K16", scancode: 0x00C0, led: 1, x1: 13, y1: 57, x2: 39, y2: 87),
        GMKey(id: 17, name: "K17", scancode: 0x0031, led: 7, x1: 57, y1: 57, x2: 83, y2: 87),
        GMKey(id: 18, name: "K18", scancode: 0x0032, led: 13, x1: 103, y1: 57, x2: 129, y2: 87),
        GMKey(id: 19, name: "K19", scancode: 0x0033, led: 19, x1: 147, y1: 57, x2: 173, y2: 87),
        GMKey(id: 20, name: "K20", scancode: 0x0034, led: 25, x1: 190, y1: 57, x2: 216, y2: 87),
        GMKey(id: 21, name: "K21", scancode: 0x0035, led: 31, x1: 235, y1: 57, x2: 261, y2: 87),
        GMKey(id: 22, name: "K22", scancode: 0x0036, led: 37, x1: 280, y1: 58, x2: 306, y2: 88),
        GMKey(id: 23, name: "K23", scancode: 0x0037, led: 43, x1: 325, y1: 58, x2: 351, y2: 88),
        GMKey(id: 24, name: "K24", scancode: 0x0038, led: 49, x1: 366, y1: 58, x2: 392, y2: 88),
        GMKey(id: 25, name: "K25", scancode: 0x0039, led: 55, x1: 411, y1: 58, x2: 437, y2: 88),
        GMKey(id: 26, name: "K26", scancode: 0x0030, led: 61, x1: 457, y1: 58, x2: 483, y2: 88),
        GMKey(id: 27, name: "K27", scancode: 0x00BD, led: 67, x1: 501, y1: 58, x2: 527, y2: 88),
        GMKey(id: 28, name: "K28", scancode: 0x00BB, led: 73, x1: 546, y1: 58, x2: 572, y2: 88),
        GMKey(id: 29, name: "K29", scancode: 0x0008, led: 79, x1: 592, y1: 56, x2: 663, y2: 86),
        GMKey(id: 30, name: "K30", scancode: 0x0024, led: 91, x1: 681, y1: 56, x2: 707, y2: 86),
        GMKey(id: 31, name: "K31", scancode: 0x0021, led: 92, x1: 681, y1: 99, x2: 707, y2: 129),
        GMKey(id: 32, name: "K32", scancode: 0x0009, led: 2, x1: 13, y1: 101, x2: 62, y2: 131),
        GMKey(id: 33, name: "K33", scancode: 0x0051, led: 8, x1: 82, y1: 100, x2: 108, y2: 130),
        GMKey(id: 34, name: "K34", scancode: 0x0057, led: 14, x1: 126, y1: 101, x2: 152, y2: 131),
        GMKey(id: 35, name: "K35", scancode: 0x0045, led: 20, x1: 170, y1: 101, x2: 196, y2: 131),
        GMKey(id: 36, name: "K36", scancode: 0x0052, led: 26, x1: 215, y1: 101, x2: 241, y2: 131),
        GMKey(id: 37, name: "K37", scancode: 0x0054, led: 32, x1: 259, y1: 101, x2: 285, y2: 131),
        GMKey(id: 38, name: "K38", scancode: 0x0059, led: 38, x1: 301, y1: 101, x2: 327, y2: 131),
        GMKey(id: 39, name: "K39", scancode: 0x0055, led: 44, x1: 346, y1: 101, x2: 372, y2: 131),
        GMKey(id: 40, name: "K40", scancode: 0x0049, led: 50, x1: 391, y1: 101, x2: 417, y2: 131),
        GMKey(id: 41, name: "K41", scancode: 0x004F, led: 56, x1: 436, y1: 101, x2: 462, y2: 131),
        GMKey(id: 42, name: "K42", scancode: 0x0050, led: 62, x1: 481, y1: 101, x2: 507, y2: 131),
        GMKey(id: 43, name: "K43", scancode: 0x00DB, led: 68, x1: 525, y1: 101, x2: 551, y2: 131),
        GMKey(id: 44, name: "K44", scancode: 0x00DD, led: 74, x1: 570, y1: 101, x2: 596, y2: 131),
        GMKey(id: 45, name: "K45", scancode: 0x00DC, led: 80, x1: 613, y1: 101, x2: 665, y2: 131),
        GMKey(id: 46, name: "K46", scancode: 0x002E, led: 90, x1: 680, y1: 13, x2: 706, y2: 43),
        GMKey(id: 47, name: "K47", scancode: 0x0023, led: 94, x1: 680, y1: 189, x2: 706, y2: 219),
        GMKey(id: 48, name: "K48", scancode: 0x0022, led: 93, x1: 681, y1: 145, x2: 707, y2: 175),
        GMKey(id: 49, name: "K49", scancode: 0x0014, led: 3, x1: 15, y1: 143, x2: 73, y2: 173),
        GMKey(id: 50, name: "K50", scancode: 0x0041, led: 9, x1: 92, y1: 146, x2: 118, y2: 176),
        GMKey(id: 51, name: "K51", scancode: 0x0053, led: 15, x1: 136, y1: 146, x2: 162, y2: 176),
        GMKey(id: 52, name: "K52", scancode: 0x0044, led: 21, x1: 180, y1: 146, x2: 206, y2: 176),
        GMKey(id: 53, name: "K53", scancode: 0x0046, led: 27, x1: 224, y1: 146, x2: 250, y2: 176),
        GMKey(id: 54, name: "K54", scancode: 0x0047, led: 33, x1: 269, y1: 146, x2: 295, y2: 176),
        GMKey(id: 55, name: "K55", scancode: 0x0048, led: 39, x1: 314, y1: 145, x2: 340, y2: 175),
        GMKey(id: 56, name: "K56", scancode: 0x004A, led: 45, x1: 358, y1: 145, x2: 384, y2: 175),
        GMKey(id: 57, name: "K57", scancode: 0x004B, led: 51, x1: 403, y1: 144, x2: 429, y2: 174),
        GMKey(id: 58, name: "K58", scancode: 0x004C, led: 57, x1: 447, y1: 146, x2: 473, y2: 176),
        GMKey(id: 59, name: "K59", scancode: 0x00BA, led: 63, x1: 491, y1: 145, x2: 517, y2: 175),
        GMKey(id: 60, name: "K60", scancode: 0x00DE, led: 69, x1: 536, y1: 145, x2: 562, y2: 175),
        GMKey(id: 61, name: "K61", scancode: 0x000D, led: 81, x1: 580, y1: 145, x2: 663, y2: 175),
        GMKey(id: 62, name: "K62", scancode: 0x00A0, led: 4, x1: 14, y1: 187, x2: 96, y2: 217),
        GMKey(id: 63, name: "K63", scancode: 0x005A, led: 10, x1: 114, y1: 189, x2: 140, y2: 219),
        GMKey(id: 64, name: "K64", scancode: 0x0058, led: 16, x1: 158, y1: 189, x2: 184, y2: 219),
        GMKey(id: 65, name: "K65", scancode: 0x0043, led: 22, x1: 202, y1: 189, x2: 228, y2: 219),
        GMKey(id: 66, name: "K66", scancode: 0x0056, led: 28, x1: 247, y1: 189, x2: 273, y2: 219),
        GMKey(id: 67, name: "K67", scancode: 0x0042, led: 34, x1: 292, y1: 189, x2: 318, y2: 219),
        GMKey(id: 68, name: "K68", scancode: 0x004E, led: 40, x1: 336, y1: 189, x2: 362, y2: 219),
        GMKey(id: 69, name: "K69", scancode: 0x004D, led: 46, x1: 380, y1: 189, x2: 406, y2: 219),
        GMKey(id: 70, name: "K70", scancode: 0x00BC, led: 52, x1: 424, y1: 189, x2: 450, y2: 219),
        GMKey(id: 71, name: "K71", scancode: 0x00BE, led: 58, x1: 469, y1: 189, x2: 495, y2: 219),
        GMKey(id: 72, name: "K72", scancode: 0x00BF, led: 64, x1: 514, y1: 189, x2: 540, y2: 219),
        GMKey(id: 73, name: "K73", scancode: 0x00A1, led: 82, x1: 559, y1: 189, x2: 617, y2: 219),
        GMKey(id: 74, name: "K74", scancode: 0x0026, led: 88, x1: 636, y1: 190, x2: 662, y2: 220),
        GMKey(id: 75, name: "K75", scancode: 0x00A2, led: 5, x1: 14, y1: 232, x2: 50, y2: 262),
        GMKey(id: 76, name: "K76", scancode: 0x005B, led: 11, x1: 71, y1: 232, x2: 107, y2: 262),
        GMKey(id: 77, name: "K77", scancode: 0x00A4, led: 17, x1: 126, y1: 233, x2: 162, y2: 263),
        GMKey(id: 78, name: "K78", scancode: 0x0020, led: 35, x1: 183, y1: 234, x2: 438, y2: 264),
        GMKey(id: 79, name: "K79", scancode: 0x00A5, led: 53, x1: 457, y1: 234, x2: 483, y2: 264),
        GMKey(id: 80, name: "K80", scancode: 0x00FA, led: 65, x1: 548, y1: 234, x2: 574, y2: 264),
        GMKey(id: 81, name: "K81", scancode: 0x00A3, led: 59, x1: 503, y1: 234, x2: 529, y2: 264),
        GMKey(id: 82, name: "K82", scancode: 0x0025, led: 83, x1: 591, y1: 233, x2: 617, y2: 263),
        GMKey(id: 83, name: "K83", scancode: 0x0028, led: 89, x1: 636, y1: 233, x2: 662, y2: 263),
        GMKey(id: 84, name: "K84", scancode: 0x0027, led: 95, x1: 679, y1: 233, x2: 705, y2: 263),
    ]

    /// LED 索引 → 键（用于逐键颜色/改键寻址）
    public static let byLed: [Int: GMKey] = {
        var m: [Int: GMKey] = [:]
        for k in keys { m[k.led] = k }
        return m
    }()
}
