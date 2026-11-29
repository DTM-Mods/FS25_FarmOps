-- Fake animals for the offline tests (loaded after tests/fakegame.lua): the animal system (types, subtypes with their
-- food/water/straw/product curves, visuals), the animal food system (with a TMR recipe), the game's period change
-- (births) and five husbandries, plus 30 days of snapshot history (FOSnapshots, see the end):
--   farm 1  Cow Barn        low on food (warning), milk tank 95 % full, one sick group, heifers too young to breed
--   farm 1  Chicken Coop    everything fine, eggs on pallets
--   farm 1  Pig Barn        sows close to giving birth (more young than free places), water empty, no straw, no manure heap
--   farm 1  Sheep Pasture   automatic water, wool pallets almost full
--   farm 2  Neighbour Barn  an empty trough: must NOT show (and must not alert)
-- The husbandries' rates (litersPerHour) are worked out from the animals like the game does (onHusbandryAnimalsUpdate).

AnimalType = AnimalType or {COW = 1, PIG = 2, SHEEP = 3, HORSE = 4, CHICKEN = 5}
AnimalFoodSystem = AnimalFoodSystem or {FOOD_CONSUME_TYPE_SERIAL = 1, FOOD_CONSUME_TYPE_PARALLEL = 2}

local function ft(name)
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

-- the animals' own fill types (the shop and the trailers name animals by them)
local function addAnimalFillType(name, title)
    local index = #fillTypes + 1
    fillTypes[index] = {index = index, name = name, title = title, pricePerLiter = 0,
                        hudOverlayFilename = "hud/fillTypes/" .. string.lower(name) .. ".dds", massPerLiter = 0.5}
    return index
end

