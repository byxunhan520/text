-- Library.lua — Obsidian-style facade over the text pure UI
-- Usage:
-- local Library = loadstring(game:HttpGet(repo .. "Library.lua"))()
-- local Window = Library:CreateWindow({ Title = "text" })
-- local Tabs = { Main = Window:AddTab("Main", "user", "Main features") }
-- local Group = Tabs.Main:AddLeftGroupbox("Attack", "boxes")
-- Group:AddToggle("MyToggle", { Text = "Enable", Default = false, Callback = function(v) end })
-- Group:AddSlider("MySlider", { Text = "Speed", Default = 10, Min = 1, Max = 100, Rounding = 1 })
-- Group:AddButton("Run", function() end)

local G = (getgenv and getgenv()) or _G
local Rlin = G.Rlin or (type(Rlin) == "table" and Rlin) or nil
if type(Rlin) ~= "table" then error("请先加载 rlin_ui.lua") end

local Library = {}
Library.Options = {}
Library.Toggles = {}
Library.Flags = {}
Library.Theme = { Accent = Color3.fromRGB(177, 95, 50) }
Library.ShowToggleFrameInKeybinds = true
Library.ForceCheckbox = false

local moduleSeq = 0
local settingCallbacks = {}
local groupModules = {}

local function sanitize(s)
    s = tostring(s or "group")
    s = s:gsub("[^%w_]", "_")
    if s == "" then s = "group" end
    return s
end

local function registerSettingCallback(moduleId, key, fn)
    settingCallbacks[moduleId .. "\1" .. key] = fn
end

if type(Rlin.State) == "table" and type(Rlin.State.AddListener) == "function" and not Rlin.__libraryListener then
    Rlin.__libraryListener = true
    Rlin.State:AddListener(function(reason, a, b, value)
        if reason == "setting" then
            local cb = settingCallbacks[tostring(a) .. "\1" .. tostring(b)]
            local opt = Library.Options[b]
            if opt then pcall(function() opt.Value = value end) end
            if cb then pcall(cb, value) end
        end
    end)
end

-- ---------------------------------------------------------------------------
-- Loading screen facade (the pure UI boots immediately; these are safe no-ops)
-- ---------------------------------------------------------------------------
function Library:CreateLoading(opts)
    local obj = { Sidebar = { AddLabel = function() end, AddButton = function() end, AddToggle = function() end } }
    function obj:SetMessage() end
    function obj:SetDescription() end
    function obj:SetCurrentStep() end
    function obj:ShowSidebarPage() end
    function obj:Continue() end
    return obj
end

function Library:Notify(opts)
    local title = type(opts) == "table" and tostring(opts.Title or "text") or tostring(opts)
    local desc = type(opts) == "table" and tostring(opts.Description or "") or ""
    pcall(function()
        if type(Rlin.Hud) == "table" and type(Rlin.Hud.Notify) == "function" then
            Rlin.Hud.Notify(title .. (desc ~= "" and (" · " .. desc) or ""), true)
        end
    end)
end

function Library:Unload()
    pcall(function() Rlin.Close() end)
end

-- ---------------------------------------------------------------------------
-- Window / Tab / Groupbox
-- ---------------------------------------------------------------------------
local Window = {}
Window.__index = Window
local Tab = {}
Tab.__index = Tab
local Group = {}
Group.__index = Group

function Library:CreateWindow(opts)
    opts = type(opts) == "table" and opts or {}
    if type(opts.Title) == "string" and opts.Title ~= "" then
        pcall(function() Rlin.Name = opts.Title; if type(Rlin.Rebuild) == "function" then Rlin.Rebuild() end end)
    end
    if type(Rlin.Open) == "function" then pcall(Rlin.Open) end
    local w = setmetatable({ Title = opts.Title or Rlin.Name, Tabs = {} }, Window)
    return w
end

