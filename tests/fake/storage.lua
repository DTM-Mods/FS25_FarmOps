-- Fake storage places, bunker silos, pallets and bales for the offline tests (loaded after tests/fakegame.lua).
-- Farm 1: a grain silo almost full (96 %), a small silo, a silo extension, a shared map silo with one storage per farm,
-- an animal building's storage, an object storage (bales and pallets put away), three bunker silos (one fermented and
-- ready, one fermenting, one filling), pallets, a big bag and bales (some fermenting, one hidden inside a storage).
-- Farm 2: a silo, a pallet and a bale that must NOT show. Liquids: a diesel tank, IBC pallets; 30 days of snapshot
-- history (FOSnapshots, see the end).
-- The fields and functions are the ones scripts/data/FOStorage.lua reads (see its header for the game sources).

local function ft(name)
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

-- chaff for the bunker silos, liquid fertilizer and herbicide for the tanks (the shared fake has none of them)
for _, def in ipairs({{"CHAFF", "Chaff", 0.3}, {"LIQUIDFERTILIZER", "Liquid Fertilizer", 1.6}, {"HERBICIDE", "Herbicide", 1.9}}) do
    if g_fillTypeManager:getFillTypeByName(def[1]) == nil then
        table.insert(fillTypes, {index = #fillTypes + 1, name = def[1], title = def[2], pricePerLiter = def[3],
                                 hudOverlayFilename = "hud/fillTypes/" .. string.lower(def[1]) .. ".dds", massPerLiter = 0.001})
    end
end

BunkerSilo = BunkerSilo or {}
BunkerSilo.STATE_FILL = BunkerSilo.STATE_FILL or 0
BunkerSilo.STATE_CLOSED = BunkerSilo.STATE_CLOSED or 1
BunkerSilo.STATE_FERMENTED = BunkerSilo.STATE_FERMENTED or 2
BunkerSilo.STATE_DRAIN = BunkerSilo.STATE_DRAIN or 3

Bale = Bale or {}
VehiclePropertyState = VehiclePropertyState or {OWNED = 1, LEASED = 2, MISSION = 4, SHOP_CONFIG = 5}

-- a Storage (objects/Storage.lua); capacities = nil for one shared capacity
local function newStorage(levels, capacities, capacity, owner)
    local s = {fillLevels = {}, capacities = {}, capacity = capacity or 100000, ownerFarmId = owner}
    for name, level in pairs(levels) do
        s.fillLevels[ft(name)] = level
    end
    for name, cap in pairs(capacities or {}) do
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
    table.insert(g_currentMission.placeableSystem.placeables, p)
    return p
end

-- silos (PlaceableSilo: spec_silo.storages, one shared capacity)
newPlaceable("fake_silo1", "Grain Silo", 1, -400, 200).spec_silo = {storages = {
    newStorage({WHEAT = 120000, BARLEY = 52000, CANOLA = 20000, MAIZE = 0}, nil, 200000, 1)}}
newPlaceable("fake_silo2", "Small Silo", 1, -380, 240).spec_silo = {storages = {
    newStorage({MAIZE = 15000, SOYBEAN = 5000, WHEAT = 0}, nil, 50000, 1)}}
-- a map silo shared by all farms: one storage per farm (storage.ownerFarmId)
newPlaceable("fake_mapsilo", "Village Silo", 0, 100, 600).spec_silo = {storagePerFarm = true, storages = {
    newStorage({FERTILIZER = 3000, LIME = 0}, nil, 40000, 1), newStorage({FERTILIZER = 0, LIME = 9000}, nil, 40000, 2)}}
-- farm 2's silo: must not show
newPlaceable("fake_silo_farm2", "Neighbour Silo", 2, 600, 400).spec_silo = {storages = {
    newStorage({WHEAT = 99999}, nil, 150000, 2)}}

-- a silo extension (PlaceableSiloExtension: spec_siloExtension.storage)
newPlaceable("fake_ext1", "Silo Extension", 1, -420, 220).spec_siloExtension = {
    storage = newStorage({WHEAT = 30000, BARLEY = 10000}, nil, 100000, 1)}

