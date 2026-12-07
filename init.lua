-- rex-focus-visible-pane: 纯 Rex Lua 可见分屏单键切换插件（仿 kitty `focus_visible_window`）
-- 特性：零浮窗、零顶部操作栏、零 1 秒按键模式提示框、零 Rex 设置改动。
-- 行为：
--   1. 仅 1 个可见分屏：无操作
--   2. 仅 2 个可见分屏：直接秒切到另一个可见分屏（对齐 kitty 默认行为）
--   3. 3 个及以上可见分屏：临时将每个可见分屏标题栏改写为高醒目彩色编号（如 🟠 1️⃣ 【 1 】），
--      通过轻量单键拦截函数（默认 1~9、0，以及 Esc / Ctrl+C 取消）实现单键直达；
--      同时按需拉起短生命周期事件监听：手动点击其他分屏、方向键切焦点、切 Tab、
--      布局变更或超时均自动退出选择模式并无损还原所有分屏原标题。

local M = {}

-- 数字键帽图标（1~9, 0），在浅色与深色主题标题栏下均有高辨识度
local KEYCAP = {
  ["1"] = "1️⃣",
  ["2"] = "2️⃣",
  ["3"] = "3️⃣",
  ["4"] = "4️⃣",
  ["5"] = "5️⃣",
  ["6"] = "6️⃣",
  ["7"] = "7️⃣",
  ["8"] = "8️⃣",
  ["9"] = "9️⃣",
  ["0"] = "0️⃣",
}

-- 默认配置（默认仅绑定数字 1~9、0，避免干扰日常 a~z / 空格 / 回车输入）
local DEFAULTS = {
  key = "cmd+e",
  characters = "1234567890",
  -- 仅 2 个可见分屏时直接切换，不进入编号选择（对齐 kitty focus_visible_window）
  skip_when_two = true,
  -- 焦点分屏与非焦点分屏的颜色标识
  focused_marker = "🟠",
  normal_marker = "🔵",
  -- 无操作超时自动退出秒数
  timeout = 15,
}

-- 运行时会话状态缓存（按 session_id 隔离）
local pending_by_session = {}
local token_seq = 0
local cached_rex_bin = nil

-- 浅合并用户配置与默认配置
local function merge_config(user_opts)
  local cfg = {
    key = DEFAULTS.key,
    characters = DEFAULTS.characters,
    skip_when_two = DEFAULTS.skip_when_two,
    focused_marker = DEFAULTS.focused_marker,
    normal_marker = DEFAULTS.normal_marker,
    timeout = DEFAULTS.timeout,
  }
  if type(user_opts) ~= "table" then
    return cfg
  end
  for _, field in ipairs({
    "key",
    "characters",
    "skip_when_two",
    "focused_marker",
    "normal_marker",
    "timeout",
  }) do
    if user_opts[field] ~= nil then
      cfg[field] = user_opts[field]
    end
  end
  return cfg
end

-- 将字符集拆分为去重后的大写单字符列表
local function parse_characters(chars)
  local list = {}
  local seen = {}
  for i = 1, #chars do
    local ch = chars:sub(i, i):upper()
    if ch ~= "" and not seen[ch] then
      seen[ch] = true
      table.insert(list, ch)
    end
  end
  return list
end

-- 定位本机 rex CLI 路径（仅首次探测并缓存）
local function resolve_rex_bin()
  if cached_rex_bin ~= nil then
    return cached_rex_bin
  end
  local r = rex.exec({ "rex", "version" }, { timeout = 2, stdout = false, stderr = false })
  if r ~= nil and r.ok then
    cached_rex_bin = "rex"
    return cached_rex_bin
  end
  local home = os.getenv("HOME") or ""
  local candidates = {
    home .. "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app/Contents/MacOS/rex",
    "/opt/homebrew/bin/rex",
    "/usr/local/bin/rex",
  }
  for _, path in ipairs(candidates) do
    local f = io.open(path, "r")
    if f ~= nil then
      f:close()
      cached_rex_bin = path
      return cached_rex_bin
    end
  end
  return nil
end

-- 递归遍历 layout 树收集叶子分屏及其归一化矩形
local function collect_layout_leaves(node, out)
  if type(node) ~= "table" then
    return
  end
  if node.block_id ~= nil then
    table.insert(out, {
      block_id = node.block_id,
      rect = node.rect or { 0, 0, 1, 1 },
    })
    return
  end
  if type(node.split) == "table" then
    collect_layout_leaves(node.split.before, out)
    collect_layout_leaves(node.split.after, out)
  end
