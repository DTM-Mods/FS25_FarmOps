-- Fake economy for the offline tests (loaded after tests/fakegame.lua, before the mod's scripts).
-- The game's finance statistics as the game keeps them: FinanceStats.statNames (the order of the finances page),
-- farm.stats.finances = today, farm.stats.financesHistory[i] = i days ago (a savegame stores <stats day="0..4">).
-- Also an owned building with a sell value (assets), and a few recorded days of the balance (FOHistory.money).
-- The money log: MoneyType (statistic + title text key, MoneyType.register), FSBaseMission.addMoney (the class function
-- FOMoneyLog appends to; g_currentMission:addMoney calls it like the game's mission object), SellingStation.sellFillType
-- (pays through addMoney), 52 days of recorded money changes for farm 1 (and a few for farm 2) written with
-- FOServerLog.append after the savegame has loaded, a few changes of the current hour through the hook, and budget
-- limits (FOShared kind "budget"): fuel almost used, wages over the limit.

FinanceStats = FinanceStats or {}
FinanceStats.statNames = FinanceStats.statNames or {
    "newVehiclesCost", "soldVehicles", "newHandtoolsCost", "soldHandtools", "newAnimalsCost", "soldAnimals",
    "constructionCost", "soldBuildings", "fieldPurchase", "fieldSelling", "vehicleRunningCost", "vehicleLeasingCost",
    "propertyMaintenance", "propertyIncome", "productionCosts", "soldWood", "soldBales", "soldWool", "soldMilk",
    "soldProducts", "purchaseFuel", "purchaseSeeds", "purchaseFertilizer", "purchaseSaplings", "purchaseWater",
    "purchaseBales", "purchasePallets", "harvestIncome", "incomeBga", "missionIncome", "wagePayment", "other",
    "loanInterest",
}
FinanceStats.statNamesI18n = FinanceStats.statNamesI18n or {}

-- the game's own texts of a few statistics (the others fall back to a readable name)
TEXTS["finance_harvestIncome"] = "Harvest income"
TEXTS["finance_soldMilk"] = "Milk sales"
TEXTS["finance_purchaseFuel"] = "Fuel"
TEXTS["finance_loanInterest"] = "Loan interest"

local function day(values)
    local finances = {}
    for _, name in ipairs(FinanceStats.statNames) do
        finances[name] = 0
    end
    for name, value in pairs(values) do
        finances[name] = value
    end
    return finances
end

local farm = farms[1]
-- today: keep what fakegame.lua set and add more categories
for name, value in pairs({soldProducts = 4150, missionIncome = 6500, propertyMaintenance = -310, loanInterest = -96,
                          productionCosts = -880, purchaseSeeds = -1450, vehicleRunningCost = -260, other = -75}) do
    farm.stats.finances[name] = value
end
if #farm.stats.financesHistory == 0 then
    farm.stats.financesHistory = {
        day({harvestIncome = 31800, soldMilk = 1980, purchaseFuel = -1240, wagePayment = -950, loanInterest = -96,
             propertyMaintenance = -310, vehicleRunningCost = -410, purchaseFertilizer = -2600, other = 120}),
        day({soldMilk = 2050, soldBales = 3400, missionIncome = 9200, purchaseFuel = -560, wagePayment = -620, loanInterest = -96,
             propertyMaintenance = -310, newAnimalsCost = -12000}),
        day({soldMilk = 1890, soldWool = 640, fieldPurchase = -168000, loanInterest = -90, propertyMaintenance = -310,
             purchaseSeeds = -3100, wagePayment = -1100, other = -40}),
        day({soldMilk = 2010, soldProducts = 5800, soldVehicles = 22500, loanInterest = -90, propertyMaintenance = -310,
             purchaseFuel = -880, productionCosts = -1300}),
    }
end

-- a building the farm owns (no specialization: only its value counts)
local shed = {name = "Machine shed", ownerFarmId = 1, rootNode = {x = -520, z = 180}, uniqueId = "fakeShed1",
              price = 85000, age = 14, configFileName = "data/placeables/machineShed.xml", storeItem = {name = "Machine shed"}}
function shed:getName() return self.name end
function shed:getOwnerFarmId() return self.ownerFarmId end
function shed:getUniqueId() return self.uniqueId end
function shed:getPrice() return self.price end
function shed:getMonetaryValue() return 61200 end
function shed:getSellPrice() return 61200, false end
function shed:getDailyUpkeep() return 42 end
table.insert(g_currentMission.placeableSystem.placeables, shed)

-- the balance at the start of the last days, as FOHistory records it (filled once the mod has loaded)
local function periodOfDay(monotonicDay)
    local env = g_currentMission.environment
    local index0 = (env.currentDayInPeriod - 1) - (env.currentMonotonicDay - monotonicDay)
    local period = env.currentPeriod + math.floor(index0 / env.daysPerPeriod)
    return (period - 1) % 12 + 1
end
FAKE_PERIOD_OF_DAY = periodOfDay

local oldLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if FOHistory ~= nil and FOHistory.money ~= nil and #FOHistory.money == 0 then
        local env = g_currentMission.environment
        local balance = 151000
        for d = env.currentMonotonicDay - 20, env.currentMonotonicDay do
            table.insert(FOHistory.money, {day = d, year = env.currentYear, period = periodOfDay(d), balance = balance})
            balance = balance + ((d * 7919) % 9000) - 2600
        end
    end
    if oldLoadFinished ~= nil then
        return oldLoadFinished(...)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Money: the game's money types, addMoney, a selling station's sale
---------------------------------------------------------------------------------------------------------------------

MoneyType = MoneyType or {}
local nextMoneyTypeId = 1
if MoneyType.register == nil then
    function MoneyType.register(statistic, title, customEnvironment)
        local moneyType = {id = nextMoneyTypeId, statistic = statistic, title = title}
        nextMoneyTypeId = nextMoneyTypeId + 1
        return moneyType
    end
end
for name, statistic in pairs({HARVEST_INCOME = "harvestIncome", PURCHASE_FUEL = "purchaseFuel", AI = "wagePayment",
                              VEHICLE_RUNNING_COSTS = "vehicleRunningCost", PURCHASE_SEEDS = "purchaseSeeds",
                              PURCHASE_FERTILIZER = "purchaseFertilizer", MISSIONS = "missionIncome", SOLD_MILK = "soldMilk",
                              SOLD_PRODUCTS = "soldProducts", PROPERTY_MAINTENANCE = "propertyMaintenance",
                              LEASING_COSTS = "vehicleLeasingCost", SHOP_VEHICLE_BUY = "newVehiclesCost"}) do
    MoneyType[name] = MoneyType[name] or MoneyType.register(statistic, "finance_" .. statistic)
end
-- a mod's own money type booked as "other" with its own title
FAKE_DELIVERY_MONEY = MoneyType.register("other", "fake_finance_delivery")

FarmManager = FarmManager or {}
FarmManager.SPECTATOR_FARM_ID = FarmManager.SPECTATOR_FARM_ID or 0

if FSBaseMission.addMoney == nil then
    function FSBaseMission.addMoney(mission, amount, farmId, moneyType, addChange, showChange)
        local farm = farms[farmId]
        if farm ~= nil then
            farm.money = farm.money + amount
        end
    end
end
-- the mission object resolves addMoney through its class at call time (the hooked version)
function g_currentMission:addMoney(...)
    return FSBaseMission.addMoney(self, ...)
end

SellingStation = SellingStation or {}
if SellingStation.sellFillType == nil then
    function SellingStation.sellFillType(station, farmId, fillDelta, fillTypeIndex, toolType, extraAttributes)
        local perLiter = station ~= nil and station.getEffectiveFillTypePrice ~= nil and station:getEffectiveFillTypePrice(fillTypeIndex) or 0.4
        local price = fillDelta * perLiter
        g_currentMission:addMoney(price, farmId, MoneyType.HARVEST_INCOME, true)
        return price
    end
end

---------------------------------------------------------------------------------------------------------------------
-- The money log of the last 52 in-game days (3 days per month: day 0 = year 1, March, day 1)
---------------------------------------------------------------------------------------------------------------------

local function stampOf(d, hour)
    local index = math.floor(d / 3)
    return {y = 1 + math.floor(index / 12), p = index % 12 + 1, d = d % 3 + 1, h = hour, day = d}
end

local function wobble(d, k)
    return ((d * 7919 + k * 104729) % 1000) / 1000
end

local function fakeMoneyLog(farmId, scale, untilHour)
    local today = g_currentMission.environment.currentMonotonicDay
    local thisMonth = {}
    local function add(d, hour, amount, stat, fillType, title)
        if d == today and hour >= untilHour then
            return
        end
        local e = stampOf(d, hour)
        e.a = math.floor(amount * scale * 100 + 0.5) / 100
        e.s = stat
        e.n = 1 + math.floor(wobble(d, hour) * 6)
        e.f = fillType
        e.t = title
        FOServerLog.append(FOMoneyLog.LOG, farmId, e)
        local s = stampOf(today, 0)
        if e.y == s.y and e.p == s.p then
            thisMonth[stat] = (thisMonth[stat] or 0) + e.a
        end
    end
    for d = 0, today do
        local period = stampOf(d, 0).p
        add(d, 0, -310, "propertyMaintenance")
        add(d, 0, -96, "loanInterest")
        add(d, 6, -250 - 200 * wobble(d, 1), "productionCosts")
        add(d, 7, 1800 + 400 * wobble(d, 2), "soldMilk", "MILK")
        add(d, 9, -300 - 600 * wobble(d, 3), "purchaseFuel")
        add(d, 10, -200 - 500 * wobble(d, 4), "wagePayment")
        add(d, 12, -100 - 200 * wobble(d, 5), "vehicleRunningCost")
        add(d, 14, -300 - 300 * wobble(d, 6), "purchaseFuel")
        add(d, 15, -150 - 300 * wobble(d, 7), "wagePayment")
        add(d, 18, -200 - 250 * wobble(d, 8), "productionCosts")
        if d % 2 == 0 then
            add(d, 17, 900 + 700 * wobble(d, 9), "soldProducts", "FLOUR")
        end
        if period == 1 or period == 2 or period == 7 then
            add(d, 11, -1500 - 2000 * wobble(d, 10), "purchaseSeeds")
        end
        if period == 2 or period == 3 or period == 8 then
            add(d, 13, -1200 - 1400 * wobble(d, 11), "purchaseFertilizer")
        end
        if period == 5 or period == 6 then
            add(d, 16, 15000 + 17000 * wobble(d, 12), "harvestIncome", ({"WHEAT", "BARLEY", "CANOLA"})[d % 3 + 1])
        elseif period == 8 then
            add(d, 16, 12000 + 9000 * wobble(d, 13), "harvestIncome", d % 2 == 0 and "MAIZE" or "SUGARBEET")
        end
        if period == 4 or period == 9 then
            add(d, 19, 2000 + 1500 * wobble(d, 14), "soldBales", "STRAW")
        end
        if d % 7 == 3 then
            add(d, 20, 4000 + 5000 * wobble(d, 15), "missionIncome")
        end
        if d % 9 == 4 then
            add(d, 8, -180 - 120 * wobble(d, 16), "other", nil, "fake_finance_delivery")
        end
    end
    add(20, 11, -85000, "newVehiclesCost")
    add(21, 11, 22500, "soldVehicles")
    add(30, 10, -168000, "fieldPurchase")
    add(33, 9, -12000, "newAnimalsCost")
    add(40, 15, 18000, "soldAnimals")
    return thisMonth
end

local oldMoneyLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if FOMoneyLog ~= nil and FOServerLog ~= nil and #FOServerLog.get(FOMoneyLog.LOG, 1) == 0 then
        local env = g_currentMission.environment
        local nowHour = math.floor(env.dayTime / 3600000)
        local thisMonth = fakeMoneyLog(1, 1, nowHour)
        fakeMoneyLog(2, 0.4, nowHour)
        -- the current hour, through the game's own paths (merged into one entry per type)
        FarmOps.isLoaded = true
        g_currentMission:addMoney(-120, 1, MoneyType.VEHICLE_RUNNING_COSTS, false)
        g_currentMission:addMoney(-80, 1, MoneyType.VEHICLE_RUNNING_COSTS, false)
        g_currentMission:addMoney(-45.5, 1, FAKE_DELIVERY_MONEY, true)
        g_currentMission:addMoney(50, 0, MoneyType.MISSIONS, true)
        local station = FAKE_STATIONS ~= nil and FAKE_STATIONS[1] or nil
        SellingStation.sellFillType(station, 1, 9000, g_fillTypeManager:getFillTypeIndexByName("WHEAT"))
        -- budget limits: fuel almost used (80 %+), wages over the limit, seeds with room left
        local fuel = -(thisMonth.purchaseFuel or 0)
        local wages = -(thisMonth.wagePayment or 0)
        FOShared.put("budget", "fuel", {limit = math.floor(fuel / 0.88)})
        FOShared.put("budget", "wages", {limit = math.floor(wages * 0.8)})
        FOShared.put("budget", "seeds", {limit = 6000})
        FOShared.put("budget", "bogus", {limit = 100})
        FOShared.put("budget", "leasing", {limit = -5})
    end
    if oldMoneyLoadFinished ~= nil then
        return oldMoneyLoadFinished(...)
    end
end
