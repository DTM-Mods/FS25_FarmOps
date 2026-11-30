-- FOReports: the data of the Reports module (scripts/views/FOViewReports.lua).
--   Morning briefing  FOReports.getBriefing(day) -> {day, date, items, headline, live, stored} or nil (nil: a day in the
--                     future, more than BRIEFING_DAYS - 1 days back, or nothing known about it). "Yesterday" comes from
--                     the server logs (FOMoneyLog, FOHarvestLog, FOSnapshots, FOFleetLog), "today" from the live readers
--                     (FOReminders, FOFields needs, FOContracts, the weather, FOStorage stock-out, FOAdvisor price
--                     alerts). At the hour of the setting repBriefingHour (default 6) the day's "today" part is kept on
--                     this PC (modSettings/FS25_FarmOps/reports/<savegame>.xml, the last BRIEFING_DAYS days) and, with
--                     the setting notifyBriefing, goes out as one notification (FONotify, category "briefing").
--                     Items are flat tables {sec = "y" | "t", k = kind, ...}; FOReports.describe(item) gives their texts.
--   Year review       FOReports.getYears() / FOReports.getYearReview(year): money, harvests, animals, productions,
--                     machines and contracts of one in-game year, read from the server logs.
--   Farm health       FOReports.getHealth() -> {score, parts = {{id, score, weight, share, reasons = {{label, value,
--                     color}}}}, tips = {{text, points, module, tab, rowKey, part, icon}}} for the player's farm;
--                     FOReports.computeHealth(farmId) for any farm (the daily sampler of the server log "farmHealth":
--                     {s = score, p_<part> = part score, y, p, d}); FOReports.getHealthHistory(), getHealthTrend(days).
--   Field results     FOReports.getFieldResults() -> {[fieldId] = {info, seasons = {{season, value}}, last, avgProfit,
--                     avgRatio, trend, bestCrop, lastWork}}: the harvest value per ha at today's best price minus the
--                     input costs per ha (FOAdvisor.getCropCosts when the Advisor has them, else FOReports.cropCosts'
--                     own estimate), and the days since the last field work.
-- Everything here is read-only. Money, yields and scores that are worked out (not read from the game) are estimates and
-- the views say so.
--
-- Health score: five parts, each 0..100, weighted fields 30, animals 20, machines 15, storage 15, finances 20; a part
-- the farm doesn't have (no animals, no storage) is left out and the others count more.
--   fields    share of the own field area without an urgent job (lime, fertilizer, weeds, a withered crop, a ripe crop
--             in the last month of its harvest window)
--   animals   per building (each building counts the same): productivity 50 %, food for 7+ days 30 %, water for
--             3+ days 20 %
--   machines  per machine: damage 70 % (full up to 10 % damage, nothing from 60 %), fuel 30 % (full from 20 % fuel)
--   storage   100 minus points for goods that are out (25) or run out within the stock-out setting (20) or a week (8),
--             and silos that are full (15) or nearly full (5)
--   finances  cash buffer 60 % (3 months of the coming running costs = full; FOEconomy's forecast on the player's PC,
--             the money log's average elsewhere; capped at 25 when the forecast dips below zero), result trend 40 %
--             (the last 3 finished months' operating result against their income: -20 % = 0, 0 = 50, +20 % = 100)
-- A tip's points = how much the total score rises when that one thing is done (the part's gain x the part's share).
--
-- Game API (VS = game source scratchpad/gs/dataS/scripts, file:line; MOD = other mods use it so; UNV = unverified):
--   environment.weather:getCurrentWeatherType()                    MOD (ExtendedGameInfoDisplay extendedgameinfodisplay.lua:51)
--   environment.weather:getNextWeatherType(monotonicDay, dayTime)  MOD (ExtendedGameInfoDisplay :55, DigitalDTM
--                                                                  StorageMonitor.lua:2429); the day / time wrap is our own
--   environment.weather.forecast:getCurrentWeather() / getHourlyForecast(hours) {weatherType, windSpeed}
--                                                                  UNV (FS22 names): used only when they exist
--   environment.weather:getRainFallScale() (>= 0.02 = wet)          VS vehicles/specializations/Combine.lua:1499
--   environment.weather.windUpdater:addWindChangedListener(obj) -> obj:setWindValues(dirX, dirZ, velocity, cirrus)
--                                                                  VS placeables/specializations/PlaceableBoatyard.lua:265
--   g_weatherTypeManager:getWeatherTypeByIndex(i).name, WeatherType[name]   MOD (DigitalDTM StorageMonitor)
--   g_fillTypeManager:getFillTypeIndexByName(name)                 VS (used the same way by FOSnapshots, FOHarvestLog)
--   XMLFile.create / XMLFile.loadIfExists, :getString / :getInt / :setString / :setInt / :save / :delete
--                                                                  VS field/FieldManager.lua:386, 433 (as FOHistory)
--   fileExists(path), createFolder(path)                           MOD (FOHistory, FONotify do the same)
--   addModEventListener({loadMap, update, draw, deleteMap})         MOD (every mod; FOSnapshots, FOFleetLog)
--   g_dedicatedServer (nil on a player's PC), g_time               MOD (FOMain, FONotify)
-- Everything else through FarmOps's readers (their headers list what they use).

FOReports = FOReports or {}
FOReports.HEALTH_LOG = "farmHealth"
FOReports.HEALTH_MAX = 400
FOReports.BRIEFING_DAYS = 8            -- today and the 7 days before
FOReports.CHECK_MS = 2000
FOReports.CLIENT_WAIT_MS = 8000        -- a client asks the server for the newest log entries first
FOReports.PARTS = {"fields", "animals", "machines", "storage", "finances"}
FOReports.WEIGHTS = {fields = 30, animals = 20, machines = 15, storage = 15, finances = 20}
FOReports.PART_ICON = {fields = "field", animals = "animal", machines = "tractor", storage = "silo", finances = "coins"}
FOReports.PART_LINK = {fields = {"work", "list"}, animals = {"animals", "barns"}, machines = {"machines", "attention"},
                       storage = {"storage", "forecast"}, finances = {"economy", "overview"}}
FOReports.FIELD_URGENT = {lime = true, fertilize = true, weed = true, clear = true}
FOReports.FOOD_DAYS = 7
FOReports.WATER_DAYS = 3
FOReports.BUFFER_MONTHS = 3
FOReports.MAX_TIPS = 15

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local function num(v)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then
        return nil
    end
    return n
end

local function clamp01(v)
    return F.clamp(v or 0, 0, 1)
end

local function setting(key, default)
    if FOSettings == nil or FOSettings.get == nil then
        return default
    end
    local value = FOSettings.get(key)
    if value == nil then
        return default
    end
    return value
end

local function fillIndex(name)
    if name == nil or g_fillTypeManager == nil or g_fillTypeManager.getFillTypeIndexByName == nil then
        return nil
    end
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

local function sameId(a, b)
    return a ~= nil and b ~= nil and tostring(a) == tostring(b)
end

function FOReports.reset()
    FOReports.briefings = {}           -- [day] = {day, hour, items} the "today" part kept on this PC
    FOReports.lastBriefingDay = nil
    FOReports.pendingDay = nil
    FOReports.pendingAt = nil
    FOReports.timer = 0
    FOReports.loaded = false
end
FOReports.reset()

---------------------------------------------------------------------------------------------------------------------
-- Settings (group "reports": Settings > Modules)
---------------------------------------------------------------------------------------------------------------------

if FOSettings ~= nil and FOSettings.register ~= nil then
    FOSettings.register({key = "notifyBriefing", kind = "bool", default = true, group = "reports"})
    FOSettings.register({key = "repBriefingHour", kind = "choice", default = 6, choices = {4, 5, 6, 7, 8, 9, 10, 12},
        group = "reports", show = function(v) return F.formatClock({hour = v, minute = 0}) end})
end

---------------------------------------------------------------------------------------------------------------------
-- Days
---------------------------------------------------------------------------------------------------------------------

-- the calendar date of a monotonic day (counted back from today with the current days per month)
function FOReports.dateOfDay(day)
    local now = F.now()
    local dpp = math.max(now.daysPerPeriod or 1, 1)
    local index = ((now.year - 1) * 12 + (now.period - 1)) * dpp + (now.day - 1) - ((now.monotonicDay or 0) - (day or 0))
    local month = math.floor(index / dpp)
    return {day = day, year = math.floor(month / 12) + 1, period = month % 12 + 1, dayInPeriod = index % dpp + 1,
            daysPerPeriod = dpp}
end

-- "Aug 2" (short) / "August 2"; "Y1" in front when it is not this year
function FOReports.dayLabel(day, short)
    local d = FOReports.dateOfDay(day)
    local text = F.periodName(d.period, short ~= false)
    if d.daysPerPeriod > 1 then
        text = text .. " " .. tostring(d.dayInPeriod)
    end
    if d.year ~= F.now().year then
        text = T("ui_yearShort", d.year) .. " " .. text
    end
    return text
end

local function clock(hour)
    return F.formatClock({hour = math.floor(hour or 0) % 24, minute = 0})
end
FOReports.clock = clock

---------------------------------------------------------------------------------------------------------------------
-- Weather of today (read only; the same game functions as Calendar > Weather)
---------------------------------------------------------------------------------------------------------------------

local HOUR_MS = 3600000
local DAY_MS = 24 * HOUR_MS
local WET = {RAIN = true, SNOW = true, HAIL = true, THUNDER = true, STORM = true, TWISTER = true}
FOReports.WEATHER_ICON = {SUN = "sun", CLOUDY = "cloud", RAIN = "rain", SNOW = "snow", FOG = "cloud", HAIL = "rain",
                          THUNDER = "bolt", STORM = "bolt", TWISTER = "bolt"}
FOReports.WEATHER_TEXT = {SUN = "rep_wx_sun", CLOUDY = "rep_wx_cloudy", RAIN = "rep_wx_rain", SNOW = "rep_wx_snow",
                          FOG = "rep_wx_fog", HAIL = "rep_wx_storm", THUNDER = "rep_wx_storm", STORM = "rep_wx_storm",
                          TWISTER = "rep_wx_storm"}

-- the wind (m/s): the game tells the listeners of its wind updater
FOReportsWind = FOReportsWind or {velocity = nil, updater = nil}
function FOReportsWind:setWindValues(dirX, dirZ, velocity, cirrus)
    self.velocity = tonumber(velocity)
end

local function currentWind(weather)
    local updater = weather.windUpdater
    if type(updater) ~= "table" then
        return nil
    end
    if FOReportsWind.updater ~= updater and updater.addWindChangedListener ~= nil then
        FOReportsWind.updater = updater
        FOReportsWind.velocity = nil
        updater:addWindChangedListener(FOReportsWind)
    end
    return FOReportsWind.velocity
end

-- "SUN", "RAIN", ... from the game's index, table or name
local function weatherName(value)
    local name = nil
    if type(value) == "string" then
        name = value
    elseif type(value) == "table" then
        name = value.name
    elseif type(value) == "number" then
        local manager = g_weatherTypeManager
        if manager ~= nil and manager.getWeatherTypeByIndex ~= nil then
            local wt = manager:getWeatherTypeByIndex(value)
            if type(wt) == "table" then
                name = wt.name
            end
        end
        if name == nil and type(WeatherType) == "table" then
            for k, v in pairs(WeatherType) do
                if v == value and type(k) == "string" then
                    name = k
                end
            end
        end
    end
    return name ~= nil and string.upper(tostring(name)) or nil
end

-- the weather h hours from now: type name, wind (m/s or nil)
local function hourAhead(weather, env, h)
    local typeName, wind = nil, nil
    if h == 0 and weather.getCurrentWeatherType ~= nil then
        typeName = weatherName(weather:getCurrentWeatherType())
    end
    local forecast = type(weather.forecast) == "table" and weather.forecast or nil
    local data = nil
    if forecast ~= nil then
        if h == 0 and forecast.getCurrentWeather ~= nil then
            data = forecast:getCurrentWeather()
        elseif h > 0 and forecast.getHourlyForecast ~= nil then
            data = forecast:getHourlyForecast(h)
        end
    end
    if type(data) == "table" then
        typeName = typeName or weatherName(data.weatherType)
        wind = num(data.windSpeed) or num(data.windVelocity)
    end
    if typeName == nil and weather.getNextWeatherType ~= nil then
        local dayTime = (num(env.dayTime) or 0) + h * HOUR_MS
        local day = num(env.currentMonotonicDay) or 0
        while dayTime >= DAY_MS do
            dayTime, day = dayTime - DAY_MS, day + 1
        end
        typeName = weatherName(weather:getNextWeatherType(day, dayTime))
    end
    if h == 0 then
        wind = wind or currentWind(weather)
        local rain = weather.getRainFallScale ~= nil and num(weather:getRainFallScale()) or nil
        if rain ~= nil and rain >= 0.02 and (typeName == nil or not WET[typeName]) then
            typeName = "RAIN"
        end
    end
    return typeName, wind
end

-- today's weather: {known, now (type), wind, hour, wetIn (hours until it gets wet, within 24 h; nil = dry),
-- wetType, spray / harvest (hours from now that suit it, today), sprayAll / harvestAll (until the end of the day)}
function FOReports.readWeather()
    return FOData.cached("reports.weather", 5000, function()
        local env = F.getEnvironment()
        local weather = env ~= nil and env.weather or nil
        local now = F.now()
        local w = {known = false, hour = now.hour, spray = 0, harvest = 0, sprayAll = false, harvestAll = false}
        if type(weather) ~= "table" then
            return w
        end
        local left = 23 - now.hour
        local maxWind = num(setting("calSprayWind", 5)) or 5
        local sprayOpen, harvestOpen = true, true
        for h = 0, 24 do
            local typeName, wind = hourAhead(weather, env, h)
            if h == 0 then
                w.now, w.wind, w.known = typeName, wind, typeName ~= nil
            end
            local wet = typeName ~= nil and WET[typeName] == true
            if wet and w.wetIn == nil then
                w.wetIn, w.wetType = h, typeName
            end
            if h <= left then
                if sprayOpen and typeName ~= nil and not wet and (wind == nil or wind <= maxWind) then
                    w.spray = w.spray + 1
                else
                    sprayOpen = false
                end
                if harvestOpen and typeName ~= nil and not wet then
                    w.harvest = w.harvest + 1
                else
                    harvestOpen = false
                end
            end
        end
        w.sprayAll = sprayOpen and w.known
        w.harvestAll = harvestOpen and w.known
        return w
    end)
end

-- "rain from 14:00" / "dry all day" / "wet now"
function FOReports.weatherHeadline(w)
    if w == nil or not w.known then
        return T("rep_wxUnknown")
    elseif w.wetIn == nil then
        return T("rep_wxDry")
    elseif w.wetIn == 0 then
        return T("rep_wxWetNow")
    end
    local key = "rep_wxStormFrom"
    if w.wetType == "RAIN" then
        key = "rep_wxRainFrom"
    elseif w.wetType == "SNOW" then
        key = "rep_wxSnowFrom"
    end
    return T(key, clock((w.hour or 0) + w.wetIn))
end

-- "spraying until 12:00" / "spraying all day" / "no spraying now"
function FOReports.windowText(kind, hours, all, hour)
    if all then
        return T("rep_win_" .. kind .. "All")
    elseif (hours or 0) <= 0 then
        return T("rep_win_" .. kind .. "None")
    end
    return T("rep_win_" .. kind .. "Until", clock((hour or 0) + hours))
end

function FOReports.weatherTypeText(typeName)
    local key = typeName ~= nil and FOReports.WEATHER_TEXT[typeName] or nil
    return T(key or "rep_wx_unknown")
end

---------------------------------------------------------------------------------------------------------------------
-- Morning briefing: "yesterday" from the server logs
---------------------------------------------------------------------------------------------------------------------

-- the newest daily sample taken on `day` or the day before (samples are taken at the start of a day and describe the
-- day before), and the one before it
local function sampleFor(list, day)
    for i = #list, 1, -1 do
        local s = list[i]
        if (s.day or 0) <= day then
            if (s.day or 0) < day - 1 then
                return nil, nil
            end
            return s, list[i - 1]
        end
    end
    return nil, nil
end
FOReports.sampleFor = sampleFor

-- animals that left between two animal samples (sold, died or moved out): the drops per building and kind
function FOReports.animalLosses(before, after)
    local function counts(snap)
        local out = {}
        for _, barn in ipairs(snap ~= nil and snap.barns or {}) do
            if #barn.kinds > 0 then
                for _, kind in ipairs(barn.kinds) do
                    local key = tostring(barn.key) .. "/" .. tostring(kind.name)
                    out[key] = (out[key] or 0) + (kind.count or 0)
                end
            else
                out[tostring(barn.key)] = (out[tostring(barn.key)] or 0) + (barn.count or 0)
            end
        end
        return out
    end
    local a, b = counts(before), counts(after)
    local lost = 0
    for key, n in pairs(a) do
        lost = lost + math.max(n - (b[key] or 0), 0)
    end
    return lost
end

local function moneyOfDay(farmId, day, items)
    if FOMoneyLog == nil or FOMoneyLog.getEntries == nil then
        return
    end
    local inc, exp, inv, n = 0, 0, 0, 0
    for _, e in ipairs(FOMoneyLog.getEntries(farmId) or {}) do
        if e.day == day and type(e.a) == "number" then
            n = n + 1
            local area = FOMoneyLog.areaOf ~= nil and FOMoneyLog.areaOf(e.s or "other") or "other"
            if area == "investments" then
                inv = inv + e.a
            elseif e.a > 0 then
                inc = inc + e.a
            else
                exp = exp + e.a
            end
        end
    end
    if n > 0 then
        table.insert(items, {sec = "y", k = "money", inc = F.round(inc, 0), exp = F.round(exp, 0), inv = F.round(inv, 0)})
    end
end

local function harvestOfDay(farmId, day, items)
    if FOHarvestLog == nil or FOHarvestLog.getEntries == nil then
        return
    end
    local byCrop, order = {}, {}
    for _, e in ipairs(FOHarvestLog.getEntries(farmId) or {}) do
        if e.day == day and e.byproduct ~= true and type(e.crop) == "string" and e.crop ~= "" then
            local c = byCrop[e.crop]
            if c == nil then
                c = {crop = e.crop, liters = 0, ha = 0, fieldHa = 0, fields = {}, count = 0}
                byCrop[e.crop] = c
                table.insert(order, c)
            end
            c.liters = c.liters + (num(e.liters) or 0)
            c.ha = c.ha + (num(e.ha) or 0)
            local key = tostring(e.fieldId)
            if not c.fields[key] then
                c.fields[key] = true
                c.count = c.count + 1
                c.fieldHa = c.fieldHa + (num(e.fieldHa) or 0)
            end
        end
    end
    F.sortBy(order, function(c) return c.liters end, true)
    for i, c in ipairs(order) do
        if i > 4 then
            break
        end
        local area = c.ha > 0.01 and c.ha or c.fieldHa
        table.insert(items, {sec = "y", k = "harvest", crop = c.crop, liters = F.round(c.liters, 0), ha = F.round(area, 2),
                             fields = c.count})
    end
end

local function animalsOfDay(farmId, day, items)
    if FOSnapshots == nil or FOSnapshots.getAnimals == nil then
        return
    end
    local snap, before = sampleFor(FOSnapshots.getAnimals(farmId) or {}, day)
    if snap == nil then
        return
    end
    table.insert(items, {sec = "y", k = "animals", born = snap.births or 0, lost = before ~= nil and FOReports.animalLosses(before, snap) or 0,
                         count = snap.total or 0})
end

local function productionOfDay(farmId, day, items)
    if FOSnapshots == nil or FOSnapshots.getProduction == nil then
        return
    end
    local snap = sampleFor(FOSnapshots.getProduction(farmId) or {}, day)
    if snap == nil or #(snap.recipes or {}) == 0 then
        return
    end
    table.insert(items, {sec = "y", k = "production", profit = F.round(snap.profit or 0, 0), value = F.round(snap.value or 0, 0)})
end

-- machine names by the server's unique id (the fleet now, else the name the log kept)
local function machineNames(farmId)
    local names = {}
    if FOFleet ~= nil and FOFleet.getAll ~= nil and FOFleetLog ~= nil and FOFleetLog.uidOf ~= nil and farmId == F.getFarmId() then
        for _, e in ipairs(FOFleet.getAll() or {}) do
            local uid = FOFleetLog.uidOf(e)
            if uid ~= nil then
                names[uid] = e.name
            end
        end
    end
    if FOFleetLog ~= nil and FOFleetLog.getHistory ~= nil then
        for uid, h in pairs(FOFleetLog.getHistory(farmId) or {}) do
            if names[uid] == nil and h.name ~= nil then
                names[uid] = h.name
            end
        end
    end
    return names
end

local function machinesOfDay(farmId, day, items)
    if FOFleetLog == nil or FOFleetLog.getDaily == nil or FOFleetLog.getEvents == nil then
        return
    end
    local names = machineNames(farmId)
    local limit = FOFleet ~= nil and FOFleet.ALERT_DAMAGE or 0.6
    -- broke down: the damage crossed the alert limit between the last two daily entries (taken at the start of a day)
    local last, before = {}, {}
    for _, entry in ipairs(FOFleetLog.getDaily(farmId) or {}) do
        if entry.u ~= nil and (entry.day or 0) <= day then
            before[entry.u] = last[entry.u]
            last[entry.u] = entry
        end
    end
    local broke = {}
    for uid, entry in pairs(last) do
        local prev = before[uid]
        if (entry.day or 0) >= day - 1 and prev ~= nil and (num(entry.dm) or 0) >= limit and (num(prev.dm) or 0) < limit then
            table.insert(broke, {sec = "y", k = "broke", name = tostring(names[uid] or "?"), dm = F.round(num(entry.dm) or 0, 2)})
        end
    end
    F.sortBy(broke, function(b) return F.lower(b.name) end)
    for i, b in ipairs(broke) do
        if i <= 3 then
            table.insert(items, b)
        end
    end
    local repairs = 0
    for _, ev in ipairs(FOFleetLog.getEvents(farmId) or {}) do
        if (ev.k == "repair" or ev.k == "repaint") and ev.day == day - 1 and repairs < 3 then
            repairs = repairs + 1
            table.insert(items, {sec = "y", k = ev.k, name = tostring(ev.nm or names[ev.u] or "?"), price = F.round(num(ev.pr) or 0, 0)})
        end
    end
end

-- the "yesterday" part of the briefing of `day` (what happened on day - 1)
function FOReports.yesterdayItems(day, farmId)
    farmId = farmId or F.getFarmId()
    local items = {}
    moneyOfDay(farmId, day - 1, items)
    harvestOfDay(farmId, day - 1, items)
    animalsOfDay(farmId, day, items)
    productionOfDay(farmId, day, items)
    machinesOfDay(farmId, day, items)
    return items
end

---------------------------------------------------------------------------------------------------------------------
-- Morning briefing: "today" from the live readers
---------------------------------------------------------------------------------------------------------------------

local function remindersToday(items)
    if FOReminders == nil or FOReminders.getReminders == nil then
        return
    end
    local n = 0
    for _, r in ipairs(FOReminders.getReminders() or {}) do
        if (r.state == "due" or r.state == "overdue") and n < 4 then
            n = n + 1
            table.insert(items, {sec = "t", k = "reminder", text = string.sub(tostring(r.text or ""), 1, 120), days = r.daysUntil or 0,
                                 key = r.key})
        end
    end
end

local function jobsToday(items)
    if FOFields == nil or FOFields.getOwn == nil then
        return
    end
    local list = {}
    for _, info in ipairs(FOFields.getOwn() or {}) do
        if info.topNeed ~= nil then
            table.insert(list, info)
        end
    end
    F.sortBy(list, function(info) return -(info.topNeed.priority or 0) * 1000 - (info.areaHa or 0) end)
    table.insert(items, {sec = "t", k = "jobs", n = #list})
    for i, info in ipairs(list) do
        if i > 3 then
            break
        end
        local need = info.topNeed
        local row = FOTreatments ~= nil and FOTreatments.jobKey ~= nil and FOTreatments.jobKey(info.id, need.key)
            or ("f" .. tostring(info.id) .. "_" .. tostring(need.key))
        table.insert(items, {sec = "t", k = "job", need = need.key, crop = need.crop ~= nil and need.crop.name or nil,
                             field = FOFields.displayName(info), ha = F.round(info.areaHa or 0, 2), row = row})
    end
end

local function contractsToday(items)
    if FOContracts == nil or FOContracts.getActive == nil then
        return
    end
    local list = {}
    for _, c in ipairs(FOContracts.getActive() or {}) do
        local left = num(c.minutesLeft)
        if left ~= nil and left < 24 * 60 then
            table.insert(list, c)
        end
    end
    F.sortBy(list, function(c) return c.minutesLeft end)
    for i, c in ipairs(list) do
        if i <= 3 then
            table.insert(items, {sec = "t", k = "contract", title = tostring(c.title or "?"), field = c.fieldName,
                                 min = F.round(c.minutesLeft, 0), key = c.key})
        end
    end
end

local function weatherToday(items)
    local w = FOReports.readWeather()
    table.insert(items, {sec = "t", k = "weather", kn = w.known == true, wx = w.now, wet = w.wetIn or -1, wt = w.wetType,
                         sp = w.spray or 0, sa = w.sprayAll == true, hv = w.harvest or 0, ha = w.harvestAll == true, hr = w.hour or 0})
end

local function stockToday(items)
    if FOStorage == nil or FOStorage.getStockOut == nil then
        return
    end
    local limit = math.max(FOStorage.outDays ~= nil and FOStorage.outDays() or 3, 3)
    local n = 0
    for _, entry in ipairs(FOStorage.getStockOut() or {}) do
        if entry.days ~= nil and (entry.stock or 0) > 0.5 and entry.days < limit and n < 3 then
            n = n + 1
            table.insert(items, {sec = "t", k = "stock", title = tostring(entry.title or "?"), days = F.round(entry.days, 2), key = entry.key})
        end
    end
end

local function pricesToday(items)
    if FOAdvisor == nil or FOAdvisor.getAlertsReached == nil then
        return
    end
    local list = FOAdvisor.getAlertsReached()
    if type(list) ~= "table" then
        return
    end
    for i, a in ipairs(list) do
        if i > 4 then
            break
        end
        if type(a) == "table" then
            table.insert(items, {sec = "t", k = "price", good = a.good ~= nil and tostring(a.good) or nil, title = tostring(a.title or a.good or "?"),
                                 price = num(a.price) or 0, target = num(a.target) or 0, above = a.above ~= false,
                                 station = a.station ~= nil and tostring(a.station) or nil})
        end
    end
end

function FOReports.todayItems()
    local items = {}
    weatherToday(items)
    remindersToday(items)
    jobsToday(items)
    contractsToday(items)
    stockToday(items)
    pricesToday(items)
    return items
end

---------------------------------------------------------------------------------------------------------------------
-- Morning briefing: one day
---------------------------------------------------------------------------------------------------------------------

local function findItem(b, kind)
    for _, item in ipairs(b.items) do
        if item.k == kind then
            return item
        end
    end
    return nil
end
FOReports.findItem = findItem

local function countItems(b, kind)
    local n = 0
    for _, item in ipairs(b.items) do
        if item.k == kind then
            n = n + 1
        end
    end
    return n
end

local function weatherOf(item)
    if item == nil then
        return nil
    end
    return {known = item.kn == true, now = item.wx, wetIn = (num(item.wet) or -1) >= 0 and num(item.wet) or nil, wetType = item.wt,
            spray = num(item.sp) or 0, sprayAll = item.sa == true, harvest = num(item.hv) or 0, harvestAll = item.ha == true,
            hour = num(item.hr) or 0}
end
FOReports.weatherOf = weatherOf

-- the notification line: "+12,400 € yesterday · 3 field jobs · rain from 14:00"
function FOReports.headline(b)
    local parts = {}
    local money = findItem(b, "money")
    if money ~= nil then
        table.insert(parts, T("rep_hlMoney", F.formatSignedMoney((money.inc or 0) + (money.exp or 0))))
    end
    local jobs = findItem(b, "jobs")
    if jobs ~= nil and (jobs.n or 0) > 0 then
        table.insert(parts, jobs.n == 1 and T("rep_hlJob") or T("rep_hlJobs", jobs.n))
    end
    local reminders = countItems(b, "reminder")
    if reminders > 0 then
        table.insert(parts, reminders == 1 and T("rep_hlReminder") or T("rep_hlReminders", reminders))
    end
    local prices = countItems(b, "price")
    if prices > 0 then
        table.insert(parts, T("rep_hlPrices", prices))
    end
    local weather = findItem(b, "weather")
    if weather ~= nil then
        table.insert(parts, FOReports.weatherHeadline(weatherOf(weather)))
    end
    if #parts == 0 then
        return T("rep_hlQuiet")
    end
    return table.concat(parts, "  ·  ")
end

-- the briefing of an in-game day (default today), or nil
function FOReports.getBriefing(day)
    local today = F.now().monotonicDay or 0
    day = day or today
    if day > today or day < today - (FOReports.BRIEFING_DAYS - 1) then
        return nil
    end
    local b = FOData.cached("reports.briefing." .. tostring(day), 3000, function()
        local briefing = {day = day, date = FOReports.dateOfDay(day), items = {}, live = day == today}
        local yesterday = FOReports.yesterdayItems(day)
        for _, item in ipairs(yesterday) do
            table.insert(briefing.items, item)
        end
        local stored = FOReports.briefings[day]
        briefing.stored = stored ~= nil
        briefing.sentHour = stored ~= nil and stored.hour or nil
        if day == today then
            for _, item in ipairs(FOReports.todayItems()) do
                table.insert(briefing.items, item)
            end
        elseif stored ~= nil then
            for _, item in ipairs(stored.items or {}) do
                table.insert(briefing.items, item)
            end
        elseif #yesterday == 0 then
            return false
        end
        briefing.yesterdayCount = #yesterday
        briefing.headline = FOReports.headline(briefing)
        return briefing
    end)
    if b == false then
        return nil
    end
    return b
end

-- keeps today's "today" part on this PC and sends the notification (setting notifyBriefing)
function FOReports.sendBriefing(day)
    FOData.invalidate("reports.briefing." .. tostring(day))
    local b = FOReports.getBriefing(day)
    if b == nil then
        return
    end
    local keep = {}
    for _, item in ipairs(b.items) do
        if item.sec == "t" then
            table.insert(keep, item)
        end
    end
    local now = F.now()
    FOReports.briefings[day] = {day = day, hour = now.hour, items = keep}
    for d in pairs(FOReports.briefings) do
        if d < day - (FOReports.BRIEFING_DAYS - 1) then
            FOReports.briefings[d] = nil
        end
    end
    FOData.invalidate("reports.briefing." .. tostring(day))
    if setting("notifyBriefing", true) ~= false and FONotify ~= nil and FONotify.push ~= nil then
        FONotify.push({key = "rep_briefing_" .. tostring(day), severity = FOData.SEVERITY_INFO, category = "briefing",
                       title = b.headline, text = T("rep_notifyText", FOReports.dayLabel(day, false)), module = "reports",
                       tab = "briefing", icon = "report"}, false)
    end
    FOReports.save()
end

-- once the hour of the setting has come: the day's briefing (a client first gives the server's logs a moment)
function FOReports.update(dt)
    if not F.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    FOReports.timer = (FOReports.timer or 0) - (dt or 0)
    if FOReports.timer > 0 then
        return
    end
    FOReports.timer = FOReports.CHECK_MS
    if not F.hasFarm() then
        return
    end
    local now = F.now()
    local day = now.monotonicDay or 0
    local hour = num(setting("repBriefingHour", 6)) or 6
    if FOReports.lastBriefingDay == day or now.hour < hour then
        return
    end
    local t = g_time or 0
    if FOReports.pendingDay ~= day then
        FOReports.pendingDay = day
        local wait = (F.isMultiplayer() and not F.isServer()) and FOReports.CLIENT_WAIT_MS or 0
        FOReports.pendingAt = t + wait
        if wait > 0 then
            -- the readers ask the server for the newest log entries now
            FOReports.yesterdayItems(day)
            return
        end
    end
    if t < (FOReports.pendingAt or 0) then
        return
    end
    FOReports.lastBriefingDay = day
    F.guard("reports briefing", FOReports.sendBriefing, day)
end

---------------------------------------------------------------------------------------------------------------------
-- Morning briefing: texts of one item {topic, text, value, color, icon, module, tab, rowKey}
---------------------------------------------------------------------------------------------------------------------

local function cropTitle(name)
    local crop = FOCrops ~= nil and FOCrops.byName ~= nil and FOCrops.byName(name) or nil
    return crop ~= nil and crop.title or tostring(name or "?")
end

local function signedColor(v)
    if (v or 0) > 0.5 then
        return "good"
    elseif (v or 0) < -0.5 then
        return "bad"
    end
    return "dim"
end
FOReports.signedColor = signedColor

local DESCRIBE = {}

DESCRIBE.money = function(item)
    local net = (item.inc or 0) + (item.exp or 0)
    local text = T("rep_moneyText", F.formatMoney(item.inc or 0), F.formatMoney(math.abs(item.exp or 0)))
    if math.abs(item.inv or 0) >= 0.5 then
        text = text .. "  ·  " .. T("rep_moneyInvest", F.formatSignedMoney(item.inv))
    end
    return {topic = T("rep_topicMoney"), text = text, value = F.formatSignedMoney(net), color = signedColor(net), icon = "coins",
            module = "economy", tab = "history"}
end

DESCRIBE.harvest = function(item)
    return {topic = T("rep_topicHarvest"), text = T("rep_harvestText", cropTitle(item.crop), item.fields or 1, F.formatArea(item.ha or 0, 1)),
            value = F.formatVolumeShort(item.liters or 0), color = "accent", icon = "wheat", module = "fields", tab = "analysis"}
end

DESCRIBE.animals = function(item)
    return {topic = T("rep_topicAnimals"), text = T("rep_animalsText", item.born or 0, item.lost or 0),
            value = T("rep_headCount", F.formatNumber(item.count or 0)), color = (item.lost or 0) > (item.born or 0) and "warn" or "good",
            icon = "animal", module = "animals", tab = "history"}
end

DESCRIBE.production = function(item)
    return {topic = T("rep_topicProduction"), text = T("rep_prodText", F.formatMoney(item.value or 0)),
            value = F.formatSignedMoney(item.profit or 0), color = signedColor(item.profit), icon = "factory",
            module = "production", tab = "profit"}
end

DESCRIBE.broke = function(item)
    return {topic = T("rep_topicMachines"), text = T("rep_brokeText", item.name or "?", F.formatPercent(item.dm or 0)),
            value = T("rep_needsRepair"), color = "bad", icon = "wrench", module = "machines", tab = "service"}
end

DESCRIBE.repair = function(item)
    return {topic = T("rep_topicMachines"), text = T("rep_repairText", item.name or "?"), value = F.formatMoney(item.price or 0),
            color = "info", icon = "wrench", module = "machines", tab = "history"}
end

DESCRIBE.repaint = function(item)
    return {topic = T("rep_topicMachines"), text = T("rep_repaintText", item.name or "?"), value = F.formatMoney(item.price or 0),
            color = "info", icon = "wrench", module = "machines", tab = "history"}
end

DESCRIBE.quiet = function()
    return {topic = T("rep_topicYesterday"), text = T("rep_quietText"), value = "-", color = "faint", icon = "clock"}
end

DESCRIBE.reminder = function(item)
    local days = num(item.days) or 0
    local value = days >= 0 and T("rep_remToday") or T("rep_remLate", -days)
    return {topic = T("rep_topicReminder"), text = tostring(item.text or ""), value = value, color = days >= 0 and "warn" or "bad",
            icon = "bell", module = "calendar", tab = "schedule", rowKey = item.key}
end

DESCRIBE.jobs = function(item)
    local n = item.n or 0
    return {topic = T("rep_topicFieldWork"), text = n == 0 and T("rep_jobsNone") or (n == 1 and T("rep_jobsOne") or T("rep_jobsText", n)),
            value = tostring(n), color = n > 0 and "accent" or "good", icon = "work", module = "work", tab = "list"}
end

DESCRIBE.job = function(item)
    local text
    if item.need == "sow" and item.crop ~= nil then
        text = T("work_sowCrop", cropTitle(item.crop))
    else
        text = T("work_" .. tostring(item.need))
    end
    local icon = FOFields ~= nil and FOFields.WORK_ICON ~= nil and FOFields.WORK_ICON[item.need] or "work"
    return {topic = T("rep_topicJob"), text = T("rep_jobText", text, tostring(item.field or "?")),
            value = item.ha ~= nil and F.formatArea(item.ha, 1) or "", color = "dim", icon = icon,
            module = "work", tab = "list", rowKey = item.row}
end

DESCRIBE.contract = function(item)
    local left = FOContracts ~= nil and FOContracts.formatLeft ~= nil and FOContracts.formatLeft(item.min) or tostring(item.min)
    local text = tostring(item.title or "?")
    if item.field ~= nil and item.field ~= "" then
        local field = tostring(item.field)
        text = text .. "  ·  " .. (tonumber(field) ~= nil and T("ui_field", field) or field)
    end
    return {topic = T("rep_topicContract"), text = text, value = T("rep_leftText", left), color = "warn", icon = "contract",
            module = "contracts", tab = "active", rowKey = item.key}
end

DESCRIBE.weather = function(item)
    local w = weatherOf(item)
    local text = FOReports.weatherHeadline(w)
    if w.known then
        text = text .. "  ·  " .. FOReports.windowText("spray", w.spray, w.sprayAll, w.hour) .. "  ·  "
            .. FOReports.windowText("harvest", w.harvest, w.harvestAll, w.hour)
    end
    return {topic = T("rep_topicWeather"), text = text, value = FOReports.weatherTypeText(w.now),
            color = w.wetIn ~= nil and "info" or (w.known and "good" or "faint"), icon = FOReports.WEATHER_ICON[w.now or ""] or "cloud",
            module = "calendar", tab = "weather"}
end

DESCRIBE.stock = function(item)
    local days = FOStorage ~= nil and FOStorage.daysText ~= nil and FOStorage.daysText(item.days) or F.formatNumber(item.days or 0, 1)
    return {topic = T("rep_topicStock"), text = T("rep_stockText", tostring(item.title or "?")), value = days,
            color = (item.days or 0) < 1 and "bad" or "warn", icon = "clock", module = "storage", tab = "forecast", rowKey = item.key}
end

DESCRIBE.price = function(item)
    local text = T("rep_priceText", tostring(item.title or "?"), F.formatPrice(item.price or 0))
    if item.station ~= nil and item.station ~= "" then
        text = text .. "  ·  " .. tostring(item.station)
    end
    return {topic = T("rep_topicPrice"), text = text,
            value = T(item.above ~= false and "rep_priceAbove" or "rep_priceBelow", F.formatPrice(item.target or 0)), color = "good",
            icon = "market", module = "advisor", tab = "alerts", rowKey = item.good}
end

function FOReports.describe(item)
    local fn = item ~= nil and DESCRIBE[item.k] or nil
    if fn == nil then
        return {topic = "?", text = tostring(item ~= nil and item.k or "?"), value = "", color = "faint", icon = "info"}
    end
    return fn(item)
end

---------------------------------------------------------------------------------------------------------------------
-- Morning briefing: this PC's file
---------------------------------------------------------------------------------------------------------------------

function FOReports.getPath()
    return F.getSettingsFolder() .. "reports/" .. F.getSavegameKey() .. ".xml"
end

function FOReports.load()
    FOReports.reset()
    FOReports.loaded = true
    if XMLFile == nil or fileExists == nil or FOServerLog == nil or FOServerLog.decodeEntry == nil then
        return
    end
    local path = FOReports.getPath()
    if not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("foReports", path)
    if xml == nil then
        return
    end
    FOReports.lastBriefingDay = xml:getInt("reports#lastBriefingDay")
    local i = 0
    while true do
        local base = string.format("reports.briefing(%d)", i)
        local day = xml:getInt(base .. "#day")
        if day == nil then
            break
        end
        local b = {day = day, hour = xml:getInt(base .. "#hour") or 0, items = {}}
        local j = 0
        while true do
            local text = xml:getString(string.format("%s.i(%d)", base, j))
            if text == nil then
                break
            end
            local item = FOServerLog.decodeEntry(text)
            if item.k ~= nil then
                item.sec = "t"
                table.insert(b.items, item)
            end
            j = j + 1
        end
        FOReports.briefings[day] = b
        i = i + 1
    end
    xml:delete()
end

function FOReports.save()
    if not FOReports.loaded or XMLFile == nil or g_dedicatedServer ~= nil or FOServerLog == nil or FOServerLog.encodeEntry == nil then
        return
    end
    if createFolder ~= nil then
        createFolder(F.getSettingsFolder())
        createFolder(F.getSettingsFolder() .. "reports/")
    end
    local xml = XMLFile.create("foReports", FOReports.getPath(), "reports")
    if xml == nil then
        return
    end
    xml:setString("reports#version", F.VERSION)
    if FOReports.lastBriefingDay ~= nil then
        xml:setInt("reports#lastBriefingDay", FOReports.lastBriefingDay)
    end
    local days = {}
    for day in pairs(FOReports.briefings) do
        table.insert(days, day)
    end
    table.sort(days)
    for i, day in ipairs(days) do
        local b = FOReports.briefings[day]
        local base = string.format("reports.briefing(%d)", i - 1)
        xml:setInt(base .. "#day", day)
        xml:setInt(base .. "#hour", b.hour or 0)
        for j, item in ipairs(b.items or {}) do
            xml:setString(string.format("%s.i(%d)", base, j - 1), FOServerLog.encodeEntry(item))
        end
    end
    xml:save()
    xml:delete()
end

FOReports.listener = {}

function FOReports.listener:loadMap(name)
    FOReports.reset()
    if g_dedicatedServer == nil then
        FOReports.load()
    end
end

function FOReports.listener:update(dt)
    FOReports.update(dt)
end

function FOReports.listener:deleteMap()
    FOReports.save()
    FOReports.reset()
end

function FOReports.listener:draw()
end

function FOReports.listener:keyEvent()
end

function FOReports.listener:mouseEvent()
end

if addModEventListener ~= nil then
    addModEventListener(FOReports.listener)
end

---------------------------------------------------------------------------------------------------------------------
-- Farm health
---------------------------------------------------------------------------------------------------------------------

local function needText(key)
    return T("work_" .. tostring(key))
end

-- a ripe crop in the last month of its harvest window
local function lastHarvestMonth(crop, period)
    if crop == nil or FOCrops == nil or FOCrops.getHarvest == nil then
        return false
    end
    local months = FOCrops.getHarvest(crop)
    if type(months) ~= "table" then
        return false
    end
    return months[period] == true and months[period % 12 + 1] ~= true
end

local function urgentNeeds(info, needs, now)
    local list = {}
    for _, need in ipairs(needs or {}) do
        if FOReports.FIELD_URGENT[need.key] then
            table.insert(list, {key = need.key})
        elseif (need.key == "harvest" or need.key == "mow") and info.growthKind == "ready" and lastHarvestMonth(info.crop, now.period) then
            table.insert(list, {key = need.key, lastMonth = true})
        end
    end
    return list
end

local function urgentLabel(need)
    if need.lastMonth then
        return T("rep_needLastMonth", needText(need.key))
    end
    return needText(need.key)
end

local function fieldsPart(farmId, now)
    if FOFields == nil or FOFields.getAll == nil then
        return nil
    end
    local infos, total = {}, 0
    for _, info in ipairs(FOFields.getAll() or {}) do
        if info.ownerFarmId == farmId and (info.areaHa or 0) > 0 then
            table.insert(infos, info)
            total = total + info.areaHa
        end
    end
    if total <= 0 then
        return nil
    end
    local urgentArea, groups, order, issues = 0, {}, {}, {}
    for _, info in ipairs(infos) do
        local needs = info.needs
        if not info.isOwn and FOFields.computeNeeds ~= nil then
            needs = FOFields.computeNeeds(info)
        end
        local urgent = urgentNeeds(info, needs, now)
        if #urgent > 0 then
            urgentArea = urgentArea + info.areaHa
            for _, need in ipairs(urgent) do
                local label = urgentLabel(need)
                local g = groups[label]
                if g == nil then
                    g = {label = label, fields = 0, area = 0}
                    groups[label] = g
                    table.insert(order, g)
                end
                g.fields = g.fields + 1
                g.area = g.area + info.areaHa
            end
            local first = urgent[1]
            local name = FOFields.displayName ~= nil and FOFields.displayName(info) or tostring(info.id)
            local text = #urgent > 1 and T("rep_tipFieldMore", urgentLabel(first), name, #urgent - 1) or T("rep_tipField", urgentLabel(first), name)
            local row = FOTreatments ~= nil and FOTreatments.jobKey ~= nil and FOTreatments.jobKey(info.id, first.key)
                or ("f" .. tostring(info.id) .. "_" .. tostring(first.key))
            table.insert(issues, {gain = info.areaHa / total * 100, text = text, module = "work", tab = "list", rowKey = row,
                                  icon = FOFields.WORK_ICON ~= nil and FOFields.WORK_ICON[first.key] or "field"})
        end
    end
    local free = total - urgentArea
    local reasons = {{label = T("rep_rsnFreeArea"), value = T("rep_ofArea", F.formatArea(free, 1), F.formatArea(total, 1)),
                      color = F.levelColor(free / total)}}
    F.sortBy(order, function(g) return g.area end, true)
    for _, g in ipairs(order) do
        table.insert(reasons, {label = T("rep_rsnCount", g.label, g.fields), value = F.formatArea(g.area, 1), color = "warn"})
    end
    if #order == 0 then
        table.insert(reasons, {label = T("rep_rsnFieldsOk"), value = "", color = "good"})
    end
    return {score = free / total * 100, reasons = reasons, issues = issues, main = reasons[2] or reasons[1]}
end

local function animalsPart(farmId)
    if FOAnimals == nil or FOAnimals.getBarns == nil then
        return nil
    end
    local list, total = {}, 0
    for _, barn in ipairs(FOAnimals.getBarns(farmId) or {}) do
        local count = num(barn.count) or 0
        if count > 0 then
            local b = {barn = barn, count = count, sum = 0, w = 0}
            b.prod = num(barn.productivity)
            if b.prod ~= nil then
                b.prod = clamp01(b.prod)
                b.sum, b.w = b.sum + 0.5 * b.prod, b.w + 0.5
            end
            local food = barn.food ~= nil and num(barn.food.days) or nil
            if food ~= nil then
                b.food, b.foodF = food, clamp01(food / FOReports.FOOD_DAYS)
                b.sum, b.w = b.sum + 0.3 * b.foodF, b.w + 0.3
            end
            local water = barn.water
            if type(water) == "table" then
                if water.automatic then
                    b.waterF = 1
                elseif num(water.days) ~= nil then
                    b.water, b.waterF = num(water.days), clamp01(num(water.days) / FOReports.WATER_DAYS)
                end
                if b.waterF ~= nil then
                    b.sum, b.w = b.sum + 0.2 * b.waterF, b.w + 0.2
                end
            end
            if b.w > 0 then
                b.score = b.sum / b.w * 100
                total = total + 1
                table.insert(list, b)
            end
        end
    end
    if total <= 0 then
        return nil
    end
    local score, issues, reasons = 0, {}, {}
    for _, b in ipairs(list) do
        local share = 1 / total
        score = score + b.score * share
        local name = tostring(b.barn.name or "?")
        local key = b.barn.key
        if b.foodF ~= nil and b.foodF < 1 then
            table.insert(issues, {gain = (1 - b.foodF) * 0.3 / b.w * 100 * share, text = T("rep_tipFood", name), module = "animals",
                                  tab = "feed", rowKey = key, icon = "animal"})
        end
        if b.waterF ~= nil and b.waterF < 1 then
            table.insert(issues, {gain = (1 - b.waterF) * 0.2 / b.w * 100 * share, text = T("rep_tipWater", name), module = "animals",
                                  tab = "barns", rowKey = key, icon = "drop"})
        end
        if b.prod ~= nil and b.prod < 0.9 and (b.foodF or 1) >= 1 and (b.waterF or 1) >= 1 then
            table.insert(issues, {gain = (1 - b.prod) * 0.5 / b.w * 100 * share, text = T("rep_tipProd", name), module = "animals",
                                  tab = "productivity", rowKey = key, icon = "up"})
        end
        local value
        if b.foodF ~= nil and b.foodF < 1 then
            value = b.food > 0.05 and T("rep_rsnFood", F.formatNumber(b.food, 1)) or T("rep_rsnNoFood")
        elseif b.waterF ~= nil and b.waterF < 1 then
            value = b.water > 0.05 and T("rep_rsnWater", F.formatNumber(b.water, 1)) or T("rep_rsnNoWater")
        elseif b.prod ~= nil then
            value = T("rep_rsnProd", F.formatPercent(b.prod))
        else
            value = T("rep_rsnOk")
        end
        table.insert(reasons, {label = name, value = value, color = F.levelColor(b.score / 100), score = b.score})
    end
    F.sortBy(reasons, function(r) return r.score end)
    return {score = score, reasons = reasons, issues = issues, main = reasons[1]}
end

local function machinesPart(farmId)
    if FOFleet == nil then
        return nil
    end
    local list
    if farmId == F.getFarmId() and FOFleet.getAll ~= nil then
        list = FOFleet.getAll()
    elseif FOFleet.readFarm ~= nil then
        list = FOFleet.readFarm(farmId)
    end
    local items, sum = {}, 0
    for _, e in ipairs(list or {}) do
        local damage = num(e.damage)
        local fuel = e.isMotorized and num(e.fuel) or nil
        if damage ~= nil or fuel ~= nil then
            local m = {e = e, dmgF = damage ~= nil and (1 - clamp01((damage - 0.1) / 0.5)) or 1, damage = damage, fuel = fuel}
            m.fuelF = fuel ~= nil and clamp01(fuel / 0.2) or nil
            m.score = m.fuelF ~= nil and (0.7 * m.dmgF + 0.3 * m.fuelF) or m.dmgF
            sum = sum + m.score
            table.insert(items, m)
        end
    end
    local n = #items
    if n == 0 then
        return nil
    end
    local issues, reasons = {}, {}
    local damaged, lowFuel = 0, 0
    for _, m in ipairs(items) do
        local name = tostring(m.e.name or "?")
        if m.dmgF < 1 then
            damaged = damaged + 1
            table.insert(issues, {gain = (1 - m.dmgF) * (m.fuelF ~= nil and 0.7 or 1) / n * 100, text = T("rep_tipRepair", name),
                                  module = "machines", tab = "service", rowKey = m.e.key, icon = "wrench"})
        end
        if m.fuelF ~= nil and m.fuelF < 1 then
            lowFuel = lowFuel + 1
            table.insert(issues, {gain = (1 - m.fuelF) * 0.3 / n * 100, text = T("rep_tipRefuel", name), module = "machines", tab = "fleet",
                                  rowKey = m.e.key, icon = "fuel"})
        end
    end
    table.insert(reasons, {label = T("rep_rsnMachines"), value = tostring(n), color = "text"})
    table.insert(reasons, {label = T("rep_rsnDamaged"), value = tostring(damaged), color = damaged > 0 and "warn" or "good"})
    table.insert(reasons, {label = T("rep_rsnLowFuel"), value = tostring(lowFuel), color = lowFuel > 0 and "warn" or "good"})
    local main = reasons[2]
    F.sortBy(items, function(m) return m.score end)
    for i, m in ipairs(items) do
        if i > 4 or m.score >= 0.999 then
            break
        end
        local value = m.dmgF < 1 and T("rep_rsnDamage", F.formatPercent(m.damage or 0)) or T("rep_rsnFuel", F.formatPercent(m.fuel or 0))
        table.insert(reasons, {label = tostring(m.e.name or "?"), value = value, color = F.levelColor(m.score)})
        if i == 1 then
            main = reasons[#reasons]
        end
    end
    return {score = sum / n * 100, reasons = reasons, issues = issues, main = main}
end

local function storagePart(farmId)
    if FOStorage == nil or FOStorage.collect == nil then
        return nil
    end
    local data = FOStorage.collect(farmId) or {}
    local limit = FOStorage.outDays ~= nil and FOStorage.outDays() or 3
    local penalty, issues, reasons, any = 0, {}, {}, false
    if FOStorage.getStockOut ~= nil then
        for _, entry in ipairs(FOStorage.getStockOut(farmId) or {}) do
            any = true
            if (entry.drain or entry.perDay or 0) > 0 then
                local p, value, color
                if (entry.stock or 0) <= 0.5 then
                    p, value, color = 25, T("rep_rsnOut"), "bad"
                elseif entry.days ~= nil and entry.days < limit then
                    p, color = 20, "bad"
                elseif entry.days ~= nil and entry.days < 7 then
                    p, color = 8, "warn"
                end
                if p ~= nil then
                    local title = tostring(entry.title or "?")
                    value = value or (FOStorage.daysText ~= nil and FOStorage.daysText(entry.days) or F.formatNumber(entry.days, 1))
                    penalty = penalty + p
                    table.insert(issues, {gain = p, text = T(p == 25 and "rep_tipEmpty" or "rep_tipStock", title), module = "storage",
                                          tab = "forecast", rowKey = entry.key, icon = "clock"})
                    table.insert(reasons, {label = title, value = value, color = color})
                end
            end
        end
    end
    local full = FOStorage.FULL_SHARE or 0.95
    for _, location in ipairs(data.locations or {}) do
        if FOStorage.isSilo ~= nil and FOStorage.isSilo(location) and (location.capacity or 0) > 0 then
            any = true
            local fullest = num(location.fullest) or 0
            local p = fullest >= full and 15 or (fullest >= 0.85 and 5 or nil)
            if p ~= nil then
                local name = tostring(location.name or "?")
                penalty = penalty + p
                table.insert(issues, {gain = p, text = T("rep_tipFull", name), module = "storage", tab = "locations", rowKey = location.key,
                                      icon = "silo"})
                table.insert(reasons, {label = name, value = T("rep_rsnFull", F.formatPercent(fullest)), color = p == 15 and "bad" or "warn"})
            end
        end
    end
    if not any then
        return nil
    end
    if penalty > 100 then
        for _, issue in ipairs(issues) do
            issue.gain = issue.gain * 100 / penalty
        end
    end
    if #reasons == 0 then
        table.insert(reasons, {label = T("rep_rsnStorageOk"), value = "", color = "good"})
    end
    return {score = math.max(0, 100 - penalty), reasons = reasons, issues = issues, main = reasons[1]}
end

local function financesPart(farmId)
    local balance = F.getBalance(farmId)
    local costs, lowest, lowMonth = nil, nil, nil
    local source = "log"
    if farmId == F.getFarmId() and FOEconomy ~= nil and FOEconomy.getForecast ~= nil then
        local fc = FOEconomy.getForecast()
        if type(fc) == "table" and type(fc.monthly) == "table" then
            costs = math.abs(num(fc.monthly.costs) or 0)
            source = "forecast"
            if type(fc.lowest) == "table" and fc.lowest.index ~= nil and type(fc.months) == "table" then
                lowest, lowMonth = num(fc.lowest.balance), fc.months[fc.lowest.index]
            end
        end
    end
    local avg = FOMoneyLog ~= nil and FOMoneyLog.averageMonthly ~= nil and FOMoneyLog.averageMonthly(farmId, 3) or nil
    local opIncome, opExpenses = 0, 0
    if avg ~= nil then
        for area, a in pairs(avg.areas or {}) do
            if area ~= "investments" then
                opIncome = opIncome + (a.income or 0)
                opExpenses = opExpenses + (a.expenses or 0)
            end
        end
    end
    if (costs == nil or costs <= 0) and avg ~= nil then
        costs = math.abs(opExpenses)
        source = "log"
    end
    if costs == nil and avg == nil then
        return nil
    end
    local months, bufferScore = nil, nil
    if costs ~= nil and costs > 0 then
        months = balance / costs
        bufferScore = clamp01(months / FOReports.BUFFER_MONTHS) * 100
    else
        bufferScore = balance >= 0 and 100 or 0
    end
    if lowest ~= nil and lowest < 0 then
        bufferScore = math.min(bufferScore, 25)
    end
    local trendScore, net = nil, nil
    if avg ~= nil then
        net = opIncome + opExpenses
        local base = math.max(opIncome, math.abs(opExpenses), 1)
        trendScore = F.clamp(50 + net / base * 250, 0, 100)
    end
    local bufferShare = trendScore ~= nil and 0.6 or 1
    local score = bufferScore * bufferShare + (trendScore or 0) * (1 - bufferShare)
    local issues, reasons = {}, {}
    table.insert(reasons, {label = T("rep_rsnBalance"), value = F.formatMoney(balance), color = balance >= 0 and "text" or "bad"})
    table.insert(reasons, {label = T(source == "forecast" and "rep_rsnCostsForecast" or "rep_rsnCostsLog"),
                           value = costs ~= nil and costs > 0 and T("rep_perMonth", F.formatMoney(costs)) or "-", color = "dim"})
    table.insert(reasons, {label = T("rep_rsnBuffer"), value = months ~= nil and T("rep_rsnMonths", F.formatNumber(math.max(months, 0), 1)) or "-",
                           color = F.levelColor(bufferScore / 100)})
    local main = reasons[#reasons]
    if lowest ~= nil and lowMonth ~= nil then
        table.insert(reasons, {label = T("rep_rsnLowest", F.periodName(lowMonth.period or 1, true)), value = F.formatMoney(lowest),
                               color = lowest < 0 and "bad" or "good"})
    end
    if net ~= nil then
        table.insert(reasons, {label = T("rep_rsnTrend", avg.months or 0), value = T("rep_perMonth", F.formatSignedMoney(net)),
                               color = signedColor(net)})
    else
        table.insert(reasons, {label = T("rep_rsnNoTrend"), value = "", color = "faint"})
    end
    if bufferScore < 99.5 then
        local gain = (100 - bufferScore) * bufferShare
        if lowest ~= nil and lowest < 0 and lowMonth ~= nil then
            table.insert(issues, {gain = gain, text = T("rep_tipDip", F.periodName(lowMonth.period or 1)), module = "economy", tab = "overview",
                                  icon = "down"})
        else
            local missing = math.max((costs or 0) * FOReports.BUFFER_MONTHS - balance, 0)
            table.insert(issues, {gain = gain, text = T("rep_tipBuffer", F.formatMoney(missing)), module = "economy", tab = "budget",
                                  icon = "coins"})
        end
    end
    if trendScore ~= nil and trendScore < 50 then
        table.insert(issues, {gain = (100 - trendScore) * (1 - bufferShare), text = T("rep_tipTrend"), module = "economy",
                              tab = "profitability", icon = "down"})
    end
    return {score = score, reasons = reasons, issues = issues, source = source, main = main}
end

local BUILDERS = {fields = fieldsPart, animals = animalsPart, machines = machinesPart, storage = storagePart, finances = financesPart}

-- the health of a farm (reads THAT farm's data: the server's daily sampler passes every farm)
function FOReports.computeHealth(farmId)
    farmId = farmId or F.getFarmId()
    local now = F.now()
    local parts, totalWeight = {}, 0
    for _, id in ipairs(FOReports.PARTS) do
        local part = BUILDERS[id](farmId, now)
        if part ~= nil and num(part.score) ~= nil then
            part.id = id
            part.weight = FOReports.WEIGHTS[id] or 0
            part.score = F.clamp(part.score, 0, 100)
            totalWeight = totalWeight + part.weight
            table.insert(parts, part)
        end
    end
    local health = {parts = parts, tips = {}, weight = totalWeight}
    if totalWeight <= 0 then
        return health
    end
    local score = 0
    for _, part in ipairs(parts) do
        part.share = part.weight / totalWeight
        score = score + part.score * part.share
        for _, issue in ipairs(part.issues or {}) do
            local points = F.round((issue.gain or 0) * part.share, 0)
            if points >= 1 then
                table.insert(health.tips, {text = issue.text, points = points, module = issue.module, tab = issue.tab,
                                           rowKey = issue.rowKey, part = part.id, icon = issue.icon or FOReports.PART_ICON[part.id]})
            end
        end
    end
    F.sortBy(health.tips, function(tip) return tip.points end, true)
    while #health.tips > FOReports.MAX_TIPS do
        table.remove(health.tips)
    end
    health.score = F.round(score, 0)
    return health
end

-- the player's farm (cached)
function FOReports.getHealth()
    return FOData.cached("reports.health", 5000, function()
        return FOReports.computeHealth(F.getFarmId())
    end)
end

-- the daily scores the server kept for the farm, oldest first: {day, score, parts = {[id] = score}, year, period, dayInPeriod}
function FOReports.getHealthHistory(farmId)
    farmId = farmId or F.getFarmId()
    return FOData.cached("reports.healthLog." .. tostring(farmId), 4000, function()
        local list = {}
        local entries = FOServerLog ~= nil and FOServerLog.get ~= nil and FOServerLog.get(FOReports.HEALTH_LOG, farmId) or {}
        for _, e in ipairs(entries) do
            local s = num(e.s)
            if s ~= nil then
                local point = {day = num(e.day) or 0, score = s, year = num(e.y), period = num(e.p), dayInPeriod = num(e.d), parts = {}}
                for _, id in ipairs(FOReports.PARTS) do
                    point.parts[id] = num(e["p_" .. id])
                end
                table.insert(list, point)
            end
        end
        return list
    end)
end

-- the score now against the recorded score `days` days ago (or the oldest one), nil without a record
function FOReports.getHealthTrend(days)
    local health = FOReports.getHealth()
    local list = FOReports.getHealthHistory()
    if health == nil or health.score == nil or #list == 0 then
        return nil
    end
    local today = F.now().monotonicDay or 0
    local ref = list[1]
    for _, point in ipairs(list) do
        if point.day <= today - (days or 7) then
            ref = point
        end
    end
    return health.score - ref.score, ref
end

if FOServerLog ~= nil and FOServerLog.register ~= nil then
    FOServerLog.register(FOReports.HEALTH_LOG, {max = FOReports.HEALTH_MAX})
    FOServerLog.addDailySampler(FOReports.HEALTH_LOG, function(farmId)
        local health = FOReports.computeHealth(farmId)
        if health == nil or health.score == nil then
            return nil
        end
        local now = F.now()
        local entry = {s = health.score, y = now.year, p = now.period, d = now.day}
        for _, part in ipairs(health.parts) do
            entry["p_" .. part.id] = F.round(part.score, 0)
        end
        return entry
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Field results: value, costs and profit per ha of every recorded harvest, days since the last field work
---------------------------------------------------------------------------------------------------------------------

-- input costs per ha of a crop: {total, seed, fertilizer, herbicide, lime, fuel, wage, source = "advisor" | "estimate"}
-- Own estimate: seed for one sowing (none for crops that grow again), 2 fertilizer passes, 1 herbicide pass and lime
-- every 3 years, at the game's buying prices; no fuel, wages or machines.
function FOReports.cropCosts(crop)
    if crop == nil then
        return nil
    end
    if FOAdvisor ~= nil and FOAdvisor.getCropCosts ~= nil then
        local c = FOAdvisor.getCropCosts(crop.name)
        if type(c) == "table" and num(c.total) ~= nil then
            return {total = num(c.total), seed = num(c.seed), fertilizer = num(c.fertilizer), herbicide = num(c.herbicide),
                    lime = num(c.lime), fuel = num(c.fuel), wage = num(c.wage), source = "advisor"}
        end
    end
    return FOData.cached("reports.costs." .. tostring(crop.name), 30000, function()
        local function buy(name)
            local index = fillIndex(name)
            if index == nil or FOTreatments == nil or FOTreatments.buyPrice == nil then
                return 0
            end
            return num(FOTreatments.buyPrice(index)) or 0
        end
        local function perHa(name)
            if FOTreatments == nil or FOTreatments.litersPerHa == nil then
                return 0
            end
            return num(FOTreatments.litersPerHa(name)) or 0
        end
        local c = {source = "estimate"}
        c.seed = (crop.regrows or crop.isGrass) and 0 or (FOCrops.seedLiters ~= nil and FOCrops.seedLiters(crop, 1) or 0) * buy("SEEDS")
        c.fertilizer = 2 * perHa("FERTILIZER") * buy("FERTILIZER")
        c.herbicide = perHa("HERBICIDE") * buy("HERBICIDE")
        c.lime = perHa("LIME") * buy("LIME") / 3
        c.total = c.seed + c.fertilizer + c.herbicide + c.lime
        return c
    end)
end

-- the money of one harvest season per ha: {price, revenue, costs, profit, source}
function FOReports.seasonValue(s)
    if s == nil or s.crop == nil or s.perHa == nil then
        return nil
    end
    local price = FOCrops.bestPrice ~= nil and (num(FOCrops.bestPrice(s.crop)) or 0) or 0
    local revenue = s.perHa * price
    local area = num(s.areaUsed) or num(s.ha) or 0
    if area > 0 and FOMarket ~= nil and FOMarket.getBestPrice ~= nil then
        for fill, liters in pairs(s.byproducts or {}) do
            local index = fillIndex(fill)
            local p = index ~= nil and num(FOMarket.getBestPrice(index)) or nil
            if p ~= nil then
                revenue = revenue + liters * p / area
            end
        end
    end
    local costs = FOReports.cropCosts(s.crop)
    local c = costs ~= nil and costs.total or 0
    return {price = price, revenue = revenue, costs = c, profit = revenue - c, source = costs ~= nil and costs.source or "none",
            parts = costs}
end

-- the newest harvest log entry of every field: {[tostring(fieldId)] = {day, byproduct}} (merged members count for
-- their merged field)
function FOReports.harvestDays(entries)
    local out = {}
    for _, e in ipairs(entries or {}) do
        local id, day = e.fieldId, num(e.day)
        if id ~= nil and day ~= nil then
            if FOFieldAreas ~= nil and FOFieldAreas.resolveId ~= nil then
                id = FOFieldAreas.resolveId(tonumber(id) or id) or id
            end
            local key = tostring(id)
            if out[key] == nil or day > out[key].day then
                out[key] = {day = day, byproduct = e.byproduct == true}
            end
        end
    end
    return out
end

-- the newest field work on a field: {day, text} from this PC's field history, the farm's treatment plan and the
-- server's harvest log (harvestDays: FOReports.harvestDays)
function FOReports.lastFieldWork(info, harvestDays)
    if info == nil then
        return nil
    end
    local best = nil
    local function consider(day, text)
        day = num(day)
        if day ~= nil and (best == nil or day > best.day) then
            best = {day = day, text = text}
        end
    end
    local ids = {info.id}
    for _, id in ipairs(info.members or {}) do
        table.insert(ids, id)
    end
    if FOHistory ~= nil and FOHistory.getFieldEvents ~= nil then
        for _, id in ipairs(ids) do
            local e = FOHistory.getFieldEvents(id)[1]
            if e ~= nil then
                consider(e.day, e.text or e.kind)
            end
        end
    end
    if FOTreatments ~= nil and FOTreatments.getDone ~= nil then
        for _, entry in ipairs(FOTreatments.getDone() or {}) do
            for _, id in ipairs(ids) do
                if sameId(entry.fieldId, id) then
                    consider(entry.changedDay, needText(entry.work))
                end
            end
        end
    end
    local h = harvestDays ~= nil and harvestDays[tostring(info.id)] or nil
    if h ~= nil then
        consider(h.day, h.byproduct and T("rep_workBaled") or needText("harvest"))
    end
    return best
end

-- every own field: its harvest seasons with their money, averages, trend, best crop and last field work
function FOReports.getFieldResults()
    return FOData.cached("reports.fieldResults", 4000, function()
        local results = {}
        if FOFields == nil or FOFields.getOwn == nil then
            return results
        end
        local stats = FOHarvestLog ~= nil and FOHarvestLog.getFieldStats ~= nil and FOHarvestLog.getFieldStats() or {}
        local harvestDays = FOReports.harvestDays(FOHarvestLog ~= nil and FOHarvestLog.getEntries ~= nil and FOHarvestLog.getEntries() or {})
        for _, info in ipairs(FOFields.getOwn() or {}) do
            local r = {info = info, id = info.id, seasons = {}}
            local stat = stats[info.id]
            if stat ~= nil then
                local sum, n = 0, 0
                local crops, cropOrder = {}, {}
                for _, s in ipairs(stat.seasons or {}) do
                    local value = FOReports.seasonValue(s)
                    table.insert(r.seasons, {season = s, value = value})
                    if value ~= nil then
                        sum, n = sum + value.profit, n + 1
                        local c = crops[s.cropName]
                        if c == nil then
                            c = {name = s.cropName, title = s.title, sum = 0, n = 0}
                            crops[s.cropName] = c
                            table.insert(cropOrder, c)
                        end
                        c.sum, c.n = c.sum + value.profit, c.n + 1
                    end
                end
                r.last = r.seasons[1]
                r.avgProfit = n > 0 and sum / n or nil
                r.avgRatio = stat.avgRatio
                for _, c in ipairs(cropOrder) do
                    c.avg = c.sum / c.n
                end
                F.sortBy(cropOrder, function(c) return c.avg end, true)
                r.bestCrop = cropOrder[1]
                -- yield trend: the last harvest's yield (against the base) and the average of the ones before
                local last = stat.seasons[1]
                if last ~= nil and last.ratio ~= nil then
                    local before, m = 0, 0
                    for i = 2, #stat.seasons do
                        if stat.seasons[i].ratio ~= nil then
                            before, m = before + stat.seasons[i].ratio, m + 1
                        end
                    end
                    if m > 0 then
                        r.trend = last.ratio - before / m
                    end
                end
            end
            r.lastWork = FOReports.lastFieldWork(info, harvestDays)
            results[info.id] = r
        end
        return results
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Year review
---------------------------------------------------------------------------------------------------------------------

-- every in-game year the logs know, newest first (the current one always)
function FOReports.getYears()
    local set = {[F.now().year] = true}
    if FOMoneyLog ~= nil and FOMoneyLog.getMonths ~= nil then
        for _, m in ipairs(FOMoneyLog.getMonths() or {}) do
            set[m.year] = true
        end
    end
    if FOHarvestLog ~= nil and FOHarvestLog.collect ~= nil then
        for _, list in pairs(FOHarvestLog.collect() or {}) do
            for _, s in ipairs(list) do
                set[s.year] = true
            end
        end
    end
    if FOSnapshots ~= nil and FOSnapshots.getAnimals ~= nil then
        for _, snap in ipairs(FOSnapshots.getAnimals() or {}) do
            if snap.year ~= nil then
                set[snap.year] = true
            end
        end
    end
    local years = {}
    for year in pairs(set) do
        if type(year) == "number" and year > 0 then
            table.insert(years, year)
        end
    end
    table.sort(years, function(a, b) return a > b end)
    return years
end

local function moneyYear(year)
    local r = {income = 0, expenses = 0, net = 0, months = {}, count = 0, missions = 0, missionCount = 0}
    if FOMoneyLog == nil or FOMoneyLog.getMonths == nil then
        return r
    end
    for _, m in ipairs(FOMoneyLog.getMonths() or {}) do
        if m.year == year then
            r.months[m.period] = m
            r.count = r.count + 1
            r.income = r.income + m.income
            r.expenses = r.expenses + m.expenses
            local s = m.stats ~= nil and m.stats.missionIncome or nil
            if s ~= nil then
                r.missions = r.missions + (s.income or 0)
            end
            if r.best == nil or m.net > r.best.net then
                r.best = m
            end
            if r.worst == nil or m.net < r.worst.net then
                r.worst = m
            end
        end
    end
    r.net = r.income + r.expenses
    for _, e in ipairs(FOMoneyLog.getEntries ~= nil and FOMoneyLog.getEntries() or {}) do
        if e.y == year and e.s == "missionIncome" and type(e.a) == "number" and e.a > 0 then
            r.missionCount = r.missionCount + 1
        end
    end
    return r
end

local function harvestYear(year)
    local r = {crops = {}, liters = 0, ha = 0, seasons = 0}
    if FOHarvestLog == nil or FOHarvestLog.collect == nil then
        return r
    end
    local byName = {}
    for fieldId, list in pairs(FOHarvestLog.collect() or {}) do
        for _, s in ipairs(list) do
            if s.year == year then
                local c = byName[s.cropName]
                if c == nil then
                    c = {name = s.cropName, title = s.title, crop = s.crop, liters = 0, ha = 0, fields = 0, base = s.base}
                    byName[s.cropName] = c
                    table.insert(r.crops, c)
                end
                c.liters = c.liters + s.liters
                c.ha = c.ha + (s.areaUsed or 0)
                c.fields = c.fields + 1
                r.liters = r.liters + s.liters
                r.ha = r.ha + (s.areaUsed or 0)
                r.seasons = r.seasons + 1
                if s.ratio ~= nil then
                    local entry = {fieldId = fieldId, ratio = s.ratio, title = s.title, perHa = s.perHa}
                    if r.bestField == nil or s.ratio > r.bestField.ratio then
                        r.bestField = entry
                    end
                    if r.worstField == nil or s.ratio < r.worstField.ratio then
                        r.worstField = entry
                    end
                end
            end
        end
    end
    for _, c in ipairs(r.crops) do
        c.perHa = c.ha > 0 and c.liters / c.ha or nil
    end
    F.sortBy(r.crops, function(c) return c.liters end, true)
    return r
end

local function animalsYear(year)
    if FOSnapshots == nil or FOSnapshots.getAnimals == nil then
        return nil
    end
    local r, prev = nil, nil
    for _, snap in ipairs(FOSnapshots.getAnimals() or {}) do
        if snap.year == year then
            if r == nil then
                r = {start = snap.total or 0, births = 0, losses = 0, days = 0}
            else
                r.losses = r.losses + FOReports.animalLosses(prev, snap)
                r.births = r.births + (snap.births or 0)
            end
            r.finish = snap.total or 0
            r.days = r.days + 1
            prev = snap
        end
    end
    return r
end

local function productionYear(year)
    if FOSnapshots == nil or FOSnapshots.getProduction == nil then
        return nil
    end
    local r = nil
    for _, snap in ipairs(FOSnapshots.getProduction() or {}) do
        if snap.year == year then
            r = r or {made = 0, profit = 0, value = 0, days = 0}
            r.days = r.days + 1
            r.profit = r.profit + (snap.profit or 0)
            r.value = r.value + (snap.value or 0)
            for _, recipe in ipairs(snap.recipes or {}) do
                for _, out in ipairs(recipe.outputs or {}) do
                    r.made = r.made + (out.liters or 0)
                end
            end
        end
    end
    return r
end

local function machinesYear(year)
    local r = {hours = 0, repairs = 0, repairCost = 0, value = nil}
    if FOFleetLog == nil then
        return r
    end
    if FOFleetLog.getHistory ~= nil then
        for _, h in pairs(FOFleetLog.getHistory() or {}) do
            for key, m in pairs(h.months or {}) do
                if math.floor(key / 100) == year then
                    r.hours = r.hours + (m.hours or 0)
                end
            end
        end
    end
    if FOFleetLog.getEvents ~= nil then
        for _, ev in ipairs(FOFleetLog.getEvents() or {}) do
            if ev.k == "repair" and ev.day ~= nil and FOReports.dateOfDay(ev.day).year == year then
                r.repairs = r.repairs + 1
                r.repairCost = r.repairCost + (num(ev.pr) or 0)
            end
        end
    end
    if FOFleetLog.farmMonths ~= nil then
        for _, m in ipairs(FOFleetLog.farmMonths(nil, 36) or {}) do
            if m.y == year and (m.value or 0) > 0 then
                r.value = m.value
            end
        end
    end
    return r
end

-- one in-game year: {year, current, money, harvest, animals, production, machines}
function FOReports.getYearReview(year)
    return FOData.cached("reports.review." .. tostring(year), 4000, function()
        return {year = year, current = year == F.now().year, money = moneyYear(year), harvest = harvestYear(year),
                animals = animalsYear(year), production = productionYear(year), machines = machinesYear(year)}
    end)
end
