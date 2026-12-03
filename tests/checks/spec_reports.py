# Spec checks of Reports (docs/specs/reports.md): the briefing's tiles, the year review (year button, colors, "so
# far"), the five parts of farm health (on stubbed readers), the field map (legend, card, last field work, tiles) and
# the field ranking. Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT). Whatever a
# check stubs it puts back.

lua.execute(r"""
SRP = {}
function SRP.open(tab, state)
    FOData.invalidate()
    FOScreen.open("reports", tab)
    local s = FOScreen.instance
    for k, v in pairs(state or {}) do s.ctx.state[k] = v end
    s:rebuild(false)
    return s
end
function SRP.row(s, key)
    for _, r in ipairs(s.view.rows or {}) do if tostring(r.key) == tostring(key) then return r end end
end
function SRP.line(detail, label)
    for _, l in ipairs(detail.lines or {}) do if l.label == label then return l end end
end
function SRP.stub(t, name, fn)
    SRP.saved = SRP.saved or {}
    table.insert(SRP.saved, {t = t, name = name, fn = t[name]})
    t[name] = fn
    FOData.invalidate()
end
function SRP.unstub()
    for i = #(SRP.saved or {}), 1, -1 do
        local s = SRP.saved[i]
        s.t[s.name] = s.fn
    end
    SRP.saved = {}
    FOData.invalidate()
end
function SRP.part(id)
    for _, p in ipairs(FOReports.computeHealth(1).parts) do if p.id == id then return p.score end end
    return nil
end
""")

T = lambda key, *args: lua.eval("FarmOps.text")(key, *args)
NOW = lua.eval("FarmOps.now().year")

# ---------------------------------------------------------------------------------------------------------------------
# Briefing tiles
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local R = FOReports
    local out = {}
    local hour = tonumber(FOSettings.get("repBriefingHour")) or 6
    local today = FarmOps.now().monotonicDay
    local function tiles(back)
        local s = SRP.open("briefing", {back = back})
        local b = R.getBriefing(today - back)
        local k = s.view.kpis
        local money = R.findItem(b, "money")
        local liters, crops = 0, 0
        for _, item in ipairs(b.items) do if item.k == "harvest" then liters, crops = liters + (item.liters or 0), crops + 1 end end
        local jobs = R.findItem(b, "jobs")
        local w = R.weatherOf(R.findItem(b, "weather"))
        local labels = k[1].label .. "|" .. k[2].label .. "|" .. k[3].label .. "|" .. k[4].label .. "|" .. k[5].label
        local want = FarmOps.text("rep_kpiYesterday") .. "|" .. FarmOps.text("rep_kpiHarvested") .. "|" .. FarmOps.text("rep_kpiJobs")
            .. "|" .. FarmOps.text("rep_kpiWeather") .. "|" .. FarmOps.text("rep_kpiDay")
        local values = {
            labels == want,
            k[1].value == (money ~= nil and FarmOps.formatSignedMoney((money.inc or 0) + (money.exp or 0)) or "-"),
            k[2].value == (liters > 0 and FarmOps.formatVolumeShort(liters) or "-"),
            k[2].sub == (crops > 0 and FarmOps.text("rep_kpiCrops", crops) or FarmOps.text("rep_kpiNoHarvest")),
            k[3].value == (jobs ~= nil and tostring(jobs.n or 0) or "-"),
            k[4].value == (w ~= nil and R.weatherHeadline(w) or "-"),
        }
        for i, v in ipairs(values) do values[i] = tostring(v) end
        return {ok = table.concat(values, ","), day = k[5].value, sub = k[5].sub, money = money ~= nil, liters = liters, jobs = jobs ~= nil,
                stored = b.stored == true, live = b.live == true, sent = b.sentHour}
    end
    -- today before the briefing went out (not kept on this PC yet), a kept day, a day this PC missed
    local keep = FOReports.briefings[today]
    FOReports.briefings[today] = nil
    out.today = tiles(0)
    FOReports.briefings[today] = keep
    out.kept = tiles(1)
    out.logs = tiles(3)
    out.hour = hour
    SRP.open("briefing", {back = 0})
    return out
end)()""")
check(r.today.ok == "true,true,true,true,true,true" and r.today.money and r.today.liters > 0 and r.today.jobs,
      "REP-010 the tiles show yesterday's result, the harvest, today's field jobs and the weather", r.today.ok)
clock = lua.eval("FOReports.clock")
check(r.today.live and r.today.day == T("rep_today") and r.today.sub == T("rep_kpiAt", clock(r.hour))
      and r.kept.stored and r.kept.sub == T("rep_kpiSent", clock(r.kept.sent or r.hour)) and r.kept.ok.startswith("true")
      and not r.logs.stored and r.logs.sub == T("rep_kpiLogsOnly"),
      "REP-010 the day tile: when it was sent, or logs only", f"{r.today.sub} / {r.kept.sub} / {r.logs.sub}")

# ---------------------------------------------------------------------------------------------------------------------
# Year review
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local now = FarmOps.now()
    local out = {years = table.concat(FOReports.getYears(), ",")}
    local s = SRP.open("review", {yearIndex = 1, chart = false})
    local seq = {s.view.tabAction.text}
    for i = 1, 2 do
        s.view.tabAction.run(s.ctx)
        s:rebuild(false)
        seq[#seq + 1] = s.view.tabAction.text .. ":" .. s.view.columns[3].title
    end
    out.seq = table.concat(seq, "|")
    -- the current year is always there (no log knows it)
    SRP.stub(FOMoneyLog, "getMonths", function() return {{year = 1, period = 2, income = 1, expenses = 0, net = 1}} end)
    SRP.stub(FOHarvestLog, "collect", function() return {} end)
    SRP.stub(FOSnapshots, "getAnimals", function() return {} end)
    out.onlyOld = table.concat(FOReports.getYears(), ",")
    SRP.unstub()
    -- "so far": the running year's column, and its money card against the year before up to this month
    s = SRP.open("review", {yearIndex = 1, chart = false})
    out.soFar = s.view.columns[3].title
    local d = s.view.detail(SRP.row(s, "money_income"), s.ctx)
    local inc, exp = 0, 0
    for _, m in ipairs(FOMoneyLog.getMonths()) do
        if m.year == now.year - 1 and m.period <= now.period then inc, exp = inc + m.income, exp + m.expenses end
    end
    local header = SRP.line(d, FarmOps.text("rep_sameMonths", FarmOps.text("ui_year", now.year - 1)))
    local lines = {}
    local after = false
    for _, l in ipairs(d.lines) do
        if after then lines[#lines + 1] = l.label .. "=" .. l.value end
        if l == header then after = true end
    end
    out.same = header ~= nil and header.header == true
    out.sameLines = table.concat(lines, "|") == FarmOps.text("rep_income") .. "=" .. FarmOps.formatMoney(inc) .. "|"
        .. FarmOps.text("rep_expenses") .. "=" .. FarmOps.formatMoney(math.abs(exp)) .. "|" .. FarmOps.text("rep_result") .. "="
        .. FarmOps.formatSignedMoney(inc + exp)
    out.thisLabel = d.lines[1].label
    -- a finished year: no "so far"
    s = SRP.open("review", {yearIndex = 2, chart = false})
    d = s.view.detail(SRP.row(s, "money_income"), s.ctx)
    out.pastTitle = s.view.columns[3].title
    out.pastSame = SRP.line(d, FarmOps.text("rep_sameMonths", FarmOps.text("rep_yearBefore"))) == nil and d.lines[1].label == FarmOps.text("ui_year", now.year - 1)
    SRP.open("review", {yearIndex = 1})
    return out
end)()""")
check(r.years == f"{NOW},{NOW - 1}",
      "REP-021 the years the logs know, newest first", str(r.years))
check(r.onlyOld == f"{NOW},{NOW - 1}", "REP-021 the current year is always there", str(r.onlyOld))
want_seq = "|".join([T("rep_yearButton", NOW), f"{T('rep_yearButton', NOW - 1)}:{T('ui_year', NOW - 1)}",
                     f"{T('rep_yearButton', NOW)}:{T('rep_colYearSoFar', NOW)}"])
