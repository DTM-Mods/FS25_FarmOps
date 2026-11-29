-- Fake contracts for the Contracts module (scripts/data/FOContracts.lua, scripts/views/FOViewContracts.lua).
-- g_missionManager with missions on the fake fields (fields 1-8 of tests/fakegame.lua): four on offer (three with
-- machines to borrow), two running for farm 1 (one close to its deadline, one with borrowed machines), one running for
-- farm 2 (must NOT show), two finished for farm 1 (one done, one timed out) and one finished for farm 2 (must NOT show).
-- Also the mission enums and the game's mission start event, the work area types each contract counts, the mission types
-- with their instance limits and the generation timer (the Contracts > Board tab).

MissionStatus = MissionStatus or {CREATED = 0, PREPARING = 1, RUNNING = 2, FINISHED = 3, DISMISSED = 4}
MissionFinishState = MissionFinishState or {NONE = 0, SUCCESS = 1, FAILED = 2, TIMED_OUT = 3, CANCELED = 4}
MissionManager = MissionManager or {}
MissionManager.MAX_MISSIONS_PER_FARM = MissionManager.MAX_MISSIONS_PER_FARM or 5
MissionManager.MAX_MISSIONS = MissionManager.MAX_MISSIONS or 30
MissionManager.MISSION_GENERATION_INTERVAL = MissionManager.MISSION_GENERATION_INTERVAL or 360000

-- the game's work area types (the same list as tests/fake/machines.lua; whichever loads first defines them)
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

MissionStartEvent = MissionStartEvent or {new = function(mission, farmId, spawnVehicles)
    return {kind = "MissionStartEvent", mission = mission, farmId = farmId, spawnVehicles = spawnVehicles}
end}

