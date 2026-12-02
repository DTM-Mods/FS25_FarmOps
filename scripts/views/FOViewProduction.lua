-- FOViewProduction: the Production module.
--   plants   every own production point: status, recipes switched on / running, inputs, output mode
--   recipes  every recipe: cycles per hour, inputs -> outputs, running costs, estimated profit; switch it on or off
--   stock    the input and output storage of every production point with fill bars; change an output's mode
--   profit   the recipes ranked by estimated profit per hour (table, or a chart with the tab button)
--   chains   for every input where it comes from on the farm (own fields' crops, animals' products, other
--            productions, bunker silos, storage) and where every product goes; flags inputs nothing on the farm makes
--   analysis the server's daily counts (FOSnapshots): made and used per day, running time, the share of its switched-on
--            time a recipe stood still (no inputs, or no room for its products), profit and its trend; table, or charts
--            of value / costs and profit per day (tab button)
-- Data: FOProduction (scripts/data/FOProduction.lua), FOSnapshots, FOFields / FOCrops, FOAnimals, FOStorage, FOMarket
-- (all with nil checks). Changes go through the game's own functions/events after ctx.confirm
-- (FOProduction.setRecipeEnabled / setOutputMode).

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local PLANT_FILTERS = {"all", "attention", "running", "off"}
local RECIPE_FILTERS = {"all", "on", "off", "attention"}

local function statusBadge(status)
    return {text = T("prod_status_" .. status), color = FOProduction.STATUS_COLOR[status] or "dim"}
end

local function modeText(mode)
    return T("prod_mode_" .. (mode or "keep"))
end

local function perHour(money)
    return T("prod_perHour", F.formatSignedMoney(money))
end

local function moneyColor(value)
    if value > 0.5 then
        return "good"
    elseif value < -0.5 then
        return "bad"
    end
    return "dim"
end

local function fillIcon(fillTypeIndex, cell)
    local file = F.getFillTypeIcon(fillTypeIndex)
    if file ~= nil then
        return {file = file, cell = cell or "factory"}
    end
    return cell or "factory"
end

local function plantIcon(plant)
    if plant.image ~= nil then
        return {file = plant.image, cell = "factory"}
    end
    return "factory"
end

