-- FASViewMachines: the Machines module.
--   fleet      every own machine: shop picture, name, category, damage, fuel, operating hours, value, what it is doing
--   attention  machines that need something now (damage over 30 %, fuel under 15 %, very dirty) and why
--   service    repair and repaint prices; repair / repaint through the game's own events after a Yes and a money check
--   helpers    the farm's running AI helpers: helper, machine, job; stop one the way the game's helper button does
--   costs      daily upkeep, leasing, value and age per machine, or the totals per category (Extra 2 switches)
-- Data: FASFleet (scripts/data/FASFleet.lua).
-- Game functions used here (line numbers of the stripped FS25 game source, gs/dataS/scripts/...):
--   WearableRepairEvent.new(vehicle, atSellingPoint)                vehicles/specializations/events/WearableRepairEvent.lua:21
--   WearableRepaintEvent.new(vehicle)                               .../events/WearableRepaintEvent.lua:21          verified
--     (the server runs vehicle:repairVehicle() / repaintVehicle() and books the price: Wearable.lua:74-75, 415-418)
--   g_client:getServerConnection():sendEvent(event)                 e.g. AIJobVehicle.lua:434                      verified
--   vehicle:stopCurrentAIJob(AIMessageSuccessStoppedByUser.new())   AIJobVehicle.lua:54, 430 (the helper button)   verified
--   g_currentMission.aiSystem:stopJob(job, message) (fallback; a client sends AIJobStopEvent)  ai/AISystem.lua:570-579
--   g_currentMission:getHasPlayerPermission("hireAssistant")        AIJobVehicle.lua:244                           verified
--   g_currentMission.aiSystem:getAILimitedReached()                 ai/AISystem.lua:644                            verified
--   g_localPlayer:requestToEnterVehicle(vehicle) (any distance)     Enterable.lua:1434, VehicleSystem.lua:810      verified

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local FILTERS = {"all", "motorized", "implements", "working", "leased"}
local COST_MODES = {"machines", "categories"}
local STATUS_ORDER = {helper = 1, inUse = 2, attached = 3, leased = 4, idle = 5}

local function machineIcon(e)
    if e.image ~= nil and e.image ~= "" then
        return {file = e.image, cell = "tractor"}
    end
    return "tractor"
end

local function levelBar(value, invert)
    if value == nil then
        return {value = 0, text = "-", color = "faint"}
    end
    return {value = value, text = F.formatPercent(value), color = FASFleet.levelRole(value, invert)}
end

local function statusBadge(e)
    return {text = FASFleet.statusText(e), color = FASFleet.statusColor(e)}
end

local function hoursText(e)
    if (e.hours or 0) < 0.02 then
        return "-"
    end
    return F.formatHours(e.hours)
end

local function ageText(months)
    months = math.floor(months or 0)
    if months >= 12 then
        return T("mach_ageYears", math.floor(months / 12), months % 12)
    end
    return T("mach_ageMonths", months)
end

local function valueCell(e)
    if e.isLeased then
        return {text = T("mach_status_leased"), color = "accent"}
    end
    return F.formatMoney(e.value)
end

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

