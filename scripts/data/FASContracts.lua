-- FASContracts: the game's contracts (missions) as the farm sees them, a small log of the farm's own contracts this
-- session (so finished ones stay listed after the game dropped them), and the "contracts" alert source.
--   FASContracts.getAll()        every contract the game knows (any farm), read once per TTL
--   FASContracts.getAvailable()  contracts any farm can still take
--   FASContracts.getActive()     the farm's running contracts {key, title, fieldId, reward, progress, ...} (shared interface)
--   FASContracts.getFinished()   the farm's finished contracts: the game's own + the ones recorded this session
--   FASContracts.getStats()      finished contracts per contract type {{typeName, title, count, success, total, average}}
--   FASContracts.byKey(key), FASContracts.formatLeft(minutes), FASContracts.resultText(kind) / resultColor(kind)
-- Contract fields: key, mission, typeName, title, fieldId, fieldName, areaHa, location, reward, vehicleCosts, net,
-- canLease, vehicles ({name, image}), leased, progress (0..1), minutesLeft, state ("available" | "preparing" | "active" |
-- "finished"), dismissed, farmId, result ("success" | "failed" | "timedOut" | "canceled" | "unknown"), totalReward, x, z.
-- Records of the log have the same fields (no mission) plus started, ended (game time stamps), gone, recorded.
--
-- Game functions and fields used (line numbers of the stripped FS25 game source, gs/dataS/scripts/missions/...):
--   g_missionManager:getMissions()                                 MissionManager.lua:519                    verified
--   g_missionManager:hasFarmReachedMissionLimit(farmId)            MissionManager.lua:580                    verified
--   mission.type.name                                              MissionManager.lua:395, AbstractMission.lua:265 verified
--   mission:getIsReadyToStart / getIsInProgress / getIsRunning / getIsFinished / getWasStarted   AbstractMission.lua:790-822
--                                                                                                            verified
--   mission.farmId (set when a farm starts it)                     MissionManager.lua:474, AbstractMission.lua:274 verified
--   mission.finishState, MissionFinishState.SUCCESS/FAILED/TIMED_OUT/CANCELED  AbstractMission.lua:374-485,
--                                                                  MissionManager.lua:497 (names verified, the enum
--                                                                  table itself is not in the stripped source)
--   mission:getTitle(), getLocation()                              AbstractMission.lua:868, 832; AbstractFieldMission.lua:104
--   mission.field, field:getId() / getName() / getAreaHa()         AbstractFieldMission.lua:57-66, 104, 537  verified
--   mission:getReward()                                            AbstractMission.lua:651, AbstractFieldMission.lua:550
--   mission:getVehicleCosts(), mission.vehiclesToLoad {filename}   AbstractMission.lua:636, 78, 551-562      verified
--   mission:hasLeasableVehicles(), isSpawnSpaceAvailable()         AbstractMission.lua:965, 971              verified
--   mission.spawnedVehicles (the farm borrowed the vehicles)       AbstractMission.lua:56, 668               verified
--   mission:getTotalReward()                                       AbstractMission.lua:694                   verified
--   mission.completion (0..1, also on clients)                     AbstractMission.lua:300-311, 412          verified
--   mission:getMinutesLeft() (nil = no end date)                   AbstractMission.lua:723                   verified
--   mission:getDetails() -> {{title, value}}                       AbstractMission.lua:844, AbstractFieldMission.lua:533
--   mission:getUniqueId() (server), mission.id, mission.generationTime  AbstractMission.lua:535, MissionManager.lua:988
--                                                                  (mission.id = network object id: unverified)
--   mission:getWorldPosition()                                     AbstractMission.lua:1016, AbstractFieldMission.lua:98
--   g_storeManager:getItemByXMLFilename(f).name / imageFilename    shop/StoreManager.lua:695, 933, 940       verified

FASContracts = {}
FASContracts.TTL = 2000
FASContracts.ALERT_MINUTES = 6 * 60      -- alert: less than 6 game hours left ...
FASContracts.ALERT_CRITICAL = 60         -- ... critical under 1 hour
FASContracts.ALERT_DONE = 0.95           -- ... unless the contract is almost done
FASContracts.log = {}                    -- key -> record of the farm's own contracts seen this session
FASContracts.logOrder = {}
FASContracts.endedCount = 0              -- order in which this PC saw the farm's contracts end

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local function missionKey(m)
    local id = m.getUniqueId ~= nil and m:getUniqueId() or nil
    if id == nil then
        id = m.id or m.generationTime
    end
    return "c" .. tostring(id or m)
end

local function resultOf(m)
    local s = m.finishState
    local states = MissionFinishState
    if states == nil or s == nil then
        return "unknown"
    elseif s == states.SUCCESS then
        return "success"
    elseif s == states.TIMED_OUT then
        return "timedOut"
    elseif s == states.CANCELED then
        return "canceled"
    elseif s == states.FAILED then
        return "failed"
    end
    return "unknown"
end

