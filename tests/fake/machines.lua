-- Fake machines for the Machines module (scripts/data/FASFleet.lua, scripts/views/FASViewMachines.lua).
-- Vehicles in g_currentMission.vehicleSystem.vehicles: tractors (one driven by the player with a cultivator on it, one
-- badly damaged, one almost out of fuel and very dirty), a combine run by an AI helper with its header, a leased tractor, a
-- trailer, plus things the fleet must NOT show: a pallet, a tractor of farm 2 and a machine borrowed for a contract.
-- Also: store items with categories, the AI system with two helper jobs (farm 1 and farm 2), the game's repair /
-- repaint events and the "stopped by user" AI message.

VehiclePropertyState = VehiclePropertyState or {NONE = 0, OWNED = 1, LEASED = 2, MISSION = 3, SHOP_CONFIG = 4}
EconomyManager = EconomyManager or {}
EconomyManager.PER_DAY_LEASING_FACTOR = EconomyManager.PER_DAY_LEASING_FACTOR or 0.01
EconomyManager.DEFAULT_RUNNING_LEASING_FACTOR = EconomyManager.DEFAULT_RUNNING_LEASING_FACTOR or 0.021

-- store items (other files fall through to the shared fake)
local STORE = {}
local CATEGORIES = {TRACTORSL = "Large tractors", TRACTORSM = "Medium tractors", HARVESTERS = "Harvesters", CUTTERS = "Headers",
                    CULTIVATORS = "Cultivators", TRAILERS = "Trailers", PALLETS = "Pallets"}
local function storeItem(file, brand, name, category, price)
    STORE[file] = {name = name, brand = brand, imageFilename = "store/machines/" .. string.lower((name:gsub("[^%w]", ""))) .. ".dds",
                   price = price, categoryName = category, xmlFilename = file, lifetime = 600, runningLeasingFactor = 0.021}
end
storeItem("fake/machines/fendt942.xml", "Fendt", "942 Vario", "TRACTORSL", 395000)
storeItem("fake/machines/karat12.xml", "Lemken", "Karat 12", "CULTIVATORS", 48000)
storeItem("fake/machines/jd6r250.xml", "John Deere", "6R 250", "TRACTORSM", 255000)
storeItem("fake/machines/mf8s.xml", "Massey Ferguson", "8S.305", "TRACTORSM", 230000)
storeItem("fake/machines/lexion8900.xml", "CLAAS", "Lexion 8900", "HARVESTERS", 720000)
storeItem("fake/machines/convio1380.xml", "CLAAS", "Convio 1380", "CUTTERS", 95000)
storeItem("fake/machines/t7315.xml", "New Holland", "T7.315 HD", "TRACTORSL", 290000)
storeItem("fake/machines/bandit750.xml", "Krampe", "Bandit 750", "TRAILERS", 62000)
storeItem("fake/machines/seedpallet.xml", "Lizard", "Seed pallet", "PALLETS", 900)
storeItem("fake/machines/mission_seeder.xml", "Amazone", "Cirrus 6003", "CULTIVATORS", 120000)

local originalItem = g_storeManager.getItemByXMLFilename
function g_storeManager:getItemByXMLFilename(file)
    if STORE[file] ~= nil then
        return STORE[file]
    end
    return originalItem(self, file)
end
local originalCategory = g_storeManager.getCategoryByName
function g_storeManager:getCategoryByName(name)
    if CATEGORIES[name] ~= nil then
        return {name = name, title = CATEGORIES[name]}
    end
    return originalCategory(self, name)
end

local DIESEL = g_fillTypeManager:getFillTypeIndexByName("DIESEL")

-- the vehicle methods FASFleet uses (Vehicle, Wearable, Washable; Motorized, FillUnit, Enterable, AIJobVehicle and
-- Attachable below)
local Fake = {}
local Fake_mt = {__index = Fake}
function Fake:getUniqueId() return self.uniqueId end
function Fake:getOwnerFarmId() return self.ownerFarmId end
function Fake:getFullName() local item = STORE[self.configFileName] return item.brand .. " " .. item.name end
function Fake:getImageFilename() return STORE[self.configFileName].imageFilename end
function Fake:getPropertyState() return self.propertyState end
function Fake:getPrice() return self.price end
function Fake:getDamageAmount() return self.spec_wearable.damage end
function Fake:getWearTotalAmount() return self.spec_wearable.totalAmount end
function Fake:getDirtAmount() return self.spec_washable.dirt end
function Fake:getRepairPrice() return self.price * math.pow(self.spec_wearable.damage, 1.5) * 0.09 end
function Fake:getRepaintPrice() return self.price * math.pow(self.spec_wearable.totalAmount, 2) * 0.05 end
function Fake:getOperatingTime() return self.operatingTime end
function Fake:getSellPrice() return math.max(self.price * 0.75 - self:getRepairPrice() - self:getRepaintPrice(), self.price * 0.03) end
function Fake:getDailyUpkeep() return self.price * 0.0004 * (1 + self.age / 600) end
function Fake:getIsSynchronized() return true end
function Fake:getRootVehicle()
    local v = self
    while v.attacherVehicle ~= nil do v = v.attacherVehicle end
    return v
