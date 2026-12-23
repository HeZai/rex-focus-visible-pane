-- Unit tests for selection timeout normalization, watcher arguments, expiry,
-- and SIGTERM cleanup in rex-focus-visible-pane.
-- Run with: lua5.1 tests/test_timeout.lua

local passed = 0
local failed = 0

local function assert_eq(actual, expected, msg)
  if actual ~= expected then
    error(string.format("%s: expected %s, got %s", msg or "assertion failed", tostring(expected), tostring(actual)), 2)
  end
end

local function assert_true(val, msg)
  if not val then
    error(msg or "expected truthy value", 2)
  end
end

local function assert_false(val, msg)
  if val then
    error(msg or "expected falsy value", 2)
  end
end

local function run_test(name, fn)
  local ok, err = pcall(fn)
  if ok then
    passed = passed + 1
    io.write(string.format("PASS: %s\n", name))
  else
    failed = failed + 1
    io.write(string.format("FAIL: %s\n  %s\n", name, tostring(err)))
  end
end

local function find_arg(cmd, flag)
  for i = 1, #cmd do
    if cmd[i] == flag then
      return i, cmd[i + 1]
    end
  end
  return nil, nil
end

local function make_three_pane_view(session_id)
  return {
    session_id = session_id or "sess-1",
    revision = 10,
    active_window_id = "win-1",
    windows = {
      {
        window_id = "win-1",
        focused_block_id = "b1",
        zoomed_block_id = nil,
        layers = {
          {
            kind = "tiled",
            blocks = {
              { block_id = "b1", label = "shell-1" },
              { block_id = "b2", label = "shell-2" },
              { block_id = "b3", label = "shell-3" },
            },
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
          },
        },
      },
    },
  }
end

