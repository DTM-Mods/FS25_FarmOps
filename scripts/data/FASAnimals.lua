-- FASAnimals: the farm's animal buildings (husbandries): their animals, food, water, straw and products, the feed the
-- farm needs per month, and the animal alerts.
--
--   FASAnimals.getBarns()      every own husbandry (cached 3 s): see readBarn below for the fields
--   FASAnimals.getHerds()      every animal group (cluster) of every own husbandry
--   FASAnimals.getProducts()   every product store of every own husbandry (milk, pallets, manure, slurry)
--   FASAnimals.getDemand()     {{fillTypeIndex = i or nil, title, litersPerMonth, fillTypes}, ...} (shared interface)
--   FASAnimals.getBarn(key) / getHerd(key) / getProduct(key)
--
-- Rates: every husbandry uses its litersPerHour * environment.timeAdjustment per in-game hour (the game's own update,
-- PlaceableHusbandryFood.lua:374, Water :146, Straw :140, Milk :185, Pallets :561, LiquidManure :75). Here:
-- per day = litersPerHour * timeAdjustment * 24, per month = per day * daysPerPeriod.
--
-- Game API used (VS = read in the game source, file:line; MOD = seen in other mods only; UNVERIFIED = a guess):
--   g_currentMission.placeableSystem.placeables, placeable:getOwnerFarmId()        via FASData (VS Placeable.lua)
--   placeable:getName() / getUniqueId()                                             VS Placeable.lua:1238 / :1198
--   placeable.storeItem.imageFilename, placeable.customImageFilename               VS Placeable.lua:1244-1245, :345
--   placeable.configFileName (store image fallback)                                 VS Placeable.lua:261
--   placeable.isServer                                                              VS (used in every husbandry spec)
--   spec_husbandryAnimals.animalType (.name, .typeIndex), .animalTypeIndex           VS PlaceableHusbandryAnimals.lua:158-165
--     animalType.name                                                               MOD (ExcessAnimalsSold)
--   placeable:getAnimalTypeIndex / getNumOfAnimals / getMaxNumOfAnimals / getClusters VS PlaceableHusbandryAnimals.lua:588-710
--   cluster.numAnimals, cluster.health (0..100)                                     VS PlaceableHusbandryAnimals.lua:545-557
--   cluster:getAge()                                                                VS PlaceableHusbandryFood.lua:677 (months: MOD)
--   cluster.subTypeIndex, cluster:getNumAnimals(), cluster:getSubTypeIndex()        VS PlaceableHusbandryFood.lua:673-679, Animals :625
--   cluster.id                                                                      VS HandToolHorseBrush.lua:117
--   cluster:getSellPrice() (per animal)                                             VS LivestockTrailer.lua:508
--   cluster:getRidingFactor() / getDirtFactor() (horses)                            VS Rideable.lua:925 / :701
--   cluster:getName()                                                               MOD (several), UNVERIFIED for non-horses
--   cluster.reproduction (0..100), cluster:getCanReproduce()                        MOD (ExcessAnimalsSold) / API notes
--   animalSystem:getSubTypeByIndex(i), :getVisualByAge(i, age)                       VS PlaceableHusbandryAnimals.lua:635, :1020
--   animalSystem:getTypeByIndex(i)                                                   VS PlaceableHusbandryMilk.lua:87
--   subType.typeIndex / .fillTypeIndex / .name                                      VS Animals :694, LivestockTrailer.lua:489, Rideable.lua:667
--   subType.input.food / .water / .straw (curves, :get(age) = liters a day)         VS Food.lua:675-681, Water :188, Straw :186
--   subType.output.milk / .pallets {fillType, curve}, .manure, .liquidManure        VS Milk.lua:227-233, Pallets :312, Straw :195, LM :108
--   subType.supportsReproduction / reproductionMinAgeMonth / reproductionMinHealth  API notes (runtime), UNVERIFIED in source
--   subType.reproductionDurationMonth                                               MOD (ExcessAnimalsSold)
--   visual.store.imageFilename / .name                                              VS Rideable.lua:1721 / name UNVERIFIED
--   spec_husbandry.globalProductionFactor / productionFactor, getGlobalProductionFactor / getProductionFactor
--                                                                                   VS PlaceableHusbandry.lua:115-116, :527, Animals :992-994
--   spec_husbandryFood.fillLevels / capacity / litersPerHour, getTotalFood / getFoodCapacity
--                                                                                   VS PlaceableHusbandryFood.lua:100-112, :506, :523, :668-684
--   g_currentMission.animalFoodSystem:getAnimalFood(typeIndex).groups {title, fillTypes, productionWeight}
--                                                                                   VS PlaceableHusbandryFood.lua:406-421
--   animalFood.consumptionType, AnimalFoodSystem.FOOD_CONSUME_TYPE_PARALLEL, group.eatWeight   UNVERIFIED (FS22 names)
--   placeable:getFoodInfos() {title, value, capacity, ratio} (fallback)             VS PlaceableHusbandryFood.lua:402-434
--   spec_husbandryFeedingRobot.feedingRobot                                         VS PlaceableHusbandryFeedingRobot.lua:119
--   spec_husbandryWater.automaticWaterSupply / fillType / litersPerHour             VS PlaceableHusbandryWater.lua:61-70, :181-198
--   fillType.pricePerLiter (automatic water is paid per liter)                      VS PlaceableHusbandryWater.lua:149-151
--   spec_husbandryStraw.inputFillType / outputFillType / inputLitersPerHour / outputLitersPerHour / isManureActive
--                                                                                   VS PlaceableHusbandryStraw.lua:65-78, :179-205
--   placeable:getHusbandryFillLevel(ft) / getHusbandryCapacity(ft)                  VS PlaceableHusbandry.lua:607 / :563
--   spec_husbandryMilk.hasMilkProduction / fillTypes / activeFillTypes / litersPerHour[ft]   VS PlaceableHusbandryMilk.lua:84-101, :214-240
--   spec_husbandryPallets.fillTypes / activeFillTypes / litersPerHour / fillLevels / capacities (server),
--     fillLevelsSent / capacitiesSent (what a client gets), palletLimitReached     VS PlaceableHusbandryPallets.lua:83-122, :213-248, :300-324
--   spec_husbandryLiquidManure.fillType / litersPerHour                             VS PlaceableHusbandryLiquidManure.lua:51-56, :101-118
--   placeable:getConditionInfos() {title, value, ratio, valueText, invertedBar, disabled}   VS Water :211, Straw :218, Milk :260,
--                                                                                   Pallets :520, LM :122, Animals :986, AnimalWorker :277
--   environment.timeAdjustment                                                      VS (used by every husbandry, see above)
-- Game behaviour relied on (VS): a full milk tank stops milk (Milk :195-210); no straw: productivity x0.9, full manure or
-- slurry store x0.75 (Straw :158-175, LM :85-97); births = one young per grown animal when the progress reaches 100 %,
-- capped by the free places of the building (PlaceableHusbandryAnimals.lua:611-645).

