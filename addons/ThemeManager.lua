-- Lightweight ThemeManager compatibility for text UI.
local ThemeManager = {}
function ThemeManager:SetLibrary(lib) self.Library = lib return self end
function ThemeManager:SetFolder(folder) self.Folder = folder return self end
function ThemeManager:AddThemeOptions(tabs) self.Tabs = tabs return self end
function ThemeManager:SetTheme(name) self.Theme = name return self end
return ThemeManager
