# Checks of the Advisor module (scripts/data/FOAdvisor.lua, scripts/views/FOViewAdvisor.lua) and its integration in
# the Crop plan and the Market. Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).
# Fake data: tests/fake/advisor.lua (farmland 9 and 10 for sale, price alerts), fields.lua (harvest records),
# economy.lua (loan 50,000 with 90-96 interest a day), market.lua (prices, seasonal factors, recorded prices).

lua.execute("FarmOps.settings.advPriceBasis = 'best'; FarmOps.settings.advCountWage = false; FOData.invalidate()")

# every tab has rows (the pictures show something), no errors
for tab in ["overview", "margins", "land", "loan", "alerts"]:
    result = inspect("advisor", tab)
    check(result.rows > 0, f"ADV-082 advisor/{tab} shows rows", str(result.rows))
    check(not list(result.errors.values()), f"ADV-082 advisor/{tab} builds without errors", " | ".join(result.errors.values())[:300])

# the shared interface: a crop margin with every field Reports uses
m = lua.eval("FOAdvisor.getCropMargin('WHEAT')")
check(m is not None, "ADV-025 getCropMargin(WHEAT) returns a margin")
if m is not None:
    fields = ["fruitName", "title", "yieldPerHa", "unit", "price", "revenuePerHa", "costPerHa", "costs", "marginPerHa", "hoursPerHa"]
    check(all(m[k] is not None for k in fields) and m.isEstimate is True, "ADV-024 crop margin has every field and says it is an estimate",
          str([k for k in fields if m[k] is None]))
    costs = m.costs
    parts = ["seed", "fertilizer", "lime", "herbicide", "fuel", "wage"]
    check(all(costs[k] is not None for k in parts), "ADV-014 crop margin has every cost part")
    total = sum(costs[k] for k in parts)
    check(abs(total - m.costPerHa) < 0.01, "ADV-014 costs add up to the cost per ha", f"{total} vs {m.costPerHa}")
    check(abs(m.revenuePerHa - m.costPerHa - m.marginPerHa) < 0.01, "ADV-015 margin = revenue - costs")
    # fields.lua records wheat at 95 % of its base yield (other fakes may add more seasons): the farm's own average
    ratio = lua.eval("(function() local r = FOAdvisor.recordedYield(FOCrops.byName('WHEAT')) return r end)()")
    check(m.recorded is True and ratio is not None and 0.5 < ratio < 1.5 and abs(m.yieldPerHa - 10000 * ratio) < 0.01,
          "ADV-012 wheat yield is the farm's own recorded average x the base yield", f"{m.yieldPerHa} {ratio}")
    check(abs(m.revenuePerHa - m.yieldPerHa * m.price) < 0.01, "ADV-011 revenue = yield x price")
    check(costs.wage == 0, "ADV-019 the helper wage is not counted by default")
c = lua.eval("FOAdvisor.getCropCosts('WHEAT')")
check(c is not None and m is not None and abs(c.total - m.costPerHa) < 0.01, "ADV-025 getCropCosts has the same total")
check(lua.eval("FOAdvisor.getCropMargin('NOPE') == nil and FOAdvisor.getCropCosts(nil) == nil"), "ADV-025 unknown crops give nil")
barley = lua.eval("FOAdvisor.getCropMargin('BARLEY')")
check(barley is not None and abs(barley.yieldPerHa - 10000) < 1 and barley.recorded is False,
      "ADV-013 a crop without records uses its base yield", str(barley and barley.yieldPerHa))
grass = lua.eval("FOAdvisor.marginOf('GRASS')")
check(grass is not None and grass.costs.seed == 0, "ADV-016 a regrowing crop has no seed costs")

# the helper wage setting adds the wage for the work hours
lua.execute("FarmOps.settings.advCountWage = true; FOData.invalidate()")
mw = lua.eval("FOAdvisor.getCropMargin('WHEAT')")
check(mw.costs.wage > 0 and abs(mw.costs.wage - mw.hoursPerHa * lua.eval("FOFleet.helperWagePerHour()")) < 0.01,
      "ADV-019 counting the wage adds hours x the helper wage", str(mw.costs.wage))
lua.execute("FarmOps.settings.advCountWage = false; FarmOps.settings.advFuelPerHour = 40; FOData.invalidate()")
mf = lua.eval("FOAdvisor.getCropMargin('WHEAT')")
diesel = lua.eval("FOFleet.dieselPrice()")
check(abs(mf.costs.fuel - mf.hoursPerHa * 40 * diesel) < 0.01, "ADV-018 a fixed fuel use per hour counts hours x l/h x diesel")
lua.execute("FarmOps.settings.advFuelPerHour = 0; FOData.invalidate()")

