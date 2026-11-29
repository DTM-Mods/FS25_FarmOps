-- FOHarvestLog: what every harvest brought, per field, crop and season (in-game year), kept by the SERVER in its log
-- "harvest" (FOServerLog: saved with the savegame, complete even while no player of the farm was online).
-- Recording (server / single player only):
--   - combines and forage harvesters: Combine.addCutterArea (the game calls it on the combine for every bit a header or
--     pickup cuts; its result is what went into the tank), at the combine's position;
--   - forage wagons: ForageWagon.processForageWagonArea (picked-up windrow liters, at the pickup);
--   - balers: Baler.processBalerArea (picked-up windrow liters, at the pickup).
-- The position gives the farmland (g_farmlandManager:getFarmlandIdAtWorldPosition), the farm is the farmland's owner
-- (contract fields: the land belongs to nobody, nothing is recorded); the field is the owner's own drawn field or game
-- field under the point (FOFieldAreas.ownFieldIdAt), else the field of that farmland. Fields merged into another one
-- keep their own id in the log; the readers count them for the merged field (FOFieldAreas.resolveId). Amounts are added up in memory
-- per farm + field + crop + fill type + year and written as ONE log entry when the pass ends (no more crop for
-- IDLE_MS), when the in-game hour changes during a long pass, and right before the server log is saved.
--   entry = {fieldId, farmlandId, crop (fruit type name, "" for straw), fill (fill type name), liters, ha (harvested
--            area, 0 when unknown: wagons, balers), fieldHa, year, period, hour, src ("combine"|"wagon"|"baler"),
--            byproduct (straw and other windrows that are not the crop itself)}
-- Reading (anywhere, also on a client: FOServerLog fetches the farm's entries in the background):
--   FOHarvestLog.getSeasons(fieldId [, farmId])  newest first: {key, year, crop, cropName, title, liters, ha, perHa,
--                                                 base, ratio, period, entries, byproducts = {[fill] = liters}}
--   FOHarvestLog.getFieldStats([farmId])         {[fieldId] = {seasons, last, avgRatio, avgPerHa, total}}
--   FOHarvestLog.getYearTotal(year [, farmId])   liters of main crops harvested in that year
--
-- Game functions used (stripped game source gs/dataS/scripts/...; how sure):
--   Combine:addCutterArea(area, liters, inputFruitType, outputFillType, strawRatio, farmId, cutterLoad) -> applied
--       vehicles/specializations/Combine.lua:1357-1489, called from Cutter.lua:1088 (server)          verified
--   ForageWagon:processForageWagonArea(workArea) -> realArea, area; workArea.lastPickUpLiters, spec.lastFillType
--       ForageWagon.lua:218-296 (realArea = width x moved distance in m2)                               verified
--   Baler:processBalerArea(workArea, dt) -> pickedUpLiters, pickedUpLiters; spec_baler.fillEffectType (server)
--       Baler.lua:2565-2629                                                                              verified
--   hooking these class functions when the script loads (before the vehicle types are finished): the way
--       FS25_HeaderCheck hooks Combine.addCutterArea                                                     other mod
--   MathUtil.areaToHa(area, g_currentMission:getFruitPixelsToSqm())  Cutter.lua:1100, PF ExtendedSowingMachine:148 verified
--   getWorldTranslation(node), vehicle.rootNode, workArea.start                                       verified
--   vehicle:getLastTouchedFarmlandFarmId()  WorkArea.lua:192 (cutter passes it as farmId)               verified
--   g_farmlandManager:getFarmlandIdAtWorldPosition(x, z), :getFarmlandOwner(id)  (also FOFields)        verified
--   g_fruitTypeManager:getFruitTypeIndexByFillTypeIndex(i)  FruitTypeManager.lua:360                    verified
--   crop.windrowFillTypeIndex (FOCrops: getWindrowFillTypeIndexByFruitTypeIndex, FruitTypeManager.lua:677)  verified
-- Limits: mowing alone records nothing (the grass is counted when a wagon, baler or forage harvester picks it up);
-- wagons and balers don't tell the area, so their yield per ha is liters / field area; hay (dried grass) counts as
-- grass of that field; a field that a contract harvests is not recorded (it is nobody's land).

FOHarvestLog = FOHarvestLog or {}
FOHarvestLog.LOG = "harvest"
FOHarvestLog.IDLE_MS = 20000         -- a pass ended when nothing came in for this long (real ms)
FOHarvestLog.CHECK_MS = 1000
FOHarvestLog.LOW_RATIO = 0.7         -- alert: a harvest below 70 % of the base yield
FOHarvestLog.open = {}               -- [key] = accumulator
FOHarvestLog.timer = 0

if FOServerLog ~= nil and FOServerLog.register ~= nil then
    FOServerLog.register(FOHarvestLog.LOG, {max = 3000})
end

local function isAuthority()
    return not FarmOps.isMultiplayer() or FarmOps.isServer()
end

local function fillName(index)
    if index == nil or g_fillTypeManager == nil then
        return nil
    end
    if g_fillTypeManager.getFillTypeNameByIndex ~= nil then
        return g_fillTypeManager:getFillTypeNameByIndex(index)
    end
    return FarmOps.getFillTypeName(index)
end

local function positionOf(node)
    if node == nil or getWorldTranslation == nil then
        return nil
    end
    local x, _, z = getWorldTranslation(node)
    return x, z
end

-- the crop a picked-up windrow belongs to: the field's own crop when that is what lies there (grass, hay), else the
-- first crop with that fill type or the first grass crop for grass / hay; nil = a by-product (straw)
local function cropOfPickup(fillTypeIndex, info)
    if fillTypeIndex == nil then
        return nil
    end
    local name = fillName(fillTypeIndex)
    local function fits(crop)
        if crop == nil then
            return false
        end
        if crop.fillTypeIndex == fillTypeIndex then
            return true
        end
        return crop.isGrass and (crop.windrowFillTypeIndex == fillTypeIndex or name == "GRASS_WINDROW" or name == "DRYGRASS_WINDROW")
    end
    if info ~= nil and fits(info.crop) then
        return info.crop
    end
    for _, crop in ipairs(FOCrops.getAll()) do
        if fits(crop) then
            return crop
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Recording (server / single player)
---------------------------------------------------------------------------------------------------------------------

-- the field of the land owner's farm at x, z: an own drawn field around the point or the game field under it
-- (FOFieldAreas.ownFieldIdAt works for any farm, also on a dedicated server where FOFields' list is not shaped for a
-- farm), else the field of the farmland. Returns fieldId, its area in ha, its field info (may be nil)
function FOHarvestLog.fieldAt(owner, farmlandId, x, z)
    local A = FOFieldAreas
    local fieldId = nil
    if A ~= nil and A.ownFieldIdAt ~= nil then
        fieldId = A.ownFieldIdAt(owner, x, z)
    end
    local info = fieldId ~= nil and FOFields.byId(fieldId) or nil
    if fieldId == nil then
        info = FOFields.fieldAtFarmland(farmlandId, x, z)
        fieldId = info ~= nil and info.id or nil
    elseif info ~= nil then
        fieldId = info.id
    end
    if fieldId == nil then
        return nil
    end
    local ha = info ~= nil and info.areaHa or nil
    if ha == nil and type(fieldId) == "string" and A ~= nil and A.get ~= nil and A.decodePoints ~= nil and A.polygonArea ~= nil then
        local entry = A.get(A.KIND_FIELD, string.sub(fieldId, 2), owner)
        local points = entry ~= nil and A.decodePoints(entry) or nil
        ha = points ~= nil and A.polygonArea(points) / 10000 or nil
    end
    return fieldId, ha or 0, info
end

-- adds harvested liters at a world position; fruitIndex may be nil (then the fill type tells), areaHa may be 0
function FOHarvestLog.record(x, z, liters, areaHa, fruitIndex, fillTypeIndex, farmId, src)
    if not FarmOps.isLoaded or not isAuthority() or x == nil or liters == nil or liters <= 0 then
        return
    end
    local farmland = g_farmlandManager
    if farmland == nil or farmland.getFarmlandIdAtWorldPosition == nil then
        return
    end
    local farmlandId = farmland:getFarmlandIdAtWorldPosition(x, z)
    if farmlandId == nil or farmlandId == 0 then
        return
    end
    local owner = farmland.getFarmlandOwner ~= nil and farmland:getFarmlandOwner(farmlandId) or nil
    if farmId ~= nil and farmId > 0 and farmId ~= owner then
        -- the land is somebody else's (a contract field, a neighbour's field): not this farm's harvest
        return
    end
    if owner == nil or owner <= 0 then
        return
    end
    local fieldId, fieldHa, info = FOHarvestLog.fieldAt(owner, farmlandId, x, z)
    if fieldId == nil then
        return
    end
    -- what grows right there (the pickup's crop check), read like the HUD reads the point under the player
    local function here()
        local point = FOFields.readGround(x, z, {})
        return point.crop ~= nil and point or info
    end
    local crop = nil
    local byproduct = false
    if fruitIndex ~= nil and fruitIndex ~= 0 then
        crop = FOCrops.byIndex(fruitIndex)
    end
    local manager = g_fruitTypeManager
    if crop == nil and fillTypeIndex ~= nil and manager ~= nil and manager.getFruitTypeIndexByFillTypeIndex ~= nil then
        local fruit = manager:getFruitTypeIndexByFillTypeIndex(fillTypeIndex)
        crop = fruit ~= nil and FOCrops.byIndex(fruit) or nil
    end
    if src ~= "combine" then
        -- wagons and balers: grass / hay is the field's harvest, straw is a by-product of the cereal before
        crop = cropOfPickup(fillTypeIndex, here())
        byproduct = crop == nil
    elseif crop == nil then
        crop = cropOfPickup(fillTypeIndex, here())
        if crop == nil then
            return
        end
    end
    local now = FarmOps.now()
    local cropName = crop ~= nil and crop.name or ""
    local fill = fillName(fillTypeIndex) or (crop ~= nil and fillName(crop.fillTypeIndex)) or ""
    local key = table.concat({owner, tostring(fieldId), cropName, fill, now.year}, "|")
    local acc = FOHarvestLog.open[key]
    if acc == nil then
        acc = {farmId = owner, fieldId = fieldId, farmlandId = farmlandId, crop = cropName, fill = fill, year = now.year,
               period = now.period, hour = now.hour, liters = 0, ha = 0, src = src, byproduct = byproduct,
               fieldHa = fieldHa or 0}
        FOHarvestLog.open[key] = acc
    end
    acc.liters = acc.liters + liters
    acc.ha = acc.ha + (areaHa or 0)
    acc.last = g_time or 0
end

-- writes one accumulator as a log entry
function FOHarvestLog.flush(key)
    local acc = FOHarvestLog.open[key]
    FOHarvestLog.open[key] = nil
    if acc == nil or acc.liters < 1 or FOServerLog == nil or FOServerLog.append == nil then
        return
    end
    FOServerLog.append(FOHarvestLog.LOG, acc.farmId, {
        fieldId = acc.fieldId, farmlandId = acc.farmlandId, crop = acc.crop, fill = acc.fill,
        liters = math.floor(acc.liters + 0.5), ha = FarmOps.round(acc.ha, 4), fieldHa = FarmOps.round(acc.fieldHa, 3),
        year = acc.year, period = acc.period, hour = acc.hour, src = acc.src, byproduct = acc.byproduct == true,
    })
end

function FOHarvestLog.flushAll()
    local keys = {}
    for key in pairs(FOHarvestLog.open) do
        table.insert(keys, key)
    end
    for _, key in ipairs(keys) do
        FOHarvestLog.flush(key)
    end
end

-- every second: write the passes that ended and the ones that ran into a new in-game hour
function FOHarvestLog.update(dt)
    if not FarmOps.isLoaded or not isAuthority() then
        return
    end
    FOHarvestLog.timer = FOHarvestLog.timer - (dt or 0)
    if FOHarvestLog.timer > 0 then
        return
    end
    FOHarvestLog.timer = FOHarvestLog.CHECK_MS
    local now = FarmOps.now()
    local t = g_time or 0
    local due = {}
    for key, acc in pairs(FOHarvestLog.open) do
        if t - (acc.last or 0) > FOHarvestLog.IDLE_MS or acc.hour ~= now.hour or acc.year ~= now.year then
            table.insert(due, key)
        end
    end
    for _, key in ipairs(due) do
        FOHarvestLog.flush(key)
    end
end

-- the game's harvest paths --------------------------------------------------------------------------------------

local function guarded(name, fn, ...)
    if FarmOps.guard ~= nil then
        FarmOps.guard(name, fn, ...)
    else
        fn(...)
    end
end

local function onCutterArea(combine, applied, area, liters, inputFruitType, outputFillType, farmId)
    if combine == nil or combine.isServer == false then
        return
    end
    local amount = tonumber(applied)
    if amount == nil or amount <= 0 then
        return
    end
    local ha = 0
    local mission = g_currentMission
    if area ~= nil and area > 0 and MathUtil ~= nil and MathUtil.areaToHa ~= nil and mission ~= nil
        and mission.getFruitPixelsToSqm ~= nil then
        ha = MathUtil.areaToHa(area, mission:getFruitPixelsToSqm()) or 0
    end
    local x, z = positionOf(combine.rootNode)
    FOHarvestLog.record(x, z, amount, ha, inputFruitType, outputFillType, farmId, "combine")
end

local function onForageWagonArea(wagon, workArea, realArea)
    if wagon == nil or wagon.isServer == false or workArea == nil then
        return
    end
    local liters = tonumber(workArea.lastPickUpLiters)
    local spec = wagon.spec_forageWagon
    if liters == nil or liters <= 0 or spec == nil then
        return
    end
    local fillType = spec.lastFillType
    if (fillType == nil or (FillType ~= nil and fillType == FillType.UNKNOWN)) and spec.workAreaParameters ~= nil then
        fillType = spec.workAreaParameters.forcedFillType
    end
    local x, z = positionOf(workArea.start)
    local farmId = wagon.getLastTouchedFarmlandFarmId ~= nil and wagon:getLastTouchedFarmlandFarmId() or nil
    FOHarvestLog.record(x, z, liters, 0, nil, fillType, farmId, "wagon")
end

local function onBalerArea(baler, workArea, liters)
    if baler == nil or baler.isServer == false or workArea == nil then
        return
    end
    liters = tonumber(liters)
    local spec = baler.spec_baler
    if liters == nil or liters <= 0 or spec == nil then
        return
    end
    local x, z = positionOf(workArea.start)
    local farmId = baler.getLastTouchedFarmlandFarmId ~= nil and baler:getLastTouchedFarmlandFarmId() or nil
    FOHarvestLog.record(x, z, liters, 0, nil, spec.fillEffectType, farmId, "baler")
end

if Combine ~= nil and Combine.addCutterArea ~= nil and Utils ~= nil and Utils.overwrittenFunction ~= nil then
    Combine.addCutterArea = Utils.overwrittenFunction(Combine.addCutterArea,
        function(self, superFunc, area, liters, inputFruitType, outputFillType, strawRatio, farmId, cutterLoad, ...)
            local applied = superFunc(self, area, liters, inputFruitType, outputFillType, strawRatio, farmId, cutterLoad, ...)
            if FarmOps.isLoaded then
                guarded("harvest log", onCutterArea, self, applied, area, liters, inputFruitType, outputFillType, farmId)
            end
            return applied
        end)
end

if ForageWagon ~= nil and ForageWagon.processForageWagonArea ~= nil and Utils ~= nil and Utils.overwrittenFunction ~= nil then
    ForageWagon.processForageWagonArea = Utils.overwrittenFunction(ForageWagon.processForageWagonArea,
        function(self, superFunc, workArea, ...)
            local realArea, area = superFunc(self, workArea, ...)
            if FarmOps.isLoaded then
                guarded("harvest log", onForageWagonArea, self, workArea, realArea)
            end
            return realArea, area
        end)
end

if Baler ~= nil and Baler.processBalerArea ~= nil and Utils ~= nil and Utils.overwrittenFunction ~= nil then
    Baler.processBalerArea = Utils.overwrittenFunction(Baler.processBalerArea,
        function(self, superFunc, workArea, ...)
            local a, b = superFunc(self, workArea, ...)
            if FarmOps.isLoaded then
                guarded("harvest log", onBalerArea, self, workArea, a)
            end
            return a, b
        end)
end

-- whatever is still being added up goes into the log before the server log is written
if FOServerLog ~= nil and FOServerLog.save ~= nil and Utils ~= nil and Utils.prependedFunction ~= nil then
    FOServerLog.save = Utils.prependedFunction(FOServerLog.save, function()
        if FarmOps.isLoaded and isAuthority() then
            FOHarvestLog.flushAll()
        end
    end)
end

-- own tick (the game calls every mod listener's update)
FOHarvestLog.listener = {}
function FOHarvestLog.listener:loadMap()
    FOHarvestLog.open = {}
    FOHarvestLog.timer = 0
end
function FOHarvestLog.listener:update(dt)
    FOHarvestLog.update(dt)
end
function FOHarvestLog.listener:deleteMap()
    FOHarvestLog.open = {}
end
if addModEventListener ~= nil then
    addModEventListener(FOHarvestLog.listener)
end

---------------------------------------------------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------------------------------------------------

function FOHarvestLog.getEntries(farmId)
    if FOServerLog == nil or FOServerLog.get == nil then
        return {}
    end
    return FOServerLog.get(FOHarvestLog.LOG, farmId) or {}
end

-- the seasons of every field of a farm: {[fieldId] = {season, ...}} (newest first)
function FOHarvestLog.collect(farmId)
    farmId = farmId or FarmOps.getFarmId()
    return FOData.cached("harvestLog." .. tostring(farmId), 4000, function()
        local byField = {}
        local seasons = {}
        for _, e in ipairs(FOHarvestLog.getEntries(farmId)) do
            -- game fields have number ids, own drawn fields (FOFieldAreas) string ids "c<gid>"
            local fieldId = e.fieldId
            if type(fieldId) == "string" and tonumber(fieldId) ~= nil then
                fieldId = tonumber(fieldId)
            end
            if fieldId ~= nil and fieldId ~= "" then
                if e.byproduct == true or e.crop == nil or e.crop == "" then
                    -- by-products go to the season of the field's main crop that year (added below)
                    local key = tostring(fieldId) .. "|" .. tostring(e.year)
                    seasons["bp|" .. key] = seasons["bp|" .. key] or {}
                    local bp = seasons["bp|" .. key]
                    bp[e.fill or "?"] = (bp[e.fill or "?"] or 0) + (tonumber(e.liters) or 0)
                else
                    local key = tostring(fieldId) .. "|" .. tostring(e.year) .. "|" .. tostring(e.crop)
                    local s = seasons[key]
                    if s == nil then
                        local crop = FOCrops.byName(e.crop)
                        s = {key = key, fieldId = fieldId, year = tonumber(e.year) or 0, cropName = e.crop, crop = crop,
                             title = crop ~= nil and crop.title or tostring(e.crop), liters = 0, ha = 0, fieldHa = 0,
                             period = tonumber(e.period) or 1, fills = {}, entries = 0, byproducts = {}}
                        seasons[key] = s
                        byField[fieldId] = byField[fieldId] or {}
                        table.insert(byField[fieldId], s)
                    end
                    s.liters = s.liters + (tonumber(e.liters) or 0)
                    s.ha = s.ha + (tonumber(e.ha) or 0)
                    s.fieldHa = math.max(s.fieldHa, tonumber(e.fieldHa) or 0)
                    s.lastPeriod = tonumber(e.period) or s.period
                    s.entries = s.entries + 1
                    local fill = e.fill or ""
                    s.fills[fill] = (s.fills[fill] or 0) + (tonumber(e.liters) or 0)
                end
            end
        end
        for fieldId, list in pairs(byField) do
            for _, s in ipairs(list) do
                -- the area: what the machines measured, else the field (wagons and balers)
                local area = s.ha
                if area < 0.05 * math.max(s.fieldHa, 0.01) then
                    area = s.fieldHa
                end
                s.areaUsed = area
                s.measured = area == s.ha and s.ha > 0
                s.perHa = area > 0 and s.liters / area or nil
                -- the base yield of the fill type that came in most
                local mainFill, most = nil, -1
                for fill, liters in pairs(s.fills) do
                    if liters > most then
                        mainFill, most = fill, liters
                    end
                end
                s.fill = mainFill
                s.base = FOCrops.baseYieldForFill(s.crop, mainFill)
                s.ratio = (s.perHa ~= nil and s.base ~= nil and s.base > 0) and s.perHa / s.base or nil
                local bpKey = "bp|" .. tostring(fieldId) .. "|" .. tostring(s.year)
                local bp = seasons[bpKey]
                if bp ~= nil then
                    s.byproducts = bp
                    seasons[bpKey] = nil
                end
            end
            FarmOps.sortBy(list, function(s) return -(s.year * 100 + (s.lastPeriod or s.period)) end)
        end
        return byField
    end)
end

-- a field's harvest seasons, newest first (a merged field: its own and its members' seasons)
function FOHarvestLog.getSeasons(fieldId, farmId)
    if fieldId == nil then
        return {}
    end
    local all = FOHarvestLog.collect(farmId)
    local info = FOFields ~= nil and FOFields.byId(fieldId) or nil
    if info == nil or info.members == nil or #info.members < 2 then
        return all[fieldId] or {}
    end
    local list = {}
    for _, id in ipairs(info.members) do
        for _, s in ipairs(all[id] or {}) do
            table.insert(list, s)
        end
    end
    FarmOps.sortBy(list, function(s) return -(s.year * 100 + (s.lastPeriod or s.period)) end)
    return list
end

-- per field: number of seasons, the last one, the averages over all seasons (seasons of fields merged into another
-- one count for the merged field, FOFieldAreas.resolveId)
function FOHarvestLog.getFieldStats(farmId)
    local grouped = {}
    for fieldId, list in pairs(FOHarvestLog.collect(farmId)) do
        local id = fieldId
        if FOFieldAreas ~= nil and FOFieldAreas.resolveId ~= nil then
            id = FOFieldAreas.resolveId(fieldId) or fieldId
        end
        grouped[id] = grouped[id] or {}
        for _, season in ipairs(list) do
            table.insert(grouped[id], season)
        end
    end
    local stats = {}
    for fieldId, list in pairs(grouped) do
        FarmOps.sortBy(list, function(s) return -(s.year * 100 + (s.lastPeriod or s.period)) end)
        local sumRatio, nRatio, sumPerHa, nPerHa, total = 0, 0, 0, 0, 0
        for _, s in ipairs(list) do
            total = total + s.liters
            if s.ratio ~= nil then
                sumRatio, nRatio = sumRatio + s.ratio, nRatio + 1
            end
            if s.perHa ~= nil then
                sumPerHa, nPerHa = sumPerHa + s.perHa, nPerHa + 1
            end
        end
        stats[fieldId] = {seasons = list, last = list[1], total = total,
                          avgRatio = nRatio > 0 and sumRatio / nRatio or nil,
                          avgPerHa = nPerHa > 0 and sumPerHa / nPerHa or nil}
    end
    return stats
end

-- liters of main crops the farm harvested in a year
function FOHarvestLog.getYearTotal(year, farmId)
    local total = 0
    for _, list in pairs(FOHarvestLog.collect(farmId)) do
        for _, s in ipairs(list) do
            if s.year == year then
                total = total + s.liters
            end
        end
    end
    return total
end
