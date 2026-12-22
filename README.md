<div align="center">

# rex-focus-visible-pane

**Kitty-style `focus_visible_window` (`Cmd+E`) single-key pane switching for [Rex](https://www.superlogical.com/rex) — written in 100% pure Rex Lua.**

[![Rex](https://img.shields.io/badge/Rex-Lua%20Extension-1e66f5?style=flat-square)](https://www.superlogical.com/rex/docs)
[![Lua](https://img.shields.io/badge/Lua-5.1-2C2D72?style=flat-square&logo=lua&logoColor=white)](https://www.superlogical.com/rex/docs/reference/lua)
[![Zero Config](https://img.shields.io/badge/Rex%20Settings-Zero%20Changes-fe640b?style=flat-square)](#why-this-design)
[![License: MIT](https://img.shields.io/badge/License-MIT-2ea043?style=flat-square)](./LICENSE)

**English** | [简体中文](./README.zh-CN.md)

![rex-focus-visible-pane demo with multiple coding agents](./assets/demo.jpg)

*Jumping across 4 live panes (Claude Code, Antigravity CLI, OpenAI Codex, Shell) with `Cmd+E` → single key `1`–`4`.*

</div>

---

## Motivation

Before moving to **Rex**, I relied heavily on **kitty**'s `focus_visible_window` (`map cmd+e focus_visible_window`). When running multiple AI coding agents side by side in split panes (such as Claude Code, Codex, Antigravity CLI, and a build/test shell), pressing `Cmd+E` followed by a single number to jump straight to any pane is drastically faster than cycling panes or pressing directional arrows repeatedly.

Rex currently does not ship a built-in equivalent to kitty's `focus_visible_window` or tmux's `display-panes`. This extension brings that exact workflow to Rex using **only Rex's official Lua API** — with **zero external binaries**, **zero macOS permissions**, and **zero changes required to your Rex app settings**.

---

## Features

- **Exact kitty `focus_visible_window` flow**
  - **1 visible pane**: no-op.
  - **2 visible panes**: toggles directly to the other pane instantaneously without entering selection mode.
  - **3+ visible panes**: highlights every visible pane header in reading order (top-to-bottom, left-to-right) with high-contrast badges (`🟠` for the currently focused pane, `🔵` for others), reveals headers automatically via `client.pane_header.reveal`, and lets you jump with a **single keypress** (`1`–`9`, `0`).
- **Works with `always_show`, `on_hover`, and `hidden` pane headers**
  - Automatically invokes `client.pane_header.reveal` when entering selection so numbered badges appear immediately even when Rex pane headers are set to `on_hover` or `hidden`.
  - Optionally falls back to Rex's native `rex.ui.pick` title list (`picker_fallback = "on_error"` by default, or `"always"` to skip header badges completely) without editing Rex's pane header preference.
- **Zero visual clutter & zero Rex config changes**
  - No floating windows or extra pane action bars.
  - No `rex.mode` usage (avoids Rex's delayed key-mode hints overlay).
  - No Remote Control toggle or Pane Header setting modifications needed.
- **Smart auto-exit on manual actions**
  - Clicking another pane with the mouse, moving focus via directional shortcuts, switching tabs, resizing/closing/zooming splits, or waiting past the timeout automatically exits selection mode and restores every pane's original label losslessly.
- **Layout-aware**
  - Supports nested splits, non-minimized floating panes, and zoomed panes.
- **Zero typing interference**
  - Only binds digit keys (`1`–`9`, `0`) plus `Esc` and `Ctrl+C` as passthrough Lua handlers (`return false` when inactive); everyday letter keys (`a`–`z`), `Space`, and `Enter` are never intercepted.

---

## Requirements

- [Rex](https://www.superlogical.com/rex) (tested on Rex for Mac `1.0.0` / Rex Server `1.0.1`, API revision `31`)
- Works out of the box with `always_show`, `on_hover`, and `hidden` pane header modes (via automatic `client.pane_header.reveal` and optional `rex.ui.pick` fallback)

---

## Installation

### Option 1: Git Clone (Recommended)

1. Clone this repository into your Rex configuration directory:

   ```sh
   git clone https://github.com/HeZai/rex-focus-visible-pane.git ~/.config/rex/rex-focus-visible-pane
   ```

2. Load the extension in `~/.config/rex/init.lua`:

   ```lua
   require("rex-focus-visible-pane").setup({
     key = "cmd+e",
   })
   ```

   > See [`examples/init.lua`](./examples/init.lua) for a full configuration template.

3. Validate and reload your Rex configuration:

   ```sh
   rex config check && rex config reload
   ```

### Option 2: Single-File Install

Copy [`init.lua`](./init.lua) to `~/.config/rex/focus_visible_pane.lua`, then add this line to `~/.config/rex/init.lua`:

```lua
require("focus_visible_pane").setup()
```

Run `rex config check && rex config reload` to apply.

### Upgrading (Option 1)

```sh
git -C ~/.config/rex/rex-focus-visible-pane pull && rex config reload
```

---

## Usage

| Action | Shortcut / Trigger | Behavior |
| --- | --- | --- |
| Trigger switcher | `Cmd+E` (configurable) | 2 panes: instant toggle; 3+ panes: show numbered headers |
| Jump to pane | `1` – `9`, `0` | Immediately focus that pane and restore all labels |
| Cancel selection | `Esc`, `Ctrl+C`, or `Cmd+E` again | Cancel and restore all original pane labels |
| Manual interaction | Click another pane / direction focus / switch tab | Automatically exit selection mode and restore all labels |
| Auto-expire | Wait `15s` (configurable) | Automatically exit selection mode and restore all labels |

You can also trigger the action from Rex's **Command Palette** (`Shift+Cmd+P` → `Focus Visible Pane`) or CLI (`rex do focus_visible_pane`).

---

## Configuration

All options are optional. Pass them into `setup({...})` in `~/.config/rex/init.lua`:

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

| Option | Type | Default | Description |
| --- | --- | --- | --- |
| `key` | `string` | `"cmd+e"` | Shortcut to trigger visible pane switching. Set to `""` to bind manually via `rex.bind`. |
| `characters` | `string` | `"1234567890"` | Ordered pool of single-key hints. Extend with letters (e.g. `"1234567890ABCDEFGHIJKLMNOPQRSTUVWXYZ"`) if you regularly open 10+ splits in one tab. |
| `skip_when_two` | `boolean` | `true` | Immediately switch to the other pane when only 2 panes are visible (matches kitty). Set to `false` to always show numbered labels. |
| `focused_marker` | `string` | `"🟠"` | Indicator prefix shown on the currently focused pane. |
| `normal_marker` | `string` | `"🔵"` | Indicator prefix shown on all other visible panes. |
| `timeout` | `number` | `15` | Seconds of inactivity before automatically exiting selection mode and restoring original labels. |
| `reveal_headers` | `boolean` | `true` | Invoke Rex's `client.pane_header.reveal` action when entering numbered selection so badges appear in `on_hover` and `hidden` header modes. Set to `false` for legacy behavior. |
| `picker_fallback` | `string` | `"on_error"` | Controls `rex.ui.pick` fallback: `"on_error"` restores labels and opens the picker if `client.pane_header.reveal` fails; `"always"` opens the picker directly without relabeling blocks or capturing digit keys; `"never"` disables picker fallback. |

---

## Why This Design?

Rex's Lua API provides two built-in UI surfaces (`rex.ui.pick` in the Command Palette and `rex.session.new_layer` floating terminal blocks) plus `rex.mode` for modal key tables. In practice:

- `rex.mode` triggers Rex's built-in key-mode hints popup after ~1 second, which cannot currently be disabled per mode.
- `rex.session.new_layer` renders Rex's standard floating-pane header/action bar unless global pane headers are hidden.
- `rex.ui.pick` requires filtering + pressing `Enter` instead of a single keystroke.

To keep **zero external dependencies**, **zero Rex settings changes**, and **true single-key switching**, `rex-focus-visible-pane` combines:

1. **Lossless temporary pane relabeling** (`rex.session.set_block_label`) with high-contrast emoji & bracketed numbers (`🟠 1️⃣ 【 1 】 ━━━`).
2. **Function key bindings** (`rex.bind(key, fn)`) that intercept digits only while selection is active and immediately return `false` otherwise.
3. **On-demand short-lived event watcher** (`rex.exec.start` → `rex do`) spawned only while selection is active and terminated immediately on pick/cancel/timeout — detecting manual mouse pane clicks, directional focus changes, tab switches, layout edits, and timeout cleanly with no background daemon left running.

---

## Notes & Limitations

- **Pane header modes (`always_show`, `on_hover`, `hidden`)**: With `reveal_headers = true` (default), entering numbered selection calls `client.pane_header.reveal` so headers appear immediately without permanently changing Rex's `client.setting.interface.panes.headers` preference. If `client.pane_header.reveal` is unavailable in the current client context and `picker_fallback = "on_error"` (default), any temporary labels are restored and `rex.ui.pick` opens with visible panes in reading order. Users who prefer never showing headers can set `picker_fallback = "always"`.
- **Clicking the already-focused pane**: Clicking a pane that *already* holds focus does not emit a focus-change event from Rex Server; press `Esc` / `Cmd+E` to dismiss immediately, or let it auto-restore after `timeout`.

---

## License

[MIT](./LICENSE) © 2026 HeZai
