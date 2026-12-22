-- ~/.config/rex/init.lua 示例配置

-- 最小接入（使用全部默认配置：cmd+e 触发、1~9/0 单键直达、2 分屏秒切）
require("rex-focus-visible-pane").setup()

-- 完整可选项示例（按需取消注释并替换上方调用）：
-- require("rex-focus-visible-pane").setup({
--   key = "cmd+e",              -- 触发切换快捷键
--   swap_key = "",              -- 可选：触发交换快捷键（如 "cmd+shift+e"，默认不绑定）
--   characters = "1234567890",  -- 候选单键字符集（支持最多 10 个分屏，也可扩展为字母）
--   skip_when_two = true,       -- 仅 2 个可见分屏时直接切换/交换，不显示编号（对齐 kitty）
--   focused_marker = "🟠",      -- 当前焦点分屏标记
--   normal_marker = "🔵",       -- 其他可见分屏标记
--   swap_marker = "🔄",         -- 交换模式分屏标记
--   timeout = 15,               -- 无操作自动退出并还原标题的超时秒数
-- })
