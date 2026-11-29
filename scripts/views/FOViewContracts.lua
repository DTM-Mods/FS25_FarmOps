-- FOViewContracts: the Contracts module.
--   available  contracts the farm can take: type, field, reward, cost of the borrowed vehicles, net, time left;
--              accept one through the game's own mission start event (with or without borrowed vehicles); details
--              say whether the farm's own machines can do it, which ones, how long it takes and what it leaves per hour
--   ranking    the contracts on offer by expected profit per hour (own machines: reward - fuel - helper wage; borrowed:
--              reward - borrowing - helper wage; divided by the estimated hours); Extra 2: count the helper wage or not
--   active     the farm's running contracts: progress, reward, time left; details with what the game shows
--   finished   finished / failed contracts the game still knows, plus the ones this PC saw end this session
--   profit     finished contracts per contract type: count, earned, average (or each contract as a chart)
--   admin      the contract board for everybody to read: next new contract (server), contracts per farm, totals per
--              contract type; admins can allow more or fewer contracts per farm and ask for a new contract now
-- Data: FOContracts (scripts/data/FOContracts.lua), FOFleet (job matcher), FOFields (field names).
-- Game functions used here (besides FOContracts'):
--   MissionStartEvent.new(mission, farmId, spawnVehicles) sent with g_client:getServerConnection():sendEvent
--       not in the stripped game source; the call the game's contract screen makes, as used by FS25_BetterContracts
--       (scripts/options.lua:277, missionVehicles.lua:790); the server checks the permission and the farm's limit
--       (MissionManager:startMission, MissionManager.lua:444-488)                                        unverified
--   g_currentMission:getHasPlayerPermission("manageContracts")    name from FS25_BetterContracts missionVehicles.lua:587
--   MissionManager.MAX_MISSIONS_PER_FARM                          MissionManager.lua:589                  verified
--   mission:isSpawnSpaceAvailable() before borrowing vehicles     AbstractMission.lua:971                 verified

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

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
    return {text = FOContracts.formatLeft(c.minutesLeft), color = FOContracts.leftColor(c)}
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
    local details = FOContracts.gameDetails(c)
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
-- Job matcher lines: can the farm's own machines do it, how long, what does it leave per hour
---------------------------------------------------------------------------------------------------------------------

local function perHourText(v)
    if v == nil then
        return "-"
    end
    return T("con_moneyPerHour", F.formatMoney(v))
end

-- adds the estimate to a contract's detail lines (up to 12, the game's details get the rest); returns the estimate
local function addEstimateLines(lines, c)
    local est = FOContracts.estimate(c)
    if est == nil then
        return nil
    end
    local function add(label, value, color, header)
        if #lines < 12 then
            table.insert(lines, {label = label, value = value, color = color, header = header})
        end
    end
    local own = est.own
    local problem, color = FOFleet.setProblem(own)
    add(T("con_withOwn"), "", nil, true)
    if own.ok then
        add(T("con_ownSet"), own.names, color)
        add(T("con_ownTime"), (own.hours ~= nil and F.formatHours(own.hours) or "-") .. "  ·  " .. problem, color)
        add(T("con_ownCosts"), F.formatMoney(est.ownCost or 0) .. "  ·  " .. F.formatVolume(own.fuelLiters or 0), "warn")
        add(T("con_perHourOwn"), perHourText(est.ownPerHour), "good")
    else
        add(T("con_ownSet"), problem, "bad")
    end
    if est.borrowPerHour ~= nil then
        add(T("con_perHourBorrow"), perHourText(est.borrowPerHour) .. "  ·  " .. F.formatHours(est.borrowHours or 0), "info")
    end
    return est
end

