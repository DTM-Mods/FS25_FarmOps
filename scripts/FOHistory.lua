-- FOHistory: what this PC remembers about the savegame, in modSettings/FS25_FarmOps/history/<savegame>.xml:
--   prices    - best selling price per fill type, once per in-game day (last DAYS days): price history, trends
--   fields    - field events of own fields (sown, harvested, crop changed, fertilized, limed, plowed): field history
--   activity  - what happened on the farm (contracts, machines bought/sold, fields bought, big payments)
--   money     - the farm balance once per day (economy chart)
--   contracts - the farm's finished contracts (FOContracts' log, the newest FOContracts.MAX_LOG): Contracts > Finished
--               and Profit after a restart (FOContracts.resetLog / loadLog / saveLog)
-- Every player records their own (a client sees the same game, so the records match); nothing goes over the network.
-- The game itself keeps none of this (its finance page only has the current and last periods).

FOHistory = {}
FOHistory.DAYS = 36
FOHistory.MAX_FIELD_EVENTS = 40
FOHistory.MAX_ACTIVITY = 200
FOHistory.SAMPLE_INTERVAL = 20000   -- ms between field / farm samples

function FOHistory.reset()
    FOHistory.prices = {}       -- [fillTypeName] = {{day, price}, ...}
    FOHistory.fields = {}       -- [fieldId] = {{day, year, period, kind, crop, text}, ...}
    FOHistory.activity = {}     -- {{day, year, period, hour, minute, icon, text, module, tab, rowKey}, ...}
    FOHistory.money = {}        -- {{day, year, period, balance}, ...}
    FOHistory.lastFieldState = {}
    FOHistory.lastDay = nil
    FOHistory.timer = 0
    FOHistory.loaded = false
    if FOContracts ~= nil and FOContracts.resetLog ~= nil then
        FOContracts.resetLog()
    end
end
FOHistory.reset()

function FOHistory.getPath()
    return FarmOps.getSettingsFolder() .. "history/" .. FarmOps.getSavegameKey() .. ".xml"
end

---------------------------------------------------------------------------------------------------------------------
-- Recording
---------------------------------------------------------------------------------------------------------------------

local function stamp()
    local t = FarmOps.now()
    return {day = t.monotonicDay, year = t.year, period = t.period, dayInPeriod = t.day, hour = t.hour, minute = t.minute}
end

-- a line in the farm's activity log
function FOHistory.addActivity(text, icon, link)
    local entry = stamp()
    entry.text = text
    entry.icon = icon or "info"
    if link ~= nil then
        entry.module, entry.tab, entry.rowKey = link.module, link.tab, link.rowKey
    end
    table.insert(FOHistory.activity, 1, entry)
    while #FOHistory.activity > FOHistory.MAX_ACTIVITY do
        table.remove(FOHistory.activity)
    end
end

function FOHistory.addFieldEvent(fieldId, kind, crop, text)
    if fieldId == nil then
        return
    end
    local list = FOHistory.fields[fieldId]
    if list == nil then
        list = {}
        FOHistory.fields[fieldId] = list
    end
    local entry = stamp()
    entry.kind = kind
    entry.crop = crop
    entry.text = text
    table.insert(list, 1, entry)
    while #list > FOHistory.MAX_FIELD_EVENTS do
        table.remove(list)
    end
end

-- compares the own fields with the last sample and writes what changed
function FOHistory.sampleFields()
    local T = FarmOps.text
    for _, info in ipairs(FOFields.getOwn(true)) do
        local last = FOHistory.lastFieldState[info.id]
        local cropName = info.crop ~= nil and info.crop.name or nil
        local now = {crop = cropName, kind = info.growthKind, spray = info.spray, lime = info.limeLevel, plow = info.plowLevel}
        if last ~= nil then
            local name = FOFields.displayName(info)
            if cropName ~= nil and cropName ~= last.crop then
                FOHistory.addFieldEvent(info.id, "sown", cropName, T("hist_sown", info.crop.title))
                FOHistory.addActivity(T("act_sown", name, info.crop.title), "plus",
                    {module = "fields", tab = "history", rowKey = info.id})
            elseif last.crop ~= nil and (last.kind == "ready" or last.kind == "prepare")
                and (now.kind == "harvested" or cropName == nil or (now.kind == "growing" and info.crop ~= nil and info.crop.regrows)) then
                local crop = FOCrops.byName(last.crop)
                local title = crop ~= nil and crop.title or last.crop
                FOHistory.addFieldEvent(info.id, "harvested", last.crop, T("hist_harvested", title))
                FOHistory.addActivity(T("act_harvested", name, title), "wheat",
                    {module = "fields", tab = "history", rowKey = info.id})
            elseif cropName == nil and last.crop ~= nil and last.kind ~= "ready" then
                FOHistory.addFieldEvent(info.id, "cleared", last.crop, T("hist_cleared"))
            end
            if (now.spray or 0) > (last.spray or 0) then
                FOHistory.addFieldEvent(info.id, "fertilized", cropName, T("hist_fertilized", now.spray, info.sprayMax or 0))
            end
            if (now.lime or 0) > (last.lime or 0) then
                FOHistory.addFieldEvent(info.id, "limed", cropName, T("hist_limed"))
            end
            if (now.plow or 0) > (last.plow or 0) then
                FOHistory.addFieldEvent(info.id, "plowed", cropName, T("hist_plowed"))
            end
        end
        FOHistory.lastFieldState[info.id] = now
    end
