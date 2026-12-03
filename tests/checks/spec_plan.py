# Spec checks of Crop plan (docs/specs/plan.md): the plan and its years, the 5-year plan, Rotation, the rotation rules,
# Demand and Forecast. Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).
# Every check sets up what it needs (plans, settings, field states, stubbed readers) and puts it back afterwards.

lua.execute(r"""
SPL = {}
function SPL.copyPlans()
    local saved = {}
    for farmId, fields in pairs(FOShared.plans) do
        saved[farmId] = {}
        for fieldId, years in pairs(fields) do
            saved[farmId][fieldId] = {}
            for y, c in pairs(years) do saved[farmId][fieldId][y] = c end
        end
    end
    return saved
end
function SPL.restorePlans(saved) FOShared.plans = saved; FOData.invalidate() end
function SPL.plan(fieldId, year, crop)
    FOShared.plans[1] = FOShared.plans[1] or {}
    FOShared.plans[1][fieldId] = FOShared.plans[1][fieldId] or {}
    FOShared.plans[1][fieldId][year] = crop
    FOData.invalidate()
end
-- the farm's plan from this year on emptied (earlier years and other farms stay)
function SPL.emptyPlan()
    local y = FarmOps.now().year
    for _, years in pairs(FOShared.plans[1] or {}) do
        for year in pairs(years) do if year >= y then years[year] = nil end end
    end
    FOData.invalidate()
end
function SPL.set(values)
    local old = {}
    for k, v in pairs(values) do old[k] = {v = FarmOps.settings[k]}; FarmOps.settings[k] = v end
    FOData.invalidate()
    return old
end
function SPL.unset(old)
    for k, o in pairs(old) do FarmOps.settings[k] = o.v end
    FOData.invalidate()
end
function SPL.open(tab, yearIndex, key)
    FOScreen.open("plan", tab)
    local s = FOScreen.instance
    if yearIndex ~= nil then s.ctx.state.yearIndex = yearIndex end
    if key ~= nil then s.ctx.state.selectedKey = key end
    s:rebuild(false)
    return s
end
function SPL.row(s, key)
    for _, r in ipairs(s.view.rows or {}) do if tostring(r.key) == tostring(key) then return r end end
end
function SPL.detail(s, key)
    local r = SPL.row(s, key)
    return r ~= nil and s.view.detail(r, s.ctx) or nil
end
-- a context for card actions: records toasts, what it opened and confirmations (and says yes)
function SPL.ctx(state)
    local c = {state = state or {}, toasts = {}, opened = nil, confirmed = nil}
    c.toast = function(text, color) table.insert(c.toasts, {text = text, color = color}) end
    c.open = function(m, t, k) c.opened = {m, t, k} end
    c.confirm = function(text, yes) c.confirmed = text; yes() end
    c.askText = function(prompt, default, fn) c.asked = prompt; fn(c.answer or default) end
    return c
end
function SPL.line(detail, label)
    for _, l in ipairs(detail.lines or {}) do if l.label == label then return l end end
end
function SPL.setField(id, def)
    SPL.savedFields = SPL.savedFields or {}
    if SPL.savedFields[id] == nil then SPL.savedFields[id] = {def = fieldDefs[id]} end
    fieldDefs[id] = def
    FOData.invalidate()
end
function SPL.restoreFields()
    for id, s in pairs(SPL.savedFields or {}) do fieldDefs[id] = s.def end
    SPL.savedFields = nil
    FOData.invalidate()
end
""")

T = lambda key, *args: lua.eval("FarmOps.text")(key, *args)
NOW = lua.eval("FarmOps.now().year")

# ---------------------------------------------------------------------------------------------------------------------
# the plan and its years
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local y = FarmOps.now().year + 2
    local a = FOShared.request({kind = "plan", fieldId = 1, year = y, crop = "WHEAT"})
    local b = FOShared.request({kind = "plan", fieldId = 1, year = y, crop = "CANOLA"})
    local out = {a = a, b = b, crop = FOShared.getPlannedCrop(1, y), farm1 = FOShared.plans[1][1][y],
                 other = tostring(FOShared.getPlannedCrop(1, y, 2))}
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.a and r.b and r.crop == "CANOLA" and r.farm1 == "CANOLA" and r.other == "nil",
      "PLAN-001 one crop per field and year, kept for the farm (another farm's plan is its own)",
      f"{r.crop} {r.farm1} {r.other}")

r = lua.eval(r"""(function()
    local y = FarmOps.now().year + 1
    local own = {kind = "plan", farmId = 1, fieldId = 1, year = y, crop = "WHEAT"}
    local other = {kind = "plan", farmId = 2, fieldId = 7, year = y, crop = "WHEAT"}
    local wrong = {kind = "plan", farmId = 2, fieldId = 1, year = y, crop = "WHEAT"}
    return {own = FOShared.isAllowed(own, 1, false), otherPlayer = FOShared.isAllowed(other, 1, false),
            otherAdmin = FOShared.isAllowed(other, 1, true), wrongField = FOShared.isAllowed(wrong, 1, true),
            ownOther = FOShared.isAllowed(other, 2, false)}
end)()""")
check(r.own is True and r.otherPlayer is False and r.ownOther is True,
      "PLAN-004 a player changes only the plan of their own farm", str((r.own, r.otherPlayer, r.ownOther)))
check(r.otherAdmin is True and r.wrongField is False,
      "PLAN-004 an admin may change another farm's plan, only on fields that farm owns", str((r.otherAdmin, r.wrongField)))

# PLAN-006 / PLAN-007: a client's change goes to the server, which checks it and sends it to everyone; a joining
# player gets the plan and the left-out crops
r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local y = FarmOps.now().year + 3
    local mission = g_currentMission
    local isServerFn = mission.getIsServer
    mission.missionDynamicInfo.isMultiplayer = true
    mission.getIsServer = function() return false end
    sentToServer = {}
    local ok = FOShared.request({kind = "plan", fieldId = 2, year = y, crop = "MAIZE"})
    local out = {ok = ok, sent = #sentToServer, localBefore = tostring(FOShared.getPlannedCrop(2, y))}
    mission.getIsServer = isServerFn
    -- the server gets it from a player of farm 1
    broadcasted = {}
    streamReset()
    sentToServer[1]:writeStream(1, {})
    local ev = FOSharedEvent.emptyNew()
    ev:readStream(1, {getIsServer = function() return false end, userId = 1, sendEvent = function() end})
    out.broadcast = #broadcasted
    out.applied = tostring(FOShared.getPlannedCrop(2, y))
    -- a player who joins: the full state (plan and left-out crops) replaces theirs
    local skippedBefore = FOCrops.isSkipped(FOCrops.byName("SUGARBEET"))
    local records = FOShared.allRecords()
    FOShared.plans = {}
    FOShared.store[FOCrops.SKIP_KIND] = nil
    local wiped = tostring(FOShared.getPlannedCrop(2, y)) .. "," .. tostring(FOCrops.isSkipped(FOCrops.byName("SUGARBEET")))
    streamReset()
    FOSyncEvent.new(records):writeStream(1, {})
    FOSyncEvent.emptyNew():readStream(1, {getIsServer = function() return true end})
    out.wiped = wiped
    out.joined = tostring(FOShared.getPlannedCrop(2, y))
    out.skipped = skippedBefore == true and FOCrops.isSkipped(FOCrops.byName("SUGARBEET")) == true
    mission.missionDynamicInfo.isMultiplayer = false
    broadcasted, sentToServer = {}, {}
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.ok and r.sent == 1 and r.localBefore == "nil", "PLAN-006 a client's change goes to the server (not into its own plan)",
      f"{r.sent} {r.localBefore}")
