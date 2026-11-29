-- FOReminders: the farm's own planning notes, shared by the farm's players through the server (FOShared kinds):
--   reminders (kind "reminder", Calendar > Schedule): a text for an in-game day (month + day, one year or every year),
--             optionally linked to a field or a module
--   goals     (kind "goal", Home > Goals): targets the farm sets itself, progress from live data, the day it was reached
-- Alert sources "reminders" (a reminder is due: Calendar) and "goals" (a goal was reached: Home), categories for the
-- settings notifyReminders / notifyGoals.
--
--   reminder data {text, period (1..12, 1 = March), day (1..days per month), year (0 = every year), fieldId (0 = none),
--                  module ("" = none), author, created (monotonic day), doneYear (0 = open, else the year it was done)}
--   FOReminders.getReminders(farmId)  -> {{gid, key = "r<gid>", data..., state ("due" | "overdue" | "upcoming" | "done"),
--                                        daysUntil, occurrenceYear}, ...} sorted by daysUntil
--   FOReminders.addReminder(data) / setReminderDone(entry, done) / moveReminder(entry, months) / removeReminder(gid)
--   FOReminders.dateText(entry), stateBadge(entry), linkText(entry)
--
--   goal data     {type (FOReminders.GOAL_TYPES), target, crop (fill type name: harvest / stock goals), start (the value
--                  when it was set: the loan), author, created (monotonic day), doneDay (0 = not reached), doneYear,
--                  donePeriod, doneDayInPeriod}
--   FOReminders.getGoals(farmId)      -> {{gid, key = "g<gid>", data..., now, fraction (0..1 or nil = unknown), reached,
--                                        title, nowText, targetText}, ...}
--   FOReminders.addGoal(data) / removeGoal(gid) / goalTitle(goal) / formatGoalValue(type, value)
--   A goal that reaches its target is marked with the day (one FOShared.put from the first PC that sees it); the alert
--   stays for that day and the next, so it pops up once.
--
-- Data used: FOShared (scripts/FOShared.lua), FOPlayers.farmSnapshot (balance, loan, land, animals, machines of a farm),
-- FOEconomy.getSummary().netWorth, FOStorage.getTotals() (stock goals), FOServerLog "harvest" of FOHarvestLog when it is
-- registered (entries {crop, fill, liters, byproduct}, per its header). Game API: only FarmOps.now() (environment.currentYear / currentPeriod /
-- currentDayInPeriod / daysPerPeriod / currentMonotonicDay, VS per FarmOps.lua).

FOReminders = FOReminders or {}
FOReminders.REMINDER_KIND = "reminder"
FOReminders.GOAL_KIND = "goal"
FOReminders.MAX_REMINDERS = 60
FOReminders.MAX_GOALS = 30
FOReminders.MAX_TEXT = 120
FOReminders.GOAL_ALERT_DAYS = 1
FOReminders.sentDone = {}

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

-- modules a reminder may link to (opens their first tab)
FOReminders.LINKS = {"fields", "work", "plan", "animals", "production", "storage", "machines", "contracts", "economy",
                     "market"}
local LINK_SET = {}
for _, id in ipairs(FOReminders.LINKS) do
    LINK_SET[id] = true
end

FOReminders.GOAL_TYPES = {"balance", "netWorth", "area", "fields", "animals", "machines", "loanFree", "harvest", "stock"}
local GOAL_SET = {}
for _, id in ipairs(FOReminders.GOAL_TYPES) do
    GOAL_SET[id] = true
end
FOReminders.GOAL_ICON = {balance = "coins", netWorth = "coins", area = "field", fields = "field", animals = "animal",
                         machines = "tractor", loanFree = "lock", harvest = "wheat", stock = "silo"}

---------------------------------------------------------------------------------------------------------------------
-- Shared kinds (validated by the server)
---------------------------------------------------------------------------------------------------------------------

local function isInt(v, lo, hi)
    v = tonumber(v)
    return v ~= nil and v == math.floor(v) and v >= lo and v <= hi
end