end

-- 查找当前活动窗口
local function find_active_window(view)
  if type(view) ~= "table" or type(view.windows) ~= "table" then
    return nil
  end
  for _, win in ipairs(view.windows) do
    if win.window_id == view.active_window_id then
      return win
    end
  end
  return view.windows[1]
end

-- 构建 block_id -> label 映射表
local function index_block_labels(win)
  local labels = {}
  for _, layer in ipairs(win.layers or {}) do
    for _, blk in ipairs(layer.blocks or {}) do
      if blk.block_id ~= nil then
        labels[blk.block_id] = blk.label or ""
      end
    end
  end
  return labels
end

-- 收集当前活动窗口的所有可见目标分屏（含未最小化的浮动分屏）
local function inspect_active_window(view)
  local win = find_active_window(view)
  if win == nil then
    return nil, {}
  end

  local block_labels = index_block_labels(win)
  local panes = {}

  -- 若浮动分屏处于全屏放大状态，此时只可见该单个分屏
  if win.zoomed_block_id ~= nil and win.zoomed_block_id ~= win.tiled_zoomed_block_id then
    return win, {
      {
        block_id = win.zoomed_block_id,
        rect = { 0, 0, 1, 1 },
        label = block_labels[win.zoomed_block_id] or "",
        floating = true,
      },
    }
  end

  for _, layer in ipairs(win.layers or {}) do
    if layer.kind == "tiled" then
      if win.tiled_zoomed_block_id ~= nil then
        table.insert(panes, {
          block_id = win.tiled_zoomed_block_id,
          rect = { 0, 0, 1, 1 },
          label = block_labels[win.tiled_zoomed_block_id] or "",
          floating = false,
        })
      else
        local leaves = {}
        collect_layout_leaves(layer.layout, leaves)
        for _, leaf in ipairs(leaves) do
          table.insert(panes, {
            block_id = leaf.block_id,
            rect = leaf.rect,
            label = block_labels[leaf.block_id] or "",
            floating = false,
          })
        end
      end
    elseif layer.state ~= "minimized" then
      local b = layer.bounds or { 0, 0, 1, 1 }
      local bx, by, bw, bh = b[1], b[2], b[3], b[4]
      local leaves = {}
      collect_layout_leaves(layer.layout, leaves)
      for _, leaf in ipairs(leaves) do
        local r = leaf.rect
        table.insert(panes, {
          block_id = leaf.block_id,
          rect = {
            bx + r[1] * bw,
            by + r[2] * bh,
            r[3] * bw,
            r[4] * bh,
          },
          label = block_labels[leaf.block_id] or "",
          floating = true,
        })
      end
    end
  end

  -- 按视觉阅读顺序排序：从上到下（y 容差 0.02），同行从左到右
  table.sort(panes, function(a, b)
    local ay, by = a.rect[2], b.rect[2]
    if math.abs(ay - by) > 0.02 then
      return ay < by
    end
    local ax, bx = a.rect[1], b.rect[1]
    if math.abs(ax - bx) > 0.02 then
      return ax < bx
    end
    if a.floating ~= b.floating then
      return not a.floating
    end
    return a.block_id < b.block_id
  end)

  return win, panes
end

-- 生成高醒目分屏标题（限制在 Rex 128 字符上限内）
local function format_badge_label(ch, orig_label, is_focused, cfg)
  local marker = is_focused and cfg.focused_marker or cfg.normal_marker
  local badge = KEYCAP[ch] or ("【" .. ch .. "】")
  local suffix = (orig_label ~= nil and orig_label ~= "") and ("  " .. orig_label) or ""
  local text = string.format("%s %s 【 %s 】 ━━━%s", marker, badge, ch, suffix)
  if #text > 120 then
    text = text:sub(1, 120)
  end
  return text
end

