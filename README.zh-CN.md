<div align="center">

# rex-focus-visible-pane

**专为 [Rex](https://www.superlogical.com/rex) 打造的纯 Lua 仿 kitty `focus_visible_window`（`Cmd+E`）可见分屏单键快速切换扩展。**

[![Rex](https://img.shields.io/badge/Rex-Lua%20Extension-1e66f5?style=flat-square)](https://www.superlogical.com/rex/docs)
[![Lua](https://img.shields.io/badge/Lua-5.1-2C2D72?style=flat-square&logo=lua&logoColor=white)](https://www.superlogical.com/rex/docs/reference/lua)
[![Zero Config](https://img.shields.io/badge/Rex%20%E8%AE%BE%E7%BD%AE-%E9%9B%B6%E6%94%B9%E5%8A%A8-fe640b?style=flat-square)](#%E8%AE%BE%E8%AE%A1%E6%80%9D%E8%B7%AF)
[![License: MIT](https://img.shields.io/badge/License-MIT-2ea043?style=flat-square)](./LICENSE)

[English](./README.md) | **简体中文**

![rex-focus-visible-pane 多 Agent 分屏演示截图](./assets/demo.jpg)

*同时运行 Claude Code、Antigravity CLI、OpenAI Codex 与 Shell 四个分屏，按 `Cmd+E` 后再按单键 `1`–`4` 一步直达。*

</div>

---

## 扩展初衷

之前主力使用 **kitty** 终端时，`map cmd+e focus_visible_window` 是高频刚需：在同一个标签页里并排多开多个 AI Coding Agent 分屏（例如 Claude Code、OpenAI Codex、Antigravity CLI 和普通 Shell）时，按 `Cmd+E` 后直接按单个数字键秒切目标分屏，比反复按方向键或循环切分屏顺手得多。

切换到 **Rex** 后，发现 Rex 暂未内置类似 kitty `focus_visible_window` 或 tmux `display-panes` 的可见分屏编号直达功能，因此基于 Rex 官方 Lua API 自己实现了这个扩展——**纯 Lua、零外部程序、零系统权限，且无需修改任何 Rex 客户端设置**。

---

## 核心特性

- **对齐 kitty `focus_visible_window` 的切换逻辑**
  - **1 个可见分屏**：无操作。
  - **2 个可见分屏**：直接秒切到另一个分屏，不进入编号选择状态。
  - **3 个及以上可见分屏**：按视觉阅读顺序（从上到下、从左到右）在各可见分屏标题栏临时展示高对比度彩色编号（当前焦点分屏 `🟠`，其余分屏 `🔵`），并自动调用 `client.pane_header.reveal` 显示标题栏，按**单个数字键**（`1`–`9`、`0`）直接切焦点，无需按回车。
- **兼容 `always_show`、`on_hover`、`hidden` 三种标题栏模式**
  - 进入编号选择时默认调用 `client.pane_header.reveal`，即使 Rex 标题栏设为 `on_hover` 或 `hidden`，也能立刻看到分屏编号。
  - 支持 `rex.ui.pick` 原生选择器回退（默认 `picker_fallback = "on_error"`，也可设为 `"always"` 直接列表选择），全程不修改 Rex 的全局标题栏偏好设置。
- **零视觉干扰，不改任何 Rex 配置**
  - 不弹出浮动层，彻底没有浮窗顶部操作栏。
  - 不使用 `rex.mode`，不会触发 Rex 延迟 1 秒弹出的按键模式提示框。
  - 无需开启 Remote Control，也无需更改 Rex 的标题栏或其他界面偏好设置。
- **手动切换自动退出选择模式**
  - 激活编号后，无论是鼠标直接点击其他分屏、方向键切焦点、切换标签页、增删/缩放分屏，还是无操作超时，都会自动退出选择模式并无损还原所有分屏原始标题。
- **完整感知布局状态**
  - 支持任意嵌套分屏、未最小化的浮动分屏以及分屏放大（Zoom）状态。
- **不干扰日常打字**
  - 仅对数字键（`1`–`9`、`0`）及取消键（`Esc`、`Ctrl+C`）注册轻量 Lua 透传函数（未激活选择时直接 `return false` 原样透传给终端）；完全不拦截 `a`–`z`、空格、回车等高频按键。

---

## 环境要求

- [Rex](https://www.superlogical.com/rex)（已在 Rex for Mac `1.0.0` / Rex Server `1.0.1`、控制 API revision `31` 实测通过）
- 开箱兼容 Rex 的 `always_show`、`on_hover`、`hidden` 标题栏模式（通过自动调用 `client.pane_header.reveal` 与可选 `rex.ui.pick` 回退）

---

## 安装步骤

### 方式一：Git Clone 安装（推荐）

1. 将仓库克隆到 Rex 配置目录：

   ```sh
   git clone https://github.com/HeZai/rex-focus-visible-pane.git ~/.config/rex/rex-focus-visible-pane
   ```

2. 在 `~/.config/rex/init.lua` 中引入并初始化扩展：

   ```lua
   require("rex-focus-visible-pane").setup({
     key = "cmd+e",
   })
   ```

   > 完整配置示例可参考 [`examples/init.lua`](./examples/init.lua)。

3. 校验并热重载 Rex 配置：

   ```sh
   rex config check && rex config reload
   ```

### 方式二：单文件安装

将仓库根目录的 [`init.lua`](./init.lua) 复制为 `~/.config/rex/focus_visible_pane.lua`，然后在 `~/.config/rex/init.lua` 中加入：

```lua
require("focus_visible_pane").setup()
```

执行 `rex config check && rex config reload` 即可生效。

### 更新扩展（方式一）

```sh
git -C ~/.config/rex/rex-focus-visible-pane pull && rex config reload
```

---

## 使用方式

| 操作 | 快捷键 / 触发方式 | 行为说明 |
| --- | --- | --- |
| 触发分屏切换 | `Cmd+E`（可自定义） | 2 个分屏直接秒切；3+ 分屏显示编号并进入单键选择 |
| 单键跳到目标分屏 | `1` – `9`、`0` | 立即聚焦对应分屏并无损还原所有分屏标题 |
| 取消选择 | `Esc`、`Ctrl+C` 或再次按 `Cmd+E` | 取消选择并还原所有分屏原始标题 |
| 手动切换 | 鼠标点击其他分屏 / 方向键切焦 / 切 Tab | 自动退出选择模式并还原所有分屏原始标题 |
| 超时自动退出 | 无操作等待 `15` 秒（可配置） | 自动退出选择模式并还原所有分屏原始标题 |

也可以在 Rex 命令面板（`Shift+Cmd+P` → 搜索 `Focus Visible Pane`）或终端通过 `rex do focus_visible_pane` 触发。

---

## 配置选项

所有配置项均为可选，可在 `~/.config/rex/init.lua` 的 `setup({...})` 中按需覆盖：

```lua
require("rex-focus-visible-pane").setup({
  key = "cmd+e",
  characters = "1234567890",
  skip_when_two = true,
  focused_marker = "🟠",
  normal_marker = "🔵",
  timeout = 15,
  reveal_headers = true,
  picker_fallback = "on_error",
})
```

| 选项 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `key` | `string` | `"cmd+e"` | 触发快捷键。设为 `""` 可改为自行通过 `rex.bind` 绑定。 |
| `characters` | `string` | `"1234567890"` | 候选单键字符顺序。若单 Tab 常超过 10 个分屏，可扩展为 `"1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ"`。 |
| `skip_when_two` | `boolean` | `true` | 仅 2 个可见分屏时是否直接秒切（对齐 kitty）；设为 `false` 则 2 分屏也显示编号。 |
| `focused_marker` | `string` | `"🟠"` | 当前焦点分屏的标题栏高亮图标。 |
| `normal_marker` | `string` | `"🔵"` | 其他可见分屏的标题栏高亮图标。 |
| `timeout` | `number` | `15` | 无操作自动退出选择模式并还原标题的超时秒数。 |
| `reveal_headers` | `boolean` | `true` | 进入编号选择时调用 Rex 内置的 `client.pane_header.reveal`，确保在 `on_hover` 和 `hidden` 标题栏模式下也能看到编号；设为 `false` 可恢复旧版行为。 |
| `picker_fallback` | `string` | `"on_error"` | `rex.ui.pick` 回退策略：`"on_error"` 在 `client.pane_header.reveal` 失败时还原标题并打开选择器；`"always"` 直接打开选择器且不改写标题或捕获数字键；`"never"` 禁用回退。 |

---

## 设计思路

在纯 Rex Lua 扩展体系下，经过对比实测：

- 使用 `rex.mode` 会触发 Rex 客户端延迟 ~1 秒弹出的按键模式提示浮窗；
- 使用 `rex.session.new_layer` 创建多个浮动层会带上 Rex 浮动分屏自带的顶部操作栏，除非修改客户端全局标题栏设置；
- 使用 `rex.ui.pick` 需要「输入数字 + 回车」两步，并非真正的单键直达。

因此本扩展采用**纯标题栏无损高亮 + 函数透传单键 + 按需短生命周期事件监听**的组合方案：

1. 通过 `rex.session.set_block_label` 临时给各可见分屏加上高醒目彩色键帽编号（`🟠 1️⃣ 【 1 】 ━━━`），退出时无损恢复原始 `label`；
2. 通过 `rex.bind(key, fn)` 注册轻量单键拦截函数，仅在选择激活时消费按键，平时直接 `return false` 透传给终端；
3. 仅在激活 3+ 分屏选择时按需拉起短生命周期 `rex do` 事件监听进程（带唯一 `token` 防止并发误取消），一旦检测到手动点选其他分屏、方向键切焦、切 Tab、布局变化或超时，立刻自动退出并终止监听进程，不常驻后台。

---

## 注意事项

- **标题栏模式（`always_show` / `on_hover` / `hidden`）**：默认开启 `reveal_headers = true`，进入编号选择时会调用 `client.pane_header.reveal` 临时显示标题栏，不会永久修改 Rex 的 `client.setting.interface.panes.headers` 偏好。若当前客户端上下文无法执行 `client.pane_header.reveal`，在默认的 `picker_fallback = "on_error"` 下会自动还原所有已修改的标题，并弹出按阅读顺序排列的 `rex.ui.pick` 列表；若完全不想显示标题栏，可直接配置 `picker_fallback = "always"`。
- **点击当前原本已聚焦的分屏**：如果激活编号后鼠标点击的仍是当前已聚焦的同一个分屏，Rex 服务端不会产生焦点变化事件；此时按 `Esc` / `Cmd+E` 可立即退出，或等待 `timeout` 自动恢复。

---

## 开源协议

[MIT](./LICENSE) © 2026 HeZai
