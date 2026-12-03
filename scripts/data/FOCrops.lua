-- FOCrops: the crops (fruit types) of the map, with what FarmOps needs to know about each one:
-- names, icon, growth stages, sowing months (the game's own FruitTypeDesc:getIsPlantableInPeriod) and harvest months.
-- The game has no "harvest window" function: it is worked out from the crop's foliage file (foliageType.growth.seasonal:
-- per month which growth stage moves to which), starting from a sowing in every sowing month. Regrowing crops
-- (grass, alfalfa) also start from their cut state. The results are kept for the session.
--
-- crop = {index, name, title, fillTypeIndex, icon, numGrowthStates, minHarvest, maxHarvest, cutState, witheredState,
--         regrows, literPerSqm, seedUsagePerSqm, isCatchCrop, isGrass, group, color {r,g,b}, sow {[period] = true},
--         harvest {[period] = true} | nil, fruitType, windrowLiterPerSqm, windrowFillTypeIndex}
--
-- Also here: crops the farm leaves out of suggestions (FOShared kind "planSkip", gid = crop name, shared by the farm),
-- cover crops (FruitTypeDesc.isCatchCrop, e.g. oilseed radish: grown between two main crops) and the rotation check
-- with the player's strictness (FOCrops.rotationCheck; FOCrops.rotationScore stays the plain rule).
-- Game fields used: fruitType.isCatchCrop (FruitTypeDesc.lua:180, 266), literPerSqm (:494), seedUsagePerSqm (:531),
--   windrowLiterPerSqm (:572), g_fruitTypeManager:getWindrowFillTypeIndexByFruitTypeIndex (FruitTypeManager.lua:677),
--   :getConverterDataByName (:774, the shape of a converter's data is unverified: read with nil checks).

FOCrops = {}
FOCrops.list = nil
FOCrops.byIdx = {}
FOCrops.byNameMap = {}
FOCrops.windows = {}

-- the game's period names in the foliage files, in calendar order (period 1 = March)
FOCrops.PERIOD_NAMES = {"EARLY_SPRING", "MID_SPRING", "LATE_SPRING", "EARLY_SUMMER", "MID_SUMMER", "LATE_SUMMER",
                         "EARLY_AUTUMN", "MID_AUTUMN", "LATE_AUTUMN", "EARLY_WINTER", "MID_WINTER", "LATE_WINTER"}
local PERIOD_INDEX = {}
for i, name in ipairs(FOCrops.PERIOD_NAMES) do
    PERIOD_INDEX[name] = i
end

-- rotation groups (FarmOps's own advice, not a game rule)
FOCrops.GROUPS = {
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
function FOCrops.getAll()
    if FOCrops.list ~= nil then
        return FOCrops.list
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
                group = FOCrops.GROUPS[string.upper(name)] or "other",
                color = colorOf(fruitType),
                fruitType = fruitType,
            }
            crop.isGrass = crop.group == "grass"
            crop.sow = FOCrops.readSowing(fruitType)
            crop.windrowLiterPerSqm = fruitType.windrowLiterPerSqm
            if manager.getWindrowFillTypeIndexByFruitTypeIndex ~= nil then
                crop.windrowFillTypeIndex = manager:getWindrowFillTypeIndexByFruitTypeIndex(fruitType.index)
            end
            table.insert(list, crop)
            FOCrops.byIdx[crop.index] = crop
            FOCrops.byNameMap[string.upper(name)] = crop
        end
    end
    FarmOps.sortBy(list, function(c) return FarmOps.lower(c.title) end)
    FOCrops.list = list
    return list
end

function FOCrops.byIndex(index)
    if FOCrops.list == nil then
        FOCrops.getAll()
    end
    return index ~= nil and FOCrops.byIdx[index] or nil
end

function FOCrops.byName(name)
    if FOCrops.list == nil then
        FOCrops.getAll()
    end
    return name ~= nil and FOCrops.byNameMap[string.upper(name)] or nil
end

-- crops a player can plan (they can be sown: at least one sowing month and seeds, or grass)
function FOCrops.getPlantable()
    local list = {}
    for _, crop in ipairs(FOCrops.getAll()) do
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

function FOCrops.readSowing(fruitType)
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
function FOCrops.getHarvest(crop)
    if crop == nil then
        return nil
    end
    if crop.harvest == nil and not crop.harvestRead then
        crop.harvestRead = true
        crop.harvest = FOCrops.readHarvest(crop)
    end
    return crop.harvest
end

function FOCrops.readHarvest(crop)
    local fruitType = crop.fruitType
    if fruitType == nil or fruitType.xmlFilename == nil or XMLFile == nil or XMLFile.load == nil then
        return nil
    end
    local xml = XMLFile.load("foCropGrowth", fruitType.xmlFilename)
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
function FOCrops.rangeText(set)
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
        return FarmOps.text("ui_allYear")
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
                table.insert(parts, FarmOps.periodName(a, true))
            else
                table.insert(parts, FarmOps.periodName(a, true) .. " – " .. FarmOps.periodName(b, true))
            end
            p = b
        end
        p = p % 12 + 1
        seen = seen + 1
    end
    return table.concat(parts, ", ")
end

-- months from `period` until the next month in the set (0 = now), or nil
function FOCrops.monthsUntil(set, period)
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
function FOCrops.describeGrowth(crop, state)
    local T = FarmOps.text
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
    local fraction = FarmOps.clamp((state - 1) / (target - 1), 0, 0.99)
    if state > target then
        -- past the harvest stages but not withered (e.g. a stage the game doesn't call withered)
        return "withered", T("growth_withered"), 0
    end
    return "growing", T("growth_stage", state, target), fraction
end

-- liters a crop gives on an area (ha), with the field's yield factor (1 = normal)
function FOCrops.expectedLiters(crop, areaHa, factor)
    if crop == nil then
        return 0
    end
    return (crop.literPerSqm or 0) * (areaHa or 0) * 10000 * (factor or 1)
end

-- liters of seed a crop needs on an area (ha)
function FOCrops.seedLiters(crop, areaHa)
    if crop == nil then
        return 0
    end
    return (crop.seedUsagePerSqm or 0) * (areaHa or 0) * 10000
end

-- best price per liter for a crop's fill type (the market reader when there is one, else the base price)
function FOCrops.bestPrice(crop)
    if crop == nil then
        return 0
    end
    if FOMarket ~= nil and FOMarket.getBestPrice ~= nil then
        local price = FOMarket.getBestPrice(crop.fillTypeIndex)
        if price ~= nil and price > 0 then
            return price
        end
    end
    local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(crop.fillTypeIndex) or nil
    return fillType ~= nil and fillType.pricePerLiter or 0
end

-- rotation advice for growing `next` after `previous` (crop tables, either may be nil)
-- returns score (-2 .. 2) and a text key
function FOCrops.rotationScore(previous, nextCrop)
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

---------------------------------------------------------------------------------------------------------------------
-- Yields (what a harvest brought, compared with the crop's base yield)
---------------------------------------------------------------------------------------------------------------------

-- the base yield of a crop per hectare in liters (the game's literPerSqm x 10 000; 100 % = an average field)
function FOCrops.baseYieldPerHa(crop)
    if crop == nil then
        return 0
    end
    return (crop.literPerSqm or 0) * 10000
end

-- the base liters per ha for a fill type harvested from a crop: the crop itself, its windrow (grass, straw) or a
-- converted fill type (chaff from a forage harvester: factor of the game's FORAGEHARVESTER converter, unverified)
function FOCrops.baseYieldForFill(crop, fillTypeName)
    if crop == nil then
        return 0
    end
    local base = FOCrops.baseYieldPerHa(crop)
    if fillTypeName == nil or fillTypeName == "" or g_fillTypeManager == nil then
        return base
    end
    local fillTypeIndex = g_fillTypeManager.getFillTypeIndexByName ~= nil and g_fillTypeManager:getFillTypeIndexByName(fillTypeName) or nil
    if fillTypeIndex == nil or fillTypeIndex == crop.fillTypeIndex then
        return base
    end
    if crop.windrowFillTypeIndex ~= nil and crop.windrowFillTypeIndex == fillTypeIndex and crop.windrowLiterPerSqm ~= nil then
        return crop.windrowLiterPerSqm * 10000
    end
    if fillTypeName == "DRYGRASS_WINDROW" and crop.windrowLiterPerSqm ~= nil then
        return crop.windrowLiterPerSqm * 10000
    end
    local manager = g_fruitTypeManager
    local converter = manager ~= nil and manager.getConverterDataByName ~= nil and manager:getConverterDataByName("FORAGEHARVESTER") or nil
    local conversion = type(converter) == "table" and converter[crop.index] or nil
    if type(conversion) == "table" and conversion.fillTypeIndex == fillTypeIndex and tonumber(conversion.conversionFactor) ~= nil then
        return base * conversion.conversionFactor
    end
    return base
end

---------------------------------------------------------------------------------------------------------------------
-- Cover crops and crops the farm leaves out
---------------------------------------------------------------------------------------------------------------------

-- the cover crops of the map (crops grown between two main crops: they cover the soil, nobody harvests them)
function FOCrops.getCatchCrops()
    local list = {}
    for _, crop in ipairs(FOCrops.getPlantable()) do
        if crop.isCatchCrop then
            table.insert(list, crop)
        end
    end
    return list
end

FOCrops.SKIP_KIND = "planSkip"
if FOShared ~= nil and FOShared.registerKind ~= nil then
    FOShared.registerKind(FOCrops.SKIP_KIND, {max = 80, validate = function(record, data)
        return type(data.crop) == "string" and string.len(data.crop) <= 60 and data.crop == record.gid
    end})
end

-- true when the farm left this crop out of the suggestions (Crop plan > Settings)
function FOCrops.isSkipped(crop, farmId)
    if crop == nil or FOShared == nil or FOShared.get == nil then
        return false
    end
    return FOShared.get(FOCrops.SKIP_KIND, crop.name, farmId) ~= nil
end

-- leaves a crop out of the suggestions (skip = true) or takes it back; false when refused
function FOCrops.setSkipped(crop, skip)
    if crop == nil or FOShared == nil then
        return false
    end
    if skip then
        return FOShared.put(FOCrops.SKIP_KIND, crop.name, {crop = crop.name, by = FOShared.getOwnName()})
    end
    return FOShared.remove(FOCrops.SKIP_KIND, crop.name)
end

---------------------------------------------------------------------------------------------------------------------
-- Rotation with the player's strictness
---------------------------------------------------------------------------------------------------------------------

FOCrops.STRICTNESS = {"relaxed", "normal", "strict"}

-- the rotation verdict for `nextCrop` after `previous` (a cover crop in between: `previous` is the cover crop and
-- `earlier` the main crop before it). strictness: "relaxed" | "normal" | "strict".
-- Returns {score (-2 .. 2), reason (text key), steps = {{key, args = {...}}, ...}, main (the crop the rule compared)}
function FOCrops.rotationCheck(previous, nextCrop, strictness, earlier)
    local steps = {}
    local function step(key, ...)
        table.insert(steps, {key = key, args = {...}})
    end
    strictness = strictness or "normal"
    local main = previous
    local catch = nil
    if previous ~= nil and previous.isCatchCrop then
        catch = previous
        main = earlier
        step("pln_stepCatch", previous.title, earlier ~= nil and earlier.title or "-")
    end
    if main ~= nil then
        step("pln_stepBefore", main.title, FarmOps.text("pln_group_" .. (main.group or "other")))
    else
        step("pln_stepNoBefore")
    end
    if nextCrop ~= nil then
        step("pln_stepNext", nextCrop.title, FarmOps.text("pln_group_" .. (nextCrop.group or "other")))
    end
    local score, reason = FOCrops.rotationScore(main, nextCrop)
    if main == nil and catch ~= nil then
        score, reason = 1, "rot_afterCatch"
    end
    step("pln_stepRule", FarmOps.text(reason))
    if catch ~= nil and main ~= nil then
        if score < 2 then
            score = score + 1
        end
        step("pln_stepCatchBonus", catch.title)
    end
    if strictness == "strict" and score == -1 then
        score = -2
        step("pln_stepStrict")
    elseif strictness == "relaxed" and score == -2 then
        score = -1
        step("pln_stepRelaxed")
    end
    return {score = score, reason = reason, steps = steps, main = main, catch = catch}
end

-- months between the end of `previous`'s harvest and the first sowing month of `nextCrop` (the gap a cover crop can
-- fill), and the first cover crop that can be sown in that gap. Returns catchCrop, sowPeriod or nil.
function FOCrops.catchCropFor(previous, nextCrop)
    if previous == nil or nextCrop == nil or previous.isCatchCrop or nextCrop.isCatchCrop then
        return nil
    end
    local harvest = FOCrops.getHarvest(previous)
    if harvest == nil then
        return nil
    end
    -- the last harvest month of the main window (the month after which the field is free)
    local last = nil
    for p = 1, 12 do
        if harvest[p] and not harvest[p % 12 + 1] then
            last = p
        end
    end
    if last == nil then
        return nil
    end
    local free = last % 12 + 1
    local untilSow = FOCrops.monthsUntil(nextCrop.sow, free)
    if untilSow == nil or untilSow < 2 then
        return nil
    end
    for _, crop in ipairs(FOCrops.getCatchCrops()) do
        for i = 0, untilSow - 2 do
            local p = (free - 1 + i) % 12 + 1
            if crop.sow[p] then
                return crop, p
            end
        end
    end
    return nil
end

function FOCrops.reset()
    FOCrops.list = nil
    FOCrops.byIdx = {}
    FOCrops.byNameMap = {}
end
