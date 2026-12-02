-- FOViewWork: the Field work module.
--   list      one row per job (field + work), most urgent first: what, where, why, plan status, hours it takes
--   bytype    jobs grouped by kind of work: how many fields, how many hectares, how many hours
--   schedule  the next 12 months: what is due in which month (harvest of the current crops, sowing of planned ones)
--   plan      the farm's treatment plan: mark jobs planned / done / skipped, with who does it and in which month
--             (FOTreatments, an FOShared kind: the whole farm shares it)
--   history   treatments done: the plan's done jobs plus what this PC saw happen on the fields (FOHistory)
--   rules     the player's own thresholds (module settings of the group "work"): they decide which jobs show and the
--             "why" texts say when a rule changed the advice
--   inputs    seed, fertilizer, lime and herbicide the planned crops and current needs take, against the stock, and
--             what buying the rest costs (FOTreatments.getInputs)
-- Jobs come from FOFields (FOFields.computeNeeds); sowing advice uses the crop plan (FOShared). Work time: the farm's
-- own implements that fit each job (FOTreatments.estimate).

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOViewWork = {}

local GROUPS = {
    all = nil,
    harvest = {harvest = true, mow = true, topping = true},
    sow = {sow = true},
    care = {fertilize = true, lime = true, weed = true, roll = true},
    soil = {cultivate = true, plow = true, stones = true, clear = true},
}
local GROUP_ORDER = {"all", "harvest", "sow", "care", "soil"}

local function urgency(priority)
    if priority >= 80 then
        return {text = T("wrk_urgent"), color = "bad"}, 3
    elseif priority >= 55 then
        return {text = T("wrk_soon"), color = "warn"}, 2
    end
    return {text = T("wrk_later"), color = "info"}, 1
end

local function statusBadge(status)
    return {text = T("wrk_status_" .. (status or "open")), color = FOTreatments.STATUS_COLOR[status or "open"] or "faint"}
end

