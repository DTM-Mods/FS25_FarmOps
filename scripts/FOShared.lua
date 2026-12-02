-- FOShared: what a farm shares between its players, saved by the server in the savegame (farmOps.xml):
--   plan  - the crop plan: plans[farmId][fieldId][year] = crop name
--   task  - the task board: tasks[farmId] = {{id, text, fieldId, assignee, done, author, created, due}, ...}
--           (created / due are in-game day numbers: environment.currentMonotonicDay)
--   pin   - map pins: pins[farmId] = {{id, x, z, text, color}, ...}
-- Generic kinds (any module can add its own, see FOShared.registerKind): store[kind][farmId][gid] = data table.
--   FOShared.put(kind, gid, data) / FOShared.remove(kind, gid) / FOShared.get(kind, gid) / FOShared.list(kind)
--   data = flat table of strings, numbers, booleans; on the wire and in the file every value is typed ("n:12", "b:true",
--   "s:text") so it comes back with its type.
-- Every change is a record {kind, op, farmId, ...}. FOShared.request(record) changes it: directly in single player
-- (and on the server), otherwise it goes to the server (FOSharedEvent), which checks the player may change that farm
-- (and, for the plan, that the farm owns the field), applies it and sends it to everybody. A player who joins gets
-- everything (FOSyncEvent, from FSBaseMission.onConnectionFinishedLoading).

FOShared = {}
FOShared.FILE = "farmOps.xml"
FOShared.PLAN_YEARS = 5
FOShared.MAX_TASKS = 60
FOShared.MAX_PINS = 40
FOShared.MAX_TEXT = 120

FOShared.kinds = FOShared.kinds or {}

function FOShared.reset()
    FOShared.plans = {}
    FOShared.tasks = {}
    FOShared.pins = {}
    FOShared.store = {}
    FOShared.nextId = 1
    FOShared.version = (FOShared.version or 0) + 1
end
FOShared.reset()

---------------------------------------------------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------------------------------------------------

function FOShared.getPlannedCrop(fieldId, year, farmId)
    farmId = farmId or FarmOps.getFarmId()
    local farm = FOShared.plans[farmId]
    local field = farm ~= nil and farm[fieldId] or nil
    return field ~= nil and field[year] or nil
end

function FOShared.getPlan(farmId)
    farmId = farmId or FarmOps.getFarmId()
    return FOShared.plans[farmId] or {}
end

function FOShared.getTasks(farmId)
    farmId = farmId or FarmOps.getFarmId()
    return FOShared.tasks[farmId] or {}
end

function FOShared.getPins(farmId)
    farmId = farmId or FarmOps.getFarmId()
    return FOShared.pins[farmId] or {}
end

---------------------------------------------------------------------------------------------------------------------
-- Generic kinds
---------------------------------------------------------------------------------------------------------------------

-- def = {max = entries per farm (default 200), validate = function(record, data, senderFarmId, isAdmin) -> bool,
--        validateDelete = function(record, existingData, senderFarmId, isAdmin) -> bool (optional; default: allowed)}
-- validate runs on the server (and in single player) before a put is applied; data is the decoded table
function FOShared.registerKind(kind, def)
    FOShared.kinds[kind] = def or {}
end

function FOShared.encode(value)
    local t = type(value)
    if t == "number" then
        return "n:" .. tostring(value)
    elseif t == "boolean" then
        return value and "b:true" or "b:false"
    end
    return "s:" .. tostring(value)
end

function FOShared.decode(value)
    if type(value) ~= "string" then
        return value
    end
    local tag, rest = string.sub(value, 1, 2), string.sub(value, 3)
    if tag == "n:" then
        return tonumber(rest)
    elseif tag == "b:" then
        return rest == "true"
    elseif tag == "s:" then
        return rest
    end
    return value
end

local function dataOf(record)
    local data = {}
    for key, value in pairs(record) do
        if type(key) == "string" and string.sub(key, 1, 2) == "d_" then
            data[string.sub(key, 3)] = FOShared.decode(value)
        end
    end
    return data
end