# price bases: average of the recorded prices, best month by the seasonal factors
best = lua.eval("FOAdvisor.marginOf('WHEAT', 'best')")
avg = lua.eval("FOAdvisor.marginOf('WHEAT', 'average')")
season = lua.eval("FOAdvisor.marginOf('WHEAT', 'season')")
check(best.basis == "best" and abs(best.price - 0.5424) < 1e-6, "ADV-020 best price basis = today's best price", str(best.price))
check(avg.basis == "average" and 0.40 < avg.price < 0.46, "ADV-020 average basis = recorded average", str(avg.price))
check(season.basis == "season" and season.price > best.price * 0.9 and season.basisExtra is not None, "ADV-020 season basis = best month ahead",
      f"{season.price} {season.basisExtra}")
check(lua.eval("FOAdvisor.marginOf('SUGARBEET', 'average').basis") == "best", "ADV-021 a crop without recorded prices falls back to the best price")

# the margins tab switches the basis with Extra 2
lua.execute("""
    FOScreen.open("advisor", "margins")
    local s = FOScreen.instance
    s.view.tabAction.run(s.ctx)
    advBasisAfter = s.ctx.state.basis
    s.ctx.state.basis = nil
""")
check(lua.eval("advBasisAfter") == "average", "ADV-022 Extra 2 in Crop margins switches the price basis", str(lua.eval("advBasisAfter")))

# farmland for sale: ranked by payback, land without a field last
land = lua.eval("FOAdvisor.getLand()")
ids = [land[i + 1].farmlandId for i in range(len(land))]
check({8, 9, 10} <= set(ids), "ADV-030 every farmland for sale is listed", str(ids))
has_payback = [land[i + 1].paybackYears is not None for i in range(len(land))]
check(lua.eval("FOAdvisor.landById(10).paybackYears") is None and has_payback == sorted(has_payback, reverse=True),
      "ADV-033 land without a field has no payback and comes last")
paybacks = [land[i + 1].paybackYears for i in range(len(land)) if land[i + 1].paybackYears is not None]
check(paybacks == sorted(paybacks) and len(paybacks) == 2, "ADV-032 land is ranked by payback", str(paybacks))
first = land[1]
best_crop = lua.eval("FOAdvisor.getBestCrops(1)[1]")
expected = (best_crop.revenuePerHa * (first.potential or 1) - best_crop.costPerHa) * first.fieldHa
check(abs(first.marginPerYear - expected) < 0.01 and abs(first.paybackYears - first.price / first.marginPerYear) < 1e-6,
      "ADV-031 payback = price / (best crop's margin x PF potential x field area)")
bl = lua.eval("FOAdvisor.getBestLand()")
check(bl is not None and bl.farmlandId == first.farmlandId and bl.title is not None and bl.price > 0 and bl.paybackYears > 0,
      "ADV-037 getBestLand returns the best deal")
check(first.distance is not None and first.distance > 0, "ADV-030 distance to the nearest own field")
check(lua.eval("FOAdvisor.getBestCrops(5)[1].skipped") is False and
      all(not x.skipped for x in lua.eval("FOAdvisor.getBestCrops(5)").values()), "ADV-023 the best crops leave out crops the farm skips")

# the land card: buy opens the existing buy flow (Fields > Farmlands with the field selected)
lua.execute("""
    FOScreen.open("advisor", "land", 9)
    local s = FOScreen.instance
    local detail = s.detail
    advLandActions = #detail.actions
    detail.actions[2].run(s.row, s.ctx)
    advAfterBuy = s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.ctx.state.selectedKey)
    FOScreen.open("advisor", "land", 10)
    advNoFieldBuy = tostring(FOScreen.instance.detail.actions[2].enabled)
""")
check(lua.eval("advAfterBuy") == "fields/farmlands/9", "ADV-035 buying opens Fields > Farmlands at the land's field", str(lua.eval("advAfterBuy")))
check(lua.eval("advNoFieldBuy") == "false", "ADV-036 land without a field can't be bought from here")

# the loan: the rate the game charged (93 a day on 50,000 over a 36-day year), the repayment that keeps the buffer
a = lua.eval("FOAdvisor.getLoanAdvice()")
check(a.rateSource == "measured" and abs(a.rate - 93 / 50000 * 36) < 1e-6, "ADV-041 interest rate from the game's charges", f"{a.rate} {a.rateSource}")
check(abs(a.perYear - a.rate * a.loan) < 0.01 and abs(a.perMonth * 12 - a.perYear) < 0.01 and abs(a.perDay * 36 - a.perYear) < 0.01,
      "ADV-042 interest per day, month and year")
