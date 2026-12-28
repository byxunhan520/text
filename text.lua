-- text UI 单链接：UI → Library 控件层 → 功能扩展
local BASE = "https://raw.githubusercontent.com/byxunhan520/text/main/"
local g = (getgenv and getgenv()) or _G
local Rlin = loadstring(game:HttpGet(BASE .. "rlin_ui.lua"))()
if type(Rlin) == "table" then g.Rlin = Rlin end
g.Library = loadstring(game:HttpGet(BASE .. "Library.lua"))()
loadstring(game:HttpGet(BASE .. "sa_extensions.lua"))()
return g.Library
