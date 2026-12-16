-- FOSettings: this player's own FarmOps settings, in modSettings/FS25_FarmOps/settings.xml.
-- Every player has their own (theme, HUD, notifications, hidden modules); nothing here goes over the network.
-- FOSettings.DEFS is also what the Settings module lists: each entry knows its choices and how to show them.

FOSettings = {}
FOSettings.FILE = "settings.xml"
FOSettings.dirty = false
FOSettings.saveTimer = 0

local T = function(key, ...) return FarmOps.text(key, ...) end

-- choice lists
local HUD_POSITIONS = {"topRight", "topLeft", "centerRight", "centerLeft", "custom"}
local REFRESH = {2, 3, 5, 10}
local SCALES = {0.8, 0.9, 1.0, 1.1, 1.25, 1.4}

-- key, kind (bool | choice), default, choices, group (Settings tab), how a value reads
FOSettings.DEFS = {
    {key = "theme", kind = "choice", default = "violet", choices = FarmOps.THEME_ORDER, group = "look",
     show = function(v) return T("theme_" .. v) end},
    {key = "accent", kind = "choice", default = "theme", choices = FarmOps.ACCENT_ORDER, group = "look",
     show = function(v) return T("accent_" .. v) end},
    {key = "rememberTab", kind = "bool", default = true, group = "look"},
    {key = "refresh", kind = "choice", default = 3, choices = REFRESH, group = "look",
     show = function(v) return T("ui_seconds", v) end},
    {key = "hudEnabled", kind = "bool", default = true, group = "hud"},
    {key = "hudPosition", kind = "choice", default = "topRight", choices = HUD_POSITIONS, group = "hud",
     show = function(v) return T("hudPos_" .. v) end},
    {key = "hudScale", kind = "choice", default = 1.0, choices = SCALES, group = "hud",
     show = function(v) return string.format("%d %%", math.floor(v * 100 + 0.5)) end},
    {key = "hudField", kind = "bool", default = true, group = "hud"},
    {key = "hudMoney", kind = "bool", default = true, group = "hud"},
    {key = "hudAlerts", kind = "bool", default = true, group = "hud"},
    {key = "hudInMenus", kind = "bool", default = false, group = "hud"},
    {key = "notify", kind = "bool", default = true, group = "notify"},
    {key = "notifyFields", kind = "bool", default = true, group = "notify"},
    {key = "notifyAnimals", kind = "bool", default = true, group = "notify"},
    {key = "notifyProduction", kind = "bool", default = true, group = "notify"},
    {key = "notifyStorage", kind = "bool", default = true, group = "notify"},
    {key = "notifyMachines", kind = "bool", default = true, group = "notify"},
    {key = "notifyContracts", kind = "bool", default = true, group = "notify"},
    {key = "notifyMarket", kind = "bool", default = true, group = "notify"},
    {key = "usePrecisionFarming", kind = "bool", default = true, group = "data"},
    {key = "serviceAnywhere", kind = "bool", default = false, group = "data"},
    {key = "debug", kind = "bool", default = false, group = "data"},
}
FOSettings.byKey = {}
for _, def in ipairs(FOSettings.DEFS) do
    FOSettings.byKey[def.key] = def
end

-- a module's own setting (call when its script loads, before the savegame): def like the ones above;
-- group = the module's id puts it on Settings > Modules. Returns the def.
function FOSettings.register(def)
    assert(def.key ~= nil and def.kind ~= nil, "a setting needs key and kind")
    if FOSettings.byKey[def.key] == nil then
        table.insert(FOSettings.DEFS, def)
    end
    FOSettings.byKey[def.key] = def
    local s = FarmOps.settings
    if s ~= nil and s[def.key] == nil then
        s[def.key] = def.default
    end
    return def
end

function FOSettings.defaults()
    local s = {hiddenModules = {}, lastModule = "home", lastTab = {}}
    for _, def in ipairs(FOSettings.DEFS) do
        s[def.key] = def.default
    end
    return s
end

function FOSettings.getPath()
    return FarmOps.getSettingsFolder() .. FOSettings.FILE
end

local function choiceIndex(def, value)
    for i, choice in ipairs(def.choices or {}) do
        if choice == value or (type(choice) == "number" and type(value) == "number" and math.abs(choice - value) < 0.001) then
            return i
        end
    end
    return nil
end

