-- FASViewWork: the Field work module.
--   list      one row per job (field + work), most urgent first: what, where, why
--   bytype    jobs grouped by kind of work: how many fields, how many hectares
--   schedule  the next 12 months: what is due in which month (harvest of the current crops, sowing of planned ones)
-- Jobs come from FASFields (FASFields.computeNeeds); sowing advice uses the crop plan (FASShared).

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

FASViewWork = {}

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

-- every job of the farm: {key, info, need, priority}
function FASViewWork.getJobs()
    local jobs = {}
    for _, info in ipairs(FASFields.getOwn()) do
        for _, need in ipairs(info.needs) do
            table.insert(jobs, {key = "f" .. tostring(info.id) .. "_" .. need.key, info = info, need = need,
                                priority = need.priority})
        end
    end
    FarmAssist.sortBy(jobs, function(j) return -j.priority end)
    return jobs
end

local function jobDetail(job, ctx)
    local detail = FASFields.detail(job.info, ctx)
    if detail == nil then
        return nil
    end
    local badge, _ = urgency(job.priority)
    detail.title = FASFields.needText(job.need) .. "  ·  " .. FASFields.displayName(job.info)
    detail.badge = badge
    detail.icon = FASFields.WORK_ICON[job.need.key] or "work"
    detail.notes = T("wrk_why") .. " " .. FASFields.needWhy(job.info, job.need)
    return detail
end

---------------------------------------------------------------------------------------------------------------------

