-- FOViewFields: the Fields module.
--   list       every own field: crop, growth, state, fertilizer, what it needs; details with everything known
--   soil       lime, fertilizer, weeds, stones; Precision Farming soil type, pH and nitrogen when the DLC runs
--   history    what happened on each own field (FOHistory, recorded on this PC)
--   farmlands  every farmland of the map: owner, size, price; buy land that is for sale
--   analysis   what each harvest brought (the server's harvest log, FOHarvestLog): last harvests, yield per ha against
--              the crop's base yield, the average over all seasons, best and worst field; a mini chart per season
-- Data: FOFields (scripts/data/FOFields.lua), FOCrops, FOPF, FOShared (crop plan), FOHistory, FOHarvestLog.

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local FILTERS = {"all", "needs", "ready", "empty", "notFarmed"}

local function cropIcon(info)
    if info.crop ~= nil and info.crop.icon ~= nil then
        return {file = info.crop.icon, cell = "field"}
    end
    return "field"
end

local function growthBadge(info)
    if info.notFarmed then
        return {text = T("fld_notFarmed"), color = "faint"}
    end
    return {text = info.growthText or "-", color = FOFields.growthColor(info.growthKind)}
end

local function needsText(info, max)
    local names = {}
    for i = 1, math.min(max or 2, #info.needs) do
        table.insert(names, FOFields.needText(info.needs[i]))
    end
    if #info.needs > (max or 2) then
        table.insert(names, "+" .. (#info.needs - (max or 2)))
    end
    return table.concat(names, ", ")
end

local function fertBar(info)
    if info.sprayMax == nil or info.sprayMax <= 0 then
        return {value = 0, text = "-"}
    end
    return {value = info.fertFraction or 0, text = string.format("%d/%d", info.spray or 0, info.sprayMax),
            color = info.spray >= info.sprayMax and "good" or "warn"}
end

local function passes(info, filter)
    if filter == "notFarmed" then
        return info.notFarmed == true
    elseif info.notFarmed then
        return filter == "all"
    elseif filter == "needs" then
        return #info.needs > 0
    elseif filter == "ready" then
        return info.growthKind == "ready" or info.growthKind == "prepare"
    elseif filter == "empty" then
        return info.crop == nil
    end
    return true
end

-- the details of one field (also used by Map, Field work and Crop plan)
function FOFields.detail(info, ctx)
    if info == nil then
        return nil
    end
    local now = F.now()
    local lines = {}
    local function line(label, value, color, bar, barColor)
        table.insert(lines, {label = label, value = value, color = color, bar = bar, barColor = barColor})
    end
    local crop = info.crop
    line(T("fld_crop"), crop ~= nil and crop.title or T("growth_empty"))
    -- merged fields, excluded areas (FOFieldAreas)
    if info.areaNote ~= nil and info.areaNote ~= "" then
        line(T("fld_areaNote"), tostring(info.areaNote), "info")
    end
    line(T("fld_growth"), info.growthText or "-", FOFields.growthColor(info.growthKind),
        crop ~= nil and info.growthKind == "growing" and info.growthFraction or nil, "good")
    if info.sprayMax ~= nil and info.sprayMax > 0 then
        line(T("fld_fertilizer"), string.format("%d / %d", info.spray or 0, info.sprayMax),
            info.spray >= info.sprayMax and "good" or "warn", info.fertFraction, "info")
    end
    line(T("fld_lime"), info.needsLime and T("fld_needed") or T("fld_ok"), info.needsLime and "warn" or "good")
    line(T("fld_plowing"), info.needsPlow and T("fld_needed") or T("fld_ok"), info.needsPlow and "warn" or "good")
    line(T("fld_weeds"), info.hasWeeds and T("fld_present") or T("fld_none"), info.hasWeeds and "warn" or "good")
    line(T("fld_stones"), info.hasStones and T("fld_present") or T("fld_none"), info.hasStones and "warn" or "good")
    if info.needsRolling then
        line(T("fld_rolling"), T("fld_needed"), "warn")
    end
    if crop ~= nil and crop.literPerSqm > 0 then
        local factor = info.yieldFactor or 1
        local liters = FOCrops.expectedLiters(crop, info.areaHa, factor)
        local value = liters * FOCrops.bestPrice(crop)
        line(T("fld_expected"), F.formatVolumeShort(liters) .. "  ·  " .. F.formatMoney(value), "accent")
        if info.yieldFactor ~= nil then
            line(T("fld_yieldFactor"), F.formatPercent(info.yieldFactor), info.yieldFactor >= 1 and "good" or "warn")
        end
    end
    local planned = FOShared.getPlannedCrop(info.id, now.year)
    local plannedNext = FOShared.getPlannedCrop(info.id, now.year + 1)
    local p1 = planned ~= nil and FOCrops.byName(planned) or nil
    local p2 = plannedNext ~= nil and FOCrops.byName(plannedNext) or nil
    line(T("fld_plan"), (p1 ~= nil and p1.title or "-") .. "  »  " .. (p2 ~= nil and p2.title or "-"))
    if info.pf ~= nil then
        if info.pf.soilName ~= nil then
            line(T("fld_soilType"), info.pf.soilName, "info")
        end
        if info.pf.ph ~= nil then
            local ok = info.pf.phOptimal == nil or info.pf.ph >= info.pf.phOptimal - 0.2
            line(T("fld_ph"), info.pf.phOptimal ~= nil and string.format("%.1f / %.1f", info.pf.ph, info.pf.phOptimal)
                or string.format("%.1f", info.pf.ph), ok and "good" or "warn")
        end
        if info.pf.nitrogen ~= nil then
            local target = info.pf.nitrogenTarget
            line(T("fld_nitrogen"), target ~= nil and string.format("%d / %d kg", info.pf.nitrogen, target)
                or string.format("%d kg", info.pf.nitrogen), (target == nil or info.pf.nitrogen >= target) and "good" or "warn",
                target ~= nil and target > 0 and F.clamp(info.pf.nitrogen / target, 0, 1) or nil, "info")
        end
    end
    -- the farm's note on the field (FOFieldAreas), then what to do and why
    local notes = {}
    if info.note ~= nil and info.note ~= "" then
        table.insert(notes, T("fld_noteLine", tostring(info.note)))
    end
    for i = 1, math.min(3, #info.needs) do
        local need = info.needs[i]
        table.insert(notes, FOFields.needText(need) .. ": " .. FOFields.needWhy(info, need))
    end
    if info.notFarmed then
        table.insert(notes, T("fld_notFarmedNote"))
    elseif #info.needs == 0 and info.isOwn then
        table.insert(notes, T("fld_nothingToDo"))
    elseif not info.isOwn then
        table.insert(notes, T("fld_owner", FOFields.ownerName(info)))
    end
    while #lines > 13 do
        table.remove(lines)
    end
    local actions = {}
    table.insert(actions, {text = T("ui_showOnMap"), run = function(_, c)
        c.open("map", "crops", info.id)
    end})
    if info.notFarmed then
        table.insert(actions, FOFields.notFarmedAction(info))
    elseif info.isOwn then
        table.insert(actions, {text = T("fld_planCrop"), run = function(_, c)
            c.open("plan", "plan", info.id)
        end})
        table.insert(actions, {text = T("fld_workList"), run = function(_, c)
            c.open("work", "list", info.topNeed ~= nil and ("f" .. tostring(info.id) .. "_" .. info.topNeed.key) or nil)
        end})
    end
    return {
        title = FOFields.displayName(info),
        sub = (crop ~= nil and crop.title or T("growth_empty")) .. "  ·  " .. F.formatArea(info.areaHa),
        image = crop ~= nil and crop.icon or nil,
        icon = "field",
        badge = growthBadge(info),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = actions,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- list
---------------------------------------------------------------------------------------------------------------------

local function buildList(ctx)
    local own = FOFields.getOwn()
    local idle = 0
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = FILTERS[state.filter]
    local rows = {}
    local totalHa, ready, readyHa, needing, growing, fertSum, fertN = 0, 0, 0, 0, 0, 0, 0
    for _, info in ipairs(FOFields.getOwn(true)) do
        if info.notFarmed then
            idle = idle + 1
        else
            totalHa = totalHa + info.areaHa
        end
        if not info.notFarmed and (info.growthKind == "ready" or info.growthKind == "prepare") then
            ready = ready + 1
            readyHa = readyHa + info.areaHa
        end
        if #info.needs > 0 then
            needing = needing + 1
        end
        if not info.notFarmed and info.growthKind == "growing" then
            growing = growing + 1
        end
        if not info.notFarmed and info.sprayMax ~= nil and info.sprayMax > 0 then
            fertSum = fertSum + (info.fertFraction or 0)
            fertN = fertN + 1
        end
        if passes(info, filter) then
            table.insert(rows, {
                key = info.id,
                icon = cropIcon(info),
                dim = info.notFarmed == true,
                cells = {
                    field = FOFields.displayName(info),
                    crop = info.crop ~= nil and info.crop.title or {text = "-", color = "faint"},
                    growth = info.crop ~= nil and info.growthKind == "growing"
                        and {value = info.growthFraction or 0, text = F.formatPercent(info.growthFraction or 0), color = "good"}
                        or {value = info.growthKind == "ready" and 1 or 0, text = "", color = "accent"},
                    state = growthBadge(info),
                    area = F.formatArea(info.areaHa, 1),
                    fert = fertBar(info),
                    needs = {text = needsText(info, 2), color = #info.needs > 0 and "warn" or "faint"},
                },
                sort = {field = info.number, area = info.areaHa, needs = info.topNeed ~= nil and -info.topNeed.priority or 0,
                        state = info.growthKind, growth = info.growthFraction or 0},
            })
        end
    end
    return {
        kpis = {
            {label = T("fld_kpiFields"), value = tostring(#own), icon = "field",
             sub = idle > 0 and T("fld_kpiFieldsIdle", F.formatArea(totalHa, 1), idle) or F.formatArea(totalHa, 1)},
            {label = T("fld_kpiReady"), value = tostring(ready), sub = F.formatArea(readyHa, 1),
             color = ready > 0 and "accent" or "faint", icon = "wheat"},
            {label = T("fld_kpiGrowing"), value = tostring(growing), sub = T("fld_kpiOf", #own), color = "good", icon = "leaf",
             progress = #own > 0 and growing / #own or 0},
            {label = T("fld_kpiNeeds"), value = tostring(needing), sub = T("fld_kpiNeedsSub"),
             color = needing > 0 and "warn" or "good", icon = "work"},
            {label = T("fld_kpiFert"), value = F.formatPercent(fertN > 0 and fertSum / fertN or 0),
             sub = T("fld_kpiFertSub"), color = "info", icon = "drop", progress = fertN > 0 and fertSum / fertN or 0},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "crop", title = T("fld_colCrop"), w = 120},
            {key = "growth", title = T("fld_colGrowth"), w = 130, kind = "bar"},
            {key = "state", title = T("fld_colState"), w = 160, kind = "badge"},
            {key = "area", title = T("fld_colArea"), w = 70, align = "right"},
            {key = "fert", title = T("fld_colFert"), w = 110, kind = "bar"},
            {key = "needs", title = T("fld_colNeeds")},
        },
        rows = rows,
        sort = {key = "field"},
        empty = #own + idle == 0 and T("fld_noFields") or T("fld_noMatch"),
        detail = function(row, c)
            local info = FOFields.byId(row.key)
            local detail = FOFields.detail(info, c)
            -- the list's own card: the third action switches "not farmed" (Field work has the work list)
            if detail ~= nil and info.isOwn and not info.notFarmed then
                detail.actions[3] = FOFields.notFarmedAction(info)
            end
            return detail
        end,
        tabAction = {text = T("ui_filter", T("fld_filter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- soil
---------------------------------------------------------------------------------------------------------------------

local function buildSoil(ctx)
    local own = FOFields.getOwn()
    local pf = FOPF.isActive()
    local rows = {}
    local lime, weeds, stones, phLow, nLow = 0, 0, 0, 0, 0
    for _, info in ipairs(own) do
        if info.needsLime then lime = lime + 1 end
        if info.hasWeeds then weeds = weeds + 1 end
        if info.hasStones then stones = stones + 1 end
        local cells = {
            field = FOFields.displayName(info),
            lime = info.needsLime and {text = T("fld_needsLime"), color = "warn"} or {text = T("fld_ok"), color = "good"},
            fert = fertBar(info),
            weeds = info.hasWeeds and {text = T("fld_present"), color = "warn"} or {text = T("fld_none"), color = "faint"},
            stones = info.hasStones and {text = T("fld_present"), color = "warn"} or {text = T("fld_none"), color = "faint"},
        }
        if info.pf ~= nil then
            cells.soil = info.pf.soilName or "-"
            if info.pf.ph ~= nil then
                local opt = info.pf.phOptimal or 7
                local ok = info.pf.ph >= opt - 0.2
                if not ok then phLow = phLow + 1 end
                cells.ph = {value = F.clamp(info.pf.ph / math.max(opt, 0.1), 0, 1), text = string.format("%.1f", info.pf.ph),
                            color = ok and "good" or "warn"}
            end
            if info.pf.nitrogen ~= nil then
                local target = info.pf.nitrogenTarget or info.pf.nitrogen
                local ok = info.pf.nitrogen >= target
                if not ok then nLow = nLow + 1 end
                cells.n = {value = target > 0 and F.clamp(info.pf.nitrogen / target, 0, 1) or 1,
                           text = string.format("%d kg", info.pf.nitrogen), color = ok and "good" or "warn"}
            end
        end
        table.insert(rows, {key = info.id, icon = cropIcon(info), cells = cells,
                            sort = {field = info.number, lime = info.needsLime and 0 or 1}})
    end
    local columns = {
        {key = "field", title = T("fld_colField"), w = 90},
        {key = "lime", title = T("fld_lime"), w = 150, kind = "badge"},
        {key = "fert", title = T("fld_colFert"), w = 150, kind = "bar"},
        {key = "weeds", title = T("fld_weeds"), w = 100},
        {key = "stones", title = T("fld_stones"), w = 100},
    }
    if pf then
        table.insert(columns, {key = "soil", title = T("fld_soilType")})
        table.insert(columns, {key = "ph", title = T("fld_ph"), w = 150, kind = "bar"})
        table.insert(columns, {key = "n", title = T("fld_nitrogen"), w = 150, kind = "bar"})
    end
    local kpis = {
        {label = T("fld_kpiLime"), value = tostring(lime), sub = T("fld_kpiOf", #own), color = lime > 0 and "warn" or "good", icon = "drop"},
        {label = T("fld_kpiWeeds"), value = tostring(weeds), sub = T("fld_kpiOf", #own), color = weeds > 0 and "warn" or "good", icon = "leaf"},
        {label = T("fld_kpiStones"), value = tostring(stones), sub = T("fld_kpiOf", #own), color = stones > 0 and "warn" or "good", icon = "warn"},
    }
    if pf then
        table.insert(kpis, {label = T("fld_kpiPh"), value = tostring(phLow), sub = T("fld_kpiPhSub"), color = phLow > 0 and "warn" or "good", icon = "info"})
        table.insert(kpis, {label = T("fld_kpiN"), value = tostring(nLow), sub = T("fld_kpiNSub"), color = nLow > 0 and "warn" or "good", icon = "drop"})
    else
        table.insert(kpis, {label = T("fld_kpiPf"), value = T("ui_off"), sub = T("fld_kpiPfOff"), color = "faint", icon = "info"})
    end
    return {
        kpis = kpis,
        columns = columns,
        rows = rows,
        sort = {key = "field"},
        empty = T("fld_noFields"),
        detail = function(row, c) return FOFields.detail(FOFields.byId(row.key), c) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history
---------------------------------------------------------------------------------------------------------------------

local function buildHistory(ctx)
    local own = FOFields.getOwn()
    local rows = {}
    local total = 0
    for _, info in ipairs(own) do
        local events = FOHistory.getFieldEvents(info.id)
        total = total + #events
        local last = events[1]
        local harvests = 0
        for _, e in ipairs(events) do
            if e.kind == "harvested" then
                harvests = harvests + 1
            end
        end
        table.insert(rows, {
            key = info.id,
            icon = cropIcon(info),
            cells = {
                field = FOFields.displayName(info),
                crop = info.crop ~= nil and info.crop.title or "-",
                last = last ~= nil and (last.text or last.kind) or {text = T("ui_noData"), color = "faint"},
                when = last ~= nil and FOHistory.formatStamp(last) or "",
                count = tostring(#events),
                harvests = tostring(harvests),
            },
            sort = {field = info.number, count = #events, when = last ~= nil and -(last.day or 0) or 0},
        })
    end
    return {
        kpis = {
            {label = T("fld_kpiEvents"), value = tostring(total), sub = T("fld_kpiEventsSub"), icon = "clock"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 90},
            {key = "crop", title = T("fld_colCrop"), w = 150},
            {key = "last", title = T("fld_colLast")},
            {key = "when", title = T("fld_colWhen"), w = 190},
            {key = "harvests", title = T("fld_colHarvests"), w = 90, align = "right"},
            {key = "count", title = T("fld_colEvents"), w = 80, align = "right"},
        },
        rows = rows,
        sort = {key = "when"},
        empty = T("fld_noFields"),
        detail = function(row, c)
            local info = FOFields.byId(row.key)
            if info == nil then
                return nil
            end
            local lines = {}
            for i, e in ipairs(FOHistory.getFieldEvents(info.id)) do
                if i > 13 then
                    break
                end
                table.insert(lines, {label = FOHistory.formatStamp(e), value = e.text or e.kind,
                    color = e.kind == "harvested" and "accent" or (e.kind == "sown" and "good" or "text")})
            end
            if #lines == 0 then
                table.insert(lines, {label = T("ui_noData"), value = ""})
            end
            return {title = FOFields.displayName(info), sub = T("fld_historySub"), icon = "clock",
                    image = info.crop ~= nil and info.crop.icon or nil, lines = lines,
                    notes = T("fld_historyNote"),
                    actions = {{text = T("ui_details"), run = function(_, c2) c2.open("fields", "list", info.id) end}}}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- farmlands
---------------------------------------------------------------------------------------------------------------------

local function buyFarmland(info, ctx)
    local farmland = info.field ~= nil and info.field.farmland or nil
    if farmland == nil or FarmlandStateEvent == nil or g_client == nil then
        ctx.toast(T("fld_buyUnavailable"), "bad")
        return false
    end
    local price = farmland.price or 0
    if F.getBalance() < price then
        ctx.toast(T("fld_buyNoMoney"), "bad")
        return false
    end
    ctx.confirm(T("fld_buyConfirm", FOFields.displayName(info), F.formatMoney(price)), function()
        g_client:getServerConnection():sendEvent(FarmlandStateEvent.new(farmland.id, ctx.farmId, price))
        ctx.toast(T("ui_sent"), "good")
        return true
    end)
    return false
end

local function buildFarmlands(ctx)
    local rows = {}
    local ownHa, forSale, cheapest = 0, 0, nil
    for _, info in ipairs(FOFields.getAll()) do
        local farmland = info.field ~= nil and info.field.farmland or nil
        local price = farmland ~= nil and farmland.price or nil
        local owner
        if info.isOwn then
            owner = {text = T("fld_ownerYou"), color = "good"}
            ownHa = ownHa + info.areaHa
        elseif info.ownerFarmId == nil or info.ownerFarmId == 0 then
            owner = {text = T("ui_forSale"), color = "accent"}
            forSale = forSale + 1
            if price ~= nil and info.areaHa > 0 then
                local perHa = price / info.areaHa
                if cheapest == nil or perHa < cheapest then
                    cheapest = perHa
                end
            end
        else
            owner = {text = FOFields.ownerName(info), color = "dim"}
        end
        table.insert(rows, {
            key = info.id,
            icon = cropIcon(info),
            dim = not info.isOwn and info.ownerFarmId ~= nil and info.ownerFarmId ~= 0,
            cells = {
                field = FOFields.displayName(info),
                owner = owner,
                area = F.formatArea(info.areaHa, 2),
                price = price ~= nil and F.formatMoney(price) or "-",
                perHa = (price ~= nil and info.areaHa > 0) and T("ui_perHa", F.formatMoney(price / info.areaHa)) or "-",
                crop = info.crop ~= nil and info.crop.title or "-",
            },
            sort = {field = info.number, area = info.areaHa, price = price or 0,
                    perHa = (price ~= nil and info.areaHa > 0) and price / info.areaHa or 0},
        })
    end
    return {
        kpis = {
            {label = T("fld_kpiOwned"), value = F.formatArea(ownHa, 1), sub = T("fld_kpiOwnedSub"), icon = "field"},
            {label = T("fld_kpiForSale"), value = tostring(forSale), sub = T("fld_kpiForSaleSub"), color = "accent", icon = "flag"},
            {label = T("fld_kpiCheapest"), value = cheapest ~= nil and F.formatMoney(cheapest) or "-",
             sub = T("fld_kpiCheapestSub"), color = "info", icon = "coins"},
            {label = T("fld_kpiBalance"), value = F.formatMoney(F.getBalance()), sub = T("fld_kpiBalanceSub"), icon = "coins"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 90},
            {key = "owner", title = T("fld_colOwner"), w = 190, kind = "badge"},
            {key = "area", title = T("fld_colArea"), w = 100, align = "right"},
            {key = "price", title = T("fld_colPrice"), w = 140, align = "right"},
            {key = "perHa", title = T("fld_colPerHa"), w = 150, align = "right"},
            {key = "crop", title = T("fld_colCrop")},
        },
        rows = rows,
        sort = {key = "field"},
        detail = function(row, c)
            local info = FOFields.byId(row.key)
            local detail = FOFields.detail(info, c)
            if detail ~= nil and (info.ownerFarmId == nil or info.ownerFarmId == 0) then
                detail.actions = {
                    {text = T("fld_buy"), run = function(_, c2) return buyFarmland(info, c2) end},
                    {text = T("ui_showOnMap"), run = function(_, c2) c2.open("map", "farmlands", info.id) end},
                }
            elseif detail ~= nil and info.isOwn then
                detail.actions = {
                    {text = T("map_sell"), enabled = FarmOps.isMasterUser() or not FarmOps.isMultiplayer(),
                     run = function(_, c2) return FOFields.sellLand(info, c2) end},
                    {text = T("ui_showOnMap"), run = function(_, c2) c2.open("map", "farmlands", info.id) end},
                }
            end
            return detail
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- analysis (harvest records of the server: FOHarvestLog)
---------------------------------------------------------------------------------------------------------------------

local ANALYSIS_FILTERS = {"all", "records"}

local function ratioCell(ratio)
    if ratio == nil then
        return {value = 0, text = "-", color = "faint"}
    end
    return {value = F.clamp(ratio / 1.5, 0, 1), text = F.formatPercent(ratio), color = F.levelColor(F.clamp((ratio - 0.5) / 0.7, 0, 1))}
end

local function perHaText(perHa)
    if perHa == nil then
        return "-"
    end
    return T("ui_perHa", F.formatVolumeShort(perHa))
end

local function seasonLine(s)
    local value = F.formatVolumeShort(s.liters)
    if s.perHa ~= nil then
        value = value .. "  ·  " .. perHaText(s.perHa)
    end
    if s.ratio ~= nil then
        value = value .. "  ·  " .. F.formatPercent(s.ratio)
    end
    return {label = T("ui_yearShort", s.year) .. "  " .. s.title, value = value,
            color = s.ratio ~= nil and F.levelColor(F.clamp((s.ratio - 0.5) / 0.7, 0, 1)) or "text"}
end

local function analysisDetail(info, stat)
    if info == nil then
        return nil
    end
    local lines = {}
    local seasons = stat ~= nil and stat.seasons or {}
    table.insert(lines, {label = T("fld_lastHarvests"), value = T("fld_seasonsN", #seasons), header = true})
    for i, s in ipairs(seasons) do
        if i > 7 then
            break
        end
        table.insert(lines, seasonLine(s))
    end
    if #seasons == 0 then
        table.insert(lines, {label = T("ui_noData"), value = "", color = "faint"})
    end
    if stat ~= nil then
        table.insert(lines, {label = T("fld_avgYield"), value = perHaText(stat.avgPerHa), color = "info"})
        if stat.avgRatio ~= nil then
            table.insert(lines, {label = T("fld_avgVsBase"), value = F.formatPercent(stat.avgRatio),
                bar = F.clamp(stat.avgRatio / 1.5, 0, 1), barColor = F.levelColor(F.clamp((stat.avgRatio - 0.5) / 0.7, 0, 1))})
        end
        table.insert(lines, {label = T("fld_totalHarvested"), value = F.formatVolume(stat.total), color = "accent"})
        local last = stat.last
        if last ~= nil then
            if last.base ~= nil and last.base > 0 then
                table.insert(lines, {label = T("fld_baseYield", last.title), value = perHaText(last.base), color = "dim"})
            end
            for fill, liters in pairs(last.byproducts or {}) do
                if #lines < 13 then
                    local index = g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeIndexByName ~= nil
                        and g_fillTypeManager:getFillTypeIndexByName(fill) or nil
                    table.insert(lines, {label = T("fld_byproduct", index ~= nil and F.getFillTypeTitle(index) or fill),
                        value = F.formatVolumeShort(liters), color = "dim"})
                end
            end
        end
    end
    -- the mini chart: yield against the base, one bar per season (oldest left)
    local bars = {}
    for i = math.min(#seasons, 12), 1, -1 do
        local s = seasons[i]
        local ratio = s.ratio or 0
        table.insert(bars, {value = ratio * 100, label = T("ui_yearShort", s.year),
            color = s.ratio ~= nil and F.levelColor(F.clamp((ratio - 0.5) / 0.7, 0, 1)) or "faint"})
    end
    return {
        title = FOFields.displayName(info),
        sub = T("fld_analysisSub", F.formatArea(info.areaHa)),
        icon = "wheat",
        image = info.crop ~= nil and info.crop.icon or nil,
        badge = stat ~= nil and stat.avgRatio ~= nil and {text = T("fld_avgBadge", F.formatPercent(stat.avgRatio)),
            color = F.levelColor(F.clamp((stat.avgRatio - 0.5) / 0.7, 0, 1))} or {text = T("fld_noRecords"), color = "faint"},
        lines = lines,
        chart = #bars > 0 and {title = T("fld_chartSeasons"), bars = bars} or nil,
        notes = #bars == 0 and T("fld_analysisNote") or nil,
        actions = {
            {text = T("ui_details"), run = function(_, c) c.open("fields", "list", info.id) end},
            {text = T("fld_planCrop"), run = function(_, c) c.open("plan", "plan", info.id) end},
            {text = T("ui_showOnMap"), run = function(_, c) c.open("map", "crops", info.id) end},
        },
    }
end

local function buildAnalysis(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = ANALYSIS_FILTERS[state.filter] or "all"
    local now = F.now()
    local stats = FOHarvestLog ~= nil and FOHarvestLog.getFieldStats() or {}
    local own = FOFields.getOwn()
    local rows = {}
    local withRecords, best, worst = 0, nil, nil
    local sumRatio, nRatio, seasonsTotal = 0, 0, 0
    for _, info in ipairs(own) do
        local stat = stats[info.id]
        local last = stat ~= nil and stat.last or nil
        if stat ~= nil then
            withRecords = withRecords + 1
            seasonsTotal = seasonsTotal + #stat.seasons
            if stat.avgRatio ~= nil then
                sumRatio, nRatio = sumRatio + stat.avgRatio, nRatio + 1
                if best == nil or stat.avgRatio > best.ratio then
                    best = {info = info, ratio = stat.avgRatio}
                end
                if worst == nil or stat.avgRatio < worst.ratio then
                    worst = {info = info, ratio = stat.avgRatio}
                end
            end
        end
        if filter == "all" or stat ~= nil then
            table.insert(rows, {
                key = info.id,
                icon = last ~= nil and last.crop ~= nil and last.crop.icon ~= nil and {file = last.crop.icon, cell = "wheat"} or cropIcon(info),
                dim = stat == nil,
                cells = {
                    field = FOFields.displayName(info),
                    crop = last ~= nil and (T("ui_yearShort", last.year) .. "  " .. last.title) or {text = "-", color = "faint"},
                    liters = last ~= nil and F.formatVolumeShort(last.liters) or "-",
                    perHa = last ~= nil and perHaText(last.perHa) or "-",
                    ratio = ratioCell(last ~= nil and last.ratio or nil),
                    avg = ratioCell(stat ~= nil and stat.avgRatio or nil),
                    seasons = stat ~= nil and tostring(#stat.seasons) or "0",
                },
                sort = {field = info.number, liters = last ~= nil and last.liters or -1, perHa = last ~= nil and (last.perHa or 0) or -1,
                        ratio = last ~= nil and (last.ratio or 0) or -1, avg = stat ~= nil and (stat.avgRatio or 0) or -1,
                        seasons = stat ~= nil and #stat.seasons or 0, crop = last ~= nil and last.year or 0},
            })
        end
    end
    local yearTotal = FOHarvestLog ~= nil and FOHarvestLog.getYearTotal(now.year) or 0
    local avg = nRatio > 0 and sumRatio / nRatio or nil
    return {
        kpis = {
            {label = T("fld_kpiHarvestYear"), value = F.formatVolumeShort(yearTotal), sub = T("fld_kpiHarvestYearSub", now.year),
             color = "accent", icon = "wheat"},
            {label = T("fld_kpiAvgBase"), value = avg ~= nil and F.formatPercent(avg) or "-", sub = T("fld_kpiAvgBaseSub"),
             color = avg ~= nil and F.levelColor(F.clamp((avg - 0.5) / 0.7, 0, 1)) or "faint", icon = "star",
             progress = avg ~= nil and F.clamp(avg / 1.5, 0, 1) or 0},
            {label = T("fld_kpiBest"), value = best ~= nil and FOFields.displayName(best.info) or "-",
             sub = best ~= nil and F.formatPercent(best.ratio) or T("ui_noData"), color = "good", icon = "up"},
            {label = T("fld_kpiWorst"), value = worst ~= nil and FOFields.displayName(worst.info) or "-",
             sub = worst ~= nil and F.formatPercent(worst.ratio) or T("ui_noData"), color = worst ~= nil and "warn" or "faint", icon = "down"},
            {label = T("fld_kpiRecords"), value = tostring(seasonsTotal), sub = T("fld_kpiRecordsSub", withRecords, #own),
             icon = "clock", progress = #own > 0 and withRecords / #own or 0},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "crop", title = T("fld_colLastHarvest"), w = 150},
            {key = "liters", title = T("fld_colHarvested"), w = 100, align = "right"},
            {key = "perHa", title = T("fld_colPerHaYield"), w = 120, align = "right"},
            {key = "ratio", title = T("fld_colVsBase"), w = 140, kind = "bar"},
            {key = "avg", title = T("fld_colAverage"), w = 140, kind = "bar"},
            {key = "seasons", title = T("fld_colSeasons"), align = "right"},
        },
        rows = rows,
        sort = {key = "field"},
        empty = #own == 0 and T("fld_noFields") or T("fld_noRecordsYet"),
        summary = {title = T("tab_fields_analysis"), icon = "wheat", notes = T("fld_analysisNote")},
        detail = function(row, c) return analysisDetail(FOFields.byId(row.key), stats[row.key]) end,
        tabAction = {text = T("ui_filter", T("fld_afilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #ANALYSIS_FILTERS + 1
            return true
        end},
    }
end

FarmOps.registerModule({
    id = "fields",
    tabs = {
        {id = "list", build = buildList},
        {id = "soil", build = buildSoil},
        {id = "history", build = buildHistory},
        {id = "farmlands", build = buildFarmlands},
        {id = "analysis", build = buildAnalysis},
    },
})