FASAnimals = {}
FASAnimals.CACHE_TTL = 3000
FASAnimals.FOOD_WARN_DAYS = 2
FASAnimals.FOOD_CRITICAL_DAYS = 0.5
FASAnimals.TANK_WARN = 0.9
FASAnimals.HEALTH_WARN = 0.5
-- animal types with their own name text (anim_type_<name>); other (mod) types use the game's name
FASAnimals.KNOWN_TYPES = {COW = true, PIG = true, SHEEP = true, CHICKEN = true, HORSE = true}
-- the game shows no productivity for these (PlaceableHusbandryAnimals.lua:991)
FASAnimals.NO_PRODUCTIVITY = {HORSE = true, PIG = true}

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

---------------------------------------------------------------------------------------------------------------------
-- Small helpers
---------------------------------------------------------------------------------------------------------------------

local function call(object, name, ...)
    if object ~= nil and object[name] ~= nil then
        return object[name](object, ...)
    end
    return nil
end

local function number(value, default)
    local n = tonumber(value)
    if n == nil or n ~= n then
        return default
    end
    return n
end

local function ratio(level, capacity)
    if capacity == nil or capacity <= 0 then
        return 0
    end
    return F.clamp((level or 0) / capacity, 0, 1)
end

-- the items of a list table (ipairs order), or of any table when it is not a list
local function items(t)
    local list = {}
    if type(t) ~= "table" then
        return list
    end
    for _, v in ipairs(t) do
        table.insert(list, v)
    end
    if #list == 0 then
        for _, v in pairs(t) do
            table.insert(list, v)
        end
    end
    return list
end

local function mission()
    return g_currentMission
end

local function animalSystem()
    local m = mission()
    return m ~= nil and m.animalSystem or nil
end

