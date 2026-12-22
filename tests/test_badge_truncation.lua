-- Standalone Lua 5.1 unit tests for UTF-8-safe pane badge label truncation.
-- Run from repository root: lua5.1 tests/test_badge_truncation.lua

local ELLIPSIS = "…"

-- Strict RFC 3629 UTF-8 validator in pure Lua 5.1
local function is_valid_utf8(s)
  local i = 1
  local len = #s
  while i <= len do
    local b1 = s:byte(i)
    if b1 <= 0x7F then
      i = i + 1
    elseif b1 >= 0xC2 and b1 <= 0xDF then
      local b2 = s:byte(i + 1)
      if not b2 or b2 < 0x80 or b2 > 0xBF then
        return false, string.format("invalid 2-byte sequence at byte %d", i)
      end
      i = i + 2
    elseif b1 >= 0xE0 and b1 <= 0xEF then
      local b2, b3 = s:byte(i + 1, i + 2)
      if not b2 or not b3 then
        return false, string.format("truncated 3-byte sequence at byte %d", i)
      end
      if b1 == 0xE0 and (b2 < 0xA0 or b2 > 0xBF) then
        return false, string.format("overlong 3-byte sequence at byte %d", i)
      elseif b1 == 0xED and (b2 < 0x80 or b2 > 0x9F) then
        return false, string.format("UTF-16 surrogate at byte %d", i)
      elseif b2 < 0x80 or b2 > 0xBF then
        return false, string.format("invalid 3-byte continuation at byte %d", i + 1)
      end
      if b3 < 0x80 or b3 > 0xBF then
        return false, string.format("invalid 3-byte continuation at byte %d", i + 2)
      end
      i = i + 3
    elseif b1 >= 0xF0 and b1 <= 0xF4 then
      local b2, b3, b4 = s:byte(i + 1, i + 3)
      if not b2 or not b3 or not b4 then
        return false, string.format("truncated 4-byte sequence at byte %d", i)
      end
      if b1 == 0xF0 and (b2 < 0x90 or b2 > 0xBF) then
        return false, string.format("overlong 4-byte sequence at byte %d", i)
      elseif b1 == 0xF4 and (b2 < 0x80 or b2 > 0x8F) then
        return false, string.format("codepoint above U+10FFFF at byte %d", i)
      elseif b2 < 0x80 or b2 > 0xBF then
        return false, string.format("invalid 4-byte continuation at byte %d", i + 1)
      end
      if b3 < 0x80 or b3 > 0xBF or b4 < 0x80 or b4 > 0xBF then
        return false, string.format("invalid 4-byte continuation at byte %d", i)
      end
      i = i + 4
    else
      return false, string.format("invalid leading byte 0x%02X at byte %d", b1, i)
    end
  end
  return true
end

local function ends_with(s, suffix)
  return #s >= #suffix and s:sub(#s - #suffix + 1) == suffix
end

local passed = 0
local function check(name, fn)
  fn()
  passed = passed + 1
  print("PASS: " .. name)
end

-- Build a minimal mocked `rex` runtime to load and exercise init.lua end-to-end
local actions = {}
local set_labels = {}
local current_view = nil

_G.rex = {
  action = function(spec)
    actions[spec.name] = spec
  end,
  bind = function() end,
  exec = setmetatable({
    start = function() return nil end,
  }, {
    __call = function() return { ok = false } end,
  }),
  json = {
    encode = function() return "{}" end,
  },
  session = {
    view = function()
      return current_view
    end,
    set_block_label = function(args)
      set_labels[args.block_id] = args.label
      return { revision = 2 }
    end,
    focus_block = function() end,
  },
}

local plugin = dofile("init.lua")

-- Extract local `truncate_utf8` via debug.getupvalue for direct edge-case testing
local function find_upvalue(fn, target_name)
  local idx = 1
  while true do
    local name, value = debug.getupvalue(fn, idx)
    if not name then
      return nil
    end
    if name == target_name then
      return value
    end
    idx = idx + 1
  end
end

local begin_selection = assert(find_upvalue(plugin.setup, "begin_selection"), "begin_selection upvalue not found")
local format_badge_label = assert(find_upvalue(begin_selection, "format_badge_label"), "format_badge_label upvalue not found")
local truncate_utf8 = assert(find_upvalue(format_badge_label, "truncate_utf8"), "truncate_utf8 upvalue not found")

