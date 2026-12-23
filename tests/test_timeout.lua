local setup = dofile("tests/rex_stub.lua")

-- 实际加载 rex do 的脚本，检查定时器和事件注册。
for _, seconds in ipairs { 0, 0.5, 15, 150 } do
  local s = setup(3, { timeout = seconds })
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
  if seconds > 0 then
    timer()
  else
    assert(not timer)
    s.win.focused_block_id = 2
    events.session_view_changed()
  end
  assert(w.stopped and not s.key("1"))
  for i, b in ipairs(s.blocks) do
    assert(b.label == "分屏" .. i)
  end
end

for _, key in ipairs { "escape", "ctrl+c", "2" } do
  local s = setup(3, { timeout = 0 })
  s.run("focus_visible_pane")
  assert(s.key(key) and s.watcher.stopped)
  assert(s.win.focused_block_id == (key == "2" and 2 or 1))
end
print("超时与切焦监听通过")
