# 本地验证

插件、示例和嵌入的 `WATCH_SCRIPT` 使用 Lua 5.1。全局变量 `rex` 由 Rex 提供。
在仓库根目录安装好 Lua 5.1、Luacheck 和 StyLua 2.7.0 后，推送前运行与 CI 相同的检查。

```sh
sh scripts/check.sh
```

如系统区分 Lua 版本，可运行 `LUA=lua5.1 LUAC=luac5.1 sh scripts/check.sh`。
脚本检查语法、静态分析和格式，并逐个运行 `tests/test_*.lua`。涉及按键、标题恢复或监听时，另用隔离的 Rex Server 验证实际行为。
