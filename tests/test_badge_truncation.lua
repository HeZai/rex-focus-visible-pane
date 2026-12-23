local setup = dofile("tests/rex_stub.lua")
local prefix = "🟠 1️⃣ 【 1 】 ━━━"
local function check(title, expected, opts)
  local s = setup(3, opts, title)
  s.run("focus_visible_pane")
  assert(s.blocks[1].label == expected and #expected <= 120, s.blocks[1].label)
  s.run("focus_visible_pane_cancel")
  for _, block in ipairs(s.blocks) do
    assert(block.label == title)
  end
end

check("", prefix)
check("zsh", prefix .. "  zsh")
check("中\0文\n\127\194\133🚀", prefix .. "  中文🚀", { focused_marker = "\t🟠\r" })
local room = 120 - #prefix - 2
for n = room - 1, room do
  check(("a"):rep(n), prefix .. "  " .. ("a"):rep(n))
end
local exact = "xx" .. ("字"):rep(28)
check(exact, prefix .. "  " .. exact)

-- 分别让截断点落在每种编码长度的所有字节位置。
for _, ch in ipairs { "a", "é", "中", "🚀" } do
  for pad = 0, #ch - 1 do
    local lead = ("x"):rep(pad)
    local keep = math.floor((room - #"…" - pad) / #ch)
    check(lead .. ch:rep(100), prefix .. "  " .. lead .. ch:rep(keep) .. "…")
  end
end
check("标题", ("蓝"):rep(39) .. "…", { focused_marker = ("蓝"):rep(50) })
print("标题截断和还原通过")