local function flowText(recipe)
    local ins, outs = {}, {}
    for _, input in ipairs(recipe.inputs) do
        table.insert(ins, input.title)
    end
    for _, output in ipairs(recipe.outputs) do
        table.insert(outs, output.title)
    end
    return (#ins > 0 and table.concat(ins, ", ") or "-") .. "  »  " .. (#outs > 0 and table.concat(outs, ", ") or "-")
end

local function needsAttention(status)
    return status == "missing" or status == "full"
end

-- the plant's inputs: {text, color} for the Inputs column
local function inputsCell(plant)
    if plant.numEnabled == 0 then
        return {text = "-", color = "faint"}
    elseif #plant.missingTitles > 0 then
        return {text = T("prod_inputsMissing", table.concat(plant.missingTitles, ", ")), color = "warn"}
    elseif #plant.lowInputs > 0 then
        return {text = T("prod_inputsLow", FOProduction.titles(plant.lowInputs, 2)), color = "warn"}
    end
    return {text = T("prod_inputsOk"), color = "good"}
end

local function runningNames(plant)
    local names = {}
    for _, recipe in ipairs(plant.recipes) do
        if recipe.enabled then
            table.insert(names, recipe.name)
        end
    end
    if #names == 0 then
        return {text = T("prod_noneOn"), color = "faint"}
    end
    return FOProduction.titles(names, 3)
end

-- in-game hours, as days when it is two days or more
local function duration(hours)
    if hours >= 48 then
        return T("prod_days", F.formatNumber(hours / 24, 1))
    end
    return F.formatHours(hours)
end

local function timeText(item)
    if item.isInput and item.usePerHour > 0 then
        if item.level < 1 then
            return {text = T("prod_emptyNow"), color = "bad"}
        end
        return {text = T("prod_lasts", duration(item.hoursLeft)), color = item.hoursLeft < FOProduction.LOW_HOURS and "warn" or "text"}
    end
    if item.full then
        return {text = T("prod_fullNow"), color = "bad"}
    end
    if item.hoursToFull ~= nil then
        return {text = T("prod_fullIn", duration(item.hoursToFull)), color = item.hoursToFull < FOProduction.LOW_HOURS and "warn" or "text"}
    end
    return {text = "-", color = "faint"}
end

local function roleText(item)
    if item.isInput and item.isOutput then
        return T("prod_roleBoth")
    elseif item.isInput then
        return T("prod_roleInput")
    elseif item.isOutput then
        return T("prod_roleOutput")
    end
    return T("prod_roleOther")
end

local function levelBar(item)
    local fraction = item.capacity > 0 and F.clamp(item.level / item.capacity, 0, 1) or 0
    local color
    if item.isOutput and not item.isInput then
        color = F.levelColor(fraction, true)
    else
        color = F.levelColor(fraction)
    end
    return {value = fraction, text = F.formatVolumeShort(item.level) .. " / " .. F.formatVolumeShort(item.capacity), color = color}
end

local function firstStockKey(plant)
    return plant.stock[1] ~= nil and plant.stock[1].key or nil
end

local function firstRecipeKey(plant)
    for _, recipe in ipairs(plant.recipes) do
        if needsAttention(recipe.status) then
            return recipe.key
        end
    end
    return plant.recipes[1] ~= nil and plant.recipes[1].key or nil
end

---------------------------------------------------------------------------------------------------------------------
-- Actions
---------------------------------------------------------------------------------------------------------------------

local function toggleRecipe(recipe, ctx)
    if recipe == nil or not FOProduction.canChange(recipe.plant) then
        ctx.toast(T("prod_cannotChange"), "bad")
        return false
    end
    local on = not recipe.enabled
    local text = on and T("prod_confirmOn", recipe.name, recipe.plant.name) or T("prod_confirmOff", recipe.name, recipe.plant.name)
    ctx.confirm(text, function()
        if FOProduction.setRecipeEnabled(recipe, on) then
            ctx.toast(on and T("prod_switchedOn", recipe.name) or T("prod_switchedOff", recipe.name), "good")
        else
            ctx.toast(T("prod_cannotChange"), "bad")
        end
        return true
    end)
    return false
end

local function changeMode(item, ctx)
    if item == nil or not item.isOutput or not FOProduction.canChange(item.plant) then
        ctx.toast(T("prod_cannotChange"), "bad")
        return false
    end
    local nextMode = FOProduction.nextOutputMode(item.mode)
    ctx.confirm(T("prod_confirmMode", item.title, item.plant.name, modeText(nextMode)), function()
        if FOProduction.setOutputMode(item.plant, item.fillTypeIndex, nextMode) then
            ctx.toast(T("prod_modeSet", item.title, modeText(nextMode)), "good")
        else
            ctx.toast(T("prod_cannotChange"), "bad")
        end
        return true
    end)
    return false
end

---------------------------------------------------------------------------------------------------------------------
-- Details
---------------------------------------------------------------------------------------------------------------------

local function plantDetail(plant)
    if plant == nil then
        return nil
    end
    local lines = {}
    table.insert(lines, {label = T("prod_recipes"), value = T("prod_recipesOn", plant.numEnabled, #plant.recipes), header = true})
    for i, recipe in ipairs(plant.recipes) do
        if i > 7 then
            table.insert(lines, {label = T("prod_more", #plant.recipes - 7), value = ""})
            break
        end
        table.insert(lines, {label = recipe.name, value = T("prod_status_" .. recipe.status), color = FOProduction.STATUS_COLOR[recipe.status]})
    end
    local fraction = plant.capacity > 0 and F.clamp(plant.used / plant.capacity, 0, 1) or 0
    table.insert(lines, {label = T("prod_storage"), value = F.formatPercent(fraction), bar = fraction, barColor = "info"})
    table.insert(lines, {label = T("prod_outputMode"), value = plant.outputMode ~= nil and modeText(plant.outputMode) or "-",
                         color = FOProduction.MODE_COLOR[plant.outputMode or "keep"]})
    table.insert(lines, {label = T("prod_costPerHour"), value = T("prod_perHour", F.formatMoney(plant.costPerHour))})
    table.insert(lines, {label = T("prod_profitPerHour"), value = perHour(plant.profitPerHour), color = moneyColor(plant.profitPerHour)})
    local notes = {}
    if plant.numEnabled == 0 then
        table.insert(notes, T("prod_noteOff"))
    end
    if #plant.missingTitles > 0 then
        table.insert(notes, T("prod_noteMissing", table.concat(plant.missingTitles, ", ")))
    end
    if #plant.fullOutputs > 0 or plant.numFull > 0 then
        table.insert(notes, T("prod_noteFull", #plant.fullOutputs > 0 and FOProduction.titles(plant.fullOutputs, 3) or T("prod_theOutputs")))
    end
    if #plant.lowInputs > 0 then
        table.insert(notes, T("prod_noteLow", FOProduction.titles(plant.lowInputs, 3)))
    end
    if #notes == 0 then
        table.insert(notes, T("prod_noteOk"))
    end
    return {
        title = plant.name,
        sub = T("prod_plantSub", #plant.recipes, plant.numRunning),
        image = plant.image,
        icon = "factory",
        badge = statusBadge(plant.status),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {
            {text = T("prod_showRecipes"), run = function(_, c) c.open("production", "recipes", firstRecipeKey(plant)) end},
            {text = T("prod_showStock"), run = function(_, c) c.open("production", "stock", firstStockKey(plant)) end},
        },
    }
end

local function recipeDetail(recipe)
    if recipe == nil then
        return nil
    end
    local lines = {}
    local function line(label, value, color, header)
        if #lines < 13 then
            table.insert(lines, {label = label, value = value, color = color, header = header})
        end
    end
    local speed = recipe.share < 1 and ("  ·  " .. T("prod_speed", F.formatPercent(recipe.share))) or ""
    line(T("prod_cyclesHour"), F.formatNumber(recipe.cyclesPerHour, 2) .. speed)
    line(T("prod_profitPerHour"), perHour(recipe.profitPerHour), moneyColor(recipe.profitPerHour))
    line(T("prod_profitPerMonth"), F.formatSignedMoney(recipe.profitPerMonth), moneyColor(recipe.profitPerMonth))
    line(T("prod_costPerHour"), T("prod_perHour", F.formatMoney(recipe.costPerHour)))
    line(T("prod_inputs"), T("prod_perHourStock"), nil, true)
    for _, input in ipairs(recipe.inputs) do
        line(input.title, T("prod_flowLine", F.formatVolume(input.perHour, 1), F.formatVolumeShort(input.stock)),
            input.enough and "text" or "warn")
    end
    line(T("prod_outputs"), T("prod_perHourMode"), nil, true)
    for _, output in ipairs(recipe.outputs) do
        line(output.title, T("prod_flowLine", F.formatVolume(output.perHour, 1), modeText(output.mode)),
            FOProduction.MODE_COLOR[output.mode])
    end
    local notes = {}
    if recipe.status == "missing" and #recipe.missing > 0 then
        table.insert(notes, T("prod_noteMissing", FOProduction.titles(recipe.missing, 3)))
    elseif recipe.status == "full" then
        table.insert(notes, T("prod_noteFull", T("prod_theOutputs")))
    end
    if recipe.share < 1 then
        table.insert(notes, T("prod_noteShare", F.formatPercent(recipe.share)))
    end
    table.insert(notes, T("prod_notePrices"))
    local main = recipe.mainFillType
    local canChange = FOProduction.canChange(recipe.plant) and recipe.id ~= nil
    return {
        title = recipe.name,
        sub = recipe.plant.name,
        image = main ~= nil and F.getFillTypeIcon(main) or recipe.plant.image,
        icon = "factory",
        badge = statusBadge(recipe.status),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {
            {text = recipe.enabled and T("prod_switchOff") or T("prod_switchOn"), enabled = canChange,
             run = function(_, c) return toggleRecipe(FOProduction.recipeByKey(recipe.key), c) end},
            {text = T("prod_showPlant"), run = function(_, c) c.open("production", "plants", recipe.plant.key) end},
            {text = T("prod_showStock"), run = function(_, c) c.open("production", "stock", firstStockKey(recipe.plant)) end},
        },
    }
end

local function stockDetail(item)
    if item == nil then
        return nil
    end
    local lines = {}
    local fraction = item.capacity > 0 and F.clamp(item.level / item.capacity, 0, 1) or 0
    table.insert(lines, {label = T("prod_level"), value = F.formatPercent(fraction), bar = fraction, barColor = levelBar(item).color})
    table.insert(lines, {label = T("prod_amount"), value = F.formatVolume(item.level)})
    table.insert(lines, {label = T("prod_capacity"), value = F.formatVolume(item.capacity)})
    table.insert(lines, {label = T("prod_free"), value = F.formatVolume(math.max(item.capacity - item.level, 0))})
    table.insert(lines, {label = T("prod_role"), value = roleText(item)})
    if item.isInput then
        table.insert(lines, {label = T("prod_usePerHour"), value = F.formatVolume(item.usePerHour, 1)})
    end
    if item.isOutput then
        table.insert(lines, {label = T("prod_makePerHour"), value = F.formatVolume(item.makePerHour, 1)})
        table.insert(lines, {label = T("prod_outputMode"), value = modeText(item.mode), color = FOProduction.MODE_COLOR[item.mode or "keep"]})
    end
    local time = timeText(item)
    table.insert(lines, {label = T("prod_time"), value = time.text, color = time.color})
    table.insert(lines, {label = T("prod_value"), value = F.formatMoney(item.value)})
    local actions = {}
    if item.isOutput then
        table.insert(actions, {text = T("prod_setMode", modeText(FOProduction.nextOutputMode(item.mode))),
            enabled = FOProduction.canChange(item.plant),
            run = function(_, c) return changeMode(FOProduction.stockByKey(item.key), c) end})
    end
    table.insert(actions, {text = T("prod_showPlant"), run = function(_, c) c.open("production", "plants", item.plant.key) end})
    table.insert(actions, {text = T("prod_showRecipes"), run = function(_, c) c.open("production", "recipes", firstRecipeKey(item.plant)) end})
    local notes = {}
    if item.isOutput then
        table.insert(notes, T("prod_noteModes"))
    end
    if item.isInput and item.level < 1 and item.usePerHour > 0 then
        table.insert(notes, T("prod_noteMissing", item.title))
    end
    return {
        title = item.title,
        sub = item.plant.name,
        image = F.getFillTypeIcon(item.fillTypeIndex),
        icon = "box",
        badge = {text = roleText(item), color = item.isOutput and "accent" or "info"},
        lines = lines,
        notes = #notes > 0 and table.concat(notes, "\n") or nil,
        actions = actions,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- plants
---------------------------------------------------------------------------------------------------------------------

local function plantPasses(plant, filter)
    if filter == "attention" then
        return needsAttention(plant.status) or #plant.lowInputs > 0
    elseif filter == "running" then
        return plant.numEnabled > 0
    elseif filter == "off" then
        return plant.numEnabled == 0
    end
    return true
end

local function buildPlants(ctx)
    local plants = FOProduction.getPlants()
    ctx.state.filter = ctx.state.filter or 1
    local filter = PLANT_FILTERS[ctx.state.filter] or "all"
    local rows = {}
    local enabled, running, missing, full, profit = 0, 0, 0, 0, 0
    for _, plant in ipairs(plants) do
        enabled = enabled + plant.numEnabled
        running = running + plant.numRunning
        profit = profit + plant.profitPerHour
        if plant.numMissing > 0 then
            missing = missing + 1
        end
        if plant.status == "full" then
            full = full + 1
        end
        if plantPasses(plant, filter) then
            table.insert(rows, {
                key = plant.key,
                icon = plantIcon(plant),
                dim = plant.numEnabled == 0,
                cells = {
                    name = plant.name,
                    status = statusBadge(plant.status),
                    recipes = T("prod_recipesOn", plant.numEnabled, #plant.recipes),
                    running = runningNames(plant),
                    inputs = inputsCell(plant),
                    output = {text = plant.outputMode ~= nil and modeText(plant.outputMode) or "-",
                              color = FOProduction.MODE_COLOR[plant.outputMode or "keep"]},
                },
                sort = {name = F.lower(plant.name), status = FOProduction.STATUS_ORDER[plant.status] or 9,
                        recipes = plant.numEnabled, inputs = #plant.missingTitles > 0 and 0 or (#plant.lowInputs > 0 and 1 or 2)},
            })
        end
    end
    return {
        kpis = {
            {label = T("prod_kpiPlants"), value = tostring(#plants), sub = T("prod_kpiPlantsSub", enabled), icon = "factory"},
            {label = T("prod_kpiRunning"), value = tostring(running), sub = T("prod_kpiOfOn", enabled), color = "good", icon = "check",
             progress = enabled > 0 and running / enabled or 0},
            {label = T("prod_kpiMissing"), value = tostring(missing), sub = T("prod_kpiPlantsUnit"),
             color = missing > 0 and "warn" or "good", icon = "warn"},
            {label = T("prod_kpiFull"), value = tostring(full), sub = T("prod_kpiPlantsUnit"), color = full > 0 and "bad" or "good", icon = "box"},
            {label = T("prod_kpiProfit"), value = perHour(profit), sub = T("prod_kpiProfitSub"), color = moneyColor(profit), icon = "coins"},
        },
        columns = {
            {key = "name", title = T("prod_colPlant"), w = 190},
            {key = "status", title = T("prod_colStatus"), w = 160, kind = "badge"},
            {key = "recipes", title = T("prod_colRecipes"), w = 90, align = "right"},
            {key = "running", title = T("prod_colOn")},
            {key = "inputs", title = T("prod_colInputs"), w = 180},
            {key = "output", title = T("prod_colOutput"), w = 130},
        },
        rows = rows,
        sort = {key = "status"},
        empty = #plants == 0 and T("prod_noPlants") or T("prod_noMatch"),
        detail = function(row) return plantDetail(FOProduction.plantByKey(row.key)) end,
        tabAction = {text = T("ui_filter", T("prod_filter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #PLANT_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- recipes
---------------------------------------------------------------------------------------------------------------------

local function recipePasses(recipe, filter)
    if filter == "on" then
        return recipe.enabled
    elseif filter == "off" then
        return not recipe.enabled
    elseif filter == "attention" then
        return needsAttention(recipe.status)
    end
    return true
end

local function buildRecipes(ctx)
    local recipes = FOProduction.getRecipes()
    ctx.state.filter = ctx.state.filter or 1
    local filter = RECIPE_FILTERS[ctx.state.filter] or "all"
    local rows = {}
    local enabled, running, waiting, costs, profit = 0, 0, 0, 0, 0
    for _, recipe in ipairs(recipes) do
        if recipe.enabled then
            enabled = enabled + 1
            costs = costs + recipe.costPerHour
            profit = profit + recipe.effProfitPerHour
        end
        if recipe.status == "running" then
            running = running + 1
        elseif recipe.status == "missing" then
            waiting = waiting + 1
        end
        if recipePasses(recipe, filter) then
            table.insert(rows, {
                key = recipe.key,
                icon = recipe.mainFillType ~= nil and fillIcon(recipe.mainFillType) or "factory",
                dim = not recipe.enabled,
                cells = {
                    recipe = recipe.name,
                    plant = {text = recipe.plant.name, color = "dim"},
                    status = statusBadge(recipe.status),
                    cycles = F.formatNumber(recipe.cyclesPerHour, 2),
                    flow = flowText(recipe),
                    cost = F.formatMoney(recipe.costPerHour),
                    profit = {text = F.formatSignedMoney(recipe.profitPerHour), color = moneyColor(recipe.profitPerHour)},
                },
                sort = {recipe = F.lower(recipe.name), plant = F.lower(recipe.plant.name),
                        status = FOProduction.STATUS_ORDER[recipe.status] or 9, cycles = recipe.cyclesPerHour,
                        cost = recipe.costPerHour, profit = recipe.profitPerHour},
            })
        end
    end
    return {
        kpis = {
            {label = T("prod_kpiRecipes"), value = tostring(#recipes), sub = T("prod_kpiRecipesSub", #FOProduction.getPlants()), icon = "factory"},
            {label = T("prod_kpiRunning"), value = tostring(running), sub = T("prod_kpiOfOn", enabled), color = "good", icon = "check",
             progress = enabled > 0 and running / enabled or 0},
            {label = T("prod_kpiWaiting"), value = tostring(waiting), sub = T("prod_kpiWaitingSub"), color = waiting > 0 and "warn" or "good",
             icon = "warn"},
            {label = T("prod_kpiCosts"), value = T("prod_perHour", F.formatMoney(costs)), sub = T("prod_kpiCostsSub"), color = "info", icon = "coins"},
            {label = T("prod_kpiProfit"), value = perHour(profit), sub = T("prod_kpiProfitSub"), color = moneyColor(profit), icon = "up"},
        },
        columns = {
            {key = "recipe", title = T("prod_colRecipe"), w = 160},
            {key = "plant", title = T("prod_colPlant"), w = 150},
            {key = "status", title = T("prod_colStatus"), w = 150, kind = "badge"},
            {key = "cycles", title = T("prod_colCycles"), w = 80, align = "right"},
            {key = "flow", title = T("prod_colFlow")},
            {key = "cost", title = T("prod_colCost"), w = 90, align = "right"},
            {key = "profit", title = T("prod_colProfit"), w = 110, align = "right"},
        },
        rows = rows,
        sort = {key = "plant"},
        empty = #recipes == 0 and T("prod_noPlants") or T("prod_noMatch"),
        detail = function(row) return recipeDetail(FOProduction.recipeByKey(row.key)) end,
        tabAction = {text = T("ui_filter", T("prod_filter_" .. filter)), run = function(c)
            c.state.filter = c.state.filter % #RECIPE_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- stock
---------------------------------------------------------------------------------------------------------------------

local function buildStock(ctx)
    local plants = FOProduction.getPlants()
    local rows = {}
    local stored, outputValue, low, nearFull, used, capacity = 0, 0, 0, 0, 0, 0
    for _, plant in ipairs(plants) do
        used = used + plant.used
        capacity = capacity + plant.capacity
        for _, item in ipairs(plant.stock) do
            stored = stored + item.level
            if item.isOutput then
                outputValue = outputValue + item.value
                if item.capacity > 0 and item.level >= item.capacity * 0.9 and item.mode ~= "sell" and item.mode ~= "deliver" then
                    nearFull = nearFull + 1
                end
            end
            if item.isInput and item.usePerHour > 0 and (item.level < 1 or (item.hoursLeft or 999) < FOProduction.LOW_HOURS) then
                low = low + 1
            end
            local fraction = item.capacity > 0 and item.level / item.capacity or 0
            table.insert(rows, {
                key = item.key,
                icon = fillIcon(item.fillTypeIndex, "box"),
                cells = {
                    plant = {text = plant.name, color = "dim"},
                    good = item.title,
                    role = {text = roleText(item), color = item.isOutput and "accent" or "info"},
                    level = levelBar(item),
                    time = timeText(item),
                    mode = item.isOutput and {text = modeText(item.mode), color = FOProduction.MODE_COLOR[item.mode or "keep"]}
                        or {text = "-", color = "faint"},
                },
                sort = {plant = F.lower(plant.name) .. (item.isInput and "1" or "2") .. F.lower(item.title), good = F.lower(item.title),
                        role = item.isInput and 1 or 2, level = fraction,
                        time = item.hoursLeft or item.hoursToFull or (item.full and 0) or 99999},
            })
        end
    end
    local fill = capacity > 0 and F.clamp(used / capacity, 0, 1) or 0
    return {
        kpis = {
            {label = T("prod_kpiStored"), value = F.formatVolumeShort(stored), sub = T("prod_kpiRecipesSub", #plants), icon = "box"},
            {label = T("prod_kpiOutputValue"), value = F.formatMoney(outputValue), sub = T("prod_kpiOutputValueSub"), color = "accent",
             icon = "coins"},
            {label = T("prod_kpiLow"), value = tostring(low), sub = T("prod_kpiLowSub"), color = low > 0 and "warn" or "good", icon = "down"},
            {label = T("prod_kpiNearFull"), value = tostring(nearFull), sub = T("prod_kpiNearFullSub"), color = nearFull > 0 and "warn" or "good",
             icon = "up"},
            {label = T("prod_kpiFill"), value = F.formatPercent(fill), sub = T("prod_kpiFillSub", F.formatVolumeShort(capacity)),
             color = "info", icon = "silo", progress = fill},
        },
        columns = {
            {key = "plant", title = T("prod_colPlant"), w = 170},
            {key = "good", title = T("prod_colGood"), w = 150},
            {key = "role", title = T("prod_colRole"), w = 90},
            {key = "level", title = T("prod_colLevel"), w = 220, kind = "bar"},
            {key = "time", title = T("prod_colTime")},
            {key = "mode", title = T("prod_colOutput"), w = 130},
        },
        rows = rows,
        sort = {key = "plant"},
        empty = #plants == 0 and T("prod_noPlants") or T("prod_noStock"),
        detail = function(row) return stockDetail(FOProduction.stockByKey(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- profit
---------------------------------------------------------------------------------------------------------------------

local function buildProfit(ctx)
    local ranked = {}
    for _, recipe in ipairs(FOProduction.getRecipes()) do
        table.insert(ranked, recipe)
    end
    F.sortBy(ranked, function(r) return r.profitPerHour end, true)
    local maxAbs = 0
    local running, losing, best, bestOff = 0, 0, nil, nil
    for _, recipe in ipairs(ranked) do
        maxAbs = math.max(maxAbs, math.abs(recipe.profitPerHour))
        if recipe.enabled then
            running = running + recipe.effProfitPerHour
            if recipe.profitPerHour < 0 then
                losing = losing + 1
            end
        elseif bestOff == nil then
            bestOff = recipe
        end
        best = best or recipe
    end
    local rows = {}
    for rank, recipe in ipairs(ranked) do
        local share = maxAbs > 0 and math.abs(recipe.profitPerHour) / maxAbs or 0
        table.insert(rows, {
            key = recipe.key,
            icon = recipe.mainFillType ~= nil and fillIcon(recipe.mainFillType) or "factory",
            dim = not recipe.enabled,
            cells = {
                rank = tostring(rank),
                recipe = recipe.name,
                plant = {text = recipe.plant.name, color = "dim"},
                status = statusBadge(recipe.status),
                profit = {value = share, text = perHour(recipe.profitPerHour), color = recipe.profitPerHour >= 0 and "good" or "bad"},
                income = F.formatMoney(recipe.incomePerHour),
                costs = F.formatMoney(recipe.inputValuePerHour + recipe.costPerHour),
            },
            sort = {rank = rank, recipe = F.lower(recipe.name), plant = F.lower(recipe.plant.name),
                    status = FOProduction.STATUS_ORDER[recipe.status] or 9, profit = recipe.profitPerHour,
                    income = recipe.incomePerHour, costs = recipe.inputValuePerHour + recipe.costPerHour},
        })
    end
    local summaryLines = {}
    for i = 1, math.min(#ranked, 12) do
        local recipe = ranked[i]
        table.insert(summaryLines, {label = T("prod_rankLine", i, recipe.name), value = perHour(recipe.profitPerHour),
                                    color = moneyColor(recipe.profitPerHour)})
    end
    local view = {
        kpis = {
            {label = T("prod_kpiBest"), value = best ~= nil and perHour(best.profitPerHour) or "-",
             sub = best ~= nil and best.name or T("prod_noneShort"), color = "accent", icon = "star"},
            {label = T("prod_kpiProfit"), value = perHour(running), sub = T("prod_kpiProfitSub"), color = moneyColor(running), icon = "coins"},
            {label = T("prod_kpiLosing"), value = tostring(losing), sub = T("prod_kpiLosingSub"), color = losing > 0 and "bad" or "good",
             icon = "down"},
            {label = T("prod_kpiBestOff"), value = bestOff ~= nil and perHour(bestOff.profitPerHour) or "-",
             sub = bestOff ~= nil and bestOff.name or T("prod_noneShort"), color = "info", icon = "up"},
            {label = T("prod_kpiRecipes"), value = tostring(#ranked), sub = T("prod_kpiRecipesSub", #FOProduction.getPlants()), icon = "factory"},
        },
        columns = {
            {key = "rank", title = T("prod_colRank"), w = 50, align = "right"},
            {key = "recipe", title = T("prod_colRecipe"), w = 160},
            {key = "plant", title = T("prod_colPlant"), w = 150},
            {key = "status", title = T("prod_colStatus"), w = 140, kind = "badge"},
            {key = "profit", title = T("prod_colProfit"), kind = "bar"},
            {key = "income", title = T("prod_colIncome"), w = 100, align = "right"},
            {key = "costs", title = T("prod_colCosts"), w = 110, align = "right"},
        },
        rows = rows,
        sort = {key = "rank"},
        empty = T("prod_noPlants"),
        detail = function(row) return recipeDetail(FOProduction.recipeByKey(row.key)) end,
        summary = {title = T("prod_summaryTitle"), sub = T("prod_summarySub"), icon = "coins", lines = summaryLines,
                   notes = T("prod_noteRanking")},
    }
    local chart = ctx.state.chart == true
    if chart then
        local bars = {}
        for i = 1, math.min(#ranked, 24) do
            local recipe = ranked[i]
            local color
            if recipe.profitPerHour < 0 then
                color = "bad"
            else
                color = recipe.enabled and "good" or "faint"
            end
            table.insert(bars, {value = recipe.profitPerHour, label = tostring(i), color = color, current = recipe.enabled,
                                text = F.formatNumber(recipe.profitPerHour, 0)})
        end
        view.main = "chart"
        view.chart = {title = T("prod_chartTitle"), legend = T("prod_chartLegend"), bars = bars,
                      format = function(v) return F.formatMoney(v) end}
        view.detail = nil
    end
    view.tabAction = {text = chart and T("prod_viewTable") or T("prod_viewChart"), run = function(c)
        c.state.chart = not (c.state.chart == true)
        return true
    end}
    return view
end

---------------------------------------------------------------------------------------------------------------------
-- chains: where every input comes from on the farm and where every product goes
---------------------------------------------------------------------------------------------------------------------

local CHAIN_FILTERS = {"all", "inputs", "outputs", "bought"}

-- by-products of crop groups (FOCrops.GROUPS): straw from cereals, grass goods from grassland, chaff from maize
local BY_PRODUCT = {STRAW = {cereal = true}, HAY = {grass = true}, GRASS_WINDROW = {grass = true}, DRYGRASS_WINDROW = {grass = true},
                    SILAGE = {grass = true, maize = true}, CHAFF = {maize = true, grass = true}}

local function cropMakes(crop, fillTypeIndex)
    if crop == nil then
        return false
    end
    if crop.fillTypeIndex == fillTypeIndex then
        return true
    end
    local name = F.getFillTypeName(fillTypeIndex)
    local groups = name ~= nil and BY_PRODUCT[name] or nil
    local group = FOCrops ~= nil and FOCrops.GROUPS ~= nil and FOCrops.GROUPS[crop.name or ""] or nil
    return groups ~= nil and group ~= nil and groups[group] == true
end

-- what the farm has once per build (the tab asks for many goods)
local function chainContext(plants)
    local c = {plants = plants, recipes = FOProduction.getRecipes()}
    c.fields = FOFields ~= nil and FOFields.getOwn ~= nil and FOFields.getOwn() or {}
    c.products = FOAnimals ~= nil and FOAnimals.getProducts ~= nil and FOAnimals.getProducts() or {}
    c.barns = FOAnimals ~= nil and FOAnimals.getBarns ~= nil and FOAnimals.getBarns() or {}
    c.totals = FOStorage ~= nil and FOStorage.getTotals ~= nil and FOStorage.getTotals() or {}
    c.bunkers = FOStorage ~= nil and FOStorage.getBunkers ~= nil and FOStorage.getBunkers() or {}
    return c
end

-- {{kind, name, value, color}}, makers (fields / animals / productions / bunkers), stock elsewhere
local function sourcesOf(c, item)
    local ft = item.fillTypeIndex
    local list, makers = {}, 0
    local count, area = 0, 0
    for _, info in ipairs(c.fields) do
        if cropMakes(info.crop, ft) then
            count = count + 1
            area = area + (info.areaHa or 0)
        end
    end
    if count > 0 then
        makers = makers + 1
        table.insert(list, {kind = T("prod_srcFields"), name = T("prod_fieldsLine", count, F.formatArea(area, 1)),
                            short = T("prod_fieldsShort", count), color = "good"})
    end
    for _, product in ipairs(c.products) do
        if product.fillTypeIndex == ft then
            makers = makers + 1
            table.insert(list, {kind = T("prod_srcAnimals"), name = product.barn.name,
                                value = T("prod_perDay", F.formatVolumeShort(product.perDay)), color = "good"})
        end
    end
    for _, recipe in ipairs(c.recipes) do
        for _, output in ipairs(recipe.outputs) do
            if output.fillTypeIndex == ft and recipe.plant ~= item.plant then
                makers = makers + 1
                table.insert(list, {kind = T("prod_srcProduction"), name = recipe.plant.name .. " (" .. recipe.name .. ")",
                                    value = recipe.enabled and T("prod_perHour", F.formatVolumeShort(output.perHour * recipe.share)) or T("prod_status_inactive"),
                                    color = recipe.enabled and "good" or "faint"})
            end
        end
    end
    for _, bunker in ipairs(c.bunkers) do
        if bunker.outputFillType == ft then
            makers = makers + 1
            table.insert(list, {kind = T("prod_srcBunker"), name = bunker.name, value = F.formatVolumeShort(bunker.fillLevel), color = "good"})
        end
    end
    local elsewhere = math.max((c.totals[ft] or 0) - (item.level or 0), 0)
    if elsewhere > 0.5 then
        table.insert(list, {kind = T("prod_srcStorage"), name = T("prod_onFarm"), short = T("prod_stockShort"),
                            value = F.formatVolumeShort(elsewhere), color = "info"})
    end
    return list, makers, elsewhere
end

-- {{kind, name, value, color}}, users on the farm (productions / animals)
local function usesOf(c, item)
    local ft = item.fillTypeIndex
    local list, users = {}, 0
    for _, recipe in ipairs(c.recipes) do
        for _, input in ipairs(recipe.inputs) do
            if input.fillTypeIndex == ft and recipe.plant ~= item.plant then
                users = users + 1
                table.insert(list, {kind = T("prod_useProduction"), name = recipe.plant.name .. " (" .. recipe.name .. ")",
                                    value = recipe.enabled and T("prod_perHour", F.formatVolumeShort(input.perHour * recipe.share)) or T("prod_status_inactive"),
                                    color = recipe.enabled and "accent" or "faint"})
            end
        end
    end
    for _, barn in ipairs(c.barns) do
        local eats = false
        if barn.food ~= nil then
            for _, group in ipairs(barn.food.groups) do
                for _, f in ipairs(group.fillTypes or {}) do
                    if f == ft then
                        eats = true
                    end
                end
            end
        end
        local beds = barn.straw ~= nil and barn.straw.needed and barn.straw.fillTypeIndex == ft
        if eats or beds then
            users = users + 1
            table.insert(list, {kind = T("prod_useAnimals"), name = barn.name, value = barn.typeTitle, color = "accent"})
        end
    end
    if item.isOutput then
        table.insert(list, {kind = T("prod_useMode"), name = modeText(item.mode), color = FOProduction.MODE_COLOR[item.mode or "keep"]})
    end
    if FOMarket ~= nil and FOMarket.getBestStation ~= nil then
        local best = FOMarket.getBestStation(ft)
        if best ~= nil and best.name ~= nil then
            table.insert(list, {kind = T("prod_useMarket"), name = tostring(best.name),
                                value = type(best.price) == "number" and F.formatPrice(best.price) or nil, color = "good"})
        end
    end
    return list, users
end

local function chainState(item, makers, elsewhere, users)
    if item.isInput and not item.isOutput then
        if makers > 0 then
            return {text = T("prod_chainMade"), color = "good"}, 2
        elseif elsewhere > 0.5 then
            return {text = T("prod_chainStock"), color = "info"}, 1
        end
        return {text = T("prod_chainBuy"), color = "warn"}, 0
    end
    if users > 0 then
        return {text = T("prod_chainUsed"), color = "accent"}, 3
    end
    return {text = T("prod_chainSell"), color = "dim"}, 4
end

local function linkText(parts)
    local names = {}
    for i = 1, math.min(#parts, 3) do
        table.insert(names, parts[i].short or parts[i].name)
    end
    if #parts > 3 then
        table.insert(names, "+" .. (#parts - 3))
    end
    return #names > 0 and table.concat(names, ", ") or "-"
end

local function chainDetail(c, item)
    if item == nil then
        return nil
    end
    local lines = {}
    local function add(line)
        if #lines < 13 then
            table.insert(lines, line)
        end
    end
    add({label = T("prod_role"), value = roleText(item)})
    add({label = T("prod_amount"), value = F.formatVolume(item.level)})
    if item.isInput and item.usePerHour > 0 then
        add({label = T("prod_usePerHour"), value = F.formatVolume(item.usePerHour, 1)})
    end
    if item.isOutput and item.makePerHour > 0 then
        add({label = T("prod_makePerHour"), value = F.formatVolume(item.makePerHour, 1)})
    end
    local sources, makers, elsewhere = sourcesOf(c, item)
    local uses, users = usesOf(c, item)
    if item.isInput then
        add({label = T("prod_comesFrom"), value = tostring(#sources), header = true})
        if #sources == 0 then
            add({label = T("prod_nothingMakes"), value = "", color = "warn"})
        end
        for _, s in ipairs(sources) do
            add({label = s.kind .. ": " .. s.name, value = s.value or "", color = s.color})
        end
    end
    if item.isOutput then
        add({label = T("prod_goesTo"), value = tostring(#uses), header = true})
        for _, u in ipairs(uses) do
            add({label = u.kind .. ": " .. u.name, value = u.value or "", color = u.color})
        end
    end
    local state = chainState(item, makers, elsewhere, users)
    local notes
    if item.isInput and makers == 0 then
        notes = T("prod_chainNoteBuy", item.title)
    elseif item.isOutput and users == 0 then
        notes = T("prod_chainNoteSell", item.title)
    else
        notes = T("prod_chainNote")
    end
    return {
        title = item.title,
        sub = item.plant.name,
        image = F.getFillTypeIcon(item.fillTypeIndex),
        icon = "link",
        badge = state,
        lines = lines,
        notes = notes,
        actions = {
            {text = T("prod_showPlant"), run = function(_, ctx) ctx.open("production", "plants", item.plant.key) end},
            {text = T("prod_showGoods"), run = function(_, ctx) ctx.open("storage", "goods", tostring(item.fillTypeIndex)) end},
            {text = T("prod_showForecast"), run = function(_, ctx) ctx.open("storage", "forecast", tostring(item.fillTypeIndex)) end},
        },
    }
end

local function buildChains(ctx)
    local plants = FOProduction.getPlants()
    ctx.state.filter = ctx.state.filter or 1
    local filter = CHAIN_FILTERS[ctx.state.filter] or "all"
    local c = chainContext(plants)
    local rows, byKey = {}, {}
    local inputs, made, bought, outputs, used = 0, 0, 0, 0, 0
    for _, plant in ipairs(plants) do
        for _, item in ipairs(plant.stock) do
            if item.isInput or item.isOutput then
                local sources, makers, elsewhere = sourcesOf(c, item)
                local uses, users = usesOf(c, item)
                local state, order = chainState(item, makers, elsewhere, users)
                local isIn = item.isInput and not item.isOutput
                if isIn then
                    inputs = inputs + 1
                    if makers > 0 then
                        made = made + 1
                    else
                        bought = bought + 1
                    end
                else
                    outputs = outputs + 1
                    if users > 0 then
                        used = used + 1
                    end
                end
                local pass = filter == "all" or (filter == "inputs" and isIn) or (filter == "outputs" and not isIn)
                    or (filter == "bought" and isIn and makers == 0)
                if pass then
                    byKey[item.key] = item
                    table.insert(rows, {
                        key = item.key,
                        icon = fillIcon(item.fillTypeIndex, "link"),
                        cells = {
                            plant = {text = plant.name, color = "dim"},
                            good = item.title,
                            role = {text = roleText(item), color = isIn and "info" or "accent"},
                            link = {text = (isIn and T("prod_fromShort") or T("prod_toShort")) .. " " .. linkText(isIn and sources or uses),
                                    color = "text"},
                            state = state,
                        },
                        sort = {plant = F.lower(plant.name) .. (isIn and "1" or "2") .. F.lower(item.title), good = F.lower(item.title),
                                role = isIn and 1 or 2, link = isIn and makers or users, state = order},
                    })
                end
            end
        end
    end
    return {
        kpis = {
            {label = T("prod_kpiInputs"), value = tostring(inputs), sub = T("prod_kpiInputsSub", #plants), icon = "down", color = "info"},
            {label = T("prod_kpiMade"), value = tostring(made), sub = T("prod_kpiMadeSub"), icon = "check", color = "good"},
            {label = T("prod_kpiBought"), value = tostring(bought), sub = T("prod_kpiBoughtSub"), icon = bought > 0 and "warn" or "check",
             color = bought > 0 and "warn" or "good"},
            {label = T("prod_kpiOutputs"), value = tostring(outputs), sub = T("prod_kpiOutputsSub", used), icon = "up", color = "accent"},
            {label = T("prod_kpiLoop"), value = outputs > 0 and F.formatPercent(used / outputs) or "-", sub = T("prod_kpiLoopSub"),
             icon = "link", color = "violet", progress = outputs > 0 and used / outputs or 0},
        },
        columns = {
            {key = "plant", title = T("prod_colPlant"), w = 160},
            {key = "good", title = T("prod_colGood"), w = 140},
            {key = "role", title = T("prod_colRole"), w = 90},
            {key = "link", title = T("prod_colLink")},
            {key = "state", title = T("prod_colChain"), w = 150, kind = "badge"},
        },
        rows = rows,
        sort = {key = "plant"},
        empty = #plants == 0 and T("prod_noPlants") or T("prod_noMatch"),
        detail = function(row) return chainDetail(c, byKey[row.key]) end,
        tabAction = {text = T("ui_filter", T("prod_filter_" .. filter)), run = function(cx)
            cx.state.filter = cx.state.filter % #CHAIN_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- analysis: the server's daily production counts (FOSnapshots): made and used per day, running time, profit trend
---------------------------------------------------------------------------------------------------------------------

local ANALYSIS_MODES = {"table", "value", "profit"}

-- every recipe over the recorded days, per 24 in-game hours
local function analyse(snaps)
    local list, byKey = {}, {}
    for index, snap in ipairs(snaps) do
        for _, r in ipairs(snap.recipes) do
            local a = byKey[r.key]
            if a == nil then
                a = {key = r.key, name = r.name, plant = r.plant, main = r.main, days = 0, run = 0, on = 0, value = 0, inputValue = 0,
                     costs = 0, outputs = {}, inputs = {}, series = {}, first = index}
                byKey[r.key] = a
                table.insert(list, a)
            end
            local k = snap.perDay
            a.name, a.plant = r.name, r.plant
            a.days = a.days + 1
            a.run = a.run + r.runMinutes * k
            a.on = a.on + r.onMinutes * k
            a.value = a.value + r.value * k
            a.inputValue = a.inputValue + r.inputValue * k
            a.costs = a.costs + r.costs * k
            for _, out in ipairs(r.outputs) do
                a.outputs[out.name] = a.outputs[out.name] or {name = out.name, fillTypeIndex = out.fillTypeIndex, liters = 0}
                a.outputs[out.name].liters = a.outputs[out.name].liters + out.liters * k
            end
            for _, inp in ipairs(r.inputs) do
                a.inputs[inp.name] = a.inputs[inp.name] or {name = inp.name, fillTypeIndex = inp.fillTypeIndex, liters = 0}
                a.inputs[inp.name].liters = a.inputs[inp.name].liters + inp.liters * k
            end
            table.insert(a.series, {snap = snap, profit = (r.value - r.inputValue - r.costs) * k, run = r.runMinutes * k})
        end
    end
    for _, a in ipairs(list) do
        -- days since it first showed up (switched-off days count as idle)
        local span = math.max(#snaps - a.first + 1, 1)
        a.span = span
        a.runShare = F.clamp(a.run / (span * 1440), 0, 1)
        -- stopped while switched on (no inputs, or no room for the products): of the time it was on
        a.stoppedShare = a.on > 0 and F.clamp((a.on - a.run) / a.on, 0, 1) or nil
        a.stoppedHoursPerDay = math.max(a.on - a.run, 0) / span / 60
        a.hoursPerDay = a.run / span / 60
        a.profitPerDay = (a.value - a.inputValue - a.costs) / span
        local outTotal, inTotal = 0, 0
        for _, out in pairs(a.outputs) do
            outTotal = outTotal + out.liters
        end
        for _, inp in pairs(a.inputs) do
            inTotal = inTotal + inp.liters
        end
        a.outPerDay, a.inPerDay = outTotal / span, inTotal / span
        -- trend: the newer half against the older half of its days
        local n = #a.series
        if n >= 4 then
            local half = math.floor(n / 2)
            local old, new = 0, 0
            for i = 1, half do
                old = old + a.series[i].profit
            end
            for i = n - half + 1, n do
                new = new + a.series[i].profit
            end
            old, new = old / half, new / half
            local scale = math.max(math.abs(old), math.abs(new), 1)
            a.trend = (new - old) / scale
        end
    end
    return list, byKey
end

local function trendBadge(trend)
    if trend == nil then
        return {text = T("prod_trendNew"), color = "faint"}
    elseif trend > 0.1 then
        return {text = T("prod_trendUp"), color = "good"}
    elseif trend < -0.1 then
        return {text = T("prod_trendDown"), color = "bad"}
    end
    return {text = T("prod_trendFlat"), color = "dim"}
end

-- the share of its switched-on time a recipe stood still
local function stoppedCell(a)
    if a.stoppedShare == nil then
        return {text = T("prod_stoppedOff"), color = "faint"}
    end
    local color = a.stoppedShare >= 0.2 and "bad" or (a.stoppedShare >= 0.05 and "warn" or "good")
    return {text = F.formatPercent(a.stoppedShare), color = color}
end

local function perDayText(liters)
    return T("prod_perDay", F.formatVolumeShort(liters))
end

local function analysisDetail(a)
    if a == nil then
        return nil
    end
    local lines = {}
    local function add(line)
        if #lines < 13 then
            table.insert(lines, line)
        end
    end
    add({label = T("prod_anaDays"), value = T("prod_anaDaysLine", a.days, a.span)})
    add({label = T("prod_anaRunning"), value = T("prod_anaRunningLine", F.formatHours(a.hoursPerDay), F.formatPercent(a.runShare)),
         bar = a.runShare, barColor = "good"})
    if a.stoppedShare ~= nil then
        local cell = stoppedCell(a)
        add({label = T("prod_anaStopped"), value = T("prod_anaStoppedLine", F.formatHours(a.stoppedHoursPerDay), cell.text),
             color = cell.color})
    end
    add({label = T("prod_anaProfit"), value = T("prod_perDay", F.formatSignedMoney(a.profitPerDay)), color = moneyColor(a.profitPerDay)})
    add({label = T("prod_outputs"), value = T("prod_anaPerDay"), header = true})
    for _, out in pairs(a.outputs) do
        add({label = out.fillTypeIndex ~= nil and F.getFillTypeTitle(out.fillTypeIndex) or out.name, value = perDayText(out.liters / a.span),
             color = "good"})
    end
    add({label = T("prod_inputs"), value = T("prod_anaPerDay"), header = true})
    for _, inp in pairs(a.inputs) do
        add({label = inp.fillTypeIndex ~= nil and F.getFillTypeTitle(inp.fillTypeIndex) or inp.name, value = perDayText(inp.liters / a.span)})
    end
    local bars = {}
    for _, point in ipairs(FOSnapshots.last(a.series, 12)) do
        table.insert(bars, {value = point.profit, label = FOSnapshots.chartLabel(point.snap), color = point.profit >= 0 and "good" or "bad"})
    end
    return {
        title = a.name,
        sub = a.plant,
        image = a.main ~= nil and g_fillTypeManager ~= nil and F.getFillTypeIcon(g_fillTypeManager:getFillTypeIndexByName(a.main)) or nil,
        icon = "factory",
        badge = trendBadge(a.trend),
        lines = lines,
        chart = #bars > 1 and {title = T("prod_anaChartMini"), bars = bars} or nil,
        notes = T("prod_anaNote"),
        actions = {
            {text = T("prod_showRecipes"), run = function(_, ctx) ctx.open("production", "recipes", a.key) end},
            {text = T("prod_showChart"), run = function(_, ctx)
                ctx.state.mode = 2
                return true
            end},
        },
    }
end

local function buildAnalysis(ctx)
    local snaps = FOSnapshots.getProduction()
    local list, byKey = analyse(snaps)
    ctx.state.mode = ctx.state.mode or 1
    if ANALYSIS_MODES[ctx.state.mode] == nil then
        ctx.state.mode = 1
    end
    local mode = ANALYSIS_MODES[ctx.state.mode]
    local rows = {}
    local totalProfit, totalRun, totalSpan, best = 0, 0, 0, nil
    local totalOn, totalOnRun = 0, 0
    for _, a in ipairs(list) do
        totalProfit = totalProfit + a.profitPerDay * a.span
        totalRun = totalRun + a.run
        totalSpan = totalSpan + a.span * 1440
        totalOn = totalOn + a.on
        totalOnRun = totalOnRun + math.min(a.run, a.on)
        if best == nil or a.profitPerDay > best.profitPerDay then
            best = a
        end
        table.insert(rows, {
            key = a.key,
            icon = a.main ~= nil and g_fillTypeManager ~= nil and fillIcon(g_fillTypeManager:getFillTypeIndexByName(a.main)) or "factory",
            cells = {
                recipe = a.name,
                plant = {text = a.plant, color = "dim"},
                run = {value = a.runShare, text = T("prod_hoursDay", F.formatNumber(a.hoursPerDay, 1)), color = "good"},
                stopped = stoppedCell(a),
                out = perDayText(a.outPerDay),
                inp = perDayText(a.inPerDay),
                profit = {text = F.formatSignedMoney(a.profitPerDay), color = moneyColor(a.profitPerDay)},
                trend = trendBadge(a.trend),
            },
            sort = {recipe = F.lower(a.name), plant = F.lower(a.plant), run = a.runShare, stopped = a.stoppedShare or -1, out = a.outPerDay, inp = a.inPerDay,
                    profit = a.profitPerDay, trend = a.trend or -99},
        })
    end
    local days = #snaps
    local view = {
        kpis = {
            {label = T("prod_kpiAnaDays"), value = tostring(days), sub = days > 0 and T("prod_kpiAnaSince", FOSnapshots.dayLabel(snaps[1]))
                or T("prod_kpiAnaNone"), icon = "calendar", color = "accent"},
            {label = T("prod_kpiAnaProfit"), value = F.formatSignedMoney(totalProfit), sub = T("prod_kpiAnaProfitSub"), icon = "coins",
             color = moneyColor(totalProfit)},
            {label = T("prod_kpiAnaPerDay"), value = days > 0 and F.formatSignedMoney(totalProfit / days) or "-", sub = T("prod_kpiAnaPerDaySub"),
             icon = "up", color = moneyColor(totalProfit)},
            {label = T("prod_kpiBest"), value = best ~= nil and T("prod_perDay", F.formatSignedMoney(best.profitPerDay)) or "-",
             sub = best ~= nil and best.name or T("prod_noneShort"), icon = "star", color = "accent"},
            -- stopped while switched on (all recipes together); the running time of all time is its second line
            {label = T("prod_kpiAnaStopped"), value = totalOn > 0 and F.formatPercent((totalOn - totalOnRun) / totalOn) or "-",
             sub = T("prod_kpiAnaStoppedSub", totalSpan > 0 and F.formatPercent(totalRun / totalSpan) or "-"), icon = "clock",
             color = totalOn > 0 and (totalOn - totalOnRun) / totalOn >= 0.05 and "warn" or "good",
             progress = totalOn > 0 and (totalOn - totalOnRun) / totalOn or 0},
        },
        columns = {
            {key = "recipe", title = T("prod_colRecipe"), w = 130},
            {key = "plant", title = T("prod_colPlant"), w = 110},
            {key = "run", title = T("prod_colRun"), w = 120, kind = "bar"},
            {key = "stopped", title = T("prod_colStopped"), w = 70, kind = "badge"},
            {key = "out", title = T("prod_colOutDay")},
            {key = "inp", title = T("prod_colInDay"), w = 110, align = "right"},
            {key = "profit", title = T("prod_colProfitDay"), w = 110, align = "right"},
            {key = "trend", title = T("prod_colTrend"), w = 90, kind = "badge"},
        },
        rows = rows,
        sort = {key = "profit", desc = true},
        empty = T("prod_anaEmpty"),
        summary = days == 0 and {title = T("tab_production_analysis"), sub = T("prod_anaEmptyTitle"), icon = "calendar",
                                 notes = T("prod_anaEmpty")} or nil,
        detail = function(row) return analysisDetail(byKey[row.key]) end,
    }
    if mode ~= "table" and days > 0 then
        local bars = {}
        for _, snap in ipairs(FOSnapshots.last(snaps, 24)) do
            local k = snap.perDay
            if mode == "profit" then
                local profit = snap.profit * k
                table.insert(bars, {value = profit, label = FOSnapshots.chartLabel(snap), color = profit >= 0 and "good" or "bad",
                                    text = F.formatNumber(profit, 0)})
            else
                table.insert(bars, {value = snap.value * k, value2 = snap.costs * k, label = FOSnapshots.chartLabel(snap),
                                    color = "good", color2 = "bad"})
            end
        end
        view.main = "chart"
        view.chart = {title = T("prod_anaChart_" .. mode), legend = T("prod_anaLegend_" .. mode), bars = bars,
                      format = function(v) return F.formatMoney(v) end}
        view.detail = nil
        view.summary = {title = T("tab_production_analysis"), sub = T("prod_anaChart_" .. mode), icon = "coins", notes = T("prod_anaNote")}
    end
    view.tabAction = {text = T("prod_anaView", T("prod_anaMode_" .. mode)), run = function(c)
        c.state.mode = (c.state.mode or 1) % #ANALYSIS_MODES + 1
        return true
    end}
    return view
end

FarmOps.registerModule({
    id = "production",
    tabs = {
        {id = "plants", build = buildPlants},
        {id = "recipes", build = buildRecipes},
        {id = "stock", build = buildStock},
        {id = "profit", build = buildProfit},
        {id = "chains", build = buildChains},
        {id = "analysis", build = buildAnalysis},
    },
})
