-- FOContracts: the game's contracts (missions) as the farm sees them, a log of the farm's own contracts (so finished
-- ones stay listed after the game dropped them; the finished ones are kept on this PC by FOHistory, the newest
-- MAX_LOG), and the "contracts" alert source.
--   FOContracts.getAll()        every contract the game knows (any farm), read once per TTL
--   FOContracts.getAvailable()  contracts any farm can still take
--   FOContracts.getActive()     the farm's running contracts {key, title, fieldId, reward, progress, ...} (shared interface)
--   FOContracts.getFinished()   the farm's finished contracts: the game's own + the ones in the log (also from earlier
--                               sessions: FOHistory calls resetLog / loadLog / saveLog with its own file)
--   FOContracts.getStats()      finished contracts per contract type {{typeName, title, count, success, total, average}}
--   FOContracts.byKey(key), FOContracts.formatLeft(minutes), FOContracts.resultText(kind) / resultColor(kind)
--   FOContracts.jobKind(c)      the kind of field work (FOFleet.KINDS) a contract asks for, or nil (transport, wood ...)
--   FOContracts.estimate(c)     with own machines (FOFleet.matchJob) and with the borrowed ones: hours, costs, profit,
--                               profit per hour, which way pays better {kind, own, ownHours, ownCost, ownProfit,
--                               ownPerHour, borrowHours, borrowCost, borrowProfit, borrowPerHour, best, perHour}
--   FOContracts.getRanking()    the contracts on offer with their estimate, best profit per hour first
--   FOContracts.getAdminInfo()  generation timer, limits, totals per contract type (read-only for everybody)
--   FOContracts.setRules(t)     admins: {limit = n | 0 (game default)} or {generate = true}; FOShared kind "conAdmin"
--                               (saved with the savegame, checked by the server, applied on every PC)
-- Contract fields: key, mission, typeName, title, fieldId, fieldName, areaHa, location, reward, vehicleCosts, net,
-- canLease, vehicles ({name, image}), leased, progress (0..1), minutesLeft, state ("available" | "preparing" | "active" |
-- "finished"), dismissed, farmId, result ("success" | "failed" | "timedOut" | "canceled" | "unknown"), totalReward, x, z.
-- Records of the log have the same fields (no mission) plus started, ended (game time stamps), endedSeq, gone, recorded,
-- stored (read from this PC's history file).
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
--   mission.workAreaTypes {[WorkAreaType.X] = true} (what work counts)  AbstractFieldMission.lua:34, 609, PlowMission.lua:30
--                                                                                                            verified
--   mission.fillTypeIndex (fertilize / herbicide / lime / sow contracts)  FS25_BetterContracts betterContracts.lua:746-763
--                                                                                                            unverified
-- Admin (read by everybody; changed only by admins, nothing is deleted):
--   g_missionManager.generationTimer (game ms until the next contract is made; counted down on the server only)
--                                                                  MissionManager.lua:106, 297-308, 353      verified
--   g_missionManager.missionGenerationInProgress                   MissionManager.lua:298, 346, 355          verified
--   MissionManager.MAX_MISSIONS / MISSION_GENERATION_INTERVAL      MissionManager.lua:298, 353 (values stripped;
--                                                                  30 and 360000 by FarmAssistent's probe)   verified names
--   MissionManager.MAX_MISSIONS_PER_FARM (read by hasFarmReachedMissionLimit at every start)  MissionManager.lua:580-589
--                                                                                                            verified
--   g_missionManager.missionTypes {name, data = {numInstances, maxNumInstances}}  MissionManager.lua:92, 706-718 verified
--   MissionManager:update(dt) (every frame, server and clients; we apply the admin rules there)  MissionManager.lua:304
--   "Generate now" sets generationTimer below 0 on the server: the game then makes its next contract as usual
--   (getCanStartNewMissionGeneration, MissionManager.lua:297).

FOContracts = {}
FOContracts.TTL = 2000
FOContracts.ALERT_MINUTES = 6 * 60      -- alert: less than 6 game hours left ...
FOContracts.ALERT_CRITICAL = 60         -- ... critical under 1 hour
FOContracts.ALERT_DONE = 0.95           -- ... unless the contract is almost done
FOContracts.MAX_LOG = 200               -- finished contracts kept in the log (the newest; FOHistory writes them)
FOContracts.log = {}                    -- key -> record of the farm's own contracts this PC saw
FOContracts.logOrder = {}
FOContracts.endedCount = 0              -- order in which this PC saw the farm's contracts end

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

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
    return {name = item ~= nil and item.name or tostring(filename or "?"), image = item ~= nil and item.imageFilename or nil,
            item = item}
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
function FOContracts.gameDetails(c)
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
        FOContracts.endedCount = FOContracts.endedCount + 1
        r.endedSeq = FOContracts.endedCount
    end
    r.ended = r.ended or stamp
end

local function sameContract(r, c)
    return r.typeName == c.typeName and r.fieldId == c.fieldId and r.farmId == c.farmId
end

-- moves a log record to another key (keeps its place in the log)
local function rekey(r, key)
    FOContracts.log[r.key] = nil
    for i, k in ipairs(FOContracts.logOrder) do
        if k == r.key then
            FOContracts.logOrder[i] = key
            break
        end
    end
    r.key = key
    FOContracts.log[key] = r
end

-- the farm's own contracts are kept in a log, so they stay listed after the game removed them
local function record(c, stamp)
    local r = FOContracts.log[c.key]
    if r ~= nil and r.stored and (c.state ~= "finished" or not sameContract(r, c)) then
        -- a contract from an earlier session whose key now belongs to another contract (keys can come back after a
        -- restart, e.g. a client's network ids): the old one keeps its own key
        rekey(r, r.key .. "~" .. tostring(r.endedSeq or 0))
        r = nil
    end
    if r == nil and c.state == "finished" then
        -- the same finished contract as one from an earlier session, but under another key: one entry, not two
        for _, key in ipairs(FOContracts.logOrder) do
            local s = FOContracts.log[key]
            if s ~= nil and s.stored and s.gone and sameContract(s, c) and (s.result == c.result or s.result == "unknown")
                and math.abs((s.reward or 0) - (c.reward or 0)) < 1 then
                rekey(s, c.key)
                r = s
                break
            end
        end
    end
    if r == nil then
        r = {key = c.key, started = stamp}
        FOContracts.log[c.key] = r
        table.insert(FOContracts.logOrder, c.key)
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

function FOContracts.getAll()
    return FOData.cached("contracts.all", FOContracts.TTL, function()
        local list = {}
        if g_missionManager == nil or g_missionManager.getMissions == nil then
            return list
        end
        local farmId = F.getFarmId()
        local stamp = F.formatNow()
        local present = {}
        local first = FOContracts.seenKeys == nil
        FOContracts.seenKeys = FOContracts.seenKeys or {}
        for _, m in ipairs(g_missionManager:getMissions() or {}) do
            local c = readMission(m)
            table.insert(list, c)
            present[c.key] = true
            -- new contracts on the board (this PC's own look: the generation timer is only known on the server)
            if not FOContracts.seenKeys[c.key] then
                FOContracts.seenKeys[c.key] = true
                if not first and c.state == "available" then
                    FOContracts.lastNewSeen = stamp
                    FOContracts.newSeenCount = (FOContracts.newSeenCount or 0) + 1
                end
            end
            if farmId ~= nil and farmId ~= 0 and c.farmId == farmId and c.state ~= "available" then
                record(c, stamp)
            end
        end
        for key, r in pairs(FOContracts.log) do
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
        FOContracts.index = {}
        for _, c in ipairs(list) do
            FOContracts.index[c.key] = c
        end
        return list
    end)
end

function FOContracts.byKey(key)
    FOContracts.getAll()
    local c = FOContracts.index ~= nil and FOContracts.index[key] or nil
    if c == nil and FOContracts.log[key] ~= nil then
        return FOContracts.log[key]
    end
    return c
end

function FOContracts.getAvailable()
    local list = {}
    for _, c in ipairs(FOContracts.getAll()) do
        if c.state == "available" and c.farmId == nil then
            table.insert(list, c)
        end
    end
    return list
end

-- the farm's running contracts (shared interface: key, title, fieldId, reward, progress, ...)
function FOContracts.getActive()
    local list = {}
    local farmId = F.getFarmId()
    for _, c in ipairs(FOContracts.getAll()) do
        if (c.state == "active" or c.state == "preparing") and c.farmId == farmId then
            table.insert(list, c)
        end
    end
    return list
end

-- the farm's finished contracts in the order they ended (oldest first): the game's own (live) and the ones only this
-- session's log still knows
function FOContracts.getFinished()
    local list = {}
    local farmId = F.getFarmId()
    FOContracts.getAll()
    local index = FOContracts.index or {}
    for _, key in ipairs(FOContracts.logOrder) do
        local r = FOContracts.log[key]
        if r ~= nil and r.farmId == farmId and r.state == "finished" then
            local c = index[key]
            if c ~= nil and c.state == "finished" and sameContract(r, c) then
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

---------------------------------------------------------------------------------------------------------------------
-- The log on this PC: FOHistory keeps the finished contracts in its file (history/<savegame>.xml, section "contracts")
---------------------------------------------------------------------------------------------------------------------

function FOContracts.resetLog()
    FOContracts.log = {}
    FOContracts.logOrder = {}
    FOContracts.endedCount = 0
    FOContracts.index = nil
    if FOData ~= nil and FOData.invalidate ~= nil then
        FOData.invalidate("contracts.all")
    end
end

-- keeps at most MAX_LOG finished contracts: the oldest ones the game no longer knows go first; returns the finished
-- records to keep on this PC, oldest first (at most MAX_LOG)
function FOContracts.trimLog()
    local finished = {}
    for _, key in ipairs(FOContracts.logOrder) do
        local r = FOContracts.log[key]
        if r ~= nil and r.state == "finished" then
            table.insert(finished, r)
        end
    end
    F.sortBy(finished, function(r) return r.endedSeq or 0 end)
    local excess = #finished - FOContracts.MAX_LOG
    if excess > 0 then
        local drop = {}
        for _, r in ipairs(finished) do
            if excess <= 0 then
                break
            end
            if r.gone then
                drop[r.key] = true
                FOContracts.log[r.key] = nil
                excess = excess - 1
            end
        end
        local order, kept = {}, {}
        for _, key in ipairs(FOContracts.logOrder) do
            if not drop[key] then
                table.insert(order, key)
            end
        end
        FOContracts.logOrder = order
        for _, r in ipairs(finished) do
            if not drop[r.key] then
                table.insert(kept, r)
            end
        end
        finished = kept
    end
    while #finished > FOContracts.MAX_LOG do
        table.remove(finished, 1)
    end
    return finished
end

-- reads the log of an earlier session (FOHistory.load, after resetLog); a key seen twice counts once
function FOContracts.loadLog(xml, base)
    local i = 0
    local maxSeq = xml:getInt(base .. "#seq") or 0
    while true do
        local k = string.format("%s.c(%d)", base, i)
        local key = xml:getString(k .. "#key")
        if key == nil then
            break
        end
        if FOContracts.log[key] == nil then
            local r = {key = key, state = "finished", stored = true, gone = true, recorded = true,
                typeName = xml:getString(k .. "#type") or "?", title = xml:getString(k .. "#title"),
                fieldId = xml:getInt(k .. "#field"), fieldName = xml:getString(k .. "#fieldName"),
                areaHa = xml:getFloat(k .. "#area"), location = xml:getString(k .. "#location") or "",
                reward = xml:getFloat(k .. "#reward") or 0, vehicleCosts = xml:getFloat(k .. "#costs") or 0,
                leased = xml:getBool(k .. "#leased") == true, progress = xml:getFloat(k .. "#progress") or 0,
                result = xml:getString(k .. "#result") or "unknown", totalReward = xml:getFloat(k .. "#total"),
                farmId = xml:getInt(k .. "#farm"), started = xml:getString(k .. "#started"),
                ended = xml:getString(k .. "#ended"), endedSeq = xml:getInt(k .. "#seq")}
            if r.title == nil or r.title == "" then
                r.title = r.typeName
            end
            if r.endedSeq == nil then
                maxSeq = maxSeq + 1
                r.endedSeq = maxSeq
            end
            maxSeq = math.max(maxSeq, r.endedSeq)
            FOContracts.log[key] = r
            table.insert(FOContracts.logOrder, key)
        end
        i = i + 1
    end
    FOContracts.endedCount = math.max(FOContracts.endedCount, maxSeq)
    FOContracts.trimLog()
end

-- writes the finished contracts of the log (FOHistory.save): only what Finished and Profit show
function FOContracts.saveLog(xml, base)
    xml:setInt(base .. "#seq", FOContracts.endedCount)
    for i, r in ipairs(FOContracts.trimLog()) do
        local k = string.format("%s.c(%d)", base, i - 1)
        xml:setString(k .. "#key", r.key)
        xml:setString(k .. "#type", tostring(r.typeName or "?"))
        xml:setString(k .. "#title", tostring(r.title or r.typeName or "?"))
        if r.fieldId ~= nil then
            xml:setInt(k .. "#field", r.fieldId)
        end
        if r.fieldName ~= nil then
            xml:setString(k .. "#fieldName", tostring(r.fieldName))
        end
        if r.areaHa ~= nil then
            xml:setFloat(k .. "#area", r.areaHa)
        end
        xml:setString(k .. "#location", tostring(r.location or ""))
        xml:setFloat(k .. "#reward", r.reward or 0)
        xml:setFloat(k .. "#costs", r.vehicleCosts or 0)
        xml:setBool(k .. "#leased", r.leased == true)
        xml:setFloat(k .. "#progress", r.progress or 0)
        xml:setString(k .. "#result", r.result or "unknown")
        if r.totalReward ~= nil then
            xml:setFloat(k .. "#total", r.totalReward)
        end
        if r.farmId ~= nil then
            xml:setInt(k .. "#farm", r.farmId)
        end
        if r.started ~= nil then
            xml:setString(k .. "#started", tostring(r.started))
        end
        if r.ended ~= nil then
            xml:setString(k .. "#ended", tostring(r.ended))
        end
        xml:setInt(k .. "#seq", r.endedSeq or 0)
    end
end

-- what a finished contract earned (the game's total when it knows it, else the reward of a success)
function FOContracts.earned(c)
    if c.totalReward ~= nil then
        return c.totalReward
    end
    if c.result == "success" then
        return (c.reward or 0) - (c.leased and (c.vehicleCosts or 0) or 0)
    end
    return 0
end

function FOContracts.getStats()
    local byType, list = {}, {}
    for _, c in ipairs(FOContracts.getFinished()) do
        local s = byType[c.typeName]
        if s == nil then
            s = {typeName = c.typeName, title = c.title, count = 0, success = 0, total = 0, contracts = {}}
            byType[c.typeName] = s
            table.insert(list, s)
        end
        s.count = s.count + 1
        if c.result == "success" or (c.result == "unknown" and FOContracts.earned(c) > 0) then
            s.success = s.success + 1
        end
        s.total = s.total + FOContracts.earned(c)
        table.insert(s.contracts, c)
    end
    for _, s in ipairs(list) do
        s.average = s.success > 0 and s.total / s.success or 0
    end
    F.sortBy(list, function(s) return s.total end, true)
    return list
end

-- "2 d 5 h" / "3 h 20 min" / "expired"
function FOContracts.formatLeft(minutes)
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

function FOContracts.leftColor(c)
    if c.minutesLeft == nil then
        return "faint"
    elseif c.minutesLeft < FOContracts.ALERT_CRITICAL then
        return "bad"
    elseif c.minutesLeft < FOContracts.ALERT_MINUTES then
        return "warn"
    end
    return "good"
end

local RESULT_COLOR = {success = "good", failed = "bad", timedOut = "bad", canceled = "warn", unknown = "dim"}
function FOContracts.resultText(kind)
    return T("con_result_" .. tostring(kind or "unknown"))
end

function FOContracts.resultColor(kind)
    return RESULT_COLOR[kind or "unknown"] or "dim"
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: a running contract close to its deadline
---------------------------------------------------------------------------------------------------------------------

FOData.registerAlertSource("contracts", function()
    local alerts = {}
    for _, c in ipairs(FOContracts.getActive()) do
        if c.minutesLeft ~= nil and c.minutesLeft < FOContracts.ALERT_MINUTES and c.progress < FOContracts.ALERT_DONE then
            table.insert(alerts, {key = "con_time_" .. c.key, module = "contracts", tab = "active", rowKey = c.key, icon = "clock",
                severity = c.minutesLeft < FOContracts.ALERT_CRITICAL and FOData.SEVERITY_CRITICAL or FOData.SEVERITY_WARN,
                order = c.minutesLeft,
                title = T("con_alertTime", c.title),
                text = T("con_alertTimeText", c.location, F.formatPercent(c.progress), FOContracts.formatLeft(c.minutesLeft))})
        end
    end
    return alerts
end)

---------------------------------------------------------------------------------------------------------------------
-- Job matcher for contracts: can the farm do it with its own machines, how long, what does it leave per hour?
---------------------------------------------------------------------------------------------------------------------

FOSettings.register({key = "conRankHelper", kind = "bool", default = true, group = "contracts"})

-- contract type names (without "Mission") and the kind of field work they are
local TYPE_KIND = {plow = "plow", cultivate = "cultivate", sow = "sow", harvest = "harvest", weed = "weed", herbicide = "weed",
                   fertilize = "fertilize", lime = "lime", mow = "mow", mowbale = "mow", tedder = "tedder", bale = "bale",
                   stonepick = "stones", roll = "roll", roller = "roll", hoe = "weed", mulch = "clear", chaff = "harvest"}

local function baseTypeName(typeName)
    local base = string.lower(tostring(typeName or ""))
    base = (string.gsub(base, "mission$", ""))
    return base
end

local function kindFromName(typeName)
    return TYPE_KIND[baseTypeName(typeName)]
end

-- the kind of field work a contract counts (its work area types first, then its type name)
function FOContracts.jobKind(c)
    if c == nil then
        return nil
    end
    local m = c.mission
    if m ~= nil and type(m.workAreaTypes) == "table" and FOFleet ~= nil and FOFleet.areaTypeName ~= nil then
        for index, on in pairs(m.workAreaTypes) do
            local name = on and FOFleet.areaTypeName(index) or nil
            if name == "SPRAYER" then
                local fillName = m.fillTypeIndex ~= nil and F.getFillTypeName(m.fillTypeIndex) or nil
                if fillName == "LIME" then
                    return "lime"
                elseif fillName == "HERBICIDE" then
                    return "weed"
                end
                local byName = kindFromName(c.typeName)
                if byName == "lime" or byName == "weed" then
                    return byName
                end
                return "fertilize"
            elseif name ~= nil and FOFleet.AREA_KIND[name] ~= nil then
                return FOFleet.AREA_KIND[name]
            end
        end
    end
    return kindFromName(c.typeName)
end

-- hours with the borrowed machines: the widest of them (shop specs), at the kind's usual speed
function FOContracts.borrowedHours(c, kind, fallbackWidth)
    if c.areaHa == nil or c.areaHa <= 0 then
        return nil
    end
    local width
    for _, v in ipairs(c.vehicles or {}) do
        local specs = FOFleet.storeSpecs(v.item)
        local w = tonumber(specs.workingWidth)
        if w ~= nil and w > 0 and (width == nil or w > width) then
            width = w
        end
    end
    width = width or fallbackWidth or FOFleet.DEFAULT_WIDTH
    local rate = width * (FOFleet.KIND_SPEED[kind] or 10) * FOFleet.efficiency() / 10
    return rate > 0 and c.areaHa / rate or nil
end

-- own machines vs borrowed ones for a contract on offer (nil for contracts that are not field work)
function FOContracts.estimate(c, list)
    if c == nil or FOFleet == nil or FOFleet.matchJob == nil then
        return nil
    end
    local kind = FOContracts.jobKind(c)
    if kind == nil or c.areaHa == nil or c.areaHa <= 0 then
        return nil
    end
    local helper = FOSettings.get("conRankHelper") ~= false
    local wagePerHour = helper and FOFleet.helperWagePerHour() or 0
    local est = {kind = kind, areaHa = c.areaHa, helper = helper}
    local own = FOFleet.matchJob(kind, c.areaHa, list)
    est.own = own
    if own.ok and own.hours ~= nil then
        est.ownHours = own.hours
        est.ownCost = (own.fuelCost or 0) + own.hours * wagePerHour
        est.ownProfit = (c.reward or 0) - est.ownCost
        est.ownPerHour = est.ownProfit / math.max(own.hours, 0.05)
    end
    if c.canLease then
        local hours = FOContracts.borrowedHours(c, kind, own.ok and own.width or nil)
        est.borrowHours = hours
        est.borrowCost = (c.vehicleCosts or 0) + (hours or 0) * wagePerHour
        est.borrowProfit = (c.reward or 0) - est.borrowCost
        if hours ~= nil then
            est.borrowPerHour = est.borrowProfit / math.max(hours, 0.05)
        end
    end
    -- the better way: own machines when they are ready and pay at least as well
    local ownReady = est.ownPerHour ~= nil and own.free and not own.weak
    if ownReady and (est.borrowPerHour == nil or est.ownPerHour >= est.borrowPerHour) then
        est.best = "own"
    elseif est.borrowPerHour ~= nil then
        est.best = "borrow"
    elseif est.ownPerHour ~= nil then
        est.best = "own"
    end
    if est.best == "own" then
        est.perHour, est.hours, est.profit = est.ownPerHour, est.ownHours, est.ownProfit
    elseif est.best == "borrow" then
        est.perHour, est.hours, est.profit = est.borrowPerHour, est.borrowHours, est.borrowProfit
    end
    return est
end

-- the contracts on offer with their estimate, best profit per hour first (no estimate last)
function FOContracts.getRanking()
    return FOData.cached("contracts.ranking", 3000, function()
        local fleet = FOFleet ~= nil and FOFleet.getAll() or {}
        local list = {}
        for _, c in ipairs(FOContracts.getAvailable()) do
            table.insert(list, {contract = c, est = FOContracts.estimate(c, fleet)})
        end
        F.sortBy(list, function(r) return r.est ~= nil and r.est.perHour or nil end, true)
        return list
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Admin: generation timer, contracts per farm, totals per contract type
---------------------------------------------------------------------------------------------------------------------

FOContracts.ADMIN_KIND = "conAdmin"
FOContracts.MAX_LIMIT = 20

FOShared.registerKind(FOContracts.ADMIN_KIND, {max = 2, validate = function(record, data, senderFarmId, isAdmin)
    if F.isMultiplayer() and not isAdmin then
        return false
    end
    local limit = data.limit
    if limit ~= nil and (type(limit) ~= "number" or limit < 0 or limit > FOContracts.MAX_LIMIT) then
        return false
    end
    return true
end, validateDelete = function(record, existing, senderFarmId, isAdmin)
    return not F.isMultiplayer() or isAdmin == true
end})

function FOContracts.isAdmin()
    return not F.isMultiplayer() or F.isMasterUser()
end

-- the newest admin record of any farm (an admin writes it under their own farm)
function FOContracts.getRules()
    if FOContracts.rulesVersion == FOShared.version then
        return FOContracts.rules
    end
    local best
    local farms = g_farmManager ~= nil and g_farmManager.getFarms ~= nil and g_farmManager:getFarms() or {}
    for _, farm in ipairs(farms) do
        if farm.farmId ~= nil and farm.farmId > 0 then
            local rec = FOShared.get(FOContracts.ADMIN_KIND, "rules", farm.farmId)
            if rec ~= nil and (best == nil or (rec.rev or 0) > (best.rev or 0)) then
                best = rec
            end
        end
    end
    FOContracts.rules = best
    FOContracts.rulesVersion = FOShared.version
    return best
end

-- applies the admin rules on this PC: the contracts-per-farm limit (every PC, so the game's screens agree) and a
-- generation an admin asked for (server)
function FOContracts.applyRules(manager)
    if MissionManager == nil then
        return
    end
    if FOContracts.gameLimit == nil then
        FOContracts.gameLimit = MissionManager.MAX_MISSIONS_PER_FARM
    end
    local rules = FOContracts.getRules()
    local limit = rules ~= nil and tonumber(rules.limit) or 0
    if limit ~= nil and limit > 0 then
        if MissionManager.MAX_MISSIONS_PER_FARM ~= limit then
            MissionManager.MAX_MISSIONS_PER_FARM = limit
        end
        FOContracts.overriding = true
    elseif FOContracts.overriding and FOContracts.gameLimit ~= nil then
        MissionManager.MAX_MISSIONS_PER_FARM = FOContracts.gameLimit
        FOContracts.overriding = false
    end
    local gen = rules ~= nil and tonumber(rules.gen) or 0
    manager = manager or g_missionManager
    if FOContracts.genSeen == nil then
        FOContracts.genSeen = gen
    elseif gen > FOContracts.genSeen then
        FOContracts.genSeen = gen
        if (F.isServer() or not F.isMultiplayer()) and manager ~= nil and manager.generationTimer ~= nil then
            manager.generationTimer = -1
        end
    end
end

if MissionManager ~= nil and MissionManager.update ~= nil then
    MissionManager.update = Utils.prependedFunction(MissionManager.update, function(self, dt)
        if FOShared ~= nil and FOContracts.appliedVersion ~= FOShared.version then
            FOContracts.appliedVersion = FOShared.version
            FOContracts.applyRules(self)
        end
    end)
end

local function firstFarmId()
    local farmId = F.getFarmId()
    if farmId ~= nil and farmId > 0 then
        return farmId
    end
    local farms = g_farmManager ~= nil and g_farmManager.getFarms ~= nil and g_farmManager:getFarms() or {}
    for _, farm in ipairs(farms) do
        if farm.farmId ~= nil and farm.farmId > 0 then
            return farm.farmId
        end
    end
    return nil
end

-- an admin's change: {limit = n} (0 = the game's own) or {generate = true}; false when refused here
function FOContracts.setRules(changes)
    if not FOContracts.isAdmin() then
        return false
    end
    FOContracts.applyRules()
    local rules = FOContracts.getRules() or {}
    local data = {limit = rules.limit or 0, gen = rules.gen or 0, rev = (rules.rev or 0) + 1}
    if changes.limit ~= nil then
        data.limit = F.clamp(math.floor(changes.limit), 0, FOContracts.MAX_LIMIT)
    end
    if changes.generate then
        data.gen = data.gen + 1
    end
    local farmId = firstFarmId()
    if farmId == nil then
        return false
    end
    local ok = FOShared.put(FOContracts.ADMIN_KIND, "rules", data, farmId)
    FOContracts.applyRules()
    return ok
end

-- a contract type's title: the title of one of its contracts, the game's text, or its name made readable
local function typeTitle(name, titles)
    if titles[name] ~= nil then
        return titles[name]
    end
    local base = string.gsub(tostring(name or "?"), "[Mm]ission$", "")
    local key = "contract_field_" .. base .. "_title"
    if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    local spaced = string.gsub(base, "(%l)(%u)", "%1 %2")
    return string.upper(string.sub(spaced, 1, 1)) .. string.lower(string.sub(spaced, 2))
end

function FOContracts.getAdminInfo()
    FOContracts.applyRules()
    local manager = g_missionManager
    local farmId = F.getFarmId()
    local info = {isServer = F.isServer() or not F.isMultiplayer(), isAdmin = FOContracts.isAdmin(), types = {},
                  offered = 0, running = 0, mine = 0, total = 0}
    if MissionManager ~= nil then
        info.limit = MissionManager.MAX_MISSIONS_PER_FARM
        info.maxMissions = MissionManager.MAX_MISSIONS
        info.interval = MissionManager.MISSION_GENERATION_INTERVAL
    end
    info.gameLimit = FOContracts.gameLimit or info.limit
    local rules = FOContracts.getRules()
    if rules ~= nil and (tonumber(rules.limit) or 0) > 0 then
        info.custom = rules.limit
    end
    if info.isServer and manager ~= nil then
        info.timer = tonumber(manager.generationTimer)
        info.generating = manager.missionGenerationInProgress == true
    end
    info.lastNew = FOContracts.lastNewSeen
    info.newCount = FOContracts.newSeenCount or 0
    -- totals per contract type
    local byName, titles = {}, {}
    local function typeOf(name)
        local t = byName[name]
        if t == nil then
            t = {name = name, offered = 0, running = 0, mine = 0, finished = 0, done = 0, earned = 0, reward = 0}
            byName[name] = t
            table.insert(info.types, t)
        end
        return t
    end
    if manager ~= nil and manager.missionTypes ~= nil then
        for _, mt in ipairs(manager.missionTypes) do
            if mt.name ~= nil then
                local t = typeOf(mt.name)
                if mt.data ~= nil then
                    t.instances = mt.data.numInstances
                    t.maxInstances = mt.data.maxNumInstances
                end
            end
        end
    end
    for _, c in ipairs(FOContracts.getAll()) do
        local t = typeOf(c.typeName)
        titles[c.typeName] = titles[c.typeName] or c.title
        info.total = info.total + 1
        if c.state == "available" and c.farmId == nil then
            t.offered = t.offered + 1
            t.reward = t.reward + (c.reward or 0)
            info.offered = info.offered + 1
        elseif c.state == "active" or c.state == "preparing" then
            t.running = t.running + 1
            info.running = info.running + 1
            if c.farmId == farmId then
                t.mine = t.mine + 1
                info.mine = info.mine + 1
            end
        end
    end
    for _, c in ipairs(FOContracts.getFinished()) do
        local t = typeOf(c.typeName)
        titles[c.typeName] = titles[c.typeName] or c.title
        t.finished = t.finished + 1
        if c.result == "success" then
            t.done = t.done + 1
        end
        t.earned = t.earned + FOContracts.earned(c)
    end
    for _, t in ipairs(info.types) do
        t.title = typeTitle(t.name, titles)
        t.key = "type_" .. tostring(t.name)
    end
    return info
end
