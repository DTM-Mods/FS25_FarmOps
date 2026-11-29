-- Fake machines for the Machines module (scripts/data/FOFleet.lua, FOFleetLog.lua, scripts/views/FOViewMachines.lua).
-- Vehicles in g_currentMission.vehicleSystem.vehicles: tractors (one driven by the player with a cultivator on it, one
-- badly damaged, one almost out of fuel and very dirty), a combine run by an AI helper with its header, a leased tractor
-- with a fertilizer spreader hitched, a trailer, a plow on field 3, a seeder in the open and a mower on the grass field,
-- plus things the fleet must NOT show: a pallet, a tractor of farm 2 and a machine borrowed for a contract.
-- Work areas, working widths and speeds, motor power and fuel use, needed power (store specs) for the job matcher; map
-- hotspots; the AI system with two helper jobs (farm 1 and farm 2) and the AISystem class the fleet log hooks; the game's
-- repair / repaint events; and, once the mission is loaded, a month of the server's fleet log for farm 1 (daily entries
-- and events: a repair, helper jobs, a lease, a machine that was sold).

VehiclePropertyState = VehiclePropertyState or {NONE = 0, OWNED = 1, LEASED = 2, MISSION = 3, SHOP_CONFIG = 4}
EconomyManager = EconomyManager or {}
EconomyManager.PER_DAY_LEASING_FACTOR = EconomyManager.PER_DAY_LEASING_FACTOR or 0.01
EconomyManager.DEFAULT_RUNNING_LEASING_FACTOR = EconomyManager.DEFAULT_RUNNING_LEASING_FACTOR or 0.021
EconomyManager.getCostMultiplier = EconomyManager.getCostMultiplier or function() return 1 end

-- the game's work area types (the same list as tests/fake/contracts.lua; whichever loads first defines them)
local AREA_TYPES = {"DEFAULT", "AUXILIARY", "CULTIVATOR", "PLOW", "SOWINGMACHINE", "SPRAYER", "CUTTER", "MOWER", "WEEDER",
                    "STONEPICKER", "ROLLER", "TEDDER", "WINDROWER", "BALER", "MULCHER", "FRUITPREPARER", "COMBINECHOPPER"}
if WorkAreaType == nil then
    WorkAreaType = {}
    for i, name in ipairs(AREA_TYPES) do
        WorkAreaType[name] = i
    end
end
if g_workAreaTypeManager == nil then
    g_workAreaTypeManager = {}
    function g_workAreaTypeManager:getWorkAreaTypeNameByIndex(i) return AREA_TYPES[i] end
    function g_workAreaTypeManager:getWorkAreaTypeIndexByName(name) return WorkAreaType[string.upper(name)] end
end

-- store items (other files fall through to the shared fake)
local STORE = {}
local CATEGORIES = {TRACTORSL = "Large tractors", TRACTORSM = "Medium tractors", HARVESTERS = "Harvesters", CUTTERS = "Headers",
                    CULTIVATORS = "Cultivators", TRAILERS = "Trailers", PALLETS = "Pallets", PLOWS = "Plows", SEEDERS = "Seeders",
                    FERTILIZERSPREADERS = "Fertilizer spreaders", MOWERS = "Mowers"}
local function storeItem(file, brand, name, category, price, specs)
    STORE[file] = {name = name, brand = brand, imageFilename = "store/machines/" .. string.lower((name:gsub("[^%w]", ""))) .. ".dds",
                   price = price, categoryName = category, xmlFilename = file, lifetime = 600, runningLeasingFactor = 0.021,
                   specs = specs}
