-- FOProduction: the farm's own production points (factories, greenhouses, mills, ...): their recipes, stock, what
-- they cost and earn. Read-only, except setRecipeEnabled / setOutputMode (the game's own functions and events).
-- The readers take an optional farmId (default: the player's farm); the server's daily snapshots pass each farm.
--   FOProduction.collect(farmId)      everything below in one cached pass (per farm)
--   FOProduction.getPlants(farmId)    {plant, ...}  plant = {key, name, pp, placeable, image, recipes, stock, status, ...}
--   FOProduction.getRecipes(farmId)   {recipe, ...} recipe = {key, plant, name, enabled, status, inputs, outputs, ...}
--   FOProduction.plantByKey(key), recipeByKey(key), stockByKey(key), plantKeyOf(placeable) (stock rows: "<key>/<ft>")
--   FOProduction.canChange(plant), setRecipeEnabled(recipe, on), setOutputMode(plant, ft, "keep"|"sell"|"deliver")
--   FOProduction.getDemand(farmId)   shared interface: {{fillTypeIndex, title, litersPerMonth}, ...} inputs of the
--                                      enabled recipes per in-game month
--   FOProduction.unitPrice(ft)        price per liter: FOMarket's best price, else the game's base price
-- Alert source "production": an enabled recipe waiting for inputs; an output storage that is full.
--
-- Game API used (VS = game source dataS/scripts file:line; MOD = used like this in other FS25 mods; UNV = unverified):
--   g_currentMission.productionChainManager:getProductionPointsForFarmId(farmId)   VS misc/ProductionChainManager.lua:237
--   placeable.spec_productionPoint.productionPoint (also covers clients)           VS PlaceableProductionPoint.lua:103-106
--   productionPoint.owningPlaceable                                                 VS PlaceableProductionPoint.lua:104
--   productionPoint:getName() / getOwnerFarmId()                                    VS ProductionPoint.lua:1405 / ProductionChainManager.lua:98
--   productionPoint.productions[]: id, index, name, status, inputs {type, amount}, outputs {type, amount, sellDirectly},
--     primaryProductFillType                    VS ProductionPoint.lua:52-66 (xml), 569-580, 625-629; PlaceableFactory.lua:174-233
--   production.cyclesPerMinute / cyclesPerHour / cyclesPerMonth, costsPerActiveMinute / Hour / Month
--                                                VS ProductionPoint.lua:55-60 (xml); runtime names MOD (Fed_Produktions_Pack:1829, Tweaks)
--   productionPoint.sharedThroughputCapacity (enabled recipes share the cycles)     VS ProductionPoint.lua:51, 55; field MOD (PalletDepot)
--   productionPoint.activeProductions                                               VS ProductionPoint.lua:625-627
--   productionPoint:getIsProductionEnabled(id)                                      MOD (Fed_Produktions_Pack:2001)
--   ProductionPoint.PROD_STATUS.MISSING_INPUTS                                      VS PlaceableGreenhouse.lua:348
--   ProductionPoint.PROD_STATUS.INACTIVE / RUNNING / NO_OUTPUT_SPACE                MOD (PalletDepot, Fed_Produktions_Pack:375)
--   productionPoint.storage: Storage:getFillLevels / getCapacity                    VS ProductionPoint.lua:562; Storage.lua:405, 411
--   productionPoint.inputFillTypeIds / outputFillTypeIds (sets)                     VS ProductionChainManager.lua:120; MOD (PSC, PalletDepot)
--   productionPoint:getOutputDistributionMode(ft)                                   MOD (PalletDepot:422, ProductionStorageControl override)
--   productionPoint.outputFillTypeIdsDirectSell / AutoDeliver (fallback)           VS ProductionPoint.lua:596-604
--   productionPoint.palletSpawner, outputFillTypeIdsToPallets                       MOD (PalletDepot, ProductionStorageControl)
--   ProductionPoint.OUTPUT_MODE.DIRECT_SELL / AUTO_DELIVER                          VS ProductionPoint.lua:539, 546; KEEP MOD; STORE = PSC mod
--   switching a recipe: ProductionPointProductionStateEvent.sendEvent(pp, id, on, false), then
--     pp:setProductionState(id, on, true)       VS ProductionPointProductionStateEvent.lua:47-67 (event; its run() calls
--                                                setProductionState(id, on, true)); same pair MOD PalletDepotOverview.lua:1054
--   changing an output: ProductionPointOutputModeEvent.sendEvent(pp, ft, mode, false), then
--     pp:setOutputDistributionMode(ft, mode, true)   VS ProductionPointOutputModeEvent.lua:47-67; MOD PalletDepotOverview.lua:1036
--   g_currentMission:getHasPlayerPermission("manageProductions") (multiplayer farm right)   MOD PalletDepotOverview.lua:1005
--   environment.timeAdjustment                                                      VS field (PlaceableHusbandryWater.lua:146), value
--                                                = 1 / days per month UNV; fallback environment.daysPerPeriod VS (BunkerSilo.lua:307)
--   g_currentMission.economyManager:getPricePerLiter(ft)                            VS Bale.lua:772
-- Rates: a recipe makes cyclesPerMonth cycles per in-game month (the game runs cyclesPerMinute x timeAdjustment per
-- in-game minute, Fed_Produktions_Pack:1829), so per in-game hour = per month / (24 x days per month). All money values
-- are estimates at today's prices.

FOProduction = {}
FOProduction.TTL = 2000
FOProduction.CACHE = "production.data"
FOProduction.FULL_SHARE = 0.99      -- an output storage this full counts as full
FOProduction.LOW_HOURS = 24         -- an input that lasts less than this many in-game hours is low

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOProduction.STATUS_ORDER = {missing = 1, full = 2, running = 3, inactive = 4}
FOProduction.STATUS_COLOR = {missing = "warn", full = "bad", running = "good", inactive = "faint"}
FOProduction.MODE_COLOR = {keep = "text", pallets = "info", sell = "good", deliver = "accent", store = "text", mixed = "dim"}

local function num(v)
    return type(v) == "number" and v or nil
end

-- in-game hours per in-game month (24 x days per month)
function FOProduction.hoursPerMonth()
    local env = g_currentMission ~= nil and g_currentMission.environment or nil
    if env ~= nil and type(env.timeAdjustment) == "number" and env.timeAdjustment > 0 then
        return 24 / env.timeAdjustment
    end
    local days = env ~= nil and num(env.daysPerPeriod) or nil
    return 24 * math.max(days or 1, 1)
end

-- price per liter of a fill type: the best selling price (FOMarket), else the game's price, else the base price
function FOProduction.unitPrice(fillTypeIndex)
    if fillTypeIndex == nil then
        return 0
    end
    if FOMarket ~= nil and FOMarket.getBestPrice ~= nil then
        local price = FOMarket.getBestPrice(fillTypeIndex)
        if type(price) == "number" and price > 0 then
            return price
        end
    end
    local economy = g_currentMission ~= nil and g_currentMission.economyManager or nil
    if economy ~= nil and economy.getPricePerLiter ~= nil then
        local price = economy:getPricePerLiter(fillTypeIndex)
        if type(price) == "number" and price > 0 then
            return price
        end
    end
    local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    if fillType ~= nil and type(fillType.pricePerLiter) == "number" then
        return fillType.pricePerLiter
    end
    return 0
end

---------------------------------------------------------------------------------------------------------------------
-- Reading one production point
---------------------------------------------------------------------------------------------------------------------

local function statusConst()
    return ProductionPoint ~= nil and ProductionPoint.PROD_STATUS or nil
end

local function isEnabled(pp, production, active)
    if pp.getIsProductionEnabled ~= nil and production.id ~= nil then
        return pp:getIsProductionEnabled(production.id) == true
    end
    if active[production] then
        return true
    end
    local S = statusConst()
    if S ~= nil and production.status ~= nil and S.INACTIVE ~= nil then
        return production.status ~= S.INACTIVE
    end
    return false
end

-- "running" | "missing" | "full" | "inactive"
local function statusOf(production, enabled, inputsMissing)
    if not enabled then
        return "inactive"
    end
    local S = statusConst()
    local st = production.status
    if S ~= nil and st ~= nil then
        if st == S.MISSING_INPUTS then
            return "missing"
        elseif st == S.NO_OUTPUT_SPACE then
            return "full"
        elseif st == S.RUNNING then
            return "running"
        end
    end
    return inputsMissing and "missing" or "running"
end

-- cycles per in-game month and running costs per in-game month
local function cyclesPerMonth(production)
    local perMinute = num(production.cyclesPerMinute)
    if perMinute ~= nil then
        return perMinute * 1440
    end
    local perHour = num(production.cyclesPerHour)
    if perHour ~= nil then
        return perHour * 24
    end
    return num(production.cyclesPerMonth) or 0
end

local function costsPerMonth(production)
    local perMinute = num(production.costsPerActiveMinute)
    if perMinute ~= nil then
        return perMinute * 1440
    end
    local perHour = num(production.costsPerActiveHour)
    if perHour ~= nil then
        return perHour * 24
    end
    return num(production.costsPerActiveMonth) or 0
end

-- "keep" | "pallets" | "sell" | "deliver" | "store" (Production Storage Control's own mode)
function FOProduction.outputMode(pp, fillTypeIndex)
    local M = ProductionPoint ~= nil and ProductionPoint.OUTPUT_MODE or nil
    local mode
    if pp.getOutputDistributionMode ~= nil then
        mode = pp:getOutputDistributionMode(fillTypeIndex)
    end
    local kind = "keep"
    if M ~= nil and mode ~= nil then
        if mode == M.DIRECT_SELL then
            kind = "sell"
        elseif mode == M.AUTO_DELIVER then
            kind = "deliver"
        elseif M.STORE ~= nil and mode == M.STORE then
            kind = "store"
        end
    elseif pp.outputFillTypeIdsDirectSell ~= nil and pp.outputFillTypeIdsDirectSell[fillTypeIndex] then
        kind = "sell"
    elseif pp.outputFillTypeIdsAutoDeliver ~= nil and pp.outputFillTypeIdsAutoDeliver[fillTypeIndex] then
        kind = "deliver"
    end
    if kind == "keep" and pp.palletSpawner ~= nil and pp.outputFillTypeIdsToPallets ~= nil
        and pp.outputFillTypeIdsToPallets[fillTypeIndex] ~= nil then
        kind = "pallets"
    end
    return kind
end

local function storageLevel(storage, fillTypeIndex)
    if storage == nil or fillTypeIndex == nil then
        return 0
    end
    if storage.getFillLevel ~= nil then
        return storage:getFillLevel(fillTypeIndex) or 0
    end
    return storage.fillLevels ~= nil and storage.fillLevels[fillTypeIndex] or 0
end

local function storageCapacity(storage, fillTypeIndex)
    if storage == nil then
        return 0
    end
    if storage.getCapacity ~= nil then
        return storage:getCapacity(fillTypeIndex) or 0
    end
    return (storage.capacities ~= nil and storage.capacities[fillTypeIndex]) or storage.capacity or 0
end

local function recipeName(production, index)
    if type(production.name) == "string" and production.name ~= "" then
        return production.name
    end
    local main = production.primaryProductFillType
    if main == nil and production.outputs ~= nil and production.outputs[1] ~= nil then
        main = production.outputs[1].type
    end
    if main ~= nil then
        return F.getFillTypeTitle(main)
    end
    return T("prod_recipeN", index)
end

-- the row key of a production point (Plants tab); its stock rows are "<key>/<fillTypeIndex>"
function FOProduction.plantKeyOf(placeable)
    return "pp" .. FOData.getPlaceableKey(placeable)
end

local function readPlant(pp)
    local placeable = pp.owningPlaceable
    local key = placeable ~= nil and FOProduction.plantKeyOf(placeable) or ("pp" .. tostring(pp))
    local name
    if pp.getName ~= nil then
        name = pp:getName()
    end
    if name == nil or name == "" then
        name = FOData.getPlaceableName(placeable)
    end
    local plant = {key = key, pp = pp, placeable = placeable, name = name, recipes = {}, stock = {},
                   image = placeable ~= nil and F.getStoreImage(placeable.configFileName) or nil}
    local storage = pp.storage
    local hpm = FOProduction.hoursPerMonth()
    local active = {}
    for _, production in ipairs(pp.activeProductions or {}) do
        active[production] = true
    end
    local productions = pp.productions or {}
    local enabledOf, nEnabled = {}, 0
    for i, production in ipairs(productions) do
        enabledOf[i] = isEnabled(pp, production, active)
        if enabledOf[i] then
            nEnabled = nEnabled + 1
        end
    end
    local share = (pp.sharedThroughputCapacity ~= false and nEnabled > 1) and 1 / nEnabled or 1
    plant.share = share
    plant.sharedThroughput = pp.sharedThroughputCapacity ~= false
    local usePerHour, makePerHour, isInput, isOutput, outputMode = {}, {}, {}, {}, {}
    for i, production in ipairs(productions) do
        local cpm = cyclesPerMonth(production)
        local cost = costsPerMonth(production)
        local enabled = enabledOf[i]
        local recipe = {key = key .. "/" .. tostring(production.id or i), plant = plant, production = production,
                        id = production.id, index = i, name = recipeName(production, i), enabled = enabled,
                        cyclesPerMonth = cpm, cyclesPerHour = cpm / hpm, costPerMonth = cost, costPerHour = cost / hpm,
                        share = enabled and share or 1, inputs = {}, outputs = {}, missing = {}}
        local inputValue, outputValue = 0, 0
        for _, input in ipairs(production.inputs or {}) do
            local ft = input.type
            if ft ~= nil then
                local amount = num(input.amount) or 0
                local stock = storageLevel(storage, ft)
                local entry = {fillTypeIndex = ft, title = F.getFillTypeTitle(ft), amount = amount, perHour = amount * cpm / hpm,
                               perMonth = amount * cpm, stock = stock, enough = stock >= 1 or amount <= 0}
                inputValue = inputValue + entry.perHour * FOProduction.unitPrice(ft)
                table.insert(recipe.inputs, entry)
                if not entry.enough then
                    table.insert(recipe.missing, entry)
                end
                isInput[ft] = true
                if enabled then
                    usePerHour[ft] = (usePerHour[ft] or 0) + entry.perHour * share
                end
            end
        end
        for _, output in ipairs(production.outputs or {}) do
            local ft = output.type
            if ft ~= nil then
                local amount = num(output.amount) or 0
                local mode = output.sellDirectly == true and "sell" or FOProduction.outputMode(pp, ft)
                local entry = {fillTypeIndex = ft, title = F.getFillTypeTitle(ft), amount = amount, perHour = amount * cpm / hpm,
                               perMonth = amount * cpm, stock = storageLevel(storage, ft), capacity = storageCapacity(storage, ft),
                               mode = mode, sellDirectly = output.sellDirectly == true}
                outputValue = outputValue + entry.perHour * FOProduction.unitPrice(ft)
                table.insert(recipe.outputs, entry)
                if not entry.sellDirectly then
                    isOutput[ft] = true
                    outputMode[ft] = FOProduction.outputMode(pp, ft)
                end
                if enabled then
                    makePerHour[ft] = (makePerHour[ft] or 0) + entry.perHour * share
                end
            end
        end
        recipe.status = statusOf(production, enabled, #recipe.missing > 0)
        if recipe.status == "missing" and #recipe.missing == 0 then
            -- the game says inputs are missing: show the input that runs out first
            local lowest
            for _, entry in ipairs(recipe.inputs) do
                if lowest == nil or entry.stock < lowest.stock then
                    lowest = entry
                end
            end
            if lowest ~= nil then
                table.insert(recipe.missing, lowest)
            end
        end
        recipe.inputValuePerHour = inputValue
        recipe.incomePerHour = outputValue
        -- at full speed (as if it ran alone), and what it makes right now: with the shared cycles while it runs, only
        -- the running costs while it waits (the game charges them whenever it is switched on, ProductionPoint.lua:58-60)
        recipe.profitPerHour = outputValue - inputValue - recipe.costPerHour
        if recipe.status == "running" then
            recipe.effProfitPerHour = (outputValue - inputValue) * share - recipe.costPerHour
        elseif enabled then
            recipe.effProfitPerHour = -recipe.costPerHour
        else
            recipe.effProfitPerHour = 0
        end
        recipe.profitPerMonth = recipe.profitPerHour * hpm
        local main = production.primaryProductFillType or (recipe.outputs[1] ~= nil and recipe.outputs[1].fillTypeIndex) or nil
        recipe.mainFillType = main
        table.insert(plant.recipes, recipe)
    end
    -- the plant's storage: inputs and outputs with their levels
    for ft in pairs(pp.inputFillTypeIds or {}) do
        if type(ft) == "number" then
            isInput[ft] = true
        end
    end
    for ft in pairs(pp.outputFillTypeIds or {}) do
        if type(ft) == "number" then
            isOutput[ft] = true
            outputMode[ft] = outputMode[ft] or FOProduction.outputMode(pp, ft)
        end
    end
    local levels = storage ~= nil and ((storage.getFillLevels ~= nil and storage:getFillLevels()) or storage.fillLevels) or {}
    local fillTypes = {}
    for ft in pairs(isInput) do
        fillTypes[ft] = true
    end
    for ft in pairs(isOutput) do
        fillTypes[ft] = true
    end
    for ft, level in pairs(levels) do
        if type(level) == "number" and level > 0.5 then
            fillTypes[ft] = true
        end
    end
    local used, capacity = 0, 0
    for ft in pairs(fillTypes) do
        local level = storageLevel(storage, ft)
        local cap = storageCapacity(storage, ft)
        local item = {key = key .. "/" .. tostring(ft), plant = plant, fillTypeIndex = ft, title = F.getFillTypeTitle(ft),
                      level = level, capacity = cap, isInput = isInput[ft] == true, isOutput = isOutput[ft] == true,
                      mode = outputMode[ft], usePerHour = usePerHour[ft] or 0, makePerHour = makePerHour[ft] or 0}
        if item.isInput and item.usePerHour > 0 then
            item.hoursLeft = level / item.usePerHour
        end
        local keeps = item.mode == "keep" or item.mode == "pallets" or item.mode == "store"
        if item.isOutput and keeps and cap > 0 then
            item.full = level >= cap * FOProduction.FULL_SHARE
            if item.makePerHour > 0 then
                item.hoursToFull = math.max(cap - level, 0) / item.makePerHour
            end
        end
        item.value = level * FOProduction.unitPrice(ft)
        used = used + level
        capacity = capacity + cap
        table.insert(plant.stock, item)
    end
    F.sortBy(plant.stock, function(s) return (s.isInput and "1" or "2") .. F.lower(s.title) end)
    -- shared storages report the same total capacity for every fill type
    if storage ~= nil and type(storage.capacities) == "table" and next(storage.capacities) == nil and type(storage.capacity) == "number" then
        capacity = storage.capacity
    end
    plant.used, plant.capacity = used, capacity
    -- summary
    local n = {enabled = 0, running = 0, missing = 0, full = 0}
    local missingTitles, missingSeen = {}, {}
    plant.costPerHour, plant.profitPerHour = 0, 0
    for _, recipe in ipairs(plant.recipes) do
        if recipe.enabled then
            n.enabled = n.enabled + 1
            plant.costPerHour = plant.costPerHour + recipe.costPerHour
            plant.profitPerHour = plant.profitPerHour + recipe.effProfitPerHour
        end
        if recipe.status == "running" then
            n.running = n.running + 1
        elseif recipe.status == "missing" then
            n.missing = n.missing + 1
            for _, entry in ipairs(recipe.missing) do
                if not missingSeen[entry.fillTypeIndex] then
                    missingSeen[entry.fillTypeIndex] = true
                    table.insert(missingTitles, entry.title)
                end
            end
        elseif recipe.status == "full" then
            n.full = n.full + 1
        end
    end
    plant.numEnabled, plant.numRunning, plant.numMissing, plant.numFull = n.enabled, n.running, n.missing, n.full
    plant.missingTitles = missingTitles
    plant.fullOutputs, plant.lowInputs = {}, {}
    for _, item in ipairs(plant.stock) do
        if item.full and item.makePerHour > 0 then
            table.insert(plant.fullOutputs, item)
        end
        if item.hoursLeft ~= nil and item.hoursLeft < FOProduction.LOW_HOURS and not missingSeen[item.fillTypeIndex] then
            table.insert(plant.lowInputs, item)
        end
    end
    if n.missing > 0 then
        plant.status = "missing"
    elseif n.full > 0 or #plant.fullOutputs > 0 then
        plant.status = "full"
    elseif n.enabled > 0 then
        plant.status = "running"
    else
        plant.status = "inactive"
    end
    -- output modes of the plant's products
    local firstMode, mixed = nil, false
    for ft in pairs(isOutput) do
        local mode = outputMode[ft] or "keep"
        if firstMode == nil then
            firstMode = mode
        elseif firstMode ~= mode then
            mixed = true
        end
    end
    plant.outputMode = mixed and "mixed" or firstMode
    return plant
end

---------------------------------------------------------------------------------------------------------------------
-- Readers
---------------------------------------------------------------------------------------------------------------------

local function ownProductionPoints(farmId)
    local list, seen = {}, {}
    local function add(pp)
        if pp ~= nil and not seen[pp] and pp.getOwnerFarmId ~= nil and pp:getOwnerFarmId() == farmId then
            seen[pp] = true
            table.insert(list, pp)
        end
    end
    local manager = g_currentMission ~= nil and g_currentMission.productionChainManager or nil
    if manager ~= nil and manager.getProductionPointsForFarmId ~= nil then
        for _, pp in ipairs(manager:getProductionPointsForFarmId(farmId) or {}) do
            add(pp)
        end
    end
    -- the placeables too (in case the manager does not list them on a client)
    for _, placeable in ipairs(FOData.getOwnPlaceablesWith("spec_productionPoint", farmId)) do
        add(placeable.spec_productionPoint.productionPoint)
    end
    return list
end

-- the cache entry of a farm's productions
function FOProduction.cacheName(farmId)
    return FOProduction.CACHE .. "." .. tostring(farmId or F.getFarmId())
end

function FOProduction.collect(farmId)
    local own = farmId == nil
    farmId = farmId or F.getFarmId()
    return FOData.cached(FOProduction.cacheName(farmId), FOProduction.TTL, function()
        local data = {plants = {}, recipes = {}, plantByKey = {}, recipeByKey = {}, stockByKey = {}, farmId = farmId}
        if (own and not F.hasFarm()) or farmId == nil or farmId <= 0 then
            return data
        end
        for _, pp in ipairs(ownProductionPoints(farmId)) do
            local plant = readPlant(pp)
            if data.plantByKey[plant.key] == nil then
                table.insert(data.plants, plant)
                data.plantByKey[plant.key] = plant
                for _, recipe in ipairs(plant.recipes) do
                    if data.recipeByKey[recipe.key] == nil then
                        table.insert(data.recipes, recipe)
                        data.recipeByKey[recipe.key] = recipe
                    end
                end
                for _, item in ipairs(plant.stock) do
                    data.stockByKey[item.key] = item
                end
            end
        end
        F.sortBy(data.plants, function(p) return F.lower(p.name) end)
        return data
    end)
end

function FOProduction.getPlants(farmId)
    return FOProduction.collect(farmId).plants
end

function FOProduction.getRecipes(farmId)
    return FOProduction.collect(farmId).recipes
end

function FOProduction.plantByKey(key)
    return FOProduction.collect().plantByKey[key]
end

function FOProduction.recipeByKey(key)
    return FOProduction.collect().recipeByKey[key]
end

function FOProduction.stockByKey(key)
    return FOProduction.collect().stockByKey[key]
end

-- shared interface: what the enabled recipes use per in-game month, one entry per fill type
function FOProduction.getDemand(farmId)
    local byFillType, list = {}, {}
    for _, recipe in ipairs(FOProduction.getRecipes(farmId)) do
        if recipe.enabled then
            for _, input in ipairs(recipe.inputs) do
                local entry = byFillType[input.fillTypeIndex]
                if entry == nil then
                    entry = {fillTypeIndex = input.fillTypeIndex, title = input.title, litersPerMonth = 0}
                    byFillType[input.fillTypeIndex] = entry
                    table.insert(list, entry)
                end
                entry.litersPerMonth = entry.litersPerMonth + input.perMonth * recipe.share
            end
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- Changes (the game's own functions, which send the game's events in multiplayer)
---------------------------------------------------------------------------------------------------------------------

-- own production point, and (multiplayer) the player may manage productions (farm permission, MOD PalletDepot)
function FOProduction.canChange(plant)
    local pp = plant ~= nil and plant.pp or nil
    if pp == nil or pp.getOwnerFarmId == nil or pp:getOwnerFarmId() ~= F.getFarmId() then
        return false
    end
    if g_currentMission ~= nil and g_currentMission.getHasPlayerPermission ~= nil
        and not g_currentMission:getHasPlayerPermission("manageProductions") then
        return false
    end
    return true
end

-- switches a recipe on or off; true when the change was sent. Like the game's own toggles: the game's event
-- (ProductionPointProductionStateEvent.sendEvent: server -> every client, client -> server, which applies and passes it
-- on), and the change applied here without a second event (setProductionState(..., noEventSend = true)).
function FOProduction.setRecipeEnabled(recipe, on)
    local pp = recipe ~= nil and recipe.plant ~= nil and recipe.plant.pp or nil
    if pp == nil or recipe.id == nil or not FOProduction.canChange(recipe.plant) then
        return false
    end
    on = on == true
    local event = ProductionPointProductionStateEvent
    if event ~= nil and event.sendEvent ~= nil and pp.setProductionState ~= nil then
        event.sendEvent(pp, recipe.id, on, false)
        pp:setProductionState(recipe.id, on, true)
    elseif pp.setProductionState ~= nil then
        pp:setProductionState(recipe.id, on)
    else
        return false
    end
    FOData.invalidate(FOProduction.cacheName())
    return true
end

-- the next output mode the game offers after the current one: keep -> sell -> deliver -> keep
function FOProduction.nextOutputMode(mode)
    if mode == "sell" then
        return "deliver"
    elseif mode == "deliver" then
        return "keep"
    end
    return "sell"
end

function FOProduction.setOutputMode(plant, fillTypeIndex, mode)
    local M = ProductionPoint ~= nil and ProductionPoint.OUTPUT_MODE or nil
    local pp = plant ~= nil and plant.pp or nil
    if M == nil or pp == nil or pp.setOutputDistributionMode == nil or not FOProduction.canChange(plant) then
        return false
    end
    local value = M.KEEP
    if mode == "sell" then
        value = M.DIRECT_SELL
    elseif mode == "deliver" then
        value = M.AUTO_DELIVER
    end
    if value == nil then
        return false
    end
    -- the same way: the game's event, then the change here without a second event
    local event = ProductionPointOutputModeEvent
    if event ~= nil and event.sendEvent ~= nil then
        event.sendEvent(pp, fillTypeIndex, value, false)
        pp:setOutputDistributionMode(fillTypeIndex, value, true)
    else
        pp:setOutputDistributionMode(fillTypeIndex, value)
    end
    FOData.invalidate(FOProduction.cacheName())
    return true
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------------------------------------------------

-- items: strings or tables with .title / .name
local function titles(items, max)
    local names = {}
    for i = 1, math.min(#items, max or 3) do
        local item = items[i]
        if type(item) == "table" then
            item = item.title or item.name or "?"
        end
        table.insert(names, tostring(item))
    end
    if #items > (max or 3) then
        table.insert(names, "+" .. (#items - (max or 3)))
    end
    return table.concat(names, ", ")
end
FOProduction.titles = titles

FOData.registerAlertSource("production", function()
    local alerts = {}
    for _, plant in ipairs(FOProduction.getPlants()) do
        if plant.numMissing > 0 then
            local names = {}
            for _, recipe in ipairs(plant.recipes) do
                if recipe.status == "missing" then
                    table.insert(names, recipe)
                end
            end
            table.insert(alerts, {key = "prod_missing_" .. plant.key, severity = FOData.SEVERITY_WARN, module = "production",
                tab = "plants", rowKey = plant.key, icon = "factory", title = T("prod_alertMissing", plant.name),
                text = T("prod_alertMissingText", titles(names, 2), table.concat(plant.missingTitles, ", "))})
        end
        local full = {}
        for _, item in ipairs(plant.fullOutputs) do
            table.insert(full, item)
        end
        if #full == 0 and plant.numFull > 0 then
            for _, item in ipairs(plant.stock) do
                if item.isOutput and item.capacity > 0 and item.level >= item.capacity * 0.9 then
                    table.insert(full, item)
                end
            end
        end
        if plant.numFull > 0 or #plant.fullOutputs > 0 then
            table.insert(alerts, {key = "prod_full_" .. plant.key, severity = FOData.SEVERITY_WARN, module = "production",
                tab = "stock", rowKey = full[1] ~= nil and full[1].key or nil, icon = "factory",
                title = T("prod_alertFull", plant.name),
                text = T("prod_alertFullText", #full > 0 and titles(full, 3) or T("prod_theOutputs"))})
        end
    end
    return alerts
end)
