-- FOViewHome: the Home module.
--   overview       the farm at a glance (balance, fields, animals, machines) and what needs you now
--   start          getting started: short guides in the order a new farm needs them, Enter opens the screen
--   todo           one list of everything waiting: alerts of every module and the most urgent field jobs
--   notifications  the notification center (FONotify): what popped up, read or not
--   activity       the farm's activity log (FOHistory): sowings, harvests and more, newest first
--   statistics     the farm over time: balance, loan, land, animals, machines now and N days ago (the server's daily
--                  "farmStats" log, FOPlayers), the game's own farm statistics (distance, hours, worked hectares, ...),
--                  and a line per server log other modules keep (FOServerLog, only when registered)
--   goals          the farm's own goals (FOReminders, shared through the server): progress from live data, the day it was
--                  reached (alert "goals"); add (type and crop picked in the detail), change target, delete
--   search         one search (ctx.askText) over fields, machines, goods, animal buildings, productions, contracts,
--                  players, crops, reminders, tasks and goals; "Open" goes to the row in its module
-- Game API: only g_gameSettings:getValue(GameSettings.SETTING.USE_MILES) for km / miles (UNV, the same pattern as
-- FarmOps.formatTemperature's Fahrenheit switch); everything else through the readers (their headers list what they
-- use). Farm statistics: FOPlayers.getFarmStats (savegame names, in-memory layout unverified). Server logs of other
-- modules: entry fields as their headers describe (money "a", harvest "liters" / "byproduct").

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local CATEGORIES = {"all", "fields", "animals", "production", "storage", "machines", "contracts", "market"}

local function severityBadge(severity)
    if severity >= FOData.SEVERITY_CRITICAL then
        return {text = T("home_critical"), color = "bad"}
    elseif severity >= FOData.SEVERITY_WARN then
        return {text = T("home_warning"), color = "warn"}
    end
    return {text = T("home_info"), color = "info"}
end

local function moduleName(id)
    if id ~= nil and FarmOps.getModule(id) ~= nil then
        return FarmOps.moduleTitle(FarmOps.getModule(id))
    end
    return id ~= nil and tostring(id) or ""
end

local function goAction(item)
    if item.module == nil then
        return nil
    end
    return {text = T("home_goThere"), run = function(_, c)
        local rowKey = item.rowKey
        if type(rowKey) == "string" and tonumber(rowKey) ~= nil and item.module == "fields" then
            rowKey = tonumber(rowKey)
        end
        c.open(item.module, item.tab, rowKey)
    end}
end

local function alertDetail(alert)
    local actions = {}
    local go = goAction(alert)
    if go ~= nil then
        table.insert(actions, go)
    end
    return {title = alert.title, sub = moduleName(alert.module or alert.category), icon = alert.icon or FOData.severityIcon(alert.severity),
            iconColor = FOData.severityColor(alert.severity), badge = severityBadge(alert.severity),
            notes = alert.text, actions = actions}
end

---------------------------------------------------------------------------------------------------------------------
-- overview
---------------------------------------------------------------------------------------------------------------------

