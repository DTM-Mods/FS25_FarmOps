-- FASCrops: the crops (fruit types) of the map, with what FarmAssist needs to know about each one:
-- names, icon, growth stages, sowing months (the game's own FruitTypeDesc:getIsPlantableInPeriod) and harvest months.
-- The game has no "harvest window" function: it is worked out from the crop's foliage file (foliageType.growth.seasonal:
-- per month which growth stage moves to which), starting from a sowing in every sowing month. Regrowing crops
-- (grass, alfalfa) also start from their cut state. The results are kept for the session.
--
-- crop = {index, name, title, fillTypeIndex, icon, numGrowthStates, minHarvest, maxHarvest, cutState, witheredState,
--         regrows, literPerSqm, seedUsagePerSqm, isCatchCrop, isGrass, group, color {r,g,b}, sow {[period] = true},
--         harvest {[period] = true} | nil, fruitType}

FASCrops = {}
FASCrops.list = nil
FASCrops.byIdx = {}
FASCrops.byNameMap = {}
FASCrops.windows = {}

-- the game's period names in the foliage files, in calendar order (period 1 = March)
FASCrops.PERIOD_NAMES = {"EARLY_SPRING", "MID_SPRING", "LATE_SPRING", "EARLY_SUMMER", "MID_SUMMER", "LATE_SUMMER",
                         "EARLY_AUTUMN", "MID_AUTUMN", "LATE_AUTUMN", "EARLY_WINTER", "MID_WINTER", "LATE_WINTER"}
local PERIOD_INDEX = {}
for i, name in ipairs(FASCrops.PERIOD_NAMES) do
    PERIOD_INDEX[name] = i
end

