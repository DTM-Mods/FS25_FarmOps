-- FOFields: every field of the map with its state, and what work it needs.
-- The state is read at the field's label point (field:getCenterOfFieldWorldPosition, inside the field) with our own
-- FieldState (FieldState.new + :update(x, z)): it reads the density maps directly, which every player has, so it is
-- right on a multiplayer client too (the game's field.fieldState is only kept up to date on the server).
-- Field key = field:getId() (the id the game saves fields under). Owner = owner of the field's farmland.
--
-- info = {id, field, name, number, areaHa, x, z, farmlandId, ownerFarmId, isOwn, crop, growthState, growthKind,
--         growthText, growthFraction, groundType, spray, sprayMax, fertFraction, limeLevel, needsLime, plowLevel,
--         needsPlow, rollerLevel, needsRolling, weedState, hasWeeds, stoneLevel, hasStones, stubbleShredLevel,
--         yieldFactor, pf, needs = {{key, priority, crop}, ...}, topNeed, mission}
--         + from FOFieldAreas.postProcess: areaGrossHa, excludedHa, exclusions, areaNote, note, label, labelColor;
--           merged leads: merged, members, memberNames, memberFarmlandIds, cropsDiffer, leadName; own drawn fields:
--           isCustom, customGid, polygon, field = nil, id "c<gid>" (a STRING: everything keyed by field id takes both)
-- byId also finds a merged member (its lead), byFarmland matches every member's farmland, displayName uses the
-- farm's label, an own drawn field goes by its name.
--
-- The player's rules (Field work > Rules, module settings of the group "work", FOSettings.register) decide which needs
-- count: fertilize below level N and until a growth stage, which optional jobs show (weeds, lime, rolling, plowing,
-- cultivating, stones), how urgent a harvest is. Their defaults give the needs FarmOps always gave. The "why" texts
-- (FOFields.needWhy) add a sentence when a rule changed the advice.
-- Alerts (source "fields"): ready / withered fields, last month to sow a planned crop, planned treatments past their
-- month (FOTreatments), a harvest far below the crop's base yield this year (FOHarvestLog).

FOFields = {}
FOFields.TTL = 5000
FOFields.fieldState = nil

-- work kinds, most urgent first when priorities tie
FOFields.WORK = {"harvest", "topping", "clear", "sow", "weed", "fertilize", "lime", "cultivate", "roll", "plow",
                  "stones", "mow"}
FOFields.WORK_ICON = {harvest = "wheat", topping = "leaf", clear = "refresh", sow = "plus", weed = "leaf",
                       fertilize = "drop", lime = "drop", cultivate = "work", roll = "refresh", plow = "work",
                       stones = "warn", mow = "leaf"}
FOFields.WORK_SET = {}
for _, key in ipairs(FOFields.WORK) do
    FOFields.WORK_SET[key] = true
end

---------------------------------------------------------------------------------------------------------------------
-- The player's rules (settings of the group "work"; Settings > Modules and Field work > Rules list them)
---------------------------------------------------------------------------------------------------------------------

FOFields.HARVEST_PRIORITY = {first = 95, normal = 90, late = 70}
FOFields.RULE_KEYS = {"workFertBelow", "workFertUntil", "workHarvestPriority", "workShowWeed", "workShowLime",
                       "workShowRoll", "workShowPlow", "workShowCultivate", "workIgnoreStones", "workFertKind"}

if FOSettings ~= nil and FOSettings.register ~= nil then
    local T = function(key, ...) return FarmOps.text(key, ...) end
    local function percent(v) return FarmOps.formatPercent(v) end
    FOSettings.register({key = "workFertBelow", kind = "choice", default = 99, choices = {1, 2, 3, 99}, group = "work",
        show = function(v) if v >= 99 then return T("wrk_ruleFull") end return T("wrk_ruleBelow", v) end})
    FOSettings.register({key = "workFertUntil", kind = "choice", default = 0.9, choices = {0.5, 0.75, 0.9, 1.0},
        group = "work", show = percent})
    FOSettings.register({key = "workHarvestPriority", kind = "choice", default = "normal", choices = {"first", "normal", "late"},
        group = "work", show = function(v) return T("wrk_prio_" .. tostring(v)) end})
    for _, key in ipairs({"workShowWeed", "workShowLime", "workShowRoll", "workShowPlow", "workShowCultivate"}) do
        FOSettings.register({key = key, kind = "bool", default = true, group = "work"})
    end
    FOSettings.register({key = "workIgnoreStones", kind = "bool", default = false, group = "work"})
    FOSettings.register({key = "workFertKind", kind = "choice", default = "solid", choices = {"solid", "liquid", "slurry"},
        group = "work", show = function(v) return T("wrk_fert_" .. tostring(v)) end})
end

-- a rule's value (its default when the settings are not there yet)
function FOFields.rule(key)
    local value = nil
    if FOSettings ~= nil and FOSettings.get ~= nil then
        value = FOSettings.get(key)
    end
    if value == nil and FOSettings ~= nil and FOSettings.byKey ~= nil and FOSettings.byKey[key] ~= nil then
        value = FOSettings.byKey[key].default
    end
    return value
end

-- true when a rule is not at its default (the "why" texts say so)
function FOFields.ruleChanged(key)
    local def = FOSettings ~= nil and FOSettings.byKey ~= nil and FOSettings.byKey[key] or nil
    if def == nil then
        return false
    end
    local value = FOFields.rule(key)
    if type(value) == "number" and type(def.default) == "number" then
        return math.abs(value - def.default) > 0.001
    end
    return value ~= def.default
end

local function showRule(key, default)
    local value = FOFields.rule(key)
    if value == nil then
        return default
    end
    return value == true
end

local function missionInfo()
    return g_currentMission ~= nil and g_currentMission.missionInfo or {}
end

local function groundSystem()
    return g_currentMission ~= nil and g_currentMission.fieldGroundSystem or nil
end

local function maxValue(fieldManagerKey, densityKey)
    if g_fieldManager ~= nil and g_fieldManager[fieldManagerKey] ~= nil and g_fieldManager[fieldManagerKey] > 0 then
        return g_fieldManager[fieldManagerKey]
    end
    local system = groundSystem()
    if system ~= nil and system.getMaxValue ~= nil and FieldDensityMap ~= nil and FieldDensityMap[densityKey] ~= nil then
        return system:getMaxValue(FieldDensityMap[densityKey]) or 0
    end
    return 0
end

function FOFields.getSprayMax()
    return maxValue("sprayLevelMaxValue", "SPRAY_LEVEL")
end

function FOFields.getLimeMax()
    return maxValue("limeLevelMaxValue", "LIME_LEVEL")
end

function FOFields.getPlowMax()
    return maxValue("plowLevelMaxValue", "PLOW_LEVEL")
end

local function getState()
    if FOFields.fieldState == nil and FieldState ~= nil and FieldState.new ~= nil then
        FOFields.fieldState = FieldState.new()
    end
    return FOFields.fieldState
end

local function groundTypeIs(groundType, ...)
    if FieldGroundType == nil or groundType == nil then
        return false
    end
    for i = 1, select("#", ...) do
        local name = select(i, ...)
        local value = FieldGroundType[name]
        if value ~= nil and value == groundType then
            return true
        end
    end
    return false
end

-- reads the ground at x, z into a new info table (no field data)
function FOFields.readGround(x, z, info)
    info = info or {}
    local state = getState()
    if state == nil or x == nil then
        return info
    end
    state:update(x, z)
    info.fruitIndex = state.fruitTypeIndex
    info.growthState = state.growthState or 0
    info.groundType = state.groundType
    info.spray = state.sprayLevel or 0
    info.sprayType = state.sprayType
    info.limeLevel = state.limeLevel or 0
    info.plowLevel = state.plowLevel or 0
    info.rollerLevel = state.rollerLevel or 0
    info.weedState = state.weedState or 0
    info.weedFactor = state.weedFactor or 0
    info.stoneLevel = state.stoneLevel or 0
    info.stubbleShredLevel = state.stubbleShredLevel or 0
    if state.getHarvestScaleMultiplier ~= nil then
        info.yieldFactor = state:getHarvestScaleMultiplier()
    end
    local unknown = FruitType ~= nil and FruitType.UNKNOWN or 0
    local crop = nil
    if info.fruitIndex ~= nil and info.fruitIndex ~= unknown and info.fruitIndex > 0 then
        crop = FOCrops.byIndex(info.fruitIndex)
    end
    info.crop = crop
    if crop ~= nil and info.growthState > 0 then
        info.growthKind, info.growthText, info.growthFraction = FOCrops.describeGrowth(crop, info.growthState)
    else
        info.crop = nil
        info.growthKind = "empty"
        info.growthFraction = 0
        if groundTypeIs(info.groundType, "PLOWED") then
            info.growthText = FarmOps.text("ground_plowed")
        elseif groundTypeIs(info.groundType, "CULTIVATED", "STUBBLE_TILLAGE") then
            info.growthText = FarmOps.text("ground_cultivated")
        elseif groundTypeIs(info.groundType, "SEEDBED", "ROLLED_SEEDBED") then
            info.growthText = FarmOps.text("ground_seedbed")
        else
            info.growthText = FarmOps.text("growth_empty")
        end
    end
    local mi = missionInfo()
    info.sprayMax = FOFields.getSprayMax()
    info.fertFraction = info.sprayMax > 0 and FarmOps.clamp(info.spray / info.sprayMax, 0, 1) or 0
    info.needsLime = mi.limeRequired ~= false and FOFields.getLimeMax() > 0 and info.limeLevel == 0
    info.needsPlow = mi.plowingRequiredEnabled == true and FOFields.getPlowMax() > 0 and info.plowLevel == 0
    info.needsRolling = info.rollerLevel > 0
    info.hasWeeds = mi.weedsEnabled ~= false and info.weedState > 0
    info.hasStones = mi.stonesEnabled ~= false and info.stoneLevel > 0
    return info
end

local function fieldName(field)
    local name = field.getName ~= nil and field:getName() or field.name
    if name == nil and field.getId ~= nil then
        name = tostring(field:getId())
    end
    return tostring(name or "?")
end

-- what one field needs, by priority (higher first); planned crop for sowing advice
function FOFields.computeNeeds(info)
    local needs = {}
    local now = FarmOps.now()
    local function add(key, priority, extra)
        local need = {key = key, priority = priority}
        if extra ~= nil then
            for k, v in pairs(extra) do
                need[k] = v
            end
        end
        table.insert(needs, need)
    end
    local crop = info.crop
    local kind = info.growthKind
    local showCultivate = showRule("workShowCultivate", true)
    if crop ~= nil then
        if kind == "ready" then
            local priority = FOFields.HARVEST_PRIORITY[FOFields.rule("workHarvestPriority") or "normal"] or 90
            add(crop.isGrass and "mow" or "harvest", priority)
        elseif kind == "prepare" then
            add("topping", 85)
        elseif kind == "withered" then
            add("clear", 60)
        elseif kind == "harvested" then
            if showCultivate then
                add("cultivate", 45)
            end
        elseif kind == "growing" then
            local early = (info.growthFraction or 0) < 0.6
            if info.hasWeeds and early and showRule("workShowWeed", true) then
                add("weed", 65)
            end
            local below = math.min(info.sprayMax or 0, tonumber(FOFields.rule("workFertBelow")) or 99)
            local untilGrowth = tonumber(FOFields.rule("workFertUntil")) or 0.9
            if info.sprayMax > 0 and info.spray < below and (info.growthFraction or 0) < untilGrowth then
                add("fertilize", 55 + (info.sprayMax - info.spray) * 3)
            end
            if info.needsRolling and (info.growthFraction or 0) < 0.35 and showRule("workShowRoll", true) then
                add("roll", 40)
            end
        end
    else
        -- bare ground: plan the next crop
        local planned = FOShared ~= nil and FOShared.getPlannedCrop(info.id, now.year) or nil
        local plannedCrop = planned ~= nil and FOCrops.byName(planned) or nil
        local ready = groundTypeIs(info.groundType, "CULTIVATED", "PLOWED", "SEEDBED", "ROLLED_SEEDBED", "STUBBLE_TILLAGE")
        if plannedCrop ~= nil and plannedCrop.sow[now.period] then
            add("sow", ready and 80 or 70, {crop = plannedCrop})
        elseif plannedCrop == nil then
            add("sow", ready and 50 or 35, {crop = nil})
        end
        if not ready and showCultivate then
            add("cultivate", 40)
        end
    end
    if info.needsLime and kind ~= "ready" and showRule("workShowLime", true) then
        add("lime", 45)
    end
    if info.needsPlow and (crop == nil or kind == "harvested" or kind == "withered") and showRule("workShowPlow", true) then
        add("plow", 35)
    end
    if info.hasStones and (crop == nil or (info.growthFraction or 0) < 0.3) and not showRule("workIgnoreStones", false) then
        add("stones", 30)
    end
    FarmOps.sortBy(needs, function(n) return -n.priority end)
    return needs
end

-- the text of a need ("Sow wheat", "Fertilize", ...)
function FOFields.needText(need)
    if need.key == "sow" and need.crop ~= nil then
        return FarmOps.text("work_sowCrop", need.crop.title)
    end
    return FarmOps.text("work_" .. need.key)
end

-- the sentence a changed rule adds to the "why" of a need (nil when no rule of the player touched it)
function FOFields.ruleWhy(info, need)
    local T = FarmOps.text
    local key = need.key
    if key == "fertilize" and (FOFields.ruleChanged("workFertBelow") or FOFields.ruleChanged("workFertUntil")) then
        local below = tonumber(FOFields.rule("workFertBelow")) or 99
        local levelText = below >= 99 and T("wrk_ruleFull") or T("wrk_ruleBelow", below)
        return T("wrk_whyFertRule", levelText, FarmOps.formatPercent(tonumber(FOFields.rule("workFertUntil")) or 0.9))
    elseif (key == "harvest" or key == "mow") and FOFields.ruleChanged("workHarvestPriority") then
        return T("wrk_whyHarvestRule", T("wrk_prio_" .. tostring(FOFields.rule("workHarvestPriority"))))
    end
    return nil
end

-- why: a short explanation of a need for this field (with the player's rule when one changed the advice)
function FOFields.needWhy(info, need)
    local base = FOFields.needWhyBase(info, need)
    local extra = FOFields.ruleWhy(info, need)
    if extra ~= nil and extra ~= "" then
        return base .. " " .. extra
    end
    return base
end

function FOFields.needWhyBase(info, need)
    local T = FarmOps.text
    local key = need.key
    if key == "harvest" or key == "mow" then
        return T("why_harvest", info.crop ~= nil and info.crop.title or "")
    elseif key == "topping" then
        return T("why_topping")
    elseif key == "clear" then
        return T("why_clear")
    elseif key == "cultivate" then
        return T("why_cultivate")
    elseif key == "sow" then
        if need.crop ~= nil then
            return T("why_sowPlanned", need.crop.title, FOCrops.rangeText(need.crop.sow))
        end
        return T("why_sowFree")
    elseif key == "weed" then
        return T("why_weed")
    elseif key == "fertilize" then
        return T("why_fertilize", info.spray or 0, info.sprayMax or 0)
    elseif key == "lime" then
        return T("why_lime")
    elseif key == "roll" then
        return T("why_roll")
    elseif key == "plow" then
        return T("why_plow")
    elseif key == "stones" then
        return T("why_stones")
    end
    return ""
end

local function readField(field, farmId, includePF)
    local info = {field = field}
    info.id = field.getId ~= nil and field:getId() or nil
    info.name = fieldName(field)
    info.number = tonumber(info.name) or info.id or 0
    info.areaHa = (field.getAreaHa ~= nil and field:getAreaHa()) or field.areaHa or 0
    if field.getCenterOfFieldWorldPosition ~= nil then
        info.x, info.z = field:getCenterOfFieldWorldPosition()
    else
        info.x, info.z = field.posX, field.posZ
    end
    info.farmlandId = field.farmland ~= nil and field.farmland.id or nil
    if info.farmlandId ~= nil and g_farmlandManager ~= nil then
        info.ownerFarmId = g_farmlandManager:getFarmlandOwner(info.farmlandId)
    end
    info.isOwn = info.ownerFarmId ~= nil and info.ownerFarmId == farmId and farmId > 0
    FOFields.readGround(info.x, info.z, info)
    if includePF and info.isOwn then
        info.pf = FOPF.readAt(info.x, info.z, info.crop ~= nil and info.crop.name or nil)
    end
    info.mission = field.currentMission
    info.needs = info.isOwn and FOFields.computeNeeds(info) or {}
    info.topNeed = info.needs[1]
    return info
end

-- every field of the map (own and others), cached for a few seconds
function FOFields.getAll()
    return FOData.cached("fields", FOFields.TTL, function()
        local list = {}
        local farmId = FarmOps.getFarmId()
        local fields = g_fieldManager ~= nil and g_fieldManager.getFields ~= nil and g_fieldManager:getFields() or {}
        local pf = FOPF.isActive()
        for _, field in ipairs(fields) do
            if field ~= nil then
                table.insert(list, readField(field, farmId, pf))
            end
        end
        FarmOps.sortBy(list, function(f) return f.number end)
        -- merged fields, excluded areas, own fields drawn on the map (FOFieldAreas, when it is there)
        if FOFieldAreas ~= nil and FOFieldAreas.postProcess ~= nil then
            list = FOFieldAreas.postProcess(list) or list
        end
        FOFields.index = {}
        for _, info in ipairs(list) do
            if info.id ~= nil then
                FOFields.index[info.id] = info
            end
            -- a field the farm marked "not farmed": no needs, left out of getOwn()
            if info.isOwn and FOFields.isNotFarmed(info.id) then
                info.notFarmed = true
                info.needs = {}
                info.topNeed = nil
            end
        end
        return list
    end)
end

-- the farm's own fields it farms; includeNotFarmed = also those marked "not farmed" (Fields list, map, areas)
-- FLD-016: a crop is in the ground this year (growing, ready, to top); harvested, withered and bare fields are free
function FOFields.growsNow(info)
    return info ~= nil and info.crop ~= nil and info.growthKind ~= "harvested" and info.growthKind ~= "withered"
        and info.growthKind ~= "empty"
end

-- the plan year of a field's next crop: next year while a crop is in the ground, else this year
function FOFields.nextCropYear(info)
    local now = FarmOps.now()
    return FOFields.growsNow(info) and now.year + 1 or now.year
end

function FOFields.getOwn(includeNotFarmed)
    local list = {}
    for _, info in ipairs(FOFields.getAll()) do
        if info.isOwn and (includeNotFarmed or not info.notFarmed) then
            table.insert(list, info)
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- "Not farmed": a field the farm keeps out of the plan, field work, alerts and totals (e.g. one only used for
-- buildings). Shared through the server (FOShared kind, gid = field id), so every player of the farm sees it.
---------------------------------------------------------------------------------------------------------------------

FOFields.KIND_NOT_FARMED = "fieldNotFarmed"

local function ownsFieldId(farmId, id)
    if FOFieldAreas ~= nil and FOFieldAreas.farmOwnsFieldId ~= nil then
        return FOFieldAreas.farmOwnsFieldId(farmId, id) == true
    end
    local n = tonumber(id)
    if n == nil or g_fieldManager == nil or g_farmlandManager == nil then
        return false
    end
    for _, field in ipairs(g_fieldManager.getFields ~= nil and g_fieldManager:getFields() or {}) do
        if field ~= nil and field.getId ~= nil and field:getId() == n and field.farmland ~= nil then
            return g_farmlandManager:getFarmlandOwner(field.farmland.id) == farmId
        end
    end
    return false
end

if FOShared ~= nil and FOShared.registerKind ~= nil then
    FOShared.registerKind(FOFields.KIND_NOT_FARMED, {max = 250, validate = function(record)
        return record.gid ~= nil and ownsFieldId(record.farmId, tonumber(record.gid) or record.gid)
    end})
end

function FOFields.isNotFarmed(fieldId, farmId)
    if fieldId == nil or FOShared == nil or FOShared.get == nil then
        return false
    end
    return FOShared.get(FOFields.KIND_NOT_FARMED, tostring(fieldId), farmId) ~= nil
end

-- mark / unmark an own field; ok (in multiplayer: sent, the server checks again)
function FOFields.setNotFarmed(info, notFarmed)
    if info == nil or not info.isOwn or info.id == nil or FOShared == nil then
        return false
    end
    if notFarmed then
        return FOShared.put(FOFields.KIND_NOT_FARMED, tostring(info.id), {on = true}) == true
    end
    return FOShared.remove(FOFields.KIND_NOT_FARMED, tostring(info.id)) == true
end

-- the detail action that switches it (with a toast)
function FOFields.notFarmedAction(info)
    local T = FarmOps.text
    local on = info.notFarmed == true
    return {text = T(on and "fld_farmAgain" or "fld_markNotFarmed"), run = function(_, c)
        if FOFields.setNotFarmed(info, not on) then
            c.toast(T(on and "fld_toastFarmed" or "fld_toastNotFarmed", FOFields.displayName(info)), "good")
            return true
        end
        c.toast(T("ui_notAllowed"), "bad")
        return false
    end}
end

-- a field by id (number for the game's fields, "c<gid>" for own drawn ones); the id of a field merged into another
-- one gives the merged field (FOFieldAreas.resolveId)
function FOFields.byId(id)
    FOFields.getAll()
    local index = FOFields.index
    if index == nil or id == nil then
        return nil
    end
    local info = index[id]
    if info == nil and FOFieldAreas ~= nil and FOFieldAreas.resolveId ~= nil then
        local lead = FOFieldAreas.resolveId(id)
        if lead ~= nil and lead ~= id then
            info = index[lead]
        end
    end
    if info == nil and type(id) == "string" and tonumber(id) ~= nil then
        info = index[tonumber(id)]
    end
    return info
end

-- does a field info lie on a farmland (merged fields: any of their members' farmlands)?
function FOFields.onFarmland(info, farmlandId)
    if info == nil or farmlandId == nil then
        return false
    end
    if info.farmlandId == farmlandId then
        return true
    end
    for _, id in ipairs(info.memberFarmlandIds or {}) do
        if id == farmlandId then
            return true
        end
    end
    return false
end

-- an own drawn field (FOFieldAreas) whose outline holds x, z
local function customAt(x, z)
    if x == nil or FOFieldAreas == nil or FOFieldAreas.contains == nil then
        return nil
    end
    for _, info in ipairs(FOFields.getAll()) do
        if info.isCustom and info.polygon ~= nil and FOFieldAreas.contains(info.polygon, x, z) then
            return info
        end
    end
    return nil
end

function FOFields.byFarmland(farmlandId)
    local fallback = nil
    for _, info in ipairs(FOFields.getAll()) do
        if FOFields.onFarmland(info, farmlandId) then
            if not info.isCustom then
                return info
            end
            fallback = fallback or info
        end
    end
    return fallback
end

-- the field at x, z on a farmland: an own drawn field around the point, else the field of the farmland (several
-- fields on one farmland: the one whose centre is nearest) - for the harvest records
function FOFields.fieldAtFarmland(farmlandId, x, z)
    local custom = customAt(x, z)
    if custom ~= nil then
        return custom
    end
    local best, bestDistance = nil, nil
    for _, info in ipairs(FOFields.getAll()) do
        if not info.isCustom and FOFields.onFarmland(info, farmlandId) then
            local d = (x ~= nil and info.x ~= nil) and FarmOps.distance(x, z, info.x, info.z) or 0
            if bestDistance == nil or d < bestDistance then
                best, bestDistance = info, d
            end
        end
    end
    return best
end

-- the field under a world position, with the ground state at that very point (for the HUD)
function FOFields.at(x, z)
    if x == nil or g_farmlandManager == nil then
        return nil
    end
    local farmlandId = g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil
        and g_farmlandManager:getFarmlandIdAtWorldPosition(x, z) or nil
    if farmlandId == nil or farmlandId == 0 then
        return nil
    end
    -- an own drawn field counts inside its outline, also where the game has no field ground (a meadow)
    local custom = customAt(x, z)
    local info = custom or FOFields.byFarmland(farmlandId)
    if info == nil then
        return nil
    end
    local point = FOFields.readGround(x, z, {})
    if custom == nil and (point.groundType == nil or (FieldGroundType ~= nil and point.groundType == FieldGroundType.NONE)) then
        return nil
    end
    point.field = info
    point.pf = info.isOwn and FOPF.readAt(x, z, point.crop ~= nil and point.crop.name or nil) or nil
    return point
end

-- "Field 12", the farm's own label for it when it has one, an own drawn field by its name alone
function FOFields.displayName(info)
    if info == nil then
        return "-"
    end
    if info.label ~= nil and info.label ~= "" then
        return tostring(info.label)
    end
    if info.isCustom then
        return tostring(info.name or "?")
    end
    return FarmOps.text("ui_field", info.name)
end

-- owner name of a field's farmland
function FOFields.ownerName(info)
    if info == nil or info.ownerFarmId == nil or info.ownerFarmId == 0 then
        return FarmOps.text("ui_forSale")
    end
    local farm = FarmOps.getFarm(info.ownerFarmId)
    if farm ~= nil and farm.name ~= nil then
        return farm.name
    end
    return FarmOps.text("ui_farmN", info.ownerFarmId)
end

-- the colour of a growth kind
function FOFields.growthColor(kind)
    if kind == "ready" or kind == "prepare" then
        return "accent"
    elseif kind == "withered" then
        return "bad"
    elseif kind == "growing" then
        return "good"
    elseif kind == "harvested" then
        return "warn"
    end
    return "faint"
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: fields ready to harvest, withered fields, sowing windows of planned crops closing
---------------------------------------------------------------------------------------------------------------------

FOData.registerAlertSource("fields", function()
    local alerts = {}
    local T = FarmOps.text
    local now = FarmOps.now()
    for _, info in ipairs(FOFields.getOwn()) do
        local name = FOFields.displayName(info)
        if info.growthKind == "ready" and info.crop ~= nil then
            table.insert(alerts, {key = "field_ready_" .. tostring(info.id), severity = FOData.SEVERITY_WARN,
                module = "work", tab = "list", rowKey = "f" .. tostring(info.id) .. "_" .. (info.crop.isGrass and "mow" or "harvest"),
                title = T("alert_fieldReady", name), text = T("alert_fieldReadyText", info.crop.title, name),
                icon = "wheat", order = -info.areaHa})
        elseif info.growthKind == "withered" then
            table.insert(alerts, {key = "field_withered_" .. tostring(info.id), severity = FOData.SEVERITY_WARN,
                module = "fields", tab = "list", rowKey = info.id, title = T("alert_fieldWithered", name),
                text = T("alert_fieldWitheredText", name), icon = "warn"})
        end
        for _, need in ipairs(info.needs) do
            if need.key == "sow" and need.crop ~= nil then
                local nextPeriod = now.period % 12 + 1
                if not need.crop.sow[nextPeriod] then
                    table.insert(alerts, {key = "field_sowLast_" .. tostring(info.id) .. "_" .. now.period,
                        severity = FOData.SEVERITY_WARN, module = "work", tab = "list",
                        rowKey = "f" .. tostring(info.id) .. "_sow", title = T("alert_sowLast", name),
                        text = T("alert_sowLastText", need.crop.title, name), icon = "calendar"})
                end
            end
        end
        FOFields.addYieldAlert(alerts, info, now)
    end
    FOFields.addPlanAlerts(alerts)
    return alerts
end)

-- a harvest this year far below the crop's base yield (info only: no pop-up)
function FOFields.addYieldAlert(alerts, info, now)
    if FOHarvestLog == nil or FOHarvestLog.getSeasons == nil then
        return
    end
    local last = FOHarvestLog.getSeasons(info.id)[1]
    -- only a harvest whose area the machines measured (a wagon or baler may have picked up part of the field)
    if last == nil or last.year ~= now.year or last.ratio == nil or not last.measured or last.ratio >= FOHarvestLog.LOW_RATIO then
        return
    end
    local T = FarmOps.text
    table.insert(alerts, {key = "field_lowYield_" .. tostring(info.id) .. "_" .. tostring(last.year),
        severity = FOData.SEVERITY_INFO, module = "fields", tab = "analysis", rowKey = info.id,
        title = T("fld_alertLowYield", FOFields.displayName(info)),
        text = T("fld_alertLowYieldText", last.title, FarmOps.formatPercent(last.ratio)), icon = "wheat"})
end

-- planned treatments whose month is over (a warning when it is assigned to this player, else info)
function FOFields.addPlanAlerts(alerts)
    if FOTreatments == nil or FOTreatments.getOverdue == nil then
        return
    end
    local T = FarmOps.text
    local me = FOShared ~= nil and FOShared.getOwnName ~= nil and FarmOps.lower(FOShared.getOwnName()) or nil
    for _, entry in ipairs(FOTreatments.getOverdue()) do
        local info = FOFields.byId(entry.fieldId)
        if info ~= nil and info.isOwn and not info.notFarmed then
            local mine = entry.assignee ~= nil and entry.assignee ~= "" and FarmOps.lower(entry.assignee) == me
            table.insert(alerts, {key = "field_planLate_" .. tostring(entry.gid),
                severity = mine and FOData.SEVERITY_WARN or FOData.SEVERITY_INFO, module = "work", tab = "plan",
                rowKey = FOTreatments.jobKey(entry.fieldId, entry.work),
                title = T("wrk_alertLate", FOFields.needText({key = entry.work}), FOFields.displayName(info)),
                text = T("wrk_alertLateText", FarmOps.periodName(entry.month or 1),
                    (entry.assignee ~= nil and entry.assignee ~= "") and entry.assignee or T("wrk_nobody")),
                icon = "clock"})
        end
    end
end

function FOFields.reset()
    FOFields.fieldState = nil
    FOFields.index = nil
end
