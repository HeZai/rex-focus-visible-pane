local setup = dofile("tests/rex_stub.lua")

local function pane(id, x, y)
  return { block_id = id, rect = { x, y, 0.1, 0.1 } }
end

local function check_order(s, ids)
  s.run("focus_visible_pane")
  for n, id in ipairs(ids) do
    assert(s.blocks[id].label:find("【 " .. n .. " 】", 1, true), s.blocks[id].label)
  end
end

-- 相邻高度差均为 0.015，第三个分屏距行首 0.03，应另起一行。
for _, order in ipairs { "123", "132", "213", "231", "312", "321" } do
  local s = setup(3)
  s.win.layers = {}
  for digit in order:gmatch(".") do
    local id = tonumber(digit)
    local node = pane(id, 0.9 - (id - 1) * 0.4, (id - 1) * 0.015)
    table.insert(s.win.layers, { kind = "floating", bounds = node.rect, layout = node, blocks = { s.blocks[id] } })
  end
  check_order(s, { 2, 1, 3 })
end

-- 浮层子分屏的 rect 已是窗口坐标。重叠时平铺优先，浮层之间按 ID 排序。
local s = setup(4)
s.win.layers = {
  { kind = "tiled", layout = pane(4, 0.25, 0), blocks = { s.blocks[4] } },
  {
    kind = "floating",
    bounds = { 0.25, 0, 0.4, 0.3 },
    layout = { split = { before = pane(2, 0.25, 0), after = pane(3, 0.45, 0) } },
    blocks = { s.blocks[2], s.blocks[3] },
  },
  { kind = "floating", bounds = { 0.25, 0, 0.6, 0.2 }, layout = pane(1, 0.25, 0), blocks = { s.blocks[1] } },
}
check_order(s, { 4, 1, 2, 3 })
print("错位浮层、嵌套分屏和重叠分屏编号顺序通过")
