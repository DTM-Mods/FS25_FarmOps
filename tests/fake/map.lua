-- Fake map engine and Precision Farming for the Map module, the HUD and FOPF (loaded after tests/fakegame.lua).
--   - the engine's density map visualization overlays (create / reset / state colours / generate / ready), the farmland
--     bit vector map, the field ground map (FieldDensityMap.GROUND_TYPE), setOverlayColor, delete
--   - Precision Farming (FS25_precisionFarming.g_precisionFarming): soil, pH, nitrogen and cover (sample) maps whose
--     values depend on the position (field 1 sampled and fresh, field 2 samples too old, field 3 never sampled, field 4
--     sampled by half, the rest sampled), its configuration XML, soil types with colours, yield potentials, the price
--     of a soil sample and PurchaseSoilMapsEvent
--   - two buildings with map hotspots (an own farmhouse, a farm supply shop of the map) and the game's map target
-- The HUD's machine part is not run here (the player stands on field 2, on foot); see the area report.

FAKE_MAP = {overlays = {}, stateColors = 0, nextOverlay = 5000}

---------------------------------------------------------------------------------------------------------------------
-- Engine: density map visualization overlays, bit vector maps
---------------------------------------------------------------------------------------------------------------------

if createDensityMapVisualizationOverlay == nil then
    function createDensityMapVisualizationOverlay(name, resX, resY)
        FAKE_MAP.nextOverlay = FAKE_MAP.nextOverlay + 1
        FAKE_MAP.overlays[FAKE_MAP.nextOverlay] = {name = name, resX = resX, resY = resY, states = 0}
        return FAKE_MAP.nextOverlay
    end
    function resetDensityMapVisualizationOverlay(id)
        local o = FAKE_MAP.overlays[id]
        assert(o ~= nil, "reset of an unknown overlay")
        o.states, o.generated = 0, false
    end
    function setDensityMapVisualizationOverlayStateColor(id, mapId, maskMapId, maskBits, first, num, value, r, g, b)
        local o = FAKE_MAP.overlays[id]
        assert(o ~= nil, "state colour on an unknown overlay")
        assert(mapId ~= nil and maskMapId ~= nil and type(maskBits) == "number" and type(first) == "number"
            and type(num) == "number" and type(value) == "number", "bad state colour arguments")
        assert(type(r) == "number" and type(g) == "number" and type(b) == "number", "bad state colour")
        o.states = o.states + 1
        FAKE_MAP.stateColors = FAKE_MAP.stateColors + 1
    end
    function generateDensityMapVisualizationOverlay(id)
        FAKE_MAP.overlays[id].generated = true
    end
    function getIsDensityMapVisualizationOverlayReady(id)
        return FAKE_MAP.overlays[id] ~= nil and FAKE_MAP.overlays[id].generated == true
    end
end
if setOverlayColor == nil then
    function setOverlayColor(id, r, g, b, a) end
end
if delete == nil then
    function delete(id) FAKE_MAP.overlays[id] = nil end
end

-- a bit vector map whose value comes from a function of the pixel
local function newBitMap(size, channels, fn)
    return {size = size, channels = channels, read = fn}
end
local originalPoint = getBitVectorMapPoint
function getBitVectorMapPoint(map, x, y, first, num)
    if type(map) == "table" and map.read ~= nil then
        return map.read(x, y, first, num)
    end
    return originalPoint(map, x, y, first, num)
end
function getBitVectorMapSize(map)
    return map.size or 1024, map.size or 1024
end
function getBitVectorMapNumChannels(map)
    return map.channels or 8
end

-- world position of a pixel of a 1024 map (the fake terrain is 2048 m)
local function world(px, pz)
    return px / 1023 * 2048 - 1024, pz / 1023 * 2048 - 1024
end

