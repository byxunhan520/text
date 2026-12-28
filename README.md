# text UI

- `rlin_ui.lua`：纯 UI + 结尾扩展加载器
- `sa_extensions.lua`：SA 功能扩展（分类、移速、高跳、战斗）

## 用法

```lua
getgenv().RlinExtensionURL = "https://raw.githubusercontent.com/byxunhan520/text/main/sa_extensions.lua"
loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/rlin_ui.lua"))()
```

或先执行 `rlin_ui.lua`，再单独执行 `sa_extensions.lua`。
