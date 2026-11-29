-- FOTreatments: the farm's treatment plan, the inputs the planned work needs, and how long each job takes.
--
-- 1. Treatment plan (FOShared kind "treatment": saved by the server, every player of the farm sees the same).
--    One entry per decision about a job (field + kind of work, the jobs of FOFields.computeNeeds):
--      {fieldId, work, status ("planned" | "done" | "skipped"), assignee, month (target period 1..12, 0 = none),
--       targetYear, crop (crop name then), ha, by (who changed it), changedDay (monotonic day), changedYear, changedPeriod}
--    A job's status = its newest entry that still counts: planned (until changed), skipped (for the rest of the in-game
--    year), done (for one in-game month; after that a new need on that field is a new job). Done entries stay as the
--    history of treatments; the oldest ones go when the farm reaches MAX entries.
--      FOTreatments.forJob(fieldId, work)        the entry that decides the status, or nil (open)
--      FOTreatments.change(fieldId, work, {status = "open"|"planned"|"done"|"skipped", assignee, month, targetYear})
--      FOTreatments.getDone() / getOverdue() / list()
-- 2. Inputs planner: seed, fertilizer, lime and herbicide the next sowing of every field (crop plan) and its current
--    needs take, against the farm's stock (FOStorage.getTotals) and what buying the rest costs.
--      FOTreatments.getInputs() -> {fields = {...}, totals = {...}}
-- 3. Work time: the hours a job takes with the farm's best fitting machine set. FOFleet.matchJob (Machines module:
--    implement + tractor or combine, working width and speed from the machines) picks the set; FarmOps first leaves
--    out seeders without the job's seed and headers for other crops. Without the matcher: the widest own implement
--    (by its specializations, FOTreatments.getImplements).
--      FOTreatments.estimate(job) -> {hours, haPerHour, name, width, speed, free, set} or nil, reason text
--
-- Game functions and fields used (stripped game source gs/dataS/scripts/...; how sure):
--   g_sprayTypeManager:getSprayTypeByFillTypeIndex(i).litersPerSecond  misc/SprayTypeManager.lua:228, 144     verified
--   Sprayer usage = scale x litersPerSecond x speedLimit x width x seconds (Sprayer.lua:648-677), so liters per ha at
--     any speed = litersPerSecond x 36 000                                                         worked out from it
--   spray rates when the manager is missing (FERTILIZER 0.006, LIQUIDFERTILIZER 0.0081, HERBICIDE 0.0081, LIME 0.09,
--     LIQUIDMANURE 0.12 l/s)                                                                         estimates
--   g_currentMission.economyManager:getCostPerLiter(fillTypeIndex)    SowingMachine.lua:1089, Motorized.lua:583   verified
--   fillType.pricePerLiter (fallback)                                                                 verified
--   spec_sowingMachine.seeds (fruit type indices), .seedFillType      SowingMachine.lua:176-195              verified
--   spec_cutter.fruitTypeIndices                                       Cutter.lua:180-182                     verified
--   vehicle.spec_cultivator / spec_plow / spec_sowingMachine / spec_sprayer / spec_weeder / spec_roller / spec_mower /
--     spec_mulcher / spec_stonePicker / spec_fruitPreparer / spec_cutter (the specialization tables)  vehicles/specializations
--                                                                                                    names inferred
--   vehicle:getFillUnitSupportedFillTypes(spec_sprayer.fillUnitIndex)  FillUnit.lua:997, Sprayer.lua:257      verified
--   storeItem.specs.workingWidth = {width, minWidth}                   Vehicle.lua:4571-4579 (specs may load late)  verified
--   spec_workArea.workAreas[i].workWidth                               WorkArea.lua:123-133, 488-501          verified
--   vehicle.speedLimit (raw limit, math.huge when none)                Vehicle.lua:1040-1049, 4053            verified
--   default work speeds when a machine has none: cutter 10, mower 20, stone picker 10, others 15 km/h
--                                                                      the specializations' getDefaultSpeedLimit verified
--   FOFleet.matchJob(kind, areaHa, list), FOFleet.setProblem(set), FOFleet.efficiency()   Machines module (shared)

