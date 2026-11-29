-- FOServerLog: logs the SERVER keeps for every farm (money changes, harvests, daily snapshots ...), so the history is
-- complete even when no player of the farm was online. Saved with the savegame (farmOpsLogs.xml).
-- Players get their farm's entries on demand: FOServerLog.get(name) on a client returns what it has and asks the
-- server for newer entries (FOLogRequestEvent -> FOLogDataEvent), at most every REQUEST_INTERVAL; a view just
-- shows what is there and is built again a moment later. In single player and on the server everything is local.
--
--   FOServerLog.register(name, {max = 2000})                 a log (call when the script loads)
--   FOServerLog.append(name, farmId, entry)                   server / single player only; entry = flat table of
--                                                             strings, numbers, booleans (gets .seq and .day)
--   FOServerLog.get(name, farmId) -> list (oldest first)      farmId defaults to the player's farm
--   FOServerLog.addDailySampler(name, fn(farmId) -> entry)    the server calls fn once per in-game day per farm
--                                                             (fn must read data for THAT farm, not the player's)
-- A player may only fetch their own farm's logs (admins any farm).

FOServerLog = {}
FOServerLog.FILE = "farmOpsLogs.xml"
FOServerLog.REQUEST_INTERVAL = 15000
FOServerLog.MAX_PER_EVENT = 400
FOServerLog.MAX_BYTES_PER_EVENT = 48000   -- encoded text per event; the rest comes with the next request
FOServerLog.defs = {}
FOServerLog.samplers = {}

function FOServerLog.reset()
    FOServerLog.logs = {}          -- [name][farmId] = {entries = {...}, nextSeq = n}
    FOServerLog.requested = {}     -- [name .. "|" .. farmId] = g_time of the last request
    FOServerLog.lastDay = nil
end
FOServerLog.reset()

function FOServerLog.register(name, def)
    FOServerLog.defs[name] = def or {}
end

function FOServerLog.addDailySampler(name, fn)
    if FOServerLog.defs[name] == nil then
        FOServerLog.register(name, {})
    end
    table.insert(FOServerLog.samplers, {name = name, fn = fn})
end

local function isAuthority()
    return not FarmOps.isMultiplayer() or FarmOps.isServer()
end

local function bucket(name, farmId)
    FOServerLog.logs[name] = FOServerLog.logs[name] or {}
    local byFarm = FOServerLog.logs[name]
    if byFarm[farmId] == nil then
        byFarm[farmId] = {entries = {}, nextSeq = 1}
    end
    return byFarm[farmId]
end

local function trim(name, b)
    local max = (FOServerLog.defs[name] or {}).max or 2000
    while #b.entries > max do
        table.remove(b.entries, 1)
    end
end

function FOServerLog.append(name, farmId, entry)
    if not isAuthority() or farmId == nil or farmId <= 0 then
        return
    end
    local b = bucket(name, farmId)
    entry.seq = b.nextSeq
    b.nextSeq = b.nextSeq + 1
    if entry.day == nil then
        entry.day = FarmOps.now().monotonicDay
    end
    table.insert(b.entries, entry)
    trim(name, b)
end

-- the entries of a log for a farm (oldest first); on a client it also asks the server for newer ones
function FOServerLog.get(name, farmId)
    farmId = farmId or FarmOps.getFarmId()
    local b = bucket(name, farmId)
    if not isAuthority() then
        FOServerLog.request(name, farmId)
    end
    return b.entries
end

function FOServerLog.request(name, farmId, force)
    if isAuthority() or g_client == nil or FOLogRequestEvent == nil then
        return
    end
    local key = name .. "|" .. tostring(farmId)
    local t = g_time or 0
    local last = FOServerLog.requested[key]
    if not force and last ~= nil and t - last < FOServerLog.REQUEST_INTERVAL then
        return
    end
    FOServerLog.requested[key] = t
    local b = bucket(name, farmId)
    local lastSeq = #b.entries > 0 and b.entries[#b.entries].seq or 0
    g_client:getServerConnection():sendEvent(FOLogRequestEvent.new(name, farmId, lastSeq))
end

-- the server: entries after a sequence number (at most MAX_PER_EVENT, the next request picks up the rest)
function FOServerLog.entriesAfter(name, farmId, lastSeq)
    local b = bucket(name, farmId)
    local list = {}
    local bytes = 0
    for _, entry in ipairs(b.entries) do
        if entry.seq > lastSeq then
            if #list >= FOServerLog.MAX_PER_EVENT or bytes >= FOServerLog.MAX_BYTES_PER_EVENT then
                return list, true
            end
            table.insert(list, entry)
            bytes = bytes + #FOServerLog.encodeEntry(entry)
        end
    end
    return list, false
end

-- a client: entries from the server
function FOServerLog.receive(name, farmId, entries, more)
    local b = bucket(name, farmId)
    local lastSeq = #b.entries > 0 and b.entries[#b.entries].seq or 0
    for _, entry in ipairs(entries) do
        if entry.seq > lastSeq then
            table.insert(b.entries, entry)
            lastSeq = entry.seq
        end
    end
    trim(name, b)
    if more then
        FOServerLog.request(name, farmId, true)
    end
    if FOData ~= nil then
        FOData.invalidate()
    end
end

-- once per in-game day (server / single player): every sampler for every farm
function FOServerLog.update(dt)
    if not FarmOps.isLoaded or not isAuthority() then
        return
    end
    local day = FarmOps.now().monotonicDay
    if FOServerLog.lastDay == day then
        return
    end
    local first = FOServerLog.lastDay == nil
    FOServerLog.lastDay = day
    if first and #FOServerLog.samplers > 0 then
        -- the day the savegame was loaded counts too, but only once
        for _, sampler in ipairs(FOServerLog.samplers) do
            local b = FOServerLog.logs[sampler.name]
            local any = false
            for _, fb in pairs(b or {}) do
                if #fb.entries > 0 and fb.entries[#fb.entries].day == day then
                    any = true
                end
            end
            sampler.skipToday = any
        end
    end
    for _, sampler in ipairs(FOServerLog.samplers) do
        if not sampler.skipToday then
            for _, farm in ipairs(g_farmManager ~= nil and g_farmManager.getFarms ~= nil and g_farmManager:getFarms() or {}) do
                if farm.farmId ~= nil and farm.farmId > 0 then
                    local ok, entry = FarmOps.guard("daily " .. sampler.name, sampler.fn, farm.farmId)
                    if ok and type(entry) == "table" then
                        FOServerLog.append(sampler.name, farm.farmId, entry)
                    end
                end
            end
        end
        sampler.skipToday = false
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Encoding (one entry = one string: key=typedValue;key=typedValue, with % ; = escaped)
---------------------------------------------------------------------------------------------------------------------

local function escape(s)
    return (tostring(s):gsub("%%", "%%25"):gsub(";", "%%3B"):gsub("=", "%%3D"))
end

local function unescape(s)
    return (s:gsub("%%3D", "="):gsub("%%3B", ";"):gsub("%%25", "%%"))
end

function FOServerLog.encodeEntry(entry)
    local keys = {}
    for key, value in pairs(entry) do
        if type(value) ~= "table" and type(value) ~= "function" then
            table.insert(keys, key)
        end
    end
    table.sort(keys)
    local parts = {}
    for _, key in ipairs(keys) do
        table.insert(parts, escape(key) .. "=" .. escape(FOShared.encode(entry[key])))
    end
    return table.concat(parts, ";")
end

function FOServerLog.decodeEntry(text)
    local entry = {}
    for part in string.gmatch(text or "", "[^;]+") do
        local key, value = string.match(part, "^([^=]*)=(.*)$")
        if key ~= nil then
            entry[unescape(key)] = FOShared.decode(unescape(value))
        end
    end
    return entry
end

---------------------------------------------------------------------------------------------------------------------
-- Savegame (server / single player)
---------------------------------------------------------------------------------------------------------------------

function FOServerLog.getSavePath()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    local dir = info ~= nil and info.savegameDirectory or nil
    return dir ~= nil and (dir .. "/" .. FOServerLog.FILE) or nil
end

function FOServerLog.load()
    FOServerLog.reset()
    local path = FOServerLog.getSavePath()
    if path == nil or XMLFile == nil or fileExists == nil or not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("foLogs", path)
    if xml == nil then
        return
    end
    local i = 0
    while true do
        local base = string.format("farmOpsLogs.log(%d)", i)
        local name = xml:getString(base .. "#name")
        if name == nil then
            break
        end
        local farmId = xml:getInt(base .. "#farmId") or 0
        local b = bucket(name, farmId)
        b.nextSeq = xml:getInt(base .. "#nextSeq") or 1
        local j = 0
        while true do
            local text = xml:getString(string.format("%s.e(%d)", base, j))
            if text == nil then
                break
            end
            table.insert(b.entries, FOServerLog.decodeEntry(text))
            j = j + 1
        end
        i = i + 1
    end
    FOServerLog.lastDay = xml:getInt("farmOpsLogs#lastDay")
    xml:delete()
end

function FOServerLog.save()
    local path = FOServerLog.getSavePath()
    if path == nil or XMLFile == nil or not isAuthority() then
        return
    end
    local xml = XMLFile.create("foLogs", path, "farmOpsLogs")
    if xml == nil then
        return
    end
    xml:setString("farmOpsLogs#version", FarmOps.VERSION)
    if FOServerLog.lastDay ~= nil then
        xml:setInt("farmOpsLogs#lastDay", FOServerLog.lastDay)
    end
    local i = 0
    for name, byFarm in pairs(FOServerLog.logs) do
        for farmId, b in pairs(byFarm) do
            local base = string.format("farmOpsLogs.log(%d)", i)
            xml:setString(base .. "#name", name)
            xml:setInt(base .. "#farmId", farmId)
            xml:setInt(base .. "#nextSeq", b.nextSeq)
            for j, entry in ipairs(b.entries) do
                xml:setString(string.format("%s.e(%d)", base, j - 1), FOServerLog.encodeEntry(entry))
            end
            i = i + 1
        end
    end
    xml:save()
    xml:delete()
end

---------------------------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------------------------

FOLogRequestEvent = {}
local FOLogRequestEvent_mt = Class(FOLogRequestEvent, Event)
InitEventClass(FOLogRequestEvent, "FOLogRequestEvent")

function FOLogRequestEvent.emptyNew()
    return Event.new(FOLogRequestEvent_mt)
end

function FOLogRequestEvent.new(name, farmId, lastSeq)
    local self = FOLogRequestEvent.emptyNew()
    self.name, self.farmId, self.lastSeq = name, farmId, lastSeq
    return self
end

function FOLogRequestEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.name)
    streamWriteUInt8(streamId, self.farmId)
    streamWriteInt32(streamId, self.lastSeq)