end
function Fake:getIsAIActive()
    if self.getAttacherVehicle ~= nil and self:getAttacherVehicle() ~= nil then return self:getAttacherVehicle():getIsAIActive() end
    return self.spec_aiJobVehicle ~= nil and self.spec_aiJobVehicle.job ~= nil
end
function Fake:repairVehicle() self.spec_wearable.damage = 0 end
function Fake:repaintVehicle() self.spec_wearable.totalAmount = 0 end

-- only motorized machines have these (Enterable, Motorized, FillUnit, AIJobVehicle)
local Motor = {}
function Motor:getIsControlled() return self.spec_enterable.isControlled end
function Motor:getControllerName() return self.spec_enterable.isControlled and "Player One" or "" end
function Motor:getConsumerFillUnitIndex(fillType) if fillType == DIESEL then return 1 end return nil end
function Motor:getFillUnitFillLevel(i) return self.fuelLevel end
function Motor:getFillUnitCapacity(i) return self.fuelCapacity end
function Motor:stopCurrentAIJob(message)
    local job = self.spec_aiJobVehicle.job
    if job ~= nil then g_currentMission.aiSystem:stopJob(job, message) end
end
-- only implements have this (Attachable)
local function getAttacherVehicle(self) return self.attacherVehicle end

local nextId = 900
local function addVehicle(def)
    nextId = nextId + 1
    local v = setmetatable({id = nextId, uniqueId = def.uid, configFileName = def.file, ownerFarmId = def.farm or 1,
        rootNode = {x = def.x or 0, z = def.z or 0}, propertyState = def.state or VehiclePropertyState.OWNED, age = def.age or 12,
        price = STORE[def.file].price, operatingTime = (def.hours or 0) * 3600000,
        spec_wearable = {damage = def.damage or 0, totalAmount = def.wear or 0}, spec_washable = {dirt = def.dirt or 0}}, Fake_mt)
    if def.motor then
        v.spec_motorized = {}
        v.spec_enterable = {isControlled = def.controlled == true}
        v.spec_aiJobVehicle = {}
        v.fuelCapacity = def.tank or 500
        v.fuelLevel = (def.fuel or 1) * v.fuelCapacity
        for name, fn in pairs(Motor) do
            v[name] = fn
        end
    else
        v.getAttacherVehicle = getAttacherVehicle
    end
    if def.pallet then
        v.spec_pallet = {}
        v.spec_wearable, v.spec_washable = nil, nil
    end
    if def.on ~= nil then
        v.attacherVehicle = def.on
    end
    table.insert(g_currentMission.vehicleSystem.vehicles, v)
    return v
end

fakeMachines = {}
fakeMachines.fendt = addVehicle({uid = "vehicle01", file = "fake/machines/fendt942.xml", motor = true, controlled = true, fuel = 0.64,
    tank = 800, damage = 0.12, wear = 0.35, dirt = 0.2, hours = 412.5, age = 26, x = -300, z = -110})
fakeMachines.karat = addVehicle({uid = "vehicle02", file = "fake/machines/karat12.xml", on = fakeMachines.fendt, damage = 0.08,
    wear = 0.2, dirt = 0.4, hours = 180, age = 26, x = -305, z = -118})
fakeMachines.deere = addVehicle({uid = "vehicle03", file = "fake/machines/jd6r250.xml", motor = true, fuel = 0.42, tank = 480,
    damage = 0.68, wear = 0.55, dirt = 0.3, hours = 2210, age = 70, x = 20, z = 40})
fakeMachines.massey = addVehicle({uid = "vehicle04", file = "fake/machines/mf8s.xml", motor = true, fuel = 0.07, tank = 630,
    damage = 0.18, wear = 0.1, dirt = 0.86, hours = 640, age = 14, x = 30, z = 45})
