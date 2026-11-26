# 安装与首次打开

## 从 Release 下载

Release 里的 `GM840Pro-Mac-1.0.0.zip` 包含：

- `GM840 Pro 灯控.app`（arm64，ad-hoc 签名）
- `安装说明.txt`
- `README.md`
- `LICENSE`
- `THIRD_PARTY_NOTICES.md`
- `libusb-COPYING.txt`

构建环境为 **Apple M4 Pro（Apple Silicon / M 系列）**，Release 包为 arm64；Intel Mac 需要从源码构建。

解压后把 App 拖到“应用程序”即可。这个包**没有 Apple 公证**，首次打开可能被 Gatekeeper 拦截：

1. 在 Finder 中右键 App，选择“打开”；
2. 或在“系统设置 → 隐私与安全性”里点“仍要打开”。

如果仍无法打开，可以在终端执行：

```sh
xattr -dr com.apple.quarantine "/Applications/GM840 Pro 灯控.app"
open "/Applications/GM840 Pro 灯控.app"
```

只对你自己下载的包这样做；不要对来源不明的 App 清除 quarantine。

## 从源码构建

```sh
brew install libusb pkg-config
swift build -c release
bash Scripts/build_app.sh
open "dist/GM840 Pro 灯控.app"
```

源码构建同样使用 ad-hoc 签名，但没有 quarantine，通常可以直接打开。详见 `docs/BUILD.md`。

## 连接键盘

- 使用 USB 数据线连接，C 口有方向性；插到能打字的一面。
- App 顶部显示“USB 已连接”后即可配置。
- 蓝牙和原装 2.4G 接收器不能转发厂商报告，无法实时配置；已写入的灯效/改键/宏仍会在无线模式下生效。

## 常见问题

**插线后键盘只闪一下，系统里没有设备**

先换一根确认能传数据的 USB-C 线，并确认 C 口方向。若仍无设备，问题在键盘供电/主板/USB-C 母座，不在 App。可尝试：

- 用另一台电脑确认键盘能否识别；
- 不插线、开关拨到 ON，观察是否只闪一下；
- 过保键盘不建议盲目拆修，先测电池电压和 USB-C 母座。

**App 显示未连接**

确认键盘处于有线模式（`Fn + Tab` 长按 3 秒切换），重新插拔 USB；App 会自动重连。

**写入后键位错乱**

用 App 的“恢复出厂布局”或键盘的 `Fn + 右 Shift` 长按 3 秒恢复灯效/驱动设置。恢复前建议先保存配置快照。
