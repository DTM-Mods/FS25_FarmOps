-- FASViewMap: the Map module. The map panel (FASMap) shows the game's map picture with one data layer from the game's
-- own MapOverlayGenerator; the wheel zooms, dragging moves, a click selects; the legend switches single entries off.
--   crops / growth / soil / farmlands   data layers; click a field for its card (teleport, plan, buy / sell land)
--   machines                            your machines (green = helper working, blue = someone drives it)
--   pins                                the farm's shared map pins (FASShared): add at your position, rename, delete

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local PIN_COLORS = {"info", "accent", "good", "warn", "bad", "violet", "lime"}

---------------------------------------------------------------------------------------------------------------------
-- Field actions (also used by the Fields module)
---------------------------------------------------------------------------------------------------------------------

-- puts the player on the field (on foot only); closes the window
function FASFields.teleport(info, ctx)
    if info == nil or g_localPlayer == nil or g_localPlayer.teleportTo == nil then
        ctx.toast(T("map_teleportUnavailable"), "bad")
        return false
    end
    local vehicle = g_localPlayer.getCurrentVehicle ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if vehicle ~= nil then
        ctx.toast(T("map_teleportInVehicle"), "warn")
        return false
    end
    local x, z = info.x, info.z
    local field = info.field
    if field ~= nil and field.teleportNode ~= nil and getWorldTranslation ~= nil then
        local tx, _, tz = getWorldTranslation(field.teleportNode)
        x, z = tx, tz
    end
    local y = 0
    if getTerrainHeightAtWorldPos ~= nil and g_terrainNode ~= nil then
        y = getTerrainHeightAtWorldPos(g_terrainNode, x, 0, z)
    end
    g_localPlayer:teleportTo(x, y + 0.5, z)
    if ctx.screen ~= nil and ctx.screen.close ~= nil then
        ctx.screen:close()
    end
    return false
end

-- sells the farm's farmland of a field through the game's farmland event (asks first)
function FASFields.sellLand(info, ctx)
    local farmland = info ~= nil and info.field ~= nil and info.field.farmland or nil
    if farmland == nil or FarmlandStateEvent == nil or g_client == nil or not info.isOwn then
        ctx.toast(T("map_sellUnavailable"), "bad")
        return false
    end
    local price = farmland.price or 0
    local nobody = FarmlandManager ~= nil and FarmlandManager.NO_OWNER_FARM_ID or 0
    ctx.confirm(T("map_sellConfirm", FASFields.displayName(info), F.formatMoney(price)), function()
        g_client:getServerConnection():sendEvent(FarmlandStateEvent.new(farmland.id, nobody, price))
        ctx.toast(T("ui_sent"), "good")
        return true
    end)
    return false
end

-- the field card on the map: the Fields details with map actions
local function fieldCard(info, ctx)
    local detail = FASFields.detail(info, ctx)
    if detail == nil then
        return nil
    end
    local actions = {{text = T("map_teleport"), run = function(_, c) return FASFields.teleport(info, c) end}}
    if info.isOwn then
        table.insert(actions, {text = T("fld_planCrop"), run = function(_, c) c.open("plan", "plan", info.id) end})
        table.insert(actions, {text = T("ui_details"), run = function(_, c) c.open("fields", "list", info.id) end})
    elseif info.ownerFarmId == nil or info.ownerFarmId == 0 then
        local price = info.field ~= nil and info.field.farmland ~= nil and info.field.farmland.price or nil
        table.insert(actions, {text = price ~= nil and T("map_buyFor", F.formatMoney(price)) or T("fld_buy"),
            run = function(_, c) c.open("fields", "farmlands", info.id) end})
    end
    detail.actions = actions
    return detail
end

---------------------------------------------------------------------------------------------------------------------
-- Field layers
---------------------------------------------------------------------------------------------------------------------

local function fieldRows(includeAll)
    local rows = {}
    for _, info in ipairs(FASFields.getAll()) do
        if info.isOwn or includeAll then
            table.insert(rows, {
                key = info.id,
                fieldId = info.id,
                icon = info.crop ~= nil and info.crop.icon ~= nil and {file = info.crop.icon, cell = "field"} or "field",
                cells = {field = FASFields.displayName(info), crop = info.crop ~= nil and info.crop.title or "-",
                         state = info.growthText or ""},
                sort = {field = info.number},
            })
        end
    end
    return rows
end