-- the field ground map (MapOverlayGenerator masks with it)
FieldDensityMap.GROUND_TYPE = FieldDensityMap.GROUND_TYPE or 0
FAKE_MAP.groundMap = newBitMap(4096, 4, function() return 1 end)
function g_currentMission.fieldGroundSystem:getDensityMapData(kind)
    return FAKE_MAP.groundMap, 0, 4
end

-- the farmland map: value = farmland id (the fake field's farmland around its centre)
FAKE_MAP.farmlandMap = newBitMap(1024, 8, function(px, pz)
    local x, z = world(px, pz)
    return g_farmlandManager:getFarmlandIdAtWorldPosition(x, z)
end)
function g_farmlandManager:getLocalMap() return FAKE_MAP.farmlandMap end
FarmlandManager = FarmlandManager or {}
FarmlandManager.NOT_BUYABLE_FARM_ID = FarmlandManager.NOT_BUYABLE_FARM_ID or 255
FarmlandManager.NO_OWNER_FARM_ID = FarmlandManager.NO_OWNER_FARM_ID or 0

---------------------------------------------------------------------------------------------------------------------
-- Precision Farming
---------------------------------------------------------------------------------------------------------------------

local function farmlandAt(px, pz)
    local x, z = world(px, pz)
    return g_farmlandManager:getFarmlandIdAtWorldPosition(x, z), x, z
end

-- configuration: pH value v = 4.5 + (v - 1) * 0.1, nitrogen value v = (v - 1) * 10 kg
local CONFIG = "pf/precisionFarming.xml"
local config = {}
for v = 1, 31 do
    local key = string.format("precisionFarming.pHMap.pHValues.pHValue(%d)", v - 1)
    config[key .. "#value"] = v
    config[key .. "#realValue"] = 4.5 + (v - 1) * 0.1
    key = string.format("precisionFarming.nitrogenMap.nitrogenValues.nitrogenValue(%d)", v - 1)
    config[key .. "#value"] = v
    config[key .. "#realValue"] = (v - 1) * 10
end
for i, optimal in ipairs({6.5, 6.8, 7.0, 7.2}) do
    local key = string.format("precisionFarming.pHMap.valueTransformations.valueTransformation(%d)", i - 1)
    config[key .. "#soilTypeIndex"] = i
    config[key .. ".optimalValue#value"] = optimal
end
for i, name in ipairs({"WHEAT", "BARLEY", "CANOLA", "MAIZE", "SUGARBEET", "GRASS", "SOYBEAN", "OILSEEDRADISH"}) do
    local key = string.format("precisionFarming.nitrogenMap.fruitRequirements.fruitRequirement(%d)", i - 1)
    config[key .. "#fruitTypeName"] = name
    for soil = 1, 4 do
        config[string.format("%s.soil(%d)#soilTypeIndex", key, soil - 1)] = soil
        config[string.format("%s.soil(%d)#targetLevel", key, soil - 1)] = 14 + soil
    end
end
FAKE_XML[CONFIG] = config

local PH_BY_FARMLAND = {[1] = 22, [2] = 14, [3] = 18, [4] = 25, [5] = 12, [6] = 20, [7] = 19, [8] = 21}
local N_BY_FARMLAND = {[1] = 16, [2] = 6, [3] = 1, [4] = 12, [5] = 18, [6] = 9, [7] = 10, [8] = 3}
local COVER_BY_FARMLAND = {[1] = 7, [2] = 1, [3] = 0, [5] = 4, [6] = 8, [7] = 5, [8] = 0}

local soilTypes = {
    {name = "Loamy sand", color = {0.62, 0.47, 0.25, 1}, colorBlind = {0.7, 0.7, 0.2, 1}},
    {name = "Sandy loam", color = {0.45, 0.32, 0.16, 1}, colorBlind = {0.5, 0.5, 0.3, 1}},
    {name = "Loam", color = {0.3, 0.2, 0.1, 1}, colorBlind = {0.3, 0.4, 0.6, 1}},
    {name = "Silty clay", color = {0.2, 0.15, 0.1, 1}, colorBlind = {0.2, 0.2, 0.6, 1}},
}
local soilMap = {
    typeFirstChannel = 0, typeNumChannels = 2, soilTypes = soilTypes,
    bitVectorMap = newBitMap(1024, 4, function(px, pz)
        local id = farmlandAt(px, pz)
        return id > 0 and (id % 4) or 1
    end),
}
function soilMap:getPricePerSoilSample() return 32 end
function soilMap:getNumSoilSamplesPerHa() return 0.5 end
function soilMap:getYieldPotentialBySoilTypeIndex(i) return ({0.85, 0.97, 1.08, 1.15})[i] end

local function valueMap(byFarmland, default, channels)
    return {firstChannel = 0, numChannels = channels, bitVectorMap = newBitMap(1024, channels, function(px, pz)
        local id = farmlandAt(px, pz)
        return byFarmland[id] or default
    end)}
end

local coverMap = {firstChannel = 0, numChannels = 4, maxValue = 7, sampledValue = 8,
    bitVectorMap = newBitMap(1024, 4, function(px, pz)
        local id, x = farmlandAt(px, pz)
        if id == 4 then
            -- field 4: the west half sampled
            return x < 0 and 6 or 0
        end
        return COVER_BY_FARMLAND[id] or 0
    end)}

local pf = {configFileName = CONFIG, soilMap = soilMap, pHMap = valueMap(PH_BY_FARMLAND, 0, 5),
            nitrogenMap = valueMap(N_BY_FARMLAND, 0, 6), coverMap = coverMap}

FAKE_MAP.purchased = {}
PurchaseSoilMapsEventFake = {new = function(farmlandId)
    assert(type(farmlandId) == "number", "PurchaseSoilMapsEvent needs a farmland id")
    FAKE_MAP.purchased[#FAKE_MAP.purchased + 1] = farmlandId
    return {kind = "PurchaseSoilMapsEvent", farmlandId = farmlandId}
end}
FS25_precisionFarming = {g_precisionFarming = pf, PurchaseSoilMapsEvent = PurchaseSoilMapsEventFake}

-- yield potential of the farmlands (Precision Farming sets it on the server / in single player)
for id, y in pairs({[1] = 1.04, [2] = 0.92, [3] = 1.12, [4] = 0.97, [5] = 1.08, [6] = 0.88, [7] = 1.0, [8] = 1.15}) do
    local farmland = g_farmlandManager:getFarmlandById(id)
    if farmland ~= nil then
        farmland.yieldPotential = y
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Buildings with map hotspots, the game's map target
---------------------------------------------------------------------------------------------------------------------

local function hotspot(x, z, name)
    local h = {x = x, z = z, name = name}
    function h:getWorldPosition() return self.x, self.z end
    return h
end

local function building(uid, name, owner, x, z, spec)
    local p = {uniqueId = uid, name = name, ownerFarmId = owner, rootNode = {x = x, z = z},
               configFileName = "data/placeables/" .. uid .. ".xml", spec_hotspots = {mapHotspots = {hotspot(x + 5, z + 5, name)}}}
    p[spec] = {}
    function p:getName() return self.name end
    function p:getOwnerFarmId() return self.ownerFarmId end
    function p:getUniqueId() return self.uniqueId end
    function p:getHotspot(index) return self.spec_hotspots.mapHotspots[index or 1] end
    table.insert(g_currentMission.placeableSystem.placeables, p)
    return p
end

FAKE_MAP.farmhouse = building("fake_farmhouse", "Farmhouse", 1, -480, 150, "spec_farmhouse")
FAKE_MAP.supply = building("fake_supply", "Farm Supply", 0, 300, 500, "spec_buyingStation")

if g_currentMission.setMapTargetHotspot == nil then
    function g_currentMission:setMapTargetHotspot(h) self.currentMapTargetHotspot = h end
end
