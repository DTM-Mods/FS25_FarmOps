# Spec checks of the Machines module (docs/specs/machines.md, MACH-...). Runs inside tests/test_offline.py with its
# globals (lua, check, ...). The fakes are in tests/fake/machines.lua and zz_workshop.lua: farm 1 owns 12 machines
# (Fendt driven by the player with a Karat cultivator, a damaged John Deere at the workshop, a Massey almost out of fuel
# and very dirty, a Lexion run by helper Hans with its Convio header, a leased T7 with a spreader, a trailer, a plow on
# field 3, a seeder, a damaged mower); a pallet, farm 2's tractor and a contract seeder must not show.
# Every block builds the tabs with its own ctx (open / toast / confirm / askText are recorded) and puts back what it
# changed; the checks are collected in Lua (ck) and reported here.

_HMP_LUA = r"""
SPEC_HMP = SPEC_HMP or {}
local H = SPEC_HMP
function H.tab(moduleId, tabId)
    for _, t in ipairs(FarmOps.getModule(moduleId).tabs) do
        if t.id == tabId then return t end
    end
end
function H.ctx(state)
    local log = {opened = {}, toasts = {}, confirms = {}, asks = {}}
    local c = {state = state or {}, farmId = FarmOps.getFarmId(), now = FarmOps.now(), log = log}
    c.open = function(m, t, r) log.opened[#log.opened + 1] = {m = m, t = t, r = r} end
    c.toast = function(text, color) log.toasts[#log.toasts + 1] = {text = text, color = color} end
    c.confirm = function(text, fn) log.confirms[#log.confirms + 1] = {text = text, fn = fn} end
    c.askText = function(prompt, default, fn) log.asks[#log.asks + 1] = {prompt = prompt, default = default, fn = fn} end
    c.refresh = function() FOData.invalidate() end
    return c
end
function H.build(moduleId, tabId, state)
    FOData.invalidate()
    local c = H.ctx(state)
    return H.tab(moduleId, tabId).build(c), c
end
function H.row(view, key)
    for _, r in ipairs(view.rows or {}) do
        if r.key == key then return r end
    end
end
function H.text(v)
    if type(v) == "table" then return v.text end
    return v
end
function H.line(d, label)
    for _, l in ipairs(d ~= nil and d.lines or {}) do
        if l.label == label then return l end
    end
end
function H.lastToast(c)
    local t = c.log.toasts[#c.log.toasts]
    return t ~= nil and t.text or nil
end
function H.has(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end
function H.keys(view)
    local k = {}
    for _, r in ipairs(view.rows or {}) do k[#k + 1] = r.key end
    table.sort(k)
    return table.concat(k, ",")
end
"""
lua.execute(_HMP_LUA)


def _hmp_run(name, code):
    """runs a Lua block with ck(cond, message, detail); a Lua error is one failed check"""
    try:
        res = lua.eval("(function() local R = {} local function ck(c, m, d) R[#R + 1] = {ok = c and true or false, m = m, "
                       "d = tostring(d)} end local H, T, F = SPEC_HMP, FarmOps.text, FarmOps " + code + " return R end)()")
    except Exception as e:  # a block that breaks: one failure, the other blocks still run
        check(False, f"{name}: the check block runs", str(e).splitlines()[0][:300])
        return
    for i in range(1, len(res) + 1):
        r = res[i]
        check(bool(r.ok), r.m, r.d)


