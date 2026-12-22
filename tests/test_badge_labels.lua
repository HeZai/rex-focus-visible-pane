-- Lua 5.1 unit tests for badge label formatting and UTF-8 safe truncation.
-- Run with: lua5.1 tests/test_badge_labels.lua

local plugin = dofile("init.lua")
local truncate_utf8 = plugin._truncate_utf8
local format_badge_label = plugin._format_badge_label

local passed = 0

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(string.format("%s\n  expected: %q\n  actual:   %q", msg or "assertion failed", tostring(expected), tostring(actual)), 2)
  end
end

local function assert_true(cond, msg)
  if not cond then
    error(msg or "expected condition to be true", 2)
  end
end

-- Strict RFC 3629 UTF-8 validator implemented in pure Lua 5.1.
local function is_valid_utf8(str)
  local i = 1
  local len = #str
  while i <= len do
    local b1 = str:byte(i)
    if b1 <= 0x7F then
      i = i + 1
    elseif b1 >= 0xC2 and b1 <= 0xDF then
      if i + 1 > len then return false end
      local b2 = str:byte(i + 1)
      if b2 < 0x80 or b2 > 0xBF then return false end
      i = i + 2
    elseif b1 >= 0xE0 and b1 <= 0xEF then
      if i + 2 > len then return false end
      local b2, b3 = str:byte(i + 1, i + 2)
      if b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF then return false end
      if b1 == 0xE0 and b2 < 0xA0 then return false end
      if b1 == 0xED and b2 >= 0xA0 then return false end
      i = i + 3
    elseif b1 >= 0xF0 and b1 <= 0xF4 then
      if i + 3 > len then return false end
      local b2, b3, b4 = str:byte(i + 1, i + 3)
      if b2 < 0x80 or b2 > 0xBF or b3 < 0x80 or b3 > 0xBF or b4 < 0x80 or b4 > 0xBF then return false end
      if b1 == 0xF0 and b2 < 0x90 then return false end
      if b1 == 0xF4 and b2 > 0x8F then return false end
      i = i + 4
    else
      return false
    end
  end
  return true
end

local function run_test(name, fn)
  fn()
  passed = passed + 1
  print("PASS: " .. name)
end

local default_cfg = {
  focused_marker = "*",
  normal_marker = "",
}

run_test("truncate_utf8 handles empty, zero, negative, and ASCII inputs", function()
  assert_eq(truncate_utf8("", 120), "", "empty string")
  assert_eq(truncate_utf8("hello", 0), "", "zero max_bytes")
  assert_eq(truncate_utf8("hello", -5), "", "negative max_bytes")
  assert_eq(truncate_utf8("hello", 5), "hello", "exact ASCII length")
  assert_eq(truncate_utf8("hello", 10), "hello", "ASCII shorter than limit")
  assert_eq(truncate_utf8("hello world", 5), "hello", "ASCII truncation")
end)

run_test("truncate_utf8 handles 2-byte, 3-byte, and 4-byte UTF-8 boundaries", function()
  -- 2-byte character: "é" (0xC3 0xA9)
  assert_eq(truncate_utf8("é", 1), "", "max_bytes smaller than first 2-byte char")
  assert_eq(truncate_utf8("é", 2), "é", "exact 2-byte char")
  assert_eq(truncate_utf8("aé", 2), "a", "cut inside 2-byte char")

  -- 3-byte character: "中" (0xE4 0xB8 0xAD)
  assert_eq(truncate_utf8("中", 1), "", "max_bytes=1 smaller than first 3-byte char")
  assert_eq(truncate_utf8("中", 2), "", "max_bytes=2 smaller than first 3-byte char")
  assert_eq(truncate_utf8("中", 3), "中", "exact 3-byte char")
  assert_eq(truncate_utf8("a中文", 3), "a", "cut inside first 3-byte char after ASCII")
  assert_eq(truncate_utf8("a中文", 4), "a中", "exact boundary after 3-byte char")
  assert_eq(truncate_utf8("a中文", 5), "a中", "cut inside second 3-byte char")

  -- 4-byte character: "🟠" (0xF0 0x9F 0x9F 0xA0)
  assert_eq(truncate_utf8("🟠", 1), "", "max_bytes=1 smaller than 4-byte emoji")
  assert_eq(truncate_utf8("🟠", 3), "", "max_bytes=3 smaller than 4-byte emoji")
  assert_eq(truncate_utf8("🟠", 4), "🟠", "exact 4-byte emoji")
  assert_eq(truncate_utf8("x🟠y", 4), "x", "cut inside 4-byte emoji")
  assert_eq(truncate_utf8("x🟠y", 5), "x🟠", "exact boundary after 4-byte emoji")
end)

