-- FASScreen: the FarmAssist window (gui/FarmAssistScreen.xml, made by tools/make_gui.py).
-- One generic screen for every module. A module tab is a function build(ctx) that returns a VIEW MODEL; this file
-- draws it. Nothing here knows about fields or animals.
--
-- view = {
--   kpis    = {{label, value, sub, color, icon, progress = 0..1}, ...}                     up to 5 tiles
--   main    = "table" (default) | "map" | "chart"
--   columns = {{key, title, w = px | nil (shares the rest), align = "left"|"center"|"right",
--               kind = "text" (default) | "bar" | "badge" | "months", sort = false}, ...}
--   rows    = {{key, icon = cell | {file = path}, iconColor, cells = {[colKey] = value}, sort = {[colKey] = v},
--               dim = bool, detail = detail}, ...}
--             value by kind: text: "text" | {text, color}; bar: {value = 0..1, text, color};
--                            badge: {text, color}; months: {[1..12] = {color, alpha, text}}
--   sort    = {key, desc}            default order (the player can click a header)
--   empty   = "text"                 shown when there are no rows
--   detail  = function(row, ctx) -> detail   (or row.detail)
--   summary = detail                 shown on the right when nothing is selected
--   chart   = {title, legend, bars = {{value, value2, label, color, color2, text}}, format = fn(v) -> text}
--   map     = {layer, ...}           see FASMap
--   tabAction = {text, run = fn(ctx)}  the Extra 2 button
--   status  = "text"
--   live    = false                  don't rebuild every few seconds (lists the player edits)
-- }
-- detail = {title, sub, icon, iconColor, image, badge = {text, color}, lines = {{label, value, color, bar, barColor}},
--           notes, chart = {title, bars = {{value, label, color}}}, actions = {{text, run = fn(row, ctx), enabled}}}
-- An action's run returns true when the view should be built again.
-- ctx = {screen, state (kept per tab), farmId, now, open(moduleId, tabId, rowKey), toast(text, color), confirm(text, fn),
--        askText(prompt, default, fn), refresh()}

FASScreen = {}
local FASScreen_mt = Class(FASScreen, MessageDialog)

FASScreen.NAME = "FarmAssistScreen"
FASScreen.XML = "gui/FarmAssistScreen.xml"
FASScreen.SHEET = "gui/farmAssist_ui.dds"
FASScreen.SHEET_SIZE = 512
FASScreen.CELL = 64
FASScreen.INSET = 2
FASScreen.FULL_UVS = {0, 0, 0, 1, 1, 0, 1, 1}
FASScreen.CLOCK_INTERVAL = 1000
FASScreen.TOAST_TIME = 3500

local L = FASLayout
local GEO = L.GEO
local T = function(key, ...) return FarmAssist.text(key, ...) end

local TABLE_IDS = {"headRule", "sortIcon", "itemList", "itemSliderBox", "emptyText"}
for i = 1, GEO.table.headers do
    table.insert(TABLE_IDS, "head" .. i)
    table.insert(TABLE_IDS, "headButton" .. i)
end
local MAP_IDS = {"mapFrame", "mapBack", "mapArea", "legendTitle", "zoomBg", "zoomText", "mapHint"}
for _, id in ipairs({"zoomOut", "zoomIn", "zoomReset"}) do
    table.insert(MAP_IDS, id .. "Bg")
    table.insert(MAP_IDS, id .. "Icon")
    table.insert(MAP_IDS, id .. "Button")
end
for i = 1, GEO.map.legend do
    table.insert(MAP_IDS, "legSwatch" .. i)
    table.insert(MAP_IDS, "legText" .. i)
    table.insert(MAP_IDS, "legButton" .. i)
end
local CHART_IDS = {"chartTitle", "chartLegend", "chartBase"}
for i = 1, 4 do
    table.insert(CHART_IDS, "chartGrid" .. i)
    table.insert(CHART_IDS, "chartAxis" .. i)
end
for i = 1, GEO.chart.slots do
    table.insert(CHART_IDS, "chartBar" .. i)
    table.insert(CHART_IDS, "chartBarB" .. i)
    table.insert(CHART_IDS, "chartValue" .. i)
    table.insert(CHART_IDS, "chartLabel" .. i)
end

---------------------------------------------------------------------------------------------------------------------
-- Guard: runs a function and catches its error (coroutine), so a broken tab shows a message instead of breaking the
-- window. Errors are logged with their tab. Without coroutines the function runs directly.
---------------------------------------------------------------------------------------------------------------------

function FarmAssist.guard(name, fn, ...)
    if coroutine == nil or coroutine.create == nil then
        return true, fn(...)
    end
    local co = coroutine.create(fn)
    local result = {coroutine.resume(co, ...)}
    if not result[1] then
        FarmAssist.log("ERROR in %s: %s", tostring(name), tostring(result[2]))
        return false, result[2]
    end
    return true, unpack(result, 2)
end

---------------------------------------------------------------------------------------------------------------------
-- Images and colours
---------------------------------------------------------------------------------------------------------------------

local cellIndex = {}
for i, name in ipairs(L.CELLS) do
    cellIndex[name] = i
end

local function cellUVs(name)
    local i = cellIndex[name]
    if i == nil then
        return nil
    end
    local col, row = (i - 1) % 8, math.floor((i - 1) / 8)
    local c, inset = FASScreen.CELL, FASScreen.INSET
    return GuiUtils.getUVs({col * c + inset, row * c + inset, c - 2 * inset, c - 2 * inset},
        {FASScreen.SHEET_SIZE, FASScreen.SHEET_SIZE})
end

function FASScreen.setIcon(element, name)
    if element == nil or element.setImageFilename == nil or name == nil then
        return
    end
    if element.fasIcon == name then
        return
    end
    local uvs = cellUVs(name)
    if uvs == nil then
        return
    end
    element:setImageFilename(FarmAssist.MOD_DIR .. FASScreen.SHEET)
    if element.setImageUVs ~= nil then
        element:setImageUVs(nil, unpack(uvs))
    end
    element.fasIcon = name
    element.fasPicture = nil
end

-- a picture file (shop image, crop icon); false when there is none
function FASScreen.setPicture(element, filename)
    if element == nil or element.setImageFilename == nil or filename == nil or filename == "" then
        return false
    end
    if element.fasPicture ~= filename then
        element:setImageFilename(filename)
        if element.setImageUVs ~= nil then
            element:setImageUVs(nil, unpack(FASScreen.FULL_UVS))
        end
        element.fasPicture = filename
        element.fasIcon = nil
    end
    element:setImageColor(nil, 1, 1, 1, 1)
    return true
end

-- an icon value of a row/detail: a cell name, {file = path} or {cell = name}
function FASScreen.setIconValue(element, value, colorRole)
    if element == nil then
        return
    end
    if value == nil then
        element:setVisible(false)
        return
    end
    element:setVisible(true)
    if type(value) == "table" and value.file ~= nil then
        if FASScreen.setPicture(element, value.file) then
            return
        end
        value = value.cell or "info"
    elseif type(value) == "table" then
        value = value.cell or "info"
    end
    FASScreen.setIcon(element, value)
    FASScreen.setColor(element, colorRole or "dim")
end

function FASScreen.setColor(element, role, alpha, state)
    if element ~= nil and element.setImageColor ~= nil then
        local r, g, b, a = FarmAssist.getColor(role, alpha)
        element:setImageColor(state, r, g, b, a)
    end
end

function FASScreen.setTextColor(element, role, alpha)
    if element ~= nil and element.setTextColor ~= nil then
        element:setTextColor(FarmAssist.getColor(role, alpha))
    end
