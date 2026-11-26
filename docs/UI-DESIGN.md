# GM840 Pro 灯控 — UI 设计规范

> 状态：已学习并沉淀，当前 UI 已按本规范落地。  
> 目标不是重做视觉，而是把现有“macOS 系统设置风”做扎实：像原生工具、信息密度高但不挤、键盘和灯效是主角。

## 1. 学习来源与取舍

已读并提炼：

- `Wholiver/swiftui-design-skill`：SwiftUI 视觉设计、反 AI 味、6 条设计原则、5 维评审。
- `rshankras/claude-code-apple-skills` 的 `design` 分支：Liquid Glass、动画、SF Symbols、排版、design-system。
- `leny/macos-design-guidelines-skill`：macOS 窗口、工具栏、侧边栏的精确尺寸。
- `ceorkm/macos-design-skill`：原生桌面工具感、红绿灯、明暗模式、交互反馈。

不照搬的部分：

- 不把主标题换成 New York 衬线。工具类 App 用 SF Pro 更稳，衬线会变成“内容型 App”。
- 不换暖米色背景 + 珊瑚色强调。现有系统色 + 系统强调色才是 macOS 设置风。
- 不给内容卡片加 `.glassEffect()`。Apple 的规则是玻璃属于导航层（工具栏、浮层），不属于内容层；滚动列表里加玻璃还会掉帧。
- 不把 Wholiver 的 44×44pt 触控目标直接套到 Mac。macOS 用的是指针精度，默认按钮 28pt 高、输入框 28pt 高更合适。
- 不为了“8pt 网格”把 14pt 顶边距机械改成 16pt。macOS 原生尺寸本来就有 14/20/6/12 这套节奏，光学平衡优先。

## 2. 现有设计系统基线

现有 `DesignSystem.swift` 已有正确的骨架，保留：

| Token | 当前值 | 评价 |
|---|---:|---|
| 卡片圆角 | 12pt | 合适，继续用 |
| 控件圆角 | 8pt | 合适，继续用 |
| 键帽圆角 | 5pt | 合适，键帽独立物理隐喻 |
| 图例圆点 | 2pt | 合适 |
| 卡片内边距 | 14pt | 光学上合适，不强行改 16 |
| 区块间距 | 14pt | 在 12–16 区间内，保留 |

需要补齐的 token：

```swift
enum DS {
    // Spacing（4pt 半格，常用 8/12/16/20/24）
    static let s1: CGFloat = 4
    static let s2: CGFloat = 8
    static let s3: CGFloat = 12
    static let s4: CGFloat = 16
    static let s5: CGFloat = 20
    static let s6: CGFloat = 24

    // Type（macOS 紧凑字号）
    static let title = Font.system(size: 15, weight: .semibold)
    static let section = Font.system(size: 13, weight: .semibold)
    static let body = Font.system(size: 12)
    static let caption = Font.system(size: 11)
    static let mono = Font.system(size: 10.5, design: .monospaced)

    // Semantic color（不要散落 Color.primary.opacity）
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let separator = Color.primary.opacity(0.08)
    static let hover = Color.primary.opacity(0.06)
    static let pressed = Color.primary.opacity(0.10)
    static let success = Color(nsColor: .systemGreen)
    static let warning = Color(nsColor: .systemOrange)
    static let danger = Color(nsColor: .systemRed)
}
```

注意：现有 12.5pt、10.5pt 属于光学微调，不必全部消灭；新增代码优先走 token，旧代码在改到哪块时顺手统一。

## 3. 布局规则

### 窗口

- 左右/底边距 20pt，顶边距 14pt 是 macOS 标准。
- 现有 18/14/18 与标准只差 2pt，视觉上已经接近；UI 阶段可统一到 20/14/20，但不作为必须项。
- 最小窗口 700×560 偏紧。若灯效区改成自适应，最小宽度可以保持；否则应提高最小宽度或允许右栏折叠。

### 灯效区（当前最需要先解决的布局风险）

当前常量：

- 窗口默认 760pt，左右各 18pt → 内容 724pt。
- 卡片左右各 14pt → 卡片内宽 696pt。
- 左侧 4 列 × 104pt + 3×8pt 间距 = 440pt。
- 两个 `Spacer(minLength: 24)` + 1pt 分隔线 = 49pt。
- 右栏固定 238pt。

合计：`440 + 49 + 238 = 727pt`，比默认窗口可用宽度多 31pt；最小窗口 700pt 时可用只有 636pt，会多出 91pt。

结论：**灯效区当前存在硬最小宽度 727pt 的溢出风险**。UI 优化第一件事不是换颜色，而是把这块改成：

