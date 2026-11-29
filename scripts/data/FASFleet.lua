-- FASFleet: the farm's own machines (vehicles and implements; no pallets, no big bags, no vehicles borrowed for a
-- contract), the farm's running AI helpers, and the "machines" alert source (heavy damage, almost no fuel).
--   FASFleet.getAll()          {{key, vehicle, name, image, category, damage, wear, fuel, value, ...}, ...} (shared interface)
--   FASFleet.byKey(key)        one entry or nil
--   FASFleet.getHelpers()      the farm's running AI helper jobs {{key, job, helper, vehicle, entry, description, since}}
--   FASFleet.statusText(e) / FASFleet.statusColor(e) / FASFleet.levelRole(value, invert)
-- Entry fields: key, vehicle, name, image, category, categoryName, storeItem, damage, wear, dirt (0..1 or nil when the
-- machine has no such part), fuel (0..1 or nil), fuelLiters, fuelCapacity, isMotorized, hours, ageMonths, value, price,
-- upkeep (per day), leasePerDay, leasePerHour, dailyCost, repairPrice, repaintPrice, isLeased, isAI (= isAIActive),
-- isControlled, controller, rootVehicle, attachedTo (name of the machine it hangs on), rootKey, implements, status
-- ("helper" | "inUse" | "attached" | "leased" | "idle"), job, x, z.
--
-- Game functions and fields used (line numbers of the stripped FS25 game source, gs/dataS/scripts/...):
--   g_currentMission.vehicleSystem.vehicles (FASData.getVehicles)       vehicles/VehicleSystem.lua:22            verified
--   vehicle:getOwnerFarmId()                                             used e.g. Wearable.lua:416               verified
--   vehicle.spec_pallet / spec_bigBag (left out)                         Pallet.lua, BigBag.lua:69                verified
--   vehicle.isDeleted / isDeleting                                       Vehicle.lua:492, 1251                    verified
--   vehicle:getPropertyState(), VehiclePropertyState.LEASED/MISSION/SHOP_CONFIG  Vehicle.lua:4256, BuyVehicleData.lua:207,
--                                                                        Wearable.lua:339, Vehicle.lua:3951        verified
--   vehicle:getFullName(), getPrice()                                    Vehicle.lua:4123, 2515                   verified
--   vehicle.configFileName, g_storeManager:getItemByXMLFilename(f)       Vehicle.lua:2523, shop/StoreManager.lua:695 verified
--   storeItem.categoryName / imageFilename / runningLeasingFactor        StoreManager.lua:1014, 940, 1034         verified
--   g_storeManager:getCategoryByName(name).title                         StoreManager.lua:428, 316-329            verified
--   vehicle:getDamageAmount(), getWearTotalAmount(), getRepairPrice(), getRepaintPrice()  Wearable.lua:395-464   verified
--   vehicle:getDirtAmount()                                              Washable.lua:377                         verified
--   vehicle:getOperatingTime() (ms, also on clients)                     Vehicle.lua:3971, 1733                   verified
--   vehicle:getSellPrice(), getDailyUpkeep() (need the store item)       Vehicle.lua:2522, 4072                   verified
--   vehicle.age (months, also on clients)                                Vehicle.lua:755, 1181, 1677              verified
--   vehicle:getIsAIActive() (implements ask their tractor)               Vehicle.lua:3926, AIJobVehicle.lua:396   verified
--   vehicle.spec_aiJobVehicle.job                                        AIJobVehicle.lua:397                     verified
--   vehicle:getIsControlled(), getControllerName()                       Enterable.lua:1541, 1554                 verified
--   vehicle:getAttacherVehicle(), getRootVehicle()                       Attachable.lua:1211, Vehicle.lua:3010    verified
--   vehicle:getConsumerFillUnitIndex(fillType)                           Motorized.lua:2572                       verified
--   vehicle:getFillUnitFillLevel(i), getFillUnitCapacity(i)              FillUnit.lua:884, 846                    verified
--   FillType.DIESEL / ELECTRICCHARGE / METHANE (fuels of a motor)        Motorized.lua:1913-1915                  verified
--   g_currentMission.aiSystem:getActiveJobs()                            ai/AISystem.lua:541                      verified
--   job.startedFarmId, job.jobId, job.helperIndex, job.jobTypeIndex      ai/jobs/AIJob.lua:31, 30, 255, 328       verified
--   job.vehicleParameter:getVehicle()                                    AIJobFieldWork.lua:33, AIParameterVehicle.lua:75 verified
--   job:getDescription(), g_helperManager:getHelperByIndex(i).title      AIJob.lua:327-337, HelperManager.lua:163 verified
--   g_currentMission.aiJobTypeManager:getJobTypeByIndex(i)               ai/AIJobTypeManager.lua:110              verified
--   EconomyManager.PER_DAY_LEASING_FACTOR / DEFAULT_RUNNING_LEASING_FACTOR  not in the game source; FS25_AdvancedFarmManager
--                                                                        uses them                                unverified
--   vehicle:getUniqueId() (server; nil on a client, then vehicle.id)     Vehicle.lua:4442; vehicle.id             id unverified

