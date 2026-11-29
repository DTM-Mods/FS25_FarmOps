-- FASViewContracts: the Contracts module.
--   available  contracts the farm can take: type, field, reward, cost of the borrowed vehicles, net, time left;
--              accept one through the game's own mission start event (with or without borrowed vehicles)
--   active     the farm's running contracts: progress, reward, time left; details with what the game shows
--   finished   finished / failed contracts the game still knows, plus the ones this PC saw end this session
--   profit     finished contracts per contract type: count, earned, average (or each contract as a chart)
-- Data: FASContracts (scripts/data/FASContracts.lua), FASFields (field names).
-- Game functions used here (besides FASContracts'):
--   MissionStartEvent.new(mission, farmId, spawnVehicles) sent with g_client:getServerConnection():sendEvent
--       not in the stripped game source; the call the game's contract screen makes, as used by FS25_BetterContracts
--       (scripts/options.lua:277, missionVehicles.lua:790); the server checks the permission and the farm's limit
--       (MissionManager:startMission, MissionManager.lua:444-488)                                        unverified
--   g_currentMission:getHasPlayerPermission("manageContracts")    name from FS25_BetterContracts missionVehicles.lua:587
--   MissionManager.MAX_MISSIONS_PER_FARM                          MissionManager.lua:589                  verified
--   mission:isSpawnSpaceAvailable() before borrowing vehicles     AbstractMission.lua:971                 verified

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local PROFIT_MODES = {"types", "chart"}

local function hasPermission(name)
    if g_currentMission == nil or g_currentMission.getHasPlayerPermission == nil then
        return true
    end
    return g_currentMission:getHasPlayerPermission(name) == true
end

local function sendToServer(event)
    if g_client == nil or g_client.getServerConnection == nil then
        return false
    end
    g_client:getServerConnection():sendEvent(event)
    return true
end

local function maxContracts()
    return MissionManager ~= nil and MissionManager.MAX_MISSIONS_PER_FARM or nil
end

local function limitReached(farmId)
    return g_missionManager ~= nil and g_missionManager.hasFarmReachedMissionLimit ~= nil
        and g_missionManager:hasFarmReachedMissionLimit(farmId) == true
end

local function fieldCell(c)
    if c.fieldName ~= nil then
        return tostring(c.fieldName)
    end
    return {text = c.location ~= "" and c.location or "-", color = "dim"}
end

local function placeText(c)
    if c.location ~= nil and c.location ~= "" then
        return c.location
    end
    return c.fieldName ~= nil and T("ui_field", c.fieldName) or "-"
end

local function leftBadge(c)
    return {text = FASContracts.formatLeft(c.minutesLeft), color = FASContracts.leftColor(c)}
end

local function shortMoney(v)
    v = v or 0
    local a = math.abs(v)
    if a >= 1000000 then
        return string.format("%.1fM", v / 1000000)
    elseif a >= 10000 then
        return string.format("%dk", math.floor(v / 1000 + 0.5))
    elseif a >= 1000 then
        return string.format("%.1fk", v / 1000)
    end
    return string.format("%d", math.floor(v + 0.5))
end

local function vehicleNames(c, max)
    local names = {}
    for i, v in ipairs(c.vehicles or {}) do
        if i > (max or 6) then
            table.insert(names, "+" .. (#c.vehicles - (max or 6)))
            break
        end
        table.insert(names, v.name)
    end
    return table.concat(names, ", ")
end

local function mapAction(c)
    return {text = T("ui_showOnMap"), enabled = c.fieldId ~= nil, run = function(_, ctx) ctx.open("map", "crops", c.fieldId) end}
end

-- the game's own contract details after ours (up to the 13 lines of the panel)
local function addGameDetails(lines, c)
    local details = FASContracts.gameDetails(c)
    if #details == 0 or #lines >= 12 then
        return
    end
    table.insert(lines, {label = T("con_gameDetails"), value = "", header = true})
    for _, d in ipairs(details) do
        if #lines >= 13 then
            break
        end
        table.insert(lines, d)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Accept a contract (the game's own start event, after a Yes)
---------------------------------------------------------------------------------------------------------------------

local function accept(c, lease, ctx)
    local m = c.mission
    if m == nil or MissionStartEvent == nil or MissionStartEvent.new == nil or g_client == nil then
        ctx.toast(T("con_unavailable"), "bad")
        return false
    end
    if not hasPermission("manageContracts") then
        ctx.toast(T("ui_notAllowed"), "bad")
        return false
    end
    if m.getIsReadyToStart ~= nil and not m:getIsReadyToStart() then
        ctx.toast(T("con_taken"), "warn")
        return false
    end
    if limitReached(ctx.farmId) then
        ctx.toast(T("con_limitReached"), "warn")
        return false
    end
    if lease and m.isSpawnSpaceAvailable ~= nil and not m:isSpawnSpaceAvailable() then
        ctx.toast(T("con_noSpace"), "warn")
        return false
    end
    local text
    if lease then
        text = T("con_confirmLease", c.title, placeText(c), F.formatMoney(c.reward), F.formatMoney(c.vehicleCosts))
    else
        text = T("con_confirmAccept", c.title, placeText(c), F.formatMoney(c.reward))
    end
    ctx.confirm(text, function()
        if sendToServer(MissionStartEvent.new(m, ctx.farmId, lease == true)) then
            ctx.toast(T("con_acceptSent", c.title), "good")
        end
        return true
    end)
    return false
end

---------------------------------------------------------------------------------------------------------------------
-- available
---------------------------------------------------------------------------------------------------------------------

local function availableDetail(c)
    if c == nil then
        return nil
    end
    local lines = {
        {label = T("con_reward"), value = F.formatMoney(c.reward), color = "accent"},
    }
    if c.areaHa ~= nil and c.areaHa > 0 then
        table.insert(lines, {label = T("con_perHa"), value = T("ui_perHa", F.formatMoney(c.reward / c.areaHa))})
    end
    if c.canLease then
        table.insert(lines, {label = T("con_leaseCost"), value = F.formatSignedMoney(-c.vehicleCosts), color = "warn"})
        table.insert(lines, {label = T("con_netLeased"), value = F.formatMoney(c.net), color = "good"})
        table.insert(lines, {label = T("con_vehicles"), value = tostring(#c.vehicles)})
    end
    table.insert(lines, {label = T("con_timeLeft"), value = FASContracts.formatLeft(c.minutesLeft), color = FASContracts.leftColor(c)})
    addGameDetails(lines, c)
    local actions = {}
    if c.canLease then
        table.insert(actions, {text = T("con_acceptLease"), run = function(_, ctx) return accept(c, true, ctx) end})
    end
    table.insert(actions, {text = T("con_acceptOwn"), run = function(_, ctx) return accept(c, false, ctx) end})
    table.insert(actions, mapAction(c))
    local notes
    if c.canLease then
        notes = T("con_borrowNote", vehicleNames(c, 6))
    else
        notes = T("con_ownNote")
    end
    return {
        title = c.title,
        sub = placeText(c) .. (c.areaHa ~= nil and ("  ·  " .. F.formatArea(c.areaHa)) or ""),
        icon = "contract",
        badge = {text = F.formatMoney(c.reward), color = "accent"},
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function typeFilters(list)
    local names, seen = {}, {}
    for _, c in ipairs(list) do
        if not seen[c.typeName] then
            seen[c.typeName] = c.title
            table.insert(names, c.typeName)
        end
    end
    F.sortBy(names, function(n) return F.lower(seen[n]) end)
    return names, seen
end

local function buildAvailable(ctx)
    local all = FASContracts.getAvailable()
    local state = ctx.state
    local types, titles = typeFilters(all)
    if state.filterType ~= nil and titles[state.filterType] == nil then
        state.filterType = nil
    end
    local rows, byKey = {}, {}
    local best, bestNet, leasable, offered = nil, nil, 0, 0
    for _, c in ipairs(all) do
        offered = offered + c.reward
        if c.canLease then
            leasable = leasable + 1
        end
        if best == nil or c.reward > best.reward then
            best = c
        end
        if bestNet == nil or c.net > bestNet.net then
            bestNet = c
        end
        if state.filterType == nil or state.filterType == c.typeName then
            byKey[c.key] = c
            table.insert(rows, {
                key = c.key,
                icon = "contract",
                cells = {
                    contract = c.title,
                    field = fieldCell(c),
                    area = c.areaHa ~= nil and F.formatArea(c.areaHa, 2) or {text = "-", color = "faint"},
                    reward = {text = F.formatMoney(c.reward), color = "accent"},
                    lease = c.canLease and F.formatMoney(c.vehicleCosts) or {text = "-", color = "faint"},
                    net = {text = F.formatMoney(c.net), color = "good"},
                    left = leftBadge(c),
                },
                sort = {contract = F.lower(c.title), field = c.fieldId or 100000, area = c.areaHa or 0, reward = c.reward,
                        lease = c.canLease and c.vehicleCosts or 0, net = c.net, left = c.minutesLeft or 1e9},
            })
        end
    end
    local active = #FASContracts.getActive()
    local max = maxContracts()
    local full = limitReached(ctx.farmId)
    local filterText = state.filterType ~= nil and titles[state.filterType] or T("ui_all")
    return {
        kpis = {
            {label = T("con_kpiAvailable"), value = tostring(#all), sub = T("con_kpiTypes", #types), icon = "contract"},
            {label = T("con_kpiBest"), value = best ~= nil and F.formatMoney(best.reward) or "-",
             sub = best ~= nil and (best.title .. "  ·  " .. placeText(best)) or T("con_kpiNone"), color = "accent", icon = "coins"},
            {label = T("con_kpiBestNet"), value = bestNet ~= nil and F.formatMoney(bestNet.net) or "-", sub = T("con_kpiBestNetSub"),
             color = "good", icon = "up"},
            {label = T("con_kpiMine"), value = max ~= nil and string.format("%d / %d", active, max) or tostring(active),
             sub = full and T("con_limitReachedShort") or T("con_kpiMineSub"), color = full and "warn" or "info", icon = "work"},
            {label = T("con_kpiLeasable"), value = tostring(leasable), sub = T("con_kpiOffered", F.formatMoney(offered, true)),
             color = "info", icon = "tractor"},
        },
        columns = {
            {key = "contract", title = T("con_colContract")},
            {key = "field", title = T("con_colField"), w = 90},
            {key = "area", title = T("con_colArea"), w = 80, align = "right"},
            {key = "reward", title = T("con_colReward"), w = 110, align = "right"},
            {key = "lease", title = T("con_colLease"), w = 110, align = "right"},
            {key = "net", title = T("con_colNet"), w = 110, align = "right"},
            {key = "left", title = T("con_colLeft"), w = 130, kind = "badge"},
        },
        rows = rows,
        sort = {key = "net", desc = true},
        empty = #all == 0 and T("con_noAvailable") or T("con_noMatch"),
        detail = function(row) return availableDetail(byKey[row.key]) end,
        tabAction = #types > 0 and {text = T("ui_filter", filterText), run = function(c)
            -- all -> each contract type in turn -> all
            local nextType
            if c.state.filterType == nil then
                nextType = types[1]
            else
                for i, name in ipairs(types) do
                    if name == c.state.filterType then
                        nextType = types[i + 1]
                    end
                end
            end
            c.state.filterType = nextType
            return true
        end} or nil,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- active
---------------------------------------------------------------------------------------------------------------------

local function activeDetail(c)
    if c == nil then
        return nil
    end
    local lines = {
        {label = T("con_progress"), value = F.formatPercent(c.progress), color = "good", bar = c.progress, barColor = "good"},
        {label = T("con_reward"), value = F.formatMoney(c.reward), color = "accent"},
    }
    if c.leased then
        table.insert(lines, {label = T("con_leaseCost"), value = F.formatSignedMoney(-c.vehicleCosts), color = "warn"})
    end
    table.insert(lines, {label = T("con_expected"), value = F.formatMoney(c.reward - (c.leased and c.vehicleCosts or 0)), color = "good"})
    table.insert(lines, {label = T("con_timeLeft"), value = FASContracts.formatLeft(c.minutesLeft), color = FASContracts.leftColor(c)})
    table.insert(lines, {label = T("con_state"), value = T("con_state_" .. c.state), color = c.state == "preparing" and "warn" or "good"})
    addGameDetails(lines, c)
    local notes
    if c.leased then
        notes = T("con_leasedNote", vehicleNames(c, 6))
    else
        notes = T("con_ownNote")
    end
    local actions = {mapAction(c)}
    if c.fieldId ~= nil then
        table.insert(actions, {text = T("con_fieldDetails"), run = function(_, ctx) ctx.open("fields", "farmlands", c.fieldId) end})
    end
    return {
        title = c.title,
        sub = placeText(c) .. (c.areaHa ~= nil and ("  ·  " .. F.formatArea(c.areaHa)) or ""),
        icon = "contract",
        badge = leftBadge(c),
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function buildActive(ctx)
    local list = FASContracts.getActive()
    local rows, byKey = {}, {}
    local expected, progressSum, soonest = 0, 0, nil
    for _, c in ipairs(list) do
        byKey[c.key] = c
        local net = c.reward - (c.leased and c.vehicleCosts or 0)
        expected = expected + net
        progressSum = progressSum + c.progress
        if c.minutesLeft ~= nil and (soonest == nil or c.minutesLeft < soonest.minutesLeft) then
            soonest = c
        end
        table.insert(rows, {
            key = c.key,
            icon = "contract",
            cells = {
                contract = c.title,
                field = fieldCell(c),
                progress = {value = c.progress, text = F.formatPercent(c.progress), color = "good"},
                reward = {text = F.formatMoney(net), color = "accent"},
                left = leftBadge(c),
                vehicles = c.leased and {text = T("con_borrowed"), color = "info"} or {text = T("con_ownMachines"), color = "dim"},
            },
            sort = {contract = F.lower(c.title), field = c.fieldId or 100000, progress = c.progress, reward = net,
                    left = c.minutesLeft or 1e9, vehicles = c.leased and 0 or 1},
        })
    end
    local max = maxContracts()
    local avg = #list > 0 and progressSum / #list or 0
    return {
        kpis = {
            {label = T("con_kpiActive"), value = max ~= nil and string.format("%d / %d", #list, max) or tostring(#list),
             sub = T("con_kpiActiveSub"), icon = "contract"},
            {label = T("con_kpiExpected"), value = F.formatMoney(expected), sub = T("con_kpiExpectedSub"), color = "accent", icon = "coins"},
            {label = T("con_kpiProgress"), value = F.formatPercent(avg), sub = T("con_kpiProgressSub"), color = "good", icon = "work",
             progress = avg},
            {label = T("con_kpiDeadline"), value = soonest ~= nil and FASContracts.formatLeft(soonest.minutesLeft) or "-",
             sub = soonest ~= nil and soonest.title or T("con_kpiNone"), color = soonest ~= nil and FASContracts.leftColor(soonest) or "faint",
             icon = "clock"},
        },
        columns = {
            {key = "contract", title = T("con_colContract")},
            {key = "field", title = T("con_colField"), w = 90},
            {key = "progress", title = T("con_colProgress"), w = 170, kind = "bar"},
            {key = "reward", title = T("con_colExpected"), w = 120, align = "right"},
            {key = "left", title = T("con_colLeft"), w = 130, kind = "badge"},
            {key = "vehicles", title = T("con_colVehicles"), w = 140},
        },
        rows = rows,
        sort = {key = "left"},
        empty = T("con_noActive"),
        detail = function(row) return activeDetail(byKey[row.key]) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- finished
---------------------------------------------------------------------------------------------------------------------

local function finishedDetail(c)
    if c == nil then
        return nil
    end
    local lines = {
        {label = T("con_result"), value = FASContracts.resultText(c.result), color = FASContracts.resultColor(c.result)},
        {label = T("con_reward"), value = F.formatMoney(c.reward or 0)},
    }
    if c.leased then
        table.insert(lines, {label = T("con_leaseCost"), value = F.formatSignedMoney(-(c.vehicleCosts or 0)), color = "warn"})
    end
    table.insert(lines, {label = T("con_earned"), value = F.formatMoney(FASContracts.earned(c)), color = "accent"})
    table.insert(lines, {label = T("con_progress"), value = F.formatPercent(c.progress or 0), bar = c.progress or 0, barColor = "good"})
    table.insert(lines, {label = T("con_started"), value = c.started or "-"})
    table.insert(lines, {label = T("con_ended"), value = c.ended or "-"})
    if not c.recorded then
        addGameDetails(lines, c)
    end
    local actions = {}
    if c.fieldId ~= nil then
        table.insert(actions, mapAction(c))
    end
    return {
        title = c.title or "?",
        sub = placeText(c),
        icon = "contract",
        badge = {text = FASContracts.resultText(c.result), color = FASContracts.resultColor(c.result)},
        lines = lines,
        notes = c.recorded and T("con_recordedNote") or T("con_gameNote"),
        actions = actions,
    }
end

local function buildFinished(ctx)
    local list = FASContracts.getFinished()
    local rows, byKey = {}, {}
    local success, failed, earned = 0, 0, 0
    for i, c in ipairs(list) do
        byKey[c.key] = c
        local money = FASContracts.earned(c)
        earned = earned + money
        if c.result == "success" then
            success = success + 1
        elseif c.result == "failed" or c.result == "timedOut" or c.result == "canceled" then
            failed = failed + 1
        end
        table.insert(rows, {
            key = c.key,
            icon = "contract",
            iconColor = FASContracts.resultColor(c.result),
            cells = {
                contract = c.title or "?",
                field = fieldCell(c),
                result = {text = FASContracts.resultText(c.result), color = FASContracts.resultColor(c.result)},
                earned = {text = F.formatMoney(money), color = money > 0 and "accent" or "faint"},
                ended = c.ended or "-",
                source = c.recorded and {text = T("con_sourceLog"), color = "dim"} or {text = T("con_sourceGame"), color = "info"},
            },
            sort = {contract = F.lower(c.title), field = c.fieldId or 100000, result = c.result or "", earned = money, ended = c.endedSeq or i,
                    source = c.recorded and 1 or 0},
        })
    end
    return {
        kpis = {
            {label = T("con_kpiFinished"), value = tostring(#list), sub = T("con_kpiFinishedSub"), icon = "contract"},
            {label = T("con_kpiSuccess"), value = tostring(success), sub = T("con_kpiOf", #list), color = "good", icon = "check",
             progress = #list > 0 and success / #list or 0},
            {label = T("con_kpiFailed"), value = tostring(failed), sub = T("con_kpiFailedSub"), color = failed > 0 and "bad" or "good",
             icon = "cross"},
            {label = T("con_kpiEarned"), value = F.formatMoney(earned), sub = T("con_kpiEarnedSub"), color = "accent", icon = "coins"},
        },
        columns = {
            {key = "contract", title = T("con_colContract")},
            {key = "field", title = T("con_colField"), w = 90},
            {key = "result", title = T("con_colResult"), w = 150, kind = "badge"},
            {key = "earned", title = T("con_colEarned"), w = 120, align = "right"},
            {key = "ended", title = T("con_colEnded"), w = 200},
            {key = "source", title = T("con_colSource"), w = 110},
        },
        rows = rows,
        sort = {key = "ended", desc = true},
        empty = T("con_noFinished"),
        detail = function(row) return finishedDetail(byKey[row.key]) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- profit
---------------------------------------------------------------------------------------------------------------------

local function typeDetail(s)
    if s == nil then
        return nil
    end
    local lines = {
        {label = T("con_colCount"), value = tostring(s.count)},
        {label = T("con_colSuccess"), value = string.format("%d / %d", s.success, s.count), color = "good"},
        {label = T("con_colTotal"), value = F.formatMoney(s.total), color = "accent"},
        {label = T("con_colAverage"), value = F.formatMoney(s.average)},
        {label = T("con_lastContracts"), value = "", header = true},
    }
    local bars = {}
    for i = #s.contracts, 1, -1 do
        local c = s.contracts[i]
        local money = FASContracts.earned(c)
        if #lines < 13 then
            table.insert(lines, {label = placeText(c), value = F.formatMoney(money), color = FASContracts.resultColor(c.result)})
        end
        if #bars < 12 then
            table.insert(bars, 1, {value = money, label = c.fieldName ~= nil and tostring(c.fieldName) or "", color = FASContracts.resultColor(c.result)})
        end
    end
    return {
        title = s.title,
        sub = T("con_kpiOf", s.count),
        icon = "contract",
        badge = {text = F.formatMoney(s.total), color = "accent"},
        lines = lines,
        chart = {title = T("con_chartType"), bars = bars},
    }
end

local function buildProfit(ctx)
    local stats = FASContracts.getStats()
    local state = ctx.state
    state.mode = state.mode or 1
    local mode = PROFIT_MODES[state.mode] or "types"
    local total, count, success, bestType = 0, 0, 0, nil
    for _, s in ipairs(stats) do
        total = total + s.total
        count = count + s.count
        success = success + s.success
        if bestType == nil or s.average > bestType.average then
            bestType = s
        end
    end
    local view = {
        kpis = {
            {label = T("con_kpiEarned"), value = F.formatMoney(total), sub = T("con_kpiEarnedSub"), color = "accent", icon = "coins"},
            {label = T("con_kpiFinished"), value = tostring(count), sub = T("con_kpiTypes", #stats), icon = "contract"},
            {label = T("con_kpiAverage"), value = F.formatMoney(success > 0 and total / success or 0), sub = T("con_kpiAverageSub"),
             color = "info", icon = "up"},
            {label = T("con_kpiBestType"), value = bestType ~= nil and bestType.title or "-",
             sub = bestType ~= nil and T("con_kpiBestTypeSub", F.formatMoney(bestType.average)) or T("con_kpiNone"), color = "good",
             icon = "star"},
        },
        empty = T("con_noFinished"),
        tabAction = {text = T("con_profitView", T("con_profitMode_" .. mode)), run = function(c)
            c.state.mode = (c.state.mode or 1) % #PROFIT_MODES + 1
            return true
        end},
    }
    if mode == "chart" then
        -- every finished contract, oldest left (the last 24)
        local bars = {}
        local finished = FASContracts.getFinished()
        for i = math.max(1, #finished - 23), #finished do
            local c = finished[i]
            local money = FASContracts.earned(c)
            table.insert(bars, {value = money, label = c.fieldName ~= nil and tostring(c.fieldName) or "#" .. i, text = shortMoney(money),
                                color = FASContracts.resultColor(c.result)})
        end
        view.main = "chart"
        view.rows = {}
        view.columns = {}
        view.chart = {title = T("con_chartTitle"), legend = T("con_chartLegend"), bars = bars,
                      format = function(v) return shortMoney(v) end}
        view.summary = {title = T("con_chartTitle"), icon = "contract", lines = {
            {label = T("con_kpiEarned"), value = F.formatMoney(total), color = "accent"},
            {label = T("con_kpiFinished"), value = tostring(count)},
            {label = T("con_kpiSuccess"), value = string.format("%d / %d", success, count), color = "good"},
        }, notes = T("con_chartNote")}
        return view
    end
    local rows, byKey = {}, {}
    for _, s in ipairs(stats) do
        local key = "type_" .. tostring(s.typeName)
        byKey[key] = s
        table.insert(rows, {
            key = key,
            icon = "contract",
            cells = {
                type = s.title,
                count = tostring(s.count),
                success = string.format("%d / %d", s.success, s.count),
                total = {text = F.formatMoney(s.total), color = "accent"},
                average = F.formatMoney(s.average),
                share = {value = total > 0 and F.clamp(s.total / total, 0, 1) or 0,
                         text = F.formatPercent(total > 0 and F.clamp(s.total / total, 0, 1) or 0), color = "accent"},
            },
            sort = {type = F.lower(s.title), count = s.count, success = s.count > 0 and s.success / s.count or 0, total = s.total,
                    average = s.average, share = s.total},
        })
    end
    view.columns = {
        {key = "type", title = T("con_colType")},
        {key = "count", title = T("con_colCount"), w = 90, align = "right"},
        {key = "success", title = T("con_colSuccess"), w = 110, align = "right"},
        {key = "total", title = T("con_colTotal"), w = 130, align = "right"},
        {key = "average", title = T("con_colAverage"), w = 130, align = "right"},
        {key = "share", title = T("con_colShare"), w = 160, kind = "bar"},
    }
    view.rows = rows
    view.sort = {key = "total", desc = true}
    view.detail = function(row) return typeDetail(byKey[row.key]) end
    return view
end

FarmAssist.registerModule({
    id = "contracts",
    tabs = {
        {id = "available", build = buildAvailable},
        {id = "active", build = buildActive},
        {id = "finished", build = buildFinished},
        {id = "profit", build = buildProfit},
    },
})
