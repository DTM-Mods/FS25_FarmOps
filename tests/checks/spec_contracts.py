# Contracts module (docs/specs/contracts.md, CON-001 to CON-108): the fake missions of tests/fake/contracts.lua as
# Available, Best per hour, Active, Finished, Profit and the Board show them, the job estimate, accepting through the
# game's start event, the contract alerts and the admin's contracts-per-farm limit. Runs inside tests/test_offline.py with
# its globals (lua, check, ...). Every change to the fakes is undone before the next check.

lua.execute("""
SPCO = {}
function SPCO.view(moduleId, tabId)
    FOData.invalidate()
    FOScreen.open(moduleId, tabId)
    return FOScreen.instance.view
end
function SPCO.row(view, key)
    for _, row in ipairs(view.rows or {}) do
        if row.key == key then return row end
    end
end
function SPCO.detail(view, key)
    return view.detail(SPCO.row(view, key), FOScreen.instance.ctx)
end
function SPCO.actionText(detail, key)
    for _, a in ipairs(detail.actions or {}) do
        if a.text == FarmOps.text(key) then return a end
    end
end
-- runs a card's action; returns where the window went and the toast it showed
function SPCO.run(action, row)
    local s = FOScreen.instance
    s.toastText.text = ""
    action.run(row, s.ctx)
    local state = s:getTabState(s.module, s.tab)
    return s.module.id .. "/" .. s.tab.id .. "/" .. tostring(state.selectedKey), s.toastText.text
end
function SPCO.extra2()
    FOScreen.instance:onClickExtra2()
    return FOScreen.instance.view
end
function SPCO.kpis(view)
    local k = {}
    for i, kpi in ipairs(view.kpis) do k[i] = tostring(kpi.value) .. "|" .. tostring(kpi.sub) end
    return table.concat(k, ";")
end
function SPCO.mission(key)
    for _, m in ipairs(g_missionManager.missions) do
        if "c" .. m:getUniqueId() == key then return m end
    end
end
""")

