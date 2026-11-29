-- FOMap: the map panel of the window. Drawn in FOScreen:draw over the "mapArea" element:
--   1. the game's own map picture (the HUD map's overlay file; the terrain is the middle of that picture:
--      IngameMap.mapExtensionOffsetX / mapExtensionScaleFactor),
--   2. a data layer from our own MapOverlayGenerator (the class the game's map menu uses): crops, growth, soil or
--      farmlands; its legend comes from the generator's display lists and can switch single entries off,
--   3. markers: field numbers (own fields bright), the selected field, own machines, the player, own map pins.
-- Clicking the map picks the field (or pin) under the mouse; the map view decides which row that selects.
--
-- view.map = {layer = "crops" | "growth" | "soil" | "farmlands" | "none", fields = "own" | "all" | false,
--             vehicles = bool, pins = {{x, z, text, color}}, selectedFieldId, filter = {[legend index] = false},
--             pick = function(x, z) -> rowKey | nil, legendTitle, legend (filled by FOMap.legendFor)}

FOMap = {}
FOMap.generator = nil
FOMap.overlayId = nil
FOMap.overlayKey = nil
FOMap.busy = false
FOMap.REGEN_INTERVAL = 30000

local function ingameMap()
    local hud = g_currentMission ~= nil and g_currentMission.hud or nil
    if hud == nil or hud.getIngameMap == nil then
        return nil
    end
    return hud:getIngameMap()
end

function FOMap.getWorldSize()
    local map = ingameMap()
    if map ~= nil and map.worldSizeX ~= nil and map.worldSizeX > 0 then
        return map.worldSizeX
    end
    return g_currentMission ~= nil and g_currentMission.terrainSize or 2048
end

-- the map picture as an Overlay (drawPicture shows the part the zoom window covers)
function FOMap.getPicture()
    if FOMap.picture ~= nil then
        return FOMap.picture
    end
    local map = ingameMap()
    local filename = map ~= nil and map.mapOverlay ~= nil and map.mapOverlay.filename or nil
    if filename == nil or Overlay == nil then
        return nil
    end
    FOMap.picture = Overlay.new(filename, 0, 0, 1, 1)
    return overlay
end

function FOMap.getGenerator()
    if FOMap.generator == nil and MapOverlayGenerator ~= nil and g_currentMission ~= nil then
        local gen = MapOverlayGenerator.new(g_i18n, g_fruitTypeManager, g_fillTypeManager, g_farmlandManager,
            g_farmManager, g_currentMission.weedSystem)
        if gen.setColorBlindMode ~= nil then
            local colorBlind = g_gameSettings ~= nil and g_gameSettings.getValue ~= nil and GameSettings ~= nil
                and GameSettings.SETTING ~= nil and GameSettings.SETTING.USE_COLORBLIND_MODE ~= nil
                and g_gameSettings:getValue(GameSettings.SETTING.USE_COLORBLIND_MODE) or false
            gen:setColorBlindMode(colorBlind == true)
        end
        gen:setMissionFruitTypes(g_fruitTypeManager:getFruitTypes())
        FOMap.generator = gen
    end
    return FOMap.generator
end

local function colorArray(c)
    if c == nil then
        return {1, 1, 1}
    end
    if c.unpack ~= nil then
        local r, g, b = c:unpack()
        return {r, g, b}
    end
    if type(c[1]) == "table" or (type(c[1]) == "table" and c[1].unpack ~= nil) then
        return colorArray(c[#c])
    end
    return {c[1] or 1, c[2] or 1, c[3] or 1}
end

local function stateColor(entry)
    local colors = entry.colors ~= nil and (entry.colors[false] or entry.colors[true]) or nil
    if colors == nil then
        return {1, 1, 1}
    end
    if colors.unpack ~= nil then
        return colorArray(colors)
    end
    -- a list of colours (growth / fertilizer levels): show the last (strongest)
    return colorArray(colors[#colors] or colors[1])
end

-- legend entries of a layer: {key, text, color {r,g,b} (linear, as the game draws them), off}
function FOMap.legendFor(layer, filter)
    local gen = FOMap.getGenerator()
    local legend = {}
    filter = filter or {}
    if gen == nil then
        return legend
    end
    if layer == "crops" then
        -- only crops that grow on some field of the map, the list would not fit otherwise
        local present = {}
        for _, info in ipairs(FOFields.getAll()) do
            if info.crop ~= nil then
                present[info.crop.index] = true
            end
        end
        for _, ct in ipairs(gen.displayCropTypes or {}) do
            if present[ct.fruitTypeIndex] then
                table.insert(legend, {key = ct.fruitTypeIndex, text = ct.description,
                    color = colorArray(ct.colors ~= nil and (ct.colors[false] or ct.colors[true]) or nil),
                    off = filter[ct.fruitTypeIndex] == false})
            end
        end
    elseif layer == "growth" then
        local keys = {}
        for k in pairs(gen.displayGrowthStates or {}) do
            table.insert(keys, k)
        end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local entry = gen.displayGrowthStates[k]
            table.insert(legend, {key = k, text = entry.description, color = stateColor(entry), off = filter[k] == false})
        end
    elseif layer == "soil" then
        local keys = {}
        for k, entry in pairs(gen.displaySoilStates or {}) do
            if entry.isActive ~= false then
                table.insert(keys, k)
            end
        end
        table.sort(keys)
        for _, k in ipairs(keys) do
            local entry = gen.displaySoilStates[k]
            table.insert(legend, {key = k, text = entry.description, color = stateColor(entry), off = filter[k] == false})
        end
    end
    return legend
end

-- (re)generates the layer when the layer or its filter changed, or every REGEN_INTERVAL
function FOMap.requestLayer(layer, filter)
    local gen = FOMap.getGenerator()
    if gen == nil or layer == nil or layer == "none" then
        FOMap.overlayKey = layer
        FOMap.overlayId = nil
        return
    end
    local parts = {layer}
    for k, v in pairs(filter or {}) do
        if v == false then
            table.insert(parts, tostring(k))
        end
    end
    table.sort(parts)
    local key = table.concat(parts, ",")
    local t = g_time or 0
    if FOMap.busy or (key == FOMap.overlayKey and t - (FOMap.generatedAt or 0) < FOMap.REGEN_INTERVAL) then
        return
    end
    FOMap.busy = true
    FOMap.pendingKey = key
    local function finished(overlayId)
        FOMap.busy = false
        FOMap.overlayId = overlayId
        FOMap.overlayKey = FOMap.pendingKey
        FOMap.generatedAt = g_time or 0
    end
    filter = filter or {}
    local started
    if layer == "crops" then
        local crops = {}
        for _, ct in ipairs(gen.displayCropTypes or {}) do
            crops[ct.fruitTypeIndex] = filter[ct.fruitTypeIndex] ~= false
        end
        started = gen:generateFruitTypeOverlay(finished, crops)
    elseif layer == "growth" then
        local states, crops = {}, {}
        for k in pairs(gen.displayGrowthStates or {}) do
            states[k] = filter[k] ~= false
        end
        for _, ct in ipairs(gen.displayCropTypes or {}) do
            crops[ct.fruitTypeIndex] = true
        end
        started = gen:generateGrowthStateOverlay(finished, states, crops)
    elseif layer == "soil" then
        local states = {}
        for k, entry in pairs(gen.displaySoilStates or {}) do
            states[k] = entry.isActive ~= false and filter[k] ~= false
        end
        started = gen:generateSoilStateOverlay(finished, states)
    elseif layer == "farmlands" then
        started = gen:generateFarmlandOverlay(finished, nil)
    end
    if started == false then
        FOMap.busy = false
    end
end

function FOMap.update(dt)
    local gen = FOMap.generator
    if gen ~= nil and FOMap.busy and gen.checkOverlayFinished ~= nil then
        gen:checkOverlayFinished()
    end
end

---------------------------------------------------------------------------------------------------------------------
-- View window: zoom and centre (world metres). Zoom 1 = the whole terrain fits the area's height.
---------------------------------------------------------------------------------------------------------------------

FOMap.ZOOMS = {1, 1.5, 2, 3, 4, 6, 8, 12}
FOMap.zoomIndex = 1
FOMap.centerX, FOMap.centerZ = 0, 0
FOMap.drag = nil

function FOMap.getZoom()
    return FOMap.ZOOMS[FOMap.zoomIndex] or 1
end

function FOMap.getZoomText()
    local z = FOMap.getZoom()
    if z == math.floor(z) then
        return string.format("%dx", z)
    end
    return string.format("%.1fx", z)
end

local function clampCenter()
    local half = FOMap.getWorldSize() * 0.5
    FOMap.centerX = FarmOps.clamp(FOMap.centerX, -half, half)
    FOMap.centerZ = FarmOps.clamp(FOMap.centerZ, -half, half)
end

function FOMap.zoomBy(step, anchorX, anchorZ)
    local old = FOMap.getZoom()
    FOMap.zoomIndex = FarmOps.clamp(FOMap.zoomIndex + step, 1, #FOMap.ZOOMS)
    local new = FOMap.getZoom()
    if FOMap.zoomIndex == 1 then
        FOMap.centerX, FOMap.centerZ = 0, 0
    elseif anchorX ~= nil and new ~= old then
        -- keep the point under the mouse where it is
        FOMap.centerX = anchorX + (FOMap.centerX - anchorX) * old / new
        FOMap.centerZ = anchorZ + (FOMap.centerZ - anchorZ) * old / new
    end
    clampCenter()
end

function FOMap.resetView()
    FOMap.zoomIndex = 1
    FOMap.centerX, FOMap.centerZ = 0, 0
end

function FOMap.focus(x, z, zoomIndex)
    if x == nil then
        return
    end
    if zoomIndex ~= nil and FOMap.zoomIndex < zoomIndex then
        FOMap.zoomIndex = zoomIndex
    end
    FOMap.centerX, FOMap.centerZ = x, z
    clampCenter()
end

-- the world window of the area: x0, z0 (top left, north), visible width and height in metres
local function window(area)
    local size = FOMap.getWorldSize()
    local wPx = area.absSize[1] * (g_screenWidth or 1920)
    local hPx = area.absSize[2] * (g_screenHeight or 1080)
    local metersPerPx = size / (math.max(hPx, 1) * FOMap.getZoom())
    local visW, visH = wPx * metersPerPx, hPx * metersPerPx
    return FOMap.centerX - visW / 2, FOMap.centerZ - visH / 2, visW, visH
end

-- world x/z -> screen position inside the area (y up)
local function toScreen(area, x, z)
    local x0, z0, visW, visH = window(area)
    local ax, ay = area.absPosition[1], area.absPosition[2]
    local w, h = area.absSize[1], area.absSize[2]
    return ax + (x - x0) / visW * w, ay + h - (z - z0) / visH * h
end

local function toWorld(area, sx, sy)
    local x0, z0, visW, visH = window(area)
    local ax, ay = area.absPosition[1], area.absPosition[2]
    local w, h = area.absSize[1], area.absSize[2]
    return x0 + (sx - ax) / w * visW, z0 + (ay + h - sy) / h * visH
end
FOMap.toWorld = toWorld
FOMap.toScreen = toScreen

local function inside(area, sx, sy, margin)
    local ax, ay = area.absPosition[1], area.absPosition[2]
    margin = margin or 0
    return sx >= ax - margin and sx <= ax + area.absSize[1] + margin
        and sy >= ay - margin and sy <= ay + area.absSize[2] + margin
end

---------------------------------------------------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------------------------------------------------

local function getDot()
    if FOMap.dot == nil and Overlay ~= nil and FOScreen ~= nil then
        local overlay = Overlay.new(FarmOps.MOD_DIR .. FOScreen.SHEET, 0, 0, 1, 1)
        -- the "circle" cell (3rd cell of the first row)
        local c, inset, size = FOScreen.CELL, FOScreen.INSET, FOScreen.SHEET_SIZE
        if overlay.setUVs ~= nil and GuiUtils ~= nil then
            overlay:setUVs(GuiUtils.getUVs({2 * c + inset, inset, c - 2 * inset, c - 2 * inset}, {size, size}))
        end
        FOMap.dot = overlay
    end
    return FOMap.dot
end

local function drawDot(x, y, w, h, r, g, b, a)
    local dot = getDot()
    if dot == nil then
        return
    end
    dot:setPosition(x - w / 2, y - h / 2)
    dot:setDimension(w, h)
    dot:setColor(r, g, b, a)
    dot:render()
end

local function drawLabel(x, y, size, text, r, g, b, a, bold)
    if renderText == nil then
        return
    end
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(bold == true)
    -- a dark shadow, then the text
    setTextColor(0, 0, 0, 0.75 * (a or 1))
    renderText(x + size * 0.06, y - size * 0.42, size, text)
    setTextColor(r, g, b, a or 1)
    renderText(x, y - size * 0.35, size, text)
end

local function resetText()
    if setTextAlignment ~= nil then
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(false)
        setTextColor(1, 1, 1, 1)
    end
end

-- the corner points of a field (world x, z), read once
FOMap.outlines = {}
local function outlineOf(info)
    local points = FOMap.outlines[info.id]
    if points == nil then
        points = {}
        local field = info.field
        local nodes = field ~= nil and field.getPolygonPoints ~= nil and field:getPolygonPoints() or {}
        for _, node in ipairs(nodes) do
            local x, _, z = getWorldTranslation(node)
            table.insert(points, {x, z})
        end
        FOMap.outlines[info.id] = points
    end
    return points
end

-- a dotted line round the selected field
local function drawOutline(area, info, px, py, r, g, b)
    local points = outlineOf(info)
    if #points < 3 then
        return
    end
    local step = 7 * px
    for i = 1, #points do
        local a, c = points[i], points[i % #points + 1]
        local sx1, sy1 = toScreen(area, a[1], a[2])
        local sx2, sy2 = toScreen(area, c[1], c[2])
        local dx, dy = sx2 - sx1, (sy2 - sy1) * (px / py)
        local length = math.sqrt(dx * dx + dy * dy)
        local n = math.min(400, math.max(1, math.floor(length / step)))
        for k = 0, n - 1 do
            local t = k / n
            local x, y = sx1 + (sx2 - sx1) * t, sy1 + (sy2 - sy1) * t
            if inside(area, x, y) then
                drawDot(x, y, 6 * px, 6 * py, 0, 0, 0, 0.6)
                drawDot(x, y, 4 * px, 4 * py, r, g, b, 1)
            end
        end
    end
end

-- the map picture, showing the window (the picture is twice the terrain: offset / scale of the HUD map)
local function drawPicture(area, picture)
    local map = ingameMap()
    local off = map ~= nil and map.mapExtensionOffsetX or 0.25
    local scale = map ~= nil and map.mapExtensionScaleFactor or 0.5
    local size = FOMap.getWorldSize()
    local x0, z0, visW, visH = window(area)
    local uL = off + scale * (x0 + size / 2) / size
    local uR = off + scale * (x0 + visW + size / 2) / size
    local vTop = off + scale * (size / 2 - z0) / size
    local vBottom = off + scale * (size / 2 - (z0 + visH)) / size
    if picture.setUVs ~= nil then
        picture:setUVs({uL, vBottom, uL, vTop, uR, vBottom, uR, vTop})
    end
    picture:setPosition(area.absPosition[1], area.absPosition[2])
    picture:setDimension(area.absSize[1], area.absSize[2])
    picture:setColor(1, 1, 1, 1)
    picture:render()
end

-- the data layer covers the terrain only: draw the part of the terrain inside the window
local function drawLayer(area, overlayId)
    local size = FOMap.getWorldSize()
    local half = size / 2
    local x0, z0, visW, visH = window(area)
    local ix0, ix1 = math.max(x0, -half), math.min(x0 + visW, half)
    local iz0, iz1 = math.max(z0, -half), math.min(z0 + visH, half)
    if ix1 <= ix0 or iz1 <= iz0 then
        return
    end
    local sx0, syTop = toScreen(area, ix0, iz0)
    local sx1, syBottom = toScreen(area, ix1, iz1)
    if setOverlayUVs ~= nil then
        local uL, uR = (ix0 + half) / size, (ix1 + half) / size
        local vTop, vBottom = (half - iz0) / size, (half - iz1) / size
        setOverlayUVs(overlayId, uL, vBottom, uL, vTop, uR, vBottom, uR, vTop)
    end
    renderOverlay(overlayId, sx0, syBottom, sx1 - sx0, syTop - syBottom)
end

function FOMap.draw(screen, area, mapView)
    if area == nil or area.absPosition == nil or mapView == nil then
        return
    end
    local ax, ay = area.absPosition[1], area.absPosition[2]
    local w, h = area.absSize[1], area.absSize[2]
    local picture = FOMap.getPicture()
    if picture ~= nil then
        drawPicture(area, picture)
    end
    FOMap.requestLayer(mapView.layer, mapView.filter)
    if FOMap.overlayId ~= nil and FOMap.overlayKey ~= nil and mapView.layer ~= "none" and renderOverlay ~= nil
        and string.sub(FOMap.overlayKey, 1, #mapView.layer) == mapView.layer then
        drawLayer(area, FOMap.overlayId)
    end
    local px = screen.pxX or (1 / 1920)
    local py = screen.pxY or (1 / 1080)
    -- the selected row decides what is highlighted (rows of map views carry fieldId / vehicle / pin)
    local row = screen.row
    local selectedFieldId = row ~= nil and row.fieldId or mapView.selectedFieldId
    local selectedVehicle = row ~= nil and row.vehicle or nil
    local selectedPin = row ~= nil and row.pin or nil
    local ar, ag, ab = FarmOps.getColor("accent")
    -- field numbers, the selected field outlined
    if mapView.fields ~= false then
        local textSize = (FOMap.getZoom() >= 3 and 15 or 13) * py
        for _, info in ipairs(FOFields.getAll()) do
            if info.x ~= nil and (info.isOwn or mapView.fields == "all" or info.id == selectedFieldId) then
                local sx, sy = toScreen(area, info.x, info.z)
                local selected = info.id == selectedFieldId
                if selected then
                    drawOutline(area, info, px, py, ar, ag, ab)
                end
                if inside(area, sx, sy) then
                    if selected then
                        drawDot(sx, sy, 30 * px, 30 * py, ar, ag, ab, 0.95)
                        drawLabel(sx, sy, 15 * py, info.name, 1, 1, 1, 1, true)
                    elseif info.isOwn then
                        drawLabel(sx, sy, textSize, info.name, 1, 1, 1, 1, true)
                    else
                        drawLabel(sx, sy, textSize * 0.85, info.name, 0.85, 0.85, 0.85, 0.6, false)
                    end
                end
            end
        end
    end
    -- own machines
    if mapView.vehicles then
        local farmId = FarmOps.getFarmId()
        for _, vehicle in ipairs(FOData.getVehicles()) do
            if vehicle.rootNode ~= nil and vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() == farmId
                and vehicle.spec_pallet == nil and (vehicle.getAttacherVehicle == nil or vehicle:getAttacherVehicle() == nil) then
                local x, _, z = getWorldTranslation(vehicle.rootNode)
                local sx, sy = toScreen(area, x, z)
                if inside(area, sx, sy) then
                    local role = "dim"
                    if vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive() then
                        role = "good"
                    elseif vehicle.getIsControlled ~= nil and vehicle:getIsControlled() then
                        role = "info"
                    end
                    local selected = selectedVehicle ~= nil and selectedVehicle == vehicle
                    local r, g, b = FarmOps.getColor(selected and "accent" or role)
                    local size = selected and 18 or 11
                    drawDot(sx, sy, size * px, size * py, 0, 0, 0, 0.7)
                    drawDot(sx, sy, (size - 4) * px, (size - 4) * py, r, g, b, 1)
                    if selected and vehicle.getFullName ~= nil then
                        drawLabel(sx, sy + 20 * py, 13 * py, vehicle:getFullName(), 1, 1, 1, 1, true)
                    end
                end
            end
        end
    end
    -- own pins
    for _, pin in ipairs(mapView.pins or {}) do
        local sx, sy = toScreen(area, pin.x, pin.z)
        if inside(area, sx, sy) then
            local r, g, b = FarmOps.getColor(pin.color or "info")
            local selected = selectedPin ~= nil and selectedPin.id == pin.id
            local size = selected and 20 or 16
            drawDot(sx, sy, size * px, size * py, 0, 0, 0, 0.7)
            drawDot(sx, sy, (size - 4) * px, (size - 4) * py, r, g, b, 1)
            if pin.text ~= nil and pin.text ~= "" then
                drawLabel(sx, sy + 18 * py, (selected and 14 or 12) * py, pin.text, 1, 1, 1, 0.95, selected)
            end
        end
    end
    -- shapes of the view: {{points = {{x, z}, ...}, color = role, closed = bool, label = text, vertices = bool}, ...}
    for _, shape in ipairs(mapView.shapes or {}) do
        local points = shape.points or {}
        local r, g, b = FarmOps.getColor(shape.color or "accent")
        local n = #points
        local last = shape.closed and n or n - 1
        for i = 1, last do
            local a, c = points[i], points[i % n + 1]
            local sx1, sy1 = toScreen(area, a[1], a[2])
            local sx2, sy2 = toScreen(area, c[1], c[2])
            local dx, dy = sx2 - sx1, (sy2 - sy1) * (px / py)
            local steps = math.min(400, math.max(1, math.floor(math.sqrt(dx * dx + dy * dy) / (7 * px))))
            for k = 0, steps - 1 do
                local t = k / steps
                local qx, qy = sx1 + (sx2 - sx1) * t, sy1 + (sy2 - sy1) * t
                if inside(area, qx, qy) then
                    drawDot(qx, qy, 5 * px, 5 * py, r, g, b, 1)
                end
            end
        end
        if shape.vertices ~= false then
            for _, point in ipairs(points) do
                local sx, sy = toScreen(area, point[1], point[2])
                if inside(area, sx, sy) then
                    drawDot(sx, sy, 12 * px, 12 * py, 0, 0, 0, 0.7)
                    drawDot(sx, sy, 8 * px, 8 * py, r, g, b, 1)
                end
            end
        end
        if shape.label ~= nil and n > 0 then
            local cx, cz = 0, 0
            for _, point in ipairs(points) do
                cx, cz = cx + point[1], cz + point[2]
            end
            local sx, sy = toScreen(area, cx / n, cz / n)
            if inside(area, sx, sy) then
                drawLabel(sx, sy, 13 * py, shape.label, 1, 1, 1, 1, true)
            end
        end
    end
    -- the player
    local x, z = FarmOps.getPlayerPosition()
    if x ~= nil then
        local sx, sy = toScreen(area, x, z)
        if inside(area, sx, sy) then
            drawDot(sx, sy, 16 * px, 16 * py, 1, 1, 1, 1)
            local r, g, b = FarmOps.getColor("info")
            drawDot(sx, sy, 11 * px, 11 * py, r, g, b, 1)
        end
    end
    if FOMap.busy then
        drawLabel(ax + w / 2, ay + h - 20 * py, 14 * py, FarmOps.text("map_loading"), 1, 1, 1, 0.8, false)
    end
    resetText()
end

---------------------------------------------------------------------------------------------------------------------
-- Mouse: the wheel zooms at the mouse, dragging moves the map, a click (no drag) selects
---------------------------------------------------------------------------------------------------------------------

FOMap.DRAG_THRESHOLD = 0.004

function FOMap.mouseEvent(screen, area, posX, posY, isDown, isUp, button)
    if area == nil or area.absPosition == nil then
        return false
    end
    local over = inside(area, posX, posY)
    local B = Input or {}
    -- dragging continues outside the area until the button goes up
    local drag = FOMap.drag
    if drag ~= nil then
        if isUp and button == B.MOUSE_BUTTON_LEFT then
            FOMap.drag = nil
            if not drag.moved and over then
                FOMap.pick(screen, area, posX, posY)
            end
            return true
        end
        local dx, dy = posX - drag.x, posY - drag.y
        if math.abs(dx) > FOMap.DRAG_THRESHOLD or math.abs(dy) > FOMap.DRAG_THRESHOLD then
            drag.moved = true
        end
        if drag.moved then
            local _, _, visW, visH = window(area)
            FOMap.centerX = drag.cx - dx / area.absSize[1] * visW
            FOMap.centerZ = drag.cz + dy / area.absSize[2] * visH
            clampCenter()
        end
        return true
    end
    if not over then
        return false
    end
    if isDown and (button == B.MOUSE_BUTTON_WHEEL_UP or button == B.MOUSE_BUTTON_WHEEL_DOWN) then
        local x, z = toWorld(area, posX, posY)
        FOMap.zoomBy(button == B.MOUSE_BUTTON_WHEEL_UP and 1 or -1, x, z)
        return true
    end
    if isDown and button == B.MOUSE_BUTTON_LEFT then
        FOMap.drag = {x = posX, y = posY, cx = FOMap.centerX, cz = FOMap.centerZ, moved = false}
        return true
    end
    return isDown or isUp
end

-- a click: asks the view which row the point selects
function FOMap.pick(screen, area, posX, posY)
    local view = screen.view
    local mapView = view ~= nil and view.map or nil
    if mapView == nil then
        return
    end
    local x, z = toWorld(area, posX, posY)
    -- a drawing tool (e.g. an area being drawn): the click goes to the view; true = build the view again,
    -- anything else = the row key to select
    if mapView.onClick ~= nil then
        local ok, result = FarmOps.guard("map click", mapView.onClick, x, z, screen.ctx)
        if ok and result == true then
            FOData.invalidate()
            screen:rebuild(true)
        elseif ok and result ~= nil then
            screen:selectRowKey(result)
        end
        return
    end
    if mapView.pick == nil then
        return
    end
    local ok, key = FarmOps.guard("map pick", mapView.pick, x, z, screen.ctx)
    if ok and key ~= nil then
        screen:selectRowKey(key)
    end
end

-- the nearest field (by farmland under the point, else the closest centre within 150 m)
function FOMap.fieldAt(x, z)
    if g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil then
        local farmlandId = g_farmlandManager:getFarmlandIdAtWorldPosition(x, z)
        if farmlandId ~= nil and farmlandId > 0 then
            local info = FOFields.byFarmland(farmlandId)
            if info ~= nil then
                return info
            end
        end
    end
    local best, bestD = nil, 150
    for _, info in ipairs(FOFields.getAll()) do
        local d = FarmOps.distance(x, z, info.x, info.z)
        if d ~= nil and d < bestD then
            best, bestD = info, d
        end
    end
    return best
end

-- a row picked in the list (or opened from another module): bring it into view when zoomed in
function FOMap.onRowSelected(row)
    if row == nil or FOMap.zoomIndex == 1 then
        return
    end
    local x, z = row.x, row.z
    if x == nil and row.fieldId ~= nil then
        local info = FOFields.byId(row.fieldId)
        if info ~= nil then
            x, z = info.x, info.z
        end
    end
    if x ~= nil then
        FOMap.focus(x, z)
    end
end

function FOMap.onScreenClosed()
    FOMap.drag = nil
end

function FOMap.reset()
    if FOMap.generator ~= nil and FOMap.generator.delete ~= nil then
        FOMap.generator:delete()
    end
    if FOMap.picture ~= nil and FOMap.picture.delete ~= nil then
        FOMap.picture:delete()
    end
    if FOMap.dot ~= nil and FOMap.dot.delete ~= nil then
        FOMap.dot:delete()
    end
    FOMap.generator, FOMap.picture, FOMap.dot = nil, nil, nil
    FOMap.overlayId, FOMap.overlayKey, FOMap.busy = nil, nil, false
    FOMap.outlines = {}
    FOMap.drag = nil
    FOMap.resetView()
end