-- a curve by age in months, linear between the points
local function curve(points)
    local c = {points = points}
    function c:get(age)
        local p = self.points
        if age <= p[1][1] then
            return p[1][2]
        end
        for i = 2, #p do
            if age <= p[i][1] then
                local a, b = p[i - 1], p[i]
                return a[2] + (b[2] - a[2]) * (age - a[1]) / (b[1] - a[1])
            end
        end
        return p[#p][2]
    end
    return c
end

---------------------------------------------------------------------------------------------------------------------
-- animal system
---------------------------------------------------------------------------------------------------------------------

local types = {
    {typeIndex = 1, name = "COW", subTypes = {}},
    {typeIndex = 2, name = "PIG", subTypes = {}},
    {typeIndex = 3, name = "SHEEP", subTypes = {}},
    {typeIndex = 4, name = "HORSE", subTypes = {}},
    {typeIndex = 5, name = "CHICKEN", subTypes = {}},
}
local subTypes = {}

local function addSubType(def)
    def.subTypeIndex = #subTypes + 1
    def.fillTypeIndex = addAnimalFillType(def.name, def.title)
    def.title = nil
    subTypes[def.subTypeIndex] = def
    table.insert(types[def.typeIndex].subTypes, def.subTypeIndex)
    return def.subTypeIndex
end

local HOLSTEIN = addSubType({name = "COW_HOLSTEIN", title = "Holstein", typeIndex = 1, price = 2500,
    supportsReproduction = true, reproductionMinAgeMonth = 18, reproductionDurationMonth = 10, reproductionMinHealth = 0.75,
    input = {food = curve({{0, 40}, {12, 120}}), water = curve({{0, 20}, {12, 60}}), straw = curve({{0, 10}, {12, 30}})},
    output = {milk = {fillType = ft("MILK"), curve = curve({{0, 0}, {17, 0}, {18, 90}})},
              manure = curve({{0, 15}, {12, 40}}), liquidManure = curve({{0, 20}, {12, 60}})}})
local LANDRACE = addSubType({name = "PIG_LANDRACE", title = "Landrace", typeIndex = 2, price = 400,
    supportsReproduction = true, reproductionMinAgeMonth = 6, reproductionDurationMonth = 4, reproductionMinHealth = 0.6,
    input = {food = curve({{0, 10}, {6, 40}}), water = curve({{0, 10}, {6, 25}}), straw = curve({{0, 3}, {6, 8}})},
    output = {manure = curve({{0, 5}, {6, 15}}), liquidManure = curve({{0, 10}, {6, 30}})}})
local MERINO = addSubType({name = "SHEEP_MERINO", title = "Merino", typeIndex = 3, price = 350,
    supportsReproduction = true, reproductionMinAgeMonth = 8, reproductionDurationMonth = 5, reproductionMinHealth = 0.75,
    input = {food = curve({{0, 8}, {8, 25}}), water = curve({{0, 5}, {8, 15}})},
    output = {pallets = {fillType = ft("WOOL"), curve = curve({{0, 0}, {11, 0}, {12, 3}})}}})
local HEN = addSubType({name = "CHICKEN", title = "Hen", typeIndex = 5, price = 15,
    supportsReproduction = true, reproductionMinAgeMonth = 6, reproductionDurationMonth = 1, reproductionMinHealth = 0.75,
    input = {food = curve({{0, 0.5}, {6, 1.5}})},
    output = {pallets = {fillType = ft("EGG"), curve = curve({{0, 0}, {5, 0}, {6, 0.8}})}}})
addSubType({name = "HORSE_GRAY", title = "Gray", typeIndex = 4, price = 5000, supportsReproduction = false,
    input = {food = curve({{0, 60}}), water = curve({{0, 40}}), straw = curve({{0, 20}})}, output = {manure = curve({{0, 25}})}})

local animalSystem = {types = types, subTypes = subTypes}
function animalSystem:getSubTypeByIndex(index) return subTypes[index] end
function animalSystem:getTypeByIndex(index) return types[index] end
function animalSystem:getTypeByName(name)
    for _, t in ipairs(types) do
        if t.name == name then return t end
    end
end
function animalSystem:getTypeIndexByName(name)
    local t = self:getTypeByName(name)
    return t ~= nil and t.typeIndex or nil
end
function animalSystem:getVisualByAge(subTypeIndex, age)
    local subType = subTypes[subTypeIndex]
    local young = age < (subType.reproductionMinAgeMonth or 12)
    local name = g_fillTypeManager:getFillTypeByIndex(subType.fillTypeIndex).title .. (young and " (young)" or "")
    return {store = {name = name, imageFilename = "animals/" .. string.lower(subType.name) .. (young and "_young" or "") .. ".dds",
                     description = ""}}
end
g_currentMission.animalSystem = animalSystem

---------------------------------------------------------------------------------------------------------------------
-- animal food system
---------------------------------------------------------------------------------------------------------------------

local SERIAL, PARALLEL = AnimalFoodSystem.FOOD_CONSUME_TYPE_SERIAL, AnimalFoodSystem.FOOD_CONSUME_TYPE_PARALLEL
local foods = {
    [1] = {consumptionType = SERIAL, groups = {
        {title = "Total mixed ration", productionWeight = 1.0, eatWeight = 1, fillTypes = {ft("FORAGE")}},
        {title = "Hay and silage", productionWeight = 0.8, eatWeight = 1, fillTypes = {ft("HAY"), ft("SILAGE")}},
        {title = "Grass", productionWeight = 0.4, eatWeight = 1, fillTypes = {ft("GRASS")}}}},
    [2] = {consumptionType = PARALLEL, groups = {
        {title = "Base feed", productionWeight = 0.5, eatWeight = 0.5, fillTypes = {ft("MAIZE")}},
        {title = "Grain", productionWeight = 0.25, eatWeight = 0.25, fillTypes = {ft("WHEAT"), ft("BARLEY")}},
        {title = "Protein", productionWeight = 0.2, eatWeight = 0.2, fillTypes = {ft("SOYBEAN"), ft("CANOLA")}},
        {title = "Root crops", productionWeight = 0.05, eatWeight = 0.05, fillTypes = {ft("SUGARBEET")}}}},
    [3] = {consumptionType = SERIAL, groups = {
        {title = "Grass", productionWeight = 1.0, eatWeight = 1, fillTypes = {ft("GRASS")}},
        {title = "Hay", productionWeight = 0.8, eatWeight = 1, fillTypes = {ft("HAY")}}}},
    [4] = {consumptionType = SERIAL, groups = {
        {title = "Hay", productionWeight = 1.0, eatWeight = 1, fillTypes = {ft("HAY")}}}},
    [5] = {consumptionType = SERIAL, groups = {
        {title = "Grain", productionWeight = 1.0, eatWeight = 1, fillTypes = {ft("WHEAT"), ft("BARLEY"), ft("SOYBEAN")}}}},
}
local animalFoodSystem = {foods = foods}
function animalFoodSystem:getAnimalFood(typeIndex) return foods[typeIndex] end
-- the mixer wagon recipe of the total mixed ration (MixerWagon.lua:147: ingredients with min / max share 0..1)
local recipes = {[ft("FORAGE")] = {fillType = ft("FORAGE"), ingredients = {
    {name = "hay", minPercentage = 0.2, maxPercentage = 0.4, ratio = 0.3, fillTypes = {ft("HAY")}},
    {name = "silage", minPercentage = 0.4, maxPercentage = 0.6, ratio = 0.5, fillTypes = {ft("SILAGE")}},
    {name = "straw", minPercentage = 0.1, maxPercentage = 0.3, ratio = 0.2, fillTypes = {ft("STRAW")}}}}}
function animalFoodSystem:getRecipeByFillTypeIndex(fillTypeIndex) return recipes[fillTypeIndex] end
function animalFoodSystem:getMixtureByFillType(fillTypeIndex) return nil end
g_currentMission.animalFoodSystem = animalFoodSystem

---------------------------------------------------------------------------------------------------------------------
-- clusters and husbandries
---------------------------------------------------------------------------------------------------------------------

local nextClusterId = 1
local function newCluster(subTypeIndex, numAnimals, age, health, reproduction)
    local c = {id = nextClusterId, subTypeIndex = subTypeIndex, numAnimals = numAnimals, age = age, health = health,
               reproduction = reproduction or 0}
    nextClusterId = nextClusterId + 1
    function c:getAge() return self.age end
    function c:getNumAnimals() return self.numAnimals end
    function c:getSubTypeIndex() return self.subTypeIndex end
    function c:getSellPrice()
        local subType = subTypes[self.subTypeIndex]
        return subType.price * math.min(1, 0.3 + self.age / 24) * (0.5 + self.health / 200)
    end
    function c:getCanReproduce()
        local s = subTypes[self.subTypeIndex]
        return s.supportsReproduction and self.age >= s.reproductionMinAgeMonth and self.health / 100 >= s.reproductionMinHealth
    end
    return c
end

-- the game's cluster factory (the births in onPeriodChanged come from here)
function animalSystem:createClusterFromSubTypeIndex(subTypeIndex)
    return newCluster(subTypeIndex, 0, 0, 100, 0)
end

-- the game's period change of a husbandry (PlaceableHusbandryAnimals.lua:611-645, shortened): a group whose
-- reproduction is done has one young per animal, as far as there are free places; the young wait in pendingClusters
PlaceableHusbandryAnimals = PlaceableHusbandryAnimals or {}
function PlaceableHusbandryAnimals.onPeriodChanged(self)
    if not self.isServer then
        return
    end
    local free = math.max(self:getMaxNumOfAnimals() - self:getNumOfAnimals(), 0)
    for _, cluster in ipairs(self:getClusters()) do
        if cluster:getCanReproduce() and cluster.reproduction >= 100 then
            local young = math.min(cluster.numAnimals, free)
            if young > 0 then
                local born = g_currentMission.animalSystem:createClusterFromSubTypeIndex(cluster.subTypeIndex)
                born.numAnimals = young
                free = free - young
                self.pendingClusters = self.pendingClusters or {}
                table.insert(self.pendingClusters, born)
            end
            cluster.reproduction = 0
        end
    end
end

-- the game's onHusbandryAnimalsUpdate: liters a day of every animal / 24
local function updateRates(p)
    local food, water, straw, manure, slurry = 0, 0, 0, 0, 0
    local milk, pallets = {}, {}
    for _, c in ipairs(p.clusters) do
        local s = subTypes[c.subTypeIndex]
        local n = c.numAnimals
        food = food + (s.input.food ~= nil and s.input.food:get(c.age) * n or 0)
        water = water + (s.input.water ~= nil and s.input.water:get(c.age) * n or 0)
        straw = straw + (s.input.straw ~= nil and s.input.straw:get(c.age) * n or 0)
        manure = manure + (s.output.manure ~= nil and s.output.manure:get(c.age) * n or 0)
        slurry = slurry + (s.output.liquidManure ~= nil and s.output.liquidManure:get(c.age) * n or 0)
        for kind, list in pairs({milk = milk, pallets = pallets}) do
            local def = s.output[kind]
            if def ~= nil then
                list[def.fillType] = (list[def.fillType] or 0) + def.curve:get(c.age) * n
            end
        end
    end
    p.spec_husbandryFood.litersPerHour = food / 24
    if p.spec_husbandryWater ~= nil then p.spec_husbandryWater.litersPerHour = water / 24 end
    if p.spec_husbandryStraw ~= nil then
        p.spec_husbandryStraw.inputLitersPerHour = straw / 24
        p.spec_husbandryStraw.outputLitersPerHour = manure / 24
    end
    if p.spec_husbandryLiquidManure ~= nil then p.spec_husbandryLiquidManure.litersPerHour = slurry / 24 end
    for kind, list in pairs({spec_husbandryMilk = milk, spec_husbandryPallets = pallets}) do
        local spec = p[kind]
        if spec ~= nil then
            spec.activeFillTypes = {}
            for fillType, perDay in pairs(list) do
                spec.litersPerHour[fillType] = perDay / 24
                table.insert(spec.activeFillTypes, fillType)
            end
        end
    end
end

local nextUniqueId = 1
-- def = {name, farmId, typeIndex, capacity, clusters, food = {[fillTypeName] = liters}, foodCapacity, water = {level, capacity}
--        or "auto", straw, manure, slurry, milk = {level, capacity}, pallets = {[fillTypeName] = {level, capacity}},
--        productivity = {global, factor}, x, z}
local function newHusbandry(def)
    local p = {isServer = true, isClient = true, ownerFarmId = def.farmId, nameCustom = def.name, rootNode = {x = def.x, z = def.z},
               configFileName = "data/placeables/" .. string.lower(def.name:gsub(" ", "")) .. ".xml", clusters = def.clusters,
               uniqueId = string.format("husbandry%03d", nextUniqueId), store = {}}
    nextUniqueId = nextUniqueId + 1
    p.storeItem = g_storeManager:getItemByXMLFilename(p.configFileName)
    function p:getOwnerFarmId() return self.ownerFarmId end
    function p:getName() return self.nameCustom end
    function p:getUniqueId() return self.uniqueId end

    -- storage of the husbandry (water, straw, milk, manure, slurry), as the unloading station sees it
    local function store(name, level, capacity)
        if name ~= nil then
            p.store[ft(name)] = {level = level or 0, capacity = capacity or 0}
        end
    end
    function p:getHusbandryFillLevel(fillTypeIndex)
        local s = self.store[fillTypeIndex]
        return s ~= nil and s.level or 0
    end
    function p:getHusbandryCapacity(fillTypeIndex)
        local s = self.store[fillTypeIndex]
        return s ~= nil and s.capacity or 0
    end
    local storage = {}
    function storage:getFillLevels()
        local levels = {}
        for fillTypeIndex, s in pairs(p.store) do levels[fillTypeIndex] = s.level end
        return levels
    end
    function storage:getFillLevel(fillTypeIndex) return p:getHusbandryFillLevel(fillTypeIndex) end
    function storage:getCapacity(fillTypeIndex) return p:getHusbandryCapacity(fillTypeIndex) end
    function storage:getIsFillTypeSupported(fillTypeIndex) return p.store[fillTypeIndex] ~= nil end

    local prod = def.productivity or {1, 1}
    p.spec_husbandry = {globalProductionFactor = prod[1], productionFactor = prod[2], storage = storage}
    function p:getGlobalProductionFactor() return self.spec_husbandry.globalProductionFactor end
    function p:getProductionFactor() return self.spec_husbandry.productionFactor end

    local animalType = types[def.typeIndex]
    p.spec_husbandryAnimals = {animalType = animalType, animalTypeIndex = def.typeIndex, maxNumAnimals = def.capacity,
                               baseMaxNumAnimals = def.capacity, clusterSystem = {getClusters = function() return p.clusters end}}
    function p:getAnimalTypeIndex() return self.spec_husbandryAnimals.animalTypeIndex end
    function p:getClusters() return self.clusters end
    function p:getMaxNumOfAnimals() return self.spec_husbandryAnimals.maxNumAnimals end
    function p:getNumOfAnimals()
        local n = 0
        for _, c in ipairs(self.clusters) do n = n + c.numAnimals end
        return n
    end

    local fillLevels = {}
    for _, group in ipairs(foods[def.typeIndex].groups) do
        for _, fillTypeIndex in ipairs(group.fillTypes) do fillLevels[fillTypeIndex] = 0 end
    end
    for name, liters in pairs(def.food or {}) do fillLevels[ft(name)] = liters end
    p.spec_husbandryFood = {capacity = def.foodCapacity, fillLevels = fillLevels, litersPerHour = 0}
    function p:getTotalFood()
        local sum = 0
        for _, v in pairs(self.spec_husbandryFood.fillLevels) do sum = sum + v end
        return sum
    end
    function p:getFoodCapacity() return self.spec_husbandryFood.capacity end
    function p:getFoodInfos()
        local infos = {}
        for _, group in ipairs(foods[def.typeIndex].groups) do
            local level = 0
            for _, fillTypeIndex in ipairs(group.fillTypes) do level = level + (self.spec_husbandryFood.fillLevels[fillTypeIndex] or 0) end
            table.insert(infos, {title = string.format("%s (%d%%)", group.title, group.productionWeight * 100), value = level,
                                 capacity = def.foodCapacity, ratio = level / def.foodCapacity})
        end
        return infos
    end

    if def.water == "auto" then
        p.spec_husbandryWater = {automaticWaterSupply = true, fillType = ft("WATER"), litersPerHour = 0}
    elseif def.water ~= nil then
        p.spec_husbandryWater = {automaticWaterSupply = false, fillType = ft("WATER"), litersPerHour = 0}
        store("WATER", def.water[1], def.water[2])
    end
    if def.straw ~= nil then
        p.spec_husbandryStraw = {inputFillType = ft("STRAW"), outputFillType = ft("MANURE"), inputLitersPerHour = 0,
                                 outputLitersPerHour = 0, isManureActive = true, manureFactor = 1}
        store("STRAW", def.straw[1], def.straw[2])
        if def.manure ~= nil then
            store("MANURE", def.manure[1], def.manure[2])
        end
    end
    if def.slurry ~= nil then
        p.spec_husbandryLiquidManure = {fillType = ft("LIQUIDMANURE"), litersPerHour = 0}
        store("LIQUIDMANURE", def.slurry[1], def.slurry[2])
    end
    if def.milk ~= nil then
        p.spec_husbandryMilk = {hasMilkProduction = true, fillTypes = {ft("MILK")}, activeFillTypes = {}, litersPerHour = {[ft("MILK")] = 0}}
        store("MILK", def.milk[1], def.milk[2])
    end
    if def.pallets ~= nil then
        local spec = {fillTypes = {}, activeFillTypes = {}, litersPerHour = {}, fillLevels = {}, capacities = {},
                      fillLevelsSent = {}, capacitiesSent = {}, palletLimitReached = false}
        for name, v in pairs(def.pallets) do
            local index = ft(name)
            table.insert(spec.fillTypes, index)
            spec.litersPerHour[index] = 0
            spec.fillLevels[index], spec.capacities[index] = v[1], v[2]
            spec.fillLevelsSent[index], spec.capacitiesSent[index] = v[1], v[2]
        end
        p.spec_husbandryPallets = spec
    end
    updateRates(p)

    -- the game's condition list (PlaceableHusbandryAnimals / Water / Straw / Milk / Pallets / LiquidManure)
    function p:getConditionInfos()
        local infos = {}
        local function info(title, value, capacity, inverted, missingText)
            local i = {title = title, value = value, ratio = capacity > 0 and math.min(value / capacity, 1) or (inverted and 1 or 0),
                       invertedBar = inverted}
            if capacity <= 0 and missingText ~= nil then
                i.disabled = true
                i.title = string.format("%s (%s)", title, missingText)
            end
            table.insert(infos, i)
        end
        local typeIndex = self:getAnimalTypeIndex()
        if typeIndex ~= AnimalType.HORSE and typeIndex ~= AnimalType.PIG then
            local productivity = self:getGlobalProductionFactor() * self:getProductionFactor()
            table.insert(infos, {title = "Productivity", value = productivity, ratio = productivity,
                                 valueText = string.format("%d %%", productivity * 100)})
        end
        local water = self.spec_husbandryWater
        if water ~= nil and not water.automaticWaterSupply then
            info("Water", self:getHusbandryFillLevel(water.fillType), self:getHusbandryCapacity(water.fillType), false)
        end
        local straw = self.spec_husbandryStraw
        if straw ~= nil then
            info("Straw", self:getHusbandryFillLevel(straw.inputFillType), self:getHusbandryCapacity(straw.inputFillType), false)
            info("Manure", self:getHusbandryFillLevel(straw.outputFillType), self:getHusbandryCapacity(straw.outputFillType), true,
                 "missing manure heap")
        end
        local milk = self.spec_husbandryMilk
        if milk ~= nil then
            for _, fillTypeIndex in ipairs(milk.activeFillTypes) do
                info("Milk", self:getHusbandryFillLevel(fillTypeIndex), self:getHusbandryCapacity(fillTypeIndex), true)
            end
        end
        local pallets = self.spec_husbandryPallets
        if pallets ~= nil then
            for _, fillTypeIndex in ipairs(pallets.activeFillTypes) do
                info(g_fillTypeManager:getFillTypeByIndex(fillTypeIndex).title, pallets.fillLevels[fillTypeIndex],
                     pallets.capacities[fillTypeIndex], true)
            end
        end
        local slurry = self.spec_husbandryLiquidManure
        if slurry ~= nil then
            info("Slurry", self:getHusbandryFillLevel(slurry.fillType), self:getHusbandryCapacity(slurry.fillType), true,
                 "missing slurry tank")
        end
        return infos
    end

    table.insert(g_currentMission.placeableSystem.placeables, p)
    return p
end

-- farm 1: a big cow barn, short of food (about 1.2 days), milk tank 95 % full, one sick group, heifers
local cowBarn = newHusbandry({name = "Cow Barn", farmId = 1, typeIndex = AnimalType.COW, capacity = 80, x = 200, z = 300,
    clusters = {newCluster(HOLSTEIN, 45, 40, 92, 60), newCluster(HOLSTEIN, 12, 10, 88, 0), newCluster(HOLSTEIN, 6, 30, 45, 20)},
    food = {FORAGE = 6200, HAY = 1800, SILAGE = 900, GRASS = 0}, foodCapacity = 60000,
    water = {8000, 20000}, straw = {5000, 12000}, manure = {12000, 50000}, slurry = {60000, 200000}, milk = {28500, 30000},
    productivity = {0.85, 0.9}})

-- farm 1: a chicken coop where everything is fine
local chickenCoop = newHusbandry({name = "Chicken Coop", farmId = 1, typeIndex = AnimalType.CHICKEN, capacity = 300, x = 260, z = 340,
    clusters = {newCluster(HEN, 180, 14, 98, 30), newCluster(HEN, 20, 2, 95, 0)},
    food = {WHEAT = 600, BARLEY = 300}, foodCapacity = 1000, pallets = {EGG = {400, 2000}}, productivity = {0.95, 1}})

-- farm 1: a pig barn: sows give birth next month (30 young, only 20 free places), water empty, no straw, no manure heap
local pigBarn = newHusbandry({name = "Pig Barn", farmId = 1, typeIndex = AnimalType.PIG, capacity = 90, x = 320, z = 280,
    clusters = {newCluster(LANDRACE, 30, 20, 85, 80), newCluster(LANDRACE, 40, 2, 90, 0)},
    food = {MAIZE = 6000, WHEAT = 3000, SOYBEAN = 2400, SUGARBEET = 600}, foodCapacity = 20000,
    water = {0, 10000}, straw = {0, 6000}, slurry = {30000, 40000}, productivity = {0.7, 0.8}})

-- farm 1: sheep with automatic water; the wool pallets are almost full
local sheepPasture = newHusbandry({name = "Sheep Pasture", farmId = 1, typeIndex = AnimalType.SHEEP, capacity = 40, x = 150, z = 380,
    clusters = {newCluster(MERINO, 25, 24, 80, 10), newCluster(MERINO, 10, 4, 85, 0)},
    food = {GRASS = 3000, HAY = 1000}, foodCapacity = 8000, water = "auto", pallets = {WOOL = {950, 1000}},
    productivity = {0.75, 1}})

-- farm 2: the neighbour's barn with an empty trough (not ours: must not show)
newHusbandry({name = "Neighbour Barn", farmId = 2, typeIndex = AnimalType.COW, capacity = 40, x = 600, z = -200,
    clusters = {newCluster(HOLSTEIN, 20, 30, 70, 0)}, food = {}, foodCapacity = 20000, water = {0, 10000},
    milk = {0, 10000}, productivity = {0.5, 0}})

---------------------------------------------------------------------------------------------------------------------
-- 30 days of snapshots (FOSnapshots), made with the real daily sampler: the fake animals are set to each past day,
-- sampled and put back. The breeding groups give birth through the game's period change (counted by FOSnapshots).
-- Runs once the mod has loaded (Mission00.loadMission00Finished, like the economy fake).
---------------------------------------------------------------------------------------------------------------------

FAKE_HISTORY_DAYS = 30

-- sets the environment to an earlier monotonic day (00:00) and returns a function that puts it back
function fakeSnapshotDay(day)
    local env = g_currentMission.environment
    local saved = {env.currentMonotonicDay, env.currentPeriod, env.currentDayInPeriod, env.currentYear, env.dayTime}
    local index0 = (saved[3] - 1) - (saved[1] - day)
    local offset = math.floor(index0 / env.daysPerPeriod)
    env.currentMonotonicDay = day
    env.currentPeriod = ((saved[2] - 1 + offset) % 12) + 1
    env.currentDayInPeriod = index0 % env.daysPerPeriod + 1
    env.currentYear = saved[4] + math.floor((saved[2] - 1 + offset) / 12)
    env.dayTime = 0
    FOData.invalidate()
    return function()
        env.currentMonotonicDay, env.currentPeriod, env.currentDayInPeriod, env.currentYear, env.dayTime = unpack(saved)
        FOData.invalidate()
    end
end

local function seedAnimalHistory()
    if FOSnapshots == nil or FOServerLog == nil or #FOServerLog.get(FOSnapshots.ANIMALS, 1) > 0 then
        return
    end
    local barns = {cowBarn, chickenCoop, pigBarn, sheepPasture}
    local saved = {}
    for _, p in ipairs(barns) do
        local s = {clusters = {}, food = {}}
        for i, c in ipairs(p.clusters) do
            s.clusters[i] = {c.numAnimals, c.health, c.reproduction}
        end
        for fillTypeIndex, liters in pairs(p.spec_husbandryFood.fillLevels) do
            s.food[fillTypeIndex] = liters
        end
        saved[p] = s
    end
    local today = g_currentMission.environment.currentMonotonicDay
    local n = FAKE_HISTORY_DAYS
    for k = 1, n do
        local day = today - n - 1 + k
        local back = n - k
        local restore = fakeSnapshotDay(day)
        for _, p in ipairs(barns) do
            local s = saved[p]
            for i, c in ipairs(p.clusters) do
                local base = s.clusters[i]
                -- the herds grew over the month; a few more animals were kept for a while and then sold
                c.numAnimals = math.max(1, base[1] - math.floor(back / 5) + ((back >= 12 and back <= 16) and 3 or 0))
                c.health = math.max(10, math.min(100, base[2] + (back % 7) - 3 + (base[2] < 50 and back or 0)))
            end
            for fillTypeIndex, liters in pairs(s.food) do
                p.spec_husbandryFood.fillLevels[fillTypeIndex] = liters * (0.6 + 0.4 * ((back * 3) % 5) / 4)
            end
            updateRates(p)
            -- the start of a month: the breeding groups give birth (the game's own period change)
            if g_currentMission.environment.currentDayInPeriod == 1 and back % 12 == 0 and (p == cowBarn or p == pigBarn) then
                for _, c in ipairs(p.clusters) do
                    if c:getCanReproduce() then
                        c.reproduction = 100
                    end
                end
                PlaceableHusbandryAnimals.onPeriodChanged(p)
                p.pendingClusters = nil
            end
        end
        local entry = FOSnapshots.sampleAnimals(1)
        if entry ~= nil then
            entry.day = day
            FOServerLog.append(FOSnapshots.ANIMALS, 1, entry)
        end
        restore()
    end
    for _, p in ipairs(barns) do
        local s = saved[p]
        for i, c in ipairs(p.clusters) do
            c.numAnimals, c.health, c.reproduction = s.clusters[i][1], s.clusters[i][2], s.clusters[i][3]
        end
        for fillTypeIndex, liters in pairs(s.food) do
            p.spec_husbandryFood.fillLevels[fillTypeIndex] = liters
        end
        updateRates(p)
    end
    FOData.invalidate()
end

local oldLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    seedAnimalHistory()
    if oldLoadFinished ~= nil then
        return oldLoadFinished(...)
    end
end