end

local function setText(element, text)
    if element ~= nil and element.setText ~= nil then
        element:setText(text ~= nil and tostring(text) or "")
    end
end

-- selects an item of a SmoothList (setSelectedItem in FS25, setSelectedIndex in older lists)
local function selectIndex(list, index)
    if list == nil or index == nil or index < 1 then
        return
    end
    if list.setSelectedItem ~= nil then
        list:setSelectedItem(1, index)
    elseif list.setSelectedIndex ~= nil then
        list:setSelectedIndex(index)
    end
end

local function show(element, visible)
    if element ~= nil and element.setVisible ~= nil then
        element:setVisible(visible == true)
    end
end

-- a cell value can be a string or {text, color}
local function textOf(value)
    if type(value) == "table" then
        return value.text ~= nil and tostring(value.text) or ""
    end
    return value ~= nil and tostring(value) or ""
end

local function colorOf(value, default)
    if type(value) == "table" and value.color ~= nil then
        return value.color
    end
    return default
end

---------------------------------------------------------------------------------------------------------------------
-- Theme: every named element gets its sheet cell and its role colour (FASLayout.ROLES / CELL_OF)
---------------------------------------------------------------------------------------------------------------------

-- list backgrounds with state colours (their profiles define the selected / highlighted colours)
local STATE_COLORS = {
    rowBg = {normal = {"row", 0.55}, selected = {"accent", 0.16}, highlighted = {"row", 1}, focused = {"accent", 0.16}},
    rowMark = {normal = {"accent", 0}, selected = {"accent", 1}, focused = {"accent", 1}},
    navBg = {normal = {"panel", 0}, selected = {"panel2", 1}, highlighted = {"panel2", 0.7}, focused = {"panel2", 1}},
}

function FASScreen.paint(element)
    local key = element.id or element.name
    if key ~= nil then
        local role = L.ROLES[key]
        local cell = L.CELL_OF[key]
        if role ~= nil then
            if role[1] == "img" then
                if cell ~= nil then
                    FASScreen.setIcon(element, cell)
                end
                local states = STATE_COLORS[key]
                if states ~= nil and GuiOverlay ~= nil then
                    FASScreen.setColor(element, states.normal[1], states.normal[2])
                    if states.selected ~= nil and GuiOverlay.STATE_SELECTED ~= nil then
                        FASScreen.setColor(element, states.selected[1], states.selected[2], GuiOverlay.STATE_SELECTED)
                    end
                    if states.highlighted ~= nil and GuiOverlay.STATE_HIGHLIGHTED ~= nil then
                        FASScreen.setColor(element, states.highlighted[1], states.highlighted[2], GuiOverlay.STATE_HIGHLIGHTED)
                    end
                    if states.focused ~= nil and GuiOverlay.STATE_FOCUSED ~= nil then
                        FASScreen.setColor(element, states.focused[1], states.focused[2], GuiOverlay.STATE_FOCUSED)
                    end
                else
                    FASScreen.setColor(element, role[2], role[3])
                end
            elseif role[1] == "txt" then
                FASScreen.setTextColor(element, role[2], role[3])
            end
        end
    end
    for _, child in ipairs(element.elements or {}) do
        FASScreen.paint(child)
    end
end

function FASScreen:applyTheme()
    if self.dialogElement ~= nil then
        FASScreen.paint(self.dialogElement)
    end
    self.paintedVersion = FarmAssist.paletteVersion
end

---------------------------------------------------------------------------------------------------------------------
-- Life cycle
---------------------------------------------------------------------------------------------------------------------

function FASScreen.new(target, customMt)
    local self = MessageDialog.new(target, customMt or FASScreen_mt)
    self.modules = {}
    self.moduleIndex = 1
    self.tabIndex = 1
    self.view = nil
    self.rows = {}
    self.tabStates = {}
    self.layoutVersion = 0
    self.pxX = 1 / 1920
    self.pxY = 1 / 1080
    self.pageSelector = {}   -- non-nil: ScreenElement sends MENU_PAGE_PREV / NEXT to onPagePrevious / onPageNext
    return self
end

function FASScreen.register()
    if FASScreen.instance ~= nil then
        return
    end
    local screen = FASScreen.new()
    g_gui:loadGui(FarmAssist.MOD_DIR .. FASScreen.XML, FASScreen.NAME, screen)
    FASScreen.instance = screen
end

function FASScreen.getIsOpen()
    return FASScreen.instance ~= nil and FASScreen.instance.fasIsOpen == true
end

-- opens the window (optionally at a module / tab / row)
function FASScreen.open(moduleId, tabId, rowKey)
    local screen = FASScreen.instance
    if screen == nil then
        return false
    end
    screen.pending = {moduleId = moduleId, tabId = tabId, rowKey = rowKey}
    if screen.fasIsOpen then
        screen:applyPending()
    else
        g_gui:showDialog(FASScreen.NAME)
    end
    return true
end

function FASScreen.toggle()
    if FASScreen.getIsOpen() then
        FASScreen.instance:close()
        return true
    end
    return FASScreen.open()
end

function FASScreen:onGuiSetupFinished()
    FASScreen:superClass().onGuiSetupFinished(self)
    if self.itemList ~= nil then
        self.itemList:setDataSource(self)
        self.itemList:setDelegate(self)
    end
    if self.moduleList ~= nil then
        self.moduleList:setDataSource(self)
        self.moduleList:setDelegate(self)
    end
    self:applyTheme()
end

-- pixels (1920 x 1080 design) -> the game's GUI units, measured on the 1000 x 1000 px ruler
function FASScreen:measure()
    local ruler = self.ruler
    if ruler ~= nil and ruler.size ~= nil and ruler.size[1] > 0 then
        self.pxX = ruler.size[1] / 1000
        self.pxY = ruler.size[2] / 1000
    end
end

function FASScreen:px(x)
    return x * self.pxX
end

function FASScreen:py(y)
    return y * self.pxY
end

-- puts an element at x, y (pixels, top left of its parent) with size w, h
function FASScreen:place(element, x, y, w, h)
    if element == nil then
        return
    end
    if w ~= nil and h ~= nil then
        element:setSize(self:px(w), self:py(h))
    end
    if x ~= nil and y ~= nil then
        element:setPosition(self:px(x), -self:py(y))
    end
end

function FASScreen:onOpen()
    FASScreen:superClass().onOpen(self)
    self.fasIsOpen = true
    self:measure()
    if self.paintedVersion ~= FarmAssist.paletteVersion then
        self:applyTheme()
    end
    self.clockTimer = 0
    self.refreshTimer = 0
    self.toastUntil = 0
    show(self.toastBg, false)
    show(self.toastBar, false)
    show(self.toastText, false)
    FASData.invalidate()
    self:reloadModules()
    setText(self.versionText, "FarmAssist " .. FarmAssist.VERSION)
    setText(self.hotkeyText, T("ui_hotkeyHint"))
    local pending = self.pending or {}
    self.pending = nil
    local settings = FarmAssist.settings or {}
    local moduleId = pending.moduleId
    if moduleId == nil and settings.rememberTab ~= false then
        moduleId = settings.lastModule
    end
    self:selectModule(self:findModuleIndex(moduleId) or 1, pending.tabId, pending.rowKey)
    self:updateTopBar()
    if FocusManager ~= nil and FocusManager.setFocus ~= nil and self.itemList ~= nil then
        if FocusManager.linkElements ~= nil and self.moduleList ~= nil then
            FocusManager:linkElements(self.moduleList, FocusManager.RIGHT, self.itemList)
            FocusManager:linkElements(self.itemList, FocusManager.LEFT, self.moduleList)
        end
        FocusManager:setFocus(self.itemList)
    end