-- "4.0 m at 12 km/h, 80 % of the time working: 3.8 ha/h. Helper wage counted."
local function estimateNote(est)
    local own = est.own
    local parts = {}
    if own ~= nil and own.ok then
        table.insert(parts, T("con_estimateNote", string.format("%.1f", own.width or 0), math.floor((own.speed or 0) + 0.5),
            F.formatPercent(FOFleet.efficiency()), F.formatNumber(own.rate or 0, 1)))
    end
    table.insert(parts, est.helper and T("con_wageCounted") or T("con_wageNotCounted"))
    return table.concat(parts, " ")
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
    table.insert(lines, {label = T("con_timeLeft"), value = FOContracts.formatLeft(c.minutesLeft), color = FOContracts.leftColor(c)})
    local est = addEstimateLines(lines, c)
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
    if est ~= nil and est.own ~= nil and est.own.ok then
        notes = notes .. "\n" .. estimateNote(est)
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
    local all = FOContracts.getAvailable()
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
    local active = #FOContracts.getActive()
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
    table.insert(lines, {label = T("con_timeLeft"), value = FOContracts.formatLeft(c.minutesLeft), color = FOContracts.leftColor(c)})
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
    local list = FOContracts.getActive()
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
            {label = T("con_kpiDeadline"), value = soonest ~= nil and FOContracts.formatLeft(soonest.minutesLeft) or "-",
             sub = soonest ~= nil and soonest.title or T("con_kpiNone"), color = soonest ~= nil and FOContracts.leftColor(soonest) or "faint",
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
        {label = T("con_result"), value = FOContracts.resultText(c.result), color = FOContracts.resultColor(c.result)},
        {label = T("con_reward"), value = F.formatMoney(c.reward or 0)},
    }
    if c.leased then
        table.insert(lines, {label = T("con_leaseCost"), value = F.formatSignedMoney(-(c.vehicleCosts or 0)), color = "warn"})
    end
    table.insert(lines, {label = T("con_earned"), value = F.formatMoney(FOContracts.earned(c)), color = "accent"})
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
        badge = {text = FOContracts.resultText(c.result), color = FOContracts.resultColor(c.result)},
        lines = lines,
        notes = c.recorded and T("con_recordedNote") or T("con_gameNote"),
        actions = actions,
    }
end