if FOShared ~= nil and FOShared.registerKind ~= nil then
    FOShared.registerKind(FOReminders.REMINDER_KIND, {max = FOReminders.MAX_REMINDERS, validate = function(record, data)
        if type(data.text) ~= "string" or data.text == "" or string.len(data.text) > FOReminders.MAX_TEXT * 4 then
            return false
        end
        if not isInt(data.period, 1, 12) or not isInt(data.day, 1, 31) or not isInt(data.year or 0, 0, 9999) then
            return false
        end
        if data.fieldId ~= nil and tonumber(data.fieldId) == nil then
            return false
        end
        return data.module == nil or data.module == "" or LINK_SET[data.module] == true
    end})
    FOShared.registerKind(FOReminders.GOAL_KIND, {max = FOReminders.MAX_GOALS, validate = function(record, data)
        if not GOAL_SET[data.type] then
            return false
        end
        local target = tonumber(data.target)
        if target == nil or target < 0 or target > 1e13 then
            return false
        end
        if (data.type == "harvest" or data.type == "stock") and (type(data.crop) ~= "string" or data.crop == "") then
            return false
        end
        return true
    end})
end

-- puts a change; false when it was refused here (no farm, or the shared store is missing)
local function put(kind, gid, data)
    if FOShared == nil or FOShared.put == nil or not F.hasFarm() then
        return false
    end
    return FOShared.put(kind, gid, data) == true
end

local function list(kind, farmId)
    if FOShared == nil or FOShared.list == nil then
        return {}
    end
    return FOShared.list(kind, farmId) or {}
end

local function copyData(entry, fields)
    local data = {}
    for _, key in ipairs(fields) do
        if entry[key] ~= nil then
            data[key] = entry[key]
        end
    end
    return data
end

local REMINDER_FIELDS = {"text", "period", "day", "year", "fieldId", "module", "author", "created", "doneYear"}
local GOAL_FIELDS = {"type", "target", "crop", "start", "author", "created", "doneDay", "doneYear", "donePeriod",
                     "doneDayInPeriod"}

---------------------------------------------------------------------------------------------------------------------
-- Reminders
---------------------------------------------------------------------------------------------------------------------

-- a calendar day as a number (year, month, day of month), for comparing; d = days per month
local function dayIndex(year, period, day, d)
    return ((year - 1) * 12 + (period - 1)) * d + (math.min(day, d) - 1)
end

-- state and days until the reminder (negative = overdue) for the date now
local function reminderState(r, now)
    local d = math.max(now.daysPerPeriod or 1, 1)
    local nowIndex = dayIndex(now.year, now.period, now.day, d)
    local period, day = tonumber(r.period) or 1, tonumber(r.day) or 1
    local year = tonumber(r.year) or 0
    local doneYear = tonumber(r.doneYear) or 0
    if year > 0 then
        local diff = dayIndex(year, period, day, d) - nowIndex
        if doneYear > 0 then
            return "done", diff, year
        elseif diff > 0 then
            return "upcoming", diff, year
        elseif diff == 0 then
            return "due", 0, year
        end
        return "overdue", diff, year
    end
    -- every year: due from its day to the end of its month, unless done this year
    local diff = dayIndex(now.year, period, day, d) - nowIndex
    if doneYear >= now.year then
        return "done", dayIndex(now.year + 1, period, day, d) - nowIndex, now.year
    elseif diff > 0 then
        return "upcoming", diff, now.year
    elseif period == now.period then
        return diff == 0 and "due" or "overdue", diff, now.year
    end
    return "upcoming", dayIndex(now.year + 1, period, day, d) - nowIndex, now.year + 1
end

FOReminders.STATE_ORDER = {overdue = 0, due = 1, upcoming = 2, done = 3}
FOReminders.STATE_COLOR = {overdue = "bad", due = "warn", upcoming = "info", done = "good"}

function FOReminders.getReminders(farmId)
    local now = F.now()
    local out = {}
    for _, r in ipairs(list(FOReminders.REMINDER_KIND, farmId)) do
        r.key = "r" .. tostring(r.gid)
        r.state, r.daysUntil, r.occurrenceYear = reminderState(r, now)
        r.fieldId = tonumber(r.fieldId)
        if r.fieldId ~= nil and r.fieldId <= 0 then
            r.fieldId = nil
        end
        if r.module == "" then
            r.module = nil
        end
        table.insert(out, r)
    end
    F.sortBy(out, function(r) return (FOReminders.STATE_ORDER[r.state] or 9) * 100000 + (r.daysUntil or 0) end)
    return out
