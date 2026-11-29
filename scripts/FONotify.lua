-- FONotify: turns alerts (FOData.getAlerts) into notifications.
-- Every CHECK_INTERVAL the alerts are compared with the ones already seen. A new warning or critical alert goes into the
-- notification centre (Home > Notifications, the bell in the window, the HUD) and, when the player's settings allow its
-- category, pops up as the game's own on-screen notification. The same alert pops up again at most once a game day.
-- Alerts that exist when the savegame starts go into the centre quietly.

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
    for _, alert in ipairs(FOData.getAlerts()) do
        if alert.severity >= FOData.SEVERITY_WARN and alert.key ~= nil then
            current[alert.key] = true
            if not FONotify.active[alert.key] then
                local last = FONotify.seen[alert.key]
                if last == nil or day > last then
                    FONotify.seen[alert.key] = day
                    FONotify.push(alert, FONotify.first)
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

function FONotify.markAllRead()
    for _, entry in ipairs(FONotify.list) do
        entry.read = true
    end
end

function FONotify.clear()
    FONotify.list = {}
end