local function buildFinished(ctx)
    local list = FOContracts.getFinished()
    local rows, byKey = {}, {}
    local success, failed, earned = 0, 0, 0
    for i, c in ipairs(list) do
        byKey[c.key] = c
        local money = FOContracts.earned(c)
        earned = earned + money
        if c.result == "success" then
            success = success + 1
        elseif c.result == "failed" or c.result == "timedOut" or c.result == "canceled" then
            failed = failed + 1
        end
        table.insert(rows, {
            key = c.key,
            icon = "contract",
            iconColor = FOContracts.resultColor(c.result),
            cells = {
                contract = c.title or "?",
                field = fieldCell(c),
                result = {text = FOContracts.resultText(c.result), color = FOContracts.resultColor(c.result)},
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
        local money = FOContracts.earned(c)
        if #lines < 13 then
            table.insert(lines, {label = placeText(c), value = F.formatMoney(money), color = FOContracts.resultColor(c.result)})
        end
        if #bars < 12 then
            table.insert(bars, 1, {value = money, label = c.fieldName ~= nil and tostring(c.fieldName) or "", color = FOContracts.resultColor(c.result)})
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
    local stats = FOContracts.getStats()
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
        local finished = FOContracts.getFinished()
        for i = math.max(1, #finished - 23), #finished do
            local c = finished[i]
            local money = FOContracts.earned(c)
            table.insert(bars, {value = money, label = c.fieldName ~= nil and tostring(c.fieldName) or "#" .. i, text = shortMoney(money),
                                color = FOContracts.resultColor(c.result)})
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

---------------------------------------------------------------------------------------------------------------------
-- ranking: the contracts on offer by expected profit per hour with own (or borrowed) machines
---------------------------------------------------------------------------------------------------------------------

local function wayBadge(est)
    if est == nil then
        return {text = T("con_way_none"), color = "faint"}, 4
    elseif est.best == "own" then
        if est.own.free and not est.own.weak then
            return {text = T("con_way_own"), color = "good"}, 1
        end
        return {text = T("con_way_ownBusy"), color = "warn"}, 3
    elseif est.best == "borrow" then
        return {text = T("con_way_borrow"), color = "info"}, 2
    end
    return {text = T("con_way_none"), color = "faint"}, 4
end

local function rankDetail(r)
    if r == nil then
        return nil
    end
    local c, est = r.contract, r.est
    local lines = {
        {label = T("con_reward"), value = F.formatMoney(c.reward), color = "accent"},
        {label = T("con_timeLeft"), value = FOContracts.formatLeft(c.minutesLeft), color = FOContracts.leftColor(c)},
    }
    local notes = T("con_noEstimate")
    if est ~= nil then
        local own = est.own
        local problem, color = FOFleet.setProblem(own)
        table.insert(lines, {label = T("con_withOwn"), value = "", header = true})
        table.insert(lines, {label = T("con_ownSet"), value = own.ok and own.names or problem, color = own.ok and color or "bad"})
        if own.ok then
            table.insert(lines, {label = T("con_ownTime"), value = F.formatHours(own.hours or 0) .. "  ·  " .. problem, color = color})
            table.insert(lines, {label = T("con_fuel"), value = F.formatVolume(own.fuelLiters or 0) .. "  ·  " .. F.formatMoney(own.fuelCost or 0)})
            if est.helper then
                table.insert(lines, {label = T("con_wage"), value = F.formatMoney(own.wage or 0)})
            end
            table.insert(lines, {label = T("con_profitOwn"), value = F.formatMoney(est.ownProfit or 0) .. "  ·  " .. perHourText(est.ownPerHour),
                                 color = "good"})
        end
        if c.canLease then
            table.insert(lines, {label = T("con_withBorrowed"), value = "", header = true})
            table.insert(lines, {label = T("con_leaseCost"), value = F.formatSignedMoney(-(c.vehicleCosts or 0)), color = "warn"})
            table.insert(lines, {label = T("con_ownTime"), value = est.borrowHours ~= nil and F.formatHours(est.borrowHours) or "-"})
            table.insert(lines, {label = T("con_profitBorrow"), value = F.formatMoney(est.borrowProfit or 0) .. "  ·  "
                .. perHourText(est.borrowPerHour), color = "info"})
        end
        notes = (own.ok and (estimateNote(est) .. "\n") or "") .. T("con_rankNote")
    end
    while #lines > 13 do
        table.remove(lines)
    end
    local actions = {}
    if c.canLease then
        table.insert(actions, {text = T("con_acceptLease"), run = function(_, ctx) return accept(c, true, ctx) end})
    end
    table.insert(actions, {text = T("con_acceptOwn"), run = function(_, ctx) return accept(c, false, ctx) end})
    table.insert(actions, mapAction(c))
    local badge = wayBadge(est)
    return {
        title = c.title,
        sub = placeText(c) .. (c.areaHa ~= nil and ("  ·  " .. F.formatArea(c.areaHa)) or ""),
        icon = "contract",
        badge = badge,
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function buildRanking(ctx)
    local list = FOContracts.getRanking()
    local rows, byKey = {}, {}
    local best, doable, sumPerHour, counted = nil, 0, 0, 0
    for _, r in ipairs(list) do
        local c, est = r.contract, r.est
        byKey[c.key] = r
        local badge, order = wayBadge(est)
        if est ~= nil and est.perHour ~= nil then
            if best == nil or est.perHour > best.est.perHour then
                best = r
            end
            sumPerHour = sumPerHour + est.perHour
            counted = counted + 1
        end
        if est ~= nil and est.own.ok and est.own.free and not est.own.weak then
            doable = doable + 1
        end
        table.insert(rows, {
            key = c.key,
            icon = "contract",
            iconColor = badge.color,
            cells = {
                contract = c.title,
                field = fieldCell(c),
                way = badge,
                hours = (est ~= nil and est.hours ~= nil) and F.formatHours(est.hours) or {text = "-", color = "faint"},
                profit = (est ~= nil and est.profit ~= nil) and F.formatMoney(est.profit) or {text = "-", color = "faint"},
                perHour = (est ~= nil and est.perHour ~= nil) and {text = perHourText(est.perHour), color = est.perHour > 0 and "accent" or "bad"}
                    or {text = "-", color = "faint"},
                left = leftBadge(c),
            },
            sort = {contract = F.lower(c.title), field = c.fieldId or 100000, way = order, hours = est ~= nil and est.hours or 1e9,
                    profit = est ~= nil and est.profit or -1e9, perHour = est ~= nil and est.perHour or -1e9, left = c.minutesLeft or 1e9},
        })
    end
    local helper = FOSettings.get("conRankHelper") ~= false
    return {
        kpis = {
            {label = T("con_kpiBestHour"), value = best ~= nil and perHourText(best.est.perHour) or "-",
             sub = best ~= nil and (best.contract.title .. "  ·  " .. placeText(best.contract)) or T("con_kpiNone"), color = "accent", icon = "star"},
            {label = T("con_kpiDoable"), value = string.format("%d / %d", doable, #list), sub = T("con_kpiDoableSub"),
             color = doable > 0 and "good" or "warn", icon = "tractor", progress = #list > 0 and doable / #list or 0},
            {label = T("con_kpiAvgHour"), value = counted > 0 and perHourText(sumPerHour / counted) or "-", sub = T("con_kpiAvgHourSub"),
             color = "info", icon = "coins"},
            {label = T("con_kpiWage"), value = helper and T("con_moneyPerHour", F.formatMoney(FOFleet.helperWagePerHour())) or T("ui_off"),
             sub = helper and T("con_wageCounted") or T("con_wageNotCounted"), color = helper and "violet" or "faint", icon = "user"},
        },
        columns = {
            {key = "contract", title = T("con_colContract")},
            {key = "field", title = T("con_colField"), w = 70},
            {key = "way", title = T("con_colWay"), w = 150, kind = "badge"},
            {key = "hours", title = T("con_colHours"), w = 80, align = "right"},
            {key = "profit", title = T("con_colProfit"), w = 110, align = "right"},
            {key = "perHour", title = T("con_colPerHour"), w = 120, align = "right"},
            {key = "left", title = T("con_colLeft"), w = 120, kind = "badge"},
        },
        rows = rows,
        sort = {key = "perHour", desc = true},
        empty = T("con_noAvailable"),
        detail = function(row) return rankDetail(byKey[row.key]) end,
        tabAction = {text = helper and T("con_rankWageOn") or T("con_rankWageOff"), run = function(c)
            FOSettings.set("conRankHelper", not (FOSettings.get("conRankHelper") ~= false))
            FOData.invalidate("contracts.ranking")
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- admin: the contract board (read-only for everybody; admins can change the per-farm limit and ask for a contract)
---------------------------------------------------------------------------------------------------------------------

local function nextText(info)
    if not info.isServer then
        return "-", T("con_serverOnly")
    end
    if info.maxMissions ~= nil and info.offered >= info.maxMissions then
        return T("con_boardFull"), T("con_boardFullSub", info.maxMissions)
    elseif info.generating then
        return T("con_generating"), T("con_generatingSub")
    elseif info.timer ~= nil then
        local minutes = math.max(0, info.timer / 60000)
        local interval = info.interval ~= nil and T("con_everyMinutes", math.floor(info.interval / 60000 + 0.5)) or ""
        return FOContracts.formatLeft(minutes), interval
    end
    return "-", ""
end

local function changeLimit(info, delta, ctx)
    if not info.isAdmin then
        ctx.toast(T("con_adminOnly"), "bad")
        return false
    end
    local current = info.limit or info.gameLimit or 1
    local target = F.clamp(current + delta, 1, FOContracts.MAX_LIMIT)
    if target == current then
        ctx.toast(T("con_limitBound"), "warn")
        return false
    end
    ctx.confirm(T("con_confirmLimit", target, current), function()
        local value = target == info.gameLimit and 0 or target
        if FOContracts.setRules({limit = value}) then
            ctx.toast(T("con_limitSent", target), "good")
        else
            ctx.toast(T("ui_notAllowed"), "bad")
        end
        return true
    end)
    return false
end

local function resetLimit(info, ctx)
    if not info.isAdmin then
        ctx.toast(T("con_adminOnly"), "bad")
        return false
    end
    ctx.confirm(T("con_confirmReset", info.gameLimit or 0), function()
        if FOContracts.setRules({limit = 0}) then
            ctx.toast(T("con_limitSent", info.gameLimit or 0), "good")
        end
        return true
    end)
    return false
end

local function generateNow(info, ctx)
    if not info.isAdmin then
        ctx.toast(T("con_adminOnly"), "bad")
        return false
    end
    if info.maxMissions ~= nil and info.offered >= info.maxMissions then
        ctx.toast(T("con_boardFull"), "warn")
        return false
    end
    ctx.confirm(T("con_confirmGenerate"), function()
        if FOContracts.setRules({generate = true}) then
            ctx.toast(T("con_generateSent"), "good")
        else
            ctx.toast(T("ui_notAllowed"), "bad")
        end
        return true
    end)
    return false
end

local function adminActions(info)
    if not info.isAdmin then
        return {}
    end
    local current = info.limit or 1
    return {
        {text = T("con_limitMore"), enabled = current < FOContracts.MAX_LIMIT, run = function(_, c) return changeLimit(info, 1, c) end},
        {text = T("con_limitLess"), enabled = current > 1, run = function(_, c) return changeLimit(info, -1, c) end},
        {text = T("con_generateNow"), enabled = info.maxMissions == nil or info.offered < info.maxMissions,
         run = function(_, c) return generateNow(info, c) end},
    }
end

local function ruleLines(info, lines)
    local nextValue = nextText(info)
    table.insert(lines, {label = T("con_rules"), value = "", header = true})
    table.insert(lines, {label = T("con_kpiLimit"), value = tostring(info.limit or "-")
        .. (info.custom ~= nil and ("  ·  " .. T("con_limitCustom", tostring(info.gameLimit or "-"))) or ""), color = "accent"})
    table.insert(lines, {label = T("con_kpiNext"), value = nextValue})
    table.insert(lines, {label = T("con_kpiBoard"), value = info.maxMissions ~= nil and string.format("%d / %d", info.offered, info.maxMissions)
        or tostring(info.offered)})
end

local function adminTypeDetail(t, info)
    if t == nil then
        return nil
    end
    local lines = {
        {label = T("con_colOffered"), value = tostring(t.offered), color = "accent"},
        {label = T("con_colRunning"), value = T("con_runningMine", t.running, t.mine)},
        {label = T("con_colFinished"), value = string.format("%d / %d", t.done, t.finished), color = "good"},
        {label = T("con_colEarned"), value = F.formatMoney(t.earned)},
    }
    if t.offered > 0 then
        table.insert(lines, {label = T("con_avgReward"), value = F.formatMoney(t.reward / t.offered)})
    end
    if t.maxInstances ~= nil then
        table.insert(lines, {label = T("con_colSlots"), value = string.format("%d / %d", t.instances or 0, t.maxInstances)})
    end
    ruleLines(info, lines)
    return {
        title = t.title,
        sub = tostring(t.name),
        icon = "contract",
        badge = {text = tostring(t.offered), color = t.offered > 0 and "accent" or "faint"},
        lines = lines,
        notes = info.isAdmin and T("con_adminNote") or T("con_adminReadOnly"),
        actions = adminActions(info),
    }
end

local function buildAdmin(ctx)
    local info = FOContracts.getAdminInfo()
    local rows, byKey = {}, {}
    for _, t in ipairs(info.types) do
        byKey[t.key] = t
        local slots = t.maxInstances ~= nil and string.format("%d / %d", t.instances or 0, t.maxInstances) or "-"
        table.insert(rows, {
            key = t.key,
            icon = "contract",
            iconColor = t.offered > 0 and "accent" or "faint",
            dim = t.offered == 0 and t.running == 0 and t.finished == 0,
            cells = {
                type = t.title,
                offered = {text = tostring(t.offered), color = t.offered > 0 and "accent" or "faint"},
                running = tostring(t.running),
                mine = {text = tostring(t.mine), color = t.mine > 0 and "good" or "faint"},
                finished = t.finished > 0 and string.format("%d / %d", t.done, t.finished) or {text = "-", color = "faint"},
                earned = t.earned ~= 0 and F.formatMoney(t.earned) or {text = "-", color = "faint"},
                slots = slots,
            },
            sort = {type = F.lower(t.title), offered = t.offered, running = t.running, mine = t.mine, finished = t.finished,
                    earned = t.earned, slots = t.instances or 0},
        })
    end
    local nextValue, nextSub = nextText(info)
    local summaryLines = {}
    ruleLines(info, summaryLines)
    table.insert(summaryLines, {label = T("con_kpiNewSeen"), value = info.lastNew or "-"})
    return {
        kpis = {
            {label = T("con_kpiBoard"), value = info.maxMissions ~= nil and string.format("%d / %d", info.offered, info.maxMissions)
                or tostring(info.offered), sub = T("con_kpiBoardSub", info.total), icon = "contract",
             progress = info.maxMissions ~= nil and info.maxMissions > 0 and F.clamp(info.offered / info.maxMissions, 0, 1) or nil},
            {label = T("con_kpiNext"), value = nextValue, sub = nextSub, color = info.isServer and "info" or "faint", icon = "clock"},
            {label = T("con_kpiLimit"), value = tostring(info.limit or "-"),
             sub = info.custom ~= nil and T("con_limitCustom", tostring(info.gameLimit or "-")) or T("con_limitGame"),
             color = info.custom ~= nil and "warn" or "good", icon = "lock"},
            {label = T("con_kpiRunningAll"), value = tostring(info.running), sub = T("con_kpiRunningAllSub", info.mine), color = "good",
             icon = "work"},
            {label = T("con_kpiNewSeen"), value = info.lastNew ~= nil and tostring(info.newCount) or "-",
             sub = info.lastNew ~= nil and T("con_kpiNewSeenSub", info.lastNew) or T("con_kpiNewSeenNone"), icon = "plus"},
        },
        columns = {
            {key = "type", title = T("con_colType")},
            {key = "offered", title = T("con_colOffered"), w = 90, align = "right"},
            {key = "running", title = T("con_colRunning"), w = 90, align = "right"},
            {key = "mine", title = T("con_colMine"), w = 90, align = "right"},
            {key = "finished", title = T("con_colFinished"), w = 100, align = "right"},
            {key = "earned", title = T("con_colEarned"), w = 120, align = "right"},
            {key = "slots", title = T("con_colSlots"), w = 100, align = "right"},
        },
        rows = rows,
        sort = {key = "offered", desc = true},
        empty = T("con_noTypes"),
        detail = function(row) return adminTypeDetail(byKey[row.key], info) end,
        summary = {title = T("tab_contracts_admin"), icon = "lock", lines = summaryLines,
                   notes = info.isAdmin and T("con_adminNote") or T("con_adminReadOnly"), actions = adminActions(info)},
        tabAction = (info.isAdmin and info.custom ~= nil) and {text = T("con_limitReset", tostring(info.gameLimit or "-")), run = function(c)
            return resetLimit(info, c)
        end} or nil,
    }
end

FarmOps.registerModule({
    id = "contracts",
    tabs = {
        {id = "available", build = buildAvailable},
        {id = "ranking", build = buildRanking},
        {id = "active", build = buildActive},
        {id = "finished", build = buildFinished},
        {id = "profit", build = buildProfit},
        {id = "admin", build = buildAdmin},
    },
})