local function stateOf(m)
    if m.getIsReadyToStart ~= nil and m:getIsReadyToStart() then
        return "available"
    elseif m.getIsInProgress ~= nil and m:getIsInProgress() then
        if m.getIsRunning ~= nil and not m:getIsRunning() then
            return "preparing"
        end
        return "active"
    end
    -- finished, or dismissed (paid out, about to be deleted)
    return "finished"
end

local function storeVehicle(filename)
    local item
    if filename ~= nil and g_storeManager ~= nil and g_storeManager.getItemByXMLFilename ~= nil then
        item = g_storeManager:getItemByXMLFilename(filename)
    end
    return {name = item ~= nil and item.name or tostring(filename or "?"), image = item ~= nil and item.imageFilename or nil}
end

local function readMission(m)
    local c = {key = missionKey(m), mission = m}
    c.typeName = m.type ~= nil and m.type.name or "?"
    c.title = m.getTitle ~= nil and m:getTitle() or nil
    if c.title == nil or c.title == "" then
        c.title = c.typeName
    end
    local field = m.field
    if field ~= nil and field.getId ~= nil then
        c.fieldId = field:getId()
        c.fieldName = field.getName ~= nil and field:getName() or tostring(c.fieldId)
        c.areaHa = field.getAreaHa ~= nil and field:getAreaHa() or nil
    end
    c.location = m.getLocation ~= nil and m:getLocation() or ""
    if c.location == "" and c.fieldName ~= nil then
        c.location = T("ui_field", c.fieldName)
    end
    c.reward = m.getReward ~= nil and (m:getReward() or 0) or (m.reward or 0)
    c.vehicleCosts = m.getVehicleCosts ~= nil and (m:getVehicleCosts() or 0) or 0
    c.canLease = m.hasLeasableVehicles ~= nil and m:hasLeasableVehicles() and m.vehiclesToLoad ~= nil and #m.vehiclesToLoad > 0
    c.vehicles = {}
    for _, info in ipairs(m.vehiclesToLoad or {}) do
        table.insert(c.vehicles, storeVehicle(info.filename))
    end
    c.leased = m.spawnedVehicles == true
    c.net = c.reward - (c.canLease and c.vehicleCosts or 0)
    c.progress = F.clamp(tonumber(m.completion) or 0, 0, 1)
    c.minutesLeft = m.getMinutesLeft ~= nil and m:getMinutesLeft() or nil
    c.state = stateOf(m)
    c.dismissed = c.state == "finished" and m.getIsFinished ~= nil and not m:getIsFinished()
    c.farmId = m.farmId
    if c.state == "finished" then
        c.result = resultOf(m)
        c.totalReward = m.getTotalReward ~= nil and m:getTotalReward() or nil
    end
    -- a field contract's position is its field's (AbstractFieldMission:getWorldPosition asks the field)
    if m.getWorldPosition ~= nil and (field == nil or field.getIndicatorPosition ~= nil) then
        local x, z = m:getWorldPosition()
        if x ~= nil and z ~= nil and (x ~= 0 or z ~= 0) then
            c.x, c.z = x, z
        end
    end
    return c
end

-- the details the game itself shows for a contract ({title, value} pairs; texts of the game)
function FASContracts.gameDetails(c)
    local m = c ~= nil and c.mission or nil
    if m == nil or m.getDetails == nil or c.dismissed or c.recorded then
        return {}
    end
    local list = {}
    for _, d in ipairs(m:getDetails() or {}) do
        if d.title ~= nil and d.value ~= nil then
            table.insert(list, {label = tostring(d.title), value = tostring(d.value)})
        end
    end
    return list
end

local function markEnded(r, stamp)
    if r.endedSeq == nil then
        FASContracts.endedCount = FASContracts.endedCount + 1
        r.endedSeq = FASContracts.endedCount
    end
    r.ended = r.ended or stamp
end

-- the farm's own contracts are kept in a log, so they stay listed after the game removed them
local function record(c, stamp)
    local r = FASContracts.log[c.key]
    if r == nil then
        r = {key = c.key, started = stamp}
        FASContracts.log[c.key] = r
        table.insert(FASContracts.logOrder, c.key)
    end
    for _, k in ipairs({"typeName", "title", "fieldId", "fieldName", "areaHa", "location", "reward", "vehicleCosts", "leased",
                        "progress", "state", "result", "totalReward", "farmId"}) do
        if c[k] ~= nil then
            r[k] = c[k]
        end
    end
    if c.state == "finished" then
        markEnded(r, stamp)
    end
    r.gone = false
end

function FASContracts.getAll()
    return FASData.cached("contracts.all", FASContracts.TTL, function()
        local list = {}
        if g_missionManager == nil or g_missionManager.getMissions == nil then
            return list
        end
        local farmId = F.getFarmId()
        local stamp = F.formatNow()
        local present = {}
        for _, m in ipairs(g_missionManager:getMissions() or {}) do
            local c = readMission(m)
            table.insert(list, c)
            present[c.key] = true
            if farmId ~= nil and farmId ~= 0 and c.farmId == farmId and c.state ~= "available" then
                record(c, stamp)
            end
        end
        for key, r in pairs(FASContracts.log) do
            if not present[key] and not r.gone then
                r.gone = true
                if r.state ~= "finished" then
                    -- it vanished while running: finished and paid out between two looks
                    r.state = "finished"
                    r.result = r.result or "unknown"
                end
                markEnded(r, stamp)
            end
        end
        FASContracts.index = {}
        for _, c in ipairs(list) do
            FASContracts.index[c.key] = c
        end
        return list
    end)