-- Helper to run selection mode with 3 panes and return formatted labels + restored labels
local function run_badge_flow(titles, opts)
  actions = {}
  set_labels = {}
  plugin.setup(opts)

  current_view = {
    session_id = "sess-1",
    revision = 1,
    active_window_id = "win-1",
    windows = {
      {
        window_id = "win-1",
        focused_block_id = "b1",
        layers = {
          {
            kind = "tiled",
            layout = {
              split = {
                before = { block_id = "b1", rect = { 0, 0, 0.33, 1 } },
                after = {
                  split = {
                    before = { block_id = "b2", rect = { 0.33, 0, 0.33, 1 } },
                    after = { block_id = "b3", rect = { 0.66, 0, 0.34, 1 } },
                  },
                },
              },
            },
            blocks = {
              { block_id = "b1", label = titles[1] },
              { block_id = "b2", label = titles[2] },
              { block_id = "b3", label = titles[3] },
            },
          },
        },
      },
    },
  }

  -- Enter selection mode
  actions.focus_visible_pane.run({ session_id = "sess-1" })
  local formatted = {
    b1 = set_labels.b1,
    b2 = set_labels.b2,
    b3 = set_labels.b3,
  }

  -- Cancel selection mode and capture restored labels
  set_labels = {}
  actions.focus_visible_pane.run({ session_id = "sess-1" })
  local restored = {
    b1 = set_labels.b1,
    b2 = set_labels.b2,
    b3 = set_labels.b3,
  }

  return formatted, restored
end