check(abs(a.buffer - a.monthlyCosts * 1) < 0.01, "ADV-043 safety margin = 1 month of costs by default")
check(a.advice == "repay" and a.repay == 50000 and a.repay % 5000 == 0, "ADV-044 repay advice when the forecast keeps the buffer", f"{a.advice} {a.repay}")
check(a.borrowPays is True, "ADV-048 borrowing pays when the best deal beats the rate")
lua.execute("FarmOps.settings.advLoanSafety = 3; farms[1].money = 30000; FOData.invalidate()")
a2 = lua.eval("FOAdvisor.getLoanAdvice()")
check(a2.repay == 0 and (a2.free >= 0 or (a2.advice == "borrow" and a2.borrow > 0 and a2.borrow % 5000 == 0)),
      "ADV-045 no repayment without the buffer; borrow what is missing", f"{a2.advice} {a2.repay} {a2.free} {a2.borrow}")
lua.execute("farms[1].loanMax = 50000; FOData.invalidate()")
a3 = lua.eval("FOAdvisor.getLoanAdvice()")
check(a3.free >= 0 or a3.advice == "tight", "ADV-046 money gets tight when the game lends no more", f"{a3.advice} {a3.free}")
lua.execute("FarmOps.settings.advLoanSafety = 1; farms[1].money = 193325; farms[1].loanMax = 500000; FOData.invalidate()")
check(lua.eval("FOAdvisor.getLoanAdvice().advice") == "repay", "ADV-047 the loan advice is back to repaying")

# price alerts: reached ones, validation, the server's daily note, the alert and its notification setting
reached = lua.eval("FOAdvisor.getAlertsReached()")
goods = sorted(reached[i + 1].good for i in range(len(reached)))
check(goods == ["MILK", "WHEAT"], "ADV-061 alerts at their target", str(goods))
r1 = reached[1]
check(all(r1[k] is not None for k in ["good", "title", "price", "target", "above", "station"]), "ADV-061 reached alerts have every field")
before = len(lua.eval("FOShared.list('priceAlert')"))
lua.execute("""
    FOShared.put("priceAlert", nil, {good = "NOPE", target = 100, above = true})
    FOShared.put("priceAlert", nil, {good = "WHEAT", target = -5, above = true})
    FOShared.put("priceAlert", nil, {good = "WHEAT", target = 100, above = "yes"})
    FOShared.put("priceAlert", nil, {good = "WHEAT; DROP", target = 100, above = true})
""")
check(len(lua.eval("FOShared.list('priceAlert')")) == before, "ADV-067 invalid price alerts are refused")
written = lua.eval("FOAdvisor.checkAlerts()")
check(written == 3, "ADV-068 the server notes the day of every reached alert (both farms)", str(written))
check(lua.eval("FOAdvisor.checkAlerts()") == 0, "ADV-068 once per alert and in-game day")
today = lua.eval("FarmOps.now().monotonicDay")
wheat = lua.eval("FOShared.get('priceAlert', '1')")
canola = lua.eval("FOShared.get('priceAlert', '2')")
check(wheat.lastDay == today and abs(wheat.lastPrice - 542.4) < 0.01 and canola.lastDay is None, "ADV-068 lastDay only on reached alerts")
check(lua.eval("FOShared.get('priceAlert', '950', 2).lastDay") == today, "ADV-068 another farm's alert is checked too")
lua.execute("FOData.invalidate()")
alerts = [x for x in lua.eval("FOData.getAlerts()").values() if str(x.key).startswith("adv_price_")]
check(len(alerts) == 2 and all(x.category == "priceAlerts" and x.module == "advisor" and str(x.key).endswith("_" + str(today))
                               for x in alerts), "ADV-069 reached alerts are alerts of the category priceAlerts, keyed per day")
lua.execute("""
    advNotes = #notifications
    FarmOps.settings.notifyPriceAlerts = false
    FONotify.push({key = "advTest1", severity = 2, category = "priceAlerts", title = "t", text = "t"})
    advNotesOff = #notifications
    FarmOps.settings.notifyPriceAlerts = true
    FONotify.push({key = "advTest2", severity = 2, category = "priceAlerts", title = "t", text = "t"})
    advNotesOn = #notifications
""")
check(lua.eval("advNotesOff") == lua.eval("advNotes") and lua.eval("advNotesOn") == lua.eval("advNotes") + 1,
      "ADV-070, CORE-161 the setting notifyPriceAlerts switches the pop-ups")

