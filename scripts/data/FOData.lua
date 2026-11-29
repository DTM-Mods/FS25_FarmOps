-- FOData: small cache for what the data readers collect, and the alert registry.
-- Readers (scripts/data/*.lua) call FOData.cached(name, ttl, builder): the builder runs again only when its result is
-- older than ttl ms (g_time), so the window, the HUD and the alerts can all ask for the same list in one frame.
-- Alerts: every domain registers a source; FOData.getAlerts() collects them for Home, the notification centre, the
-- side menu badges and the HUD. An alert is
--   {key = unique string, severity = 1 info | 2 warning | 3 critical, category = "fields" | "animals" | ...,
--    title = short text, text = longer text, module = id, tab = id, rowKey = row to select, icon = sheet cell}

FOData = {}
FOData.cache = {}
FOData.alertSources = {}
FOData.ALERT_TTL = 4000

FOData.SEVERITY_INFO = 1
FOData.SEVERITY_WARN = 2
FOData.SEVERITY_CRITICAL = 3

local function now()
    return g_time or 0
end

function FOData.cached(name, ttl, builder)
    local entry = FOData.cache[name]
    local t = now()
    if entry ~= nil and t - entry.time < (ttl or 0) and t >= entry.time then
        return entry.value
    end
    local value = builder()
    FOData.cache[name] = {time = t, value = value}
    return value
end

-- forget one cached list (or all): the next call reads the game again
function FOData.invalidate(name)
    if name == nil then
        FOData.cache = {}
    else
        FOData.cache[name] = nil
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts
---------------------------------------------------------------------------------------------------------------------

-- id = category (also the setting "notify<Id>" that switches its notifications), fn() returns a list of alerts
function FOData.registerAlertSource(id, fn)
    for _, source in ipairs(FOData.alertSources) do
        if source.id == id then
            source.fn = fn
            return
        end
    end
    table.insert(FOData.alertSources, {id = id, fn = fn})
end

function FOData.getAlerts()
    return FOData.cached("alerts", FOData.ALERT_TTL, function()
        local all = {}
        if not FarmOps.hasFarm() then
            return all
        end
        for _, source in ipairs(FOData.alertSources) do
            local list = source.fn()
            for _, alert in ipairs(list or {}) do
                alert.category = alert.category or source.id
                alert.severity = alert.severity or FOData.SEVERITY_INFO
                table.insert(all, alert)
            end
        end
        FarmOps.sortBy(all, function(a) return -a.severity * 1000 + (a.order or 0) end)
        return all
    end)
end

-- alerts per module id: {count, worst severity}
function FOData.getAlertCounts()
    local counts = {}
    for _, alert in ipairs(FOData.getAlerts()) do
        local module = alert.module or alert.category
        local c = counts[module]
        if c == nil then
            c = {count = 0, severity = 0}
            counts[module] = c
        end
        if alert.severity >= FOData.SEVERITY_WARN then
            c.count = c.count + 1
        end
        c.severity = math.max(c.severity, alert.severity)
    end
    return counts
end

function FOData.severityColor(severity)
    if severity == FOData.SEVERITY_CRITICAL then
        return "bad"
    elseif severity == FOData.SEVERITY_WARN then
        return "warn"
    end
    return "info"
end

function FOData.severityIcon(severity)
    if severity == FOData.SEVERITY_CRITICAL then
        return "warn"
    elseif severity == FOData.SEVERITY_WARN then
        return "bell"
    end
    return "info"
end

---------------------------------------------------------------------------------------------------------------------
-- Placeables of a farm (several readers walk them)
---------------------------------------------------------------------------------------------------------------------

function FOData.getPlaceables()
    local system = g_currentMission ~= nil and g_currentMission.placeableSystem or nil
    if system == nil then
        return {}
    end
    return system.placeables or {}
end

-- every placeable of the farm that has the given spec table (e.g. "spec_husbandryAnimals")
function FOData.getOwnPlaceablesWith(specName, farmId)
    farmId = farmId or FarmOps.getFarmId()
    local list = {}
    for _, placeable in ipairs(FOData.getPlaceables()) do
        if placeable[specName] ~= nil and placeable.getOwnerFarmId ~= nil and placeable:getOwnerFarmId() == farmId then
            table.insert(list, placeable)
        end
    end
    return list
end

function FOData.getPlaceableName(placeable)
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

function FOData.getPlaceablePosition(placeable)
    if placeable == nil or placeable.rootNode == nil or getWorldTranslation == nil then
        return nil
    end
    local x, _, z = getWorldTranslation(placeable.rootNode)
    return x, z
end

function FOData.getPlaceableKey(placeable)
    if placeable ~= nil and placeable.getUniqueId ~= nil then
        local id = placeable:getUniqueId()
        if id ~= nil then
            return tostring(id)
        end
    end
    return tostring(placeable)
end

-- the vehicles of the game (owned by anybody)
function FOData.getVehicles()
    local system = g_currentMission ~= nil and g_currentMission.vehicleSystem or nil
    if system == nil then
        return {}
    end
    return system.vehicles or {}
end
