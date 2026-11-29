-- FASHistory: what this PC remembers about the savegame, in modSettings/FS25_FarmAssist/history/<savegame>.xml:
--   prices    - best selling price per fill type, once per in-game day (last DAYS days): price history, trends
--   fields    - field events of own fields (sown, harvested, crop changed, fertilized, limed, plowed): field history
--   activity  - what happened on the farm (contracts, machines bought/sold, fields bought, big payments)
--   money     - the farm balance once per day (economy chart)
-- Every player records their own (a client sees the same game, so the records match); nothing goes over the network.
-- The game itself keeps none of this (its finance page only has the current and last periods).

FASHistory = {}
FASHistory.DAYS = 36
FASHistory.MAX_FIELD_EVENTS = 40
FASHistory.MAX_ACTIVITY = 200
FASHistory.SAMPLE_INTERVAL = 20000   -- ms between field / farm samples

function FASHistory.reset()
    FASHistory.prices = {}       -- [fillTypeName] = {{day, price}, ...}
    FASHistory.fields = {}       -- [fieldId] = {{day, year, period, kind, crop, text}, ...}
    FASHistory.activity = {}     -- {{day, year, period, hour, minute, icon, text, module, tab, rowKey}, ...}
    FASHistory.money = {}        -- {{day, year, period, balance}, ...}
    FASHistory.lastFieldState = {}
    FASHistory.lastDay = nil
    FASHistory.timer = 0
    FASHistory.loaded = false
end
FASHistory.reset()

function FASHistory.getPath()
    return FarmAssist.getSettingsFolder() .. "history/" .. FarmAssist.getSavegameKey() .. ".xml"
end

---------------------------------------------------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------------------------------------------------

local function stamp()
    local t = FarmAssist.now()
    return {day = t.monotonicDay, year = t.year, period = t.period, dayInPeriod = t.day, hour = t.hour, minute = t.minute}
end

-- a line in the farm's activity log
function FASHistory.addActivity(text, icon, link)
    local entry = stamp()
    entry.text = text
    entry.icon = icon or "info"
    if link ~= nil then
        entry.module, entry.tab, entry.rowKey = link.module, link.tab, link.rowKey
    end
    table.insert(FASHistory.activity, 1, entry)
    while #FASHistory.activity > FASHistory.MAX_ACTIVITY do
        table.remove(FASHistory.activity)
    end
end

function FASHistory.addFieldEvent(fieldId, kind, crop, text)
    if fieldId == nil then
        return
    end
    local list = FASHistory.fields[fieldId]
    if list == nil then
        list = {}
        FASHistory.fields[fieldId] = list
    end
    local entry = stamp()
    entry.kind = kind
    entry.crop = crop
    entry.text = text
    table.insert(list, 1, entry)
    while #list > FASHistory.MAX_FIELD_EVENTS do
        table.remove(list)
    end
end

-- compares the own fields with the last sample and writes what changed
function FASHistory.sampleFields()
    local T = FarmAssist.text
    for _, info in ipairs(FASFields.getOwn()) do
        local last = FASHistory.lastFieldState[info.id]
        local cropName = info.crop ~= nil and info.crop.name or nil
        local now = {crop = cropName, kind = info.growthKind, spray = info.spray, lime = info.limeLevel, plow = info.plowLevel}
        if last ~= nil then
            local name = FASFields.displayName(info)
            if cropName ~= nil and cropName ~= last.crop then
                FASHistory.addFieldEvent(info.id, "sown", cropName, T("hist_sown", info.crop.title))
                FASHistory.addActivity(T("act_sown", name, info.crop.title), "plus",
                    {module = "fields", tab = "history", rowKey = info.id})
            elseif last.crop ~= nil and (last.kind == "ready" or last.kind == "prepare")
                and (now.kind == "harvested" or cropName == nil or (now.kind == "growing" and info.crop ~= nil and info.crop.regrows)) then
                local crop = FASCrops.byName(last.crop)
                local title = crop ~= nil and crop.title or last.crop
                FASHistory.addFieldEvent(info.id, "harvested", last.crop, T("hist_harvested", title))
                FASHistory.addActivity(T("act_harvested", name, title), "wheat",
                    {module = "fields", tab = "history", rowKey = info.id})
            elseif cropName == nil and last.crop ~= nil and last.kind ~= "ready" then
                FASHistory.addFieldEvent(info.id, "cleared", last.crop, T("hist_cleared"))
            end
            if (now.spray or 0) > (last.spray or 0) then
                FASHistory.addFieldEvent(info.id, "fertilized", cropName, T("hist_fertilized", now.spray, info.sprayMax or 0))
            end
            if (now.lime or 0) > (last.lime or 0) then
                FASHistory.addFieldEvent(info.id, "limed", cropName, T("hist_limed"))
            end
            if (now.plow or 0) > (last.plow or 0) then
                FASHistory.addFieldEvent(info.id, "plowed", cropName, T("hist_plowed"))
            end
        end
        FASHistory.lastFieldState[info.id] = now
    end
