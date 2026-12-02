# Checks of 1.3.4.0 (asked by a player): Crop plan > Demand answers "did the plan give enough hectares" (a year switch,
# the goods the fields can grow apart from the others, hectares planned / needed), and Home > Getting started (guides
# that open their screen). Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

d = lua.eval("""(function()
    local T = FarmOps.text
    local out = {rows = 0, notField = 0, fieldRows = 0, notFieldText = T("pln_notFromFields"), leftOutField = false,
                 tiles = {}, y2 = {checked = 0, ok = 0, stockIgnored = 0}, waterNotField = false, order = true}
    FOScreen.open("plan", "demand")
    local s = FOScreen.instance
    s.ctx.state.yearIndex = 1
    s:rebuild(false)
    for i, k in ipairs(s.view.kpis) do out.tiles[i] = k.label end
    local seenOther = false
    for _, row in ipairs(s.rows or s.view.rows) do
        out.rows = out.rows + 1
        local cell = row.cells.area
        if type(cell) == "table" and cell.text == out.notFieldText then
            out.notField = out.notField + 1
            seenOther = true
            if FarmOps.lower(row.entry.title or "") == "water" then out.waterNotField = true end
        else
            out.fieldRows = out.fieldRows + 1
            if seenOther then out.order = false end
            if row.entry.best ~= nil and row.entry.best.skipped then out.leftOutField = true end
        end
    end
    out.coversValue = s.view.kpis[3].value
    -- year 2: the stock no longer counts, hectares needed = the year's need at the best crop's yield
    s.ctx.state.yearIndex = 2
    s:rebuild(false)
    out.y2.title = s.view.kpis[1].value
    for _, row in ipairs(s.view.rows) do
        local e = row.entry
        if e.best ~= nil and e.perYear > 0 then
            out.y2.checked = out.y2.checked + 1
            local factor = 0
            local sum, ha = 0, 0
            for _, info in ipairs(FOFields.getOwn()) do
                if (info.areaHa or 0) > 0 then sum = sum + (info.yieldFactor or 1) * info.areaHa; ha = ha + info.areaHa end
            end
            factor = ha > 0 and sum / ha or 1
            local want = e.perYear / (e.best.perHa * factor)
            if math.abs(e.neededHa - want) < 1e-6 then out.y2.ok = out.y2.ok + 1 end
            if math.abs(e.coverage - e.harvest / e.perYear) < 1e-9 then out.y2.stockIgnored = out.y2.stockIgnored + 1 end
        end
    end
    s.ctx.state.yearIndex = 1
    return out
end)()""")
check(d.rows > 0 and d.fieldRows > 0 and d.notField > 0, "PLAN-080, PLAN-087 Demand lists goods from the fields and goods that are not field crops",
      f"{d.fieldRows} / {d.notField}")
check(d.order, "PLAN-090 Demand: goods from the fields come first")
check(d.waterNotField, "PLAN-087 Demand: water is not a field crop")
check(d.leftOutField, "PLAN-084, PLAN-094 Demand: a crop left out of the suggestions still counts as a field crop")
check(d.tiles[3] == lua.eval('FarmOps.text("pln_kpiPlanCovers")') and d.tiles[4] == lua.eval('FarmOps.text("pln_kpiHectares")'),
      "PLAN-088 Demand shows the Plan covers and Hectares planned tiles", str(list(d.tiles.values())))
check(" / " in str(d.coversValue), "PLAN-089 Plan covers reads covered / goods the fields can grow", str(d.coversValue))
check(d.y2.title == lua.eval('FarmOps.text("ui_year", FarmOps.now().year + 1)'), "PLAN-095 Demand switches the year with Extra 2", str(d.y2.title))
check(d.y2.checked > 0 and d.y2.ok == d.y2.checked, "PLAN-085 Demand: hectares needed = the year's need at the best crop's yield and the fields' average yield factor",
      f"{d.y2.ok}/{d.y2.checked}")
check(d.y2.stockIgnored == d.y2.checked, "PLAN-082, PLAN-083 Demand: after the first year only the planned harvest counts, not the stock",
      f"{d.y2.stockIgnored}/{d.y2.checked}")

st = lua.eval("""(function()
    local out = {rows = 0, opened = 0, bad = {}, first = "", tab = ""}
    FOScreen.open("home", "start")
    local s = FOScreen.instance
    out.first = s.view.rows[1] and s.view.rows[1].key or ""
    for _, row in ipairs(s.view.rows) do
        out.rows = out.rows + 1
        local d = s.view.detail(row, s.ctx)
        local wanted
        local openFn = s.ctx.open
        s.ctx.open = function(m, t) wanted = {m, t} end
        d.actions[1].run(d.actions[1], s.ctx)
        s.ctx.open = openFn
        local ok = false
        if wanted ~= nil then
            local mod = FarmOps.getModule(wanted[1])
            for _, tab in ipairs(mod and mod.tabs or {}) do
                if tab.id == wanted[2] then ok = true end
            end
        end
        if ok then out.opened = out.opened + 1 else table.insert(out.bad, row.key) end
    end
    return out
end)()""")
check(st.rows >= 10, "HOME-101 Getting started lists the guides", str(st.rows))
check(st.first == "window", "HOME-101 Getting started begins with finding your way around", st.first)
check(st.opened == st.rows, "HOME-103 every guide's Open goes to a tab that exists", ", ".join(st.bad.values()) if st.bad else "")
