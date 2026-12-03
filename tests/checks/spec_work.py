# Field work module (docs/specs/work.md, WORK-010 to WORK-109): the jobs FOFields.computeNeeds makes of the fake
# fields (tests/fakegame.lua fieldDefs), the seven tabs of scripts/views/FOViewWork.lua, their cards, tiles and
# buttons, the treatment plan (scripts/data/FOTreatments.lua, an FOShared kind), the work time with the fake machines
# (tests/fake/machines.lua) and the inputs planner. Runs inside tests/test_offline.py with its globals (lua, check, ...).
# Every change to the fakes (field states, owners, plans, plan entries, rules, calendar, machines) is undone at the end.

lua.execute(r"""
SPWK = {}
local env = g_currentMission.environment

local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
end
SPWK.copy = copy

-- everything the checks change, to put back at the end
function SPWK.save()
    local s = {defs = {}, owners = copy(farmlandOwners), plans = copy(FOShared.plans), store = copy(FOShared.store),
               settings = {}, env = {env.currentPeriod, env.currentYear, env.currentDayInPeriod, env.currentMonotonicDay},
               spray = g_sprayTypeManager, mp = g_currentMission.missionDynamicInfo.isMultiplayer,
               getIsServer = g_currentMission.getIsServer, history = copy(FOHistory.fields), pending = FOViewWork.pendingGroup}
    for id, def in pairs(fieldDefs) do s.defs[id] = copy(def) end
    for _, key in ipairs(FOFields.RULE_KEYS) do s.settings[key] = FOSettings.get(key) end
    s.settings.machJobEfficiency = FOSettings.get("machJobEfficiency")
    s.vehicles = {}
    for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
        s.vehicles[v] = {sow = v.spec_sowingMachine, cut = v.spec_cutter, ent = v.spec_enterable ~= nil and v.spec_enterable.isControlled}
    end
    SPWK.saved = s
end

function SPWK.restore()
    local s = SPWK.saved
    for id in pairs(fieldDefs) do fieldDefs[id] = nil end
    for id, def in pairs(s.defs) do fieldDefs[id] = def end
    for id in pairs(farmlandOwners) do farmlandOwners[id] = nil end
    for id, owner in pairs(s.owners) do farmlandOwners[id] = owner end
    FOShared.plans = s.plans
    FOShared.store = s.store
    for key, value in pairs(s.settings) do FOSettings.set(key, value) end
    env.currentPeriod, env.currentYear, env.currentDayInPeriod, env.currentMonotonicDay = s.env[1], s.env[2], s.env[3], s.env[4]
    g_sprayTypeManager = s.spray
    g_currentMission.missionDynamicInfo.isMultiplayer = s.mp
    g_currentMission.getIsServer = s.getIsServer
    FOHistory.fields = s.history
    FOViewWork.pendingGroup = s.pending
    for v, old in pairs(s.vehicles) do
        v.spec_sowingMachine, v.spec_cutter = old.sow, old.cut
        if v.spec_enterable ~= nil then v.spec_enterable.isControlled = old.ent end
    end
    FOFleet.capCache = setmetatable({}, {__mode = "k"})
    FOData.invalidate()
end

-- a quiet field: wheat growing at 5 of 7, fertilized, limed, plowed, no weeds, stones or rolling: no job
function SPWK.quiet()
    return {fruit = WHEAT.index, growth = 5, ground = FieldGroundType.SOWN, spray = 2, lime = 1, plow = 1}
end
-- every own field quiet, the treatment plan and the crop plan of farm 1 empty, every rule at its default
function SPWK.baseline()
    for id = 1, 8 do fieldDefs[id] = SPWK.quiet() end
    for id, owner in pairs(SPWK.saved.owners) do farmlandOwners[id] = owner end
    FOShared.plans[1] = {}
    FOShared.store.treatment = {}
    for _, key in ipairs(FOFields.RULE_KEYS) do FOSettings.set(key, FOSettings.byKey[key].default) end
    env.currentPeriod, env.currentYear, env.currentDayInPeriod, env.currentMonotonicDay = 6, 2, 2, 52
    FOData.invalidate()
end
function SPWK.set(id, def)
    local d = SPWK.quiet()
    for k, v in pairs(def) do d[k] = v end
    fieldDefs[id] = d
    FOData.invalidate()
end
function SPWK.own(id)
    farmlandOwners[id] = 1
    FOData.invalidate()
end
function SPWK.bare(id, def)
    local d = {fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED, spray = 2, lime = 1, plow = 1}
    for k, v in pairs(def or {}) do d[k] = v end
    fieldDefs[id] = d
    FOData.invalidate()
end
function SPWK.plan(fieldId, year, crop)
    FOShared.plans[1] = FOShared.plans[1] or {}
    FOShared.plans[1][fieldId] = FOShared.plans[1][fieldId] or {}
    FOShared.plans[1][fieldId][year] = crop
    FOData.invalidate()
end
-- "harvest:90,lime:45" (by priority) of one field, read through the fake field state
function SPWK.needs(id)
    FOData.invalidate()
    local info = FOFields.byId(id)
    local out = {}
    for _, n in ipairs(info ~= nil and info.needs or {}) do
        out[#out + 1] = n.key .. ":" .. tostring(n.priority) .. (n.crop ~= nil and ("=" .. n.crop.name) or "")
    end
    return table.concat(out, ",")
end
function SPWK.has(id, key)
    for _, n in ipairs(FOFields.byId(id) ~= nil and FOFields.byId(id).needs or {}) do
        if n.key == key then return true end
    end
    return false
end

-- a context that records what the window would do
function SPWK.ctx(state)
    local c = {state = state or {}, farmId = FarmOps.getFarmId(), now = FarmOps.now(), toasts = {}, opened = {}, asked = {},
               confirms = {}}
    c.toast = function(text, color) c.toasts[#c.toasts + 1] = tostring(text) .. "|" .. tostring(color) end
    c.open = function(m, t, r) c.opened[#c.opened + 1] = tostring(m) .. "/" .. tostring(t) .. "/" .. tostring(r) end
    c.askText = function(prompt, default, fn)
        c.asked[#c.asked + 1] = prompt
        if SPWK.answer ~= nil then fn(SPWK.answer) end
    end
    c.confirm = function(text, fn)
        c.confirms[#c.confirms + 1] = text
        if SPWK.yes ~= false then fn() end
    end
    c.refresh = function() end
    return c
end
function SPWK.tab(id)
    for _, tab in ipairs(FarmOps.getModule("work").tabs) do
        if tab.id == id then return tab end
    end
end
function SPWK.build(id, state)
    FOData.invalidate()
    local c = SPWK.ctx(state)
    SPWK.lastCtx = c
    return SPWK.tab(id).build(c), c
end
function SPWK.row(view, key)
    for _, row in ipairs(view.rows or {}) do
        if row.key == key then return row end
    end
end
function SPWK.cell(value)
    if type(value) == "table" then return tostring(value.text) .. "|" .. tostring(value.color) end
    return tostring(value)
end
function SPWK.text(value)
    if type(value) == "table" then return tostring(value.text) end
    return tostring(value)
end
function SPWK.kpis(view)
    local out = {}
    for _, k in ipairs(view.kpis or {}) do out[#out + 1] = tostring(k.label) .. "=" .. tostring(k.value) end
    return table.concat(out, "|")
end
function SPWK.lines(detail)
    local out = {}
    for _, l in ipairs(detail.lines or {}) do out[#out + 1] = tostring(l.label) .. "=" .. tostring(l.value) end
    return table.concat(out, "|")
end
function SPWK.actions(detail)
    local out = {}
    for _, a in ipairs(detail.actions or {}) do out[#out + 1] = tostring(a.text) .. (a.enabled == false and "(off)" or "") end
    return table.concat(out, "|")
end
function SPWK.action(detail, text)
    for _, a in ipairs(detail.actions or {}) do
        if a.text == text then return a end
    end
end
-- the rows in the order the window shows them
function SPWK.shown(moduleId, tabId)
    FOData.invalidate()
    FOScreen.open(moduleId, tabId)
    local keys = {}
    for _, row in ipairs(FOScreen.instance.rows or {}) do keys[#keys + 1] = tostring(row.key) end
    return table.concat(keys, ",")
end
function SPWK.jobKeys(includeSkipped)
    FOData.invalidate()
    local out = {}
    for _, j in ipairs(FOViewWork.getJobs(includeSkipped)) do out[#out + 1] = j.key end
    return table.concat(out, ",")
end
function SPWK.T(key, ...) return FarmOps.text(key, ...) end
""")

SPWK = lua.eval("SPWK")
WT = lua.eval("FarmOps.text")
_wk_errors = []


def _wk_run(name, fn):
    """runs one group of checks; a Lua error fails that group instead of stopping every test"""
    try:
        fn()
    except Exception as e:  # noqa: BLE001
        check(False, f"{name} ran without an error", str(e).splitlines()[0][:300])


lua.execute("SPWK.save()")

