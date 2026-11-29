-- FASViewEconomy: the Economy module.
--   overview  balance chart per day (FASHistory.money, recorded on this PC), today's result, loan, net worth
--   income    every income category of the game's finances: today and the days the game keeps (4 back)
--   expenses  the same for the costs
--   loan      the game's loan (and the Enhanced Loan System's loans when that mod runs), interest paid per day;
--             taking / repaying happens on the game's Finances page (opened from here; no verified event for it)
--   assets    what the farm owns: machines at sell price, farmland at price, buildings at sell value, stock at the
--             best price; filter by group
-- Data: FASEconomy (scripts/data/FASEconomy.lua), FASMarket, FASHistory.

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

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

local function gameFinancesAction()
    return {text = T("eco_openGameFinances"), enabled = FASEconomy.canOpenGameFinances(),
            run = function(_, c) return FASEconomy.openGameFinances(c) end}
end

---------------------------------------------------------------------------------------------------------------------
-- overview
---------------------------------------------------------------------------------------------------------------------

local function balanceBars(balance, today)
    local past = {}
    for _, entry in ipairs(FASHistory ~= nil and FASHistory.money or {}) do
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
                        text = F.formatMoney(balance, true), current = true})
    return bars, #past
end

local function buildOverview(ctx)
    local s = FASEconomy.getSummary()
    local loan = FASEconomy.getLoan()
    local bars, recorded = balanceBars(s.balance, ctx.now.monotonicDay)
    local changeSub
    if s.changeToday ~= nil then
        changeSub = T("eco_kpiChangeToday", F.formatSignedMoney(s.changeToday))
    else
        changeSub = T("eco_kpiResultToday", F.formatSignedMoney(s.profitToday))
    end
    local loanProgress = (loan.max ~= nil and loan.max > 0) and F.clamp(loan.loan / loan.max, 0, 1) or nil
    local first = FASHistory ~= nil and FASHistory.money ~= nil and FASHistory.money[1] or nil
    local lines = {
        {label = T("eco_today"), value = "", header = true},
        {label = T("eco_income"), value = F.formatMoney(s.incomeToday), color = "good"},
        {label = T("eco_expenses"), value = F.formatMoney(math.abs(s.expensesToday)), color = "bad"},
        {label = T("eco_result"), value = F.formatSignedMoney(s.profitToday), color = signedColor(s.profitToday)},
        {label = T("eco_assetsHeader"), value = "", header = true},
        {label = T("eco_group_machines"), value = F.formatMoney(s.machines)},
        {label = T("eco_group_land"), value = F.formatMoney(s.land)},
        {label = T("eco_group_buildings"), value = F.formatMoney(s.buildings)},
        {label = T("eco_group_stock"), value = FASMarket ~= nil and FASMarket.hasStockReader() and F.formatMoney(s.stock) or "-"},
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
            format = function(v) return F.formatMoney(v, true) end,
        },
        -- hidden in chart view; its title changes with the chart so the window redraws it (FASScreen skips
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
    }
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
    for _, other in ipairs(FASEconomy.getCategories(sign)) do
        allTotal = allTotal + other.total
    end
    for _, day in ipairs(days) do
        local value = entry.values[day.index] or 0
        local dayTotal = sign > 0 and day.income or day.expenses
        table.insert(lines, {label = FASEconomy.dayLabel(day.index), value = math.abs(value) >= 0.5 and F.formatMoney(math.abs(value)) or "-",
            color = math.abs(value) >= 0.5 and (sign > 0 and "good" or "bad") or "faint",
            bar = math.abs(dayTotal) > 0 and F.clamp(value / dayTotal, 0, 1) or 0, barColor = sign > 0 and "good" or "bad"})
    end
    for i = #days, 1, -1 do
        local day = days[i]
        table.insert(bars, {value = math.abs(entry.values[day.index] or 0), label = FASEconomy.dayLabel(day.index, true),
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

local function buildFlow(ctx, sign)
    local days = FASEconomy.getDays()
    local categories = FASEconomy.getCategories(sign)
    local columns = {{key = "category", title = sign > 0 and T("eco_colSource") or T("eco_colCost")}}
    for _, day in ipairs(days) do
        table.insert(columns, {key = "d" .. day.index, title = FASEconomy.dayLabel(day.index), w = day.index == 0 and 105 or 95,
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
        table.insert(lines, {label = FASEconomy.dayLabel(day.index), value = math.abs(value) >= 0.5 and F.formatMoney(math.abs(value)) or "-",
                             color = math.abs(value) >= 0.5 and "bad" or "faint"})
    end
    for i = #days, 1, -1 do
        table.insert(bars, {value = math.abs(loan.interest[days[i].index] or 0), label = FASEconomy.dayLabel(days[i].index, true),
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
    local loan = FASEconomy.getLoan()
    local days = FASEconomy.getDays()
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
    local assets = FASEconomy.getAssets()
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
        local best = FASMarket.getBestStation(item.fillTypeIndex)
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
    local assets = FASEconomy.getAssets()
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
    local loan = FASEconomy.getLoan()
    local balance = F.getBalance()
    local netWorth = balance + assets.total - loan.total
    local stockKnown = FASMarket ~= nil and FASMarket.hasStockReader()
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

FarmAssist.registerModule({
    id = "economy",
    tabs = {
        {id = "overview", build = buildOverview},
        {id = "income", build = buildIncome},
        {id = "expenses", build = buildExpenses},
        {id = "loan", build = buildLoan},
        {id = "assets", build = buildAssets},
    },
})
