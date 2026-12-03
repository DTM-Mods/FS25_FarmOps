# Multiplayer module (docs/specs/multiplayer.md, MP-002 to MP-094): what scripts/data/FOPlayers.lua reads of the fake
# users, players, farms and vehicles (tests/fakegame.lua, tests/fake/players.lua, tests/fake/machines.lua) and what the
# six tabs of scripts/views/FOViewMultiplayer.lua, their cards, tiles and buttons make of it; the task board (FOShared).
# Runs inside tests/test_offline.py with its globals (lua, check, ...). Every change to the fakes is undone at the end.

lua.execute(r"""
SPMP = {}
local mission = g_currentMission
local mi = mission.missionDynamicInfo

local function copy(t)
    if type(t) ~= "table" then return t end
    local out = {}
    for k, v in pairs(t) do out[k] = copy(v) end
    return out
end

function SPMP.save()
    local s = {mp = mi.isMultiplayer, capacity = mi.capacity, serverName = mi.serverName, master = mission.isMasterUser,
               getFarmId = mission.getFarmId, dedicated = mission.connectedToDedicatedServer, serverUser = mission.getServerUserId,
               perm = mission.getHasPlayerPermission, playerUserId = mission.playerUserId, getIsServer = mission.getIsServer,
               users = {}, getFarms = g_farmManager.getFarms, byUser = g_farmManager.getFarmByUserId,
               players1 = farms[1].players, u2p1 = farms[1].userIdToPlayer, ufm2 = farms[2].isUserFarmManager, players2 = farms[2].players, money2 = farms[2].money,
               tasks = copy(FOShared.tasks), node = g_localPlayer.rootNode, activity = FOHistory.activity, time = g_time,
               vehicles = {}, ev = {FOPlayers.events, FOPlayers.known, FOPlayers.seq, FOPlayers.startTime, FOPlayers.lastTrack,
               FOPlayers.mission}, period = mission.environment.currentPeriod, day = mission.environment.currentMonotonicDay,
               byId = copy(g_currentMission.playerSystem.playersByUserId)}
    for i, u in ipairs(mission.userManager.users) do s.users[i] = u end
    for i, v in ipairs(mission.vehicleSystem.vehicles) do s.vehicles[i] = v end
    SPMP.saved = s
end

function SPMP.restore()
    local s = SPMP.saved
    mi.isMultiplayer, mi.capacity, mi.serverName = s.mp, s.capacity, s.serverName
    mission.isMasterUser, mission.getFarmId, mission.connectedToDedicatedServer = s.master, s.getFarmId, s.dedicated
    mission.getServerUserId, mission.getHasPlayerPermission, mission.playerUserId = s.serverUser, s.perm, s.playerUserId
    mission.getIsServer = s.getIsServer
    mission.userManager.users = s.users
    g_farmManager.getFarms, g_farmManager.getFarmByUserId = s.getFarms, s.byUser
    farms[1].players, farms[1].userIdToPlayer, farms[2].players, farms[2].money = s.players1, s.u2p1, s.players2, s.money2
    farms[2].isUserFarmManager = s.ufm2
    FOShared.tasks = s.tasks
    g_localPlayer.rootNode = s.node
    FOHistory.activity = s.activity
    g_time = s.time
    mission.vehicleSystem.vehicles = s.vehicles
    FOPlayers.events, FOPlayers.known, FOPlayers.seq, FOPlayers.startTime, FOPlayers.lastTrack, FOPlayers.mission =
        s.ev[1], s.ev[2], s.ev[3], s.ev[4], s.ev[5], s.ev[6]
    mission.environment.currentPeriod, mission.environment.currentMonotonicDay = s.period, s.day
    g_currentMission.playerSystem.playersByUserId = s.byId
    FOData.invalidate()
end

-- multiplayer with the two fake users; fresh caches
function SPMP.mp(on)
    mi.isMultiplayer = on ~= false
    FOData.invalidate()
    FOPlayers.lastTrack = nil
end
function SPMP.addUser(id, nickname, master)
    table.insert(mission.userManager.users, {id = id, nickname = nickname, master = master})
    FOData.invalidate()
end
function SPMP.removeUser(id)
    local list = mission.userManager.users
    for i = #list, 1, -1 do
        if list[i].id == id then table.remove(list, i) end
    end
    FOData.invalidate()
end

function SPMP.ctx(state)
    local c = {state = state or {}, farmId = FarmOps.getFarmId(), now = FarmOps.now(), toasts = {}, opened = {}, asked = {},
               confirms = {}}
    c.toast = function(text, color) c.toasts[#c.toasts + 1] = tostring(text) .. "|" .. tostring(color) end
    c.open = function(m, t, r) c.opened[#c.opened + 1] = tostring(m) .. "/" .. tostring(t) .. "/" .. tostring(r) end
    c.askText = function(prompt, default, fn)
        c.asked[#c.asked + 1] = prompt
        if SPMP.answer ~= nil then fn(SPMP.answer) end
    end
    c.confirm = function(text, fn)
        c.confirms[#c.confirms + 1] = text
        if SPMP.yes ~= false then fn() end
    end
    c.refresh = function() end
    return c
end
function SPMP.tab(id)
    for _, tab in ipairs(FarmOps.getModule("multiplayer").tabs) do
        if tab.id == id then return tab end
    end
end
function SPMP.build(id, state)
    FOData.invalidate()
    local c = SPMP.ctx(state)
    SPMP.lastCtx = c
    return SPMP.tab(id).build(c), c
end
function SPMP.row(view, key)
    for _, row in ipairs(view.rows or {}) do
        if row.key == key then return row end
    end
end
function SPMP.text(value)
    if type(value) == "table" then return tostring(value.text) end
    if value == nil then return "nil" end
    return tostring(value)
end
function SPMP.cell(value)
    if type(value) == "table" then return tostring(value.text) .. "|" .. tostring(value.color) end
    return tostring(value)
end
function SPMP.kpis(view)
    local out = {}
    for _, k in ipairs(view.kpis or {}) do out[#out + 1] = tostring(k.label) .. "=" .. tostring(k.value) end
    return table.concat(out, ";")
end
function SPMP.lines(detail)
    local out = {}
    for _, l in ipairs(detail.lines or {}) do out[#out + 1] = tostring(l.label) .. "=" .. tostring(l.value) end
    return table.concat(out, ";")
end
function SPMP.actions(detail)
    local out = {}
    for _, a in ipairs(detail.actions or {}) do out[#out + 1] = tostring(a.text) end
    return table.concat(out, ";")
end
function SPMP.screenState(tabId)
    return FOScreen.instance:getTabState(FarmOps.getModule("multiplayer"), SPMP.tab(tabId))
end
function SPMP.shown(tabId)
    FOData.invalidate()
    local st = SPMP.screenState(tabId)
    st.sortKey = nil
    FOScreen.open("multiplayer", tabId)
    local keys = {}
    for _, row in ipairs(FOScreen.instance.rows or {}) do keys[#keys + 1] = tostring(row.key) end
    return table.concat(keys, ",")
end
""")