FOTreatments = FOTreatments or {}
FOTreatments.KIND = "treatment"
FOTreatments.MAX = 300
FOTreatments.STATUS_ORDER = {"open", "planned", "done", "skipped"}
FOTreatments.STATUS_COLOR = {open = "faint", planned = "info", done = "good", skipped = "dim"}
local STATUS_SET = {planned = true, done = true, skipped = true}

local T = function(key, ...) return FarmOps.text(key, ...) end

if FOShared ~= nil and FOShared.registerKind ~= nil then
    FOShared.registerKind(FOTreatments.KIND, {max = FOTreatments.MAX, validate = function(record, data)
        local idType = type(data.fieldId)
        if (idType ~= "number" and idType ~= "string") or not STATUS_SET[data.status] or type(data.work) ~= "string" then
            return false
        end
        if FOFields ~= nil and FOFields.WORK_SET ~= nil and not FOFields.WORK_SET[data.work] then
            return false
        end
        if data.assignee ~= nil and (type(data.assignee) ~= "string" or string.len(data.assignee) > 60) then
            return false
        end
        if data.month ~= nil and (type(data.month) ~= "number" or data.month < 0 or data.month > 12) then
            return false
        end
        -- only the farm's own fields (the server reads the field's owner)
        local info = FOFields ~= nil and FOFields.byId(data.fieldId) or nil
        if info ~= nil and info.ownerFarmId ~= record.farmId then
            return false
        end
        return true
    end})
end

-- the row key of a job (Field work uses the same)
function FOTreatments.jobKey(fieldId, work)
    return "f" .. tostring(fieldId) .. "_" .. tostring(work)
end

---------------------------------------------------------------------------------------------------------------------
-- 1. Treatment plan
---------------------------------------------------------------------------------------------------------------------

function FOTreatments.list(farmId)
    farmId = farmId or FarmOps.getFarmId()
    if FOShared == nil or FOShared.list == nil then
        return {}
    end
    return FOData.cached("treatments." .. tostring(farmId), 3000, function()
        return FOShared.list(FOTreatments.KIND, farmId)
    end)
end

-- does an entry still decide its job's status?
function FOTreatments.isActive(entry, now)
    now = now or FarmOps.now()
    if entry.status == "planned" then
        return true
    elseif entry.status == "skipped" then
        return (entry.changedYear or now.year) == now.year
    elseif entry.status == "done" then
        local days = math.max(now.daysPerPeriod or 1, 1)
        return now.monotonicDay - (entry.changedDay or 0) < days
    end
    return false
end

-- {[jobKey] = the newest entry that still counts} (entries are listed oldest gid first)
function FOTreatments.activeByJob(farmId)
    farmId = farmId or FarmOps.getFarmId()
    return FOData.cached("treatments.active." .. tostring(farmId), 3000, function()
        local now = FarmOps.now()
        local index = {}
        for _, entry in ipairs(FOTreatments.list(farmId)) do
            if FOTreatments.isActive(entry, now) then
                index[FOTreatments.jobKey(entry.fieldId, entry.work)] = entry
            end
        end
        return index
    end)
end

-- the entry that decides a job's status (the newest one that still counts), or nil = open
function FOTreatments.forJob(fieldId, work, farmId)
    return FOTreatments.activeByJob(farmId)[FOTreatments.jobKey(fieldId, work)]
end

function FOTreatments.statusOf(fieldId, work, farmId)
    local entry = FOTreatments.forJob(fieldId, work, farmId)
    return entry ~= nil and entry.status or "open", entry
end