-- adds or replaces an entry; gid nil = a new entry (the server picks the id). Returns false when refused locally.
function FOShared.put(kind, gid, data, farmId)
    local record = {kind = kind, op = "put", gid = gid ~= nil and tostring(gid) or nil, farmId = farmId}
    for key, value in pairs(data or {}) do
        if type(value) ~= "table" and type(value) ~= "function" then
            local text = FOShared.encode(value)
            if type(value) == "string" then
                text = FarmOps.cutText(text, nil, 2 + FOShared.MAX_TEXT * 4)
            end
            record["d_" .. key] = text
        end
    end
    return FOShared.request(record)
end

function FOShared.remove(kind, gid, farmId)
    return FOShared.request({kind = kind, op = "delete", gid = tostring(gid), farmId = farmId})
end

function FOShared.get(kind, gid, farmId)
    farmId = farmId or FarmOps.getFarmId()
    local byFarm = FOShared.store[kind]
    local entries = byFarm ~= nil and byFarm[farmId] or nil
    return entries ~= nil and entries[tostring(gid)] or nil
end

-- every entry of a kind for a farm, as a list of copies with .gid, sorted by gid (numbers first, in order)
function FOShared.list(kind, farmId)
    farmId = farmId or FarmOps.getFarmId()
    local byFarm = FOShared.store[kind]
    local entries = byFarm ~= nil and byFarm[farmId] or {}
    local list = {}
    for gid, data in pairs(entries) do
        local copy = {gid = gid}
        for k, v in pairs(data) do
            copy[k] = v
        end
        table.insert(list, copy)
    end
    FarmOps.sortBy(list, function(e) return tonumber(e.gid) or e.gid end)
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- Changing
---------------------------------------------------------------------------------------------------------------------

local NUMBERS = {farmId = true, fieldId = true, year = true, id = true, x = true, z = true, created = true, due = true}

-- strings from the network back to numbers / booleans
function FOShared.normalize(record)
    for key, value in pairs(record) do
        if key == "fieldId" then
            -- game fields have numbers, fields drawn in FarmOps have ids like "c4"
            record[key] = tonumber(value) or value
        elseif NUMBERS[key] then
            record[key] = tonumber(value)
        elseif key == "done" then
            record[key] = value == true or value == "true"
        end
    end
    if record.text ~= nil then
        record.text = FarmOps.cutText(record.text, FOShared.MAX_TEXT)
    end
    return record
end

-- the player's own name (for tasks)
function FOShared.getOwnName()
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
    return FarmOps.text("ui_player")
end

-- asks for a change; returns false when it was refused locally
function FOShared.request(record)
    record.farmId = record.farmId or FarmOps.getFarmId()
    FOShared.normalize(record)
    if not FarmOps.isMultiplayer() or FarmOps.isServer() then
        if not FOShared.isAllowed(record, record.farmId, FarmOps.isMasterUser()) then
            return false
        end
        FOShared.applyAndSend(record)
        return true
    end
    if g_client ~= nil and FOSharedEvent ~= nil then
        g_client:getServerConnection():sendEvent(FOSharedEvent.new(record))
        return true
    end
    return false
end

-- server side check: the sender's farm must be the record's farm (or the sender is an admin)
-- a client: the server refused one of our changes (CORE-192); nothing changes here, the player is told
function FOShared.onRefused(record)
    FarmOps.log("the server refused a change: %s %s", tostring(record.kind), tostring(record.op))
    local screen = FOScreen ~= nil and FOScreen.instance or nil
    if screen ~= nil and screen.foIsOpen and screen.toast ~= nil then
        screen:toast(FarmOps.text("ui_notAllowed"), "bad")
    end
end