# ---------------------------------------------------------------------------------------------------------------------
# Jobs (WORK-010 to WORK-018)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_jobs():
    lua.execute("SPWK.baseline()")
    # WORK-010: jobs only on own farmed fields; one job per field and kind
    out = lua.eval("""(function()
        SPWK.set(1, {growth = 7})                -- own: harvest
        SPWK.set(7, {growth = 7})                -- farm 2's: nothing for us
        SPWK.bare(8)                             -- nobody's
        FOData.invalidate()
        local keys, own, dup = {}, true, false
        for _, j in ipairs(FOViewWork.getJobs(true)) do
            if keys[j.key] then dup = true end
            keys[j.key] = true
            if not j.info.isOwn then own = false end
        end
        local r = {own = own, dup = dup, f1 = keys.f1_harvest == true, f7 = FOFields.byId(7) ~= nil and #FOFields.byId(7).needs or -1,
                   f8 = keys.f8_sow == true or keys.f8_cultivate == true}
        -- the field marked "not farmed" has no jobs
        FOFields.setNotFarmed(FOFields.byId(1), true)
        FOData.invalidate()
        local n = 0
        for _, j in ipairs(FOViewWork.getJobs(true)) do if j.info.id == 1 then n = n + 1 end end
        r.notFarmed = n
        FOFields.setNotFarmed(FOFields.byId(1), false)
        FOData.invalidate()
        n = 0
        for _, j in ipairs(FOViewWork.getJobs(true)) do if j.info.id == 1 then n = n + 1 end end
        r.farmedAgain = n
        return r
    end)()""")
    check(out.own and not out.dup and out.f1 and out.f7 == 0 and not out.f8,
          "WORK-010 jobs are only on own fields, one per field and kind of work",
          f"own={out.own} dup={out.dup} f1={out.f1} f7={out.f7} f8={out.f8}")
    check(out.notFarmed == 0 and out.farmedAgain == 1, "WORK-010 a field marked not farmed has no jobs",
          f"{out.notFarmed} {out.farmedAgain}")

    # WORK-011: ready / to top / withered / harvested
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.set(1, {growth = 7}); SPWK.set(2, {fruit = SUGARBEET.index, growth = 7}); SPWK.set(3, {growth = 8});"
                "SPWK.set(4, {growth = 9}); SPWK.own(8); SPWK.set(8, {fruit = GRASS.index, growth = 4, ground = FieldGroundType.GRASS})")
    got = [lua.eval(f"SPWK.needs({i})") for i in (1, 2, 3, 4, 8)]
    check(got[0] == "harvest:90" and got[1] == "topping:85" and got[2] == "clear:60" and got[3] == "cultivate:45"
          and got[4] == "mow:90", "WORK-011 ready: Harvest (grass: Mow), to top: Topping, withered: Clear, harvested: Cultivate",
          " / ".join(got))

    # WORK-012: weeds under 60 %, fertilize under the level and growth of the rule, rolling under 35 %
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.set(1, {growth = 4, weed = 1}); SPWK.set(2, {growth = 5, weed = 1});"
                "SPWK.set(3, {growth = 6, spray = 1}); SPWK.set(4, {growth = 6, spray = 2});"
                "SPWK.own(8); SPWK.set(8, {growth = 3, roller = 1}); SPWK.set(6, {growth = 4, roller = 1})")
    got = [lua.eval(f"SPWK.needs({i})") for i in (1, 2, 3, 4, 8, 6)]
    check(got[0] == "weed:65" and got[1] == "", "WORK-012 Weed while weeds grow and the crop is under 60 %", " / ".join(got[:2]))
    check(got[2] == "fertilize:58" and got[3] == "", "WORK-012 Fertilize while the level is under the rule's (full) and growth under 90 %",
          " / ".join(got[2:4]))
    check(got[4] == "roll:40" and got[5] == "", "WORK-012 Roll while the ground needs it and the crop is under 35 %", " / ".join(got[4:6]))
    lua.execute('FOSettings.set("workFertUntil", 0.75); FOSettings.set("workFertBelow", 1)')
    got2 = [lua.eval("SPWK.needs(3)")]
    lua.execute("SPWK.set(3, {growth = 5, spray = 1})")
    got2.append(lua.eval("SPWK.needs(3)"))
    lua.execute("SPWK.set(3, {growth = 5, spray = 0})")
    got2.append(lua.eval("SPWK.needs(3)"))
    lua.execute('FOSettings.set("workFertUntil", 0.9); FOSettings.set("workFertBelow", 99)')
    check(got2 == ["", "", "fertilize:61"], "WORK-012 the Fertilize rule's level and growth decide", str(got2))

    # WORK-013: bare fields
    lua.execute("SPWK.baseline()")
    lua.execute("""
        SPWK.bare(1); SPWK.plan(1, 2, "CANOLA")                                   -- planned, sowable in August
        SPWK.bare(2); SPWK.plan(2, 2, "WHEAT")                                    -- planned, not sowable now
        SPWK.bare(3)                                                              -- nothing planned
        SPWK.bare(4, {ground = FieldGroundType.NONE})                             -- not prepared, nothing planned
        SPWK.own(8); SPWK.bare(8, {ground = FieldGroundType.NONE}); SPWK.plan(8, 2, "CANOLA")  -- not prepared, planned
        SPWK.bare(6); SPWK.plan(6, 3, "CANOLA")                                   -- only next year's plan
    """)
    got = [lua.eval(f"SPWK.needs({i})") for i in (1, 2, 3, 4, 8, 6)]
    check(got[0] == "sow:80=CANOLA", "WORK-013 a planned crop that can be sown this month: Sow <crop>", got[0])
    check(got[1] == "", "WORK-013 a planned crop that can't be sown this month: no sowing job", got[1])
    check(got[2] == "sow:50" and got[5] == "sow:50", "WORK-013 nothing planned for this year: Sow", f"{got[2]} / {got[5]}")
    check(got[3] == "cultivate:40,sow:35" and got[4] == "sow:70=CANOLA,cultivate:40",
          "WORK-013 ground that isn't prepared also needs Cultivate", f"{got[3]} / {got[4]}")
    check(lua.eval("FOFields.needText({key = 'sow', crop = FOCrops.byName('CANOLA')})") == WT("work_sowCrop", "Canola")
          and lua.eval("FOFields.needText({key = 'sow'})") == WT("work_sow"), "WORK-013 the job reads Sow <crop> / Sow")

    # WORK-014: lime, plow, stones
    lua.execute("SPWK.baseline()")
    lua.execute("""
        SPWK.set(1, {growth = 5, lime = 0}); SPWK.set(2, {growth = 7, lime = 0})
        SPWK.bare(3, {plow = 0}); SPWK.set(4, {growth = 9, plow = 0}); SPWK.own(8); SPWK.set(8, {growth = 8, plow = 0}); SPWK.set(6, {growth = 5, plow = 0})
    """)
    got = [lua.eval(f"SPWK.needs({i})") for i in (1, 2, 3, 4, 8, 6)]
    check(got[0] == "lime:45" and got[1] == "harvest:90", "WORK-014 Lime when the soil needs it, not while the crop is ready",
          f"{got[0]} / {got[1]}")
    check(got[2] == "sow:50,plow:35" and got[3] == "cultivate:45,plow:35" and got[4] == "clear:60,plow:35" and got[5] == "",
          "WORK-014 Plow on bare, harvested or withered fields when the savegame asks for plowing", " / ".join(got[2:]))
    lua.execute("g_currentMission.missionInfo.plowingRequiredEnabled = false")
    off = lua.eval("SPWK.needs(3)")
    lua.execute("g_currentMission.missionInfo.plowingRequiredEnabled = true")
    check(off == "sow:50", "WORK-014 no Plow when the savegame doesn't ask for plowing", off)
    lua.execute("SPWK.bare(1, {stones = 1}); SPWK.set(2, {growth = 2, stones = 1}); SPWK.set(3, {growth = 3, stones = 1})")
    got = [lua.eval(f"SPWK.needs({i})") for i in range(1, 4)]
    check(got == ["sow:50,stones:30", "stones:30", ""],
          "WORK-014 Collect stones on a bare field or a crop under 30 %", " / ".join(got))

    # WORK-015: urgency through the Work list's badge
    lua.execute("SPWK.baseline()")
    lua.execute("""
        SPWK.set(1, {growth = 7}); SPWK.set(2, {fruit = SUGARBEET.index, growth = 7}); SPWK.bare(3); SPWK.plan(3, 2, "CANOLA")
        SPWK.bare(4, {ground = FieldGroundType.NONE}); SPWK.plan(4, 2, "CANOLA")
        SPWK.own(8); SPWK.set(8, {growth = 4, weed = 1, spray = 1}); SPWK.set(6, {growth = 8})
    """)
    urg_fn = lua.eval("""function()
        local view = SPWK.build("list")
        local out = {}
        for _, row in ipairs(view.rows) do out[row.key] = row.cells.urgency.text end
        return out
    end""")
    urg = urg_fn()
    U, S = WT("wrk_urgent"), WT("wrk_soon")
    want = {"f1_harvest": U, "f2_topping": U, "f3_sow": U, "f4_sow": S, "f8_weed": S, "f8_fertilize": S, "f6_clear": S,
            "f4_cultivate": WT("wrk_later")}
    bad = [f"{k}={urg[k]}" for k, v in want.items() if urg[k] != v]
    check(not bad, "WORK-015 harvest, topping and sowing on prepared ground urgent; weed, clear, fertilize, sowing on "
          "unprepared ground soon; the rest later", ", ".join(bad))
    lua.execute("SPWK.set(3, {growth = 5, lime = 0}); SPWK.bare(1, {stones = 1})")
    urg = urg_fn()
    later = [f"{k}={urg[k]}" for k in ("f1_sow", "f1_stones", "f3_lime") if urg[k] != WT("wrk_later")]
    check(not later, "WORK-015 sowing without a plan, stones and lime are later", ", ".join(later))

    # WORK-016: a reason for every job, and the rule that changed it
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.set(1, {growth = 7}); SPWK.set(2, {growth = 4, spray = 0, weed = 1, lime = 0}); SPWK.bare(3, {stones = 1, plow = 0})")
    out = lua.eval("""(function()
        FOData.invalidate()
        local empty, n = 0, 0
        for _, j in ipairs(FOViewWork.getJobs(true)) do
            n = n + 1
            if FOFields.needWhy(j.info, j.need) == "" then empty = empty + 1 end
        end
        local f2 = FOFields.byId(2)
        local fert
        for _, need in ipairs(f2.needs) do if need.key == "fertilize" then fert = need end end
        local plain = FOFields.needWhy(f2, fert)
        FOSettings.set("workFertBelow", 2)
        local changed = FOFields.needWhy(f2, fert)
        FOSettings.set("workFertBelow", 99)
        local f1 = FOFields.byId(1)
        local h0 = FOFields.needWhy(f1, f1.needs[1])
        FOSettings.set("workHarvestPriority", "late")
        local h1 = FOFields.needWhy(f1, f1.needs[1])
        FOSettings.set("workHarvestPriority", "normal")
        return {n = n, empty = empty, plain = plain, changed = changed, h0 = h0, h1 = h1}
    end)()""")
    fert_rule = WT("wrk_whyFertRule", WT("wrk_ruleBelow", 2), lua.eval("FarmOps.formatPercent(0.9)"))
    check(out.n >= 6 and out.empty == 0, "WORK-016 every job has a reason", f"{out.n} jobs, {out.empty} without")
    check(out.plain == WT("why_fertilize", 0, 2) and out.changed == WT("why_fertilize", 0, 2) + " " + fert_rule,
          "WORK-016 a changed Fertilize rule is named in the reason", out.changed)
    check(out.h0 == WT("why_harvest", "Wheat") and out.h1 == out.h0 + " " + WT("wrk_whyHarvestRule", WT("wrk_prio_late")),
          "WORK-016 a changed Harvest priority is named in the reason", out.h1)

    # WORK-017: the side menu badge
    lua.execute("SPWK.baseline()")
    out = lua.eval("""(function()
        local badge = FarmOps.getModule("work").badge
        FOData.invalidate()
        local b0 = badge()
        SPWK.set(1, {growth = 7}); SPWK.set(2, {growth = 7})
        local b2 = badge()
        SPWK.set(3, {growth = 4, weed = 1})               -- a soon job: not counted
        local b3 = badge()
        FOTreatments.change(1, "harvest", {status = "done"})
        FOData.invalidate()
        local b4 = badge()
        return {b0 = b0, b2 = b2, b3 = b3, b4 = b4}
    end)()""")
    check(out.b2 == out.b0 + 2 and out.b3 == out.b2 and out.b4 == out.b2 - 1,
          "WORK-017 the side menu badge counts the urgent jobs that aren't done", f"{out.b0} {out.b2} {out.b3} {out.b4}")

    # WORK-018: the last month to sow a planned crop
    lua.execute("SPWK.baseline()")
    out = lua.eval("""(function()
        SPWK.bare(3); SPWK.plan(3, 2, "CANOLA")         -- canola: August and September
        local function find()
            FOData.invalidate()
            for _, a in ipairs(FOData.getAlerts()) do
                if string.find(a.key, "field_sowLast_3_", 1, true) == 1 then return a end
            end
        end
        local aug = find()
        g_currentMission.environment.currentPeriod = 7
        local sep = find()
        g_currentMission.environment.currentPeriod = 6
        SPWK.plan(3, 2, nil)
        local none = find()
        return {aug = aug ~= nil, sep = sep ~= nil and (sep.module .. "/" .. sep.tab .. "/" .. sep.rowKey .. "/" .. sep.severity) or "",
                warn = FOData.SEVERITY_WARN, none = none ~= nil}
    end)()""")
    check(not out.aug and out.sep == f"work/list/f3_sow/{out.warn}" and not out.none,
          "WORK-018 in the last sowing month of a planned crop a warning opens the Work list at the sowing job",
          f"aug={out.aug} sep={out.sep} none={out.none}")


_wk_run("WORK jobs", _wk_jobs)


def _wk_thresholds():
    # the growth limits right at their edges: FOFields.computeNeeds on a copy of a growing field's state with the
    # growth fraction set just under and just over each limit (the fake crops' stages are too coarse for this)
    lua.execute("SPWK.baseline()")
    out = lua.eval("""(function()
        SPWK.set(1, {growth = 4})
        local base = FOFields.byId(1)
        local function needs(fraction, extra)
            local info = SPWK.copy(base)
            info.crop = base.crop
            info.growthKind, info.growthFraction = "growing", fraction
            info.hasWeeds, info.needsRolling, info.hasStones, info.needsLime, info.needsPlow = false, false, false, false, false
            info.spray = info.sprayMax
            for k, v in pairs(extra) do info[k] = v end
            local keys = {}
            for _, n in ipairs(FOFields.computeNeeds(info)) do keys[#keys + 1] = n.key end
            return table.concat(keys, "+")
        end
        local r = {}
        r.weed = needs(0.59, {hasWeeds = true}) .. "/" .. needs(0.61, {hasWeeds = true})
        r.roll = needs(0.34, {needsRolling = true}) .. "/" .. needs(0.36, {needsRolling = true})
        r.stones = needs(0.29, {hasStones = true}) .. "/" .. needs(0.31, {hasStones = true})
        r.fert = needs(0.89, {spray = 0}) .. "/" .. needs(0.91, {spray = 0})
        return r
    end)()""")
    check(out.weed == "weed/", "WORK-012 Weed only under 60 % grown (59 % yes, 61 % no)", out.weed)
    check(out.roll == "roll/", "WORK-012 Roll only under 35 % grown (34 % yes, 36 % no)", out.roll)
    check(out.fert == "fertilize/", "WORK-012 Fertilize only under the rule's growth (default 90 %: 89 % yes, 91 % no)", out.fert)
    check(out.stones == "stones/", "WORK-014 Collect stones only while the crop is under 30 % grown (29 % yes, 31 % no)", out.stones)


_wk_run("WORK growth limits", _wk_thresholds)

lua.execute(r"""
-- one job of every kind on the own fields (field 5 is merged into 4; field 6's state also shows on the own drawn
-- meadow beside it; fields 7 and 8 are made own for this)
function SPWK.mix()
    SPWK.baseline()
    SPWK.own(7); SPWK.own(8)
    SPWK.set(1, {growth = 7})                                            -- harvest (urgent)
    SPWK.set(2, {fruit = SUGARBEET.index, growth = 7})                    -- topping (urgent)
    SPWK.bare(3, {stones = 1})                                           -- sow (no plan), stones
    SPWK.set(4, {growth = 9, plow = 0})                                  -- cultivate, plow
    SPWK.set(8, {growth = 3, spray = 0, weed = 1, roller = 1, lime = 0}) -- weed, fertilize, lime, roll
    SPWK.set(6, {fruit = GRASS.index, growth = 4, ground = FieldGroundType.GRASS})   -- mow
    SPWK.set(7, {growth = 8})                                            -- clear
    FOData.invalidate()
end
function SPWK.job(key)
    FOData.invalidate()
    for _, j in ipairs(FOViewWork.getJobs(true)) do
        if j.key == key then return j end
    end
end
function SPWK.screenState(tabId)
    local s = FOScreen.instance
    return s:getTabState(FarmOps.getModule("work"), SPWK.tab(tabId))
end
""")


