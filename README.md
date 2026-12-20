# Antigravity Floating Approval HUD

[简体中文](#简体中文) | [English](#english)

> A native macOS Liquid Glass top-of-screen floating approval HUD for **Google Antigravity**. Approve or deny tool permissions without switching away from your current app or Desktop Space.

## Preview / 效果预览

<p align="center">
  <img src="./assets/preview-approval-desktop.png" alt="Sandbox / High-Risk Command Approval HUD" width="540" />
  <br />
  <sub>桌面壁纸上方 · 沙盒外命令审批 / Sandbox command approval over desktop wallpaper</sub>
</p>

<p align="center">
  <img src="./assets/preview-tool-call.png" alt="Tool Call Approval HUD over Light App" width="540" />
  <br />
  <sub>浅色应用上方 · 工具调用审批 / Tool call approval over a light app window</sub>
</p>

<p align="center">
  <img src="./assets/preview-stop-toast.png" alt="Task Completed Floating Toast" width="480" />
  <br />
  <sub>任务完成顶部轻提示 / Task finished floating toast</sub>
</p>

---

<a id="简体中文"></a>
## 简体中文

当你把任务交给 Antigravity 后切到别的应用（浏览器、微信、文档、全屏视频或其他桌面空间）工作时，Antigravity 的权限确认栏只显示在应用内部，很容易被忽略导致任务卡住。

**Antigravity Floating Approval HUD** 是一个轻量、零后台常驻进程的原生 macOS 插件：只有当你**当前没有在看 Antigravity** 时，才会在屏幕正上方弹出原生 **Liquid Glass（液态玻璃）** 悬浮审批窗，让你直接点击 **「通过」**、**「拒绝」** 或 **「查看应用」**。

### 核心特性

- **原生 macOS Liquid Glass 外观**：在 macOS 26+ 上使用原生 `.glassEffect` / `.buttonStyle(.glass)`，在 macOS 14–15 上自动平滑降级为 `.ultraThinMaterial` 毛玻璃效果，支持全屏应用上方悬浮显示。
- **零打扰前台检测**：当你正在使用 Antigravity 时，钩子在 ~15ms 内直接放行，完全不弹窗；弹窗出现期间若你手动切回 Antigravity，浮窗会自动消失并交回应用内处理。
- **跨桌面空间识别**：结合 `NSWorkspace` 与 `CGWindowListCopyWindowInfo`，即使你四指滑到空白桌面、隐藏或最小化了 Antigravity，也能准确触发。
- **零额外系统权限、零后台常驻**：不需要 macOS 辅助功能（Accessibility）或录屏权限，没有 LaunchAgent 或常驻守护进程，仅由 Antigravity Hooks 按需拉起。
- **独立插件、一键彻底卸载**：全部文件位于 `~/.gemini/config/plugins/floating-approval-hud/`，不修改你任何原有配置文件。

### 环境要求

- macOS 14.0+（macOS 26+ 启用原生 Liquid Glass）
- Xcode Command Line Tools（`xcode-select --install`）
- Google Antigravity 桌面端

### 快速安装

```bash
git clone https://github.com/jia496604-eng/antigravity-floating-approval-hud.git
cd antigravity-floating-approval-hud
./build-and-install.sh
```

安装完成后即可立即生效（或在 Antigravity 左侧 **Plugins → Installed** 中确认 `floating-approval-hud` 已启用）。

### 预览弹窗效果

无需等待真实任务，随时在终端运行以下命令即可预览（不会执行任何操作）：

```bash
# 预览权限审批弹窗
~/.gemini/config/plugins/floating-approval-hud/bin/approval-hud --demo

# 预览任务完成提醒弹窗
~/.gemini/config/plugins/floating-approval-hud/bin/approval-hud --demo-toast
```

### 配置说明

编辑 `~/.gemini/config/plugins/floating-approval-hud/hud-config.json`（修改后下一轮工具调用立即生效）：

| 配置项 | 默认值 | 说明 |
| :--- | :--- | :--- |
| `enabled` | `true` | 总开关，设为 `false` 可临时暂停弹窗 |
| `triggerMode` | `"smart"` | 触发灵敏度：`"smart"`（仅高风险/沙盒外/工作区外/外部工具与提问）、`"all_commands"`（切走时每条命令都弹）、`"all_write_and_cmd"`（命令与文件写/改都弹） |
| `notifyOnStop` | `true` | Antigravity 任务完成或出错时是否弹出顶部轻提示 |
| `stopToastSeconds` | `6.0` | 完成提示自动消失秒数 |
| `playSound` | `true` | 弹窗出现时是否播放提示音 |
| `soundName` | `"Glass"` | macOS 系统提示音名称（如 `Glass`、`Pop`、`Ping`） |
| `timeoutSeconds` | `240` | 审批窗等待倒计时（秒），超时后自动关闭并交回应用内处理 |
| `enableDebugLog` | `false` | 是否写入精简调试日志到插件目录的 `hud.log` |

### 工作原理

- **`PreToolUse` 钩子**：当 Antigravity 准备调用需要审核的工具且当前未处于前台时，拉起原生 Swift 悬浮窗：
  - 点击 **通过** → 返回 `{"decision": "auto_approve"}`，直接放行执行，无需切回应用。
  - 点击 **拒绝** → 返回 `{"decision": "deny"}`，立即拦截该次调用。
  - 点击 **查看应用** / 切回应用 / 超时 → 返回 `{"decision": "allow"}`，交由 Antigravity 原生界面处理。
- **`Stop` 钩子**：当任务结束或出错且 Antigravity 不在前台时，在屏幕上方显示轻提示并支持一键切回。

### 一键卸载

```bash
./uninstall.sh
# 或者直接运行插件目录内的卸载脚本：
bash ~/.gemini/config/plugins/floating-approval-hud/uninstall.sh
```

---

<a id="english"></a>
## English

When you hand off a task to **Google Antigravity** and switch to another app or macOS Desktop Space, Antigravity's permission bar stays inside the app window—easy to miss while your task sits blocked.

**Antigravity Floating Approval HUD** is a lightweight, native Swift macOS plugin that surfaces a **Liquid Glass** floating approval card at the top of your screen whenever Antigravity needs your approval while in the background.

### Features

- **Native macOS Liquid Glass UI**: Uses native `.glassEffect` and `.buttonStyle(.glass)` / `.glassProminent` on macOS 26+, with a clean `.ultraThinMaterial` fallback on macOS 14–15. Floats cleanly over full-screen apps without stealing focus.
- **Foreground-Aware & Non-Intrusive**: Passes through in ~15ms when Antigravity is already visible on your active Space. Auto-dismisses if you switch back to Antigravity while the HUD is open.
- **Desktop Space Aware**: Combines `NSWorkspace` with `CGWindowListCopyWindowInfo` so swiping to an empty Desktop Space, hiding, or minimizing Antigravity still triggers the HUD reliably.
- **Zero Extra Permissions & Zero Daemon**: Requires no Accessibility or Screen Recording permissions and installs no LaunchAgents or background processes—invoked strictly on demand by Antigravity hooks.
- **Self-Contained & Cleanly Removable**: Everything lives inside `~/.gemini/config/plugins/floating-approval-hud/` without touching any existing Antigravity config files.

### Requirements

- macOS 14.0+ (macOS 26+ for native Liquid Glass)
- Xcode Command Line Tools (`xcode-select --install`)
- Google Antigravity Desktop App

### Quick Start

```bash
git clone https://github.com/jia496604-eng/antigravity-floating-approval-hud.git
cd antigravity-floating-approval-hud
./build-and-install.sh
```

### Preview the HUD

```bash
# Preview approval card
~/.gemini/config/plugins/floating-approval-hud/bin/approval-hud --demo

# Preview task-finished toast
~/.gemini/config/plugins/floating-approval-hud/bin/approval-hud --demo-toast
```

### Configuration

Edit `~/.gemini/config/plugins/floating-approval-hud/hud-config.json`:

- `enabled` (`true`): Master switch to pause/resume the HUD.
- `triggerMode` (`"smart"`):
  - `"smart"` — triggers on `BypassSandbox` commands, risky/network/install commands, writes outside workspaces, external MCP tools, and `ask_question`.
  - `"all_commands"` — prompts for every shell command while away from Antigravity.
  - `"all_write_and_cmd"` — prompts for every shell command and file write/edit while away.
- `notifyOnStop` (`true`): Show a top toast when Antigravity finishes or errors while in the background.
- `playSound` (`true`) / `soundName` (`"Glass"`): Optional macOS system notification sound.
- `timeoutSeconds` (`240`): Auto-dismiss countdown before falling back to in-app review.
- `enableDebugLog` (`false`): Log concise HUD events to `hud.log` inside the plugin directory.

### How It Works

- **`PreToolUse` hook**: Launches the native HUD only when Antigravity is not visible on the active Space:
  - **Approve** → returns `{"decision": "auto_approve"}` so Antigravity executes immediately without an in-app prompt.
  - **Deny** → returns `{"decision": "deny"}` to block the tool call.
  - **Open App** / switch back / timeout → returns `{"decision": "allow"}` to hand back to Antigravity's native UI.
- **`Stop` hook**: Spawns a brief non-blocking floating toast when a run ends or errors while you're in another app.

### Uninstall

```bash
./uninstall.sh
# Or directly from the installed plugin directory:
bash ~/.gemini/config/plugins/floating-approval-hud/uninstall.sh
```

## License

[MIT](./LICENSE)
