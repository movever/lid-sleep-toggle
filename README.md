# 合盖不睡眠（LidSleepToggle）

轻量级原生 macOS（Swift + SwiftUI）菜单栏小工具，用于实时查看并一键切换系统合盖睡眠策略（`pmset -a disablesleep 0|1`），支持**授权一次、后续免密切换**，无常驻 root 后台进程。

- **系统要求**：macOS 13.0+，Universal 通用二进制（同时支持 Apple Silicon 与 Intel Mac）。
- **开源协议**：[MIT License](LICENSE)。

## 功能特性

- **菜单栏常驻图标**：原生单色模板图标（`LSUIElement = true`，不占用 Dock 栏），实时反映当前 `SleepDisabled` 状态（合盖不睡眠 / 正常睡眠 / 未知）。
- **一键切换与状态校验**：切换后自动重新读取 `pmset -g` 校验真实系统状态。
- **一次授权，后续免密切换**：可选写入最小权限的 `/etc/sudoers.d/lid-sleep-toggle` 规则，切换瞬间生效，不再反复弹出触控 ID / 密码框。
- **电源摘要与自动刷新**：只读展示插电 / 电池自动睡眠设置；打开弹窗及系统唤醒时自动刷新，支持 `⌘R` 手动刷新与可选「登录时启动」。

## 下载与安装（普通用户）

1. 前往 [GitHub Releases 最新版本](https://github.com/movever/lid-sleep-toggle/releases/latest) 下载 `LidSleepToggle-v*-universal.dmg`（或 `.zip`）。
2. 双击打开 `.dmg`，将 `LidSleepToggle.app` 拖入 `Applications`（应用程序）文件夹。
3. （可选）如需校验下载完整性，可对比发布页中的 `SHA256SUMS.txt`。

### 首次打开与 Gatekeeper 说明

本应用采用本地 Ad-hoc 签名（不含付费 Apple Developer ID 证书与公证）。首次从 Finder 打开时若 macOS 提示“无法验证开发者”或“已损坏”，可任选以下方式放行：

- **方式一（系统设置）**：先尝试打开一次应用并关闭提示框，然后前往 **系统设置 → 隐私与安全性**，在底部找到 `LidSleepToggle` 并点击 **「仍要打开」**。
- **方式二（终端移除隔离属性）**：
  ```bash
  xattr -dr com.apple.quarantine /Applications/LidSleepToggle.app
  open /Applications/LidSleepToggle.app
  ```

> 如需使用「登录时启动」，请先将应用放入 `/Applications`。

## 首次授权与卸载免密规则

修改系统级 `pmset -a disablesleep 0|1` 需要管理员权限：

- **默认模式（按次授权）**：每次切换时通过 macOS 原生管理员授权框提权执行一次。
- **免密切换模式（推荐）**：点击弹窗中的 **「授权一次，后续免密切换」**，完成一次触控 ID / 管理员密码授权后，应用会先用 `/usr/sbin/visudo -cf` 校验规则，再以 `root:wheel`、`0440` 权限安装 `/etc/sudoers.d/lid-sleep-toggle`。之后每次切换仅执行 `sudo -n /usr/bin/pmset -a disablesleep <0|1>`，无常驻 root 进程。

写入的精确规则如下（仅限当前用户与这两条精确命令，无通配符）：

```sudoers
<username> ALL=(root) NOPASSWD: /usr/bin/pmset -a disablesleep 0, /usr/bin/pmset -a disablesleep 1
```

### 卸载免密规则

可随时在菜单栏弹窗中点击 **「移除免密授权」**，或在终端执行：

```bash
sudo rm -f /etc/sudoers.d/lid-sleep-toggle
```

## 从源码构建与发布

需要 macOS 13.0+ 及 Xcode 或 Swift 6 工具链：

```bash
# 运行单元测试（纯逻辑与 Mock 测试，不会修改系统电源或 sudoers 配置）
swift test

# 构建本地 .app 并安装到 /Applications（默认按本机架构构建，可用 --arch arm64|x86_64|universal 与 --version）
./scripts/build-app.sh --install

# 构建 Universal（arm64 + x86_64）发布包（输出 .dmg、.zip 与 SHA256SUMS.txt 到 dist/）
./scripts/build-release.sh 1.0.0
```

## 项目结构

```text
├── LICENSE                            # MIT 开源协议
├── Package.swift                      # SwiftPM 配置（macOS 13.0+）
├── Sources/
│   ├── LidSleepCore/                  # 纯 Swift 核心解析、规则生成、命令校验与服务层
│   └── LidSleepToggle/                # SwiftUI MenuBarExtra 菜单栏应用
├── Tests/
│   └── LidSleepCoreTests/             # Swift Testing 单元测试
├── scripts/
│   ├── build-app.sh                   # 构建 .app（支持 --arch / --version / --install）与 Ad-hoc 签名
│   ├── build-release.sh               # 构建 Universal .dmg / .zip 与 SHA256SUMS.txt
│   └── generate-icon.swift            # 生成 AppIcon.icns
└── .github/workflows/
    └── release.yml                    # Tag / 手动触发的 GitHub Release 自动构建发布流水线
```

## License

本项目基于 [MIT License](LICENSE) 开源。