FASFleet = {}
FASFleet.TTL = 2000
FASFleet.ALERT_DAMAGE = 0.6      -- alert: damage over 60 %
FASFleet.ALERT_FUEL = 0.1        -- alert: fuel under 10 % (motorized machines only)
FASFleet.ATTENTION_DAMAGE = 0.3  -- Machines > Attention
FASFleet.ATTENTION_FUEL = 0.15
FASFleet.ATTENTION_DIRT = 0.7
FASFleet.helperSeen = {}         -- job key -> game time ("08:25") this PC first saw the helper working

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local FUELS = {"DIESEL", "ELECTRICCHARGE", "METHANE"}

-- the same key the Map module uses for its machine rows (links between the two)
function FASFleet.vehicleKey(vehicle)
    if vehicle.getUniqueId ~= nil then
        local id = vehicle:getUniqueId()
        if id ~= nil then
            return "v" .. tostring(id)
        end
    end
    return "v" .. tostring(vehicle.id or vehicle.rootNode or vehicle)
end

local function fillTypeIndex(name)
    if FillType ~= nil and FillType[name] ~= nil then
        return FillType[name]
    end
    if g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeIndexByName ~= nil then
        return g_fillTypeManager:getFillTypeIndexByName(name)
    end
    return nil
end

-- fuel of a motorized machine: fraction, liters, capacity (nil when it has no fuel tank)
local function readFuel(vehicle)
    if vehicle.spec_motorized == nil or vehicle.getConsumerFillUnitIndex == nil or vehicle.getFillUnitFillLevel == nil
        or vehicle.getFillUnitCapacity == nil then
        return nil
    end
    for _, name in ipairs(FUELS) do
        local fillType = fillTypeIndex(name)
        if fillType ~= nil then
            local unit = vehicle:getConsumerFillUnitIndex(fillType)
            if unit ~= nil then
                local capacity = vehicle:getFillUnitCapacity(unit) or 0
                if capacity > 0 then
                    local level = vehicle:getFillUnitFillLevel(unit) or 0
                    return F.clamp(level / capacity, 0, 1), level, capacity
                end
            end
        end
    end
    return nil
end

local function isPropertyState(vehicle, name)
    if VehiclePropertyState == nil or VehiclePropertyState[name] == nil or vehicle.getPropertyState == nil then
        return false
    end
    return vehicle:getPropertyState() == VehiclePropertyState[name]
end

local function categoryTitle(storeItem)
    local name = storeItem ~= nil and storeItem.categoryName or nil
    if name == nil then
        return T("mach_noCategory"), "?"
    end
    if g_storeManager ~= nil and g_storeManager.getCategoryByName ~= nil then
        local category = g_storeManager:getCategoryByName(name)
        if category ~= nil and category.title ~= nil and category.title ~= "" then
            return category.title, name
        end
    end
    return name, name
end

