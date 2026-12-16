-- The game, as far as FarmOps uses it, for the offline tests (tests/test_offline.py, Lua 5.1 via lupa).
-- Engine functions, the GUI (elements built from gui/FarmOpsScreen.xml by the Python side: FAKE_GUI_TREE), and a small
-- savegame: two farms, 8 fields in different states, crops with growth tables, a few placeables.
-- Domain fakes (animals, productions, vehicles, missions, ...) are in tests/fake/*.lua, loaded after this file.

logs, warnings, errors = {}, {}, {}
notifications = {}
missingTexts = {}

local realPrint = print
function print(text)
    local s = tostring(text)
    logs[#logs + 1] = s
    if string.find(s, "ERROR", 1, true) then
        errors[#errors + 1] = s
    end
end

Logging = {
    warning = function(fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end,
    info = function(fmt, ...) logs[#logs + 1] = string.format(fmt, ...) end,
    error = function(fmt, ...) errors[#errors + 1] = string.format(fmt, ...) end,
    xmlWarning = function(xml, fmt, ...) warnings[#warnings + 1] = string.format(fmt, ...) end,
}

function Class(members, baseClass)
    members = members or {}
    local mt = {__index = members}
    if baseClass ~= nil then
        setmetatable(members, {__index = baseClass})
    end
    members.superClass = function() return baseClass end
    return mt
end

Utils = {
    appendedFunction = function(old, new) return function(...) if old ~= nil then old(...) end return new(...) end end,
    prependedFunction = function(old, new) return function(...) new(...) if old ~= nil then return old(...) end end end,
    overwrittenFunction = function(old, new) return function(self, ...) return new(self, old, ...) end end,
    getNoNil = function(v, d) if v == nil then return d end return v end,
}

function string.split(s, sep)
    local out = {}
    for part in string.gmatch(s, "([^" .. sep .. "]+)") do
        out[#out + 1] = part
    end
    return out
end

g_time = 100000
g_currentModName = "FS25_FarmOps"
g_currentModDirectory = "mods/FS25_FarmOps/"
g_modSettingsDirectory = "profile/modSettings/"
g_screenWidth, g_screenHeight = 1920, 1080
g_pixelSizeX, g_pixelSizeY = 1 / 1920, 1 / 1080

---------------------------------------------------------------------------------------------------------------------
-- Files and XML (in memory)
---------------------------------------------------------------------------------------------------------------------

files = {}          -- path -> {key -> value}
FAKE_XML = FAKE_XML or {}

function fileExists(path) return files[path] ~= nil or FAKE_XML[path] ~= nil end
function createFolder(path) end
function getUserProfileAppPath() return "profile/" end

XMLFile = {}
local function newXML(path, data)
    local x = {path = path, data = data}
    function x:getValue(key, default)
        local v = self.data[key]
        if v == nil then return default end
        return v
    end
    function x:getString(key, d) local v = self:getValue(key, d) if v == nil then return nil end return tostring(v) end
    function x:getInt(key, d) local v = self:getValue(key, d) if v == nil then return nil end return math.floor(tonumber(v)) end
    function x:getFloat(key, d) local v = self:getValue(key, d) if v == nil then return nil end return tonumber(v) end
    function x:getBool(key, d)
        local v = self:getValue(key, d)
        if v == nil then return nil end
        return v == true or v == "true"
    end
    function x:setValue(key, v) self.data[key] = v end
    x.setString, x.setInt, x.setFloat, x.setBool = x.setValue, x.setValue, x.setValue, x.setValue
    function x:save() files[self.path] = self.data end
    function x:delete() end
    return x
end
function XMLFile.create(name, path, root) return newXML(path, {}) end
function XMLFile.loadIfExists(name, path)
    if files[path] ~= nil then
        local copy = {}
        for k, v in pairs(files[path]) do copy[k] = v end
        return newXML(path, copy)
    end
    return nil
end
function XMLFile.load(name, path)
    if FAKE_XML[path] ~= nil then
        return newXML(path, FAKE_XML[path])
    end
    return XMLFile.loadIfExists(name, path)
end

---------------------------------------------------------------------------------------------------------------------
-- Texts
---------------------------------------------------------------------------------------------------------------------

TEXTS = TEXTS or {}
g_i18n = {}
function g_i18n:hasText(key)
    if TEXTS[key] == nil and string.sub(key, 1, 4) == "fo_" then
        missingTexts[key] = true
    end
    return TEXTS[key] ~= nil
end
function g_i18n:getText(key) return TEXTS[key] or ("MISSING:" .. key) end
function g_i18n:formatNumber(v, decimals)
    local text = string.format("%." .. (decimals or 0) .. "f", v)
    local int, frac = text:match("^(-?%d+)(.*)$")
    int = int:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^(-?),", "%1")
    return int .. frac
end
function g_i18n:formatMoney(v, decimals, addCurrency, prefix) return self:formatNumber(v, 0) .. " €" end
function g_i18n:formatArea(ha, decimals) return string.format("%." .. (decimals or 2) .. "f ha", ha) end
function g_i18n:formatVolume(l, decimals) return self:formatNumber(l, decimals or 0) .. " l" end
function g_i18n:formatDistance(m) return string.format("%d m", m) end
function g_i18n:getCurrencySymbol() return "€" end
local PERIODS = {"March", "April", "May", "June", "July", "August", "September", "October", "November", "December",
                 "January", "February"}
function g_i18n:formatPeriod(p, short)
    local name = PERIODS[p] or "?"
    if short then return string.sub(name, 1, 3) end
    return name
end
function utf8ToLower(s) return string.lower(s) end

---------------------------------------------------------------------------------------------------------------------
-- Rendering and overlays
---------------------------------------------------------------------------------------------------------------------

RenderText = {ALIGN_LEFT = 0, ALIGN_CENTER = 1, ALIGN_RIGHT = 2}
rendered = {}
function renderText(x, y, size, text) rendered[#rendered + 1] = text end
function setTextColor() end
function setTextBold() end
function setTextAlignment() end
function renderOverlay() end
function getBitVectorMapPoint(map, x, z, first, num) return map.value or 0 end

GuiUtils = {}
function GuiUtils.getUVs(rect, size)
    local x, y, w, h = rect[1] / size[1], rect[2] / size[2], rect[3] / size[1], rect[4] / size[2]
    return {x, 1 - y - h, x, 1 - y, x + w, 1 - y - h, x + w, 1 - y}
end

Overlay = {}
local Overlay_mt = {__index = Overlay}
function Overlay.new(filename, x, y, w, h) return setmetatable({filename = filename}, Overlay_mt) end
function Overlay:setUVs(uvs) self.uvs = uvs end
function Overlay:setPosition(x, y) self.x, self.y = x, y end
function Overlay:setDimension(w, h) self.w, self.h = w, h end
function Overlay:setColor(r, g, b, a) self.color = {r, g, b, a} end
function Overlay:render() renderCount = (renderCount or 0) + 1 end
function Overlay:delete() end

InfoDialog = {show = function(text) logs[#logs + 1] = "InfoDialog: " .. tostring(text) end}
dialogAnswers = {}
YesNoDialog = {show = function(callback, target, text, title)
    logs[#logs + 1] = "YesNoDialog: " .. tostring(text)
    callback(target, dialogAnswers.yes ~= false)
end}
TextInputDialog = {show = function(callback, target, default, prompt)
    logs[#logs + 1] = "TextInputDialog: " .. tostring(prompt)
    callback(target, dialogAnswers.text or "Test text", true)
end}

consoleCommands = {}
function addConsoleCommand(name, desc, fn, target) consoleCommands[name] = {fn = fn, target = target} end
function removeConsoleCommand(name) consoleCommands[name] = nil end
modListeners = {}
function addModEventListener(l) modListeners[#modListeners + 1] = l end

InputAction = {FARMOPS_MENU = "FARMOPS_MENU", MENU_PAGE_PREV = "MENU_PAGE_PREV", MENU_PAGE_NEXT = "MENU_PAGE_NEXT", MENU_BACK = "MENU_BACK"}
g_inputBinding = {events = {}}
function g_inputBinding:registerActionEvent(action, target, fn, up, down, always, active)
    self.events[#self.events + 1] = {action = action, target = target, fn = fn}
    return true, #self.events
end
function g_inputBinding:setActionEventTextVisibility() end
function g_inputBinding:removeActionEventsByTarget() end
PlayerInputComponent = {registerGlobalPlayerActionEvents = function() end}
Mission00 = {loadMission00Finished = function() end}
FSBaseMission = {INGAME_NOTIFICATION_INFO = 1, INGAME_NOTIFICATION_CRITICAL = 2, INGAME_NOTIFICATION_OK = 3,
                 onConnectionFinishedLoading = function() end}
ItemSystem = {save = function() end}

---------------------------------------------------------------------------------------------------------------------
-- Network (an in-memory stream for round trips)
---------------------------------------------------------------------------------------------------------------------

Event = {}
function Event.new(mt) return setmetatable({}, mt) end
eventClasses = {}
function InitEventClass(class, name) eventClasses[name] = class end

local stream = {}
function streamReset() stream = {pos = 1} end
streamReset()
local function w(_, v) stream[#stream + 1] = v end
local function r(_) local v = stream[stream.pos] stream.pos = stream.pos + 1 return v end
streamWriteUInt8, streamWriteInt32, streamWriteString, streamWriteBool, streamWriteFloat32, streamWriteUInt16 = w, w, w, w, w, w
streamReadUInt8, streamReadInt32, streamReadString, streamReadBool, streamReadFloat32, streamReadUInt16 = r, r, r, r, r, r

sentToServer, broadcasted = {}, {}
g_client = {getServerConnection = function() return {sendEvent = function(_, e) sentToServer[#sentToServer + 1] = e end} end}
g_server = {broadcastEvent = function(_, e) broadcasted[#broadcasted + 1] = e end}

---------------------------------------------------------------------------------------------------------------------
-- GUI (elements from gui/FarmOpsScreen.xml)
---------------------------------------------------------------------------------------------------------------------

GuiOverlay = {STATE_NORMAL = 1, STATE_DISABLED = 2, STATE_FOCUSED = 3, STATE_SELECTED = 4, STATE_HIGHLIGHTED = 5,
              STATE_PRESSED = 6}

local Element = {}
local Element_mt = {__index = Element}

function Element:setVisible(v) self.visible = v end
function Element:getIsVisible() return self.visible ~= false end
function Element:setText(t)
    assert(type(t) == "string", "setText needs a string, got " .. type(t) .. " on " .. tostring(self.id or self.name))
    self.text = t
end
function Element:getText() return self.text or "" end
function Element:setTextColor(r, g, b, a)
    assert(type(r) == "number" and type(a) == "number", "bad text colour on " .. tostring(self.id or self.name))
    self.textColor = {r, g, b, a}
end
function Element:setImageColor(state, r, g, b, a)
    assert(type(r) == "number", "bad image colour on " .. tostring(self.id or self.name))
    self.imageColors = self.imageColors or {}
    self.imageColors[state or 0] = {r, g, b, a}
end
function Element:setImageFilename(f) assert(type(f) == "string") self.imageFilename = f end
function Element:setImageUVs(state, ...) self.uvs = {...} end
function Element:setSize(w, h)
    assert(type(w) == "number" and type(h) == "number" and w == w and h == h, "bad size on " .. tostring(self.id or self.name))
    self.size = {w, h}
    self.absSize = {w, h}
    if self.px ~= nil then self.px[3], self.px[4] = w * 1920, h * 1080 end
end
function Element:setPosition(x, y)
    assert(type(x) == "number" and type(y) == "number" and x == x and y == y, "bad position on " .. tostring(self.id or self.name))
    self.position = {x, y}
    if self.px ~= nil then self.px[1], self.px[2] = x * 1920, -y * 1080 end
end
function Element:getTextWidth() return #(self.text or "") * 0.004 end
function Element:setDisabled(d) self.disabled = d end
function Element:invalidateLayout() end
function Element:getAttribute(name)
    local found
    local function walk(e)
        if found == nil and e.name == name then found = e end
        for _, c in ipairs(e.elements or {}) do walk(c) end
    end
    walk(self)
    return found
end

-- SmoothList
function Element:setDataSource(ds) self.dataSource = ds end
function Element:setDelegate(d) self.delegate = d end
function Element:reloadData()
    local n = self.dataSource:getNumberOfItemsInSection(self, 1)
    self.cells = {}
    for i = 1, math.min(n, 30) do
        local cell = cloneElement(self.template)
        self.dataSource:populateCellForItemInSection(self, 1, i, cell)
        self.cells[i] = cell
    end
    self.count = n
end
function Element:setSelectedItem(section, index)
    self.selected = index
    if self.delegate ~= nil and self.delegate.onListSelectionChanged ~= nil then
        self.delegate:onListSelectionChanged(self, section, index)
    end
end

function cloneElement(e)
    local c = setmetatable({}, Element_mt)
    for k, v in pairs(e) do
        if k ~= "elements" then c[k] = v end
    end
    -- own copies of the boxes (a real clone has its own size and position)
    for _, k in ipairs({"px", "size", "absSize", "position", "absPosition"}) do
        if type(e[k]) == "table" then
            c[k] = {e[k][1], e[k][2], e[k][3], e[k][4]}
        end
    end
    c.elements = {}
    for i, child in ipairs(e.elements or {}) do c.elements[i] = cloneElement(child) end
    return c
end

local function buildElement(node, screen)
    local e = setmetatable({kind = node.kind, id = node.id, name = node.name, profile = node.profile, elements = {},
        visible = true, size = {0.1, 0.05}, absSize = {0.1, 0.05}, position = {0, 0}, absPosition = {0.2, 0.2},
        text = node.text, textAlignment = node.align}, Element_mt)
    -- pixel box from the XML (x, y from the top left, w, h); the preview draws from it
    if node.px ~= nil then
        e.px = {node.px[1], node.px[2], node.px[3], node.px[4]}
        e.size = {e.px[3] / 1920, e.px[4] / 1080}
        e.absSize = {e.px[3] / 1920, e.px[4] / 1080}
        e.absPosition = {e.px[1] / 1920, 1 - (e.px[2] + e.px[4]) / 1080}
    end
    if node.kind == "SmoothList" then
        -- the first child is the ListItem template
        e.template = buildElement(node.children[1], nil)
    else
        for _, child in ipairs(node.children or {}) do
            e.elements[#e.elements + 1] = buildElement(child, screen)
        end
    end
    if screen ~= nil and node.id ~= nil then
        screen[node.id] = e
    end
    if node.id == "ruler" then
        e.size = {1000 / 1920, 1000 / 1080}
    end
    return e
end

MessageDialog = {}
local MessageDialog_mt = Class(MessageDialog)
function MessageDialog.new(target, mt) return setmetatable({}, mt or MessageDialog_mt) end
function MessageDialog:onGuiSetupFinished() end
function MessageDialog:onOpen() end
function MessageDialog:onClose() end
function MessageDialog:update(dt) end
function MessageDialog:draw() end
function MessageDialog:mouseEvent() return false end
function MessageDialog:close() g_gui:closeDialogByName(self.name) end

FocusManager = {RIGHT = "right", LEFT = "left"}
function FocusManager:setFocus(e) self.focused = e end
function FocusManager:getFocusedElement() return self.focused end
function FocusManager:linkElements() end

g_gui = {screens = {}, open = nil}
function g_gui:loadGui(xml, name, screen)
    screen.name = name
    self.screens[name] = screen
    screen.dialogElement = buildElement(FAKE_GUI_TREE, screen)
    screen:onGuiSetupFinished()
    return screen
end
function g_gui:showDialog(name)
    local screen = self.screens[name]
    self.open = screen
    screen:onOpen()
end
function g_gui:closeDialogByName(name)
    local screen = self.screens[name]
    if self.open == screen then self.open = nil end
    screen:onClose()
end
function g_gui:getIsGuiVisible() return self.open ~= nil end

Input = {MOUSE_BUTTON_LEFT = 1, MOUSE_BUTTON_WHEEL_UP = 4, MOUSE_BUTTON_WHEEL_DOWN = 5}
function setOverlayUVs() end

---------------------------------------------------------------------------------------------------------------------
-- Savegame: farms, fields, crops
---------------------------------------------------------------------------------------------------------------------

FieldGroundType = {NONE = 0, STUBBLE_TILLAGE = 1, CULTIVATED = 2, SEEDBED = 3, ROLLED_SEEDBED = 4, PLOWED = 5,
                   SOWN = 6, HARVEST_READY = 7, GRASS = 8}
FruitType = {UNKNOWN = 0}
FieldDensityMap = {SPRAY_LEVEL = 1, LIME_LEVEL = 2, PLOW_LEVEL = 3}

local function node(x, z) return {x = x, z = z} end
function getWorldTranslation(n) return n.x or 0, 0, n.z or 0 end

-- fill types and fruit types
fillTypes = {}
local function addFillType(name, title, price)
    local ft = {index = #fillTypes + 1, name = name, title = title, pricePerLiter = price,
                hudOverlayFilename = "hud/fillTypes/" .. string.lower(name) .. ".dds", massPerLiter = 0.0008}
    fillTypes[#fillTypes + 1] = ft
    return ft
end

fruitTypes = {}
local function addFruit(name, title, price, def)
    local ft = addFillType(name, title, price)
    local fruit = {index = #fruitTypes + 1, name = name, fillType = ft, shownOnMap = true,
        numGrowthStates = def.n, minHarvestingGrowthState = def.minH, maxHarvestingGrowthState = def.maxH,
        minPreparingGrowthState = def.minP or -1, maxPreparingGrowthState = def.maxP or -1,
        cutState = def.cut or 0, witheredState = def.withered, regrows = def.regrows == true,
        literPerSqm = def.lps or 1.0, seedUsagePerSqm = 0.03, isCatchCrop = def.catch == true,
        defaultMapColor = {0.8, 0.6, 0.2}, xmlFilename = "data/foliage/" .. string.lower(name) .. ".xml",
        nameToGrowthState = {INVISIBLE = 1, HARVESTREADY = def.minH}}
    for s = 1, def.n do fruit.nameToGrowthState["STATE" .. s] = s end
    fruit.sow = def.sow
    function fruit:getIsPlantableInPeriod(mode, p) return self.sow[p] == true end
    fruitTypes[#fruitTypes + 1] = fruit
    -- growth table: one stage up at the end of every month of the growing season
    local data = {}
    local i = 0
    for p = 1, 12 do
        data[string.format("foliageType.growth.seasonal.period(%d)#name", p - 1)] =
            ({"EARLY_SPRING", "MID_SPRING", "LATE_SPRING", "EARLY_SUMMER", "MID_SUMMER", "LATE_SUMMER", "EARLY_AUTUMN",
              "MID_AUTUMN", "LATE_AUTUMN", "EARLY_WINTER", "MID_WINTER", "LATE_WINTER"})[p]
        if def.grow[p] then
            for s = 1, def.n - 1 do
                local k = string.format("foliageType.growth.seasonal.period(%d).update(%d)", p - 1, s - 1)
                data[k .. "#startState"] = "STATE" .. s
                data[k .. "#endState"] = "STATE" .. (s + 1)
            end
        end
    end
    FAKE_XML[fruit.xmlFilename] = data
    return fruit
end

local SPRING = {[1] = true, [2] = true, [3] = true}
local AUTUMN = {[7] = true, [8] = true}
local GROW_ALL = {true, true, true, true, true, true, true, true, true, false, false, true}
WHEAT = addFruit("WHEAT", "Wheat", 0.42, {n = 8, minH = 7, maxH = 7, cut = 9, withered = 8, sow = AUTUMN, grow = GROW_ALL})
BARLEY = addFruit("BARLEY", "Barley", 0.38, {n = 8, minH = 7, maxH = 7, cut = 9, withered = 8, sow = AUTUMN, grow = GROW_ALL})
CANOLA = addFruit("CANOLA", "Canola", 0.85, {n = 8, minH = 7, maxH = 7, cut = 9, withered = 8, sow = {[6] = true, [7] = true}, grow = GROW_ALL})
MAIZE = addFruit("MAIZE", "Maize", 0.40, {n = 8, minH = 7, maxH = 7, cut = 9, withered = 8, sow = SPRING, grow = GROW_ALL})
SUGARBEET = addFruit("SUGARBEET", "Sugar Beet", 0.12, {n = 8, minH = 8, maxH = 8, minP = 7, maxP = 7, cut = 9, withered = 10,
    sow = SPRING, grow = GROW_ALL, lps = 5})
GRASS = addFruit("GRASS", "Grass", 0.10, {n = 5, minH = 4, maxH = 5, cut = 1, regrows = true, sow = {[1] = true, [2] = true, [3] = true, [4] = true, [5] = true, [6] = true, [7] = true},
    grow = GROW_ALL, lps = 3})
SOYBEAN = addFruit("SOYBEAN", "Soybeans", 0.80, {n = 8, minH = 7, maxH = 7, cut = 9, withered = 8, sow = SPRING, grow = GROW_ALL})
OILSEEDRADISH = addFruit("OILSEEDRADISH", "Oilseed Radish", 0, {n = 4, minH = 0, maxH = 0, sow = {[5] = true, [6] = true, [7] = true}, grow = GROW_ALL, catch = true})
for _, name in ipairs({"DIESEL", "SEEDS", "FERTILIZER", "LIME", "MILK", "EGG", "WOOL", "STRAW", "HAY", "SILAGE",
                       "FORAGE", "MANURE", "LIQUIDMANURE", "WATER", "FLOUR", "BREAD", "SUGAR", "BOARDS", "WOODCHIPS"}) do
    addFillType(name, string.sub(name, 1, 1) .. string.lower(string.sub(name, 2)), 0.5)
end

g_fillTypeManager = {}
function g_fillTypeManager:getFillTypeByIndex(i) return fillTypes[i] end
function g_fillTypeManager:getFillTypes() return fillTypes end
function g_fillTypeManager:getFillTypeByName(name)
    for _, ft in ipairs(fillTypes) do if ft.name == name then return ft end end
end
function g_fillTypeManager:getFillTypeIndexByName(name)
    local ft = self:getFillTypeByName(name)
    return ft ~= nil and ft.index or nil
end
function g_fillTypeManager:getFillTypeNameByIndex(i) return fillTypes[i] ~= nil and fillTypes[i].name or nil end
function g_fillTypeManager:getIsFillTypeInCategory(i, cat) return false end

g_fruitTypeManager = {}
function g_fruitTypeManager:getFruitTypes() return fruitTypes end
function g_fruitTypeManager:getFruitTypeByIndex(i) return fruitTypes[i] end
function g_fruitTypeManager:getFruitTypeByName(n)
    for _, f in ipairs(fruitTypes) do if f.name == n then return f end end
end
function g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(i) return fruitTypes[i] ~= nil and fruitTypes[i].fillType.index end

-- farms
local function newFarm(id, name, money)
    local farm = {farmId = id, name = name, color = id, money = money, loan = 50000, loanMax = 500000,
        stats = {finances = {harvestIncome = 12000, newVehiclesCost = -5000, fuelCost = -800, wagePayment = -400,
                             soldMilk = 2100, fieldPurchase = 0, other = 50},
                 financesHistory = {}}, players = {}}
    function farm:getBalance() return self.money end
    function farm:getColor() return {0.2, 0.6, 0.2, 1} end
    return farm
end
farms = {[1] = newFarm(1, "Green Acres", 193325), [2] = newFarm(2, "Neighbor Farm", 50000)}
g_farmManager = {}
function g_farmManager:getFarmById(id) return farms[id] end
function g_farmManager:getFarms() return {farms[1], farms[2]} end
function g_farmManager:getFarmByUserId(userId) return farms[userId == 2 and 2 or 1] end
Farm = {COLORS = {{0.2, 0.5, 0.2}, {0.6, 0.3, 0.2}}}

-- farmlands and fields
farmlandOwners = {[1] = 1, [2] = 1, [3] = 1, [4] = 1, [5] = 1, [6] = 1, [7] = 2, [8] = 0}
fieldDefs = {}
fields = {}
local function addField(i, x, z, ha, state)
    local f = {id = i, name = tostring(i), areaHa = ha, posX = x, posZ = z, farmland = {id = i, price = ha * 60000, areaInHa = ha + 0.3}}
    function f:getId() return self.id end
    function f:getName() return self.name end
    function f:getAreaHa() return self.areaHa end
    function f:getCenterOfFieldWorldPosition() return self.posX, self.posZ end
    function f:getPolygonPoints() return {node(x - 50, z - 50), node(x + 50, z - 50), node(x + 50, z + 50)} end
    fields[#fields + 1] = f
    fieldDefs[i] = state
end
addField(1, -450, -300, 4.2, {fruit = WHEAT.index, growth = 7, ground = FieldGroundType.HARVEST_READY, spray = 2, lime = 1, plow = 1})
addField(2, -300, -100, 3.1, {fruit = CANOLA.index, growth = 3, ground = FieldGroundType.SOWN, spray = 1, lime = 0, plow = 1, weed = 2})
addField(3, -150, 100, 5.5, {fruit = 0, growth = 0, ground = FieldGroundType.CULTIVATED, spray = 0, lime = 1, plow = 1, stones = 1})
addField(4, 0, -300, 2.8, {fruit = SUGARBEET.index, growth = 7, ground = FieldGroundType.SOWN, spray = 2, lime = 1, plow = 1})
addField(5, 150, -100, 6.0, {fruit = MAIZE.index, growth = 8, ground = FieldGroundType.SOWN, spray = 0, lime = 1, plow = 0})
addField(6, 300, 100, 1.9, {fruit = GRASS.index, growth = 4, ground = FieldGroundType.GRASS, spray = 1, lime = 1, plow = 1})
addField(7, 450, -300, 8.0, {fruit = WHEAT.index, growth = 4, ground = FieldGroundType.SOWN, spray = 1, lime = 1, plow = 1})
addField(8, 600, -100, 3.3, {fruit = 0, growth = 0, ground = FieldGroundType.STUBBLE_TILLAGE, spray = 0, lime = 1, plow = 1})

local function fieldAt(x, z)
    for _, f in ipairs(fields) do
        if math.abs(f.posX - x) <= 70 and math.abs(f.posZ - z) <= 70 then return f end
    end
end

g_fieldManager = {sprayLevelMaxValue = 2, limeLevelMaxValue = 1, plowLevelMaxValue = 1}
function g_fieldManager:getFields() return fields end

FieldState = {}
local FieldState_mt = {__index = FieldState}
function FieldState.new() return setmetatable({}, FieldState_mt) end
function FieldState:update(x, z)
    local f = fieldAt(x, z)
    local s = f ~= nil and fieldDefs[f.id] or nil
    self.isValid = s ~= nil
    self.fruitTypeIndex = s ~= nil and s.fruit or 0
    self.growthState = s ~= nil and s.growth or 0
    self.groundType = s ~= nil and s.ground or FieldGroundType.NONE
    self.sprayLevel = s ~= nil and s.spray or 0
    self.limeLevel = s ~= nil and s.lime or 0
    self.plowLevel = s ~= nil and s.plow or 0
    self.rollerLevel = s ~= nil and (s.roller or 0) or 0
    self.weedState = s ~= nil and (s.weed or 0) or 0
    self.stoneLevel = s ~= nil and (s.stones or 0) or 0
    self.stubbleShredLevel = 0
    self.farmlandId = f ~= nil and f.id or 0
end
function FieldState:getHarvestScaleMultiplier() return 1.15 end

g_farmlandManager = {}
function g_farmlandManager:getFarmlandOwner(id) return farmlandOwners[id] or 0 end
function g_farmlandManager:getFarmlandIdAtWorldPosition(x, z)
    local f = fieldAt(x, z)
    return f ~= nil and f.id or 0
end
function g_farmlandManager:getFarmlands()
    local list = {}
    for _, f in ipairs(fields) do list[#list + 1] = f.farmland end
    return list
end
function g_farmlandManager:getFarmlandById(id) return fields[id] ~= nil and fields[id].farmland or nil end

-- the mission
g_currentMission = {
    missionInfo = {growthMode = 1, limeRequired = true, plowingRequiredEnabled = true, weedsEnabled = true,
                   stonesEnabled = true, mapId = "FS25_Test.SampleMap", savegameIndex = 1,
                   savegameDirectory = "savegames/savegame1", economicDifficulty = 2},
    missionDynamicInfo = {isMultiplayer = false},
    environment = {currentYear = 2, currentPeriod = 6, currentDayInPeriod = 2, daysPerPeriod = 3, timeAdjustment = 1 / 3,
                   dayTime = (8 * 60 + 25) * 60000, currentMonotonicDay = 52,
                   weather = {getCurrentTemperature = function() return 18.4 end, getIsRaining = function() return false end}},
    fieldGroundSystem = {getMaxValue = function(_, k) return 2 end},
    hud = {getIngameMap = function() return {mapOverlay = {filename = "maps/overview.dds"}, worldSizeX = 2048,
                                               mapExtensionOffsetX = 0.25, mapExtensionScaleFactor = 0.5} end,
           getIsVisible = function() return true end},
    placeableSystem = {placeables = {}},
    vehicleSystem = {vehicles = {}},
    terrainSize = 2048,
    isMasterUser = true,
    playerUserId = 1,
}
function g_currentMission:getFarmId() return 1 end
function g_currentMission:getIsServer() return true end
function g_currentMission:addIngameNotification(kind, text) notifications[#notifications + 1] = text end
g_currentMission.userManager = {users = {{id = 1, nickname = "Player One", master = true}, {id = 2, nickname = "Player Two"}}}
function g_currentMission.userManager:getUsers()
    local list = {}
    for _, u in ipairs(self.users) do
        list[#list + 1] = {getId = function() return u.id end, getNickname = function() return u.nickname end,
                           getIsMasterUser = function() return u.master == true end, id = u.id}
    end
    return list
end
function g_currentMission.userManager:getUserByUserId(id)
    for _, u in ipairs(self:getUsers()) do if u.id == id then return u end end
end
function g_currentMission.userManager:getUserIdByConnection(c) return c.userId end

-- the player stands on field 2
g_localPlayer = {rootNode = node(-300, -100), getCurrentVehicle = function() return nil end,
                 getName = function() return "Player One" end}

-- the game's map overlay generator
MapOverlayGenerator = {}
local MOG_mt = {__index = MapOverlayGenerator}
function MapOverlayGenerator.new() return setmetatable({displayCropTypes = {}, displayGrowthStates = {}, displaySoilStates = {}}, MOG_mt) end
function MapOverlayGenerator:setColorBlindMode() end
function MapOverlayGenerator:setMissionFruitTypes(types)
    self.displayCropTypes = {}
    for _, f in ipairs(types) do
        self.displayCropTypes[#self.displayCropTypes + 1] = {fruitTypeIndex = f.index, description = f.fillType.title,
            colors = {[false] = {0.5, 0.4, 0.1, 1}, [true] = {0.5, 0.4, 0.1, 1}}}
    end
    self.displayGrowthStates = {[1] = {description = "Cultivated", colors = {[false] = {{0.3, 0.2, 0.1, 1}}}},
                                [4] = {description = "Growing", colors = {[false] = {{0.1, 0.5, 0.1, 1}, {0.2, 0.6, 0.1, 1}}}},
                                [5] = {description = "Harvest", colors = {[false] = {{0.8, 0.6, 0.1, 1}}}}}
    self.displaySoilStates = {[1] = {description = "Fertilized", isActive = true, colors = {[false] = {{0.1, 0.2, 0.8, 1}}}},
                              [2] = {description = "Needs lime", isActive = true, colors = {[false] = {{0.8, 0.8, 0.8, 1}}}}}
end
local function gen(self, cb) cb(77) return true end
MapOverlayGenerator.generateFruitTypeOverlay = gen
MapOverlayGenerator.generateGrowthStateOverlay = gen
MapOverlayGenerator.generateSoilStateOverlay = gen
MapOverlayGenerator.generateFarmlandOverlay = gen
function MapOverlayGenerator:checkOverlayFinished() end
function MapOverlayGenerator:delete() end

g_storeManager = {}
function g_storeManager:getItemByXMLFilename(f)
    return {name = "Store item " .. tostring(f), imageFilename = "store/" .. tostring(f) .. ".dds", price = 100000,
            categoryName = "TRACTORSM", xmlFilename = f}
end
function g_storeManager:getCategoryByName(n) return {title = "Category " .. tostring(n)} end
