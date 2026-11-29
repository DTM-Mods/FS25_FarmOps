-- FASShared: what a farm shares between its players, saved by the server in the savegame (farmAssist.xml):
--   plan  - the crop plan: plans[farmId][fieldId][year] = crop name
--   task  - the task board: tasks[farmId] = {{id, text, fieldId, assignee, done, author, created, due}, ...}
--           (created / due are in-game day numbers: environment.currentMonotonicDay)
--   pin   - map pins: pins[farmId] = {{id, x, z, text, color}, ...}
-- Every change is a record {kind, op, farmId, ...}. FASShared.request(record) changes it: directly in single player
-- (and on the server), otherwise it goes to the server (FASSharedEvent), which checks the player may change that farm
-- (and, for the plan, that the farm owns the field), applies it and sends it to everybody. A player who joins gets
-- everything (FASSyncEvent, from FSBaseMission.onConnectionFinishedLoading).

FASShared = {}
FASShared.FILE = "farmAssist.xml"
FASShared.PLAN_YEARS = 5
FASShared.MAX_TASKS = 60
FASShared.MAX_PINS = 40
FASShared.MAX_TEXT = 120

function FASShared.reset()
    FASShared.plans = {}
    FASShared.tasks = {}
    FASShared.pins = {}
    FASShared.nextId = 1
    FASShared.version = (FASShared.version or 0) + 1
end
FASShared.reset()

---------------------------------------------------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------------------------------------------------

function FASShared.getPlannedCrop(fieldId, year, farmId)
    farmId = farmId or FarmAssist.getFarmId()
    local farm = FASShared.plans[farmId]
    local field = farm ~= nil and farm[fieldId] or nil
    return field ~= nil and field[year] or nil
end

function FASShared.getPlan(farmId)
    farmId = farmId or FarmAssist.getFarmId()
    return FASShared.plans[farmId] or {}
end

function FASShared.getTasks(farmId)
    farmId = farmId or FarmAssist.getFarmId()
    return FASShared.tasks[farmId] or {}
end

function FASShared.getPins(farmId)
    farmId = farmId or FarmAssist.getFarmId()
    return FASShared.pins[farmId] or {}
end

---------------------------------------------------------------------------------------------------------------------
-- Changing
---------------------------------------------------------------------------------------------------------------------

local NUMBERS = {farmId = true, fieldId = true, year = true, id = true, x = true, z = true, created = true, due = true}

-- strings from the network back to numbers / booleans
function FASShared.normalize(record)
    for key, value in pairs(record) do
        if NUMBERS[key] then
            record[key] = tonumber(value)
        elseif key == "done" then
            record[key] = value == true or value == "true"
        end
    end
    if record.text ~= nil then
        record.text = string.sub(tostring(record.text), 1, FASShared.MAX_TEXT)
    end
    return record
end

-- the player's own name (for tasks)
function FASShared.getOwnName()
    local mission = g_currentMission
    if mission ~= nil and mission.userManager ~= nil and mission.playerUserId ~= nil then
        local user = mission.userManager:getUserByUserId(mission.playerUserId)
        if user ~= nil and user.getNickname ~= nil then
            return user:getNickname()
        end
    end
    if g_localPlayer ~= nil and g_localPlayer.getName ~= nil then
        local name = g_localPlayer:getName()
        if name ~= nil then
            return name
        end
    end
    return FarmAssist.text("ui_player")
end

-- asks for a change; returns false when it was refused locally
function FASShared.request(record)
    record.farmId = record.farmId or FarmAssist.getFarmId()
    FASShared.normalize(record)
    if not FarmAssist.isMultiplayer() or FarmAssist.isServer() then
        if not FASShared.isAllowed(record, record.farmId, FarmAssist.isMasterUser()) then
            return false
        end
        FASShared.applyAndSend(record)
        return true
    end
    if g_client ~= nil and FASSharedEvent ~= nil then
        g_client:getServerConnection():sendEvent(FASSharedEvent.new(record))
        return true
    end
    return false
end