-- 构建短生命周期事件监听 Lua 脚本：
-- 监听手动点击其他分屏、方向键切焦点、切 Tab、缩放/增删分屏或超时，自动退出选择模式并还原标题
local function build_watch_script(params)
  local lines = {
    "local start_rev = " .. tostring(params.start_rev or 0),
    "local start_win = " .. string.format("%q", params.window_id or ""),
    "local start_blk = " .. string.format("%q", params.focused_block_id or ""),
    "local start_zoom = " .. string.format("%q", params.zoomed_block_id or ""),
    "local start_count = " .. tostring(params.block_count or 0),
    "local token = " .. string.format("%q", params.token or ""),
    "local timeout_sec = " .. tostring(params.timeout or 15),
    "local stopped = false",
    "local function cancel_and_stop()",
    "  if stopped then return end",
    "  stopped = true",
    "  rex.invoke('focus_visible_pane_cancel', { token = token })",
    "  rex.stop(0)",
    "end",
    "local function check_view()",
    "  if stopped then return end",
    "  local v = rex.session.view{}",
    "  if v == nil then cancel_and_stop() return end",
    "  if v.active_window_id ~= start_win then cancel_and_stop() return end",
    "  local win = nil",
    "  for _, w in ipairs(v.windows or {}) do",
    "    if w.window_id == start_win then win = w break end",
    "  end",
    "  if win == nil then cancel_and_stop() return end",
    "  if (win.focused_block_id or '') ~= start_blk then cancel_and_stop() return end",
    "  if (win.zoomed_block_id or '') ~= start_zoom then cancel_and_stop() return end",
    "  local cnt = 0",
    "  for _, l in ipairs(win.layers or {}) do cnt = cnt + #(l.blocks or {}) end",
    "  if cnt ~= start_count then cancel_and_stop() return end",
    "end",
    "rex.on('session_view_changed', function(_, ev)",
    "  if ev and ev.revision and ev.revision <= start_rev then return end",
    "  check_view()",
    "end)",
    "rex.on('active_window_changed', cancel_and_stop)",
    "rex.on('window_closed', cancel_and_stop)",
    "rex.on('block_created', cancel_and_stop)",
    "rex.on('block_closed', cancel_and_stop)",
    "if timeout_sec > 0 then rex.after(timeout_sec, cancel_and_stop) end",
    "-- 启动后立即核查一次，避免监听拉起瞬间错过用户手动点选",
    "check_view()",
  }
  return table.concat(lines, "\n")
end

-- 停止指定会话关联的短生命周期监听进程
local function stop_watcher(st)
  if st ~= nil and st.watcher ~= nil then
    local w = st.watcher
    st.watcher = nil
    pcall(function()
      if w:running() then
        w:kill("SIGTERM")
      end
    end)
  end
end

-- 无损还原指定会话的全部临时分屏标题，并终止监听进程
local function cleanup_session(session_key, expected_token)
  local st = session_key and pending_by_session[session_key] or nil
  if st == nil then
    return false
  end
  if expected_token ~= nil and expected_token ~= "" and st.token ~= expected_token then
    return false
  end
  pending_by_session[session_key] = nil
  stop_watcher(st)

  if type(st.original_labels) == "table" then
    for block_id, orig_label in pairs(st.original_labels) do
      rex.session.set_block_label{
        session_id = st.session_id,
        block_id = block_id,
        label = orig_label,
      }
    end
  end
  return true
end

-- 启动短生命周期事件监听（仅在激活 3+ 分屏选择期间运行）
local function start_watcher(session_key, params)
  local rex_bin = resolve_rex_bin()
  if rex_bin == nil then
    return nil
  end
  local max_for = tostring(math.max(2, math.floor((params.timeout or 15) + 2))) .. "s"
  local script = build_watch_script(params)
  return rex.exec.start(
    { rex_bin, "do", "-s", session_key, "--for", max_for, "-e", script },
    { detach = true, stdout = false, stderr = false }
  )
end

