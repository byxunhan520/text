-- 测试文件.lua — 外部脚本：链接加载 text UI + Library，用 Library 格式加功能
local repo = "https://raw.githubusercontent.com/byxunhan520/text/main/"
local G = (getgenv and getgenv()) or _G
local function log(...)
    local args = { ... }
    pcall(function() print("[test]", table.unpack(args)) end)
end
local function fetch(name)
    local ok, src = pcall(function() return game:HttpGet(repo .. name) end)
    if not ok or type(src) ~= "string" or #src < 20 then
        warn("[test] N/A fetch " .. tostring(name) .. " " .. tostring(src))
        return nil
    end
    log("fetched", name, #src)
    return src
end
local function runFile(name)
    local src = fetch(name)
    if not src then return nil end
    local fn, err = loadstring(src, name)
    if not fn then warn("[test] compile fail " .. name .. ": " .. tostring(err)) return nil end
    local ok, res = pcall(fn)
    if not ok then warn("[test] run fail " .. name .. ": " .. tostring(res)) return nil end
    return res
end
log("start")
G.RlinDisableExtension = true
runFile("rlin_ui.lua")
local Rlin = G.Rlin or _G.Rlin
if type(Rlin) ~= "table" then
    warn("[test] UI loaded but Rlin export not found")
    return
end
G.Rlin = Rlin
local Library = runFile("Library.lua")
if type(Library) ~= "table" then warn("[test] Library not loaded") return end
G.Library = Library
log("UI+Library ok; modules=" .. tostring(#Rlin.ModuleDefs))

local Window = Library:CreateWindow({ Title = "text", Footer = "test" })
local Tabs = {
    Move = Window:AddTab("移动", "run", "移速与跳跃"),
    Render = Window:AddTab("渲染", "eye", "人物透视"),
    Combat = Window:AddTab("战斗", "target", "自瞄与自动开火"),
}

local Services = {
    Players = game:GetService("Players"),
    RunService = game:GetService("RunService"),
    Workspace = game:GetService("Workspace"),
}
local LP = Services.Players.LocalPlayer
local State = { speedOn = false, speedMul = 1.15, jumpOn = false, jumpMul = 1.2,
    espOn = false, espMax = 500, aimOn = false, aimFov = 120, aimMax = 500, aimSmooth = 5,
    fireOn = false, fireRange = 30, fireDelay = 0.1 }

-- ===== 移动 =====
local MoveGroup = Tabs.Move:AddLeftGroupbox("移动功能", "run")
MoveGroup:AddToggle("SpeedHack", { Text = "移速加速", Default = false, Callback = function(v) State.speedOn = v end })
MoveGroup:AddSlider("SpeedMult", { Text = "速度倍率", Default = 1.15, Min = 1, Max = 3, Step = 0.05, Callback = function(v) State.speedMul = tonumber(v) or 1.15 end })
MoveGroup:AddToggle("JumpBoost", { Text = "高跳", Default = false, Callback = function(v) State.jumpOn = v end })
MoveGroup:AddSlider("JumpMul", { Text = "跳跃倍率", Default = 1.2, Min = 1, Max = 2.5, Step = 0.05, Callback = function(v) State.jumpMul = tonumber(v) or 1.2 end })

local speedHum, speedBase, speedCur = nil, nil, 0
local function restoreSpeed()
    if speedHum and speedBase then pcall(function() speedHum.WalkSpeed = speedBase end) end
    speedHum, speedBase, speedCur = nil, nil, 0
end
local jumpHum, jumpBase, jumpSerial = nil, nil, 0
local function restoreJump()
    local hum, base = jumpHum, jumpBase
    jumpHum, jumpBase = nil, nil
    jumpSerial = jumpSerial + 1
    local serial = jumpSerial
    if not (hum and base) then return end
    local function apply()
        if serial ~= jumpSerial then return end
        if State.jumpOn then return end
        pcall(function() hum.JumpPower = base end)
    end
    apply()
    for i = 1, 5 do
        if type(task) == "table" and type(task.delay) == "function" then task.delay(i * 0.1, apply) end
    end
end

-- ===== 渲染 =====
local RenderGroup = Tabs.Render:AddLeftGroupbox("渲染功能", "eye")
RenderGroup:AddToggle("ESP", { Text = "人物透视", Default = false, Callback = function(v) State.espOn = v end })
RenderGroup:AddSlider("ESPMax", { Text = "最大距离", Default = 500, Min = 50, Max = 2000, Step = 50, Callback = function(v) State.espMax = tonumber(v) or 500 end })
local espGui, espCache = nil, {}
local function espClear()
    for pl, ent in pairs(espCache) do
        pcall(function() if ent.hl then ent.hl:Destroy() end end)
        pcall(function() if ent.bg then ent.bg:Destroy() end end)
    end
    espCache = {}
    if espGui then pcall(function() espGui:Destroy() end) espGui = nil end
end
local function espStep()
    if not State.espOn then if next(espCache) or espGui then espClear() end return end
    if not espGui or not espGui.Parent then
        espGui = Instance.new("ScreenGui")
        espGui.Name = "test_esp"
        espGui.ResetOnSpawn = false
        espGui.IgnoreGuiInset = true
        pcall(function() espGui.Parent = game:GetService("CoreGui") end)
        if not espGui.Parent then pcall(function() espGui.Parent = LP:WaitForChild("PlayerGui") end) end
    end
    local myRoot = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    if not myRoot then espClear(); return end
    local keep = {}
    for _, pl in ipairs(Services.Players:GetPlayers()) do
        if pl ~= LP and pl.Character then
            local head = pl.Character:FindFirstChild("Head")
            local root = pl.Character:FindFirstChild("HumanoidRootPart")
            local hum = pl.Character:FindFirstChildOfClass("Humanoid")
            if head and root and hum then
                local dist = (root.Position - myRoot.Position).Magnitude
                if dist <= State.espMax then
                    keep[pl] = true
                    local ent = espCache[pl]
                    if not ent or ent.head ~= head then
                        if ent then
                            pcall(function() if ent.hl then ent.hl:Destroy() end end)
                            pcall(function() if ent.bg then ent.bg:Destroy() end end)
                        end
                        local hl = Instance.new("Highlight")
                        hl.Name = "test_esp_hl"
                        hl.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
                        hl.FillColor = Color3.fromRGB(255, 80, 80)
                        hl.OutlineColor = Color3.fromRGB(255, 255, 255)
                        hl.FillTransparency = 0.72
                        hl.Parent = pl.Character
                        local bg = Instance.new("BillboardGui")
                        bg.Name = "test_esp_bg"
                        bg.AlwaysOnTop = true
                        bg.Size = UDim2.fromOffset(150, 38)
                        bg.StudsOffset = Vector3.new(0, 2.2, 0)
                        bg.Parent = head
                        local label = Instance.new("TextLabel")
                        label.BackgroundTransparency = 1
                        label.Size = UDim2.new(1, 0, 1, 0)
                        label.Font = Enum.Font.BuilderSansBold
                        label.TextScaled = true
                        label.TextColor3 = Color3.fromRGB(255, 255, 255)
                        label.TextStrokeTransparency = 0.35
                        label.Parent = bg
                        ent = { head = head, hl = hl, bg = bg, label = label }
                        espCache[pl] = ent
                    end
                    if ent.label then
                        ent.label.Text = string.format("%s  HP %d  %dm", pl.DisplayName or pl.Name,
                            math.floor(hum.Health), math.floor(dist))
                    end
                end
            end
        end
    end
    for pl, ent in pairs(espCache) do
        if not keep[pl] then
            pcall(function() if ent.hl then ent.hl:Destroy() end end)
            pcall(function() if ent.bg then ent.bg:Destroy() end end)
            espCache[pl] = nil
        end
    end
end

-- ===== 战斗 =====
local CombatGroup = Tabs.Combat:AddLeftGroupbox("战斗功能", "target")
CombatGroup:AddToggle("AutoAim", { Text = "自瞄", Default = false, Callback = function(v) State.aimOn = v end })
CombatGroup:AddSlider("AimFov", { Text = "锁定范围", Default = 120, Min = 10, Max = 360, Step = 5, Callback = function(v) State.aimFov = tonumber(v) or 120 end })
CombatGroup:AddSlider("AimMax", { Text = "最大距离", Default = 500, Min = 10, Max = 2000, Step = 10, Callback = function(v) State.aimMax = tonumber(v) or 500 end })
CombatGroup:AddSlider("AimSmooth", { Text = "平滑强度", Default = 5, Min = 1, Max = 20, Step = 1, Callback = function(v) State.aimSmooth = tonumber(v) or 5 end })
CombatGroup:AddToggle("AutoFire", { Text = "自动开火", Default = false, Callback = function(v) State.fireOn = v end })
CombatGroup:AddSlider("FireRange", { Text = "触发范围", Default = 30, Min = 5, Max = 120, Step = 5, Callback = function(v) State.fireRange = tonumber(v) or 30 end })
CombatGroup:AddSlider("FireDelay", { Text = "开火间隔", Default = 0.1, Min = 0.05, Max = 0.5, Step = 0.01, Callback = function(v) State.fireDelay = tonumber(v) or 0.1 end })

local function getCam() return Services.Workspace.CurrentCamera end
local function nearestTarget(maxDist, fov, partName)
    local cam = getCam()
    local myRoot = LP.Character and LP.Character:FindFirstChild("HumanoidRootPart")
    if not cam or not myRoot then return nil, 0 end
    local best, bestD = nil, maxDist or 500
    for _, pl in ipairs(Services.Players:GetPlayers()) do
        if pl ~= LP and pl.Character then
            local hum = pl.Character:FindFirstChildOfClass("Humanoid")
            local root = pl.Character:FindFirstChild("HumanoidRootPart")
            if hum and hum.Health > 0 and root then
                local dist = (root.Position - myRoot.Position).Magnitude
                if dist <= bestD then
                    local part = pl.Character:FindFirstChild(partName or "Head") or root
                    local dir = part.Position - cam.CFrame.Position
                    local ang = math.deg(math.acos(math.clamp(cam.CFrame.LookVector:Dot(dir.Unit), -1, 1)))
                    if ang <= (fov or 120) / 2 then best, bestD = part, dist end
                end
            end
        end
    end
    return best, bestD
end

local lastFire = 0
local function tick(dt)
    -- SpeedHack
    if State.speedOn then
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            if hum ~= speedHum then
                restoreSpeed()
                speedHum, speedBase = hum, hum.WalkSpeed or 16
                speedCur = speedBase
            end
            local target = (speedBase or 16) * State.speedMul
            local k = 1 - math.exp(-(tonumber(dt) or 0.016) / 0.12)
            speedCur = speedCur + (target - speedCur) * k
            pcall(function() hum.WalkSpeed = speedCur end)
        else restoreSpeed() end
    else restoreSpeed() end
    -- JumpBoost
    if State.jumpOn then
        local hum = LP.Character and LP.Character:FindFirstChildOfClass("Humanoid")
        if hum and hum.Health > 0 then
            if hum ~= jumpHum then
                restoreJump()
                jumpHum, jumpBase = hum, hum.JumpPower or 50
            end
            pcall(function() hum.JumpPower = (jumpBase or 50) * State.jumpMul end)
        else restoreJump() end
    else restoreJump() end
    -- Aim
    if State.aimOn then
        local target = nearestTarget(State.aimMax, State.aimFov, "Head")
        local cam = getCam()
        if target and cam then
            local cf = cam.CFrame
            local want = CFrame.new(cf.Position, target.Position)
            cam.CFrame = cf:Lerp(want, math.clamp(0.25 / math.max(1, State.aimSmooth), 0.02, 0.5))
        end
    end
    -- AutoFire
    if State.fireOn then
        local now = os.clock()
        if now - lastFire >= State.fireDelay then
            local target = nearestTarget(800, State.fireRange, "HumanoidRootPart")
            if target then
                local tool = LP.Character and LP.Character:FindFirstChildOfClass("Tool")
                if tool then pcall(function() tool:Activate() end); lastFire = now end
            end
        end
    end
end

Services.RunService.RenderStepped:Connect(function(dt)
    pcall(tick, dt)
    if State.espOn then pcall(espStep) end
end)

Library:Notify({ Title = "text 测试文件", Description = "移动/渲染/战斗功能已加载", Time = 4 })
log("controls created; modules=" .. tostring(#Rlin.ModuleDefs))