# ---------------------------------------------------------------------------------------------------------------------
# Work list (WORK-020 to WORK-025)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_list():
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local view = SPWK.build("list", {})
        local cols = {}
        for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
        local prio, n = {}, 0
        for _, j in ipairs(FOViewWork.getJobs(true)) do prio[j.key] = j.priority n = n + 1 end
        -- the order the window shows
        SPWK.screenState("list").group = 1
        SPWK.screenState("list").sortKey = nil
        local order = SPWK.shown("work", "list")
        local sorted, last = true, 1000
        for key in string.gmatch(order, "[^,]+") do
            if prio[key] == nil or prio[key] > last then sorted = false end
            last = prio[key] or last
        end
        local r1 = SPWK.row(view, "f1_harvest")
        local cells = r1 ~= nil and table.concat({SPWK.text(r1.cells.urgency), r1.cells.work, r1.cells.field, SPWK.text(r1.cells.crop),
            r1.cells.area, SPWK.text(r1.cells.plan)}, "|") or "-"
        return {cols = table.concat(cols, ","), rows = #view.rows, jobs = n, sorted = sorted, order = order, cells = cells,
                why = r1 ~= nil and SPWK.text(r1.cells.why) or "", time = r1 ~= nil and SPWK.text(r1.cells.time) or ""}
    end)()""")
    check(out.cols == "urgency,work,field,crop,area,time,plan,why" and out.rows == out.jobs and out.rows >= 12,
          "WORK-020 one row per job with urgency, work, field, crop, area, time, plan status and reason",
          f"{out.cols} rows={out.rows} jobs={out.jobs}")
    want_cells = "|".join([WT("wrk_urgent"), WT("work_harvest"), lua.eval("FOFields.displayName(FOFields.byId(1))"), "Wheat",
                           lua.eval("FarmOps.formatArea(FOFields.byId(1).areaHa, 1)"), WT("wrk_status_open")])
    check(out.cells == want_cells and out.why == WT("why_harvest", "Wheat") and out.time != "",
          "WORK-020 a job's row", f"{out.cells} | {out.why} | {out.time}")
    check(out.sorted, "WORK-020 the most urgent jobs come first", out.order)
    out = lua.eval("""(function()
        FOTreatments.change(1, "harvest", {status = "done"})
        FOTreatments.change(4, "plow", {status = "skipped"})
        local view = SPWK.build("list", {})
        local r1, r4 = SPWK.row(view, "f1_harvest"), SPWK.row(view, "f4_plow")
        local other = SPWK.row(view, "f2_topping")
        return {dim = r1 ~= nil and r1.dim == true, other = other ~= nil and other.dim == true, skipped = r4 ~= nil,
                plan = r1 ~= nil and SPWK.text(r1.cells.plan) or ""}
    end)()""")
    check(out.dim and not out.other and out.plan == WT("wrk_status_done"), "WORK-020 done jobs are dimmed",
          f"{out.dim} {out.other} {out.plan}")
    check(not out.skipped, "WORK-020 skipped jobs are left out of the Work list")

    # WORK-021: Extra 2 filters
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local groups = {}
        local state = {}
        for i = 1, 6 do
            local view, c = SPWK.build("list", state)
            local kinds = {}
            for _, row in ipairs(view.rows) do
                local k = string.match(row.key, "_(%a+)$")
                kinds[k] = true
            end
            local list = {}
            for k in pairs(kinds) do list[#list + 1] = k end
            table.sort(list)
            groups[i] = view.tabAction.text .. "=" .. table.concat(list, " ")
            view.tabAction.run(c)
        end
        return table.concat(groups, ";")
    end)()""")
    want = ";".join([
        WT("ui_filter", WT("wrk_group_all")) + "=clear cultivate fertilize harvest lime mow plow roll sow stones topping weed",
        WT("ui_filter", WT("wrk_group_harvest")) + "=harvest mow topping",
        WT("ui_filter", WT("wrk_group_sow")) + "=sow",
        WT("ui_filter", WT("wrk_group_care")) + "=fertilize lime roll weed",
        WT("ui_filter", WT("wrk_group_soil")) + "=clear cultivate plow stones",
        WT("ui_filter", WT("wrk_group_all")) + "=clear cultivate fertilize harvest lime mow plow roll sow stones topping weed"])
    check(out == want, "WORK-021 Extra 2 filters: all work, harvest, sowing, crop care, soil work", out)

    # WORK-022: tiles
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local function tiles(state)
            local view = SPWK.build("list", state)
            local jobs = FOViewWork.getJobs()
            local urgent, ha, sow, hours = 0, 0, 0, 0
            local shown = {}
            for _, row in ipairs(view.rows) do shown[row.key] = true end
            for _, j in ipairs(jobs) do
                if j.priority >= 80 then urgent = urgent + 1 end
                if j.need.key == "harvest" or j.need.key == "mow" or j.need.key == "topping" then ha = ha + j.info.areaHa end
                if j.need.key == "sow" then sow = sow + 1 end
                local est = FOTreatments.estimate(j)
                if shown[j.key] and est ~= nil and j.status ~= "done" then hours = hours + est.hours end
            end
            local k = view.kpis
            return {n = #jobs, urgent = urgent, ha = ha, sow = sow, hours = hours,
                    got = {k[1].value, k[2].value, k[3].value, k[4].value, k[5].value}}
        end
        local all = tiles({})
        local fmt = function(t) return {tostring(t.n), tostring(t.urgent), FarmOps.formatArea(t.ha, 1), tostring(t.sow), FarmOps.formatHours(t.hours)} end
        local want = fmt(all)
        local ok = true
        for i = 1, 5 do if want[i] ~= all.got[i] then ok = false end end
        -- known numbers: harvest (1), topping (2), mow (field 6 and the meadow beside it) are urgent
        local meadow = 0
        for _, info in ipairs(FOFields.getOwn()) do if info.isCustom then meadow = info.areaHa end end
        local ha = FOFields.byId(1).areaHa + FOFields.byId(2).areaHa + FOFields.byId(6).areaHa + meadow
        local known = all.urgent == 4 and math.abs(all.ha - ha) < 0.01 and all.sow == 1 and all.hours > 0
        -- a job marked done leaves the hours; the harvest filter counts only its own jobs' hours
        local before = all.hours
        local est = FOTreatments.estimate(SPWK.job("f1_harvest"))
        FOTreatments.change(1, "harvest", {status = "done"})
        local done = tiles({})
        local harvestOnly = tiles({group = 2})
        return {ok = ok, known = known, got = table.concat(all.got, "/"), want = table.concat(want, "/"),
                drop = est ~= nil and math.abs((before - done.hours) - est.hours) < 0.001,
                doneTile = done.got[5] == FarmOps.formatHours(done.hours),
                filtered = harvestOnly.got[5] == FarmOps.formatHours(harvestOnly.hours) and harvestOnly.hours < done.hours
                    and harvestOnly.got[1] == done.got[1]}
    end)()""")
    check(out.ok and out.known, "WORK-022 tiles: jobs, urgent jobs, hectares to harvest, fields to sow, hours", f"{out.got} vs {out.want}")
    check(out.drop and out.doneTile and out.filtered, "WORK-022 the hours count only the listed jobs that aren't done",
          f"drop={out.drop} tile={out.doneTile} filtered={out.filtered}")

    # WORK-023 / 024 / 025: the job's card, its buttons, Mark done / Reopen
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local view, c = SPWK.build("list", {})
        local row = SPWK.row(view, "f3_sow")
        local d = view.detail(row, c)
        local r = {title = d.title, l1 = d.lines[1].label, l2 = d.lines[2].label, l2v = d.lines[2].value, notes = d.notes,
                   actions = SPWK.actions(d), n = #d.lines}
        d.actions[2].run(row, c)
        d.actions[3].run(row, c)
        r.opened = table.concat(c.opened, ";")
        -- Mark done, then Reopen
        local ok = d.actions[1].run(row, c)
        r.status1 = FOTreatments.statusOf(3, "sow")
        local entry = FOTreatments.forJob(3, "sow")
        r.by = entry ~= nil and entry.by or ""
        view = SPWK.build("list", {})
        row = SPWK.row(view, "f3_sow")
        d = view.detail(row, SPWK.lastCtx)
        r.actions2 = SPWK.actions(d)
        r.dim = row.dim == true
        d.actions[1].run(row, SPWK.lastCtx)
        r.status2 = FOTreatments.statusOf(3, "sow")
        r.entries = #FOTreatments.list()
        r.toasts = table.concat(c.toasts, ";")
        return r
    end)()""")
    name3 = lua.eval("FOFields.displayName(FOFields.byId(3))")
    check(out.title == WT("work_sow") + "  ·  " + name3 and out.l1 == WT("wrk_timeNeeded") and out.l2 == WT("wrk_planStatus")
          and out.l2v == WT("wrk_status_open") and out.notes == WT("wrk_why") + " " + WT("why_sowFree") and out.n <= 13,
          "WORK-023 the card: '<work> · <field>', time needed and plan status on top, the reason in its notes",
          f"{out.title} | {out.l1} | {out.l2}={out.l2v} | {out.notes}")
    check(out.actions == "|".join([WT("wrk_markDone"), WT("wrk_toPlan"), WT("ui_showOnMap")])
          and out.actions2.startswith(WT("wrk_reopen") + "|"),
          "WORK-024 the card's buttons: Mark done (Reopen when done), Plan it, Show on map", f"{out.actions} / {out.actions2}")
    check(out.opened == "work/plan/f3_sow;map/crops/3", "WORK-024 Plan it opens the Treatment plan at the job, Show on map the map",
          out.opened)
    check(out.status1 == "done" and out.by == "Player One" and out.dim and out.status2 == "open" and out.entries == 0
          and out.toasts == "", "WORK-025 Mark done marks the job done in the farm's plan; Reopen takes the mark away",
          f"{out.status1} {out.by} {out.dim} {out.status2} {out.entries} {out.toasts}")


_wk_run("WORK list", _wk_list)

lua.execute(r"""
-- more own fields for the card limits (13 lines): far away from the others, removed again by SPWK.removeFields
SPWK.extra = {}
function SPWK.addFields(n, def)
    for k = 1, n do
        local id = 100 + k
        local x, z = 1200 + k * 200, 1500
        local f = {id = id, name = tostring(id), areaHa = 1, posX = x, posZ = z, farmland = {id = id, price = 60000, areaInHa = 1.3}}
        function f:getId() return self.id end
        function f:getName() return self.name end
        function f:getAreaHa() return self.areaHa end
        function f:getCenterOfFieldWorldPosition() return self.posX, self.posZ end
        function f:getPolygonPoints() return {{x = x - 50, z = z - 50}, {x = x + 50, z = z - 50}, {x = x + 50, z = z + 50}} end
        table.insert(fields, f)
        SPWK.extra[#SPWK.extra + 1] = f
        farmlandOwners[id] = 1
        local d = SPWK.quiet()
        for key, v in pairs(def or {}) do d[key] = v end
        fieldDefs[id] = d
    end
    FOData.invalidate()
end
function SPWK.removeFields()
    for _, f in ipairs(SPWK.extra) do
        for i = #fields, 1, -1 do
            if fields[i] == f then table.remove(fields, i) end
        end
        farmlandOwners[f.id] = nil
        fieldDefs[f.id] = nil
    end
    SPWK.extra = {}
    FOData.invalidate()
end
function SPWK.vehicle(name)
    for _, e in ipairs(FOFleet.getAll()) do
        if string.find(e.name, name, 1, true) then return e.vehicle end
    end
end
""")


