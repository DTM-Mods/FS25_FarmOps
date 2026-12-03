-- FOViewMap: the Map module. The map panel (FOMap) shows the game's map picture with one data layer from the game's
-- own MapOverlayGenerator; the wheel zooms, dragging moves, a click selects. Every tab's legend has three pages (the
-- first legend entry switches): the layer's legend (click an entry to hide it), the overlay switches (field borders,
-- numbers, areas, ownership tint, buildings, machines, pins, "needs attention", active work, the measure tool) and the
-- field filter (all / own / needing work / one crop; it applies to every layer). The switches and the filter are the
-- player's own settings (FOMapLayers, Settings > Modules).
--   crops / growth / farmlands   data layers; click a field for its card (teleport, plan, buy / sell land)
--   soil                         the game's soil layer, or with Precision Farming (Extra button): pH, nitrogen, soil
--                                type, yield potential, soil samples; the card orders PF's soil sampling service
--   machines                     your machines (green = helper working, blue = someone drives it)
--   pins                         the farm's shared map pins (FOShared): add at your position, rename, delete
--   objects                      your buildings, every selling point, production and animal building: list or map,
--                                details, the game's map target (GPS flag)

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps
local L = FOMapLayers

local PIN_COLORS = {"info", "accent", "good", "warn", "bad", "violet", "lime"}
local LEGEND_MAX = 18

---------------------------------------------------------------------------------------------------------------------
-- Field actions (also used by the Fields module)
---------------------------------------------------------------------------------------------------------------------

-- puts the player on the field (on foot only); closes the window
function FOFields.teleport(info, ctx)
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
function FOFields.sellLand(info, ctx)
    local farmland = info ~= nil and info.field ~= nil and info.field.farmland or nil
    if farmland == nil or FarmlandStateEvent == nil or g_client == nil or not info.isOwn then
        ctx.toast(T("map_sellUnavailable"), "bad")
        return false
    end
    local price = farmland.price or 0
    local nobody = FarmlandManager ~= nil and FarmlandManager.NO_OWNER_FARM_ID or 0
    ctx.confirm(T("map_sellConfirm", FOFields.displayName(info), F.formatMoney(price)), function()
        g_client:getServerConnection():sendEvent(FarmlandStateEvent.new(farmland.id, nobody, price))
        ctx.toast(T("ui_sent"), "good")
        return true
    end)
    return false
end

-- Precision Farming's soil sampling service for the field's farmland (asks first); nil when it isn't possible
local function soilTestAction(info)
    local test = FOPF.soilTest(info)
    if not test.ok then
        return nil
    end
    local name = FOFields.displayName(info)
    return {text = test.price ~= nil and T("map_soilTestFor", F.formatMoney(test.price)) or T("map_soilTest"), run = function(_, c)
        local question
        if test.price ~= nil then
            question = T("map_soilTestConfirm", name, test.samples or 0, F.formatMoney(test.price))
        else
            question = T("map_soilTestConfirmNoPrice", name)
        end
        c.confirm(question, function()
            if FOPF.buySoilTest(info) then
                L.invalidate()
                c.toast(T("map_soilTestSent"), "good")
            else
                c.toast(T("map_soilTestFailed"), "bad")
            end
            return true
        end)
        return false
    end}
end

-- the field card on the map: the Fields details with map actions
local function fieldCard(info, ctx, soilTab)
    local detail = FOFields.detail(info, ctx)
    if detail == nil then
        return nil
    end
    local actions = {{text = T("map_teleport"), run = function(_, c) return FOFields.teleport(info, c) end}}
    local soilTest = soilTab and soilTestAction(info) or nil
    if soilTest ~= nil then
        table.insert(actions, soilTest)
        table.insert(actions, {text = T("ui_details"), run = function(_, c) c.open("fields", "list", info.id) end})
    elseif info.notFarmed then
        table.insert(actions, FOFields.notFarmedAction(info))
        table.insert(actions, {text = T("ui_details"), run = function(_, c) c.open("fields", "list", info.id) end})
    elseif info.isOwn then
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
-- Shared parts of every map tab: legend pages, overlay switches, field filter, markers, measure tool
---------------------------------------------------------------------------------------------------------------------

local PAGES = {"legend", "overlays", "filter"}