-- 注册插件动作与单键拦截函数
function M.setup(user_opts)
  local cfg = merge_config(user_opts)
  local char_list = parse_characters(cfg.characters)

  -- 处理候选单键或取消键：未处于选分屏状态时直接返回 false 放行给终端
  local function handle_pick_key(ctx, wanted_char, expected_token)
    local session_key = ctx and ctx.session_id or nil
    local st = session_key and pending_by_session[session_key] or nil
    if st == nil then
      return false
    end
    if expected_token ~= nil and expected_token ~= "" and st.token ~= expected_token then
      return false
    end

    -- 超时兜底：过期后自动还原标题并放行本次按键，避免误吞用户输入
    if cfg.timeout and cfg.timeout > 0 and (os.time() - st.started_at) > cfg.timeout then
      cleanup_session(session_key)
      return false
    end

    local target_block_id = wanted_char and st.targets[wanted_char] or nil
    cleanup_session(session_key)

    if target_block_id ~= nil then
      rex.session.focus_block{
        session_id = st.session_id,
        block_id = target_block_id,
      }
    end
    return true
  end

  -- 主动作：触发可见分屏快速切换
  rex.action{
    name = "focus_visible_pane",
    title = "Focus Visible Pane",
    description = "Kitty-style visible pane switcher: toggles immediately on 2 panes, or labels 3+ panes for single-key focus",
    category = "Pane",
    keywords = "kitty focus visible window pane number jump switch",
    run = function(ctx)
      local view, err = rex.session.view{}
      if view == nil then
        error(err or "failed to read session view", 0)
      end

      local session_key = ctx.session_id or view.session_id

      -- 若已在选择状态，再次按触发键视为取消并还原标题
      if session_key and pending_by_session[session_key] ~= nil then
        cleanup_session(session_key)
        return
      end

      local win, panes = inspect_active_window(view)
      if win == nil or #panes <= 1 then
        return
      end

      -- 仅 2 个可见分屏：直接秒切到另一个分屏（对齐 kitty）
      if cfg.skip_when_two and #panes == 2 then
        local target = panes[1].block_id
        if win.focused_block_id == panes[1].block_id then
          target = panes[2].block_id
        end
        rex.session.focus_block{ block_id = target }
        return
      end

      -- 3 个及以上可见分屏：记录原标题并改写为高醒目彩色编号
      local max_count = math.min(#panes, #char_list)
      local targets = {}
      local original_labels = {}
      local last_rev = view.revision or 0

      for i = 1, max_count do
        local pane = panes[i]
        local ch = char_list[i]
        local is_focused = (pane.block_id == win.focused_block_id)
        targets[ch] = pane.block_id
        original_labels[pane.block_id] = pane.label

        local res = rex.session.set_block_label{
          block_id = pane.block_id,
          label = format_badge_label(ch, pane.label, is_focused, cfg),
        }
        if res ~= nil and res.revision ~= nil and res.revision > last_rev then
          last_rev = res.revision
        end
      end

      if session_key then
        token_seq = token_seq + 1
        local token = tostring(os.time()) .. "-" .. tostring(token_seq)

        local block_count = 0
        for _, l in ipairs(win.layers or {}) do
          block_count = block_count + #(l.blocks or {})
        end

        local st = {
          session_id = session_key,
          window_id = win.window_id,
          started_at = os.time(),
          token = token,
          targets = targets,
          original_labels = original_labels,
          watcher = nil,
        }
        pending_by_session[session_key] = st

        -- 按需拉起短生命周期监听：手动点选其他分屏/方向键切焦/切 Tab/改布局/超时均自动关闭选择模式
        st.watcher = start_watcher(session_key, {
          start_rev = last_rev,
          window_id = win.window_id,
          focused_block_id = win.focused_block_id,
          zoomed_block_id = win.zoomed_block_id,
          block_count = block_count,
          token = token,
          timeout = cfg.timeout,
        })
      end
    end,
  }

  -- 供 CLI / 外部显式触发的单键选择动作
  rex.action{
    name = "focus_visible_pane_pick",
    title = "Focus Visible Pane: Pick Key",
    category = "Pane",
    args = { key = "string" },
    run = function(ctx, args)
      handle_pick_key(ctx, (args.key or ""):upper())
    end,
  }

  -- 供监听进程或外部取消选择模式的动作（支持 token 精确匹配防并发误取消）
  rex.action{
    name = "focus_visible_pane_cancel",
    title = "Focus Visible Pane: Cancel",
    category = "Pane",
    args = { token = "string?" },
    run = function(ctx, args)
      handle_pick_key(ctx, nil, args.token)
    end,
  }

  -- 绑定触发快捷键
  if cfg.key and cfg.key ~= "" then
    rex.bind(cfg.key, "focus_visible_pane")
  end

  -- 绑定候选单键拦截函数（未激活选择时 return false 直接透传给终端）
  for _, ch in ipairs(char_list) do
    local lower = ch:lower()
    local pick_fn = function(ctx)
      return handle_pick_key(ctx, ch)
    end
    rex.bind(lower, pick_fn)
    if lower ~= ch then
      rex.bind("shift+" .. lower, pick_fn)
    end
  end

  -- 绑定取消键拦截函数（未激活选择时 return false 直接透传给终端，不影响 Vim Esc / Ctrl+C）
  local cancel_fn = function(ctx)
    return handle_pick_key(ctx, nil)
  end
  rex.bind("escape", cancel_fn)
  rex.bind("ctrl+c", cancel_fn)

  return M
end

return M
