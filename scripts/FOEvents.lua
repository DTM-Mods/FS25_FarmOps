-- FOEvents: network events of the shared farm data (FOShared).
--   FOSharedEvent  one change. Client -> server: the server checks who sent it (their farm, admin or not), applies it
--                   and sends it to every client. Server -> client: the client applies it.
--                   A change the server refuses goes back to its sender only, marked refused = true.
--   FOSyncEvent    everything, server -> a player who just joined.
-- A record is a flat table of strings/numbers/booleans; on the wire it is a list of key/value strings.

local function writeRecord(streamId, record)
    local keys = {}
    for key, value in pairs(record) do
        if type(value) ~= "table" and type(value) ~= "function" then
            table.insert(keys, key)
        end
    end
    streamWriteUInt8(streamId, #keys)
    for _, key in ipairs(keys) do
        streamWriteString(streamId, key)
        streamWriteString(streamId, tostring(record[key]))
    end
end

local function readRecord(streamId)
    local record = {}
    local count = streamReadUInt8(streamId)
    for _ = 1, count do
        local key = streamReadString(streamId)
        record[key] = streamReadString(streamId)
    end
    return record
end

---------------------------------------------------------------------------------------------------------------------

FOSharedEvent = {}
local FOSharedEvent_mt = Class(FOSharedEvent, Event)
InitEventClass(FOSharedEvent, "FOSharedEvent")

function FOSharedEvent.emptyNew()
    return Event.new(FOSharedEvent_mt)
end

function FOSharedEvent.new(record)
    local self = FOSharedEvent.emptyNew()
    self.record = record
    return self
end

function FOSharedEvent:writeStream(streamId, connection)
    writeRecord(streamId, self.record)
end

function FOSharedEvent:readStream(streamId, connection)
    self.record = FOShared.normalize(readRecord(streamId))
    self:run(connection)
end

function FOSharedEvent:run(connection)
    if connection:getIsServer() then
        -- a client, from the server: a change, or one of ours the server refused (CORE-192)
        if self.record.refused == true or self.record.refused == "true" then
            FOShared.onRefused(self.record)
        else
            FOShared.apply(self.record)
        end
        return
    end
    -- the server, from a client: who is it?
    local mission = g_currentMission
    local userManager = mission ~= nil and mission.userManager or nil
    local userId = userManager ~= nil and userManager:getUserIdByConnection(connection) or nil
    local farm = userId ~= nil and g_farmManager ~= nil and g_farmManager:getFarmByUserId(userId) or nil
    local user = userId ~= nil and userManager:getUserByUserId(userId) or nil
    local isAdmin = user ~= nil and user.getIsMasterUser ~= nil and user:getIsMasterUser() or false
    local senderFarmId = farm ~= nil and farm.farmId or 0
    if FOShared.isAllowed(self.record, senderFarmId, isAdmin) then
        FOShared.applyAndSend(self.record)
    else
        FarmOps.log("refused a change from user %s (farm %s): %s %s", tostring(userId), tostring(senderFarmId),
            tostring(self.record.kind), tostring(self.record.op))
        -- back to the sender only, marked as refused, so their player hears about it (CORE-192)
        local reply = {}
        for key, value in pairs(self.record) do
            reply[key] = value
        end
        reply.refused = "true"
        connection:sendEvent(FOSharedEvent.new(reply))
    end
end

---------------------------------------------------------------------------------------------------------------------

FOSyncEvent = {}
local FOSyncEvent_mt = Class(FOSyncEvent, Event)
InitEventClass(FOSyncEvent, "FOSyncEvent")

function FOSyncEvent.emptyNew()
    return Event.new(FOSyncEvent_mt)
end

function FOSyncEvent.new(records)
    local self = FOSyncEvent.emptyNew()
    self.records = records
    return self
end

function FOSyncEvent:writeStream(streamId, connection)
    streamWriteInt32(streamId, #self.records)
    for _, record in ipairs(self.records) do
        writeRecord(streamId, record)
    end
end

function FOSyncEvent:readStream(streamId, connection)
    local count = streamReadInt32(streamId)
    self.records = {}
    for _ = 1, count do
        table.insert(self.records, readRecord(streamId))
    end
    self:run(connection)
end

function FOSyncEvent:run(connection)
    if connection:getIsServer() then
        FOShared.replaceAll(self.records)
        FarmOps.log("farm data from the server: %d records", #self.records)
    end
end

-- a player finished joining: send them everything
if FSBaseMission ~= nil and FSBaseMission.onConnectionFinishedLoading ~= nil then
    FSBaseMission.onConnectionFinishedLoading = Utils.prependedFunction(FSBaseMission.onConnectionFinishedLoading,
        function(mission, connection)
            if connection ~= nil and not connection:getIsServer() then
                connection:sendEvent(FOSyncEvent.new(FOShared.allRecords()))
            end
        end)
end
