# Spec checks of the Advisor (docs/specs/advisor.md): Overview, Crop margins (columns, inputs), Land deals with
# Precision Farming, the Loan tab and its cards, Price alerts (list, typed targets, firing again, the farm's limit).
# Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT). Whatever a check changes
# (settings, stubbed readers, alerts) it puts back.

lua.execute(r"""
SAD = {}
function SAD.open(tab, key)
    FOData.invalidate()
    FOScreen.open("advisor", tab)
    local s = FOScreen.instance
    s.ctx.state.mode = nil
    if key ~= nil then s.ctx.state.selectedKey = key end
    s:rebuild(false)
    return s
end
function SAD.row(s, key)
    for _, r in ipairs(s.view.rows or {}) do if tostring(r.key) == tostring(key) then return r end end
end
function SAD.detail(s, key)
    local r = SAD.row(s, key)
    return r ~= nil and s.view.detail(r, s.ctx) or nil
end
function SAD.ctx(answer)
    local c = {state = {}, toasts = {}, answer = answer}
    c.toast = function(text, color) table.insert(c.toasts, text) end
    c.open = function(m, t, k) c.opened = {m, t, tostring(k)} end
    c.confirm = function(text, yes) c.confirmed = text; yes() end
    c.askText = function(prompt, default, fn) c.asked, c.default = prompt, default; fn(c.answer or default) end
    return c
end
function SAD.set(values)
    local old = {}
    for k, v in pairs(values) do old[k] = {v = FarmOps.settings[k]}; FarmOps.settings[k] = v end
    FOData.invalidate()
    return old
end
function SAD.unset(old)
    for k, o in pairs(old) do FarmOps.settings[k] = o.v end
    FOData.invalidate()
end
""")

T = lambda key, *args: lua.eval("FarmOps.text")(key, *args)

