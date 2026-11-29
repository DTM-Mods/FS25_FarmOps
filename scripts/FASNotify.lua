-- FASNotify: turns alerts (FASData.getAlerts) into notifications.
-- Every CHECK_INTERVAL the alerts are compared with the ones already seen. A new warning or critical alert goes into the
-- notification centre (Home > Notifications, the bell in the window, the HUD) and, when the player's settings allow its
-- category, pops up as the game's own on-screen notification. The same alert pops up again at most once a game day.
-- Alerts that exist when the savegame starts go into the centre quietly.

FASNotify = {}
FASNotify.CHECK_INTERVAL = 10000
FASNotify.MAX = 100

function FASNotify.reset()
    FASNotify.list = {}          -- {{key, severity, category, title, text, module, tab, rowKey, icon, stamp, read}, ...}
    FASNotify.seen = {}          -- [key] = monotonic day of the last pop-up
    FASNotify.active = {}        -- [key] = true while the alert exists
    FASNotify.timer = 5000
    FASNotify.first = true
end
FASNotify.reset()

local function categoryEnabled(category)
    local settings = FarmAssist.settings or {}
    if settings.notify == false then
        return false
    end
    local key = "notify" .. string.upper(string.sub(category or "", 1, 1)) .. string.sub(category or "", 2)
    return settings[key] ~= false
end

function FASNotify.push(alert, quiet)
    local entry = {key = alert.key, severity = alert.severity, category = alert.category, title = alert.title,
        text = alert.text, module = alert.module, tab = alert.tab, rowKey = alert.rowKey, icon = alert.icon,
        stamp = FarmAssist.now(), read = false}
    table.insert(FASNotify.list, 1, entry)
    while #FASNotify.list > FASNotify.MAX do
        table.remove(FASNotify.list)
    end
    if not quiet and categoryEnabled(alert.category) then
        local mission = g_currentMission
        if mission ~= nil and mission.addIngameNotification ~= nil and FSBaseMission ~= nil then
            local kind = alert.severity >= FASData.SEVERITY_CRITICAL and FSBaseMission.INGAME_NOTIFICATION_CRITICAL
                or FSBaseMission.INGAME_NOTIFICATION_INFO
            if kind ~= nil then
                mission:addIngameNotification(kind, FarmAssist.text("ui_brand") .. ": " .. tostring(alert.title))
            end
        end
    end
end

function FASNotify.check()
    if not FarmAssist.hasFarm() then
        return
    end
    local day = FarmAssist.now().monotonicDay
    local current = {}
    for _, alert in ipairs(FASData.getAlerts()) do
        if alert.severity >= FASData.SEVERITY_WARN and alert.key ~= nil then
            current[alert.key] = true
            if not FASNotify.active[alert.key] then
                local last = FASNotify.seen[alert.key]
                if last == nil or day > last then
                    FASNotify.seen[alert.key] = day
                    FASNotify.push(alert, FASNotify.first)
                end
            end
        end
    end
    FASNotify.active = current
    FASNotify.first = false
end

function FASNotify.update(dt)
    if not FarmAssist.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    FASNotify.timer = FASNotify.timer - dt
    if FASNotify.timer <= 0 then
        FASNotify.timer = FASNotify.CHECK_INTERVAL
        FASNotify.check()
    end
end

function FASNotify.getUnreadCount()
    local n = 0
    for _, entry in ipairs(FASNotify.list) do
        if not entry.read then
            n = n + 1
        end
    end
    return n
end

function FASNotify.markAllRead()
    for _, entry in ipairs(FASNotify.list) do
        entry.read = true
    end
end

function FASNotify.clear()
    FASNotify.list = {}
end
