-- FASHud: the small FarmAssist panel on the game screen (Settings > HUD: on/off, corner, size, what it shows).
--   header : FARM ASSIST, unread notifications
--   money  : the farm's balance
--   alerts : the most urgent alert, "+ n more"
--   field  : the field under the player (or their vehicle): crop and growth, what it needs, Precision Farming soil
-- Drawn with Overlay (our sheet's white cell, tinted) and renderText. Sizes are pixels of a 1080 px high screen times
-- the HUD size setting.

FASHud = {}
FASHud.WIDTH = 300
FASHud.FIELD_INTERVAL = 1000

function FASHud.reset()
    FASHud.fieldTimer = 0
    FASHud.field = nil
end
FASHud.reset()

local function getBox()
    if FASHud.box == nil and Overlay ~= nil and FASScreen ~= nil then
        local overlay = Overlay.new(FarmAssist.MOD_DIR .. FASScreen.SHEET, 0, 0, 1, 1)
        local c, inset, size = FASScreen.CELL, FASScreen.INSET, FASScreen.SHEET_SIZE
        if overlay.setUVs ~= nil and GuiUtils ~= nil then
            -- "solid": the first cell
            overlay:setUVs(GuiUtils.getUVs({inset, inset, c - 2 * inset, c - 2 * inset}, {size, size}))
        end
        FASHud.box = overlay
    end
    return FASHud.box
end

local function rect(x, y, w, h, role, alpha)
    local box = getBox()
    if box == nil then
        return
    end
    box:setPosition(x, y)
    box:setDimension(w, h)
    box:setColor(FarmAssist.getColor(role, alpha))
    box:render()
end

local function text(x, y, size, value, role, alpha, bold, align)
    if renderText == nil then
        return
    end
    setTextBold(bold == true)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextColor(FarmAssist.getColor(role, alpha))
    renderText(x, y, size, tostring(value or ""))
end

function FASHud.update(dt)
    if not FarmAssist.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    FASHud.fieldTimer = FASHud.fieldTimer - dt
    if FASHud.fieldTimer <= 0 then
        FASHud.fieldTimer = FASHud.FIELD_INTERVAL
        local settings = FarmAssist.settings or {}
        if settings.hudEnabled ~= false and settings.hudField ~= false then
            local x, z = FarmAssist.getPlayerPosition()
            FASHud.field = x ~= nil and FASFields.at(x, z) or nil
        else
            FASHud.field = nil
        end
    end
end

-- the lines to draw: {kind, ...}
local function collectLines(settings)
    local T = FarmAssist.text
    local lines = {}
    if settings.hudMoney ~= false and FarmAssist.hasFarm() then
        table.insert(lines, {kind = "pair", label = T("hud_balance"), value = FarmAssist.formatMoney(FarmAssist.getBalance()),
            color = "accent"})
    end
    if settings.hudAlerts ~= false and FarmAssist.hasFarm() then
        local alerts = FASData.getAlerts()
        local important = {}
        for _, alert in ipairs(alerts) do
            if alert.severity >= FASData.SEVERITY_WARN then
                table.insert(important, alert)
            end
        end
        if #important > 0 then
            table.insert(lines, {kind = "alert", text = important[1].title,
                color = FASData.severityColor(important[1].severity)})
            if #important > 1 then
                table.insert(lines, {kind = "small", text = T("hud_moreAlerts", #important - 1), color = "dim"})
            end
        else
            table.insert(lines, {kind = "small", text = T("hud_allGood"), color = "good"})
        end
    end
    local field = FASHud.field
    if field ~= nil and field.field ~= nil then
        local info = field.field
        table.insert(lines, {kind = "rule"})
        local owner = info.isOwn and "" or ("  ·  " .. FASFields.ownerName(info))
        table.insert(lines, {kind = "title", text = FASFields.displayName(info) .. "  ·  " .. FarmAssist.formatArea(info.areaHa, 1) .. owner})
        local crop = field.crop ~= nil and field.crop.title or "-"
        table.insert(lines, {kind = "pair", label = crop, value = field.growthText or "", color = FASFields.growthColor(field.growthKind)})
        if field.crop ~= nil and field.growthKind == "growing" then
            table.insert(lines, {kind = "bar", value = field.growthFraction or 0, color = "good"})
        end
        if info.isOwn then
            local needs = FASFields.computeNeeds({id = info.id, crop = field.crop, growthKind = field.growthKind,
                growthFraction = field.growthFraction, spray = field.spray, sprayMax = field.sprayMax,
                needsLime = field.needsLime, needsPlow = field.needsPlow, needsRolling = field.needsRolling,
                hasWeeds = field.hasWeeds, hasStones = field.hasStones, groundType = field.groundType})
            if #needs > 0 then
                local names = {}
                for i = 1, math.min(3, #needs) do
                    table.insert(names, FASFields.needText(needs[i]))
                end
                table.insert(lines, {kind = "small", text = T("hud_needs", table.concat(names, ", ")), color = "warn"})
            else
                table.insert(lines, {kind = "small", text = T("hud_noNeeds"), color = "good"})
            end
            if field.sprayMax ~= nil and field.sprayMax > 0 then
                table.insert(lines, {kind = "pair", label = T("hud_fertilizer"),
                    value = string.format("%d / %d", field.spray or 0, field.sprayMax), color = "text"})
            end
            local pf = FASPF.describe(field.pf)
            if pf ~= nil then
                table.insert(lines, {kind = "small", text = pf, color = "info"})
            end
        end
    end
    return lines
end

function FASHud.draw()
    if not FarmAssist.isLoaded or g_dedicatedServer ~= nil then
        return
    end
    local settings = FarmAssist.settings or {}
    if settings.hudEnabled == false then
        return
    end
    if g_gui ~= nil and g_gui.getIsGuiVisible ~= nil and g_gui:getIsGuiVisible() and not settings.hudInMenus then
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
    local scale = settings.hudScale or 1
    local uy = scale / 1080
    local aspect = (g_screenWidth ~= nil and g_screenHeight ~= nil and g_screenHeight > 0) and (g_screenWidth / g_screenHeight) or (16 / 9)
    local ux = uy / aspect
    local w = FASHud.WIDTH * ux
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
    local pos = settings.hudPosition or "topRight"
    local x, top
    if pos == "topLeft" then
        x, top = 0.012, 0.70
    elseif pos == "centerLeft" then
        x, top = 0.012, 0.5 + h * uy / 2
    elseif pos == "centerRight" then
        x, top = 1 - 0.012 - w, 0.5 + h * uy / 2
    else
        x, top = 1 - 0.012 - w, 0.865
    end
    local bottom = top - h * uy
    rect(x, bottom, w, h * uy, "bg", 0.82)
    rect(x, bottom, 3 * ux, h * uy, "accent", 1)
    -- header
    local y = top - 22 * uy
    text(x + pad * ux, y, 12 * uy, FarmAssist.text("ui_brand"), "accent", 1, true)
    local unread = FASNotify ~= nil and FASNotify.getUnreadCount() or 0
    if unread > 0 then
        text(x + w - pad * ux, y, 12 * uy, FarmAssist.text("hud_unread", unread), "dim", 1, false, RenderText.ALIGN_RIGHT)
    else
        text(x + w - pad * ux, y, 12 * uy, FarmAssist.formatClock(FarmAssist.now()), "dim", 1, false, RenderText.ALIGN_RIGHT)
    end
    y = y - 8 * uy
    for _, line in ipairs(lines) do
        if line.kind == "rule" then
            rect(x + pad * ux, y - 4 * uy, w - 2 * pad * ux, 1 * uy, "line", 1)
            y = y - 10 * uy
        elseif line.kind == "bar" then
            rect(x + pad * ux, y - 8 * uy, w - 2 * pad * ux, 5 * uy, "line", 1)
            rect(x + pad * ux, y - 8 * uy, (w - 2 * pad * ux) * FarmAssist.clamp(line.value, 0, 1), 5 * uy, line.color or "accent", 1)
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

function FASHud.delete()
    if FASHud.box ~= nil and FASHud.box.delete ~= nil then
        FASHud.box:delete()
    end
    FASHud.box = nil
    FASHud.reset()
end
