-- FASEvents: network events of the shared farm data (FASShared).
--   FASSharedEvent  one change. Client -> server: the server checks who sent it (their farm, admin or not), applies it
--                   and sends it to every client. Server -> client: the client applies it.
--   FASSyncEvent    everything, server -> a player who just joined.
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

FASSharedEvent = {}
local FASSharedEvent_mt = Class(FASSharedEvent, Event)
InitEventClass(FASSharedEvent, "FASSharedEvent")

function FASSharedEvent.emptyNew()
    return Event.new(FASSharedEvent_mt)
end

function FASSharedEvent.new(record)
    local self = FASSharedEvent.emptyNew()
    self.record = record
    return self
end

function FASSharedEvent:writeStream(streamId, connection)
    writeRecord(streamId, self.record)
end

function FASSharedEvent:readStream(streamId, connection)
    self.record = FASShared.normalize(readRecord(streamId))
    self:run(connection)
end

function FASSharedEvent:run(connection)
    if connection:getIsServer() then
        -- a client, from the server
        FASShared.apply(self.record)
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
    if FASShared.isAllowed(self.record, senderFarmId, isAdmin) then
        FASShared.applyAndSend(self.record)
    else
        FarmAssist.log("refused a change from user %s (farm %s): %s %s", tostring(userId), tostring(senderFarmId),
            tostring(self.record.kind), tostring(self.record.op))
    end
end

---------------------------------------------------------------------------------------------------------------------

FASSyncEvent = {}
local FASSyncEvent_mt = Class(FASSyncEvent, Event)
InitEventClass(FASSyncEvent, "FASSyncEvent")

function FASSyncEvent.emptyNew()
    return Event.new(FASSyncEvent_mt)
end

function FASSyncEvent.new(records)
    local self = FASSyncEvent.emptyNew()
    self.records = records
    return self
end

function FASSyncEvent:writeStream(streamId, connection)
    streamWriteInt32(streamId, #self.records)
    for _, record in ipairs(self.records) do
        writeRecord(streamId, record)
    end
end

function FASSyncEvent:readStream(streamId, connection)
    local count = streamReadInt32(streamId)
    self.records = {}
    for _ = 1, count do
        table.insert(self.records, readRecord(streamId))
    end
    self:run(connection)
end

function FASSyncEvent:run(connection)
    if connection:getIsServer() then
        FASShared.replaceAll(self.records)
        FarmAssist.log("farm data from the server: %d records", #self.records)
    end
end

-- a player finished joining: send them everything
if FSBaseMission ~= nil and FSBaseMission.onConnectionFinishedLoading ~= nil then
    FSBaseMission.onConnectionFinishedLoading = Utils.prependedFunction(FSBaseMission.onConnectionFinishedLoading,
        function(mission, connection)
            if connection ~= nil and not connection:getIsServer() then
                connection:sendEvent(FASSyncEvent.new(FASShared.allRecords()))
            end
        end)
end