local function fullName(vehicle)
    if vehicle ~= nil and vehicle.getFullName ~= nil then
        local name = vehicle:getFullName()
        if name ~= nil and name ~= "" then
            return name
        end
    end
    return "?"
end

-- is this one of the farm's own machines (not a pallet, not borrowed, not a shop preview)?
local function isOwnMachine(vehicle, farmId)
    if vehicle == nil or vehicle.getOwnerFarmId == nil or vehicle:getOwnerFarmId() ~= farmId then
        return false
    end
    if vehicle.isDeleted or vehicle.isDeleting or vehicle.spec_pallet ~= nil or vehicle.spec_bigBag ~= nil then
        return false
    end
    if isPropertyState(vehicle, "MISSION") or isPropertyState(vehicle, "SHOP_CONFIG") then
        return false
    end
    return true
end

local function readVehicle(vehicle)
    local e = {key = FASFleet.vehicleKey(vehicle), vehicle = vehicle, name = fullName(vehicle)}
    local storeItem
    if vehicle.configFileName ~= nil and g_storeManager ~= nil and g_storeManager.getItemByXMLFilename ~= nil then
        storeItem = g_storeManager:getItemByXMLFilename(vehicle.configFileName)
    end
    e.storeItem = storeItem
    -- the shop picture (not Vehicle:getImageFilename: it logs a warning for every invalid configuration, every read)
    e.image = storeItem ~= nil and storeItem.imageFilename or nil
    e.category, e.categoryName = categoryTitle(storeItem)
    -- condition
    if vehicle.spec_wearable ~= nil and vehicle.getDamageAmount ~= nil then
        e.damage = F.clamp(vehicle:getDamageAmount() or 0, 0, 1)
    end
    if vehicle.spec_wearable ~= nil and vehicle.getWearTotalAmount ~= nil then
        e.wear = F.clamp(vehicle:getWearTotalAmount() or 0, 0, 1)
    end
    if vehicle.spec_washable ~= nil and vehicle.getDirtAmount ~= nil then
        e.dirt = F.clamp(vehicle:getDirtAmount() or 0, 0, 1)
    end
    e.isMotorized = vehicle.spec_motorized ~= nil
    e.fuel, e.fuelLiters, e.fuelCapacity = readFuel(vehicle)
    e.repairPrice = vehicle.getRepairPrice ~= nil and (vehicle:getRepairPrice() or 0) or 0
    e.repaintPrice = vehicle.getRepaintPrice ~= nil and (vehicle:getRepaintPrice() or 0) or 0
    -- money and time
    local ms = vehicle.getOperatingTime ~= nil and vehicle:getOperatingTime() or vehicle.operatingTime
    e.hours = (ms or 0) / 3600000
    e.ageMonths = vehicle.age or 0
    e.price = vehicle.getPrice ~= nil and (vehicle:getPrice() or 0) or (vehicle.price or 0)
    e.isLeased = isPropertyState(vehicle, "LEASED")
    e.value = 0
    e.upkeep = 0
    if storeItem ~= nil then
        if not e.isLeased and vehicle.getSellPrice ~= nil then
            e.value = vehicle:getSellPrice() or 0
        end
        if vehicle.getDailyUpkeep ~= nil then
            e.upkeep = vehicle:getDailyUpkeep() or 0
        end
    end
    if e.isLeased then
        local perDay = EconomyManager ~= nil and EconomyManager.PER_DAY_LEASING_FACTOR or nil
        local perHour = storeItem ~= nil and storeItem.runningLeasingFactor or nil
        if perHour == nil and EconomyManager ~= nil then
            perHour = EconomyManager.DEFAULT_RUNNING_LEASING_FACTOR
        end
        e.leasePerDay = perDay ~= nil and e.price * perDay or 0
        e.leasePerHour = perHour ~= nil and e.price * perHour or 0
    end
    e.dailyCost = e.upkeep + (e.leasePerDay or 0)
    -- what it is doing
    e.isAI = vehicle.getIsAIActive ~= nil and vehicle:getIsAIActive() == true
    e.isAIActive = e.isAI   -- same, under the game's own name (Home reads this one)
    e.isControlled = vehicle.spec_enterable ~= nil and vehicle.getIsControlled ~= nil and vehicle:getIsControlled() == true
    if e.isControlled and vehicle.getControllerName ~= nil then
        e.controller = vehicle:getControllerName()
    end
    local root = vehicle.getRootVehicle ~= nil and vehicle:getRootVehicle() or nil
    if root == nil and vehicle.getAttacherVehicle ~= nil then
        root = vehicle:getAttacherVehicle()
    end
    if root ~= nil and root ~= vehicle then
        e.rootVehicle = root
        e.rootKey = FASFleet.vehicleKey(root)
        e.attachedTo = fullName(root)
        if root.spec_enterable ~= nil and root.getIsControlled ~= nil and root:getIsControlled() then
            e.rootControlled = true
            if root.getControllerName ~= nil then
                e.controller = root:getControllerName()
            end
        end
    end
    local jobOwner = e.rootVehicle or vehicle
    if jobOwner.spec_aiJobVehicle ~= nil then
        e.job = jobOwner.spec_aiJobVehicle.job
    end
    if e.isAI then
        e.status = "helper"
    elseif e.isControlled or e.rootControlled then
        e.status = "inUse"
    elseif e.attachedTo ~= nil then
        e.status = "attached"
    elseif e.isLeased then
        e.status = "leased"
    else
        e.status = "idle"
    end
    if vehicle.rootNode ~= nil and getWorldTranslation ~= nil then
        local x, _, z = getWorldTranslation(vehicle.rootNode)
        e.x, e.z = x, z
    end
    return e
