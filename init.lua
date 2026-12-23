-- rex-focus-visible-pane: 纯 Rex Lua 可见分屏单键切换插件（仿 kitty `focus_visible_window`）
-- 特性：零浮窗、零顶部操作栏、零 1 秒按键模式提示框、零 Rex 设置改动。
-- 行为：
--   1. 仅 1 个可见分屏：无操作
--   2. 仅 2 个可见分屏：直接秒切到另一个可见分屏（对齐 kitty 默认行为）
--   3. 3 个及以上可见分屏：临时将每个可见分屏标题栏改写为高醒目彩色编号（如 🟠 1️⃣ 【 1 】），
--      通过轻量单键拦截函数（默认 1~9、0，以及 Esc / Ctrl+C 取消）实现单键直达；
--      同时按需拉起短生命周期事件监听：手动点击其他分屏、方向键切焦点、切 Tab、
--      布局变更或超时均自动退出选择模式并无损还原所有分屏原标题。

local M = { version = "0.1.0" }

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
  swap_key = "",
  characters = "1234567890",
  next_page_key = "tab",
  prev_page_key = "shift+tab",
  -- 仅 2 个可见分屏时直接切换或交换，不进入编号选择（对齐 kitty focus_visible_window）
  skip_when_two = true,
  -- 焦点分屏与非焦点分屏的颜色标识
  focused_marker = "🟠",
  normal_marker = "🔵",
  swap_marker = "🔄",
  -- 无操作超时自动退出秒数
  timeout = 15,
}

-- 本机配置也会处理远程会话。不同服务器可能使用相同的会话 ID。
local pending_by_session = {}
local token_seq = 0

local function session_key(server, session_id)
  return server and session_id and (server .. "\0" .. session_id) or session_id
end

local function warn(message, err)
  -- Rex Server 1.0.1 前台运行时，rex.log 的消息未出现在服务日志中。
  local detail = tostring(err):gsub("%c+", " ")
  io.stderr:write("rex-focus-visible-pane: " .. message .. " (" .. detail .. ")\n")
end

-- 先校验所有选项，再注册动作和按键。显式传入的 false 需要保留。
local function merge_config(opts)
  if opts == nil then
    return DEFAULTS
  end
  if type(opts) ~= "table" then
    error("rex-focus-visible-pane: setup options must be a table", 0)
  end
  for key in pairs(opts) do
    if DEFAULTS[key] == nil then
      error("rex-focus-visible-pane: unknown setup option '" .. tostring(key) .. "'", 0)
    end
  end

  local cfg = {}
  for key, default in pairs(DEFAULTS) do
    local value = opts[key]
    if value == nil then
      value = default
    elseif type(value) ~= type(default) then
      error(("rex-focus-visible-pane: option '%s' must be a %s"):format(key, type(default)), 0)
    end
    cfg[key] = value
  end
  if not (cfg.timeout >= 0 and cfg.timeout < math.huge) then
    error("rex-focus-visible-pane: option 'timeout' must be a finite number >= 0", 0)
  end
  return cfg
end

-- 每个候选键只占一个字节。具体标点键是否可绑定由 Rex 校验。
local function parse_characters(chars)
  if chars == "" or chars:find("[^!-~]") then
    error("rex-focus-visible-pane: option 'characters' must contain printable ASCII keys without spaces", 0)
  end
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

-- 加载插件时定位一次，避免首次选屏时同步启动 rex version。
local function resolve_rex_bin()
  local candidates = {}
  local bin_dir = os.getenv("REX_BIN_DIR")
  if bin_dir and bin_dir ~= "" then
    table.insert(candidates, bin_dir .. "/rex")
  end
  for dir in (os.getenv("PATH") or ""):gmatch("[^:]+") do
    if dir:sub(1, 1) == "/" then
      table.insert(candidates, dir .. "/rex")
    end
  end
  local home = os.getenv("HOME") or ""
  local bundle = "/Library/Application Support/com.superlogical.rex/RexServer/Versions/Current/Rex Server.app"
  table.insert(candidates, home .. bundle .. "/Contents/MacOS/rex")
  table.insert(candidates, "/opt/homebrew/bin/rex")
  table.insert(candidates, "/usr/local/bin/rex")
  for _, path in ipairs(candidates) do
    local f = io.open(path, "r")
    if f then
      f:close()
      return path
    end
  end
  return "rex"
