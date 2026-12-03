# Spec checks of the Home module (docs/specs/home.md, HOME-...). Runs inside tests/test_offline.py with its globals (lua,
# check, ...). The fakes: tests/fakegame.lua (farm 1 "Green Acres", fields), tests/fake/home.lua (eight goals, ten days of
# the server's daily farm log, the game's farm statistics), the other domain fakes for the alerts of every module.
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
# overview
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home overview", r"""
    local view = H.build("home", "overview")
    local k = view.kpis
    local s = FOEconomy.getSummary()
    ck(k[1].value == F.formatMoney(F.getBalance()) and s.incomeToday ~= nil
       and k[1].sub == T("home_today", F.formatSignedMoney(s.incomeToday + s.expensesToday)),
       "HOME-010 the balance tile: the farm's money and today's net change", k[1].sub)
    local summary = FOEconomy.getSummary
    FOEconomy.getSummary = function() return {} end
    local noEco = H.build("home", "overview")
    FOEconomy.getSummary = summary
    ck(noEco.kpis[1].sub == T("home_balanceSub"), "HOME-010 without today's income and expenses no net change", noEco.kpis[1].sub)

    local own = FOFields.getOwn()
    local ha, ready = 0, 0
    for _, info in ipairs(own) do
        ha = ha + info.areaHa
        if info.growthKind == "ready" or info.growthKind == "prepare" then ready = ready + 1 end
    end
    ck(k[2].value == tostring(#own) and k[2].sub == T("home_fieldsSub", F.formatArea(ha, 1), ready) and ready > 0,
       "HOME-011 the fields tile: own fields, their area, ready to harvest or prepare", k[2].sub)
    local animals = 0
    for _, b in ipairs(FOAnimals.getBarns()) do animals = animals + b.count end
    ck(k[3].value == tostring(animals) and k[3].sub == T("home_animalsSub", #FOAnimals.getBarns()), "HOME-012 the animals tile: animals and buildings",
       k[3].value)
    ck(k[4].value == tostring(#FOFleet.getAll()) and k[4].sub == T("home_machinesSub", 2),
       "HOME-012 the machines tile: machines and how many have a helper working (the Lexion and its header)", k[4].sub)

    -- HOME-016 the alerts list
    local alerts = FOData.getAlerts()
    ck(#view.rows == math.min(#alerts, 40) and view.sort.key == "severity", "HOME-016 the list shows the alerts of every module, most severe first")
    local a = alerts[1]
    local r = H.row(view, a.key)
    ck(r ~= nil and r.sort.severity == -a.severity and H.text(r.cells.severity) == (a.severity >= 3 and T("home_critical") or T("home_warning"))
       and r.cells.area == F.moduleTitle(FarmOps.getModule(a.module)) and r.cells.title == a.title and H.text(r.cells.text) == a.text,
       "HOME-016 priority, module, title and details")
    local many = {}
    for i = 1, 45 do
        many[i] = {key = "spec" .. i, severity = i <= 5 and 3 or 1, category = "machines", module = "machines", tab = "fleet", title = "T" .. i, text = "x"}
    end
    FOData.cache["alerts"] = {time = g_time, value = many}
    local capped = H.tab("home", "overview").build(H.ctx())
    FOData.invalidate()
    ck(#capped.rows == 40 and H.text(capped.rows[1].cells.severity) == T("home_critical") and H.text(capped.rows[40].cells.severity) == T("home_info"),
       "HOME-016 at most 40 alerts", #capped.rows)

    -- HOME-017 an alert's card
    local d = view.detail(r, H.ctx())
    local c = H.ctx()
    d.actions[1].run(nil, c)
    ck(d.notes == a.text and d.sub == F.moduleTitle(FarmOps.getModule(a.module)) and d.actions[1].text == T("home_goThere")
       and c.log.opened[1].m == a.module and c.log.opened[1].t == a.tab and c.log.opened[1].r == a.rowKey,
       "HOME-017 the card shows text and module; Go there opens the alert's module and tab at its row")
    FOData.cache["alerts"] = {time = g_time, value = {{key = "specField", severity = 2, category = "fields", module = "fields", tab = "list",
                                                       rowKey = "3", title = "F", text = "f"}}}
    local fv = H.tab("home", "overview").build(H.ctx())
    FOData.invalidate()
    c = H.ctx()
    fv.detail(fv.rows[1], H.ctx()).actions[1].run(nil, c)
    ck(c.log.opened[1].r == 3, "HOME-017 a field's row key goes as the field number", type(c.log.opened[1].r))

    -- HOME-018 the farm card
    local sm = view.summary
    local labels = {}
    for _, l in ipairs(sm.lines) do labels[#labels + 1] = l.label end
    local want = {T("home_date"), T("home_year"), T("hud_balance"), T("home_loan"), T("fld_kpiFields"), T("home_incomeToday"),
                  T("home_expensesToday"), T("home_pf")}
    ck(sm.title == "Green Acres" and table.concat(labels, "|") == table.concat(want, "|"),
       "HOME-018 the farm card: name, date, year and season, balance, loan, fields and area, today's income and expenses, Precision Farming",
       table.concat(labels, "|"))
    ck(H.line(sm, T("home_loan")).value == F.formatMoney(farms[1].loan) and H.line(sm, T("home_incomeToday")).value == F.formatSignedMoney(s.incomeToday),
       "HOME-018 the loan and today's income")
    local pf = FOPF.isActive
    FOPF.isActive = function() return false end
    local noPf = H.build("home", "overview").summary
    FOPF.isActive = pf
    ck(H.line(noPf, T("home_pf")) == nil, "HOME-018 Precision Farming only when it is on")
    c = H.ctx()
    sm.actions[1].run(nil, c)
    sm.actions[2].run(nil, c)
    ck(c.log.opened[1].m == "work" and c.log.opened[1].t == "list" and c.log.opened[2].m == "plan" and c.log.opened[2].t == "plan",
       "HOME-018 buttons to Field work and the Crop plan")
""")

# ---------------------------------------------------------------------------------------------------------------------
# to do
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home todo", r"""
    local view = H.build("home", "todo")
    local alerts = FOData.getAlerts()
    local seen = {}
    for _, a in ipairs(alerts) do
        if a.rowKey ~= nil then seen[tostring(a.rowKey)] = true end
    end
    local jobs, expect = FOViewWork.getJobs(), 0
    for i, j in ipairs(jobs) do
        if i <= 25 and not seen[j.key] then expect = expect + 1 end
    end
    ck(#view.rows == #alerts + expect and expect > 0, "HOME-020 To do lists every alert and the field jobs", #view.rows)
    ck(H.row(view, "j_f1_harvest") == nil and seen["f1_harvest"] and H.row(view, "j_f3_fertilize") ~= nil,
       "HOME-021 a field job an alert already points at is left out (field 1's harvest), the others are listed")
    local topping, fert = H.row(view, "j_f4_topping"), H.row(view, "j_f3_fertilize")
    ck(H.text(topping.cells.severity) == T("home_warning") and H.text(fert.cells.severity) == T("home_info"),
       "HOME-022 field jobs of priority 80 or more are warnings (85), the others info (61)")
    ck(view.sort.key == "severity" and topping.sort.severity < fert.sort.severity, "HOME-022 the list is sorted most urgent first")
    local fake = {}
    for i = 1, 30 do
        fake[i] = {key = "zz" .. i, info = jobs[1].info, need = jobs[1].need, priority = 50}
    end
    local getJobs = FOViewWork.getJobs
    FOViewWork.getJobs = function() return fake end
    local capped = H.build("home", "todo")
    FOViewWork.getJobs = getJobs
    local n = 0
    for _, r in ipairs(capped.rows) do if string.find(r.key, "j_zz", 1, true) == 1 then n = n + 1 end end
    ck(n == 25, "HOME-020 the 25 most urgent field jobs", n)
    -- priority exactly 80 is a warning, 79 is info
    FOViewWork.getJobs = function()
        return {{key = "zzA", info = jobs[1].info, need = jobs[1].need, priority = 80},
                {key = "zzB", info = jobs[1].info, need = jobs[1].need, priority = 79}}
    end
    local edge = H.build("home", "todo")
    FOViewWork.getJobs = getJobs
    FOData.invalidate()
    local e80, e79 = H.row(edge, "j_zzA"), H.row(edge, "j_zzB")
    ck(e80 ~= nil and e79 ~= nil and H.text(e80.cells.severity) == T("home_warning") and H.text(e79.cells.severity) == T("home_info"),
       "HOME-022 priority 80 is a warning, 79 is info")

    -- HOME-023 / HOME-024 filter and tiles
    local counts = {}
    for _, a in ipairs(alerts) do counts[a.category] = (counts[a.category] or 0) + 1 end
    for i, j in ipairs(jobs) do if i <= 25 and not seen[j.key] then counts.fields = (counts.fields or 0) + 1 end end
    local state = {}
    local cats = {}
    local okFilter = true
    for i = 1, 8 do
        local v = H.build("home", "todo", state)
        local cat = ({"all", "fields", "animals", "production", "storage", "machines", "contracts", "market"})[i]
        cats[#cats + 1] = cat
        local want = cat == "all" and #alerts + expect or (counts[cat] or 0)
        if #v.rows ~= want then okFilter = false end
        if v.tabAction.text ~= T("ui_filter", cat == "all" and T("ui_all") or F.moduleTitle(FarmOps.getModule(cat))) then okFilter = false end
        if cat == "machines" then
            ck(v.kpis[1].value == tostring(#alerts + expect) and v.kpis[2].value == tostring(counts.fields) and v.kpis[3].value == tostring(counts.animals)
               and v.kpis[4].value == tostring(counts.machines) and v.kpis[5].value == tostring(counts.production),
               "HOME-024 the tiles count all items and those of Fields, Animals, Machines, Production whatever the filter")
            ck(v.kpis[4].color == "warn", "HOME-024 a count above 0 in the warning color")
        end
        v.tabAction.run(H.ctx(state))
    end
    ck(okFilter and state.category == 1, "HOME-023 Extra 2 cycles all, fields, animals, production, storage, machines, contracts, market")
    FOData.cache["alerts"] = {time = g_time, value = {}}
    FOViewWork.getJobs = function() return {} end
    local none = H.tab("home", "todo").build(H.ctx())
    FOViewWork.getJobs = getJobs
    FOData.invalidate()
    ck(none.kpis[2].value == "0" and none.kpis[2].color == "good", "HOME-024 a count of 0 is not in the warning color")

    -- HOME-025 Go there
    local d = view.detail(fert, H.ctx())
    local c = H.ctx()
    d.actions[1].run(nil, c)
    ck(d.actions[1].text == T("home_goThere") and c.log.opened[1].m == "work" and c.log.opened[1].t == "list" and c.log.opened[1].r == "f3_fertilize",
       "HOME-025 a field job's Go there opens Field work at its row")
    local alertRow = H.row(view, "a_mach_damage_vvehicle03")
    c = H.ctx()
    view.detail(alertRow, H.ctx()).actions[1].run(nil, c)
    ck(c.log.opened[1].m == "machines" and c.log.opened[1].t == "service" and c.log.opened[1].r == "vvehicle03",
       "HOME-025 an alert's Go there opens its module and tab at its row")
""")

# ---------------------------------------------------------------------------------------------------------------------
# notifications and activity
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home notifications", r"""
    local saved = FONotify.list
    local stamp = FarmOps.now()
    FONotify.list = {
        {key = "n1", severity = 2, title = "Spec one", text = "first text", module = "machines", tab = "service", rowKey = "vvehicle03", read = false, stamp = stamp},
        {key = "n2", severity = 3, title = "Spec two", text = "second text", read = false, stamp = stamp},
        {key = "n3", severity = 1, title = "Spec three", text = "third", read = true, stamp = stamp},
    }
    local ok, err = pcall(function()
        local module = FarmOps.getModule("home")
        ck(module.badge() == 2, "HOME-002 the side menu badge is the number of unread notifications", module.badge())
        local view = H.build("home", "notifications")
        local r1, r3 = view.rows[1], view.rows[3]
        ck(#view.rows == 3 and r1.cells.when == FOHistory.formatStamp(stamp) and H.text(r1.cells.severity) == T("home_warning")
           and H.text(r1.cells.title) == "Spec one" and H.text(r1.cells.state) == T("home_new") and H.text(r3.cells.state) == T("home_read"),
           "HOME-030 every notification with time, priority, title and New or Read")
        ck(FONotify.getUnreadCount() == 0 and module.badge() == 0, "HOME-031 opening the tab marks every notification read: the badge clears")
        ck(view.kpis[1].value == "3" and view.kpis[2].value == "2", "HOME-032 tiles: notifications and how many were unread")
        local again = H.build("home", "notifications")
        ck(H.text(again.rows[1].cells.state) == T("home_read") and again.kpis[2].value == "0",
           "HOME-031 the rows that were unread say Read once the tab is opened again")
        local d1 = view.detail(r1, H.ctx())
        local d2 = view.detail(view.rows[2], H.ctx())
        local c = H.ctx()
        d1.actions[1].run(nil, c)
        ck(d1.notes == "first text" and c.log.opened[1].m == "machines" and c.log.opened[1].r == "vvehicle03" and #d2.actions == 0,
           "HOME-034 a notification's card shows its text and has Go there only when it points at a module")
        c = H.ctx()
        ck(view.tabAction ~= nil and view.tabAction.text == T("home_clear"), "HOME-033 Extra 2 is Clear")
        view.tabAction.run(c)
        ck(#c.log.confirms == 1 and c.log.confirms[1].text == T("home_clearConfirm") and #FONotify.list == 3, "HOME-033 Clear asks first")
        c.log.confirms[1].fn()
        ck(#FONotify.list == 0 and H.build("home", "notifications").tabAction == nil,
           "HOME-033 then empties the list; without notifications there is no Clear")
    end)
    FONotify.list = saved
    ck(ok, "HOME-030 the notification checks ran", err)
""")

_hmp_run("home activity", r"""
    FOHistory.addActivity("Spec linked", "field", {module = "fields", tab = "list", rowKey = 3})
    FOHistory.addActivity("Spec newest", "info")
    local ok, err = pcall(function()
        local view = H.build("home", "activity")
        ck(#view.rows == #FOHistory.activity and view.rows[1].cells.text == "Spec newest" and view.rows[2].cells.text == "Spec linked"
           and view.rows[1].cells.when == FOHistory.formatStamp(FOHistory.activity[1]) and view.sort.key == "when"
           and view.rows[1].sort.when < view.rows[2].sort.when, "HOME-040 the activity log with time and text, newest first")
        local linked = view.detail(view.rows[2], H.ctx())
        local plain = view.detail(view.rows[1], H.ctx())
        local c = H.ctx()
        linked.actions[1].run(nil, c)
        ck(c.log.opened[1].m == "fields" and c.log.opened[1].r == 3 and #plain.actions == 0,
           "HOME-041 an entry's card has Go there when it points at a module")
        ck(plain.notes == T("home_activityNote"), "HOME-041 the card says the log is kept on this PC for this savegame")
    end)
    table.remove(FOHistory.activity, 1)
    table.remove(FOHistory.activity, 1)
    ck(ok, "HOME-040 the activity checks ran", err)
""")

# ---------------------------------------------------------------------------------------------------------------------
# statistics
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home statistics", r"""
    local today = F.now().monotonicDay
    local log = FOServerLog.get(FOPlayers.STATS_LOG, 1)
    local view = H.build("home", "statistics")
    local farmRows, gameRows, logRows = 0, 0, 0
    for _, r in ipairs(view.rows) do
        if string.find(r.key, "farm_", 1, true) == 1 then farmRows = farmRows + 1
        elseif string.find(r.key, "game_", 1, true) == 1 then gameRows = gameRows + 1
        elseif string.find(r.key, "log_", 1, true) == 1 then logRows = logRows + 1 end
    end
    local logNames = 0
    for name in pairs(FOServerLog.defs) do if name ~= "farmStats" then logNames = logNames + 1 end end
    ck(farmRows == 7 and H.row(view, "farm_balance") ~= nil and H.row(view, "farm_machineValue") ~= nil and H.row(view, "farm_loan") ~= nil,
       "HOME-050 Farm rows: balance, loan, fields, area, animals, machines, machine value")
    ck(gameRows == 22 and logRows == logNames, "HOME-050 Game rows (the game's statistics) and one Server log row per other log",
       gameRows .. " " .. logRows .. " " .. logNames)
    ck(H.row(view, "log_farmStats") == nil, "HOME-060 the farm's own daily record is not a Server log row")
    local stats = farms[1].stats.statistics
    local cut = stats.cutTreeCount
    stats.cutTreeCount = nil
    local fewer = H.row(H.build("home", "statistics"), "game_cutTreeCount")
    stats.cutTreeCount = cut
    ck(fewer == nil, "HOME-050 only the statistics the game gives")

    -- HOME-053 compare with the newest record on or before the start of the window
    local before
    for _, e in ipairs(log) do if e.day <= today - 7 then before = e end end
    local snap = FOPlayers.farmSnapshot(1)
    local bal = H.row(view, "farm_balance")
    ck(before ~= nil and before.day == 45 and H.text(bal.cells.change) == "+" .. F.formatMoney(snap.balance - before.balance)
       and H.text(bal.cells.per) == T("home_statOverDays", 7), "HOME-053 over 7 days: compared with the record of day 45", H.text(bal.cells.change))
    local state = {window = 2}
    local v30 = H.build("home", "statistics", state)
    local b30 = H.row(v30, "farm_balance")
    ck(H.text(b30.cells.change) == "+" .. F.formatMoney(snap.balance - log[1].balance) and H.text(b30.cells.per) == T("home_statSinceStart"),
       "HOME-053 records shorter than 30 days: compared with the first record, since the start", H.text(b30.cells.per))
    -- HOME-054 colors
    ck(bal.cells.change.color == "good", "HOME-054 a rise shows as good")
    local money = farms[1].money
    farms[1].money = before.balance - 1000
    local fall = H.row(H.build("home", "statistics"), "farm_balance").cells.change
    farms[1].money = money
    ck(fall.color == "bad" and fall.text == "-" .. F.formatMoney(1000), "HOME-054 a fall shows as bad", fall.text)
    local loan = farms[1].loan
    farms[1].loan = before.loan + 10000
    local up = H.row(H.build("home", "statistics"), "farm_loan").cells.change
    farms[1].loan = before.loan - 10000
    local down = H.row(H.build("home", "statistics"), "farm_loan").cells.change
    farms[1].loan = before.loan + 0.004
    local tiny = H.row(H.build("home", "statistics"), "farm_loan").cells.change
    farms[1].loan = loan
    FOData.invalidate()
    ck(up.color == "bad" and down.color == "good", "HOME-054 for the loan the other way round")
    ck(tiny.text == "±0", "HOME-054 a change under 0.005 shows as ±0", tiny.text)

    -- HOME-055 no record
    local bucket = FOServerLog.logs.farmStats[1]
    local entries = bucket.entries
    bucket.entries = {}
    local nolog = H.build("home", "statistics")
    local nr = H.row(nolog, "farm_balance")
    local nd = nolog.detail(nr, H.ctx())
    bucket.entries = entries
    ck(H.text(nr.cells.per) == T("home_statNoLog") and nd.notes == T("home_statNoLogNote"),
       "HOME-055 without a daily record: no log yet; the card says the history starts with the next day")

    -- HOME-056 game rows
    local pt = H.row(view, "game_playTime")
    local ps = FOPlayers.getFarmStats(1).playTime
    ck(H.text(pt.cells.per) == T("home_statOverDays", 7) and H.text(pt.cells.change) == "+" .. F.formatHours((ps.total - before.playTime) / 60),
       "HOME-056 a game row with a daily history compares with the records", H.text(pt.cells.change))
    local td = H.row(view, "game_tractorDistance")
    local ts = FOPlayers.getFarmStats(1).tractorDistance
    ck(H.text(td.cells.per) == T("home_statSession") and string.find(H.text(td.cells.change), "+", 1, true) == 1,
       "HOME-056 the others show this session's change", H.text(td.cells.per))

    -- HOME-057 km or miles, as the game is set (GameSettings.SETTING.USE_MILES)
    local gs, GS = g_gameSettings, GameSettings
    GameSettings = {SETTING = {USE_MILES = "useMiles"}}
    g_gameSettings = {getValue = function(_, key) return key == "useMiles" end}
    local miles = H.row(H.build("home", "statistics"), "game_tractorDistance").cells.now
    g_gameSettings = {getValue = function() return false end}
    local km = H.row(H.build("home", "statistics"), "game_tractorDistance").cells.now
    g_gameSettings, GameSettings = gs, GS
    ck(miles == T("home_unitMiles", F.formatNumber(ts.total * 0.621371, 1)) and km == T("home_unitKm", F.formatNumber(ts.total, 1)),
       "HOME-057 distances in km, or in miles when the game is set to miles", miles .. " / " .. km)

    -- HOME-058 server log rows (with made-up money and harvest logs)
    local get = FOServerLog.get
    FOServerLog.get = function(name, farmId)
        if name == "money" then
            return {{a = 100, day = today}, {a = -30, day = today - 1}, {a = 50, day = today - 40}}
        elseif name == "harvest" then
            return {{liters = 1000, day = today}, {liters = 500, byproduct = true, day = today}, {liters = 300, day = today - 20}}
        end
        return get(name, farmId)
    end
    local ok, err = pcall(function()
        local lv = H.build("home", "statistics")
        local m, h = H.row(lv, "log_money"), H.row(lv, "log_harvest")
        ck(m.cells.now == T("home_logEntries", 3) and H.text(m.cells.change) == "+" .. F.formatMoney(70) and m.cells.per == T("home_statOverDays", 7),
           "HOME-058 the money log: entries in all and the amounts of the window added up", H.text(m.cells.change))
        ck(H.text(h.cells.change) == F.formatVolumeShort(1000), "HOME-058 the harvest log adds up the liters without by-products", H.text(h.cells.change))
        local other = H.row(lv, "log_testLog")
        ck(other ~= nil and other.cells.stat == T("home_logOther", "testLog") and H.text(other.cells.change) == T("home_logEntries", #get("testLog", 1)),
           "HOME-058 another log: its entries in the window")
        local md = lv.detail(m, H.ctx())
        local c = H.ctx()
        md.actions[1].run(nil, c)
        ck(H.line(md, T("home_statOverDays", 7)).value == T("home_logEntries", 2) and c.log.opened[1].m == "economy" and c.log.opened[1].t == "income",
           "HOME-058 the card: entries in the window; Open goes to the module of a known log")
        ck(#lv.detail(other, H.ctx()).actions == 0, "HOME-058 an unknown log has no Open")
    end)
    FOServerLog.get = get
    ck(ok, "HOME-058 the server log checks ran", err)

    -- HOME-059 a Farm row's card
    local d = view.detail(bal, H.ctx())
    ck(H.line(d, T("home_colNow")).value == F.formatMoney(snap.balance) and H.line(d, T("home_statOverDays", 7)).value == F.formatMoney(before.balance)
       and H.line(d, T("home_colChange")).value == "+" .. F.formatMoney(snap.balance - before.balance)
       and H.line(d, T("home_statDaysLogged")).value == tostring(#log), "HOME-059 now, compared value, change and the days recorded")
    ck(d.chart ~= nil and #d.chart.bars == math.min(#log, 12) and d.chart.bars[#d.chart.bars].value == log[#log].balance,
       "HOME-059 a chart of the last 12 records", d.chart and #d.chart.bars)

    -- HOME-051 the comparison window
    local st = {}
    local texts = {}
    for i = 1, 3 do
        local v = H.build("home", "statistics", st)
        texts[#texts + 1] = v.tabAction.text
        v.tabAction.run(H.ctx(st))
    end
    ck(texts[1] == T("home_statWindow", T("home_statOverDays", 7)) and texts[2] == T("home_statWindow", T("home_statOverDays", 30))
       and texts[3] == T("home_statWindow", T("home_statSinceStart")) and st.window == 1,
       "HOME-051 Extra 2 cycles over 7 days, over 30 days, since the start")

    -- HOME-061 tiles
    local k = view.kpis
    ck(k[1].sub == T("home_statKpiChange", F.formatSignedMoney(snap.balance - before.balance), T("home_statOverDays", 7)),
       "HOME-061 tile: balance with its change", k[1].sub)
    ck(k[2].value == F.formatArea(snap.areaHa, 1) and k[2].sub == T("home_statKpiFields", snap.fields) and k[3].value == tostring(snap.animals)
       and k[4].value == tostring(snap.machines) and k[4].sub == F.formatMoney(snap.machineValue),
       "HOME-061 tiles: field area and fields, animals, machines with their value")
    ck(k[5].value == F.formatHours(ps.total / 60) and k[5].sub == T("home_statKpiDays", #log), "HOME-061 tile: play time with the days recorded")

    -- HOME-052 the server's daily record of every farm
    local sampler
    for _, s in ipairs(FOServerLog.samplers) do if s.name == "farmStats" then sampler = s end end
    local e2 = sampler ~= nil and sampler.fn(2) or {}
    ck(sampler ~= nil and e2.balance == farms[2].money and e2.loan == farms[2].loan,
       "HOME-052 the server's daily sampler records any farm's numbers (farm 2 while the player is on farm 1)", e2.balance)
""")

# ---------------------------------------------------------------------------------------------------------------------
# goals
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home goals", r"""
    local function gids()
        local s = {}
        for _, g in ipairs(FOShared.list("goal", 1)) do s[g.gid] = true end
        return s
    end
    local start = gids()
    local function cleanup()
        for _, g in ipairs(FOShared.list("goal", 1)) do
            if not start[g.gid] then FOReminders.removeGoal(g.gid) end
        end
        FOData.invalidate()
    end
    local ok, err = pcall(function()
        local view = H.build("home", "goals")
        local goals = FOShared.list("goal", 1)
        ck(#view.rows == 1 + #goals and #goals > 0 and #FOReminders.getGoals(2) == 0,
           "HOME-070 the goals belong to the farm: farm 1's list, none for farm 2")
        ck(FOShared.kinds.goal ~= nil and FOShared.kinds.goal.max == 30, "HOME-070 kept by the server as a shared kind of the farm")
        ck(table.concat(FOReminders.GOAL_TYPES, ",") == "balance,netWorth,area,fields,animals,machines,loanFree,harvest,stock",
           "HOME-071 the kinds of goal")
        ck(FOShared.put("goal", nil, {type = "bogus", target = 5}) == false and FOShared.put("goal", nil, {type = "stock", target = 5}) == false,
           "HOME-071 an unknown kind, or a stock goal without a good, is refused")

        -- HOME-072 the New goal card
        local state = {}
        local v = H.build("home", "goals", state)
        local d = v.detail(v.rows[1], H.ctx(state))
        ck(v.rows[1].key == "new" and d.title == T("home_goalNew") and d.actions[1].text == T("home_goalAdd") and d.actions[2].text == T("home_goalNextType")
           and d.actions[3].text == T("home_goalNextGood") and d.actions[3].enabled == false, "HOME-072 the first row New goal: Add, Next kind, Next crop (off for balance)")
        local c = H.ctx(state)
        for i = 1, 7 do d.actions[2].run(nil, c) end
        local hv = H.build("home", "goals", state)
        local hd = hv.detail(hv.rows[1], H.ctx(state))
        ck(state.goalType == 8 and H.line(hd, T("home_goalTypeLabel")).value == T("home_goalType_harvest") and hd.actions[3].enabled == true
           and H.line(hd, T("home_goalGood")) ~= nil, "HOME-072 Next kind; a harvest goal picks its crop with Next crop")
        local good1 = H.line(hd, T("home_goalGood")).value
        hd.actions[3].run(nil, c)
        local good2 = H.line(H.build("home", "goals", state).detail(hv.rows[1], H.ctx(state)), T("home_goalGood")).value
        ck(good1 ~= good2, "HOME-072 Next crop changes the crop", good1 .. " " .. good2)
        d.actions[2].run(nil, c)
        d.actions[2].run(nil, c)
        ck(state.goalType == 1, "HOME-072 Next kind wraps around")

        -- HOME-073 Add asks for the target
        local before = #FOShared.list("goal", 1)
        c = H.ctx({goalType = 1})
        d.actions[1].run(nil, c)
        local b = FOPlayers.farmSnapshot(1).balance
        local ask = c.log.asks[1]
        ck(ask ~= nil and ask.prompt == T("home_goalAsk", T("home_goalType_balance"))
           and ask.default == F.formatNumber(math.ceil(math.max(b * 1.5, b + 1) / 50000) * 50000, 0),
           "HOME-073 Add asks for the target with a suggestion a bit above the value now", ask and ask.default)
        local targets = {}
        for _, text in ipairs({"1.5m", "250k", "1,500,000"}) do
            ask.fn(text)
            local list = FOShared.list("goal", 1)
            targets[#targets + 1] = tostring(list[#list].target)
        end
        ck(table.concat(targets, ",") == "1500000,250000,1500000" and #FOShared.list("goal", 1) == before + 3,
           "HOME-073 amounts like 1.5m, 250k or 1,500,000 are accepted", table.concat(targets, ","))
        for _, text in ipairs({"", "abc", "-5", "0"}) do
            local c2 = H.ctx()
            c.toast = c2.toast
            ask.fn(text)
            ck(H.lastToast(c2) == T("home_goalBadNumber"), "HOME-073 a missing or non-positive number is refused: " .. text, H.lastToast(c2))
        end
        ck(#FOShared.list("goal", 1) == before + 3, "HOME-073 refused amounts add nothing")
        cleanup()

        -- HOME-074 free of debt
        c = H.ctx({goalType = 7})
        d.actions[1].run(nil, c)
        local list = FOShared.list("goal", 1)
        local lf = list[#list]
        ck(#c.log.asks == 0 and H.lastToast(c) == T("home_goalAdded") and lf.type == "loanFree" and lf.start == farms[1].loan and lf.target == 0,
           "HOME-074 a free-of-debt goal asks for no target and keeps the loan when it was set")
        local loan = farms[1].loan
        farms[1].loan = loan / 2
        FOData.invalidate()
        local g = FOReminders.getGoal(lf.gid)
        farms[1].loan = loan
        FOData.invalidate()
        ck(math.abs(g.fraction - 0.5) < 1e-9, "HOME-074 its progress counts from the loan when it was set (half paid: 50 %)", g.fraction)
        cleanup()

        -- HOME-075 at most 30
        while #FOShared.list("goal", 1) < 30 do FOReminders.addGoal({type = "fields", target = 99}) end
        local full = H.build("home", "goals")
        local fd = full.detail(full.rows[1], H.ctx())
        ck(H.line(fd, T("home_goalRoom")).value == T("home_goalRoomValue", 30, 30), "HOME-075 the New goal card shows how many are used")
        c = H.ctx({goalType = 3})
        fd.actions[1].run(nil, c)
        if c.log.asks[1] ~= nil then c.log.asks[1].fn("50") end
        ck(FOReminders.MAX_GOALS == 30 and #FOShared.list("goal", 1) == 30 and H.lastToast(c) == T("ui_notAllowed"),
           "HOME-075 a farm has at most 30 goals", H.lastToast(c))
        cleanup()

        -- HOME-076 rows and states (a net worth goal not reached yet has no data without the Economy's numbers)
        FOReminders.addGoal({type = "netWorth", target = 1e12, author = "Spec"})
        local summary = FOEconomy.getSummary
        FOEconomy.getSummary = function() return {} end
        local sv = H.build("home", "goals")
        FOEconomy.getSummary = summary
        local byType = {}
        for _, x in ipairs(FOReminders.getGoals()) do
            if x.type ~= "netWorth" or x.target == 1e12 then byType[x.type] = x end
        end
        local nw, bal, mach = H.row(sv, byType.netWorth.key), H.row(view, byType.balance.key), H.row(view, byType.machines.key)
        ck(H.text(nw.cells.state) == T("home_goalNoData") and H.text(bal.cells.state) == T("home_goalOpenState")
           and H.text(mach.cells.state) == T("home_goalReached"), "HOME-076 states Reached, Open, No data")
        local bg = byType.balance
        ck(math.abs(bal.cells.progress.value - bg.fraction) < 1e-9 and bal.cells.progress.text == F.formatPercent(bg.fraction)
           and bal.cells.now == F.formatMoney(bg.now) and bal.cells.target == F.formatMoney(250000),
           "HOME-076 progress from live data, the value now and the target", bal.cells.now)
        ck(view.sort.key == "state" and bal.sort.state < nw.sort.state and sv and H.row(sv, byType.balance.key).sort.state < nw.sort.state
           and nw.sort.state < mach.sort.state, "HOME-076 sorted by state: open, no data, reached")

        -- HOME-077 reached: the day recorded once, an alert for that day and the next
        local today = F.now().monotonicDay
        FOReminders.addGoal({type = "machines", target = 1, author = "Spec"})
        local nl = FOShared.list("goal", 1)
        local gid = nl[#nl].gid
        local puts = 0
        local put = FOShared.put
        FOShared.put = function(...) puts = puts + 1 return put(...) end
        FOData.invalidate()
        FOReminders.getGoals()
        FOReminders.getGoals()
        FOShared.put = put
        local rec = FOShared.get("goal", gid, 1)
        ck(puts == 1 and rec.doneDay == today, "HOME-077 the day a goal reaches its target is recorded once", puts)
        FOData.invalidate()
        local alert
        for _, a in ipairs(FOData.getAlerts()) do if a.key == "goal_done_" .. gid then alert = a end end
        ck(alert ~= nil and alert.severity == FOData.SEVERITY_WARN and alert.module == "home" and alert.tab == "goals"
           and alert.title == T("home_goalAlert", FOReminders.getGoal(gid).title), "HOME-077 an alert goal reached appears")
        rec.doneDay = today - 1
        FOData.invalidate()
        local nextDay = false
        for _, a in ipairs(FOData.getAlerts()) do if a.key == "goal_done_" .. gid then nextDay = true end end
        rec.doneDay = today - 2
        FOData.invalidate()
        local later = false
        for _, a in ipairs(FOData.getAlerts()) do if a.key == "goal_done_" .. gid then later = true end end
        ck(nextDay and not later, "HOME-077 the alert stays for that day and the next")

        -- HOME-078 a goal's card
        local gv = H.build("home", "goals")
        local bd = gv.detail(H.row(gv, byType.balance.key), H.ctx())
        local labels = {}
        for _, l in ipairs(bd.lines) do labels[#labels + 1] = l.label end
        ck(table.concat(labels, "|") == table.concat({T("home_goalTypeLabel"), T("home_colNow"), T("home_goalTarget"), T("home_goalProgress"),
           T("home_goalLeft"), T("home_goalBy"), T("home_goalSince")}, "|")
           and H.line(bd, T("home_goalLeft")).value == F.formatMoney(250000 - byType.balance.now),
           "HOME-078 kind, now, target, progress, what is left, who set it, since when", table.concat(labels, "|"))
        local md = gv.detail(H.row(gv, "g" .. gid), H.ctx())
        ck(H.line(md, T("home_goalReachedOn")) ~= nil and H.line(md, T("home_goalLeft")) == nil, "HOME-078 the day it was reached")
        ck(bd.actions[1].text == T("home_goalChange") and bd.actions[2].text == T("ui_open") and bd.actions[3].text == T("home_goalDelete"),
           "HOME-078 actions Change target, Open, Delete")
        local ld = gv.detail(H.row(gv, byType.loanFree.key), H.ctx())
        ck(ld.actions[1].text ~= T("home_goalChange"), "HOME-078 no Change target for free of debt")
        c = H.ctx()
        bd.actions[2].run(nil, c)
        ck(c.log.opened[1].m == "economy" and c.log.opened[1].t == "overview", "HOME-078 Open goes to the module of the goal's kind")
        c = H.ctx()
        md.actions[3].run(nil, c)
        ck(#c.log.confirms == 1 and FOShared.get("goal", gid, 1) ~= nil, "HOME-078 Delete asks first")
        -- HOME-079 a new target clears the reached day
        c = H.ctx()
        md.actions[1].run(nil, c)
        c.log.asks[1].fn("500")
        local changed = FOShared.get("goal", gid, 1)
        ck(changed.target == 500 and changed.doneDay == 0, "HOME-079 changing a goal's target clears its reached day", changed.doneDay)
        local dc = H.ctx()
        md.actions[3].run(nil, dc)
        dc.log.confirms[1].fn()
        ck(FOShared.get("goal", gid, 1) == nil, "HOME-078 Delete removes it after Yes")

        -- HOME-080 tiles
        local all = FOReminders.getGoals()
        local open, reached, best = 0, 0, nil
        for _, x in ipairs(all) do
            if x.reached then reached = reached + 1 else
                open = open + 1
                if x.fraction ~= nil and (best == nil or x.fraction > best.fraction) then best = x end
            end
        end
        local tv = H.build("home", "goals")
        ck(tv.kpis[1].value == tostring(open) and tv.kpis[2].value == tostring(reached) and tv.kpis[2].sub == T("home_goalKpiOf", #all)
           and tv.kpis[3].value == F.formatPercent(best.fraction), "HOME-080 tiles: open goals, reached of all, the open goal closest to its target")
    end)
    cleanup()
    ck(ok, "HOME-070 the goal checks ran", err)
""")

# ---------------------------------------------------------------------------------------------------------------------
# search
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home search", r"""
    local function search(q)
        return H.build("home", "search", {query = q})
    end
    local function kinds(v)
        local k = {}
        for _, r in ipairs(v.rows) do k[r.key] = r end
        return k
    end
    local empty = search("")
    ck(#empty.rows == 0 and empty.empty == T("home_searchEmpty"), "HOME-095 without a text the tab explains what it does")
    local nothing = search("zzzqqq")
    ck(#nothing.rows == 0 and nothing.empty == T("home_searchNothing", "zzzqqq"), "HOME-095 without a match it says nothing was found")

    -- HOME-090 asking and matching
    local state = {}
    local v = H.build("home", "search", state)
    local c = H.ctx(state)
    v.tabAction.run(c)
    ck(#c.log.asks == 1 and c.log.asks[1].prompt == T("home_searchAsk"), "HOME-090 Extra 2 asks for a text")
    c.log.asks[1].fn("  fENDT  ")
    ck(state.query == "fENDT", "HOME-090 the text is trimmed", state.query)
    local c2 = H.ctx(state)
    v.summary.actions[1].run(nil, c2)
    ck(#c2.log.asks == 1, "HOME-090 the card's Search button asks too")
    local fv = H.build("home", "search", state)
    local k = kinds(fv)
    ck(k["machine_vvehicle01"] ~= nil and k["machine_vvehicle01"].cells.name == "Fendt 942 Vario", "HOME-090 any case, contained in the name")

    -- HOME-091 what it searches, HOME-094 Open goes to the row
    local function find(q, key, module, tab, rowKey)
        local r = kinds(search(q))[key]
        if r == nil then return false end
        local view = search(q)
        local d = view.detail(H.row(view, key), H.ctx())
        local cc = H.ctx()
        d.actions[1].run(nil, cc)
        local o = cc.log.opened[1]
        return o.m == module and o.t == tab and o.r == rowKey
    end
    local field = FOFields.getOwn()[1]
    ck(find(string.lower(FOFields.displayName(field)), "field_" .. tostring(field.id), "fields", "list", field.id),
       "HOME-091, HOME-094 fields by name; Open goes to the field list")
    ck(find("canola", "field_2", "fields", "list", 2), "HOME-091 fields by crop")
    local other = FOFields.byFarmland(7)
    ck(not other.isOwn and find(string.lower(FOFields.ownerName(other)), "field_7", "fields", "farmlands", nil), "HOME-091, HOME-094 fields by owner; another farm's field opens Fields > Farmlands")
    ck(find("lexion", "machine_vvehicle05", "machines", "fleet", "vvehicle05"), "HOME-091 machines")
    ck(find("sugar beet", "good_5", "storage", "goods", "5"), "HOME-091 goods in storage")
    ck(find("cow barn", "barn_husbandry001", "animals", "barns", "husbandry001"), "HOME-091 animal buildings")
    ck(find("grain mill", "production_ppfake_mill", "production", "plants", "ppfake_mill"), "HOME-091 productions")
    ck(find("stone picking", "contract_cmission4", "contracts", "available", "cmission4"), "HOME-091 contracts")
    ck(find("player one", "player_u1", "multiplayer", "players", "u1"), "HOME-091 players online")
    ck(find("soybeans", "crop_SOYBEAN", "calendar", "crops", "SOYBEAN"), "HOME-091 crops that can be sown")
    local reminder = FOReminders.getReminders()[1]
    ck(find(string.lower(reminder.text), "reminder_" .. tostring(reminder.gid), "calendar", "schedule", reminder.key), "HOME-091 reminders")
    local goal = FOReminders.getGoals()[1]
    ck(find(string.lower(goal.title), "goal_" .. tostring(goal.gid), "home", "goals", goal.key), "HOME-091 goals")
    FOShared.tasks[1] = FOShared.tasks[1] or {}
    table.insert(FOShared.tasks[1], {id = 98765, text = "Spec grease the baler", assignee = "Player Two"})
    local okTask = find("grease the baler", "task_98765", "multiplayer", "tasks", "t98765")
    table.remove(FOShared.tasks[1])
    ck(okTask, "HOME-091 tasks")

    -- HOME-092 other farms' contracts
    local plow = kinds(search("plowing"))
    ck(plow["contract_cmission1"] ~= nil and plow["contract_cmission7"] == nil and plow["contract_cmission10"] == nil,
       "HOME-092 contracts of other farms are not found; available ones are")
    ck(find("harvesting", "contract_cmission8", "contracts", "finished", "cmission8"), "HOME-092 the farm's own contracts are found")

    -- HOME-093 at most 200
    local tasks = FOShared.tasks[1]
    local many = {}
    for i = 1, 250 do many[i] = {id = 50000 + i, text = "Spec bulk " .. i} end
    FOShared.tasks[1] = many
    local big = search("spec bulk")
    FOShared.tasks[1] = tasks
    ck(#big.rows == 200 and big.kpis[2].sub == T("home_searchMax", 200), "HOME-093 at most 200 matches; the tile says the limit is reached",
       #big.rows)
    ck(search("lexion").kpis[2].sub == T("home_searchMatchesSub"), "HOME-093 under the limit the tile says nothing about it")

    -- HOME-094 kind, name and detail
    local mr = H.row(search("lexion"), "machine_vvehicle05")
    ck(H.text(mr.cells.kind) == T("home_kindMachine") and mr.cells.name == "CLAAS Lexion 8900" and H.text(mr.cells.info) == "Harvesters",
       "HOME-094 each match shows its kind, name and a detail")
""")

# ---------------------------------------------------------------------------------------------------------------------
# getting started
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("home start", r"""
    local tabs = FarmOps.getModule("home").tabs
    ck(tabs[1].id == "overview" and tabs[2].id == "start", "HOME-100 Getting started is the second Home tab, right after Overview")
    local view = H.build("home", "start")
    local keys = {}
    for _, r in ipairs(view.rows) do keys[#keys + 1] = r.key end
    ck(table.concat(keys, ",") == "window,settings,fields,planSettings,suggest,plan,why,demand,work,calendar,money,alerts,multiplayer",
       "HOME-104 the guides: window, settings, fields, crop plan setup, suggestions, 5-year plan, rotation verdict, Demand, field work, "
       .. "calendar, money, alerts and the HUD, playing together", table.concat(keys, ","))
    local r = H.row(view, "suggest")
    ck(H.text(r.cells.topic) == T("home_start_suggest") and H.text(r.cells.where) == T("module_plan") .. "  >  " .. T("tab_plan_suggest")
       and H.text(r.cells.what) == T("home_start_suggest_what"), "HOME-102 each guide shows its topic, where it is and what it is for")
    local d = view.detail(r, H.ctx())
    ck(d.notes == T("home_start_suggest_note") and d.sub == T("module_plan") .. "  >  " .. T("tab_plan_suggest"),
       "HOME-102 its card explains it")
    ck(view.summary.notes == T("home_startIntro") and string.find(T("home_startIntro"), "from the top", 1, true) ~= nil,
       "HOME-105 without a selected guide the card says to go through them from the top")
""")
