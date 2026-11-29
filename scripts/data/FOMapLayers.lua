-- FOMapLayers: what the map shows besides the game's own data layer, and the player's choices for it.
--   overlay switches (per player, FOSettings group "map"): field borders, field numbers, field areas, ownership tint,
--     buildings, machines, pins, "needs attention" marks, active work
--   field filter (per player, setting mapFieldFilter): all / own / needing work / one crop. It lays a dark veil over the
--     farmlands of the other fields on every layer and leaves those fields out of labels, marks and lists
--   own density overlays, the engine's "density map visualization" overlays (the kind the game's MapOverlayGenerator
--     makes): Precision Farming pH / nitrogen / soil type / yield potential / soil samples, ownership tint, filter veil
--   objects: the farm's buildings and every selling point, production and animal building; the game's map target
--   active work: own machines working on a field right now (a helper, or a player with a lowered / running implement)
--   measure tool: points clicked on the map; length of the line and area of the polygon
--
-- Engine / game API (VS = game source scratchpad/gs/dataS/scripts, file:line; INF = inferred; UNV = unverified):
--   createDensityMapVisualizationOverlay(name, resX, resY)            VS MapOverlayGenerator.lua:62
--   resetDensityMapVisualizationOverlay(id), generateDensityMapVisualizationOverlay(id),
--   getIsDensityMapVisualizationOverlayReady(id), setOverlayColor(id, r, g, b, a), delete(id)
--                                                                        VS MapOverlayGenerator.lua:399, 470-478, 549, 92
--   setDensityMapVisualizationOverlayStateColor(id, mapId, maskMapId, maskBits, firstChannel, numChannels, value, r, g, b)
--     VS MapOverlayGenerator.lua:259, 330, 406 (names verified there; the argument meaning is INF from those calls:
--     maskMapId 0 = no mask map / the same map, a pixel shows when (mask map value AND maskBits) ~= 0; a mask map of
--     another size than the data map (PF maps with the field ground map) is used like the game's lime layer: INF)
--   fieldGroundSystem:getDensityMapData(FieldDensityMap.GROUND_TYPE) -> mapId, firstChannel, numChannels
--                                                                        VS MapOverlayGenerator.lua:252
--   g_farmlandManager:getLocalMap(), :getFarmlands() (by id), :getFarmlandOwner(id), getBitVectorMapNumChannels(map),
--     FarmlandManager.NOT_BUYABLE_FARM_ID                               VS MapOverlayGenerator.lua:396-410
--   farm:getColor()                                                     VS MapOverlayGenerator.lua:413
--   placeable.spec_<name> (sellingStation, productionPoint, husbandryAnimals, silo, workshop, farmhouse, ...): the spec
--     tables of placeables/specializations/Placeable<Name>.lua (VS file names; field names INF from the spec names)
--   placeable:getHotspot(index), hotspot:getWorldPosition()            VS PlaceableHotspots.lua:159, IngameMap.lua:807
--   g_currentMission:setMapTargetHotspot(hotspot | nil), .currentMapTargetHotspot   VS TourIconsMobile.lua:278, IngameMap.lua:336
--   storageSystem:getUnloadingStations(), station.owningPlaceable / .isSellingPoint / .hideFromPricesMenu / :getName()
--                                                                        VS PlaceableSilo.lua:330 (see FOMarket's header)
--   vehicle:getRootVehicle(), :getChildVehicles(), :getLastSpeed() (km/h), :getIsAIActive(), :getIsLowered(default)
--                                                                        VS Vehicle.lua:3010, 3022, 2587, 3926, 2696
--   vehicle:getIsTurnedOn()                                             VS TurnOnVehicle.lua:488
--   vehicle:getIsControlled()                                           UNV (Enterable; used the same way in FOViewMap)
--   field:getPolygonPoints() (nodes) + getWorldTranslation              VS FieldManager.lua:138-139

FOMapLayers = FOMapLayers or {}
FOMapLayers.URGENT = 60            -- a need with this priority or more is "needs attention" (FOFields priorities)
FOMapLayers.RES = 1024             -- pixels of our density overlays
FOMapLayers.PF_TTL = 60000         -- Precision Farming layers are drawn again after this time
FOMapLayers.FARMLAND_TTL = 30000
FOMapLayers.MAX_MEASURE = 60
FOMapLayers.legendPage = "legend"  -- "legend" | "overlays" | "filter" (the map's legend panel)
FOMapLayers.filterCrop = nil       -- fruit type name for the "crop" filter
FOMapLayers.measure = {active = false, points = {}}
FOMapLayers.slots = {}

local T = function(key, ...) return FarmOps.text(key, ...) end

---------------------------------------------------------------------------------------------------------------------
-- Overlay switches and the field filter (per player)
---------------------------------------------------------------------------------------------------------------------

FOMapLayers.TOGGLES = {
    {id = "borders", key = "mapShowBorders", default = true, icon = "frame", color = "accent"},
    {id = "numbers", key = "mapShowNumbers", default = true, icon = "field", color = "text"},
    {id = "areas", key = "mapShowAreas", default = false, icon = "box", color = "dim"},
    {id = "ownership", key = "mapShowOwnership", default = false, icon = "lock", color = "good"},
    {id = "buildings", key = "mapShowBuildings", default = true, icon = "factory", color = "info"},
    {id = "machines", key = "mapShowMachines", default = false, icon = "tractor", color = "good"},
    {id = "pins", key = "mapShowPins", default = true, icon = "pin", color = "info"},
    {id = "attention", key = "mapShowAttention", default = true, icon = "warn", color = "warn"},
    {id = "active", key = "mapShowActive", default = true, icon = "work", color = "good"},
}
FOMapLayers.toggleById = {}
FOMapLayers.FILTERS = {"all", "own", "work", "crop"}

for _, toggle in ipairs(FOMapLayers.TOGGLES) do
    FOMapLayers.toggleById[toggle.id] = toggle
    FOSettings.register({key = toggle.key, kind = "bool", default = toggle.default, group = "map"})
end
FOSettings.register({key = "mapFieldFilter", kind = "choice", default = "all", choices = FOMapLayers.FILTERS, group = "map",
    show = function(v) return T("map_filter_" .. tostring(v)) end})

function FOMapLayers.isOn(id)
    local toggle = FOMapLayers.toggleById[id]
    if toggle == nil then
        return false
    end
    local value = FOSettings.get(toggle.key)
    if value == nil then
        return toggle.default
    end
    return value == true
end

function FOMapLayers.toggle(id)
    local toggle = FOMapLayers.toggleById[id]
    if toggle ~= nil then
        FOSettings.set(toggle.key, not FOMapLayers.isOn(id))
    end
end

-- {borders = bool, numbers = bool, ...}
function FOMapLayers.getOverlays()
    local o = {}
    for _, toggle in ipairs(FOMapLayers.TOGGLES) do
        o[toggle.id] = FOMapLayers.isOn(toggle.id)
    end
    return o
end

-- the crops growing on fields (own fields first), {{name, title, index}, ...} by title
function FOMapLayers.cropChoices()
    local seen, list = {}, {}
    for _, info in ipairs(FOFields.getAll()) do
        local crop = info.crop
        if crop ~= nil and crop.name ~= nil and not seen[crop.name] then
            seen[crop.name] = true
            table.insert(list, {name = crop.name, title = crop.title or crop.name, index = crop.index})
        end
    end
    FarmOps.sortBy(list, function(c) return FarmOps.lower(c.title) end)
    return list
end

-- mode, cropName (the "crop" filter falls back to "all" when no field has a crop)
function FOMapLayers.getFilter()
    local mode = FOSettings.get("mapFieldFilter") or "all"
    if mode ~= "crop" then
        return mode, nil
    end
    local choices = FOMapLayers.cropChoices()
    for _, c in ipairs(choices) do
        if c.name == FOMapLayers.filterCrop then
            return mode, c.name
        end
    end
    if choices[1] ~= nil then
        FOMapLayers.filterCrop = choices[1].name
        return mode, choices[1].name
    end
    return "all", nil
end

function FOMapLayers.setFilter(mode)
    FOSettings.set("mapFieldFilter", mode)
    FOData.invalidate("map.veilKey")
end

-- the next crop for the crop filter
function FOMapLayers.nextCrop()
    local choices = FOMapLayers.cropChoices()
    if #choices == 0 then
        return nil
    end
    local index = 0
    for i, c in ipairs(choices) do
        if c.name == FOMapLayers.filterCrop then
            index = i
        end
    end
    FOMapLayers.filterCrop = choices[index % #choices + 1].name
    FOData.invalidate("map.veilKey")
    return FOMapLayers.filterCrop
end

-- the most urgent need of an own field when it needs attention now, else nil
function FOMapLayers.urgentNeed(info)
    if info == nil or not info.isOwn then
        return nil
    end
    local need = info.topNeed or (info.needs ~= nil and info.needs[1]) or nil
    if need ~= nil and (need.priority or 0) >= FOMapLayers.URGENT then
        return need
    end
    return nil
end

function FOMapLayers.matches(info, mode, crop)
    if info == nil then
        return false
    end
    if mode == "own" then
        return info.isOwn == true
    elseif mode == "work" then
        return info.isOwn == true and info.needs ~= nil and #info.needs > 0
    elseif mode == "crop" then
        return info.crop ~= nil and info.crop.name == crop
    end
    return true
end

function FOMapLayers.cropTitle(name)
    local crop = name ~= nil and FOCrops ~= nil and FOCrops.byName ~= nil and FOCrops.byName(name) or nil
    return crop ~= nil and crop.title or tostring(name or "-")
end

function FOMapLayers.filterText(mode, crop)
    if mode == "crop" then
        return T("map_filterCrop", FOMapLayers.cropTitle(crop))
    end
    return T("map_filter_" .. tostring(mode))
end

-- the fields the filter shows
function FOMapLayers.filteredFields()
    local mode, crop = FOMapLayers.getFilter()
    local list = {}
    for _, info in ipairs(FOFields.getAll()) do
        if FOMapLayers.matches(info, mode, crop) then
            table.insert(list, info)
        end
    end
    return list, mode, crop
end

---------------------------------------------------------------------------------------------------------------------
-- Field outlines (corner points, world x / z), read once per field
---------------------------------------------------------------------------------------------------------------------

-- Field infos come from FOFields, changed by the field areas work (FOFieldAreas.postProcess): an own drawn field has
-- isCustom = true, polygon = {{x, z}, ...} and no game field; a merged lead lists members (field ids) and
-- memberFarmlandIds; any own field may carry label (text) and labelColor (a theme role).

FOMapLayers.outlines = setmetatable({}, {__mode = "k"})     -- game field -> points
FOMapLayers.polygons = setmetatable({}, {__mode = "k"})     -- drawn polygon table -> points

local function gamePolygon(field)
    if field == nil then
        return nil
    end
    local points = FOMapLayers.outlines[field]
    if points ~= nil then
        return points
    end
    points = {}
    local nodes = field.getPolygonPoints ~= nil and field:getPolygonPoints() or field.polygonPoints or {}
    if getWorldTranslation ~= nil then
        for _, node in ipairs(nodes) do
            local x, _, z = getWorldTranslation(node)
            if x ~= nil then
                table.insert(points, {x, z})
            end
        end
    end
    FOMapLayers.outlines[field] = points
    return points
end

local function drawnPolygon(polygon)
    local points = FOMapLayers.polygons[polygon]
    if points ~= nil then
        return points
    end
    points = {}
    for _, p in ipairs(polygon) do
        if type(p) == "table" and p[1] ~= nil and p[2] ~= nil then
            table.insert(points, {p[1], p[2]})
        end
    end
    FOMapLayers.polygons[polygon] = points
    return points
end

-- every outline of a field: {{{x, z}, ...}, ...} (a merged field has one per member)
function FOMapLayers.outlinesOf(info)
    local list = {}
    if info == nil then
        return list
    end
    if type(info.polygon) == "table" then
        table.insert(list, drawnPolygon(info.polygon))
        return list
    end
    local areas = FOFieldAreas
    if info.merged and type(info.members) == "table" and areas ~= nil and areas.gameField ~= nil then
        for _, id in ipairs(info.members) do
            local points = gamePolygon(areas.gameField(id))
            if points ~= nil and #points >= 3 then
                table.insert(list, points)
            end
        end
        if #list > 0 then
            return list
        end
    end
    local points = gamePolygon(info.field)
    if points ~= nil then
        table.insert(list, points)
    end
    return list
end

-- the field's (first) outline
function FOMapLayers.outlinePoints(info)
    return FOMapLayers.outlinesOf(info)[1] or {}
end

-- point in polygon (even-odd rule)
function FOMapLayers.insidePolygon(points, x, z)
    local inside = false
    local n = #points
    local j = n
    for i = 1, n do
        local xi, zi = points[i][1], points[i][2]
        local xj, zj = points[j][1], points[j][2]
        if (zi > z) ~= (zj > z) and x < (xj - xi) * (z - zi) / (zj - zi) + xi then
            inside = not inside
        end
        j = i
    end
    return inside
end

-- the field info of a farmland: its own field, or the merged field it is a member of
function FOMapLayers.fieldOfFarmland(farmlandId)
    if farmlandId == nil or farmlandId == 0 then
        return nil
    end
    local merged = nil
    for _, info in ipairs(FOFields.getAll()) do
        if info.farmlandId == farmlandId and not info.isCustom then
            return info
        end
        if merged == nil and type(info.memberFarmlandIds) == "table" then
            for _, id in ipairs(info.memberFarmlandIds) do
                if id == farmlandId then
                    merged = info
                end
            end
        end
    end
    return merged
end

-- the field under a world point: an own drawn field, else the field of the farmland there (merged: the lead)
function FOMapLayers.fieldAt(x, z)
    if x == nil then
        return nil
    end
    for _, info in ipairs(FOFields.getAll()) do
        if type(info.polygon) == "table" and #info.polygon >= 3 and FOMapLayers.insidePolygon(drawnPolygon(info.polygon), x, z) then
            return info
        end
    end
    if g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil then
        return FOMapLayers.fieldOfFarmland(g_farmlandManager:getFarmlandIdAtWorldPosition(x, z))
    end
    return nil
end

-- the farmlands a field covers (for the filter veil)
function FOMapLayers.farmlandsOf(info)
    local list = {}
    if info.farmlandId ~= nil and not info.isCustom then
        table.insert(list, info.farmlandId)
    end
    if type(info.memberFarmlandIds) == "table" then
        for _, id in ipairs(info.memberFarmlandIds) do
            table.insert(list, id)
        end
    end
    if info.isCustom and info.x ~= nil and g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil then
        local id = g_farmlandManager:getFarmlandIdAtWorldPosition(info.x, info.z)
        if id ~= nil and id > 0 then
            table.insert(list, id)
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- Directions and distances
---------------------------------------------------------------------------------------------------------------------

local DIRS = {"N", "NE", "E", "SE", "S", "SW", "W", "NW"}

-- compass direction from one point to another (north = -z, like the game's map)
function FOMapLayers.direction(fromX, fromZ, toX, toZ)
    if fromX == nil or toX == nil then
        return ""
    end
    local dx, dz = toX - fromX, toZ - fromZ
    if math.abs(dx) < 1 and math.abs(dz) < 1 then
        return ""
    end
    local angle = math.deg(math.atan2(dx, -dz))
    if angle < 0 then
        angle = angle + 360
    end
    local index = math.floor((angle + 22.5) / 45) % 8 + 1
    return T("map_dir" .. DIRS[index])
end

---------------------------------------------------------------------------------------------------------------------
-- Active work: own machines working on a field now
---------------------------------------------------------------------------------------------------------------------

local function childrenOf(vehicle)
    local root = vehicle.getRootVehicle ~= nil and vehicle:getRootVehicle() or vehicle
    local list = root ~= nil and root.getChildVehicles ~= nil and root:getChildVehicles() or nil
    if type(list) ~= "table" or #list == 0 then
        list = {vehicle}
    end
    return list
end
FOMapLayers.childrenOf = childrenOf

-- an implement (or the machine itself) is working: turned on, or lowered while the machine moves
function FOMapLayers.isWorking(vehicle)
    local speed = vehicle.getLastSpeed ~= nil and vehicle:getLastSpeed() or 0
    for _, v in ipairs(childrenOf(vehicle)) do
        if v.getIsTurnedOn ~= nil and v:getIsTurnedOn() then
            return true
        end
        if v ~= vehicle and v.getIsLowered ~= nil and v:getIsLowered(false) and speed > 0.5 then
            return true
        end
    end
    return false
end

-- {list = {{vehicle, name, ai, x, z, fieldId}}, byField = {[fieldId] = entry}}
function FOMapLayers.getActiveWork()
    return FOData.cached("map.activeWork", 2000, function()
        local result = {list = {}, byField = {}}
        local farmId = FarmOps.getFarmId()
        for _, vehicle in ipairs(FOData.getVehicles()) do
            local own = vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() == farmId
            local attached = vehicle.getAttacherVehicle ~= nil and vehicle:getAttacherVehicle() ~= nil
            if own and not attached and vehicle.rootNode ~= nil and vehicle.spec_pallet == nil and getWorldTranslation ~= nil then
                local ai = vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive() == true
                local controlled = vehicle.getIsControlled ~= nil and vehicle:getIsControlled() == true
                if ai or (controlled and FOMapLayers.isWorking(vehicle)) then
                    local x, _, z = getWorldTranslation(vehicle.rootNode)
                    local info = FOMapLayers.fieldAt(x, z)
                    if info ~= nil then
                        local entry = {vehicle = vehicle, ai = ai, x = x, z = z, fieldId = info.id,
                                       name = vehicle.getFullName ~= nil and vehicle:getFullName() or "?"}
                        table.insert(result.list, entry)
                        result.byField[info.id] = result.byField[info.id] or entry
                    end
                end
            end
        end
        return result
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Objects: buildings, selling points, productions, animal buildings
---------------------------------------------------------------------------------------------------------------------

-- kind, specs (any of them), public = listed whoever owns it
FOMapLayers.OBJECT_KINDS = {
    {kind = "sell", specs = {"spec_sellingStation"}, icon = "coins", color = "accent", public = true},
    {kind = "production", specs = {"spec_productionPoint", "spec_factory"}, icon = "factory", color = "info", public = true},
    {kind = "animals", specs = {"spec_husbandryAnimals", "spec_husbandry"}, icon = "animal", color = "good", public = true},
    {kind = "workshop", specs = {"spec_workshop"}, icon = "wrench", color = "warn", public = true},
    {kind = "shop", specs = {"spec_buyingStation", "spec_palletBuyingStation", "spec_vehicleBuyingStation"}, icon = "market",
     color = "violet", public = true},
    {kind = "storage", specs = {"spec_silo", "spec_siloExtension", "spec_bunkerSilo", "spec_objectStorage", "spec_manureHeap"},
     icon = "silo", color = "lime", mapOwned = true},
    {kind = "farmhouse", specs = {"spec_farmhouse"}, icon = "home", color = "text"},
    {kind = "greenhouse", specs = {"spec_greenhouse", "spec_beehive"}, icon = "leaf", color = "good"},
    {kind = "energy", specs = {"spec_solarPanels", "spec_windTurbine", "spec_incomePerHour"}, icon = "bolt", color = "warn"},
}
FOMapLayers.kindInfo = {}
for _, k in ipairs(FOMapLayers.OBJECT_KINDS) do
    FOMapLayers.kindInfo[k.kind] = k
end
FOMapLayers.kindInfo.other = {kind = "other", icon = "box", color = "dim"}
local SKIP_SPECS = {"spec_fence", "spec_newFence"}

local function kindOf(placeable)
    for _, k in ipairs(FOMapLayers.OBJECT_KINDS) do
        for _, spec in ipairs(k.specs) do
            if placeable[spec] ~= nil then
                return k
            end
        end
    end
    return FOMapLayers.kindInfo.other
end

local function hotspotOf(placeable)
    if placeable == nil or placeable.spec_hotspots == nil or placeable.getHotspot == nil then
        return nil
    end
    return placeable:getHotspot(1)
end

local function positionOf(placeable, hotspot)
    if hotspot ~= nil and hotspot.getWorldPosition ~= nil then
        local x, z = hotspot:getWorldPosition()
        if x ~= nil and z ~= nil then
            return x, z
        end
    end
    return FOData.getPlaceablePosition(placeable)
end

local function ownerOf(placeable)
    if placeable ~= nil and placeable.getOwnerFarmId ~= nil then
        return placeable:getOwnerFarmId() or 0
    end
    return 0
end

-- every object: {key, placeable, station, name, kind, icon, color, ownerFarmId, own, x, z, hotspot}
function FOMapLayers.getObjects()
    return FOData.cached("map.objects", 5000, function()
        local farmId = FarmOps.getFarmId()
        local list, seen, keys = {}, {}, {}
        local function add(placeable, station, forcedKind)
            if placeable == nil or seen[placeable] then
                return
            end
            for _, spec in ipairs(SKIP_SPECS) do
                if placeable[spec] ~= nil then
                    return
                end
            end
            local kind = kindOf(placeable)
            if kind.kind == "other" and forcedKind ~= nil then
                kind = forcedKind
            end
            local owner = ownerOf(placeable)
            local own = farmId ~= nil and farmId > 0 and owner == farmId
            if not own and not kind.public and not (kind.mapOwned and owner == 0) then
                return
            end
            local hotspot = hotspotOf(placeable)
            local x, z = positionOf(placeable, hotspot)
            if x == nil then
                return
            end
            seen[placeable] = true
            local name = FOData.getPlaceableName(placeable)
            if (name == nil or name == "?") and station ~= nil and station.getName ~= nil then
                name = station:getName() or name
            end
            local key = "o" .. FOData.getPlaceableKey(placeable)
            if keys[key] then
                key = key .. "_" .. tostring(#list + 1)
            end
            keys[key] = true
            table.insert(list, {key = key, placeable = placeable, station = station, name = name or "?", kind = kind.kind,
                icon = kind.icon, color = kind.color, ownerFarmId = owner, own = own, x = x, z = z, hotspot = hotspot})
        end
        -- selling stations first: they know their station (prices)
        local storage = g_currentMission ~= nil and g_currentMission.storageSystem or nil
        local stations = storage ~= nil and storage.getUnloadingStations ~= nil and storage:getUnloadingStations() or {}
        for _, station in pairs(stations) do
            if type(station) == "table" and station.isSellingPoint and station.owningPlaceable ~= nil
                and not station.hideFromPricesMenu then
                add(station.owningPlaceable, station, FOMapLayers.kindInfo.sell)
            end
        end
        for _, placeable in ipairs(FOData.getPlaceables()) do
            add(placeable, nil, nil)
        end
        return list
    end)
end

function FOMapLayers.objectByKey(key)
    for _, obj in ipairs(FOMapLayers.getObjects()) do
        if obj.key == key then
            return obj
        end
    end
    return nil
end

function FOMapLayers.ownerText(obj)
    if obj == nil or obj.ownerFarmId == nil or obj.ownerFarmId == 0 then
        return T("map_ownerMap")
    end
    if obj.own then
        return T("map_ownerYou")
    end
    local farm = FarmOps.getFarm(obj.ownerFarmId)
    return farm ~= nil and farm.name or T("ui_farmN", obj.ownerFarmId)
end

function FOMapLayers.canTarget(obj)
    return obj ~= nil and obj.hotspot ~= nil and g_currentMission ~= nil and g_currentMission.setMapTargetHotspot ~= nil
end

function FOMapLayers.isTarget(obj)
    return obj ~= nil and obj.hotspot ~= nil and g_currentMission ~= nil and g_currentMission.currentMapTargetHotspot == obj.hotspot
end

-- puts the game's map target (GPS flag) on the object, or takes it off again; returns ok, isSetNow
function FOMapLayers.setTarget(obj)
    if not FOMapLayers.canTarget(obj) then
        return false, false
    end
    if FOMapLayers.isTarget(obj) then
        g_currentMission:setMapTargetHotspot(nil)
        return true, false
    end
    g_currentMission:setMapTargetHotspot(obj.hotspot)
    return true, true
end

---------------------------------------------------------------------------------------------------------------------
-- Our density overlays (two pictures per slot: the new one is built while the old one is still shown)
---------------------------------------------------------------------------------------------------------------------

function FOMapLayers.canDraw()
    return createDensityMapVisualizationOverlay ~= nil and resetDensityMapVisualizationOverlay ~= nil
        and setDensityMapVisualizationOverlayStateColor ~= nil and generateDensityMapVisualizationOverlay ~= nil
        and getIsDensityMapVisualizationOverlayReady ~= nil
end

local function createOverlay(name)
    local id = createDensityMapVisualizationOverlay("farmOps_" .. name, FOMapLayers.RES, FOMapLayers.RES)
    if id == nil or id == 0 then
        return nil
    end
    return id
end

FOMapLayers.BUILD_TIMEOUT = 20000

local function finishBuilding(slot)
    if slot.building == nil then
        return
    end
    local t = g_time or 0
    if getIsDensityMapVisualizationOverlayReady(slot.ids[slot.building]) then
        slot.front = slot.building
        slot.key = slot.buildKey
        slot.time = t
        slot.building = nil
        FOMapLayers.busy = nil
    elseif t - (slot.buildStart or t) > FOMapLayers.BUILD_TIMEOUT then
        -- never finished: give up this picture, try again later
        slot.building = nil
        slot.time = t
        FOMapLayers.busy = nil
    end
end

-- the overlay id of slot `name` showing `key`, or nil while it isn't ready; builds it when the key changed or the
-- picture is older than ttl. build(overlayId) sets the colours and returns false when there is nothing to draw.
function FOMapLayers.request(name, key, ttl, alpha, build)
    if not FOMapLayers.canDraw() or key == nil then
        return nil
    end
    local slot = FOMapLayers.slots[name]
    if slot == nil then
        slot = {ids = {}, front = nil}
        FOMapLayers.slots[name] = slot
    end
    finishBuilding(slot)
    local t = g_time or 0
    local stale = slot.key ~= key or (ttl ~= nil and slot.time ~= nil and t - slot.time > ttl)
    if stale and slot.building == nil and (FOMapLayers.busy == nil or FOMapLayers.busy == name) then
        local back = slot.front == 1 and 2 or 1
        if slot.ids[back] == nil then
            slot.ids[back] = createOverlay(name .. back)
        end
        local id = slot.ids[back]
        if id == nil then
            return nil
        end
        resetDensityMapVisualizationOverlay(id)
        if setOverlayColor ~= nil then
            setOverlayColor(id, 1, 1, 1, alpha or 1)
        end
        if build(id) == false then
            -- nothing to draw for this key
            slot.front, slot.key, slot.time = nil, key, t
            return nil
        end
        generateDensityMapVisualizationOverlay(id)
        slot.building, slot.buildKey, slot.buildStart = back, key, t
        FOMapLayers.busy = name
        finishBuilding(slot)
    end
    if slot.front ~= nil and slot.key == key then
        return slot.ids[slot.front]
    end
    return nil
end

function FOMapLayers.isBuilding()
    return FOMapLayers.busy ~= nil
end

-- forget the pictures (drawn again the next time they are shown)
function FOMapLayers.invalidate()
    for _, slot in pairs(FOMapLayers.slots) do
        slot.time = -math.huge
    end
end

function FOMapLayers.update()
    for _, slot in pairs(FOMapLayers.slots) do
        finishBuilding(slot)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Colours (linear GUI colours, as the overlays and the legend swatches take them)
---------------------------------------------------------------------------------------------------------------------

local function linear(c)
    local r, g, b = FarmOps.getColor(c)
    return {r, g, b}
end

function FOMapLayers.phColor(ph)
    if ph >= 7.3 then
        return linear("info")
    end
    return linear(FarmOps.levelColor((ph - 5.0) / 1.6))
end

function FOMapLayers.nitrogenColor(kg)
    if kg > 220 then
        return linear("info")
    end
    return linear(FarmOps.levelColor(kg / 160))
end

function FOMapLayers.yieldColor(y)
    return linear(FarmOps.levelColor((y - 0.8) / 0.4))
end

function FOMapLayers.sampleColor(value, max, lab)
    if value == 0 then
        return linear("bad")
    elseif value == 1 then
        return linear("warn")
    elseif value >= lab then
        return linear("info")
    end
    local t = max > 2 and (value - 2) / (max - 2) or 1
    return linear(FarmOps.levelColor(0.55 + 0.45 * t))
end

---------------------------------------------------------------------------------------------------------------------
-- Masks: field ground (only field pixels) and sampled areas
---------------------------------------------------------------------------------------------------------------------

local function fieldMask()
    local mission = g_currentMission
    local system = mission ~= nil and mission.fieldGroundSystem or nil
    if system == nil or system.getDensityMapData == nil or FieldDensityMap == nil or FieldDensityMap.GROUND_TYPE == nil then
        return 0, 0
    end
    local mapId, first, num = system:getDensityMapData(FieldDensityMap.GROUND_TYPE)
    if mapId == nil or first == nil or num == nil then
        return 0, 0
    end
    return mapId, (2 ^ num - 1) * 2 ^ first
end
FOMapLayers.fieldMask = fieldMask

-- cover map values 2 and more (a sample was analysed): all channel bits but the lowest
local function sampledMask(cover)
    if cover == nil or cover.num < 2 then
        return 0, 0
    end
    return cover.map, (2 ^ cover.num - 2) * 2 ^ cover.first
end

---------------------------------------------------------------------------------------------------------------------
-- Precision Farming layers
---------------------------------------------------------------------------------------------------------------------

FOMapLayers.PF_LAYERS = {"ph", "nitrogen", "soilType", "yield", "samples"}

local function yieldByFarmland()
    if g_farmlandManager == nil or g_farmlandManager.getFarmlands == nil then
        return nil
    end
    local any = false
    for _, farmland in pairs(g_farmlandManager:getFarmlands() or {}) do
        if type(farmland) == "table" and type(farmland.yieldPotential) == "number" then
            any = true
        end
    end
    return any
end

local function setState(id, mapId, maskMap, maskBits, first, num, value, c)
    setDensityMapVisualizationOverlayStateColor(id, mapId, maskMap, maskBits, first, num, value, c[1], c[2], c[3])
end

local PF_BUILD = {}

PF_BUILD.ph = function(id, maps)
    local ph = maps.ph
    local values = FOPF.phTable()
    if ph == nil or #values == 0 then
        return false
    end
    local maskMap, maskBits = sampledMask(maps.cover)
    for _, e in ipairs(values) do
        setState(id, ph.map, maskMap, maskBits, ph.first, ph.num, e.value, FOMapLayers.phColor(e.real))
    end
end

PF_BUILD.nitrogen = function(id, maps)
    local n = maps.nitrogen
    local values = FOPF.nitrogenTable()
    if n == nil or #values == 0 then
        return false
    end
    local maskMap, maskBits = sampledMask(maps.cover)
    for _, e in ipairs(values) do
        setState(id, n.map, maskMap, maskBits, n.first, n.num, e.value, FOMapLayers.nitrogenColor(e.real))
    end
end

PF_BUILD.soilType = function(id, maps)
    local soil = maps.soil
    local types = FOPF.soilTypes()
    if soil == nil or #types == 0 then
        return false
    end
    local maskMap, maskBits = fieldMask()
    for _, s in ipairs(types) do
        setState(id, soil.map, maskMap, maskBits, soil.first, soil.num, s.value, s.color or linear("dim"))
    end
end

PF_BUILD.yield = function(id, maps)
    local maskMap, maskBits = fieldMask()
    if yieldByFarmland() and g_farmlandManager.getLocalMap ~= nil and getBitVectorMapNumChannels ~= nil then
        local map = g_farmlandManager:getLocalMap()
        if map == nil then
            return false
        end
        local num = getBitVectorMapNumChannels(map)
        for k, farmland in pairs(g_farmlandManager:getFarmlands() or {}) do
            if type(farmland) == "table" and type(farmland.yieldPotential) == "number" then
                setState(id, map, maskMap, maskBits, 0, num, farmland.id or k, FOMapLayers.yieldColor(farmland.yieldPotential))
            end
        end
        return
    end
    local soil = maps.soil
    if soil == nil then
        return false
    end
    local any = false
    for _, s in ipairs(FOPF.soilTypes()) do
        local y = FOPF.yieldBySoil(s.index)
        if y ~= nil then
            any = true
            setState(id, soil.map, maskMap, maskBits, soil.first, soil.num, s.value, FOMapLayers.yieldColor(y))
        end
    end
    if not any then
        return false
    end
end

PF_BUILD.samples = function(id, maps)
    local cover = maps.cover
    if cover == nil then
        return false
    end
    local maskMap, maskBits = fieldMask()
    for value = 0, cover.lab do
        setState(id, cover.map, maskMap, maskBits, cover.first, cover.num, value, FOMapLayers.sampleColor(value, cover.max, cover.lab))
    end
end

-- the overlay id of a Precision Farming layer when it is ready
function FOMapLayers.requestPF(kind)
    local maps = FOPF.getMaps()
    local build = PF_BUILD[kind]
    if maps == nil or build == nil then
        return nil
    end
    return FOMapLayers.request("pf", "pf_" .. kind, FOMapLayers.PF_TTL, 0.8, function(id) return build(id, maps) end)
end

-- the legend of a Precision Farming layer: {entries = {{text, color, icon}}, message}
function FOMapLayers.pfLegend(kind)
    if not FOPF.isActive() then
        return {entries = {}, message = T("map_pfOff")}
    end
    local entries = {}
    if kind == "ph" then
        for _, b in ipairs({{5.4, "< 5.5"}, {5.8, "5.5 - 6.0"}, {6.3, "6.0 - 6.5"}, {6.8, "6.5 - 7.0"}, {7.5, "> 7.2"}}) do
            table.insert(entries, {text = "pH " .. b[2], color = FOMapLayers.phColor(b[1])})
        end
        table.insert(entries, {text = T("map_pfNeedsSample"), color = "faint", icon = "info"})
    elseif kind == "nitrogen" then
        for _, b in ipairs({{20, "< 40"}, {60, "40 - 80"}, {100, "80 - 120"}, {140, "120 - 160"}, {190, "160 - 220"}, {240, "> 220"}}) do
            table.insert(entries, {text = T("map_kgN", b[2]), color = FOMapLayers.nitrogenColor(b[1])})
        end
        table.insert(entries, {text = T("map_pfNeedsSample"), color = "faint", icon = "info"})
    elseif kind == "soilType" then
        for _, s in ipairs(FOPF.soilTypes()) do
            table.insert(entries, {text = s.name, color = s.color or "dim"})
        end
    elseif kind == "yield" then
        for _, b in ipairs({{0.82, "< 85 %"}, {0.9, "85 - 95 %"}, {1.0, "95 - 105 %"}, {1.1, "105 - 115 %"}, {1.2, "> 115 %"}}) do
            table.insert(entries, {text = b[2], color = FOMapLayers.yieldColor(b[1])})
        end
        if not yieldByFarmland() then
            table.insert(entries, {text = T("map_yieldBySoil"), color = "faint", icon = "info"})
        end
    elseif kind == "samples" then
        local maps = FOPF.getMaps()
        local cover = maps ~= nil and maps.cover or {max = 7, lab = 8}
        table.insert(entries, {text = T("map_samplesNone"), color = FOMapLayers.sampleColor(0, cover.max, cover.lab)})
        table.insert(entries, {text = T("map_samplesOld"), color = FOMapLayers.sampleColor(1, cover.max, cover.lab)})
        table.insert(entries, {text = T("map_samplesLegendFew"), color = FOMapLayers.sampleColor(2, cover.max, cover.lab)})
        table.insert(entries, {text = T("map_samplesLegendFresh"), color = FOMapLayers.sampleColor(cover.max, cover.max, cover.lab)})
        table.insert(entries, {text = T("map_samplesLab"), color = FOMapLayers.sampleColor(cover.lab, cover.max, cover.lab)})
    end
    local message = nil
    if not FOMapLayers.canDraw() then
        message = T("map_pfNoDraw")
    elseif FOPF.getMaps() == nil then
        message = T("map_pfOff")
    end
    return {entries = entries, message = message}
end

---------------------------------------------------------------------------------------------------------------------
-- Farmland overlays: ownership tint and the filter veil
---------------------------------------------------------------------------------------------------------------------

local function farmlandMap()
    if g_farmlandManager == nil or g_farmlandManager.getLocalMap == nil or getBitVectorMapNumChannels == nil then
        return nil
    end
    local map = g_farmlandManager:getLocalMap()
    if map == nil then
        return nil
    end
    return map, getBitVectorMapNumChannels(map)
end

local function farmlandList()
    local list = {}
    if g_farmlandManager == nil or g_farmlandManager.getFarmlands == nil then
        return list
    end
    for k, farmland in pairs(g_farmlandManager:getFarmlands() or {}) do
        if type(farmland) == "table" then
            table.insert(list, {id = farmland.id or k, farmland = farmland})
        end
    end
    table.sort(list, function(a, b) return a.id < b.id end)
    return list
end

local function ownerOfFarmland(id)
    if g_farmlandManager == nil or g_farmlandManager.getFarmlandOwner == nil then
        return 0
    end
    return g_farmlandManager:getFarmlandOwner(id) or 0
end

-- own = good, other farms = their colour, for sale = accent (whole farmlands)
function FOMapLayers.requestTint()
    local map, num = farmlandMap()
    if map == nil then
        return nil
    end
    local farmId = FarmOps.getFarmId()
    -- the owners of every farmland as the picture's key (read once a second, not every frame)
    local cached = FOData.cached("map.tintKey", 1000, function()
        local parts = {tostring(farmId)}
        local list = farmlandList()
        for _, land in ipairs(list) do
            table.insert(parts, land.id .. ":" .. ownerOfFarmland(land.id))
        end
        return {key = table.concat(parts, ","), lands = list}
    end)
    local lands = cached.lands
    local notBuyable = FarmlandManager ~= nil and FarmlandManager.NOT_BUYABLE_FARM_ID or nil
    return FOMapLayers.request("tint", cached.key, FOMapLayers.FARMLAND_TTL, 0.35, function(id)
        for _, land in ipairs(lands) do
            local owner = ownerOfFarmland(land.id)
            if notBuyable == nil or owner ~= notBuyable then
                local c
                if owner == farmId and farmId ~= nil and farmId > 0 then
                    c = linear("good")
                elseif owner == nil or owner == 0 then
                    c = linear("accent")
                else
                    local farm = g_farmManager ~= nil and g_farmManager.getFarmById ~= nil and g_farmManager:getFarmById(owner) or nil
                    local fc = farm ~= nil and farm.getColor ~= nil and farm:getColor() or nil
                    c = type(fc) == "table" and fc[1] ~= nil and {fc[1], fc[2], fc[3]} or linear("bad")
                end
                setState(id, map, 0, 0, 0, num, land.id, c)
            end
        end
    end)
end

-- a dark veil over every farmland whose field the filter hides; nil when the filter shows everything
function FOMapLayers.requestVeil()
    local map, num = farmlandMap()
    if map == nil then
        return nil
    end
    -- the farmlands the filter shows (read once a second, not every frame)
    local cached = FOData.cached("map.veilKey", 1000, function()
        local fields, mode, crop = FOMapLayers.filteredFields()
        local visible = {}
        local parts = {mode, tostring(crop)}
        for _, info in ipairs(fields) do
            for _, id in ipairs(FOMapLayers.farmlandsOf(info)) do
                visible[id] = true
                table.insert(parts, tostring(id))
            end
        end
        return {mode = mode, key = table.concat(parts, ","), visible = visible, lands = farmlandList()}
    end)
    if cached.mode == "all" then
        return nil
    end
    local visible, lands = cached.visible, cached.lands
    return FOMapLayers.request("veil", cached.key, nil, 0.62, function(id)
        local any = false
        for _, land in ipairs(lands) do
            if not visible[land.id] then
                setState(id, map, 0, 0, 0, num, land.id, {0, 0, 0})
                any = true
            end
        end
        if not any then
            return false
        end
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Measure tool
---------------------------------------------------------------------------------------------------------------------

function FOMapLayers.measureAdd(x, z)
    local points = FOMapLayers.measure.points
    if x ~= nil and #points < FOMapLayers.MAX_MEASURE then
        table.insert(points, {x, z})
    end
end

function FOMapLayers.measureUndo()
    table.remove(FOMapLayers.measure.points)
end

function FOMapLayers.measureClear()
    FOMapLayers.measure.points = {}
end

function FOMapLayers.setMeasuring(active)
    FOMapLayers.measure.active = active == true
end

-- length of the line (m), area of the closed polygon (ha, 3 points or more), perimeter (m)
function FOMapLayers.measureStats()
    local points = FOMapLayers.measure.points
    local length, area, perimeter = 0, nil, nil
    for i = 2, #points do
        length = length + FarmOps.distance(points[i - 1][1], points[i - 1][2], points[i][1], points[i][2])
    end
    if #points >= 3 then
        local sum = 0
        for i = 1, #points do
            local a, b = points[i], points[i % #points + 1]
            sum = sum + a[1] * b[2] - b[1] * a[2]
        end
        area = math.abs(sum) / 2 / 10000
        perimeter = length + FarmOps.distance(points[#points][1], points[#points][2], points[1][1], points[1][2])
    end
    return length, area, perimeter
end

function FOMapLayers.measureText()
    local points = FOMapLayers.measure.points
    if #points < 2 then
        return nil
    end
    local length, area = FOMapLayers.measureStats()
    if area ~= nil then
        return FarmOps.formatDistance(length) .. "  ·  " .. FarmOps.formatArea(area, 2)
    end
    return FarmOps.formatDistance(length)
end

-- the shape to draw (map.shapes), or nil
function FOMapLayers.measureShape()
    local points = FOMapLayers.measure.points
    if #points == 0 then
        return nil
    end
    return {points = points, color = "warn", closed = #points >= 3, label = FOMapLayers.measureText(), vertices = true}
end

---------------------------------------------------------------------------------------------------------------------

function FOMapLayers.reset()
    if delete ~= nil then
        for _, slot in pairs(FOMapLayers.slots) do
            for _, id in pairs(slot.ids) do
                delete(id)
            end
        end
    end
    FOMapLayers.slots = {}
    FOMapLayers.busy = nil
    FOMapLayers.outlines = setmetatable({}, {__mode = "k"})
    FOMapLayers.polygons = setmetatable({}, {__mode = "k"})
    FOMapLayers.measure = {active = false, points = {}}
    FOMapLayers.legendPage = "legend"
end