check(r.broadcast == 1 and r.applied == "MAIZE", "PLAN-006 the server checks it, applies it and sends it to every player",
      f"{r.broadcast} {r.applied}")
check(r.wiped == "nil,false" and r.joined == "MAIZE" and r.skipped, "PLAN-007 a joining player gets the plan and the left-out crops",
      f"{r.wiped} {r.joined} {r.skipped}")

# PLAN-008: a refused change says Not allowed, a client's says Sent
r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local s = SPL.open("plan", 2)
    local d = SPL.detail(s, 1)
    farmlandOwners[1] = 2
    FOData.invalidate()
    local c = SPL.ctx(s.ctx.state)
    d.actions[2].run(nil, c)
    farmlandOwners[1] = 1
    FOData.invalidate()
    local out = {refused = c.toasts[1] and c.toasts[1].text or "", refusedColor = c.toasts[1] and c.toasts[1].color or ""}
    local mission = g_currentMission
    local isServerFn = mission.getIsServer
    mission.missionDynamicInfo.isMultiplayer = true
    mission.getIsServer = function() return false end
    sentToServer = {}
    local c2 = SPL.ctx(s.ctx.state)
    d.actions[2].run(nil, c2)
    mission.getIsServer = isServerFn
    mission.missionDynamicInfo.isMultiplayer = false
    out.sent = c2.toasts[1] and c2.toasts[1].text or ""
    out.events = #sentToServer
    sentToServer = {}
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.refused == T("ui_notAllowed") and r.refusedColor == "bad", "PLAN-008 a change the game refuses shows Not allowed", r.refused)
check(r.sent == T("ui_sent") and r.events == 1, "PLAN-008 a change from a multiplayer client shows Sent", f"{r.sent} {r.events}")

# PLAN-002 / PLAN-011 / PLAN-012: the years, the year button, fewer years to plan
r = lua.eval(r"""(function()
    local old = SPL.set({planYears = 3})
    local now = FarmOps.now().year
    local s = SPL.open("plan", 1)
    local cols = {}
    for i, col in ipairs(s.view.columns) do cols[i] = col.key .. "=" .. col.title end
    local out = {three = table.concat(cols, "|")}
    SPL.unset(old)
    s = SPL.open("plan", 1)
    out.five = #s.view.columns
    -- the button on every year tab, stepping through the years and back to the current one
    out.buttons = {}
    for _, tab in ipairs({"plan", "demand", "calendar", "why"}) do
        s = SPL.open(tab, 1)
        local seq = {s.view.tabAction.text}
        for i = 1, 5 do
            s.view.tabAction.run(s.ctx)
            s:rebuild(false)
            seq[#seq + 1] = s.ctx.state.yearIndex .. ":" .. s.view.kpis[1].label .. ":" .. s.view.kpis[1].value .. ":" .. s.view.tabAction.text
        end
        out.buttons[tab] = table.concat(seq, "|")
    end
    -- fewer years than the selected one: back to the current year
    out.back = {}
    for _, tab in ipairs({"plan", "demand", "calendar", "why"}) do
        s = SPL.open(tab, 5)
        local o = SPL.set({planYears = 3})
        s:rebuild(false)
        out.back[tab] = s.ctx.state.yearIndex .. ":" .. s.view.kpis[1].value
        SPL.unset(o)
        s.ctx.state.yearIndex = 1
    end
    return out
end)()""")
want3 = "|".join([f"field={T('fld_colField')}", f"area={T('fld_colArea')}", f"now={T('pln_colNow')}",
                  f"y1=» {T('ui_yearShort', NOW)}", f"y2={T('ui_yearShort', NOW + 1)}", f"y3={T('ui_yearShort', NOW + 2)}"])
check(r.three == want3 and r.five == 8, "PLAN-002 the 5-year plan shows the current year and the years after it, as many as Years to plan",
      f"{r.three} / {r.five}")
for tab in ["plan", "demand", "calendar", "why"]:
    want = [T("pln_yearButton", NOW)]
    for i, idx in enumerate([2, 3, 4, 5, 1]):
        year = NOW + idx - 1
        want.append(f"{idx}:{T('pln_kpiYear')}:{T('ui_year', year)}:{T('pln_yearButton', year)}")
    check(r.buttons[tab] == "|".join(want), f"PLAN-011 {tab}: Extra 2 'Year: N' steps through the planned years and back; the Editing tile shows the year",
          r.buttons[tab])
    check(r.back[tab] == f"1:{T('ui_year', NOW)}", f"PLAN-012 {tab}: fewer years to plan than the selected year goes back to the current year",
          r.back[tab])