MT = lua.eval("FarmOps.text")
FARM2 = lua.eval("farms[2].name")  # the fake second farm's name


def _mp_run(name, fn):
    """runs one group of checks; a Lua error fails that group instead of stopping every test"""
    try:
        fn()
    except Exception as e:  # noqa: BLE001
        check(False, f"{name} ran without an error", str(e).splitlines()[0][:300])
    lua.execute("SPMP.restore(); SPMP.save()")


lua.execute("SPMP.save()")

# ---------------------------------------------------------------------------------------------------------------------
# Module (MP-002)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_module():
    out = lua.eval("""(function()
        g_currentMission.getFarmId = function() return 0 end
        local before = #errors
        local r = {}
        for _, tab in ipairs(FarmOps.getModule("multiplayer").tabs) do
            FOData.invalidate()
            FOScreen.open("multiplayer", tab.id)
            local view = FOScreen.instance.view
            r[#r + 1] = tab.id .. "=" .. tostring(view ~= nil and view.empty == FarmOps.text("ui_noFarm"))
                .. "/" .. tostring(view ~= nil and #(view.rows or {}) or -1)
        end
        r[#r + 1] = "errors=" .. (#errors - before)
        return table.concat(r, ";")
    end)()""")
    parts = dict(p.split("=") for p in out.split(";"))
    ok = all(parts[t].startswith("false/") for t in ("players", "farms", "activity", "roles", "admin"))
    check(ok and parts["tasks"].startswith("true/") and parts["errors"] == "0" and parts["players"] != "false/0",
          "MP-002 every tab but the Task board works for a player without a farm", out)


_mp_run("MP module", _mp_module)

# ---------------------------------------------------------------------------------------------------------------------
# Players (MP-010 to MP-014)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_players():
    out = lua.eval("""(function()
        SPMP.mp(true)
        SPMP.addUser(4, "Aaron")
        SPMP.addUser(3, "dedicated")
        g_currentMission.connectedToDedicatedServer = true
        g_currentMission.getServerUserId = function() return 3 end
        farms[2].isUserFarmManager = function(_, id) return id == 2 end
        local view, c = SPMP.build("players", {})
        local r = {}
        r.order = SPMP.shown("players")
        local one, two, aaron = SPMP.row(view, "u1"), SPMP.row(view, "u2"), SPMP.row(view, "u4")
        r.you = SPMP.cell(one.cells.name)
        r.two = table.concat({SPMP.text(two.cells.name), SPMP.cell(two.cells.farm), SPMP.text(two.cells.role),
            SPMP.text(two.cells.vehicle), SPMP.text(two.cells.distance)}, "|")
        r.oneRole = SPMP.text(one.cells.role) .. "|" .. SPMP.text(one.cells.vehicle) .. "|" .. SPMP.text(one.cells.distance)
        r.aaronRole = SPMP.text(aaron.cells.role)
        r.server = SPMP.row(view, "u3") ~= nil
        r.dist = FarmOps.formatDistance(FarmOps.distance(-300, -100, 450, -300))
        local col = FOPlayers.getFarmColor(farms[2])
        r.twoColor = type(two.cells.farm.color) == "table" and math.abs(two.cells.farm.color[1] - col[1]) < 1e-9
        r.kpis = SPMP.kpis(view)
        -- the cards
        local d1 = view.detail(one, c)
        r.d1 = SPMP.lines(d1) .. " // " .. SPMP.actions(d1)
        local d2 = view.detail(two, c)
        r.d2 = SPMP.lines(d2) .. " // " .. SPMP.actions(d2)
        -- a task for Aaron (own farm): Show tasks
        FOShared.tasks[1] = {{id = 901, text = "Bale the straw", assignee = "Aaron", done = false, created = 50},
                             {id = 902, text = "Old job", assignee = "Aaron", done = true, created = 40}}
        local da = view.detail(aaron, c)
        r.da = SPMP.lines(da) .. " // " .. SPMP.actions(da)
        da.actions[1].run(aaron, c)
        da.actions[2].run(aaron, c)
        d2.actions[1].run(two, c)
        r.opened = table.concat(c.opened, ";")
        -- a player without a farm
        local byUser = g_farmManager.getFarmByUserId
        g_farmManager.getFarmByUserId = function(self, id) if id == 4 then return nil end return byUser(self, id) end
        g_currentMission.playerSystem.playersByUserId[4] = nil
        view, c = SPMP.build("players", {})
        aaron = SPMP.row(view, "u4")
        r.spect = SPMP.cell(aaron.cells.farm)
        r.spectActions = SPMP.actions(view.detail(aaron, c))
        g_farmManager.getFarmByUserId = byUser
        return r
    end)()""")
    check(out.order == "u1,u4,u2" and not out.server,
          "MP-010 everybody online, you first, then by name; the dedicated server's own user is not listed", out.order)
    check(out.you == MT("mp_you", "Player One") + "|accent", "MP-010 you are marked", out.you)
    two = out.two.split("|")
    check(two[1] == FARM2 and out.twoColor and two[3] == MT("mp_farmManager") and two[4] == "Fendt 942 Vario"
          and two[5] == out.dist, "MP-011 a player's farm in its color, role, vehicle and distance", out.two)
    check(out.oneRole == f"{MT('mp_admin')}|{MT('mp_onFoot')}|-" and out.aaronRole == "nil",
          "MP-011 Admin or Farm manager, 'on foot', no distance to yourself", f"{out.oneRole} / {out.aaronRole}")
    check(out.spect == MT("mp_spectator") + "|faint" and out.spectActions == "",
          "MP-011 a player without a farm is a Spectator", f"{out.spect} {out.spectActions}")
    kp = out.kpis.split(";")
    check(kp == [f"{MT('mp_kpiOnline')}=3", f"{MT('mp_kpiOnFarm')}=2", f"{MT('mp_kpiAdmins')}=1", f"{MT('mp_kpiDriving')}=1",
                 f"{MT('mp_kpiFarmsPlayed')}=2"],
          "MP-013 tiles: players online, on your farm, admins, driving, farms being played", out.kpis)
    check(out.d2 == ";".join([f"{MT('mp_colFarm')}={FARM2}", f"{MT('mp_colRole')}={MT('mp_farmManager')}",
                              f"{MT('mp_colVehicle')}=Fendt 942 Vario", f"{MT('mp_colDistance')}={out.dist}"])
          + " // " + MT("mp_showFarm"), "MP-014 a player's card: farm, role, vehicle and distance; Show farm", out.d2)
    check(out.da.endswith(f"{MT('mp_openTasks')}=1 // {MT('mp_showFarm')};{MT('mp_showTasks')}")
          and MT("mp_openTasks") not in out.d2 and out.opened == "multiplayer/farms/f1;multiplayer/tasks/t901;multiplayer/farms/f2",
          "MP-014 a player of your farm shows their open tasks, with Show tasks", f"{out.da} / {out.opened}")

    # MP-012 / MP-011 single player
    out = lua.eval("""(function()
        SPMP.mp(false)
        local view, c = SPMP.build("players", {})
        local one = SPMP.row(view, "u1")
        local d = view.detail(one, c)
        return {rows = #view.rows, online = FOPlayers.countOnline(), role = SPMP.text(one.cells.role), kpis = SPMP.kpis(view),
                lines = SPMP.lines(d)}
    end)()""")
    check(out.rows == 1 and out.online == 1, "MP-012 in single player the list shows only you and 1 online", f"{out.rows} {out.online}")
    check(out.role == "nil" and MT("mp_colRole") not in out.lines and f"{MT('mp_kpiAdmins')}=-" in out.kpis,
          "MP-011, MP-013 the role and the admins tile only in multiplayer", f"{out.role} / {out.kpis}")


