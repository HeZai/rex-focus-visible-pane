local setup = dofile("tests/rex_stub.lua")

-- 监听通知尚未到达时，按键仍应结束选择，但不能使用过期的分屏编号。
local function stale_selection(action, change, key)
  local s = setup(4, { characters = "12" })
  local floating = s.float_last()
  local function unexpected()
    error("布局失效后仍尝试切焦或交换")
  end
  s.api.session.focus_block = unexpected
  s.api.session.swap_blocks = unexpected
  s.run(action)
  change(s, floating)
  assert(s.key(key) and s.watcher.stopped)
  assert(not s.key(key) and not s.key("2"))
  for i, block in ipairs(s.blocks) do
    assert(block.label == "分屏" .. i)
  end
end

local function reorder(s)
  local split = s.win.layers[1].layout.split
  local second, third = split.before.split.after, split.after
  second.rect, third.rect = third.rect, second.rect
end

for _, action in ipairs { "focus_visible_pane", "swap_visible_pane" } do
  stale_selection(action, reorder, "2")
  stale_selection(action, function(s)
    s.win.focused_block_id = 3
  end, "2")
  stale_selection(action, function(s)
    s.api.session.view = function()
      return nil, "读取失败"
    end
  end, "2")
  for _, axis in ipairs { 3, 4 } do
    for _, key in ipairs { "2", "tab" } do
      stale_selection(action, function(_, floating)
        local rect = floating.layout.rect
        rect[axis] = rect[axis] / 2
      end, key)
    end
  end
end

-- 显式交换的目标已失效时，调用方也需要知道交换未执行。
local s = setup(4)
s.float_last()
s.run("swap_visible_pane")
reorder(s)
local ok, err = pcall(s.run, "focus_visible_pane_pick", { key = "2" })
assert(not ok and tostring(err):find("布局", 1, true) and s.watcher.stopped)

-- 空闲、取消、未分配的编号都不额外读取视图，有效选择只检查一次。
s = setup(3)
local view, reads = s.api.session.view, 0
s.api.session.view = function()
  reads = reads + 1
  return view()
end
assert(not s.key("2") and reads == 0)
for _, key in ipairs { "escape", "ctrl+c", "9" } do
  s.run("focus_visible_pane")
  reads = 0
  assert(s.key(key) and reads == 0)
end
s.run("focus_visible_pane")
reads = 0
assert(s.key("2") and reads == 1 and s.win.focused_block_id == 2)
print("选屏前布局校验、失效按键消费和视图读取次数通过")
