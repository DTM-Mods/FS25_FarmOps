# Checks of the crop plan's first year when crops are growing (1.3.3.1, asked by a player who pressed Apply on one
# suggestion and saw "Not planned" everywhere): the 5-year plan and the calendar show the growing crop in the current
# year, "Not planned" counts only open fields, Apply says what went into the plan. Runs inside tests/test_offline.py.

out = lua.eval("""(function()
    local saved = {}
    for farmId, fields in pairs(FOShared.plans) do
        saved[farmId] = {}
        for fieldId, years in pairs(fields) do
            saved[farmId][fieldId] = {}
            for y, c in pairs(years) do saved[farmId][fieldId][y] = c end
        end
    end
    local T = FarmOps.text
    local now = FarmOps.now()
    local out = {growing = 0, growingCells = 0, open = 0, kpiOpen = "", calGrowing = 0, toast = "", allToast = "",
                 applied = false, title = "", field = ""}
    local function grows(info)
        return info.crop ~= nil and info.growthKind ~= "harvested" and info.growthKind ~= "withered" and info.growthKind ~= "empty"
    end
    for _, info in ipairs(FOFields.getOwn()) do
        if FOShared.getPlannedCrop(info.id, now.year) == nil then
            if grows(info) then out.growing = out.growing + 1 else out.open = out.open + 1 end
        end
    end

    -- 5-year plan, year 1
    FOScreen.open("plan", "plan")
    local s = FOScreen.instance
    s.ctx.state.yearIndex = 1
    s:rebuild(false)
    for _, row in ipairs(s.view.rows or {}) do
        local cell = row.cells.y1
        local info = FOFields.byId(row.key)
        if type(cell) == "table" and info ~= nil and info.crop ~= nil and cell.text == info.crop.title and cell.color == "dim" then
            out.growingCells = out.growingCells + 1
        end
    end
    out.kpiOpen = s.view.kpis[3].value

    -- calendar, year 1
    FOScreen.open("plan", "calendar")
    s = FOScreen.instance
    s.ctx.state.yearIndex = 1
    s:rebuild(false)
    for _, row in ipairs(s.view.rows or {}) do
        local cell = row.cells.crop
        if type(cell) == "table" and cell.text ~= nil and string.find(cell.text, "(", 1, true) then
            out.calGrowing = out.calGrowing + 1
        end
    end

    -- Suggestions: Apply on the first row tells what went in and that Apply all takes the rest
    FOScreen.open("plan", "suggest")
    s = FOScreen.instance
    local row = s.view.rows[1]
    local toastFn = s.ctx.toast
    s.ctx.toast = function(text) out.toast = text end
    local detail = s.view.detail(row, s.ctx)
    out.title = detail.actions[1].text
    detail.actions[1].run(detail.actions[1], s.ctx)
    local p
    for _, x in ipairs(FOViewPlan.planAhead().proposals) do if x.key == row.key then p = x end end
    FOData.invalidate()
    out.applied = p == nil
    out.field = row.cells.field
    out.crop = row.cells.crop.text
    -- Apply all
    FOScreen.open("plan", "suggest")
    s = FOScreen.instance
    s.ctx.toast = function(text) out.allToast = text end
    local confirmFn = s.ctx.confirm
    s.ctx.confirm = function(_, yes) yes() end
    s.view.tabAction.run(s.ctx)
    s.ctx.confirm = confirmFn
    s.ctx.toast = toastFn
    FOShared.plans = saved
    FOData.invalidate()
    return out
end)()""")
check(out.growing > 0, "the fakes have fields with a crop growing and nothing planned this year", str(out.growing))
check(out.growingCells == out.growing, "PLAN-023 the 5-year plan shows the growing crop in the current year",
      f"{out.growingCells} vs {out.growing}")
check(out.kpiOpen == str(out.open), "PLAN-026 Not planned counts only fields without a crop this year", f"{out.kpiOpen} vs {out.open}")
check(out.calGrowing == out.growing, "PLAN-220 the calendar shows the growing crop as the current year's crop",
      f"{out.calGrowing} vs {out.growing}")
check(out.title == lua.eval('FarmOps.text("pln_apply")'), "PLAN-207 the first card button is Apply", out.title)
check(out.applied, "PLAN-207 Apply puts the selected suggestion into the plan")
check(out.field in out.toast and out.crop in out.toast, "PLAN-208 Apply says which field and crop went into the plan", out.toast)
check("Apply all" in out.toast, "PLAN-208 Apply points to Apply all for the rest", out.toast)
check(out.allToast != "" and "plan" in out.allToast, "PLAN-213 Apply all says how many went into the plan", out.allToast)

# Crop plan > Settings: Clear plan (Extra 2) empties the plan from this year on; nothing planned: no button
clear = lua.eval("""(function()
    local saved = {}
    for farmId, fields in pairs(FOShared.plans) do
        saved[farmId] = {}
        for fieldId, years in pairs(fields) do
            saved[farmId][fieldId] = {}
            for y, c in pairs(years) do saved[farmId][fieldId][y] = c end
        end
    end
    local out = {before = 0, after = -1, text = "", toast = "", none = false}
    local now = FarmOps.now()
    -- something planned first (Apply all)
    FOScreen.open("plan", "suggest")
    local s = FOScreen.instance
    local confirmFn = s.ctx.confirm
    s.ctx.confirm = function(_, yes) yes() end
    s.view.tabAction.run(s.ctx)
    local function count()
        local n = 0
        for _, years in pairs(FOShared.getPlan()) do
            for y, c in pairs(years) do if c ~= nil and y >= now.year then n = n + 1 end end
        end
        return n
    end
    out.before = count()
    FOScreen.open("plan", "settings")
    s = FOScreen.instance
    s.ctx.confirm = function(_, yes) yes() end
    s.ctx.toast = function(text) out.toast = text end
    out.text = s.view.tabAction and s.view.tabAction.text or ""
    if s.view.tabAction then s.view.tabAction.run(s.ctx) end
    out.after = count()
    FOData.invalidate()
    FOScreen.open("plan", "settings")
    out.none = FOScreen.instance.view.tabAction == nil
    FOScreen.instance.ctx.confirm = confirmFn
    FOShared.plans = saved
    FOData.invalidate()
    return out
end)()""")
check(clear.before > 0, "Apply all planned something to clear", str(clear.before))
check(clear.text == lua.eval('FarmOps.text("pln_clearAll")'), "PLAN-300 Settings has Clear plan on Extra 2", clear.text)
check(clear.after == 0, "PLAN-304 Clear plan empties the plan from this year on", str(clear.after))
check(clear.toast == lua.eval('FarmOps.text("pln_clearedAll")'), "PLAN-305 Clear plan says the plan is empty", clear.toast)
check(clear.none, "PLAN-300 no Clear plan button while nothing is planned")