---------------------------------------------------------------------------------------------------------------------
-- Actions (only through the game's own events, after the player said yes)
---------------------------------------------------------------------------------------------------------------------

local function repairPrice(e)
    local v = e.vehicle
    return v ~= nil and v.getRepairPrice ~= nil and (v:getRepairPrice() or 0) or 0
end

local function repaintPrice(e)
    local v = e.vehicle
    return v ~= nil and v.getRepaintPrice ~= nil and (v:getRepaintPrice() or 0) or 0
end

-- repairs and repaints happen at a workshop or the dealer, as in the game (Settings > Data can allow anywhere)
local function serviceAllowed(e, ctx)
    if FASFleet.canService(e.vehicle) then
        return true
    end
    ctx.toast(T("mach_needWorkshop", e.name), "warn")
    return false
end

local function serviceCell(e)
    local ok, workshop = FASFleet.canService(e.vehicle)
    if workshop ~= nil then
        return {text = T("mach_atWorkshop"), color = "good"}
    elseif ok then
        return {text = T("mach_anywhere"), color = "info"}
    end
    return {text = T("mach_notAtWorkshop"), color = "faint"}
end

local function repair(e, ctx)
    local v = e.vehicle
    if WearableRepairEvent == nil or v == nil or v.repairVehicle == nil or g_client == nil then
        ctx.toast(T("mach_unavailable"), "bad")
        return false
    end
    if not serviceAllowed(e, ctx) then
        return false
    end
    local price = repairPrice(e)
    if price < 1 then
        ctx.toast(T("mach_nothingToRepair"), "info")
        return false
    end
    if F.getBalance() < price then
        ctx.toast(T("mach_noMoney", F.formatMoney(price)), "bad")
        return false
    end
    ctx.confirm(T("mach_confirmRepair", e.name, F.formatMoney(price)), function()
        if sendToServer(WearableRepairEvent.new(v, true)) then
            ctx.toast(T("mach_repairSent", e.name), "good")
        end
        return true
    end)
    return false
end

local function repaint(e, ctx)
    local v = e.vehicle
    if WearableRepaintEvent == nil or v == nil or v.repaintVehicle == nil or g_client == nil then
        ctx.toast(T("mach_unavailable"), "bad")
        return false
    end
    if not serviceAllowed(e, ctx) then
        return false
    end
    local price = repaintPrice(e)
    if price < 1 then
        ctx.toast(T("mach_nothingToRepaint"), "info")
        return false
    end
    if F.getBalance() < price then
        ctx.toast(T("mach_noMoney", F.formatMoney(price)), "bad")
        return false
    end
    ctx.confirm(T("mach_confirmRepaint", e.name, F.formatMoney(price)), function()
        if sendToServer(WearableRepaintEvent.new(v)) then
            ctx.toast(T("mach_repaintSent", e.name), "good")
        end
        return true
    end)
    return false
end

local function repairAll(ctx)
    local list, total, away = {}, 0, 0
    for _, e in ipairs(FASFleet.getAll()) do
        local price = repairPrice(e)
        if price >= 1 and e.vehicle.repairVehicle ~= nil then
            if FASFleet.canService(e.vehicle) then
                table.insert(list, e)
                total = total + price
            else
                away = away + 1
            end
        end
    end
    if #list == 0 then
        ctx.toast(away > 0 and T("mach_noneAtWorkshop", away) or T("mach_nothingToRepair"), away > 0 and "warn" or "info")
        return false
    end
    if WearableRepairEvent == nil or g_client == nil then
        ctx.toast(T("mach_unavailable"), "bad")
        return false
    end
    if F.getBalance() < total then
        ctx.toast(T("mach_noMoney", F.formatMoney(total)), "bad")
        return false
    end
    ctx.confirm(T("mach_confirmRepairAll", #list, F.formatMoney(total)), function()
        for _, e in ipairs(list) do
            sendToServer(WearableRepairEvent.new(e.vehicle, true))
        end
        ctx.toast(T("mach_repairAllSent", #list), "good")
        return true
    end)
    return false
end

-- the machine to sit in: the tractor an implement hangs on
local function enterTarget(e)
    local target = e.rootVehicle or e.vehicle
    if target == nil or target.spec_enterable == nil then
        return nil
    end
    return target
end

local function enter(e, ctx)
    local target = enterTarget(e)
    if target == nil or g_localPlayer == nil or g_localPlayer.requestToEnterVehicle == nil then
        ctx.toast(T("mach_unavailable"), "bad")
        return false
    end
    local own = g_localPlayer.getCurrentVehicle ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if target.getIsControlled ~= nil and target:getIsControlled() and own ~= target then
        ctx.toast(T("mach_enterTaken"), "warn")
        return false
    end
    if ctx.screen ~= nil and ctx.screen.close ~= nil then
        ctx.screen:close()
    end
    g_localPlayer:requestToEnterVehicle(target)
    return false
end

local function stopHelper(h, ctx)
    local system = g_currentMission ~= nil and g_currentMission.aiSystem or nil
    local v = h.vehicle
    if AIMessageSuccessStoppedByUser == nil or ((v == nil or v.stopCurrentAIJob == nil) and (system == nil or system.stopJob == nil)) then
        ctx.toast(T("mach_unavailable"), "bad")
        return false
    end
    if not hasPermission("hireAssistant") then
        ctx.toast(T("ui_notAllowed"), "bad")
        return false
    end
    ctx.confirm(T("mach_confirmStop", h.helper, h.vehicleName), function()
        local message = AIMessageSuccessStoppedByUser.new()
        if v ~= nil and v.stopCurrentAIJob ~= nil then
            v:stopCurrentAIJob(message)
        else
            system:stopJob(h.job, message)
        end
        ctx.toast(T("mach_helperStopped", h.helper), "good")
        return true
    end)
    return false
end

local function mapAction(e)
    return {text = T("ui_showOnMap"), run = function(_, c) c.open("map", "machines", e.rootKey or e.key) end}
end

local function enterAction(e)
    return {text = T("mach_enter"), enabled = enterTarget(e) ~= nil, run = function(_, c) return enter(e, c) end}
end

local function repairAction(e)
    return {text = T("mach_repair"), enabled = (e.repairPrice or 0) >= 1 and FASFleet.canService(e.vehicle),
            run = function(_, c) return repair(e, c) end}
end

local function repaintAction(e)
    return {text = T("mach_repaint"), enabled = (e.repaintPrice or 0) >= 1 and FASFleet.canService(e.vehicle),
            run = function(_, c) return repaint(e, c) end}
end

---------------------------------------------------------------------------------------------------------------------
-- Details of one machine (all tabs)
---------------------------------------------------------------------------------------------------------------------

local function implementNames(e)
    local names = {}
    for _, child in ipairs(e.implements or {}) do
        table.insert(names, child.name)
    end
    return table.concat(names, ", ")
end

local function machineDetail(e, ctx, mode)
    if e == nil then
        return nil
    end
    local lines = {}
    local function line(label, value, color, bar, barColor)
        if #lines < 13 then
            table.insert(lines, {label = label, value = value, color = color, bar = bar, barColor = barColor})
        end
    end
    local status = FASFleet.statusText(e)
    if e.controller ~= nil and e.controller ~= "" and (e.status == "inUse" or e.status == "attached") then
        status = T("mach_inUseBy", e.controller)
    end
    line(T("mach_colStatus"), status, FASFleet.statusColor(e))
    line(T("mach_colCategory"), e.category)
    if e.damage ~= nil then
        line(T("mach_colDamage"), F.formatPercent(e.damage), FASFleet.levelRole(e.damage), e.damage, FASFleet.levelRole(e.damage))
    end
    if e.wear ~= nil then
        line(T("mach_colWear"), F.formatPercent(e.wear), FASFleet.levelRole(e.wear), e.wear, FASFleet.levelRole(e.wear))
    end
    if e.dirt ~= nil then
        line(T("mach_dirt"), F.formatPercent(e.dirt), FASFleet.levelRole(e.dirt), e.dirt, FASFleet.levelRole(e.dirt))
    end
    if e.fuel ~= nil then
        line(T("mach_colFuel"), F.formatPercent(e.fuel) .. "  ·  " .. F.formatVolume(e.fuelLiters or 0) .. " / "
            .. F.formatVolume(e.fuelCapacity or 0), FASFleet.levelRole(e.fuel, true), e.fuel, FASFleet.levelRole(e.fuel, true))
    end
    line(T("mach_colHours"), hoursText(e))
    line(T("mach_colAge"), ageText(e.ageMonths))
    if e.isLeased then
        line(T("mach_colLeasing"), T("mach_perDay", F.formatMoney(e.leasePerDay or 0)) .. "  ·  "
            .. T("mach_perHour", F.formatMoney(e.leasePerHour or 0)), "accent")
    else
        line(T("mach_colValue"), F.formatMoney(e.value), "accent")
        line(T("mach_colUpkeep"), T("mach_perDay", F.formatMoney(e.upkeep or 0)))
    end
    if (e.repairPrice or 0) >= 1 or (e.repaintPrice or 0) >= 1 then
        line(T("mach_service"), F.formatMoney(e.repairPrice or 0) .. "  ·  " .. F.formatMoney(e.repaintPrice or 0),
            (e.repairPrice or 0) >= 1 and "warn" or "text")
        local cell = serviceCell(e)
        local workshop = FASFleet.getWorkshop(e.vehicle)
        line(T("mach_where"), workshop ~= nil and workshop.name or cell.text, cell.color)
    end
    if e.attachedTo ~= nil then
        line(T("mach_attachedTo"), e.attachedTo, "info")
    end
    if #(e.implements or {}) > 0 then
        line(T("mach_implements"), implementNames(e), "info")
    end
    -- what it needs
    local notes = {}
    for _, p in ipairs(FASFleet.problems(e)) do
        table.insert(notes, p.text)
    end
    if #notes == 0 then
        table.insert(notes, T("mach_allGood"))
    end
    if ((e.repairPrice or 0) >= 1 or (e.repaintPrice or 0) >= 1) and not FASFleet.canService(e.vehicle) then
        table.insert(notes, T("mach_serviceHint"))
    end
    if e.isAI and e.job ~= nil then
        table.insert(notes, 1, T("mach_helperWorking"))
    end
    local actions
    if mode == "service" then
        actions = {repairAction(e), repaintAction(e),
                   {text = T("mach_toFleet"), run = function(_, c) c.open("machines", "fleet", e.key) end}}
    else
        actions = {repairAction(e), mapAction(e), enterAction(e)}
    end
    return {
        title = e.name,
        sub = e.category .. (e.isLeased and ("  ·  " .. T("mach_status_leased")) or ""),
        image = e.image,
        icon = "tractor",
        badge = statusBadge(e),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = actions,
    }
end

local function detailFor(mode)
    return function(row, c)
        return machineDetail(FASFleet.byKey(row.key), c, mode)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- fleet
---------------------------------------------------------------------------------------------------------------------

local function passes(e, filter)
    if filter == "motorized" then
        return e.isMotorized
    elseif filter == "implements" then
        return not e.isMotorized
    elseif filter == "working" then
        return e.status == "helper" or e.status == "inUse"
    elseif filter == "leased" then
        return e.isLeased
    end
    return true
end

local function buildFleet(ctx)
    local all = FASFleet.getAll()
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = FILTERS[state.filter] or "all"
    local rows = {}
    local motorized, value, working, attention, daily = 0, 0, 0, 0, 0
    for _, e in ipairs(all) do
        if e.isMotorized then
            motorized = motorized + 1
        end
        value = value + (e.value or 0)
        daily = daily + (e.dailyCost or 0)
        if e.status == "helper" or e.status == "inUse" then
            working = working + 1
        end
        if #FASFleet.problems(e) > 0 then
            attention = attention + 1
        end
        if passes(e, filter) then
            table.insert(rows, {
                key = e.key,
                icon = machineIcon(e),
                cells = {
                    name = e.name,
                    category = {text = e.category, color = "dim"},
                    damage = levelBar(e.damage),
                    fuel = levelBar(e.fuel, true),
                    hours = hoursText(e),
                    value = valueCell(e),
                    status = statusBadge(e),
                },
                sort = {name = F.lower(e.name), category = F.lower(e.category) .. "|" .. F.lower(e.name), damage = e.damage or -1,
                        fuel = e.fuel or 2, hours = e.hours or 0, value = e.value or 0, status = STATUS_ORDER[e.status] or 9},
            })
        end
    end
    local count = #all
    return {
        kpis = {
            {label = T("mach_kpiMachines"), value = tostring(count), sub = T("mach_kpiMachinesSub", motorized, count - motorized),
             icon = "tractor"},
            {label = T("mach_kpiValue"), value = F.formatMoney(value, true), sub = T("mach_kpiValueSub"), color = "accent", icon = "coins"},
            {label = T("mach_kpiWorking"), value = tostring(working), sub = T("mach_kpiOf", count), color = "good", icon = "work",
             progress = count > 0 and working / count or 0},
            {label = T("mach_kpiAttention"), value = tostring(attention), sub = T("mach_kpiAttentionSub"),
             color = attention > 0 and "warn" or "good", icon = "warn"},
            {label = T("mach_kpiDaily"), value = F.formatMoney(daily), sub = T("mach_kpiDailySub"), color = "info", icon = "clock"},
        },
        columns = {
            {key = "name", title = T("mach_colName")},
            {key = "category", title = T("mach_colCategory"), w = 110},
            {key = "damage", title = T("mach_colDamage"), w = 100, kind = "bar"},
            {key = "fuel", title = T("mach_colFuel"), w = 100, kind = "bar"},
            {key = "hours", title = T("mach_colHours"), w = 70, align = "right"},
            {key = "value", title = T("mach_colValue"), w = 100, align = "right"},
            {key = "status", title = T("mach_colStatus"), w = 150, kind = "badge"},
        },
        rows = rows,
        sort = {key = "category"},
        empty = count == 0 and T("mach_noMachines") or T("mach_noMatch"),
        detail = detailFor("fleet"),
        tabAction = {text = T("ui_filter", T("mach_filter_" .. filter)), run = function(c)
            c.state.filter = (c.state.filter or 1) % #FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- attention
---------------------------------------------------------------------------------------------------------------------

local function buildAttention(ctx)
    local rows = {}
    local damaged, fuel, dirty = 0, 0, 0
    local repairTotal = 0
    for _, e in ipairs(FASFleet.getAll()) do
        local problems = FASFleet.problems(e)
        if #problems > 0 then
            local texts, worst = {}, 1
            for _, p in ipairs(problems) do
                table.insert(texts, p.text)
                worst = math.max(worst, p.severity)
                if p.kind == "damage" then
                    damaged = damaged + 1
                    repairTotal = repairTotal + (e.repairPrice or 0)
                elseif p.kind == "fuel" then
                    fuel = fuel + 1
                else
                    dirty = dirty + 1
                end
            end
            table.insert(rows, {
                key = e.key,
                icon = machineIcon(e),
                cells = {
                    name = e.name,
                    reason = {text = table.concat(texts, ", "), color = worst >= 3 and "bad" or (worst == 2 and "warn" or "dim")},
                    damage = levelBar(e.damage),
                    fuel = levelBar(e.fuel, true),
                    status = statusBadge(e),
                },
                sort = {name = F.lower(e.name), reason = -worst * 10 - problems[1].order, damage = e.damage or -1, fuel = e.fuel or 2,
                        status = STATUS_ORDER[e.status] or 9},
            })
        end
    end
    return {
        kpis = {
            {label = T("mach_kpiNeed"), value = tostring(#rows), sub = T("mach_kpiNeedSub"), color = #rows > 0 and "warn" or "good",
             icon = "warn"},
            {label = T("mach_kpiDamaged"), value = tostring(damaged), sub = T("mach_kpiDamagedSub", F.formatPercent(FASFleet.ATTENTION_DAMAGE)),
             color = damaged > 0 and "bad" or "good", icon = "wrench"},
            {label = T("mach_kpiLowFuel"), value = tostring(fuel), sub = T("mach_kpiLowFuelSub", F.formatPercent(FASFleet.ATTENTION_FUEL)),
             color = fuel > 0 and "warn" or "good", icon = "fuel"},
            {label = T("mach_kpiDirty"), value = tostring(dirty), sub = T("mach_kpiDirtySub"), color = dirty > 0 and "info" or "good",
             icon = "drop"},
            {label = T("mach_kpiRepairCost"), value = F.formatMoney(repairTotal), sub = T("mach_kpiRepairCostSub"), color = "accent",
             icon = "coins"},
        },
        columns = {
            {key = "name", title = T("mach_colName")},
            {key = "reason", title = T("mach_colReason"), w = 260},
            {key = "damage", title = T("mach_colDamage"), w = 100, kind = "bar"},
            {key = "fuel", title = T("mach_colFuel"), w = 100, kind = "bar"},
            {key = "status", title = T("mach_colStatus"), w = 150, kind = "badge"},
        },
        rows = rows,
        sort = {key = "reason"},
        empty = T("mach_noAttention"),
        detail = detailFor("attention"),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- service
---------------------------------------------------------------------------------------------------------------------

local function buildService(ctx)
    local rows = {}
    local repairSum, repaintSum, needRepair = 0, 0, 0
    for _, e in ipairs(FASFleet.getAll()) do
        if e.damage ~= nil or e.wear ~= nil then
            local rp, pp = e.repairPrice or 0, e.repaintPrice or 0
            repairSum = repairSum + rp
            repaintSum = repaintSum + pp
            if rp >= 1 and (e.damage or 0) >= 0.1 then
                needRepair = needRepair + 1
            end
            table.insert(rows, {
                key = e.key,
                icon = machineIcon(e),
                cells = {
                    name = e.name,
                    damage = levelBar(e.damage),
                    wear = levelBar(e.wear),
                    where = serviceCell(e),
                    repair = rp >= 1 and F.formatMoney(rp) or {text = "-", color = "faint"},
                    repaint = pp >= 1 and F.formatMoney(pp) or {text = "-", color = "faint"},
                    total = {text = F.formatMoney(rp + pp), color = rp + pp >= 1 and "accent" or "faint"},
                },
                sort = {name = F.lower(e.name), damage = e.damage or -1, wear = e.wear or -1, repair = rp, repaint = pp, total = rp + pp},
            })
        end
    end
    local balance = F.getBalance()
    return {
        kpis = {
            {label = T("mach_kpiRepair"), value = F.formatMoney(repairSum), sub = T("mach_kpiRepairSub", needRepair),
             color = repairSum >= 1 and "warn" or "good", icon = "wrench"},
            {label = T("mach_kpiRepaint"), value = F.formatMoney(repaintSum), sub = T("mach_kpiRepaintSub"), color = "info", icon = "drop"},
            {label = T("mach_kpiServiceTotal"), value = F.formatMoney(repairSum + repaintSum), sub = T("mach_kpiServiceTotalSub"),
             color = "accent", icon = "coins"},
            {label = T("mach_kpiBalance"), value = F.formatMoney(balance), sub = T("mach_kpiBalanceSub"),
             color = balance >= repairSum and "good" or "bad", icon = "coins"},
        },
        columns = {
            {key = "name", title = T("mach_colName")},
            {key = "damage", title = T("mach_colDamage"), w = 120, kind = "bar"},
            {key = "wear", title = T("mach_colWear"), w = 120, kind = "bar"},
            {key = "where", title = T("mach_colWhere"), w = 140, kind = "badge"},
            {key = "repair", title = T("mach_colRepair"), w = 100, align = "right"},
            {key = "repaint", title = T("mach_colRepaint"), w = 100, align = "right"},
            {key = "total", title = T("ui_total"), w = 100, align = "right"},
        },
        rows = rows,
        sort = {key = "total", desc = true},
        empty = T("mach_noMachines"),
        detail = detailFor("service"),
        tabAction = repairSum >= 1 and {text = T("mach_repairAll", F.formatMoney(repairSum)), run = function(c)
            return repairAll(c)
        end} or nil,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- helpers
---------------------------------------------------------------------------------------------------------------------

local function helperDetail(h, ctx)
    if h == nil then
        return nil
    end
    local e = h.entry
    local lines = {
        {label = T("mach_colHelper"), value = h.helper, color = "violet"},
        {label = T("mach_colVehicle"), value = h.vehicleName},
        {label = T("mach_colJob"), value = h.description},
        {label = T("mach_colSince"), value = h.since or "-"},
    }
    if e ~= nil then
        if e.fuel ~= nil then
            table.insert(lines, {label = T("mach_colFuel"), value = F.formatPercent(e.fuel), color = FASFleet.levelRole(e.fuel, true),
                                 bar = e.fuel, barColor = FASFleet.levelRole(e.fuel, true)})
        end
        if e.damage ~= nil then
            table.insert(lines, {label = T("mach_colDamage"), value = F.formatPercent(e.damage), color = FASFleet.levelRole(e.damage),
                                 bar = e.damage, barColor = FASFleet.levelRole(e.damage)})
        end
        if #(e.implements or {}) > 0 then
            table.insert(lines, {label = T("mach_implements"), value = implementNames(e), color = "info"})
        end
        table.insert(lines, {label = T("mach_colHours"), value = hoursText(e)})
    end
    local actions = {{text = T("mach_stopHelper"), run = function(_, c) return stopHelper(h, c) end}}
    if e ~= nil then
        table.insert(actions, mapAction(e))
        table.insert(actions, enterAction(e))
    end
    return {
        title = h.helper,
        sub = h.vehicleName,
        image = e ~= nil and e.image or nil,
        icon = "user",
        iconColor = "violet",
        badge = {text = T("mach_status_helper"), color = "violet"},
        lines = lines,
        notes = T("mach_helperNote"),
        actions = actions,
    }
end

local function buildHelpers(ctx)
    local helpers = FASFleet.getHelpers()
    local rows = {}
    local lowFuel, lowest = 0, nil
    local byKey = {}
    for _, h in ipairs(helpers) do
        local e = h.entry
        byKey[h.key] = h
        if e ~= nil and e.fuel ~= nil then
            if e.fuel < FASFleet.ATTENTION_FUEL then
                lowFuel = lowFuel + 1
            end
            if lowest == nil or e.fuel < lowest then
                lowest = e.fuel
            end
        end
        table.insert(rows, {
            key = h.key,
            icon = e ~= nil and machineIcon(e) or "user",
            iconColor = e == nil and "violet" or nil,
            cells = {
                helper = {text = h.helper, color = "violet"},
                vehicle = h.vehicleName,
                job = h.description,
                since = h.since or "-",
                fuel = levelBar(e ~= nil and e.fuel or nil, true),
            },
            sort = {helper = F.lower(h.helper), vehicle = F.lower(h.vehicleName), job = F.lower(h.description), since = h.since or "",
                    fuel = e ~= nil and e.fuel or 2},
        })
    end
    local system = g_currentMission ~= nil and g_currentMission.aiSystem or nil
    local limit = system ~= nil and system.getAILimitedReached ~= nil and system:getAILimitedReached() == true
    local all = system ~= nil and system.getActiveJobs ~= nil and #(system:getActiveJobs() or {}) or 0
    return {
        kpis = {
            {label = T("mach_kpiHelpers"), value = tostring(#helpers), sub = T("mach_kpiHelpersSub"), color = "violet", icon = "user"},
            {label = T("mach_kpiAllHelpers"), value = tostring(all), sub = T("mach_kpiAllHelpersSub"), color = "info", icon = "people"},
            {label = T("mach_kpiLimit"), value = limit and T("mach_limitReached") or T("mach_limitFree"), sub = T("mach_kpiLimitSub"),
             color = limit and "warn" or "good", icon = "lock"},
            {label = T("mach_kpiHelperFuel"), value = lowest ~= nil and F.formatPercent(lowest) or "-", sub = T("mach_kpiHelperFuelSub", lowFuel),
             color = lowFuel > 0 and "warn" or "good", icon = "fuel", progress = lowest},
        },
        columns = {
            {key = "helper", title = T("mach_colHelper"), w = 170},
            {key = "vehicle", title = T("mach_colVehicle")},
            {key = "job", title = T("mach_colJob"), w = 250},
            {key = "since", title = T("mach_colSince"), w = 90, align = "right"},
            {key = "fuel", title = T("mach_colFuel"), w = 120, kind = "bar"},
        },
        rows = rows,
        sort = {key = "helper"},
        empty = T("mach_noHelpers"),
        detail = function(row, c) return helperDetail(byKey[row.key], c) end,
        summary = {title = T("tab_machines_helpers"), icon = "user", notes = T("mach_helpersHelp")},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- costs
---------------------------------------------------------------------------------------------------------------------

local function categoryTotals(all)
    local byName, list = {}, {}
    for _, e in ipairs(all) do
        local c = byName[e.categoryName]
        if c == nil then
            c = {key = "cat_" .. tostring(e.categoryName), title = e.category, count = 0, value = 0, upkeep = 0, leasing = 0, machines = {}}
            byName[e.categoryName] = c
            table.insert(list, c)
        end
        c.count = c.count + 1
        c.value = c.value + (e.value or 0)
        c.upkeep = c.upkeep + (e.upkeep or 0)
        c.leasing = c.leasing + (e.leasePerDay or 0)
        table.insert(c.machines, e)
    end
    return list
end

local function categoryDetail(c)
    local lines = {}
    F.sortBy(c.machines, function(e) return e.dailyCost or 0 end, true)
    for i, e in ipairs(c.machines) do
        if i > 12 then
            break
        end
        table.insert(lines, {label = e.name, value = T("mach_perDay", F.formatMoney(e.dailyCost or 0)),
                             color = e.isLeased and "accent" or "text"})
    end
    table.insert(lines, 1, {label = T("ui_total"), value = T("mach_perDay", F.formatMoney(c.upkeep + c.leasing)), color = "accent",
                            header = true})
    while #lines > 13 do
        table.remove(lines)
    end
    return {title = c.title, sub = T("mach_kpiOf", c.count), icon = "tractor", lines = lines,
            notes = T("mach_categoryNote", F.formatMoney(c.value))}
end

local function buildCosts(ctx)
    local all = FASFleet.getAll()
    local state = ctx.state
    state.mode = state.mode or 1
    local mode = COST_MODES[state.mode] or "machines"
    local upkeep, leasing, value, ageSum, hours, leased = 0, 0, 0, 0, 0, 0
    for _, e in ipairs(all) do
        upkeep = upkeep + (e.upkeep or 0)
        leasing = leasing + (e.leasePerDay or 0)
        value = value + (e.value or 0)
        ageSum = ageSum + (e.ageMonths or 0)
        hours = hours + (e.hours or 0)
        if e.isLeased then
            leased = leased + 1
        end
    end
    local daily = upkeep + leasing
    local view = {
        kpis = {
            {label = T("mach_kpiDaily"), value = F.formatMoney(daily), sub = T("mach_kpiPerMonth", F.formatMoney(daily * (F.now().daysPerPeriod or 1))),
             color = "warn", icon = "coins"},
            {label = T("mach_kpiUpkeep"), value = F.formatMoney(upkeep), sub = T("mach_kpiUpkeepSub"), color = "info", icon = "wrench"},
            {label = T("mach_kpiLeasing"), value = F.formatMoney(leasing), sub = T("mach_kpiLeasingSub", leased), color = "accent", icon = "contract"},
            {label = T("mach_kpiValue"), value = F.formatMoney(value, true), sub = T("mach_kpiValueSub"), color = "good", icon = "coins"},
            {label = T("mach_kpiAge"), value = #all > 0 and ageText(ageSum / #all) or "-", sub = T("mach_kpiAgeSub", F.formatHours(hours)),
             icon = "clock"},
        },
        empty = T("mach_noMachines"),
        tabAction = {text = T("mach_costView", T("mach_costMode_" .. mode)), run = function(c)
            c.state.mode = (c.state.mode or 1) % #COST_MODES + 1
            return true
        end},
    }
    local rows = {}
    if mode == "categories" then
        local cats = categoryTotals(all)
        local byKey = {}
        for _, c in ipairs(cats) do
            byKey[c.key] = c
            local cost = c.upkeep + c.leasing
            table.insert(rows, {
                key = c.key,
                icon = "tractor",
                cells = {
                    category = c.title,
                    count = tostring(c.count),
                    value = F.formatMoney(c.value),
                    upkeep = F.formatMoney(c.upkeep),
                    leasing = c.leasing >= 1 and F.formatMoney(c.leasing) or {text = "-", color = "faint"},
                    share = {value = daily > 0 and cost / daily or 0, text = F.formatPercent(daily > 0 and cost / daily or 0), color = "warn"},
                },
                sort = {category = F.lower(c.title), count = c.count, value = c.value, upkeep = c.upkeep, leasing = c.leasing, share = cost},
            })
        end
        view.columns = {
            {key = "category", title = T("mach_colCategory")},
            {key = "count", title = T("mach_colCount"), w = 90, align = "right"},
            {key = "value", title = T("mach_colValue"), w = 130, align = "right"},
            {key = "upkeep", title = T("mach_colUpkeep"), w = 130, align = "right"},
            {key = "leasing", title = T("mach_colLeasing"), w = 130, align = "right"},
            {key = "share", title = T("mach_colShare"), w = 160, kind = "bar"},
        }
        view.sort = {key = "share", desc = true}
        view.detail = function(row) return byKey[row.key] ~= nil and categoryDetail(byKey[row.key]) or nil end
    else
        for _, e in ipairs(all) do
            table.insert(rows, {
                key = e.key,
                icon = machineIcon(e),
                cells = {
                    name = e.name,
                    category = {text = e.category, color = "dim"},
                    cost = {text = F.formatMoney(e.dailyCost or 0), color = e.isLeased and "accent" or "text"},
                    perHour = e.isLeased and F.formatMoney(e.leasePerHour or 0) or {text = "-", color = "faint"},
                    value = valueCell(e),
                    age = ageText(e.ageMonths),
                    hours = hoursText(e),
                },
                sort = {name = F.lower(e.name), category = F.lower(e.category) .. "|" .. F.lower(e.name), cost = e.dailyCost or 0,
                        perHour = e.leasePerHour or 0, value = e.value or 0, age = e.ageMonths or 0, hours = e.hours or 0},
            })
        end
        view.columns = {
            {key = "name", title = T("mach_colName")},
            {key = "category", title = T("mach_colCategory"), w = 110},
            {key = "cost", title = T("mach_colCostDay"), w = 110, align = "right"},
            {key = "perHour", title = T("mach_colLeaseHour"), w = 110, align = "right"},
            {key = "value", title = T("mach_colValue"), w = 110, align = "right"},
            {key = "age", title = T("mach_colAge"), w = 90, align = "right"},
            {key = "hours", title = T("mach_colHours"), w = 80, align = "right"},
        }
        view.sort = {key = "cost", desc = true}
        view.detail = detailFor("costs")
    end
    view.rows = rows
    return view
end

FarmAssist.registerModule({
    id = "machines",
    tabs = {
        {id = "fleet", build = buildFleet},
        {id = "attention", build = buildAttention},
        {id = "service", build = buildService},
        {id = "helpers", build = buildHelpers},
        {id = "costs", build = buildCosts},
    },
})