-- every job of the farm: {key, info, need, priority, status, entry}; jobs the farm skipped are left out unless
-- includeSkipped (Home's to-do list and the side menu badge use this too)
function FOViewWork.getJobs(includeSkipped)
    local jobs = {}
    local active = FOTreatments ~= nil and FOTreatments.activeByJob ~= nil and FOTreatments.activeByJob() or {}
    for _, info in ipairs(FOFields.getOwn()) do
        for _, need in ipairs(info.needs) do
            local key = "f" .. tostring(info.id) .. "_" .. need.key
            local entry = active[key]
            local status = entry ~= nil and entry.status or "open"
            if includeSkipped or status ~= "skipped" then
                table.insert(jobs, {key = key, info = info, need = need, priority = need.priority, status = status, entry = entry})
            end
        end
    end
    FarmOps.sortBy(jobs, function(j) return -j.priority end)
    return jobs
end

local function hoursText(job)
    local est = FOTreatments.estimate(job)
    if est == nil then
        return {text = "-", color = "faint"}, nil
    end
    return {text = F.formatHours(est.hours), color = "info"}, est
end

-- the "time needed" line of a job
local function timeLine(job)
    local est, why = FOTreatments.estimate(job)
    if est == nil then
        return {label = T("wrk_timeNeeded"), value = why or "-", color = "faint"}
    end
    local value = T("wrk_timeValue", F.formatHours(est.hours), est.name, F.formatNumber(est.width, 1), F.formatNumber(est.speed, 0))
    return {label = T("wrk_timeNeeded"), value = value, color = est.free == false and "warn" or "info"}
end

local function planLine(job)
    local entry = job.entry
    local value = statusBadge(job.status).text
    if entry ~= nil then
        if entry.assignee ~= nil and entry.assignee ~= "" then
            value = value .. "  ·  " .. entry.assignee
        end
        if (entry.month or 0) > 0 then
            value = value .. "  ·  " .. FOTreatments.monthText(entry)
        end
    end
    return {label = T("wrk_planStatus"), value = value, color = statusBadge(job.status).color}
end

local function jobDetail(job, ctx)
    local detail = FOFields.detail(job.info, ctx)
    if detail == nil then
        return nil
    end
    local badge, _ = urgency(job.priority)
    detail.title = FOFields.needText(job.need) .. "  ·  " .. FOFields.displayName(job.info)
    detail.badge = badge
    detail.icon = FOFields.WORK_ICON[job.need.key] or "work"
    table.insert(detail.lines, 1, timeLine(job))
    table.insert(detail.lines, 2, planLine(job))
    while #detail.lines > 13 do
        table.remove(detail.lines)
    end
    detail.notes = T("wrk_why") .. " " .. FOFields.needWhy(job.info, job.need)
    local done = job.status == "done"
    detail.actions = {
        {text = done and T("wrk_reopen") or T("wrk_markDone"), run = function(_, c)
            if not FOTreatments.change(job.info.id, job.need.key, {status = done and "open" or "done"}) then
                c.toast(T("ui_notAllowed"), "bad")
            elseif F.isMultiplayer() and not F.isServer() then
                c.toast(T("ui_sent"), "good")
            end
            return true
        end},
        {text = T("wrk_toPlan"), run = function(_, c) c.open("work", "plan", job.key) end},
        {text = T("ui_showOnMap"), run = function(_, c) c.open("map", "crops", job.info.id) end},
    }
    return detail
end

---------------------------------------------------------------------------------------------------------------------
-- list
---------------------------------------------------------------------------------------------------------------------

local function buildList(ctx)
    local state = ctx.state
    if FOViewWork.pendingGroup ~= nil then
        for i, g in ipairs(GROUP_ORDER) do
            if g == FOViewWork.pendingGroup then
                state.group = i
            end
        end
        FOViewWork.pendingGroup = nil
    end
    state.group = state.group or 1
    local groupName = GROUP_ORDER[state.group]
    local group = GROUPS[groupName]
    local rows = {}
    local jobs = FOViewWork.getJobs()
    local urgent, harvestHa, sowFields, careJobs, hours = 0, 0, 0, 0, 0
    local byKey = {}
    for _, job in ipairs(jobs) do
        local key = job.need.key
        if job.priority >= 80 then urgent = urgent + 1 end
        if GROUPS.harvest[key] then harvestHa = harvestHa + job.info.areaHa end
        if key == "sow" then sowFields = sowFields + 1 end
        if GROUPS.care[key] then careJobs = careJobs + 1 end
        if group == nil or group[key] then
            local badge = urgency(job.priority)
            local timeCell, est = hoursText(job)
            if est ~= nil and job.status ~= "done" then
                hours = hours + est.hours
            end
            byKey[job.key] = job
            table.insert(rows, {
                key = job.key,
                icon = FOFields.WORK_ICON[key] or "work",
                iconColor = badge.color,
                dim = job.status == "done",
                cells = {
                    urgency = badge,
                    work = FOFields.needText(job.need),
                    field = FOFields.displayName(job.info),
                    crop = job.info.crop ~= nil and job.info.crop.title or {text = "-", color = "faint"},
                    area = F.formatArea(job.info.areaHa, 1),
                    time = timeCell,
                    plan = statusBadge(job.status),
                    why = {text = FOFields.needWhy(job.info, job.need), color = "dim"},
                },
                sort = {urgency = -job.priority, field = job.info.number, area = job.info.areaHa, work = key,
                        time = est ~= nil and est.hours or 999, plan = job.status},
            })
        end
    end
    return {
        kpis = {
            {label = T("wrk_kpiJobs"), value = tostring(#jobs), sub = T("wrk_kpiJobsSub"), icon = "work"},
            {label = T("wrk_kpiUrgent"), value = tostring(urgent), sub = T("wrk_kpiUrgentSub"),
             color = urgent > 0 and "bad" or "good", icon = "warn"},
            {label = T("wrk_kpiHarvest"), value = F.formatArea(harvestHa, 1), sub = T("wrk_kpiHarvestSub"),
             color = "accent", icon = "wheat"},
            {label = T("wrk_kpiSow"), value = tostring(sowFields), sub = T("wrk_kpiSowSub"), color = "good", icon = "plus"},
            {label = T("wrk_kpiHours"), value = F.formatHours(hours), sub = T("wrk_kpiHoursSub", careJobs), color = "info", icon = "clock"},
        },
        columns = {
            {key = "urgency", title = T("wrk_colUrgency"), w = 100, kind = "badge"},
            {key = "work", title = T("wrk_colWork"), w = 160},
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "crop", title = T("fld_colCrop"), w = 110},
            {key = "area", title = T("fld_colArea"), w = 70, align = "right"},
            {key = "time", title = T("wrk_colTime"), w = 70, align = "right"},
            {key = "plan", title = T("wrk_colPlan"), w = 100, kind = "badge"},
            {key = "why", title = T("wrk_colWhy")},
        },
        rows = rows,
        sort = {key = "urgency"},
        empty = #jobs == 0 and T("wrk_noJobs") or T("fld_noMatch"),
        detail = function(row, c)
            local job = byKey[row.key]
            return job ~= nil and jobDetail(job, c) or nil
        end,
        tabAction = {text = T("ui_filter", T("wrk_group_" .. groupName)), run = function(c)
            c.state.group = c.state.group % #GROUP_ORDER + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- bytype
---------------------------------------------------------------------------------------------------------------------

local function buildByType(ctx)
    local per = {}
    local order = {}
    for _, job in ipairs(FOViewWork.getJobs()) do
        local key = job.need.key
        local entry = per[key]
        if entry == nil then
            entry = {key = key, jobs = {}, ha = 0, top = 0, hours = 0, unknown = 0}
            per[key] = entry
            table.insert(order, entry)
        end
        table.insert(entry.jobs, job)
        entry.ha = entry.ha + job.info.areaHa
        entry.top = math.max(entry.top, job.priority)
        local est = FOTreatments.estimate(job)
        if est ~= nil then
            entry.hours = entry.hours + est.hours
        else
            entry.unknown = entry.unknown + 1
        end
    end
    local rows = {}
    local totalHours = 0
    for _, entry in ipairs(order) do
        totalHours = totalHours + entry.hours
        local names = {}
        for i, job in ipairs(entry.jobs) do
            if i <= 6 then
                table.insert(names, job.info.name)
            end
        end
        local badge = urgency(entry.top)
        table.insert(rows, {
            key = entry.key,
            icon = FOFields.WORK_ICON[entry.key] or "work",
            cells = {
                work = FarmOps.text("work_" .. entry.key),
                urgency = badge,
                fields = tostring(#entry.jobs),
                area = F.formatArea(entry.ha, 1),
                hours = entry.unknown < #entry.jobs and {text = F.formatHours(entry.hours), color = "info"} or {text = "-", color = "faint"},
                list = {text = table.concat(names, ", ") .. (#entry.jobs > 6 and " ..." or ""), color = "dim"},
            },
            sort = {urgency = -entry.top, fields = #entry.jobs, area = entry.ha, hours = entry.hours},
        })
    end
    return {
        kpis = {
            {label = T("wrk_kpiKinds"), value = tostring(#order), sub = T("wrk_kpiKindsSub"), icon = "work"},
            {label = T("wrk_kpiHours"), value = F.formatHours(totalHours), sub = T("wrk_kpiHoursAll"), color = "info", icon = "clock"},
            {label = T("wrk_kpiMachines"), value = tostring(FOTreatments.countMachines()), sub = T("wrk_kpiMachinesSub"),
             icon = "tractor"},
        },
        columns = {
            {key = "work", title = T("wrk_colWork"), w = 190},
            {key = "urgency", title = T("wrk_colUrgency"), w = 110, kind = "badge"},
            {key = "fields", title = T("wrk_colFields"), w = 70, align = "right"},
            {key = "area", title = T("fld_colArea"), w = 90, align = "right"},
            {key = "hours", title = T("wrk_colTime"), w = 90, align = "right"},
            {key = "list", title = T("wrk_colWhich")},
        },
        rows = rows,
        sort = {key = "urgency"},
        empty = T("wrk_noJobs"),
        detail = function(row, c)
            local entry = per[row.key]
            if entry == nil then
                return nil
            end
            local lines = {}
            for i, job in ipairs(entry.jobs) do
                if i <= 13 then
                    local est = FOTreatments.estimate(job)
                    table.insert(lines, {label = FOFields.displayName(job.info),
                        value = (job.info.crop ~= nil and job.info.crop.title or "-") .. "  ·  " .. F.formatArea(job.info.areaHa, 1)
                            .. (est ~= nil and ("  ·  " .. F.formatHours(est.hours)) or "")})
                end
            end
            local group = "all"
            for name, set in pairs(GROUPS) do
                if set[entry.key] then
                    group = name
                end
            end
            return {title = FarmOps.text("work_" .. entry.key), sub = T("wrk_typeSub", #entry.jobs, F.formatArea(entry.ha, 1)),
                    icon = FOFields.WORK_ICON[entry.key] or "work", lines = lines,
                    actions = {{text = T("wrk_showJobs"), run = function(_, c2)
                        FOViewWork.pendingGroup = group
                        c2.open("work", "list")
                    end}}}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- schedule
---------------------------------------------------------------------------------------------------------------------

-- what is due in each month: harvests of what grows now, sowing of what is planned (this and next year)
local function buildSchedule(ctx)
    local now = F.now()
    local months = {}
    for i = 0, 11 do
        local period = (now.period - 1 + i) % 12 + 1
        months[i + 1] = {period = period, offset = i, harvest = {}, sow = {}, ha = 0, planned = {}}
    end
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = info.crop
        if crop ~= nil and (info.growthKind == "growing" or info.growthKind == "ready" or info.growthKind == "prepare") then
            local harvest = FOCrops.getHarvest(crop)
            local first = FOCrops.monthsUntil(harvest, now.period)
            if first ~= nil then
                table.insert(months[first + 1].harvest, info)
                months[first + 1].ha = months[first + 1].ha + info.areaHa
            end
        end
        -- the next planned crop (FLD-016): this year's for a bare, harvested or withered field, else next year's
        local year = FOFields.nextCropYear(info)
        local planned = FOShared.getPlannedCrop(info.id, year)
        local plannedCrop = planned ~= nil and FOCrops.byName(planned) or nil
        if plannedCrop ~= nil then
            local first = FOCrops.monthsUntil(plannedCrop.sow, now.period)
            if first ~= nil then
                table.insert(months[first + 1].sow, {info = info, crop = plannedCrop})
            end
        end
    end
    -- treatments planned for a month
    for _, entry in ipairs(FOTreatments.list()) do
        if entry.status == "planned" and (entry.month or 0) > 0 then
            local offset = ((entry.targetYear or now.year) - now.year) * 12 + entry.month - now.period
            if offset >= 0 and offset < 12 then
                table.insert(months[offset + 1].planned, entry)
            end
        end
    end
    local rows = {}
    for i, m in ipairs(months) do
        local hNames, sNames, pNames = {}, {}, {}
        for _, info in ipairs(m.harvest) do
            table.insert(hNames, info.name)
        end
        for _, s in ipairs(m.sow) do
            table.insert(sNames, s.info.name .. " " .. s.crop.title)
        end
        for _, entry in ipairs(m.planned) do
            local info = FOFields.byId(entry.fieldId)
            table.insert(pNames, (info ~= nil and info.name or "?") .. " " .. FarmOps.text("work_" .. tostring(entry.work)))
        end
        local label = F.periodName(m.period)
        if i == 1 then
            label = label .. "  (" .. T("ui_now") .. ")"
        end
        table.insert(rows, {
            key = "m" .. i,
            icon = i == 1 and "clock" or "calendar",
            iconColor = i == 1 and "accent" or "dim",
            cells = {
                month = {text = label, color = i == 1 and "accent" or "text"},
                harvest = #hNames > 0 and {text = table.concat(hNames, ", "), color = "accent"} or {text = "-", color = "faint"},
                sow = #sNames > 0 and {text = table.concat(sNames, ", "), color = "good"} or {text = "-", color = "faint"},
                planned = #pNames > 0 and {text = table.concat(pNames, ", "), color = "info"} or {text = "-", color = "faint"},
                ha = m.ha > 0 and F.formatArea(m.ha, 1) or "",
            },
            sort = {month = i},
        })
    end
    return {
        kpis = {
            {label = T("wrk_kpiMonth"), value = F.periodName(now.period), sub = T("ui_dayOf", now.day, now.daysPerPeriod),
             icon = "calendar"},
            {label = T("wrk_kpiHarvestNow"), value = tostring(#months[1].harvest), sub = F.formatArea(months[1].ha, 1),
             color = "accent", icon = "wheat"},
            {label = T("wrk_kpiSowNow"), value = tostring(#months[1].sow), sub = T("wrk_kpiSowNowSub"), color = "good", icon = "plus"},
            {label = T("wrk_kpiPlannedNow"), value = tostring(#months[1].planned), sub = T("wrk_kpiPlannedNowSub"), color = "info",
             icon = "check"},
            {label = T("wrk_kpiNextMonth"), value = tostring(#months[2].harvest + #months[2].sow), sub = F.periodName(months[2].period),
             color = "info", icon = "clock"},
        },
        columns = {
            {key = "month", title = T("wrk_colMonth"), w = 150},
            {key = "harvest", title = T("wrk_colHarvest"), w = 230},
            {key = "ha", title = T("fld_colArea"), w = 80, align = "right"},
            {key = "sow", title = T("wrk_colSow"), w = 230},
            {key = "planned", title = T("wrk_colPlanned")},
        },
        rows = rows,
        sort = {key = "month"},
        detail = function(row, c)
            local index = tonumber(string.sub(row.key, 2))
            local m = months[index]
            if m == nil then
                return nil
            end
            local lines = {}
            for _, info in ipairs(m.harvest) do
                table.insert(lines, {label = FOFields.displayName(info), value = T("wrk_harvestCrop", info.crop.title), color = "accent"})
            end
            for _, s in ipairs(m.sow) do
                table.insert(lines, {label = FOFields.displayName(s.info), value = FarmOps.text("work_sowCrop", s.crop.title), color = "good"})
            end
            for _, entry in ipairs(m.planned) do
                local info = FOFields.byId(entry.fieldId)
                table.insert(lines, {label = info ~= nil and FOFields.displayName(info) or "?",
                    value = FarmOps.text("work_" .. tostring(entry.work)) .. ((entry.assignee or "") ~= "" and ("  ·  " .. entry.assignee) or ""),
                    color = "info"})
            end
            while #lines > 13 do
                table.remove(lines)
            end
            if #lines == 0 then
                table.insert(lines, {label = T("wrk_nothingDue"), value = ""})
            end
            return {title = F.periodName(m.period), sub = m.offset == 0 and T("ui_thisMonth") or T("ui_inMonths", m.offset),
                    icon = "calendar", lines = lines, notes = T("wrk_scheduleNote"),
                    actions = {{text = T("module_plan"), run = function(_, c2) c2.open("plan", "plan") end},
                               {text = T("tab_work_plan"), run = function(_, c2) c2.open("work", "plan") end}}}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- plan (the farm's treatment plan)
---------------------------------------------------------------------------------------------------------------------

local PLAN_FILTERS = {"all", "open", "planned", "done", "skipped"}

local function changePlan(ctx, fieldId, work, changes)
    local ok = FOTreatments.change(fieldId, work, changes)
    if not ok then
        ctx.toast(T("ui_notAllowed"), "bad")
    elseif F.isMultiplayer() and not F.isServer() then
        ctx.toast(T("ui_sent"), "good")
    end
    return true
end

-- the rows of the plan: every job of the fields now, plus planned jobs the fields don't need any more
local function planItems()
    local items, seen = {}, {}
    for _, job in ipairs(FOViewWork.getJobs(true)) do
        seen[job.key] = true
        table.insert(items, job)
    end
    for key, entry in pairs(FOTreatments.activeByJob()) do
        if not seen[key] then
            local info = FOFields.byId(entry.fieldId)
            if info ~= nil and info.isOwn and not info.notFarmed then
                table.insert(items, {key = key, info = info, need = {key = entry.work, priority = 0}, priority = 0,
                                     status = entry.status, entry = entry, gone = true})
            end
        end
    end
    return items
end

local function planDetail(item, ctx)
    local info, entry = item.info, item.entry
    local status = item.status
    local lines = {
        {label = T("wrk_planStatus"), value = statusBadge(status).text, color = statusBadge(status).color},
        {label = T("wrk_colAssignee"), value = entry ~= nil and (entry.assignee or "") ~= "" and entry.assignee or T("wrk_nobody")},
        {label = T("wrk_colMonth"), value = FOTreatments.monthText(entry)},
    }
    if entry ~= nil then
        table.insert(lines, {label = T("wrk_changedBy"), value = tostring(entry.by or "?") .. "  ·  " .. FOHistory.formatStamp(FOTreatments.stamp(entry)),
                             color = "dim"})
    end
    if not item.gone then
        local badge = urgency(item.priority)
        table.insert(lines, {label = T("wrk_colUrgency"), value = badge.text, color = badge.color})
        table.insert(lines, timeLine(item))
    else
        table.insert(lines, {label = T("wrk_colWhy"), value = T("wrk_notNeededNow"), color = "good"})
    end
    table.insert(lines, {label = T("fld_colCrop"), value = info.crop ~= nil and info.crop.title or T("growth_empty")})
    table.insert(lines, {label = T("fld_colArea"), value = F.formatArea(info.areaHa)})
    local nextStatus = FOTreatments.nextStatus(status)
    local month, year = FOTreatments.nextMonth(entry)
    local monthText = month > 0 and FOTreatments.monthText({month = month, targetYear = year}) or T("wrk_noMonth")
    return {
        title = FOFields.needText(item.need) .. "  ·  " .. FOFields.displayName(info),
        sub = T("wrk_planSub"),
        icon = FOFields.WORK_ICON[item.need.key] or "work",
        badge = statusBadge(status),
        lines = lines,
        notes = item.gone and T("wrk_goneNote") or (T("wrk_why") .. " " .. FOFields.needWhy(info, item.need)),
        actions = {
            {text = T("wrk_setStatus", T("wrk_status_" .. nextStatus)), run = function(_, c)
                local changes = {status = nextStatus}
                if nextStatus == "planned" and (entry == nil or (entry.month or 0) == 0) then
                    changes.month, changes.targetYear = F.now().period, F.now().year
                end
                return changePlan(c, info.id, item.need.key, changes)
            end},
            {text = T("wrk_setMonth", monthText), enabled = status ~= "done" and status ~= "skipped", run = function(_, c)
                return changePlan(c, info.id, item.need.key, {status = "planned", month = month, targetYear = year})
            end},
            {text = T("wrk_assign"), enabled = status ~= "done" and status ~= "skipped", run = function(_, c)
                local current = entry ~= nil and entry.assignee or ""
                c.askText(T("wrk_assignPrompt"), current, function(text)
                    changePlan(c, info.id, item.need.key, {status = "planned", assignee = text or ""})
                end)
                return false
            end},
        },
    }
end

local function buildPlan(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = PLAN_FILTERS[state.filter] or "all"
    local items = planItems()
    local counts = {open = 0, planned = 0, done = 0, skipped = 0}
    local overdue = 0
    local now = F.now()
    local rows, byKey = {}, {}
    for _, item in ipairs(items) do
        counts[item.status] = (counts[item.status] or 0) + 1
        local entry = item.entry
        local late = entry ~= nil and entry.status == "planned" and (entry.month or 0) > 0
            and (entry.targetYear or now.year) * 12 + entry.month < now.year * 12 + now.period
        if late then
            overdue = overdue + 1
        end
        if filter == "all" or filter == item.status then
            byKey[item.key] = item
            local timeCell, est = {text = "-", color = "faint"}, nil
            if not item.gone then
                timeCell, est = hoursText(item)
            end
            table.insert(rows, {
                key = item.key,
                icon = FOFields.WORK_ICON[item.need.key] or "work",
                iconColor = statusBadge(item.status).color,
                dim = item.status == "skipped" or item.status == "done",
                cells = {
                    status = statusBadge(item.status),
                    work = FOFields.needText(item.need),
                    field = FOFields.displayName(item.info),
                    month = {text = FOTreatments.monthText(entry), color = late and "bad" or "text"},
                    assignee = entry ~= nil and (entry.assignee or "") ~= "" and entry.assignee or {text = "-", color = "faint"},
                    area = F.formatArea(item.info.areaHa, 1),
                    time = timeCell,
                    note = item.gone and {text = T("wrk_notNeededNow"), color = "good"}
                        or {text = FOFields.needWhy(item.info, item.need), color = "dim"},
                },
                sort = {status = item.status, work = item.need.key, field = item.info.number, area = item.info.areaHa,
                        month = entry ~= nil and ((entry.targetYear or 0) * 12 + (entry.month or 0)) or 99999,
                        assignee = entry ~= nil and (entry.assignee or "") or "", time = est ~= nil and est.hours or 999},
            })
        end
    end
    return {
        kpis = {
            {label = T("wrk_kpiOpen"), value = tostring(counts.open), sub = T("wrk_kpiOpenSub"), color = counts.open > 0 and "warn" or "good",
             icon = "work"},
            {label = T("wrk_kpiPlanned"), value = tostring(counts.planned), sub = T("wrk_kpiPlannedSub"), color = "info", icon = "calendar"},
            {label = T("wrk_kpiDone"), value = tostring(counts.done), sub = T("wrk_kpiDoneSub"), color = "good", icon = "check"},
            {label = T("wrk_kpiSkipped"), value = tostring(counts.skipped), sub = T("wrk_kpiSkippedSub"), color = "dim", icon = "cross"},
            {label = T("wrk_kpiOverdue"), value = tostring(overdue), sub = T("wrk_kpiOverdueSub"), color = overdue > 0 and "bad" or "good",
             icon = "clock"},
        },
        columns = {
            {key = "status", title = T("wrk_colPlan"), w = 100, kind = "badge"},
            {key = "work", title = T("wrk_colWork"), w = 150},
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "month", title = T("wrk_colMonth"), w = 110},
            {key = "assignee", title = T("wrk_colAssignee"), w = 120},
            {key = "area", title = T("fld_colArea"), w = 70, align = "right"},
            {key = "time", title = T("wrk_colTime"), w = 70, align = "right"},
            {key = "note", title = T("wrk_colWhy")},
        },
        rows = rows,
        sort = {key = "month"},
        empty = #items == 0 and T("wrk_noJobs") or T("fld_noMatch"),
        summary = {title = T("tab_work_plan"), icon = "calendar", notes = T("wrk_planNote")},
        detail = function(row, c)
            local item = byKey[row.key]
            return item ~= nil and planDetail(item, c) or nil
        end,
        tabAction = {text = T("ui_filter", T("wrk_pfilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #PLAN_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history (done treatments)
---------------------------------------------------------------------------------------------------------------------

local HISTORY_FILTERS = {"all", "plan", "recorded"}
local EVENT_WORK = {sown = "sow", harvested = "harvest", fertilized = "fertilize", limed = "lime", plowed = "plow",
                    cleared = "clear"}

local function buildHistory(ctx)
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = HISTORY_FILTERS[state.filter] or "all"
    local now = F.now()
    local items = {}
    for _, entry in ipairs(FOTreatments.getDone()) do
        table.insert(items, {key = "t" .. tostring(entry.gid), source = "plan", entry = entry, fieldId = entry.fieldId,
                             work = entry.work, day = entry.changedDay or 0, stamp = FOTreatments.stamp(entry), by = entry.by,
                             crop = entry.crop})
    end
    for _, info in ipairs(FOFields.getOwn()) do
        for i, e in ipairs(FOHistory.getFieldEvents(info.id)) do
            if EVENT_WORK[e.kind] ~= nil then
                table.insert(items, {key = "e" .. tostring(info.id) .. "_" .. i, source = "recorded", event = e, fieldId = info.id,
                                     work = EVENT_WORK[e.kind], day = e.day or 0, stamp = e, crop = e.crop, text = e.text})
            end
        end
    end
    local rows, byKey = {}, {}
    local thisMonth, thisYear, fromPlan = 0, 0, 0
    for _, item in ipairs(items) do
        if item.source == "plan" then
            fromPlan = fromPlan + 1
        end
        if item.stamp.year == now.year then
            thisYear = thisYear + 1
            if item.stamp.period == now.period then
                thisMonth = thisMonth + 1
            end
        end
        if filter == "all" or filter == item.source then
            local info = FOFields.byId(item.fieldId)
            local crop = item.crop ~= nil and item.crop ~= "" and FOCrops.byName(item.crop) or nil
            byKey[item.key] = item
            table.insert(rows, {
                key = item.key,
                icon = FOFields.WORK_ICON[item.work] or "work",
                iconColor = item.source == "plan" and "good" or "info",
                cells = {
                    when = FOHistory.formatStamp(item.stamp),
                    field = info ~= nil and FOFields.displayName(info) or T("ui_field", tostring(item.fieldId)),
                    work = item.text or FarmOps.text("work_" .. tostring(item.work)),
                    source = {text = T("wrk_src_" .. item.source), color = item.source == "plan" and "good" or "info"},
                    by = item.by ~= nil and item.by or {text = "-", color = "faint"},
                    crop = crop ~= nil and crop.title or {text = "-", color = "faint"},
                },
                sort = {when = -item.day, field = info ~= nil and info.number or 0, work = item.work, source = item.source},
            })
        end
    end
    return {
        kpis = {
            {label = T("wrk_kpiDoneMonth"), value = tostring(thisMonth), sub = F.periodName(now.period), color = "good", icon = "check"},
            {label = T("wrk_kpiDoneYear"), value = tostring(thisYear), sub = T("ui_year", now.year), icon = "calendar"},
            {label = T("wrk_kpiFromPlan"), value = tostring(fromPlan), sub = T("wrk_kpiFromPlanSub"), color = "info", icon = "people"},
            {label = T("wrk_kpiRecorded"), value = tostring(#items - fromPlan), sub = T("wrk_kpiRecordedSub"), icon = "clock"},
        },
        columns = {
            {key = "when", title = T("fld_colWhen"), w = 190},
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "work", title = T("wrk_colWork"), w = 210},
            {key = "source", title = T("wrk_colSource"), w = 120, kind = "badge"},
            {key = "by", title = T("wrk_colBy"), w = 140},
            {key = "crop", title = T("fld_colCrop")},
        },
        rows = rows,
        sort = {key = "when"},
        empty = T("wrk_noHistory"),
        summary = {title = T("tab_work_history"), icon = "clock", notes = T("wrk_historyNote")},
        detail = function(row, c)
            local item = byKey[row.key]
            if item == nil then
                return nil
            end
            local info = FOFields.byId(item.fieldId)
            local lines = {
                {label = T("fld_colWhen"), value = FOHistory.formatStamp(item.stamp)},
                {label = T("wrk_colWork"), value = item.text or FarmOps.text("work_" .. tostring(item.work))},
                {label = T("wrk_colSource"), value = T("wrk_src_" .. item.source), color = item.source == "plan" and "good" or "info"},
            }
            if item.entry ~= nil then
                table.insert(lines, {label = T("wrk_colBy"), value = tostring(item.entry.by or "-")})
                if (item.entry.assignee or "") ~= "" then
                    table.insert(lines, {label = T("wrk_colAssignee"), value = item.entry.assignee})
                end
                table.insert(lines, {label = T("fld_colArea"), value = F.formatArea(item.entry.ha or 0)})
            end
            local actions = {}
            if info ~= nil then
                table.insert(actions, {text = T("ui_details"), run = function(_, c2) c2.open("fields", "history", info.id) end})
            end
            if item.entry ~= nil then
                local gid = item.entry.gid
                table.insert(actions, {text = T("wrk_undoDone"), run = function(_, c2)
                    c2.confirm(T("wrk_undoConfirm"), function()
                        if not FOShared.remove(FOTreatments.KIND, gid) then
                            c2.toast(T("ui_notAllowed"), "bad")
                        end
                        return true
                    end)
                    return false
                end})
            end
            return {title = info ~= nil and FOFields.displayName(info) or "?", sub = T("wrk_historySub"),
                    icon = FOFields.WORK_ICON[item.work] or "work", lines = lines,
                    notes = item.source == "plan" and T("wrk_historyPlanNote") or T("wrk_historyRecordedNote"), actions = actions}
        end,
        tabAction = {text = T("ui_filter", T("wrk_hfilter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #HISTORY_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- settings tables (rules here, Crop plan > Settings uses the same)
---------------------------------------------------------------------------------------------------------------------

local function sameValue(a, b)
    if type(a) == "number" and type(b) == "number" then
        return math.abs(a - b) < 0.001
    end
    return a == b
end

local function showChoice(def, value)
    if def.kind == "bool" then
        return value and T("ui_on") or T("ui_off")
    end
    if def.show ~= nil and value ~= nil then
        return def.show(value)
    end
    return tostring(value)
end

-- one row per setting key: {key = "s_<key>", ...}
function FOViewWork.settingRows(keys)
    local rows = {}
    for i, key in ipairs(keys) do
        local def = FOSettings.byKey[key]
        if def ~= nil then
            local value = FOSettings.get(key)
            local changed = not sameValue(value, def.default)
            local isBool = def.kind == "bool"
            table.insert(rows, {
                key = "s_" .. key,
                icon = isBool and (value and "check" or "cross") or "gear",
                iconColor = isBool and (value and "good" or "faint") or "accent",
                cells = {
                    name = T("set_" .. key),
                    value = {text = showChoice(def, value), color = isBool and (value and "good" or "faint") or "accent"},
                    state = changed and {text = T("wrk_setChanged"), color = "accent"} or {text = T("wrk_setDefault"), color = "faint"},
                },
                sort = {name = i, value = showChoice(def, value), state = changed and 0 or 1},
            })
        end
    end
    return rows
end

function FOViewWork.settingDetail(key, sub)
    local def = FOSettings.byKey[key]
    if def == nil then
        return nil
    end
    local value = FOSettings.get(key)
    local lines = {
        {label = T("wrk_setCurrent"), value = showChoice(def, value), color = "accent"},
        {label = T("wrk_setDefaultValue"), value = showChoice(def, def.default), color = "dim"},
    }
    if def.kind ~= "bool" and def.choices ~= nil then
        for _, choice in ipairs(def.choices) do
            if #lines < 13 then
                local selected = sameValue(choice, value)
                table.insert(lines, {label = showChoice(def, choice), value = selected and T("wrk_setSelected") or "",
                                     color = selected and "accent" or "faint"})
            end
        end
    end
    local actions
    local function step(s)
        return function()
            FOSettings.step(key, s)
            FOData.invalidate()
            return true
        end
    end
    if def.kind == "bool" then
        actions = {{text = value and T("wrk_setOff") or T("wrk_setOn"), run = step(1)}}
    else
        actions = {{text = T("wrk_setNext"), run = step(1)}, {text = T("wrk_setPrevious"), run = step(-1)}}
    end
    table.insert(actions, {text = T("wrk_setReset"), enabled = not sameValue(value, def.default), run = function()
        FOSettings.set(key, def.default)
        FOData.invalidate()
        return true
    end})
    return {title = T("set_" .. key), sub = sub, icon = "gear", badge = {text = showChoice(def, value), color = "accent"},
            lines = lines, notes = T("set_" .. key .. "_desc"), actions = actions}
end

FOViewWork.SETTING_COLUMNS = function()
    return {
        {key = "name", title = T("wrk_colSetting")},
        {key = "value", title = T("wrk_colValue"), w = 260, kind = "badge"},
        {key = "state", title = T("wrk_colState"), w = 140},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- rules
---------------------------------------------------------------------------------------------------------------------

local function buildRules(ctx)
    local rows = FOViewWork.settingRows(FOFields.RULE_KEYS)
    local changed, hidden = 0, 0
    for _, key in ipairs(FOFields.RULE_KEYS) do
        if FOFields.ruleChanged(key) then
            changed = changed + 1
        end
    end
    for _, key in ipairs({"workShowWeed", "workShowLime", "workShowRoll", "workShowPlow", "workShowCultivate"}) do
        if FOFields.rule(key) == false then
            hidden = hidden + 1
        end
    end
    if FOFields.rule("workIgnoreStones") == true then
        hidden = hidden + 1
    end
    local below = FOSettings.byKey.workFertBelow
    return {
        live = false,
        kpis = {
            {label = T("wrk_kpiRulesChanged"), value = tostring(changed), sub = T("wrk_kpiRulesChangedSub", #FOFields.RULE_KEYS),
             color = changed > 0 and "accent" or "faint", icon = "gear"},
            {label = T("set_workFertBelow"), value = below ~= nil and showChoice(below, FOFields.rule("workFertBelow")) or "-",
             sub = T("wrk_kpiFertSub", F.formatPercent(tonumber(FOFields.rule("workFertUntil")) or 0.9)), color = "info", icon = "drop"},
            {label = T("set_workHarvestPriority"), value = T("wrk_prio_" .. tostring(FOFields.rule("workHarvestPriority") or "normal")),
             sub = T("wrk_kpiPrioSub"), color = "accent", icon = "wheat"},
            {label = T("wrk_kpiHidden"), value = tostring(hidden), sub = T("wrk_kpiHiddenSub"), color = hidden > 0 and "warn" or "good",
             icon = "eye"},
        },
        columns = FOViewWork.SETTING_COLUMNS(),
        rows = rows,
        sort = {key = "name"},
        empty = T("wrk_noRules"),
        summary = {title = T("tab_work_rules"), icon = "gear", notes = T("wrk_rulesNote")},
        detail = function(row) return FOViewWork.settingDetail(string.sub(row.key, 3), T("wrk_rulesSub")) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- inputs (seed, fertilizer, lime, herbicide)
---------------------------------------------------------------------------------------------------------------------

local INPUT_VIEWS = {"totals", "fields"}

local function fillIcon(index, fallback)
    local file = index ~= nil and F.getFillTypeIcon(index) or nil
    return file ~= nil and {file = file, cell = fallback} or fallback
end

local function buildInputs(ctx)
    local state = ctx.state
    state.view = state.view or 1
    local mode = INPUT_VIEWS[state.view] or "totals"
    local data = FOTreatments.getInputs()
    local cost, short, seed, fert = 0, 0, 0, 0
    for _, t in ipairs(data.totals) do
        cost = cost + t.cost
        if t.missing > 0 then
            short = short + 1
        end
        if t.kind == "seed" then
            seed = seed + t.need
        elseif t.kind == "fert" then
            fert = fert + t.need
        end
    end
    local kpis = {
        {label = T("wrk_kpiBuyCost"), value = F.formatMoney(cost), sub = T("wrk_kpiBuyCostSub"), color = cost > 0 and "warn" or "good",
         icon = "coins"},
        {label = T("wrk_kpiShortInputs"), value = tostring(short), sub = T("wrk_kpiShortInputsSub", #data.totals),
         color = short > 0 and "warn" or "good", icon = "box"},
        {label = T("wrk_kpiSeed"), value = F.formatVolumeShort(seed), sub = T("wrk_kpiSeedSub"), color = "good", icon = "plus"},
        {label = T("wrk_kpiFertNeed"), value = F.formatVolumeShort(fert), sub = F.getFillTypeTitle(data.fertIndex), color = "info",
         icon = "drop"},
        {label = T("wrk_kpiRates"), value = data.ratesFromGame and T("wrk_ratesGame") or T("wrk_ratesEstimate"),
         sub = T("wrk_kpiRatesSub", F.formatVolume(data.fertPerHa)), icon = "info"},
    }
    local tabAction = {text = T("wrk_inputsView", T("wrk_iview_" .. mode)), run = function(c)
        c.state.view = c.state.view % #INPUT_VIEWS + 1
        return true
    end}
    if mode == "totals" then
        local rows, byKey = {}, {}
        for _, t in ipairs(data.totals) do
            byKey[t.key] = t
            table.insert(rows, {
                key = t.key,
                icon = fillIcon(t.fillTypeIndex, "box"),
                cells = {
                    good = t.title,
                    kind = {text = T("wrk_input_" .. t.kind), color = "info"},
                    need = F.formatVolumeShort(t.need),
                    stock = F.formatVolumeShort(t.stock),
                    missing = {text = F.formatVolumeShort(t.missing), color = t.missing > 0 and "warn" or "good"},
                    price = F.formatPrice(t.price),
                    cost = {text = F.formatMoney(t.cost), color = t.cost > 0 and "warn" or "faint"},
                },
                sort = {need = t.need, stock = t.stock, missing = t.missing, price = t.price, cost = t.cost, kind = t.kind},
            })
        end
        return {
            kpis = kpis,
            columns = {
                {key = "good", title = T("wrk_colInput"), w = 160},
                {key = "kind", title = T("wrk_colKind"), w = 120, kind = "badge"},
                {key = "need", title = T("wrk_colNeed"), w = 100, align = "right"},
                {key = "stock", title = T("pln_colStock"), w = 100, align = "right"},
                {key = "missing", title = T("pln_missing"), w = 100, align = "right"},
                {key = "price", title = T("pln_colPrice"), w = 130, align = "right"},
                {key = "cost", title = T("wrk_colCost"), align = "right"},
            },
            rows = rows,
            sort = {key = "cost", desc = true},
            empty = T("wrk_noInputs"),
            summary = {title = T("tab_work_inputs"), icon = "box", notes = T("wrk_inputsNote")},
            detail = function(row)
                local t = byKey[row.key]
                if t == nil then
                    return nil
                end
                local lines = {
                    {label = T("wrk_colNeed"), value = F.formatVolume(t.need)},
                    {label = T("pln_colStock"), value = F.formatVolume(t.stock), bar = t.need > 0 and F.clamp(t.stock / t.need, 0, 1) or 1,
                     barColor = "good"},
                    {label = T("pln_missing"), value = F.formatVolume(t.missing), color = t.missing > 0 and "warn" or "good"},
                    {label = T("pln_colPrice"), value = F.formatPrice(t.price)},
                    {label = T("wrk_colCost"), value = F.formatMoney(t.cost), color = "accent"},
                    {label = T("wrk_usedOn"), value = "", header = true},
                }
                for _, f in ipairs(data.fields) do
                    local liters = (t.kind == "seed" and f.seedFill == t.fillTypeIndex and f.seed) or (t.kind == "fert" and f.fert)
                        or (t.kind == "lime" and f.lime) or (t.kind == "herbicide" and f.herbicide) or 0
                    if liters > 0 and #lines < 13 then
                        table.insert(lines, {label = FOFields.displayName(f.info), value = F.formatVolumeShort(liters)})
                    end
                end
                return {title = t.title, sub = T("wrk_input_" .. t.kind), icon = "box", image = F.getFillTypeIcon(t.fillTypeIndex),
                        badge = t.missing > 0 and {text = T("pln_short"), color = "warn"} or {text = T("pln_covered"), color = "good"},
                        lines = lines, notes = T("wrk_inputsNote"),
                        actions = {{text = T("module_storage"), run = function(_, c) c.open("storage", "goods") end}}}
            end,
            tabAction = tabAction,
        }
    end
    local rows, byKey = {}, {}
    for _, f in ipairs(data.fields) do
        local key = f.info.id
        byKey[key] = f
        table.insert(rows, {
            key = key,
            icon = f.crop ~= nil and f.crop.icon ~= nil and {file = f.crop.icon, cell = "field"} or "field",
            cells = {
                field = FOFields.displayName(f.info),
                crop = f.crop ~= nil and (f.crop.title .. "  " .. T("ui_yearShort", f.year)) or {text = "-", color = "faint"},
                seed = f.seed > 0 and F.formatVolumeShort(f.seed) or "-",
                fert = f.fert > 0 and (F.formatVolumeShort(f.fert) .. " (" .. tostring(f.fertPasses) .. "x)") or "-",
                lime = f.lime > 0 and F.formatVolumeShort(f.lime) or "-",
                herbicide = f.herbicide > 0 and F.formatVolumeShort(f.herbicide) or "-",
                cost = {text = F.formatMoney(f.cost), color = "accent"},
            },
            sort = {field = f.info.number, seed = f.seed, fert = f.fert, lime = f.lime, herbicide = f.herbicide, cost = f.cost},
        })
    end
    return {
        kpis = kpis,
        columns = {
            {key = "field", title = T("fld_colField"), w = 80},
            {key = "crop", title = T("wrk_colNextCrop"), w = 150},
            {key = "seed", title = T("wrk_input_seed"), w = 100, align = "right"},
            {key = "fert", title = T("wrk_input_fert"), w = 130, align = "right"},
            {key = "lime", title = T("wrk_input_lime"), w = 100, align = "right"},
            {key = "herbicide", title = T("wrk_input_herbicide"), w = 100, align = "right"},
            {key = "cost", title = T("wrk_colCostFull"), align = "right"},
        },
        rows = rows,
        sort = {key = "field"},
        empty = T("wrk_noInputs"),
        detail = function(row, c)
            local f = byKey[row.key]
            if f == nil then
                return nil
            end
            local detail = FOFields.detail(f.info, c)
            if detail == nil then
                return nil
            end
            detail.lines = {
                {label = T("wrk_colNextCrop"), value = f.crop ~= nil and (f.crop.title .. "  ·  " .. T("ui_year", f.year)) or "-", color = "good"},
                {label = T("wrk_input_seed"), value = f.seed > 0 and (F.formatVolume(f.seed) .. "  ·  " .. F.getFillTypeTitle(f.seedFill)) or "-"},
                {label = T("wrk_input_fert"), value = f.fert > 0 and T("wrk_fertValue", F.formatVolume(f.fert), f.fertPasses) or "-"},
                {label = T("wrk_input_lime"), value = f.lime > 0 and F.formatVolume(f.lime) or "-"},
                {label = T("wrk_input_herbicide"), value = f.herbicide > 0 and F.formatVolume(f.herbicide) or "-"},
                {label = T("wrk_colCostFull"), value = F.formatMoney(f.cost), color = "accent"},
            }
            detail.notes = T("wrk_inputsFieldNote")
            return detail
        end,
        tabAction = tabAction,
    }
end

FarmOps.registerModule({
    id = "work",
    tabs = {
        {id = "list", build = buildList},
        {id = "bytype", build = buildByType},
        {id = "schedule", build = buildSchedule},
        {id = "plan", build = buildPlan},
        {id = "history", build = buildHistory},
        {id = "rules", build = buildRules},
        {id = "inputs", build = buildInputs},
    },
    -- the side menu badge: urgent jobs
    badge = function()
        local n = 0
        for _, job in ipairs(FOViewWork.getJobs()) do
            if job.priority >= 80 and job.status ~= "done" then
                n = n + 1
            end
        end
        return n
    end,
})
