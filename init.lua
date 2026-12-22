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
  -- 进入编号选择时调用 client.pane_header.reveal，兼容 on_hover / hidden 标题栏模式
  reveal_headers = true,
  -- 选择器回退策略："on_error"（默认，reveal 失败时回退）、"always"（直接打开选择器）、"never"（不回退）
  picker_fallback = "on_error",
}

local VALID_PICKER_FALLBACK = {
  on_error = true,
  always = true,
  never = true,
}

-- 运行时会话状态缓存（按 session_id 隔离）
local pending_by_session = {}
local token_seq = 0
local cached_rex_bin = nil

-- 只合并已知配置，保留显式传入的 false（例如 skip_when_two、reveal_headers）。
local function merge_config(user_opts)
  if type(user_opts) ~= "table" then
    return DEFAULTS
  end
  local cfg = {}
  for key, default in pairs(DEFAULTS) do
    local value = user_opts[key]
    if value == nil then
      value = default
    end
    cfg[key] = value
  end
  if not VALID_PICKER_FALLBACK[cfg.picker_fallback] then
    cfg.picker_fallback = DEFAULTS.picker_fallback
  end
  return cfg
end

-- 将字符集拆分为去重后的大写单字符列表
local function parse_characters(chars)
  local list = {}
  local seen = {}
  for ch in chars:upper():gmatch(".") do
    if not seen[ch] then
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

local FULL_RECT = { 0, 0, 1, 1 }

-- 平铺和浮动布局共用一次递归，只保留排序需要的左上角坐标。
local function collect_panes(node, bounds, panes)
  if type(node) ~= "table" then
    return
  end
  if node.block_id then
    local rect = node.rect or FULL_RECT
    local x, y = rect[1], rect[2]
    if bounds then
      x = bounds[1] + x * bounds[3]
      y = bounds[2] + y * bounds[4]
    end
    table.insert(panes, { block_id = node.block_id, x = x, y = y, floating = bounds ~= nil })
  elseif node.split then
    collect_panes(node.split.before, bounds, panes)
    collect_panes(node.split.after, bounds, panes)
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

local function visible_panes(win)
  local panes = {}
  -- 放大的浮动分屏独占窗口，没有其他可切换目标。
  if win.zoomed_block_id and win.zoomed_block_id ~= win.tiled_zoomed_block_id then
    return panes
  end

  for _, layer in ipairs(win.layers or {}) do
    if layer.kind == "tiled" then
      if win.tiled_zoomed_block_id then
        table.insert(panes, { block_id = win.tiled_zoomed_block_id, x = 0, y = 0, floating = false })
      else
        collect_panes(layer.layout, nil, panes)
      end
    elseif layer.state ~= "minimized" then
      collect_panes(layer.layout, layer.bounds or FULL_RECT, panes)
    end
  end

  -- 按视觉阅读顺序排序：从上到下（y 容差 0.02），同行从左到右
  table.sort(panes, function(a, b)
    if math.abs(a.y - b.y) > 0.02 then
      return a.y < b.y
    end
    if math.abs(a.x - b.x) > 0.02 then
      return a.x < b.x
    end
    if a.floating ~= b.floating then
      return not a.floating
    end
    return a.block_id < b.block_id
  end)

  return panes
end

-- 生成高醒目分屏标题（限制在 Rex 128 字符上限内）
local function format_badge_label(ch, orig_label, is_focused, cfg)
  local marker = is_focused and cfg.focused_marker or cfg.normal_marker
  local badge = KEYCAP[ch] or ("【" .. ch .. "】")
  local suffix = orig_label ~= "" and ("  " .. orig_label) or ""
  return string.format("%s %s 【 %s 】 ━━━%s", marker, badge, ch, suffix):sub(1, 120)
end

-- rex.on 和 rex.after 只能在 rex do 脚本中使用。通过 --args 传入快照，脚本本身保持不变。
local WATCH_SCRIPT = [[
local start = rex.args

local function cancel()
  rex.invoke("focus_visible_pane_cancel", { token = start.token })
  rex.stop(0)
end

local function check_view()
  local view = rex.session.view{}
  if not view or view.active_window_id ~= start.window_id then
    return cancel()
  end
  for _, win in ipairs(view.windows or {}) do
    if win.window_id == start.window_id then
      if win.focused_block_id ~= start.focused_block_id or win.zoomed_block_id ~= start.zoomed_block_id then
        return cancel()
      end
      local count = 0
      for _, layer in ipairs(win.layers or {}) do
        count = count + #(layer.blocks or {})
      end
      if count ~= start.block_count then
        return cancel()
      end
      return
    end
  end
  cancel()
end

rex.on("session_view_changed", function(_, ev)
  if not ev or not ev.revision or ev.revision > start.revision then
    check_view()
  end
end)
rex.on("active_window_changed", cancel)
rex.on("window_closed", cancel)
rex.on("block_created", cancel)
rex.on("block_closed", cancel)
if start.timeout > 0 then
  rex.after(start.timeout, cancel)
end
-- 补查启动监听之前发生的焦点或布局变化。
check_view()
]]

local function start_watcher(session_id, snapshot)
  local rex_bin = resolve_rex_bin()
  if not rex_bin then
    return
  end
  local max_for = math.max(2, math.floor(snapshot.timeout + 2)) .. "s"
  return rex.exec.start(
    { rex_bin, "do", "-s", session_id, "--for", max_for,
      "-e", WATCH_SCRIPT, "--args", rex.json.encode(snapshot) },
    { detach = true, stdout = false, stderr = false }
  )
end

