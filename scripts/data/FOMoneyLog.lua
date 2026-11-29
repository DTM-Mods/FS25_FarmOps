-- FOMoneyLog: every money change of every farm, kept by the server (and in single player) in two server logs
-- (FOServerLog, saved with the savegame), so the history is complete even while no player of the farm was online.
--   "money"        one entry per money type and in-game hour (many small changes of one type within the same hour,
--                  like fuel, wages or running costs, are merged into one entry): max FOMoneyLog.MAX per farm
--   "moneyMonths"  one summary per finished in-game month (written at the month change), so the month-by-month
--                  history stays complete after the oldest raw entries have been dropped: max MAX_MONTHS per farm
-- Raw entry   {a = amount (+ income, - expense), s = statistic name (e.g. "purchaseFuel"), t = the money type's title
--              (a text key, left out when it is just "finance_<s>"), f = fill type name of a sale (when known),
--              y = year, p = period (1 = March), d = day in the period, h = hour, n = changes merged, day, seq}
-- Summary     {y, p, si_<stat> = income, se_<stat> = expenses (negative), partial = true when the month's first
--              entries had already been dropped from the raw log, day, seq}
-- The changes of the current in-game hour are kept in memory (FOMoneyLog.pending) and written to the log when the
-- hour ends (or the game saves), so an entry never changes after a client fetched it. Players read their farm's
-- entries with FOServerLog.get: a client simply sees the last finished hour.
--
-- Readers (farmId defaults to the player's farm):
--   getEntries(farmId)               raw entries, oldest first (+ the current hour on the server / in single player)
--   getMonths(farmId)                {{key, year, period, income, expenses, net, stats = {[stat] = {income, expenses}},
--                                      areas = {[area] = {income, expenses}}, entries, summary, partial}, ...} oldest first
--   getMonth(farmId, year, period)   one of those (an empty one when nothing was recorded)
--   getTotals(farmId, scope)         scope "month" | "lastMonth" | "year" | "all": the months added up (+ .months)
--   averageMonthly(farmId, n)        the last n finished months added up and divided by their number, or nil
--   getRecent(farmId, filter, n)     the newest raw entries (filter(entry) -> bool or nil), newest first
--   areaOf(stat), AREAS, statTitle(stat), entryTitle(entry), entryExtra(entry), entryStamp(entry), entryStampShort(entry),
--   monthKey(year, period), currentMonthKey(), monthLabel(m)
--
-- Game API used (VS = game source scratchpad/gs/dataS/scripts, file:line; SG = seen in a real savegame file;
-- MOD = used the same way by another mod; UNV = unverified, read with nil checks only):
--   FSBaseMission.addMoney(mission, amount, farmId, moneyType, addChange, showChange), appended here
--       signature VS (callers AIJob.lua:183, PlaceableHusbandryWater.lua:151, AbstractMission.lua:513); hooking the
--       class function MOD (FS25_MonthlyExpenseSheet: FSBaseMission.addMoney = Utils.prependedFunction(...)); no
--       caller uses a result (VS, every call above is a statement), so the appended hook changes nothing
--   moneyType.statistic / moneyType.title (text key)  MOD (MonthlyExpenseSheet, AdvancedFarmManager);
--       MoneyType.register(statistic, title) VS (FillTrigger.lua:16, EnvironmentalScore.lua:42)
--   statistic names (harvestIncome, purchaseFuel, ...)   SG farms.xml <finances><stats>
--   SellingStation.sellFillType(station, farmId, fillDelta, fillTypeIndex, ...) -> price: wrapped (overwritten,
--       results passed on unchanged) to know which fill type a sale pays for: VS signature (precisionFarming
--       EnvironmentalScore.lua:646); that it pays through addMoney MOD (MonthlyExpenseSheet onSellFillType)
--   FarmManager.SPECTATOR_FARM_ID (skipped: farm 0)   VS Placeable.lua:1546
--   g_farmManager:getFarms()                           VS per FOServerLog (daily samplers)
--   the year changes when period 1 (March) starts: MOD (MonthlyExpenseSheet month key year * 100 + period)
--   addModEventListener (own update: closes the hour / the month)   VS (every mod)

FOMoneyLog = FOMoneyLog or {}
FOMoneyLog.LOG = "money"
FOMoneyLog.MONTHS = "moneyMonths"
FOMoneyLog.MAX = 3000
FOMoneyLog.MAX_MONTHS = 120
FOMoneyLog.MIN_AMOUNT = 0.005
FOMoneyLog.TTL = 3000
FOMoneyLog.MAINTAIN_INTERVAL = 2000

FOServerLog.register(FOMoneyLog.LOG, {max = FOMoneyLog.MAX})
FOServerLog.register(FOMoneyLog.MONTHS, {max = FOMoneyLog.MAX_MONTHS})

local T = function(key, ...) return FarmOps.text(key, ...) end

-- the areas of the farm a money change belongs to (Profitability), in this order
FOMoneyLog.AREAS = {"fields", "animals", "productions", "contracts", "machines", "other", "investments"}
FOMoneyLog.AREA_OF = {
    harvestIncome = "fields", soldBales = "fields", purchaseSeeds = "fields", purchaseFertilizer = "fields",
    newAnimalsCost = "animals", soldAnimals = "animals", soldMilk = "animals", soldWool = "animals",
    purchaseWater = "animals", purchaseBales = "animals",
    productionCosts = "productions", soldProducts = "productions", incomeBga = "productions",
    propertyIncome = "productions", propertyMaintenance = "productions",
    missionIncome = "contracts",
    vehicleRunningCost = "machines", vehicleLeasingCost = "machines", purchaseFuel = "machines", wagePayment = "machines",
    newVehiclesCost = "investments", soldVehicles = "investments", newHandtoolsCost = "investments",
    soldHandtools = "investments", constructionCost = "investments", soldBuildings = "investments",
    fieldPurchase = "investments", fieldSelling = "investments", loan = "investments",
}

function FOMoneyLog.reset()
    FOMoneyLog.pending = {}            -- [farmId] = {list = {entry, ...}, byKey = {[key] = entry}}
    FOMoneyLog.pendingHour = nil       -- monotonic day * 24 + hour of the pending entries
    FOMoneyLog.checkedMonth = nil      -- month key the summaries were last checked for
    FOMoneyLog.lastMaintain = nil
    FOMoneyLog.sellingFillType = nil
end
FOMoneyLog.reset()

local function isAuthority()
    return not FarmOps.isMultiplayer() or FarmOps.isServer()
end
FOMoneyLog.isAuthority = isAuthority

function FOMoneyLog.monthKey(year, period)
    return (tonumber(year) or 1) * 12 + (tonumber(period) or 1) - 1
end

function FOMoneyLog.currentMonthKey()
    local now = FarmOps.now()
    return FOMoneyLog.monthKey(now.year, now.period)
end

-- year and period of a month key
function FOMoneyLog.monthOf(key)
    return math.floor(key / 12), key % 12 + 1
end

function FOMoneyLog.areaOf(stat)
    return FOMoneyLog.AREA_OF[stat] or "other"
end

---------------------------------------------------------------------------------------------------------------------
-- Recording (server / single player)
---------------------------------------------------------------------------------------------------------------------

local function round2(v)
    return math.floor(v * 100 + 0.5) / 100
end

-- writes the pending changes of finished hours to the log (all of them with force)
function FOMoneyLog.flush(force)
    local now = FarmOps.now()
    local hourKey = now.monotonicDay * 24 + now.hour
    if not force and FOMoneyLog.pendingHour == hourKey then
        return
    end
    local written = 0
    for farmId, pending in pairs(FOMoneyLog.pending) do
        for _, entry in ipairs(pending.list) do
            entry.a = round2(entry.a)
            if math.abs(entry.a) >= 0.01 then
                FOServerLog.append(FOMoneyLog.LOG, farmId, entry)
                written = written + 1
            end
        end
    end
    FOMoneyLog.pending = {}
    FOMoneyLog.pendingHour = hourKey
    if written > 0 and FOData ~= nil then
        FOData.invalidate()
    end
end

-- one money change; stat = the game's statistic name, title = the money type's text key, fillTypeName of a sale
function FOMoneyLog.record(farmId, amount, stat, title, fillTypeName)
    if not isAuthority() or type(farmId) ~= "number" or farmId <= 0 or type(amount) ~= "number" or amount ~= amount
        or math.abs(amount) < FOMoneyLog.MIN_AMOUNT or math.abs(amount) == math.huge then
        return
    end
    stat = type(stat) == "string" and stat ~= "" and stat or "other"
    title = type(title) == "string" and title or ""
    if title == "finance_" .. stat then
        title = ""
    end
    local now = FarmOps.now()
    local hourKey = now.monotonicDay * 24 + now.hour
    if FOMoneyLog.pendingHour ~= hourKey then
        FOMoneyLog.flush()
    end
    local pending = FOMoneyLog.pending[farmId]
    if pending == nil then
        pending = {list = {}, byKey = {}}
        FOMoneyLog.pending[farmId] = pending
    end
    local key = table.concat({stat, title, fillTypeName or "", amount > 0 and "+" or "-"}, "|")
    local entry = pending.byKey[key]
    if entry == nil then
        entry = {a = 0, s = stat, n = 0, y = now.year, p = now.period, d = now.day, h = now.hour, day = now.monotonicDay}
        if title ~= "" then
            entry.t = string.sub(title, 1, 80)
        end
        if fillTypeName ~= nil then
            entry.f = fillTypeName
        end
        pending.byKey[key] = entry
        table.insert(pending.list, entry)
    end
    entry.a = entry.a + amount
    entry.n = entry.n + 1
end

-- the hook's body (appended to FSBaseMission.addMoney: the money is already booked when this runs)
function FOMoneyLog.onAddMoney(mission, amount, farmId, moneyType, addChange, showChange)
    if not FarmOps.isLoaded or not isAuthority() then
        return
    end
    local spectator = FarmManager ~= nil and FarmManager.SPECTATOR_FARM_ID or 0
    if type(farmId) ~= "number" or farmId == spectator then
        return
    end
    local stat, title = "other", ""
    if type(moneyType) == "table" then
        if type(moneyType.statistic) == "string" and moneyType.statistic ~= "" then
            stat = moneyType.statistic
        end
        if type(moneyType.title) == "string" then
            title = moneyType.title
        end
    end
    local fillTypeName
    if type(amount) == "number" and amount > 0 and FOMoneyLog.sellingFillType ~= nil then
        fillTypeName = FarmOps.getFillTypeName(FOMoneyLog.sellingFillType)
    end
    FOMoneyLog.record(farmId, amount, stat, title, fillTypeName)
end

local function addMoneyHook(...)
    if FarmOps.guard ~= nil then
        FarmOps.guard("money log", FOMoneyLog.onAddMoney, ...)
    else
        FOMoneyLog.onAddMoney(...)
    end
end

if FSBaseMission ~= nil and FSBaseMission.addMoney ~= nil and Utils ~= nil and Utils.appendedFunction ~= nil then
    FSBaseMission.addMoney = Utils.appendedFunction(FSBaseMission.addMoney, addMoneyHook)
end

-- which fill type a selling point pays for right now (the results of the game's function are passed on unchanged)
local function endSale(...)
    FOMoneyLog.sellingFillType = nil
    return ...
end

if SellingStation ~= nil and SellingStation.sellFillType ~= nil and Utils ~= nil and Utils.overwrittenFunction ~= nil then
    SellingStation.sellFillType = Utils.overwrittenFunction(SellingStation.sellFillType,
        function(station, superFunc, farmId, fillDelta, fillTypeIndex, ...)
            FOMoneyLog.sellingFillType = type(fillTypeIndex) == "number" and fillTypeIndex or nil
            return endSale(superFunc(station, farmId, fillDelta, fillTypeIndex, ...))
        end)
end

-- the server: a summary for every finished month that has raw entries but no summary yet
function FOMoneyLog.summarize(farmId, currentKey)
    local have = {}
    for _, s in ipairs(FOServerLog.get(FOMoneyLog.MONTHS, farmId)) do
        if s.y ~= nil and s.p ~= nil then
            have[FOMoneyLog.monthKey(s.y, s.p)] = true
        end
    end
    local entries = FOServerLog.get(FOMoneyLog.LOG, farmId)
    local months, keys = {}, {}
    local oldest
    for _, e in ipairs(entries) do
        if type(e.a) == "number" and e.y ~= nil and e.p ~= nil then
            local key = FOMoneyLog.monthKey(e.y, e.p)
            oldest = oldest == nil and key or math.min(oldest, key)
            if key < currentKey and not have[key] then
                local m = months[key]
                if m == nil then
                    m = {y = e.y, p = e.p}
                    months[key] = m
                    table.insert(keys, key)
                end
                local field = (e.a > 0 and "si_" or "se_") .. tostring(e.s or "other")
                m[field] = round2((m[field] or 0) + e.a)
            end
        end
    end
    table.sort(keys)
    local full = #entries >= FOMoneyLog.MAX
    for _, key in ipairs(keys) do
        local m = months[key]
        if full and key == oldest then
            m.partial = true
        end
        FOServerLog.append(FOMoneyLog.MONTHS, farmId, m)
    end
    return #keys
end

-- the server: closes finished hours and months (called every few seconds and before the readers)
function FOMoneyLog.maintain(force)
    if not FarmOps.isLoaded or not isAuthority() then
        return
    end
    local t = g_time or 0
    if not force and FOMoneyLog.lastMaintain ~= nil and t >= FOMoneyLog.lastMaintain and t - FOMoneyLog.lastMaintain < FOMoneyLog.MAINTAIN_INTERVAL then
        return
    end
    FOMoneyLog.lastMaintain = t
    FOMoneyLog.flush()
    local currentKey = FOMoneyLog.currentMonthKey()
    if FOMoneyLog.checkedMonth == currentKey then
        return
    end
    FOMoneyLog.checkedMonth = currentKey
    local farmIds = {}
    for _, farm in ipairs(g_farmManager ~= nil and g_farmManager.getFarms ~= nil and g_farmManager:getFarms() or {}) do
        if type(farm) == "table" and type(farm.farmId) == "number" and farm.farmId > 0 then
            farmIds[farm.farmId] = true
        end
    end
    local byFarm = FOServerLog.logs ~= nil and FOServerLog.logs[FOMoneyLog.LOG] or nil
    for farmId, _ in pairs(byFarm or {}) do
        farmIds[farmId] = true
    end
    local written = 0
    for farmId, _ in pairs(farmIds) do
        written = written + FOMoneyLog.summarize(farmId, currentKey)
    end
    if written > 0 then
        FarmOps.debug("money log: %d month summaries written", written)
        if FOData ~= nil then
            FOData.invalidate()
        end
    end
end

-- the game saves: the current hour goes into the log first (FOServerLog.save is called from FOMain's save hook)
if FOServerLog.save ~= nil and Utils ~= nil and Utils.prependedFunction ~= nil then
    FOServerLog.save = Utils.prependedFunction(FOServerLog.save, function()
        if FarmOps.isLoaded and isAuthority() then
            FOMoneyLog.flush(true)
        end
    end)
end

-- own listener: the hour and the month change also when no money moves
FOMoneyLogListener = {}

function FOMoneyLogListener:loadMap(name)
    FOMoneyLog.reset()
end

function FOMoneyLogListener:update(dt)
    -- a sale that failed in the middle must not mark later money
    FOMoneyLog.sellingFillType = nil
    if FarmOps.isLoaded then
        FOMoneyLog.maintain()
    end
end

function FOMoneyLogListener:deleteMap()
    FOMoneyLog.reset()
end

if addModEventListener ~= nil then
    addModEventListener(FOMoneyLogListener)
end

---------------------------------------------------------------------------------------------------------------------
-- Reading (everywhere)
---------------------------------------------------------------------------------------------------------------------

-- the raw entries of a farm, oldest first (on the server / in single player with the current hour)
function FOMoneyLog.getEntries(farmId)
    farmId = farmId or FarmOps.getFarmId()
    FOMoneyLog.maintain()
    local list = FOServerLog.get(FOMoneyLog.LOG, farmId)
    local pending = FOMoneyLog.pending[farmId]
    if pending == nil or #pending.list == 0 then
        return list
    end
    local all = {}
    for _, entry in ipairs(list) do
        table.insert(all, entry)
    end
    for _, entry in ipairs(pending.list) do
        table.insert(all, entry)
    end
    return all
end

local function newMonth(key)
    local year, period = FOMoneyLog.monthOf(key)
    local m = {key = key, year = year, period = period, income = 0, expenses = 0, net = 0, stats = {}, areas = {}, entries = 0,
               summary = false, partial = false}
    for _, area in ipairs(FOMoneyLog.AREAS) do
        m.areas[area] = {income = 0, expenses = 0}
    end
    return m
end

local function addStat(m, stat, value)
    local s = m.stats[stat]
    if s == nil then
        s = {income = 0, expenses = 0}
        m.stats[stat] = s
    end
    if value > 0 then
        s.income = s.income + value
    else
        s.expenses = s.expenses + value
    end
end

local function finishMonth(m)
    m.income, m.expenses = 0, 0
    for _, area in ipairs(FOMoneyLog.AREAS) do
        m.areas[area] = {income = 0, expenses = 0}
    end
    for stat, s in pairs(m.stats) do
        m.income = m.income + s.income
        m.expenses = m.expenses + s.expenses
        local a = m.areas[FOMoneyLog.areaOf(stat)]
        a.income = a.income + s.income
        a.expenses = a.expenses + s.expenses
    end
    m.net = m.income + m.expenses
    return m
end

-- every recorded month of a farm, oldest first: summaries for finished months, raw entries for the others
function FOMoneyLog.getMonths(farmId)
    farmId = farmId or FarmOps.getFarmId()
    return FOData.cached("moneylog.months." .. tostring(farmId), FOMoneyLog.TTL, function()
        local entries = FOMoneyLog.getEntries(farmId)
        local summaries = FOServerLog.get(FOMoneyLog.MONTHS, farmId)
        local byKey, list = {}, {}
        local function month(key)
            local m = byKey[key]
            if m == nil then
                m = newMonth(key)
                byKey[key] = m
                table.insert(list, m)
            end
            return m
        end
        for _, s in ipairs(summaries) do
            if s.y ~= nil and s.p ~= nil then
                local m = month(FOMoneyLog.monthKey(s.y, s.p))
                if not m.summary then
                    m.summary = true
                    m.partial = s.partial == true
                    for field, value in pairs(s) do
                        if type(field) == "string" and type(value) == "number" then
                            local kind, stat = string.match(field, "^s([ie])_(.+)$")
                            if kind == "i" then
                                addStat(m, stat, math.abs(value))
                            elseif kind == "e" then
                                addStat(m, stat, -math.abs(value))
                            end
                        end
                    end
                end
            end
        end
        for _, e in ipairs(entries) do
            if type(e.a) == "number" and e.y ~= nil and e.p ~= nil then
                local m = month(FOMoneyLog.monthKey(e.y, e.p))
                m.entries = m.entries + 1
                if not m.summary then
                    addStat(m, tostring(e.s or "other"), e.a)
                end
            end
        end
        for _, m in ipairs(list) do
            finishMonth(m)
        end
        FarmOps.sortBy(list, function(m) return m.key end)
        return list
    end)
end

function FOMoneyLog.getMonthByKey(farmId, key)
    for _, m in ipairs(FOMoneyLog.getMonths(farmId)) do
        if m.key == key then
            return m
        end
    end
    return finishMonth(newMonth(key))
end

function FOMoneyLog.getMonth(farmId, year, period)
    return FOMoneyLog.getMonthByKey(farmId, FOMoneyLog.monthKey(year, period))
end

local function addUp(months)
    local total = newMonth(0)
    total.months = #months
    for _, m in ipairs(months) do
        for stat, s in pairs(m.stats) do
            local t = total.stats[stat]
            if t == nil then
                t = {income = 0, expenses = 0}
                total.stats[stat] = t
            end
            t.income = t.income + s.income
            t.expenses = t.expenses + s.expenses
        end
        total.entries = total.entries + m.entries
        total.partial = total.partial or m.partial
    end
    return finishMonth(total)
end
FOMoneyLog.addUp = addUp

-- scope "month" (the current one), "lastMonth", "year" (the current in-game year) or "all"
function FOMoneyLog.getTotals(farmId, scope)
    local now = FarmOps.now()
    local current = FOMoneyLog.monthKey(now.year, now.period)
    local picked = {}
    for _, m in ipairs(FOMoneyLog.getMonths(farmId)) do
        if scope == "all" or (scope == "year" and m.year == now.year) or (scope == "month" and m.key == current)
            or (scope == "lastMonth" and m.key == current - 1) then
            table.insert(picked, m)
        end
    end
    return addUp(picked)
end

-- the last n finished months added up and divided by their number (nil when none is recorded)
function FOMoneyLog.averageMonthly(farmId, n)
    local current = FOMoneyLog.currentMonthKey()
    local picked = {}
    local months = FOMoneyLog.getMonths(farmId)
    for i = #months, 1, -1 do
        local m = months[i]
        if m.key < current and m.key >= current - (n or 3) then
            table.insert(picked, m)
        end
    end
    if #picked == 0 then
        return nil
    end
    local total = addUp(picked)
    local avg = {months = #picked, income = total.income / #picked, expenses = total.expenses / #picked, stats = {}, areas = {}}
    avg.net = avg.income + avg.expenses
    for stat, s in pairs(total.stats) do
        avg.stats[stat] = {income = s.income / #picked, expenses = s.expenses / #picked}
    end
    for area, a in pairs(total.areas) do
        avg.areas[area] = {income = a.income / #picked, expenses = a.expenses / #picked}
    end
    return avg
end

-- the newest raw entries, newest first (the current hour first, then the log; nothing is copied)
function FOMoneyLog.getRecent(farmId, filter, n)
    farmId = farmId or FarmOps.getFarmId()
    local list = {}
    local pending = FOMoneyLog.pending[farmId]
    for _, entries in ipairs({pending ~= nil and pending.list or {}, FOServerLog.get(FOMoneyLog.LOG, farmId)}) do
        for i = #entries, 1, -1 do
            local e = entries[i]
            if type(e.a) == "number" and (filter == nil or filter(e)) then
                table.insert(list, e)
                if #list >= (n or 10) then
                    return list
                end
            end
        end
    end
    return list
end

function FOMoneyLog.hasData(farmId)
    return #FOMoneyLog.getMonths(farmId) > 0
end

---------------------------------------------------------------------------------------------------------------------
-- Texts
---------------------------------------------------------------------------------------------------------------------

function FOMoneyLog.statTitle(stat)
    if FOEconomy ~= nil and FOEconomy.categoryTitle ~= nil then
        return FOEconomy.categoryTitle(stat)
    end
    return tostring(stat)
end

function FOMoneyLog.areaTitle(area)
    return T("eco_area_" .. tostring(area))
end

-- what an entry was: the money type's own text, the good that was sold, or the statistic's name
function FOMoneyLog.entryTitle(entry)
    local title = entry.t
    if type(title) == "string" and title ~= "" then
        if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(title) then
            title = g_i18n:getText(title)
        elseif string.find(title, "^[%w_]+$") ~= nil and string.find(title, "_") ~= nil then
            -- a text key of another mod: readable words
            title = string.gsub(string.gsub(title, "^%l+_", ""), "_", " ")
            title = string.gsub(title, "(%l)(%u)", "%1 %2")
        end
    else
        title = FOMoneyLog.statTitle(entry.s or "other")
    end
    if entry.f ~= nil and g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeByName ~= nil then
        local fillType = g_fillTypeManager:getFillTypeByName(entry.f)
        if fillType ~= nil and fillType.title ~= nil then
            title = title .. ": " .. fillType.title
        end
    end
    return title
end

-- what is special about an entry beyond its statistic: the good that was sold, or the money type's own title
function FOMoneyLog.entryExtra(entry)
    if entry.f ~= nil and g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeByName ~= nil then
        local fillType = g_fillTypeManager:getFillTypeByName(entry.f)
        if fillType ~= nil and fillType.title ~= nil then
            return fillType.title
        end
    end
    if type(entry.t) == "string" and entry.t ~= "" then
        return FOMoneyLog.entryTitle({t = entry.t, s = entry.s})
    end
    return nil
end

-- "Aug 2 · 16:00" (with the year when it is not the current one)
function FOMoneyLog.entryStampShort(entry)
    local text = string.format("%s %d  ·  %02d:00", FarmOps.periodName(entry.p or 1, true), entry.d or 1, entry.h or 0)
    if entry.y ~= nil and entry.y ~= FarmOps.now().year then
        text = T("ui_yearShort", entry.y) .. "  ·  " .. text
    end
    return text
end

-- "Jun Y2"
function FOMoneyLog.monthLabel(m, short)
    return FarmOps.periodName(m.period, short ~= false) .. " " .. T("ui_yearShort", m.year)
end

-- "Y2 · Jun 3 · 14:00"
function FOMoneyLog.entryStamp(entry)
    return string.format("%s  ·  %s %d  ·  %02d:00", T("ui_yearShort", entry.y or 1), FarmOps.periodName(entry.p or 1, true),
        entry.d or 1, entry.h or 0)
end