end
storeItem("fake/machines/fendt942.xml", "Fendt", "942 Vario", "TRACTORSL", 395000)
storeItem("fake/machines/karat12.xml", "Lemken", "Karat 12", "CULTIVATORS", 48000, {neededPower = {base = 220}, workingWidth = 4})
storeItem("fake/machines/jd6r250.xml", "John Deere", "6R 250", "TRACTORSM", 255000)
storeItem("fake/machines/mf8s.xml", "Massey Ferguson", "8S.305", "TRACTORSM", 230000)
storeItem("fake/machines/lexion8900.xml", "CLAAS", "Lexion 8900", "HARVESTERS", 720000)
storeItem("fake/machines/convio1380.xml", "CLAAS", "Convio 1380", "CUTTERS", 95000)
storeItem("fake/machines/t7315.xml", "New Holland", "T7.315 HD", "TRACTORSL", 290000)
storeItem("fake/machines/bandit750.xml", "Krampe", "Bandit 750", "TRAILERS", 62000)
storeItem("fake/machines/seedpallet.xml", "Lizard", "Seed pallet", "PALLETS", 900)
storeItem("fake/machines/mission_seeder.xml", "Amazone", "Cirrus 6003", "CULTIVATORS", 120000, {workingWidth = 6})
storeItem("fake/machines/juwel8.xml", "Lemken", "Juwel 8", "PLOWS", 41000, {neededPower = {base = 180}})
storeItem("fake/machines/spirit600.xml", "Väderstad", "Spirit 600S", "SEEDERS", 98000, {neededPower = {base = 200}, workingWidth = 6})
storeItem("fake/machines/zats.xml", "Amazone", "ZA-TS 4200", "FERTILIZERSPREADERS", 36000, {neededPower = {base = 100}})
storeItem("fake/machines/easycut.xml", "Krone", "EasyCut F 320", "MOWERS", 19000, {neededPower = {base = 90}})
storeItem("fake/machines/fendt724.xml", "Fendt", "724 Vario", "TRACTORSM", 210000)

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
local FERTILIZER = g_fillTypeManager:getFillTypeIndexByName("FERTILIZER")
local LIME = g_fillTypeManager:getFillTypeIndexByName("LIME")

g_currentMission.economyManager = g_currentMission.economyManager or {}
if g_currentMission.economyManager.getCostPerLiter == nil then
    function g_currentMission.economyManager:getCostPerLiter(fillType) return fillType == DIESEL and 1.4 or 0.5 end
end
if g_currentMission.setMapTargetHotspot == nil then
    function g_currentMission:setMapTargetHotspot(hotspot) self.currentMapTargetHotspot = hotspot end
end

-- the vehicle methods FOFleet uses (Vehicle, Wearable, Washable; Motorized, FillUnit, Enterable, AIJobVehicle and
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
function Fake:getMapHotspot() return self.mapHotspot end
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
function Fake:getAIWorkAreaWidth()
    local width = 0
    for _, area in ipairs(self.spec_workArea.workAreas) do width = math.max(width, area.workWidth) end
    return width
end
function Fake:getFillUnitSupportsFillType(i, fillType)
    local unit = self.spec_fillUnit.fillUnits[i]
    return unit ~= nil and unit.supportedFillTypes[fillType] == true
end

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
        price = STORE[def.file].price, operatingTime = (def.hours or 0) * 3600000, speedLimit = def.speed,
        spec_wearable = {damage = def.damage or 0, totalAmount = def.wear or 0}, spec_washable = {dirt = def.dirt or 0}}, Fake_mt)
    v.mapHotspot = {name = "hotspot " .. tostring(def.uid)}
    if def.motor then
        v.spec_motorized = {motor = {peakMotorPower = (def.hp or 200) / 1.36},
                            consumersByFillTypeName = {DIESEL = {usage = (def.lph or 20) / 3600000, permanentConsumption = true}}}
        v.spec_enterable = {isControlled = def.controlled == true}
        v.spec_aiJobVehicle = {}
        v.spec_attacherJoints = def.tractor and {} or nil
        v.fuelCapacity = def.tank or 500
        v.fuelLevel = (def.fuel or 1) * v.fuelCapacity
        for name, fn in pairs(Motor) do
            v[name] = fn
        end
    else
        v.getAttacherVehicle = getAttacherVehicle
        v.spec_attachable = {}
    end
    if def.area ~= nil then
        v.spec_workArea = {workAreas = {{type = WorkAreaType[def.area], workWidth = def.width or 3}}}
    end
    if def.fills ~= nil then
        local supported = {}
        for _, ft in ipairs(def.fills) do supported[ft] = true end
        v.spec_fillUnit = {fillUnits = {{supportedFillTypes = supported}}}
    end
    if def.combine then
        v.spec_combine = {}
    end
    if def.cutter then
        v.spec_cutter = {}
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
fakeMachines.fendt = addVehicle({uid = "vehicle01", file = "fake/machines/fendt942.xml", motor = true, tractor = true, controlled = true,
    fuel = 0.64, tank = 800, hp = 415, lph = 38, damage = 0.12, wear = 0.35, dirt = 0.2, hours = 412.5, age = 26, x = -300, z = -110})