_mp_run("MP players", _mp_players)

# ---------------------------------------------------------------------------------------------------------------------
# Farms (MP-020 to MP-023)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_farms():
    out = lua.eval("""(function()
        SPMP.mp(true)
        -- the spectator farm the game also lists
        local getFarms = g_farmManager.getFarms
        local spectator = {farmId = 0, name = "Spectators", money = 0}
        g_farmManager.getFarms = function(self) local l = getFarms(self) table.insert(l, 1, spectator) return l end
        farms[2].money = -1234
        local view, c = SPMP.build("farms", {})
        local r = {rows = #view.rows, order = SPMP.shown("farms")}
        local cols = {}
        for _, col in ipairs(view.columns) do cols[#cols + 1] = col.key end
        r.cols = table.concat(cols, ",")
        local f1, f2 = SPMP.row(view, "f1"), SPMP.row(view, "f2")
        local info1, info2 = FOPlayers.getFarm("f1"), FOPlayers.getFarm("f2")
        r.f2 = table.concat({SPMP.text(f2.cells.name), SPMP.text(f2.cells.players), f2.cells.fields, f2.cells.area,
            f2.cells.machines, SPMP.cell(f2.cells.balance)}, "|")
        r.f1bal = SPMP.cell(f1.cells.balance)
        local n1, a1 = 0, 0
        for _, f in ipairs(FOFields.getAll()) do if f.ownerFarmId == 1 then n1 = n1 + 1 a1 = a1 + f.areaHa end end
        r.f1fields = f1.cells.fields == tostring(n1) and f1.cells.area == FarmOps.formatArea(a1, 1)
        r.color = type(f2.iconColor) == "table"
        -- machines: the farm's vehicles and implements, without pallets, big bags and shop previews; worth what they sell for
        local before = info2.machineCount .. "/" .. info2.machineValue
        local function add(v)
            v.getOwnerFarmId = function() return 2 end
            table.insert(g_currentMission.vehicleSystem.vehicles, v)
        end
        add({getSellPrice = function() return 1000 end})
        add({isPallet = true, getSellPrice = function() return 50 end})
        add({spec_bigBag = {}, getSellPrice = function() return 50 end})
        add({propertyState = VehiclePropertyState.SHOP_CONFIG, getSellPrice = function() return 50 end})
        FOData.invalidate()
        local after = FOPlayers.getFarm("f2")
        r.machines = before .. " -> " .. after.machineCount .. "/" .. after.machineValue
        r.machinesOk = after.machineCount == info2.machineCount + 1 and math.abs(after.machineValue - info2.machineValue - 1000) < 1e-6
        local sell = 0
        for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
            if v.getOwnerFarmId ~= nil and v:getOwnerFarmId() == 1 and v.spec_pallet == nil and v.isPallet ~= true
                and v.spec_bigBag == nil and v.propertyState ~= VehiclePropertyState.SHOP_CONFIG and v.getSellPrice ~= nil then
                sell = sell + v:getSellPrice()
            end
        end
        r.value1 = math.abs(info1.machineValue - sell) < 1e-6 and info1.machineCount > 0
        -- tiles
        view, c = SPMP.build("farms", {})
        r.kpis = SPMP.kpis(view)
        local total = info1.fieldAreaHa + info2.fieldAreaHa
        r.kpisWant = table.concat({FarmOps.text("mp_kpiFarms") .. "=2", FarmOps.text("mp_kpiOnline") .. "=2",
            FarmOps.text("mp_kpiOwnedLand") .. "=" .. FarmOps.formatArea(total, 1),
            FarmOps.text("mp_kpiShare") .. "=" .. FarmOps.formatPercent(info1.fieldAreaHa / total),
            FarmOps.text("mp_kpiBalance") .. "=" .. FarmOps.formatMoney(FarmOps.getBalance(1))}, ";")
        -- cards
        local d1 = view.detail(SPMP.row(view, "f1"), c)
        r.d1labels = {}
        for _, l in ipairs(d1.lines) do r.d1labels[#r.d1labels + 1] = l.label end
        r.d1labels = table.concat(r.d1labels, ";")
        r.d1share = d1.lines[4].value == FarmOps.formatPercent(info1.fieldAreaHa / total)
        r.d1actions = SPMP.actions(d1)
        local d2 = view.detail(SPMP.row(view, "f2"), c)
        r.d2actions = SPMP.actions(d2)
        for _, a in ipairs(d1.actions) do a.run(nil, c) end
        for _, a in ipairs(d2.actions) do a.run(nil, c) end
        r.opened = table.concat(c.opened, ";")
        -- nobody online on farm 2
        SPMP.removeUser(2)
        view, c = SPMP.build("farms", {})
        r.d2empty = SPMP.actions(view.detail(SPMP.row(view, "f2"), c))
        g_farmManager.getFarms = getFarms
        return r
    end)()""")
    check(out.rows == 2 and out.order == "f1,f2", "MP-020 every farm except the spectator farm, your farm first",
          f"{out.rows} {out.order}")
    f2 = out.f2.split("|")
    check(out.cols == "name,own,players,fields,area,machines,balance" and f2[0] == FARM2 and f2[1] == "Player Two"
          and out.f1fields and out.color, "MP-020 each farm with its color, players online, fields, area, machines and balance",
          f"{out.cols} / {out.f2}")
    check(f2[-1] == "bad" and out.f1bal.endswith("|text"), "MP-020 a negative balance is red", f"{out.f2} / {out.f1bal}")
    check(out.machinesOk and out.value1, "MP-021 machines leave out pallets, big bags and shop previews; their value is the sell price",
          out.machines)
    check(out.kpis == out.kpisWant, "MP-022 tiles: farms, players online, land all farms own, your share, your balance",
          f"{out.kpis} vs {out.kpisWant}")
    want_labels = ";".join(MT(k) for k in ("mp_colPlayers", "mp_colFields", "mp_colArea", "mp_landShare", "mp_colMachines",
                                           "mp_machineValue", "mp_colBalance", "mp_loan"))
    check(out.d1labels == want_labels and out.d1share,
          "MP-023 a farm's card: players online, fields, area, share, machines, machine value, balance and loan", out.d1labels)
    check(out.d1actions == f"{MT('mp_showPlayers')};{MT('mp_ownFields')}" and out.d2actions == f"{MT('mp_showPlayers')};{MT('mp_farmlands')}"
          and out.opened == "multiplayer/players/u1;fields/list/nil;multiplayer/players/u2;fields/farmlands/nil"
          and out.d2empty == MT("mp_farmlands"),
          "MP-023 Show players, and Fields > Field list for your farm or Fields > Farmlands for others",
          f"{out.d1actions} / {out.d2actions} / {out.opened} / {out.d2empty}")


