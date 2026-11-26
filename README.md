# 新贵 Newmen GM840 Pro 灯控（macOS）

[![Build](https://github.com/3ctao/GM840Pro-Mac/actions/workflows/build.yml/badge.svg)](https://github.com/3ctao/GM840Pro-Mac/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

非官方社区工具，用于在 macOS 上配置 Newmen 新贵 **GM840 Pro** 三模机械键盘的灯效、逐键 RGB、改键、组合键、禁用键、多媒体键和宏。

> **非官方声明**：本项目与 Newmen / 新贵无关联，未获得官方授权或背书。GM840 Pro 是新贵的产品名称，本文仅用于说明兼容性。使用本工具会向键盘写入配置，存在灯效异常、键位错乱甚至需要恢复出厂的风险；请自行备份配置并承担使用风险。

## 项目来源

本项目不是官方驱动，而是一个用户态 macOS 控制 App。它的 USB 通信协议来自对**官方 Windows 驱动与键盘之间通信的互操作性研究**：只在 USB 总线层抓包观察官方驱动写入的报告，再在 macOS 上用 `libusb` 复现等价的配置请求。项目没有对官方驱动二进制进行反编译、反汇编，也没有复制其代码、字符串或资源。

仓库只包含自行实现的 Swift 代码，**不包含也不分发**官方 Windows 驱动、固件、厂商二进制或原始抓包；相关版权归 Newmen 新贵所有。上述研究仅用于让这款键盘在 macOS 上可用，未用于绕过技术保护措施。完整法律声明见 [`LEGAL.md`](LEGAL.md)。

![灯效页](docs/screenshots/lighting.png)

![按键页](docs/screenshots/keys.png)

## 功能

- **灯效**：20 种模式、亮度 6 档、速度、7 个预设色、自定义 RGB、随机色。
- **逐键 RGB**：灯效 19 的自定义颜色表，支持画笔、主色画笔、橡皮擦、撤销。
- **改键**：84 键可视化，单键改键、组合键、禁用、恢复默认、一键 Mac 布局。
- **宏**：10 个独立槽，录制/编辑等待、按住、独立修饰键；循环 1–255 次或按住循环；可合并相邻槽扩展容量。
- **多媒体键**：亮度、调度中心、聚焦、听写、勿扰、截屏、锁屏、播放控制、音量等。
- **配置快照**：保存/加载灯光、逐键颜色、改键、宏和槽位分区，本地 JSON 存储。
- **主题**：跟随系统 / 浅色 / 深色。
- **连接**：USB 有线实时配置；支持拔插后自动重连；不依赖内核扩展或后台常驻。

## 系统要求

- macOS 13.0 或更高版本。
- 有线 USB 连接键盘（App 的实时配置只支持有线）。
- 从源码构建需要 Xcode Command Line Tools、Swift 5.9+、Homebrew、`libusb`、`pkg-config`。

本项目在 **Apple M4 Pro（Apple Silicon / M 系列）** Mac 上开发和构建，当前默认构建产物是 **arm64**（Apple Silicon）。Intel Mac 可以尝试从源码构建，但未在 Intel 实机验证；仓库不附带 universal 预编译包。

## 从源码构建

```sh
brew install libusb pkg-config
swift build -c release
bash Scripts/build_app.sh
```

产物在：

```text
dist/GM840 Pro 灯控.app
```

直接打开即可；本机源码构建不会带 quarantine。脚本使用 ad-hoc 签名，**没有公证**；如果把 `.app` 上传到 GitHub Releases 供别人下载，Gatekeeper 可能提示“无法验证开发者”，需要右键打开或自行公证。

运行核心表检查：

```sh
swift run GM840CoreChecks
```

更完整的构建说明见 [`docs/BUILD.md`](docs/BUILD.md)；Release 下载与首次打开说明见 [`docs/INSTALL.md`](docs/INSTALL.md)。

## 下载

GitHub Releases 提供 `GM840Pro-Mac-1.0.0.zip`（arm64、ad-hoc 签名、未公证），适合不想装 Xcode 的用户；首次打开需右键 App → 打开。推荐从源码构建，尤其是 Intel Mac。

## 使用

1. 用 USB 数据线连接键盘。C 口有方向性，插反可能只能充电，插到能打字的一面。
2. 打开 App，顶部显示“USB 已连接”即可配置。
3. 灯效页选模式、亮度、速度、颜色；灯效 19 可进入逐键颜色编辑。
4. 按键页选宏槽录制，或在“宏 / 改键 / 多媒体”中编辑目标键。
5. 写入前建议先保存当前配置；配置弹层可保存/加载快照、检测模式和恢复出厂。

键盘自带快捷键仍可用：

| 快捷键 | 功能 |
|---|---|
| `Fn + 反斜杠键` | 切换灯效 |
| `Fn + ↑ / ↓` | 亮度 |
| `Fn + ← / →` | 速度 |
| `Fn + 空格` | 颜色 |
| `Fn + Enter` | 关灯 |
| `Fn + Tab` 长按 3 秒 | 有线 / 无线切换 |
| `Fn + PrtSc` | Windows 模式 |
| `Fn + ScrLk` | Mac 模式 |
| `Fn + 右 Shift` 长按 3 秒 | 恢复灯效/驱动设置（不影响连接） |

## 已知限制

- **只有有线模式能实时配置**。蓝牙模式下厂商通道不响应；原装 2.4G 接收器是纯 HID 桥，不能转发厂商报告。已经写入键盘的灯效、改键、宏在无线模式下仍会生效，但 App 不能边用无线边调。
- `Fn + Tab` 切到无线后，App 会显示未连接；切回有线并重插即可。
- 逐键颜色报告 R11 只能写、不能回读；App 用本地表保留。
- 多步宏里的组合修饰键仍有限制；单步组合键走 R9，多步宏含修饰键会被拒绝。
- 单条宏在 10 槽模式下最多 62 个事件 / 31 个普通步骤；合并相邻槽可到 42 步。
- App 不做固件升级；固件更新请使用官方 Windows 工具。
- 当前没有 Apple Developer ID 公证；GitHub 以源码为主，预编译二进制属于 ad-hoc 构建。
- Bundle ID 保持 `local.gm840.control`，以兼容旧版本保存的配置；如果修改 Bundle ID，旧 `UserDefaults` 配置不会自动迁移。

## 项目结构

```text
Sources/
├── CUsb/                 # libusb system-library shim
├── GM840Core/            # 无 UI：USB、协议、键位、宏、配置
│   ├── USB/
│   ├── Protocol/
│   ├── Keymap/
│   ├── Macros/
│   └── Profiles/
├── GM840Control/         # SwiftUI App
│   ├── App/
│   ├── Model/
│   ├── Features/
│   │   ├── Lighting/
│   │   ├── Keys/
│   │   ├── Macros/
│   │   ├── Profiles/
│   │   └── Connection/
│   └── UI/
└── gm840ctl/             # 命令行调试工具（高级，可能写入原始报告）

Tests/
└── GM840CoreChecks/      # 无 XCTest 依赖的核心检查程序
```

架构、线程模型和报告 ID 说明见 [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)；协议逆向笔记见 [`docs/PROTOCOL.md`](docs/PROTOCOL.md)。

## 安全与隐私

- App 不联网、不收集遥测、不上传配置。
- 配置存在本机 `UserDefaults`，键名以 `gm840.` 开头。
- 不申请辅助功能/输入监控权限；键盘直选只使用 App 内本地 `NSEvent` 监听。
- `gm840ctl` 里包含原始报告写入和探针命令，可能让键盘进入异常状态；普通用户不要使用。

## 贡献

欢迎提交 Issue / PR。请先阅读 [`CONTRIBUTING.md`](CONTRIBUTING.md)。提交前请确保：

- 不包含官方驱动、固件、厂商二进制或抓包原始数据；
- 不包含个人路径、设备序列号、蓝牙地址或用户配置；
- 协议改动附带说明和测试；
- `swift build` 和 `swift run GM840CoreChecks` 通过。

## 许可证

本项目代码使用 [MIT License](LICENSE)。libusb 使用 LGPL-2.1，详见 [`THIRD_PARTY_NOTICES.md`](THIRD_PARTY_NOTICES.md) 和 [`licenses/libusb-COPYING.txt`](licenses/libusb-COPYING.txt)。

## 维护者

Xutao Zhang（[@3ctao](https://github.com/3ctao)）。仓库地址：https://github.com/3ctao/GM840Pro-Mac。
