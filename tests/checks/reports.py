# Checks of the Reports module (run inside tests/test_offline.py with its globals: lua, check, inspect, lua_table, g, ROOT).
# The fake data is in tests/fake/reports.lua (health history, yesterday's harvest / repair / breakdown, kept briefings).

REPORT_TABS = ["briefing", "review", "health", "fieldmap", "ranking"]


def reports_tabs_build(label):
    for tab in REPORT_TABS:
        result = inspect("reports", tab)
        errs = list(result.errors.values())
        probs = list(result.problems.values())
        check(not errs and not probs, f"REP-100 reports/{tab} builds {label}", " | ".join(errs + probs)[:300])
        check(result.rows > 0 or tab == "review", f"REP-100 reports/{tab} has rows {label}", str(result.rows))


lua.execute("FOData.invalidate()")

# farm health: a score, five parts with reasons, tips that open a module
health = lua.eval("""(function()
    local h = FOReports.getHealth()
    local out = {score = h.score, parts = #h.parts, tips = #h.tips, problems = {}}
    for _, part in ipairs(h.parts) do
        if part.score < 0 or part.score > 100 then table.insert(out.problems, "part " .. part.id .. " out of range") end
        if #(part.reasons or {}) == 0 then table.insert(out.problems, "part " .. part.id .. " has no reasons") end
    end
    for _, tip in ipairs(h.tips) do
        if tip.points < 1 or tip.module == nil or tip.tab == nil or FarmOps.getModule(tip.module) == nil then
            table.insert(out.problems, "tip " .. tostring(tip.text))
        end
    end
    out.problems = table.concat(out.problems, ", ")
    return out
end)()""")
check(health.score is not None and 0 <= health.score <= 100, "REP-040 reports: health score 0..100", str(health.score))
check(health.parts == 5, "REP-040 reports: every health part counts on the fake farm", str(health.parts))
check(health.tips > 0, "REP-047 reports: health tips", str(health.tips))
check(health.problems == "", "REP-046 reports: health parts and tips are sound", health.problems)

# the daily health sampler ran for both farms (test_offline's server log check runs every sampler once)
sampled = lua.eval("""(function()
    local a, b = FOServerLog.get("farmHealth", 1), FOServerLog.get("farmHealth", 2)
    local last = a[#a]
    return tostring(#a > 21 and last ~= nil and last.day == 52 and last.s ~= nil) .. "," .. tostring(#b)
end)()""")
check(sampled.startswith("true,") and sampled != "true,0", "REP-048 reports: farmHealth sampler runs for every farm", sampled)
check(lua.eval("FOReports.getHealthTrend(7) ~= nil"), "REP-049 reports: health trend from the server's daily scores")

# the briefing: today has both parts, yesterday's harvest / repair / breakdown are found, the range is limited
brief = lua.eval("""(function()
    FOData.invalidate()
    local today = FarmOps.now().monotonicDay
    local b = FOReports.getBriefing(today)
    local kinds = {}
    for _, item in ipairs(b.items) do kinds[#kinds + 1] = item.sec .. ":" .. item.k end
    return {kinds = table.concat(kinds, " "), headline = b.headline, future = FOReports.getBriefing(today + 1) == nil,
            old = FOReports.getBriefing(today - 8) == nil, kept = FOReports.getBriefing(today - 1) ~= nil and FOReports.getBriefing(today - 1).stored,
            gap = FOReports.getBriefing(today - 3) ~= nil and not FOReports.getBriefing(today - 3).stored}
end)()""")
for kind in ["y:money", "y:harvest", "y:repair", "y:broke", "y:animals", "t:jobs", "t:weather", "t:contract", "t:reminder"]:
    check(kind in brief.kinds.split(" "), f"REP-002, REP-003 reports: briefing has {kind}", brief.kinds)
check(brief.future and brief.old, "REP-001 reports: no briefing for tomorrow or more than 7 days back")
check(brief.kept and brief.gap, "REP-004 reports: kept briefings and a day this PC missed")
check("rain from 12:00" in brief.headline and "MISSING" not in brief.headline, "REP-005 reports: briefing headline", brief.headline)

# the notification at the set hour: once a day, only with the setting on; the day is kept on this PC
sent = lua.eval("""(function()
    local before, popups = #FONotify.list, #notifications
    FOReports.lastBriefingDay, FOReports.pendingDay, FOReports.timer = nil, nil, 0
    FOReports.briefings[FarmOps.now().monotonicDay] = nil
    FOReports.update(5000)
    local first = FONotify.list[1]
    local once = #FONotify.list == before + 1 and first.category == "briefing" and first.module == "reports" and #notifications == popups + 1
    FOReports.timer = 0
    FOReports.update(5000)
    local twice = #FONotify.list == before + 1
    FOSettings.set("notifyBriefing", false)
    FOReports.lastBriefingDay, FOReports.pendingDay, FOReports.timer = nil, nil, 0
    FOReports.update(5000)
    local off = #FONotify.list == before + 1 and FOReports.lastBriefingDay == FarmOps.now().monotonicDay
    FOSettings.set("notifyBriefing", true)
    FOReports.save()
    FOReports.load()
    local kept = FOReports.briefings[FarmOps.now().monotonicDay] ~= nil and #FOReports.briefings[FarmOps.now().monotonicDay].items > 0
    return tostring(once) .. "," .. tostring(twice) .. "," .. tostring(off) .. "," .. tostring(kept) .. "," .. tostring(first and first.title)
end)()""")
check(sent.startswith("true,true,true,true,"), "REP-007, REP-008 reports: briefing notification once a day, setting, kept after save/load", sent)

