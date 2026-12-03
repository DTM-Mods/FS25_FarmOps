# Spec checks of docs/specs/economy.md (ECO): Overview, the cash-flow forecast, Income / Expenses, History,
# Profitability, Budget, Loan and Assets. Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g,
# ROOT). Every block puts back what it changes (SpecEco.restore).

lua.execute(r"""
SpecEco = {}
local S = SpecEco
S.T = function(key, ...) return FarmOps.text(key, ...) end
S.ft = function(name) return g_fillTypeManager:getFillTypeIndexByName(name) end
S.undo = {}

function S.ctx(state)
    local c = {state = state or {}, now = FarmOps.now(), farmId = FarmOps.getFarmId(), opened = {}, toasts = {}}
    c.open = function(m, t, k) table.insert(c.opened, {m, t, k}) end
    c.toast = function(text, color) table.insert(c.toasts, {text, color}) end
    c.confirm = function(text, fn) c.confirmed = text; fn() end
    c.askText = function(prompt, default, fn) c.asked = {prompt, default}; fn(c.answer) end
    c.refresh = function() end
    c.screen = {close = function() c.closed = true end}
    return c
end

function S.build(tabId, state)
    FOData.invalidate()
    for _, tab in ipairs(FarmOps.getModule("economy").tabs) do
        if tab.id == tabId then
            local c = S.ctx(state)
            return tab.build(c), c
        end
    end
end

function S.rows(view)
    local byKey, n = {}, 0
    for _, row in ipairs(view.rows or {}) do byKey[row.key] = row; n = n + 1 end
    return byKey, n
end
function S.text(v) if type(v) == "table" then return v.text end return v end
function S.line(detail, label)
    for _, line in ipairs(detail.lines or {}) do if line.label == label then return line end end
end
function S.set(t, k, v)
    local old = t[k]
    table.insert(S.undo, function() t[k] = old end)
    t[k] = v
end
function S.later(fn) table.insert(S.undo, fn) end
function S.restore()
    for i = #S.undo, 1, -1 do S.undo[i]() end
    S.undo = {}
    FOData.invalidate()
end
function S.near(a, b, eps) return a ~= nil and b ~= nil and math.abs(a - b) <= (eps or 1e-6) end
function S.farm() return farms[1] end
-- the game's statistics of day i (0 = today), as the fake keeps them
function S.day(i)
    local f = S.farm().stats
    return i == 0 and f.finances or f.financesHistory[i]
end
function S.elapsed()
    local env = g_currentMission.environment
    local minutes = math.floor(env.dayTime / 60000)
    return ((env.currentDayInPeriod - 1) + (math.floor(minutes / 60) + minutes % 60 / 60) / 24) / env.daysPerPeriod
end
-- a fake Enhanced Loan System with a running and a paid-off loan
function S.els()
    S.set(_G, "FS25_EnhancedLoanSystem", {g_els_loanManager = {loans = {[1] = {
        {amount = 100000, restAmount = 60000, interest = 3, restDuration = 24, duration = 5, paidOff = false},
        {amount = 5000, restAmount = 0, interest = 2, restDuration = 0, duration = 1, paidOff = true}}}}})
    FOData.invalidate()
end
""")


def spec_eco(body):
    res = lua.eval("(function()\nlocal S = SpecEco\nlocal T = S.T\nlocal R = {}\n"
                   "local function ok(msg, cond, detail) R[#R + 1] = {msg, cond and true or false, tostring(detail)} end\n"
                   + body + "\nS.restore()\nreturn R\nend)()")
    for i in range(len(res)):
        r = res[i + 1]
        check(r[2], r[1], r[3])


