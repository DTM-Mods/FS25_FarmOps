-- FASEconomy: the farm's money: balance, the game's finance statistics (today and the last days), the loan, and what
-- the farm owns (machines, land, buildings, stock) for the net worth.
--
-- Shared interface (docs/DEV_GUIDE.md), cached:
--   FASEconomy.getSummary() -> {balance, loan, loanMax, loanAvailable, incomeToday, expensesToday, profitToday,
--       interestToday, incomeYesterday, expensesYesterday, changeToday (nil until FASHistory has today's start),
--       assets, machines, land, buildings, stock, netWorth}
-- Readers for the Economy view:
--   getDays()            {{index (0 = today, 1 = yesterday, ...), values = {[stat] = money}, income, expenses, net}, ...}
--   getCategories(sign)  +1: income parts, -1: expense parts: {{name, title, icon, values = {[dayIndex] = money}, total}, ...}
--   getLoan()            {loan (the game's), max, available, interest = {[dayIndex] = money}, els = {...}, elsActive,
--                         elsTotal, total}
--   getAssets()          {items = {{key, group, name, value, ...}}, machines, land, buildings, stock, total}
--   dayLabel(i, short), categoryTitle(stat), openGameFinances(ctx)
--
-- Game API used (VS = game source scratchpad/gs/dataS/scripts, file:line; SG = seen in a real savegame file;
-- MOD = used the same way by other mods; UNV = unverified, read with nil checks only):
--   farm:getBalance() / farm.money                                      FarmAssist.getBalance (VS per API notes)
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
--   FASMarket.getStock / getBestPrice (stock value), FASHistory.money (balance per day)
--   placeables: getMonetaryValue() (else getSellPrice()), getPrice(), getDailyUpkeep() (needs .storeItem), configFileName
--                                                                       VS Placeable.lua:1311, 1503-1505, 1516-1525
-- There is no game event to take or repay the loan in steps in the game source here, so the loan is shown only;
-- the Loan tab opens the game's own Finances page for that.

FASEconomy = {}
FASEconomy.TTL = 3000
FASEconomy.ASSET_TTL = 10000
FASEconomy.MAX_PAST_DAYS = 4

local T = function(key, ...) return FarmAssist.text(key, ...) end

-- icons of the finance statistics (sheet cells)
FASEconomy.STAT_ICONS = {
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

function FASEconomy.categoryTitle(name)
    if FinanceStats ~= nil and type(FinanceStats.statNamesI18n) == "table" then
        local title = FinanceStats.statNamesI18n[name]
        if type(title) == "string" and title ~= "" then
            return title
        end
    end
    return FarmAssist.gameText("finance_" .. tostring(name), prettify(name))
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

-- "Today" / "Yesterday" / "3 days ago" (short: "Today" / "-1" / "-3")
function FASEconomy.dayLabel(index, short)
    if index == 0 then
        return T("eco_today")
    elseif short then
        return T("eco_dayShort", index)
    elseif index == 1 then
        return T("eco_yesterday")
    end
    return T("eco_daysAgo", index)
end

function FASEconomy.getDays()
    return FASData.cached("eco.days", FASEconomy.TTL, function()
        local days = {}
        local farm = FarmAssist.getFarm()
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
            for i = 1, math.min(#stats.financesHistory, FASEconomy.MAX_PAST_DAYS) do
                add(i, stats.financesHistory[i])
            end
        end
        return days
    end)
end

-- sign +1: the income part of every statistic, -1: the expense part (a statistic can have both on different days)
function FASEconomy.getCategories(sign)
    return FASData.cached("eco.categories" .. tostring(sign), FASEconomy.TTL, function()
        local days = FASEconomy.getDays()
        local all = {}
        for _, day in ipairs(days) do
            for name, _ in pairs(day.values) do
                all[name] = true
            end
        end
        local list = {}
        for _, name in ipairs(statNames(all)) do
            local entry = {name = name, title = FASEconomy.categoryTitle(name), icon = FASEconomy.STAT_ICONS[name] or "coins",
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

function FASEconomy.getLoan()
    return FASData.cached("eco.loan", FASEconomy.TTL, function()
        local farm = FarmAssist.getFarm()
        local info = {loan = 0, interest = {}, els = {}, elsTotal = 0}
        if farm == nil then
            info.total = 0
            return info
        end
        info.loan = tonumber(farm.loan) or 0
        info.els, info.elsActive = elsLoans(farm.farmId or FarmAssist.getFarmId())
        -- with Enhanced Loan System the game's credit line is switched off: no "available" figure then
        info.max = not info.elsActive and tonumber(farm.loanMax) or nil
        if info.max ~= nil then
            info.available = math.max(0, info.max - info.loan)
        end
        for _, day in ipairs(FASEconomy.getDays()) do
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
function FASEconomy.canOpenGameFinances()
    return g_gui ~= nil and g_gui.showGui ~= nil and g_messageCenter ~= nil and g_messageCenter.publish ~= nil
        and MessageType ~= nil and MessageType.GUI_INGAME_OPEN_FINANCES_SCREEN ~= nil
end

function FASEconomy.openGameFinances(ctx)
    if not FASEconomy.canOpenGameFinances() then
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

function FASEconomy.getAssets()
    return FASData.cached("eco.assets", FASEconomy.ASSET_TTL, function()
        local result = {items = {}, machines = 0, land = 0, buildings = 0, stock = 0, total = 0,
                        counts = {machines = 0, land = 0, buildings = 0, stock = 0}}
        local farmId = FarmAssist.getFarmId()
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
        for _, vehicle in ipairs(FASData.getVehicles()) do
            if type(vehicle) == "table" and vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() == farmId
                and vehicle.spec_pallet == nil and vehicle.getSellPrice ~= nil and vehicleIsOwned(vehicle)
                and hasStoreItem(vehicle.configFileName) then
                local id = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
                add({key = "v" .. tostring(id or vehicle), group = "machines", name = vehicleName(vehicle),
                     value = tonumber(vehicle:getSellPrice()) or 0, price = vehicle.getPrice ~= nil and vehicle:getPrice() or nil,
                     age = vehicle.age, image = FarmAssist.getStoreImage(vehicle.configFileName), icon = "tractor"})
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
        for _, placeable in ipairs(FASData.getPlaceables()) do
            if type(placeable) == "table" and placeable.getOwnerFarmId ~= nil and placeable:getOwnerFarmId() == farmId then
                local value = placeableValue(placeable)
                if value ~= nil then
                    add({key = "b" .. FASData.getPlaceableKey(placeable), group = "buildings", name = FASData.getPlaceableName(placeable),
                         value = value, price = placeable.getPrice ~= nil and placeable:getPrice() or nil,
                         upkeep = placeable.storeItem ~= nil and placeable.getDailyUpkeep ~= nil and placeable:getDailyUpkeep() or nil,
                         image = FarmAssist.getStoreImage(placeable.configFileName), icon = "home"})
                end
            end
        end
        -- stock at the best price (goods nobody buys are not counted)
        if FASMarket ~= nil and FASMarket.getStock ~= nil then
            for fillTypeIndex, amount in pairs(FASMarket.getStock()) do
                local liters = tonumber(amount) or 0
                local price = FASMarket.getBestPrice(fillTypeIndex)
                if liters > 0 and price ~= nil then
                    add({key = "s" .. tostring(fillTypeIndex), group = "stock", name = FarmAssist.getFillTypeTitle(fillTypeIndex),
                         value = liters * price, liters = liters, pricePerLiter = price, fillTypeIndex = fillTypeIndex,
                         image = FarmAssist.getFillTypeIcon(fillTypeIndex), icon = "silo"})
                end
            end
        end
        FarmAssist.sortBy(result.items, function(item) return item.value end, true)
        return result
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Summary (Home, HUD, other modules)
---------------------------------------------------------------------------------------------------------------------

-- the balance FASHistory recorded at the start of today, or nil
function FASEconomy.getStartOfDayBalance()
    local list = FASHistory ~= nil and FASHistory.money or nil
    local entry = list ~= nil and list[#list] or nil
    if entry ~= nil and entry.day == FarmAssist.now().monotonicDay then
        return entry.balance
    end
    return nil
end

function FASEconomy.getSummary()
    return FASData.cached("eco.summary", FASEconomy.TTL, function()
        local days = FASEconomy.getDays()
        local today = days[1] or {income = 0, expenses = 0, values = {}}
        local yesterday = days[2]
        local loan = FASEconomy.getLoan()
        local assets = FASEconomy.getAssets()
        local balance = FarmAssist.getBalance()
        local start = FASEconomy.getStartOfDayBalance()
        return {
            balance = balance,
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