-- the next status in the plan's cycle (open -> planned -> done -> skipped -> open)
function FOTreatments.nextStatus(status)
    for i, s in ipairs(FOTreatments.STATUS_ORDER) do
        if s == status then
            return FOTreatments.STATUS_ORDER[i % #FOTreatments.STATUS_ORDER + 1]
        end
    end
    return "planned"
end

-- planned entries whose target month is over
function FOTreatments.getOverdue(farmId)
    local now = FarmOps.now()
    local list = {}
    for _, entry in ipairs(FOTreatments.list(farmId)) do
        if entry.status == "planned" and (entry.month or 0) > 0 then
            local target = (entry.targetYear or now.year) * 12 + entry.month
            if target < now.year * 12 + now.period then
                table.insert(list, entry)
            end
        end
    end
    return list
end

-- done entries, newest first
function FOTreatments.getDone(farmId)
    local list = {}
    for _, entry in ipairs(FOTreatments.list(farmId)) do
        if entry.status == "done" then
            table.insert(list, entry)
        end
    end
    FarmOps.sortBy(list, function(e) return -(e.changedDay or 0) end)
    return list
end

-- the oldest done (and old skipped) entries go when the farm comes close to the limit
local function prune(farmId)
    local list = FOTreatments.list(farmId)
    if #list < FOTreatments.MAX - 10 then
        return
    end
    local now = FarmOps.now()
    local old = {}
    for _, entry in ipairs(list) do
        if entry.status == "done" or (entry.status == "skipped" and not FOTreatments.isActive(entry, now)) then
            table.insert(old, entry)
        end
    end
    FarmOps.sortBy(old, function(e) return e.changedDay or 0 end)
    for i = 1, math.min(10, #old) do
        FOShared.remove(FOTreatments.KIND, old[i].gid)
    end
end

-- changes a job's plan; changes = {status, assignee, month, targetYear}. Returns false when refused.
function FOTreatments.change(fieldId, work, changes)
    if FOShared == nil or FOShared.put == nil or fieldId == nil or work == nil then
        return false
    end
    local entry = FOTreatments.forJob(fieldId, work)
    if changes.status == "open" then
        if entry ~= nil then
            return FOShared.remove(FOTreatments.KIND, entry.gid)
        end
        return true
    end
    local now = FarmOps.now()
    local data = {fieldId = fieldId, work = work, status = "planned", assignee = "", month = 0, targetYear = 0}
    if entry ~= nil then
        for key, value in pairs(entry) do
            if key ~= "gid" then
                data[key] = value
            end
        end
    end
    for key, value in pairs(changes) do
        data[key] = value
    end
    if data.assignee ~= nil then
        data.assignee = string.sub(tostring(data.assignee), 1, 40)
    end
    local info = FOFields.byId(fieldId)
    data.crop = info ~= nil and info.crop ~= nil and info.crop.name or (data.crop or "")
    data.ha = info ~= nil and FarmOps.round(info.areaHa or 0, 2) or (data.ha or 0)
    data.by = FOShared.getOwnName()
    data.changedDay, data.changedYear, data.changedPeriod = now.monotonicDay, now.year, now.period
    data.changedDayInPeriod, data.changedHour = now.day, now.hour
    if entry == nil then
        prune()
    end
    return FOShared.put(FOTreatments.KIND, entry ~= nil and entry.gid or nil, data)
end

-- when an entry was last changed, as a history stamp {day, year, period, dayInPeriod, hour} (FOHistory.formatStamp)
function FOTreatments.stamp(entry)
    return {day = entry.changedDay or 0, year = entry.changedYear, period = entry.changedPeriod or 1,
            dayInPeriod = entry.changedDayInPeriod or 1, hour = entry.changedHour, minute = 0}
end

-- "March" / "March (Y3)" / "-" for a target month
function FOTreatments.monthText(entry)
    if entry == nil or (entry.month or 0) == 0 then
        return "-"
    end
    local now = FarmOps.now()
    local text = FarmOps.periodName(entry.month)
    if (entry.targetYear or now.year) ~= now.year and (entry.targetYear or 0) > 0 then
        text = text .. " (" .. T("ui_yearShort", entry.targetYear) .. ")"
    end
    return text
end

-- the next target month: none -> this month -> ... -> 5 months ahead -> none. Returns month, targetYear.
function FOTreatments.nextMonth(entry)
    local now = FarmOps.now()
    local month = entry ~= nil and entry.month or 0
    local year = entry ~= nil and entry.targetYear or 0
    if month == nil or month == 0 then
        return now.period, now.year
    end
    local index = ((year or now.year) - now.year) * 12 + (month - now.period)
    if index >= 5 or index < 0 then
        return 0, 0
    end
    local p = now.period + index + 1
    return (p - 1) % 12 + 1, now.year + math.floor((p - 1) / 12)
end

---------------------------------------------------------------------------------------------------------------------
-- 2. Inputs planner
---------------------------------------------------------------------------------------------------------------------

-- liters per second when the game's spray type manager is not there (estimates)
FOTreatments.RATE_ESTIMATE = {FERTILIZER = 0.006, LIQUIDFERTILIZER = 0.0081, HERBICIDE = 0.0081, LIME = 0.09,
                              LIQUIDMANURE = 0.12, MANURE = 0.12, DIGESTATE = 0.12}
FOTreatments.FERT_FILL = {solid = "FERTILIZER", liquid = "LIQUIDFERTILIZER", slurry = "LIQUIDMANURE"}

local function fillIndex(name)
    if g_fillTypeManager == nil or g_fillTypeManager.getFillTypeIndexByName == nil then
        return nil
    end
    return g_fillTypeManager:getFillTypeIndexByName(name)
end

-- liters of a spray fill type per hectare and whether the rate came from the game
function FOTreatments.litersPerHa(fillName)
    local index = fillIndex(fillName)
    local manager = g_sprayTypeManager
    if index ~= nil and manager ~= nil and manager.getSprayTypeByFillTypeIndex ~= nil then
        local sprayType = manager:getSprayTypeByFillTypeIndex(index)
        if sprayType ~= nil and tonumber(sprayType.litersPerSecond) ~= nil and sprayType.litersPerSecond > 0 then
            return sprayType.litersPerSecond * 36000, true
        end
    end
    return (FOTreatments.RATE_ESTIMATE[fillName] or 0.006) * 36000, false
end

-- the price to buy one liter (the game's cost per liter, else the fill type's base price)
function FOTreatments.buyPrice(fillTypeIndex)
    if fillTypeIndex == nil then
        return 0
    end
    local economy = g_currentMission ~= nil and g_currentMission.economyManager or nil
    if economy ~= nil and economy.getCostPerLiter ~= nil then
        local price = economy:getCostPerLiter(fillTypeIndex)
        if tonumber(price) ~= nil and price > 0 then
            return price
        end
    end
    local fillType = g_fillTypeManager ~= nil and g_fillTypeManager:getFillTypeByIndex(fillTypeIndex) or nil
    return fillType ~= nil and (fillType.pricePerLiter or 0) or 0
end

-- the next crop each field gets sown with (crop plan): this year's when nothing grows, else next year's
function FOTreatments.nextSowing(info)
    local now = FarmOps.now()
    local free = info.crop == nil or info.growthKind == "harvested" or info.growthKind == "withered"
    local years = free and {now.year, now.year + 1} or {now.year + 1}
    for _, year in ipairs(years) do
        local name = FOShared ~= nil and FOShared.getPlannedCrop(info.id, year) or nil
        local crop = name ~= nil and FOCrops.byName(name) or nil
        if crop ~= nil and not (not free and info.crop ~= nil and crop.index == info.crop.index and info.crop.regrows) then
            return crop, year
        end
    end
    return nil
end

-- the seed fill type for a crop: what an own sowing machine for it uses, else SEEDS
local function seedFillFor(crop)
    for _, tool in ipairs(FOTreatments.getImplements()) do
        if tool.seedFill ~= nil and tool.seeds ~= nil and tool.seeds[crop.index] then
            return tool.seedFill
        end
    end
    return fillIndex("SEEDS")
end

function FOTreatments.getInputs()
    return FOData.cached("treatments.inputs", 4000, function()
        local fertName = FOTreatments.FERT_FILL[FOFields.rule("workFertKind") or "solid"] or "FERTILIZER"
        local fertIndex = fillIndex(fertName)
        local fertPerHa, fertFromGame = FOTreatments.litersPerHa(fertName)
        local limeIndex, herbIndex = fillIndex("LIME"), fillIndex("HERBICIDE")
        local limePerHa, limeFromGame = FOTreatments.litersPerHa("LIME")
        local herbPerHa, herbFromGame = FOTreatments.litersPerHa("HERBICIDE")
        local below = tonumber(FOFields.rule("workFertBelow")) or 99
        local fields, totals, order = {}, {}, {}
        local function add(index, liters, kind)
            if index == nil or liters <= 0 then
                return
            end
            local t = totals[index]
            if t == nil then
                t = {key = "i" .. tostring(index), fillTypeIndex = index, title = FarmOps.getFillTypeTitle(index), need = 0, kind = kind}
                totals[index] = t
                table.insert(order, t)
            end
            t.need = t.need + liters
        end
        for _, info in ipairs(FOFields.getOwn()) do
            local row = {info = info, seed = 0, fert = 0, lime = 0, herbicide = 0, fertPasses = 0}
            local crop, year = FOTreatments.nextSowing(info)
            if crop ~= nil then
                row.crop, row.year = crop, year
                row.seedFill = seedFillFor(crop)
                row.seed = FOCrops.seedLiters(crop, info.areaHa)
                row.fertPasses = math.min(info.sprayMax or 0, below)
            end
            for _, need in ipairs(info.needs) do
                if need.key == "fertilize" then
                    row.fertPasses = row.fertPasses + math.max(0, math.min(info.sprayMax or 0, below) - (info.spray or 0))
                elseif need.key == "lime" then
                    row.lime = limePerHa * info.areaHa
                elseif need.key == "weed" then
                    row.herbicide = herbPerHa * info.areaHa
                end
            end
            row.fert = row.fertPasses * fertPerHa * info.areaHa
            add(row.seedFill, row.seed, "seed")
            add(fertIndex, row.fert, "fert")
            add(limeIndex, row.lime, "lime")
            add(herbIndex, row.herbicide, "herbicide")
            row.cost = row.seed * FOTreatments.buyPrice(row.seedFill) + row.fert * FOTreatments.buyPrice(fertIndex)
                + row.lime * FOTreatments.buyPrice(limeIndex) + row.herbicide * FOTreatments.buyPrice(herbIndex)
            if row.seed + row.fert + row.lime + row.herbicide > 0 then
                table.insert(fields, row)
            end
        end
        local stock = FOStorage ~= nil and FOStorage.getTotals ~= nil and FOStorage.getTotals() or {}
        for _, t in ipairs(order) do
            t.stock = stock[t.fillTypeIndex] or 0
            t.missing = math.max(0, t.need - t.stock)
            t.price = FOTreatments.buyPrice(t.fillTypeIndex)
            t.cost = t.missing * t.price
        end
        return {fields = fields, totals = order, fertName = fertName, fertIndex = fertIndex, fertPerHa = fertPerHa, limePerHa = limePerHa,
                herbPerHa = herbPerHa, ratesFromGame = fertFromGame and limeFromGame and herbFromGame}
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- 3. Work time
---------------------------------------------------------------------------------------------------------------------

-- the kinds of tool a job takes (in order of preference)
FOTreatments.JOB_TOOLS = {
    harvest = {"cutter"}, mow = {"mower", "cutter"}, topping = {"fruitPreparer"}, clear = {"mulcher", "cultivator", "plow"},
    sow = {"sowingMachine"}, weed = {"weeder", "sprayerHerbicide"}, fertilize = {"sprayerFertilizer"},
    lime = {"sprayerLime"}, cultivate = {"cultivator"}, roll = {"roller"}, plow = {"plow"}, stones = {"stonePicker"},
}
FOTreatments.DEFAULT_SPEED = {cutter = 10, mower = 20, stonePicker = 10}
local SPEC_TOOLS = {spec_cutter = "cutter", spec_mower = "mower", spec_fruitPreparer = "fruitPreparer",
                    spec_mulcher = "mulcher", spec_cultivator = "cultivator", spec_plow = "plow",
                    spec_sowingMachine = "sowingMachine", spec_weeder = "weeder", spec_roller = "roller",
                    spec_stonePicker = "stonePicker"}
local FERT_FILLS = {"FERTILIZER", "LIQUIDFERTILIZER", "MANURE", "LIQUIDMANURE", "DIGESTATE"}

local function listToSet(list)
    local set = {}
    for k, v in pairs(list or {}) do
        if type(v) == "number" then
            set[v] = true
        elseif v == true and type(k) == "number" then
            set[k] = true
        end
    end
    return set
end

local function workingWidth(vehicle, storeItem)
    local specs = storeItem ~= nil and storeItem.specs or nil
    local ww = specs ~= nil and specs.workingWidth or nil
    if type(ww) == "table" and tonumber(ww.width) ~= nil and ww.width > 0 then
        return ww.width
    elseif tonumber(ww) ~= nil and ww > 0 then
        return ww
    end
    local width = 0
    local spec = vehicle.spec_workArea
    for _, area in pairs(spec ~= nil and spec.workAreas or {}) do
        if type(area) == "table" and tonumber(area.workWidth) ~= nil then
            width = math.max(width, area.workWidth)
        end
    end
    return width > 0 and width or nil
end

local function sprayerTools(vehicle, tools)
    local spec = vehicle.spec_sprayer
    local supported = nil
    if spec ~= nil and vehicle.getFillUnitSupportedFillTypes ~= nil then
        supported = vehicle:getFillUnitSupportedFillTypes(spec.fillUnitIndex or 1)
    end
    if type(supported) ~= "table" then
        -- what it can spread is unknown: it may do all three
        tools.sprayerFertilizer, tools.sprayerLime, tools.sprayerHerbicide = true, true, true
        return
    end
    local function has(name)
        local index = fillIndex(name)
        return index ~= nil and supported[index] == true
    end
    for _, name in ipairs(FERT_FILLS) do
        if has(name) then
            tools.sprayerFertilizer = true
        end
    end
    tools.sprayerLime = has("LIME") or nil
    tools.sprayerHerbicide = has("HERBICIDE") or nil
end

-- the farm's own implements with what they can do: {vehicle, name, tools = {[tool] = true}, width, speed, seeds,
-- seedFill, fruits}
function FOTreatments.getImplements()
    return FOData.cached("treatments.implements", 5000, function()
        local list = {}
        local entries = FOFleet ~= nil and FOFleet.getAll ~= nil and FOFleet.getAll() or {}
        for _, e in ipairs(entries) do
            local vehicle = e.vehicle
            if type(vehicle) == "table" then
                local tools = {}
                local any = false
                for specName, tool in pairs(SPEC_TOOLS) do
                    if vehicle[specName] ~= nil then
                        tools[tool] = true
                        any = true
                    end
                end
                if vehicle.spec_sprayer ~= nil then
                    sprayerTools(vehicle, tools)
                    any = true
                end
                if any then
                    local tool = {vehicle = vehicle, key = e.key, name = e.name or "?", tools = tools,
                                  width = workingWidth(vehicle, e.storeItem)}
                    local speed = tonumber(vehicle.speedLimit)
                    tool.speed = (speed ~= nil and speed > 0 and speed < 100) and speed or nil
                    if vehicle.spec_sowingMachine ~= nil then
                        tool.seeds = listToSet(vehicle.spec_sowingMachine.seeds)
                        tool.seedFill = vehicle.spec_sowingMachine.seedFillType
                    end
                    if vehicle.spec_cutter ~= nil then
                        tool.fruits = listToSet(vehicle.spec_cutter.fruitTypeIndices)
                    end
                    table.insert(list, tool)
                end
            end
        end
        return list
    end)
end

-- how many own machines can do field work (the Machines module's capabilities, else FarmOps's own reading)
function FOTreatments.countMachines()
    if FOFleet ~= nil and FOFleet.caps ~= nil and FOFleet.getAll ~= nil then
        local n = 0
        for _, e in ipairs(FOFleet.getAll()) do
            local c = FOFleet.caps(e)
            if c ~= nil and c.hasWork then
                n = n + 1
            end
        end
        return n
    end
    return #FOTreatments.getImplements()
end

-- does an implement fit a job (and the crop of the job)?
local function fits(tool, kind, job)
    if not tool.tools[kind] then
        return false
    end
    local crop = job.need ~= nil and job.need.crop or nil
    if kind == "sowingMachine" and crop ~= nil and tool.seeds ~= nil and next(tool.seeds) ~= nil then
        return tool.seeds[crop.index] == true
    end
    local growing = job.info ~= nil and job.info.crop or nil
    if kind == "cutter" and growing ~= nil and tool.fruits ~= nil and next(tool.fruits) ~= nil then
        return tool.fruits[growing.index] == true
    end
    return true
end

-- the farm's machines without the ones that can't do this job's crop (a seeder without that seed, a header for other
-- crops): FOFleet's job matcher then picks from the rest
local function fleetForJob(job)
    local list = FOFleet.getAll()
    local sowCrop = job.need.key == "sow" and job.need.crop or nil
    local cutCrop = (job.need.key == "harvest" or job.need.key == "mow") and job.info.crop or nil
    if sowCrop == nil and cutCrop == nil then
        return list
    end
    local out = {}
    for _, e in ipairs(list) do
        local vehicle = type(e.vehicle) == "table" and e.vehicle or {}
        local ok = true
        if sowCrop ~= nil and vehicle.spec_sowingMachine ~= nil then
            local seeds = listToSet(vehicle.spec_sowingMachine.seeds)
            ok = next(seeds) == nil or seeds[sowCrop.index] == true
        end
        if cutCrop ~= nil and vehicle.spec_cutter ~= nil then
            local fruits = listToSet(vehicle.spec_cutter.fruitTypeIndices)
            ok = next(fruits) == nil or fruits[cutCrop.index] == true
        end
        if ok then
            table.insert(out, e)
        end
    end
    return out
end

-- without FOFleet's job matcher: the widest own implement for the job (no tractor check)
local function ownEstimate(job)
    local kinds = FOTreatments.JOB_TOOLS[job.need.key]
    if kinds == nil then
        return nil
    end
    local efficiency = FOFleet ~= nil and FOFleet.efficiency ~= nil and FOFleet.efficiency() or 0.8
    local best = nil
    for _, kind in ipairs(kinds) do
        for _, tool in ipairs(FOTreatments.getImplements()) do
            if fits(tool, kind, job) and tool.width ~= nil then
                local speed = tool.speed or FOTreatments.DEFAULT_SPEED[kind] or 15
                local haPerHour = tool.width * speed * efficiency / 10
                if haPerHour > 0 and (best == nil or haPerHour > best.haPerHour) then
                    best = {haPerHour = haPerHour, name = tool.name, width = tool.width, speed = speed, tool = kind,
                            key = tool.key, free = true}
                end
            end
        end
        if best ~= nil then
            break
        end
    end
    if best == nil then
        return nil, T("wrk_noMachine", T("wrk_tool_" .. tostring(kinds[1])))
    end
    best.hours = (job.info.areaHa or 0) / best.haPerHour
    return best
end

-- hours a job takes with the farm's best fitting machine set: {hours, haPerHour, name, width, speed, free, set} or
-- nil and the reason as a text. Uses FOFleet.matchJob (implement + tractor / combine, the machines' own working width
-- and speed limit) when the Machines module has it; cached a few seconds per job.
function FOTreatments.estimate(job)
    if job == nil or job.need == nil or job.info == nil then
        return nil
    end
    local key = "treatments.est." .. tostring(job.info.id) .. "_" .. tostring(job.need.key)
    local result = FOData.cached(key, 3000, function()
        if FOFleet ~= nil and FOFleet.matchJob ~= nil and FOFleet.getAll ~= nil then
            local set = FOFleet.matchJob(job.need.key, job.info.areaHa, fleetForJob(job))
            if set ~= nil and set.ok and tonumber(set.hours) ~= nil then
                return {est = {hours = set.hours, haPerHour = set.rate, name = set.names or (set.implement ~= nil and set.implement.name) or "?",
                               width = set.width or 0, speed = set.speed or 0, free = set.free, set = set}}
            end
            local why = nil
            if FOFleet.setProblem ~= nil then
                why = FOFleet.setProblem(set)
            end
            if set ~= nil and set.reason == "noImplement" or why == nil then
                local kinds = FOTreatments.JOB_TOOLS[job.need.key] or {}
                why = T("wrk_noMachine", T("wrk_tool_" .. tostring(kinds[1] or "none")))
            end
            return {why = why}
        end
        local est, why = ownEstimate(job)
        return {est = est, why = why}
    end)
    return result.est, result.why
end
