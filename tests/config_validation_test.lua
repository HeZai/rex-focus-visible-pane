-- Lua 5.1 unit tests for setup() option and characters validation in init.lua

local script_dir = (arg and arg[0] and arg[0]:match("^(.*)[/\\][^/\\]+$")) or "."
local init_path = script_dir .. "/../init.lua"
local f = io.open(init_path, "r")
if f then
  f:close()
else
  init_path = "init.lua"
end

local actions = {}
local bindings = {}

local function reset_rex_stub()
  actions = {}
  bindings = {}
  _G.rex = {
    action = function(spec)
      table.insert(actions, spec)
    end,
    bind = function(key, handler)
      table.insert(bindings, { key = key, handler = handler })
    end,
    session = {},
    exec = {},
    json = {},
  }
end

local function load_plugin()
  local chunk, err = loadfile(init_path)
  assert(chunk, "failed to load init.lua: " .. tostring(err))
  return chunk()
end

local function has_binding(key)
  for _, b in ipairs(bindings) do
    if b.key == key then
      return true
    end
  end
  return false
end

local passed = 0

local function test(name, fn)
  reset_rex_stub()
  local ok, err = pcall(fn)
  if not ok then
    io.stderr:write("FAIL: " .. name .. "\n  " .. tostring(err) .. "\n")
    os.exit(1)
  end
  passed = passed + 1
end

local function assert_setup_fails(opts, expected_pattern)
  local plugin = load_plugin()
  local ok, err = pcall(plugin.setup, opts)
  assert(not ok, "expected setup() to fail, but it succeeded")
  assert(type(err) == "string", "expected string error message, got " .. type(err))
  assert(
    not err:match("init%.lua:%d+:"),
    "expected error(..., 0) without file:line prefix, got: " .. err
  )
  assert(
    err:find(expected_pattern, 1, false),
    string.format("expected error matching %q, got: %s", expected_pattern, err)
  )
  assert(#actions == 0, "expected no actions registered on validation failure, got " .. #actions)
  assert(#bindings == 0, "expected no bindings registered on validation failure, got " .. #bindings)
end

-- Valid configurations
test("default setup() succeeds and registers default bindings", function()
  local plugin = load_plugin()
  assert(plugin.setup() == plugin)
  assert(#actions == 3, "expected 3 actions, got " .. #actions)
  assert(has_binding("cmd+e"), "expected default trigger binding 'cmd+e'")
  assert(has_binding("1") and has_binding("0"), "expected default digit bindings")
  assert(has_binding("escape") and has_binding("ctrl+c"), "expected cancel bindings")
end)

test("setup(nil) and setup({}) succeed", function()
  local plugin = load_plugin()
  plugin.setup(nil)
  assert(#actions == 3)

  reset_rex_stub()
  plugin = load_plugin()
  plugin.setup({})
  assert(#actions == 3)
  assert(has_binding("cmd+e"))
end)

test("valid custom options (timeout=0, key='', skip_when_two=false, alphanumeric characters)", function()
  local plugin = load_plugin()
  plugin.setup({
    key = "",
    characters = "12aA2b",
    skip_when_two = false,
    focused_marker = "[*]",
    normal_marker = "[-]",
    timeout = 0,
  })
  assert(#actions == 3)
  assert(not has_binding("cmd+e"), "expected no trigger binding when key=''")
  assert(not has_binding(""), "expected empty key not to be bound")
  assert(has_binding("1") and has_binding("2"), "expected digit bindings")
  assert(has_binding("a") and has_binding("shift+a"), "expected deduplicated letter 'a' + 'shift+a'")
  assert(has_binding("b") and has_binding("shift+b"), "expected letter 'b' + 'shift+b'")
  assert(has_binding("escape") and has_binding("ctrl+c"), "expected cancel bindings")
  -- 2 digits + 2 letters * 2 (lower + shift) + 2 cancel keys = 8 bindings
  assert(#bindings == 8, "expected 8 bindings after deduplication, got " .. #bindings)
end)

test("valid positive fractional timeout succeeds", function()
  local plugin = load_plugin()
  plugin.setup({ timeout = 0.5 })
  assert(#actions == 3)
end)

-- Invalid user_opts types
test("non-table user_opts are rejected", function()
  assert_setup_fails("cmd+e", "must be a table")
  assert_setup_fails(123, "must be a table")
  assert_setup_fails(true, "must be a table")
  assert_setup_fails(false, "must be a table")
end)

-- Unknown keys
test("unknown option keys are rejected", function()
  assert_setup_fails({ skip_two = false }, "unknown setup option 'skip_two'")
  assert_setup_fails({ [1] = "extra" }, "unknown setup option '1'")
end)

-- Wrong option types
test("wrong types for each option are rejected", function()
  assert_setup_fails({ key = 123 }, "option 'key' must be a string")
  assert_setup_fails({ key = false }, "option 'key' must be a string")
  assert_setup_fails({ characters = 12345 }, "option 'characters' must be a string")
  assert_setup_fails({ characters = { "1", "2" } }, "option 'characters' must be a string")
  assert_setup_fails({ skip_when_two = "false" }, "option 'skip_when_two' must be a boolean")
  assert_setup_fails({ skip_when_two = 0 }, "option 'skip_when_two' must be a boolean")
  assert_setup_fails({ focused_marker = 1 }, "option 'focused_marker' must be a string")
  assert_setup_fails({ normal_marker = false }, "option 'normal_marker' must be a string")
  assert_setup_fails({ timeout = "15" }, "option 'timeout' must be a number")
  assert_setup_fails({ timeout = false }, "option 'timeout' must be a number")
end)

-- Invalid timeout bounds
test("negative, NaN, and infinite timeout values are rejected", function()
  assert_setup_fails({ timeout = -1 }, "option 'timeout' must be a finite number >= 0")
  assert_setup_fails({ timeout = -0.01 }, "option 'timeout' must be a finite number >= 0")
  assert_setup_fails({ timeout = 0 / 0 }, "option 'timeout' must be a finite number >= 0")
  assert_setup_fails({ timeout = math.huge }, "option 'timeout' must be a finite number >= 0")
  assert_setup_fails({ timeout = -math.huge }, "option 'timeout' must be a finite number >= 0")
end)

-- Invalid characters values
test("empty, spaced, punctuated, control, and non-ASCII characters are rejected", function()
  assert_setup_fails({ characters = "" }, "option 'characters' must not be empty")
  assert_setup_fails({ characters = "1 2 3 4" }, "option 'characters'")
  assert_setup_fails({ characters = "a,s,d,f" }, "option 'characters'")
  assert_setup_fails({ characters = "a-b" }, "option 'characters'")
  assert_setup_fails({ characters = "一二三" }, "option 'characters'")
  assert_setup_fails({ characters = "12\n3" }, "option 'characters'")
end)

print("All " .. passed .. " config validation tests passed.")