fakeMachines.karat = addVehicle({uid = "vehicle02", file = "fake/machines/karat12.xml", on = fakeMachines.fendt, damage = 0.08,
    wear = 0.2, dirt = 0.4, hours = 180, age = 26, x = -305, z = -118, area = "CULTIVATOR", width = 4, speed = 15})
fakeMachines.deere = addVehicle({uid = "vehicle03", file = "fake/machines/jd6r250.xml", motor = true, tractor = true, fuel = 0.42,
    tank = 480, hp = 250, lph = 24, damage = 0.68, wear = 0.55, dirt = 0.3, hours = 2210, age = 70, x = 20, z = 40})
fakeMachines.massey = addVehicle({uid = "vehicle04", file = "fake/machines/mf8s.xml", motor = true, tractor = true, fuel = 0.07,
    tank = 630, hp = 305, lph = 28, damage = 0.18, wear = 0.1, dirt = 0.86, hours = 640, age = 14, x = 30, z = 45})
fakeMachines.lexion = addVehicle({uid = "vehicle05", file = "fake/machines/lexion8900.xml", motor = true, combine = true, fuel = 0.5,
    tank = 1150, hp = 790, lph = 60, damage = 0.34, wear = 0.25, dirt = 0.5, hours = 950, age = 38, x = -450, z = -300, speed = 12})
fakeMachines.convio = addVehicle({uid = "vehicle06", file = "fake/machines/convio1380.xml", on = fakeMachines.lexion, damage = 0.31,
    wear = 0.2, hours = 600, age = 38, x = -455, z = -292, area = "CUTTER", width = 13.8, speed = 10, cutter = true})
fakeMachines.t7 = addVehicle({uid = "vehicle07", file = "fake/machines/t7315.xml", motor = true, tractor = true, fuel = 0.9, tank = 630,
    hp = 313, lph = 29, state = VehiclePropertyState.LEASED, damage = 0.02, wear = 0.03, dirt = 0.05, hours = 12.4, age = 1, x = 60, z = 50})
fakeMachines.bandit = addVehicle({uid = "vehicle08", file = "fake/machines/bandit750.xml", damage = 0.4, wear = 0.6, dirt = 0.1,
    hours = 300, age = 50, x = 35, z = 60})
fakeMachines.plow = addVehicle({uid = "vehicle13", file = "fake/machines/juwel8.xml", damage = 0.05, wear = 0.1, hours = 95, age = 20,
    x = -150, z = 100, area = "PLOW", width = 2.5, speed = 12})
fakeMachines.seeder = addVehicle({uid = "vehicle14", file = "fake/machines/spirit600.xml", damage = 0.1, wear = 0.15, hours = 140,
    age = 30, x = 5, z = 5, area = "SOWINGMACHINE", width = 6, speed = 15})
fakeMachines.spreader = addVehicle({uid = "vehicle15", file = "fake/machines/zats.xml", on = fakeMachines.t7, damage = 0.02, wear = 0.05,
    hours = 30, age = 6, x = 62, z = 52, area = "SPRAYER", width = 24, speed = 18, fills = {FERTILIZER, LIME}})
fakeMachines.mower = addVehicle({uid = "vehicle16", file = "fake/machines/easycut.xml", damage = 0.65, wear = 0.4, hours = 210, age = 44,
    x = 300, z = 120, area = "MOWER", width = 3.2, speed = 18})
-- must not show in the fleet
fakeMachines.pallet = addVehicle({uid = "vehicle09", file = "fake/machines/seedpallet.xml", pallet = true, x = 10, z = 10})
fakeMachines.neighbour = addVehicle({uid = "vehicle10", file = "fake/machines/jd6r250.xml", farm = 2, motor = true, tractor = true,
    fuel = 0.03, damage = 0.9, x = 450, z = -300})
fakeMachines.borrowed = addVehicle({uid = "vehicle11", file = "fake/machines/mission_seeder.xml", state = VehiclePropertyState.MISSION,
    damage = 0.7, x = 0, z = -300})