local function create_harness(user_opts)
  local state = {
    now = 1000,
    actions = {},
    binds = {},
    started_watchers = {},
    label_calls = {},
    focus_calls = {},
    encoded_snapshots = {},
    view = make_three_pane_view("sess-1"),
    revision = 10,
  }

  local mock_os = setmetatable({
    time = function()
      return state.now
    end,
  }, { __index = os })

  local exec_table = {
    start = function(cmd, opts)
      local watcher = {
        cmd = cmd,
        opts = opts,
        is_running = true,
        kills = {},
      }
      function watcher:running()
        return self.is_running
      end
      function watcher:kill(sig)
        table.insert(self.kills, sig)
        self.is_running = false
      end
      table.insert(state.started_watchers, watcher)
      return watcher
    end,
  }
  setmetatable(exec_table, {
    __call = function(_, cmd)
      if cmd and cmd[1] == "rex" and cmd[2] == "version" then
        return { ok = true }
      end
      return { ok = false }
    end,
  })

  local mock_rex = {
    exec = exec_table,
    json = {
      encode = function(tbl)
        local copy = {}
        for k, v in pairs(tbl) do
          copy[k] = v
        end
        table.insert(state.encoded_snapshots, copy)
        return "JSON_SNAPSHOT_" .. tostring(#state.encoded_snapshots)
      end,
    },
    session = {
      view = function()
        return state.view
      end,
      set_block_label = function(args)
        state.revision = state.revision + 1
        table.insert(state.label_calls, args)
        return { revision = state.revision }
      end,
      focus_block = function(args)
        table.insert(state.focus_calls, args)
      end,
    },
    action = function(spec)
      state.actions[spec.name] = spec
    end,
    bind = function(key, handler)
      state.binds[key] = handler
    end,
  }

  local chunk, load_err = loadfile("init.lua")
  if not chunk then
    error("failed to load init.lua: " .. tostring(load_err))
  end

  local env = setmetatable({ os = mock_os, rex = mock_rex }, { __index = _G })
  setfenv(chunk, env)
  local mod = chunk()
  mod.setup(user_opts)

  function state.cleanup() end

  return state
end

local function execute_watch_script(script_src, snapshot, initial_view)
  local events = {}
  local after_calls = {}
  local invoke_calls = {}
  local stop_codes = {}
  local current_view = initial_view

  local mock_rex = {
    args = snapshot,
    on = function(name, cb)
      events[name] = cb
    end,
    after = function(delay, cb)
      table.insert(after_calls, { delay = delay, cb = cb })
    end,
    invoke = function(name, args)
      table.insert(invoke_calls, { name = name, args = args })
    end,
    stop = function(code)
      table.insert(stop_codes, code)
    end,
    session = {
      view = function()
        return current_view
      end,
    },
  }

  local env = setmetatable({ rex = mock_rex }, { __index = _G })
  local fn, err = loadstring(script_src)
  assert_true(fn, "WATCH_SCRIPT must compile in Lua 5.1: " .. tostring(err))
  setfenv(fn, env)
  fn()

  return {
    events = events,
    after_calls = after_calls,
    invoke_calls = invoke_calls,
    stop_codes = stop_codes,
    set_view = function(v)
      current_view = v
    end,
  }
end

run_test("default timeout (15) passes --for 17s, expires after 15s, and sends SIGTERM", function()
  local h = create_harness(nil)
  local ok, err = pcall(function()
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    assert_eq(#h.started_watchers, 1, "watcher started")
    local watcher = h.started_watchers[1]
    local for_idx, for_val = find_arg(watcher.cmd, "--for")
    assert_true(for_idx ~= nil, "--for should be present")
    assert_eq(for_val, "17s", "--for duration")
    assert_eq(h.encoded_snapshots[1].timeout, 15, "snapshot timeout")

    -- Advance past 15s timeout
    h.now = 1016
    local consumed = h.binds["2"] { session_id = "sess-1" }
    assert_false(consumed, "expired keypress should passthrough")
    assert_eq(#h.focus_calls, 0, "expired keypress should not focus")
    assert_eq(#watcher.kills, 1, "watcher should be killed once")
    assert_eq(watcher.kills[1], "SIGTERM", "watcher kill signal")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

run_test("extended timeout (150) passes --for 152s and accepts picks before expiry", function()
  local h = create_harness { timeout = 150 }
  local ok, err = pcall(function()
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    assert_eq(#h.started_watchers, 1, "watcher started")
    local watcher = h.started_watchers[1]
    local for_idx, for_val = find_arg(watcher.cmd, "--for")
    assert_true(for_idx ~= nil, "--for should be present")
    assert_eq(for_val, "152s", "--for duration")
    assert_eq(h.encoded_snapshots[1].timeout, 150, "snapshot timeout")

    -- Still valid at +100s
    h.now = 1100
    local consumed = h.binds["2"] { session_id = "sess-1" }
    assert_true(consumed, "keypress before 150s should be consumed")
    assert_eq(#h.focus_calls, 1, "should focus pane 2")
    assert_eq(h.focus_calls[1].block_id, "b2", "focused block_id")
    assert_eq(watcher.kills[1], "SIGTERM", "watcher killed on pick")

    -- Re-open and test expiry past 150s
    h.now = 2000
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local watcher2 = h.started_watchers[2]
    h.now = 2151
    local consumed2 = h.binds["3"] { session_id = "sess-1" }
    assert_false(consumed2, "keypress after 150s should expire")
    assert_eq(watcher2.kills[1], "SIGTERM", "watcher2 killed on expiry")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

run_test("timeout = 0 omits --for, never expires, and sends SIGTERM on pick", function()
  local h = create_harness { timeout = 0 }
  local ok, err = pcall(function()
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    assert_eq(#h.started_watchers, 1, "watcher started")
    local watcher = h.started_watchers[1]
    local for_idx = find_arg(watcher.cmd, "--for")
    assert_true(for_idx == nil, "--for should be omitted when timeout = 0")
    assert_eq(h.encoded_snapshots[1].timeout, 0, "snapshot timeout")

    -- Wait 1 hour; selection must remain active
    h.now = 4600
    local consumed = h.binds["3"] { session_id = "sess-1" }
    assert_true(consumed, "keypress should still be consumed when timeout = 0")
    assert_eq(#h.focus_calls, 1, "should focus pane 3")
    assert_eq(h.focus_calls[1].block_id, "b3", "focused block_id")
    assert_eq(#watcher.kills, 1, "watcher killed once")
    assert_eq(watcher.kills[1], "SIGTERM", "watcher killed with SIGTERM")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

run_test("negative timeout (-1) normalizes to 0, omits --for, and never expires", function()
  local h = create_harness { timeout = -1 }
  local ok, err = pcall(function()
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local watcher = h.started_watchers[1]
    local for_idx = find_arg(watcher.cmd, "--for")
    assert_true(for_idx == nil, "--for should be omitted when timeout = -1")
    assert_eq(h.encoded_snapshots[1].timeout, 0, "snapshot timeout normalized to 0")

    h.now = 9999
    local consumed = h.binds["2"] { session_id = "sess-1" }
    assert_true(consumed, "keypress should not expire for negative timeout")
    assert_eq(watcher.kills[1], "SIGTERM", "watcher killed on pick")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

run_test("invalid and non-finite timeout values fall back to 15 (--for 17s)", function()
  local invalid_values = {
    { label = "string", val = "15" },
    { label = "boolean", val = false },
    { label = "table", val = {} },
    { label = "NaN", val = 0 / 0 },
    { label = "+huge", val = math.huge },
    { label = "-huge", val = -math.huge },
  }

  for _, case in ipairs(invalid_values) do
    local h = create_harness { timeout = case.val }
    local ok, err = pcall(function()
      h.actions.focus_visible_pane.run { session_id = "sess-1" }
      local watcher = h.started_watchers[1]
      local for_idx, for_val = find_arg(watcher.cmd, "--for")
      assert_true(for_idx ~= nil, case.label .. ": --for should be present")
      assert_eq(for_val, "17s", case.label .. ": --for duration should be 17s")
      assert_eq(h.encoded_snapshots[1].timeout, 15, case.label .. ": snapshot timeout should fall back to 15")
    end)
    h.cleanup()
    if not ok then
      error(err, 0)
    end
  end
end)

run_test("timeout = 0 watcher receives SIGTERM on Esc, Ctrl+C, toggle, and cancel action", function()
  local h = create_harness { timeout = 0 }
  local ok, err = pcall(function()
    -- 1. Esc
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local w1 = h.started_watchers[1]
    assert_true(h.binds["escape"] { session_id = "sess-1" }, "escape should consume while active")
    assert_eq(w1.kills[1], "SIGTERM", "escape kills watcher")

    -- 2. Ctrl+C
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local w2 = h.started_watchers[2]
    assert_true(h.binds["ctrl+c"] { session_id = "sess-1" }, "ctrl+c should consume while active")
    assert_eq(w2.kills[1], "SIGTERM", "ctrl+c kills watcher")

    -- 3. Toggle (cmd+e / focus_visible_pane again)
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local w3 = h.started_watchers[3]
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    assert_eq(w3.kills[1], "SIGTERM", "toggle kills watcher")
    assert_eq(#h.started_watchers, 3, "toggle should not start a new watcher")

    -- 4. Event-driven cancel action with matching token
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local w4 = h.started_watchers[4]
    local snap4 = h.encoded_snapshots[4]
    h.actions.focus_visible_pane_cancel.run({ session_id = "sess-1" }, { token = snap4.token })
    assert_eq(w4.kills[1], "SIGTERM", "cancel action kills watcher")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

run_test("WATCH_SCRIPT omits rex.after when timeout = 0 and cancels when view is nil", function()
  local h = create_harness { timeout = 0 }
  local ok, err = pcall(function()
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local watcher = h.started_watchers[1]
    local _, script_src = find_arg(watcher.cmd, "-e")
    assert_true(type(script_src) == "string", "WATCH_SCRIPT captured")

    local snap = h.encoded_snapshots[1]
    local res = execute_watch_script(script_src, snap, make_three_pane_view("sess-1"))
    assert_eq(#res.after_calls, 0, "rex.after must not be called when timeout = 0")
    assert_eq(#res.invoke_calls, 0, "should not cancel when view is unchanged")

    -- Simulate session/window gone
    res.set_view(nil)
    res.events["session_view_changed"](nil, { revision = snap.revision + 1 })
    assert_eq(#res.invoke_calls, 1, "should invoke cancel when view is nil")
    assert_eq(res.invoke_calls[1].name, "focus_visible_pane_cancel", "cancel action name")
    assert_eq(res.invoke_calls[1].args.token, snap.token, "cancel token")
    assert_eq(res.stop_codes[1], 0, "rex.stop(0) called")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

run_test("WATCH_SCRIPT schedules rex.after when timeout > 0", function()
  local h = create_harness { timeout = 150 }
  local ok, err = pcall(function()
    h.actions.focus_visible_pane.run { session_id = "sess-1" }
    local watcher = h.started_watchers[1]
    local _, script_src = find_arg(watcher.cmd, "-e")
    local snap = h.encoded_snapshots[1]

    local res = execute_watch_script(script_src, snap, make_three_pane_view("sess-1"))
    assert_eq(#res.after_calls, 1, "rex.after should be scheduled once")
    assert_eq(res.after_calls[1].delay, 150, "rex.after delay matches timeout")

    -- Trigger timer callback
    res.after_calls[1].cb()
    assert_eq(#res.invoke_calls, 1, "timer callback invokes cancel")
    assert_eq(res.invoke_calls[1].args.token, snap.token, "cancel token matches")
    assert_eq(res.stop_codes[1], 0, "rex.stop(0) called")
  end)
  h.cleanup()
  if not ok then
    error(err, 0)
  end
end)

io.write(string.format("\nSummary: %d passed, %d failed\n", passed, failed))
if failed > 0 then
  os.exit(1)
end