check(r.seq == want_seq, "REP-021 Extra 2 picks the year, newest first, and back", str(r.seq))
check(r.soFar == T("rep_colYearSoFar", NOW) and r.thisLabel == T("rep_colYearSoFar", NOW) and r.same and r.sameLines,
      "REP-023 a running year is labeled so far; its money card compares with the year before up to the same month",
      f"{r.soFar} {r.same} {r.sameLines}")
check(r.pastTitle == T("ui_year", NOW - 1) and r.pastSame, "REP-023 a finished year is not labeled so far", str(r.pastTitle))

# REP-022: the colors of the changes (made-up years: everything rose against the year before)
r = lua.eval(r"""(function()
    local function year(y, k)
        local m = {income = 1000 * k, expenses = -800 * k, net = 200 * k, months = {}, count = 3, missions = 100 * k, missionCount = 2 * k,
                   best = {period = 1, net = 300 * k}, worst = {period = 2, net = -100 * k}}
        return {year = y, current = false, money = m,
                harvest = {crops = {{name = "WHEAT", title = "Wheat", liters = 1000 * k, ha = 10, perHa = 100 * k, fields = 1}}, liters = 1000 * k,
                           ha = 10, seasons = 1, bestField = {fieldId = 1, ratio = 0.8 * k}, worstField = {fieldId = 2, ratio = 0.5 * k}},
                animals = {start = 10 * k, finish = 12 * k, births = 3 * k, losses = 2 * k},
                production = {made = 500 * k, profit = 100 * k},
                machines = {hours = 50 * k, repairs = 2 * k, repairCost = 1000 * k, value = 10000 * k}}
    end
    SRP.stub(FOReports, "getYearReview", function(y) return y == 5 and year(5, 2) or year(4, 1) end)
    SRP.stub(FOReports, "getYears", function() return {5} end)
    local s = SRP.open("review", {yearIndex = 1, chart = false})
    local out = {}
    for _, row in ipairs(s.view.rows) do
        local c = row.cells.change
        out[#out + 1] = row.key .. "=" .. tostring(type(c) == "table" and c.color or c)
    end
    SRP.unstub()
    SRP.open("review", {yearIndex = 1})
    return table.concat(out, ",")
end)()""")
colors = dict(x.split("=") for x in str(r).split(","))
good_up = ["money_income", "money_result", "money_best", "harvest_crop_WHEAT", "harvest_bestField", "harvest_worstField",
           "animals_start", "animals_finish", "animals_births", "production_made", "production_profit", "machines_hours", "machines_value",
           "contracts_count", "contracts_earnings"]
bad_up = ["money_expenses", "animals_losses", "machines_repairs", "money_worst"]  # (the worst month fell)
check(all(colors.get(k) == "good" for k in good_up) and all(colors.get(k) == "bad" for k in bad_up),
      "REP-022 changes are colored good or bad; a rise of costs, losses and repairs is bad", str(r))

