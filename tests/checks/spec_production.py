# Spec checks of the Production module (docs/specs/production.md, PROD-...). Runs inside tests/test_offline.py with its
# globals (lua, check, ...). The fakes (tests/fake/production.lua): farm 1 has a grain mill (wheat flour on and running,
# barley flour off; flour distributed), a bakery (bread waits for sugar, flat bread runs; both share the throughput; bread
# comes out as pallets) and a sugar mill whose sugar store is full; farm 2's sawmill must not show. The in-game month has
# 3 days (timeAdjustment 1/3): 72 in-game hours.
# Every block builds the tabs with its own ctx and puts back what it changed; the checks are collected in Lua (ck).

_HMP_LUA = r"""
SPEC_HMP = SPEC_HMP or {}
local H = SPEC_HMP
function H.tab(moduleId, tabId)
    for _, t in ipairs(FarmOps.getModule(moduleId).tabs) do
        if t.id == tabId then return t end
    end
end
function H.ctx(state)
    local log = {opened = {}, toasts = {}, confirms = {}, asks = {}}
    local c = {state = state or {}, farmId = FarmOps.getFarmId(), now = FarmOps.now(), log = log}
    c.open = function(m, t, r) log.opened[#log.opened + 1] = {m = m, t = t, r = r} end
    c.toast = function(text, color) log.toasts[#log.toasts + 1] = {text = text, color = color} end
    c.confirm = function(text, fn) log.confirms[#log.confirms + 1] = {text = text, fn = fn} end
    c.askText = function(prompt, default, fn) log.asks[#log.asks + 1] = {prompt = prompt, default = default, fn = fn} end
    c.refresh = function() FOData.invalidate() end
    return c
end
function H.build(moduleId, tabId, state)
    FOData.invalidate()
    local c = H.ctx(state)
    return H.tab(moduleId, tabId).build(c), c
end
function H.row(view, key)
    for _, r in ipairs(view.rows or {}) do
        if r.key == key then return r end
    end
end
function H.text(v)
    if type(v) == "table" then return v.text end
    return v
end
function H.line(d, label)
    for _, l in ipairs(d ~= nil and d.lines or {}) do
        if l.label == label then return l end
    end
end
function H.lastToast(c)
    local t = c.log.toasts[#c.log.toasts]
    return t ~= nil and t.text or nil
end
function H.has(list, value)
    for _, v in ipairs(list) do
        if v == value then return true end
    end
    return false
end
function H.keys(view)
    local k = {}
    for _, r in ipairs(view.rows or {}) do k[#k + 1] = r.key end
    table.sort(k)
    return table.concat(k, ",")
end
function H.ft(name)
    return g_fillTypeManager:getFillTypeIndexByName(name)
end
-- a production point of the test's own (removed again with H.removePoint): recipes {id, name, inputs = {names},
-- outputs = {names}, on}, one cycle per minute, no running costs
function H.addPoint(name, recipes, levels)
    local placeable = {uniqueId = "spec_" .. name, name = name, ownerFarmId = 1, rootNode = {x = 950, z = 950}}
    function placeable:getName() return self.name end
    function placeable:getOwnerFarmId() return self.ownerFarmId end
    function placeable:getUniqueId() return self.uniqueId end
    local storage = {fillLevels = {}, capacities = {}, capacity = 100000}
    for n, l in pairs(levels or {}) do storage.fillLevels[H.ft(n)] = l end
    function storage:getFillLevel(i) return self.fillLevels[i] or 0 end
    function storage:getFillLevels() return self.fillLevels end
    function storage:getCapacity(i) return self.capacities[i] or self.capacity end
    local pp = {owningPlaceable = placeable, productions = {}, activeProductions = {}, storage = storage, inputFillTypeIds = {},
                outputFillTypeIds = {}, sharedThroughputCapacity = true}
    local S = ProductionPoint.PROD_STATUS
    for _, r in ipairs(recipes) do
        local p = {id = r.id, name = r.name, inputs = {}, outputs = {}, cyclesPerMinute = 1, costsPerActiveMinute = 0,
                   status = r.on and S.RUNNING or S.INACTIVE}
        for _, n in ipairs(r.inputs) do
            table.insert(p.inputs, {type = H.ft(n), amount = 1})
            pp.inputFillTypeIds[H.ft(n)] = true
        end
        for _, n in ipairs(r.outputs) do
            table.insert(p.outputs, {type = H.ft(n), amount = 1})
            pp.outputFillTypeIds[H.ft(n)] = true
        end
        table.insert(pp.productions, p)
        if r.on then table.insert(pp.activeProductions, p) end
    end
    function pp:getName() return placeable.name end
    function pp:getOwnerFarmId() return placeable.ownerFarmId end
    placeable.spec_productionPoint = {productionPoint = pp}
    table.insert(fakeProductionPoints, pp)
    FOData.invalidate()
    return pp
end
function H.removePoint(pp)
    for i = #fakeProductionPoints, 1, -1 do
        if fakeProductionPoints[i] == pp then table.remove(fakeProductionPoints, i) end
    end
    FOData.invalidate()
end
"""
lua.execute(_HMP_LUA)


def _hmp_run(name, code):
    """runs a Lua block with ck(cond, message, detail); a Lua error is one failed check"""
    try:
        res = lua.eval("(function() local R = {} local function ck(c, m, d) R[#R + 1] = {ok = c and true or false, m = m, "
                       "d = tostring(d)} end local H, T, F = SPEC_HMP, FarmOps.text, FarmOps " + code + " return R end)()")
    except Exception as e:  # a block that breaks: one failure, the other blocks still run
        check(False, f"{name}: the check block runs", str(e).splitlines()[0][:300])
        return
    for i in range(1, len(res) + 1):
        r = res[i]
        check(bool(r.ok), r.m, r.d)


