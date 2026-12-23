local setup = dofile("tests/rex_stub.lua")

-- 标记了一部分分屏后失败，不留下不可见的选屏目标。
local s = setup(3)
local set_label = s.api.session.set_block_label
s.api.session.set_block_label = function(args)
  if args.block_id == 2 then
    return nil, "label failed"
  end
  return set_label(args)
end
s.run("focus_visible_pane")
assert(not s.watcher and not s.key("1") and s.blocks[1].label == "分屏1")
assert(s.warnings[1]:find("label failed", 1, true))

-- 启动失败时回滚所有标题，并允许下一次选择。
s = setup(3)
local start = s.api.exec.start
s.api.exec.start = function()
  return nil, "spawn failed"
end
s.run("focus_visible_pane")
assert(not s.key("1") and s.warnings[1]:find("spawn failed", 1, true))
for i, block in ipairs(s.blocks) do
  assert(block.label == "分屏" .. i)
end
s.api.exec.start = start
s.run("focus_visible_pane")
assert(s.key("2") and s.win.focused_block_id == 2)

-- 子进程启动后连接失败，即使不设超时也不能吞掉按键。
s = setup(3, { timeout = 0 })
s.run("focus_visible_pane")
s.watcher.options.stderr("listening: 5 handlers")
assert(#s.warnings == 0)
s.watcher.options.stderr("Error: connection failed")
s.watcher.stopped = true
assert(not s.key("3") and s.win.focused_block_id == 1)
assert(s.warnings[1]:find("connection failed", 1, true))
assert(s.blocks[3].label == "分屏3")

-- 模拟本机配置处理两个相同 ID 的会话，远端没有安装插件。
local remote = setup(3, nil, "远端")
local remote_api = remote.api.session
s = setup(3, { timeout = 0 })
local local_api = s.api.session
s.run("focus_visible_pane")
local first = s.watcher
s.ctx.server = "other"
s.api.session = remote_api
s.run("focus_visible_pane")
local w = s.watcher
assert(w ~= first and not first.stopped and first.cmd[2] == "do")
assert(w.cmd[2] == "-S" and w.cmd[3] == "other" and w.cmd[4] == "do")
assert(w.cmd[5] == "-s" and w.cmd[6] == s.ctx.session_id)
assert(w.cmd[#w.cmd] == "-" and w.options.stdin == "{}")
assert(remote.blocks[1].label ~= "远端" and s.blocks[1].label ~= "分屏1")

local handlers = {}
local api = {
  args = w.args,
  session = remote_api,
  on = function(name, fn)
    handlers[name] = fn
  end,
  stop = function() end,
}
local script = assert(loadstring(w.cmd[8]))
setfenv(script, setmetatable({ rex = api, print = w.options.stdout }, { __index = _G }))
script()
remote.win.focused_block_id = 2
handlers.session_view_changed()
assert(not s.key("1"))
for _, block in ipairs(remote.blocks) do
  assert(block.label == "远端")
end

s.run("focus_visible_pane")
w.options.stdout("restored")
assert(s.key("3") and remote.win.focused_block_id == 3)
s.api.session = local_api
s.ctx.server = nil
assert(s.key("2") and first.stopped and s.win.focused_block_id == 2)
assert(#s.warnings == 0)
print("监听失败回滚、跨服务器隔离和远程自动还原通过")
