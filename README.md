# rlin UI (SA features)

- `rlin_ui.lua`：纯 UI + 结尾扩展加载器
- `sa_extensions.lua`：SA 功能扩展（分类、移速、高跳、战斗）

## 使用

```lua
getgenv().RlinExtensionURL = "https://raw.githubusercontent.com/你的用户名/仓库/main/sa_extensions.lua"
loadstring(game:HttpGet("https://raw.githubusercontent.com/你的用户名/仓库/main/rlin_ui.lua"))()
```

或者先执行 `rlin_ui.lua`，再执行 `sa_extensions.lua`。