end

-- once a day: prices and balance
function FASHistory.sampleDay()
    local t = FarmAssist.now()
    if FASHistory.lastDay == t.monotonicDay then
        return
    end
    FASHistory.lastDay = t.monotonicDay
    if FASMarket ~= nil and FASMarket.getBestPrices ~= nil then
        for fillTypeIndex, price in pairs(FASMarket.getBestPrices()) do
            local name = FarmAssist.getFillTypeName(fillTypeIndex)
            if name ~= nil and price ~= nil and price > 0 then
                local list = FASHistory.prices[name]
                if list == nil then
                    list = {}
                    FASHistory.prices[name] = list
                end
                if #list == 0 or list[#list].day ~= t.monotonicDay then
                    table.insert(list, {day = t.monotonicDay, period = t.period, price = price})
                end
                while #list > FASHistory.DAYS do
                    table.remove(list, 1)
                end
            end
        end
    end
    if FarmAssist.hasFarm() then
        local list = FASHistory.money
        if #list == 0 or list[#list].day ~= t.monotonicDay then
            table.insert(list, {day = t.monotonicDay, year = t.year, period = t.period, balance = FarmAssist.getBalance()})
        end
        while #list > FASHistory.DAYS * 2 do
            table.remove(list, 1)
        end
    end
end

-- price history of a fill type index: list of {day, period, price}
function FASHistory.getPrices(fillTypeIndex)
    local name = FarmAssist.getFillTypeName(fillTypeIndex)
    return name ~= nil and FASHistory.prices[name] or {}
end

