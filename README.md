# text UI

## 单链接（UI + 控件 + 功能）
```lua
local Library = loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/text.lua"))()
```

## 外部测试文件
```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/%E6%B5%8B%E8%AF%95%E6%96%87%E4%BB%B6.lua"))()
```

## 说明
- `text.lua` 兼容 loadstring 不返回值的执行器（会从 getgenv().Rlin 兜底）
- `rlin_ui.lua` 纯 UI
- `Library.lua` Obsidian 风格控件调用层
- `sa_extensions.lua` 功能扩展
- `测试文件.lua` 外部测试（移速/高跳/透视/自瞄/自动开火）