end

function FASFleet.getAll()
    return FASData.cached("fleet.all", FASFleet.TTL, function()
        local list = {}
        local farmId = F.getFarmId()
        if farmId == nil or farmId == 0 then
            return list
        end
        for _, vehicle in ipairs(FASData.getVehicles()) do
            if isOwnMachine(vehicle, farmId) then
                table.insert(list, readVehicle(vehicle))
            end
        end
        -- implements of each machine
        local byKey = {}
        for _, e in ipairs(list) do
            byKey[e.key] = e
            e.implements = {}
        end
        for _, e in ipairs(list) do
            local root = e.rootKey ~= nil and byKey[e.rootKey] or nil
            if root ~= nil then
                table.insert(root.implements, e)
            end
        end
        F.sortBy(list, function(e) return F.lower(e.category) .. "|" .. F.lower(e.name) end)
        FASFleet.index = byKey
        return list
    end)
end

function FASFleet.byKey(key)
    FASFleet.getAll()
    return FASFleet.index ~= nil and FASFleet.index[key] or nil
end

function FASFleet.statusText(e)
    if e.status == "attached" then
        return T("mach_status_attached", e.attachedTo or "?")
    end
    return T("mach_status_" .. tostring(e.status))
end

local STATUS_COLOR = {helper = "violet", inUse = "good", attached = "info", leased = "accent", idle = "faint"}
function FASFleet.statusColor(e)
    return STATUS_COLOR[e.status] or "dim"
end

-- colour role of a 0..1 level: damage/wear/dirt (high = bad) or fuel (invert: low = bad)
function FASFleet.levelRole(value, invert)
    if value == nil then
        return "faint"
    end
    if invert then
        value = 1 - value
    end
    if value >= 0.6 then
        return "bad"
    elseif value >= 0.3 then
        return "warn"
    end
    return "good"
end

-- what a machine needs (Machines > Attention): {{kind, text, severity}, ...}, worst first
function FASFleet.problems(e)
    local list = {}
    if e.damage ~= nil and e.damage > FASFleet.ATTENTION_DAMAGE then
        table.insert(list, {kind = "damage", text = T("mach_reasonDamage", F.formatPercent(e.damage)),
                            severity = e.damage > FASFleet.ALERT_DAMAGE and 3 or 2, order = e.damage})
    end
    if e.isMotorized and e.fuel ~= nil and e.fuel < FASFleet.ATTENTION_FUEL then
        table.insert(list, {kind = "fuel", text = T("mach_reasonFuel", F.formatPercent(e.fuel)),
                            severity = e.fuel < FASFleet.ALERT_FUEL and 3 or 2, order = 1 - e.fuel})
    end
    if e.dirt ~= nil and e.dirt > FASFleet.ATTENTION_DIRT then
        table.insert(list, {kind = "dirt", text = T("mach_reasonDirt", F.formatPercent(e.dirt)), severity = 1, order = e.dirt})
    end
    F.sortBy(list, function(p) return -p.severity * 10 - p.order end)
    return list
