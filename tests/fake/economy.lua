-- Fake economy for the offline tests (loaded after tests/fakegame.lua, before the mod's scripts).
-- The game's finance statistics as the game keeps them: FinanceStats.statNames (the order of the finances page),
-- farm.stats.finances = today, farm.stats.financesHistory[i] = i days ago (a savegame stores <stats day="0..4">).
-- Also an owned building with a sell value (assets), and a few recorded days of the balance (FASHistory.money).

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

-- the balance at the start of the last days, as FASHistory records it (filled once the mod has loaded)
local function periodOfDay(monotonicDay)
    local env = g_currentMission.environment
    local index0 = (env.currentDayInPeriod - 1) - (env.currentMonotonicDay - monotonicDay)
    local period = env.currentPeriod + math.floor(index0 / env.daysPerPeriod)
    return (period - 1) % 12 + 1
end
FAKE_PERIOD_OF_DAY = periodOfDay

local oldLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if FASHistory ~= nil and FASHistory.money ~= nil and #FASHistory.money == 0 then
        local env = g_currentMission.environment
        local balance = 151000
        for d = env.currentMonotonicDay - 20, env.currentMonotonicDay do
            table.insert(FASHistory.money, {day = d, year = env.currentYear, period = periodOfDay(d), balance = balance})
            balance = balance + ((d * 7919) % 9000) - 2600
        end
    end
    if oldLoadFinished ~= nil then
        return oldLoadFinished(...)
    end
end
