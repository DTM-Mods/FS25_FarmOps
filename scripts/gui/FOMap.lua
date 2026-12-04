-- FOMap: the map panel of the window. Drawn in FOScreen:draw over the "mapArea" element:
--   1. the game's own map picture (the HUD map's overlay file; the terrain is the middle of that picture:
--      IngameMap.mapExtensionOffsetX / mapExtensionScaleFactor),
--   2. a data layer from our own MapOverlayGenerator (the class the game's map menu uses): crops, growth, soil or
--      farmlands; its legend comes from the generator's display lists and can switch single entries off,
--   3. our own density overlays (FOMapLayers): a Precision Farming layer, the ownership tint, the filter veil,
--   4. field borders / numbers / areas, "needs attention" and "active work" marks, markers (buildings, ...), own
--      machines, pins, shapes (a drawing tool, the measure tool), the player, a scale bar and a north arrow.
-- Clicking the map picks the field (or pin) under the mouse; the map view decides which row that selects.
--
-- view.map = {layer = "crops" | "growth" | "soil" | "farmlands" | "none", fields = "own" | "all" | false,
--             vehicles = bool, pins = {{x, z, text, color}}, selectedFieldId, filter = {[legend index] = false},
--             pick = function(x, z) -> rowKey | nil, legendTitle, legend (filled by FOMap.legendFor),
--             onClick = function(x, z, ctx) -> true (rebuild) | rowKey, shapes = {{points, color, closed, label, vertices}},
--             -- newer keys (all optional; without `overlays` the fields are drawn as before):
--             overlays = {borders, numbers, areas, ownership, attention, active = bool} (FOMapLayers.getOverlays()),
--             fieldList = {info, ...} (the fields the filter shows), labelsAll = bool (label other farms' fields too),
--             pfLayer = "ph" | "nitrogen" | "soilType" | "yield" | "samples", veil = bool (darken filtered-out land),
--             markers = {{key, x, z, icon, color, label, own}}}
--
-- Engine API: Overlay.new / setUVs / setPosition / setDimension / setColor / render (VS gui/base/Overlay.lua:39-234),
-- renderOverlay / setOverlayUVs (scriptBinding.xml; the UV order bottom-left, top-left, bottom-right, top-right is the
-- documented one), renderText / setTextAlignment / setTextBold / setTextColor (scriptBinding.xml),
-- MapOverlayGenerator (VS gui/base/MapOverlayGenerator.lua), field:getPolygonPoints (VS FieldManager.lua:138).
-- Unverified in game: the orientation of the picture and layer UVs (north up is assumed: world -z at the top).

FOMap = {}
FOMap.generator = nil
FOMap.overlayId = nil
FOMap.overlayKey = nil
FOMap.busy = false
FOMap.REGEN_INTERVAL = 30000
FOMap.cells = {}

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
    return FOMap.picture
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
    if type(c[1]) == "table" then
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
    -- a list of colors (growth / fertilizer levels): show the last (strongest)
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
    if FOMapLayers ~= nil and FOMapLayers.update ~= nil then
        FOMapLayers.update()
    end
end

---------------------------------------------------------------------------------------------------------------------
-- View window: zoom and center (world meters). Zoom 1 = the whole terrain fits the area's height.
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
        FOMap.zoomIndex = math.min(zoomIndex, #FOMap.ZOOMS)
    end
    FOMap.centerX, FOMap.centerZ = x, z
    clampCenter()
end

-- meters per screen pixel (of a 1080 px high screen) at the current zoom, for an area of hPx pixels height
local function metersPerPx(area)
    local hPx = area.absSize[2] * (g_screenHeight or 1080)
    return FOMap.getWorldSize() / (math.max(hPx, 1) * FOMap.getZoom())
end

-- the world window of the area: x0, z0 (top left, north), visible width and height in meters
local function window(area)
    local wPx = area.absSize[1] * (g_screenWidth or 1920)
    local hPx = area.absSize[2] * (g_screenHeight or 1080)
    local mpp = metersPerPx(area)
    local visW, visH = wPx * mpp, hPx * mpp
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
-- Drawing primitives: any cell of our sheet as a small overlay, text with a shadow
---------------------------------------------------------------------------------------------------------------------

local cellIndex = nil

-- an Overlay showing one cell of gui/farmOps_ui.dds (FOLayout.CELLS order, 8 per row)
local function getCell(name)
    local overlay = FOMap.cells[name]
    if overlay ~= nil then
        return overlay
    end
    if Overlay == nil or FOScreen == nil or FOLayout == nil then
        return nil
    end
    if cellIndex == nil then
        cellIndex = {}
        for i, cell in ipairs(FOLayout.CELLS) do
            cellIndex[cell] = i
        end
    end
    local i = cellIndex[name]
    if i == nil then
        return nil
    end
    overlay = Overlay.new(FarmOps.MOD_DIR .. FOScreen.SHEET, 0, 0, 1, 1)
    local col, row = (i - 1) % 8, math.floor((i - 1) / 8)
    local c, inset, size = FOScreen.CELL, FOScreen.INSET, FOScreen.SHEET_SIZE
    if overlay.setUVs ~= nil and GuiUtils ~= nil then
        overlay:setUVs(GuiUtils.getUVs({col * c + inset, row * c + inset, c - 2 * inset, c - 2 * inset}, {size, size}))
    end
    FOMap.cells[name] = overlay
    return overlay
end

-- a sheet cell centered on x, y
local function drawCell(name, x, y, w, h, r, g, b, a)
    local overlay = getCell(name)
    if overlay == nil then
        return
    end
    overlay:setPosition(x - w / 2, y - h / 2)
    overlay:setDimension(w, h)
    overlay:setColor(r, g, b, a)
    overlay:render()
end

local function drawDot(x, y, w, h, r, g, b, a)
    drawCell("circle", x, y, w, h, r, g, b, a)
end

-- a filled rectangle, x / y = bottom left
local function drawRect(x, y, w, h, r, g, b, a)
    drawCell("solid", x + w / 2, y + h / 2, w, h, r, g, b, a)
end

local function drawLabel(x, y, size, text, r, g, b, a, bold)
    if renderText == nil or text == nil then
        return
    end
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(bold == true)
    -- a dark shadow, then the text
    setTextColor(0, 0, 0, 0.75 * (a or 1))
    renderText(x + size * 0.06, y - size * 0.42, size, tostring(text))
    setTextColor(r, g, b, a or 1)
    renderText(x, y - size * 0.35, size, tostring(text))
end

local function resetText()
    if setTextAlignment ~= nil then
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(false)
        setTextColor(1, 1, 1, 1)
    end
end

-- the outlines of a field: {{{x, z}, ...}, ...} (game fields: read once; drawn fields: their polygon; merged fields:
-- one per member), FOMapLayers keeps them
local function outlinesOf(info)
    if FOMapLayers ~= nil and FOMapLayers.outlinesOf ~= nil then
        return FOMapLayers.outlinesOf(info)
    end
    return {}
end
FOMap.outlinesOf = outlinesOf

-- a dotted line along points; dot = px size of a dot, step = px between dots
local function drawDotted(area, points, closed, px, py, dot, step, r, g, b, a, shadow)
    local n = #points
    if n < 2 then
        return
    end
    local last = closed and n or n - 1
    for i = 1, last do
        local p, q = points[i], points[i % n + 1]
        local sx1, sy1 = toScreen(area, p[1], p[2])
        local sx2, sy2 = toScreen(area, q[1], q[2])
        local dx, dy = sx2 - sx1, (sy2 - sy1) * (px / py)
        local length = math.sqrt(dx * dx + dy * dy)
        local count = math.min(400, math.max(1, math.floor(length / (step * px))))
        for k = 0, count - 1 do
            local t = k / count
            local x, y = sx1 + (sx2 - sx1) * t, sy1 + (sy2 - sy1) * t
            if inside(area, x, y) then
                if shadow then
                    drawDot(x, y, (dot + 2) * px, (dot + 2) * py, 0, 0, 0, 0.6 * a)
                end
                drawDot(x, y, dot * px, dot * py, r, g, b, a)
            end
        end
    end
end

-- a dotted line round the selected field
local function drawOutline(area, info, px, py, r, g, b)
    for _, points in ipairs(outlinesOf(info)) do
        if #points >= 3 then
            drawDotted(area, points, true, px, py, 4, 7, r, g, b, 1, true)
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

-- a data layer covers the terrain only: draw the part of the terrain inside the window
local function drawLayer(area, overlayId)
    if overlayId == nil or renderOverlay == nil then
        return
    end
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
FOMap.drawLayer = drawLayer

---------------------------------------------------------------------------------------------------------------------
-- Fields, markers, machines, pins, shapes
---------------------------------------------------------------------------------------------------------------------

-- the older field drawing (views without `overlays`): numbers of own fields, the selected field outlined
local function drawFieldsSimple(area, mapView, selectedFieldId, px, py)
    local ar, ag, ab = FarmOps.getColor("accent")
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

-- a small round badge with a sheet icon (marks and markers)
local function drawBadge(sx, sy, size, icon, role, px, py, alpha)
    local r, g, b = FarmOps.getColor(role or "accent")
    drawDot(sx, sy, (size + 4) * px, (size + 4) * py, 0, 0, 0, 0.72 * (alpha or 1))
    drawCell(icon or "circle", sx, sy, size * px, size * py, r, g, b, alpha or 1)
end

-- the fields with the overlay switches: borders, numbers, areas, marks
local function drawFields(area, mapView, selectedFieldId, px, py)
    local overlays = mapView.overlays
    local zoom = FOMap.getZoom()
    local fields = mapView.fieldList or FOFields.getAll()
    local ar, ag, ab = FarmOps.getColor("accent")
    local active = {}
    if overlays.active and FOMapLayers ~= nil then
        active = FOMapLayers.getActiveWork().byField
    end
    local selectedInfo = nil
    -- borders first (under the labels)
    for _, info in ipairs(fields) do
        if info.id == selectedFieldId then
            selectedInfo = info
        elseif overlays.borders and (info.isOwn or mapView.labelsAll or zoom >= 2) then
            for _, points in ipairs(outlinesOf(info)) do
                if #points >= 3 then
                    if info.isOwn then
                        drawDotted(area, points, true, px, py, 2.5, 6, 1, 1, 1, 0.85, false)
                    else
                        drawDotted(area, points, true, px, py, 2, 7, 0.8, 0.8, 0.8, 0.5, false)
                    end
                end
            end
        end
    end
    if selectedInfo == nil and selectedFieldId ~= nil and FOFields.byId ~= nil then
        selectedInfo = FOFields.byId(selectedFieldId)
    end
    if selectedInfo ~= nil then
        drawOutline(area, selectedInfo, px, py, ar, ag, ab)
    end
    local textSize = (zoom >= 3 and 15 or 13) * py
    for _, info in ipairs(fields) do
        if info.x ~= nil then
            local sx, sy = toScreen(area, info.x, info.z)
            local selected = info.id == selectedFieldId
            if inside(area, sx, sy) then
                local labelled = selected or (overlays.numbers and (info.isOwn or mapView.labelsAll or zoom >= 2))
                -- a label color / text the farm gave the field (field areas)
                local lr, lg, lb = 1, 1, 1
                if info.labelColor ~= nil and info.labelColor ~= "" then
                    lr, lg, lb = FarmOps.getColor(info.labelColor)
                end
                local below = 0
                if selected then
                    drawDot(sx, sy, 30 * px, 30 * py, ar, ag, ab, 0.95)
                    drawLabel(sx, sy, 15 * py, info.name, 1, 1, 1, 1, true)
                elseif labelled and info.isOwn then
                    drawLabel(sx, sy, textSize, info.name, lr, lg, lb, 1, true)
                elseif labelled then
                    drawLabel(sx, sy, textSize * 0.85, info.name, 0.85, 0.85, 0.85, 0.65, false)
                end
                if labelled and info.label ~= nil and info.label ~= "" then
                    below = below + 14
                    drawLabel(sx, sy - below * py, 11 * py, info.label, lr, lg, lb, 0.95, true)
                end
                if overlays.areas and labelled and info.areaHa ~= nil then
                    below = below + 14
                    drawLabel(sx, sy - below * py, 11 * py, FarmOps.formatArea(info.areaHa, 1), 0.95, 0.95, 0.95, 0.9, false)
                end
                -- marks left and right of the number (its width estimated from the characters)
                local half = math.max(selected and 15 or 8, string.len(tostring(info.name or "")) * 4.5) + 12
                local need = overlays.attention and FOMapLayers ~= nil and FOMapLayers.urgentNeed(info) or nil
                if need ~= nil then
                    drawBadge(sx + half * px, sy, 13, "warn", "warn", px, py)
                    if zoom >= 3 or selected then
                        drawLabel(sx, sy + 20 * py, 11 * py, FOFields.needText(need), 1, 0.85, 0.4, 1, false)
                    end
                end
                if active[info.id] ~= nil then
                    drawBadge(sx - half * px, sy, 13, "work", "good", px, py)
                end
            end
        end
    end
end

-- markers: {{key, x, z, icon, color, label, own}}; the selected row's marker is bigger and named
local function drawMarkers(area, markers, selectedKey, px, py)
    local zoom = FOMap.getZoom()
    for _, marker in ipairs(markers or {}) do
        if marker.x ~= nil then
            local sx, sy = toScreen(area, marker.x, marker.z)
            if inside(area, sx, sy) then
                local selected = selectedKey ~= nil and marker.key == selectedKey
                local size = selected and 20 or (marker.own and 15 or 12)
                drawBadge(sx, sy, size, marker.icon, selected and "accent" or marker.color, px, py, marker.own == false and 0.85 or 1)
                if marker.label ~= nil and (selected or zoom >= 4 or (zoom >= 3 and marker.own)) then
                    drawLabel(sx, sy + (size + 6) * py, (selected and 13 or 11) * py, marker.label, 1, 1, 1, selected and 1 or 0.85,
                        selected)
                end
            end
        end
    end
end

-- a machine the map shows: one of the farm's own machines as Machines > Fleet counts them (no pallets, big bags,
-- machines borrowed for a contract or shop previews), with a node, and not hanging on another vehicle
function FOMap.isMapMachine(vehicle, farmId)
    return vehicle ~= nil and vehicle.rootNode ~= nil and FOFleet.isOwnMachine(vehicle, farmId)
        and (vehicle.getAttacherVehicle == nil or vehicle:getAttacherVehicle() == nil)
end

local function drawVehicles(area, selectedVehicle, px, py)
    local farmId = FarmOps.getFarmId()
    for _, vehicle in ipairs(FOData.getVehicles()) do
        if FOMap.isMapMachine(vehicle, farmId) then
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

local function drawPins(area, pins, selectedPin, px, py)
    for _, pin in ipairs(pins or {}) do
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
end

-- shapes of the view: {{points = {{x, z}, ...}, color = role, closed = bool, label = text, vertices = bool}, ...}
local function drawShapes(area, shapes, px, py)
    for _, shape in ipairs(shapes or {}) do
        local points = shape.points or {}
        local r, g, b = FarmOps.getColor(shape.color or "accent")
        local n = #points
        drawDotted(area, points, shape.closed == true, px, py, 5, 7, r, g, b, 1, false)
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
end

---------------------------------------------------------------------------------------------------------------------
-- Scale bar and north arrow
---------------------------------------------------------------------------------------------------------------------

FOMap.SCALE_STEPS = {5, 10, 20, 25, 50, 100, 200, 250, 500, 1000, 2000, 2500, 5000}

-- the bar length in meters and pixels for a bar of at most maxPx pixels
function FOMap.scaleBar(area, maxPx)
    local mpp = metersPerPx(area)
    local best = FOMap.SCALE_STEPS[1]
    for _, m in ipairs(FOMap.SCALE_STEPS) do
        if m / mpp <= maxPx then
            best = m
        end
    end
    return best, best / mpp
end

local function drawScale(area, px, py)
    local ax, ay = area.absPosition[1], area.absPosition[2]
    local h = area.absSize[2]
    local meters, barPx = FOMap.scaleBar(area, 140)
    local x, y = ax + 16 * px, ay + h - 30 * py
    local w = barPx * px
    -- a dark plate, the bar with end ticks, the length above
    drawRect(x - 8 * px, y - 8 * py, w + 16 * px, 30 * py, 0, 0, 0, 0.45)
    drawRect(x, y, w, 3 * py, 1, 1, 1, 0.95)
    drawRect(x, y, 2 * px, 8 * py, 1, 1, 1, 0.95)
    drawRect(x + w - 2 * px, y, 2 * px, 8 * py, 1, 1, 1, 0.95)
    drawRect(x + w / 2 - 1 * px, y, 2 * px, 5 * py, 1, 1, 1, 0.8)
    local text = meters >= 1000 and string.format("%s km", FarmOps.formatNumber(meters / 1000, meters % 1000 == 0 and 0 or 1))
        or string.format("%d m", meters)
    drawLabel(x + w / 2, y + 14 * py, 11 * py, text, 1, 1, 1, 0.95, false)
    -- the north arrow in the top right corner (north = up: world -z is at the top of the picture)
    local nx, ny = ax + area.absSize[1] - 26 * px, ay + h - 30 * py
    drawDot(nx, ny, 34 * px, 34 * py, 0, 0, 0, 0.45)
    drawCell("up", nx, ny + 5 * py, 14 * px, 14 * py, 1, 1, 1, 0.95)
    drawLabel(nx, ny - 7 * py, 11 * py, FarmOps.text("map_north"), 1, 1, 1, 0.95, true)
end

---------------------------------------------------------------------------------------------------------------------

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
    if FOMap.overlayId ~= nil and FOMap.overlayKey ~= nil and mapView.layer ~= nil and mapView.layer ~= "none"
        and renderOverlay ~= nil and string.sub(FOMap.overlayKey, 1, #mapView.layer) == mapView.layer then
        drawLayer(area, FOMap.overlayId)
    end
    -- our own density overlays
    local overlays = mapView.overlays
    if FOMapLayers ~= nil then
        if mapView.pfLayer ~= nil then
            drawLayer(area, FOMapLayers.requestPF(mapView.pfLayer))
        end
        if overlays ~= nil and overlays.ownership and mapView.layer ~= "farmlands" then
            drawLayer(area, FOMapLayers.requestTint())
        end
        if mapView.veil then
            drawLayer(area, FOMapLayers.requestVeil())
        end
    end
    local px = screen.pxX or (1 / 1920)
    local py = screen.pxY or (1 / 1080)
    -- the selected row decides what is highlighted (rows of map views carry fieldId / vehicle / pin / key)
    local row = screen.row
    local selectedFieldId = row ~= nil and row.fieldId or mapView.selectedFieldId
    local selectedVehicle = row ~= nil and row.vehicle or nil
    local selectedPin = row ~= nil and row.pin or nil
    if overlays ~= nil then
        drawFields(area, mapView, selectedFieldId, px, py)
    elseif mapView.fields ~= false then
        drawFieldsSimple(area, mapView, selectedFieldId, px, py)
    end
    drawMarkers(area, mapView.markers, row ~= nil and row.key or nil, px, py)
    if mapView.vehicles then
        drawVehicles(area, selectedVehicle, px, py)
    end
    drawPins(area, mapView.pins, selectedPin, px, py)
    drawShapes(area, mapView.shapes, px, py)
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
    drawScale(area, px, py)
    if FOMap.busy or (FOMapLayers ~= nil and FOMapLayers.isBuilding()) then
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

-- the field at a point: an own drawn field (its polygon), the field of the farmland there (a merged member's farmland
-- gives the merged field), else the closest field center within 150 m
function FOMap.fieldAt(x, z)
    local found = FOMapLayers ~= nil and FOMapLayers.fieldAt ~= nil and FOMapLayers.fieldAt(x, z) or nil
    if found ~= nil then
        return found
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

-- the row whose x / z is nearest to a point (markers, machines, pins), within a radius that shrinks when zoomed in
function FOMap.nearestRow(rows, x, z)
    local best, bestD = nil, 60 / FOMap.getZoom() + 15
    for _, row in ipairs(rows or {}) do
        local d = FarmOps.distance(x, z, row.x, row.z)
        if d ~= nil and d < bestD then
            best, bestD = row.key, d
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
    for _, overlay in pairs(FOMap.cells) do
        if overlay.delete ~= nil then
            overlay:delete()
        end
    end
    if FOMapLayers ~= nil and FOMapLayers.reset ~= nil then
        FOMapLayers.reset()
    end
    FOMap.generator, FOMap.picture = nil, nil
    FOMap.cells = {}
    FOMap.overlayId, FOMap.overlayKey, FOMap.busy = nil, nil, false
    FOMap.drag = nil
    FOMap.resetView()
end