-- an animal building's storage (PlaceableHusbandry: spec_husbandry.storage, capacities per fill type)
newPlaceable("fake_dairy", "Dairy Barn", 1, -300, 400).spec_husbandry = {
    storage = newStorage({MILK = 18000, LIQUIDMANURE = 300000, MANURE = 12000},
                         {MILK = 30000, LIQUIDMANURE = 800000, MANURE = 100000}, nil, 1)}

-- an object storage with bales and pallets put away (PlaceableObjectStorage: spec_objectStorage)
newPlaceable("fake_shed", "Bale Shed", 1, -250, 450).spec_objectStorage = {capacity = 250, numStoredObjects = 16, objectInfos = {
    {numObjects = 12, objects = {{baleAttributes = {fillType = ft("HAY"), fillLevel = 4000}}}},
    {numObjects = 4, objects = {{palletAttributes = {fillType = ft("WOOL"), fillLevel = 1000}}}},
}}

-- bunker silos (PlaceableBunkerSilo: spec_bunkerSilo.bunkerSilo)
local function newBunker(uid, name, state, level, compacted, fermented)
    newPlaceable(uid, name, 1, -500, 300).spec_bunkerSilo = {bunkerSilo = {state = state, fillLevel = level,
        compactedPercent = compacted, fermentingPercent = fermented, inputFillType = ft("CHAFF"), outputFillType = ft("SILAGE")}}
end
newBunker("fake_bunker1", "Bunker Silo North", BunkerSilo.STATE_FERMENTED, 180000, 100, 1)
newBunker("fake_bunker2", "Bunker Silo East", BunkerSilo.STATE_CLOSED, 150000, 100, 0.4)
newBunker("fake_bunker3", "Bunker Silo South", BunkerSilo.STATE_FILL, 60000, 64, 0)

-- pallets and a big bag (vehicles with spec_pallet / spec_bigBag)
local palletNumber = 0
local function newPallet(name, owner, level, kind)
    palletNumber = palletNumber + 1
    local v = {typeName = kind or "pallet", isPallet = kind == nil, rootNode = {x = -200 + palletNumber * 3, z = 250},
               ownerFarmId = owner, propertyState = VehiclePropertyState.OWNED, fillType = ft(name), fillLevel = level,
               uniqueId = "fakePallet" .. palletNumber, configFileName = "data/objects/pallets/" .. string.lower(name) .. ".xml"}
    if kind == "bigBag" then
        v.spec_bigBag = {fillUnitIndex = 1}
    else
        v.spec_pallet = {fillUnitIndex = 1}
    end
    function v:getOwnerFarmId() return self.ownerFarmId end
    function v:getFillUnitFillLevel(i) return self.fillLevel end
    function v:getFillUnitFillType(i) return self.fillType end
    function v:getFullName() return name .. " pallet" end
    function v:getName() return name .. " pallet" end
    function v:getUniqueId() return self.uniqueId end
    table.insert(g_currentMission.vehicleSystem.vehicles, v)
    return v
end
newPallet("EGG", 1, 1000)
newPallet("EGG", 1, 1000)
newPallet("EGG", 1, 650)
newPallet("WOOL", 1, 1000)
newPallet("BREAD", 1, 600)
newPallet("SEEDS", 1, 1000, "bigBag")
newPallet("BREAD", 2, 600)                      -- farm 2: must not show
newPallet("WOOL", 1, 1000).propertyState = VehiclePropertyState.SHOP_CONFIG   -- the shop's preview: must not show

