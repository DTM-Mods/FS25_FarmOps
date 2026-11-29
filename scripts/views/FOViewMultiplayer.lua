-- FOViewMultiplayer: the Multiplayer module.
--   players   everybody online: name, farm, admin / farm manager, what they drive, how far away
--   farms     every farm: colour, players online, owned fields and area, machines, balance
--   tasks     the farm's shared task board (FOShared): add, done / undo, assign to me, delete; filter open/done/all
--   activity  who joined / left / changed farm this session (FOPlayers) and the farm's activity log (FOHistory)
--   roles     every farm member the game knows (also offline) and everybody online: admin / farm manager / worker and
--             the farm permissions (buy vehicles, sell, manage contracts, hire assistants, ...) - read-only; filter
--             own farm / all farms
--   admin     for server admins (master users) only: what the server runs (players, game time and speed, savegame,
--             map, mods and DLCs via FOIntegrations, farms, FarmOps's shared data) - read-only, nothing to change
-- Data: FOPlayers (scripts/data/FOPlayers.lua), FOShared (tasks), FOHistory (activity), FOFields (field names),
-- FOIntegrations (mods). In single player the players tab shows the player alone; the tasks work the same.
-- Game API of the admin tab (SG = seen in a real savegame, VS = game source, MOD = other mods, UNV = unverified):
--   missionInfo.savegameName / creationDate / saveDateFormatted / mapTitle / timeScale / autoSaveInterval /
--     trafficEnabled                                    SG careerSavegame.xml <settings>; savegameName MOD (Courseplay)
--   missionInfo.playTime (minutes)                      SG careerSavegame.xml <statistics><playTime>; field name UNV
--   g_currentMission:getEffectiveTimeScale()            VS BaleManager.lua:276
--   missionDynamicInfo.serverName / .capacity           serverName MOD (one use); capacity UNV
--   g_gameVersionDisplay                                API notes (runtime)
-- The server password is never read.

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local TASK_FILTERS = {"open", "done", "all"}
local ACTIVITY_FILTERS = {"all", "players", "farm"}

local function shorten(text, max)
    text = tostring(text or "")
    local length = utf8Strlen ~= nil and utf8Strlen(text) or string.len(text)
    if length <= max then
        return text
    end
    if utf8Substr ~= nil then
        return utf8Substr(text, 0, max - 3) .. "..."
    end
    return string.sub(text, 1, max - 3) .. "..."
end

local function trim(text)
    return (tostring(text or ""):gsub("^%s+", ""):gsub("%s+$", ""))
end

local function joinNames(names, max)
    if #names == 0 then
        return {text = "-", color = "faint"}
    end
    return shorten(table.concat(names, ", "), max or 30)
end

local function farmBadge(farmId, farmName, color)
    if farmId == nil or farmId <= 0 then
        return {text = T("mp_spectator"), color = "faint"}
    end
    return {text = farmName, color = color or "info"}
end

local function fieldName(fieldId)
    if fieldId == nil then
        return nil
    end
    local info = FOFields ~= nil and FOFields.byId ~= nil and FOFields.byId(fieldId) or nil
    if info ~= nil then
        return FOFields.displayName(info)
    end
    return T("ui_field", tostring(fieldId))
end

-- "today" / "yesterday" / "3 days ago" for a monotonic day; nil when it isn't one
local function daysAgo(day)
    day = tonumber(day)
    local today = F.now().monotonicDay
    if day == nil or day > today then
        return nil
    end
    local n = today - day
    if n == 0 then
        return T("mp_today")
    elseif n == 1 then
        return T("mp_yesterday")
    end
    return T("mp_daysAgo", n)
end

---------------------------------------------------------------------------------------------------------------------
-- players
---------------------------------------------------------------------------------------------------------------------

local function roleBadge(user)
    if user.isAdmin then
        return {text = T("mp_admin"), color = "violet"}
    elseif user.isFarmManager then
        return {text = T("mp_farmManager"), color = "info"}
    end
    return nil
end

local function roleText(user)
    if user.isAdmin then
        return T("mp_admin")
    elseif user.isFarmManager then
        return T("mp_farmManager")
    end
    return T("ui_player")
end

local function distanceTo(user)
    if user.isYou or user.x == nil then
        return nil
    end
    local x, z = F.getPlayerPosition()
    return F.distance(x, z, user.x, user.z)
end

-- the open tasks of the own farm's board assigned to a name
local function openTasksOf(name)
    local list = {}
    if FOShared == nil or name == nil then
        return list
    end
    for _, task in ipairs(FOShared.getTasks()) do
        if not task.done and task.assignee == name then
            table.insert(list, task)
        end
    end
    return list
end

local function playerDetail(user)
    if user == nil then
        return nil
    end
    local ownFarmId = F.getFarmId()
    local lines = {
        {label = T("mp_colFarm"), value = user.farmId > 0 and user.farmName or T("mp_spectator"),
         color = user.farmId > 0 and (user.color or "info") or "faint"},
        {label = T("mp_colVehicle"), value = user.vehicleName or T("mp_onFoot"), color = user.vehicleName ~= nil and "text" or "faint"},
    }
    if F.isMultiplayer() then
        table.insert(lines, 2, {label = T("mp_colRole"), value = roleText(user), color = user.isAdmin and "violet" or "text"})
    end
    local distance = distanceTo(user)
    if distance ~= nil then
        table.insert(lines, {label = T("mp_colDistance"), value = F.formatDistance(distance)})
    end
    local tasks = {}
    if user.farmId > 0 and user.farmId == ownFarmId then
        tasks = openTasksOf(user.name)
        table.insert(lines, {label = T("mp_openTasks"), value = tostring(#tasks), color = #tasks > 0 and "accent" or "faint"})
    end
    local actions = {}
    if user.farmId > 0 then
        table.insert(actions, {text = T("mp_showFarm"), run = function(_, c)
            c.open("multiplayer", "farms", "f" .. tostring(user.farmId))
        end})
    end
    if #tasks > 0 then
        table.insert(actions, {text = T("mp_showTasks"), run = function(_, c)
            c.open("multiplayer", "tasks", "t" .. tostring(tasks[1].id))
        end})
    end
    local notes
    if user.isYou then
        notes = T("mp_youNote")
    elseif user.isAdmin and F.isMultiplayer() then
        notes = T("mp_adminNote")
    end
    return {
        title = user.name,
        sub = user.farmId > 0 and user.farmName or T("mp_spectator"),
        icon = "user",
        iconColor = user.color or "accent",
        badge = user.isYou and {text = T("mp_youBadge"), color = "accent"} or (F.isMultiplayer() and roleBadge(user) or nil),
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function buildPlayers(ctx)
    local users = FOPlayers.getUsers()
    local ownFarmId = F.getFarmId()
    local mp = F.isMultiplayer()
    local admins, driving, onFarm, farms = 0, 0, 0, {}
    local rows = {}
    for _, user in ipairs(users) do
        if user.isAdmin then
            admins = admins + 1
        end
        if user.vehicle ~= nil then
            driving = driving + 1
        end
        if user.farmId > 0 then
            farms[user.farmId] = true
            if user.farmId == ownFarmId then
                onFarm = onFarm + 1
            end
        end
        local distance = distanceTo(user)
        table.insert(rows, {
            key = user.key,
            icon = "user",
            iconColor = user.color or (user.isYou and "accent" or "dim"),
            cells = {
                name = user.isYou and {text = T("mp_you", user.name), color = "accent"} or user.name,
                farm = farmBadge(user.farmId, user.farmName, user.color),
                role = mp and roleBadge(user) or nil,
                vehicle = user.vehicleName or {text = T("mp_onFoot"), color = "faint"},
                distance = distance ~= nil and F.formatDistance(distance) or {text = "-", color = "faint"},
            },
            sort = {name = (user.isYou and "0" or "1") .. F.lower(user.name), farm = F.lower(user.farmName),
                    role = user.isAdmin and 0 or (user.isFarmManager and 1 or 2), vehicle = user.vehicleName or "~",
                    distance = distance or (user.isYou and -1 or 1e9)},
        })
    end
    local farmCount = F.count(farms)
    return {
        kpis = {
            {label = T("mp_kpiOnline"), value = tostring(FOPlayers.countOnline()),
             sub = mp and T("mp_kpiOnlineSub") or T("mp_singlePlayer"), icon = "people"},
            {label = T("mp_kpiOnFarm"), value = tostring(onFarm), sub = T("mp_kpiOnFarmSub"), color = "good", icon = "home"},
            {label = T("mp_kpiAdmins"), value = mp and tostring(admins) or "-", sub = T("mp_kpiAdminsSub"), color = "violet",
             icon = "star"},
            {label = T("mp_kpiDriving"), value = tostring(driving), sub = T("mp_kpiOf", #users), color = "info", icon = "tractor",
             progress = #users > 0 and driving / #users or 0},
            {label = T("mp_kpiFarmsPlayed"), value = tostring(farmCount), sub = T("mp_kpiFarmsPlayedSub"), icon = "flag"},
        },
        columns = {
            {key = "name", title = T("mp_colName")},
            {key = "farm", title = T("mp_colFarm"), w = 200, kind = "badge"},
            {key = "role", title = T("mp_colRole"), w = 140, kind = "badge"},
            {key = "vehicle", title = T("mp_colVehicle"), w = 230},
            {key = "distance", title = T("mp_colDistance"), w = 100, align = "right"},
        },
        rows = rows,
        sort = {key = "name"},
        empty = T("mp_noPlayers"),
        detail = function(row) return playerDetail(FOPlayers.getUser(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- farms
---------------------------------------------------------------------------------------------------------------------

local function farmDetail(info, ownedTotal)
    if info == nil then
        return nil
    end
    local share = ownedTotal > 0 and info.fieldAreaHa / ownedTotal or 0
    local lines = {
        {label = T("mp_colPlayers"), value = #info.players > 0 and shorten(table.concat(info.players, ", "), 40) or T("mp_nobodyOnline"),
         color = #info.players > 0 and "text" or "faint"},
        {label = T("mp_colFields"), value = tostring(info.fieldCount)},
        {label = T("mp_colArea"), value = F.formatArea(info.fieldAreaHa, 2)},
        {label = T("mp_landShare"), value = F.formatPercent(share), bar = share, barColor = info.color or "accent"},
        {label = T("mp_colMachines"), value = tostring(info.machineCount)},
        {label = T("mp_machineValue"), value = F.formatMoney(info.machineValue)},
        {label = T("mp_colBalance"), value = F.formatMoney(info.balance), color = info.balance < 0 and "bad" or "good"},
    }
    if info.loan ~= nil then
        table.insert(lines, {label = T("mp_loan"), value = F.formatMoney(info.loan), color = info.loan > 0 and "warn" or "faint"})
    end
    local actions = {}
    if #info.playerKeys > 0 then
        table.insert(actions, {text = T("mp_showPlayers"), run = function(_, c)
            c.open("multiplayer", "players", info.playerKeys[1])
        end})
    end
    if info.isOwn then
        table.insert(actions, {text = T("mp_ownFields"), run = function(_, c) c.open("fields", "list") end})
    else
        table.insert(actions, {text = T("mp_farmlands"), run = function(_, c) c.open("fields", "farmlands") end})
    end
    return {
        title = info.name,
        sub = T("ui_farmN", info.farmId),
        icon = "people",
        iconColor = info.color or "accent",
        badge = info.isOwn and {text = T("mp_yourFarm"), color = "accent"} or nil,
        lines = lines,
        notes = info.isOwn and T("mp_ownFarmNote") or T("mp_otherFarmNote"),
        actions = actions,
    }
end

local function buildFarms(ctx)
    local farms = FOPlayers.getFarms()
    local ownedTotal, fieldTotal, ownArea, ownBalance = 0, 0, 0, nil
    for _, info in ipairs(farms) do
        ownedTotal = ownedTotal + info.fieldAreaHa
        fieldTotal = fieldTotal + info.fieldCount
        if info.isOwn then
            ownArea = info.fieldAreaHa
            ownBalance = info.balance
        end
    end
    local rows = {}
    for _, info in ipairs(farms) do
        table.insert(rows, {
            key = info.key,
            icon = info.color ~= nil and "circle" or "people",
            iconColor = info.color or "dim",
            cells = {
                name = info.isOwn and {text = info.name, color = "accent"} or info.name,
                own = info.isOwn and {text = T("mp_yourFarm"), color = "accent"} or nil,
                players = joinNames(info.players, 24),
                fields = tostring(info.fieldCount),
                area = F.formatArea(info.fieldAreaHa, 1),
                machines = tostring(info.machineCount),
                balance = {text = F.formatMoney(info.balance), color = info.balance < 0 and "bad" or "text"},
            },
            sort = {name = F.lower(info.name), own = info.isOwn and 0 or 1, players = -#info.players, fields = info.fieldCount,
                    area = info.fieldAreaHa, machines = info.machineCount, balance = info.balance},
        })
    end
    local share = ownedTotal > 0 and ownArea / ownedTotal or 0
    return {
        kpis = {
            {label = T("mp_kpiFarms"), value = tostring(#farms), sub = T("mp_kpiFarmsSub"), icon = "flag"},
            {label = T("mp_kpiOnline"), value = tostring(FOPlayers.countOnline()), sub = T("mp_kpiOnlineSub"), icon = "people"},
            {label = T("mp_kpiOwnedLand"), value = F.formatArea(ownedTotal, 1), sub = T("mp_kpiOwnedLandSub", fieldTotal), icon = "field"},
            {label = T("mp_kpiShare"), value = F.formatPercent(share), sub = T("mp_kpiShareSub"), color = "accent", icon = "map",
             progress = share},
            {label = T("mp_kpiBalance"), value = ownBalance ~= nil and F.formatMoney(ownBalance) or "-", sub = T("mp_kpiBalanceSub"),
             color = (ownBalance or 0) < 0 and "bad" or "good", icon = "coins"},
        },
        columns = {
            {key = "name", title = T("mp_colFarm")},
            {key = "own", title = "", w = 110, kind = "badge"},
            {key = "players", title = T("mp_colPlayers"), w = 190},
            {key = "fields", title = T("mp_colFields"), w = 70, align = "right"},
            {key = "area", title = T("mp_colArea"), w = 100, align = "right"},
            {key = "machines", title = T("mp_colMachines"), w = 90, align = "right"},
            {key = "balance", title = T("mp_colBalance"), w = 140, align = "right"},
        },
        rows = rows,
        sort = {key = "own"},
        empty = T("mp_noFarms"),
        detail = function(row) return farmDetail(FOPlayers.getFarm(row.key), ownedTotal) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- tasks (FOShared task board: {id, text, fieldId, assignee, done, author, created, due})
---------------------------------------------------------------------------------------------------------------------

local function findTask(farmId, id)
    for _, task in ipairs(FOShared.getTasks(farmId)) do
        if task.id == id then
            return task
        end
    end
    return nil
end

-- sends a change of the board; false (and a message) when it was refused
local function sendTask(ctx, record)
    record.kind = "task"
    record.farmId = ctx.farmId
    if not FOShared.request(record) then
        ctx.toast(T("ui_notAllowed"), "bad")
        return false
    end
    if F.isMultiplayer() and not F.isServer() then
        ctx.toast(T("ui_sent"), "good")
    end
    return true
end

local function addTask(ctx, fieldId)
    if #FOShared.getTasks(ctx.farmId) >= FOShared.MAX_TASKS then
        ctx.toast(T("mp_taskBoardFull", FOShared.MAX_TASKS), "warn")
        return false
    end
    local prompt = fieldId ~= nil and T("mp_taskAskField", fieldName(fieldId)) or T("mp_taskAsk")
    ctx.askText(prompt, "", function(text)
        text = trim(text)
        if text == "" then
            ctx.toast(T("mp_taskEmpty"), "warn")
            return false
        end
        local ok = sendTask(ctx, {op = "add", text = text, fieldId = fieldId, author = FOShared.getOwnName(),
            created = F.now().monotonicDay, done = false})
        if ok then
            ctx.toast(T("mp_taskAdded"), "good")
        end
        return ok
    end)
    return false
end

-- Add, and Add for the field the player stands on (own fields only)
local function addActions()
    local actions = {{text = T("mp_taskAdd"), run = function(_, c) return addTask(c, nil) end}}
    local x, z = F.getPlayerPosition()
    local here = x ~= nil and FOFields ~= nil and FOFields.at ~= nil and FOFields.at(x, z) or nil
    local field = here ~= nil and here.field or nil
    if field ~= nil and field.isOwn and field.id ~= nil then
        table.insert(actions, {text = T("mp_taskAddHere", FOFields.displayName(field)), run = function(_, c)
            return addTask(c, field.id)
        end})
    end
    return actions
end

local function boardSummary(ctx, open, done)
    local farm = F.getFarm()
    return {
        title = T("mp_taskBoard"),
        sub = farm ~= nil and farm.name or T("ui_farmN", ctx.farmId),
        icon = "check",
        lines = {
            {label = T("mp_kpiOpen"), value = tostring(open), color = open > 0 and "warn" or "faint"},
            {label = T("mp_kpiDone"), value = tostring(done), color = done > 0 and "good" or "faint"},
            {label = T("mp_taskRoom"), value = T("mp_taskRoomValue", open + done, FOShared.MAX_TASKS)},
        },
        notes = T("mp_taskBoardNote"),
        actions = addActions(),
    }
end

local function assigneeBadge(task, me)
    if task.assignee == nil or task.assignee == "" then
        return {text = T("mp_nobody"), color = "faint"}
    elseif task.assignee == me then
        return {text = T("mp_me"), color = "accent"}
    end
    return {text = task.assignee, color = "info"}
end

local function taskDetail(task, ctx)
    if task == nil then
        return nil
    end
    local me = FOShared.getOwnName()
    local mine = task.assignee ~= nil and task.assignee == me
    local lines = {
        {label = T("mp_colState"), value = task.done and T("mp_taskStateDone") or T("mp_taskStateOpen"),
         color = task.done and "good" or "warn"},
        {label = T("mp_colField"), value = fieldName(task.fieldId) or "-"},
        {label = T("mp_colAssignee"), value = assigneeBadge(task, me).text, color = assigneeBadge(task, me).color},
        {label = T("mp_colAuthor"), value = task.author or "-"},
    }
    local created = daysAgo(task.created)
    if created ~= nil then
        table.insert(lines, {label = T("mp_created"), value = created})
    end
    if tonumber(task.due) ~= nil then
        local left = tonumber(task.due) - F.now().monotonicDay
        table.insert(lines, {label = T("mp_due"), value = left >= 0 and T("mp_dueIn", left) or T("mp_overdue", -left),
            color = task.done and "faint" or (left < 0 and "bad" or (left <= 1 and "warn" or "text"))})
    end
    local id = task.id
    return {
        title = shorten(task.text, 40),
        sub = T("mp_taskN", tostring(id)),
        icon = task.done and "check" or "work",
        iconColor = task.done and "good" or "accent",
        badge = task.done and {text = T("mp_taskStateDone"), color = "good"} or {text = T("mp_taskStateOpen"), color = "warn"},
        lines = lines,
        notes = task.text,
        actions = {
            {text = task.done and T("mp_taskUndo") or T("mp_taskDone"), run = function(_, c)
                local current = findTask(c.farmId, id)
                if current == nil then
                    return true
                end
                return sendTask(c, {op = "update", id = id, done = not current.done})
            end},
            {text = mine and T("mp_taskUnassign") or T("mp_taskAssignMe"), run = function(_, c)
                return sendTask(c, {op = "update", id = id, assignee = mine and "" or FOShared.getOwnName()})
            end},
            {text = T("mp_taskDelete"), run = function(_, c)
                c.confirm(T("mp_taskDeleteConfirm", shorten(task.text, 50)), function()
                    sendTask(c, {op = "delete", id = id})
                    return true
                end)
                return false
            end},
        },
    }
end

local function taskPasses(task, filter)
    if filter == "open" then
        return not task.done
    elseif filter == "done" then
        return task.done == true
    end
    return true
end

local function buildTasks(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    if TASK_FILTERS[state.filter] == nil then
        state.filter = 1
    end
    local filter = TASK_FILTERS[state.filter]
    local tasks = FOShared.getTasks(ctx.farmId)
    local me = FOShared.getOwnName()
    local open, done, mine, unassigned = 0, 0, 0, 0
    for _, task in ipairs(tasks) do
        if task.done then
            done = done + 1
        else
            open = open + 1
            if task.assignee == nil or task.assignee == "" then
                unassigned = unassigned + 1
            elseif task.assignee == me then
                mine = mine + 1
            end
        end
    end
    local rows = {}
    if #tasks > 0 then
        -- a row to add a task (the detail panel of a task has no room for a fourth action)
        table.insert(rows, {key = "new", icon = "plus", iconColor = "accent",
            cells = {text = {text = T("mp_taskNewRow"), color = "accent"}},
            sort = {text = "", field = -1, assignee = "", author = "", state = -1, when = 1e9}})
    end
    -- newest first inside each state (the sort below is stable)
    for i = #tasks, 1, -1 do
        local task = tasks[i]
        if taskPasses(task, filter) then
            table.insert(rows, {
                key = "t" .. tostring(task.id),
                icon = task.done and "check" or "work",
                iconColor = task.done and "good" or (task.assignee == me and "accent" or "dim"),
                dim = task.done == true,
                cells = {
                    text = shorten(task.text, 60),
                    field = fieldName(task.fieldId) or {text = "-", color = "faint"},
                    assignee = assigneeBadge(task, me),
                    author = task.author or "-",
                    state = task.done and {text = T("mp_taskStateDone"), color = "good"}
                        or {text = T("mp_taskStateOpen"), color = "warn"},
                },
                sort = {text = F.lower(task.text), field = task.fieldId or 1e6, assignee = F.lower(task.assignee or "~"),
                        author = F.lower(task.author or ""), state = task.done and 1 or 0, when = tonumber(task.created) or 0},
            })
        end
    end
    return {
        kpis = {
            {label = T("mp_kpiOpen"), value = tostring(open), sub = T("mp_kpiOpenSub"), color = open > 0 and "warn" or "good", icon = "work"},
            {label = T("mp_kpiMine"), value = tostring(mine), sub = T("mp_kpiMineSub", me), color = "accent", icon = "user"},
            {label = T("mp_kpiUnassigned"), value = tostring(unassigned), sub = T("mp_kpiUnassignedSub"),
             color = unassigned > 0 and "info" or "faint", icon = "people"},
            {label = T("mp_kpiDone"), value = tostring(done), sub = T("mp_kpiOf", #tasks), color = "good", icon = "check",
             progress = #tasks > 0 and done / #tasks or 0},
        },
        columns = {
            {key = "text", title = T("mp_colTask")},
            {key = "field", title = T("mp_colField"), w = 100},
            {key = "assignee", title = T("mp_colAssignee"), w = 160, kind = "badge"},
            {key = "author", title = T("mp_colAuthor"), w = 140},
            {key = "state", title = T("mp_colState"), w = 110, kind = "badge"},
        },
        rows = rows,
        sort = {key = "state"},
        empty = T("mp_noTasks"),
        summary = boardSummary(ctx, open, done),
        detail = function(row, c)
            if row.key == "new" then
                return boardSummary(c, open, done)
            end
            return taskDetail(findTask(c.farmId, tonumber(string.sub(tostring(row.key), 2))), c)
        end,
        tabAction = {text = T("ui_filter", T("mp_taskFilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #TASK_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- activity
---------------------------------------------------------------------------------------------------------------------

local SESSION_KIND = {
    start = {text = "mp_kindStart", color = "accent", icon = "flag"},
    online = {text = "mp_kindOnline", color = "info", icon = "user"},
    joined = {text = "mp_kindJoined", color = "good", icon = "plus"},
    left = {text = "mp_kindLeft", color = "warn", icon = "minus"},
    farm = {text = "mp_kindFarm", color = "violet", icon = "people"},
}

local function sessionText(e)
    if e.kind == "start" then
        return T("mp_evStart", e.name or "?")
    elseif e.kind == "online" then
        return T("mp_evOnline", e.name or "?")
    elseif e.kind == "joined" then
        return T("mp_evJoined", e.name or "?")
    elseif e.kind == "left" then
        return T("mp_evLeft", e.name or "?")
    end
    return T("mp_evFarm", e.name or "?", e.farmName or "?")
end

local function stampValue(e)
    return (tonumber(e.day) or 0) * 1440 + (tonumber(e.hour) or 0) * 60 + (tonumber(e.minute) or 0)
end

local function linkKey(value)
    if value == nil or value == "" then
        return nil
    end
    return tonumber(value) or value
end

local function buildActivity(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    if ACTIVITY_FILTERS[state.filter] == nil then
        state.filter = 1
    end
    local filter = ACTIVITY_FILTERS[state.filter]
    local events = FOPlayers.getSessionEvents()
    local history = FOHistory ~= nil and FOHistory.activity or {}
    local joined, left = 0, 0
    for _, e in ipairs(events) do
        if e.kind == "joined" then
            joined = joined + 1
        elseif e.kind == "left" then
            left = left + 1
        end
    end
    local rows, byKey = {}, {}
    if filter ~= "farm" then
        for _, e in ipairs(events) do
            local kind = SESSION_KIND[e.kind] or SESSION_KIND.online
            local row = {
                key = "s" .. tostring(e.seq),
                icon = kind.icon,
                iconColor = kind.color,
                cells = {when = FOHistory.formatStamp(e), what = sessionText(e), kind = {text = T(kind.text), color = kind.color}},
                sort = {when = stampValue(e) + e.seq * 1e-6, what = F.lower(sessionText(e)), kind = e.kind},
            }
            byKey[row.key] = {session = e}
            table.insert(rows, row)
        end
    end
    if filter ~= "players" then
        local n = #history
        for i, e in ipairs(history) do
            local key = "h" .. tostring(n - i + 1)
            local row = {
                key = key,
                icon = e.icon or "info",
                iconColor = "dim",
                cells = {when = FOHistory.formatStamp(e), what = e.text or "-", kind = {text = T("mp_kindFarmLog"), color = "accent"}},
                sort = {when = stampValue(e) + (n - i + 1) * 1e-9, what = F.lower(e.text or ""), kind = "~"},
            }
            byKey[key] = {history = e}
            table.insert(rows, row)
        end
    end
    local first = events[#events]
    return {
        kpis = {
            {label = T("mp_kpiOnline"), value = tostring(FOPlayers.countOnline()), sub = T("mp_kpiOnlineSub"), icon = "people"},
            {label = T("mp_kpiJoined"), value = tostring(joined), sub = T("mp_kpiSessionSub"), color = "good", icon = "plus"},
            {label = T("mp_kpiLeft"), value = tostring(left), sub = T("mp_kpiSessionSub"), color = left > 0 and "warn" or "faint", icon = "minus"},
            {label = T("mp_kpiFarmLog"), value = tostring(#history), sub = T("mp_kpiFarmLogSub"), icon = "clock"},
            {label = T("mp_kpiSince"), value = first ~= nil and FOHistory.formatStamp(first) or "-", sub = T("mp_kpiSinceSub"),
             icon = "calendar"},
        },
        columns = {
            {key = "when", title = T("mp_colWhen"), w = 210},
            {key = "what", title = T("mp_colWhat")},
            {key = "kind", title = T("mp_colKind"), w = 160, kind = "badge"},
        },
        rows = rows,
        sort = {key = "when", desc = true},
        empty = T("mp_noActivity"),
        detail = function(row)
            local item = byKey[row.key]
            if item == nil then
                return nil
            end
            if item.session ~= nil then
                local e = item.session
                local kind = SESSION_KIND[e.kind] or SESSION_KIND.online
                local actions = {}
                local key = "u" .. tostring(e.userId)
                if e.kind ~= "left" and FOPlayers.getUser(key) ~= nil then
                    table.insert(actions, {text = T("mp_showPlayer"), run = function(_, c) c.open("multiplayer", "players", key) end})
                end
                return {title = sessionText(e), sub = FOHistory.formatStamp(e), icon = kind.icon, iconColor = kind.color,
                        badge = {text = T(kind.text), color = kind.color},
                        lines = {{label = T("mp_colName"), value = e.name or "?"},
                                 {label = T("mp_colFarm"), value = e.farmName or "-"}},
                        notes = T("mp_sessionNote"), actions = actions}
            end
            local e = item.history
            local actions = {}
            if e.module ~= nil and e.module ~= "" then
                table.insert(actions, {text = T("ui_open"), run = function(_, c)
                    c.open(e.module, e.tab ~= "" and e.tab or nil, linkKey(e.rowKey))
                end})
            end
            return {title = shorten(e.text or "-", 40), sub = FOHistory.formatStamp(e), icon = e.icon or "info",
                    badge = {text = T("mp_kindFarmLog"), color = "accent"}, notes = (e.text or "") .. "\n\n" .. T("mp_farmLogNote"),
                    actions = actions}
        end,
        tabAction = {text = T("ui_filter", T("mp_actFilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #ACTIVITY_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- roles (read-only: what the game says each player may do)
---------------------------------------------------------------------------------------------------------------------

local ROLE_FILTERS = {"farm", "all"}
-- the permissions a short list names first
local KEY_PERMISSIONS = {"buyVehicle", "sellVehicle", "manageContracts", "hireAssistant", "tradeAnimals", "manageProductions",
                         "transferMoney", "manageRights"}

local function permissionText(name)
    for _, known in ipairs(FOPlayers.PERMISSIONS) do
        if known == name then
            return T("mp_perm_" .. name)
        end
    end
    return tostring(name)
end

local function countAllowed(permissions)
    if permissions == nil then
        return nil, nil
    end
    local yes, total = 0, 0
    for _, v in pairs(permissions) do
        total = total + 1
        if v then
            yes = yes + 1
        end
    end
    return yes, total
end

local function roleOf(entry)
    if entry.farmId == nil or entry.farmId <= 0 then
        return "spectator"
    elseif entry.isFarmManager then
        return "manager"
    end
    return "worker"
end

local ROLE_COLOR = {manager = "info", worker = "text", spectator = "faint"}

local function roleBadgeOf(entry)
    local role = roleOf(entry)
    return {text = T("mp_role_" .. role), color = ROLE_COLOR[role]}
end

local function permissionsCell(entry)
    local yes, total = countAllowed(entry.permissions)
    if yes == nil then
        return {text = T("mp_permUnknown"), color = "faint"}
    end
    local names = {}
    for _, name in ipairs(KEY_PERMISSIONS) do
        if entry.permissions[name] then
            table.insert(names, T("mp_permShort_" .. name))
        end
    end
    local text = T("mp_permCount", yes, total)
    if #names > 0 then
        text = text .. "  ·  " .. table.concat(names, ", ")
    end
    return {text = shorten(text, 44), color = yes == total and "good" or (yes == 0 and "bad" or "text")}
end

local function roleDetail(entry)
    if entry == nil then
        return nil
    end
    local lines = {
        {label = T("mp_colRole"), value = roleBadgeOf(entry).text, color = roleBadgeOf(entry).color},
        {label = T("mp_colFarm"), value = entry.farmId > 0 and entry.farmName or T("mp_spectator")},
        {label = T("mp_colOnline"), value = entry.online and T("mp_online") or (entry.lastSeen or T("mp_offline")),
         color = entry.online and "good" or "faint"},
    }
    if entry.isAdmin and F.isMultiplayer() then
        table.insert(lines, {label = T("mp_admin"), value = T("ui_yes"), color = "violet"})
    end
    local denied = {}
    if entry.permissions ~= nil then
        local names = {}
        for _, name in ipairs(FOPlayers.PERMISSIONS) do
            if entry.permissions[name] ~= nil then
                table.insert(names, name)
            end
        end
        local extra = {}
        for name in pairs(entry.permissions) do
            local known = false
            for _, n in ipairs(names) do
                if n == name then
                    known = true
                end
            end
            if not known then
                table.insert(extra, name)
            end
        end
        table.sort(extra)
        for _, name in ipairs(extra) do
            table.insert(names, name)
        end
        local shown = 0
        for _, name in ipairs(names) do
            local allowed = entry.permissions[name] == true
            if not allowed then
                table.insert(denied, permissionText(name))
            end
            if #lines < 13 then
                table.insert(lines, {label = permissionText(name), value = allowed and T("mp_permYes") or T("mp_permNo"),
                    color = allowed and "good" or "bad"})
                shown = shown + 1
            end
        end
        if shown < #names then
            lines[#lines] = {label = T("mp_permMore", #names - shown + 1), value = "", color = "faint"}
        end
    end
    local notes
    if entry.permissions == nil then
        notes = T("mp_permUnknownNote")
    elseif #denied > 0 then
        notes = T("mp_permDenied", table.concat(denied, ", "))
    else
        notes = T("mp_permAll")
    end
    local actions = {}
    if entry.online and entry.user ~= nil then
        table.insert(actions, {text = T("mp_showPlayer"), run = function(_, c) c.open("multiplayer", "players", entry.user.key) end})
    end
    if entry.farmId > 0 then
        table.insert(actions, {text = T("mp_showFarm"), run = function(_, c) c.open("multiplayer", "farms", "f" .. tostring(entry.farmId)) end})
    end
    return {
        title = entry.name,
        sub = entry.farmId > 0 and entry.farmName or T("mp_spectator"),
        icon = "user",
        iconColor = entry.color or (entry.isYou and "accent" or "dim"),
        badge = entry.isYou and {text = T("mp_youBadge"), color = "accent"} or roleBadgeOf(entry),
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function buildRoles(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    if ROLE_FILTERS[state.filter] == nil then
        state.filter = 1
    end
    local filter = ROLE_FILTERS[state.filter]
    local ownFarmId = F.getFarmId()
    if ownFarmId <= 0 then
        -- a spectator has no farm of their own: everybody
        filter = "all"
    end
    local roles = FOPlayers.getRoles()
    local rows = {}
    local members, managers, online = 0, 0, 0
    local you = nil
    for _, entry in ipairs(roles) do
        if entry.isYou then
            you = entry
        end
        if entry.farmId == ownFarmId and ownFarmId > 0 then
            members = members + 1
            if entry.isFarmManager then
                managers = managers + 1
            end
            if entry.online then
                online = online + 1
            end
        end
        if filter == "all" or entry.farmId == ownFarmId then
            local yes = countAllowed(entry.permissions)
            table.insert(rows, {
                key = entry.key,
                icon = "user",
                iconColor = entry.color or (entry.isYou and "accent" or "dim"),
                dim = not entry.online,
                cells = {
                    name = entry.isYou and {text = T("mp_you", entry.name), color = "accent"} or entry.name,
                    farm = farmBadge(entry.farmId, entry.farmName, entry.color),
                    role = roleBadgeOf(entry),
                    permissions = permissionsCell(entry),
                    online = entry.online and {text = T("mp_online"), color = "good"} or {text = entry.lastSeen or T("mp_offline"), color = "faint"},
                },
                sort = {name = (entry.isYou and "0" or "1") .. F.lower(entry.name), farm = F.lower(entry.farmName or ""),
                        role = entry.isFarmManager and 0 or 1, permissions = yes or -1, online = entry.online and 0 or 1},
            })
        end
    end
    local yourYes, yourTotal = nil, nil
    if you ~= nil then
        yourYes, yourTotal = countAllowed(you.permissions)
    end
    return {
        kpis = {
            {label = T("mp_kpiMembers"), value = tostring(members), sub = T("mp_kpiMembersSub"), icon = "people"},
            {label = T("mp_kpiManagers"), value = tostring(managers), sub = T("mp_kpiManagersSub"), color = "info", icon = "star"},
            {label = T("mp_kpiMembersOnline"), value = tostring(online), sub = T("mp_kpiOf", members), color = "good", icon = "user",
             progress = members > 0 and online / members or 0},
            {label = T("mp_kpiYourRole"), value = you ~= nil and roleBadgeOf(you).text or "-", sub = you ~= nil and you.isAdmin
                 and F.isMultiplayer() and T("mp_admin") or T("mp_kpiYourRoleSub"), color = "accent", icon = "lock"},
            {label = T("mp_kpiYourPermissions"), value = yourYes ~= nil and T("mp_permCount", yourYes, yourTotal) or "-",
             sub = T("mp_kpiYourPermissionsSub"), color = "violet", icon = "check",
             progress = yourYes ~= nil and yourTotal > 0 and yourYes / yourTotal or nil},
        },
        columns = {
            {key = "name", title = T("mp_colName"), w = 190},
            {key = "farm", title = T("mp_colFarm"), w = 170, kind = "badge"},
            {key = "role", title = T("mp_colRole"), w = 140, kind = "badge"},
            {key = "permissions", title = T("mp_colPermissions")},
            {key = "online", title = T("mp_colOnline"), w = 150},
        },
        rows = rows,
        sort = {key = "role"},
        empty = T("mp_noRoles"),
        detail = function(row)
            local list = FOPlayers.getRoles()
            return roleDetail(list.byKey ~= nil and list.byKey[row.key] or nil)
        end,
        tabAction = {text = T("ui_filter", T("mp_roleFilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #ROLE_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- admin (server admins only; read-only)
---------------------------------------------------------------------------------------------------------------------

local function missionInfo()
    return g_currentMission ~= nil and g_currentMission.missionInfo or {}
end

local function timeScaleText()
    local scale
    if g_currentMission ~= nil and g_currentMission.getEffectiveTimeScale ~= nil then
        scale = tonumber(g_currentMission:getEffectiveTimeScale())
    end
    scale = scale or tonumber(missionInfo().timeScale)
    if scale == nil then
        return nil
    end
    return T("mp_timeScale", F.formatNumber(scale, scale < 1 and 1 or 0))
end

-- the admin rows: {id, icon, value, color, lines, link = {module, tab}}
local function adminRows()
    local list = {}
    local function add(id, icon, value, color, lines, link)
        if value ~= nil then
            table.insert(list, {id = id, icon = icon, value = tostring(value), color = color or "text", lines = lines or {}, link = link})
        end
    end
    local info = missionInfo()
    local dyn = g_currentMission ~= nil and g_currentMission.missionDynamicInfo or {}
    local users = FOPlayers.getUsers()
    local admins = 0
    for _, u in ipairs(users) do
        if u.isAdmin then
            admins = admins + 1
        end
    end
    local capacity = tonumber(dyn.capacity)
    add("players", "people", capacity ~= nil and T("mp_adminOf", FOPlayers.countOnline(), capacity) or tostring(FOPlayers.countOnline()), "good",
        {{label = T("mp_kpiAdmins"), value = tostring(admins)}}, {"multiplayer", "players"})
    if type(dyn.serverName) == "string" and dyn.serverName ~= "" then
        add("server", "logo", dyn.serverName, "accent")
    end
    local mode = not F.isMultiplayer() and T("mp_modeSingle") or (F.isServer() and T("mp_modeHost") or T("mp_modeClient"))
    add("mode", "gear", mode, "info")
    local now = F.now()
    add("time", "clock", F.formatNow(now), "accent", {{label = T("ui_year", now.year), value = F.seasonName(now.period)},
        {label = T("mp_adminDaysPerMonth"), value = tostring(now.daysPerPeriod)}})
    add("speed", "refresh", timeScaleText(), "info")
    if type(info.savegameName) == "string" then
        local lines = {}
        if info.savegameIndex ~= nil then
            table.insert(lines, {label = T("mp_adminSlot"), value = tostring(info.savegameIndex)})
        end
        if type(info.creationDate) == "string" then
            table.insert(lines, {label = T("mp_adminCreated"), value = info.creationDate})
        end
        if type(info.saveDateFormatted) == "string" then
            table.insert(lines, {label = T("mp_adminSaved"), value = info.saveDateFormatted})
        end
        add("savegame", "box", info.savegameName, "text", lines)
    end
    local autosave = tonumber(info.autoSaveInterval)
    if autosave ~= nil then
        add("autosave", "refresh", autosave > 0 and T("mp_adminMinutes", F.formatNumber(autosave, 0)) or T("ui_off"), autosave > 0 and "good" or "warn")
    end
    local playTime = tonumber(info.playTime)
    if playTime ~= nil then
        add("playTime", "clock", F.formatHours(playTime / 60), "info")
    end
    if FOIntegrations ~= nil and FOIntegrations.getMap ~= nil then
        local map = FOIntegrations.getMap()
        add("map", "map", map.title, "accent", {{label = T("mp_adminMapMod"), value = map.modName or T("mp_adminBaseGame")}})
        local mods, dlcs = FOIntegrations.counts()
        add("mods", "box", tostring(mods), "info", {{label = T("mp_adminDlcs"), value = tostring(dlcs)}}, {"settings", "integrations"})
    end
    local farms = FOPlayers.getFarms()
    local fields, ha = 0, 0
    for _, f in ipairs(farms) do
        fields, ha = fields + f.fieldCount, ha + f.fieldAreaHa
    end
    add("farms", "flag", tostring(#farms), "text", {{label = T("mp_colFields"), value = tostring(fields)},
        {label = T("mp_colArea"), value = F.formatArea(ha, 1)}}, {"multiplayer", "farms"})
    if info.trafficEnabled ~= nil then
        add("traffic", "truck", info.trafficEnabled and T("ui_on") or T("ui_off"), info.trafficEnabled and "good" or "faint")
    end
    if type(g_gameVersionDisplay) == "string" then
        add("version", "info", g_gameVersionDisplay, "dim", {{label = T("mp_adminFarmOps"), value = F.VERSION}})
    end
    if FOShared ~= nil and FOShared.allRecords ~= nil then
        local logs = 0
        if FOServerLog ~= nil and type(FOServerLog.logs) == "table" then
            for _, byFarm in pairs(FOServerLog.logs) do
                for _, b in pairs(byFarm) do
                    logs = logs + #(b.entries or {})
                end
            end
        end
        add("shared", "link", tostring(#FOShared.allRecords()), "text", {{label = T("mp_adminLogEntries"), value = tostring(logs)}})
    end
    return list
end

local function buildAdmin(ctx)
    local isAdmin = F.isMasterUser() or not F.isMultiplayer()
    if not isAdmin then
        return {
            kpis = {{label = T("mp_kpiOnline"), value = tostring(FOPlayers.countOnline()), sub = T("mp_kpiOnlineSub"), icon = "people"},
                    {label = T("mp_admin"), value = T("ui_no"), sub = T("mp_adminOnlySub"), color = "faint", icon = "lock"}},
            columns = {{key = "name", title = T("mp_colInfo")}},
            rows = {},
            empty = T("mp_adminOnly"),
            summary = {title = T("tab_multiplayer_admin"), icon = "lock", notes = T("mp_adminOnlyNote")},
        }
    end
    local rows, byKey = {}, {}
    for i, item in ipairs(adminRows()) do
        local key = "adm_" .. item.id
        byKey[key] = item
        table.insert(rows, {
            key = key,
            icon = item.icon,
            iconColor = "accent",
            cells = {name = T("mp_admin_" .. item.id), value = {text = shorten(item.value, 50), color = item.color},
                     state = {text = T("mp_readOnly"), color = "faint"}},
            sort = {name = i, value = item.value},
        })
    end
    local mods, dlcs = 0, 0
    if FOIntegrations ~= nil and FOIntegrations.counts ~= nil then
        mods, dlcs = FOIntegrations.counts()
    end
    return {
        kpis = {
            {label = T("mp_kpiOnline"), value = tostring(FOPlayers.countOnline()), sub = F.isMultiplayer() and T("mp_kpiOnlineSub")
                 or T("mp_singlePlayer"), icon = "people"},
            {label = T("mp_admin_speed"), value = timeScaleText() or "-", sub = T("mp_kpiSpeedSub"), color = "info", icon = "refresh"},
            {label = T("mp_admin_mods"), value = tostring(mods), sub = T("mp_kpiModsSub", dlcs), color = "accent", icon = "box"},
            {label = T("mp_kpiFarms"), value = tostring(#FOPlayers.getFarms()), sub = T("mp_kpiFarmsSub"), icon = "flag"},
        },
        columns = {
            {key = "name", title = T("mp_colInfo"), w = 260},
            {key = "value", title = T("mp_colValue")},
            {key = "state", title = "", w = 130},
        },
        rows = rows,
        sort = {key = "name"},
        empty = T("mp_noAdminData"),
        summary = {title = T("tab_multiplayer_admin"), icon = "lock", notes = T("mp_adminNoteRead")},
        detail = function(row)
            local item = byKey[row.key]
            if item == nil then
                return nil
            end
            local actions = {}
            if item.link ~= nil then
                table.insert(actions, {text = T("ui_open"), run = function(_, c) c.open(item.link[1], item.link[2]) end})
            end
            return {title = T("mp_admin_" .. item.id), sub = T("tab_multiplayer_admin"), icon = item.icon, badge = {text = shorten(item.value, 24),
                    color = item.color}, lines = item.lines, notes = T("mp_admin_" .. item.id .. "_desc"), actions = actions}
        end,
    }
end

FarmOps.registerModule({
    id = "multiplayer",
    tabs = {
        {id = "players", build = buildPlayers, noFarmNeeded = true},
        {id = "farms", build = buildFarms, noFarmNeeded = true},
        {id = "tasks", build = buildTasks},
        {id = "activity", build = buildActivity, noFarmNeeded = true},
        {id = "roles", build = buildRoles, noFarmNeeded = true},
        {id = "admin", build = buildAdmin, noFarmNeeded = true},
    },
})