function FOShared.isAllowed(record, senderFarmId, isAdmin)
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
        -- CORE-193: a field the server knows and the farm owns (admins may plan for any farm, still only that farm's
        -- fields), a year the plan can hold, a crop the game knows ("" clears)
        if FOFields ~= nil then
            local info = FOFields.byId(record.fieldId)
            if info == nil or info.ownerFarmId ~= record.farmId then
                return false
            end
        end
        local year = tonumber(record.year)
        local now = FarmOps.now()
        if year == nil or year < now.year - 1 or year > now.year + FOShared.PLAN_YEARS then
            return false
        end
        local crop = record.crop
        if crop ~= nil and crop ~= "" and FOCrops ~= nil and FOCrops.byName(crop) == nil then
            return false
        end
        return true
    elseif record.kind == "task" or record.kind == "pin" then
        return record.op == "add" or record.op == "update" or record.op == "delete"
    end
    local def = FOShared.kinds[record.kind]
    if def ~= nil then
        if record.op == "delete" then
            if record.gid == nil then
                return false
            end
            -- a kind may protect its entries from being deleted (validateDelete gets the entry being removed)
            if def.validateDelete ~= nil then
                local byFarm = FOShared.store[record.kind]
                local entries = byFarm ~= nil and byFarm[record.farmId] or nil
                local existing = entries ~= nil and entries[record.gid] or nil
                return def.validateDelete(record, existing, senderFarmId, isAdmin) == true
            end
            return true
        elseif record.op ~= "put" then
            return false
        end
        local existing = FOShared.store[record.kind] ~= nil and FOShared.store[record.kind][record.farmId] or {}
        if record.gid == nil or existing[record.gid] == nil then
            if FarmOps.count(existing) >= (def.max or 200) then
                return false
            end
        end
        if def.validate ~= nil then
            return def.validate(record, dataOf(record), senderFarmId, isAdmin) == true
        end
        return true
    end
    return false
end

-- the server (or single player) applies a change and tells every client
function FOShared.applyAndSend(record)
    if record.kind ~= "plan" and record.op == "add" and (record.id == nil or record.id == 0) then
        record.id = FOShared.nextId
        FOShared.nextId = FOShared.nextId + 1
    end
    if record.op == "put" and (record.gid == nil or record.gid == "") then
        record.gid = tostring(FOShared.nextId)
        FOShared.nextId = FOShared.nextId + 1
    end
    FOShared.apply(record)
    if FarmOps.isMultiplayer() and g_server ~= nil and FOSharedEvent ~= nil then
        g_server:broadcastEvent(FOSharedEvent.new(record), false)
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

function FOShared.apply(record)
    local farmId = record.farmId
    if farmId == nil then
        return
    end
    if record.kind == "plan" then
        FOShared.plans[farmId] = FOShared.plans[farmId] or {}
        local farm = FOShared.plans[farmId]
        farm[record.fieldId] = farm[record.fieldId] or {}
        local crop = record.crop
        if crop == "" then
            crop = nil
        end
        farm[record.fieldId][record.year] = crop
    elseif record.kind == "task" then
        FOShared.tasks[farmId] = FOShared.tasks[farmId] or {}
        local list = FOShared.tasks[farmId]
        local index, task = findById(list, record.id)
        if record.op == "delete" then
            if index ~= nil then
                table.remove(list, index)
            end
        elseif record.op == "add" and index == nil then
            if #list < FOShared.MAX_TASKS then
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
        FOShared.pins[farmId] = FOShared.pins[farmId] or {}
        local list = FOShared.pins[farmId]
        local index, pin = findById(list, record.id)
        if record.op == "delete" then
            if index ~= nil then
                table.remove(list, index)
            end
        elseif record.op == "add" and index == nil then
            if #list < FOShared.MAX_PINS then
                table.insert(list, {id = record.id, x = record.x, z = record.z, text = record.text or "",
                    color = record.color or "info"})
            end
        elseif pin ~= nil then
            pin.text = record.text or pin.text
            pin.color = record.color or pin.color
        end
    end
    if FOShared.kinds[record.kind] ~= nil and record.gid ~= nil then
        FOShared.store[record.kind] = FOShared.store[record.kind] or {}
        local byFarm = FOShared.store[record.kind]
        byFarm[farmId] = byFarm[farmId] or {}
        if record.op == "delete" then
            byFarm[farmId][record.gid] = nil
        elseif record.op == "put" then
            byFarm[farmId][record.gid] = dataOf(record)
        end
        local n = tonumber(record.gid)
        if n ~= nil and n >= FOShared.nextId then
            FOShared.nextId = n + 1
        end
    end
    if record.id ~= nil and record.id >= FOShared.nextId then
        FOShared.nextId = record.id + 1
    end
    FOShared.version = FOShared.version + 1
    if FOData ~= nil then
        FOData.invalidate()
    end
