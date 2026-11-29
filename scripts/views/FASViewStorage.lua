-- FASViewStorage: the Storage module.
--   goods      every fill type the farm holds (silos, extensions, productions, animal buildings, bunker silos, object
--              storages, pallets, bales): amount, value at the best price, number of places, where
--   locations  every storage place with its used / capacity bar and its top goods (bunker silos too)
--   bunkers    bunker silos: filling / fermenting / ready / open, fill level, compaction, fermentation
--   objects    pallets, big bags and bales (loose and inside object storages): count and amount per fill type
-- Data: FASStorage (scripts/data/FASStorage.lua). Read-only.

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local PLACE_FILTERS = {"all", "silos", "productions", "animals", "other"}

local function fillIcon(fillTypeIndex, cell)
    local file = F.getFillTypeIcon(fillTypeIndex)
    if file ~= nil then
        return {file = file, cell = cell or "silo"}
    end
    return cell or "silo"
end

local function kindText(kind)
    return T("store_kind_" .. kind)
end

local function stateBadge(state)
    return {text = T("store_state_" .. state), color = FASStorage.STATE_COLOR[state] or "dim"}
end

local function topGoods(list, max)
    local parts = {}
    for i = 1, math.min(#list, max or 3) do
        table.insert(parts, list[i].title .. " " .. F.formatVolumeShort(list[i].liters))
    end
    if #list > (max or 3) then
        table.insert(parts, "+" .. (#list - (max or 3)))
    end
    return table.concat(parts, ", ")
end

local function whereText(good)
    local parts = {}
    for _, source in ipairs(FASStorage.SOURCES) do
        local liters = good.sources[source]
        if liters ~= nil and liters > 0 then
            table.insert(parts, T("store_src_" .. source) .. " " .. F.formatVolumeShort(liters))
        end
    end
    return table.concat(parts, "  ·  ")
end

local function fillBar(location)
    if location.unit == "objects" then
        return {value = location.fraction, text = T("store_objectsOf", location.count or 0, location.objectCapacity or 0),
                color = F.levelColor(location.fraction, true)}
    end
    if location.capacity <= 0 then
        return {value = 0, text = F.formatVolumeShort(location.used), color = "dim"}
    end
    local color = F.levelColor(location.fullest >= FASStorage.FULL_SHARE and 1 or location.fraction, true)
    return {value = location.fraction, text = F.formatPercent(location.fraction) .. "  ·  " .. F.formatVolumeShort(location.used),
            color = color}
end

local function placePasses(kind, filter)
    if filter == "silos" then
        return kind == "silo" or kind == "extension"
    elseif filter == "productions" then
        return kind == "production" or kind == "factory"
    elseif filter == "animals" then
        return kind == "animals"
    elseif filter == "other" then
        return kind == "bunker" or kind == "shed"
    end
    return true
end

local function siloTotals(data)
    local used, capacity, nearlyFull, silos = 0, 0, 0, 0
    for _, location in ipairs(data.locations) do
        if FASStorage.isSilo(location) then
            silos = silos + 1
            used = used + location.used
            capacity = capacity + location.capacity
            if location.capacity > 0 and location.fullest >= FASStorage.FULL_SHARE then
                nearlyFull = nearlyFull + 1
            end
        end
    end
    return used, capacity, nearlyFull, silos
end

local function hoursText(hours)
    if hours == nil then
        return "-"
    end
    if hours >= 48 then
        return T("store_days", F.formatNumber(hours / 24, 1))
    end
    return F.formatHours(hours)
end

---------------------------------------------------------------------------------------------------------------------
-- Details
---------------------------------------------------------------------------------------------------------------------

local function goodDetail(good)
    if good == nil then
        return nil
    end
    local lines = {
        {label = T("store_amount"), value = F.formatVolume(good.liters)},
        {label = T("store_value"), value = F.formatMoney(good.value), color = "accent"},
        {label = T("store_price"), value = F.formatPrice(good.price)},
    }
    if FASMarket ~= nil and FASMarket.getBestStation ~= nil then
        local best = FASMarket.getBestStation(good.fillTypeIndex)
        if best ~= nil and best.name ~= nil then
            table.insert(lines, {label = T("store_bestAt"), value = tostring(best.name), color = "good"})
        end
    end
    table.insert(lines, {label = T("store_where"), value = T("store_places", good.places), header = true})
    for _, source in ipairs(FASStorage.SOURCES) do
        local liters = good.sources[source]
        if liters ~= nil and liters > 0 then
            table.insert(lines, {label = T("store_src_" .. source), value = F.formatVolume(liters),
                                 bar = good.liters > 0 and liters / good.liters or 0, barColor = "info"})
        end
    end
    local notes = {}
    for i = 1, math.min(#good.where, 4) do
        local w = good.where[i]
        table.insert(notes, w.name .. ": " .. F.formatVolume(w.liters))
    end
    if #good.where > 4 then
        table.insert(notes, T("store_morePlaces", #good.where - 4))
    end
    local actions = {}
    local first = good.where[1]
    if first ~= nil then
        table.insert(actions, {text = T("store_showPlace"), run = function(_, c) c.open("storage", first.tab or "locations", first.key) end})
    end
    if (good.sources.pallets or 0) > 0 or (good.sources.bales or 0) > 0 then
        table.insert(actions, {text = T("store_showObjects"), run = function(_, c) c.open("storage", "objects") end})
    end
    table.insert(actions, {text = T("store_showMarket"), run = function(_, c) c.open("market", "prices") end})
    return {
        title = good.title,
        sub = T("store_goodSub", F.formatVolumeShort(good.liters), F.formatMoney(good.value)),
        image = F.getFillTypeIcon(good.fillTypeIndex),
        icon = "silo",
        lines = lines,
        notes = #notes > 0 and table.concat(notes, "\n") or T("store_noteGood"),
        actions = actions,
    }
end

local function locationDetail(location)
    if location == nil then
        return nil
    end
    local lines = {}
    if location.unit == "objects" then
        table.insert(lines, {label = T("store_used"), value = T("store_objectsOf", location.count or 0, location.objectCapacity or 0),
                             bar = location.fraction, barColor = F.levelColor(location.fraction, true)})
        table.insert(lines, {label = T("store_amount"), value = F.formatVolume(location.used)})
    else
        table.insert(lines, {label = T("store_used"), value = F.formatPercent(location.fraction), bar = location.fraction,
                             barColor = F.levelColor(location.fraction, true)})
        table.insert(lines, {label = T("store_amount"), value = F.formatVolume(location.used)})
        table.insert(lines, {label = T("store_capacity"), value = F.formatVolume(location.capacity)})
        table.insert(lines, {label = T("store_free"), value = F.formatVolume(math.max(location.capacity - location.used, 0))})
    end
    table.insert(lines, {label = T("store_value"), value = F.formatMoney(location.value), color = "accent"})
    table.insert(lines, {label = T("store_contents"), value = tostring(#location.list), header = true})
    for _, good in ipairs(location.list) do
        if #lines >= 13 then
            break
        end
        local cap = good.capacity
        local fraction = cap ~= nil and cap > 0 and F.clamp(good.liters / cap, 0, 1) or nil
        table.insert(lines, {label = good.title, value = F.formatVolumeShort(good.liters), bar = fraction,
                             barColor = fraction ~= nil and F.levelColor(fraction, true) or nil})
    end
    local notes
    if FASStorage.isSilo(location) and location.capacity > 0 and location.fullest >= FASStorage.FULL_SHARE then
        notes = T("store_noteFull")
    elseif #location.list == 0 then
        notes = T("store_noteEmpty")
    end
    local actions = {}
    if location.list[1] ~= nil then
        table.insert(actions, {text = T("store_showGood"), run = function(_, c) c.open("storage", "goods", tostring(location.list[1].fillTypeIndex)) end})
    end
    if location.kind == "production" then
        local rowKey
        if FASProduction ~= nil and FASProduction.plantKeyOf ~= nil and location.placeable ~= nil and location.list[1] ~= nil then
            rowKey = FASProduction.plantKeyOf(location.placeable) .. "/" .. tostring(location.list[1].fillTypeIndex)
        end
        table.insert(actions, {text = T("store_showProduction"), run = function(_, c) c.open("production", "stock", rowKey) end})
    elseif location.kind == "animals" then
        table.insert(actions, {text = T("store_showAnimals"), run = function(_, c) c.open("animals", "barns") end})
    end
    return {
        title = location.name,
        sub = kindText(location.kind),
        image = location.image,
        icon = FASStorage.KIND_ICON[location.kind] or "silo",
        badge = location.unit == "l" and location.capacity > 0
            and {text = F.formatPercent(location.fraction), color = F.levelColor(location.fraction, true)} or nil,
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function bunkerDetail(bunker)
    if bunker == nil then
        return nil
    end
    local lines = {
        {label = T("store_state"), value = T("store_state_" .. bunker.state), color = FASStorage.STATE_COLOR[bunker.state]},
        {label = T("store_amount"), value = F.formatVolume(bunker.fillLevel)},
        {label = T("store_contents"), value = bunker.fillLevel > 0.5 and F.getFillTypeTitle(bunker.fillTypeIndex) or "-"},
        {label = T("store_compaction"), value = F.formatPercent(bunker.compacted), bar = bunker.compacted,
         barColor = bunker.compacted >= 1 and "good" or "accent"},
        {label = T("store_fermentation"), value = F.formatPercent(bunker.fermented), bar = bunker.fermented,
         barColor = bunker.fermented >= 1 and "good" or "info"},
    }
    if bunker.hoursLeft ~= nil then
        table.insert(lines, {label = T("store_readyIn"), value = hoursText(bunker.hoursLeft), color = "info"})
    end
    table.insert(lines, {label = T("store_value"), value = F.formatMoney(bunker.value), color = "accent"})
    table.insert(lines, {label = T("store_makes"), value = T("store_makesLine", F.getFillTypeTitle(bunker.inputFillType),
                                                              F.getFillTypeTitle(bunker.outputFillType))})
    local note
    if bunker.state == "filling" then
        note = bunker.canClose and T("store_note_canClose") or T("store_note_filling")
    elseif bunker.state == "fermenting" then
        note = T("store_note_fermenting", hoursText(bunker.hoursLeft))
    else
        note = T("store_note_" .. bunker.state)
    end
    return {
        title = bunker.name,
        sub = kindText("bunker"),
        image = bunker.image,
        icon = "silo",
        badge = stateBadge(bunker.state),
        lines = lines,
        notes = note,
        actions = {{text = T("store_showPlaces"), run = function(_, c) c.open("storage", "locations", bunker.key) end}},
    }
end

local function groupDetail(group)
    if group == nil then
        return nil
    end
    local lines = {
        {label = T("store_count"), value = tostring(group.count)},
        {label = T("store_amount"), value = F.formatVolume(group.liters)},
        {label = T("store_average"), value = group.count > 0 and F.formatVolume(group.liters / group.count) or "-"},
        {label = T("store_value"), value = F.formatMoney(group.value), color = "accent"},
    }
    if group.kind == "bale" then
        table.insert(lines, {label = T("store_round"), value = tostring(group.round)})
        table.insert(lines, {label = T("store_square"), value = tostring(group.square)})
        table.insert(lines, {label = T("store_wrapped"), value = tostring(group.wrapped)})
        if group.fermenting > 0 then
            local avg = group.fermentSum / group.fermenting
            table.insert(lines, {label = T("store_fermentingBales", group.fermenting), value = F.formatPercent(avg), bar = avg, barColor = "info"})
        end
    end
    local note
    if group.kind == "stored" then
        note = T("store_noteStored")
    elseif group.kind == "bale" and group.fermenting > 0 then
        note = T("store_noteFerment")
    end
    return {
        title = group.title,
        sub = T("store_obj_" .. group.kind),
        image = F.getFillTypeIcon(group.fillTypeIndex),
        icon = group.kind == "bale" and "bale" or "box",
        lines = lines,
        notes = note,
        actions = {{text = T("store_showGood"), run = function(_, c) c.open("storage", "goods", tostring(group.fillTypeIndex)) end}},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- goods
---------------------------------------------------------------------------------------------------------------------

local function buildGoods(ctx)
    local data = FASStorage.collect()
    local rows = {}
    local total, places = 0, 0
    for _, good in ipairs(data.goods) do
        total = total + good.value
        table.insert(rows, {
            key = good.key,
            icon = fillIcon(good.fillTypeIndex),
            cells = {
                good = good.title,
                liters = F.formatVolumeShort(good.liters),
                value = {text = F.formatMoney(good.value), color = "accent"},
                price = F.formatPrice(good.price),
                places = tostring(good.places),
                where = {text = whereText(good), color = "dim"},
            },
            sort = {good = F.lower(good.title), liters = good.liters, value = good.value, price = good.price, places = good.places},
        })
    end
    places = #data.locations + #data.bunkers
    local used, capacity, _, silos = siloTotals(data)
    local fill = capacity > 0 and F.clamp(used / capacity, 0, 1) or 0
    local ready = 0
    for _, bunker in ipairs(data.bunkers) do
        if bunker.state == "ready" then
            ready = ready + 1
        end
    end
    return {
        kpis = {
            {label = T("store_kpiValue"), value = F.formatMoney(total), sub = T("store_kpiValueSub"), color = "accent", icon = "coins"},
            {label = T("store_kpiGoods"), value = tostring(#data.goods), sub = T("store_kpiGoodsSub", places), icon = "box"},
            {label = T("store_kpiSilos"), value = F.formatPercent(fill), sub = T("store_kpiSilosSub", silos, F.formatVolumeShort(capacity)),
             color = F.levelColor(fill, true), icon = "silo", progress = fill},
            {label = T("store_kpiObjects"), value = tostring(data.pallets + data.bales),
             sub = T("store_kpiObjectsSub", data.pallets, data.bales), icon = "bale"},
            {label = T("store_kpiReady"), value = tostring(ready), sub = T("store_kpiReadySub", #data.bunkers),
             color = ready > 0 and "good" or "faint", icon = "check"},
        },
        columns = {
            {key = "good", title = T("store_colGood"), w = 180},
            {key = "liters", title = T("store_colAmount"), w = 110, align = "right"},
            {key = "value", title = T("store_colValue"), w = 120, align = "right"},
            {key = "price", title = T("store_colPrice"), w = 120, align = "right"},
            {key = "places", title = T("store_colPlaces"), w = 70, align = "right"},
            {key = "where", title = T("store_colWhere")},
        },
        rows = rows,
        sort = {key = "value", desc = true},
        empty = T("store_noGoods"),
        detail = function(row) return goodDetail(FASStorage.goodByKey(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- locations
---------------------------------------------------------------------------------------------------------------------

local function buildLocations(ctx)
    local data = FASStorage.collect()
    ctx.state.filter = ctx.state.filter or 1
    local filter = PLACE_FILTERS[ctx.state.filter] or "all"
    local rows = {}
    local value = 0
    for _, location in ipairs(data.locations) do
        value = value + location.value
        if placePasses(location.kind, filter) then
            local free
            if location.unit == "objects" then
                free = tostring(math.max((location.objectCapacity or 0) - (location.count or 0), 0))
            else
                free = location.capacity > 0 and F.formatVolumeShort(math.max(location.capacity - location.used, 0)) or "-"
            end
            table.insert(rows, {
                key = location.key,
                icon = location.image ~= nil and {file = location.image, cell = FASStorage.KIND_ICON[location.kind] or "silo"}
                    or (FASStorage.KIND_ICON[location.kind] or "silo"),
                cells = {
                    place = location.name,
                    kind = {text = kindText(location.kind), color = "dim"},
                    fill = fillBar(location),
                    free = free,
                    top = #location.list > 0 and topGoods(location.list, 3) or {text = T("store_emptyPlace"), color = "faint"},
                    value = F.formatMoney(location.value),
                },
                sort = {place = F.lower(location.name), kind = location.kind, fill = location.fraction,
                        free = math.max(location.capacity - location.used, 0), value = location.value},
            })
        end
    end
    if placePasses("bunker", filter) then
        for _, bunker in ipairs(data.bunkers) do
            value = value + bunker.value
            table.insert(rows, {
                key = bunker.key,
                icon = "silo",
                cells = {
                    place = bunker.name,
                    kind = {text = kindText("bunker"), color = "dim"},
                    fill = {value = bunker.state == "fermenting" and bunker.fermented or bunker.compacted,
                            text = T("store_state_" .. bunker.state), color = FASStorage.STATE_COLOR[bunker.state]},
                    free = "-",
                    top = bunker.fillLevel > 0.5 and (F.getFillTypeTitle(bunker.fillTypeIndex) .. " " .. F.formatVolumeShort(bunker.fillLevel))
                        or {text = T("store_emptyPlace"), color = "faint"},
                    value = F.formatMoney(bunker.value),
                },
                sort = {place = F.lower(bunker.name), kind = "bunker", fill = 0, free = 0, value = bunker.value},
            })
        end
    elseif filter ~= "all" then
        for _, bunker in ipairs(data.bunkers) do
            value = value + bunker.value
        end
    end
    local used, _, nearlyFull, silos = siloTotals(data)
    local allUsed, allCapacity = 0, 0
    for _, location in ipairs(data.locations) do
        if location.unit == "l" then
            allUsed = allUsed + location.used
            allCapacity = allCapacity + location.capacity
        end
    end
    local fill = allCapacity > 0 and F.clamp(allUsed / allCapacity, 0, 1) or 0
    return {
        kpis = {
            {label = T("store_kpiPlaces"), value = tostring(#data.locations + #data.bunkers), sub = T("store_kpiPlacesSub", silos), icon = "silo"},
            {label = T("store_kpiCapacity"), value = F.formatVolumeShort(allCapacity), sub = T("store_kpiCapacitySub"), icon = "box"},
            {label = T("store_kpiUsed"), value = F.formatPercent(fill), sub = T("store_kpiUsedSub", F.formatVolumeShort(math.max(allCapacity - allUsed, 0))),
             color = F.levelColor(fill, true), icon = "up", progress = fill},
            {label = T("store_kpiNearlyFull"), value = tostring(nearlyFull), sub = T("store_kpiNearlyFullSub", F.formatPercent(FASStorage.FULL_SHARE)),
             color = nearlyFull > 0 and "warn" or "good", icon = "warn"},
            {label = T("store_kpiValue"), value = F.formatMoney(value), sub = T("store_kpiSiloValueSub", F.formatVolumeShort(used)),
             color = "accent", icon = "coins"},
        },
        columns = {
            {key = "place", title = T("store_colPlace"), w = 190},
            {key = "kind", title = T("store_colKind"), w = 130},
            {key = "fill", title = T("store_colFill"), w = 200, kind = "bar"},
            {key = "free", title = T("store_colFree"), w = 90, align = "right"},
            {key = "top", title = T("store_colTop")},
            {key = "value", title = T("store_colValue"), w = 110, align = "right"},
        },
        rows = rows,
        sort = {key = "place"},
        empty = (#data.locations + #data.bunkers) == 0 and T("store_noPlaces") or T("store_noMatch"),
        detail = function(row)
            local bunker = FASStorage.bunkerByKey(row.key)
            if bunker ~= nil then
                return bunkerDetail(bunker)
            end
            return locationDetail(FASStorage.locationByKey(row.key))
        end,
        tabAction = {text = T("ui_filter", T("store_filter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #PLACE_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- bunkers
---------------------------------------------------------------------------------------------------------------------

local function buildBunkers(ctx)
    local data = FASStorage.collect()
    local rows = {}
    local count = {ready = 0, fermenting = 0, filling = 0, emptying = 0, empty = 0}
    local nextReady, canClose, liters, value = nil, 0, 0, 0
    for _, bunker in ipairs(data.bunkers) do
        count[bunker.state] = (count[bunker.state] or 0) + 1
        liters = liters + bunker.fillLevel
        value = value + bunker.value
        if bunker.hoursLeft ~= nil and (nextReady == nil or bunker.hoursLeft < nextReady) then
            nextReady = bunker.hoursLeft
        end
        if bunker.canClose then
            canClose = canClose + 1
        end
        table.insert(rows, {
            key = bunker.key,
            icon = bunker.fillLevel > 0.5 and fillIcon(bunker.fillTypeIndex) or "silo",
            cells = {
                name = bunker.name,
                state = stateBadge(bunker.state),
                amount = F.formatVolumeShort(bunker.fillLevel),
                product = bunker.fillLevel > 0.5 and F.getFillTypeTitle(bunker.fillTypeIndex) or {text = "-", color = "faint"},
                compaction = {value = bunker.compacted, text = F.formatPercent(bunker.compacted),
                              color = bunker.compacted >= 1 and "good" or "accent"},
                fermentation = {value = bunker.fermented, text = bunker.hoursLeft ~= nil
                    and (F.formatPercent(bunker.fermented) .. "  ·  " .. hoursText(bunker.hoursLeft)) or F.formatPercent(bunker.fermented),
                    color = bunker.fermented >= 1 and "good" or "info"},
            },
            sort = {name = F.lower(bunker.name), state = FASStorage.STATE_ORDER[bunker.state] or 9, amount = bunker.fillLevel,
                    product = bunker.fillTypeIndex or 0, compaction = bunker.compacted, fermentation = bunker.fermented},
        })
    end
    return {
        kpis = {
            {label = T("store_kpiBunkers"), value = tostring(#data.bunkers), sub = T("store_kpiBunkersSub"), icon = "silo"},
            {label = T("store_kpiReady"), value = tostring(count.ready), sub = T("store_kpiReadyOpen"), color = count.ready > 0 and "good" or "faint",
             icon = "check"},
            {label = T("store_kpiFermenting"), value = tostring(count.fermenting),
             sub = nextReady ~= nil and T("store_kpiNextReady", hoursText(nextReady)) or T("store_kpiNoneFermenting"), color = "info", icon = "clock"},
            {label = T("store_kpiFilling"), value = tostring(count.filling), sub = T("store_kpiCanClose", canClose), color = "accent", icon = "plus"},
            {label = T("store_kpiInBunkers"), value = F.formatVolumeShort(liters), sub = F.formatMoney(value), color = "accent", icon = "coins"},
        },
        columns = {
            {key = "name", title = T("store_colBunker"), w = 190},
            {key = "state", title = T("store_colState"), w = 150, kind = "badge"},
            {key = "amount", title = T("store_colAmount"), w = 100, align = "right"},
            {key = "product", title = T("store_colContents"), w = 120},
            {key = "compaction", title = T("store_colCompaction"), kind = "bar"},
            {key = "fermentation", title = T("store_colFermentation"), w = 200, kind = "bar"},
        },
        rows = rows,
        sort = {key = "state"},
        empty = T("store_noBunkers"),
        detail = function(row) return bunkerDetail(FASStorage.bunkerByKey(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- objects
---------------------------------------------------------------------------------------------------------------------

local function groupInfo(group)
    if group.kind ~= "bale" then
        return {text = "-", color = "faint"}
    end
    local text = T("store_infoBales", group.round, group.square)
    if group.fermenting > 0 then
        text = text .. "  ·  " .. T("store_infoFermenting", group.fermenting, F.formatPercent(group.fermentSum / group.fermenting))
    end
    return {text = text, color = group.fermenting > 0 and "info" or "dim"}
end

local function buildObjects(ctx)
    local data = FASStorage.collect()
    local rows = {}
    local value, palletLiters, kinds = 0, 0, {}
    for _, group in ipairs(data.groups) do
        value = value + group.value
        kinds[group.fillTypeIndex] = true
        if group.kind == "pallet" or group.kind == "bigbag" then
            palletLiters = palletLiters + group.liters
        end
        table.insert(rows, {
            key = group.key,
            icon = fillIcon(group.fillTypeIndex, group.kind == "bale" and "bale" or "box"),
            cells = {
                good = group.title,
                kind = {text = T("store_obj_" .. group.kind), color = group.kind == "stored" and "dim" or "text"},
                count = tostring(group.count),
                liters = F.formatVolumeShort(group.liters),
                average = group.count > 0 and F.formatVolumeShort(group.liters / group.count) or "-",
                value = {text = F.formatMoney(group.value), color = "accent"},
                info = groupInfo(group),
            },
            sort = {good = F.lower(group.title), kind = group.kind, count = group.count, liters = group.liters,
                    average = group.count > 0 and group.liters / group.count or 0, value = group.value, info = group.fermenting},
        })
    end
    return {
        kpis = {
            {label = T("store_kpiPallets"), value = tostring(data.pallets), sub = F.formatVolumeShort(palletLiters), icon = "box"},
            {label = T("store_kpiBales"), value = tostring(data.bales), sub = T("store_kpiBalesSub", data.fermenting), icon = "bale"},
            {label = T("store_kpiStored"), value = tostring(data.stored), sub = T("store_kpiStoredSub"), icon = "silo"},
            {label = T("store_kpiObjValue"), value = F.formatMoney(value), sub = T("store_kpiValueSub"), color = "accent", icon = "coins"},
            {label = T("store_kpiKinds"), value = tostring(F.count(kinds)), sub = T("store_kpiKindsSub"), icon = "wheat"},
        },
        columns = {
            {key = "good", title = T("store_colGood"), w = 170},
            {key = "kind", title = T("store_colObjKind"), w = 120},
            {key = "count", title = T("store_colCount"), w = 70, align = "right"},
            {key = "liters", title = T("store_colAmount"), w = 100, align = "right"},
            {key = "average", title = T("store_colAverage"), w = 100, align = "right"},
            {key = "value", title = T("store_colValue"), w = 110, align = "right"},
            {key = "info", title = T("store_colInfo")},
        },
        rows = rows,
        sort = {key = "value", desc = true},
        empty = T("store_noObjects"),
        detail = function(row) return groupDetail(FASStorage.groupByKey(row.key)) end,
    }
end

FarmAssist.registerModule({
    id = "storage",
    tabs = {
        {id = "goods", build = buildGoods},
        {id = "locations", build = buildLocations},
        {id = "bunkers", build = buildBunkers},
        {id = "objects", build = buildObjects},
    },
})
