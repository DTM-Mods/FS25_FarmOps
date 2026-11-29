-- FASPF: soil data from the Precision Farming DLC, when it runs in this savegame (and the player didn't switch it off).
-- Precision Farming is a mod with its own environment: its object is FS25_precisionFarming.g_precisionFarming. Its maps
-- are read directly (getBitVectorMapPoint on soilMap / pHMap / nitrogenMap); the meaning of the values comes from its
-- configuration file (pf.configFileName, PrecisionFarming.xml): pH and nitrogen value tables, optimal pH per soil,
-- nitrogen targets per crop and soil. Nothing of Precision Farming is called or changed.
--
-- FASPF.readAt(x, z, cropName) -> {soil = index, soilName, ph, phOptimal, nitrogen (kg/ha), nitrogenTarget} or nil

FASPF = {}
FASPF.config = nil      -- false = tried and failed, table = read

function FASPF.get()
    if FarmAssist.settings ~= nil and FarmAssist.settings.usePrecisionFarming == false then
        return nil
    end
    local env = FS25_precisionFarming
    if type(env) ~= "table" then
        return nil
    end
    local pf = rawget(env, "g_precisionFarming")
    if type(pf) ~= "table" then
        return nil
    end
    return pf
end

function FASPF.isActive()
    return FASPF.get() ~= nil
end

local function readConfig()
    if FASPF.config ~= nil then
        return FASPF.config or nil
    end
    local pf = FASPF.get()
    local filename = pf ~= nil and rawget(pf, "configFileName") or nil
    if type(filename) ~= "string" or XMLFile == nil or XMLFile.load == nil then
        return nil
    end
    FASPF.config = false
    local xml = XMLFile.load("fasPfConfig", filename)
    if xml == nil then
        return nil
    end
    local c = {ph = {}, phOptimal = {}, nitrogen = {}, targets = {}}
    for i = 0, 63 do
        local key = string.format("precisionFarming.pHMap.pHValues.pHValue(%d)", i)
        local value = xml:getInt(key .. "#value")
        if value == nil then
            break
        end
        c.ph[value] = xml:getFloat(key .. "#realValue")
    end
    for i = 0, 15 do
        local key = string.format("precisionFarming.pHMap.valueTransformations.valueTransformation(%d)", i)
        local soil = xml:getInt(key .. "#soilTypeIndex")
        if soil == nil then
            break
        end
        c.phOptimal[soil] = xml:getFloat(key .. ".optimalValue#value")
    end
    for i = 0, 63 do
        local key = string.format("precisionFarming.nitrogenMap.nitrogenValues.nitrogenValue(%d)", i)
        local value = xml:getInt(key .. "#value")
        if value == nil then
            break
        end
        c.nitrogen[value] = xml:getFloat(key .. "#realValue")
    end
    for i = 0, 127 do
        local key = string.format("precisionFarming.nitrogenMap.fruitRequirements.fruitRequirement(%d)", i)
        local name = xml:getString(key .. "#fruitTypeName")
        if name == nil then
            break
        end
        local t = {}
        for j = 0, 15 do
            local sk = string.format("%s.soil(%d)", key, j)
            local soil = xml:getInt(sk .. "#soilTypeIndex")
            if soil == nil then
                break
            end
            t[soil] = xml:getInt(sk .. "#targetLevel")
        end
        c.targets[string.upper(name)] = t
    end
    xml:delete()
    FASPF.config = c
    return c
end

-- the map pixel of a world position (the maps cover the whole terrain)
local function pixel(map, x, z)
    local size = g_currentMission ~= nil and g_currentMission.terrainSize or 2048
    local sx = (map.sizeX or 1024) - 1
    local sz = (map.sizeY or map.sizeX or 1024) - 1
    local px = math.floor((x + size * 0.5) / size * sx + 0.5)
    local pz = math.floor((z + size * 0.5) / size * sz + 0.5)
    return FarmAssist.clamp(px, 0, sx), FarmAssist.clamp(pz, 0, sz)
end

local function readMap(map, x, z, firstKey, numKey, defaultNum)
    if map == nil or map.bitVectorMap == nil or getBitVectorMapPoint == nil then
        return nil
    end
    local px, pz = pixel(map, x, z)
    return getBitVectorMapPoint(map.bitVectorMap, px, pz, map[firstKey] or 0, map[numKey] or defaultNum)
end

function FASPF.soilName(index)
    local pf = FASPF.get()
    local soilMap = pf ~= nil and pf.soilMap or nil
    local types = soilMap ~= nil and soilMap.soilTypes or nil
    local soil = types ~= nil and types[index] or nil
    if soil == nil then
        return FarmAssist.text("pf_soil", index or 0)
    end
    return soil.name or soil.title or FarmAssist.text("pf_soil", index)
end

function FASPF.readAt(x, z, cropName)
    local pf = FASPF.get()
    if pf == nil or x == nil then
        return nil
    end
    local config = readConfig()
    local r = {}
    local soilValue = readMap(pf.soilMap, x, z, "typeFirstChannel", "typeNumChannels", 2)
    if soilValue ~= nil then
        r.soil = soilValue + 1
        r.soilName = FASPF.soilName(r.soil)
    end
    if config ~= nil then
        local ph = readMap(pf.pHMap, x, z, "firstChannel", "numChannels", 5)
        if ph ~= nil and ph > 0 then
            r.ph = config.ph[ph]
            r.phOptimal = r.soil ~= nil and config.phOptimal[r.soil] or nil
        end
        local n = readMap(pf.nitrogenMap, x, z, "firstChannel", "numChannels", 6)
        if n ~= nil and n > 0 then
            r.nitrogen = config.nitrogen[n]
            local targets = cropName ~= nil and config.targets[string.upper(cropName)] or nil
            local level = targets ~= nil and r.soil ~= nil and targets[r.soil] or nil
            if level ~= nil then
                r.nitrogenTarget = config.nitrogen[level]
            end
        end
    end
    if r.soil == nil and r.ph == nil and r.nitrogen == nil then
        return nil
    end
    return r
end

-- "pH 6.4 (6.8) · N 40/120 kg"
function FASPF.describe(r)
    if r == nil then
        return nil
    end
    local parts = {}
    if r.soilName ~= nil then
        table.insert(parts, r.soilName)
    end
    if r.ph ~= nil then
        if r.phOptimal ~= nil then
            table.insert(parts, string.format("pH %.1f / %.1f", r.ph, r.phOptimal))
        else
            table.insert(parts, string.format("pH %.1f", r.ph))
        end
    end
    if r.nitrogen ~= nil then
        if r.nitrogenTarget ~= nil then
            table.insert(parts, string.format("N %d / %d kg", r.nitrogen, r.nitrogenTarget))
        else
            table.insert(parts, string.format("N %d kg", r.nitrogen))
        end
    end
    return table.concat(parts, "  ·  ")
end

function FASPF.reset()
    FASPF.config = nil
end
