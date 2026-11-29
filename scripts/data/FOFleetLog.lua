-- FOFleetLog: the history of every farm's machines, kept by the SERVER (FOServerLog), so it is complete even while no
-- player of the farm was online. Two logs and one shared table:
--   "fleetDaily"  once per in-game day per machine (only when something changed, else once a month): k = "d",
--                 u (the game's unique id), y / p (year / period of the work day), h (operating hours, total),
--                 dm (damage 0..1), v (value: what the dealer pays), fu (fuel taken from the tank since the last
--                 entry, litres), ls (leased)
--   "fleetEvents" k = "buy" | "lease" | "sell" | "return" (bought / leased / left the farm: found by comparing the
--                 machines every SCAN_INTERVAL), "repair" / "repaint" (pr = price, dm = damage before), "jobStart" /
--                 "jobEnd" (a helper: hp = helper, fd / fid = field, ds = job, j = job id, min = game minutes,
--                 wh = operating hours of the job); every event has u and nm (the machine's name then)
--   FOShared kind "fleetIds"  gid = unique id, n = network object id: a multiplayer client gets no unique ids
--                 (Vehicle:writeStream 1702 sends none), so the server tells which of this session's network ids is
--                 which machine (FOFleetLog.uidOf)
-- Readers (anywhere; a client shows what it has fetched so far):
--   FOFleetLog.getHistory(farmId)  {[uid] = {points, months = {[y * 100 + p] = {hours, fuel, used, value}}, hours,
--                                  fuel, fuelHours, usedDays, firstDay, lastDay, repairs, repairCost, repaints,
--                                  repaintCost, jobs, jobHours, jobMinutes, bought, sold, name, firstValue, lastValue}}
--   FOFleetLog.machine(e)          the history of one fleet entry (or nil)
--   FOFleetLog.farmMonths(farmId, n)  the last n months: {{y, p, key, hours, helperHours, fuel, value}, ...}
--   FOFleetLog.fuelPerHour(e)      measured litres per operating hour (nil while there is too little data)
--   FOFleetLog.getEvents(farmId) / FOFleetLog.getDaily(farmId)
-- Fuel is measured as the drop of the tank between two looks (every SCAN_INTERVAL): refuelling is not counted, and a
-- helper that buys its own fuel (game setting) takes nothing from the tank, so that work shows no fuel. Fuel counted
-- since the last daily entry is lost when the server stops before the next one.
--
-- Game functions and fields used (stripped FS25 game source, gs/dataS/scripts/...):
--   AISystem:startJobInternal(job, farmId) / stopJobInternal(job, aiMessage) (server and clients)  ai/AISystem.lua:561, 583
--   job.vehicleParameter:getVehicle(), job.jobId, job:getHelperName(), job:getDescription()  AIJob.lua:327-337   verified
--   WearableRepairEvent:run / WearableRepaintEvent:run (the server repairs and books the price; the game's workshop
--     screen sends the same event)                                     events/WearableRepairEvent.lua:61-72     verified
--   vehicle:getRepairPrice() / getRepaintPrice() before the repair       Wearable.lua:449, 464                    verified
--   NetworkUtil.getObjectId(vehicle) (the same id on server and clients) AIParameterVehicle.lua:70, PlaceableHusbandry.lua:304
--                                                                        (used to send objects)                  inferred
--   g_farmManager:getFarms(), farm.farmId                                FOServerLog (lead)                       verified
--   addModEventListener({loadMap, update, deleteMap, draw})              (every mod uses it)                      verified

FOFleetLog = {}
FOFleetLog.DAILY = "fleetDaily"
FOFleetLog.EVENTS = "fleetEvents"
FOFleetLog.IDS = "fleetIds"
FOFleetLog.SCAN_INTERVAL = 5000       -- ms between two looks at every farm's machines (server)
FOFleetLog.STARTUP_GRACE = 60000      -- ms after loading in which new machines are the savegame's, not bought ones
FOFleetLog.MIN_FUEL_HOURS = 2         -- hours with measured fuel before l/h counts as measured
FOFleetLog.USED_HOURS = 0.02          -- a day with more operating hours than this counts as used

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

FOServerLog.register(FOFleetLog.DAILY, {max = 8000})
FOServerLog.register(FOFleetLog.EVENTS, {max = 2000})

function FOFleetLog.reset()
    FOFleetLog.fuelUsed = {}      -- uid -> litres taken from the tank since the last daily entry (server)
    FOFleetLog.lastFuel = {}      -- uid -> tank level at the last look
    FOFleetLog.known = nil        -- uid -> {farmId, name, value, leased, config, hours} of the last look
    FOFleetLog.lastEntry = {}     -- farmId -> uid -> last daily entry (server)
    FOFleetLog.jobs = {}          -- job -> start of a helper job (server)
    FOFleetLog.timer = 0
    FOFleetLog.elapsed = 0
    FOFleetLog.idMap = nil
    FOFleetLog.idMapVersion = nil
end
FOFleetLog.reset()

local function isAuthority()
    return not F.isMultiplayer() or F.isServer()
end

local function round(v, decimals)
    return F.round(tonumber(v) or 0, decimals or 0)
end

local function monoMinutes()
    local now = F.now()
    return (now.monotonicDay or 0) * 1440 + (now.hour or 0) * 60 + (now.minute or 0)
end

-- year and period of the day that just ended (the daily sample runs when a new day starts)
local function workDayStamp()
    local now = F.now()
    local y, p = now.year or 1, now.period or 1
    if (now.day or 1) <= 1 then
        p = p - 1
        if p < 1 then
            p = 12
            y = y - 1
        end
    end
    return y, p
end
FOFleetLog.workDayStamp = workDayStamp

local function vehicleUid(vehicle)
    return vehicle ~= nil and vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
end

local function networkId(vehicle)
    if vehicle == nil or NetworkUtil == nil or NetworkUtil.getObjectId == nil then
        return nil
    end
    return NetworkUtil.getObjectId(vehicle)
end

local function event(farmId, entry)
    if farmId ~= nil and farmId > 0 then
        FOServerLog.append(FOFleetLog.EVENTS, farmId, entry)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Unique ids on clients: the server shares which network id is which machine
---------------------------------------------------------------------------------------------------------------------

FOShared.registerKind(FOFleetLog.IDS, {max = 600, validate = function(record, data)
    -- only the server writes these (its own scan sets the flag while it writes)
    return FOFleetLog.writingIds == true and type(data.n) == "number"
end, validateDelete = function()
    return FOFleetLog.writingIds == true
end})

local function putId(uid, farmId, nid)
    FOFleetLog.writingIds = true
    FOShared.put(FOFleetLog.IDS, uid, {n = nid}, farmId)
    FOFleetLog.writingIds = false
end

local function removeId(uid, farmId)
    FOFleetLog.writingIds = true
    FOShared.remove(FOFleetLog.IDS, uid, farmId)
    FOFleetLog.writingIds = false
end

-- the server's unique id of a fleet entry (on a client through the shared id table)
function FOFleetLog.uidOf(e)
    if e == nil then
        return nil
    end
    if isAuthority() then
        return e.uid
    end
    local farmId = e.farmId or F.getFarmId()
    if FOFleetLog.idMap == nil or FOFleetLog.idMapVersion ~= FOShared.version then
        FOFleetLog.idMap = {}
        FOFleetLog.idMapVersion = FOShared.version
    end
    local map = FOFleetLog.idMap[farmId]
    if map == nil then
        map = {}
        for _, rec in ipairs(FOShared.list(FOFleetLog.IDS, farmId)) do
            if rec.n ~= nil then
                map[rec.n] = rec.gid
            end
        end
        FOFleetLog.idMap[farmId] = map
    end
    local nid = networkId(e.vehicle)
    return nid ~= nil and map[nid] or nil
end

---------------------------------------------------------------------------------------------------------------------
-- The server's look at every farm's machines: fuel taken from the tank, machines that came or left
---------------------------------------------------------------------------------------------------------------------

local function knownInLog(farmId, uid)
    local last = FOFleetLog.lastEntries(farmId)
    return last[uid] ~= nil
end

function FOFleetLog.scan()
    if not isAuthority() or FOData == nil or FOFleet == nil then
        return
    end
    local seen = {}
    local shareIds = F.isMultiplayer() and NetworkUtil ~= nil and NetworkUtil.getObjectId ~= nil
    for _, vehicle in ipairs(FOData.getVehicles()) do
        local farmId = vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() or 0
        local uid = vehicleUid(vehicle)
        if uid ~= nil and farmId ~= nil and farmId > 0 and FOFleet.isOwnMachine(vehicle, farmId) then
            local _, level, capacity = FOFleet.readFuel(vehicle)
            if level ~= nil then
                local before = FOFleetLog.lastFuel[uid]
                if before ~= nil and level < before and before - level < (capacity or 0) * 0.5 then
                    FOFleetLog.fuelUsed[uid] = (FOFleetLog.fuelUsed[uid] or 0) + (before - level)
                end
                FOFleetLog.lastFuel[uid] = level
            end
            local info = FOFleetLog.known ~= nil and FOFleetLog.known[uid] or nil
            if info == nil or info.farmId ~= farmId then
                info = {farmId = farmId, name = FOFleet.fullName(vehicle), config = vehicle.configFileName,
                        leased = VehiclePropertyState ~= nil and vehicle.getPropertyState ~= nil
                            and vehicle:getPropertyState() == VehiclePropertyState.LEASED,
                        price = vehicle.getPrice ~= nil and (vehicle:getPrice() or 0) or 0}
            end
            info.value = (not info.leased and vehicle.getSellPrice ~= nil) and (vehicle:getSellPrice() or 0) or 0
            local ms = vehicle.getOperatingTime ~= nil and vehicle:getOperatingTime() or vehicle.operatingTime
            info.hours = (ms or 0) / 3600000
            seen[uid] = info
            if shareIds then
                local nid = networkId(vehicle)
                local rec = FOShared.get(FOFleetLog.IDS, uid, farmId)
                if nid ~= nil and (rec == nil or rec.n ~= nid) then
                    putId(uid, farmId, nid)
                end
            end
        end
    end
    local first = FOFleetLog.known == nil
    if first and shareIds and g_farmManager ~= nil and g_farmManager.getFarms ~= nil then
        -- ids of an earlier session that belong to no machine now
        for _, farm in ipairs(g_farmManager:getFarms() or {}) do
            if farm.farmId ~= nil and farm.farmId > 0 then
                for _, rec in ipairs(FOShared.list(FOFleetLog.IDS, farm.farmId)) do
                    if seen[rec.gid] == nil then
                        removeId(rec.gid, farm.farmId)
                    end
                end
            end
        end
    end
    if not first and FOFleetLog.elapsed >= FOFleetLog.STARTUP_GRACE then
        FOFleetLog.compare(FOFleetLog.known, seen, shareIds)
    end
    FOFleetLog.known = seen
end

-- machines that came or left between two looks (a vehicle reset comes back with the same config and hours: skipped)
function FOFleetLog.compare(before, now, shareIds)
    local arrived, left = {}, {}
    for uid, info in pairs(now) do
        if before[uid] == nil and not knownInLog(info.farmId, uid) then
            table.insert(arrived, {uid = uid, info = info})
        end
    end
    for uid, info in pairs(before) do
        if now[uid] == nil then
            table.insert(left, {uid = uid, info = info})
        end
    end
    for _, l in ipairs(left) do
        for _, a in ipairs(arrived) do
            if not a.reset and a.info.config == l.info.config and math.abs((a.info.hours or 0) - (l.info.hours or 0)) < 0.05 then
                a.reset, l.reset = true, true
            end
        end
    end
    for _, a in ipairs(arrived) do
        if not a.reset then
            event(a.info.farmId, {k = a.info.leased and "lease" or "buy", u = a.uid, nm = a.info.name, pr = round(a.info.price)})
        end
    end
    for _, l in ipairs(left) do
        if not l.reset then
            event(l.info.farmId, {k = l.info.leased and "return" or "sell", u = l.uid, nm = l.info.name, v = round(l.info.value)})
        end
        FOFleetLog.fuelUsed[l.uid] = nil
        FOFleetLog.lastFuel[l.uid] = nil
        if shareIds then
            removeId(l.uid, l.info.farmId)
        end
    end
end

function FOFleetLog.update(dt)
    if not F.isLoaded or not isAuthority() then
        return
    end
    FOFleetLog.elapsed = FOFleetLog.elapsed + (dt or 0)
    FOFleetLog.timer = FOFleetLog.timer - (dt or 0)
    if FOFleetLog.timer <= 0 then
        FOFleetLog.timer = FOFleetLog.SCAN_INTERVAL
        FOFleetLog.scan()
    end
end

FOFleetLog.listener = {}
function FOFleetLog.listener:loadMap()
    FOFleetLog.reset()
end
function FOFleetLog.listener:update(dt)
    FOFleetLog.update(dt)
end
function FOFleetLog.listener:draw()
end
function FOFleetLog.listener:deleteMap()
    FOFleetLog.reset()
end
if addModEventListener ~= nil then
    addModEventListener(FOFleetLog.listener)
end

---------------------------------------------------------------------------------------------------------------------
-- Daily sample (server): one entry per machine whose hours, damage, value or fuel changed, else one a month
---------------------------------------------------------------------------------------------------------------------

-- the last daily entry of every machine of a farm (from the log after a restart)
function FOFleetLog.lastEntries(farmId)
    local last = FOFleetLog.lastEntry[farmId]
    if last == nil then
        last = {}
        for _, entry in ipairs(FOServerLog.get(FOFleetLog.DAILY, farmId)) do
            if entry.u ~= nil then
                last[entry.u] = entry
            end
        end
        FOFleetLog.lastEntry[farmId] = last
    end
    return last
end

local function changed(prev, entry, fuel, day, daysPerPeriod)
    if prev == nil then
        return true
    end
    if math.abs((prev.h or 0) - entry.h) >= 0.01 or math.abs((prev.dm or 0) - entry.dm) >= 0.005 or fuel >= 0.5 then
        return true
    end
    local pv = prev.v or 0
    if math.abs(pv - entry.v) > math.max(pv, 1) * 0.01 then
        return true
    end
    return day - (prev.day or 0) >= daysPerPeriod
end

-- the daily sampler: reads THIS farm's machines (not the player's); appends itself, returns nothing
function FOFleetLog.sampleFarm(farmId)
    if FOFleet == nil or FOFleet.readFarm == nil then
        return nil
    end
    local now = F.now()
    local y, p = workDayStamp()
    local day = now.monotonicDay or 0
    local dpp = math.max(1, now.daysPerPeriod or 1)
    local last = FOFleetLog.lastEntries(farmId)
    for _, e in ipairs(FOFleet.readFarm(farmId)) do
        if e.uid ~= nil then
            local fuel = FOFleetLog.fuelUsed[e.uid] or 0
            local entry = {k = "d", u = e.uid, y = y, p = p, h = round(e.hours, 3), dm = round(e.damage or 0, 3),
                           v = round(e.value or 0), fu = round(fuel, 1)}
            if e.isLeased then
                entry.ls = true
            end
            if changed(last[e.uid], entry, fuel, day, dpp) then
                FOServerLog.append(FOFleetLog.DAILY, farmId, entry)
                last[e.uid] = entry
                FOFleetLog.fuelUsed[e.uid] = 0
            end
        end
    end
    return nil
end
FOServerLog.addDailySampler(FOFleetLog.DAILY, FOFleetLog.sampleFarm)

---------------------------------------------------------------------------------------------------------------------
-- Hooks (server / single player): helper jobs, repairs, repaints
---------------------------------------------------------------------------------------------------------------------

local function jobVehicle(job)
    if job ~= nil and job.vehicleParameter ~= nil and job.vehicleParameter.getVehicle ~= nil then
        return job.vehicleParameter:getVehicle()
    end
    return nil
end

local function jobHelperName(job)
    if job.helperIndex ~= nil and g_helperManager ~= nil and g_helperManager.getHelperByIndex ~= nil then
        local helper = g_helperManager:getHelperByIndex(job.helperIndex)
        if helper ~= nil and helper.title ~= nil then
            return helper.title
        end
    end
    return ""
end

local function operatingHours(vehicle)
    local ms = vehicle.getOperatingTime ~= nil and vehicle:getOperatingTime() or vehicle.operatingTime
    return (ms or 0) / 3600000
end

function FOFleetLog.onJobStarted(job, farmId)
    if not isAuthority() or job == nil then
        return
    end
    local vehicle = jobVehicle(job)
    local uid = vehicleUid(vehicle)
    farmId = farmId or job.startedFarmId
    if uid == nil or farmId == nil or farmId <= 0 then
        return
    end
    local h = {vehicle = vehicle}
    if FOFleet ~= nil and FOFleet.jobPlace ~= nil then
        FOFleet.jobPlace(job, h)
    end
    local s = {uid = uid, farmId = farmId, name = FOFleet.fullName(vehicle), start = monoMinutes(), hours = operatingHours(vehicle),
               helper = jobHelperName(job), field = h.fieldName ~= nil and tostring(h.fieldName) or nil, fieldId = h.fieldId}
    FOFleetLog.jobs[job] = s
    local desc = ""
    local manager = g_currentMission ~= nil and g_currentMission.aiJobTypeManager or nil
    if job.getDescription ~= nil and job.jobTypeIndex ~= nil and manager ~= nil and manager.getJobTypeByIndex ~= nil
        and manager:getJobTypeByIndex(job.jobTypeIndex) ~= nil then
        desc = job:getDescription() or ""
    end
    event(farmId, {k = "jobStart", u = uid, nm = s.name, j = job.jobId or 0, hp = s.helper, fd = s.field, fid = s.fieldId,
                   ds = string.sub(tostring(desc), 1, 60), tm = F.formatClock(F.now())})
end

function FOFleetLog.onJobStopped(job)
    if not isAuthority() or job == nil then
        return
    end
    local s = FOFleetLog.jobs[job]
    if s == nil then
        return
    end
    FOFleetLog.jobs[job] = nil
    local vehicle = jobVehicle(job)
    local wh = vehicle ~= nil and math.max(0, operatingHours(vehicle) - (s.hours or 0)) or 0
    local now = F.now()
    event(s.farmId, {k = "jobEnd", u = s.uid, nm = s.name, j = job.jobId or 0, hp = s.helper, fd = s.field, fid = s.fieldId,
                     min = math.max(0, monoMinutes() - s.start), wh = round(wh, 2), y = now.year, p = now.period})
end

local function onService(eventObject, kind)
    if not isAuthority() or eventObject == nil then
        return
    end
    local vehicle = eventObject.vehicle
    local uid = vehicleUid(vehicle)
    if uid == nil or vehicle.getOwnerFarmId == nil then
        return
    end
    if vehicle.getIsSynchronized ~= nil and not vehicle:getIsSynchronized() then
        return
    end
    local price
    if kind == "repair" then
        price = vehicle.getRepairPrice ~= nil and vehicle:getRepairPrice() or 0
    else
        price = vehicle.getRepaintPrice ~= nil and vehicle:getRepaintPrice() or 0
    end
    if (price or 0) < 1 then
        return
    end
    local damage = vehicle.getDamageAmount ~= nil and vehicle:getDamageAmount() or 0
    event(vehicle:getOwnerFarmId(), {k = kind, u = uid, nm = FOFleet.fullName(vehicle), pr = round(price), dm = round(damage, 3)})
end

if AISystem ~= nil and AISystem.startJobInternal ~= nil then
    AISystem.startJobInternal = Utils.appendedFunction(AISystem.startJobInternal, function(self, job, startFarmId)
        FOFleetLog.onJobStarted(job, startFarmId)
    end)
end
if AISystem ~= nil and AISystem.stopJobInternal ~= nil then
    AISystem.stopJobInternal = Utils.appendedFunction(AISystem.stopJobInternal, function(self, job, aiMessage)
        FOFleetLog.onJobStopped(job)
    end)
end
if WearableRepairEvent ~= nil and WearableRepairEvent.run ~= nil then
    WearableRepairEvent.run = Utils.prependedFunction(WearableRepairEvent.run, function(self, connection)
        onService(self, "repair")
    end)
end
if WearableRepaintEvent ~= nil and WearableRepaintEvent.run ~= nil then
    WearableRepaintEvent.run = Utils.prependedFunction(WearableRepaintEvent.run, function(self, connection)
        onService(self, "repaint")
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Readers
---------------------------------------------------------------------------------------------------------------------

function FOFleetLog.getDaily(farmId)
    return FOServerLog.get(FOFleetLog.DAILY, farmId or F.getFarmId())
end

function FOFleetLog.getEvents(farmId)
    return FOServerLog.get(FOFleetLog.EVENTS, farmId or F.getFarmId())
end

local function monthKey(y, p)
    return (y or 0) * 100 + (p or 0)
end
FOFleetLog.monthKey = monthKey

local function newHistory(uid)
    return {uid = uid, points = {}, months = {}, hours = 0, fuel = 0, fuelHours = 0, usedDays = 0, repairs = 0, repairCost = 0,
            repaints = 0, repaintCost = 0, jobs = 0, jobHours = 0, jobMinutes = 0, events = {}}
end

local function month(h, key)
    local m = h.months[key]
    if m == nil then
        m = {hours = 0, fuel = 0, used = 0, helperHours = 0}
        h.months[key] = m
    end
    return m
end

local function buildHistory(farmId)
    local all = {}
    local function get(uid)
        local h = all[uid]
        if h == nil then
            h = newHistory(uid)
            all[uid] = h
        end
        return h
    end
    for _, entry in ipairs(FOFleetLog.getDaily(farmId)) do
        if entry.u ~= nil then
            local h = get(entry.u)
            local prev = h.points[#h.points]
            local key = monthKey(entry.y, entry.p)
            local m = month(h, key)
            if prev ~= nil then
                local delta = (entry.h or 0) - (prev.h or 0)
                if delta > 0 then
                    h.hours = h.hours + delta
                    m.hours = m.hours + delta
                    -- litres per hour only from entries that have both (the first entry's fuel has no hours to it)
                    if (entry.fu or 0) > 0 then
                        h.fuelHours = h.fuelHours + delta
                        h.rateFuel = (h.rateFuel or 0) + entry.fu
                    end
                end
                if delta >= FOFleetLog.USED_HOURS then
                    h.usedDays = h.usedDays + 1
                    m.used = m.used + 1
                end
            end
            h.fuel = h.fuel + (entry.fu or 0)
            m.fuel = m.fuel + (entry.fu or 0)
            m.value = entry.v
            h.firstDay = h.firstDay or entry.day
            h.lastDay = entry.day
            h.firstValue = h.firstValue or entry.v
            h.lastValue = entry.v
            h.leased = entry.ls == true
            table.insert(h.points, entry)
        end
    end
    for _, ev in ipairs(FOFleetLog.getEvents(farmId)) do
        if ev.u ~= nil then
            local h = get(ev.u)
            h.name = ev.nm or h.name
            table.insert(h.events, ev)
            if ev.k == "repair" then
                h.repairs = h.repairs + 1
                h.repairCost = h.repairCost + (ev.pr or 0)
            elseif ev.k == "repaint" then
                h.repaints = h.repaints + 1
                h.repaintCost = h.repaintCost + (ev.pr or 0)
            elseif ev.k == "jobEnd" then
                h.jobs = h.jobs + 1
                h.jobHours = h.jobHours + (ev.wh or 0)
                h.jobMinutes = h.jobMinutes + (ev.min or 0)
            elseif ev.k == "buy" or ev.k == "lease" then
                h.bought = ev
            elseif ev.k == "sell" or ev.k == "return" then
                h.sold = ev
            end
        end
    end
    return all
end

function FOFleetLog.getHistory(farmId)
    farmId = farmId or F.getFarmId()
    return FOData.cached("fleetlog.history." .. tostring(farmId), 4000, function()
        return buildHistory(farmId)
    end)
end

function FOFleetLog.machine(e, farmId)
    local uid = FOFleetLog.uidOf(e)
    if uid == nil then
        return nil
    end
    return FOFleetLog.getHistory(farmId or e.farmId)[uid]
end

-- measured litres per operating hour of a machine (nil while too little was measured)
function FOFleetLog.fuelPerHour(e)
    local h = FOFleetLog.machine(e)
    if h == nil or h.fuelHours < FOFleetLog.MIN_FUEL_HOURS or (h.rateFuel or 0) <= 0 then
        return nil
    end
    return h.rateFuel / h.fuelHours
end

-- the last n months (oldest first) ending with the current one: {y, p, key, current}
function FOFleetLog.lastMonths(n)
    local now = F.now()
    local list = {}
    local y, p = now.year or 1, now.period or 1
    for _ = 1, n do
        table.insert(list, 1, {y = y, p = p, key = monthKey(y, p)})
        p = p - 1
        if p < 1 then
            p = 12
            y = y - 1
        end
    end
    list[#list].current = true
    return list
end

-- the value of one machine at the end of a month: its last entry up to then (0 before it came, after it left)
local function valueAt(h, key)
    local keys = h.monthKeys
    if keys == nil then
        keys = {}
        for k, m in pairs(h.months) do
            if m.value ~= nil then
                table.insert(keys, k)
            end
        end
        table.sort(keys)
        h.monthKeys = keys
    end
    if h.sold ~= nil and #keys > 0 and keys[#keys] < key then
        return 0
    end
    for i = #keys, 1, -1 do
        if keys[i] <= key then
            return h.months[keys[i]].value or 0
        end
    end
    return 0
end

-- the farm's machines over the last n months: worked hours, helper hours, fuel, fleet value
function FOFleetLog.farmMonths(farmId, n)
    farmId = farmId or F.getFarmId()
    n = n or 12
    return FOData.cached("fleetlog.months." .. tostring(farmId) .. "." .. tostring(n), 4000, function()
        return FOFleetLog.buildFarmMonths(farmId, n)
    end)
end

function FOFleetLog.buildFarmMonths(farmId, n)
    local history = FOFleetLog.getHistory(farmId)
    local months = FOFleetLog.lastMonths(n)
    for _, m in ipairs(months) do
        m.hours, m.helperHours, m.fuel, m.value = 0, 0, 0, 0
        for _, h in pairs(history) do
            local hm = h.months[m.key]
            if hm ~= nil then
                m.hours = m.hours + hm.hours
                m.fuel = m.fuel + hm.fuel
            end
            m.value = m.value + valueAt(h, m.key)
        end
    end
    -- helper hours from the helper jobs that ended in the month
    local byKey = {}
    for _, m in ipairs(months) do
        byKey[m.key] = m
    end
    for _, ev in ipairs(FOFleetLog.getEvents(farmId)) do
        if ev.k == "jobEnd" and ev.y ~= nil then
            local m = byKey[monthKey(ev.y, ev.p)]
            if m ~= nil then
                m.helperHours = m.helperHours + (ev.wh or 0)
            end
        end
    end
    return months
end

-- the events of one machine, newest first (at most max)
function FOFleetLog.machineEvents(h, max)
    local list = {}
    if h == nil then
        return list
    end
    for i = #h.events, 1, -1 do
        table.insert(list, h.events[i])
        if max ~= nil and #list >= max then
            break
        end
    end
    return list
end

-- an event as one line: "Repaired for 1,200 €", "Helper Hans on field 3: 2.5 h"
function FOFleetLog.eventText(ev)
    local k = ev.k
    if k == "repair" or k == "repaint" then
        return T("mach_ev_" .. k, F.formatMoney(ev.pr or 0))
    elseif k == "buy" or k == "lease" then
        return T("mach_ev_" .. k, F.formatMoney(ev.pr or 0))
    elseif k == "sell" or k == "return" then
        return T("mach_ev_" .. k, F.formatMoney(ev.v or 0))
    elseif k == "jobStart" then
        return T("mach_ev_jobStart", tostring(ev.hp or ""), ev.fd ~= nil and tostring(ev.fd) or "-")
    elseif k == "jobEnd" then
        return T("mach_ev_jobEnd", tostring(ev.hp or ""), ev.fd ~= nil and tostring(ev.fd) or "-", F.formatHours(ev.wh or 0))
    end
    return tostring(k)
end

-- the newest helper job start of a machine that has not ended (the server's start time of a running helper)
function FOFleetLog.runningJobStart(uid, farmId)
    if uid == nil then
        return nil
    end
    local events = FOFleetLog.getEvents(farmId)
    for i = #events, 1, -1 do
        local ev = events[i]
        if ev.u == uid then
            if ev.k == "jobEnd" then
                return nil
            elseif ev.k == "jobStart" then
                return ev
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Alert (info): a leased machine that was not used for a whole month still costs its leasing every day
---------------------------------------------------------------------------------------------------------------------

function FOFleetLog.addIdleLeaseAlerts(alerts)
    local now = F.now()
    local dpp = math.max(1, now.daysPerPeriod or 1)
    local day = now.monotonicDay or 0
    for _, e in ipairs(FOFleet.getAll()) do
        if e.isLeased and e.isMotorized then
            local h = FOFleetLog.machine(e)
            if h ~= nil and h.firstDay ~= nil and day - h.firstDay >= dpp then
                local lastUse
                for i = #h.points, 2, -1 do
                    if (h.points[i].h or 0) - (h.points[i - 1].h or 0) >= FOFleetLog.USED_HOURS then
                        lastUse = h.points[i].day
                        break
                    end
                end
                if (lastUse == nil and day - h.firstDay >= dpp) or (lastUse ~= nil and day - lastUse >= dpp) then
                    table.insert(alerts, {key = "mach_idleLease_" .. e.key, severity = FOData.SEVERITY_INFO, module = "machines",
                        tab = "history", rowKey = e.key, icon = "contract", order = 0,
                        title = T("mach_alertIdleLease", e.name),
                        text = T("mach_alertIdleLeaseText", F.formatMoney(e.leasePerDay or 0))})
                end
            end
        end
    end
end
