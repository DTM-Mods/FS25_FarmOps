-- FOSnapshots: the daily snapshots the server keeps for every farm (FOServerLog daily samplers), and what they count
-- between two days. The history tabs of Animals, Production and Storage read them.
--   log "foAnimals"     per farm and in-game day: every animal building (count, health, food / water / straw in
--                       days, productivity, places, births) and its animal kinds (count, health, births)
--   log "foProduction"  per farm and day: per recipe the minutes it ran and was switched on, what it took and made
--                       (counted every SAMPLE_MS on the server from the recipes' status and rates), estimated values
--   log "foStorage"     per farm and day: everything the farm holds per fill type (FOStorage.getTotals), total value
-- Readers (any PC; a client gets its farm's entries from the server through FOServerLog, a moment later):
--   FOSnapshots.getAnimals(farmId) / getProduction(farmId) / getStorage(farmId)   decoded days, oldest first
--   FOSnapshots.dayLabel(snapshot, short)                                         "June 2" / "Jun 2"
-- Entries are flat (FOServerLog): one string per building / recipe, fill types by NAME (stable between savegames).
--
-- Game API used (VS = game source dataS/scripts file:line; UNV = unverified):
--   PlaceableHusbandryAnimals.onPeriodChanged: births = clusters the game creates there with
--     animalSystem:createClusterFromSubTypeIndex, numAnimals set right after (VS PlaceableHusbandryAnimals.lua:611-645);
--     specialization events are looked up on the class at call time, so wrapping the class function works
--     (VS SpecializationUtil.lua:56 spec[eventName](object, ...)); the server only (self.isServer, VS :612)
--   rawget (VS Color.lua:22), placeable:getOwnerFarmId / getUniqueId (via FOData), cluster.numAnimals (VS :630)
--   addModEventListener (the game's mod listener: update(dt) every frame) - the same as FOMain
--   environment.currentMonotonicDay / dayTime (ms) / currentYear / currentPeriod / currentDayInPeriod (via FarmOps.now)
--   g_fillTypeManager:getFillTypeIndexByName / getFillTypeNameByIndex (VS FillTypeManager.lua:475)
--   g_farmManager:getFarms() (as FOServerLog)
-- Production amounts are FarmOps's own count (the game keeps no production history): a recipe whose status is
-- "running" makes its outputs at cycles per hour x its share of the production point, per in-game minute counted.

FOSnapshots = FOSnapshots or {}
FOSnapshots.ANIMALS = "foAnimals"
FOSnapshots.PRODUCTION = "foProduction"
FOSnapshots.STORAGE = "foStorage"
FOSnapshots.MAX_DAYS = 240
FOSnapshots.SAMPLE_MS = 10000
FOSnapshots.TTL = 5000

local F = FarmOps

local function num(v)
    local n = tonumber(v)
    if n == nil or n ~= n then
        return nil
    end
    return n
end

local function isAuthority()
    return not F.isMultiplayer() or F.isServer()
end

function FOSnapshots.reset()
    FOSnapshots.acc = {}          -- [farmId] = {since = game minute, recipes = {[key] = counter}}
    FOSnapshots.births = {}       -- [farmId] = {[barnKey] = {[subTypeName] = young}}
    FOSnapshots.timer = 0
    FOSnapshots.lastMinute = nil
end
FOSnapshots.reset()

-- in-game minutes since the start of the savegame
local function gameMinute()
    local env = F.getEnvironment()
    if env == nil then
        return nil
    end
    return (num(env.currentMonotonicDay) or 0) * 1440 + (num(env.dayTime) or 0) / 60000
end

local function dateFields(entry)
    local now = F.now()
    entry.y, entry.p, entry.d, entry.dp = now.year, now.period, now.day, now.daysPerPeriod
    return entry
end

-- "12.5" (decimals), "" for nil
local function n2s(value, decimals)
    value = num(value)
    if value == nil then
        return ""
    end
    return tostring(F.round(value, decimals or 0))
end

-- "a,b,,c" -> {"a", "b", "", "c"} (keeps empty fields)
local function split(text, sep)
    local list, start = {}, 1
    text = tostring(text or "")
    while true do
        local i = string.find(text, sep, start, true)
        if i == nil then
            table.insert(list, string.sub(text, start))
            break
        end
        table.insert(list, string.sub(text, start, i - 1))
        start = i + 1
    end
    return list
end
FOSnapshots.split = split

-- {[fillTypeName] = liters} -> "NAME:liters/NAME:liters"
local function encodeAmounts(amounts)
    local parts = {}
    for name, liters in pairs(amounts or {}) do
        if liters > 0.05 then
            table.insert(parts, name .. ":" .. n2s(liters, 1))
        end
    end
    table.sort(parts)
    return table.concat(parts, "/")
end

local function decodeAmounts(text)
    local list = {}
    if type(text) ~= "string" or text == "" then
        return list
    end
    for _, part in ipairs(split(text, "/")) do
        local name, liters = string.match(part, "^(.-):([%d%.%-eE]+)$")
        if name ~= nil then
            local index = g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeIndexByName ~= nil
                and g_fillTypeManager:getFillTypeIndexByName(name) or nil
            table.insert(list, {name = name, fillTypeIndex = index, liters = num(liters) or 0})
        end
    end
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- Births (server): the clusters the game creates for the young in onPeriodChanged
---------------------------------------------------------------------------------------------------------------------

local function subTypeName(subTypeIndex)
    local system = g_currentMission ~= nil and g_currentMission.animalSystem or nil
    local subType = system ~= nil and system.getSubTypeByIndex ~= nil and subTypeIndex ~= nil
        and system:getSubTypeByIndex(subTypeIndex) or nil
    if subType ~= nil and subType.name ~= nil then
        return tostring(subType.name)
    end
    return "ST" .. tostring(subTypeIndex)
end

function FOSnapshots.noteBirths(placeable, created)
    if placeable == nil or #created == 0 or placeable.getOwnerFarmId == nil then
        return
    end
    local farmId = placeable:getOwnerFarmId()
    if farmId == nil or farmId <= 0 then
        return
    end
    local key = FOData.getPlaceableKey(placeable)
    FOSnapshots.births[farmId] = FOSnapshots.births[farmId] or {}
    local byBarn = FOSnapshots.births[farmId]
    byBarn[key] = byBarn[key] or {}
    for _, c in ipairs(created) do
        local young = c.cluster ~= nil and num(c.cluster.numAnimals) or nil
        if young ~= nil and young > 0 then
            local name = subTypeName(c.subTypeIndex)
            byBarn[key][name] = (byBarn[key][name] or 0) + young
        end
    end
end

-- the game's own function is kept on the class once, so loading the scripts again (another savegame) replaces our
-- wrapper instead of wrapping it a second time (which would count every birth twice)
if PlaceableHusbandryAnimals ~= nil and PlaceableHusbandryAnimals.onPeriodChanged ~= nil then
    if PlaceableHusbandryAnimals.foGameOnPeriodChanged == nil then
        PlaceableHusbandryAnimals.foGameOnPeriodChanged = PlaceableHusbandryAnimals.onPeriodChanged
    end
    local original = PlaceableHusbandryAnimals.foGameOnPeriodChanged
    PlaceableHusbandryAnimals.onPeriodChanged = function(self, ...)
        local mission = g_currentMission
        local system = mission ~= nil and mission.animalSystem or nil
        local created, own, wrapped = {}, nil, false
        if self ~= nil and self.isServer and type(system) == "table" and system.createClusterFromSubTypeIndex ~= nil then
            -- during the game's own call only: note every cluster it creates (the young), then put the function back
            own = rawget(system, "createClusterFromSubTypeIndex")
            local create = system.createClusterFromSubTypeIndex
            system.createClusterFromSubTypeIndex = function(sys, subTypeIndex, ...)
                local made = {create(sys, subTypeIndex, ...)}
                if type(made[1]) == "table" then
                    table.insert(created, {cluster = made[1], subTypeIndex = subTypeIndex})
                end
                return unpack(made)
            end
            wrapped = true
        end
        local results = {original(self, ...)}
        if wrapped then
            system.createClusterFromSubTypeIndex = own
            FOSnapshots.noteBirths(self, created)
        end
        return unpack(results)
    end
end

---------------------------------------------------------------------------------------------------------------------
-- Production counters (server): every SAMPLE_MS, what each recipe of each farm did since the last count
---------------------------------------------------------------------------------------------------------------------

local function fillName(fillTypeIndex)
    return F.getFillTypeName(fillTypeIndex) or ("FT" .. tostring(fillTypeIndex))
end

local function newCounter(recipe)
    return {name = recipe.name, plant = recipe.plant.name, main = fillName(recipe.mainFillType), runMin = 0, onMin = 0,
            cost = 0, outVal = 0, inVal = 0, outputs = {}, inputs = {}}
end

local function countRecipe(counter, recipe, minutes)
    counter.onMin = counter.onMin + minutes
    counter.cost = counter.cost + (recipe.costPerHour or 0) * minutes / 60
    if recipe.status ~= "running" then
        return
    end
    counter.runMin = counter.runMin + minutes
    local factor = (recipe.share or 1) * minutes / 60
    for _, input in ipairs(recipe.inputs) do
        local liters = (input.perHour or 0) * factor
        local name = fillName(input.fillTypeIndex)
        counter.inputs[name] = (counter.inputs[name] or 0) + liters
        counter.inVal = counter.inVal + liters * FOProduction.unitPrice(input.fillTypeIndex)
    end
    for _, output in ipairs(recipe.outputs) do
        local liters = (output.perHour or 0) * factor
        local name = fillName(output.fillTypeIndex)
        counter.outputs[name] = (counter.outputs[name] or 0) + liters
        counter.outVal = counter.outVal + liters * FOProduction.unitPrice(output.fillTypeIndex)
    end
end

function FOSnapshots.count(since, minutes)
    if FOProduction == nil or FOProduction.getRecipes == nil or g_farmManager == nil or g_farmManager.getFarms == nil then
        return
    end
    for _, farm in ipairs(g_farmManager:getFarms() or {}) do
        local farmId = farm.farmId
        if farmId ~= nil and farmId > 0 then
            local recipes = FOProduction.getRecipes(farmId)
            if #recipes > 0 then
                local acc = FOSnapshots.acc[farmId]
                if acc == nil then
                    acc = {since = since, recipes = {}}
                    FOSnapshots.acc[farmId] = acc
                end
                for _, recipe in ipairs(recipes) do
                    if recipe.enabled then
                        local counter = acc.recipes[recipe.key]
                        if counter == nil then
                            counter = newCounter(recipe)
                            acc.recipes[recipe.key] = counter
                        end
                        countRecipe(counter, recipe, minutes)
                    end
                end
            end
        end
    end
end

function FOSnapshots.update(dt)
    if not F.isLoaded or not isAuthority() then
        return
    end
    FOSnapshots.timer = FOSnapshots.timer - (dt or 0)
    if FOSnapshots.timer > 0 then
        return
    end
    FOSnapshots.timer = FOSnapshots.SAMPLE_MS
    local now = gameMinute()
    if now == nil then
        return
    end
    local last = FOSnapshots.lastMinute
    FOSnapshots.lastMinute = now
    if last == nil or now <= last then
        return
    end
    local minutes = math.min(now - last, 1440)
    if F.guard ~= nil then
        F.guard("snapshots", FOSnapshots.count, last, minutes)
    else
        FOSnapshots.count(last, minutes)
    end
end

-- the game's mod listener (like FOMain's): only update does something
FOSnapshots.listener = {}
function FOSnapshots.listener:loadMap(name)
    FOSnapshots.reset()
end
function FOSnapshots.listener:deleteMap()
    FOSnapshots.reset()
end
function FOSnapshots.listener:update(dt)
    FOSnapshots.update(dt)
end
function FOSnapshots.listener:draw()
end
function FOSnapshots.listener:keyEvent()
end
function FOSnapshots.listener:mouseEvent()
end
if addModEventListener ~= nil then
    addModEventListener(FOSnapshots.listener)
end

---------------------------------------------------------------------------------------------------------------------
-- Daily samplers (server / single player; FOServerLog runs them once per in-game day for every farm)
---------------------------------------------------------------------------------------------------------------------

-- animals: "b|<key>" = "count,health,foodDays,productivity,waterDays,strawDays,births,places", "bn|<key>" = name,
-- "bt|<key>" = animal type name, "s|<key>" = "SUBTYPE:count:health:births/..."; n, h, bo = farm totals
function FOSnapshots.sampleAnimals(farmId)
    if FOAnimals == nil or FOAnimals.getBarns == nil then
        return nil
    end
    local barns = FOAnimals.getBarns(farmId)
    local births = FOSnapshots.births[farmId] or {}
    FOSnapshots.births[farmId] = nil
    if #barns == 0 then
        return nil
    end
    local entry = dateFields({})
    local total, healthSum, born = 0, 0, 0
    for _, barn in ipairs(barns) do
        local young = births[barn.key] or {}
        local barnBorn = 0
        local kinds, order = {}, {}
        for _, herd in ipairs(barn.herds) do
            local name = herd.subType ~= nil and herd.subType.name ~= nil and tostring(herd.subType.name) or subTypeName(herd.subTypeIndex)
            local kind = kinds[name]
            if kind == nil then
                kind = {count = 0, health = 0}
                kinds[name] = kind
                table.insert(order, name)
            end
            kind.count = kind.count + herd.count
            kind.health = kind.health + herd.health * herd.count
        end
        for name in pairs(young) do
            if kinds[name] == nil then
                kinds[name] = {count = 0, health = 0}
                table.insert(order, name)
            end
        end
        local parts = {}
        for _, name in ipairs(order) do
            local kind = kinds[name]
            local b = young[name] or 0
            barnBorn = barnBorn + b
            local health = kind.count > 0 and kind.health / kind.count * 100 or nil
            table.insert(parts, table.concat({name, n2s(kind.count), n2s(health), n2s(b)}, ":"))
        end
        local food, water, straw = barn.food, barn.water, barn.straw
        local waterDays = water ~= nil and not water.automatic and water.days or nil
        local strawDays = straw ~= nil and straw.needed and straw.days or nil
        entry["b|" .. barn.key] = table.concat({n2s(barn.count), n2s(barn.health ~= nil and barn.health * 100 or nil),
            n2s(food ~= nil and food.days or nil, 1), n2s(barn.productivity ~= nil and barn.productivity * 100 or nil),
            n2s(waterDays, 1), n2s(strawDays, 1), n2s(barnBorn), n2s(barn.capacity)}, ",")
        entry["bn|" .. barn.key] = barn.name
        entry["bt|" .. barn.key] = barn.typeName or ""
        entry["s|" .. barn.key] = table.concat(parts, "/")
        total = total + barn.count
        healthSum = healthSum + (barn.health or 0) * barn.count
        born = born + barnBorn
    end
    entry.n = total
    entry.h = total > 0 and F.round(healthSum / total * 100, 1) or nil
    entry.bo = born
    return entry
end

-- production: "r|<key>" = "runMin,onMin,outValue,inValue,costs", "rn|" / "rp|" / "rm|" = recipe, plant, main product,
-- "ro|" / "ri|" = outputs / inputs "NAME:liters/..."; span = minutes counted, est = estimated from the state now
function FOSnapshots.sampleProduction(farmId)
    if FOProduction == nil or FOProduction.getRecipes == nil then
        return nil
    end
    local acc = FOSnapshots.acc[farmId]
    FOSnapshots.acc[farmId] = nil
    local now = gameMinute() or 0
    local counters, span = {}, 1440
    if acc ~= nil then
        counters = acc.recipes
        span = math.max(now - (acc.since or now), 1)
    else
        -- nothing counted (the first day after loading): the state right now for a whole day
        for _, recipe in ipairs(FOProduction.getRecipes(farmId)) do
            if recipe.enabled then
                local counter = newCounter(recipe)
                countRecipe(counter, recipe, 1440)
                counters[recipe.key] = counter
            end
        end
    end
    if next(counters) == nil then
        return nil
    end
    local entry = dateFields({span = F.round(span, 0), est = acc == nil})
    local value, costs, run = 0, 0, 0
    for key, c in pairs(counters) do
        entry["r|" .. key] = table.concat({n2s(c.runMin), n2s(c.onMin), n2s(c.outVal), n2s(c.inVal), n2s(c.cost)}, ",")
        entry["rn|" .. key] = c.name
        entry["rp|" .. key] = c.plant
        entry["rm|" .. key] = c.main
        entry["ro|" .. key] = encodeAmounts(c.outputs)
        entry["ri|" .. key] = encodeAmounts(c.inputs)
        value = value + c.outVal
        costs = costs + c.inVal + c.cost
        run = run + c.runMin
    end
    entry.val, entry.cost, entry.run = F.round(value, 0), F.round(costs, 0), F.round(run, 0)
    return entry
end

-- storage: "g|NAME" = liters; v = value at today's prices
function FOSnapshots.sampleStorage(farmId)
    if FOStorage == nil or FOStorage.collect == nil then
        return nil
    end
    local data = FOStorage.collect(farmId)
    if #data.goods == 0 then
        return nil
    end
    local entry = dateFields({})
    local value = 0
    for _, good in ipairs(data.goods) do
        entry["g|" .. fillName(good.fillTypeIndex)] = F.round(good.liters, 0)
        value = value + (good.value or 0)
    end
    entry.v = F.round(value, 0)
    return entry
end

if FOServerLog ~= nil then
    FOServerLog.register(FOSnapshots.ANIMALS, {max = FOSnapshots.MAX_DAYS})
    FOServerLog.register(FOSnapshots.PRODUCTION, {max = FOSnapshots.MAX_DAYS})
    FOServerLog.register(FOSnapshots.STORAGE, {max = FOSnapshots.MAX_DAYS})
    FOServerLog.addDailySampler(FOSnapshots.ANIMALS, FOSnapshots.sampleAnimals)
    FOServerLog.addDailySampler(FOSnapshots.PRODUCTION, FOSnapshots.sampleProduction)
    FOServerLog.addDailySampler(FOSnapshots.STORAGE, FOSnapshots.sampleStorage)
end

---------------------------------------------------------------------------------------------------------------------
-- Readers: decoded days, oldest first
---------------------------------------------------------------------------------------------------------------------

local function entries(name, farmId)
    if FOServerLog == nil or FOServerLog.get == nil then
        return {}
    end
    return FOServerLog.get(name, farmId) or {}
end

local function baseDay(entry)
    return {day = num(entry.day) or 0, year = num(entry.y), period = num(entry.p), dayInPeriod = num(entry.d),
            daysPerPeriod = num(entry.dp), seq = entry.seq}
end

local function decodeAnimals(entry)
    local snap = baseDay(entry)
    snap.total, snap.health, snap.births = num(entry.n) or 0, num(entry.h), num(entry.bo) or 0
    if snap.health ~= nil then
        snap.health = snap.health / 100
    end
    snap.barns, snap.barnByKey = {}, {}
    for key, value in pairs(entry) do
        local barnKey = type(key) == "string" and string.match(key, "^b|(.+)$") or nil
        if barnKey ~= nil then
            local f = split(value, ",")
            local health, prod = num(f[2]), num(f[4])
            local barn = {key = barnKey, name = tostring(entry["bn|" .. barnKey] or "?"), typeName = entry["bt|" .. barnKey],
                          count = num(f[1]) or 0, health = health ~= nil and health / 100 or nil, food = num(f[3]),
                          productivity = prod ~= nil and prod / 100 or nil, water = num(f[5]), straw = num(f[6]),
                          births = num(f[7]) or 0, capacity = num(f[8]), kinds = {}}
            if barn.typeName == "" then
                barn.typeName = nil
            end
            local kinds = entry["s|" .. barnKey]
            if type(kinds) == "string" and kinds ~= "" then
                for _, part in ipairs(split(kinds, "/")) do
                    local k = split(part, ":")
                    local kindHealth = num(k[3])
                    table.insert(barn.kinds, {name = k[1], count = num(k[2]) or 0,
                                              health = kindHealth ~= nil and kindHealth / 100 or nil, births = num(k[4]) or 0})
                end
            end
            table.insert(snap.barns, barn)
            snap.barnByKey[barnKey] = barn
        end
    end
    F.sortBy(snap.barns, function(b) return F.lower(b.name) end)
    return snap
end

local function decodeProduction(entry)
    local snap = baseDay(entry)
    snap.span = math.max(num(entry.span) or 1440, 1)
    snap.estimated = entry.est == true
    snap.value, snap.costs, snap.runMinutes = num(entry.val) or 0, num(entry.cost) or 0, num(entry.run) or 0
    snap.recipes, snap.recipeByKey = {}, {}
    for key, value in pairs(entry) do
        local recipeKey = type(key) == "string" and string.match(key, "^r|(.+)$") or nil
        if recipeKey ~= nil then
            local f = split(value, ",")
            local recipe = {key = recipeKey, name = tostring(entry["rn|" .. recipeKey] or "?"),
                            plant = tostring(entry["rp|" .. recipeKey] or "?"), main = entry["rm|" .. recipeKey],
                            runMinutes = num(f[1]) or 0, onMinutes = num(f[2]) or 0, value = num(f[3]) or 0,
                            inputValue = num(f[4]) or 0, costs = num(f[5]) or 0,
                            outputs = decodeAmounts(entry["ro|" .. recipeKey]), inputs = decodeAmounts(entry["ri|" .. recipeKey])}
            recipe.profit = recipe.value - recipe.inputValue - recipe.costs
            table.insert(snap.recipes, recipe)
            snap.recipeByKey[recipeKey] = recipe
        end
    end
    snap.profit = snap.value - snap.costs
    -- per 24 in-game hours (a count may cover more or less than one day)
    snap.perDay = 1440 / snap.span
    return snap
end

local function decodeStorage(entry)
    local snap = baseDay(entry)
    snap.value = num(entry.v) or 0
    snap.goods = {}
    for key, value in pairs(entry) do
        local name = type(key) == "string" and string.match(key, "^g|(.+)$") or nil
        if name ~= nil then
            snap.goods[name] = num(value) or 0
        end
    end
    return snap
end

local function decoded(name, farmId, decode)
    farmId = farmId or F.getFarmId()
    return FOData.cached("snap." .. name .. "." .. tostring(farmId), FOSnapshots.TTL, function()
        local list = {}
        for _, entry in ipairs(entries(name, farmId)) do
            table.insert(list, decode(entry))
        end
        return list
    end)
end

function FOSnapshots.getAnimals(farmId)
    return decoded(FOSnapshots.ANIMALS, farmId, decodeAnimals)
end

function FOSnapshots.getProduction(farmId)
    return decoded(FOSnapshots.PRODUCTION, farmId, decodeProduction)
end

function FOSnapshots.getStorage(farmId)
    return decoded(FOSnapshots.STORAGE, farmId, decodeStorage)
end

-- "June 2" / "Jun 2" (just the month when a month has one day); "Y2" in front when short is false and it is not this year
function FOSnapshots.dayLabel(snap, short)
    if snap == nil or snap.period == nil then
        return "-"
    end
    local text = F.periodName(snap.period, short == true)
    if (snap.daysPerPeriod or 1) > 1 and snap.dayInPeriod ~= nil then
        text = text .. " " .. tostring(snap.dayInPeriod)
    end
    if not short and snap.year ~= nil and snap.year ~= F.now().year then
        text = F.text("ui_yearShort", snap.year) .. " " .. text
    end
    return text
end

-- a chart label: the month's short name on its first day, else the day number
function FOSnapshots.chartLabel(snap)
    if snap == nil or snap.period == nil then
        return ""
    end
    if (snap.daysPerPeriod or 1) <= 1 or snap.dayInPeriod == nil or snap.dayInPeriod == 1 then
        return F.periodName(snap.period, true)
    end
    return tostring(snap.dayInPeriod)
end

-- the last n of a list (oldest first)
function FOSnapshots.last(list, n)
    local out = {}
    for i = math.max(1, #list - n + 1), #list do
        table.insert(out, list[i])
    end
    return out
end