run_test("format_badge_label formats ASCII titles with default markers", function()
  assert_eq(format_badge_label("1", "Claude Code", true, default_cfg), "[1*] Claude Code", "focused ASCII")
  assert_eq(format_badge_label("2", "OpenAI Codex", false, default_cfg), "[2] OpenAI Codex", "unfocused ASCII")
  assert_eq(format_badge_label("0", "Shell", false, default_cfg), "[0] Shell", "digit 0")
  assert_eq(format_badge_label("A", "Logs", true, default_cfg), "[A*] Logs", "letter shortcut")
end)

run_test("format_badge_label omits trailing separator for empty or nil titles", function()
  assert_eq(format_badge_label("1", "", true, default_cfg), "[1*]", "focused empty title")
  assert_eq(format_badge_label("2", "", false, default_cfg), "[2]", "unfocused empty title")
  assert_eq(format_badge_label("3", nil, false, default_cfg), "[3]", "unfocused nil title")
end)

run_test("format_badge_label supports custom markers without extra spaces", function()
  local emoji_cfg = { focused_marker = "🟠", normal_marker = "🔵" }
  assert_eq(format_badge_label("1", "Editor", true, emoji_cfg), "[1🟠] Editor", "custom emoji focused")
  assert_eq(format_badge_label("2", "Server", false, emoji_cfg), "[2🔵] Server", "custom emoji normal")
  assert_eq(format_badge_label("2", "", false, emoji_cfg), "[2🔵]", "custom emoji empty title")

  local empty_cfg = { focused_marker = "", normal_marker = "" }
  assert_eq(format_badge_label("1", "Editor", true, empty_cfg), "[1] Editor", "empty focused marker")
  assert_eq(format_badge_label("2", "Server", false, empty_cfg), "[2] Server", "empty normal marker")
end)

