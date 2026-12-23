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
print("双屏直换、选择自身取消、跨页交换和多字节标题还原通过")