-- rotation groups (FarmAssist's own advice, not a game rule)
FASCrops.GROUPS = {
    WHEAT = "cereal", BARLEY = "cereal", OAT = "cereal", RYE = "cereal", SORGHUM = "cereal", TRITICALE = "cereal",
    SPELT = "cereal", RICE = "cereal", RICELONGGRAIN = "cereal",
    MAIZE = "maize", SILAGEMAIZE = "maize",
    CANOLA = "oilseed", SUNFLOWER = "oilseed",
    SOYBEAN = "legume", PEA = "legume", GREENBEAN = "legume", CLOVER = "legume", ALFALFA = "legume", BEAN = "legume",
    POTATO = "root", SUGARBEET = "root", CARROT = "root", PARSNIP = "root", REDBEET = "root", ONION = "root",
    GRASS = "grass", MEADOW = "grass", OILSEEDRADISH = "catch",
    COTTON = "special", SUGARCANE = "special", SPINACH = "vegetable", GRAPE = "permanent", OLIVE = "permanent",
    POPLAR = "permanent",
}

local function growthMode()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    return info ~= nil and info.growthMode or 1
end

local function colorOf(fruitType)
    local c = fruitType.defaultMapColor
    if c ~= nil and c.unpack ~= nil then
        local r, g, b = c:unpack()
        return {r, g, b}
    elseif type(c) == "table" and c[1] ~= nil then
        return {c[1], c[2], c[3]}
    end
    return {0.8, 0.7, 0.3}
end

local function stateOf(fruitType, name)
    local map = fruitType.nameToGrowthState
    if map == nil or name == nil then
        return nil
    end
    return map[name] or map[string.upper(name)] or map[string.lower(name)]
end

-- builds the crop list once per session
function FASCrops.getAll()
    if FASCrops.list ~= nil then
        return FASCrops.list
    end
    local list = {}
    local manager = g_fruitTypeManager
    local types = manager ~= nil and manager.getFruitTypes ~= nil and manager:getFruitTypes() or {}
    for _, fruitType in ipairs(types) do
        local fillType = fruitType.fillType
        if fillType ~= nil and fruitType.index ~= nil then
            local name = fruitType.name or fillType.name or "?"
            local crop = {
                index = fruitType.index,
                name = name,
                title = fillType.title or name,
                fillTypeIndex = fillType.index,
                icon = fillType.hudOverlayFilename,
                numGrowthStates = fruitType.numGrowthStates or 0,
                minHarvest = fruitType.minHarvestingGrowthState or 0,
                maxHarvest = fruitType.maxHarvestingGrowthState or 0,
                minPrepare = fruitType.minPreparingGrowthState or -1,
                maxPrepare = fruitType.maxPreparingGrowthState or -1,
                cutState = fruitType.cutState or 0,
                witheredState = fruitType.witheredState,
                regrows = fruitType.regrows == true,
                literPerSqm = fruitType.literPerSqm or 0,
                seedUsagePerSqm = fruitType.seedUsagePerSqm or 0,
                isCatchCrop = fruitType.isCatchCrop == true,
                shownOnMap = fruitType.shownOnMap ~= false,
                group = FASCrops.GROUPS[string.upper(name)] or "other",
                color = colorOf(fruitType),
                fruitType = fruitType,
            }
            crop.isGrass = crop.group == "grass"
            crop.sow = FASCrops.readSowing(fruitType)
            table.insert(list, crop)
            FASCrops.byIdx[crop.index] = crop
            FASCrops.byNameMap[string.upper(name)] = crop
        end
    end
    FarmAssist.sortBy(list, function(c) return FarmAssist.lower(c.title) end)
    FASCrops.list = list
    return list
end

function FASCrops.byIndex(index)
    if FASCrops.list == nil then
        FASCrops.getAll()
    end
    return index ~= nil and FASCrops.byIdx[index] or nil
end

function FASCrops.byName(name)
    if FASCrops.list == nil then
        FASCrops.getAll()
    end
    return name ~= nil and FASCrops.byNameMap[string.upper(name)] or nil
end

-- crops a player can plan (they can be sown: at least one sowing month and seeds, or grass)
function FASCrops.getPlantable()
    local list = {}
    for _, crop in ipairs(FASCrops.getAll()) do
        local any = false
        for p = 1, 12 do
            if crop.sow[p] then
                any = true
            end
        end
        if any and crop.shownOnMap and crop.group ~= "permanent" then
            table.insert(list, crop)
        end
    end
    return list
end

function FASCrops.readSowing(fruitType)
    local sow = {}
    local mode = growthMode()
    for p = 1, 12 do
        if fruitType.getIsPlantableInPeriod ~= nil then
            sow[p] = fruitType:getIsPlantableInPeriod(mode, p) == true
        else
            sow[p] = true
        end
    end
    return sow
end

-- the months a crop can be harvested in (nil when the foliage file doesn't tell)
function FASCrops.getHarvest(crop)
    if crop == nil then
        return nil
    end
    if crop.harvest == nil and not crop.harvestRead then
        crop.harvestRead = true
        crop.harvest = FASCrops.readHarvest(crop)
    end
    return crop.harvest
end

function FASCrops.readHarvest(crop)
    local fruitType = crop.fruitType
    if fruitType == nil or fruitType.xmlFilename == nil or XMLFile == nil or XMLFile.load == nil then
        return nil
    end
    local xml = XMLFile.load("fasCropGrowth", fruitType.xmlFilename)
    if xml == nil then
        return nil
    end
    local updates = {}   -- [period] = {[fromState] = toState}
    local any = false
    for i = 0, 23 do
        local key = string.format("foliageType.growth.seasonal.period(%d)", i)
        local name = xml:getString(key .. "#name")
        if name == nil then
            break
        end
        local period = PERIOD_INDEX[string.upper(name)]
        if period ~= nil then
            updates[period] = updates[period] or {}
            for j = 0, 31 do
                local uk = string.format("%s.update(%d)", key, j)
                local from = xml:getString(uk .. "#startState")
                if from == nil then
                    break
                end
                local a, b = stateOf(fruitType, from), stateOf(fruitType, xml:getString(uk .. "#endState"))
                if a ~= nil and b ~= nil then
                    updates[period][a] = b
                    any = true
                end
            end
        end
    end
    xml:delete()
    if not any then
        return nil
    end
    local minH, maxH = crop.minHarvest, crop.maxHarvest
    local readyState = stateOf(fruitType, "harvestReady")
    if minH <= 0 and readyState == nil then
        return nil
    end
    local harvest = {}
    local function simulate(state, period)
        -- the stage of a month is the one it has during that month; the update runs when the month ends
        for _ = 1, 24 do
            if (minH > 0 and state >= minH and state <= maxH) or (readyState ~= nil and state == readyState) then
                harvest[period] = true
            end
            if crop.witheredState ~= nil and crop.witheredState > 0 and state == crop.witheredState then
                return
            end
            local nextState = updates[period] ~= nil and updates[period][state] or nil
            if nextState ~= nil then
                state = nextState
            end
            period = period % 12 + 1
        end
    end
    local seed = stateOf(fruitType, "invisible") or 1
    for p = 1, 12 do
        if crop.sow[p] then
            simulate(seed, p)
        end
        if crop.regrows and crop.cutState ~= nil and crop.cutState > 0 then
            simulate(crop.cutState, p)
        end
    end
    return harvest
end

-- "Mar – May, Sep" for a set of periods
function FASCrops.rangeText(set)
    if set == nil then
        return "-"
    end
    local n = 0
    for p = 1, 12 do
        if set[p] then
            n = n + 1
        end
    end
    if n == 0 then
        return "-"
    elseif n == 12 then
        return FarmAssist.text("ui_allYear")
    end
    -- start at a month whose previous month is not in the set
    local start = 1
    for p = 1, 12 do
        if set[p] and not set[(p + 10) % 12 + 1] then
            start = p
            break
        end
    end
    local parts = {}
    local p, seen = start, 0
    while seen < 12 do
        if set[p] then
            local a, b = p, p
            while set[b % 12 + 1] and seen < 11 and b % 12 + 1 ~= a do
                b = b % 12 + 1
                seen = seen + 1
            end
            if a == b then
                table.insert(parts, FarmAssist.periodName(a, true))
            else
                table.insert(parts, FarmAssist.periodName(a, true) .. " – " .. FarmAssist.periodName(b, true))
            end
            p = b
        end
        p = p % 12 + 1
        seen = seen + 1
    end
    return table.concat(parts, ", ")
end

-- months from `period` until the next month in the set (0 = now), or nil
function FASCrops.monthsUntil(set, period)
    if set == nil then
        return nil
    end
    for i = 0, 11 do
        if set[(period - 1 + i) % 12 + 1] then
            return i
        end
    end
    return nil
end

-- what a growth stage means: kind, text, fraction (0..1 of the way to harvest)
-- kinds: empty, growing, ready, prepare (haulm topping first), harvested, withered
function FASCrops.describeGrowth(crop, state)
    local T = FarmAssist.text
    if crop == nil or state == nil or state <= 0 then
        return "empty", T("growth_empty"), 0
    end
    if crop.witheredState ~= nil and crop.witheredState > 0 and state == crop.witheredState then
        return "withered", T("growth_withered"), 0
    end
    if crop.cutState ~= nil and crop.cutState > 0 and state == crop.cutState then
        if crop.regrows then
            return "growing", T("growth_regrowing"), 0.05
        end
        return "harvested", T("growth_harvested"), 0
    end
    if crop.minPrepare ~= nil and crop.minPrepare >= 0 and state >= crop.minPrepare and state <= crop.maxPrepare then
        return "prepare", T("growth_prepare"), 1
    end
    if crop.minHarvest > 0 and state >= crop.minHarvest and state <= crop.maxHarvest then
        return "ready", T("growth_ready"), 1
    end
    local target = crop.minHarvest > 0 and crop.minHarvest or crop.numGrowthStates
    if crop.minPrepare ~= nil and crop.minPrepare > 0 then
        target = crop.minPrepare
    end
    if target <= 1 then
        return "growing", T("growth_growing"), 0.5
    end
    local fraction = FarmAssist.clamp((state - 1) / (target - 1), 0, 0.99)
    if state > target then
        -- past the harvest stages but not withered (e.g. a stage the game doesn't call withered)
        return "withered", T("growth_withered"), 0
    end
    return "growing", T("growth_stage", state, target), fraction
end

-- liters a crop gives on an area (ha), with the field's yield factor (1 = normal)
function FASCrops.expectedLiters(crop, areaHa, factor)
    if crop == nil then
        return 0
    end
    return (crop.literPerSqm or 0) * (areaHa or 0) * 10000 * (factor or 1)
end

-- liters of seed a crop needs on an area (ha)
function FASCrops.seedLiters(crop, areaHa)
    if crop == nil then
        return 0
    end
    return (crop.seedUsagePerSqm or 0) * (areaHa or 0) * 10000
end

-- best price per liter for a crop's fill type (the market reader when there is one, else the base price)
function FASCrops.bestPrice(crop)
    if crop == nil then
        return 0
    end
    if FASMarket ~= nil and FASMarket.getBestPrice ~= nil then
        local price = FASMarket.getBestPrice(crop.fillTypeIndex)
        if price ~= nil and price > 0 then
            return price
        end
    end
    local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(crop.fillTypeIndex) or nil
    return fillType ~= nil and fillType.pricePerLiter or 0
end

-- rotation advice for growing `next` after `previous` (crop tables, either may be nil)
-- returns score (-2 .. 2) and a text key
function FASCrops.rotationScore(previous, nextCrop)
    if previous == nil or nextCrop == nil then
        return 0, "rot_unknown"
    end
    if previous.index == nextCrop.index then
        if previous.isGrass or previous.regrows then
            return 0, "rot_permanent"
        end
        return -2, "rot_same"
    end
    local a, b = previous.group, nextCrop.group
    if a == "legume" then
        return 2, "rot_afterLegume"
    elseif a == "catch" then
        return 1, "rot_afterCatch"
    elseif a == "cereal" and b == "cereal" then
        return -1, "rot_cerealCereal"
    elseif a == "root" and b == "root" then
        return -2, "rot_rootRoot"
    elseif a == "maize" and b == "maize" then
        return -1, "rot_maizeMaize"
    elseif (a == "root" or a == "oilseed") and b == "cereal" then
        return 1, "rot_breakCrop"
    elseif a == "grass" then
        return 1, "rot_afterGrass"
    end
    return 0, "rot_neutral"
end

function FASCrops.reset()
    FASCrops.list = nil
    FASCrops.byIdx = {}
    FASCrops.byNameMap = {}
end
