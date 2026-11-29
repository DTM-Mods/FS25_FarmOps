-- FOIntegrations: which other mods, DLCs and which map this savegame runs with, and what FarmOps does with the mods it
-- knows (Settings > Integrations, Multiplayer > Admin). Read-only; FarmOps never changes another mod.
--   FOIntegrations.KNOWN              the mods FarmOps knows: {id, mod (the mod's name = its zip name), dtm (a DTM mod),
--                                      uses (FarmOps reads data from it)}; texts int_<id> (name), int_<id>_does
--   FOIntegrations.isLoaded(modName)  true when that mod is active in this savegame
--   FOIntegrations.getKnown()         KNOWN entries with {active, title, version}
--   FOIntegrations.getMods()          every active mod and DLC: {name, title, version, isDlc, isMap, known}
--   FOIntegrations.counts()           mods, dlcs (numbers; the map counts as a mod when it is one)
--   FOIntegrations.getMap()           {title, modName, mapId}
--
-- Game API (VS = game source scratchpad/gs, MOD = other mods use it this way, SG = seen in a real savegame,
-- UNV = unverified, read with nil checks only):
--   g_modIsLoaded[modName] (table name -> true)          VS StoreManager.lua:106 (API notes), MOD (BuyUsedEquipment
--                                                        ModHelper.lua:618, 40 uses in the reference mods)
--   g_uniqueDlcNamePrefix ("pdlc_")                      VS StoreManager.lua:106 (API notes); fallback "pdlc_" (SG: the
--                                                        savegame lists DLCs as <mod modName="pdlc_...">)
--   g_modManager:getModByName(name) .title / .version / .isDLC   MOD (AutoDrive register.lua:21, ModMux, FilltypeAlert)
--   missionInfo.mapTitle / missionInfo.mapId ("<mod>.<map>")     SG careerSavegame.xml, MOD (Courseplay CpFieldUtil.lua:123)
--   Precision Farming: FOPF.isActive() (the mod's own environment, see scripts/data/FOPF.lua)
-- Confidence: names and the loaded table are certain (savegame + many mods); mod titles come from the mod manager when
-- it answers, else from our own texts.

FOIntegrations = FOIntegrations or {}
FOIntegrations.TTL = 10000

local T = function(key, ...) return FarmOps.text(key, ...) end

-- the mods FarmOps knows (order = the Integrations list); uses = FarmOps reads something from it
FOIntegrations.KNOWN = {
    {id = "pf", mod = "FS25_precisionFarming", uses = true},
    {id = "els", mod = "FS25_EnhancedLoanSystem", uses = true},
    {id = "autodrive", mod = "FS25_AutoDrive"},
    {id = "courseplay", mod = "FS25_Courseplay"},
    {id = "betterContracts", mod = "FS25_BetterContracts"},
    {id = "monthlyExpenses", mod = "FS25_MonthlyExpenseSheet", dtm = true},
    {id = "farmInventory", mod = "FS25_FarmInventory", dtm = true},
    {id = "digitalDtm", mod = "FS25_DigitalDTM", dtm = true},
    {id = "searchables", mod = "FS25_DTMSearchables", dtm = true},
    {id = "palletDepot", mod = "FS25_PalletDepot", dtm = true},
    {id = "playerTrading", mod = "FS25_PlayerTradingPlus", dtm = true},
    {id = "reactiveMarkets", mod = "FS25_ReactiveMarkets"},
    {id = "additionalFieldInfo", mod = "FS25_additionalFieldInfo"},
}

local function dlcPrefix()
    if type(g_uniqueDlcNamePrefix) == "string" and g_uniqueDlcNamePrefix ~= "" then
        return g_uniqueDlcNamePrefix
    end
    return "pdlc_"
end

local function isDlcName(name)
    local prefix = dlcPrefix()
    return type(name) == "string" and string.sub(name, 1, string.len(prefix)) == prefix
end

local function modItem(name)
    if name == nil or g_modManager == nil or g_modManager.getModByName == nil then
        return nil
    end
    local item = g_modManager:getModByName(name)
    return type(item) == "table" and item or nil
end

function FOIntegrations.isLoaded(modName)
    if modName == nil then
        return false
    end
    if modName == "FS25_precisionFarming" and FOPF ~= nil and FOPF.get ~= nil and FOPF.get() ~= nil then
        return true
    end
    return type(g_modIsLoaded) == "table" and g_modIsLoaded[modName] == true
end

-- the map: its title and, for a map mod, the mod's name
function FOIntegrations.getMap()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    local map = {mapId = info ~= nil and info.mapId or nil}
    if type(map.mapId) == "string" then
        map.modName = string.match(map.mapId, "^([^%.]+)%.")
    end
    if info ~= nil and type(info.mapTitle) == "string" and info.mapTitle ~= "" then
        map.title = info.mapTitle
    end
    local item = modItem(map.modName)
    if map.title == nil and item ~= nil and type(item.title) == "string" then
        map.title = item.title
    end
    if map.title == nil then
        map.title = map.mapId ~= nil and tostring(map.mapId) or T("ui_unknown")
    end
    return map
end

-- every active mod and DLC (sorted: DLCs, then mods by title)
function FOIntegrations.getMods()
    return FOData.cached("integrations.mods", FOIntegrations.TTL, function()
        local list = {}
        if type(g_modIsLoaded) ~= "table" then
            return list
        end
        local known = {}
        for _, k in ipairs(FOIntegrations.KNOWN) do
            known[k.mod] = k
        end
        local map = FOIntegrations.getMap()
        for name, loaded in pairs(g_modIsLoaded) do
            if loaded == true and type(name) == "string" then
                local item = modItem(name)
                local title = item ~= nil and type(item.title) == "string" and item.title ~= "" and item.title or name
                table.insert(list, {name = name, title = title, version = item ~= nil and item.version or nil,
                    isDlc = isDlcName(name) or (item ~= nil and item.isDLC == true), isMap = name == map.modName,
                    known = known[name]})
            end
        end
        FarmOps.sortBy(list, function(m) return (m.isDlc and "0" or "1") .. FarmOps.lower(m.title) end)
        return list
    end)
end

function FOIntegrations.counts()
    local mods, dlcs = 0, 0
    for _, m in ipairs(FOIntegrations.getMods()) do
        if m.isDlc then
            dlcs = dlcs + 1
        else
            mods = mods + 1
        end
    end
    return mods, dlcs
end

-- the known mods with what this savegame has of them
function FOIntegrations.getKnown()
    return FOData.cached("integrations.known", FOIntegrations.TTL, function()
        local list = {}
        for i, k in ipairs(FOIntegrations.KNOWN) do
            local entry = {id = k.id, mod = k.mod, dtm = k.dtm == true, uses = k.uses == true, order = i}
            entry.active = FOIntegrations.isLoaded(k.mod)
            local item = entry.active and modItem(k.mod) or nil
            entry.title = item ~= nil and type(item.title) == "string" and item.title ~= "" and item.title or T("int_" .. k.id)
            entry.version = item ~= nil and item.version or nil
            if k.id == "pf" then
                entry.inUse = FOPF ~= nil and FOPF.isActive ~= nil and FOPF.isActive()
            elseif k.id == "els" then
                entry.inUse = entry.active
            end
            table.insert(list, entry)
        end
        return list
    end)
end