# ---------------------------------------------------------------------------------------------------------------------
# Work time (WORK-030 to WORK-033)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_time():
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local function est(key)
            FOData.invalidate()
            return FOTreatments.estimate(SPWK.job(key))
        end
        local eff = FOFleet.efficiency()
        local c = est("f4_cultivate")
        local h = est("f1_harvest")
        local area4, area1 = FOFields.byId(4).areaHa, FOFields.byId(1).areaHa
        local r = {
            cult = c ~= nil and c.width == 4 and c.speed == 15 and math.abs(c.hours - area4 / (4 * 15 * eff / 10)) < 1e-6
                and c.name == "Fendt 942 Vario + Lemken Karat 12",
            harv = h ~= nil and h.width == 13.8 and h.speed == 10 and math.abs(h.hours - area1 / (13.8 * 10 * eff / 10)) < 1e-6
                and h.name == "CLAAS Lexion 8900 + CLAAS Convio 1380",
        }
        -- a slower field rate setting: the same machines take longer
        FOSettings.set("machJobEfficiency", 0.6)
        local slow = est("f4_cultivate")
        FOSettings.set("machJobEfficiency", eff)
        r.slow = slow ~= nil and c ~= nil and math.abs(slow.hours - c.hours * eff / 0.6) < 1e-6
        r.cultText = c ~= nil and string.format("%.4f", c.hours) or "-"
        return r
    end)()""")
    check(out.cult, "WORK-030 a job's time comes from the implement and tractor set's working width and speed", out.cultText)
    check(out.harv, "WORK-030 a harvest takes the combine with its header (header width, the slower speed)")
    check(out.slow, "WORK-030 the time follows the machines' field rate")

    # WORK-031: seeders without the seed, headers for other crops
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        SPWK.plan(3, 2, "CANOLA")
        local seeder, header = SPWK.vehicle("Spirit 600S"), SPWK.vehicle("Convio 1380")
        local function est(key)
            FOData.invalidate()
            local e, why = FOTreatments.estimate(SPWK.job(key))
            return e ~= nil and "ok" or tostring(why)
        end
        local r = {}
        r.sowAny = est("f3_sow")
        seeder.spec_sowingMachine = {seeds = {WHEAT.index}, seedFillType = SPWK.ft}
        r.sowOther = est("f3_sow")
        seeder.spec_sowingMachine = {seeds = {WHEAT.index, CANOLA.index}}
        r.sowThis = est("f3_sow")
        header.spec_cutter = {fruitTypeIndices = {CANOLA.index}}
        r.cutOther = est("f1_harvest")
        header.spec_cutter = {fruitTypeIndices = {WHEAT.index}}
        r.cutThis = est("f1_harvest")
        return r
    end)()""")
    check(out.sowAny == "ok" and out.sowThis == "ok" and out.sowOther == WT("wrk_noMachine", WT("wrk_tool_sowingMachine")),
          "WORK-031 a seeder without the job's seed is left out", f"{out.sowAny} / {out.sowOther} / {out.sowThis}")
    check(out.cutThis == "ok" and out.cutOther == WT("wrk_noMachine", WT("wrk_tool_cutter")),
          "WORK-031 a header for other crops is left out", f"{out.cutOther} / {out.cutThis}")
    lua.execute("SPWK.restore(); SPWK.save()")

    # WORK-032 / 033: no fitting machine; a set that isn't free
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local view, c = SPWK.build("list", {})
        local function card(key)
            local row = SPWK.row(view, key)
            local d = view.detail(row, c)
            return row, d.lines[1]
        end
        local stonesRow, stonesLine = card("f3_stones")
        local cultRow, cultLine = card("f4_cultivate")
        local sowRow, sowLine = card("f3_sow")
        local cult = FOTreatments.estimate(SPWK.job("f4_cultivate"))
        local r = {stonesCell = SPWK.cell(stonesRow.cells.time), stonesLine = stonesLine.value, cultFree = tostring(cult.free),
                   cultColor = cultLine.color, sowColor = sowLine.color,
                   cultValue = cultLine.value == FarmOps.text("wrk_timeValue", FarmOps.formatHours(cult.hours), cult.name,
                       FarmOps.formatNumber(cult.width, 1), FarmOps.formatNumber(cult.speed, 0))}
        -- the driver leaves the Fendt: the set is free now
        SPWK.vehicle("942 Vario").spec_enterable.isControlled = false
        FOFleet.capCache = setmetatable({}, {__mode = "k"})
        view, c = SPWK.build("list", {})
        local _, again = card("f4_cultivate")
        r.after = again.color
        return r
    end)()""")
    check(out.stonesCell == "-|faint" and out.stonesLine == WT("wrk_noMachine", WT("wrk_tool_stonePicker")),
          "WORK-032 without a fitting machine the time is '-' and the card names the machine that is missing",
          f"{out.stonesCell} / {out.stonesLine}")
    check(out.cultFree == "false" and out.cultColor == "warn" and out.sowColor == "info" and out.after == "info" and out.cultValue,
          "WORK-033 the time is in the warning color while the machine set isn't free",
          f"free={out.cultFree} {out.cultColor} {out.sowColor} after={out.after} value={out.cultValue}")
    lua.execute("SPWK.restore(); SPWK.save()")


_wk_run("WORK time", _wk_time)


# ---------------------------------------------------------------------------------------------------------------------
# By work (WORK-040 to WORK-042)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_bytype():
    lua.execute("SPWK.mix()")
    lua.execute('SPWK.bare(7); SPWK.plan(7, 2, "CANOLA")')  # a second, urgent sowing job beside field 3's later one
    out = lua.eval("""(function()
        local view = SPWK.build("bytype", {})
        local jobs = FOViewWork.getJobs()
        local kinds, hours = {}, 0
        for _, j in ipairs(jobs) do
            kinds[j.need.key] = true
            local e = FOTreatments.estimate(j)
            if e ~= nil then hours = hours + e.hours end
        end
        local sow = SPWK.row(view, "sow")
        local mow = SPWK.row(view, "mow")
        local weed = SPWK.row(view, "weed")
        local mowHa = 0
        local mowHours = 0
        for _, j in ipairs(jobs) do
            if j.need.key == "mow" then
                mowHa = mowHa + j.info.areaHa
                mowHours = mowHours + FOTreatments.estimate(j).hours
            end
        end
        return {rows = #view.rows, kinds = FarmOps.count(kinds),
                sow = sow ~= nil and (SPWK.text(sow.cells.urgency) .. "|" .. sow.cells.fields) or "-",
                mow = mow ~= nil and (mow.cells.fields .. "|" .. mow.cells.area .. "|" .. SPWK.text(mow.cells.hours)) or "-",
                mowWant = "2|" .. FarmOps.formatArea(mowHa, 1) .. "|" .. FarmOps.formatHours(mowHours),
                weed = weed ~= nil and SPWK.cell(weed.cells.hours) or "-",
                kpis = view.kpis[1].value .. "|" .. view.kpis[2].value .. "|" .. view.kpis[3].value,
                kpisWant = tostring(FarmOps.count(kinds)) .. "|" .. FarmOps.formatHours(hours) .. "|6"}
    end)()""")
    check(out.rows == out.kinds and out.rows == 11, "WORK-040 one row per kind of work", f"{out.rows} rows, {out.kinds} kinds")
    check(out.sow == WT("wrk_urgent") + "|2" and out.mow == out.mowWant,
          "WORK-040 a kind's row: its most urgent job's urgency, fields, hectares, hours", f"{out.sow} / {out.mow} vs {out.mowWant}")
    check(out.weed == "-|faint", "WORK-040 the hours are '-' when no job of the kind has an estimate", out.weed)
    check(out.kpis == out.kpisWant, "WORK-041 tiles: kinds of work, hours of all jobs, the six own machines that do field work",
          f"{out.kpis} vs {out.kpisWant}")

    # six field names at most; a card of at most 13 fields; Show these jobs
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.addFields(14, {lime = 0})")
    out = lua.eval("""(function()
        local view, c = SPWK.build("bytype", {})
        local row = SPWK.row(view, "lime")
        local jobs = {}
        for _, j in ipairs(FOViewWork.getJobs()) do if j.need.key == "lime" then jobs[#jobs + 1] = j end end
        local names = {}
        for i = 1, 6 do names[i] = jobs[i].info.name end
        local d = view.detail(row, c)
        local first = d.lines[1]
        local e = FOTreatments.estimate(jobs[1])
        local want = (jobs[1].info.crop ~= nil and jobs[1].info.crop.title or "-") .. "  ·  " .. FarmOps.formatArea(jobs[1].info.areaHa, 1)
            .. (e ~= nil and ("  ·  " .. FarmOps.formatHours(e.hours)) or "")
        local r = {n = #jobs, list = SPWK.text(row.cells.list), want = table.concat(names, ", ") .. " ...", lines = #d.lines,
                   line = first.label == FOFields.displayName(jobs[1].info) and first.value == want, firstValue = first.value}
        d.actions[1].run(row, c)
        r.opened = table.concat(c.opened, ";")
        r.pending = tostring(FOViewWork.pendingGroup)
        local listState = {}
        SPWK.build("list", listState)
        r.group = listState.group
        r.after = tostring(FOViewWork.pendingGroup)
        r.action = d.actions[1].text
        return r
    end)()""")
    lua.execute("SPWK.removeFields()")
    check(out.n >= 14 and out.list == out.want, "WORK-040 up to six field names, then '...'", f"{out.list} vs {out.want}")
    # at the edge: six jobs show six names and no "...", seven show six names and "..."
    edge = []
    for n in (6, 7):
        lua.execute("SPWK.baseline()")
        lua.execute(f"SPWK.addFields({n}, {{lime = 0}})")
        edge.append(lua.eval("""(function()
            local view = SPWK.build("bytype", {})
            local text = SPWK.text(SPWK.row(view, "lime").cells.list)
            local names = 0
            for _ in string.gmatch(text, "[^,]+") do names = names + 1 end
            return names .. (string.find(text, "...", 1, true) and "+more" or "")
        end)()"""))
        lua.execute("SPWK.removeFields()")
    check(edge == ["6", "6+more"], "WORK-040 six jobs: six names; seven jobs: six names and '...'", str(edge))
    check(out.lines == 13 and out.line, "WORK-042 a kind's card lists up to 13 fields with crop, area and hours",
          f"{out.lines} lines, {out.firstValue}")
    check(out.action == WT("wrk_showJobs") and out.opened == "work/list/nil" and out.pending == "care" and out.group == 4
          and out.after == "nil", "WORK-042 Show these jobs opens the Work list filtered to the kind's group",
          f"{out.opened} {out.pending} {out.group} {out.after}")


_wk_run("WORK by work", _wk_bytype)


# ---------------------------------------------------------------------------------------------------------------------
# Schedule (WORK-050 to WORK-056)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_schedule():
    lua.execute("SPWK.baseline()")
    out = lua.eval("""(function()
        SPWK.set(1, {growth = 4})                              -- growing wheat
        SPWK.set(2, {growth = 7})                              -- ready wheat
        SPWK.set(4, {growth = 9})                              -- harvested: no harvest
        SPWK.bare(3); SPWK.plan(3, 2, "CANOLA")                -- bare, this year's canola: August
        SPWK.plan(1, 3, "WHEAT")                               -- growing, next year's wheat: September
        SPWK.bare(6); SPWK.plan(6, 3, "BARLEY")                -- bare, only next year's plan: not shown
        FOTreatments.change(2, "lime", {status = "planned", month = 8, targetYear = 2, assignee = "Hans"})
        FOTreatments.change(1, "weed", {status = "done", month = 6, targetYear = 2})
        local view, c = SPWK.build("schedule", {})
        local r = {rows = #view.rows}
        local periods = {}
        for i, row in ipairs(view.rows) do periods[i] = row.key .. "=" .. SPWK.text(row.cells.month) end
        r.periods = table.concat(periods, ";")
        local wheat = FOCrops.byName("WHEAT")
        local first = FOCrops.monthsUntil(FOCrops.getHarvest(wheat), 6)
        r.first = first
        local hrow = view.rows[first + 1]
        r.harvest = SPWK.text(hrow.cells.harvest)
        r.ha = hrow.cells.ha
        r.haWant = FarmOps.formatArea(FOFields.byId(1).areaHa + FOFields.byId(2).areaHa, 1)
        local harvestCount = 0
        for _, row in ipairs(view.rows) do
            local t = SPWK.text(row.cells.harvest)
            if t ~= "-" then harvestCount = harvestCount + 1 end
        end
        r.harvestRows = harvestCount
        r.sow1 = SPWK.text(view.rows[1].cells.sow)
        r.sow2 = SPWK.text(view.rows[2].cells.sow)
        local barley = false
        for _, row in ipairs(view.rows) do
            if string.find(SPWK.text(row.cells.sow), "Barley", 1, true) then barley = true end
        end
        r.barley = barley
        r.planned3 = SPWK.text(view.rows[3].cells.planned)
        local plannedRows = 0
        for _, row in ipairs(view.rows) do if SPWK.text(row.cells.planned) ~= "-" then plannedRows = plannedRows + 1 end end
        r.plannedRows = plannedRows
        r.kpis = SPWK.kpis(view)
        local k = view.kpis
        r.k = {k[1].value, k[1].sub, k[2].value, k[2].sub, k[3].value, k[4].value, k[5].value, k[5].sub}
        -- cards
        local d1 = view.detail(view.rows[1], c)
        r.card1 = SPWK.lines(d1)
        r.card1Title = d1.title .. "|" .. d1.sub
        r.card1Actions = SPWK.actions(d1)
        d1.actions[1].run(view.rows[1], c)
        d1.actions[2].run(view.rows[1], c)
        r.opened = table.concat(c.opened, ";")
        local empty
        for i, row in ipairs(view.rows) do
            if SPWK.text(row.cells.harvest) == "-" and SPWK.text(row.cells.sow) == "-" and SPWK.text(row.cells.planned) == "-" then
                empty = view.detail(row, c)
                break
            end
        end
        r.empty = empty ~= nil and SPWK.lines(empty) or "?"
        return r
    end)()""")
    periods = out.periods.split(";")
    want = [f"m{i + 1}=" + lua.eval(f"FarmOps.periodName({(6 - 1 + i) % 12 + 1})") + ("  (" + WT("ui_now") + ")" if i == 0 else "")
            for i in range(12)]
    check(out.rows == 12 and periods == want, "WORK-050 one row per month for the next 12 months, this month first", out.periods)
    names12 = ", ".join(lua.eval(f"FOFields.byId({i}).name") for i in (1, 2))
    check(out.harvest == names12 and out.ha == out.haWant and out.harvestRows == 1,
          "WORK-051 growing and ready crops show in their first harvest month from now, with the hectares",
          f"month {out.first}: {out.harvest} {out.ha} vs {out.haWant}, rows {out.harvestRows}")
    name1, name3 = lua.eval("FOFields.byId(1).name"), lua.eval("FOFields.byId(3).name")
    check(out.sow1 == f"{name3} Canola" and out.sow2 == f"{name1} Wheat" and not out.barley,
          "WORK-056 the crop planned next shows in its first sowing month (this year's on a bare field, next year's on a "
          "growing one)", f"{out.sow1} / {out.sow2} / barley={out.barley}")
    name2 = lua.eval("FOFields.byId(2).name")
    check(out.planned3 == f"{name2} " + WT("work_lime") and out.plannedRows == 1,
          "WORK-053 planned treatments with a month show in that month", f"{out.planned3} ({out.plannedRows} months)")
    k = list(out.k.values())
    want_k = [lua.eval("FarmOps.periodName(6)"), WT("ui_dayOf", 2, 3), "0", lua.eval("FarmOps.formatArea(0, 1)"), "1", "0",
              str(1 + (2 if out.first == 1 else 0)), lua.eval("FarmOps.periodName(7)")]
    check(k == want_k, "WORK-054 tiles: month and day, harvests and sowings this month, treatments planned this month, next month",
          f"{k} vs {want_k}")
    check(out.card1Title == lua.eval("FarmOps.periodName(6)") + "|" + WT("ui_thisMonth")
          and out.card1 == lua.eval("FOFields.displayName(FOFields.byId(3))") + "=" + WT("work_sowCrop", "Canola")
          and out.empty == WT("wrk_nothingDue") + "=", "WORK-055 a month's card lists its fields with the work, 'nothing due' when empty",
          f"{out.card1Title} | {out.card1} | {out.empty}")
    check(out.card1Actions == WT("module_plan") + "|" + WT("tab_work_plan") and out.opened == "plan/plan/nil;work/plan/nil",
          "WORK-055 the card opens Crop plan or the Treatment plan", f"{out.card1Actions} {out.opened}")

    # 13 lines at most
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.addFields(15, {growth = 4})")
    n = lua.eval("""(function()
        local view, c = SPWK.build("schedule", {})
        local first = FOCrops.monthsUntil(FOCrops.getHarvest(FOCrops.byName("WHEAT")), 6)
        return #view.detail(view.rows[first + 1], c).lines
    end)()""")
    lua.execute("SPWK.removeFields()")
    check(n == 13, "WORK-055 a month's card shows up to 13 lines", str(n))


_wk_run("WORK schedule", _wk_schedule)

# ---------------------------------------------------------------------------------------------------------------------
# Treatment plan (WORK-060 to WORK-072)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_plan():
    # WORK-060: a client's change goes to the server; the server keeps it for the farm and sends it to everybody
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local mi = g_currentMission.missionDynamicInfo
        mi.isMultiplayer = true
        g_currentMission.getIsServer = function() return false end
        sentToServer = {}
        local ok = FOTreatments.change(1, "harvest", {status = "planned", month = 7, targetYear = 2})
        local r = {ok = ok, sent = #sentToServer, local0 = #FOTreatments.list(1),
                   kind = sentToServer[1] ~= nil and sentToServer[1].record.kind or "-"}
        -- the server gets it from Player One (farm 1)
        g_currentMission.getIsServer = SPWK.saved.getIsServer
        streamReset()
        sentToServer[1]:writeStream(1, {})
        local e = FOSharedEvent.emptyNew()
        broadcasted = {}
        e:readStream(1, {getIsServer = function() return false end, userId = 1})
        FOData.invalidate()
        r.broadcast = #broadcasted
        r.farm1 = #FOTreatments.list(1)
        r.farm2 = #FOTreatments.list(2)
        local entry = FOTreatments.forJob(1, "harvest", 1)
        r.entry = entry ~= nil and (entry.status .. "/" .. entry.month) or "-"
        mi.isMultiplayer = SPWK.saved.mp
        return r
    end)()""")
    check(out.ok and out.sent == 1 and out.kind == "treatment" and out.local0 == 0,
          "WORK-060 on a client a plan change goes to the server", f"ok={out.ok} sent={out.sent} kind={out.kind} local={out.local0}")
    check(out.broadcast == 1 and out.farm1 == 1 and out.farm2 == 0 and out.entry == "planned/7",
          "WORK-060 the server keeps the plan for the farm and sends the change to every player",
          f"broadcast={out.broadcast} farm1={out.farm1} farm2={out.farm2} {out.entry}")

    # WORK-061: what the server takes
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local function put(data)
            local d = {fieldId = 1, work = "harvest", status = "planned", assignee = "", month = 0}
            for k, v in pairs(data) do d[k] = v end
            return FOShared.put(FOTreatments.KIND, nil, d) and "y" or "n"
        end
        local r = {}
        r.ok = put({})
        r.foreign = put({fieldId = 7})          -- farm 2's field (SPWK.mix made it own: give it back first)
        farmlandOwners[7] = 2
        FOData.invalidate()
        r.foreign = put({fieldId = 7})
        farmlandOwners[7] = 1
        FOData.invalidate()
        r.work = put({work = "dance"})
        r.status = put({status = "open"})
        r.done = put({status = "done"}) .. put({status = "skipped"})
        r.a60 = put({assignee = string.rep("a", 60)})
        r.a61 = put({assignee = string.rep("a", 61)})
        r.m = put({month = 0}) .. put({month = 12}) .. put({month = 13}) .. put({month = -1})
        return r
    end)()""")
    check(out.ok == "y" and out.foreign == "n", "WORK-061 the server takes plan entries only for the farm's own fields",
          f"{out.ok} {out.foreign}")
    check(out.work == "n", "WORK-061 the server refuses an unknown kind of work", out.work)
    check(out.status == "n" and out.done == "yy", "WORK-061 the status is planned, done or skipped", f"{out.status} {out.done}")
    check(out.a60 == "y" and out.a61 == "n", "WORK-061 an assignee of up to 60 characters", f"{out.a60} {out.a61}")
    check(out.m == "yynn", "WORK-061 a month of 0 to 12", out.m)

    # WORK-062: rows of the plan
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        FOTreatments.change(4, "plow", {status = "skipped"})
        FOTreatments.change(1, "weed", {status = "planned", month = 6, targetYear = 2})     -- field 1 has no weeds
        FOTreatments.change(2, "lime", {status = "done"})                                    -- field 2 needs no lime
        local view, c = SPWK.build("plan", {})
        local jobs = FOViewWork.getJobs(true)
        local missing = 0
        for _, j in ipairs(jobs) do if SPWK.row(view, j.key) == nil then missing = missing + 1 end end
        local weed, lime = SPWK.row(view, "f1_weed"), SPWK.row(view, "f2_lime")
        local d = view.detail(weed, c)
        local gone = false
        for _, l in ipairs(d.lines) do if l.value == FarmOps.text("wrk_notNeededNow") then gone = true end end
        return {rows = #view.rows, jobs = #jobs, missing = missing, skipped = SPWK.row(view, "f4_plow") ~= nil,
                weed = weed ~= nil and SPWK.text(weed.cells.note) or "-", lime = lime ~= nil and SPWK.text(lime.cells.note) or "-",
                card = gone and d.notes == FarmOps.text("wrk_goneNote")}
    end)()""")
    gone = WT("wrk_notNeededNow")
    check(out.missing == 0 and out.skipped and out.rows == out.jobs + 2,
          "WORK-062 the plan lists every job of the fields now, skipped ones too", f"rows={out.rows} jobs={out.jobs} missing={out.missing}")
    check(out.weed == gone and out.lime == gone and out.card,
          "WORK-062 entries whose need is gone show, marked 'no longer needed'", f"{out.weed} / {out.lime} / card={out.card}")

    # WORK-063 / 064: the status button
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local steps = {}
        local month
        for i = 1, 5 do
            local view, c = SPWK.build("plan", {})
            local row = SPWK.row(view, "f3_sow")
            local d = view.detail(row, c)
            steps[#steps + 1] = d.actions[1].text
            d.actions[1].run(row, c)
            local entry = FOTreatments.forJob(3, "sow")
            steps[#steps + 1] = FOTreatments.statusOf(3, "sow") .. (entry ~= nil and ("#" .. #FOTreatments.list()) or "#0")
            if i == 1 then month = entry ~= nil and (entry.month .. "/" .. entry.targetYear) or "-" end
        end
        return {steps = table.concat(steps, ";"), month = month}
    end)()""")
    S = lambda s: WT("wrk_setStatus", WT("wrk_status_" + s))
    want = ";".join([S("planned"), "planned#1", S("done"), "done#1", S("skipped"), "skipped#1", S("open"), "open#0",
                     S("planned"), "planned#1"])
    check(out.steps == want, "WORK-063 the first button moves Open, Planned, Done, Skipped, Open again; Open deletes the entry",
          out.steps)
    check(out.month == "6/2", "WORK-064 a job set to Planned without a month gets this month", out.month)

    # WORK-065: the month button
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local seq = {}
        local status
        for i = 1, 8 do
            local view, c = SPWK.build("plan", {})
            local row = SPWK.row(view, "f3_stones")
            local d = view.detail(row, c)
            d.actions[2].run(row, c)
            local e = FOTreatments.forJob(3, "stones")
            seq[#seq + 1] = e.month .. "/" .. e.targetYear
            status = status or e.status
        end
        -- off for done and skipped jobs
        local offs = {}
        for _, s in ipairs({"planned", "done", "skipped"}) do
            FOTreatments.change(3, "stones", {status = s})
            local view, c = SPWK.build("plan", {})
            local d = view.detail(SPWK.row(view, "f3_stones"), c)
            offs[#offs + 1] = tostring(d.actions[2].enabled) .. "," .. tostring(d.actions[3].enabled)
        end
        -- across the end of the year
        g_currentMission.environment.currentPeriod = 11
        local wrap = {}
        local m, y = 0, 0
        for i = 1, 7 do
            m, y = FOTreatments.nextMonth({month = m, targetYear = y})
            wrap[#wrap + 1] = m .. "/" .. y
        end
        g_currentMission.environment.currentPeriod = 6
        return {seq = table.concat(seq, ";"), status = status, offs = table.concat(offs, ";"), wrap = table.concat(wrap, ";")}
    end)()""")
    check(out.seq == "6/2;7/2;8/2;9/2;10/2;11/2;0/0;6/2" and out.status == "planned",
          "WORK-065 the month button goes none, this month, up to 5 months ahead, none, and plans the job",
          f"{out.seq} {out.status}")
    check(out.wrap == "11/2;12/2;1/3;2/3;3/3;4/3;0/0", "WORK-065 months ahead run into the next year", out.wrap)
    check(out.offs == "true,true;false,false;false,false", "WORK-065, WORK-066 month and Assign are off for done and skipped jobs",
          out.offs)

    # WORK-066: Assign
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local view, c = SPWK.build("plan", {})
        local row = SPWK.row(view, "f4_plow")
        local d = view.detail(row, c)
        SPWK.answer = string.rep("x", 30) .. string.rep("y", 20)
        d.actions[3].run(row, c)
        SPWK.answer = nil
        local e = FOTreatments.forJob(4, "plow")
        return {asked = table.concat(c.asked, ";"), assignee = e ~= nil and e.assignee or "-", status = e ~= nil and e.status or "-",
                text = d.actions[3].text}
    end)()""")
    check(out.text == WT("wrk_assign") and out.asked == WT("wrk_assignPrompt") and out.assignee == "x" * 30 + "y" * 10
          and out.status == "planned", "WORK-066 Assign asks for a name, keeps 40 characters and plans the job",
          f"{out.asked} {out.assignee} {out.status}")

    # WORK-067: how long each status counts
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local env = g_currentMission.environment
        FOTreatments.change(1, "harvest", {status = "done"})
        FOTreatments.change(2, "topping", {status = "skipped"})
        FOTreatments.change(3, "sow", {status = "planned"})
        local function st()
            FOData.invalidate()
            return FOTreatments.statusOf(1, "harvest") .. "," .. FOTreatments.statusOf(2, "topping") .. "," .. FOTreatments.statusOf(3, "sow")
        end
        local r = {st()}
        env.currentMonotonicDay = 52 + env.daysPerPeriod - 1
        r[#r + 1] = st()
        env.currentMonotonicDay = 52 + env.daysPerPeriod
        r[#r + 1] = st()
        env.currentMonotonicDay = 52 + 12 * env.daysPerPeriod
        r[#r + 1] = st()
        env.currentYear = 3
        r[#r + 1] = st()
        -- the open job is a new one: it shows again in the Work list
        local view = SPWK.build("list", {})
        local row = SPWK.row(view, "f1_harvest")
        r[#r + 1] = row ~= nil and SPWK.text(row.cells.plan) or "-"
        r[#r + 1] = SPWK.row(view, "f2_topping") ~= nil and "topping" or "-"
        env.currentYear, env.currentMonotonicDay = 2, 52
        return table.concat(r, ";")
    end)()""")
    check(out == "done,skipped,planned;done,skipped,planned;open,skipped,planned;open,skipped,planned;open,open,planned;"
          + WT("wrk_status_open") + ";topping",
          "WORK-067 Planned lasts, Done counts one in-game month, Skipped the rest of the year; then the need is an open job", out)

    # WORK-068 / 069: overdue entries, filters and tiles
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        FOTreatments.change(1, "harvest", {status = "planned", month = 5, targetYear = 2, assignee = "player one"})  -- overdue, mine
        FOTreatments.change(2, "topping", {status = "planned", month = 4, targetYear = 2, assignee = "Hans"})        -- overdue
        FOTreatments.change(3, "sow", {status = "planned", month = 6, targetYear = 2})                                -- this month
        FOTreatments.change(4, "plow", {status = "done"})
        FOTreatments.change(4, "cultivate", {status = "skipped"})
        local view, c = SPWK.build("plan", {})
        local r = {}
        r.late = SPWK.row(view, "f1_harvest").cells.month.color .. "," .. SPWK.row(view, "f2_topping").cells.month.color
            .. "," .. SPWK.row(view, "f3_sow").cells.month.color
        r.kpis = SPWK.kpis(view)
        local counts = {open = 0}
        for _, row in ipairs(view.rows) do if SPWK.text(row.cells.status) == FarmOps.text("wrk_status_open") then counts.open = counts.open + 1 end end
        r.open = counts.open
        FOData.invalidate()
        local alerts = {}
        for _, a in ipairs(FOData.getAlerts()) do
            if string.find(a.key, "field_planLate_", 1, true) == 1 then
                alerts[a.rowKey] = a.severity .. "|" .. a.module .. "/" .. a.tab
            end
        end
        r.mine = alerts.f1_harvest or "-"
        r.other = alerts.f2_topping or "-"
        r.now = alerts.f3_sow or "-"
        r.warn, r.info = FOData.SEVERITY_WARN, FOData.SEVERITY_INFO
        -- the filters
        local state = {}
        local seen = {}
        for i = 1, 6 do
            local v, cc = SPWK.build("plan", state)
            local statuses = {}
            for _, row in ipairs(v.rows) do statuses[SPWK.text(row.cells.status)] = true end
            local list = {}
            for s in pairs(statuses) do list[#list + 1] = s end
            table.sort(list)
            seen[#seen + 1] = v.tabAction.text .. "=" .. table.concat(list, "+")
            v.tabAction.run(cc)
        end
        r.filters = table.concat(seen, ";")
        return r
    end)()""")
    check(out.late == "bad,bad,text", "WORK-068 a planned job whose month is over shows its month in red", out.late)
    check(out.mine == f"{out.warn}|work/plan" and out.other == f"{out.info}|work/plan" and out.now == "-",
          "WORK-068 an overdue job raises a warning for its assignee, a note for everyone else, opening the Treatment plan",
          f"{out.mine} / {out.other} / {out.now}")
    kp = out.kpis.split("|")
    check(kp == [f"{WT('wrk_kpiOpen')}={out.open}", f"{WT('wrk_kpiPlanned')}=3", f"{WT('wrk_kpiDone')}=1",
                 f"{WT('wrk_kpiSkipped')}=1", f"{WT('wrk_kpiOverdue')}=2"],
          "WORK-068, WORK-069 tiles: open, planned, done, skipped and overdue", out.kpis)
    st = {s: WT("wrk_status_" + s) for s in ("open", "planned", "done", "skipped")}
    F = lambda k: WT("ui_filter", WT("wrk_pfilter_" + k))
    want = ";".join([F("all") + "=" + "+".join(sorted(st.values())), F("open") + "=" + st["open"], F("planned") + "=" + st["planned"],
                     F("done") + "=" + st["done"], F("skipped") + "=" + st["skipped"], F("all") + "=" + "+".join(sorted(st.values()))])
    check(out.filters == want, "WORK-069 Extra 2 filters: All, Open, Planned, Done, Skipped", out.filters)

    # WORK-070: the card
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        FOTreatments.change(3, "sow", {status = "planned", month = 7, targetYear = 2, assignee = "Hans"})
        FOTreatments.change(1, "weed", {status = "planned"})
        local view, c = SPWK.build("plan", {})
        local d = view.detail(SPWK.row(view, "f3_sow"), c)
        local labels, values = {}, {}
        for _, l in ipairs(d.lines) do labels[#labels + 1] = l.label values[#values + 1] = l.value end
        local e = FOTreatments.forJob(3, "sow")
        local gone = view.detail(SPWK.row(view, "f1_weed"), c)
        local gl = {}
        for _, l in ipairs(gone.lines) do gl[#gl + 1] = l.label end
        return {labels = table.concat(labels, "|"), vals = table.concat(values, "|"),
                by = e.by .. "  ·  " .. FOHistory.formatStamp(FOTreatments.stamp(e)), gone = table.concat(gl, "|"),
                urgency = FarmOps.text("wrk_later"), time = FOTreatments.estimate(SPWK.job("f3_sow")) ~= nil}
    end)()""")
    labels = out.labels.split("|")
    values = out.vals.split("|")
    want_labels = [WT("wrk_planStatus"), WT("wrk_colAssignee"), WT("wrk_colMonth"), WT("wrk_changedBy"), WT("wrk_colUrgency"),
                   WT("wrk_timeNeeded"), WT("fld_colCrop"), WT("fld_colArea")]
    area3 = lua.eval("FarmOps.formatArea(FOFields.byId(3).areaHa)")
    want_values = [WT("wrk_status_planned"), "Hans", lua.eval("FarmOps.periodName(7)"), out.by, out.urgency, None,
                   WT("growth_empty"), area3]
    bad = [f"{w}:{g}" for w, g in zip(want_values, values) if w is not None and w != g]
    check(labels == want_labels and not bad and out.time,
          "WORK-070 the card: status, assignee, month, who changed it and when, urgency, time, crop and area",
          f"{out.labels} / {out.vals} / {bad}")
    check(out.gone.split("|")[4] == WT("wrk_colWhy") and WT("wrk_timeNeeded") not in out.gone.split("|"),
          "WORK-070 a job no longer needed shows that instead of urgency and time", out.gone)

    # WORK-071: 300 entries; the oldest done and expired skipped ones go near the limit
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        FOShared.store.treatment = {[1] = {}}
        local store = FOShared.store.treatment[1]
        local works = FOFields.WORK
        -- 140 done (days 1..140), 140 skipped last year (days 141..280), 12 planned: 292 entries
        local n = 0
        local function add(data)
            n = n + 1
            data.fieldId = 1 + (n % 4)
            data.work = works[(n % #works) + 1]
            store[tostring(1000 + n)] = data
        end
        for i = 1, 140 do add({status = "done", changedDay = i, changedYear = 2}) end
        for i = 1, 140 do add({status = "skipped", changedDay = 140 + i, changedYear = 1}) end
        for i = 1, 12 do add({status = "planned", changedDay = 300 + i, changedYear = 2}) end
        FOShared.nextId = math.max(FOShared.nextId, 10000)     -- new entries get ids past the ones put in here
        FOData.invalidate()
        local before = #FOTreatments.list()
        FOTreatments.change(8, "stones", {status = "planned"})     -- a job without an entry yet
        FOData.invalidate()
        local list = FOTreatments.list()
        local oldest, planned = 9999, 0
        for _, e in ipairs(list) do
            if e.status == "done" then oldest = math.min(oldest, e.changedDay) end
            if e.status == "planned" then planned = planned + 1 end
        end
        local r = {before = before, after = #list, oldest = oldest, planned = planned}
        -- 300 planned entries: a new one is refused
        FOShared.store.treatment = {[1] = {}}
        for i = 1, 300 do FOShared.store.treatment[1][tostring(5000 + i)] = {fieldId = 1, work = "lime", status = "planned", changedDay = i} end
        FOData.invalidate()
        r.full = FOTreatments.change(3, "stones", {status = "planned"})
        r.max = FOTreatments.MAX
        -- WORK-072: the refused change says so on the card
        local view, c = SPWK.build("plan", {})
        local row = SPWK.row(view, "f2_topping")
        local d = view.detail(row, c)
        d.actions[1].run(row, c)
        r.refused = table.concat(c.toasts, ";")
        return r
    end)()""")
    check(out.before == 292 and out.after == 283 and out.oldest == 11 and out.planned == 13,
          "WORK-071 near the limit the oldest done entries go first, planned ones stay",
          f"{out.before} -> {out.after}, oldest done day {out.oldest}, planned {out.planned}")
    check(out.max == 300 and out.full is False, "WORK-071 a farm keeps up to 300 plan entries", f"{out.max} {out.full}")
    check(out.refused == WT("ui_notAllowed") + "|bad", "WORK-072 a refused change says 'not allowed'", out.refused)
    out = lua.eval("""(function()
        -- skipped entries of last year go before this year's done ones when they are older
        FOShared.store.treatment = {[1] = {}}
        local store = FOShared.store.treatment[1]
        for i = 1, 150 do store[tostring(100 + i)] = {fieldId = 1, work = "lime", status = "skipped", changedDay = i, changedYear = 1} end
        for i = 1, 140 do store[tostring(300 + i)] = {fieldId = 2, work = "lime", status = "done", changedDay = 200 + i, changedYear = 2} end
        for i = 1, 5 do store[tostring(500 + i)] = {fieldId = 3, work = "lime", status = "skipped", changedDay = i, changedYear = 2} end
        FOData.invalidate()
        FOTreatments.change(4, "plow", {status = "planned"})
        FOData.invalidate()
        local old, done, fresh = 0, 0, 0
        for _, e in ipairs(FOTreatments.list()) do
            if e.status == "skipped" and e.changedYear == 1 then old = old + 1 end
            if e.status == "done" then done = done + 1 end
            if e.status == "skipped" and e.changedYear == 2 then fresh = fresh + 1 end
        end
        return old .. "," .. done .. "," .. fresh
    end)()""")
    check(out == "140,140,5", "WORK-071 expired skipped entries go too, this year's skipped ones stay", out)

    # WORK-072: a client's change says "sent"
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        g_currentMission.getIsServer = function() return false end
        sentToServer = {}
        local view, c = SPWK.build("plan", {})
        local row = SPWK.row(view, "f1_harvest")
        view.detail(row, c).actions[1].run(row, c)
        local list = SPWK.build("list", {})
        local lc = SPWK.lastCtx
        local lrow = SPWK.row(list, "f2_topping")
        list.detail(lrow, lc).actions[1].run(lrow, lc)
        g_currentMission.missionDynamicInfo.isMultiplayer = SPWK.saved.mp
        g_currentMission.getIsServer = SPWK.saved.getIsServer
        -- in single player nothing is said
        local view2, c2 = SPWK.build("plan", {})
        local row2 = SPWK.row(view2, "f3_sow")
        view2.detail(row2, c2).actions[1].run(row2, c2)
        return {plan = table.concat(c.toasts, ";"), list = table.concat(lc.toasts, ";"), single = table.concat(c2.toasts, ";"),
                sent = #sentToServer}
    end)()""")
    sent = WT("ui_sent") + "|good"
    check(out.plan == sent and out.list == sent and out.single == "" and out.sent == 2,
          "WORK-072 a change a client sends says 'sent'", f"{out.plan} / {out.list} / {out.single} / {out.sent}")


_wk_run("WORK plan", _wk_plan)

# ---------------------------------------------------------------------------------------------------------------------
# Done work (WORK-080 to WORK-083)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_history():
    lua.execute("SPWK.mix()")
    out = lua.eval("""(function()
        local env = g_currentMission.environment
        FOHistory.fields = {}
        -- the plan: one job done last month (day 47), one done today (day 52, May / June stamps)
        env.currentMonotonicDay, env.currentPeriod = 47, 5
        FOTreatments.change(2, "topping", {status = "done", assignee = "Hans"})
        env.currentMonotonicDay, env.currentPeriod = 52, 6
        FOTreatments.change(1, "harvest", {status = "done"})
        FOTreatments.change(3, "sow", {status = "planned"})                  -- planned: not done work
        -- recorded on this PC: every kind Done work shows, and one it doesn't
        local kinds = {"sown", "harvested", "fertilized", "limed", "plowed", "cleared", "weeded"}
        -- (the first three in May, the sixth in June of last year)
        for i, kind in ipairs(kinds) do
            env.currentMonotonicDay = 40 + i
            env.currentPeriod = i <= 3 and 5 or 6
            env.currentYear = i == 6 and 1 or 2
            FOHistory.addFieldEvent(4, kind, "WHEAT", "text " .. kind)
        end
        env.currentMonotonicDay, env.currentPeriod, env.currentYear = 52, 6, 2
        FarmOps.getModule("work").tabs[5].build(SPWK.ctx({}))
        local view, c = SPWK.build("history", {})
        local r = {rows = #view.rows}
        local plan, rec = 0, 0
        for _, row in ipairs(view.rows) do
            if SPWK.text(row.cells.source) == FarmOps.text("wrk_src_plan") then plan = plan + 1 else rec = rec + 1 end
        end
        r.plan, r.rec = plan, rec
        local works = {}
        for _, row in ipairs(view.rows) do works[#works + 1] = SPWK.text(row.cells.work) end
        r.works = table.concat(works, ";")
        -- who did it
        local t1
        for _, e in ipairs(FOTreatments.getDone()) do if e.fieldId == 1 then t1 = e end end
        local row1 = SPWK.row(view, "t" .. t1.gid)
        r.by = SPWK.text(row1.cells.by)
        -- the order the window shows
        local state = SPWK.screenState("history")
        state.filter, state.sortKey = 1, nil
        local order = SPWK.shown("work", "history")
        local days = {}
        local byKey = {}
        for _, row in ipairs(view.rows) do byKey[row.key] = row end
        local newest, last = true, 1e9
        for key in string.gmatch(order, "[^,]+") do
            local d = -byKey[key].sort.when
            if d > last then newest = false end
            last = d
        end
        r.newest = newest
        r.first = string.sub(order, 1, string.find(order, ",") - 1)
        r.t1 = "t" .. t1.gid
        r.kpis = SPWK.kpis(view)
        -- the filters
        local st = {}
        local seen = {}
        for i = 1, 4 do
            local v, cc = SPWK.build("history", st)
            local p, q = 0, 0
            for _, row in ipairs(v.rows) do
                if string.sub(row.key, 1, 1) == "t" then p = p + 1 else q = q + 1 end
            end
            seen[#seen + 1] = v.tabAction.text .. "=" .. p .. "/" .. q
            v.tabAction.run(cc)
        end
        r.filters = table.concat(seen, ";")
        -- cards
        local d = view.detail(row1, c)
        r.lines = SPWK.lines(d)
        r.actions = SPWK.actions(d)
        local t2
        for _, e in ipairs(FOTreatments.getDone()) do if e.fieldId == 2 then t2 = e end end
        local d2 = view.detail(SPWK.row(view, "t" .. t2.gid), c)
        r.lines2 = SPWK.lines(d2)
        local recRow
        for _, row in ipairs(view.rows) do if string.sub(row.key, 1, 1) == "e" then recRow = row end end
        local d3 = view.detail(recRow, c)
        r.lines3 = SPWK.lines(d3)
        r.actions3 = SPWK.actions(d3)
        d3.actions[1].run(recRow, c)
        r.opened = table.concat(c.opened, ";")
        r.stamp1 = FOHistory.formatStamp(FOTreatments.stamp(t1))
        -- Undo: asks first, then the entry leaves the plan
        SPWK.yes = false
        d.actions[2].run(row1, c)
        r.afterNo = #FOTreatments.getDone()
        SPWK.yes = nil
        d.actions[2].run(row1, c)
        r.afterYes = #FOTreatments.getDone()
        r.confirms = table.concat(c.confirms, ";")
        r.status1 = FOTreatments.statusOf(1, "harvest")
        return r
    end)()""")
    check(out.rows == 8 and out.plan == 2 and out.rec == 6 and "text weeded" not in out.works,
          "WORK-080 one row per done job of the plan and per sown / harvested / fertilized / limed / plowed / cleared event",
          f"rows={out.rows} plan={out.plan} recorded={out.rec}: {out.works}")
    check(out.by == "Player One", "WORK-080 a done job of the plan shows who did it", out.by)
    check(out.newest and out.first == out.t1, "WORK-080 newest first", f"{out.first} {out.t1}")
    kp = out.kpis.split("|")
    check(kp == [f"{WT('wrk_kpiDoneMonth')}=3", f"{WT('wrk_kpiDoneYear')}=7", f"{WT('wrk_kpiFromPlan')}=2",
                 f"{WT('wrk_kpiRecorded')}=6"], "WORK-081 tiles: done this month, this year, from the plan, recorded", out.kpis)
    F = lambda k: WT("ui_filter", WT("wrk_hfilter_" + k))
    check(out.filters == f"{F('all')}=2/6;{F('plan')}=2/0;{F('recorded')}=0/6;{F('all')}=2/6",
          "WORK-081 Extra 2 filters: All, From the plan, Recorded", out.filters)
    area1 = lua.eval("FarmOps.formatArea(FarmOps.round(FOFields.byId(1).areaHa, 2))")
    want1 = "|".join([f"{WT('fld_colWhen')}={out.stamp1}", f"{WT('wrk_colWork')}={WT('work_harvest')}",
                      f"{WT('wrk_colSource')}={WT('wrk_src_plan')}", f"{WT('wrk_colBy')}=Player One", f"{WT('fld_colArea')}={area1}"])
    check(out.lines == want1 and f"{WT('wrk_colAssignee')}=Hans" in out.lines2,
          "WORK-082 a row's card: when, work, source, who, assignee and area", f"{out.lines} / {out.lines2}")
    check(out.actions3 == WT("ui_details") and out.opened == "fields/history/4" and WT("wrk_colBy") not in out.lines3,
          "WORK-082 Details opens Fields > History at the field", f"{out.actions3} {out.opened}")
    check(out.actions == WT("ui_details") + "|" + WT("wrk_undoDone") and out.afterNo == 2 and out.afterYes == 1
          and out.confirms == WT("wrk_undoConfirm") + ";" + WT("wrk_undoConfirm") and out.status1 == "open",
          "WORK-083 a done job of the plan has Undo, which asks first and takes the entry out of the plan",
          f"{out.actions} {out.afterNo} {out.afterYes} {out.status1}")


_wk_run("WORK done work", _wk_history)


# ---------------------------------------------------------------------------------------------------------------------
# Rules (WORK-090 to WORK-096)
# ---------------------------------------------------------------------------------------------------------------------


def _wk_rules():
    lua.execute("SPWK.baseline()")
    out = lua.eval("""(function()
        local out = {}
        for _, key in ipairs(FOFields.RULE_KEYS) do
            local def = FOSettings.byKey[key]
            local choices = {}
            for _, c in ipairs(def.choices or {}) do choices[#choices + 1] = tostring(c) end
            out[#out + 1] = key .. ":" .. def.kind .. ":" .. tostring(def.default) .. ":" .. table.concat(choices, ",") .. ":" .. def.group
        end
        return table.concat(out, ";")
    end)()""")
    want = ";".join(["workFertBelow:choice:99:1,2,3,99:work", "workFertUntil:choice:0.9:0.5,0.75,0.9,1:work",
                     "workHarvestPriority:choice:normal:first,normal,late:work", "workShowWeed:bool:true::work",
                     "workShowLime:bool:true::work", "workShowRoll:bool:true::work", "workShowPlow:bool:true::work",
                     "workShowCultivate:bool:true::work", "workIgnoreStones:bool:false::work",
                     "workFertKind:choice:solid:solid,liquid,slurry:work"])
    check(out == want, "WORK-090 the rules, their choices and defaults", out)
    out = lua.eval("""(function()
        local show = {}
        local def = FOSettings.byKey.workFertBelow
        for _, v in ipairs(def.choices) do show[#show + 1] = def.show(v) end
        -- the player's own settings file, and Settings > Modules
        FOSettings.set("workFertBelow", 2)
        FOSettings.save()
        local saved = files[FOSettings.getPath()] ~= nil and files[FOSettings.getPath()]["farmOps.settings.workFertBelow"]
        FOSettings.set("workFertBelow", 99)
        local tab
        for _, t in ipairs(FarmOps.getModule("settings").tabs) do if t.id == "modules" then tab = t end end
        local view = tab.build(SPWK.ctx({}))
        local listed = 0
        for _, key in ipairs(FOFields.RULE_KEYS) do
            for _, row in ipairs(view.rows) do if row.key == key or row.key == "s_" .. key then listed = listed + 1 end end
        end
        return {show = table.concat(show, ","), saved = tostring(saved), listed = listed, path = FOSettings.getPath()}
    end)()""")
    check(out.show == ",".join([WT("wrk_ruleBelow", 1), WT("wrk_ruleBelow", 2), WT("wrk_ruleBelow", 3), WT("wrk_ruleFull")]),
          "WORK-090 Fertilize reads below level 1, 2, 3 or below full", out.show)
    check(out.saved == "2" and out.path.startswith("profile/") and out.listed == 10,
          "WORK-090 the rules are saved in the player's own settings file and listed in Settings > Modules",
          f"saved={out.saved} {out.path} listed={out.listed}")

    # WORK-091 / 092: rows and cards
    out = lua.eval("""(function()
        FOSettings.set("workHarvestPriority", "first")
        local view, c = SPWK.build("rules", {})
        local r = {rows = #view.rows}
        local prio, fert, weed = SPWK.row(view, "s_workHarvestPriority"), SPWK.row(view, "s_workFertBelow"), SPWK.row(view, "s_workShowWeed")
        r.prio = SPWK.text(prio.cells.value) .. "|" .. SPWK.text(prio.cells.state)
        r.fert = SPWK.text(fert.cells.value) .. "|" .. SPWK.text(fert.cells.state)
        r.weed = SPWK.text(weed.cells.value) .. "|" .. SPWK.text(weed.cells.state)
        local d = view.detail(prio, c)
        r.card = SPWK.lines(d)
        r.actions = SPWK.actions(d)
        d.actions[1].run(prio, c)
        r.next = FOSettings.get("workHarvestPriority")
        d.actions[2].run(prio, c)
        d.actions[2].run(prio, c)
        r.prev = FOSettings.get("workHarvestPriority")
        local d2 = view.detail(prio, c)
        d2.actions[3].run(prio, c)
        r.reset = FOSettings.get("workHarvestPriority")
        view, c = SPWK.build("rules", {})
        r.atDefault = SPWK.actions(view.detail(SPWK.row(view, "s_workHarvestPriority"), c))
        local wd = view.detail(SPWK.row(view, "s_workShowWeed"), c)
        r.weedActions = SPWK.actions(wd)
        r.weedCard = SPWK.lines(wd)
        wd.actions[1].run(nil, c)
        r.weedOff = tostring(FOSettings.get("workShowWeed"))
        view, c = SPWK.build("rules", {})
        r.weedActions2 = SPWK.actions(view.detail(SPWK.row(view, "s_workShowWeed"), c))
        FOSettings.set("workShowWeed", true)
        return r
    end)()""")
    check(out.rows == 10, "WORK-091 one row per rule", str(out.rows))
    check(out.prio == WT("wrk_prio_first") + "|" + WT("wrk_setChanged") and out.fert == WT("wrk_ruleFull") + "|" + WT("wrk_setDefault")
          and out.weed == WT("ui_on") + "|" + WT("wrk_setDefault"),
          "WORK-091 each row shows the rule's value and whether it is changed or at its default", f"{out.prio} / {out.fert} / {out.weed}")
    sel = WT("wrk_setSelected")
    want = "|".join([f"{WT('wrk_setCurrent')}={WT('wrk_prio_first')}", f"{WT('wrk_setDefaultValue')}={WT('wrk_prio_normal')}",
                     f"{WT('wrk_prio_first')}={sel}", f"{WT('wrk_prio_normal')}=", f"{WT('wrk_prio_late')}="])
    check(out.card == want, "WORK-092 a rule's card shows the current and default value and every choice with the selected one",
          out.card)
    check(out.actions == "|".join([WT("wrk_setNext"), WT("wrk_setPrevious"), WT("wrk_setReset")]) and out.next == "normal"
          and out.prev == "late" and out.reset == "normal" and out.atDefault.endswith(WT("wrk_setReset") + "(off)"),
          "WORK-092 Next and Previous change a rule, Reset goes back to the default (off at the default)",
          f"{out.actions} {out.next} {out.prev} {out.reset} {out.atDefault}")
    check(out.weedActions == WT("wrk_setOff") + "|" + WT("wrk_setReset") + "(off)" and out.weedOff == "false"
          and out.weedActions2 == WT("wrk_setOn") + "|" + WT("wrk_setReset") and out.weedCard.count("|") == 1,
          "WORK-092 a switch has On / Off", f"{out.weedActions} {out.weedOff} {out.weedActions2} {out.weedCard}")

    # WORK-093 / 094: a changed rule applies at once and hides its kind of job
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.set(1, {growth = 3, weed = 1, lime = 0, roller = 1}); SPWK.bare(3, {stones = 1, plow = 0, ground = FieldGroundType.NONE});"
                "SPWK.set(4, {growth = 9})")
    out = lua.eval("""(function()
        local function kinds()
            local k = {}
            for _, j in ipairs(FOViewWork.getJobs()) do k[j.need.key] = (k[j.need.key] or 0) + 1 end
            local list = {}
            for name, n in pairs(k) do list[#list + 1] = name .. n end
            table.sort(list)
            return table.concat(list, ",")
        end
        FOData.invalidate()
        local r = {all = kinds()}
        -- through the card, without anything else refreshing the fields
        local view, c = SPWK.build("rules", {})
        local before = kinds()
        local d = view.detail(SPWK.row(view, "s_workShowLime"), c)
        d.actions[1].run(nil, c)
        r.limeOff = kinds()
        r.before = before
        FOSettings.set("workShowLime", true)
        local hidden = {}
        for _, key in ipairs({"workShowWeed", "workShowRoll", "workShowPlow", "workShowCultivate"}) do
            FOSettings.set(key, false)
            FOData.invalidate()
            hidden[#hidden + 1] = key .. "=" .. kinds()
            FOSettings.set(key, true)
        end
        FOSettings.set("workIgnoreStones", true)
        FOData.invalidate()
        hidden[#hidden + 1] = "stones=" .. kinds()
        FOSettings.set("workIgnoreStones", false)
        r.hidden = table.concat(hidden, ";")
        return r
    end)()""")
    allk = "cultivate2,lime1,plow1,roll1,sow1,stones1,weed1"
    check(out.all == allk and out.before == allk and out.limeOff == allk.replace("lime1,", ""),
          "WORK-093 a rule changed on its card applies to the jobs at once", f"{out.before} -> {out.limeOff}")
    want = ";".join(["workShowWeed=" + allk.replace(",weed1", ""), "workShowRoll=" + allk.replace("roll1,", ""),
                     "workShowPlow=" + allk.replace("plow1,", ""), "workShowCultivate=" + allk.replace("cultivate2,", ""),
                     "stones=" + allk.replace("stones1,", "")])
    check(out.hidden == want, "WORK-094 a Show rule switched off hides its kind of job; Ignore stones hides stone collecting",
          out.hidden)

    # WORK-095: harvest priority
    lua.execute("SPWK.baseline()")
    lua.execute("SPWK.set(1, {growth = 7})")
    got = []
    for prio in ("first", "normal", "late"):
        lua.execute(f'FOSettings.set("workHarvestPriority", "{prio}")')
        got.append(lua.eval("""(function()
            local view = SPWK.build("list", {})
            local row = SPWK.row(view, "f1_harvest")
            return SPWK.job("f1_harvest").priority .. ":" .. SPWK.text(row.cells.urgency)
        end)()"""))
    lua.execute('FOSettings.set("workHarvestPriority", "normal")')
    check(got == [f"95:{WT('wrk_urgent')}", f"90:{WT('wrk_urgent')}", f"70:{WT('wrk_soon')}"],
          "WORK-095 Harvest priority First makes harvests more urgent, Late less urgent (Soon)", str(got))
    first_top = lua.eval("""(function()
        SPWK.set(2, {fruit = SUGARBEET.index, growth = 7})      -- topping: 85
        FOSettings.set("workHarvestPriority", "first")
        local jobs = FOViewWork.getJobs()
        local a = jobs[1].key
        FOSettings.set("workHarvestPriority", "normal")
        FOData.invalidate()
        jobs = FOViewWork.getJobs()
        return a .. "," .. jobs[1].key
    end)()""")
    check(first_top == "f1_harvest,f1_harvest", "WORK-095 harvests come before topping", first_top)

    # WORK-096: tiles
    lua.execute("SPWK.baseline()")
    out = lua.eval("""(function()
        local a = SPWK.kpis(SPWK.build("rules", {}))
        FOSettings.set("workFertBelow", 1); FOSettings.set("workFertUntil", 0.5); FOSettings.set("workHarvestPriority", "late")
        FOSettings.set("workShowPlow", false); FOSettings.set("workIgnoreStones", true)
        local view = SPWK.build("rules", {})
        local b = SPWK.kpis(view)
        local sub = view.kpis[1].sub .. "|" .. view.kpis[2].sub
        SPWK.baseline()
        return {a = a, b = b, sub = sub}
    end)()""")
    want_a = "|".join([f"{WT('wrk_kpiRulesChanged')}=0", f"{WT('set_workFertBelow')}={WT('wrk_ruleFull')}",
                       f"{WT('set_workHarvestPriority')}={WT('wrk_prio_normal')}", f"{WT('wrk_kpiHidden')}=0"])
    want_b = "|".join([f"{WT('wrk_kpiRulesChanged')}=5", f"{WT('set_workFertBelow')}={WT('wrk_ruleBelow', 1)}",
                       f"{WT('set_workHarvestPriority')}={WT('wrk_prio_late')}", f"{WT('wrk_kpiHidden')}=2"])
    check(out.a == want_a and out.b == want_b
          and out.sub == WT("wrk_kpiRulesChangedSub", 10) + "|" + WT("wrk_kpiFertSub", lua.eval("FarmOps.formatPercent(0.5)")),
          "WORK-096 tiles: rules changed, the fertilize rule, the harvest priority, kinds of job hidden", f"{out.a} / {out.b} / {out.sub}")


