-- FOStorage: everything the farm holds: silos, silo extensions, the storages of productions and animal buildings,
-- bunker silos, object storages (bale / pallet sheds), loose pallets and bales. Read-only.
-- The readers take an optional farmId (default: the player's farm); the server's daily snapshots pass each farm.
--   FOStorage.collect(farmId)      one cached pass: {locations, bunkers, groups, goods, totals, ...}
--   FOStorage.getTotals(farmId)    shared interface: {[fillTypeIndex] = liters} everything the farm holds
--   FOStorage.getLocations(), getBunkers(), getGoods(), getObjectGroups() and *ByKey(key)
--   FOStorage.getTanks(farmId)     liquids (milk, slurry, water, fuels, sprays ...) per tank / silo with levels
--   FOStorage.getStockOut(farmId)  stock-out forecast: production inputs and animal feed, stock vs use per day
--   FOStorage.isLiquid(ft)
-- Alert source "storage": a silo above 95 %; a bunker silo that is fermented and ready to open; a production input or
-- animal feed that runs out in less than the setting storeOutDays (3 days), while there is still some in stock.
--
-- Game API used (VS = game source dataS/scripts file:line; MOD = used like this in other FS25 mods; UNV = unverified):
--   g_currentMission.placeableSystem.placeables, Placeable:getOwnerFarmId / getName / getUniqueId   via FOData
--   placeable.spec_silo.storages[] (one storage per farm when the silo is shared: storage.ownerFarmId)
--                                                   VS PlaceableSilo.lua:97, 119-133, 207-210
--   placeable.spec_siloExtension.storage            VS PlaceableSiloExtension.lua:78, 117
--   placeable.spec_husbandry.storage                VS animals/husbandry/placeables/PlaceableHusbandry.lua:133-134
--   placeable.spec_productionPoint.productionPoint.storage   VS PlaceableProductionPoint.lua:106, ProductionPoint.lua:562
--   placeable.spec_factory.storage                  VS PlaceableFactory.lua:138
--   Storage:getFillLevels(), .capacities[ft], .capacity, getCapacity(ft), getOwnerFarmId()   VS Storage.lua:78-84, 405, 411
--   placeable.spec_bunkerSilo.bunkerSilo            VS PlaceableBunkerSilo.lua:78
--   placeable.spec_multiBunkerSilo.bunkerSilos[]    VS PlaceableMultiBunkerSilo.lua:96, 139
--   bunkerSilo.state, fillLevel, compactedPercent (0..100), fermentingPercent (0..1), inputFillType, outputFillType
--                                                   VS BunkerSilo.lua:45-71, 199-224 (synced to clients)
--   BunkerSilo.STATE_FILL / STATE_CLOSED / STATE_FERMENTED / STATE_DRAIN   VS BunkerSilo.lua:246-273, 541-600 (values UNV:
--                                                   fallback 0..3, BunkerSilo.lua:289 checks 0 <= state < NUM_STATES)
--   fermentation lasts one in-game month: fermentingPercent = time / (day x daysPerPeriod)   VS BunkerSilo.lua:307 (INFERRED)
--   placeable.spec_objectStorage.objectInfos[] {numObjects, objects[1].baleAttributes / palletAttributes {fillType,
--     fillLevel}}, .capacity                        VS PlaceableObjectStorage.lua:169, 222-227, 316-329; attributes MOD
--                                                   (FS25_AdvancedFarmManager, FS25_DigitalDTM)
--   pallets: g_currentMission.vehicleSystem.vehicles, vehicle.spec_pallet (spec_bigBag) .fillUnitIndex
--                                                   VS Pallet.lua:98; MOD (DTMSearchables)
--   vehicle:getFillUnitFillLevel(i) / getFillUnitFillType(i)   VS FillUnit.lua:884, 910; vehicle:getOwnerFarmId() MOD (DTMSearchables)
--   vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG (the shop's preview)  VS Attachable.lua:1627
--   bales: g_currentMission.itemSystem.itemsToSave (key = the item, or value.item)   MOD (DTMSearchables, ReactiveMarkets)
--   Bale:getFillType / getFillLevel / getIsFermenting / getFermentingPercentage / getNeedsSaving, .isRoundbale,
--     .wrappingState                                VS objects/Bale.lua:62-68, 469, 708, 792, 923, 1137-1143
--   bale:isa(Bale) MOD (DTMSearchables); getVisibility(node) engine (scriptBinding.xml): skip hidden bales kept inside
--     object storages (they count in the shed), as DTMSearchables does
--   prices: FOProduction.unitPrice (FOMarket.getBestPrice, else economyManager:getPricePerLiter, VS Bale.lua:772)
--   liquids: g_fillTypeManager:getIsFillTypeInCategory(ft, "LIQUID") VS FillTypeManager.lua:660 (a "LIQUID" category in
--     the game's fill types: UNVERIFIED), else a list of liquid fill type names (MILK, WATER, DIESEL, ...)
--   use per day: FOAnimals.getUse (per day) / FOProduction recipes (per month / environment.daysPerPeriod)

FOStorage = {}
FOStorage.TTL = 3000
FOStorage.CACHE = "storage.data"
FOStorage.FULL_SHARE = 0.95

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOStorage.KINDS = {"silo", "extension", "production", "factory", "animals", "bunker", "shed"}
FOStorage.KIND_ICON = {silo = "silo", extension = "silo", production = "factory", factory = "factory", animals = "animal",
                        bunker = "silo", shed = "box"}
-- the groups the Goods tab sums by
FOStorage.SOURCES = {"silos", "productions", "barns", "bunkers", "sheds", "pallets", "bales"}
FOStorage.SOURCE_OF = {silo = "silos", extension = "silos", production = "productions", factory = "productions",
                        animals = "barns", bunker = "bunkers", shed = "sheds", pallet = "pallets", bigbag = "pallets",
                        bale = "bales", stored = "sheds"}
FOStorage.STATE_ORDER = {ready = 1, fermenting = 2, filling = 3, emptying = 4, empty = 5}
FOStorage.STATE_COLOR = {ready = "good", fermenting = "info", filling = "accent", emptying = "warn", empty = "faint"}
-- liquids by name (when the map has no LIQUID category)
FOStorage.LIQUID_NAMES = {MILK = true, GOATMILK = true, BUFFALOMILK = true, WATER = true, DIESEL = true, DEF = true,
                          METHANE = true, LIQUIDMANURE = true, DIGESTATE = true, LIQUIDFERTILIZER = true, HERBICIDE = true,
                          LIQUIDLIME = true, SUNFLOWER_OIL = true, CANOLA_OIL = true, OLIVE_OIL = true, RICE_OIL = true,
                          GRAPEJUICE = true}
FOStorage.TANK_FULL = 0.9
-- the stock-out forecast: an alert below this many days (setting), cleared again above it + OUT_HYSTERESIS
FOStorage.OUT_DAYS_DEFAULT = 3
FOStorage.OUT_HYSTERESIS = 0.5
FOStorage.OUT_MAX_ALERTS = 5
FOStorage.outActive = {}

if FOSettings ~= nil and FOSettings.register ~= nil then
    FOSettings.register({key = "storeOutDays", kind = "choice", default = FOStorage.OUT_DAYS_DEFAULT, choices = {1, 2, 3, 5, 7},
        group = "storage", show = function(v) return FarmOps.text("store_days", tostring(v)) end})
end

local function num(v)
    return type(v) == "number" and v or nil
end

local function ownerOf(object)
    if object == nil then
        return nil
    end
    if object.getOwnerFarmId ~= nil then
        return object:getOwnerFarmId()
    end
    return object.ownerFarmId
end

local function isNoFillType(fillTypeIndex)
    return fillTypeIndex == nil or (FillType ~= nil and fillTypeIndex == FillType.UNKNOWN)
end

function FOStorage.unitPrice(fillTypeIndex)
    if FOProduction ~= nil and FOProduction.unitPrice ~= nil then
        return FOProduction.unitPrice(fillTypeIndex)
    end
    local fillType = g_fillTypeManager ~= nil and fillTypeIndex ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    return fillType ~= nil and num(fillType.pricePerLiter) or 0
end

---------------------------------------------------------------------------------------------------------------------
-- Storage places
---------------------------------------------------------------------------------------------------------------------

local function newLocation(key, kind, name, placeable)
    return {key = key, kind = kind, name = name, placeable = placeable, goods = {}, caps = {}, levels = {}, used = 0,
            capacity = 0, fullest = 0, unit = "l", image = placeable ~= nil and F.getStoreImage(placeable.configFileName) or nil}
end

-- adds one Storage object to a place: its fill levels, capacity and the fullest share (per fill type or shared).
-- The game's Storage has .capacities (per fill type) and .capacity (shared, Storage.lua:78-111); a storage-like object
-- without them (another mod's) is read per fill type through getCapacity.
local function addStorage(location, storage)
    local levels = (storage.getFillLevels ~= nil and storage:getFillLevels()) or storage.fillLevels or {}
    local hasTable = type(storage.capacities) == "table"
    local capacities = hasTable and storage.capacities or {}
    local perTypeCall = not hasTable and num(storage.capacity) == nil and storage.getCapacity ~= nil
    local sharedUsed, sharedNeeded = 0, false
    for ft, level in pairs(levels) do
        if type(level) == "number" and not isNoFillType(ft) then
            location.levels[ft] = (location.levels[ft] or 0) + math.max(level, 0)
            if level > 0 then
                location.goods[ft] = (location.goods[ft] or 0) + level
                location.used = location.used + level
            end
            local own = num(capacities[ft])
            if own == nil and perTypeCall then
                own = num(storage:getCapacity(ft))
            end
            if own ~= nil then
                location.capacity = location.capacity + own
                location.caps[ft] = (location.caps[ft] or 0) + own
                if own > 0 then
                    location.fullest = math.max(location.fullest, level / own)
                end
            else
                sharedNeeded = true
                sharedUsed = sharedUsed + math.max(level, 0)
            end
        end
    end
    if sharedNeeded then
        location.shared = true
        local shared = num(storage.capacity)
        if shared == nil and storage.getCapacity ~= nil then
            for ft in pairs(levels) do
                if capacities[ft] == nil then
                    shared = storage:getCapacity(ft)
                    break
                end
            end
        end
        shared = num(shared) or 0
        location.capacity = location.capacity + shared
        if shared > 0 then
            location.fullest = math.max(location.fullest, sharedUsed / shared)
        end
    end
end

local function finishLocation(location)
    location.list = {}
    location.value = 0
    for ft, liters in pairs(location.goods) do
        local value = liters * FOStorage.unitPrice(ft)
        location.value = location.value + value
        table.insert(location.list, {fillTypeIndex = ft, title = F.getFillTypeTitle(ft), liters = liters, value = value,
                                     capacity = location.caps[ft]})
    end
    F.sortBy(location.list, function(g) return g.liters end, true)
    if location.unit == "l" then
        location.fraction = location.capacity > 0 and F.clamp(location.used / location.capacity, 0, 1) or 0
    end
    location.fraction = location.fraction or 0
    return location
end

---------------------------------------------------------------------------------------------------------------------
-- Bunker silos
---------------------------------------------------------------------------------------------------------------------

local function bunkerStates()
    local S = BunkerSilo or {}
    return S.STATE_FILL or 0, S.STATE_CLOSED or 1, S.STATE_FERMENTED or 2, S.STATE_DRAIN or 3
end

local function readBunker(silo, key, name, placeable)
    local FILL, CLOSED, FERMENTED, DRAIN = bunkerStates()
    local level = num(silo.fillLevel) or 0
    local state
    if silo.state == CLOSED then
        state = "fermenting"
    elseif silo.state == FERMENTED then
        state = "ready"
    elseif silo.state == DRAIN then
        state = level > 0.5 and "emptying" or "empty"
    else
        state = level > 0.5 and "filling" or "empty"
    end
    local filling = state == "filling" or (state == "empty" and silo.state == FILL)
    local fillTypeIndex = filling and silo.inputFillType or silo.outputFillType
    local fermented = F.clamp(num(silo.fermentingPercent) or 0, 0, 1)
    if state == "ready" or state == "emptying" then
        fermented = 1
    end
    local bunker = {key = key, name = name, placeable = placeable, silo = silo, state = state, fillLevel = level,
                    fillTypeIndex = fillTypeIndex, inputFillType = silo.inputFillType, outputFillType = silo.outputFillType,
                    compacted = F.clamp((num(silo.compactedPercent) or 0) / 100, 0, 1), fermented = fermented,
                    image = placeable ~= nil and F.getStoreImage(placeable.configFileName) or nil}
    if state == "fermenting" then
        local env = g_currentMission ~= nil and g_currentMission.environment or nil
        local days = env ~= nil and num(env.daysPerPeriod) or 1
        bunker.hoursLeft = (1 - fermented) * 24 * math.max(days or 1, 1)
    end
    bunker.canClose = state == "filling" and bunker.compacted >= 1
    bunker.value = level * FOStorage.unitPrice(fillTypeIndex)
    return bunker
end

---------------------------------------------------------------------------------------------------------------------
-- Pallets and bales
---------------------------------------------------------------------------------------------------------------------

local function isBale(object)
    return type(object) == "table" and object.isa ~= nil and Bale ~= nil and object:isa(Bale)
end

-- the farm's loose bales (bales kept hidden inside object storages are skipped: they count in the shed)
local function ownBales(farmId)
    local list, seen = {}, {}
    local itemSystem = g_currentMission ~= nil and g_currentMission.itemSystem or nil
    local items = itemSystem ~= nil and itemSystem.itemsToSave or nil
    if type(items) ~= "table" then
        return list
    end
    for k, v in pairs(items) do
        local bale = nil
        if isBale(k) then
            bale = k
        elseif type(v) == "table" then
            if isBale(v) then
                bale = v
            elseif isBale(v.item) then
                bale = v.item
            end
        end
        if bale ~= nil and not seen[bale] and ownerOf(bale) == farmId then
            seen[bale] = true
            local hidden = bale.nodeId ~= nil and bale.nodeId ~= 0 and getVisibility ~= nil and not getVisibility(bale.nodeId)
            local saved = bale.getNeedsSaving == nil or bale:getNeedsSaving()
            if not hidden and saved then
                table.insert(list, bale)
            end
        end
    end
    return list
end

local function ownPallets(farmId)
    local list = {}
    local preview = VehiclePropertyState ~= nil and VehiclePropertyState.SHOP_CONFIG or nil
    for _, vehicle in ipairs(FOData.getVehicles()) do
        local spec = vehicle.spec_pallet or vehicle.spec_bigBag
        if spec ~= nil and ownerOf(vehicle) == farmId and (preview == nil or vehicle.propertyState ~= preview)
            and vehicle.getFillUnitFillLevel ~= nil and vehicle.getFillUnitFillType ~= nil then
            local unit = spec.fillUnitIndex or 1
            local level = vehicle:getFillUnitFillLevel(unit) or 0
            local ft = vehicle:getFillUnitFillType(unit)
            if level > 0.5 and not isNoFillType(ft) then
                table.insert(list, {vehicle = vehicle, kind = vehicle.spec_pallet ~= nil and "pallet" or "bigbag",
                                    fillTypeIndex = ft, liters = level})
            end
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- One pass over everything
---------------------------------------------------------------------------------------------------------------------

function FOStorage.collect(farmId)
    local own = farmId == nil
    farmId = farmId or F.getFarmId()
    return FOData.cached(FOStorage.CACHE .. "." .. tostring(farmId), FOStorage.TTL, function()
        local data = {locations = {}, bunkers = {}, groups = {}, goods = {}, totals = {},
                      locationByKey = {}, bunkerByKey = {}, groupByKey = {}, goodByKey = {},
                      pallets = 0, bales = 0, stored = 0, fermenting = 0, farmId = farmId}
        if (own and not F.hasFarm()) or farmId == nil or farmId <= 0 then
            return data
        end
        local goods = {}          -- ft -> {liters, places, sources = {source -> liters}, where = {{name, liters, key, tab}}}
        local function addGood(ft, liters, source, name, key, tab)
            if isNoFillType(ft) or liters <= 0 then
                return
            end
            local g = goods[ft]
            if g == nil then
                g = {fillTypeIndex = ft, liters = 0, places = 0, sources = {}, where = {}}
                goods[ft] = g
            end
            g.liters = g.liters + liters
            g.sources[source] = (g.sources[source] or 0) + liters
            if name ~= nil then
                g.places = g.places + 1
                table.insert(g.where, {name = name, liters = liters, key = key, tab = tab})
            end
        end
        local seenStorage = {}
        local function addLocation(location)
            finishLocation(location)
            if location.unit == "l" and location.capacity <= 0 and location.used <= 0 then
                return      -- a storage with no room and nothing in it (e.g. a barn without one)
            end
            table.insert(data.locations, location)
            data.locationByKey[location.key] = location
            for _, g in ipairs(location.list) do
                addGood(g.fillTypeIndex, g.liters, FOStorage.SOURCE_OF[location.kind] or "silos", location.name, location.key, "locations")
            end
        end
        local function storageFor(kind, key, name, placeable, storage)
            if storage ~= nil and not seenStorage[storage] then
                seenStorage[storage] = true
                local location = newLocation(key, kind, name, placeable)
                addStorage(location, storage)
                addLocation(location)
            end
        end
        -- object groups (pallets, big bags, bales, stored in sheds) per kind and fill type
        local function group(kind, ft)
            local key = kind .. "_" .. tostring(ft)
            local g = data.groupByKey[key]
            if g == nil then
                g = {key = key, kind = kind, fillTypeIndex = ft, title = F.getFillTypeTitle(ft), count = 0, liters = 0,
                     fermenting = 0, fermentSum = 0, round = 0, square = 0, wrapped = 0}
                data.groupByKey[key] = g
                table.insert(data.groups, g)
            end
            return g
        end
        local function addBunker(silo, key, name, placeable)
            local bunker = readBunker(silo, key, name, placeable)
            table.insert(data.bunkers, bunker)
            data.bunkerByKey[key] = bunker
            addGood(bunker.fillTypeIndex, bunker.fillLevel, "bunkers", name, key, "bunkers")
        end

        for _, placeable in ipairs(FOData.getPlaceables()) do
            local owner = ownerOf(placeable)
            local pkey = FOData.getPlaceableKey(placeable)
            local name = FOData.getPlaceableName(placeable)
            -- a silo: the storages of this farm (a shared silo keeps one storage per farm)
            local silo = placeable.spec_silo
            if silo ~= nil and type(silo.storages) == "table" then
                local location
                for _, storage in ipairs(silo.storages) do
                    local storageOwner = ownerOf(storage)
                    if storageOwner == nil then
                        storageOwner = owner
                    end
                    if storageOwner == farmId and not seenStorage[storage] then
                        seenStorage[storage] = true
                        location = location or newLocation("s" .. pkey, "silo", name, placeable)
                        addStorage(location, storage)
                    end
                end
                if location ~= nil then
                    addLocation(location)
                end
            end
            if owner == farmId then
                local ext = placeable.spec_siloExtension
                if ext ~= nil then
                    storageFor("extension", "e" .. pkey, name, placeable, ext.storage)
                end
                local husbandry = placeable.spec_husbandry
                if husbandry ~= nil then
                    storageFor("animals", "a" .. pkey, name, placeable, husbandry.storage)
                end
                local production = placeable.spec_productionPoint
                if production ~= nil and production.productionPoint ~= nil then
                    storageFor("production", "p" .. pkey, name, placeable, production.productionPoint.storage)
                end
                local factory = placeable.spec_factory
                if factory ~= nil then
                    storageFor("factory", "f" .. pkey, name, placeable, factory.storage)
                end
                local shed = placeable.spec_objectStorage
                if shed ~= nil and type(shed.objectInfos) == "table" then
                    local location = newLocation("o" .. pkey, "shed", name, placeable)
                    location.unit = "objects"
                    location.count = 0
                    for _, info in ipairs(shed.objectInfos) do
                        local n = num(info.numObjects) or 0
                        local sample = info.objects ~= nil and info.objects[1] or nil
                        local attributes = sample ~= nil and (sample.baleAttributes or sample.palletAttributes) or nil
                        location.count = location.count + n
                        if attributes ~= nil and not isNoFillType(attributes.fillType) and n > 0 then
                            local liters = (num(attributes.fillLevel) or 0) * n
                            location.goods[attributes.fillType] = (location.goods[attributes.fillType] or 0) + liters
                            location.used = location.used + liters
                            local g = group("stored", attributes.fillType)
                            g.count = g.count + n
                            g.liters = g.liters + liters
                            data.stored = data.stored + n
                        end
                    end
                    location.objectCapacity = num(shed.capacity) or 0
                    location.fraction = location.objectCapacity > 0 and F.clamp(location.count / location.objectCapacity, 0, 1) or 0
                    addLocation(location)
                end
                local bunker = placeable.spec_bunkerSilo
                if bunker ~= nil and bunker.bunkerSilo ~= nil then
                    addBunker(bunker.bunkerSilo, "b" .. pkey, name, placeable)
                end
                local multi = placeable.spec_multiBunkerSilo
                if multi ~= nil and type(multi.bunkerSilos) == "table" then
                    for i, silo2 in ipairs(multi.bunkerSilos) do
                        addBunker(silo2, "b" .. pkey .. "_" .. i, T("store_bunkerN", name, i), placeable)
                    end
                end
            end
        end

        for _, pallet in ipairs(ownPallets(farmId)) do
            local g = group(pallet.kind, pallet.fillTypeIndex)
            g.count = g.count + 1
            g.liters = g.liters + pallet.liters
            data.pallets = data.pallets + 1
            addGood(pallet.fillTypeIndex, pallet.liters, "pallets")
            goods[pallet.fillTypeIndex].places = goods[pallet.fillTypeIndex].places + 1
        end
        for _, bale in ipairs(ownBales(farmId)) do
            local ft = bale.getFillType ~= nil and bale:getFillType() or bale.fillType
            local liters = (bale.getFillLevel ~= nil and bale:getFillLevel()) or num(bale.fillLevel) or 0
            if not isNoFillType(ft) and liters > 0 then
                local g = group("bale", ft)
                g.count = g.count + 1
                g.liters = g.liters + liters
                if bale.isRoundbale then
                    g.round = g.round + 1
                else
                    g.square = g.square + 1
                end
                if (num(bale.wrappingState) or 0) > 0 then
                    g.wrapped = g.wrapped + 1
                end
                if bale.getIsFermenting ~= nil and bale:getIsFermenting() then
                    g.fermenting = g.fermenting + 1
                    g.fermentSum = g.fermentSum + (bale.getFermentingPercentage ~= nil and bale:getFermentingPercentage() or 0)
                    data.fermenting = data.fermenting + 1
                end
                data.bales = data.bales + 1
                addGood(ft, liters, "bales")
                goods[ft].places = goods[ft].places + 1
            end
        end
        -- the stored-in-shed objects are already in their shed's location; the groups only count them
        for _, g in ipairs(data.groups) do
            g.value = g.liters * FOStorage.unitPrice(g.fillTypeIndex)
        end
        F.sortBy(data.groups, function(g) return g.value end, true)

        for ft, g in pairs(goods) do
            g.key = tostring(ft)
            g.title = F.getFillTypeTitle(ft)
            g.price = FOStorage.unitPrice(ft)
            g.value = g.liters * g.price
            F.sortBy(g.where, function(w) return w.liters end, true)
            data.totals[ft] = g.liters
            table.insert(data.goods, g)
            data.goodByKey[g.key] = g
        end
        F.sortBy(data.goods, function(g) return g.value end, true)
        F.sortBy(data.locations, function(l) return F.lower(l.name) end)
        F.sortBy(data.bunkers, function(b) return FOStorage.STATE_ORDER[b.state] or 9 end)
        return data
    end)
end

-- shared interface: {[fillTypeIndex] = liters} of everything the farm holds
function FOStorage.getTotals(farmId)
    return FOStorage.collect(farmId).totals
end

function FOStorage.getLocations()
    return FOStorage.collect().locations
end

function FOStorage.getBunkers()
    return FOStorage.collect().bunkers
end

function FOStorage.getGoods()
    return FOStorage.collect().goods
end

function FOStorage.getObjectGroups()
    return FOStorage.collect().groups
end

function FOStorage.locationByKey(key)
    return FOStorage.collect().locationByKey[key]
end

function FOStorage.bunkerByKey(key)
    return FOStorage.collect().bunkerByKey[key]
end

function FOStorage.goodByKey(key)
    return FOStorage.collect().goodByKey[key]
end

function FOStorage.groupByKey(key)
    return FOStorage.collect().groupByKey[key]
end

-- true when the place holds water and nothing else (automatic water tanks are always full)
function FOStorage.holdsOnlyWater(location)
    local water = false
    for fillTypeIndex in pairs(location.goods) do
        if F.getFillTypeName(fillTypeIndex) ~= "WATER" then
            return false
        end
        water = true
    end
    return water
end

-- a silo or silo extension that counts for the "almost full" alert
function FOStorage.isSilo(location)
    return location.kind == "silo" or location.kind == "extension"
end

---------------------------------------------------------------------------------------------------------------------
-- Tanks: the liquids in every storage place and on pallets (IBC tanks)
---------------------------------------------------------------------------------------------------------------------

function FOStorage.isLiquid(fillTypeIndex)
    if fillTypeIndex == nil then
        return false
    end
    if g_fillTypeManager ~= nil and g_fillTypeManager.getIsFillTypeInCategory ~= nil
        and g_fillTypeManager:getIsFillTypeInCategory(fillTypeIndex, "LIQUID") then
        return true
    end
    local name = F.getFillTypeName(fillTypeIndex)
    if name == nil then
        return false
    end
    return FOStorage.LIQUID_NAMES[name] == true or string.find(name, "MILK", 1, true) ~= nil
        or string.find(name, "_OIL", 1, true) ~= nil or string.find(name, "JUICE", 1, true) ~= nil
end

-- {tank, ...} tank = {key, location (nil for pallets), name, kind, fillTypeIndex, title, level, capacity, fraction,
--                     shared (the capacity is shared with other goods), value, count (pallets)}
function FOStorage.getTanks(farmId)
    local data = FOStorage.collect(farmId)
    if data.tanks ~= nil then
        return data.tanks
    end
    local tanks = {byKey = {}}
    local function add(tank)
        tank.title = F.getFillTypeTitle(tank.fillTypeIndex)
        tank.fraction = tank.capacity > 0 and F.clamp(tank.level / tank.capacity, 0, 1) or 0
        tank.value = tank.level * FOStorage.unitPrice(tank.fillTypeIndex)
        table.insert(tanks, tank)
        tanks.byKey[tank.key] = tank
    end
    for _, location in ipairs(data.locations) do
        if location.unit == "l" then
            for ft, level in pairs(location.levels) do
                local own = location.caps[ft]
                local capacity = own or (location.shared and location.capacity or 0)
                if FOStorage.isLiquid(ft) and (level > 0.5 or capacity > 0) then
                    add({key = location.key .. "/" .. tostring(ft), location = location, name = location.name, kind = location.kind,
                         fillTypeIndex = ft, level = level, capacity = capacity, shared = own == nil and location.shared == true})
                end
            end
        end
    end
    for _, group in ipairs(data.groups) do
        if (group.kind == "pallet" or group.kind == "bigbag") and FOStorage.isLiquid(group.fillTypeIndex) then
            add({key = "pal/" .. group.key, name = T("store_tankPallets"), kind = "pallet", fillTypeIndex = group.fillTypeIndex,
                 level = group.liters, capacity = 0, count = group.count})
        end
    end
    F.sortBy(tanks, function(t) return F.lower(t.title) .. "/" .. F.lower(t.name) end)
    data.tanks = tanks
    return tanks
end

---------------------------------------------------------------------------------------------------------------------
-- Stock-out forecast: what the productions and animals use per day against what the farm holds
---------------------------------------------------------------------------------------------------------------------

local function daysPerPeriod()
    return math.max(1, F.now().daysPerPeriod or 1)
end

-- the in-game day a number of days from now: {period, day, daysPerPeriod}
function FOStorage.dayFromNow(days)
    local now = F.now()
    local dpp = math.max(1, now.daysPerPeriod or 1)
    local index = (now.day - 1) + math.floor(math.max(days or 0, 0))
    local period = ((now.period - 1 + math.floor(index / dpp)) % 12) + 1
    return {period = period, day = index % dpp + 1, daysPerPeriod = dpp}
end

function FOStorage.dateText(date)
    if date == nil then
        return "-"
    end
    if (date.daysPerPeriod or 1) > 1 then
        return T("store_dateDay", F.periodName(date.period), date.day)
    end
    return F.periodName(date.period)
end

-- "2.5 days" / "14 h" / "99+ days"
function FOStorage.daysText(days)
    if days == nil then
        return "-"
    end
    if days < 1 then
        return F.formatHours(math.max(days, 0) * 24)
    end
    if days >= 100 then
        return T("store_daysMany")
    end
    return T("store_days", F.formatNumber(days, days < 10 and 1 or 0))
end

-- {need, ...} need = {key, title, fillTypes, fillTypeIndex (one only), stock, perDay, drain, days, date, users = {names},
-- animals, production, shared}. Single fill types (production inputs, one-fill-type food groups, straw, water) are
-- keyed by the fill type; a food group of several fill types by its fill types. A fill type that several needs share
-- is drained by all of them (a group spreads its use over its fill types by their stock).
function FOStorage.getStockOut(farmId)
    local data = FOStorage.collect(farmId)
    if data.stockOut ~= nil then
        return data.stockOut
    end
    local list = {byKey = {}}
    local dpp = daysPerPeriod()
    local totals = data.totals
    local troughs = FOAnimals ~= nil and FOAnimals.getTroughLevels ~= nil and FOAnimals.getTroughLevels(data.farmId) or {}
    local function stockOf(ft)
        return (totals[ft] or 0) + (troughs[ft] or 0)
    end
    local seenUser = {}
    local function need(fillTypes, title)
        local sorted = {}
        for _, ft in ipairs(fillTypes) do
            table.insert(sorted, ft)
        end
        table.sort(sorted)
        local key = table.concat(sorted, "+")
        local entry = list.byKey[key]
        if entry == nil then
            entry = {key = key, title = title, fillTypes = sorted, perDay = 0, users = {}}
            list.byKey[key] = entry
            seenUser[key] = {}
            table.insert(list, entry)
        end
        return entry
    end
    local function addUser(entry, name)
        if name ~= nil and not seenUser[entry.key][name] then
            seenUser[entry.key][name] = true
            table.insert(entry.users, name)
        end
    end
    -- production inputs of the recipes switched on
    if FOProduction ~= nil and FOProduction.getRecipes ~= nil then
        for _, recipe in ipairs(FOProduction.getRecipes(data.farmId)) do
            if recipe.enabled then
                for _, input in ipairs(recipe.inputs) do
                    if input.perMonth > 0 then
                        local entry = need({input.fillTypeIndex}, input.title)
                        entry.perDay = entry.perDay + input.perMonth * recipe.share / dpp
                        entry.production = true
                        addUser(entry, recipe.plant.name)
                    end
                end
            end
        end
    end
    -- animal food, straw and water: what the animals eat right now (FOAnimals.getUse: the food group they eat now)
    if FOAnimals ~= nil and FOAnimals.getUse ~= nil then
        for _, use in ipairs(FOAnimals.getUse(data.farmId)) do
            local entry = need(use.fillTypes, use.title)
            entry.perDay = entry.perDay + use.perDay
            entry.animals = true
            for _, name in ipairs(use.users) do
                addUser(entry, name)
            end
        end
    end
    -- how much of each fill type is drained per day (a group spreads its use over its fill types by stock)
    local drain = {}
    for _, entry in ipairs(list) do
        local stock = 0
        for _, ft in ipairs(entry.fillTypes) do
            stock = stock + stockOf(ft)
        end
        entry.stock = stock
        for _, ft in ipairs(entry.fillTypes) do
            local part = 1 / #entry.fillTypes
            if stock > 0 then
                part = stockOf(ft) / stock
            end
            drain[ft] = (drain[ft] or 0) + entry.perDay * part
        end
    end
    for _, entry in ipairs(list) do
        local use = 0
        for _, ft in ipairs(entry.fillTypes) do
            use = use + (drain[ft] or 0)
        end
        entry.drain = use
        entry.shared = use > entry.perDay + 0.01
        if use > 0 then
            entry.days = entry.stock / use
            entry.date = FOStorage.dayFromNow(entry.days)
        end
        if #entry.fillTypes == 1 then
            entry.fillTypeIndex = entry.fillTypes[1]
        end
    end
    F.sortBy(list, function(e) return e.days or 99999 end)
    data.stockOut = list
    return list
end

-- the alert limit in days (setting storeOutDays)
function FOStorage.outDays()
    local days = FOSettings ~= nil and FOSettings.get ~= nil and FOSettings.get("storeOutDays") or nil
    if type(days) ~= "number" then
        return FOStorage.OUT_DAYS_DEFAULT
    end
    return days
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------------------------------------------------

FOData.registerAlertSource("storage", function()
    local alerts = {}
    local data = FOStorage.collect()
    for _, location in ipairs(data.locations) do
        if FOStorage.isSilo(location) and location.capacity > 0 and location.fullest >= FOStorage.FULL_SHARE
            and not FOStorage.holdsOnlyWater(location) then
            table.insert(alerts, {key = "store_full_" .. location.key, severity = FOData.SEVERITY_WARN, module = "storage",
                tab = "locations", rowKey = location.key, icon = "silo", title = T("store_alertFull", location.name),
                text = T("store_alertFullText", F.formatPercent(location.fullest),
                         F.formatVolumeShort(math.max(location.capacity - location.used, 0)))})
        end
    end
    for _, bunker in ipairs(data.bunkers) do
        if bunker.state == "ready" then
            table.insert(alerts, {key = "store_ready_" .. bunker.key, severity = FOData.SEVERITY_WARN, module = "storage",
                tab = "bunkers", rowKey = bunker.key, icon = "silo", title = T("store_alertReady", bunker.name),
                text = T("store_alertReadyText", F.formatVolumeShort(bunker.fillLevel), F.getFillTypeTitle(bunker.fillTypeIndex))})
        end
    end
    -- stock-out forecast: still some in stock, but it runs out within the limit (on below it, off again only above it +
    -- OUT_HYSTERESIS, so the alert does not flicker while the stock goes up and down a little); the soonest few only.
    -- Empty stock is left to the production and animal alerts (they already say what is missing).
    local limit = FOStorage.outDays()
    local active, count = {}, 0
    for _, entry in ipairs(FOStorage.getStockOut()) do
        local key = "store_out_" .. entry.key
        local wasOn = FOStorage.outActive[key] == true
        local on = entry.days ~= nil and entry.stock > 0.5
            and (entry.days < limit or (wasOn and entry.days < limit + FOStorage.OUT_HYSTERESIS))
        if on and count < FOStorage.OUT_MAX_ALERTS then
            count = count + 1
            active[key] = true
            table.insert(alerts, {key = key, severity = FOData.SEVERITY_WARN, module = "storage", tab = "forecast",
                rowKey = entry.key, icon = "clock", title = T("store_alertOut", entry.title),
                text = T("store_alertOutText", FOStorage.daysText(entry.days), FOStorage.dateText(entry.date),
                         F.formatVolumeShort(entry.stock), table.concat(entry.users, ", "))})
        end
    end
    FOStorage.outActive = active
    return alerts
end)
