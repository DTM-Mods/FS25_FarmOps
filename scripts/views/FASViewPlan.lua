-- FASViewPlan: the Crop plan module. The plan belongs to the farm (FASShared: saved by the server, every player of
-- the farm sees and edits the same plan).
--   plan      five years per field; pick a year (Extra 2) and change its crop with Previous / Next / Clear
--   rotation  each field's sequence of crops with rotation advice (FASCrops.rotationScore, FarmAssist's own rules)
--   demand    what the farm's animals and productions use per year against stock and the planned harvest
--   forecast  this year's expected harvest and income per field (base yield x field factor x best price)
--   suggest   a crop suggestion for each field's next unplanned year (value per ha, fits the rotation)

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

FASViewPlan = {}
local YEARS = FASShared.PLAN_YEARS

local function plannedCrop(fieldId, year)
    local name = FASShared.getPlannedCrop(fieldId, year)
    return name ~= nil and FASCrops.byName(name) or nil
end

-- the crop before `year` on a field: the plan of the year before, else what grows now
local function previousCrop(info, year)
    local now = F.now()
    if year > now.year then
        local p = plannedCrop(info.id, year - 1)
        if p ~= nil then
            return p
        end
    end
    return info.crop
end

local function scoreBadge(score)
    if score >= 1 then
        return {text = T("pln_good"), color = "good"}
    elseif score <= -2 then
        return {text = T("pln_poor"), color = "bad"}
    elseif score < 0 then
        return {text = T("pln_fair"), color = "warn"}
    end
    return {text = T("pln_ok"), color = "info"}
end

local function setPlan(ctx, info, year, crop)
    local ok = FASShared.request({kind = "plan", fieldId = info.id, year = year, crop = crop ~= nil and crop.name or ""})
    if not ok then
        ctx.toast(T("ui_notAllowed"), "bad")
    elseif F.isMultiplayer() and not F.isServer() then
        ctx.toast(T("ui_sent"), "good")
    end
    return true
end

