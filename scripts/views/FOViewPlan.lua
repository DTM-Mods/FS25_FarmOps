-- FOViewPlan: the Crop plan module. The plan belongs to the farm (FOShared: saved by the server, every player of
-- the farm sees and edits the same plan).
--   plan      up to five years per field; pick a year (Extra 2) and change its crop with Previous / Next / Clear
--   rotation  each field's sequence of crops with rotation advice (FOCrops.rotationCheck: FarmOps's own rules, with
--             the player's strictness and catch crops between main crops)
--   demand    what the farm's animals and productions use per year against stock and the planned harvest
--   forecast  this year's expected harvest and income per field (base yield x field factor x best price)
--   suggest   plan ahead: a crop for every open year of every field, up to the years planned. Year by year: first the
--             farm's own needs (Demand: what the animals and productions use, less stock and what is already planned)
--             with the fields and crops that suit them best, then the margin (or value) per ha for the other fields;
--             each year's rotation follows the year before, proposals included. Crops the farm left out are never
--             suggested; a catch crop for the gap after the harvest when the setting wants them. Settings: a safety
--             reserve on top of the needs, a max. share of the farm's land per crop and year. Apply all fills it in.
--   calendar  the plan per field as a 12-month strip for the selected year: sowing and harvest months of the planned
--             crop, the harvest of what grows now, the catch crop window
--   why       for each field and the selected year: why the rotation verdict and the suggestion, step by step
--   settings  the module's settings (group "plan": years to plan, rotation strictness, prefer catch crops, own needs,
--             safety reserve, max. share of one crop) and the crops the farm leaves out of suggestions (FOShared kind
--             "planSkip", shared by the farm)

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOViewPlan = {}

FOViewPlan.SETTING_KEYS = {"planYears", "planRotation", "planCatchCrops", "planForNeeds", "planReserve", "planMaxShare"}
-- percent choices: the safety reserve on top of a need, the max. share of the farm's land per crop (0 = no limit)
FOViewPlan.RESERVES = {0, 5, 10, 15, 20, 25, 30}
FOViewPlan.MAX_SHARES = {0, 20, 25, 30, 35, 40, 50, 60}
if FOSettings ~= nil and FOSettings.register ~= nil then
    FOSettings.register({key = "planYears", kind = "choice", default = 5, choices = {2, 3, 4, 5}, group = "plan",
        show = function(v) return T("pln_yearsN", v) end})
    FOSettings.register({key = "planRotation", kind = "choice", default = "normal", choices = FOCrops.STRICTNESS, group = "plan",
        show = function(v) return T("pln_strict_" .. tostring(v)) end})
    FOSettings.register({key = "planCatchCrops", kind = "bool", default = false, group = "plan"})
    FOSettings.register({key = "planForNeeds", kind = "bool", default = true, group = "plan"})
    FOSettings.register({key = "planReserve", kind = "choice", default = 10, choices = FOViewPlan.RESERVES, group = "plan",
        show = function(v) return string.format("%d %%", math.floor((tonumber(v) or 0) + 0.5)) end})
    FOSettings.register({key = "planMaxShare", kind = "choice", default = 35, choices = FOViewPlan.MAX_SHARES, group = "plan",
        show = function(v)
            local n = math.floor((tonumber(v) or 0) + 0.5)
            return n <= 0 and T("ui_off") or string.format("%d %%", n)
        end})
end

local function setting(key)
    -- (not "a and b or nil": a setting that is false must stay false)
    local value = nil
    if FOSettings ~= nil and FOSettings.get ~= nil then
        value = FOSettings.get(key)
    end
    if value == nil and FOSettings ~= nil and FOSettings.byKey ~= nil and FOSettings.byKey[key] ~= nil then
        value = FOSettings.byKey[key].default
    end
    return value
end

-- the number of years the plan shows (setting, at most what the shared plan keeps)
local function planYears()
    return math.max(1, math.min(FOShared.PLAN_YEARS, tonumber(setting("planYears")) or FOShared.PLAN_YEARS))
end

local function strictness()
    return setting("planRotation") or "normal"
end

local function preferCatch()
    return setting("planCatchCrops") == true
end

-- the safety reserve on top of a need (0 .. 0.3)
local function reserve()
    return math.max(0, (tonumber(setting("planReserve")) or 0) / 100)
end

-- the max. share of the farm's land one crop may take in a year (0.2 .. 0.6), nil = no limit
local function maxShare()
    local v = tonumber(setting("planMaxShare")) or 0
    return v > 0 and v / 100 or nil
end

-- extra = proposals not in the plan yet ([fieldId][year] = crop, Plan ahead): they count like planned crops
local function plannedCrop(fieldId, year, extra)
    local proposed = extra ~= nil and extra[fieldId] ~= nil and extra[fieldId][year] or nil
    if proposed ~= nil then
        return proposed
    end
    local name = FOShared.getPlannedCrop(fieldId, year)
    return name ~= nil and FOCrops.byName(name) or nil
end

-- the crop harvested last on a field (before the year `beforeYear` when given)
local function lastHarvested(info, beforeYear)
    for _, e in ipairs(FOHistory.getFieldEvents(info.id)) do
        if e.kind == "harvested" and e.crop ~= nil and (beforeYear == nil or (e.year or 0) < beforeYear) then
            return FOCrops.byName(e.crop)
        end
    end
    -- the server's harvest log knows it too
    for _, season in ipairs(FOHarvestLog ~= nil and FOHarvestLog.getSeasons(info.id) or {}) do
        if season.crop ~= nil and (beforeYear == nil or season.year < beforeYear) then
            return season.crop
        end
    end
    return nil
end

-- a crop is in the ground this year (growing or ready, not harvested or withered)
local function growsNow(info)
    return FOFields.growsNow(info)
end

-- the crop before `year` on a field (the plan of the year before, else what grows now) and where it comes from
local function previousOf(info, year, extra)
    local now = F.now()
    if year > now.year then
        local p = plannedCrop(info.id, year - 1, extra)
        if p ~= nil then
            return p, "plan", year - 1
        end
    end
    if year == now.year and growsNow(info) then
        local planned = plannedCrop(info.id, year, extra)
        if planned == nil or planned.index == info.crop.index then
            -- this year's crop grows already: the one before it is the last harvest
            local last = lastHarvested(info, now.year)
            if last ~= nil then
                return last, "last", now.year - 1
            end
            return nil, nil, nil
        end
    end
    if info.crop ~= nil then
        return info.crop, "now", now.year
    end
    local last = lastHarvested(info)
    if last ~= nil then
        return last, "last", now.year
    end
    return nil, nil, nil
end

-- the rotation verdict of `crop` in `year`: a planned catch crop in between, or (setting) a catch crop that fits the
-- gap after the harvest. Returns the FOCrops.rotationCheck result (+ .catchSuggested, .sowPeriod, .source)
function FOViewPlan.verdict(info, year, crop, extra)
    local previous, source, prevYear = previousOf(info, year, extra)
    local earlier = nil
    if previous ~= nil and previous.isCatchCrop and prevYear ~= nil then
        earlier = previousOf(info, prevYear, extra)
        if earlier == previous then
            earlier = nil
        end
    end
    local result
    local catch, sowPeriod = nil, nil
    if preferCatch() and previous ~= nil and not previous.isCatchCrop and crop ~= nil and not crop.isCatchCrop then
        catch, sowPeriod = FOCrops.catchCropFor(previous, crop)
    end
    if catch ~= nil then
        result = FOCrops.rotationCheck(catch, crop, strictness(), previous)
        result.catchSuggested, result.sowPeriod = catch, sowPeriod
    else
        result = FOCrops.rotationCheck(previous, crop, strictness(), earlier)
    end
    result.previous, result.source = previous, source
    return result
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

-- quiet: no "sent" toast (the caller shows its own); returns true, and whether the request went out
local function setPlan(ctx, info, year, crop, quiet)
    local ok = FOShared.request({kind = "plan", fieldId = info.id, year = year, crop = crop ~= nil and crop.name or ""})
    if not ok then
        ctx.toast(T("ui_notAllowed"), "bad")
    elseif not quiet and F.isMultiplayer() and not F.isServer() then
        ctx.toast(T("ui_sent"), "good")
    end
    return true, ok
end

