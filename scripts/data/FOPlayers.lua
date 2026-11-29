-- FOPlayers: the people on this savegame and the farms they play for (Multiplayer module, the window's top bar).
--   FOPlayers.countOnline()        number of players online (1 in single player)          [shared interface]
--   FOPlayers.getUsers()           everybody online: {key, userId, name, isYou, isAdmin, isFarmManager, farmId, farm,
--                                   farmName, color, vehicle, vehicleName, x, z}
--   FOPlayers.getUser(key)         one of them by row key ("u<userId>")
--   FOPlayers.getFarms()           every farm except the spectator farm: {key, farmId, farm, name, color, isOwn,
--                                   players = {names}, playerKeys, fieldCount, fieldAreaHa, machineCount, machineValue,
--                                   balance, loan}
--   FOPlayers.getFarmColor(farm)   a farm's colour as an sRGB table {r, g, b} (usable as a colour role), or nil
--   FOPlayers.getSessionEvents()   who joined, left or changed farm since this PC loaded the savegame (newest first)
--   FOPlayers.update(dt)           optional tick for FOListener:update (see "Session" below)
--   FOPlayers.getRoles()           every farm's members (also offline ones the game remembers) and everybody online:
--                                   {key, name, farmId, farmName, color, isFarmManager, isAdmin, isYou, online, lastSeen,
--                                    permissions = {[name] = bool} or nil (unknown), userId}
--   FOPlayers.PERMISSIONS          the game's farm permission names (savegame farms.xml), FOPlayers.hasOwnPermission(name)
--   FOPlayers.getFarmStats(farmId) the game's farm statistics {[name] = {total, session}} (traveled km, worked ha, ...)
--   FOPlayers.farmSnapshot(farmId) one farm's numbers now: {balance, loan, fields, areaHa, animals, machines,
--                                   machineValue, workedHa, distance, playTime, missions} (reads THAT farm, server-safe)
--   server log "farmStats"         the server writes farmSnapshot of every farm once per in-game day (Home > Statistics)
-- Everything is read on the player's own PC (client or host); only the "farmStats" log comes from the server.
--
-- Session: the game has no history of who joined. FOPlayers.track() compares the user list with the last one it saw
-- and writes the difference (joined / left / changed farm). It runs whenever the list is read (the top bar asks every
-- second while the window is open), from FOPlayers.update(dt) when the framework calls it, and otherwise from an
-- empty alert source (FOData asks every few seconds while the player has a farm). Users seen during the first
-- SETTLE_TIME ms count as "already online" (the user list fills while joining).
--
-- Game API (VS = in the game source scratchpad/gs/dataS/scripts, INF = inferred / other mods use it, UNV = unverified):
--   g_currentMission.userManager:getUsers()                     VS gui/hud/SpeakerDisplay.lua:101 (runs on clients)
--   user:getId() / user:getNickname() / user:getIsMasterUser()  VS player/events/PlayerSetFarmEvent.lua:75-81,
--                                                               vehicles/specializations/Enterable.lua:1567
--   g_currentMission.playerUserId (own user id)                 UNV (FOShared, FS25_EnhancedLoanSystem, ...);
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
--                                                               Farm.COLORS[farm.color] UNV (FOScreen uses it too)
--   farm:getBalance()                                           VS ai/jobs/AIJob.lua:177 (through FarmOps.getBalance)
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
-- Roles, statistics (SG = seen in a real savegame file):
--   farm.players {player}, farm.userIdToPlayer[userId]          userIdToPlayer VS events/PlayerPermissionsEvent.lua (sendEvent);
--                                                               the list itself UNV (FS22 layout); SG farms.xml <players>
--   player.userId / .lastNickname / .timeLastConnected / .isFarmManager (or .farmManager) / .permissions[name] (or
--     player[name])                                             SG farms.xml <player lastNickname= farmManager= buyVehicle=..>;
--                                                               the in-memory field names UNV (both spellings read)
--   permission names buyVehicle ... manageContracting           SG farms.xml; Farm.PERMISSION.* VS (AnimalLoadingTrigger:276,
--                                                               PlaceableVehicleBuyingStation.lua:124, HandToolChainsaw:683)
--   g_currentMission:getHasPlayerPermission(name)               VS (the own player when no connection is given,
--                                                               AIJobVehicle.lua:244); "farmManager" MOD (AdvancedFarmManager)
--   farm.stats.statistics[name] = {total, session} (or a number) names SG farms.xml <statistics> (traveledDistance km,
--                                                               workedHectares, workedTime / playTime minutes, ...);
--                                                               the table layout UNV (FS22's FarmStats)
--   placeable:getNumOfAnimals()                                 VS PlaceableHusbandryAnimals.lua:661

FOPlayers = {}
FOPlayers.TTL = 3000
FOPlayers.RAW_TTL = 1500
FOPlayers.TRACK_INTERVAL = 5000
FOPlayers.SETTLE_TIME = 20000
FOPlayers.MAX_EVENTS = 100
FOPlayers.MAX_FARM_ID = 16

local T = function(key, ...) return FarmOps.text(key, ...) end

function FOPlayers.reset()
    FOPlayers.known = nil          -- [userId] = {name, farmId, isYou} of the last look
    FOPlayers.events = {}          -- newest first
    FOPlayers.seq = 0
    FOPlayers.startTime = nil
    FOPlayers.lastTrack = nil
    FOPlayers.lastTick = nil
    FOPlayers.tickTimer = 0
    FOPlayers.mission = g_currentMission
end
FOPlayers.reset()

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
    if FOShared ~= nil and FOShared.getOwnName ~= nil then
        return FOShared.getOwnName()
    end
    return T("ui_player")
end

-- linear 0..1 -> sRGB 0..1 (the game's colours are linear, the palette roles are sRGB)
local function toSRGB(c)
    c = FarmOps.clamp(tonumber(c) or 0, 0, 1)
    if c <= 0.0031308 then
        return c * 12.92
    end
    return 1.055 * c ^ (1 / 2.4) - 0.055
end

function FOPlayers.getFarmColor(farm)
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

function FOPlayers.farmName(farm, farmId)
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
        return FarmOps.getFarmId() or 0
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
    for _, vehicle in pairs(FOData.getVehicles()) do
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
        for id = 1, FOPlayers.MAX_FARM_ID do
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
function FOPlayers.readUsers()
    return FOData.cached("players.raw", FOPlayers.RAW_TTL, function()
        local list = {}
        local mission = g_currentMission
        local manager = mission ~= nil and mission.userManager or nil
        local users = manager ~= nil and manager.getUsers ~= nil and manager:getUsers() or nil
        local skip = serverUserId()
        local own = ownUserId()
        local single = not FarmOps.isMultiplayer()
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
                isAdmin = FarmOps.isMasterUser() or not FarmOps.isMultiplayer()})
        end
        return list
    end)
