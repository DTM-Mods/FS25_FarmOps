-- FASViewProduction: the Production module.
--   plants   every own production point: status, recipes switched on / running, inputs, output mode
--   recipes  every recipe: cycles per hour, inputs -> outputs, running costs, estimated profit; switch it on or off
--   stock    the input and output storage of every production point with fill bars; change an output's mode
--   profit   the recipes ranked by estimated profit per hour (table, or a chart with the tab button)
-- Data: FASProduction (scripts/data/FASProduction.lua). Changes go through the game's own functions/events after
-- ctx.confirm (FASProduction.setRecipeEnabled / setOutputMode).

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local PLANT_FILTERS = {"all", "attention", "running", "off"}
local RECIPE_FILTERS = {"all", "on", "off", "attention"}

local function statusBadge(status)
    return {text = T("prod_status_" .. status), color = FASProduction.STATUS_COLOR[status] or "dim"}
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
        return {text = T("prod_inputsLow", FASProduction.titles(plant.lowInputs, 2)), color = "warn"}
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
    return FASProduction.titles(names, 3)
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
        return {text = T("prod_lasts", duration(item.hoursLeft)), color = item.hoursLeft < FASProduction.LOW_HOURS and "warn" or "text"}
    end
    if item.full then
        return {text = T("prod_fullNow"), color = "bad"}
    end
    if item.hoursToFull ~= nil then
        return {text = T("prod_fullIn", duration(item.hoursToFull)), color = item.hoursToFull < FASProduction.LOW_HOURS and "warn" or "text"}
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
    if recipe == nil or not FASProduction.canChange(recipe.plant) then
        ctx.toast(T("prod_cannotChange"), "bad")
        return false
    end
    local on = not recipe.enabled
    local text = on and T("prod_confirmOn", recipe.name, recipe.plant.name) or T("prod_confirmOff", recipe.name, recipe.plant.name)
    ctx.confirm(text, function()
        if FASProduction.setRecipeEnabled(recipe, on) then
            ctx.toast(on and T("prod_switchedOn", recipe.name) or T("prod_switchedOff", recipe.name), "good")
        else
            ctx.toast(T("prod_cannotChange"), "bad")
        end
        return true
    end)
    return false
end

local function changeMode(item, ctx)
    if item == nil or not item.isOutput or not FASProduction.canChange(item.plant) then
        ctx.toast(T("prod_cannotChange"), "bad")
        return false
    end
    local nextMode = FASProduction.nextOutputMode(item.mode)
    ctx.confirm(T("prod_confirmMode", item.title, item.plant.name, modeText(nextMode)), function()
        if FASProduction.setOutputMode(item.plant, item.fillTypeIndex, nextMode) then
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
        table.insert(lines, {label = recipe.name, value = T("prod_status_" .. recipe.status), color = FASProduction.STATUS_COLOR[recipe.status]})
    end
    local fraction = plant.capacity > 0 and F.clamp(plant.used / plant.capacity, 0, 1) or 0
    table.insert(lines, {label = T("prod_storage"), value = F.formatPercent(fraction), bar = fraction, barColor = "info"})
    table.insert(lines, {label = T("prod_outputMode"), value = plant.outputMode ~= nil and modeText(plant.outputMode) or "-",
                         color = FASProduction.MODE_COLOR[plant.outputMode or "keep"]})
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
        table.insert(notes, T("prod_noteFull", #plant.fullOutputs > 0 and FASProduction.titles(plant.fullOutputs, 3) or T("prod_theOutputs")))
    end
    if #plant.lowInputs > 0 then
        table.insert(notes, T("prod_noteLow", FASProduction.titles(plant.lowInputs, 3)))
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
            FASProduction.MODE_COLOR[output.mode])
    end
    local notes = {}
    if recipe.status == "missing" and #recipe.missing > 0 then
        table.insert(notes, T("prod_noteMissing", FASProduction.titles(recipe.missing, 3)))
    elseif recipe.status == "full" then
        table.insert(notes, T("prod_noteFull", T("prod_theOutputs")))
    end
    if recipe.share < 1 then
        table.insert(notes, T("prod_noteShare", F.formatPercent(recipe.share)))
    end
    table.insert(notes, T("prod_notePrices"))
    local main = recipe.mainFillType
    local canChange = FASProduction.canChange(recipe.plant) and recipe.id ~= nil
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
             run = function(_, c) return toggleRecipe(FASProduction.recipeByKey(recipe.key), c) end},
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
        table.insert(lines, {label = T("prod_outputMode"), value = modeText(item.mode), color = FASProduction.MODE_COLOR[item.mode or "keep"]})
    end
    local time = timeText(item)
    table.insert(lines, {label = T("prod_time"), value = time.text, color = time.color})
    table.insert(lines, {label = T("prod_value"), value = F.formatMoney(item.value)})
    local actions = {}
    if item.isOutput then
        table.insert(actions, {text = T("prod_setMode", modeText(FASProduction.nextOutputMode(item.mode))),
            enabled = FASProduction.canChange(item.plant),
            run = function(_, c) return changeMode(FASProduction.stockByKey(item.key), c) end})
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
    local plants = FASProduction.getPlants()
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
                              color = FASProduction.MODE_COLOR[plant.outputMode or "keep"]},
                },
                sort = {name = F.lower(plant.name), status = FASProduction.STATUS_ORDER[plant.status] or 9,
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
        detail = function(row) return plantDetail(FASProduction.plantByKey(row.key)) end,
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
    local recipes = FASProduction.getRecipes()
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
                        status = FASProduction.STATUS_ORDER[recipe.status] or 9, cycles = recipe.cyclesPerHour,
                        cost = recipe.costPerHour, profit = recipe.profitPerHour},
            })
        end
    end
    return {
        kpis = {
            {label = T("prod_kpiRecipes"), value = tostring(#recipes), sub = T("prod_kpiRecipesSub", #FASProduction.getPlants()), icon = "factory"},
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
        detail = function(row) return recipeDetail(FASProduction.recipeByKey(row.key)) end,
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
    local plants = FASProduction.getPlants()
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
            if item.isInput and item.usePerHour > 0 and (item.level < 1 or (item.hoursLeft or 999) < FASProduction.LOW_HOURS) then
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
                    mode = item.isOutput and {text = modeText(item.mode), color = FASProduction.MODE_COLOR[item.mode or "keep"]}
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
        detail = function(row) return stockDetail(FASProduction.stockByKey(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- profit
---------------------------------------------------------------------------------------------------------------------

local function buildProfit(ctx)
    local ranked = {}
    for _, recipe in ipairs(FASProduction.getRecipes()) do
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
                    status = FASProduction.STATUS_ORDER[recipe.status] or 9, profit = recipe.profitPerHour,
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
            {label = T("prod_kpiRecipes"), value = tostring(#ranked), sub = T("prod_kpiRecipesSub", #FASProduction.getPlants()), icon = "factory"},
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
        detail = function(row) return recipeDetail(FASProduction.recipeByKey(row.key)) end,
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

FarmAssist.registerModule({
    id = "production",
    tabs = {
        {id = "plants", build = buildPlants},
        {id = "recipes", build = buildRecipes},
        {id = "stock", build = buildStock},
        {id = "profit", build = buildProfit},
    },
})