end

function FOReminders.getReminder(gid, farmId)
    for _, r in ipairs(FOReminders.getReminders(farmId)) do
        if tostring(r.gid) == tostring(gid) then
            return r
        end
    end
    return nil
end

function FOReminders.addReminder(data)
    if #list(FOReminders.REMINDER_KIND) >= FOReminders.MAX_REMINDERS then
        return false
    end
    data.created = data.created or F.now().monotonicDay
    data.doneYear = data.doneYear or 0
    data.year = data.year or 0
    data.fieldId = data.fieldId or 0
    data.module = data.module or ""
    return put(FOReminders.REMINDER_KIND, nil, data)
end

function FOReminders.setReminderDone(entry, done)
    local data = copyData(entry, REMINDER_FIELDS)
    data.doneYear = done and (entry.occurrenceYear or F.now().year) or 0
    return put(FOReminders.REMINDER_KIND, entry.gid, data)
end

-- moves a reminder by whole months (it opens again)
function FOReminders.moveReminder(entry, months)
    local data = copyData(entry, REMINDER_FIELDS)
    local period = (tonumber(data.period) or 1) - 1 + (months or 1)
    local year = tonumber(data.year) or 0
    if year > 0 then
        year = year + math.floor(period / 12)
        data.year = math.max(year, 1)
    end
    data.period = period % 12 + 1
    data.doneYear = 0
    return put(FOReminders.REMINDER_KIND, entry.gid, data)
end

function FOReminders.removeReminder(gid)
    if FOShared == nil or FOShared.remove == nil or not F.hasFarm() then
        return false
    end
    return FOShared.remove(FOReminders.REMINDER_KIND, gid) == true
end

-- "June 2 · Y3" / "every year: June 2"
function FOReminders.dateText(r)
    local now = F.now()
    local text = F.periodName(tonumber(r.period) or 1)
    if (now.daysPerPeriod or 1) > 1 then
        text = text .. " " .. tostring(math.min(tonumber(r.day) or 1, now.daysPerPeriod))
    end
    local year = tonumber(r.year) or 0
    if year > 0 then
        return text .. "  ·  " .. T("ui_yearShort", year)
    end
    return T("cal_remEveryYear", text)
end

function FOReminders.stateBadge(r)
    return {text = T("cal_remState_" .. tostring(r.state)), color = FOReminders.STATE_COLOR[r.state] or "info"}
end

-- "in 3 days" / "today" / "2 days late"
function FOReminders.whenText(r)
    local n = r.daysUntil or 0
    if r.state == "done" then
        return T("cal_remDoneText")
    elseif n == 0 then
        return T("cal_remToday")
    elseif n > 0 then
        return T("cal_remInDays", n)
    end
    return T("cal_remLate", -n)
end

-- what the reminder links to, or nil
function FOReminders.linkText(r)
    if r.fieldId ~= nil then
        local info = FOFields ~= nil and FOFields.byId ~= nil and FOFields.byId(r.fieldId) or nil
        return info ~= nil and FOFields.displayName(info) or T("ui_field", tostring(r.fieldId))
    elseif r.module ~= nil and F.getModule(r.module) ~= nil then
        return F.moduleTitle(F.getModule(r.module))
    end
    return nil
end