end

function FASScreen:onClose()
    FASScreen:superClass().onClose(self)
    self.fasIsOpen = false
    if FASMap ~= nil then
        FASMap.onScreenClosed()
    end
    FASSettings.markDirty()
end

function FASScreen:applyPending()
    local pending = self.pending
    self.pending = nil
    if pending == nil then
        return
    end
    local index = self:findModuleIndex(pending.moduleId)
    if index ~= nil then
        self:selectModule(index, pending.tabId, pending.rowKey)
    end
end

function FASScreen:update(dt)
    FASScreen:superClass().update(self, dt)
    if not self.fasIsOpen then
        return
    end
    if self.paintedVersion ~= FarmAssist.paletteVersion then
        self:applyTheme()
        self:renderView()
    end
    self.clockTimer = self.clockTimer - dt
    if self.clockTimer <= 0 then
        self.clockTimer = FASScreen.CLOCK_INTERVAL
        self:updateTopBar()
    end
    local live = self.view == nil or self.view.live ~= false
    self.refreshTimer = self.refreshTimer - dt
    if live and self.refreshTimer <= 0 then
        self:rebuild(true)
    end
    if self.toastUntil > 0 and (g_time or 0) > self.toastUntil then
        self.toastUntil = 0
        show(self.toastBg, false)
        show(self.toastBar, false)
        show(self.toastText, false)
    end
    if FASMap ~= nil and self.mainMode == "map" then
        FASMap.update(dt)
        local zoom = FASMap.getZoomText()
        if zoom ~= self.zoomShown then
            self.zoomShown = zoom
            setText(self.zoomText, T("map_zoom", zoom))
        end
    end
end

function FASScreen:draw(...)
    FASScreen:superClass().draw(self, ...)
    if self.fasIsOpen and self.mainMode == "map" and FASMap ~= nil and self.mapArea ~= nil then
        FASMap.draw(self, self.mapArea, self.view ~= nil and self.view.map or nil)
    end
end

function FASScreen:mouseEvent(posX, posY, isDown, isUp, button, eventUsed)
    if self.fasIsOpen and self.mainMode == "map" and FASMap ~= nil and self.mapArea ~= nil and not eventUsed then
        if FASMap.mouseEvent(self, self.mapArea, posX, posY, isDown, isUp, button) then
            eventUsed = true
        end
    end
    return FASScreen:superClass().mouseEvent(self, posX, posY, isDown, isUp, button, eventUsed)
end

---------------------------------------------------------------------------------------------------------------------
-- Modules and tabs
---------------------------------------------------------------------------------------------------------------------

function FASScreen:reloadModules()
    self.modules = FarmAssist.getVisibleModules()
    self.alertCounts = FASData.getAlertCounts()
    self.suppress = true
    if self.moduleList ~= nil then
        self.moduleList:reloadData()
    end
    self.suppress = false
end

function FASScreen:findModuleIndex(id)
    if id == nil then
        return nil
    end
    for i, module in ipairs(self.modules) do
        if module.id == id then
            return i
        end
    end
    -- a link to a module the player hid: show it in the menu until the window closes
    local module = FarmAssist.getModule(id)
    if module ~= nil then
        table.insert(self.modules, module)
        self.suppress = true
        if self.moduleList ~= nil then
            self.moduleList:reloadData()
        end
        self.suppress = false
        return #self.modules
    end
    return nil
end

function FASScreen:getTabState(module, tab)
    local key = module.id .. "/" .. tab.id
    local state = self.tabStates[key]
    if state == nil then
        state = {}
        self.tabStates[key] = state
    end
    return state
end

function FASScreen:selectModule(index, tabId, rowKey)
    local module = self.modules[index]
    if module == nil then
        return
    end
    self.moduleIndex = index
    self.module = module
    local settings = FarmAssist.settings
    if settings ~= nil then
        settings.lastModule = module.id
    end
    local tabIndex = 1
    local wanted = tabId
    if wanted == nil and settings ~= nil and settings.rememberTab ~= false and settings.lastTab ~= nil then
        wanted = settings.lastTab[module.id]
    end
    for i, tab in ipairs(module.tabs) do
        if tab.id == wanted then
            tabIndex = i
        end
    end
    self.suppress = true
    if self.moduleList ~= nil then
        selectIndex(self.moduleList, index)
    end
    self.suppress = false
    self:selectTab(tabIndex, rowKey)
end

function FASScreen:selectTab(index, rowKey)
    local module = self.module
    if module == nil or module.tabs[index] == nil then
        return
    end
    self.tabIndex = index
    self.tab = module.tabs[index]
    local settings = FarmAssist.settings
    if settings ~= nil then
        settings.lastTab = settings.lastTab or {}
        settings.lastTab[module.id] = self.tab.id
    end
    local state = self:getTabState(module, self.tab)
    if rowKey ~= nil then
        state.selectedKey = rowKey
    end
    self:updateTabs()
    self:rebuild(false)
end

function FASScreen:updateTabs()
    local module = self.module
    for i = 1, GEO.tabs.count do
        local tab = module ~= nil and module.tabs[i] or nil
        local active = i == self.tabIndex
        show(self["tabBg" .. i], tab ~= nil)
        show(self["tabText" .. i], tab ~= nil)
        show(self["tabLine" .. i], false)
        show(self["tabButton" .. i], tab ~= nil)
        if tab ~= nil then
            setText(self["tabText" .. i], FarmAssist.tabTitle(module, tab))
            FASScreen.setColor(self["tabBg" .. i], active and "accent" or "panel", active and 1 or 0.75)
            FASScreen.setTextColor(self["tabText" .. i], active and "onAccent" or "dim")
        end
    end
    if module ~= nil and self.tab ~= nil then
        setText(self.titleText, FarmAssist.moduleTitle(module) .. "  ·  " .. FarmAssist.tabTitle(module, self.tab))
    end
end

