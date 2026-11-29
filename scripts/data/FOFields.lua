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

FOFields = {}
FOFields.TTL = 5000
FOFields.fieldState = nil

-- work kinds, most urgent first when priorities tie
FOFields.WORK = {"harvest", "topping", "clear", "sow", "weed", "fertilize", "lime", "cultivate", "roll", "plow",
                  "stones", "mow"}
FOFields.WORK_ICON = {harvest = "wheat", topping = "leaf", clear = "refresh", sow = "plus", weed = "leaf",
                       fertilize = "drop", lime = "drop", cultivate = "work", roll = "refresh", plow = "work",
                       stones = "warn", mow = "leaf"}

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
    if crop ~= nil then
        if kind == "ready" then
            add(crop.isGrass and "mow" or "harvest", 90)
        elseif kind == "prepare" then
            add("topping", 85)
        elseif kind == "withered" then
            add("clear", 60)
        elseif kind == "harvested" then
            add("cultivate", 45)
        elseif kind == "growing" then
            local early = (info.growthFraction or 0) < 0.6
            if info.hasWeeds and early then
                add("weed", 65)
            end
            if info.sprayMax > 0 and info.spray < info.sprayMax and (info.growthFraction or 0) < 0.9 then
                add("fertilize", 55 + (info.sprayMax - info.spray) * 3)
            end
            if info.needsRolling and (info.growthFraction or 0) < 0.35 then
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
        if not ready then
            add("cultivate", 40)
        end
    end
    if info.needsLime and kind ~= "ready" then
        add("lime", 45)
    end
    if info.needsPlow and (crop == nil or kind == "harvested" or kind == "withered") then
        add("plow", 35)
    end
    if info.hasStones and (crop == nil or (info.growthFraction or 0) < 0.3) then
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

-- why: a short explanation of a need for this field
function FOFields.needWhy(info, need)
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
        end
        return list
    end)
end

function FOFields.getOwn()
    local list = {}
    for _, info in ipairs(FOFields.getAll()) do
        if info.isOwn then
            table.insert(list, info)
        end
    end
    return list
end

function FOFields.byId(id)
    FOFields.getAll()
    return FOFields.index ~= nil and FOFields.index[id] or nil
end

function FOFields.byFarmland(farmlandId)
    for _, info in ipairs(FOFields.getAll()) do
        if info.farmlandId == farmlandId then
            return info
        end
    end
    return nil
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
    local info = FOFields.byFarmland(farmlandId)
    if info == nil then
        return nil
    end
    local point = FOFields.readGround(x, z, {})
    if point.groundType == nil or (FieldGroundType ~= nil and point.groundType == FieldGroundType.NONE) then
        return nil
    end
    point.field = info
    point.pf = info.isOwn and FOPF.readAt(x, z, point.crop ~= nil and point.crop.name or nil) or nil
    return point
end

function FOFields.displayName(info)
    if info == nil then
        return "-"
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
    end
    return alerts
end)

function FOFields.reset()
    FOFields.fieldState = nil
    FOFields.index = nil
end
