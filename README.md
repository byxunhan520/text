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
- `text.lua`：单链接总入口（自动加载 UI + SA 功能扩展）
- `rlin_ui.lua`：纯 UI + 控件（外部调用）
- `sa_extensions.lua`：SA 功能扩展（分类、移速、高跳、战斗、自瞄、自动开火、人物透视等）
