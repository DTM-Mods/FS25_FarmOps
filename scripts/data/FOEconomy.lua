-- FOEconomy: the farm's money: balance, the game's finance statistics (today and the last days), the loan, and what
-- the farm owns (machines, land, buildings, stock) for the net worth.
--
-- Shared interface (docs/DEV_GUIDE.md), cached:
--   FOEconomy.getSummary() -> {balance, loan, loanMax, loanAvailable, incomeToday, expensesToday, profitToday,
--       interestToday, incomeYesterday, expensesYesterday, changeToday (nil until FOHistory has today's start),
--       monthIncome, monthExpenses, monthNet (this in-game month, from the money log), assets, machines, land,
--       buildings, stock, netWorth}
-- Readers for the Economy view:
--   getDays()            {{index (0 = today, 1 = yesterday, ...), values = {[stat] = money}, income, expenses, net}, ...}
--   getCategories(sign)  +1: income parts, -1: expense parts: {{name, title, icon, values = {[dayIndex] = money}, total}, ...}
--   getLoan()            {loan (the game's), max, available, interest = {[dayIndex] = money}, els = {...}, elsActive,
--                         elsTotal, total}
--   getAssets()          {items = {{key, group, name, value, ...}}, machines, land, buildings, stock, total}
--   dayLabel(i, short), categoryTitle(stat), openGameFinances(ctx)
--   getBudget()          the farm's monthly budget: {categories = {{id, icon, title, limit, spent, share, status
--                         ("none" | "ok" | "near" | "over"), projected, lastMonth, average}, ...}, elapsed, ...}
--   setBudgetLimit(id, money) / clearBudgetLimit(id) / parseMoney(text) / budgetCategoryOf(stat)
--   getProfitability(scope)  scope "month" | "year" | "all": {areas = {{id, income, expenses, net, stats}}, crops, ...}
--   getForecast()        the next 12 in-game months: {months = {{period, year, harvest, income, costs, net, balance}},
--                         harvests, monthly = {...}, ...}  (an estimate: see the function)
-- Shared farm data: FOShared kind "budget" (gid = budget category id, data = {limit = money per in-game month}).
-- Alert source "economy" (setting notifyEconomy): a budget category at 80 % (warning) or 100 % (critical) this month.
-- The money log (FOMoneyLog) gives the months; the game's own statistics only keep 5 days.
--
-- Game API used (VS = game source scratchpad/gs/dataS/scripts, file:line; SG = seen in a real savegame file;
-- MOD = used the same way by other mods; UNV = unverified, read with nil checks only):
--   farm:getBalance() / farm.money                                      FarmOps.getBalance (VS per API notes)
--   farm.stats.finances[stat] (today), farm.stats.financesHistory[i] (i days ago, newest first)
--       SG farms.xml <finances><stats day="0..4"> (the game keeps today + 4 days); the fields in memory MOD (DigitalDTM);
--       newest-first order: SG (day="i" is written for history entry i)
--   FinanceStats.statNames (order), FinanceStats.statNamesI18n[stat]  MOD (EnhancedLoanSystem, PlayerTradingPlus)
--   game texts "finance_<stat>"                                         MOD (MonthlyExpenseSheet, DigitalDTM)
--   farm.loan                                                           SG farms.xml <farm loan=...>, MOD (EnhancedLoanSystem)
--   farm.loanMax                                                        MOD (DigitalDTM), UNV
--   Enhanced Loan System (optional mod): FS25_EnhancedLoanSystem.g_els_loanManager.loans[farmId] = {{amount,
--       restAmount, interest (% a year), restDuration (months), paidOff}}  MOD (its own ELS_loan.lua), read only
--   the game's Finances page: g_gui:showGui("InGameMenu") + g_messageCenter:publish(MessageType.GUI_INGAME_OPEN_FINANCES_SCREEN)
--                                                                       VS LoanTrigger.lua:58-59 (only opens the page)
--   vehicles: vehicleSystem.vehicles, getOwnerFarmId, getSellPrice, getPrice, getFullName, getUniqueId, getPropertyState
--       (VehiclePropertyState.OWNED), spec_pallet, configFileName     VS Vehicle.lua:2515, 2522, 4123, 4256, 4442;
--                                                                       PlaceableVehicle.lua:84; Pallet spec: API notes
--   farmland: g_farmlandManager:getFarmlands() (by id), :getFarmlandOwner(id), farmland.id / name / price / areaInHa
--                                                                       VS FarmlandManager.lua:407, 499; Farmland.lua:47-68
--   FOMarket.getStock / getBestPrice (stock value), FOHistory.money (balance per day)
--   placeables: getMonetaryValue() (else getSellPrice()), getPrice(), getDailyUpkeep() (needs .storeItem), configFileName
--                                                                       VS Placeable.lua:1311, 1503-1505, 1516-1525
--   forecast: FOFields.getOwn (crop, growthKind, areaHa, yieldFactor), FOCrops.getHarvest / monthsUntil /
--       expectedLiters / bestPrice / byName, FOShared.getPlannedCrop, FOMarket.getSeason (fillType.economy.factors VS
--       FillTypeDesc.lua:117-128), FOFleet.getAll (dailyCost / upkeep / leasePerDay), FOProduction.getPlants
--       (costPerHour) + hoursPerMonth, placeable getDailyUpkeep (above); all read with nil checks (other areas' files)
-- There is no game event to take or repay the loan in steps in the game source here, so the loan is shown only;
-- the Loan tab opens the game's own Finances page for that.

FOEconomy = {}
FOEconomy.TTL = 3000
FOEconomy.ASSET_TTL = 10000
FOEconomy.MAX_PAST_DAYS = 4

local T = function(key, ...) return FarmOps.text(key, ...) end

-- icons of the finance statistics (sheet cells)
FOEconomy.STAT_ICONS = {
    newVehiclesCost = "tractor", soldVehicles = "tractor", vehicleRunningCost = "tractor", vehicleLeasingCost = "tractor",
    newHandtoolsCost = "wrench", soldHandtools = "wrench", newAnimalsCost = "animal", soldAnimals = "animal",
    soldMilk = "animal", soldWool = "animal", constructionCost = "home", soldBuildings = "home",
    propertyMaintenance = "home", propertyIncome = "home", fieldPurchase = "field", fieldSelling = "field",
    productionCosts = "factory", soldProducts = "factory", incomeBga = "factory", soldWood = "leaf",
    purchaseSaplings = "leaf", soldBales = "bale", purchaseBales = "bale", purchaseFuel = "fuel", purchaseSeeds = "wheat",
    purchaseFertilizer = "drop", purchaseWater = "drop", purchasePallets = "box", harvestIncome = "wheat",
    missionIncome = "contract", wagePayment = "people", loanInterest = "lock", loan = "lock", other = "dot",
}

---------------------------------------------------------------------------------------------------------------------
-- Finance statistics
---------------------------------------------------------------------------------------------------------------------

-- "newVehiclesCost" -> "New vehicles cost"
local function prettify(name)
    local text = string.gsub(tostring(name), "(%l)(%u)", "%1 %2")
    text = string.lower(text)
    return string.upper(string.sub(text, 1, 1)) .. string.sub(text, 2)
end

function FOEconomy.categoryTitle(name)
    if FinanceStats ~= nil and type(FinanceStats.statNamesI18n) == "table" then
        local title = FinanceStats.statNamesI18n[name]
        if type(title) == "string" and title ~= "" then
            return title
        end
    end
    return FarmOps.gameText("finance_" .. tostring(name), prettify(name))
end

-- the statistic names in the game's order, then any others found in `values` (sorted)
local function statNames(values)
    local names, seen = {}, {}
    if FinanceStats ~= nil and type(FinanceStats.statNames) == "table" then
        for _, name in ipairs(FinanceStats.statNames) do
            if type(name) == "string" and not seen[name] then
                seen[name] = true
                table.insert(names, name)
            end
        end
    end
    local extra = {}
    for name, _ in pairs(values or {}) do
        if type(name) == "string" and not seen[name] then
            seen[name] = true
            table.insert(extra, name)
        end
    end
    table.sort(extra)
    for _, name in ipairs(extra) do
        table.insert(names, name)
    end
    return names
end

-- the statistic names in the game's order (others after them, sorted): for lists of categories
FOEconomy.orderStats = statNames

-- "Today" / "Yesterday" / "3 days ago" (short: "Today" / "-1" / "-3")
function FOEconomy.dayLabel(index, short)
    if index == 0 then
        return T("eco_today")
    elseif short then
        return T("eco_dayShort", index)
    elseif index == 1 then
        return T("eco_yesterday")
    end
    return T("eco_daysAgo", index)
end

function FOEconomy.getDays()
    return FOData.cached("eco.days", FOEconomy.TTL, function()
        local days = {}
        local farm = FarmOps.getFarm()
        local stats = farm ~= nil and farm.stats or nil
        if stats == nil then
            return days
        end
        -- the game's statistic names (mods add theirs to the same list); without the list: every number in the table
        local known = FinanceStats ~= nil and type(FinanceStats.statNames) == "table" and #FinanceStats.statNames > 0
        local function add(index, finances)
            if type(finances) ~= "table" then
                return
            end
            local day = {index = index, values = {}, income = 0, expenses = 0}
            local function take(name, value)
                if type(name) == "string" and type(value) == "number" then
                    day.values[name] = value
                    if value > 0 then
                        day.income = day.income + value
                    else
                        day.expenses = day.expenses + value
                    end
                end
            end
            if known then
                for _, name in ipairs(FinanceStats.statNames) do
                    take(name, finances[name])
                end
            else
                for name, value in pairs(finances) do
                    take(name, value)
                end
            end
            day.net = day.income + day.expenses
            table.insert(days, day)
        end
        add(0, stats.finances)
        if type(stats.financesHistory) == "table" then
            for i = 1, math.min(#stats.financesHistory, FOEconomy.MAX_PAST_DAYS) do
                add(i, stats.financesHistory[i])
            end
        end
        return days
    end)
end

-- sign +1: the income part of every statistic, -1: the expense part (a statistic can have both on different days)
function FOEconomy.getCategories(sign)
    return FOData.cached("eco.categories" .. tostring(sign), FOEconomy.TTL, function()
        local days = FOEconomy.getDays()
        local all = {}
        for _, day in ipairs(days) do
            for name, _ in pairs(day.values) do
                all[name] = true
            end
        end
        local list = {}
        for _, name in ipairs(statNames(all)) do
            local entry = {name = name, title = FOEconomy.categoryTitle(name), icon = FOEconomy.STAT_ICONS[name] or "coins",
                           values = {}, total = 0}
            local any = false
            for _, day in ipairs(days) do
                local value = day.values[name] or 0
                local part = (sign > 0 and value > 0.5 or sign < 0 and value < -0.5) and value or 0
                entry.values[day.index] = part
                entry.total = entry.total + part
                if part ~= 0 then
                    any = true
                end
            end
            if any then
                table.insert(list, entry)
            end
        end
        return list
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Loan
---------------------------------------------------------------------------------------------------------------------

-- the optional Enhanced Loan System mod (it replaces the game's loan with its own loans); list, mod found
local function elsLoans(farmId)
    local manager
    local env = FS25_EnhancedLoanSystem
    if type(env) == "table" then
        manager = rawget(env, "g_els_loanManager")
    end
    if type(manager) ~= "table" or type(manager.loans) ~= "table" then
        return {}, false
    end
    local list = {}
    for i, loan in pairs(manager.loans[farmId] or {}) do
        if type(loan) == "table" then
            table.insert(list, {key = "els" .. tostring(i), amount = tonumber(loan.amount) or 0,
                rest = tonumber(loan.restAmount) or 0, interest = tonumber(loan.interest), months = tonumber(loan.restDuration),
                years = tonumber(loan.duration), paidOff = loan.paidOff == true})
        end
    end
    return list, true
end

function FOEconomy.getLoan()
    return FOData.cached("eco.loan", FOEconomy.TTL, function()
        local farm = FarmOps.getFarm()
        local info = {loan = 0, interest = {}, els = {}, elsTotal = 0}
        if farm == nil then
            info.total = 0
            return info
        end
        info.loan = tonumber(farm.loan) or 0
        info.els, info.elsActive = elsLoans(farm.farmId or FarmOps.getFarmId())
        -- with Enhanced Loan System the game's credit line is switched off: no "available" figure then
        info.max = not info.elsActive and tonumber(farm.loanMax) or nil
        if info.max ~= nil then
            info.available = math.max(0, info.max - info.loan)
        end
        for _, day in ipairs(FOEconomy.getDays()) do
            info.interest[day.index] = day.values.loanInterest or 0
        end
        for _, loan in ipairs(info.els) do
            if not loan.paidOff then
                info.elsTotal = info.elsTotal + loan.rest
            end
        end
        info.total = info.loan + info.elsTotal
        return info
    end)
end

-- opens the game's own Finances page (take or repay the loan there); false when the game has no such page
function FOEconomy.canOpenGameFinances()
    return g_gui ~= nil and g_gui.showGui ~= nil and g_messageCenter ~= nil and g_messageCenter.publish ~= nil
        and MessageType ~= nil and MessageType.GUI_INGAME_OPEN_FINANCES_SCREEN ~= nil
end

function FOEconomy.openGameFinances(ctx)
    if not FOEconomy.canOpenGameFinances() then
        if ctx ~= nil then
            ctx.toast(T("eco_noFinancePage"), "bad")
        end
        return false
    end
    if ctx ~= nil and ctx.screen ~= nil and ctx.screen.close ~= nil then
        ctx.screen:close()
    end
    g_gui:showGui("InGameMenu")
    g_messageCenter:publish(MessageType.GUI_INGAME_OPEN_FINANCES_SCREEN)
    return false
end

---------------------------------------------------------------------------------------------------------------------
-- Assets
---------------------------------------------------------------------------------------------------------------------

local function vehicleIsOwned(vehicle)
    if vehicle.getPropertyState == nil or VehiclePropertyState == nil or VehiclePropertyState.OWNED == nil then
        return true
    end
    local state = vehicle:getPropertyState()
    return state == nil or state == VehiclePropertyState.OWNED
end

local function vehicleName(vehicle)
    if vehicle.getFullName ~= nil then
        local name = vehicle:getFullName()
        if name ~= nil and name ~= "" then
            return name
        end
    end
    if vehicle.getName ~= nil then
        local name = vehicle:getName()
        if name ~= nil and name ~= "" then
            return name
        end
    end
    return "?"
end

-- Vehicle:getSellPrice looks up the machine's store item and fails without one (VS Vehicle.lua:2523)
local function hasStoreItem(configFileName)
    if g_storeManager == nil or g_storeManager.getItemByXMLFilename == nil then
        return true
    end
    return configFileName ~= nil and g_storeManager:getItemByXMLFilename(configFileName) ~= nil
end

local function placeableValue(placeable)
    if placeable.getMonetaryValue ~= nil then
        return tonumber(placeable:getMonetaryValue()) or 0
    elseif placeable.getSellPrice ~= nil then
        return tonumber(placeable:getSellPrice()) or 0
    end
    return nil
end

function FOEconomy.getAssets()
    return FOData.cached("eco.assets", FOEconomy.ASSET_TTL, function()
        local result = {items = {}, machines = 0, land = 0, buildings = 0, stock = 0, total = 0,
                        counts = {machines = 0, land = 0, buildings = 0, stock = 0}}
        local farmId = FarmOps.getFarmId()
        if farmId == nil or farmId <= 0 then
            return result
        end
        local function add(item)
            if item.value == nil or item.value <= 0 then
                return
            end
            table.insert(result.items, item)
            result[item.group] = result[item.group] + item.value
            result.counts[item.group] = result.counts[item.group] + 1
            result.total = result.total + item.value
        end
        -- machines at their sell price (owned ones; leased and contract machines are not the farm's)
        for _, vehicle in ipairs(FOData.getVehicles()) do
            if type(vehicle) == "table" and vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() == farmId
                and vehicle.spec_pallet == nil and vehicle.getSellPrice ~= nil and vehicleIsOwned(vehicle)
                and hasStoreItem(vehicle.configFileName) then
                local id = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
                add({key = "v" .. tostring(id or vehicle), group = "machines", name = vehicleName(vehicle),
                     value = tonumber(vehicle:getSellPrice()) or 0, price = vehicle.getPrice ~= nil and vehicle:getPrice() or nil,
                     age = vehicle.age, image = FarmOps.getStoreImage(vehicle.configFileName), icon = "tractor"})
            end
        end
        -- farmland at its price
        if g_farmlandManager ~= nil and g_farmlandManager.getFarmlands ~= nil and g_farmlandManager.getFarmlandOwner ~= nil then
            for _, farmland in pairs(g_farmlandManager:getFarmlands() or {}) do
                local id = type(farmland) == "table" and farmland.id or nil
                if id ~= nil and g_farmlandManager:getFarmlandOwner(id) == farmId then
                    add({key = "l" .. tostring(id), group = "land", name = T("eco_farmland", tostring(farmland.name or id)),
                         value = tonumber(farmland.price) or 0, area = tonumber(farmland.areaInHa), icon = "field"})
                end
            end
        end
        -- buildings at what they are worth when sold
        for _, placeable in ipairs(FOData.getPlaceables()) do
            if type(placeable) == "table" and placeable.getOwnerFarmId ~= nil and placeable:getOwnerFarmId() == farmId then
                local value = placeableValue(placeable)
                if value ~= nil then
                    add({key = "b" .. FOData.getPlaceableKey(placeable), group = "buildings", name = FOData.getPlaceableName(placeable),
                         value = value, price = placeable.getPrice ~= nil and placeable:getPrice() or nil,
                         upkeep = placeable.storeItem ~= nil and placeable.getDailyUpkeep ~= nil and placeable:getDailyUpkeep() or nil,
                         image = FarmOps.getStoreImage(placeable.configFileName), icon = "home"})
                end
            end
        end
        -- stock at the best price (goods nobody buys are not counted)
        if FOMarket ~= nil and FOMarket.getStock ~= nil then
            for fillTypeIndex, amount in pairs(FOMarket.getStock()) do
                local liters = tonumber(amount) or 0
                local price = FOMarket.getBestPrice(fillTypeIndex)
                if liters > 0 and price ~= nil then
                    add({key = "s" .. tostring(fillTypeIndex), group = "stock", name = FarmOps.getFillTypeTitle(fillTypeIndex),
                         value = liters * price, liters = liters, pricePerLiter = price, fillTypeIndex = fillTypeIndex,
                         image = FarmOps.getFillTypeIcon(fillTypeIndex), icon = "silo"})
                end
            end
        end
        FarmOps.sortBy(result.items, function(item) return item.value end, true)
        return result
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Summary (Home, HUD, other modules)
---------------------------------------------------------------------------------------------------------------------

-- the balance FOHistory recorded at the start of today, or nil
function FOEconomy.getStartOfDayBalance()
    local list = FOHistory ~= nil and FOHistory.money or nil
    local entry = list ~= nil and list[#list] or nil
    if entry ~= nil and entry.day == FarmOps.now().monotonicDay then
        return entry.balance
    end
    return nil
end

function FOEconomy.getSummary()
    return FOData.cached("eco.summary", FOEconomy.TTL, function()
        local days = FOEconomy.getDays()
        local today = days[1] or {income = 0, expenses = 0, values = {}}
        local yesterday = days[2]
        local loan = FOEconomy.getLoan()
        local assets = FOEconomy.getAssets()
        local balance = FarmOps.getBalance()
        local start = FOEconomy.getStartOfDayBalance()
        local month = FOMoneyLog ~= nil and FOMoneyLog.getTotals ~= nil and FOMoneyLog.getTotals(nil, "month") or nil
        return {
            balance = balance,
            monthIncome = month ~= nil and month.income or nil,
            monthExpenses = month ~= nil and month.expenses or nil,
            monthNet = month ~= nil and month.net or nil,
            loan = loan.total,
            loanMax = loan.max,
            loanAvailable = loan.available,
            incomeToday = today.income,
            expensesToday = today.expenses,
            profitToday = today.income + today.expenses,
            interestToday = today.values.loanInterest or 0,
            incomeYesterday = yesterday ~= nil and yesterday.income or nil,
            expensesYesterday = yesterday ~= nil and yesterday.expenses or nil,
            changeToday = start ~= nil and balance - start or nil,
            assets = assets.total,
            machines = assets.machines,
            land = assets.land,
            buildings = assets.buildings,
            stock = assets.stock,
            netWorth = balance + assets.total - loan.total,
        }
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Budget: a limit per category and in-game month, set by the farm's players (FOShared kind "budget")
---------------------------------------------------------------------------------------------------------------------

FOEconomy.BUDGET_NEAR = 0.8
FOEconomy.BUDGET_MAX = 1e12
-- categories of expenses (statistic names of the game); "other" takes every expense no category names
FOEconomy.BUDGET = {
    {id = "fuel", icon = "fuel", stats = {"purchaseFuel"}},
    {id = "seeds", icon = "wheat", stats = {"purchaseSeeds", "purchaseSaplings"}},
    {id = "fertilizer", icon = "drop", stats = {"purchaseFertilizer"}},
    {id = "wages", icon = "people", stats = {"wagePayment"}},
    {id = "running", icon = "wrench", stats = {"vehicleRunningCost"}},
    {id = "leasing", icon = "tractor", stats = {"vehicleLeasingCost"}},
    {id = "animals", icon = "animal", stats = {"newAnimalsCost", "purchaseWater", "purchaseBales"}},
    {id = "production", icon = "factory", stats = {"productionCosts"}},
    {id = "maintenance", icon = "home", stats = {"propertyMaintenance"}},
    {id = "machines", icon = "tractor", stats = {"newVehiclesCost", "newHandtoolsCost"}},
    {id = "construction", icon = "home", stats = {"constructionCost"}},
    {id = "land", icon = "field", stats = {"fieldPurchase"}},
    {id = "interest", icon = "lock", stats = {"loanInterest"}},
    {id = "other", icon = "dot", stats = {}},
}
-- repaying the loan itself is not an expense
FOEconomy.BUDGET_SKIP = {loan = true}
FOEconomy.BUDGET_BY_ID = {}
FOEconomy.BUDGET_OF = {}
for _, category in ipairs(FOEconomy.BUDGET) do
    FOEconomy.BUDGET_BY_ID[category.id] = category
    for _, stat in ipairs(category.stats) do
        FOEconomy.BUDGET_OF[stat] = category.id
    end
end

function FOEconomy.budgetCategoryOf(stat)
    if FOEconomy.BUDGET_SKIP[stat] then
        return nil
    end
    return FOEconomy.BUDGET_OF[stat] or "other"
end

FOShared.registerKind("budget", {max = 40, validate = function(record, data, senderFarmId, isAdmin)
    local limit = data ~= nil and data.limit or nil
    return record ~= nil and FOEconomy.BUDGET_BY_ID[tostring(record.gid)] ~= nil and type(limit) == "number"
        and limit > 0 and limit < FOEconomy.BUDGET_MAX
end})

-- the setting that switches the budget pop-ups off (Settings > Modules)
if FOSettings ~= nil and FOSettings.register ~= nil then
    FOSettings.register({key = "notifyEconomy", kind = "bool", default = true, group = "economy"})
end

-- "12,500", "12.500", "12500 €", "12.5k", "1,2m" -> number (nil when it is no amount)
function FOEconomy.parseMoney(text)
    local s = FarmOps.lower(text or "")
    s = string.gsub(s, "%s", "")
    local factor = 1
    if string.find(s, "k$") ~= nil then
        factor, s = 1000, string.sub(s, 1, -2)
    elseif string.find(s, "m$") ~= nil then
        factor, s = 1000000, string.sub(s, 1, -2)
    end
    s = string.gsub(s, "[^%d%.,%-]", "")
    if s == "" then
        return nil
    end
    if factor > 1 then
        s = string.gsub(s, ",", ".")
    else
        -- thousands separators: a "." or "," followed by exactly three digits and then the end or another separator
        local out = {}
        for i = 1, #s do
            local c = string.sub(s, i, i)
            local after = string.sub(s, i + 4, i + 4)
            local thousands = (c == "." or c == ",") and string.find(string.sub(s, i + 1, i + 3), "^%d%d%d$") ~= nil
                and (after == "" or after == "." or after == ",")
            if not thousands then
                table.insert(out, c)
            end
        end
        s = string.gsub(table.concat(out), ",", ".")
    end
    local value = tonumber(s)
    if value == nil then
        return nil
    end
    return value * factor
end

function FOEconomy.setBudgetLimit(id, limit)
    if FOEconomy.BUDGET_BY_ID[id] == nil or type(limit) ~= "number" or limit <= 0 or limit >= FOEconomy.BUDGET_MAX then
        return false
    end
    return FOShared.put("budget", id, {limit = math.floor(limit + 0.5)})
end

function FOEconomy.clearBudgetLimit(id)
    if FOShared.get("budget", id) == nil then
        return false
    end
    return FOShared.remove("budget", id)
end

function FOEconomy.getBudgetLimit(id)
    local entry = FOShared.get("budget", id)
    local limit = entry ~= nil and tonumber(entry.limit) or nil
    if limit ~= nil and limit > 0 then
        return limit
    end
    return nil
end

-- the expenses (positive) of every budget category in a month record of FOMoneyLog
local function spentByCategory(record)
    local spent = {}
    for _, category in ipairs(FOEconomy.BUDGET) do
        spent[category.id] = 0
    end
    if record == nil then
        return spent
    end
    for stat, s in pairs(record.stats or {}) do
        local id = FOEconomy.budgetCategoryOf(stat)
        if id ~= nil then
            spent[id] = spent[id] - (s.expenses or 0)
        end
    end
    return spent
end
FOEconomy.spentByCategory = spentByCategory

-- the share of the current in-game month that has passed (0..1)
function FOEconomy.monthElapsed(now)
    now = now or FarmOps.now()
    local days = math.max(now.daysPerPeriod or 1, 1)
    return FarmOps.clamp(((now.day or 1) - 1 + ((now.hour or 0) + (now.minute or 0) / 60) / 24) / days, 0, 1)
end

function FOEconomy.getBudget()
    return FOData.cached("eco.budget", FOEconomy.TTL, function()
        local now = FarmOps.now()
        local result = {categories = {}, elapsed = FOEconomy.monthElapsed(now), limitTotal = 0, spentBudgeted = 0, spentTotal = 0,
                        over = 0, near = 0, limits = 0, monthKey = FOMoneyLog.monthKey(now.year, now.period),
                        hasLog = FOMoneyLog.hasData()}
        local month = FOMoneyLog.getTotals(nil, "month")
        local last = FOMoneyLog.getTotals(nil, "lastMonth")
        local avg = FOMoneyLog.averageMonthly(nil, 3)
        local spent, lastSpent, avgSpent = spentByCategory(month), spentByCategory(last), spentByCategory(avg)
        result.lastMonths = avg ~= nil and avg.months or 0
        for _, category in ipairs(FOEconomy.BUDGET) do
            local entry = {id = category.id, icon = category.icon, title = T("eco_budget_" .. category.id), stats = category.stats,
                           spent = math.max(spent[category.id] or 0, 0), lastMonth = math.max(lastSpent[category.id] or 0, 0),
                           average = avg ~= nil and math.max(avgSpent[category.id] or 0, 0) or nil,
                           limit = FOEconomy.getBudgetLimit(category.id)}
            if result.elapsed >= 0.05 then
                entry.projected = entry.spent / result.elapsed
            end
            entry.status = "none"
            if entry.limit ~= nil then
                entry.share = entry.spent / entry.limit
                entry.left = entry.limit - entry.spent
                if entry.share >= 1 then
                    entry.status = "over"
                    result.over = result.over + 1
                elseif entry.share >= FOEconomy.BUDGET_NEAR then
                    entry.status = "near"
                    result.near = result.near + 1
                else
                    entry.status = "ok"
                end
                result.limits = result.limits + 1
                result.limitTotal = result.limitTotal + entry.limit
                result.spentBudgeted = result.spentBudgeted + entry.spent
            end
            result.spentTotal = result.spentTotal + entry.spent
            table.insert(result.categories, entry)
        end
        return result
    end)
end

FOData.registerAlertSource("economy", function()
    local alerts = {}
    if not FarmOps.hasFarm() or FOMoneyLog == nil then
        return alerts
    end
    local budget = FOEconomy.getBudget()
    for _, entry in ipairs(budget.categories) do
        if entry.status == "over" or entry.status == "near" then
            local over = entry.status == "over"
            table.insert(alerts, {
                key = string.format("eco_budget_%s_%d_%s", entry.id, budget.monthKey, entry.status),
                severity = over and FOData.SEVERITY_CRITICAL or FOData.SEVERITY_WARN,
                module = "economy", tab = "budget", rowKey = entry.id, icon = "coins",
                title = over and T("eco_alertBudgetOver", entry.title) or T("eco_alertBudgetNear", entry.title),
                text = T("eco_alertBudgetText", FarmOps.formatMoney(entry.spent), FarmOps.formatMoney(entry.limit),
                    FarmOps.formatPercent(entry.share)),
            })
        end
    end
    return alerts
end)

---------------------------------------------------------------------------------------------------------------------
-- Profitability: income and costs per area of the farm (money log)
---------------------------------------------------------------------------------------------------------------------

-- scope "month" | "year" | "all"
function FOEconomy.getProfitability(scope)
    return FOData.cached("eco.profit." .. tostring(scope), FOEconomy.TTL, function()
        local now = FarmOps.now()
        local totals = FOMoneyLog.getTotals(nil, scope)
        local result = {scope = scope, areas = {}, income = 0, expenses = 0, net = 0, operatingNet = 0, months = totals.months,
                        partial = totals.partial, crops = {}}
        for _, area in ipairs(FOMoneyLog.AREAS) do
            local a = totals.areas[area] or {income = 0, expenses = 0}
            local entry = {id = area, title = FOMoneyLog.areaTitle(area), income = a.income, expenses = a.expenses,
                           net = a.income + a.expenses, stats = {}}
            for stat, s in pairs(totals.stats) do
                if FOMoneyLog.areaOf(stat) == area and (math.abs(s.income) >= 0.5 or math.abs(s.expenses) >= 0.5) then
                    table.insert(entry.stats, {stat = stat, title = FOEconomy.categoryTitle(stat), income = s.income, expenses = s.expenses})
                end
            end
            FarmOps.sortBy(entry.stats, function(s) return s.income - s.expenses end, true)
            table.insert(result.areas, entry)
            result.income = result.income + a.income
            result.expenses = result.expenses + a.expenses
            if area ~= "investments" then
                result.operatingNet = result.operatingNet + entry.net
            end
        end
        result.net = result.income + result.expenses
        -- sales per good (the raw entries know the fill type of a sale)
        local current = FOMoneyLog.monthKey(now.year, now.period)
        local byName = {}
        for _, e in ipairs(FOMoneyLog.getEntries()) do
            if e.f ~= nil and type(e.a) == "number" and e.a > 0 and e.y ~= nil and e.p ~= nil then
                local key = FOMoneyLog.monthKey(e.y, e.p)
                if scope == "all" or (scope == "year" and e.y == now.year) or (scope == "month" and key == current) then
                    local crop = byName[e.f]
                    if crop == nil then
                        crop = {name = e.f, amount = 0, count = 0, area = FOMoneyLog.areaOf(e.s)}
                        byName[e.f] = crop
                        table.insert(result.crops, crop)
                    end
                    crop.amount = crop.amount + e.a
                    crop.count = crop.count + (e.n or 1)
                end
            end
        end
        for _, crop in ipairs(result.crops) do
            local fillType = g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeByName ~= nil
                and g_fillTypeManager:getFillTypeByName(crop.name) or nil
            crop.title = fillType ~= nil and fillType.title or crop.name
            crop.fillTypeIndex = fillType ~= nil and fillType.index or nil
        end
        FarmOps.sortBy(result.crops, function(c) return c.amount end, true)
        return result
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Cash-flow forecast (an estimate): the balance over the next 12 in-game months
--   + harvests: own fields with a sellable crop: the next harvest month of what grows now, or of the planned crop
--     of an empty field (sown in its next sowing month); liters = FOCrops.expectedLiters (base yield x the field's
--     factor), price = today's best price x the game's seasonal factor of the harvest month / of this month
--   + animals and productions: the money log's average income per month of the last finished months
--   - machine upkeep and leasing (FOFleet), building upkeep, production running costs (FOProduction), loan interest
--     (the game's recent days + Enhanced Loan System rates) and the other running costs of the money log (fuel,
--     wages, seeds, fertilizer, ...). Contracts, purchases and sales of machines, land or buildings are not counted.
---------------------------------------------------------------------------------------------------------------------

FOEconomy.FORECAST_TTL = 5000
FOEconomy.FORECAST_MONTHS = 12
FOEconomy.FORECAST_LOG_MONTHS = 3
-- money log statistics the forecast estimates in another way (or leaves out)
FOEconomy.FORECAST_MODELLED = {vehicleRunningCost = true, vehicleLeasingCost = true, loanInterest = true, productionCosts = true,
                               propertyMaintenance = true, newAnimalsCost = true, loan = true}

local function sellableCrop(crop)
    if crop == nil or crop.regrows or crop.isGrass or crop.isCatchCrop or crop.fillTypeIndex == nil then
        return false
    end
    return FOMarket ~= nil and FOMarket.getBestPrice ~= nil and FOMarket.getBestPrice(crop.fillTypeIndex) ~= nil
end

-- months from now until the first harvest month after the next sowing month (nil when not within the window)
local function harvestAfterSowing(crop, period)
    if FOCrops == nil or FOCrops.monthsUntil == nil or FOCrops.getHarvest == nil or crop.sow == nil then
        return nil
    end
    local sow = FOCrops.monthsUntil(crop.sow, period)
    local harvest = FOCrops.getHarvest(crop)
    if sow == nil or harvest == nil then
        return nil
    end
    for i = sow + 1, FOEconomy.FORECAST_MONTHS - 1 do
        if harvest[(period - 1 + i) % 12 + 1] then
            return i
        end
    end
    return nil
end

local function forecastHarvests(now, months)
    local list = {}
    if FOFields == nil or FOFields.getOwn == nil or FOCrops == nil then
        return list
    end
    for _, info in ipairs(FOFields.getOwn()) do
        local crop, offset, planned = info.crop, nil, false
        local kind = info.growthKind
        if crop ~= nil and (kind == "growing" or kind == "ready" or kind == "prepare") then
            if kind == "ready" or kind == "prepare" then
                offset = 0
            elseif FOCrops.monthsUntil ~= nil and FOCrops.getHarvest ~= nil then
                offset = FOCrops.monthsUntil(FOCrops.getHarvest(crop), now.period)
            end
            if not sellableCrop(crop) then
                offset = nil
            end
        elseif FOShared.getPlannedCrop ~= nil and FOCrops.byName ~= nil and info.id ~= nil then
            local first = crop ~= nil and now.year + 1 or now.year
            local second = first == now.year and now.year + 1 or now.year
            local name = FOShared.getPlannedCrop(info.id, first) or FOShared.getPlannedCrop(info.id, second)
            local plannedCrop = name ~= nil and FOCrops.byName(name) or nil
            if sellableCrop(plannedCrop) then
                crop, planned = plannedCrop, true
                offset = harvestAfterSowing(plannedCrop, now.period)
            end
        end
        if offset ~= nil and offset >= 0 and offset < FOEconomy.FORECAST_MONTHS and FOCrops.expectedLiters ~= nil then
            local liters = FOCrops.expectedLiters(crop, info.areaHa or 0, info.yieldFactor or 1)
            local price = FOCrops.bestPrice ~= nil and FOCrops.bestPrice(crop) or 0
            local month = months[offset + 1]
            local season = FOMarket ~= nil and FOMarket.getSeason ~= nil and FOMarket.getSeason(crop.fillTypeIndex) or nil
            if season ~= nil and season[now.period] ~= nil and season[now.period] > 0 and season[month.period] ~= nil then
                price = price * season[month.period] / season[now.period]
            end
            local value = liters * price
            if value > 0 then
                month.harvest = month.harvest + value
                local name = FOFields.displayName ~= nil and FOFields.displayName(info) or tostring(info.id)
                table.insert(list, {fieldId = info.id, field = name, crop = crop, title = crop.title or crop.name or "?",
                    offset = offset, period = month.period, liters = liters, price = price, value = value, planned = planned})
            end
        end
    end
    FarmOps.sortBy(list, function(h) return h.offset * 1e9 - h.value end)
    return list
end

-- the recurring money per in-game month (costs negative)
local function forecastMonthly(now)
    local days = math.max(now.daysPerPeriod or 1, 1)
    local m = {machines = 0, buildings = 0, production = 0, interest = 0, other = 0, animals = 0, productions = 0, logMonths = 0}
    if FOFleet ~= nil and FOFleet.getAll ~= nil then
        for _, e in ipairs(FOFleet.getAll() or {}) do
            local daily = tonumber(e.dailyCost) or ((tonumber(e.upkeep) or 0) + (tonumber(e.leasePerDay) or 0))
            m.machines = m.machines - daily * days
        end
    end
    for _, item in ipairs(FOEconomy.getAssets().items) do
        if item.group == "buildings" and type(item.upkeep) == "number" then
            m.buildings = m.buildings - item.upkeep * days
        end
    end
    if FOProduction ~= nil and FOProduction.getPlants ~= nil then
        local hours = FOProduction.hoursPerMonth ~= nil and FOProduction.hoursPerMonth() or 24 * days
        for _, plant in ipairs(FOProduction.getPlants() or {}) do
            m.production = m.production - (tonumber(plant.costPerHour) or 0) * hours
        end
    end
    -- loan interest: the game's recent days (per day) and the Enhanced Loan System's rates
    local loan = FOEconomy.getLoan()
    local sum, n = 0, 0
    for _, value in pairs(loan.interest) do
        if value < -0.5 then
            sum, n = sum + value, n + 1
        end
    end
    if n > 0 then
        m.interest = sum / n * days
    end
    for _, entry in ipairs(loan.els) do
        if not entry.paidOff and entry.interest ~= nil then
            m.interest = m.interest - entry.rest * entry.interest / 100 / 12
        end
    end
    -- the money log: income of animals and productions, the running costs nothing above covers
    local avg = FOMoneyLog ~= nil and FOMoneyLog.averageMonthly ~= nil and FOMoneyLog.averageMonthly(nil, FOEconomy.FORECAST_LOG_MONTHS) or nil
    if avg ~= nil then
        m.logMonths = avg.months
        m.animals = math.max(avg.areas.animals ~= nil and avg.areas.animals.income or 0, 0)
        m.productions = math.max(avg.areas.productions ~= nil and avg.areas.productions.income or 0, 0)
        for stat, s in pairs(avg.stats) do
            if FOMoneyLog.areaOf(stat) ~= "investments" and not FOEconomy.FORECAST_MODELLED[stat] then
                m.other = m.other + (s.expenses or 0)
            end
        end
    end
    m.costs = m.machines + m.buildings + m.production + m.interest + m.other
    m.income = m.animals + m.productions
    return m
end

function FOEconomy.getForecast()
    return FOData.cached("eco.forecast", FOEconomy.FORECAST_TTL, function()
        local now = FarmOps.now()
        local balance = FarmOps.getBalance()
        local months = {}
        for i = 0, FOEconomy.FORECAST_MONTHS - 1 do
            local index0 = now.period - 1 + i
            table.insert(months, {index = i, period = index0 % 12 + 1, year = now.year + math.floor(index0 / 12), harvest = 0,
                                  income = 0, costs = 0, net = 0, balance = 0})
        end
        local harvests = forecastHarvests(now, months)
        local monthly = forecastMonthly(now)
        -- only what is left of the current month
        local rest = 1 - FOEconomy.monthElapsed(now)
        local b = balance
        local lowest = {balance = balance, index = nil}
        local totals = {harvest = 0, income = 0, costs = 0}
        for i, month in ipairs(months) do
            local f = i == 1 and rest or 1
            month.income = monthly.income * f
            month.costs = monthly.costs * f
            month.net = month.harvest + month.income + month.costs
            b = b + month.net
            month.balance = b
            totals.harvest = totals.harvest + month.harvest
            totals.income = totals.income + month.income
            totals.costs = totals.costs + month.costs
            if b < lowest.balance then
                lowest = {balance = b, index = i}
            end
        end
        return {start = balance, months = months, harvests = harvests, monthly = monthly, totals = totals, finish = b,
                lowest = lowest, rest = rest, hasLog = monthly.logMonths > 0}
    end)
end