local function nextPage(page)
    for i, p in ipairs(PAGES) do
        if p == page then
            return PAGES[i % #PAGES + 1]
        end
    end
    return PAGES[1]
end

-- the first legend entry: shows the next page
local function pageItem()
    local nxt = nextPage(L.legendPage)
    return {text = T("map_pageNext", T("map_page_" .. nxt)), color = "accent", icon = "chevron", run = function()
        L.legendPage = nxt
        return true
    end}
end

local function overlayItems(forced)
    local items = {}
    for _, toggle in ipairs(L.TOGGLES) do
        if forced[toggle.id] == nil then
            local id = toggle.id
            local on = L.isOn(id)
            table.insert(items, {text = T("map_ov_" .. id), color = toggle.color, icon = on and toggle.icon or "circle", off = not on,
                run = function()
                    L.toggle(id)
                    return true
                end})
        end
    end
    local m = L.measure
    table.insert(items, {text = m.active and T("map_measureOn") or T("map_measureOff"), color = "warn", icon = "plus",
        off = not m.active, run = function()
            L.setMeasuring(not L.measure.active)
            return true
        end})
    if m.active or #m.points > 0 then
        table.insert(items, {text = L.measureText() or T("map_measureHint"), color = "warn", icon = "info"})
        if #m.points > 0 then
            table.insert(items, {text = T("map_measureUndo"), color = "dim", icon = "back", run = function()
                L.measureUndo()
                return true
            end})
            table.insert(items, {text = T("map_measureClear"), color = "dim", icon = "cross", run = function()
                L.measureClear()
                return true
            end})
        end
    end
    return items
end

local function filterItems()
    local mode, crop = L.getFilter()
    local fields = FOFields.getAll()
    local choices = L.cropChoices()
    local items = {}
    for _, f in ipairs(L.FILTERS) do
        local fCrop = f == "crop" and (crop or (choices[1] ~= nil and choices[1].name or nil)) or nil
        if f ~= "crop" or fCrop ~= nil then
            local count = 0
            for _, info in ipairs(fields) do
                if L.matches(info, f, fCrop) then
                    count = count + 1
                end
            end
            local selected = mode == f
            table.insert(items, {text = T("map_filterCount", L.filterText(f, fCrop), count), color = selected and "accent" or "dim",
                icon = selected and "check" or "circle", off = not selected, run = function()
                    if f == "crop" and L.getFilter() == "crop" then
                        L.nextCrop()
                    end
                    L.setFilter(f)
                    return true
                end})
        end
    end
    if mode == "crop" then
        table.insert(items, {text = T("map_filterCropNext"), color = "faint", icon = "info"})
    end
    table.insert(items, {text = T("map_filterHint"), color = "faint", icon = "info"})
    return items
end

-- map markers of the objects (buildings, selling points, ...)
local function objectMarkers()
    local markers = {}
    for _, obj in ipairs(L.getObjects()) do
        table.insert(markers, {key = obj.key, x = obj.x, z = obj.z, icon = obj.icon, color = obj.color, label = obj.name, own = obj.own})
    end
    return markers
end

-- adds the overlays, the filter, the markers, the measure tool and the legend pages to a map view.
-- opts.forced = {[toggle id] = value} for switches the tab decides itself (they leave the overlay page)
local function decorate(view, opts)
    opts = opts or {}
    local map = view.map
    local forced = opts.forced or {}
    local overlays = L.getOverlays()
    for id, value in pairs(forced) do
        overlays[id] = value
    end
    map.overlays = overlays
    local fields, mode = L.filteredFields()
    map.fieldList = fields
    map.labelsAll = mode ~= "all" or map.fields == "all"
    map.veil = mode ~= "all"
    if overlays.buildings then
        map.markers = map.markers or {}
        for _, marker in ipairs(objectMarkers()) do
            table.insert(map.markers, marker)
        end
    end
    if overlays.machines then
        map.vehicles = true
    end
    if overlays.pins and map.pins == nil then
        map.pins = FOShared.getPins()
    end
    if L.measure.active then
        map.onClick = function(x, z)
            L.measureAdd(x, z)
            return true
        end
    end
    local shape = L.measureShape()
    if shape ~= nil then
        map.shapes = map.shapes or {}
        table.insert(map.shapes, shape)
    end
    local legend = {pageItem()}
    local page = L.legendPage
    local items
    if page == "overlays" then
        map.legendTitle = T("map_overlaysTitle")
        items = overlayItems(forced)
    elseif page == "filter" then
        map.legendTitle = T("map_filterTitle")
        items = filterItems()
    else
        items = map.legend or {}
    end
    for _, item in ipairs(items) do
        if #legend < LEGEND_MAX then
            table.insert(legend, item)
        end
    end
    map.legend = legend
    if L.measure.active then
        view.status = T("map_measureStatus")
    end
    return view
end

-- the "fields shown" tile
local function shownKpi(count)
    local mode, crop = L.getFilter()
    return {label = T("map_kpiShown"), value = tostring(count), sub = L.filterText(mode, crop), icon = "eye",
            color = mode == "all" and "faint" or "accent"}
end

local function zoomKpi()
    return {label = T("map_kpiZoom"), value = FOMap.getZoomText(), sub = T("map_kpiZoomSub"), color = "info", icon = "search"}
end

---------------------------------------------------------------------------------------------------------------------
-- Field layers
---------------------------------------------------------------------------------------------------------------------

local function fieldRows(fields)
    local rows = {}
    for _, info in ipairs(fields) do
        table.insert(rows, {
            key = info.id,
            fieldId = info.id,
            x = info.x, z = info.z,
            icon = info.crop ~= nil and info.crop.icon ~= nil and {file = info.crop.icon, cell = "field"} or "field",
            cells = {field = FOFields.displayName(info), crop = info.crop ~= nil and info.crop.title or "-",
                     state = info.growthText or ""},
            sort = {field = info.number},
        })
    end
    return rows
end

local function layerKpis(layer)
    local own = FOFields.getOwn()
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
        for _, info in ipairs(FOFields.getAll()) do
            if info.isOwn then ha = ha + info.areaHa end
            if info.ownerFarmId == nil or info.ownerFarmId == 0 then forSale = forSale + 1 end
        end
        kpis = {
            {label = T("fld_kpiOwned"), value = F.formatArea(ha, 1), sub = T("fld_kpiOwnedSub"), icon = "field"},
            {label = T("fld_kpiForSale"), value = tostring(forSale), sub = T("fld_kpiForSaleSub"), color = "accent", icon = "flag"},
        }
    end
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

-- the legend of a game layer: its entries switch single crops / states off and on
local function gameLegend(layer, state)
    if layer == "farmlands" then
        return farmlandLegend()
    end
    local legend = {}
    for _, entry in ipairs(FOMap.legendFor(layer, state.filter)) do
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
    return legend
end

local function fieldPick(rows)
    local inRows = {}
    for _, row in ipairs(rows) do
        inRows[row.key] = true
    end
    return function(x, z)
        local info = FOMap.fieldAt(x, z)
        if info ~= nil and inRows[info.id] then
            return info.id
        end
        return nil
    end
end

local function noFieldsSummary()
    return {title = T("map_noFields"), sub = L.filterText(L.getFilter()), icon = "eye", notes = T("map_noFieldsNotes")}
end

---------------------------------------------------------------------------------------------------------------------
-- Precision Farming layers of the soil tab
---------------------------------------------------------------------------------------------------------------------

local SOIL_LAYERS = {"game", "ph", "nitrogen", "soilType", "yield", "samples"}

local function nextSoilLayer(current)
    for i, id in ipairs(SOIL_LAYERS) do
        if id == current then
            return SOIL_LAYERS[i % #SOIL_LAYERS + 1]
        end
    end
    return SOIL_LAYERS[1]
end

-- tiles of a Precision Farming layer (own fields; the values at each field's center, samples over the field)
local function pfKpis(sub, own)
    if not FOPF.isActive() then
        return {{label = T("map_kpiPf"), value = T("ui_off"), sub = T("map_pfOffShort"), color = "faint", icon = "leaf"}}
    end
    if sub == "ph" then
        local low, sum, n = 0, 0, 0
        for _, info in ipairs(own) do
            local pf = info.pf
            if pf ~= nil and pf.ph ~= nil then
                sum, n = sum + pf.ph, n + 1
                if pf.phOptimal ~= nil and pf.ph < pf.phOptimal - 0.2 then
                    low = low + 1
                end
            end
        end
        return {{label = T("map_kpiPhAvg"), value = n > 0 and string.format("%.1f", sum / n) or "-", sub = T("map_kpiOwnFields"), icon = "drop"},
                {label = T("map_kpiPhLow"), value = tostring(low), sub = T("fld_kpiOf", #own), color = low > 0 and "warn" or "good", icon = "warn"}}
    elseif sub == "nitrogen" then
        local low, sum, n = 0, 0, 0
        for _, info in ipairs(own) do
            local pf = info.pf
            if pf ~= nil and pf.nitrogen ~= nil then
                sum, n = sum + pf.nitrogen, n + 1
                if pf.nitrogenTarget ~= nil and pf.nitrogen < pf.nitrogenTarget then
                    low = low + 1
                end
            end
        end
        return {{label = T("map_kpiNAvg"), value = n > 0 and T("map_kgN", tostring(math.floor(sum / n + 0.5))) or "-",
                 sub = T("map_kpiOwnFields"), icon = "drop"},
                {label = T("map_kpiNLow"), value = tostring(low), sub = T("fld_kpiOf", #own), color = low > 0 and "warn" or "good", icon = "warn"}}
    elseif sub == "soilType" then
        local count, ha = {}, {}
        for _, info in ipairs(own) do
            local name = info.pf ~= nil and info.pf.soilName or nil
            if name ~= nil then
                count[name] = true
                ha[name] = (ha[name] or 0) + (info.areaHa or 0)
            end
        end
        local top, topHa = nil, 0
        for name, area in pairs(ha) do
            if area > topHa then
                top, topHa = name, area
            end
        end
        return {{label = T("map_kpiMainSoil"), value = top or "-", sub = top ~= nil and F.formatArea(topHa, 1) or "", icon = "field"},
                {label = T("map_kpiSoilTypes"), value = tostring(F.count(count)), sub = T("map_kpiOwnFields"), icon = "leaf"}}
    elseif sub == "yield" then
        local sum, n, best, bestY = 0, 0, nil, 0
        for _, info in ipairs(own) do
            local y = FOPF.farmlandYield(info.farmlandId)
            if y ~= nil then
                sum, n = sum + y, n + 1
                if y > bestY then
                    best, bestY = info, y
                end
            end
        end
        return {{label = T("map_kpiYieldAvg"), value = n > 0 and F.formatPercent(sum / n) or "-", sub = T("map_kpiOwnFields"), icon = "wheat"},
                {label = T("map_kpiYieldBest"), value = best ~= nil and FOFields.displayName(best) or "-",
                 sub = best ~= nil and F.formatPercent(bestY) or "", color = "good", icon = "star"}}
    elseif sub == "samples" then
        local done, none, cost = 0, 0, 0
        for _, info in ipairs(own) do
            local s = FOPF.sampleState(info)
            if s ~= nil and s.sampled + s.lab >= 0.95 then
                done = done + 1
            elseif s ~= nil then
                none = none + 1
                local test = FOPF.soilTest(info)
                cost = cost + (test.price or 0)
            end
        end
        return {{label = T("map_kpiSampled"), value = tostring(done), sub = T("fld_kpiOf", #own), color = "good", icon = "check"},
                {label = T("map_kpiUnsampled"), value = tostring(none), sub = T("fld_kpiOf", #own), color = none > 0 and "warn" or "good", icon = "warn"},
                {label = T("map_kpiSampleCost"), value = cost > 0 and F.formatMoney(cost) or "-", sub = T("map_kpiSampleCostSub"), icon = "coins"}}
    end
    return {}
end

-- the field card on a Precision Farming layer
local function pfCard(info, ctx, sub)
    if info == nil then
        return nil
    end
    local lines = {}
    local function line(label, value, color, bar, barColor)
        table.insert(lines, {label = label, value = value, color = color, bar = bar, barColor = barColor})
    end
    local crop = info.crop
    line(T("fld_crop"), crop ~= nil and crop.title or "-")
    local pf = info.pf or FOPF.readAt(info.x, info.z, crop ~= nil and crop.name or nil)
    if pf ~= nil and pf.soilName ~= nil then
        line(T("map_pfSoilType"), pf.soilName, "info")
    end
    if info.isOwn and pf ~= nil then
        if pf.ph ~= nil then
            local ok = pf.phOptimal == nil or pf.ph >= pf.phOptimal - 0.2
            line(T("map_pfPh"), pf.phOptimal ~= nil and T("map_pfPhValue", pf.ph, pf.phOptimal) or string.format("%.1f", pf.ph),
                ok and "good" or "warn")
        end
        if pf.nitrogen ~= nil then
            local target = pf.nitrogenTarget
            local value = target ~= nil and T("map_pfNValue", math.floor(pf.nitrogen + 0.5), math.floor(target + 0.5))
                or T("map_kgN", tostring(math.floor(pf.nitrogen + 0.5)))
            line(T("map_pfN"), value, (target == nil or pf.nitrogen >= target) and "good" or "warn",
                target ~= nil and target > 0 and F.clamp(pf.nitrogen / target, 0, 1) or nil, "info")
        end
    end
    local y = FOPF.farmlandYield(info.farmlandId)
    if y ~= nil then
        line(T("map_pfYield"), F.formatPercent(y), y >= 1 and "good" or "warn")
    end
    if info.isOwn then
        local state = FOPF.sampleState(info)
        if state ~= nil then
            local text, color = FOPF.sampleText(state)
            line(T("map_pfSamples"), text, color, state.sampled + state.lab, "good")
        end
        local test = FOPF.soilTest(info)
        if test.ok and test.price ~= nil then
            line(T("map_pfTestPrice"), T("map_pfTestPriceValue", F.formatMoney(test.price), test.samples or 0), "accent")
        end
    end
    local actions = {}
    local soilTest = soilTestAction(info)
    if soilTest ~= nil then
        table.insert(actions, soilTest)
    end
    table.insert(actions, {text = T("map_teleport"), run = function(_, c) return FOFields.teleport(info, c) end})
    table.insert(actions, {text = T("ui_details"), run = function(_, c) c.open("fields", "soil", info.id) end})
    local notes = T("map_pfNote_" .. sub)
    if not info.isOwn then
        notes = notes .. "\n" .. T("map_pfNotOwn")
    end
    return {title = FOFields.displayName(info), sub = (crop ~= nil and crop.title or "-") .. "  ·  " .. F.formatArea(info.areaHa or 0, 2),
            icon = "field", badge = {text = T("map_soil_" .. sub), color = "info"}, lines = lines, notes = notes, actions = actions}
end

---------------------------------------------------------------------------------------------------------------------
-- The layer tabs
---------------------------------------------------------------------------------------------------------------------

local function buildLayer(layer)
    return function(ctx)
        local state = ctx.state
        state.filter = state.filter or {}
        local fields = L.filteredFields()
        local rows = fieldRows(fields)
        local sub = layer == "soil" and (state.soilLayer or "game") or nil
        local pfSub = sub ~= nil and sub ~= "game"
        local kpis = pfSub and pfKpis(sub, FOFields.getOwn()) or layerKpis(layer)
        if #kpis < 4 then
            table.insert(kpis, shownKpi(#rows))
        end
        table.insert(kpis, zoomKpi())
        local map = {
            layer = pfSub and "none" or layer,
            fields = layer == "farmlands" and "all" or "own",
            filter = state.filter,
            legend = gameLegend(layer, state),
            legendTitle = T("map_legend_" .. layer),
            pick = fieldPick(rows),
        }
        local view = {
            main = "map",
            kpis = kpis,
            columns = {{key = "field", title = T("fld_colField")}, {key = "crop", title = T("fld_colCrop")},
                       {key = "state", title = T("fld_colState")}},
            rows = rows,
            sort = {key = "field"},
            map = map,
            detail = function(row, c) return fieldCard(FOFields.byId(row.fieldId), c, layer == "soil") end,
            summary = #rows == 0 and noFieldsSummary() or {title = T("map_pickField"), sub = T("map_pickFieldSub"), icon = "map", notes = T("map_help")},
            status = T("map_status_" .. layer),
        }
        if layer == "soil" then
            local nxt = nextSoilLayer(sub)
            view.tabAction = {text = T("map_soilShow", T("map_soil_" .. nxt)), run = function(c)
                c.state.soilLayer = nxt
                return true
            end}
            if pfSub then
                local pfLegend = L.pfLegend(sub)
                local legend = {}
                if pfLegend.message ~= nil then
                    table.insert(legend, {text = pfLegend.message, color = "warn", icon = "warn"})
                end
                for _, entry in ipairs(pfLegend.entries) do
                    table.insert(legend, {text = entry.text, color = entry.color, icon = entry.icon})
                end
                map.legend = legend
                map.legendTitle = T("map_soil_" .. sub)
                map.pfLayer = FOPF.isActive() and sub or nil
                view.status = FOPF.isActive() and T("map_status_pf_" .. sub) or T("map_pfOff")
                view.detail = function(row, c) return pfCard(FOFields.byId(row.fieldId), c, sub) end
                if not FOPF.isActive() then
                    view.summary = {title = T("map_pfOffTitle"), icon = "leaf", notes = T("map_pfOff")}
                end
            end
        end
        return decorate(view)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Machines
---------------------------------------------------------------------------------------------------------------------

local function ownVehicles()
    local list = {}
    local farmId = F.getFarmId()
    for _, vehicle in ipairs(FOData.getVehicles()) do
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
    for _, vehicle in ipairs(ownVehicles()) do
        local x, _, z = getWorldTranslation(vehicle.rootNode)
        local ai = vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive()
        local controlled = vehicle.getIsControlled ~= nil and vehicle:getIsControlled()
        if ai then working = working + 1 end
        if controlled then driven = driven + 1 end
        local key = vehicleKey(vehicle)
        local name = vehicle.getFullName ~= nil and vehicle:getFullName() or "?"
        local distance = F.distance(px, pz, x, z)
        table.insert(rows, {
            key = key, vehicle = vehicle, x = x, z = z,
            icon = {file = F.getStoreImage(vehicle.configFileName), cell = "tractor"},
            cells = {name = name,
                     status = ai and {text = T("map_helper"), color = "good"} or (controlled and {text = T("map_driven"), color = "info"}
                         or {text = T("map_parked"), color = "faint"}),
                     distance = F.formatDistance(distance)},
            sort = {name = F.lower(name), distance = distance or 0},
        })
    end
    local view = {
        main = "map",
        kpis = {
            {label = T("map_kpiMachines"), value = tostring(#rows), sub = T("map_kpiMachinesSub"), icon = "tractor"},
            {label = T("map_kpiWorking"), value = tostring(working), sub = T("map_kpiWorkingSub"), color = "good", icon = "work"},
            {label = T("map_kpiDriven"), value = tostring(driven), sub = T("map_kpiDrivenSub"), color = "info", icon = "user"},
            zoomKpi(),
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
            pick = function(x, z) return FOMap.nearestRow(rows, x, z) end,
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
    return decorate(view, {forced = {machines = true}})
end

---------------------------------------------------------------------------------------------------------------------
-- Pins
---------------------------------------------------------------------------------------------------------------------

-- a full farm: the server would drop the pin, so say so and send nothing
local function pinsFull(ctx)
    if #FOShared.getPins(ctx.farmId) >= FOShared.MAX_PINS then
        ctx.toast(T("map_pinsFull", FOShared.MAX_PINS), "warn")
        return true
    end
    return false
end

local function addPin(ctx)
    if pinsFull(ctx) then
        return false
    end
    local x, z = F.getPlayerPosition()
    if x == nil then
        ctx.toast(T("map_noPosition"), "bad")
        return false
    end
    ctx.askText(T("map_pinName"), T("map_pinDefault", #FOShared.getPins(ctx.farmId) + 1), function(text)
        -- a pin may have come in while the name was asked
        if pinsFull(ctx) then
            return true
        end
        local ok = FOShared.request({kind = "pin", op = "add", x = x, z = z, text = text, color = "info"})
        ctx.toast(ok and T("map_pinAdded") or T("ui_notAllowed"), ok and "good" or "bad")
        return true
    end)
    return false
end

local function buildPins(ctx)
    local pins = FOShared.getPins()
    local px, pz = F.getPlayerPosition()
    local rows = {}
    for _, pin in ipairs(pins) do
        local distance = F.distance(px, pz, pin.x, pin.z)
        local field = FOMap.fieldAt(pin.x, pin.z)
        table.insert(rows, {
            key = "pin" .. tostring(pin.id), pin = pin, x = pin.x, z = pin.z,
            icon = "pin", iconColor = pin.color or "info",
            cells = {name = pin.text ~= "" and pin.text or T("map_pinNoName"),
                     field = field ~= nil and FOFields.displayName(field) or "-",
                     distance = F.formatDistance(distance)},
            sort = {name = F.lower(pin.text), distance = distance or 0},
        })
    end
    local view = {
        main = "map",
        live = false,
        kpis = {
            {label = T("map_kpiPins"), value = tostring(#pins), sub = T("map_kpiPinsSub"), icon = "pin"},
            zoomKpi(),
        },
        columns = {{key = "name", title = T("map_colPin")}, {key = "field", title = T("fld_colField")},
                   {key = "distance", title = T("map_colDistance")}},
        rows = rows,
        sort = {key = "name"},
        map = {
            layer = "none", fields = "own", pins = pins,
            legendTitle = T("map_pinsTitle"),
            legend = {{text = T("map_pinsHelp1"), color = "info", icon = "pin"}, {text = T("map_pinsHelp2"), color = "dim", icon = "pin"}},
            pick = function(x, z) return FOMap.nearestRow(rows, x, z) end,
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
                                FOShared.request({kind = "pin", op = "update", id = pin.id, text = text})
                                return true
                            end)
                        end},
                        {text = T("map_color"), run = function()
                            FOShared.request({kind = "pin", op = "update", id = pin.id, color = nextColor})
                            return true
                        end},
                        {text = T("map_delete"), run = function(_, c)
                            c.confirm(T("map_deleteConfirm", row.cells.name), function()
                                FOShared.request({kind = "pin", op = "delete", id = pin.id})
                                return true
                            end)
                        end},
                    }}
        end,
        summary = {title = T("map_pinsTitle"), icon = "pin", notes = T("map_pinsEmpty"),
                   actions = {{text = T("map_addPin"), run = function(_, c) return addPin(c) end}}},
        tabAction = {text = T("map_addPin"), run = function(c) return addPin(c) end},
    }
    return decorate(view, {forced = {pins = true}})
end

---------------------------------------------------------------------------------------------------------------------
-- Objects: buildings, selling points, productions, animal buildings
---------------------------------------------------------------------------------------------------------------------

-- where a kind of object has its own module
local OBJECT_MODULE = {sell = {"market", "stations"}, production = {"production", "plants"}, animals = {"animals", "barns"},
                       storage = {"storage", "locations"}, workshop = {"machines", "service"}}

-- the best prices a selling station pays: {{title, price}, ...} best first
local function stationPrices(station, max)
    local list = {}
    if station == nil or type(station.acceptedFillTypes) ~= "table" or station.getEffectiveFillTypePrice == nil then
        return list
    end
    for fillTypeIndex, accepted in pairs(station.acceptedFillTypes) do
        if accepted then
            local price = station:getEffectiveFillTypePrice(fillTypeIndex)
            if price ~= nil and price > 0 then
                table.insert(list, {title = F.getFillTypeTitle(fillTypeIndex), price = price})
            end
        end
    end
    F.sortBy(list, function(e) return -e.price end)
    while #list > max do
        table.remove(list)
    end
    return list
end

local function objectCard(row, ctx)
    local obj = row.object
    if obj == nil then
        return nil
    end
    local px, pz = F.getPlayerPosition()
    local distance = F.distance(px, pz, obj.x, obj.z)
    local lines = {
        {label = T("map_objKind"), value = T("map_kind_" .. obj.kind), color = obj.color},
        {label = T("map_objOwner"), value = L.ownerText(obj), color = obj.own and "good" or "text"},
        {label = T("map_colDistance"), value = distance ~= nil and (F.formatDistance(distance) .. "  " .. L.direction(px, pz, obj.x, obj.z)) or "-"},
        {label = T("map_position"), value = string.format("%d / %d", math.floor(obj.x), math.floor(obj.z))},
    }
    local placeable = obj.placeable
    if obj.kind == "animals" and placeable ~= nil and placeable.getNumOfAnimals ~= nil then
        local count = placeable:getNumOfAnimals() or 0
        local max = placeable.getMaxNumOfAnimals ~= nil and placeable:getMaxNumOfAnimals() or nil
        table.insert(lines, {label = T("map_objAnimals"), value = max ~= nil and string.format("%d / %d", count, max) or tostring(count),
            bar = max ~= nil and max > 0 and count / max or nil, barColor = "good"})
    end
    local prices = stationPrices(obj.station, 6)
    if #prices > 0 then
        table.insert(lines, {label = T("map_objBestPrices"), value = "", header = true})
        for _, p in ipairs(prices) do
            table.insert(lines, {label = p.title, value = F.formatPrice(p.price), color = "accent"})
        end
    end
    local target = L.isTarget(obj)
    local actions = {
        {text = target and T("map_targetOff") or T("map_targetOn"), enabled = L.canTarget(obj), run = function(_, c)
            local ok, isSet = L.setTarget(obj)
            if ok then
                c.toast(isSet and T("map_targetSet", obj.name) or T("map_targetRemoved"), "good")
            else
                c.toast(T("map_targetUnavailable"), "bad")
            end
            return true
        end},
        {text = T("ui_showOnMap"), run = function(_, c)
            c.state.view = "map"
            FOMap.focus(obj.x, obj.z, 5)
            return true
        end},
    }
    local module = OBJECT_MODULE[obj.kind]
    if module ~= nil and (obj.own or obj.kind == "sell") then
        table.insert(actions, {text = T("map_openModule", T("module_" .. module[1])), run = function(_, c)
            c.open(module[1], module[2])
        end})
    end
    return {title = obj.name, sub = T("map_kind_" .. obj.kind) .. "  ·  " .. L.ownerText(obj), icon = obj.icon, iconColor = obj.color,
            badge = target and {text = T("map_targetBadge"), color = "accent"} or nil,
            lines = lines, notes = T("map_kindDesc_" .. obj.kind), actions = actions}
end

local function buildObjects(ctx)
    local state = ctx.state
    state.view = state.view or "list"
    local objects = L.getObjects()
    local px, pz = F.getPlayerPosition()
    local rows = {}
    local sellCount, ownCount, nearestSell, nearestD = 0, 0, nil, nil
    for _, obj in ipairs(objects) do
        local distance = F.distance(px, pz, obj.x, obj.z)
        if obj.kind == "sell" then
            sellCount = sellCount + 1
            if distance ~= nil and (nearestD == nil or distance < nearestD) then
                nearestSell, nearestD = obj, distance
            end
        end
        if obj.own then
            ownCount = ownCount + 1
        end
        table.insert(rows, {
            key = obj.key, object = obj, x = obj.x, z = obj.z,
            icon = obj.icon, iconColor = obj.color,
            cells = {name = obj.name, kind = {text = T("map_kind_" .. obj.kind), color = obj.color}, owner = L.ownerText(obj),
                     distance = F.formatDistance(distance)},
            sort = {name = F.lower(obj.name), kind = obj.kind, distance = distance or 0},
        })
    end
    local kpis = {
        {label = T("map_kpiObjects"), value = tostring(#rows), sub = T("map_kpiObjectsSub"), icon = "map"},
        {label = T("map_kpiSellPoints"), value = tostring(sellCount), sub = T("map_kpiSellPointsSub"), color = "accent", icon = "coins"},
        {label = T("map_kpiOwnBuildings"), value = tostring(ownCount), sub = T("map_kpiOwnBuildingsSub"), color = "good", icon = "home"},
        {label = T("map_kpiNearestSell"), value = nearestSell ~= nil and nearestSell.name or "-",
         sub = nearestD ~= nil and (F.formatDistance(nearestD) .. "  " .. L.direction(px, pz, nearestSell.x, nearestSell.z)) or "",
         color = "info", icon = "flag"},
    }
    local view = {
        kpis = kpis,
        columns = {{key = "name", title = T("map_colObject")}, {key = "kind", title = T("map_colKind"), w = 170, kind = "badge"},
                   {key = "owner", title = T("map_colOwner"), w = 190}, {key = "distance", title = T("map_colDistance"), w = 120, align = "right"}},
        rows = rows,
        sort = {key = "distance"},
        empty = T("map_noObjects"),
        detail = objectCard,
        summary = {title = T("map_kpiObjects"), icon = "map", notes = T("map_objectsHelp")},
        tabAction = {text = state.view == "map" and T("map_showList") or T("map_showMap"), run = function(c)
            c.state.view = c.state.view == "map" and "list" or "map"
            return true
        end},
        status = T("map_status_objects"),
    }
    if state.view ~= "map" then
        return view
    end
    view.main = "map"
    kpis[5] = zoomKpi()
    local legend = {}
    local seen = {}
    for _, obj in ipairs(objects) do
        if not seen[obj.kind] then
            seen[obj.kind] = true
            table.insert(legend, {text = T("map_kind_" .. obj.kind), color = obj.color, icon = obj.icon})
        end
    end
    view.map = {layer = "none", fields = "own", markers = objectMarkers(), legend = legend, legendTitle = T("map_objectsLegend"),
                pick = function(x, z) return FOMap.nearestRow(rows, x, z) end}
    return decorate(view, {forced = {buildings = false}})
end

FarmOps.registerModule({
    id = "map",
    tabs = {
        {id = "crops", build = buildLayer("crops")},
        {id = "growth", build = buildLayer("growth")},
        {id = "soil", build = buildLayer("soil")},
        {id = "farmlands", build = buildLayer("farmlands")},
        {id = "machines", build = buildMachines},
        {id = "pins", build = buildPins},
        {id = "objects", build = buildObjects},
    },
})
