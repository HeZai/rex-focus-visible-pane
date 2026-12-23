-- ~/.config/rex/init.lua 示例配置

-- 最小接入（使用全部默认配置：cmd+e 触发、1~9/0 单键直达、2 分屏秒切）
require("rex-focus-visible-pane").setup()

-- 完整可选项示例（按需取消注释并替换上方调用）：
-- require("rex-focus-visible-pane").setup({
--   key = "cmd+e",              -- 触发切换快捷键
--   swap_key = "",             -- 交换快捷键，例如 "cmd+shift+e"，默认不绑定
--   characters = "1234567890",  -- 每页候选单键字符集（超过 10 个分屏时自动分页，也可扩展为字母）
--   next_page_key = "tab",      -- 下一页快捷键（超过单页字符数时生效，设为 "" 可禁用）
--   prev_page_key = "shift+tab", -- 上一页快捷键（超过单页字符数时生效，设为 "" 可禁用）
--   skip_when_two = true,       -- 仅 2 个可见分屏时直接切换或交换，不显示编号（对齐 kitty）
--   focused_marker = "🟠",      -- 当前焦点分屏标记
--   normal_marker = "🔵",       -- 其他可见分屏标记
--   swap_marker = "🔄",        -- 交换模式分屏标记
--   timeout = 15,               -- 自动退出秒数，设为 0 关闭超时，也可延长到 150
-- })
