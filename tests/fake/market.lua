-- Fake market for the offline tests (loaded after tests/fakegame.lua and tests/fake/economy.lua, before the scripts).
-- Selling points as the game lists them (g_currentMission.storageSystem:getUnloadingStations()): a station with
-- owningPlaceable, isSellingPoint, acceptedFillTypes and getEffectiveFillTypePrice(ft) (price per liter); stations
-- that must NOT count (a farm's own production, another farm's selling point, one hidden from the price list);
-- the economy manager with base prices and special (great) demands; seasonal price factors (cereals, soybeans best
-- now, sugar beet nearly flat: the Sell advisor's cases); recorded best prices (FOHistory: price history, Comparison).

local function ft(name)
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

local function newPlaceable(name, x, z, owner, uniqueId)
    local p = {name = name, rootNode = {x = x, z = z}, ownerFarmId = owner or 0, uniqueId = uniqueId,
               spec_hotspots = {mapHotspots = {{name = name}}}}
    function p:getName() return self.name end
    function p:getOwnerFarmId() return self.ownerFarmId end
    function p:getUniqueId() return self.uniqueId end
    function p:getHotspot(index) return self.spec_hotspots.mapHotspots[index or 1] end
    return p
end

FAKE_STATIONS = {}
local function addStation(name, x, z, prices, options)
    options = options or {}
    local placeable = newPlaceable(name, x, z, options.owner, "fakeStation" .. (#FAKE_STATIONS + 1))
    if options.production then
        placeable.spec_productionPoint = {}
    end
    local station = {owningPlaceable = placeable, isSellingPoint = options.isSellingPoint ~= false, acceptedFillTypes = {},
                     priceList = {}, hideFromPricesMenu = options.hidden == true, stationName = name}
    for fillTypeName, price in pairs(prices) do
        local index = ft(fillTypeName)
        if index ~= nil then
            station.acceptedFillTypes[index] = true
            station.priceList[index] = price
        end
    end
    function station:getName() return self.stationName end
    function station:getEffectiveFillTypePrice(index) return self.priceList[index] or 0 end
    table.insert(FAKE_STATIONS, station)
    return station
end

GRAIN_ELEVATOR = addStation("Grain Elevator", -700, 400, {WHEAT = 0.452, BARLEY = 0.401, CANOLA = 0.836, MAIZE = 0.418,
    SOYBEAN = 0.781, SUGARBEET = 0.118})
HARBOUR = addStation("Harbour", -900, -800, {WHEAT = 0.471, BARLEY = 0.372, CANOLA = 0.889, SOYBEAN = 0.824, MAIZE = 0.391,
    FLOUR = 0.62, SUGAR = 1.05})
addStation("Farmers Market", 200, 700, {MILK = 0.71, EGG = 0.95, WOOL = 1.32, BREAD = 1.6, FLOUR = 0.66})
addStation("Sugar Factory", 900, -600, {SUGARBEET = 0.131, MAIZE = 0.405})
addStation("Biogas Plant", -200, 900, {SILAGE = 0.11, GRASS = 0.09, MANURE = 0.03, LIQUIDMANURE = 0.02, FORAGE = 0.12})
addStation("Sawmill", 1000, 300, {BOARDS = 1.9, WOODCHIPS = 0.07})
-- must be skipped: the farm's own production (not a selling point), another farm's selling point, a hidden one
addStation("Own Bakery", 100, 100, {FLOUR = 9.99, SUGAR = 9.99}, {owner = 1, production = true, isSellingPoint = false})
addStation("Neighbour's Shop", 1200, 1200, {WHEAT = 9.99}, {owner = 2})
addStation("Hidden Dock", 0, 1500, {WHEAT = 9.99}, {hidden = true})

g_currentMission.storageSystem = g_currentMission.storageSystem or {}
local storageSystem = g_currentMission.storageSystem
storageSystem.unloadingStations = storageSystem.unloadingStations or {}
for _, station in ipairs(FAKE_STATIONS) do
    table.insert(storageSystem.unloadingStations, station)
end
if storageSystem.getUnloadingStations == nil then
    function storageSystem:getUnloadingStations() return self.unloadingStations end
end

-- the game's price curve over the year (period 1 = March)
local CEREAL = {1.05, 1.08, 1.0, 0.92, 0.84, 0.85, 0.95, 1.0, 1.06, 1.12, 1.1, 1.03}
for _, name in ipairs({"WHEAT", "BARLEY", "CANOLA", "MAIZE"}) do
    local fillType = g_fillTypeManager:getFillTypeByName(name)
    fillType.economy = {factors = {}, history = {}}
    for period, factor in ipairs(CEREAL) do
        fillType.economy.factors[period] = factor
        fillType.economy.history[period] = factor * fillType.pricePerLiter
    end
    fillType.showOnPriceTable = true
end
-- Sell advisor variety: soybeans pay best right now (August = period 6), sugar beet only a little more in spring
local CURVES = {SOYBEAN = {0.95, 0.97, 1.0, 1.04, 1.08, 1.12, 1.05, 0.98, 0.95, 0.93, 0.92, 0.94},
                SUGARBEET = {1.02, 1.03, 1.01, 1.0, 0.99, 1.0, 0.99, 0.98, 0.99, 1.0, 1.01, 1.02}}
for name, curve in pairs(CURVES) do
    local fillType = g_fillTypeManager:getFillTypeByName(name)
    fillType.economy = {factors = {}, history = {}}
    for period, factor in ipairs(curve) do
        fillType.economy.factors[period] = factor
        fillType.economy.history[period] = factor * fillType.pricePerLiter
    end
end

-- the economy manager: base prices and special demands (day = environment.currentMonotonicDay, 52 at 08:25)
g_currentMission.economyManager = g_currentMission.economyManager or {}
local economy = g_currentMission.economyManager
if economy.getPricePerLiter == nil then
    function economy:getPricePerLiter(index)
        local fillType = g_fillTypeManager:getFillTypeByIndex(index)
        return fillType ~= nil and fillType.pricePerLiter or 0
    end
end
economy.greatDemands = economy.greatDemands or {}
for _, demand in ipairs({
    {sellStation = GRAIN_ELEVATOR, fillTypeIndex = ft("WHEAT"), demandMultiplier = 1.2, demandStart = {day = 52, hour = 5},
     demandDuration = 18, isRunning = true, isValid = true},
    {sellStation = HARBOUR, fillTypeIndex = ft("CANOLA"), demandMultiplier = 1.3, demandStart = {day = 53, hour = 14},
     demandDuration = 12, isRunning = false, isValid = true},
    {sellStation = FAKE_STATIONS[3], fillTypeIndex = ft("MILK"), demandMultiplier = 1.1, demandStart = {day = 55, hour = 9},
     demandDuration = 24, isRunning = false, isValid = true},
    -- over already / not valid: not shown
    {sellStation = HARBOUR, fillTypeIndex = ft("BARLEY"), demandMultiplier = 1.4, demandStart = {day = 50, hour = 2},
     demandDuration = 6, isRunning = false, isValid = true},
    {sellStation = GRAIN_ELEVATOR, fillTypeIndex = ft("MAIZE"), demandMultiplier = 1.2, demandStart = {day = 54, hour = 2},
     demandDuration = 6, isRunning = false, isValid = false},
}) do
    table.insert(economy.greatDemands, demand)
end
-- the running demand pays more at its station
GRAIN_ELEVATOR.priceList[ft("WHEAT")] = 0.452 * 1.2

-- the game's map target (GPS flag)
if g_currentMission.setMapTargetHotspot == nil then
    function g_currentMission:setMapTargetHotspot(hotspot) self.currentMapTargetHotspot = hotspot end
end

-- best prices recorded on the last days (as FOHistory.sampleDay writes them; filled once the mod has loaded)
local oldLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if FOHistory ~= nil and FOHistory.prices ~= nil and next(FOHistory.prices) == nil then
        local env = g_currentMission.environment
        local periodOf = FAKE_PERIOD_OF_DAY or function() return env.currentPeriod end
        local series = {WHEAT = {0.43, 0.012}, BARLEY = {0.39, 0.008}, CANOLA = {0.87, 0.03}, MILK = {0.70, 0.01},
                        SOYBEAN = {0.86, 0.02}, MAIZE = {0.42, 0.015}}
        for name, s in pairs(series) do
            local list = {}
            for d = env.currentMonotonicDay - 18, env.currentMonotonicDay - 1 do
                local wave = math.sin(d * 0.7) * s[2]
                table.insert(list, {day = d, period = periodOf(d), price = s[1] + wave})
            end
            FOHistory.prices[name] = list
        end
    end
    if oldLoadFinished ~= nil then
        return oldLoadFinished(...)
    end
end
