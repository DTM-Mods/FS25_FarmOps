-- FOViewHome: the Home module.
--   overview       the farm at a glance (balance, fields, animals, machines) and what needs you now
--   todo           one list of everything waiting: alerts of every module and the most urgent field jobs
--   notifications  the notification centre (FONotify): what popped up, read or not
--   activity       the farm's activity log (FOHistory): sowings, harvests and more, newest first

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
    table.insert(kpis, {label = T("home_alerts"), value = tostring(warnings), sub = T("home_alertsSub"),
                        color = warnings > 0 and "warn" or "good", icon = "bell"})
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

FarmOps.registerModule({
    id = "home",
    tabs = {
        {id = "overview", build = buildOverview},
        {id = "todo", build = buildTodo},
        {id = "notifications", build = buildNotifications},
        {id = "activity", build = buildActivity},
    },
    badge = function()
        return FONotify.getUnreadCount()
    end,
})