function FASScreen:onPagePrevious()
    if self.module ~= nil and #self.module.tabs > 1 then
        self:selectTab((self.tabIndex - 2) % #self.module.tabs + 1)
    end
end

function FASScreen:onPageNext()
    if self.module ~= nil and #self.module.tabs > 1 then
        self:selectTab(self.tabIndex % #self.module.tabs + 1)
    end
end

for i = 1, GEO.tabs.count do
    FASScreen["onClickTab" .. i] = function(self)
        if self.module ~= nil and self.module.tabs[i] ~= nil and i ~= self.tabIndex then
            self:selectTab(i)
        end
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Building a view
---------------------------------------------------------------------------------------------------------------------

function FASScreen:makeContext(state)
    local screen = self
    return {
        screen = screen,
        state = state,
        farmId = FarmAssist.getFarmId(),
        now = FarmAssist.now(),
        module = self.module,
        tab = self.tab,
        open = function(moduleId, tabId, rowKey)
            local index = screen:findModuleIndex(moduleId)
            if index ~= nil then
                screen:selectModule(index, tabId, rowKey)
            end
        end,
        toast = function(text, color)
            screen:toast(text, color)
        end,
        confirm = function(text, fn)
            screen:confirm(text, fn)
        end,
        askText = function(prompt, default, fn)
            screen:askText(prompt, default, fn)
        end,
        refresh = function()
            screen.refreshTimer = 0
            FASData.invalidate()
        end,
    }
end

-- builds the current tab's view model and draws it; keep = keep selection and scroll (a refresh)
function FASScreen:rebuild(keep)
    local settings = FarmAssist.settings or {}
    self.refreshTimer = (settings.refresh or 3) * 1000
    local module, tab = self.module, self.tab
    if module == nil or tab == nil then
        return
    end
    local state = self:getTabState(module, tab)
    local ctx = self:makeContext(state)
    self.ctx = ctx
    local view
    if not FarmAssist.hasFarm() and not tab.noFarmNeeded and not module.noFarmNeeded then
        view = {empty = T("ui_noFarm"), rows = {}, columns = {}}
    else
        local ok, result = FarmAssist.guard(module.id .. "/" .. tab.id, tab.build, ctx)
        if ok and type(result) == "table" then
            view = result
        else
            view = {empty = T("ui_tabError", tostring(result)), rows = {}, columns = {}}
        end
    end
    -- a refresh that changed nothing in the list keeps the list as it is (scroll position, selection)
    local signature = FASScreen.signature(view)
    local same = keep and self.view ~= nil and signature == self.viewSignature
    self.view = view
    self.viewSignature = signature
    self.alertCounts = FASData.getAlertCounts()
    if same then
        -- the list stays; tiles, chart, map legend and the details are drawn again (a picked chart, a button's text)
        self:renderKpis(view.kpis or {})
        if self.mainMode == "map" then
            self:renderMapPanel(view)
        elseif self.mainMode == "chart" then
            self:renderChart(view.chart or {})
        end
        local current = nil
        for _, row in ipairs(self.rows or {}) do
            if self.row ~= nil and row.key == self.row.key then
                current = row
            end
        end
        self:setRow(current)
        self:updateStatus()
        return
    end
    if keep and self.moduleList ~= nil then
        -- badges of the side menu
        self.suppress = true
        self.moduleList:reloadData()
        selectIndex(self.moduleList, self.moduleIndex)
        self.suppress = false
    end
    self:renderView()
end

-- a short fingerprint of what the list and details would show
local function valueText(value)
    if type(value) == "table" then
        return tostring(value.text or "") .. tostring(value.value or "") .. tostring(value.color or "")
    end
    return tostring(value)
end

function FASScreen.signature(view)
    local parts = {tostring(view.main), tostring(#(view.rows or {})), tostring(#(view.columns or {})),
                   tostring(view.chart ~= nil and view.chart.title), tostring(view.sort ~= nil and view.sort.key)}
    for _, col in ipairs(view.columns or {}) do
        table.insert(parts, tostring(col.title))
    end
    for _, row in ipairs(view.rows or {}) do
        table.insert(parts, tostring(row.key))
        for key, value in pairs(row.cells or {}) do
            if type(value) == "table" and value.text == nil and value.value == nil then
                -- a months strip
                for m = 1, 12 do
                    table.insert(parts, value[m] ~= nil and valueText(value[m]) or "-")
                end
            else
                table.insert(parts, key .. "=" .. valueText(value))
            end
        end
    end
    return table.concat(parts, "|")
end

function FASScreen:renderView()
    local view = self.view
    if view == nil then
        return
    end
    self:renderKpis(view.kpis or {})
    local mode = view.main or "table"
    self.mainMode = mode
    for _, id in ipairs(TABLE_IDS) do
        show(self[id], mode == "table")
    end
    for _, id in ipairs(MAP_IDS) do
        show(self[id], mode == "map")
    end
    for _, id in ipairs(CHART_IDS) do
        show(self[id], mode == "chart")
    end
    if mode == "map" then
        self:renderMapPanel(view)
    elseif mode == "chart" then
        self:renderChart(view.chart or {})
    end
    self:renderTable(view)
    self:updateStatus()
end

function FASScreen:renderKpis(kpis)
    for i = 1, GEO.kpi.count do
        local kpi = kpis[i]
        local visible = kpi ~= nil
        for _, prefix in ipairs({"kpiBg", "kpiBar", "kpiIcon", "kpiLabel", "kpiValue", "kpiSub", "kpiTrack", "kpiFill"}) do
            show(self[prefix .. i], visible)
        end
        if visible then
            setText(self["kpiLabel" .. i], kpi.label)
            setText(self["kpiValue" .. i], kpi.value)
            setText(self["kpiSub" .. i], kpi.sub)
            local color = kpi.color or "accent"
            FASScreen.setColor(self["kpiBar" .. i], color)
            FASScreen.setTextColor(self["kpiValue" .. i], kpi.valueColor or "text")
            if kpi.icon ~= nil then
                FASScreen.setIcon(self["kpiIcon" .. i], kpi.icon)
                FASScreen.setColor(self["kpiIcon" .. i], color, 0.8)
            else
                show(self["kpiIcon" .. i], false)
            end
            local hasProgress = kpi.progress ~= nil
            show(self["kpiTrack" .. i], hasProgress)
            show(self["kpiFill" .. i], hasProgress)
            if hasProgress then
                local x0 = GEO.tabs.x + (i - 1) * (300 + (1552 - 5 * 300) / 4) + 20
                local w = 260 * FarmAssist.clamp(kpi.progress, 0, 1)
                self:place(self["kpiFill" .. i], x0, GEO.kpi.y + 86, math.max(w, 0.01), 3)
                FASScreen.setColor(self["kpiFill" .. i], color)
            end
        end
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Table
---------------------------------------------------------------------------------------------------------------------

-- assigns the row elements to the view's columns and computes x / width of each
function FASScreen:layoutColumns(columns)
    local g = GEO.table
    local available = g.w - g.iconW - g.pad - 8
    local fixed, flex = 0, 0
    for _, col in ipairs(columns) do
        if col.w ~= nil then
            fixed = fixed + col.w
        else
            flex = flex + 1
        end
    end
    local gap = 10
    local flexW = flex > 0 and math.max(60, (available - fixed - gap * (#columns - 1)) / flex) or 0
    local x = g.iconW
    local slots = {text = 0, bar = 0, badge = 0, months = 0}
    local limits = {text = GEO.cells.text, bar = GEO.cells.bars, badge = GEO.cells.badges, months = 1}
    local layout = {}
    for _, col in ipairs(columns) do
        local kind = col.kind or "text"
        local w = col.w or flexW
        slots[kind] = (slots[kind] or 0) + 1
        if limits[kind] ~= nil and slots[kind] <= limits[kind] then
            table.insert(layout, {col = col, kind = kind, slot = slots[kind], x = x, w = w})
        end
        x = x + w + gap
    end
    self.layoutVersion = self.layoutVersion + 1
    return layout
end

local function alignOf(col)
    if RenderText == nil then
        return nil
    end
    if col.align == "right" then
        return RenderText.ALIGN_RIGHT
    elseif col.align == "center" then
        return RenderText.ALIGN_CENTER
    end
    return RenderText.ALIGN_LEFT
end

local function sortValue(row, col)
    if row.sort ~= nil and row.sort[col.key] ~= nil then
        return row.sort[col.key]
    end
    local value = row.cells ~= nil and row.cells[col.key] or nil
    if type(value) == "table" then
        if value.sort ~= nil then
            return value.sort
        end
        if value.value ~= nil then
            return value.value
        end
        value = value.text
    end
    if value == nil then
        return nil
    end
    local n = tonumber(value)
    if n ~= nil then
        return n
    end
    return FarmAssist.lower(value)
end

function FASScreen:renderTable(view)
    local state = self:getTabState(self.module, self.tab)
    local columns = view.columns or {}
    self.layout = self:layoutColumns(columns)
    -- headers
    local g = GEO.table
    for i = 1, g.headers do
        local item = self.layout[i]
        local head, button = self["head" .. i], self["headButton" .. i]
        local visible = self.mainMode == "table" and item ~= nil
        show(head, visible)
        show(button, visible and item.col.sort ~= false)
        if visible then
            -- size first: the text is laid out (and cut) for the element's size when it is set
            self:place(head, g.x + item.x, g.headerY, item.w, g.headerH)
            self:place(button, g.x + item.x, g.headerY - 4, item.w, g.headerH + 8)
            if head.textAlignment ~= nil then
                head.textAlignment = alignOf(item.col) or head.textAlignment
            end
            setText(head, item.col.title or "")
        end
    end
    -- order
    local rows = {}
    for _, row in ipairs(view.rows or {}) do
        table.insert(rows, row)
    end
    local sortKey, sortDesc = state.sortKey, state.sortDesc
    if sortKey == nil and view.sort ~= nil then
        sortKey, sortDesc = view.sort.key, view.sort.desc
    end
    local sortCol
    for _, col in ipairs(columns) do
        if col.key == sortKey then
            sortCol = col
        end
    end
    if sortCol ~= nil then
        FarmAssist.sortBy(rows, function(row) return sortValue(row, sortCol) end, sortDesc)
    end
    self.rows = rows
    -- the sort arrow on the sorted column's header
    local arrowShown = false
    if self.mainMode == "table" and sortCol ~= nil then
        for i, item in ipairs(self.layout) do
            if item.col == sortCol then
                local head = self["head" .. i]
                FASScreen.setIcon(self.sortIcon, sortDesc and "down" or "up")
                local tw = head ~= nil and head.getTextWidth ~= nil and head:getTextWidth() or 0
                local textPx = tw / self.pxX
                local x = g.x + item.x + math.min(textPx + 6, item.w - 12)
                if item.col.align == "right" then
                    x = g.x + item.x + item.w - textPx - 18
                elseif item.col.align == "center" then
                    x = g.x + item.x + (item.w + textPx) / 2 + 4
                end
                self:place(self.sortIcon, x, g.headerY + 8, 12, 12)
                arrowShown = true
            end
        end
    end
    show(self.sortIcon, arrowShown)
    -- rows
    local wanted = state.selectedKey
    local index = nil
    for i, row in ipairs(rows) do
        if wanted ~= nil and row.key == wanted then
            index = i
        end
    end
    if index == nil and #rows > 0 then
        index = 1
    end
    self.suppress = true
    if self.itemList ~= nil then
        self.itemList:reloadData()
        if index ~= nil then
            selectIndex(self.itemList, index)
        end
    end
    self.suppress = false
    show(self.emptyText, self.mainMode == "table" and #rows == 0)
    setText(self.emptyText, view.empty or T("ui_empty"))
    self:setRow(index ~= nil and rows[index] or nil)
end

function FASScreen:setRow(row)
    self.row = row
    local state = self:getTabState(self.module, self.tab)
    state.selectedKey = row ~= nil and row.key or state.selectedKey
    local detail = nil
    if row ~= nil then
        if row.detail ~= nil then
            detail = row.detail
        elseif self.view ~= nil and self.view.detail ~= nil then
            local ok, result = FarmAssist.guard("detail " .. tostring(self.tab ~= nil and self.tab.id), self.view.detail, row, self.ctx)
            if ok then
                detail = result
            else
                detail = {title = T("ui_error"), notes = tostring(result)}
            end
        end
    end
    if detail == nil and self.view ~= nil then
        detail = self.view.summary
    end
    self.detail = detail
    self:renderDetail(detail)
    if self.mainMode == "map" and FASMap ~= nil then
        FASMap.onRowSelected(row)
    end
end

-- selects the row with this key (from the map, or a link from another module)
function FASScreen:selectRowKey(key)
    local state = self:getTabState(self.module, self.tab)
    state.selectedKey = key
    for i, row in ipairs(self.rows or {}) do
        if row.key == key then
            self.suppress = true
            if self.itemList ~= nil then
                selectIndex(self.itemList, i)
            end
            self.suppress = false
            self:setRow(row)
            return true
        end
    end
    return false
end

function FASScreen:getNumberOfItemsInSection(list, section)
    if list == self.moduleList then
        return #self.modules
    end
    return #(self.rows or {})
end

local function cellElements(cell)
    if cell.fasEls == nil then
        local els = {}
        local function walk(element)
            if element.name ~= nil then
                els[element.name] = element
            end
            for _, child in ipairs(element.elements or {}) do
                walk(child)
            end
        end
        walk(cell)
        cell.fasEls = els
    end
    return cell.fasEls
end

function FASScreen:populateCellForItemInSection(list, section, index, cell)
    if cell.fasPaintedVersion ~= FarmAssist.paletteVersion then
        FASScreen.paint(cell)
        cell.fasPaintedVersion = FarmAssist.paletteVersion
    end
    if list == self.moduleList then
        self:populateModule(cell, self.modules[index])
    else
        self:populateRow(cell, self.rows[index])
    end
end

function FASScreen:populateModule(cell, module)
    if module == nil then
        return
    end
    local els = cellElements(cell)
    local active = module == self.module
    setText(els.navLabel, FarmAssist.moduleTitle(module))
    FASScreen.setTextColor(els.navLabel, active and "text" or "dim")
    FASScreen.setIcon(els.navIcon, module.icon)
    FASScreen.setColor(els.navIcon, active and "accent" or "dim")
    show(els.navBar, active)
    local counts = self.alertCounts ~= nil and self.alertCounts[module.id] or nil
    local count = counts ~= nil and counts.count or 0
    if module.badge ~= nil then
        local ok, value = FarmAssist.guard("badge " .. module.id, module.badge)
        if ok and value ~= nil then
            count = value
        end
    end
    local hasBadge = count ~= nil and count > 0
    show(els.navBadgeBg, hasBadge)
    show(els.navBadge, hasBadge)
    if hasBadge then
        setText(els.navBadge, count > 99 and "99+" or tostring(count))
        local severity = counts ~= nil and counts.severity or 2
        FASScreen.setColor(els.navBadgeBg, FASData.severityColor(severity))
        FASScreen.setTextColor(els.navBadge, "bg")
    end
end

function FASScreen:applyRowLayout(cell, els)
    if cell.fasLayoutVersion == self.layoutVersion then
        return
    end
    cell.fasLayoutVersion = self.layoutVersion
    local h = GEO.table.row
    local used = {}
    for _, item in ipairs(self.layout or {}) do
        local s = item.slot
        if item.kind == "text" then
            local el = els["rowC" .. s]
            used["rowC" .. s] = true
            self:place(el, item.x, 0, item.w, h)
            if el ~= nil then
                el.textAlignment = alignOf(item.col) or el.textAlignment
            end
        elseif item.kind == "bar" then
            local barW = math.max(item.w - 70, 30)
            self:place(els["rowB" .. s .. "Bg"], item.x, 15, barW, 12)
            self:place(els["rowB" .. s .. "Text"], item.x + barW + 6, 0, 64, h)
            used["rowB" .. s] = barW
        elseif item.kind == "badge" then
            self:place(els["rowG" .. s .. "Bg"], item.x, 10, item.w - 4, 22)
            self:place(els["rowG" .. s .. "Text"], item.x, 10, item.w - 4, 22)
            used["rowG" .. s] = true
        elseif item.kind == "months" then
            local cw = (item.w - 11 * 2) / 12
            for m = 1, 12 do
                local x = item.x + (m - 1) * (cw + 2)
                self:place(els["rowM" .. m .. "Bg"], x, 9, cw, 24)
                self:place(els["rowM" .. m .. "Text"], x, 9, cw, 24)
            end
            used.months = true
        end
    end
    cell.fasUsed = used
end

function FASScreen:populateRow(cell, row)
    local els = cellElements(cell)
    self:applyRowLayout(cell, els)
    local used = cell.fasUsed or {}
    if row == nil then
        return
    end
    FASScreen.setIconValue(els.rowIcon, row.icon, row.iconColor)
    -- hide every slot first, then fill the used ones
    for i = 1, GEO.cells.text do
        show(els["rowC" .. i], used["rowC" .. i] == true)
    end
    for i = 1, GEO.cells.bars do
        show(els["rowB" .. i .. "Bg"], false)
        show(els["rowB" .. i .. "Fill"], false)
        show(els["rowB" .. i .. "Text"], false)
    end
    for i = 1, GEO.cells.badges do
        show(els["rowG" .. i .. "Bg"], false)
        show(els["rowG" .. i .. "Text"], false)
    end
    for m = 1, 12 do
        show(els["rowM" .. m .. "Bg"], false)
        show(els["rowM" .. m .. "Text"], false)
    end
    local baseText = row.dim and "faint" or "text"
    for _, item in ipairs(self.layout or {}) do
        local value = row.cells ~= nil and row.cells[item.col.key] or nil
        local s = item.slot
        if item.kind == "text" then
            local el = els["rowC" .. s]
            setText(el, textOf(value))
            FASScreen.setTextColor(el, colorOf(value, item.col.color or baseText))
        elseif item.kind == "bar" and type(value) == "table" then
            local barW = used["rowB" .. s] or 60
            local bg, fill, text = els["rowB" .. s .. "Bg"], els["rowB" .. s .. "Fill"], els["rowB" .. s .. "Text"]
            show(bg, true)
            show(text, true)
            local v = FarmAssist.clamp(tonumber(value.value) or 0, 0, 1)
            show(fill, v > 0.005)
            self:place(fill, item.x, 15, math.max(barW * v, 1), 12)
            FASScreen.setColor(fill, value.color or "accent")
            FASScreen.setColor(bg, "line")
            setText(text, value.text or FarmAssist.formatPercent(v))
            FASScreen.setTextColor(text, value.textColor or "dim")
        elseif item.kind == "badge" and value ~= nil and textOf(value) ~= "" then
            local bg, text = els["rowG" .. s .. "Bg"], els["rowG" .. s .. "Text"]
            show(bg, true)
            show(text, true)
            local color = colorOf(value, "accent")
            FASScreen.setColor(bg, color, 0.2)
            setText(text, textOf(value))
            FASScreen.setTextColor(text, color)
        elseif item.kind == "months" and type(value) == "table" then
            for m = 1, 12 do
                local month = value[m]
                local bg, text = els["rowM" .. m .. "Bg"], els["rowM" .. m .. "Text"]
                show(bg, true)
                if month ~= nil then
                    FASScreen.setColor(bg, month.color or "accent", month.alpha or 0.85)
                    show(text, month.text ~= nil)
                    setText(text, month.text)
                    FASScreen.setTextColor(text, month.textColor or "onAccent")
                else
                    FASScreen.setColor(bg, "line", 0.35)
                end
            end
        end
    end
end

function FASScreen:onListSelectionChanged(list, section, index)
    if self.suppress then
        return
    end
    if list == self.moduleList then
        if index ~= self.moduleIndex and self.modules[index] ~= nil then
            self:selectModule(index)
        end
    elseif list == self.itemList then
        local row = self.rows[index]
        if row ~= nil and row ~= self.row then
            self:setRow(row)
        end
    end
end

for i = 1, GEO.table.headers do
    FASScreen["onClickHeader" .. i] = function(self)
        local item = self.layout ~= nil and self.layout[i] or nil
        if item == nil or item.col.sort == false then
            return
        end
        local state = self:getTabState(self.module, self.tab)
        local current = state.sortKey
        if current == nil and self.view ~= nil and self.view.sort ~= nil then
            current = self.view.sort.key
            state.sortDesc = self.view.sort.desc
        end
        if current == item.col.key then
            state.sortDesc = not state.sortDesc
        else
            state.sortKey = item.col.key
            state.sortDesc = item.col.desc == true
        end
        state.sortKey = item.col.key
        self:renderTable(self.view)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Detail panel
---------------------------------------------------------------------------------------------------------------------

function FASScreen:renderDetail(detail)
    local has = detail ~= nil
    for _, id in ipairs({"detailTitle", "detailSub", "detailRule", "detailPicTile"}) do
        show(self[id], has)
    end
    show(self.detailEmpty, not has)
    setText(self.detailEmpty, T("ui_selectRow"))
    if not has then
        for _, id in ipairs({"detailIcon", "detailPicture", "detailBadgeBg", "detailBadge", "detailNotes", "miniTitle"}) do
            show(self[id], false)
        end
        for i = 1, GEO.detail.rows do
            show(self["lineLabel" .. i], false)
            show(self["lineValue" .. i], false)
            show(self["lineTrack" .. i], false)
            show(self["lineFill" .. i], false)
        end
        for i = 1, GEO.mini.slots do
            show(self["miniBar" .. i], false)
            show(self["miniLabel" .. i], false)
        end
        self:renderActions({})
        return
    end
    setText(self.detailTitle, detail.title)
    setText(self.detailSub, detail.sub)
    -- picture or icon
    local hasPicture = detail.image ~= nil and FASScreen.setPicture(self.detailPicture, detail.image)
    show(self.detailPicture, hasPicture)
    show(self.detailIcon, not hasPicture)
    if not hasPicture then
        FASScreen.setIcon(self.detailIcon, detail.icon or (self.module ~= nil and self.module.icon) or "info")
        FASScreen.setColor(self.detailIcon, detail.iconColor or "accent")
    end
    -- badge
    local badge = detail.badge
    local hasBadge = badge ~= nil and textOf(badge) ~= ""
    show(self.detailBadgeBg, hasBadge)
    show(self.detailBadge, hasBadge)
    if hasBadge then
        local color = colorOf(badge, "accent")
        -- measure at full width, then fit the pill to the text
        self:place(self.detailBadge, GEO.detail.x + 20, 280 + 78, GEO.detail.w - 160, 26)
        setText(self.detailBadge, textOf(badge))
        FASScreen.setColor(self.detailBadgeBg, color, 0.2)
        FASScreen.setTextColor(self.detailBadge, color)
        local tw = self.detailBadge.getTextWidth ~= nil and self.detailBadge:getTextWidth() / self.pxX or 140
        local w = math.min(math.max(tw + 28, 80), GEO.detail.w - 160)
        self:place(self.detailBadgeBg, GEO.detail.x + 20, 280 + 78, w, 26)
        self:place(self.detailBadge, GEO.detail.x + 20, 280 + 78, w, 26)
        setText(self.detailBadge, textOf(badge))
    end
    -- lines
    local g = GEO.detail
    local lines = detail.lines or {}
    for i = 1, g.rows do
        local line = lines[i]
        local label, value = self["lineLabel" .. i], self["lineValue" .. i]
        local track, fill = self["lineTrack" .. i], self["lineFill" .. i]
        show(label, line ~= nil)
        show(value, line ~= nil)
        local hasBar = line ~= nil and line.bar ~= nil
        show(track, hasBar)
        show(fill, hasBar)
        if line ~= nil then
            local y = g.rowY + (i - 1) * g.rowH
            if hasBar then
                self:place(value, g.x + 230, y, g.w - 250 - g.barW - 12, g.rowH)
                local v = FarmAssist.clamp(tonumber(line.bar) or 0, 0, 1)
                show(fill, v > 0.005)
                self:place(fill, g.x + g.w - 20 - g.barW, y + 12, math.max(g.barW * v, 1), 6)
                FASScreen.setColor(fill, line.barColor or line.color or "accent")
            else
                self:place(value, g.x + 250, y, g.w - 270, g.rowH)
            end
            if line.header then
                setText(label, line.label)
                FASScreen.setTextColor(label, "accent")
                setText(value, line.value or "")
                FASScreen.setTextColor(value, "faint")
            else
                setText(label, line.label)
                FASScreen.setTextColor(label, "dim")
                setText(value, line.value)
                FASScreen.setTextColor(value, line.color or "text")
            end
        end
    end
    -- mini chart or notes
    local chart = detail.chart
    local hasChart = chart ~= nil and chart.bars ~= nil and #chart.bars > 0
    show(self.detailNotes, not hasChart and detail.notes ~= nil)
    setText(self.detailNotes, detail.notes)
    show(self.miniTitle, hasChart)
    for i = 1, GEO.mini.slots do
        show(self["miniBar" .. i], false)
        show(self["miniLabel" .. i], false)
    end
    if hasChart then
        setText(self.miniTitle, chart.title)
        local maxV = 0
        for _, bar in ipairs(chart.bars) do
            maxV = math.max(maxV, math.abs(tonumber(bar.value) or 0))
        end
        local slots = GEO.mini.slots
        local slotW = (g.w - 40) / slots
        local first = math.max(1, #chart.bars - slots + 1)
        for i = 1, slots do
            local bar = chart.bars[first + i - 1]
            if bar ~= nil then
                local el, label = self["miniBar" .. i], self["miniLabel" .. i]
                local v = maxV > 0 and math.abs(tonumber(bar.value) or 0) / maxV or 0
                local h = math.max(GEO.mini.h * v, 1)
                local x = g.x + 20 + (i - 1) * slotW
                self:place(el, x + slotW * 0.2, GEO.mini.y + GEO.mini.h - h, slotW * 0.6, h)
                FASScreen.setColor(el, bar.color or ((tonumber(bar.value) or 0) < 0 and "bad" or "accent"))
                show(el, true)
                show(label, true)
                setText(label, bar.label or "")
            end
        end
    end
    self:renderActions(detail.actions or {})
end

function FASScreen:renderActions(actions)
    self.actions = actions
    for i = 1, GEO.actions.count do
        local action = actions[i]
        local visible = action ~= nil
        show(self["actionBg" .. i], visible)
        show(self["actionText" .. i], visible)
        show(self["actionButton" .. i], visible)
        if visible then
            local enabled = action.enabled ~= false
            setText(self["actionText" .. i], action.text)
            local primary = i == 1 or action.primary
            FASScreen.setColor(self["actionBg" .. i], enabled and (primary and "accent" or "panel2") or "line", enabled and 1 or 0.5)
            FASScreen.setTextColor(self["actionText" .. i], enabled and (primary and "onAccent" or "text") or "faint")
            if self["actionButton" .. i].setDisabled ~= nil then
                self["actionButton" .. i]:setDisabled(not enabled)
            end
        end
    end
    self:updateButtons()
end

-- the game's buttons at the bottom: OK / Activate / Extra 1 = the detail actions, Extra 2 = the tab's own action
function FASScreen:updateButtons()
    local actions = self.actions or {}
    local map = {{self.okButton, self.okSeparator, actions[1]},
                 {self.activateButton, self.activateSeparator, actions[2]},
                 {self.extra1Button, self.extra1Separator, actions[3]}}
    for _, m in ipairs(map) do
        local button, separator, action = m[1], m[2], m[3]
        local visible = action ~= nil and action.enabled ~= false
        show(button, visible)
        show(separator, visible)
        if button ~= nil and visible then
            button:setText(action.text)
            if button.setDisabled ~= nil then
                button:setDisabled(false)
            end
        elseif button ~= nil and button.setDisabled ~= nil then
            button:setDisabled(true)
        end
    end
    local tabAction = self.view ~= nil and self.view.tabAction or nil
    show(self.extra2Button, tabAction ~= nil)
    show(self.extra2Separator, tabAction ~= nil)
    if self.extra2Button ~= nil then
        if tabAction ~= nil then
            self.extra2Button:setText(tabAction.text)
        end
        if self.extra2Button.setDisabled ~= nil then
            self.extra2Button:setDisabled(tabAction == nil)
        end
    end
    if self.buttonBox ~= nil and self.buttonBox.invalidateLayout ~= nil then
        self.buttonBox:invalidateLayout()
    end
end

function FASScreen:runAction(index)
    local action = self.actions ~= nil and self.actions[index] or nil
    if action == nil or action.enabled == false or action.run == nil then
        return
    end
    local ok, again = FarmAssist.guard("action " .. tostring(action.text), action.run, self.row, self.ctx)
    if not ok then
        self:toast(T("ui_error"), "bad")
    elseif again then
        FASData.invalidate()
        self:rebuild(true)
    end
end

for i = 1, GEO.actions.count do
    FASScreen["onClickAction" .. i] = function(self)
        self:runAction(i)
    end
end

function FASScreen:onClickOk()
    self:runAction(1)
end

function FASScreen:onClickActivate()
    self:runAction(2)
end

function FASScreen:onClickExtra1()
    self:runAction(3)
end

function FASScreen:onClickExtra2()
    local tabAction = self.view ~= nil and self.view.tabAction or nil
    if tabAction ~= nil and tabAction.run ~= nil then
        local ok, again = FarmAssist.guard("tab action", tabAction.run, self.ctx)
        if ok and again ~= false then
            FASData.invalidate()
            self:rebuild(true)
        end
    end
end

function FASScreen:onClickClose()
    self:close()
end

function FASScreen:onClickBack()
    self:close()
    return false
end

function FASScreen:onClickBell()
    local index = self:findModuleIndex("home")
    if index ~= nil then
        self:selectModule(index, "notifications")
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Map panel and chart
---------------------------------------------------------------------------------------------------------------------

function FASScreen:renderMapPanel(view)
    local map = view.map or {}
    local legend = map.legend or {}
    setText(self.legendTitle, map.legendTitle or T("ui_legend"))
    for i = 1, GEO.map.legend do
        local item = legend[i]
        show(self["legSwatch" .. i], item ~= nil)
        show(self["legText" .. i], item ~= nil)
        show(self["legButton" .. i], item ~= nil and item.run ~= nil)
        if item ~= nil then
            setText(self["legText" .. i], item.text)
            FASScreen.setTextColor(self["legText" .. i], item.off and "faint" or "text")
            FASScreen.setIcon(self["legSwatch" .. i], item.icon or "round")
            local swatch = self["legSwatch" .. i]
            if type(item.color) == "table" and swatch ~= nil then
                -- the game's map colours are already GUI colours
                swatch:setImageColor(nil, item.color[1], item.color[2], item.color[3], item.off and 0.3 or 1)
            else
                FASScreen.setColor(swatch, item.color or "accent", item.off and 0.3 or 1)
            end
        end
    end
    self.legend = legend
    setText(self.mapHint, T("map_hint"))
    setText(self.zoomText, T("map_zoom", FASMap.getZoomText()))
end

function FASScreen:onClickZoomIn()
    FASMap.zoomBy(1)
end

function FASScreen:onClickZoomOut()
    FASMap.zoomBy(-1)
end

function FASScreen:onClickZoomReset()
    FASMap.resetView()
end

for i = 1, GEO.map.legend do
    FASScreen["onClickLegend" .. i] = function(self)
        local item = self.legend ~= nil and self.legend[i] or nil
        if item ~= nil and item.run ~= nil then
            local ok, again = FarmAssist.guard("legend", item.run, self.ctx)
            if ok and again ~= false then
                self:rebuild(true)
            end
        end
    end
end

function FASScreen:renderChart(chart)
    local g = GEO.chart
    setText(self.chartTitle, chart.title or "")
    setText(self.chartLegend, chart.legend or "")
    local bars = chart.bars or {}
    local maxV, minV = 0, 0
    for _, bar in ipairs(bars) do
        local v1, v2 = tonumber(bar.value) or 0, tonumber(bar.value2) or 0
        maxV = math.max(maxV, v1, v2)
        minV = math.min(minV, v1, v2)
    end
    if maxV == minV then
        maxV = minV + 1
    end
    local format = chart.format or function(v) return FarmAssist.formatNumber(v, 0) end
    -- grid lines: top = max, bottom = min (0 when nothing is negative)
    for i = 1, 4 do
        local v = maxV - (maxV - minV) * (i - 1) / 4
        setText(self["chartAxis" .. i], format(v))
    end
    local range = maxV - minV
    local zeroY = g.y + g.h * (maxV / range)
    self:place(self.chartBase, g.x, zeroY, g.w, 1)
    local slots = g.slots
    local slotW = g.w / slots
    local first = math.max(1, #bars - slots + 1)
    for i = 1, slots do
        local bar = bars[first + i - 1]
        local el, el2 = self["chartBar" .. i], self["chartBarB" .. i]
        local value, label = self["chartValue" .. i], self["chartLabel" .. i]
        show(el, bar ~= nil)
        show(el2, bar ~= nil and bar.value2 ~= nil)
        show(value, bar ~= nil and bar.text ~= nil)
        show(label, bar ~= nil)
        if bar ~= nil then
            local x = g.x + (i - 1) * slotW
            local v = tonumber(bar.value) or 0
            local h = math.max(math.abs(v) / range * g.h, 1)
            local top = v >= 0 and zeroY - h or zeroY
            local twoSeries = bar.value2 ~= nil
            local w1 = twoSeries and slotW * 0.36 or slotW * 0.64
            self:place(el, x + slotW * 0.18, top, w1, h)
            FASScreen.setColor(el, bar.color or (v < 0 and "bad" or "accent"))
            if twoSeries then
                local v2 = tonumber(bar.value2) or 0
                local h2 = math.max(math.abs(v2) / range * g.h, 1)
                local top2 = v2 >= 0 and zeroY - h2 or zeroY
                self:place(el2, x + slotW * 0.18 + w1 + 2, top2, w1, h2)
                FASScreen.setColor(el2, bar.color2 or "info")
            end
            if bar.text ~= nil then
                self:place(value, x, top - 18, slotW, 16)
                setText(value, bar.text)
            end
            self:place(label, x, g.y + g.h + 6, slotW, 18)
            setText(label, bar.label or "")
            FASScreen.setTextColor(label, bar.current and "accent" or "faint")
        end
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Top bar, status line, toast, dialogs
---------------------------------------------------------------------------------------------------------------------

function FASScreen:updateTopBar()
    local now = FarmAssist.now()
    setText(self.dateText, FarmAssist.formatNow(now))
    setText(self.moneyText, FarmAssist.formatMoney(FarmAssist.getBalance()))
    local temp, icon = nil, "sun"
    local env = FarmAssist.getEnvironment()
    local weather = env ~= nil and env.weather or nil
    if weather ~= nil then
        if weather.getCurrentTemperature ~= nil then
            temp = weather:getCurrentTemperature()
        end
        if weather.getIsRaining ~= nil and weather:getIsRaining() then
            icon = "rain"
        elseif temp ~= nil and temp < 0 then
            icon = "snow"
        end
    end
    setText(self.weatherText, temp ~= nil and FarmAssist.formatTemperature(temp) or "")
    show(self.weatherIcon, temp ~= nil)
    FASScreen.setIcon(self.weatherIcon, icon)
    -- farm card
    local farm = FarmAssist.getFarm()
    setText(self.farmName, farm ~= nil and farm.name or T("ui_noFarmShort"))
    setText(self.farmSub, T("ui_yearSeason", now.year, FarmAssist.seasonName(now.period)))
    if farm ~= nil and self.farmColor ~= nil then
        if FASPlayers ~= nil and FASPlayers.getFarmColor ~= nil then
            local c = FASPlayers.getFarmColor(farm)
            if c ~= nil then
                FASScreen.setColor(self.farmColor, c)
            end
        elseif farm.getColor ~= nil then
            local c = farm:getColor()
            if c ~= nil then
                self.farmColor:setImageColor(nil, c[1], c[2], c[3], 1)
            end
        end
    end
    local players = FASPlayers ~= nil and FASPlayers.countOnline ~= nil and FASPlayers.countOnline() or nil
    setText(self.farmSub2, players ~= nil and FarmAssist.isMultiplayer() and T("ui_playersOnline", players) or "")
    -- bell
    local unread = FASNotify ~= nil and FASNotify.getUnreadCount() or 0
    show(self.bellBadge, unread > 0)
    show(self.bellCount, unread > 0)
    setText(self.bellCount, unread > 9 and "9+" or tostring(unread))
    FASScreen.setColor(self.bellIcon, unread > 0 and "text" or "dim")
end

function FASScreen:updateStatus()
    local view = self.view or {}
    local text = view.status
    if text == nil then
        local n = #(self.rows or {})
        if (view.main or "table") == "table" then
            text = T("ui_rowsUpdated", n, FarmAssist.formatClock(FarmAssist.now()))
        else
            text = T("ui_updated", FarmAssist.formatClock(FarmAssist.now()))
        end
    end
    setText(self.statusText, text)
end

function FASScreen:toast(text, color)
    if text == nil then
        return
    end
    setText(self.toastText, text)
    FASScreen.setColor(self.toastBar, color or "accent")
    show(self.toastBg, true)
    show(self.toastBar, true)
    show(self.toastText, true)
    self.toastUntil = (g_time or 0) + FASScreen.TOAST_TIME
end

function FASScreen:confirm(text, fn)
    if YesNoDialog == nil or YesNoDialog.show == nil then
        fn()
        return
    end
    local screen = self
    YesNoDialog.show(function(_, yes)
        if yes then
            local ok, again = FarmAssist.guard("confirm", fn)
            if ok and again ~= false then
                FASData.invalidate()
                screen:rebuild(true)
            end
        end
    end, self, text, T("ui_brand"))
end

function FASScreen:askText(prompt, default, fn)
    if TextInputDialog == nil or TextInputDialog.show == nil then
        return
    end
    local screen = self
    TextInputDialog.show(function(_, text, clickOk)
        if clickOk and text ~= nil then
            local ok, again = FarmAssist.guard("text input", fn, text)
            if ok and again ~= false then
                FASData.invalidate()
                screen:rebuild(true)
            end
        end
    end, self, default or "", prompt, prompt, 120, T("ui_ok"))
end

---------------------------------------------------------------------------------------------------------------------
-- Loading (players only; a dedicated server has no screens)
---------------------------------------------------------------------------------------------------------------------

if Mission00 ~= nil and Mission00.loadMission00Finished ~= nil then
    Mission00.loadMission00Finished = Utils.appendedFunction(Mission00.loadMission00Finished, function()
        if g_dedicatedServer == nil then
            FASScreen.register()
        end
    end)
end
