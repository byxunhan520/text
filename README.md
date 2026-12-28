# text UI

## 单链接（UI + 控件 + 功能）
```lua
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/text.lua"))()
```

## 用 Library 风格加控件
```lua
local repo = "https://raw.githubusercontent.com/byxunhan520/text/main/"
local Library = loadstring(game:HttpGet(repo .. "text.lua"))()
local Window = Library:CreateWindow({ Title = "text" })
local Tab = Window:AddTab("主页面")
local Group = Tab:AddLeftGroupbox("功能")
Group:AddToggle("MyToggle", { Text = "开关", Callback = function(v) print(v) end })
Group:AddSlider("MySlider", { Text = "速度", Default = 10, Min = 1, Max = 100 })
Group:AddButton("按钮", function() end)
```

`Library` 只是调用风格适配层，底层仍调用 `rlin_ui.lua` 的 `AddModule` / 设置控件 / `State`。

## 文件
- `text.lua`：单链接入口
- `rlin_ui.lua`：纯 UI
- `Library.lua`：控件调用层
- `sa_extensions.lua`：SA 功能扩展
- `example.lua`：Library 调用示例