if FOData ~= nil and FOData.registerAlertSource ~= nil then
    FOData.registerAlertSource("reminders", function()
        local alerts = {}
        for _, r in ipairs(FOReminders.getReminders()) do
            if r.state == "due" or r.state == "overdue" then
                table.insert(alerts, {key = "rem_" .. tostring(r.gid) .. "_" .. tostring(r.occurrenceYear),
                    severity = FOData.SEVERITY_WARN, module = "calendar", tab = "schedule", rowKey = r.key, icon = "clock",
                    title = T(r.state == "due" and "cal_remAlertDue" or "cal_remAlertLate", tostring(r.text)),
                    text = T("cal_remAlertText", FOReminders.dateText(r), tostring(r.author or "-"))})
            end
        end
        return alerts
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Goals
---------------------------------------------------------------------------------------------------------------------

local function fillTypeIndexOf(name)
    if name == nil or g_fillTypeManager == nil or g_fillTypeManager.getFillTypeIndexByName == nil then
        return nil
    end
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

-- liters of a fill type harvested since a day, from the server's harvest log (FOHarvestLog: entries {crop = fruit type
-- name, fill = fill type name, liters, byproduct}); nil when there is no such log
local function harvestedSince(fillTypeName, day, farmId)
    if FOServerLog == nil or FOServerLog.defs == nil or FOServerLog.defs.harvest == nil or FOServerLog.get == nil then
        return nil
    end
    local sum = 0
    for _, e in ipairs(FOServerLog.get("harvest", farmId) or {}) do
        local match = e.fill == fillTypeName or e.crop == fillTypeName
        if match and e.byproduct ~= true and (tonumber(e.day) or 0) >= (tonumber(day) or 0) then
            sum = sum + (tonumber(e.liters) or 0)
        end
    end
    return sum
end

function FOReminders.formatGoalValue(goalType, value)
    if value == nil then
        return "-"
    end
    if goalType == "balance" or goalType == "netWorth" or goalType == "loanFree" then
        return F.formatMoney(value)
    elseif goalType == "area" then
        return F.formatArea(value, 1)
    elseif goalType == "harvest" or goalType == "stock" then
        return F.formatVolumeShort(value)
    end
    return F.formatNumber(value, 0)
end

function FOReminders.goalTitle(g)
    local target = FOReminders.formatGoalValue(g.type, tonumber(g.target))
    if g.type == "harvest" or g.type == "stock" then
        return T("home_goal_" .. g.type, target, F.getFillTypeTitle(fillTypeIndexOf(g.crop)))
    elseif g.type == "loanFree" then
        return T("home_goal_loanFree")
    end
    return T("home_goal_" .. tostring(g.type), target)
end

-- the value a goal type has now for the farm (snapshot = FOPlayers.farmSnapshot), nil when unknown
function FOReminders.currentValue(goalType, g, snapshot, farmId)
    if snapshot == nil then
        return nil
    end
    if goalType == "balance" then
        return snapshot.balance
    elseif goalType == "netWorth" then
        local summary = FOEconomy ~= nil and FOEconomy.getSummary ~= nil and FOEconomy.getSummary() or nil
        return summary ~= nil and summary.netWorth or nil
    elseif goalType == "area" then
        return snapshot.areaHa
    elseif goalType == "fields" then
        return snapshot.fields
    elseif goalType == "animals" then
        return snapshot.animals
    elseif goalType == "machines" then
        return snapshot.machines
    elseif goalType == "loanFree" then
        return snapshot.loan
    elseif goalType == "harvest" and g ~= nil then
        return harvestedSince(g.crop, g.created, farmId)
    elseif goalType == "stock" and g ~= nil then
        local totals = FOStorage ~= nil and FOStorage.getTotals ~= nil and FOStorage.getTotals() or nil
        local index = fillTypeIndexOf(g.crop)
        if type(totals) ~= "table" or index == nil then
            return nil
        end
        return totals[index] or 0
    end
    return nil
end

local function progressOf(g, value)
    local target = tonumber(g.target) or 0
    if value == nil then
        return nil
    end
    if g.type == "loanFree" then
        local start = tonumber(g.start) or 0
        if value <= 0.5 then
            return 1
        end
        return start > 0 and F.clamp((start - value) / start, 0, 0.99) or 0
    end
    if target <= 0 then
        return 1
    end
    return F.clamp(value / target, 0, 1)
end