local TYPES = {
    plow = {title = "Plowing", perHa = 2800, area = "PLOW"},
    fertilize = {title = "Fertilizing", perHa = 1500, area = "SPRAYER", fill = "FERTILIZER"},
    harvest = {title = "Harvesting", perHa = 3900, area = "CUTTER"},
    stonePick = {title = "Stone picking", perHa = 1900, area = "STONEPICKER"},
    weed = {title = "Weeding", perHa = 1400, area = "WEEDER"},
    sow = {title = "Sowing", perHa = 2600, area = "SOWINGMACHINE"},
    deadwood = {title = "Deadwood", perHa = 0},
}
local typeIds = {}
for name in pairs(TYPES) do
    typeIds[#typeIds + 1] = name
end
table.sort(typeIds)

local Mission = {}
local Mission_mt = {__index = Mission}
function Mission:getUniqueId() return self.uniqueId end
function Mission:getTitle() return TYPES[self.type.name].title end
function Mission:getLocation() return string.format("Farmland %s", self.field:getName()) end
function Mission:getReward() return self.field:getAreaHa() * TYPES[self.type.name].perHa * (1.3 - 0.1 * 2) end
function Mission:getVehicleCosts()
    if self.vehiclesToLoad == nil then return 0 end
    return #self.vehiclesToLoad * 1000 * (0.7 + 0.3 * 2)
end
function Mission:hasLeasableVehicles() return self.vehiclesToLoad ~= nil end
function Mission:isSpawnSpaceAvailable() return true end
function Mission:getIsReadyToStart() return self.status == MissionStatus.CREATED end
function Mission:getIsInProgress() return self.status == MissionStatus.PREPARING or self.status == MissionStatus.RUNNING end
function Mission:getIsRunning() return self.status == MissionStatus.RUNNING end
function Mission:getIsFinished() return self.status == MissionStatus.FINISHED end
function Mission:getWasStarted() return self.status ~= MissionStatus.CREATED end
function Mission:getMinutesLeft() return self.minutesLeft end
function Mission:getActualReward() if self.finishState == MissionFinishState.SUCCESS then return self:getReward() end return 0 end
function Mission:getTotalReward()
    return self:getActualReward() - (self.spawnedVehicles and self:getVehicleCosts() or 0) + (self.reimbursement or 0)
end
function Mission:getDetails()
    local details = {}
    if not self:getWasStarted() or self.spawnedVehicles then
        details[#details + 1] = {title = "Vehicle costs", value = g_i18n:formatMoney(self:getVehicleCosts())}
    end
    details[#details + 1] = {title = "Field", value = self.field:getName()}
    details[#details + 1] = {title = "Field size", value = g_i18n:formatArea(self.field:getAreaHa(), 2)}
    return details
end
function Mission:getWorldPosition() return self.field.posX, self.field.posZ end

local function borrow(...)
    local list = {}
    for _, file in ipairs({...}) do
        list[#list + 1] = {filename = file, configurations = {}}
    end
    return list
end

local missions = {}
local count = 0
local function addMission(def)
    count = count + 1
    local typeId = 1
    for i, name in ipairs(typeIds) do
        if name == def.type then typeId = i end
    end
    local m = setmetatable({uniqueId = "mission" .. count, type = {name = def.type, typeId = typeId}, field = fields[def.field],
        status = def.status or MissionStatus.CREATED, finishState = def.finish or MissionFinishState.NONE, farmId = def.farm,
        completion = def.completion or 0, vehiclesToLoad = def.vehicles, spawnedVehicles = def.leased == true,
        minutesLeft = def.left, reimbursement = def.reimbursement or 0, vehicles = {}}, Mission_mt)
    local t = TYPES[def.type]
    m.workAreaTypes = t.area ~= nil and {[WorkAreaType[t.area]] = true} or {}
    if t.fill ~= nil then
        m.fillTypeIndex = g_fillTypeManager:getFillTypeIndexByName(t.fill)
    end
    missions[#missions + 1] = m
    return m
end

-- on offer
addMission({type = "plow", field = 8, left = 3 * 1440 + 200,
    vehicles = borrow("fake/machines/jd6r250.xml", "fake/machines/karat12.xml")})
addMission({type = "fertilize", field = 7, left = 1440 + 600, vehicles = borrow("fake/machines/t7315.xml")})
addMission({type = "harvest", field = 3, left = 2 * 1440,
    vehicles = borrow("fake/machines/lexion8900.xml", "fake/machines/convio1380.xml", "fake/machines/bandit750.xml")})
addMission({type = "stonePick", field = 6, left = 4 * 1440})
-- running
fakeContracts = {}
fakeContracts.weed = addMission({type = "weed", field = 2, status = MissionStatus.RUNNING, farm = 1, completion = 0.45, left = 300})
fakeContracts.sow = addMission({type = "sow", field = 4, status = MissionStatus.RUNNING, farm = 1, completion = 0.12,
    left = 2 * 1440 + 90, leased = true, vehicles = borrow("fake/machines/mission_seeder.xml", "fake/machines/fendt942.xml")})
addMission({type = "plow", field = 7, status = MissionStatus.RUNNING, farm = 2, completion = 0.6, left = 100})
-- finished
addMission({type = "harvest", field = 1, status = MissionStatus.FINISHED, finish = MissionFinishState.SUCCESS, farm = 1,
    completion = 1, leased = true, vehicles = borrow("fake/machines/lexion8900.xml", "fake/machines/convio1380.xml"),
    reimbursement = 850})
addMission({type = "fertilize", field = 5, status = MissionStatus.FINISHED, finish = MissionFinishState.TIMED_OUT, farm = 1,
    completion = 0.71})
addMission({type = "plow", field = 7, status = MissionStatus.FINISHED, finish = MissionFinishState.SUCCESS, farm = 2, completion = 1})
fakeContracts.missions = missions

g_missionManager = g_missionManager or {}
g_missionManager.missions = missions
g_missionManager.generationTimer = 123000
g_missionManager.missionGenerationInProgress = false
g_missionManager.missionTypes = {}
for i, name in ipairs(typeIds) do
    local used = 0
    for _, m in ipairs(missions) do
        if m.type.name == name and m.status ~= MissionStatus.FINISHED then used = used + 1 end
    end
    g_missionManager.missionTypes[i] = {name = name, typeId = i, data = {numInstances = used, maxNumInstances = name == "plow" and 2 or 3}}
end
function g_missionManager:getMissions() return self.missions end
function g_missionManager:hasFarmReachedMissionLimit(farmId)
    local total = 0
    for _, m in ipairs(self.missions) do
        if m.farmId == farmId and m:getWasStarted() then total = total + 1 end
    end
    return total >= MissionManager.MAX_MISSIONS_PER_FARM
end