-- liters per in-game hour (the husbandry's own number) -> liters per in-game day
function FASAnimals.timeFactor()
    local env = F.getEnvironment()
    local factor = env ~= nil and number(env.timeAdjustment) or nil
    if factor == nil or factor <= 0 then
        return 1
    end
    return factor
end

local function perDay(litersPerHour)
    return math.max(number(litersPerHour, 0), 0) * FASAnimals.timeFactor() * 24
end

local function daysPerPeriod()
    return math.max(1, F.now().daysPerPeriod or 1)
end

local function prettyName(name)
    name = tostring(name or "?"):gsub("_", " ")
    return string.upper(string.sub(name, 1, 1)) .. string.lower(string.sub(name, 2))
end

---------------------------------------------------------------------------------------------------------------------
-- Texts the views and alerts share
---------------------------------------------------------------------------------------------------------------------

-- how long a stock lasts: "3.5 days", "14 h", "99+ days"; short = for a bar ("3.5 d")
function FASAnimals.daysText(days, short)
    if days == nil then
        return short and "-" or T("anim_notUsed")
    end
    if days <= 0.001 then
        return T("anim_empty")
    end
    if days < 1 then
        return T(short and "anim_hoursShort" or "anim_hoursLeft", F.formatNumber(math.max(days, 0) * 24, 0))
    end
    if days >= 100 then
        return T(short and "anim_daysManyShort" or "anim_daysMany")
    end
    return T(short and "anim_daysShort" or "anim_daysLeft", F.formatNumber(days, days < 10 and 1 or 0))
end

function FASAnimals.daysColor(days)
    if days == nil then
        return "faint"
    elseif days < FASAnimals.FOOD_CRITICAL_DAYS then
        return "bad"
    elseif days < FASAnimals.FOOD_WARN_DAYS then
        return "warn"
    end
    return "good"
end

-- age in months: "8 mo." / "2 y 3 mo."
function FASAnimals.ageText(months)
    months = math.max(0, math.floor(number(months, 0)))
    local years = math.floor(months / 12)
    if years == 0 then
        return T("anim_ageMonths", months)
    end
    return T("anim_ageYears", years, months % 12)
end

-- "next month" / "in 3 months"
function FASAnimals.monthsText(months)
    if months == nil then
        return "-"
    elseif months <= 1 then
        return T("ui_nextMonth")
    end
    return T("ui_inMonths", months)
end

function FASAnimals.typeTitle(typeName, animalType)
    if typeName ~= nil and FASAnimals.KNOWN_TYPES[typeName] then
        return T("anim_type_" .. string.lower(typeName))
    end
    if animalType ~= nil and type(animalType.title) == "string" and animalType.title ~= "" then
        return animalType.title
    end
    if typeName ~= nil then
        return prettyName(typeName)
    end
    return T("anim_typeUnknown")
end

---------------------------------------------------------------------------------------------------------------------
-- Animal groups (clusters)
---------------------------------------------------------------------------------------------------------------------

local function getSubType(subTypeIndex)
    local system = animalSystem()
    if system == nil or system.getSubTypeByIndex == nil or subTypeIndex == nil then
        return nil
    end
    return system:getSubTypeByIndex(subTypeIndex)
end

local function getVisual(subTypeIndex, age)
    local system = animalSystem()
    if system == nil or system.getVisualByAge == nil or subTypeIndex == nil then
        return nil
    end
    return system:getVisualByAge(subTypeIndex, age or 0)
end

-- a curve of the animal data (liters a day per animal, by age in months)
local function curveValue(curve, age)
    if type(curve) == "table" and curve.get ~= nil then
        return math.max(number(curve:get(age or 0), 0), 0)
    end
    return 0
end

local function subTypeTitle(subType, visual)
    if subType ~= nil and subType.fillTypeIndex ~= nil then
        local title = F.getFillTypeTitle(subType.fillTypeIndex)
        if title ~= nil and title ~= "?" then
            return title
        end
    end
    if visual ~= nil and visual.store ~= nil and type(visual.store.name) == "string" then
        return visual.store.name
    end
    if subType ~= nil and subType.name ~= nil then
        return prettyName(subType.name)
    end
    return "?"
end

local function readHerd(barn, cluster, index)
    local subTypeIndex = cluster.subTypeIndex or call(cluster, "getSubTypeIndex")
    local subType = getSubType(subTypeIndex)
    local age = number(call(cluster, "getAge") or cluster.age, 0)
    local count = number(call(cluster, "getNumAnimals") or cluster.numAnimals, 0)
    local visual = getVisual(subTypeIndex, age)
    local herd = {
        key = barn.key .. "/" .. tostring(cluster.id or index),
        barn = barn,
        cluster = cluster,
        subTypeIndex = subTypeIndex,
        subType = subType,
        title = subTypeTitle(subType, visual),
        count = count,
        age = age,
        health = F.clamp(number(cluster.health, 0) / 100, 0, 1),
        image = visual ~= nil and visual.store ~= nil and visual.store.imageFilename or nil,
    }
    local name = call(cluster, "getName")
    if type(name) == "string" and name ~= "" then
        herd.name = name
    end
    local price = number(call(cluster, "getSellPrice"))
    if price ~= nil and price > 0 then
        herd.price = price
        herd.value = price * count
    end
    herd.riding = number(call(cluster, "getRidingFactor"))
    herd.dirt = number(call(cluster, "getDirtFactor"))

    -- breeding: one young per grown animal when the progress reaches 100 %
    if subType ~= nil then
        local duration = number(subType.reproductionDurationMonth, 0)
        herd.breeds = subType.supportsReproduction == true or (subType.supportsReproduction == nil and duration > 0)
        if herd.breeds then
            local minHealth = number(subType.reproductionMinHealth, 0)
            if minHealth > 1 then
                minHealth = minHealth / 100
            end
            herd.duration = duration
            herd.minAge = number(subType.reproductionMinAgeMonth, 0)
            herd.minHealth = minHealth
            herd.progress = F.clamp(number(cluster.reproduction, 0) / 100, 0, 1)
            herd.ageOk = age >= herd.minAge
            herd.healthOk = herd.health + 0.0001 >= minHealth
            local can = call(cluster, "getCanReproduce")
            if can == nil then
                can = herd.ageOk and herd.healthOk
            end
            herd.canReproduce = can == true
            if herd.canReproduce and duration > 0 then
                herd.monthsToBirth = math.max(1, math.ceil((1 - herd.progress) * duration - 0.001))
            end
            herd.births = count
        end
    end

    -- what the group needs and gives per day (the curves are liters a day; the game divides them by 24 per hour)
    local factor = FASAnimals.timeFactor()
    local input = subType ~= nil and subType.input or nil
    local output = subType ~= nil and subType.output or nil
    herd.foodPerDay = input ~= nil and curveValue(input.food, age) * count * factor or 0
    herd.waterPerDay = input ~= nil and curveValue(input.water, age) * count * factor or 0
    herd.strawPerDay = input ~= nil and curveValue(input.straw, age) * count * factor or 0
    herd.outputs = {}
    if output ~= nil then
        for _, kind in ipairs({"milk", "pallets"}) do
            local def = output[kind]
            if type(def) == "table" and def.fillType ~= nil then
                local liters = curveValue(def.curve, age) * count * factor
                if liters > 0 then
                    table.insert(herd.outputs, {fillTypeIndex = def.fillType, perDay = liters})
                end
            end
        end
        herd.manurePerDay = curveValue(output.manure, age) * count * factor
        herd.slurryPerDay = curveValue(output.liquidManure, age) * count * factor
    end
    return herd
end

---------------------------------------------------------------------------------------------------------------------
-- Food, water, straw
---------------------------------------------------------------------------------------------------------------------

local function sumHerds(barn, field)
    local sum = 0
    for _, herd in ipairs(barn.herds) do
        sum = sum + (herd[field] or 0)
    end
    return sum
end

local function isParallel(animalFood)
    local system = AnimalFoodSystem
    if animalFood.consumptionType ~= nil and system ~= nil and system.FOOD_CONSUME_TYPE_PARALLEL ~= nil then
        return animalFood.consumptionType == system.FOOD_CONSUME_TYPE_PARALLEL
    end
    return false
end

local function readFoodGroups(placeable, typeIndex, spec, total)
    local groups = {}
    local m = mission()
    local system = m ~= nil and m.animalFoodSystem or nil
    local animalFood = nil
    if system ~= nil and system.getAnimalFood ~= nil and typeIndex ~= nil then
        animalFood = system:getAnimalFood(typeIndex)
    end
    local levels = type(spec.fillLevels) == "table" and spec.fillLevels or {}
    if animalFood ~= nil and type(animalFood.groups) == "table" then
        for _, group in ipairs(items(animalFood.groups)) do
            local level, fillTypes = 0, {}
            for _, fillTypeIndex in ipairs(items(group.fillTypes)) do
                level = level + number(levels[fillTypeIndex], 0)
                table.insert(fillTypes, fillTypeIndex)
            end
            table.insert(groups, {title = tostring(group.title or "?"), weight = number(group.productionWeight),
                                  eatWeight = number(group.eatWeight), level = level, share = ratio(level, total),
                                  fillTypes = fillTypes, fillTypeIndex = #fillTypes == 1 and fillTypes[1] or nil})
        end
        groups.parallel = isParallel(animalFood)
    elseif placeable.getFoodInfos ~= nil then
        -- the game's own list: {title = "Group (weight %)", value, capacity, ratio}
        for _, info in ipairs(placeable:getFoodInfos() or {}) do
            local level = number(info.value, 0)
            table.insert(groups, {title = tostring(info.title or "?"), level = level, share = ratio(level, total), fillTypes = {}})
        end
    end
    return groups
end

local function readFood(placeable, barn)
    local spec = placeable.spec_husbandryFood
    if spec == nil then
        return nil
    end
    local food = {}
    local level = number(call(placeable, "getTotalFood"))
    if level == nil then
        level = 0
        for _, v in pairs(type(spec.fillLevels) == "table" and spec.fillLevels or {}) do
            level = level + number(v, 0)
        end
    end
    food.level = level
    food.capacity = number(call(placeable, "getFoodCapacity") or spec.capacity, 0)
    food.ratio = ratio(food.level, food.capacity)
    food.toFill = math.max(food.capacity - food.level, 0)
    local litersPerHour = number(spec.litersPerHour) or number(call(placeable, "getFoodLitersPerHour"), 0)
    food.perDay = litersPerHour > 0 and perDay(litersPerHour) or sumHerds(barn, "foodPerDay")
    food.perMonth = food.perDay * daysPerPeriod()
    if food.perDay > 0 then
        food.days = food.level / food.perDay
        food.fullDays = food.capacity / food.perDay
    end
    food.groups = readFoodGroups(placeable, barn.typeIndex, spec, food.level)
    food.fillLevels = type(spec.fillLevels) == "table" and spec.fillLevels or {}
    local robot = placeable.spec_husbandryFeedingRobot
    food.hasRobot = robot ~= nil and robot.feedingRobot ~= nil
    return food
end

local function readStore(placeable, fillTypeIndex)
    local level = number(call(placeable, "getHusbandryFillLevel", fillTypeIndex), 0)
    local capacity = number(call(placeable, "getHusbandryCapacity", fillTypeIndex), 0)
    return level, capacity
end

local function readWater(placeable, barn)
    local spec = placeable.spec_husbandryWater
    if spec == nil then
        return nil
    end
    local water = {automatic = spec.automaticWaterSupply == true, fillTypeIndex = spec.fillType}
    local litersPerHour = number(spec.litersPerHour, 0)
    water.perDay = litersPerHour > 0 and perDay(litersPerHour) or sumHerds(barn, "waterPerDay")
    water.perMonth = water.perDay * daysPerPeriod()
    if water.automatic then
        local fillType = g_fillTypeManager ~= nil and spec.fillType ~= nil and g_fillTypeManager:getFillTypeByIndex(spec.fillType) or nil
        local price = fillType ~= nil and number(fillType.pricePerLiter, 0) or 0
        water.costPerMonth = water.perMonth * price
    else
        water.level, water.capacity = readStore(placeable, spec.fillType)
        water.ratio = ratio(water.level, water.capacity)
        water.toFill = math.max(water.capacity - water.level, 0)
        if water.perDay > 0 then
            water.days = water.level / water.perDay
        end
    end
    return water
end

local function readStraw(placeable, barn)
    local spec = placeable.spec_husbandryStraw
    if spec == nil or spec.inputFillType == nil then
        return nil
    end
    local straw = {fillTypeIndex = spec.inputFillType}
    local litersPerHour = number(spec.inputLitersPerHour, 0)
    straw.perDay = litersPerHour > 0 and perDay(litersPerHour) or sumHerds(barn, "strawPerDay")
    straw.perMonth = straw.perDay * daysPerPeriod()
    straw.needed = straw.perDay > 0
    straw.level, straw.capacity = readStore(placeable, spec.inputFillType)
    straw.ratio = ratio(straw.level, straw.capacity)
    straw.toFill = math.max(straw.capacity - straw.level, 0)
    if straw.needed then
        straw.days = straw.level / straw.perDay
    end
    return straw
end

---------------------------------------------------------------------------------------------------------------------
-- Products
---------------------------------------------------------------------------------------------------------------------

local function addProduct(barn, kind, fillTypeIndex, level, capacity, dayFull, day)
    if fillTypeIndex == nil then
        return
    end
    local product = {
        key = barn.key .. "/" .. kind .. "_" .. tostring(fillTypeIndex),
        barn = barn,
        kind = kind,
        fillTypeIndex = fillTypeIndex,
        title = F.getFillTypeTitle(fillTypeIndex),
        icon = F.getFillTypeIcon(fillTypeIndex),
        level = math.max(level or 0, 0),
        capacity = math.max(capacity or 0, 0),
        perDayFull = dayFull or 0,
        perDay = day or 0,
    }
    product.ratio = ratio(product.level, product.capacity)
    product.missingStore = product.capacity <= 0
    product.free = math.max(product.capacity - product.level, 0)
    if product.perDay > 0 and product.capacity > 0 then
        product.daysToFull = product.free / product.perDay
    end
    table.insert(barn.products, product)
    return product
end

-- fill types an output spec makes now (animals present) plus those with something in store
local function productFillTypes(spec, levelOf)
    local list, seen = {}, {}
    for _, fillTypeIndex in ipairs(items(spec.activeFillTypes)) do
        if not seen[fillTypeIndex] then
            seen[fillTypeIndex] = true
            table.insert(list, fillTypeIndex)
        end
    end
    for _, fillTypeIndex in ipairs(items(spec.fillTypes)) do
        if not seen[fillTypeIndex] and levelOf(fillTypeIndex) > 0 then
            seen[fillTypeIndex] = true
            table.insert(list, fillTypeIndex)
        end
    end
    return list
end

-- pallets: the server counts the spawned pallets, a client only gets the numbers the server sent
local function palletNumber(placeable, spec, field, sentField, fillTypeIndex)
    local own = type(spec[field]) == "table" and number(spec[field][fillTypeIndex]) or nil
    local sent = type(spec[sentField]) == "table" and number(spec[sentField][fillTypeIndex]) or nil
    if placeable.isServer == false then
        return sent or own or 0
    end
    return own or sent or 0
end

local function readProducts(placeable, barn)
    barn.products = {}
    local productivity = barn.rawProductivity or 1
    local milk = placeable.spec_husbandryMilk
    if milk ~= nil and milk.hasMilkProduction ~= false then
        local function levelOf(ft) return (readStore(placeable, ft)) end
        for _, fillTypeIndex in ipairs(productFillTypes(milk, levelOf)) do
            local level, capacity = readStore(placeable, fillTypeIndex)
            local full = perDay(type(milk.litersPerHour) == "table" and milk.litersPerHour[fillTypeIndex] or 0)
            addProduct(barn, "milk", fillTypeIndex, level, capacity, full, full * productivity)
        end
    end
    local pallets = placeable.spec_husbandryPallets
    if pallets ~= nil then
        local function levelOf(ft) return palletNumber(placeable, pallets, "fillLevels", "fillLevelsSent", ft) end
        for _, fillTypeIndex in ipairs(productFillTypes(pallets, levelOf)) do
            local full = perDay(type(pallets.litersPerHour) == "table" and pallets.litersPerHour[fillTypeIndex] or 0)
            local product = addProduct(barn, "pallets", fillTypeIndex, levelOf(fillTypeIndex),
                palletNumber(placeable, pallets, "capacities", "capacitiesSent", fillTypeIndex), full, full * productivity)
            if product ~= nil then
                product.palletLimit = pallets.palletLimitReached == true
            end
        end
    end
    local straw = placeable.spec_husbandryStraw
    if straw ~= nil and straw.outputFillType ~= nil and straw.isManureActive ~= false then
        local level, capacity = readStore(placeable, straw.outputFillType)
        local litersPerHour = number(straw.outputLitersPerHour, 0)
        local full = litersPerHour > 0 and perDay(litersPerHour) or sumHerds(barn, "manurePerDay")
        if full > 0 or level > 0 or capacity > 0 then
            -- manure only comes from straw the animals used
            local hasStraw = barn.straw ~= nil and barn.straw.level > 0
            local product = addProduct(barn, "manure", straw.outputFillType, level, capacity, full, hasStraw and full or 0)
            if product ~= nil then
                product.noStraw = not hasStraw and full > 0
            end
        end
    end
    local slurry = placeable.spec_husbandryLiquidManure
    if slurry ~= nil and slurry.fillType ~= nil then
        local level, capacity = readStore(placeable, slurry.fillType)
        local litersPerHour = number(slurry.litersPerHour, 0)
        local full = litersPerHour > 0 and perDay(litersPerHour) or sumHerds(barn, "slurryPerDay")
        if full > 0 or level > 0 or capacity > 0 then
            addProduct(barn, "liquidManure", slurry.fillType, level, capacity, full, full)
        end
    end
end

-- the game's own condition list (what its animal screen shows)
local function readConditions(placeable)
    local list = {}
    if placeable.getConditionInfos == nil then
        return list
    end
    for _, info in ipairs(placeable:getConditionInfos() or {}) do
        if type(info) == "table" and info.title ~= nil then
            table.insert(list, {title = tostring(info.title), value = number(info.value), ratio = number(info.ratio),
                                valueText = info.valueText ~= nil and tostring(info.valueText) or nil,
                                inverted = info.invertedBar == true, disabled = info.disabled == true})
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- What needs doing (notes of the details, and the alerts)
---------------------------------------------------------------------------------------------------------------------

local function findIssues(barn)
    local issues = {}
    local function add(issue)
        issue.severity = issue.severity or FASData.SEVERITY_INFO
        table.insert(issues, issue)
    end
    local food, water, straw = barn.food, barn.water, barn.straw
    if barn.count > 0 then
        if food ~= nil and food.days ~= nil and food.days < FASAnimals.FOOD_WARN_DAYS then
            local critical = food.days < FASAnimals.FOOD_CRITICAL_DAYS
            add({kind = "food", alert = true, key = "anim_food_" .. barn.key, tab = "feed", rowKey = barn.key, icon = "wheat",
                 severity = critical and FASData.SEVERITY_CRITICAL or FASData.SEVERITY_WARN,
                 title = T("anim_alertFood", barn.name),
                 text = T("anim_alertFoodText", FASAnimals.daysText(food.days), F.formatVolume(food.toFill))})
        end
        if water ~= nil and not water.automatic and water.perDay > 0 then
            if water.level < 1 then
                add({kind = "water", alert = true, key = "anim_water_" .. barn.key, tab = "feed", rowKey = barn.key, icon = "drop",
                     severity = FASData.SEVERITY_CRITICAL, title = T("anim_alertWater", barn.name),
                     text = T("anim_alertWaterText", F.formatVolume(water.capacity))})
            elseif water.days ~= nil and water.days < 1 then
                add({kind = "waterLow", text = T("anim_issueWaterLow", FASAnimals.daysText(water.days))})
            end
        end
        if straw ~= nil and straw.needed then
            if straw.level < 1 then
                add({kind = "straw", alert = true, key = "anim_straw_" .. barn.key, tab = "feed", rowKey = barn.key, icon = "bale",
                     severity = FASData.SEVERITY_WARN, title = T("anim_alertStraw", barn.name), text = T("anim_alertStrawText")})
            elseif straw.days ~= nil and straw.days < 1 then
                add({kind = "strawLow", text = T("anim_issueStrawLow", FASAnimals.daysText(straw.days))})
            end
        end
        local low, worst = 0, nil
        for _, herd in ipairs(barn.herds) do
            if herd.count > 0 and herd.health < FASAnimals.HEALTH_WARN then
                low = low + 1
                if worst == nil or herd.health < worst.health then
                    worst = herd
                end
            end
        end
        if worst ~= nil then
            add({kind = "health", alert = true, key = "anim_health_" .. barn.key, tab = "herds", rowKey = worst.key, icon = "heart",
                 severity = FASData.SEVERITY_WARN, title = T("anim_alertHealth", barn.name),
                 text = T("anim_alertHealthText", low, F.formatPercent(worst.health))})
        end
    end
    for _, product in ipairs(barn.products) do
        if product.capacity > 0 and product.ratio > FASAnimals.TANK_WARN then
            local stopped = product.kind == "milk" and product.ratio >= 0.999
            add({kind = "full", alert = true, key = "anim_full_" .. product.key, tab = "products", rowKey = product.key,
                 icon = product.kind == "pallets" and "box" or "drop",
                 severity = stopped and FASData.SEVERITY_CRITICAL or FASData.SEVERITY_WARN,
                 title = T("anim_alertFull", product.title, barn.name),
                 text = T(stopped and "anim_alertFullStopped" or "anim_alertFullText", F.formatPercent(product.ratio))})
        elseif product.missingStore and product.perDayFull > 0 then
            add({kind = "noStore", text = T("anim_issueNoStore", product.title)})
        end
        if product.palletLimit then
            add({kind = "palletLimit", text = T("anim_issuePalletLimit")})
        end
    end
    if barn.capacity > 0 and barn.free == 0 then
        for _, herd in ipairs(barn.herds) do
            if herd.canReproduce then
                add({kind = "noRoom", text = T("anim_issueNoRoom")})
                break
            end
        end
    end
    FarmAssist.sortBy(issues, function(i) return -i.severity end)
    return issues
end

---------------------------------------------------------------------------------------------------------------------
-- Buildings
---------------------------------------------------------------------------------------------------------------------

local function getAnimalType(placeable, spec)
    if type(spec.animalType) == "table" then
        return spec.animalType
    end
    local system = animalSystem()
    local index = call(placeable, "getAnimalTypeIndex") or spec.animalTypeIndex
    if system ~= nil and system.getTypeByIndex ~= nil and index ~= nil then
        return system:getTypeByIndex(index)
    end
    return nil
end

-- one husbandry:
--   key, placeable, name, image, typeIndex, typeName ("COW"), typeTitle, count, capacity, free, fill (0..1),
--   health (0..1 or nil), productivity (0..1 or nil when the game shows none), rawProductivity, herds = {herd},
--   food = {level, capacity, ratio, toFill, perDay, perMonth, days, fullDays, groups = {{title, weight, level, share,
--   fillTypes, fillTypeIndex}}, fillLevels, hasRobot}, water = {automatic, level, capacity, ratio, perDay, perMonth, days,
--   costPerMonth}, straw = {level, capacity, ratio, perDay, perMonth, days, needed}, products = {product},
--   conditions = the game's list, issues = {{kind, severity, text, alert, key, title, tab, rowKey}}
local function readBarn(placeable)
    local spec = placeable.spec_husbandryAnimals
    local barn = {placeable = placeable, key = FASData.getPlaceableKey(placeable), name = FASData.getPlaceableName(placeable)}
    barn.image = placeable.customImageFilename or (placeable.storeItem ~= nil and placeable.storeItem.imageFilename)
        or F.getStoreImage(placeable.configFileName)
    local animalType = getAnimalType(placeable, spec)
    barn.typeIndex = call(placeable, "getAnimalTypeIndex") or spec.animalTypeIndex or (animalType ~= nil and animalType.typeIndex or nil)
    barn.typeName = animalType ~= nil and animalType.name or nil
    barn.typeTitle = FASAnimals.typeTitle(barn.typeName, animalType)
    barn.capacity = number(call(placeable, "getMaxNumOfAnimals") or spec.maxNumAnimals or spec.baseMaxNumAnimals, 0)

    local clusters = call(placeable, "getClusters")
    if clusters == nil and spec.clusterSystem ~= nil then
        clusters = call(spec.clusterSystem, "getClusters")
    end
    barn.herds = {}
    local count, healthSum = 0, 0
    for i, cluster in ipairs(clusters or {}) do
        local herd = readHerd(barn, cluster, i)
        table.insert(barn.herds, herd)
        count = count + herd.count
        healthSum = healthSum + herd.health * herd.count
    end
    barn.count = number(call(placeable, "getNumOfAnimals"), count)
    barn.free = math.max(barn.capacity - barn.count, 0)
    barn.fill = ratio(barn.count, barn.capacity)
    barn.health = count > 0 and healthSum / count or nil

    -- productivity as the game shows it: global production factor x current production factor
    local husbandry = placeable.spec_husbandry
    local global = number(call(placeable, "getGlobalProductionFactor") or (husbandry ~= nil and husbandry.globalProductionFactor or nil))
    local factor = number(call(placeable, "getProductionFactor") or (husbandry ~= nil and husbandry.productionFactor or nil))
    if global ~= nil and factor ~= nil then
        barn.rawProductivity = F.clamp(global * factor, 0, 1)
        if not FASAnimals.NO_PRODUCTIVITY[barn.typeName or ""] then
            barn.productivity = barn.rawProductivity
        end
    end

    barn.food = readFood(placeable, barn)
    barn.water = readWater(placeable, barn)
    barn.straw = readStraw(placeable, barn)
    readProducts(placeable, barn)
    barn.conditions = readConditions(placeable)
    barn.issues = findIssues(barn)
    barn.worst = barn.issues[1] ~= nil and barn.issues[1].severity or 0
    return barn
end

function FASAnimals.getBarns()
    return FASData.cached("animals.barns", FASAnimals.CACHE_TTL, function()
        local list = {}
        list.byKey, list.herdByKey, list.productByKey = {}, {}, {}
        list.herds, list.products = {}, {}
        for _, placeable in ipairs(FASData.getOwnPlaceablesWith("spec_husbandryAnimals")) do
            local barn = readBarn(placeable)
            table.insert(list, barn)
            list.byKey[barn.key] = barn
            for _, herd in ipairs(barn.herds) do
                table.insert(list.herds, herd)
                list.herdByKey[herd.key] = herd
            end
            for _, product in ipairs(barn.products) do
                table.insert(list.products, product)
                list.productByKey[product.key] = product
            end
        end
        F.sortBy(list, function(b) return F.lower(b.name) end)
        return list
    end)
end

function FASAnimals.getHerds()
    return FASAnimals.getBarns().herds
end

function FASAnimals.getProducts()
    return FASAnimals.getBarns().products
end

function FASAnimals.getBarn(key)
    return FASAnimals.getBarns().byKey[key]
end

function FASAnimals.getHerd(key)
    return FASAnimals.getBarns().herdByKey[key]
end

function FASAnimals.getProduct(key)
    return FASAnimals.getBarns().productByKey[key]
end

---------------------------------------------------------------------------------------------------------------------
-- Demand (shared interface): what the animals use per in-game month
---------------------------------------------------------------------------------------------------------------------

-- how the monthly food is spread over the food groups: parallel feeding (every group a part of the ration) by the
-- groups' eat weights; otherwise (the animals eat the first group they find) all on the group that gives the most
local function demandShares(groups)
    local shares = {}
    if groups.parallel then
        local sum = 0
        for _, group in ipairs(groups) do
            sum = sum + math.max(group.eatWeight or 0, 0)
        end
        if sum > 0 then
            for i, group in ipairs(groups) do
                shares[i] = math.max(group.eatWeight or 0, 0) / sum
            end
            return shares
        end
    end
    local best, bestWeight = nil, -1
    for i, group in ipairs(groups) do
        local weight = group.weight or 0
        if weight > bestWeight then
            best, bestWeight = i, weight
        end
    end
    if best ~= nil then
        shares[best] = 1
    end
    return shares
end

-- {{fillTypeIndex = i or nil, title, litersPerMonth, fillTypes = {...}}, ...}: food (per food group: a group of one fill
-- type gives its index, a group of several gives nil and its title), straw, and the water the farm has to bring itself
-- (buildings with automatic water are left out: nothing to produce or haul)
function FASAnimals.getDemand()
    return FASData.cached("animals.demand", FASAnimals.CACHE_TTL, function()
        local list, byKey = {}, {}
        local function add(fillTypeIndex, title, liters, fillTypes)
            if liters == nil or liters <= 0 then
                return
            end
            local key = fillTypeIndex or title
            local entry = byKey[key]
            if entry == nil then
                entry = {fillTypeIndex = fillTypeIndex, title = title, litersPerMonth = 0,
                         fillTypes = fillTypes or (fillTypeIndex ~= nil and {fillTypeIndex} or {})}
                byKey[key] = entry
                table.insert(list, entry)
            end
            entry.litersPerMonth = entry.litersPerMonth + liters
        end
        for _, barn in ipairs(FASAnimals.getBarns()) do
            local food = barn.food
            if food ~= nil and food.perMonth > 0 then
                local groups = food.groups
                if #groups == 0 then
                    add(nil, T("anim_demandFood", barn.typeTitle), food.perMonth)
                else
                    local shares = demandShares(groups)
                    for i, group in ipairs(groups) do
                        local share = shares[i] or 0
                        if share > 0 then
                            if group.fillTypeIndex ~= nil then
                                add(group.fillTypeIndex, F.getFillTypeTitle(group.fillTypeIndex), food.perMonth * share)
                            else
                                add(nil, T("anim_demandGroup", group.title, barn.typeTitle), food.perMonth * share, group.fillTypes)
                            end
                        end
                    end
                end
            end
            if barn.straw ~= nil and barn.straw.needed then
                add(barn.straw.fillTypeIndex, F.getFillTypeTitle(barn.straw.fillTypeIndex), barn.straw.perMonth)
            end
            if barn.water ~= nil and not barn.water.automatic and barn.water.fillTypeIndex ~= nil then
                add(barn.water.fillTypeIndex, F.getFillTypeTitle(barn.water.fillTypeIndex), barn.water.perMonth)
            end
        end
        F.sortBy(list, function(d) return -d.litersPerMonth end)
        return list
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: food below 2 days (critical below half a day), water empty (no automatic water), straw empty while needed,
-- a product store above 90 % (a full milk tank stops the milk: critical), groups below 50 % health (one per building)
---------------------------------------------------------------------------------------------------------------------

FASData.registerAlertSource("animals", function()
    local alerts = {}
    for _, barn in ipairs(FASAnimals.getBarns()) do
        for _, issue in ipairs(barn.issues) do
            if issue.alert then
                table.insert(alerts, {key = issue.key, severity = issue.severity, module = "animals", tab = issue.tab,
                                      rowKey = issue.rowKey, title = issue.title, text = issue.text, icon = issue.icon or "animal"})
            end
        end
    end
    return alerts
end)
