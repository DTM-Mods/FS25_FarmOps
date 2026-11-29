-- FOViewEconomy: the Economy module (8 tabs, the window's limit).
--   overview       balance chart per day (FOHistory.money, recorded on this PC), today's result, loan, net worth;
--                  Extra 2 switches the chart to the cash-flow forecast: the balance at the end of each of the next
--                  12 in-game months (FOEconomy.getForecast, an estimate) after the recorded months of the money log
--   income         every income category: the days the game keeps (today + 4), or (Extra 2) the money log's
--                  months or years
--   expenses       the same for the costs
--   history        month by month income, expenses and result from the money log: chart (two series) or table
--   profitability  income against costs per area (fields, animals, productions, contracts, machines, other,
--                  investments) from the money log: this month, this year or everything recorded
--   budget         a monthly limit per cost category, set by the farm's players (FOShared kind "budget"): spent
--                  this month against the limit, pace, alerts at 80 % and 100 % (FOEconomy alert source "economy")
--   loan           the game's loan (and the Enhanced Loan System's loans when that mod runs), interest paid per day;
--                  taking / repaying happens on the game's Finances page (opened from here; no verified event for it)
--   assets         what the farm owns: machines at sell price, farmland at price, buildings at sell value, stock at
--                  the best price; filter by group
-- Data: FOEconomy (scripts/data/FOEconomy.lua), FOMoneyLog, FOMarket, FOHistory.

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local GROUPS = {"all", "machines", "land", "buildings", "stock"}
local GROUP_ICON = {machines = "tractor", land = "field", buildings = "home", stock = "silo"}
local GROUP_COLOR = {machines = "info", land = "good", buildings = "violet", stock = "accent"}
local LINK = {machines = {"machines", "fleet"}, land = {"fields", "farmlands"}, stock = {"storage", "goods"}}

local function moneyCell(value, sign)
    if value == nil or math.abs(value) < 0.5 then
        return {text = "-", color = "faint"}
    end
    return {text = F.formatMoney(math.abs(value)), color = sign > 0 and "good" or "bad"}
end

local function signedColor(value)
    if value > 0.5 then
        return "good"
    elseif value < -0.5 then
        return "bad"
    end
    return "dim"
end

-- "284k €", "-1.2M €", "950 €": chart labels have little room
local function shortMoney(value, noUnit)
    value = tonumber(value) or 0
    local a = math.abs(value)
    local sign = value < -0.5 and "-" or ""
    local text
    if a >= 1000000 then
        text = F.formatNumber(a / 1000000, 1) .. "M"
    elseif a >= 10000 then
        text = F.formatNumber(a / 1000, 0) .. "k"
    elseif a >= 1000 then
        text = F.formatNumber(a / 1000, 1) .. "k"
    else
        text = F.formatNumber(a, 0)
    end
    if noUnit then
        return sign .. text
    end
    return sign .. text .. " " .. F.currency()
end

local function gameFinancesAction()
    return {text = T("eco_openGameFinances"), enabled = FOEconomy.canOpenGameFinances(),
            run = function(_, c) return FOEconomy.openGameFinances(c) end}
end

---------------------------------------------------------------------------------------------------------------------
-- overview
---------------------------------------------------------------------------------------------------------------------

-- Extra 2: the overview's chart, balance per day or the forecast
local OVERVIEW_CHARTS = {"balance", "forecast"}

local function overviewChartAction(current)
    return {text = T("eco_chartButton", T("eco_chart_" .. current)), run = function(c)
        c.state.chart = (c.state.chart or 1) % #OVERVIEW_CHARTS + 1
        return true
    end}
end

