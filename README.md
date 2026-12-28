# text UI

## 单链接（推荐）

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/text.lua"))()
```

`text.lua` 会自动加载 UI 和 SA 功能扩展。

如果 raw 被墙，用 jsDelivr：

```lua
loadstring(game:HttpGet("https://cdn.jsdelivr.net/gh/byxunhan520/text@main/text.lua"))()
```

## 文件
- `text.lua`：单链接总入口
- `rlin_ui.lua`：UI + 控件
- `sa_extensions.lua`：SA 功能扩展
