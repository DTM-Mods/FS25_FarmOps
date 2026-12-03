# Spec checks added in the review of the spec setup (2026-12-02): the logic behind requirements that were [manual]
# before (the FarmOps key, previous / next tab, the HUD hiding, the game's map target, the game's Finances page), the
# player's side of a refused change, the server logs' requests, the server's fleet log, and cards and rules no test
# reached (Work and category cards, Enhanced Loan System loans, renaming areas, sprayers). Runs inside
# tests/test_offline.py with its globals (lua, check, moddesc, ...); everything changed here is put back before the
# next check.


def _spec_review():
    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    T = lambda key, *a: lua.eval("FarmOps.text")(key, *a)

    # --- CORE-008 the FarmOps key opens and closes the window ------------------------------------------------------
    out = ev("""
        if FOScreen.getIsOpen() then FOScreen.instance:close() end
        local steps = {}
        FOMain.onAction()
        steps[#steps + 1] = tostring(FOScreen.getIsOpen())
        FOMain.onAction()
        steps[#steps + 1] = tostring(FOScreen.getIsOpen())
        FOMain.onAction()
        steps[#steps + 1] = tostring(FOScreen.getIsOpen())
        FOScreen.instance:close()
        return table.concat(steps, ",")
    """)
    check(out == "true,false,true", "CORE-008 the FarmOps key opens the window when closed and closes it when open", out)

    # --- CORE-009 the key and multiplayer in modDesc.xml ----------------------------------------------------------------
    action = moddesc.find("actions/action[@name='FARMOPS_MENU']")
    binding = moddesc.find("inputBinding/actionBinding[@action='FARMOPS_MENU']/binding")
    mp = moddesc.find("multiplayer")
    check(action is not None and set(action.get("category", "").split()) == {"ONFOOT", "VEHICLE"}
          and binding is not None and binding.get("device") == "KB_MOUSE_DEFAULT" and binding.get("input") == "KEY_lalt KEY_c"
          and mp is not None and mp.get("supported") == "true",
          "CORE-009, CORE-001 FARMOPS_MENU on foot and in vehicles, left Alt + C by default; multiplayer supported",
          f"{action.attrib if action is not None else None} {binding.attrib if binding is not None else None}")

    # --- CORE-031 previous / next page: the module's tabs, wrapping around ------------------------------------------
    out = ev("""
        FOScreen.open("map", "crops")
        local s = FOScreen.instance
        local n = #s.module.tabs
        local seen = {s.tab.id}
        s:onPageNext(); seen[#seen + 1] = s.tab.id
        s:onPagePrevious(); seen[#seen + 1] = s.tab.id
        s:onPagePrevious(); seen[#seen + 1] = s.tab.id
        s:onPageNext(); seen[#seen + 1] = s.tab.id
        local tabs = s.module.tabs
        local want = {tabs[1].id, tabs[2].id, tabs[1].id, tabs[n].id, tabs[1].id}
        -- a module with one tab: nothing happens
        local module, index = s.module, s.tabIndex
        local selected = 0
        local select = s.selectTab
        s.selectTab = function(...) selected = selected + 1 return select(...) end
        s.module = {id = module.id, tabs = {module.tabs[1]}}
        s.tabIndex = 1
        s:onPageNext(); s:onPagePrevious()
        s.selectTab = nil
        s.module, s.tabIndex = module, index
        s:close()
        return {got = table.concat(seen, ","), want = table.concat(want, ","), n = n, single = selected}
    """)
    check(out.n > 2 and out.got == out.want and out.single == 0,
          "CORE-031 previous / next page step through the module's tabs, wrapping around; one tab: nothing",
          f"{out.got} vs {out.want}, single {out.single}")

    # --- CORE-192 the player's side of a refused change --------------------------------------------------------------
    out = ev("""
        local out = {}
        -- the server logs the refusal (a player of farm 2 changes farm 1's tasks)
        local mp = g_currentMission.missionDynamicInfo.isMultiplayer
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        local before = #logs
        streamReset()
        local e = FOSharedEvent.new({kind = "task", op = "add", farmId = 1, text = "Not mine"})
        e:writeStream(1, {})
        local r = FOSharedEvent.emptyNew()
        r:readStream(1, {getIsServer = function() return false end, userId = 2, sendEvent = function() end})
        out.log = ""
        for i = before + 1, #logs do
            if string.find(logs[i], "refused a change from user", 1, true) then out.log = logs[i] end
        end
        g_currentMission.missionDynamicInfo.isMultiplayer = mp
        -- the sender's game: with the window open the not-allowed message, closed nothing on the screen
        FOScreen.open("home", "overview")
        local s = FOScreen.instance
        local toasts = {}
        s.toast = function(self, text, color) toasts[#toasts + 1] = tostring(text) .. "|" .. tostring(color) end
        before = #logs
        FOShared.onRefused({kind = "task", op = "add", farmId = 1})
        out.open = table.concat(toasts, ";")
        out.clientLog = logs[#logs] or ""
        out.logged = #logs > before
        s:close()
        FOShared.onRefused({kind = "pin", op = "add", farmId = 1})
        out.closed = #toasts
        s.toast = nil
        return out
    """)
    check(out.log == "[FarmOps] refused a change from user 2 (farm 2): task add",
          "CORE-192 the server logs a refused change ('refused a change from user ...')", out.log)
    check(out.open == T("ui_notAllowed") + "|bad" and out.closed == 1 and out.logged
          and "refused a change: task add" in out.clientLog,
          "CORE-192 a refusal coming back shows the not-allowed message while the window is open (none when closed)",
          f"{out.open} closed={out.closed} {out.clientLog}")

    # --- CORE-203, CORE-204 server logs: an admin gets any farm's entries; a client asks in the background -----------
    out = ev("""
        local out = {}
        local name = "reviewLog"
        FOServerLog.register(name, {max = 1000})
        for i = 1, 5 do FOServerLog.append(name, 1, {v = i}) end
        -- the server: a player of farm 2 asks for farm 1's log; as an admin they get it
        local users = g_currentMission.userManager.users
        local function ask(userId)
            local back = {}
            streamReset()
            FOLogRequestEvent.new(name, 1, 2):writeStream(1, {})
            FOLogRequestEvent.emptyNew():readStream(1, {getIsServer = function() return false end, userId = userId,
                sendEvent = function(_, e) back[#back + 1] = e end})
            return back
        end
        out.player = #ask(2)
        users[2].master = true
        local admin = ask(2)
        users[2].master = nil
        out.admin = #admin == 1 and (#admin[1].entries .. ":" .. admin[1].entries[1].v .. "-" .. admin[1].entries[3].v) or "none"
        -- a client: reading the log asks the server for newer entries, at most every 15 seconds
        local server = g_currentMission.getIsServer
        local mp = g_currentMission.missionDynamicInfo.isMultiplayer
        g_currentMission.getIsServer = function() return false end
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        local logs = FOServerLog.logs[name]
        FOServerLog.logs[name] = nil
        FOServerLog.requested = {}
        local time = g_time
        local sent = #sentToServer
        local function asked()
            local list = {}
            for i = sent + 1, #sentToServer do
                local e = sentToServer[i]
                list[#list + 1] = tostring(e.name) .. "/" .. tostring(e.farmId) .. "/" .. tostring(e.lastSeq)
            end
            sent = #sentToServer
            return table.concat(list, ",")
        end
        FOServerLog.get(name, 1)
        out.first = asked()
        g_time = g_time + 14999
        FOServerLog.get(name, 1)
        out.soon = asked()
        g_time = g_time + 1
        FOServerLog.get(name, 1)
        out.later = asked()
        -- the answer: newer entries are added; "more" asks for the rest at once, from the last one received
        FOServerLog.receive(name, 1, {{seq = 1, v = 1}, {seq = 2, v = 2}}, true)
        out.more = asked()
        FOServerLog.receive(name, 1, {{seq = 2, v = 2}, {seq = 3, v = 3}}, false)
        out.done = asked()
        local got = {}
        for _, e in ipairs(FOServerLog.logs[name][1].entries) do got[#got + 1] = e.v end
        out.got = table.concat(got, ",")
        g_time = time
        g_currentMission.getIsServer = server
        g_currentMission.missionDynamicInfo.isMultiplayer = mp
        FOServerLog.logs[name] = nil
        FOServerLog.defs[name] = nil
        FOServerLog.requested = {}
        return out
    """)
    check(out.player == 0 and out.admin == "3:3-5",
          "CORE-203 another farm's player gets nothing of a farm's log, an admin gets any farm's newer entries",
          f"{out.player} {out.admin}")
    check(out.first == "reviewLog/1/0" and out.soon == "" and out.later == "reviewLog/1/0",
          "CORE-203 a client asks the server for newer entries in the background, at most every 15 seconds",
          f"{out.first} | {out.soon} | {out.later}")
    check(out.more == "reviewLog/1/2" and out.done == "" and out.got == "1,2,3",
          "CORE-204 an answer with more to come asks for the rest at once; entries already there aren't added twice",
          f"{out.more} | {out.done} | {out.got}")

    # --- MACH-150 to MACH-153 the server's fleet log ---------------------------------------------------------------------
    out = ev("""
        local out = {}
        local L = FOFleetLog
        local saved = {known = L.known, lastFuel = L.lastFuel, fuelUsed = L.fuelUsed, lastEntry = L.lastEntry,
                       timer = L.timer, elapsed = L.elapsed}
        local append, compare, scan = FOServerLog.append, L.compare, L.scan
        local readFuel, readFarm = FOFleet.readFuel, FOFleet.readFarm
        local logged = {}
        FOServerLog.append = function(name, farmId, entry)
            logged[#logged + 1] = {name = name, farmId = farmId, entry = entry}
        end
        local function events()
            local list = {}
            for _, l in ipairs(logged) do
                local e = l.entry
                list[#list + 1] = l.name .. ":" .. l.farmId .. ":" .. tostring(e.k) .. ":" .. tostring(e.u) .. ":"
                    .. tostring(e.pr or e.v)
            end
            table.sort(list)
            logged = {}
            return table.concat(list, ",")
        end
        -- MACH-150 / 151 came and left between two looks
        local known = next(L.lastEntries(1))
        out.known = tostring(known)
        local before = {
            a = {farmId = 1, name = "A", config = "a.xml", hours = 10, value = 5000, price = 9000},
            b = {farmId = 1, name = "B", config = "b.xml", hours = 2, value = 0, price = 7000, leased = true},
            r = {farmId = 1, name = "R", config = "r.xml", hours = 3, value = 800, price = 1000},
        }
        local now = {
            c = {farmId = 1, name = "C", config = "c.xml", hours = 0, value = 11000, price = 12000},
            d = {farmId = 1, name = "D", config = "d.xml", hours = 0, value = 0, price = 6000, leased = true},
            r2 = {farmId = 1, name = "R", config = "r.xml", hours = 3.01, value = 800, price = 1000},
        }
        now[known] = {farmId = 1, name = "K", config = "k.xml", hours = 1, value = 1, price = 1}
        L.compare(before, now, false)
        out.events = events()
        -- the looks: every 5 seconds; machines that came within the first 60 seconds are not compared
        L.reset()
        local looks, compared = 0, 0
        L.scan = function(...) looks = looks + 1 return scan(...) end
        L.compare = function() compared = compared + 1 end
        local times = {}
        for i = 1, 14 do
            L.update(5000)
            times[#times + 1] = looks .. "/" .. compared
        end
        out.looks = table.concat(times, " ")
        L.scan, L.compare = scan, compare
        -- MACH-152 fuel: the drop of the tank between two looks
        L.reset()
        L.known = {}
        local vehicle = fakeMachines.massey
        local uid = vehicle:getUniqueId()
        local levels = {100, 90, 150, 40, 30}
        local level = 0
        FOFleet.readFuel = function(v)
            if v == vehicle then return nil, level, 200 end
            return readFuel(v)
        end
        local used = {}
        for _, l in ipairs(levels) do
            level = l
            L.scan()
            used[#used + 1] = tostring(L.fuelUsed[uid] or 0)
        end
        out.fuel = table.concat(used, ",")
        FOFleet.readFuel = readFuel
        logged = {}
        -- MACH-153 the daily entry
        local day = FarmOps.now().monotonicDay
        local dpp = math.max(1, FarmOps.now().daysPerPeriod or 1)
        local machine = {uid = "m1", hours = 10, damage = 0.1, value = 1000}
        FOFleet.readFarm = function(farmId) return farmId == 1 and {machine} or {} end
        local function sample(change, fuel, prevDay, noPrev)
            machine.hours, machine.damage, machine.value, machine.isLeased = 10, 0.1, 1000, change.leased
            for k, v in pairs(change) do machine[k] = v end
            L.lastEntry[1] = {m1 = (not noPrev) and {k = "d", u = "m1", h = 10, dm = 0.1, v = 1000, day = prevDay or day} or nil}
            L.fuelUsed = {m1 = fuel or 0}
            logged = {}
            L.sampleFarm(1)
            local e = logged[1] and logged[1].entry
            if e == nil then return "-" end
            return logged[1].name .. ":" .. e.h .. ":" .. e.dm .. ":" .. e.v .. ":" .. e.fu .. ":" .. tostring(e.ls)
                .. ":" .. tostring(L.fuelUsed.m1)
        end
        out.daily = table.concat({
            sample({hours = 10.005, damage = 0.104, value = 1009}, 0.4),
            sample({hours = 10.02}),
            sample({damage = 0.106}),
            sample({value = 1011}),
            sample({}, 0.6),
            sample({}, 0, day - dpp + 1),
            sample({}, 0, day - dpp),
            sample({leased = true}, 0, nil, true),
        }, " ")
        out.limits = (FOServerLog.defs[L.EVENTS] or {}).max .. "/" .. (FOServerLog.defs[L.DAILY] or {}).max
            .. "/" .. L.SCAN_INTERVAL .. "/" .. L.STARTUP_GRACE
        FOServerLog.append = append
        FOFleet.readFarm = readFarm
        for k, v in pairs(saved) do L[k] = v end
        FOData.invalidate()
        return out
    """)
    check(out.known != "nil" and out.events == "fleetEvents:1:buy:c:12000,fleetEvents:1:lease:d:6000,"
          "fleetEvents:1:return:b:0,fleetEvents:1:sell:a:5000",
          "MACH-150 a machine that came is logged as bought (leased: lease) with its price, one that left as sold "
          "(leased: return) with its value", out.events)
    check("r" not in [e.split(":")[3] for e in out.events.split(",")] and out.known not in out.events,
          "MACH-151 a vehicle reset (same configuration and hours) and a machine already in the daily log are not logged",
          out.events)
    check(out.looks == "1/0 2/0 3/0 4/0 5/0 6/0 7/0 8/0 9/0 10/0 11/0 12/1 13/2 14/3",
          "MACH-150, MACH-151 a look every 5 seconds; machines are compared only after the first 60 seconds", out.looks)
    check(out.fuel == "0,10,10,10,20", "MACH-152 fuel used = the tank's drops; refueling and a drop of half the tank "
          "or more count nothing", out.fuel)
    check(out.daily == "- fleetDaily:10.02:0.1:1000:0:nil:0 fleetDaily:10:0.106:1000:0:nil:0 "
          "fleetDaily:10:0.1:1011:0:nil:0 fleetDaily:10:0.1:1000:0.6:nil:0 - fleetDaily:10:0.1:1000:0:nil:0 "
          "fleetDaily:10:0.1:1000:0:true:0",
          "MACH-153 a daily entry when hours, damage, value or fuel changed enough, else once a month; a new machine "
          "at once (leased marked)", out.daily)
    check(out.limits == "2000/8000/5000/60000", "MACH-150, MACH-153 the logs keep 2,000 events and 8,000 daily entries "
          "per farm; a look every 5 seconds, 60 seconds of start-up", out.limits)

    # --- MACH-029, MACH-123 the cards of the Work view and of the totals per category ----------------------------------
    out = ev("""
        local H = SPEC_HMP
        local T, F = FarmOps.text, FarmOps
        local out = {}
        -- MACH-123 Costs > totals per category: the large tractors (a bought Fendt and a leased T7)
        local state = {}
        local view = H.build("machines", "costs", state)
        view.tabAction.run(H.ctx(state))
        view = H.build("machines", "costs", state)
        local row = H.row(view, "cat_TRACTORSL")
        local card = view.detail(row)
        local machines = {}
        for _, e in ipairs(FOFleet.getAll()) do
            if row ~= nil and e.categoryName == FOFleet.byKey("vvehicle01").categoryName then machines[#machines + 1] = e end
        end
        table.sort(machines, function(a, b) return (a.dailyCost or 0) > (b.dailyCost or 0) end)
        local upkeep, leasing, value = 0, 0, 0
        local want = {}
        for _, e in ipairs(machines) do
            upkeep = upkeep + (e.upkeep or 0)
            leasing = leasing + (e.leasePerDay or 0)
            value = value + (e.value or 0)
            want[#want + 1] = e.name .. "=" .. T("mach_perDay", F.formatMoney(e.dailyCost or 0)) .. "=" .. (e.isLeased and "accent" or "text")
        end
        local got = {}
        for i = 2, #card.lines do
            local l = card.lines[i]
            got[#got + 1] = l.label .. "=" .. l.value .. "=" .. l.color
        end
        out.catFirst = card.lines[1].label .. "=" .. card.lines[1].value .. "=" .. tostring(card.lines[1].header)
        out.catWantFirst = T("ui_total") .. "=" .. T("mach_perDay", F.formatMoney(upkeep + leasing)) .. "=true"
        out.catGot, out.catWant = table.concat(got, "|"), table.concat(want, "|")
        out.catLeased = leasing > 0 and #machines == 2
        out.catNote = card.notes == T("mach_categoryNote", F.formatMoney(value))
        -- at most 13 lines: a category with 20 machines
        local many = {title = "Many", count = 20, value = 0, upkeep = 0, leasing = 0, machines = {}}
        for i = 1, 20 do many.machines[i] = {name = "M" .. i, dailyCost = i} end
        local getAll = FOFleet.getAll
        FOFleet.getAll = function()
            local list = {}
            for i = 1, 20 do
                list[i] = {key = "many" .. i, name = "M" .. i, categoryName = "MANY", category = "Many", dailyCost = i,
                           upkeep = i, value = 1, hours = 1, ageMonths = 1}
            end
            return list
        end
        view = H.build("machines", "costs", state)
        local mrow = view.rows[1]
        local mcard = mrow ~= nil and view.detail(mrow) or {lines = {}}
        out.manyLines = #mcard.lines .. ":" .. tostring(mcard.lines[2] and mcard.lines[2].label)
        FOFleet.getAll = getAll
        -- MACH-029 Availability > Work: the card of a kind of work
        state = {}
        view = H.build("machines", "availability", state)
        view.tabAction.run(H.ctx(state))
        view = H.build("machines", "availability", state)
        local c = H.ctx(state)
        local cultivate = view.detail(H.row(view, "kind_cultivate"))
        out.workTitle = cultivate.title == T("mach_kind_cultivate")
        out.workFirst = cultivate.lines[1].label .. "=" .. cultivate.lines[1].value
        out.workBest = T("mach_jobBest") .. "=Fendt 942 Vario + Lemken Karat 12"
        local labels = {}
        for _, l in ipairs(cultivate.lines) do labels[#labels + 1] = l.label end
        out.workLabels = table.concat(labels, "|")
        out.workLines = 0
        for _, r in ipairs(view.rows) do
            local d = view.detail(r)
            if d ~= nil and #d.lines > out.workLines then out.workLines = #d.lines end
        end
        local acts = {}
        for _, a in ipairs(cultivate.actions) do acts[#acts + 1] = a.text end
        out.workActions = table.concat(acts, "|")
        cultivate.actions[1].run(nil, c)
        out.workOpens = c.log.opened[1] ~= nil and (c.log.opened[1].m .. "/" .. c.log.opened[1].t) or "-"
        -- a kind without a set: only Field work
        local none
        for _, r in ipairs(view.rows) do
            local d = view.detail(r)
            if d ~= nil and d.badge ~= nil and (d.badge.text == T("mach_job_noImplement") or d.badge.text == T("mach_job_noTractor")) then
                none = d
            end
        end
        out.noneActions = none ~= nil and #none.actions or -1
        return out
    """)
    check(out.catFirst == out.catWantFirst and out.catGot == out.catWant and out.catLeased and out.catNote,
          "MACH-123 a category's card: its daily costs, then its machines by daily cost (leased in the accent color), "
          "and the category's value", f"{out.catFirst} | {out.catGot} vs {out.catWant}")
    check(out.manyLines == "13:M20", "MACH-123 a category's card has at most 13 lines, the most expensive machine first",
          out.manyLines)
    check(out.workTitle and out.workFirst == out.workBest and T("mach_jobState") in out.workLabels.split("|")
          and T("mach_widthSpeed") in out.workLabels.split("|") and out.workLines <= 13,
          "MACH-029 a kind of work's card: the best set, its state, width, speed and rate (at most 13 lines)",
          f"{out.workFirst} | {out.workLabels}")
    check(out.workActions == "|".join([T("mach_toFieldWork"), T("mach_enter"), T("ui_showOnMap")])
          and out.workOpens == "work/list" and out.noneActions == 1,
          "MACH-029 the card offers Field work, and Get in and Show on map when the farm has a set",
          f"{out.workActions} {out.workOpens} none={out.noneActions}")

    # --- ECO-124 an Enhanced Loan System loan's card ---------------------------------------------------------------------
    out = ev("""
        local S = SpecEco
        local T, F = S.T, FarmOps
        S.els()
        local view = S.build("loan")
        local rows = S.rows(view)
        local function card(key)
            local d = view.detail(rows[key])
            local got = {}
            for _, l in ipairs(d.lines) do
                got[#got + 1] = l.label .. "=" .. l.value .. (l.bar ~= nil and ("~" .. string.format("%.2f", l.bar)) or "")
            end
            return d.title .. ":" .. table.concat(got, "|")
        end
        local out = {running = card("els1"), paid = card("els2")}
        out.wantRunning = T("eco_elsLoan") .. ":" .. table.concat({
            T("eco_elsAmount") .. "=" .. F.formatMoney(100000), T("eco_elsRest") .. "=" .. F.formatMoney(60000) .. "~0.40",
            T("eco_elsInterest") .. "=3.00 %", T("eco_elsMonths") .. "=24", T("eco_elsState") .. "=" .. T("eco_elsRunning"),
            T("eco_elsYearInterest") .. "=" .. F.formatMoney(1800)}, "|")
        out.wantPaid = T("eco_elsLoan") .. ":" .. table.concat({
            T("eco_elsAmount") .. "=" .. F.formatMoney(5000), T("eco_elsRest") .. "=" .. F.formatMoney(0) .. "~1.00",
            T("eco_elsInterest") .. "=2.00 %", T("eco_elsMonths") .. "=0", T("eco_elsState") .. "=" .. T("eco_elsPaidOff")}, "|")
        S.restore()
        return out
    """)
    check(out.running == out.wantRunning and out.paid == out.wantPaid,
          "ECO-124 an Enhanced Loan System loan's card: borrowed, still owed (share paid back), rate, months left, state; "
          "a running loan's interest a year", f"{out.running} | {out.paid}")

    # --- MAP-190 renaming an own drawn field ------------------------------------------------------------------------------
    out = ev("""
        local A = FOFieldAreas
        local out = {}
        FOData.invalidate()
        FOScreen.open("map", "areas")
        local view = FOScreen.instance.view
        local meadow
        for _, info in ipairs(FOFields.getOwn(true)) do if info.isCustom then meadow = info end end
        local gid = meadow.customGid
        local old = A.get(A.KIND_FIELD, gid).name
        local toasts, asked = {}, {}
        local c = {state = {}, toast = function(text, color) toasts[#toasts + 1] = tostring(text) .. "|" .. tostring(color) end}
        c.askText = function(prompt, default, fn) asked[#asked + 1] = prompt .. "=" .. tostring(default) fn(c.answer) end
        local function rename(answer)
            FOData.invalidate()
            FOScreen.open("map", "areas")
            view = FOScreen.instance.view
            local row
            for _, r in ipairs(view.rows) do if r.key == "f" .. meadow.id then row = r end end
            c.answer = answer
            view.detail(row, c).actions[1].run(row, c)
            return A.get(A.KIND_FIELD, gid).name
        end
        out.long = rename("   " .. string.rep("n", 50) .. "  ")
        out.empty = rename("   ")
        out.short = rename("North meadow")
        out.asked = asked[1]
        out.wantAsked = FarmOps.text("area_askOwnName") .. "=" .. old
        out.toasts = table.concat(toasts, ";")
        rename(old)
        out.back = A.get(A.KIND_FIELD, gid).name == old
        FOScreen.instance:close()
        FOData.invalidate()
        return out
    """)
    saved, err = T("area_saved") + "|good", T("area_errName") + "|bad"
    check(out.asked == out.wantAsked and out.long == "n" * 40 and out.empty == "n" * 40 and out.short == "North meadow"
          and out.toasts == ";".join([saved, err, saved]) and out.back,
          "MAP-190 Rename offers the old name; the name is trimmed and cut at 40 characters, an empty one refused",
          f"{out.asked} {out.long!r} {out.empty!r} {out.short!r} {out.toasts}")

    # --- WORK-035 what a sprayer can do -----------------------------------------------------------------------------------
    out = ev("""
        local getAll = FOFleet.getAll
        local function sprayer(name, fills)
            local v = {spec_sprayer = {fillUnitIndex = 1}}
            if fills ~= nil then
                function v:getFillUnitSupportedFillTypes(index)
                    local set = {}
                    for _, f in ipairs(fills) do set[g_fillTypeManager:getFillTypeIndexByName(f)] = true end
                    return set
                end
            end
            return {key = "v" .. name, name = name, vehicle = v}
        end
        FOFleet.getAll = function()
            return {sprayer("liquid", {"LIQUIDFERTILIZER", "HERBICIDE"}), sprayer("lime", {"LIME"}),
                    sprayer("water", {"WATER"}), sprayer("unknown", nil)}
        end
        FOData.invalidate()
        local got = {}
        for _, tool in ipairs(FOTreatments.getImplements()) do
            got[#got + 1] = tool.name .. "=" .. tostring(tool.tools.sprayerFertilizer) .. "," .. tostring(tool.tools.sprayerLime)
                .. "," .. tostring(tool.tools.sprayerHerbicide)
        end
        FOFleet.getAll = getAll
        FOData.invalidate()
        table.sort(got)
        return table.concat(got, " ")
    """)
    check(out == "lime=nil,true,nil liquid=true,nil,true unknown=true,true,true water=nil,nil,nil",
          "WORK-035 a sprayer fertilizes, limes or weeds by the fill types it takes; unknown fill types: all three", out)

    # --- CORE-150 when the HUD draws nothing ------------------------------------------------------------------------------
    out = ev("""
        local s = FarmOps.settings
        local saved = {hudEnabled = s.hudEnabled, hudInMenus = s.hudInMenus}
        local open, hud = g_gui.open, g_currentMission.hud
        local function texts()
            rendered = {}
            FOHud.draw()
            return #rendered
        end
        local out = {}
        s.hudEnabled, s.hudInMenus, g_gui.open = true, false, nil
        out.normal = texts()
        g_gui.open = "InGameMenu"
        out.menu = texts()
        s.hudInMenus = true
        out.menuAllowed = texts()
        s.hudInMenus, g_gui.open = false, nil
        g_currentMission.hud = {getIsVisible = function() return false end}
        out.hidden = texts()
        g_currentMission.hud = {getIsVisible = function() return true end}
        out.shown = texts()
        g_currentMission.hud = hud
        s.hudEnabled = false
        out.off = texts()
        s.hudEnabled, s.hudInMenus = saved.hudEnabled, saved.hudInMenus
        g_gui.open = open
        rendered = {}
        return out
    """)
    check(out.normal > 0 and out.menu == 0 and out.menuAllowed == out.normal and out.hidden == 0
          and out.shown == out.normal and out.off == 0,
          "CORE-150 no HUD while it is off, while a menu is open (unless HUD in menus) or the game's HUD is hidden",
          str(dict(out)))

    # --- ECO-007, ADV-050 the game's Finances page --------------------------------------------------------------------
    out = ev("""
        local out = {}
        local function ctx()
            local c = {state = {}, now = FarmOps.now(), farmId = FarmOps.getFarmId(), toasts = {}, opened = {}}
            c.open = function(m, t, k) c.opened[#c.opened + 1] = m .. "/" .. t end
            c.toast = function(text, color) c.toasts[#c.toasts + 1] = tostring(text) .. "|" .. tostring(color) end
            c.refresh = function() end
            c.screen = {close = function() c.closed = (c.closed or 0) + 1 end}
            return c
        end
        local function tab(module, id)
            FOData.invalidate()
            for _, t in ipairs(FarmOps.getModule(module).tabs) do
                if t.id == id then return t.build(ctx()) end
            end
        end
        local function find(actions, text)
            for _, a in ipairs(actions or {}) do if a.text == text then return a end end
        end
        local label = FarmOps.text("eco_openGameFinances")
        -- the cards that offer it
        local overview = tab("economy", "overview")
        local income = tab("economy", "income")
        local loan = tab("economy", "loan")
        local incomeCard = income.detail(income.rows[1], ctx())
        local loanCard = loan.detail(loan.rows[1], ctx())
        out.offered = tostring(find(overview.summary.actions, label) ~= nil) .. tostring(find(incomeCard.actions, label) ~= nil)
            .. tostring(find(loanCard.actions, label) ~= nil)
        -- a game without the page (the fake has none): grayed out, and pressing it says so
        local a = find(loanCard.actions, label)
        local c = ctx()
        out.offEnabled = tostring(a.enabled)
        out.offRun = tostring(a.run(nil, c)) .. "|" .. table.concat(c.toasts, ";") .. "|" .. tostring(c.closed)
        -- a game with the page: the window closes, the game's menu opens at its Finances page
        local calls = {}
        local gui, center, types = g_gui.showGui, g_messageCenter, MessageType
        g_gui.showGui = function(_, name) calls[#calls + 1] = "showGui:" .. tostring(name) end
        g_messageCenter = {publish = function(_, kind) calls[#calls + 1] = "publish:" .. tostring(kind) end}
        MessageType = setmetatable({GUI_INGAME_OPEN_FINANCES_SCREEN = "FINANCES"}, {__index = types})
        loan = tab("economy", "loan")
        a = find(loan.detail(loan.rows[1], ctx()).actions, label)
        c = ctx()
        out.onEnabled = tostring(a.enabled)
        out.onRun = tostring(a.run(nil, c)) .. "|" .. tostring(c.closed) .. "|" .. table.concat(calls, ",") .. "|" .. #c.toasts
        -- ADV-050 the Advisor's loan card: Game finances first, then Economy > Loan and Advisor > Land deals
        calls = {}
        local adv = tab("advisor", "loan")
        local card = adv.detail(adv.rows[1], ctx())
        c = ctx()
        out.advTexts = card.actions[1].text .. "|" .. tostring(card.actions[1].enabled)
        card.actions[1].run(nil, c)
        out.advRun = tostring(c.closed) .. "|" .. table.concat(calls, ",")
        card.actions[2].run(nil, c)
        card.actions[3].run(nil, c)
        out.advOpens = table.concat(c.opened, ",")
        g_gui.showGui, g_messageCenter, MessageType = gui, center, types
        FOData.invalidate()
        return out
    """)
    check(out.offered == "truetruetrue",
          "ECO-007 Game finances is on the Overview summary, an income or cost card and the game loan's card", out.offered)
    check(out.offEnabled == "false" and out.offRun == f"false|{T('eco_noFinancePage')}|bad|nil",
          "ECO-007 without the game's Finances page the button is grayed out and pressing it says so",
          f"{out.offEnabled} {out.offRun}")
    check(out.onEnabled == "true" and out.onRun == "false|1|showGui:InGameMenu,publish:FINANCES|0",
          "ECO-007 Game finances closes the window and opens the game's menu at its Finances page",
          f"{out.onEnabled} {out.onRun}")
    check(out.advTexts == T("adv_financesPage") + "|true" and out.advRun == "1|showGui:InGameMenu,publish:FINANCES"
          and out.advOpens == "economy/loan,advisor/land",
          "ADV-050 the loan card: Game finances (as in Economy), then Economy > Loan and Advisor > Land deals",
          f"{out.advTexts} {out.advRun} {out.advOpens}")

    # --- MAP-205 Objects: set and remove the game's map target -------------------------------------------------------
    out = ev("""
        local out = {}
        local list = g_currentMission.placeableSystem.placeables
        local p = {uniqueId = "rev_factory", name = "Review Factory", ownerFarmId = 0, rootNode = {x = 50, z = 60},
                   spec_productionPoint = {}}
        function p:getName() return self.name end
        function p:getOwnerFarmId() return self.ownerFarmId end
        function p:getUniqueId() return self.uniqueId end
        table.insert(list, p)
        local saved = g_currentMission.currentMapTargetHotspot
        g_currentMission.currentMapTargetHotspot = nil
        local toasts = {}
        local c = {state = {}, toast = function(text, color) toasts[#toasts + 1] = tostring(text) .. "|" .. tostring(color) end}
        local function card(uid)
            FOData.invalidate()
            FOScreen.open("map", "objects")
            local view = FOScreen.instance.view
            for _, row in ipairs(view.rows) do
                if row.key == "o" .. uid then return view.detail(row, c), row end
            end
        end
        local d, row = card("fake_farmhouse")
        local hotspot = FAKE_MAP.farmhouse:getHotspot(1)
        out.before = d.actions[1].text .. "|" .. tostring(d.actions[1].enabled)
        d.actions[1].run(row, c)
        out.set = tostring(g_currentMission.currentMapTargetHotspot == hotspot)
        d, row = card("fake_farmhouse")
        out.after = d.actions[1].text
        d.actions[1].run(row, c)
        out.removed = tostring(g_currentMission.currentMapTargetHotspot == nil)
        d, row = card("rev_factory")
        out.none = d.actions[1].text .. "|" .. tostring(d.actions[1].enabled)
        d.actions[1].run(row, c)
        out.noneTarget = tostring(g_currentMission.currentMapTargetHotspot == nil)
        out.toasts = table.concat(toasts, ";")
        for i = #list, 1, -1 do if list[i] == p then table.remove(list, i) end end
        g_currentMission.currentMapTargetHotspot = saved
        FOScreen.instance:close()
        FOData.invalidate()
        return out
    """)
    on, off = T("map_targetOn"), T("map_targetOff")
    check(out.before == on + "|true" and out.set == "true" and out.after == off and out.removed == "true",
          "MAP-205 Set map target makes the object's marker the game's target; on the target it reads Remove and takes it off",
          f"{out.before} {out.set} {out.after} {out.removed}")
    check(out.toasts.split(";")[:2] == [T("map_targetSet", "Farmhouse") + "|good", T("map_targetRemoved") + "|good"],
          "MAP-205 setting and removing the map target say so", out.toasts)
    check(out.none == on + "|false" and out.noneTarget == "true"
          and out.toasts.split(";")[2:] == [T("map_targetUnavailable") + "|bad"],
          "MAP-205 an object without a map marker can't be a target (grayed out)", f"{out.none} {out.toasts}")

    # --- MKT-007, MKT-062 Market: the game's map target on a selling point ---------------------------------------------
    out = ev("""
        local S = SpecMkt
        local out = {}
        local saved = g_currentMission.currentMapTargetHotspot
        g_currentMission.currentMapTargetHotspot = nil
        local function find(actions, a, b)
            for _, x in ipairs(actions or {}) do if x.text == a or x.text == b then return x end end
        end
        local set, clear = S.T("mkt_setTarget"), S.T("mkt_clearTarget")
        -- MKT-007 Prices: the best selling point; pressed again it stays (no toggle)
        local wheat = S.ft("WHEAT")
        local view, c = S.build("prices")
        local good = FOMarket.getGoods()[wheat]
        local hotspot = good.bestInfo.placeable:getHotspot(1)
        local a = find(view.detail({key = wheat}, c).actions, set, clear)
        out.prices = a.text .. "|" .. tostring(a.enabled)
        out.refresh1 = tostring(a.run(nil, c))
        out.first = tostring(g_currentMission.currentMapTargetHotspot == hotspot)
        view, c = S.build("prices")
        a = find(view.detail({key = wheat}, c).actions, set, clear)
        out.again = a.text
        a.run(nil, c)
        out.second = tostring(g_currentMission.currentMapTargetHotspot == hotspot) .. "|" .. tostring(c.toasts[1][1]) .. "|" .. tostring(c.toasts[1][2])
        out.wantToast = S.T("mkt_targetSet", good.bestInfo.name)
        g_currentMission.currentMapTargetHotspot = nil
        -- MKT-062 Selling points: toggles, the list marks the target
        local st = S.station("Harbour")
        local key = st.owningPlaceable.uniqueId
        view, c = S.build("stations")
        a = find(view.detail({key = key}, c).actions, set, clear)
        out.st1 = a.text .. "|" .. tostring(a.enabled)
        out.stRefresh = tostring(a.run(nil, c))
        out.stSet = tostring(g_currentMission.currentMapTargetHotspot == st.owningPlaceable:getHotspot(1))
        view, c = S.build("stations")
        local rows = S.rows(view)
        local r = rows[key]
        out.marked = tostring(r.icon) .. "|" .. tostring(r.iconColor) .. "|" .. S.text(r.cells.name) .. "|" .. tostring(r.cells.name.color)
        out.wantName = S.T("mkt_isTarget", st.owningPlaceable:getName())
        local others = 0
        for k, row in pairs(rows) do if k ~= key and row.icon == "flag" then others = others + 1 end end
        out.others = others
        a = find(view.detail({key = key}, c).actions, set, clear)
        out.st2 = a.text
        a.run(nil, c)
        out.stCleared = tostring(g_currentMission.currentMapTargetHotspot == nil) .. "|" .. tostring(c.toasts[1][1])
        -- a selling point without a map marker
        S.addStations(1)
        view, c = S.build("stations")
        a = find(view.detail({key = "extraStation1"}, c).actions, set, clear)
        out.noMarker = a.text .. "|" .. tostring(a.enabled)
        a.run(nil, c)
        out.noMarkerRun = tostring(g_currentMission.currentMapTargetHotspot == nil) .. "|" .. tostring(c.toasts[1][1]) .. "|" .. tostring(c.toasts[1][2])
        S.restore()
        g_currentMission.currentMapTargetHotspot = saved
        return out
    """)
    set_t, clear_t = T("mkt_setTarget"), T("mkt_clearTarget")
    check(out.prices == set_t + "|true" and out.first == "true" and out.refresh1 == "false"
          and out.again == set_t and out.second == f"true|{out.wantToast}|good",
          "MKT-007 Set map target on a good's card targets its best selling point; pressed again it stays set",
          f"{out.prices} {out.first} {out.again} {out.second}")
    check(out.st1 == set_t + "|true" and out.stRefresh == "true" and out.stSet == "true" and out.st2 == clear_t
          and out.stCleared == f"true|{T('mkt_targetCleared')}",
          "MKT-062 Selling points: Set map target / Remove map target toggles the game's target",
          f"{out.st1} {out.stSet} {out.st2} {out.stCleared}")
    check(out.marked == f"flag|accent|{out.wantName}|accent" and out.others == 0,
          "MKT-062 the list marks the current target: a flag, '<name> · map target' in the accent color",
          f"{out.marked} others={out.others}")
    check(out.noMarker == set_t + "|false" and out.noMarkerRun == f"true|{T('mkt_noTarget')}|bad",
          "MKT-007 a selling point without a map marker can't be the target (grayed out)", f"{out.noMarker} {out.noMarkerRun}")


_spec_review()