function FOReminders.getGoals(farmId)
    farmId = farmId or F.getFarmId()
    local goals = list(FOReminders.GOAL_KIND, farmId)
    if #goals == 0 then
        return goals
    end
    local snapshot = FOPlayers ~= nil and FOPlayers.farmSnapshot ~= nil and FOPlayers.farmSnapshot(farmId) or nil
    local now = F.now()
    local out = {}
    for _, g in ipairs(goals) do
        g.key = "g" .. tostring(g.gid)
        g.now = FOReminders.currentValue(g.type, g, snapshot, farmId)
        g.fraction = progressOf(g, g.now)
        g.doneDay = tonumber(g.doneDay) or 0
        g.reached = g.doneDay > 0 or (g.fraction ~= nil and g.fraction >= 1)
        g.title = FOReminders.goalTitle(g)
        g.nowText = FOReminders.formatGoalValue(g.type, g.now)
        g.targetText = g.type == "loanFree" and FOReminders.formatGoalValue(g.type, 0) or FOReminders.formatGoalValue(g.type, tonumber(g.target))
        -- reached now: remember the day (once per PC and goal; the server keeps it for everybody)
        if g.doneDay == 0 and g.fraction ~= nil and g.fraction >= 1 and not FOReminders.sentDone[g.gid] and farmId == F.getFarmId() then
            FOReminders.sentDone[g.gid] = true
            local data = copyData(g, GOAL_FIELDS)
            data.doneDay, data.doneYear, data.donePeriod, data.doneDayInPeriod = now.monotonicDay, now.year, now.period, now.day
            put(FOReminders.GOAL_KIND, g.gid, data)
            g.justReached = true
        end
        table.insert(out, g)
    end
    F.sortBy(out, function(g) return (g.reached and 1 or 0) * 10 - (g.fraction or 0) end)
    return out
end

function FOReminders.getGoal(gid, farmId)
    for _, g in ipairs(FOReminders.getGoals(farmId)) do
        if tostring(g.gid) == tostring(gid) then
            return g
        end
    end
    return nil
end

function FOReminders.addGoal(data)
    if #list(FOReminders.GOAL_KIND) >= FOReminders.MAX_GOALS then
        return false
    end
    local now = F.now()
    data.created = data.created or now.monotonicDay
    data.doneDay = 0
    if data.type == "loanFree" then
        local snapshot = FOPlayers ~= nil and FOPlayers.farmSnapshot ~= nil and FOPlayers.farmSnapshot(F.getFarmId()) or nil
        data.start = snapshot ~= nil and snapshot.loan or 0
        data.target = 0
    end
    return put(FOReminders.GOAL_KIND, nil, data)
end

function FOReminders.setGoalTarget(g, target)
    local data = copyData(g, GOAL_FIELDS)
    data.target = target
    data.doneDay, data.doneYear, data.donePeriod, data.doneDayInPeriod = 0, 0, 0, 0
    FOReminders.sentDone[g.gid] = nil
    return put(FOReminders.GOAL_KIND, g.gid, data)
end

function FOReminders.removeGoal(gid)
    if FOShared == nil or FOShared.remove == nil or not F.hasFarm() then
        return false
    end
    return FOShared.remove(FOReminders.GOAL_KIND, gid) == true
end

-- "Y2 · Jun 2" of the day a goal was reached
function FOReminders.doneText(g)
    if (tonumber(g.doneDay) or 0) <= 0 then
        return nil
    end
    return FOHistory ~= nil and FOHistory.formatStamp ~= nil
        and FOHistory.formatStamp({year = tonumber(g.doneYear), period = tonumber(g.donePeriod) or 1,
                                   dayInPeriod = tonumber(g.doneDayInPeriod) or 1}) or tostring(g.doneDay)
end

if FOData ~= nil and FOData.registerAlertSource ~= nil then
    FOData.registerAlertSource("goals", function()
        local alerts = {}
        local today = F.now().monotonicDay
        for _, g in ipairs(FOReminders.getGoals()) do
            local fresh = g.justReached or (g.doneDay > 0 and today - g.doneDay <= FOReminders.GOAL_ALERT_DAYS)
            if g.reached and fresh then
                table.insert(alerts, {key = "goal_done_" .. tostring(g.gid), severity = FOData.SEVERITY_WARN, module = "home",
                    tab = "goals", rowKey = g.key, icon = "star", title = T("home_goalAlert", g.title),
                    text = T("home_goalAlertText", g.nowText)})
            end
        end
        return alerts
    end)
end