# ---------------------------------------------------------------------------------------------------------------------
# Farm health: the parts, on stubbed readers
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local out = {}
    local W = FOCrops.byName("WHEAT")
    local last = {index = 991, name = "LASTMONTH", title = "Last month", group = "other"}
    local more = {index = 992, name = "MOREMONTHS", title = "More months", group = "other"}
    local p = FarmOps.now().period
    SRP.stub(FOCrops, "getHarvest", function(crop)
        if crop == last then return {[p - 1] = true, [p] = true} end
        if crop == more then return {[p] = true, [p + 1] = true} end
        return nil
    end)
    local function f(id, ha, needs, extra)
        local info = {id = id, number = id, name = tostring(id), areaHa = ha, ownerFarmId = 1, isOwn = true, needs = {}}
        for _, k in ipairs(needs) do info.needs[#info.needs + 1] = {key = k} end
        for k, v in pairs(extra or {}) do info[k] = v end
        return info
    end
    local fields = {f(1, 10, {"lime"}), f(2, 30, {"harvest"}, {growthKind = "ready", crop = last}),
                    f(3, 20, {"harvest"}, {growthKind = "ready", crop = more}), f(4, 40, {"sow", "plow"}),
                    f(5, 5, {"weed"}), f(6, 5, {"clear"}), f(7, 5, {"fertilize"}), f(8, 5, {"mow"}, {growthKind = "growing", crop = last}),
                    f(9, 50, {"lime"}, {ownerFarmId = 2, isOwn = false})}
    SRP.stub(FOFields, "getAll", function() return fields end)
    SRP.stub(FOFields, "computeNeeds", function(info) return info.needs end)
    out.fields = SRP.part("fields")
    SRP.unstub()
    -- animals: per building productivity 50 %, food 7 days 30 %, water 3 days 20 %
    SRP.stub(FOStorage, "getStockOut", function() return {} end)
    SRP.stub(FOAnimals, "getBarns", function() return {
        {name = "A", key = "a", count = 10, productivity = 0.8, food = {days = 3.5, fillLevels = {}}, water = {days = 1.5}},
        {name = "B", key = "b", count = 5, productivity = 1, food = {days = 10, fillLevels = {}}, water = {automatic = true}},
        {name = "C", key = "c", count = 0, productivity = 0, food = {days = 0, fillLevels = {}}},
        {name = "D", key = "d", count = 3, productivity = 0.5}} end)
    out.animals = SRP.part("animals")
    SRP.unstub()
    -- machines: damage 70 % (full to 10 %, nothing from 60 %), fuel 30 % (full from 20 %)
    SRP.stub(FOFleet, "getAll", function() return {
        {name = "T1", key = "t1", damage = 0.05, fuel = 0.5, isMotorized = true},
        {name = "T2", key = "t2", damage = 0.35, fuel = 0.1, isMotorized = true},
        {name = "Trailer", key = "tr", damage = 0.6, isMotorized = false},
        {name = "T3", key = "t3", damage = 0.7, fuel = 0.25, isMotorized = true}} end)
    out.machines = SRP.part("machines")
    SRP.unstub()
    -- storage: 100 - 25 out - 20 within the stock-out days - 8 within a week - 15 full silo - 5 nearly full
    SRP.stub(FOStorage, "outDays", function() return 3 end)
    SRP.stub(FOStorage, "getStockOut", function() return {
        {title = "A", key = "a", drain = 10, stock = 0}, {title = "B", key = "b", drain = 5, stock = 100, days = 2},
        {title = "C", key = "c", drain = 5, stock = 100, days = 5}, {title = "D", key = "d", drain = 5, stock = 100, days = 10},
        {title = "E", key = "e", drain = 0, stock = 0}} end)
    SRP.stub(FOStorage, "isSilo", function(loc) return loc.silo == true end)
    SRP.stub(FOStorage, "collect", function() return {locations = {
        {name = "S1", key = "s1", silo = true, capacity = 100, fullest = 0.97}, {name = "S2", key = "s2", silo = true, capacity = 100, fullest = 0.9},
        {name = "S3", key = "s3", silo = true, capacity = 100, fullest = 0.5}, {name = "Shed", key = "sh", silo = false, capacity = 100, fullest = 1}}} end)
    out.storage = SRP.part("storage")
    out.fullShare = FOStorage.FULL_SHARE
    SRP.unstub()
    -- finances: cash buffer 60 % (3 months of running costs), trend 40 %
    local money = farms[1].money
    local function finances(balance, lowest, income, expenses)
        farms[1].money = balance
        SRP.stub(FOEconomy, "getForecast", function() return {monthly = {costs = -10000}, lowest = {balance = lowest, index = 1}, months = {{period = 3}}} end)
        SRP.stub(FOMoneyLog, "averageMonthly", function()
            if income == nil then return nil end
            return {months = 3, areas = {fields = {income = income, expenses = expenses}, investments = {income = 0, expenses = -50000}}}
        end)
        local score = SRP.part("finances")
        SRP.unstub()
        return string.format("%.2f", score)
    end
    out.fin = {finances(15000, 5000, 10000, -9000), finances(15000, -100, 10000, -9000), finances(15000, 5000, 10000, -11000),
               finances(15000, 5000, 10000, -12000), finances(15000, 5000, 10000, -8000), finances(45000, 5000, 10000, -9000),
               finances(15000, 5000, nil, nil)}
    out.fin = table.concat(out.fin, ",")
    farms[1].money = money
    FOData.invalidate()
    return out
end)()""")
# 120 ha: lime 10, harvest in its last month 30, weeds 5, a withered crop 5, fertilizer 5 are urgent: 65 of 120 ha free
check(abs(r.fields - 65 / 120 * 100) < 1e-6,
      "REP-041 fields: the share of the own area without an urgent job (lime, fertilizer, weeds, withered, ripe in its last month)", str(r.fields))
# A: 0.5 x 0.8 + 0.3 x 0.5 + 0.2 x 0.5 = 65; B: 100; D: productivity only, 50
check(abs(r.animals - (65 + 100 + 50) / 3) < 1e-6, "REP-042 animals: per building productivity 50 %, food 7 days 30 %, water 3 days 20 %",
      str(r.animals))
# T1 100 %, T2 0.7 x 0.5 + 0.3 x 0.5 = 50 %, a trailer at 60 % damage 0, T3 0.7 x 0 + 0.3 x 1 = 30 %
check(abs(r.machines - 45) < 1e-6, "REP-043 machines: damage 70 % (full to 10 %, nothing from 60 %), fuel 30 % (full from 20 %)", str(r.machines))
check(r.fullShare <= 0.97 and r.fullShare > 0.9 and abs(r.storage - 27) < 1e-6,
      "REP-044 storage: 100 less 25 per good out, 20 within the stock-out days, 8 within a week, 15 per full and 5 per nearly full silo",
      str(r.storage))
fin = [float(x) for x in str(r.fin).split(",")]
# balance 15,000 = 1.5 months of 10,000 costs: buffer 50; result +1,000 on 10,000 income: trend 75
want_fin = [50 * 0.6 + 75 * 0.4, 25 * 0.6 + 75 * 0.4, 50 * 0.6 + (50 - 1000 / 11000 * 250) * 0.4, 50 * 0.6 + (50 - 2000 / 12000 * 250) * 0.4,
            50 * 0.6 + 100 * 0.4, 100 * 0.6 + 75 * 0.4, 50.0]
check(all(abs(a - b) < 0.01 for a, b in zip(fin, want_fin)),
      "REP-045 finances: cash buffer 60 % (3 months = full, at most 25 when the forecast dips below zero), result trend 40 %",
      f"{fin} vs {want_fin}")

# ---------------------------------------------------------------------------------------------------------------------
# Field map
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local results = FOReports.getFieldResults()
    local today = FarmOps.now().monotonicDay
    local dpp = FarmOps.now().daysPerPeriod
    local own = FOFields.getOwn()
    local out = {}
    local P = FarmOps.formatPercent
    local function counts(metric)
        local values = {}
        for i, info in ipairs(own) do
            local r = results[info.id]
            local v
            if metric == 1 then v = r and r.last and r.last.season.ratio
            elseif metric == 2 then v = r and r.last and r.last.value and r.last.value.profit
            else v = r and r.lastWork and math.max(today - r.lastWork.day, 0) end
            values[i] = v
        end
        return values
    end
    -- yield: under 70 %, 70-90, 90-110, over 110, no data
    local y = {0, 0, 0, 0, 0}
    local yv = counts(1)
    for i = 1, #own do
        local v = yv[i]
        if v == nil then y[5] = y[5] + 1 elseif v < 0.7 then y[1] = y[1] + 1 elseif v < 0.9 then y[2] = y[2] + 1
        elseif v < 1.1 then y[3] = y[3] + 1 else y[4] = y[4] + 1 end
    end
    local T = FarmOps.text
    out.wantYield = table.concat({T("rep_legCount", T("rep_legBelow", P(0.7)), y[1]), T("rep_legCount", T("rep_legRange", P(0.7), P(0.9)), y[2]),
        T("rep_legCount", T("rep_legRange", P(0.9), P(1.1)), y[3]), T("rep_legCount", T("rep_legAbove", P(1.1)), y[4]),
        T("rep_legCount", T("rep_legNoHarvest"), y[5])}, "|")
    -- profit: a loss, then thirds of the best profit
    local best, pv = 0, counts(2)
    for _, v in pairs(pv) do best = math.max(best, v) end
    local pc = {0, 0, 0, 0, 0}
    local n = 0
    for i = 1, #own do
        local v = pv[i]
        if v == nil then pc[5] = pc[5] + 1 elseif v < 0 then pc[1] = pc[1] + 1 elseif v < best / 3 then pc[2] = pc[2] + 1
        elseif v < best * 2 / 3 then pc[3] = pc[3] + 1 else pc[4] = pc[4] + 1 end
    end
    local M = function(v) return FarmOps.formatMoney(FarmOps.round(v, -1)) end
    out.wantProfit = table.concat({T("rep_legCount", T("rep_legLoss"), pc[1]), T("rep_legCount", T("rep_legMoney", M(0), M(best / 3)), pc[2]),
        T("rep_legCount", T("rep_legMoney", M(best / 3), M(best * 2 / 3)), pc[3]), T("rep_legCount", T("rep_legMoneyAbove", M(best * 2 / 3)), pc[4]),
        T("rep_legCount", T("rep_legNoHarvest"), pc[5])}, "|")
    -- days: up to a month, 1 to 3, 3 to 6, over 6 months
    local d = {0, 0, 0, 0, 0}
    for i = 1, #own do
        local v = counts(3)[i]
        if v == nil then d[5] = d[5] + 1 elseif v <= dpp then d[1] = d[1] + 1 elseif v <= 3 * dpp then d[2] = d[2] + 1
        elseif v <= 6 * dpp then d[3] = d[3] + 1 else d[4] = d[4] + 1 end
    end
    out.wantDays = table.concat({T("rep_legCount", T("rep_legDaysUpTo", dpp), d[1]), T("rep_legCount", T("rep_legDaysRange", dpp + 1, 3 * dpp), d[2]),
        T("rep_legCount", T("rep_legDaysRange", 3 * dpp + 1, 6 * dpp), d[3]), T("rep_legCount", T("rep_legDaysOver", 6 * dpp), d[4]),
        T("rep_legCount", T("rep_legNoWork"), d[5])}, "|")
    out.spread = (y[1] > 0 and y[2] > 0 and y[3] > 0 and y[5] > 0) and (pc[1] > 0 and pc[2] > 0 and pc[4] > 0) and (d[1] > 0 and d[2] > 0)
    out.got = {}
    out.tiles = {}
    for m = 1, 3 do
        local s = SRP.open("fieldmap", {metric = m})
        local t = {}
        for _, l in ipairs(s.view.map.legend) do t[#t + 1] = l.text end
        out.got[m] = table.concat(t, "|")
        -- tiles: the metric, the average, the best and worst field, the fields with data
        local values, sum, nn, bestF, worstF = counts(m), 0, 0, nil, nil
        for i, info in ipairs(own) do
            local v = values[i]
            if v ~= nil then
                sum, nn = sum + v, nn + 1
                local better = m == 3 and -v or v
                if bestF == nil or better > bestF.b then bestF = {info = info, b = better} end
                if worstF == nil or better < worstF.b then worstF = {info = info, b = better} end
            end
        end
        local k = s.view.kpis
        local avgText = m == 1 and P(sum / nn) or (m == 2 and T("ui_perHa", FarmOps.formatSignedMoney(sum / nn)) or T("rep_daysValue", FarmOps.formatNumber(sum / nn, 1)))
        out.tiles[m] = tostring(k[1].value == T("rep_metric_" .. ({"yield", "profit", "days"})[m])) .. tostring(k[2].value == avgText)
            .. tostring(k[3].value == FOFields.displayName(bestF.info)) .. tostring(k[4].value == FOFields.displayName(worstF.info))
            .. tostring(k[5].value == T("rep_ofCount", nn, #own))
    end
    out.got = table.concat(out.got, "#")
    out.tiles = table.concat(out.tiles, ",")
    -- the card of field 1 (harvests recorded) and of field 2 (none)
    local s = SRP.open("fieldmap", {metric = 1})
    local r1 = results[1]
    local last, v = r1.last.season, r1.last.value
    local c = s.view.detail(SRP.row(s, "f1"), s.ctx)
    local function L(key, ...) local l = SRP.line(c, T(key, ...)) return l and l.value end
    out.card = {L("rep_lastHarvest") == T("ui_yearShort", last.year) .. "  " .. tostring(last.title),
                L("rep_yieldPerHa") == T("ui_perHa", FarmOps.formatVolumeShort(last.perHa)), L("rep_vsBase") == P(last.ratio),
                L("rep_valueHa") == T("ui_perHa", FarmOps.formatMoney(v.revenue)), L("rep_costsAdvisor") == T("ui_perHa", FarmOps.formatMoney(v.costs)),
                L("rep_profitHa") == T("ui_perHa", FarmOps.formatSignedMoney(v.profit)),
                L("rep_avgProfit", #r1.seasons) == T("ui_perHa", FarmOps.formatSignedMoney(r1.avgProfit)),
                L("rep_lastWork") == tostring(r1.lastWork.text)}
    for i, x in ipairs(out.card) do out.card[i] = tostring(x) end
    out.card = table.concat(out.card, ",")
    local c2 = s.view.detail(SRP.row(s, "f2"), s.ctx)
    out.card2 = tostring(SRP.line(c2, T("rep_lastHarvest")).value == T("rep_noRecord")) .. tostring(SRP.line(c2, T("rep_lastWork")).value == T("rep_noRecord"))
    s.ctx.state.metric = 1
    return out
end)()""")
got = str(r.got).split("#")
check(r.spread and got[0] == r.wantYield, "REP-061 the yield legend: under 70 %, 70-90 %, 90-110 %, over 110 % and no data, with the counts",
      f"{got[0]} / {r.wantYield}")
