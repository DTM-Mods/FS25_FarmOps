-- FOMarket: the selling points of the map, their prices, the special (great) demands; the "market" alerts.
--
-- Shared interface (docs/DEV_GUIDE.md), all cached:
--   FOMarket.getBestPrice(fillTypeIndex)    best price per liter at any selling point the farm can use, or nil
--   FOMarket.getBestPrices()                {[fillTypeIndex] = pricePerLiter} for every fill type sold somewhere
--   FOMarket.getBestStation(fillTypeIndex)  {name, price, station, key} or nil
-- Readers for the Market and Economy views:
--   getStations()        {{key, name, station, placeable, x, z, prices = {[ft] = perLiter}, count, own}, ...} by name
--   getGoods()           {[ft] = {fillTypeIndex, name, title, icon, offers = {{price, info}} best first, best, bestInfo,
--                         low, lowInfo, count, base}}
--   getBasePrice(ft)     the fill type's base price per liter;  getSeason(ft) the game's price factor per month or nil
--   getDemands()         special demands (running and planned) {{key, fillTypeIndex, title, stationName, info, factor,
--                         running, startsIn, endsIn (game hours from now), duration (h), price}, ...}
--   getStock()           {[ft] = liters} the farm holds (FOStorage.getTotals; empty without it)
--   getHistoryStats(ft)  {min, max, avg, n} of the best prices FOHistory recorded, or nil
--   setTarget(info)      puts the game's map target (the GPS flag) on a selling point, or takes it off again
--
-- Game API used (VS = game source scratchpad/gs/dataS/scripts, file:line; SG = seen in a real savegame file;
-- MOD = used the same way by other mods; UNV = unverified, read with nil checks only):
--   g_currentMission.storageSystem:getUnloadingStations() (values)    VS PlaceableSilo.lua:330, AISystem.lua:1043
--   station.owningPlaceable, .isSellingPoint, .acceptedFillTypes[ft], station:getEffectiveFillTypePrice(ft) (per liter)
--                                                                       VS PlaceableSilo.lua:331-334
--   station:getName()                                                   VS AISystem.lua:1046
--   station.hideFromPricesMenu                                          UNV (XML key, UnloadingStation.registerXMLPaths)
--   placeable.spec_productionPoint / .spec_husbandry (skipped: they feed a building, they don't sell)  MOD (DigitalDTM)
--   placeable:getOwnerFarmId(), :getName(), .rootNode, :getUniqueId()   VS Placeable.lua:1198, 1238 (FOData helpers)
--   placeable.spec_hotspots + placeable:getHotspot(1)                   VS PlaceableHotspots.lua:159
--   g_currentMission:setMapTargetHotspot(hotspot | nil), .currentMapTargetHotspot   VS TourIconsMobile.lua:278, IngameMap.lua:335
--   FarmManager.SPECTATOR_FARM_ID (0 = owned by nobody)                 VS Placeable.lua:1546
--   fillType.pricePerLiter, fillType.economy.factors[period 1..12]      VS FillTypeDesc.lua:114, 126-127
--   g_currentMission.economyManager:getPricePerLiter(ft)                VS Bale.lua:773 (whether it includes the
--                                                                       economic difficulty: UNV)
--   economyManager.greatDemands: entries with fillTypeIndex, demandMultiplier, demandStart = {day, hour},
--     demandDuration (game hours), isRunning, isValid                   SG economy.xml (greatDemand attributes) + API notes
--     (VR in game); start day = environment.currentMonotonicDay (API notes, VR); the station field is UNV:
--     sellStation, sellingStation and station are tried; the end of a running demand is an estimate.

FOMarket = {}
FOMarket.TTL = 5000
FOMarket.ALERT_MIN_VALUE = 2000      -- stock worth less than this does not raise a market alert
FOMarket.PEAK_MIN_DAYS = 5           -- recorded days before "highest price" means anything
FOMarket.PEAK_MIN_SPREAD = 1.03      -- the recorded prices must have moved at least 3 %
FOMarket.MAX_ALERTS = 2              -- per kind

local T = function(key, ...) return FarmOps.text(key, ...) end

local function noOwnerId()
    return FarmManager ~= nil and FarmManager.SPECTATOR_FARM_ID or 0
end

local function ownerOf(placeable)
    if placeable ~= nil and placeable.getOwnerFarmId ~= nil then
        return placeable:getOwnerFarmId()
    end
    return nil
end

-- a selling point the farm can sell to (map stations and the farm's own selling stations; not productions or pens)
local function isUsable(station, farmId)
    if type(station) ~= "table" or station.isSellingPoint ~= true or type(station.acceptedFillTypes) ~= "table"
        or station.getEffectiveFillTypePrice == nil or station.hideFromPricesMenu == true then
        return false
    end
    local placeable = station.owningPlaceable
    if placeable == nil or placeable.spec_productionPoint ~= nil or placeable.spec_husbandry ~= nil then
        return false
    end
    local owner = ownerOf(placeable)
    return owner == nil or owner == noOwnerId() or owner == farmId
end

local function stationName(station, placeable)
    if station.getName ~= nil then
        local name = station:getName()
        if name ~= nil and name ~= "" then
            return tostring(name)
        end
    end
    return FOData.getPlaceableName(placeable)
end

---------------------------------------------------------------------------------------------------------------------
-- Selling points and prices
---------------------------------------------------------------------------------------------------------------------

function FOMarket.getStations()
    return FOData.cached("market.stations", FOMarket.TTL, function()
        local list = {}
        local system = g_currentMission ~= nil and g_currentMission.storageSystem or nil
        if system == nil or system.getUnloadingStations == nil then
            return list
        end
        local farmId = FarmOps.getFarmId()
        local used = {}
        for _, station in pairs(system:getUnloadingStations() or {}) do
            if isUsable(station, farmId) then
                local placeable = station.owningPlaceable
                local key = FOData.getPlaceableKey(placeable)
                if used[key] then
                    local n = 2
                    while used[key .. "_" .. n] do
                        n = n + 1
                    end
                    key = key .. "_" .. n
                end
                used[key] = true
                local info = {key = key, station = station, placeable = placeable, name = stationName(station, placeable),
                              prices = {}, count = 0, own = ownerOf(placeable) == farmId and farmId > 0}
                info.x, info.z = FOData.getPlaceablePosition(placeable)
                for fillTypeIndex, accepted in pairs(station.acceptedFillTypes) do
                    if accepted then
                        local price = station:getEffectiveFillTypePrice(fillTypeIndex)
                        if price ~= nil and price > 0 then
                            info.prices[fillTypeIndex] = price
                            info.count = info.count + 1
                        end
                    end
                end
                if info.count > 0 then
                    table.insert(list, info)
                end
            end
        end
        FarmOps.sortBy(list, function(info) return FarmOps.lower(info.name) end)
        return list
    end)
end

function FOMarket.getStationByKey(key)
    for _, info in ipairs(FOMarket.getStations()) do
        if info.key == key then
            return info
        end
    end
    return nil
end

-- the base price per liter of a fill type (what the game values it at without a selling point)
function FOMarket.getBasePrice(fillTypeIndex)
    if fillTypeIndex == nil then
        return 0
    end
    local economy = g_currentMission ~= nil and g_currentMission.economyManager or nil
    if economy ~= nil and economy.getPricePerLiter ~= nil then
        local price = economy:getPricePerLiter(fillTypeIndex)
        if price ~= nil and price > 0 then
            return price
        end
    end
    local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    return fillType ~= nil and (fillType.pricePerLiter or 0) or 0
end

-- the game's seasonal price factors {[1..12] = factor} (period 1 = March), or nil when the fill type has none
function FOMarket.getSeason(fillTypeIndex)
    local fillType = g_fillTypeManager ~= nil and fillTypeIndex ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    local factors = fillType ~= nil and fillType.economy ~= nil and fillType.economy.factors or nil
    if type(factors) ~= "table" then
        return nil
    end
    local list, varies = {}, false
    for period = 1, 12 do
        local f = tonumber(factors[period])
        if f == nil then
            return nil
        end
        list[period] = f
        if math.abs(f - 1) > 0.001 then
            varies = true
        end
    end
    return varies and list or nil
end

-- every fill type sold somewhere, with its offers
function FOMarket.getGoods()
    return FOData.cached("market.goods", FOMarket.TTL, function()
        local goods = {}
        for _, info in ipairs(FOMarket.getStations()) do
            for fillTypeIndex, price in pairs(info.prices) do
                local good = goods[fillTypeIndex]
                if good == nil then
                    good = {fillTypeIndex = fillTypeIndex, offers = {}}
                    goods[fillTypeIndex] = good
                end
                table.insert(good.offers, {price = price, info = info})
            end
        end
        for fillTypeIndex, good in pairs(goods) do
            FarmOps.sortBy(good.offers, function(o) return o.price end, true)
            good.best, good.bestInfo = good.offers[1].price, good.offers[1].info
            good.low, good.lowInfo = good.offers[#good.offers].price, good.offers[#good.offers].info
            good.count = #good.offers
            good.name = FarmOps.getFillTypeName(fillTypeIndex)
            good.title = FarmOps.getFillTypeTitle(fillTypeIndex)
            good.icon = FarmOps.getFillTypeIcon(fillTypeIndex)
            good.base = FOMarket.getBasePrice(fillTypeIndex)
        end
        return goods
    end)
end

function FOMarket.getBestPrices()
    return FOData.cached("market.best", FOMarket.TTL, function()
        local prices = {}
        for fillTypeIndex, good in pairs(FOMarket.getGoods()) do
            prices[fillTypeIndex] = good.best
        end
        return prices
    end)
end

function FOMarket.getBestPrice(fillTypeIndex)
    if fillTypeIndex == nil then
        return nil
    end
    return FOMarket.getBestPrices()[fillTypeIndex]
end

function FOMarket.getBestStation(fillTypeIndex)
    local good = fillTypeIndex ~= nil and FOMarket.getGoods()[fillTypeIndex] or nil
    if good == nil then
        return nil
    end
    return {name = good.bestInfo.name, price = good.best, station = good.bestInfo.station, key = good.bestInfo.key}
end

-- what the farm holds (the Storage reader), {[ft] = liters}
function FOMarket.getStock()
    if FOStorage == nil or FOStorage.getTotals == nil then
        return {}
    end
    local totals = FOStorage.getTotals()
    return type(totals) == "table" and totals or {}
end

function FOMarket.hasStockReader()
    return FOStorage ~= nil and FOStorage.getTotals ~= nil
end

-- min / max / average of the recorded best prices (FOHistory, once a day on this PC)
function FOMarket.getHistoryStats(fillTypeIndex)
    if FOHistory == nil or FOHistory.getPrices == nil then
        return nil
    end
    local list = FOHistory.getPrices(fillTypeIndex) or {}
    if #list == 0 then
        return nil
    end
    local min, max, sum = math.huge, 0, 0
    for _, p in ipairs(list) do
        local price = p.price or 0
        min = math.min(min, price)
        max = math.max(max, price)
        sum = sum + price
    end
    return {min = min, max = max, avg = sum / #list, n = #list}
end

-- change of the recorded best price over the last days (fraction), or nil
function FOMarket.getTrend(fillTypeIndex, days)
    if FOHistory == nil or FOHistory.getTrend == nil then
        return nil
    end
    return FOHistory.getTrend(fillTypeIndex, days or 6)
end

---------------------------------------------------------------------------------------------------------------------
-- Special demands
---------------------------------------------------------------------------------------------------------------------

local function demandFillType(demand)
    if type(demand.fillTypeIndex) == "number" then
        return demand.fillTypeIndex
    elseif type(demand.fillType) == "number" then
        return demand.fillType
    elseif type(demand.fillTypeName) == "string" and g_fillTypeManager ~= nil then
        return g_fillTypeManager:getFillTypeIndexByName(demand.fillTypeName)
    end
    return nil
end

function FOMarket.getDemands()
    return FOData.cached("market.demands", FOMarket.TTL, function()
        local list = {}
        local economy = g_currentMission ~= nil and g_currentMission.economyManager or nil
        local demands = economy ~= nil and economy.greatDemands or nil
        if type(demands) ~= "table" then
            return list
        end
        local now = FarmOps.now()
        local nowHours = now.monotonicDay * 24 + now.hour + now.minute / 60
        local byStation = {}
        for _, info in ipairs(FOMarket.getStations()) do
            byStation[info.station] = info
        end
        local used = {}
        for index, demand in pairs(demands) do
            local fillTypeIndex = type(demand) == "table" and demand.isValid ~= false and demandFillType(demand) or nil
            local start = fillTypeIndex ~= nil and demand.demandStart or nil
            local day = type(start) == "table" and start.day or (fillTypeIndex ~= nil and demand.demandStartDay or nil)
            if fillTypeIndex ~= nil and day ~= nil then
                local hour = type(start) == "table" and start.hour or demand.demandStartHour or 0
                local duration = tonumber(demand.demandDuration) or 0
                local station = demand.sellStation or demand.sellingStation or demand.station
                local info = station ~= nil and byStation[station] or nil
                local running = demand.isRunning == true
                local startHours = day * 24 + hour
                local endHours = startHours + duration
                if running and endHours < nowHours then
                    -- the game may count the duration down while it runs: then it is what is left
                    endHours = nowHours + duration
                end
                if running or endHours > nowHours then
                    local name = FarmOps.getFillTypeName(fillTypeIndex) or tostring(fillTypeIndex)
                    local key = name .. "_" .. (info ~= nil and info.key or tostring(index))
                    if used[key] then
                        key = key .. "_" .. tostring(index)
                    end
                    used[key] = true
                    local stationTitle = info ~= nil and info.name or nil
                    if stationTitle == nil and type(station) == "table" and station.getName ~= nil then
                        stationTitle = station:getName()
                    end
                    table.insert(list, {
                        key = key,
                        fillTypeIndex = fillTypeIndex,
                        title = FarmOps.getFillTypeTitle(fillTypeIndex),
                        icon = FarmOps.getFillTypeIcon(fillTypeIndex),
                        stationName = stationTitle or "?",
                        info = info,
                        factor = tonumber(demand.demandMultiplier) or 1,
                        running = running,
                        duration = duration,
                        startsIn = startHours - nowHours,
                        endsIn = endHours - nowHours,
                        price = info ~= nil and info.prices[fillTypeIndex] or nil,
                    })
                end
            end
        end
        FarmOps.sortBy(list, function(d) return (d.running and 0 or 100000) + d.startsIn end)
        return list
    end)
end

-- the running demands of one fill type
function FOMarket.getRunningDemands(fillTypeIndex)
    local list = {}
    for _, demand in ipairs(FOMarket.getDemands()) do
        if demand.running and demand.fillTypeIndex == fillTypeIndex then
            table.insert(list, demand)
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- Map target (the game's own GPS flag on the map; nothing in the savegame changes)
---------------------------------------------------------------------------------------------------------------------

local function hotspotOf(info)
    local placeable = info ~= nil and info.placeable or nil
    if placeable == nil or placeable.spec_hotspots == nil or placeable.getHotspot == nil then
        return nil
    end
    return placeable:getHotspot(1)
end

function FOMarket.canSetTarget(info)
    return hotspotOf(info) ~= nil and g_currentMission ~= nil and g_currentMission.setMapTargetHotspot ~= nil
end

function FOMarket.isTarget(info)
    local hotspot = hotspotOf(info)
    return hotspot ~= nil and g_currentMission ~= nil and g_currentMission.currentMapTargetHotspot == hotspot
end

-- returns ok, isSetNow; toggle: takes the target off when it is already this selling point
function FOMarket.setTarget(info, toggle)
    if not FOMarket.canSetTarget(info) then
        return false, false
    end
    if toggle and FOMarket.isTarget(info) then
        g_currentMission:setMapTargetHotspot(nil)
        return true, false
    end
    g_currentMission:setMapTargetHotspot(hotspotOf(info))
    return true, true
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: a special demand runs for a good in stock; a stocked good sells at its best recorded price
---------------------------------------------------------------------------------------------------------------------

FOData.registerAlertSource("market", function()
    local alerts = {}
    if not FarmOps.hasFarm() then
        return alerts
    end
    local stock = FOMarket.getStock()
    local goods = FOMarket.getGoods()
    local found = {}
    for _, demand in ipairs(FOMarket.getDemands()) do
        local liters = tonumber(stock[demand.fillTypeIndex]) or 0
        local good = goods[demand.fillTypeIndex]
        local price = demand.price or (good ~= nil and good.best) or 0
        if demand.running and liters * price >= FOMarket.ALERT_MIN_VALUE then
            table.insert(found, {demand = demand, liters = liters, value = liters * price})
        end
    end
    FarmOps.sortBy(found, function(f) return f.value end, true)
    local inDemand = {}
    for i = 1, math.min(FOMarket.MAX_ALERTS, #found) do
        local f = found[i]
        inDemand[f.demand.fillTypeIndex] = true
        table.insert(alerts, {key = "mkt_demand_" .. f.demand.key, severity = FOData.SEVERITY_WARN, module = "market",
            tab = "demands", rowKey = f.demand.key, icon = "market", title = T("mkt_alertDemand", f.demand.title),
            text = T("mkt_alertDemandText", f.demand.stationName, FarmOps.formatPercent(f.demand.factor - 1),
                FarmOps.formatVolumeShort(f.liters), FarmOps.formatMoney(f.value))})
    end
    local peaks = {}
    for fillTypeIndex, amount in pairs(stock) do
        local liters = tonumber(amount) or 0
        local good = goods[fillTypeIndex]
        -- a good with a special demand alert already: its price is up because of the demand
        if good ~= nil and not inDemand[fillTypeIndex] and liters * good.best >= FOMarket.ALERT_MIN_VALUE then
            local stats = FOMarket.getHistoryStats(fillTypeIndex)
            if stats ~= nil and stats.n >= FOMarket.PEAK_MIN_DAYS and stats.max > stats.min * FOMarket.PEAK_MIN_SPREAD
                and good.best >= stats.max * 0.999 then
                table.insert(peaks, {good = good, liters = liters, value = liters * good.best, days = stats.n})
            end
        end
    end
    FarmOps.sortBy(peaks, function(p) return p.value end, true)
    for i = 1, math.min(FOMarket.MAX_ALERTS, #peaks) do
        local p = peaks[i]
        table.insert(alerts, {key = "mkt_peak_" .. tostring(p.good.name or p.good.fillTypeIndex), severity = FOData.SEVERITY_WARN,
            module = "market", tab = "deals", rowKey = p.good.fillTypeIndex, icon = "up", title = T("mkt_alertPeak", p.good.title),
            text = T("mkt_alertPeakText", FarmOps.formatPrice(p.good.best), p.good.bestInfo.name, p.days,
                FarmOps.formatMoney(p.value))})
    end
    return alerts
end)
