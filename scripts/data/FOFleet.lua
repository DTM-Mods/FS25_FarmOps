-- FOFleet: the farm's own machines (vehicles and implements; no pallets, no big bags, no vehicles borrowed for a
-- contract), the farm's running AI helpers, and the "machines" alert source (heavy damage, almost no fuel).
--   FOFleet.getAll()          {{key, vehicle, name, image, category, damage, wear, fuel, value, ...}, ...} (shared interface)
--   FOFleet.readFarm(farmId)  the same for any farm, not cached (the server's daily samplers)
--   FOFleet.byKey(key)        one entry or nil
--   FOFleet.getHelpers()      the farm's running AI helper jobs {{key, job, helper, vehicle, entry, description, since,
--                             fieldId, fieldName, contract}}
--   FOFleet.statusText(e) / FOFleet.statusColor(e) / FOFleet.levelRole(value, invert)
--   FOFleet.caps(e)           what a machine can do: {kinds, width, speed, powerHp, neededHp, isTractor, isCombine,
--                             selfPropelled, fuelLph, estimated = {width, speed, power}}
--   FOFleet.availability(e)   "free" | "attached" | "driven" | "helper" | "damaged"   (FOFleet.isFree(e))
--   FOFleet.locate(e)         where it is: {kind = "field" | "workshop" | "building" | "farmland" | "open" | "unknown",
--                             text, fieldId, distance (m from the player), direction ("N" ...)}
--   FOFleet.matchJob(kind, areaHa, list)  the best own machine set for a kind of work: implement + tractor, width,
--                             speed, rate (ha/h), hours, fuel, costs (see the job matcher section)
-- Entry fields: key, uid (the game's unique id), farmId, vehicle, name, image, category, categoryName, storeItem, damage,
-- wear, dirt (0..1 or nil when the machine has no such part), fuel (0..1 or nil), fuelLiters, fuelCapacity, isMotorized,
-- hours, ageMonths, value, price, upkeep (per day), leasePerDay, leasePerHour, dailyCost, repairPrice, repaintPrice,
-- isLeased, isAI (= isAIActive), isControlled, controller, rootVehicle, attachedTo (name of the machine it hangs on),
-- rootKey, implements, status ("helper" | "inUse" | "attached" | "leased" | "idle"), job, x, z.
--
-- Game functions and fields used (line numbers of the stripped FS25 game source, gs/dataS/scripts/...):
--   g_currentMission.vehicleSystem.vehicles (FOData.getVehicles)       vehicles/VehicleSystem.lua:22            verified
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
--     (a client gets no unique id over the network, Vehicle:writeStream 1702; VehicleSystem:addVehicle 233 gives it a
--     random one of its own: fine for row keys, not for the server's logs -> FOFleetLog maps them)      verified
-- Capabilities, location and the job matcher (all read-only):
--   vehicle.spec_workArea.workAreas[i].type, g_workAreaTypeManager:getWorkAreaTypeNameByIndex(i)
--                                                                        WorkArea.lua:106-147, WorkAreaTypeManager.lua:64 verified
--   work area names (CULTIVATOR, PLOW, SOWINGMACHINE, SPRAYER, WEEDER, ROLLER, MOWER, CUTTER, ...)  e.g. Plow.lua:40  verified
--   vehicle:getAIWorkAreaWidth() (m)                                     WorkArea.lua:616                         verified
--   vehicle:getFillUnitSupportsFillType(i, fillType), spec_fillUnit.fillUnits  FillUnit.lua:970               verified
--   vehicle.speedLimit (km/h, the working speed of an implement)          Vehicle.lua:1049                         verified
--   spec_motorized.motor.peakMotorPower (kW)                             VehicleMotor.lua:239-271                 verified
--   storeItem.configurations.motor[id].power / storeItem.specs.power (hp)  Motorized.lua:3724-3748               verified
--   storeItem.specs.neededPower.base (hp), specs.workingWidth (m); specs are only there once loaded:
--     StoreItemUtil.loadSpecsFromXML(storeItem) (what the shop does)    StoreItemUtil.lua:215, PowerConsumer.lua:500 verified
--   spec_powerConsumer.neededMaxPtoPower (kW at the PTO)                 PowerConsumer.lua:197                    verified
--   spec_motorized.consumersByFillTypeName.DIESEL.usage (l/ms), missionInfo.fuelUsage 1-3  Motorized.lua:1930, 2183 verified
--   g_currentMission.economyManager:getCostPerLiter(fillType)            Motorized.lua:2214                       verified
--   helper wage 0.0005 per ms x EconomyManager.getCostMultiplier()       AIJobFieldWork.lua:282, AIJob.lua:171    verified
--   spec_combine / spec_cutter / spec_attacherJoints / spec_attachable (tables of the specializations)          verified
--   g_farmlandManager:getFarmlandIdAtWorldPosition(x, z)                 FarmlandManager.lua:421                  verified
--   job.positionAngleParameter:getPosition() (field work start point)  AIJobFieldWork.lua:35, 140                verified
-- The job matcher is an estimate: rate = width x working speed x efficiency (setting) / 10; attacher types and the
-- crop of a header are not checked.

FOFleet = {}
FOFleet.TTL = 2000
FOFleet.ALERT_DAMAGE = 0.6      -- alert: damage over 60 %
FOFleet.ALERT_FUEL = 0.1        -- alert: fuel under 10 % (motorized machines only)
FOFleet.ATTENTION_DAMAGE = 0.3  -- Machines > Attention
FOFleet.ATTENTION_FUEL = 0.15
FOFleet.ATTENTION_DIRT = 0.7
FOFleet.helperSeen = {}         -- job key -> game time ("08:25") this PC first saw the helper working

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local FUELS = {"DIESEL", "ELECTRICCHARGE", "METHANE"}

-- the same key the Map module uses for its machine rows (links between the two)
function FOFleet.vehicleKey(vehicle)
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

FOFleet.isOwnMachine = isOwnMachine
FOFleet.readFuel = readFuel
FOFleet.fullName = fullName

local function readVehicle(vehicle)
    local e = {key = FOFleet.vehicleKey(vehicle), vehicle = vehicle, name = fullName(vehicle)}
    e.uid = vehicle.getUniqueId ~= nil and vehicle:getUniqueId() or nil
    e.farmId = vehicle.getOwnerFarmId ~= nil and vehicle:getOwnerFarmId() or nil
    e.configFileName = vehicle.configFileName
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
        e.rootKey = FOFleet.vehicleKey(root)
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

-- every own machine of a farm (not cached; the window uses getAll), with each machine's implements linked
function FOFleet.readFarm(farmId)
    local list, byKey = {}, {}
    if farmId == nil or farmId <= 0 then
        return list, byKey
    end
    for _, vehicle in ipairs(FOData.getVehicles()) do
        if isOwnMachine(vehicle, farmId) then
            table.insert(list, readVehicle(vehicle))
        end
    end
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
    return list, byKey
end

function FOFleet.getAll()
    return FOData.cached("fleet.all", FOFleet.TTL, function()
        local list, byKey = FOFleet.readFarm(F.getFarmId())
        FOFleet.index = byKey
        return list
    end)
end

function FOFleet.byKey(key)
    FOFleet.getAll()
    return FOFleet.index ~= nil and FOFleet.index[key] or nil
end

function FOFleet.statusText(e)
    if e.status == "attached" then
        return T("mach_status_attached", e.attachedTo or "?")
    end
    return T("mach_status_" .. tostring(e.status))
end

local STATUS_COLOR = {helper = "violet", inUse = "good", attached = "info", leased = "accent", idle = "faint"}
function FOFleet.statusColor(e)
    return STATUS_COLOR[e.status] or "dim"
end

-- colour role of a 0..1 level: damage/wear/dirt (high = bad) or fuel (invert: low = bad)
function FOFleet.levelRole(value, invert)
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
function FOFleet.problems(e)
    local list = {}
    if e.damage ~= nil and e.damage > FOFleet.ATTENTION_DAMAGE then
        table.insert(list, {kind = "damage", text = T("mach_reasonDamage", F.formatPercent(e.damage)),
                            severity = e.damage > FOFleet.ALERT_DAMAGE and 3 or 2, order = e.damage})
    end
    if e.isMotorized and e.fuel ~= nil and e.fuel < FOFleet.ATTENTION_FUEL then
        table.insert(list, {kind = "fuel", text = T("mach_reasonFuel", F.formatPercent(e.fuel)),
                            severity = e.fuel < FOFleet.ALERT_FUEL and 3 or 2, order = 1 - e.fuel})
    end
    if e.dirt ~= nil and e.dirt > FOFleet.ATTENTION_DIRT then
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

-- the field a world position lies on (its farmland's field) or nil
function FOFleet.fieldAt(x, z)
    if x == nil or z == nil or g_farmlandManager == nil or g_farmlandManager.getFarmlandIdAtWorldPosition == nil then
        return nil
    end
    local farmlandId = g_farmlandManager:getFarmlandIdAtWorldPosition(x, z)
    if farmlandId == nil or farmlandId == 0 or FOFields == nil or FOFields.byFarmland == nil then
        return nil, farmlandId
    end
    return FOFields.byFarmland(farmlandId), farmlandId
end

-- where a helper job works: its start point (field work) or the machine; fills h.fieldId, h.fieldName, h.contract
function FOFleet.jobPlace(job, h)
    local x, z
    local p = job ~= nil and job.positionAngleParameter or nil
    if p ~= nil and p.getPosition ~= nil then
        x, z = p:getPosition()
    end
    if (x == nil or z == nil) and h.vehicle ~= nil and h.vehicle.rootNode ~= nil and getWorldTranslation ~= nil then
        local wx, _, wz = getWorldTranslation(h.vehicle.rootNode)
        x, z = wx, wz
    end
    local info = FOFleet.fieldAt(x, z)
    if info ~= nil then
        h.fieldId = info.id
        h.fieldName = info.name
        if FOContracts ~= nil and FOContracts.getActive ~= nil then
            for _, c in ipairs(FOContracts.getActive()) do
                if c.fieldId ~= nil and c.fieldId == info.id then
                    h.contract = c
                end
            end
        end
    end
    return h
end

function FOFleet.getHelpers()
    return FOData.cached("fleet.helpers", FOFleet.TTL, function()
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
                    for _, e in ipairs(FOFleet.getAll()) do
                        if e.job == job and e.rootVehicle == nil then
                            h.vehicle = e.vehicle
                        end
                    end
                end
                h.entry = h.vehicle ~= nil and FOFleet.byKey(FOFleet.vehicleKey(h.vehicle)) or nil
                h.vehicleName = h.entry ~= nil and h.entry.name or fullName(h.vehicle)
                FOFleet.jobPlace(job, h)
                if FOFleet.helperSeen[h.key] == nil then
                    FOFleet.helperSeen[h.key] = F.formatClock(F.now())
                end
                h.since = FOFleet.helperSeen[h.key]
                seen[h.key] = true
                table.insert(list, h)
            end
        end
        for key in pairs(FOFleet.helperSeen) do
            if not seen[key] then
                FOFleet.helperSeen[key] = nil
            end
        end
        F.sortBy(list, function(h) return F.lower(h.helper) end)
        return list
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Alerts: heavy damage, almost no fuel
---------------------------------------------------------------------------------------------------------------------

FOData.registerAlertSource("machines", function()
    local alerts = {}
    for _, e in ipairs(FOFleet.getAll()) do
        if e.damage ~= nil and e.damage > FOFleet.ALERT_DAMAGE then
            table.insert(alerts, {key = "mach_damage_" .. e.key, severity = FOData.SEVERITY_WARN, module = "machines",
                tab = "service", rowKey = e.key, icon = "wrench", order = -e.damage,
                title = T("mach_alertDamage", e.name),
                text = T("mach_alertDamageText", F.formatPercent(e.damage), F.formatMoney(e.repairPrice or 0))})
        end
        if e.isMotorized and e.fuel ~= nil and e.fuel < FOFleet.ALERT_FUEL then
            table.insert(alerts, {key = "mach_fuel_" .. e.key, severity = FOData.SEVERITY_WARN, module = "machines",
                tab = "attention", rowKey = e.key, icon = "fuel", order = e.fuel,
                title = T("mach_alertFuel", e.name),
                text = T("mach_alertFuelText", F.formatPercent(e.fuel), F.formatVolume(e.fuelLiters or 0))})
        end
    end
    -- leased machines that cost leasing every day but were not used for a month (from the server's fleet log)
    if FOFleetLog ~= nil and FOFleetLog.addIdleLeaseAlerts ~= nil then
        FOFleetLog.addIdleLeaseAlerts(alerts)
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

FOFleet.WORKSHOP_RANGE = 25

function FOFleet.getWorkshops()
    return FOData.cached("machines.workshops", 5000, function()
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
        for _, placeable in ipairs(FOData.getPlaceables()) do
            local spec = placeable.spec_workshop
            if spec ~= nil then
                add(placeable, spec.sellingPoint)
            end
        end
        for _, vehicle in ipairs(FOData.getVehicles()) do
            local spec = vehicle.spec_workshop
            if spec ~= nil then
                add(vehicle, spec.sellingPoint)
            end
        end
        return list
    end)
end

-- the workshop the machine (or the machine it hangs on) stands in, or nil
function FOFleet.getWorkshop(vehicle)
    if vehicle == nil then
        return nil
    end
    local root = vehicle.rootVehicle or vehicle
    local vx, vz
    if root.rootNode ~= nil and getWorldTranslation ~= nil then
        local x, _, z = getWorldTranslation(root.rootNode)
        vx, vz = x, z
    end
    -- the vehicles in each workshop, read once for every machine of a list (the window asks for many at once)
    local inside = FOData.cached("machines.workshopVehicles", 1500, function()
        local map = {}
        for i, workshop in ipairs(FOFleet.getWorkshops()) do
            local point = workshop.point
            map[i] = point.determineCurrentVehicles ~= nil and (point:determineCurrentVehicles() or {}) or {}
        end
        return map
    end)
    for i, workshop in ipairs(FOFleet.getWorkshops()) do
        for _, v in ipairs(inside[i] or {}) do
            if v == vehicle or v == root or v.rootVehicle == root then
                return workshop
            end
        end
        if workshop.x ~= nil and vx ~= nil and FarmOps.distance(vx, vz, workshop.x, workshop.z) <= FOFleet.WORKSHOP_RANGE then
            return workshop
        end
    end
    return nil
end

-- may this machine be repaired / repainted from the window? true + workshop (or nil when anywhere is allowed)
function FOFleet.canService(vehicle)
    local workshop = FOFleet.getWorkshop(vehicle)
    if workshop ~= nil then
        return true, workshop
    end
    local settings = FarmOps.settings or {}
    return settings.serviceAnywhere == true, nil
end

---------------------------------------------------------------------------------------------------------------------
-- What a machine can do (read once per vehicle): kinds of field work, working width and speed, power
---------------------------------------------------------------------------------------------------------------------

-- kinds of field work (the first twelve are FOFields' work keys, so field jobs map straight onto them)
FOFleet.KINDS = {"harvest", "mow", "topping", "clear", "sow", "weed", "fertilize", "lime", "cultivate", "roll", "plow",
                 "stones", "tedder", "windrow", "bale"}
FOFleet.KIND_ICON = {harvest = "wheat", mow = "leaf", topping = "leaf", clear = "refresh", sow = "plus", weed = "leaf",
                     fertilize = "drop", lime = "drop", cultivate = "work", roll = "refresh", plow = "work",
                     stones = "warn", tedder = "leaf", windrow = "leaf", bale = "bale"}
-- the game's work area types (WorkAreaTypeManager names) and the kind of work they do
FOFleet.AREA_KIND = {CULTIVATOR = "cultivate", PLOW = "plow", SOWINGMACHINE = "sow", WEEDER = "weed", ROLLER = "roll",
                     STONEPICKER = "stones", MOWER = "mow", CUTTER = "harvest", FRUITPREPARER = "topping",
                     MULCHER = "clear", TEDDER = "tedder", WINDROWER = "windrow", BALER = "bale", SPRAYER = "fertilize"}
-- kinds that other types of machine can do too
FOFleet.KIND_ALSO = {clear = {"cultivate", "plow"}, topping = {"clear"}}
-- typical working speeds (km/h) and power needs (hp per metre of working width) when the machine does not tell
FOFleet.KIND_SPEED = {harvest = 8, mow = 15, topping = 10, clear = 12, sow = 12, weed = 15, fertilize = 15, lime = 15,
                      cultivate = 12, roll = 15, plow = 9, stones = 8, tedder = 15, windrow = 15, bale = 12}
FOFleet.KIND_HP_PER_M = {harvest = 0, mow = 25, topping = 30, clear = 30, sow = 30, weed = 15, fertilize = 6, lime = 6,
                         cultivate = 35, roll = 15, plow = 45, stones = 35, tedder = 10, windrow = 12, bale = 30}
FOFleet.DEFAULT_WIDTH = 3
FOFleet.KW_TO_HP = 1.36
FOFleet.LOAD_FACTOR = 0.7          -- average engine load at field work (fuel estimate)
FOFleet.HP_FUEL = 0.06             -- l/h per hp when the motor does not tell its consumption
FOFleet.HELPER_PRICE_PER_MS = 0.0005
FOFleet.capCache = setmetatable({}, {__mode = "k"})

FOSettings.register({key = "machJobEfficiency", kind = "choice", default = 0.8, choices = {0.6, 0.7, 0.8, 0.9},
    group = "machines", show = function(v) return string.format("%d %%", math.floor(v * 100 + 0.5)) end})

function FOFleet.efficiency()
    local v = FOSettings.get("machJobEfficiency")
    return type(v) == "number" and v > 0 and v or 0.8
end

local function areaTypeName(index)
    if index == nil or g_workAreaTypeManager == nil or g_workAreaTypeManager.getWorkAreaTypeNameByIndex == nil then
        return nil
    end
    local name = g_workAreaTypeManager:getWorkAreaTypeNameByIndex(index)
    return name ~= nil and string.upper(name) or nil
end
FOFleet.areaTypeName = areaTypeName

-- the store item's spec values (workingWidth, neededPower, power); loaded once like the shop does
local function storeSpecs(storeItem)
    if storeItem == nil then
        return {}
    end
    if storeItem.specs == nil and not storeItem.foSpecsTried and StoreItemUtil ~= nil and StoreItemUtil.loadSpecsFromXML ~= nil
        and storeItem.xmlFilename ~= nil then
        storeItem.foSpecsTried = true
        StoreItemUtil.loadSpecsFromXML(storeItem)
    end
    return storeItem.specs or {}
end
FOFleet.storeSpecs = storeSpecs

-- which fill types a sprayer / spreader takes: fertilize, lime and/or weed (herbicide)
local SPRAY_KINDS = {FERTILIZER = "fertilize", LIQUIDFERTILIZER = "fertilize", MANURE = "fertilize", LIQUIDMANURE = "fertilize",
                     DIGESTATE = "fertilize", LIME = "lime", HERBICIDE = "weed"}
local function sprayerKinds(vehicle, kinds)
    local spec = vehicle.spec_fillUnit
    local any = false
    if spec ~= nil and spec.fillUnits ~= nil and vehicle.getFillUnitSupportsFillType ~= nil then
        for name, kind in pairs(SPRAY_KINDS) do
            local fillType = fillTypeIndex(name)
            if fillType ~= nil then
                for i = 1, #spec.fillUnits do
                    if vehicle:getFillUnitSupportsFillType(i, fillType) then
                        kinds[kind] = true
                        any = true
                    end
                end
            end
        end
    end
    if not any then
        kinds.fertilize = true
    end
end

local function motorPowerHp(vehicle, storeItem, specs)
    local motor = vehicle.spec_motorized ~= nil and vehicle.spec_motorized.motor or nil
    if motor ~= nil and type(motor.peakMotorPower) == "number" and motor.peakMotorPower > 0 then
        return motor.peakMotorPower * FOFleet.KW_TO_HP
    end
    local configs = storeItem ~= nil and storeItem.configurations or nil
    local id = vehicle.configurations ~= nil and vehicle.configurations.motor or nil
    if configs ~= nil and configs.motor ~= nil and id ~= nil and configs.motor[id] ~= nil and configs.motor[id].power ~= nil then
        return configs.motor[id].power
    end
    return tonumber(specs.power)
end

local function neededPowerHp(vehicle, specs)
    local needed = specs.neededPower
    if type(needed) == "table" then
        local id = vehicle.configurations ~= nil and vehicle.configurations.powerConsumer or nil
        if id ~= nil and needed.config ~= nil and tonumber(needed.config[id]) ~= nil then
            return tonumber(needed.config[id])
        end
        if tonumber(needed.base) ~= nil then
            return tonumber(needed.base)
        end
    elseif tonumber(needed) ~= nil then
        return tonumber(needed)
    end
    local pc = vehicle.spec_powerConsumer
    if pc ~= nil and type(pc.neededMaxPtoPower) == "number" and pc.neededMaxPtoPower > 0 then
        return pc.neededMaxPtoPower * FOFleet.KW_TO_HP
    end
    return nil
end

local function fuelUsageFactor()
    local info = g_currentMission ~= nil and g_currentMission.missionInfo or nil
    local level = info ~= nil and info.fuelUsage or 2
    if level == 1 then
        return 1.0
    elseif level == 3 then
        return 2.5
    end
    return 1.5
end

-- liters per operating hour at field work (estimate from the motor's consumers)
local function fuelPerHour(vehicle, powerHp)
    local spec = vehicle.spec_motorized
    if spec == nil then
        return nil
    end
    local consumers = spec.consumersByFillTypeName
    local consumer = consumers ~= nil and (consumers.DIESEL or consumers.ELECTRICCHARGE or consumers.METHANE) or nil
    if consumer ~= nil and consumer.permanentConsumption ~= false and type(consumer.usage) == "number" and consumer.usage > 0 then
        return consumer.usage * 3600000 * fuelUsageFactor() * FOFleet.LOAD_FACTOR
    end
    if powerHp ~= nil then
        return powerHp * FOFleet.HP_FUEL * fuelUsageFactor()
    end
    return nil
end

local function isTractorCategory(categoryName)
    if categoryName == nil or categoryName == "?" then
        return true
    end
    return string.find(string.upper(categoryName), "TRACTOR", 1, true) ~= nil
end

local function readCaps(e)
    local vehicle = e.vehicle
    local c = {kinds = {}}
    local specs = storeSpecs(e.storeItem)
    local wa = vehicle.spec_workArea
    if wa ~= nil and wa.workAreas ~= nil then
        for _, area in pairs(wa.workAreas) do
            local name = areaTypeName(area.type)
            if name == "SPRAYER" then
                sprayerKinds(vehicle, c.kinds)
            elseif name ~= nil and FOFleet.AREA_KIND[name] ~= nil then
                c.kinds[FOFleet.AREA_KIND[name]] = true
            end
        end
    end
    if vehicle.spec_cutter ~= nil then
        c.kinds.harvest = true
    end
    c.isCombine = vehicle.spec_combine ~= nil
    c.isCutter = vehicle.spec_cutter ~= nil and not c.isCombine
    c.hasWork = next(c.kinds) ~= nil
    -- working width
    local width
    if wa ~= nil and vehicle.getAIWorkAreaWidth ~= nil then
        width = vehicle:getAIWorkAreaWidth()
    end
    if (width == nil or width <= 0) and tonumber(specs.workingWidth) ~= nil then
        width = tonumber(specs.workingWidth)
    end
    if width ~= nil and width > 0 then
        c.width = width
    end
    -- working speed (an implement's speed limit is its working speed)
    local speed = tonumber(vehicle.speedLimit)
    if speed ~= nil and speed > 0 and speed <= 50 then
        c.speed = speed
    end
    -- power
    if e.isMotorized then
        c.powerHp = motorPowerHp(vehicle, e.storeItem, specs)
        c.fuelLph = fuelPerHour(vehicle, c.powerHp)
        c.selfPropelled = c.hasWork or c.isCombine
        c.isTractor = not c.selfPropelled and vehicle.spec_attacherJoints ~= nil and isTractorCategory(e.categoryName)
    else
        c.neededHp = neededPowerHp(vehicle, specs)
    end
    return c
end

function FOFleet.caps(e)
    if e == nil or e.vehicle == nil then
        return {kinds = {}}
    end
    local c = FOFleet.capCache[e.vehicle]
    if c == nil then
        c = readCaps(e)
        FOFleet.capCache[e.vehicle] = c
    end
    return c
end

-- can this machine do this kind of work (itself, or as one of the machine types that also do it)?
function FOFleet.canDo(e, kind)
    local c = FOFleet.caps(e)
    if c.kinds[kind] then
        return true
    end
    for _, other in ipairs(FOFleet.KIND_ALSO[kind] or {}) do
        if c.kinds[other] then
            return true
        end
    end
    return false
end

-- "Tractor 305 hp" / "Plow · 3.0 m" / "Combine" / "Other"
function FOFleet.roleText(e)
    local c = FOFleet.caps(e)
    if c.isCombine then
        return T("mach_role_combine")
    elseif c.isTractor then
        return c.powerHp ~= nil and T("mach_role_tractorHp", math.floor(c.powerHp + 0.5)) or T("mach_role_tractor")
    end
    local kinds = {}
    for _, kind in ipairs(FOFleet.KINDS) do
        if c.kinds[kind] then
            table.insert(kinds, T("mach_kind_" .. kind))
        end
    end
    local text = #kinds > 0 and table.concat(kinds, ", ") or (e.isMotorized and T("mach_role_vehicle") or T("mach_role_other"))
    if c.width ~= nil and #kinds > 0 then
        text = text .. "  ·  " .. string.format("%.1f m", c.width)
    end
    return text
end

---------------------------------------------------------------------------------------------------------------------
-- Availability: free, hitched to a free machine, driven, with a helper, too damaged
---------------------------------------------------------------------------------------------------------------------

function FOFleet.availability(e)
    if e.isAI then
        return "helper"
    elseif e.isControlled or e.rootControlled then
        return "driven"
    elseif e.damage ~= nil and e.damage >= FOFleet.ALERT_DAMAGE then
        return "damaged"
    elseif e.attachedTo ~= nil then
        return "attached"
    end
    return "free"
end

function FOFleet.isFree(e)
    local a = FOFleet.availability(e)
    return a == "free" or a == "attached"
end

local AVAIL_COLOR = {free = "good", attached = "info", driven = "accent", helper = "violet", damaged = "bad"}
function FOFleet.availabilityColor(a)
    return AVAIL_COLOR[a] or "dim"
end

-- the helpers of the farm by machine key (the machine and its implements)
function FOFleet.helpersByMachine()
    local byKey = {}
    for _, h in ipairs(FOFleet.getHelpers()) do
        if h.entry ~= nil then
            byKey[h.entry.key] = h
            for _, child in ipairs(h.entry.implements or {}) do
                byKey[child.key] = h
            end
        end
    end
    return byKey
end

-- what the machine is doing right now ("tasks"): helper job, who drives it, which machine it hangs on
function FOFleet.taskText(e, helpersByKey)
    local h = helpersByKey ~= nil and (helpersByKey[e.key] or (e.rootKey ~= nil and helpersByKey[e.rootKey])) or nil
    if h ~= nil then
        local text = h.helper .. ": " .. h.description
        if h.fieldName ~= nil then
            text = text .. "  ·  " .. T("ui_field", tostring(h.fieldName))
        end
        if h.contract ~= nil then
            text = text .. "  ·  " .. tostring(h.contract.title)
        end
        return text, "violet"
    end
    if e.isAI then
        return T("mach_status_helper"), "violet"
    elseif (e.isControlled or e.rootControlled) and e.controller ~= nil and e.controller ~= "" then
        return T("mach_inUseBy", e.controller), "accent"
    elseif e.isControlled or e.rootControlled then
        return T("mach_status_inUse"), "accent"
    elseif e.attachedTo ~= nil then
        return T("mach_status_attached", e.attachedTo), "info"
    end
    return "-", "faint"
end

---------------------------------------------------------------------------------------------------------------------
-- Location: on which field, at which building, how far from the player
---------------------------------------------------------------------------------------------------------------------

FOFleet.BUILDING_RANGE = 60
local DIRECTIONS = {"N", "NE", "E", "SE", "S", "SW", "W", "NW"}

-- compass direction from (x1, z1) to (x2, z2); north is -z on the game's maps
function FOFleet.direction(x1, z1, x2, z2)
    if x1 == nil or x2 == nil or z1 == nil or z2 == nil then
        return nil
    end
    local dx, dz = x2 - x1, z2 - z1
    if math.abs(dx) < 1 and math.abs(dz) < 1 then
        return nil
    end
    local angle = math.deg(math.atan2(dx, -dz))
    if angle < 0 then
        angle = angle + 360
    end
    return DIRECTIONS[math.floor((angle + 22.5) / 45) % 8 + 1]
end

local function nearestBuilding(x, z, farmId)
    local best, bestDist
    for _, placeable in ipairs(FOData.getPlaceables()) do
        local owner = placeable.getOwnerFarmId ~= nil and placeable:getOwnerFarmId() or nil
        if owner == farmId then
            local px, pz = FOData.getPlaceablePosition(placeable)
            local d = F.distance(x, z, px, pz)
            if d ~= nil and d <= FOFleet.BUILDING_RANGE and (bestDist == nil or d < bestDist) then
                best, bestDist = placeable, d
            end
        end
    end
    return best
end

-- where a machine is (an implement: where its tractor is); px, pz = from where to measure (default: the player)
function FOFleet.locate(e, px, pz)
    local x, z = e.x, e.z
    local root = e.rootKey ~= nil and FOFleet.byKey(e.rootKey) or nil
    if root ~= nil and root.x ~= nil then
        x, z = root.x, root.z
    end
    local place = {kind = "unknown", text = T("mach_place_unknown")}
    if x == nil or z == nil then
        return place
    end
    place.x, place.z = x, z
    local info, farmlandId = FOFleet.fieldAt(x, z)
    local onField = false
    if info ~= nil and FOFields ~= nil and FOFields.readGround ~= nil then
        local point = FOFields.readGround(x, z, {})
        onField = point.groundType ~= nil and not (FieldGroundType ~= nil and point.groundType == FieldGroundType.NONE)
    end
    local workshop = FOFleet.getWorkshop(e.vehicle)
    if onField then
        place.kind, place.fieldId = "field", info.id
        place.text = T("mach_place_field", tostring(info.name))
    elseif workshop ~= nil then
        place.kind, place.text = "workshop", T("mach_place_at", tostring(workshop.name))
    else
        local building = nearestBuilding(x, z, e.farmId or F.getFarmId())
        if building ~= nil then
            place.kind, place.text = "building", T("mach_place_at", FOData.getPlaceableName(building))
        elseif info ~= nil then
            place.kind, place.fieldId = "farmland", info.id
            place.text = T("mach_place_near", tostring(info.name))
        elseif farmlandId ~= nil and farmlandId > 0 then
            place.kind, place.text = "farmland", T("mach_place_farmland", tostring(farmlandId))
        else
            place.kind, place.text = "open", T("mach_place_open")
        end
    end
    local fromX, fromZ = px, pz
    if fromX == nil then
        fromX, fromZ = F.getPlayerPosition()
    end
    place.distance = F.distance(fromX, fromZ, x, z)
    place.direction = FOFleet.direction(fromX, fromZ, x, z)
    return place
end

-- the machine's map marker (its own or its tractor's): for "set as map target"
function FOFleet.getHotspot(e)
    for _, v in ipairs({e.vehicle, e.rootVehicle or false}) do
        if v and v.getMapHotspot ~= nil then
            local hotspot = v:getMapHotspot()
            if hotspot ~= nil then
                return hotspot
            end
        end
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Job matcher: the best own machine set for a kind of work and an area, with hours, fuel and costs
---------------------------------------------------------------------------------------------------------------------

function FOFleet.dieselPrice()
    local diesel = fillTypeIndex("DIESEL")
    local economy = g_currentMission ~= nil and g_currentMission.economyManager or nil
    if diesel ~= nil and economy ~= nil and economy.getCostPerLiter ~= nil then
        local price = economy:getCostPerLiter(diesel)
        if type(price) == "number" and price > 0 then
            return price
        end
    end
    if diesel ~= nil and g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeByIndex ~= nil then
        local ft = g_fillTypeManager:getFillTypeByIndex(diesel)
        if ft ~= nil and type(ft.pricePerLiter) == "number" and ft.pricePerLiter > 0 then
            return ft.pricePerLiter
        end
    end
    return 1.5
end

-- what a helper costs per operating hour (the game's field work rate)
function FOFleet.helperWagePerHour()
    local multiplier = 1
    if EconomyManager ~= nil and EconomyManager.getCostMultiplier ~= nil then
        multiplier = EconomyManager.getCostMultiplier() or 1
    end
    return FOFleet.HELPER_PRICE_PER_MS * 3600000 * multiplier
end

function FOFleet.byKeyIn(list, key)
    for _, e in ipairs(list) do
        if e.key == key then
            return e
        end
    end
    return nil
end

-- the powered machine of a set: its fuel per hour (measured by the fleet log when it can, else estimated)
local function setFuelPerHour(powered)
    if powered == nil then
        return nil, true
    end
    if FOFleetLog ~= nil and FOFleetLog.fuelPerHour ~= nil then
        local measured = FOFleetLog.fuelPerHour(powered)
        if measured ~= nil then
            return measured, false
        end
    end
    return FOFleet.caps(powered).fuelLph, true
end

local function needOf(kind, c)
    if c.neededHp ~= nil then
        return c.neededHp, false
    end
    return (c.width or FOFleet.DEFAULT_WIDTH) * (FOFleet.KIND_HP_PER_M[kind] or 25), true
end

local function powerOf(e)
    return FOFleet.caps(e).powerHp or 0
end

-- the tractor for an implement: its own one when free and strong enough, else the smallest free one that is strong
-- enough, else the strongest free one (too weak), else a busy one
local function pickTractor(implement, need, list)
    local own = implement.rootKey ~= nil and FOFleet.byKeyIn(list, implement.rootKey) or nil
    if own ~= nil and FOFleet.caps(own).isTractor and FOFleet.isFree(own) and powerOf(own) >= need then
        return own, false
    end
    -- an implement that works right now stays with its machine
    local a = FOFleet.availability(implement)
    if own ~= nil and (a == "driven" or a == "helper") then
        return own, powerOf(own) > 0 and powerOf(own) < need
    end
    local best, strongest, busy
    for _, e in ipairs(list) do
        if FOFleet.caps(e).isTractor and e.rootKey == nil then
            local p = powerOf(e)
            if FOFleet.isFree(e) then
                if p >= need and (best == nil or p < powerOf(best)) then
                    best = e
                end
                if strongest == nil or p > powerOf(strongest) then
                    strongest = e
                end
            elseif p >= need and (busy == nil or p < powerOf(busy)) then
                busy = e
            end
        end
    end
    if best ~= nil then
        return best, false
    elseif strongest ~= nil then
        return strongest, true
    end
    return busy, false
end

local function pickCombine(cutter, list)
    local own = cutter.rootKey ~= nil and FOFleet.byKeyIn(list, cutter.rootKey) or nil
    if own ~= nil and FOFleet.caps(own).isCombine then
        return own
    end
    local free, busy
    for _, e in ipairs(list) do
        local c = FOFleet.caps(e)
        if c.isCombine and not c.kinds.harvest then
            if FOFleet.isFree(e) then
                free = free or e
            else
                busy = busy or e
            end
        end
    end
    return free or busy
end

-- one machine set: an implement (+ tractor or combine) or a self-propelled machine
local function buildSet(kind, areaHa, machine, list)
    local c = FOFleet.caps(machine)
    local set = {kind = kind, implement = machine, estimated = false}
    local powered = machine
    if c.isCutter then
        set.tractor = pickCombine(machine, list)
        powered = set.tractor
        if set.tractor == nil then
            set.reason = "noCombine"
        end
    elseif not machine.isMotorized then
        local need, guessed = needOf(kind, c)
        set.needHp = need
        set.estimated = guessed
        set.tractor, set.weak = pickTractor(machine, need, list)
        powered = set.tractor
        if set.tractor == nil then
            set.reason = "noTractor"
        end
    end
    set.width = c.width or FOFleet.DEFAULT_WIDTH
    set.speed = c.speed or FOFleet.KIND_SPEED[kind] or 10
    if powered ~= nil and powered ~= machine then
        local pc = FOFleet.caps(powered)
        if pc.speed ~= nil and pc.speed < set.speed then
            set.speed = pc.speed
        end
    end
    set.estimated = set.estimated or c.width == nil or c.speed == nil
    set.rate = set.width * set.speed * FOFleet.efficiency() / 10
    set.ok = set.reason == nil
    local function busy(e)
        local a = e ~= nil and FOFleet.availability(e) or nil
        return a == "driven" or a == "helper"
    end
    set.busy = busy(machine) or busy(set.tractor)
    set.damaged = (machine.damage or 0) >= FOFleet.ALERT_DAMAGE
        or (set.tractor ~= nil and (set.tractor.damage or 0) >= FOFleet.ALERT_DAMAGE)
    set.free = set.ok and not set.busy and not set.damaged
    set.powered = powered
    if areaHa ~= nil and areaHa > 0 and set.rate > 0 then
        set.areaHa = areaHa
        set.hours = areaHa / set.rate
    end
    local lph, guessedFuel = setFuelPerHour(powered)
    set.fuelPerHour = lph
    set.fuelEstimated = guessedFuel
    if set.hours ~= nil and lph ~= nil then
        set.fuelLiters = set.hours * lph
        set.fuelCost = set.fuelLiters * FOFleet.dieselPrice()
    end
    if set.hours ~= nil then
        set.wage = set.hours * FOFleet.helperWagePerHour()
    end
    local names = {}
    if set.tractor ~= nil and set.tractor ~= machine then
        table.insert(names, set.tractor.name)
    end
    table.insert(names, machine.name)
    set.names = table.concat(names, " + ")
    return set
end

-- order of sets: ready and strong enough, free but weak, busy, missing a machine; then the fastest
local function setScore(set)
    local score = 0
    if not set.ok then
        score = 40000
    elseif set.busy then
        score = 30000
    elseif set.damaged then
        score = 20000
    elseif set.weak then
        score = 10000
    end
    return score + (set.rate > 0 and 1000 / set.rate or 999)
end

-- the best set for a kind of work over an area (ha, may be nil). Returns the best set ({ok = false, reason} when the
-- farm has nothing for it), with .sets (every set, best first), .count and .freeCount
function FOFleet.matchJob(kind, areaHa, list)
    list = list or FOFleet.getAll()
    local sets = {}
    for _, e in ipairs(list) do
        if FOFleet.canDo(e, kind) then
            table.insert(sets, buildSet(kind, areaHa, e, list))
        end
    end
    if #sets == 0 then
        return {ok = false, reason = "noImplement", kind = kind, sets = sets, count = 0, freeCount = 0}
    end
    F.sortBy(sets, setScore)
    local best = sets[1]
    best.sets = sets
    best.count = #sets
    best.freeCount = 0
    for _, set in ipairs(sets) do
        if set.free and not set.weak then
            best.freeCount = best.freeCount + 1
        end
    end
    return best
end

-- the state of a set as a short text and a colour ("Ready", "In use", "Tractor too weak", "No tractor", ...)
function FOFleet.setProblem(set)
    if set == nil then
        return T("mach_job_noImplement"), "bad"
    elseif not set.ok then
        return T("mach_job_" .. tostring(set.reason or "noImplement")), "bad"
    elseif set.busy then
        return T("mach_job_busy"), "warn"
    elseif set.damaged then
        return T("mach_job_damaged"), "warn"
    elseif set.weak then
        return T("mach_job_weak"), "warn"
    end
    return T("mach_job_ready"), "good"
end
