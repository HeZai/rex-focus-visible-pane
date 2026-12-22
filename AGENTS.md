# AGENTS.md

## Project Overview

`rex-focus-visible-pane` is a pure Lua 5.1 extension for [Rex](https://www.superlogical.com/rex).
All Lua code in this repository (`init.lua` and `examples/init.lua`) must remain strictly compatible with **Lua 5.1** and Rex's runtime global `rex`.

## Local Setup

Install the required tools (`pre-commit`, `luacheck`, `stylua`, and `luarocks` for the `luacheck` pre-commit hook), then install the Git pre-commit hook:

```sh
pre-commit install
```

## Verification Commands

Run the full pre-commit suite (matching the hooks executed on `git commit`) before pushing or opening a pull request:

```sh
pre-commit run --all-files
```

You can also invoke the individual Lua checks directly:

```sh
# Lint all tracked Lua files against Lua 5.1 rules (.luacheckrc)
luacheck init.lua examples/init.lua

# Verify formatting without modifying files (stylua.toml)
stylua --check init.lua examples/init.lua

# Auto-format Lua files if stylua --check reports a diff
stylua init.lua examples/init.lua
```

## Guardrails

- Do not disable `luacheck` rules, add unjustified inline suppressions, or bypass pre-commit hooks (e.g., `--no-verify`).
- Keep `init.lua` and `examples/init.lua` compatible with Lua 5.1 (`std = "lua51"` in `.luacheckrc`, `syntax = "Lua51"` in `stylua.toml`).
- Only declare genuine Rex runtime globals in `.luacheckrc` (`read_globals = { "rex" }`).
- Keep 2-space indentation and Unix line endings per `stylua.toml`.