# ---------------------------------------------------------------------------------------------------------------------
# 5-year plan
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    -- field 1 wheat grows: wheat again is Poor; field 3 barley grows: wheat is Fair; field 2 canola: wheat is Good
    SPL.plan(1, now + 1, "WHEAT"); SPL.plan(3, now + 1, "WHEAT"); SPL.plan(2, now + 1, "WHEAT")
    local out = {rows = 0, own = #FOFields.getOwn(), cells = {}, sel = {}}
    local s = SPL.open("plan", 1)
    out.colKeys = {}
    for i, col in ipairs(s.view.columns) do out.colKeys[i] = col.key end
    out.colKeys = table.concat(out.colKeys, ",")
    out.colTitles = s.view.columns[4].title .. "|" .. s.view.columns[5].title
    local okCells = 0
    for _, row in ipairs(s.view.rows) do
        out.rows = out.rows + 1
        local info = FOFields.byId(row.key)
        if row.cells.field == FOFields.displayName(info) and row.cells.area == FarmOps.formatArea(info.areaHa, 1)
            and row.cells.now == info.crop.title then
            okCells = okCells + 1
        end
    end
    out.okCells = okCells
    for _, id in ipairs({1, 3, 2}) do
        local c = SPL.row(s, id).cells.y2
        out.cells[#out.cells + 1] = c.text .. ":" .. c.color
    end
    out.cells = table.concat(out.cells, ",")
    out.dash = SPL.row(s, 6).cells.y3.text
    local d6 = SPL.detail(s, 6)
    out.card6 = SPL.line(d6, FarmOps.text("ui_year", now + 2)).value
    -- the card: every year with crop and badge
    local d1 = SPL.detail(s, 1)
    out.card1 = SPL.line(d1, FarmOps.text("ui_year", now + 1)).value
    out.card2 = SPL.line(SPL.detail(s, 2), FarmOps.text("ui_year", now + 1)).value
    -- the selected year: its heading, the accent color for a good verdict, the tiles
    s = SPL.open("plan", 2)
    out.colTitles2 = s.view.columns[4].title .. "|" .. s.view.columns[5].title
    for _, id in ipairs({1, 3, 2}) do
        local c = SPL.row(s, id).cells.y2
        out.sel[#out.sel + 1] = c.text .. ":" .. c.color
    end
    out.sel = table.concat(out.sel, ",")
    local planned, unplanned, area = 0, 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        if FOShared.getPlannedCrop(info.id, now + 1) ~= nil then planned = planned + 1; area = area + info.areaHa
        else unplanned = unplanned + 1 end
    end
    local k = s.view.kpis
    out.tiles = {k[1].value == FarmOps.text("ui_year", now + 1), k[2].label == FarmOps.text("pln_kpiPlanned"),
                 k[2].value == tostring(planned), k[2].sub == FarmOps.formatArea(area, 1),
                 math.abs((k[2].progress or -1) - planned / (planned + unplanned)) < 1e-9,
                 k[3].label == FarmOps.text("pln_kpiOpen"), k[3].value == tostring(unplanned),
                 k[4].label == FarmOps.text("pln_kpiStrictness"), k[4].value == FarmOps.text("pln_strict_normal")}
    for i, v in ipairs(out.tiles) do out.tiles[i] = tostring(v) end
    out.tiles = table.concat(out.tiles, ",")
    out.planned = planned
    -- the selected year with a crop: expected harvest, value, sowing months, the rotation reason
    local info = FOFields.byId(1)
    local wheat = FOCrops.byName("WHEAT")
    d1 = SPL.detail(s, 1)
    local liters = wheat.literPerSqm * info.areaHa * 10000 * (info.yieldFactor or 1)
    out.yieldOk = SPL.line(d1, FarmOps.text("pln_expectedYield")).value == FarmOps.formatVolumeShort(liters)
    out.value = SPL.line(d1, FarmOps.text("pln_expectedValue")).value == FarmOps.formatMoney(liters * FOCrops.bestPrice(wheat))
    out.sow = SPL.line(d1, FarmOps.text("pln_sowMonths")).value == FOCrops.rangeText(wheat.sow)
    out.notes = d1.notes
    -- nothing planned in the selected year: how to pick a crop
    out.howTo = SPL.detail(s, 6).notes
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.colKeys == "field,area,now,y1,y2,y3,y4,y5" and r.rows == r.own and r.okCells == r.own,
      "PLAN-020 one row per own field: field, area, the crop now, one column per planned year", f"{r.colKeys} {r.rows}/{r.okCells}/{r.own}")
check(r.colTitles == f"» {T('ui_yearShort', NOW)}|{T('ui_yearShort', NOW + 1)}" and
      r.colTitles2 == f"{T('ui_yearShort', NOW)}|» {T('ui_yearShort', NOW + 1)}", "PLAN-021 the selected year's heading is marked with »",
      f"{r.colTitles} / {r.colTitles2}")
check(r.cells == "Wheat:bad,Wheat:warn,Wheat:text" and r.sel == "Wheat:bad,Wheat:warn,Wheat:accent",
      "PLAN-022 a planned crop shows its name, red when Poor and orange when Fair", f"{r.cells} / {r.sel}")
check(r.dash == "-" and r.card6 == T("pln_unplanned"), "PLAN-024 a year with nothing planned shows - and Not planned on the card",
      f"{r.dash} {r.card6}")
check(r.card1 == f"Wheat  ·  {T('pln_poor')}" and r.card2 == f"Wheat  ·  {T('pln_good')}",
      "PLAN-027 the card lists every year with its crop and rotation badge", f"{r.card1} / {r.card2}")
check(r.planned == 3 and r.tiles == ",".join(["true"] * 9),
      "PLAN-025 tiles: the selected year, Planned fields (count, ha, bar), Not planned and the strictness", r.tiles)
check(r.yieldOk and r.value and r.sow and str(r.notes).startswith(T("rot_same")),
      "PLAN-028 the card shows the expected harvest (base yield x area x yield factor), its value, the sowing months, the rotation reason",
      f"{r.yieldOk} {r.value} {r.sow} {r.notes}")
check(r.howTo == T("pln_howTo"), "PLAN-029 nothing planned in the selected year: the card explains how to pick a crop", str(r.howTo))

# PLAN-030 / PLAN-031: stepping through the crops, Clear
r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    local y = now + 3
    SPL.plan(6, y, nil)
    local seq = {}
    local d
    local function card()
        local s = SPL.open("plan", 4)
        return SPL.detail(s, 6)
    end
    d = card()
    local out = {clearOff = d.actions[3].enabled == false, names = {d.actions[1].text, d.actions[2].text, d.actions[3].text}}
    for i = 1, #FOCrops.getPlantable() + 1 do
        d = card()
        d.actions[2].run(nil, SPL.ctx())
        FOData.invalidate()
        seq[#seq + 1] = tostring(FOShared.getPlannedCrop(6, y))
    end
    out.forward = table.concat(seq, ",")
    d = card()
    d.actions[1].run(nil, SPL.ctx())
    out.backFromNone = tostring(FOShared.getPlannedCrop(6, y))
    d = card()
    d.actions[1].run(nil, SPL.ctx())
    out.backTwice = tostring(FOShared.getPlannedCrop(6, y))
    d = card()
    out.clearOn = d.actions[3].enabled ~= false
    d.actions[3].run(nil, SPL.ctx())
    out.cleared = tostring(FOShared.getPlannedCrop(6, y))
    out.names = table.concat(out.names, "|")
    SPL.restorePlans(saved)
    return out
end)()""")
plantable = [x.name for x in lua.eval("FOCrops.getPlantable()").values()]
titles = [x.title for x in lua.eval("FOCrops.getPlantable()").values()]
check(titles == sorted(titles, key=str.lower) and "OILSEEDRADISH" in plantable and r.forward == ",".join(plantable + ["nil"]),
      "PLAN-030 Crop > steps through every plantable crop (cover crops too) in title order, then nothing planned",
      f"{r.forward}")
check(r.backFromNone == plantable[-1] and r.backTwice == plantable[-2] and r.names == f"{T('pln_prevCrop')}|{T('pln_nextCrop')}|{T('pln_clear')}",
      "PLAN-030 < Crop steps backwards, from nothing planned to the last crop", f"{r.backFromNone} {r.backTwice} {r.names}")
check(r.clearOff and r.clearOn and r.cleared == "nil", "PLAN-031 Clear takes the crop out; grayed out when nothing is planned",
      f"{r.clearOff} {r.clearOn} {r.cleared}")

# PLAN-032: plantable = a sowing month, shown on the map, not a permanent crop (extra fruit types for this check only)
r = lua.eval(r"""(function()
    local keep = {list = FOCrops.list, byIdx = FOCrops.byIdx, byNameMap = FOCrops.byNameMap}
    local nFill, nFruit = #fillTypes, #fruitTypes
    local function addTemp(name, sow, shown)
        local ft = {index = #fillTypes + 1, name = name, title = name, pricePerLiter = 0.5, hudOverlayFilename = "x.dds"}
        fillTypes[#fillTypes + 1] = ft
        local fruit = {index = #fruitTypes + 1, name = name, fillType = ft, shownOnMap = shown, numGrowthStates = 5,
                       minHarvestingGrowthState = 4, maxHarvestingGrowthState = 4, literPerSqm = 1, seedUsagePerSqm = 0.03,
                       defaultMapColor = {1, 1, 1}, sow = sow}
        function fruit:getIsPlantableInPeriod(mode, p) return self.sow[p] == true end
        fruitTypes[#fruitTypes + 1] = fruit
    end
    addTemp("GRAPE", {[1] = true}, true)
    addTemp("POPLAR", {[2] = true}, true)
    addTemp("NOSOWCROP", {}, true)
    addTemp("HIDDENCROP", {[1] = true}, false)
    addTemp("NEWCROP", {[2] = true}, true)
    FOCrops.reset()
    local names = {}
    for _, c in ipairs(FOCrops.getPlantable()) do names[c.name] = true end
    while #fruitTypes > nFruit do table.remove(fruitTypes) end
    while #fillTypes > nFill do table.remove(fillTypes) end
    FOCrops.list, FOCrops.byIdx, FOCrops.byNameMap = keep.list, keep.byIdx, keep.byNameMap
    FOData.invalidate()
    return {grape = names.GRAPE == true, poplar = names.POPLAR == true, nosow = names.NOSOWCROP == true,
            hidden = names.HIDDENCROP == true, new = names.NEWCROP == true, wheat = names.WHEAT == true}
end)()""")
check(r.new and r.wheat and not r.grape and not r.poplar and not r.nosow and not r.hidden,
      "PLAN-032 plantable: a sowing month and shown on the map, no permanent crops",
      f"new {r.new} wheat {r.wheat} grape {r.grape} poplar {r.poplar} nosow {r.nosow} hidden {r.hidden}")

# ---------------------------------------------------------------------------------------------------------------------
# Rotation
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    local old = SPL.set({planCatchCrops = true})
    -- field 1: wheat grows; barley planned this year, soybeans next year (a cover crop fits after barley), wheat after
    SPL.plan(1, now, "BARLEY"); SPL.plan(1, now + 1, "SOYBEAN"); SPL.plan(1, now + 2, "WHEAT")
    -- field 4: sugar beet grows, planned again (Poor); field 2: canola grows, wheat next (Good); field 6: nothing next
    SPL.plan(4, now + 1, "SUGARBEET"); SPL.plan(2, now + 1, "WHEAT")
    local s = SPL.open("rotation")
    local out = {}
    local r1 = SPL.row(s, 1)
    out.seq1 = r1.cells.sequence
    out.badge1 = r1.cells.score.text
    out.advice1 = r1.cells.advice.text
    out.seq4 = SPL.row(s, 4).cells.sequence
    local r6 = SPL.row(s, 6)
    out.badge6, out.advice6 = r6.cells.score.text, r6.cells.advice.text
    -- the tiles against the rows
    local good, poor, catches = 0, 0, 0
    for _, row in ipairs(s.view.rows) do
        local sc = row.sort.score
        if sc ~= 9 and sc > 0 then good = good + 1 elseif sc ~= 9 and sc < 0 then poor = poor + 1 end
        if type(row.cells.sequence) == "string" and string.find(row.cells.sequence, "(", 1, true) then catches = catches + 1 end
    end
    local k = s.view.kpis
    out.good, out.poor, out.catches = good, poor, catches
    out.tiles = tostring(k[1].value == tostring(good)) .. tostring(k[2].value == tostring(poor)) .. tostring(k[3].value == tostring(catches))
        .. tostring(k[3].sub == FarmOps.text("pln_kpiCatchSub")) .. tostring(k[4].value == FarmOps.text("pln_strict_normal"))
    -- order on the screen: worst first, not planned last
    local order = {}
    for _, row in ipairs(s.rows) do order[#order + 1] = row.sort.score end
    out.order = table.concat(order, ",")
    -- the card's buttons and note
    local d = SPL.detail(s, 1)
    local c = SPL.ctx()
    d.actions[1].run(nil, c)
    out.edit = d.actions[1].text .. ">" .. table.concat(c.opened, "/")
    d.actions[2].run(nil, c)
    out.why = d.actions[2].text .. ">" .. table.concat(c.opened, "/")
    out.note = d.notes
    SPL.unset(old)
    s = SPL.open("rotation")
    out.catchOff = s.view.kpis[3].sub
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.seq1 == "Wheat  »  Barley  »  (Oilseed Radish)  »  Soybeans  »  Wheat",
      "PLAN-040 the sequence: the crop now, a different crop planned this year, the cover crop in brackets, the next crop and the one after",
      str(r.seq1))
check(r.seq4 == "Canola  »  Sugar Beet  »  Sugar Beet", "PLAN-040 the sequence starts with the last harvest when it differs from the crop now",
      str(r.seq4))
check(r.badge1 == T("pln_good") and r.advice1 == T("rot_neutral"),
      "PLAN-040 the verdict badge and the advice of the next crop", f"{r.badge1} {r.advice1}")
check(r.badge6 == T("pln_unplanned") and r.advice6 == T("pln_planToRate"),
      "PLAN-042 a field without a next crop shows Not planned and asks to plan it", f"{r.badge6} {r.advice6}")
check(r.good >= 1 and r.poor >= 1 and r.catches == 2 and r.tiles == "truetruetruetruetrue" and r.catchOff == T("pln_kpiCatchOff"),
      "PLAN-043 tiles: Good rotations, To rethink, Cover crops (or switched off), the strictness",
      f"{r.good} {r.poor} {r.catches} {r.tiles} {r.catchOff}")
order = [int(x) for x in str(r.order).split(",")]
check(order == sorted(order) and order[0] < 0 and order[-1] == 9, "PLAN-044 the list starts with the worst verdict, fields without a next crop last",
      str(order))
check(r.edit == f"{T('pln_editPlan')}>plan/plan/1" and r.why == f"{T('tab_plan_why')}>plan/why/1",
      "PLAN-045 the card has Edit plan (5-year plan on the field) and Why (on the field)", f"{r.edit} {r.why}")
check(r.note == T("pln_rotationNote") and "rule of thumb" in r.note, "PLAN-071 the rotation texts say the rules are FarmOps's rules of thumb",
      str(r.note))

# ---------------------------------------------------------------------------------------------------------------------
# Rotation rules
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local C = FOCrops.byName
    local W, B, CA, M, SB, G, SO, R = C("WHEAT"), C("BARLEY"), C("CANOLA"), C("MAIZE"), C("SUGARBEET"), C("GRASS"), C("SOYBEAN"), C("OILSEEDRADISH")
    local otherRoot = {index = 901, title = "Potato", group = "root"}
    local otherCorn = {index = 902, title = "Silage corn", group = "maize"}
    local regrow = {index = 903, title = "Clover-ish", group = "other", regrows = true}
    local function s(a, b) return (FOCrops.rotationScore(a, b)) end
    local function chk(a, b, strict, earlier) return FOCrops.rotationCheck(a, b, strict, earlier).score end
    local out = {
        same = s(W, W), grassSame = s(G, G), regrowSame = s(regrow, regrow),
        legume = s(SO, W), grass = s(G, W), rootCereal = s(SB, W), oilCereal = s(CA, B),
        cereal = s(W, B), corn = s(M, otherCorn), root = s(SB, otherRoot),
        other = s(W, CA), unknown = s(nil, W),
        catchMain = chk(R, W, "normal", W), catchNone = chk(R, W, "normal", nil), catchTop = chk(R, W, "normal", SO),
        strictFair = chk(W, B, "strict"), relaxedPoor = chk(W, W, "relaxed"), normalFair = chk(W, B, "normal"),
        normalPoor = chk(W, W, "normal"), strictPoor = chk(W, W, "strict"), relaxedFair = chk(W, B, "relaxed"),
    }
    -- every pair of crops stays within -2 .. 2, with every strictness and a cover crop in between
    local lo, hi = 0, 0
    local list = FOCrops.getPlantable()
    for _, a in ipairs(list) do
        for _, b in ipairs(list) do
            for _, st in ipairs({"relaxed", "normal", "strict"}) do
                for _, v in ipairs({chk(a, b, st), chk(R, b, st, a)}) do
                    lo, hi = math.min(lo, v), math.max(hi, v)
                end
            end
        end
    end
    out.lo, out.hi = lo, hi
    return out
end)()""")
check(r.lo == -2 and r.hi == 2, "PLAN-060 a verdict is a score from -2 to 2", f"{r.lo} {r.hi}")
check(r.same == -2 and r.grassSame == 0 and r.regrowSame == 0, "PLAN-063 the same crop again is Poor, grass and regrowing crops are OK to keep",
      f"{r.same} {r.grassSame} {r.regrowSame}")
check(r.legume == 2 and r.grass == 1 and r.rootCereal == 1 and r.oilCereal == 1,
      "PLAN-064 after a legume Good +2; after grass, a cereal after a root crop or an oilseed Good +1",
      f"{r.legume} {r.grass} {r.rootCereal} {r.oilCereal}")
check(r.cereal == -1 and r.corn == -1 and r.root == -2, "PLAN-065 cereal after cereal and corn after corn are Fair, root after root Poor",
      f"{r.cereal} {r.corn} {r.root}")
check(r.other == 0 and r.unknown == 0, "PLAN-066 any other pair, or an unknown crop before, is OK", f"{r.other} {r.unknown}")
check(r.catchMain == -1 and r.catchNone == 1 and r.catchTop == 2,
      "PLAN-067 a cover crop in between: the main crop before counts, one step up (at most +2); no main crop known: +1",
      f"{r.catchMain} {r.catchNone} {r.catchTop}")
check(r.strictFair == -2 and r.relaxedPoor == -1 and r.normalFair == -1 and r.normalPoor == -2 and r.strictPoor == -2 and r.relaxedFair == -1,
      "PLAN-068 Strict turns Fair into Poor, Relaxed Poor into Fair, Normal keeps the rule",
      f"{r.strictFair} {r.relaxedPoor} {r.normalFair} {r.normalPoor}")

# the badge of each score on the 5-year plan's card (PLAN-060) and the crop before a year (PLAN-061, PLAN-062)
r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    -- field 2 (canola grows): wheat Good +1, barley Fair, barley again Poor, canola OK; field 3 (barley grows): soybeans
    -- OK, wheat after soybeans Good +2
    SPL.plan(2, now + 1, "WHEAT"); SPL.plan(2, now + 2, "BARLEY"); SPL.plan(2, now + 3, "BARLEY"); SPL.plan(2, now + 4, "CANOLA")
    SPL.plan(3, now + 1, "SOYBEAN"); SPL.plan(3, now + 2, "WHEAT")
    local s = SPL.open("plan", 1)
    local out = {badges = {}, scores = {}}
    for _, pair in ipairs({{2, 1}, {2, 2}, {2, 3}, {2, 4}, {3, 1}, {3, 2}}) do
        local info = FOFields.byId(pair[1])
        local y = now + pair[2]
        local v = FOViewPlan.verdict(info, y, FOCrops.byName(FOShared.getPlannedCrop(pair[1], y)))
        out.scores[#out.scores + 1] = v.score
        local value = SPL.line(SPL.detail(s, pair[1]), FarmOps.text("ui_year", y)).value
        out.badges[#out.badges + 1] = string.match(value, "·%s+(.+)$")
    end
    out.badges, out.scores = table.concat(out.badges, ","), table.concat(out.scores, ",")
    -- the crop before: the plan of the year before, a suggestion (extra), the crop now, the last harvest
    local f1 = FOFields.byId(1)
    SPL.plan(1, now + 1, "CANOLA")
    local v = FOViewPlan.verdict(f1, now + 2, FOCrops.byName("WHEAT"))
    out.fromPlan = v.previous.name .. ":" .. v.source
    v = FOViewPlan.verdict(f1, now + 3, FOCrops.byName("WHEAT"), {[1] = {[now + 2] = FOCrops.byName("MAIZE")}})
    out.fromExtra = v.previous.name .. ":" .. v.source
    v = FOViewPlan.verdict(f1, now + 3, FOCrops.byName("WHEAT"))
    out.fromNow = v.previous.name .. ":" .. v.source
    -- a bare field: the last harvest (the field history first, else the server's harvest log)
    SPL.setField(1, {fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED, spray = 0, lime = 1, plow = 1})
    f1 = FOFields.byId(1)
    v = FOViewPlan.verdict(f1, now + 3, FOCrops.byName("WHEAT"))
    out.fromLog = tostring(v.previous and v.previous.name) .. ":" .. tostring(v.source)
    local events = FOHistory.getFieldEvents
    FOHistory.getFieldEvents = function(id) if id == 1 then return {{kind = "harvested", crop = "CANOLA", year = now - 1}} end return events(id) end
    v = FOViewPlan.verdict(f1, now + 3, FOCrops.byName("WHEAT"))
    out.fromHistory = tostring(v.previous and v.previous.name) .. ":" .. tostring(v.source)
    FOHistory.getFieldEvents = events
    SPL.restoreFields()
    -- the current year: the crop growing now is the planned one (or nothing is planned): the last harvest before
    -- this year; a different crop planned: the crop growing now
    local f4 = FOFields.byId(4)
    v = FOViewPlan.verdict(f4, now, FOCrops.byName("SUGARBEET"))
    out.growing = tostring(v.previous and v.previous.name) .. ":" .. tostring(v.source)
    SPL.plan(4, now, "SUGARBEET")
    v = FOViewPlan.verdict(f4, now, FOCrops.byName("SUGARBEET"))
    out.growingPlanned = tostring(v.previous and v.previous.name) .. ":" .. tostring(v.source)
    SPL.plan(4, now, "MAIZE")
    v = FOViewPlan.verdict(f4, now, FOCrops.byName("MAIZE"))
    out.otherPlanned = tostring(v.previous and v.previous.name) .. ":" .. tostring(v.source)
    -- the harvest log of field 4: canola this year, sugar beet the year before
    local seasons = {}
    for _, se in ipairs(FOHarvestLog.getSeasons(4)) do seasons[#seasons + 1] = se.crop.name .. se.year end
    out.log4 = table.concat(seasons, ",")
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.scores == "1,-1,-2,0,0,2" and r.badges == ",".join([T("pln_good"), T("pln_fair"), T("pln_poor"), T("pln_ok"), T("pln_ok"), T("pln_good")]),
      "PLAN-060 shown as Poor (-2), Fair (-1), OK (0) or Good (1 and 2)", f"{r.scores} {r.badges}")
check(r.fromPlan == "CANOLA:plan" and r.fromExtra == "MAIZE:plan" and r.fromNow == "WHEAT:now",
      "PLAN-061 the crop before: the plan (or a suggestion) of the year before, else the crop on the field now",
      f"{r.fromPlan} {r.fromExtra} {r.fromNow}")
check(r.fromLog == "WHEAT:last" and r.fromHistory == "CANOLA:last",
      "PLAN-061 without a crop: the last harvest, from the field history first, else the server's harvest log", f"{r.fromLog} {r.fromHistory}")
check(str(r.log4).startswith("CANOLA" + str(NOW)) and r.growing == "SUGARBEET:last" and r.growingPlanned == "SUGARBEET:last"
      and r.otherPlanned == "SUGARBEET:now",
      "PLAN-062 this year, with the growing crop planned or nothing planned, the crop before is the last harvest before this year",
      f"{r.log4} {r.growing} {r.growingPlanned} {r.otherPlanned}")

# PLAN-069 / PLAN-070: cover crops in the gap
r = lua.eval(r"""(function()
    local C = FOCrops.byName
    local function cc(a, b)
        local crop, p = FOCrops.catchCropFor(C(a), C(b))
        return tostring(crop and crop.name) .. ":" .. tostring(p)
    end
    local out = {barleySoy = cc("BARLEY", "SOYBEAN"), barleyCanola = cc("BARLEY", "CANOLA"), canolaCanola = cc("CANOLA", "CANOLA"),
                 canolaWheat = cc("CANOLA", "WHEAT")}
    -- with the setting the verdict counts the cover crop in between; without it, none is suggested
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    SPL.plan(1, now + 1, "BARLEY")
    local f1 = FOFields.byId(1)
    local old = SPL.set({planCatchCrops = false})
    local v = FOViewPlan.verdict(f1, now + 2, C("SOYBEAN"))
    out.off = tostring(v.catchSuggested and v.catchSuggested.name) .. ":" .. v.score
    SPL.unset(old)
    old = SPL.set({planCatchCrops = true})
    v = FOViewPlan.verdict(f1, now + 2, C("SOYBEAN"))
    out.on = tostring(v.catchSuggested and v.catchSuggested.name) .. ":" .. tostring(v.sowPeriod) .. ":" .. v.score .. ":" .. tostring(v.catch and v.catch.name)
    SPL.unset(old)
    SPL.restorePlans(saved)
    return out
end)()""")
# barley is harvested May - Jun, soybeans sown from March: the field lies free; canola is sown in August, one month after
check(r.barleySoy == "OILSEEDRADISH:5" and r.barleyCanola == "nil:nil",
      "PLAN-069 a cover crop is suggested where the field lies free two months or more before the next sowing", f"{r.barleySoy} {r.barleyCanola}")
check(r.canolaCanola == "nil:nil" and r.canolaWheat == "OILSEEDRADISH:5",
      "PLAN-070 the cover crop must be sowable at least two months before the next crop's sowing", f"{r.canolaCanola} {r.canolaWheat}")
check(r.off == "nil:0" and r.on == "OILSEEDRADISH:5:1:OILSEEDRADISH",
      "PLAN-069, PLAN-070 with Prefer cover crops on the verdict counts the cover crop as the crop in between", f"{r.off} {r.on}")

# ---------------------------------------------------------------------------------------------------------------------
# Demand (stubbed needs and stock)
# ---------------------------------------------------------------------------------------------------------------------

lua.execute(r"""
function SPL.stubDemand(anim, prod, stock)
    SPL.demandSaved = {a = FOAnimals.getDemand, p = FOProduction.getDemand, s = FOStorage.getTotals}
    FOAnimals.getDemand = function() return anim end
    FOProduction.getDemand = function() return prod end
    FOStorage.getTotals = function() return stock end
    FOData.invalidate()
end
function SPL.unstubDemand()
    local s = SPL.demandSaved
    FOAnimals.getDemand, FOProduction.getDemand, FOStorage.getTotals = s.a, s.p, s.s
    FOData.invalidate()
end
""")

r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    local W, B = FOCrops.byName("WHEAT"), FOCrops.byName("BARLEY")
    local water = g_fillTypeManager:getFillTypeIndexByName("WATER")
    SPL.stubDemand({{title = "Mix", fillTypes = {W.fillTypeIndex, B.fillTypeIndex}, litersPerMonth = 1000},
                    {title = "Water", fillTypeIndex = water, litersPerMonth = 100}},
                   {{title = "Wheat", fillTypeIndex = W.fillTypeIndex, litersPerMonth = 50000}},
                   {[W.fillTypeIndex] = 100, [B.fillTypeIndex] = 200, [water] = 50})
    -- this year: what grows (wheat on field 1, barley on field 3)
    local s = SPL.open("demand", 1)
    local mix = SPL.row(s, "Mix").entry
    local harvest, area = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        if info.crop == W or info.crop == B then
            harvest = harvest + info.crop.literPerSqm * info.areaHa * 10000 * (info.yieldFactor or 1)
            area = area + info.areaHa
        end
    end
    local out = {stock = mix.stock, harvest = math.abs(mix.harvest - harvest) < 1e-6, area = math.abs(mix.area - area) < 1e-9}
    -- next year: the plan; wheat on field 1, barley on field 2, canola on field 6
    SPL.plan(1, now + 1, "WHEAT"); SPL.plan(2, now + 1, "BARLEY"); SPL.plan(6, now + 1, "CANOLA")
    s = SPL.open("demand", 2)
    local f1, f2 = FOFields.byId(1), FOFields.byId(2)
    local wheatRow, mixRow = SPL.row(s, tostring(W.fillTypeIndex)), SPL.row(s, "Mix")
    out.wheatArea = math.abs(wheatRow.entry.area - f1.areaHa) < 1e-9
    out.mixArea = math.abs(mixRow.entry.area - f1.areaHa - f2.areaHa) < 1e-9
    out.wheatColor = wheatRow.cells.area.color
    out.mixColor = mixRow.cells.area.color
    out.mixText = mixRow.cells.area.text == FarmOps.formatNumber(mixRow.entry.area, 1) .. " / " .. FarmOps.formatArea(mixRow.entry.neededHa, 1)
    out.mixNeedSmall = mixRow.entry.area >= mixRow.entry.neededHa and wheatRow.entry.area < wheatRow.entry.neededHa
    -- the card of a good from the fields, with and without the needs reserve
    local function card(row, reserve)
        local o = SPL.set({planReserve = reserve})
        local d = s.view.detail(row, s.ctx)
        SPL.unset(o)
        return d
    end
    local d = card(wheatRow, 10)
    local labels = {}
    for _, l in ipairs(d.lines) do labels[#labels + 1] = l.label end
    out.labels = table.concat(labels, "|")
    local e = wheatRow.entry
    local factor = 0
    local sum, ha = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do sum = sum + (info.yieldFactor or 1) * info.areaHa; ha = ha + info.areaHa end
    factor = sum / ha
    out.vals = {
        SPL.line(d, FarmOps.text("pln_colNeed")).value == FarmOps.formatVolume(e.perYear),
        SPL.line(d, FarmOps.text("pln_perMonth")).value == FarmOps.formatVolume(e.perYear / 12),
        SPL.line(d, FarmOps.text("pln_colStock")).value == FarmOps.formatVolume(e.stock),
        SPL.line(d, FarmOps.text("pln_fromFields")).value == FarmOps.text("pln_fromFieldsYes", W.title, FarmOps.formatVolumeShort(W.literPerSqm * 10000 * factor)),
        SPL.line(d, FarmOps.text("pln_colHarvest")).value == FarmOps.formatVolume(e.harvest),
        SPL.line(d, FarmOps.text("pln_areaPlanned")).value == FarmOps.formatArea(e.area, 1),
        SPL.line(d, FarmOps.text("pln_areaNeeded")).value == FarmOps.formatArea(e.neededHa, 1),
        SPL.line(d, FarmOps.text("pln_target")).value == FarmOps.formatVolume(e.perYear * 1.1),
        SPL.line(d, FarmOps.text("pln_missing")).value == FarmOps.formatVolume(math.max(0, e.perYear - e.harvest)),
        SPL.line(d, FarmOps.text("pln_colCover")).value == FarmOps.formatPercent(math.min(e.harvest / e.perYear, 9.99)),
        d.badge.text == FarmOps.text("pln_short"),
    }
    for i, v in ipairs(out.vals) do out.vals[i] = tostring(v) end
    out.vals = table.concat(out.vals, ",")
    out.noTarget = SPL.line(card(wheatRow, 0), FarmOps.text("pln_target")) == nil
    -- Covered: the mixed group of next year
    out.mixBadge = card(mixRow, 10).badge.text
    -- buttons of a good from the fields; none for water
    local c = SPL.ctx()
    d.actions[1].run(nil, c); out.go1 = d.actions[1].text .. ">" .. table.concat(c.opened, "/")
    d.actions[2].run(nil, c); out.go2 = d.actions[2].text .. ">" .. table.concat(c.opened, "/")
    out.waterActions = tostring(card(SPL.row(s, tostring(water)), 10).actions)
    SPL.unstubDemand()
    -- nothing needed: a message
    SPL.stubDemand({}, {}, {})
    s = SPL.open("demand", 1)
    out.none = #s.view.rows .. ":" .. tostring(s.view.empty)
    SPL.unstubDemand()
    s.ctx.state.yearIndex = 1
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.stock == 300 and r.harvest and r.area, "PLAN-081 a feed group of several fill types counts the stock, harvest and area of each",
      f"{r.stock} {r.harvest} {r.area}")
check(r.wheatArea and r.mixArea and r.mixText, "PLAN-086 area planned = the own fields whose crop that year gives the good",
      f"{r.wheatArea} {r.mixArea} {r.mixText}")
check(r.mixNeedSmall and r.mixColor == "good" and r.wheatColor == "warn", "PLAN-086 green when it reaches the area needed, orange below",
      f"{r.mixColor} {r.wheatColor}")
want_labels = "|".join(T(k) for k in ["pln_colNeed", "pln_perMonth", "pln_colStock", "pln_fromFields", "pln_colHarvest", "pln_areaPlanned",
                                       "pln_areaNeeded", "pln_target", "pln_missing", "pln_colCover"])
check(r.labels == want_labels and r.vals == ",".join(["true"] * 11) and r.noTarget and r.mixBadge == T("pln_covered"),
      "PLAN-091 the card: need per year and month, stock, best crop and its yield, harvest, areas, target with the reserve, missing, coverage, badge",
      f"{r.labels} / {r.vals} / {r.noTarget} {r.mixBadge}")
check(r.go1 == f"{T('tab_plan_suggest')}>plan/suggest" and r.go2 == f"{T('tab_plan_plan')}>plan/plan" and r.waterActions == "nil",
      "PLAN-092 a good from the fields has buttons to Suggestions and the 5-year plan", f"{r.go1} {r.go2} {r.waterActions}")
check(r.none == f"0:{T('pln_noDemand')}", "PLAN-093 a farm that needs nothing sees a message saying so", str(r.none))

# PLAN-080 / PLAN-088 / PLAN-089: the rows and the tiles of Demand (stubbed needs: wheat and soybeans for the animals,
# barley for a production, water)
r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    local W, B, S = FOCrops.byName("WHEAT"), FOCrops.byName("BARLEY"), FOCrops.byName("SOYBEAN")
    local water = g_fillTypeManager:getFillTypeIndexByName("WATER")
    local old = SPL.set({planReserve = 10})
    -- soybeans: nothing grows, the stock is 105 % of a year's need (covered without the 10 % reserve)
    SPL.stubDemand({{title = "Wheat", fillTypeIndex = W.fillTypeIndex, litersPerMonth = 1000},
                    {title = "Soybeans", fillTypeIndex = S.fillTypeIndex, litersPerMonth = 1000},
                    {title = "Water", fillTypeIndex = water, litersPerMonth = 100}},
                   {{title = "Barley", fillTypeIndex = B.fillTypeIndex, litersPerMonth = 1000000}},
                   {[W.fillTypeIndex] = 100, [S.fillTypeIndex] = 12600, [water] = 600})
    local s = SPL.open("demand", 1)
    local out = {}
    local cols = {}
    for _, c in ipairs(s.view.columns) do cols[#cols + 1] = c.key end
    out.cols = table.concat(cols, ",")
    local function row(index) return SPL.row(s, tostring(index)) end
    local T = FarmOps.text
    local wr, br, sr, xr = row(W.fillTypeIndex), row(B.fillTypeIndex), row(S.fillTypeIndex), row(water)
    out.cells = {wr.cells.need == FarmOps.formatVolumeShort(12000), wr.cells.stock == FarmOps.formatVolumeShort(100),
                 sr.cells.harvest == FarmOps.formatVolumeShort(0) and xr.cells.harvest.text == "-", br.cells.source.text == T("pln_src_production"),
                 wr.cells.source.text == T("pln_src_animals"), type(wr.cells.cover.value) == "number",
                 xr.cells.area.text == T("pln_notFromFields")}
    for i, v in ipairs(out.cells) do out.cells[i] = tostring(v) end
    out.cells = table.concat(out.cells, ",")
    local f1, f3 = FOFields.byId(1), FOFields.byId(3)
    local needed = 0
    for _, rw in ipairs(s.view.rows) do if rw.entry.neededHa ~= nil and rw.entry.best ~= nil then needed = needed + rw.entry.neededHa end end
    local k = s.view.kpis
    out.tiles = {k[1].value == T("ui_year", now), k[2].value == "4", k[3].value == "2 / 3",
                 k[4].value == FarmOps.formatNumber(f1.areaHa + f3.areaHa, 1) .. " / " .. FarmOps.formatArea(needed, 1), k[5].value == "1",
                 f1.crop == W and f3.crop == B}
    for i, v in ipairs(out.tiles) do out.tiles[i] = tostring(v) end
    out.tiles = table.concat(out.tiles, ",")
    SPL.unstubDemand()
    -- only goods no field gives: Plan covers reads "-"
    SPL.stubDemand({{title = "Water", fillTypeIndex = water, litersPerMonth = 100}}, {}, {[water] = 50})
    s = SPL.open("demand", 1)
    out.dash = s.view.kpis[3].value .. "|" .. s.view.kpis[3].sub
    SPL.unstubDemand()
    SPL.unset(old)
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.cols == "good,need,stock,harvest,area,cover,source" and r.cells == ",".join(["true"] * 7),
      "PLAN-080 Demand: need per year (monthly x 12), stock, planned harvest, area planned / needed, coverage, who uses it",
      f"{r.cols} {r.cells}")
check(r.tiles == ",".join(["true"] * 6) and r.dash == f"-|{T('pln_kpiNeedsNone')}",
      "PLAN-088 tiles: the year, Goods needed, Plan covers (- when none from the fields), Hectares planned / needed, Not from fields",
      f"{r.tiles} {r.dash}")
check(r.tiles.split(",")[2] == "true",
      "PLAN-089 Plan covers counts goods whose stock plus harvest reaches a year's need, without the needs reserve (soybeans at 105 %)",
      r.tiles)

# ---------------------------------------------------------------------------------------------------------------------
# Forecast
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPL.copyPlans()
    local now = FarmOps.now().year
    SPL.emptyPlan()
    -- field 3 bare with barley planned this year; field 2 bare with nothing planned
    SPL.setField(3, {fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED, spray = 0, lime = 1, plow = 1})
    SPL.setField(2, {fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED, spray = 0, lime = 1, plow = 1})
    SPL.plan(3, now, "BARLEY")
    local s = SPL.open("forecast")
    local out = {rows = #s.view.rows}
    local seeds = g_fillTypeManager:getFillTypeByName("SEEDS")
    local total, ha, byCrop, okValues, n = 0, 0, {}, 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local row = SPL.row(s, info.id)
        local crop, planned = info.crop, false
        if crop == nil then crop = FOCrops.byName(FOShared.getPlannedCrop(info.id, now) or ""); planned = true end
        if crop ~= nil then
            n = n + 1
            local liters = crop.literPerSqm * info.areaHa * 10000 * (info.yieldFactor or 1)
            local value = liters * FOCrops.bestPrice(crop)
            local seed = planned and crop.seedUsagePerSqm * info.areaHa * 10000 * seeds.pricePerLiter or 0
            if row ~= nil and math.abs(row.sort.value - (value - seed)) < 1e-6
                and row.cells.source.text == FarmOps.text(planned and "pln_from_plan" or "pln_from_now") then
                okValues = okValues + 1
            end
            total, ha = total + value - seed, ha + info.areaHa
            byCrop[crop.title] = (byCrop[crop.title] or 0) + value
        end
    end
    out.n, out.okValues = n, okValues
    out.row2 = SPL.row(s, 2) == nil
    out.f3 = SPL.row(s, 3).cells.source.text
    local best, bestValue = nil, 0
    for title, v in pairs(byCrop) do if v > bestValue then best, bestValue = title, v end end
    local k = s.view.kpis
    out.tiles = tostring(k[1].value == FarmOps.formatMoney(total)) .. tostring(k[2].value == FarmOps.formatArea(ha, 1))
        .. tostring(k[3].value == FarmOps.formatMoney(total / ha)) .. tostring(k[4].value == best) .. tostring(k[5].value == "1")
    local order = {}
    for _, row in ipairs(s.rows) do order[#order + 1] = row.sort.value end
    out.sorted = true
    for i = 2, #order do if order[i] > order[i - 1] then out.sorted = false end end
    -- a crop without a yield gets no row and counts as not planned
    local grass = FOCrops.byName("GRASS")
    local lps = grass.literPerSqm
    grass.literPerSqm = 0
    FOData.invalidate()
    s = SPL.open("forecast")
    local grassFields = 0
    for _, info in ipairs(FOFields.getOwn()) do if info.crop == grass then grassFields = grassFields + 1 end end
    out.noYield = #s.view.rows == out.rows - grassFields and s.view.kpis[5].value == tostring(1 + grassFields) and grassFields > 0
    grass.literPerSqm = lps
    SPL.restoreFields()
    SPL.restorePlans(saved)
    return out
end)()""")
check(r.rows == r.n and r.okValues == r.n and r.f3 == T("pln_from_plan") and T("pln_from_now") == "Growing" and T("pln_from_plan") == "Planned",
      "PLAN-100 one row per own field with a growing crop (Growing) or, on a bare field, this year's plan (Planned)",
      f"{r.rows} {r.n} {r.okValues} {r.f3}")
check(r.row2 and r.noYield, "PLAN-101 fields with nothing growing or planned and crops without a yield get no row; Not planned counts them",
      f"{r.row2} {r.noYield}")
check(r.okValues == r.n and r.n > 0, "PLAN-102 a field's value = expected harvest x best price, less the seed for a planned crop", f"{r.okValues}/{r.n}")
check(r.tiles == "truetruetruetruetrue", "PLAN-103 tiles: income, area, income per ha, the best crop by value, Not planned", r.tiles)
check(r.sorted, "PLAN-104 the forecast starts with the highest value")
lua.execute("FOData.invalidate()")