-- helpers and the AI system
local HELPERS = {{index = 1, name = "HANS", title = "Hans"}, {index = 2, name = "LISA", title = "Lisa"}}
g_helperManager = g_helperManager or {}
function g_helperManager:getHelperByIndex(i) return HELPERS[i] end

local JOB_TYPES = {{name = "FIELDWORK", title = "Field work"}, {name = "GOTO", title = "Drive to"}}
g_currentMission.aiJobTypeManager = g_currentMission.aiJobTypeManager or {}
function g_currentMission.aiJobTypeManager:getJobTypeByIndex(i) return JOB_TYPES[i] end

local function newJob(id, farmId, helperIndex, vehicle, x, z, attach)
    local job = {jobId = id, startedFarmId = farmId, helperIndex = helperIndex, jobTypeIndex = 1, isRunning = true,
                 vehicleParameter = {getVehicle = function() return vehicle end},
                 positionAngleParameter = {getPosition = function() return x, z end}}
    function job:getDescription()
        return g_currentMission.aiJobTypeManager:getJobTypeByIndex(self.jobTypeIndex).title .. " - Working on the field"
    end
    if attach ~= false then
        vehicle.spec_aiJobVehicle.job = job
    end
    return job
end

g_currentMission.aiSystem = g_currentMission.aiSystem or {}
local aiSystem = g_currentMission.aiSystem
aiSystem.activeJobs = aiSystem.activeJobs or {}
aiSystem.stoppedJobs = aiSystem.stoppedJobs or {}
table.insert(aiSystem.activeJobs, newJob(7, 1, 1, fakeMachines.lexion, -450, -300))
table.insert(aiSystem.activeJobs, newJob(8, 2, 2, fakeMachines.neighbour, 450, -300))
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

-- the game's AISystem class (FOFleetLog hooks startJobInternal / stopJobInternal); these only keep the job list
AISystem = AISystem or {}
AISystem.startJobInternal = AISystem.startJobInternal or function(self, job, startFarmId)
    job.startedFarmId = startFarmId
    table.insert(self.activeJobs, job)
end
AISystem.stopJobInternal = AISystem.stopJobInternal or function(self, job, aiMessage)
    for i = #self.activeJobs, 1, -1 do
        if self.activeJobs[i] == job then table.remove(self.activeJobs, i) end
    end
end

AIMessageSuccessStoppedByUser = AIMessageSuccessStoppedByUser or {new = function() return {kind = "AIMessageSuccessStoppedByUser"} end}

-- the game's repair / repaint events (sent to the server through g_client); run does nothing here
WearableRepairEvent = WearableRepairEvent or {new = function(vehicle, atSellingPoint)
    return {kind = "WearableRepairEvent", vehicle = vehicle, atSellingPoint = atSellingPoint}
end}
WearableRepairEvent.run = WearableRepairEvent.run or function(self, connection) end
WearableRepaintEvent = WearableRepaintEvent or {new = function(vehicle)
    return {kind = "WearableRepaintEvent", vehicle = vehicle}
end}
WearableRepaintEvent.run = WearableRepaintEvent.run or function(self, connection) end

---------------------------------------------------------------------------------------------------------------------
-- The server's fleet log for farm 1, written when the mission has loaded (after FOServerLog.load)
---------------------------------------------------------------------------------------------------------------------

-- year / period of an in-game day (the fake savegame: day 52 = year 2, period 6, day 2 of 3)
local function dayStamp(d)
    local idx = d - 36
    if idx >= 0 then
        return 2 + math.floor(idx / 36), math.floor((idx % 36) / 3) + 1
    end
    return 1, math.floor((idx + 36) / 3) + 1
end