_wk_run("WORK rules", _wk_rules)

# ---------------------------------------------------------------------------------------------------------------------
# Inputs (WORK-100 to WORK-109)
# ---------------------------------------------------------------------------------------------------------------------

lua.execute(r"""
function SPWK.inputsSetup()
    SPWK.baseline()
    SPWK.own(8)
    SPWK.bare(3); SPWK.plan(3, 2, "CANOLA")                        -- bare: this year's canola
    SPWK.set(1, {growth = 4, spray = 1}); SPWK.plan(1, 2, "BARLEY"); SPWK.plan(1, 3, "WHEAT")   -- growing: next year's wheat
    SPWK.set(2, {growth = 5, lime = 0})                            -- lime, nothing planned
    SPWK.set(4, {growth = 4, weed = 1})                            -- herbicide
    SPWK.set(6, {fruit = GRASS.index, growth = 2, ground = FieldGroundType.GRASS}); SPWK.plan(6, 3, "GRASS")  -- regrows: no seed
    SPWK.bare(8); SPWK.plan(8, 3, "BARLEY")                        -- bare, only next year's plan
    FOData.invalidate()
end
function SPWK.inputRow(data, id)
    for _, f in ipairs(data.fields) do
        if f.info.id == id then return f end
    end
end
function SPWK.total(data, name)
    local idx = g_fillTypeManager:getFillTypeIndexByName(name)
    for _, t in ipairs(data.totals) do
        if t.fillTypeIndex == idx then return t end
    end
end
""")