run_test("format_badge_label truncates long ASCII title to 120 bytes", function()
  local long_ascii = string.rep("a", 150)
  local result = format_badge_label("1", long_ascii, true, default_cfg)
  assert_eq(#result, 120, "ASCII result should be exactly 120 bytes")
  assert_true(is_valid_utf8(result), "ASCII result must be valid UTF-8")
  assert_eq(result:sub(1, 5), "[1*] ", "prefix preserved")
end)

run_test("format_badge_label truncates 121-byte Chinese title to valid UTF-8 under 120 bytes", function()
  -- 40 Chinese chars (120 bytes) + 1 ASCII char = 121 bytes
  local title_121 = string.rep("中", 40) .. "x"
  assert_eq(#title_121, 121, "test title should be 121 bytes")

  -- Focused prefix "[1*] " is 5 bytes -> 115 bytes remaining -> 38 * 3 = 114 bytes -> total 119 bytes
  local focused = format_badge_label("1", title_121, true, default_cfg)
  assert_true(#focused <= 120, "focused Chinese label must be <= 120 bytes")
  assert_eq(#focused, 119, "focused Chinese label should stop cleanly before split 3-byte char")
  assert_true(is_valid_utf8(focused), "focused Chinese label must be valid UTF-8")
  assert_eq(focused, "[1*] " .. string.rep("中", 38), "focused Chinese label content")

  -- Normal prefix "[2] " is 4 bytes -> 116 bytes remaining -> 38 * 3 = 114 bytes -> total 118 bytes
  local normal = format_badge_label("2", title_121, false, default_cfg)
  assert_true(#normal <= 120, "normal Chinese label must be <= 120 bytes")
  assert_eq(#normal, 118, "normal Chinese label should stop cleanly before split 3-byte char")
  assert_true(is_valid_utf8(normal), "normal Chinese label must be valid UTF-8")
  assert_eq(normal, "[2] " .. string.rep("中", 38), "normal Chinese label content")
end)

run_test("end-to-end setup, selection relabeling, and lossless restoration via mocked rex", function()
  local actions = {}
  local bindings = {}
  local set_labels = {}
  local focused_calls = {}

  local chinese_title = string.rep("分", 40) .. "1" -- 121 bytes
  local mock_view = {
    session_id = "sess-1",
    active_window_id = "win-1",
    revision = 10,
    windows = {
      {
        window_id = "win-1",
        focused_block_id = "b1",
        layers = {
          {
            kind = "tiled",
            layout = {
              split = {
                before = { block_id = "b1", rect = { 0, 0, 0.5, 1 } },
                after = {
                  split = {
                    before = { block_id = "b2", rect = { 0.5, 0, 0.5, 0.5 } },
                    after = { block_id = "b3", rect = { 0.5, 0.5, 0.5, 0.5 } },
                  },
                },
              },
            },
            blocks = {
              { block_id = "b1", label = "Claude Code" },
              { block_id = "b2", label = "" },
              { block_id = "b3", label = chinese_title },
            },
          },
        },
      },
    },
  }

  _G.rex = {
    action = function(spec)
      actions[spec.name] = spec
    end,
    bind = function(key, handler)
      bindings[key] = handler
    end,
    exec = setmetatable({
      start = function() return nil end,
    }, {
      __call = function() return { ok = false } end,
    }),
    json = {
      encode = function() return "{}" end,
    },
    session = {
      view = function() return mock_view end,
      set_block_label = function(opts)
        set_labels[opts.block_id] = opts.label
        return { revision = 11 }
      end,
      focus_block = function(opts)
        table.insert(focused_calls, opts)
      end,
    },
  }

  local mod = dofile("init.lua")
  mod.setup()

  -- Trigger selection
  actions["focus_visible_pane"].run({ session_id = "sess-1" })

  assert_eq(set_labels["b1"], "[1*] Claude Code", "pane 1 focused badge")
  assert_eq(set_labels["b2"], "[2]", "pane 2 empty title badge")
  assert_true(#set_labels["b3"] <= 120, "pane 3 badge <= 120 bytes")
  assert_true(is_valid_utf8(set_labels["b3"]), "pane 3 badge valid UTF-8")
  assert_eq(set_labels["b3"], "[3] " .. string.rep("分", 38), "pane 3 truncated Chinese badge")

  -- Pick pane 3 and verify lossless label restoration
  local handled = bindings["3"]({ session_id = "sess-1" })
  assert_true(handled, "pick key should be consumed while selecting")
  assert_eq(#focused_calls, 1, "should focus selected pane")
  assert_eq(focused_calls[1].block_id, "b3", "should focus pane 3")
  assert_eq(set_labels["b1"], "Claude Code", "pane 1 original label restored")
  assert_eq(set_labels["b2"], "", "pane 2 original empty label restored")
  assert_eq(set_labels["b3"], chinese_title, "pane 3 original 121-byte Chinese label restored losslessly")

  -- Key press when inactive should pass through
  assert_eq(bindings["1"]({ session_id = "sess-1" }), false, "inactive key should return false")
  _G.rex = nil
end)

print(string.format("\nAll %d tests passed.", passed))
