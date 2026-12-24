<div align="center">

# rex-focus-visible-pane

**专为 [Rex](https://www.superlogical.com/rex) 打造的纯 Lua 仿 kitty `focus_visible_window`（`Cmd+E`）可见分屏单键快速切换扩展。**

[![v0.1.0](https://img.shields.io/badge/version-0.1.0-00875a?style=flat-square)](./init.lua)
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
  - **3 个及以上可见分屏**：按视觉阅读顺序（从上到下、从左到右）在当前页分屏标题栏临时展示高对比度彩色编号（当前焦点分屏 `🟠`，其余分屏 `🔵`），按**单个数字键**（`1`–`9`、`0`）直接切焦点，无需按回车。当可见分屏数超过单页字符池（如 11+ 个分屏）时，可按 `Tab` / `Shift+Tab` 翻页（标题自动显示 `[1/2]`、`[2/2]` 等），确保任意数量分屏均可纯键盘直达。
- **零视觉干扰，不改任何 Rex 配置**
  - 不弹出浮动层，彻底没有浮窗顶部操作栏。
  - 不使用 `rex.mode`，不会触发 Rex 延迟 1 秒弹出的按键模式提示框。
  - 无需开启 Remote Control，也无需更改 Rex 的标题栏或其他界面偏好设置。
- **手动切换自动退出选择模式**
  - 显示编号后，切换焦点或标签页、增删或缩放分屏、调整浮层大小、最小化或还原浮层、交换分屏位置以及无操作超时，都会结束选择并恢复原标题。
- **完整感知布局状态**
  - 支持任意嵌套分屏、未最小化的浮动分屏以及分屏放大（Zoom）状态。
- **不干扰日常打字**
  - 仅对数字键（`1`–`9`、`0`）、翻页键（`Tab`、`Shift+Tab`）及取消键（`Esc`、`Ctrl+C`）注册轻量 Lua 透传函数（未激活选择时直接 `return false` 原样透传给终端，仅单页时翻页键同样透传）；完全不拦截 `a`–`z`、空格、回车等高频按键。

---

## 环境要求

- [Rex](https://www.superlogical.com/rex)（已在 Rex for Mac `1.0.0` / Rex Server `1.0.1`、控制 API revision `31` 实测通过）
- 保持 Rex 默认的分屏标题栏显示（未在设置中将 Pane header behavior 设为 `Hidden`）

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
| 触发分屏交换 | 可选的 `swap_key`、命令面板或 CLI | 两屏直接交换。多屏显示带 `🔄 SWAP` 标记的编号，可翻页 |
| 单键切换或交换 | `1` – `9`、`0` | 切换焦点或交换位置，并还原标题。交换时焦点跟随原分屏，选择自身会取消交换 |
| 翻页（11+ 分屏） | `Tab` / `Shift+Tab`（可自定义） | 在多页编号间循环切换（`[1/2]`、`[2/2]` 等）并重置超时计时 |
| 取消选择 | `Esc`、`Ctrl+C` 或再次按 `Cmd+E` | 取消选择并还原所有分屏原始标题 |
| 手动切换 | 鼠标点击其他分屏 / 方向键切焦 / 切 Tab | 自动退出选择模式并还原所有分屏原始标题 |
| 超时自动退出 | 无操作等待 `15` 秒（可配置） | 自动退出选择模式并还原所有分屏原始标题 |

也可以在 Rex 命令面板（`Shift+Cmd+P` → 搜索 `Focus Visible Pane` / `Focus Visible Pane: Switch Page`）或终端通过 `rex do focus_visible_pane`、`rex do focus_visible_pane_page` 触发。

通过命令面板的 `Swap Visible Pane` 或 `rex do swap_visible_pane` 交换分屏。执行 `rex do focus_visible_pane_page delta=-1` 可返回上一页。可选参数 `delta` 必须是整数。翻页键与触发键、候选键或取消键冲突时，优先保留原有按键。

默认配置下，双屏运行 `rex do swap_visible_pane` 就会交换位置。多屏时，这条命令只显示编号，还需调用选屏动作，例如 `rex do focus_visible_pane_pick key=2`。交换失败时，实际执行交换的命令返回非零退出码。通过快捷键交换失败时，插件会记录警告并拦住本次按键。

---

## 配置选项

所有配置项均为可选，可在 `~/.config/rex/init.lua` 的 `setup({...})` 中按需覆盖：

```lua
require("rex-focus-visible-pane").setup({
  key = "cmd+e",
  swap_key = "",
  characters = "1234567890",
  next_page_key = "tab",
  prev_page_key = "shift+tab",
  skip_when_two = true,
  focused_marker = "🟠",
  normal_marker = "🔵",
  swap_marker = "🔄",
  timeout = 15,
})
```

| 选项 | 类型 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `key` | `string` | `"cmd+e"` | 触发快捷键。不能与编号键或取消键重复。设为 `""` 可改为自行通过 `rex.bind` 绑定。 |
| `swap_key` | `string` | `""` | 交换快捷键，例如 `"cmd+shift+e"`。默认不绑定。请避开切换、编号和取消键。 |
| `characters` | `string` | `"1234567890"` | 每页候选单键字符顺序。分屏数超出时自动分页。也可扩展为 `"1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ"` 以增大单页容量。 |
| `next_page_key` | `string` | `"tab"` | 超过单页字符数时切换到下一页的快捷键（循环翻页，未激活或仅单页时透传）。设为 `""` 可禁用。 |
| `prev_page_key` | `string` | `"shift+tab"` | 超过单页字符数时切换到上一页的快捷键（循环翻页，未激活或仅单页时透传）。设为 `""` 可禁用。 |
| `skip_when_two` | `boolean` | `true` | 仅 2 个可见分屏时是否直接切换或交换。设为 `false` 则 2 分屏也显示编号。 |
| `focused_marker` | `string` | `"🟠"` | 当前焦点分屏的标题栏高亮图标。 |
| `normal_marker` | `string` | `"🔵"` | 切换时其他可见分屏的标题栏高亮图标。 |
| `swap_marker` | `string` | `"🔄"` | 交换模式下的分屏标记。 |
| `timeout` | `number` | `15` | 无操作自动退出选择模式并还原标题的超时秒数。设为 `0` 可禁用自动超时，或设为更大的正数（如 `150`）以延长超时时间。 |

编辑后可用 `rex config check` 检查。未知选项、类型错误、负数或非有限的超时值会触发配置错误。`characters` 至少包含一个 Rex 支持的可打印 ASCII 单键，不能包含空格。字母不区分大小写，重复键只计一次。

如果 `key` 或 `swap_key` 与编号键或取消键冲突，或两个触发键都启用且相同，插件会在注册快捷键前报错。检查时会识别修饰键别名和顺序。例如，`control+c` 与取消键 `ctrl+c` 冲突，`cmd+shift+e` 和 `shift+cmd+e` 也是同一个快捷键。`characters` 包含 `a` 时，`a` 和 `Shift+A` 都已用于选屏。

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

- **标题栏可见性**：编号展示在各分屏的标题栏（Pane Header）中，因此需要保持 Rex 分屏标题栏未全局隐藏。
- **点击当前原本已聚焦的分屏**：如果激活编号后鼠标点击的仍是当前已聚焦的同一个分屏，Rex 服务端不会产生焦点变化事件；此时按 `Esc`、`Ctrl+C` 或 `Cmd+E` 可立即退出，或等待 `timeout` 自动恢复（当 `timeout = 0` 时，请手动按 `Esc`、`Ctrl+C` 或 `Cmd+E` 退出）。

---

## 开源协议

[MIT](./LICENSE) © 2026 HeZai
