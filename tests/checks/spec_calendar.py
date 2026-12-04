# Calendar module (docs/specs/calendar.md, CAL-010 to CAL-078): the crop calendar, My fields, This month and Year tabs
# built from the fake savegame (tests/fakegame.lua: now is August = period 6, day 2 of 3, year 2), the farm's reminders
# (FOReminders) and the weather tab with a forecast made here (the fake game has none). Runs inside tests/test_offline.py
# with its globals (lua, check, LANGUAGE_FILES, lua_table, ...). Every change to the fakes is undone before the next check.

lua.execute("""
SPCAL = {}
-- builds a tab; keep = true keeps the readers' caches (fields changed in place stay changed)
function SPCAL.view(moduleId, tabId, keep)
    if not keep then FOData.invalidate() end
    FOScreen.open(moduleId, tabId)
    return FOScreen.instance.view
end
function SPCAL.row(view, key)
    for _, row in ipairs(view.rows or {}) do
        if row.key == key then return row end
    end
end
function SPCAL.detail(view, key)
    return view.detail(SPCAL.row(view, key), FOScreen.instance.ctx)
end
function SPCAL.actionText(detail, text)
    for _, a in ipairs(detail.actions or {}) do
        if a.text == text then return a end
    end
end
-- runs a card's action; returns where the window went and the toast it showed
function SPCAL.run(action, row)
    local s = FOScreen.instance
    s.toastText.text = ""
    action.run(row, s.ctx)
    local state = s:getTabState(s.module, s.tab)
    return s.module.id .. "/" .. s.tab.id .. "/" .. tostring(state.selectedKey), s.toastText.text
end
function SPCAL.extra2()
    FOScreen.instance:onClickExtra2()
    return FOScreen.instance.view
end
function SPCAL.kpis(view)
    local k = {}
    for i, kpi in ipairs(view.kpis) do k[i] = tostring(kpi.value) .. "|" .. tostring(kpi.sub) end
    return table.concat(k, ";")
end
function SPCAL.set(t)
    local p = {}
    for i = 1, 12 do if t ~= nil and t[i] then p[#p + 1] = i end end
    return table.concat(p, ",")
end
-- a month strip as text: "S", "H", "S H" or the month's initial per month
function SPCAL.strip(months)
    local p = {}
    for i = 1, 12 do p[i] = months[i].text end
    return table.concat(p, ",")
end
-- the crop plan for one check: plans[fieldId][year] = crop name; nothing else is planned
SPCAL.planned = FOShared.getPlannedCrop
function SPCAL.plan(plans)
    FOShared.getPlannedCrop = function(fieldId, year)
        local f = plans[fieldId]
        local crop = f ~= nil and f[year] or nil
        if crop == "" then return nil end
        return crop
    end
end
function SPCAL.unplan()
    FOShared.getPlannedCrop = SPCAL.planned
end
-- field 3 is bare (cultivated) for these checks, as tests/fakegame.lua makes it (test_offline.py sows barley on it)
SPCAL.field3 = {}
for k, v in pairs(fieldDefs[3]) do SPCAL.field3[k] = v end
fieldDefs[3].fruit, fieldDefs[3].growth, fieldDefs[3].ground = 0, 0, FieldGroundType.CULTIVATED
FOData.invalidate()
""")

T = lua.eval("FarmOps.text")

