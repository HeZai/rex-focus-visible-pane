#!/bin/sh
set -eu

lua_bin=${LUA:-lua}
set -- init.lua examples/init.lua
if [ -d tests ]; then
  set -- "$@" tests/*.lua
fi

"${LUAC:-luac}" -p "$@"
# WATCH_SCRIPT 在插件中是字符串，需要单独按 Lua 代码检查。
"$lua_bin" - <<'LUA'
assert(_VERSION == "Lua 5.1", "需要 Lua 5.1")
local src = assert(io.open("init.lua")):read("*a")
local script = assert(src:match("local%s+WATCH_SCRIPT%s*=%s*%[%[(.-)%]%]"), "找不到 WATCH_SCRIPT")
assert(loadstring(script, "WATCH_SCRIPT"))
LUA
luacheck --no-cache --codes "$@"
stylua --check "$@"

for test in tests/test_*.lua; do
  if [ -f "$test" ]; then
    "$lua_bin" "$test"
  fi
done
