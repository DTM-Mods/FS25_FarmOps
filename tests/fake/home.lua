-- Fakes for Home, Calendar, Multiplayer and Settings (loaded after tests/fakegame.lua, before the mod's scripts):
--   the weather and its forecast (sun now, rain in 4 hours, then a mix of days; wind through the wind updater),
--   the game's farm statistics, more savegame settings (missionInfo), the time scale, the active mods and DLCs,
--   FarmOps's own translation files (for the language setting), a seasonal price curve for milk,
--   and - once the mission has started - the farm's reminders and goals (FOShared) and ten days of the server's
--   daily farm log, so every new tab has rows.

local mission = g_currentMission
local env = mission.environment

---------------------------------------------------------------------------------------------------------------------
-- Weather
---------------------------------------------------------------------------------------------------------------------

local W = {SUN = 1, CLOUDY = 2, RAIN = 3, SNOW = 4, FOG = 5, HAIL = 6, THUNDER = 7, TWISTER = 8}
if WeatherType == nil then
    WeatherType = W
end
if g_weatherTypeManager == nil then
    g_weatherTypeManager = {types = {}}
    for name, index in pairs(W) do
        g_weatherTypeManager.types[index] = {name = name, index = index}
    end
    function g_weatherTypeManager:getWeatherTypeByIndex(index) return self.types[index] end
end

if env.getDayAndDayTime == nil then
    function env:getDayAndDayTime(dayTime, day)
        while dayTime >= 86400000 do
            dayTime, day = dayTime - 86400000, day + 1
        end
        return day, dayTime  -- day first, as the game (AbstractMission.lua:774)
    end
end

-- the days ahead (1 = tomorrow ...)
fakeWeatherDays = {"RAIN", "CLOUDY", "SUN", "THUNDER", "SUN", "SNOW", "SUN"}

local function hoursAhead(dayTime, day)
    return (day - env.currentMonotonicDay) * 24 + (dayTime - env.dayTime) / 3600000
end

local function typeAt(h)
    if h < 24 then
        if h >= 4 and h < 10 then
            return W.RAIN
        end
        return W.SUN
    end
    return W[fakeWeatherDays[math.min(math.floor(h / 24), #fakeWeatherDays)]]
end

local weather = env.weather
if weather.getNextWeatherType == nil then
    function weather:getCurrentWeatherType() return W.SUN end
    function weather:getNextWeatherType(day, dayTime) return typeAt(hoursAhead(dayTime, day)) end
    function weather:getCurrentMinMaxTemperatures() return 11, 22 end
    function weather:getRainFallScale() return 0 end
    function weather:getTimeSinceLastRain() return 300 end
    weather.forecast = {
        getCurrentWeather = function(_) return {weatherType = W.SUN, temperature = 18.4} end,
        getHourlyForecast = function(_, h) return {weatherType = typeAt(h), temperature = 18 + h * 0.3, windSpeed = 2.5 + h * 0.4} end,
        getDailyForecast = function(_, d)
            return {weatherType = W[fakeWeatherDays[d] or "SUN"], lowTemp = 8 + d, highTemp = 19 + d, windSpeed = d == 3 and 9.5 or 3}
        end,
    }
    weather.windUpdater = {listeners = {}}
    function weather.windUpdater:addWindChangedListener(listener)
        table.insert(self.listeners, listener)
        listener:setWindValues(1, 0, 3.5, 1)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- The game's farm statistics (savegame names; km, liters, hectares, minutes)
---------------------------------------------------------------------------------------------------------------------

local function stats(scale)
    local t = {}
    local values = {traveledDistance = 1327.4, tractorDistance = 994.3, truckDistance = 233.2, carDistance = 99.9,
        fuelUsage = 120296.9, seedUsage = 215764.1, sprayUsage = 2038034.4, workedHectares = 3804.2, cultivatedHectares = 17.5,
        plowedHectares = 273.9, sownHectares = 720.7, sprayedHectares = 1405.1, threshedHectares = 1999.1, workedTime = 8685.9,
        baleCount = 226, wrappedBales = 361, missionCount = 36, plantedTreeCount = 290, cutTreeCount = 342,
        repairVehicleCount = 527, playTime = 67549.1, breedCowsCount = 12, breedSheepCount = 4, breedPigsCount = 0}
    for name, value in pairs(values) do
        t[name] = {total = value * scale, session = math.floor(value * scale / 50)}
    end
    return t
end
for id, farm in pairs(farms) do
    farm.stats = farm.stats or {}
    if farm.stats.statistics == nil then
        farm.stats.statistics = stats(id == 1 and 1 or 0.4)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Savegame settings, time scale, game version
---------------------------------------------------------------------------------------------------------------------

local more = {savegameName = "Green Acres test", creationDate = "2026-09-22", saveDateFormatted = "2026-11-28",
    mapTitle = "Sample Map", timeScale = 5, autoSaveInterval = 30, fuelUsage = 2, dirtInterval = 3, helperBuyFuel = true,
    helperBuySeeds = false, helperBuyFertilizer = false, helperSlurrySource = 2, helperManureSource = 1,
    fruitDestruction = true, isSnowEnabled = true, trafficEnabled = true, stopAndGoBraking = true, trailerFillLimit = false,
    automaticMotorStartEnabled = true, plannedDaysPerPeriod = 3, playTime = 6750.5}
for key, value in pairs(more) do
    if mission.missionInfo[key] == nil then
        mission.missionInfo[key] = value
    end
end
if mission.getEffectiveTimeScale == nil then
    function mission:getEffectiveTimeScale() return 5 end
end
if mission.getHasPlayerPermission == nil then
    function mission:getHasPlayerPermission(name) return name ~= "manageRights" end
end
g_gameVersionDisplay = g_gameVersionDisplay or "1.25.1.0"
mission.missionDynamicInfo.serverName = mission.missionDynamicInfo.serverName or "DTM test server"
mission.missionDynamicInfo.capacity = mission.missionDynamicInfo.capacity or 16

---------------------------------------------------------------------------------------------------------------------
-- Active mods and DLCs (the map "FS25_Test.SampleMap" is a mod too)
---------------------------------------------------------------------------------------------------------------------

if g_modIsLoaded == nil then
    g_modIsLoaded = {FS25_FarmOps = true, FS25_AutoDrive = true, FS25_Courseplay = true, FS25_MonthlyExpenseSheet = true,
                     FS25_FarmInventory = true, FS25_Test = true, FS25_SomeTractor = true, pdlc_macDonPack = true}
end
if g_modManager == nil then
    local titles = {FS25_FarmOps = "FarmOps", FS25_AutoDrive = "AutoDrive Overdrive", FS25_Courseplay = "CourseCorrect",
                    FS25_MonthlyExpenseSheet = "Monthly Expense Sheet Pro Edition", FS25_FarmInventory = "Farm Inventory",
                    FS25_Test = "Test Map", FS25_SomeTractor = "Some Tractor", pdlc_macDonPack = "MacDon Pack"}
    g_modManager = {}
    function g_modManager:getModByName(name)
        if titles[name] == nil then
            return nil
        end
        return {modName = name, title = titles[name], version = "1.0.0.0", isDLC = string.sub(name, 1, 5) == "pdlc_"}
    end
end

---------------------------------------------------------------------------------------------------------------------
-- FarmOps's own translation files (the language setting lists the ones that exist)
---------------------------------------------------------------------------------------------------------------------

local function languageFile(texts)
    local data, i = {}, 0
    for name, text in pairs(texts) do
        data[string.format("l10n.texts.text(%d)#name", i)] = name
        data[string.format("l10n.texts.text(%d)#text", i)] = text
        i = i + 1
    end
    return data
end
FAKE_XML[g_currentModDirectory .. "translations/translation_en.xml"] = languageFile({fo_tab_settings_game = "Game"})
FAKE_XML[g_currentModDirectory .. "translations/translation_de.xml"] = languageFile({fo_tab_settings_game = "Spiel",
    fo_set_language = "Sprache"})
-- the other 25 languages FarmOps ships, as in the game (one text each; the full files are checked by the static tests)
for _, code in ipairs({"fr", "es", "it", "pl", "cz", "nl", "pt", "br", "ru", "uk", "hu", "ro", "tr", "da", "sv", "no", "fi",
                       "jp", "kr", "cs", "ct", "ea", "fc", "id", "vi"}) do
    FAKE_XML[g_currentModDirectory .. "translations/translation_" .. code .. ".xml"] =
        languageFile({fo_tab_settings_game = "Game (" .. code .. ")"})
end

---------------------------------------------------------------------------------------------------------------------
-- A seasonal price curve for milk (the market fake gives the cereals one)
---------------------------------------------------------------------------------------------------------------------

local milk = g_fillTypeManager:getFillTypeByName("MILK")
if milk ~= nil and milk.economy == nil then
    milk.economy = {factors = {}, history = {}}
    for period, factor in ipairs({0.95, 0.92, 0.9, 0.9, 0.93, 0.98, 1.02, 1.06, 1.1, 1.12, 1.08, 1.0}) do
        milk.economy.factors[period] = factor
        milk.economy.history[period] = factor * milk.pricePerLiter
    end
end

---------------------------------------------------------------------------------------------------------------------
-- When the mission has started: reminders, goals and the daily farm log (FOShared / FOServerLog, as the server keeps them)
---------------------------------------------------------------------------------------------------------------------

Mission00.loadMission00Finished = Utils.appendedFunction(Mission00.loadMission00Finished, function()
    if FOShared == nil or FOShared.put == nil then
        return
    end
    local reminders = {
        {text = "Buy seed for field 3", period = 6, day = 2, year = 2, fieldId = 3, module = "", author = "Player One"},
        {text = "Pay the vet", period = 5, day = 1, year = 2, fieldId = 0, module = "animals", author = "Player Two"},
        {text = "Order lime for the autumn", period = 8, day = 1, year = 0, fieldId = 0, module = "", author = "Player One"},
        {text = "Clean the barn", period = 6, day = 1, year = 0, fieldId = 0, module = "", author = "Player One", doneYear = 2},
        {text = "Service the combine", period = 7, day = 3, year = 2, fieldId = 0, module = "machines", author = "Player Two"},
    }
    for _, r in ipairs(reminders) do
        r.created, r.doneYear = 45, r.doneYear or 0
        FOShared.put("reminder", nil, r)
    end
    local goals = {
        {type = "balance", target = 250000},
        {type = "area", target = 40},
        {type = "animals", target = 50},
        {type = "loanFree", target = 0, start = 50000},
        {type = "harvest", target = 100000, crop = "WHEAT"},
        {type = "machines", target = 1},
        {type = "stock", target = 50000, crop = "WHEAT"},
        {type = "netWorth", target = 2000000},
    }
    for _, g in ipairs(goals) do
        g.author, g.created, g.doneDay = "Player One", 40, 0
        FOShared.put("goal", nil, g)
    end
    if FOServerLog ~= nil and FOServerLog.append ~= nil then
        for day = 42, 51 do
            local n = day - 42
            FOServerLog.append("farmStats", 1, {day = day, balance = 150000 + n * 4200, loan = 50000, fields = n < 5 and 5 or 6,
                areaHa = n < 5 and 17.5 or 23.8, animals = 340 + n * 3, machines = n < 7 and 8 or 9, machineValue = 1640000 - n * 2500,
                workedHa = 3700 + n * 9, distance = 1300 + n * 2.5, playTime = 67000 + n * 50, missions = 30 + math.floor(n / 3)})
        end
    end
end)
