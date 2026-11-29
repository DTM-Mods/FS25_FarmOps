-- FASFields: every field of the map with its state, and what work it needs.
-- The state is read at the field's label point (field:getCenterOfFieldWorldPosition, inside the field) with our own
-- FieldState (FieldState.new + :update(x, z)): it reads the density maps directly, which every player has, so it is
-- right on a multiplayer client too (the game's field.fieldState is only kept up to date on the server).
-- Field key = field:getId() (the id the game saves fields under). Owner = owner of the field's farmland.
--
-- info = {id, field, name, number, areaHa, x, z, farmlandId, ownerFarmId, isOwn, crop, growthState, growthKind,
--         growthText, growthFraction, groundType, spray, sprayMax, fertFraction, limeLevel, needsLime, plowLevel,
--         needsPlow, rollerLevel, needsRolling, weedState, hasWeeds, stoneLevel, hasStones, stubbleShredLevel,
--         yieldFactor, pf, needs = {{key, priority, crop}, ...}, topNeed, mission}

FASFields = {}
FASFields.TTL = 5000
FASFields.fieldState = nil

-- work kinds, most urgent first when priorities tie
FASFields.WORK = {"harvest", "topping", "clear", "sow", "weed", "fertilize", "lime", "cultivate", "roll", "plow",
                  "stones", "mow"}
FASFields.WORK_ICON = {harvest = "wheat", topping = "leaf", clear = "refresh", sow = "plus", weed = "leaf",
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

function FASFields.getSprayMax()
    return maxValue("sprayLevelMaxValue", "SPRAY_LEVEL")
end

function FASFields.getLimeMax()
    return maxValue("limeLevelMaxValue", "LIME_LEVEL")
end

function FASFields.getPlowMax()
    return maxValue("plowLevelMaxValue", "PLOW_LEVEL")
end

local function getState()
    if FASFields.fieldState == nil and FieldState ~= nil and FieldState.new ~= nil then
        FASFields.fieldState = FieldState.new()
    end
    return FASFields.fieldState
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
function FASFields.readGround(x, z, info)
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
        crop = FASCrops.byIndex(info.fruitIndex)
    end
    info.crop = crop
    if crop ~= nil and info.growthState > 0 then
        info.growthKind, info.growthText, info.growthFraction = FASCrops.describeGrowth(crop, info.growthState)
    else
        info.crop = nil
        info.growthKind = "empty"
        info.growthFraction = 0
        if groundTypeIs(info.groundType, "PLOWED") then
            info.growthText = FarmAssist.text("ground_plowed")
        elseif groundTypeIs(info.groundType, "CULTIVATED", "STUBBLE_TILLAGE") then
            info.growthText = FarmAssist.text("ground_cultivated")
        elseif groundTypeIs(info.groundType, "SEEDBED", "ROLLED_SEEDBED") then
            info.growthText = FarmAssist.text("ground_seedbed")
        else
            info.growthText = FarmAssist.text("growth_empty")
        end
    end
    local mi = missionInfo()
    info.sprayMax = FASFields.getSprayMax()
    info.fertFraction = info.sprayMax > 0 and FarmAssist.clamp(info.spray / info.sprayMax, 0, 1) or 0
    info.needsLime = mi.limeRequired ~= false and FASFields.getLimeMax() > 0 and info.limeLevel == 0
    info.needsPlow = mi.plowingRequiredEnabled == true and FASFields.getPlowMax() > 0 and info.plowLevel == 0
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
function FASFields.computeNeeds(info)
    local needs = {}
    local now = FarmAssist.now()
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
        local planned = FASShared ~= nil and FASShared.getPlannedCrop(info.id, now.year) or nil
        local plannedCrop = planned ~= nil and FASCrops.byName(planned) or nil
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
    FarmAssist.sortBy(needs, function(n) return -n.priority end)
    return needs
end

-- the text of a need ("Sow wheat", "Fertilize", ...)
function FASFields.needText(need)
    if need.key == "sow" and need.crop ~= nil then
        return FarmAssist.text("work_sowCrop", need.crop.title)
    end
    return FarmAssist.text("work_" .. need.key)
end

-- why: a short explanation of a need for this field
function FASFields.needWhy(info, need)
    local T = FarmAssist.text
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
            return T("why_sowPlanned", need.crop.title, FASCrops.rangeText(need.crop.sow))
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
    FASFields.readGround(info.x, info.z, info)
    if includePF and info.isOwn then
        info.pf = FASPF.readAt(info.x, info.z, info.crop ~= nil and info.crop.name or nil)
    end
    info.mission = field.currentMission
    info.needs = info.isOwn and FASFields.computeNeeds(info) or {}
    info.topNeed = info.needs[1]
    return info
end

-- every field of the map (own and others), cached for a few seconds
function FASFields.getAll()
    return FASData.cached("fields", FASFields.TTL, function()
        local list = {}
        local farmId = FarmAssist.getFarmId()
        local fields = g_fieldManager ~= nil and g_fieldManager.getFields ~= nil and g_fieldManager:getFields() or {}
        local pf = FASPF.isActive()
        for _, field in ipairs(fields) do
            if field ~= nil then
                table.insert(list, readField(field, farmId, pf))
            end
        end
        FarmAssist.sortBy(list, function(f) return f.number end)
        FASFields.index = {}
        for _, info in ipairs(list) do
            if info.id ~= nil then
                FASFields.index[info.id] = info
            end
        end
        return list
    end)
end

function FASFields.getOwn()
    local list = {}
    for _, info in ipairs(FASFields.getAll()) do
        if info.isOwn then
            table.insert(list, info)
        end
    end
    return list
end

function FASFields.byId(id)
    FASFields.getAll()
    return FASFields.index ~= nil and FASFields.index[id] or nil
end

function FASFields.byFarmland(farmlandId)
    for _, info in ipairs(FASFields.getAll()) do
        if info.farmlandId == farmlandId then
            return info
        end
    end
    return nil
end

-- the field under a world position, with the ground state at that very point (for the HUD)
function FASFields.at(x, z)
    if x == nil or g_farmlandManager == nil then
        return nil
    end
    local farmlandId = g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil
        and g_farmlandManager:getFarmlandIdAtWorldPosition(x, z) or nil
    if farmlandId == nil or farmlandId == 0 then
        return nil
    end
    local info = FASFields.byFarmland(farmlandId)
    if info == nil then
        return nil
    end
    local point = FASFields.readGround(x, z, {})
    if point.groundType == nil or (FieldGroundType ~= nil and point.groundType == FieldGroundType.NONE) then
        return nil
    end
    point.field = info
    point.pf = info.isOwn and FASPF.readAt(x, z, point.crop ~= nil and point.crop.name or nil) or nil
    return point
end

function FASFields.displayName(info)
    if info == nil then
        return "-"
    end
    return FarmAssist.text("ui_field", info.name)
end

-- owner name of a field's farmland
function FASFields.ownerName(info)
    if info == nil or info.ownerFarmId == nil or info.ownerFarmId == 0 then
        return FarmAssist.text("ui_forSale")
    end
    local farm = FarmAssist.getFarm(info.ownerFarmId)
    if farm ~= nil and farm.name ~= nil then
        return farm.name
    end
    return FarmAssist.text("ui_farmN", info.ownerFarmId)
end

-- the colour of a growth kind
function FASFields.growthColor(kind)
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

FASData.registerAlertSource("fields", function()
    local alerts = {}
    local T = FarmAssist.text
    local now = FarmAssist.now()
    for _, info in ipairs(FASFields.getOwn()) do
        local name = FASFields.displayName(info)
        if info.growthKind == "ready" and info.crop ~= nil then
            table.insert(alerts, {key = "field_ready_" .. tostring(info.id), severity = FASData.SEVERITY_WARN,
                module = "work", tab = "list", rowKey = "f" .. tostring(info.id) .. "_" .. (info.crop.isGrass and "mow" or "harvest"),
                title = T("alert_fieldReady", name), text = T("alert_fieldReadyText", info.crop.title, name),
                icon = "wheat", order = -info.areaHa})
        elseif info.growthKind == "withered" then
            table.insert(alerts, {key = "field_withered_" .. tostring(info.id), severity = FASData.SEVERITY_WARN,
                module = "fields", tab = "list", rowKey = info.id, title = T("alert_fieldWithered", name),
                text = T("alert_fieldWitheredText", name), icon = "warn"})
        end
        for _, need in ipairs(info.needs) do
            if need.key == "sow" and need.crop ~= nil then
                local nextPeriod = now.period % 12 + 1
                if not need.crop.sow[nextPeriod] then
                    table.insert(alerts, {key = "field_sowLast_" .. tostring(info.id) .. "_" .. now.period,
                        severity = FASData.SEVERITY_WARN, module = "work", tab = "list",
                        rowKey = "f" .. tostring(info.id) .. "_sow", title = T("alert_sowLast", name),
                        text = T("alert_sowLastText", need.crop.title, name), icon = "calendar"})
                end
            end
        end
    end
    return alerts
end)

function FASFields.reset()
    FASFields.fieldState = nil
    FASFields.index = nil
end
