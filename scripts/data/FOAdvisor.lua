-- FOAdvisor: money advice for the Advisor module (views/FOViewAdvisor.lua). Everything here is an ESTIMATE made from
-- what the game and the other FarmOps readers know; the views say so and how it is made.
--   1. Margin per hectare of every crop the farm can grow (one season):
--        revenue = expected yield x price; yield = the farm's own average from the server's harvest log (FOHarvestLog:
--        yield against the crop's base yield, weighted by area) when recorded, else the crop's base yield (FOCrops);
--        price = best price now (FOCrops.bestPrice) | average of the prices this PC recorded (FOMarket.getHistoryStats)
--        | the best month ahead by the game's seasonal factors (FOMarket.getAdvice(...).expected)
--        costs = seed (not for regrowing crops) + fertilizer (every pass the player's rule asks for) + lime (one liming
--        lasts as many harvests as the game's lime levels, only for crops that use up lime) + herbicide (one pass when
--        weeds are on) + fuel (work hours of the farm's best machine set for each job, FOTreatments.estimate, x liters
--        per hour x diesel price) + optionally the helper wage for those hours. Input amounts and prices come from
--        FOTreatments (litersPerHa, buyPrice, getInputs). Machine upkeep and wear are not counted.
--   2. Farmland for sale ranked by payback: price / (best crop's margin per ha, scaled by Precision Farming's yield
--      potential when it runs, x field area).
--   3. Loan advice: the rate the game charged in the last days (interest / loan, per in-game year), repay what keeps a
--      buffer above the lowest balance of the 12-month forecast (FOEconomy.getForecast) plus a safety margin, and
--      whether borrowing more pays (rate against the best land deal's or crop's return).
--   4. Price alerts: FOShared kind "priceAlert" {good (fill type name), target (money per 1000 l), above (bool), by,
--      lastDay (monotonic day it last fired), lastPrice (per 1000 l)}; any player of the farm adds or deletes them.
--      The server (single player: the game) checks them every CHECK_MS and writes lastDay once per in-game day; every
--      PC shows a reached alert (source "advisor", category "priceAlerts" = setting notifyPriceAlerts) with a key per
--      day, so it pops up at most once per alert and in-game day.
-- Shared interface (used by Reports and the Crop plan with nil checks):
--   FOAdvisor.getCropMargin(fruitName)  {fruitName, title, yieldPerHa, unit, price, revenuePerHa, costPerHa, costs =
--       {seed, fertilizer, lime, herbicide, fuel, wage}, marginPerHa, hoursPerHa, isEstimate = true, ...} or nil
--   FOAdvisor.getCropCosts(fruitName)   the costs table + total, or nil
--   FOAdvisor.getAlertsReached()        {{good, title, price, target, above, station}, ...} (money per 1000 l)
--   FOAdvisor.getBestLand()             {farmlandId, title, price, paybackYears} or nil
--
-- Game API used (VS = game source scratchpad/gs/dataS/scripts, file:line; SG = seen in a real savegame file;
-- MOD = other mods use it so; INF = inferred; UNV = unverified, read with nil checks only):
--   g_farmlandManager:getFarmlands() (a table by id: pairs), :getFarmlandOwner(id) (0 = nobody)
--                                                                   VS FarmlandManager.lua:499, 407-414
--   farmland.id / .name / .price / .areaInHa / .showOnFarmlandsScreen / .xWorldPos / .zWorldPos
--                                                                   VS Farmland.lua:47-79, 113-114, 167-168
--   FarmlandManager.NO_OWNER_FARM_ID                                VS FarmlandManager.lua:409 (0 when missing)
--   farmland.totalFieldArea (ha, set by Precision Farming)          VS FS25_precisionFarming AdditionalFieldBuyInfo.lua:428
--   fruitType.consumesLime (a harvest uses up lime)                 VS FruitTypeDesc.lua:528
--   one harvest lowers the lime level by one, so a liming lasts limeLevelMaxValue harvests   INF (FieldManager.lua:106)
--   missionInfo.limeRequired / weedsEnabled                         VS MapOverlayGenerator.lua:347, 291
--   g_fillTypeManager:getFillTypeIndexByName(name)                  VS FillTypeManager.lua:504
--   g_farmManager:getFarms(), farm.farmId (the server's alert check) MOD (FS25_EnhancedLoanSystem ELS_main.lua, FOServerLog)
--   the game's loan interest: farm.stats.financesHistory[i].loanInterest per day (FOEconomy.getLoan().interest)
--                                                                   SG farms.xml; the rate itself is not readable: UNV
--   in-game year = 12 x environment.daysPerPeriod days               VS per FarmOps.now (environment fields)
--   loan steps of 5,000 on the game's Finances page                 UNV (repay advice is rounded down to them)
--   FOTreatments.estimate / litersPerHa / buyPrice / getInputs, FOFleet.helperWagePerHour / dieselPrice (fuelPerHour of
--   a machine set), FOHarvestLog.collect, FOMarket.getBestPrice / getBestStation / getGoods / getHistoryStats /
--   getAdvice, FOEconomy.getLoan / getForecast, FOPF.farmlandYield, FOFields, FOCrops: other FarmOps readers

FOAdvisor = FOAdvisor or {}
FOAdvisor.TTL = 4000
FOAdvisor.MARGIN_TTL = 8000             -- the margins ask the machine matcher for every crop and job: kept a bit longer
FOAdvisor.KIND = "priceAlert"
FOAdvisor.MAX_ALERTS = 40
FOAdvisor.MAX_TARGET = 1000000          -- money per 1000 l
FOAdvisor.CHECK_MS = 10000              -- the server checks the price alerts this often (real ms)
FOAdvisor.BASES = {"best", "average", "season"}
FOAdvisor.FUEL_CHOICES = {0, 10, 15, 20, 25, 30, 40}
FOAdvisor.FUEL_FALLBACK = 20            -- l/h when no machine tells its fuel use (estimate)
FOAdvisor.SAFETY_CHOICES = {0, 0.5, 1, 2, 3}
FOAdvisor.LOAN_STEP = 5000
FOAdvisor.ASSUMED_RATE = 0.05           -- a year, only when the game charged no interest in the last days (estimate)
-- ha per hour when the farm has no machine for a job (estimates)
FOAdvisor.DEFAULT_HA_PER_HOUR = {harvest = 3, mow = 5, topping = 4, sow = 4, cultivate = 4, fertilize = 8, weed = 8, lime = 6}
FOAdvisor.timer = 0

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

---------------------------------------------------------------------------------------------------------------------
-- Settings (Settings > Modules > Advisor)
---------------------------------------------------------------------------------------------------------------------

if FOSettings ~= nil and FOSettings.register ~= nil then
    FOSettings.register({key = "advPriceBasis", kind = "choice", default = "best", choices = FOAdvisor.BASES, group = "advisor",
        show = function(v) return T("adv_basis_" .. tostring(v)) end})
    FOSettings.register({key = "advCountWage", kind = "bool", default = false, group = "advisor"})
    FOSettings.register({key = "advFuelPerHour", kind = "choice", default = 0, choices = FOAdvisor.FUEL_CHOICES, group = "advisor",
        show = function(v)
            if tonumber(v) == nil or v <= 0 then
                return T("adv_fuelAuto")
            end
            return T("adv_litersPerHour", F.formatNumber(v, 0))
        end})
    FOSettings.register({key = "advLoanSafety", kind = "choice", default = 1, choices = FOAdvisor.SAFETY_CHOICES, group = "advisor",
        show = function(v) return T("adv_monthsN", F.formatNumber(tonumber(v) or 0, (tonumber(v) or 0) % 1 == 0 and 0 or 1)) end})
    FOSettings.register({key = "notifyPriceAlerts", kind = "bool", default = true, group = "advisor"})
end

local function setting(key)
    local value = nil
    if FOSettings ~= nil and FOSettings.get ~= nil then
        value = FOSettings.get(key)
    end
    if value == nil and FOSettings ~= nil and FOSettings.byKey ~= nil and FOSettings.byKey[key] ~= nil then
        value = FOSettings.byKey[key].default
    end
    return value
end
FOAdvisor.setting = setting

function FOAdvisor.defaultBasis()
    local basis = setting("advPriceBasis")
    for _, b in ipairs(FOAdvisor.BASES) do
        if b == basis then
            return b
        end
    end
    return "best"
end

local function fillIndex(name)
    if name == nil or g_fillTypeManager == nil or g_fillTypeManager.getFillTypeIndexByName == nil then
        return nil
    end
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

local function buyPrice(index)
    if index == nil or FOTreatments == nil or FOTreatments.buyPrice == nil then
        return 0
    end
    return FOTreatments.buyPrice(index) or 0
end

local function missionInfo()
    return g_currentMission ~= nil and g_currentMission.missionInfo or {}
end

---------------------------------------------------------------------------------------------------------------------
-- 1. Margins
---------------------------------------------------------------------------------------------------------------------

-- the crops the farm can grow (sown, with a yield; no cover crops)
function FOAdvisor.getCrops()
    local list = {}
    if FOCrops == nil or FOCrops.getPlantable == nil then
        return list
    end
    for _, crop in ipairs(FOCrops.getPlantable()) do
        if not crop.isCatchCrop and (crop.literPerSqm or 0) > 0 and crop.fillTypeIndex ~= nil then
            table.insert(list, crop)
        end
    end
    return list
end

-- the farm's own yield of a crop against its base yield (area weighted): ratio, seasons, ha (nil when none recorded)
function FOAdvisor.recordedYield(crop, farmId)
    if crop == nil or FOHarvestLog == nil or FOHarvestLog.collect == nil then
        return nil
    end
    local sum, area, n = 0, 0, 0
    for _, list in pairs(FOHarvestLog.collect(farmId) or {}) do
        for _, s in ipairs(list) do
            if s.cropName == crop.name and type(s.ratio) == "number" and s.ratio > 0 then
                local ha = tonumber(s.areaUsed) or 0
                if ha <= 0 then
                    ha = 1
                end
                sum, area, n = sum + s.ratio * ha, area + ha, n + 1
            end
        end
    end
    if n == 0 or area <= 0 then
        return nil
    end
    return sum / area, n, area
end

-- the price per liter on a basis: price, the basis used (falls back to "best"), extra (recorded days / best month)
function FOAdvisor.priceOf(crop, basis)
    local best = FOCrops.bestPrice(crop) or 0
    if basis == "average" and FOMarket ~= nil and FOMarket.getHistoryStats ~= nil then
        local stats = FOMarket.getHistoryStats(crop.fillTypeIndex)
        if stats ~= nil and (stats.n or 0) > 0 and (stats.avg or 0) > 0 then
            return stats.avg, "average", stats.n
        end
    elseif basis == "season" and FOMarket ~= nil and FOMarket.getAdvice ~= nil and FOMarket.getGoods ~= nil
        and FOMarket.getGoods()[crop.fillTypeIndex] ~= nil then
        local advice = FOMarket.getAdvice(crop.fillTypeIndex, 0)
        if advice ~= nil and type(advice.expected) == "number" and advice.expected > 0 then
            return advice.expected, "season", advice.bestPeriod
        end
    end
    return best, "best", nil
end

-- the jobs of one season for a crop: {{key, passes}, ...}
local function seasonJobs(crop, inputs)
    local jobs = {}
    local function add(key, passes)
        if passes ~= nil and passes > 0 then
            table.insert(jobs, {key = key, passes = passes})
        end
    end
    if not crop.regrows then
        add("cultivate", 1)
        add("sow", 1)
    end
    add("fertilize", inputs.fertPasses)
    add("weed", inputs.weedPasses)
    add("lime", inputs.limeShare)
    if (crop.minPrepare or -1) > 0 then
        add("topping", 1)
    end
    add(crop.isGrass and "mow" or "harvest", 1)
    return jobs
end

-- hours per ha of one job with the farm's best machine set: hours, fuel per hour of that set (or nil), machine name,
-- estimated (true when the farm has no machine for it: a default rate)
function FOAdvisor.jobHours(crop, key)
    local job = {info = {id = "adv_" .. tostring(crop.name), areaHa = 1, crop = crop, x = nil, z = nil},
                 need = {key = key, crop = crop, priority = 0}}
    if FOTreatments ~= nil and FOTreatments.estimate ~= nil then
        local est = FOTreatments.estimate(job)
        if est ~= nil and tonumber(est.hours) ~= nil and est.hours > 0 then
            local set = type(est.set) == "table" and est.set or nil
            return est.hours, set ~= nil and tonumber(set.fuelPerHour) or nil, est.name, false
        end
    end
    return 1 / (FOAdvisor.DEFAULT_HA_PER_HOUR[key] or 4), nil, nil, true
end

-- what one season of inputs takes per ha (rates of the game when it has them)
local function inputRates()
    local r = {fertPerHa = 0, limePerHa = 0, herbPerHa = 0}
    local inputs = FOTreatments ~= nil and FOTreatments.getInputs ~= nil and FOTreatments.getInputs() or nil
    if inputs ~= nil then
        r.fertPerHa, r.limePerHa, r.herbPerHa = inputs.fertPerHa or 0, inputs.limePerHa or 0, inputs.herbPerHa or 0
        r.fertIndex, r.fertName = inputs.fertIndex, inputs.fertName
        r.fromGame = inputs.ratesFromGame == true
        r.fields = inputs.fields
    elseif FOTreatments ~= nil and FOTreatments.litersPerHa ~= nil then
        r.fertName = "FERTILIZER"
        r.fertIndex = fillIndex("FERTILIZER")
        r.fertPerHa = FOTreatments.litersPerHa("FERTILIZER")
        r.limePerHa = FOTreatments.litersPerHa("LIME")
        r.herbPerHa = FOTreatments.litersPerHa("HERBICIDE")
    end
    local sprayMax = FOFields ~= nil and FOFields.getSprayMax ~= nil and FOFields.getSprayMax() or 0
    local below = FOFields ~= nil and FOFields.rule ~= nil and tonumber(FOFields.rule("workFertBelow")) or 99
    r.fertPasses = math.max(0, math.min(sprayMax, below))
    local info = missionInfo()
    local weedRule = nil
    if FOFields ~= nil and FOFields.rule ~= nil then
        weedRule = FOFields.rule("workShowWeed")
    end
    r.weedPasses = (info.weedsEnabled ~= false and weedRule ~= false) and 1 or 0
    local limeMax = FOFields ~= nil and FOFields.getLimeMax ~= nil and FOFields.getLimeMax() or 0
    r.limeMax = limeMax
    r.limeShare = (info.limeRequired ~= false and limeMax > 0) and 1 / limeMax or 0
    r.limeIndex, r.herbIndex = fillIndex("LIME"), fillIndex("HERBICIDE")
    return r
end

-- the seed fill type for a crop: what an own seeder for it uses (the inputs planner knows), else SEEDS
local function seedFill(crop, rates)
    for _, row in ipairs(rates.fields or {}) do
        if row.crop ~= nil and row.crop.index == crop.index and row.seedFill ~= nil then
            return row.seedFill
        end
    end
    if FOTreatments ~= nil and FOTreatments.getImplements ~= nil then
        for _, tool in ipairs(FOTreatments.getImplements() or {}) do
            if tool.seedFill ~= nil and type(tool.seeds) == "table" and tool.seeds[crop.index] then
                return tool.seedFill
            end
        end
    end
    return fillIndex("SEEDS")
end

-- the fuel per hour to count: the setting, else the machine set's own, else the fallback; and where it came from
local function fuelPerHour(machineLph)
    local chosen = tonumber(setting("advFuelPerHour")) or 0
    if chosen > 0 then
        return chosen, "setting"
    elseif machineLph ~= nil and machineLph > 0 then
        return machineLph, "machine"
    end
    return FOAdvisor.FUEL_FALLBACK, "fallback"
end

-- the full margin of one crop on a price basis (not cached; FOAdvisor.getMargins caches the list)
function FOAdvisor.computeMargin(crop, basis, rates, farmId)
    if crop == nil then
        return nil
    end
    rates = rates or inputRates()
    local m = {crop = crop, fruitName = crop.name, title = crop.title, unit = "l", isEstimate = true, icon = crop.icon}
    m.baseYield = FOCrops.baseYieldPerHa(crop)
    local ratio, seasons, ha = FOAdvisor.recordedYield(crop, farmId)
    m.yieldRatio, m.seasons, m.recordedHa = ratio, seasons or 0, ha
    m.recorded = ratio ~= nil
    m.yieldPerHa = m.baseYield * (ratio or 1)
    m.price, m.basis, m.basisExtra = FOAdvisor.priceOf(crop, basis)
    m.basisWanted = basis
    m.revenuePerHa = m.yieldPerHa * m.price
    -- inputs
    local costs = {seed = 0, fertilizer = 0, lime = 0, herbicide = 0, fuel = 0, wage = 0}
    m.seedFill = not crop.regrows and seedFill(crop, rates) or nil
    m.seedLiters = crop.regrows and 0 or FOCrops.seedLiters(crop, 1)
    costs.seed = m.seedLiters * buyPrice(m.seedFill)
    m.fertPasses, m.fertLiters = rates.fertPasses, rates.fertPasses * rates.fertPerHa
    costs.fertilizer = m.fertLiters * buyPrice(rates.fertIndex)
    m.limeShare = crop.fruitType ~= nil and crop.fruitType.consumesLime == false and 0 or rates.limeShare
    m.limeMax = rates.limeMax
    m.limeLiters = m.limeShare * rates.limePerHa
    costs.lime = m.limeLiters * buyPrice(rates.limeIndex)
    m.weedPasses = rates.weedPasses
    m.herbLiters = m.weedPasses * rates.herbPerHa
    costs.herbicide = m.herbLiters * buyPrice(rates.herbIndex)
    m.ratesFromGame = rates.fromGame
    -- work: hours of every job, fuel, wage
    local inputs = {fertPasses = m.fertPasses, weedPasses = m.weedPasses, limeShare = m.limeShare}
    m.jobs = {}
    local hours, fuelLiters, guessed = 0, 0, false
    local sources = {}
    for _, job in ipairs(seasonJobs(crop, inputs)) do
        local h, lph, name, estimated = FOAdvisor.jobHours(crop, job.key)
        local perHour, source = fuelPerHour(lph)
        local jobHours = h * job.passes
        table.insert(m.jobs, {key = job.key, passes = job.passes, hours = jobHours, machine = name, estimated = estimated,
                              fuelPerHour = perHour, fuelSource = source})
        hours = hours + jobHours
        fuelLiters = fuelLiters + jobHours * perHour
        guessed = guessed or estimated
        sources[source] = true
    end
    m.hoursPerHa, m.fuelLiters, m.hoursGuessed = hours, fuelLiters, guessed
    m.fuelSource = sources.setting and "setting" or (sources.machine and "machine" or "fallback")
    m.dieselPrice = FOFleet ~= nil and FOFleet.dieselPrice ~= nil and FOFleet.dieselPrice() or 1.5
    costs.fuel = fuelLiters * m.dieselPrice
    m.countWage = setting("advCountWage") == true
    m.wagePerHour = FOFleet ~= nil and FOFleet.helperWagePerHour ~= nil and FOFleet.helperWagePerHour() or 0
    costs.wage = m.countWage and hours * m.wagePerHour or 0
    m.costs = costs
    m.costPerHa = costs.seed + costs.fertilizer + costs.lime + costs.herbicide + costs.fuel + costs.wage
    m.marginPerHa = m.revenuePerHa - m.costPerHa
    m.marginPerHour = hours > 0 and m.marginPerHa / hours or nil
    m.returnOnCosts = m.costPerHa > 0 and m.marginPerHa / m.costPerHa or nil
    m.skipped = FOCrops.isSkipped ~= nil and FOCrops.isSkipped(crop) or false
    return m
end

-- every crop's margin on a basis (nil = the setting), best margin first; cached
function FOAdvisor.getMargins(basis)
    basis = basis or FOAdvisor.defaultBasis()
    local farmId = F.getFarmId()
    return FOData.cached("advisor.margins." .. tostring(basis) .. "." .. tostring(farmId), FOAdvisor.MARGIN_TTL, function()
        local list = {}
        local rates = inputRates()
        for _, crop in ipairs(FOAdvisor.getCrops()) do
            local m = FOAdvisor.computeMargin(crop, basis, rates, farmId)
            if m ~= nil then
                table.insert(list, m)
            end
        end
        F.sortBy(list, function(m) return m.marginPerHa end, true)
        for i, m in ipairs(list) do
            m.rank = i
        end
        return list
    end)
end

function FOAdvisor.marginOf(fruitName, basis)
    if fruitName == nil then
        return nil
    end
    local name = string.upper(tostring(fruitName))
    for _, m in ipairs(FOAdvisor.getMargins(basis)) do
        if string.upper(m.fruitName) == name then
            return m
        end
    end
    return nil
end

-- the best crops (not the ones the farm leaves out of suggestions), best first
function FOAdvisor.getBestCrops(n, basis)
    local list = {}
    for _, m in ipairs(FOAdvisor.getMargins(basis)) do
        if not m.skipped and #list < (n or 3) then
            table.insert(list, m)
        end
    end
    return list
end

local function copyCosts(costs)
    local c = {}
    for k, v in pairs(costs or {}) do
        c[k] = v
    end
    return c
end

-- shared interface: the margin of a crop (fruit type name) on the player's price basis
function FOAdvisor.getCropMargin(fruitName)
    local m = FOAdvisor.marginOf(fruitName)
    if m == nil then
        return nil
    end
    return {fruitName = m.fruitName, title = m.title, yieldPerHa = m.yieldPerHa, unit = m.unit, price = m.price,
            revenuePerHa = m.revenuePerHa, costPerHa = m.costPerHa, costs = copyCosts(m.costs), marginPerHa = m.marginPerHa,
            hoursPerHa = m.hoursPerHa, marginPerHour = m.marginPerHour, basis = m.basis, recorded = m.recorded,
            isEstimate = true}
end

-- shared interface: the costs per ha of a crop, with their total
function FOAdvisor.getCropCosts(fruitName)
    local m = FOAdvisor.marginOf(fruitName)
    if m == nil then
        return nil
    end
    local c = copyCosts(m.costs)
    c.total = m.costPerHa
    return c
end

---------------------------------------------------------------------------------------------------------------------
-- 2. Farmland for sale
---------------------------------------------------------------------------------------------------------------------

local function noOwner()
    return FarmlandManager ~= nil and FarmlandManager.NO_OWNER_FARM_ID or 0
end

function FOAdvisor.getLand()
    local farmId = F.getFarmId()
    return FOData.cached("advisor.land." .. tostring(farmId), FOAdvisor.TTL, function()
        local list = {}
        local manager = g_farmlandManager
        if manager == nil or manager.getFarmlands == nil or manager.getFarmlandOwner == nil then
            return list
        end
        local best = FOAdvisor.getBestCrops(1)[1]
        local all = FOFields ~= nil and FOFields.getAll() or {}
        local own = FOFields ~= nil and FOFields.getOwn(true) or {}
        for _, farmland in pairs(manager:getFarmlands() or {}) do
            local id = type(farmland) == "table" and farmland.id or nil
            local price = id ~= nil and tonumber(farmland.price) or nil
            if id ~= nil and price ~= nil and price > 0 and farmland.showOnFarmlandsScreen ~= false
                and (manager:getFarmlandOwner(id) or 0) == noOwner() then
                local land = {key = id, farmlandId = id, farmland = farmland, price = price, fields = {},
                              title = T("adv_farmland", tostring(farmland.name or id)), areaHa = tonumber(farmland.areaInHa) or 0}
                land.fieldHa = 0
                for _, info in ipairs(all) do
                    if not info.isCustom and FOFields.onFarmland(info, id) then
                        table.insert(land.fields, info)
                        land.fieldHa = land.fieldHa + (info.areaHa or 0)
                    end
                end
                if land.fieldHa <= 0 and tonumber(farmland.totalFieldArea) ~= nil then
                    land.fieldHa = farmland.totalFieldArea
                end
                land.x, land.z = tonumber(farmland.xWorldPos), tonumber(farmland.zWorldPos)
                if land.x == nil and land.fields[1] ~= nil then
                    land.x, land.z = land.fields[1].x, land.fields[1].z
                end
                land.perHa = land.areaHa > 0 and price / land.areaHa or nil
                land.perFieldHa = land.fieldHa > 0 and price / land.fieldHa or nil
                land.potential = FOPF ~= nil and FOPF.farmlandYield ~= nil and FOPF.farmlandYield(id) or nil
                if best ~= nil and land.fieldHa > 0 then
                    land.crop = best
                    land.marginPerHa = best.revenuePerHa * (land.potential or 1) - best.costPerHa
                    land.marginPerYear = land.marginPerHa * land.fieldHa
                    if land.marginPerYear > 0 then
                        land.paybackYears = price / land.marginPerYear
                        land.returnRate = land.marginPerYear / price
                    end
                end
                for _, info in ipairs(own) do
                    local d = land.x ~= nil and F.distance(land.x, land.z, info.x, info.z) or nil
                    if d ~= nil and (land.distance == nil or d < land.distance) then
                        land.distance, land.nearest = d, info
                    end
                end
                table.insert(list, land)
            end
        end
        F.sortBy(list, function(l) return l.paybackYears or 1e9 end)
        for i, land in ipairs(list) do
            land.rank = i
        end
        return list
    end)
end

function FOAdvisor.landById(id)
    for _, land in ipairs(FOAdvisor.getLand()) do
        if land.farmlandId == id or tostring(land.farmlandId) == tostring(id) then
            return land
        end
    end
    return nil
end

-- shared interface: the best farmland deal
function FOAdvisor.getBestLand()
    local land = FOAdvisor.getLand()[1]
    if land == nil or land.paybackYears == nil then
        return nil
    end
    return {farmlandId = land.farmlandId, title = land.title, price = land.price, paybackYears = land.paybackYears,
            fieldHa = land.fieldHa, marginPerYear = land.marginPerYear}
end

---------------------------------------------------------------------------------------------------------------------
-- 3. Loan
---------------------------------------------------------------------------------------------------------------------

local function daysPerYear()
    return 12 * math.max(F.now().daysPerPeriod or 1, 1)
end

-- the yearly rate: rate (0..1), source ("els" | "measured" | "assumed"), days measured
function FOAdvisor.interestRate(loan)
    loan = loan or FOEconomy.getLoan()
    local rest, weighted = 0, 0
    for _, entry in ipairs(loan.els or {}) do
        if not entry.paidOff and entry.interest ~= nil and (entry.rest or 0) > 0 then
            rest = rest + entry.rest
            weighted = weighted + entry.rest * entry.interest / 100
        end
    end
    if rest > 0 then
        return weighted / rest, "els", nil
    end
    if (loan.loan or 0) > 0 then
        local sum, n = 0, 0
        for index, value in pairs(loan.interest or {}) do
            -- whole days only (today is still running)
            if index >= 1 and value < -0.5 then
                sum, n = sum - value, n + 1
            end
        end
        if n > 0 then
            return sum / n / loan.loan * daysPerYear(), "measured", n
        end
    end
    return FOAdvisor.ASSUMED_RATE, "assumed", nil
end

function FOAdvisor.getLoanAdvice()
    return FOData.cached("advisor.loan." .. tostring(F.getFarmId()), FOAdvisor.TTL, function()
        local a = {}
        local loan = FOEconomy ~= nil and FOEconomy.getLoan ~= nil and FOEconomy.getLoan() or {loan = 0, interest = {}, els = {}, total = 0}
        a.loanInfo = loan
        a.loan = loan.total or loan.loan or 0
        a.gameLoan = loan.loan or 0
        a.elsActive = loan.elsActive == true
        a.max, a.available = loan.max, loan.available
        a.rate, a.rateSource, a.rateDays = FOAdvisor.interestRate(loan)
        a.daysPerYear = daysPerYear()
        a.perYear = a.loan * a.rate
        a.perMonth = a.perYear / 12
        a.perDay = a.perYear / a.daysPerYear
        a.balance = F.getBalance()
        local forecast = FOEconomy ~= nil and FOEconomy.getForecast ~= nil and FOEconomy.getForecast() or nil
        a.forecast = forecast
        a.lowest = forecast ~= nil and forecast.lowest ~= nil and forecast.lowest.balance or a.balance
        a.lowestIndex = forecast ~= nil and forecast.lowest ~= nil and forecast.lowest.index or nil
        a.monthlyCosts = forecast ~= nil and forecast.monthly ~= nil and math.abs(math.min(forecast.monthly.costs or 0, 0)) or 0
        a.safetyMonths = tonumber(setting("advLoanSafety")) or 1
        a.buffer = a.safetyMonths * a.monthlyCosts
        a.free = a.lowest - a.buffer
        a.repay, a.borrow = 0, 0
        local step = FOAdvisor.LOAN_STEP
        if a.loan > 0 and a.free >= step then
            a.repay = math.floor(math.min(a.free, a.loan) / step) * step
        end
        if a.free < 0 then
            a.shortfall = -a.free
            local room = a.available
            local want = math.ceil(a.shortfall / step) * step
            a.borrow = room ~= nil and math.min(want, math.floor(room / step) * step) or want
        end
        -- does borrowing more pay? the rate against the return of the best land deal and the best crop
        local land = FOAdvisor.getLand()[1]
        a.land = land
        a.landReturn = land ~= nil and land.returnRate or nil
        local crop = FOAdvisor.getBestCrops(1)[1]
        a.crop = crop
        a.cropReturn = crop ~= nil and crop.returnOnCosts or nil
        local bestReturn = math.max(a.landReturn or -1, a.cropReturn or -1)
        a.bestReturn = bestReturn > -1 and bestReturn or nil
        a.borrowPays = a.bestReturn ~= nil and a.bestReturn > a.rate
        if a.borrow > 0 then
            a.advice = "borrow"
        elseif a.free < 0 then
            -- the forecast falls below the buffer and the game lends no more
            a.advice = "tight"
        elseif a.repay > 0 then
            a.advice = "repay"
        elseif a.loan > 0 then
            a.advice = "keep"
        else
            a.advice = "none"
        end
        return a
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- 4. Price alerts
---------------------------------------------------------------------------------------------------------------------

local function validName(text, max)
    return type(text) == "string" and string.len(text) > 0 and string.len(text) <= (max or 60)
end

if FOShared ~= nil and FOShared.registerKind ~= nil then
    FOShared.registerKind(FOAdvisor.KIND, {max = FOAdvisor.MAX_ALERTS, validate = function(record, data)
        if not validName(data.good, 60) or string.find(data.good, "^[%w_]+$") == nil then
            return false
        end
        if g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeIndexByName ~= nil
            and g_fillTypeManager:getFillTypeIndexByName(data.good) == nil then
            return false
        end
        if type(data.target) ~= "number" or data.target <= 0 or data.target >= FOAdvisor.MAX_TARGET then
            return false
        end
        if type(data.above) ~= "boolean" then
            return false
        end
        if data.by ~= nil and not validName(data.by, 60) then
            return false
        end
        for _, key in ipairs({"lastDay", "lastPrice"}) do
            if data[key] ~= nil and (type(data[key]) ~= "number" or data[key] < 0) then
                return false
            end
        end
        return true
    end})
end

-- the alert's data as FOShared stores it (no gid)
local function alertData(entry, changes)
    local data = {good = entry.good, target = entry.target, above = entry.above == true, by = entry.by,
                  lastDay = entry.lastDay, lastPrice = entry.lastPrice}
    for key, value in pairs(changes or {}) do
        data[key] = value
    end
    return data
end

-- one alert with today's best price: {key, gid, good, fillTypeIndex, title, icon, target, above, by, lastDay,
-- lastPrice, price (per 1000 l, nil when nobody buys), station, stationKey, gap (price - target), reached}
local function describe(entry)
    local index = fillIndex(entry.good)
    local a = {key = "a" .. tostring(entry.gid), gid = entry.gid, good = entry.good, fillTypeIndex = index,
               title = index ~= nil and F.getFillTypeTitle(index) or tostring(entry.good), icon = index ~= nil and F.getFillTypeIcon(index) or nil,
               target = tonumber(entry.target) or 0, above = entry.above == true, by = entry.by, lastDay = entry.lastDay,
               lastPrice = entry.lastPrice}
    local best = index ~= nil and FOMarket ~= nil and FOMarket.getBestStation ~= nil and FOMarket.getBestStation(index) or nil
    if best ~= nil and type(best.price) == "number" then
        a.price = best.price * 1000
        a.station, a.stationKey = best.name, best.key
        a.gap = a.price - a.target
        if a.above then
            a.reached = a.price >= a.target
        else
            a.reached = a.price <= a.target
        end
    else
        a.reached = false
    end
    -- how far it is still (0..1 of the way, for a bar)
    if a.price ~= nil and a.target > 0 then
        local share = a.above and a.price / a.target or a.target / math.max(a.price, 0.01)
        a.progress = F.clamp(share, 0, 1)
    end
    return a
end

function FOAdvisor.getAlerts(farmId)
    farmId = farmId or F.getFarmId()
    return FOData.cached("advisor.alerts." .. tostring(farmId), 3000, function()
        local list = {}
        if FOShared == nil or FOShared.list == nil then
            return list
        end
        for _, entry in ipairs(FOShared.list(FOAdvisor.KIND, farmId)) do
            table.insert(list, describe(entry))
        end
        return list
    end)
end

function FOAdvisor.alertByKey(key)
    for _, a in ipairs(FOAdvisor.getAlerts()) do
        if a.key == key then
            return a
        end
    end
    return nil
end

-- shared interface: the alerts at their target now
function FOAdvisor.getAlertsReached()
    local list = {}
    for _, a in ipairs(FOAdvisor.getAlerts()) do
        if a.reached then
            table.insert(list, {good = a.good, title = a.title, price = a.price, target = a.target, above = a.above,
                                station = a.station, key = a.key})
        end
    end
    return list
end

-- the goods anyone buys (to pick one for a new alert): {{key, good, fillTypeIndex, title, icon, price (per 1000 l),
-- station}, ...} by title
function FOAdvisor.getGoods()
    local list = {}
    local goods = FOMarket ~= nil and FOMarket.getGoods ~= nil and FOMarket.getGoods() or {}
    for index, good in pairs(goods) do
        local name = good.name or F.getFillTypeName(index)
        if name ~= nil then
            table.insert(list, {key = "good_" .. name, good = name, fillTypeIndex = index, title = good.title or name, icon = good.icon,
                                price = (good.best or 0) * 1000, station = good.bestInfo ~= nil and good.bestInfo.name or "?"})
        end
    end
    F.sortBy(list, function(g) return F.lower(g.title) end)
    return list
end

-- adds an alert (target per 1000 l); false when refused
function FOAdvisor.addAlert(goodName, target, above)
    if FOShared == nil or FOShared.put == nil or goodName == nil or type(target) ~= "number" then
        return false
    end
    local by = FOShared.getOwnName ~= nil and string.sub(tostring(FOShared.getOwnName()), 1, 40) or nil
    return FOShared.put(FOAdvisor.KIND, nil, {good = goodName, target = F.round(target, 2), above = above == true, by = by})
end

function FOAdvisor.changeAlert(alert, changes)
    if alert == nil or FOShared == nil or FOShared.put == nil then
        return false
    end
    local entry = FOShared.get(FOAdvisor.KIND, alert.gid)
    if entry == nil then
        return false
    end
    local data = alertData(entry, changes)
    -- a changed target or direction may fire again today
    if changes ~= nil and (changes.target ~= nil or changes.above ~= nil) then
        data.lastDay = nil
        data.lastPrice = nil
    end
    return FOShared.put(FOAdvisor.KIND, alert.gid, data)
end

function FOAdvisor.removeAlert(alert)
    if alert == nil or FOShared == nil or FOShared.remove == nil then
        return false
    end
    return FOShared.remove(FOAdvisor.KIND, alert.gid)
end

-- "12,500", "450.5", "1.2k" -> number (FOEconomy's parser when it is there)
function FOAdvisor.parseAmount(text)
    if FOEconomy ~= nil and FOEconomy.parseMoney ~= nil then
        return FOEconomy.parseMoney(text)
    end
    return tonumber((string.gsub(tostring(text or ""), "[^%d%.%-]", "")))
end

-- the server (single player: the game) notes the day an alert fired, once per in-game day
function FOAdvisor.checkAlerts()
    if FOShared == nil or FOShared.list == nil or g_farmManager == nil or g_farmManager.getFarms == nil then
        return 0
    end
    local today = F.now().monotonicDay
    local written = 0
    for _, farm in pairs(g_farmManager:getFarms() or {}) do
        local farmId = type(farm) == "table" and tonumber(farm.farmId) or nil
        if farmId ~= nil and farmId > 0 then
            for _, entry in ipairs(FOShared.list(FOAdvisor.KIND, farmId)) do
                local a = describe(entry)
                if a.reached and entry.lastDay ~= today then
                    if FOShared.put(FOAdvisor.KIND, entry.gid, alertData(entry, {lastDay = today, lastPrice = F.round(a.price, 2)}), farmId) then
                        written = written + 1
                    end
                end
            end
        end
    end
    return written
end

FOAdvisor.listener = {}
function FOAdvisor.listener:loadMap()
    FOAdvisor.timer = FOAdvisor.CHECK_MS
end
function FOAdvisor.listener:update(dt)
    if not FarmOps.isLoaded or (FarmOps.isMultiplayer() and not FarmOps.isServer()) then
        return
    end
    FOAdvisor.timer = FOAdvisor.timer - (dt or 0)
    if FOAdvisor.timer > 0 then
        return
    end
    FOAdvisor.timer = FOAdvisor.CHECK_MS
    if FarmOps.guard ~= nil then
        FarmOps.guard("price alerts", FOAdvisor.checkAlerts)
    else
        FOAdvisor.checkAlerts()
    end
end
function FOAdvisor.listener:deleteMap()
    FOAdvisor.timer = 0
end
if addModEventListener ~= nil then
    addModEventListener(FOAdvisor.listener)
end

-- alert source "advisor": every alert at its target now (category priceAlerts: setting notifyPriceAlerts); the key
-- changes every in-game day, so the notification comes at most once a day per alert
if FOData ~= nil and FOData.registerAlertSource ~= nil then
    FOData.registerAlertSource("advisor", function()
        local alerts = {}
        if not F.hasFarm() then
            return alerts
        end
        local today = F.now().monotonicDay
        for _, a in ipairs(FOAdvisor.getAlerts()) do
            if a.reached then
                table.insert(alerts, {key = "adv_price_" .. tostring(a.gid) .. "_" .. tostring(today), severity = FOData.SEVERITY_WARN,
                    category = "priceAlerts", module = "advisor", tab = "alerts", rowKey = a.key, icon = "bell",
                    title = T("adv_alertReached", a.title),
                    text = T(a.above and "adv_alertReachedAbove" or "adv_alertReachedBelow", F.formatMoney(a.price), a.station or "?",
                        F.formatMoney(a.target))})
            end
        end
        return alerts
    end)
end