function FOSettings.load()
    local s = FOSettings.defaults()
    local path = FOSettings.getPath()
    local xml = (XMLFile ~= nil and fileExists ~= nil and fileExists(path)) and XMLFile.loadIfExists("foSettings", path) or nil
    if xml ~= nil then
        for _, def in ipairs(FOSettings.DEFS) do
            local key = "farmOps.settings." .. def.key
            if def.kind == "bool" then
                local v = xml:getBool(key)
                if v ~= nil then
                    s[def.key] = v
                end
            else
                local v
                if type(def.default) == "number" then
                    v = xml:getFloat(key)
                else
                    v = xml:getString(key)
                end
                if v ~= nil and choiceIndex(def, v) ~= nil then
                    s[def.key] = def.choices[choiceIndex(def, v)]
                end
            end
        end
        local i = 0
        while true do
            local id = xml:getString(string.format("farmOps.hiddenModules.module(%d)#id", i))
            if id == nil then
                break
            end
            s.hiddenModules[id] = true
            i = i + 1
        end
        s.lastModule = xml:getString("farmOps.last#module") or s.lastModule
        i = 0
        while true do
            local base = string.format("farmOps.last.tab(%d)", i)
            local module = xml:getString(base .. "#module")
            if module == nil then
                break
            end
            s.lastTab[module] = xml:getString(base .. "#tab")
            i = i + 1
        end
        s.hudX, s.hudTop = xml:getFloat("farmOps.hud#x"), xml:getFloat("farmOps.hud#top")
        xml:delete()
    end
    FarmOps.settings = s
    FarmOps.buildPalette()
    -- every setting with its own reaction (language, ...) applies its loaded value
    for _, def in ipairs(FOSettings.DEFS) do
        if def.onChange ~= nil then
            FarmOps.guard("setting " .. def.key, def.onChange, s[def.key])
        end
    end
    return s
end

function FOSettings.save()
    local s = FarmOps.settings
    if s == nil or XMLFile == nil then
        return
    end
    if createFolder ~= nil then
        createFolder(FarmOps.getSettingsFolder())
    end
    local xml = XMLFile.create("foSettings", FOSettings.getPath(), "farmOps")
    if xml == nil then
        return
    end
    xml:setString("farmOps#version", FarmOps.VERSION)
    for _, def in ipairs(FOSettings.DEFS) do
        local key = "farmOps.settings." .. def.key
        local v = s[def.key]
        if v == nil then
            -- not written: reading the file again gives the default (SET-095)
        elseif def.kind == "bool" then
            xml:setBool(key, v == true)
        elseif type(v) == "number" then
            xml:setFloat(key, v)
        elseif v ~= nil then
            xml:setString(key, tostring(v))
        end
    end
    local i = 0
    for id, hidden in pairs(s.hiddenModules or {}) do
        if hidden then
            xml:setString(string.format("farmOps.hiddenModules.module(%d)#id", i), id)
            i = i + 1
        end
    end
    if s.hudX ~= nil and s.hudTop ~= nil then
        xml:setFloat("farmOps.hud#x", s.hudX)
        xml:setFloat("farmOps.hud#top", s.hudTop)
    end
    xml:setString("farmOps.last#module", s.lastModule or "home")
    i = 0
    for module, tab in pairs(s.lastTab or {}) do
        xml:setString(string.format("farmOps.last.tab(%d)#module", i), module)
        xml:setString(string.format("farmOps.last.tab(%d)#tab", i), tab)
        i = i + 1
    end
    xml:save()
    xml:delete()
    FOSettings.dirty = false
end

-- the settings are written a moment after the last change (several clicks, one write)
function FOSettings.markDirty()
    FOSettings.dirty = true
    FOSettings.saveTimer = 1500
end

function FOSettings.update(dt)
    if FOSettings.dirty then
        FOSettings.saveTimer = FOSettings.saveTimer - dt
        if FOSettings.saveTimer <= 0 then
            FOSettings.save()
        end
    end
end

function FOSettings.get(key)
    local s = FarmOps.settings
    if s == nil then
        local def = FOSettings.byKey[key]
        return def ~= nil and def.default or nil
    end
    return s[key]
end

function FOSettings.set(key, value)
    local s = FarmOps.settings or FOSettings.defaults()
    FarmOps.settings = s
    s[key] = value
    if key == "theme" or key == "accent" then
        FarmOps.buildPalette()
    end
    local def = FOSettings.byKey[key]
    if def ~= nil and def.onChange ~= nil and FarmOps.guard ~= nil then
        FarmOps.guard("setting " .. key, def.onChange, value)
    end
    FOSettings.markDirty()
end

-- the next (step 1) or previous (step -1) choice of a setting
function FOSettings.step(key, step)
    local def = FOSettings.byKey[key]
    if def == nil then
        return
    end
    if def.kind == "bool" then
        FOSettings.set(key, not FOSettings.get(key))
        return
    end
    local index = choiceIndex(def, FOSettings.get(key)) or 1
    index = ((index - 1 + (step or 1)) % #def.choices) + 1
    FOSettings.set(key, def.choices[index])
end

function FOSettings.showValue(key)
    local def = FOSettings.byKey[key]
    local v = FOSettings.get(key)
    if def == nil then
        return tostring(v)
    end
    if def.kind == "bool" then
        return v and T("ui_on") or T("ui_off")
    end
    if def.show ~= nil then
        return def.show(v)
    end
    return tostring(v)
end

function FOSettings.setModuleHidden(id, hidden)
    local s = FarmOps.settings or FOSettings.defaults()
    FarmOps.settings = s
    s.hiddenModules = s.hiddenModules or {}
    s.hiddenModules[id] = hidden or nil
    FOSettings.markDirty()
end
