-- Fakes for Reports (scripts/data/FOReports.lua, scripts/views/FOViewReports.lua), loaded after tests/fakegame.lua.
-- Once the mission has started (the listeners' loadMap reset the server logs and this PC's briefings):
--   - three weeks of the server's daily farm health score for farm 1 (log "farmHealth"), so the trend has bars
--   - yesterday (day 51): part of field 1's wheat harvested, a repair at the workshop; today's daily machine entry
--     (day 52) shows the plow tractor badly damaged since yesterday (a breakdown)
--   - this PC kept the briefings of the last three days (their "today" part), one day is missing on purpose
-- fakegame.lua: now = year 2, period 6 (August), day 2 of 3, 08:25, monotonic day 52; the weather fake (home.lua)
-- brings rain in 4 hours.

local function seedHealth(today)
    if #FOServerLog.get("farmHealth", 1) > 0 then
        return
    end
    for k = 1, 21 do
        local day = today - 22 + k
        local wobble = ((day * 37) % 11) - 5
        local fields = math.max(20, math.min(100, 55 + k + wobble))
        local animals = math.max(20, math.min(100, 70 + wobble * 2))
        local machines = math.max(20, math.min(100, 90 - k))
        local storage = (day % 5 == 0) and 72 or 92
        local finances = math.min(100, 60 + k)
        local score = math.floor((fields * 30 + animals * 20 + machines * 15 + storage * 15 + finances * 20) / 100 + 0.5)
        local d = FOReports.dateOfDay(day)
        FOServerLog.append("farmHealth", 1, {s = score, p_fields = fields, p_animals = animals, p_machines = machines,
            p_storage = storage, p_finances = finances, y = d.year, p = d.period, d = d.dayInPeriod, day = day})
    end
end

local function seedYesterday(today)
    local yesterday = today - 1
    FOServerLog.append("harvest", 1, {fieldId = 1, farmlandId = 1, crop = "WHEAT", fill = "WHEAT", liters = 12400, ha = 1.3,
        fieldHa = 4.2, year = 2, period = 6, hour = 18, src = "combine", byproduct = false, day = yesterday})
    FOServerLog.append("fleetEvents", 1, {k = "repair", u = "vehicle04", nm = "Fendt 942 Vario", pr = 6350, dm = 0.42, day = yesterday})
    -- the plow tractor broke down yesterday: today's daily entry (taken at the start of the day) shows the damage
    FOServerLog.append("fleetDaily", 1, {k = "d", u = "vehicle06", y = 2, p = 6, h = 640, dm = 0.66, v = 59500, fu = 0, day = today})
end

local function seedBriefings(today)
    local function keep(day, hour, items)
        for _, item in ipairs(items) do
            item.sec = "t"
        end
        FOReports.briefings[day] = {day = day, hour = hour, items = items}
    end
    keep(today - 1, 6, {
        {k = "jobs", n = 4},
        {k = "job", need = "harvest", field = "Field 1", row = "f1_harvest"},
        {k = "job", need = "fertilize", field = "Field 2", row = "f2_fertilize"},
        {k = "weather", kn = true, wx = "SUN", wet = -1, sp = 18, sa = true, hv = 18, ha = true, hr = 6},
        {k = "contract", title = "Weed field 2", field = "Field 2", min = 1580, key = "cfake"},
    })
    keep(today - 2, 7, {
        {k = "jobs", n = 3},
        {k = "reminder", text = "Pay the vet", days = -1, key = "rfake"},
        {k = "weather", kn = true, wx = "CLOUDY", wet = 5, wt = "RAIN", sp = 5, sa = false, hv = 5, ha = false, hr = 7},
    })
    -- today - 3: not kept on this PC (the game was not running at 06:00): only yesterday's records
    keep(today - 4, 6, {
        {k = "jobs", n = 2},
        {k = "stock", title = "Total mixed ration", days = 1.5, key = "sfake"},
        {k = "weather", kn = true, wx = "RAIN", wet = 0, wt = "RAIN", sp = 0, sa = false, hv = 0, ha = false, hr = 6},
    })
end

Mission00.loadMission00Finished = Utils.appendedFunction(Mission00.loadMission00Finished, function()
    if FOReports == nil or FOServerLog == nil or FOServerLog.append == nil then
        return
    end
    local today = g_currentMission.environment.currentMonotonicDay
    seedHealth(today)
    seedYesterday(today)
    seedBriefings(today)
    FOData.invalidate()
end)
