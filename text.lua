-- text UI 单链接加载器：一个链接 = UI + 控件 + SA 功能
-- 用法：loadstring(game:HttpGet("https://raw.githubusercontent.com/byxunhan520/text/main/text.lua"))()
local BASE = "https://raw.githubusercontent.com/byxunhan520/text/main/"
local g = (getgenv and getgenv()) or _G
g.RlinExtensionURL = BASE .. "sa_extensions.lua"
return loadstring(game:HttpGet(BASE .. "rlin_ui.lua"))()