check(got[1] == r.wantProfit, "REP-061 the profit legend: a loss, then thirds of the best profit", f"{got[1]} / {r.wantProfit}")
check(got[2] == r.wantDays, "REP-061 the days legend: up to 1 month, 1 to 3, 3 to 6, over 6 months", f"{got[2]} / {r.wantDays}")
check(r.tiles == ",".join(["true" * 5] * 3), "REP-065 tiles: the metric, the average, the best and worst field, the fields with data", r.tiles)
check(r.card == ",".join(["true"] * 8) and r.card2 == "truetrue",
      "REP-063 the card: last harvest (yield, against base, value, costs, profit per ha), average profit, last field work", f"{r.card} {r.card2}")

# REP-064: the last field work is the newest of the field history, the treatment plan and the harvest log
r = lua.eval(r"""(function()
    local info = {id = 77, areaHa = 1}
    local out = {}
    local function run(hist, done, harvest)
        SRP.stub(FOHistory, "getFieldEvents", function(id) return id == 77 and hist or {} end)
        SRP.stub(FOTreatments, "getDone", function() return done end)
        local w = FOReports.lastFieldWork(info, {["77"] = harvest})
        SRP.unstub()
        return w ~= nil and (w.day .. ":" .. tostring(w.text)) or "nil"
    end
    out[1] = run({{day = 10, text = "Sown"}}, {{fieldId = 77, work = "lime", changedDay = 20}}, {day = 15})
    out[2] = run({{day = 10, text = "Sown"}}, {{fieldId = 77, work = "lime", changedDay = 5}}, {day = 15})
    out[3] = run({{day = 10, text = "Sown"}}, {{fieldId = 77, work = "lime", changedDay = 5}}, {day = 15, byproduct = true})
    out[4] = run({{day = 30, text = "Sown"}}, {{fieldId = 77, work = "lime", changedDay = 20}}, {day = 15})
    out[5] = run({}, {{fieldId = 78, work = "lime", changedDay = 20}}, nil)
    return table.concat(out, "|")
end)()""")
check(r == "|".join([f"20:{T('work_lime')}", f"15:{T('work_harvest')}", f"15:{T('rep_workBaled')}", "30:Sown", "nil"]),
      "REP-064 the last field work is the newest of this PC's field history, the treatment plan and the harvest log", str(r))