# ---------------------------------------------------------------------------------------------------------------------
# Overview
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
local today = FarmOps.now().monotonicDay
local money = FOHistory.money
local older = {}
for i = 1, 10 do older[i] = {day = money[1].day - 11 + i, year = 1, period = 1, balance = 1000 * i} end
local copy = {}
for _, e in ipairs(older) do copy[#copy + 1] = e end
for _, e in ipairs(money) do copy[#copy + 1] = e end
S.set(FOHistory, "money", copy)
local past = {}
for _, e in ipairs(copy) do if e.day < today then past[#past + 1] = e end end
local view = S.build("overview")
local bars = view.chart.bars
local same = #bars == 24
for i = 1, 23 do
    if bars[i] == nil or bars[i].value ~= past[#past - 23 + i].balance then same = false end
end
ok("ECO-001 the balance of the last 23 recorded days and today", same and bars[24].label == T("eco_today")
   and bars[24].value == FarmOps.getBalance() and #past > 23, #bars)
""")

spec_eco(r"""
local farm = S.farm()
local function sums(i)
    local inc, exp = 0, 0
    for _, name in ipairs(FinanceStats.statNames) do
        local v = S.day(i)[name]
        if type(v) == "number" then if v > 0 then inc = inc + v else exp = exp + v end end
    end
    return inc, exp
end
local inc0, exp0 = sums(0)
local inc1, exp1 = sums(1)
local start = FOHistory.money[#FOHistory.money]
local view = S.build("overview")
local k = view.kpis
local assets = FOEconomy.getAssets().total
ok("ECO-002 the balance with the change since the day started", start.day == FarmOps.now().monotonicDay
   and k[1].value == FarmOps.formatMoney(farm.money) and k[1].sub == T("eco_kpiChangeToday", FarmOps.formatSignedMoney(farm.money - start.balance)),
   k[1].sub)
ok("ECO-002 today's income and costs against yesterday's", k[2].value == FarmOps.formatMoney(inc0)
   and k[2].sub == T("eco_kpiYesterday", FarmOps.formatMoney(inc1)) and k[3].value == FarmOps.formatMoney(-exp0)
   and k[3].sub == T("eco_kpiYesterday", FarmOps.formatMoney(-exp1)), k[2].value)
ok("ECO-002 the loan with what the game still lends", k[4].value == FarmOps.formatMoney(farm.loan)
   and k[4].sub == T("eco_kpiAvailable", FarmOps.formatMoney(farm.loanMax - farm.loan)), k[4].sub)
ok("ECO-002 the net worth with the assets", k[5].value == FarmOps.formatMoney(farm.money + assets - farm.loan, true)
   and k[5].sub == T("eco_kpiAssets", FarmOps.formatMoney(assets, true)), k[5].value)
local copy = {}
for i = 1, #FOHistory.money - 1 do copy[i] = FOHistory.money[i] end
S.set(FOHistory, "money", copy)
k = S.build("overview").kpis
ok("ECO-002 without the day's start: today's result", k[1].sub == T("eco_kpiResultToday", FarmOps.formatSignedMoney(inc0 + exp0)), k[1].sub)
""")

spec_eco(r"""
local s = FOEconomy.getSummary()
local assets = FOEconomy.getAssets().total
ok("ECO-003 net worth = balance + assets - the loan", S.near(s.netWorth, S.farm().money + assets - S.farm().loan, 0.01), s.netWorth)
S.els()
s = FOEconomy.getSummary()
ok("ECO-003 the Enhanced Loan System's loans count too (paid off ones not)",
   S.near(s.netWorth, S.farm().money + assets - S.farm().loan - 60000, 0.01) and s.loan == S.farm().loan + 60000, s.loan)
S.restore()
local view, c = S.build("overview")
local d = view.summary
local first = FOHistory.money[1]
local today = FarmOps.now().monotonicDay
local recorded = 0
for _, e in ipairs(FOHistory.money) do if e.day < today then recorded = recorded + 1 end end
s = FOEconomy.getSummary()
local all = S.line(d, T("eco_income")) and S.line(d, T("eco_expenses")) and S.line(d, T("eco_result"))
   and S.line(d, T("eco_group_machines")) and S.line(d, T("eco_group_land")) and S.line(d, T("eco_group_buildings"))
   and S.line(d, T("eco_group_stock")) and S.line(d, T("eco_loan")) and S.line(d, T("eco_netWorth"))
ok("ECO-004 the summary: today's income, costs, result, assets per group, loan, net worth", all ~= nil
   and S.line(d, T("eco_result")).value == FarmOps.formatSignedMoney(s.profitToday)
   and S.line(d, T("eco_group_land")).value == FarmOps.formatMoney(s.land) and S.line(d, T("eco_netWorth")).value == FarmOps.formatMoney(s.netWorth))
ok("ECO-004 the change since the first recorded day", S.line(d, T("eco_sinceRecorded", recorded)) ~= nil
   and S.line(d, T("eco_sinceRecorded", recorded)).value == FarmOps.formatSignedMoney(s.balance - first.balance))
local state = {}
view, c = S.build("overview", state)
local t1 = view.chart.title
view.tabAction.run(c)
local v2 = S.build("overview", state)
v2.tabAction.run(c)
ok("ECO-005 Extra 2 switches between the balance chart and the forecast", t1 == T("eco_chartTitle") and v2.chart.title == T("eco_fcTitle")
   and state.chart == 1, v2.chart.title)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Cash-flow forecast
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
local now = FarmOps.now()
local fc = FOEconomy.getForecast()
local periods = true
for i, m in ipairs(fc.months) do
    if m.period ~= (now.period - 1 + i - 1) % 12 + 1 then periods = false end
end
local current = FOMoneyLog.monthKey(now.year, now.period)
local finished = 0
for _, m in ipairs(FOMoneyLog.getMonths()) do if m.key < current then finished = finished + 1 end end
local past = math.min(finished, 12)
local view = S.build("overview", {chart = 2})
local bars = view.chart.bars
local thisMonth = FOMoneyLog.getMonthByKey(nil, current)
ok("ECO-020 the balance at the end of each of the next 12 months", #fc.months == 12 and periods
   and bars[#bars].value == fc.months[12].balance and bars[past + 1].current == true)
ok("ECO-020 after up to 12 recorded months worked back from today's balance", finished > 12 and #bars == past + 12
   and S.near(bars[past].value, fc.start - thisMonth.net, 0.01), #bars)
ok("ECO-020 marked as an estimate", view.summary.badge.text == T("eco_estimate"))
""")

spec_eco(r"""
local now = FarmOps.now()
local fc = FOEconomy.getForecast()
local byField = {}
for _, h in ipairs(fc.harvests) do byField[h.fieldId] = h end
local good, sums = true, {}
for _, info in ipairs(FOFields.getOwn()) do
    local h = byField[info.id]
    if h ~= nil then
        local crop = h.crop
        local price = FOCrops.bestPrice(crop)
        local season = FOMarket.getSeason(crop.fillTypeIndex)
        local period = fc.months[h.offset + 1].period
        if season ~= nil then price = price * season[period] / season[now.period] end
        local want = FOCrops.expectedLiters(crop, info.areaHa or 0, info.yieldFactor or 1) * price
        if not S.near(h.value, want, 0.01) or h.period ~= period then good = false end
        if not h.planned and info.growthKind == "growing" and h.offset ~= FOCrops.monthsUntil(FOCrops.getHarvest(crop), now.period) then
            good = false
        end
        sums[h.offset + 1] = (sums[h.offset + 1] or 0) + h.value
    end
end
local monthsOk = true
for i, m in ipairs(fc.months) do if not S.near(m.harvest, sums[i] or 0, 0.01) then monthsOk = false end end
local canola = byField[2]
ok("ECO-021 each own field with a sellable crop adds liters x best price x seasonal factor in its harvest month",
   good and monthsOk and #fc.harvests >= 3 and byField[1] ~= nil and byField[1].offset == 0, #fc.harvests)
ok("ECO-021 the seasonal factor of the harvest month against this month's", canola ~= nil and canola.offset > 0
   and S.near(canola.price, FOCrops.bestPrice(canola.crop) * FOMarket.getSeason(canola.crop.fillTypeIndex)[canola.period]
   / FOMarket.getSeason(canola.crop.fillTypeIndex)[now.period], 1e-9))
ok("ECO-021 another farm's field adds nothing", byField[7] == nil)
-- an empty field with a planned crop
S.set(fieldDefs, 3, {fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED, spray = 0, lime = 1, plow = 1})
local planned = FOShared.getPlannedCrop(3, now.year)
FOShared.request({kind = "plan", fieldId = 3, year = now.year, crop = "BARLEY"})
S.later(function() FOShared.request({kind = "plan", fieldId = 3, year = now.year, crop = planned}) end)
FOData.invalidate()
fc = FOEconomy.getForecast()
local h3
for _, h in ipairs(fc.harvests) do if h.fieldId == 3 then h3 = h end end
local barley = FOCrops.byName("BARLEY")
local sow = FOCrops.monthsUntil(barley.sow, now.period)
local harvest = FOCrops.getHarvest(barley)
local want
for i = sow + 1, 11 do if want == nil and harvest[(now.period - 1 + i) % 12 + 1] then want = i end end
ok("ECO-022 an empty field adds its planned crop, harvested after its next sowing month", h3 ~= nil and h3.planned == true
   and h3.offset == want and h3.title == barley.title, h3 and h3.offset)
FOShared.request({kind = "plan", fieldId = 3, year = now.year, crop = "OILSEEDRADISH"})
FOData.invalidate()
fc = FOEconomy.getForecast()
local cover = false
for _, h in ipairs(fc.harvests) do if h.fieldId == 3 then cover = true end end
local grass = false
for _, h in ipairs(fc.harvests) do if h.crop.isGrass or h.crop.regrows then grass = true end end
ok("ECO-023 a cover crop adds no harvest", FOShared.getPlannedCrop(3, now.year) == "OILSEEDRADISH" and not cover)
ok("ECO-023 grass and crops that regrow add no harvest", not grass and byField[6] == nil)
-- the planned barley of field 3 (a harvest in ECO-022) taken as a cover crop, as grass or as a crop that regrows
FOShared.request({kind = "plan", fieldId = 3, year = now.year, crop = "BARLEY"})
local function barleyHarvest(flag)
    local old = barley[flag]
    S.set(barley, flag, true)
    FOData.invalidate()
    local found = false
    for _, h in ipairs(FOEconomy.getForecast().harvests) do if h.fieldId == 3 then found = true end end
    barley[flag] = old
    return found
end
local asCover, asGrass, asRegrow = barleyHarvest("isCatchCrop"), barleyHarvest("isGrass"), barleyHarvest("regrows")
FOData.invalidate()
local again = false
for _, h in ipairs(FOEconomy.getForecast().harvests) do if h.fieldId == 3 then again = true end end
ok("ECO-023 the same planned crop adds no harvest as a cover crop, as grass or when it regrows",
   again and not asCover and not asGrass and not asRegrow, tostring(asCover) .. "/" .. tostring(asGrass) .. "/" .. tostring(asRegrow))
local best = FOMarket.getBestPrice
local wheat = S.ft("WHEAT")
S.set(FOMarket, "getBestPrice", function(ft) if ft == wheat then return nil end return best(ft) end)
FOData.invalidate()
fc = FOEconomy.getForecast()
local w = false
for _, h in ipairs(fc.harvests) do if h.fieldId == 1 then w = true end end
ok("ECO-023 a crop nobody buys adds no harvest", not w)
""")

spec_eco(r"""
local now = FarmOps.now()
local current = FOMoneyLog.monthKey(now.year, now.period)
local function avgArea(area)
    local sum, n = 0, 0
    for _, m in ipairs(FOMoneyLog.getMonths()) do
        if m.key < current and m.key >= current - 3 then sum = sum + m.areas[area].income; n = n + 1 end
    end
    return sum / n, n
end
local fc = FOEconomy.getForecast()
local animals, n = avgArea("animals")
local productions = avgArea("productions")
local monthly = fc.monthly
ok("ECO-024 every month adds the average income of animals and productions of the last 3 months", n == 3
   and S.near(monthly.animals, animals, 0.01) and S.near(monthly.productions, productions, 0.01) and animals > 0
   and S.near(fc.months[2].income, animals + productions, 0.01), monthly.animals)
-- the costs
local days = now.daysPerPeriod
local machines = 0
for _, e in ipairs(FOFleet.getAll()) do machines = machines - e.dailyCost * days end
local buildings = 0
for _, item in ipairs(FOEconomy.getAssets().items) do
    if item.group == "buildings" and item.upkeep ~= nil then buildings = buildings - item.upkeep * days end
end
local production = 0
for _, p in ipairs(FOProduction.getPlants()) do production = production - (p.costPerHour or 0) * FOProduction.hoursPerMonth() end
local isum, in_ = 0, 0
for i = 0, 4 do
    local v = S.day(i) ~= nil and S.day(i).loanInterest or 0
    if v < -0.5 then isum, in_ = isum + v, in_ + 1 end
end
local interest = isum / in_ * days
ok("ECO-025 machine upkeep and leasing, building upkeep, production running costs, loan interest",
   S.near(monthly.machines, machines, 0.01) and S.near(monthly.buildings, buildings, 0.01) and buildings < 0
   and S.near(monthly.production, production, 0.01) and S.near(monthly.interest, interest, 0.01),
   monthly.machines .. " " .. monthly.buildings .. " " .. monthly.interest)
ok("ECO-025 the costs are the sum of their parts", S.near(monthly.costs, monthly.machines + monthly.buildings + monthly.production
   + monthly.interest + monthly.other, 0.01) and monthly.other < 0)
-- a contract's pay and a machine bought last month change nothing
local before = {other = monthly.other, income = monthly.income}
local entries = FOServerLog.get(FOMoneyLog.LOG, 1)
local ly, lp = FOMoneyLog.monthOf(current - 1)
FOServerLog.append(FOMoneyLog.LOG, 1, {y = ly, p = lp, d = 1, h = 3, a = 50000, s = "missionIncome", n = 1})
FOServerLog.append(FOMoneyLog.LOG, 1, {y = ly, p = lp, d = 1, h = 4, a = -90000, s = "newVehiclesCost", n = 1})
FOServerLog.append(FOMoneyLog.LOG, 1, {y = ly, p = lp, d = 1, h = 5, a = -30000, s = "fieldPurchase", n = 1})
S.later(function() for i = 1, 3 do table.remove(entries) end end)
FOData.invalidate()
local after = FOEconomy.getForecast().monthly
ok("ECO-025 contracts and buying machines or land are not counted", S.near(after.other, before.other, 0.01)
   and S.near(after.income, before.income, 0.01) and #FOMoneyLog.getMonths() > 0)
S.restore()
-- the current month: only its part still to come
fc = FOEconomy.getForecast()
local rest = 1 - S.elapsed()
ok("ECO-026 the current month counts only its part still to come", rest > 0 and rest < 1
   and S.near(fc.months[1].income, fc.monthly.income * rest, 0.01) and S.near(fc.months[1].costs, fc.monthly.costs * rest, 0.01), rest)
-- a harvest due this month (field 1's) counts in full, and it is part of the month's result
local due = 0
for _, h in ipairs(fc.harvests) do if h.offset == 0 then due = due + h.value end end
ok("ECO-026 a harvest due this month counts in full", due > 0 and S.near(fc.months[1].harvest, due, 0.01)
   and S.near(fc.months[1].net, due + (fc.monthly.income + fc.monthly.costs) * rest, 0.01), fc.months[1].harvest)
""")

spec_eco(r"""
-- a big running cost makes a dip before the harvests
local getAll = FOFleet.getAll
S.set(FOFleet, "getAll", function(...)
    local list = {}
    for _, e in ipairs(getAll(...)) do list[#list + 1] = e end
    list[#list + 1] = {dailyCost = 20000}
    return list
end)
local fc = FOEconomy.getForecast()
local view = S.build("overview", {chart = 2})
local bars = view.chart.bars
local low = fc.lowest
local lowest, li = fc.start, nil
for i, m in ipairs(fc.months) do if m.balance < lowest then lowest, li = m.balance, i end end
local past = #bars - 12
local bar = bars[past + li]
local k = view.kpis
ok("ECO-027 the lowest month is marked", li ~= nil and low.index == li and (bar.color == "warn" or bar.color == "bad") and bar.text ~= nil, li)
ok("ECO-027 the tiles: balance in 12 months, lowest point, harvest income, monthly costs, monthly income",
   k[1].value == FarmOps.formatMoney(fc.months[12].balance, true) and k[2].value == FarmOps.formatMoney(lowest, true)
   and k[2].sub == T("eco_kpiFcLowestSub", FarmOps.periodName(fc.months[li].period)) and k[3].value == FarmOps.formatMoney(fc.totals.harvest, true)
   and k[4].value == FarmOps.formatMoney(math.abs(fc.monthly.costs), true) and k[5].value == FarmOps.formatMoney(fc.monthly.income, true))
""")

# ---------------------------------------------------------------------------------------------------------------------
# Income and expenses
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
-- a sixth day the game would not keep: still today and 4 days back
local hist = S.farm().stats.financesHistory
table.insert(hist, {harvestIncome = 77777, purchaseFuel = -7777})
S.later(function() table.remove(hist) end)
local function expect(sign)
    local totals, all = {}, 0
    for i = 0, 4 do
        for _, name in ipairs(FinanceStats.statNames) do
            local v = S.day(i)[name]
            if type(v) == "number" and ((sign > 0 and v > 0.5) or (sign < 0 and v < -0.5)) then
                totals[name] = (totals[name] or 0) + v
                all = all + v
            end
        end
    end
    return totals, all
end
for _, case in ipairs({{"income", 1, "ECO-040"}, {"expenses", -1, "ECO-041"}}) do
    local view = S.build(case[1])
    local totals, all = expect(case[2])
    local cols = {}
    for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
    local good, n = true, 0
    for _, row in ipairs(view.rows) do
        n = n + 1
        local t = totals[row.key]
        if t == nil or row.cells.total.text ~= FarmOps.formatMoney(math.abs(t)) or row.cells.share.text ~= FarmOps.formatPercent(t / all) then
            good = false
        end
    end
    local want = 0
    for _ in pairs(totals) do want = want + 1 end
    ok(case[3] .. " " .. case[1] .. ": every category of today and the 4 days the game keeps, with total and share",
       table.concat(cols, ",") == "category,d0,d1,d2,d3,d4,total,share" and good and n == want, table.concat(cols, ","))
    ok(case[3] .. " " .. case[1] .. ": biggest total first", view.sort.key == "total" and view.sort.desc == true)
end
""")

spec_eco(r"""
local state = {}
local view, c = S.build("income", state)
local modes = {}
for i = 1, 3 do
    view, c = S.build("income", state)
    modes[#modes + 1] = view.columns[2].key
    view.tabAction.run(c)
end
local months = S.build("income", {mode = 2})
local years = S.build("income", {mode = 3})
local yearsOk = #years.columns - 3 >= 1 and #years.columns - 3 <= 5 and years.columns[#years.columns - 2].title == T("ui_year", FarmOps.now().year)
ok("ECO-042 Extra 2 switches days, months (the last 5), years (up to 5) and days again", modes[1] == "d0" and modes[2] == "p4"
   and modes[3] ~= "d0" and state.mode == 1 and #months.columns == 8 and yearsOk, table.concat(modes, ","))
-- dimmed and left out
local daysView = S.build("expenses")
local dimOk = #daysView.rows > 0
for _, row in ipairs(daysView.rows) do
    local today = S.day(0)[row.key] or 0
    if row.dim ~= (math.abs(today < -0.5 and today or 0) < 0.5) then dimOk = false end
end
local logOk, anyDim = true, false
for _, row in ipairs(months.rows) do
    if row.sort.total < 0.5 then logOk = false end
    local now = row.sort.p0
    if row.dim ~= (now < 0.5) then logOk = false end
    if row.dim then anyDim = true end
end
ok("ECO-043 categories without money today are dimmed", dimOk)
ok("ECO-043 in the month view: dimmed without money this month, left out without any money", logOk and anyDim)
-- the cards
local fuel = S.rows(daysView)["purchaseFuel"]
local d = daysView.detail(fuel)
local total = 0
for i = 0, 4 do total = total + math.min(S.day(i).purchaseFuel or 0, 0) end
ok("ECO-044 the card per day: each day, the total, the average per day and the share of all",
   S.line(d, T("eco_today")) ~= nil and S.line(d, T("eco_totalDays", 5)).value == FarmOps.formatMoney(math.abs(total))
   and S.line(d, T("eco_perDay")).value == FarmOps.formatMoney(math.abs(total) / 5) and S.line(d, T("eco_shareExpenses")) ~= nil)
local mv = S.build("expenses", {mode = 2})
local md = mv.detail({key = "purchaseFuel"})
local after, n = false, 0
for _, line in ipairs(md.lines) do
    if after then n = n + 1 end
    if line.label == T("eco_latestEntries") then after = true end
end
ok("ECO-044 the month view's card: per month, the average and the 4 newest money log entries",
   S.line(md, T("eco_perMonth")) ~= nil and S.line(md, T("eco_totalPeriods", 5)) ~= nil and after and n == 4, n)
""")

# ---------------------------------------------------------------------------------------------------------------------
# History and profitability
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
-- 30 recorded months (key 0..29; 29 is this month)
local now = FarmOps.now()
local current = FOMoneyLog.monthKey(now.year, now.period)
local list = {}
for k = current - 29, current do
    local y, p = FOMoneyLog.monthOf(k)
    local i = k - current + 30
    local m = {key = k, year = y, period = p, income = 1000 + i, expenses = -500, net = 500 + i, stats = {}, areas = {}, entries = 1,
               partial = false}
    for _, a in ipairs(FOMoneyLog.AREAS) do m.areas[a] = {income = 0, expenses = 0} end
    m.areas.fields = {income = 1000 + i, expenses = 0}
    m.areas.animals = {income = 0, expenses = -500}
    list[#list + 1] = m
end
S.set(FOMoneyLog, "getMonths", function() return list end)
local view = S.build("history")
local bars = view.chart.bars
ok("ECO-060 the chart of the last 24 months: income and costs", #bars == 24 and bars[24].value == list[30].income
   and bars[24].value2 == -500 and bars[1].value == list[7].income, #bars)
local tv = S.build("history", {mode = 2})
local r = tv.rows
ok("ECO-060 Extra 2: a table, newest first", #r == 30 and r[1].key == "m" .. current and r[30].key == "m" .. (current - 29))
ok("ECO-061 the margin (result / income) and the change against the month before",
   r[2].cells.margin.text == FarmOps.formatPercent(list[29].net / list[29].income)
   and r[2].cells.change.text == FarmOps.formatSignedMoney(list[29].net - list[28].net) and S.text(r[30].cells.change) == "-")
local k = view.kpis
local sum = 0
for i = 1, 29 do sum = sum + list[i].net end
local all = sum + list[30].net
ok("ECO-062 this month so far with how much has passed", k[1].value == FarmOps.formatSignedMoney(list[30].net)
   and S.near(k[1].progress, S.elapsed(), 1e-9))
ok("ECO-062 the average of the finished months, the best and the worst", k[2].value == FarmOps.formatSignedMoney(sum / 29)
   and k[3].value == FarmOps.formatSignedMoney(list[29].net) and k[4].value == FarmOps.formatSignedMoney(list[1].net))
ok("ECO-062 everything recorded", k[5].value == FarmOps.formatSignedMoney(all) and k[5].sub == T("eco_kpiRecordedSub", 30))
local d = tv.detail(r[10])
ok("ECO-063 the month card shows the result per farm area", S.line(d, FOMoneyLog.areaTitle("fields")).value == FarmOps.formatSignedMoney(list[21].income)
   and S.line(d, FOMoneyLog.areaTitle("animals")).value == FarmOps.formatSignedMoney(-500) and S.line(d, FOMoneyLog.areaTitle("contracts")) == nil)
r[10].month.partial = true
d = tv.detail(r[10])
ok("ECO-063 a partly recorded month is marked as partial", d.badge.text == T("eco_partial") and d.notes == T("eco_partialNote"))
r[10].month.partial = false
""")

spec_eco(r"""
local view = S.build("profitability", {scope = 3})
local totals = {}
for _, a in ipairs(FOMoneyLog.AREAS) do totals[a] = {income = 0, expenses = 0} end
for _, m in ipairs(FOMoneyLog.getMonths()) do
    for a, v in pairs(m.areas) do totals[a].income = totals[a].income + v.income; totals[a].expenses = totals[a].expenses + v.expenses end
end
local costs = 0
for _, v in pairs(totals) do costs = costs + math.abs(v.expenses) end
local order, good = {}, true
for i, row in ipairs(view.rows) do
    order[i] = row.key
    local t = totals[row.key]
    local net = t.income + t.expenses
    if S.text(row.cells.income) ~= (t.income >= 0.5 and FarmOps.formatMoney(t.income) or "-")
        or S.text(row.cells.result) ~= FarmOps.formatSignedMoney(net)
        or row.cells.costs.text ~= FarmOps.formatPercent(math.abs(t.expenses) / costs)
        or (t.income > 0 and row.cells.margin.text ~= FarmOps.formatPercent(net / t.income)) then
        good = false
    end
end
ok("ECO-080 income, costs, result, margin and share of costs per farm area",
   table.concat(order, ",") == "fields,animals,productions,contracts,machines,other,investments" and good, table.concat(order, ","))
-- scopes
local state = {}
local subs = {}
for i = 1, 3 do
    local v, c = S.build("profitability", state)
    subs[#subs + 1] = v.kpis[1].sub
    v.tabAction.run(c)
end
ok("ECO-081 Extra 2 switches this month, this year, everything", subs[1] == T("eco_scope_month") and subs[2] == T("eco_scope_year")
   and subs[3] == T("eco_scope_all") and state.scope == 1, table.concat(subs, ","))
local operating, best, worst = 0, nil, nil
for _, a in ipairs(FOMoneyLog.AREAS) do
    local net = totals[a].income + totals[a].expenses
    if a ~= "investments" then
        operating = operating + net
        if math.abs(totals[a].income) >= 0.5 or math.abs(totals[a].expenses) >= 0.5 then
            if best == nil or net > best then best = net end
            if worst == nil or net < worst then worst = net end
        end
    end
end
local inv = totals.investments.income + totals.investments.expenses
local k = view.kpis
ok("ECO-082 the operating result, the best and worst area leave investments out", k[3].value == FarmOps.formatSignedMoney(operating)
   and k[4].value == FarmOps.formatSignedMoney(best) and k[5].value == FarmOps.formatSignedMoney(worst) and inv < -0.5, k[5].value)
ok("ECO-082 the status line shows the investments", view.status == T("eco_profitStatus", FarmOps.formatSignedMoney(inv)))
local d = view.detail({key = "fields"})
local goods, after = 0, false
for _, line in ipairs(d.lines) do
    if line.header then after = line.label == T("eco_salesPerGood") elseif after then goods = goods + 1 end
end
local months = #FOMoneyLog.getMonths()
ok("ECO-083 the area card: up to 4 goods sold, its categories, a chart of the last 12 months", goods >= 1 and goods <= 4
   and S.line(d, T("eco_perCategory")) ~= nil and S.line(d, FOEconomy.categoryTitle("harvestIncome")) ~= nil
   and d.chart ~= nil and #d.chart.bars == math.min(12, months) and months > 12, goods)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Budget
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
local view = S.build("budget")
local ids = {}
for _, row in ipairs(view.rows) do ids[#ids + 1] = row.key end
local cols = {}
for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
ok("ECO-100 14 cost categories", table.concat(ids, ",") ==
   "fuel,seeds,fertilizer,wages,running,leasing,animals,production,maintenance,machines,construction,land,interest,other", table.concat(ids, ","))
ok("ECO-100 limit, spent this month, used share, projection, last month and state",
   table.concat(cols, ",") == "category,limit,spent,used,projected,last,status")
local spent = FOEconomy.spentByCategory({stats = {purchaseFuel = {expenses = -100}, fooBar = {expenses = -30}, loan = {expenses = -1000},
    purchaseSaplings = {expenses = -7}, harvestIncome = {income = 500, expenses = 0}}})
ok("ECO-101 every expense counts for the category of its statistic", FOEconomy.budgetCategoryOf("purchaseFuel") == "fuel"
   and FOEconomy.budgetCategoryOf("wagePayment") == "wages" and spent.fuel == 100 and spent.seeds == 7)
ok("ECO-101 any other expense counts for other; repaying the loan is no expense", FOEconomy.budgetCategoryOf("fooBar") == "other"
   and spent.other == 30 and FOEconomy.budgetCategoryOf("loan") == nil)
local rows = S.rows(view)
ok("ECO-102 the states of the fake's limits: no limit, near, over, ok", S.text(rows.fuel.cells.status) == T("eco_budgetStatus_near")
   and S.text(rows.wages.cells.status) == T("eco_budgetStatus_over") and S.text(rows.seeds.cells.status) == T("eco_budgetStatus_ok")
   and S.text(rows.running.cells.status) == T("eco_budgetStatus_none"))
-- the limits around 80 % and 100 %
local fuel
for _, e in ipairs(FOEconomy.getBudget().categories) do if e.id == "fuel" then fuel = e end end
local old = FOEconomy.getBudgetLimit("fuel")
S.later(function() FOShared.put("budget", "fuel", {limit = old}) end)
local function status(share)
    FOShared.put("budget", "fuel", {limit = fuel.spent / share})
    FOData.invalidate()
    for _, e in ipairs(FOEconomy.getBudget().categories) do if e.id == "fuel" then return e.status end end
end
local s1, s2, s3, s4 = status(0.79), status(0.81), status(0.999), status(1)
ok("ECO-102 near from 80 % of the limit, over from 100 %", s1 == "ok" and s2 == "near" and s3 == "near" and s4 == "over",
   table.concat({s1, s2, s3, s4}, ","))
S.restore()
ok("ECO-103 projection = spent / share of the month passed", S.near(fuel.projected, fuel.spent / S.elapsed(), 1e-6)
   and rows.fuel.cells.projected.text == FarmOps.formatMoney(fuel.spent / S.elapsed()))
local env = g_currentMission.environment
S.set(env, "currentDayInPeriod", 1)
S.set(env, "dayTime", 3 * 3600000)
local early = S.build("budget")
local none = true
for _, e in ipairs(FOEconomy.getBudget().categories) do if e.projected ~= nil then none = false end end
ok("ECO-103 no projection before 5 % of the month", none and S.text(S.rows(early).fuel.cells.projected) == "-")
""")

spec_eco(r"""
local function card(id)
    local view = S.build("budget")
    return view.detail({key = id})
end
local answers = {}
local function ask(text)
    local d = card("fertilizer")
    local c = S.ctx()
    c.answer = text
    d.actions[1].run(nil, c)
    FOData.invalidate()
    return FOEconomy.getBudgetLimit("fertilizer"), c
end
S.later(function() FOEconomy.clearBudgetLimit("fertilizer") end)
local a = ask("12.5k")
local b = ask("1,2m")
local c1 = ask("12,500")
local d, cbad = ask("abc")
local e = ask("")
ok("ECO-104 a limit typed as 12.5k, 1,2m or 12,500", a == 12500 and b == 1200000 and c1 == 12500, tostring(a) .. " " .. tostring(b) .. " " .. tostring(c1))
ok("ECO-104 a bad amount is refused with a message", d == 12500 and cbad.toasts[1] ~= nil and cbad.toasts[1][1] == T("eco_budgetBadAmount"))
ok("ECO-104 an empty answer removes the limit", e == nil)
-- Suggest: about 10 % above the 3 months' average, rounded
local entry
for _, x in ipairs(FOEconomy.getBudget().categories) do if x.id == "fertilizer" then entry = x end end
local function nice(v)
    v = v * 1.1
    local step = 10 ^ math.max(math.floor(math.log10(v)) - 1, 1)
    return math.ceil(v / step) * step
end
local want = nice(entry.average)
local dd = card("fertilizer")
local cs = S.ctx()
dd.actions[2].run(nil, cs)
FOData.invalidate()
ok("ECO-105 Suggest sets a round limit about 10 % above the average of the last 3 months", entry.average > 0
   and dd.actions[2].text == T("eco_budgetSuggest", FarmOps.formatMoney(want)) and FOEconomy.getBudgetLimit("fertilizer") == want
   and want >= entry.average * 1.1 and want < entry.average * 1.1 + 100, want)
S.restore()
S.later(function() FOEconomy.clearBudgetLimit("running") end)
S.set(FOMoneyLog, "averageMonthly", function() return nil end)
local last
for _, x in ipairs(FOEconomy.getBudget().categories) do if x.id == "running" then last = x end end
local dr = card("running")
local cr = S.ctx()
dr.actions[2].run(nil, cr)
ok("ECO-105 else of last month", last.lastMonth > 0 and FOShared.get("budget", "running") ~= nil
   and FOShared.get("budget", "running").limit == nice(last.lastMonth), nice(last.lastMonth))
""")

spec_eco(r"""
ok("ECO-106 the server accepts only known categories and amounts above 0", FOShared.get("budget", "bogus") == nil
   and FOShared.get("budget", "leasing") == nil)
FOShared.put("budget", "construction", {limit = 1e12})
local big = FOShared.get("budget", "construction")
FOShared.put("budget", "construction", {limit = 1e12 - 1})
local below = FOShared.get("budget", "construction")
FOShared.remove("budget", "construction")
ok("ECO-106 and below 1e12", big == nil and below ~= nil)
local fuel = FOEconomy.getBudgetLimit("fuel")
FOShared.save()
FOShared.load()
ok("ECO-106 limits are saved with the savegame", FOEconomy.getBudgetLimit("fuel") == fuel and fuel ~= nil)
-- alerts
local now = FarmOps.now()
local key = FOMoneyLog.monthKey(now.year, now.period)
local byKey = {}
FOData.invalidate()
for _, a in ipairs(FOData.getAlerts()) do if a.category == "economy" then byKey[a.key] = a end end
local near = byKey["eco_budget_fuel_" .. key .. "_near"]
local over = byKey["eco_budget_wages_" .. key .. "_over"]
ok("ECO-107 near its limit: a warning, over: critical, once per month and state", near ~= nil and over ~= nil
   and near.severity == FOData.SEVERITY_WARN and over.severity == FOData.SEVERITY_CRITICAL and byKey["eco_budget_seeds_" .. key .. "_ok"] == nil)
ok("ECO-107 it opens Economy > Budget", near ~= nil and near.module == "economy" and near.tab == "budget" and near.rowKey == "fuel")
-- notifyEconomy
local function pops(value)
    local before = #notifications
    S.set(FarmOps.settings, "notifyEconomy", value)
    FONotify.push(near, false)
    table.remove(FONotify.list, 1)
    local n = #notifications - before
    while #notifications > before do table.remove(notifications) end
    return n
end
ok("ECO-108 budget alerts pop up only with notifyEconomy on", near ~= nil and pops(false) == 0 and pops(true) == 1)
local state = {}
local view, c = S.build("budget", state)
local n1 = #view.rows
view.tabAction.run(c)
local limited = S.build("budget", state)
local n2 = #limited.rows
limited.tabAction.run(c)
local okRows = true
for _, row in ipairs(limited.rows) do if FOEconomy.getBudgetLimit(row.key) == nil then okRows = false end end
ok("ECO-109 Extra 2 filters all categories or the ones with a limit", n1 == 14 and n2 == 3 and okRows and state.filter == 1, n2)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Loan
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
local farm = S.farm()
local interest = 0
for i = 0, 4 do interest = interest + (S.day(i).loanInterest or 0) end
local view = S.build("loan")
local rows, n = S.rows(view)
local g = rows.game
ok("ECO-120 the game's loan: amount, share of the maximum, interest of the kept days, what it still lends", n == 1
   and g.cells.amount.text == FarmOps.formatMoney(farm.loan) and g.cells.used.text == FarmOps.formatPercent(farm.loan / farm.loanMax)
   and g.cells.interest.text == FarmOps.formatMoney(math.abs(interest)) and g.cells.left == T("eco_loanLeft", FarmOps.formatMoney(farm.loanMax - farm.loan)))
local balance = FarmOps.getBalance()
local assets = FOEconomy.getAssets().total
local k = view.kpis
ok("ECO-122 the tiles: total loan, credit left, today's interest, the kept days' interest, debt share",
   k[1].value == FarmOps.formatMoney(farm.loan) and k[2].value == FarmOps.formatMoney(farm.loanMax - farm.loan)
   and k[3].value == FarmOps.formatMoney(math.abs(S.day(0).loanInterest)) and k[4].value == FarmOps.formatMoney(math.abs(interest))
   and k[5].value == FarmOps.formatPercent(farm.loan / (balance + assets)), k[5].value)
S.els()
view = S.build("loan")
rows, n = S.rows(view)
ok("ECO-120 each Enhanced Loan System loan: rest, rate, months left or paid off", n == 3 and rows.els1.cells.amount.text == FarmOps.formatMoney(60000)
   and rows.els1.cells.rate == "3.00 %" and rows.els1.cells.left == T("eco_monthsLeft", 24) and rows.els2.cells.left == T("eco_elsPaidOff")
   and rows.els2.dim == true)
ok("ECO-121 with the Enhanced Loan System the credit line shows no available figure", rows.game.cells.left == "-"
   and view.kpis[2].value == "-" and view.kpis[2].sub == T("eco_kpiCreditEls"))
ok("ECO-122 the total loan includes the Enhanced Loan System's", view.kpis[1].value == FarmOps.formatMoney(farm.loan + 60000))
""")

# ---------------------------------------------------------------------------------------------------------------------
# Assets
# ---------------------------------------------------------------------------------------------------------------------

spec_eco(r"""
local assets = FOEconomy.getAssets()
local byKey = {}
for _, item in ipairs(assets.items) do byKey[item.key] = item end
local machines, mCount, wrong = 0, 0, {}
for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
    local owned = v.getSellPrice ~= nil and v:getOwnerFarmId() == 1 and v.spec_pallet == nil and (v.propertyState == nil or v.propertyState == VehiclePropertyState.OWNED)
    local item = v.getUniqueId ~= nil and byKey["v" .. tostring(v:getUniqueId())] or nil
    if owned then
        machines = machines + v:getSellPrice()
        mCount = mCount + 1
        if item == nil or not S.near(item.value, v:getSellPrice(), 0.01) then wrong[#wrong + 1] = v:getUniqueId() end
    elseif item ~= nil then
        wrong[#wrong + 1] = v:getUniqueId()
    end
end
ok("ECO-140 own machines at their sell price (not leased, contract machines or pallets)", #wrong == 0 and S.near(assets.machines, machines, 0.01)
   and assets.counts.machines == mCount, table.concat(wrong, ","))
local land = 0
for _, f in ipairs(g_farmlandManager:getFarmlands()) do if g_farmlandManager:getFarmlandOwner(f.id) == 1 then land = land + f.price end end
ok("ECO-140 farmland at its price", S.near(assets.land, land, 0.01) and land > 0)
ok("ECO-140 buildings at their sell value", byKey["bfakeShed1"] ~= nil and byKey["bfakeShed1"].value == 61200)
local stock, noBuyer = 0, nil
for ft, liters in pairs(FOStorage.getTotals()) do
    local price = FOMarket.getBestPrice(ft)
    if liters > 0 and price ~= nil then stock = stock + liters * price elseif liters > 0 then noBuyer = ft end
end
ok("ECO-140 stock at the best price", S.near(assets.stock, stock, 0.01))
ok("ECO-141 goods nobody buys add no stock value", noBuyer ~= nil and byKey["s" .. noBuyer] == nil)
-- filter
local state = {}
local groups = {}
for i = 1, 5 do
    local view, c = S.build("assets", state)
    local g = {}
    for _, row in ipairs(view.rows) do g[row.cells.group.text] = true end
    local list = {}
    for k in pairs(g) do list[#list + 1] = k end
    groups[#groups + 1] = #list
    view.tabAction.run(c)
end
ok("ECO-142 Extra 2 filters all, machines, land, buildings, stock", groups[1] == 4 and groups[2] == 1 and groups[3] == 1 and groups[4] == 1
   and groups[5] == 1 and state.group == 1, table.concat(groups, ","))
local onlyLand = S.build("assets", {group = 3})
local landOnly = #onlyLand.rows > 0
for _, row in ipairs(onlyLand.rows) do if row.cells.group.text ~= T("eco_group_land") then landOnly = false end end
ok("ECO-142 the land filter shows only land", landOnly)
local view = S.build("assets")
local k = view.kpis
local loan = FOEconomy.getLoan().total
ok("ECO-143 the net worth with balance and loans", k[1].value == FarmOps.formatMoney(FarmOps.getBalance() + assets.total - loan, true)
   and k[1].sub == T("eco_kpiNetWorthSub", FarmOps.formatMoney(FarmOps.getBalance(), true), FarmOps.formatMoney(loan, true)))
ok("ECO-143 each group's value and count", k[2].value == FarmOps.formatMoney(assets.machines, true) and k[2].sub == T("eco_kpiCount", assets.counts.machines)
   and k[3].value == FarmOps.formatMoney(assets.land, true) and k[4].sub == T("eco_kpiCount", assets.counts.buildings)
   and k[5].value == FarmOps.formatMoney(assets.stock, true))
""")

spec_eco(r"""
local view = S.build("assets")
local assets = FOEconomy.getAssets()
local function find(group)
    for _, item in ipairs(assets.items) do if item.group == group then return item end end
end
local function opened(d)
    local c = S.ctx()
    for _, a in ipairs(d.actions) do a.run(nil, c) end
    return c.opened
end
local m = find("machines")
local d = view.detail({key = m.key})
ok("ECO-144 value and share of assets", S.line(d, T("eco_value")).value == FarmOps.formatMoney(m.value)
   and S.line(d, T("eco_shareAssets")).value == FarmOps.formatPercent(m.value / assets.total))
ok("ECO-144 a machine: bought price, value kept, age", S.line(d, T("eco_bought")).value == FarmOps.formatMoney(m.price)
   and S.line(d, T("eco_valueKept")).value == FarmOps.formatPercent(m.value / m.price) and S.line(d, T("eco_age")) ~= nil)
local o = opened(d)
ok("ECO-144 a machine opens Machines", #o == 1 and o[1][1] == "machines")
local l = find("land")
d = view.detail({key = l.key})
o = opened(d)
ok("ECO-144 land: area and price per ha; it opens Fields", S.line(d, T("eco_area")) ~= nil
   and S.line(d, T("eco_pricePerHa")).value == T("ui_perHa", FarmOps.formatMoney(l.value / l.area)) and o[1][1] == "fields")
d = view.detail({key = "bfakeShed1"})
ok("ECO-144 a building: upkeep", S.line(d, T("eco_upkeep")).value == FarmOps.formatMoney(42) and #d.actions == 0)
local s = find("stock")
d = view.detail({key = s.key})
o = opened(d)
ok("ECO-144 stock: amount, best price and where to sell; it opens Market > Deals and Storage",
   S.line(d, T("eco_amount")).value == FarmOps.formatVolume(s.liters) and S.line(d, T("eco_bestPrice")).value == FarmOps.formatPrice(s.pricePerLiter)
   and S.line(d, T("eco_sellAt")).value == FOMarket.getBestStation(s.fillTypeIndex).name and #o == 2 and o[1][1] == "market"
   and o[1][2] == "deals" and o[1][3] == s.fillTypeIndex and o[2][1] == "storage")
""")
