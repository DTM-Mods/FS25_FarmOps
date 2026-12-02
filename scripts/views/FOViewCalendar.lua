-- FOViewCalendar: the Calendar module (months March to February, as the game counts them).
--   crops     every crop: sowing months (S) and harvest months (H) on a 12-month strip, value per hectare
--   fields    your fields over the year: harvest months of what grows, sowing months of what is planned next
--   month     this month: what can be sown, what can be harvested, which fields are due
--   year      the next 12 months, one row each: planned sowings (crop plan), harvests of what grows, contracts ending,
--             expected births (FOAnimals), the best month to sell what the farm has in stock (the game's seasonal price
--             factors), the farm's reminders
--   schedule  the farm's reminders (FOReminders, shared through the server): add once / every year for a day, link a
--             field or a module (Extra 2), done / undo, later, delete; due ones are alerts ("reminders")
--   weather   the game's forecast for the next hours and days: weather, temperature, wind, and which suit spraying
--             (dry, little wind), harvesting (dry) and field work; alert "weather" when rain comes while fields are ready
-- Sowing months: the game (FruitTypeDesc:getIsPlantableInPeriod). Harvest months: worked out from the crop's growth
-- table (FOCrops.getHarvest).
--
-- Weather API (VS = game source scratchpad/gs, MOD = other mods use it so, UNV = unverified, read with nil checks):
--   environment.weather:getCurrentWeatherType()                     MOD (ExtendedGameInfoDisplay, DigitalDTM)
--   environment.weather:getNextWeatherType(day, dayTime) with day, dayTime = environment:getDayAndDayTime(dayTime, day)
--     (returns day first: VS AbstractMission.lua:774; ExtendedGameInfoDisplay passes the pair on in that order)
--                                                                   MOD (ExtendedGameInfoDisplay.lua:52-55)
--   environment.weather:getCurrentTemperature()                     VS Enterable.lua:416, Washable.lua:295
--   environment.weather:getCurrentMinMaxTemperatures()              MOD (ExtendedGameInfoDisplay.lua:102)
--   environment.weather:getRainFallScale() / getTimeSinceLastRain() VS Combine.lua:1499-1500 (rain >= 0.02 = wet)
--   environment.weather.forecast:getCurrentWeather().temperature    MOD (ExtendedGameInfoDisplay.lua:103)
--   forecast:getHourlyForecast(hours) / getDailyForecast(days) {weatherType, temperature, lowTemp / highTemp,
--     windSpeed}                                                    UNV (FS22 names): used only when they exist
--   environment.weather.windUpdater:addWindChangedListener(obj) -> obj:setWindValues(dirX, dirZ, velocity, cirrus)
--                                                                   VS PlaceableBoatyard.lua:265, PlaceableWindTurbine.lua:222
--                                                                   (velocity in m/s: INF from optimalWindSpeed "m/s")
--   g_weatherTypeManager:getWeatherTypeByIndex(i).name, WeatherType[name]   MOD (DigitalDTM)
-- Other data: FOShared (plan), FOCrops, FOFields, FOContracts.getActive (minutesLeft), FOAnimals.getHerds
-- (monthsToBirth, births), FOMarket.getSeason / getStock / getBestPrice (FillTypeDesc.economy.factors[period] VS
-- FillTypeDesc.lua:116-128), FOStorage.getTotals, FOReminders.

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOSettings.register({key = "calRainAlert", kind = "bool", default = true, group = "calendar"})
FOSettings.register({key = "calSprayWind", kind = "choice", default = 5, choices = {3, 4, 5, 6, 8}, group = "calendar",
                     show = function(v) return T("cal_windValue", v) end})