end

local rex_bin = resolve_rex_bin()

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

-- 标题最多保留 120 字节。若省略号前的边界落在字符内部，回退到该字符的首字节。
local function truncate_label(text)
  if #text <= 120 then
    return text
  end
  local next_byte = 120 - #"…" + 1
  while next_byte > 1 do
    local b = text:byte(next_byte)
    if b < 0x80 or b >= 0xC0 then
      break
    end
    next_byte = next_byte - 1
  end
  return text:sub(1, next_byte - 1) .. "…"
end

-- 生成高醒目分屏标题（限制在 Rex 128 字符上限内）
local function format_badge_label(ch, orig_label, is_focused, cfg, page_tag, swap)
  local marker = is_focused and cfg.focused_marker or cfg.normal_marker
  local badge = KEYCAP[ch] or ("【" .. ch .. "】")
  if swap then
    marker = is_focused and (cfg.swap_marker .. " " .. marker) or cfg.swap_marker
    ch = "SWAP " .. ch
  end
  local suffix = orig_label ~= "" and ("  " .. orig_label) or ""
  local label = marker .. " " .. badge .. " 【 " .. ch .. " 】" .. page_tag .. " ━━━" .. suffix
  -- 只清理临时标题中的 C0、DEL 和 UTF-8 编码的 C1 控制字符，保留原标题用于还原。
  label = label:gsub("[%z\1-\31\127]", ""):gsub("\194[\128-\159]", "")
  return truncate_label(label)
end

