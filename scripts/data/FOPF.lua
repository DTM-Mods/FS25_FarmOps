-- FOPF: soil data from the Precision Farming DLC, when it runs in this savegame (and the player didn't switch it off).
-- Precision Farming is a mod with its own environment: its object is FS25_precisionFarming.g_precisionFarming. Its maps
-- are read directly (getBitVectorMapPoint on soilMap / pHMap / nitrogenMap / coverMap); the meaning of the values comes
-- from its configuration file (pf.configFileName, PrecisionFarming.xml): pH and nitrogen value tables, optimal pH per
-- soil, nitrogen targets per crop and soil. Only read-only getters of Precision Farming are called; the one change is
-- the soil test, which sends Precision Farming's own event after the player confirmed.
--
-- FOPF.readAt(x, z, cropName) -> {soil = index, soilName, ph, phOptimal, nitrogen (kg/ha), nitrogenTarget} or nil
-- FOPF.getMaps()          {soil, ph, nitrogen, cover = {map, first, num, ...}} (only the maps that exist) or nil
-- FOPF.phTable() / nitrogenTable()   {{value, real}, ...} sorted by value (map value -> pH / kg N per ha)
-- FOPF.soilTypes()        {{index, value, name, color = {r, g, b}}, ...}
-- FOPF.yieldBySoil(i)     yield potential (1 = 100 %) of soil type i, or nil;  FOPF.farmlandYield(id) the farmland's
-- FOPF.sampleState(info)  {none, outdated, sampled, lab (shares 0..1), harvestsLeft, points} of a field, or nil
-- FOPF.soilTest(info)     {ok, reason, price, samples, ha, farmlandId}: can the farm order PF's soil sampling service?
-- FOPF.buySoilTest(info)  sends PurchaseSoilMapsEvent for the field's farmland (the caller asks first); true when sent
--
-- Game / Precision Farming API (VS = game source scratchpad/gs/dataS/scripts incl. internalMods/FS25_precisionFarming,
-- file:line; MOD = other mods use it so; INF = inferred; UNV = unverified, read with nil checks only):
--   FS25_precisionFarming (the mod's environment, a global) .g_precisionFarming        MOD (FS25_fieldCalculator PF bridge)
--   pf.soilMap / .pHMap / .nitrogenMap / .coverMap, map.bitVectorMap / .firstChannel / .numChannels
--                                                                     VS CoverMap.lua:20-30, PurchaseSoilMapsEvent.lua:51
--   soil type = the lowest 2 bits of the soil map (band 3) + 1      VS AdditionalFieldBuyInfo.lua:377, 390
--   soilMap.soilTypes[i].name / .color / .colorBlind                VS AdditionalFieldBuyInfo.lua:179-183
--   soilMap:getYieldPotentialBySoilTypeIndex(i), farmland.yieldPotential (0..1.25), farmland.totalFieldArea (ha)
--                                                                     VS AdditionalFieldBuyInfo.lua:398-413
--   coverMap.maxValue; harvests lower the values 2..max by one     VS CoverMap.lua:31, 117
--   cover values 0 = no sample, 1 = outdated, 2..max = sampled, coverMap.sampledValue (8) = taken, at the lab   INF (API notes)
--   soilMap:getPricePerSoilSample()                                  VS SoilSampler.lua:280 (no arguments)
--   soilMap:getNumSoilSamplesPerHa()                                 UNV (name seen at run time by others)
--   PurchaseSoilMapsEvent.new(farmlandId) client -> server; the server runs soilMap:purchaseSoilMaps(farmlandId)
--                                                                     VS PurchaseSoilMapsEvent.lua:22-55
--     who pays and how much happens inside purchaseSoilMaps (not in the game source): UNV. Our price is an estimate:
--     samples (ha x samples per ha) x price per sample x SERVICE_FACTOR. The factor is 1 until the real service price is
--     compared in game (Precision Farming may add a surcharge for its service: check and set it then).
--   getBitVectorMapPoint(map, x, y, firstChannel, numChannels), getBitVectorMapSize(map)
--                                                                     VS AdditionalFieldBuyInfo.lua:366-377 (argument order)
--   map pixel of a world position: (x + size/2) / size * (pixels - 1)   VS AdditionalFieldBuyInfo.lua:370 (the inverse)
--   PrecisionFarming.xml keys pHMap.pHValues.pHValue(i)#value/#realValue, pHMap.valueTransformations..., nitrogenMap
--     .nitrogenValues.nitrogenValue(i)#value/#realValue, nitrogenMap.fruitRequirements...     MOD (FS25_fieldCalculator)

FOPF = {}
FOPF.config = nil      -- false = tried and failed, table = read
FOPF.SERVICE_FACTOR = 1
FOPF.SAMPLE_TTL = 10000
FOPF.sampleCache = {}

function FOPF.get()
    if FarmOps.settings ~= nil and FarmOps.settings.usePrecisionFarming == false then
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

function FOPF.isActive()
    return FOPF.get() ~= nil
end

local function readConfig()
    if FOPF.config ~= nil then
        return FOPF.config or nil
    end
    local pf = FOPF.get()
    local filename = pf ~= nil and rawget(pf, "configFileName") or nil
    if type(filename) ~= "string" or XMLFile == nil or XMLFile.load == nil then
        return nil
    end
    FOPF.config = false
    local xml = XMLFile.load("foPfConfig", filename)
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
    FOPF.config = c
    return c
end

-- the size in pixels of a bit vector map (the maps cover the whole terrain)
local function mapSize(map)
    if map == nil then
        return 1024, 1024
    end
    if map.bitVectorMap ~= nil and getBitVectorMapSize ~= nil then
        local sx, sz = getBitVectorMapSize(map.bitVectorMap)
        if sx ~= nil and sx > 0 then
            return sx, sz or sx
        end
    end
    return map.sizeX or 1024, map.sizeY or map.sizeX or 1024
end

-- the map pixel of a world position
local function pixel(map, x, z)
    local size = g_currentMission ~= nil and g_currentMission.terrainSize or 2048
    local w, h = mapSize(map)
    local sx, sz = w - 1, h - 1
    local px = math.floor((x + size * 0.5) / size * sx + 0.5)
    local pz = math.floor((z + size * 0.5) / size * sz + 0.5)
    return FarmOps.clamp(px, 0, sx), FarmOps.clamp(pz, 0, sz)
end

local function readMap(map, x, z, firstKey, numKey, defaultNum)
    if map == nil or map.bitVectorMap == nil or getBitVectorMapPoint == nil then
        return nil
    end
    local px, pz = pixel(map, x, z)
    return getBitVectorMapPoint(map.bitVectorMap, px, pz, map[firstKey] or 0, map[numKey] or defaultNum)
end

function FOPF.soilName(index)
    local pf = FOPF.get()
    local soilMap = pf ~= nil and pf.soilMap or nil
    local types = soilMap ~= nil and soilMap.soilTypes or nil
    local soil = types ~= nil and types[index] or nil
    if soil == nil then
        return FarmOps.text("pf_soil", index or 0)
    end
    return soil.name or soil.title or FarmOps.text("pf_soil", index)
end

function FOPF.readAt(x, z, cropName)
    local pf = FOPF.get()
    if pf == nil or x == nil then
        return nil
    end
    local config = readConfig()
    local r = {}
    local soilValue = readMap(pf.soilMap, x, z, "typeFirstChannel", "typeNumChannels", 2)
    if soilValue ~= nil then
        r.soil = soilValue + 1
        r.soilName = FOPF.soilName(r.soil)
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
function FOPF.describe(r)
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
            table.insert(parts, string.format("N %d / %d kg", math.floor(r.nitrogen + 0.5), math.floor(r.nitrogenTarget + 0.5)))
        else
            table.insert(parts, string.format("N %d kg", math.floor(r.nitrogen + 0.5)))
        end
    end
    return table.concat(parts, "  ·  ")
end

---------------------------------------------------------------------------------------------------------------------
-- Maps and value tables for the map layers (FOMapLayers draws them)
---------------------------------------------------------------------------------------------------------------------

-- the maps as {map = bitVectorMap, first, num}; nil when Precision Farming doesn't run
function FOPF.getMaps()
    local pf = FOPF.get()
    if pf == nil then
        return nil
    end
    local maps = {}
    local soil = pf.soilMap
    if soil ~= nil and soil.bitVectorMap ~= nil then
        maps.soil = {map = soil.bitVectorMap, first = soil.typeFirstChannel or 0, num = soil.typeNumChannels or 2}
    end
    local ph = pf.pHMap
    if ph ~= nil and ph.bitVectorMap ~= nil then
        maps.ph = {map = ph.bitVectorMap, first = ph.firstChannel or 0, num = ph.numChannels or 5}
    end
    local n = pf.nitrogenMap
    if n ~= nil and n.bitVectorMap ~= nil then
        maps.nitrogen = {map = n.bitVectorMap, first = n.firstChannel or 0, num = n.numChannels or 6}
    end
    local cover = pf.coverMap
    if cover ~= nil and cover.bitVectorMap ~= nil then
        local num = cover.numChannels or 4
        maps.cover = {map = cover.bitVectorMap, first = cover.firstChannel or 0, num = num,
                      max = cover.maxValue or 7, lab = cover.sampledValue or (cover.maxValue or 7) + 1}
    end
    return maps
end

local function sortedTable(t)
    local list = {}
    for value, real in pairs(t or {}) do
        if type(value) == "number" and type(real) == "number" then
            table.insert(list, {value = value, real = real})
        end
    end
    table.sort(list, function(a, b) return a.value < b.value end)
    return list
end

-- map value -> pH, from the configuration
function FOPF.phTable()
    local config = FOPF.get() ~= nil and readConfig() or nil
    return sortedTable(config ~= nil and config.ph or nil)
end

-- map value -> kg nitrogen per ha
function FOPF.nitrogenTable()
    local config = FOPF.get() ~= nil and readConfig() or nil
    return sortedTable(config ~= nil and config.nitrogen or nil)
end

local function colorOf(c)
    if type(c) ~= "table" then
        return nil
    end
    if c.unpack ~= nil then
        local r, g, b = c:unpack()
        return {r, g, b}
    end
    if type(c[1]) == "number" then
        return {c[1], c[2] or c[1], c[3] or c[1]}
    end
    return nil
end

-- the soil types: value on the map = index - 1
function FOPF.soilTypes()
    local pf = FOPF.get()
    local types = pf ~= nil and pf.soilMap ~= nil and pf.soilMap.soilTypes or nil
    local list = {}
    if type(types) ~= "table" then
        return list
    end
    local colorBlind = g_gameSettings ~= nil and g_gameSettings.getValue ~= nil and GameSettings ~= nil
        and GameSettings.SETTING ~= nil and GameSettings.SETTING.USE_COLORBLIND_MODE ~= nil
        and g_gameSettings:getValue(GameSettings.SETTING.USE_COLORBLIND_MODE) == true
    for i, soil in ipairs(types) do
        local color = colorOf(colorBlind and soil.colorBlind or soil.color) or colorOf(soil.color)
        table.insert(list, {index = i, value = i - 1, name = soil.name or soil.title or FarmOps.text("pf_soil", i), color = color})
    end
    return list
end

function FOPF.yieldBySoil(index)
    local pf = FOPF.get()
    local soilMap = pf ~= nil and pf.soilMap or nil
    if soilMap == nil or soilMap.getYieldPotentialBySoilTypeIndex == nil then
        return nil
    end
    return soilMap:getYieldPotentialBySoilTypeIndex(index)
end

function FOPF.farmlandYield(farmlandId)
    if FOPF.get() == nil or farmlandId == nil or g_farmlandManager == nil or g_farmlandManager.getFarmlandById == nil then
        return nil
    end
    local farmland = g_farmlandManager:getFarmlandById(farmlandId)
    if farmland == nil or type(farmland.yieldPotential) ~= "number" then
        return nil
    end
    return farmland.yieldPotential
end

-- the cover (sample) value at a world position, or nil
function FOPF.readCover(x, z)
    local pf = FOPF.get()
    if pf == nil or x == nil then
        return nil
    end
    return readMap(pf.coverMap, x, z, "firstChannel", "numChannels", 4)
end

---------------------------------------------------------------------------------------------------------------------
-- Soil samples of a field
---------------------------------------------------------------------------------------------------------------------

-- the field's outlines (world x, z; a merged field has several), from FOMapLayers
local function fieldPolygons(info)
    if FOMapLayers ~= nil and FOMapLayers.outlinesOf ~= nil then
        return FOMapLayers.outlinesOf(info)
    end
    return {}
end

-- shares of the sample states over a grid of points inside the field
function FOPF.sampleState(info)
    if info == nil or info.id == nil or FOPF.get() == nil then
        return nil
    end
    local cached = FOPF.sampleCache[info.id]
    local t = g_time or 0
    if cached ~= nil and t - cached.time < FOPF.SAMPLE_TTL and t >= cached.time then
        return cached.value
    end
    local maps = FOPF.getMaps()
    local cover = maps ~= nil and maps.cover or nil
    if cover == nil then
        return nil
    end
    local samples = {}
    local polygons = fieldPolygons(info)
    local steps = #polygons > 1 and 8 or 12
    for _, points in ipairs(polygons) do
        if #points >= 3 then
            local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
            for _, p in ipairs(points) do
                x0, x1 = math.min(x0, p[1]), math.max(x1, p[1])
                z0, z1 = math.min(z0, p[2]), math.max(z1, p[2])
            end
            for i = 0, steps do
                for j = 0, steps do
                    local x = x0 + (x1 - x0) * (i + 0.5) / (steps + 1)
                    local z = z0 + (z1 - z0) * (j + 0.5) / (steps + 1)
                    if FOMapLayers.insidePolygon(points, x, z) then
                        table.insert(samples, {x, z})
                    end
                end
            end
        end
    end
    if #samples == 0 and info.x ~= nil then
        samples = {{info.x, info.z}}
    end
    local r = {none = 0, outdated = 0, sampled = 0, lab = 0, harvestsLeft = nil, points = #samples}
    local leftSum, leftCount = 0, 0
    for _, p in ipairs(samples) do
        local v = FOPF.readCover(p[1], p[2]) or 0
        if v == 0 then
            r.none = r.none + 1
        elseif v == 1 then
            r.outdated = r.outdated + 1
        elseif v >= cover.lab then
            r.lab = r.lab + 1
        else
            r.sampled = r.sampled + 1
            leftSum, leftCount = leftSum + (v - 1), leftCount + 1
        end
    end
    local n = math.max(#samples, 1)
    r.none, r.outdated, r.sampled, r.lab = r.none / n, r.outdated / n, r.sampled / n, r.lab / n
    if leftCount > 0 then
        r.harvestsLeft = math.floor(leftSum / leftCount + 0.5)
    end
    FOPF.sampleCache[info.id] = {time = t, value = r}
    return r
end

-- a short text of the sample state: "Sampled 80 %" / "Not sampled" / ...
function FOPF.sampleText(state)
    local T = FarmOps.text
    if state == nil then
        return "-", "faint"
    end
    if state.lab > 0.5 then
        return T("map_samplesLab"), "info"
    elseif state.sampled >= 0.95 then
        if state.harvestsLeft ~= nil then
            return T("map_samplesFresh", state.harvestsLeft), "good"
        end
        return T("map_samplesDone"), "good"
    elseif state.sampled > 0.05 then
        return T("map_samplesPart", FarmOps.formatPercent(state.sampled)), "warn"
    elseif state.outdated > 0.5 then
        return T("map_samplesOld"), "warn"
    end
    return T("map_samplesNone"), "bad"
end

local function soilMapOf()
    local pf = FOPF.get()
    return pf ~= nil and pf.soilMap or nil
end

-- can the farm order the soil sampling service for this field's farmland, and what would it cost (estimate)
function FOPF.soilTest(info)
    local r = {ok = false}
    local soilMap = soilMapOf()
    if soilMap == nil then
        r.reason = "pf"
        return r
    end
    local farmland = info ~= nil and info.field ~= nil and info.field.farmland or nil
    if farmland == nil and info ~= nil and info.farmlandId ~= nil and g_farmlandManager ~= nil and g_farmlandManager.getFarmlandById ~= nil then
        farmland = g_farmlandManager:getFarmlandById(info.farmlandId)
    end
    if farmland == nil or farmland.id == nil then
        r.reason = "farmland"
        return r
    end
    r.farmlandId = farmland.id
    if not info.isOwn then
        r.reason = "notOwn"
        return r
    end
    local env = FS25_precisionFarming
    local event = type(env) == "table" and rawget(env, "PurchaseSoilMapsEvent") or nil
    if event == nil or event.new == nil or g_client == nil then
        r.reason = "event"
        return r
    end
    local ha = type(farmland.totalFieldArea) == "number" and farmland.totalFieldArea > 0 and farmland.totalFieldArea or info.areaHa or 0
    r.ha = ha
    local perSample = soilMap.getPricePerSoilSample ~= nil and soilMap:getPricePerSoilSample() or nil
    local perHa = soilMap.getNumSoilSamplesPerHa ~= nil and soilMap:getNumSoilSamplesPerHa() or nil
    if perSample ~= nil and perHa ~= nil then
        r.samples = math.max(1, math.ceil(ha * perHa))
        r.price = r.samples * perSample * FOPF.SERVICE_FACTOR
    end
    r.ok = true
    return r
end

function FOPF.buySoilTest(info)
    local test = FOPF.soilTest(info)
    if not test.ok then
        return false
    end
    local event = rawget(FS25_precisionFarming, "PurchaseSoilMapsEvent")
    local connection = g_client.getServerConnection ~= nil and g_client:getServerConnection() or nil
    if connection == nil or connection.sendEvent == nil then
        return false
    end
    connection:sendEvent(event.new(test.farmlandId))
    FOPF.sampleCache = {}
    return true
end

function FOPF.reset()
    FOPF.config = nil
    FOPF.sampleCache = {}
end
