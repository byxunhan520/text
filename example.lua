-- 用 Library 控件调用风格创建测试分组
local BASE = "https://raw.githubusercontent.com/byxunhan520/text/main/"
local Library = getgenv().Library
if type(Library) ~= "table" then
    Library = loadstring(game:HttpGet(BASE .. "text.lua"))()
end
local Window = Library:CreateWindow({ Title = "text" })
local Main = Window:AddTab("测试", "user", "Library 控件测试")
local Group = Main:AddLeftGroupbox("演示控件", "boxes")

Group:AddToggle("DemoToggle", {
    Text = "测试开关",
    Default = false,
    Callback = function(v)
        Library:Notify({ Title = "测试开关", Description = tostring(v), Time = 3 })
    end,
})
Group:AddSlider("DemoSlider", {
    Text = "测试数值",
    Default = 50, Min = 0, Max = 100, Rounding = 1,
})
Group:AddButton("测试按钮", function()
    Library:Notify({ Title = "按钮", Description = "点击成功", Time = 3 })
end)
