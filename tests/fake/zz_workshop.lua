-- A workshop placeable for the offline tests: the game's VehicleSellingPoint keeps the vehicles in its sell area
-- (determineCurrentVehicles). It stands next to the machines at x 20 / z 40 and holds the first of them.
local workshop = {spec_workshop = {}}
function workshop:getName() return "Farm workshop" end
function workshop:getOwnerFarmId() return 1 end
workshop.spec_workshop.sellingPoint = {
    sellTriggerNode = {x = 400, z = 400},
    determineCurrentVehicles = function(self)
        local list = {}
        for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
            if v.rootNode ~= nil and v.rootNode.x == 20 and v.rootNode.z == 40 then
                list[#list + 1] = v
            end
        end
        return list
    end,
}
table.insert(g_currentMission.placeableSystem.placeables, workshop)
fakeWorkshop = workshop
