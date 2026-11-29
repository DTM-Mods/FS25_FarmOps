-- FASPlayers: the people on this savegame and the farms they play for (Multiplayer module, the window's top bar).
--   FASPlayers.countOnline()        number of players online (1 in single player)          [shared interface]
--   FASPlayers.getUsers()           everybody online: {key, userId, name, isYou, isAdmin, isFarmManager, farmId, farm,
--                                   farmName, color, vehicle, vehicleName, x, z}
--   FASPlayers.getUser(key)         one of them by row key ("u<userId>")
--   FASPlayers.getFarms()           every farm except the spectator farm: {key, farmId, farm, name, color, isOwn,
--                                   players = {names}, playerKeys, fieldCount, fieldAreaHa, machineCount, machineValue,
--                                   balance, loan}
--   FASPlayers.getFarmColor(farm)   a farm's colour as an sRGB table {r, g, b} (usable as a colour role), or nil
--   FASPlayers.getSessionEvents()   who joined, left or changed farm since this PC loaded the savegame (newest first)
--   FASPlayers.update(dt)           optional tick for FASListener:update (see "Session" below)
-- Everything is read on the player's own PC (client or host); nothing goes over the network.
--
-- Session: the game has no history of who joined. FASPlayers.track() compares the user list with the last one it saw
-- and writes the difference (joined / left / changed farm). It runs whenever the list is read (the top bar asks every
-- second while the window is open), from FASPlayers.update(dt) when the framework calls it, and otherwise from an
-- empty alert source (FASData asks every few seconds while the player has a farm). Users seen during the first
-- SETTLE_TIME ms count as "already online" (the user list fills while joining).
--
-- Game API (VS = in the game source scratchpad/gs/dataS/scripts, INF = inferred / other mods use it, UNV = unverified):
--   g_currentMission.userManager:getUsers()                     VS gui/hud/SpeakerDisplay.lua:101 (runs on clients)
--   user:getId() / user:getNickname() / user:getIsMasterUser()  VS player/events/PlayerSetFarmEvent.lua:75-81,
--                                                               vehicles/specializations/Enterable.lua:1567
--   g_currentMission.playerUserId (own user id)                 UNV (FASShared, FS25_EnhancedLoanSystem, ...);
--                                                               fallback g_localPlayer.userId (player.userId VS PlayerSystem.lua:527)
--   g_currentMission.connectedToDedicatedServer, :getServerUserId()  UNV: the dedicated server's own user is left out
--                                                               only when both exist (else every user counts)
--   g_farmManager:getFarmByUserId(userId)                       VS events/PlayerPermissionsEvent.lua:118; clients keep the
--                                                               farm's users (PlayerSwitchedFarmEvent.lua:55-69) -> INF on clients
--   playerSystem:getPlayerByUserId(userId), player.farmId       VS player/PlayerSystem.lua:432, Player.lua:215 / :741
--   g_farmManager:getFarms()                                    UNV (FS25_BetterContracts options.lua:502); fallback getFarmById(1..16)
--   g_farmManager:getFarmById(id)                               VS ai/jobs/AIJob.lua:175
--   farm.farmId                                                 VS objects/WashingStationEvent.lua:58
--   farm.name, farm.loan                                        UNV (read with fallbacks)
--   farm:getColor() -> {r, g, b, a} (linear)                    VS gui/base/MapOverlayGenerator.lua:412; fallback
--                                                               Farm.COLORS[farm.color] UNV (FASScreen uses it too)
--   farm:getBalance()                                           VS ai/jobs/AIJob.lua:177 (through FarmAssist.getBalance)
--   farm:isUserFarmManager(userId)                              UNV (FS25_PlayerTradingPlus, FS25_BuyUsedEquipment)
--   vehicle.spec_enterable.isControlled / .controllerUserId     VS Enterable.lua:931-936 (enter), :1081-1087 (leave: 0),
--                                                               sent to joining clients :479-485
--   player:getCurrentVehicle()                                  VS as a method (Player.lua:587, ai/AISystem.lua:680);
--                                                               for other players than the own one INF (fallback only)
--   player.rootNode                                             VS Player.lua:416; position of other players INF
--   vehicle:getFullName() / vehicle:getName()                   VS vehicles/Vehicle.lua:4123 / :4102
--   vehicle:getOwnerFarmId()                                    INF (every reader of this mod uses it)
--   vehicle:getSellPrice()                                      VS vehicles/Vehicle.lua:2522
--   vehicle.isPallet / vehicle.spec_pallet                      VS placement/PalletSpawner.lua:273 / PlaceableHusbandryPallets.lua:372
--   vehicle.propertyState, VehiclePropertyState.SHOP_CONFIG     VS vehicles/Vehicle.lua:3952
--   g_currentMission.vehicleSystem.vehicles (pairs)             VS vehicles/specializations/PowerConsumer.lua:479

FASPlayers = {}
FASPlayers.TTL = 3000
FASPlayers.RAW_TTL = 1500
FASPlayers.TRACK_INTERVAL = 5000
FASPlayers.SETTLE_TIME = 20000
FASPlayers.MAX_EVENTS = 100
FASPlayers.MAX_FARM_ID = 16

local T = function(key, ...) return FarmAssist.text(key, ...) end

function FASPlayers.reset()
    FASPlayers.known = nil          -- [userId] = {name, farmId, isYou} of the last look
    FASPlayers.events = {}          -- newest first
    FASPlayers.seq = 0
    FASPlayers.startTime = nil
    FASPlayers.lastTrack = nil
    FASPlayers.lastTick = nil
    FASPlayers.tickTimer = 0
    FASPlayers.mission = g_currentMission
end
FASPlayers.reset()

---------------------------------------------------------------------------------------------------------------------
-- Small readers
---------------------------------------------------------------------------------------------------------------------

local function ownUserId()
    local mission = g_currentMission
    if mission ~= nil and mission.playerUserId ~= nil then
        return mission.playerUserId
    end
    if g_localPlayer ~= nil and g_localPlayer.userId ~= nil then
        return g_localPlayer.userId
    end
    return nil
end

-- the dedicated server's own user (not a player), when the game tells
local function serverUserId()
    local mission = g_currentMission
    if mission ~= nil and mission.connectedToDedicatedServer == true and mission.getServerUserId ~= nil then
        return mission:getServerUserId()
    end
    return nil
end

local function playerOf(userId)
    local system = g_currentMission ~= nil and g_currentMission.playerSystem or nil
    if system == nil then
        system = g_playerSystem
    end
    if system == nil or system.getPlayerByUserId == nil or userId == nil then
        return nil
    end
    return system:getPlayerByUserId(userId)
end

local function ownName()
    if FASShared ~= nil and FASShared.getOwnName ~= nil then
        return FASShared.getOwnName()
    end
    return T("ui_player")
end

-- linear 0..1 -> sRGB 0..1 (the game's colours are linear, the palette roles are sRGB)
local function toSRGB(c)
    c = FarmAssist.clamp(tonumber(c) or 0, 0, 1)
    if c <= 0.0031308 then
        return c * 12.92
    end
    return 1.055 * c ^ (1 / 2.4) - 0.055
end

function FASPlayers.getFarmColor(farm)
    if farm == nil then
        return nil
    end
    local c
    if farm.getColor ~= nil then
        c = farm:getColor()
    end
    if type(c) ~= "table" and farm.color ~= nil and Farm ~= nil and Farm.COLORS ~= nil then
        c = Farm.COLORS[farm.color]
    end
    if type(c) ~= "table" or tonumber(c[1]) == nil then
        return nil
    end
    return {toSRGB(c[1]), toSRGB(c[2]), toSRGB(c[3])}
end

function FASPlayers.farmName(farm, farmId)
    if farmId == nil or farmId <= 0 then
        return T("mp_spectator")
    end
    if farm ~= nil and farm.name ~= nil and farm.name ~= "" then
        return farm.name
    end
    return T("ui_farmN", farmId)
end

-- the farm a user plays for (0 = spectator / none); the own one from the mission itself
local function farmIdOfUser(userId, isYou)
    if isYou then
        return FarmAssist.getFarmId() or 0
    end
    if g_farmManager ~= nil and g_farmManager.getFarmByUserId ~= nil and userId ~= nil then
        local farm = g_farmManager:getFarmByUserId(userId)
        if farm ~= nil and farm.farmId ~= nil then
            return farm.farmId
        end
    end
    local player = playerOf(userId)
    if player ~= nil and player.farmId ~= nil then
        return player.farmId
    end
    return 0
end

local function vehicleName(vehicle)
    if vehicle == nil then
        return nil
    end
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
    return T("mp_vehicle")
end

local function nodePosition(node)
    if node == nil or getWorldTranslation == nil then
        return nil
    end
    local x, _, z = getWorldTranslation(node)
    return x, z
end

-- [userId] = the vehicle that user controls
local function driversByUser()
    local map = {}
    for _, vehicle in pairs(FASData.getVehicles()) do
        local spec = type(vehicle) == "table" and vehicle.spec_enterable or nil
        if spec ~= nil and spec.isControlled == true and spec.controllerUserId ~= nil and spec.controllerUserId ~= 0 then
            map[spec.controllerUserId] = vehicle
        end
    end
    return map
end

local function isMachine(vehicle)
    if type(vehicle) ~= "table" or vehicle.getOwnerFarmId == nil then
        return false
    end
    if vehicle.isPallet == true or vehicle.spec_pallet ~= nil or vehicle.spec_bigBag ~= nil or vehicle.isDeleted == true then
        return false
    end
    if VehiclePropertyState ~= nil and VehiclePropertyState.SHOP_CONFIG ~= nil
        and vehicle.propertyState == VehiclePropertyState.SHOP_CONFIG then
        return false
    end
    return true
end

local function allFarms()
    local list = {}
    if g_farmManager == nil then
        return list
    end
    if g_farmManager.getFarms ~= nil then
        for _, farm in pairs(g_farmManager:getFarms() or {}) do
            if type(farm) == "table" then
                table.insert(list, farm)
            end
        end
    elseif g_farmManager.getFarmById ~= nil then
        for id = 1, FASPlayers.MAX_FARM_ID do
            local farm = g_farmManager:getFarmById(id)
            if farm ~= nil then
                table.insert(list, farm)
            end
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- Users
---------------------------------------------------------------------------------------------------------------------

-- the plain user list {{userId, name, isAdmin, isYou, user}, ...}; never empty (the player is always there)
function FASPlayers.readUsers()
    return FASData.cached("players.raw", FASPlayers.RAW_TTL, function()
        local list = {}
        local mission = g_currentMission
        local manager = mission ~= nil and mission.userManager or nil
        local users = manager ~= nil and manager.getUsers ~= nil and manager:getUsers() or nil
        local skip = serverUserId()
        local own = ownUserId()
        local single = not FarmAssist.isMultiplayer()
        local seen = {}
        for _, user in ipairs(users or {}) do
            local id = user.getId ~= nil and user:getId() or user.id
            if id ~= nil and id ~= skip and not seen[id] and (not single or id == own) then
                seen[id] = true
                local name = user.getNickname ~= nil and user:getNickname() or nil
                local isYou = own ~= nil and id == own
                if name == nil or name == "" then
                    name = isYou and ownName() or T("ui_player")
                end
                table.insert(list, {userId = id, name = name, isYou = isYou, user = user,
                    isAdmin = user.getIsMasterUser ~= nil and user:getIsMasterUser() == true})
            end
        end
        if #list == 0 then
            -- single player without a user list (or the list isn't there yet): the player alone
            table.insert(list, {userId = own or 0, name = ownName(), isYou = true,
                isAdmin = FarmAssist.isMasterUser() or not FarmAssist.isMultiplayer()})
        end
        return list
    end)
end

function FASPlayers.countOnline()
    FASPlayers.track()
    if not FarmAssist.isMultiplayer() then
        return 1
    end
    return math.max(#FASPlayers.readUsers(), 1)
end

function FASPlayers.getUsers()
    FASPlayers.track()
    return FASData.cached("players.users", FASPlayers.TTL, function()
        local drivers = driversByUser()
        local list = {}
        for _, raw in ipairs(FASPlayers.readUsers()) do
            local info = {key = "u" .. tostring(raw.userId), userId = raw.userId, name = raw.name, isYou = raw.isYou,
                          isAdmin = raw.isAdmin}
            info.farmId = tonumber(farmIdOfUser(raw.userId, raw.isYou)) or 0
            info.farm = info.farmId > 0 and FarmAssist.getFarm(info.farmId) or nil
            info.farmName = FASPlayers.farmName(info.farm, info.farmId)
            info.color = FASPlayers.getFarmColor(info.farm)
            local farm = info.farm
            info.isFarmManager = farm ~= nil and farm.isUserFarmManager ~= nil and farm:isUserFarmManager(raw.userId) == true
            local player = playerOf(raw.userId)
            local vehicle = drivers[raw.userId]
            if vehicle == nil and raw.isYou and g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle ~= nil then
                vehicle = g_localPlayer:getCurrentVehicle()
            elseif vehicle == nil and player ~= nil and player.getCurrentVehicle ~= nil then
                vehicle = player:getCurrentVehicle()
            end
            info.vehicle = vehicle
            info.vehicleName = vehicleName(vehicle)
            if raw.isYou then
                info.x, info.z = FarmAssist.getPlayerPosition()
            elseif vehicle ~= nil and vehicle.rootNode ~= nil then
                info.x, info.z = nodePosition(vehicle.rootNode)
            elseif player ~= nil then
                info.x, info.z = nodePosition(player.rootNode)
            end
            table.insert(list, info)
        end
        FarmAssist.sortBy(list, function(u) return (u.isYou and "0" or "1") .. FarmAssist.lower(u.name) end)
        return list
    end)
end

function FASPlayers.getUser(key)
    for _, info in ipairs(FASPlayers.getUsers()) do
        if info.key == key then
            return info
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Farms
---------------------------------------------------------------------------------------------------------------------

function FASPlayers.getFarms()
    return FASData.cached("players.farms", FASPlayers.TTL, function()
        local ownFarmId = FarmAssist.getFarmId()
        local list, byId = {}, {}
        for _, farm in ipairs(allFarms()) do
            local id = tonumber(farm.farmId)
            if id ~= nil and id > 0 and byId[id] == nil then
                local info = {key = "f" .. id, farmId = id, farm = farm, name = FASPlayers.farmName(farm, id),
                              color = FASPlayers.getFarmColor(farm), isOwn = id == ownFarmId, players = {}, playerKeys = {},
                              fieldCount = 0, fieldAreaHa = 0, machineCount = 0, machineValue = 0,
                              balance = FarmAssist.getBalance(id), loan = tonumber(farm.loan)}
                byId[id] = info
                table.insert(list, info)
            end
        end
        for _, user in ipairs(FASPlayers.getUsers()) do
            local info = byId[user.farmId]
            if info ~= nil then
                table.insert(info.players, user.name)
                table.insert(info.playerKeys, user.key)
            end
        end
        if FASFields ~= nil and FASFields.getAll ~= nil then
            for _, field in ipairs(FASFields.getAll()) do
                local info = field.ownerFarmId ~= nil and byId[field.ownerFarmId] or nil
                if info ~= nil then
                    info.fieldCount = info.fieldCount + 1
                    info.fieldAreaHa = info.fieldAreaHa + (field.areaHa or 0)
                end
            end
        end
        for _, vehicle in pairs(FASData.getVehicles()) do
            if isMachine(vehicle) then
                local info = byId[vehicle:getOwnerFarmId()]
                if info ~= nil then
                    info.machineCount = info.machineCount + 1
                    if vehicle.getSellPrice ~= nil then
                        info.machineValue = info.machineValue + (tonumber(vehicle:getSellPrice()) or 0)
                    end
                end
            end
        end
        FarmAssist.sortBy(list, function(f) return f.farmId end)
        return list
    end)
end

function FASPlayers.getFarm(key)
    for _, info in ipairs(FASPlayers.getFarms()) do
        if info.key == key then
            return info
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Session: joined / left / changed farm
---------------------------------------------------------------------------------------------------------------------

local function addEvent(kind, userId, entry)
    local t = FarmAssist.now()
    FASPlayers.seq = FASPlayers.seq + 1
    local farmId = entry.farmId or 0
    table.insert(FASPlayers.events, 1, {seq = FASPlayers.seq, kind = kind, userId = userId, name = entry.name,
        isYou = entry.isYou == true, farmId = farmId, farmName = FASPlayers.farmName(FarmAssist.getFarm(farmId), farmId),
        day = t.monotonicDay, year = t.year, period = t.period, dayInPeriod = t.day, hour = t.hour, minute = t.minute})
    while #FASPlayers.events > FASPlayers.MAX_EVENTS do
        table.remove(FASPlayers.events)
    end
end

-- compares the user list with the last look (at most once a second)
function FASPlayers.track()
    if g_currentMission == nil then
        return
    end
    if FASPlayers.mission ~= g_currentMission then
        FASPlayers.reset()
    end
    local t = g_time or 0
    if FASPlayers.lastTrack ~= nil and t >= FASPlayers.lastTrack and t - FASPlayers.lastTrack < 1000 then
        return
    end
    FASPlayers.lastTrack = t
    local current = {}
    local order = {}
    for _, raw in ipairs(FASPlayers.readUsers()) do
        current[raw.userId] = {name = raw.name, isYou = raw.isYou, farmId = tonumber(farmIdOfUser(raw.userId, raw.isYou)) or 0}
        table.insert(order, raw.userId)
    end
    local known = FASPlayers.known
    if known == nil then
        FASPlayers.startTime = t
        for _, id in ipairs(order) do
            addEvent(current[id].isYou and "start" or "online", id, current[id])
        end
    else
        local settling = FASPlayers.startTime ~= nil and t >= FASPlayers.startTime and t - FASPlayers.startTime < FASPlayers.SETTLE_TIME
        for _, id in ipairs(order) do
            local now, before = current[id], known[id]
            if before == nil then
                addEvent(settling and "online" or "joined", id, now)
            elseif now.farmId ~= before.farmId and now.farmId ~= nil and before.farmId ~= nil then
                addEvent("farm", id, now)
            end
        end
        for id, before in pairs(known) do
            if current[id] == nil then
                addEvent("left", id, before)
            end
        end
    end
    FASPlayers.known = current
end

function FASPlayers.getSessionEvents()
    FASPlayers.track()
    return FASPlayers.events
end

-- the framework may call this every frame (FASListener:update); then the alert source below stays quiet
function FASPlayers.update(dt)
    FASPlayers.lastTick = g_time or 0
    FASPlayers.tickTimer = (FASPlayers.tickTimer or 0) - (dt or 0)
    if FASPlayers.tickTimer <= 0 then
        FASPlayers.tickTimer = FASPlayers.TRACK_INTERVAL
        FASPlayers.track()
    end
end

-- no alerts: only a regular look at the user list while the window is closed (see the header)
if FASData ~= nil and FASData.registerAlertSource ~= nil then
    FASData.registerAlertSource("players", function()
        local t = g_time or 0
        if FASPlayers.lastTick == nil or t < FASPlayers.lastTick or t - FASPlayers.lastTick > 10000 then
            FASPlayers.track()
        end
        return {}
    end)
end