end

function FOPlayers.countOnline()
    FOPlayers.track()
    if not FarmOps.isMultiplayer() then
        return 1
    end
    return math.max(#FOPlayers.readUsers(), 1)
end

function FOPlayers.getUsers()
    FOPlayers.track()
    return FOData.cached("players.users", FOPlayers.TTL, function()
        local drivers = driversByUser()
        local list = {}
        for _, raw in ipairs(FOPlayers.readUsers()) do
            local info = {key = "u" .. tostring(raw.userId), userId = raw.userId, name = raw.name, isYou = raw.isYou,
                          isAdmin = raw.isAdmin}
            info.farmId = tonumber(farmIdOfUser(raw.userId, raw.isYou)) or 0
            info.farm = info.farmId > 0 and FarmOps.getFarm(info.farmId) or nil
            info.farmName = FOPlayers.farmName(info.farm, info.farmId)
            info.color = FOPlayers.getFarmColor(info.farm)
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
                info.x, info.z = FarmOps.getPlayerPosition()
            elseif vehicle ~= nil and vehicle.rootNode ~= nil then
                info.x, info.z = nodePosition(vehicle.rootNode)
            elseif player ~= nil then
                info.x, info.z = nodePosition(player.rootNode)
            end
            table.insert(list, info)
        end
        FarmOps.sortBy(list, function(u) return (u.isYou and "0" or "1") .. FarmOps.lower(u.name) end)
        return list
    end)
end

function FOPlayers.getUser(key)
    for _, info in ipairs(FOPlayers.getUsers()) do
        if info.key == key then
            return info
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Farms
---------------------------------------------------------------------------------------------------------------------

function FOPlayers.getFarms()
    return FOData.cached("players.farms", FOPlayers.TTL, function()
        local ownFarmId = FarmOps.getFarmId()
        local list, byId = {}, {}
        for _, farm in ipairs(allFarms()) do
            local id = tonumber(farm.farmId)
            if id ~= nil and id > 0 and byId[id] == nil then
                local info = {key = "f" .. id, farmId = id, farm = farm, name = FOPlayers.farmName(farm, id),
                              color = FOPlayers.getFarmColor(farm), isOwn = id == ownFarmId, players = {}, playerKeys = {},
                              fieldCount = 0, fieldAreaHa = 0, machineCount = 0, machineValue = 0,
                              balance = FarmOps.getBalance(id), loan = tonumber(farm.loan)}
                byId[id] = info
                table.insert(list, info)
            end
        end
        for _, user in ipairs(FOPlayers.getUsers()) do
            local info = byId[user.farmId]
            if info ~= nil then
                table.insert(info.players, user.name)
                table.insert(info.playerKeys, user.key)
            end
        end
        if FOFields ~= nil and FOFields.getAll ~= nil then
            for _, field in ipairs(FOFields.getAll()) do
                local info = field.ownerFarmId ~= nil and byId[field.ownerFarmId] or nil
                if info ~= nil then
                    info.fieldCount = info.fieldCount + 1
                    info.fieldAreaHa = info.fieldAreaHa + (field.areaHa or 0)
                end
            end
        end
        for _, vehicle in pairs(FOData.getVehicles()) do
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
        FarmOps.sortBy(list, function(f) return f.farmId end)
        return list
    end)
end

function FOPlayers.getFarm(key)
    for _, info in ipairs(FOPlayers.getFarms()) do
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
    local t = FarmOps.now()
    FOPlayers.seq = FOPlayers.seq + 1
    local farmId = entry.farmId or 0
    table.insert(FOPlayers.events, 1, {seq = FOPlayers.seq, kind = kind, userId = userId, name = entry.name,
        isYou = entry.isYou == true, farmId = farmId, farmName = FOPlayers.farmName(FarmOps.getFarm(farmId), farmId),
        day = t.monotonicDay, year = t.year, period = t.period, dayInPeriod = t.day, hour = t.hour, minute = t.minute})
    while #FOPlayers.events > FOPlayers.MAX_EVENTS do
        table.remove(FOPlayers.events)
    end
end

-- compares the user list with the last look (at most once a second)
function FOPlayers.track()
    if g_currentMission == nil then
        return
    end
    if FOPlayers.mission ~= g_currentMission then
        FOPlayers.reset()
    end
    local t = g_time or 0
    if FOPlayers.lastTrack ~= nil and t >= FOPlayers.lastTrack and t - FOPlayers.lastTrack < 1000 then
        return
    end
    FOPlayers.lastTrack = t
    local current = {}
    local order = {}
    for _, raw in ipairs(FOPlayers.readUsers()) do
        current[raw.userId] = {name = raw.name, isYou = raw.isYou, farmId = tonumber(farmIdOfUser(raw.userId, raw.isYou)) or 0}
        table.insert(order, raw.userId)
    end
    local known = FOPlayers.known
    if known == nil then
        FOPlayers.startTime = t
        for _, id in ipairs(order) do
            addEvent(current[id].isYou and "start" or "online", id, current[id])
        end
    else
        local settling = FOPlayers.startTime ~= nil and t >= FOPlayers.startTime and t - FOPlayers.startTime < FOPlayers.SETTLE_TIME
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
    FOPlayers.known = current
end

function FOPlayers.getSessionEvents()
    FOPlayers.track()
    return FOPlayers.events
end

-- the framework may call this every frame (FOListener:update); then the alert source below stays quiet
function FOPlayers.update(dt)
    FOPlayers.lastTick = g_time or 0
    FOPlayers.tickTimer = (FOPlayers.tickTimer or 0) - (dt or 0)
    if FOPlayers.tickTimer <= 0 then
        FOPlayers.tickTimer = FOPlayers.TRACK_INTERVAL
        FOPlayers.track()
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Roles and permissions
---------------------------------------------------------------------------------------------------------------------

-- the game's farm permissions, in the order the farm screen lists them (names as the savegame stores them)
FOPlayers.PERMISSIONS = {"buyVehicle", "sellVehicle", "buyPlaceable", "sellPlaceable", "manageContracts",
    "manageContracting", "tradeAnimals", "createFields", "landscaping", "hireAssistant", "resetVehicle",
    "manageProductions", "cutTrees", "manageRights", "transferMoney", "updateFarm"}
local PERMISSION_SET = {}
for _, name in ipairs(FOPlayers.PERMISSIONS) do
    PERMISSION_SET[name] = true
end

-- does the own player have a permission (the game's answer; nil when the game can't tell)
function FOPlayers.hasOwnPermission(name)
    local mission = g_currentMission
    if mission == nil or mission.getHasPlayerPermission == nil or name == nil then
        return nil
    end
    return mission:getHasPlayerPermission(name) == true
end

-- the game's list of a farm's players (also those offline); entries are tables
local function farmPlayerList(farm)
    local list = {}
    if farm == nil then
        return list
    end
    local seen = {}
    if type(farm.players) == "table" then
        for _, p in pairs(farm.players) do
            if type(p) == "table" and not seen[p] then
                seen[p] = true
                table.insert(list, p)
            end
        end
    end
    if type(farm.userIdToPlayer) == "table" then
        for _, p in pairs(farm.userIdToPlayer) do
            if type(p) == "table" and not seen[p] then
                seen[p] = true
                table.insert(list, p)
            end
        end
    end
    return list
end

-- {[name] = bool} of a game player entry, or nil when it has none
local function permissionsOf(p)
    local source = type(p.permissions) == "table" and p.permissions or p
    local out, any = {}, false
    for _, name in ipairs(FOPlayers.PERMISSIONS) do
        local v = source[name]
        if type(v) == "boolean" then
            out[name] = v
            any = true
        end
    end
    if type(p.permissions) == "table" then
        for name, v in pairs(p.permissions) do
            if type(name) == "string" and type(v) == "boolean" and not PERMISSION_SET[name] then
                out[name] = v
                any = true
            end
        end
    end
    return any and out or nil
end

local function ownPermissions()
    if FOPlayers.hasOwnPermission(FOPlayers.PERMISSIONS[1]) == nil then
        return nil
    end
    local out = {}
    for _, name in ipairs(FOPlayers.PERMISSIONS) do
        out[name] = FOPlayers.hasOwnPermission(name) == true
    end
    return out
end

function FOPlayers.getRoles()
    return FOData.cached("players.roles", FOPlayers.TTL, function()
        local list = {}
        list.byKey = {}
        local users = FOPlayers.getUsers()
        local matched = {}
        local function add(entry)
            table.insert(list, entry)
            list.byKey[entry.key] = entry
        end
        for _, info in ipairs(FOPlayers.getFarms()) do
            for i, p in ipairs(farmPlayerList(info.farm)) do
                local name = p.lastNickname or p.nickname or p.name
                local user
                for _, u in ipairs(users) do
                    if not matched[u.key] and ((p.userId ~= nil and u.userId == p.userId) or (name ~= nil and u.name == name)) then
                        user = u
                    end
                end
                if user ~= nil then
                    matched[user.key] = true
                end
                local entry = {key = "r" .. info.farmId .. "_" .. i, name = tostring(name or (user ~= nil and user.name) or T("ui_player")),
                    farmId = info.farmId, farmName = info.name, color = info.color, userId = p.userId,
                    isFarmManager = p.isFarmManager == true or p.farmManager == true,
                    lastSeen = type(p.timeLastConnected) == "string" and p.timeLastConnected or nil,
                    permissions = permissionsOf(p), online = user ~= nil, user = user}
                if user ~= nil then
                    entry.isAdmin, entry.isYou = user.isAdmin, user.isYou
                    entry.isFarmManager = entry.isFarmManager or user.isFarmManager == true
                    entry.userId = user.userId
                end
                if entry.isYou and entry.permissions == nil then
                    entry.permissions = ownPermissions()
                end
                add(entry)
            end
        end
        -- online players the farm lists don't have (spectators, or a game that keeps no list on this PC)
        for _, u in ipairs(users) do
            if not matched[u.key] then
                local entry = {key = "o" .. tostring(u.userId), name = u.name, farmId = u.farmId, farmName = u.farmName,
                    color = u.color, userId = u.userId, isFarmManager = u.isFarmManager == true, isAdmin = u.isAdmin,
                    isYou = u.isYou, online = true, user = u}
                if u.isYou then
                    entry.permissions = ownPermissions()
                    if not entry.isFarmManager and u.farmId > 0 then
                        entry.isFarmManager = FOPlayers.hasOwnPermission("farmManager") == true
                    end
                end
                add(entry)
            end
        end
        return list
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Farm statistics and the daily server log
---------------------------------------------------------------------------------------------------------------------

-- the game's farm statistics FarmOps shows (savegame names; distances in km, times in minutes)
FOPlayers.STATS = {"playTime", "traveledDistance", "tractorDistance", "truckDistance", "carDistance", "fuelUsage",
    "seedUsage", "sprayUsage", "workedHectares", "cultivatedHectares", "plowedHectares", "sownHectares",
    "sprayedHectares", "threshedHectares", "workedTime", "baleCount", "wrappedBales", "missionCount", "plantedTreeCount",
    "cutTreeCount", "repairVehicleCount"}

local function statValue(v)
    if type(v) == "number" then
        return {total = v}
    elseif type(v) == "table" and tonumber(v.total) ~= nil then
        return {total = tonumber(v.total), session = tonumber(v.session)}
    end
    return nil
end

-- {[name] = {total, session}} of the stats a farm has (only the ones the game gives); births = every breed*Count summed
function FOPlayers.getFarmStats(farmId)
    local farm = FarmOps.getFarm(farmId)
    local stats = farm ~= nil and farm.stats or nil
    local t = type(stats) == "table" and stats.statistics or nil
    local out = {}
    if type(t) ~= "table" then
        return out
    end
    for _, name in ipairs(FOPlayers.STATS) do
        out[name] = statValue(t[name])
    end
    local births, any = 0, false
    for name, v in pairs(t) do
        if type(name) == "string" and string.match(name, "^breed.+Count$") ~= nil then
            local value = statValue(v)
            if value ~= nil then
                births = births + value.total
                any = true
            end
        end
    end
    if any then
        out.births = {total = births}
    end
    return out
end

-- one farm's numbers now; reads only THAT farm's data (the daily sampler runs on the server for every farm).
-- Cached a few seconds per farm (goals and statistics ask often).
function FOPlayers.farmSnapshot(farmId)
    local farm = farmId ~= nil and FarmOps.getFarm(farmId) or nil
    if farm == nil then
        return nil
    end
    return FOData.cached("players.snapshot." .. tostring(farmId), FOPlayers.TTL, function()
        return FOPlayers.readSnapshot(farmId, farm)
    end)
end

function FOPlayers.readSnapshot(farmId, farm)
    local s = {balance = FarmOps.getBalance(farmId), loan = tonumber(farm.loan) or 0, fields = 0, areaHa = 0, animals = 0,
               machines = 0, machineValue = 0}
    if FOFields ~= nil and FOFields.getAll ~= nil then
        for _, field in ipairs(FOFields.getAll()) do
            if field.ownerFarmId == farmId then
                s.fields = s.fields + 1
                s.areaHa = s.areaHa + (field.areaHa or 0)
            end
        end
    end
    for _, placeable in ipairs(FOData.getOwnPlaceablesWith("spec_husbandryAnimals", farmId)) do
        if placeable.getNumOfAnimals ~= nil then
            s.animals = s.animals + (tonumber(placeable:getNumOfAnimals()) or 0)
        end
    end
    for _, vehicle in pairs(FOData.getVehicles()) do
        if isMachine(vehicle) and vehicle:getOwnerFarmId() == farmId then
            s.machines = s.machines + 1
            if vehicle.getSellPrice ~= nil then
                s.machineValue = s.machineValue + (tonumber(vehicle:getSellPrice()) or 0)
            end
        end
    end
    local stats = FOPlayers.getFarmStats(farmId)
    s.workedHa = stats.workedHectares ~= nil and stats.workedHectares.total or nil
    s.distance = stats.traveledDistance ~= nil and stats.traveledDistance.total or nil
    s.playTime = stats.playTime ~= nil and stats.playTime.total or nil
    s.missions = stats.missionCount ~= nil and stats.missionCount.total or nil
    return s
end

FOPlayers.STATS_LOG = "farmStats"
if FOServerLog ~= nil and FOServerLog.register ~= nil then
    FOServerLog.register(FOPlayers.STATS_LOG, {max = 400})
    FOServerLog.addDailySampler(FOPlayers.STATS_LOG, function(farmId)
        local s = FOPlayers.farmSnapshot(farmId)
        if s == nil then
            return nil
        end
        local entry = {}
        for key, value in pairs(s) do
            if type(value) == "number" then
                entry[key] = math.floor(value * 100 + 0.5) / 100
            end
        end
        return entry
    end)
end

-- no alerts: only a regular look at the user list while the window is closed (see the header)
if FOData ~= nil and FOData.registerAlertSource ~= nil then
    FOData.registerAlertSource("players", function()
        local t = g_time or 0
        if FOPlayers.lastTick == nil or t < FOPlayers.lastTick or t - FOPlayers.lastTick > 10000 then
            FOPlayers.track()
        end
        return {}
    end)
end
