-- Lightweight SaveManager compatibility for text UI.
local SaveManager = {}
function SaveManager:SetLibrary(lib) self.Library = lib return self end
function SaveManager:IgnoreThemeSettings() return self end
function SaveManager:SetIgnoreIndexes(list) self.Ignore = list return self end
function SaveManager:SetFolder(folder) self.Folder = folder return self end
function SaveManager:SetSubFolder(folder) self.SubFolder = folder return self end
function SaveManager:BuildConfigSection(tabs) self.Tabs = tabs return self end
function SaveManager:LoadAutoloadConfig()
    pcall(function()
        local R = getgenv and getgenv().Rlin
        if R and R.State and type(R.State.Load) == "function" then R.State:Load() end
    end)
    return self
end
return SaveManager
