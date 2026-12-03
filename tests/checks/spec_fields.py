# Fields module (docs/specs/fields.md, FLD-010 to FLD-102): field state, the field card, the five tabs (All fields,
# Soil, History, Farmlands, Analysis), the shared "not farmed" mark and the field alerts, read from the fake savegame
# (tests/fakegame.lua, tests/fake/fields.lua, areas.lua, map.lua). Runs inside tests/test_offline.py with its globals
# (lua, check, ...). Every change to the fakes is undone before the next check; expectations come from the data, so the
# checks don't depend on what other check files did before.


def _spec_fields():
    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    T = lambda key, *a: lua.eval("FarmOps.text")(key, *a)
    FARM2 = lua.eval("farms[2].name")  # the other farm of the fake savegame

    lua.execute(r"""
        SPF = {}
        function SPF.view(tabId, rowKey)
            FOData.invalidate()
            FOScreen.open("fields", tabId, rowKey)
            return FOScreen.instance.view
        end
        function SPF.row(view, key)
            for _, row in ipairs(view.rows or {}) do
                if row.key == key then return row end
            end
        end
        function SPF.keys(view)
            local out = {}
            for _, row in ipairs(view.rows or {}) do out[#out + 1] = tostring(row.key) end
            return table.concat(out, " ")
        end
        function SPF.kpi(view, i)
            local k = view.kpis[i]
            return k ~= nil and (tostring(k.label) .. "=" .. tostring(k.value) .. "|" .. tostring(k.sub)) or "-"
        end
        -- runs a card action with the window's context; returns where the window went
        function SPF.run(action, row)
            local s = FOScreen.instance
            local ok, again = action.run(row, s.ctx)
            local state = s:getTabState(s.module, s.tab)
            return s.module.id .. "/" .. s.tab.id .. "/" .. tostring(state.selectedKey), again
        end
        function SPF.labels(lines)
            local out = {}
            for _, l in ipairs(lines or {}) do out[#out + 1] = tostring(l.label) end
            return table.concat(out, "|")
        end
        function SPF.copy(t)
            local c = {}
            for k, v in pairs(t) do c[k] = v end
            return c
        end
        function SPF.ownKeys(includeNotFarmed, filter)
            local out = {}
            for _, info in ipairs(FOFields.getOwn(includeNotFarmed)) do
                if filter == nil or filter(info) then out[#out + 1] = tostring(info.id) end
            end
            return table.concat(out, " ")
        end
        SPF.toasts = {}
        function SPF.captureToasts()
            SPF.toasts = {}
            local s = FOScreen.instance
            SPF.toastFn = s.toast
            s.toast = function(self, text, color) SPF.toasts[#SPF.toasts + 1] = tostring(text) SPF.toastFn(self, text, color) end
        end
        function SPF.releaseToasts()
            FOScreen.instance.toast = SPF.toastFn
        end
    """)

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-010 every field of the map is known; own = the farm owns its farmland
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        FOData.invalidate()
        local out = {missing = {}, wrong = {}}
        for _, field in ipairs(g_fieldManager:getFields()) do
            local id = field:getId()
            local info = FOFields.byId(id)
            if info == nil then
                out.missing[#out.missing + 1] = tostring(id)
            else
                local owner = g_farmlandManager:getFarmlandOwner(field.farmland.id)
                -- a merged member resolves to its lead (FOFieldAreas: name "4+5", summed area); the lead keeps its
                -- own farmland
                if FOFieldAreas.resolveId(id) == id then
                    local plain = not info.merged
                    if (plain and (info.name ~= field:getName() or info.number ~= tonumber(field:getName())
                            or math.abs((info.areaGrossHa or info.areaHa) - field:getAreaHa()) > 1e-6))
                        or info.farmlandId ~= field.farmland.id or info.ownerFarmId ~= owner or info.isOwn ~= (owner == 1) then
                        out.wrong[#out.wrong + 1] = tostring(id)
                    end
                end
            end
        end
        out.missing = table.concat(out.missing, ",")
        out.wrong = table.concat(out.wrong, ",")
        -- field 8 is for sale; the farm buys its farmland: it becomes an own field
        local before = farmlandOwners[8]
        out.ownBefore = FOFields.byId(8).isOwn
        farmlandOwners[8] = 1
        FOData.invalidate()
        out.ownAfter = FOFields.byId(8).isOwn
        farmlandOwners[8] = 2
        FOData.invalidate()
        out.otherFarm = FOFields.byId(8).isOwn
        farmlandOwners[8] = before
        FOData.invalidate()
        local f2 = FOFields.byId(2)
        out.f2 = string.format("%s|%s|%.1f|%s", f2.name, tostring(f2.number), f2.areaHa, tostring(f2.farmlandId))
        return out
    """)
    check(out.missing == "" and out.wrong == "", "FLD-010 every field of the map is known with name, number, area, farmland "
          "and owner; own = the farm owns its farmland", f"missing {out.missing} wrong {out.wrong}")
    check(out.f2 == "2|2|3.1|2", "FLD-010 field 2 reads its name, number, area and farmland", out.f2)
    check(out.ownBefore is False and out.ownAfter is True and out.otherFarm is False,
          "FLD-010 a field is own exactly when the player's farm owns its farmland",
          f"{out.ownBefore} {out.ownAfter} {out.otherFarm}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-011 / FLD-013 the state at the label point, the savegame's switches
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local out = {}
        local def = fieldDefs[8]
        local saved = SPF.copy(def)
        local x, z = 600, -100
        local function read(changes)
            for k, v in pairs(saved) do def[k] = v end
            for k, v in pairs(changes) do def[k] = v end
            local i = FOFields.readGround(x, z, {})
            return i
        end
        local i = read({fruit = 0, growth = 0, ground = FieldGroundType.PLOWED})
        out.plowed = i.growthKind .. "|" .. i.growthText
        out.cultivated = read({fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED}).growthText
        out.stubble = read({fruit = 0, growth = 0, ground = FieldGroundType.STUBBLE_TILLAGE}).growthText
        out.seedbed = read({fruit = 0, growth = 0, ground = FieldGroundType.SEEDBED}).growthText
        out.rolled = read({fruit = 0, growth = 0, ground = FieldGroundType.ROLLED_SEEDBED}).growthText
        out.none = read({fruit = 0, growth = 0, ground = FieldGroundType.NONE}).growthText
        i = read({fruit = WHEAT.index, growth = 3, ground = FieldGroundType.SOWN})
        out.growing = i.growthKind .. "|" .. i.growthText .. "|" .. string.format("%.3f", i.growthFraction) .. "|" .. i.crop.name
        i = read({fruit = WHEAT.index, growth = 7})
        out.ready = i.growthKind .. "|" .. i.growthText
        i = read({fruit = SUGARBEET.index, growth = 7})
        out.prepare = i.growthKind .. "|" .. i.growthText
        i = read({fruit = WHEAT.index, growth = 9})
        out.harvested = i.growthKind .. "|" .. i.growthText
        i = read({fruit = WHEAT.index, growth = 8})
        out.withered = i.growthKind .. "|" .. i.growthText
        i = read({fruit = GRASS.index, growth = 1})
        out.regrowing = i.growthKind .. "|" .. i.growthText
        i = read({fruit = WHEAT.index, growth = 3, spray = 1, lime = 0, plow = 0, roller = 1, weed = 2, stones = 1})
        out.levels = string.format("%d/%d|%.2f|%s|%s|%s|%s|%s|%.2f", i.spray, i.sprayMax, i.fertFraction, tostring(i.needsLime),
            tostring(i.needsPlow), tostring(i.needsRolling), tostring(i.hasWeeds), tostring(i.hasStones), i.yieldFactor or -1)
        i = read({fruit = WHEAT.index, growth = 3, spray = 2, lime = 1, plow = 1, roller = 0, weed = 0, stones = 0})
        out.clean = string.format("%s|%s|%s|%s|%s", tostring(i.needsLime), tostring(i.needsPlow), tostring(i.needsRolling),
            tostring(i.hasWeeds), tostring(i.hasStones))
        -- FLD-013: the savegame's switches
        read({fruit = WHEAT.index, growth = 3, spray = 1, lime = 0, plow = 0, roller = 0, weed = 2, stones = 1})
        local mi = g_currentMission.missionInfo
        local keep = {mi.limeRequired, mi.plowingRequiredEnabled, mi.weedsEnabled, mi.stonesEnabled}
        mi.limeRequired, mi.plowingRequiredEnabled, mi.weedsEnabled, mi.stonesEnabled = false, false, false, false
        i = FOFields.readGround(x, z, {})
        out.off = string.format("%s|%s|%s|%s", tostring(i.needsLime), tostring(i.needsPlow), tostring(i.hasWeeds), tostring(i.hasStones))
        mi.limeRequired, mi.plowingRequiredEnabled, mi.weedsEnabled, mi.stonesEnabled = true, true, true, true
        i = FOFields.readGround(x, z, {})
        out.on = string.format("%s|%s|%s|%s", tostring(i.needsLime), tostring(i.needsPlow), tostring(i.hasWeeds), tostring(i.hasStones))
        mi.limeRequired, mi.plowingRequiredEnabled, mi.weedsEnabled, mi.stonesEnabled = keep[1], keep[2], keep[3], keep[4]
        for k in pairs(def) do def[k] = nil end
        for k, v in pairs(saved) do def[k] = v end
        FOData.invalidate()
        return out
    """)
    check(out.plowed == "empty|" + T("ground_plowed") and out.cultivated == T("ground_cultivated")
          and out.stubble == T("ground_cultivated") and out.seedbed == T("ground_seedbed") and out.rolled == T("ground_seedbed")
          and out.none == T("growth_empty"),
          "FLD-011 bare ground reads plowed, cultivated or seedbed", f"{out.plowed} {out.cultivated} {out.seedbed} {out.none}")
    check(out.growing == "growing|" + T("growth_stage", 3, 7) + "|0.333|WHEAT", "FLD-011 a growing crop reads growing x/y", out.growing)
    check(out.ready == "ready|" + T("growth_ready") and out.prepare == "prepare|" + T("growth_prepare")
          and out.harvested == "harvested|" + T("growth_harvested") and out.withered == "withered|" + T("growth_withered")
          and out.regrowing == "growing|" + T("growth_regrowing"),
          "FLD-011 growth reads ready, needs topping, harvested, withered and regrowing",
          f"{out.ready} {out.prepare} {out.harvested} {out.withered} {out.regrowing}")
    check(out.levels == "1/2|0.50|true|true|true|true|true|1.15",
          "FLD-011 fertilizer level, lime, plowing, rolling, weeds, stones and yield factor are read", out.levels)
    check(out.clean == "false|false|false|false|false", "FLD-011 a field with everything done needs none of them", out.clean)
    check(out.off == "false|false|false|false" and out.on == "true|true|true|true",
          "FLD-013 lime, plowing, weeds and stones count only when the savegame has them switched on", f"{out.off} {out.on}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-014 names; FLD-015 the cache
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        FOData.invalidate()
        local out = {}
        local custom
        for _, info in ipairs(FOFields.getAll()) do if info.isCustom then custom = info end end
        out.custom = custom ~= nil and FOFields.displayName(custom) or "?"
        out.customName = custom ~= nil and custom.name or "-"
        out.f2 = FOFields.displayName(FOFields.byId(2))
        local f3 = FOFields.byId(3)
        out.f3 = FOFields.displayName(f3)
        out.f3label = tostring(f3.label)
        -- a label on the own drawn field wins over its name
        local copy = SPF.copy(custom)
        copy.label = "Paddock"
        out.customLabel = FOFields.displayName(copy)
        return out
    """)
    check(out.f2 == T("ui_field", "2"), "FLD-014 a field without a label goes by Field <name>", out.f2)
    check(out.f3 == out.f3label and out.f3 == "Big field", "FLD-014 a field goes by the farm's label", out.f3)
    check(out.custom == out.customName and out.custom == "Home meadow", "FLD-014 an own drawn field goes by its name", out.custom)
    check(out.customLabel == "Paddock", "FLD-014 the label wins over an own drawn field's name", out.customLabel)

    out = ev(r"""
        FOData.invalidate()
        local out = {}
        local def = fieldDefs[2]
        local growth = def.growth
        out.before = FOFields.byId(2).growthText
        def.growth = growth + 1
        g_time = g_time + 1000
        out.cached = FOFields.byId(2).growthText
        g_time = g_time + FOFields.TTL
        out.after = FOFields.byId(2).growthText
        def.growth = growth
        FOData.invalidate()
        out.ttl = FOFields.TTL
        return out
    """)
    check(out.ttl <= 5000 and out.cached == out.before and out.after != out.before,
          "FLD-015 a change on a field shows within the few seconds the field data is kept (5 s)",
          f"{out.ttl} {out.before} {out.cached} {out.after}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-020 / 021 / 022 the field card
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        FOScreen.open("fields", "soil")
        FOData.invalidate()
        local ctx = FOScreen.instance.ctx
        local out = {}
        local info = FOFields.byId(2)
        local d = FOFields.detail(info, ctx)
        out.labels = SPF.labels(d.lines)
        out.n = #d.lines
        local growth = d.lines[2]
        out.growthBar = growth.bar ~= nil and math.abs(growth.bar - info.growthFraction) < 1e-6
        out.fert = d.lines[3].value
        local liters = FOCrops.expectedLiters(info.crop, info.areaHa, info.yieldFactor)
        out.expected = d.lines[8].value
        out.wantExpected = FarmOps.formatVolumeShort(liters) .. "  ·  " .. FarmOps.formatMoney(liters * FOCrops.bestPrice(info.crop))
        out.factor = d.lines[9].value == FarmOps.formatPercent(info.yieldFactor)
        local p1 = FOShared.getPlannedCrop(2, FarmOps.now().year)
        local p2 = FOShared.getPlannedCrop(2, FarmOps.now().year + 1)
        out.plan = d.lines[10].value
        out.wantPlan = (p1 and FOCrops.byName(p1).title or "-") .. "  »  " .. (p2 and FOCrops.byName(p2).title or "-")
        out.pf = d.lines[11].value == info.pf.soilName and d.lines[12].value == string.format("%.1f / %.1f", info.pf.ph, info.pf.phOptimal)
            and d.lines[13].value == string.format("%d / %d kg", info.pf.nitrogen, info.pf.nitrogenTarget)
        -- a merged field that needs rolling: more than 13 lines are cut to 13
        local def = fieldDefs[4]
        def.roller = 1
        FOData.invalidate()
        local merged = FOFields.byId(4)
        local dm = FOFields.detail(merged, ctx)
        out.mergedN = #dm.lines
        out.mergedLabels = SPF.labels(dm.lines)
        out.areaNote = dm.lines[2].value == tostring(merged.areaNote)
        def.roller = nil
        FOData.invalidate()
        -- notes: the farm's note, then up to three needs with their reason
        local f3 = FOFields.byId(3)
        local d3 = FOFields.detail(f3, ctx)
        local want = {FarmOps.text("fld_noteLine", f3.note)}
        for k = 1, math.min(3, #f3.needs) do
            want[#want + 1] = FOFields.needText(f3.needs[k]) .. ": " .. FOFields.needWhy(f3, f3.needs[k])
        end
        out.notes3 = d3.notes == table.concat(want, "\n")
        out.notes3n = #f3.needs
        -- a field with four needs shows three
        local f2needs = SPF.copy(info)
        f2needs.needs = {{key = "weed", priority = 65}, {key = "fertilize", priority = 61}, {key = "lime", priority = 45},
                         {key = "stones", priority = 30}}
        local d4 = FOFields.detail(f2needs, ctx)
        local lines = 0
        for _ in string.gmatch(d4.notes .. "\n", "([^\n]*)\n") do lines = lines + 1 end
        out.fourNeeds = lines
        -- an own field without needs: nothing to do
        local idle = SPF.copy(info)
        idle.needs, idle.topNeed = {}, nil
        out.nothing = FOFields.detail(idle, ctx).notes
        -- another farm's field: its owner
        out.other = FOFields.detail(FOFields.byId(7), ctx).notes
        -- buttons
        local acts = d.actions
        out.actions = #acts .. "|" .. acts[1].text .. "|" .. acts[2].text .. "|" .. acts[3].text
        out.goMap = SPF.run(acts[1], nil)
        FOScreen.open("fields", "soil")
        out.goPlan = SPF.run(acts[2], nil)
        FOScreen.open("fields", "soil")
        out.goWork = SPF.run(acts[3], nil)
        out.wantWork = "work/list/f2_" .. info.topNeed.key
        FOScreen.open("fields", "soil")
        local other = FOFields.detail(FOFields.byId(7), FOScreen.instance.ctx).actions
        out.otherActions = #other .. "|" .. other[1].text
        return out
    """)
    want_labels = "|".join([T("fld_crop"), T("fld_growth"), T("fld_fertilizer"), T("fld_lime"), T("fld_plowing"), T("fld_weeds"),
                            T("fld_stones"), T("fld_expected"), T("fld_yieldFactor"), T("fld_plan"), T("fld_soilType"), T("fld_ph"),
                            T("fld_nitrogen")])
    check(out.labels == want_labels, "FLD-020 the card shows crop, growth, fertilizer, lime, plowing, weeds, stones, expected "
          "yield, yield factor, the plan and Precision Farming soil type, pH and nitrogen", out.labels)
    check(out.growthBar and out.fert == "1 / 2", "FLD-020 growth has a bar while growing; fertilizer shows its level",
          f"{out.growthBar} {out.fert}")
    check(out.expected == out.wantExpected and out.factor, "FLD-020 expected yield and its value, and the yield factor",
          f"{out.expected} vs {out.wantExpected}")
    check(out.plan == out.wantPlan and out.pf, "FLD-020 the crop planned this year and next, PF soil type, pH and nitrogen",
          f"{out.plan} vs {out.wantPlan} {out.pf}")
    check(out.mergedN == 13 and out.areaNote and T("fld_rolling") in out.mergedLabels and T("fld_areaNote") in out.mergedLabels,
          "FLD-020 the card has an area note and rolling when needed, and at most 13 lines", f"{out.mergedN} {out.mergedLabels}")
    check(out.notes3 and out.notes3n >= 1, "FLD-021 the notes give the farm's note, then the needs with the reason for each",
          str(out.notes3n))
    check(out.fourNeeds == 3, "FLD-021 at most three needs in the notes", str(out.fourNeeds))
    check(out.nothing == T("fld_nothingToDo"), "FLD-021 an own field without needs: nothing to do", out.nothing)
    check(out.other == T("fld_owner", FARM2), "FLD-021 another farm's field names the owner", out.other)
    check(out.actions == "3|" + T("ui_showOnMap") + "|" + T("fld_planCrop") + "|" + T("fld_workList"),
          "FLD-022 an own farmed field's card: Show on map, Plan crop, Field work", out.actions)
    check(out.goMap == "map/crops/2" and out.goPlan == "plan/plan/2" and out.goWork == out.wantWork,
          "FLD-022 the buttons open Map > Crops, the Crop plan and the work list at the field's most urgent job",
          f"{out.goMap} {out.goPlan} {out.goWork}")
    check(out.otherActions == "1|" + T("ui_showOnMap"), "FLD-022 another farm's field: only Show on map", out.otherActions)

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-030 to FLD-034 All fields
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        FOScreen.open("fields", "list")
        local state = FOScreen.instance:getTabState(FOScreen.instance.module, FOScreen.instance.tab)
        state.filter = 1
        local v = SPF.view("list")
        local out = {}
        out.got = SPF.keys(v)
        out.want = SPF.ownKeys(true)
        out.sortKey = v.sort.key
        local bad = {}
        for _, row in ipairs(v.rows) do
            local info = FOFields.byId(row.key)
            local c = row.cells
            local growth = info.crop ~= nil and info.growthKind == "growing"
            local okGrowth = growth and (math.abs(c.growth.value - info.growthFraction) < 1e-6 and c.growth.text == FarmOps.formatPercent(info.growthFraction))
                or (not growth and c.growth.value == (info.growthKind == "ready" and 1 or 0))
            local needs = {}
            for k = 1, math.min(2, #info.needs) do needs[#needs + 1] = FOFields.needText(info.needs[k]) end
            if #info.needs > 2 then needs[#needs + 1] = "+" .. (#info.needs - 2) end
            if row.sort.field ~= info.number or c.field ~= FOFields.displayName(info)
                or (info.crop ~= nil and c.crop ~= info.crop.title) or not okGrowth
                or c.state.text ~= info.growthText or c.area ~= FarmOps.formatArea(info.areaHa, 1)
                or c.fert.text ~= string.format("%d/%d", info.spray, info.sprayMax)
                or c.needs.text ~= table.concat(needs, ", ") then
                bad[#bad + 1] = tostring(row.key)
            end
        end
        out.bad = table.concat(bad, ",")
        local r2 = SPF.row(v, 2)
        out.needs2 = r2.cells.needs.text
        out.ready1 = SPF.row(v, 1).cells.growth.value
        -- tiles
        local own = FOFields.getOwn()
        local ha, ready, readyHa, growing, needing, fs, fn = 0, 0, 0, 0, 0, 0, 0
        for _, i in ipairs(own) do
            ha = ha + i.areaHa
            if i.growthKind == "ready" or i.growthKind == "prepare" then ready = ready + 1 readyHa = readyHa + i.areaHa end
            if i.growthKind == "growing" then growing = growing + 1 end
            if #i.needs > 0 then needing = needing + 1 end
            fs = fs + i.fertFraction fn = fn + 1
        end
        out.kpis = SPF.kpi(v, 1) .. "#" .. SPF.kpi(v, 2) .. "#" .. SPF.kpi(v, 3) .. "#" .. SPF.kpi(v, 4) .. "#" .. SPF.kpi(v, 5)
        local T = FarmOps.text
        out.wantKpis = T("fld_kpiFields") .. "=" .. #own .. "|" .. FarmOps.formatArea(ha, 1) .. "#"
            .. T("fld_kpiReady") .. "=" .. ready .. "|" .. FarmOps.formatArea(readyHa, 1) .. "#"
            .. T("fld_kpiGrowing") .. "=" .. growing .. "|" .. T("fld_kpiOf", #own) .. "#"
            .. T("fld_kpiNeeds") .. "=" .. needing .. "|" .. T("fld_kpiNeedsSub") .. "#"
            .. T("fld_kpiFert") .. "=" .. FarmOps.formatPercent(fs / fn) .. "|" .. T("fld_kpiFertSub")
        -- FLD-031 the filters, in order
        local filters = {}
        local sets = {}
        for step = 1, 5 do
            local view = FOScreen.instance.view
            filters[#filters + 1] = view.tabAction.text
            sets[#sets + 1] = SPF.keys(view)
            FOScreen.instance:onClickExtra2()
        end
        out.filters = table.concat(filters, "#")
        out.backToAll = state.filter
        out.setAll = sets[1]
        out.setNeeds = sets[2]
        out.setReady = sets[3]
        out.setEmpty = sets[4]
        out.setNotFarmed = sets[5]
        out.wantNeeds = SPF.ownKeys(false, function(i) return #i.needs > 0 end)
        out.wantReady = SPF.ownKeys(false, function(i) return i.growthKind == "ready" or i.growthKind == "prepare" end)
        out.wantEmpty = SPF.ownKeys(false, function(i) return i.crop == nil end)
        -- the empty filter with no empty field: nothing matches
        state.filter = 4
        local ve = SPF.view("list")
        out.emptyRows = #ve.rows
        out.emptyMsg = ve.empty
        state.filter = 1
        return out
    """)
    check(out.got == out.want and out.sortKey == "field" and out.bad == "",
          "FLD-030 one row per own field sorted by number: crop, growth bar, state, area, fertilizer level and needs",
          f"{out.got} vs {out.want} sort={out.sortKey} bad={out.bad}")
    check(out.ready1 == 1 and out.needs2.endswith("+1"), "FLD-030 a ready field's bar is full; more than two needs show +N",
          f"{out.ready1} {out.needs2}")
    check(out.kpis == out.wantKpis, "FLD-032 tiles: farmed fields and hectares, ready with hectares, growing of all, needing work, "
          "average fertilizer level", f"{out.kpis} vs {out.wantKpis}")
    want_filters = "#".join(T("ui_filter", T("fld_filter_" + f)) for f in ["all", "needs", "ready", "empty", "notFarmed"])
    check(out.filters == want_filters and out.backToAll == 1, "FLD-031 Extra 2 steps through All, Needs work, Ready, Empty, "
          "Not farmed and back", out.filters)
    check(out.setAll == out.got and out.setNeeds == out.wantNeeds and out.setReady == out.wantReady
          and out.setEmpty == out.wantEmpty and out.setNotFarmed == "",
          "FLD-031 each filter lists its fields (Ready = ready or needs topping)",
          f"needs {out.setNeeds}/{out.wantNeeds} ready {out.setReady}/{out.wantReady} empty {out.setEmpty}")
    check(out.emptyRows == 0 and out.emptyMsg == T("fld_noMatch"), "FLD-034 a filter that hides every field says nothing matches",
          f"{out.emptyRows} {out.emptyMsg}")

    # FLD-033 a not farmed field leaves the tiles
    out = ev(r"""
        local out = {}
        local T = FarmOps.text
        FOData.invalidate()
        local f1 = FOFields.byId(1)
        local ha1 = f1.areaHa
        local own = FOFields.getOwn()
        local ha, ready, readyHa, growing, fs, fn = 0, 0, 0, 0, 0, 0
        for _, i in ipairs(own) do
            if i.id ~= 1 then
                ha = ha + i.areaHa
                if i.growthKind == "ready" or i.growthKind == "prepare" then ready = ready + 1 readyHa = readyHa + i.areaHa end
                if i.growthKind == "growing" then growing = growing + 1 end
                fs = fs + i.fertFraction fn = fn + 1
            end
        end
        FOFields.setNotFarmed(f1, true)
        local v = SPF.view("list")
        out.k1 = SPF.kpi(v, 1)
        out.want1 = T("fld_kpiFields") .. "=" .. (#own - 1) .. "|" .. T("fld_kpiFieldsIdle", FarmOps.formatArea(ha, 1), 1)
        out.k2 = SPF.kpi(v, 2)
        out.want2 = T("fld_kpiReady") .. "=" .. ready .. "|" .. FarmOps.formatArea(readyHa, 1)
        out.k3 = v.kpis[3].value
        out.want3 = tostring(growing)
        out.k5 = v.kpis[5].value
        out.want5 = FarmOps.formatPercent(fs / fn)
        FOFields.setNotFarmed(FOFields.byId(1), false)
        FOData.invalidate()
        out.restored = not FOFields.isNotFarmed(1)
        return out
    """)
    check(out.k1 == out.want1 and out.k2 == out.want2 and out.k3 == out.want3 and out.k5 == out.want5 and out.restored,
          "FLD-033 a not farmed field counts in no hectares, ready, growing or fertilizer tile",
          f"{out.k1} vs {out.want1} | {out.k2} vs {out.want2} | {out.k5} vs {out.want5}")

    out = ev(r"""
        local getOwn = FOFields.getOwn
        FOFields.getOwn = function() return {} end
        local v = SPF.view("list")
        FOFields.getOwn = getOwn
        FOData.invalidate()
        return {rows = #v.rows, empty = v.empty}
    """)
    check(out.rows == 0 and out.empty == T("fld_noFields"), "FLD-034 without own fields the list says so", str(out.empty))

    # FLD-052 the mark is the farm's and goes through the server
    out = ev(r"""
        local out = {}
        local mp = g_currentMission.missionDynamicInfo.isMultiplayer
        local isServer = g_currentMission.getIsServer
        FOData.invalidate()
        local info = FOFields.byId(2)
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        g_currentMission.getIsServer = function() return false end
        local sent = #sentToServer
        out.ok = FOFields.setNotFarmed(info, true)
        local e = sentToServer[#sentToServer]
        out.sent = #sentToServer - sent
        out.record = e ~= nil and e.record ~= nil and (tostring(e.record.kind) .. "|" .. tostring(e.record.op) .. "|"
            .. tostring(e.record.gid) .. "|" .. tostring(e.record.farmId)) or "-"
        out.localBefore = FOFields.isNotFarmed(2)
        while #sentToServer > sent do table.remove(sentToServer) end
        -- the server applies it and tells every player
        g_currentMission.getIsServer = function() return true end
        local b = #broadcasted
        FOFields.setNotFarmed(info, true)
        out.broadcast = #broadcasted - b
        while #broadcasted > b do table.remove(broadcasted) end
        out.farm1 = FOFields.isNotFarmed(2, 1)
        out.farm2 = FOFields.isNotFarmed(2, 2)
        g_currentMission.missionDynamicInfo.isMultiplayer = mp
        g_currentMission.getIsServer = isServer
        FOFields.setNotFarmed(FOFields.byId(2), false)
        FOData.invalidate()
        out.restored = not FOFields.isNotFarmed(2)
        return out
    """)
    check(out.ok and out.sent == 1 and out.record == "fieldNotFarmed|put|2|1" and not out.localBefore,
          "FLD-052 a client sends the mark to the server (the farm's shared data), it changes nothing locally first",
          f"{out.sent} {out.record} {out.localBefore}")
    check(out.broadcast == 1 and out.farm1 and not out.farm2 and out.restored,
          "FLD-052 the server applies the mark for the farm and sends it to every player; another farm doesn't have it",
          f"{out.broadcast} {out.farm1} {out.farm2}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-060 to FLD-062 Soil
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T = FarmOps.text
        local out = {}
        local v = SPF.view("soil")
        out.got = SPF.keys(v)
        out.want = SPF.ownKeys(false)
        local cols = {}
        for _, c in ipairs(v.columns) do cols[#cols + 1] = c.key end
        out.cols = table.concat(cols, ",")
        local bad = {}
        local own = FOFields.getOwn()
        local lime, weeds, stones, phLow, nLow = 0, 0, 0, 0, 0
        for _, info in ipairs(own) do
            local c = SPF.row(v, info.id).cells
            if info.needsLime then lime = lime + 1 end
            if info.hasWeeds then weeds = weeds + 1 end
            if info.hasStones then stones = stones + 1 end
            local ok = c.lime.text == (info.needsLime and T("fld_needsLime") or T("fld_ok"))
                and c.weeds.text == (info.hasWeeds and T("fld_present") or T("fld_none"))
                and c.stones.text == (info.hasStones and T("fld_present") or T("fld_none"))
                and c.fert.text == string.format("%d/%d", info.spray, info.sprayMax)
            local pf = info.pf
            local phOk = pf.ph >= pf.phOptimal - 0.2
            if not phOk then phLow = phLow + 1 end
            if pf.nitrogen < pf.nitrogenTarget then nLow = nLow + 1 end
            ok = ok and c.soil == pf.soilName and c.ph.text == string.format("%.1f", pf.ph)
                and math.abs(c.ph.value - math.min(1, pf.ph / pf.phOptimal)) < 1e-6 and c.ph.color == (phOk and "good" or "warn")
                and c.n.text == string.format("%d kg", pf.nitrogen)
                and math.abs(c.n.value - math.min(1, pf.nitrogen / pf.nitrogenTarget)) < 1e-6
                and c.n.color == (pf.nitrogen >= pf.nitrogenTarget and "good" or "warn")
            if not ok then bad[#bad + 1] = tostring(info.id) end
        end
        out.bad = table.concat(bad, ",")
        out.kpis = SPF.kpi(v, 1) .. "#" .. SPF.kpi(v, 2) .. "#" .. SPF.kpi(v, 3) .. "#" .. SPF.kpi(v, 4) .. "#" .. SPF.kpi(v, 5)
        out.wantKpis = T("fld_kpiLime") .. "=" .. lime .. "|" .. T("fld_kpiOf", #own) .. "#" .. T("fld_kpiWeeds") .. "=" .. weeds
            .. "|" .. T("fld_kpiOf", #own) .. "#" .. T("fld_kpiStones") .. "=" .. stones .. "|" .. T("fld_kpiOf", #own) .. "#"
            .. T("fld_kpiPh") .. "=" .. phLow .. "|" .. T("fld_kpiPhSub") .. "#" .. T("fld_kpiN") .. "=" .. nLow .. "|" .. T("fld_kpiNSub")
        out.phLow, out.nLow = phLow, nLow
        -- Precision Farming switched off in FarmOps' settings: no PF columns, the tile says it is off
        local keepPF = FarmOps.settings.usePrecisionFarming
        FarmOps.settings.usePrecisionFarming = false
        local off = SPF.view("soil")
        FarmOps.settings.usePrecisionFarming = keepPF
        local offCols = {}
        for _, col in ipairs(off.columns) do offCols[#offCols + 1] = col.key end
        out.offCols = table.concat(offCols, ",")
        out.offKpi = SPF.kpi(off, 4)
        out.offN = #off.kpis
        FOData.invalidate()
        return out
    """)
    check(out.got == out.want, "FLD-060 one row per own farmed field", f"{out.got} vs {out.want}")
    check(out.cols == "field,lime,fert,weeds,stones,soil,ph,n" and out.bad == "",
          "FLD-060, FLD-061 lime, fertilizer, weeds, stones; with PF soil type, pH (bar against the best pH, low when more "
          "than 0.2 under it) and nitrogen in kg against the crop's target", f"{out.cols} bad={out.bad}")
    check(out.kpis == out.wantKpis and out.phLow > 0 and out.nLow > 0,
          "FLD-062 tiles: lime, weeds, stones of all; with PF low pH and low nitrogen", f"{out.kpis} vs {out.wantKpis}")
    check(out.offCols == "field,lime,fert,weeds,stones" and out.offN == 4
          and out.offKpi == T("fld_kpiPf") + "=" + T("ui_off") + "|" + T("fld_kpiPfOff"),
          "FLD-061, FLD-062 with Precision Farming off in FarmOps' settings: no PF columns, a tile says it is off",
          f"{out.offCols} {out.offKpi}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-070 to FLD-073 History
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T = FarmOps.text
        local out = {}
        local saved = {}
        for id, list in pairs(FOHistory.fields) do saved[id] = list end
        FOHistory.fields = {}
        for id, list in pairs(saved) do FOHistory.fields[id] = list end
        FOHistory.fields[2] = {}
        FOHistory.fields[6] = {}
        local day = FarmOps.now().monotonicDay
        local function add(id, kind, text, d)
            FOHistory.addFieldEvent(id, kind, "WHEAT", text)
            FOHistory.fields[id][1].day = d
        end
        for k = 1, 15 do add(2, k % 3 == 0 and "harvested" or "sown", "event " .. k, day - 30 + k) end
        add(6, "harvested", "mowed", day - 40)
        local v = SPF.view("history")
        out.got = SPF.keys(v)
        out.want = SPF.ownKeys(false)
        out.sortKey = v.sort.key
        local r2, r6 = SPF.row(v, 2), SPF.row(v, 6)
        out.r2 = r2.cells.last .. "|" .. r2.cells.when .. "|" .. r2.cells.count .. "|" .. r2.cells.harvests .. "|" .. r2.sort.when
        out.want2 = "event 15|" .. FOHistory.formatStamp(FOHistory.fields[2][1]) .. "|15|5|" .. (-(day - 15))
        out.newer = r2.sort.when < r6.sort.when
        local total = 0
        for _, info in ipairs(FOFields.getOwn()) do total = total + #FOHistory.getFieldEvents(info.id) end
        out.kpi = v.kpis[1].value
        out.total = tostring(total)
        -- the card: up to 13 events, newest first; Details opens All fields
        local d = v.detail(r2, FOScreen.instance.ctx)
        out.cardN = #d.lines
        out.first = d.lines[1].value .. "|" .. d.lines[13].value
        out.go = SPF.run(d.actions[1], r2)
        FOHistory.fields = saved
        return out
    """)
    check(out.got == out.want, "FLD-070 one row per own farmed field", f"{out.got} vs {out.want}")
    check(out.r2 == out.want2 and out.sortKey == "when" and out.newer,
          "FLD-070 a row shows the last event and when, harvests and events; newest first", f"{out.r2} vs {out.want2}")
    check(out.cardN == 13 and out.first == "event 15|event 3", "FLD-072 the card lists up to 13 events, newest first",
          f"{out.cardN} {out.first}")
    check(out.go == "fields/list/2", "FLD-072 the card's button opens the field in All fields", out.go)
    check(out.kpi == out.total, "FLD-073 a tile counts all recorded events", f"{out.kpi} vs {out.total}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-080 to FLD-084 Farmlands
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        local v = SPF.view("farmlands")
        local want, bad = {}, {}
        local ownHa, forSale, cheapest = 0, 0, nil
        for _, info in ipairs(FOFields.getAll()) do
            want[#want + 1] = tostring(info.id)
            local row = SPF.row(v, info.id)
            local price = info.field ~= nil and info.field.farmland.price or nil
            local owner
            if info.isOwn then owner = T("fld_ownerYou") ownHa = ownHa + info.areaHa
            elseif (info.ownerFarmId or 0) == 0 then
                owner = T("ui_forSale") forSale = forSale + 1
                if price ~= nil and (cheapest == nil or price / info.areaHa < cheapest) then cheapest = price / info.areaHa end
            else owner = F.getFarm(info.ownerFarmId).name end
            local c = row.cells
            local dim = not info.isOwn and (info.ownerFarmId or 0) ~= 0
            if c.owner.text ~= owner or c.area ~= F.formatArea(info.areaHa, 2)
                or (price ~= nil and (c.price ~= F.formatMoney(price) or c.perHa ~= T("ui_perHa", F.formatMoney(price / info.areaHa))))
                or c.crop ~= (info.crop ~= nil and info.crop.title or "-") or (row.dim == true) ~= dim then
                bad[#bad + 1] = tostring(info.id)
            end
        end
        out.got = SPF.keys(v)
        out.want = table.concat(want, " ")
        out.bad = table.concat(bad, ",")
        out.dim7 = SPF.row(v, 7).dim == true and SPF.row(v, 8).dim ~= true
        out.kpis = SPF.kpi(v, 1) .. "#" .. SPF.kpi(v, 2) .. "#" .. SPF.kpi(v, 3) .. "#" .. SPF.kpi(v, 4)
        out.wantKpis = T("fld_kpiOwned") .. "=" .. F.formatArea(ownHa, 1) .. "|" .. T("fld_kpiOwnedSub") .. "#"
            .. T("fld_kpiForSale") .. "=" .. forSale .. "|" .. T("fld_kpiForSaleSub") .. "#"
            .. T("fld_kpiCheapest") .. "=" .. F.formatMoney(cheapest) .. "|" .. T("fld_kpiCheapestSub") .. "#"
            .. T("fld_kpiBalance") .. "=" .. F.formatMoney(F.getBalance()) .. "|" .. T("fld_kpiBalanceSub")
        -- land for sale: Buy and Show on map
        local r8 = SPF.row(v, 8)
        local d8 = v.detail(r8, FOScreen.instance.ctx)
        out.saleActions = #d8.actions .. "|" .. d8.actions[1].text .. "|" .. d8.actions[2].text
        out.saleMap = SPF.run(d8.actions[2], r8)
        -- Buy: not enough money, then a purchase
        local hadEvent = FarmlandStateEvent
        FarmlandStateEvent = {new = function(id, farmId, price) return {kind = "FarmlandStateEvent", id = id, farmId = farmId, price = price} end}
        v = SPF.view("farmlands")
        SPF.captureToasts()
        local farm = F.getFarm(1)
        local money = farm.money
        local price = fields[8].farmland.price
        farm.money = price - 1
        local sent = #sentToServer
        local logBefore = #logs
        d8 = v.detail(SPF.row(v, 8), FOScreen.instance.ctx)
        d8.actions[1].run(SPF.row(v, 8), FOScreen.instance.ctx)
        out.poorToast = SPF.toasts[#SPF.toasts]
        out.poorSent = #sentToServer - sent
        out.poorAsked = #logs - logBefore
        farm.money = price + 1
        d8.actions[1].run(SPF.row(v, 8), FOScreen.instance.ctx)
        out.asked = logs[#logs]
        out.wantAsk = "YesNoDialog: " .. T("fld_buyConfirm", FOFields.displayName(FOFields.byId(8)), F.formatMoney(price))
        local e = sentToServer[#sentToServer]
        out.buy = e ~= nil and (tostring(e.kind) .. "|" .. tostring(e.id) .. "|" .. tostring(e.farmId) .. "|" .. tostring(e.price)) or "-"
        out.wantBuy = "FarmlandStateEvent|8|1|" .. tostring(price)
        out.buySent = #sentToServer - sent
        -- own land: Sell land (in multiplayer only for the server admin) and Show on map; selling asks with the price
        v = SPF.view("farmlands")
        local r1 = SPF.row(v, 1)
        local d1 = v.detail(r1, FOScreen.instance.ctx)
        out.ownActions = #d1.actions .. "|" .. d1.actions[1].text .. "|" .. tostring(d1.actions[1].enabled) .. "|" .. d1.actions[2].text
        local mp, master = g_currentMission.missionDynamicInfo.isMultiplayer, g_currentMission.isMasterUser
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        g_currentMission.isMasterUser = false
        out.mpPlayer = tostring(v.detail(r1, FOScreen.instance.ctx).actions[1].enabled)
        g_currentMission.isMasterUser = true
        out.mpAdmin = tostring(v.detail(r1, FOScreen.instance.ctx).actions[1].enabled)
        g_currentMission.missionDynamicInfo.isMultiplayer, g_currentMission.isMasterUser = mp, master
        d1.actions[1].run(r1, FOScreen.instance.ctx)
        out.sellAsk = logs[#logs]
        out.wantSellAsk = "YesNoDialog: " .. T("map_sellConfirm", FOFields.displayName(FOFields.byId(1)), F.formatMoney(fields[1].farmland.price))
        e = sentToServer[#sentToServer]
        out.sell = tostring(e.id) .. "|" .. tostring(e.farmId) .. "|" .. tostring(e.price)
        out.wantSell = "1|0|" .. tostring(fields[1].farmland.price)
        out.ownMap = SPF.run(d1.actions[2], r1)
        while #sentToServer > sent do table.remove(sentToServer) end
        farm.money = money
        FarmlandStateEvent = hadEvent
        SPF.releaseToasts()
        return out
    """)
    check(out.got == out.want and out.bad == "" and out.dim7,
          "FLD-080 one row per field of the map: owner (You, For sale, the farm's name), area, price, price per ha, crop; "
          "other farms' land dimmed", f"{out.got} vs {out.want} bad={out.bad}")
    check(out.kpis == out.wantKpis, "FLD-081 tiles: own hectares, fields for sale, cheapest per ha, the balance",
          f"{out.kpis} vs {out.wantKpis}")
    check(out.saleActions == "2|" + T("fld_buy") + "|" + T("ui_showOnMap") and out.saleMap == "map/farmlands/8",
          "FLD-082 land for sale offers Buy and Show on map (Map > Farmlands at the field)", f"{out.saleActions} {out.saleMap}")
    check(out.poorToast == T("fld_buyNoMoney") and out.poorSent == 0 and out.poorAsked == 0,
          "FLD-083 Buy refuses without the money and asks nothing", f"{out.poorToast} {out.poorSent} {out.poorAsked}")
    check(out.asked == out.wantAsk and out.buy == out.wantBuy and out.buySent == 1,
          "FLD-083 Buy asks first with the price, then sends the purchase to the server", f"{out.asked} | {out.buy}")
    check(out.ownActions == "2|" + T("map_sell") + "|true|" + T("ui_showOnMap") and out.ownMap == "map/farmlands/1",
          "FLD-084 own land offers Sell land and Show on map", f"{out.ownActions} {out.ownMap}")
    check(out.mpPlayer == "false" and out.mpAdmin == "true", "FLD-084 in multiplayer only a server admin may sell",
          f"{out.mpPlayer} {out.mpAdmin}")
    check(out.sellAsk == out.wantSellAsk and out.sell == out.wantSell, "FLD-084 selling asks first with the price",
          f"{out.sellAsk} | {out.sell}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-090 to FLD-095 Analysis
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        FOScreen.open("fields", "analysis")
        local state = FOScreen.instance:getTabState(FOScreen.instance.module, FOScreen.instance.tab)
        state.filter = 1
        local v = SPF.view("analysis")
        local stats = FOHarvestLog.getFieldStats()
        out.got = SPF.keys(v)
        out.want = SPF.ownKeys(false)
        local bad, withRecords, seasons, best, worst, sum, n = {}, {}, 0, nil, nil, 0, 0
        for _, info in ipairs(FOFields.getOwn()) do
            local st = stats[info.id]
            local c = SPF.row(v, info.id).cells
            if st ~= nil then
                withRecords[#withRecords + 1] = tostring(info.id)
                seasons = seasons + #st.seasons
                local last = st.last
                if c.crop ~= T("ui_yearShort", last.year) .. "  " .. last.title or c.liters ~= F.formatVolumeShort(last.liters)
                    or c.perHa ~= (last.perHa and T("ui_perHa", F.formatVolumeShort(last.perHa)) or "-")
                    or c.ratio.text ~= (last.ratio and F.formatPercent(last.ratio) or "-")
                    or c.avg.text ~= (st.avgRatio and F.formatPercent(st.avgRatio) or "-") or c.seasons ~= tostring(#st.seasons) then
                    bad[#bad + 1] = tostring(info.id)
                end
                if st.avgRatio ~= nil then
                    sum, n = sum + st.avgRatio, n + 1
                    if best == nil or st.avgRatio > best.r then best = {info = info, r = st.avgRatio} end
                    if worst == nil or st.avgRatio < worst.r then worst = {info = info, r = st.avgRatio} end
                end
            elseif c.seasons ~= "0" or c.liters ~= "-" then
                bad[#bad + 1] = tostring(info.id)
            end
        end
        out.bad = table.concat(bad, ",")
        out.records = #withRecords
        out.kpis = SPF.kpi(v, 1) .. "#" .. SPF.kpi(v, 2) .. "#" .. SPF.kpi(v, 3) .. "#" .. SPF.kpi(v, 4) .. "#" .. SPF.kpi(v, 5)
        local year = F.now().year
        out.wantKpis = T("fld_kpiHarvestYear") .. "=" .. F.formatVolumeShort(FOHarvestLog.getYearTotal(year)) .. "|"
            .. T("fld_kpiHarvestYearSub", year) .. "#" .. T("fld_kpiAvgBase") .. "=" .. F.formatPercent(sum / n) .. "|"
            .. T("fld_kpiAvgBaseSub") .. "#" .. T("fld_kpiBest") .. "=" .. FOFields.displayName(best.info) .. "|"
            .. F.formatPercent(best.r) .. "#" .. T("fld_kpiWorst") .. "=" .. FOFields.displayName(worst.info) .. "|"
            .. F.formatPercent(worst.r) .. "#" .. T("fld_kpiRecords") .. "=" .. seasons .. "|"
            .. T("fld_kpiRecordsSub", #withRecords, #FOFields.getOwn())
        -- FLD-092 the filters
        out.filter1 = v.tabAction.text
        FOScreen.instance:onClickExtra2()
        local vr = FOScreen.instance.view
        out.filter2 = vr.tabAction.text
        out.recordKeys = SPF.keys(vr)
        out.wantRecords = table.concat(withRecords, " ")
        FOScreen.instance:onClickExtra2()
        out.back = state.filter
        -- FLD-094 / 095 the card of the merged field 4 (its members' seasons)
        v = SPF.view("analysis")
        local r4 = SPF.row(v, 4)
        local st4 = stats[4]
        local d = v.detail(r4, FOScreen.instance.ctx)
        out.header = d.lines[1].value
        out.wantHeader = T("fld_seasonsN", #st4.seasons)
        local labels = SPF.labels(d.lines)
        out.hasAvg = string.find(labels, T("fld_avgYield"), 1, true) ~= nil and string.find(labels, T("fld_avgVsBase"), 1, true) ~= nil
            and string.find(labels, T("fld_totalHarvested"), 1, true) ~= nil
            and string.find(labels, T("fld_baseYield", st4.last.title), 1, true) ~= nil
        local total
        for _, l in ipairs(d.lines) do if l.label == T("fld_totalHarvested") then total = l.value end end
        out.total = total == F.formatVolume(st4.total)
        out.bars = #d.chart.bars
        out.barOrder = d.chart.bars[1].label .. "|" .. d.chart.bars[#d.chart.bars].label
        out.wantBarOrder = T("ui_yearShort", st4.seasons[#st4.seasons].year) .. "|" .. T("ui_yearShort", st4.seasons[1].year)
        out.actions = #d.actions .. "|" .. d.actions[1].text .. "|" .. d.actions[2].text .. "|" .. d.actions[3].text
        out.go1 = SPF.run(d.actions[1], r4)
        v = SPF.view("analysis")
        out.go2 = SPF.run(d.actions[2], r4)
        v = SPF.view("analysis")
        out.go3 = SPF.run(d.actions[3], r4)
        -- by-products (straw) of the last season: field 1
        v = SPF.view("analysis")
        local d1 = v.detail(SPF.row(v, 1), FOScreen.instance.ctx)
        out.straw = false
        for _, l in ipairs(d1.lines) do
            if l.label == T("fld_byproduct", F.getFillTypeTitle(g_fillTypeManager:getFillTypeIndexByName("STRAW"))) then out.straw = true end
        end
        out.strawWant = stats[1].last.byproducts.STRAW ~= nil
        -- 14 seasons on field 2: the card lists 7, the chart 12 (oldest left)
        local entries = FOServerLog.get("harvest", 1)
        local keep = {}
        for k, e in ipairs(entries) do keep[k] = e end
        for y = 1, 14 do
            table.insert(entries, {fieldId = 2, farmlandId = 2, crop = "WHEAT", fill = "WHEAT", liters = 30000 + y, ha = 3.1,
                fieldHa = 3.1, year = 100 + y, period = 5, hour = 10, src = "combine", byproduct = false, day = 1000 + y})
        end
        FOData.invalidate()
        v = SPF.view("analysis")
        local d2 = v.detail(SPF.row(v, 2), FOScreen.instance.ctx)
        local seasonLabels = {}
        for y = 101, 114 do seasonLabels[T("ui_yearShort", y) .. "  " .. WHEAT.fillType.title] = true end
        local seasonLines = 0
        for _, l in ipairs(d2.lines) do
            if seasonLabels[l.label] then seasonLines = seasonLines + 1 end
        end
        out.seasonLines = seasonLines
        out.bars2 = #d2.chart.bars
        out.bars2order = d2.chart.bars[1].label .. "|" .. d2.chart.bars[12].label
        for k = #entries, 1, -1 do entries[k] = nil end
        for k, e in ipairs(keep) do entries[k] = e end
        FOData.invalidate()
        return out
    """)
    check(out.got == out.want and out.bad == "", "FLD-090 one row per own farmed field: last harvest (year, crop), liters, "
          "liters per ha, percent of the base yield, average percent and seasons", f"{out.got} vs {out.want} bad={out.bad}")
    check(out.records >= 2 and out.kpis == out.wantKpis, "FLD-093 tiles: liters this year, average against the base, best and "
          "worst field, seasons recorded and fields with records", f"{out.kpis} vs {out.wantKpis}")
    check(out.filter1 == T("ui_filter", T("fld_afilter_all")) and out.filter2 == T("ui_filter", T("fld_afilter_records"))
          and out.recordKeys == out.wantRecords and out.back == 1,
          "FLD-092 Extra 2 filters All fields / With records", f"{out.filter2} {out.recordKeys} vs {out.wantRecords}")
    check(out.header == out.wantHeader and out.hasAvg and out.total,
          "FLD-094 the card: seasons, average yield and its percent of the base, total, base yield of the last crop",
          f"{out.header} {out.hasAvg} {out.total}")
    check(out.straw and out.strawWant, "FLD-094 the card lists the last season's by-products (straw)", str(out.straw))
    check(out.barOrder == out.wantBarOrder, "FLD-094 the chart has one bar per season, oldest left", f"{out.barOrder}")
    check(out.seasonLines == 7 and out.bars2 == 12 and out.bars2order == T("ui_yearShort", 103) + "|" + T("ui_yearShort", 114),
          "FLD-094 at most 7 seasons in the card and 12 in the chart (the newest, oldest left)",
          f"{out.seasonLines} {out.bars2} {out.bars2order}")
    check(out.actions == "3|" + T("ui_details") + "|" + T("fld_planCrop") + "|" + T("ui_showOnMap")
          and out.go1 == "fields/list/4" and out.go2 == "plan/plan/4" and out.go3 == "map/crops/4",
          "FLD-095 the card offers Details (All fields), Plan crop and Show on map", f"{out.actions} {out.go1} {out.go2} {out.go3}")

    # -----------------------------------------------------------------------------------------------------------------
    # FLD-100 to FLD-102 alerts
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local out = {}
        local function alerts()
            FOData.invalidate()
            local byKey = {}
            for _, a in ipairs(FOData.getAlerts()) do byKey[a.key] = a end
            return byKey
        end
        local function desc(a)
            if a == nil then return "-" end
            return tostring(a.severity) .. "|" .. tostring(a.module) .. "/" .. tostring(a.tab) .. "/" .. tostring(a.rowKey)
        end
        local a = alerts()
        local W, I = FOData.SEVERITY_WARN, FOData.SEVERITY_INFO
        out.ready1 = desc(a.field_ready_1)
        out.ready6 = desc(a.field_ready_6)
        -- a withered own field
        local def = fieldDefs[3]
        local saved = SPF.copy(def)
        def.fruit, def.growth = WHEAT.index, 8
        a = alerts()
        out.withered = desc(a.field_withered_3)
        for k in pairs(def) do def[k] = nil end
        for k, v in pairs(saved) do def[k] = v end
        a = alerts()
        out.witheredGone = a.field_withered_3 == nil
        -- a weak harvest this year (canola on field 5, merged into 4: 50 % of the base, the combine measured the area)
        local year = FarmOps.now().year
        out.low = desc(a["field_lowYield_4_" .. year])
        local s = FOHarvestLog.getSeasons(4)[1]
        out.lowSeason = string.format("%d|%.2f|%s", s.year, s.ratio, tostring(s.measured))
        -- the meadow's bale harvest is weak too, but no machine measured its area: no note
        local meadow
        for _, info in ipairs(FOFields.getOwn()) do if info.isCustom then meadow = info end end
        local ms = FOHarvestLog.getSeasons(meadow.id)[1]
        out.meadowSeason = ms ~= nil and string.format("%d|%.2f|%s", ms.year, ms.ratio or -1, tostring(ms.measured)) or "-"
        out.meadowAlert = a["field_lowYield_" .. tostring(meadow.id) .. "_" .. year] ~= nil
        out.W, out.I = W, I
        out.lowRatio = FOHarvestLog.LOW_RATIO
        return out
    """)
    W, I = out.W, out.I
    check(out.ready1 == f"{W}|work/list/f1_harvest", "FLD-100 a field ready to harvest is a warning that opens Field work at "
          "its harvest job", out.ready1)
    check(out.ready6 == f"{W}|work/list/f6_mow", "FLD-100 ready grass opens its mowing job", out.ready6)
    check(out.withered == f"{W}|fields/list/3" and out.witheredGone, "FLD-101 a withered field is a warning that opens All "
          "fields at it", out.withered)
    check(out.lowRatio == 0.7 and out.low == f"{I}|fields/analysis/4" and out.lowSeason.endswith("|0.50|true"),
          "FLD-102 a harvest this year below 70 % of the base yield is a note (info, no pop-up) that opens Analysis at the field",
          f"{out.low} {out.lowSeason}")
    check(out.meadowSeason.endswith("|false") and float(out.meadowSeason.split("|")[1]) < 0.7 and not out.meadowAlert,
          "FLD-102 only when the machines measured the harvested area", f"{out.meadowSeason} {out.meadowAlert}")

    lua.execute("FOScreen.open('fields', 'list'); FOData.invalidate(); SPF = nil")



# a Lua error here must not stop the other check files: it fails this file's run instead
try:
    _spec_fields()
except Exception as error:  # noqa: BLE001
    check(False, "spec_fields.py runs to the end", str(error).splitlines()[0][:300])
