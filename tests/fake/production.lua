-- Fake production points for the offline tests (loaded after tests/fakegame.lua), and 30 days of counted
-- production history (FOSnapshots, see the end).
-- Farm 1: a grain mill (one recipe running, one off; flour is distributed), a bakery (two recipes on, sharing the
-- throughput; bread waits for sugar), a sugar mill whose sugar storage is full. Farm 2: a sawmill that must NOT show.
-- The fields and functions are the ones scripts/data/FOProduction.lua reads (see its header for the game sources).

ProductionPoint = ProductionPoint or {}
ProductionPoint.PROD_STATUS = ProductionPoint.PROD_STATUS or {INACTIVE = 0, RUNNING = 1, MISSING_INPUTS = 2, NO_OUTPUT_SPACE = 3}
ProductionPoint.OUTPUT_MODE = ProductionPoint.OUTPUT_MODE or {KEEP = 0, DIRECT_SELL = 1, AUTO_DELIVER = 2}

local STATUS = ProductionPoint.PROD_STATUS
local MODE = ProductionPoint.OUTPUT_MODE

-- the game's two events (same new / sendEvent shape as dataS/scripts/objects/ProductionPoint*Event.lua)
local function fakeEvent(name, fields)
    local class = {}
    function class.new(...)
        local args = {...}
        local e = {eventName = name}
        for i, field in ipairs(fields) do
            e[field] = args[i]
        end
        return e
    end
    function class.sendEvent(...)
        local args = {...}
        if args[#fields + 1] == true then
            return
        end
        local e = class.new(...)
        if g_server ~= nil then
            g_server:broadcastEvent(e)
        else
            g_client:getServerConnection():sendEvent(e)
        end
    end
    return class
end
ProductionPointProductionStateEvent = ProductionPointProductionStateEvent
    or fakeEvent("ProductionPointProductionStateEvent", {"productionPoint", "productionId", "isEnabled"})
ProductionPointOutputModeEvent = ProductionPointOutputModeEvent
    or fakeEvent("ProductionPointOutputModeEvent", {"productionPoint", "outputFillTypeId", "outputMode"})

local function ft(name)
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

-- a Storage (objects/Storage.lua): fillLevels, capacities per fill type
local function newStorage(levels, capacities, owner)
    local s = {fillLevels = {}, capacities = {}, capacity = 100000, ownerFarmId = owner}
    for name, level in pairs(levels) do
        s.fillLevels[ft(name)] = level
    end
    for name, cap in pairs(capacities) do
        s.capacities[ft(name)] = cap
    end
    function s:getFillLevel(i) return self.fillLevels[i] or 0 end
    function s:getFillLevels() return self.fillLevels end
    function s:getCapacity(i) return self.capacities[i] or self.capacity end
    function s:getOwnerFarmId() return self.ownerFarmId end
    return s
end

local function newPlaceable(uid, name, owner, x, z)
    local p = {uniqueId = uid, name = name, ownerFarmId = owner, rootNode = {x = x, z = z},
               configFileName = "data/placeables/" .. uid .. ".xml"}
    function p:getName() return self.name end
    function p:getOwnerFarmId() return self.ownerFarmId end
    function p:getUniqueId() return self.uniqueId end
    return p
end

-- recipe = {id, name, inputs = {{"WHEAT", 1}}, outputs = {{"FLOUR", 1}}, cyclesPerHour, costsPerActiveHour, on, status}
local function newProductionPoint(placeable, recipes, storage, modes)
    local pp = {owningPlaceable = placeable, productions = {}, activeProductions = {}, productionsIdToObj = {},
                storage = storage, inputFillTypeIds = {}, outputFillTypeIds = {}, outputFillTypeIdsDirectSell = {},
                outputFillTypeIdsAutoDeliver = {}, sharedThroughputCapacity = true, stateChanges = {}}
    for i, r in ipairs(recipes) do
        local production = {id = r.id, index = i, name = r.name, inputs = {}, outputs = {},
            cyclesPerHour = r.cyclesPerHour, cyclesPerMinute = r.cyclesPerHour / 60, cyclesPerMonth = r.cyclesPerHour * 24,
            costsPerActiveHour = r.costsPerActiveHour, costsPerActiveMinute = r.costsPerActiveHour / 60,
            costsPerActiveMonth = r.costsPerActiveHour * 24, status = r.on and (r.status or STATUS.RUNNING) or STATUS.INACTIVE}
        for _, input in ipairs(r.inputs) do
            table.insert(production.inputs, {type = ft(input[1]), amount = input[2]})
            pp.inputFillTypeIds[ft(input[1])] = true
        end
        for _, output in ipairs(r.outputs) do
            table.insert(production.outputs, {type = ft(output[1]), amount = output[2], sellDirectly = output[3] == true})
            pp.outputFillTypeIds[ft(output[1])] = true
        end
        production.primaryProductFillType = production.outputs[1].type
        table.insert(pp.productions, production)
        pp.productionsIdToObj[production.id] = production
        if r.on then
            table.insert(pp.activeProductions, production)
        end
    end
    for name, mode in pairs(modes or {}) do
        if mode == MODE.DIRECT_SELL then
            pp.outputFillTypeIdsDirectSell[ft(name)] = true
        elseif mode == MODE.AUTO_DELIVER then
            pp.outputFillTypeIdsAutoDeliver[ft(name)] = true
        end
    end
    function pp:getName() return self.owningPlaceable:getName() end
    function pp:getOwnerFarmId() return self.owningPlaceable:getOwnerFarmId() end
    function pp:getIsProductionEnabled(id)
        for _, production in ipairs(self.activeProductions) do
            if production.id == id then
                return true
            end
        end
        return false
    end
    -- like the game: applies the change here and sends ProductionPointProductionStateEvent
    function pp:setProductionState(id, state, noEventSend)
        local production = self.productionsIdToObj[id]
        if production == nil then
            return
        end
        for i = #self.activeProductions, 1, -1 do
            if self.activeProductions[i] == production then
                table.remove(self.activeProductions, i)
            end
        end
        if state then
            table.insert(self.activeProductions, production)
            production.status = STATUS.RUNNING
        else
            production.status = STATUS.INACTIVE
        end
        table.insert(self.stateChanges, {id = id, state = state})
        ProductionPointProductionStateEvent.sendEvent(self, id, state, noEventSend)
    end
    function pp:getOutputDistributionMode(i)
        if self.outputFillTypeIdsDirectSell[i] then
            return MODE.DIRECT_SELL
        elseif self.outputFillTypeIdsAutoDeliver[i] then
            return MODE.AUTO_DELIVER
        end
        return MODE.KEEP
    end
    function pp:setOutputDistributionMode(i, mode, noEventSend)
        self.outputFillTypeIdsDirectSell[i] = nil
        self.outputFillTypeIdsAutoDeliver[i] = nil
        if mode == MODE.DIRECT_SELL then
            self.outputFillTypeIdsDirectSell[i] = true
        elseif mode == MODE.AUTO_DELIVER then
            self.outputFillTypeIdsAutoDeliver[i] = true
        end
        ProductionPointOutputModeEvent.sendEvent(self, i, mode, noEventSend)
    end
    placeable.spec_productionPoint = {productionPoint = pp}
    return pp
end

fakeProductionPoints = {}
local function add(pp)
    table.insert(fakeProductionPoints, pp)
    table.insert(g_currentMission.placeableSystem.placeables, pp.owningPlaceable)
end

-- grain mill: wheat flour runs, barley flour is off; flour goes to the bakery (distribute)
add(newProductionPoint(newPlaceable("fake_mill", "Grain Mill", 1, -200, 300), {
    {id = "wheatFlour", name = "Wheat flour", inputs = {{"WHEAT", 1}}, outputs = {{"FLOUR", 1}}, cyclesPerHour = 60,
     costsPerActiveHour = 2, on = true},
    {id = "barleyFlour", name = "Barley flour", inputs = {{"BARLEY", 1}}, outputs = {{"FLOUR", 0.9}}, cyclesPerHour = 60,
     costsPerActiveHour = 2, on = false},
}, newStorage({WHEAT = 42000, BARLEY = 0, FLOUR = 12000}, {WHEAT = 50000, BARLEY = 50000, FLOUR = 100000}),
    {FLOUR = MODE.AUTO_DELIVER}))

-- bakery: two recipes on (they share the throughput); bread waits for sugar, bread comes out as pallets
local bakery = newProductionPoint(newPlaceable("fake_bakery", "Bakery", 1, -100, 320), {
    {id = "bread", name = "Bread", inputs = {{"FLOUR", 1}, {"SUGAR", 0.2}, {"WATER", 0.5}}, outputs = {{"BREAD", 3}},
     cyclesPerHour = 40, costsPerActiveHour = 6, on = true, status = STATUS.MISSING_INPUTS},
    {id = "flatBread", name = "Flat bread", inputs = {{"FLOUR", 1}, {"WATER", 0.5}}, outputs = {{"BREAD", 1.8}},
     cyclesPerHour = 40, costsPerActiveHour = 4, on = true},
}, newStorage({FLOUR = 2500, SUGAR = 0, WATER = 8000, BREAD = 5000}, {FLOUR = 20000, SUGAR = 10000, WATER = 20000, BREAD = 30000}))
bakery.palletSpawner = {}
bakery.outputFillTypeIdsToPallets = {[ft("BREAD")] = {}}
add(bakery)

-- sugar mill: its sugar storage is full, so the recipe stops (NO_OUTPUT_SPACE)
add(newProductionPoint(newPlaceable("fake_sugarmill", "Sugar Mill", 1, 0, 340), {
    {id = "sugar", name = "Sugar", inputs = {{"SUGARBEET", 5}}, outputs = {{"SUGAR", 1}}, cyclesPerHour = 50,
     costsPerActiveHour = 5, on = true, status = STATUS.NO_OUTPUT_SPACE},
}, newStorage({SUGARBEET = 80000, SUGAR = 20000}, {SUGARBEET = 200000, SUGAR = 20000})))

-- farm 2's sawmill: must not show anywhere
add(newProductionPoint(newPlaceable("fake_sawmill2", "Neighbour Sawmill", 2, 500, 500), {
    {id = "boards", name = "Boards", inputs = {{"WOODCHIPS", 2}}, outputs = {{"BOARDS", 1}}, cyclesPerHour = 30,
     costsPerActiveHour = 3, on = true},
}, newStorage({WOODCHIPS = 5000, BOARDS = 900}, {WOODCHIPS = 50000, BOARDS = 50000})))

-- the game's manager (misc/ProductionChainManager.lua:237)
g_currentMission.productionChainManager = g_currentMission.productionChainManager or {}
g_currentMission.productionChainManager.productionPoints = fakeProductionPoints
function g_currentMission.productionChainManager:getProductionPointsForFarmId(farmId)
    local list = {}
    for _, pp in ipairs(fakeProductionPoints) do
        if pp:getOwnerFarmId() == farmId then
            table.insert(list, pp)
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- 30 days of production counts (FOSnapshots), made with the real counter and sampler: each past day is counted in four
-- quarters with the recipes' status of that quarter (the bread waits for sugar on most days, the mill ran out of wheat
-- now and then, the sugar mill's store was full only lately). Runs once the mod has loaded; uses fakeSnapshotDay from tests/fake/animals.lua.
---------------------------------------------------------------------------------------------------------------------

local function seedProductionHistory()
    if FOSnapshots == nil or FOServerLog == nil or fakeSnapshotDay == nil or #FOServerLog.get(FOSnapshots.PRODUCTION, 1) > 0 then
        return
    end
    local saved = {}
    for _, pp in ipairs(fakeProductionPoints) do
        for _, production in ipairs(pp.productions) do
            saved[production] = production.status
        end
    end
    local bread = bakery.productionsIdToObj["bread"]
    local sugar = fakeProductionPoints[3].productionsIdToObj["sugar"]
    local flour = fakeProductionPoints[1].productionsIdToObj["wheatFlour"]
    local today = g_currentMission.environment.currentMonotonicDay
    local n = FAKE_HISTORY_DAYS or 30
    for k = 1, n do
        local day = today - n - 1 + k
        local back = n - k
        local restore = fakeSnapshotDay(day)
        FOSnapshots.acc = {}
        for quarter = 0, 3 do
            bread.status = ((back * 7 + quarter * 3) % 5 < 2) and STATUS.RUNNING or STATUS.MISSING_INPUTS
            sugar.status = ((back < 6 and quarter >= 2) or (back % 9 == 4 and quarter == 1)) and STATUS.NO_OUTPUT_SPACE or STATUS.RUNNING
            flour.status = (back % 7 == 3 and quarter <= 1) and STATUS.MISSING_INPUTS or STATUS.RUNNING
            FOData.invalidate()
            FOSnapshots.count((day - 1) * 1440 + quarter * 360, 360)
        end
        local entry = FOSnapshots.sampleProduction(1)
        if entry ~= nil then
            entry.day = day
            FOServerLog.append(FOSnapshots.PRODUCTION, 1, entry)
        end
        restore()
    end
    FOSnapshots.acc = {}
    for production, status in pairs(saved) do
        production.status = status
    end
    FOData.invalidate()
end

local oldLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    seedProductionHistory()
    if oldLoadFinished ~= nil then
        return oldLoadFinished(...)
    end
end