# ---------------------------------------------------------------------------------------------------------------------
# Overview
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local s = SAD.open("overview")
    local out = {}
    local keys = {}
    for _, row in ipairs(s.rows) do keys[#keys + 1] = row.key end
    out.rowKeys = table.concat(keys, ",")
    local want = {}
    for _, m in ipairs(FOAdvisor.getBestCrops(3)) do want[#want + 1] = "crop_" .. m.fruitName end
    want[#want + 1] = "land"
    want[#want + 1] = "loan"
    for _, a in ipairs(FOAdvisor.getAlerts()) do if a.reached then want[#want + 1] = "alert_" .. a.key end end
    out.want = table.concat(want, ",")
    -- every row opens its tab, with "Open <tab>" as the card's first action; the rest from the tab's own card
    local opened, cards = {}, {}
    for _, row in ipairs(s.rows) do
        local d = s.view.detail(row, s.ctx)
        local c = SAD.ctx()
        d.actions[1].run(nil, c)
        opened[#opened + 1] = row.key .. ">" .. table.concat(c.opened, "/") .. "=" .. d.actions[1].text
        cards[#cards + 1] = #d.actions
    end
    out.opened = table.concat(opened, " ")
    out.cards = table.concat(cards, ",")
    local m = FOAdvisor.getBestCrops(1)[1]
    local d = SAD.detail(s, "crop_" .. m.fruitName)
    local own = FOViewAdvisor.marginDetail(m)
    out.cropCard = d.title == own.title and d.actions[2].text == own.actions[1].text and d.actions[3].text == own.actions[2].text
        and #d.lines == #own.lines
    out.landKey = FOAdvisor.getLand()[1].farmlandId
    -- no land that pays back, no alert at its target: dimmed rows that say so
    local getLand, getAlerts = FOAdvisor.getLand, FOAdvisor.getAlerts
    FOAdvisor.getLand = function() return {} end
    FOAdvisor.getAlerts = function() return {{key = "a1", reached = false}, {key = "a2", reached = false}} end
    s = SAD.open("overview")
    local land, alerts = SAD.row(s, "land"), SAD.row(s, "alerts")
    out.noLand = tostring(land.dim) .. ":" .. land.cells.item.text
    out.noAlert = tostring(alerts.dim) .. ":" .. alerts.cells.item.text
    local c = SAD.ctx()
    s.view.detail(alerts, s.ctx).actions[1].run(nil, c)
    out.noAlertOpens = table.concat(c.opened, "/")
    FOAdvisor.getLand = function() return {{farmlandId = 10, title = "No field", paybackYears = nil, fieldHa = 0, price = 1}} end
    s = SAD.open("overview")
    land = SAD.row(s, "land")
    out.noPayback = tostring(land.dim) .. ":" .. land.cells.item.text
    FOAdvisor.getLand, FOAdvisor.getAlerts = getLand, getAlerts
    FOData.invalidate()
    return out
end)()""")
check(r.rowKeys == r.want, "ADV-001 Overview lists the 3 best crops, the best land deal, the loan advice and every alert at its target",
      f"{r.rowKeys} / {r.want}")
TABS = {"crop": "margins", "land": "land", "loan": "loan", "alert": "alerts"}
want_open = []
for key in str(r.rowKeys).split(","):
    kind, _, rest = key.partition("_")
    tab = TABS[kind]
    row_key = {"crop": rest, "land": str(r.landKey), "loan": "advice", "alert": rest}[kind]
    want_open.append(f"{key}>advisor/{tab}/{row_key}={T('adv_openTab', T('tab_advisor_' + tab))}")
check(r.opened == " ".join(want_open), "ADV-001 each row opens its tab", f"{r.opened} / {' '.join(want_open)}")
check(all(int(n) <= 3 for n in str(r.cards).split(",")) and "3" in str(r.cards) and r.cropCard,
      "ADV-003 a row's card is its tab's card with Open <tab> first, 3 actions at most", f"{r.cards} {r.cropCard}")
check(r.noLand == f"true:{T('adv_noLandShort')}" and r.noPayback == f"true:{T('adv_noLandPayback')}"
      and r.noAlert == f"true:{T('adv_noneReached', 2)}" and r.noAlertOpens == "advisor/alerts/nil",
      "ADV-002 without land that pays back or a reached alert a dimmed row says so", f"{r.noLand} {r.noPayback} {r.noAlert}")

# ---------------------------------------------------------------------------------------------------------------------
# Crop margins
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local s = SAD.open("margins")
    local out = {}
    local cols = {}
    for _, c in ipairs(s.view.columns) do cols[#cols + 1] = c.key end
    out.cols = table.concat(cols, ",")
    local keys, ok = {}, 0
    for _, row in ipairs(s.rows) do
        keys[#keys + 1] = row.key
        local m = FOAdvisor.marginOf(row.key, s.ctx.state.basis)
        local c = row.cells
        if c.price == FarmOps.formatPrice(m.price) and c.revenue == FarmOps.formatMoney(m.revenuePerHa)
            and c.costs.text == FarmOps.formatMoney(m.costPerHa) and c.margin.text == FarmOps.formatMoney(m.marginPerHa)
            and c.hours == FarmOps.formatHours(m.hoursPerHa) and math.abs(m.marginPerHour - m.marginPerHa / m.hoursPerHa) < 1e-6
            and c.perHour.text == FarmOps.text("adv_perHour", FarmOps.formatMoney(m.marginPerHour)) then
            ok = ok + 1
        end
    end
    out.rowKeys, out.ok, out.n = table.concat(keys, ","), ok, #keys
    local sorted = true
    for i = 2, #s.rows do if s.rows[i].sort.margin > s.rows[i - 1].sort.margin then sorted = false end end
    out.sorted = sorted
    local want = {}
    for _, c in ipairs(FOCrops.getPlantable()) do
        if not c.isCatchCrop and c.literPerSqm > 0 then want[c.name] = true end
    end
    out.same = true
    for name in pairs(want) do if SAD.row(s, name) == nil then out.same = false end end
    out.radish = SAD.row(s, "OILSEEDRADISH") == nil and want.OILSEEDRADISH == nil
    -- a crop without a yield is not listed
    local corn = FOCrops.byName("MAIZE")
    local lps = corn.literPerSqm
    corn.literPerSqm = 0
    s = SAD.open("margins")
    out.noYield = SAD.row(s, "MAIZE") == nil
    corn.literPerSqm = lps
    FOData.invalidate()
    return out
end)()""")
check(r.cols == "crop,yield,price,revenue,costs,margin,perHour,hours" and r.ok == r.n and r.n > 0,
      "ADV-010 Crop margins: yield, price, revenue, costs, margin per ha, per hour of work and hours per ha", f"{r.cols} {r.ok}/{r.n}")
check(r.same and r.radish and r.noYield and r.sorted, "ADV-010 every crop the farm can sow, no cover crop, only with a yield; best margin first",
      f"{r.rowKeys} {r.radish} {r.noYield} {r.sorted}")

r = lua.eval(r"""(function()
    local out = {}
    local wheat = FOCrops.byName("WHEAT")
    local m = FOAdvisor.marginOf("WHEAT")
    out.limeShare = m.limeShare
    out.limeMax = FOFields.getLimeMax()
    out.fert = m.fertPasses .. ":" .. FOFields.getSprayMax()
    out.weed = m.weedPasses
    -- a crop that does not use up lime pays no lime
    wheat.fruitType.consumesLime = false
    FOData.invalidate()
    local m2 = FOAdvisor.marginOf("WHEAT")
    out.noLime = m2.limeShare .. ":" .. m2.costs.lime .. ":" .. tostring(m.costs.lime > 0)
    wheat.fruitType.consumesLime = nil
    -- weeds off: no herbicide
    local info = g_currentMission.missionInfo
    info.weedsEnabled = false
    FOData.invalidate()
    local m3 = FOAdvisor.marginOf("WHEAT")
    out.noWeeds = m3.weedPasses .. ":" .. m3.costs.herbicide .. ":" .. tostring(m.costs.herbicide > 0)
    info.weedsEnabled = true
    -- the player's fertilizer rule: one pass
    local old = SAD.set({workFertBelow = 1})
    local m4 = FOAdvisor.marginOf("WHEAT")
    out.onePass = m4.fertPasses .. ":" .. tostring(math.abs(m4.costs.fertilizer * 2 - m.costs.fertilizer) < 1e-6)
    SAD.unset(old)
    FOData.invalidate()
    return out
end)()""")
check(r.limeMax > 0 and abs(r.limeShare - 1 / r.limeMax) < 1e-9 and r.noLime == "0:0:true",
      "ADV-017 lime only for crops that use up lime, spread over the harvests one liming lasts", f"{r.limeShare} {r.limeMax} {r.noLime}")
check(r.weed == 1 and r.noWeeds == "0:0:true", "ADV-017 herbicide is one pass when weeds are on", f"{r.weed} {r.noWeeds}")
check(r.fert == "2:2" and r.onePass == "1:true", "ADV-017 fertilizer follows the player's passes", f"{r.fert} {r.onePass}")

# ADV-034: the yield potential column with Precision Farming only
r = lua.eval(r"""(function()
    local function cols()
        local s = SAD.open("land")
        local t = {}
        for _, c in ipairs(s.view.columns) do t[#t + 1] = c.key end
        return table.concat(t, ",")
    end
    local active = FOPF.isActive
    local on = cols()
    FOPF.isActive = function() return false end
    local off = cols()
    FOPF.isActive = active
    FOData.invalidate()
    return {on = on, off = off}
end)()""")
check(r.on.endswith(",potential") and "potential" not in r.off, "ADV-034 with Precision Farming running a column shows the yield potential",
      f"{r.on} / {r.off}")

# ---------------------------------------------------------------------------------------------------------------------
# Loan
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local s = SAD.open("loan")
    local a = FOAdvisor.getLoanAdvice()
    local out = {}
    local keys = {}
    for _, row in ipairs(s.rows) do keys[#keys + 1] = row.key end
    out.rowKeys = table.concat(keys, ",")
    local function v(key) return SAD.row(s, key).cells.value.text end
    local P = function(x, d) return FarmOps.formatPercent(x, d) end
    out.vals = {v("loan") == FarmOps.formatMoney(a.loan), v("rate") == FarmOps.text("adv_perYear", P(a.rate, 2)),
                  v("perDay") == FarmOps.formatMoney(a.perDay), v("perMonth") == FarmOps.formatMoney(a.perMonth),
                  v("perYear") == FarmOps.formatMoney(a.perYear), v("available") == FarmOps.formatMoney(a.available),
                  v("balance") == FarmOps.formatMoney(a.balance), v("lowest") == FarmOps.formatMoney(a.lowest),
                  v("buffer") == FarmOps.formatMoney(a.buffer), v("repay") == FarmOps.formatMoney(a.repay),
                  v("landReturn") == FarmOps.text("adv_perYear", P(a.landReturn, 1)), v("cropReturn") == FarmOps.text("adv_perSeason", P(a.cropReturn, 1)),
                  v("advice") == FOViewAdvisor.adviceShort(a), SAD.row(s, "repay").cells.item == FarmOps.text("adv_rowRepay")}
    for i, x in ipairs(out.vals) do out.vals[i] = tostring(x) end
    out.vals = table.concat(out.vals, ",")
    -- the cards: each explains its figure; balance, lowest balance and buffer chart the forecast
    local notes, charts = {}, {}
    for _, row in ipairs(s.view.rows) do
        local d = s.view.detail(row, s.ctx)
        notes[#notes + 1] = row.key .. "=" .. tostring(d.notes)
        charts[#charts + 1] = row.key .. "=" .. tostring(d.chart ~= nil and #d.chart.bars or 0)
    end
    out.notes = table.concat(notes, "|")
    out.charts = table.concat(charts, ",")
    out.adviceNote = SAD.detail(s, "advice").notes
    out.adviceText = FOViewAdvisor.adviceText(a)
    out.months = a.forecast ~= nil and math.min(#a.forecast.months, 12) or -1
    -- the shortfall when the forecast falls below the buffer
    local old = SAD.set({advLoanSafety = 3})
    farms[1].money = 30000
    FOData.invalidate()
    s = SAD.open("loan")
    a = FOAdvisor.getLoanAdvice()
    local row = SAD.row(s, "repay")
    out.short = a.advice .. ":" .. tostring(row.cells.item == FarmOps.text("adv_rowShortfall")) .. ":" .. tostring(row.cells.value.text == FarmOps.formatMoney(a.shortfall or 0))
    farms[1].money = 193325
    SAD.unset(old)
    FOData.invalidate()
    return out
end)()""")
check(r.rowKeys == "loan,rate,perDay,perMonth,perYear,available,balance,lowest,buffer,repay,landReturn,cropReturn,advice"
      and r.vals == ",".join(["true"] * 14),
      "ADV-040 Loan: the loan, the rate, interest per day / month / year, credit left, balance, lowest balance, buffer, repay, returns, advice",
      f"{r.rowKeys} {r.vals}")
check(r.short.startswith("borrow:true:true") or r.short.startswith("tight:true:true"), "ADV-040 the shortfall row when the buffer is not kept",
      str(r.short))
helps = {"loan": "adv_helpLoan", "rate": "adv_helpRate", "perDay": "adv_helpInterest", "perMonth": "adv_helpInterest",
         "perYear": "adv_helpInterest", "available": "adv_helpAvailable", "balance": "adv_helpForecast", "lowest": "adv_helpForecast",
         "buffer": "adv_helpBuffer", "repay": "adv_helpBuffer", "landReturn": "adv_helpReturn", "cropReturn": "adv_helpReturn"}
notes = dict(x.split("=", 1) for x in str(r.notes).split("|"))
check(all(notes[k] == T(v) for k, v in helps.items()) and str(r.adviceNote).startswith(str(r.adviceText)),
      "ADV-049 each row's card explains that figure", str(r.notes)[:300])
charts = dict(x.split("=") for x in str(r.charts).split(","))
check(r.months > 0 and all(charts[k] == str(r.months) for k in ["balance", "lowest", "buffer"])
      and all(v == "0" for k, v in charts.items() if k not in ("balance", "lowest", "buffer")),
      "ADV-049 the balance, lowest balance and buffer cards chart the forecast", str(r.charts))

# ---------------------------------------------------------------------------------------------------------------------
# Price alerts
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local s = SAD.open("alerts")
    local out = {}
    local cols = {}
    for _, c in ipairs(s.view.columns) do cols[#cols + 1] = c.key end
    out.cols = table.concat(cols, ",")
    local order, ok, n = {}, 0, 0
    local today = FarmOps.now().monotonicDay
    for _, row in ipairs(s.rows) do
        local a = FOAdvisor.alertByKey(row.key)
        order[#order + 1] = a.reached and "R" or "-"
        n = n + 1
        local c = row.cells
        local state = a.price == nil and FarmOps.text("adv_noBuyer") or (a.reached and FarmOps.text("adv_reached")
            or FarmOps.text("adv_toGo", FarmOps.formatPercent(math.abs(a.gap) / a.target)))
        local last = a.lastDay == nil and FarmOps.text("adv_never") or (today - a.lastDay <= 0 and FarmOps.text("adv_today")
            or FarmOps.text("adv_daysAgo", today - a.lastDay))
        if c.good == a.title and c.direction.text == FarmOps.text(a.above and "adv_above" or "adv_below")
            and c.target.text == FarmOps.formatMoney(a.target) and c.price == FarmOps.formatMoney(a.price)
            and c.station == a.station and c.state.text == state and c.last.text == last then
            ok = ok + 1
        end
    end
    out.order, out.ok, out.n = table.concat(order, ""), ok, n
    out.lastTexts = {}
    for _, row in ipairs(s.rows) do out.lastTexts[#out.lastTexts + 1] = row.cells.last.text end
    out.lastTexts = table.concat(out.lastTexts, "|")
    -- an alert nobody buys
    local getStation = FOMarket.getBestStation
    FOMarket.getBestStation = function() return nil end
    FOData.invalidate()
    s = SAD.open("alerts")
    out.noBuyer = s.rows[1].cells.state.text
    FOMarket.getBestStation = getStation
    FOData.invalidate()
    return out
end)()""")
check(r.cols == "good,direction,target,price,station,gap,state,last" and r.ok == r.n and r.n >= 3,
      "ADV-060 Price alerts: good, direction, target, best price, where, gap, state and when it last fired", f"{r.cols} {r.ok}/{r.n}")
check(str(r.order).startswith("R") and "R" not in str(r.order).lstrip("R") and "-" in str(r.order),
      "ADV-060 reached alerts first", str(r.order))
check(T("adv_never") in str(r.lastTexts) and r.noBuyer == T("adv_noBuyer"), "ADV-060 states: reached, % to go, no buyer; last fired",
      f"{r.lastTexts} {r.noBuyer}")

# ADV-064: a changed target or direction may fire again the same day
r = lua.eval(r"""(function()
    local today = FarmOps.now().monotonicDay
    FOAdvisor.addAlert("WHEAT", 100, true)
    FOData.invalidate()
    local alert
    for _, a in ipairs(FOAdvisor.getAlerts()) do if a.good == "WHEAT" and a.target == 100 then alert = a end end
    local out = {}
    FOAdvisor.checkAlerts()
    out.fired = tostring(FOShared.get("priceAlert", alert.gid).lastDay == today)
    out.again = FOAdvisor.checkAlerts()
    FOAdvisor.changeAlert(alert, {target = 120})
    out.clearedTarget = tostring(FOShared.get("priceAlert", alert.gid).lastDay == nil and FOShared.get("priceAlert", alert.gid).lastPrice == nil)
    out.firesTarget = FOAdvisor.checkAlerts()
    FOData.invalidate()
    alert = FOAdvisor.alertByKey(alert.key)
    FOAdvisor.changeAlert(alert, {above = false})
    FOAdvisor.changeAlert(FOAdvisor.alertByKey(alert.key), {above = true})
    out.clearedDir = tostring(FOShared.get("priceAlert", alert.gid).lastDay == nil)
    out.firesDir = FOAdvisor.checkAlerts()
    -- another change (no target, no direction) keeps the day
    FOData.invalidate()
    FOAdvisor.changeAlert(FOAdvisor.alertByKey(alert.key), {by = "Someone"})
    out.kept = tostring(FOShared.get("priceAlert", alert.gid).lastDay == today)
    FOAdvisor.removeAlert(FOAdvisor.alertByKey(alert.key))
    FOData.invalidate()
    return out
end)()""")
check(r.fired == "true" and r.again == 0 and r.clearedTarget == "true" and r.firesTarget == 1 and r.clearedDir == "true" and r.firesDir == 1
      and r.kept == "true", "ADV-064 a changed target or direction may fire again the same day",
      f"{r.fired} {r.again} {r.clearedTarget} {r.firesTarget} {r.clearedDir} {r.firesDir} {r.kept}")

# ADV-065: the target typed as an amount; out of range is refused with a message
r = lua.eval(r"""(function()
    FOAdvisor.addAlert("WHEAT", 300, true)
    FOData.invalidate()
    local alert
    for _, a in ipairs(FOAdvisor.getAlerts()) do if a.good == "WHEAT" and a.target == 300 then alert = a end end
    local out = {}
    for _, text in ipairs({"480", "12,500", "1.2k", "0", "-5", "1000000", "abc", "999999"}) do
        FOData.invalidate()
        local a = FOAdvisor.alertByKey(alert.key)
        local d = FOViewAdvisor.alertDetail(a)
        local c = SAD.ctx(text)
        d.actions[1].run(nil, c)
        FOData.invalidate()
        out[#out + 1] = text .. "=" .. tostring(FOAdvisor.alertByKey(alert.key).target) .. ":" .. tostring(c.toasts[1])
    end
    FOAdvisor.removeAlert(FOAdvisor.alertByKey(alert.key))
    FOData.invalidate()
    return table.concat(out, "|")
end)()""")
bad = T("adv_badAmount")
want = "|".join(["480=480:nil", "12,500=12500:nil", "1.2k=1200:nil", f"0=1200:{bad}", f"-5=1200:{bad}", f"1000000=1200:{bad}",
                 f"abc=1200:{bad}", "999999=999999:nil"])
check(r == want, "ADV-065 a target is typed as an amount; 0, less or 1,000,000 and more is refused with a message", str(r))

# ADV-066: shared by the farm, saved with the savegame, 40 per farm at most
r = lua.eval(r"""(function()
    local before1, before2 = #FOShared.list("priceAlert", 1), #FOShared.list("priceAlert", 2)
    local added = 0
    for i = 1, 60 do
        if FOAdvisor.addAlert("BARLEY", 1000 + i, true) then added = added + 1 end
    end
    local out = {count = #FOShared.list("priceAlert", 1), added = added, other = #FOShared.list("priceAlert", 2) == before2}
    FOShared.save()
    FOShared.load()
    FOData.invalidate()
    out.loaded = #FOShared.list("priceAlert", 1)
    local found = 0
    for _, a in ipairs(FOAdvisor.getAlerts()) do
        if a.good == "BARLEY" and a.target == 1001 and a.above == true and a.by == "Player One" then found = found + 1 end
    end
    out.found = found
    for _, a in ipairs(FOAdvisor.getAlerts()) do
        if a.good == "BARLEY" and a.target > 1000 and a.target <= 1060 then FOAdvisor.removeAlert(a) end
    end
    FOData.invalidate()
    out.after = #FOShared.list("priceAlert", 1) == before1
    out.max = FOAdvisor.MAX_ALERTS
    return out
end)()""")
check(r.count == 40 and r.max == 40 and r.added < 60 and r.other,
      "ADV-066 40 alerts per farm at most", f"{r.count} {r.added}")
check(r.loaded == 40 and r.found == 1 and r.after, "ADV-066 alerts are the farm's and saved with the savegame", f"{r.loaded} {r.found} {r.after}")
lua.execute("FOData.invalidate()")

# ---------------------------------------------------------------------------------------------------------------------
# Crop margins: fuel and the price basis (exact values on stubbed readers)
# ---------------------------------------------------------------------------------------------------------------------

# ADV-018: work hours from the farm's machine set (else a default ha per hour) x l/h (the setting, else the machine's,
# else the fallback) x diesel
r = lua.eval(r"""(function()
    local out = {}
    local wheat = FOCrops.byName("WHEAT")
    local estimate = FOTreatments.estimate
    local old = SAD.set({advFuelPerHour = 0})
    local diesel = FOFleet.dieselPrice()
    -- the farm's machine set: 0.5 h per ha and pass, 30 l/h
    FOTreatments.estimate = function(job) return {hours = 0.5, set = {fuelPerHour = 30}, name = "Set"} end
    FOData.invalidate()
    local m = FOAdvisor.computeMargin(wheat, "best")
    local passes = 0
    for _, j in ipairs(m.jobs) do passes = passes + j.passes end
    out.machine = math.abs(m.hoursPerHa - 0.5 * passes) < 1e-9 and math.abs(m.costs.fuel - m.hoursPerHa * 30 * diesel) < 1e-6
        and m.fuelSource == "machine"
    -- the setting wins over the machine's own use
    SAD.set({advFuelPerHour = 15})
    m = FOAdvisor.computeMargin(wheat, "best")
    out.setting = math.abs(m.costs.fuel - m.hoursPerHa * 15 * diesel) < 1e-6 and m.fuelSource == "setting"
    SAD.set({advFuelPerHour = 0})
    -- no machine for a job: the default ha per hour and the fallback l/h
    FOTreatments.estimate = function(job) return nil end
    FOData.invalidate()
    m = FOAdvisor.computeMargin(wheat, "best")
    local want = 0
    for _, j in ipairs(m.jobs) do want = want + j.passes / FOAdvisor.DEFAULT_HA_PER_HOUR[j.key] end
    out.default = math.abs(m.hoursPerHa - want) < 1e-9 and math.abs(m.costs.fuel - want * FOAdvisor.FUEL_FALLBACK * diesel) < 1e-6
        and m.fuelSource == "fallback" and FOAdvisor.FUEL_FALLBACK == 20
    out.harvestRate = FOAdvisor.DEFAULT_HA_PER_HOUR.harvest
    FOTreatments.estimate = estimate
    SAD.unset(old)
    FOData.invalidate()
    return out
end)()""")
check(r.machine and r.setting and r.default and r.harvestRate == 3,
      "ADV-018 fuel = hours (machine set, else a default ha/h) x l/h (the setting, else the machine's, else 20) x diesel",
      f"{r.machine} {r.setting} {r.default} {r.harvestRate}")

# ADV-020: the season basis is the market's best month ahead by the seasonal factors
r = lua.eval(r"""(function()
    local wheat = FOCrops.byName("WHEAT")
    local advice = FOMarket.getAdvice(wheat.fillTypeIndex, 0)
    local price, basis, extra = FOAdvisor.priceOf(wheat, "season")
    local bestP = FOAdvisor.priceOf(wheat, "best")
    return {ok = advice ~= nil and price == advice.expected and basis == "season" and extra == advice.bestPeriod,
            best = bestP == FOCrops.bestPrice(wheat), differs = price ~= bestP, choices = table.concat(FOAdvisor.BASES, ","),
            default = FOSettings.byKey.advPriceBasis.default}
end)()""")
check(r.ok and r.best and r.differs and r.choices == "best,average,season" and r.default == "best",
      "ADV-020 price basis: best now (default), the recorded average, or the best month ahead by the seasonal factors",
      f"{r.ok} {r.best} {r.differs} {r.choices} {r.default}")

# ---------------------------------------------------------------------------------------------------------------------
# Loan: the rate, the buffer, repay / borrow / tight / keep / none (stubbed loan and forecast)
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local dpy = 12 * FarmOps.now().daysPerPeriod
    local out = {}
    local rate, src = FOAdvisor.interestRate({loan = 50000, els = {{rest = 10000, interest = 4}, {rest = 30000, interest = 8},
        {rest = 5000, interest = 20, paidOff = true}}, interest = {[1] = -500}})
    out.els = math.abs(rate - 0.07) < 1e-12 and src == "els"
    rate, src = FOAdvisor.interestRate({loan = 50000, els = {}, interest = {[0] = -50, [1] = -100, [2] = -80, [3] = -0.2}})
    out.measured = math.abs(rate - 90 / 50000 * dpy) < 1e-12 and src == "measured"
    rate, src = FOAdvisor.interestRate({loan = 50000, els = {}, interest = {}})
    out.assumed = rate == 0.05 and src == "assumed"
    rate, src = FOAdvisor.interestRate({loan = 0, els = {}, interest = {[1] = -100}})
    out.noLoan = rate == 0.05 and src == "assumed"
    return out
end)()""")
check(r.els and r.measured and r.assumed and r.noLoan,
      "ADV-041 the rate: Enhanced Loan System's weighted by rest, else the game's charges of whole days x days per year, else 5 %",
      f"{r.els} {r.measured} {r.assumed} {r.noLoan}")

lua.execute(r"""
function SAD.loan(loan, available, lowest, safety, landReturn, cropReturn, rate)
    local saved = {l = FOEconomy.getLoan, f = FOEconomy.getForecast, land = FOAdvisor.getLand, crops = FOAdvisor.getBestCrops,
                   rate = FOAdvisor.interestRate}
    FOEconomy.getLoan = function() return {loan = loan, total = loan, available = available, max = 500000, interest = {}, els = {}} end
    FOEconomy.getForecast = function() return {monthly = {costs = -10000}, lowest = {balance = lowest, index = 1}, months = {{period = 1}}} end
    FOAdvisor.getLand = function() return landReturn ~= nil and {{returnRate = landReturn}} or {} end
    FOAdvisor.getBestCrops = function() return cropReturn ~= nil and {{returnOnCosts = cropReturn}} or {} end
    if rate ~= nil then FOAdvisor.interestRate = function() return rate, "els" end end
    local old = SAD.set({advLoanSafety = safety or 1})
    local a = FOAdvisor.getLoanAdvice()
    SAD.unset(old)
    FOEconomy.getLoan, FOEconomy.getForecast, FOAdvisor.getLand, FOAdvisor.getBestCrops = saved.l, saved.f, saved.land, saved.crops
    FOAdvisor.interestRate = saved.rate
    FOData.invalidate()
    return a
end
""")
r = lua.eval(r"""(function()
    local function s(a) return a.advice .. ":" .. a.repay .. ":" .. a.borrow .. ":" .. tostring(a.shortfall) end
    local out = {}
    out.buffer2 = SAD.loan(50000, 100000, 50000, 2).buffer
    out.buffer05 = SAD.loan(50000, 100000, 50000, 0.5).buffer
    out.repay = s(SAD.loan(50000, 100000, 33000))           -- free 23,000: repay 20,000
    out.repayLoan = s(SAD.loan(12000, 100000, 100000))      -- at most the loan, in steps of 5,000
    out.keep = s(SAD.loan(50000, 100000, 13000))            -- free 3,000: nothing to repay
    out.none = s(SAD.loan(0, 100000, 50000))
    out.borrow = s(SAD.loan(50000, 100000, 3000))           -- 7,000 short: borrow 10,000
    out.borrowRoom = s(SAD.loan(50000, 7000, 3000))         -- the game lends 7,000 more: 5,000
    out.tight = s(SAD.loan(50000, 4000, 3000))              -- the game lends less than a step
    out.tightNone = s(SAD.loan(50000, 0, 3000))
    out.paysLand = tostring(SAD.loan(50000, 100000, 50000, 1, 0.06, 0.01, 0.05).borrowPays)
    out.paysCrop = tostring(SAD.loan(50000, 100000, 50000, 1, nil, 0.08, 0.05).borrowPays)
    out.paysNot = tostring(SAD.loan(50000, 100000, 50000, 1, 0.03, 0.04, 0.05).borrowPays)
    out.paysNothing = tostring(SAD.loan(50000, 100000, 50000, 1, nil, nil, 0.05).borrowPays)
    local d = FOSettings.byKey.advLoanSafety
    out.choices = table.concat(d.choices, ",") .. "=" .. tostring(d.default)
    return out
end)()""")
check(r.choices == "0,0.5,1,2,3=1" and r.buffer2 == 20000 and r.buffer05 == 5000,
      "ADV-043 the buffer = advLoanSafety (0, 0.5, 1, 2 or 3 months, default 1) x the monthly running costs",
      f"{r.choices} {r.buffer2} {r.buffer05}")
check(r.repay == "repay:20000:0:nil" and r.repayLoan == "repay:10000:0:nil",
      "ADV-044 repay what keeps the lowest balance above the buffer, at most the loan, rounded down to 5,000", f"{r.repay} {r.repayLoan}")
check(r.borrow == "borrow:0:10000:7000" and r.borrowRoom == "borrow:0:5000:7000",
      "ADV-045 below the buffer: borrow the shortfall rounded up to 5,000, at most what the game still lends", f"{r.borrow} {r.borrowRoom}")
check(r.tight == "tight:0:0:7000" and r.tightNone == "tight:0:0:7000", "ADV-046 the game lends no more and the buffer is not kept: money gets tight",
      f"{r.tight} {r.tightNone}")
check(r.keep == "keep:0:0:nil" and r.none == "none:0:0:nil" and r.repay.startswith("repay") and r.borrow.startswith("borrow")
      and r.tight.startswith("tight"), "ADV-047 the advice is borrow, tight, repay, keep or none", f"{r.keep} {r.none}")
check(r.paysLand == "true" and r.paysCrop == "true" and r.paysNot == "false" and r.paysNothing == "false",
      "ADV-048 borrowing pays when the best land deal or crop return beats the rate", f"{r.paysLand} {r.paysCrop} {r.paysNot} {r.paysNothing}")

# ---------------------------------------------------------------------------------------------------------------------
# Price alerts: adding from the pick list, deleting, the server's check every 10 seconds
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local out = {}
    local s = SAD.open("alerts")
    s.view.tabAction.run(s.ctx)
    s:rebuild(false)
    -- the pick list: every good someone buys, by title
    local goods = FOAdvisor.getGoods()
    local n = 0
    for _ in pairs(FOMarket.getGoods()) do n = n + 1 end
    local keys = {}
    for _, row in ipairs(s.view.rows) do keys[#keys + 1] = row.key end
    local want = {}
    for _, g in ipairs(goods) do want[#want + 1] = g.key end
    out.pick = s.ctx.state.mode == "add" and #goods == n and n > 3 and table.concat(keys, ",") == table.concat(want, ",")
    local sorted = true
    for i = 2, #goods do if FarmOps.lower(goods[i].title) < FarmOps.lower(goods[i - 1].title) then sorted = false end end
    out.sorted = sorted
    -- Add above / Add below: the default target 10 % above / below today's price
    local wheat
    for _, g in ipairs(goods) do if g.good == "WHEAT" then wheat = g end end
    local before = #FOShared.list("priceAlert", 1)
    local results, newKey = {}, {}
    for i, above in ipairs({true, false}) do
        local had = {}
        for _, a in ipairs(FOAdvisor.getAlerts()) do had[a.key] = true end
        local d = s.view.detail(SAD.row(s, wheat.key), s.ctx)
        local c = SAD.ctx()
        c.state = s.ctx.state
        d.actions[i].run(nil, c)
        FOData.invalidate()
        local wantText = tostring(math.floor(wheat.price * (above and 1.1 or 0.9) + 0.5))
        local found = false
        for _, a in ipairs(FOAdvisor.getAlerts()) do
            if a.good == "WHEAT" and a.above == above and a.target == tonumber(wantText) then found = true end
        end
        for _, a in ipairs(FOAdvisor.getAlerts()) do if not had[a.key] then newKey[above] = a.key end end
        results[#results + 1] = tostring(c.default == wantText and found and c.state.mode == "alerts")
        s.ctx.state.mode = "add"
    end
    out.added = table.concat(results, ",")
    out.count = #FOShared.list("priceAlert", 1) - before
    -- delete: only after a Yes
    s = SAD.open("alerts")
    local alert = FOAdvisor.alertByKey(newKey[false])
    local d = FOViewAdvisor.alertDetail(alert)
    local c = SAD.ctx()
    c.confirm = function(text, yes) c.confirmed = text end
    d.actions[3].run(nil, c)
    FOData.invalidate()
    out.asked = c.confirmed == FarmOps.text("adv_confirmDelete", alert.title) and FOAdvisor.alertByKey(alert.key) ~= nil
    d.actions[3].run(nil, SAD.ctx())
    FOData.invalidate()
    out.deleted = FOAdvisor.alertByKey(alert.key) == nil
    -- flip the direction from the card
    alert = FOAdvisor.alertByKey(newKey[true])
    d = FOViewAdvisor.alertDetail(alert)
    local flipText = d.actions[2].text
    d.actions[2].run(nil, SAD.ctx())
    FOData.invalidate()
    out.flipped = flipText == FarmOps.text("adv_makeBelow") and FOAdvisor.alertByKey(alert.key).above == false
    FOAdvisor.removeAlert(FOAdvisor.alertByKey(alert.key))
    FOData.invalidate()
    out.after = #FOShared.list("priceAlert", 1) == before
    s.ctx.state.mode = nil
    return out
end)()""")
check(r.pick and r.sorted, "ADV-062 Add alert opens a list of every good someone buys", f"{r.pick} {r.sorted}")
check(r.added == "true,true" and r.count == 2,
      "ADV-062 Add above / Add below ask for the target (default 10 % above / below today's price), add it and go back", f"{r.added} {r.count}")
check(r.asked and r.deleted and r.flipped and r.after, "ADV-063 the card flips the direction and deletes the alert only after a Yes",
      f"{r.asked} {r.deleted} {r.flipped} {r.after}")

r = lua.eval(r"""(function()
    local out = {}
    local check, calls = FOAdvisor.checkAlerts, 0
    FOAdvisor.checkAlerts = function() calls = calls + 1 return 0 end
    FOAdvisor.listener:loadMap()
    FOAdvisor.listener:update(9999)
    out.before = calls
    FOAdvisor.listener:update(1)
    out.at = calls
    FOAdvisor.listener:update(9999)
    out.again = calls
    FOAdvisor.listener:update(1)
    out.second = calls
    -- a multiplayer client leaves it to the server
    local mission = g_currentMission
    local isServer = mission.getIsServer
    mission.missionDynamicInfo.isMultiplayer = true
    mission.getIsServer = function() return false end
    FOAdvisor.listener:update(20000)
    out.client = calls
    mission.getIsServer = isServer
    mission.missionDynamicInfo.isMultiplayer = false
    FOAdvisor.checkAlerts = check
    FOAdvisor.timer = FOAdvisor.CHECK_MS
    return out
end)()""")
check(r.before == 0 and r.at == 1 and r.again == 1 and r.second == 2 and r.client == 2,
      "ADV-068 the server (single player: the game) checks the alerts every 10 seconds; a client doesn't",
      f"{r.before} {r.at} {r.again} {r.second} {r.client}")
lua.execute("FOData.invalidate()")