-- 读取当前窗口中所有分屏的原始标题，并统计分屏数供监听脚本核对。
local function collect_block_labels(win)
  local labels, block_count = {}, 0
  for _, layer in ipairs(win.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      labels[block.block_id] = block.label or ""
      block_count = block_count + 1
    end
  end
  return labels, block_count
end

-- 通过受保护调用触发 Rex 客户端临时显示分屏标题栏。
local function reveal_pane_headers()
  if type(rex.client) ~= "table" or type(rex.client.queue) ~= "function" then
    return false, "rex.client.queue unavailable"
  end
  local ok, res, err = pcall(rex.client.queue, "client.pane_header.reveal")
  if not ok then
    return false, res
  end
  if res == false or (res == nil and err ~= nil) then
    return false, err or "client.pane_header.reveal failed"
  end
  return true
end

-- 无损还原临时改写过的分屏标题。
local function restore_labels(session_id, targets)
  for _, target in pairs(targets) do
    rex.session.set_block_label{
      session_id = session_id,
      block_id = target.block_id,
      label = target.label,
    }
  end
end

-- 回退到 Rex 原生选择器（按阅读顺序列出可见分屏，不修改标题也不占用单键捕获）。
local function open_pane_picker(session_id, win, panes, cfg, labels)
  if type(rex.ui) ~= "table" or type(rex.ui.pick) ~= "function" then
    return
  end
  if not labels then
    labels = collect_block_labels(win)
  end

  local items = {}
  for i, pane in ipairs(panes) do
    local id = pane.block_id
    local marker = id == win.focused_block_id and cfg.focused_marker or cfg.normal_marker
    local label = labels[id] or ""
    if label:match("^%s*$") then
      label = "Pane " .. i
    end
    table.insert(items, {
      id = id,
      title = string.format("%d. %s %s", i, marker, label),
    })
  end

  local opts = {
    title = "Focus Visible Pane",
    placeholder = "Select a visible pane...",
    items = items,
  }
  if type(cfg.timeout) == "number" and cfg.timeout > 0 then
    opts.timeout = math.min(cfg.timeout, 3600)
  end

  local ok, chosen = pcall(rex.ui.pick, opts)
  if not ok or type(chosen) ~= "string" or chosen == "" then
    return
  end

  local focus_args = { block_id = chosen }
  if session_id then
    focus_args.session_id = session_id
  end
  rex.session.focus_block(focus_args)
end

-- 仅在需要编号时读取原标题，同时统计分屏数供监听脚本核对。
local function begin_selection(session_id, win, panes, revision, chars, cfg)
  local labels, block_count = collect_block_labels(win)

  local targets = {}
  for i = 1, math.min(#panes, #chars) do
    local id, ch = panes[i].block_id, chars[i]
    local label = labels[id] or ""
    targets[ch] = { block_id = id, label = label }
    local res = rex.session.set_block_label{
      block_id = id,
      label = format_badge_label(ch, label, id == win.focused_block_id, cfg),
    }
    if res and res.revision then
      revision = math.max(revision, res.revision)
    end
  end

  if cfg.reveal_headers then
    local revealed = reveal_pane_headers()
    if not revealed and cfg.picker_fallback == "on_error" then
      restore_labels(session_id, targets)
      open_pane_picker(session_id, win, panes, cfg, labels)
      return
    end
  end

  token_seq = token_seq + 1
  local now = os.time()
  local st = { started_at = now, token = now .. "-" .. token_seq, targets = targets }
  pending_by_session[session_id] = st
  st.watcher = start_watcher(session_id, {
    revision = revision,
    window_id = win.window_id,
    focused_block_id = win.focused_block_id,
    zoomed_block_id = win.zoomed_block_id,
    block_count = block_count,
    token = st.token,
    timeout = cfg.timeout,
  })
end

local function cleanup_session(session_id, st)
  pending_by_session[session_id] = nil
  restore_labels(session_id, st.targets)

  -- 监听进程也会发起取消。过早终止它会中断当前请求，导致部分标题未还原。
  local watcher = st.watcher
  if watcher then
    pcall(function()
      if watcher:running() then
        watcher:kill("SIGTERM")
      end
    end)
  end
end

function M.setup(user_opts)
  local cfg = merge_config(user_opts)
  local char_list = parse_characters(cfg.characters)

  local function handle_pick_key(ctx, wanted_char, expected_token)
    local session_id = ctx and ctx.session_id
    local st = pending_by_session[session_id]
    -- 无选择时透传按键，过期监听进程的取消请求不能影响新的选择。
    if not st or (expected_token and expected_token ~= "" and st.token ~= expected_token) then
      return false
    end

    local expired = cfg.timeout > 0 and os.time() - st.started_at > cfg.timeout
    cleanup_session(session_id, st)
    if expired then
      return false
    end
    local target = st.targets[wanted_char]
    if target then
      rex.session.focus_block{ session_id = session_id, block_id = target.block_id }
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

      local session_id = ctx.session_id or view.session_id
      local st = pending_by_session[session_id]
      if st then
        cleanup_session(session_id, st)
        return
      end

      local win = find_active_window(view)
      if not win then
        return
      end
      local panes = visible_panes(win)
      if #panes <= 1 then
        return
      end
      if cfg.skip_when_two and #panes == 2 then
        local other = win.focused_block_id == panes[1].block_id and panes[2] or panes[1]
        rex.session.focus_block{ block_id = other.block_id }
      elseif cfg.picker_fallback == "always" then
        open_pane_picker(session_id, win, panes, cfg)
      elseif session_id then
        begin_selection(session_id, win, panes, view.revision or 0, char_list, cfg)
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

  -- 仅在启用标题栏单键选择时注册单键与取消键拦截（picker_fallback = "always" 不捕获单键）
  if cfg.picker_fallback ~= "always" then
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
  end

  return M
end

return M