local function strip(sow, harvest, now, extra)
    local months = {}
    for p = 1, 12 do
        local s = sow ~= nil and sow[p]
        local h = harvest ~= nil and harvest[p]
        local initial = string.sub(F.periodName(p, true), 1, 1)
        local cell
        if s and h then
            cell = {color = "info", text = T("cal_letterSow") .. " " .. T("cal_letterHarvest"), alpha = 0.9}
        elseif s then
            cell = {color = "good", text = T("cal_letterSow"), alpha = 0.85}
        elseif h then
            cell = {color = "accent", text = T("cal_letterHarvest"), alpha = 0.9}
        end
        if extra ~= nil and extra[p] ~= nil then
            cell = extra[p]
        end
        if cell == nil then
            -- an empty month shows its letter (the header can't line up with the cells)
            cell = {color = "line", alpha = 0.45, text = initial, textColor = "faint"}
            if p == now.period then
                cell = {color = "text", alpha = 0.25, text = initial, textColor = "text"}
            end
        elseif p == now.period then
            cell = {color = cell.color, alpha = 1, text = cell.text, textColor = cell.textColor}
        end
        months[p] = cell
    end
    return months
end

local function monthsHeader()
    return T("cal_colMonths", F.periodName(1, true), F.periodName(12, true))
end

local function cropRowIcon(crop)
    return crop.icon ~= nil and {file = crop.icon, cell = "leaf"} or "leaf"
end

-- the details of a crop (also used by Crop plan)
function FOCrops.detail(crop)
    if crop == nil then
        return nil
    end
    local harvest = FOCrops.getHarvest(crop)
    local price = FOCrops.bestPrice(crop)
    local perHa = FOCrops.expectedLiters(crop, 1, 1)
    local lines = {
        {label = T("cal_sowMonths"), value = FOCrops.rangeText(crop.sow), color = "good"},
        {label = T("cal_harvestMonths"), value = harvest ~= nil and FOCrops.rangeText(harvest) or T("ui_unknown"), color = "accent"},
        {label = T("cal_growthStages"), value = tostring(crop.numGrowthStates)},
        {label = T("cal_yieldPerHa"), value = perHa > 0 and F.formatVolume(perHa) or "-"},
        {label = T("cal_pricePer1000"), value = price > 0 and F.formatPrice(price) or "-"},
        {label = T("cal_valuePerHa"), value = perHa > 0 and price > 0 and F.formatMoney(perHa * price) or "-", color = "accent"},
        {label = T("cal_seedPerHa"), value = crop.seedUsagePerSqm > 0 and F.formatVolume(FOCrops.seedLiters(crop, 1)) or "-"},
        {label = T("cal_regrows"), value = crop.regrows and T("ui_yes") or T("ui_no")},
        {label = T("cal_group"), value = T("group_" .. crop.group)},
    }
    local fieldsWith = {}
    for _, info in ipairs(FOFields.getOwn()) do
        if info.crop ~= nil and info.crop.index == crop.index then
            table.insert(fieldsWith, info.name)
        end
    end
    if #fieldsWith > 0 then
        table.insert(lines, {label = T("cal_onFields"), value = table.concat(fieldsWith, ", ")})
    end
    return {title = crop.title, sub = T("cal_cropSub"), image = crop.icon, icon = "leaf",
            badge = crop.sow[F.now().period] and {text = T("cal_sowNow"), color = "good"}
                or (harvest ~= nil and harvest[F.now().period] and {text = T("cal_harvestNow"), color = "accent"} or nil),
            lines = lines, notes = T("cal_legend"),
            actions = {{text = T("cal_planIt"), run = function(_, c) c.open("plan", "plan") end}}}
end

---------------------------------------------------------------------------------------------------------------------

local function buildCrops(ctx)
    local now = F.now()
    local rows = {}
    local sowNow, harvestNow = 0, 0
    for _, crop in ipairs(FOCrops.getPlantable()) do
        local harvest = FOCrops.getHarvest(crop)
        if crop.sow[now.period] then sowNow = sowNow + 1 end
        if harvest ~= nil and harvest[now.period] then harvestNow = harvestNow + 1 end
        local price = FOCrops.bestPrice(crop)
        local perHa = FOCrops.expectedLiters(crop, 1, 1) * price
        table.insert(rows, {
            key = crop.name,
            icon = cropRowIcon(crop),
            cells = {
                crop = crop.title,
                months = strip(crop.sow, harvest, now),
                sow = {text = FOCrops.rangeText(crop.sow), color = "good"},
                value = perHa > 0 and F.formatMoney(perHa) or "-",
            },
            sort = {crop = F.lower(crop.title), value = perHa, sow = FOCrops.monthsUntil(crop.sow, now.period) or 99},
        })
    end
    return {
        kpis = {
            {label = T("cal_kpiMonth"), value = F.periodName(now.period), sub = FarmOps.seasonName(now.period), icon = "calendar"},
            {label = T("cal_kpiSowNow"), value = tostring(sowNow), sub = T("cal_kpiCrops"), color = "good", icon = "plus"},
            {label = T("cal_kpiHarvestNow"), value = tostring(harvestNow), sub = T("cal_kpiCrops"), color = "accent", icon = "wheat"},
            {label = T("cal_kpiLegend"), value = T("cal_letterSow") .. "  ·  " .. T("cal_letterHarvest"), sub = T("cal_kpiLegendSub"), color = "info", icon = "info"},
        },
        columns = {
            {key = "crop", title = T("fld_colCrop"), w = 150},
            {key = "months", title = monthsHeader(), w = 420, kind = "months", sort = false},
            {key = "sow", title = T("cal_colSow")},
            {key = "value", title = T("cal_colValuePerHa"), w = 120, align = "right"},
        },
        rows = rows,
        sort = {key = "crop"},
        empty = T("cal_noCrops"),
        detail = function(row) return FOCrops.detail(FOCrops.byName(row.key)) end,
    }
end

-- the legend of My fields' strip, with this language's letters
local function legendFields()
    local sow, harvest = T("cal_letterSow"), T("cal_letterHarvest")
    return T("cal_legendFields", sow, harvest, sow, harvest)
end

local function buildFields(ctx)
    local now = F.now()
    local rows = {}
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = info.crop
        local harvest = crop ~= nil and FOCrops.getHarvest(crop) or nil
        local year = crop == nil and now.year or now.year + 1
        local planned = FOShared.getPlannedCrop(info.id, year)
        local plannedCrop = planned ~= nil and FOCrops.byName(planned) or nil
        table.insert(rows, {
            key = info.id,
            icon = crop ~= nil and crop.icon ~= nil and {file = crop.icon, cell = "field"} or "field",
            cells = {
                field = FOFields.displayName(info),
                now = crop ~= nil and crop.title or {text = "-", color = "faint"},
                months = strip(plannedCrop ~= nil and plannedCrop.sow or nil,
                    (crop ~= nil and info.growthKind ~= "harvested") and harvest or nil, now),
                next = plannedCrop ~= nil and {text = plannedCrop.title, color = "good"} or {text = T("cal_unplanned"), color = "faint"},
            },
            sort = {field = info.number},
        })
    end
    return {
        kpis = {
            {label = T("cal_kpiMonth"), value = F.periodName(now.period), sub = T("ui_year", now.year), icon = "calendar"},
            {label = T("cal_kpiLegend"), value = T("cal_letterSow") .. "  ·  " .. T("cal_letterHarvest"), sub = T("cal_kpiLegendFields"), color = "info", icon = "info"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 90},
            {key = "now", title = T("cal_colNow"), w = 140},
            {key = "months", title = monthsHeader(), w = 420, kind = "months", sort = false},
            {key = "next", title = T("cal_colNext")},
        },
        rows = rows,
        sort = {key = "field"},
        empty = T("fld_noFields"),
        summary = {title = T("tab_calendar_fields"), icon = "calendar", notes = legendFields()},
        detail = function(row, c)
            local d = FOFields.detail(FOFields.byId(row.key), c)
            -- the strip's letters, under the field's own notes
            if d ~= nil then
                d.notes = (d.notes ~= nil and d.notes ~= "" and (d.notes .. "\n") or "") .. legendFields()
            end
            return d
        end,
    }
end

local function textOfCell(value)
    if type(value) == "table" then
        return value.text
    end
    return value
end

local function buildMonth(ctx)
    local now = F.now()
    local rows = {}
    local sowable, harvestable = 0, 0
    for _, crop in ipairs(FOCrops.getPlantable()) do
        local harvest = FOCrops.getHarvest(crop)
        if crop.sow[now.period] then
            sowable = sowable + 1
            local last = not crop.sow[now.period % 12 + 1]
            table.insert(rows, {key = "sow_" .. crop.name, icon = cropRowIcon(crop),
                cells = {kind = {text = T("cal_kindSow"), color = "good"}, item = crop.title,
                         info = {text = last and T("cal_lastMonth") or FOCrops.rangeText(crop.sow), color = last and "warn" or "dim"}},
                sort = {kind = 2, item = F.lower(crop.title)}, crop = crop})
        end
        if harvest ~= nil and harvest[now.period] then
            harvestable = harvestable + 1
            table.insert(rows, {key = "harvest_" .. crop.name, icon = cropRowIcon(crop),
                cells = {kind = {text = T("cal_kindHarvest"), color = "accent"}, item = crop.title,
                         info = {text = FOCrops.rangeText(harvest), color = "dim"}},
                sort = {kind = 3, item = F.lower(crop.title)}, crop = crop})
        end
    end
    local due = 0
    for _, info in ipairs(FOFields.getOwn()) do
        if info.topNeed ~= nil and info.topNeed.priority >= 55 then
            due = due + 1
            table.insert(rows, {key = "field_" .. tostring(info.id), icon = FOFields.WORK_ICON[info.topNeed.key] or "field",
                cells = {kind = {text = T("cal_kindField"), color = "warn"}, item = FOFields.displayName(info),
                         info = FOFields.needText(info.topNeed)},
                sort = {kind = 1, item = info.number}, fieldId = info.id})
        end
    end
    if FOContracts ~= nil and FOContracts.getActive ~= nil then
        for _, contract in ipairs(FOContracts.getActive() or {}) do
            table.insert(rows, {key = "contract_" .. tostring(contract.key), icon = "contract",
                cells = {kind = {text = T("cal_kindContract"), color = "info"}, item = tostring(contract.title or "?"),
                         info = contract.progress ~= nil and F.formatPercent(contract.progress) or ""},
                sort = {kind = 4, item = F.lower(contract.title)}})
        end
    end
    local daysLeft = math.max(0, (now.daysPerPeriod or 1) - (now.day or 1))
    return {
        kpis = {
            {label = T("cal_kpiMonth"), value = F.periodName(now.period), sub = T("cal_daysLeft", daysLeft), icon = "calendar"},
            {label = T("cal_kpiSowNow"), value = tostring(sowable), sub = T("cal_kpiCrops"), color = "good", icon = "plus"},
            {label = T("cal_kpiHarvestNow"), value = tostring(harvestable), sub = T("cal_kpiCrops"), color = "accent", icon = "wheat"},
            {label = T("cal_kpiDue"), value = tostring(due), sub = T("cal_kpiDueSub"), color = due > 0 and "warn" or "good", icon = "work"},
        },
        columns = {
            {key = "kind", title = T("cal_colWhat"), w = 140, kind = "badge"},
            {key = "item", title = T("cal_colItem"), w = 220},
            {key = "info", title = T("cal_colInfo")},
        },
        rows = rows,
        sort = {key = "kind"},
        empty = T("cal_quietMonth"),
        detail = function(row, c)
            if row.crop ~= nil then
                return FOCrops.detail(row.crop)
            elseif row.fieldId ~= nil then
                return FOFields.detail(FOFields.byId(row.fieldId), c)
            end
            return {title = textOfCell(row.cells.item), sub = "", icon = row.icon,
                    actions = {{text = T("ui_open"), run = function(_, c2) c2.open("contracts", "active") end}}}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- Shared bits of the new tabs
---------------------------------------------------------------------------------------------------------------------

local function shorten(text, max)
    text = tostring(text or "")
    local length = utf8Strlen ~= nil and utf8Strlen(text) or string.len(text)
    if length <= max then
        return text
    end
    if utf8Substr ~= nil then
        return utf8Substr(text, 0, max - 3) .. "..."
    end
    return string.sub(text, 1, max - 3) .. "..."
end

local function trim(text)
    return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

-- the year a month (period) ahead belongs to: the game's year starts in March (period 1)
local function yearOf(period, now)
    if period >= now.period then
        return now.year
    end
    return now.year + 1
end

-- a list of names as one cell: "Wheat, Barley (+2)"
local function namesCell(names, max)
    if #names == 0 then
        return {text = "-", color = "faint"}
    end
    local text = names[1]
    for i = 2, #names do
        text = text .. ", " .. names[i]
    end
    return shorten(text, max or 26)
end

---------------------------------------------------------------------------------------------------------------------
-- year
---------------------------------------------------------------------------------------------------------------------

-- adds a crop's field to a month's group (one entry per crop)
local function addToGroup(month, listName, title, fieldText, areaHa)
    local groups = month[listName]
    for _, g in ipairs(groups) do
        if g.title == title then
            table.insert(g.fields, fieldText)
            g.areaHa = g.areaHa + (areaHa or 0)
            return
        end
    end
    table.insert(groups, {title = title, fields = {fieldText}, areaHa = areaHa or 0})
end

local function seasonOf(fillTypeIndex)
    if FOMarket ~= nil and FOMarket.getSeason ~= nil then
        return FOMarket.getSeason(fillTypeIndex)
    end
    local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    local factors = fillType ~= nil and fillType.economy ~= nil and fillType.economy.factors or nil
    if type(factors) ~= "table" then
        return nil
    end
    local list = {}
    for p = 1, 12 do
        list[p] = tonumber(factors[p])
        if list[p] == nil then
            return nil
        end
    end
    return list
end

local function stockTotals()
    if FOMarket ~= nil and FOMarket.getStock ~= nil then
        return FOMarket.getStock()
    elseif FOStorage ~= nil and FOStorage.getTotals ~= nil then
        return FOStorage.getTotals() or {}
    end
    return {}
end

local function unitPrice(fillTypeIndex)
    local price = FOMarket ~= nil and FOMarket.getBestPrice ~= nil and FOMarket.getBestPrice(fillTypeIndex) or nil
    if price == nil and FOMarket ~= nil and FOMarket.getBasePrice ~= nil then
        price = FOMarket.getBasePrice(fillTypeIndex)
    end
    if price == nil then
        local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
        price = fillType ~= nil and fillType.pricePerLiter or 0
    end
    return price or 0
end

-- everything the next 12 months hold: months[period] = {sow, harvest, plannedHarvest, sell, contracts, births, reminders}
local function collectYear(now)
    local months = {}
    for p = 1, 12 do
        months[p] = {period = p, ahead = (p - now.period) % 12, year = yearOf(p, now), sow = {}, harvest = {},
                     plannedHarvest = {}, sell = {}, contracts = {}, births = {}, reminders = {}}
    end
    for _, info in ipairs(FOFields.getOwn()) do
        local fieldText = FOFields.displayName(info)
        local crop = info.crop
        local growing = crop ~= nil and info.growthKind ~= "harvested" and info.growthKind ~= "withered"
        if growing then
            local harvest = FOCrops.getHarvest(crop)
            local ahead = nil
            if info.growthKind == "ready" or info.growthKind == "prepare" then
                ahead = 0
            elseif harvest ~= nil then
                ahead = FOCrops.monthsUntil(harvest, now.period)
            end
            if ahead ~= nil then
                addToGroup(months[(now.period - 1 + ahead) % 12 + 1], "harvest", crop.title, fieldText, info.areaHa)
            end
        end
        -- the plan: sowing months of the crop planned for that month's year; its harvest after the first sowing month
        for p = 1, 12 do
            local planned = FOShared.getPlannedCrop(info.id, months[p].year)
            local plannedCrop = planned ~= nil and FOCrops.byName(planned) or nil
            if plannedCrop ~= nil and plannedCrop.sow ~= nil and plannedCrop.sow[p] then
                addToGroup(months[p], "sow", plannedCrop.title, fieldText, info.areaHa)
            end
        end
        local nextYearPlan = FOShared.getPlannedCrop(info.id, crop == nil and now.year or now.year + 1)
        local planCrop = not growing and nextYearPlan ~= nil and FOCrops.byName(nextYearPlan) or nil
        local sowAhead = planCrop ~= nil and FOCrops.monthsUntil(planCrop.sow, now.period) or nil
        local planHarvest = planCrop ~= nil and FOCrops.getHarvest(planCrop) or nil
        if sowAhead ~= nil and planHarvest ~= nil then
            for i = sowAhead + 1, 11 do
                local p = (now.period - 1 + i) % 12 + 1
                if planHarvest[p] then
                    addToGroup(months[p], "plannedHarvest", planCrop.title, fieldText, info.areaHa)
                    break
                end
            end
        end
    end
    if FOContracts ~= nil and FOContracts.getActive ~= nil then
        local d = math.max(now.daysPerPeriod or 1, 1)
        for _, c in ipairs(FOContracts.getActive() or {}) do
            local minutes = tonumber(c.minutesLeft)
            if minutes ~= nil and minutes >= 0 then
                local ahead = math.floor(((now.day or 1) - 1 + minutes / 1440) / d)
                if ahead < 12 then
                    table.insert(months[(now.period - 1 + ahead) % 12 + 1].contracts, c)
                end
            end
        end
    end
    if FOAnimals ~= nil and FOAnimals.getHerds ~= nil then
        for _, herd in ipairs(FOAnimals.getHerds() or {}) do
            local m = tonumber(herd.monthsToBirth)
            if m ~= nil and m >= 1 and m < 12 and (tonumber(herd.births) or 0) > 0 then
                local barnName = herd.barn ~= nil and herd.barn.name or "?"
                table.insert(months[(now.period - 1 + m) % 12 + 1].births,
                    {title = tostring(herd.title or "?"), barn = barnName, count = tonumber(herd.births) or 0, key = herd.key})
            end
        end
    end
    for fillTypeIndex, liters in pairs(stockTotals()) do
        local season = (tonumber(liters) or 0) > 0 and seasonOf(fillTypeIndex) or nil
        if season ~= nil and season[now.period] ~= nil and season[now.period] > 0 then
            local best = now.period
            for i = 0, 11 do
                local p = (now.period - 1 + i) % 12 + 1
                if season[p] > season[best] + 0.0001 then
                    best = p
                end
            end
            local gain = season[best] / season[now.period] - 1
            table.insert(months[best].sell, {fillTypeIndex = fillTypeIndex, title = F.getFillTypeTitle(fillTypeIndex),
                liters = liters, gain = gain, value = liters * unitPrice(fillTypeIndex) * (1 + gain)})
        end
    end
    if FOReminders ~= nil and FOReminders.getReminders ~= nil then
        for _, r in ipairs(FOReminders.getReminders()) do
            local p = tonumber(r.period)
            if p ~= nil and months[p] ~= nil and r.state ~= "done" then
                table.insert(months[p].reminders, r)
            end
        end
    end
    for p = 1, 12 do
        F.sortBy(months[p].sell, function(s) return s.value end, true)
    end
    return months
end

local function groupNames(groups)
    local names = {}
    for _, g in ipairs(groups) do
        table.insert(names, g.title)
    end
    return names
end

local function otherCell(m)
    local parts = {}
    if #m.contracts > 0 then
        table.insert(parts, T("cal_yearContracts", #m.contracts))
    end
    local births = 0
    for _, b in ipairs(m.births) do
        births = births + b.count
    end
    if births > 0 then
        table.insert(parts, T("cal_yearBirths", births))
    end
    if #m.reminders > 0 then
        table.insert(parts, T("cal_yearReminders", #m.reminders))
    end
    if #parts == 0 then
        return {text = "-", color = "faint"}
    end
    return table.concat(parts, "  ·  ")
end

local function monthDetail(m, now)
    local lines = {}
    local function add(line)
        if #lines < 13 then
            table.insert(lines, line)
        end
    end
    local function section(title, entries, color)
        if #entries == 0 then
            return
        end
        add({label = title, value = "", header = true})
        for _, e in ipairs(entries) do
            add({label = e.label, value = e.value, color = color})
        end
    end
    local function groupEntries(groups)
        local out = {}
        for _, g in ipairs(groups) do
            table.insert(out, {label = g.title, value = shorten(table.concat(g.fields, ", "), 30) .. "  ·  " .. F.formatArea(g.areaHa, 1)})
        end
        return out
    end
    section(T("cal_yearSow"), groupEntries(m.sow), "good")
    section(T("cal_yearHarvest"), groupEntries(m.harvest), "accent")
    section(T("cal_yearPlannedHarvest"), groupEntries(m.plannedHarvest), "dim")
    local sell = {}
    for _, s in ipairs(m.sell) do
        table.insert(sell, {label = s.title, value = (s.gain > 0.005 and T("cal_yearGain", F.formatPercent(s.gain)) or T("cal_yearSellNow"))
            .. "  ·  " .. F.formatVolumeShort(s.liters)})
    end
    section(T("cal_yearSell"), sell, "info")
    local other = {}
    for _, c in ipairs(m.contracts) do
        table.insert(other, {label = T("cal_kindContract"), value = shorten(c.title or "?", 34)})
    end
    for _, b in ipairs(m.births) do
        table.insert(other, {label = T("cal_yearBirthsOf", b.title), value = T("cal_yearBirthsIn", b.count, b.barn)})
    end
    for _, r in ipairs(m.reminders) do
        table.insert(other, {label = FOReminders.dateText(r), value = shorten(r.text, 34)})
    end
    section(T("cal_yearOther"), other, "text")
    local actions = {}
    if #m.sow > 0 or #m.plannedHarvest > 0 then
        table.insert(actions, {text = T("module_plan"), run = function(_, c) c.open("plan", "plan") end})
    end
    if #m.sell > 0 then
        table.insert(actions, {text = T("module_market"), run = function(_, c) c.open("market", "prices") end})
    end
    if #m.reminders > 0 then
        table.insert(actions, {text = T("tab_calendar_schedule"), run = function(_, c) c.open("calendar", "schedule", m.reminders[1].key) end})
    elseif #m.births > 0 then
        table.insert(actions, {text = T("module_animals"), run = function(_, c) c.open("animals", "breeding", m.births[1].key) end})
    end
    return {
        title = F.periodName(m.period) .. "  ·  " .. T("ui_year", m.year),
        sub = m.ahead == 0 and T("cal_yearThisMonth") or T("cal_yearAhead", m.ahead),
        icon = "calendar",
        iconColor = m.ahead == 0 and "accent" or "dim",
        badge = {text = F.seasonName(m.period), color = "info"},
        lines = lines,
        notes = #lines == 0 and T("cal_yearQuiet") or nil,
        actions = actions,
    }
end

local function buildYear(ctx)
    local now = F.now()
    local months = collectYear(now)
    local rows = {}
    local sowFields, harvestFields, births, reminders = 0, 0, 0, 0
    for p = 1, 12 do
        local m = months[p]
        for _, g in ipairs(m.sow) do
            sowFields = sowFields + #g.fields
        end
        for _, g in ipairs(m.harvest) do
            harvestFields = harvestFields + #g.fields
        end
        for _, b in ipairs(m.births) do
            births = births + b.count
        end
        reminders = reminders + #m.reminders
        local sellNames = {}
        for _, s in ipairs(m.sell) do
            table.insert(sellNames, s.title)
        end
        local harvestNames, seenNames = {}, {}
        for _, list in ipairs({groupNames(m.harvest), groupNames(m.plannedHarvest)}) do
            for _, name in ipairs(list) do
                if not seenNames[name] then
                    seenNames[name] = true
                    table.insert(harvestNames, name)
                end
            end
        end
        local label = F.periodName(p) .. "  ·  " .. T("ui_yearShort", m.year)
        table.insert(rows, {
            key = "m" .. p,
            icon = m.ahead == 0 and "star" or "calendar",
            iconColor = m.ahead == 0 and "accent" or "dim",
            cells = {
                month = m.ahead == 0 and {text = label, color = "accent"} or label,
                sow = #m.sow > 0 and {text = shorten(table.concat(groupNames(m.sow), ", "), 26), color = "good"}
                    or {text = "-", color = "faint"},
                harvest = namesCell(harvestNames),
                sell = #sellNames > 0 and {text = shorten(table.concat(sellNames, ", "), 26), color = "info"} or {text = "-", color = "faint"},
                other = otherCell(m),
            },
            sort = {month = m.ahead, sow = #m.sow, harvest = #m.harvest + #m.plannedHarvest, sell = #m.sell,
                    other = #m.contracts + #m.births + #m.reminders},
        })
    end
    local byKey = {}
    for p = 1, 12 do
        byKey["m" .. p] = months[p]
    end
    return {
        kpis = {
            {label = T("cal_kpiMonth"), value = F.periodName(now.period), sub = T("ui_year", now.year), icon = "calendar"},
            {label = T("cal_kpiSowPlanned"), value = tostring(sowFields), sub = T("cal_kpiSowPlannedSub"), color = "good", icon = "plus"},
            {label = T("cal_kpiHarvestAhead"), value = tostring(harvestFields), sub = T("cal_kpiHarvestAheadSub"), color = "accent",
             icon = "wheat"},
            {label = T("cal_kpiBirths"), value = tostring(births), sub = T("cal_kpiBirthsSub"), color = "info", icon = "animal"},
            {label = T("cal_kpiReminders"), value = tostring(reminders), sub = T("cal_kpiRemindersSub"), color = "warn", icon = "clock"},
        },
        columns = {
            {key = "month", title = T("cal_colMonth"), w = 170},
            {key = "sow", title = T("cal_yearSow"), w = 170},
            {key = "harvest", title = T("cal_yearHarvest"), w = 170},
            {key = "sell", title = T("cal_yearSell"), w = 170},
            {key = "other", title = T("cal_yearOther")},
        },
        rows = rows,
        sort = {key = "month"},
        empty = T("cal_yearQuiet"),
        detail = function(row) return byKey[row.key] ~= nil and monthDetail(byKey[row.key], now) or nil end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- schedule (reminders)
---------------------------------------------------------------------------------------------------------------------

-- link choices for a new reminder: none, the own field the player stands on, the modules
local function linkChoices()
    local choices = {{id = "none"}}
    local x, z = F.getPlayerPosition()
    local here = x ~= nil and FOFields.at ~= nil and FOFields.at(x, z) or nil
    local field = here ~= nil and here.field or nil
    if field ~= nil and field.isOwn and field.id ~= nil then
        table.insert(choices, {id = "field", fieldId = field.id, text = FOFields.displayName(field)})
    end
    for _, id in ipairs(FOReminders.LINKS) do
        if F.getModule(id) ~= nil then
            table.insert(choices, {id = id, module = id, text = F.moduleTitle(F.getModule(id))})
        end
    end
    return choices
end

local function linkChoiceText(choice)
    if choice == nil or choice.id == "none" then
        return T("cal_remNoLink")
    end
    return choice.text
end

-- the date the new reminder gets (kept per tab); starts today
local function newDate(ctx, now)
    local state = ctx.state
    local d = math.max(now.daysPerPeriod or 1, 1)
    state.newPeriod = state.newPeriod or now.period
    state.newDay = math.min(state.newDay or now.day, d)
    return state.newPeriod, state.newDay
end

local function newDateText(ctx, now)
    local period, day = newDate(ctx, now)
    local text = F.periodName(period)
    if (now.daysPerPeriod or 1) > 1 then
        text = text .. " " .. tostring(day)
    end
    return text
end

local function stepNewDate(ctx)
    local now = F.now()
    local d = math.max(now.daysPerPeriod or 1, 1)
    local period, day = newDate(ctx, now)
    local step = math.max(1, math.floor(d / 4))
    day = day + step
    if day > d then
        day = 1
        period = period % 12 + 1
    end
    ctx.state.newPeriod, ctx.state.newDay = period, day
    return true
end

local function addReminder(ctx, yearly)
    local now = F.now()
    local period, day = newDate(ctx, now)
    local choices = linkChoices()
    local choice = choices[ctx.state.link or 1] or choices[1]
    ctx.askText(T("cal_remAsk", newDateText(ctx, now)), "", function(text)
        text = trim(text)
        if text == "" then
            ctx.toast(T("cal_remEmpty"), "warn")
            return false
        end
        local year = 0
        if not yearly then
            year = yearOf(period, now)
            if period == now.period and day < now.day then
                year = now.year + 1
            end
        end
        if utf8Strlen ~= nil and utf8Substr ~= nil and utf8Strlen(text) > FOReminders.MAX_TEXT then
            text = utf8Substr(text, 0, FOReminders.MAX_TEXT)
        end
        local ok = FOReminders.addReminder({text = text, period = period, day = day,
            year = year, fieldId = choice.fieldId or 0, module = choice.module or "", author = FOShared.getOwnName()})
        if not ok then
            ctx.toast(T("ui_notAllowed"), "bad")
            return false
        end
        ctx.toast(F.isMultiplayer() and not F.isServer() and T("ui_sent") or T("cal_remAdded"), "good")
        return true
    end)
    return false
end

local function newReminderDetail(ctx, counts)
    local now = F.now()
    local choices = linkChoices()
    local choice = choices[ctx.state.link or 1] or choices[1]
    return {
        title = T("cal_remNew"),
        sub = T("cal_remNewSub"),
        icon = "plus",
        iconColor = "accent",
        lines = {
            {label = T("cal_remDate"), value = newDateText(ctx, now), color = "accent"},
            {label = T("cal_remLink"), value = linkChoiceText(choice)},
            {label = T("cal_remOpen"), value = tostring(counts.open), color = counts.open > 0 and "warn" or "faint"},
            {label = T("cal_remRoom"), value = T("cal_remRoomValue", counts.total, FOReminders.MAX_REMINDERS)},
        },
        notes = T("cal_remNewNote"),
        actions = {
            {text = T("cal_remAddOnce"), run = function(_, c) return addReminder(c, false) end},
            {text = T("cal_remAddYearly"), run = function(_, c) return addReminder(c, true) end},
            {text = T("cal_remNextDate"), run = function(_, c) return stepNewDate(c) end},
        },
    }
end

local function openLink(c, r)
    if r.fieldId ~= nil then
        c.open("fields", "list", r.fieldId)
    elseif r.module ~= nil then
        c.open(r.module)
    end
end

local function reminderDetail(r)
    if r == nil then
        return nil
    end
    local lines = {
        {label = T("cal_remDate"), value = FOReminders.dateText(r), color = "accent"},
        {label = T("cal_remWhen"), value = FOReminders.whenText(r), color = FOReminders.STATE_COLOR[r.state]},
        {label = T("cal_remLink"), value = FOReminders.linkText(r) or T("cal_remNoLink")},
        {label = T("cal_remAuthor"), value = tostring(r.author or "-")},
    }
    local gid = r.gid
    local actions = {
        {text = r.state == "done" and T("cal_remUndo") or T("cal_remDone"), run = function(_, c)
            local current = FOReminders.getReminder(gid, c.farmId)
            if current ~= nil and not FOReminders.setReminderDone(current, current.state ~= "done") then
                c.toast(T("ui_notAllowed"), "bad")
            end
            return true
        end},
    }
    if FOReminders.linkText(r) ~= nil then
        table.insert(actions, {text = T("cal_remOpenLink", FOReminders.linkText(r)), run = function(_, c) openLink(c, r) end})
    else
        table.insert(actions, {text = T("cal_remLater"), run = function(_, c)
            local current = FOReminders.getReminder(gid, c.farmId)
            if current ~= nil and not FOReminders.moveReminder(current, 1) then
                c.toast(T("ui_notAllowed"), "bad")
            end
            return true
        end})
    end
    table.insert(actions, {text = T("cal_remDelete"), run = function(_, c)
        c.confirm(T("cal_remDeleteConfirm", shorten(r.text, 50)), function()
            FOReminders.removeReminder(gid)
            return true
        end)
        return false
    end})
    return {
        title = shorten(r.text, 40),
        sub = T("cal_remSub"),
        icon = "clock",
        iconColor = FOReminders.STATE_COLOR[r.state] or "accent",
        badge = FOReminders.stateBadge(r),
        lines = lines,
        notes = r.text,
        actions = actions,
    }
end

local function buildSchedule(ctx)
    local reminders = FOReminders.getReminders(ctx.farmId)
    local counts = {total = #reminders, open = 0, due = 0, done = 0, linked = 0}
    local rows = {{key = "new", icon = "plus", iconColor = "accent", cells = {text = {text = T("cal_remNewRow"), color = "accent"}},
                   sort = {date = -1, text = "", link = "", when = -1e9, state = -1}}}
    local byKey = {}
    for _, r in ipairs(reminders) do
        byKey[r.key] = r
        if r.state == "done" then
            counts.done = counts.done + 1
        else
            counts.open = counts.open + 1
        end
        if r.state == "due" or r.state == "overdue" then
            counts.due = counts.due + 1
        end
        local link = FOReminders.linkText(r)
        if link ~= nil then
            counts.linked = counts.linked + 1
        end
        table.insert(rows, {
            key = r.key,
            icon = "clock",
            iconColor = FOReminders.STATE_COLOR[r.state] or "dim",
            dim = r.state == "done",
            cells = {
                date = FOReminders.dateText(r),
                text = shorten(r.text, 46),
                link = link ~= nil and link or {text = "-", color = "faint"},
                when = {text = FOReminders.whenText(r), color = FOReminders.STATE_COLOR[r.state] or "dim"},
                state = FOReminders.stateBadge(r),
            },
            sort = {date = (tonumber(r.period) or 0) * 100 + (tonumber(r.day) or 0), text = F.lower(r.text), link = F.lower(link or "~"),
                    when = (FOReminders.STATE_ORDER[r.state] or 9) * 100000 + (r.daysUntil or 0), state = FOReminders.STATE_ORDER[r.state] or 9},
        })
    end
    local choices = linkChoices()
    if ctx.state.link == nil or choices[ctx.state.link] == nil then
        ctx.state.link = 1
    end
    return {
        live = false,
        kpis = {
            {label = T("cal_kpiRemOpen"), value = tostring(counts.open), sub = T("cal_kpiRemOpenSub"), color = counts.open > 0 and "info" or "faint",
             icon = "clock"},
            {label = T("cal_kpiRemDue"), value = tostring(counts.due), sub = T("cal_kpiRemDueSub"), color = counts.due > 0 and "warn" or "good",
             icon = "bell"},
            {label = T("cal_kpiRemDone"), value = tostring(counts.done), sub = T("cal_kpiRemDoneSub"), color = "good", icon = "check",
             progress = counts.total > 0 and counts.done / counts.total or 0},
            {label = T("cal_kpiRemLinked"), value = tostring(counts.linked), sub = T("cal_kpiRemLinkedSub"), icon = "link"},
        },
        columns = {
            {key = "date", title = T("cal_remDate"), w = 170},
            {key = "text", title = T("cal_remText")},
            {key = "link", title = T("cal_remLink"), w = 140},
            {key = "when", title = T("cal_remWhen"), w = 130},
            {key = "state", title = T("cal_remState"), w = 120, kind = "badge"},
        },
        rows = rows,
        sort = {key = "when"},
        empty = T("cal_remNone"),
        summary = newReminderDetail(ctx, counts),
        detail = function(row, c)
            if row.key == "new" then
                return newReminderDetail(c, counts)
            end
            return reminderDetail(byKey[row.key])
        end,
        tabAction = {text = T("cal_remLinkButton", linkChoiceText(choices[ctx.state.link])), run = function(c)
            c.state.link = c.state.link % #linkChoices() + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- weather (the game's forecast)
---------------------------------------------------------------------------------------------------------------------

local WET = {RAIN = true, SNOW = true, HAIL = true, THUNDER = true, STORM = true, TWISTER = true}
local HEAVY = {SNOW = true, HAIL = true, THUNDER = true, STORM = true, TWISTER = true}
local WEATHER_TEXT = {SUN = "cal_w_sun", CLOUDY = "cal_w_cloudy", RAIN = "cal_w_rain", SNOW = "cal_w_snow", FOG = "cal_w_fog",
                      HAIL = "cal_w_hail", THUNDER = "cal_w_storm", STORM = "cal_w_storm", TWISTER = "cal_w_twister"}
local WEATHER_ICON = {SUN = "sun", CLOUDY = "cloud", RAIN = "rain", SNOW = "snow", FOG = "cloud", HAIL = "rain", THUNDER = "bolt",
                      STORM = "bolt", TWISTER = "bolt"}
local WEATHER_COLOR = {SUN = "warn", CLOUDY = "dim", RAIN = "info", SNOW = "text", FOG = "dim", HAIL = "bad", THUNDER = "bad",
                       STORM = "bad", TWISTER = "bad"}
local HOURS = {0, 3, 6, 9, 12, 18}
local DAYS = 6
local HOUR_MS = 3600000
local DAY_MS = 24 * HOUR_MS

local function weatherObject()
    local env = F.getEnvironment()
    return env ~= nil and env.weather or nil, env
end

-- the name of a weather type (the game's index, table or name): "SUN", "RAIN", ...
local function weatherName(value)
    if value == nil then
        return nil
    end
    local name
    if type(value) == "string" then
        name = value
    elseif type(value) == "table" then
        name = value.name
    elseif type(value) == "number" then
        if g_weatherTypeManager ~= nil and g_weatherTypeManager.getWeatherTypeByIndex ~= nil then
            local wt = g_weatherTypeManager:getWeatherTypeByIndex(value)
            name = type(wt) == "table" and wt.name or nil
        end
        if name == nil and type(WeatherType) == "table" then
            for k, v in pairs(WeatherType) do
                if v == value and type(k) == "string" then
                    name = k
                end
            end
        end
    end
    return name ~= nil and string.upper(tostring(name)) or nil
end

local function weatherText(name)
    if name == nil then
        return T("cal_w_unknown")
    end
    local key = WEATHER_TEXT[name]
    if key ~= nil then
        return T(key)
    end
    return string.sub(name, 1, 1) .. string.lower(string.sub(name, 2))
end

-- the wind (m/s): the game tells listeners of its wind updater (VS); we keep the last value
FOCalendarWind = FOCalendarWind or {velocity = nil, updater = nil}
function FOCalendarWind:setWindValues(dirX, dirZ, velocity, cirrus)
    self.velocity = tonumber(velocity)
end

local function currentWind(weather)
    local updater = weather ~= nil and weather.windUpdater or nil
    if type(updater) ~= "table" then
        return nil
    end
    if FOCalendarWind.updater ~= updater and updater.addWindChangedListener ~= nil then
        FOCalendarWind.updater = updater
        FOCalendarWind.velocity = nil
        updater:addWindChangedListener(FOCalendarWind)
    end
    if FOCalendarWind.velocity ~= nil then
        return FOCalendarWind.velocity
    end
    return tonumber(updater.currentVelocity) or tonumber(updater.windVelocity)
end

local function number(v)
    return tonumber(v)
end

-- the weather at a time ahead (hours from now) or on a day ahead (at noon): {typeName, temp, tempMin, tempMax, wind}
local function weatherAhead(weather, env, hours, days)
    local w = {}
    local dayTime = tonumber(env.dayTime) or 0
    local day = tonumber(env.currentMonotonicDay) or 0
    if days ~= nil then
        dayTime, day = 12 * HOUR_MS, day + days
    else
        dayTime = dayTime + hours * HOUR_MS
    end
    if env.getDayAndDayTime ~= nil then
        -- returns (day, dayTime): AbstractMission.lua:774 names them endDay, endDayTime
        local d, t = env:getDayAndDayTime(dayTime, day)
        if t ~= nil and d ~= nil then
            dayTime, day = t, d
        end
    else
        while dayTime >= DAY_MS do
            dayTime, day = dayTime - DAY_MS, day + 1
        end
    end
    local forecast = weather.forecast
    local data
    if type(forecast) == "table" then
        if days ~= nil and forecast.getDailyForecast ~= nil then
            data = forecast:getDailyForecast(days)
        elseif days == nil and hours > 0 and forecast.getHourlyForecast ~= nil then
            data = forecast:getHourlyForecast(hours)
        elseif days == nil and hours == 0 and forecast.getCurrentWeather ~= nil then
            data = forecast:getCurrentWeather()
        end
    end
    if type(data) ~= "table" then
        data = {}
    end
    if days == nil and hours == 0 and weather.getCurrentWeatherType ~= nil then
        w.typeName = weatherName(weather:getCurrentWeatherType())
    end
    w.typeName = w.typeName or weatherName(data.weatherType)
    if w.typeName == nil and weather.getNextWeatherType ~= nil then
        w.typeName = weatherName(weather:getNextWeatherType(day, dayTime))
    end
    w.temp = number(data.temperature)
    w.tempMin = number(data.lowTemp) or number(data.minTemperature) or number(data.temperatureMin)
    w.tempMax = number(data.highTemp) or number(data.maxTemperature) or number(data.temperatureMax)
    w.wind = number(data.windSpeed) or number(data.windVelocity)
    if days == nil and hours == 0 then
        if w.temp == nil and weather.getCurrentTemperature ~= nil then
            w.temp = number(weather:getCurrentTemperature())
        end
        if w.tempMin == nil and weather.getCurrentMinMaxTemperatures ~= nil then
            local lo, hi = weather:getCurrentMinMaxTemperatures()
            w.tempMin, w.tempMax = number(lo), number(hi)
        end
        w.wind = w.wind or currentWind(weather)
        local rain = weather.getRainFallScale ~= nil and number(weather:getRainFallScale()) or nil
        if rain ~= nil and rain >= 0.02 and (w.typeName == nil or not WET[w.typeName]) then
            w.typeName = "RAIN"
        end
    end
    return w
end

-- which work suits the weather: spray, harvest, field (true / false; nil when the weather is unknown)
local function suits(w)
    local name = w.typeName
    if name == nil then
        return nil, nil, nil
    end
    local wet = WET[name] == true
    local frost = (w.tempMax ~= nil and w.tempMax < 0) or (w.tempMax == nil and w.temp ~= nil and w.temp < 0)
    local maxWind = tonumber(FOSettings.get("calSprayWind")) or 5
    local windy = w.wind ~= nil and w.wind > maxWind
    return not wet and not windy and not frost, not wet, not HEAVY[name] and not frost
end

local function windowBadge(spray, harvest, field)
    if spray == nil then
        return {text = T("cal_w_unknown"), color = "faint"}
    elseif spray and harvest and field then
        return {text = T("cal_winAll"), color = "good"}
    elseif harvest and field then
        return {text = T("cal_winNoSpray"), color = "info"}
    elseif field then
        return {text = T("cal_winFieldOnly"), color = "warn"}
    end
    return {text = T("cal_winWait"), color = "bad"}
end

local function suitsText(spray, harvest, field)
    local parts = {}
    if spray then
        table.insert(parts, T("cal_jobSpray"))
    end
    if harvest then
        table.insert(parts, T("cal_jobHarvest"))
    end
    if field then
        table.insert(parts, T("cal_jobField"))
    end
    if #parts == 0 then
        return {text = "-", color = "faint"}
    end
    return table.concat(parts, ", ")
end

local function tempText(w)
    if w.tempMin ~= nil and w.tempMax ~= nil and w.temp == nil then
        return F.formatTemperature(w.tempMin) .. " / " .. F.formatTemperature(w.tempMax)
    elseif w.temp ~= nil then
        return F.formatTemperature(w.temp)
    end
    return "-"
end

-- the forecast list (cached a few seconds): {{key, label, sub, hours, days, w, spray, harvest, field}, ...}
local function readForecast()
    return FOData.cached("calendar.forecast", 5000, function()
        local list = {}
        local weather, env = weatherObject()
        if weather == nil or env == nil then
            return list
        end
        local now = F.now()
        for _, h in ipairs(HOURS) do
            local w = weatherAhead(weather, env, h, nil)
            local item = {key = "h" .. h, hours = h, w = w}
            item.label = h == 0 and T("cal_wNow") or string.format("%02d:00", (now.hour + h) % 24)
            item.sub = h == 0 and F.formatClock(now) or T("cal_wInHours", h)
            item.spray, item.harvest, item.field = suits(w)
            table.insert(list, item)
        end
        for d = 1, DAYS do
            local w = weatherAhead(weather, env, nil, d)
            local item = {key = "d" .. d, days = d, hours = d * 24, w = w}
            item.label = d == 1 and T("cal_wTomorrow") or T("cal_wInDays", d)
            item.sub = T("cal_wDaySub")
            item.spray, item.harvest, item.field = suits(w)
            table.insert(list, item)
        end
        return list
    end)
end

-- hours until it gets wet (0 = wet now), nil when dry for the next 24 hours or unknown
local function hoursUntilWet()
    return FOData.cached("calendar.wetIn", 5000, function()
        local weather, env = weatherObject()
        if weather == nil or env == nil then
            return false
        end
        for h = 0, 24 do
            local w = weatherAhead(weather, env, h, nil)
            if w.typeName ~= nil and WET[w.typeName] then
                return h
            end
        end
        return false
    end) or nil
end

local function readyFields()
    local list = {}
    for _, info in ipairs(FOFields.getOwn()) do
        if info.growthKind == "ready" then
            table.insert(list, info)
        end
    end
    return list
end

local function forecastDetail(item)
    local w = item.w
    local lines = {
        {label = T("cal_wWeather"), value = weatherText(w.typeName), color = WEATHER_COLOR[w.typeName or ""] or "dim"},
        {label = T("cal_wTemp"), value = tempText(w)},
        {label = T("cal_wWind"), value = w.wind ~= nil and T("cal_windValue", F.formatNumber(w.wind, 1)) or T("ui_unknown"),
         color = w.wind ~= nil and "text" or "faint"},
        {label = T("cal_jobSpray"), value = item.spray and T("ui_yes") or T("ui_no"), color = item.spray and "good" or "bad"},
        {label = T("cal_jobHarvest"), value = item.harvest and T("ui_yes") or T("ui_no"), color = item.harvest and "good" or "bad"},
        {label = T("cal_jobField"), value = item.field and T("ui_yes") or T("ui_no"), color = item.field and "good" or "bad"},
    }
    if w.typeName == nil then
        for i = 4, 6 do
            lines[i].value, lines[i].color = T("ui_unknown"), "faint"
        end
    end
    return {
        title = item.label,
        sub = item.sub,
        icon = WEATHER_ICON[w.typeName or ""] or "cloud",
        iconColor = WEATHER_COLOR[w.typeName or ""] or "dim",
        badge = windowBadge(item.spray, item.harvest, item.field),
        lines = lines,
        notes = T("cal_wNote", F.formatNumber(tonumber(FOSettings.get("calSprayWind")) or 5, 0)),
        actions = {{text = T("module_work"), run = function(_, c) c.open("work", "list") end}},
    }
end

local function buildWeather(ctx)
    local list = readForecast()
    local rows = {}
    local byKey = {}
    local sprayDays, harvestDays = 0, 0
    for _, item in ipairs(list) do
        byKey[item.key] = item
        if item.days ~= nil and item.spray then
            sprayDays = sprayDays + 1
        end
        if item.days ~= nil and item.harvest then
            harvestDays = harvestDays + 1
        end
        local w = item.w
        table.insert(rows, {
            key = item.key,
            icon = WEATHER_ICON[w.typeName or ""] or "cloud",
            iconColor = WEATHER_COLOR[w.typeName or ""] or "dim",
            cells = {
                when = item.hours == 0 and {text = item.label, color = "accent"} or item.label,
                weather = {text = weatherText(w.typeName), color = WEATHER_COLOR[w.typeName or ""] or "faint"},
                temp = tempText(w),
                wind = w.wind ~= nil and T("cal_windValue", F.formatNumber(w.wind, 1)) or {text = "-", color = "faint"},
                window = windowBadge(item.spray, item.harvest, item.field),
                suits = suitsText(item.spray, item.harvest, item.field),
            },
            sort = {when = item.hours, weather = w.typeName or "~", temp = w.temp or w.tempMax or -99, wind = w.wind or -1,
                    window = (item.spray and 4 or 0) + (item.harvest and 2 or 0) + (item.field and 1 or 0)},
        })
    end
    local now = list[1] ~= nil and list[1].w or {}
    local wetIn = hoursUntilWet()
    local ready = readyFields()
    local dryText = wetIn == nil and T("cal_wDryLong") or (wetIn == 0 and T("cal_wWetNow") or T("cal_wInHours", wetIn))
    return {
        kpis = {
            {label = T("cal_wNow"), value = weatherText(now.typeName), sub = tempText(now), color = WEATHER_COLOR[now.typeName or ""] or "dim",
             icon = WEATHER_ICON[now.typeName or ""] or "cloud"},
            {label = T("cal_kpiNextRain"), value = dryText, sub = T("cal_kpiNextRainSub"),
             color = wetIn == nil and "good" or (wetIn <= 6 and "warn" or "info"), icon = "rain"},
            {label = T("cal_kpiSprayDays"), value = T("cal_kpiOfDays", sprayDays, DAYS), sub = T("cal_kpiSprayDaysSub"), color = "good",
             icon = "drop", progress = sprayDays / DAYS},
            {label = T("cal_kpiHarvestDays"), value = T("cal_kpiOfDays", harvestDays, DAYS), sub = T("cal_kpiHarvestDaysSub"),
             color = "accent", icon = "wheat", progress = harvestDays / DAYS},
            {label = T("cal_kpiReady"), value = tostring(#ready), sub = T("cal_kpiReadySub"), color = #ready > 0 and "warn" or "faint",
             icon = "field"},
        },
        columns = {
            {key = "when", title = T("cal_colWhen"), w = 130},
            {key = "weather", title = T("cal_wWeather"), w = 140},
            {key = "temp", title = T("cal_wTemp"), w = 130, align = "right"},
            {key = "wind", title = T("cal_wWind"), w = 90, align = "right"},
            {key = "window", title = T("cal_colWindow"), w = 160, kind = "badge"},
            {key = "suits", title = T("cal_colSuits")},
        },
        rows = rows,
        sort = {key = "when"},
        empty = T("cal_wNoForecast"),
        detail = function(row) return byKey[row.key] ~= nil and forecastDetail(byKey[row.key]) or nil end,
    }
end

-- rain coming while fields are ready to harvest (setting calRainAlert)
FOData.registerAlertSource("weather", function()
    if FOSettings.get("calRainAlert") == false then
        return {}
    end
    local ready = readyFields()
    if #ready == 0 then
        return {}
    end
    local wetIn = hoursUntilWet()
    if wetIn == nil or wetIn == 0 or wetIn > 6 then
        return {}
    end
    local names = {}
    for i, info in ipairs(ready) do
        if i <= 4 then
            table.insert(names, FOFields.displayName(info))
        end
    end
    return {{key = "weather_rainHarvest", severity = FOData.SEVERITY_WARN, module = "calendar", tab = "weather", rowKey = "h0",
             icon = "rain", title = T("cal_alertRain", wetIn, #ready), text = T("cal_alertRainText", table.concat(names, ", "))}}
end)

FarmOps.registerModule({
    id = "calendar",
    tabs = {
        {id = "crops", build = buildCrops},
        {id = "fields", build = buildFields},
        {id = "month", build = buildMonth},
        {id = "year", build = buildYear},
        {id = "schedule", build = buildSchedule},
        {id = "weather", build = buildWeather},
    },
})
