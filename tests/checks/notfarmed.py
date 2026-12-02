# Checks of "Not farmed" fields (FOFields.setNotFarmed, 1.3.1.0): a field the farm marks is left out of the crop plan,
# field work, alerts and totals, stays in the Field list (dimmed, own filter) and can be farmed again.
# Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

def row_keys(module, tab):
    return lua.eval(f"""(function()
        FOScreen.open("{module}", "{tab}")
        local keys = {{}}
        for _, row in ipairs(FOScreen.instance.view.rows or {{}}) do keys[tostring(row.key)] = true end
        return keys
    end)()""")

def has_key(keys, key):
    return keys[str(key)] is True

# the own field with the most needs (it shows in Field work)
fid = lua.eval("""(function()
    FOData.invalidate()
    local best
    for _, info in ipairs(FOFields.getOwn()) do
        if not info.isCustom and #info.needs > 0 and (best == nil or #info.needs > #best.needs) then best = info end
    end
    return best and best.id
end)()""")
check(fid is not None, "an own field with work to do exists in the fakes")
if fid is not None:
    plan_before = row_keys("plan", "plan")
    work_before = lua.eval("(function() local n = 0 for _, j in ipairs(FOViewWork.getJobs(true)) do if j.info.id == %s then n = n + 1 end end return n end)()" % fid)
    own_before = lua.eval("#FOFields.getOwn()")
    check(has_key(plan_before, fid) and work_before > 0, "before: the field is in the plan and has jobs", f"{work_before}")

    ok = lua.eval(f"FOFields.setNotFarmed(FOFields.byId({fid}), true)")
    check(ok is True, "FLD-041 marking an own field as not farmed is accepted")
    lua.execute("FOData.invalidate()")
    check(lua.eval(f"FOFields.isNotFarmed({fid}) and FOFields.byId({fid}).notFarmed == true and #FOFields.byId({fid}).needs == 0"),
          "FLD-042 the field reads as not farmed, without needs")
    check(lua.eval("#FOFields.getOwn()") == own_before - 1 and lua.eval("#FOFields.getOwn(true)") == own_before,
          "FLD-043 getOwn() leaves it out, getOwn(true) keeps it")
    check(not has_key(row_keys("plan", "plan"), fid), "PLAN-009, FLD-045 the crop plan leaves it out")
    jobs = lua.eval("(function() local n = 0 for _, j in ipairs(FOViewWork.getJobs(true)) do if j.info.id == %s then n = n + 1 end end return n end)()" % fid)
    check(jobs == 0, "FLD-044 field work has no jobs for it", str(jobs))
    # field alert keys are field_<kind>_<fieldId>[_<more>]
    alerts = lua.eval(f"""(function() local t = {{}} for _, a in ipairs(FOData.getAlerts()) do
        local id = string.match(a.key or "", "^field_[^_]+_([^_]+)")
        if id == "{fid}" then table.insert(t, a.key) end end return table.concat(t, " ") end)()""")
    check(alerts == "", "FLD-046 no field alerts for it", f"{fid}: {alerts}")

    # the Field list: still there (dimmed, "Not farmed" badge), and the farm-again button on its card
    state = lua.eval(f"""(function()
        FOScreen.open("fields", "list", {fid})
        local s = FOScreen.instance
        local row
        for _, r in ipairs(s.view.rows or {{}}) do if r.key == {fid} then row = r end end
        local d = s.detail
        local last = d and d.actions[#d.actions]
        return {{inList = row ~= nil, dim = row ~= nil and row.dim == true,
                badge = row ~= nil and row.cells.state.text or "", action = last and last.text or ""}}
    end)()""")
    check(state.inList and state.dim, "FLD-047 the Field list still shows it, dimmed")
    check(state.badge == lua.eval('FarmOps.text("fld_notFarmed")'), "FLD-048 its state says Not farmed", state.badge)
    check(state.action == lua.eval('FarmOps.text("fld_farmAgain")'), "FLD-049 its card offers Farm it again", state.action)

    # the filter "Not farmed" shows only such fields
    only = lua.eval(f"""(function()
        FOScreen.open("fields", "list")
        local s = FOScreen.instance
        s.ctx.state.filter = 5
        FOScreen.open("fields", "list")
        local keys = {{}}
        for _, r in ipairs(s.view.rows or {{}}) do table.insert(keys, r.key) end
        s.ctx.state.filter = 1
        return #keys == 1 and keys[1] == {fid}
    end)()""")
    check(only is True, "FLD-051 the filter Not farmed lists only that field")

    # farm it again: the card's button
    lua.execute(f"""
        FOScreen.open("fields", "list", {fid})
        local s = FOScreen.instance
        s.detail.actions[#s.detail.actions].run(s.row, s.ctx)
        FOData.invalidate()
    """)
    check(not lua.eval(f"FOFields.isNotFarmed({fid})") and has_key(row_keys("plan", "plan"), fid),
          "PLAN-010, FLD-050 Farm it again brings it back into the plan")
    check(lua.eval(f"""(function()
        FOScreen.open("fields", "list", {fid})
        local d = FOScreen.instance.detail
        return d.actions[3] ~= nil and d.actions[3].text == FarmOps.text("fld_markNotFarmed")
    end)()"""), "FLD-040 a farmed field's card offers Not farmed as its third button")

# only fields the farm owns can be marked (the server's check)
foreign = lua.eval("""(function()
    for _, info in ipairs(FOFields.getAll()) do
        if not info.isOwn and info.field ~= nil then
            local record = {kind = FOFields.KIND_NOT_FARMED, op = "put", gid = tostring(info.id), farmId = FarmOps.getFarmId(), d_on = "b:true"}
            return FOShared.isAllowed(record, FarmOps.getFarmId(), false)
        end
    end
    return "none"
end)()""")
check(foreign is False, "FLD-053 the server refuses to mark a field of another farm", str(foreign))