_mp_run("MP farms", _mp_farms)

# ---------------------------------------------------------------------------------------------------------------------
# Task board (MP-030 to MP-040)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_tasks():
    # MP-030 / 031 / 032 / 033: the board belongs to the farm; adding tasks
    out = lua.eval("""(function()
        FOShared.tasks = {[1] = {}, [2] = {{id = 801, text = "Their task", done = false}}}
        local view, c = SPMP.build("tasks", {})
        local r = {rows = #view.rows, noNew = SPMP.row(view, "new") == nil}
        local summary = view.summary
        r.summaryActions = SPMP.actions(summary)
        -- Add with an empty text, then a real one
        SPMP.answer = "   "
        summary.actions[1].run(nil, c)
        r.empty = table.concat(c.toasts, ";")
        c.toasts = {}
        SPMP.answer = "  Fix the fence  "
        summary.actions[1].run(nil, c)
        r.asked = table.concat(c.asked, ";")
        r.added = table.concat(c.toasts, ";")
        local t = FOShared.getTasks(1)[1]
        r.task = t ~= nil and (t.text .. "|" .. tostring(t.done) .. "|" .. tostring(t.author) .. "|" .. tostring(t.created)
            .. "|" .. tostring(t.fieldId)) or "-"
        -- Add for the field the player stands on (field 2)
        c.asked = {}
        SPMP.answer = "Lime it"
        summary.actions[2].run(nil, c)
        local t2 = FOShared.getTasks(1)[2]
        r.here = t2 ~= nil and tostring(t2.fieldId) or "-"
        r.hereAsk = table.concat(c.asked, ";")
        r.farm2 = #FOShared.getTasks(2) .. "|" .. FOShared.getTasks(2)[1].text
        -- not on an own field: no second button
        g_localPlayer.rootNode = {x = 450, z = -300}
        view = SPMP.build("tasks", {})
        r.awayActions = SPMP.actions(view.summary)
        g_localPlayer.rootNode = SPMP.saved.node
        -- a full board
        FOShared.tasks[1] = {}
        for i = 1, 60 do FOShared.tasks[1][i] = {id = 1000 + i, text = "t" .. i, done = false} end
        view, c = SPMP.build("tasks", {})
        c.asked = {}
        view.summary.actions[1].run(nil, c)
        r.full = table.concat(c.toasts, ";") .. "|" .. #c.asked .. "|" .. #FOShared.getTasks(1)
        SPMP.answer = nil
        return r
    end)()""")
    name2 = lua.eval("FOFields.displayName(FOFields.byId(2))")
    check(out.rows == 0 and out.noNew, "MP-036 without tasks there is no Add row", str(out.rows))
    check(out.summaryActions == f"{MT('mp_taskAdd')};{MT('mp_taskAddHere', name2)}" and out.awayActions == MT("mp_taskAdd"),
          "MP-032 on an own field the board also offers Add for that field", f"{out.summaryActions} / {out.awayActions}")
    check(out.empty == MT("mp_taskEmpty") + "|warn" and out.asked == MT("mp_taskAsk") + ";" + MT("mp_taskAsk"),
          "MP-031 Add task asks for a text; an empty text is refused", f"{out.empty} {out.asked}")
    check(out.full == MT("mp_taskBoardFull", 60) + "|warn|0|60", "MP-031 a full board (60 tasks) says so", out.full)
    check(out.task == "Fix the fence|false|Player One|52|nil" and out.added == MT("mp_taskAdded") + "|good",
          "MP-033 a new task is open and records who wrote it and the day", out.task)
    check(out.here == "2" and out.hereAsk == MT("mp_taskAskField", name2), "MP-032 the task then names the field",
          f"{out.here} {out.hereAsk}")
    check(out.farm2 == "1|Their task", "MP-030 every farm has its own board", out.farm2)

    # MP-030 / 039: a client's change goes to the server and says so; the board is saved with the savegame
    out = lua.eval("""(function()
        FOShared.tasks = {[1] = {{id = 701, text = "Saved task", done = false, author = "Player One", created = 50}}}
        FOShared.save()
        FOShared.tasks = {}
        FOShared.load()
        local saved = #FOShared.getTasks(1) == 1 and FOShared.getTasks(1)[1].text == "Saved task"
        SPMP.mp(true)
        g_currentMission.getIsServer = function() return false end
        sentToServer = {}
        local view, c = SPMP.build("tasks", {})
        local row = SPMP.row(view, "t701")
        view.detail(row, c).actions[1].run(row, c)
        local r = {saved = saved, sent = #sentToServer, kind = sentToServer[1] ~= nil and sentToServer[1].record.kind or "-",
                   toast = table.concat(c.toasts, ";"), stillOpen = FOShared.getTasks(1)[1].done == false}
        g_currentMission.getIsServer = SPMP.saved.getIsServer
        SPMP.mp(false)
        -- refused (a change for no farm): the change goes nowhere and the player is told
        local d = view.detail(row, SPMP.ctx({}))
        c = SPMP.ctx({})
        c.farmId = 0
        d.actions[2].run(row, c)
        r.refused = table.concat(c.toasts, ";")
        -- in single player nothing is said
        local c2 = SPMP.ctx({})
        view.detail(row, c2).actions[1].run(row, c2)
        r.single = table.concat(c2.toasts, ";") .. "|" .. tostring(FOShared.getTasks(1)[1].done)
        return r
    end)()""")
    check(out.saved, "MP-030 the task board is kept with the savegame")
    check(out.sent == 1 and out.kind == "task" and out.stillOpen, "MP-030 on a client a change goes to the server",
          f"{out.sent} {out.kind} {out.stillOpen}")
    check(out.toast == MT("ui_sent") + "|good" and out.refused == MT("ui_notAllowed") + "|bad" and out.single == "|true",
          "MP-039 on a client a change says it was sent; a refused change says it is not allowed",
          f"{out.toast} / {out.refused} / {out.single}")

    # MP-034 / 035 / 036 / 040: rows, filter, Add row, tiles
    out = lua.eval("""(function()
        FOShared.tasks = {[1] = {
            {id = 1, text = "oldest open", done = false, author = "Player Two", created = 40, fieldId = 3},
            {id = 2, text = "done one", done = true, assignee = "Player One", created = 41},
            {id = 3, text = "mine", done = false, assignee = "Player One", created = 42},
            {id = 4, text = "hans", done = false, assignee = "Hans", created = 43},
            {id = 5, text = "newest open", done = false, created = 44},
            {id = 6, text = "newest done", done = true, created = 45},
        }}
        local view, c = SPMP.build("tasks", {})
        local r = {}
        local cols = {}
        for _, col in ipairs(view.columns) do cols[#cols + 1] = col.key end
        r.cols = table.concat(cols, ",")
        local t1 = SPMP.row(view, "t1")
        r.t1 = table.concat({SPMP.text(t1.cells.text), SPMP.text(t1.cells.field), SPMP.text(t1.cells.assignee), t1.cells.author,
            SPMP.text(t1.cells.state)}, "|")
        r.mine = SPMP.text(SPMP.row(view, "t3").cells.assignee) .. "|" .. SPMP.text(SPMP.row(view, "t4").cells.assignee)
        r.first = view.rows[1].key
        r.kpis = SPMP.kpis(view)
        r.doneSub = view.kpis[4].sub
        -- the filter: open, done, all
        local st = {}
        local seen = {}
        for i = 1, 4 do
            local v, cc = SPMP.build("tasks", st)
            local keys = {}
            for _, row in ipairs(v.rows) do keys[#keys + 1] = row.key end
            seen[#seen + 1] = v.tabAction.text .. "=" .. table.concat(keys, ",")
            v.tabAction.run(cc)
        end
        r.filters = table.concat(seen, ";")
        -- the window's order with every task
        local ss = SPMP.screenState("tasks")
        ss.filter = 3
        r.order = SPMP.shown("tasks")
        ss.filter = 1
        -- the Add row's card
        local nd = view.detail(SPMP.row(view, "new"), c)
        r.newCard = nd.title .. "|" .. SPMP.actions(nd)
        r.newText = SPMP.text(SPMP.row(view, "new").cells.text)
        return r
    end)()""")
    name3 = lua.eval("FOFields.displayName(FOFields.byId(3))")
    check(out.cols == "text,field,assignee,author,state"
          and out.t1 == f"oldest open|{name3}|{MT('mp_nobody')}|Player Two|{MT('mp_taskStateOpen')}"
          and out.mine == f"{MT('mp_me')}|Hans", "MP-034 each task shows text, field, assignee (Nobody, Me or a name), author and state",
          f"{out.cols} / {out.t1} / {out.mine}")
    check(out.order == "new,t5,t4,t3,t1,t6,t2", "MP-034 open tasks first, newest first within each state", out.order)
    F = lambda k: MT("ui_filter", MT("mp_taskFilter_" + k))
    check(out.filters == f"{F('open')}=new,t5,t4,t3,t1;{F('done')}=new,t6,t2;{F('all')}=new,t6,t5,t4,t3,t2,t1;{F('open')}=new,t5,t4,t3,t1",
          "MP-035 Extra 2 cycles the filter open, done, all, starting with open", out.filters)
    check(out.first == "new" and out.newText == MT("mp_taskNewRow")
          and out.newCard == f"{MT('mp_taskBoard')}|{MT('mp_taskAdd')};{MT('mp_taskAddHere', name2)}", "MP-036 the first row is Add a task; its card is the board",
          f"{out.first} {out.newCard}")
    check(out.kpis == ";".join([f"{MT('mp_kpiOpen')}=4", f"{MT('mp_kpiMine')}=1", f"{MT('mp_kpiUnassigned')}=2",
                                f"{MT('mp_kpiDone')}=2"]) and out.doneSub == MT("mp_kpiOf", 6),
          "MP-040 tiles: open tasks, mine, unassigned open tasks and done tasks of all", f"{out.kpis} {out.doneSub}")

    # MP-037 / 038: the card
    out = lua.eval("""(function()
        local env = g_currentMission.environment
        env.currentMonotonicDay = 52
        FOShared.tasks = {[1] = {
            {id = 1, text = "today", done = false, author = "Player Two", created = 52, due = 55, fieldId = 3},
            {id = 2, text = "yesterday", done = false, assignee = "Player One", created = 51, due = 50},
            {id = 3, text = "older", done = true, created = 47},
        }}
        local view, c = SPMP.build("tasks", {filter = 3})
        local r = {}
        local d1 = view.detail(SPMP.row(view, "t1"), c)
        r.d1 = SPMP.lines(d1)
        r.a1 = SPMP.actions(d1)
        local d2 = view.detail(SPMP.row(view, "t2"), c)
        r.d2 = SPMP.lines(d2)
        r.a2 = SPMP.actions(d2)
        local d3 = view.detail(SPMP.row(view, "t3"), c)
        r.d3 = SPMP.lines(d3)
        r.a3 = SPMP.actions(d3)
        -- Done, Assign to me, Delete (asks first)
        d1.actions[1].run(nil, c)
        d1.actions[2].run(nil, c)
        local t1 = FOShared.getTasks(1)[1]
        r.t1 = tostring(t1.done) .. "|" .. tostring(t1.assignee)
        d2.actions[2].run(nil, c)
        r.t2 = tostring(FOShared.getTasks(1)[2].assignee)
        d3.actions[1].run(nil, c)
        r.t3 = tostring(FOShared.getTasks(1)[3].done)
        SPMP.yes = false
        d3.actions[3].run(nil, c)
        r.afterNo = #FOShared.getTasks(1)
        SPMP.yes = nil
        d3.actions[3].run(nil, c)
        r.afterYes = #FOShared.getTasks(1)
        r.confirms = table.concat(c.confirms, ";")
        return r
    end)()""")
    L = lambda k, v: f"{MT(k)}={v}"
    want1 = ";".join([L("mp_colState", MT("mp_taskStateOpen")), L("mp_colField", name3), L("mp_colAssignee", MT("mp_nobody")),
                      L("mp_colAuthor", "Player Two"), L("mp_created", MT("mp_today")), L("mp_due", MT("mp_dueIn", 3))])
    check(out.d1 == want1 and L("mp_created", MT("mp_yesterday")) in out.d2 and L("mp_due", MT("mp_overdue", 2)) in out.d2
          and L("mp_created", MT("mp_daysAgo", 5)) in out.d3,
          "MP-037 the card: state, field, assignee, author, when it was made and when it is due", f"{out.d1} / {out.d2} / {out.d3}")
    check(out.a1 == ";".join([MT("mp_taskDone"), MT("mp_taskAssignMe"), MT("mp_taskDelete")])
          and out.a2 == ";".join([MT("mp_taskDone"), MT("mp_taskUnassign"), MT("mp_taskDelete")])
          and out.a3.startswith(MT("mp_taskUndo") + ";"),
          "MP-038 Done (Undo when done), Assign to me (Unassign when yours), Delete", f"{out.a1} / {out.a2} / {out.a3}")
    check(out.t1 == "true|Player One" and out.t2 == "nil" and out.t3 == "false" and out.afterNo == 3 and out.afterYes == 2
          and out.confirms.count(";") == 1, "MP-038 the buttons change the task; Delete asks first",
          f"{out.t1} {out.t2} {out.t3} {out.afterNo} {out.afterYes}")


