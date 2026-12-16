-- FONotify: turns alerts (FOData.getAlerts) into notifications.
-- Every CHECK_INTERVAL the alerts are compared with the ones already seen. A new warning or critical alert goes into the
-- notification center (Home > Notifications, the bell in the window, the HUD) and, when the player's settings allow its
-- category, pops up as the game's own on-screen notification. The same alert pops up again at most once a game day.
-- Alerts that exist when the savegame starts go into the center quietly.

FONotify = {}
FONotify.CHECK_INTERVAL = 10000
FONotify.MAX = 100

function FONotify.reset()
    FONotify.list = {}          -- {{key, severity, category, title, text, module, tab, rowKey, icon, stamp, read}, ...}
    FONotify.seen = {}          -- [key] = monotonic day of the last pop-up
    FONotify.active = {}        -- [key] = true while the alert exists
    FONotify.timer = 5000
    FONotify.first = true
end
FONotify.reset()

local function categoryEnabled(category)
    local settings = FarmOps.settings or {}
    if settings.notify == false then
        return false
    end
    local key = "notify" .. string.upper(string.sub(category or "", 1, 1)) .. string.sub(category or "", 2)
    return settings[key] ~= false
end

function FONotify.push(alert, quiet)
    local entry = {key = alert.key, severity = alert.severity, category = alert.category, title = alert.title,
        text = alert.text, module = alert.module, tab = alert.tab, rowKey = alert.rowKey, icon = alert.icon,
        stamp = FarmOps.now(), read = false}
    table.insert(FONotify.list, 1, entry)
    while #FONotify.list > FONotify.MAX do
        table.remove(FONotify.list)
    end
    if not quiet and categoryEnabled(alert.category) then
        local mission = g_currentMission
        if mission ~= nil and mission.addIngameNotification ~= nil and FSBaseMission ~= nil then
            local kind = alert.severity >= FOData.SEVERITY_CRITICAL and FSBaseMission.INGAME_NOTIFICATION_CRITICAL
                or FSBaseMission.INGAME_NOTIFICATION_INFO
            if kind ~= nil then
                mission:addIngameNotification(kind, FarmOps.text("ui_brand") .. ": " .. tostring(alert.title))
            end
        end
    end
end

function FONotify.check()
    if not FarmOps.hasFarm() then
        return
    end
    local day = FarmOps.now().monotonicDay
    local current = {}
    local shown = {}
    for _, alert in ipairs(FOData.getAlerts()) do
        if alert.severity >= FOData.SEVERITY_WARN and alert.key ~= nil then
            current[alert.key] = true
            if not FONotify.active[alert.key] then
                local last = FONotify.seen[alert.key]
                if last == nil or day > last then
                    FONotify.seen[alert.key] = day
                    -- five full silos of the same name: one pop-up, five entries in the center
                    local title = tostring(alert.title)
                    FONotify.push(alert, FONotify.first or shown[title])
                    shown[title] = true
                end
            end
        end
    end
    FONotify.active = current
    FONotify.first = false
end

function FONotify.update(dt)
    if not FarmOps.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    FONotify.timer = FONotify.timer - dt
    if FONotify.timer <= 0 then
        FONotify.timer = FONotify.CHECK_INTERVAL
        FONotify.check()
    end
end

function FONotify.getUnreadCount()
    local n = 0
    for _, entry in ipairs(FONotify.list) do
        if not entry.read then
            n = n + 1
        end
    end
    return n
end

-- the critical severity when an unread notification is critical, else nil (the side menu badge keeps its color)
function FONotify.getUnreadSeverity()
    for _, entry in ipairs(FONotify.list) do
        if not entry.read and (entry.severity or 0) >= FOData.SEVERITY_CRITICAL then
            return FOData.SEVERITY_CRITICAL
        end
    end
    return nil
end

function FONotify.markAllRead()
    for _, entry in ipairs(FONotify.list) do
        entry.read = true
    end
end

function FONotify.clear()
    FONotify.list = {}
end

---------------------------------------------------------------------------------------------------------------------
-- File: modSettings/FS25_FarmOps/notifications/<savegame>.xml (this PC; the center survives quitting)
---------------------------------------------------------------------------------------------------------------------

function FONotify.getPath()
    return FarmOps.getSettingsFolder() .. "notifications/" .. FarmOps.getSavegameKey() .. ".xml"
end

local SAVED = {"key", "category", "title", "text", "module", "tab", "rowKey", "icon"}

function FONotify.load()
    FONotify.reset()
    local path = FONotify.getPath()
    if XMLFile == nil or fileExists == nil or not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("foNotify", path)
    if xml == nil then
        return
    end
    local i = 0
    while true do
        local k = string.format("notifications.n(%d)", i)
        local title = xml:getString(k .. "#title")
        if title == nil then
            break
        end
        local entry = {severity = xml:getInt(k .. "#severity") or 2, read = xml:getBool(k .. "#read") or false,
            stamp = {year = xml:getInt(k .. "#y") or 1, period = xml:getInt(k .. "#m") or 1, day = xml:getInt(k .. "#d") or 1,
                     hour = xml:getInt(k .. "#h") or 0, minute = xml:getInt(k .. "#min") or 0}}
        for _, key in ipairs(SAVED) do
            entry[key] = xml:getString(k .. "#" .. key)
        end
        if entry.rowKey ~= nil and tonumber(entry.rowKey) ~= nil then
            entry.rowKey = tonumber(entry.rowKey)
        end
        entry.stamp.dayInPeriod = entry.stamp.day
        table.insert(FONotify.list, entry)
        if entry.key ~= nil then
            FONotify.seen[entry.key] = xml:getInt(k .. "#seenDay")
        end
        i = i + 1
    end
    xml:delete()
end

function FONotify.save()
    if XMLFile == nil then
        return
    end
    if createFolder ~= nil then
        createFolder(FarmOps.getSettingsFolder())
        createFolder(FarmOps.getSettingsFolder() .. "notifications/")
    end
    local xml = XMLFile.create("foNotify", FONotify.getPath(), "notifications")
    if xml == nil then
        return
    end
    for i, entry in ipairs(FONotify.list) do
        local k = string.format("notifications.n(%d)", i - 1)
        for _, key in ipairs(SAVED) do
            if entry[key] ~= nil then
                xml:setString(k .. "#" .. key, tostring(entry[key]))
            end
        end
        xml:setInt(k .. "#severity", entry.severity or 2)
        xml:setBool(k .. "#read", entry.read == true)
        local s = entry.stamp or {}
        xml:setInt(k .. "#y", s.year or 1)
        xml:setInt(k .. "#m", s.period or 1)
        xml:setInt(k .. "#d", s.dayInPeriod or s.day or 1)
        xml:setInt(k .. "#h", s.hour or 0)
        xml:setInt(k .. "#min", s.minute or 0)
        if entry.key ~= nil and FONotify.seen[entry.key] ~= nil then
            xml:setInt(k .. "#seenDay", FONotify.seen[entry.key])
        end
    end
    xml:save()
    xml:delete()
end