# ---------------------------------------------------------------------------------------------------------------------
# the readers: own points, prices, rates, shared throughput
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production readers", r"""
    FOData.invalidate()
    local names = {}
    for _, p in ipairs(FOProduction.getPlants()) do names[#names + 1] = p.name end
    ck(table.concat(names, ",") == "Bakery,Grain Mill,Sugar Mill", "PROD-003 only the farm's own production points (not farm 2's sawmill)",
       table.concat(names, ","))
    local view = H.build("production", "plants")
    ck(H.keys(view) == "ppfake_bakery,ppfake_mill,ppfake_sugarmill", "PROD-003 the Plants tab shows only them", H.keys(view))

    -- PROD-004 prices: the Market's best, else the game's, else the base price
    local best, econ = FOMarket.getBestPrice, g_currentMission.economyManager.getPricePerLiter
    local wheat = H.ft("WHEAT")
    FOMarket.getBestPrice = function() return 0.99 end
    local p1 = FOProduction.unitPrice(wheat)
    FOMarket.getBestPrice = function() return nil end
    g_currentMission.economyManager.getPricePerLiter = function() return 0.77 end
    local p2 = FOProduction.unitPrice(wheat)
    g_currentMission.economyManager.getPricePerLiter = nil
    local p3 = FOProduction.unitPrice(wheat)
    FOMarket.getBestPrice, g_currentMission.economyManager.getPricePerLiter = best, econ
    ck(p1 == 0.99 and p2 == 0.77 and p3 == 0.42, "PROD-004 a good's price: the best the Market knows, else the game's, else its base price",
       p1 .. " " .. p2 .. " " .. p3)
    FOData.invalidate()
    local r = FOProduction.recipeByKey("ppfake_mill/wheatFlour")
    ck(math.abs(r.inputValuePerHour - 20 * FOProduction.unitPrice(wheat)) < 1e-9
       and math.abs(r.incomePerHour - 20 * FOProduction.unitPrice(H.ft("FLOUR"))) < 1e-9,
       "PROD-004 inputs are valued at what they would sell for, outputs at their price", r.inputValuePerHour)

    -- PROD-005 per in-game hour = per month / hours of a month (72 h with 3 days a month)
    ck(FOProduction.hoursPerMonth() == 72 and math.abs(r.cyclesPerHour - 20) < 1e-9 and math.abs(r.inputs[1].perHour - 20) < 1e-9,
       "PROD-005 1 cycle a minute = 1,440 a month = 20 per in-game hour in a 3-day month", r.cyclesPerHour)
    local env = g_currentMission.environment
    local adj = env.timeAdjustment
    env.timeAdjustment = 0.5
    FOData.invalidate()
    local half = FOProduction.recipeByKey("ppfake_mill/wheatFlour").cyclesPerHour
    env.timeAdjustment = nil
    FOData.invalidate()
    local fallback = FOProduction.recipeByKey("ppfake_mill/wheatFlour").cyclesPerHour
    env.timeAdjustment = adj
    FOData.invalidate()
    ck(math.abs(half - 30) < 1e-9 and math.abs(fallback - 20) < 1e-9, "PROD-005 2-day month: 30 per hour; without timeAdjustment the days per month count",
       half .. " " .. fallback)

    -- PROD-006 shared throughput
    local bread = FOProduction.recipeByKey("ppfake_bakery/bread")
    ck(bread.share == 0.5 and FOProduction.recipeByKey("ppfake_bakery/flatBread").share == 0.5 and r.share == 1,
       "PROD-006 two recipes on at a point that shares its throughput: half the cycles each")
    local bakery = fakeProductionPoints[2]
    bakery.sharedThroughputCapacity = false
    FOData.invalidate()
    local own = FOProduction.recipeByKey("ppfake_bakery/bread").share
    bakery.sharedThroughputCapacity = true
    FOData.invalidate()
    ck(own == 1, "PROD-006 a point that does not share: every recipe at full speed", own)

    -- PROD-090 demand per in-game month at the recipes' share
    local demand = {}
    for _, d in ipairs(FOProduction.getDemand()) do demand[F.getFillTypeName(d.fillTypeIndex)] = d.litersPerMonth end
    ck(math.abs(demand.FLOUR - 960) < 1e-6 and math.abs(demand.SUGAR - 96) < 1e-6 and math.abs(demand.WATER - 480) < 1e-6
       and math.abs(demand.WHEAT - 1440) < 1e-6 and math.abs(demand.SUGARBEET - 6000) < 1e-6 and demand.BARLEY == nil,
       "PROD-090 what the switched-on recipes use per month at their share (flour 960, sugar 96, water 480, wheat 1,440, beet 6,000; not barley)",
       tostring(demand.FLOUR) .. " " .. tostring(demand.SUGAR) .. " " .. tostring(demand.WATER))
""")

# ---------------------------------------------------------------------------------------------------------------------
# plants
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production plants", r"""
    local view = H.build("production", "plants")
    local mill, bakery, sugar = H.row(view, "ppfake_mill"), H.row(view, "ppfake_bakery"), H.row(view, "ppfake_sugarmill")
    local cols = {}
    for _, c in ipairs(view.columns) do cols[#cols + 1] = c.key end
    ck(table.concat(cols, ",") == "name,status,recipes,running,inputs,output", "PROD-010 Plants columns", table.concat(cols, ","))
    ck(mill.cells.recipes == T("prod_recipesOn", 1, 2) and mill.cells.running == "Wheat flour" and H.text(bakery.cells.running) == "Bread, Flat bread",
       "PROD-010 recipes on of all and which are on", mill.cells.recipes)
    ck(H.text(mill.cells.output) == T("prod_mode_deliver") and H.text(sugar.cells.output) == T("prod_mode_keep")
       and H.text(bakery.cells.output) == T("prod_mode_pallets"), "PROD-010 the output mode", H.text(bakery.cells.output))
    local bp = fakeProductionPoints[2]
    bp.outputFillTypeIds[H.ft("WATER")] = true
    local mixed = H.text(H.row(H.build("production", "plants"), "ppfake_bakery").cells.output)
    bp.outputFillTypeIds[H.ft("WATER")] = nil
    ck(mixed == T("prod_mode_mixed"), "PROD-010 products with different modes: Mixed", mixed)

    ck(H.text(bakery.cells.status) == T("prod_status_missing") and H.text(sugar.cells.status) == T("prod_status_full")
       and H.text(mill.cells.status) == T("prod_status_running"), "PROD-011 Waiting for inputs, Output full, Running")
    ck(view.sort.key == "status" and bakery.sort.status < sugar.sort.status and sugar.sort.status < mill.sort.status,
       "PROD-011 sorted in that order")
    -- a recipe that runs while a kept product it makes is full: Output full
    local sp = fakeProductionPoints[3]
    local S = ProductionPoint.PROD_STATUS
    sp.productions[1].status = S.RUNNING
    FOData.invalidate()
    local keptFull = FOProduction.plantByKey("ppfake_sugarmill").status
    -- nothing on: Off, dimmed
    local active = sp.activeProductions
    sp.activeProductions = {}
    sp.productions[1].status = S.INACTIVE
    local off = H.row(H.build("production", "plants"), "ppfake_sugarmill")
    sp.activeProductions = active
    sp.productions[1].status = S.NO_OUTPUT_SPACE
    FOData.invalidate()
    ck(keptFull == "full", "PROD-011 a kept product that is full: Output full", keptFull)
    ck(H.text(off.cells.status) == T("prod_status_inactive") and off.dim == true and mill.dim ~= true,
       "PROD-011, PROD-010 nothing switched on: Off, and the row is dimmed")

    ck(H.text(bakery.cells.inputs) == T("prod_inputsMissing", "Sugar") and H.text(mill.cells.inputs) == T("prod_inputsOk"),
       "PROD-012 the Inputs column names the missing inputs, else says OK", H.text(bakery.cells.inputs))
    local mp = fakeProductionPoints[1]
    mp.storage.fillLevels[H.ft("WHEAT")] = 200
    local low = H.text(H.row(H.build("production", "plants"), "ppfake_mill").cells.inputs)
    mp.storage.fillLevels[H.ft("WHEAT")] = 479
    local lowEdge = H.text(H.row(H.build("production", "plants"), "ppfake_mill").cells.inputs)
    mp.storage.fillLevels[H.ft("WHEAT")] = 480
    local edge = H.text(H.row(H.build("production", "plants"), "ppfake_mill").cells.inputs)
    mp.storage.fillLevels[H.ft("WHEAT")] = 42000
    FOData.invalidate()
    ck(low == T("prod_inputsLow", "Wheat") and lowEdge == low and edge == T("prod_inputsOk"),
       "PROD-012 inputs that last less than 24 in-game hours (20 l/h: 479 l yes, 480 l no)", low)

    local profit = 0
    for _, p in ipairs(FOProduction.getPlants()) do profit = profit + p.profitPerHour end
    local k = view.kpis
    ck(k[1].value == "3" and k[1].sub == T("prod_kpiPlantsSub", 4), "PROD-013 tile: points and recipes on", k[1].sub)
    ck(k[2].value == "2" and k[2].sub == T("prod_kpiOfOn", 4), "PROD-013 tile: recipes running of those on", k[2].value)
    ck(k[3].value == "1" and k[4].value == "1", "PROD-013 tiles: points waiting for inputs and with a full output")
    ck(k[5].value == T("prod_perHour", F.formatSignedMoney(profit)), "PROD-013 tile: the profit per hour now", k[5].value)

    local state, counts = {}, {}
    for i = 1, 4 do
        local v = H.build("production", "plants", state)
        counts[#counts + 1] = #v.rows
        v.tabAction.run(H.ctx(state))
    end
    ck(table.concat(counts, ",") == "3,2,3,0" and state.filter == 1,
       "PROD-014 Extra 2 cycles All / Needs attention / Switched on / Switched off", table.concat(counts, ","))

    -- PROD-015 the card
    local d = view.detail(bakery, H.ctx())
    ck(d.lines[1].label == T("prod_recipes") and d.lines[2].label == "Bread" and d.lines[2].value == T("prod_status_missing")
       and d.lines[3].label == "Flat bread", "PROD-015 the card lists the recipes with their status")
    local pb = FOProduction.plantByKey("ppfake_bakery")
    ck(H.line(d, T("prod_storage")).value == F.formatPercent(pb.used / pb.capacity) and H.line(d, T("prod_outputMode")).value == T("prod_mode_pallets")
       and H.line(d, T("prod_costPerHour")).value == T("prod_perHour", F.formatMoney(pb.costPerHour))
       and H.line(d, T("prod_profitPerHour")).value == T("prod_perHour", F.formatSignedMoney(pb.profitPerHour)),
       "PROD-015 storage fill, output mode, costs and profit per hour")
    ck(string.find(d.notes, T("prod_noteMissing", "Sugar"), 1, true) ~= nil, "PROD-015 notes on what is missing", d.notes)
    local sd = view.detail(sugar, H.ctx())
    ck(string.find(sd.notes, T("prod_noteFull", "Sugar"), 1, true) ~= nil, "PROD-015 notes on what is full", sd.notes)
    local c = H.ctx()
    d.actions[1].run(nil, c)
    d.actions[2].run(nil, c)
    ck(d.actions[1].text == T("prod_showRecipes") and c.log.opened[1].t == "recipes" and c.log.opened[1].r == "ppfake_bakery/bread"
       and d.actions[2].text == T("prod_showStock") and c.log.opened[2].t == "stock" and c.log.opened[2].r == pb.stock[1].key,
       "PROD-015 buttons Recipes and Stock")
    local recipes = {}
    for i = 1, 9 do recipes[i] = {id = "r" .. i, name = "Recipe " .. i, inputs = {"WATER"}, outputs = {"BOARDS"}, on = false} end
    local big = H.addPoint("Spec nine", recipes)
    local ok, err = pcall(function()
        local v = H.build("production", "plants")
        local bd = v.detail(H.row(v, "ppspec_Spec nine"), H.ctx())
        local n = 0
        for _, l in ipairs(bd.lines) do if string.find(l.label, "Recipe ", 1, true) == 1 then n = n + 1 end end
        ck(n == 7 and H.line(bd, T("prod_more", 2)) ~= nil, "PROD-015 at most 7 recipes, then N more", n)
    end)
    H.removePoint(big)
    ck(ok, "PROD-015 the nine-recipe point builds", err)
""")

# ---------------------------------------------------------------------------------------------------------------------
# recipes and switching
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production recipes", r"""
    local view = H.build("production", "recipes")
    ck(#view.rows == 5, "PROD-020 Recipes has one row per recipe", #view.rows)
    local w = H.row(view, "ppfake_mill/wheatFlour")
    local r = FOProduction.recipeByKey("ppfake_mill/wheatFlour")
    ck(w.cells.recipe == "Wheat flour" and H.text(w.cells.plant) == "Grain Mill" and w.cells.cycles == F.formatNumber(20, 2)
       and w.cells.flow == "Wheat  »  Flour" and w.cells.cost == F.formatMoney(r.costPerHour)
       and H.text(w.cells.profit) == F.formatSignedMoney(r.profitPerHour), "PROD-020 plant, cycles per hour, inputs » outputs, costs, profit")
    ck(H.row(view, "ppfake_mill/barleyFlour").dim == true and w.dim ~= true, "PROD-020 recipes that are off are dimmed")

    -- PROD-021 profit at full speed
    local up = FOProduction.unitPrice
    local want = 20 * up(H.ft("FLOUR")) - 20 * up(H.ft("WHEAT")) - 48 / 72
    ck(math.abs(r.profitPerHour - want) < 1e-9 and math.abs(r.costPerHour - 48 / 72) < 1e-9,
       "PROD-021 profit per hour = output value - input value - running costs", r.profitPerHour .. " vs " .. want)
    local bread = FOProduction.recipeByKey("ppfake_bakery/bread")
    local bw = 13.333333333333 * 3 * up(H.ft("BREAD")) - 13.333333333333 * (up(H.ft("FLOUR")) + 0.2 * up(H.ft("SUGAR")) + 0.5 * up(H.ft("WATER"))) - 2
    ck(math.abs(bread.profitPerHour - bw) < 1e-6, "PROD-021 at full speed, not at the shared half", bread.profitPerHour)

    -- PROD-022 profit now
    local now = 0
    for _, x in ipairs(FOProduction.getRecipes()) do
        if x.enabled and x.status == "running" then
            now = now + (x.incomePerHour - x.inputValuePerHour) * x.share - x.costPerHour
        elseif x.enabled then
            now = now - x.costPerHour
        end
    end
    ck(view.kpis[5].value == T("prod_perHour", F.formatSignedMoney(now)) and math.abs(bread.effProfitPerHour + 2) < 1e-9,
       "PROD-022 profit now: running recipes at their share minus costs, waiting ones only their costs", view.kpis[5].value)

    -- PROD-023 switching
    local d = view.detail(w, H.ctx())
    ck(d.actions[1].text == T("prod_switchOff") and d.actions[1].enabled == true, "PROD-023 an enabled recipe offers Switch off")
    local mp = fakeProductionPoints[1]
    local sent = #broadcasted
    local c = H.ctx()
    d.actions[1].run(nil, c)
    ck(#c.log.confirms == 1 and c.log.confirms[1].text == T("prod_confirmOff", "Wheat flour", "Grain Mill") and #broadcasted == sent
       and mp:getIsProductionEnabled("wheatFlour"), "PROD-023 Switch off asks Yes / No with the recipe and plant name first")
    c.log.confirms[1].fn()
    local ev = broadcasted[#broadcasted]
    ck(#broadcasted == sent + 1 and ev.eventName == "ProductionPointProductionStateEvent" and ev.productionId == "wheatFlour"
       and ev.isEnabled == false and not mp:getIsProductionEnabled("wheatFlour"),
       "PROD-023 then the game's own event goes out once and the recipe is off")
    ck(H.lastToast(c) == T("prod_switchedOff", "Wheat flour"), "PROD-023 and it says it was switched", H.lastToast(c))
    mp:setProductionState("wheatFlour", true, true)
    while #broadcasted > sent do table.remove(broadcasted) end
    FOData.invalidate()

    -- PROD-024 the farm right "manage productions"
    local perm = g_currentMission.getHasPlayerPermission
    g_currentMission.getHasPlayerPermission = function(_, name) return name ~= "manageProductions" end
    local v2 = H.build("production", "recipes")
    local d2 = v2.detail(H.row(v2, "ppfake_mill/wheatFlour"), H.ctx())
    c = H.ctx()
    d2.actions[1].run(nil, c)
    local sv = H.build("production", "stock")
    local sdd = sv.detail(H.row(sv, "ppfake_sugarmill/25"), H.ctx())
    local c2 = H.ctx()
    sdd.actions[1].run(nil, c2)
    g_currentMission.getHasPlayerPermission = perm
    FOData.invalidate()
    ck(d2.actions[1].enabled == false and sdd.actions[1].enabled == false, "PROD-024 without the right the buttons are disabled")
    ck(H.lastToast(c) == T("prod_cannotChange") and #c.log.confirms == 0 and H.lastToast(c2) == T("prod_cannotChange") and #c2.log.confirms == 0,
       "PROD-024 an attempt says it cannot be changed")
    local saw = fakeProductionPoints[4]
    ck(not FOProduction.canChange({pp = saw}) and FOProduction.canChange(FOProduction.plantByKey("ppfake_mill")),
       "PROD-024 only the owning farm's players")

    -- PROD-026 the recipe card
    local bd = view.detail(H.row(view, "ppfake_bakery/bread"), H.ctx())
    local sugar, flour = H.line(bd, "Sugar"), H.line(bd, "Flour")
    ck(sugar ~= nil and sugar.color == "warn" and sugar.value == T("prod_flowLine", F.formatVolume(0.2 * 13.333333333333, 1), F.formatVolumeShort(0))
       and flour.color == "text", "PROD-026 inputs per hour with the stock, orange when it is not enough")
    local out = H.line(bd, "Bread")
    ck(out ~= nil and out.value == T("prod_flowLine", F.formatVolume(40, 1), T("prod_mode_pallets")), "PROD-026 outputs per hour with their mode",
       out and out.value)
    ck(string.find(bd.notes, T("prod_noteMissing", "Sugar"), 1, true) ~= nil and string.find(bd.notes, T("prod_noteShare", F.formatPercent(0.5)), 1, true) ~= nil,
       "PROD-026 notes: a missing input and a shared speed", bd.notes)
    local sv2 = H.build("production", "recipes")
    local fd = sv2.detail(H.row(sv2, "ppfake_sugarmill/sugar"), H.ctx())
    ck(string.find(fd.notes, T("prod_noteFull", T("prod_theOutputs")), 1, true) ~= nil, "PROD-026 notes: a full output", fd.notes)
""")

# ---------------------------------------------------------------------------------------------------------------------
# stock
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production stock", r"""
    local view = H.build("production", "stock")
    ck(#view.rows == 9, "PROD-030 Stock has one row per good in each point's storage (3 + 4 + 2)", #view.rows)
    local wheat = H.row(view, "ppfake_mill/1")
    local bread = H.row(view, "ppfake_bakery/24")
    ck(H.text(wheat.cells.role) == T("prod_roleInput") and H.text(bread.cells.role) == T("prod_roleOutput"), "PROD-030 role input or product")
    ck(wheat.cells.level.value == 42000 / 50000 and H.text(bread.cells.mode) == T("prod_mode_pallets") and H.text(wheat.cells.mode) == "-",
       "PROD-030 level bar and output mode")
    local mp = fakeProductionPoints[1]
    mp.inputFillTypeIds[H.ft("FLOUR")] = true
    local both = H.text(H.row(H.build("production", "stock"), "ppfake_mill/23").cells.role)
    mp.inputFillTypeIds[H.ft("FLOUR")] = nil
    FOData.invalidate()
    ck(both == T("prod_roleBoth"), "PROD-030 a good that is input and product: both", both)

    -- PROD-031 time
    local sugarIn = H.row(view, "ppfake_bakery/25")
    ck(H.text(sugarIn.cells.time) == T("prod_emptyNow") and sugarIn.cells.time.color == "bad", "PROD-031 an empty input: empty now, red")
    ck(H.text(wheat.cells.time) == T("prod_lasts", T("prod_days", F.formatNumber(2100 / 24, 1))) and wheat.cells.time.color == "text",
       "PROD-031 how long an input lasts at today's use", H.text(wheat.cells.time))
    mp.storage.fillLevels[H.ft("WHEAT")] = 300
    local lowRow = H.row(H.build("production", "stock"), "ppfake_mill/1")
    mp.storage.fillLevels[H.ft("WHEAT")] = 42000
    FOData.invalidate()
    ck(H.text(lowRow.cells.time) == T("prod_lasts", F.formatHours(15)) and lowRow.cells.time.color == "warn", "PROD-031 under 24 h: orange",
       H.text(lowRow.cells.time))
    local sugarOut = H.row(view, "ppfake_sugarmill/25")
    ck(H.text(sugarOut.cells.time) == T("prod_fullNow") and sugarOut.cells.time.color == "bad", "PROD-031 a full product: full now, red")
    ck(H.text(bread.cells.time) == T("prod_fullIn", T("prod_days", F.formatNumber(25000 / 40 / 0.8 / 24, 1)))
       and H.text(bread.cells.time) == T("prod_fullIn", T("prod_days", F.formatNumber(781.25 / 24, 1))),
       "PROD-031 when a product is full", H.text(bread.cells.time))
    local bp = fakeProductionPoints[2]
    bp.storage.fillLevels[H.ft("BREAD")] = 30000 - 500
    local soon = H.row(H.build("production", "stock"), "ppfake_bakery/24")
    bp.storage.fillLevels[H.ft("BREAD")] = 5000
    FOData.invalidate()
    ck(soon.cells.time.color == "warn", "PROD-031 full in under 24 h: orange", H.text(soon.cells.time))

    -- PROD-032 full at 99 %; sold or distributed products never full
    local sp = fakeProductionPoints[3]
    local function sugarFull(level)
        sp.storage.fillLevels[H.ft("SUGAR")] = level
        FOData.invalidate()
        return FOProduction.stockByKey("ppfake_sugarmill/25").full
    end
    local at99, below = sugarFull(19800), sugarFull(19799)
    sugarFull(20000)
    ck(at99 == true and below == false, "PROD-032 a kept product is full at 99 % of its capacity")
    mp.storage.fillLevels[H.ft("FLOUR")] = 100000
    FOData.invalidate()
    local deliverFull = FOProduction.stockByKey("ppfake_mill/23").full
    mp.outputFillTypeIdsAutoDeliver[H.ft("FLOUR")] = nil
    mp.outputFillTypeIdsDirectSell[H.ft("FLOUR")] = true
    FOData.invalidate()
    local sellFull = FOProduction.stockByKey("ppfake_mill/23").full
    mp.outputFillTypeIdsDirectSell[H.ft("FLOUR")] = nil
    mp.outputFillTypeIdsAutoDeliver[H.ft("FLOUR")] = true
    mp.storage.fillLevels[H.ft("FLOUR")] = 12000
    FOData.invalidate()
    ck(not deliverFull and not sellFull, "PROD-032 a distributed or directly sold product never counts as full")

    -- PROD-033 tiles
    local stored, value, used, cap = 0, 0, 0, 0
    for _, p in ipairs(FOProduction.getPlants()) do
        used, cap = used + p.used, cap + p.capacity
        for _, s in ipairs(p.stock) do
            stored = stored + s.level
            if s.isOutput then value = value + s.value end
        end
    end
    local k = view.kpis
    ck(k[1].value == F.formatVolumeShort(stored) and k[2].value == F.formatMoney(value), "PROD-033 tiles: amount stored and the products' value")
    ck(k[3].value == "1", "PROD-033 tile: low inputs (the bakery's sugar)", k[3].value)
    ck(k[4].value == "1", "PROD-033 tile: kept products above 90 % (the sugar; not the distributed flour)", k[4].value)
    ck(k[5].value == F.formatPercent(used / cap), "PROD-033 tile: the fill of all storage", k[5].value)
    -- the kept sugar (capacity 20,000) at 90 % counts, just under 90 % not
    local function nearFull(level)
        sp.storage.fillLevels[H.ft("SUGAR")] = level
        return H.build("production", "stock").kpis[4].value
    end
    local at90, under90 = nearFull(18000), nearFull(17999)
    sugarFull(20000)
    ck(at90 == "1" and under90 == "0", "PROD-033 tile: a kept product counts from 90 %", at90 .. " " .. under90)

    -- PROD-034 the next output mode, after Yes / No
    ck(FOProduction.nextOutputMode("keep") == "sell" and FOProduction.nextOutputMode("sell") == "deliver"
       and FOProduction.nextOutputMode("deliver") == "keep" and FOProduction.nextOutputMode("pallets") == "sell",
       "PROD-034 Store, Sell directly, Distribute, then Store again")
    local d = view.detail(sugarOut, H.ctx())
    ck(d.actions[1].text == T("prod_setMode", T("prod_mode_sell")), "PROD-034 the product's card has the button for the next mode",
       d.actions[1].text)
    local sent = #broadcasted
    local c = H.ctx()
    d.actions[1].run(nil, c)
    ck(#c.log.confirms == 1 and #broadcasted == sent and sp:getOutputDistributionMode(H.ft("SUGAR")) == ProductionPoint.OUTPUT_MODE.KEEP,
       "PROD-034 nothing changes before Yes")
    c.log.confirms[1].fn()
    local ev = broadcasted[#broadcasted]
    local mode = sp:getOutputDistributionMode(H.ft("SUGAR"))
    sp:setOutputDistributionMode(H.ft("SUGAR"), ProductionPoint.OUTPUT_MODE.KEEP, true)
    while #broadcasted > sent do table.remove(broadcasted) end
    FOData.invalidate()
    ck(mode == ProductionPoint.OUTPUT_MODE.DIRECT_SELL and ev.eventName == "ProductionPointOutputModeEvent"
       and H.lastToast(c) == T("prod_modeSet", "Sugar", T("prod_mode_sell")), "PROD-034 after Yes the product is sold directly (the game's event)")
""")

# ---------------------------------------------------------------------------------------------------------------------
# profit ranking
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production profit", r"""
    local view = H.build("production", "profit")
    local recipes = FOProduction.getRecipes()
    local maxAbs, ordered = 0, true
    for _, r in ipairs(recipes) do maxAbs = math.max(maxAbs, math.abs(r.profitPerHour)) end
    local prev
    for i, row in ipairs(view.rows) do
        local r = FOProduction.recipeByKey(row.key)
        if prev ~= nil and r.profitPerHour > prev then ordered = false end
        prev = r.profitPerHour
        if row.cells.rank ~= tostring(i) or math.abs(row.cells.profit.value - math.abs(r.profitPerHour) / maxAbs) > 1e-9 then ordered = false end
    end
    ck(ordered and #view.rows == 5, "PROD-040 every recipe ranked by profit per hour; the bar relative to the biggest profit or loss")
    local best, now, losing, bestOff = nil, 0, 0, nil
    for _, row in ipairs(view.rows) do
        local r = FOProduction.recipeByKey(row.key)
        best = best or r
        if r.enabled then
            now = now + r.effProfitPerHour
            if r.profitPerHour < 0 then losing = losing + 1 end
        elseif bestOff == nil then
            bestOff = r
        end
    end
    local k = view.kpis
    ck(k[1].sub == best.name and k[1].value == T("prod_perHour", F.formatSignedMoney(best.profitPerHour)), "PROD-041 tile: the best recipe")
    ck(k[2].value == T("prod_perHour", F.formatSignedMoney(now)) and k[3].value == tostring(losing), "PROD-041 tiles: profit now, recipes on that lose money")
    ck(k[4].sub == "Barley flour" and k[5].value == "5", "PROD-041 tiles: the best recipe that is off and the number of recipes")
    -- a recipe that is on and loses money
    local mp = fakeProductionPoints[1]
    local wf = mp.productionsIdToObj.wheatFlour
    local cost = wf.costsPerActiveMinute
    wf.costsPerActiveMinute = 1000
    local lk = H.build("production", "profit").kpis[3].value
    wf.costsPerActiveMinute = cost
    FOData.invalidate()
    ck(lk == tostring(losing + 1), "PROD-041 a recipe that is on and loses money counts", lk)

    local state = {}
    view.tabAction.run(H.ctx(state))
    wf.costsPerActiveMinute = 1000
    local chart = H.build("production", "profit", state)
    wf.costsPerActiveMinute = cost
    FOData.invalidate()
    local colors = {}
    for _, b in ipairs(chart.chart.bars) do colors[#colors + 1] = b.color end
    ck(chart.main == "chart" and #chart.chart.bars == 5 and H.has(colors, "bad") and H.has(colors, "good") and H.has(colors, "faint"),
       "PROD-042 Extra 2: a chart (red: loss, green: on, gray: off)", table.concat(colors, ","))
    local lossBar = chart.chart.bars[#chart.chart.bars]
    ck(lossBar.value < 0 and lossBar.color == "bad", "PROD-042 a loss is red")
    chart.tabAction.run(H.ctx(state))
    ck(H.build("production", "profit", state).main == nil, "PROD-042 Extra 2 again: the table")
    local many = {}
    for i = 1, 30 do many[i] = {id = "m" .. i, name = "Many " .. i, inputs = {"WATER"}, outputs = {"BOARDS"}, on = false} end
    local pp = H.addPoint("Spec many", many)
    local ok, err = pcall(function()
        local v = H.build("production", "profit", {chart = true})
        ck(#v.chart.bars == 24, "PROD-042 the chart shows the top 24", #v.chart.bars)
    end)
    H.removePoint(pp)
    ck(ok, "PROD-042 the 35-recipe chart builds", err)
""")

# ---------------------------------------------------------------------------------------------------------------------
# chains
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production chains", r"""
    local view = H.build("production", "chains")
    ck(#view.rows == 9, "PROD-050 one row per input and product of each point", #view.rows)
    local function line(d, prefix)
        for _, l in ipairs(d.lines) do
            if string.find(l.label, prefix, 1, true) == 1 then return l end
        end
    end
    -- wheat at the mill: from own wheat fields and stock elsewhere
    local wheat = H.row(view, "ppfake_mill/1")
    local wd = view.detail(wheat, H.ctx())
    local fields = 0
    for _, info in ipairs(FOFields.getOwn()) do if info.crop ~= nil and info.crop.fillTypeIndex == H.ft("WHEAT") then fields = fields + 1 end end
    ck(line(wd, T("prod_srcFields") .. ": ") ~= nil and line(wd, T("prod_srcStorage") .. ": ") ~= nil
       and H.text(wheat.cells.link) == T("prod_fromShort") .. " " .. T("prod_fieldsShort", fields) .. ", " .. T("prod_stockShort"),
       "PROD-051 wheat comes from own fields and stock elsewhere on the farm", H.text(wheat.cells.link))
    ck(H.text(wheat.cells.state) == T("prod_chainMade"), "PROD-053 an input made on the farm")
    -- flour at the bakery: from the mill
    local fd = view.detail(H.row(view, "ppfake_bakery/23"), H.ctx())
    ck(line(fd, T("prod_srcProduction") .. ": Grain Mill (Wheat flour)") ~= nil, "PROD-051 from other production points", fd.lines[4] and fd.lines[4].label)
    -- water at the bakery: nothing makes it, stock elsewhere
    local water = H.row(view, "ppfake_bakery/22")
    ck(H.text(water.cells.state) == T("prod_chainStock"), "PROD-053 an input only from stock: From stock only", H.text(water.cells.state))
    -- flour at the mill: goes to the bakery's recipes, its output mode and the best selling point
    local flour = H.row(view, "ppfake_mill/23")
    local od = view.detail(flour, H.ctx())
    ck(line(od, T("prod_useProduction") .. ": Bakery (Bread)") ~= nil and line(od, T("prod_useProduction") .. ": Bakery (Flat bread)") ~= nil
       and line(od, T("prod_useMode") .. ": " .. T("prod_mode_deliver")) ~= nil
       and line(od, T("prod_useMarket") .. ": " .. FOMarket.getBestStation(H.ft("FLOUR")).name) ~= nil,
       "PROD-052 a product goes to other points' recipes, its output mode and the best selling point")
    ck(H.text(flour.cells.link) == T("prod_toShort") .. " Bakery (Bread), Bakery (Flat bread), " .. T("prod_mode_deliver") .. ", +1",
       "PROD-050 up to three names, then +N", H.text(flour.cells.link))
    ck(H.text(flour.cells.state) == T("prod_chainUsed") and H.text(H.row(view, "ppfake_sugarmill/25").cells.state) == T("prod_chainUsed")
       and H.text(H.row(view, "ppfake_bakery/24").cells.state) == T("prod_chainSell"),
       "PROD-053 products: Used on the farm (flour, sugar) or For sale (bread)")

    -- a point of the test's own: straw, milk, chaff, silage, hay, wood chips in; straw-free outputs out
    local pp = H.addPoint("Spec chain", {
        {id = "a", name = "In", inputs = {"STRAW", "MILK", "CHAFF", "SILAGE", "HAY", "WOODCHIPS"}, outputs = {"BOARDS"}, on = true},
    })
    local pp2 = H.addPoint("Spec chain out", {
        {id = "b", name = "Out", inputs = {"WATER"}, outputs = {"FORAGE", "WOOL"}, on = true},
    })
    local ok, err = pcall(function()
        local v = H.build("production", "chains")
        local function d(name) return v.detail(H.row(v, "ppspec_Spec chain/" .. H.ft(name)), H.ctx()) end
        local function made(name) return H.text(H.row(v, "ppspec_Spec chain/" .. H.ft(name)).cells.state) end
        ck(line(d("STRAW"), T("prod_srcFields") .. ": ") ~= nil, "PROD-051 straw comes from cereal fields")
        ck(line(d("HAY"), T("prod_srcFields") .. ": ") ~= nil, "PROD-051 hay comes from grassland")
        ck(line(d("CHAFF"), T("prod_srcFields") .. ": ") ~= nil, "PROD-051 chaff comes from corn or grassland")
        ck(line(d("SILAGE"), T("prod_srcFields") .. ": ") ~= nil and line(d("SILAGE"), T("prod_srcBunker") .. ": Bunker Silo North") ~= nil,
           "PROD-051 silage comes from grassland and bunker silos")
        ck(line(d("MILK"), T("prod_srcAnimals") .. ": Cow Barn") ~= nil, "PROD-051 animal products come from the animal buildings")
        ck(line(d("WOODCHIPS"), T("prod_nothingMakes")) ~= nil and made("WOODCHIPS") == T("prod_chainBuy"),
           "PROD-053 an input nothing on the farm makes: Not made on the farm")
        local forage = v.detail(H.row(v, "ppspec_Spec chain out/" .. H.ft("FORAGE")), H.ctx())
        ck(line(forage, T("prod_useAnimals") .. ": Cow Barn") ~= nil, "PROD-052 a product goes to animal buildings that eat it")
        -- straw as a product: the barns that bed on it
        local pp3 = H.addPoint("Spec straw", {{id = "s", name = "Straw", inputs = {"WATER"}, outputs = {"STRAW"}, on = true}})
        local v3 = H.build("production", "chains")
        local straw = v3.detail(H.row(v3, "ppspec_Spec straw/" .. H.ft("STRAW")), H.ctx())
        H.removePoint(pp3)
        ck(line(straw, T("prod_useAnimals") .. ": Pig Barn") ~= nil, "PROD-052 a product goes to animal buildings that bed on it")
    end)
    H.removePoint(pp)
    H.removePoint(pp2)
    ck(ok, "PROD-051 the chain points build", err)

    -- PROD-054 filter
    local state, counts = {}, {}
    for i = 1, 4 do
        local v = H.build("production", "chains", state)
        counts[#counts + 1] = #v.rows
        v.tabAction.run(H.ctx(state))
    end
    ck(table.concat(counts, ",") == "9,6,3,1" and state.filter == 1, "PROD-054 Extra 2 cycles All / Inputs / Products / Not made here",
       table.concat(counts, ","))

    -- PROD-055 tiles: 6 inputs (5 made: wheat, flour, sugar, beet ... ; water from stock), 3 products, 2 used
    local inputs, madeN, outputs, used = 0, 0, 0, 0
    for _, row in ipairs(view.rows) do
        local s = H.text(row.cells.state)
        if s == T("prod_chainMade") then madeN = madeN + 1 end
        if s == T("prod_chainMade") or s == T("prod_chainStock") or s == T("prod_chainBuy") then inputs = inputs + 1 else outputs = outputs + 1 end
        if s == T("prod_chainUsed") then used = used + 1 end
    end
    local k = view.kpis
    ck(k[1].value == tostring(inputs) and inputs == 6 and k[2].value == tostring(madeN) and k[3].value == tostring(inputs - madeN),
       "PROD-055 tiles: inputs, made on the farm, not made here", k[1].value .. " " .. k[2].value .. " " .. k[3].value)
    ck(k[4].value == "3" and k[4].sub == T("prod_kpiOutputsSub", used) and k[5].value == F.formatPercent(used / 3),
       "PROD-055 tiles: products and the share used on the farm", k[5].value)

    -- PROD-056 buttons
    local c = H.ctx()
    for i = 1, 3 do od.actions[i].run(nil, c) end
    local o = c.log.opened
    ck(o[1].m == "production" and o[1].t == "plants" and o[1].r == "ppfake_mill" and o[2].m == "storage" and o[2].t == "goods"
       and o[2].r == tostring(H.ft("FLOUR")) and o[3].m == "storage" and o[3].t == "forecast" and o[3].r == tostring(H.ft("FLOUR")),
       "PROD-056 the card's buttons open the plant, Storage > Goods and Storage > Forecast for the good")
""")

# ---------------------------------------------------------------------------------------------------------------------
# analysis (the server's daily records)
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production analysis", r"""
    -- the real counter: running recipes count running minutes, switched-on ones the minutes they are on
    ck(FOSnapshots.SAMPLE_MS == 10000 and FOSnapshots.MAX_DAYS == 240 and FOServerLog.defs[FOSnapshots.PRODUCTION].max == 240,
       "PROD-060 counted every 10 s, the last 240 days kept")
    local acc, timer, last = FOSnapshots.acc, FOSnapshots.timer, FOSnapshots.lastMinute
    FOSnapshots.acc = {}
    FOData.invalidate()
    local env = g_currentMission.environment
    local nowMinute = env.currentMonotonicDay * 1440 + env.dayTime / 60000
    FOSnapshots.timer, FOSnapshots.lastMinute = 0, nowMinute - 60
    FOSnapshots.update(1)
    local counted = FOSnapshots.acc[1]
    local wheat = counted ~= nil and counted.recipes["ppfake_mill/wheatFlour"] or {}
    local bread = counted ~= nil and counted.recipes["ppfake_bakery/bread"] or {}
    local off = counted ~= nil and counted.recipes["ppfake_mill/barleyFlour"] or nil
    local nextTimer = FOSnapshots.timer
    local entry = FOSnapshots.sampleProduction(1)
    FOSnapshots.acc, FOSnapshots.timer, FOSnapshots.lastMinute = acc, timer, last
    FOData.invalidate()
    ck(nextTimer == 10000 and math.abs((wheat.runMin or 0) - 60) < 1e-6 and math.abs((wheat.onMin or 0) - 60) < 1e-6,
       "PROD-060 the server counts a running recipe's minutes", tostring(wheat.runMin))
    ck(bread.runMin == 0 and math.abs((bread.onMin or 0) - 60) < 1e-6 and off == nil,
       "PROD-060 a waiting recipe counts as on, not running; one that is off not at all")
    ck(entry ~= nil and entry["r|ppfake_mill/wheatFlour"] ~= nil and entry["rn|ppfake_bakery/bread"] == "Bread",
       "PROD-060 the day's record has every recipe that was on")

    -- made-up records: 30 days, five recipes
    local function snap(i)
        local s = {day = 20 + i, year = 2, period = 5, dayInPeriod = (i - 1) % 3 + 1, daysPerPeriod = 3, span = 1440, perDay = 1,
                   value = 0, costs = 0, recipes = {}}
        local function add(key, run, on, value, costs)
            table.insert(s.recipes, {key = key, name = key, plant = "Spec plant", main = "FLOUR", runMinutes = run, onMinutes = on,
                value = value, inputValue = 0, costs = costs, outputs = {{name = "FLOUR", fillTypeIndex = H.ft("FLOUR"), liters = run}},
                inputs = {{name = "WHEAT", fillTypeIndex = H.ft("WHEAT"), liters = run / 2}}})
            s.value, s.costs = s.value + value, s.costs + costs
        end
        add("Up", 1440, 1440, i <= 15 and 100 or 200, 0)
        add("Flat", 1296, 1440, 100, 0)
        add("Down", 1000, 1440, i <= 15 and 300 or 100, 0)
        add("Edge20", 1152, 1440, 50, 0)
        add("Edge5", 1368, 1440, 50, 0)
        add("Never", 0, 0, 0, 0)
        if i >= 29 then add("New", 720, 720, 10, 0) end
        s.profit = s.value - s.costs
        return s
    end
    local snaps = {}
    for i = 1, 30 do snaps[i] = snap(i) end
    -- builds the tab on the records put into the cache (H.build would drop them)
    local function analysis(st) return H.tab("production", "analysis").build(H.ctx(st or {})) end
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = snaps}
    local state = {}
    local view = analysis(state)
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = snaps}
    local up, flat, down, e20, e5, never, new = H.row(view, "Up"), H.row(view, "Flat"), H.row(view, "Down"), H.row(view, "Edge20"),
        H.row(view, "Edge5"), H.row(view, "Never"), H.row(view, "New")
    ck(#view.rows == 7, "PROD-061 one row per recipe", #view.rows)
    ck(math.abs(flat.cells.run.value - 1296 / 1440) < 1e-9 and flat.cells.run.text == T("prod_hoursDay", F.formatNumber(21.6, 1))
       and math.abs(new.cells.run.value - 720 * 2 / (2 * 1440)) < 1e-9 and new.cells.run.text == T("prod_hoursDay", F.formatNumber(12, 1)),
       "PROD-061 running hours per day; the bar is the share of the time since the recipe first appeared", new.cells.run.value)
    ck(flat.cells.out == T("prod_perDay", F.formatVolumeShort(1296)) and flat.cells.inp == T("prod_perDay", F.formatVolumeShort(648))
       and H.text(up.cells.profit) == F.formatSignedMoney(150), "PROD-061 made and used per day, profit per day", up.cells.out)
    ck(view.sort.key == "profit" and view.sort.desc == true, "PROD-061 the most profitable first")
    ck(H.text(flat.cells.stopped) == F.formatPercent(0.1) and flat.cells.stopped.color == "warn"
       and H.text(down.cells.stopped) == F.formatPercent(440 / 1440) and down.cells.stopped.color == "bad"
       and up.cells.stopped.color == "good", "PROD-063 stopped while on: 10 % orange, 31 % red, 0 % green")
    ck(e20.cells.stopped.color == "bad" and e5.cells.stopped.color == "warn", "PROD-063 red from 20 %, orange from 5 %",
       e20.cells.stopped.color .. " " .. e5.cells.stopped.color)
    ck(H.text(never.cells.stopped) == T("prod_stoppedOff"), "PROD-062 a recipe never switched on")
    ck(H.text(up.cells.trend) == T("prod_trendUp") and H.text(down.cells.trend) == T("prod_trendDown")
       and H.text(flat.cells.trend) == T("prod_trendFlat") and H.text(new.cells.trend) == T("prod_trendNew"),
       "PROD-066 trend: newer half against older half, up / down beyond 10 %, flat, new under 4 days")
    -- 10 % exactly is flat, a bit more is up
    local function trendOf(a, b)
        local list = {}
        for i = 1, 4 do
            local s = snap(i)
            s.recipes = {{key = "T", name = "T", plant = "P", runMinutes = 1440, onMinutes = 1440, value = i <= 2 and a or b, inputValue = 0,
                          costs = 0, outputs = {}, inputs = {}}}
            list[i] = s
        end
        FOData.cache["snap.foProduction.1"] = {time = g_time, value = list}
        FOData.cache["production.data.1"] = nil
        return H.text(H.row(analysis(), "T").cells.trend)
    end
    local t10, t11, three = trendOf(90, 100), trendOf(89, 100), nil
    ck(t10 == T("prod_trendFlat") and t11 == T("prod_trendUp"), "PROD-066 beyond 10 %", t10 .. " " .. t11)
    local list3 = {snap(1), snap(2), snap(3)}
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = list3}
    three = H.text(H.row(analysis(), "Up").cells.trend)
    ck(three == T("prod_trendNew"), "PROD-066 three days: new", three)

    -- PROD-067 the card
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = snaps}
    local d = view.detail(flat, H.ctx())
    ck(H.line(d, T("prod_anaDays")).value == T("prod_anaDaysLine", 30, 30)
       and H.line(d, T("prod_anaRunning")).value == T("prod_anaRunningLine", F.formatHours(21.6), F.formatPercent(0.9))
       and H.line(d, T("prod_anaStopped")).value == T("prod_anaStoppedLine", F.formatHours(2.4), F.formatPercent(0.1))
       and H.line(d, T("prod_anaProfit")).value == T("prod_perDay", F.formatSignedMoney(100)),
       "PROD-067 days recorded, running, stopped while on (hours per day and share), profit")
    ck(H.line(d, "Flour").value == T("prod_perDay", F.formatVolumeShort(1296)) and H.line(d, "Wheat").value == T("prod_perDay", F.formatVolumeShort(648)),
       "PROD-067 outputs and inputs per day")
    ck(d.chart ~= nil and #d.chart.bars == 12 and d.chart.bars[12].value == 100, "PROD-067 a chart of the last 12 days' profit")

    -- PROD-068 Table, Value and costs chart, Profit chart (last 24 days)
    view.tabAction.run(H.ctx(state))
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = snaps}
    local vc = analysis(state)
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = snaps}
    vc.tabAction.run(H.ctx(state))
    local pc = analysis(state)
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = snaps}
    pc.tabAction.run(H.ctx(state))
    local back = analysis(state)
    ck(vc.main == "chart" and #vc.chart.bars == 24 and vc.chart.bars[24].value == snaps[30].value and vc.chart.bars[24].value2 == snaps[30].costs,
       "PROD-068 the value and costs chart of the last 24 days")
    ck(pc.main == "chart" and #pc.chart.bars == 24 and pc.chart.bars[1].value == snaps[7].profit, "PROD-068 the profit chart of the last 24 days")
    ck(back.main == nil and state.mode == 1, "PROD-068 then the table again")

    -- PROD-069 no record yet
    FOData.cache["snap.foProduction.1"] = {time = g_time, value = {}}
    local empty = analysis()
    FOData.invalidate()
    ck(#empty.rows == 0 and empty.summary ~= nil and empty.summary.notes == T("prod_anaEmpty") and empty.summary.sub == T("prod_anaEmptyTitle"),
       "PROD-069 before the first record a card says nothing is counted yet")
""")

# ---------------------------------------------------------------------------------------------------------------------
# alerts
# ---------------------------------------------------------------------------------------------------------------------

_hmp_run("production alerts", r"""
    FOData.invalidate()
    local by, n = {}, 0
    for _, a in ipairs(FOData.getAlerts()) do
        by[a.key] = a
        if a.category == "production" then n = n + 1 end
    end
    local m = by["prod_missing_ppfake_bakery"]
    ck(m ~= nil and m.severity == FOData.SEVERITY_WARN and m.tab == "plants" and m.rowKey == "ppfake_bakery"
       and m.text == T("prod_alertMissingText", "Bread", "Sugar"), "PROD-080 a point waiting for inputs: a warning naming recipe and input; opens Plants",
       m and m.text)
    local bp = fakeProductionPoints[2]
    local flat = bp.productionsIdToObj.flatBread
    flat.status = ProductionPoint.PROD_STATUS.MISSING_INPUTS
    FOData.invalidate()
    local count, text = 0, nil
    for _, a in ipairs(FOData.getAlerts()) do
        if string.find(a.key, "prod_missing_ppfake_bakery", 1, true) == 1 then count, text = count + 1, a.text end
    end
    flat.status = ProductionPoint.PROD_STATUS.RUNNING
    FOData.invalidate()
    ck(count == 1 and string.find(text, "Bread, Flat bread", 1, true) ~= nil, "PROD-080 one warning per point, naming all its waiting recipes", text)
    local f = by["prod_full_ppfake_sugarmill"]
    ck(f ~= nil and f.severity == FOData.SEVERITY_WARN and f.tab == "stock" and f.rowKey == "ppfake_sugarmill/25"
       and f.text == T("prod_alertFullText", "Sugar"), "PROD-081 a point with a full output: one warning naming it; opens Stock at it", f and f.text)
    ck(n == 2 and by["prod_missing_ppfake_mill"] == nil and by["prod_full_ppfake_mill"] == nil, "PROD-080, PROD-081 no warning for the mill")

    -- PROD-082 Settings > Notifications > Production
    local list, active, seen, first = FONotify.list, FONotify.active, FONotify.seen, FONotify.first
    local shown = #notifications
    local function pop(on)
        FONotify.list, FONotify.active, FONotify.seen, FONotify.first = {}, {}, {}, false
        FarmOps.settings.notifyProduction = on
        FOData.cache["alerts"] = {time = g_time, value = {m}}
        FONotify.check()
        return #FONotify.list
    end
    local offList = pop(false)
    local offShown = #notifications - shown
    local onList = pop(true)
    local onShown = #notifications - shown - offShown
    FONotify.list, FONotify.active, FONotify.seen, FONotify.first = list, active, seen, first
    while #notifications > shown do table.remove(notifications) end
    FOData.invalidate()
    ck(offList == 1 and offShown == 0, "PROD-082 Production pop-ups off: no pop-up, still in the list")
    ck(onList == 1 and onShown == 1, "PROD-082 Production pop-ups on: it pops up")
""")