_mp_run("MP tasks", _mp_tasks)

# ---------------------------------------------------------------------------------------------------------------------
# Activity (MP-050 to MP-055)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_activity():
    out = lua.eval("""(function()
        SPMP.mp(true)
        FOPlayers.reset()
        FOHistory.activity = {}
        local t0 = g_time
        local function look(dt)
            g_time = t0 + dt
            FOData.invalidate()
            FOPlayers.track()
        end
        look(0)                                   -- Player One (you) and Player Two
        SPMP.addUser(4, "Aaron")
        look(5000)                                -- inside the first 20 s: already online
        SPMP.addUser(5, "Berta")
        look(25000)                               -- joined
        SPMP.removeUser(2)
        look(27000)                               -- left
        local byUser = g_farmManager.getFarmByUserId
        g_farmManager.getFarmByUserId = function(self, id) if id == 4 then return farms[2] end return byUser(self, id) end
        look(29000)                               -- changed farm
        g_farmManager.getFarmByUserId = byUser
        look(29500)                               -- within a second: no new look
        FOHistory.addActivity("Sold wheat", "coins", {module = "market", tab = "prices", rowKey = "12"})
        FOHistory.addActivity("Plain note", "info")
        local kinds = {}
        for _, e in ipairs(FOPlayers.events) do kinds[#kinds + 1] = e.kind .. ":" .. e.name end
        local r = {kinds = table.concat(kinds, ",")}
        local view, c = SPMP.build("activity", {})
        r.rows = #view.rows
        r.sort = view.sort.key .. "," .. tostring(view.sort.desc)
        local ss = SPMP.screenState("activity")
        ss.filter = 1
        r.order = SPMP.shown("activity")
        -- newest first: the window's rows by their time, the session events by sequence, the log by its order
        local byKey, ok, last = {}, true, 1e18
        for _, row in ipairs(view.rows) do byKey[row.key] = row end
        local seqs = {}
        for key in string.gmatch(r.order, "[^,]+") do
            local w = byKey[key].sort.when
            if w > last then ok = false end
            last = w
            if string.sub(key, 1, 1) == "s" then seqs[#seqs + 1] = string.sub(key, 2) end
        end
        r.newest = ok and table.concat(seqs, ",") == "6,5,4,3,2,1" and string.find(r.order, "h2", 1, true) < string.find(r.order, "h1", 1, true)
        r.kpis = SPMP.kpis(view)
        r.since = view.kpis[5].value == FOHistory.formatStamp(FOPlayers.events[#FOPlayers.events])
        -- filters
        local st = {}
        local seen = {}
        for i = 1, 4 do
            local v, cc = SPMP.build("activity", st)
            local s, h = 0, 0
            for _, row in ipairs(v.rows) do if string.sub(row.key, 1, 1) == "s" then s = s + 1 else h = h + 1 end end
            seen[#seen + 1] = v.tabAction.text .. "=" .. s .. "/" .. h
            v.tabAction.run(cc)
        end
        r.filters = table.concat(seen, ";")
        -- cards
        local function card(kind)
            for _, e in ipairs(FOPlayers.events) do
                if e.kind == kind then
                    local row = SPMP.row(view, "s" .. e.seq)
                    return view.detail(row, c), row
                end
            end
        end
        local dj, rj = card("joined")
        r.joined = dj ~= nil and (SPMP.lines(dj) .. " // " .. SPMP.actions(dj)) or "-"
        if dj ~= nil and dj.actions[1] ~= nil then dj.actions[1].run(rj, c) end
        local dl = card("left")
        r.left = dl ~= nil and (SPMP.lines(dl) .. " // " .. SPMP.actions(dl)) or "-"
        local dh = view.detail(SPMP.row(view, "h1"), c)          -- "Sold wheat" (the older entry)
        r.log = SPMP.actions(dh)
        dh.actions[1].run(nil, c)
        r.plain = SPMP.actions(view.detail(SPMP.row(view, "h2"), c))
        r.opened = table.concat(c.opened, ";")
        -- 100 events at most
        for i = 1, 70 do
            SPMP.addUser(100 + i, "Guest " .. i)
            look(40000 + i * 2000)
            SPMP.removeUser(100 + i)
            look(41000 + i * 2000)
        end
        r.max = #FOPlayers.events
        -- a new savegame starts a new list
        FOPlayers.mission = {}
        look(400000)
        r.fresh = #FOPlayers.events .. ":" .. FOPlayers.events[#FOPlayers.events].kind
        return r
    end)()""")
    check(out.kinds == "farm:Aaron,left:Player Two,joined:Berta,online:Aaron,online:Player Two,start:Player One",
          "MP-051 players seen in the first 20 seconds count as online; then joined, left and changed farm", out.kinds)
    check(out.max == 100, "MP-052 at most 100 session events are kept", str(out.max))
    check(out.fresh == "3:start", "MP-052 a new savegame starts a new list", out.fresh)
    check(out.rows == 8 and out.sort == "when,true",
          "MP-050 the session events and the farm's activity log, newest first", f"{out.rows} {out.sort}")
    check(out.newest, "MP-050 the window shows the newest first", out.order)
    F = lambda k: MT("ui_filter", MT("mp_actFilter_" + k))
    check(out.filters == f"{F('all')}=6/2;{F('players')}=6/0;{F('farm')}=0/2;{F('all')}=6/2",
          "MP-053 Extra 2 cycles the filter: all, players, farm log", out.filters)
    check(out.kpis == ";".join([f"{MT('mp_kpiOnline')}=3", f"{MT('mp_kpiJoined')}=1", f"{MT('mp_kpiLeft')}=1",
                                f"{MT('mp_kpiFarmLog')}=2", f"{MT('mp_kpiSince')}=" + out.kpis.split(f"{MT('mp_kpiSince')}=")[-1]])
          and out.since, "MP-054 tiles: players online, joined, left, farm log entries and when the list starts", out.kpis)
    check(out.joined == f"{MT('mp_colName')}=Berta;{MT('mp_colFarm')}=Green Acres // {MT('mp_showPlayer')}"
          and out.left == f"{MT('mp_colName')}=Player Two;{MT('mp_colFarm')}={FARM2} // ",
          "MP-055 a session event's card: name and farm, Show player while the player is online", f"{out.joined} / {out.left}")
    check(out.log == MT("ui_open") and out.plain == "" and out.opened == "multiplayer/players/u5;market/prices/12",
          "MP-055 a farm log entry's card opens the module it points at", f"{out.log} / {out.plain} / {out.opened}")