-- the crop in the ground this year when the plan has none for it (the plan's first year starts with what grows)
local function growingIn(info, year)
    if year == F.now().year and growsNow(info) and plannedCrop(info.id, year) == nil then
        return info.crop
    end
    return nil
end

-- the next / previous plantable crop (nil = nothing planned)
local function stepCrop(current, step)
    local list = FOCrops.getPlantable()
    local index = 0
    for i, crop in ipairs(list) do
        if current ~= nil and crop.index == current.index then
            index = i
        end
    end
    index = (index + step) % (#list + 1)
    return list[index]
end

local function cropIcon(crop, fallback)
    return crop ~= nil and crop.icon ~= nil and {file = crop.icon, cell = fallback or "field"} or (fallback or "field")
end

-- the selected year of a tab (Extra 2 cycles through the years of the plan)
local function selectedYear(state)
    local years = planYears()
    state.yearIndex = state.yearIndex or 1
    if state.yearIndex > years then
        state.yearIndex = 1
    end
    return F.now().year + state.yearIndex - 1
end

local function yearAction(state, year)
    return {text = T("pln_yearButton", year), run = function(c)
        c.state.yearIndex = c.state.yearIndex % planYears() + 1
        return true
    end}
end

---------------------------------------------------------------------------------------------------------------------
-- plan
---------------------------------------------------------------------------------------------------------------------

local function buildPlan(ctx)
    local now = F.now()
    local state = ctx.state
    local years = planYears()
    local selected = selectedYear(state)
    local columns = {
        {key = "field", title = T("fld_colField"), w = 80},
        {key = "area", title = T("fld_colArea"), w = 80, align = "right"},
        {key = "now", title = T("pln_colNow"), w = 120},
    }
    for i = 1, years do
        local year = now.year + i - 1
        local title = T("ui_yearShort", year)
        if i == state.yearIndex then
            title = "» " .. title
        end
        table.insert(columns, {key = "y" .. i, title = title, w = 112})
    end
    local rows = {}
    local planned, unplanned, area = 0, 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local cells = {
            field = FOFields.displayName(info),
            area = F.formatArea(info.areaHa, 1),
            now = info.crop ~= nil and info.crop.title or {text = "-", color = "faint"},
        }
        for i = 1, years do
            local year = now.year + i - 1
            local crop = plannedCrop(info.id, year)
            if crop ~= nil then
                local score = FOViewPlan.verdict(info, year, crop).score
                local color = score <= -2 and "bad" or (score < 0 and "warn" or "text")
                if i == state.yearIndex then
                    color = score <= -2 and "bad" or (score < 0 and "warn" or "accent")
                end
                cells["y" .. i] = {text = crop.title, color = color}
            elseif growingIn(info, year) ~= nil then
                -- (the column is narrow: the name only, dimmed; the card says "growing")
                cells["y" .. i] = {text = info.crop.title, color = "dim"}
            else
                cells["y" .. i] = {text = "-", color = i == state.yearIndex and "dim" or "faint"}
            end
        end
        if plannedCrop(info.id, selected) ~= nil then
            planned = planned + 1
            area = area + info.areaHa
        elseif growingIn(info, selected) == nil then
            unplanned = unplanned + 1
        end
        table.insert(rows, {key = info.id, icon = cropIcon(info.crop), cells = cells, sort = {field = info.number, area = info.areaHa}})
    end
    return {
        live = false,
        kpis = {
            {label = T("pln_kpiYear"), value = T("ui_year", selected), sub = T("pln_kpiYearSub"), icon = "calendar"},
            {label = T("pln_kpiPlanned"), value = tostring(planned), sub = F.formatArea(area, 1), color = "good", icon = "check",
             progress = (planned + unplanned) > 0 and planned / (planned + unplanned) or 0},
            {label = T("pln_kpiOpen"), value = tostring(unplanned), sub = T("pln_kpiOpenSub"),
             color = unplanned > 0 and "warn" or "good", icon = "plan"},
            {label = T("pln_kpiStrictness"), value = T("pln_strict_" .. strictness()), sub = T("pln_kpiStrictnessSub"), color = "info",
             icon = "gear"},
        },
        columns = columns,
        rows = rows,
        sort = {key = "field"},
        empty = T("fld_noFields"),
        detail = function(row, c)
            local info = FOFields.byId(row.key)
            if info == nil then
                return nil
            end
            local lines = {}
            table.insert(lines, {label = T("pln_colNow"), value = info.crop ~= nil and info.crop.title or "-"})
            for i = 1, years do
                local year = now.year + i - 1
                local crop = plannedCrop(info.id, year)
                local label = T("ui_year", year) .. (i == state.yearIndex and "  «" or "")
                if crop ~= nil then
                    local badge = scoreBadge(FOViewPlan.verdict(info, year, crop).score)
                    table.insert(lines, {label = label, value = crop.title .. "  ·  " .. badge.text,
                                         color = i == state.yearIndex and "accent" or badge.color})
                elseif growingIn(info, year) ~= nil then
                    table.insert(lines, {label = label, value = T("pln_growingCell", info.crop.title), color = "dim"})
                else
                    table.insert(lines, {label = label, value = T("pln_unplanned"), color = "faint"})
                end
            end
            local current = plannedCrop(info.id, selected)
            local notes
            if current ~= nil then
                local liters = FOCrops.expectedLiters(current, info.areaHa, info.yieldFactor or 1)
                table.insert(lines, {label = T("pln_expectedYield"), value = F.formatVolumeShort(liters)})
                table.insert(lines, {label = T("pln_expectedValue"), value = F.formatMoney(liters * FOCrops.bestPrice(current)), color = "accent"})
                table.insert(lines, {label = T("pln_sowMonths"), value = FOCrops.rangeText(current.sow), color = "good"})
                local v = FOViewPlan.verdict(info, selected, current)
                notes = T(v.reason)
                if v.catchSuggested ~= nil then
                    notes = notes .. "\n" .. T("pln_catchTip", v.catchSuggested.title, F.periodName(v.sowPeriod or 1))
                end
            else
                notes = T("pln_howTo")
            end
            return {
                title = FOFields.displayName(info) .. "  ·  " .. T("ui_year", selected),
                sub = F.formatArea(info.areaHa) .. "  ·  " .. (info.crop ~= nil and info.crop.title or T("growth_empty")),
                image = current ~= nil and current.icon or nil, icon = "plan",
                badge = current ~= nil and {text = current.title, color = "accent"}
                    or (growingIn(info, selected) ~= nil and {text = T("pln_growingCell", info.crop.title), color = "dim"})
                    or {text = T("pln_unplanned"), color = "faint"},
                lines = lines, notes = notes,
                actions = {
                    {text = T("pln_prevCrop"), run = function(_, c2) return setPlan(c2, info, selected, stepCrop(current, -1)) end},
                    {text = T("pln_nextCrop"), run = function(_, c2) return setPlan(c2, info, selected, stepCrop(current, 1)) end},
                    {text = T("pln_clear"), enabled = current ~= nil, run = function(_, c2) return setPlan(c2, info, selected, nil) end},
                },
            }
        end,
        tabAction = yearAction(state, selected),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- rotation
---------------------------------------------------------------------------------------------------------------------

local function buildRotation(ctx)
    local now = F.now()
    local rows = {}
    local poor, good, catches = 0, 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local before = lastHarvested(info)
        local current = info.crop or before
        local nextYear = FOFields.nextCropYear(info)
        local nextCrop = plannedCrop(info.id, nextYear)
        local v = FOViewPlan.verdict(info, nextYear, nextCrop)
        if nextCrop ~= nil then
            if v.score < 0 then poor = poor + 1 elseif v.score > 0 then good = good + 1 end
        end
        if v.catchSuggested ~= nil then
            catches = catches + 1
        end
        local after = nextCrop ~= nil and plannedCrop(info.id, nextYear + 1) or nil
        local seq = {}
        if before ~= nil and before ~= current then table.insert(seq, before.title) end
        if current ~= nil then table.insert(seq, current.title) end
        local thisYear = growsNow(info) and plannedCrop(info.id, now.year) or nil
        if thisYear ~= nil and thisYear.index ~= info.crop.index then table.insert(seq, thisYear.title) end
        if v.catchSuggested ~= nil then table.insert(seq, "(" .. v.catchSuggested.title .. ")") end
        if nextCrop ~= nil then table.insert(seq, nextCrop.title) end
        if after ~= nil then table.insert(seq, after.title) end
        local advice = nextCrop ~= nil and T(v.reason) or T("pln_planToRate")
        table.insert(rows, {
            key = info.id,
            icon = "plan",
            cells = {
                field = FOFields.displayName(info),
                sequence = #seq > 0 and table.concat(seq, "  »  ") or {text = "-", color = "faint"},
                score = nextCrop ~= nil and scoreBadge(v.score) or {text = T("pln_unplanned"), color = "faint"},
                advice = {text = advice, color = "dim"},
            },
            sort = {field = info.number, score = nextCrop ~= nil and v.score or 9},
        })
    end
    return {
        kpis = {
            {label = T("pln_kpiGood"), value = tostring(good), sub = T("pln_kpiGoodSub"), color = "good", icon = "check"},
            {label = T("pln_kpiPoor"), value = tostring(poor), sub = T("pln_kpiPoorSub"), color = poor > 0 and "warn" or "good", icon = "warn"},
            {label = T("pln_kpiCatch"), value = tostring(catches), sub = preferCatch() and T("pln_kpiCatchSub") or T("pln_kpiCatchOff"),
             color = preferCatch() and "lime" or "faint", icon = "leaf"},
            {label = T("pln_kpiRules"), value = T("pln_strict_" .. strictness()), sub = T("pln_kpiRulesSub"), color = "info", icon = "info"},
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
            local info = FOFields.byId(row.key)
            local detail = FOFields.detail(info, c)
            if detail ~= nil then
                detail.notes = T("pln_rotationNote")
                detail.actions = {
                    {text = T("pln_editPlan"), run = function(_, c2) c2.open("plan", "plan", info.id) end},
                    {text = T("tab_plan_why"), run = function(_, c2) c2.open("plan", "why", info.id) end},
                }
            end
            return detail
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- demand
---------------------------------------------------------------------------------------------------------------------

-- the fill types a demand entry stands for (a mixed feed group: every one of them)
local function demandIndices(entry)
    local indices = {}
    if entry.fillTypeIndex ~= nil then
        indices = {entry.fillTypeIndex}
    elseif type(entry.fillTypes) == "table" then
        for k, v in pairs(entry.fillTypes) do
            local index = type(v) == "number" and v or k
            if type(index) == "number" then
                table.insert(indices, index)
            end
        end
    end
    return indices
end

-- liters per year each fill type is needed, and from where; against the stock (first year only) and the harvest
-- planned for `year` (default this year: what grows now, else the plan), with the land planned for it
local function collectDemand(year)
    local now = F.now()
    year = year or now.year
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
    if FOAnimals ~= nil and FOAnimals.getDemand ~= nil then
        add(FOAnimals.getDemand(), "animals")
    end
    if FOProduction ~= nil and FOProduction.getDemand ~= nil then
        add(FOProduction.getDemand(), "production")
    end
    -- the planned harvest of the year, per fill type, and the land it grows on
    local harvest, area = {}, {}
    for _, info in ipairs(FOFields.getOwn()) do
        local crop
        if year == now.year then
            -- the crop in the ground, else this year's plan (FLD-016: a withered crop gives no harvest)
            crop = growsNow(info) and info.crop or plannedCrop(info.id, now.year)
        else
            crop = plannedCrop(info.id, year)
        end
        if crop ~= nil and crop.fillTypeIndex ~= nil then
            harvest[crop.fillTypeIndex] = (harvest[crop.fillTypeIndex] or 0) + FOCrops.expectedLiters(crop, info.areaHa, info.yieldFactor or 1)
            area[crop.fillTypeIndex] = (area[crop.fillTypeIndex] or 0) + (info.areaHa or 0)
        end
    end
    local stock = FOStorage ~= nil and FOStorage.getTotals ~= nil and FOStorage.getTotals() or {}
    local list = {}
    for _, entry in pairs(needs) do
        -- a mixed feed group (several fill types, no single index) counts every one of them
        local indices = demandIndices(entry)
        entry.stock, entry.harvest, entry.area = 0, 0, 0
        for _, index in ipairs(indices) do
            if type(index) == "number" then
                entry.stock = entry.stock + (stock[index] or 0)
                entry.harvest = entry.harvest + (harvest[index] or 0)
                entry.area = entry.area + (area[index] or 0)
            end
        end
        -- the stock only helps the first year (plan ahead counts it the same way)
        entry.stockCounts = year == now.year
        local have = entry.harvest + (entry.stockCounts and entry.stock or 0)
        entry.coverage = entry.perYear > 0 and have / entry.perYear or 1
        table.insert(list, entry)
    end
    return list, area
end

-- fill types the fields can grow (plantable, no cover crop, with a yield; left-out crops only with withSkipped) and the
-- crop with the most per ha (a crop that is not left out first; skipped = only left-out crops give it)
local function growableTypes(withSkipped)
    local growable = {}
    for _, crop in ipairs(FOCrops.getPlantable()) do
        local skipped = FOCrops.isSkipped(crop)
        if crop.fillTypeIndex ~= nil and not crop.isCatchCrop and (crop.literPerSqm or 0) > 0 and (withSkipped or not skipped) then
            local perHa = FOCrops.expectedLiters(crop, 1, 1)
            local known = growable[crop.fillTypeIndex]
            if known == nil or (known.skipped and not skipped) or (known.skipped == skipped and perHa > known.perHa) then
                growable[crop.fillTypeIndex] = {crop = crop, perHa = perHa, skipped = skipped}
            end
        end
    end
    return growable
end

-- the own fields' yield factor, weighted by area (1 when unknown)
local function averageYieldFactor()
    local sum, ha = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        if (info.areaHa or 0) > 0 then
            sum = sum + (info.yieldFactor or 1) * info.areaHa
            ha = ha + info.areaHa
        end
    end
    return ha > 0 and sum / ha or 1
end

-- Demand: what the farm's animals and productions use in a year against the stock (first year) and the harvest planned
-- for the selected year (Extra 2). For goods a field crop gives: the land planned for them against the land needed
-- (the crop with the most per ha, at the fields' average yield factor). Other goods (water, diesel, ...) only show how
-- long the stock lasts.
local function buildDemand(ctx)
    local state = ctx.state
    local year = selectedYear(state)
    local list, areaByType = collectDemand(year)
    -- (a crop left out of the suggestions is still a field crop: the player may plan it by hand)
    local growable = growableTypes(true)
    local factor = math.max(averageYieldFactor(), 0.1)
    local rows = {}
    local fromFields, covered, notFields, neededHa = 0, 0, 0, 0
    local plannedTypes = {}
    for _, entry in ipairs(list) do
        -- the crop that gives the most of this good per ha (nil: no field crop gives it)
        local best
        for _, index in ipairs(demandIndices(entry)) do
            local g = growable[index]
            if g ~= nil and (best == nil or (best.skipped and not g.skipped) or (best.skipped == g.skipped and g.perHa > best.perHa)) then
                best = g
            end
        end
        entry.best = best
        if best ~= nil then
            fromFields = fromFields + 1
            if entry.coverage >= 1 then
                covered = covered + 1
            end
            local still = math.max(0, entry.perYear - (entry.stockCounts and entry.stock or 0))
            entry.neededHa = best.perHa > 0 and still / (best.perHa * factor) or 0
            neededHa = neededHa + entry.neededHa
            for _, index in ipairs(demandIndices(entry)) do
                plannedTypes[index] = true
            end
        else
            notFields = notFields + 1
        end
        local sources = {}
        for source in pairs(entry.sources) do
            table.insert(sources, T("pln_src_" .. source))
        end
        table.sort(sources)
        -- a good no field gives: how long the stock lasts is all there is to show
        local coverage = best ~= nil and entry.coverage or (entry.perYear > 0 and entry.stock / entry.perYear or 1)
        entry.shownCoverage = coverage
        table.insert(rows, {
            key = tostring(entry.key),
            icon = entry.fillTypeIndex ~= nil and F.getFillTypeIcon(entry.fillTypeIndex) ~= nil
                and {file = F.getFillTypeIcon(entry.fillTypeIndex), cell = "box"} or "box",
            dim = best == nil,
            cells = {
                good = entry.title,
                need = F.formatVolumeShort(entry.perYear),
                stock = F.formatVolumeShort(entry.stock),
                harvest = best ~= nil and F.formatVolumeShort(entry.harvest) or {text = "-", color = "faint"},
                area = best ~= nil and {text = F.formatNumber(entry.area, 1) .. " / " .. F.formatArea(entry.neededHa, 1),
                                        color = entry.area + 1e-6 >= entry.neededHa and "good" or "warn"}
                    or {text = T("pln_notFromFields"), color = "faint"},
                cover = {value = F.clamp(coverage, 0, 1), text = F.formatPercent(math.min(coverage, 9.99)),
                         color = F.levelColor(F.clamp(coverage, 0, 1))},
                source = {text = table.concat(sources, ", "), color = "dim"},
            },
            -- default order: goods from the fields first, the least planned on top
            sort = {need = entry.perYear, stock = entry.stock, harvest = entry.harvest, cover = coverage,
                    area = best ~= nil and (entry.neededHa > 0 and entry.area / entry.neededHa or 99) or 1000 + coverage},
            entry = entry,
        })
    end
    local plannedHa = 0
    for index in pairs(plannedTypes) do
        plannedHa = plannedHa + (areaByType[index] or 0)
    end
    return {
        live = false,
        kpis = {
            {label = T("pln_kpiYear"), value = T("ui_year", year), sub = T("pln_kpiYearSub"), icon = "calendar"},
            {label = T("pln_kpiGoods"), value = tostring(#list), sub = T("pln_kpiGoodsSub"), icon = "box"},
            {label = T("pln_kpiPlanCovers"), value = fromFields > 0 and (tostring(covered) .. " / " .. tostring(fromFields)) or "-",
             sub = fromFields > 0 and T("pln_kpiPlanCoversSub") or T("pln_kpiNeedsNone"),
             color = fromFields == 0 and "faint" or (covered == fromFields and "good" or "warn"), icon = "check"},
            {label = T("pln_kpiHectares"), value = F.formatNumber(plannedHa, 1) .. " / " .. F.formatArea(neededHa, 1),
             sub = T("pln_kpiHectaresSub"), color = fromFields == 0 and "faint" or (plannedHa + 1e-6 >= neededHa and "good" or "warn"),
             icon = "field"},
            {label = T("pln_kpiNotFields"), value = tostring(notFields), sub = T("pln_kpiNotFieldsSub"), color = "faint", icon = "cross"},
        },
        columns = {
            {key = "good", title = T("pln_colGood"), w = 150},
            {key = "need", title = T("pln_colNeed"), w = 100, align = "right"},
            {key = "stock", title = T("pln_colStock"), w = 95, align = "right"},
            {key = "harvest", title = T("pln_colHarvest"), w = 120, align = "right"},
            {key = "area", title = T("pln_colAreaPlanNeed"), w = 150, align = "right"},
            {key = "cover", title = T("pln_colCover"), w = 160, kind = "bar"},
            {key = "source", title = T("pln_colSource")},
        },
        rows = rows,
        sort = {key = "area"},
        empty = T("pln_noDemand"),
        summary = {title = T("tab_plan_demand"), icon = "box",
                   notes = T("pln_demandNote") .. "\n" .. T("pln_demandYearNote", F.formatPercent(factor))},
        detail = function(row)
            local e = row.entry
            if e == nil then
                return nil
            end
            local have = e.harvest + (e.stockCounts and e.stock or 0)
            local missing = math.max(0, e.perYear - (e.best ~= nil and have or e.stock))
            local lines = {
                {label = T("pln_colNeed"), value = F.formatVolume(e.perYear)},
                {label = T("pln_perMonth"), value = F.formatVolume(e.perYear / 12)},
                {label = T("pln_colStock"), value = F.formatVolume(e.stock), color = (e.best ~= nil and not e.stockCounts) and "faint" or nil},
            }
            if e.best ~= nil then
                table.insert(lines, {label = T("pln_fromFields"),
                                     value = T("pln_fromFieldsYes", e.best.crop.title, F.formatVolumeShort(e.best.perHa * factor)), color = "good"})
                if e.best.skipped then
                    table.insert(lines, {label = T("pln_colSuggestion"), value = T("pln_leftOut"), color = "warn"})
                end
                table.insert(lines, {label = T("pln_colHarvest"), value = F.formatVolume(e.harvest)})
                table.insert(lines, {label = T("pln_areaPlanned"), value = F.formatArea(e.area, 1),
                                     color = e.area + 1e-6 >= e.neededHa and "good" or "warn"})
                table.insert(lines, {label = T("pln_areaNeeded"), value = F.formatArea(e.neededHa, 1)})
                if reserve() > 0 then
                    table.insert(lines, {label = T("pln_target"), value = F.formatVolume(e.perYear * (1 + reserve()))})
                end
            else
                table.insert(lines, {label = T("pln_fromFields"), value = T("pln_fromFieldsNo"), color = "faint"})
            end
            table.insert(lines, {label = T("pln_missing"), value = F.formatVolume(missing), color = missing > 0 and "warn" or "good"})
            table.insert(lines, {label = T("pln_colCover"), value = F.formatPercent(math.min(e.shownCoverage, 9.99)),
                                 bar = F.clamp(e.shownCoverage, 0, 1), color = F.levelColor(F.clamp(e.shownCoverage, 0, 1))})
            local actions
            if e.best ~= nil then
                actions = {
                    {text = T("tab_plan_suggest"), run = function(_, c) c.open("plan", "suggest") end},
                    {text = T("tab_plan_plan"), run = function(_, c) c.open("plan", "plan") end},
                }
            end
            return {title = e.title, sub = T("pln_demandSub") .. "  ·  " .. T("ui_year", year), icon = "box",
                    image = e.fillTypeIndex ~= nil and F.getFillTypeIcon(e.fillTypeIndex) or nil,
                    badge = e.shownCoverage >= 1 and {text = T("pln_covered"), color = "good"}
                        or {text = T("pln_short"), color = "warn"},
                    lines = lines, actions = actions,
                    notes = T("pln_demandYearNote", F.formatPercent(factor))}
        end,
        tabAction = yearAction(state, year),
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
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = info.crop
        local source = "now"
        if crop == nil or info.growthKind == "harvested" or info.growthKind == "withered" then
            crop = plannedCrop(info.id, now.year)
            source = "plan"
        end
        if crop ~= nil and crop.literPerSqm > 0 then
            local liters = FOCrops.expectedLiters(crop, info.areaHa, info.yieldFactor or 1)
            local price = FOCrops.bestPrice(crop)
            local value = liters * price
            local seedCost = 0
            local seeds = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByName("SEEDS") or nil
            if source == "plan" and seeds ~= nil then
                seedCost = FOCrops.seedLiters(crop, info.areaHa) * (seeds.pricePerLiter or 0)
            end
            total = total + value - seedCost
            totalHa = totalHa + info.areaHa
            byCrop[crop.title] = (byCrop[crop.title] or 0) + value
            table.insert(rows, {
                key = info.id,
                icon = cropIcon(crop),
                cells = {
                    field = FOFields.displayName(info),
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
            local detail = FOFields.detail(FOFields.byId(row.key), c)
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

-- strictness: which rotation scores a suggestion may have, and how much the rotation weighs against the value
local STRICT = {relaxed = {min = -2, weight = 0.04}, normal = {min = -1, weight = 0.08}, strict = {min = 0, weight = 0.15}}

-- what a crop is worth per ha on a field: the Advisor's margin per ha (an estimate: revenue minus seed, fertilizer,
-- lime, herbicide, fuel) when FOAdvisor has one, else today's value per ha (expected liters x best price).
-- Returns the value and the basis: "margin" | "value"
function FOViewPlan.cropValue(info, crop)
    if FOAdvisor ~= nil and FOAdvisor.getCropMargin ~= nil then
        local m = FOAdvisor.getCropMargin(crop.name)
        if m ~= nil and type(m.marginPerHa) == "number" then
            return m.marginPerHa, "margin"
        end
    end
    return FOCrops.expectedLiters(crop, 1, info.yieldFactor or 1) * FOCrops.bestPrice(crop), "value"
end

-- the basis the suggestions use (the Advisor's margins when that module is there)
function FOViewPlan.valueBasis()
    if FOAdvisor ~= nil and FOAdvisor.getCropMargin ~= nil then
        return "margin"
    end
    return "value"
end

-- the best crop for a field in a year: margin (or value) per ha, with the rotation as a tie breaker. Returns the crop,
-- its value per ha, every candidate {crop, value, basis, score, verdict, reason ("ok" | "skipped" | "rotation" |
-- "noYield")} and the basis the best one was ranked by ("margin" | "value")
function FOViewPlan.suggest(info, year, extra)
    local rule = STRICT[strictness()] or STRICT.normal
    local best, bestScore, bestValue, bestBasis = nil, nil, 0, FOViewPlan.valueBasis()
    local candidates = {}
    for _, crop in ipairs(FOCrops.getPlantable()) do
        if not crop.isCatchCrop then
            local c = {crop = crop, value = 0, score = 0}
            if crop.literPerSqm <= 0 then
                c.reason = "noYield"
            elseif FOCrops.isSkipped(crop) then
                c.reason = "skipped"
            else
                local v = FOViewPlan.verdict(info, year, crop, extra)
                c.verdict, c.score = v, v.score
                c.value, c.basis = FOViewPlan.cropValue(info, crop)
                if v.score < rule.min then
                    c.reason = "rotation"
                else
                    c.reason = "ok"
                    -- a margin can be negative: the rotation moves it by a share of its size either way
                    local score = c.value + math.abs(c.value) * rule.weight * v.score
                    c.weighted = score
                    if bestScore == nil or score > bestScore then
                        best, bestScore, bestValue, bestBasis = crop, score, c.value, c.basis
                    end
                end
            end
            table.insert(candidates, c)
        end
    end
    FarmOps.sortBy(candidates, function(c) return -(c.weighted or -1e12) end)
    return best, bestValue, candidates, bestBasis
end

-- the first year a field can take a new crop (a crop in the ground this year: next year)
local function firstOpenYear(info)
    local now = F.now()
    return FOFields.nextCropYear(info)
end

-- Plan ahead: a proposal for every open year of every own field, up to the years planned. Each year: the farm's own
-- needs first (setting planForNeeds; Demand less the stock (first year only) and what is planned or growing), always the
-- least covered need next with the open field whose best fitting crop for it scores highest (margin + rotation, as
-- suggest ranks them); then every other open field gets its best crop by margin (or value). The next year's rotation
-- follows these proposals. Returns {proposals = {{key, info, year, crop, perHa, score, verdict, reason = "need" |
-- "margin" | "share", need = demand entry, liters, limited = {crop, share} (reason "share")}, ...}, needs = n,
-- covered = needs covered in every year, years = n, maxShare = 0.2 .. 0.6 or nil, reserve = 0 .. 0.3}
-- Safety reserve (setting): a need counts as covered at its yearly use plus the reserve. Max. share (setting): a crop
-- chosen by margin may not take more of the farm's land in a year than the share (planned and growing crops and the
-- crops for the farm's needs count, but are never held back); the field gets its next best crop instead, bigger
-- fields choose first. A crop's first field may go over it (one big field), and when no crop fits it the best stays.
function FOViewPlan.planAhead()
    local now = F.now()
    local years = planYears()
    local fields = FOFields.getOwn()
    local needs = {}
    if setting("planForNeeds") ~= false then
        -- only needs a field can grow (water, straw, mineral feed are not crops)
        local growable = growableTypes()
        for _, entry in ipairs(collectDemand()) do
            if entry.perYear > 0 then
                local set, any = {}, false
                for _, index in ipairs(demandIndices(entry)) do
                    set[index] = true
                    any = any or growable[index] ~= nil
                end
                if any then
                    table.insert(needs, {entry = entry, set = set, coveredAll = true})
                end
            end
        end
    end
    local stock = FOStorage ~= nil and FOStorage.getTotals ~= nil and FOStorage.getTotals() or {}
    local extra, proposals = {}, {}
    local cap, spare = maxShare(), 1 + reserve()
    local totalArea = 0
    for _, info in ipairs(fields) do
        totalArea = totalArea + (info.areaHa or 0)
    end
    for year = now.year, now.year + years - 1 do
        -- what is planned or growing already, and the fields still open this year; the land per crop
        local supply, open, land = {}, {}, {}
        for _, info in ipairs(fields) do
            local fixed = plannedCrop(info.id, year)
            if fixed == nil and year == now.year and growsNow(info) then
                fixed = info.crop
            end
            if fixed ~= nil then
                land[fixed.index] = (land[fixed.index] or 0) + (info.areaHa or 0)
                if fixed.fillTypeIndex ~= nil then
                    supply[fixed.fillTypeIndex] = (supply[fixed.fillTypeIndex] or 0)
                        + FOCrops.expectedLiters(fixed, info.areaHa, info.yieldFactor or 1)
                end
            elseif year >= firstOpenYear(info) then
                local best, perHa, candidates = FOViewPlan.suggest(info, year, extra)
                table.insert(open, {info = info, best = best, perHa = perHa, candidates = candidates or {}})
            end
        end
        local state = {}
        for _, n in ipairs(needs) do
            local have = 0
            for index in pairs(n.set) do
                have = have + (supply[index] or 0) + (year == now.year and (stock[index] or 0) or 0)
            end
            local target = n.entry.perYear * spare
            table.insert(state, {need = n, target = target, short = target - have})
        end
        local function propose(o, c, reason, need, limited)
            local liters = FOCrops.expectedLiters(c.crop, o.info.areaHa, o.info.yieldFactor or 1)
            extra[o.info.id] = extra[o.info.id] or {}
            extra[o.info.id][year] = c.crop
            land[c.crop.index] = (land[c.crop.index] or 0) + (o.info.areaHa or 0)
            local v = c.verdict or FOViewPlan.verdict(o.info, year, c.crop, extra)
            table.insert(proposals, {key = tostring(o.info.id) .. "_" .. tostring(year), info = o.info, year = year, crop = c.crop,
                                     perHa = c.value or 0, score = v.score or 0, verdict = v, reason = reason, need = need,
                                     liters = liters, limited = limited})
            if c.crop.fillTypeIndex ~= nil then
                for _, st in ipairs(state) do
                    if st.need.set[c.crop.fillTypeIndex] then
                        st.short = st.short - liters
                    end
                end
            end
        end
        -- the farm's needs: the least covered one next, with the open field that suits it best
        local taken = {}
        while true do
            local pick, pickShare = nil, nil
            for _, st in ipairs(state) do
                if st.short > 0 and not st.stuck then
                    local share = st.short / st.target
                    if pick == nil or share > pickShare then
                        pick, pickShare = st, share
                    end
                end
            end
            if pick == nil then
                break
            end
            local bestOpen, bestCandidate = nil, nil
            for i, o in ipairs(open) do
                if not taken[i] then
                    -- candidates come best first: the first that feeds this need is the field's best for it
                    for _, c in ipairs(o.candidates) do
                        if c.reason == "ok" and c.crop.fillTypeIndex ~= nil and pick.need.set[c.crop.fillTypeIndex] then
                            if bestCandidate == nil or (c.weighted or 0) > (bestCandidate.weighted or 0) then
                                bestOpen, bestCandidate = i, c
                            end
                            break
                        end
                    end
                end
            end
            if bestOpen == nil then
                pick.stuck = true
            else
                taken[bestOpen] = true
                propose(open[bestOpen], bestCandidate, "need", pick.need.entry)
            end
        end
        for _, st in ipairs(state) do
            if st.short > 0 then
                st.need.coveredAll = false
            end
        end
        -- every other open field: its best crop (with a max. share: the best that keeps within it, bigger fields first)
        local order = {}
        for i, o in ipairs(open) do
            if not taken[i] and o.best ~= nil then
                table.insert(order, o)
            end
        end
        if cap ~= nil then
            table.sort(order, function(a, b)
                if (a.info.areaHa or 0) ~= (b.info.areaHa or 0) then
                    return (a.info.areaHa or 0) > (b.info.areaHa or 0)
                end
                return (a.info.number or 0) < (b.info.number or 0)
            end)
        end
        for _, o in ipairs(order) do
            local best, chosen = nil, nil
            for _, c in ipairs(o.candidates) do
                if c.reason == "ok" then
                    best = best or c
                    local used = land[c.crop.index] or 0
                    if cap == nil or used <= 0 or totalArea <= 0
                        or (used + (o.info.areaHa or 0)) / totalArea <= cap + 1e-9 then
                        chosen = c
                        break
                    end
                end
            end
            if best == nil or best.crop ~= o.best then
                -- (suggest's best is its first "ok" candidate; should they ever differ, suggest wins)
                best, chosen = {crop = o.best, value = o.perHa}, nil
            end
            if chosen == nil or chosen.crop == best.crop then
                propose(o, chosen or best, "margin", nil)
            else
                local share = ((land[best.crop.index] or 0) + (o.info.areaHa or 0)) / totalArea
                propose(o, chosen, "share", nil, {crop = best.crop, share = share})
            end
        end
    end
    local covered = 0
    for _, n in ipairs(needs) do
        if n.coveredAll then
            covered = covered + 1
        end
    end
    return {proposals = proposals, needs = #needs, covered = covered, years = years, maxShare = cap, reserve = spare - 1}
end

local function buildSuggest(ctx)
    local now = F.now()
    local plan = FOViewPlan.planAhead()
    local rows, byKey = {}, {}
    local skipped, forNeeds = 0, 0
    for _, crop in ipairs(FOCrops.getPlantable()) do
        if FOCrops.isSkipped(crop) then
            skipped = skipped + 1
        end
    end
    local byMargin = FOViewPlan.valueBasis() == "margin"
    local limitedCount = 0
    for _, s in ipairs(plan.proposals) do
        byKey[s.key] = s
        if s.limited ~= nil then
            limitedCount = limitedCount + 1
        end
        local info = s.info
        local reason
        if s.reason == "need" then
            forNeeds = forNeeds + 1
            reason = {text = T("pln_forNeed", s.need.title), color = "info"}
        elseif s.reason == "share" then
            reason = {text = T("pln_forShare"), color = "warn"}
        else
            reason = {text = T(byMargin and "pln_forMargin" or "pln_forValue"), color = "dim"}
        end
        table.insert(rows, {
            key = s.key,
            icon = cropIcon(s.crop, "leaf"),
            cells = {
                field = FOFields.displayName(info),
                year = T("ui_yearShort", s.year),
                crop = {text = s.crop.title, color = "good"},
                reason = reason,
                perHa = F.formatMoney(s.perHa),
                total = {text = F.formatMoney(s.perHa * info.areaHa), color = "accent"},
                rotation = scoreBadge(s.score),
            },
            sort = {field = info.number * 10 + (s.year - now.year), year = s.year * 100000 + info.number, perHa = s.perHa,
                    total = s.perHa * info.areaHa, rotation = s.score,
                    reason = s.reason == "need" and 0 or (s.reason == "share" and 2 or 1)},
        })
    end
    local function apply(ctx2, s, quiet)
        local _, ok = setPlan(ctx2, s.info, s.year, s.crop, true)
        s.accepted = ok
        if ok and not quiet then
            local text = T("pln_applied", FOFields.displayName(s.info), T("ui_year", s.year), s.crop.title)
            if #rows > 1 then
                text = text .. "  ·  " .. T("pln_appliedMore", #rows - 1)
            end
            ctx2.toast(text, "good")
        end
        return true
    end
    local needsOn = setting("planForNeeds") ~= false
    return {
        live = false,
        kpis = {
            {label = T("pln_kpiSuggestions"), value = tostring(#rows), sub = T("pln_kpiAheadSub", plan.years), icon = "star"},
            {label = T("pln_kpiNeeds"), value = needsOn and plan.needs > 0 and (tostring(plan.covered) .. " / " .. tostring(plan.needs)) or "-",
             sub = not needsOn and T("pln_kpiNeedsOff") or (plan.needs == 0 and T("pln_kpiNeedsNone") or T("pln_kpiNeedsSub", forNeeds)),
             color = (not needsOn or plan.needs == 0) and "faint" or (plan.covered == plan.needs and "good" or "warn"), icon = "box",
             open = {module = "plan", tab = "demand"}},
            {label = T("pln_kpiHow"), value = byMargin and T("adv_planHowMargin") or T("pln_kpiHowValue"),
             sub = byMargin and T("adv_planHowMarginSub") or T("pln_kpiHowSub"), color = "info", icon = "info"},
            {label = T("pln_kpiSkipped"), value = tostring(skipped), sub = T("pln_kpiSkippedSub"), color = skipped > 0 and "warn" or "faint",
             icon = "cross"},
            {label = T("set_planMaxShare"), value = FOSettings.showValue("planMaxShare"),
             sub = plan.maxShare ~= nil and T("pln_kpiShareSub", limitedCount) or T("pln_kpiShareOff"),
             color = plan.maxShare ~= nil and (limitedCount > 0 and "warn" or "info") or "faint", icon = "gear",
             open = {module = "plan", tab = "settings"}},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "year", title = T("pln_colYear"), w = 60},
            {key = "crop", title = T("pln_colSuggestion"), w = 140},
            {key = "reason", title = T("pln_colFor"), w = 170},
            {key = "perHa", title = byMargin and T("adv_planColMarginHa") or T("pln_colValuePerHa"), w = 120, align = "right"},
            {key = "total", title = byMargin and T("adv_planColMargin") or T("pln_colValue"), w = 120, align = "right"},
            {key = "rotation", title = T("pln_colRotation"), kind = "badge"},
        },
        rows = rows,
        sort = {key = "field"},
        empty = T("pln_allPlanned"),
        detail = function(row, c)
            local s = byKey[row.key]
            if s == nil then
                return nil
            end
            local detail = FOCrops.detail ~= nil and FOCrops.detail(s.crop) or {lines = {}}
            detail.title = FOFields.displayName(s.info) .. "  ·  " .. T("ui_year", s.year)
            detail.sub = T("pln_suggestSub", s.crop.title)
            detail.badge = scoreBadge(s.score)
            local notes = {}
            if s.reason == "need" then
                local sources = {}
                for source in pairs(s.need.sources or {}) do
                    table.insert(sources, T("pln_src_" .. source))
                end
                table.sort(sources)
                table.insert(notes, T("pln_needNote", s.need.title, table.concat(sources, ", "), F.formatVolumeShort(s.liters),
                    F.formatVolumeShort(s.need.perYear)))
                if (plan.reserve or 0) > 0 then
                    table.insert(notes, T("pln_reserveNote", math.floor(plan.reserve * 100 + 0.5)))
                end
            end
            if s.limited ~= nil then
                table.insert(notes, T("pln_shareNote", s.limited.crop.title, math.floor(s.limited.share * 100 + 0.5),
                    math.floor((plan.maxShare or 0) * 100 + 0.5)))
            end
            table.insert(notes, T(s.verdict.reason or "pln_ok"))
            if s.verdict.catchSuggested ~= nil then
                table.insert(notes, T("pln_catchTip", s.verdict.catchSuggested.title, F.periodName(s.verdict.sowPeriod or 1)))
            end
            if s.year > firstOpenYear(s.info) and plannedCrop(s.info.id, s.year - 1) == nil then
                table.insert(notes, T("pln_aheadNote"))
            end
            -- (a crop grown for a need: its need note says why, not the margin)
            table.insert(notes, (byMargin and s.reason ~= "need" and (T("adv_planBasisMargin") .. " ") or "") .. T("pln_suggestNote"))
            detail.notes = table.concat(notes, "\n")
            detail.chart = nil
            detail.actions = {
                {text = T("pln_apply"), run = function(_, c2) return apply(c2, s) end},
                {text = T("tab_plan_why"), run = function(_, c2) c2.open("plan", "why", s.info.id) end},
                {text = T("pln_editPlan"), run = function(_, c2) c2.open("plan", "plan", s.info.id) end},
            }
            return detail
        end,
        tabAction = #rows > 0 and {text = T("pln_applyAll"), run = function(c)
            c.confirm(T("pln_applyAllConfirm", #rows), function()
                -- PLAN-213: only what was taken counts; a client only knows what it sent (refusals come back)
                local accepted = 0
                for _, s in ipairs(plan.proposals) do
                    apply(c, s, true)
                    if s.accepted then
                        accepted = accepted + 1
                    end
                end
                if F.isMultiplayer() and not F.isServer() then
                    c.toast(T("ui_sent"), "good")
                elseif accepted == 0 then
                    c.toast(T("ui_notAllowed"), "bad")
                else
                    c.toast(T("pln_appliedAll", accepted), accepted == #plan.proposals and "good" or "warn")
                end
                return true
            end)
            return false
        end} or nil,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- calendar (the plan per field as a 12-month strip)
---------------------------------------------------------------------------------------------------------------------

-- a 12-month strip (March .. February): S sow the planned crop, H its harvest, N harvest of what grows now, C catch crop
local function planStrip(info, year, crop, catch)
    local now = F.now()
    local months = {}
    local harvest = crop ~= nil and FOCrops.getHarvest(crop) or nil
    local growing = (year == now.year and growsNow(info)) and FOCrops.getHarvest(info.crop) or nil
    for p = 1, 12 do
        local cell
        local s = crop ~= nil and crop.sow[p]
        local h = harvest ~= nil and harvest[p]
        if s and h then
            cell = {color = "info", text = T("cal_letterSow") .. " " .. T("cal_letterHarvest"), alpha = 0.9}
        elseif s then
            cell = {color = "good", text = T("cal_letterSow"), alpha = 0.85}
        elseif h then
            cell = {color = "accent", text = T("cal_letterHarvest"), alpha = 0.6}
        elseif growing ~= nil and growing[p] then
            cell = {color = "warn", text = T("pln_letterNow"), alpha = 0.8}
        elseif catch ~= nil and catch.sow[p] then
            cell = {color = "lime", text = T("pln_letterCatch"), alpha = 0.7}
        end
        local initial = string.sub(F.periodName(p, true), 1, 1)
        if cell == nil then
            cell = {color = "line", alpha = 0.45, text = initial, textColor = "faint"}
            if year == now.year and p == now.period then
                cell = {color = "text", alpha = 0.25, text = initial, textColor = "text"}
            end
        elseif year == now.year and p == now.period then
            cell = {color = cell.color, alpha = 1, text = cell.text}
        end
        months[p] = cell
    end
    return months
end

local function buildCalendar(ctx)
    local state = ctx.state
    local year = selectedYear(state)
    local rows, byKey = {}, {}
    local planned, sowNow, catches = 0, 0, 0
    local now = F.now()
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = plannedCrop(info.id, year)
        local v = crop ~= nil and FOViewPlan.verdict(info, year, crop) or nil
        local catch = v ~= nil and v.catchSuggested or nil
        if crop ~= nil then
            planned = planned + 1
            if year == now.year and crop.sow[now.period] then
                sowNow = sowNow + 1
            end
        end
        if catch ~= nil then
            catches = catches + 1
        end
        byKey[info.id] = {info = info, crop = crop, verdict = v, catch = catch}
        local harvest = crop ~= nil and FOCrops.getHarvest(crop) or nil
        table.insert(rows, {
            key = info.id,
            icon = cropIcon(crop or info.crop),
            dim = crop == nil,
            cells = {
                field = FOFields.displayName(info),
                crop = crop ~= nil and {text = crop.title, color = "good"}
                    or (growingIn(info, year) ~= nil and {text = T("pln_growingCell", info.crop.title), color = "dim"})
                    or {text = T("pln_unplanned"), color = "faint"},
                months = planStrip(info, year, crop, catch),
                harvest = harvest ~= nil and {text = FOCrops.rangeText(harvest), color = "accent"} or {text = "-", color = "faint"},
            },
            sort = {field = info.number, crop = crop ~= nil and F.lower(crop.title) or "~",
                    harvest = harvest ~= nil and (FOCrops.monthsUntil(harvest, 1) or 99) or 99},
        })
    end
    return {
        kpis = {
            {label = T("pln_kpiYear"), value = T("ui_year", year), sub = T("pln_kpiYearSub"), icon = "calendar"},
            {label = T("pln_kpiPlanned"), value = tostring(planned), sub = T("pln_kpiOf", #rows), color = "good", icon = "check",
             progress = #rows > 0 and planned / #rows or 0},
            {label = T("pln_kpiSowNow"), value = tostring(sowNow), sub = T("pln_kpiSowNowSub"), color = "good", icon = "plus"},
            {label = T("pln_kpiCatch"), value = tostring(catches), sub = preferCatch() and T("pln_kpiCatchSub") or T("pln_kpiCatchOff"),
             color = preferCatch() and "lime" or "faint", icon = "leaf"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "crop", title = T("pln_colPlanned"), w = 140},
            {key = "months", title = T("pln_colMonths", F.periodName(1, true), F.periodName(12, true)), w = 420, kind = "months",
             sort = false},
            {key = "harvest", title = T("pln_colHarvestMonths")},
        },
        rows = rows,
        sort = {key = "field"},
        empty = T("fld_noFields"),
        summary = {title = T("tab_plan_calendar"), icon = "calendar", notes = T("pln_calendarNote")},
        detail = function(row, c)
            local item = byKey[row.key]
            if item == nil then
                return nil
            end
            local info, crop = item.info, item.crop
            local lines = {
                {label = T("pln_colNow"), value = info.crop ~= nil and (info.crop.title .. "  ·  " .. (info.growthText or "")) or T("growth_empty")},
            }
            if info.crop ~= nil and year == now.year then
                local h = FOCrops.getHarvest(info.crop)
                table.insert(lines, {label = T("pln_harvestNow"), value = h ~= nil and FOCrops.rangeText(h) or T("ui_unknown"), color = "warn"})
            end
            if crop ~= nil then
                local h = FOCrops.getHarvest(crop)
                table.insert(lines, {label = T("pln_colPlanned"), value = crop.title, color = "good"})
                table.insert(lines, {label = T("pln_sowMonths"), value = FOCrops.rangeText(crop.sow), color = "good"})
                table.insert(lines, {label = T("pln_colHarvestMonths"), value = h ~= nil and FOCrops.rangeText(h) or T("ui_unknown"), color = "accent"})
                local first = FOCrops.monthsUntil(crop.sow, now.period)
                if year == now.year and first ~= nil then
                    table.insert(lines, {label = T("pln_nextSowing"), value = first == 0 and T("ui_thisMonth") or T("ui_inMonths", first)})
                end
                table.insert(lines, {label = T("pln_colRotation"), value = scoreBadge(item.verdict.score).text .. "  ·  " .. T(item.verdict.reason),
                                     color = scoreBadge(item.verdict.score).color})
            end
            if item.catch ~= nil then
                table.insert(lines, {label = T("pln_colCatch"), value = item.catch.title .. "  ·  " .. FOCrops.rangeText(item.catch.sow), color = "lime"})
            end
            return {
                title = FOFields.displayName(info) .. "  ·  " .. T("ui_year", year),
                sub = F.formatArea(info.areaHa),
                icon = "calendar",
                image = crop ~= nil and crop.icon or nil,
                badge = crop ~= nil and {text = crop.title, color = "good"}
                    or (growingIn(info, year) ~= nil and {text = T("pln_growingCell", info.crop.title), color = "dim"})
                    or {text = T("pln_unplanned"), color = "faint"},
                lines = lines,
                notes = T("pln_calendarNote"),
                actions = {
                    {text = T("pln_editPlan"), run = function(_, c2) c2.open("plan", "plan", info.id) end},
                    {text = T("tab_plan_why"), run = function(_, c2) c2.open("plan", "why", info.id) end},
                },
            }
        end,
        tabAction = yearAction(state, year),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- why (the verdict and the suggestion, step by step)
---------------------------------------------------------------------------------------------------------------------

local function stepText(step)
    return T(step.key, unpack(step.args or {}))
end

local function sourceText(source)
    if source == nil then
        return ""
    end
    return "  (" .. T("pln_source_" .. source) .. ")"
end

local function whyDetail(info, year)
    local growing = year == F.now().year and growsNow(info)
    local crop = plannedCrop(info.id, year) or (growing and info.crop or nil)
    local best, bestValue, candidates, basis = nil, 0, {}, nil
    if not growing then
        best, bestValue, candidates, basis = FOViewPlan.suggest(info, year)
    end
    local byMargin = basis == "margin"
    local target = crop or best
    local v = FOViewPlan.verdict(info, year, target)
    local lines = {}
    table.insert(lines, {label = T("pln_whyBefore"), value = (v.previous ~= nil and v.previous.title or T("ui_unknown")) .. sourceText(v.source)})
    if v.catch ~= nil then
        table.insert(lines, {label = T("pln_colCatch"), value = v.catch.title .. (v.catchSuggested ~= nil and ("  ·  " .. T("pln_whySuggested")) or ""),
                             color = "lime"})
    end
    local targetLabel = crop ~= nil and T("pln_colPlanned") or T("pln_colSuggestion")
    if growing and plannedCrop(info.id, year) == nil then
        targetLabel = T("pln_colNow")
    end
    table.insert(lines, {label = targetLabel, value = target ~= nil and target.title or "-", color = crop ~= nil and "accent" or "good"})
    if target ~= nil then
        table.insert(lines, {label = T("pln_whyRule"), value = T(v.reason)})
        table.insert(lines, {label = T("pln_whyStrictness"), value = T("pln_strict_" .. strictness())})
        table.insert(lines, {label = T("pln_whyVerdict"), value = scoreBadge(v.score).text, color = scoreBadge(v.score).color})
    end
    if #candidates > 0 then
        table.insert(lines, {label = T("pln_whyRanking"), value = byMargin and T("adv_planRankingSub") or T("pln_whyRankingSub"), header = true})
    end
    local shown, left = 0, {}
    for _, c in ipairs(candidates) do
        if c.reason == "ok" and shown < 3 then
            shown = shown + 1
            table.insert(lines, {label = shown .. ". " .. c.crop.title,
                value = T("ui_perHa", F.formatMoney(c.value)) .. "  ·  " .. scoreBadge(c.score).text,
                color = (best ~= nil and c.crop.index == best.index) and "good" or "text"})
        elseif c.reason == "skipped" or c.reason == "rotation" then
            table.insert(left, c)
        end
    end
    local skippedNames, rotationNames = {}, {}
    for _, c in ipairs(left) do
        if c.reason == "skipped" then
            table.insert(skippedNames, c.crop.title)
        else
            table.insert(rotationNames, c.crop.title)
        end
    end
    if #skippedNames > 0 and #lines < 13 then
        table.insert(lines, {label = T("pln_whyLeftOut"), value = table.concat(skippedNames, ", "), color = "dim"})
    end
    if #rotationNames > 0 and #lines < 13 then
        table.insert(lines, {label = T("pln_whyRotationOut"), value = table.concat(rotationNames, ", "), color = "dim"})
    end
    while #lines > 13 do
        table.remove(lines)
    end
    -- the same in plain words
    local words = {}
    for _, step in ipairs(v.steps or {}) do
        table.insert(words, stepText(step))
    end
    if target ~= nil then
        table.insert(words, T("pln_stepVerdict", scoreBadge(v.score).text))
    end
    if best ~= nil then
        -- which value ranked the crops: the Advisor's margin per ha or today's value per ha
        table.insert(words, byMargin and T("adv_planBasisMargin") or T("adv_planBasisValue"))
        if crop ~= nil and crop.index ~= best.index then
            table.insert(words, T(byMargin and "adv_planStepBetter" or "pln_stepBetter", best.title, F.formatMoney(bestValue)))
        elseif crop == nil then
            table.insert(words, T("pln_stepSuggest", best.title, F.formatMoney(bestValue)))
        end
    end
    if growing then
        table.insert(words, T("pln_stepGrowing", info.crop.title))
    end
    if v.catchSuggested ~= nil then
        table.insert(words, T("pln_catchTip", v.catchSuggested.title, F.periodName(v.sowPeriod or 1)))
    end
    return {
        title = FOFields.displayName(info) .. "  ·  " .. T("ui_year", year),
        sub = T("pln_whySub"),
        icon = "info",
        image = target ~= nil and target.icon or nil,
        badge = target ~= nil and scoreBadge(v.score) or {text = T("pln_unplanned"), color = "faint"},
        lines = lines,
        notes = table.concat(words, " "),
        actions = {
            {text = T("pln_apply"), enabled = best ~= nil and (crop == nil or crop.index ~= best.index), run = function(_, c)
                -- PLAN-247: says what went in, like Apply in Suggestions
                local _, ok = setPlan(c, info, year, best, true)
                if ok then
                    c.toast(T("pln_applied", FOFields.displayName(info), T("ui_year", year), best.title), "good")
                end
                return true
            end},
            {text = T("pln_editPlan"), run = function(_, c) c.open("plan", "plan", info.id) end},
            {text = T("tab_plan_settings"), run = function(_, c) c.open("plan", "settings") end},
        },
    }
end

local function buildWhy(ctx)
    local state = ctx.state
    local year = selectedYear(state)
    local rows = {}
    local poor, differ = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local growing = year == F.now().year and growsNow(info)
        local crop = plannedCrop(info.id, year) or (growing and info.crop or nil)
        local best = nil
        if not growing then
            best = FOViewPlan.suggest(info, year)
        end
        local v = FOViewPlan.verdict(info, year, crop or best)
        if crop ~= nil and v.score < 0 then
            poor = poor + 1
        end
        if crop ~= nil and best ~= nil and crop.index ~= best.index then
            differ = differ + 1
        end
        table.insert(rows, {
            key = info.id,
            icon = "info",
            iconColor = crop ~= nil and scoreBadge(v.score).color or "faint",
            cells = {
                field = FOFields.displayName(info),
                before = v.previous ~= nil and v.previous.title or {text = "-", color = "faint"},
                planned = crop ~= nil and {text = crop.title, color = "accent"} or {text = "-", color = "faint"},
                verdict = (crop or best) ~= nil and scoreBadge(v.score) or {text = "-", color = "faint"},
                best = best ~= nil and {text = best.title, color = (crop ~= nil and crop.index == best.index) and "good" or "text"}
                    or {text = "-", color = "faint"},
                reason = {text = (crop or best) ~= nil and T(v.reason) or T("pln_planToRate"), color = "dim"},
            },
            sort = {field = info.number, verdict = (crop or best) ~= nil and v.score or 9},
        })
    end
    return {
        live = false,
        kpis = {
            {label = T("pln_kpiYear"), value = T("ui_year", year), sub = T("pln_kpiYearSub"), icon = "calendar"},
            {label = T("pln_kpiPoor"), value = tostring(poor), sub = T("pln_kpiPoorSub"), color = poor > 0 and "warn" or "good", icon = "warn"},
            {label = T("pln_kpiDiffer"), value = tostring(differ), sub = T("pln_kpiDifferSub"), color = differ > 0 and "info" or "faint",
             icon = "star"},
            {label = T("pln_kpiStrictness"), value = T("pln_strict_" .. strictness()), sub = T("pln_kpiStrictnessSub"), color = "info",
             icon = "gear"},
        },
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "before", title = T("pln_whyBefore"), w = 130},
            {key = "planned", title = T("pln_colPlanned"), w = 130},
            {key = "verdict", title = T("pln_whyVerdict"), w = 100, kind = "badge"},
            {key = "best", title = T("pln_colSuggestion"), w = 140},
            {key = "reason", title = T("pln_whyRule")},
        },
        rows = rows,
        sort = {key = "field"},
        empty = T("fld_noFields"),
        summary = {title = T("tab_plan_why"), icon = "info", notes = T("pln_whyNote")},
        detail = function(row) local info = FOFields.byId(row.key) return info ~= nil and whyDetail(info, year) or nil end,
        tabAction = yearAction(state, year),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- settings (the module's settings and the crops the farm leaves out)
---------------------------------------------------------------------------------------------------------------------

-- Clear plan (Settings, Extra 2): every planned crop of the farm from this year on back to "not planned" (a fresh
-- start before Apply all); settings and left-out crops stay. nil when nothing is planned.
local function plannedEntries()
    local list, thisYear = {}, F.now().year
    -- only the farm's own fields (PLAN-304): the server refuses plans for fields the farm doesn't own (CORE-193)
    local own = {}
    for _, info in ipairs(FOFields.getOwn(true)) do
        own[info.id] = true
    end
    for fieldId, years in pairs(FOShared.getPlan()) do
        for year, crop in pairs(years) do
            if crop ~= nil and year >= thisYear and own[fieldId] then
                table.insert(list, {fieldId = fieldId, year = year})
            end
        end
    end
    return list
end

local function clearPlanAction()
    local list = plannedEntries()
    if #list == 0 then
        return nil
    end
    return {text = T("pln_clearAll"), run = function(c)
        c.confirm(T("pln_clearAllConfirm", #list), function()
            local sent, entries = 0, plannedEntries()
            for _, e in ipairs(entries) do
                if FOShared.request({kind = "plan", fieldId = e.fieldId, year = e.year, crop = ""}) then
                    sent = sent + 1
                end
            end
            -- PLAN-305: "empty" only when every change was taken
            if F.isMultiplayer() and not F.isServer() then
                c.toast(T("ui_sent"), "good")
            else
                c.toast(sent == #entries and T("pln_clearedAll") or T("ui_notAllowed"), sent == #entries and "good" or "bad")
            end
            return true
        end)
        return false
    end}
end

local function buildSettings(ctx)
    local rows = FOViewWork ~= nil and FOViewWork.settingRows ~= nil and FOViewWork.settingRows(FOViewPlan.SETTING_KEYS) or {}
    local base = #rows
    local skipped = 0
    for i, crop in ipairs(FOCrops.getPlantable()) do
        if not crop.isCatchCrop then
            local off = FOCrops.isSkipped(crop)
            if off then
                skipped = skipped + 1
            end
            table.insert(rows, {
                key = "c_" .. crop.name,
                icon = cropIcon(crop, "leaf"),
                dim = off,
                cells = {
                    name = T("pln_suggestCrop", crop.title),
                    value = off and {text = T("pln_leftOut"), color = "warn"} or {text = T("pln_suggested"), color = "good"},
                    state = {text = T("pln_farmSetting"), color = "info"},
                },
                sort = {name = base + i, value = off and 0 or 1, state = 2},
            })
        end
    end
    return {
        live = false,
        kpis = {
            {label = T("set_planYears"), value = T("pln_yearsN", planYears()), sub = T("pln_kpiYearsSub"), icon = "calendar"},
            {label = T("set_planRotation"), value = T("pln_strict_" .. strictness()), sub = T("pln_kpiStrictnessSub"), color = "info",
             icon = "gear"},
            {label = T("set_planMaxShare"), value = FOSettings.showValue("planMaxShare"), sub = T("pln_kpiShareSetSub"),
             color = maxShare() ~= nil and "info" or "faint", icon = "leaf"},
            {label = T("set_planForNeeds"), value = setting("planForNeeds") ~= false and T("ui_on") or T("ui_off"),
             sub = setting("planForNeeds") ~= false and T("pln_kpiReserveSub", math.floor(reserve() * 100 + 0.5))
                 or T("pln_kpiForNeedsSub"),
             color = setting("planForNeeds") ~= false and "info" or "faint", icon = "box"},
            {label = T("pln_kpiSkipped"), value = tostring(skipped), sub = T("pln_kpiSkippedSub"), color = skipped > 0 and "warn" or "faint",
             icon = "cross"},
        },
        columns = FOViewWork ~= nil and FOViewWork.SETTING_COLUMNS ~= nil and FOViewWork.SETTING_COLUMNS() or {},
        rows = rows,
        sort = {key = "name"},
        empty = T("pln_noSettings"),
        summary = {title = T("tab_plan_settings"), icon = "gear", notes = T("pln_settingsNote")},
        tabAction = clearPlanAction(),
        detail = function(row)
            if string.sub(row.key, 1, 2) == "s_" then
                return FOViewWork.settingDetail(string.sub(row.key, 3), T("pln_settingsSub"))
            end
            local crop = FOCrops.byName(string.sub(row.key, 3))
            if crop == nil then
                return nil
            end
            local off = FOCrops.isSkipped(crop)
            local entry = FOShared.get(FOCrops.SKIP_KIND, crop.name)
            local lines = {
                {label = T("pln_colSuggestion"), value = off and T("pln_leftOut") or T("pln_suggested"), color = off and "warn" or "good"},
                {label = T("pln_group"), value = T("pln_group_" .. (crop.group or "other"))},
                {label = T("pln_colValuePerHa"), value = F.formatMoney(FOCrops.expectedLiters(crop, 1, 1) * FOCrops.bestPrice(crop))},
                {label = T("pln_sowMonths"), value = FOCrops.rangeText(crop.sow), color = "good"},
            }
            if off and entry ~= nil and entry.by ~= nil then
                table.insert(lines, {label = T("pln_leftOutBy"), value = tostring(entry.by), color = "dim"})
            end
            return {
                title = crop.title, sub = T("pln_cropSettingSub"), image = crop.icon, icon = "leaf",
                badge = off and {text = T("pln_leftOut"), color = "warn"} or {text = T("pln_suggested"), color = "good"},
                lines = lines, notes = T("pln_skipNote"),
                actions = {{text = off and T("pln_suggestAgain") or T("pln_leaveOut"), run = function(_, c)
                    if not FOCrops.setSkipped(crop, not off) then
                        c.toast(T("ui_notAllowed"), "bad")
                    elseif F.isMultiplayer() and not F.isServer() then
                        c.toast(T("ui_sent"), "good")
                    end
                    return true
                end}},
            }
        end,
    }
end

FarmOps.registerModule({
    id = "plan",
    tabs = {
        {id = "plan", build = buildPlan},
        {id = "rotation", build = buildRotation},
        {id = "demand", build = buildDemand},
        {id = "forecast", build = buildForecast},
        {id = "suggest", build = buildSuggest},
        {id = "calendar", build = buildCalendar},
        {id = "why", build = buildWhy},
        {id = "settings", build = buildSettings},
    },
})