-- the next / previous plantable crop (nil = nothing planned)
local function stepCrop(current, step)
    local list = FASCrops.getPlantable()
    local index = 0
    for i, crop in ipairs(list) do
        if current ~= nil and crop.index == current.index then
            index = i
        end
    end
    index = (index + step) % (#list + 1)
    return list[index]
end

---------------------------------------------------------------------------------------------------------------------
-- plan
---------------------------------------------------------------------------------------------------------------------

local function buildPlan(ctx)
    local now = F.now()
    local state = ctx.state
    state.yearIndex = state.yearIndex or 1
    local selectedYear = now.year + state.yearIndex - 1
    local columns = {
        {key = "field", title = T("fld_colField"), w = 80},
        {key = "area", title = T("fld_colArea"), w = 80, align = "right"},
        {key = "now", title = T("cal_colNow"), w = 120},
    }
    for i = 1, YEARS do
        local year = now.year + i - 1
        local title = T("ui_yearShort", year)
        if i == state.yearIndex then
            title = "» " .. title
        end
        table.insert(columns, {key = "y" .. i, title = title, w = 112})
    end
    local rows = {}
    local planned, unplanned, area = 0, 0, 0
    for _, info in ipairs(FASFields.getOwn()) do
        local cells = {
            field = FASFields.displayName(info),
            area = F.formatArea(info.areaHa, 1),
            now = info.crop ~= nil and info.crop.title or {text = "-", color = "faint"},
        }
        local previous = info.crop
        for i = 1, YEARS do
            local year = now.year + i - 1
            local crop = plannedCrop(info.id, year)
            if crop ~= nil then
                local score = FASCrops.rotationScore(previous, crop)
                local color = score <= -2 and "bad" or (score < 0 and "warn" or "text")
                if i == state.yearIndex then
                    color = score <= -2 and "bad" or (score < 0 and "warn" or "accent")
                end
                cells["y" .. i] = {text = crop.title, color = color}
                previous = crop
            else
                cells["y" .. i] = {text = "-", color = i == state.yearIndex and "dim" or "faint"}
            end
        end
        if plannedCrop(info.id, selectedYear) ~= nil then
            planned = planned + 1
            area = area + info.areaHa
        else
            unplanned = unplanned + 1
        end
        table.insert(rows, {key = info.id, icon = info.crop ~= nil and info.crop.icon ~= nil and {file = info.crop.icon, cell = "field"} or "field",
                            cells = cells, sort = {field = info.number, area = info.areaHa}})
    end
    return {
        live = false,
        kpis = {
            {label = T("pln_kpiYear"), value = T("ui_year", selectedYear), sub = T("pln_kpiYearSub"), icon = "calendar"},
            {label = T("pln_kpiPlanned"), value = tostring(planned), sub = F.formatArea(area, 1), color = "good", icon = "check",
             progress = (planned + unplanned) > 0 and planned / (planned + unplanned) or 0},
            {label = T("pln_kpiOpen"), value = tostring(unplanned), sub = T("pln_kpiOpenSub"),
             color = unplanned > 0 and "warn" or "good", icon = "plan"},
        },
        columns = columns,
        rows = rows,
        sort = {key = "field"},
        empty = T("fld_noFields"),
        detail = function(row, c)
            local info = FASFields.byId(row.key)
            if info == nil then
                return nil
            end
            local lines = {}
            local previous = info.crop
            table.insert(lines, {label = T("cal_colNow"), value = info.crop ~= nil and info.crop.title or "-", header = false})
            for i = 1, YEARS do
                local year = now.year + i - 1
                local crop = plannedCrop(info.id, year)
                local label = T("ui_year", year) .. (i == state.yearIndex and "  «" or "")
                if crop ~= nil then
                    local score, reason = FASCrops.rotationScore(previous, crop)
                    table.insert(lines, {label = label, value = crop.title .. "  ·  " .. scoreBadge(score).text,
                                         color = i == state.yearIndex and "accent" or scoreBadge(score).color})
                    previous = crop
                else
                    table.insert(lines, {label = label, value = T("cal_unplanned"), color = "faint"})
                end
            end
            local selected = plannedCrop(info.id, selectedYear)
            local notes
            if selected ~= nil then
                local liters = FASCrops.expectedLiters(selected, info.areaHa, info.yieldFactor or 1)
                table.insert(lines, {label = T("pln_expectedYield"), value = F.formatVolumeShort(liters)})
                table.insert(lines, {label = T("pln_expectedValue"), value = F.formatMoney(liters * FASCrops.bestPrice(selected)), color = "accent"})
                table.insert(lines, {label = T("cal_sowMonths"), value = FASCrops.rangeText(selected.sow), color = "good"})
                local _, reason = FASCrops.rotationScore(previousCrop(info, selectedYear), selected)
                notes = T(reason)
            else
                notes = T("pln_howTo")
            end
            local current = plannedCrop(info.id, selectedYear)
            return {
                title = FASFields.displayName(info) .. "  ·  " .. T("ui_year", selectedYear),
                sub = F.formatArea(info.areaHa) .. "  ·  " .. (info.crop ~= nil and info.crop.title or T("growth_empty")),
                image = current ~= nil and current.icon or nil, icon = "plan",
                badge = current ~= nil and {text = current.title, color = "accent"} or {text = T("cal_unplanned"), color = "faint"},
                lines = lines, notes = notes,
                actions = {
                    {text = T("pln_prevCrop"), run = function(_, c2) return setPlan(c2, info, selectedYear, stepCrop(current, -1)) end},
                    {text = T("pln_nextCrop"), run = function(_, c2) return setPlan(c2, info, selectedYear, stepCrop(current, 1)) end},
                    {text = T("pln_clear"), enabled = current ~= nil, run = function(_, c2) return setPlan(c2, info, selectedYear, nil) end},
                },
            }
        end,
        tabAction = {text = T("pln_yearButton", selectedYear), run = function(c)
            c.state.yearIndex = c.state.yearIndex % YEARS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- rotation
---------------------------------------------------------------------------------------------------------------------

local function lastHarvested(info)
    for _, e in ipairs(FASHistory.getFieldEvents(info.id)) do
        if e.kind == "harvested" and e.crop ~= nil then
            return FASCrops.byName(e.crop)
        end
    end
    return nil
end

local function buildRotation(ctx)
    local now = F.now()
    local rows = {}
    local poor, good = 0, 0
    for _, info in ipairs(FASFields.getOwn()) do
        local before = lastHarvested(info)
        local current = info.crop or before
        local nextYear = info.crop ~= nil and now.year + 1 or now.year
        local nextCrop = plannedCrop(info.id, nextYear)
        local score, reason = FASCrops.rotationScore(current, nextCrop)
        if nextCrop ~= nil then
            if score < 0 then poor = poor + 1 elseif score > 0 then good = good + 1 end
        end
        local after = nextCrop ~= nil and plannedCrop(info.id, nextYear + 1) or nil
        local seq = {}
        if before ~= nil and before ~= current then table.insert(seq, before.title) end
        if current ~= nil then table.insert(seq, current.title) end
        if nextCrop ~= nil then table.insert(seq, nextCrop.title) end
        if after ~= nil then table.insert(seq, after.title) end
        table.insert(rows, {
            key = info.id,
            icon = "plan",
            cells = {
                field = FASFields.displayName(info),
                sequence = #seq > 0 and table.concat(seq, "  »  ") or {text = "-", color = "faint"},
                score = nextCrop ~= nil and scoreBadge(score) or {text = T("cal_unplanned"), color = "faint"},
                advice = {text = nextCrop ~= nil and T(reason) or T("pln_planToRate"), color = "dim"},
            },
            sort = {field = info.number, score = nextCrop ~= nil and score or 9},
        })
    end
    return {
        kpis = {
            {label = T("pln_kpiGood"), value = tostring(good), sub = T("pln_kpiGoodSub"), color = "good", icon = "check"},
            {label = T("pln_kpiPoor"), value = tostring(poor), sub = T("pln_kpiPoorSub"), color = poor > 0 and "warn" or "good", icon = "warn"},
            {label = T("pln_kpiRules"), value = T("pln_kpiRulesValue"), sub = T("pln_kpiRulesSub"), color = "info", icon = "info"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "sequence", title = T("pln_colSequence"), w = 380},
            {key = "score", title = T("pln_colRotation"), w = 120, kind = "badge"},
            {key = "advice", title = T("pln_colAdvice")},
        },
        rows = rows,
        sort = {key = "score"},
        empty = T("fld_noFields"),
        detail = function(row, c)
            local info = FASFields.byId(row.key)
            local detail = FASFields.detail(info, c)
            if detail ~= nil then
                detail.notes = T("pln_rotationNote")
                detail.actions = {{text = T("pln_editPlan"), run = function(_, c2) c2.open("plan", "plan", info.id) end}}
            end
            return detail
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- demand
---------------------------------------------------------------------------------------------------------------------

-- liters per year each fill type is needed, and from where
local function collectDemand()
    local now = F.now()
    local months = 12
    local needs = {}
    local function add(list, source)
        for _, d in ipairs(list or {}) do
            local key = d.fillTypeIndex or d.title or "?"
            local entry = needs[key]
            if entry == nil then
                entry = {key = key, fillTypeIndex = d.fillTypeIndex, title = d.title or F.getFillTypeTitle(d.fillTypeIndex),
                         perYear = 0, sources = {}, fillTypes = d.fillTypes}
                needs[key] = entry
            end
            entry.perYear = entry.perYear + (d.litersPerMonth or 0) * months
            entry.sources[source] = true
        end
    end
    if FASAnimals ~= nil and FASAnimals.getDemand ~= nil then
        add(FASAnimals.getDemand(), "animals")
    end
    if FASProduction ~= nil and FASProduction.getDemand ~= nil then
        add(FASProduction.getDemand(), "production")
    end
    -- the planned harvest of the next 12 months, per fill type
    local harvest = {}
    for _, info in ipairs(FASFields.getOwn()) do
        local crop = info.crop
        if crop == nil or info.growthKind == "harvested" then
            crop = plannedCrop(info.id, now.year)
        end
        if crop ~= nil and crop.fillTypeIndex ~= nil then
            harvest[crop.fillTypeIndex] = (harvest[crop.fillTypeIndex] or 0) + FASCrops.expectedLiters(crop, info.areaHa, info.yieldFactor or 1)
        end
    end
    local stock = FASStorage ~= nil and FASStorage.getTotals ~= nil and FASStorage.getTotals() or {}
    local list = {}
    for _, entry in pairs(needs) do
        -- a mixed feed group (several fill types, no single index) counts every one of them
        local indices = {}
        if entry.fillTypeIndex ~= nil then
            indices = {entry.fillTypeIndex}
        elseif type(entry.fillTypes) == "table" then
            for k, v in pairs(entry.fillTypes) do
                table.insert(indices, type(v) == "number" and v or k)
            end
        end
        entry.stock, entry.harvest = 0, 0
        for _, index in ipairs(indices) do
            if type(index) == "number" then
                entry.stock = entry.stock + (stock[index] or 0)
                entry.harvest = entry.harvest + (harvest[index] or 0)
            end
        end
        entry.coverage = entry.perYear > 0 and (entry.stock + entry.harvest) / entry.perYear or 1
        table.insert(list, entry)
    end
    return list
end

local function buildDemand(ctx)
    local list = collectDemand()
    local rows = {}
    local short = 0
    for _, entry in ipairs(list) do
        if entry.coverage < 1 then
            short = short + 1
        end
        local sources = {}
        for source in pairs(entry.sources) do
            table.insert(sources, T("pln_src_" .. source))
        end
        table.sort(sources)
        table.insert(rows, {
            key = tostring(entry.key),
            icon = entry.fillTypeIndex ~= nil and F.getFillTypeIcon(entry.fillTypeIndex) ~= nil
                and {file = F.getFillTypeIcon(entry.fillTypeIndex), cell = "box"} or "box",
            cells = {
                good = entry.title,
                need = F.formatVolumeShort(entry.perYear),
                stock = F.formatVolumeShort(entry.stock),
                harvest = F.formatVolumeShort(entry.harvest),
                cover = {value = F.clamp(entry.coverage, 0, 1), text = F.formatPercent(math.min(entry.coverage, 9.99)),
                         color = F.levelColor(F.clamp(entry.coverage, 0, 1))},
                source = {text = table.concat(sources, ", "), color = "dim"},
            },
            sort = {need = entry.perYear, stock = entry.stock, harvest = entry.harvest, cover = entry.coverage},
            entry = entry,
        })
    end
    return {
        kpis = {
            {label = T("pln_kpiGoods"), value = tostring(#list), sub = T("pln_kpiGoodsSub"), icon = "box"},
            {label = T("pln_kpiShort"), value = tostring(short), sub = T("pln_kpiShortSub"), color = short > 0 and "warn" or "good", icon = "warn"},
        },
        columns = {
            {key = "good", title = T("pln_colGood"), w = 170},
            {key = "need", title = T("pln_colNeed"), w = 110, align = "right"},
            {key = "stock", title = T("pln_colStock"), w = 110, align = "right"},
            {key = "harvest", title = T("pln_colHarvest"), w = 120, align = "right"},
            {key = "cover", title = T("pln_colCover"), w = 180, kind = "bar"},
            {key = "source", title = T("pln_colSource")},
        },
        rows = rows,
        sort = {key = "cover"},
        empty = T("pln_noDemand"),
        detail = function(row)
            local e = row.entry
            if e == nil then
                return nil
            end
            local missing = math.max(0, e.perYear - e.stock - e.harvest)
            return {title = e.title, sub = T("pln_demandSub"), icon = "box",
                    image = e.fillTypeIndex ~= nil and F.getFillTypeIcon(e.fillTypeIndex) or nil,
                    badge = e.coverage >= 1 and {text = T("pln_covered"), color = "good"} or {text = T("pln_short"), color = "warn"},
                    lines = {
                        {label = T("pln_colNeed"), value = F.formatVolume(e.perYear)},
                        {label = T("pln_perMonth"), value = F.formatVolume(e.perYear / 12)},
                        {label = T("pln_colStock"), value = F.formatVolume(e.stock)},
                        {label = T("pln_colHarvest"), value = F.formatVolume(e.harvest)},
                        {label = T("pln_missing"), value = F.formatVolume(missing), color = missing > 0 and "warn" or "good"},
                        {label = T("pln_colCover"), value = F.formatPercent(math.min(e.coverage, 9.99)), bar = F.clamp(e.coverage, 0, 1),
                         color = F.levelColor(F.clamp(e.coverage, 0, 1))},
                    },
                    notes = T("pln_demandNote")}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- forecast
---------------------------------------------------------------------------------------------------------------------

local function buildForecast(ctx)
    local now = F.now()
    local rows = {}
    local total, totalHa, open = 0, 0, 0
    local byCrop = {}
    for _, info in ipairs(FASFields.getOwn()) do
        local crop = info.crop
        local source = "now"
        if crop == nil or info.growthKind == "harvested" or info.growthKind == "withered" then
            crop = plannedCrop(info.id, now.year)
            source = "plan"
        end
        if crop ~= nil and crop.literPerSqm > 0 then
            local liters = FASCrops.expectedLiters(crop, info.areaHa, info.yieldFactor or 1)
            local price = FASCrops.bestPrice(crop)
            local value = liters * price
            local seedCost = 0
            local seeds = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByName("SEEDS") or nil
            if source == "plan" and seeds ~= nil then
                seedCost = FASCrops.seedLiters(crop, info.areaHa) * (seeds.pricePerLiter or 0)
            end
            total = total + value - seedCost
            totalHa = totalHa + info.areaHa
            byCrop[crop.title] = (byCrop[crop.title] or 0) + value
            table.insert(rows, {
                key = info.id,
                icon = crop.icon ~= nil and {file = crop.icon, cell = "field"} or "field",
                cells = {
                    field = FASFields.displayName(info),
                    crop = {text = crop.title, color = source == "plan" and "good" or "text"},
                    source = {text = T("pln_from_" .. source), color = source == "plan" and "good" or "info"},
                    yield = F.formatVolumeShort(liters),
                    price = F.formatPrice(price),
                    value = {text = F.formatMoney(value - seedCost), color = "accent"},
                },
                sort = {field = info.number, value = value - seedCost, yield = liters},
            })
        else
            open = open + 1
        end
    end
    local best, bestValue = nil, 0
    for title, value in pairs(byCrop) do
        if value > bestValue then
            best, bestValue = title, value
        end
    end
    return {
        kpis = {
            {label = T("pln_kpiIncome"), value = F.formatMoney(total), sub = T("pln_kpiIncomeSub"), color = "accent", icon = "coins"},
            {label = T("pln_kpiArea"), value = F.formatArea(totalHa, 1), sub = T("pln_kpiAreaSub"), icon = "field"},
            {label = T("pln_kpiPerHa"), value = totalHa > 0 and F.formatMoney(total / totalHa) or "-", sub = T("pln_kpiPerHaSub"), color = "info", icon = "market"},
            {label = T("pln_kpiBest"), value = best or "-", sub = best ~= nil and F.formatMoney(bestValue) or "", color = "good", icon = "star"},
            {label = T("pln_kpiOpen"), value = tostring(open), sub = T("pln_kpiOpenForecast"), color = open > 0 and "warn" or "good", icon = "plan"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "crop", title = T("fld_colCrop"), w = 140},
            {key = "source", title = T("pln_colFrom"), w = 120, kind = "badge"},
            {key = "yield", title = T("pln_colYield"), w = 120, align = "right"},
            {key = "price", title = T("pln_colPrice"), w = 130, align = "right"},
            {key = "value", title = T("pln_colValue"), align = "right"},
        },
        rows = rows,
        sort = {key = "value", desc = true},
        empty = T("pln_noForecast"),
        detail = function(row, c)
            local detail = FASFields.detail(FASFields.byId(row.key), c)
            if detail ~= nil then
                detail.notes = T("pln_forecastNote")
            end
            return detail
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- suggest
---------------------------------------------------------------------------------------------------------------------

-- the best crop for a field in a year: value per ha, with the rotation as a tie breaker
function FASViewPlan.suggest(info, year)
    local previous = previousCrop(info, year)
    local best, bestScore, bestValue = nil, nil, 0
    for _, crop in ipairs(FASCrops.getPlantable()) do
        if crop.literPerSqm > 0 and not crop.isCatchCrop then
            local rotation = FASCrops.rotationScore(previous, crop)
            if rotation > -2 then
                local value = FASCrops.expectedLiters(crop, 1, info.yieldFactor or 1) * FASCrops.bestPrice(crop)
                local score = value * (1 + 0.08 * rotation)
                if bestScore == nil or score > bestScore then
                    best, bestScore, bestValue = crop, score, value
                end
            end
        end
    end
    return best, bestValue
end

local function nextOpenYear(info)
    local now = F.now()
    local first = info.crop ~= nil and info.growthKind ~= "harvested" and now.year + 1 or now.year
    for year = first, now.year + YEARS - 1 do
        if plannedCrop(info.id, year) == nil then
            return year
        end
    end
    return nil
end

local function buildSuggest(ctx)
    local rows = {}
    local suggestions = {}
    for _, info in ipairs(FASFields.getOwn()) do
        local year = nextOpenYear(info)
        if year ~= nil then
            local crop, perHa = FASViewPlan.suggest(info, year)
            if crop ~= nil then
                local score, reason = FASCrops.rotationScore(previousCrop(info, year), crop)
                local s = {info = info, year = year, crop = crop, perHa = perHa, score = score, reason = reason}
                suggestions[info.id] = s
                table.insert(rows, {
                    key = info.id,
                    icon = crop.icon ~= nil and {file = crop.icon, cell = "leaf"} or "leaf",
                    cells = {
                        field = FASFields.displayName(info),
                        year = T("ui_yearShort", year),
                        crop = {text = crop.title, color = "good"},
                        perHa = F.formatMoney(perHa),
                        total = {text = F.formatMoney(perHa * info.areaHa), color = "accent"},
                        rotation = scoreBadge(score),
                    },
                    sort = {field = info.number, perHa = perHa, total = perHa * info.areaHa, year = year},
                })
            end
        end
    end
    local function apply(ctx2, s)
        return setPlan(ctx2, s.info, s.year, s.crop)
    end
    return {
        live = false,
        kpis = {
            {label = T("pln_kpiSuggestions"), value = tostring(#rows), sub = T("pln_kpiSuggestionsSub"), icon = "star"},
            {label = T("pln_kpiHow"), value = T("pln_kpiHowValue"), sub = T("pln_kpiHowSub"), color = "info", icon = "info"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "year", title = T("pln_colYear"), w = 70},
            {key = "crop", title = T("pln_colSuggestion"), w = 160},
            {key = "perHa", title = T("cal_colValuePerHa"), w = 130, align = "right"},
            {key = "total", title = T("pln_colValue"), w = 140, align = "right"},
            {key = "rotation", title = T("pln_colRotation"), kind = "badge"},
        },
        rows = rows,
        sort = {key = "field"},
        empty = T("pln_allPlanned"),
        detail = function(row, c)
            local s = suggestions[row.key]
            if s == nil then
                return nil
            end
            local detail = FASCrops.detail(s.crop)
            detail.title = FASFields.displayName(s.info) .. "  ·  " .. T("ui_year", s.year)
            detail.sub = T("pln_suggestSub", s.crop.title)
            detail.badge = scoreBadge(s.score)
            detail.notes = T(s.reason) .. "\n" .. T("pln_suggestNote")
            detail.actions = {
                {text = T("pln_apply"), run = function(_, c2) return apply(c2, s) end},
                {text = T("pln_editPlan"), run = function(_, c2) c2.open("plan", "plan", s.info.id) end},
            }
            return detail
        end,
        tabAction = #rows > 0 and {text = T("pln_applyAll"), run = function(c)
            c.confirm(T("pln_applyAllConfirm", #rows), function()
                for _, s in pairs(suggestions) do
                    apply(c, s)
                end
                return true
            end)
            return false
        end} or nil,
    }
end

FarmAssist.registerModule({
    id = "plan",
    tabs = {
        {id = "plan", build = buildPlan},
        {id = "rotation", build = buildRotation},
        {id = "demand", build = buildDemand},
        {id = "forecast", build = buildForecast},
        {id = "suggest", build = buildSuggest},
    },
})
