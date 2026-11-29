-- FASViewCalendar: the Calendar module (months March to February, as the game counts them).
--   crops   every crop: sowing months (S) and harvest months (H) on a 12-month strip, value per hectare
--   fields  your fields over the year: harvest months of what grows, sowing months of what is planned next
--   month   this month: what can be sown, what can be harvested, which fields are due
-- Sowing months: the game (FruitTypeDesc:getIsPlantableInPeriod). Harvest months: worked out from the crop's growth
-- table (FASCrops.getHarvest).

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local function strip(sow, harvest, now, extra)
    local months = {}
    for p = 1, 12 do
        local s = sow ~= nil and sow[p]
        local h = harvest ~= nil and harvest[p]
        local initial = string.sub(F.periodName(p, true), 1, 1)
        local cell
        if s and h then
            cell = {color = "info", text = "S H", alpha = 0.9}
        elseif s then
            cell = {color = "good", text = "S", alpha = 0.85}
        elseif h then
            cell = {color = "accent", text = "H", alpha = 0.9}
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
function FASCrops.detail(crop)
    if crop == nil then
        return nil
    end
    local harvest = FASCrops.getHarvest(crop)
    local price = FASCrops.bestPrice(crop)
    local perHa = FASCrops.expectedLiters(crop, 1, 1)
    local lines = {
        {label = T("cal_sowMonths"), value = FASCrops.rangeText(crop.sow), color = "good"},
        {label = T("cal_harvestMonths"), value = harvest ~= nil and FASCrops.rangeText(harvest) or T("ui_unknown"), color = "accent"},
        {label = T("cal_growthStages"), value = tostring(crop.numGrowthStates)},
        {label = T("cal_yieldPerHa"), value = perHa > 0 and F.formatVolume(perHa) or "-"},
        {label = T("cal_pricePer1000"), value = price > 0 and F.formatPrice(price) or "-"},
        {label = T("cal_valuePerHa"), value = perHa > 0 and price > 0 and F.formatMoney(perHa * price) or "-", color = "accent"},
        {label = T("cal_seedPerHa"), value = crop.seedUsagePerSqm > 0 and F.formatVolume(FASCrops.seedLiters(crop, 1)) or "-"},
        {label = T("cal_regrows"), value = crop.regrows and T("ui_yes") or T("ui_no")},
        {label = T("cal_group"), value = T("group_" .. crop.group)},
    }
    local fieldsWith = {}
    for _, info in ipairs(FASFields.getOwn()) do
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
    for _, crop in ipairs(FASCrops.getPlantable()) do
        local harvest = FASCrops.getHarvest(crop)
        if crop.sow[now.period] then sowNow = sowNow + 1 end
        if harvest ~= nil and harvest[now.period] then harvestNow = harvestNow + 1 end
        local price = FASCrops.bestPrice(crop)
        local perHa = FASCrops.expectedLiters(crop, 1, 1) * price
        table.insert(rows, {
            key = crop.name,
            icon = cropRowIcon(crop),
            cells = {
                crop = crop.title,
                months = strip(crop.sow, harvest, now),
                sow = {text = FASCrops.rangeText(crop.sow), color = "good"},
                value = perHa > 0 and F.formatMoney(perHa) or "-",
            },
            sort = {crop = F.lower(crop.title), value = perHa, sow = FASCrops.monthsUntil(crop.sow, now.period) or 99},
        })
    end
    return {
        kpis = {
            {label = T("cal_kpiMonth"), value = F.periodName(now.period), sub = FarmAssist.seasonName(now.period), icon = "calendar"},
            {label = T("cal_kpiSowNow"), value = tostring(sowNow), sub = T("cal_kpiCrops"), color = "good", icon = "plus"},
            {label = T("cal_kpiHarvestNow"), value = tostring(harvestNow), sub = T("cal_kpiCrops"), color = "accent", icon = "wheat"},
            {label = T("cal_kpiLegend"), value = "S  ·  H", sub = T("cal_kpiLegendSub"), color = "info", icon = "info"},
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
        detail = function(row) return FASCrops.detail(FASCrops.byName(row.key)) end,
    }
end

local function buildFields(ctx)
    local now = F.now()
    local rows = {}
    for _, info in ipairs(FASFields.getOwn()) do
        local crop = info.crop
        local harvest = crop ~= nil and FASCrops.getHarvest(crop) or nil
        local year = crop == nil and now.year or now.year + 1
        local planned = FASShared.getPlannedCrop(info.id, year)
        local plannedCrop = planned ~= nil and FASCrops.byName(planned) or nil
        table.insert(rows, {
            key = info.id,
            icon = crop ~= nil and crop.icon ~= nil and {file = crop.icon, cell = "field"} or "field",
            cells = {
                field = FASFields.displayName(info),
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
            {label = T("cal_kpiLegend"), value = "S  ·  H", sub = T("cal_kpiLegendFields"), color = "info", icon = "info"},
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
        detail = function(row, c) return FASFields.detail(FASFields.byId(row.key), c) end,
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
    for _, crop in ipairs(FASCrops.getPlantable()) do
        local harvest = FASCrops.getHarvest(crop)
        if crop.sow[now.period] then
            sowable = sowable + 1
            local last = not crop.sow[now.period % 12 + 1]
            table.insert(rows, {key = "sow_" .. crop.name, icon = cropRowIcon(crop),
                cells = {kind = {text = T("cal_kindSow"), color = "good"}, item = crop.title,
                         info = {text = last and T("cal_lastMonth") or FASCrops.rangeText(crop.sow), color = last and "warn" or "dim"}},
                sort = {kind = 2, item = F.lower(crop.title)}, crop = crop})
        end
        if harvest ~= nil and harvest[now.period] then
            harvestable = harvestable + 1
            table.insert(rows, {key = "harvest_" .. crop.name, icon = cropRowIcon(crop),
                cells = {kind = {text = T("cal_kindHarvest"), color = "accent"}, item = crop.title,
                         info = {text = FASCrops.rangeText(harvest), color = "dim"}},
                sort = {kind = 3, item = F.lower(crop.title)}, crop = crop})
        end
    end
    local due = 0
    for _, info in ipairs(FASFields.getOwn()) do
        if info.topNeed ~= nil and info.topNeed.priority >= 55 then
            due = due + 1
            table.insert(rows, {key = "field_" .. tostring(info.id), icon = FASFields.WORK_ICON[info.topNeed.key] or "field",
                cells = {kind = {text = T("cal_kindField"), color = "warn"}, item = FASFields.displayName(info),
                         info = FASFields.needText(info.topNeed)},
                sort = {kind = 1, item = info.number}, fieldId = info.id})
        end
    end
    if FASContracts ~= nil and FASContracts.getActive ~= nil then
        for _, contract in ipairs(FASContracts.getActive() or {}) do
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
                return FASCrops.detail(row.crop)
            elseif row.fieldId ~= nil then
                return FASFields.detail(FASFields.byId(row.fieldId), c)
            end
            return {title = textOfCell(row.cells.item), sub = "", icon = row.icon,
                    actions = {{text = T("ui_open"), run = function(_, c2) c2.open("contracts", "active") end}}}
        end,
    }
end

FarmAssist.registerModule({
    id = "calendar",
    tabs = {
        {id = "crops", build = buildCrops},
        {id = "fields", build = buildFields},
        {id = "month", build = buildMonth},
    },
})
