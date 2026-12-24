-- 模拟一排分屏，通过实际注册的动作驱动插件。
return function(count, opts, title)
  local blocks, layout = {}
  for i = 1, count do
    blocks[i] = { block_id = i, label = title or ("分屏" .. i) }
    local pane = { block_id = i, rect = { (i - 1) / count, 0, 1 / count, 1 } }
    layout = layout and { split = { before = layout, after = pane } } or pane
  end
  local win = { window_id = "w", focused_block_id = 1, layers = { { kind = "tiled", blocks = blocks, layout = layout } } }
  local ctx = { session_id = "s" }
  local state = { keys = {}, blocks = blocks, win = win, ctx = ctx, warnings = {} }
  local actions = {}
  state.api = {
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
        return { revision = 1 }
      end,
      focus_block = function(args)
        win.focused_block_id = args.block_id
      end,
    },
    -- 不提供同步调用，防止选屏路径再引入阻塞式 CLI 探测。
    exec = {
      start = function(cmd, options)
        local watcher = { cmd = cmd, args = state.snapshot, options = options }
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
    },
    json = {
      encode = function(snapshot)
        state.snapshot = snapshot
        return "{}"
      end,
    },
  }
  local stderr = {}
  function stderr.write(_, message)
    table.insert(state.warnings, message)
  end
  local plugin = assert(loadfile("init.lua"))
  local env = { rex = state.api, io = { open = io.open, stderr = stderr } }
  setfenv(plugin, setmetatable(env, { __index = _G }))
  plugin().setup(opts)
  function state.run(name, args)
    return actions[name](ctx, args or {})
  end
  function state.key(key)
    return state.keys[key](ctx)
  end
  -- 将最后一个分屏移到浮层，保留按 ID 索引的全部分屏。
  function state.float_last()
    local tiled = win.layers[1]
    local floating = { kind = "floating", state = "normal", layout = tiled.layout.split.after, blocks = { blocks[count] } }
    tiled.blocks = { unpack(blocks, 1, count - 1) }
    tiled.layout = tiled.layout.split.before
    win.layers[2] = floating
    return floating
  end
  return state
end
