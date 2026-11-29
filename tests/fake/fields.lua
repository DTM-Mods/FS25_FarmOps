-- Fakes for Fields + Field work + Crop plan (scripts/data/FOHarvestLog.lua, FOTreatments.lua, the views).
--   - the game's harvest classes (Combine, ForageWagon, Baler) as stubs, so FOHarvestLog's hooks install when the
--     scripts load; MathUtil.areaToHa, the fruit pixel size, the spray type manager (fertilizer and lime rates)
--   - after the mission has loaded (the listeners' loadMap resets the shared data and the server logs):
--       harvest records of two seasons (a weak canola year on field 5, sugar beet, grass by forage wagon, straw bales)
--       real harvest passes through the hooks: a combine on field 1, a forage wagon on field 6, a baler on the own drawn
--       meadow (string field id), a straw baler, and a combine on farm 2's field (must NOT be recorded)
--       the treatment plan: planned (one overdue), skipped, done (recent and old), one the field no longer needs
--       the crop plan for a few fields and a crop the farm leaves out of suggestions (sugar beet)
-- fakegame.lua: farm 1 owns fields 1-6 (field 7 is farm 2's); now = year 2, June (period 6), day 52; areas.lua merges
-- fields 4 + 5 (lead 4) and draws a meadow beside field 6.

Combine = Combine or {}
Combine.addCutterArea = Combine.addCutterArea or function(self, area, liters, inputFruitType, outputFillType, strawRatio, farmId, load)
    return liters
end
ForageWagon = ForageWagon or {}
ForageWagon.processForageWagonArea = ForageWagon.processForageWagonArea or function(self, workArea)
    workArea.lastPickUpLiters = self.fakeLiters or 0
    return 12, 12
end
Baler = Baler or {}
Baler.processBalerArea = Baler.processBalerArea or function(self, workArea, dt)
    return self.fakeLiters or 0, self.fakeLiters or 0
end
MathUtil = MathUtil or {}
MathUtil.areaToHa = MathUtil.areaToHa or function(area, pixelToSqm) return area * pixelToSqm / 10000 end
if g_currentMission.getFruitPixelsToSqm == nil then
    function g_currentMission:getFruitPixelsToSqm() return 0.25 end
end
if g_sprayTypeManager == nil then
    local RATES = {FERTILIZER = 0.006, LIME = 0.09}
    g_sprayTypeManager = {}
    function g_sprayTypeManager:getSprayTypeByFillTypeIndex(index)
        local fillType = fillTypes[index]
        if fillType ~= nil and RATES[fillType.name] ~= nil then
            return {name = fillType.name, litersPerSecond = RATES[fillType.name]}
        end
        return nil
    end
end

fakeFields = {}

local function fillIndex(name)
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

-- harvest records the server kept in earlier seasons
local function addHarvestRecords()
    local log = function(entry) FOServerLog.append("harvest", 1, entry) end
    -- field 1 (4.2 ha): wheat in year 1 at 95 % of the base yield, straw baled afterwards
    log({fieldId = 1, farmlandId = 1, crop = "WHEAT", fill = "WHEAT", liters = 39900, ha = 4.2, fieldHa = 4.2, year = 1, period = 5,
         hour = 14, src = "combine", byproduct = false, day = 14})
    log({fieldId = 1, farmlandId = 1, crop = "", fill = "STRAW", liters = 21000, ha = 0, fieldHa = 4.2, year = 1, period = 6,
         hour = 10, src = "baler", byproduct = true, day = 16})
    -- field 4 (2.8 ha): sugar beet in year 1, written in two hours of one pass
    log({fieldId = 4, farmlandId = 4, crop = "SUGARBEET", fill = "SUGARBEET", liters = 60000, ha = 1.2, fieldHa = 2.8, year = 1,
         period = 8, hour = 9, src = "combine", byproduct = false, day = 22})
    log({fieldId = 4, farmlandId = 4, crop = "SUGARBEET", fill = "SUGARBEET", liters = 78000, ha = 1.6, fieldHa = 2.8, year = 1,
         period = 8, hour = 10, src = "combine", byproduct = false, day = 22})
    -- field 5 (6 ha, now merged into 4): maize in year 1 (good), canola this year (weak: 50 %)
    log({fieldId = 5, farmlandId = 5, crop = "MAIZE", fill = "MAIZE", liters = 70000, ha = 6.0, fieldHa = 6.0, year = 1, period = 7,
         hour = 16, src = "combine", byproduct = false, day = 20})
    log({fieldId = 5, farmlandId = 5, crop = "CANOLA", fill = "CANOLA", liters = 30000, ha = 6.0, fieldHa = 6.0, year = 2, period = 5,
         hour = 11, src = "combine", byproduct = false, day = 47})
    -- field 6 (1.9 ha): grass by forage wagon in year 1 (no area: yield per ha from the field's area)
    log({fieldId = 6, farmlandId = 6, crop = "GRASS", fill = "GRASS", liters = 52000, ha = 0, fieldHa = 1.9, year = 1, period = 3,
         hour = 8, src = "wagon", byproduct = false, day = 8})
end

-- harvest passes through the game's (stub) functions and FOHarvestLog's hooks
local function harvestPasses()
    local combine = {isServer = true, rootNode = {x = -450, z = -300}}
    for _ = 1, 10 do
        -- 4000 px x 0.25 m2 = 0.1 ha per call, 950 l: 9 500 l/ha = 95 % of wheat's base
        Combine.addCutterArea(combine, 4000, 950, WHEAT.index, WHEAT.fillType.index, 1, 1, 1)
    end
    local wagon = {isServer = true, fakeLiters = 12000, spec_forageWagon = {lastFillType = GRASS.fillType.index}}
    function wagon:getLastTouchedFarmlandFarmId() return 1 end
    for _ = 1, 4 do
        ForageWagon.processForageWagonArea(wagon, {start = {x = 300, z = 100}})
    end
    -- the meadow areas.lua draws beside field 6 (an own field with a string id)
    local baler = {isServer = true, fakeLiters = 4000, spec_baler = {fillEffectType = GRASS.fillType.index}}
    Baler.processBalerArea(baler, {start = {x = 250, z = 150}}, 16)
    local strawBaler = {isServer = true, fakeLiters = 6000, spec_baler = {fillEffectType = fillIndex("STRAW")}}
    Baler.processBalerArea(strawBaler, {start = {x = -440, z = -290}}, 16)
    -- farm 1's combine on farm 2's field 7 (help for the neighbour, a contract): not farm 1's harvest
    local helper = {isServer = true, rootNode = {x = 450, z = -300}}
    Combine.addCutterArea(helper, 4000, 900, WHEAT.index, WHEAT.fillType.index, 1, 1, 1)
    fakeFields.openBeforeFlush = FarmOps.count(FOHarvestLog.open)
    FOHarvestLog.flushAll()
end

local function treatment(data)
    data.by = data.by or "Player One"
    data.crop = data.crop or ""
    data.ha = data.ha or 1
    data.changedYear = data.changedYear or 2
    data.changedPeriod = data.changedPeriod or 6
    data.changedDayInPeriod = data.changedDayInPeriod or 1
    data.changedHour = data.changedHour or 9
    data.assignee = data.assignee or ""
    data.month = data.month or 0
    data.targetYear = data.targetYear or 0
    return FOShared.put(FOTreatments.KIND, nil, data)
end

local function addTreatments()
    treatment({fieldId = 2, work = "fertilize", status = "planned", assignee = "Player One", month = 7, targetYear = 2,
               changedDay = 50, crop = "CANOLA", ha = 3.1})
    -- planned for May, it is June now: overdue
    treatment({fieldId = 2, work = "weed", status = "planned", assignee = "Player Two", month = 5, targetYear = 2,
               changedDay = 45, changedPeriod = 5, crop = "CANOLA", ha = 3.1})
    treatment({fieldId = 3, work = "stones", status = "skipped", changedDay = 51, ha = 5.5})
    treatment({fieldId = 1, work = "harvest", status = "done", changedDay = 52, crop = "WHEAT", ha = 4.2, by = "Player Two"})
    treatment({fieldId = 4, work = "fertilize", status = "done", changedDay = 40, changedPeriod = 2, crop = "SUGARBEET", ha = 2.8})
    treatment({fieldId = 1, work = "lime", status = "done", changedDay = 20, changedYear = 1, changedPeriod = 7, ha = 4.2})
    -- field 6 has its lime: the plan's entry is no longer needed
    treatment({fieldId = 6, work = "lime", status = "planned", month = 6, targetYear = 2, changedDay = 49, ha = 1.9})
    -- the own drawn meadow (string id)
    for _, info in ipairs(FOFields.getOwn()) do
        if info.isCustom then
            fakeFields.meadowId = info.id
            treatment({fieldId = info.id, work = "mow", status = "planned", month = 7, targetYear = 2, changedDay = 51,
                       ha = info.areaHa, assignee = "Player Two"})
        end
    end
end

local function addPlans()
    local function plan(fieldId, year, crop)
        FOShared.request({kind = "plan", fieldId = fieldId, year = year, crop = crop})
    end
    plan(3, 2, "CANOLA")
    plan(1, 3, "BARLEY")
    plan(2, 3, "WHEAT")
    plan(4, 3, "SUGARBEET")
    plan(4, 4, "SUGARBEET")
    FOCrops.setSkipped(FOCrops.byName("SUGARBEET"), true)
end

local baseFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if baseFinished ~= nil then
        baseFinished(...)
    end
    if FOServerLog == nil or FOHarvestLog == nil or FOTreatments == nil or FOShared == nil then
        return
    end
    addHarvestRecords()
    harvestPasses()
    addTreatments()
    addPlans()
    FOData.invalidate()
end