-- machine: uid, hours at day 18 and per day, first day, damage start/end, value start, fuel l/h
local SEED = {
    {u = "vehicle01", h = 380, perDay = 1.0, dm0 = 0.05, dm1 = 0.12, v0 = 300000, lph = 30},
    {u = "vehicle02", h = 160, perDay = 0.6, dm0 = 0.02, dm1 = 0.08, v0 = 36000},
    {u = "vehicle03", h = 2150, perDay = 1.8, dm0 = 0.3, dm1 = 0.68, v0 = 170000, lph = 22, repairDay = 30},
    {u = "vehicle04", h = 600, perDay = 1.2, dm0 = 0.1, dm1 = 0.18, v0 = 175000, lph = 26},
    {u = "vehicle05", h = 900, perDay = 4.0, dm0 = 0.2, dm1 = 0.34, v0 = 520000, from = 40, lph = 55},
    {u = "vehicle06", h = 580, perDay = 1.6, dm0 = 0.2, dm1 = 0.31, v0 = 70000, from = 40},
    {u = "vehicle07", h = 0, perDay = 6.2, dm0 = 0, dm1 = 0.02, v0 = 0, first = 50, leased = true, lph = 27},
    {u = "vehicle08", h = 300, perDay = 0, dm0 = 0.4, dm1 = 0.4, v0 = 42000},
    {u = "vehicle12", h = 1500, perDay = 0.8, dm0 = 0.2, dm1 = 0.3, v0 = 64000, last = 40, lph = 18},
}

function fakeMachines.seedLog()
    if FOServerLog == nil then
        return
    end
    for d = 18, 51 do
        local y, p = dayStamp(d - 1)
        for _, s in ipairs(SEED) do
            local first, last = s.first or 18, s.last or 51
            if d >= first and d <= last then
                local working = (s.from == nil or d >= s.from) and d % 4 ~= 0
                s.cur = (s.cur or s.h) + (working and s.perDay or 0)
                local t = (d - 18) / 33
                local entry = {k = "d", u = s.u, y = y, p = p, h = s.cur, dm = s.dm0 + (s.dm1 - s.dm0) * t,
                               v = math.floor(s.v0 * (1 - 0.15 * t)), fu = (working and s.lph ~= nil) and s.perDay * s.lph or 0, day = d}
                if s.leased then
                    entry.ls = true
                end
                if working or d % 3 == 0 or d == first then
                    FOServerLog.append("fleetDaily", 1, entry)
                end
                if d == first and s.first ~= nil then
                    FOServerLog.append("fleetEvents", 1, {k = s.leased and "lease" or "buy", u = s.u, nm = "New Holland T7.315 HD",
                                                         pr = 290000, day = d})
                end
                if d == s.repairDay then
                    FOServerLog.append("fleetEvents", 1, {k = "repair", u = s.u, nm = "John Deere 6R 250", pr = 11800, dm = 0.55, day = d})
                end
                if d == last and s.last ~= nil then
                    FOServerLog.append("fleetEvents", 1, {k = "sell", u = s.u, nm = "Fendt 724 Vario", v = 54000, day = d})
                end
            end
        end
        if d >= 44 and d % 2 == 0 then
            FOServerLog.append("fleetEvents", 1, {k = "jobStart", u = "vehicle05", nm = "CLAAS Lexion 8900", j = d, hp = "Hans", fd = "1",
                                                 fid = 1, ds = "Field work", tm = "08:10", day = d})
            FOServerLog.append("fleetEvents", 1, {k = "jobEnd", u = "vehicle05", nm = "CLAAS Lexion 8900", j = d, hp = "Hans", fd = "1",
                                                 fid = 1, min = 260, wh = 3.6, y = y, p = p, day = d})
        end
    end
    -- the running helper on the combine (started today)
    FOServerLog.append("fleetEvents", 1, {k = "jobStart", u = "vehicle05", nm = "CLAAS Lexion 8900", j = 7, hp = "Hans", fd = "1", fid = 1,
                                         ds = "Field work", tm = "07:45", day = 52})
    -- the hooks: a helper job on the plow tractor (started and stopped), a repair request at the workshop
    if FOFleetLog ~= nil then
        local job = newJob(99, 1, 2, fakeMachines.massey, -150, 100, false)
        AISystem.startJobInternal(g_currentMission.aiSystem, job, 1)
        AISystem.stopJobInternal(g_currentMission.aiSystem, job, AIMessageSuccessStoppedByUser.new())
        WearableRepairEvent.run(WearableRepairEvent.new(fakeMachines.deere, true), {getIsServer = function() return false end})
        FOFleetLog.scan()
        fakeMachines.massey.fuelLevel = fakeMachines.massey.fuelLevel - 12
        FOFleetLog.scan()
    end
end

local previousLoaded = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if previousLoaded ~= nil then
        previousLoaded(...)
    end
    fakeMachines.seedLog()
end