def _wk_inputs():
    lua.execute("SPWK.inputsSetup()")
    out = lua.eval("""(function()
        FOData.invalidate()
        local data = FOTreatments.getInputs()
        local fert, lime, herb = 0.006 * 36000, 0.09 * 36000, 0.0081 * 36000
        local function near(a, b) return math.abs((a or -1) - b) < 1e-6 end
        local r = {}
        local f3, f1, f2, f4, f6, f8 = SPWK.inputRow(data, 3), SPWK.inputRow(data, 1), SPWK.inputRow(data, 2), SPWK.inputRow(data, 4),
            SPWK.inputRow(data, 6), SPWK.inputRow(data, 8)
        local a = function(id) return FOFields.byId(id).areaHa end
        local canola, wheat = FOCrops.byName("CANOLA"), FOCrops.byName("WHEAT")
        r.f3 = f3 ~= nil and f3.crop == canola and f3.year == 2 and near(f3.seed, canola.seedUsagePerSqm * a(3) * 10000)
            and f3.fertPasses == 2 and near(f3.fert, 2 * fert * a(3)) and f3.lime == 0 and f3.herbicide == 0
        r.f1 = f1 ~= nil and f1.crop == wheat and f1.year == 3 and f1.fertPasses == 3 and near(f1.fert, 3 * fert * a(1))
        r.f2 = f2 ~= nil and f2.crop == nil and f2.seed == 0 and f2.fert == 0 and near(f2.lime, lime * a(2))
        r.f4 = f4 ~= nil and f4.crop == nil and near(f4.herbicide, herb * a(4)) and f4.lime == 0
        r.f6 = f6 == nil
        r.f8 = f8 ~= nil and f8.crop ~= nil and f8.crop.name == "BARLEY" and f8.year == 3
        r.f1text = f1 ~= nil and (tostring(f1.fertPasses) .. " " .. tostring(f1.fert)) or "-"
        -- the Fertilize rule's level: below 1 -> one pass for the planned crop
        FOSettings.set("workFertBelow", 1)
        FOData.invalidate()
        data = FOTreatments.getInputs()
        r.below1 = SPWK.inputRow(data, 3).fertPasses .. "," .. SPWK.inputRow(data, 1).fertPasses
        FOSettings.set("workFertBelow", 99)
        -- a regrowing crop gets seed when the plan changes the crop
        SPWK.plan(6, 3, "WHEAT")
        FOData.invalidate()
        data = FOTreatments.getInputs()
        r.f6other = SPWK.inputRow(data, 6) ~= nil and SPWK.inputRow(data, 6).seed > 0
        return r
    end)()""")
    check(out.f3 and out.f1, "WORK-100 seed for the next planned crop, fertilizer up to the rule's level plus the levels missing now",
          f"f3={out.f3} f1={out.f1} ({out.f1text})")
    check(out.f2 and out.f4, "WORK-100 lime where the field needs lime, herbicide where it needs weeding", f"f2={out.f2} f4={out.f4}")
    check(out.below1 == "1,1", "WORK-100 the Fertilize rule's level sets the passes", out.below1)
    check(out.f8 and out.f1, "WORK-101 the next planned crop: this year's (else next year's) on a bare field, next year's on a growing one",
          f"f8={out.f8} f1={out.f1}")
    check(out.f6 and out.f6other, "WORK-101 a regrowing crop that already grows needs no seed", f"{out.f6} {out.f6other}")

    # WORK-102: the seed an own seeder uses
    lua.execute("SPWK.inputsSetup()")
    out = lua.eval("""(function()
        local seeds = g_fillTypeManager:getFillTypeIndexByName("SEEDS")
        FOData.invalidate()
        local before = SPWK.inputRow(FOTreatments.getInputs(), 3).seedFill
        local special = g_fillTypeManager:getFillTypeIndexByName("SUGAR")     -- stands in for a crop's own seed
        SPWK.vehicle("Spirit 600S").spec_sowingMachine = {seeds = {CANOLA.index}, seedFillType = special}
        FOData.invalidate()
        local data = FOTreatments.getInputs()
        local r = {before = before == seeds, canola = SPWK.inputRow(data, 3).seedFill == special,
                   wheat = SPWK.inputRow(data, 1).seedFill == seeds, total = SPWK.total(data, "SUGAR") ~= nil}
        return r
    end)()""")
    lua.execute("SPWK.restore(); SPWK.save()")
    check(out.before and out.canola and out.wheat and out.total,
          "WORK-102 seed is what an own seeder for the crop uses, else the game's seeds",
          f"{out.before} {out.canola} {out.wheat} {out.total}")

    # WORK-103 / 104: fertilizer kind; rates from the game or estimates
    lua.execute("SPWK.inputsSetup()")
    out = lua.eval("""(function()
        local r = {}
        for _, kind in ipairs({"solid", "liquid", "slurry"}) do
            FOSettings.set("workFertKind", kind)
            FOData.invalidate()
            local data = FOTreatments.getInputs()
            local n = 0
            for _, t in ipairs(data.totals) do if t.kind == "fert" then n = n + 1 end end
            r[kind] = data.fertName .. ":" .. n .. ":" .. tostring(data.fertIndex == g_fillTypeManager:getFillTypeIndexByName(data.fertName))
        end
        FOSettings.set("workFertKind", "solid")
        -- the fake game knows fertilizer and lime, not herbicide: estimates
        FOData.invalidate()
        local view = SPWK.build("inputs", {})
        r.partial = view.kpis[5].value .. "|" .. tostring(FOTreatments.getInputs().fertPerHa)
        g_sprayTypeManager = {getSprayTypeByFillTypeIndex = function(_, i) return {litersPerSecond = 0.001} end}
        view = SPWK.build("inputs", {})
        local data = FOTreatments.getInputs()
        r.game = view.kpis[5].value .. "|" .. tostring(data.fertPerHa) .. "|" .. tostring(data.limePerHa) .. "|" .. tostring(data.herbPerHa)
        r.gameSub = view.kpis[5].sub == FarmOps.text("wrk_kpiRatesSub", FarmOps.formatVolume(data.fertPerHa))
        g_sprayTypeManager = nil
        view = SPWK.build("inputs", {})
        data = FOTreatments.getInputs()
        r.none = view.kpis[5].value .. "|" .. tostring(data.fertPerHa) .. "|" .. tostring(data.limePerHa) .. "|" .. tostring(data.herbPerHa)
        g_sprayTypeManager = SPWK.saved.spray
        return r
    end)()""")
    check(out.solid == "FERTILIZER:1:true" and out.liquid.startswith("LIQUIDFERTILIZER:") and out.slurry == "LIQUIDMANURE:1:true",
          "WORK-103 fertilizer is counted as solid, liquid or slurry as the rule says", f"{out.solid} {out.liquid} {out.slurry}")
    est = WT("wrk_ratesEstimate")
    check(out.partial.startswith(est + "|216") and out.game == f"{WT('wrk_ratesGame')}|36|36|36" and out.gameSub
          and out.none == f"{est}|216|3240|291.6",
          "WORK-104 rates per hectare come from the game's spray types, else estimates; a tile says which",
          f"{out.partial} / {out.game} / {out.none}")

    # WORK-105 / 107 / 108 / 109: totals, prices, tiles, cards
    lua.execute("SPWK.inputsSetup()")
    out = lua.eval("""(function()
        FOData.invalidate()
        local data = FOTreatments.getInputs()
        local stock = FOStorage.getTotals()
        local ok, cost, short, seed, fert = true, 0, 0, 0, 0
        for _, t in ipairs(data.totals) do
            local s = stock[t.fillTypeIndex] or 0
            local want = math.max(0, t.need - s)
            if t.stock ~= s or math.abs(t.missing - want) > 1e-6 or math.abs(t.cost - want * t.price) > 1e-6
                or t.price ~= FOTreatments.buyPrice(t.fillTypeIndex) then ok = false end
            cost = cost + t.cost
            if t.missing > 0 then short = short + 1 end
            if t.kind == "seed" then seed = seed + t.need elseif t.kind == "fert" then fert = fert + t.need end
        end
        -- per good: the need is the sum of the fields'
        local fsum = 0
        for _, f in ipairs(data.fields) do fsum = fsum + f.fert end
        local ft = SPWK.total(data, "FERTILIZER")
        local r = {ok = ok, n = #data.totals, fertSum = ft ~= nil and math.abs(ft.need - fsum) < 1e-6}
        local view, c = SPWK.build("inputs", {})
        local cols = {}
        for _, col in ipairs(view.columns) do cols[#cols + 1] = col.key end
        r.cols = table.concat(cols, ",")
        r.sort = view.sort.key .. "," .. tostring(view.sort.desc)
        local k = view.kpis
        r.kpis = k[1].value .. "|" .. k[2].value .. "|" .. k[2].sub .. "|" .. k[3].value .. "|" .. k[4].value
        r.kpisWant = FarmOps.formatMoney(cost) .. "|" .. short .. "|" .. FarmOps.text("wrk_kpiShortInputsSub", #data.totals) .. "|"
            .. FarmOps.formatVolumeShort(seed) .. "|" .. FarmOps.formatVolumeShort(fert)
        -- the window: the most expensive first
        local state = FOScreen.instance:getTabState(FarmOps.getModule("work"), SPWK.tab("inputs"))
        state.view, state.sortKey = 1, nil
        FOScreen.open("work", "inputs")
        local costs, sorted, last = {}, true, 1e18
        for _, row in ipairs(FOScreen.instance.rows) do
            if row.sort.cost > last then sorted = false end
            last = row.sort.cost
        end
        r.sorted = sorted and #FOScreen.instance.rows == #data.totals
        -- a good's card
        local lt = SPWK.total(data, "LIME")
        local row = SPWK.row(view, lt.key)
        local d = view.detail(row, c)
        local labels = {}
        for _, l in ipairs(d.lines) do labels[#labels + 1] = l.label end
        r.cardLabels = table.concat(labels, "|")
        r.bar = math.abs(d.lines[2].bar - math.min(1, math.max(0, lt.stock / lt.need))) < 1e-6
        r.cardField = d.lines[7] ~= nil and d.lines[7].label == FOFields.displayName(FOFields.byId(2))
            and d.lines[7].value == FarmOps.formatVolumeShort(SPWK.inputRow(data, 2).lime)
        d.actions[1].run(row, c)
        r.actionText = d.actions[1].text
        r.opened = table.concat(c.opened, ";")
        -- Extra 2: per field
        local st = {}
        local v1, c1 = SPWK.build("inputs", st)
        r.extra1 = v1.tabAction.text
        v1.tabAction.run(c1)
        local v2, c2 = SPWK.build("inputs", st)
        local fcols = {}
        for _, col in ipairs(v2.columns) do fcols[#fcols + 1] = col.key end
        r.fcols = table.concat(fcols, ",")
        r.extra2 = v2.tabAction.text
        local f1 = SPWK.inputRow(data, 1)
        local row1 = SPWK.row(v2, 1)
        r.f1 = row1 ~= nil and table.concat({SPWK.text(row1.cells.crop), row1.cells.fert, SPWK.text(row1.cells.cost)}, "|") or "-"
        r.f1Want = "Wheat  " .. FarmOps.text("ui_yearShort", 3) .. "|" .. FarmOps.formatVolumeShort(f1.fert) .. " (3x)|"
            .. FarmOps.formatMoney(f1.cost)
        local fd = v2.detail(row1, c2)
        local fl = {}
        for _, l in ipairs(fd.lines) do fl[#fl + 1] = l.label end
        r.fieldCard = table.concat(fl, "|")
        r.f1cost = math.abs(f1.cost - (f1.seed * FOTreatments.buyPrice(f1.seedFill) + f1.fert * FOTreatments.buyPrice(data.fertIndex))) < 1e-6
        return r
    end)()""")
    check(out.ok and out.n >= 4 and out.fertSum and out.cols == "good,kind,need,stock,missing,price,cost",
          "WORK-105 totals per good: need, stock, missing amount, price and cost of the missing amount", f"{out.ok} {out.n} {out.cols}")
    check(out.sort == "cost,true" and out.sorted, "WORK-105 the most expensive first", out.sort)
    check(out.extra1 == WT("wrk_inputsView", WT("wrk_iview_totals")) and out.extra2 == WT("wrk_inputsView", WT("wrk_iview_fields"))
          and out.fcols == "field,crop,seed,fert,lime,herbicide,cost",
          "WORK-105, WORK-106 Extra 2 switches to Per field: next crop, seed, fertilizer, lime, herbicide and cost",
          f"{out.extra1} {out.extra2} {out.fcols}")
    check(out.f1 == out.f1Want and out.f1cost, "WORK-106 a field's row: next crop, fertilizer with passes, cost", f"{out.f1} vs {out.f1Want}")
    check(out.fieldCard == "|".join([WT("wrk_colNextCrop"), WT("wrk_input_seed"), WT("wrk_input_fert"), WT("wrk_input_lime"),
                                     WT("wrk_input_herbicide"), WT("wrk_colCostFull")]), "WORK-106 the field's card", out.fieldCard)
    check(out.kpis == out.kpisWant, "WORK-108 tiles: cost of what is missing, goods short of all, seed and fertilizer needed",
          f"{out.kpis} vs {out.kpisWant}")
    check(out.cardLabels.startswith("|".join([WT("wrk_colNeed"), WT("pln_colStock"), WT("pln_missing"), WT("pln_colPrice"),
                                              WT("wrk_colCost"), WT("wrk_usedOn")])) and out.bar and out.cardField,
          "WORK-109 a good's card: need, stock with a bar against the need, missing, price, cost and the fields that use it",
          f"{out.cardLabels} bar={out.bar} field={out.cardField}")
    check(out.actionText == WT("module_storage") and out.opened == "storage/goods/nil", "WORK-109 the card's button opens Storage",
          f"{out.actionText} {out.opened}")

    # WORK-107: prices
    out = lua.eval("""(function()
        local em = g_currentMission.economyManager
        local old = em.getCostPerLiter
        local lime = g_fillTypeManager:getFillTypeIndexByName("LIME")
        local a = FOTreatments.buyPrice(lime)
        em.getCostPerLiter = function(_, i) if i == lime then return 0.77 end return nil end
        local b = FOTreatments.buyPrice(lime)
        local c = FOTreatments.buyPrice(g_fillTypeManager:getFillTypeIndexByName("SEEDS"))
        em.getCostPerLiter = old
        return a .. "|" .. b .. "|" .. c .. "|" .. g_fillTypeManager:getFillTypeByName("SEEDS").pricePerLiter
    end)()""")
    parts = out.split("|")
    check(parts[0] == "0.5" and parts[1] == "0.77" and parts[2] == parts[3],
          "WORK-107 prices are the game's cost per liter, else the good's base price", out)


_wk_run("WORK inputs", _wk_inputs)

lua.execute("SPWK.restore()")
