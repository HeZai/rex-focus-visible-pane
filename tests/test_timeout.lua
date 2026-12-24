local setup = dofile("tests/rex_stub.lua")

-- 实际加载 rex do 的脚本，检查定时器和事件注册。
local function listen(s, seconds)
  s.run("focus_visible_pane")
  local w = s.watcher
  local flags = {}
  for i, arg in ipairs(w.cmd) do
    flags[arg] = w.cmd[i + 1]
  end
  local expected = seconds > 0 and (math.ceil(seconds + 2) .. "s") or nil
  assert(flags["--for"] == expected)
  local events, timer = {}
  local api = {
    args = w.args,
    session = s.api.session,
    invoke = s.run,
    stop = function() end,
    on = function(name, fn)
      events[name] = fn
    end,
    after = function(delay, fn)
      assert(delay == seconds and seconds > 0)
      timer = fn
    end,
  }
  local script = assert(loadstring(flags["-e"]))
  setfenv(script, setmetatable({ rex = api }, { __index = _G }))
  script()
  assert(not w.stopped)
  return events, timer
end

for _, seconds in ipairs { 0, 0.5, 15, 150 } do
  local s = setup(3, { timeout = seconds })
  local events, timer = listen(s, seconds)
  if seconds > 0 then
    timer()
  else
    assert(not timer)
    s.win.focused_block_id = 2
    events.session_view_changed()
  end
  assert(s.watcher.stopped and not s.key("1"))
  for i, b in ipairs(s.blocks) do
    assert(b.label == "分屏" .. i)
  end
end

-- 当前焦点和总分屏数不变时，浮层的可见性变化也应立即结束选择。
for _, minimized in ipairs { true, false } do
  local s = setup(4, { timeout = 0 })
  local floating = s.float_last()
  floating.state = minimized and "minimized" or "normal"
  local events = listen(s, 0)
  floating.state = minimized and "normal" or "minimized"
  events.session_view_changed()
  assert(s.watcher.stopped and not s.key("1"))
  for i, block in ipairs(s.blocks) do
    assert(block.label == "分屏" .. i)
  end
end

for _, axis in ipairs { 3, 4 } do
  local s = setup(4, { timeout = 0 })
  local rect = s.float_last().layout.rect
  local events = listen(s, 0)
  events.session_view_changed()
  assert(not s.watcher.stopped)
  rect[axis] = rect[axis] / 2
  events.session_view_changed()
  assert(s.watcher.stopped and not s.key("2") and s.blocks[4].label == "分屏4")
end

local function check_layout_change(change)
  local s = setup(3, { timeout = 0 })
  local events = listen(s, 0)
  change(s.win)
  events.session_view_changed()
  assert(s.watcher.stopped and not s.key("1"))
end

check_layout_change(function(win)
  win.tiled_zoomed_block_id = 1
end)
check_layout_change(function(win)
  local pair = win.layers[1].layout.split.before.split
  pair.before.rect, pair.after.rect = pair.after.rect, pair.before.rect
end)

for _, key in ipairs { "escape", "ctrl+c", "2" } do
  local s = setup(3, { timeout = 0 })
  s.run("focus_visible_pane")
  assert(s.key(key) and s.watcher.stopped)
  assert(s.win.focused_block_id == (key == "2" and 2 or 1))
end
print("超时、切焦和可见布局变化监听通过")
