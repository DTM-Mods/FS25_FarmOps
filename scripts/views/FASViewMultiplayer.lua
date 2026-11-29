-- FASViewMultiplayer: the Multiplayer module.
--   players   everybody online: name, farm, admin / farm manager, what they drive, how far away
--   farms     every farm: colour, players online, owned fields and area, machines, balance
--   tasks     the farm's shared task board (FASShared): add, done / undo, assign to me, delete; filter open/done/all
--   activity  who joined / left / changed farm this session (FASPlayers) and the farm's activity log (FASHistory)
-- Data: FASPlayers (scripts/data/FASPlayers.lua), FASShared (tasks), FASHistory (activity), FASFields (field names).
-- In single player the players tab shows the player alone; the tasks work the same (saved with the savegame).

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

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
    local info = FASFields ~= nil and FASFields.byId ~= nil and FASFields.byId(fieldId) or nil
    if info ~= nil then
        return FASFields.displayName(info)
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
    if FASShared == nil or name == nil then
        return list
    end
    for _, task in ipairs(FASShared.getTasks()) do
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
    local users = FASPlayers.getUsers()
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
            {label = T("mp_kpiOnline"), value = tostring(FASPlayers.countOnline()),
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
        detail = function(row) return playerDetail(FASPlayers.getUser(row.key)) end,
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
    local farms = FASPlayers.getFarms()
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
            {label = T("mp_kpiOnline"), value = tostring(FASPlayers.countOnline()), sub = T("mp_kpiOnlineSub"), icon = "people"},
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
        detail = function(row) return farmDetail(FASPlayers.getFarm(row.key), ownedTotal) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- tasks (FASShared task board: {id, text, fieldId, assignee, done, author, created, due})
---------------------------------------------------------------------------------------------------------------------

local function findTask(farmId, id)
    for _, task in ipairs(FASShared.getTasks(farmId)) do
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
    if not FASShared.request(record) then
        ctx.toast(T("ui_notAllowed"), "bad")
        return false
    end
    if F.isMultiplayer() and not F.isServer() then
        ctx.toast(T("ui_sent"), "good")
    end
    return true
end

local function addTask(ctx, fieldId)
    if #FASShared.getTasks(ctx.farmId) >= FASShared.MAX_TASKS then
        ctx.toast(T("mp_taskBoardFull", FASShared.MAX_TASKS), "warn")
        return false
    end
    local prompt = fieldId ~= nil and T("mp_taskAskField", fieldName(fieldId)) or T("mp_taskAsk")
    ctx.askText(prompt, "", function(text)
        text = trim(text)
        if text == "" then
            ctx.toast(T("mp_taskEmpty"), "warn")
            return false
        end
        local ok = sendTask(ctx, {op = "add", text = text, fieldId = fieldId, author = FASShared.getOwnName(),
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
    local here = x ~= nil and FASFields ~= nil and FASFields.at ~= nil and FASFields.at(x, z) or nil
    local field = here ~= nil and here.field or nil
    if field ~= nil and field.isOwn and field.id ~= nil then
        table.insert(actions, {text = T("mp_taskAddHere", FASFields.displayName(field)), run = function(_, c)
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
            {label = T("mp_taskRoom"), value = T("mp_taskRoomValue", open + done, FASShared.MAX_TASKS)},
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
    local me = FASShared.getOwnName()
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
                return sendTask(c, {op = "update", id = id, assignee = mine and "" or FASShared.getOwnName()})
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
    local tasks = FASShared.getTasks(ctx.farmId)
    local me = FASShared.getOwnName()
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
    local events = FASPlayers.getSessionEvents()
    local history = FASHistory ~= nil and FASHistory.activity or {}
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
                cells = {when = FASHistory.formatStamp(e), what = sessionText(e), kind = {text = T(kind.text), color = kind.color}},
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
                cells = {when = FASHistory.formatStamp(e), what = e.text or "-", kind = {text = T("mp_kindFarmLog"), color = "accent"}},
                sort = {when = stampValue(e) + (n - i + 1) * 1e-9, what = F.lower(e.text or ""), kind = "~"},
            }
            byKey[key] = {history = e}
            table.insert(rows, row)
        end
    end
    local first = events[#events]
    return {
        kpis = {
            {label = T("mp_kpiOnline"), value = tostring(FASPlayers.countOnline()), sub = T("mp_kpiOnlineSub"), icon = "people"},
            {label = T("mp_kpiJoined"), value = tostring(joined), sub = T("mp_kpiSessionSub"), color = "good", icon = "plus"},
            {label = T("mp_kpiLeft"), value = tostring(left), sub = T("mp_kpiSessionSub"), color = left > 0 and "warn" or "faint", icon = "minus"},
            {label = T("mp_kpiFarmLog"), value = tostring(#history), sub = T("mp_kpiFarmLogSub"), icon = "clock"},
            {label = T("mp_kpiSince"), value = first ~= nil and FASHistory.formatStamp(first) or "-", sub = T("mp_kpiSinceSub"),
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
                if e.kind ~= "left" and FASPlayers.getUser(key) ~= nil then
                    table.insert(actions, {text = T("mp_showPlayer"), run = function(_, c) c.open("multiplayer", "players", key) end})
                end
                return {title = sessionText(e), sub = FASHistory.formatStamp(e), icon = kind.icon, iconColor = kind.color,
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
            return {title = shorten(e.text or "-", 40), sub = FASHistory.formatStamp(e), icon = e.icon or "info",
                    badge = {text = T("mp_kindFarmLog"), color = "accent"}, notes = (e.text or "") .. "\n\n" .. T("mp_farmLogNote"),
                    actions = actions}
        end,
        tabAction = {text = T("ui_filter", T("mp_actFilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #ACTIVITY_FILTERS + 1
            return true
        end},
    }
end

FarmAssist.registerModule({
    id = "multiplayer",
    tabs = {
        {id = "players", build = buildPlayers, noFarmNeeded = true},
        {id = "farms", build = buildFarms, noFarmNeeded = true},
        {id = "tasks", build = buildTasks},
        {id = "activity", build = buildActivity, noFarmNeeded = true},
    },
})