# add, change target, change direction, delete
lua.execute("""
    FOAdvisor.addAlert("SOYBEAN", 900, true)
    FOData.invalidate()
    for _, a in ipairs(FOAdvisor.getAlerts()) do if a.good == "SOYBEAN" then advSoy = a end end
    FOAdvisor.changeAlert(advSoy, {target = 700})
    FOData.invalidate()
    advSoy2 = FOAdvisor.alertByKey(advSoy.key)
    FOAdvisor.changeAlert(advSoy2, {above = false})
    FOData.invalidate()
    advSoy3 = FOAdvisor.alertByKey(advSoy.key)
    FOAdvisor.removeAlert(advSoy3)
    FOData.invalidate()
    advSoyGone = FOAdvisor.alertByKey(advSoy.key) == nil
""")
check(lua.eval("advSoy2.target") == 700 and lua.eval("advSoy2.reached") is True, "ADV-063 change target (soybeans at 824 are above 700)")
check(lua.eval("advSoy3.above") is False and lua.eval("advSoy3.reached") is False, "ADV-063 change direction")
check(lua.eval("advSoyGone") is True, "ADV-063 delete an alert")

# Market > Prices: the "Price alert" action opens Advisor > Price alerts with the good picked
lua.execute("""
    local wheat = g_fillTypeManager:getFillTypeIndexByName("WHEAT")
    FOScreen.open("market", "prices", wheat)
    local s = FOScreen.instance
    advMarketAction = nil
    for _, action in ipairs(s.detail.actions or {}) do
        if action.text == FarmOps.text("adv_priceAlert") then advMarketAction = action end
    end
    advMarketCount = #(s.detail.actions or {})
    if advMarketAction ~= nil then advMarketAction.run(s.row, s.ctx) end
    advPicked = s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.row ~= nil and s.row.key)
""")
check(lua.eval("advMarketAction") is not None and lua.eval("advMarketCount") <= 3, "MKT-006 Market > Prices has a Price alert action")
check(lua.eval("advPicked") == "advisor/alerts/good_WHEAT", "MKT-006 it opens the alerts with the good picked", str(lua.eval("advPicked")))
# adding from the pick list (the text dialog answers 480)
lua.execute("""
    dialogAnswers.text = "480"
    local s = FOScreen.instance
    s.detail.actions[1].run(s.row, s.ctx)
    dialogAnswers.text = nil
    FOData.invalidate()
    advAddedWheat = 0
    for _, a in ipairs(FOAdvisor.getAlerts()) do if a.good == "WHEAT" and a.target == 480 then advAddedWheat = advAddedWheat + 1 end end
    advModeAfter = s.ctx.state.mode
""")
check(lua.eval("advAddedWheat") == 1 and lua.eval("advModeAfter") == "alerts", "ADV-062 an alert added from the pick list", str(lua.eval("advAddedWheat")))
lua.execute("""
    for _, a in ipairs(FOAdvisor.getAlerts()) do if a.target == 480 then FOAdvisor.removeAlert(a) end end
    FOData.invalidate()
""")

# Crop plan: suggestions ranked by the Advisor's margin, and the reason says so
plan = lua.eval("(function() local b, v, c, basis = FOViewPlan.suggest(FOFields.byId(3), 3) return {b = b and b.name, v = v, basis = basis} end)()")
mb = lua.eval(f"FOAdvisor.getCropMargin('{plan.b}')") if plan.b else None
check(plan.basis == "margin" and mb is not None and abs(plan.v - mb.marginPerHa) < 0.01, "PLAN-122, ADV-080 crop suggestions use the margin per ha",
      f"{plan.b} {plan.v} {plan.basis}")
lua.execute("""
    FOScreen.open("plan", "why", 3)
    local s = FOScreen.instance
    -- year 4: nothing planned and nothing growing then, so the tab suggests a crop
    s.ctx.state.yearIndex = 3
    s:rebuild(false)
    advWhyNotes = s.detail ~= nil and s.detail.notes or ""
    s.ctx.state.yearIndex = 1
""")
check(lua.eval("FarmOps.text('adv_planBasisMargin')") in lua.eval("advWhyNotes"), "PLAN-244, ADV-080 the reason names the margin as the basis")

# settings of the module
groups = [d.key for d in lua.eval("FOSettings.DEFS").values() if d.group == "advisor"]
check(sorted(groups) == sorted(["advPriceBasis", "advCountWage", "advFuelPerHour", "advLoanSafety", "notifyPriceAlerts"]),
      "ADV-081 the Advisor's settings are on Settings > Modules", str(groups))
result = inspect("settings", "modules")
check(not list(result.errors.values()), "ADV-081 Settings > Modules builds with the Advisor's settings")
