-- FASStorage: everything the farm holds: silos, silo extensions, the storages of productions and animal buildings,
-- bunker silos, object storages (bale / pallet sheds), loose pallets and bales. Read-only.
--   FASStorage.collect()            one cached pass: {locations, bunkers, groups, goods, totals, ...}
--   FASStorage.getTotals()          shared interface: {[fillTypeIndex] = liters} everything the farm holds
--   FASStorage.getLocations(), getBunkers(), getGoods(), getObjectGroups() and *ByKey(key)
-- Alert source "storage": a silo above 95 %; a bunker silo that is fermented and ready to open.
--
-- Game API used (VS = game source dataS/scripts file:line; MOD = used like this in other FS25 mods; UNV = unverified):
--   g_currentMission.placeableSystem.placeables, Placeable:getOwnerFarmId / getName / getUniqueId   via FASData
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
--   prices: FASProduction.unitPrice (FASMarket.getBestPrice, else economyManager:getPricePerLiter, VS Bale.lua:772)

FASStorage = {}
FASStorage.TTL = 3000
FASStorage.CACHE = "storage.data"
FASStorage.FULL_SHARE = 0.95

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

FASStorage.KINDS = {"silo", "extension", "production", "factory", "animals", "bunker", "shed"}
FASStorage.KIND_ICON = {silo = "silo", extension = "silo", production = "factory", factory = "factory", animals = "animal",
                        bunker = "silo", shed = "box"}
-- the groups the Goods tab sums by
FASStorage.SOURCES = {"silos", "productions", "barns", "bunkers", "sheds", "pallets", "bales"}
FASStorage.SOURCE_OF = {silo = "silos", extension = "silos", production = "productions", factory = "productions",
                        animals = "barns", bunker = "bunkers", shed = "sheds", pallet = "pallets", bigbag = "pallets",
                        bale = "bales", stored = "sheds"}
FASStorage.STATE_ORDER = {ready = 1, fermenting = 2, filling = 3, emptying = 4, empty = 5}
FASStorage.STATE_COLOR = {ready = "good", fermenting = "info", filling = "accent", emptying = "warn", empty = "faint"}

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

function FASStorage.unitPrice(fillTypeIndex)
    if FASProduction ~= nil and FASProduction.unitPrice ~= nil then
        return FASProduction.unitPrice(fillTypeIndex)
    end
    local fillType = g_fillTypeManager ~= nil and fillTypeIndex ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    return fillType ~= nil and num(fillType.pricePerLiter) or 0
end

---------------------------------------------------------------------------------------------------------------------
-- Storage places
---------------------------------------------------------------------------------------------------------------------

local function newLocation(key, kind, name, placeable)
    return {key = key, kind = kind, name = name, placeable = placeable, goods = {}, caps = {}, used = 0, capacity = 0,
            fullest = 0, unit = "l", image = placeable ~= nil and F.getStoreImage(placeable.configFileName) or nil}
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
        local value = liters * FASStorage.unitPrice(ft)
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
    bunker.value = level * FASStorage.unitPrice(fillTypeIndex)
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
    for _, vehicle in ipairs(FASData.getVehicles()) do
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

function FASStorage.collect()
    return FASData.cached(FASStorage.CACHE, FASStorage.TTL, function()
        local data = {locations = {}, bunkers = {}, groups = {}, goods = {}, totals = {},
                      locationByKey = {}, bunkerByKey = {}, groupByKey = {}, goodByKey = {},
                      pallets = 0, bales = 0, stored = 0, fermenting = 0}
        if not F.hasFarm() then
            return data
        end
        local farmId = F.getFarmId()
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
                addGood(g.fillTypeIndex, g.liters, FASStorage.SOURCE_OF[location.kind] or "silos", location.name, location.key, "locations")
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

        for _, placeable in ipairs(FASData.getPlaceables()) do
            local owner = ownerOf(placeable)
            local pkey = FASData.getPlaceableKey(placeable)
            local name = FASData.getPlaceableName(placeable)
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
            g.value = g.liters * FASStorage.unitPrice(g.fillTypeIndex)
        end
        F.sortBy(data.groups, function(g) return g.value end, true)

        for ft, g in pairs(goods) do
            g.key = tostring(ft)
            g.title = F.getFillTypeTitle(ft)
            g.price = FASStorage.unitPrice(ft)
            g.value = g.liters * g.price
            F.sortBy(g.where, function(w) return w.liters end, true)
            data.totals[ft] = g.liters
            table.insert(data.goods, g)
            data.goodByKey[g.key] = g
        end
        F.sortBy(data.goods, function(g) return g.value end, true)
        F.sortBy(data.locations, function(l) return F.lower(l.name) end)
        F.sortBy(data.bunkers, function(b) return FASStorage.STATE_ORDER[b.state] or 9 end)
        return data
    end)
end

-- shared interface: {[fillTypeIndex] = liters} of everything the farm holds
function FASStorage.getTotals()
    return FASStorage.collect().totals
end

function FASStorage.getLocations()
    return FASStorage.collect().locations
end

function FASStorage.getBunkers()
    return FASStorage.collect().bunkers
end

function FASStorage.getGoods()
    return FASStorage.collect().goods
end

function FASStorage.getObjectGroups()
    return FASStorage.collect().groups
end

function FASStorage.locationByKey(key)
    return FASStorage.collect().locationByKey[key]
end

function FASStorage.bunkerByKey(key)
    return FASStorage.collect().bunkerByKey[key]
end

function FASStorage.goodByKey(key)
    return FASStorage.collect().goodByKey[key]
end

function FASStorage.groupByKey(key)
    return FASStorage.collect().groupByKey[key]
end

-- a silo or silo extension that counts for the "almost full" alert
function FASStorage.isSilo(location)
    return location.kind == "silo" or location.kind == "extension"
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------------------------------------------------

FASData.registerAlertSource("storage", function()
    local alerts = {}
    local data = FASStorage.collect()
    for _, location in ipairs(data.locations) do
        if FASStorage.isSilo(location) and location.capacity > 0 and location.fullest >= FASStorage.FULL_SHARE then
            table.insert(alerts, {key = "store_full_" .. location.key, severity = FASData.SEVERITY_WARN, module = "storage",
                tab = "locations", rowKey = location.key, icon = "silo", title = T("store_alertFull", location.name),
                text = T("store_alertFullText", F.formatPercent(location.fullest),
                         F.formatVolumeShort(math.max(location.capacity - location.used, 0)))})
        end
    end
    for _, bunker in ipairs(data.bunkers) do
        if bunker.state == "ready" then
            table.insert(alerts, {key = "store_ready_" .. bunker.key, severity = FASData.SEVERITY_WARN, module = "storage",
                tab = "bunkers", rowKey = bunker.key, icon = "silo", title = T("store_alertReady", bunker.name),
                text = T("store_alertReadyText", F.formatVolumeShort(bunker.fillLevel), F.getFillTypeTitle(bunker.fillTypeIndex))})
        end
    end
    return alerts
end)
