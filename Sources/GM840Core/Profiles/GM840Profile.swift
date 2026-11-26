// SPDX-License-Identifier: MIT
import Foundation

/// 键盘配置快照（本地 JSON 存储；后续协议补全时扩展改键与宏）
public struct GM840Profile: Codable, Identifiable, Equatable {
    public var id: UUID
    public var name: String
    public var date: Date
    /// 界面灯效编号（1-20）
    public var effect: Int
    /// 亮度 0-5
    public var brightness: Int
    /// 颜色 0-4
    public var color: Int
    /// 逐键颜色：keyId (K1..K84) → [R, G, B]
    public var perKeyColors: [Int: [Int]]
    /// 灯光速度字节（0-4；老配置没有这个字段时为 nil）
    public var speed: Int?
    /// 当前灯效 RGB（0-255；老配置没有这个字段时为 nil）
    public var rgb: [Int]?
    /// 键盘键位整表（504B，包含改键/组合键/宏；老配置没有这个字段时为 nil）
    public var keymap: [UInt8]?
    /// 宏草稿的 JSON 快照（由 App 层编码；核心层不依赖 UI 的 MacroDraft 类型）。
    /// 老配置没有这个字段时为 nil，加载时保持键盘现有宏不动。
    public var macroDraftsJSON: Data?
    /// 宏槽分区（0–8 的头槽数组）；老配置没有这个字段时为 nil。
    public var macroMergedHeads: [Int]?

    public init(id: UUID = UUID(), name: String, date: Date = Date(),
                effect: Int, brightness: Int, color: Int,
                perKeyColors: [Int: [Int]] = [:],
                speed: Int? = nil,
                rgb: [Int]? = nil,
                keymap: [UInt8]? = nil,
                macroDraftsJSON: Data? = nil,
                macroMergedHeads: [Int]? = nil) {
        self.id = id
        self.name = name
        self.date = date
        self.effect = effect
        self.brightness = brightness
        self.color = color
        self.perKeyColors = perKeyColors
        self.speed = speed
        self.rgb = rgb
        self.keymap = keymap
        self.macroDraftsJSON = macroDraftsJSON
        self.macroMergedHeads = macroMergedHeads
    }
}

/// 配置文件的本地存储（Application Support/GM840Control/profiles）
public final class GMProfileStore {
    public static let shared = GMProfileStore()

    public var directory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return base.appendingPathComponent("GM840Control/profiles", isDirectory: true)
    }

    public init() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    public func list() -> [GM840Profile] {
        guard let files = try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return [] }
        var out: [GM840Profile] = []
        for f in files where f.pathExtension == "json" {
            if let data = try? Data(contentsOf: f), let p = try? JSONDecoder().decode(GM840Profile.self, from: data) {
                out.append(p)
            }
        }
        return out.sorted { $0.date > $1.date }
    }

    public func save(_ profile: GM840Profile) {
        let url = directory.appendingPathComponent("\(profile.id.uuidString).json")
        if let data = try? JSONEncoder().encode(profile) {
            // 原子写：写到临时文件再替换，避免保存中途退出留下半个 JSON。
            try? data.write(to: url, options: .atomic)
        }
    }

    public func delete(id: UUID) {
        let url = directory.appendingPathComponent("\(id.uuidString).json")
        try? FileManager.default.removeItem(at: url)
    }

    /// 只改本机 JSON 里的显示名，不触碰键盘，也不改保存时间/排序。
    @discardableResult
    public func rename(id: UUID, to newName: String) -> Bool {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let url = directory.appendingPathComponent("\(id.uuidString).json")
        guard let data = try? Data(contentsOf: url),
              var profile = try? JSONDecoder().decode(GM840Profile.self, from: data) else {
            return false
        }
        profile.name = trimmed
        save(profile)
        return true
    }
}
