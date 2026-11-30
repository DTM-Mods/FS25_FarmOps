-- FOViewReports: the Reports module (data and the ways things are counted: scripts/data/FOReports.lua).
--   briefing   the morning briefing of today and of the 7 days before (Extra 2 picks the day): yesterday's money,
--              harvests, animals, production and machines (the server's logs), today's reminders, field jobs, contracts
--              ending, weather, stock running out and price alerts reached. At the hour of the setting the day's
--              briefing goes out as one notification (Settings > Modules > Reports).
--   review     the year in review against the year before (Extra 2 picks the year): money, harvests, animals,
--              productions, machines and contracts; "Result by month" shows a chart of both years
--   health     the farm health score (0-100) from five parts with their reasons, tips with the points they add, and the
--              trend of the server's daily score (Extra 2: parts / trend)
--   fieldmap   the own fields coloured by one metric (Extra 2): yield of the last harvest against the base, profit per
--              ha of the last harvest, days since the last field work; the legend shows the ranges, a click selects
--   ranking    own fields ranked by their average profit per ha over the recorded seasons, with the yield trend, the
--              last crop and the best crop on that field
-- Game API: none directly (FOReports and the readers it uses; FOMap.fieldAt and FOMapLayers.outlinesOf for the map).

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps
local R = FOReports

local function dash()
    return {text = "-", color = "faint"}
end

-- "+1 point" / "+6 points"
local function pointsText(n)
    return n == 1 and T("rep_point1") or T("rep_points", n)
end

local function signedColor(v)
    return R.signedColor(v)
end

local function scoreColor(score)
    return F.levelColor((score or 0) / 100)
end

-- "+1.2k €" style for chart axes
local function shortMoney(v)
    v = tonumber(v) or 0
    local sign = v < 0 and "-" or ""
    local a = math.abs(v)
    local text
    if a >= 1000000 then
        text = F.formatNumber(a / 1000000, 1) .. " M"
    elseif a >= 1000 then
        text = F.formatNumber(a / 1000, a >= 10000 and 0 or 1) .. "k"
    else
        text = F.formatNumber(a, 0)
    end
    return sign .. text .. " " .. F.currency()
end

local function linkTitle(module, tab)
    local m = module ~= nil and F.getModule(module) or nil
    if m == nil then
        return tostring(module or "")
    end
    local text = F.moduleTitle(m)
    if tab ~= nil and F.hasText("tab_" .. module .. "_" .. tab) then
        text = text .. " > " .. T("tab_" .. module .. "_" .. tab)
    end
    return text
end

local function goAction(module, tab, rowKey, text)
    if module == nil or F.getModule(module) == nil then
        return nil
    end
    return {text = text or T("rep_goThere"), run = function(_, c) c.open(module, tab, rowKey) end}
end

-- a button that opens another module, named by the module (short enough for the buttons)
local function moduleAction(module, tab, rowKey)
    local m = module ~= nil and F.getModule(module) or nil
    if m == nil then
        return nil
    end
    return goAction(module, tab, rowKey, F.moduleTitle(m))
end

-- "today" / "yesterday" / "5 days ago"
local function daysAgoText(n)
    n = math.max(math.floor((n or 0) + 0.5), 0)
    if n == 0 then
        return T("rep_agoToday")
    elseif n == 1 then
        return T("rep_agoYesterday")
    end
    return T("rep_daysAgo", n)
end

-- "Year 2" (the year before year 1: "Year before")
local function yearName(year)
    if (year or 0) < 1 then
        return T("rep_yearBefore")
    end
    return T("ui_year", year)
end

local function fieldName(id)
    local info = FOFields ~= nil and FOFields.byId ~= nil and FOFields.byId(id) or nil
    if info ~= nil then
        return FOFields.displayName(info)
    end
    return T("ui_field", tostring(id))
end

---------------------------------------------------------------------------------------------------------------------
-- briefing
---------------------------------------------------------------------------------------------------------------------

local SECTION_TEXT = {y = "rep_secYesterday", t = "rep_secToday"}
local SECTION_COLOR = {y = "info", t = "accent"}

local function briefingLines(item, d)
    local lines = {}
    if item.k == "money" then
        table.insert(lines, {label = T("rep_income"), value = F.formatMoney(item.inc or 0), color = "good"})
        table.insert(lines, {label = T("rep_expenses"), value = F.formatMoney(math.abs(item.exp or 0)), color = "bad"})
        table.insert(lines, {label = T("rep_result"), value = d.value, color = d.color})
        table.insert(lines, {label = T("rep_investments"), value = F.formatSignedMoney(item.inv or 0), color = "dim"})
    elseif item.k == "harvest" then
        table.insert(lines, {label = T("rep_amount"), value = F.formatVolume(item.liters or 0), color = "accent"})
        table.insert(lines, {label = T("rep_area"), value = F.formatArea(item.ha or 0, 2)})
        if (item.ha or 0) > 0 then
            table.insert(lines, {label = T("rep_yieldPerHa"), value = T("ui_perHa", F.formatVolumeShort((item.liters or 0) / item.ha))})
        end
    elseif item.k == "weather" then
        local w = R.weatherOf(item)
        table.insert(lines, {label = T("rep_wxNow"), value = R.weatherTypeText(w.now), color = "text"})
        table.insert(lines, {label = T("rep_wxNext"), value = R.weatherHeadline(w), color = w.wetIn ~= nil and "info" or "good"})
        table.insert(lines, {label = T("rep_wxSpray"), value = R.windowText("spray", w.spray, w.sprayAll, w.hour),
                             color = w.spray > 0 and "good" or "bad"})
        table.insert(lines, {label = T("rep_wxHarvest"), value = R.windowText("harvest", w.harvest, w.harvestAll, w.hour),
                             color = w.harvest > 0 and "good" or "bad"})
    elseif item.k == "animals" then
        table.insert(lines, {label = T("rep_births"), value = "+" .. F.formatNumber(item.born or 0), color = "violet"})
        table.insert(lines, {label = T("rep_losses"), value = "-" .. F.formatNumber(item.lost or 0), color = (item.lost or 0) > 0 and "warn" or "dim"})
        table.insert(lines, {label = T("rep_headNow"), value = F.formatNumber(item.count or 0)})
    elseif item.k == "production" then
        table.insert(lines, {label = T("rep_madeValue"), value = F.formatMoney(item.value or 0), color = "good"})
        table.insert(lines, {label = T("rep_profit"), value = F.formatSignedMoney(item.profit or 0), color = signedColor(item.profit)})
    end
    return lines
end

local function briefingDetail(row, b)
    local item = row.item
    if item == nil then
        return nil
    end
    local d = R.describe(item)
    local actions = {}
    local go = goAction(d.module, d.tab, d.rowKey)
    if go ~= nil then
        table.insert(actions, go)
    end
    return {
        title = d.topic,
        sub = T(SECTION_TEXT[item.sec] or "rep_secToday") .. "  ·  " .. R.dayLabel(item.sec == "y" and b.day - 1 or b.day, false),
        icon = d.icon,
        iconColor = d.color,
        badge = d.value ~= "" and {text = d.value, color = d.color} or nil,
        lines = briefingLines(item, d),
        notes = item.k ~= "money" and d.text or nil,
        actions = actions,
    }
end

local function briefingSummary(b, day, hour)
    local lines = {{label = T("rep_day"), value = R.dayLabel(day, false)},
                   {label = T("rep_sendsAt"), value = R.clock(hour)},
                   {label = T("set_notifyBriefing"), value = FOSettings.get("notifyBriefing") ~= false and T("ui_on") or T("ui_off")}}
    return {title = T("tab_reports_briefing"), sub = R.dayLabel(day, false), icon = "report", lines = lines,
            notes = b ~= nil and b.headline or T("rep_briefingNone")}
end

local function buildBriefing(ctx)
    local state = ctx.state
    state.back = F.clamp(state.back or 0, 0, R.BRIEFING_DAYS - 1)
    local today = ctx.now.monotonicDay or 0
    local day = today - state.back
    local hour = tonumber(FOSettings.get("repBriefingHour")) or 6
    local b = R.getBriefing(day)
    local tabAction = {text = T("rep_dayButton", state.back == 0 and T("rep_today") or R.dayLabel(day)), run = function(c)
        c.state.back = ((c.state.back or 0) + 1) % R.BRIEFING_DAYS
        return true
    end}
    local columns = {
        {key = "section", title = T("rep_colWhen"), w = 130, kind = "badge"},
        {key = "topic", title = T("rep_colTopic"), w = 150},
        {key = "what", title = T("rep_colWhat")},
        {key = "value", title = T("rep_colValue"), w = 200, align = "right"},
    }
    local status = T("rep_briefingStatus", R.clock(hour))
    if b == nil then
        return {
            kpis = {{label = T("rep_kpiDay"), value = R.dayLabel(day), sub = T("rep_kpiNothing"), icon = "report", color = "faint"}},
            columns = columns, rows = {}, empty = T("rep_briefingNone"),
            summary = briefingSummary(nil, day, hour), tabAction = tabAction, status = status,
        }
    end
    local rows = {}
    local items = {}
    for _, item in ipairs(b.items) do
        table.insert(items, item)
    end
    if (b.yesterdayCount or 0) == 0 then
        table.insert(items, 1, {sec = "y", k = "quiet"})
    end
    if not b.live and not b.stored then
        table.insert(items, {sec = "t", k = "notKept"})
    end
    local money, liters, crops, jobs, topJob, weather = nil, 0, 0, nil, nil, nil
    for i, item in ipairs(items) do
        local d
        if item.k == "notKept" then
            d = {topic = T("rep_secToday"), text = T("rep_notKeptText"), value = "-", color = "faint", icon = "clock"}
        else
            d = R.describe(item)
        end
        if item.k == "money" then
            money = item
        elseif item.k == "harvest" then
            liters, crops = liters + (item.liters or 0), crops + 1
        elseif item.k == "jobs" then
            jobs = item
        elseif item.k == "job" and topJob == nil then
            topJob = d
        elseif item.k == "weather" then
            weather = item
        end
        table.insert(rows, {
            key = "i" .. i,
            icon = d.icon,
            iconColor = d.color,
            dim = item.k == "quiet" or item.k == "notKept",
            cells = {
                section = {text = T(SECTION_TEXT[item.sec] or "rep_secToday"), color = SECTION_COLOR[item.sec] or "accent"},
                topic = d.topic,
                what = d.text,
                value = d.value ~= "" and {text = d.value, color = d.color} or dash(),
            },
            sort = {section = i, topic = d.topic, what = d.text, value = i},
            item = item,
        })
    end
    local net = money ~= nil and (money.inc or 0) + (money.exp or 0) or nil
    local w = R.weatherOf(weather)
    local kpis = {
        {label = T("rep_kpiYesterday"), value = net ~= nil and F.formatSignedMoney(net) or "-",
         sub = money ~= nil and T("rep_kpiInOut", F.formatMoney(money.inc or 0), F.formatMoney(math.abs(money.exp or 0))) or T("rep_kpiNoMoney"),
         color = net ~= nil and signedColor(net) or "faint", icon = "coins"},
        {label = T("rep_kpiHarvested"), value = liters > 0 and F.formatVolumeShort(liters) or "-",
         sub = crops > 0 and T("rep_kpiCrops", crops) or T("rep_kpiNoHarvest"), color = liters > 0 and "accent" or "faint", icon = "wheat"},
        {label = T("rep_kpiJobs"), value = jobs ~= nil and tostring(jobs.n or 0) or "-",
         sub = topJob ~= nil and topJob.text or (jobs ~= nil and T("rep_kpiJobsNone") or T("rep_kpiNotKept")),
         color = jobs ~= nil and (jobs.n or 0) > 0 and "warn" or "good", icon = "work"},
        {label = T("rep_kpiWeather"), value = w ~= nil and R.weatherHeadline(w) or "-",
         sub = w ~= nil and w.known and R.windowText("spray", w.spray, w.sprayAll, w.hour) or T("rep_kpiNotKept"),
         color = w ~= nil and (w.wetIn ~= nil and "info" or "good") or "faint", icon = w ~= nil and (R.WEATHER_ICON[w.now or ""] or "cloud") or "cloud"},
        {label = T("rep_kpiDay"), value = state.back == 0 and T("rep_today") or R.dayLabel(day),
         sub = b.stored and T("rep_kpiSent", R.clock(b.sentHour or hour)) or (b.live and T("rep_kpiAt", R.clock(hour)) or T("rep_kpiLogsOnly")),
         color = b.stored and "good" or "info", icon = "report"},
    }
    return {
        kpis = kpis,
        columns = columns,
        rows = rows,
        sort = {key = "section"},
        empty = T("rep_briefingNone"),
        detail = function(row) return briefingDetail(row, b) end,
        summary = briefingSummary(b, day, hour),
        tabAction = tabAction,
        status = status,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- review
---------------------------------------------------------------------------------------------------------------------

local SECTION_ICON = {money = "coins", harvest = "wheat", animals = "animal", production = "factory", machines = "tractor",
                      contracts = "contract"}
local SECTION_LINK = {money = {"economy", "history"}, harvest = {"fields", "analysis"}, animals = {"animals", "history"},
                      production = {"production", "profit"}, machines = {"machines", "history"}, contracts = {"contracts", "finished"}}

local function moneyChange(a, b, invert)
    if a == nil or b == nil then
        return dash()
    end
    local diff = a - b
    local color = signedColor(invert and -diff or diff)
    return {text = F.formatSignedMoney(diff), color = color}
end

local function countChange(a, b, invert)
    if a == nil or b == nil then
        return dash()
    end
    local diff = a - b
    local text = diff > 0 and ("+" .. F.formatNumber(diff)) or (diff < 0 and ("-" .. F.formatNumber(-diff)) or "0")
    return {text = text, color = signedColor(invert and -diff or diff)}
end

local function percentChange(a, b, invert)
    if a == nil or b == nil or b <= 0 then
        return dash()
    end
    local change = (a - b) / b
    local text = (change >= 0 and "+" or "-") .. F.formatPercent(math.abs(change))
    return {text = text, color = signedColor((invert and -change or change) * 1000)}
end

local function pointsChange(a, b)
    if a == nil or b == nil then
        return dash()
    end
    local diff = a - b
    return {text = (diff >= 0 and "+" or "-") .. F.formatPercent(math.abs(diff)), color = signedColor(diff * 1000)}
end

local function monthText(m)
    if m == nil then
        return dash()
    end
    return {text = F.periodName(m.period, true) .. "  ·  " .. F.formatSignedMoney(m.net), color = signedColor(m.net)}
end

local function cropText(c)
    if c == nil then
        return dash()
    end
    local text = F.formatVolumeShort(c.liters)
    if c.perHa ~= nil then
        text = text .. "  ·  " .. T("ui_perHa", F.formatVolumeShort(c.perHa))
    end
    return text
end

local function fieldText(f)
    if f == nil then
        return dash()
    end
    return {text = fieldName(f.fieldId) .. "  ·  " .. F.formatPercent(f.ratio), color = F.levelColor(F.clamp((f.ratio - 0.5) / 0.7, 0, 1))}
end

local function reviewRows(cur, prev)
    local rows, order = {}, 0
    local function add(section, id, item, this, last, change, info)
        order = order + 1
        table.insert(rows, {
            key = section .. "_" .. id,
            icon = SECTION_ICON[section],
            cells = {section = {text = T("rep_sec_" .. section), color = "info"}, item = item, this = this, last = last, change = change},
            sort = {section = order, item = item, change = order},
            section = section,
            info = info or {},
        })
    end
    local m, pm = cur.money, prev.money
    local hasPrev = pm.count > 0
    local has = m.count > 0
    local function money(v, ok)
        if not ok then
            return dash()
        end
        return F.formatMoney(v)
    end
    add("money", "income", T("rep_income"), money(m.income, has), money(pm.income, hasPrev),
        moneyChange(has and m.income or nil, hasPrev and pm.income or nil))
    add("money", "expenses", T("rep_expenses"), money(math.abs(m.expenses), has), money(math.abs(pm.expenses), hasPrev),
        moneyChange(has and math.abs(m.expenses) or nil, hasPrev and math.abs(pm.expenses) or nil, true))
    add("money", "result", T("rep_result"), has and {text = F.formatSignedMoney(m.net), color = signedColor(m.net)} or dash(),
        hasPrev and {text = F.formatSignedMoney(pm.net), color = signedColor(pm.net)} or dash(),
        moneyChange(has and m.net or nil, hasPrev and pm.net or nil))
    add("money", "best", T("rep_bestMonth"), monthText(m.best), monthText(pm.best),
        moneyChange(m.best ~= nil and m.best.net or nil, pm.best ~= nil and pm.best.net or nil))
    add("money", "worst", T("rep_worstMonth"), monthText(m.worst), monthText(pm.worst),
        moneyChange(m.worst ~= nil and m.worst.net or nil, pm.worst ~= nil and pm.worst.net or nil))
    -- harvests: every crop of either year, the bigger ones first
    local h, ph = cur.harvest, prev.harvest
    local names, seen = {}, {}
    for _, list in ipairs({h.crops, ph.crops}) do
        for _, c in ipairs(list) do
            if not seen[c.name] then
                seen[c.name] = true
                table.insert(names, c.name)
            end
        end
    end
    local function find(list, name)
        for _, c in ipairs(list) do
            if c.name == name then
                return c
            end
        end
        return nil
    end
    for i, name in ipairs(names) do
        if i > 8 then
            break
        end
        local c, pc = find(h.crops, name), find(ph.crops, name)
        local title = (c or pc).title
        local change
        if c ~= nil and pc ~= nil and c.perHa ~= nil and pc.perHa ~= nil then
            change = percentChange(c.perHa, pc.perHa)
        else
            change = percentChange(c ~= nil and c.liters or nil, pc ~= nil and pc.liters or nil)
        end
        add("harvest", "crop_" .. name, title, cropText(c), cropText(pc), change, {crop = c, prevCrop = pc})
    end
    if #names == 0 then
        add("harvest", "none", T("rep_noHarvest"), dash(), dash(), dash())
    else
        add("harvest", "bestField", T("rep_bestField"), fieldText(h.bestField), fieldText(ph.bestField),
            pointsChange(h.bestField ~= nil and h.bestField.ratio or nil, ph.bestField ~= nil and ph.bestField.ratio or nil))
        add("harvest", "worstField", T("rep_worstField"), fieldText(h.worstField), fieldText(ph.worstField),
            pointsChange(h.worstField ~= nil and h.worstField.ratio or nil, ph.worstField ~= nil and ph.worstField.ratio or nil))
    end
    -- animals
    local a, pa = cur.animals, prev.animals
    if a ~= nil or pa ~= nil then
        local function n(t, key)
            return t ~= nil and t[key] or nil
        end
        local function cell(v)
            return v ~= nil and F.formatNumber(v) or dash()
        end
        add("animals", "start", T("rep_headStart"), cell(n(a, "start")), cell(n(pa, "start")), countChange(n(a, "start"), n(pa, "start")))
        add("animals", "finish", T("rep_headEnd"), cell(n(a, "finish")), cell(n(pa, "finish")), countChange(n(a, "finish"), n(pa, "finish")))
        add("animals", "births", T("rep_births"), cell(n(a, "births")), cell(n(pa, "births")), countChange(n(a, "births"), n(pa, "births")))
        add("animals", "losses", T("rep_losses"), cell(n(a, "losses")), cell(n(pa, "losses")),
            countChange(n(a, "losses"), n(pa, "losses"), true))
    end
    -- productions
    local p, pp = cur.production, prev.production
    if p ~= nil or pp ~= nil then
        add("production", "made", T("rep_made"), p ~= nil and F.formatVolumeShort(p.made) or dash(), pp ~= nil and F.formatVolumeShort(pp.made) or dash(),
            percentChange(p ~= nil and p.made or nil, pp ~= nil and pp.made or nil))
        add("production", "profit", T("rep_profit"), p ~= nil and {text = F.formatSignedMoney(p.profit), color = signedColor(p.profit)} or dash(),
            pp ~= nil and {text = F.formatSignedMoney(pp.profit), color = signedColor(pp.profit)} or dash(),
            moneyChange(p ~= nil and p.profit or nil, pp ~= nil and pp.profit or nil))
    end
    -- machines
    local mc, pmc = cur.machines, prev.machines
    add("machines", "hours", T("rep_hours"), F.formatHours(mc.hours), pmc.hours > 0 and F.formatHours(pmc.hours) or dash(),
        percentChange(mc.hours, pmc.hours > 0 and pmc.hours or nil))
    add("machines", "repairs", T("rep_repairs"), T("rep_repairsValue", mc.repairs, F.formatMoney(mc.repairCost)),
        T("rep_repairsValue", pmc.repairs, F.formatMoney(pmc.repairCost)), moneyChange(mc.repairCost, pmc.repairCost, true))
    add("machines", "value", T("rep_fleetValue"), mc.value ~= nil and F.formatMoney(mc.value) or dash(),
        pmc.value ~= nil and F.formatMoney(pmc.value) or dash(), moneyChange(mc.value, pmc.value))
    -- contracts
    add("contracts", "count", T("rep_contractsPaid"), has and F.formatNumber(m.missionCount) or dash(),
        hasPrev and F.formatNumber(pm.missionCount) or dash(), countChange(has and m.missionCount or nil, hasPrev and pm.missionCount or nil))
    add("contracts", "earnings", T("rep_earnings"), money(m.missions, has), money(pm.missions, hasPrev),
        moneyChange(has and m.missions or nil, hasPrev and pm.missions or nil))
    return rows
end

local function reviewChart(cur, prev, now)
    local bars = {}
    for p = 1, 12 do
        local m, pm = cur.money.months[p], prev.money.months[p]
        table.insert(bars, {value = m ~= nil and m.net or 0, value2 = pm ~= nil and pm.net or 0, label = F.periodName(p, true),
                            color = "accent", color2 = "dim", current = cur.current and p == now.period,
                            text = m ~= nil and shortMoney(m.net) or nil})
    end
    return {title = T("rep_chartTitle", yearName(cur.year)), legend = T("rep_chartLegend", yearName(cur.year), yearName(cur.year - 1)),
            bars = bars, format = shortMoney}
end

local function reviewDetail(row, cur, prev)
    local section = row.section
    local cells = row.cells
    local function cellText(v)
        if type(v) == "table" then
            return v.text, v.color
        end
        return v, nil
    end
    local thisText, thisColor = cellText(cells.this)
    local lastText, lastColor = cellText(cells.last)
    local changeText, changeColor = cellText(cells.change)
    local lines = {
        {label = cur.current and T("rep_colYearSoFar", cur.year) or yearName(cur.year), value = thisText, color = thisColor or "text"},
        {label = yearName(prev.year), value = lastText, color = lastColor or "dim"},
        {label = T("rep_colChange"), value = changeText, color = changeColor},
    }
    local info = row.info or {}
    if info.crop ~= nil or info.prevCrop ~= nil then
        for _, pair in ipairs({{info.crop, cur.year}, {info.prevCrop, prev.year}}) do
            local c = pair[1]
            if c ~= nil then
                table.insert(lines, {label = yearName(pair[2]), value = T("rep_cropArea", F.formatArea(c.ha, 1), c.fields), color = "dim"})
            end
        end
    end
    if section == "money" then
        table.insert(lines, {label = T("rep_monthsCounted"), value = tostring(cur.money.count), color = "dim"})
        if cur.current and prev.money.count > 0 then
            -- the year before up to the same month: a fair comparison while this year is still running
            local inc, exp = 0, 0
            for p = 1, F.now().period do
                local m = prev.money.months[p]
                if m ~= nil then
                    inc, exp = inc + m.income, exp + m.expenses
                end
            end
            table.insert(lines, {label = T("rep_sameMonths", yearName(prev.year)), value = "", header = true})
            table.insert(lines, {label = T("rep_income"), value = F.formatMoney(inc), color = "good"})
            table.insert(lines, {label = T("rep_expenses"), value = F.formatMoney(math.abs(exp)), color = "bad"})
            table.insert(lines, {label = T("rep_result"), value = F.formatSignedMoney(inc + exp), color = signedColor(inc + exp)})
        end
    end
    local link = SECTION_LINK[section]
    local actions = {{text = T("rep_byMonth"), run = function(_, c)
        c.state.chart = true
        return true
    end}}
    if link ~= nil then
        local go = moduleAction(link[1], link[2])
        if go ~= nil then
            table.insert(actions, go)
        end
    end
    return {title = cellText(cells.item), sub = T("rep_sec_" .. section) .. "  ·  " .. yearName(cur.year), icon = SECTION_ICON[section],
            lines = lines, notes = T("rep_note_" .. section), actions = actions}
end

local function buildReview(ctx)
    local state = ctx.state
    local years = R.getYears()
    state.yearIndex = F.clamp(state.yearIndex or 1, 1, math.max(#years, 1))
    local year = years[state.yearIndex] or ctx.now.year
    local cur, prev = R.getYearReview(year), R.getYearReview(year - 1)
    local tabAction = {text = T("rep_yearButton", year), run = function(c)
        c.state.yearIndex = (c.state.yearIndex or 1) % math.max(#years, 1) + 1
        return true
    end}
    local m, pm = cur.money, prev.money
    local animals = cur.animals
    local kpis = {
        {label = T("rep_kpiResult", yearName(year)), value = m.count > 0 and F.formatSignedMoney(m.net) or "-",
         sub = pm.count > 0 and T("rep_kpiPrevYear", yearName(year - 1), F.formatSignedMoney(pm.net)) or T("rep_kpiNoPrev"),
         color = m.count > 0 and signedColor(m.net) or "faint", icon = "coins"},
        {label = T("rep_income"), value = F.formatMoney(m.income, true),
         sub = pm.count > 0 and pm.income > 0 and T("rep_kpiVsPrev", percentChange(m.income, pm.income).text) or T("rep_kpiNoPrev"),
         color = "good", icon = "up"},
        {label = T("rep_kpiHarvest"), value = cur.harvest.liters > 0 and F.formatVolumeShort(cur.harvest.liters) or "-",
         sub = T("rep_kpiHarvestSub", #cur.harvest.crops, cur.harvest.seasons), color = "accent", icon = "wheat"},
        {label = T("rep_kpiAnimals"), value = animals ~= nil and F.formatNumber(animals.finish or 0) or "-",
         sub = animals ~= nil and T("rep_kpiAnimalsSub", animals.births, animals.losses) or T("rep_kpiNoAnimals"), color = "info", icon = "animal"},
        {label = T("rep_kpiContracts"), value = F.formatNumber(m.missionCount), sub = T("rep_kpiEarnings", F.formatMoney(m.missions, true)),
         color = "violet", icon = "contract"},
    }
    local status = cur.current and T("rep_reviewStatusRunning") or T("rep_reviewStatus")
    if state.chart then
        local best, worst = m.best, m.worst
        return {
            main = "chart",
            kpis = kpis,
            chart = reviewChart(cur, prev, ctx.now),
            columns = {{key = "chart", title = string.format("review:%d:%d:%d", year, math.floor(m.net), math.floor(pm.net))}},
            rows = {},
            summary = {
                title = T("rep_chartTitle", yearName(year)),
                sub = T("rep_chartSub", yearName(year - 1)),
                icon = "calendar",
                lines = {
                    {label = T("rep_kpiResult", yearName(year)), value = F.formatSignedMoney(m.net), color = signedColor(m.net)},
                    {label = T("rep_kpiResult", yearName(year - 1)), value = pm.count > 0 and F.formatSignedMoney(pm.net) or "-",
                     color = signedColor(pm.net)},
                    {label = T("rep_bestMonth"), value = best ~= nil and monthText(best).text or "-", color = "good"},
                    {label = T("rep_worstMonth"), value = worst ~= nil and monthText(worst).text or "-", color = "bad"},
                },
                notes = T("rep_note_money"),
                actions = {
                    {text = T("rep_showList"), run = function(_, c)
                        c.state.chart = false
                        return true
                    end},
                    moduleAction("economy", "history"),
                },
            },
            tabAction = tabAction,
            status = status,
        }
    end
    return {
        kpis = kpis,
        columns = {
            {key = "section", title = T("rep_colSection"), w = 130, kind = "badge"},
            {key = "item", title = T("rep_colItem")},
            {key = "this", title = cur.current and T("rep_colYearSoFar", year) or yearName(year), w = 210, align = "right"},
            {key = "last", title = yearName(year - 1), w = 210, align = "right"},
            {key = "change", title = T("rep_colChange"), w = 130, align = "right"},
        },
        rows = reviewRows(cur, prev),
        sort = {key = "section"},
        empty = T("rep_reviewNone"),
        detail = function(row) return reviewDetail(row, cur, prev) end,
        tabAction = tabAction,
        status = status,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- health
---------------------------------------------------------------------------------------------------------------------

local HEALTH_MODES = {"parts", "trend"}

local function partDetail(part)
    local lines = {}
    for i, reason in ipairs(part.reasons or {}) do
        if i > 12 then
            break
        end
        table.insert(lines, {label = reason.label, value = reason.value, color = reason.color})
    end
    local link = R.PART_LINK[part.id]
    local actions = {}
    local go = link ~= nil and moduleAction(link[1], link[2]) or nil
    if go ~= nil then
        table.insert(actions, go)
    end
    table.insert(actions, {text = T("rep_showTrend"), run = function(_, c)
        c.state.mode = 2
        return true
    end})
    return {title = T("rep_part_" .. part.id), sub = T("rep_partSub", F.round(part.weight, 0), F.formatPercent(part.share or 0)),
            icon = R.PART_ICON[part.id], iconColor = scoreColor(part.score), badge = {text = T("rep_scoreValue", F.round(part.score, 0)),
            color = scoreColor(part.score)}, lines = lines, notes = T("rep_how_" .. part.id), actions = actions}
end

local function tipDetail(tip)
    local actions = {}
    local go = goAction(tip.module, tip.tab, tip.rowKey)
    if go ~= nil then
        table.insert(actions, go)
    end
    return {title = tip.text, sub = T("rep_tipSub", T("rep_part_" .. tostring(tip.part))), icon = tip.icon or "up", iconColor = "good",
            badge = {text = pointsText(tip.points), color = "good"},
            lines = {{label = T("rep_tipPoints"), value = pointsText(tip.points), color = "good"},
                     {label = T("rep_tipWhere"), value = linkTitle(tip.module, tip.tab)}},
            notes = T("rep_tipNote"), actions = actions}
end

local function healthLabel(point)
    if point.period == nil then
        return "?"
    end
    if (point.dayInPeriod or 1) == 1 then
        return F.periodName(point.period, true)
    end
    return tostring(point.dayInPeriod)
end

local function healthTrend(health, history, now)
    local bars = {}
    local first = math.max(1, #history - 23)
    for i = first, #history do
        local point = history[i]
        table.insert(bars, {value = point.score, label = healthLabel(point), color = scoreColor(point.score),
                            text = F.formatNumber(point.score, 0)})
    end
    if health.score ~= nil and (#history == 0 or history[#history].day ~= now.monotonicDay) then
        if #bars >= 24 then
            table.remove(bars, 1)
        end
        table.insert(bars, {value = health.score, label = T("rep_now"), color = scoreColor(health.score), text = F.formatNumber(health.score, 0),
                            current = true})
    end
    return {title = T("rep_trendTitle"), legend = T("rep_trendLegend"), bars = bars, format = function(v) return F.formatNumber(v, 0) end}
end

local function buildHealth(ctx)
    local state = ctx.state
    state.mode = state.mode or 1
    if HEALTH_MODES[state.mode] == nil then
        state.mode = 1
    end
    local mode = HEALTH_MODES[state.mode]
    local health = R.getHealth() or {parts = {}, tips = {}}
    local history = R.getHealthHistory()
    local trend, ref = R.getHealthTrend(7)
    local weakest = nil
    for _, part in ipairs(health.parts) do
        if weakest == nil or part.score < weakest.score then
            weakest = part
        end
    end
    local maxPoints, sumPoints = 1, 0
    for _, tip in ipairs(health.tips) do
        maxPoints = math.max(maxPoints, tip.points)
        sumPoints = sumPoints + tip.points
    end
    local score = health.score
    local kpis = {
        {label = T("rep_kpiHealth"), value = score ~= nil and T("rep_scoreValue", score) or "-", sub = T("rep_kpiHealthSub", #health.parts),
         color = score ~= nil and scoreColor(score) or "faint", icon = "heart", progress = score ~= nil and score / 100 or 0},
        {label = T("rep_kpiTrend"), value = trend ~= nil and ((trend >= 0 and "+" or "-") .. F.formatNumber(math.abs(trend), 0)) or "-",
         sub = ref ~= nil and T("rep_kpiTrendSub", R.dayLabel(ref.day)) or T("rep_kpiTrendNone"),
         color = trend ~= nil and signedColor(trend) or "faint", icon = (trend or 0) >= 0 and "up" or "down"},
        {label = T("rep_kpiWeakest"), value = weakest ~= nil and T("rep_part_" .. weakest.id) or "-",
         sub = weakest ~= nil and T("rep_scoreValue", F.round(weakest.score, 0)) or T("ui_noData"),
         color = weakest ~= nil and scoreColor(weakest.score) or "faint", icon = weakest ~= nil and R.PART_ICON[weakest.id] or "info"},
        {label = T("rep_kpiTips"), value = tostring(#health.tips),
         sub = T("rep_kpiTipsSub", math.min(sumPoints, math.max(100 - (score or 0), 0))), color = #health.tips > 0 and "good" or "faint", icon = "star"},
        {label = T("rep_kpiRecorded"), value = tostring(#history), sub = T("rep_kpiRecordedSub"), color = "info", icon = "calendar"},
    }
    local tabAction = {text = T("rep_viewButton", T("rep_view_" .. mode)), run = function(c)
        c.state.mode = (c.state.mode or 1) % #HEALTH_MODES + 1
        return true
    end}
    local status = T("rep_healthStatus")
    if mode == "trend" then
        local low, high = nil, nil
        for _, point in ipairs(history) do
            low = low == nil and point.score or math.min(low, point.score)
            high = high == nil and point.score or math.max(high, point.score)
        end
        return {
            main = "chart",
            kpis = kpis,
            chart = healthTrend(health, history, ctx.now),
            columns = {{key = "chart", title = string.format("health:%d:%d", #history, score or -1)}},
            rows = {},
            summary = {
                title = T("rep_trendTitle"),
                sub = T("rep_kpiRecordedSub"),
                icon = "heart",
                lines = {
                    {label = T("rep_now"), value = score ~= nil and T("rep_scoreValue", score) or "-", color = scoreColor(score)},
                    {label = T("rep_lowest"), value = low ~= nil and T("rep_scoreValue", low) or "-", color = low ~= nil and scoreColor(low) or "faint"},
                    {label = T("rep_highest"), value = high ~= nil and T("rep_scoreValue", high) or "-", color = high ~= nil and scoreColor(high) or "faint"},
                    {label = T("rep_kpiRecorded"), value = tostring(#history)},
                },
                notes = T("rep_healthHow"),
                actions = {{text = T("rep_showParts"), run = function(_, c)
                    c.state.mode = 1
                    return true
                end}},
            },
            tabAction = tabAction,
            status = status,
        }
    end
    local rows = {}
    local byKey = {}
    for i, part in ipairs(health.parts) do
        local reason = part.main or part.reasons[1]
        local key = "p_" .. part.id
        byKey[key] = {part = part}
        table.insert(rows, {
            key = key,
            icon = R.PART_ICON[part.id],
            iconColor = scoreColor(part.score),
            cells = {
                kind = {text = T("rep_kindPart"), color = "info"},
                item = T("rep_part_" .. part.id),
                score = {value = part.score / 100, text = T("rep_scoreValue", F.round(part.score, 0)), color = scoreColor(part.score)},
                note = reason ~= nil and {text = reason.value ~= "" and (reason.label .. "  ·  " .. reason.value) or reason.label,
                                          color = reason.color or "dim"} or dash(),
            },
            sort = {kind = 1, item = i, score = part.score, note = i},
        })
    end
    for i, tip in ipairs(health.tips) do
        local key = "t" .. i
        byKey[key] = {tip = tip}
        table.insert(rows, {
            key = key,
            icon = tip.icon or "up",
            iconColor = "good",
            cells = {
                kind = {text = T("rep_kindTip"), color = "good"},
                item = tip.text,
                score = {value = F.clamp(tip.points / maxPoints, 0, 1), text = pointsText(tip.points), color = "good"},
                note = {text = linkTitle(tip.module, tip.tab), color = "dim"},
            },
            sort = {kind = 2, item = 100 + i, score = tip.points, note = 100 + i},
        })
    end
    return {
        kpis = kpis,
        columns = {
            {key = "kind", title = T("rep_colKind"), w = 100, kind = "badge"},
            {key = "item", title = T("rep_colItem")},
            {key = "score", title = T("rep_colScore"), w = 180, kind = "bar"},
            {key = "note", title = T("rep_colNote"), w = 290},
        },
        rows = rows,
        sort = {key = "item"},
        empty = T("rep_healthNone"),
        summary = {title = T("tab_reports_health"), icon = "heart", notes = T("rep_healthHow")},
        detail = function(row)
            local entry = byKey[row.key]
            if entry == nil then
                return nil
            elseif entry.part ~= nil then
                return partDetail(entry.part)
            end
            return tipDetail(entry.tip)
        end,
        tabAction = tabAction,
        status = status,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- fieldmap
---------------------------------------------------------------------------------------------------------------------

local METRICS = {"yield", "profit", "days"}

local function fieldKey(id)
    return "f" .. tostring(id)
end

local function legendSlots()
    local geo = FOLayout ~= nil and FOLayout.GEO or nil
    if geo ~= nil and geo.map ~= nil and geo.map.legend ~= nil then
        return geo.map.legend
    end
    return 18
end

-- the value of a field for a metric (nil = no data)
local function metricValue(metric, r, today)
    if r == nil then
        return nil
    end
    if metric == "yield" then
        return r.last ~= nil and r.last.season.ratio or nil
    elseif metric == "profit" then
        return r.last ~= nil and r.last.value ~= nil and r.last.value.profit or nil
    end
    return r.lastWork ~= nil and math.max(today - r.lastWork.day, 0) or nil
end

local function metricText(metric, value)
    if value == nil then
        return "-"
    elseif metric == "yield" then
        return F.formatPercent(value)
    elseif metric == "profit" then
        return T("ui_perHa", F.formatSignedMoney(value))
    end
    return daysAgoText(value)
end

-- buckets of a metric: {{test(value), color, text}} (the last one: no data)
local function metricBuckets(metric, values, now)
    if metric == "yield" then
        return {
            {test = function(v) return v < 0.7 end, color = "bad", text = T("rep_legBelow", F.formatPercent(0.7))},
            {test = function(v) return v < 0.9 end, color = "warn", text = T("rep_legRange", F.formatPercent(0.7), F.formatPercent(0.9))},
            {test = function(v) return v < 1.1 end, color = "good", text = T("rep_legRange", F.formatPercent(0.9), F.formatPercent(1.1))},
            {test = function() return true end, color = "info", text = T("rep_legAbove", F.formatPercent(1.1))},
        }, T("rep_legNoHarvest")
    elseif metric == "profit" then
        local best = 0
        for _, v in pairs(values) do
            best = math.max(best, v)
        end
        local list = {{test = function(v) return v < 0 end, color = "bad", text = T("rep_legLoss")}}
        if best > 0 then
            local t1, t2 = best / 3, best * 2 / 3
            local function money(v)
                return F.formatMoney(F.round(v, -1))
            end
            table.insert(list, {test = function(v) return v < t1 end, color = "warn", text = T("rep_legMoney", money(0), money(t1))})
            table.insert(list, {test = function(v) return v < t2 end, color = "good", text = T("rep_legMoney", money(t1), money(t2))})
            table.insert(list, {test = function() return true end, color = "info", text = T("rep_legMoneyAbove", money(t2))})
        else
            table.insert(list, {test = function() return true end, color = "warn", text = T("rep_legNoProfit")})
        end
        return list, T("rep_legNoHarvest")
    end
    local dpp = math.max(now.daysPerPeriod or 1, 1)
    return {
        {test = function(v) return v <= dpp end, color = "good", text = T("rep_legDaysUpTo", dpp)},
        {test = function(v) return v <= 3 * dpp end, color = "info", text = T("rep_legDaysRange", dpp + 1, 3 * dpp)},
        {test = function(v) return v <= 6 * dpp end, color = "warn", text = T("rep_legDaysRange", 3 * dpp + 1, 6 * dpp)},
        {test = function() return true end, color = "bad", text = T("rep_legDaysOver", 6 * dpp)},
    }, T("rep_legNoWork")
end

local function seasonTitle(s)
    return T("ui_yearShort", s.year) .. "  " .. tostring(s.title)
end

local function costLine(value)
    if value == nil then
        return {label = T("rep_costsHa"), value = "-", color = "faint"}
    end
    local label = value.source == "advisor" and T("rep_costsAdvisor") or T("rep_costsEstimate")
    return {label = label, value = T("ui_perHa", F.formatMoney(value.costs)), color = "bad"}
end

local function fieldCard(info, r, metric, today)
    if info == nil then
        return nil
    end
    local lines = {}
    local last = r ~= nil and r.last or nil
    if last ~= nil then
        local s, v = last.season, last.value
        table.insert(lines, {label = T("rep_lastHarvest"), value = seasonTitle(s), header = true})
        table.insert(lines, {label = T("rep_yieldPerHa"), value = s.perHa ~= nil and T("ui_perHa", F.formatVolumeShort(s.perHa)) or "-"})
        if s.ratio ~= nil then
            table.insert(lines, {label = T("rep_vsBase"), value = F.formatPercent(s.ratio), bar = F.clamp(s.ratio / 1.5, 0, 1),
                                 barColor = F.levelColor(F.clamp((s.ratio - 0.5) / 0.7, 0, 1))})
        end
        if v ~= nil then
            table.insert(lines, {label = T("rep_valueHa"), value = T("ui_perHa", F.formatMoney(v.revenue)), color = "good"})
            table.insert(lines, costLine(v))
            table.insert(lines, {label = T("rep_profitHa"), value = T("ui_perHa", F.formatSignedMoney(v.profit)), color = signedColor(v.profit)})
        end
        if r.avgProfit ~= nil then
            table.insert(lines, {label = T("rep_avgProfit", #r.seasons), value = T("ui_perHa", F.formatSignedMoney(r.avgProfit)),
                                 color = signedColor(r.avgProfit)})
        end
    else
        table.insert(lines, {label = T("rep_lastHarvest"), value = T("rep_noRecord"), color = "faint"})
    end
    local work = r ~= nil and r.lastWork or nil
    table.insert(lines, {label = T("rep_lastWork"), value = work ~= nil and tostring(work.text or "?") or T("rep_noRecord"),
                         color = work ~= nil and "text" or "faint"})
    if work ~= nil then
        table.insert(lines, {label = T("rep_lastWorkWhen"), value = daysAgoText(today - work.day) .. "  ·  " .. R.dayLabel(work.day),
                             color = "dim"})
    end
    local value = metricValue(metric, r, today)
    local source = last ~= nil and last.value ~= nil and last.value.source or "estimate"
    return {
        title = FOFields.displayName(info),
        sub = T("rep_fieldSub", F.formatArea(info.areaHa or 0, 1), info.crop ~= nil and info.crop.title or T("rep_noCrop")),
        icon = "field",
        badge = {text = metricText(metric, value), color = value ~= nil and "accent" or "faint"},
        lines = lines,
        notes = T(source == "advisor" and "rep_profitNoteAdvisor" or "rep_profitNoteEstimate"),
        actions = {
            moduleAction("fields", "analysis", info.id),
            goAction("reports", "ranking", fieldKey(info.id), T("tab_reports_ranking")),
            moduleAction("work", "list"),
        },
    }
end

local function buildFieldMap(ctx)
    local state = ctx.state
    state.metric = state.metric or 1
    if METRICS[state.metric] == nil then
        state.metric = 1
    end
    local metric = METRICS[state.metric]
    local today = ctx.now.monotonicDay or 0
    local results = R.getFieldResults()
    local own = FOFields.getOwn()
    local values = {}
    for _, info in ipairs(own) do
        values[info.id] = metricValue(metric, results[info.id], today)
    end
    local buckets, noData = metricBuckets(metric, values, ctx.now)
    local counts = {}
    local rows, shapes, byKey = {}, {}, {}
    local sum, n, best, worst = 0, 0, nil, nil
    for _, info in ipairs(own) do
        local value = values[info.id]
        local color, index = "faint", #buckets + 1
        if value ~= nil then
            for i, bucket in ipairs(buckets) do
                if bucket.test(value) then
                    color, index = bucket.color, i
                    break
                end
            end
            sum, n = sum + value, n + 1
            local better = metric == "days" and -value or value
            if best == nil or better > best.better then
                best = {info = info, value = value, better = better}
            end
            if worst == nil or better < worst.better then
                worst = {info = info, value = value, better = better}
            end
        end
        counts[index] = (counts[index] or 0) + 1
        local key = fieldKey(info.id)
        byKey[key] = info
        table.insert(rows, {
            key = key, fieldId = info.id, x = info.x, z = info.z, icon = "field", iconColor = color,
            cells = {field = FOFields.displayName(info), value = {text = metricText(metric, value), color = color}},
            sort = {field = info.number or 0, value = value or -1e12},
        })
        if FOMapLayers ~= nil and FOMapLayers.outlinesOf ~= nil then
            for _, points in ipairs(FOMapLayers.outlinesOf(info)) do
                if #points >= 3 then
                    table.insert(shapes, {key = key, base = color, points = points, color = color, closed = true, vertices = false})
                end
            end
        end
    end
    local legend = {}
    for i, bucket in ipairs(buckets) do
        table.insert(legend, {text = T("rep_legCount", bucket.text, counts[i] or 0), color = bucket.color, icon = "round", off = (counts[i] or 0) == 0})
    end
    table.insert(legend, {text = T("rep_legCount", noData, counts[#buckets + 1] or 0), color = "faint", icon = "round",
                          off = (counts[#buckets + 1] or 0) == 0})
    while #legend > legendSlots() do
        table.remove(legend)
    end
    local function highlight(key)
        for _, shape in ipairs(shapes) do
            shape.color = shape.key == key and "accent" or shape.base
        end
    end
    local average = n > 0 and sum / n or nil
    return {
        main = "map",
        kpis = {
            {label = T("rep_kpiMetric"), value = T("rep_metric_" .. metric), sub = T("rep_kpiMetricSub"), color = "accent", icon = "map"},
            {label = T("rep_kpiAverage"), value = (metric == "days" and average ~= nil) and T("rep_daysValue", F.formatNumber(average, 1))
                or metricText(metric, average), sub = T("rep_kpiAverageSub", n), color = "info", icon = "sort"},
            {label = T("rep_kpiBestField"), value = best ~= nil and FOFields.displayName(best.info) or "-",
             sub = best ~= nil and metricText(metric, best.value) or T("ui_noData"), color = "good", icon = "up"},
            {label = T("rep_kpiWorstField"), value = worst ~= nil and FOFields.displayName(worst.info) or "-",
             sub = worst ~= nil and metricText(metric, worst.value) or T("ui_noData"), color = worst ~= nil and "warn" or "faint", icon = "down"},
            {label = T("rep_kpiWithData"), value = T("rep_ofCount", n, #own), sub = T("rep_kpiWithDataSub"), color = "dim", icon = "field",
             progress = #own > 0 and n / #own or 0},
        },
        columns = {{key = "field", title = T("rep_colField")}, {key = "value", title = T("rep_metric_" .. metric), w = 180, align = "right"}},
        rows = rows,
        sort = {key = "field"},
        empty = T("rep_noFields"),
        map = {
            layer = "none",
            fields = "own",
            shapes = shapes,
            legend = legend,
            legendTitle = T("rep_metric_" .. metric),
            pick = function(x, z)
                local info = FOMap ~= nil and FOMap.fieldAt ~= nil and FOMap.fieldAt(x, z) or nil
                if info ~= nil and byKey[fieldKey(info.id)] ~= nil then
                    return fieldKey(info.id)
                end
                return nil
            end,
        },
        summary = {title = T("tab_reports_fieldmap"), icon = "map", notes = T("rep_fieldmapNote")},
        detail = function(row)
            highlight(row.key)
            local info = byKey[row.key]
            return fieldCard(info, info ~= nil and results[info.id] or nil, metric, today)
        end,
        tabAction = {text = T("rep_metricButton", T("rep_metric_" .. metric)), run = function(c)
            c.state.metric = (c.state.metric or 1) % #METRICS + 1
            return true
        end},
        status = T("rep_fieldmapStatus"),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- ranking
---------------------------------------------------------------------------------------------------------------------

local function rankingDetail(info, r)
    if info == nil then
        return nil
    end
    local lines = {}
    local bars = {}
    if r ~= nil and #r.seasons > 0 then
        for i, entry in ipairs(r.seasons) do
            if i <= 7 then
                local s, v = entry.season, entry.value
                local value = v ~= nil and T("ui_perHa", F.formatSignedMoney(v.profit)) or "-"
                if s.ratio ~= nil then
                    value = value .. "  ·  " .. F.formatPercent(s.ratio)
                end
                table.insert(lines, {label = seasonTitle(s), value = value, color = v ~= nil and signedColor(v.profit) or "faint"})
            end
        end
        for i = math.min(#r.seasons, 12), 1, -1 do
            local entry = r.seasons[i]
            local v = entry.value
            table.insert(bars, {value = v ~= nil and v.profit or 0, label = T("ui_yearShort", entry.season.year),
                                color = v ~= nil and signedColor(v.profit) or "faint"})
        end
        table.insert(lines, {label = T("rep_avgProfit", #r.seasons), value = r.avgProfit ~= nil and T("ui_perHa", F.formatSignedMoney(r.avgProfit)) or "-",
                             color = signedColor(r.avgProfit), header = true})
        if r.bestCrop ~= nil then
            table.insert(lines, {label = T("rep_bestCrop"), value = T("rep_cropProfit", tostring(r.bestCrop.title), F.formatSignedMoney(r.bestCrop.avg)),
                                 color = "good"})
        end
        if r.trend ~= nil then
            table.insert(lines, {label = T("rep_yieldTrend"), value = (r.trend >= 0 and "+" or "-") .. F.formatPercent(math.abs(r.trend)),
                                 color = signedColor(r.trend * 1000)})
        end
        local source = r.last ~= nil and r.last.value ~= nil and r.last.value.source or "estimate"
        table.insert(lines, {label = T("rep_costBasis"), value = T(source == "advisor" and "rep_costsFromAdvisor" or "rep_costsOwnEstimate"), color = "warn"})
    else
        table.insert(lines, {label = T("rep_lastHarvest"), value = T("rep_noRecord"), color = "faint"})
    end
    return {
        title = FOFields.displayName(info),
        sub = T("rep_fieldSub", F.formatArea(info.areaHa or 0, 1), info.crop ~= nil and info.crop.title or T("rep_noCrop")),
        icon = "field",
        badge = r ~= nil and r.avgProfit ~= nil and {text = T("ui_perHa", F.formatSignedMoney(r.avgProfit)), color = signedColor(r.avgProfit)}
            or {text = T("rep_noRecord"), color = "faint"},
        lines = lines,
        chart = #bars >= 2 and {title = T("rep_chartProfit"), bars = bars} or nil,
        notes = #bars < 2 and T("rep_profitNoteEstimate") or nil,
        actions = {
            goAction("reports", "fieldmap", fieldKey(info.id), T("ui_showOnMap")),
            moduleAction("fields", "analysis", info.id),
            moduleAction("plan", "plan", info.id),
        },
    }
end

local function buildRanking(ctx)
    local results = R.getFieldResults()
    local own = FOFields.getOwn()
    local list = {}
    local maxProfit, sum, n, seasons, fieldsWith = 1, 0, 0, 0, 0
    local source = "estimate"
    for _, info in ipairs(own) do
        local r = results[info.id]
        table.insert(list, {info = info, r = r})
        if r ~= nil and r.avgProfit ~= nil then
            maxProfit = math.max(maxProfit, math.abs(r.avgProfit))
            sum, n = sum + r.avgProfit, n + 1
            if r.last ~= nil and r.last.value ~= nil then
                source = r.last.value.source
            end
        end
        if r ~= nil and #r.seasons > 0 then
            seasons = seasons + #r.seasons
            fieldsWith = fieldsWith + 1
        end
    end
    F.sortBy(list, function(e) return e.r ~= nil and e.r.avgProfit or nil end, true)
    local rows, byKey = {}, {}
    local rank = 0
    for _, e in ipairs(list) do
        local info, r = e.info, e.r
        local has = r ~= nil and r.avgProfit ~= nil
        if has then
            rank = rank + 1
        end
        local key = fieldKey(info.id)
        byKey[key] = e
        local last = r ~= nil and r.last ~= nil and r.last.season or nil
        table.insert(rows, {
            key = key,
            icon = last ~= nil and last.crop ~= nil and last.crop.icon ~= nil and {file = last.crop.icon, cell = "field"} or "field",
            dim = not has,
            cells = {
                rank = has and tostring(rank) or dash(),
                field = FOFields.displayName(info),
                profit = has and {value = F.clamp(math.max(r.avgProfit, 0) / maxProfit, 0, 1), text = T("ui_perHa", F.formatSignedMoney(r.avgProfit)),
                                  color = signedColor(r.avgProfit)} or {value = 0, text = "-", color = "faint"},
                seasons = r ~= nil and tostring(#r.seasons) or "0",
                trend = r ~= nil and r.trend ~= nil and {text = (r.trend >= 0 and "+" or "-") .. F.formatPercent(math.abs(r.trend)),
                                                         color = signedColor(r.trend * 1000)} or dash(),
                last = last ~= nil and seasonTitle(last) or dash(),
                best = r ~= nil and r.bestCrop ~= nil and T("rep_cropProfit", tostring(r.bestCrop.title), F.formatSignedMoney(r.bestCrop.avg)) or dash(),
            },
            sort = {rank = has and rank or 9999, field = info.number or 0, profit = has and r.avgProfit or -1e12,
                    seasons = r ~= nil and #r.seasons or 0, trend = r ~= nil and r.trend or -99, last = last ~= nil and last.year or 0,
                    best = r ~= nil and r.bestCrop ~= nil and r.bestCrop.avg or -1e12},
        })
    end
    local first, lastRow = nil, nil
    for _, e in ipairs(list) do
        if e.r ~= nil and e.r.avgProfit ~= nil then
            first = first or e
            lastRow = e
        end
    end
    return {
        kpis = {
            {label = T("rep_kpiBestField"), value = first ~= nil and FOFields.displayName(first.info) or "-",
             sub = first ~= nil and T("ui_perHa", F.formatSignedMoney(first.r.avgProfit)) or T("ui_noData"), color = "good", icon = "up"},
            {label = T("rep_kpiWorstField"), value = lastRow ~= nil and FOFields.displayName(lastRow.info) or "-",
             sub = lastRow ~= nil and T("ui_perHa", F.formatSignedMoney(lastRow.r.avgProfit)) or T("ui_noData"),
             color = lastRow ~= nil and "warn" or "faint", icon = "down"},
            {label = T("rep_kpiFarmAvg"), value = n > 0 and T("ui_perHa", F.formatSignedMoney(sum / n)) or "-", sub = T("rep_kpiFarmAvgSub"),
             color = n > 0 and signedColor(sum / n) or "faint", icon = "coins"},
            {label = T("rep_kpiSeasons"), value = tostring(seasons), sub = T("rep_kpiSeasonsSub", fieldsWith, #own), color = "info", icon = "wheat",
             progress = #own > 0 and fieldsWith / #own or 0},
            {label = T("rep_kpiCosts"), value = T(source == "advisor" and "rep_costsFromAdvisor" or "rep_costsOwnEstimate"),
             sub = T("rep_kpiCostsSub"), color = "warn", icon = "info"},
        },
        columns = {
            {key = "rank", title = T("rep_colRank"), w = 50, align = "right"},
            {key = "field", title = T("rep_colField"), w = 120},
            {key = "profit", title = T("rep_colProfit"), w = 180, kind = "bar"},
            {key = "seasons", title = T("rep_colSeasons"), w = 75, align = "right"},
            {key = "trend", title = T("rep_colTrend"), w = 95, align = "right"},
            {key = "last", title = T("rep_colLast"), w = 135},
            {key = "best", title = T("rep_colBest")},
        },
        rows = rows,
        sort = {key = "rank"},
        empty = T("rep_noFields"),
        summary = {title = T("tab_reports_ranking"), icon = "star", notes = T("rep_profitNoteEstimate")},
        detail = function(row)
            local e = byKey[row.key]
            return e ~= nil and rankingDetail(e.info, e.r) or nil
        end,
        status = T("rep_rankingStatus"),
    }
end

FarmOps.registerModule({
    id = "reports",
    tabs = {
        {id = "briefing", build = buildBriefing},
        {id = "review", build = buildReview},
        {id = "health", build = buildHealth},
        {id = "fieldmap", build = buildFieldMap},
        {id = "ranking", build = buildRanking},
    },
})
