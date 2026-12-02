# 1.3.4.1 bug fixes: what the server lets into the plan (CORE-193), texts cut by characters (CORE-194), and messages
# that only count what was taken (PLAN-213, PLAN-247). Runs inside tests/test_offline.py.

r = lua.eval("""(function()
    local now = FarmOps.now()
    local own
    for _, info in ipairs(FOFields.getOwn()) do own = own or info end
    local crop = FOCrops.getPlantable()[1]
    local function ok(rec) return FOShared.isAllowed(rec, 1, false) end
    local base = function() return {kind = "plan", farmId = own.ownerFarmId, fieldId = own.id, year = now.year, crop = crop.name} end
    local out = {}
    out.good = FOShared.isAllowed(base(), own.ownerFarmId, false)
    local b = base(); b.fieldId = 987654
    out.unknownField = FOShared.isAllowed(b, own.ownerFarmId, false)
    b = base(); b.year = now.year + FOShared.PLAN_YEARS + 1
    out.farYear = FOShared.isAllowed(b, own.ownerFarmId, false)
    b = base(); b.year = now.year - 2
    out.oldYear = FOShared.isAllowed(b, own.ownerFarmId, false)
    b = base(); b.year = now.year - 1
    out.lastYear = FOShared.isAllowed(b, own.ownerFarmId, false)
    b = base(); b.crop = "NO_SUCH_CROP"
    out.badCrop = FOShared.isAllowed(b, own.ownerFarmId, false)
    b = base(); b.crop = ""
    out.clear = FOShared.isAllowed(b, own.ownerFarmId, false)
    return out
end)()""")
check(r.good, "CORE-193 a plan for an own field, this year, a known crop is taken")
check(not r.unknownField, "CORE-193 a plan for a field the server doesn't know is refused")
check(not r.farYear and not r.oldYear, "CORE-193 a plan for a year the plan can't hold is refused")
check(r.lastYear, "CORE-193 last year can still be changed")
check(not r.badCrop, "CORE-193 a plan with a crop the game doesn't know is refused")
check(r.clear, "CORE-193 clearing a field's plan (no crop) is taken")

cut = lua.eval("""(function()
    local de = "Grüße aus Köln, schöne Äcker"            -- 2-byte characters
    local jp = "畑の作業を確認する"                         -- 3-byte characters
    local a = FarmOps.cutText(de, 7)
    local b = FarmOps.cutText(jp, nil, 10)                -- 10 bytes: 3 characters (9 bytes), never a broken one
    local c = FarmOps.cutText("plain", 120)
    local pin = FOShared.normalize({kind = "pin", text = string.rep("ö", 130)}).text
    return {a = a, b = b, c = c, pinLen = #pin, pinBytes = pin}
end)()""")
check(cut.a == "Grüße a", "CORE-194 a text is cut by characters, not bytes", cut.a)
check(cut.b == "畑の作", "CORE-194 a byte limit never splits a character", cut.b)
check(cut.c == "plain", "CORE-194 a short text stays as it is", cut.c)
check(cut.pinLen == 240, "CORE-194 a pin or task text keeps 120 characters (240 bytes of ö)", str(cut.pinLen))

t = lua.eval("""(function()
    local function copy(plans)
        local c = {}
        for farmId, f in pairs(plans) do
            c[farmId] = {}
            for id, years in pairs(f) do c[farmId][id] = {}; for y, v in pairs(years) do c[farmId][id][y] = v end end
        end
        return c
    end
    local saved = copy(FOShared.plans)
    local out = {why = "", whyTitle = "", all = "", allColor = ""}
    -- Why: Apply on a card with a suggestion says what went in
    FOScreen.open("plan", "why")
    local s = FOScreen.instance
    s.ctx.state.yearIndex = 2
    s:rebuild(false)
    s.ctx.toast = function(text) out.why = text end
    for _, row in ipairs(s.view.rows) do
        local d = s.view.detail(row, s.ctx)
        local a = d and d.actions and d.actions[1]
        if a ~= nil and a.enabled ~= false and out.why == "" then
            out.whyTitle = a.text
            a.run(a, s.ctx)
        end
    end
    -- Apply all with one proposal the server refuses: the count leaves it out and the color warns
    FOShared.plans = copy(saved)
    FOData.invalidate()
    FOScreen.open("plan", "suggest")
    s = FOScreen.instance
    local n = #s.view.rows
    local request = FOShared.request
    local calls = 0
    FOShared.request = function(rec)
        calls = calls + 1
        if calls == 1 then return false end
        return request(rec)
    end
    local toast = s.ctx.toast
    s.ctx.toast = function(text, color) out.all, out.allColor = text, color end
    local confirmFn = s.ctx.confirm
    s.ctx.confirm = function(_, yes) yes() end
    s.view.tabAction.run(s.ctx)
    s.ctx.confirm = confirmFn
    FOShared.request = request
    s.ctx.toast = toast
    out.expected = FarmOps.text("pln_appliedAll", n - 1)
    FOShared.plans = copy(saved)
    FOData.invalidate()
    return out
end)()""")
check(t.whyTitle == lua.eval('FarmOps.text("pln_apply")') and t.why != "", "PLAN-247 Apply on the Why card says what went into the plan", t.why)
check(t.all == t.expected and t.allColor == "warn", "PLAN-213 Apply all counts only the suggestions that were taken, and warns",
      f"{t.all} / {t.allColor}")
