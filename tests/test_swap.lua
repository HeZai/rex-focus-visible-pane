local setup = dofile("tests/rex_stub.lua")

local function prepare(count)
  local s = setup(count, { characters = "12" }, ("中"):rep(40))
  s.api.session.swap_blocks = function(args)
    assert(args.session_id == "s" and args.block_id == 1)
    assert(not s.swapped)
    s.swapped = args.other_block_id
  end
  s.run("swap_visible_pane")
  return s
end

local s = prepare(2)
assert(s.swapped == 2 and not s.watcher)

s = prepare(3)
s.run("focus_visible_pane_pick", { key = "1" })
assert(not s.swapped and s.watcher.stopped)

s = prepare(3)
s.run("focus_visible_pane_page")
local prefix = "🔄 1️⃣ 【 SWAP 1 】 [2/2] ━━━  "
local keep = math.floor((120 - #prefix - #"…") / 3)
assert(s.blocks[3].label == prefix .. ("中"):rep(keep) .. "…")
s.run("focus_visible_pane_pick", { key = "1" })
assert(s.swapped == 3 and s.watcher.stopped and s.win.focused_block_id == 1)
for _, block in ipairs(s.blocks) do
  assert(block.label == ("中"):rep(40))
end

-- 按键路径只告警，选屏键不能传给终端。
for action, method in pairs { swap_visible_pane = "swap_blocks", focus_visible_pane = "focus_block" } do
  for _, count in ipairs { 2, 3 } do
    s = setup(count)
    s.ctx.origin = count == 2 and "key" or nil
    s.api.session[method] = function()
      return nil, "目标已关闭"
    end
    s.run(action)
    if count == 3 then
      assert(s.key("2") and s.watcher.stopped)
    end
    assert(#s.warnings == 1 and s.warnings[1]:find("目标已关闭", 1, true))
    assert(not s.key("2") and s.win.focused_block_id == 1)
    for i, block in ipairs(s.blocks) do
      assert(block.label == "分屏" .. i)
    end
  end
end

-- 同一错误经显式动作调用时必须传回给调用方。
for _, count in ipairs { 2, 3 } do
  s = setup(count)
  s.ctx.origin = "api"
  s.api.session.swap_blocks = function()
    return nil, "拒绝交换"
  end
  local ok, err
  if count == 2 then
    ok, err = pcall(s.run, "swap_visible_pane")
  else
    s.run("swap_visible_pane")
    ok, err = pcall(s.run, "focus_visible_pane_pick", { key = "2" })
    assert(s.watcher.stopped and not s.key("2"))
  end
  assert(not ok and err == "拒绝交换" and #s.warnings == 0)
  for i, block in ipairs(s.blocks) do
    assert(block.label == "分屏" .. i)
  end
end
print("双屏直换、跨页交换、标题还原和显式交换错误传播通过")
