-- Automated Lua 5.1 tests for rex-focus-visible-pane pagination.
-- Run with: lua5.1 tests/test_pagination.lua

local passed = 0
local failed = 0

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(string.format("%s: expected %s, got %s", msg or "assertion failed", tostring(expected), tostring(actual)), 2)
  end
end

local function assert_true(cond, msg)
  if not cond then
    error(msg or "expected truthy value", 2)
  end
end

local function assert_false(cond, msg)
  if cond then
    error(msg or "expected falsy value", 2)
  end
end

local function assert_match(str, pattern, msg)
  if type(str) ~= "string" or not str:find(pattern, 1, true) then
    error(string.format("%s: expected %q to contain %q", msg or "match failed", tostring(str), tostring(pattern)), 2)
  end
end

local function assert_no_match(str, pattern, msg)
  if type(str) == "string" and str:find(pattern, 1, true) then
    error(string.format("%s: expected %q NOT to contain %q", msg or "no-match failed", tostring(str), tostring(pattern)), 2)
  end
end

local function run_test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    print("PASS: " .. name)
  else
    failed = failed + 1
    print("FAIL: " .. name .. "\n  " .. tostring(err))
  end
end

-- Build a balanced split tree for N panes in deterministic reading order.
local function build_layout(blocks)
  local function node_for(lo, hi)
    if lo == hi then
      local b = blocks[lo]
      return {
        block_id = b.block_id,
        rect = { (lo - 1) * 0.01, math.floor((lo - 1) / 5) * 0.1, 0.01, 0.1 },
      }
    end
    local mid = math.floor((lo + hi) / 2)
    return {
      split = {
        before = node_for(lo, mid),
        after = node_for(mid + 1, hi),
      },
    }
  end
  return node_for(1, #blocks)
end

-- Create a fresh mocked Rex environment and load init.lua cleanly.
local function create_harness(pane_count, opts, label_fn)
  local now = 1000
  local real_os_time = os.time
  -- luacheck: ignore 122
  os.time = function()
    return now
  end

  local blocks = {}
  local current_labels = {}
  local original_labels = {}
  for i = 1, pane_count do
    local id = string.format("b%02d", i)
    local lbl = label_fn and label_fn(i) or ("pane-" .. i)
    blocks[i] = { block_id = id, label = lbl }
    current_labels[id] = lbl
    original_labels[id] = lbl
  end

  local state = {
    session_id = "sess-1",
    window_id = "win-1",
    focused_block_id = blocks[1] and blocks[1].block_id or nil,
    revision = 10,
    focused_calls = {},
    warnings = {},
    actions = {},
    bindings = {},
    watcher_starts = {},
    watcher_kills = 0,
  }

  local function make_view()
    local view_blocks = {}
    for i, b in ipairs(blocks) do
      view_blocks[i] = { block_id = b.block_id, label = current_labels[b.block_id] }
    end
    return {
      session_id = state.session_id,
      active_window_id = state.window_id,
      revision = state.revision,
      windows = {
        {
          window_id = state.window_id,
          focused_block_id = state.focused_block_id,
          zoomed_block_id = nil,
          layers = {
            {
              kind = "tiled",
              layout = build_layout(blocks),
              blocks = view_blocks,
            },
          },
        },
      },
    }
  end

  local rex_mock = {
    session = {
      view = function()
        return make_view()
      end,
      set_block_label = function(args)
        assert_true(args and args.block_id, "set_block_label requires block_id")
        current_labels[args.block_id] = args.label
        state.revision = state.revision + 1
        return { revision = state.revision }
      end,
      focus_block = function(args)
        state.focused_block_id = args.block_id
        table.insert(state.focused_calls, args.block_id)
        return { ok = true }
      end,
    },
    action = function(spec)
      state.actions[spec.name] = spec
    end,
    bind = function(key, handler)
      state.bindings[key] = handler
    end,
    log = {
      warn = function(msg)
        table.insert(state.warnings, msg)
      end,
    },
    json = {
      encode = function(tbl)
        return tbl
      end,
    },
  }

  rex_mock.exec = setmetatable({
    start = function(argv, _opts)
      local watcher = {
        argv = argv,
        is_running = true,
      }
      function watcher:running()
        return self.is_running
      end
      function watcher:kill(_sig)
        self.is_running = false
        state.watcher_kills = state.watcher_kills + 1
      end
      table.insert(state.watcher_starts, watcher)
      return watcher
    end,
  }, {
    __call = function(_, _cmd, _opts)
      return { ok = true }
    end,
  })

  _G.rex = rex_mock

  -- Load init.lua fresh for each test so module-level state is isolated.
  local chunk, err = loadfile("init.lua")
  assert_true(chunk, "failed to load init.lua: " .. tostring(err))
  local mod = chunk()
  mod.setup(opts)

  local ctx = { session_id = state.session_id }

  local function cleanup_env()
    -- luacheck: ignore 122
    os.time = real_os_time
    _G.rex = nil
  end

  local function assert_all_restored()
    for id, orig in pairs(original_labels) do
      assert_eq(current_labels[id], orig, "label should be restored for " .. id)
    end
  end

  return {
    state = state,
    ctx = ctx,
    current_labels = current_labels,
    original_labels = original_labels,
    blocks = blocks,
    advance_time = function(dt)
      now = now + dt
    end,
    trigger = function()
      state.actions.focus_visible_pane.run(ctx)
    end,
    press = function(key)
      local handler = state.bindings[key]
      assert_true(type(handler) == "function", "expected function binding for key " .. tostring(key))
      return handler(ctx)
    end,
    assert_all_restored = assert_all_restored,
    cleanup_env = cleanup_env,
  }
end

-- Test 1: 10 panes (single page) preserves exact badge format and passes through Tab/Shift+Tab
run_test("10 panes single page: no page indicator and Tab passes through", function()
  local h = create_harness(10)
  local ok, err = pcall(function()
    h.trigger()

    -- Verify exact existing badge format without [1/1]
    assert_eq(h.current_labels["b01"], "🟠 1️⃣ 【 1 】 ━━━  pane-1", "focused pane 1 badge")
    assert_eq(h.current_labels["b10"], "🔵 0️⃣ 【 0 】 ━━━  pane-10", "pane 10 badge")
    assert_no_match(h.current_labels["b01"], "[1/1]", "single page should omit page tag")

    -- Tab and Shift+Tab should pass through on single page and keep selection active
    assert_false(h.press("tab"), "tab should pass through on single page")
    assert_false(h.press("shift+tab"), "shift+tab should pass through on single page")
    assert_eq(h.current_labels["b01"], "🟠 1️⃣ 【 1 】 ━━━  pane-1", "labels remain active")

    -- Pick pane 10 via '0'
    assert_true(h.press("0"), "picking key 0 should be consumed")
    assert_eq(h.state.focused_block_id, "b10", "should focus pane 10")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 2: 11 panes (2 pages) can page to pane 11, focus it, and restore all labels
run_test("11 panes: page 1 -> page 2 -> pick pane 11 and restore all labels", function()
  local h = create_harness(11)
  local ok, err = pcall(function()
    h.trigger()

    -- Page 1: panes 1..10 labeled with [1/2], pane 11 untouched
    assert_match(h.current_labels["b01"], "【 1 】 [1/2]", "pane 1 has [1/2]")
    assert_match(h.current_labels["b10"], "【 0 】 [1/2]", "pane 10 has [1/2]")
    assert_eq(h.current_labels["b11"], "pane-11", "pane 11 untouched on page 1")

    -- Switch to page 2 via Tab
    assert_true(h.press("tab"), "tab should be consumed on multi-page")
    -- Panes 1..10 restored
    for i = 1, 10 do
      local id = string.format("b%02d", i)
      assert_eq(h.current_labels[id], "pane-" .. i, id .. " should be restored on page 2")
    end
    -- Pane 11 labeled as key 1 with [2/2]
    assert_match(h.current_labels["b11"], "【 1 】 [2/2]", "pane 11 labeled as 1 on page 2")

    -- Pick key 1 -> focuses pane 11 and restores pane 11
    assert_true(h.press("1"), "key 1 should be consumed on page 2")
    assert_eq(h.state.focused_block_id, "b11", "should focus pane 11")
    h.assert_all_restored()
    assert_eq(h.state.watcher_kills, 1, "watcher should be killed on pick")
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 3: 25 panes (3 pages) and forward/backward wrap-around
run_test("25 panes (3 pages): forward and backward wrap-around and pick pane 25", function()
  local h = create_harness(25)
  local ok, err = pcall(function()
    h.trigger()
    assert_match(h.current_labels["b01"], "[1/3]", "starts on page 1/3")
    assert_eq(h.current_labels["b25"], "pane-25", "pane 25 untouched on page 1")

    -- Backward wrap from page 1 -> page 3
    assert_true(h.press("shift+tab"), "shift+tab wraps 1 -> 3")
    assert_eq(h.current_labels["b01"], "pane-1", "page 1 restored after wrap to 3")
    assert_match(h.current_labels["b21"], "【 1 】 [3/3]", "pane 21 is key 1 on page 3")
    assert_match(h.current_labels["b25"], "【 5 】 [3/3]", "pane 25 is key 5 on page 3")

    -- Forward wrap from page 3 -> page 1
    assert_true(h.press("tab"), "tab wraps 3 -> 1")
    assert_eq(h.current_labels["b25"], "pane-25", "page 3 restored after wrap to 1")
    assert_match(h.current_labels["b01"], "【 1 】 [1/3]", "back on page 1")

    -- Forward to page 2 -> page 3
    assert_true(h.press("tab"), "1 -> 2")
    assert_match(h.current_labels["b11"], "【 1 】 [2/3]", "pane 11 on page 2")
    assert_match(h.current_labels["b20"], "【 0 】 [2/3]", "pane 20 on page 2")
    assert_true(h.press("tab"), "2 -> 3")
    assert_match(h.current_labels["b25"], "【 5 】 [3/3]", "pane 25 on page 3")

    -- Pick pane 25
    assert_true(h.press("5"), "pick key 5 on page 3")
    assert_eq(h.state.focused_block_id, "b25", "focused pane 25")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 4: Inactive key passthrough
run_test("Inactive selection: all bound keys pass through (return false)", function()
  local h = create_harness(15)
  local ok, err = pcall(function()
    assert_false(h.press("tab"), "tab passes through when inactive")
    assert_false(h.press("shift+tab"), "shift+tab passes through when inactive")
    assert_false(h.press("1"), "digit 1 passes through when inactive")
    assert_false(h.press("escape"), "escape passes through when inactive")
    assert_false(h.press("ctrl+c"), "ctrl+c passes through when inactive")
    assert_eq(#h.state.focused_calls, 0, "no focus calls when inactive")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 5: Full label restoration on cancel (Escape, Ctrl+C, re-trigger)
run_test("Cancel on page 2 restores all labels cleanly", function()
  local h = create_harness(12)
  local ok, err = pcall(function()
    h.trigger()
    assert_true(h.press("tab"), "move to page 2")
    assert_match(h.current_labels["b12"], "[2/2]", "pane 12 labeled on page 2")

    assert_true(h.press("escape"), "escape cancels selection")
    h.assert_all_restored()
    assert_false(h.press("tab"), "tab passes through after cancel")
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 6: Timeout resets while paging, and expires cleanly if exceeded before paging
run_test("Timeout resets on page switch and cleans up + passes through when expired", function()
  local h = create_harness(15, { timeout = 15 })
  local ok, err = pcall(function()
    h.trigger()
    h.advance_time(10)
    assert_true(h.press("tab"), "paging at t=10 succeeds and resets timer")
    assert_match(h.current_labels["b11"], "[2/2]", "on page 2")

    -- Advance another 10s (total 20s > 15s, but only 10s since last page switch)
    h.advance_time(10)
    assert_true(h.press("tab"), "paging at t=20 still succeeds because timer reset at t=10")
    assert_match(h.current_labels["b01"], "[1/2]", "wrapped back to page 1")

    -- Advance 16s past reset -> expired during page keypress
    h.advance_time(16)
    assert_false(h.press("tab"), "expired page keypress cleans up and passes through")
    h.assert_all_restored()
    assert_eq(h.state.watcher_kills, 1, "watcher killed on timeout cleanup")
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 7: Empty page keys skip binding cleanly
run_test("Empty next_page_key / prev_page_key skip binding cleanly", function()
  local h = create_harness(12, { next_page_key = "", prev_page_key = "" })
  local ok, err = pcall(function()
    assert_eq(h.state.bindings["tab"], nil, "tab should not be bound")
    assert_eq(h.state.bindings["shift+tab"], nil, "shift+tab should not be bound")
    assert_eq(#h.state.warnings, 0, "empty page keys should not warn")
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 8: Conflict between page key and char_list skips duplicate binding and warns
run_test("Page key conflicting with char_list skips duplicate binding and logs warning", function()
  local h = create_harness(12, { next_page_key = "1", prev_page_key = "2" })
  local ok, err = pcall(function()
    assert_eq(#h.state.warnings, 2, "should log 2 warnings for conflicting page keys")
    h.trigger()
    -- Key '1' must still pick pane 1, not switch pages
    assert_true(h.press("1"), "key 1 picks pane 1")
    assert_eq(h.state.focused_block_id, "b01", "focused pane 1")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 9: focus_visible_pane_page Rex action for CLI / Command Palette
run_test("focus_visible_pane_page action switches pages forward and backward", function()
  local h = create_harness(25)
  local ok, err = pcall(function()
    local page_action = h.state.actions.focus_visible_pane_page
    assert_true(page_action, "focus_visible_pane_page action should be registered")

    h.trigger()
    page_action.run(h.ctx, nil) -- default delta = 1
    assert_match(h.current_labels["b11"], "[2/3]", "default delta advances to page 2")

    page_action.run(h.ctx, { delta = -1 })
    assert_match(h.current_labels["b01"], "[1/3]", "delta -1 returns to page 1")

    page_action.run(h.ctx, { delta = -1 })
    assert_match(h.current_labels["b21"], "[3/3]", "delta -1 wraps to page 3")

    assert_true(h.press("escape"), "cancel selection")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 10: Badge label stays <= 120 bytes and preserves [page/total] even with long labels
run_test("Badge label stays within 120 bytes and preserves [page/total] for long labels", function()
  local long_name = string.rep("very-long-pane-title-", 10)
  local h = create_harness(12, nil, function(i)
    return long_name .. i
  end)
  local ok, err = pcall(function()
    h.trigger()
    assert_true(#h.current_labels["b01"] <= 120, "label must be <= 120 bytes, got " .. #h.current_labels["b01"])
    assert_match(h.current_labels["b01"], "[1/2]", "page indicator must not be truncated")
    assert_true(h.press("escape"), "cancel")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

-- Test 11: WATCH_SCRIPT keeps selection active during label-only updates and cancels on focus change
run_test("WATCH_SCRIPT ignores label-only updates and cancels on focus change", function()
  local h = create_harness(12)
  local ok, err = pcall(function()
    h.trigger()
    assert_eq(#h.state.watcher_starts, 1, "watcher should have started")
    local argv = h.state.watcher_starts[1].argv
    local script, snapshot
    for i = 1, #argv do
      if argv[i] == "-e" then
        script = argv[i + 1]
      elseif argv[i] == "--args" then
        snapshot = argv[i + 1]
      end
    end
    assert_true(type(script) == "string", "captured WATCH_SCRIPT")
    assert_true(type(snapshot) == "table", "captured watcher snapshot")

    -- Execute WATCH_SCRIPT in a mocked watcher rex environment
    local handlers = {}
    local cancel_invocations = 0
    local stopped = false
    local saved_rex = _G.rex
    local watcher_rex = {
      args = snapshot,
      session = saved_rex.session,
      on = function(ev_name, fn)
        handlers[ev_name] = fn
      end,
      after = function(_sec, _fn) end,
      invoke = function(action_name, _args)
        if action_name == "focus_visible_pane_cancel" then
          cancel_invocations = cancel_invocations + 1
        end
      end,
      stop = function()
        stopped = true
      end,
    }

    _G.rex = watcher_rex
    local fn, load_err = loadstring(script)
    assert_true(fn, "WATCH_SCRIPT should compile: " .. tostring(load_err))
    fn()
    assert_eq(cancel_invocations, 0, "initial check_view should not cancel")

    -- Switch page (updates labels and increments revision)
    _G.rex = saved_rex
    assert_true(h.press("tab"), "switch to page 2")

    -- Simulate session_view_changed event emitted by set_block_label
    _G.rex = watcher_rex
    handlers["session_view_changed"](nil, { revision = h.state.revision })
    assert_eq(cancel_invocations, 0, "label-only update during paging must NOT cancel selection")
    assert_false(stopped, "watcher must stay running after label-only update")

    -- Simulate manual focus change -> watcher MUST cancel
    h.state.focused_block_id = "b02"
    handlers["session_view_changed"](nil, { revision = h.state.revision + 1 })
    assert_eq(cancel_invocations, 1, "focus change must trigger cancel")
    assert_true(stopped, "watcher must stop after cancel")

    _G.rex = saved_rex
    assert_true(h.press("escape"), "cleanup")
    h.assert_all_restored()
  end)
  h.cleanup_env()
  if not ok then
    error(err, 0)
  end
end)

print(string.format("\nSummary: %d passed, %d failed", passed, failed))
if failed > 0 then
  os.exit(1)
end