function Window:AddTab(name, icon, desc)
    local label = tostring(name or "Tab")
    local id = string.upper(sanitize(label))
    pcall(function()
        local cats = Rlin.GetCategories and Rlin.GetCategories() or Rlin.Categories or {}
        local found = false
        for i = 1, #cats do if cats[i].id == id then found = true break end end
        if not found and type(Rlin.AddCategory) == "function" then
            Rlin.AddCategory({ id = id, label = label })
        end
    end)
    local t = setmetatable({ Name = label, Id = id, Desc = desc, Window = self, Groups = {} }, Tab)
    self.Tabs[#self.Tabs + 1] = t
    return t
end

function Tab:AddLeftGroupbox(name, icon)
    moduleSeq = moduleSeq + 1
    local label = tostring(name or "Group")
    local modId = "LIB_" .. tostring(self.Id) .. "_" .. sanitize(label) .. "_" .. tostring(moduleSeq)
    local mod = { id = modId, name = label, desc = tostring(self.Desc or ""), category = self.Id,
        defaultOn = true, settings = {} }
    pcall(function() Rlin.AddModule(mod) end)
    groupModules[modId] = mod
    local g = setmetatable({ Name = label, ModuleId = modId, Tab = self, Settings = mod.settings, Module = mod }, Group)
    self.Groups[#self.Groups + 1] = g
    return g
end
Tab.AddRightGroupbox = Tab.AddLeftGroupbox

local function syncModule(g)
    pcall(function() Rlin.AddModule(g.Module) end)
end

function Group:AddToggle(id, opts)
    opts = type(opts) == "table" and opts or {}
    local text = tostring(opts.Text or id)
    local entry = { type = "toggle", key = text, def = opts.Default == true }
    self.Settings[#self.Settings + 1] = entry
    syncModule(self)
    registerSettingCallback(self.ModuleId, text, opts.Callback)
    local obj = {
        Type = "Toggle", Id = id,
        SetValue = function(_, v)
            pcall(function() Rlin.State:SetSetting(self.ModuleId, text, v and true or false) end)
        end,
        GetValue = function()
            local v = nil
            pcall(function() v = Rlin.State:GetSetting(self.ModuleId, text) end)
            if v == nil then v = opts.Default == true end
            return v == true
        end,
    }
    Library.Toggles[id] = obj
    Library.Flags[id] = opts.Default == true
    return obj
end

function Group:AddSlider(id, opts)
    opts = type(opts) == "table" and opts or {}
    local text = tostring(opts.Text or id)
    local def = tonumber(opts.Default) or tonumber(opts.Min) or 0
    local entry = { type = "slider", key = text, min = tonumber(opts.Min) or 0,
        max = tonumber(opts.Max) or 100, step = tonumber(opts.Step) or 1, def = def }
    self.Settings[#self.Settings + 1] = entry
    syncModule(self)
    registerSettingCallback(self.ModuleId, text, opts.Callback)
    local obj = { Type = "Slider", Id = id, Value = def,
        SetValue = function(_, v)
            pcall(function() Rlin.State:SetSetting(self.ModuleId, text, tonumber(v) or def) end)
        end,
        GetValue = function() return obj.Value end,
    }
    Library.Options[id] = obj
    return obj
end

function Group:AddDropdown(id, opts)
    opts = type(opts) == "table" and opts or {}
    local text = tostring(opts.Text or id)
    local options = type(opts.Options) == "table" and opts.Options or { "A", "B" }
    local def = 1
    if opts.Default ~= nil then
        for i = 1, #options do if options[i] == opts.Default then def = i break end end
    end
    local entry = { type = "choice", key = text, options = options, def = def }
    self.Settings[#self.Settings + 1] = entry
    syncModule(self)
    registerSettingCallback(self.ModuleId, text, opts.Callback)
    local obj = { Type = "Dropdown", Id = id, Value = options[def],
        SetValue = function(_, v)
            local idx = 1
            for i = 1, #options do if options[i] == v then idx = i break end end
            pcall(function() Rlin.State:SetSetting(self.ModuleId, text, idx) end)
        end,
        GetValue = function() return obj.Value end,
    }
    Library.Options[id] = obj
    return obj
end

function Group:AddColorPicker(id, opts)
    opts = type(opts) == "table" and opts or {}
    local text = tostring(opts.Text or id)
    local def = tonumber(opts.Default) or 0xFFFFFF
    local entry = { type = "color", key = text, def = def }
    self.Settings[#self.Settings + 1] = entry
    syncModule(self)
    registerSettingCallback(self.ModuleId, text, opts.Callback)
    local obj = { Type = "ColorPicker", Id = id, Value = def,
        SetValue = function(_, v) pcall(function() Rlin.State:SetSetting(self.ModuleId, text, v) end) end,
        GetValue = function() return obj.Value end,
    }
    Library.Options[id] = obj
    return obj
end

function Group:AddInput(id, opts)
    opts = type(opts) == "table" and opts or {}
    local text = tostring(opts.Text or id)
    local entry = { type = "text", key = text, def = tostring(opts.Default or "") }
    self.Settings[#self.Settings + 1] = entry
    syncModule(self)
    registerSettingCallback(self.ModuleId, text, opts.Callback)
    local obj = { Type = "Input", Id = id, Value = opts.Default or "",
        SetValue = function(_, v) pcall(function() Rlin.State:SetSetting(self.ModuleId, text, tostring(v)) end) end,
        GetValue = function() return obj.Value end,
    }
    Library.Options[id] = obj
    return obj
end

function Group:AddButton(text, callback)
    local key = tostring(text or "Button")
    local entry = { type = "toggle", key = key, def = false }
    self.Settings[#self.Settings + 1] = entry
    syncModule(self)
    registerSettingCallback(self.ModuleId, key, function(v)
        if v == true then
            pcall(callback)
            pcall(function() Rlin.State:SetSetting(self.ModuleId, key, false) end)
        end
    end)
    return { Type = "Button", Id = key }
end

function Group:AddLabel(text)
    return { Type = "Label", Text = tostring(text or ""), SetText = function() end }
end

function Group:AddKeyPicker(id, opts)
    opts = type(opts) == "table" and opts or {}
    local obj = { Type = "KeyPicker", Id = id, Value = opts.Default or "None", Callback = opts.Callback }
    Library.Options[id] = obj
    pcall(function()
        local uis = game:GetService("UserInputService")
        uis.InputBegan:Connect(function(input, gp)
            if gp or not input.KeyCode then return end
            local name = input.KeyCode.Name
            if name == obj.Value then pcall(obj.Callback, name) end
        end)
    end)
    return { SetValue = function(_, v) obj.Value = tostring(v) end, GetValue = function() return obj.Value end }
end

-- ---------------------------------------------------------------------------
-- ThemeManager / SaveManager compatible helpers
-- ---------------------------------------------------------------------------
Library.ThemeManager = {
    SetLibrary = function(_, lib) end,
    SetFolder = function(_, folder) end,
    AddThemeOptions = function(_, tabs) end,
    SetTheme = function(_, theme) end,
}
Library.SaveManager = {
    SetLibrary = function(_, lib) end,
    IgnoreThemeSettings = function() end,
    SetIgnoreIndexes = function() end,
    SetFolder = function(_, folder) end,
    SetSubFolder = function(_, folder) end,
    BuildConfigSection = function(_, tabs) end,
    LoadAutoloadConfig = function() end,
    Save = function() pcall(function() Rlin.State:Save() end) end,
    Load = function() pcall(function() Rlin.State:Load() end) end,
}

G.Library = Library
return Library