# ---------------------------------------------------------------------------------------------------------------------
# the fleet: which machines, levels, status
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines fleet", r"""
    FarmOps.settings.serviceAnywhere = false
    fakeMachines.deere.rootNode.x, fakeMachines.deere.rootNode.z = 20, 40
    FOData.invalidate()
    local all = FOFleet.getAll()
    local keys = {}
    for _, e in ipairs(all) do keys[#keys + 1] = e.key end
    table.sort(keys)
    local want = {}
    for _, u in ipairs({"01", "02", "03", "04", "05", "06", "07", "08", "13", "14", "15", "16"}) do want[#want + 1] = "vvehicle" .. u end
    table.sort(want)
    ck(table.concat(keys, ",") == table.concat(want, ","),
       "MACH-003 the fleet is the farm's own 12 machines: no pallet, no other farm's tractor, no contract machine", table.concat(keys, ","))
    -- shop previews and big bags are left out too
    local preview = {getOwnerFarmId = function() return 1 end, getPropertyState = function() return VehiclePropertyState.SHOP_CONFIG end}
    local bigBag = {getOwnerFarmId = function() return 1 end, spec_bigBag = {}}
    local own = {getOwnerFarmId = function() return 1 end, getPropertyState = function() return VehiclePropertyState.OWNED end}
    ck(not FOFleet.isOwnMachine(preview, 1) and not FOFleet.isOwnMachine(bigBag, 1) and FOFleet.isOwnMachine(own, 1)
       and not FOFleet.isOwnMachine(own, 2), "MACH-003 shop previews and big bags are not machines; another farm's are not own")

    -- MACH-004 levels
    local L = FOFleet.levelRole
    ck(L(0.6) == "bad" and L(0.599) == "warn" and L(0.3) == "warn" and L(0.299) == "good",
       "MACH-004 damage / wear / dirt: red from 60 %, orange from 30 %, else green", L(0.6) .. L(0.599) .. L(0.3) .. L(0.299))
    ck(L(0.4, true) == "bad" and L(0.41, true) == "warn" and L(0.7, true) == "warn" and L(0.71, true) == "good",
       "MACH-004 fuel the other way round: red up to 40 %, orange up to 70 %, else green",
       L(0.4, true) .. L(0.41, true) .. L(0.7, true) .. L(0.71, true))
    local view = H.build("machines", "fleet")
    local deere = H.row(view, "vvehicle03")
    local massey = H.row(view, "vvehicle04")
    ck(deere.cells.damage.color == "bad" and massey.cells.fuel.color == "bad" and H.row(view, "vvehicle07").cells.fuel.color == "good",
       "MACH-004 the Fleet bars use these colors (68 % damage red, 7 % fuel red, 90 % fuel green)")

    -- MACH-005 status
    local by = {}
    for _, e in ipairs(all) do by[e.key] = e end
    ck(FOFleet.statusText(by.vvehicle05) == T("mach_status_helper"), "MACH-005 a machine with a helper is Helper working",
       FOFleet.statusText(by.vvehicle05))
    ck(FOFleet.statusText(by.vvehicle01) == T("mach_status_inUse"), "MACH-005 a driven machine is In use", FOFleet.statusText(by.vvehicle01))
    ck(FOFleet.statusText(by.vvehicle15) == T("mach_status_attached", "New Holland T7.315 HD"),
       "MACH-005 an implement on a parked tractor is On <that machine>", FOFleet.statusText(by.vvehicle15))
    ck(FOFleet.statusText(by.vvehicle07) == T("mach_status_leased"), "MACH-005 a parked leased machine is Leased",
       FOFleet.statusText(by.vvehicle07))
    ck(FOFleet.statusText(by.vvehicle14) == T("mach_status_idle"), "MACH-005 anything else is Parked", FOFleet.statusText(by.vvehicle14))

    -- MACH-010 rows
    ck(#view.rows == 12, "MACH-010 Fleet has one row per machine", #view.rows)
    local cols = {}
    for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
    ck(table.concat(cols, ",") == "name,category,damage,fuel,hours,value,status", "MACH-010 Fleet columns", table.concat(cols, ","))
    local t7 = H.row(view, "vvehicle07")
    ck(H.text(t7.cells.value) == T("mach_status_leased") and H.text(deere.cells.value) == F.formatMoney(by.vvehicle03.value),
       "MACH-010 the value is the dealer's price, Leased for leased machines", H.text(t7.cells.value))
    ck(deere.cells.hours == F.formatHours(2210) and H.text(deere.cells.category) == "Medium tractors"
       and H.text(deere.cells.status) == T("mach_status_idle"), "MACH-010 a row shows hours, category and status", deere.cells.hours)
    ck(view.sort.key == "category", "MACH-010 Fleet is sorted by category", view.sort.key)

    -- MACH-011 tiles
    local value, daily, attention = 0, 0, 0
    for _, e in ipairs(all) do
        value = value + e.value
        daily = daily + e.dailyCost
        if #FOFleet.problems(e) > 0 then attention = attention + 1 end
    end
    local k = view.kpis
    ck(k[1].value == "12" and k[1].sub == T("mach_kpiMachinesSub", 5, 7), "MACH-011 tile: 12 machines, 5 vehicles and 7 implements",
       k[1].value .. " " .. k[1].sub)
    ck(k[2].value == F.formatMoney(value, true), "MACH-011 tile: the fleet value", k[2].value)
    ck(k[3].value == "4", "MACH-011 tile: machines working (helper or driven: Lexion, Convio, Fendt, Karat)", k[3].value)
    ck(k[4].value == tostring(attention) and attention == 6, "MACH-011 tile: machines that need attention", k[4].value)
    ck(k[5].value == F.formatMoney(daily), "MACH-011 tile: the daily costs", k[5].value)

    -- MACH-012 filter
    local counts = {}
    local state = {}
    for i = 1, 5 do
        local v = H.build("machines", "fleet", state)
        counts[#counts + 1] = #v.rows
        v.tabAction.run(H.ctx(state))
    end
    ck(table.concat(counts, ",") == "12,5,7,4,1" and state.filter == 1,
       "MACH-012 Extra 2 cycles All / Vehicles / Implements / Working / Leased and back", table.concat(counts, ","))
""")

# ---------------------------------------------------------------------------------------------------------------------
# a machine's card
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines card", r"""
    FOData.invalidate()
    local view = H.build("machines", "fleet")
    local d = view.detail(H.row(view, "vvehicle01"), H.ctx())
    local labels = {}
    for _, l in ipairs(d.lines) do labels[#labels + 1] = l.label end
    local want = {T("mach_colStatus"), T("mach_colCategory"), T("mach_colDamage"), T("mach_colWear"), T("mach_dirt"), T("mach_colFuel"),
                  T("mach_colHours"), T("mach_colAge"), T("mach_colValue"), T("mach_colUpkeep"), T("mach_service"), T("mach_where"),
                  T("mach_implements")}
    ck(table.concat(labels, "|") == table.concat(want, "|"),
       "MACH-013 the card shows status, category, damage, wear, dirt, fuel, hours, age, value, upkeep, service prices, where, implements",
       table.concat(labels, "|"))
    ck(H.line(d, T("mach_colStatus")).value == T("mach_inUseBy", "Player One"), "MACH-013 the status says who drives it",
       H.line(d, T("mach_colStatus")).value)
    ck(H.line(d, T("mach_implements")).value == "Lemken Karat 12", "MACH-013 what hangs on it")
    local e = FOFleet.byKey("vvehicle01")
    ck(H.line(d, T("mach_service")).value == F.formatMoney(e.repairPrice) .. "  ·  " .. F.formatMoney(e.repaintPrice),
       "MACH-013 the repair and repaint prices")
    ck(H.line(d, T("mach_where")).value == T("mach_notAtWorkshop"), "MACH-013 where it could be serviced",
       H.line(d, T("mach_where")).value)
    ck(d.actions[1].text == T("mach_repair") and d.actions[2].text == T("ui_showOnMap") and d.actions[3].text == T("mach_enter"),
       "MACH-013 buttons Repair, Show on map, Get in")
    local karat = view.detail(H.row(view, "vvehicle02"), H.ctx())
    ck(H.line(karat, T("mach_attachedTo")) ~= nil and H.line(karat, T("mach_attachedTo")).value == "Fendt 942 Vario",
       "MACH-013 what it hangs on")
    local t7 = view.detail(H.row(view, "vvehicle07"), H.ctx())
    local lease = H.line(t7, T("mach_colLeasing"))
    local te = FOFleet.byKey("vvehicle07")
    ck(lease ~= nil and H.line(t7, T("mach_colValue")) == nil
       and lease.value == T("mach_perDay", F.formatMoney(te.leasePerDay)) .. "  ·  " .. T("mach_perHour", F.formatMoney(te.leasePerHour)),
       "MACH-013 a leased machine shows leasing per day and hour instead of value and upkeep")
    local massey = view.detail(H.row(view, "vvehicle04"), H.ctx())
    local mfuel = FOFleet.byKey("vvehicle04").fuel
    ck(mfuel < 0.1 and string.find(massey.notes, T("mach_reasonFuel", F.formatPercent(mfuel)), 1, true) ~= nil
       and string.find(massey.notes, T("mach_reasonDirt", F.formatPercent(0.86)), 1, true) ~= nil,
       "MACH-013 the card says what the machine needs", massey.notes)

    -- MACH-046 Show on map: Map > Machines at the machine (an implement: at its tractor)
    local c = H.ctx()
    d.actions[2].run(nil, c)
    karat.actions[2].run(nil, c)
    ck(#c.log.opened == 2 and c.log.opened[1].m == "map" and c.log.opened[1].t == "machines" and c.log.opened[1].r == "vvehicle01"
       and c.log.opened[2].r == "vvehicle01", "MACH-046 Show on map opens Map > Machines at the machine (an implement at its tractor)")

    -- MACH-140 the fleet's keys are "v" + the unique id, the Map's own keys
    local mapView = H.build("map", "machines")
    local same = true
    for _, x in ipairs(FOFleet.getAll()) do
        if x.key ~= "v" .. x.vehicle:getUniqueId() then same = false end
    end
    ck(same and H.row(mapView, "vvehicle01") ~= nil and H.row(mapView, "vvehicle05") ~= nil,
       "MACH-140 the fleet's keys are \"v\" + the game's unique id, the keys of Map > Machines")
""")

# ---------------------------------------------------------------------------------------------------------------------
# availability and the job matcher
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines availability", r"""
    FOData.invalidate()
    local A = function(k) return FOFleet.availability(FOFleet.byKey(k)) end
    ck(A("vvehicle05") == "helper" and A("vvehicle06") == "helper", "MACH-020 a machine with a helper (and its header) is Helper")
    ck(A("vvehicle01") == "driven" and A("vvehicle02") == "driven", "MACH-020 a driven machine (and what hangs on it) is Driven")
    ck(A("vvehicle03") == "damaged" and A("vvehicle16") == "damaged", "MACH-020 68 % and 65 % damage: Too damaged")
    ck(A("vvehicle15") == "attached", "MACH-020 an implement on a free tractor is hitched", A("vvehicle15"))
    ck(A("vvehicle14") == "free" and A("vvehicle04") == "free", "MACH-020 the others are Free")
    local seeder = fakeMachines.seeder
    seeder.spec_wearable.damage = 0.6
    FOData.invalidate()
    local at60 = A("vvehicle14")
    seeder.spec_wearable.damage = 0.599
    FOData.invalidate()
    local below = A("vvehicle14")
    seeder.spec_wearable.damage = 0.1
    FOData.invalidate()
    ck(at60 == "damaged" and below == "free", "MACH-020 too damaged from 60 %", at60 .. " " .. below)

    local view = H.build("machines", "availability")
    local cols = {}
    for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
    ck(table.concat(cols, ",") == "name,role,avail,task,place,fuel", "MACH-021 columns role, availability, task, place, fuel",
       table.concat(cols, ","))
    local fendt, lexion, spreader, plow = H.row(view, "vvehicle01"), H.row(view, "vvehicle05"), H.row(view, "vvehicle15"), H.row(view, "vvehicle13")
    ck(H.text(fendt.cells.task) == T("mach_inUseBy", "Player One"), "MACH-021 the task of a driven machine: who drives it",
       H.text(fendt.cells.task))
    ck(string.find(H.text(lexion.cells.task), "Hans: ", 1, true) == 1, "MACH-021 the task of a helper's machine: helper and job",
       H.text(lexion.cells.task))
    ck(H.text(spreader.cells.task) == T("mach_status_attached", "New Holland T7.315 HD"), "MACH-021 an implement: what it hangs on",
       H.text(spreader.cells.task))
    ck(H.text(plow.cells.avail) == T("mach_avail_free") and H.text(plow.cells.place) == FOFleet.locate(FOFleet.byKey("vvehicle13")).text,
       "MACH-021 availability and place", H.text(plow.cells.place))
    ck(H.text(H.row(view, "vvehicle04").cells.fuel) == F.formatPercent(FOFleet.byKey("vvehicle04").fuel), "MACH-021 fuel",
       H.text(H.row(view, "vvehicle04").cells.fuel))

    local k = view.kpis
    ck(k[1].value == "2 / 4" and k[1].sub == T("mach_kpiStrongest", 313),
       "MACH-022 tile: 2 of 4 tractors free (the Massey and the leased T7), the strongest has 313 hp", k[1].value .. " " .. k[1].sub)
    ck(k[2].value == "3 / 6", "MACH-022 tile: free implements (plow, seeder, spreader of 6)", k[2].value)
    ck(k[3].value == "4" and k[4].value == "2" and k[5].value == "12", "MACH-022 tiles: working, too damaged, all machines",
       k[3].value .. " " .. k[4].value .. " " .. k[5].value)

    -- MACH-028 the machine card
    local d = view.detail(plow, H.ctx())
    local c = FOFleet.caps(FOFleet.byKey("vvehicle13"))
    ck(H.line(d, T("mach_widthSpeed")).value == "2.5 m  ·  " .. T("mach_kmh", 12), "MACH-028 the card shows width and speed",
       H.line(d, T("mach_widthSpeed")).value)
    ck(H.line(d, T("mach_needsPower")).value == T("mach_hp", 180), "MACH-028 an implement: the power it needs")
    local fd = view.detail(fendt, H.ctx())
    ck(H.line(fd, T("mach_power")).value == T("mach_hp", 415), "MACH-028 a tractor: its power", H.line(fd, T("mach_power")).value)
    local measured = FOFleetLog.fuelPerHour(FOFleet.byKey("vvehicle01"))
    ck(measured ~= nil and H.line(fd, T("mach_fuelPerHour")).value == T("mach_lph", F.formatNumber(measured, 1)) .. "  ·  " .. T("mach_measured"),
       "MACH-028 fuel per hour measured by the server's fleet log", H.line(fd, T("mach_fuelPerHour")).value)
    -- without a fleet log the fuel per hour is estimated
    FOData.cache["fleetlog.history.1"] = {time = g_time, value = {}}
    local est = view.detail(fendt, H.ctx())
    local lph = FOFleet.caps(FOFleet.byKey("vvehicle01")).fuelLph
    FOData.invalidate()
    ck(H.line(est, T("mach_fuelPerHour")).value == T("mach_lph", F.formatNumber(lph, 1)) .. "  ·  " .. T("mach_estimated"),
       "MACH-028 too little logged: fuel per hour estimated", H.line(est, T("mach_fuelPerHour")).value)
    ck(H.line(fd, T("mach_colDamage")) ~= nil and H.line(fd, T("mach_colFuel")) ~= nil, "MACH-028 the card shows damage and fuel")
    ck(d.actions[1].text == T("mach_enter") and d.actions[2].text == T("ui_showOnMap") and d.actions[3].text == T("mach_targetSet"),
       "MACH-028 buttons Get in, Show on map, Map target")
""")

_hmp_run("machines job matcher", r"""
    -- a made-up fleet: what each machine can do is put into the capability cache directly
    local function machine(key, caps, fields)
        local v = {}
        FOFleet.capCache[v] = caps
        local e = {key = key, name = key, vehicle = v, isMotorized = caps.powerHp ~= nil or caps.isCombine == true}
        for k, x in pairs(fields or {}) do e[k] = x end
        return e
    end
    local list = {
        machine("tractor", {kinds = {}, isTractor = true, powerHp = 200, speed = 40}),
        machine("readySlow", {kinds = {plow = true}, width = 3, speed = 10, neededHp = 100}),
        machine("readyFast", {kinds = {plow = true}, width = 6, speed = 10, neededHp = 100}),
        machine("weak", {kinds = {plow = true}, width = 4, speed = 10, neededHp = 500}),
        machine("damaged", {kinds = {plow = true}, width = 4, speed = 10, neededHp = 100}, {damage = 0.7}),
        machine("busy", {kinds = {plow = true}, width = 4, speed = 10, neededHp = 100}, {isControlled = true}),
        machine("noCombine", {kinds = {plow = true}, isCutter = true, width = 4, speed = 10}),
    }
    local saved = FOSettings.get("machJobEfficiency")
    FarmOps.settings.machJobEfficiency = 0.6
    local best = FOFleet.matchJob("plow", 12, list)
    local order = {}
    for _, s in ipairs(best.sets) do order[#order + 1] = s.implement.key end
    ck(table.concat(order, ",") == "readyFast,readySlow,weak,damaged,busy,noCombine",
       "MACH-024 sets: ready (fastest first), tractor too weak, damaged, in use, missing a machine", table.concat(order, ","))
    local states = {}
    for _, s in ipairs(best.sets) do states[#states + 1] = (FOFleet.setProblem(s)) end
    ck(table.concat(states, "|") == table.concat({T("mach_job_ready"), T("mach_job_ready"), T("mach_job_weak"), T("mach_job_damaged"),
       T("mach_job_busy"), T("mach_job_noCombine")}, "|"), "MACH-025 states Ready, Tractor too weak, Damaged, In use, No combine",
       table.concat(states, "|"))
    ck(math.abs(best.rate - 6 * 10 * 0.6 / 10) < 1e-9 and math.abs(best.hours - 12 / best.rate) < 1e-9,
       "MACH-026 rate = width x speed x the setting machJobEfficiency / 10 (ha/h); hours = area / rate", best.rate)
    FarmOps.settings.machJobEfficiency = 0.9
    local fast = FOFleet.matchJob("plow", 12, list)
    FarmOps.settings.machJobEfficiency = saved
    ck(math.abs(fast.rate - 6 * 10 * 0.9 / 10) < 1e-9, "MACH-026 the efficiency setting changes the rate", fast.rate)
    local def = FOSettings.byKey.machJobEfficiency
    ck(def ~= nil and def.default == 0.8 and table.concat(def.choices, ",") == "0.6,0.7,0.8,0.9",
       "MACH-026 the setting machJobEfficiency: 60 to 90 %, default 80 %")
    local none = FOFleet.matchJob("plow", 5, {})
    local noTractor = FOFleet.matchJob("plow", 5, {list[3]})
    ck((FOFleet.setProblem(none)) == T("mach_job_noImplement") and (FOFleet.setProblem(noTractor)) == T("mach_job_noTractor"),
       "MACH-025 states No machine and No tractor")

    -- MACH-023 / MACH-027 the Work view
    local state = {}
    local v0 = H.build("machines", "availability", state)
    v0.tabAction.run(H.ctx(state))
    local view = H.build("machines", "availability", state)
    local waiting = {}
    for _, info in ipairs(FOFields.getOwn()) do
        for _, need in ipairs(info.needs or {}) do
            waiting[need.key] = (waiting[need.key] or 0) + (info.areaHa or 0)
        end
    end
    local covered, total = 0, 0
    local okRows = true
    for _, kind in ipairs(FOFleet.KINDS) do
        local row = H.row(view, "kind_" .. kind)
        local m = FOFleet.matchJob(kind, waiting[kind], FOFleet.getAll())
        if waiting[kind] ~= nil then
            total = total + 1
            if m.ok then covered = covered + 1 end
            if row == nil or H.text(row.cells.waiting) == "-" then okRows = false end
            if m.ok and H.text(row.cells.hours) ~= F.formatHours(waiting[kind] / m.rate) then okRows = false end
        end
        if row ~= nil and m.ok and (H.text(row.cells.best) ~= m.names or H.text(row.cells.rate) ~= T("mach_haPerHour", F.formatNumber(m.rate, 1))) then
            okRows = false
        end
    end
    ck(okRows and H.row(view, "kind_cultivate") ~= nil and H.text(H.row(view, "kind_cultivate").cells.best) == "Fendt 942 Vario + Lemken Karat 12",
       "MACH-023 Work: per kind of field work the best set, its rate, and the area and hours of the waiting field jobs")
    ck(view.kpis[5].value == string.format("%d / %d", covered, total) and total > 0,
       "MACH-027 a tile shows for how many kinds of waiting work the farm has a machine set", view.kpis[5].value)
""")

# ---------------------------------------------------------------------------------------------------------------------
# location
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines location", r"""
    local seeder = fakeMachines.seeder
    local sx, sz = seeder.rootNode.x, seeder.rootNode.z
    local function place(x, z)
        seeder.rootNode.x, seeder.rootNode.z = x, z
        FOData.invalidate()
        return FOFleet.locate(FOFleet.byKey("vvehicle14"))
    end
    local field3 = FOFields.byFarmland(3)
    local p = place(-150, 100)
    ck(p.kind == "field" and p.text == T("mach_place_field", tostring(field3.name)), "MACH-040 standing on field ground: Field N", p.text)
    local ground = fieldDefs[3].ground
    fieldDefs[3].ground = FieldGroundType.NONE
    p = place(-150, 100)
    fieldDefs[3].ground = ground
    ck(p.text == T("mach_place_near", tostring(field3.name)), "MACH-040 on the farmland but not field ground: Next to field N", p.text)
    local byFarmland = FOFields.byFarmland
    FOFields.byFarmland = function() return nil end
    fieldDefs[3].ground = FieldGroundType.NONE
    p = place(-150, 100)
    fieldDefs[3].ground = ground
    FOFields.byFarmland = byFarmland
    ck(p.text == T("mach_place_farmland", "3"), "MACH-040 a farmland without a field: Farmland N", p.text)
    p = place(-190, 310)
    ck(p.kind == "building" and p.text == T("mach_place_at", "Grain Mill"), "MACH-040 within 60 m of an own building: At <building>", p.text)
    p = place(-200, 300 + 61)
    ck(p.kind ~= "building", "MACH-040 61 m from the building: not at it", p.text)
    p = place(900, 900)
    ck(p.kind == "open" and p.text == T("mach_place_open"), "MACH-040 elsewhere: Open country", p.text)
    place(sx, sz)
    local deere = FOFleet.locate(FOFleet.byKey("vvehicle03"))
    ck(deere.text == T("mach_place_at", "Farm workshop"), "MACH-040 at a workshop: At <workshop>", deere.text)
    local spreader = FOFleet.locate(FOFleet.byKey("vvehicle15"))
    ck(spreader.x == fakeMachines.t7.rootNode.x and spreader.z == fakeMachines.t7.rootNode.z,
       "MACH-040 an implement is where its tractor is")

    -- MACH-041 distance, direction, map target
    local D = FOFleet.direction
    ck(D(0, 0, 0, -10) == "N" and D(0, 0, 10, 0) == "E" and D(0, 0, 0, 10) == "S" and D(0, 0, -10, 0) == "W"
       and D(0, 0, 10, -10) == "NE" and D(0, 0, -10, 10) == "SW", "MACH-041 compass directions (north is -z)")
    local saved = g_currentMission.currentMapTargetHotspot
    g_currentMission.currentMapTargetHotspot = fakeMachines.deere.mapHotspot
    local view = H.build("machines", "location")
    local row = H.row(view, "vvehicle03")
    local loc = FOFleet.locate(FOFleet.byKey("vvehicle03"))
    ck(H.text(row.cells.distance) == F.formatDistance(loc.distance) and H.text(row.cells.direction) == T("mach_dir_" .. loc.direction),
       "MACH-041 distance and direction from the player", H.text(row.cells.distance) .. " " .. H.text(row.cells.direction))
    ck(H.text(row.cells.target) == T("mach_targetMark") and H.text(H.row(view, "vvehicle04").cells.target) == "",
       "MACH-041 the map target is marked")
    ck(view.sort.key == "distance" and row.sort.distance == loc.distance, "MACH-041 the nearest first")

    -- MACH-043 tiles
    local onField, yard, away, nearest, nearestName = 0, 0, 0, nil, nil
    for _, e in ipairs(FOFleet.getAll()) do
        local q = FOFleet.locate(e)
        if q.kind == "field" then onField = onField + 1
        elseif q.kind == "building" or q.kind == "workshop" then yard = yard + 1
        else away = away + 1 end
        if e.rootKey == nil and (nearest == nil or q.distance < nearest) then nearest, nearestName = q.distance, e.name end
    end
    local k = view.kpis
    ck(k[1].value == tostring(onField) and k[2].value == tostring(yard) and k[3].value == tostring(away) and onField == 6 and yard == 1,
       "MACH-043 tiles: on a field, at the yard, away", k[1].value .. " " .. k[2].value .. " " .. k[3].value)
    ck(k[4].value == F.formatDistance(nearest) and k[4].sub == nearestName, "MACH-043 tile: the nearest machine", k[4].sub)
    ck(k[5].sub == "John Deere 6R 250", "MACH-043 tile: the current map target", k[5].sub)
    g_currentMission.currentMapTargetHotspot = saved

    -- MACH-042 filters
    local state, counts = {}, {}
    for i = 1, 4 do
        local v = H.build("machines", "location", state)
        counts[#counts + 1] = #v.rows
        v.tabAction.run(H.ctx(state))
    end
    local vehicles = 0
    for _, e in ipairs(FOFleet.getAll()) do if e.rootKey == nil then vehicles = vehicles + 1 end end
    ck(table.concat(counts, ",") == table.concat({12, vehicles, onField, away}, ",") and state.filter == 1,
       "MACH-042 Extra 2 cycles All / Vehicles / On a field / Away from the yard", table.concat(counts, ","))
""")

# ---------------------------------------------------------------------------------------------------------------------
# attention, service, repairs
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines attention", r"""
    FOData.invalidate()
    local view = H.build("machines", "attention")
    ck(H.keys(view) == "vvehicle03,vvehicle04,vvehicle05,vvehicle06,vvehicle08,vvehicle16",
       "MACH-060 Attention: damage over 30 %, fuel under 15 % or dirt over 70 % (not the 12 % / 64 % Fendt)", H.keys(view))
    local massey = H.row(view, "vvehicle04")
    ck(H.text(massey.cells.reason) == T("mach_reasonFuel", F.formatPercent(FOFleet.byKey("vvehicle04").fuel)) .. ", " .. T("mach_reasonDirt", F.formatPercent(0.86)),
       "MACH-060 the reasons, worst first", H.text(massey.cells.reason))
    ck(view.sort.key == "reason" and H.row(view, "vvehicle03").sort.reason < H.row(view, "vvehicle08").sort.reason,
       "MACH-060 the worst first (68 % damage before 40 %)")
    -- 30 % exactly is not over 30 %
    fakeMachines.seeder.spec_wearable.damage = 0.3
    local at30 = H.row(H.build("machines", "attention"), "vvehicle14")
    fakeMachines.seeder.spec_wearable.damage = 0.31
    local over = H.row(H.build("machines", "attention"), "vvehicle14")
    fakeMachines.seeder.spec_wearable.damage = 0.1
    FOData.invalidate()
    ck(at30 == nil and over ~= nil, "MACH-060 damage over 30 %")
    local repair = 0
    for _, key in ipairs({"vvehicle03", "vvehicle05", "vvehicle06", "vvehicle08", "vvehicle16"}) do repair = repair + FOFleet.byKey(key).repairPrice end
    local k = view.kpis
    ck(k[1].value == "6" and k[2].value == "5" and k[3].value == "1" and k[4].value == "1",
       "MACH-061 tiles: need something, damaged, low on fuel, dirty", k[1].value .. k[2].value .. k[3].value .. k[4].value)
    ck(k[5].value == F.formatMoney(repair), "MACH-061 tile: the repair cost of the damaged ones", k[5].value)
""")

_hmp_run("machines service", r"""
    FarmOps.settings.serviceAnywhere = false
    fakeMachines.deere.rootNode.x, fakeMachines.deere.rootNode.z = 20, 40
    local view = H.build("machines", "service")
    ck(#view.rows == 12, "MACH-070 Service lists every machine that can take damage or wear", #view.rows)
    local cols = {}
    for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
    ck(table.concat(cols, ",") == "name,damage,wear,where,repair,repaint,total" and view.sort.key == "total" and view.sort.desc == true,
       "MACH-070 damage, wear, where, repair, repaint and total; the most expensive first", table.concat(cols, ","))
    local d = FOFleet.byKey("vvehicle03")
    local drow = H.row(view, "vvehicle03")
    ck(H.text(drow.cells.repair) == F.formatMoney(d.repairPrice) and H.text(drow.cells.total) == F.formatMoney(d.repairPrice + d.repaintPrice),
       "MACH-070 the repair price and the total", H.text(drow.cells.total))
    ck(H.row(view, "vvehicle01").sort.total == FOFleet.byKey("vvehicle01").repairPrice + FOFleet.byKey("vvehicle01").repaintPrice,
       "MACH-070 sorted by the total")

    -- MACH-072 at a workshop: listed by the workshop's area, or within 25 m of its trigger
    ck(FOFleet.getWorkshop(fakeMachines.deere) ~= nil, "MACH-072 a machine the workshop's area lists is at the workshop")
    local seeder = fakeMachines.seeder
    local sx, sz = seeder.rootNode.x, seeder.rootNode.z
    seeder.rootNode.x, seeder.rootNode.z = 424, 400
    FOData.invalidate()
    local near = FOFleet.getWorkshop(seeder)
    seeder.rootNode.x = 426
    FOData.invalidate()
    local far = FOFleet.getWorkshop(seeder)
    seeder.rootNode.x, seeder.rootNode.z = sx, sz
    FOData.invalidate()
    ck(near ~= nil and far == nil, "MACH-072 within 25 m of the workshop's trigger counts, 26 m does not")
    -- an implement counts when the machine it hangs on is at the workshop
    local t7 = fakeMachines.t7
    local tx, tz = t7.rootNode.x, t7.rootNode.z
    t7.rootNode.x, t7.rootNode.z = 410, 400
    fakeMachines.spreader.rootVehicle = t7   -- the game's vehicle.rootVehicle (the fake has none)
    FOData.invalidate()
    local hitched = FOFleet.canService(FOFleet.byKey("vvehicle15").vehicle)
    t7.rootNode.x, t7.rootNode.z = tx, tz
    local away = FOFleet.canService(FOFleet.byKey("vvehicle15").vehicle)
    fakeMachines.spreader.rootVehicle = nil
    FOData.invalidate()
    ck(hitched == true and away == false, "MACH-071 an implement may be serviced while the machine it hangs on stands at a workshop")

    -- MACH-073 the service column and the buttons away from a workshop
    view = H.build("machines", "service")
    ck(H.text(H.row(view, "vvehicle03").cells.where) == T("mach_atWorkshop") and H.text(H.row(view, "vvehicle13").cells.where) == T("mach_notAtWorkshop"),
       "MACH-073 the service column: At workshop / Not at a workshop")
    local plow = view.detail(H.row(view, "vvehicle13"), H.ctx())
    ck(plow.actions[1].enabled == false and plow.actions[2].enabled == false, "MACH-073 away from a workshop Repair and Repaint are disabled")
    ck(string.find(plow.notes, T("mach_serviceHint"), 1, true) ~= nil, "MACH-073 the card says repairs work at a workshop or the dealer")
    local c = H.ctx()
    local sent = #sentToServer
    plow.actions[1].run(nil, c)
    ck(H.lastToast(c) == T("mach_needWorkshop", "Lemken Juwel 8") and #sentToServer == sent and #c.log.confirms == 0,
       "MACH-073 a repair asked for anyway says to bring the machine there", H.lastToast(c))
    FarmOps.settings.serviceAnywhere = true
    view = H.build("machines", "service")
    local anywhere = H.text(H.row(view, "vvehicle13").cells.where)
    local enabled = view.detail(H.row(view, "vvehicle13"), H.ctx()).actions[1].enabled
    FarmOps.settings.serviceAnywhere = false
    ck(anywhere == T("mach_anywhere") and enabled == true, "MACH-073 with Repair from anywhere: Anywhere, buttons enabled", anywhere)

    -- MACH-074 repair and repaint at the workshop
    view = H.build("machines", "service")
    local dd = view.detail(H.row(view, "vvehicle03"), H.ctx())
    c = H.ctx()
    dd.actions[1].run(nil, c)
    local price = fakeMachines.deere:getRepairPrice()
    ck(#c.log.confirms == 1 and c.log.confirms[1].text == T("mach_confirmRepair", "John Deere 6R 250", F.formatMoney(price)),
       "MACH-074 Repair asks Yes / No with the machine and the price", c.log.confirms[1] and c.log.confirms[1].text)
    ck(#sentToServer == sent, "MACH-074 nothing is sent before Yes")
    c.log.confirms[1].fn()
    local ev = sentToServer[#sentToServer]
    ck(#sentToServer == sent + 1 and ev.kind == "WearableRepairEvent" and ev.vehicle == fakeMachines.deere and ev.atSellingPoint == true,
       "MACH-074 after Yes the game's own WearableRepairEvent goes to the server")
    ck(H.lastToast(c) == T("mach_repairSent", "John Deere 6R 250"), "MACH-074 and it says so")
    c = H.ctx()
    dd.actions[2].run(nil, c)
    c.log.confirms[1].fn()
    ev = sentToServer[#sentToServer]
    ck(ev.kind == "WearableRepaintEvent" and ev.vehicle == fakeMachines.deere, "MACH-074 Repaint sends the game's WearableRepaintEvent")
    while #sentToServer > sent do table.remove(sentToServer) end
    local money = farms[1].money
    farms[1].money = 10
    c = H.ctx()
    dd.actions[1].run(nil, c)
    farms[1].money = money
    ck(H.lastToast(c) == T("mach_noMoney", F.formatMoney(price)) and #c.log.confirms == 0, "MACH-074 Repair refuses when the farm cannot pay",
       H.lastToast(c))
    local damage = fakeMachines.deere.spec_wearable.damage
    fakeMachines.deere.spec_wearable.damage = 0
    c = H.ctx()
    dd.actions[1].run(nil, c)
    fakeMachines.deere.spec_wearable.damage = damage
    ck(H.lastToast(c) == T("mach_nothingToRepair") and #c.log.confirms == 0 and #sentToServer == sent,
       "MACH-074 Repair refuses when there is nothing to repair", H.lastToast(c))

    -- MACH-077 tiles
    view = H.build("machines", "service")
    local repairSum, repaintSum, over10 = 0, 0, 0
    for _, e in ipairs(FOFleet.getAll()) do
        repairSum = repairSum + e.repairPrice
        repaintSum = repaintSum + e.repaintPrice
        if e.repairPrice >= 1 and e.damage >= 0.1 then over10 = over10 + 1 end
    end
    local k = view.kpis
    ck(k[1].value == F.formatMoney(repairSum) and k[1].sub == T("mach_kpiRepairSub", over10) and over10 == 8,
       "MACH-077 tile: the repair total and the machines over 10 % damage", k[1].sub)
    ck(k[2].value == F.formatMoney(repaintSum) and k[3].value == F.formatMoney(repairSum + repaintSum),
       "MACH-077 tiles: the repaint total and both together")
    ck(k[4].value == F.formatMoney(F.getBalance()) and k[4].color == "good", "MACH-077 tile: the farm's balance")
    farms[1].money = repairSum - 1
    local low = H.build("machines", "service").kpis[4].color
    farms[1].money = money
    FOData.invalidate()
    ck(low == "bad", "MACH-077 the balance is red when it is below the repair total", low)
""")

# ---------------------------------------------------------------------------------------------------------------------
# helpers
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines helpers", r"""
    FOData.invalidate()
    local view = H.build("machines", "helpers")
    ck(#view.rows == 1 and view.rows[1].key == "job7", "MACH-090 Helpers lists only the farm's running helpers (not farm 2's)", #view.rows)
    local r = view.rows[1]
    ck(H.text(r.cells.helper) == "Hans" and r.cells.vehicle == "CLAAS Lexion 8900" and r.cells.job == "Field work - Working on the field"
       and H.text(r.cells.field) == tostring(FOFields.byFarmland(1).name) and H.text(r.cells.fuel) == F.formatPercent(0.5),
       "MACH-090 helper, machine, job, field and fuel", H.text(r.cells.field))
    local since = r.cells.since
    ck(since == FOFleet.helperSeen.job7 and since ~= nil, "MACH-091 the row's Since is when this PC first saw the helper", since)
    local d = view.detail(r, H.ctx())
    ck(H.line(d, T("mach_started")) ~= nil and H.line(d, T("mach_started")).value == T("mach_today") .. "  ·  07:45",
       "MACH-091 the card: when the server's fleet log saw the job start", H.line(d, T("mach_started")) and H.line(d, T("mach_started")).value)
    local entry = FOFleet.byKey("vvehicle05")
    local uid = entry.uid
    entry.uid = nil
    local d2 = view.detail(r, H.ctx())
    entry.uid = uid
    ck(H.line(d2, T("mach_started")) == nil and H.line(d2, T("mach_colSince")).value == since,
       "MACH-091 without the server's log: when this PC first saw it")

    local k = view.kpis
    ck(k[1].value == "1" and k[2].value == "2", "MACH-092 tiles: the farm's helpers and all helpers on the server", k[1].value .. k[2].value)
    ck(k[3].value == T("mach_limitFree") and k[4].value == F.formatPercent(0.5) and k[4].sub == T("mach_kpiHelperFuelSub", 0),
       "MACH-092 tiles: the helper limit and the lowest fuel (with how many are low)")
    local limited = g_currentMission.aiSystem.getAILimitedReached
    g_currentMission.aiSystem.getAILimitedReached = function() return true end
    local lk = H.build("machines", "helpers").kpis[3].value
    g_currentMission.aiSystem.getAILimitedReached = limited
    ck(lk == T("mach_limitReached"), "MACH-092 the tile says when the helper limit is reached", lk)

    -- MACH-093 stop helper
    local perm = g_currentMission.getHasPlayerPermission
    g_currentMission.getHasPlayerPermission = function(_, name) return name ~= "hireAssistant" end
    local c = H.ctx()
    d.actions[1].run(nil, c)
    g_currentMission.getHasPlayerPermission = perm
    ck(H.lastToast(c) == T("ui_notAllowed") and #c.log.confirms == 0, "MACH-093 without the farm right hire assistant: refused")
    local job = fakeMachines.lexion.spec_aiJobVehicle.job
    local stopped = #g_currentMission.aiSystem.stoppedJobs
    c = H.ctx()
    d.actions[1].run(nil, c)
    ck(#c.log.confirms == 1 and c.log.confirms[1].text == T("mach_confirmStop", "Hans", "CLAAS Lexion 8900")
       and #g_currentMission.aiSystem.stoppedJobs == stopped, "MACH-093 Stop helper asks Yes / No first")
    c.log.confirms[1].fn()
    local s = g_currentMission.aiSystem.stoppedJobs[#g_currentMission.aiSystem.stoppedJobs]
    ck(#g_currentMission.aiSystem.stoppedJobs == stopped + 1 and s.job == job and s.message.kind == "AIMessageSuccessStoppedByUser"
       and H.lastToast(c) == T("mach_helperStopped", "Hans"), "MACH-093 then stops the job like the helper button (stopped by user)")
    -- put the helper back
    table.remove(g_currentMission.aiSystem.stoppedJobs)
    fakeMachines.lexion.spec_aiJobVehicle.job = job
    table.insert(g_currentMission.aiSystem.activeJobs, 1, job)
    FOData.invalidate()
""")

# ---------------------------------------------------------------------------------------------------------------------
# history and costs
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines history", r"""
    FOData.invalidate()
    local view = H.build("machines", "history")
    local hist = FOFleetLog.getHistory(1)
    local h = hist.vehicle03
    local months = FOFleetLog.lastMonths(12)
    local key = months[#months].key
    local row = H.row(view, "vvehicle03")
    local cols = {}
    for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
    ck(table.concat(cols, ",") == "name,month,logged,use,repairs,value,change", "MACH-100 columns", table.concat(cols, ","))
    ck(row.cells.month == F.formatHours((h.months[key] or {hours = 0}).hours) and row.cells.logged == F.formatHours(h.hours) and h.hours > 0,
       "MACH-100 hours this month and logged hours", row.cells.logged)
    ck(math.abs(row.cells.use.value - h.usedDays / (h.lastDay - h.firstDay)) < 1e-9, "MACH-100 the share of days used", row.cells.use.text)
    ck(h.repairs == 2 and string.find(row.cells.repairs, "2 · ", 1, true) == 1,
       "MACH-100 repairs: the logged one and the one the hook saw", row.cells.repairs)
    ck(H.text(row.cells.value) == F.formatMoney(FOFleet.byKey("vvehicle03").value)
       and H.text(row.cells.change) == F.formatSignedMoney(h.lastValue - h.firstValue), "MACH-100 value and its change since first seen")
    local gone = H.row(view, "gone_vehicle12")
    ck(gone ~= nil and gone.dim == true and H.text(gone.cells.value) == F.formatMoney(54000)
       and H.text(gone.cells.name) == "Fendt 724 Vario  (" .. T("mach_ev_short_sell") .. ")",
       "MACH-101 a sold machine stays in the list, dimmed, with what it was sold for")

    local m24 = FOFleetLog.farmMonths(1, 24)
    local now, prev = m24[24], m24[23]
    local k = view.kpis
    ck(k[1].value == F.formatHours(now.hours) and k[1].sub == T("mach_kpiLastMonth", F.formatHours(prev.hours)),
       "MACH-102 tile: fleet hours this month and last month")
    ck(k[2].value == F.formatHours(now.helperHours), "MACH-102 tile: helper hours", k[2].value)
    local sum, n = 0, 0
    for _, x in pairs(hist) do
        if x.sold == nil and x.firstDay ~= nil and x.lastDay > x.firstDay then
            sum, n = sum + F.clamp(x.usedDays / (x.lastDay - x.firstDay), 0, 1), n + 1
        end
    end
    ck(k[3].value == F.formatPercent(sum / n), "MACH-102 tile: the average use", k[3].value)
    local since, rc, rn = FarmOps.now().monotonicDay - 12 * FarmOps.now().daysPerPeriod, 0, 0
    for _, ev in ipairs(FOFleetLog.getEvents(1)) do
        if ev.k == "repair" and ev.day >= since then rc, rn = rc + ev.pr, rn + 1 end
    end
    ck(rn >= 2 and k[4].value == F.formatMoney(rc) and k[4].sub == T("mach_kpiRepairs12Sub", rn), "MACH-102 tile: repairs of the last 12 months",
       rn .. " " .. k[4].value .. " " .. F.formatMoney(rc) .. " " .. k[4].sub)
    local first
    for i = 13, 24 do if first == nil and m24[i].value > 0 then first = m24[i].value end end
    ck(k[5].value == F.formatSignedMoney(m24[24].value - first), "MACH-102 tile: the fleet value change", k[5].value)

    -- MACH-103 Extra 2: table, hours chart, value chart (24 months)
    local state = {}
    H.build("machines", "history", state).tabAction.run(H.ctx(state))
    local hv = H.build("machines", "history", state)
    hv.tabAction.run(H.ctx(state))
    local vv = H.build("machines", "history", state)
    vv.tabAction.run(H.ctx(state))
    local back = H.build("machines", "history", state)
    local okHours = hv.main == "chart" and #hv.chart.bars == 24
    for i = 1, 24 do
        if hv.chart.bars[i].value ~= m24[i].hours or hv.chart.bars[i].value2 ~= m24[i].helperHours then okHours = false end
    end
    ck(okHours, "MACH-103 the hours chart: 24 months, helper hours as the second bar")
    ck(vv.main == "chart" and #vv.chart.bars == 24 and vv.chart.bars[24].value == m24[24].value, "MACH-103 the fleet value chart: 24 months")
    ck(back.main == nil and #back.rows > 0, "MACH-103 then the table again")

    -- MACH-104 a machine's card
    local d = view.detail(row, H.ctx())
    local labels = {}
    for _, l in ipairs(d.lines) do labels[#labels + 1] = l.label end
    local need = {"mach_firstSeen", "mach_loggedHours", "mach_thisLastMonth", "mach_useDays", "mach_fuelUsed", "mach_repairs",
                  "mach_valueThenNow", "mach_lossPerMonth"}
    local all = true
    for _, kk in ipairs(need) do if not H.has(labels, T(kk)) then all = false end end
    ck(all and #d.chart.bars == 12, "MACH-104 the card: first seen, hours, this and last month, days used, fuel, repairs, value then "
       .. "and now, loss per month and a chart of 12 months", table.concat(labels, "|"))
    local lexion = view.detail(H.row(view, "vvehicle05"), H.ctx())
    ck(H.line(lexion, T("mach_helperJobs")) ~= nil, "MACH-104 helper jobs")
    local t7 = view.detail(H.row(view, "vvehicle07"), H.ctx())
    ck(H.line(t7, T("mach_ev_lease", F.formatMoney(290000))) ~= nil, "MACH-104 when it was bought or leased")
    local gd = view.detail(gone, H.ctx())
    ck(H.line(gd, T("mach_ev_sell", F.formatMoney(54000))) ~= nil, "MACH-104 when it was sold")
    local plow = view.detail(H.row(view, "vvehicle13"), H.ctx())
    ck(plow.notes == T("mach_noHistoryYet"), "MACH-104 a machine not logged yet says so")
""")

_hmp_run("machines costs", r"""
    FOData.invalidate()
    local view = H.build("machines", "costs")
    local t7 = FOFleet.byKey("vvehicle07")
    ck(math.abs(t7.leasePerDay - 290000 * EconomyManager.PER_DAY_LEASING_FACTOR) < 1e-6 and math.abs(t7.dailyCost - (t7.upkeep + t7.leasePerDay)) < 1e-6,
       "MACH-120 a leased machine's cost per day is its leasing (and upkeep)")
    local row = H.row(view, "vvehicle07")
    ck(H.text(row.cells.cost) == F.formatMoney(t7.dailyCost) and H.text(row.cells.perHour) == F.formatMoney(290000 * 0.021),
       "MACH-120 cost per day and lease per hour", H.text(row.cells.perHour))
    local d = FOFleet.byKey("vvehicle03")
    local drow = H.row(view, "vvehicle03")
    ck(H.text(drow.cells.cost) == F.formatMoney(d.upkeep) and H.text(drow.cells.perHour) == "-" and drow.cells.age == T("mach_ageYears", 5, 10)
       and drow.cells.hours == F.formatHours(2210), "MACH-120 an owned machine: upkeep, no lease, value, age and hours", drow.cells.age)
    ck(view.sort.key == "cost" and view.sort.desc == true and #view.rows == 12, "MACH-120 one row per machine, the most expensive first")

    local up, lease, value, age, hours = 0, 0, 0, 0, 0
    for _, e in ipairs(FOFleet.getAll()) do
        up, lease, value = up + e.upkeep, lease + (e.leasePerDay or 0), value + e.value
        age, hours = age + e.ageMonths, hours + e.hours
    end
    local k = view.kpis
    ck(k[1].value == F.formatMoney(up + lease) and k[1].sub == T("mach_kpiPerMonth", F.formatMoney((up + lease) * 3)),
       "MACH-122 tile: the daily costs and per month (3 days a month)")
    ck(k[2].value == F.formatMoney(up) and k[3].value == F.formatMoney(lease) and k[3].sub == T("mach_kpiLeasingSub", 1),
       "MACH-122 tiles: upkeep, leasing and the leased machines")
    ck(k[4].value == F.formatMoney(value, true) and k[5].sub == T("mach_kpiAgeSub", F.formatHours(hours)),
       "MACH-122 tiles: fleet value, average age and all hours")

    local state = {}
    view.tabAction.run(H.ctx(state))
    local cats = H.build("machines", "costs", state)
    local count, daily = 0, up + lease
    for _, r in ipairs(cats.rows) do count = count + tonumber(r.cells.count) end
    local tl = H.row(cats, "cat_TRACTORSL")
    local tlCost = FOFleet.byKey("vvehicle01").dailyCost + t7.dailyCost
    ck(count == 12 and tl ~= nil and tl.cells.category == "Large tractors" and tl.cells.count == "2",
       "MACH-121 Extra 2: totals per category", count)
    ck(math.abs(tl.cells.share.value - tlCost / daily) < 1e-9 and H.text(tl.cells.leasing) == F.formatMoney(t7.leasePerDay)
       and tl.cells.upkeep == F.formatMoney(FOFleet.byKey("vvehicle01").upkeep + t7.upkeep),
       "MACH-121 a category's upkeep, leasing and share of the daily costs")
""")

# ---------------------------------------------------------------------------------------------------------------------
# alerts
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines alerts", r"""
    FOData.invalidate()
    local by = {}
    for _, a in ipairs(FOData.getAlerts()) do by[a.key] = a end
    local deere = by["mach_damage_vvehicle03"]
    ck(deere ~= nil and by["mach_damage_vvehicle16"] ~= nil and by["mach_damage_vvehicle08"] == nil and by["mach_damage_vvehicle05"] == nil,
       "MACH-130 a damage warning for machines over 60 % only")
    ck(deere.severity == FOData.SEVERITY_WARN and deere.module == "machines" and deere.tab == "service" and deere.rowKey == "vvehicle03"
       and deere.text == T("mach_alertDamageText", F.formatPercent(0.68), F.formatMoney(fakeMachines.deere:getRepairPrice())),
       "MACH-130 the warning has the repair price and opens Service at the machine", deere.text)
    local fuel = by["mach_fuel_vvehicle04"]
    ck(fuel ~= nil and fuel.severity == FOData.SEVERITY_WARN and fuel.tab == "attention" and fuel.rowKey == "vvehicle04"
       and by["mach_fuel_vvehicle01"] == nil, "MACH-131 a vehicle under 10 % fuel raises a warning that opens Attention")
    local massey = fakeMachines.massey
    local level = massey.fuelLevel
    massey.fuelLevel = 0.1 * massey.fuelCapacity
    FOData.invalidate()
    local at10 = false
    for _, a in ipairs(FOData.getAlerts()) do if a.key == "mach_fuel_vvehicle04" then at10 = true end end
    massey.fuelLevel = level
    FOData.invalidate()
    ck(not at10, "MACH-131 exactly 10 % fuel: no warning")

    -- MACH-132 a leased vehicle not used for a whole month (3 days): a note, no pop-up
    local idle = {vehicle07 = {firstDay = 40, points = {{h = 10, day = 40}, {h = 10, day = 45}, {h = 10, day = 50}}, months = {}}}
    FOData.cache["fleetlog.history.1"] = {time = g_time, value = idle}
    local alerts = {}
    FOFleetLog.addIdleLeaseAlerts(alerts)
    local used = {vehicle07 = {firstDay = 40, points = {{h = 10, day = 40}, {h = 11, day = 51}}, months = {}}}
    FOData.cache["fleetlog.history.1"] = {time = g_time, value = used}
    local none = {}
    FOFleetLog.addIdleLeaseAlerts(none)
    -- used once, but more than a month ago
    local long = {vehicle07 = {firstDay = 40, points = {{h = 10, day = 40}, {h = 11, day = 42}, {h = 11, day = 50}}, months = {}}}
    FOData.cache["fleetlog.history.1"] = {time = g_time, value = long}
    local old = {}
    FOFleetLog.addIdleLeaseAlerts(old)
    FOData.invalidate()
    ck(#old == 1, "MACH-132 last used more than a month ago: the note too", #old)
    local a = alerts[1]
    ck(#alerts == 1 and #none == 0 and a.key == "mach_idleLease_vvehicle07" and a.tab == "history"
       and a.text == T("mach_alertIdleLeaseText", F.formatMoney(FOFleet.byKey("vvehicle07").leasePerDay)),
       "MACH-132 a leased vehicle idle for a month raises a note about the daily leasing; it opens History", #alerts)
    ck(a ~= nil and a.severity == FOData.SEVERITY_INFO, "MACH-132 the note is info only")
    -- info alerts never pop up: FONotify takes warnings only
    local list, active, seen, first = FONotify.list, FONotify.active, FONotify.seen, FONotify.first
    FONotify.list, FONotify.active, FONotify.seen, FONotify.first = {}, {}, {}, false
    a.category = "machines"
    FOData.cache["alerts"] = {time = g_time, value = {a}}
    local shown = #notifications
    FONotify.check()
    local pushed = #FONotify.list
    ck(pushed == 0 and #notifications == shown, "MACH-132 the idle lease note does not pop up")

    -- MACH-133 Settings > Notifications > Machines
    local warn = by["mach_damage_vvehicle03"]
    FONotify.active, FONotify.seen = {}, {}
    FarmOps.settings.notifyMachines = false
    FOData.cache["alerts"] = {time = g_time, value = {warn}}
    FONotify.check()
    local offList, offShown = #FONotify.list, #notifications - shown
    FONotify.active, FONotify.seen = {}, {}
    FarmOps.settings.notifyMachines = true
    FOData.cache["alerts"] = {time = g_time, value = {warn}}
    FONotify.check()
    local onShown = #notifications - shown - offShown
    FONotify.list, FONotify.active, FONotify.seen, FONotify.first = list, active, seen, first
    while #notifications > shown do table.remove(notifications) end
    FOData.invalidate()
    ck(offList == 1 and offShown == 0, "MACH-133 Machines pop-ups off: no pop-up, the alert is still in the list", offList .. " " .. offShown)
    ck(onShown == 1, "MACH-133 Machines pop-ups on: the warning pops up", onShown)
""")

# ---------------------------------------------------------------------------------------------------------------------
# map target and get in (what the window does; the game's marker and the entering itself are the game's)
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("machines map target and get in", r"""
    local saved = g_currentMission.currentMapTargetHotspot
    g_currentMission.currentMapTargetHotspot = nil
    local view = H.build("machines", "location")
    local d = view.detail(H.row(view, "vvehicle04"), H.ctx())
    local c = H.ctx()
    ck(d.actions[1].text == T("mach_targetSet") and d.actions[1].enabled == true, "MACH-044 Map target on a machine with a map marker")
    d.actions[1].run(nil, c)
    local set = g_currentMission.currentMapTargetHotspot
    ck(set == fakeMachines.massey.mapHotspot and H.lastToast(c) == T("mach_targetSetFor", "Massey Ferguson 8S.305"),
       "MACH-044 Map target sets the machine's marker as the game's map target")
    view = H.build("machines", "location")
    d = view.detail(H.row(view, "vvehicle04"), H.ctx())
    c = H.ctx()
    ck(d.actions[1].text == T("mach_targetRemove"), "MACH-044 on the current target the button removes it")
    d.actions[1].run(nil, c)
    ck(g_currentMission.currentMapTargetHotspot == nil and H.lastToast(c) == T("mach_targetRemoved"), "MACH-044 pressed again it removes it")
    -- an implement: its tractor's marker when it has none of its own
    local spreaderSpot = fakeMachines.spreader.mapHotspot
    fakeMachines.spreader.mapHotspot = nil
    FOData.invalidate()
    local spot = FOFleet.getHotspot(FOFleet.byKey("vvehicle15"))
    fakeMachines.spreader.mapHotspot = spreaderSpot
    g_currentMission.currentMapTargetHotspot = saved
    ck(spot == fakeMachines.t7.mapHotspot, "MACH-044 an implement without a marker uses its tractor's")

    -- MACH-045 Get in
    local request, current = g_localPlayer.requestToEnterVehicle, g_localPlayer.getCurrentVehicle
    local entered = {}
    g_localPlayer.requestToEnterVehicle = function(_, v) entered[#entered + 1] = v end
    local fleet = H.build("machines", "fleet")
    local function getIn(key)
        local cc = H.ctx()
        cc.closed = 0
        cc.screen = {close = function() cc.closed = cc.closed + 1 end}
        local dd = fleet.detail(H.row(fleet, key), cc)
        dd.actions[3].run(nil, cc)
        return cc, dd
    end
    local ok, err = pcall(function()
        local cm = getIn("vvehicle04")
        ck(entered[1] == fakeMachines.massey and cm.closed == 1, "MACH-045 Get in closes the window and puts the player in the machine")
        local cs = getIn("vvehicle15")
        ck(entered[2] == fakeMachines.t7 and cs.closed == 1, "MACH-045 an implement: the player gets into the tractor it hangs on")
        local cf = getIn("vvehicle01")
        ck(#entered == 2 and cf.closed == 0 and H.lastToast(cf) == T("mach_enterTaken"),
           "MACH-045 a machine someone else drives is refused with a message")
        g_localPlayer.getCurrentVehicle = function() return fakeMachines.fendt end
        local co = getIn("vvehicle01")
        ck(entered[3] == fakeMachines.fendt and co.closed == 1, "MACH-045 the machine the player sits in himself is no one else's")
        local _, ds = getIn("vvehicle14")
        ck(ds.actions[3].enabled == false and #entered == 3, "MACH-045 a machine nobody can sit in (an implement on its own): no Get in")
    end)
    g_localPlayer.requestToEnterVehicle, g_localPlayer.getCurrentVehicle = request, current
    ck(ok, "MACH-045 the get-in checks ran", err)
""")