-- server side check: the sender's farm must be the record's farm (or the sender is an admin)
function FASShared.isAllowed(record, senderFarmId, isAdmin)
    if record.farmId == nil or record.farmId <= 0 then
        return false
    end
    if record.farmId ~= senderFarmId and not isAdmin then
        return false
    end
    if record.kind == "plan" then
        if record.fieldId == nil or record.year == nil then
            return false
        end
        -- only fields the farm owns (admins may plan for any farm, still only that farm's fields)
        local info = FASFields ~= nil and FASFields.byId(record.fieldId) or nil
        if info ~= nil and info.ownerFarmId ~= record.farmId then
            return false
        end
        return true
    elseif record.kind == "task" or record.kind == "pin" then
        return record.op == "add" or record.op == "update" or record.op == "delete"
    end
    return false
end

-- the server (or single player) applies a change and tells every client
function FASShared.applyAndSend(record)
    if record.kind ~= "plan" and record.op == "add" and (record.id == nil or record.id == 0) then
        record.id = FASShared.nextId
        FASShared.nextId = FASShared.nextId + 1
    end
    FASShared.apply(record)
    if FarmAssist.isMultiplayer() and g_server ~= nil and FASSharedEvent ~= nil then
        g_server:broadcastEvent(FASSharedEvent.new(record), false)
    end
end

local function findById(list, id)
    for i, item in ipairs(list) do
        if item.id == id then
            return i, item
        end
    end
    return nil
end

function FASShared.apply(record)
    local farmId = record.farmId
    if farmId == nil then
        return
    end
    if record.kind == "plan" then
        FASShared.plans[farmId] = FASShared.plans[farmId] or {}
        local farm = FASShared.plans[farmId]
        farm[record.fieldId] = farm[record.fieldId] or {}
        local crop = record.crop
        if crop == "" then
            crop = nil
        end
        farm[record.fieldId][record.year] = crop
    elseif record.kind == "task" then
        FASShared.tasks[farmId] = FASShared.tasks[farmId] or {}
        local list = FASShared.tasks[farmId]
        local index, task = findById(list, record.id)
        if record.op == "delete" then
            if index ~= nil then
                table.remove(list, index)
            end
        elseif record.op == "add" and index == nil then
            if #list < FASShared.MAX_TASKS then
                table.insert(list, {id = record.id, text = record.text or "", fieldId = record.fieldId,
                    assignee = record.assignee, done = record.done == true, author = record.author,
                    created = record.created, due = record.due})
            end
        elseif task ~= nil then
            for _, key in ipairs({"text", "fieldId", "assignee", "done", "due"}) do
                if record[key] ~= nil then
                    task[key] = record[key]
                end
            end
            if record.assignee == "" then
                task.assignee = nil
            end
        end
    elseif record.kind == "pin" then
        FASShared.pins[farmId] = FASShared.pins[farmId] or {}
        local list = FASShared.pins[farmId]
        local index, pin = findById(list, record.id)
        if record.op == "delete" then
            if index ~= nil then
                table.remove(list, index)
            end
        elseif record.op == "add" and index == nil then
            if #list < FASShared.MAX_PINS then
                table.insert(list, {id = record.id, x = record.x, z = record.z, text = record.text or "",
                    color = record.color or "info"})
            end
        elseif pin ~= nil then
            pin.text = record.text or pin.text
            pin.color = record.color or pin.color
        end
    end
    if record.id ~= nil and record.id >= FASShared.nextId then
        FASShared.nextId = record.id + 1
    end
    FASShared.version = FASShared.version + 1
    if FASData ~= nil then
        FASData.invalidate()
    end
end

-- every record of the shared state (for saving and for a joining player)
function FASShared.allRecords()
    local records = {}
    for farmId, fields in pairs(FASShared.plans) do
        for fieldId, years in pairs(fields) do
            for year, crop in pairs(years) do
                table.insert(records, {kind = "plan", op = "set", farmId = farmId, fieldId = fieldId, year = year, crop = crop})
            end
        end
    end
    for farmId, list in pairs(FASShared.tasks) do
        for _, task in ipairs(list) do
            table.insert(records, {kind = "task", op = "add", farmId = farmId, id = task.id, text = task.text,
                fieldId = task.fieldId, assignee = task.assignee, done = task.done, author = task.author,
                created = task.created, due = task.due})
        end
    end
    for farmId, list in pairs(FASShared.pins) do
        for _, pin in ipairs(list) do
            table.insert(records, {kind = "pin", op = "add", farmId = farmId, id = pin.id, x = pin.x, z = pin.z,
                text = pin.text, color = pin.color})
        end
    end
    return records
end

-- a client gets the full state from the server
function FASShared.replaceAll(records)
    FASShared.reset()
    for _, record in ipairs(records) do
        FASShared.apply(FASShared.normalize(record))
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Savegame (server / single player)
---------------------------------------------------------------------------------------------------------------------

local RECORD_KEYS = {"kind", "op", "farmId", "fieldId", "year", "crop", "id", "text", "assignee", "done", "author",
                     "created", "due", "x", "z", "color"}

function FASShared.getSavePath()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    local dir = info ~= nil and info.savegameDirectory or nil
    if dir == nil then
        return nil
    end
    return dir .. "/" .. FASShared.FILE
end

function FASShared.load()
    FASShared.reset()
    local path = FASShared.getSavePath()
    if path == nil or XMLFile == nil or fileExists == nil or not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("fasShared", path)
    if xml == nil then
        return
    end
    local i = 0
    while true do
        local base = string.format("farmAssist.records.record(%d)", i)
        local kind = xml:getString(base .. "#kind")
        if kind == nil then
            break
        end
        local record = {}
        for _, key in ipairs(RECORD_KEYS) do
            local value = xml:getString(base .. "#" .. key)
            if value ~= nil then
                record[key] = value
            end
        end
        FASShared.apply(FASShared.normalize(record))
        i = i + 1
    end
    FASShared.nextId = math.max(FASShared.nextId, xml:getInt("farmAssist#nextId") or 1)
    xml:delete()
    FarmAssist.log("shared farm data loaded: %d records", i)
end

function FASShared.save()
    local path = FASShared.getSavePath()
    if path == nil or XMLFile == nil then
        return
    end
    local xml = XMLFile.create("fasShared", path, "farmAssist")
    if xml == nil then
        return
    end
    xml:setString("farmAssist#version", FarmAssist.VERSION)
    xml:setInt("farmAssist#nextId", FASShared.nextId)
    for i, record in ipairs(FASShared.allRecords()) do
        local base = string.format("farmAssist.records.record(%d)", i - 1)
        for _, key in ipairs(RECORD_KEYS) do
            local value = record[key]
            if value ~= nil then
                xml:setString(base .. "#" .. key, tostring(value))
            end
        end
    end
    xml:save()
    xml:delete()
end
