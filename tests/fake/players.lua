-- Fakes for the Multiplayer module (scripts/data/FOPlayers.lua): the players behind the two users of fakegame.lua,
-- farm colours and a farm manager. Player Two sits in a tractor (seen through player:getCurrentVehicle, so the
-- vehicle is not added to the vehicle list other modules read).

-- the players of the player system (the game's PlayerSystem:getPlayerByUserId)
local system = g_currentMission.playerSystem
if system == nil then
    system = {}
    g_currentMission.playerSystem = system
end
system.playersByUserId = system.playersByUserId or {}
if system.getPlayerByUserId == nil then
    function system:getPlayerByUserId(userId)
        return self.playersByUserId[userId]
    end
end

g_localPlayer.userId = g_localPlayer.userId or 1
g_localPlayer.farmId = g_localPlayer.farmId or 1
system.playersByUserId[1] = system.playersByUserId[1] or g_localPlayer

fakePlayerTwoTractor = {
    rootNode = {x = 450, z = -300},
    configFileName = "data/vehicles/fendt/vario900/vario900.xml",
    spec_enterable = {isControlled = true, controllerUserId = 2},
    getFullName = function() return "Fendt 942 Vario" end,
    getName = function() return "942 Vario" end,
    getOwnerFarmId = function() return 2 end,
}
system.playersByUserId[2] = system.playersByUserId[2] or {
    userId = 2,
    farmId = 2,
    rootNode = {x = 450, z = -300},
    getCurrentVehicle = function() return fakePlayerTwoTractor end,
}

-- farm colours (Farm:getColor gives linear rgba) and who manages a farm
if farms ~= nil then
    if farms[2] ~= nil then
        farms[2].getColor = function(_) return {0.55, 0.12, 0.05, 1} end
    end
    if farms[1] ~= nil and farms[1].isUserFarmManager == nil then
        farms[1].isUserFarmManager = function(_, userId) return userId == 1 end
    end
end

-- the farms' player lists with permissions (as the savegame keeps them: farms.xml <players><player .../>):
-- farm 1: Player One (manager, everything) and an offline member with fewer rights; farm 2: Player Two with the
-- permissions as plain fields (the other spelling the reader accepts)
local PERMISSIONS = {"buyVehicle", "sellVehicle", "buyPlaceable", "sellPlaceable", "manageContracts", "manageContracting",
    "tradeAnimals", "createFields", "landscaping", "hireAssistant", "resetVehicle", "manageProductions", "cutTrees",
    "manageRights", "transferMoney", "updateFarm"}
local function permissions(allowed)
    local t = {}
    for _, name in ipairs(PERMISSIONS) do
        t[name] = allowed == true or (type(allowed) == "table" and allowed[name] == true)
    end
    return t
end
if farms ~= nil and farms[1] ~= nil and (farms[1].players == nil or #farms[1].players == 0) then
    farms[1].players = {
        {userId = 1, uniqueUserId = "u-one", isFarmManager = true, lastNickname = "Player One",
         timeLastConnected = "2026/11/28 18:00", permissions = permissions(true)},
        {userId = 7, uniqueUserId = "u-old", isFarmManager = false, lastNickname = "Old Friend",
         timeLastConnected = "2026/10/02 20:15",
         permissions = permissions({hireAssistant = true, manageContracts = true, tradeAnimals = true, cutTrees = true})},
    }
    farms[1].userIdToPlayer = {[1] = farms[1].players[1]}
end
if farms ~= nil and farms[2] ~= nil and (farms[2].players == nil or #farms[2].players == 0) then
    local p = {userId = 2, uniqueUserId = "u-two", farmManager = true, lastNickname = "Player Two",
               timeLastConnected = "2026/11/28 17:40"}
    for name, value in pairs(permissions(true)) do
        p[name] = value
    end
    p.transferMoney = false
    farms[2].players = {p}
end