-- rex.on 和 rex.after 只能在 rex do 脚本中使用。通过 --args 传入快照，脚本本身保持不变。
local WATCH_SCRIPT = [[
local start = rex.args

local function cancel()
  if start.targets then
    -- 远端没有加载本机的动作，在当前会话还原后再通知本机释放选择状态。
    for _, target in pairs(start.targets) do
      local _, err = rex.session.set_block_label(target)
      if err then
        io.stderr:write("Error: 还原远程分屏标题失败: " .. err .. "\n")
      end
    end
    print("restored")
  else
    local _, err = rex.invoke("focus_visible_pane_cancel", { token = start.token })
    if err then
      io.stderr:write("Error: 取消分屏选择失败: " .. err .. "\n")
    end
  end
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

local function start_watcher(st, snapshot)
  local cmd = { rex_bin, "do", "-s", st.session_id, "-e", WATCH_SCRIPT, "--args", "-" }
  local opts = { detach = true, stdout = false }
  opts.stderr = function(message)
    -- 正常启动时 rex do 也会向标准错误输出监听状态。
    if pending_by_session[st.key] == st and message:find("Error:", 1, true) then
      warn("分屏监听出错", message)
    end
  end
  if st.server then
    table.insert(cmd, 2, "-S")
    table.insert(cmd, 3, st.server)
    snapshot.targets = st.targets
    -- 远端脚本仅在还原结束后写标准输出，旧页的回调不能清除新页。
    opts.stdout = function()
      if pending_by_session[st.key] == st then
        pending_by_session[st.key] = nil
      end
    end
  end
  -- 快照可能包含原标题，只通过标准输入传递。
  opts.stdin = rex.json.encode(snapshot)
  -- 禁用超时时仍需监听手动切焦、切换标签页和关闭分屏。
  if snapshot.timeout > 0 then
    table.insert(cmd, "--for")
    table.insert(cmd, math.ceil(snapshot.timeout + 2) .. "s")
  end
  return rex.exec.start(cmd, opts)
end

local function restore_labels(session_id, targets)
  for _, target in pairs(targets) do
    local _, err = rex.session.set_block_label {
      session_id = session_id,
      block_id = target.block_id,
      label = target.label,
    }
    if err then
      warn("还原分屏标题失败", err)
    end
  end
end

-- 仅在需要编号时读取原标题，同时统计分屏数供监听脚本核对。
local function begin_selection(ctx, view, win, panes, chars, cfg, page, swap)
  local session_id = ctx.session_id or view.session_id
  local revision = view.revision or 0
  local labels, block_count = {}, 0
  for _, layer in ipairs(win.layers or {}) do
    for _, block in ipairs(layer.blocks or {}) do
      labels[block.block_id] = block.label or ""
      block_count = block_count + 1
    end
  end

  local targets = {}
  local page_count = math.ceil(#panes / #chars)
  local page_tag = page_count > 1 and string.format(" [%d/%d]", page, page_count) or ""
  local offset = (page - 1) * #chars
  for i = 1, math.min(#panes - offset, #chars) do
    local id, ch = panes[offset + i].block_id, chars[i]
    local label = labels[id] or ""
    local res, err = rex.session.set_block_label {
      block_id = id,
      label = format_badge_label(ch, label, id == win.focused_block_id, cfg, page_tag, swap),
    }
    if err then
      warn("设置分屏编号失败", err)
      restore_labels(session_id, targets)
      return
    end
    targets[ch] = { block_id = id, label = label }
    if res and res.revision then
      revision = math.max(revision, res.revision)
    end
  end

  token_seq = token_seq + 1
  local now = os.time()
  local st = {
    session_id = session_id,
    server = ctx.server,
    key = session_key(ctx.server, session_id),
    started_at = now,
    token = now .. "-" .. token_seq,
    targets = targets,
    swap = swap,
    page = page,
    page_count = page_count,
    window_id = win.window_id,
    focused_block_id = win.focused_block_id,
    pane_count = #panes,
  }
  pending_by_session[st.key] = st
  local watcher, err = start_watcher(st, {
    revision = revision,
    window_id = win.window_id,
    focused_block_id = win.focused_block_id,
    zoomed_block_id = win.zoomed_block_id,
    block_count = block_count,
    token = st.token,
    timeout = cfg.timeout,
  })
  if not watcher then
    pending_by_session[st.key] = nil
    warn("启动分屏监听失败", err)
    restore_labels(session_id, targets)
    return
  end
  st.watcher = watcher
end

local function cleanup_session(st)
  pending_by_session[st.key] = nil
  restore_labels(st.session_id, st.targets)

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

-- 两屏直达和多屏选定共用同一入口。交换时保持焦点跟随原分屏。
local function select_pane(session_id, source, target, swap)
  if not swap then
    rex.session.focus_block { session_id = session_id, block_id = target }
  elseif source and source ~= target then
    local _, err = rex.session.swap_blocks { session_id = session_id, block_id = source, other_block_id = target }
    if err then
      error(err, 0)
    end
  end
end

function M.setup(user_opts)
  local cfg = merge_config(user_opts)
  local char_list = parse_characters(cfg.characters)

  local swap_key = cfg.swap_key:lower()
  local pick_keys = {}
  local bound = { [cfg.key:lower()] = true, escape = true, esc = true, ["ctrl+c"] = true }
  for _, ch in ipairs(char_list) do
    local lower = ch:lower()
    pick_keys[lower] = ch
    if lower ~= ch then
      pick_keys["shift+" .. lower] = ch
    end
  end
  if swap_key ~= "" then
    if bound[swap_key] or pick_keys[swap_key] then
      error("rex-focus-visible-pane: swap_key conflicts with a trigger, selection or cancel key", 0)
    end
    bound[swap_key] = true
  end

  local function expired(st)
    -- 进程启动后也可能因连接失败而退出，失效的选择不能消费后续按键。
    return (cfg.timeout > 0 and os.time() - st.started_at > cfg.timeout) or (st.watcher and not st.watcher:running())
  end

  local function handle_pick_key(ctx, wanted_char, expected_token)
    local st = pending_by_session[session_key(ctx.server, ctx.session_id)]
    -- 无选择时透传按键，过期监听进程的取消请求不能影响新的选择。
    if not st or (expected_token and expected_token ~= "" and st.token ~= expected_token) then
      return false
    end

    local timed_out = expired(st)
    cleanup_session(st)
    if timed_out then
      return false
    end
    local target = st.targets[wanted_char]
    if target then
      select_pane(st.session_id, st.focused_block_id, target.block_id, st.swap)
    end
    return true
  end

  local function handle_page_key(ctx, delta)
    local st = pending_by_session[session_key(ctx.server, ctx.session_id)]
    if not st or st.page_count == 1 then
      return false
    end
    if delta % 1 ~= 0 then
      error("focus_visible_pane_page: delta must be an integer", 0)
    end

    -- 翻页时先还原旧页，再为新页启动独立计时。旧监听的 token 无法取消新页。
    local timed_out = expired(st)
    cleanup_session(st)
    if timed_out then
      return false
    end
    local view = rex.session.view {}
    local win = find_active_window(view)
    if not win or win.window_id ~= st.window_id or win.focused_block_id ~= st.focused_block_id then
      return false
    end
    local panes = visible_panes(win)
    if #panes ~= st.pane_count then
      return false
    end
    local page = (st.page - 1 + delta % st.page_count) % st.page_count + 1
    begin_selection(ctx, view, win, panes, char_list, cfg, page, st.swap)
    return true
  end

  local function trigger_selection(ctx, swap)
    local view, err = rex.session.view {}
    if view == nil then
      error(err or "failed to read session view", 0)
    end

    local session_id = ctx.session_id or view.session_id
    local st = pending_by_session[session_key(ctx.server, session_id)]
    if st then
      cleanup_session(st)
      return
    end

    local win = find_active_window(view)
    if not win then
      return
    end
    local panes = visible_panes(win)
    if #panes <= 1 or (swap and not win.focused_block_id) then
      return
    end
    if cfg.skip_when_two and #panes == 2 then
      local other = win.focused_block_id == panes[1].block_id and panes[2] or panes[1]
      select_pane(session_id, win.focused_block_id, other.block_id, swap)
    elseif session_id then
      begin_selection(ctx, view, win, panes, char_list, cfg, 1, swap)
    end
  end

  -- 主动作：触发可见分屏快速切换
  rex.action {
    name = "focus_visible_pane",
    title = "Focus Visible Pane",
    description = "Kitty-style visible pane switcher: toggles immediately on 2 panes, or labels 3+ panes for single-key focus",
    category = "Pane",
    keywords = "kitty focus visible window pane number jump switch",
    run = function(ctx)
      trigger_selection(ctx, false)
    end,
  }

  rex.action {
    name = "swap_visible_pane",
    title = "Swap Visible Pane",
    description = "Swap the focused pane with another visible pane",
    category = "Pane",
    run = function(ctx)
      trigger_selection(ctx, true)
    end,
  }

  -- 供 CLI / 外部显式触发的单键选择动作
  rex.action {
    name = "focus_visible_pane_pick",
    title = "Focus Visible Pane: Pick Key",
    category = "Pane",
    args = { key = "string" },
    run = function(ctx, args)
      handle_pick_key(ctx, (args.key or ""):upper())
    end,
  }

  rex.action {
    name = "focus_visible_pane_page",
    title = "Focus Visible Pane: Switch Page",
    category = "Pane",
    args = { delta = "number?" },
    run = function(ctx, args)
      handle_page_key(ctx, args.delta or 1)
    end,
  }

  -- 供监听进程或外部取消选择模式的动作（支持 token 精确匹配防并发误取消）
  rex.action {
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

  if swap_key ~= "" then
    rex.bind(cfg.swap_key, "swap_visible_pane")
  end

  -- 绑定候选单键拦截函数（未激活选择时 return false 直接透传给终端）
  for key, ch in pairs(pick_keys) do
    rex.bind(key, function(ctx)
      return handle_pick_key(ctx, ch)
    end)
  end

  -- 优先保留已有的触发、选屏和取消键。
  local function bind_page_key(key, delta)
    local name = key:lower()
    if key ~= "" and not bound[name] and not pick_keys[name] then
      bound[name] = true
      rex.bind(key, function(ctx)
        return handle_page_key(ctx, delta)
      end)
    end
  end
  bind_page_key(cfg.next_page_key, 1)
  bind_page_key(cfg.prev_page_key, -1)

  -- 绑定取消键拦截函数（未激活选择时 return false 直接透传给终端，不影响 Vim Esc / Ctrl+C）
  local cancel_fn = function(ctx)
    return handle_pick_key(ctx, nil)
  end
  rex.bind("escape", cancel_fn)
  rex.bind("ctrl+c", cancel_fn)

  return M
end

return M
