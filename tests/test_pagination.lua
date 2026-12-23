local setup = dofile("tests/rex_stub.lua")

local s = setup(10)
assert(not s.key("tab") and not s.key("shift+tab") and not s.key("0"))
s.run("focus_visible_pane")
assert(not s.key("tab") and s.key("0") and s.win.focused_block_id == 10)

for _, count in ipairs { 11, 25 } do
  s = setup(count)
  local pages = math.ceil(count / 10)
  local last = (pages - 1) * 10 + 1
  s.run("focus_visible_pane")
  assert(s.blocks[1].label:find("[1/" .. pages .. "]", 1, true))
  local first = s.watcher
  local ok = pcall(s.run, "focus_visible_pane_page", { delta = 0.05 })
  assert(not ok and s.watcher == first and not first.stopped)
  assert(s.key("shift+tab"))
  assert(first.stopped and first.args.token ~= s.watcher.args.token)
  s.run("focus_visible_pane_cancel", { token = first.args.token })
  assert(s.blocks[1].label == "分屏1" and s.blocks[last].label:find("【 1 】", 1, true))
  assert(s.key("tab"))
  assert(s.blocks[last].label == "分屏" .. last)
  s.run("focus_visible_pane_page", { delta = -1 })
  assert(s.key(tostring(count % 10)) and s.win.focused_block_id == count)
  for i, b in ipairs(s.blocks) do
    assert(b.label == "分屏" .. i)
  end
end

local title = ("中"):rep(40)
s = setup(3, { characters = "12", next_page_key = "", prev_page_key = "1" }, title)
assert(not s.keys.tab and not s.keys["shift+tab"])
s.run("focus_visible_pane")
s.run("focus_visible_pane_page")
assert(s.blocks[3].label == "🔵 1️⃣ 【 1 】 [2/2] ━━━  " .. ("中"):rep(25) .. "…")
assert(s.key("escape") and s.blocks[3].label == title)
s = setup(3, { key = "tab", characters = "1", prev_page_key = "ctrl+c" })
assert(s.keys.tab == "focus_visible_pane")
s.run("focus_visible_pane")
assert(s.key("ctrl+c") and not s.key("1"))
print("分屏翻页、快捷键透传、过期监听隔离通过")