end

---------------------------------------------------------------------------------------------------------------------
-- AI helpers of the farm
---------------------------------------------------------------------------------------------------------------------

local function jobKey(job)
    if job.jobId ~= nil then
        return "job" .. tostring(job.jobId)
    end
    return "job" .. tostring(job)
end

local function helperName(job)
    if job.helperIndex ~= nil and g_helperManager ~= nil and g_helperManager.getHelperByIndex ~= nil then
        local helper = g_helperManager:getHelperByIndex(job.helperIndex)
        if helper ~= nil and helper.title ~= nil then
            return helper.title
        end
    end
    return T("mach_helperUnknown")
end

local function jobDescription(job)
    local manager = g_currentMission ~= nil and g_currentMission.aiJobTypeManager or nil
    -- AIJob:getDescription reads the job type's title: only call it when that type exists
    if job.getDescription ~= nil and job.jobTypeIndex ~= nil and manager ~= nil and manager.getJobTypeByIndex ~= nil
        and manager:getJobTypeByIndex(job.jobTypeIndex) ~= nil then
        local text = job:getDescription()
        if text ~= nil and text ~= "" then
            return text
        end
    end
    return T("mach_jobUnknown")
end

local function jobVehicle(job)
    if job.vehicleParameter ~= nil and job.vehicleParameter.getVehicle ~= nil then
        return job.vehicleParameter:getVehicle()
    end
    return nil
end

