-- FASData: small cache for what the data readers collect, and the alert registry.
-- Readers (scripts/data/*.lua) call FASData.cached(name, ttl, builder): the builder runs again only when its result is
-- older than ttl ms (g_time), so the window, the HUD and the alerts can all ask for the same list in one frame.
-- Alerts: every domain registers a source; FASData.getAlerts() collects them for Home, the notification centre, the
-- side menu badges and the HUD. An alert is
--   {key = unique string, severity = 1 info | 2 warning | 3 critical, category = "fields" | "animals" | ...,
--    title = short text, text = longer text, module = id, tab = id, rowKey = row to select, icon = sheet cell}

FASData = {}
FASData.cache = {}
FASData.alertSources = {}
FASData.ALERT_TTL = 4000

FASData.SEVERITY_INFO = 1
FASData.SEVERITY_WARN = 2
FASData.SEVERITY_CRITICAL = 3

local function now()
    return g_time or 0
end

function FASData.cached(name, ttl, builder)
    local entry = FASData.cache[name]
    local t = now()
    if entry ~= nil and t - entry.time < (ttl or 0) and t >= entry.time then
        return entry.value
    end
    local value = builder()
    FASData.cache[name] = {time = t, value = value}
    return value
end

-- forget one cached list (or all): the next call reads the game again
function FASData.invalidate(name)
    if name == nil then
        FASData.cache = {}
    else
        FASData.cache[name] = nil
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------------------------------------------------

-- id = category (also the setting "notify<Id>" that switches its notifications), fn() returns a list of alerts
function FASData.registerAlertSource(id, fn)
    for _, source in ipairs(FASData.alertSources) do
        if source.id == id then
            source.fn = fn
            return
        end
    end
    table.insert(FASData.alertSources, {id = id, fn = fn})
end

function FASData.getAlerts()
    return FASData.cached("alerts", FASData.ALERT_TTL, function()
        local all = {}
        if not FarmAssist.hasFarm() then
            return all
        end
        for _, source in ipairs(FASData.alertSources) do
            local list = source.fn()
            for _, alert in ipairs(list or {}) do
                alert.category = alert.category or source.id
                alert.severity = alert.severity or FASData.SEVERITY_INFO
                table.insert(all, alert)
            end
        end
        FarmAssist.sortBy(all, function(a) return -a.severity * 1000 + (a.order or 0) end)
        return all
    end)
end

-- alerts per module id: {count, worst severity}
function FASData.getAlertCounts()
    local counts = {}
    for _, alert in ipairs(FASData.getAlerts()) do
        local module = alert.module or alert.category
        local c = counts[module]
        if c == nil then
            c = {count = 0, severity = 0}
            counts[module] = c
        end
        if alert.severity >= FASData.SEVERITY_WARN then
            c.count = c.count + 1
        end
        c.severity = math.max(c.severity, alert.severity)
    end
    return counts
end

function FASData.severityColor(severity)
    if severity == FASData.SEVERITY_CRITICAL then
        return "bad"
    elseif severity == FASData.SEVERITY_WARN then
        return "warn"
    end
    return "info"
end

function FASData.severityIcon(severity)
    if severity == FASData.SEVERITY_CRITICAL then
        return "warn"
    elseif severity == FASData.SEVERITY_WARN then
        return "bell"
    end
    return "info"
end

---------------------------------------------------------------------------------------------------------------------
-- Placeables of a farm (several readers walk them)
---------------------------------------------------------------------------------------------------------------------

function FASData.getPlaceables()
    local system = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
    if system == nil then
        return {}
    end
    return system.placeables or {}
end

-- every placeable of the farm that has the given spec table (e.g. "spec_husbandryAnimals")
function FASData.getOwnPlaceablesWith(specName, farmId)
    farmId = farmId or FarmAssist.getFarmId()
    local list = {}
    for _, placeable in ipairs(FASData.getPlaceables()) do
        if placeable[specName] ~= nil and placeable.getOwnerFarmId ~= nil and placeable:getOwnerFarmId() == farmId then
            table.insert(list, placeable)
        end
    end
    return list
end

function FASData.getPlaceableName(placeable)
    if placeable == nil then
        return "?"
    end
    if placeable.getName ~= nil then
        local name = placeable:getName()
        if name ~= nil and name ~= "" then
            return name
        end
    end
    return "?"
end

function FASData.getPlaceablePosition(placeable)
    if placeable == nil or placeable.rootNode == nil or getWorldTranslation == nil then
        return nil
    end
    local x, _, z = getWorldTranslation(placeable.rootNode)
    return x, z
end

function FASData.getPlaceableKey(placeable)
    if placeable ~= nil and placeable.getUniqueId ~= nil then
        local id = placeable:getUniqueId()
        if id ~= nil then
            return tostring(id)
        end
    end
    return tostring(placeable)
end

-- the vehicles of the game (owned by anybody)
function FASData.getVehicles()
    local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
    if system == nil then
        return {}
    end
    return system.vehicles or {}
end
