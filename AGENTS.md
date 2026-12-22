# AGENTS.md

Guidelines and local verification commands for contributors and coding agents working on `rex-focus-visible-pane`.

## Runtime & Scope

- Target runtime: **Lua 5.1** (Rex Lua extension API; `rex` is the host-provided global).
- Primary source files:
  - `init.lua` — main Rex extension module (includes embedded `WATCH_SCRIPT` executed via `rex do -e`).
  - `examples/init.lua` — user configuration example.
- Rex Server is macOS-only and unavailable in Linux CI, so automated checks validate Lua 5.1 syntax, static analysis, and formatting.

## Local Verification Commands

Run the exact same checks executed by `.github/workflows/ci.yml` before pushing changes:

### 1. Lua 5.1 syntax check (including embedded `WATCH_SCRIPT`)

```bash
set -euo pipefail
luac -p init.lua examples/init.lua
watch_script="$(mktemp)"
trap 'rm -f "$watch_script"' EXIT
lua -e '
  local f = assert(io.open("init.lua", "r"))
  local src = f:read("*a")
  f:close()
  local script = assert(src:match("local%s+WATCH_SCRIPT%s*=%s*%[%[\n?(.-)%]%]"), "WATCH_SCRIPT not found in init.lua")
  io.write(script)
' > "$watch_script"
luac -p "$watch_script"
```

### 2. Lint with `luacheck`

Uses `.luacheckrc` (`std = "lua51"`, `read_globals = { "rex" }`, `max_line_length = 130`):

```bash
luacheck --no-cache --std lua51 --read-globals rex --codes -- init.lua examples/init.lua
```

### 3. Check formatting with `stylua`

Uses `stylua.toml` (`column_width = 130`, `indent_type = "Spaces"`, `indent_width = 2`, `call_parentheses = "NoSingleTable"`):

```bash
stylua --check init.lua examples/init.lua
```

To auto-format files locally:

```bash
stylua init.lua examples/init.lua
```