function FASFleet.getHelpers()
    return FASData.cached("fleet.helpers", FASFleet.TTL, function()
        local list = {}
        local system = g_currentMission ~= nil and g_currentMission.aiSystem or nil
        if system == nil or system.getActiveJobs == nil then
            return list
        end
        local farmId = F.getFarmId()
        local seen = {}
        for _, job in ipairs(system:getActiveJobs() or {}) do
            if job.startedFarmId == farmId then
                local h = {key = jobKey(job), job = job, helper = helperName(job), description = jobDescription(job)}
                h.vehicle = jobVehicle(job)
                if h.vehicle == nil then
                    -- the machine whose helper runs this job
                    for _, e in ipairs(FASFleet.getAll()) do
                        if e.job == job and e.rootVehicle == nil then
                            h.vehicle = e.vehicle
                        end
                    end
                end
                h.entry = h.vehicle ~= nil and FASFleet.byKey(FASFleet.vehicleKey(h.vehicle)) or nil
                h.vehicleName = h.entry ~= nil and h.entry.name or fullName(h.vehicle)
                if FASFleet.helperSeen[h.key] == nil then
                    FASFleet.helperSeen[h.key] = F.formatClock(F.now())
                end
                h.since = FASFleet.helperSeen[h.key]
                seen[h.key] = true
                table.insert(list, h)
            end
        end
        for key in pairs(FASFleet.helperSeen) do
            if not seen[key] then
                FASFleet.helperSeen[key] = nil
            end
        end
        F.sortBy(list, function(h) return F.lower(h.helper) end)
        return list
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: heavy damage, almost no fuel
---------------------------------------------------------------------------------------------------------------------

FASData.registerAlertSource("machines", function()
    local alerts = {}
    for _, e in ipairs(FASFleet.getAll()) do
        if e.damage ~= nil and e.damage > FASFleet.ALERT_DAMAGE then
            table.insert(alerts, {key = "mach_damage_" .. e.key, severity = FASData.SEVERITY_WARN, module = "machines",
                tab = "service", rowKey = e.key, icon = "wrench", order = -e.damage,
                title = T("mach_alertDamage", e.name),
                text = T("mach_alertDamageText", F.formatPercent(e.damage), F.formatMoney(e.repairPrice or 0))})
        end
        if e.isMotorized and e.fuel ~= nil and e.fuel < FASFleet.ALERT_FUEL then
            table.insert(alerts, {key = "mach_fuel_" .. e.key, severity = FASData.SEVERITY_WARN, module = "machines",
                tab = "attention", rowKey = e.key, icon = "fuel", order = e.fuel,
                title = T("mach_alertFuel", e.name),
                text = T("mach_alertFuelText", F.formatPercent(e.fuel), F.formatVolume(e.fuelLiters or 0))})
        end
    end
    return alerts
end)


---------------------------------------------------------------------------------------------------------------------
-- Workshops: repair and repaint only where the game allows them (a workshop or the dealer), unless the player's
-- setting "serviceAnywhere" says otherwise. The game's own test: a workshop placeable (spec_workshop) has a
-- VehicleSellingPoint whose sell area keeps the vehicles standing in it; determineCurrentVehicles() lists the farm's
-- machines there (objects/VehicleSellingPoint.lua:123-170, placeables/specializations/PlaceableWorkshop.lua:28-35,
-- verified). The dealer is a workshop too ("open dealer options"). Fallback: within WORKSHOP_RANGE m of its sell
-- trigger or player trigger. Mobile workshops (vehicles with spec_workshop.sellingPoint): unverified, same test.
---------------------------------------------------------------------------------------------------------------------

FASFleet.WORKSHOP_RANGE = 25

function FASFleet.getWorkshops()
    return FASData.cached("machines.workshops", 5000, function()
        local list = {}
        local function add(owner, point)
            if point ~= nil then
                local node = point.sellTriggerNode or point.playerTrigger
                local x, z
                if node ~= nil and getWorldTranslation ~= nil then
                    local wx, _, wz = getWorldTranslation(node)
                    x, z = wx, wz
                end
                local name = owner.getName ~= nil and owner:getName() or nil
                if (name == nil or name == "") and owner.getFullName ~= nil then
                    name = owner:getFullName()
                end
                table.insert(list, {owner = owner, point = point, name = name or "?", x = x, z = z})
            end
        end
        for _, placeable in ipairs(FASData.getPlaceables()) do
            local spec = placeable.spec_workshop
            if spec ~= nil then
                add(placeable, spec.sellingPoint)
            end
        end
        for _, vehicle in ipairs(FASData.getVehicles()) do
            local spec = vehicle.spec_workshop
            if spec ~= nil then
                add(vehicle, spec.sellingPoint)
            end
        end
        return list
    end)
end

-- the workshop the machine (or the machine it hangs on) stands in, or nil
function FASFleet.getWorkshop(vehicle)
    if vehicle == nil then
        return nil
    end
    local root = vehicle.rootVehicle or vehicle
    local vx, vz
    if root.rootNode ~= nil and getWorldTranslation ~= nil then
        local x, _, z = getWorldTranslation(root.rootNode)
        vx, vz = x, z
    end
    for _, workshop in ipairs(FASFleet.getWorkshops()) do
        local point = workshop.point
        if point.determineCurrentVehicles ~= nil then
            for _, v in ipairs(point:determineCurrentVehicles() or {}) do
                if v == vehicle or v == root or v.rootVehicle == root then
                    return workshop
                end
            end
        end
        if workshop.x ~= nil and vx ~= nil and FarmAssist.distance(vx, vz, workshop.x, workshop.z) <= FASFleet.WORKSHOP_RANGE then
            return workshop
        end
    end
    return nil
end

-- may this machine be repaired / repainted from the window? true + workshop (or nil when anywhere is allowed)
function FASFleet.canService(vehicle)
    local workshop = FASFleet.getWorkshop(vehicle)
    if workshop ~= nil then
        return true, workshop
    end
    local settings = FarmAssist.settings or {}
    return settings.serviceAnywhere == true, nil
end