1. 左栅格用 `LazyVGrid(columns: [GridItem(.adaptive(minimum: 96, maximum: 110))])`，或
2. 把卡片宽度从 104 降到 96，并允许右栏在窄窗口折叠到下方，或
3. 提高最小窗口宽度到 760pt 以上（不推荐，治标不治本）。

### 间距

- 标签到控件 6pt。
- 同组控件 6–8pt。
- 组与组 12–16pt。
- 分隔线上下各 12pt。
- 底部按钮上 12pt，其余 20pt。

## 4. 组件规则

### 卡片

- 实底 `controlBackgroundColor`，12pt 连续圆角，1pt、6% 透明度描边。
- 不加实时毛玻璃。现有性能策略是对的：滚动时每帧重采样背景是掉帧根源。
- 卡片标题 13pt semibold，图标 12pt semibold，图标与文字间距 7pt。

### 行 / 列表

- 行高 28–32pt；列表行可到 36–44pt。
- hover 用 6% 填充，pressed 用 10%，选中用强调色 14% 填充 + 55% 描边。
- 所有 `plain` 按钮补 hover 状态；现在很多按钮只有 pressed 缩放，没有 hover，这是最明显的“不够原生”的点。

### 按钮

- 默认高 28pt，大按钮 34pt。
- 主操作强调色填充，次操作 4.5% 中性填充 + 18% 描边。
- pressed 可以保留 0.985 缩放，但不要超过 0.97，否则像 iOS 弹簧。
- 必须保留键盘焦点环；不要用 `.focusable(false)` 把键盘操作切断。

### 键帽

- 5pt 圆角，独立于卡片圆角。
- 选中外圈白色，未选中用系统分隔线；不要把键帽做成卡片。
- 键帽上的字母用 SF Pro / SF Rounded，数字和毫秒值用 SF Mono 对齐。

### 浮层 / Popover

- 现有 0.18s 打开、0.12s 关闭的节奏是对的，保留。
- 如果以后上 macOS 26，浮层可以用 `.glassEffect()`；内容卡片仍然不用。
- 多个玻璃元素必须放进 `GlassEffectContainer`，不能玻璃叠玻璃。

### Toast

- 现在把 toast 放在标题下方，安静、不挡内容，适合工具类 App。
- 不要改成大面积底部横幅；最多做一个轻量浮层，2–3 秒自动消失。

## 5. 交互与可访问性

- 每个主要操作都有快捷键：`⌘R` 刷新、`⌘1/⌘2` 切页、`⌘,` 设置、`Esc` 取消捕获。
- 快捷键要出现在菜单命令里，不能只藏在按钮里。
- 所有状态变化都要有反馈：连接、写入、失败、捕获中。
- 尊重“减少动态效果”：窗口交叉淡入、popover 位移动画在 `accessibilityReduceMotion` 下应缩短或取消。
- 颜色圆点、随机色按钮、模式圆点都要有 `accessibilityLabel`；`.help()` 不能替代无障碍标签。
- 图标只用 SF Symbols；不用 emoji 当功能图标。
- 明暗模式分别检查对比度，不要简单反色。

## 6. 5 维评审（UI 阶段每屏打分）

| 维度 | 我们的检查点 |
|---|---|
| 设计哲学 | 是否像 macOS 系统设置，而不是网页套壳 |
| 视觉层级 | 键盘 > 灯效/按键内容 > 控件 > 说明文字 |
| 工艺质量 | 8pt 节奏、字号层级、圆角一致、图标同 weight |
| 功能 | 主操作可见、连接状态明确、失败有重试、空状态有引导 |
| 原创性 | 键盘灯效预览和逐键 RGB 是记忆点；不靠渐变和装饰 |

通过线：每项 ≥ 7，不允许低于 5。

## 7. UI 阶段待办（按优先级）

### P0

- 修灯效区 727pt 硬最小宽度：自适应网格或右栏折叠。
- 确认最小窗口 700×560 下不出现横向裁切。

### P1

- 补齐 `DS` 的排版、间距、语义色 token。
- 给所有可点击卡片/行/按钮补 hover 与 focus 状态。
- 统一 12.5/10.5/14 等光学值，新增代码不再写裸数字。

### P2

- 检查明暗模式下 11pt 次要文字的对比度。
- 检查颜色圆点、随机色、模式选择的 accessibilityLabel。
- 宏时间轴的等待/按住数字用 SF Mono，右对齐，单位与输入框基线对齐。
- 逐键 RGB 面板与键盘预览的选中态、hover 态、禁用态统一。
