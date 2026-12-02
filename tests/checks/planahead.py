# Checks of Crop plan > Suggestions as "plan ahead" (1.3.1.0): a crop for every open year of every own field, the
# farm's own needs first, each year's rotation following the proposal of the year before; and of Production >
# Analysis "Stopped while on". Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

lua.execute("FarmOps.settings.planForNeeds = true; FOData.invalidate()")
plan = lua.eval("FOViewPlan.planAhead()")
props = [plan.proposals[i + 1] for i in range(len(plan.proposals))]
check(len(props) > 0, "PLAN-140 plan ahead proposes crops", str(len(props)))

# every open year of every field, nothing for a year that is planned or growing already
expected = lua.eval("""(function()
    local now, n = FarmOps.now(), 0
    local years = math.min(FOShared.PLAN_YEARS, tonumber(FarmOps.settings.planYears) or 5)
    for _, info in ipairs(FOFields.getOwn()) do
        local first = (info.crop ~= nil and info.growthKind ~= "harvested") and now.year + 1 or now.year
        for y = first, now.year + years - 1 do
            if FOShared.getPlannedCrop(info.id, y) == nil then n = n + 1 end
        end
    end
    return n
end)()""")
check(len(props) == expected, "PLAN-140, PLAN-142 a proposal for every open year of every field", f"{len(props)} vs {expected}")
keys = [p.key for p in props]
check(len(keys) == len(set(keys)), "PLAN-141 one proposal per field and year")
clash = lua.eval("""(function(list)
    local n = 0
    for _, p in ipairs(list) do if FOShared.getPlannedCrop(p.info.id, p.year) ~= nil then n = n + 1 end end
    return n
end)""")(plan.proposals)
check(clash == 0, "PLAN-141 no proposal for a year that is planned already", str(clash))

# the rotation follows the year before: a proposal's verdict sees the proposal of the previous year as its previous crop
chain = lua.eval("""(function(list)
    local byField, ok, checked = {}, 0, 0
    for _, p in ipairs(list) do
        byField[p.info.id] = byField[p.info.id] or {}
        byField[p.info.id][p.year] = p
    end
    for _, p in ipairs(list) do
        local before = byField[p.info.id][p.year - 1]
        if before ~= nil then
            checked = checked + 1
            local prev = p.verdict.previous
            -- a catch crop in between counts the main crop before it
            if prev == before.crop or (p.verdict.catchSuggested ~= nil) then ok = ok + 1 end
        end
    end
    return {ok = ok, checked = checked}
end)""")(plan.proposals)
check(chain.checked > 0 and chain.ok == chain.checked, "PLAN-143 each year's rotation follows the proposal of the year before",
      f"{chain.ok}/{chain.checked}")

# the farm's needs: proposals for them grow a crop of that need
need_props = [p for p in props if p.reason == "need"]
check(plan.needs > 0, "the fakes have needs the fields can grow", str(plan.needs))
check(len(need_props) > 0, "PLAN-160 some proposals grow the farm's own needs", str(len(need_props)))
bad = lua.eval("""(function(list)
    local n = 0
    for _, p in ipairs(list) do
        if p.reason == "need" then
            local fits = p.need.fillTypeIndex == p.crop.fillTypeIndex
            if not fits and type(p.need.fillTypes) == "table" then
                for k, v in pairs(p.need.fillTypes) do
                    if (type(v) == "number" and v or k) == p.crop.fillTypeIndex then fits = true end
                end
            end
            if not fits then n = n + 1 end
        end
    end
    return n
end)""")(plan.proposals)
check(bad == 0, "PLAN-165 a crop grown for a need yields that need's fill type", str(bad))
skipped = lua.eval("""(function(list) local n = 0 for _, p in ipairs(list) do if FOCrops.isSkipped(p.crop) then n = n + 1 end end return n end)""")(plan.proposals)
check(skipped == 0, "PLAN-145 no proposal of a crop the farm left out")

# the setting off: only margins
lua.execute("FarmOps.settings.planForNeeds = false; FOData.invalidate()")
off = lua.eval("FOViewPlan.planAhead()")
off_needs = sum(1 for i in range(len(off.proposals)) if off.proposals[i + 1].reason == "need")
check(off_needs == 0 and len(off.proposals) == len(props), "PLAN-167 with the setting off every proposal is by margin, still one per open year",
      f"{off_needs} {len(off.proposals)}")
lua.execute("FarmOps.settings.planForNeeds = true; FOData.invalidate()")

# the tab: one row per proposal; Apply all fills the plan, then nothing is left to suggest
result = inspect("plan", "suggest")
check(result.rows == len(props), "PLAN-200 Suggestions shows every proposal", f"{result.rows} vs {len(props)}")
left = lua.eval("""(function()
    local saved = {}
    for farmId, fields in pairs(FOShared.plans) do
        saved[farmId] = {}
        for fieldId, years in pairs(fields) do
            saved[farmId][fieldId] = {}
            for y, c in pairs(years) do saved[farmId][fieldId][y] = c end
        end
    end
    FOScreen.open("plan", "suggest")
    local s = FOScreen.instance
    local confirmFn = s.ctx.confirm
    s.ctx.confirm = function(_, yes) yes() end
    s.view.tabAction.run(s.ctx)
    s.ctx.confirm = confirmFn
    FOData.invalidate()
    local n = #FOViewPlan.planAhead().proposals
    FOShared.plans = saved
    FOData.invalidate()
    return n
end)()""")
check(left == 0, "PLAN-210 Apply all puts every proposal into the plan", str(left))

# Production > Analysis: the share of the switched-on time a recipe stood still
stopped = lua.eval("""(function()
    FOScreen.open("production", "analysis")
    local s = FOScreen.instance
    local out = {rows = 0, withShare = 0, bad = 0, kpi = s.view.kpis[5] and s.view.kpis[5].label or ""}
    for _, row in ipairs(s.view.rows or {}) do
        out.rows = out.rows + 1
        local cell = row.cells.stopped
        if cell == nil or cell.text == nil then out.bad = out.bad + 1 end
        if row.sort.stopped ~= nil and row.sort.stopped >= 0 then out.withShare = out.withShare + 1 end
    end
    return out
end)()""")
check(stopped.rows > 0 and stopped.bad == 0 and stopped.withShare > 0, "PROD-064 Analysis shows Stopped while on per recipe",
      f"{stopped.rows} {stopped.withShare} {stopped.bad}")
check(stopped.kpi == lua.eval('FarmOps.text("prod_kpiAnaStopped")'), "PROD-065 the Analysis tile shows Stopped while on", stopped.kpi)
share = lua.eval("""(function()
    -- a recipe on for 10 h that ran 6 h stood still 40 % of its on time
    local snaps = {{perDay = 1, recipes = {{key = "x", name = "X", plant = "P", runMinutes = 360, onMinutes = 600, value = 0,
        inputValue = 0, costs = 0, outputs = {}, inputs = {}}}}}
    local orig = FOSnapshots.getProduction
    FOSnapshots.getProduction = function() return snaps end
    FOScreen.open("production", "analysis")
    local row = FOScreen.instance.view.rows[1]
    FOSnapshots.getProduction = orig
    return row and row.sort.stopped or -1
end)()""")
check(abs(share - 0.4) < 1e-9, "PROD-062 stopped while on = (on - running) / on", str(share))