# ---------------------------------------------------------------------------------------------------------------------
# Crop calendar (CAL-010 to CAL-018)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local view = SPCAL.view("calendar", "crops")
    local keys = {}
    for _, row in ipairs(view.rows) do keys[#keys + 1] = row.key end
    out.keylist = table.concat(keys, ",")
    out.sortKey = view.sort.key
    -- every fruit of the fakes can be sown (they all have sowing months and show on the map)
    local plantable = {}
    for _, crop in ipairs(FOCrops.getAll()) do plantable[#plantable + 1] = crop.name end
    out.plantable = table.concat(plantable, ",")
    out.titlesSorted = true
    for i = 2, #view.rows do
        if view.rows[i].sort.crop < view.rows[i - 1].sort.crop then out.titlesSorted = false end
    end
    -- a crop hidden from the map and a permanent crop are left out
    local soy = FOCrops.byName("SOYBEAN")
    soy.shownOnMap = false
    local barley = FOCrops.byName("BARLEY")
    local group = barley.group
    barley.group = "permanent"
    view = SPCAL.view("calendar", "crops")
    local after = {}
    for _, row in ipairs(view.rows) do after[#after + 1] = row.key end
    out.leftOut = table.concat(after, ",")
    soy.shownOnMap = true
    barley.group = group
    view = SPCAL.view("calendar", "crops")
    -- CAL-011 / 012: the strips (August = period 6 is this month)
    out.wheat = SPCAL.strip(SPCAL.row(view, "WHEAT").cells.months)
    out.grass = SPCAL.strip(SPCAL.row(view, "GRASS").cells.months)
    local w = SPCAL.row(view, "WHEAT").cells.months
    out.wheatColors = w[7].color .. "," .. w[3].color .. "," .. w[1].color .. "," .. w[1].textColor
    out.grassColor = SPCAL.row(view, "GRASS").cells.months[1].color
    local highlighted, others = 0, 0
    for _, row in ipairs(view.rows) do
        local m = row.cells.months
        if (m[6].alpha == 1) or (m[6].color == "text" and m[6].textColor == "text") then highlighted = highlighted + 1 end
        for p = 1, 12 do
            if p ~= 6 and (m[p].alpha == 1 or (m[p].color == "text" and m[p].textColor == "text")) then others = others + 1 end
        end
    end
    out.highlighted = highlighted
    out.rowCount = #view.rows
    out.others = others
    out.canolaNow = SPCAL.row(view, "CANOLA").cells.months[6].alpha .. "," .. SPCAL.row(view, "CANOLA").cells.months[6].color
    out.wheatNow = w[6].text .. "," .. w[6].color .. "," .. w[6].textColor
    -- CAL-013: the game's sowing months, harvest months from the growth table
    local s, h = {}, {}
    for _, name in ipairs({"WHEAT", "SOYBEAN", "CANOLA", "GRASS"}) do
        local crop = FOCrops.byName(name)
        s[#s + 1] = name .. "=" .. SPCAL.set(crop.sow)
        h[#h + 1] = name .. "=" .. SPCAL.set(FOCrops.getHarvest(crop))
    end
    out.sow = table.concat(s, ";")
    out.harvest = table.concat(h, ";")
    -- CAL-015: sowing range and value per hectare
    local wr = SPCAL.row(view, "WHEAT")
    local crop = FOCrops.byName("WHEAT")
    out.range = wr.cells.sow.text
    out.rangeWant = FarmOps.periodName(7, true) .. " – " .. FarmOps.periodName(8, true)
    out.value = wr.cells.value
    out.valueWant = FarmOps.formatMoney(crop.literPerSqm * 10000 * FOCrops.bestPrice(crop))
    out.radishValue = SPCAL.row(view, "OILSEEDRADISH").cells.value
    -- CAL-016: tiles
    out.kpis = SPCAL.kpis(view)
    out.kpisWant = table.concat({FarmOps.periodName(6) .. "|" .. FarmOps.seasonName(6), "3|" .. T("cal_kpiCrops"),
        "2|" .. T("cal_kpiCrops"), T("cal_letterSow") .. "  ·  " .. T("cal_letterHarvest") .. "|" .. T("cal_kpiLegendSub")}, ";")
    -- CAL-017: a crop's card
    local d = SPCAL.detail(view, "WHEAT")
    local lines = {}
    for _, line in ipairs(d.lines) do lines[#lines + 1] = line.label .. "=" .. line.value end
    out.card = table.concat(lines, ";")
    local price = FOCrops.bestPrice(crop)
    out.cardWant = table.concat({T("cal_sowMonths") .. "=" .. out.rangeWant,
        T("cal_harvestMonths") .. "=" .. FarmOps.periodName(3, true) .. " – " .. FarmOps.periodName(4, true),
        T("cal_growthStages") .. "=8", T("cal_yieldPerHa") .. "=" .. FarmOps.formatVolume(10000),
        T("cal_pricePer1000") .. "=" .. FarmOps.formatPrice(price), T("cal_valuePerHa") .. "=" .. FarmOps.formatMoney(10000 * price),
        T("cal_seedPerHa") .. "=" .. FarmOps.formatVolume(0.03 * 10000), T("cal_regrows") .. "=" .. T("ui_no"),
        T("cal_group") .. "=" .. T("group_cereal"), T("cal_onFields") .. "=1"}, ";")
    out.badges = tostring(d.badge) .. "|" .. SPCAL.detail(view, "CANOLA").badge.text .. "|" .. SPCAL.detail(view, "SUGARBEET").badge.text
    out.badgesWant = "nil|" .. T("cal_sowNow") .. "|" .. T("cal_harvestNow")
    out.grassRegrows = SPCAL.detail(view, "GRASS").lines[8].value == T("ui_yes")
    -- CAL-018: Plan it
    out.plan = SPCAL.run(SPCAL.actionText(d, T("cal_planIt")), wr)
    return out
end)()""")
check(len(out.keylist.split(",")) == 8 and out.keylist == out.plantable and out.titlesSorted and out.sortKey == "crop",
      "CAL-010 one row per crop that can be sown on the map, sorted by name", f"{out.keylist} {out.sortKey}")
check(len(out.leftOut.split(",")) == len(out.keylist.split(",")) - 2
      and out.leftOut.split(",") == [k for k in out.keylist.split(",") if k not in ("BARLEY", "SOYBEAN")],
      "CAL-010 permanent crops and crops hidden from the map are left out", out.leftOut)
check(out.wheat == "M,A,H,H,J,A,S,S,N,D,J,F" and out.grass.split(",")[:7] == ["S H"] * 7,
      "CAL-011 the strip: S in sowing months, H in harvest months, S H when both, else the month's initial",
      f"{out.wheat} | {out.grass}")
check(out.wheatColors == "good,accent,line,faint" and out.grassColor == "info",
      "CAL-011 sowing months green, both blue", f"{out.wheatColors} {out.grassColor}")
check(out.highlighted == out.rowCount and out.others == 0 and out.canolaNow == "1,good" and out.wheatNow == "A,text,text",
      "CAL-012 the current month's cell is highlighted in every strip", f"{out.highlighted}/{out.rowCount} {out.others} {out.canolaNow}")
check(out.sow == "WHEAT=7,8;SOYBEAN=1,2,3;CANOLA=6,7;GRASS=1,2,3,4,5,6,7",
      "CAL-013 sowing months are the game's own", out.sow)
# by hand from the fake growth tables (a stage up at the end of every month but December and January): wheat sown in
# September is ready in May, sown in October in June; soybeans sown in March, April, May are ready in September, October,
# November and wither the month after
check(out.harvest.startswith("WHEAT=3,4;SOYBEAN=7,8,9;CANOLA=2,3;"),
      "CAL-013 harvest months come from the crop's growth after a sowing in each sowing month", out.harvest)
check(out.range == out.rangeWant and out.value == out.valueWant and out.radishValue == "-",
      "CAL-015 sowing months as a range and the value per hectare, - when unknown", f"{out.range} {out.value} {out.radishValue}")
check(out.kpis == out.kpisWant, "CAL-016 tiles: this month and its season, crops to sow now, to harvest now, the legend",
      f"{out.kpis} vs {out.kpisWant}")
check(out.card == out.cardWant, "CAL-017 a crop's card: sowing and harvest months, stages, yield, price, value, seed, regrows, "
      "group and the own fields", f"{out.card} vs {out.cardWant}")
check(out.badges == out.badgesWant and out.grassRegrows, "CAL-017 the card has a sow now or harvest now badge", out.badges)
check(out.plan.startswith("plan/plan/"), "CAL-018 the crop card's Plan it opens Crop plan > Plan", out.plan)

# CAL-014: the letters are this language's (German: S and E)
de = LANGUAGE_FILES.get("de", {})
check(de.get("fo_cal_letterSow") == "S" and de.get("fo_cal_letterHarvest") == "E" and T("cal_letterSow") == "S"
      and T("cal_letterHarvest") == "H", "CAL-014 the letters: English S and H, German S and E",
      f"{de.get('fo_cal_letterSow')} {de.get('fo_cal_letterHarvest')}")
g.SPCAL_DE = lua_table(de)
out = lua.eval("""(function()
    FarmOps.languageTexts = SPCAL_DE
    local view = SPCAL.view("calendar", "crops")
    local wheat = SPCAL.strip(SPCAL.row(view, "WHEAT").cells.months)
    local grass = SPCAL.row(view, "GRASS").cells.months[1].text
    FarmOps.languageTexts = nil
    return wheat .. "|" .. grass
end)()""")
check(out.split("|")[0].split(",")[2:4] == ["E", "E"] and out.split("|")[0].split(",")[6] == "S" and out.split("|")[1] == "S E",
      "CAL-014 the strip uses this language's letters", out)

# ---------------------------------------------------------------------------------------------------------------------
# My fields (CAL-020, CAL-026, CAL-027)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    SPCAL.plan({[1] = {[3] = "BARLEY"}, [3] = {[2] = "CANOLA"}, [6] = {[2] = "", [3] = ""}})
    local view = SPCAL.view("calendar", "fields")
    local keys, own = {}, {}
    for _, row in ipairs(view.rows) do keys[#keys + 1] = tostring(row.key) end
    for _, info in ipairs(FOFields.getOwn()) do own[#own + 1] = tostring(info.id) end
    out.keylist = table.concat(keys, ",")
    out.own = table.concat(own, ",")
    local all = {}
    for _, info in ipairs(FOFields.getOwn(true)) do all[#all + 1] = tostring(info.id) end
    out.all = table.concat(all, ",")
    -- a field marked Not farmed is left out
    FOFields.setNotFarmed(FOFields.byId(6), true)
    FOData.invalidate()
    local view2 = SPCAL.view("calendar", "fields")
    out.notFarmedGone = SPCAL.row(view2, 6) == nil and #view2.rows == #view.rows - 1
    FOFields.setNotFarmed(FOFields.byId(6), false)
    FOData.invalidate()
    view = SPCAL.view("calendar", "fields")
    out.sortKey = view.sort.key
    local ordered = true
    for i = 2, #view.rows do
        if view.rows[i].sort.field < view.rows[i - 1].sort.field then ordered = false end
    end
    out.ordered = ordered
    -- field 1: wheat ready (H in May, June), barley planned for next year (S in September, October)
    local r1 = SPCAL.row(view, 1)
    out.f1 = r1.cells.now .. "|" .. SPCAL.strip(r1.cells.months) .. "|" .. r1.cells.next.text
    out.f1Want = "Wheat|M,A,H,H,J,A,S,S,N,D,J,F|Barley"
    -- field 3: bare, canola planned for this year
    local r3 = SPCAL.row(view, 3)
    out.f3 = (type(r3.cells.now) == "table" and r3.cells.now.text or r3.cells.now) .. "|" .. SPCAL.strip(r3.cells.months) .. "|" .. r3.cells.next.text
    out.f3Want = "-|M,A,M,J,J,S,S,O,N,D,J,F|Canola"
    -- field 6: nothing planned
    local r6 = SPCAL.row(view, 6)
    out.f6 = r6.cells.next.text
    -- harvested and withered: no H, this year's plan
    SPCAL.plan({[1] = {[2] = "CANOLA", [3] = "BARLEY"}})
    FOData.invalidate()
    local f1 = FOFields.byId(1)
    local kind = f1.growthKind
    f1.growthKind = "harvested"
    view = SPCAL.view("calendar", "fields", true)
    r1 = SPCAL.row(view, 1)
    out.harvested = SPCAL.strip(r1.cells.months) .. "|" .. r1.cells.next.text
    f1.growthKind = "withered"
    view = SPCAL.view("calendar", "fields", true)
    r1 = SPCAL.row(view, 1)
    out.withered = SPCAL.strip(r1.cells.months) .. "|" .. r1.cells.next.text
    f1.growthKind = kind
    SPCAL.unplan()
    FOData.invalidate()
    return out
end)()""")
check(out.keylist == out.own and out.notFarmedGone and out.sortKey == "field" and out.ordered,
      "CAL-020 one row per own farmed field, sorted by number; Not farmed fields left out", f"{out.keylist} vs {out.all}")
check(out.f1 == out.f1Want, "CAL-020, CAL-026 the crop now, H in its harvest months, S of the crop planned next", out.f1)
check(out.f3 == out.f3Want, "CAL-026 a bare field: only the S of the crop planned next", out.f3)
check(out.harvested == "M,A,M,J,J,S,S,O,N,D,J,F|Canola" and out.withered == out.harvested,
      "CAL-026, CAL-027 a harvested or withered field shows no H and this year's plan", f"{out.harvested} {out.withered}")
check(out.f6 == T("cal_unplanned"), "CAL-027 not planned when the plan has none", out.f6)
check(out.f1.endswith("|Barley") and out.f3.endswith("|Canola"),
      "CAL-027 planned next: next year's while a crop is in the ground, this year's for a bare field")

# ---------------------------------------------------------------------------------------------------------------------
# This month (CAL-030 to CAL-035)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local view = SPCAL.view("calendar", "month")
    local kinds = {}
    for _, row in ipairs(view.rows) do kinds[#kinds + 1] = row.key end
    table.sort(kinds)
    out.keylist = table.concat(kinds, ",")
    local due = {}
    for _, info in ipairs(FOFields.getOwn()) do
        if info.topNeed ~= nil and info.topNeed.priority >= 55 then due[#due + 1] = "field_" .. tostring(info.id) end
    end
    out.due = #due
    out.dueShown = 0
    for _, key in ipairs(due) do if SPCAL.row(view, key) ~= nil then out.dueShown = out.dueShown + 1 end end
    out.sortKey = view.sort.key
    local order = {}
    for _, key in ipairs({"field_1", "sow_CANOLA", "harvest_GRASS", "contract_cmission5"}) do order[#order + 1] = SPCAL.row(view, key).sort.kind end
    out.order = table.concat(order, ",")
    -- a field whose top job is not due (below Soon) is not listed
    local f2 = FOFields.byId(2)
    local priority = f2.topNeed.priority
    f2.topNeed.priority = 54
    view = SPCAL.view("calendar", "month", true)
    out.notDue = SPCAL.row(view, "field_2") == nil
    f2.topNeed.priority = priority
    FOData.invalidate()
    view = SPCAL.view("calendar", "month")
    -- CAL-033: tiles
    out.kpis = SPCAL.kpis(view)
    out.kpisWant = table.concat({FarmOps.periodName(6) .. "|" .. T("cal_daysLeft", 1), "3|" .. T("cal_kpiCrops"), "2|" .. T("cal_kpiCrops"),
        tostring(out.due) .. "|" .. T("cal_kpiDueSub")}, ";")
    -- CAL-034: cards
    out.cropCard = SPCAL.detail(view, "sow_CANOLA").title == "Canola"
    local fc = SPCAL.detail(view, "field_1")
    out.fieldCard = fc ~= nil and fc.title == FOFields.detail(FOFields.byId(1), FOScreen.instance.ctx).title
    local cc = SPCAL.detail(view, "contract_cmission5")
    out.contractCard = cc.title
    out.contractGo = SPCAL.run(cc.actions[1], SPCAL.row(view, "contract_cmission5"))
    -- CAL-032: September: canola, grass and oilseed radish can't be sown in October
    view = SPCAL.view("calendar", "month")
    out.augustInfo = SPCAL.row(view, "sow_CANOLA").cells.info.text
    local env = g_currentMission.environment
    env.currentPeriod = 7
    view = SPCAL.view("calendar", "month")
    local last = {}
    for _, row in ipairs(view.rows) do
        if string.sub(row.key, 1, 4) == "sow_" then
            last[#last + 1] = row.key .. "=" .. tostring(row.cells.info.text == T("cal_lastMonth"))
        end
    end
    table.sort(last)
    out.last = table.concat(last, ",")
    env.currentPeriod = 6
    -- CAL-035: a month with nothing in it
    local plantable, own, active = FOCrops.getPlantable, FOFields.getOwn, FOContracts.getActive
    FOCrops.getPlantable = function() return {} end
    FOFields.getOwn = function() return {} end
    FOContracts.getActive = function() return {} end
    view = SPCAL.view("calendar", "month")
    out.quiet = #view.rows .. "|" .. tostring(view.empty == T("cal_quietMonth"))
    FOCrops.getPlantable, FOFields.getOwn, FOContracts.getActive = plantable, own, active
    FOData.invalidate()
    return out
end)()""")
want = sorted(["sow_CANOLA", "sow_GRASS", "sow_OILSEEDRADISH", "harvest_GRASS", "harvest_SUGARBEET",
               "contract_cmission5", "contract_cmission6"])
got = out.keylist.split(",")
check([k for k in got if not k.startswith("field_")] == want and out.dueShown == out.due and out.due > 0,
      "CAL-030 this month: crops to sow, crops to harvest, the own fields that are due and the active contracts", out.keylist)
check(out.notDue, "CAL-030 a field whose top job is not Soon or Urgent is not listed")
check(out.sortKey == "kind" and out.order == "1,2,3,4", "CAL-031 sorted by kind: due fields, sowing, harvest, contracts",
      f"{out.sortKey} {out.order}")
check(out.augustInfo != T("cal_lastMonth")
      and out.last == "sow_BARLEY=false,sow_CANOLA=true,sow_GRASS=true,sow_OILSEEDRADISH=true,sow_WHEAT=false",
      "CAL-032 a crop that can't be sown next month is marked last month to sow", f"{out.augustInfo} | {out.last}")
check(out.kpis == out.kpisWant, "CAL-033 tiles: the month with its days left, crops to sow, to harvest, fields due",
      f"{out.kpis} vs {out.kpisWant}")
check(out.cropCard and out.fieldCard and out.contractCard == "Weeding" and out.contractGo.startswith("contracts/active"),
      "CAL-034 a crop row opens the crop card, a field row the field card, a contract row a card that opens Contracts > Active",
      f"{out.cropCard} {out.fieldCard} {out.contractGo}")
check(out.quiet == "0|true", "CAL-035 a month with nothing in it says so", out.quiet)

# ---------------------------------------------------------------------------------------------------------------------
# Year (CAL-040 to CAL-049)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    -- plans: field 3 canola this year (bare), field 4 and 6 sugar beet next year (grouped in March, April, May)
    SPCAL.plan({[3] = {[2] = "CANOLA"}, [4] = {[3] = "SUGARBEET"}, [6] = {[3] = "SUGARBEET"}, [1] = {[3] = ""}, [2] = {[3] = ""}})
    local reminders = FOReminders.getReminders
    FOReminders.getReminders = function() return {} end
    local view = SPCAL.view("calendar", "year")
    out.rows = #view.rows
    out.sortKey = view.sort.key
    local first
    for _, row in ipairs(view.rows) do if row.sort.month == 0 then first = row end end
    out.first = first.key .. "|" .. first.cells.month.text .. "|" .. first.cells.month.color
    out.firstWant = "m6|" .. FarmOps.periodName(6) .. "  ·  " .. T("ui_yearShort", 2) .. "|accent"
    out.march = SPCAL.row(view, "m1").cells.month
    out.marchWant = FarmOps.periodName(1) .. "  ·  " .. T("ui_yearShort", 3)
    out.july = SPCAL.row(view, "m5").sort.month
    -- the month cards (detail) carry what each month holds
    local function lines(key)
        local d = SPCAL.detail(view, key)
        local list = {}
        for _, line in ipairs(d.lines) do list[#list + 1] = line.label .. "=" .. line.value end
        return table.concat(list, ";"), d
    end
    -- CAL-041: sowings by crop, with fields and hectares
    local f3, f4, f6 = FOFields.byId(3), FOFields.byId(4), FOFields.byId(6)
    local m1 = lines("m1")
    out.marchSow = string.find(m1, T("cal_yearSow") .. "=;" .. "Sugar Beet=" .. FOFields.displayName(f4) .. ", " .. FOFields.displayName(f6)
        .. "  ·  " .. FarmOps.formatArea(f4.areaHa + f6.areaHa, 1), 1, true) ~= nil
    local m6 = lines("m6")
    out.augSow = string.find(m6, "Canola=" .. FOFields.displayName(f3) .. "  ·  " .. FarmOps.formatArea(f3.areaHa, 1), 1, true) ~= nil
    out.sepSow = SPCAL.row(view, "m7").cells.sow.text == "Canola"
    out.octSow = SPCAL.row(view, "m8").cells.sow.text
    -- CAL-042: harvests: field 2 canola growing (next harvest month April), ready fields this month
    local monthsOf = {}
    for p = 1, 12 do
        local d = SPCAL.detail(view, "m" .. p)
        local inHarvest = false
        for _, line in ipairs(d.lines) do
            if line.header then inHarvest = line.label == T("cal_yearHarvest") end
            if inHarvest and not line.header then monthsOf[#monthsOf + 1] = p .. ":" .. line.label end
        end
    end
    out.harvests = table.concat(monthsOf, ",")
    -- CAL-043: planned harvest: field 3 (no crop) canola sown in August, harvested in April
    local m2 = lines("m2")
    out.plannedHarvest = string.find(m2, T("cal_yearPlannedHarvest") .. "=;Canola=" .. FOFields.displayName(f3), 1, true) ~= nil
    out.aprilHarvestCell = SPCAL.row(view, "m2").cells.harvest
    -- CAL-044: contracts in the month their time runs out (weeding: 300 min = this month; sowing: 2970 min = September)
    out.contracts = SPCAL.row(view, "m6").cells.other .. "|" .. SPCAL.row(view, "m7").cells.other
    local cl = {}
    for p = 1, 12 do
        for _, line in ipairs(SPCAL.detail(view, "m" .. p).lines) do
            if line.label == T("cal_kindContract") then cl[#cl + 1] = p .. ":" .. line.value end
        end
    end
    out.contractLines = table.concat(cl, ",")
    -- CAL-045: births: hens (1 month: 180) and pigs (1 month: 30) in September, cows (4) in December, sheep (5) in January
    local births = {}
    for p = 1, 12 do
        local d = SPCAL.detail(view, "m" .. p)
        for _, line in ipairs(d.lines) do
            if string.find(line.label, T("cal_yearBirthsOf", ""), 1, true) == 1 then births[#births + 1] = p .. ":" .. line.value end
        end
    end
    out.births = table.concat(births, ",")
    -- the herds with young on the way: in the month they come (sorted like the cards: by month, then as the herds come)
    local bw = {}
    for _, herd in ipairs(FOAnimals.getHerds()) do
        if herd.monthsToBirth ~= nil and (herd.births or 0) > 0 then
            bw[#bw + 1] = {(6 - 1 + herd.monthsToBirth) % 12 + 1, T("cal_yearBirthsIn", herd.births, herd.barn.name)}
        end
    end
    out.birthsN = #bw
    table.sort(bw, function(x, y) return x[1] < y[1] end)
    local list = {}
    for _, b in ipairs(bw) do list[#list + 1] = b[1] .. ":" .. b[2] end
    out.birthsWant = table.concat(list, ",")
    -- CAL-046: best month to sell
    local sell = {}
    for p = 1, 12 do
        local d = SPCAL.detail(view, "m" .. p)
        local inSell = false
        for _, line in ipairs(d.lines) do
            if line.header then inSell = line.label == T("cal_yearSell") end
            if inSell and not line.header and (line.label == "Wheat" or line.label == "Soybeans" or line.label == "Sugar Beet") then
                sell[#sell + 1] = p .. ":" .. line.label .. "=" .. line.value
            end
        end
    end
    table.sort(sell)
    out.sell = table.concat(sell, ",")
    out.sellWant = {"10:Wheat=" .. T("cal_yearGain", FarmOps.formatPercent(1.12 / 0.85 - 1)) .. "  ·  " .. FarmOps.formatVolumeShort(FOMarket.getStock()[WHEAT.fillType.index]),
        "2:Sugar Beet=" .. T("cal_yearGain", FarmOps.formatPercent(1.03 / 1.0 - 1)) .. "  ·  " .. FarmOps.formatVolumeShort(80000),
        "6:Soybeans=" .. T("cal_yearSellNow") .. "  ·  " .. FarmOps.formatVolumeShort(5000)}
    table.sort(out.sellWant)
    out.sellWant = table.concat(out.sellWant, ",")
    out.dieselNotSold = true
    for p = 1, 12 do
        for _, line in ipairs(SPCAL.detail(view, "m" .. p).lines) do
            if line.label == "Diesel" then out.dieselNotSold = false end
        end
    end
    -- CAL-049: buttons
    local _, d1 = lines("m2")
    local acts = {}
    for _, a in ipairs(d1.actions) do acts[#acts + 1] = a.text end
    out.marchActions = table.concat(acts, "|")
    local _, d7 = lines("m7")
    acts = {}
    for _, a in ipairs(d7.actions) do acts[#acts + 1] = a.text end
    out.sepActions = table.concat(acts, "|")
    out.sepGo = SPCAL.run(d7.actions[#d7.actions], SPCAL.row(view, "m7"))
    view = SPCAL.view("calendar", "year")
    local d1b = SPCAL.detail(view, "m1")
    out.planGo = SPCAL.run(d1b.actions[1], SPCAL.row(view, "m1"))
    view = SPCAL.view("calendar", "year")
    out.lineMax = 0
    for p = 1, 12 do out.lineMax = math.max(out.lineMax, #SPCAL.detail(view, "m" .. p).lines) end
    -- CAL-048: tiles
    out.kpis = SPCAL.kpis(view)
    FOReminders.getReminders = reminders
    SPCAL.unplan()
    FOData.invalidate()
    return out
end)()""")
check(out.rows == 12 and out.sortKey == "month" and out.first == out.firstWant and out.march == out.marchWant and out.july == 11,
      "CAL-040 one row per month for the next 12 months, this month first and highlighted, each with its in-game year",
      f"{out.rows} {out.first} {out.march} {out.july}")
check(out.marchSow, "CAL-041 the crop planned for a month's year shows in its sowing months, grouped by crop with fields and hectares")
check(out.augSow and out.sepSow and out.octSow == "-",
      "CAL-041 a plan for next year does not show in this year's months", f"{out.augSow} {out.sepSow} {out.octSow}")
h = out.harvests.split(",")
check("2:Canola" in h and "6:Wheat" in h and "6:Sugar Beet" in h and "6:Grass" in h and len([x for x in h if x.endswith(":Canola")]) == 1,
      "CAL-042 a growing crop shows once in its next harvest month; a ready (or to top) field shows this month", out.harvests)
check(out.plannedHarvest, "CAL-043 a field without a growing crop shows the harvest of the crop planned next")
check(out.contracts == T("cal_yearContracts", 1) + "|" + T("cal_yearContracts", 1) + "  ·  " + T("cal_yearBirths", 210)
      and out.contractLines == "6:Weeding,7:Sowing",
      "CAL-044 an active contract shows in the month its time runs out", out.contracts)
check(out.births == out.birthsWant and out.birthsN == 4,
      "CAL-045 a herd expecting young shows them in the month they come", out.births)
check(out.sell == out.sellWant and out.dieselNotSold,
      "CAL-046 every good in stock in the month with the highest seasonal price, with the gain, or best now", f"{out.sell} vs {out.sellWant}")
check(out.marchActions == T("module_plan") + "|" + T("module_market") and out.sepActions == T("module_plan") + "|" + T("module_animals")
      and out.sepGo.startswith("animals/breeding/") and out.planGo.startswith("plan/plan") and out.lineMax <= 13,
      "CAL-049 a month's card lists what it holds (13 lines at most) with buttons to Crop plan, Market, Animals",
      f"{out.marchActions} | {out.sepActions} | {out.sepGo} {out.lineMax}")

# year tiles and edge cases (births 1 to 11 months ahead, contracts within 12 months, reminders, withered / harvested)
out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    -- herds: due now (0) and in 12 months are left out
    local herds = FOAnimals.getHerds
    FOAnimals.getHerds = function()
        return {{key = "a", title = "A", monthsToBirth = 0, births = 5, barn = {name = "X"}},
                {key = "b", title = "B", monthsToBirth = 12, births = 5, barn = {name = "X"}},
                {key = "c", title = "C", monthsToBirth = 11, births = 7, barn = {name = "X"}},
                {key = "d", title = "D", monthsToBirth = 2, births = 0, barn = {name = "X"}}}
    end
    -- contracts: one in 12 months is left out
    local active = FOContracts.getActive
    FOContracts.getActive = function()
        return {{key = "x", title = "Far", minutesLeft = 12 * 3 * 1440}, {key = "y", title = "Near", minutesLeft = 11 * 3 * 1440}}
    end
    -- reminders: one open in November, one done in December
    local reminders = FOReminders.getReminders
    FOReminders.getReminders = function()
        return {{gid = 1, key = "r1", period = 9, day = 1, text = "Open", state = "upcoming"},
                {gid = 2, key = "r2", period = 10, day = 1, text = "Done", state = "done"}}
    end
    local view = SPCAL.view("calendar", "year")
    out.other = {}
    for p = 1, 12 do out.other[p] = SPCAL.row(view, "m" .. p).cells.other end
    local cells = {}
    for p = 1, 12 do
        local c = out.other[p]
        cells[#cells + 1] = p .. "=" .. (type(c) == "table" and c.text or c)
    end
    out.cells = table.concat(cells, ";")
    local d = SPCAL.detail(view, "m9")
    local acts = {}
    for _, a in ipairs(d.actions) do acts[#acts + 1] = a.text end
    out.reminderActions = table.concat(acts, "|")
    out.reminderGo = SPCAL.run(SPCAL.actionText(d, T("tab_calendar_schedule")), SPCAL.row(view, "m9"))
    view = SPCAL.view("calendar", "year")
    out.kpis = view.kpis[4].value .. "|" .. view.kpis[5].value
    FOAnimals.getHerds, FOContracts.getActive, FOReminders.getReminders = herds, active, reminders
    -- CAL-048 tiles with the fakes: sowings (plan) and harvests in the 12 months
    SPCAL.plan({[3] = {[2] = "CANOLA"}, [4] = {[3] = "SUGARBEET"}, [6] = {[3] = "SUGARBEET"}, [1] = {[3] = ""}, [2] = {[3] = ""}})
    FOReminders.getReminders = function()
        return {{gid = 1, key = "r1", period = 9, day = 1, text = "Open", state = "upcoming"},
                {gid = 3, key = "r3", period = 2, day = 1, text = "Late", state = "overdue"},
                {gid = 2, key = "r2", period = 10, day = 1, text = "Done", state = "done"}}
    end
    view = SPCAL.view("calendar", "year")
    out.tiles = SPCAL.kpis(view)
    FOReminders.getReminders = reminders
    SPCAL.unplan()
    -- harvested and withered crops don't show
    FOData.invalidate()
    local f2 = FOFields.byId(2)
    local kind = f2.growthKind
    f2.growthKind = "withered"
    view = SPCAL.view("calendar", "year", true)
    local name = FOFields.displayName(f2)
    local function harvestShown()
        local inHarvest, found = false, false
        for p = 1, 12 do
            for _, line in ipairs(SPCAL.detail(view, "m" .. p).lines) do
                if line.header then inHarvest = line.label == T("cal_yearHarvest") end
                if inHarvest and not line.header and string.find(line.value, name, 1, true) == 1 then found = true end
            end
        end
        return found
    end
    out.witheredShown = harvestShown()
    f2.growthKind = "harvested"
    view = SPCAL.view("calendar", "year", true)
    out.harvestedShown = harvestShown()
    f2.growthKind = "growing"
    view = SPCAL.view("calendar", "year", true)
    out.growingShown = harvestShown()
    f2.growthKind = kind
    FOData.invalidate()
    return out
end)()""")
cells = dict(x.split("=", 1) for x in out.cells.split(";"))
check(cells["5"] == T("cal_yearContracts", 1) + "  ·  " + T("cal_yearBirths", 7)
      and all(cells[str(p)] == "-" for p in (1, 2, 3, 4, 6, 7, 8, 10, 11, 12)),
      "CAL-044, CAL-045 contracts within 12 months, births 1 to 11 months ahead", out.cells)
check(cells["9"] == T("cal_yearReminders", 1) and cells["10"] == "-", "CAL-047 reminders that are not done show in their month",
      out.cells)
check(out.reminderActions.endswith(T("tab_calendar_schedule")) and out.reminderGo == "calendar/schedule/r1",
      "CAL-049 a month with reminders has a button to Reminders", f"{out.reminderActions} {out.reminderGo}")
check(out.kpis == "7|1", "CAL-048 the tiles count expected births and reminders in the 12 months", out.kpis)
tiles = out.tiles.split(";")
check(tiles[0] == lua.eval("FarmOps.periodName(6)") + "|" + T("ui_year", 2) and tiles[1] == "8|" + T("cal_kpiSowPlannedSub")
      and tiles[2] == "5|" + T("cal_kpiHarvestAheadSub") and tiles[3] == "280|" + T("cal_kpiBirthsSub")
      and tiles[4] == "2|" + T("cal_kpiRemindersSub"),
      "CAL-048 tiles: this month, fields to sow, fields to harvest, expected births and reminders in the 12 months", out.tiles)
check(not out.witheredShown and not out.harvestedShown and out.growingShown, "CAL-042 harvested and withered crops don't show",
      f"{out.witheredShown} {out.harvestedShown} {out.growingShown}")

# ---------------------------------------------------------------------------------------------------------------------
# Reminders (CAL-050 to CAL-061)
# ---------------------------------------------------------------------------------------------------------------------

# the farm's reminders are set aside for these checks and put back at the end
lua.execute("""
SPCAL.savedReminders = FOShared.store[FOReminders.REMINDER_KIND]
FOShared.store[FOReminders.REMINDER_KIND] = {}
SPCAL.savedState = FOScreen.instance.tabStates["calendar/schedule"]
FOScreen.instance.tabStates["calendar/schedule"] = nil
function SPCAL.rem(key)
    for _, r in ipairs(FOReminders.getReminders()) do if r.text == key then return r end end
end
""")

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local view = SPCAL.view("calendar", "schedule")
    out.firstRow = view.rows[1].key .. "|" .. view.rows[1].cells.text.text
    out.firstSort = view.rows[1].sort.when
    local d = SPCAL.detail(view, "new")
    local lines = {}
    for _, line in ipairs(d.lines) do lines[#lines + 1] = line.label .. "=" .. line.value end
    out.newCard = table.concat(lines, ";")
    out.newCardWant = table.concat({T("cal_remDate") .. "=" .. FarmOps.periodName(6) .. " 2", T("cal_remLink") .. "=" .. T("cal_remNoLink"),
        T("cal_remOpen") .. "=0", T("cal_remRoom") .. "=" .. T("cal_remRoomValue", 0, 60)}, ";")
    out.summarySame = view.summary.title == d.title
    -- CAL-052: Next date (3 days a month: one day on; after the last day the next month)
    local dates = {}
    for i = 1, 3 do
        SPCAL.run(SPCAL.actionText(SPCAL.detail(SPCAL.view("calendar", "schedule"), "new"), T("cal_remNextDate")), view.rows[1])
        dates[#dates + 1] = SPCAL.detail(SPCAL.view("calendar", "schedule"), "new").lines[1].value
    end
    out.dates = table.concat(dates, ",")
    out.datesWant = table.concat({FarmOps.periodName(6) .. " 3", FarmOps.periodName(7) .. " 1", FarmOps.periodName(7) .. " 2"}, ",")
    -- 12 days a month: a quarter = 3 days
    local env = g_currentMission.environment
    local dpp, day = env.daysPerPeriod, env.currentDayInPeriod
    env.daysPerPeriod = 12
    local state = FOScreen.instance.tabStates["calendar/schedule"]
    state.newPeriod, state.newDay = nil, nil
    dates = {}
    for i = 1, 4 do
        SPCAL.run(SPCAL.actionText(SPCAL.detail(SPCAL.view("calendar", "schedule"), "new"), T("cal_remNextDate")), view.rows[1])
        dates[#dates + 1] = state.newPeriod .. "/" .. state.newDay
    end
    out.dates12 = table.concat(dates, ",")
    env.daysPerPeriod = dpp
    state.newPeriod, state.newDay = nil, nil
    -- CAL-053: Extra 2 switches the link
    view = SPCAL.view("calendar", "schedule")
    local links = {view.tabAction.text}
    for i = 1, 12 do
        view = SPCAL.extra2()
        links[#links + 1] = view.tabAction.text
    end
    out.links = table.concat(links, "|")
    local want = {T("cal_remLinkButton", T("cal_remNoLink")), T("cal_remLinkButton", FOFields.displayName(FOFields.byId(2)))}
    for _, id in ipairs({"fields", "work", "plan", "animals", "production", "storage", "machines", "contracts", "economy", "market"}) do
        want[#want + 1] = T("cal_remLinkButton", FarmOps.moduleTitle(FarmOps.getModule(id)))
    end
    want[#want + 1] = T("cal_remLinkButton", T("cal_remNoLink"))
    out.linksWant = table.concat(want, "|")
    -- standing on a field that is not the farm's: no field link
    local x, z = g_localPlayer.rootNode.x, g_localPlayer.rootNode.z
    g_localPlayer.rootNode.x, g_localPlayer.rootNode.z = 450, -300
    view = SPCAL.view("calendar", "schedule")
    view = SPCAL.extra2()
    out.otherFarmLink = view.tabAction.text == T("cal_remLinkButton", FarmOps.moduleTitle(FarmOps.getModule("fields")))
    g_localPlayer.rootNode.x, g_localPlayer.rootNode.z = x, z
    state.link = 1
    return out
end)()""")
check(out.firstRow == "new|" + T("cal_remNewRow") and out.firstSort < -1e8,
      "CAL-051 the first row is New reminder", out.firstRow)
check(out.newCard == out.newCardWant and out.summarySame,
      "CAL-051 its card: the date the next reminder gets (today), its link, open reminders, room of 60", out.newCard)
check(out.dates == out.datesWant and out.dates12 == "6/5,6/8,6/11,7/1",
      "CAL-052 Next date moves on by a quarter of a month's days, into the next month after its last day",
      f"{out.dates} | {out.dates12}")
check(out.links == out.linksWant, "CAL-053 Extra 2 switches the link: none, the own field the player stands on, then the modules",
      out.links)
check(out.otherFarmLink, "CAL-053 a field of another farm is not offered")

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    local state = FOScreen.instance.tabStates["calendar/schedule"]
    local function add(textKey, text, period, day, link)
        state.newPeriod, state.newDay, state.link = period, day, link or 1
        dialogAnswers.text = text
        local view = SPCAL.view("calendar", "schedule")
        local _, toast = SPCAL.run(SPCAL.actionText(SPCAL.detail(view, "new"), T(textKey)), view.rows[1])
        dialogAnswers.text = nil
        return toast
    end
    out.onceToast = add("cal_remAddOnce", "Once today", 6, 2)
    out.addedToast = T("cal_remAdded")
    local r = SPCAL.rem("Once today")
    out.once = r ~= nil and (r.period .. "/" .. r.day .. "/" .. r.year .. "/" .. r.state) or "-"
    add("cal_remAddOnce", "  Once earlier  ", 6, 1)
    r = SPCAL.rem("Once earlier")
    out.earlier = r ~= nil and (r.year .. "/" .. r.state) or "-"
    add("cal_remAddOnce", "Once March", 1, 1)
    r = SPCAL.rem("Once March")
    out.march = r ~= nil and r.year or -1
    add("cal_remAddYearly", "Every year", 7, 2, 2)
    r = SPCAL.rem("Every year")
    out.yearly = r ~= nil and (r.year .. "/" .. tostring(r.fieldId) .. "/" .. tostring(r.module)) or "-"
    out.author = r ~= nil and r.author == FOShared.getOwnName()
    add("cal_remAddOnce", "Linked module", 9, 1, 3)
    r = SPCAL.rem("Linked module")
    out.module = r ~= nil and tostring(r.module) .. "/" .. tostring(r.fieldId) or "-"
    -- CAL-055: no text, a long text, the limit of 60
    local count = #FOReminders.getReminders()
    out.emptyToast = add("cal_remAddOnce", "   ", 6, 2)
    out.emptyAdded = #FOReminders.getReminders() - count
    out.emptyWant = T("cal_remEmpty")
    -- cut by FarmOps itself, also where the game's utf8 functions are missing
    local u1, u2 = utf8Strlen, utf8Substr
    utf8Strlen, utf8Substr = nil, nil
    add("cal_remAddOnce", string.rep("x", 130), 6, 2)
    utf8Strlen, utf8Substr = u1, u2
    local long
    for _, e in ipairs(FOReminders.getReminders()) do if string.sub(e.text, 1, 3) == "xxx" then long = e end end
    out.longLength = long ~= nil and string.len(long.text) or -1
    for i = #FOReminders.getReminders() + 1, FOReminders.MAX_REMINDERS do
        FOReminders.addReminder({text = "Filler " .. i, period = 11, day = 1, year = 3})
    end
    out.full = #FOReminders.getReminders()
    out.fullToast = add("cal_remAddOnce", "One too many", 6, 2)
    out.fullWant = T("ui_notAllowed")
    out.fullAfter = #FOReminders.getReminders()
    out.fullRefused = not FOReminders.addReminder({text = "Direct", period = 6, day = 2, year = 2})
    -- the fillers go again
    for _, e in ipairs(FOReminders.getReminders()) do
        if string.sub(e.text, 1, 7) == "Filler " then FOReminders.removeReminder(e.gid) end
    end
    out.afterFill = #FOReminders.getReminders()
    -- CAL-050: the farm's reminders; another farm doesn't see them; a client sends them to the server
    out.farm2 = #FOReminders.getReminders(2)
    g_currentMission.missionDynamicInfo.isMultiplayer = true
    local isServer = g_currentMission.getIsServer
    g_currentMission.getIsServer = function() return false end
    local sent = #sentToServer
    local before = #FOReminders.getReminders()
    out.clientToast = add("cal_remAddOnce", "From a client", 6, 2)
    -- (other modules may send their own changes meanwhile, e.g. a goal reached: look for the reminder)
    local ev
    for i = sent + 1, #sentToServer do
        local e = sentToServer[i]
        if e.record ~= nil and e.record.kind == FOReminders.REMINDER_KIND then ev = e end
    end
    out.clientSent = ev ~= nil and ev.record.farmId == 1 and ev.record.d_text ~= nil
    out.clientLocal = #FOReminders.getReminders() - before
    out.sentWant = T("ui_sent")
    for i = #sentToServer, sent + 1, -1 do table.remove(sentToServer, i) end
    g_currentMission.getIsServer = isServer
    g_currentMission.missionDynamicInfo.isMultiplayer = false
    out.kind = FOShared.kinds[FOReminders.REMINDER_KIND] ~= nil and FOShared.kinds[FOReminders.REMINDER_KIND].max or -1
    return out
end)()""")
check(out.onceToast == out.addedToast and out.once == "6/2/2/due",
      "CAL-054 Add once adds a reminder for the next time the date comes (this year)", f"{out.once} {out.onceToast!r}")
check(out.earlier == "3/upcoming" and out.march == 3, "CAL-054 a day that has passed: next year", f"{out.earlier} {out.march}")
check(out.yearly == "0/2/nil" and out.author, "CAL-054 Add every year adds one that comes back every year (with its link)",
      out.yearly)
check(out.module == "fields/nil", "CAL-053 a reminder linked to a module", out.module)
check(out.emptyToast == out.emptyWant and out.emptyAdded == 0, "CAL-055 a reminder without text is refused with a warning",
      f"{out.emptyToast!r} {out.emptyAdded}")
check(out.longLength == 120, "CAL-055 a longer text is cut at 120 characters", str(out.longLength))
check(out.full == 60 and out.fullToast == out.fullWant and out.fullAfter == 60 and out.fullRefused,
      "CAL-055 a farm has at most 60 reminders", f"{out.full} {out.fullToast!r} {out.fullAfter}")
check(out.farm2 == 0 and out.kind == 60, "CAL-050 reminders belong to the farm", f"{out.farm2} {out.kind}")
check(out.clientSent and out.clientLocal == 0 and out.clientToast == out.sentWant,
      "CAL-050 a client's reminder goes to the server, which shares it with the farm",
      f"{out.clientSent} {out.clientLocal} {out.clientToast!r} {out.afterFill}")

# CAL-056 / CAL-057: states and the list (now: year 2, August 2 of 3 days)
out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    FOShared.store[FOReminders.REMINDER_KIND] = {}
    local function add(text, period, day, year, doneYear, extra)
        local data = {text = text, period = period, day = day, year = year, doneYear = doneYear or 0}
        for k, v in pairs(extra or {}) do data[k] = v end
        FOReminders.addReminder(data)
    end
    add("Tomorrow", 6, 3, 2)
    add("Today", 6, 2, 2)
    add("Yesterday", 6, 1, 2)
    add("Last month", 5, 1, 2)
    add("Done once", 5, 1, 2, 2)
    add("Next year", 4, 1, 3)
    add("Yearly early", 6, 1, 0)
    add("Yearly past", 5, 2, 0)
    add("Yearly later", 7, 2, 0)
    add("Yearly done", 6, 1, 0, 2)
    add("Yearly done last year", 6, 1, 0, 1)
    local states = {}
    for _, r in ipairs(FOReminders.getReminders()) do states[#states + 1] = r.text .. "=" .. r.state .. ":" .. r.daysUntil end
    out.states = table.concat(states, ",")
    -- the list
    local view = SPCAL.view("calendar", "schedule")
    local cells = {}
    for _, name in ipairs({"Tomorrow", "Today", "Yesterday", "Yearly done"}) do
        local r = SPCAL.rem(name)
        local row = SPCAL.row(view, r.key)
        cells[#cells + 1] = row.cells.date .. "|" .. row.cells.text .. "|" .. (type(row.cells.link) == "table" and row.cells.link.text or row.cells.link)
            .. "|" .. row.cells.when.text .. "|" .. row.cells.state.text
    end
    out.cells = table.concat(cells, ";")
    out.cellsWant = table.concat({
        FarmOps.periodName(6) .. " 3  ·  " .. T("ui_yearShort", 2) .. "|Tomorrow|-|" .. T("cal_remInDays", 1) .. "|" .. T("cal_remState_upcoming"),
        FarmOps.periodName(6) .. " 2  ·  " .. T("ui_yearShort", 2) .. "|Today|-|" .. T("cal_remToday") .. "|" .. T("cal_remState_due"),
        FarmOps.periodName(6) .. " 1  ·  " .. T("ui_yearShort", 2) .. "|Yesterday|-|" .. T("cal_remLate", 1) .. "|" .. T("cal_remState_overdue"),
        T("cal_remEveryYear", FarmOps.periodName(6) .. " 1") .. "|Yearly done|-|" .. T("cal_remDoneText") .. "|" .. T("cal_remState_done")}, ";")
    out.sortKey = view.sort.key
    -- the list's order by its sort values
    local rows = {}
    for _, row in ipairs(view.rows) do if row.key ~= "new" then rows[#rows + 1] = row end end
    table.sort(rows, function(a, b) return a.sort.when < b.sort.when end)
    local order = {}
    for _, row in ipairs(rows) do order[#order + 1] = row.cells.text end
    out.order = table.concat(order, ",")
    -- CAL-061: tiles
    out.kpis = SPCAL.kpis(view)
    return out
end)()""")
states = dict(x.split("=") for x in out.states.split(","))
check(states["Tomorrow"] == "upcoming:1" and states["Today"] == "due:0" and states["Yesterday"] == "overdue:-1"
      and states["Last month"] == "overdue:-4" and states["Done once"].startswith("done") and states["Next year"].startswith("upcoming"),
      "CAL-056 a reminder is Upcoming before its day, Due on its day, Overdue after it until done, Done once marked", out.states)
check(states["Yearly early"] == "overdue:-1" and states["Yearly past"] == "upcoming:33" and states["Yearly later"] == "upcoming:3",
      "CAL-056 a yearly one is due or overdue until the end of its month, then waits for next year", out.states)
check(states["Yearly done"] == "done:35" and states["Yearly done last year"] == "overdue:-1",
      "CAL-056 a yearly one is done for one year at a time", out.states)
check(out.cells == out.cellsWant, "CAL-057 the list shows date, text, link, when (in N days, today, N days late) and state",
      f"{out.cells} vs {out.cellsWant}")
order = out.order.split(",")
check(out.sortKey == "when" and order[0] == "Last month"
      and sorted(order[1:4]) == ["Yearly done last year", "Yearly early", "Yesterday"]
      and order[4:] == ["Today", "Tomorrow", "Yearly later", "Next year", "Yearly past", "Done once", "Yearly done"],
      "CAL-057 overdue first, then due, upcoming and done, nearest first", out.order)
check(out.kpis == ";".join(["9|" + T("cal_kpiRemOpenSub"), "5|" + T("cal_kpiRemDueSub"), "2|" + T("cal_kpiRemDoneSub"),
                            "0|" + T("cal_kpiRemLinkedSub")]),
      "CAL-061 tiles: open, due, done and linked reminders", out.kpis)

# CAL-058 to CAL-061: cards, buttons, alerts
out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    FOShared.store[FOReminders.REMINDER_KIND] = {}
    FOReminders.addReminder({text = "Plain", period = 6, day = 2, year = 2})
    FOReminders.addReminder({text = "On field", period = 6, day = 1, year = 2, fieldId = 3})
    FOReminders.addReminder({text = "On module", period = 7, day = 1, year = 0, module = "storage"})
    FOReminders.addReminder({text = "February", period = 12, day = 1, year = 2, doneYear = 2})
    local view = SPCAL.view("calendar", "schedule")
    local function card(name)
        local r = SPCAL.rem(name)
        view = SPCAL.view("calendar", "schedule")
        return SPCAL.detail(view, r.key), SPCAL.row(view, r.key), r
    end
    local d, row, r = card("Plain")
    local acts = {}
    for _, a in ipairs(d.actions) do acts[#acts + 1] = a.text end
    out.plainActions = table.concat(acts, "|")
    out.plainWant = table.concat({T("cal_remDone"), T("cal_remLater"), T("cal_remDelete")}, "|")
    -- Done, then Undo
    SPCAL.run(d.actions[1], row)
    out.doneState = SPCAL.rem("Plain").state .. "/" .. SPCAL.rem("Plain").doneYear
    d, row = card("Plain")
    out.undoText = d.actions[1].text == T("cal_remUndo")
    SPCAL.run(d.actions[1], row)
    out.undoState = SPCAL.rem("Plain").state
    -- CAL-059: a month later (opens again)
    d, row = card("February")
    out.febActions = d.actions[1].text == T("cal_remUndo") and d.actions[2].text == T("cal_remLater")
    SPCAL.run(d.actions[2], row)
    local f = SPCAL.rem("February")
    out.moved = f.period .. "/" .. f.year .. "/" .. f.doneYear .. "/" .. f.state
    d, row = card("Plain")
    SPCAL.run(d.actions[2], row)
    out.movedPlain = SPCAL.rem("Plain").period .. "/" .. SPCAL.rem("Plain").state
    -- linked: Open <link>
    d, row, r = card("On field")
    local fieldName = FOFields.displayName(FOFields.byId(3))
    out.fieldAction = d.actions[2].text == T("cal_remOpenLink", fieldName) and #d.actions == 3
    out.fieldGo = SPCAL.run(d.actions[2], row)
    d, row = card("On module")
    out.moduleAction = d.actions[2].text == T("cal_remOpenLink", FarmOps.moduleTitle(FarmOps.getModule("storage")))
    out.moduleGo = SPCAL.run(d.actions[2], row)
    -- CAL-060: alerts of due and overdue reminders
    FOData.invalidate()
    local alerts = {}
    for _, a in ipairs(FOData.getAlerts()) do
        if a.category == "reminders" then alerts[#alerts + 1] = a.title .. ">" .. a.module .. "/" .. a.tab .. "/" .. a.rowKey end
    end
    table.sort(alerts)
    out.alerts = table.concat(alerts, ",")
    out.alertsWant = "Overdue: On field>calendar/schedule/" .. SPCAL.rem("On field").key
    -- Delete asks first; No keeps it
    d, row = card("On field")
    dialogAnswers.yes = false
    local logCount = #logs
    SPCAL.run(d.actions[3], row)
    dialogAnswers.yes = nil
    out.asked = logs[logCount + 1] == "YesNoDialog: " .. T("cal_remDeleteConfirm", "On field")
    out.kept = SPCAL.rem("On field") ~= nil
    d, row = card("On field")
    SPCAL.run(d.actions[3], row)
    out.deleted = SPCAL.rem("On field") == nil
    -- the alert opens Reminders at that reminder (the window follows the alert's module / tab / row)
    out.titles = {T("cal_remAlertDue", "x"), T("cal_remAlertLate", "x")}
    return out
end)()""")
check(out.plainActions == out.plainWant, "CAL-058 a reminder's card offers Done, A month later (not linked) and Delete",
      out.plainActions)
check(out.doneState == "done/2" and out.undoText and out.undoState == "due", "CAL-058 Done marks it, Undo opens it again",
      f"{out.doneState} {out.undoState}")
check(out.fieldAction and out.fieldGo == "fields/list/3" and out.moduleAction and out.moduleGo.startswith("storage/"),
      "CAL-058 a linked reminder offers Open <link>: a field opens Fields > All fields at it, a module the module",
      f"{out.fieldGo} {out.moduleGo}")
check(out.asked and out.kept and out.deleted, "CAL-058 Delete asks first", f"{out.asked} {out.kept} {out.deleted}")
check(out.febActions and out.moved == "1/3/0/upcoming" and out.movedPlain == "7/upcoming",
      "CAL-059 A month later moves a reminder one month on and opens it again", f"{out.moved} {out.movedPlain}")
check(out.alerts == out.alertsWant, "CAL-060 a due or overdue reminder is an alert that opens Reminders at it", out.alerts)

out = lua.eval("""(function()
    -- a due one is an alert too (Today), an upcoming one is not
    FOShared.store[FOReminders.REMINDER_KIND] = {}
    FOReminders.addReminder({text = "Due today", period = 6, day = 2, year = 2, author = "Player One"})
    FOReminders.addReminder({text = "Later", period = 6, day = 3, year = 2})
    FOData.invalidate()
    local list = {}
    for _, a in ipairs(FOData.getAlerts()) do
        if a.category == "reminders" then list[#list + 1] = a.title .. "|" .. a.severity .. "|" .. a.text end
    end
    return table.concat(list, ",")
end)()""")
check(out == T("cal_remAlertDue", "Due today") + "|2|" + T("cal_remAlertText", lua.eval("FarmOps.periodName(6)") + " 2  ·  " + T("ui_yearShort", 2), "Player One"),
      "CAL-060 a due reminder is a warning; an upcoming one is not", out)

lua.execute("""
FOShared.store[FOReminders.REMINDER_KIND] = SPCAL.savedReminders
FOScreen.instance.tabStates["calendar/schedule"] = SPCAL.savedState
FOData.invalidate()
""")

# ---------------------------------------------------------------------------------------------------------------------
# Weather (CAL-070 to CAL-078): a forecast made here (the fake game has none)
# ---------------------------------------------------------------------------------------------------------------------

lua.execute("""
SPCAL.realWeather = g_currentMission.environment.weather
-- spec = {now = {type, temp, lo, hi, wind, rain}, hours = {[h] = {type, temp, wind}}, days = {[d] = {type, lo, hi, wind}}}
function SPCAL.weather(spec)
    local now = spec.now or {}
    local w = {forecast = {}}
    function w:getCurrentWeatherType() return now.type end
    function w:getCurrentTemperature() return now.temp end
    function w:getCurrentMinMaxTemperatures() return now.lo, now.hi end
    function w:getRainFallScale() return now.rain or 0 end
    w.windUpdater = {currentVelocity = now.wind, addWindChangedListener = function() end}
    function w.forecast:getHourlyForecast(h)
        local e = (spec.hours or {})[h] or spec.defaultHour or {type = "SUN", temp = 15, wind = 2}
        return {weatherType = e.type, temperature = e.temp, windSpeed = e.wind}
    end
    function w.forecast:getDailyForecast(d)
        local e = (spec.days or {})[d] or spec.defaultDay or {type = "SUN", lo = 8, hi = 20, wind = 2}
        return {weatherType = e.type, lowTemp = e.lo, highTemp = e.hi, windSpeed = e.wind}
    end
    function w.forecast:getCurrentWeather() return {} end
    g_currentMission.environment.weather = w
    FOCalendarWind.updater = nil
    FOCalendarWind.velocity = nil
    FOData.invalidate()
end
function SPCAL.unweather()
    g_currentMission.environment.weather = SPCAL.realWeather
    FOCalendarWind.updater = nil
    FOCalendarWind.velocity = nil
    FOData.invalidate()
end
""")

out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    SPCAL.weather({now = {type = "SUN", temp = 18, lo = 10, hi = 22, wind = 3},
        hours = {[3] = {type = "CLOUDY", temp = 16, wind = 5}, [6] = {type = "CLOUDY", temp = 14, wind = 5.5},
                 [9] = {type = "RAIN", temp = 12, wind = 4}, [12] = {type = "SNOW", temp = -2, wind = 2},
                 [18] = {type = "CLOUDY", temp = -1, wind = 1}},
        days = {[1] = {type = "SUN", lo = 5, hi = 21, wind = 4}, [2] = {type = "RAIN", lo = 9, hi = 14, wind = 3},
                [3] = {type = "HAIL", lo = 2, hi = 9, wind = 6}, [4] = {type = "CLOUDY", lo = -6, hi = -1, wind = 2},
                [5] = {type = "FOG", lo = 3, hi = 10, wind = 7}, [6] = {type = "SUN", lo = 6, hi = 18, wind = 1}}})
    local view = SPCAL.view("calendar", "weather")
    local keys, labels = {}, {}
    for _, row in ipairs(view.rows) do
        keys[#keys + 1] = row.key
        labels[#labels + 1] = type(row.cells.when) == "table" and row.cells.when.text or row.cells.when
    end
    out.keylist = table.concat(keys, ",")
    out.labels = table.concat(labels, ",")
    local now = FarmOps.now()
    out.labelsWant = table.concat({T("cal_wNow"), string.format("%02d:00", (now.hour + 3) % 24), string.format("%02d:00", (now.hour + 6) % 24),
        string.format("%02d:00", (now.hour + 9) % 24), string.format("%02d:00", (now.hour + 12) % 24), string.format("%02d:00", (now.hour + 18) % 24),
        T("cal_wTomorrow"), T("cal_wInDays", 2), T("cal_wInDays", 3), T("cal_wInDays", 4), T("cal_wInDays", 5), T("cal_wInDays", 6)}, ",")
    local function cells(key)
        local c = SPCAL.row(view, key).cells
        local suits = type(c.suits) == "table" and c.suits.text or c.suits
        local wind = type(c.wind) == "table" and c.wind.text or c.wind
        return c.weather.text .. "|" .. c.temp .. "|" .. wind .. "|" .. c.window.text .. "|" .. suits
    end
    out.h0 = cells("h0")
    out.h0Want = T("cal_w_sun") .. "|" .. FarmOps.formatTemperature(18) .. "|" .. T("cal_windValue", FarmOps.formatNumber(3, 1)) .. "|"
        .. T("cal_winAll") .. "|" .. T("cal_jobSpray") .. ", " .. T("cal_jobHarvest") .. ", " .. T("cal_jobField")
    out.d1 = cells("d1")
    out.d1Want = T("cal_w_sun") .. "|" .. FarmOps.formatTemperature(5) .. " / " .. FarmOps.formatTemperature(21) .. "|"
        .. T("cal_windValue", FarmOps.formatNumber(4, 1)) .. "|" .. T("cal_winAll") .. "|" .. T("cal_jobSpray") .. ", " .. T("cal_jobHarvest") .. ", " .. T("cal_jobField")
    local win = {}
    for _, key in ipairs({"h3", "h6", "h9", "h12", "h18", "d2", "d3", "d4", "d5", "d6"}) do
        win[#win + 1] = key .. "=" .. SPCAL.row(view, key).cells.window.text
    end
    out.windows = table.concat(win, ",")
    out.windowsWant = table.concat({"h3=" .. T("cal_winAll"), "h6=" .. T("cal_winNoSpray"), "h9=" .. T("cal_winFieldOnly"),
        "h12=" .. T("cal_winWait"), "h18=" .. T("cal_winHarvestOnly"), "d2=" .. T("cal_winFieldOnly"), "d3=" .. T("cal_winWait"),
        "d4=" .. T("cal_winHarvestOnly"), "d5=" .. T("cal_winNoSpray"), "d6=" .. T("cal_winAll")}, ",")
    -- the badges' colors: Harvest only like Field work only, Wait in the bad color
    local function color(key) return SPCAL.row(view, key).cells.window.color end
    out.colors = table.concat({color("h3"), color("h6"), color("h9"), color("d4"), color("h12")}, ",")
    -- a dry day with frost suits harvesting only
    local frost = SPCAL.row(view, "d4").cells.suits
    out.frostSuits = type(frost) == "table" and frost.text or frost
    -- CAL-072: the setting "Most wind for spraying"
    local setting = FarmOps.settings.calSprayWind
    FarmOps.settings.calSprayWind = 6
    view = SPCAL.view("calendar", "weather")
    out.wind6 = SPCAL.row(view, "h6").cells.window.text == T("cal_winAll") and SPCAL.row(view, "d3").cells.window.text == T("cal_winWait")
    FarmOps.settings.calSprayWind = 3
    view = SPCAL.view("calendar", "weather")
    out.wind3 = SPCAL.row(view, "h3").cells.window.text == T("cal_winNoSpray") and SPCAL.row(view, "h0").cells.window.text == T("cal_winAll")
    FarmOps.settings.calSprayWind = setting
    local def = FOSettings.byKey.calSprayWind
    out.windDef = table.concat(def.choices, ",") .. "|" .. def.default
    -- CAL-076: tiles: now, next rain (in 9 h), spray days, harvest days, ready fields
    view = SPCAL.view("calendar", "weather")
    out.kpis = SPCAL.kpis(view)
    local ready = 0
    for _, info in ipairs(FOFields.getOwn()) do if info.growthKind == "ready" then ready = ready + 1 end end
    out.kpisWant = table.concat({T("cal_w_sun") .. "|" .. FarmOps.formatTemperature(18), T("cal_wInHours", 9) .. "|" .. T("cal_kpiNextRainSub"),
        T("cal_kpiOfDays", 2, 6) .. "|" .. T("cal_kpiSprayDaysSub"), T("cal_kpiOfDays", 4, 6) .. "|" .. T("cal_kpiHarvestDaysSub"),
        tostring(ready) .. "|" .. T("cal_kpiReadySub")}, ";")
    out.ready = ready
    -- CAL-078: the card's button opens Field work
    local d = SPCAL.detail(view, "h9")
    out.cardLines = d.lines[4].value .. "," .. d.lines[5].value .. "," .. d.lines[6].value
    out.cardWant = T("ui_no") .. "," .. T("ui_no") .. "," .. T("ui_yes")
    out.go = SPCAL.run(d.actions[1], SPCAL.row(view, "h9"))
    SPCAL.unweather()
    return out
end)()""")
check(out.keylist == "h0,h3,h6,h9,h12,h18,d1,d2,d3,d4,d5,d6" and out.labels == out.labelsWant,
      "CAL-070 rows: now, in 3, 6, 9, 12 and 18 hours, tomorrow and 2 to 6 days ahead", f"{out.keylist} | {out.labels}")
check(out.h0 == out.h0Want and out.d1 == out.d1Want,
      "CAL-071 a row shows the weather, temperature (low / high for days), wind in m/s, the window badge and the work that suits",
      f"{out.h0} | {out.d1}")
check(out.windows == out.windowsWant, "CAL-072, CAL-073, CAL-080 spraying: dry, no frost, wind up to the setting; harvest: dry; "
      "field work: no snow, hail, storm or frost; the badge says which, Harvest only on a dry day with frost",
      f"{out.windows} vs {out.windowsWant}")
check(out.colors == "good,info,warn,warn,bad", "CAL-080 Harvest only in the warning color like Field work only, Wait in the bad color",
      out.colors)
check(out.frostSuits == T("cal_jobHarvest"), "CAL-073 a dry day with frost suits harvesting, not field work", out.frostSuits)
check(out.wind6 and out.wind3 and out.windDef == "3,4,5,6,8|5",
      "CAL-072 the setting Most wind for spraying (3, 4, 5, 6 or 8 m/s, default 5)", f"{out.wind6} {out.wind3} {out.windDef}")
check(out.kpis == out.kpisWant and out.ready > 0,
      "CAL-076 tiles: weather now, next rain within 24 hours, spraying and harvest days of 6, fields ready to harvest",
      f"{out.kpis} vs {out.kpisWant}")
check(out.cardLines == out.cardWant and out.go.startswith("work/list"), "CAL-078 a forecast card's button opens Field work",
      f"{out.cardLines} {out.go}")

# CAL-080 unknown, CAL-075 rain falling now, CAL-077 the rain alert
out = lua.eval("""(function()
    local out = {}
    local T = FarmOps.text
    -- unknown: the game tells nothing
    SPCAL.weather({now = {}, defaultHour = {}, defaultDay = {}})
    local view = SPCAL.view("calendar", "weather")
    out.unknown = SPCAL.row(view, "h3").cells.window.text == T("cal_w_unknown") and SPCAL.row(view, "d2").cells.weather.text == T("cal_w_unknown")
    -- rain falling now counts as rain
    SPCAL.weather({now = {type = "SUN", temp = 15, wind = 2, rain = 0.3}})
    view = SPCAL.view("calendar", "weather")
    out.rainNow = SPCAL.row(view, "h0").cells.weather.text == T("cal_w_rain") and view.kpis[2].value == T("cal_wWetNow")
    SPCAL.weather({now = {type = "SUN", temp = 15, wind = 2, rain = 0.01}})
    view = SPCAL.view("calendar", "weather")
    out.drizzle = SPCAL.row(view, "h0").cells.weather.text == T("cal_w_sun") and view.kpis[2].value == T("cal_wDryLong")
    SPCAL.weather({now = {type = "SNOW", temp = -3, wind = 2, rain = 0.5}})
    view = SPCAL.view("calendar", "weather")
    out.snowStays = SPCAL.row(view, "h0").cells.weather.text == T("cal_w_snow")
    -- the alert: rain in 1 to 6 hours while own fields are ready
    local function rainAlert()
        -- only the weather and alert caches: the own fields stay as changed here
        FOData.invalidate("alerts")
        FOData.invalidate("calendar.wetIn")
        FOData.invalidate("calendar.forecast")
        for _, a in ipairs(FOData.getAlerts()) do if a.key == "weather_rainHarvest" then return a end end
    end
    local hours = {}
    for h = 0, 24 do hours[h] = {type = "SUN", temp = 15, wind = 2} end
    hours[4] = {type = "RAIN", temp = 12, wind = 3}
    SPCAL.weather({now = {type = "SUN", temp = 15, wind = 2}, hours = hours})
    FOFields.getOwn()
    local a = rainAlert()
    local ready = {}
    for _, info in ipairs(FOFields.getOwn()) do if info.growthKind == "ready" then ready[#ready + 1] = FOFields.displayName(info) end end
    out.alert = a ~= nil and a.severity == FOData.SEVERITY_WARN and a.module == "calendar" and a.tab == "weather"
        and a.title == T("cal_alertRain", 4, #ready) and a.text == T("cal_alertRainText", table.concat(ready, ", "))
    -- every own field ready (more than four): four named
    local kinds = {}
    local own = FOFields.getOwn()
    for i, info in ipairs(own) do kinds[i] = info.growthKind info.growthKind = "ready" end
    a = rainAlert()
    local names = {}
    for i = 1, 4 do names[i] = FOFields.displayName(own[i]) end
    out.four = #own > 4 and a ~= nil and a.text == T("cal_alertRainText", table.concat(names, ", ")) and a.title == T("cal_alertRain", 4, #own)
    -- no field ready: none
    for _, info in ipairs(own) do info.growthKind = "growing" end
    out.noReady = rainAlert() == nil
    for i, info in ipairs(own) do info.growthKind = kinds[i] end
    -- rain only in 7 hours: none; in 1 hour: an alert
    hours[4] = {type = "SUN", temp = 15, wind = 2}
    hours[7] = {type = "RAIN", temp = 12, wind = 3}
    SPCAL.weather({now = {type = "SUN", temp = 15, wind = 2}, hours = hours})
    out.sevenHours = rainAlert() == nil
    hours[7] = {type = "SUN", temp = 15, wind = 2}
    hours[1] = {type = "THUNDER", temp = 12, wind = 3}
    SPCAL.weather({now = {type = "SUN", temp = 15, wind = 2}, hours = hours})
    out.oneHour = rainAlert() ~= nil
    -- already wet: none
    SPCAL.weather({now = {type = "RAIN", temp = 15, wind = 2}, hours = hours})
    out.wetNow = rainAlert() == nil
    -- the setting off: none
    SPCAL.weather({now = {type = "SUN", temp = 15, wind = 2}, hours = hours})
    local setting = FarmOps.settings.calRainAlert
    FarmOps.settings.calRainAlert = false
    out.off = rainAlert() == nil
    FarmOps.settings.calRainAlert = setting
    out.default = FOSettings.byKey.calRainAlert.default == true
    SPCAL.unweather()
    return out
end)()""")
check(out.unknown, "CAL-080 the badge says unknown when the weather is unknown")
check(out.rainNow and out.drizzle and out.snowStays, "CAL-075 rain falling now counts as rain whatever weather type the game reports",
      f"{out.rainNow} {out.drizzle} {out.snowStays}")
check(out.alert and out.four, "CAL-077 rain within 1 to 6 hours while own fields are ready is a warning naming up to four fields",
      f"{out.alert} {out.four}")
check(out.noReady and out.sevenHours and out.oneHour and out.wetNow,
      "CAL-077 no warning without ready fields, for rain later than 6 hours or while it is already wet",
      f"{out.noReady} {out.sevenHours} {out.oneHour} {out.wetNow}")
check(out.off and out.default, "CAL-077 no warning with the setting Warn of rain at harvest off (default on)")

# field 3 back as the checks before found it
lua.execute("""
for k in pairs(fieldDefs[3]) do fieldDefs[3][k] = nil end
for k, v in pairs(SPCAL.field3) do fieldDefs[3][k] = v end
FOData.invalidate()
""")
