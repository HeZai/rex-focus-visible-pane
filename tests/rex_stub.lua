-- 模拟一排分屏，通过实际注册的动作驱动插件。
return function(count, opts, title)
  local blocks, layout = {}
  for i = 1, count do
    blocks[i] = { block_id = i, label = title or ("分屏" .. i) }
    local pane = { block_id = i, rect = { (i - 1) / count, 0, 1 / count, 1 } }
    layout = layout and { split = { before = layout, after = pane } } or pane
  end
  local win = { window_id = "w", focused_block_id = 1, layers = { { kind = "tiled", blocks = blocks, layout = layout } } }
  local state = { keys = {}, blocks = blocks, win = win }
  local actions = {}
  local ctx = { session_id = "s" }
  _G.rex = {
    action = function(spec)
      actions[spec.name] = spec.run
    end,
    bind = function(key, fn)
      assert(not state.keys[key], "重复绑定 " .. key)
      state.keys[key] = fn
    end,
    session = {
      view = function()
        return { session_id = "s", active_window_id = "w", windows = { win } }
      end,
      set_block_label = function(args)
        blocks[args.block_id].label = args.label
      end,
      focus_block = function(args)
        win.focused_block_id = args.block_id
      end,
    },
    exec = setmetatable({
      start = function(cmd)
        local watcher = { cmd = cmd, args = state.snapshot }
        function watcher.running()
          return not watcher.stopped
        end
        function watcher:kill(signal)
          assert(signal == "SIGTERM")
          self.stopped = true
        end
        state.watcher = watcher
        return watcher
      end,
    }, {
      __call = function()
        return { ok = true }
      end,
    }),
    json = {
      encode = function(snapshot)
        state.snapshot = snapshot
        return "{}"
      end,
    },
  }
  dofile("init.lua").setup(opts)
  function state.run(name, args)
    return actions[name](ctx, args or {})
  end
  function state.key(key)
    return state.keys[key](ctx)
  end
  return state
end