-- bales (objects/Bale.lua), registered in the item system like the game does
g_currentMission.itemSystem = g_currentMission.itemSystem or {}
g_currentMission.itemSystem.itemsToSave = g_currentMission.itemSystem.itemsToSave or {}
local baleNumber = 0
local function newBale(name, owner, level, round, wrapped, fermenting, percent, hidden)
    baleNumber = baleNumber + 1
    local b = {fillType = ft(name), fillLevel = level, ownerFarmId = owner, isRoundbale = round,
               wrappingState = wrapped and 1 or 0, isFermenting = fermenting == true, fermentingPercentage = percent or 0,
               nodeId = {x = 0, z = baleNumber}, needsSaving = not hidden}
    function b:isa(class) return class == Bale end
    function b:getOwnerFarmId() return self.ownerFarmId end
    function b:getFillType() return self.fillType end
    function b:getFillLevel() return self.fillLevel end
    function b:getIsFermenting() return self.isFermenting end
    function b:getFermentingPercentage() return self.isFermenting and self.fermentingPercentage or 0 end
    function b:getNeedsSaving() return self.needsSaving end
    g_currentMission.itemSystem.itemsToSave[b] = {item = b, className = "Bale"}
    return b
end
for _ = 1, 4 do
    newBale("STRAW", 1, 4000, false)
end
newBale("SILAGE", 1, 3800, true, true, true, 0.55)
newBale("SILAGE", 1, 3800, true, true, true, 0.7)
newBale("SILAGE", 1, 3800, true, true, false)
newBale("HAY", 1, 3600, true)
newBale("STRAW", 2, 4000, false)                -- farm 2: must not show
newBale("SILAGE", 1, 3800, true, true, true, 0.2, true)   -- kept hidden inside an object storage: counted in the shed

-- liquids: a diesel tank (a silo for one liquid) and IBC tanks of liquid fertilizer and herbicide on pallets
newPlaceable("fake_dieseltank", "Diesel Tank", 1, -350, 260).spec_silo = {storages = {
    newStorage({DIESEL = 4200}, {DIESEL = 10000}, nil, 1)}}
newPallet("LIQUIDFERTILIZER", 1, 1000)
newPallet("LIQUIDFERTILIZER", 1, 750)
newPallet("HERBICIDE", 1, 400)

---------------------------------------------------------------------------------------------------------------------
-- 30 days of storage snapshots (FOSnapshots), made with the real sampler: the grain silo filled up with wheat over the
-- month, barley was sold off, canola came in with the harvest ten days ago. Runs once the mod has loaded; uses
-- fakeSnapshotDay from tests/fake/animals.lua.
---------------------------------------------------------------------------------------------------------------------

local function seedStorageHistory()
    if FOSnapshots == nil or FOServerLog == nil or fakeSnapshotDay == nil or #FOServerLog.get(FOSnapshots.STORAGE, 1) > 0 then
        return
    end
    local silo
    for _, p in ipairs(g_currentMission.placeableSystem.placeables) do
        if p.uniqueId == "fake_silo1" then
            silo = p.spec_silo.storages[1]
        end
    end
    if silo == nil then
        return
    end
    local wheat, barley, canola = ft("WHEAT"), ft("BARLEY"), ft("CANOLA")
    local saved = {silo.fillLevels[wheat], silo.fillLevels[barley], silo.fillLevels[canola]}
    local today = g_currentMission.environment.currentMonotonicDay
    local n = FAKE_HISTORY_DAYS or 30
    for k = 1, n do
        local day = today - n - 1 + k
        local back = n - k
        local restore = fakeSnapshotDay(day)
        silo.fillLevels[wheat] = math.max(saved[1] - back * 2500, 0)
        silo.fillLevels[barley] = saved[2] + back * 1800
        silo.fillLevels[canola] = back < 10 and saved[3] or 0
        FOData.invalidate()
        local entry = FOSnapshots.sampleStorage(1)
        if entry ~= nil then
            entry.day = day
            FOServerLog.append(FOSnapshots.STORAGE, 1, entry)
        end
        restore()
    end
    silo.fillLevels[wheat], silo.fillLevels[barley], silo.fillLevels[canola] = saved[1], saved[2], saved[3]
    FOData.invalidate()
end

local oldLoadFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    seedStorageHistory()
    if oldLoadFinished ~= nil then
        return oldLoadFinished(...)
    end
end