end

-- once a day: prices and balance
function FOHistory.sampleDay()
    local t = FarmOps.now()
    if FOHistory.lastDay == t.monotonicDay then
        return
    end
    FOHistory.lastDay = t.monotonicDay
    if FOMarket ~= nil and FOMarket.getBestPrices ~= nil then
        for fillTypeIndex, price in pairs(FOMarket.getBestPrices()) do
            local name = FarmOps.getFillTypeName(fillTypeIndex)
            if name ~= nil and price ~= nil and price > 0 then
                local list = FOHistory.prices[name]
                if list == nil then
                    list = {}
                    FOHistory.prices[name] = list
                end
                if #list == 0 or list[#list].day ~= t.monotonicDay then
                    table.insert(list, {day = t.monotonicDay, period = t.period, price = price})
                end
                while #list > FOHistory.DAYS do
                    table.remove(list, 1)
                end
            end
        end
    end
    if FarmOps.hasFarm() then
        local list = FOHistory.money
        if #list == 0 or list[#list].day ~= t.monotonicDay then
            table.insert(list, {day = t.monotonicDay, year = t.year, period = t.period, balance = FarmOps.getBalance()})
        end
        while #list > FOHistory.DAYS * 2 do
            table.remove(list, 1)
        end
    end
end

-- price history of a fill type index: list of {day, period, price}
function FOHistory.getPrices(fillTypeIndex)
    local name = FarmOps.getFillTypeName(fillTypeIndex)
    return name ~= nil and FOHistory.prices[name] or {}
end

-- price trend: change against the first sample of the last `days` days (fraction), or nil
function FOHistory.getTrend(fillTypeIndex, days)
    local list = FOHistory.getPrices(fillTypeIndex)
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

function FOHistory.getFieldEvents(fieldId)
    return FOHistory.fields[fieldId] or {}
end

function FOHistory.update(dt)
    if not FarmOps.isLoaded then
        return
    end
    FOHistory.timer = FOHistory.timer - dt
    if FOHistory.timer > 0 then
        return
    end
    FOHistory.timer = FOHistory.SAMPLE_INTERVAL
    if FarmOps.hasFarm() then
        FOHistory.sampleFields()
    end
    FOHistory.sampleDay()
end

---------------------------------------------------------------------------------------------------------------------
-- File
---------------------------------------------------------------------------------------------------------------------

function FOHistory.load()
    FOHistory.reset()
    FOHistory.loaded = true
    local path = FOHistory.getPath()
    if XMLFile == nil or fileExists == nil or not fileExists(path) then
        return
    end
    local xml = XMLFile.loadIfExists("foHistory", path)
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
        FOHistory.prices[name] = list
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
        FOHistory.fields[id] = list
        i = i + 1
    end
    i = 0
    while true do
        local k = string.format("history.activity.a(%d)", i)
        local text = xml:getString(k .. "#text")
        if text == nil then
            break
        end
        table.insert(FOHistory.activity, {text = text, icon = xml:getString(k .. "#icon"), day = xml:getInt(k .. "#d"),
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
        table.insert(FOHistory.money, {day = day, year = xml:getInt(k .. "#y"), period = xml:getInt(k .. "#m"),
            balance = xml:getFloat(k .. "#v") or 0})
        i = i + 1
    end
    FOHistory.lastDay = xml:getInt("history#lastDay")
    if FOContracts ~= nil and FOContracts.loadLog ~= nil then
        FOContracts.loadLog(xml, "history.contracts")
    end
    xml:delete()
end

function FOHistory.save()
    if not FOHistory.loaded or XMLFile == nil then
        return
    end
    if createFolder ~= nil then
        createFolder(FarmOps.getSettingsFolder())
        createFolder(FarmOps.getSettingsFolder() .. "history/")
    end
    local xml = XMLFile.create("foHistory", FOHistory.getPath(), "history")
    if xml == nil then
        return
    end
    xml:setString("history#version", FarmOps.VERSION)
    if FOHistory.lastDay ~= nil then
        xml:setInt("history#lastDay", FOHistory.lastDay)
    end
    local i = 0
    for name, list in pairs(FOHistory.prices) do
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
    for id, list in pairs(FOHistory.fields) do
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
    for j, a in ipairs(FOHistory.activity) do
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
    for j, b in ipairs(FOHistory.money) do
        local k = string.format("history.money.b(%d)", j - 1)
        xml:setInt(k .. "#d", b.day or 0)
        xml:setInt(k .. "#y", b.year or 1)
        xml:setInt(k .. "#m", b.period or 1)
        xml:setFloat(k .. "#v", b.balance or 0)
    end
    if FOContracts ~= nil and FOContracts.saveLog ~= nil then
        FOContracts.saveLog(xml, "history.contracts")
    end
    xml:save()
    xml:delete()
end

-- "Y2 · Apr 3 · 08:15" (a stamp of the history)
function FOHistory.formatStamp(e)
    if e == nil then
        return "-"
    end
    local text = string.format("%s %d", FarmOps.periodName(e.period or 1, true), e.dayInPeriod or 1)
    if e.year ~= nil then
        text = FarmOps.text("ui_yearShort", e.year) .. "  ·  " .. text
    end
    if e.hour ~= nil then
        text = text .. string.format("  ·  %02d:%02d", e.hour, e.minute or 0)
    end
    return text
end