local function assert_valid_badge(label, expect_truncated, desc)
  local ok, err = is_valid_utf8(label)
  assert(ok, string.format("%s: invalid UTF-8 (%s)", desc, tostring(err)))
  assert(#label <= 120, string.format("%s: exceeded 120 bytes (%d bytes)", desc, #label))
  if expect_truncated then
    assert(ends_with(label, ELLIPSIS), string.format("%s: expected ellipsis at end, got %q", desc, label))
  else
    assert(not ends_with(label, ELLIPSIS), string.format("%s: unexpected ellipsis at end, got %q", desc, label))
  end
end

-- 1. Empty and short ASCII titles
check("empty and short ASCII titles remain unchanged without ellipsis", function()
  local formatted, restored = run_badge_flow({ "", "zsh", "Claude Code - main" })
  assert_valid_badge(formatted.b1, false, "empty title")
  assert_valid_badge(formatted.b2, false, "short ascii 1")
  assert_valid_badge(formatted.b3, false, "short ascii 2")
  assert(formatted.b1 == "🟠 1️⃣ 【 1 】 ━━━", "unexpected empty badge: " .. formatted.b1)
  assert(formatted.b2 == "🔵 2️⃣ 【 2 】 ━━━  zsh", "unexpected short badge: " .. formatted.b2)
  assert(formatted.b3 == "🔵 3️⃣ 【 3 】 ━━━  Claude Code - main", "unexpected short badge 3: " .. formatted.b3)
  assert(restored.b1 == "" and restored.b2 == "zsh" and restored.b3 == "Claude Code - main", "original labels not restored")
end)

-- 2. 90-character ASCII title (32-byte prefix + 2 spaces + 90 = 124 bytes > 120)
check("90-character ASCII title truncates to 120 bytes with ellipsis", function()
  local title90 = string.rep("a", 90)
  local formatted, restored = run_badge_flow({ title90, "b", "c" })
  assert_valid_badge(formatted.b1, true, "90-char ASCII")
  assert(#formatted.b1 == 120, "expected exact 120 bytes for ASCII truncation, got " .. #formatted.b1)
  assert(restored.b1 == title90, "90-char original label not restored verbatim")
end)

-- 3. 30-character and 133-byte Chinese titles
check("30-character and 133-byte Chinese titles truncate cleanly at UTF-8 boundaries", function()
  local zh30 = string.rep("中", 30) -- 90 bytes; total = 32 + 2 + 90 = 124 bytes
  local zh_long = "中文分屏标题测试项目开发调试终端窗口会话日志输出实时监控面板状态分析工具集锦" .. string.rep("汉", 15)
  assert(#zh_long >= 133, "expected long Chinese title >= 133 bytes")

  local formatted, restored = run_badge_flow({ zh30, zh_long, "普通中文" })
  assert_valid_badge(formatted.b1, true, "30-char Chinese")
  assert_valid_badge(formatted.b2, true, "133+ byte Chinese")
  assert_valid_badge(formatted.b3, false, "short Chinese")
  -- 32 + 2 = 34 bytes prefix; limit = 117; 117 - 34 = 83 bytes -> floor(83/3) = 27 chars = 81 bytes -> total 34 + 81 + 3 = 118 bytes
  assert(#formatted.b1 == 118, "expected 118 bytes for 30-char Chinese, got " .. #formatted.b1)
  assert(restored.b1 == zh30 and restored.b2 == zh_long, "Chinese original labels not restored verbatim")
end)

-- 4. 2-byte UTF-8 characters (e.g. accented Latin / Cyrillic)
check("2-byte UTF-8 characters truncate cleanly at all alignments", function()
  for pad = 0, 1 do
    local title = string.rep("x", pad) .. string.rep("é", 50)
    local formatted = run_badge_flow({ title, "b", "c" })
    assert_valid_badge(formatted.b1, true, "2-byte UTF-8 pad=" .. pad)
  end
end)

-- 5. 4-byte emoji titles at all byte-offset alignments (0, 1, 2, 3)
check("4-byte emoji titles truncate cleanly at all byte alignments", function()
  for pad = 0, 3 do
    local title = string.rep("x", pad) .. string.rep("🚀", 30)
    local formatted, restored = run_badge_flow({ title, "b", "c" })
    assert_valid_badge(formatted.b1, true, "4-byte emoji pad=" .. pad)
    assert(restored.b1 == title, "emoji original label not restored")
  end
end)

-- 6. Exact boundary lengths: 119, 120, 121 bytes (ASCII and multi-byte)
check("exact boundary lengths (119, 120, 121 bytes) behave accurately", function()
  -- Prefix "🟠 1️⃣ 【 1 】 ━━━  " is 34 bytes
  local prefix_len = #"🟠 1️⃣ 【 1 】 ━━━  "
  assert(prefix_len == 34, "expected 34-byte prefix with separator, got " .. prefix_len)

  -- ASCII: 85 -> 119 bytes, 86 -> 120 bytes, 87 -> 121 bytes
  local t119 = string.rep("a", 119 - prefix_len)
  local t120 = string.rep("a", 120 - prefix_len)
  local t121 = string.rep("a", 121 - prefix_len)
  local formatted = run_badge_flow({ t119, t120, t121 })
  assert_valid_badge(formatted.b1, false, "ASCII 119 bytes")
  assert(#formatted.b1 == 119)
  assert_valid_badge(formatted.b2, false, "ASCII 120 bytes")
  assert(#formatted.b2 == 120)
  assert_valid_badge(formatted.b3, true, "ASCII 121 bytes")
  assert(#formatted.b3 == 120)

  -- Chinese exact 120 bytes: 34 + 2 + 28*3 = 120 bytes, and 121 bytes: + "a"
  local zh120 = "xx" .. string.rep("字", 28) -- 86 bytes -> total 120 bytes
  local zh121 = zh120 .. "a"                -- 87 bytes -> total 121 bytes
  local zh123 = zh120 .. "字"               -- 89 bytes -> total 123 bytes
  local formatted_zh = run_badge_flow({ zh120, zh121, zh123 })
  assert_valid_badge(formatted_zh.b1, false, "Chinese exact 120 bytes")
  assert(#formatted_zh.b1 == 120)
  assert_valid_badge(formatted_zh.b2, true, "Chinese 121 bytes")
  assert_valid_badge(formatted_zh.b3, true, "Chinese 123 bytes")
end)

-- 7. Custom long focused_marker and normal_marker strings
check("custom long focused_marker and normal_marker truncate safely", function()
  local long_focused = string.rep("🟠", 35) -- 140 bytes of 4-byte emoji
  local long_normal = string.rep("蓝", 45)  -- 135 bytes of 3-byte Chinese
  local formatted = run_badge_flow({ "title1", "title2", "title3" }, {
    focused_marker = long_focused,
    normal_marker = long_normal,
  })
  assert_valid_badge(formatted.b1, true, "long focused_marker")
  assert_valid_badge(formatted.b2, true, "long normal_marker")
end)

-- 8. Direct truncate_utf8 edge cases (max_bytes <= 3, 0, negative, 4-byte emoji clamp to 0)
check("truncate_utf8 handles max_bytes <= 3 and walk-back clamp to 0", function()
  assert(truncate_utf8("hello", 0) == "")
  assert(truncate_utf8("hello", -5) == "")
  assert(truncate_utf8("abc", 3) == "abc")
  assert(truncate_utf8("abcdef", 3) == "abc")
  assert(truncate_utf8("abcdef", 2) == "ab")
  assert(truncate_utf8("abcdef", 1) == "a")

  -- 3-byte Chinese with max_bytes <= 3 (no ellipsis)
  assert(truncate_utf8("中文", 3) == "中")
  assert(truncate_utf8("中文", 2) == "")
  assert(truncate_utf8("中文", 1) == "")
  assert(truncate_utf8("a中", 3) == "a")

  -- 4-byte emoji with max_bytes <= 4
  assert(truncate_utf8("🟠abc", 3) == "")
  assert(truncate_utf8("🟠abc", 2) == "")
  assert(truncate_utf8("🟠abc", 1) == "")
  assert(truncate_utf8("🟠abc", 4) == ELLIPSIS)

  -- Validate every result is valid UTF-8 and within max_bytes
  local samples = { "abcdef", "中文测试", "🟠🔵🚀✨", "a中🟠b" }
  for _, s in ipairs(samples) do
    for limit = 0, #s + 2 do
      local out = truncate_utf8(s, limit)
      local ok, err = is_valid_utf8(out)
      assert(ok, string.format("truncate_utf8(%q, %d) invalid UTF-8: %s", s, limit, tostring(err)))
      assert(#out <= math.max(0, limit), string.format("truncate_utf8(%q, %d) exceeded limit: %d", s, limit, #out))
    end
  end
end)

print(string.format("\nAll %d tests passed.", passed))
