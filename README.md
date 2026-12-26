# TokenPlanBar

macOS 菜单栏小工具，显示阿里云 / 千问 Token Plan 的当前周期额度使用百分比。

> 代码架构与刷新流程的可视化说明：[docs/architecture.html](docs/architecture.html)（自包含单文件，下载后用浏览器打开）。

- 菜单栏常驻显示 `TP 23%`（四舍五入到整数）
- 点开面板：已用百分比（保留 1 位小数）、进度条、剩余额度、额度重置时间、套餐到期日、自动续费状态
- 每 10 分钟自动刷新；点开面板时，如果距上次尝试刷新超过 60 秒也会刷新一次
- 用量达到 80% / 95% 时发系统通知；同一档只提醒一次，额度回落后会重新武装
- 登录时自动启动（LaunchAgent），面板里有「登录时启动」开关
- macOS 14+（已在 Apple Silicon 上验证）；不需要完整 Xcode，只要 CommandLineTools

## 数据来源与隐私

数据来自本机已登录的 `qianwen` CLI：

```bash
qianwen subscription tokenplan status --format json
```

- App 不保存账号、Cookie 或 token，凭据由 qianwen CLI 自己管理（Keychain）
- App 只读取这条命令输出的 JSON，不抓控制台、不发自己的网络请求
- 注意：实测 CLI 1.13.0 里，个人版 Token Plan 的 `usage summary` 仍返回 `token_plan.subscribed = false`，所以数据源用的是 `subscription tokenplan status` 的 `individual` 字段（团队版读 `team` 字段）
- 个人版的已用百分比在 `individual.monthlyCredits.usedPct`（重置时间 `resetTime`），到期日在 `individual.period.end`，自动续费在 `individual.autoRenew.enabled`。CLI 输出结构再变化时需要同步调整 `Sources/TokenPlanBar/Models.swift`
- 计量单位是 Credits（不是原始 token）；个人版接口只返回百分比与重置时间，不返回 Credits 总数

## 环境要求

- macOS 14 及以上
- 已安装并登录 qianwen CLI（`npm install -g @qianwenai/qianwen-cli`；登录：`qianwen auth login`）；实测版本 1.13.0
- Swift 命令行工具（`xcode-select --install` 或系统自带 CommandLineTools）

## 构建与安装

```bash
git clone https://github.com/Lixxcn/TokenPlanBar.git
cd TokenPlanBar
./scripts/install.sh
```

脚本会：

1. 用 `swiftc` 编译 Swift 源码
2. 组装 `dist/TokenPlanBar.app` 并做 ad-hoc 签名
3. 安装到 `~/Applications/TokenPlanBar.app`
4. 写入 `~/Library/LaunchAgents/com.lixx.TokenPlanBar.plist` 并由 launchd 启动

通知权限不会在后台偷偷弹窗：第一次打开面板时，如果右下角显示「开启通知」，点它并在系统弹窗里选「允许」即可（若之前在系统里拒绝过，会打开系统设置的通知面板）。未授权时面板右下角会一直显示「开启通知」，80% / 95% 的提醒不会发送。

升级：重新执行 `./scripts/install.sh`。卸载：`./scripts/uninstall.sh`。

## 排查

- 菜单栏显示 `TP !`：点开看错误。最常见是登录过期——终端运行 `qianwen auth login` 后点刷新
- 提示找不到 qianwen：确认 `command -v qianwen` 有输出。App 会查 Homebrew、`~/.local/bin`、nvm 等常见位置；也可以用环境变量 `QIANWEN_CLI=/完整路径/qianwen` 覆盖
- 查看日志：`log show --predicate 'process == "TokenPlanBar"' --last 15m --style compact`
- 不启动 UI 验证数据链路：`./build/TokenPlanBar --dump-snapshot`
- 查看 LaunchAgent：`launchctl print gui/$(id -u)/com.lixx.TokenPlanBar`
- 系统通知权限可在「系统设置 → 通知 → TokenPlanBar」里重新打开；当前授权状态可用 `~/Applications/TokenPlanBar.app/Contents/MacOS/TokenPlanBar --notification-status` 查看（不会影响正在运行的菜单栏实例）

## 目录

```text
Sources/TokenPlanBar/
  App.swift              SwiftUI MenuBarExtra 入口
  UsagePopoverView.swift 面板界面
  UsageStore.swift       10 分钟轮询、错误状态、通知节流
  Models.swift           JSON 解析（individual / team / 旧结构）
  QianwenCLI.swift       查找并调用 qianwen CLI（带超时）
  Notifications.swift    80% / 95% 系统通知
  LaunchAgent.swift      登录时启动开关
  main.swift             App 入口 + --dump-snapshot 调试模式
Resources/                Info.plist、图标
scripts/                  build.sh / install.sh / uninstall.sh / make_icon.py
                          preview_main.swift（开发用：ImageRenderer 离屏预览面板）
docs/architecture.html    代码架构与流程说明（单文件 HTML）
```
