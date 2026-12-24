# 合盖不睡眠（LidSleepToggle）

一个轻量级原生 macOS Swift + SwiftUI 菜单栏小工具，用于实时查看和一键切换系统合盖睡眠策略（`pmset -a disablesleep 0|1`），支持**授权一次、后续免密切换**，无常驻 root 后台进程。

## 功能特性

- **菜单栏常驻图标**：使用系统原生单色模板图标（`LSUIElement = true`，不占用 Dock 栏），实时反映当前 `SleepDisabled` 状态（唤醒 / 正常睡眠 / 未知）。
- **一键切换与状态校验**：支持开启 / 关闭合盖不睡眠，切换后自动重新读取 `pmset -g` 校验真实系统状态。
- **一次授权，后续免密切换**：支持写入最小权限的 `/etc/sudoers.d/lid-sleep-toggle` 规则（经 `visudo -cf` 校验后以 `root:wheel` `0440` 安装），之后点击切换瞬间生效，不再重复弹出密码或触控 ID 窗口；也支持在弹窗内随时「移除免密授权」。
- **电源摘要只读展示**：自动解析 `pmset -g custom`，显示「插电自动睡眠」与「电池自动睡眠」设置。
- **自动刷新**：打开弹窗时、以及 Mac 从睡眠唤醒（`NSWorkspace.didWakeNotification`）时自动刷新状态，也支持手动刷新（`⌘R`）。
- **登录时启动（可选）**：基于 `SMAppService.mainApp`，自动捕获非 `/Applications` 目录运行或权限限制异常并在界面内温和提示。

## 构建与安装

系统要求：macOS 13.0+，已安装 Xcode 或 Swift 6 工具链。

### 1. 仅构建 `.app`

```bash
./scripts/build-app.sh
```

脚本会执行 `swift build -c release`，生成应用图标，组装 `dist/LidSleepToggle.app` 并执行本地 Ad-hoc 签名（`codesign --force --deep --sign -`）与完整性校验。

### 2. 构建并安装到 `/Applications`

```bash
./scripts/build-app.sh --install
open /Applications/LidSleepToggle.app
```

> **提示**：由于应用采用本地 Ad-hoc 签名（无付费 Apple Developer ID 证书），首次从 Finder 打开时若遇到 Gatekeeper 提示，可右键点击 `/Applications/LidSleepToggle.app` 选择「打开」，或在“系统设置 → 隐私与安全性”中点击「仍要打开」。开启「登录时启动」前，请先将应用安装到 `/Applications`。

## 为什么会弹出触控 ID / 管理员密码？

修改系统级合盖睡眠开关（`/usr/bin/pmset -a disablesleep 0|1`）需要 `root` 权限：

- **默认模式（按次授权）**：每次切换时通过 macOS 系统原生管理员授权弹窗（`osascript ... with administrator privileges`）提权执行一次。如果点击取消（AppleScript `-128`），应用会保持原状态并显示「已取消授权」。
- **免重复授权模式（推荐）**：点击弹窗中的 **「授权一次，后续免密切换」** 后，应用会弹出一次管理员授权框，先用 `/usr/sbin/visudo -cf` 校验临时文件，再以 `root:wheel`、`0440` 权限安装 `/etc/sudoers.d/lid-sleep-toggle`。之后切换将直接执行 `/usr/bin/sudo -n /usr/bin/pmset -a disablesleep <0|1>`，不再弹窗。

### 写入的 sudoers 规则

仅允许当前登录用户免密运行以下两条精确命令（无通配符、无 shell 逃逸、无常驻 root daemon）：

```sudoers
<username> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

规则文件路径：`/etc/sudoers.d/lid-sleep-toggle`（所有者 `root:wheel`，权限 `0440`）。

### 手动移除免密规则

除了在应用弹窗内点击 **「移除免密授权」** 外，也可以随时在终端手动删除：

```bash
sudo rm -f /etc/sudoers.d/lid-sleep-toggle
```

## 测试与验证

```bash
# 运行单元测试（纯逻辑与 Mock 测试，不会修改系统电源或 sudoers 配置）
swift test

# 构建并验证应用签名
./scripts/build-app.sh
codesign --verify --deep --strict dist/LidSleepToggle.app

# 只读查看当前系统电源配置
pmset -g
pmset -g custom
```

## 项目结构

```text
├── Package.swift                      # SwiftPM 配置（macOS 13.0+）
├── Sources/
│   ├── LidSleepCore/                  # 纯 Swift 核心解析、规则生成、命令校验与服务层
│   └── LidSleepToggle/                # SwiftUI MenuBarExtra 菜单栏应用
├── Tests/
│   └── LidSleepCoreTests/             # Swift Testing 单元测试
└── scripts/
    ├── build-app.sh                   # Release 构建、打包 .app、Ad-hoc 签名与 --install
    └── generate-icon.swift            # 使用系统 CoreGraphics/AppKit 生成 AppIcon.icns
```
