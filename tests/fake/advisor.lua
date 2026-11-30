-- Fakes for the Advisor module (scripts/data/FOAdvisor.lua, scripts/views/FOViewAdvisor.lua). Loaded after
-- tests/fakegame.lua (and before the other fakes: the file names are sorted).
--   - a herbicide fill type (the crop costs count one herbicide pass)
--   - more farmland for sale: farmland 9 with a field of 7.4 ha (cheaper per ha than farmland 8) and farmland 10 without
--     a field (a meadow: no margin, no payback); fakegame.lua already has farmland 8 (field 8, 3.3 ha) for sale
--   - Precision Farming's yield potential of the new farmlands (map.lua sets farmlands 1-8)
--   - price alerts of farm 1 (FOShared kind "priceAlert"), added after the mission has loaded (the listeners' loadMap
--     resets the shared data): wheat above 500 (reached: the grain elevator pays 542 with its special demand), canola
--     above 950 (not reached), milk below 720 (reached, fired two days ago), barley below 350 (not reached); and one of
--     farm 2 (wheat above 400: reached, the server's check writes its day too)

fakeAdvisor = {}

local herbicide = {index = #fillTypes + 1, name = "HERBICIDE", title = "Herbicide", pricePerLiter = 1.2,
                   hudOverlayFilename = "hud/fillTypes/herbicide.dds", massPerLiter = 0.001}
fillTypes[#fillTypes + 1] = herbicide

-- farmland 9: a field for sale (barley of the former owner grows on it)
local field9 = {id = 9, name = "9", areaHa = 7.4, posX = 800, posZ = 300,
                farmland = {id = 9, name = "9", price = 7.4 * 48000, areaInHa = 8.1, showOnFarmlandsScreen = true}}
function field9:getId() return self.id end
function field9:getName() return self.name end
function field9:getAreaHa() return self.areaHa end
function field9:getCenterOfFieldWorldPosition() return self.posX, self.posZ end
function field9:getPolygonPoints()
    return {{x = 750, z = 250}, {x = 850, z = 250}, {x = 850, z = 350}}
end
fields[#fields + 1] = field9
fieldDefs[9] = {fruit = BARLEY.index, growth = 5, ground = FieldGroundType.SOWN, spray = 1, lime = 1, plow = 1}
farmlandOwners[9] = 0

-- farmland 10: a meadow without a field
local extraFarmlands = {[10] = {id = 10, name = "10", price = 96000, areaInHa = 3.2, xWorldPos = -700, zWorldPos = 600,
                                showOnFarmlandsScreen = true}}
farmlandOwners[10] = 0
fakeAdvisor.extraFarmlands = extraFarmlands

local baseFarmlands = g_farmlandManager.getFarmlands
function g_farmlandManager:getFarmlands()
    local list = baseFarmlands(self)
    for _, farmland in pairs(extraFarmlands) do
        list[#list + 1] = farmland
    end
    return list
end
local baseById = g_farmlandManager.getFarmlandById
function g_farmlandManager:getFarmlandById(id)
    return extraFarmlands[id] or baseById(self, id)
end
field9.farmland.yieldPotential = 0.94
extraFarmlands[10].yieldPotential = 1.02

local function addAlerts()
    if FOShared == nil or FOAdvisor == nil then
        return
    end
    local function alert(farmId, data)
        FOShared.put(FOAdvisor.KIND, nil, data, farmId)
    end
    alert(1, {good = "WHEAT", target = 500, above = true, by = "Player One"})
    alert(1, {good = "CANOLA", target = 950, above = true, by = "Player Two"})
    alert(1, {good = "MILK", target = 720, above = false, by = "Player One", lastDay = 50, lastPrice = 712})
    alert(1, {good = "BARLEY", target = 350, above = false, by = "Player Two"})
    -- farm 2's own alert (the server's check covers every farm); put as farm 2's player would
    FOShared.apply({kind = FOAdvisor.KIND, op = "put", farmId = 2, gid = "950", d_good = "s:WHEAT", d_target = "n:400",
                    d_above = "b:true", d_by = "s:Player Two"})
    FOData.invalidate()
end

local baseFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if baseFinished ~= nil then
        baseFinished(...)
    end
    addAlerts()
end