# ---------------------------------------------------------------------------------------------------------------------
# Field ranking
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local s = SRP.open("ranking")
    local results = FOReports.getFieldResults()
    local stats = FOHarvestLog.getFieldStats()
    local out = {}
    local order, dims, seenNone, ok = {}, {}, false, true
    local prev = nil
    for _, row in ipairs(s.rows) do
        local id = string.sub(row.key, 2)
        local r = results[tonumber(id) or id]
        order[#order + 1] = id
        if r.avgProfit == nil then
            seenNone = true
            if not row.dim then ok = false end
        else
            if seenNone or row.dim then ok = false end
            if prev ~= nil and r.avgProfit > prev then ok = false end
            prev = r.avgProfit
        end
    end
    out.order, out.ok, out.none = table.concat(order, ","), ok, seenNone
    -- trend and best crop, worked out here from the recorded seasons
    local trends, bests, checked = 0, 0, 0
    for id, r in pairs(results) do
        local st = stats[id]
        if st ~= nil and #st.seasons > 0 then
            checked = checked + 1
            local seasons = st.seasons
            local sum, m = 0, 0
            for i = 2, #seasons do if seasons[i].ratio ~= nil then sum, m = sum + seasons[i].ratio, m + 1 end end
            local want = m > 0 and seasons[1].ratio - sum / m or nil
            if (want == nil and r.trend == nil) or (want ~= nil and r.trend ~= nil and math.abs(want - r.trend) < 1e-9) then trends = trends + 1 end
            local byCrop = {}
            for _, e in ipairs(r.seasons) do
                local c = byCrop[e.season.cropName] or {sum = 0, n = 0}
                c.sum, c.n = c.sum + e.value.profit, c.n + 1
                byCrop[e.season.cropName] = c
            end
            local bestName, bestAvg = nil, nil
            for name, c in pairs(byCrop) do if bestAvg == nil or c.sum / c.n > bestAvg then bestName, bestAvg = name, c.sum / c.n end end
            if r.bestCrop ~= nil and r.bestCrop.name == bestName and math.abs(r.bestCrop.avg - bestAvg) < 1e-9 then bests = bests + 1 end
            local row = SRP.row(s, "f" .. tostring(id))
            local cellOk = row.cells.best == FarmOps.text("rep_cropProfit", tostring(r.bestCrop.title), FarmOps.formatSignedMoney(r.bestCrop.avg))
            if r.trend ~= nil then
                cellOk = cellOk and row.cells.trend.text == (r.trend >= 0 and "+" or "-") .. FarmOps.formatPercent(math.abs(r.trend))
            end
            if not cellOk then bests = bests - 100 end
        end
    end
    out.trends, out.bests, out.checked = trends, bests, checked
    out.mixed = results[4] ~= nil and results[4].bestCrop ~= nil and results[4].bestCrop.name
    -- tiles: best and worst field, the farm average, the seasons, where the costs come from
    local first, last, sum, n, seasons, with = nil, nil, 0, 0, 0, 0
    for _, row in ipairs(s.rows) do
        local id = string.sub(row.key, 2)
        local r = results[tonumber(id) or id]
        if r.avgProfit ~= nil then first = first or r; last = r; sum, n = sum + r.avgProfit, n + 1 end
        if #r.seasons > 0 then seasons, with = seasons + #r.seasons, with + 1 end
    end
    local k = s.view.kpis
    local T = FarmOps.text
    out.tiles = tostring(k[1].value == FOFields.displayName(first.info)) .. tostring(k[2].value == FOFields.displayName(last.info))
        .. tostring(k[3].value == T("ui_perHa", FarmOps.formatSignedMoney(sum / n))) .. tostring(k[4].value == tostring(seasons))
        .. tostring(k[4].sub == T("rep_kpiSeasonsSub", with, #FOFields.getOwn())) .. tostring(k[5].value == T("rep_costsFromAdvisor"))
    SRP.stub(FOAdvisor, "getCropCosts", nil)
    s = SRP.open("ranking")
    out.ownCosts = s.view.kpis[5].value == T("rep_costsOwnEstimate")
    SRP.unstub()
    return out
end)()""")
check(r.ok and r.none, "REP-080 the ranking lists the own fields by average profit per ha, best first; fields without records last, dimmed",
      str(r.order))
check(r.checked > 2 and r.trends == r.checked, "REP-083 the yield trend = the last harvest's yield against the base minus the average before",
      f"{r.trends}/{r.checked}")
check(r.checked > 2 and r.bests == r.checked and r.mixed == "SUGARBEET",
      "REP-084 the best crop is the crop with the best average profit on that field", f"{r.bests}/{r.checked} {r.mixed}")
check(r.tiles == "true" * 6 and r.ownCosts, "REP-085 tiles: best and worst field, the farm average, the seasons, where the costs come from",
      f"{r.tiles} {r.ownCosts}")
lua.execute("FOData.invalidate()")

# ---------------------------------------------------------------------------------------------------------------------
# Briefing: the day button, the parts and their limits, the headline, the weather, the hour, the days kept
# ---------------------------------------------------------------------------------------------------------------------

# REP-001: Extra 2 steps one day back, and after 7 days back to today
r = lua.eval(r"""(function()
    local today = FarmOps.now().monotonicDay
    local s = SRP.open("briefing", {back = 0})
    local seq = {tostring(s.ctx.state.back) .. "=" .. s.view.tabAction.text}
    for i = 1, 8 do
        s.view.tabAction.run(s.ctx)
        s:rebuild(false)
        seq[#seq + 1] = tostring(s.ctx.state.back) .. "=" .. s.view.tabAction.text
    end
    local want = {}
    for i, back in ipairs({0, 1, 2, 3, 4, 5, 6, 7, 0}) do
        want[i] = back .. "=" .. FarmOps.text("rep_dayButton", back == 0 and FarmOps.text("rep_today") or FOReports.dayLabel(today - back))
    end
    return {got = table.concat(seq, "|"), want = table.concat(want, "|")}
end)()""")
check(r.got == r.want, "REP-001 Extra 2 steps one day back, after 7 days back to today", f"{r.got} / {r.want}")

# REP-002: the "yesterday" part from the server's logs (stubbed logs)
r = lua.eval(r"""(function()
    local D = FarmOps.now().monotonicDay
    SRP.stub(FOMoneyLog, "getEntries", function() return {
        {day = D - 1, a = 1000, s = "harvestIncome"}, {day = D - 1, a = -300, s = "other"}, {day = D - 1, a = -5000, s = "inv"},
        {day = D - 2, a = 99, s = "other"}} end)
    SRP.stub(FOMoneyLog, "areaOf", function(s) return s == "inv" and "investments" or "other" end)
    SRP.stub(FOHarvestLog, "getEntries", function() return {
        {day = D - 1, crop = "WHEAT", liters = 100, ha = 1, fieldId = 1}, {day = D - 1, crop = "WHEAT", liters = 200, ha = 2, fieldId = 2},
        {day = D - 1, crop = "STRAW", liters = 900, ha = 3, fieldId = 2, byproduct = true}, {day = D - 1, crop = "BARLEY", liters = 50, ha = 1, fieldId = 3},
        {day = D - 2, crop = "CANOLA", liters = 999, ha = 1, fieldId = 4}} end)
    SRP.stub(FOSnapshots, "getAnimals", function() return {
        {day = D - 1, total = 10, barns = {{key = "b", kinds = {}, count = 10}}},
        {day = D, total = 8, births = 1, barns = {{key = "b", kinds = {}, count = 8}}}} end)
    SRP.stub(FOSnapshots, "getProduction", function() return {{day = D, recipes = {{}}, profit = 123, value = 456}} end)
    SRP.stub(FOFleetLog, "getDaily", function() return {
        {u = "m1", day = D - 1, dm = 0.3}, {u = "m1", day = D, dm = 0.7}, {u = "m2", day = D - 1, dm = 0.7}, {u = "m2", day = D, dm = 0.8}} end)
    SRP.stub(FOFleetLog, "getEvents", function() return {
        {k = "repair", day = D - 1, nm = "Tractor", pr = 500}, {k = "repaint", day = D - 1, nm = "Trailer", pr = 200},
        {k = "repair", day = D - 2, nm = "Old", pr = 1}} end)
    SRP.stub(FOFleetLog, "getHistory", function() return {m1 = {name = "Combine"}, m2 = {name = "Other"}} end)
    local items = FOReports.yesterdayItems(D, 1)
    SRP.unstub()
    local t = {}
    for _, i in ipairs(items) do
        local v = i.k
        if i.k == "money" then v = v .. ":" .. i.inc .. ":" .. i.exp .. ":" .. i.inv
        elseif i.k == "harvest" then v = v .. ":" .. i.crop .. ":" .. i.liters .. ":" .. i.fields .. ":" .. i.ha
        elseif i.k == "animals" then v = v .. ":" .. i.born .. ":" .. i.lost .. ":" .. i.count
        elseif i.k == "production" then v = v .. ":" .. i.profit
        elseif i.k == "broke" or i.k == "repair" or i.k == "repaint" then v = v .. ":" .. i.name .. ":" .. tostring(i.price or i.dm)
        end
        t[#t + 1] = i.sec .. ":" .. v
    end
    return table.concat(t, " ")
end)()""")
check(r == "y:money:1000:-300:-5000 y:harvest:WHEAT:300:2:3 y:harvest:BARLEY:50:1:1 y:animals:1:2:8 y:production:123 "
      "y:broke:Combine:0.7 y:repair:Tractor:500 y:repaint:Trailer:200",
      "REP-002 yesterday from the logs: money (income, costs, investments), harvest per crop, births and losses, production, "
      "repairs and repaints, machines whose damage crossed the alert limit", str(r))

# REP-003: the "today" part from the live readers, with its limits
r = lua.eval(r"""(function()
    local function info(id, prio, ha) return {id = id, number = id, name = tostring(id), areaHa = ha, topNeed = {key = "lime", priority = prio}} end
    SRP.stub(FOReminders, "getReminders", function()
        local list = {}
        for i = 1, 6 do list[i] = {state = i % 2 == 0 and "due" or "overdue", text = "R" .. i, daysUntil = 0, key = "r" .. i} end
        table.insert(list, 1, {state = "later", text = "Later", daysUntil = 5, key = "later"})
        return list
    end)
    SRP.stub(FOFields, "getOwn", function() return {info(1, 1, 5), info(2, 3, 2), info(3, 3, 9), info(4, 2, 50), info(5, 1, 1),
        {id = 6, number = 6, name = "6", areaHa = 3}} end)
    SRP.stub(FOContracts, "getActive", function() return {{title = "C1", minutesLeft = 500}, {title = "C2", minutesLeft = 100},
        {title = "C3", minutesLeft = 2000}, {title = "C4", minutesLeft = 300}, {title = "C5", minutesLeft = 200}, {title = "C6", minutesLeft = 1439}} end)
    SRP.stub(FOStorage, "outDays", function() return 3 end)
    SRP.stub(FOStorage, "getStockOut", function() return {{title = "S1", days = 0.5, stock = 10}, {title = "S2", days = 1, stock = 0},
        {title = "S3", days = 2, stock = 10}, {title = "S4", days = 10, stock = 10}, {title = "S5", days = 2.5, stock = 10},
        {title = "S6", days = 1.5, stock = 10}} end)
    SRP.stub(FOAdvisor, "getAlertsReached", function()
        local list = {}
        for i = 1, 6 do list[i] = {good = "G" .. i, title = "G" .. i, price = 1, target = 1, above = true} end
        return list
    end)
    local items = FOReports.todayItems()
    SRP.unstub()
    local t = {}
    for _, i in ipairs(items) do
        local v = i.k
        if i.k == "reminder" then v = v .. ":" .. i.text
        elseif i.k == "jobs" then v = v .. ":" .. i.n
        elseif i.k == "job" then v = v .. ":" .. i.field
        elseif i.k == "contract" or i.k == "stock" or i.k == "price" then v = v .. ":" .. i.title
        end
        t[#t + 1] = i.sec .. ":" .. v
    end
    return table.concat(t, " ")
end)()""")
check(r == "t:weather t:reminder:R1 t:reminder:R2 t:reminder:R3 t:reminder:R4 t:jobs:5 t:job:Field 3 t:job:Field 2 t:job:Field 4 "
      "t:contract:C2 t:contract:C5 t:contract:C4 t:stock:S1 t:stock:S3 t:stock:S5 t:price:G1 t:price:G2 t:price:G3 t:price:G4",
      "REP-003 today: weather, reminders due (4), field jobs (count, top 3), contracts within 24 h (3), goods running out (3), "
      "price alerts (4)", str(r))

# REP-004: a day without anything from yesterday shows a quiet line; a day this PC did not keep says so
r = lua.eval(r"""(function()
    local today = FarmOps.now().monotonicDay
    SRP.stub(FOReports, "yesterdayItems", function(day) return {} end)
    local s = SRP.open("briefing", {back = 0})
    local first = s.view.rows[1]
    local quiet = first.item.k == "quiet" and first.dim == true and first.cells.what == FarmOps.text("rep_quietText")
    local noKept = true
    for _, row in ipairs(s.view.rows) do if row.item.k == "notKept" then noKept = false end end
    SRP.unstub()
    -- a day this PC did not keep (3 days back): its yesterday part and a line that says so
    s = SRP.open("briefing", {back = 3})
    local b = FOReports.getBriefing(today - 3)
    local last = s.view.rows[#s.view.rows]
    local onlyY = true
    for i = 1, #s.view.rows - 1 do if s.view.rows[i].item.sec ~= "y" then onlyY = false end end
    local out = {quiet = quiet, noKept = noKept, stored = b.stored, notKept = last.item.k == "notKept" and last.dim == true
        and last.cells.what == FarmOps.text("rep_notKeptText"), onlyY = onlyY, n = #s.view.rows}
    SRP.open("briefing", {back = 0})
    return out
end)()""")
check(r.quiet and r.noKept and r.stored is False and r.notKept and r.onlyY and r.n > 1,
      "REP-004 a quiet line without anything from yesterday; a day not kept shows only its yesterday part and says so",
      f"{r.quiet} {r.noKept} {r.stored} {r.notKept} {r.onlyY}")

# REP-005: the headline joins yesterday's result, the field jobs, reminders, price alerts and the weather
r = lua.eval(r"""(function()
    local H = FOReports.headline
    local T = FarmOps.text
    local wx = {sec = "t", k = "weather", kn = true, wx = "SUN", wet = -1, sp = 3, hv = 3, hr = 8}
    local full = H({items = {{k = "money", inc = 1000, exp = -400}, {k = "jobs", n = 3}, {k = "reminder"}, {k = "reminder"},
                             {k = "price"}, wx}})
    local one = H({items = {{k = "jobs", n = 1}, {k = "reminder"}}})
    local quiet = H({items = {{k = "jobs", n = 0}}})
    return {full = full == table.concat({T("rep_hlMoney", FarmOps.formatSignedMoney(600)), T("rep_hlJobs", 3), T("rep_hlReminders", 2),
                                         T("rep_hlPrices", 1), T("rep_wxDry")}, "  ·  "),
            one = one == T("rep_hlJob") .. "  ·  " .. T("rep_hlReminder"), quiet = quiet == T("rep_hlQuiet"), text = full}
end)()""")
check(r.full and r.one and r.quiet, "REP-005 the headline joins the result, jobs, reminders, price alerts and the weather; else a quiet day",
      str(r.text))

# REP-006: the weather line: when rain comes and the spraying and harvest windows of the day (a made-up weather)
r = lua.eval(r"""(function()
    local env = g_currentMission.environment
    local real = env.weather
    local hour = FarmOps.now().hour
    local function fake(wetFrom, windFrom)
        local nowType = wetFrom == 0 and "RAIN" or "SUN"
        return {getCurrentWeatherType = function() return nowType end, getRainFallScale = function() return 0 end,
                forecast = {getCurrentWeather = function() return {weatherType = nowType, windSpeed = windFrom == 0 and 20 or 2} end,
                            getHourlyForecast = function(_, h)
                                return {weatherType = (wetFrom ~= nil and h >= wetFrom) and "RAIN" or "SUN",
                                        windSpeed = (windFrom ~= nil and h >= windFrom) and 20 or 2} end}}
    end
    local out = {}
    env.weather = fake(5, 2)
    FOData.invalidate()
    local w = FOReports.readWeather()
    local item = FOReports.describe({k = "weather", kn = w.known, wx = w.now, wet = w.wetIn or -1, wt = w.wetType, sp = w.spray,
                                     sa = w.sprayAll, hv = w.harvest, ha = w.harvestAll, hr = w.hour})
    local T = FarmOps.text
    local C = FOReports.clock
    out.rain = w.wetIn == 5 and w.spray == 2 and w.harvest == 5 and not w.sprayAll and not w.harvestAll
        and item.text == T("rep_wxRainFrom", C(hour + 5)) .. "  ·  " .. T("rep_win_sprayUntil", C(hour + 2)) .. "  ·  "
            .. T("rep_win_harvestUntil", C(hour + 5))
    out.text = item.text
    env.weather = fake(nil, nil)
    FOData.invalidate()
    w = FOReports.readWeather()
    out.dry = w.wetIn == nil and w.sprayAll and w.harvestAll and FOReports.weatherHeadline(w) == T("rep_wxDry")
        and FOReports.windowText("spray", w.spray, w.sprayAll, w.hour) == T("rep_win_sprayAll")
    env.weather = fake(0, 0)
    FOData.invalidate()
    w = FOReports.readWeather()
    out.wet = w.wetIn == 0 and w.spray == 0 and FOReports.weatherHeadline(w) == T("rep_wxWetNow")
        and FOReports.windowText("harvest", w.harvest, w.harvestAll, w.hour) == T("rep_win_harvestNone")
    env.weather = real
    FOData.invalidate()
    return out
end)()""")
check(r.rain and r.dry and r.wet, "REP-006 the weather line tells when rain comes and the spraying and harvest windows of the day",
      f"{r.text} {r.dry} {r.wet}")

# REP-007 / REP-008 / REP-009: the hour, the days kept, a client's wait
r = lua.eval(r"""(function()
    local out = {}
    local d = FOSettings.byKey.repBriefingHour
    out.choices = table.concat(d.choices, ",") .. "=" .. tostring(d.default) .. ":" .. tostring(FOSettings.byKey.notifyBriefing.default)
    local R = FOReports
    local today = FarmOps.now().monotonicDay
    local keep = {b = R.briefings, last = R.lastBriefingDay, list = #FONotify.list}
    local function fresh()
        R.briefings = {}
        R.lastBriefingDay, R.pendingDay, R.pendingAt, R.timer = nil, nil, nil, 0
    end
    -- before the hour nothing goes out (now 08:xx; the setting at 9), at the hour it does
    fresh()
    local old = FOSettings.get("repBriefingHour")
    FOSettings.set("repBriefingHour", 9)
    R.update(5000)
    out.early = R.lastBriefingDay == nil and R.briefings[today] == nil
    FOSettings.set("repBriefingHour", 8)
    R.timer = 0
    R.update(5000)
    out.atHour = R.lastBriefingDay == today and R.briefings[today] ~= nil
    FOSettings.set("repBriefingHour", old)
    -- the day's "today" part is kept, 8 days at most, also with the notification off
    fresh()
    R.briefings[today - 7] = {day = today - 7, hour = 6, items = {}}
    R.briefings[today - 8] = {day = today - 8, hour = 6, items = {}}
    FOSettings.set("notifyBriefing", false)
    local pops = #FONotify.list
    R.sendBriefing(today)
    FOSettings.set("notifyBriefing", true)
    local onlyToday = #R.briefings[today].items > 0
    for _, item in ipairs(R.briefings[today].items) do if item.sec ~= "t" then onlyToday = false end end
    out.kept = R.briefings[today - 7] ~= nil and R.briefings[today - 8] == nil and onlyToday and #FONotify.list == pops
        and R.BRIEFING_DAYS == 8
    -- a multiplayer client waits 8 seconds for the server's newest log entries
    fresh()
    local mission = g_currentMission
    local isServer = mission.getIsServer
    mission.missionDynamicInfo.isMultiplayer = true
    mission.getIsServer = function() return false end
    local t0 = g_time
    R.update(5000)
    local waiting = R.lastBriefingDay == nil and R.pendingAt == t0 + 8000
    g_time = t0 + 7999
    R.timer = 0
    R.update(5000)
    waiting = waiting and R.lastBriefingDay == nil
    g_time = t0 + 8000
    R.timer = 0
    R.update(5000)
    out.client = waiting and R.lastBriefingDay == today
    mission.getIsServer = isServer
    mission.missionDynamicInfo.isMultiplayer = false
    -- single player: no wait
    fresh()
    R.update(5000)
    out.single = R.lastBriefingDay == today
    R.briefings, R.lastBriefingDay = keep.b, keep.last
    R.pendingDay, R.pendingAt, R.timer = nil, nil, 0
    FOData.invalidate()
    return out
end)()""")
check(r.choices == "4,5,6,7,8,9,10,12=6:true" and r.early and r.atHour,
      "REP-007 the briefing goes out at the hour of repBriefingHour (4 to 10 or 12, default 6), not before", f"{r.choices} {r.early} {r.atHour}")
check(r.kept, "REP-008 the day's today part is kept on this PC for 8 days, also with notifyBriefing off", str(r.kept))
check(r.client and r.single, "REP-009 on a client the briefing waits 8 seconds for the server's newest log entries", f"{r.client} {r.single}")

# ---------------------------------------------------------------------------------------------------------------------
# Year review: the rows, 8 crops at most, the chart by month
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local function year(y, k)
        local crops = {}
        for i = 1, 10 do crops[i] = {name = "C" .. i, title = "Crop " .. i, liters = 1000 * (11 - i) * k, ha = 1, perHa = 100 * k, fields = 1} end
        return {year = y, current = false,
                money = {income = 1000 * k, expenses = -800 * k, net = 200 * k, months = {}, count = 3, missions = 100 * k, missionCount = 2 * k,
                         best = {period = 1, net = 300 * k}, worst = {period = 2, net = -100 * k}},
                harvest = {crops = crops, liters = 1000 * k, ha = 10, seasons = 10, bestField = {fieldId = 1, ratio = 0.8 * k},
                           worstField = {fieldId = 2, ratio = 0.5 * k}},
                animals = {start = 10 * k, finish = 12 * k, births = 3 * k, losses = 2 * k}, production = {made = 500 * k, profit = 100 * k},
                machines = {hours = 50 * k, repairs = 2 * k, repairCost = 1000 * k, value = 10000 * k}}
    end
    SRP.stub(FOReports, "getYearReview", function(y) return y == 5 and year(5, 2) or year(4, 1) end)
    SRP.stub(FOReports, "getYears", function() return {5} end)
    local s = SRP.open("review", {yearIndex = 1, chart = false})
    local keys = {}
    for _, row in ipairs(s.view.rows) do keys[#keys + 1] = row.key end
    SRP.unstub()
    -- the chart: the monthly result of both years
    s = SRP.open("review", {yearIndex = 1, chart = true})
    local now = FarmOps.now()
    local cur, prev = FOReports.getYearReview(now.year), FOReports.getYearReview(now.year - 1)
    local ok, withData = #s.view.chart.bars == 12 and s.view.main == "chart", 0
    for p, bar in ipairs(s.view.chart.bars) do
        local m, pm = cur.money.months[p], prev.money.months[p]
        if bar.value ~= (m ~= nil and m.net or 0) or bar.value2 ~= (pm ~= nil and pm.net or 0) then ok = false end
        if m ~= nil or pm ~= nil then withData = withData + 1 end
    end
    SRP.open("review", {yearIndex = 1, chart = false})
    return {rowKeys = table.concat(keys, ","), chart = ok, withData = withData}
end)()""")
check(r.rowKeys == ",".join(["money_income", "money_expenses", "money_result", "money_best", "money_worst"]
                         + [f"harvest_crop_C{i}" for i in range(1, 9)]
                         + ["harvest_bestField", "harvest_worstField", "animals_start", "animals_finish", "animals_births",
                            "animals_losses", "production_made", "production_profit", "machines_hours", "machines_repairs",
                            "machines_value", "contracts_count", "contracts_earnings"]),
      "REP-020 the year review: money, harvests (8 crops at most, best and worst field), animals, productions, machines, contracts",
      str(r.rowKeys))
check(r.chart and r.withData > 1, "REP-024 Result by month charts the monthly result of both years", f"{r.chart} {r.withData}")

# ---------------------------------------------------------------------------------------------------------------------
# Farm health: the weights, the tips, the daily record, the trend
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local out = {}
    local function check(h)
        local total, ids, score, ok = 0, {}, 0, true
        for _, p in ipairs(h.parts) do total = total + p.weight; ids[#ids + 1] = p.id .. "=" .. p.weight end
        for _, p in ipairs(h.parts) do
            if math.abs(p.share - p.weight / total) > 1e-12 then ok = false end
            score = score + p.score * p.weight / total
        end
        return table.concat(ids, ","), ok and h.score == FarmOps.round(score, 0)
    end
    out.all, out.allOk = check(FOReports.computeHealth(1))
    SRP.stub(FOAnimals, "getBarns", function() return {} end)
    out.noAnimals, out.noAnimalsOk = check(FOReports.computeHealth(1))
    SRP.unstub()
    return out
end)()""")
check(r.all == "fields=30,animals=20,machines=15,storage=15,finances=20" and r.allOk and
      r.noAnimals == "fields=30,machines=15,storage=15,finances=20" and r.noAnimalsOk,
      "REP-040 the score is weighted fields 30, animals 20, machines 15, storage 15, finances 20; a missing part leaves the others to count more",
      f"{r.all} {r.allOk} {r.noAnimals} {r.noAnimalsOk}")

# REP-047: tips = the part's gain x its share, 1 point or more, 15 at most, most points first (20 goods out make many)
r = lua.eval(r"""(function()
    SRP.stub(FOStorage, "getStockOut", function()
        local list = {}
        for i = 1, 20 do list[i] = {title = "Good " .. i, key = "g" .. i, drain = 5, stock = 0} end
        return list
    end)
    local h = FOReports.computeHealth(1)
    SRP.unstub()
    local expected = {}
    for _, p in ipairs(h.parts) do
        for _, issue in ipairs(p.issues or {}) do
            local pts = FarmOps.round((issue.gain or 0) * p.share, 0)
            if pts >= 1 then expected[#expected + 1] = {text = issue.text, part = p.id, points = pts, module = issue.module} end
        end
    end
    table.sort(expected, function(a, b) return a.points > b.points end)
    local matched, sorted = 0, true
    for i, tip in ipairs(h.tips) do
        if i > 1 and tip.points > h.tips[i - 1].points then sorted = false end
        for _, e in ipairs(expected) do
            if e.text == tip.text and e.part == tip.part and e.points == tip.points and e.module == tip.module then matched = matched + 1 break end
        end
    end
    local samePoints = true
    for i = 1, #h.tips do if h.tips[i].points ~= expected[i].points then samePoints = false end end
    return {n = #h.tips, expected = #expected, matched = matched, sorted = sorted, samePoints = samePoints}
end)()""")
check(r.expected > 15 and r.n == 15 and r.matched == 15 and r.sorted and r.samePoints,
      "REP-047 tips: points = the part's gain x its share, 1 point or more, 15 at most, most points first",
      f"{r.n}/{r.expected} {r.matched} {r.sorted} {r.samePoints}")

# REP-048: the server's daily record of a farm's score (the sampler of the log farmHealth)
r = lua.eval(r"""(function()
    local fn
    for _, s in ipairs(FOServerLog.samplers) do if s.name == "farmHealth" then fn = s.fn end end
    local h = FOReports.computeHealth(1)
    local e = fn(1)
    local now = FarmOps.now()
    local ok = e.s == h.score and e.y == now.year and e.p == now.period and e.d == now.day
    for _, p in ipairs(h.parts) do if e["p_" .. p.id] ~= FarmOps.round(p.score, 0) then ok = false end end
    local e2 = fn(2)
    return {ok = ok, other = e2 ~= nil and e2.s == FOReports.computeHealth(2).score}
end)()""")
check(r.ok and r.other, "REP-048 the server records every farm's score and its parts once a day", f"{r.ok} {r.other}")

# REP-049: Extra 2 switches to the trend chart; the tile shows the change against 7 days ago
r = lua.eval(r"""(function()
    local today = FarmOps.now().monotonicDay
    local hist = {}
    for i = 30, 1, -1 do hist[#hist + 1] = {day = today - i, score = 40 + i, parts = {}, period = 1, dayInPeriod = 2} end
    SRP.stub(FOReports, "getHealthHistory", function() return hist end)
    local score = FOReports.getHealth().score
    local s = SRP.open("health", {mode = 1})
    local tile = s.view.kpis[2].value
    local d, ref = FOReports.getHealthTrend(7)
    s.view.tabAction.run(s.ctx)
    s:rebuild(false)
    local bars = s.view.chart.bars
    local okBars = s.view.main == "chart" and #bars == 24 and bars[24].current == true and bars[24].value == score
    for i = 1, 23 do if bars[i].value ~= hist[#hist - 23 + i].score then okBars = false end end
    s.view.tabAction.run(s.ctx)
    s:rebuild(false)
    local back = s.view.main ~= "chart"
    SRP.unstub()
    SRP.open("health", {mode = 1})
    local want = score - (40 + 7)
    return {trend = d == want and ref.day == today - 7, tile = tile == (want >= 0 and "+" or "-") .. FarmOps.formatNumber(math.abs(want), 0),
            bars = okBars, back = back, tileText = tile}
end)()""")
check(r.trend and r.tile and r.bars and r.back,
      "REP-049 Extra 2 switches to the trend chart (the newest daily scores and now, 24 bars); a tile shows the change against 7 days ago",
      f"{r.trend} {r.tileText} {r.bars} {r.back}")

# ---------------------------------------------------------------------------------------------------------------------
# Field map: the colors by metric, Extra 2, the selected field
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local out = {}
    local today = FarmOps.now().monotonicDay
    local dpp = FarmOps.now().daysPerPeriod
    local results = FOReports.getFieldResults()
    local s = SRP.open("fieldmap", {metric = 1})
    local seq = {}
    for i = 1, 3 do
        local m = s.ctx.state.metric
        local metric = ({"yield", "profit", "days"})[m]
        local best = 0
        for _, info in ipairs(FOFields.getOwn()) do
            local r = results[info.id]
            local v = r and r.last and r.last.value and r.last.value.profit
            if v ~= nil then best = math.max(best, v) end
        end
        local ok = 0
        for _, row in ipairs(s.view.rows) do
            local r = results[row.fieldId]
            local v, want
            if metric == "yield" then
                v = r and r.last and r.last.season.ratio
                want = v == nil and "faint" or (v < 0.7 and "bad" or (v < 0.9 and "warn" or (v < 1.1 and "good" or "info")))
            elseif metric == "profit" then
                v = r and r.last and r.last.value and r.last.value.profit
                want = v == nil and "faint" or (v < 0 and "bad" or (v < best / 3 and "warn" or (v < best * 2 / 3 and "good" or "info")))
            else
                v = r and r.lastWork and math.max(today - r.lastWork.day, 0)
                want = v == nil and "faint" or (v <= dpp and "good" or (v <= 3 * dpp and "info" or (v <= 6 * dpp and "warn" or "bad")))
            end
            local shapesOk = true
            for _, shape in ipairs(s.view.map.shapes) do if shape.key == row.key and shape.base ~= want then shapesOk = false end end
            if row.cells.value.color == want and row.iconColor == want and shapesOk then ok = ok + 1 end
        end
        seq[#seq + 1] = metric .. ":" .. tostring(ok == #s.view.rows and #s.view.rows > 0) .. ":" .. s.view.kpis[1].value
        s.view.tabAction.run(s.ctx)
        s:rebuild(false)
    end
    seq[#seq + 1] = tostring(s.ctx.state.metric)
    out.seq = table.concat(seq, "|")
    out.shapes = #s.view.map.shapes
    -- a field picked on the map is selected and outlined in the accent color
    local fieldAt = FOMap.fieldAt
    FOMap.fieldAt = function(x, z) return FOFields.byId(2) end
    local key = s.view.map.pick(1, 2)
    FOMap.fieldAt = function(x, z) return nil end
    local none = s.view.map.pick(1, 2)
    FOMap.fieldAt = fieldAt
    s.view.detail(SRP.row(s, key), s.ctx)
    local accent, others = 0, true
    for _, shape in ipairs(s.view.map.shapes) do
        if shape.key == key then accent = accent + (shape.color == "accent" and 1 or 0)
        elseif shape.color ~= shape.base then others = false end
    end
    out.pick = key == "f2" and none == nil and accent > 0 and others
    return out
end)()""")
T_ = lambda k: T("rep_metric_" + k)
check(r.seq == f"yield:true:{T_('yield')}|profit:true:{T_('profit')}|days:true:{T_('days')}|1" and r.shapes > 0,
      "REP-060 Field map colors the own fields by yield, profit per ha or days since the last work; Extra 2 switches the metric", str(r.seq))
check(r.pick, "REP-062 a field picked on the map is selected and outlined in the accent color", str(r.pick))

# ---------------------------------------------------------------------------------------------------------------------
# Field ranking: a season's money and the own cost estimate
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local wheat = FOCrops.byName("WHEAT")
    local costs = {seed = 300, fertilizer = 250, lime = 40, herbicide = 90, fuel = 120, wage = 0, total = 800}
    SRP.stub(FOAdvisor, "getCropCosts", function(name) return costs end)
    local straw = g_fillTypeManager:getFillTypeIndexByName("STRAW")
    local strawPrice = 0.2
    local bestPrice = FOMarket.getBestPrice
    SRP.stub(FOMarket, "getBestPrice", function(index) if index == straw then return strawPrice end return bestPrice(index) end)
    local v = FOReports.seasonValue({crop = wheat, perHa = 8000, areaUsed = 4, byproducts = {STRAW = 2000}})
    local price = FOCrops.bestPrice(wheat)
    local want = 8000 * price + 2000 * (strawPrice or 0) / 4
    local out = {advisor = math.abs(v.revenue - want) < 1e-6 and v.costs == 800 and math.abs(v.profit - (want - 800)) < 1e-6
                 and v.source == "advisor"}
    SRP.unstub()
    -- without the Advisor: seed for one sowing (none for regrowing crops), 2 fertilizer passes, 1 herbicide, lime / 3
    SRP.stub(FOAdvisor, "getCropCosts", nil)
    local function buy(n) return FOTreatments.buyPrice(g_fillTypeManager:getFillTypeIndexByName(n)) end
    local function perHa(n) return FOTreatments.litersPerHa(n) end
    local c = FOReports.cropCosts(wheat)
    local seed = FOCrops.seedLiters(wheat, 1) * buy("SEEDS")
    local wantTotal = seed + 2 * perHa("FERTILIZER") * buy("FERTILIZER") + perHa("HERBICIDE") * buy("HERBICIDE") + perHa("LIME") * buy("LIME") / 3
    out.estimate = c.source == "estimate" and math.abs(c.total - wantTotal) < 1e-6 and seed > 0 and c.seed == seed
    local grass = FOReports.cropCosts(FOCrops.byName("GRASS"))
    out.grass = grass.seed == 0 and math.abs(grass.total - (wantTotal - seed)) < 1e-6
    SRP.unstub()
    return out
end)()""")
check(r.advisor, "REP-081 a season's profit per ha = harvest per ha x today's best price (plus by-products) - input costs", str(r.advisor))
check(r.estimate and r.grass,
      "REP-082 without the Advisor's costs: seed for one sowing (none for regrowing crops), 2 fertilizer passes, 1 herbicide, lime every 3 years",
      f"{r.estimate} {r.grass}")
lua.execute("FOData.invalidate()")
