-- FOViewStorage: the Storage module.
--   goods      every fill type the farm holds (silos, extensions, productions, animal buildings, bunker silos, object
--              storages, pallets, bales): amount, value at the best price, number of places, where
--   locations  every storage place with its used / capacity bar and its top goods (bunker silos too)
--   bunkers    bunker silos: filling / fermenting / ready / open, fill level, compaction, fermentation
--   objects    pallets, big bags and bales (loose and inside object storages): count and amount per fill type
--   tanks      liquids (milk, slurry, water, fuels, sprays, oils ...) in every tank and silo with their level, and
--              liquid pallets (IBC tanks)
--   history    the server's daily snapshots (FOSnapshots): stock per good over the recorded days, biggest changes first;
--              table, or a chart of the total value or of one good (tab button / detail button)
--   forecast   when production inputs and animal feed run out at today's use (stock on the farm and in the troughs);
--              alert below the setting storeOutDays (FOStorage)
-- Data: FOStorage (scripts/data/FOStorage.lua), FOSnapshots. Read-only.

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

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
    return {text = T("store_state_" .. state), color = FOStorage.STATE_COLOR[state] or "dim"}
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
    for _, source in ipairs(FOStorage.SOURCES) do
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
    local color = F.levelColor(location.fullest >= FOStorage.FULL_SHARE and 1 or location.fraction, true)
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
        if FOStorage.isSilo(location) then
            silos = silos + 1
            used = used + location.used
            capacity = capacity + location.capacity
            if location.capacity > 0 and location.fullest >= FOStorage.FULL_SHARE then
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
    if FOMarket ~= nil and FOMarket.getBestStation ~= nil then
        local best = FOMarket.getBestStation(good.fillTypeIndex)
        if best ~= nil and best.name ~= nil then
            table.insert(lines, {label = T("store_bestAt"), value = tostring(best.name), color = "good"})
        end
    end
    table.insert(lines, {label = T("store_where"), value = T("store_places", good.places), header = true})
    for _, source in ipairs(FOStorage.SOURCES) do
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
    if FOStorage.isSilo(location) and location.capacity > 0 and location.fullest >= FOStorage.FULL_SHARE then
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
        if FOProduction ~= nil and FOProduction.plantKeyOf ~= nil and location.placeable ~= nil and location.list[1] ~= nil then
            rowKey = FOProduction.plantKeyOf(location.placeable) .. "/" .. tostring(location.list[1].fillTypeIndex)
        end
        table.insert(actions, {text = T("store_showProduction"), run = function(_, c) c.open("production", "stock", rowKey) end})
    elseif location.kind == "animals" then
        table.insert(actions, {text = T("store_showAnimals"), run = function(_, c) c.open("animals", "barns") end})
    end
    return {
        title = location.name,
        sub = kindText(location.kind),
        image = location.image,
        icon = FOStorage.KIND_ICON[location.kind] or "silo",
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
        {label = T("store_state"), value = T("store_state_" .. bunker.state), color = FOStorage.STATE_COLOR[bunker.state]},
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
    local data = FOStorage.collect()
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
        detail = function(row) return goodDetail(FOStorage.goodByKey(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- locations
---------------------------------------------------------------------------------------------------------------------

local function buildLocations(ctx)
    local data = FOStorage.collect()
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
                icon = location.image ~= nil and {file = location.image, cell = FOStorage.KIND_ICON[location.kind] or "silo"}
                    or (FOStorage.KIND_ICON[location.kind] or "silo"),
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
                            text = T("store_state_" .. bunker.state), color = FOStorage.STATE_COLOR[bunker.state]},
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
            {label = T("store_kpiNearlyFull"), value = tostring(nearlyFull), sub = T("store_kpiNearlyFullSub", F.formatPercent(FOStorage.FULL_SHARE)),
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
            local bunker = FOStorage.bunkerByKey(row.key)
            if bunker ~= nil then
                return bunkerDetail(bunker)
            end
            return locationDetail(FOStorage.locationByKey(row.key))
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
    local data = FOStorage.collect()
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
            sort = {name = F.lower(bunker.name), state = FOStorage.STATE_ORDER[bunker.state] or 9, amount = bunker.fillLevel,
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
        detail = function(row) return bunkerDetail(FOStorage.bunkerByKey(row.key)) end,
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
    local data = FOStorage.collect()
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
        detail = function(row) return groupDetail(FOStorage.groupByKey(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- tanks: liquids in tanks, silos and on pallets
---------------------------------------------------------------------------------------------------------------------

local function tankState(tank)
    if tank.capacity <= 0 then
        return {text = tank.count ~= nil and T("store_tankOnPallets", tank.count) or T("store_tankNoCap"), color = "dim"}
    elseif tank.level < 0.5 then
        return {text = T("store_tankEmpty"), color = "faint"}
    elseif tank.fraction >= 0.999 then
        return {text = T("store_tankFull"), color = "bad"}
    elseif tank.fraction >= FOStorage.TANK_FULL then
        return {text = T("store_tankAlmostFull"), color = "warn"}
    end
    return {text = T("store_tankOk"), color = "good"}
end

local function tankDetail(tank)
    if tank == nil then
        return nil
    end
    local lines = {
        {label = T("store_amount"), value = F.formatVolume(tank.level)},
    }
    if tank.capacity > 0 then
        table.insert(lines, {label = T("store_used"), value = F.formatPercent(tank.fraction), bar = tank.fraction,
                             barColor = F.levelColor(tank.fraction, true)})
        table.insert(lines, {label = T("store_capacity"), value = F.formatVolume(tank.capacity)})
        table.insert(lines, {label = T("store_free"), value = F.formatVolume(math.max(tank.capacity - tank.level, 0))})
    end
    if tank.count ~= nil then
        table.insert(lines, {label = T("store_count"), value = tostring(tank.count)})
    end
    table.insert(lines, {label = T("store_value"), value = F.formatMoney(tank.value), color = "accent"})
    if FOMarket ~= nil and FOMarket.getBestStation ~= nil then
        local best = FOMarket.getBestStation(tank.fillTypeIndex)
        if best ~= nil and best.name ~= nil then
            table.insert(lines, {label = T("store_bestAt"), value = tostring(best.name), color = "good"})
        end
    end
    local notes = {}
    if tank.shared then
        table.insert(notes, T("store_tankShared"))
    end
    if tank.kind == "animals" then
        table.insert(notes, T("store_tankAnimals"))
    end
    local actions = {}
    if tank.location ~= nil then
        table.insert(actions, {text = T("store_showPlace"), run = function(_, c) c.open("storage", "locations", tank.location.key) end})
    end
    table.insert(actions, {text = T("store_showGood"), run = function(_, c) c.open("storage", "goods", tostring(tank.fillTypeIndex)) end})
    return {
        title = tank.title,
        sub = tank.name .. "  ·  " .. kindText(tank.kind == "pallet" and "shed" or tank.kind),
        image = F.getFillTypeIcon(tank.fillTypeIndex),
        icon = "drop",
        badge = tankState(tank),
        lines = lines,
        notes = #notes > 0 and table.concat(notes, "\n") or T("store_tankNote"),
        actions = actions,
    }
end

local function buildTanks(ctx)
    local tanks = FOStorage.getTanks()
    local rows = {}
    local liters, value, nearlyFull, empty, places = 0, 0, 0, 0, {}
    for _, tank in ipairs(tanks) do
        liters = liters + tank.level
        value = value + tank.value
        if tank.capacity > 0 and tank.fraction >= FOStorage.TANK_FULL then
            nearlyFull = nearlyFull + 1
        end
        if tank.capacity > 0 and tank.level < 0.5 then
            empty = empty + 1
        end
        places[tank.name] = true
        table.insert(rows, {
            key = tank.key,
            icon = fillIcon(tank.fillTypeIndex, "drop"),
            cells = {
                liquid = tank.title,
                place = tank.name,
                kind = {text = tank.kind == "pallet" and T("store_obj_pallet") or kindText(tank.kind), color = "dim"},
                level = tank.capacity > 0 and {value = tank.fraction, text = F.formatPercent(tank.fraction) .. "  ·  " .. F.formatVolumeShort(tank.level),
                                               color = F.levelColor(tank.fraction, true)}
                    or {value = 0, text = F.formatVolumeShort(tank.level), color = "dim"},
                free = tank.capacity > 0 and F.formatVolumeShort(math.max(tank.capacity - tank.level, 0)) or "-",
                value = F.formatMoney(tank.value),
                state = tankState(tank),
            },
            sort = {liquid = F.lower(tank.title), place = F.lower(tank.name), kind = tank.kind, level = tank.fraction,
                    free = math.max(tank.capacity - tank.level, 0), value = tank.value, state = -tank.fraction},
        })
    end
    return {
        kpis = {
            {label = T("store_kpiLiquids"), value = F.formatVolumeShort(liters), sub = T("store_kpiLiquidsSub"), icon = "drop", color = "info"},
            {label = T("store_kpiTanks"), value = tostring(#tanks), sub = T("store_kpiTanksSub", F.count(places)), icon = "silo"},
            {label = T("store_kpiTanksFull"), value = tostring(nearlyFull), sub = T("store_kpiNearlyFullSub", F.formatPercent(FOStorage.TANK_FULL)),
             icon = nearlyFull > 0 and "warn" or "check", color = nearlyFull > 0 and "warn" or "good"},
            {label = T("store_kpiTanksEmpty"), value = tostring(empty), sub = T("store_kpiTanksEmptySub"), icon = "circle",
             color = empty > 0 and "info" or "faint"},
            {label = T("store_kpiValue"), value = F.formatMoney(value), sub = T("store_kpiValueSub"), icon = "coins", color = "accent"},
        },
        columns = {
            {key = "liquid", title = T("store_colLiquid"), w = 140},
            {key = "place", title = T("store_colPlace")},
            {key = "kind", title = T("store_colKind"), w = 120},
            {key = "level", title = T("store_colFill"), w = 190, kind = "bar"},
            {key = "free", title = T("store_colFree"), w = 80, align = "right"},
            {key = "value", title = T("store_colValue"), w = 100, align = "right"},
            {key = "state", title = T("store_colState"), w = 110, kind = "badge"},
        },
        rows = rows,
        sort = {key = "liquid"},
        empty = T("store_noTanks"),
        detail = function(row) return tankDetail(FOStorage.getTanks().byKey[row.key]) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history: the server's daily snapshots (FOSnapshots) per good
---------------------------------------------------------------------------------------------------------------------

-- per fill type name: {name, fillTypeIndex, title, series = {{snap, liters}}, first, last, min, max, change}
local function goodHistory(snaps)
    local list, byName = {}, {}
    for _, snap in ipairs(snaps) do
        for name in pairs(snap.goods) do
            if byName[name] == nil then
                local index = g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeIndexByName ~= nil
                    and g_fillTypeManager:getFillTypeIndexByName(name) or nil
                local g = {name = name, fillTypeIndex = index, title = index ~= nil and F.getFillTypeTitle(index) or name, series = {}}
                byName[name] = g
                table.insert(list, g)
            end
        end
    end
    for _, g in ipairs(list) do
        for _, snap in ipairs(snaps) do
            local liters = snap.goods[g.name] or 0
            table.insert(g.series, {snap = snap, liters = liters})
            g.min = g.min == nil and liters or math.min(g.min, liters)
            g.max = g.max == nil and liters or math.max(g.max, liters)
        end
        g.first = g.series[1] ~= nil and g.series[1].liters or 0
        g.last = g.series[#g.series] ~= nil and g.series[#g.series].liters or 0
        g.change = g.last - g.first
        local previous = g.series[#g.series - 1]
        g.lastChange = previous ~= nil and (g.last - previous.liters) or 0
    end
    return list, byName
end

local function changeCell(liters)
    if liters > 0.5 then
        return {text = "+" .. F.formatVolumeShort(liters), color = "good"}
    elseif liters < -0.5 then
        return {text = "-" .. F.formatVolumeShort(-liters), color = "bad"}
    end
    return {text = "0", color = "dim"}
end

local function historyGoodDetail(g)
    if g == nil then
        return nil
    end
    local lines = {
        {label = T("store_histNow"), value = F.formatVolume(g.last)},
        {label = T("store_histStart"), value = F.formatVolume(g.first)},
        {label = T("store_histChange"), value = changeCell(g.change).text, color = changeCell(g.change).color},
        {label = T("store_histLastDay"), value = changeCell(g.lastChange).text, color = changeCell(g.lastChange).color},
        {label = T("store_histRange"), value = F.formatVolumeShort(g.min or 0) .. " - " .. F.formatVolumeShort(g.max or 0)},
        {label = T("store_histDays"), value = "", header = true},
    }
    for i = #g.series, math.max(1, #g.series - 6), -1 do
        local point = g.series[i]
        table.insert(lines, {label = FOSnapshots.dayLabel(point.snap), value = F.formatVolume(point.liters)})
    end
    local bars = {}
    for _, point in ipairs(FOSnapshots.last(g.series, 12)) do
        table.insert(bars, {value = point.liters, label = FOSnapshots.chartLabel(point.snap), color = "accent"})
    end
    return {
        title = g.title,
        sub = T("store_histSub", #g.series),
        image = g.fillTypeIndex ~= nil and F.getFillTypeIcon(g.fillTypeIndex) or nil,
        icon = "silo",
        lines = lines,
        chart = #bars > 1 and {title = T("store_histMini"), bars = bars} or nil,
        notes = T("store_histNote"),
        actions = {
            {text = T("store_histShowChart"), run = function(_, c)
                c.state.chart = g.name
                return true
            end},
            {text = T("store_showGood"), run = function(_, c) c.open("storage", "goods", tostring(g.fillTypeIndex)) end},
        },
    }
end

local function buildHistory(ctx)
    local snaps = FOSnapshots.getStorage()
    local list, byName = goodHistory(snaps)
    local rows = {}
    local rise, fall = nil, nil
    for _, g in ipairs(list) do
        if g.change > 0.5 and (rise == nil or g.change > rise.change) then
            rise = g
        end
        if g.change < -0.5 and (fall == nil or g.change < fall.change) then
            fall = g
        end
        table.insert(rows, {
            key = g.name,
            icon = g.fillTypeIndex ~= nil and fillIcon(g.fillTypeIndex) or "silo",
            cells = {
                good = g.title,
                now = F.formatVolumeShort(g.last),
                start = {text = F.formatVolumeShort(g.first), color = "dim"},
                change = changeCell(g.change),
                day = changeCell(g.lastChange),
                range = {text = F.formatVolumeShort(g.min or 0) .. " - " .. F.formatVolumeShort(g.max or 0), color = "dim"},
                level = {value = (g.max or 0) > 0 and F.clamp(g.last / g.max, 0, 1) or 0, text = F.formatPercent((g.max or 0) > 0 and g.last / g.max or 0),
                         color = "info"},
            },
            sort = {good = F.lower(g.title), now = g.last, start = g.first, change = math.abs(g.change), day = math.abs(g.lastChange),
                    range = (g.max or 0) - (g.min or 0), level = (g.max or 0) > 0 and g.last / g.max or 0},
        })
    end
    local first, last = snaps[1], snaps[#snaps]
    local valueChange = first ~= nil and last ~= nil and (last.value - first.value) or nil
    local view = {
        kpis = {
            {label = T("store_kpiHistDays"), value = tostring(#snaps), sub = first ~= nil and T("store_kpiHistSince", FOSnapshots.dayLabel(first))
                or T("store_kpiHistNone"), icon = "calendar", color = "accent"},
            {label = T("store_kpiHistValue"), value = last ~= nil and F.formatMoney(last.value, true) or "-",
             sub = valueChange ~= nil and T("store_kpiHistValueSub", F.formatSignedMoney(valueChange)) or T("store_kpiValueSub"),
             icon = "coins", color = valueChange ~= nil and (valueChange >= 0 and "good" or "bad") or "faint"},
            {label = T("store_kpiHistRise"), value = rise ~= nil and ("+" .. F.formatVolumeShort(rise.change)) or "-",
             sub = rise ~= nil and rise.title or T("store_kpiHistNoChange"), icon = "up", color = rise ~= nil and "good" or "faint"},
            {label = T("store_kpiHistFall"), value = fall ~= nil and ("-" .. F.formatVolumeShort(-fall.change)) or "-",
             sub = fall ~= nil and fall.title or T("store_kpiHistNoChange"), icon = "down", color = fall ~= nil and "bad" or "faint"},
            {label = T("store_kpiHistGoods"), value = tostring(#list), sub = T("store_kpiHistGoodsSub"), icon = "box"},
        },
        columns = {
            {key = "good", title = T("store_colGood"), w = 160},
            {key = "now", title = T("store_colNow"), w = 90, align = "right"},
            {key = "start", title = T("store_colStart"), w = 90, align = "right"},
            {key = "change", title = T("store_colChange"), w = 100, align = "right"},
            {key = "day", title = T("store_colLastDay"), w = 100, align = "right"},
            {key = "range", title = T("store_colRange")},
            {key = "level", title = T("store_colOfMax"), w = 130, kind = "bar"},
        },
        rows = rows,
        sort = {key = "change", desc = true},
        empty = T("store_histEmpty"),
        summary = #snaps == 0 and {title = T("tab_storage_history"), sub = T("store_histEmptyTitle"), icon = "calendar",
                                   notes = T("store_histEmpty")} or nil,
        detail = function(row) return historyGoodDetail(byName[row.key]) end,
    }
    local chart = ctx.state.chart
    if chart ~= nil and #snaps > 0 then
        local bars = {}
        local g = chart ~= true and byName[chart] or nil
        for _, snap in ipairs(FOSnapshots.last(snaps, 24)) do
            if g ~= nil then
                table.insert(bars, {value = snap.goods[g.name] or 0, label = FOSnapshots.chartLabel(snap), color = "accent"})
            else
                table.insert(bars, {value = snap.value, label = FOSnapshots.chartLabel(snap), color = "accent"})
            end
        end
        view.main = "chart"
        view.chart = {title = g ~= nil and T("store_histChartGood", g.title) or T("store_histChartValue"),
                      legend = T("store_histLegend"), bars = bars,
                      format = g ~= nil and function(v) return F.formatVolumeShort(v) end or function(v) return F.formatMoney(v, true) end}
        view.detail = nil
        view.summary = {title = T("tab_storage_history"), sub = view.chart.title, icon = "calendar", notes = T("store_histNote")}
    end
    view.tabAction = {text = chart ~= nil and T("store_viewTable") or T("store_viewChart"), run = function(c)
        if c.state.chart ~= nil then
            c.state.chart = nil
        else
            c.state.chart = true
        end
        return true
    end}
    return view
end

---------------------------------------------------------------------------------------------------------------------
-- forecast: when production inputs and animal feed run out at today's use
---------------------------------------------------------------------------------------------------------------------

-- every need is used (FOStorage.getStockOut lists only uses above 0), so it always has its days left
local function outState(entry, limit)
    if entry.stock < 0.5 then
        return {text = T("store_outNow"), color = "bad"}, 0
    elseif entry.days < limit then
        return {text = T("store_outSoon"), color = "bad"}, 1
    elseif entry.days < 7 then
        return {text = T("store_outWeek"), color = "warn"}, 2
    end
    return {text = T("store_outOk"), color = "good"}, 3
end

local function forecastDetail(entry, limit)
    if entry == nil then
        return nil
    end
    local lines = {
        {label = T("store_outStock"), value = F.formatVolume(entry.stock)},
        {label = T("store_outUse"), value = T("store_perDay", F.formatVolume(entry.perDay))},
    }
    if entry.shared then
        table.insert(lines, {label = T("store_outShared"), value = T("store_perDay", F.formatVolume(entry.drain)), color = "warn"})
    end
    table.insert(lines, {label = T("store_outDays"), value = FOStorage.daysText(entry.days),
                         color = entry.days ~= nil and (entry.days < limit and "bad" or (entry.days < 7 and "warn" or "good")) or "faint"})
    table.insert(lines, {label = T("store_outDate"), value = FOStorage.dateText(entry.date)})
    if #entry.fillTypes > 1 then
        table.insert(lines, {label = T("store_outGoods"), value = "", header = true})
        local totals = FOStorage.getTotals()
        local troughs = FOAnimals ~= nil and FOAnimals.getTroughLevels ~= nil and FOAnimals.getTroughLevels() or {}
        for _, ft in ipairs(entry.fillTypes) do
            if #lines < 13 then
                table.insert(lines, {label = F.getFillTypeTitle(ft), value = F.formatVolume((totals[ft] or 0) + (troughs[ft] or 0))})
            end
        end
    end
    table.insert(lines, {label = T("store_outUsers"), value = tostring(#entry.users), header = true})
    for _, name in ipairs(entry.users) do
        if #lines < 13 then
            table.insert(lines, {label = name, value = ""})
        end
    end
    local actions = {}
    if entry.fillTypeIndex ~= nil then
        table.insert(actions, {text = T("store_showGood"), run = function(_, c) c.open("storage", "goods", tostring(entry.fillTypeIndex)) end})
    end
    if entry.production then
        table.insert(actions, {text = T("store_showProduction"), run = function(_, c) c.open("production", "chains") end})
    end
    if entry.animals then
        table.insert(actions, {text = T("store_showPlanner"), run = function(_, c) c.open("animals", "planner") end})
    end
    local state = outState(entry, limit)
    return {
        title = entry.title,
        sub = T("store_outSub", FOStorage.daysText(entry.days)),
        image = entry.fillTypeIndex ~= nil and F.getFillTypeIcon(entry.fillTypeIndex) or nil,
        icon = "clock",
        badge = state,
        lines = lines,
        notes = T("store_outNote", tostring(FOStorage.outDays())),
        actions = actions,
    }
end

local function buildForecast(ctx)
    local list = FOStorage.getStockOut()
    local limit = FOStorage.outDays()
    local rows = {}
    local soon, outNow, soonest, production, animals = 0, 0, nil, 0, 0
    for _, entry in ipairs(list) do
        local state, order = outState(entry, limit)
        if order == 1 then
            soon = soon + 1
        elseif order == 0 then
            outNow = outNow + 1
        end
        if entry.days ~= nil and entry.stock > 0.5 and (soonest == nil or entry.days < soonest.days) then
            soonest = entry
        end
        if entry.production then
            production = production + 1
        end
        if entry.animals then
            animals = animals + 1
        end
        local horizon = 14
        table.insert(rows, {
            key = entry.key,
            icon = entry.fillTypeIndex ~= nil and fillIcon(entry.fillTypeIndex, "clock") or (entry.animals and "wheat" or "clock"),
            cells = {
                good = entry.title,
                users = {text = table.concat(entry.users, ", "), color = "dim"},
                stock = F.formatVolumeShort(entry.stock),
                perDay = T("store_perDay", F.formatVolumeShort(entry.drain or entry.perDay)),
                days = {value = entry.days ~= nil and F.clamp(entry.days / horizon, 0, 1) or 0, text = FOStorage.daysText(entry.days),
                        color = state.color},
                date = FOStorage.dateText(entry.date),
                state = state,
            },
            sort = {good = F.lower(entry.title), stock = entry.stock, perDay = entry.drain or entry.perDay, days = entry.days or 99999,
                    date = entry.days or 99999, state = order},
        })
    end
    return {
        kpis = {
            {label = T("store_kpiOutSoonest"), value = soonest ~= nil and FOStorage.daysText(soonest.days) or "-",
             sub = soonest ~= nil and soonest.title or T("store_kpiOutNone"), icon = "clock",
             color = soonest ~= nil and (soonest.days < limit and "bad" or (soonest.days < 7 and "warn" or "good")) or "faint"},
            {label = T("store_kpiOutSoon"), value = tostring(soon), sub = T("store_kpiOutSoonSub", tostring(FOStorage.outDays())),
             icon = soon > 0 and "warn" or "check", color = soon > 0 and "bad" or "good"},
            {label = T("store_kpiOutNow"), value = tostring(outNow), sub = T("store_kpiOutNowSub"), icon = "cross",
             color = outNow > 0 and "bad" or "good"},
            {label = T("store_kpiOutProd"), value = tostring(production), sub = T("store_kpiOutProdSub"), icon = "factory"},
            {label = T("store_kpiOutFeed"), value = tostring(animals), sub = T("store_kpiOutFeedSub"), icon = "animal"},
        },
        columns = {
            {key = "good", title = T("store_colGood"), w = 150},
            {key = "users", title = T("store_colUsers")},
            {key = "stock", title = T("store_colStock"), w = 90, align = "right"},
            {key = "perDay", title = T("store_colUse"), w = 100, align = "right"},
            {key = "days", title = T("store_colLasts"), w = 130, kind = "bar"},
            {key = "date", title = T("store_colOutOn"), w = 100},
            {key = "state", title = T("store_colState"), w = 110, kind = "badge"},
        },
        rows = rows,
        sort = {key = "days"},
        empty = T("store_outEmpty"),
        detail = function(row) return forecastDetail(FOStorage.getStockOut().byKey[row.key], limit) end,
    }
end

FarmOps.registerModule({
    id = "storage",
    tabs = {
        {id = "goods", build = buildGoods},
        {id = "locations", build = buildLocations},
        {id = "bunkers", build = buildBunkers},
        {id = "objects", build = buildObjects},
        {id = "tanks", build = buildTanks},
        {id = "history", build = buildHistory},
        {id = "forecast", build = buildForecast},
    },
})
