# text UI

## 一个链接直接用

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/text.lua"))()
```

如果 raw 被墙：

```lua
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/byxunhan520/text@main/text.lua"))()
```

## 文件
- `text.lua`：单链接总入口（加载 UI、SA 扩展、Library 兼容层）
- `rlin_ui.lua`：纯 UI + 控件（外部调用）
- `sa_extensions.lua`：SA 功能扩展（分类、移速、高跳、战斗、自瞄、自动开火、人物透视等）
- `Library.lua`：Obsidian 风格 API 兼容层
- `addons/ThemeManager.lua` / `addons/SaveManager.lua`：兼容占位

## Obsidian 风格调用示例

```lua
local repo = "https://raw.githubusercontent.com/byxunhan520/text/main/"
getgenv().RlinExtensionURL = repo .. "sa_extensions.lua"
local Rlin = loadstring(game:HttpGet(repo .. "rlin_ui.lua"))()
local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()
local Window = Library:CreateWindow({ Title = "text" })
local Tabs = { Main = Window:AddTab("Main", "user") }
local Group = Tabs.Main:AddLeftGroupbox("Attack")
Group:AddToggle("MyToggle", { Text = "Enable", Callback = function(v) print(v) end })
Group:AddSlider("MySlider", { Text = "Speed", Default = 10, Min = 1, Max = 100 })
```