fakeMachines.lexion = addVehicle({uid = "vehicle05", file = "fake/machines/lexion8900.xml", motor = true, fuel = 0.5, tank = 1150,
    damage = 0.34, wear = 0.25, dirt = 0.5, hours = 950, age = 38, x = -450, z = -300})
fakeMachines.convio = addVehicle({uid = "vehicle06", file = "fake/machines/convio1380.xml", on = fakeMachines.lexion, damage = 0.31,
    wear = 0.2, hours = 600, age = 38, x = -455, z = -292})
fakeMachines.t7 = addVehicle({uid = "vehicle07", file = "fake/machines/t7315.xml", motor = true, fuel = 0.9, tank = 630,
    state = VehiclePropertyState.LEASED, damage = 0.02, wear = 0.03, dirt = 0.05, hours = 12.4, age = 1, x = 60, z = 50})
fakeMachines.bandit = addVehicle({uid = "vehicle08", file = "fake/machines/bandit750.xml", damage = 0.4, wear = 0.6, dirt = 0.1,
    hours = 300, age = 50, x = 35, z = 60})
-- must not show in the fleet
fakeMachines.pallet = addVehicle({uid = "vehicle09", file = "fake/machines/seedpallet.xml", pallet = true, x = 10, z = 10})
fakeMachines.neighbour = addVehicle({uid = "vehicle10", file = "fake/machines/jd6r250.xml", farm = 2, motor = true, fuel = 0.03,
    damage = 0.9, x = 450, z = -300})
fakeMachines.borrowed = addVehicle({uid = "vehicle11", file = "fake/machines/mission_seeder.xml", state = VehiclePropertyState.MISSION,
    damage = 0.7, x = 0, z = -300})

-- helpers and the AI system
local HELPERS = {{index = 1, name = "HANS", title = "Hans"}, {index = 2, name = "LISA", title = "Lisa"}}
g_helperManager = g_helperManager or {}
function g_helperManager:getHelperByIndex(i) return HELPERS[i] end

local JOB_TYPES = {{name = "FIELDWORK", title = "Field work"}, {name = "GOTO", title = "Drive to"}}
g_currentMission.aiJobTypeManager = g_currentMission.aiJobTypeManager or {}
function g_currentMission.aiJobTypeManager:getJobTypeByIndex(i) return JOB_TYPES[i] end

local function newJob(id, farmId, helperIndex, vehicle)
    local job = {jobId = id, startedFarmId = farmId, helperIndex = helperIndex, jobTypeIndex = 1, isRunning = true,
                 vehicleParameter = {getVehicle = function() return vehicle end}}
    function job:getDescription()
        return g_currentMission.aiJobTypeManager:getJobTypeByIndex(self.jobTypeIndex).title .. " - Working on the field"
    end
    vehicle.spec_aiJobVehicle.job = job
    return job
end

g_currentMission.aiSystem = g_currentMission.aiSystem or {}
local aiSystem = g_currentMission.aiSystem
aiSystem.activeJobs = aiSystem.activeJobs or {}
aiSystem.stoppedJobs = aiSystem.stoppedJobs or {}
table.insert(aiSystem.activeJobs, newJob(7, 1, 1, fakeMachines.lexion))
table.insert(aiSystem.activeJobs, newJob(8, 2, 2, fakeMachines.neighbour))
function aiSystem:getActiveJobs() return self.activeJobs end
function aiSystem:getAILimitedReached() return false end
function aiSystem:stopJob(job, message)
    for i = #self.activeJobs, 1, -1 do
        if self.activeJobs[i] == job then table.remove(self.activeJobs, i) end
    end
    for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
        if v.spec_aiJobVehicle ~= nil and v.spec_aiJobVehicle.job == job then v.spec_aiJobVehicle.job = nil end
    end
    table.insert(self.stoppedJobs, {job = job, message = message})
end

AIMessageSuccessStoppedByUser = AIMessageSuccessStoppedByUser or {new = function() return {kind = "AIMessageSuccessStoppedByUser"} end}

-- the game's repair / repaint events (sent to the server through g_client)
WearableRepairEvent = WearableRepairEvent or {new = function(vehicle, atSellingPoint)
    return {kind = "WearableRepairEvent", vehicle = vehicle, atSellingPoint = atSellingPoint}
end}
WearableRepaintEvent = WearableRepaintEvent or {new = function(vehicle)
    return {kind = "WearableRepaintEvent", vehicle = vehicle}
end}