local function buildList(ctx)
    local state = ctx.state
    if FASViewWork.pendingGroup ~= nil then
        for i, g in ipairs(GROUP_ORDER) do
            if g == FASViewWork.pendingGroup then
                state.group = i
            end
        end
        FASViewWork.pendingGroup = nil
    end
    state.group = state.group or 1
    local groupName = GROUP_ORDER[state.group]
    local group = GROUPS[groupName]
    local rows = {}
    local jobs = FASViewWork.getJobs()
    local urgent, harvestHa, sowFields, careJobs = 0, 0, 0, 0
    local byKey = {}
    for _, job in ipairs(jobs) do
        local key = job.need.key
        if job.priority >= 80 then urgent = urgent + 1 end
        if GROUPS.harvest[key] then harvestHa = harvestHa + job.info.areaHa end
        if key == "sow" then sowFields = sowFields + 1 end
        if GROUPS.care[key] then careJobs = careJobs + 1 end
        if group == nil or group[key] then
            local badge, level = urgency(job.priority)
            byKey[job.key] = job
            table.insert(rows, {
                key = job.key,
                icon = FASFields.WORK_ICON[key] or "work",
                iconColor = badge.color,
                cells = {
                    urgency = badge,
                    work = FASFields.needText(job.need),
                    field = FASFields.displayName(job.info),
                    crop = job.info.crop ~= nil and job.info.crop.title or {text = "-", color = "faint"},
                    area = F.formatArea(job.info.areaHa, 1),
                    why = {text = FASFields.needWhy(job.info, job.need), color = "dim"},
                },
                sort = {urgency = -job.priority, field = job.info.number, area = job.info.areaHa, work = key},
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
            {label = T("wrk_kpiCare"), value = tostring(careJobs), sub = T("wrk_kpiCareSub"), color = "info", icon = "drop"},
        },
        columns = {
            {key = "urgency", title = T("wrk_colUrgency"), w = 110, kind = "badge"},
            {key = "work", title = T("wrk_colWork"), w = 190},
            {key = "field", title = T("fld_colField"), w = 90},
            {key = "crop", title = T("fld_colCrop"), w = 130},
            {key = "area", title = T("fld_colArea"), w = 80, align = "right"},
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

local function buildByType(ctx)
    local per = {}
    local order = {}
    for _, job in ipairs(FASViewWork.getJobs()) do
        local key = job.need.key
        local entry = per[key]
        if entry == nil then
            entry = {key = key, jobs = {}, ha = 0, top = 0}
            per[key] = entry
            table.insert(order, entry)
        end
        table.insert(entry.jobs, job)
        entry.ha = entry.ha + job.info.areaHa
        entry.top = math.max(entry.top, job.priority)
    end
    local rows = {}
    for _, entry in ipairs(order) do
        local names = {}
        for i, job in ipairs(entry.jobs) do
            if i <= 6 then
                table.insert(names, job.info.name)
            end
        end
        local badge = urgency(entry.top)
        table.insert(rows, {
            key = entry.key,
            icon = FASFields.WORK_ICON[entry.key] or "work",
            cells = {
                work = FarmAssist.text("work_" .. entry.key),
                urgency = badge,
                fields = tostring(#entry.jobs),
                area = F.formatArea(entry.ha, 1),
                list = {text = table.concat(names, ", ") .. (#entry.jobs > 6 and " ..." or ""), color = "dim"},
            },
            sort = {urgency = -entry.top, fields = #entry.jobs, area = entry.ha},
        })
    end
    return {
        kpis = {
            {label = T("wrk_kpiKinds"), value = tostring(#order), sub = T("wrk_kpiKindsSub"), icon = "work"},
        },
        columns = {
            {key = "work", title = T("wrk_colWork"), w = 200},
            {key = "urgency", title = T("wrk_colUrgency"), w = 110, kind = "badge"},
            {key = "fields", title = T("wrk_colFields"), w = 80, align = "right"},
            {key = "area", title = T("fld_colArea"), w = 100, align = "right"},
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
                    table.insert(lines, {label = FASFields.displayName(job.info),
                        value = (job.info.crop ~= nil and job.info.crop.title or "-") .. "  ·  " .. F.formatArea(job.info.areaHa, 1)})
                end
            end
            local group = "all"
            for name, set in pairs(GROUPS) do
                if set[entry.key] then
                    group = name
                end
            end
            return {title = FarmAssist.text("work_" .. entry.key), sub = T("wrk_typeSub", #entry.jobs, F.formatArea(entry.ha, 1)),
                    icon = FASFields.WORK_ICON[entry.key] or "work", lines = lines,
                    actions = {{text = T("wrk_showJobs"), run = function(_, c2)
                        FASViewWork.pendingGroup = group
                        c2.open("work", "list")
                    end}}}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------

-- what is due in each month: harvests of what grows now, sowing of what is planned (this and next year)
local function buildSchedule(ctx)
    local now = F.now()
    local months = {}
    for i = 0, 11 do
        local period = (now.period - 1 + i) % 12 + 1
        months[i + 1] = {period = period, offset = i, harvest = {}, sow = {}, ha = 0}
    end
    for _, info in ipairs(FASFields.getOwn()) do
        local crop = info.crop
        if crop ~= nil and (info.growthKind == "growing" or info.growthKind == "ready" or info.growthKind == "prepare") then
            local harvest = FASCrops.getHarvest(crop)
            local first = FASCrops.monthsUntil(harvest, now.period)
            if first ~= nil then
                table.insert(months[first + 1].harvest, info)
                months[first + 1].ha = months[first + 1].ha + info.areaHa
            end
        end
        -- the next planned crop: this year's if the field is empty, else next year's
        local year = crop == nil and now.year or now.year + 1
        local planned = FASShared.getPlannedCrop(info.id, year)
        local plannedCrop = planned ~= nil and FASCrops.byName(planned) or nil
        if plannedCrop ~= nil then
            local first = FASCrops.monthsUntil(plannedCrop.sow, now.period)
            if first ~= nil then
                table.insert(months[first + 1].sow, {info = info, crop = plannedCrop})
            end
        end
    end
    local rows = {}
    for i, m in ipairs(months) do
        local hNames, sNames = {}, {}
        for _, info in ipairs(m.harvest) do
            table.insert(hNames, info.name)
        end
        for _, s in ipairs(m.sow) do
            table.insert(sNames, s.info.name .. " " .. s.crop.title)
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
            {label = T("wrk_kpiNextMonth"), value = tostring(#months[2].harvest + #months[2].sow), sub = F.periodName(months[2].period),
             color = "info", icon = "clock"},
        },
        columns = {
            {key = "month", title = T("wrk_colMonth"), w = 170},
            {key = "harvest", title = T("wrk_colHarvest")},
            {key = "ha", title = T("fld_colArea"), w = 90, align = "right"},
            {key = "sow", title = T("wrk_colSow")},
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
                table.insert(lines, {label = FASFields.displayName(info), value = T("wrk_harvestCrop", info.crop.title), color = "accent"})
            end
            for _, s in ipairs(m.sow) do
                table.insert(lines, {label = FASFields.displayName(s.info), value = FarmAssist.text("work_sowCrop", s.crop.title), color = "good"})
            end
            if #lines == 0 then
                table.insert(lines, {label = T("wrk_nothingDue"), value = ""})
            end
            return {title = F.periodName(m.period), sub = m.offset == 0 and T("ui_thisMonth") or T("ui_inMonths", m.offset),
                    icon = "calendar", lines = lines, notes = T("wrk_scheduleNote"),
                    actions = {{text = T("module_plan"), run = function(_, c2) c2.open("plan", "plan") end}}}
        end,
    }
end

FarmAssist.registerModule({
    id = "work",
    tabs = {
        {id = "list", build = buildList},
        {id = "bytype", build = buildByType},
        {id = "schedule", build = buildSchedule},
    },
    -- the side menu badge: urgent jobs
    badge = function()
        local n = 0
        for _, job in ipairs(FASViewWork.getJobs()) do
            if job.priority >= 80 then
                n = n + 1
            end
        end
        return n
    end,
})
