-- FOViewMachines: the Machines module.
--   fleet      every own machine: shop picture, name, category, damage, fuel, operating hours, value, what it is doing
--   attention  machines that need something now (damage over 30 %, fuel under 15 %, very dirty) and why
--   service    repair and repaint prices; repair / repaint through the game's own events after a Yes and a money check
--   availability  which machines are free right now (free / hitched / driven / helper / damaged) and what each one is
--              doing ("tasks"); Extra 2: per kind of field work the farm's best machine set (implement + a free tractor
--              strong enough), its rate in ha/h and the hours the waiting field jobs need (job matcher)
--   location   every machine by place (field, workshop, building, farmland), distance and direction from the player;
--              set it as the map target (the game's GPS marker), show it on the map, get in
--   helpers    the farm's running AI helpers: helper, machine, job, field (and contract); stop one like the game does
--   history    per machine from the server's fleet log: hours this month, logged hours, days used, repairs, value and
--              its change; details with hours per month; Extra 2: farm charts of hours and fleet value per month
--   costs      daily upkeep, leasing, value and age per machine, or the totals per category (Extra 2 switches)
-- Data: FOFleet (scripts/data/FOFleet.lua), FOFleetLog (scripts/data/FOFleetLog.lua), FOFields (field jobs).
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
--   vehicle:getMapHotspot(), g_currentMission:setMapTargetHotspot(hotspot), g_currentMission.currentMapTargetHotspot
--                                                                   Vehicle.lua:4351, IngameMap.lua:336, TourIconsMobile.lua:278
--                                                                   (a local marker, nothing changes in the game)  verified

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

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
    return {value = value, text = F.formatPercent(value), color = FOFleet.levelRole(value, invert)}
end

local function statusBadge(e)
    return {text = FOFleet.statusText(e), color = FOFleet.statusColor(e)}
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

-- an in-game day number (environment.currentMonotonicDay) as "today" / "yesterday" / "5 days ago"
local function daysAgoText(day)
    local today = F.now().monotonicDay or 0
    if day == nil then
        return "-"
    end
    local ago = today - day
    if ago <= 0 then
        return T("mach_today")
    elseif ago == 1 then
        return T("mach_yesterday")
    end
    return T("mach_daysAgo", ago)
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
    if FOFleet.canService(e.vehicle) then
        return true
    end
    ctx.toast(T("mach_needWorkshop", e.name), "warn")
    return false
end

local function serviceCell(e)
    local ok, workshop = FOFleet.canService(e.vehicle)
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

-- what Repair all repairs: the damaged machines that may be serviced now, their total price, and how many damaged
-- machines are away from a workshop (the Extra 2 button and the action both use this, so their totals match)
local function repairAllList()
    local list, total, away = {}, 0, 0
    for _, e in ipairs(FOFleet.getAll()) do
        local price = repairPrice(e)
        if price >= 1 and e.vehicle ~= nil and e.vehicle.repairVehicle ~= nil then
            if FOFleet.canService(e.vehicle) then
                table.insert(list, e)
                total = total + price
            else
                away = away + 1
            end
        end
    end
    return list, total, away
end

local function repairAll(ctx)
    local list, total, away = repairAllList()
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
    return {text = T("mach_repair"), enabled = (e.repairPrice or 0) >= 1 and FOFleet.canService(e.vehicle),
            run = function(_, c) return repair(e, c) end}
end

local function repaintAction(e)
    return {text = T("mach_repaint"), enabled = (e.repaintPrice or 0) >= 1 and FOFleet.canService(e.vehicle),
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
    local status = FOFleet.statusText(e)
    if e.controller ~= nil and e.controller ~= "" and (e.status == "inUse" or e.status == "attached") then
        status = T("mach_inUseBy", e.controller)
    end
    line(T("mach_colStatus"), status, FOFleet.statusColor(e))
    line(T("mach_colCategory"), e.category)
    if e.damage ~= nil then
        line(T("mach_colDamage"), F.formatPercent(e.damage), FOFleet.levelRole(e.damage), e.damage, FOFleet.levelRole(e.damage))
    end
    if e.wear ~= nil then
        line(T("mach_colWear"), F.formatPercent(e.wear), FOFleet.levelRole(e.wear), e.wear, FOFleet.levelRole(e.wear))
    end
    if e.dirt ~= nil then
        line(T("mach_dirt"), F.formatPercent(e.dirt), FOFleet.levelRole(e.dirt), e.dirt, FOFleet.levelRole(e.dirt))
    end
    if e.fuel ~= nil then
        line(T("mach_colFuel"), F.formatPercent(e.fuel) .. "  ·  " .. F.formatVolume(e.fuelLiters or 0) .. " / "
            .. F.formatVolume(e.fuelCapacity or 0), FOFleet.levelRole(e.fuel, true), e.fuel, FOFleet.levelRole(e.fuel, true))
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
        local workshop = FOFleet.getWorkshop(e.vehicle)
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
    for _, p in ipairs(FOFleet.problems(e)) do
        table.insert(notes, p.text)
    end
    if #notes == 0 then
        table.insert(notes, T("mach_allGood"))
    end
    if ((e.repairPrice or 0) >= 1 or (e.repaintPrice or 0) >= 1) and not FOFleet.canService(e.vehicle) then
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
        return machineDetail(FOFleet.byKey(row.key), c, mode)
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
    local all = FOFleet.getAll()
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
        if #FOFleet.problems(e) > 0 then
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
    for _, e in ipairs(FOFleet.getAll()) do
        local problems = FOFleet.problems(e)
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
            {label = T("mach_kpiDamaged"), value = tostring(damaged), sub = T("mach_kpiDamagedSub", F.formatPercent(FOFleet.ATTENTION_DAMAGE)),
             color = damaged > 0 and "bad" or "good", icon = "wrench"},
            {label = T("mach_kpiLowFuel"), value = tostring(fuel), sub = T("mach_kpiLowFuelSub", F.formatPercent(FOFleet.ATTENTION_FUEL)),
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
    for _, e in ipairs(FOFleet.getAll()) do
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
    -- the button offers only what Repair all will repair and charge; none serviceable now: no button
    local allList, allTotal = repairAllList()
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
        tabAction = #allList > 0 and {text = T("mach_repairAll", F.formatMoney(allTotal)), run = function(c)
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
    }
    if h.fieldName ~= nil then
        table.insert(lines, {label = T("mach_colField"), value = T("ui_field", tostring(h.fieldName)), color = "info"})
    end
    if h.contract ~= nil then
        table.insert(lines, {label = T("mach_contract"), value = h.contract.title .. "  ·  " .. F.formatPercent(h.contract.progress or 0),
                             color = "accent"})
    end
    -- when the server saw it start (its fleet log), else when this PC first saw it
    local start = e ~= nil and FOFleetLog ~= nil and FOFleetLog.runningJobStart(FOFleetLog.uidOf(e), e.farmId) or nil
    if start ~= nil then
        table.insert(lines, {label = T("mach_started"), value = daysAgoText(start.day) .. "  ·  " .. tostring(start.tm or "")})
    else
        table.insert(lines, {label = T("mach_colSince"), value = h.since or "-"})
    end
    if e ~= nil then
        if e.fuel ~= nil then
            table.insert(lines, {label = T("mach_colFuel"), value = F.formatPercent(e.fuel), color = FOFleet.levelRole(e.fuel, true),
                                 bar = e.fuel, barColor = FOFleet.levelRole(e.fuel, true)})
        end
        if e.damage ~= nil then
            table.insert(lines, {label = T("mach_colDamage"), value = F.formatPercent(e.damage), color = FOFleet.levelRole(e.damage),
                                 bar = e.damage, barColor = FOFleet.levelRole(e.damage)})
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
    local helpers = FOFleet.getHelpers()
    local rows = {}
    local lowFuel, lowest = 0, nil
    local byKey = {}
    for _, h in ipairs(helpers) do
        local e = h.entry
        byKey[h.key] = h
        if e ~= nil and e.fuel ~= nil then
            if e.fuel < FOFleet.ATTENTION_FUEL then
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
                field = h.fieldName ~= nil and {text = tostring(h.fieldName), color = h.contract ~= nil and "accent" or "info"}
                    or {text = "-", color = "faint"},
                since = h.since or "-",
                fuel = levelBar(e ~= nil and e.fuel or nil, true),
            },
            sort = {helper = F.lower(h.helper), vehicle = F.lower(h.vehicleName), job = F.lower(h.description), since = h.since or "",
                    fuel = e ~= nil and e.fuel or 2, field = tonumber(h.fieldName) or 100000},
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
            {key = "helper", title = T("mach_colHelper"), w = 150},
            {key = "vehicle", title = T("mach_colVehicle")},
            {key = "job", title = T("mach_colJob"), w = 220},
            {key = "field", title = T("mach_colField"), w = 80, align = "right"},
            {key = "since", title = T("mach_colSince"), w = 90, align = "right"},
            {key = "fuel", title = T("mach_colFuel"), w = 110, kind = "bar"},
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
    local all = FOFleet.getAll()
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

---------------------------------------------------------------------------------------------------------------------
-- availability: which machines are free right now, and per kind of field work which machine set the farm has
---------------------------------------------------------------------------------------------------------------------

local AVAIL_MODES = {"machines", "work"}
local AVAIL_ORDER = {free = 1, attached = 2, driven = 3, helper = 4, damaged = 5}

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

local function fieldsAreaText(count, area, decimals)
    if count == 1 then
        return T("mach_fieldArea", F.formatArea(area, decimals))
    end
    return T("mach_fieldsArea", count, F.formatArea(area, decimals))
end

local function availBadge(e)
    local a = FOFleet.availability(e)
    return {text = T("mach_avail_" .. a), color = FOFleet.availabilityColor(a)}, a
end

local function rateText(set)
    if set == nil or set.rate == nil or set.rate <= 0 then
        return {text = "-", color = "faint"}
    end
    return {text = T("mach_haPerHour", F.formatNumber(set.rate, 1)), color = set.estimated and "dim" or "text"}
end

local function distanceText(place)
    if place == nil or place.distance == nil then
        return "-"
    end
    local text = F.formatDistance(place.distance)
    if place.direction ~= nil then
        text = text .. " " .. T("mach_dir_" .. place.direction)
    end
    return text
end

local function targetAction(e)
    local hotspot = FOFleet.getHotspot(e)
    local isTarget = hotspot ~= nil and g_currentMission ~= nil and g_currentMission.currentMapTargetHotspot == hotspot
    return {text = isTarget and T("mach_targetRemove") or T("mach_targetSet"), enabled = hotspot ~= nil, run = function(_, c)
        local h = FOFleet.getHotspot(e)
        if h == nil or g_currentMission == nil or g_currentMission.setMapTargetHotspot == nil then
            c.toast(T("mach_noHotspot"), "warn")
            return false
        end
        if g_currentMission.currentMapTargetHotspot == h then
            g_currentMission:setMapTargetHotspot(nil)
            c.toast(T("mach_targetRemoved"), "info")
        else
            g_currentMission:setMapTargetHotspot(h)
            c.toast(T("mach_targetSetFor", e.name), "good")
        end
        return true
    end}
end

-- details of a machine for availability and location: what it can do, where it is, what it is doing
local function availDetail(e, helpers)
    if e == nil then
        return nil
    end
    local c = FOFleet.caps(e)
    local badge, a = availBadge(e)
    local place = FOFleet.locate(e)
    local task, taskColor = FOFleet.taskText(e, helpers)
    local lines = {
        {label = T("mach_colAvail"), value = badge.text, color = badge.color},
        {label = T("mach_colTask"), value = task, color = taskColor},
        {label = T("mach_colPlace"), value = place.text .. "  ·  " .. distanceText(place)},
        {label = T("mach_colRole"), value = FOFleet.roleText(e)},
    }
    if c.width ~= nil or c.speed ~= nil then
        table.insert(lines, {label = T("mach_widthSpeed"), value = (c.width ~= nil and string.format("%.1f m", c.width) or "-")
            .. "  ·  " .. (c.speed ~= nil and T("mach_kmh", math.floor(c.speed + 0.5)) or "-")})
    end
    if c.powerHp ~= nil then
        table.insert(lines, {label = T("mach_power"), value = T("mach_hp", math.floor(c.powerHp + 0.5))})
    elseif c.neededHp ~= nil then
        table.insert(lines, {label = T("mach_needsPower"), value = T("mach_hp", math.floor(c.neededHp + 0.5))})
    end
    local measured = FOFleetLog ~= nil and FOFleetLog.fuelPerHour(e) or nil
    if measured ~= nil then
        table.insert(lines, {label = T("mach_fuelPerHour"), value = T("mach_lph", F.formatNumber(measured, 1)) .. "  ·  " .. T("mach_measured"),
                             color = "good"})
    elseif c.fuelLph ~= nil then
        table.insert(lines, {label = T("mach_fuelPerHour"), value = T("mach_lph", F.formatNumber(c.fuelLph, 1)) .. "  ·  " .. T("mach_estimated"),
                             color = "dim"})
    end
    if e.damage ~= nil then
        table.insert(lines, {label = T("mach_colDamage"), value = F.formatPercent(e.damage), color = FOFleet.levelRole(e.damage),
                             bar = e.damage, barColor = FOFleet.levelRole(e.damage)})
    end
    if e.fuel ~= nil then
        table.insert(lines, {label = T("mach_colFuel"), value = F.formatPercent(e.fuel), color = FOFleet.levelRole(e.fuel, true),
                             bar = e.fuel, barColor = FOFleet.levelRole(e.fuel, true)})
    end
    if #(e.implements or {}) > 0 then
        table.insert(lines, {label = T("mach_implements"), value = implementNames(e), color = "info"})
    end
    local notes = {}
    if a == "damaged" then
        table.insert(notes, T("mach_availDamagedNote"))
    end
    if e.isMotorized and e.fuel ~= nil and e.fuel < FOFleet.ATTENTION_FUEL then
        table.insert(notes, T("mach_reasonFuel", F.formatPercent(e.fuel)))
    end
    table.insert(notes, T("mach_availNote"))
    return {
        title = e.name,
        sub = e.category,
        image = e.image,
        icon = "tractor",
        badge = badge,
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {enterAction(e), mapAction(e), targetAction(e)},
    }
end

-- the farm's open field jobs per kind of work: {[kind] = {fields = {{info, need}}, area}}
local function waitingJobs()
    local byKind = {}
    if FOFields == nil or FOFields.getOwn == nil then
        return byKind
    end
    for _, info in ipairs(FOFields.getOwn()) do
        for _, need in ipairs(info.needs or {}) do
            local w = byKind[need.key]
            if w == nil then
                w = {fields = {}, area = 0}
                byKind[need.key] = w
            end
            table.insert(w.fields, {info = info, need = need})
            w.area = w.area + (info.areaHa or 0)
        end
    end
    return byKind
end

local function kindDetail(kind, best, waiting)
    local lines = {}
    local function add(label, value, color, header)
        if #lines < 13 then
            table.insert(lines, {label = label, value = value, color = color, header = header})
        end
    end
    local problem, color = FOFleet.setProblem(best)
    if best.ok then
        add(T("mach_jobBest"), best.names, "accent")
        add(T("mach_jobState"), problem, color)
        add(T("mach_widthSpeed"), string.format("%.1f m", best.width or 0) .. "  ·  " .. T("mach_kmh", math.floor((best.speed or 0) + 0.5))
            .. "  ·  " .. T("mach_haPerHour", F.formatNumber(best.rate or 0, 1)), best.estimated and "dim" or "text")
        if best.needHp ~= nil and best.tractor ~= nil then
            add(T("mach_needsPower"), T("mach_hpOf", math.floor(best.needHp + 0.5), math.floor((FOFleet.caps(best.tractor).powerHp or 0) + 0.5)),
                best.weak and "warn" or "good")
        end
    else
        add(T("mach_jobState"), problem, color)
    end
    if waiting ~= nil and #waiting.fields > 0 then
        add(T("mach_jobWaiting"), fieldsAreaText(#waiting.fields, waiting.area, 2), "warn", true)
        for _, w in ipairs(waiting.fields) do
            local hours = (best.ok and best.rate ~= nil and best.rate > 0) and F.formatHours((w.info.areaHa or 0) / best.rate) or "-"
            add(T("ui_field", tostring(w.info.name)), F.formatArea(w.info.areaHa or 0) .. "  ·  " .. hours)
        end
    end
    if #(best.sets or {}) > 0 then
        add(T("mach_jobSets"), tostring(#best.sets), "info", true)
        for _, set in ipairs(best.sets) do
            local p, pc = FOFleet.setProblem(set)
            add(set.names, p, pc)
        end
    end
    local actions = {{text = T("mach_toFieldWork"), run = function(_, c) c.open("work", "list") end}}
    local powered = best.ok and (best.tractor or best.implement) or nil
    if powered ~= nil then
        table.insert(actions, enterAction(powered))
        table.insert(actions, mapAction(powered))
    end
    return {
        title = T("mach_kind_" .. kind),
        sub = T("mach_kindSub", best.count or 0, best.freeCount or 0),
        icon = FOFleet.KIND_ICON[kind] or "work",
        badge = {text = problem, color = color},
        lines = lines,
        notes = T("mach_jobNote", F.formatPercent(FOFleet.efficiency())),
        actions = actions,
    }
end

local function buildAvailWork(ctx, view, all)
    local waiting = waitingJobs()
    local rows, byKey = {}, {}
    local covered, missing = 0, 0
    for _, kind in ipairs(FOFleet.KINDS) do
        local w = waiting[kind]
        local best = FOFleet.matchJob(kind, w ~= nil and w.area or nil, all)
        if best.count > 0 or w ~= nil then
            local key = "kind_" .. kind
            byKey[key] = {kind = kind, best = best, waiting = w}
            if w ~= nil then
                if best.ok then
                    covered = covered + 1
                else
                    missing = missing + 1
                end
            end
            local problem, color = FOFleet.setProblem(best)
            table.insert(rows, {
                key = key,
                icon = FOFleet.KIND_ICON[kind] or "work",
                iconColor = best.ok and "accent" or "faint",
                cells = {
                    kind = T("mach_kind_" .. kind),
                    best = best.ok and best.names or {text = "-", color = "faint"},
                    state = {text = problem, color = color},
                    count = string.format("%d · %d", best.count or 0, best.freeCount or 0),
                    rate = rateText(best.ok and best or nil),
                    waiting = w ~= nil and {text = fieldsAreaText(#w.fields, w.area, 1), color = "warn"}
                        or {text = "-", color = "faint"},
                    hours = (best.ok and best.hours ~= nil) and F.formatHours(best.hours) or {text = "-", color = "faint"},
                },
                sort = {kind = F.lower(T("mach_kind_" .. kind)), best = F.lower(best.names or "~"), state = best.ok and (best.free and 1 or 2) or 3,
                        count = best.count or 0, rate = best.rate or 0, waiting = w ~= nil and w.area or 0, hours = best.hours or 0},
            })
        end
    end
    view.columns = {
        {key = "kind", title = T("mach_colWork"), w = 130},
        {key = "best", title = T("mach_jobBest")},
        {key = "state", title = T("mach_jobState"), w = 140, kind = "badge"},
        {key = "count", title = T("mach_colSets"), w = 70, align = "right"},
        {key = "rate", title = T("mach_colRate"), w = 90, align = "right"},
        {key = "waiting", title = T("mach_jobWaiting"), w = 130, align = "right"},
        {key = "hours", title = T("mach_colHoursNeeded"), w = 80, align = "right"},
    }
    view.rows = rows
    view.sort = {key = "waiting", desc = true}
    view.empty = T("mach_noWork")
    view.detail = function(row)
        local k = byKey[row.key]
        return k ~= nil and kindDetail(k.kind, k.best, k.waiting) or nil
    end
    view.kpis[5] = {label = T("mach_kpiCovered"), value = string.format("%d / %d", covered, covered + missing),
                    sub = missing > 0 and T("mach_kpiCoveredMissing", missing) or T("mach_kpiCoveredSub"),
                    color = missing > 0 and "warn" or "good", icon = "work"}
    return view
end

local function buildAvailability(ctx)
    local all = FOFleet.getAll()
    local state = ctx.state
    state.mode = state.mode or 1
    local mode = AVAIL_MODES[state.mode] or "machines"
    local helpers = FOFleet.helpersByMachine()
    local tractors, freeTractors, implements, freeImplements, working, damaged = 0, 0, 0, 0, 0, 0
    local strongest
    for _, e in ipairs(all) do
        local c = FOFleet.caps(e)
        local a = FOFleet.availability(e)
        local free = a == "free" or a == "attached"
        if c.isTractor then
            tractors = tractors + 1
            if free then
                freeTractors = freeTractors + 1
                if strongest == nil or (c.powerHp or 0) > (FOFleet.caps(strongest).powerHp or 0) then
                    strongest = e
                end
            end
        elseif c.hasWork and not e.isMotorized then
            implements = implements + 1
            if free then
                freeImplements = freeImplements + 1
            end
        end
        if a == "driven" or a == "helper" then
            working = working + 1
        elseif a == "damaged" then
            damaged = damaged + 1
        end
    end
    local strongestHp = strongest ~= nil and FOFleet.caps(strongest).powerHp or nil
    local view = {
        kpis = {
            {label = T("mach_kpiFreeTractors"), value = string.format("%d / %d", freeTractors, tractors),
             sub = strongestHp ~= nil and T("mach_kpiStrongest", math.floor(strongestHp + 0.5)) or T("mach_kpiNoneFree"),
             color = freeTractors > 0 and "good" or "warn", icon = "tractor", progress = tractors > 0 and freeTractors / tractors or 0},
            {label = T("mach_kpiFreeImplements"), value = string.format("%d / %d", freeImplements, implements), sub = T("mach_kpiFreeImplementsSub"),
             color = "info", icon = "work", progress = implements > 0 and freeImplements / implements or 0},
            {label = T("mach_kpiWorking"), value = tostring(working), sub = T("mach_kpiWorkingSub"), color = "violet", icon = "user"},
            {label = T("mach_kpiDamaged"), value = tostring(damaged), sub = T("mach_kpiDamagedSub", F.formatPercent(FOFleet.ALERT_DAMAGE)),
             color = damaged > 0 and "bad" or "good", icon = "wrench"},
            {label = T("mach_kpiMachines"), value = tostring(#all), sub = T("mach_kpiTractorsImplements", tractors, implements), icon = "tractor"},
        },
        tabAction = {text = T("mach_availView", T("mach_availMode_" .. mode)), run = function(c)
            c.state.mode = (c.state.mode or 1) % #AVAIL_MODES + 1
            return true
        end},
    }
    if mode == "work" then
        return buildAvailWork(ctx, view, all)
    end
    local rows = {}
    for _, e in ipairs(all) do
        local badge, a = availBadge(e)
        local task, taskColor = FOFleet.taskText(e, helpers)
        local place = FOFleet.locate(e)
        table.insert(rows, {
            key = e.key,
            icon = machineIcon(e),
            dim = a == "damaged",
            cells = {
                name = e.name,
                role = {text = FOFleet.roleText(e), color = "dim"},
                avail = badge,
                task = {text = task, color = taskColor},
                place = {text = place.text, color = place.kind == "field" and "accent" or "text"},
                fuel = levelBar(e.fuel, true),
            },
            sort = {name = F.lower(e.name), role = F.lower(FOFleet.roleText(e)), avail = AVAIL_ORDER[a] or 9, task = F.lower(task),
                    place = F.lower(place.text), fuel = e.fuel or 2},
        })
    end
    view.columns = {
        {key = "name", title = T("mach_colName")},
        {key = "role", title = T("mach_colRole"), w = 145},
        {key = "avail", title = T("mach_colAvail"), w = 115, kind = "badge"},
        {key = "task", title = T("mach_colTask"), w = 190},
        {key = "place", title = T("mach_colPlace"), w = 120},
        {key = "fuel", title = T("mach_colFuel"), w = 80, kind = "bar"},
    }
    view.rows = rows
    view.sort = {key = "avail"}
    view.empty = T("mach_noMachines")
    view.detail = function(row) return availDetail(FOFleet.byKey(row.key), helpers) end
    return view
end

---------------------------------------------------------------------------------------------------------------------
-- location: every machine by place, distance and direction from the player; set it as the map target
---------------------------------------------------------------------------------------------------------------------

local LOC_FILTERS = {"all", "vehicles", "field", "away"}

local function locPasses(e, place, filter)
    if filter == "vehicles" then
        return e.rootKey == nil
    elseif filter == "field" then
        return place.kind == "field"
    elseif filter == "away" then
        return place.kind ~= "field" and place.kind ~= "building" and place.kind ~= "workshop"
    end
    return true
end

local function buildLocation(ctx)
    local all = FOFleet.getAll()
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = LOC_FILTERS[state.filter] or "all"
    local helpers = FOFleet.helpersByMachine()
    local target = g_currentMission ~= nil and g_currentMission.currentMapTargetHotspot or nil
    local rows = {}
    local onField, atYard, away, nearest, targetName = 0, 0, 0, nil, nil
    local px, pz = F.getPlayerPosition()
    for _, e in ipairs(all) do
        local place = FOFleet.locate(e, px, pz)
        if place.kind == "field" then
            onField = onField + 1
        elseif place.kind == "building" or place.kind == "workshop" then
            atYard = atYard + 1
        else
            away = away + 1
        end
        local hotspot = FOFleet.getHotspot(e)
        local isTarget = target ~= nil and hotspot == target
        if isTarget and e.rootKey == nil then
            targetName = e.name
        end
        if e.rootKey == nil and place.distance ~= nil and (nearest == nil or place.distance < nearest.place.distance) then
            nearest = {e = e, place = place}
        end
        if locPasses(e, place, filter) then
            table.insert(rows, {
                key = e.key,
                icon = machineIcon(e),
                cells = {
                    name = e.name,
                    place = {text = place.text, color = place.kind == "field" and "accent" or (place.kind == "open" and "dim" or "text")},
                    distance = place.distance ~= nil and F.formatDistance(place.distance) or {text = "-", color = "faint"},
                    direction = place.direction ~= nil and T("mach_dir_" .. place.direction) or "-",
                    status = statusBadge(e),
                    target = isTarget and {text = T("mach_targetMark"), color = "accent"} or {text = "", color = "faint"},
                },
                sort = {name = F.lower(e.name), place = F.lower(place.text), distance = place.distance or 1e9, direction = place.direction or "",
                        status = STATUS_ORDER[e.status] or 9, target = isTarget and 0 or 1},
            })
        end
    end
    return {
        kpis = {
            {label = T("mach_kpiOnField"), value = tostring(onField), sub = T("mach_kpiOnFieldSub"), color = "accent", icon = "field"},
            {label = T("mach_kpiAtYard"), value = tostring(atYard), sub = T("mach_kpiAtYardSub"), color = "good", icon = "home"},
            {label = T("mach_kpiAway"), value = tostring(away), sub = T("mach_kpiAwaySub"), color = away > 0 and "info" or "good", icon = "pin"},
            {label = T("mach_kpiNearest"), value = nearest ~= nil and F.formatDistance(nearest.place.distance) or "-",
             sub = nearest ~= nil and nearest.e.name or T("mach_kpiNoneFree"), icon = "search"},
            {label = T("mach_kpiTarget"), value = targetName ~= nil and T("mach_targetMark") or "-", sub = targetName or T("mach_kpiNoTarget"),
             color = targetName ~= nil and "accent" or "faint", icon = "flag"},
        },
        columns = {
            {key = "name", title = T("mach_colName")},
            {key = "place", title = T("mach_colPlace"), w = 210},
            {key = "distance", title = T("mach_colDistance"), w = 90, align = "right"},
            {key = "direction", title = T("mach_colDirection"), w = 70, align = "center"},
            {key = "status", title = T("mach_colStatus"), w = 150, kind = "badge"},
            {key = "target", title = T("mach_colTarget"), w = 80, align = "center"},
        },
        rows = rows,
        sort = {key = "distance"},
        empty = #all == 0 and T("mach_noMachines") or T("mach_noMatch"),
        detail = function(row)
            local e = FOFleet.byKey(row.key)
            local d = availDetail(e, helpers)
            if d ~= nil and e ~= nil then
                local place = FOFleet.locate(e, px, pz)
                if place.x ~= nil then
                    table.insert(d.lines, 4, {label = T("mach_coords"), value = string.format("%d / %d", math.floor(place.x + 0.5),
                        math.floor(place.z + 0.5)), color = "dim"})
                end
                while #d.lines > 13 do
                    table.remove(d.lines)
                end
                d.actions = {targetAction(e), mapAction(e), enterAction(e)}
                d.notes = T("mach_locationNote")
            end
            return d
        end,
        tabAction = {text = T("ui_filter", T("mach_locFilter_" .. filter)), run = function(c)
            c.state.filter = (c.state.filter or 1) % #LOC_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history: per machine from the server's fleet log (hours per month, use, repairs, value over time)
---------------------------------------------------------------------------------------------------------------------

local HISTORY_MODES = {"machines", "hours", "value"}

local function monthHours(h, key)
    local m = h ~= nil and h.months[key] or nil
    return m ~= nil and m.hours or 0
end

local function useShare(h)
    if h == nil or h.firstDay == nil or h.lastDay == nil or h.lastDay <= h.firstDay then
        return nil
    end
    return F.clamp(h.usedDays / (h.lastDay - h.firstDay), 0, 1)
end

local function historyDetail(e, h, ctx)
    local name = e ~= nil and e.name or (h ~= nil and h.name) or "?"
    if h == nil then
        return {title = name, icon = "clock", image = e ~= nil and e.image or nil, notes = T("mach_noHistoryYet"),
                actions = e ~= nil and {{text = T("mach_toFleet"), run = function(_, c) c.open("machines", "fleet", e.key) end}} or {}}
    end
    local months = FOFleetLog.lastMonths(12)
    local now, prev = months[#months], months[#months - 1]
    local lines = {}
    local function add(label, value, color)
        if #lines < 13 then
            table.insert(lines, {label = label, value = value, color = color})
        end
    end
    add(T("mach_firstSeen"), daysAgoText(h.firstDay))
    add(T("mach_loggedHours"), F.formatHours(h.hours))
    add(T("mach_thisLastMonth"), F.formatHours(monthHours(h, now.key)) .. "  ·  " .. F.formatHours(monthHours(h, prev.key)))
    local share = useShare(h)
    if share ~= nil then
        add(T("mach_useDays"), T("mach_useDaysValue", h.usedDays, h.lastDay - h.firstDay, F.formatPercent(share)), "info")
    end
    if h.fuel > 0 then
        local lph = (h.fuelHours > 0 and (h.rateFuel or 0) > 0) and (h.rateFuel / h.fuelHours) or nil
        add(T("mach_fuelUsed"), F.formatVolume(h.fuel) .. (lph ~= nil and ("  ·  " .. T("mach_lph", F.formatNumber(lph, 1))) or ""))
    end
    if h.jobs > 0 then
        add(T("mach_helperJobs"), T("mach_helperJobsValue", h.jobs, F.formatHours(h.jobHours)), "violet")
    end
    add(T("mach_repairs"), T("mach_countMoney", h.repairs, F.formatMoney(h.repairCost)), h.repairs > 0 and "warn" or "text")
    if h.repaints > 0 then
        add(T("mach_repaints"), T("mach_countMoney", h.repaints, F.formatMoney(h.repaintCost)))
    end
    if not h.leased and h.firstValue ~= nil then
        add(T("mach_valueThenNow"), F.formatMoney(h.firstValue) .. "  >  " .. F.formatMoney(h.lastValue or 0), "accent")
        local spanMonths = (h.lastDay - h.firstDay) / math.max(1, F.now().daysPerPeriod or 1)
        if spanMonths >= 1 then
            add(T("mach_lossPerMonth"), F.formatMoney(((h.firstValue or 0) - (h.lastValue or 0)) / spanMonths))
        end
    end
    if h.bought ~= nil then
        add(T("mach_ev_" .. h.bought.k, F.formatMoney(h.bought.pr or 0)), daysAgoText(h.bought.day))
    end
    if h.sold ~= nil then
        add(T("mach_ev_" .. h.sold.k, F.formatMoney(h.sold.v or 0)), daysAgoText(h.sold.day), "warn")
    end
    local bars = {}
    for _, m in ipairs(months) do
        table.insert(bars, {value = monthHours(h, m.key), label = F.periodName(m.p, true), color = m.current and "accent" or "info"})
    end
    -- the newest events while there is room (the chart takes the place of the notes)
    for _, ev in ipairs(FOFleetLog.machineEvents(h, 3)) do
        add(daysAgoText(ev.day), FOFleetLog.eventText(ev), "dim")
    end
    local actions = {}
    if e ~= nil then
        table.insert(actions, {text = T("mach_toFleet"), run = function(_, c) c.open("machines", "fleet", e.key) end})
        table.insert(actions, mapAction(e))
    end
    return {
        title = name,
        sub = e ~= nil and e.category or T("mach_soldMachine"),
        image = e ~= nil and e.image or nil,
        icon = "clock",
        badge = h.sold ~= nil and {text = T("mach_ev_short_" .. h.sold.k), color = "warn"} or nil,
        lines = lines,
        chart = {title = T("mach_chartMachine"), bars = bars},
        actions = actions,
    }
end

local function buildHistory(ctx)
    local state = ctx.state
    state.mode = state.mode or 1
    local mode = HISTORY_MODES[state.mode] or "machines"
    local farmId = ctx.farmId
    local history = FOFleetLog.getHistory(farmId)
    local months24 = FOFleetLog.farmMonths(farmId, 24)
    local months = {}
    for i = 13, 24 do
        table.insert(months, months24[i])
    end
    local now, prev = months[#months], months[#months - 1]
    local all = FOFleet.getAll()
    -- repairs of the last 12 months
    local dpp = math.max(1, F.now().daysPerPeriod or 1)
    local since = (F.now().monotonicDay or 0) - 12 * dpp
    local repairs, repairCost = 0, 0
    for _, ev in ipairs(FOFleetLog.getEvents(farmId)) do
        if ev.k == "repair" and (ev.day or 0) >= since then
            repairs = repairs + 1
            repairCost = repairCost + (ev.pr or 0)
        end
    end
    local usedSum, usedCount = 0, 0
    for _, h in pairs(history) do
        local share = useShare(h)
        if share ~= nil and h.sold == nil then
            usedSum = usedSum + share
            usedCount = usedCount + 1
        end
    end
    local firstValue, lastValue = nil, months[#months].value
    for _, m in ipairs(months) do
        if firstValue == nil and m.value > 0 then
            firstValue = m.value
        end
    end
    local view = {
        kpis = {
            {label = T("mach_kpiMonthHours"), value = F.formatHours(now.hours), sub = T("mach_kpiLastMonth", F.formatHours(prev.hours)),
             color = "accent", icon = "clock"},
            {label = T("mach_kpiHelperHours"), value = F.formatHours(now.helperHours), sub = T("mach_kpiHelperHoursSub"), color = "violet",
             icon = "user"},
            {label = T("mach_kpiUse"), value = usedCount > 0 and F.formatPercent(usedSum / usedCount) or "-", sub = T("mach_kpiUseSub"),
             color = "info", icon = "work", progress = usedCount > 0 and usedSum / usedCount or 0},
            {label = T("mach_kpiRepairs12"), value = F.formatMoney(repairCost), sub = T("mach_kpiRepairs12Sub", repairs),
             color = repairs > 0 and "warn" or "good", icon = "wrench"},
            {label = T("mach_kpiValueChange"), value = firstValue ~= nil and F.formatSignedMoney(lastValue - firstValue) or "-",
             sub = T("mach_kpiValueChangeSub"), color = (firstValue ~= nil and lastValue < firstValue) and "warn" or "good", icon = "coins"},
        },
        empty = T("mach_noHistory"),
        tabAction = {text = T("mach_historyView", T("mach_historyMode_" .. mode)), run = function(c)
            c.state.mode = (c.state.mode or 1) % #HISTORY_MODES + 1
            return true
        end},
    }
    if mode == "hours" or mode == "value" then
        local bars = {}
        for _, m in ipairs(months24) do
            if mode == "hours" then
                table.insert(bars, {value = m.hours, value2 = m.helperHours, label = F.periodName(m.p, true),
                                    text = F.formatNumber(m.hours, 0), current = m.current})
            else
                table.insert(bars, {value = m.value, label = F.periodName(m.p, true), text = shortMoney(m.value), current = m.current,
                                    color = "good"})
            end
        end
        view.main = "chart"
        view.rows = {}
        view.columns = {}
        view.empty = nil
        view.chart = {title = T("mach_chart_" .. mode), legend = T("mach_chartLegend_" .. mode), bars = bars,
                      format = mode == "value" and shortMoney or function(v) return F.formatNumber(v, 0) end}
        local lines = {}
        for i = #months, math.max(1, #months - 5), -1 do
            local m = months[i]
            table.insert(lines, {label = F.periodName(m.p) .. "  ·  " .. T("mach_year", m.y),
                value = mode == "value" and F.formatMoney(m.value) or (F.formatHours(m.hours) .. "  ·  " .. F.formatVolume(m.fuel))})
        end
        view.summary = {title = T("mach_chart_" .. mode), icon = "clock", lines = lines, notes = T("mach_historyNote")}
        return view
    end
    local rows, details = {}, {}
    local inFleet = {}
    local function addRow(key, e, h)
        local share = useShare(h)
        local name = e ~= nil and e.name or (h ~= nil and h.name) or "?"
        local sold = h ~= nil and h.sold ~= nil and e == nil
        local change = (h ~= nil and not h.leased and h.firstValue ~= nil) and ((h.lastValue or 0) - h.firstValue) or nil
        details[key] = {e = e, h = h}
        table.insert(rows, {
            key = key,
            icon = e ~= nil and machineIcon(e) or "tractor",
            dim = sold or h == nil,
            cells = {
                name = sold and {text = name .. "  (" .. T("mach_ev_short_" .. h.sold.k) .. ")", color = "dim"} or name,
                month = h ~= nil and F.formatHours(monthHours(h, now.key)) or {text = "-", color = "faint"},
                logged = h ~= nil and F.formatHours(h.hours) or {text = "-", color = "faint"},
                use = share ~= nil and {value = share, text = F.formatPercent(share), color = "info"} or {value = 0, text = "-", color = "faint"},
                repairs = (h ~= nil and h.repairs > 0) and T("mach_countMoney", h.repairs, shortMoney(h.repairCost)) or {text = "-", color = "faint"},
                value = e ~= nil and valueCell(e) or (sold and F.formatMoney(h.sold.v or 0) or "-"),
                change = change ~= nil and {text = F.formatSignedMoney(change), color = change < 0 and "warn" or "good"} or {text = "-", color = "faint"},
            },
            sort = {name = F.lower(name), month = h ~= nil and monthHours(h, now.key) or -1, logged = h ~= nil and h.hours or -1,
                    use = share or -1, repairs = h ~= nil and h.repairCost or 0, value = e ~= nil and (e.value or 0) or 0, change = change or 0},
        })
    end
    for _, e in ipairs(all) do
        local uid = FOFleetLog.uidOf(e)
        local h = uid ~= nil and history[uid] or nil
        if uid ~= nil then
            inFleet[uid] = true
        end
        addRow(e.key, e, h)
    end
    for uid, h in pairs(history) do
        if not inFleet[uid] and h.sold ~= nil then
            addRow("gone_" .. tostring(uid), nil, h)
        end
    end
    view.columns = {
        {key = "name", title = T("mach_colName")},
        {key = "month", title = T("mach_colThisMonth"), w = 90, align = "right"},
        {key = "logged", title = T("mach_colLogged"), w = 90, align = "right"},
        {key = "use", title = T("mach_colUse"), w = 120, kind = "bar"},
        {key = "repairs", title = T("mach_colRepairs"), w = 110, align = "right"},
        {key = "value", title = T("mach_colValue"), w = 110, align = "right"},
        {key = "change", title = T("mach_colChange"), w = 110, align = "right"},
    }
    view.rows = rows
    view.sort = {key = "month", desc = true}
    view.detail = function(row)
        local d = details[row.key]
        return d ~= nil and historyDetail(d.e, d.h, ctx) or nil
    end
    return view
end

FarmOps.registerModule({
    id = "machines",
    tabs = {
        {id = "fleet", build = buildFleet},
        {id = "availability", build = buildAvailability},
        {id = "location", build = buildLocation},
        {id = "attention", build = buildAttention},
        {id = "service", build = buildService},
        {id = "helpers", build = buildHelpers},
        {id = "history", build = buildHistory},
        {id = "costs", build = buildCosts},
    },
})