-- price trend: change against the first sample of the last `days` days (fraction), or nil
function FASHistory.getTrend(fillTypeIndex, days)
    local list = FASHistory.getPrices(fillTypeIndex)
    if #list < 2 then
        return nil
    end
    local last = list[#list]
    local first = list[math.max(1, #list - (days or 6))]
    if first.price <= 0 then
        return nil
    end
    return (last.price - first.price) / first.price
end

function FASHistory.getFieldEvents(fieldId)
    return FASHistory.fields[fieldId] or {}
end

function FASHistory.update(dt)
    if not FarmAssist.isLoaded then
        return
    end
    FASHistory.timer = FASHistory.timer - dt
    if FASHistory.timer > 0 then
        return
    end
    FASHistory.timer = FASHistory.SAMPLE_INTERVAL
    if FarmAssist.hasFarm() then
        FASHistory.sampleFields()
    end
    FASHistory.sampleDay()
end

---------------------------------------------------------------------------------------------------------------------
-- File
---------------------------------------------------------------------------------------------------------------------

function FASHistory.load()
    FASHistory.reset()
    FASHistory.loaded = true
    local path = FASHistory.getPath()
    if XMLFile == nil or fileExists == nil or not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("fasHistory", path)
    if xml == nil then
        return
    end
    local i = 0
    while true do
        local base = string.format("history.prices.fillType(%d)", i)
        local name = xml:getString(base .. "#name")
        if name == nil then
            break
        end
        local list = {}
        local j = 0
        while true do
            local k = string.format("%s.p(%d)", base, j)
            local day = xml:getInt(k .. "#d")
            if day == nil then
                break
            end
            table.insert(list, {day = day, period = xml:getInt(k .. "#m") or 1, price = xml:getFloat(k .. "#v") or 0})
            j = j + 1
        end
        FASHistory.prices[name] = list
        i = i + 1
    end
    i = 0
    while true do
        local base = string.format("history.fields.field(%d)", i)
        local id = xml:getInt(base .. "#id")
        if id == nil then
            break
        end
        local list = {}
        local j = 0
        while true do
            local k = string.format("%s.e(%d)", base, j)
            local kind = xml:getString(k .. "#kind")
            if kind == nil then
                break
            end
            table.insert(list, {kind = kind, day = xml:getInt(k .. "#d"), year = xml:getInt(k .. "#y"),
                period = xml:getInt(k .. "#m"), dayInPeriod = xml:getInt(k .. "#dd"), crop = xml:getString(k .. "#crop"),
                text = xml:getString(k .. "#text")})
            j = j + 1
        end
        FASHistory.fields[id] = list
        i = i + 1
    end
    i = 0
    while true do
        local k = string.format("history.activity.a(%d)", i)
        local text = xml:getString(k .. "#text")
        if text == nil then
            break
        end
        table.insert(FASHistory.activity, {text = text, icon = xml:getString(k .. "#icon"), day = xml:getInt(k .. "#d"),
            year = xml:getInt(k .. "#y"), period = xml:getInt(k .. "#m"), dayInPeriod = xml:getInt(k .. "#dd"),
            hour = xml:getInt(k .. "#h"), minute = xml:getInt(k .. "#min"), module = xml:getString(k .. "#module"),
            tab = xml:getString(k .. "#tab"), rowKey = xml:getString(k .. "#row")})
        i = i + 1
    end
    i = 0
    while true do
        local k = string.format("history.money.b(%d)", i)
        local day = xml:getInt(k .. "#d")
        if day == nil then
            break
        end
        table.insert(FASHistory.money, {day = day, year = xml:getInt(k .. "#y"), period = xml:getInt(k .. "#m"),
            balance = xml:getFloat(k .. "#v") or 0})
        i = i + 1
    end
    FASHistory.lastDay = xml:getInt("history#lastDay")
    xml:delete()
end

function FASHistory.save()
    if not FASHistory.loaded or XMLFile == nil then
        return
    end
    if createFolder ~= nil then
        createFolder(FarmAssist.getSettingsFolder())
        createFolder(FarmAssist.getSettingsFolder() .. "history/")
    end
    local xml = XMLFile.create("fasHistory", FASHistory.getPath(), "history")
    if xml == nil then
        return
    end
    xml:setString("history#version", FarmAssist.VERSION)
    if FASHistory.lastDay ~= nil then
        xml:setInt("history#lastDay", FASHistory.lastDay)
    end
    local i = 0
    for name, list in pairs(FASHistory.prices) do
        local base = string.format("history.prices.fillType(%d)", i)
        xml:setString(base .. "#name", name)
        for j, p in ipairs(list) do
            local k = string.format("%s.p(%d)", base, j - 1)
            xml:setInt(k .. "#d", p.day or 0)
            xml:setInt(k .. "#m", p.period or 1)
            xml:setFloat(k .. "#v", p.price or 0)
        end
        i = i + 1
    end
    i = 0
    for id, list in pairs(FASHistory.fields) do
        local base = string.format("history.fields.field(%d)", i)
        xml:setInt(base .. "#id", id)
        for j, e in ipairs(list) do
            local k = string.format("%s.e(%d)", base, j - 1)
            xml:setString(k .. "#kind", e.kind or "")
            xml:setInt(k .. "#d", e.day or 0)
            xml:setInt(k .. "#y", e.year or 1)
            xml:setInt(k .. "#m", e.period or 1)
            xml:setInt(k .. "#dd", e.dayInPeriod or 1)
            if e.crop ~= nil then
                xml:setString(k .. "#crop", e.crop)
            end
            if e.text ~= nil then
                xml:setString(k .. "#text", e.text)
            end
        end
        i = i + 1
    end
    for j, a in ipairs(FASHistory.activity) do
        local k = string.format("history.activity.a(%d)", j - 1)
        xml:setString(k .. "#text", a.text or "")
        xml:setString(k .. "#icon", a.icon or "info")
        xml:setInt(k .. "#d", a.day or 0)
        xml:setInt(k .. "#y", a.year or 1)
        xml:setInt(k .. "#m", a.period or 1)
        xml:setInt(k .. "#dd", a.dayInPeriod or 1)
        xml:setInt(k .. "#h", a.hour or 0)
        xml:setInt(k .. "#min", a.minute or 0)
        if a.module ~= nil then
            xml:setString(k .. "#module", a.module)
            xml:setString(k .. "#tab", a.tab or "")
            xml:setString(k .. "#row", tostring(a.rowKey or ""))
        end
    end
    for j, b in ipairs(FASHistory.money) do
        local k = string.format("history.money.b(%d)", j - 1)
        xml:setInt(k .. "#d", b.day or 0)
        xml:setInt(k .. "#y", b.year or 1)
        xml:setInt(k .. "#m", b.period or 1)
        xml:setFloat(k .. "#v", b.balance or 0)
    end
    xml:save()
    xml:delete()
end

-- "Y2 · Apr 3 · 08:15" (a stamp of the history)
function FASHistory.formatStamp(e)
    if e == nil then
        return "-"
    end
    local text = string.format("%s %d", FarmAssist.periodName(e.period or 1, true), e.dayInPeriod or 1)
    if e.year ~= nil then
        text = FarmAssist.text("ui_yearShort", e.year) .. "  ·  " .. text
    end
    if e.hour ~= nil then
        text = text .. string.format("  ·  %02d:%02d", e.hour, e.minute or 0)
    end
    return text
end
