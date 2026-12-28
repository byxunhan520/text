-- text UI 单链接：UI → Library → 功能扩展（兼容 loadstring 不返回值的执行器）
local BASE = "https://raw.githubusercontent.com/byxunhan520/text/main/"
local g = (getgenv and getgenv()) or _G
local Rlin = loadstring(game:HttpGet(BASE .. "rlin_ui.lua"))()
Rlin = Rlin or g.Rlin or _G.Rlin
if type(Rlin) == "table" then
    g.Rlin = Rlin
    if type(_G) == "table" then _G.Rlin = Rlin end
end
local Library = loadstring(game:HttpGet(BASE .. "Library.lua"))()
Library = Library or g.Library
if type(Library) == "table" then g.Library = Library end
loadstring(game:HttpGet(BASE .. "sa_extensions.lua"))()
return Library