end

function FOLogRequestEvent:readStream(streamId, connection)
    self.name = streamReadString(streamId)
    self.farmId = streamReadUInt8(streamId)
    self.lastSeq = streamReadInt32(streamId)
    self:run(connection)
end

function FOLogRequestEvent:run(connection)
    if connection:getIsServer() then
        return
    end
    -- the server: only the player's own farm, or any farm for an admin
    local mission = g_currentMission
    local userManager = mission ~= nil and mission.userManager or nil
    local userId = userManager ~= nil and userManager:getUserIdByConnection(connection) or nil
    local farm = userId ~= nil and g_farmManager ~= nil and g_farmManager:getFarmByUserId(userId) or nil
    local user = userId ~= nil and userManager:getUserByUserId(userId) or nil
    local isAdmin = user ~= nil and user.getIsMasterUser ~= nil and user:getIsMasterUser() or false
    if FOServerLog.defs[self.name] == nil or (not isAdmin and (farm == nil or farm.farmId ~= self.farmId)) then
        return
    end
    local entries, more = FOServerLog.entriesAfter(self.name, self.farmId, self.lastSeq)
    connection:sendEvent(FOLogDataEvent.new(self.name, self.farmId, entries, more))
end

FOLogDataEvent = {}
local FOLogDataEvent_mt = Class(FOLogDataEvent, Event)
InitEventClass(FOLogDataEvent, "FOLogDataEvent")

function FOLogDataEvent.emptyNew()
    return Event.new(FOLogDataEvent_mt)
end

function FOLogDataEvent.new(name, farmId, entries, more)
    local self = FOLogDataEvent.emptyNew()
    self.name, self.farmId, self.entries, self.more = name, farmId, entries, more == true
    return self
end

function FOLogDataEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.name)
    streamWriteUInt8(streamId, self.farmId)
    streamWriteBool(streamId, self.more == true)
    streamWriteInt32(streamId, #self.entries)
    for _, entry in ipairs(self.entries) do
        streamWriteString(streamId, FOServerLog.encodeEntry(entry))
    end
end

function FOLogDataEvent:readStream(streamId, connection)
    self.name = streamReadString(streamId)
    self.farmId = streamReadUInt8(streamId)
    self.more = streamReadBool(streamId)
    local count = streamReadInt32(streamId)
    self.entries = {}
    for _ = 1, count do
        table.insert(self.entries, FOServerLog.decodeEntry(streamReadString(streamId)))
    end
    self:run(connection)
end

function FOLogDataEvent:run(connection)
    if connection:getIsServer() then
        FOServerLog.receive(self.name, self.farmId, self.entries, self.more)
    end
end
