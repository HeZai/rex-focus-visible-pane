local setup = dofile("tests/rex_stub.lua")

for _, opts in ipairs { {}, { timeout = 0 }, { timeout = 0.5 } } do
  local s = setup(3, opts)
  assert(s.keys["cmd+e"] == "focus_visible_pane" and s.keys["0"] and s.keys.escape and s.keys["ctrl+c"])
end

local custom = setup(2, { key = "", skip_when_two = false, characters = "12aA2b,-", focused_marker = "*" })
assert(not custom.keys["cmd+e"] and custom.keys.a and custom.keys["shift+a"] and custom.keys[","] and custom.keys["-"])
custom.run("focus_visible_pane")
assert(custom.blocks[1].label:sub(1, 1) == "*")

-- 配置有误时不应留下已注册的动作或快捷键。
local registered = false
local function register()
  registered = true
end
_G.rex = { action = register, bind = register }
local plugin = dofile("init.lua")
local function reject(opts, field)
  local ok, err = pcall(plugin.setup, opts)
  assert(not ok and err:find(field, 1, true), tostring(err))
  assert(not registered)
end

reject(false, "table")
reject("cmd+e", "table")
reject({ skip_two = true }, "skip_two")
reject({ [1] = true }, "unknown")
for key, value in pairs { key = false, focused_marker = 0, normal_marker = {}, skip_when_two = 1, characters = 123 } do
  reject({ [key] = value }, key)
end
for _, value in ipairs { -1, 0 / 0, math.huge, -math.huge, "15", false } do
  reject({ timeout = value }, "timeout")
end
reject(setmetatable({}, { __index = { timeout = "15" } }), "timeout")
for _, key in ipairs { "1", "A", "shift+a", "SHIFT+A", "escape", "ESC", "CTRL+C" } do
  reject({ key = key, characters = "1a" }, "key conflicts")
  reject({ swap_key = key, characters = "1a" }, "swap_key conflicts")
end
reject({ swap_key = "CMD+E" }, "swap_key conflicts")
for _, key in ipairs { "control+c", " Control + C ", "ctrl+ctrl+c", "c+ctrl" } do
  reject({ key = key }, "key conflicts")
  reject({ swap_key = key }, "swap_key conflicts")
end
for _, key in ipairs { "cmd+shift+e", "Command+Shift+E", "super+shift+e", "meta+shift+e", "win+shift+e" } do
  reject({ key = key, swap_key = "shift+cmd+e" }, "swap_key conflicts")
end
reject({ key = "opt+control+x", swap_key = "CTRL+OPTION+X" }, "swap_key conflicts")
reject({ key = "control+b>cmd+shift+e", swap_key = "ctrl+b>shift+cmd+e" }, "swap_key conflicts")
reject({ key = "plus", characters = "+" }, "key conflicts")
reject({ key = "bracketleft", characters = "[" }, "key conflicts")

-- 翻页键应让位于等价的已有快捷键，互相冲突时保留第一个。
local pages = setup(3, { key = "cmd+shift+e", next_page_key = "shift+cmd+e", prev_page_key = "control+c" })
assert(pages.keys["cmd+shift+e"] == "focus_visible_pane" and not pages.keys["shift+cmd+e"] and not pages.keys["control+c"])
pages = setup(3, { next_page_key = "option+shift+e", prev_page_key = "shift+alt+e" })
assert(pages.keys["option+shift+e"] and not pages.keys["shift+alt+e"])
local distinct = setup(3, { key = "ctrl+b>c", swap_key = "ctrl+c>b", characters = "c" })
assert(distinct.keys["ctrl+b>c"] and distinct.keys["ctrl+c>b"] and distinct.keys.c)
for _, value in ipairs { "", "1 2", "abc\n", "中文" } do
  reject({ characters = value }, "characters")
end
print("配置校验通过")