local function layerKpis(layer)
    local own = FASFields.getOwn()
    local kpis = {}
    if layer == "crops" then
        local crops, area = {}, {}
        for _, info in ipairs(own) do
            if info.crop ~= nil then
                crops[info.crop.title] = true
                area[info.crop.title] = (area[info.crop.title] or 0) + info.areaHa
            end
        end
        local top, topHa = nil, 0
        for title, ha in pairs(area) do
            if ha > topHa then
                top, topHa = title, ha
            end
        end
        kpis = {
            {label = T("map_kpiCrops"), value = tostring(F.count(crops)), sub = T("map_kpiCropsSub"), icon = "leaf"},
            {label = T("map_kpiTopCrop"), value = top or "-", sub = top ~= nil and F.formatArea(topHa, 1) or "", color = "good", icon = "wheat"},
        }
    elseif layer == "growth" then
        local ready, growing, empty = 0, 0, 0
        for _, info in ipairs(own) do
            if info.growthKind == "ready" or info.growthKind == "prepare" then ready = ready + 1
            elseif info.growthKind == "growing" then growing = growing + 1
            elseif info.crop == nil then empty = empty + 1 end
        end
        kpis = {
            {label = T("fld_kpiReady"), value = tostring(ready), sub = T("fld_kpiOf", #own), color = "accent", icon = "wheat"},
            {label = T("fld_kpiGrowing"), value = tostring(growing), sub = T("fld_kpiOf", #own), color = "good", icon = "leaf"},
            {label = T("map_kpiEmpty"), value = tostring(empty), sub = T("fld_kpiOf", #own), color = "faint", icon = "field"},
        }
    elseif layer == "soil" then
        local lime, weeds, fert = 0, 0, 0
        for _, info in ipairs(own) do
            if info.needsLime then lime = lime + 1 end
            if info.hasWeeds then weeds = weeds + 1 end
            if info.sprayMax ~= nil and info.spray < info.sprayMax then fert = fert + 1 end
        end
        kpis = {
            {label = T("fld_kpiLime"), value = tostring(lime), sub = T("fld_kpiOf", #own), color = lime > 0 and "warn" or "good", icon = "drop"},
            {label = T("fld_kpiWeeds"), value = tostring(weeds), sub = T("fld_kpiOf", #own), color = weeds > 0 and "warn" or "good", icon = "leaf"},
            {label = T("map_kpiFert"), value = tostring(fert), sub = T("fld_kpiOf", #own), color = fert > 0 and "info" or "good", icon = "drop"},
        }
    elseif layer == "farmlands" then
        local ha, forSale = 0, 0
        for _, info in ipairs(FASFields.getAll()) do
            if info.isOwn then ha = ha + info.areaHa end
            if info.ownerFarmId == nil or info.ownerFarmId == 0 then forSale = forSale + 1 end
        end
        kpis = {
            {label = T("fld_kpiOwned"), value = F.formatArea(ha, 1), sub = T("fld_kpiOwnedSub"), icon = "field"},
            {label = T("fld_kpiForSale"), value = tostring(forSale), sub = T("fld_kpiForSaleSub"), color = "accent", icon = "flag"},
        }
    end
    table.insert(kpis, {label = T("map_kpiZoom"), value = FASMap.getZoomText(), sub = T("map_kpiZoomSub"), color = "info", icon = "search"})
    return kpis
end

local function farmlandLegend()
    local legend = {}
    local farmId = F.getFarmId()
    for _, farm in ipairs(g_farmManager ~= nil and g_farmManager.getFarms ~= nil and g_farmManager:getFarms() or {}) do
        if farm.farmId ~= nil and farm.farmId > 0 and farm.getColor ~= nil then
            local c = farm:getColor()
            table.insert(legend, {text = (farm.name or T("ui_farmN", farm.farmId)) .. (farm.farmId == farmId and "  (" .. T("fld_ownerYou") .. ")" or ""),
                                  color = {c[1], c[2], c[3]}})
        end
    end
    table.insert(legend, {text = T("ui_forSale"), color = "faint"})
    return legend
end

local function buildLayer(layer)
    return function(ctx)
        local state = ctx.state
        state.filter = state.filter or {}
        local legend = {}
        if layer == "farmlands" then
            legend = farmlandLegend()
        else
            for _, entry in ipairs(FASMap.legendFor(layer, state.filter)) do
                local key = entry.key
                table.insert(legend, {text = entry.text, color = entry.color, off = entry.off, run = function(c)
                    if c.state.filter[key] == false then
                        c.state.filter[key] = nil
                    else
                        c.state.filter[key] = false
                    end
                    return true
                end})
            end
        end
        return {
            main = "map",
            kpis = layerKpis(layer),
            columns = {{key = "field", title = T("fld_colField")}, {key = "crop", title = T("fld_colCrop")},
                       {key = "state", title = T("fld_colState")}},
            rows = fieldRows(layer == "farmlands"),
            sort = {key = "field"},
            map = {
                layer = layer,
                fields = layer == "farmlands" and "all" or "own",
                filter = state.filter,
                legend = legend,
                legendTitle = T("map_legend_" .. layer),
                pick = function(x, z)
                    local info = FASMap.fieldAt(x, z)
                    return info ~= nil and info.id or nil
                end,
            },
            detail = function(row, c) return fieldCard(FASFields.byId(row.fieldId), c) end,
            summary = {title = T("map_pickField"), sub = T("map_pickFieldSub"), icon = "map", notes = T("map_help")},
            status = T("map_status_" .. layer),
        }
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Machines
---------------------------------------------------------------------------------------------------------------------

local function ownVehicles()
    local list = {}
    local farmId = F.getFarmId()
    for _, vehicle in ipairs(FASData.getVehicles()) do
        if vehicle.rootNode ~= nil and vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() == farmId
            and vehicle.spec_pallet == nil and (vehicle.getAttacherVehicle == nil or vehicle:getAttacherVehicle() == nil) then
            table.insert(list, vehicle)
        end
    end
    return list
end

local function vehicleKey(vehicle)
    if vehicle.getUniqueId ~= nil then
        local id = vehicle:getUniqueId()
        if id ~= nil then
            return "v" .. tostring(id)
        end
    end
    return "v" .. tostring(vehicle.id or vehicle.rootNode)
end

local function buildMachines(ctx)
    local rows = {}
    local px, pz = F.getPlayerPosition()
    local working, driven = 0, 0
    local byKey = {}
    for _, vehicle in ipairs(ownVehicles()) do
        local x, _, z = getWorldTranslation(vehicle.rootNode)
        local ai = vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive()
        local controlled = vehicle.getIsControlled ~= nil and vehicle:getIsControlled()
        if ai then working = working + 1 end
        if controlled then driven = driven + 1 end
        local key = vehicleKey(vehicle)
        local name = vehicle.getFullName ~= nil and vehicle:getFullName() or "?"
        local distance = F.distance(px, pz, x, z)
        local row = {
            key = key, vehicle = vehicle, x = x, z = z,
            icon = {file = F.getStoreImage(vehicle.configFileName), cell = "tractor"},
            cells = {name = name,
                     status = ai and {text = T("map_helper"), color = "good"} or (controlled and {text = T("map_driven"), color = "info"}
                         or {text = T("map_parked"), color = "faint"}),
                     distance = F.formatDistance(distance)},
            sort = {name = F.lower(name), distance = distance or 0},
        }
        byKey[key] = row
        table.insert(rows, row)
    end
    return {
        main = "map",
        kpis = {
            {label = T("map_kpiMachines"), value = tostring(#rows), sub = T("map_kpiMachinesSub"), icon = "tractor"},
            {label = T("map_kpiWorking"), value = tostring(working), sub = T("map_kpiWorkingSub"), color = "good", icon = "work"},
            {label = T("map_kpiDriven"), value = tostring(driven), sub = T("map_kpiDrivenSub"), color = "info", icon = "user"},
            {label = T("map_kpiZoom"), value = FASMap.getZoomText(), sub = T("map_kpiZoomSub"), color = "info", icon = "search"},
        },
        columns = {{key = "name", title = T("map_colMachine")}, {key = "status", title = T("fld_colState")},
                   {key = "distance", title = T("map_colDistance")}},
        rows = rows,
        sort = {key = "distance"},
        map = {
            layer = "none", fields = "own", vehicles = true,
            legendTitle = T("ui_legend"),
            legend = {{text = T("map_helper"), color = "good", icon = "circle"}, {text = T("map_driven"), color = "info", icon = "circle"},
                      {text = T("map_parked"), color = "dim", icon = "circle"}, {text = T("map_you"), color = "text", icon = "circle"}},
            pick = function(x, z)
                local best, bestD = nil, 60 / FASMap.getZoom() + 15
                for _, row in ipairs(rows) do
                    local d = F.distance(x, z, row.x, row.z)
                    if d ~= nil and d < bestD then
                        best, bestD = row.key, d
                    end
                end
                return best
            end,
        },
        detail = function(row)
            local vehicle = row.vehicle
            local lines = {{label = T("fld_colState"), value = row.cells.status.text, color = row.cells.status.color},
                           {label = T("map_colDistance"), value = row.cells.distance}}
            if vehicle.getDamageAmount ~= nil then
                local damage = vehicle:getDamageAmount() or 0
                table.insert(lines, {label = T("map_damage"), value = F.formatPercent(damage), bar = damage,
                                     color = damage > 0.5 and "bad" or (damage > 0.25 and "warn" or "good")})
            end
            return {title = row.cells.name, sub = T("module_machines"), image = F.getStoreImage(vehicle.configFileName),
                    icon = "tractor", lines = lines,
                    actions = {{text = T("ui_details"), run = function(_, c) c.open("machines", "fleet", row.key) end}}}
        end,
        summary = {title = T("map_pickMachine"), icon = "tractor", notes = T("map_help")},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- Pins
---------------------------------------------------------------------------------------------------------------------

local function addPin(ctx)
    local x, z = F.getPlayerPosition()
    if x == nil then
        ctx.toast(T("map_noPosition"), "bad")
        return false
    end
    ctx.askText(T("map_pinName"), T("map_pinDefault", #FASShared.getPins() + 1), function(text)
        local ok = FASShared.request({kind = "pin", op = "add", x = x, z = z, text = text, color = "info"})
        ctx.toast(ok and T("map_pinAdded") or T("ui_notAllowed"), ok and "good" or "bad")
        return true
    end)
    return false
end

local function buildPins(ctx)
    local pins = FASShared.getPins()
    local px, pz = F.getPlayerPosition()
    local rows = {}
    for _, pin in ipairs(pins) do
        local distance = F.distance(px, pz, pin.x, pin.z)
        local field = FASMap.fieldAt(pin.x, pin.z)
        table.insert(rows, {
            key = "pin" .. tostring(pin.id), pin = pin, x = pin.x, z = pin.z,
            icon = "pin", iconColor = pin.color or "info",
            cells = {name = pin.text ~= "" and pin.text or T("map_pinNoName"),
                     field = field ~= nil and FASFields.displayName(field) or "-",
                     distance = F.formatDistance(distance)},
            sort = {name = F.lower(pin.text), distance = distance or 0},
        })
    end
    return {
        main = "map",
        live = false,
        kpis = {
            {label = T("map_kpiPins"), value = tostring(#pins), sub = T("map_kpiPinsSub"), icon = "pin"},
            {label = T("map_kpiZoom"), value = FASMap.getZoomText(), sub = T("map_kpiZoomSub"), color = "info", icon = "search"},
        },
        columns = {{key = "name", title = T("map_colPin")}, {key = "field", title = T("fld_colField")},
                   {key = "distance", title = T("map_colDistance")}},
        rows = rows,
        sort = {key = "name"},
        map = {
            layer = "none", fields = "own", pins = pins,
            legendTitle = T("map_pinsTitle"),
            legend = {{text = T("map_pinsHelp1"), color = "info", icon = "pin"}, {text = T("map_pinsHelp2"), color = "dim", icon = "pin"}},
            pick = function(x, z)
                local best, bestD = nil, 60 / FASMap.getZoom() + 15
                for _, row in ipairs(rows) do
                    local d = F.distance(x, z, row.x, row.z)
                    if d ~= nil and d < bestD then
                        best, bestD = row.key, d
                    end
                end
                return best
            end,
        },
        detail = function(row)
            local pin = row.pin
            local nextColor = PIN_COLORS[1]
            for i, color in ipairs(PIN_COLORS) do
                if color == pin.color then
                    nextColor = PIN_COLORS[i % #PIN_COLORS + 1]
                end
            end
            return {title = row.cells.name, sub = T("map_pinSub", row.cells.field), icon = "pin", iconColor = pin.color,
                    lines = {{label = T("map_colDistance"), value = row.cells.distance},
                             {label = T("map_position"), value = string.format("%d / %d", math.floor(pin.x), math.floor(pin.z))}},
                    notes = T("map_pinNote"),
                    actions = {
                        {text = T("map_rename"), run = function(_, c)
                            c.askText(T("map_pinName"), pin.text, function(text)
                                FASShared.request({kind = "pin", op = "update", id = pin.id, text = text})
                                return true
                            end)
                        end},
                        {text = T("map_color"), run = function()
                            FASShared.request({kind = "pin", op = "update", id = pin.id, color = nextColor})
                            return true
                        end},
                        {text = T("map_delete"), run = function(_, c)
                            c.confirm(T("map_deleteConfirm", row.cells.name), function()
                                FASShared.request({kind = "pin", op = "delete", id = pin.id})
                                return true
                            end)
                        end},
                    }}
        end,
        summary = {title = T("map_pinsTitle"), icon = "pin", notes = T("map_pinsEmpty"),
                   actions = {{text = T("map_addPin"), run = function(_, c) return addPin(c) end}}},
        tabAction = {text = T("map_addPin"), run = function(c) return addPin(c) end},
    }
end

FarmAssist.registerModule({
    id = "map",
    tabs = {
        {id = "crops", build = buildLayer("crops")},
        {id = "growth", build = buildLayer("growth")},
        {id = "soil", build = buildLayer("soil")},
        {id = "farmlands", build = buildLayer("farmlands")},
        {id = "machines", build = buildMachines},
        {id = "pins", build = buildPins},
    },
})