# year review, field results, weather
check(lua.eval("FOReports.getYearReview(2).money.count > 0 and #FOReports.getYearReview(1).harvest.crops > 0"),
      "REP-020 reports: year review reads both years")
check(lua.eval("FOReports.getFieldResults()[1] ~= nil and FOReports.getFieldResults()[1].avgProfit ~= nil"),
      "REP-081 reports: field 1 has a profit per ha")
check(lua.eval("FOReports.readWeather().wetIn == 4"), "REP-006 reports: rain in 4 hours seen")

# Home > Overview: the Farm health tile
lua.execute('FOScreen.open("home", "overview")')
tile = lua.eval("""(function()
    for _, kpi in ipairs(FOScreen.instance.view.kpis or {}) do
        if kpi.label == FarmOps.text("rep_homeHealth") then return kpi.value end
    end
    return nil
end)()""")
check(tile is not None and "/ 100" in tile, "HOME-013, REP-050 reports: Farm health tile on Home > Overview", str(tile))
check(lua.eval("#FOScreen.instance.view.kpis") <= 5, "HOME-014, REP-050 reports: Home > Overview keeps at most 5 tiles")

# the Advisor may or may not be there: every tab builds without it and with it (costs, price alerts)
lua.execute("""
    reportsSavedAdvisor = {}
    for _, name in ipairs({"getCropCosts", "getAlertsReached", "getCropMargin", "getBestLand"}) do
        reportsSavedAdvisor[name] = FOAdvisor[name]
        FOAdvisor[name] = nil
    end
    FOData.invalidate()
""")
reports_tabs_build("without the Advisor")
lua.execute("""
    FOAdvisor.getCropCosts = function(name)
        return {seed = 300, fertilizer = 250, lime = 40, herbicide = 90, fuel = 120, wage = 0, total = 800}
    end
    FOAdvisor.getAlertsReached = function()
        return {{good = "WHEAT", title = "Wheat", price = 0.52, target = 0.5, above = true, station = "Grain mill"}}
    end
    FOData.invalidate()
""")
reports_tabs_build("with the Advisor")
with_advisor = lua.eval("""(function()
    local b = FOReports.getBriefing()
    local price = FOReports.findItem(b, "price")
    local r = FOReports.getFieldResults()[1]
    return tostring(price ~= nil and price.title == "Wheat") .. "," .. tostring(r ~= nil and r.last ~= nil and r.last.value ~= nil and r.last.value.source)
end)()""")
check(with_advisor == "true,advisor", "REP-082, REP-101 reports: uses the Advisor's costs and price alerts when it has them", with_advisor)
lua.execute("""
    for name, fn in pairs(reportsSavedAdvisor) do FOAdvisor[name] = fn end
    FOAdvisor.getCropCosts = reportsSavedAdvisor.getCropCosts
    FOAdvisor.getAlertsReached = reportsSavedAdvisor.getAlertsReached
    FOData.invalidate()
""")

# the chart views (review by month, health trend) and every map metric build
modes = lua.eval("""(function()
    local screen = FOScreen.instance
    local out = {}
    FOScreen.open("reports", "review")
    local function stateOf(tab)
        return screen:getTabState(FarmOps.getModule("reports"), tab)
    end
    for _, t in ipairs(FarmOps.getModule("reports").tabs) do
        if t.id == "review" then stateOf(t).chart = true end
        if t.id == "health" then stateOf(t).mode = 2 end
    end
    for _, id in ipairs({"review", "health"}) do
        local before = #errors
        FOScreen.open("reports", id)
        out[#out + 1] = id .. "=" .. tostring(screen.view.main) .. ":" .. tostring(#errors - before)
    end
    for _, t in ipairs(FarmOps.getModule("reports").tabs) do
        if t.id == "review" then stateOf(t).chart = false end
        if t.id == "health" then stateOf(t).mode = 1 end
        if t.id == "fieldmap" then
            for m = 1, 3 do
                stateOf(t).metric = m
                local before = #errors
                FOScreen.open("reports", "fieldmap")
                out[#out + 1] = "map" .. m .. "=" .. tostring(#screen.view.map.legend) .. ":" .. tostring(#errors - before)
            end
            stateOf(t).metric = 1
        end
    end
    return table.concat(out, " ")
end)()""")
check(modes.split(" ")[:2] == ["review=chart:0", "health=chart:0"] and all(p.endswith(":0") for p in modes.split(" ")),
      "REP-060, REP-024, REP-049 reports: chart views and every map metric build", modes)