local function balanceBars(balance, today)
    local past = {}
    for _, entry in ipairs(FOHistory ~= nil and FOHistory.money or {}) do
        if entry.day ~= nil and entry.day < today then
            table.insert(past, entry)
        end
    end
    local bars = {}
    local first = math.max(1, #past - 22)
    local lastPeriod = nil
    for i = first, #past do
        local entry = past[i]
        local value = entry.balance or 0
        local label = ""
        if entry.period ~= lastPeriod then
            label = F.periodName(entry.period or 1, true)
            lastPeriod = entry.period
        end
        table.insert(bars, {value = value, label = label, color = value < 0 and "bad" or "info"})
    end
    table.insert(bars, {value = balance, label = T("eco_today"), color = balance < 0 and "bad" or "accent",
                        text = shortMoney(balance, true), current = true})
    return bars, #past
end

local function balanceOverview(ctx)
    local s = FOEconomy.getSummary()
    local loan = FOEconomy.getLoan()
    local bars, recorded = balanceBars(s.balance, ctx.now.monotonicDay)
    local changeSub
    if s.changeToday ~= nil then
        changeSub = T("eco_kpiChangeToday", F.formatSignedMoney(s.changeToday))
    else
        changeSub = T("eco_kpiResultToday", F.formatSignedMoney(s.profitToday))
    end
    local loanProgress = (loan.max ~= nil and loan.max > 0) and F.clamp(loan.loan / loan.max, 0, 1) or nil
    local first = FOHistory ~= nil and FOHistory.money ~= nil and FOHistory.money[1] or nil
    local lines = {
        {label = T("eco_today"), value = "", header = true},
        {label = T("eco_income"), value = F.formatMoney(s.incomeToday), color = "good"},
        {label = T("eco_expenses"), value = F.formatMoney(math.abs(s.expensesToday)), color = "bad"},
        {label = T("eco_result"), value = F.formatSignedMoney(s.profitToday), color = signedColor(s.profitToday)},
        {label = T("eco_assetsHeader"), value = "", header = true},
        {label = T("eco_group_machines"), value = F.formatMoney(s.machines)},
        {label = T("eco_group_land"), value = F.formatMoney(s.land)},
        {label = T("eco_group_buildings"), value = F.formatMoney(s.buildings)},
        {label = T("eco_group_stock"), value = FOMarket ~= nil and FOMarket.hasStockReader() and F.formatMoney(s.stock) or "-"},
        {label = T("eco_loan"), value = F.formatMoney(s.loan), color = s.loan > 0 and "warn" or "good"},
        {label = T("eco_netWorth"), value = F.formatMoney(s.netWorth), color = "accent"},
    }
    if first ~= nil and recorded > 0 then
        local since = s.balance - (first.balance or 0)
        table.insert(lines, {label = T("eco_sinceRecorded", recorded), value = F.formatSignedMoney(since), color = signedColor(since)})
    end
    return {
        main = "chart",
        kpis = {
            {label = T("eco_kpiBalance"), value = F.formatMoney(s.balance), sub = changeSub,
             color = s.balance < 0 and "bad" or "accent", icon = "coins"},
            {label = T("eco_kpiIncomeToday"), value = F.formatMoney(s.incomeToday),
             sub = s.incomeYesterday ~= nil and T("eco_kpiYesterday", F.formatMoney(s.incomeYesterday)) or T("eco_kpiNoPast"),
             color = "good", icon = "up"},
            {label = T("eco_kpiExpensesToday"), value = F.formatMoney(math.abs(s.expensesToday)),
             sub = s.expensesYesterday ~= nil and T("eco_kpiYesterday", F.formatMoney(math.abs(s.expensesYesterday))) or T("eco_kpiNoPast"),
             color = "bad", icon = "down"},
            {label = T("eco_kpiLoan"), value = F.formatMoney(s.loan),
             sub = loan.available ~= nil and T("eco_kpiAvailable", F.formatMoney(loan.available)) or T("eco_kpiLoanSub"),
             color = s.loan > 0 and "warn" or "good", icon = "lock", progress = loanProgress},
            {label = T("eco_kpiNetWorth"), value = F.formatMoney(s.netWorth, true), sub = T("eco_kpiAssets", F.formatMoney(s.assets, true)),
             color = "info", icon = "star"},
        },
        chart = {
            title = T("eco_chartTitle"),
            legend = recorded > 0 and T("eco_chartLegend") or T("eco_chartEmpty"),
            bars = bars,
            format = function(v) return shortMoney(v) end,
        },
        -- hidden in chart view; its title changes with the chart so the window redraws it (FOScreen skips
        -- redrawing a view whose rows and columns did not change)
        columns = {{key = "chart", title = string.format("balance:%d:%d:%d", #bars, math.floor(s.balance), math.floor(s.netWorth))}},
        rows = {},
        summary = {
            title = T("eco_summaryTitle"),
            sub = F.formatNow(ctx.now),
            icon = "coins",
            lines = lines,
            actions = {
                {text = T("tab_economy_income"), run = function(_, c) c.open("economy", "income") end},
                {text = T("tab_economy_assets"), run = function(_, c) c.open("economy", "assets") end},
                gameFinancesAction(),
            },
        },
        tabAction = overviewChartAction("balance"),
    }
end

-- the cash-flow forecast: the recorded months of the money log (balance worked back from today's), then 12 months
local function forecastOverview(ctx)
    local fc = FOEconomy.getForecast()
    local now = ctx.now
    local current = FOMoneyLog.monthKey(now.year, now.period)
    local thisMonth = FOMoneyLog.getMonthByKey(nil, current)
    -- the balance at the end of each recorded month, worked back from today's balance
    local past = {}
    local endBalance = fc.start - thisMonth.net
    local months = FOMoneyLog.getMonths()
    for i = #months, 1, -1 do
        local m = months[i]
        if m.key < current and #past < 12 then
            table.insert(past, 1, {month = m, balance = endBalance})
            endBalance = endBalance - m.net
        end
    end
    local bars = {}
    for _, p in ipairs(past) do
        table.insert(bars, {value = p.balance, value2 = p.month.net, label = F.periodName(p.month.period, true),
                            color = p.balance < 0 and "bad" or "info", color2 = p.month.net >= 0 and "good" or "bad"})
    end
    for i, m in ipairs(fc.months) do
        local isLow = fc.lowest.index == i
        table.insert(bars, {value = m.balance, value2 = m.net, label = F.periodName(m.period, true),
                            color = m.balance < 0 and "bad" or (isLow and "warn" or "accent"), color2 = m.net >= 0 and "good" or "bad",
                            text = (i == 1 or i == #fc.months or isLow) and shortMoney(m.balance, true) or nil, current = i == 1})
    end
    local monthly = fc.monthly
    local lowMonth = fc.lowest.index ~= nil and fc.months[fc.lowest.index] or nil
    local harvestFields = {}
    for _, h in ipairs(fc.harvests) do
        harvestFields[h.fieldId or h.field] = true
    end
    local function line(label, value, color)
        return {label = label, value = F.formatSignedMoney(value), color = color or (value >= 0 and "good" or "bad")}
    end
    local lines = {
        {label = T("eco_fcPerMonth"), value = "", header = true},
        line(T("eco_fcMachines"), monthly.machines),
        line(T("eco_fcBuildings"), monthly.buildings),
        line(T("eco_fcProduction"), monthly.production),
        line(T("eco_fcInterest"), monthly.interest),
        line(T("eco_fcOther"), monthly.other),
        line(T("eco_fcAnimals"), monthly.animals),
        line(T("eco_fcProductions"), monthly.productions),
        {label = T("eco_fcNext12"), value = "", header = true},
        line(T("eco_fcHarvests", F.count(harvestFields)), fc.totals.harvest),
        line(T("eco_fcResult"), fc.finish - fc.start),
        {label = T("eco_fcFinish"), value = F.formatMoney(fc.finish), color = fc.finish < 0 and "bad" or "accent"},
    }
    local notes = T("eco_fcNote")
    if not fc.hasLog then
        notes = notes .. " " .. T("eco_fcNoLog")
    end
    local chartLegend = #past > 0 and T("eco_fcLegendPast") or T("eco_fcLegend")
    return {
        main = "chart",
        kpis = {
            {label = T("eco_kpiFcFinish"), value = F.formatMoney(fc.finish, true), sub = T("eco_kpiFcFinishSub", F.formatSignedMoney(fc.finish - fc.start)),
             color = fc.finish < 0 and "bad" or "accent", icon = "calendar"},
            {label = T("eco_kpiFcLowest"), value = F.formatMoney(fc.lowest.balance, true),
             sub = lowMonth ~= nil and T("eco_kpiFcLowestSub", F.periodName(lowMonth.period)) or T("eco_kpiFcNoDip"),
             color = fc.lowest.balance < 0 and "bad" or (lowMonth ~= nil and "warn" or "good"), icon = "down"},
            {label = T("eco_kpiFcHarvest"), value = F.formatMoney(fc.totals.harvest, true), sub = T("eco_kpiFcHarvestSub", #fc.harvests),
             color = "good", icon = "wheat"},
            {label = T("eco_kpiFcCosts"), value = F.formatMoney(math.abs(monthly.costs), true), sub = T("eco_kpiFcCostsSub"),
             color = "bad", icon = "wrench"},
            {label = T("eco_kpiFcIncome"), value = F.formatMoney(monthly.income, true),
             sub = fc.hasLog and T("eco_kpiFcIncomeSub", monthly.logMonths) or T("eco_kpiFcNoLog"), color = "info", icon = "animal"},
        },
        chart = {
            title = T("eco_fcTitle"),
            legend = chartLegend,
            bars = bars,
            format = function(v) return shortMoney(v) end,
        },
        columns = {{key = "chart", title = string.format("forecast:%d:%d:%d", #bars, math.floor(fc.start), math.floor(fc.finish))}},
        rows = {},
        summary = {
            title = T("eco_fcSummary"),
            sub = T("eco_fcSummarySub"),
            icon = "calendar",
            badge = {text = T("eco_estimate"), color = "warn"},
            lines = lines,
            notes = notes,
            actions = {
                {text = T("eco_openPlan"), run = function(_, c) c.open("plan", "forecast") end},
                {text = T("tab_economy_history"), run = function(_, c) c.open("economy", "history") end},
                {text = T("tab_economy_profitability"), run = function(_, c) c.open("economy", "profitability") end},
            },
        },
        tabAction = overviewChartAction("forecast"),
    }
end

local function buildOverview(ctx)
    local chart = OVERVIEW_CHARTS[ctx.state.chart or 1] or "balance"
    if chart == "forecast" then
        return forecastOverview(ctx)
    end
    return balanceOverview(ctx)
end

---------------------------------------------------------------------------------------------------------------------
-- income / expenses
---------------------------------------------------------------------------------------------------------------------

local function categoryDetail(entry, sign, days)
    if entry == nil then
        return nil
    end
    local lines = {}
    local bars = {}
    local allTotal = 0
    for _, other in ipairs(FOEconomy.getCategories(sign)) do
        allTotal = allTotal + other.total
    end
    for _, day in ipairs(days) do
        local value = entry.values[day.index] or 0
        local dayTotal = sign > 0 and day.income or day.expenses
        table.insert(lines, {label = FOEconomy.dayLabel(day.index), value = math.abs(value) >= 0.5 and F.formatMoney(math.abs(value)) or "-",
            color = math.abs(value) >= 0.5 and (sign > 0 and "good" or "bad") or "faint",
            bar = math.abs(dayTotal) > 0 and F.clamp(value / dayTotal, 0, 1) or 0, barColor = sign > 0 and "good" or "bad"})
    end
    for i = #days, 1, -1 do
        local day = days[i]
        table.insert(bars, {value = math.abs(entry.values[day.index] or 0), label = FOEconomy.dayLabel(day.index, true),
                            color = sign > 0 and "good" or "bad"})
    end
    table.insert(lines, {label = T("eco_totalDays", #days), value = F.formatMoney(math.abs(entry.total)), color = "accent"})
    table.insert(lines, {label = T("eco_perDay"), value = F.formatMoney(math.abs(entry.total) / math.max(#days, 1))})
    table.insert(lines, {label = sign > 0 and T("eco_shareIncome") or T("eco_shareExpenses"),
        value = F.formatPercent(allTotal ~= 0 and entry.total / allTotal or 0), bar = allTotal ~= 0 and F.clamp(entry.total / allTotal, 0, 1) or 0,
        barColor = "accent"})
    return {
        title = entry.title,
        sub = sign > 0 and T("eco_incomeSub") or T("eco_expenseSub"),
        icon = entry.icon,
        iconColor = sign > 0 and "good" or "bad",
        lines = lines,
        chart = {title = T("eco_chartDays"), bars = bars},
        actions = {gameFinancesAction()},
    }
end

-- Extra 2 of Income / Expenses: the game's days, or the money log's months / years
local FLOW_MODES = {"days", "months", "years"}
local FLOW_PERIODS = 5

local function flowModeAction(mode)
    return {text = T("eco_periodButton", T("eco_period_" .. mode)), run = function(c)
        c.state.mode = (c.state.mode or 1) % #FLOW_MODES + 1
        return true
    end}
end

-- the columns of the money log modes: {{key, title, long, record (a month of FOMoneyLog or months added up), current}}
local function logPeriods(ctx, mode)
    local now = ctx.now
    local current = FOMoneyLog.monthKey(now.year, now.period)
    local periods = {}
    if mode == "months" then
        for k = current - FLOW_PERIODS + 1, current do
            local m = FOMoneyLog.getMonthByKey(nil, k)
            local title = F.periodName(m.period, true)
            if m.period == 1 or k == current - FLOW_PERIODS + 1 then
                title = title .. " " .. T("ui_yearShort", m.year)
            end
            table.insert(periods, {key = "p" .. (current - k), title = title, long = FOMoneyLog.monthLabel(m, false), record = m,
                                   current = k == current})
        end
        return periods
    end
    local byYear, years = {}, {}
    for _, m in ipairs(FOMoneyLog.getMonths()) do
        if byYear[m.year] == nil then
            byYear[m.year] = {}
            table.insert(years, m.year)
        end
        table.insert(byYear[m.year], m)
    end
    if byYear[now.year] == nil then
        byYear[now.year] = {}
        table.insert(years, now.year)
    end
    table.sort(years)
    for i = math.max(1, #years - FLOW_PERIODS + 1), #years do
        local year = years[i]
        table.insert(periods, {key = "p" .. (now.year - year), title = T("ui_year", year), long = T("ui_year", year),
                               record = FOMoneyLog.addUp(byYear[year]), current = year == now.year})
    end
    return periods
end

-- the categories of the log periods: {{name, title, icon, values = {[periodKey] = money}, total}}
local function logCategories(periods, sign)
    local all = {}
    for _, period in ipairs(periods) do
        for stat, _ in pairs(period.record.stats) do
            all[stat] = true
        end
    end
    local list = {}
    for _, stat in ipairs(FOEconomy.orderStats(all)) do
        if all[stat] then
            local entry = {name = stat, title = FOEconomy.categoryTitle(stat), icon = FOEconomy.STAT_ICONS[stat] or "coins", values = {},
                           total = 0}
            for _, period in ipairs(periods) do
                local s = period.record.stats[stat]
                local value = s ~= nil and (sign > 0 and s.income or s.expenses) or 0
                if math.abs(value) < 0.5 then
                    value = 0
                end
                entry.values[period.key] = value
                entry.total = entry.total + value
            end
            if math.abs(entry.total) >= 0.5 then
                table.insert(list, entry)
            end
        end
    end
    return list
end

local function logCategoryDetail(entry, sign, periods, mode)
    local lines, bars = {}, {}
    local color = sign > 0 and "good" or "bad"
    local allTotal = 0
    for _, period in ipairs(periods) do
        allTotal = allTotal + math.abs(sign > 0 and period.record.income or period.record.expenses)
    end
    for _, period in ipairs(periods) do
        local value = entry.values[period.key] or 0
        local periodTotal = math.abs(sign > 0 and period.record.income or period.record.expenses)
        table.insert(lines, {label = period.long, value = math.abs(value) >= 0.5 and F.formatMoney(math.abs(value)) or "-",
            color = math.abs(value) >= 0.5 and color or "faint", bar = periodTotal > 0 and F.clamp(math.abs(value) / periodTotal, 0, 1) or 0,
            barColor = color})
        table.insert(bars, {value = math.abs(value), label = period.title, color = period.current and "accent" or color})
    end
    table.insert(lines, {label = T("eco_totalPeriods", #periods), value = F.formatMoney(math.abs(entry.total)), color = "accent"})
    table.insert(lines, {label = mode == "months" and T("eco_perMonth") or T("eco_perYear"),
                         value = F.formatMoney(math.abs(entry.total) / math.max(#periods, 1))})
    table.insert(lines, {label = sign > 0 and T("eco_shareIncome") or T("eco_shareExpenses"),
        value = F.formatPercent(allTotal > 0 and math.abs(entry.total) / allTotal or 0),
        bar = allTotal > 0 and F.clamp(math.abs(entry.total) / allTotal, 0, 1) or 0, barColor = "accent"})
    local recent = FOMoneyLog.getRecent(nil, function(e) return e.s == entry.name and (e.a > 0) == (sign > 0) end, 4)
    if #recent > 0 then
        table.insert(lines, {label = T("eco_latestEntries"), value = "", header = true})
        for _, e in ipairs(recent) do
            local extra = FOMoneyLog.entryExtra(e)
            table.insert(lines, {label = FOMoneyLog.entryStampShort(e) .. (extra ~= nil and ("  ·  " .. extra) or ""),
                                 value = F.formatSignedMoney(e.a), color = e.a >= 0 and "good" or "bad"})
        end
    end
    return {
        title = entry.title,
        sub = sign > 0 and T("eco_incomeLogSub") or T("eco_expenseLogSub"),
        icon = entry.icon,
        iconColor = color,
        lines = lines,
        chart = {title = mode == "months" and T("eco_chartMonths") or T("eco_chartYears"), bars = bars},
        actions = {{text = T("tab_economy_history"), run = function(_, c) c.open("economy", "history") end}},
    }
end

local function buildFlowLog(ctx, sign, mode)
    local periods = logPeriods(ctx, mode)
    local categories = logCategories(periods, sign)
    local color = sign > 0 and "good" or "bad"
    local columns = {{key = "category", title = sign > 0 and T("eco_colSource") or T("eco_colCost")}}
    for _, period in ipairs(periods) do
        table.insert(columns, {key = period.key, title = period.title, w = period.current and 105 or 95, align = "right"})
    end
    table.insert(columns, {key = "total", title = T("ui_total"), w = 110, align = "right"})
    table.insert(columns, {key = "share", title = T("eco_colShare"), w = 110, kind = "bar"})
    local allTotal = 0
    for _, entry in ipairs(categories) do
        allTotal = allTotal + entry.total
    end
    local rows = {}
    local currentKey = periods[#periods] ~= nil and periods[#periods].key or nil
    local biggest
    for _, entry in ipairs(categories) do
        local cells = {category = entry.title, total = {text = F.formatMoney(math.abs(entry.total)), color = "text"}}
        local sort = {category = F.lower(entry.title), total = math.abs(entry.total)}
        for _, period in ipairs(periods) do
            local value = entry.values[period.key] or 0
            cells[period.key] = moneyCell(value, sign)
            sort[period.key] = math.abs(value)
        end
        local share = allTotal ~= 0 and entry.total / allTotal or 0
        cells.share = {value = F.clamp(share, 0, 1), text = F.formatPercent(share), color = color}
        sort.share = share
        table.insert(rows, {key = entry.name, icon = entry.icon, iconColor = color, cells = cells, sort = sort,
                            dim = currentKey ~= nil and math.abs(entry.values[currentKey] or 0) < 0.5})
        if biggest == nil or math.abs(entry.total) > math.abs(biggest.total) then
            biggest = entry
        end
    end
    local function amount(period)
        if period == nil then
            return 0
        end
        return math.abs(sign > 0 and period.record.income or period.record.expenses)
    end
    local latest, before = periods[#periods], periods[#periods - 1]
    local result = latest ~= nil and latest.record.net or 0
    local unit = mode == "months" and "Month" or "Year"
    return {
        kpis = {
            {label = sign > 0 and T("eco_kpiIncome" .. unit) or T("eco_kpiExpenses" .. unit), value = F.formatMoney(amount(latest)),
             sub = before ~= nil and T("eco_kpiBefore", before.long, F.formatMoney(amount(before))) or T("eco_kpiNoPast"),
             color = color, icon = sign > 0 and "up" or "down"},
            {label = T("eco_kpiTotalPeriods", #periods), value = F.formatMoney(math.abs(allTotal)),
             sub = T(mode == "months" and "eco_kpiPerMonth" or "eco_kpiPerYear", F.formatMoney(math.abs(allTotal) / math.max(#periods, 1))),
             icon = "calendar"},
            {label = sign > 0 and T("eco_kpiBiggestSource") or T("eco_kpiBiggestCost"),
             value = biggest ~= nil and F.formatMoney(math.abs(biggest.total)) or "-", sub = biggest ~= nil and biggest.title or T("ui_noData"),
             color = "accent", icon = biggest ~= nil and biggest.icon or "coins",
             progress = (biggest ~= nil and allTotal ~= 0) and F.clamp(biggest.total / allTotal, 0, 1) or nil},
            {label = T("eco_kpiResult" .. unit), value = F.formatSignedMoney(result), sub = T("eco_kpiResultSub"),
             color = signedColor(result), icon = "coins"},
        },
        columns = columns,
        rows = rows,
        sort = {key = "total", desc = true},
        empty = FOMoneyLog.hasData() and (sign > 0 and T("eco_noIncomeLog") or T("eco_noExpensesLog")) or T("eco_noLog"),
        detail = function(row)
            for _, entry in ipairs(categories) do
                if entry.name == row.key then
                    return logCategoryDetail(entry, sign, periods, mode)
                end
            end
            return nil
        end,
        tabAction = flowModeAction(mode),
    }
end

local function buildFlow(ctx, sign)
    local mode = FLOW_MODES[ctx.state.mode or 1] or "days"
    if mode ~= "days" then
        return buildFlowLog(ctx, sign, mode)
    end
    local days = FOEconomy.getDays()
    local categories = FOEconomy.getCategories(sign)
    local columns = {{key = "category", title = sign > 0 and T("eco_colSource") or T("eco_colCost")}}
    for _, day in ipairs(days) do
        table.insert(columns, {key = "d" .. day.index, title = FOEconomy.dayLabel(day.index), w = day.index == 0 and 105 or 95,
                               align = "right"})
    end
    table.insert(columns, {key = "total", title = T("eco_colTotal", #days), w = 110, align = "right"})
    table.insert(columns, {key = "share", title = T("eco_colShare"), w = 110, kind = "bar"})
    local allTotal = 0
    for _, entry in ipairs(categories) do
        allTotal = allTotal + entry.total
    end
    local rows = {}
    local biggest = nil
    for _, entry in ipairs(categories) do
        local cells = {category = entry.title, total = {text = F.formatMoney(math.abs(entry.total)), color = "text"}}
        local sort = {category = F.lower(entry.title), total = math.abs(entry.total)}
        for _, day in ipairs(days) do
            local value = entry.values[day.index] or 0
            cells["d" .. day.index] = moneyCell(value, sign)
            sort["d" .. day.index] = math.abs(value)
        end
        local share = allTotal ~= 0 and entry.total / allTotal or 0
        cells.share = {value = F.clamp(share, 0, 1), text = F.formatPercent(share), color = sign > 0 and "good" or "bad"}
        sort.share = share
        table.insert(rows, {key = entry.name, icon = entry.icon, iconColor = sign > 0 and "good" or "bad", cells = cells, sort = sort,
                            dim = math.abs(entry.values[0] or 0) < 0.5})
        if biggest == nil or math.abs(entry.total) > math.abs(biggest.total) then
            biggest = entry
        end
    end
    local today = days[1]
    local yesterday = days[2]
    local function amount(day)
        if day == nil then
            return 0
        end
        return math.abs(sign > 0 and day.income or day.expenses)
    end
    local result = today ~= nil and today.net or 0
    local kpis = {
        {label = sign > 0 and T("eco_kpiIncomeToday") or T("eco_kpiExpensesToday"), value = F.formatMoney(amount(today)),
         sub = yesterday ~= nil and T("eco_kpiYesterday", F.formatMoney(amount(yesterday))) or T("eco_kpiNoPast"),
         color = sign > 0 and "good" or "bad", icon = sign > 0 and "up" or "down"},
        {label = T("eco_kpiTotalDays", #days), value = F.formatMoney(math.abs(allTotal)),
         sub = T("eco_kpiPerDay", F.formatMoney(math.abs(allTotal) / math.max(#days, 1))), icon = "calendar"},
        {label = sign > 0 and T("eco_kpiBiggestSource") or T("eco_kpiBiggestCost"),
         value = biggest ~= nil and F.formatMoney(math.abs(biggest.total)) or "-", sub = biggest ~= nil and biggest.title or T("ui_noData"),
         color = "accent", icon = biggest ~= nil and biggest.icon or "coins",
         progress = (biggest ~= nil and allTotal ~= 0) and F.clamp(biggest.total / allTotal, 0, 1) or nil},
        {label = T("eco_kpiResultTodayLabel"), value = F.formatSignedMoney(result), sub = T("eco_kpiResultSub"),
         color = signedColor(result), icon = "coins"},
    }
    return {
        kpis = kpis,
        columns = columns,
        rows = rows,
        sort = {key = "total", desc = true},
        empty = #days == 0 and T("eco_noFinances") or (sign > 0 and T("eco_noIncome") or T("eco_noExpenses")),
        detail = function(row)
            for _, entry in ipairs(categories) do
                if entry.name == row.key then
                    return categoryDetail(entry, sign, days)
                end
            end
            return nil
        end,
        tabAction = flowModeAction("days"),
    }
end

local function buildIncome(ctx)
    return buildFlow(ctx, 1)
end

local function buildExpenses(ctx)
    return buildFlow(ctx, -1)
end

---------------------------------------------------------------------------------------------------------------------
-- loan
---------------------------------------------------------------------------------------------------------------------

local function interestTotal(loan)
    local total = 0
    for _, value in pairs(loan.interest) do
        total = total + value
    end
    return total
end

local function gameLoanDetail(loan, days)
    local lines = {
        {label = T("eco_loan"), value = F.formatMoney(loan.loan), color = loan.loan > 0 and "warn" or "good",
         bar = (loan.max ~= nil and loan.max > 0) and F.clamp(loan.loan / loan.max, 0, 1) or nil, barColor = "warn"},
        {label = T("eco_loanMax"), value = loan.max ~= nil and F.formatMoney(loan.max) or T("ui_unknown")},
        {label = T("eco_loanAvailable"), value = loan.available ~= nil and F.formatMoney(loan.available) or T("ui_unknown"), color = "good"},
        {label = T("eco_balance"), value = F.formatMoney(F.getBalance())},
        {label = T("eco_interestHeader"), value = "", header = true},
    }
    local bars = {}
    for _, day in ipairs(days) do
        local value = loan.interest[day.index] or 0
        table.insert(lines, {label = FOEconomy.dayLabel(day.index), value = math.abs(value) >= 0.5 and F.formatMoney(math.abs(value)) or "-",
                             color = math.abs(value) >= 0.5 and "bad" or "faint"})
    end
    for i = #days, 1, -1 do
        table.insert(bars, {value = math.abs(loan.interest[days[i].index] or 0), label = FOEconomy.dayLabel(days[i].index, true),
                            color = "bad"})
    end
    local total = interestTotal(loan)
    table.insert(lines, {label = T("eco_totalDays", #days), value = F.formatMoney(math.abs(total)), color = "accent"})
    return {
        title = T("eco_gameLoan"),
        sub = T("eco_gameLoanSub"),
        icon = "lock",
        lines = lines,
        chart = loan.loan > 0 and {title = T("eco_chartInterest"), bars = bars} or nil,
        notes = T("eco_loanNote"),
        actions = {gameFinancesAction()},
    }
end

local function elsDetail(entry)
    local lines = {
        {label = T("eco_elsAmount"), value = F.formatMoney(entry.amount)},
        {label = T("eco_elsRest"), value = F.formatMoney(entry.rest), color = entry.paidOff and "good" or "warn",
         bar = entry.amount > 0 and F.clamp(1 - entry.rest / entry.amount, 0, 1) or 0, barColor = "good"},
        {label = T("eco_elsInterest"), value = entry.interest ~= nil and string.format("%.2f %%", entry.interest) or "-"},
        {label = T("eco_elsMonths"), value = entry.months ~= nil and tostring(entry.months) or "-"},
        {label = T("eco_elsState"), value = entry.paidOff and T("eco_elsPaidOff") or T("eco_elsRunning"),
         color = entry.paidOff and "good" or "info"},
    }
    if entry.interest ~= nil and not entry.paidOff then
        table.insert(lines, {label = T("eco_elsYearInterest"), value = F.formatMoney(entry.rest * entry.interest / 100), color = "bad"})
    end
    return {title = T("eco_elsLoan"), sub = T("eco_elsSub"), icon = "lock", lines = lines, notes = T("eco_elsNote")}
end

local function buildLoan(ctx)
    local loan = FOEconomy.getLoan()
    local days = FOEconomy.getDays()
    local rows = {}
    local interest = interestTotal(loan)
    table.insert(rows, {
        key = "game",
        icon = "lock",
        cells = {
            loan = T("eco_gameLoan"),
            amount = {text = F.formatMoney(loan.loan), color = loan.loan > 0 and "warn" or "good"},
            used = (loan.max ~= nil and loan.max > 0)
                and {value = F.clamp(loan.loan / loan.max, 0, 1), text = F.formatPercent(loan.loan / loan.max), color = "warn"}
                or {value = 0, text = "-"},
            rate = "-",
            interest = {text = math.abs(interest) >= 0.5 and F.formatMoney(math.abs(interest)) or "-", color = "bad"},
            left = loan.available ~= nil and T("eco_loanLeft", F.formatMoney(loan.available)) or "-",
        },
        sort = {loan = "0", amount = loan.loan, interest = math.abs(interest)},
    })
    for i, entry in ipairs(loan.els) do
        table.insert(rows, {
            key = entry.key,
            icon = "lock",
            dim = entry.paidOff,
            cells = {
                loan = T("eco_elsLoanN", i),
                amount = {text = F.formatMoney(entry.rest), color = entry.paidOff and "good" or "warn"},
                used = {value = entry.amount > 0 and F.clamp(entry.rest / entry.amount, 0, 1) or 0,
                        text = entry.amount > 0 and F.formatPercent(entry.rest / entry.amount) or "-", color = "warn"},
                rate = entry.interest ~= nil and string.format("%.2f %%", entry.interest) or "-",
                interest = "-",
                left = entry.paidOff and T("eco_elsPaidOff") or (entry.months ~= nil and T("eco_monthsLeft", entry.months) or "-"),
            },
            sort = {loan = "1" .. tostring(i), amount = entry.rest},
        })
    end
    local today = math.abs(loan.interest[0] or 0)
    local assets = FOEconomy.getAssets()
    local worth = F.getBalance() + assets.total
    return {
        kpis = {
            {label = T("eco_kpiLoan"), value = F.formatMoney(loan.total), sub = #loan.els > 0 and T("eco_kpiElsLoans", #loan.els) or T("eco_kpiLoanSub"),
             color = loan.total > 0 and "warn" or "good", icon = "lock",
             progress = (loan.max ~= nil and loan.max > 0) and F.clamp(loan.loan / loan.max, 0, 1) or nil},
            {label = T("eco_kpiCredit"), value = loan.available ~= nil and F.formatMoney(loan.available) or "-",
             sub = loan.elsActive and T("eco_kpiCreditEls") or (loan.max ~= nil and T("eco_kpiCreditSub", F.formatMoney(loan.max))
                 or T("ui_unknown")), color = "good", icon = "coins"},
            {label = T("eco_kpiInterestToday"), value = F.formatMoney(today), sub = T("eco_kpiInterestTodaySub"),
             color = today > 0 and "bad" or "faint", icon = "down"},
            {label = T("eco_kpiInterestDays", #days), value = F.formatMoney(math.abs(interest)),
             sub = T("eco_kpiPerDay", F.formatMoney(math.abs(interest) / math.max(#days, 1))), color = "bad", icon = "calendar"},
            {label = T("eco_kpiDebtShare"), value = worth > 0 and F.formatPercent(loan.total / worth) or "-",
             sub = T("eco_kpiDebtShareSub"), color = (worth > 0 and loan.total / worth > 0.5) and "warn" or "info", icon = "info",
             progress = worth > 0 and F.clamp(loan.total / worth, 0, 1) or nil},
        },
        columns = {
            {key = "loan", title = T("eco_colLoan")},
            {key = "amount", title = T("eco_colAmount"), w = 140, align = "right"},
            {key = "used", title = T("eco_colUsed"), w = 150, kind = "bar"},
            {key = "rate", title = T("eco_colRate"), w = 100, align = "right"},
            {key = "interest", title = T("eco_colInterest", #days), w = 140, align = "right"},
            {key = "left", title = T("eco_colLeft"), w = 170, align = "right"},
        },
        rows = rows,
        sort = {key = "loan"},
        detail = function(row)
            if row.key == "game" then
                return gameLoanDetail(loan, days)
            end
            for _, entry in ipairs(loan.els) do
                if entry.key == row.key then
                    return elsDetail(entry)
                end
            end
            return nil
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- assets
---------------------------------------------------------------------------------------------------------------------

local function assetDetail(item, assets)
    if item == nil then
        return nil
    end
    local lines = {
        {label = T("eco_colGroup"), value = T("eco_group_" .. item.group), color = GROUP_COLOR[item.group]},
        {label = T("eco_value"), value = F.formatMoney(item.value), color = "accent"},
        {label = T("eco_shareAssets"), value = F.formatPercent(assets.total > 0 and item.value / assets.total or 0),
         bar = assets.total > 0 and F.clamp(item.value / assets.total, 0, 1) or 0, barColor = GROUP_COLOR[item.group]},
    }
    if item.price ~= nil and item.price > 0 then
        table.insert(lines, {label = T("eco_bought"), value = F.formatMoney(item.price)})
        table.insert(lines, {label = T("eco_valueKept"), value = F.formatPercent(item.value / item.price),
                             bar = F.clamp(item.value / item.price, 0, 1), barColor = "info"})
    end
    if item.age ~= nil then
        table.insert(lines, {label = T("eco_age"), value = T("eco_ageMonths", math.floor(item.age))})
    end
    if item.upkeep ~= nil and item.upkeep > 0 then
        table.insert(lines, {label = T("eco_upkeep"), value = F.formatMoney(item.upkeep), color = "bad"})
    end
    if item.area ~= nil and item.area > 0 then
        table.insert(lines, {label = T("eco_area"), value = F.formatArea(item.area, 2)})
        table.insert(lines, {label = T("eco_pricePerHa"), value = T("ui_perHa", F.formatMoney(item.value / item.area))})
    end
    if item.liters ~= nil then
        table.insert(lines, {label = T("eco_amount"), value = F.formatVolume(item.liters)})
        table.insert(lines, {label = T("eco_bestPrice"), value = F.formatPrice(item.pricePerLiter)})
        local best = FOMarket.getBestStation(item.fillTypeIndex)
        if best ~= nil then
            table.insert(lines, {label = T("eco_sellAt"), value = best.name, color = "info"})
        end
    end
    local actions = {}
    local link = LINK[item.group]
    if item.group == "stock" then
        table.insert(actions, {text = T("eco_whereToSell"), run = function(_, c) c.open("market", "deals", item.fillTypeIndex) end})
    end
    if link ~= nil then
        table.insert(actions, {text = T("module_" .. link[1]), run = function(_, c) c.open(link[1], link[2]) end})
    end
    return {
        title = item.name,
        sub = T("eco_group_" .. item.group),
        image = item.image,
        icon = GROUP_ICON[item.group] or "coins",
        badge = {text = F.formatMoney(item.value, true), color = GROUP_COLOR[item.group]},
        lines = lines,
        notes = T("eco_assetNote_" .. item.group),
        actions = actions,
    }
end

local function buildAssets(ctx)
    local assets = FOEconomy.getAssets()
    local state = ctx.state
    state.group = state.group or 1
    local group = GROUPS[state.group] or "all"
    local rows = {}
    for _, item in ipairs(assets.items) do
        if group == "all" or item.group == group then
            local icon = item.icon or GROUP_ICON[item.group]
            if item.group == "stock" and item.image ~= nil then
                icon = {file = item.image, cell = "silo"}
            end
            local share = assets.total > 0 and item.value / assets.total or 0
            table.insert(rows, {
                key = item.key,
                icon = icon,
                iconColor = GROUP_COLOR[item.group],
                cells = {
                    name = item.name,
                    group = {text = T("eco_group_" .. item.group), color = GROUP_COLOR[item.group]},
                    value = F.formatMoney(item.value),
                    share = {value = F.clamp(share * 4, 0, 1), text = F.formatPercent(share, 1), color = GROUP_COLOR[item.group]},
                    info = item.liters ~= nil and F.formatVolumeShort(item.liters)
                        or (item.area ~= nil and F.formatArea(item.area, 2))
                        or (item.price ~= nil and item.price > 0 and T("eco_ofBought", F.formatPercent(item.value / item.price)))
                        or "",
                },
                sort = {name = F.lower(item.name), group = item.group, value = item.value, share = share},
            })
        end
    end
    local loan = FOEconomy.getLoan()
    local balance = F.getBalance()
    local netWorth = balance + assets.total - loan.total
    local stockKnown = FOMarket ~= nil and FOMarket.hasStockReader()
    local function share(v)
        return assets.total > 0 and F.clamp(v / assets.total, 0, 1) or 0
    end
    return {
        kpis = {
            {label = T("eco_kpiNetWorth"), value = F.formatMoney(netWorth, true),
             sub = T("eco_kpiNetWorthSub", F.formatMoney(balance, true), F.formatMoney(loan.total, true)), color = "accent", icon = "star"},
            {label = T("eco_group_machines"), value = F.formatMoney(assets.machines, true), sub = T("eco_kpiCount", assets.counts.machines),
             color = "info", icon = "tractor", progress = share(assets.machines)},
            {label = T("eco_group_land"), value = F.formatMoney(assets.land, true), sub = T("eco_kpiCount", assets.counts.land),
             color = "good", icon = "field", progress = share(assets.land)},
            {label = T("eco_group_buildings"), value = F.formatMoney(assets.buildings, true), sub = T("eco_kpiCount", assets.counts.buildings),
             color = "violet", icon = "home", progress = share(assets.buildings)},
            {label = T("eco_group_stock"), value = stockKnown and F.formatMoney(assets.stock, true) or "-",
             sub = stockKnown and T("eco_kpiStockSub") or T("eco_kpiNoStock"), color = "accent", icon = "silo",
             progress = share(assets.stock)},
        },
        columns = {
            {key = "name", title = T("eco_colName")},
            {key = "group", title = T("eco_colGroup"), w = 150, kind = "badge"},
            {key = "info", title = T("eco_colInfo"), w = 150, align = "right"},
            {key = "value", title = T("eco_colValue"), w = 150, align = "right"},
            {key = "share", title = T("eco_colShareAssets"), w = 150, kind = "bar"},
        },
        rows = rows,
        sort = {key = "value", desc = true},
        empty = #assets.items == 0 and T("eco_noAssets") or T("eco_noAssetsGroup"),
        detail = function(row)
            for _, item in ipairs(assets.items) do
                if item.key == row.key then
                    return assetDetail(item, assets)
                end
            end
            return nil
        end,
        tabAction = {text = T("ui_filter", group == "all" and T("ui_all") or T("eco_group_" .. group)), run = function(c)
            c.state.group = (c.state.group or 1) % #GROUPS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history (money log, month by month)
---------------------------------------------------------------------------------------------------------------------

local HISTORY_MODES = {"chart", "table"}
local AREA_ICON = {fields = "wheat", animals = "animal", productions = "factory", contracts = "contract", machines = "tractor",
                   other = "dot", investments = "star"}
local AREA_COLOR = {fields = "good", animals = "rose", productions = "violet", contracts = "info", machines = "warn", other = "dim",
                    investments = "accent"}
local AREA_LINK = {fields = {"fields", "list"}, animals = {"animals", "barns"}, productions = {"production", "profit"},
                   contracts = {"contracts", "profit"}, machines = {"machines", "costs"}, investments = {"economy", "assets"}}

-- the details of one month: per area
local function monthDetail(m, current)
    local lines = {
        {label = T("eco_income"), value = F.formatMoney(m.income), color = "good"},
        {label = T("eco_expenses"), value = F.formatMoney(math.abs(m.expenses)), color = "bad"},
        {label = T("eco_result"), value = F.formatSignedMoney(m.net), color = signedColor(m.net)},
        {label = T("eco_perArea"), value = "", header = true},
    }
    local bars = {}
    local biggest = 0
    for _, area in ipairs(FOMoneyLog.AREAS) do
        local a = m.areas[area]
        biggest = math.max(biggest, math.abs(a.income + a.expenses))
    end
    for _, area in ipairs(FOMoneyLog.AREAS) do
        local a = m.areas[area]
        local net = a.income + a.expenses
        if math.abs(a.income) >= 0.5 or math.abs(a.expenses) >= 0.5 then
            table.insert(lines, {label = FOMoneyLog.areaTitle(area), value = F.formatSignedMoney(net), color = signedColor(net),
                                 bar = biggest > 0 and math.abs(net) / biggest or 0, barColor = net >= 0 and "good" or "bad"})
        end
        table.insert(bars, {value = net, label = T("eco_areaShort_" .. area), color = net >= 0 and "good" or "bad"})
    end
    local sub = FOMoneyLog.monthLabel(m, false)
    if current then
        sub = sub .. "  ·  " .. T("eco_monthSoFar")
    end
    return {
        title = T("eco_monthTitle", F.periodName(m.period), m.year),
        sub = sub,
        icon = "calendar",
        badge = m.partial and {text = T("eco_partial"), color = "warn"} or {text = F.formatSignedMoney(m.net), color = signedColor(m.net)},
        lines = lines,
        chart = {title = T("eco_chartAreas"), bars = bars},
        notes = m.partial and T("eco_partialNote") or nil,
        actions = {
            {text = T("tab_economy_profitability"), run = function(_, c) c.open("economy", "profitability") end},
            {text = T("tab_economy_income"), run = function(_, c) c.open("economy", "income") end},
        },
    }
end

local function buildHistory(ctx)
    local state = ctx.state
    state.mode = state.mode or 1
    local mode = HISTORY_MODES[state.mode] or "chart"
    local now = ctx.now
    local current = FOMoneyLog.monthKey(now.year, now.period)
    local months = FOMoneyLog.getMonths()
    local finished, best, worst = 0, nil, nil
    local sumNet, total = 0, 0
    for _, m in ipairs(months) do
        total = total + m.net
        if m.key < current then
            finished = finished + 1
            sumNet = sumNet + m.net
            if best == nil or m.net > best.net then
                best = m
            end
            if worst == nil or m.net < worst.net then
                worst = m
            end
        end
    end
    local thisMonth = FOMoneyLog.getMonthByKey(nil, current)
    local kpis = {
        {label = T("eco_kpiThisMonth"), value = F.formatSignedMoney(thisMonth.net),
         sub = T("eco_kpiInOut", F.formatMoney(thisMonth.income, true), F.formatMoney(math.abs(thisMonth.expenses), true)),
         color = signedColor(thisMonth.net), icon = "calendar", progress = FOEconomy.monthElapsed(now)},
        {label = T("eco_kpiAvgMonth"), value = finished > 0 and F.formatSignedMoney(sumNet / finished) or "-",
         sub = T("eco_kpiFinishedMonths", finished), color = finished > 0 and signedColor(sumNet) or "faint", icon = "sort"},
        {label = T("eco_kpiBestMonth"), value = best ~= nil and F.formatSignedMoney(best.net) or "-",
         sub = best ~= nil and FOMoneyLog.monthLabel(best, false) or T("ui_noData"), color = "good", icon = "up"},
        {label = T("eco_kpiWorstMonth"), value = worst ~= nil and F.formatSignedMoney(worst.net) or "-",
         sub = worst ~= nil and FOMoneyLog.monthLabel(worst, false) or T("ui_noData"), color = "bad", icon = "down"},
        {label = T("eco_kpiRecorded"), value = F.formatSignedMoney(total), sub = T("eco_kpiRecordedSub", #months),
         color = signedColor(total), icon = "coins"},
    }
    local tabAction = {text = T("eco_viewButton", T("eco_view_" .. mode)), run = function(c)
        c.state.mode = (c.state.mode or 1) % #HISTORY_MODES + 1
        return true
    end}
    if mode == "chart" then
        local bars = {}
        local first = math.max(1, #months - 23)
        local lastYear
        for i = first, #months do
            local m = months[i]
            local label = F.periodName(m.period, true)
            if m.year ~= lastYear and (m.period == 1 or i == first) then
                label = label .. " " .. T("ui_yearShort", m.year)
            end
            lastYear = m.year
            table.insert(bars, {value = m.income, value2 = m.expenses, label = label, color = "good", color2 = "bad",
                                text = m.key == current and ((m.net >= 0 and "+" or "") .. shortMoney(m.net, true)) or nil,
                                current = m.key == current})
        end
        return {
            main = "chart",
            kpis = kpis,
            chart = {
                title = T("eco_historyTitle"),
                legend = #months > 0 and T("eco_historyLegend") or T("eco_noLog"),
                bars = bars,
                format = function(v) return shortMoney(v) end,
            },
            columns = {{key = "chart", title = string.format("history:%d:%d:%d", #bars, math.floor(thisMonth.income), math.floor(thisMonth.expenses))}},
            rows = {},
            summary = monthDetail(thisMonth, true),
            tabAction = tabAction,
        }
    end
    local rows = {}
    for i = #months, 1, -1 do
        local m = months[i]
        local previous = months[i - 1]
        local margin = m.income > 0 and m.net / m.income or nil
        local change = previous ~= nil and m.net - previous.net or nil
        table.insert(rows, {
            key = "m" .. m.key,
            icon = m.key == current and "clock" or "calendar",
            iconColor = m.key == current and "accent" or nil,
            cells = {
                month = m.key == current and {text = FOMoneyLog.monthLabel(m, false) .. "  ·  " .. T("eco_monthSoFar"), color = "accent"}
                    or FOMoneyLog.monthLabel(m, false),
                income = {text = F.formatMoney(m.income), color = "good"},
                expenses = {text = F.formatMoney(math.abs(m.expenses)), color = "bad"},
                result = {text = F.formatSignedMoney(m.net), color = signedColor(m.net)},
                margin = margin ~= nil and {value = F.clamp(margin, 0, 1), text = F.formatPercent(margin), color = margin >= 0 and "good" or "bad"}
                    or {value = 0, text = "-"},
                change = change ~= nil and {text = F.formatSignedMoney(change), color = signedColor(change)} or {text = "-", color = "faint"},
            },
            sort = {month = m.key, income = m.income, expenses = math.abs(m.expenses), result = m.net, margin = margin or -99,
                    change = change or 0},
            month = m,
        })
    end
    return {
        kpis = kpis,
        columns = {
            {key = "month", title = T("eco_colMonth")},
            {key = "income", title = T("eco_income"), w = 130, align = "right"},
            {key = "expenses", title = T("eco_expenses"), w = 130, align = "right"},
            {key = "result", title = T("eco_result"), w = 130, align = "right"},
            {key = "margin", title = T("eco_colMargin"), w = 150, kind = "bar"},
            {key = "change", title = T("eco_colChange"), w = 130, align = "right"},
        },
        rows = rows,
        sort = {key = "month", desc = true},
        empty = T("eco_noLog"),
        detail = function(row)
            if row.month ~= nil then
                return monthDetail(row.month, row.month.key == current)
            end
            return nil
        end,
        tabAction = tabAction,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- profitability (money log, per area of the farm)
---------------------------------------------------------------------------------------------------------------------

local PROFIT_SCOPES = {"month", "year", "all"}

local function areaDetail(area, profit, scope)
    local lines = {
        {label = T("eco_income"), value = F.formatMoney(area.income), color = "good"},
        {label = T("eco_expenses"), value = F.formatMoney(math.abs(area.expenses)), color = "bad"},
        {label = T("eco_result"), value = F.formatSignedMoney(area.net), color = signedColor(area.net)},
    }
    if area.income > 0 then
        table.insert(lines, {label = T("eco_colMargin"), value = F.formatPercent(area.net / area.income),
                             bar = F.clamp(area.net / area.income, 0, 1), barColor = area.net >= 0 and "good" or "bad"})
    end
    local crops = {}
    for _, crop in ipairs(profit.crops) do
        if crop.area == area.id then
            table.insert(crops, crop)
        end
    end
    if #crops > 0 then
        table.insert(lines, {label = T("eco_salesPerGood"), value = "", header = true})
        for i = 1, math.min(4, #crops) do
            local crop = crops[i]
            table.insert(lines, {label = crop.title, value = F.formatMoney(crop.amount), color = "good",
                                 bar = area.income > 0 and F.clamp(crop.amount / area.income, 0, 1) or 0, barColor = "good"})
        end
    end
    if #area.stats > 0 then
        table.insert(lines, {label = T("eco_perCategory"), value = "", header = true})
        for _, st in ipairs(area.stats) do
            if #lines >= 13 then
                break
            end
            local net = st.income + st.expenses
            table.insert(lines, {label = st.title, value = F.formatSignedMoney(net), color = signedColor(net)})
        end
    end
    -- the area's result in the recorded months (the last 12)
    local bars = {}
    local months = FOMoneyLog.getMonths()
    for i = math.max(1, #months - 11), #months do
        local m = months[i]
        local a = m.areas[area.id]
        local net = a.income + a.expenses
        table.insert(bars, {value = net, label = F.periodName(m.period, true), color = net >= 0 and "good" or "bad"})
    end
    local actions = {}
    local link = AREA_LINK[area.id]
    if link ~= nil then
        table.insert(actions, {text = T("module_" .. link[1]), run = function(_, c) c.open(link[1], link[2]) end})
    end
    table.insert(actions, {text = T("tab_economy_history"), run = function(_, c) c.open("economy", "history") end})
    return {
        title = area.title,
        sub = T("eco_scope_" .. scope),
        icon = AREA_ICON[area.id] or "coins",
        iconColor = AREA_COLOR[area.id],
        badge = {text = F.formatSignedMoney(area.net), color = signedColor(area.net)},
        lines = lines,
        chart = #bars > 1 and {title = T("eco_chartAreaMonths"), bars = bars} or nil,
        notes = #bars <= 1 and T("eco_areaNote_" .. area.id) or nil,
        actions = actions,
    }
end

local function buildProfitability(ctx)
    local state = ctx.state
    state.scope = state.scope or 1
    local scope = PROFIT_SCOPES[state.scope] or "month"
    local profit = FOEconomy.getProfitability(scope)
    local rows = {}
    local costs = 0
    for _, area in ipairs(profit.areas) do
        costs = costs + math.abs(area.expenses)
    end
    local best, worst
    for _, area in ipairs(profit.areas) do
        local active = math.abs(area.income) >= 0.5 or math.abs(area.expenses) >= 0.5
        if active and area.id ~= "investments" then
            if best == nil or area.net > best.net then
                best = area
            end
            if worst == nil or area.net < worst.net then
                worst = area
            end
        end
        local margin = area.income > 0 and area.net / area.income or nil
        local costShare = costs > 0 and math.abs(area.expenses) / costs or 0
        table.insert(rows, {
            key = area.id,
            icon = AREA_ICON[area.id] or "coins",
            iconColor = AREA_COLOR[area.id],
            dim = not active,
            cells = {
                area = area.title,
                income = area.income >= 0.5 and {text = F.formatMoney(area.income), color = "good"} or {text = "-", color = "faint"},
                expenses = area.expenses <= -0.5 and {text = F.formatMoney(math.abs(area.expenses)), color = "bad"} or {text = "-", color = "faint"},
                result = active and {text = F.formatSignedMoney(area.net), color = signedColor(area.net)} or {text = "-", color = "faint"},
                margin = margin ~= nil and {value = F.clamp(margin, 0, 1), text = F.formatPercent(margin), color = margin >= 0 and "good" or "bad"}
                    or {value = 0, text = "-"},
                costs = {value = F.clamp(costShare, 0, 1), text = F.formatPercent(costShare), color = "bad"},
            },
            sort = {area = F.lower(area.title), income = area.income, expenses = math.abs(area.expenses), result = area.net,
                    margin = margin or -99, costs = costShare},
        })
    end
    local investments = profit.areas[#profit.areas]
    return {
        kpis = {
            {label = T("eco_kpiIncomeScope"), value = F.formatMoney(profit.income, true), sub = T("eco_scope_" .. scope), color = "good", icon = "up"},
            {label = T("eco_kpiCostsScope"), value = F.formatMoney(math.abs(profit.expenses), true), sub = T("eco_scope_" .. scope),
             color = "bad", icon = "down"},
            {label = T("eco_kpiOperating"), value = F.formatSignedMoney(profit.operatingNet), sub = T("eco_kpiOperatingSub"),
             color = signedColor(profit.operatingNet), icon = "coins"},
            {label = T("eco_kpiBestArea"), value = best ~= nil and F.formatSignedMoney(best.net) or "-",
             sub = best ~= nil and best.title or T("ui_noData"), color = "good", icon = best ~= nil and AREA_ICON[best.id] or "star"},
            {label = T("eco_kpiWorstArea"), value = worst ~= nil and F.formatSignedMoney(worst.net) or "-",
             sub = worst ~= nil and worst.title or T("ui_noData"), color = "bad", icon = worst ~= nil and AREA_ICON[worst.id] or "warn"},
        },
        columns = {
            {key = "area", title = T("eco_colArea")},
            {key = "income", title = T("eco_income"), w = 130, align = "right"},
            {key = "expenses", title = T("eco_colCosts"), w = 130, align = "right"},
            {key = "result", title = T("eco_result"), w = 130, align = "right"},
            {key = "margin", title = T("eco_colMargin"), w = 150, kind = "bar"},
            {key = "costs", title = T("eco_colCostShare"), w = 150, kind = "bar"},
        },
        rows = rows,
        sort = {key = "result", desc = true},
        empty = T("eco_noLog"),
        status = investments ~= nil and T("eco_profitStatus", F.formatSignedMoney(investments.net)) or nil,
        detail = function(row)
            for _, area in ipairs(profit.areas) do
                if area.id == row.key then
                    return areaDetail(area, profit, scope)
                end
            end
            return nil
        end,
        tabAction = {text = T("eco_scopeButton", T("eco_scope_" .. scope)), run = function(c)
            c.state.scope = (c.state.scope or 1) % #PROFIT_SCOPES + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- budget (limits per category and month, shared by the farm's players)
---------------------------------------------------------------------------------------------------------------------

local BUDGET_FILTERS = {"all", "limited"}
local BUDGET_STATUS_COLOR = {none = "faint", ok = "good", near = "warn", over = "bad"}

-- a round amount a bit above a value (for the suggested limit)
local function niceLimit(value)
    if value == nil or value <= 0 then
        return nil
    end
    local v = value * 1.1
    local step = 10 ^ math.max(math.floor(math.log10 ~= nil and math.log10(v) or math.log(v) / math.log(10)) - 1, 1)
    return math.ceil(v / step) * step
end

local function changed(c, ok)
    if not ok then
        c.toast(T("ui_notAllowed"), "bad")
    elseif F.isMultiplayer() and not F.isServer() then
        c.toast(T("ui_sent"), "info")
    end
    return true
end

local function budgetDetail(entry, budget)
    local lines = {
        {label = T("eco_budgetLimit"), value = entry.limit ~= nil and F.formatMoney(entry.limit) or T("eco_noLimit"),
         color = entry.limit ~= nil and "accent" or "faint"},
        {label = T("eco_budgetSpent"), value = F.formatMoney(entry.spent), color = entry.spent > 0 and "bad" or "faint"},
    }
    if entry.limit ~= nil then
        table.insert(lines, {label = T("eco_budgetUsed"), value = F.formatPercent(entry.share), color = BUDGET_STATUS_COLOR[entry.status],
                             bar = F.clamp(entry.share, 0, 1), barColor = BUDGET_STATUS_COLOR[entry.status]})
        table.insert(lines, {label = entry.left >= 0 and T("eco_budgetLeft") or T("eco_budgetOver"), value = F.formatMoney(math.abs(entry.left)),
                             color = entry.left >= 0 and "good" or "bad"})
    end
    if entry.projected ~= nil and entry.spent >= 0.5 then
        table.insert(lines, {label = T("eco_budgetProjected"), value = F.formatMoney(entry.projected),
                             color = (entry.limit ~= nil and entry.projected > entry.limit) and "warn" or "text"})
    end
    table.insert(lines, {label = T("eco_budgetMonthDone"), value = F.formatPercent(budget.elapsed), bar = budget.elapsed, barColor = "info"})
    table.insert(lines, {label = T("eco_budgetLastMonth"), value = F.formatMoney(entry.lastMonth)})
    if entry.average ~= nil then
        table.insert(lines, {label = T("eco_budgetAverage", budget.lastMonths), value = F.formatMoney(entry.average)})
    end
    local stats = {}
    for _, stat in ipairs(entry.stats) do
        table.insert(stats, FOEconomy.categoryTitle(stat))
    end
    local notes = #stats > 0 and T("eco_budgetIncludes", table.concat(stats, ", ")) or T("eco_budgetIncludesOther")
    local suggestion = niceLimit(entry.average ~= nil and entry.average > 0 and entry.average or entry.lastMonth)
    local id, title = entry.id, entry.title
    return {
        title = title,
        sub = T("eco_budgetSub"),
        icon = entry.icon,
        iconColor = BUDGET_STATUS_COLOR[entry.status],
        badge = {text = T("eco_budgetStatus_" .. entry.status), color = BUDGET_STATUS_COLOR[entry.status]},
        lines = lines,
        notes = notes .. " " .. T("eco_budgetShared"),
        actions = {
            {text = T("eco_budgetSet"), run = function(_, c)
                local default = entry.limit ~= nil and tostring(math.floor(entry.limit + 0.5)) or (suggestion ~= nil and tostring(suggestion) or "")
                c.askText(T("eco_budgetAsk", title), default, function(text)
                    local value = FOEconomy.parseMoney(text)
                    if value == nil or value <= 0 then
                        if text ~= nil and string.gsub(text, "%s", "") == "" and entry.limit ~= nil then
                            return changed(c, FOEconomy.clearBudgetLimit(id))
                        end
                        c.toast(T("eco_budgetBadAmount"), "bad")
                        return false
                    end
                    return changed(c, FOEconomy.setBudgetLimit(id, value))
                end)
                return false
            end},
            {text = T("eco_budgetSuggest", suggestion ~= nil and F.formatMoney(suggestion) or "-"), enabled = suggestion ~= nil, run = function(_, c)
                if suggestion == nil then
                    return false
                end
                c.confirm(T("eco_budgetSuggestAsk", title, F.formatMoney(suggestion)), function()
                    return changed(c, FOEconomy.setBudgetLimit(id, suggestion))
                end)
                return false
            end},
            {text = T("eco_budgetRemove"), enabled = entry.limit ~= nil, run = function(_, c)
                if entry.limit == nil then
                    return false
                end
                c.confirm(T("eco_budgetRemoveAsk", title), function()
                    return changed(c, FOEconomy.clearBudgetLimit(id))
                end)
                return false
            end},
        },
    }
end

local function buildBudget(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = BUDGET_FILTERS[state.filter] or "all"
    local budget = FOEconomy.getBudget()
    local rows = {}
    for _, entry in ipairs(budget.categories) do
        if filter == "all" or entry.limit ~= nil then
            local color = BUDGET_STATUS_COLOR[entry.status]
            table.insert(rows, {
                key = entry.id,
                icon = entry.icon,
                iconColor = entry.limit ~= nil and color or nil,
                dim = entry.limit == nil and entry.spent < 0.5,
                cells = {
                    category = entry.title,
                    limit = entry.limit ~= nil and F.formatMoney(entry.limit) or {text = "-", color = "faint"},
                    spent = entry.spent >= 0.5 and {text = F.formatMoney(entry.spent), color = "text"} or {text = "-", color = "faint"},
                    used = entry.limit ~= nil and {value = F.clamp(entry.share, 0, 1), text = F.formatPercent(entry.share), color = color}
                        or {value = 0, text = "-"},
                    projected = entry.projected ~= nil and entry.spent >= 0.5
                        and {text = F.formatMoney(entry.projected), color = (entry.limit ~= nil and entry.projected > entry.limit) and "warn" or "dim"}
                        or {text = "-", color = "faint"},
                    last = entry.lastMonth >= 0.5 and F.formatMoney(entry.lastMonth) or {text = "-", color = "faint"},
                    status = {text = T("eco_budgetStatus_" .. entry.status), color = color},
                },
                sort = {category = F.lower(entry.title), limit = entry.limit or -1, spent = entry.spent, used = entry.share or -1,
                        projected = entry.projected or 0, last = entry.lastMonth,
                        status = ({over = 0, near = 1, ok = 2, none = 3})[entry.status]},
            })
        end
    end
    local now = ctx.now
    local spentShare = budget.limitTotal > 0 and budget.spentBudgeted / budget.limitTotal or nil
    return {
        kpis = {
            {label = T("eco_kpiBudget"), value = budget.limits > 0 and F.formatMoney(budget.limitTotal, true) or "-",
             sub = T("eco_kpiBudgetSub", budget.limits), color = "accent", icon = "coins", progress = spentShare ~= nil and F.clamp(spentShare, 0, 1) or nil},
            {label = T("eco_kpiBudgetSpent"), value = F.formatMoney(budget.spentBudgeted, true),
             sub = spentShare ~= nil and T("eco_kpiBudgetSpentSub", F.formatPercent(spentShare)) or T("eco_kpiNoLimits"),
             color = spentShare ~= nil and F.levelColor(spentShare, true) or "faint", icon = "down"},
            {label = T("eco_kpiBudgetOver"), value = tostring(budget.over), sub = T("eco_kpiBudgetNear", budget.near),
             color = budget.over > 0 and "bad" or (budget.near > 0 and "warn" or "good"), icon = "warn"},
            {label = T("eco_kpiSpentMonth"), value = F.formatMoney(budget.spentTotal, true), sub = T("eco_kpiSpentMonthSub"), icon = "calendar"},
            {label = T("eco_kpiMonthDone"), value = F.formatPercent(budget.elapsed),
             sub = T("eco_kpiMonthDoneSub", F.periodName(now.period), now.day, now.daysPerPeriod), color = "info", icon = "clock",
             progress = budget.elapsed},
        },
        columns = {
            {key = "category", title = T("eco_colCategory")},
            {key = "limit", title = T("eco_colLimit"), w = 100, align = "right"},
            {key = "spent", title = T("eco_colSpent"), w = 100, align = "right"},
            {key = "used", title = T("eco_colUsed"), w = 140, kind = "bar"},
            {key = "projected", title = T("eco_colProjected"), w = 105, align = "right"},
            {key = "last", title = T("eco_colLastMonth"), w = 105, align = "right"},
            {key = "status", title = T("eco_colState"), w = 110, kind = "badge"},
        },
        rows = rows,
        sort = {key = "status"},
        empty = T("eco_noLimits"),
        status = not budget.hasLog and T("eco_noLog") or nil,
        detail = function(row)
            for _, entry in ipairs(budget.categories) do
                if entry.id == row.key then
                    return budgetDetail(entry, budget)
                end
            end
            return nil
        end,
        tabAction = {text = T("ui_filter", T("eco_budgetFilter_" .. filter)), run = function(c)
            c.state.filter = (c.state.filter or 1) % #BUDGET_FILTERS + 1
            return true
        end},
    }
end

FarmOps.registerModule({
    id = "economy",
    tabs = {
        {id = "overview", build = buildOverview},
        {id = "income", build = buildIncome},
        {id = "expenses", build = buildExpenses},
        {id = "history", build = buildHistory},
        {id = "profitability", build = buildProfitability},
        {id = "budget", build = buildBudget},
        {id = "loan", build = buildLoan},
        {id = "assets", build = buildAssets},
    },
})