# ---------------------------------------------------------------------------------------------------------------------
# Available (CON-001 to CON-010)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local view = SPCO.view("contracts", "available")
    -- back to "all"
    for _ = 1, 6 do
        if FOScreen.instance:getTabState(FOScreen.instance.module, FOScreen.instance.tab).filterType == nil then break end
        view = SPCO.extra2()
    end
    local keys = {}
    for _, row in ipairs(view.rows) do keys[#keys + 1] = row.key end
    table.sort(keys)
    out.keylist = table.concat(keys, ",")
    local plow = SPCO.row(view, "cmission1")
    local c = FOContracts.byKey("cmission1")
    out.plowCells = table.concat({plow.cells.contract, plow.cells.field, plow.cells.area, plow.cells.reward.text, plow.cells.lease,
        plow.cells.net.text, plow.cells.left.text}, "|")
    out.plowWant = table.concat({"Plowing", "8", FarmOps.formatArea(3.3, 2), FarmOps.formatMoney(c.reward), FarmOps.formatMoney(c.vehicleCosts),
        FarmOps.formatMoney(c.reward - c.vehicleCosts), FOContracts.formatLeft(3 * 1440 + 200)}, "|")
    local stones = SPCO.row(view, "cmission4")
    local s = FOContracts.byKey("cmission4")
    out.stonesNet = stones.cells.net.text == FarmOps.formatMoney(s.reward) and stones.cells.lease.text == "-"
    out.net = c.net == c.reward - c.vehicleCosts and s.net == s.reward
    out.sortKey = view.sort.key
    out.sortDesc = view.sort.desc == true
    -- tiles
    out.kpis = SPCO.kpis(view)
    local best, bestNet = 0, 0
    for _, a in ipairs(FOContracts.getAvailable()) do best = math.max(best, a.reward) bestNet = math.max(bestNet, a.net) end
    local h = FOContracts.byKey("cmission3")
    out.kpisWant = table.concat({"4|" .. T("con_kpiTypes", 4), FarmOps.formatMoney(best) .. "|" .. h.title .. "  ·  " .. h.location,
        FarmOps.formatMoney(bestNet) .. "|" .. T("con_kpiBestNetSub"), "2 / 5|" .. T("con_kpiMineSub"),
        "3|" .. T("con_kpiOffered", FarmOps.formatMoney(10164 + 13200 + 23595 + 3971, true))}, ";")
    local limit = MissionManager.MAX_MISSIONS_PER_FARM
    MissionManager.MAX_MISSIONS_PER_FARM = 4
    view = SPCO.view("contracts", "available")
    out.limitTile = view.kpis[4].value .. "|" .. view.kpis[4].sub
    out.limitTileWant = "2 / 4|" .. T("con_limitReachedShort")
    MissionManager.MAX_MISSIONS_PER_FARM = limit
    -- CON-004: Extra 2 filters by contract type, by name
    view = SPCO.view("contracts", "available")
    local counts, texts = {}, {}
    for i = 1, 5 do
        view = SPCO.extra2()
        counts[i] = #view.rows .. ":" .. (view.rows[1] ~= nil and view.rows[1].cells.contract or "-")
        texts[i] = view.tabAction.text
    end
    out.counts = table.concat(counts, ",")
    out.texts = table.concat(texts, "|")
    out.textsWant = table.concat({T("ui_filter", "Fertilizing"), T("ui_filter", "Harvesting"), T("ui_filter", "Plowing"),
        T("ui_filter", "Stone picking"), T("ui_filter", T("ui_all"))}, "|")
    -- CON-007: the card
    view = SPCO.view("contracts", "available")
    local d = SPCO.detail(view, "cmission3")
    local labels = {}
    for _, line in ipairs(d.lines) do labels[#labels + 1] = line.label .. "=" .. tostring(line.value) end
    out.lines = table.concat(labels, ";")
    out.lineCount = #d.lines
    out.linesWant = table.concat({T("con_reward") .. "=" .. FarmOps.formatMoney(h.reward),
        T("con_perHa") .. "=" .. T("ui_perHa", FarmOps.formatMoney(h.reward / h.areaHa)),
        T("con_leaseCost") .. "=" .. FarmOps.formatSignedMoney(-h.vehicleCosts), T("con_netLeased") .. "=" .. FarmOps.formatMoney(h.net),
        T("con_vehicles") .. "=3", T("con_timeLeft") .. "=" .. FOContracts.formatLeft(2 * 1440), T("con_withOwn") .. "="}, ";")
    out.estimate = string.find(out.lines, T("con_perHourBorrow") .. "=", 1, true) ~= nil
    -- the game's own details after ours (stone picking: no estimate, room for them)
    local ds = SPCO.detail(view, "cmission4")
    local game = {}
    local header = false
    for _, line in ipairs(ds.lines) do
        if header then game[#game + 1] = line.label .. "=" .. line.value end
        if line.label == T("con_gameDetails") then header = true end
    end
    out.gameDetails = table.concat(game, ";")
    local gd = {}
    for _, d2 in ipairs(SPCO.mission("cmission4"):getDetails()) do gd[#gd + 1] = d2.title .. "=" .. d2.value end
    out.gameDetailsWant = table.concat(gd, ";")
    -- a contract with many game details: at most 13 lines
    local m = SPCO.mission("cmission4")
    local details = m.getDetails
    m.getDetails = function()
        local list = {}
        for i = 1, 20 do list[i] = {title = "Detail " .. i, value = tostring(i)} end
        return list
    end
    view = SPCO.view("contracts", "available")
    out.manyLines = #SPCO.detail(view, "cmission4").lines
    m.getDetails = details
    -- CON-010: Show on map
    view = SPCO.view("contracts", "available")
    d = SPCO.detail(view, "cmission3")
    out.map = SPCO.run(SPCO.actionText(d, "ui_showOnMap"), SPCO.row(view, "cmission3"))
    return out
end)()""")
check(out.keylist == "cmission1,cmission2,cmission3,cmission4", "CON-001 Available lists every contract on offer no farm has taken",
      out.keylist)
check(out.plowCells == out.plowWant, "CON-001 a row shows type, field, area, reward, borrowing cost, net and time left",
      f"{out.plowCells} vs {out.plowWant}")
check(out.net and out.stonesNet, "CON-002 net = reward - borrowing cost when the contract offers vehicles, else the reward")
check(out.sortKey == "net" and out.sortDesc, "CON-003 the list starts sorted by net, highest first", f"{out.sortKey} {out.sortDesc}")
check(out.counts.split(",")[:4] == ["1:Fertilizing", "1:Harvesting", "1:Plowing", "1:Stone picking"]
      and out.counts.split(",")[4].startswith("4:"),
      "CON-004 Extra 2 filters by contract type: each type in turn by name, then all again", out.counts)
check(out.texts == out.textsWant, "CON-004 the button names the filter", out.texts)
check(out.kpis == out.kpisWant, "CON-005 tiles: on offer, best reward, best net, running against the limit, borrowed vehicles",
      f"{out.kpis} vs {out.kpisWant}")
check(out.limitTile == out.limitTileWant, "CON-005 the running tile says limit reached", out.limitTile)
check(out.lines.startswith(out.linesWant) and out.estimate and out.lineCount <= 13
      and out.gameDetails == out.gameDetailsWant and out.gameDetails != "",
      "CON-007 the card: reward, per ha, borrowing cost, net, vehicles, time left, the estimate and the game's details",
      f"{out.lines} | {out.gameDetails}")
check(out.manyLines == 13, "CON-007 the card has 13 lines at most", str(out.manyLines))
check(out.map == "map/crops/3", "CON-010 Show on map opens Map > Crops at the contract's field", out.map)

# CON-006: time left and its color
out = lua.eval("""(function()
    local T = FarmOps.text
    local F = FOContracts.formatLeft
    local texts = table.concat({F(3 * 1440 + 200), F(300), F(59.5), F(0), F(-5), F(nil)}, "|")
    local want = table.concat({T("con_leftDays", 3, 3), T("con_leftHours", 5, 0), T("con_leftHours", 0, 59), T("con_expired"),
        T("con_expired"), T("con_noDeadline")}, "|")
    local c = FOContracts.leftColor
    local colors = table.concat({c({minutesLeft = 59}), c({minutesLeft = 60}), c({minutesLeft = 359}), c({minutesLeft = 360}),
        c({minutesLeft = nil})}, ",")
    local view = SPCO.view("contracts", "available")
    local fert = SPCO.row(view, "cmission2")
    return {texts = texts, want = want, colors = colors, badge = fert.cells.left.color}
end)()""")
check(out.texts == out.want, "CON-006 time left reads d h or h min, expired at 0, no deadline without one", f"{out.texts} vs {out.want}")
check(out.colors == "bad,warn,warn,good,faint" and out.badge == "good",
      "CON-006 time left is red under 1 game hour and orange under 6", f"{out.colors} {out.badge}")

# CON-008 / CON-009: accepting
out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local function accept(key, textKey)
        local view = SPCO.view("contracts", "available")
        local d = SPCO.detail(view, key)
        local _, toast = SPCO.run(SPCO.actionText(d, textKey), SPCO.row(view, key))
        return toast
    end
    -- allowed: a Yes naming contract, place and reward (and the borrowing cost), then the game's start event
    local sent = #sentToServer
    local logCount = #logs
    out.okToast = accept("cmission1", "con_acceptLease")
    local ev = sentToServer[sent + 1]
    out.event = ev ~= nil and ev.kind == "MissionStartEvent" and ev.mission == SPCO.mission("cmission1") and ev.farmId == 1
        and ev.spawnVehicles == true
    local c = FOContracts.byKey("cmission1")
    out.asked = logs[logCount + 1] == "YesNoDialog: " .. T("con_confirmLease", c.title, c.location, FarmOps.formatMoney(c.reward),
        FarmOps.formatMoney(c.vehicleCosts))
    sent = #sentToServer
    logCount = #logs
    accept("cmission4", "con_acceptOwn")
    ev = sentToServer[sent + 1]
    out.ownEvent = ev ~= nil and ev.spawnVehicles == false
    local s = FOContracts.byKey("cmission4")
    out.askedOwn = logs[logCount + 1] == "YesNoDialog: " .. T("con_confirmAccept", s.title, s.location, FarmOps.formatMoney(s.reward))
    -- a No sends nothing
    sent = #sentToServer
    dialogAnswers.yes = false
    accept("cmission4", "con_acceptOwn")
    dialogAnswers.yes = nil
    out.noSends = #sentToServer == sent
    -- refused: no permission, no longer free, limit reached, no room for the vehicles
    sent = #sentToServer
    g_currentMission.getHasPlayerPermission = function(_, name) return name ~= "manageContracts" end
    out.noPermission = accept("cmission1", "con_acceptOwn")
    g_currentMission.getHasPlayerPermission = nil
    local m = SPCO.mission("cmission1")
    m.status = MissionStatus.RUNNING
    m.farmId = 2
    local view = SPCO.view("contracts", "available")
    m.status = MissionStatus.CREATED
    m.farmId = nil
    -- the card was built while it was free; it is taken when the player presses the button
    view = SPCO.view("contracts", "available")
    local d = SPCO.detail(view, "cmission1")
    m.status = MissionStatus.RUNNING
    local _, taken = SPCO.run(SPCO.actionText(d, "con_acceptOwn"), SPCO.row(view, "cmission1"))
    m.status = MissionStatus.CREATED
    out.taken = taken
    local limit = MissionManager.MAX_MISSIONS_PER_FARM
    MissionManager.MAX_MISSIONS_PER_FARM = 4
    out.limit = accept("cmission1", "con_acceptOwn")
    MissionManager.MAX_MISSIONS_PER_FARM = limit
    m.isSpawnSpaceAvailable = function() return false end
    out.noSpace = accept("cmission1", "con_acceptLease")
    out.spaceOwnOk = accept("cmission1", "con_acceptOwn") ~= T("con_noSpace")
    m.isSpawnSpaceAvailable = nil
    out.refusedSends = #sentToServer - sent
    for i = #sentToServer, 1, -1 do
        if sentToServer[i].kind == "MissionStartEvent" then table.remove(sentToServer, i) end
    end
    out.texts = {T("con_acceptSent", "Plowing"), T("ui_notAllowed"), T("con_taken"), T("con_limitReached"), T("con_noSpace")}
    FOData.invalidate()
    return out
end)()""")
want = list(out.texts.values())
check(out.event and out.asked and out.okToast == want[0],
      "CON-008 Accept with borrowed vehicles asks for a Yes naming contract, place, reward and borrowing cost, "
      "then sends the game's start event", f"{out.event} {out.asked} {out.okToast!r}")
check(out.ownEvent and out.askedOwn and out.noSends, "CON-008 Accept (own machines) asks first and sends the event without vehicles",
      f"{out.ownEvent} {out.askedOwn} {out.noSends}")
check(out.noPermission == want[1] and out.taken == want[2] and out.limit == want[3] and out.noSpace == want[4]
      and out.spaceOwnOk and out.refusedSends == 1,
      "CON-009 accepting is refused with a message: no permission, no longer free, limit reached, no room to borrow",
      f"{out.noPermission!r} {out.taken!r} {out.limit!r} {out.noSpace!r} {out.refusedSends}")

# ---------------------------------------------------------------------------------------------------------------------
# Best per hour (CON-020 to CON-027)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local helper = FarmOps.settings.conRankHelper
    FarmOps.settings.conRankHelper = true
    local view = SPCO.view("contracts", "ranking")
    local order = {}
    for _, r in ipairs(FOContracts.getRanking()) do order[#order + 1] = r.contract.key end
    out.order = table.concat(order, ",")
    out.sortKey = view.sort.key
    out.sortDesc = view.sort.desc == true
    local ways = {}
    for _, key in ipairs(order) do ways[#ways + 1] = SPCO.row(view, key).cells.way.text end
    out.ways = table.concat(ways, "|")
    out.waysWant = table.concat({T("con_way_own"), T("con_way_borrow"), T("con_way_own"), T("con_way_none")}, "|")
    local fert = SPCO.row(view, "cmission2")
    local r
    for _, x in ipairs(FOContracts.getRanking()) do if x.contract.key == "cmission2" then r = x end end
    local est = r.est
    out.fertCells = fert.cells.hours .. "|" .. fert.cells.profit .. "|" .. fert.cells.perHour.text
    out.fertWant = FarmOps.formatHours(est.hours) .. "|" .. FarmOps.formatMoney(est.profit) .. "|" .. T("con_moneyPerHour", FarmOps.formatMoney(est.perHour))
    -- CON-022: own machines
    local wage = FOFleet.helperWagePerHour()
    out.wage = wage
    out.ownProfit = est.ownProfit
    out.ownWant = r.contract.reward - est.own.fuelCost - wage * est.own.hours
    out.ownHours = est.ownHours == est.own.hours
    -- CON-023: borrowed vehicles, the widest at the job's speed (plowing: a tractor without a width and a 4 m cultivator)
    local pr
    for _, x in ipairs(FOContracts.getRanking()) do if x.contract.key == "cmission1" then pr = x end end
    local c = pr.contract
    out.borrowHours = pr.est.borrowHours
    out.borrowHoursWant = c.areaHa / (4 * FOFleet.KIND_SPEED.plow * FOFleet.efficiency() / 10)
    out.borrowProfit = pr.est.borrowProfit
    out.borrowWant = c.reward - c.vehicleCosts - wage * pr.est.borrowHours
    local function item(w) return {item = {specs = {workingWidth = w}}} end
    local synthetic = {areaHa = 10, vehicles = {item(3), item(7), item(5), {item = nil}}}
    out.widest = FOContracts.borrowedHours(synthetic, "sow", 2)
    out.widestWant = 10 / (7 * FOFleet.KIND_SPEED.sow * FOFleet.efficiency() / 10)
    out.fallback = FOContracts.borrowedHours({areaHa = 10, vehicles = {{item = nil}}}, "sow", 2)
    out.fallbackWant = 10 / (2 * FOFleet.KIND_SPEED.sow * FOFleet.efficiency() / 10)
    out.default = FOContracts.borrowedHours({areaHa = 10, vehicles = {}}, "sow", nil)
    out.defaultWant = 10 / (FOFleet.DEFAULT_WIDTH * FOFleet.KIND_SPEED.sow * FOFleet.efficiency() / 10)
    -- CON-024: per hour = profit / hours, at least 0.05 h
    out.perHour = est.ownPerHour
    out.perHourWant = est.ownProfit / est.ownHours
    local tiny = {typeName = "plow", title = "Tiny", areaHa = 0.01, reward = 1000, canLease = false, vehicles = {}}
    local te = FOContracts.estimate(tiny)
    out.tinyHours = te.ownHours
    out.tinyPerHour = te.ownPerHour
    out.tinyWant = te.ownProfit / 0.05
    -- CON-025: own when free and pays at least as much; else borrowing
    local hr
    for _, x in ipairs(FOContracts.getRanking()) do if x.contract.key == "cmission3" then hr = x end end
    out.harvestBest = hr.est.best .. "/" .. tostring(hr.est.own.free) .. "/" .. tostring(hr.est.ownPerHour > hr.est.borrowPerHour)
    local cheap = {}
    for k, v in pairs(FOContracts.byKey("cmission1")) do cheap[k] = v end
    cheap.vehicleCosts = 0
    local ce = FOContracts.estimate(cheap)
    out.cheapBest = ce.best .. "/" .. tostring(ce.borrowPerHour > ce.ownPerHour)
    local pe = FOContracts.estimate(FOContracts.byKey("cmission1"))
    out.plowBest = pe.best .. "/" .. tostring(pe.ownPerHour >= pe.borrowPerHour)
    -- own machines busy and nothing to borrow: still own (busy)
    local match = FOFleet.matchJob
    FOFleet.matchJob = function() return {ok = true, hours = 2, fuelCost = 100, free = false, weak = false, names = "Set", width = 3} end
    FOData.invalidate()
    local be = FOContracts.estimate(FOContracts.byKey("cmission4"))
    out.busyBest = be.best
    view = SPCO.view("contracts", "ranking")
    out.busyWay = SPCO.row(view, "cmission4").cells.way.text == T("con_way_ownBusy")
    -- too weak, though it would pay more per hour than borrowing: borrowing
    FOFleet.matchJob = function() return {ok = true, hours = 0.5, fuelCost = 100, free = true, weak = true, names = "Set", width = 3} end
    FOData.invalidate()
    local we = FOContracts.estimate(FOContracts.byKey("cmission1"))
    out.weakBest = we.best .. "/" .. tostring(we.ownPerHour > we.borrowPerHour)
    FOFleet.matchJob = match
    FOData.invalidate()
    -- CON-021: only field work it recognizes, with a known area
    local dead = {typeName = "deadwood", title = "Deadwood", areaHa = 2, reward = 500, canLease = false}
    local byName = {typeName = "cultivateMission", title = "Cultivating", areaHa = 2, reward = 500, canLease = false}
    local noArea = {}
    for k, v in pairs(FOContracts.byKey("cmission2")) do noArea[k] = v end
    noArea.areaHa = nil
    out.dead = FOContracts.estimate(dead) == nil
    out.noArea = FOContracts.estimate(noArea) == nil
    local be2 = FOContracts.estimate(byName)
    out.byName = be2 ~= nil and be2.kind == "cultivate"
    out.byArea = FOContracts.jobKind(FOContracts.byKey("cmission4")) == "stones" and FOContracts.jobKind(FOContracts.byKey("cmission2")) == "fertilize"
    -- a sprayer contract with lime is liming
    local m2 = SPCO.mission("cmission2")
    local fill = m2.fillTypeIndex
    m2.fillTypeIndex = g_fillTypeManager:getFillTypeIndexByName("LIME")
    out.lime = FOContracts.jobKind(FOContracts.byKey("cmission2")) == "lime"
    m2.fillTypeIndex = fill
    -- CON-026: Extra 2 switches the helper wage; a tile shows it
    view = SPCO.view("contracts", "ranking")
    out.wageTile = view.kpis[4].value == T("con_moneyPerHour", FarmOps.formatMoney(wage)) and view.tabAction.text == T("con_rankWageOn")
    view = SPCO.extra2()
    out.setting = FarmOps.settings.conRankHelper
    out.offTile = view.kpis[4].value == T("ui_off") and view.tabAction.text == T("con_rankWageOff")
    local off
    for _, x in ipairs(FOContracts.getRanking()) do if x.contract.key == "cmission2" then off = x end end
    out.offCost = off.est.ownCost
    out.offWant = off.est.own.fuelCost
    view = SPCO.extra2()
    out.backOn = FarmOps.settings.conRankHelper == true
    out.wageDefault = FOSettings.byKey.conRankHelper.default == true
    -- CON-027: the card
    view = SPCO.view("contracts", "ranking")
    local d = SPCO.detail(view, "cmission2")
    local labels = {}
    for _, line in ipairs(d.lines) do labels[#labels + 1] = line.label end
    out.labels = table.concat(labels, "|")
    out.labelsWant = table.concat({T("con_reward"), T("con_timeLeft"), T("con_withOwn"), T("con_ownSet"), T("con_ownTime"), T("con_fuel"),
        T("con_wage"), T("con_profitOwn"), T("con_withBorrowed"), T("con_leaseCost"), T("con_ownTime"), T("con_profitBorrow")}, "|")
    local acts = {}
    for _, a in ipairs(d.actions) do acts[#acts + 1] = a.text end
    out.actions = table.concat(acts, "|")
    out.actionsWant = table.concat({T("con_acceptLease"), T("con_acceptOwn"), T("ui_showOnMap")}, "|")
    local sent = #sentToServer
    SPCO.run(d.actions[1], SPCO.row(view, "cmission2"))
    out.rankAccept = #sentToServer == sent + 1 and sentToServer[sent + 1].spawnVehicles == true
    for i = #sentToServer, sent + 1, -1 do table.remove(sentToServer, i) end
    FarmOps.settings.conRankHelper = helper
    FOData.invalidate()
    return out
end)()""")
check(out.order == "cmission2,cmission3,cmission1,cmission4" and out.sortKey == "perHour" and out.sortDesc,
      "CON-020 Best per hour: best per hour first, no estimate last", f"{out.order} {out.sortKey}")
check(out.ways == out.waysWant, "CON-020 the way to do it: own machines, borrowed, no estimate", out.ways)
check(out.fertCells == out.fertWant, "CON-020 a row shows hours, profit and profit per hour", f"{out.fertCells} vs {out.fertWant}")
check(abs(out.ownProfit - out.ownWant) < 1e-6 and out.ownHours and out.wage > 0,
      "CON-022 own machines: profit = reward - fuel cost - helper wage x hours", f"{out.ownProfit} vs {out.ownWant}")
check(abs(out.borrowHours - out.borrowHoursWant) < 1e-9 and abs(out.borrowProfit - out.borrowWant) < 1e-6,
      "CON-023 borrowed: profit = reward - borrowing - wage x hours; hours from the borrowed machine at the job's speed",
      f"{out.borrowHours} vs {out.borrowHoursWant}")
check(abs(out.widest - out.widestWant) < 1e-9 and abs(out.fallback - out.fallbackWant) < 1e-9 and abs(out.default - out.defaultWant) < 1e-9,
      "CON-023 the widest borrowed machine counts", f"{out.widest} vs {out.widestWant}")
check(abs(out.perHour - out.perHourWant) < 1e-6 and out.tinyHours < 0.05 and abs(out.tinyPerHour - out.tinyWant) < 1e-6,
      "CON-024 profit per hour = profit / hours, at least 0.05 h", f"{out.perHour} {out.tinyHours} {out.tinyPerHour}")
check(out.plowBest == "own/true" and out.harvestBest == "borrow/false/true" and out.cheapBest == "borrow/true"
      and out.busyBest == "own" and out.busyWay and out.weakBest == "borrow/true",
      "CON-025 own machines when free, strong enough and paying at least as much per hour; else borrowing",
      f"{out.plowBest} {out.harvestBest} {out.cheapBest} {out.busyBest} {out.weakBest}")
check(out.dead and out.noArea and out.byName and out.byArea and out.lime,
      "CON-021 an estimate only for field work it recognizes (by work area or type) with a known area",
      f"{out.dead} {out.noArea} {out.byName} {out.byArea} {out.lime}")
check(out.wageTile and out.setting is False and out.offTile and abs(out.offCost - out.offWant) < 1e-9 and out.backOn and out.wageDefault,
      "CON-026 Extra 2 switches the helper wage on or off (conRankHelper, default on); a tile shows the wage or off",
      f"{out.wageTile} {out.setting} {out.offTile} {out.offCost} {out.backOn}")
check(out.labels == out.labelsWant, "CON-027 the card shows the own and the borrowed way", f"{out.labels} vs {out.labelsWant}")
check(out.actions == out.actionsWant and out.rankAccept, "CON-027 the card offers the same Accept actions as Available", out.actions)

# ---------------------------------------------------------------------------------------------------------------------
# Active (CON-040 to CON-044)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local weed = SPCO.mission("cmission5")
    weed.status = MissionStatus.PREPARING
    local view = SPCO.view("contracts", "active")
    local keys = {}
    for _, row in ipairs(view.rows) do keys[#keys + 1] = row.key end
    table.sort(keys)
    out.keylist = table.concat(keys, ",")
    out.preparing = FOContracts.byKey("cmission5").state
    weed.status = MissionStatus.RUNNING
    view = SPCO.view("contracts", "active")
    out.sortKey = view.sort.key
    local sow = SPCO.row(view, "cmission6")
    out.sow = sow.cells.reward.text .. "|" .. sow.cells.vehicles.text .. "|" .. sow.cells.progress.text .. "|" .. sow.cells.left.text
    out.sowWant = FarmOps.formatMoney(8008 - 2600) .. "|" .. T("con_borrowed") .. "|" .. FarmOps.formatPercent(0.12) .. "|" .. FOContracts.formatLeft(2970)
    local w = SPCO.row(view, "cmission5")
    out.weed = w.cells.reward.text .. "|" .. w.cells.vehicles.text
    out.weedWant = FarmOps.formatMoney(FOContracts.byKey("cmission5").reward) .. "|" .. T("con_ownMachines")
    out.sortLeft = sow.sort.left == 2970 and w.sort.left == 300
    -- tiles
    out.kpis = SPCO.kpis(view)
    out.kpisWant = table.concat({"2 / 5|" .. T("con_kpiActiveSub"),
        FarmOps.formatMoney(FOContracts.byKey("cmission5").reward + 8008 - 2600) .. "|" .. T("con_kpiExpectedSub"),
        FarmOps.formatPercent((0.45 + 0.12) / 2) .. "|" .. T("con_kpiProgressSub"), FOContracts.formatLeft(300) .. "|Weeding"}, ";")
    -- CON-044: the card opens the field on the map or in Fields > Farmlands
    local d = SPCO.detail(view, "cmission6")
    out.lines = d.lines[3].label == T("con_leaseCost") and d.lines[4].value == FarmOps.formatMoney(8008 - 2600)
    out.map = SPCO.run(SPCO.actionText(d, "ui_showOnMap"), sow)
    view = SPCO.view("contracts", "active")
    d = SPCO.detail(view, "cmission6")
    out.fields = SPCO.run(SPCO.actionText(d, "con_fieldDetails"), SPCO.row(view, "cmission6"))
    -- CON-042: alerts
    local function alertOf(key)
        FOData.invalidate()
        for _, a in ipairs(FOData.getAlerts()) do if a.key == "con_time_" .. key then return a end end
    end
    local a = alertOf("cmission5")
    out.alert = a ~= nil and a.severity == FOData.SEVERITY_WARN and a.module == "contracts" and a.tab == "active" and a.rowKey == "cmission5"
    out.sowNoAlert = alertOf("cmission6") == nil
    out.otherFarm = alertOf("cmission7") == nil
    weed.minutesLeft = 59
    a = alertOf("cmission5")
    out.critical = a ~= nil and a.severity == FOData.SEVERITY_CRITICAL
    weed.minutesLeft = 360
    out.at6h = alertOf("cmission5") == nil
    weed.minutesLeft = 359
    out.below6h = alertOf("cmission5") ~= nil
    weed.completion = 0.95
    out.done = alertOf("cmission5") == nil
    weed.completion = 0.949
    out.almost = alertOf("cmission5") ~= nil
    weed.completion = 0.45
    weed.minutesLeft = 300
    -- CON-043: pop-ups only with notifyContracts on
    a = alertOf("cmission5")
    local before = #notifications
    local setting = FarmOps.settings.notifyContracts
    FarmOps.settings.notifyContracts = false
    FONotify.push(a, false)
    out.offPopups = #notifications - before
    FarmOps.settings.notifyContracts = true
    FONotify.push(a, false)
    out.onPopups = #notifications - before
    FarmOps.settings.notifyContracts = setting
    table.remove(FONotify.list, 1)
    table.remove(FONotify.list, 1)
    for i = #notifications, before + 1, -1 do table.remove(notifications, i) end
    out.category = a.category
    out.defaultOn = FOSettings.byKey.notifyContracts.default == true
    FOData.invalidate()
    return out
end)()""")
check(out.keylist == "cmission5,cmission6" and out.preparing == "preparing",
      "CON-040 Active lists the farm's running contracts, also those still preparing", f"{out.keylist} {out.preparing}")
check(out.sow == out.sowWant and out.weed == out.weedWant,
      "CON-040 a row shows progress, expected money (minus borrowing when borrowed), time left, own or borrowed",
      f"{out.sow} vs {out.sowWant}; {out.weed}")
check(out.sortKey == "left" and out.sortLeft, "CON-040 soonest deadline first", out.sortKey)
check(out.kpis == out.kpisWant, "CON-041 tiles: running against the limit, expected total, average progress, soonest deadline",
      f"{out.kpis} vs {out.kpisWant}")
check(out.lines and out.map == "map/crops/4" and out.fields == "fields/farmlands/4",
      "CON-044 the card opens the contract's field on the map or in Fields > Farmlands", f"{out.map} {out.fields}")
check(out.alert and out.sowNoAlert and out.otherFarm and out.at6h and out.below6h and out.done and out.almost,
      "CON-042 under 6 game hours left and below 95 % done: an alert that opens Contracts > Active",
      f"{out.alert} {out.sowNoAlert} {out.otherFarm} {out.at6h} {out.below6h} {out.done} {out.almost}")
check(out.critical, "CON-042 the alert is critical under 1 game hour")
check(out.category == "contracts" and out.offPopups == 0 and out.onPopups == 1 and out.defaultOn,
      "CON-043 contract alerts pop up only with notifyContracts on", f"{out.offPopups} {out.onPopups}")

# ---------------------------------------------------------------------------------------------------------------------
# Finished and Profit (CON-061 to CON-082)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local E = FOContracts.earned
    out.earned = table.concat({E({totalReward = 123, result = "failed", reward = 999}), E({result = "success", reward = 1000}),
        E({result = "success", reward = 1000, leased = true, vehicleCosts = 300}), E({result = "failed", reward = 1000}),
        E({result = "unknown", reward = 1000})}, ",")
    -- the fakes: harvest (success, borrowed: the game's total 16,268) and fertilize (timed out)
    FOData.invalidate()
    local view = SPCO.view("contracts", "finished")
    out.kpis = SPCO.kpis(view)
    out.kpisWant = table.concat({"2|" .. T("con_kpiFinishedSub"), "1|" .. T("con_kpiOf", 2), "1|" .. T("con_kpiFailedSub"),
        FarmOps.formatMoney(16268) .. "|" .. T("con_kpiEarnedSub")}, ";")
    local h = SPCO.row(view, "cmission8")
    out.harvest = h.cells.result.text .. "|" .. h.cells.earned.text .. "|" .. h.cells.source.text
    out.harvestWant = T("con_result_success") .. "|" .. FarmOps.formatMoney(16268) .. "|" .. T("con_sourceGame")
    -- canceled and failed count as failed too
    local fert = SPCO.mission("cmission9")
    fert.finishState = MissionFinishState.CANCELED
    view = SPCO.view("contracts", "finished")
    out.canceled = view.kpis[3].value
    fert.finishState = MissionFinishState.FAILED
    view = SPCO.view("contracts", "finished")
    out.failed = view.kpis[3].value
    fert.finishState = MissionFinishState.TIMED_OUT
    -- CON-062: a running contract that disappears counts as finished, result unknown
    local missions = g_missionManager.missions
    local kept = {}
    for _, m in ipairs(missions) do if m ~= SPCO.mission("cmission6") then kept[#kept + 1] = m end end
    FOData.invalidate()
    FOContracts.getAll()
    g_missionManager.missions = kept
    FOData.invalidate()
    local found
    for _, c in ipairs(FOContracts.getFinished()) do if c.key == "cmission6" then found = c end end
    out.gone = found ~= nil and found.state == "finished" and found.result == "unknown" and found.recorded == true
    out.goneEarned = found ~= nil and E(found) or -1
    view = SPCO.view("contracts", "finished")
    local g = SPCO.row(view, "cmission6")
    out.goneRow = g ~= nil and g.cells.result.text == T("con_result_unknown") and g.cells.source.text == T("con_sourceLog")
    g_missionManager.missions = missions
    FOContracts.resetLog()
    FOData.invalidate()
    out.after = #FOContracts.getFinished()
    return out
end)()""")
check(out.earned == "123,1000,700,0,0",
      "CON-061 earned: the game's total when known, else reward minus borrowing for a success, else 0", out.earned)
check(out.harvest == out.harvestWant, "CON-061 the game's total reward of a finished contract", out.harvest)
check(out.kpis == out.kpisWant, "CON-063 tiles: finished, successful, failed and the money earned", f"{out.kpis} vs {out.kpisWant}")
check(out.canceled == "1" and out.failed == "1", "CON-063 failed, timed out and canceled count as failed",
      f"{out.canceled} {out.failed}")
check(out.gone and out.goneEarned == 0 and out.goneRow,
      "CON-062 a contract that disappears while running counts as finished with an unknown result",
      f"{out.gone} {out.goneEarned} {out.goneRow}")
check(out.after == 2, "the contract log is back to the game's own finished contracts", str(out.after))

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    -- a few logged contracts of several types, so Profit has something to group
    FOContracts.resetLog()
    FOData.invalidate()
    FOContracts.getAll()
    local function logged(key, typeName, title, reward, result, field)
        FOContracts.endedCount = FOContracts.endedCount + 1
        FOContracts.log[key] = {key = key, typeName = typeName, title = title, fieldId = field, fieldName = tostring(field), reward = reward,
            vehicleCosts = 0, progress = 1, state = "finished", result = result, farmId = 1, gone = true, ended = "x",
            endedSeq = FOContracts.endedCount, location = "Field " .. field}
        table.insert(FOContracts.logOrder, key)
    end
    logged("spco1", "plow", "Plowing", 5000, "success", 3)
    logged("spco2", "plow", "Plowing", 7000, "success", 5)
    logged("spco3", "plow", "Plowing", 4000, "failed", 6)
    logged("spco4", "weed", "Weeding", 3000, "success", 2)
    FOData.invalidate()
    local state = FOScreen.instance.tabStates["contracts/profit"]
    if state ~= nil then state.mode = 1 end
    local view = SPCO.view("contracts", "profit")
    local rows = {}
    for _, row in ipairs(view.rows) do
        rows[#rows + 1] = row.key .. "=" .. row.cells.count .. "/" .. row.cells.success .. "/" .. row.cells.total.text .. "/"
            .. row.cells.average .. "/" .. row.cells.share.text
    end
    out.rowlist = table.concat(rows, ";")
    local total = 16268 + 12000 + 3000
    out.rowsWant = table.concat({
        "type_harvest=1/1 / 1/" .. FarmOps.formatMoney(16268) .. "/" .. FarmOps.formatMoney(16268) .. "/" .. FarmOps.formatPercent(16268 / total),
        "type_plow=3/2 / 3/" .. FarmOps.formatMoney(12000) .. "/" .. FarmOps.formatMoney(6000) .. "/" .. FarmOps.formatPercent(12000 / total),
        "type_weed=1/1 / 1/" .. FarmOps.formatMoney(3000) .. "/" .. FarmOps.formatMoney(3000) .. "/" .. FarmOps.formatPercent(3000 / total),
        "type_fertilize=1/0 / 1/" .. FarmOps.formatMoney(0) .. "/" .. FarmOps.formatMoney(0) .. "/" .. FarmOps.formatPercent(0)}, ";")
    out.sort = view.sort.key .. "/" .. tostring(view.sort.desc)
    -- CON-082: the type card
    local d = SPCO.detail(view, "type_plow")
    local lines = {}
    for i = 6, #d.lines do lines[#lines + 1] = d.lines[i].label .. "=" .. d.lines[i].value .. "=" .. tostring(d.lines[i].color) end
    out.cardLines = table.concat(lines, ";")
    out.cardWant = table.concat({"Field 6=" .. FarmOps.formatMoney(0) .. "=bad", "Field 5=" .. FarmOps.formatMoney(7000) .. "=good",
        "Field 3=" .. FarmOps.formatMoney(5000) .. "=good"}, ";")
    local bars = {}
    for _, b in ipairs(d.chart.bars) do bars[#bars + 1] = b.value .. ":" .. b.label end
    out.cardBars = table.concat(bars, ",")
    -- CON-081: Extra 2 = chart of the last 24, oldest left, colored by result
    for i = 1, 30 do logged("spcox" .. i, "weed", "Weeding", 100 * i, i % 3 == 0 and "failed" or "success", 2) end
    FOData.invalidate()
    view = SPCO.extra2()
    out.main = view.main
    out.bars = #view.chart.bars
    local finished = FOContracts.getFinished()
    out.firstBar = view.chart.bars[1].value == FOContracts.earned(finished[#finished - 23])
    out.lastBar = view.chart.bars[24].value == FOContracts.earned(finished[#finished]) and view.chart.bars[23].value == 2900
    out.colors = view.chart.bars[24].color .. "," .. view.chart.bars[23].color
    out.text = view.tabAction.text == T("con_profitView", T("con_profitMode_chart"))
    view = SPCO.extra2()
    out.back = view.main ~= "chart" and #view.rows == 4
    FOContracts.resetLog()
    FOData.invalidate()
    FOContracts.getAll()
    return out
end)()""")
check(out.rowlist == out.rowsWant and out.sort == "total/true",
      "CON-080 Profit per contract type: count, successes, total, average per success, share; highest total first",
      f"{out.rowlist} vs {out.rowsWant}")
check(out.cardLines == out.cardWant and out.cardBars == "5000:3,7000:5,0:6",
      "CON-082 the type card lists its last contracts with their money and charts them", f"{out.cardLines} | {out.cardBars}")
check(out.main == "chart" and out.bars == 24 and out.firstBar and out.lastBar and out.colors == "bad,good" and out.text and out.back,
      "CON-081 Extra 2: a chart of the money of the last 24 finished contracts, oldest left, colored by result",
      f"{out.main} {out.bars} {out.firstBar} {out.lastBar} {out.colors}")

# ---------------------------------------------------------------------------------------------------------------------
# Board (CON-100 to CON-108)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    FOData.invalidate()
    local view = SPCO.view("contracts", "admin")
    local rows = {}
    for _, row in ipairs(view.rows) do
        local c = row.cells
        local fin = type(c.finished) == "table" and c.finished.text or c.finished
        local earned = type(c.earned) == "table" and c.earned.text or c.earned
        rows[#rows + 1] = row.key .. "=" .. c.offered.text .. "/" .. c.running .. "/" .. c.mine.text .. "/" .. fin .. "/" .. earned .. "/" .. c.slots
    end
    table.sort(rows)
    out.rowlist = table.concat(rows, ";")
    out.rowsWant = table.concat({"type_deadwood=0/0/0/-/-/0 / 3", "type_fertilize=1/0/0/0 / 1/-/1 / 3",
        "type_harvest=1/0/0/1 / 1/" .. FarmOps.formatMoney(16268) .. "/1 / 3", "type_plow=1/1/0/-/-/2 / 2",
        "type_sow=0/1/1/-/-/1 / 3", "type_stonePick=1/0/0/-/-/1 / 3", "type_weed=0/1/1/-/-/1 / 3"}, ";")
    -- CON-102: the next contract (server)
    out.next = view.kpis[2].value .. "|" .. view.kpis[2].sub
    out.nextWant = FOContracts.formatLeft(123000 / 60000) .. "|" .. T("con_everyMinutes", 6)
    g_missionManager.missionGenerationInProgress = true
    view = SPCO.view("contracts", "admin")
    out.generating = view.kpis[2].value == T("con_generating")
    g_missionManager.missionGenerationInProgress = false
    local max = MissionManager.MAX_MISSIONS
    MissionManager.MAX_MISSIONS = 4
    view = SPCO.view("contracts", "admin")
    out.full = view.kpis[2].value == T("con_boardFull") and view.kpis[1].value == "4 / 4"
    -- not while the board is full
    local gen = SPCO.actionText(view.summary, "con_generateNow")
    out.genDisabled = gen ~= nil and gen.enabled == false
    MissionManager.MAX_MISSIONS = max
    -- a client: known on the server only; CON-101 a client who is no admin reads the board without actions
    local isServer = g_currentMission.getIsServer
    g_currentMission.getIsServer = function() return false end
    g_currentMission.missionDynamicInfo.isMultiplayer = true
    g_currentMission.isMasterUser = false
    view = SPCO.view("contracts", "admin")
    out.client = view.kpis[2].value .. "|" .. view.kpis[2].sub
    out.clientWant = "-|" .. T("con_serverOnly")
    out.readRows = #view.rows
    out.readActions = #view.summary.actions .. "/" .. #SPCO.detail(view, "type_plow").actions
    out.readNote = view.summary.notes == T("con_adminReadOnly")
    g_currentMission.isMasterUser = true
    view = SPCO.view("contracts", "admin")
    out.adminActions = #view.summary.actions
    g_currentMission.getIsServer = isServer
    g_currentMission.missionDynamicInfo.isMultiplayer = false
    g_currentMission.isMasterUser = true
    view = SPCO.view("contracts", "admin")
    out.spActions = #view.summary.actions
    return out
end)()""")
check(out.rowlist == out.rowsWant,
      "CON-100 the Board lists every contract type: offered, running (all farms), own, finished, earned, slots",
      f"{out.rowlist} vs {out.rowsWant}")
check(out.next == out.nextWant and out.generating and out.full,
      "CON-102 on the server: time to the next contract, generating, or board full", f"{out.next} vs {out.nextWant}")
check(out.client == out.clientWant, "CON-102 clients see that it is known on the server only", out.client)
check(out.genDisabled, "CON-107 asking for a new contract is off while the board is full")
check(out.readRows == 7 and out.readActions == "0/0" and out.readNote and out.adminActions == 3 and out.spActions == 3,
      "CON-101 every player reads the Board; only admins (anyone in single player) get its actions",
      f"{out.readRows} {out.readActions} {out.adminActions} {out.spActions}")

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local game = MissionManager.MAX_MISSIONS_PER_FARM
    out.game = game
    local function press(textKey)
        local view = SPCO.view("contracts", "admin")
        local a = SPCO.actionText(view.summary, textKey)
        local logCount = #logs
        local _, toast = SPCO.run(a, nil)
        return toast, logs[logCount + 1]
    end
    -- CON-103: one more after a Yes
    local toast, asked = press("con_limitMore")
    out.more = MissionManager.MAX_MISSIONS_PER_FARM
    out.moreAsked = asked == "YesNoDialog: " .. T("con_confirmLimit", game + 1, game)
    out.moreToast = toast == T("con_limitSent", game + 1)
    -- a No changes nothing
    dialogAnswers.yes = false
    press("con_limitMore")
    dialogAnswers.yes = nil
    out.noChange = MissionManager.MAX_MISSIONS_PER_FARM == game + 1
    -- CON-105: Extra 2 reset shown while a custom limit is set
    local view = SPCO.view("contracts", "admin")
    out.resetShown = view.tabAction ~= nil and view.tabAction.text == T("con_limitReset", tostring(game))
    out.customTile = view.kpis[3].sub == T("con_limitCustom", tostring(game))
    -- CON-104: saved with the savegame and applied on every PC
    FOShared.save()
    FOShared.store[FOContracts.ADMIN_KIND] = nil
    FOShared.version = (FOShared.version or 0) + 1
    MissionManager.MAX_MISSIONS_PER_FARM = game
    FOShared.load()
    FOContracts.applyRules()
    out.loaded = MissionManager.MAX_MISSIONS_PER_FARM
    -- another PC gets the record (the shared sync) and applies it too
    out.rules = FOContracts.getRules() ~= nil and FOContracts.getRules().limit or -1
    view = SPCO.view("contracts", "admin")
    view = SPCO.extra2()
    out.afterReset = MissionManager.MAX_MISSIONS_PER_FARM
    out.resetGone = view.tabAction == nil
    -- choosing the game's own value again: one more, then one less
    press("con_limitMore")
    press("con_limitLess")
    out.backToGame = MissionManager.MAX_MISSIONS_PER_FARM
    out.ruleZero = FOContracts.getRules().limit
    -- the bounds: 1 and 20
    FOContracts.setRules({limit = 20})
    local boundToast = press("con_limitMore")
    out.at20 = MissionManager.MAX_MISSIONS_PER_FARM .. "|" .. tostring(boundToast == T("con_limitBound"))
    out.moreOff = SPCO.actionText(SPCO.view("contracts", "admin").summary, "con_limitMore").enabled == false
    FOContracts.setRules({limit = 1})
    boundToast = press("con_limitLess")
    out.at1 = MissionManager.MAX_MISSIONS_PER_FARM .. "|" .. tostring(boundToast == T("con_limitBound"))
    out.lessOff = SPCO.actionText(SPCO.view("contracts", "admin").summary, "con_limitLess").enabled == false
    out.clamp = tostring(FOContracts.setRules({limit = 50})) .. "|" .. FOContracts.getRules().limit
    FOContracts.setRules({limit = 0})
    out.final = MissionManager.MAX_MISSIONS_PER_FARM
    -- CON-107: asking for a new contract sets the game's timer on the server
    local timer = g_missionManager.generationTimer
    press("con_generateNow")
    out.generated = g_missionManager.generationTimer
    g_missionManager.generationTimer = timer
    FOData.invalidate()
    return out
end)()""")
g0 = out.game
check(out.more == g0 + 1 and out.moreAsked and out.moreToast and out.noChange,
      "CON-103 admins raise the contracts-per-farm limit by one after a Yes", f"{out.more} {out.moreAsked} {out.moreToast}")
check(out.at20 == "20|true" and out.at1 == "1|true" and out.moreOff and out.lessOff and out.clamp == "true|20",
      "CON-103 the limit stays between 1 and 20", f"{out.at20} {out.at1} {out.clamp}")
check(out.loaded == g0 + 1 and out.rules == g0 + 1, "CON-104 the limit is saved with the savegame and applied on this PC",
      f"{out.loaded} {out.rules}")
check(out.resetShown and out.customTile and out.afterReset == g0 and out.resetGone,
      "CON-105 Extra 2 reset (shown while a custom limit is set) gives back the game's own limit",
      f"{out.resetShown} {out.customTile} {out.afterReset} {out.resetGone}")
check(out.backToGame == g0 and out.ruleZero == 0, "CON-105 choosing the game's own value again gives back the game's own limit",
      f"{out.backToGame} {out.ruleZero}")
check(out.final == g0, "the game's own contracts-per-farm limit is back", str(out.final))
check(out.generated == -1, "CON-107 asking for a new contract makes the server's game start its next one", str(out.generated))

# CON-104 on another PC: a client applies the record it got from the server
out = lua.eval("""(function()
    local game = MissionManager.MAX_MISSIONS_PER_FARM
    FOContracts.setRules({limit = game + 3})
    local rec = FOShared.get(FOContracts.ADMIN_KIND, "rules", 1)
    -- the other PC: same record from the sync, its own game limit
    MissionManager.MAX_MISSIONS_PER_FARM = game
    FOContracts.applyRules()
    local applied = MissionManager.MAX_MISSIONS_PER_FARM
    FOContracts.setRules({limit = 0})
    return tostring(rec ~= nil and rec.limit) .. "|" .. tostring(applied - game) .. "|" .. tostring(MissionManager.MAX_MISSIONS_PER_FARM == game)
end)()""")
check(out == "%s|3|true" % (g0 + 3), "CON-104 every PC applies the limit, so the game's own screens use it", out)

# CON-106: the server refuses limit changes from non-admins and outside 0 to 20
out = lua.eval("""(function()
    local function allowed(limit, isAdmin)
        local record = {kind = FOContracts.ADMIN_KIND, op = "put", gid = "rules", farmId = 1,
                        d_limit = FOShared.encode(limit), d_gen = FOShared.encode(0), d_rev = FOShared.encode(1)}
        return tostring(FOShared.isAllowed(record, 1, isAdmin))
    end
    g_currentMission.missionDynamicInfo.isMultiplayer = true
    local list = {allowed(6, false), allowed(6, true), allowed(0, true), allowed(20, true), allowed(21, true), allowed(-1, true)}
    local del = tostring(FOShared.isAllowed({kind = FOContracts.ADMIN_KIND, op = "delete", gid = "rules", farmId = 1}, 1, false))
    g_currentMission.missionDynamicInfo.isMultiplayer = false
    return table.concat(list, ",") .. "|" .. del
end)()""")
check(out == "false,true,true,true,false,false|false",
      "CON-106 in multiplayer the server refuses limit changes from non-admins and limits outside 0 to 20", out)

# CON-108: new contracts this PC saw appear
out = lua.eval("""(function()
    local T = FarmOps.text
    FOData.invalidate()
    FOContracts.getAll()
    local before = FOContracts.newSeenCount or 0
    local template = SPCO.mission("cmission4")
    local fresh = setmetatable({}, getmetatable(template))
    for k, v in pairs(template) do fresh[k] = v end
    fresh.uniqueId = "spcoFresh"
    table.insert(g_missionManager.missions, fresh)
    FOData.invalidate()
    FOContracts.getAll()
    local count = (FOContracts.newSeenCount or 0) - before
    local stamp = FOContracts.lastNewSeen == FarmOps.formatNow()
    local view = SPCO.view("contracts", "admin")
    local tile = view.kpis[5].value == tostring(FOContracts.newSeenCount) and view.kpis[5].sub == T("con_kpiNewSeenSub", FarmOps.formatNow())
    -- seen once only
    FOData.invalidate()
    FOContracts.getAll()
    local again = (FOContracts.newSeenCount or 0) - before
    table.remove(g_missionManager.missions)
    FOData.invalidate()
    return tostring(count) .. "|" .. tostring(stamp) .. "|" .. tostring(tile) .. "|" .. tostring(again)
end)()""")
check(out == "1|true|true|1", "CON-108 the Board counts the new contracts this PC saw appear and when the last one came", out)