end

-- every record of the shared state (for saving and for a joining player)
function FOShared.allRecords()
    local records = {}
    for farmId, fields in pairs(FOShared.plans) do
        for fieldId, years in pairs(fields) do
            for year, crop in pairs(years) do
                table.insert(records, {kind = "plan", op = "set", farmId = farmId, fieldId = fieldId, year = year, crop = crop})
            end
        end
    end
    for farmId, list in pairs(FOShared.tasks) do
        for _, task in ipairs(list) do
            table.insert(records, {kind = "task", op = "add", farmId = farmId, id = task.id, text = task.text,
                fieldId = task.fieldId, assignee = task.assignee, done = task.done, author = task.author,
                created = task.created, due = task.due})
        end
    end
    for farmId, list in pairs(FOShared.pins) do
        for _, pin in ipairs(list) do
            table.insert(records, {kind = "pin", op = "add", farmId = farmId, id = pin.id, x = pin.x, z = pin.z,
                text = pin.text, color = pin.color})
        end
    end
    for kind, byFarm in pairs(FOShared.store) do
        for farmId, entries in pairs(byFarm) do
            for gid, data in pairs(entries) do
                local record = {kind = kind, op = "put", farmId = farmId, gid = gid}
                for key, value in pairs(data) do
                    record["d_" .. key] = FOShared.encode(value)
                end
                table.insert(records, record)
            end
        end
    end
    return records
end

-- a client gets the full state from the server
function FOShared.replaceAll(records)
    FOShared.reset()
    for _, record in ipairs(records) do
        FOShared.apply(FOShared.normalize(record))
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Savegame (server / single player)
---------------------------------------------------------------------------------------------------------------------

local RECORD_KEYS = {"kind", "op", "farmId", "fieldId", "year", "crop", "id", "text", "assignee", "done", "author",
                     "created", "due", "x", "z", "color"}

function FOShared.getSavePath()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    local dir = info ~= nil and info.savegameDirectory or nil
    if dir == nil then
        return nil
    end
    return dir .. "/" .. FOShared.FILE
end

function FOShared.load()
    FOShared.reset()
    local path = FOShared.getSavePath()
    if path == nil or XMLFile == nil or fileExists == nil or not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("foShared", path)
    if xml == nil then
        return
    end
    local i = 0
    while true do
        local base = string.format("farmOps.records.record(%d)", i)
        local record = {}
        local j = 0
        while true do
            local key = xml:getString(string.format("%s.f(%d)#k", base, j))
            if key == nil then
                break
            end
            record[key] = xml:getString(string.format("%s.f(%d)#v", base, j)) or ""
            j = j + 1
        end
        if j == 0 then
            -- the first format (1.0.0.0): fixed attributes
            for _, key in ipairs(RECORD_KEYS) do
                local value = xml:getString(base .. "#" .. key)
                if value ~= nil then
                    record[key] = value
                end
            end
        end
        if record.kind == nil then
            break
        end
        FOShared.apply(FOShared.normalize(record))
        i = i + 1
    end
    FOShared.nextId = math.max(FOShared.nextId, xml:getInt("farmOps#nextId") or 1)
    xml:delete()
    FarmOps.log("shared farm data loaded: %d records", i)
end

function FOShared.save()
    local path = FOShared.getSavePath()
    if path == nil or XMLFile == nil then
        return
    end
    local xml = XMLFile.create("foShared", path, "farmOps")
    if xml == nil then
        return
    end
    xml:setString("farmOps#version", FarmOps.VERSION)
    xml:setInt("farmOps#nextId", FOShared.nextId)
    for i, record in ipairs(FOShared.allRecords()) do
        local base = string.format("farmOps.records.record(%d)", i - 1)
        local keys = {}
        for key, value in pairs(record) do
            if value ~= nil and type(value) ~= "table" then
                table.insert(keys, key)
            end
        end
        table.sort(keys)
        for j, key in ipairs(keys) do
            xml:setString(string.format("%s.f(%d)#k", base, j - 1), key)
            xml:setString(string.format("%s.f(%d)#v", base, j - 1), tostring(record[key]))
        end
    end
    xml:save()
    xml:delete()
end