end

function FASContracts.byKey(key)
    FASContracts.getAll()
    local c = FASContracts.index ~= nil and FASContracts.index[key] or nil
    if c == nil and FASContracts.log[key] ~= nil then
        return FASContracts.log[key]
    end
    return c
end

function FASContracts.getAvailable()
    local list = {}
    for _, c in ipairs(FASContracts.getAll()) do
        if c.state == "available" and c.farmId == nil then
            table.insert(list, c)
        end
    end
    return list
end

-- the farm's running contracts (shared interface: key, title, fieldId, reward, progress, ...)
function FASContracts.getActive()
    local list = {}
    local farmId = F.getFarmId()
    for _, c in ipairs(FASContracts.getAll()) do
        if (c.state == "active" or c.state == "preparing") and c.farmId == farmId then
            table.insert(list, c)
        end
    end
    return list
end

-- the farm's finished contracts in the order they ended (oldest first): the game's own (live) and the ones only this
-- session's log still knows
function FASContracts.getFinished()
    local list = {}
    local farmId = F.getFarmId()
    FASContracts.getAll()
    local index = FASContracts.index or {}
    for _, key in ipairs(FASContracts.logOrder) do
        local r = FASContracts.log[key]
        if r ~= nil and r.farmId == farmId and r.state == "finished" then
            local c = index[key]
            if c ~= nil and c.state == "finished" then
                c.started, c.ended, c.endedSeq = r.started, r.ended, r.endedSeq
                table.insert(list, c)
            else
                r.recorded = true
                table.insert(list, r)
            end
        end
    end
    F.sortBy(list, function(c) return c.endedSeq or 0 end)
    return list
end

-- what a finished contract earned (the game's total when it knows it, else the reward of a success)
function FASContracts.earned(c)
    if c.totalReward ~= nil then
        return c.totalReward
    end
    if c.result == "success" then
        return (c.reward or 0) - (c.leased and (c.vehicleCosts or 0) or 0)
    end
    return 0
end

function FASContracts.getStats()
    local byType, list = {}, {}
    for _, c in ipairs(FASContracts.getFinished()) do
        local s = byType[c.typeName]
        if s == nil then
            s = {typeName = c.typeName, title = c.title, count = 0, success = 0, total = 0, contracts = {}}
            byType[c.typeName] = s
            table.insert(list, s)
        end
        s.count = s.count + 1
        if c.result == "success" or (c.result == "unknown" and FASContracts.earned(c) > 0) then
            s.success = s.success + 1
        end
        s.total = s.total + FASContracts.earned(c)
        table.insert(s.contracts, c)
    end
    for _, s in ipairs(list) do
        s.average = s.success > 0 and s.total / s.success or 0
    end
    F.sortBy(list, function(s) return s.total end, true)
    return list
end

-- "2 d 5 h" / "3 h 20 min" / "expired"
function FASContracts.formatLeft(minutes)
    if minutes == nil then
        return T("con_noDeadline")
    end
    if minutes <= 0 then
        return T("con_expired")
    end
    local m = math.floor(minutes)
    local days = math.floor(m / 1440)
    local hours = math.floor((m % 1440) / 60)
    if days > 0 then
        return T("con_leftDays", days, hours)
    end
    return T("con_leftHours", hours, m % 60)
end

function FASContracts.leftColor(c)
    if c.minutesLeft == nil then
        return "faint"
    elseif c.minutesLeft < FASContracts.ALERT_CRITICAL then
        return "bad"
    elseif c.minutesLeft < FASContracts.ALERT_MINUTES then
        return "warn"
    end
    return "good"
end

local RESULT_COLOR = {success = "good", failed = "bad", timedOut = "bad", canceled = "warn", unknown = "dim"}
function FASContracts.resultText(kind)
    return T("con_result_" .. tostring(kind or "unknown"))
end

function FASContracts.resultColor(kind)
    return RESULT_COLOR[kind or "unknown"] or "dim"
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: a running contract close to its deadline
---------------------------------------------------------------------------------------------------------------------

FASData.registerAlertSource("contracts", function()
    local alerts = {}
    for _, c in ipairs(FASContracts.getActive()) do
        if c.minutesLeft ~= nil and c.minutesLeft < FASContracts.ALERT_MINUTES and c.progress < FASContracts.ALERT_DONE then
            table.insert(alerts, {key = "con_time_" .. c.key, module = "contracts", tab = "active", rowKey = c.key, icon = "clock",
                severity = c.minutesLeft < FASContracts.ALERT_CRITICAL and FASData.SEVERITY_CRITICAL or FASData.SEVERITY_WARN,
                order = c.minutesLeft,
                title = T("con_alertTime", c.title),
                text = T("con_alertTimeText", c.location, F.formatPercent(c.progress), FASContracts.formatLeft(c.minutesLeft))})
        end
    end
    return alerts
end)