_mp_run("MP activity", _mp_activity)

# ---------------------------------------------------------------------------------------------------------------------
# Roles (MP-070 to MP-076)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_roles():
    out = lua.eval("""(function()
        SPMP.mp(true)
        SPMP.addUser(4, "Aaron")
        local byUser = g_farmManager.getFarmByUserId
        g_farmManager.getFarmByUserId = function(self, id) if id == 4 then return nil end return byUser(self, id) end
        g_currentMission.playerSystem.playersByUserId[4] = nil
        local view, c = SPMP.build("roles", {})
        local r = {}
        local keys = {}
        for _, row in ipairs(view.rows) do keys[#keys + 1] = row.key end
        r.ownRows = table.concat(keys, ",")
        local st = {}
        local v1, c1 = SPMP.build("roles", st)
        r.filter1 = v1.tabAction.text
        v1.tabAction.run(c1)
        local all, ca = SPMP.build("roles", st)
        keys = {}
        for _, row in ipairs(all.rows) do keys[#keys + 1] = row.key end
        r.allRows = table.concat(keys, ",")
        r.filter2 = all.tabAction.text
        local roles = FOPlayers.getRoles()
        local function cells(key)
            local row = SPMP.row(all, key)
            return table.concat({SPMP.text(row.cells.name), SPMP.text(row.cells.farm), SPMP.text(row.cells.role),
                SPMP.text(row.cells.permissions), SPMP.text(row.cells.online), tostring(row.dim == true)}, "|")
        end
        r.one, r.old, r.two, r.aaron = cells("r1_1"), cells("r1_2"), cells("r2_1"), cells("o4")
        -- the cards
        local function card(key) return all.detail(SPMP.row(all, key), ca) end
        local dOld, dTwo, dOne, dA = card("r1_2"), card("r2_1"), card("r1_1"), card("o4")
        r.dOld = SPMP.lines(dOld) .. " // " .. tostring(dOld.notes) .. " // " .. SPMP.actions(dOld)
        r.dTwoNotes = dTwo.notes
        r.dOne = #dOne.lines .. " // " .. tostring(dOne.notes) .. " // " .. dOne.lines[#dOne.lines].label
        r.dA = SPMP.lines(dA) .. " // " .. tostring(dA.notes)
        -- nothing can be changed: every button only opens a tab
        local version = FOShared.version
        sentToServer = {}
        local n = 0
        for _, row in ipairs(all.rows) do
            local d = all.detail(row, ca)
            for _, a in ipairs(d.actions or {}) do a.run(row, ca) n = n + 1 end
        end
        local onlyOpens = true
        for _, o in ipairs(ca.opened) do if string.find(o, "multiplayer/", 1, true) ~= 1 then onlyOpens = false end end
        r.readOnly = n > 0 and #ca.opened == n and onlyOpens and FOShared.version == version and #sentToServer == 0
        r.kpis = SPMP.kpis(view)
        g_farmManager.getFarmByUserId = byUser
        return r
    end)()""")
    check(out.allRows == "r1_1,r1_2,r2_1,o4",
          "MP-070 every member of every farm, also offline ones, and every player online on no farm's list", out.allRows)
    perm = lambda yes, total, names: MT("mp_permCount", yes, total) + ("  ·  " + ", ".join(MT("mp_permShort_" + n) for n in names) if names else "")
    one = out.one.split("|")
    check(one[1] == "Green Acres" and one[2] == MT("mp_role_manager") and one[4] == MT("mp_online") and one[5] == "false",
          "MP-071 a member's farm, role and online", out.one)
    old = out.old.split("|")
    want_old = perm(4, 16, ["manageContracts", "hireAssistant", "tradeAnimals"])
    want_old = want_old if len(want_old) <= 44 else want_old[:41] + "..."
    check(old[0] == "Old Friend" and old[2] == MT("mp_role_worker") and old[3] == want_old and old[4] == "2026/10/02 20:15"
          and old[5] == "true", "MP-071 an offline worker with how many permissions, the main ones named, last seen, dimmed", out.old)
    aaron = out.aaron.split("|")
    check(aaron[1] == MT("mp_spectator") and aaron[2] == MT("mp_role_spectator") and aaron[3] == MT("mp_permUnknown"),
          "MP-071 a player on no farm is a Spectator", out.aaron)
    check(out.readOnly, "MP-072 Roles only shows: its buttons only open other tabs")
    check(out.ownRows == "r1_1,r1_2" and out.filter1 == MT("ui_filter", MT("mp_roleFilter_farm"))
          and out.filter2 == MT("ui_filter", MT("mp_roleFilter_all")), "MP-073 Extra 2 switches between your farm and all farms",
          f"{out.ownRows} {out.filter1} {out.filter2}")
    check(out.dTwoNotes == MT("mp_permDenied", MT("mp_perm_transferMoney")) and "// " + MT("mp_permDenied", "@").split("@")[0] in out.dOld
          and out.dOne.split(" // ")[1] == MT("mp_permAll") and out.dA.endswith(MT("mp_permUnknownNote")),
          "MP-075 the card names the denied permissions, or says they may do everything, or that they are unknown",
          f"{out.dTwoNotes} / {out.dOne} / {out.dA}")
    check(out.dOne.split(" // ")[0] == "13" and out.dOne.split(" // ")[2] == MT("mp_permMore", 16 - 9 + 1)  # 13 lines: role, farm, online, admin and 9 permissions
          and f"{MT('mp_perm_buyVehicle')}={MT('mp_permNo')}" in out.dOld and f"{MT('mp_perm_manageContracts')}={MT('mp_permYes')}" in out.dOld,
          "MP-075 each permission as yes or no, as many as fit, then 'N more'", f"{out.dOne} / {out.dOld}")
    check(out.kpis == ";".join([f"{MT('mp_kpiMembers')}=2", f"{MT('mp_kpiManagers')}=1", f"{MT('mp_kpiMembersOnline')}=1",
                                f"{MT('mp_kpiYourRole')}={MT('mp_role_manager')}", f"{MT('mp_kpiYourPermissions')}={MT('mp_permCount', 16, 16)}"]),
          "MP-076 tiles: your farm's members, managers, members online, your role and your permissions", out.kpis)

    # MP-073 spectator; MP-074 own permissions from the game
    out = lua.eval("""(function()
        SPMP.mp(true)
        local p1 = farms[1].players[1]
        local saved = p1.permissions
        p1.permissions = nil
        g_currentMission.getHasPlayerPermission = function(_, name) return name ~= "transferMoney" and name ~= "updateFarm" end
        local view = SPMP.build("roles", {})
        local one = SPMP.row(view, "r1_1")
        local r = {perm = SPMP.text(one.cells.permissions), kpi = view.kpis[5].value}
        g_currentMission.getHasPlayerPermission = nil
        view = SPMP.build("roles", {})
        r.unknown = SPMP.text(SPMP.row(view, "r1_1").cells.permissions)
        p1.permissions = saved
        g_currentMission.getFarmId = function() return 0 end
        local st = {}
        view = SPMP.build("roles", st)
        r.spectRows = #view.rows
        r.spectFilter = view.tabAction.text
        return r
    end)()""")
    check(out.perm.startswith(MT("mp_permCount", 14, 16)) and out.kpi == MT("mp_permCount", 14, 16)
          and out.unknown == MT("mp_permUnknown"), "MP-074 your own permissions come from the game when the farm's list has none",
          f"{out.perm} / {out.kpi} / {out.unknown}")
    check(out.spectRows == 4 and out.spectFilter == MT("ui_filter", MT("mp_roleFilter_all")),
          "MP-073 a player without a farm always sees all farms", f"{out.spectRows} {out.spectFilter}")