local function farmSummary(ctx)
    local farm = F.getFarm()
    local now = F.now()
    local own = FOFields.getOwn()
    local ha = 0
    for _, info in ipairs(own) do
        ha = ha + info.areaHa
    end
    local lines = {
        {label = T("home_date"), value = F.formatNow(now)},
        {label = T("home_year"), value = T("ui_yearSeason", now.year, F.seasonName(now.period))},
        {label = T("hud_balance"), value = F.formatMoney(F.getBalance()), color = "accent"},
    }
    if farm ~= nil and farm.loan ~= nil then
        table.insert(lines, {label = T("home_loan"), value = F.formatMoney(farm.loan), color = farm.loan > 0 and "warn" or "good"})
    end
    table.insert(lines, {label = T("fld_kpiFields"), value = T("home_fieldsArea", #own, F.formatArea(ha, 1))})
    if FOEconomy ~= nil and FOEconomy.getSummary ~= nil then
        local summary = FOEconomy.getSummary() or {}
        if summary.incomeToday ~= nil then
            table.insert(lines, {label = T("home_incomeToday"), value = F.formatSignedMoney(summary.incomeToday), color = "good"})
        end
        if summary.expensesToday ~= nil then
            table.insert(lines, {label = T("home_expensesToday"), value = F.formatSignedMoney(summary.expensesToday), color = "bad"})
        end
    end
    if FOPF.isActive() then
        table.insert(lines, {label = T("home_pf"), value = T("ui_on"), color = "info"})
    end
    return {title = farm ~= nil and farm.name or T("ui_noFarmShort"), sub = T("home_summarySub"), icon = "home",
            lines = lines, notes = T("home_allGood"),
            actions = {{text = T("module_work"), run = function(_, c) c.open("work", "list") end},
                       {text = T("module_plan"), run = function(_, c) c.open("plan", "plan") end}}}
end

local function buildOverview(ctx)
    local own = FOFields.getOwn()
    local ha, ready = 0, 0
    for _, info in ipairs(own) do
        ha = ha + info.areaHa
        if info.growthKind == "ready" or info.growthKind == "prepare" then
            ready = ready + 1
        end
    end
    local alerts = FOData.getAlerts()
    local warnings = 0
    for _, alert in ipairs(alerts) do
        if alert.severity >= FOData.SEVERITY_WARN then
            warnings = warnings + 1
        end
    end
    local balanceSub = T("home_balanceSub")
    if FOEconomy ~= nil and FOEconomy.getSummary ~= nil then
        local summary = FOEconomy.getSummary() or {}
        if summary.incomeToday ~= nil and summary.expensesToday ~= nil then
            balanceSub = T("home_today", F.formatSignedMoney(summary.incomeToday + summary.expensesToday))
        end
    end
    local kpis = {
        {label = T("hud_balance"), value = F.formatMoney(F.getBalance()), sub = balanceSub, icon = "coins"},
        {label = T("fld_kpiFields"), value = tostring(#own), sub = T("home_fieldsSub", F.formatArea(ha, 1), ready), color = "good", icon = "field"},
    }
    if FOAnimals ~= nil and FOAnimals.getBarns ~= nil then
        local animals, barns = 0, 0
        for _, barn in ipairs(FOAnimals.getBarns() or {}) do
            barns = barns + 1
            animals = animals + (barn.count or barn.numAnimals or 0)
        end
        table.insert(kpis, {label = T("module_animals"), value = tostring(animals), sub = T("home_animalsSub", barns), color = "info", icon = "animal"})
    end
    if FOFleet ~= nil and FOFleet.getAll ~= nil then
        local fleet = FOFleet.getAll() or {}
        local helpers = 0
        for _, machine in ipairs(fleet) do
            if machine.isAIActive or machine.ai then
                helpers = helpers + 1
            end
        end
        table.insert(kpis, {label = T("module_machines"), value = tostring(#fleet), sub = T("home_machinesSub", helpers), color = "accent", icon = "tractor"})
    end
    -- Farm health (Reports): takes the last tile; the number of warnings goes into its second line (the list below
    -- shows them). open = the tab the tile stands for (reports/health), for when tiles can be clicked.
    local health = FOReports ~= nil and FOReports.getHealth ~= nil and FOReports.getHealth() or nil
    if health ~= nil and health.score ~= nil then
        local trend = FOReports.getHealthTrend ~= nil and FOReports.getHealthTrend(7) or nil
        local trendText = trend ~= nil and T("rep_homeTrend", (trend >= 0 and "+" or "-") .. F.formatNumber(math.abs(trend), 0)) or T("rep_homeNoTrend")
        table.insert(kpis, {label = T("rep_homeHealth"), value = T("rep_scoreValue", health.score),
                            sub = trendText .. "  ·  " .. T("rep_homeWarnings", warnings), color = F.levelColor(health.score / 100),
                            icon = "heart", progress = health.score / 100, open = {module = "reports", tab = "health"}})
    else
        table.insert(kpis, {label = T("home_alerts"), value = tostring(warnings), sub = T("home_alertsSub"),
                            color = warnings > 0 and "warn" or "good", icon = "bell"})
    end
    local rows = {}
    local byKey = {}
    for i, alert in ipairs(alerts) do
        if i > 40 then
            break
        end
        byKey[alert.key] = alert
        table.insert(rows, {
            key = alert.key,
            icon = alert.icon or FOData.severityIcon(alert.severity),
            iconColor = FOData.severityColor(alert.severity),
            cells = {severity = severityBadge(alert.severity), area = moduleName(alert.module or alert.category),
                     title = alert.title, text = {text = alert.text or "", color = "dim"}},
            sort = {severity = -alert.severity, area = alert.category},
        })
    end
    return {
        kpis = kpis,
        columns = {
            {key = "severity", title = T("home_colPriority"), w = 120, kind = "badge"},
            {key = "area", title = T("home_colArea"), w = 130},
            {key = "title", title = T("home_colWhat"), w = 330},
            {key = "text", title = T("ui_details")},
        },
        rows = rows,
        sort = {key = "severity"},
        empty = T("home_nothingUrgent"),
        detail = function(row) return byKey[row.key] ~= nil and alertDetail(byKey[row.key]) or nil end,
        summary = farmSummary(ctx),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- todo
---------------------------------------------------------------------------------------------------------------------

local function buildTodo(ctx)
    local state = ctx.state
    state.category = state.category or 1
    local category = CATEGORIES[state.category]
    local items = {}
    local seen = {}
    for _, alert in ipairs(FOData.getAlerts()) do
        table.insert(items, {key = "a_" .. alert.key, severity = alert.severity, category = alert.category, title = alert.title,
                             text = alert.text, module = alert.module, tab = alert.tab, rowKey = alert.rowKey, icon = alert.icon,
                             order = alert.severity * 100})
        if alert.rowKey ~= nil then
            seen[tostring(alert.rowKey)] = true
        end
    end
    if FOViewWork ~= nil then
        for i, job in ipairs(FOViewWork.getJobs()) do
            if i > 25 then
                break
            end
            if not seen[job.key] then
                local severity = job.priority >= 80 and FOData.SEVERITY_WARN or FOData.SEVERITY_INFO
                table.insert(items, {key = "j_" .. job.key, severity = severity, category = "fields",
                    title = FOFields.needText(job.need) .. ": " .. FOFields.displayName(job.info),
                    text = FOFields.needWhy(job.info, job.need), module = "work", tab = "list", rowKey = job.key,
                    icon = FOFields.WORK_ICON[job.need.key] or "work", order = severity * 100 + job.priority / 10})
            end
        end
    end
    local rows = {}
    local byKey = {}
    local counts = {}
    for _, item in ipairs(items) do
        counts[item.category] = (counts[item.category] or 0) + 1
        if category == "all" or item.category == category then
            byKey[item.key] = item
            table.insert(rows, {
                key = item.key,
                icon = item.icon or FOData.severityIcon(item.severity),
                iconColor = FOData.severityColor(item.severity),
                cells = {severity = severityBadge(item.severity), area = moduleName(item.module or item.category),
                         title = item.title, text = {text = item.text or "", color = "dim"}},
                sort = {severity = -item.order, area = item.category},
            })
        end
    end
    local kpis = {{label = T("home_todoAll"), value = tostring(#items), sub = T("home_todoAllSub"), icon = "check"}}
    for _, id in ipairs({"fields", "animals", "machines", "production"}) do
        table.insert(kpis, {label = moduleName(id), value = tostring(counts[id] or 0), sub = T("home_todoItems"),
                            color = (counts[id] or 0) > 0 and "warn" or "good", icon = FarmOps.MODULE_ICON[id]})
    end
    return {
        kpis = kpis,
        columns = {
            {key = "severity", title = T("home_colPriority"), w = 120, kind = "badge"},
            {key = "area", title = T("home_colArea"), w = 130},
            {key = "title", title = T("home_colWhat"), w = 330},
            {key = "text", title = T("ui_details")},
        },
        rows = rows,
        sort = {key = "severity"},
        empty = T("home_nothingTodo"),
        detail = function(row)
            local item = byKey[row.key]
            return item ~= nil and alertDetail(item) or nil
        end,
        tabAction = {text = T("ui_filter", category == "all" and T("ui_all") or moduleName(category)), run = function(c)
            c.state.category = c.state.category % #CATEGORIES + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- notifications
---------------------------------------------------------------------------------------------------------------------

local function buildNotifications(ctx)
    local rows = {}
    local byKey = {}
    local unread = 0
    for i, entry in ipairs(FONotify.list) do
        local key = "n" .. i .. "_" .. tostring(entry.key)
        byKey[key] = entry
        if not entry.read then
            unread = unread + 1
        end
        table.insert(rows, {
            key = key,
            icon = entry.icon or FOData.severityIcon(entry.severity),
            iconColor = FOData.severityColor(entry.severity),
            dim = entry.read,
            cells = {when = FOHistory.formatStamp(entry.stamp), severity = severityBadge(entry.severity),
                     title = {text = entry.title or "", color = entry.read and "dim" or "text"},
                     state = entry.read and {text = T("home_read"), color = "faint"} or {text = T("home_new"), color = "accent"}},
            sort = {when = i},
        })
    end
    -- seen now: the bell clears
    FONotify.markAllRead()
    return {
        live = false,
        kpis = {
            {label = T("home_notifications"), value = tostring(#FONotify.list), sub = T("home_notificationsSub"), icon = "bell"},
            {label = T("home_unread"), value = tostring(unread), sub = T("home_unreadSub"), color = unread > 0 and "accent" or "good", icon = "eye"},
        },
        columns = {
            {key = "when", title = T("home_colWhen"), w = 210},
            {key = "severity", title = T("home_colPriority"), w = 120, kind = "badge"},
            {key = "title", title = T("home_colWhat")},
            {key = "state", title = "", w = 90, kind = "badge"},
        },
        rows = rows,
        sort = {key = "when"},
        empty = T("home_noNotifications"),
        detail = function(row)
            local entry = byKey[row.key]
            return entry ~= nil and alertDetail(entry) or nil
        end,
        tabAction = #FONotify.list > 0 and {text = T("home_clear"), run = function(c)
            c.confirm(T("home_clearConfirm"), function()
                FONotify.clear()
                return true
            end)
            return false
        end} or nil,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- activity
---------------------------------------------------------------------------------------------------------------------

local function buildActivity(ctx)
    local rows = {}
    local byKey = {}
    for i, entry in ipairs(FOHistory.activity) do
        local key = "act" .. i
        byKey[key] = entry
        table.insert(rows, {key = key, icon = entry.icon or "info",
                            cells = {when = FOHistory.formatStamp(entry), text = entry.text or ""},
                            sort = {when = i}})
    end
    return {
        kpis = {
            {label = T("home_activity"), value = tostring(#FOHistory.activity), sub = T("home_activitySub"), icon = "clock"},
        },
        columns = {
            {key = "when", title = T("home_colWhen"), w = 230},
            {key = "text", title = T("home_colWhat")},
        },
        rows = rows,
        sort = {key = "when"},
        empty = T("home_noActivity"),
        detail = function(row)
            local entry = byKey[row.key]
            if entry == nil then
                return nil
            end
            local actions = {}
            local go = goAction(entry)
            if go ~= nil then
                table.insert(actions, go)
            end
            return {title = entry.text, sub = FOHistory.formatStamp(entry), icon = entry.icon or "info", actions = actions,
                    notes = T("home_activityNote")}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- Shared bits of the new tabs
---------------------------------------------------------------------------------------------------------------------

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

-- "1.5m", "250k", "1,500,000", "2,5" -> number (nil when it isn't one)
local function parseAmount(text)
    text = string.lower(trim(text)):gsub("%s", "")
    local factor = 1
    local last = string.sub(text, -1)
    if last == "k" then
        factor, text = 1000, string.sub(text, 1, -2)
    elseif last == "m" then
        factor, text = 1000000, string.sub(text, 1, -2)
    end
    text = text:gsub("[^%d%.,%-]", "")
    text = text:gsub("[,%.](%d%d%d)", "%1"):gsub(",", ".")
    local value = tonumber(text)
    return value ~= nil and value * factor or nil
end

---------------------------------------------------------------------------------------------------------------------
-- statistics
---------------------------------------------------------------------------------------------------------------------

local STAT_WINDOWS = {7, 30, 0}

-- the rows from the farm numbers (FOPlayers.farmSnapshot + the daily log)
local FARM_STATS = {
    {id = "balance", icon = "coins", kind = "money"},
    {id = "loan", icon = "lock", kind = "money", lowerIsBetter = true},
    {id = "fields", icon = "field", kind = "count"},
    {id = "areaHa", icon = "field", kind = "area"},
    {id = "animals", icon = "animal", kind = "count"},
    {id = "machines", icon = "tractor", kind = "count"},
    {id = "machineValue", icon = "tractor", kind = "money"},
}
-- the game's farm statistics: how a value reads (minutes, km, liters, hectares, count) and the log field for its history
local GAME_STATS = {
    playTime = {kind = "minutes", icon = "clock", log = "playTime"},
    traveledDistance = {kind = "km", icon = "truck", log = "distance"},
    tractorDistance = {kind = "km", icon = "tractor"}, truckDistance = {kind = "km", icon = "truck"},
    carDistance = {kind = "km", icon = "truck"},
    fuelUsage = {kind = "liters", icon = "fuel"}, seedUsage = {kind = "liters", icon = "wheat"},
    sprayUsage = {kind = "liters", icon = "drop"},
    workedHectares = {kind = "area", icon = "work", log = "workedHa"}, cultivatedHectares = {kind = "area", icon = "work"},
    plowedHectares = {kind = "area", icon = "work"}, sownHectares = {kind = "area", icon = "plus"},
    sprayedHectares = {kind = "area", icon = "drop"}, threshedHectares = {kind = "area", icon = "wheat"},
    workedTime = {kind = "minutes", icon = "clock"}, baleCount = {kind = "count", icon = "bale"},
    wrappedBales = {kind = "count", icon = "bale"}, missionCount = {kind = "count", icon = "contract", log = "missions"},
    plantedTreeCount = {kind = "count", icon = "leaf"}, cutTreeCount = {kind = "count", icon = "leaf"},
    repairVehicleCount = {kind = "count", icon = "wrench"}, births = {kind = "count", icon = "animal"},
}
-- server logs of other modules (FOMoneyLog, FOHarvestLog, FOFleetLog, FOSnapshots): their module, and what to add up
-- (money: field "a" = amount; harvest: "liters" without by-products); others show as "Server log: <name>"
local KNOWN_LOGS = {
    money = {module = "economy", tab = "income", sum = "money"}, moneyMonths = {module = "economy", tab = "overview"},
    harvest = {module = "fields", tab = "history", sum = "liters"}, fleetDaily = {module = "machines", tab = "costs"},
    fleetEvents = {module = "machines", tab = "fleet"}, foAnimals = {module = "animals", tab = "barns"},
    foProduction = {module = "production", tab = "plants"}, foStorage = {module = "storage", tab = "goods"},
}

-- km (the game's statistics) in km or miles, as the game is set (GameSettings.SETTING.USE_MILES: UNV, like the
-- Fahrenheit switch FarmOps.formatTemperature reads)
local function formatKm(km)
    if g_gameSettings ~= nil and g_gameSettings.getValue ~= nil and GameSettings ~= nil and GameSettings.SETTING ~= nil
        and GameSettings.SETTING.USE_MILES ~= nil and g_gameSettings:getValue(GameSettings.SETTING.USE_MILES) then
        return T("home_unitMiles", F.formatNumber(km * 0.621371, 1))
    end
    return T("home_unitKm", F.formatNumber(km, 1))
end

local function formatStat(kind, value)
    if value == nil then
        return "-"
    elseif kind == "money" then
        return F.formatMoney(value)
    elseif kind == "area" then
        return F.formatArea(value, 1)
    elseif kind == "minutes" then
        return F.formatHours(value / 60)
    elseif kind == "km" then
        return formatKm(value)
    elseif kind == "liters" then
        return F.formatVolumeShort(value)
    end
    return F.formatNumber(value, 0)
end

local function formatChange(kind, delta, lowerIsBetter)
    if delta == nil then
        return {text = "-", color = "faint"}
    end
    if math.abs(delta) < 0.005 then
        return {text = "±0", color = "faint"}
    end
    local text = formatStat(kind, math.abs(delta))
    local good = delta > 0
    if lowerIsBetter then
        good = not good
    end
    return {text = (delta > 0 and "+" or "-") .. text, color = good and "good" or "bad"}
end

local function statsLog(farmId)
    if FOServerLog == nil or FOServerLog.get == nil or FOPlayers == nil or FOPlayers.STATS_LOG == nil then
        return {}
    end
    return FOServerLog.get(FOPlayers.STATS_LOG, farmId) or {}
end

-- the newest log entry on or before a day (window 0 = the first entry); when the history is shorter than the window,
-- the first entry and false (= "since the first day"); nil when there is none
local function entryBefore(log, day, window)
    if #log == 0 then
        return nil
    end
    if window == 0 then
        return log[1], false
    end
    local found = nil
    for _, e in ipairs(log) do
        if (tonumber(e.day) or 0) <= day then
            found = e
        end
    end
    if found == nil then
        return log[1], false
    end
    return found, true
end

local function historyChart(title, log, field, today)
    local bars = {}
    local first = math.max(1, #log - 11)
    for i = first, #log do
        local e = log[i]
        local value = tonumber(e[field])
        if value ~= nil then
            local ago = today - (tonumber(e.day) or today)
            table.insert(bars, {value = value, label = ago == 0 and T("home_statToday") or T("home_statDaysAgo", ago), color = "accent"})
        end
    end
    if #bars < 2 then
        return nil
    end
    return {title = title, bars = bars}
end

local function windowText(window)
    return window == 0 and T("home_statSinceStart") or T("home_statOverDays", window)
end

local function buildStatistics(ctx)
    local state = ctx.state
    state.window = state.window or 1
    if STAT_WINDOWS[state.window] == nil then
        state.window = 1
    end
    local window = STAT_WINDOWS[state.window]
    local farmId = ctx.farmId
    local today = F.now().monotonicDay
    local snapshot = FOPlayers.farmSnapshot(farmId) or {}
    local log = statsLog(farmId)
    local past, exact = entryBefore(log, today - window, window)
    local compareText = exact and windowText(window) or T("home_statSinceStart")
    local rows, byKey = {}, {}
    local function add(row, info)
        table.insert(rows, row)
        byKey[row.key] = info
    end
    local order = 0
    for _, s in ipairs(FARM_STATS) do
        order = order + 1
        local now = tonumber(snapshot[s.id])
        local before = past ~= nil and tonumber(past[s.id]) or nil
        local delta = now ~= nil and before ~= nil and now - before or nil
        add({key = "farm_" .. s.id, icon = s.icon, iconColor = "accent",
             cells = {kind = {text = T("home_statFarm"), color = "accent"}, stat = T("home_stat_" .. s.id), now = formatStat(s.kind, now),
                      change = formatChange(s.kind, delta, s.lowerIsBetter), per = past ~= nil and compareText or {text = T("home_statNoLog"), color = "faint"}},
             sort = {kind = 0, stat = order, now = now or 0, change = delta or 0}},
            {kind = "farm", stat = s, now = now, before = before, delta = delta, field = s.id})
    end
    local gameStats = FOPlayers.getFarmStats(farmId)
    local names = {}
    for _, name in ipairs(FOPlayers.STATS) do
        table.insert(names, name)
    end
    table.insert(names, "births")
    for _, name in ipairs(names) do
        local value = gameStats[name]
        local def = GAME_STATS[name]
        if value ~= nil and def ~= nil then
            order = order + 1
            local delta, per
            local before = def.log ~= nil and past ~= nil and tonumber(past[def.log]) or nil
            if before ~= nil then
                delta, per = value.total - before, compareText
            elseif value.session ~= nil then
                delta, per = value.session, T("home_statSession")
            end
            add({key = "game_" .. name, icon = def.icon, iconColor = "info",
                 cells = {kind = {text = T("home_statGame"), color = "info"}, stat = T("home_stat_" .. name), now = formatStat(def.kind, value.total),
                          change = formatChange(def.kind, delta), per = per or {text = "-", color = "faint"}},
                 sort = {kind = 1, stat = order, now = value.total, change = delta or 0}},
                {kind = "game", def = def, name = name, value = value, delta = delta, field = def.log})
        end
    end
    -- server logs other modules keep
    local logNames = {}
    if FOServerLog ~= nil and type(FOServerLog.defs) == "table" then
        for name in pairs(FOServerLog.defs) do
            if name ~= FOPlayers.STATS_LOG then
                table.insert(logNames, name)
            end
        end
    end
    table.sort(logNames)
    for _, name in ipairs(logNames) do
        local entries = FOServerLog.get(name, farmId) or {}
        local known = KNOWN_LOGS[name]
        local inWindow, sum = 0, 0
        for _, e in ipairs(entries) do
            if window == 0 or (tonumber(e.day) or 0) > today - window then
                inWindow = inWindow + 1
                if known ~= nil and known.sum == "money" then
                    sum = sum + (tonumber(e.a) or tonumber(e.amount) or 0)
                elseif known ~= nil and known.sum == "liters" and e.byproduct ~= true then
                    sum = sum + (tonumber(e.liters) or 0)
                end
            end
        end
        order = order + 1
        local title = known ~= nil and T("home_log_" .. name) or T("home_logOther", name)
        local sumKind = known ~= nil and known.sum or nil
        local change = T("home_logEntries", inWindow)
        if sumKind == "money" then
            change = formatChange("money", sum)
        elseif sumKind == "liters" then
            change = {text = F.formatVolumeShort(sum), color = sum > 0 and "good" or "faint"}
        end
        add({key = "log_" .. name, icon = "clock", iconColor = "dim",
             cells = {kind = {text = T("home_statLog"), color = "violet"}, stat = title, now = T("home_logEntries", #entries),
                      change = change, per = windowText(window)},
             sort = {kind = 2, stat = order, now = #entries, change = sumKind ~= nil and sum or inWindow}},
            {kind = "log", name = name, title = title, entries = entries, inWindow = inWindow, sum = sum, sumKind = sumKind, known = known})
    end
    local days = #log
    local playTime = gameStats.playTime ~= nil and gameStats.playTime.total or nil
    local balanceBefore = past ~= nil and tonumber(past.balance) or nil
    return {
        kpis = {
            {label = T("hud_balance"), value = F.formatMoney(snapshot.balance or F.getBalance()),
             sub = balanceBefore ~= nil and T("home_statKpiChange", F.formatSignedMoney((snapshot.balance or 0) - balanceBefore), compareText)
                 or T("home_statNoLog"), icon = "coins"},
            {label = T("home_stat_areaHa"), value = F.formatArea(snapshot.areaHa or 0, 1), sub = T("home_statKpiFields", snapshot.fields or 0),
             color = "good", icon = "field"},
            {label = T("module_animals"), value = tostring(snapshot.animals or 0), sub = T("home_statKpiAnimals"), color = "info", icon = "animal"},
            {label = T("module_machines"), value = tostring(snapshot.machines or 0), sub = F.formatMoney(snapshot.machineValue or 0),
             color = "accent", icon = "tractor"},
            {label = T("home_stat_playTime"), value = playTime ~= nil and F.formatHours(playTime / 60) or "-",
             sub = T("home_statKpiDays", days), icon = "clock"},
        },
        columns = {
            {key = "kind", title = T("home_colSource"), w = 120, kind = "badge"},
            {key = "stat", title = T("home_colStat")},
            {key = "now", title = T("home_colNow"), w = 150, align = "right"},
            {key = "change", title = T("home_colChange"), w = 150, align = "right"},
            {key = "per", title = T("home_colPeriod"), w = 170},
        },
        rows = rows,
        sort = {key = "kind"},
        empty = T("home_statNone"),
        summary = {title = T("tab_home_statistics"), icon = "up", notes = T("home_statNote")},
        detail = function(row)
            local info = byKey[row.key]
            if info == nil then
                return nil
            end
            if info.kind == "farm" then
                local s = info.stat
                return {title = T("home_stat_" .. s.id), sub = T("home_statFarm"), icon = s.icon, iconColor = "accent",
                        lines = {{label = T("home_colNow"), value = formatStat(s.kind, info.now), color = "accent"},
                                 {label = compareText, value = formatStat(s.kind, info.before)},
                                 {label = T("home_colChange"), value = formatChange(s.kind, info.delta, s.lowerIsBetter).text,
                                  color = formatChange(s.kind, info.delta, s.lowerIsBetter).color},
                                 {label = T("home_statDaysLogged"), value = tostring(days)}},
                        chart = historyChart(T("home_statHistory"), log, info.field, today),
                        notes = days == 0 and T("home_statNoLogNote") or nil}
            elseif info.kind == "game" then
                local lines = {{label = T("home_statTotal"), value = formatStat(info.def.kind, info.value.total), color = "info"}}
                if info.value.session ~= nil then
                    table.insert(lines, {label = T("home_statSession"), value = formatStat(info.def.kind, info.value.session)})
                end
                return {title = T("home_stat_" .. info.name), sub = T("home_statGame"), icon = info.def.icon, iconColor = "info", lines = lines,
                        chart = info.field ~= nil and historyChart(T("home_statHistory"), log, info.field, today) or nil,
                        notes = info.field == nil and T("home_statGameNote") or nil}
            end
            local first, last = info.entries[1], info.entries[#info.entries]
            local lines = {{label = T("home_statTotal"), value = T("home_logEntries", #info.entries)},
                           {label = windowText(window), value = T("home_logEntries", info.inWindow)}}
            if info.sumKind == "money" then
                table.insert(lines, {label = T("home_logAmount"), value = F.formatSignedMoney(info.sum), color = info.sum >= 0 and "good" or "bad"})
            elseif info.sumKind == "liters" then
                table.insert(lines, {label = T("home_logLiters"), value = F.formatVolume(info.sum), color = "good"})
            end
            if first ~= nil then
                table.insert(lines, {label = T("home_logFirst"), value = T("home_statDaysAgo", today - (tonumber(first.day) or today))})
                table.insert(lines, {label = T("home_logLast"), value = T("home_statDaysAgo", today - (tonumber(last.day) or today))})
            end
            local actions = {}
            if info.known ~= nil then
                local known = info.known
                table.insert(actions, {text = T("ui_open"), run = function(_, c) c.open(known.module, known.tab) end})
            end
            return {title = info.title, sub = T("home_statLog"), icon = "clock", lines = lines, notes = T("home_logNote"), actions = actions}
        end,
        tabAction = {text = T("home_statWindow", windowText(window)), run = function(c)
            c.state.window = c.state.window % #STAT_WINDOWS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- goals
---------------------------------------------------------------------------------------------------------------------

local GOAL_MODULE = {balance = {"economy", "overview"}, netWorth = {"economy", "assets"}, area = {"fields", "list"},
                     fields = {"fields", "list"}, animals = {"animals", "barns"}, machines = {"machines", "fleet"},
                     loanFree = {"economy", "loan"}, harvest = {"fields", "history"}, stock = {"storage", "goods"}}

-- fill types a harvest / stock goal can name: the crops, then what the farm stores
local function goalGoods()
    local list, seen = {}, {}
    for _, crop in ipairs(FOCrops.getAll()) do
        local name = F.getFillTypeName(crop.fillTypeIndex)
        if name ~= nil and not seen[name] and not crop.isCatchCrop then
            seen[name] = true
            table.insert(list, {name = name, title = crop.title})
        end
    end
    if FOStorage ~= nil and FOStorage.getGoods ~= nil then
        for _, good in ipairs(FOStorage.getGoods() or {}) do
            local name = F.getFillTypeName(good.fillTypeIndex or tonumber(good.key))
            if name ~= nil and not seen[name] then
                seen[name] = true
                table.insert(list, {name = name, title = good.title or F.getFillTypeTitle(good.fillTypeIndex)})
            end
        end
    end
    return list
end

local function needsGood(goalType)
    return goalType == "harvest" or goalType == "stock"
end

-- a suggested target: a bit more than now
local function suggestTarget(goalType, good, snapshot)
    local now = FOReminders.currentValue(goalType, {crop = good ~= nil and good.name or nil, created = F.now().monotonicDay}, snapshot,
        F.getFarmId()) or 0
    if goalType == "harvest" then
        return 100000
    end
    local target = math.max(now * 1.5, now + 1)
    if goalType == "balance" or goalType == "netWorth" then
        return math.ceil(target / 50000) * 50000
    elseif goalType == "area" then
        return math.ceil(target / 5) * 5
    elseif goalType == "stock" then
        return math.ceil(target / 10000) * 10000
    end
    return math.ceil(target)
end

local function newGoalChoice(ctx)
    local state = ctx.state
    state.goalType = state.goalType or 1
    if FOReminders.GOAL_TYPES[state.goalType] == nil then
        state.goalType = 1
    end
    local goalType = FOReminders.GOAL_TYPES[state.goalType]
    local goods = goalGoods()
    state.goalGood = state.goalGood or 1
    if goods[state.goalGood] == nil then
        state.goalGood = 1
    end
    return goalType, needsGood(goalType) and goods[state.goalGood] or nil, goods
end

local function addGoal(ctx)
    local goalType, good = newGoalChoice(ctx)
    if needsGood(goalType) and good == nil then
        ctx.toast(T("home_goalNoGood"), "warn")
        return false
    end
    local data = {type = goalType, crop = good ~= nil and good.name or nil, author = FOShared.getOwnName()}
    if goalType == "loanFree" then
        if not FOReminders.addGoal(data) then
            ctx.toast(T("ui_notAllowed"), "bad")
            return false
        end
        ctx.toast(T("home_goalAdded"), "good")
        return true
    end
    local snapshot = FOPlayers.farmSnapshot(ctx.farmId)
    local default = F.formatNumber(suggestTarget(goalType, good, snapshot), 0)
    ctx.askText(T("home_goalAsk", T("home_goalType_" .. goalType)), default, function(text)
        local target = parseAmount(text)
        if target == nil or target <= 0 then
            ctx.toast(T("home_goalBadNumber"), "warn")
            return false
        end
        data.target = target
        if not FOReminders.addGoal(data) then
            ctx.toast(T("ui_notAllowed"), "bad")
            return false
        end
        ctx.toast(F.isMultiplayer() and not F.isServer() and T("ui_sent") or T("home_goalAdded"), "good")
        return true
    end)
    return false
end

local function newGoalDetail(ctx, counts)
    local goalType, good, goods = newGoalChoice(ctx)
    local lines = {
        {label = T("home_goalTypeLabel"), value = T("home_goalType_" .. goalType), color = "accent"},
    }
    if needsGood(goalType) then
        table.insert(lines, {label = T("home_goalGood"), value = good ~= nil and good.title or "-", color = "info"})
    end
    table.insert(lines, {label = T("home_goalOpen"), value = tostring(counts.open), color = counts.open > 0 and "info" or "faint"})
    table.insert(lines, {label = T("home_goalReachedCount"), value = tostring(counts.reached), color = counts.reached > 0 and "good" or "faint"})
    table.insert(lines, {label = T("home_goalRoom"), value = T("home_goalRoomValue", counts.total, FOReminders.MAX_GOALS)})
    return {
        title = T("home_goalNew"),
        sub = T("home_goalNewSub"),
        icon = "plus",
        iconColor = "accent",
        lines = lines,
        notes = T("home_goalTypeNote_" .. goalType),
        actions = {
            {text = T("home_goalAdd"), run = function(_, c) return addGoal(c) end},
            {text = T("home_goalNextType"), run = function(_, c)
                c.state.goalType = (c.state.goalType or 1) % #FOReminders.GOAL_TYPES + 1
                return true
            end},
            {text = T("home_goalNextGood"), enabled = needsGood(goalType) and #goods > 1, run = function(_, c)
                c.state.goalGood = (c.state.goalGood or 1) % math.max(#goalGoods(), 1) + 1
                return true
            end},
        },
    }
end

local function goalBar(g)
    if g.fraction == nil then
        return {value = 0, text = T("ui_unknown"), color = "faint"}
    end
    return {value = g.fraction, text = F.formatPercent(g.fraction), color = g.reached and "good" or F.levelColor(g.fraction)}
end

local function goalBadge(g)
    if g.reached then
        return {text = T("home_goalReached"), color = "good"}
    elseif g.fraction == nil then
        return {text = T("home_goalNoData"), color = "faint"}
    end
    return {text = T("home_goalOpenState"), color = "info"}
end

local function goalDetail(g)
    if g == nil then
        return nil
    end
    local lines = {
        {label = T("home_goalTypeLabel"), value = T("home_goalType_" .. tostring(g.type))},
        {label = T("home_colNow"), value = g.nowText, color = "accent"},
        {label = T("home_goalTarget"), value = g.targetText},
        {label = T("home_goalProgress"), value = g.fraction ~= nil and F.formatPercent(g.fraction) or T("ui_unknown"),
         bar = g.fraction or 0, barColor = g.reached and "good" or "accent"},
    }
    local target = tonumber(g.target)
    if not g.reached and g.now ~= nil and target ~= nil and g.type ~= "loanFree" then
        table.insert(lines, {label = T("home_goalLeft"), value = FOReminders.formatGoalValue(g.type, math.max(target - g.now, 0))})
    end
    table.insert(lines, {label = T("home_goalBy"), value = tostring(g.author or "-")})
    local created = tonumber(g.created)
    if created ~= nil then
        table.insert(lines, {label = T("home_goalSince"), value = T("home_statDaysAgo", math.max(F.now().monotonicDay - created, 0))})
    end
    if FOReminders.doneText(g) ~= nil then
        table.insert(lines, {label = T("home_goalReachedOn"), value = FOReminders.doneText(g), color = "good"})
    end
    local gid = g.gid
    local link = GOAL_MODULE[g.type]
    local actions = {}
    if g.type ~= "loanFree" then
        table.insert(actions, {text = T("home_goalChange"), run = function(_, c)
            local current = FOReminders.getGoal(gid, c.farmId)
            if current == nil then
                return true
            end
            c.askText(T("home_goalAsk", T("home_goalType_" .. tostring(current.type))), F.formatNumber(tonumber(current.target) or 0, 0),
                function(text)
                    local value = parseAmount(text)
                    if value == nil or value <= 0 then
                        c.toast(T("home_goalBadNumber"), "warn")
                        return false
                    end
                    return FOReminders.setGoalTarget(current, value)
                end)
            return false
        end})
    end
    if link ~= nil then
        table.insert(actions, {text = T("ui_open"), run = function(_, c) c.open(link[1], link[2]) end})
    end
    table.insert(actions, {text = T("home_goalDelete"), run = function(_, c)
        c.confirm(T("home_goalDeleteConfirm", g.title), function()
            FOReminders.removeGoal(gid)
            return true
        end)
        return false
    end})
    return {
        title = g.title,
        sub = T("home_goalSub"),
        icon = FOReminders.GOAL_ICON[g.type] or "star",
        iconColor = g.reached and "good" or "accent",
        badge = goalBadge(g),
        lines = lines,
        notes = g.fraction == nil and T("home_goalNoDataNote") or nil,
        actions = actions,
    }
end

local function buildGoals(ctx)
    local goals = FOReminders.getGoals(ctx.farmId)
    local counts = {total = #goals, open = 0, reached = 0}
    local best = nil
    local rows = {{key = "new", icon = "plus", iconColor = "accent", cells = {goal = {text = T("home_goalNewRow"), color = "accent"}},
                   sort = {goal = "", progress = -1, now = -1, target = -1, state = -1}}}
    local byKey = {}
    for _, g in ipairs(goals) do
        byKey[g.key] = g
        if g.reached then
            counts.reached = counts.reached + 1
        else
            counts.open = counts.open + 1
            if g.fraction ~= nil and (best == nil or g.fraction > best.fraction) then
                best = g
            end
        end
        table.insert(rows, {
            key = g.key,
            icon = FOReminders.GOAL_ICON[g.type] or "star",
            iconColor = g.reached and "good" or "accent",
            dim = false,
            cells = {goal = shorten(g.title, 44), progress = goalBar(g), now = g.nowText, target = g.targetText, state = goalBadge(g)},
            sort = {goal = F.lower(g.title), progress = g.fraction or -0.5, now = g.now or 0, target = tonumber(g.target) or 0,
                    state = g.reached and 2 or (g.fraction == nil and 1 or 0)},
        })
    end
    return {
        live = true,
        kpis = {
            {label = T("home_goalKpiOpen"), value = tostring(counts.open), sub = T("home_goalKpiOpenSub"), color = "info", icon = "flag"},
            {label = T("home_goalKpiReached"), value = tostring(counts.reached), sub = T("home_goalKpiOf", counts.total), color = "good",
             icon = "star", progress = counts.total > 0 and counts.reached / counts.total or 0},
            {label = T("home_goalKpiClosest"), value = best ~= nil and F.formatPercent(best.fraction) or "-",
             sub = best ~= nil and shorten(best.title, 30) or T("home_goalKpiClosestNone"), color = "accent", icon = "up",
             progress = best ~= nil and best.fraction or nil},
        },
        columns = {
            {key = "goal", title = T("home_colGoal")},
            {key = "progress", title = T("home_goalProgress"), w = 200, kind = "bar"},
            {key = "now", title = T("home_colNow"), w = 140, align = "right"},
            {key = "target", title = T("home_goalTarget"), w = 140, align = "right"},
            {key = "state", title = T("cal_remState"), w = 130, kind = "badge"},
        },
        rows = rows,
        sort = {key = "state"},
        empty = T("home_goalNone"),
        summary = newGoalDetail(ctx, counts),
        detail = function(row, c)
            if row.key == "new" then
                return newGoalDetail(c, counts)
            end
            return goalDetail(byKey[row.key])
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- search
---------------------------------------------------------------------------------------------------------------------

local SEARCH_KIND = {
    field = {text = "home_kindField", color = "good", icon = "field"},
    machine = {text = "home_kindMachine", color = "accent", icon = "tractor"},
    good = {text = "home_kindGood", color = "info", icon = "silo"},
    barn = {text = "home_kindBarn", color = "rose", icon = "animal"},
    production = {text = "home_kindProduction", color = "violet", icon = "factory"},
    contract = {text = "home_kindContract", color = "warn", icon = "contract"},
    player = {text = "home_kindPlayer", color = "lime", icon = "user"},
    crop = {text = "home_kindCrop", color = "good", icon = "leaf"},
    reminder = {text = "home_kindReminder", color = "warn", icon = "clock"},
    task = {text = "home_kindTask", color = "info", icon = "check"},
    goal = {text = "home_kindGoal", color = "accent", icon = "star"},
}
local SEARCH_MAX = 200
local CONTRACT_TAB = {available = "available", preparing = "active", active = "active", finished = "finished"}

local function matches(query, ...)
    for i = 1, select("#", ...) do
        local value = select(i, ...)
        if value ~= nil and string.find(F.lower(value), query, 1, true) ~= nil then
            return true
        end
    end
    return false
end

-- every match: {kind, key, name, info, module, tab, rowKey, icon}
local function searchAll(query)
    local found = {}
    local function add(kind, key, name, info, module, tab, rowKey, icon)
        if #found < SEARCH_MAX then
            table.insert(found, {kind = kind, key = kind .. "_" .. tostring(key), name = tostring(name or "?"), info = info, module = module,
                tab = tab, rowKey = rowKey, icon = icon})
        end
    end
    for _, info in ipairs(FOFields.getAll()) do
        local cropTitle = info.crop ~= nil and info.crop.title or nil
        if matches(query, FOFields.displayName(info), info.name, cropTitle, info.isOwn and "" or FOFields.ownerName(info)) then
            local text = (cropTitle or info.growthText or "-") .. "  ·  " .. F.formatArea(info.areaHa or 0, 1)
            if info.isOwn then
                add("field", info.id, FOFields.displayName(info), text, "fields", "list", info.id)
            else
                add("field", info.id, FOFields.displayName(info), text .. "  ·  " .. FOFields.ownerName(info), "fields", "farmlands", nil)
            end
        end
    end
    if FOFleet ~= nil and FOFleet.getAll ~= nil then
        for _, e in ipairs(FOFleet.getAll() or {}) do
            if matches(query, e.name, e.category) then
                add("machine", e.key, e.name, e.category, "machines", "fleet", e.key, e.image ~= nil and {file = e.image, cell = "tractor"} or nil)
            end
        end
    end
    if FOStorage ~= nil and FOStorage.getGoods ~= nil then
        for _, good in ipairs(FOStorage.getGoods() or {}) do
            if matches(query, good.title) then
                add("good", good.key, good.title, F.formatVolumeShort(good.liters or 0), "storage", "goods", good.key)
            end
        end
    end
    if FOAnimals ~= nil and FOAnimals.getBarns ~= nil then
        for _, barn in ipairs(FOAnimals.getBarns() or {}) do
            if matches(query, barn.name, barn.typeTitle) then
                add("barn", barn.key, barn.name, T("home_searchAnimals", barn.count or 0, tostring(barn.typeTitle or "")), "animals", "barns", barn.key)
            end
        end
    end
    if FOProduction ~= nil and FOProduction.getPlants ~= nil then
        for _, plant in ipairs(FOProduction.getPlants() or {}) do
            if matches(query, plant.name) then
                add("production", plant.key, plant.name, nil, "production", "plants", plant.key)
            end
        end
    end
    if FOContracts ~= nil and FOContracts.getAll ~= nil then
        local farmId = F.getFarmId()
        for _, c in ipairs(FOContracts.getAll() or {}) do
            local visible = c.state == "available" or c.farmId == farmId
            if visible and matches(query, c.title, c.fieldName, c.location) then
                add("contract", c.key, c.title, c.location, "contracts", CONTRACT_TAB[c.state] or "available", c.key)
            end
        end
    end
    for _, user in ipairs(FOPlayers.getUsers()) do
        if matches(query, user.name, user.farmName) then
            add("player", user.key, user.name, user.farmName, "multiplayer", "players", user.key)
        end
    end
    for _, crop in ipairs(FOCrops.getPlantable()) do
        if matches(query, crop.title, crop.name) then
            add("crop", crop.name, crop.title, FOCrops.rangeText(crop.sow), "calendar", "crops", crop.name,
                crop.icon ~= nil and {file = crop.icon, cell = "leaf"} or nil)
        end
    end
    for _, r in ipairs(FOReminders.getReminders()) do
        if matches(query, r.text) then
            add("reminder", r.gid, r.text, FOReminders.dateText(r), "calendar", "schedule", r.key)
        end
    end
    for _, task in ipairs(FOShared.getTasks()) do
        if matches(query, task.text, task.assignee) then
            add("task", task.id, task.text, task.assignee, "multiplayer", "tasks", "t" .. tostring(task.id))
        end
    end
    for _, g in ipairs(FOReminders.getGoals()) do
        if matches(query, g.title) then
            add("goal", g.gid, g.title, g.nowText, "home", "goals", g.key)
        end
    end
    return found
end

local function askSearch(ctx)
    ctx.askText(T("home_searchAsk"), ctx.state.query or "", function(text)
        ctx.state.query = trim(text)
        return true
    end)
    return false
end

local function buildSearch(ctx)
    local query = ctx.state.query or ""
    local rows, byKey, kinds = {}, {}, {}
    local found = {}
    if query ~= "" then
        found = searchAll(F.lower(query))
    end
    for _, item in ipairs(found) do
        local kind = SEARCH_KIND[item.kind]
        kinds[item.kind] = (kinds[item.kind] or 0) + 1
        byKey[item.key] = item
        table.insert(rows, {
            key = item.key,
            icon = item.icon or kind.icon,
            iconColor = kind.color,
            cells = {kind = {text = T(kind.text), color = kind.color}, name = shorten(item.name, 40),
                     info = item.info ~= nil and {text = shorten(item.info, 50), color = "dim"} or {text = "-", color = "faint"}},
            sort = {kind = item.kind, name = F.lower(item.name), info = F.lower(item.info or "")},
        })
    end
    local searchAction = {text = T("home_searchButton"), run = function(_, c) return askSearch(c) end}
    return {
        live = false,
        kpis = {
            {label = T("home_searchQuery"), value = query ~= "" and shorten(query, 18) or "-", sub = T("home_searchQuerySub"), icon = "search"},
            {label = T("home_searchMatches"), value = tostring(#found), sub = #found >= SEARCH_MAX and T("home_searchMax", SEARCH_MAX)
                 or T("home_searchMatchesSub"), color = #found > 0 and "good" or "faint", icon = "check"},
            {label = T("home_searchKinds"), value = tostring(F.count(kinds)), sub = T("home_searchKindsSub"), color = "info", icon = "box"},
        },
        columns = {
            {key = "kind", title = T("home_colKind"), w = 150, kind = "badge"},
            {key = "name", title = T("home_colName"), w = 330},
            {key = "info", title = T("ui_details")},
        },
        rows = rows,
        sort = {key = "kind"},
        empty = query == "" and T("home_searchEmpty") or T("home_searchNothing", query),
        summary = {title = T("tab_home_search"), sub = query ~= "" and T("home_searchFor", query) or nil, icon = "search",
                   notes = T("home_searchNote"), actions = {searchAction}},
        detail = function(row)
            local item = byKey[row.key]
            if item == nil then
                return nil
            end
            local kind = SEARCH_KIND[item.kind]
            return {title = item.name, sub = T(kind.text), icon = item.icon or kind.icon, iconColor = kind.color,
                    badge = {text = T(kind.text), color = kind.color},
                    lines = {{label = T("home_colKind"), value = T(kind.text)}, {label = T("ui_details"), value = item.info or "-"},
                             {label = T("home_colArea"), value = moduleName(item.module)}},
                    actions = {{text = T("ui_open"), run = function(_, c) c.open(item.module, item.tab, item.rowKey) end}, searchAction}}
        end,
        tabAction = {text = T("home_searchButton"), run = function(c) return askSearch(c) end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- getting started (asked by a player: "where do I begin?"): short guides in the order a new farm needs them, each
-- with the screen it is about; Enter opens that screen
---------------------------------------------------------------------------------------------------------------------

local START_TOPICS = {
    {key = "window", icon = "home", module = "home", tab = "overview"},
    {key = "settings", icon = "gear", module = "settings", tab = "look"},
    {key = "fields", icon = "field", module = "fields", tab = "list"},
    {key = "planSettings", icon = "gear", module = "plan", tab = "settings"},
    {key = "suggest", icon = "star", module = "plan", tab = "suggest"},
    {key = "plan", icon = "plan", module = "plan", tab = "plan"},
    {key = "why", icon = "info", module = "plan", tab = "why"},
    {key = "demand", icon = "box", module = "plan", tab = "demand"},
    {key = "work", icon = "work", module = "work", tab = "list"},
    {key = "calendar", icon = "calendar", module = "calendar", tab = "fields"},
    {key = "money", icon = "coins", module = "advisor", tab = "overview"},
    {key = "alerts", icon = "bell", module = "home", tab = "notifications"},
    {key = "multiplayer", icon = "people", module = "multiplayer", tab = "players"},
}

local function startWhere(topic)
    return moduleName(topic.module) .. "  >  " .. T("tab_" .. topic.module .. "_" .. topic.tab)
end

local function buildStart(ctx)
    local rows, byKey = {}, {}
    for i, topic in ipairs(START_TOPICS) do
        byKey[topic.key] = topic
        table.insert(rows, {
            key = topic.key,
            icon = topic.icon,
            cells = {
                step = {text = tostring(i), color = "accent"},
                topic = T("home_start_" .. topic.key),
                where = {text = startWhere(topic), color = "info"},
                what = {text = T("home_start_" .. topic.key .. "_what"), color = "dim"},
            },
            sort = {step = i, topic = i, where = F.lower(startWhere(topic))},
        })
    end
    return {
        live = false,
        kpis = {
            {label = T("home_startKpiTopics"), value = tostring(#rows), sub = T("home_startKpiTopicsSub"), icon = "info"},
            {label = T("home_startKpiKey"), value = T("home_startKpiKeyValue"), sub = T("home_startKpiKeySub"), color = "info",
             icon = "star"},
        },
        columns = {
            {key = "step", title = "#", w = 40, align = "center"},
            {key = "topic", title = T("home_colTopic"), w = 260},
            {key = "where", title = T("home_colWhere"), w = 250},
            {key = "what", title = T("home_colWhat")},
        },
        rows = rows,
        sort = {key = "step"},
        empty = "-",
        summary = {title = T("tab_home_start"), icon = "info", notes = T("home_startIntro")},
        detail = function(row)
            local topic = byKey[row.key]
            if topic == nil then
                return nil
            end
            return {
                title = T("home_start_" .. topic.key),
                sub = startWhere(topic),
                icon = topic.icon,
                lines = {
                    {label = T("home_colWhere"), value = startWhere(topic), color = "info"},
                },
                notes = T("home_start_" .. topic.key .. "_note"),
                actions = {
                    {text = T("ui_open"), run = function(_, c) c.open(topic.module, topic.tab) end},
                },
            }
        end,
    }
end

FarmOps.registerModule({
    id = "home",
    tabs = {
        {id = "overview", build = buildOverview},
        {id = "start", build = buildStart},
        {id = "todo", build = buildTodo},
        {id = "notifications", build = buildNotifications},
        {id = "activity", build = buildActivity},
        {id = "statistics", build = buildStatistics},
        {id = "goals", build = buildGoals},
        {id = "search", build = buildSearch},
    },
    -- the unread notifications; red when one of them is critical (CORE-239)
    badge = function()
        return FONotify.getUnreadCount(), FONotify.getUnreadSeverity()
    end,
})
