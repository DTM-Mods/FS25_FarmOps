-- FOHud: the small FarmOps panel on the game screen (Settings > HUD: on/off, place, size, what it shows).
--   header   : FARMOPS, unread notifications
--   money    : the farm's balance
--   alerts   : the most urgent alert, "+ n more"
--   field    : the field under the player (or their vehicle): crop and growth, what it needs, Precision Farming soil
--   machine  : what the machine the player drives does now: working / driving, spraying which product at which rate,
--              harvesting into which tank and how full, sowing which crop, the attached implements (setting hudxMachine)
--   next job : the nearest own field that needs attention now, its distance and direction (setting hudxNearestJob)
-- Drawn with Overlay (our sheet's white cell, tinted) and renderText. Sizes are pixels of a 1080 px high screen times
-- the HUD size setting.
--
-- Game API of the machine part (VS = game source scratchpad/gs/dataS/scripts, file:line; INF = inferred):
--   g_localPlayer:getCurrentVehicle()                                     VS AISystem.lua:679-681
--   vehicle:getRootVehicle(), :getChildVehicles(), :getLastSpeed() (km/h), :getFullName(), :getIsAIActive(),
--   :getIsLowered(default)                                                VS Vehicle.lua:3010, 3022, 2587, 4123, 3926, 2696
--   vehicle:getIsTurnedOn()                                               VS TurnOnVehicle.lua:488
--   vehicle:getFillUnits(), :getFillUnitFillLevel(i), :getFillUnitCapacity(i), :getFillUnitFillType(i)
--                                                                           VS FillUnit.lua:822, 884, 846, 910
--   spec_combine.fillUnitIndex (capacity math.huge = no tank, it overloads)  VS Combine.lua:333-342, 1443
--   spec_sprayer, vehicle:getSprayerFillUnitIndex(), spec.usageScale.default / .fillTypeScales[ft],
--   g_sprayTypeManager:getSprayTypeByFillTypeIndex(ft).litersPerSecond    VS Sprayer.lua:193-208, 648-679, 778
--     rate = scale x litersPerSecond x 36000 l/ha: from Sprayer:getSprayerUsage (usage per second at the speed limit
--     over the work width), so it is the nominal rate at working speed: INF
--   spec_sowingMachine.seeds[spec.currentSeed] (fruit type index), spec.fillUnitIndex   VS SowingMachine.lua:228, 331, 466-468
--   the specs spec_plow / spec_cultivator / spec_mower / ... name the kind of work: VS file names (fields INF)

FOHud = {}
FOHud.WIDTH = 300
FOHud.FIELD_INTERVAL = 1000
FOHud.MACHINE_INTERVAL = 500
FOHud.JOB_INTERVAL = 2000
FOHud.TOP_RIGHT = 0.76      -- top edge: below the game's side messages (SideNotification.lua: at most 5 lines)
FOHud.OPACITY = 0.92
FOHud.INPUT_CONTEXT = "FARMOPS_HUD_MOVE"

local T = function(key, ...) return FarmOps.text(key, ...) end

FOSettings.register({key = "hudxMachine", kind = "bool", default = true, group = "hud"})
FOSettings.register({key = "hudxNearestJob", kind = "bool", default = true, group = "hud"})

function FOHud.reset()
    FOHud.fieldTimer = 0
    FOHud.machineTimer = 0
    FOHud.jobTimer = 0
    FOHud.field = nil
    FOHud.machine = nil
    FOHud.job = nil
    FOHud.panel = nil           -- {x, top, w, h} of the panel as last drawn, nil while it is hidden
    FOHud.grab = nil            -- {dx, dy, x, y} while the player drags it
    FOHud.movePending = false
    FOHud.moving = false
end
FOHud.reset()

local function getBox()
    if FOHud.box == nil and Overlay ~= nil and FOScreen ~= nil then
        local overlay = Overlay.new(FarmOps.MOD_DIR .. FOScreen.SHEET, 0, 0, 1, 1)
        local c, inset, size = FOScreen.CELL, FOScreen.INSET, FOScreen.SHEET_SIZE
        if overlay.setUVs ~= nil and GuiUtils ~= nil then
            -- "solid": the first cell
            overlay:setUVs(GuiUtils.getUVs({inset, inset, c - 2 * inset, c - 2 * inset}, {size, size}))
        end
        FOHud.box = overlay
    end
    return FOHud.box
end

local function rect(x, y, w, h, role, alpha)
    local box = getBox()
    if box == nil then
        return
    end
    box:setPosition(x, y)
    box:setDimension(w, h)
    box:setColor(FarmOps.getColor(role, alpha))
    box:render()
end

local function text(x, y, size, value, role, alpha, bold, align)
    if renderText == nil then
        return
    end
    setTextBold(bold == true)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextColor(FarmOps.getColor(role, alpha))
    renderText(x, y, size, tostring(value or ""))
end

-- cuts a text to at most n bytes without splitting a UTF-8 character
local function shorten(value, n)
    value = tostring(value or "")
    if #value <= n then
        return value
    end
    local cut = n - 2
    while cut > 1 do
        local byte = string.byte(value, cut + 1)
        if byte == nil or byte < 128 or byte >= 192 then
            break
        end
        cut = cut - 1
    end
    return string.sub(value, 1, cut) .. ".."
end
FOHud.shorten = shorten

---------------------------------------------------------------------------------------------------------------------
-- The machine the player drives
---------------------------------------------------------------------------------------------------------------------

-- the first spec found names the work (a fertilizing seeder sows; its fertilizer shows as a second product)
FOHud.KINDS = {
    {spec = "spec_combine", kind = "harvest"},
    {spec = "spec_sowingMachine", kind = "sow"},
    {spec = "spec_sprayer", kind = "spray"},
    {spec = "spec_plow", kind = "plow"},
    {spec = "spec_cultivator", kind = "cultivate"},
    {spec = "spec_weeder", kind = "weed"},
    {spec = "spec_roller", kind = "roll"},
    {spec = "spec_mulcher", kind = "mulch"},
    {spec = "spec_stonePicker", kind = "stones"},
    {spec = "spec_fruitPreparer", kind = "topping"},
    {spec = "spec_mower", kind = "mow"},
    {spec = "spec_tedder", kind = "ted"},
    {spec = "spec_windrower", kind = "windrow"},
    {spec = "spec_baler", kind = "bale"},
    {spec = "spec_forageWagon", kind = "collect"},
    {spec = "spec_cutter", kind = "header"},
    {spec = "spec_trailer", kind = "load"},
}
local SPREAD = {FERTILIZER = true, LIME = true, MANURE = true}

local function fillTypeOk(ft)
    return ft ~= nil and ft > 0 and (FillType == nil or FillType.UNKNOWN == nil or ft ~= FillType.UNKNOWN)
end

-- level, capacity, fill type of a fill unit (capacity nil = no tank of its own)
local function fillOf(v, index)
    if index == nil or v.getFillUnitFillLevel == nil or v.getFillUnitCapacity == nil then
        return nil
    end
    local level = v:getFillUnitFillLevel(index)
    local cap = v:getFillUnitCapacity(index)
    local ft = v.getFillUnitFillType ~= nil and v:getFillUnitFillType(index) or nil
    if level == nil then
        return nil
    end
    if cap == nil or cap <= 0 or cap == math.huge or cap > 1e9 then
        cap = nil
    end
    return level, cap, ft
end

-- the first fill unit that holds something (trailers, balers, forage wagons)
local function firstFill(v)
    local units = v.getFillUnits ~= nil and v:getFillUnits() or nil
    if type(units) ~= "table" then
        return nil
    end
    for i = 1, #units do
        local level, cap, ft = fillOf(v, i)
        if level ~= nil and cap ~= nil then
            return level, cap, ft
        end
    end
    return nil
end

-- nominal spray rate (l/ha) of a sprayer for a fill type, or nil
local function sprayRate(v, ft)
    local spec = v.spec_sprayer
    if spec == nil or not fillTypeOk(ft) or g_sprayTypeManager == nil or g_sprayTypeManager.getSprayTypeByFillTypeIndex == nil then
        return nil
    end
    local sprayType = g_sprayTypeManager:getSprayTypeByFillTypeIndex(ft)
    local lps = sprayType ~= nil and sprayType.litersPerSecond or nil
    local usage = spec.usageScale
    local scale = usage ~= nil and ((usage.fillTypeScales ~= nil and usage.fillTypeScales[ft]) or usage.default) or 1
    if lps == nil or lps <= 0 then
        return nil
    end
    return scale * lps * 36000
end

-- what one vehicle of the combination does: {kind, name, active, product, rate, level, cap, extra}
local function describe(v, speed, isRoot)
    local kind = nil
    for _, k in ipairs(FOHud.KINDS) do
        if v[k.spec] ~= nil then
            kind = k.kind
            break
        end
    end
    local d = {vehicle = v, kind = kind, name = v.getFullName ~= nil and v:getFullName() or "?"}
    local turnedOn = v.getIsTurnedOn ~= nil and v:getIsTurnedOn() == true
    local lowered = not isRoot and v.getIsLowered ~= nil and v:getIsLowered(false) == true
    d.active = turnedOn or (lowered and speed > 0.5)
    if kind == "harvest" then
        local spec = v.spec_combine
        local level, cap, ft = fillOf(v, spec.fillUnitIndex)
        if level ~= nil then
            d.level, d.cap = level, cap
            d.product = fillTypeOk(ft) and FarmOps.getFillTypeTitle(ft) or nil
            d.overload = cap == nil
        end
    elseif kind == "spray" then
        local spec = v.spec_sprayer
        local index = v.getSprayerFillUnitIndex ~= nil and v:getSprayerFillUnitIndex() or spec.fillUnitIndex
        local level, cap, ft = fillOf(v, index)
        if level ~= nil then
            d.level, d.cap = level, cap
            if fillTypeOk(ft) then
                d.product = FarmOps.getFillTypeTitle(ft)
                d.rate = sprayRate(v, ft)
                local name = FarmOps.getFillTypeName(ft)
                if name ~= nil and SPREAD[string.upper(name)] then
                    d.kind = "spread"
                end
            end
        end
    elseif kind == "sow" then
        local spec = v.spec_sowingMachine
        local fruit = spec.seeds ~= nil and spec.currentSeed ~= nil and spec.seeds[spec.currentSeed] or nil
        local crop = fruit ~= nil and FOCrops ~= nil and FOCrops.byIndex ~= nil and FOCrops.byIndex(fruit) or nil
        d.product = crop ~= nil and crop.title or nil
        local level, cap = fillOf(v, spec.fillUnitIndex)
        if level ~= nil then
            d.level, d.cap = level, cap
        end
        if v.spec_sprayer ~= nil then
            local index = v.getSprayerFillUnitIndex ~= nil and v:getSprayerFillUnitIndex() or v.spec_sprayer.fillUnitIndex
            local fLevel, _, fft = fillOf(v, index)
            if fLevel ~= nil and fLevel > 0 and fillTypeOk(fft) then
                d.extra = FarmOps.getFillTypeTitle(fft)
            end
        end
    elseif kind == "load" or kind == "bale" or kind == "collect" or kind == "stones" then
        local level, cap, ft = firstFill(v)
        if level ~= nil then
            d.level, d.cap = level, cap
            d.product = fillTypeOk(ft) and level > 0 and FarmOps.getFillTypeTitle(ft) or nil
        end
    end
    return d
end

-- the machine the local player sits in: {name, speed, ai, parts = {describe...}, working = part or nil}
function FOHud.readMachine()
    local vehicle = g_localPlayer ~= nil and g_localPlayer.getCurrentVehicle ~= nil and g_localPlayer:getCurrentVehicle() or nil
    if vehicle == nil then
        return nil
    end
    local root = vehicle.getRootVehicle ~= nil and vehicle:getRootVehicle() or vehicle
    root = root or vehicle
    local speed = root.getLastSpeed ~= nil and root:getLastSpeed() or 0
    local m = {name = root.getFullName ~= nil and root:getFullName() or "?", speed = speed,
               ai = root.getIsAIActive ~= nil and root:getIsAIActive() == true, parts = {}, attached = {}}
    for _, v in ipairs(FOMapLayers.childrenOf(root)) do
        local d = describe(v, speed, v == root)
        if v ~= root then
            table.insert(m.attached, d.name)
        end
        if d.kind ~= nil then
            table.insert(m.parts, d)
            if d.active and m.working == nil and d.kind ~= "load" and d.kind ~= "header" then
                m.working = d
            end
        end
    end
    return m
end

local function fillText(d)
    if d.overload then
        return T("hudx_overload")
    end
    if d.level == nil or d.cap == nil then
        return nil
    end
    return FarmOps.formatPercent(d.level / d.cap) .. "  ·  " .. FarmOps.formatVolumeShort(d.level)
end

local function machineLines(lines, m)
    table.insert(lines, {kind = "rule"})
    table.insert(lines, {kind = "title", text = shorten(m.name, 34)})
    local status, color
    if m.working ~= nil then
        status, color = T("hudx_kind_" .. m.working.kind), "good"
    elseif m.ai then
        status, color = T("hudx_helper"), "good"
    elseif m.speed > 0.5 then
        status, color = T("hudx_driving"), "info"
    else
        status, color = T("hudx_stopped"), "dim"
    end
    if m.speed > 0.5 then
        status = status .. "  ·  " .. T("hudx_speed", math.floor(m.speed + 0.5))
    end
    table.insert(lines, {kind = "pair", label = T("hudx_status"), value = status, color = color})
    local shown = 0
    for _, d in ipairs(m.parts) do
        if shown < 2 and (d.product ~= nil or d.level ~= nil or d.overload) and d.kind ~= "header" then
            shown = shown + 1
            local parts = {}
            if d.rate ~= nil then
                table.insert(parts, T("hudx_rate", FarmOps.formatNumber(d.rate, 0)))
            end
            local fill = fillText(d)
            if fill ~= nil then
                table.insert(parts, fill)
            end
            local label = d.product or T("hudx_kind_" .. d.kind)
            if d.kind == "harvest" and d.product ~= nil then
                label = T("hudx_harvestInto", d.product)
            elseif d.kind == "sow" and d.product ~= nil then
                label = T("hudx_sowing", d.product)
            end
            table.insert(lines, {kind = "pair", label = shorten(label, 22), value = table.concat(parts, "  ·  "),
                                 color = d.active and "accent" or "text"})
            if d.cap ~= nil and d.level ~= nil then
                local share = d.level / d.cap
                local barColor = "info"
                if d.kind == "harvest" or d.kind == "load" or d.kind == "collect" or d.kind == "bale" then
                    barColor = share > 0.9 and "bad" or (share > 0.75 and "warn" or "good")
                else
                    barColor = share < 0.1 and "bad" or (share < 0.25 and "warn" or "info")
                end
                table.insert(lines, {kind = "bar", value = share, color = barColor})
            end
            if d.extra ~= nil then
                table.insert(lines, {kind = "small", text = shorten(T("hudx_withFertilizer", d.extra), 44), color = "dim"})
            end
        end
    end
    if #m.attached > 0 then
        table.insert(lines, {kind = "small", text = shorten(T("hudx_attached", table.concat(m.attached, ", ")), 46), color = "dim"})
    end
end

---------------------------------------------------------------------------------------------------------------------
-- The nearest job
---------------------------------------------------------------------------------------------------------------------

function FOHud.findJob(x, z)
    if x == nil or FOFields == nil or FOMapLayers == nil then
        return nil
    end
    local best, bestD = nil, nil
    for _, info in ipairs(FOFields.getOwn()) do
        local need = FOMapLayers.urgentNeed(info)
        local d = need ~= nil and FarmOps.distance(x, z, info.x, info.z) or nil
        if d ~= nil and (bestD == nil or d < bestD) then
            best, bestD = {info = info, need = need, distance = d, direction = FOMapLayers.direction(x, z, info.x, info.z)}, d
        end
    end
    return best
end

local function jobLines(lines, job)
    local here = FOHud.field ~= nil and FOHud.field.field ~= nil and FOHud.field.field.id == job.info.id
    local where = here and T("hudx_here") or (FarmOps.formatDistance(job.distance) .. " " .. job.direction)
    table.insert(lines, {kind = "rule"})
    table.insert(lines, {kind = "pair", label = T("hudx_nextJob"), value = FOFields.displayName(job.info) .. "  ·  " .. where,
                         color = "warn"})
    table.insert(lines, {kind = "small", text = shorten(FOFields.needText(job.need), 46), color = "warn"})
end

---------------------------------------------------------------------------------------------------------------------
-- Place and moving it with the mouse
---------------------------------------------------------------------------------------------------------------------

-- left and top edge of the panel (w, h = its size, shares of the screen), always whole on the screen
function FOHud.place(settings, w, h)
    local pos = settings.hudPosition
    local x, top = 1 - 0.012 - w, FOHud.TOP_RIGHT
    if pos == "custom" and settings.hudX ~= nil and settings.hudTop ~= nil then
        x, top = settings.hudX, settings.hudTop
    elseif pos == "topLeft" then
        x, top = 0.012, 0.70
    elseif pos == "centerLeft" then
        x, top = 0.012, 0.5 + h / 2
    elseif pos == "centerRight" then
        top = 0.5 + h / 2
    end
    return FarmOps.clamp(x, 0, math.max(0, 1 - w)), FarmOps.clamp(top, math.min(h, 1), 1)
end

local function isMenuOpen()
    return g_gui ~= nil and g_gui.getIsGuiVisible ~= nil and g_gui:getIsGuiVisible()
end

-- Settings > HUD > Position > Move with the mouse: moving starts in update(), once the window is gone
function FOHud.requestMove()
    FOHud.movePending = true
    if FOScreen.getIsOpen() then
        FOScreen.instance:close()
    end
end

local function startMove()
    FOHud.movePending = false
    if g_inputBinding == nil then
        return
    end
    FOHud.moving = true
    g_inputBinding:setContext(FOHud.INPUT_CONTEXT, true, false)
    local _, eventId = g_inputBinding:registerActionEvent(InputAction.MENU_BACK, FOHud, FOHud.stopMove, false, true, false, true)
    if eventId ~= nil then
        g_inputBinding:setActionEventTextVisibility(eventId, false)
    end
    g_inputBinding:setShowMouseCursor(true)
end

function FOHud.stopMove()
    FOHud.grab = nil
    FOHud.movePending = false
    if FOHud.moving then
        FOHud.moving = false
        g_inputBinding:revertContext(true)
        g_inputBinding:setShowMouseCursor(false)
    end
end

-- from the mod event listener; also works with the cursor another mod shows
function FOHud.mouseEvent(posX, posY, isDown, isUp, button)
    local panel = FOHud.panel
    if panel == nil or isMenuOpen() or g_inputBinding == nil or not g_inputBinding:getShowMouseCursor() then
        FOHud.grab = nil
        return
    end
    if isDown and button == Input.MOUSE_BUTTON_RIGHT then
        FOHud.stopMove()
    elseif isDown and button == Input.MOUSE_BUTTON_LEFT then
        if posX >= panel.x and posX <= panel.x + panel.w and posY <= panel.top and posY >= panel.top - panel.h then
            FOHud.grab = {dx = panel.x - posX, dy = panel.top - posY, x = posX, y = posY}
        end
    elseif isUp and button == Input.MOUSE_BUTTON_LEFT then
        FOHud.grab = nil
    elseif FOHud.grab ~= nil and (posX ~= FOHud.grab.x or posY ~= FOHud.grab.y) then
        local settings = FarmOps.settings
        settings.hudX, settings.hudTop = posX + FOHud.grab.dx, posY + FOHud.grab.dy
        FOSettings.set("hudPosition", "custom")
        settings.hudX, settings.hudTop = FOHud.place(settings, panel.w, panel.h)
    end
end

---------------------------------------------------------------------------------------------------------------------

function FOHud.update(dt)
    if not FarmOps.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    if isMenuOpen() then
        if FOHud.moving then
            FOHud.stopMove()
        end
    elseif FOHud.movePending then
        startMove()
    end
    local settings = FarmOps.settings or {}
    local hudOn = settings.hudEnabled ~= false
    FOHud.fieldTimer = FOHud.fieldTimer - dt
    if FOHud.fieldTimer <= 0 then
        FOHud.fieldTimer = FOHud.FIELD_INTERVAL
        if hudOn and settings.hudField ~= false then
            local x, z = FarmOps.getPlayerPosition()
            FOHud.field = x ~= nil and FOFields.at(x, z) or nil
        else
            FOHud.field = nil
        end
    end
    FOHud.machineTimer = FOHud.machineTimer - dt
    if FOHud.machineTimer <= 0 then
        FOHud.machineTimer = FOHud.MACHINE_INTERVAL
        FOHud.machine = hudOn and settings.hudxMachine ~= false and FOHud.readMachine() or nil
    end
    FOHud.jobTimer = FOHud.jobTimer - dt
    if FOHud.jobTimer <= 0 then
        FOHud.jobTimer = FOHud.JOB_INTERVAL
        if hudOn and settings.hudxNearestJob ~= false and FarmOps.hasFarm() then
            local x, z = FarmOps.getPlayerPosition()
            FOHud.job = FOHud.findJob(x, z)
        else
            FOHud.job = nil
        end
    end
end

-- the lines to draw: {kind, ...}
local function collectLines(settings)
    local lines = {}
    if settings.hudMoney ~= false and FarmOps.hasFarm() then
        table.insert(lines, {kind = "pair", label = T("hud_balance"), value = FarmOps.formatMoney(FarmOps.getBalance()),
            color = "accent"})
    end
    if settings.hudAlerts ~= false and FarmOps.hasFarm() then
        local alerts = FOData.getAlerts()
        local important = {}
        for _, alert in ipairs(alerts) do
            if alert.severity >= FOData.SEVERITY_WARN then
                table.insert(important, alert)
            end
        end
        if #important > 0 then
            table.insert(lines, {kind = "alert", text = important[1].title,
                color = FOData.severityColor(important[1].severity)})
            if #important > 1 then
                table.insert(lines, {kind = "small", text = T("hud_moreAlerts", #important - 1), color = "dim"})
            end
        else
            table.insert(lines, {kind = "small", text = T("hud_allGood"), color = "good"})
        end
    end
    local field = FOHud.field
    if field ~= nil and field.field ~= nil then
        local info = field.field
        table.insert(lines, {kind = "rule"})
        local owner = info.isOwn and "" or ("  ·  " .. FOFields.ownerName(info))
        table.insert(lines, {kind = "title", text = FOFields.displayName(info) .. "  ·  " .. FarmOps.formatArea(info.areaHa, 1) .. owner})
        local crop = field.crop ~= nil and field.crop.title or "-"
        table.insert(lines, {kind = "pair", label = crop, value = field.growthText or "", color = FOFields.growthColor(field.growthKind)})
        if field.crop ~= nil and field.growthKind == "growing" then
            table.insert(lines, {kind = "bar", value = field.growthFraction or 0, color = "good"})
        end
        if info.notFarmed then
            table.insert(lines, {kind = "small", text = T("fld_notFarmed"), color = "faint"})
        elseif info.isOwn then
            local needs = FOFields.computeNeeds({id = info.id, crop = field.crop, growthKind = field.growthKind,
                growthFraction = field.growthFraction, spray = field.spray, sprayMax = field.sprayMax,
                needsLime = field.needsLime, needsPlow = field.needsPlow, needsRolling = field.needsRolling,
                hasWeeds = field.hasWeeds, hasStones = field.hasStones, groundType = field.groundType})
            if #needs > 0 then
                local names = {}
                for i = 1, math.min(3, #needs) do
                    table.insert(names, FOFields.needText(needs[i]))
                end
                table.insert(lines, {kind = "small", text = T("hud_needs", table.concat(names, ", ")), color = "warn"})
            else
                table.insert(lines, {kind = "small", text = T("hud_noNeeds"), color = "good"})
            end
            if field.sprayMax ~= nil and field.sprayMax > 0 then
                table.insert(lines, {kind = "pair", label = T("hud_fertilizer"),
                    value = string.format("%d / %d", field.spray or 0, field.sprayMax), color = "text"})
            end
            local pf = FOPF.describe(field.pf)
            if pf ~= nil then
                table.insert(lines, {kind = "small", text = pf, color = "info"})
            end
        end
    end
    if FOHud.machine ~= nil and settings.hudxMachine ~= false then
        machineLines(lines, FOHud.machine)
    end
    if FOHud.job ~= nil and settings.hudxNearestJob ~= false then
        jobLines(lines, FOHud.job)
    end
    return lines
end
FOHud.collectLines = collectLines

function FOHud.draw()
    FOHud.panel = nil
    if not FarmOps.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    local settings = FarmOps.settings or {}
    if settings.hudEnabled == false then
        return
    end
    if isMenuOpen() and not settings.hudInMenus then
        return
    end
    local mission = g_currentMission
    if mission == nil or (mission.hud ~= nil and mission.hud.getIsVisible ~= nil and not mission.hud:getIsVisible()) then
        return
    end
    if renderText == nil then
        return
    end
    local lines = collectLines(settings)
    if FOHud.moving then
        table.insert(lines, 1, {kind = "small", text = T("hudx_moveHint"), color = "accent"})
    end
    local scale = settings.hudScale or 1
    local uy = scale / 1080
    local aspect = (g_screenWidth ~= nil and g_screenHeight ~= nil and g_screenHeight > 0) and (g_screenWidth / g_screenHeight) or (16 / 9)
    local ux = uy / aspect
    local w = FOHud.WIDTH * ux
    local pad = 10
    -- height
    local h = 30
    for _, line in ipairs(lines) do
        if line.kind == "rule" then
            h = h + 10
        elseif line.kind == "bar" then
            h = h + 12
        elseif line.kind == "title" then
            h = h + 24
        else
            h = h + 21
        end
    end
    h = h + pad
    local x, top = FOHud.place(settings, w, h * uy)
    FOHud.panel = {x = x, top = top, w = w, h = h * uy}
    local bottom = top - h * uy
    rect(x, bottom, w, h * uy, "bg", FOHud.OPACITY)
    rect(x, bottom, 3 * ux, h * uy, "accent", 1)
    -- header
    local y = top - 22 * uy
    text(x + pad * ux, y, 12 * uy, FarmOps.text("ui_brand"), "accent", 1, true)
    local unread = FONotify ~= nil and FONotify.getUnreadCount() or 0
    if unread > 0 then
        text(x + w - pad * ux, y, 12 * uy, FarmOps.text("hud_unread", unread), "dim", 1, false, RenderText.ALIGN_RIGHT)
    else
        text(x + w - pad * ux, y, 12 * uy, FarmOps.formatClock(FarmOps.now()), "dim", 1, false, RenderText.ALIGN_RIGHT)
    end
    y = y - 8 * uy
    for _, line in ipairs(lines) do
        if line.kind == "rule" then
            rect(x + pad * ux, y - 4 * uy, w - 2 * pad * ux, 1 * uy, "line", 1)
            y = y - 10 * uy
        elseif line.kind == "bar" then
            rect(x + pad * ux, y - 8 * uy, w - 2 * pad * ux, 5 * uy, "line", 1)
            rect(x + pad * ux, y - 8 * uy, (w - 2 * pad * ux) * FarmOps.clamp(line.value, 0, 1), 5 * uy, line.color or "accent", 1)
            y = y - 12 * uy
        elseif line.kind == "title" then
            y = y - 20 * uy
            text(x + pad * ux, y, 15 * uy, line.text, "text", 1, true)
            y = y - 4 * uy
        elseif line.kind == "pair" then
            y = y - 18 * uy
            text(x + pad * ux, y, 14 * uy, line.label, "dim", 1, false)
            text(x + w - pad * ux, y, 14 * uy, line.value, line.color or "text", 1, true, RenderText.ALIGN_RIGHT)
            y = y - 3 * uy
        elseif line.kind == "alert" then
            y = y - 18 * uy
            text(x + pad * ux, y, 14 * uy, line.text, line.color or "warn", 1, true)
            y = y - 3 * uy
        else
            y = y - 18 * uy
            text(x + pad * ux, y, 13 * uy, line.text, line.color or "dim", 1, false)
            y = y - 3 * uy
        end
    end
    setTextBold(false)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(1, 1, 1, 1)
end

function FOHud.delete()
    FOHud.stopMove()
    if FOHud.box ~= nil and FOHud.box.delete ~= nil then
        FOHud.box:delete()
    end
    FOHud.box = nil
    FOHud.reset()
end