_mp_run("MP roles", _mp_roles)

# ---------------------------------------------------------------------------------------------------------------------
# Admin (MP-090 to MP-094)
# ---------------------------------------------------------------------------------------------------------------------


def _mp_admin():
    out = lua.eval("""(function()
        local r = {}
        -- a player who isn't an admin
        SPMP.mp(true)
        g_currentMission.isMasterUser = false
        local view = SPMP.build("admin", {})
        r.locked = #view.rows .. "|" .. tostring(view.empty) .. "|" .. tostring(view.summary.notes)
        g_currentMission.isMasterUser = true
        view = SPMP.build("admin", {})
        r.admin = #view.rows
        SPMP.mp(false)
        g_currentMission.isMasterUser = false
        view = SPMP.build("admin", {})
        r.single = #view.rows
        g_currentMission.isMasterUser = true
        -- everything the game gives (the password stays unread)
        SPMP.mp(true)
        local mi = g_currentMission.missionDynamicInfo
        mi.capacity, mi.serverName = 16, "DTM test server"
        local reads = 0
        local watch = function(t)
            local mt = getmetatable(t)
            setmetatable(t, {__index = function(_, k)
                if type(k) == "string" and string.find(string.lower(k), "password", 1, true) then reads = reads + 1 end
                return nil
            end})
            return mt
        end
        local mtDyn, mtInfo, mtMission = watch(mi), watch(g_currentMission.missionInfo), getmetatable(g_currentMission)
        local view2, c = SPMP.build("admin", {})
        setmetatable(mi, mtDyn)
        setmetatable(g_currentMission.missionInfo, mtInfo)
        r.reads = reads
        local ids, values = {}, {}
        for _, row in ipairs(view2.rows) do
            ids[#ids + 1] = string.sub(row.key, 5)
            values[string.sub(row.key, 5)] = SPMP.text(row.cells.value)
        end
        r.ids = table.concat(ids, ",")
        r.players = values.players
        r.server = values.server
        r.mode = values.mode
        r.speed = values.speed
        r.savegame = values.savegame
        r.autosave = values.autosave
        r.map = values.map
        r.version = values.version
        r.shared = values.shared == tostring(#FOShared.allRecords())
        r.farms = values.farms
        r.state = SPMP.text(view2.rows[1].cells.state)
        -- cards: what the value means; players, mods and farms open their tab
        local opens = {}
        local notes = true
        for _, row in ipairs(view2.rows) do
            local d = view2.detail(row, c)
            if d.notes ~= FarmOps.text("mp_admin_" .. string.sub(row.key, 5) .. "_desc") then notes = false end
            for _, a in ipairs(d.actions) do a.run(row, c) opens[#opens + 1] = string.sub(row.key, 5) end
        end
        r.opens = table.concat(opens, ",") .. " -> " .. table.concat(c.opened, ";")
        r.notes = notes
        local sg = view2.detail(SPMP.row(view2, "adm_savegame"), c)
        r.sgLines = SPMP.lines(sg)
        r.kpis = SPMP.kpis(view2)
        local mods, dlcs = FOIntegrations.counts()
        r.modsWant = mods .. "|" .. FarmOps.text("mp_kpiModsSub", dlcs)
        r.modsGot = view2.kpis[3].value .. "|" .. view2.kpis[3].sub
        -- a client
        g_currentMission.getIsServer = function() return false end
        view2 = SPMP.build("admin", {})
        r.client = SPMP.text(SPMP.row(view2, "adm_mode").cells.value)
        g_currentMission.getIsServer = SPMP.saved.getIsServer
        SPMP.mp(false)
        view2 = SPMP.build("admin", {})
        r.sp = SPMP.text(SPMP.row(view2, "adm_mode").cells.value)
        return r
    end)()""")
    check(out.locked == f"0|{MT('mp_adminOnly')}|{MT('mp_adminOnlyNote')}" and out.admin > 5 and out.single > 5,
          "MP-090 Admin is for server admins and single player; others see a locked notice", f"{out.locked} {out.admin} {out.single}")
    check(out.ids == "players,server,mode,time,speed,savegame,autosave,playTime,map,mods,farms,traffic,version,shared",
          "MP-091 Admin shows players, server, mode, time, speed, savegame, autosave, play time, map, mods, farms, traffic, "
          "version and shared data", out.ids)
    check(out.players == MT("mp_adminOf", 2, 16) and out.server == "DTM test server" and out.mode == MT("mp_modeHost")
          and out.client == MT("mp_modeClient") and out.sp == MT("mp_modeSingle") and out.speed == MT("mp_timeScale", "5")
          and out.savegame == "Green Acres test" and out.autosave == MT("mp_adminMinutes", "30") and out.map == "Sample Map"
          and out.version == "1.25.1.0" and out.shared and out.farms == "2",
          "MP-091 the values: players of the slots, server name, mode, time speed, savegame, autosave, map, version, shared data",
          f"{out.players} {out.server} {out.mode}/{out.client}/{out.sp} {out.speed} {out.savegame} {out.autosave} {out.map} {out.version}")
    check(MT("mp_adminCreated") + "=2026-09-22" in out.sgLines and MT("mp_adminSaved") + "=2026-11-28" in out.sgLines,
          "MP-091 the savegame's slot, created and saved", out.sgLines)
    check(out.reads == 0 and out.state == MT("mp_readOnly"), "MP-092 Admin only shows, and the server password is never read",
          f"reads={out.reads} {out.state}")
    check(out.notes and out.opens == "players,mods,farms -> multiplayer/players/nil;settings/integrations/nil;multiplayer/farms/nil",
          "MP-093 a row's card explains the value; players, mods and farms open their tab", out.opens)
    check(out.kpis.split(";")[0] == f"{MT('mp_kpiOnline')}=2" and out.kpis.split(";")[1] == f"{MT('mp_admin_speed')}={MT('mp_timeScale', '5')}"
          and out.modsGot == out.modsWant and out.kpis.split(";")[3] == f"{MT('mp_kpiFarms')}=2",
          "MP-094 tiles: players online, time speed, mods with DLCs, farms", f"{out.kpis} {out.modsGot}")


_mp_run("MP admin", _mp_admin)

lua.execute("SPMP.restore()")
