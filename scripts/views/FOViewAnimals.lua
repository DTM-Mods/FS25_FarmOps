-- FOViewAnimals: the Animals module.
--   barns      every own animal building: animals and places, food left in days, water, straw, health, productivity;
--              details with every condition the game knows, the food groups and what to do
--   herds      every animal group: building, kind, age, count, health, reproduction progress
--   feed       food, water and straw of each building in days, what they use per day and month, the food groups
--   products   milk, pallets (eggs, wool, ...), manure and slurry: level against storage, made per day, value
--   breeding   groups that can have young: progress, next births, whether age, health and free places allow it
--   productivity  each building's productivity, where it is heading, what holds it back (food groups, water, straw,
--              full stores; health and cleanliness shown) and what 100 % would add per month
--   history    the server's daily snapshots (FOSnapshots): head count, births, losses, health, food per day for the farm
--              or one building; table or chart (tab button)
--   planner    feed plan: how long each food group lasts with the farm's stock, mixed rations (TMR) to mix from the
--              stock with their days of supply, what to add to balance a parallel ration
-- Data: FOAnimals (scripts/data/FOAnimals.lua), FOSnapshots; prices from FOMarket when that module is there.

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local MAX_LINES = 13
local BARN_FILTERS = {"all", "attention"}
local HERD_FILTERS = {"all", "lowHealth", "expecting"}
local PRODUCT_FILTERS = {"all", "full"}
local BREED_FILTERS = {"all", "ready", "notReady"}

---------------------------------------------------------------------------------------------------------------------
-- Shared bits
---------------------------------------------------------------------------------------------------------------------

local function dash()
    return {text = "-", color = "faint"}
end

local function pictureIcon(file, cell)
    if file ~= nil and file ~= "" then
        return {file = file, cell = cell}
    end
    return cell
end

local function productIcon(product)
    return pictureIcon(product.icon, product.kind == "pallets" and "box" or "drop")
end

local function percentCell(value)
    if value == nil then
        return dash()
    end
    return {text = F.formatPercent(value), color = F.levelColor(value)}
end

local function filterAction(filters, state)
    return {text = T("ui_filter", T("anim_filter_" .. filters[state.filter])), run = function(c)
        c.state.filter = c.state.filter % #filters + 1
        return true
    end}
end

local function initFilter(ctx, filters)
    ctx.state.filter = ctx.state.filter or 1
    if filters[ctx.state.filter] == nil then
        ctx.state.filter = 1
    end
    return filters[ctx.state.filter]
end

-- adds a detail line while there is room
local function lineAdder(lines)
    return function(label, value, color, bar, barColor)
        if #lines < MAX_LINES then
            table.insert(lines, {label = label, value = value or "-", color = color, bar = bar, barColor = barColor})
        end
    end
end

local function headerAdder(lines)
    return function(label)
        -- a header as the last line would stand alone
        if #lines < MAX_LINES - 1 then
            table.insert(lines, {label = label, value = "", header = true})
        end
    end
end

local function severityBadge(severity)
    if severity >= FOData.SEVERITY_CRITICAL then
        return {text = T("anim_badgeCritical"), color = "bad"}
    elseif severity >= FOData.SEVERITY_WARN then
        return {text = T("anim_badgeAttention"), color = "warn"}
    end
    return {text = T("anim_badgeFine"), color = "good"}
end

local function issueNotes(barn, max)
    local notes = {}
    for _, issue in ipairs(barn.issues) do
        if #notes >= (max or 5) then
            break
        end
        table.insert(notes, "- " .. (issue.text or ""))
    end
    if #notes == 0 then
        table.insert(notes, T("anim_allFine"))
    end
    return table.concat(notes, "\n")
end

local function needsAttention(barn)
    return barn.worst >= FOData.SEVERITY_WARN
end

local function noBarnsSummary()
    return {title = T("module_animals"), sub = T("anim_noBarnsTitle"), icon = "animal", notes = T("anim_noBarns")}
end

local function bestPrice(fillTypeIndex)
    if FOMarket ~= nil and FOMarket.getBestPrice ~= nil and fillTypeIndex ~= nil then
        return FOMarket.getBestPrice(fillTypeIndex)
    end
    return nil
end

local function bestStation(fillTypeIndex)
    if FOMarket ~= nil and FOMarket.getBestStation ~= nil and fillTypeIndex ~= nil then
        return FOMarket.getBestStation(fillTypeIndex)
    end
    return nil
end

local function productValue(product)
    local price = bestPrice(product.fillTypeIndex)
    if price == nil or price <= 0 then
        return nil, nil
    end
    return product.level * price, price
end

local function openAction(text, moduleId, tabId, rowKey)
    return {text = text, run = function(_, c)
        c.open(moduleId, tabId, rowKey)
    end}
end

---------------------------------------------------------------------------------------------------------------------
-- barns
---------------------------------------------------------------------------------------------------------------------

local function foodBar(barn)
    local food = barn.food
    if food == nil then
        return {value = 0, text = "-", color = "faint"}
    end
    if food.days == nil then
        return {value = food.ratio, text = F.formatPercent(food.ratio), color = "info"}
    end
    return {value = food.ratio, text = FOAnimals.daysText(food.days, true), color = FOAnimals.daysColor(food.days)}
end

local function waterCell(barn)
    local water = barn.water
    if water == nil then
        return dash()
    elseif water.automatic then
        return {text = T("anim_auto"), color = "info"}
    elseif water.days == nil then
        return {text = F.formatVolumeShort(water.level), color = "faint"}
    elseif water.level < 1 then
        return {text = T("anim_empty"), color = "bad"}
    end
    return {text = FOAnimals.daysText(water.days, true), color = FOAnimals.daysColor(water.days)}
end

local function strawCell(barn)
    local straw = barn.straw
    if straw == nil then
        return dash()
    elseif not straw.needed then
        return {text = F.formatVolumeShort(straw.level), color = "faint"}
    elseif straw.level < 1 then
        return {text = T("anim_empty"), color = "warn"}
    end
    return {text = FOAnimals.daysText(straw.days, true), color = FOAnimals.daysColor(straw.days)}
end

local function conditionLine(add, info)
    if info.disabled then
        add(info.title, info.valueText or "-", "faint")
        return
    end
    local value = info.valueText or (info.value ~= nil and F.formatVolumeShort(info.value))
        or (info.ratio ~= nil and F.formatPercent(info.ratio)) or "-"
    local color = info.ratio ~= nil and F.levelColor(info.ratio, info.inverted) or "text"
    add(info.title, value, color, info.ratio, color)
end

local function barnDetail(barn)
    if barn == nil then
        return nil
    end
    local lines = {}
    local add, header = lineAdder(lines), headerAdder(lines)
    add(T("anim_animals"), string.format("%d / %d", barn.count, barn.capacity), barn.free == 0 and "warn" or "text",
        barn.fill, "info")
    if barn.health ~= nil then
        add(T("anim_health"), F.formatPercent(barn.health), F.levelColor(barn.health), barn.health, F.levelColor(barn.health))
    end
    if barn.food ~= nil then
        local food = barn.food
        add(T("anim_foodLeft"), FOAnimals.daysText(food.days), FOAnimals.daysColor(food.days), food.ratio,
            FOAnimals.daysColor(food.days))
    end
    -- every condition as the game's animal screen lists it (productivity, water, straw, products, workers, ...);
    -- pallet goods from our own numbers: the game's list reads levels only the server keeps (a client would see 0)
    local pallets = {}
    for _, product in ipairs(barn.products) do
        if product.kind == "pallets" then
            pallets[product.title] = product
        end
    end
    for _, info in ipairs(barn.conditions) do
        local product = pallets[info.title]
        if product ~= nil and not info.disabled then
            info = {title = info.title, value = product.level, ratio = product.ratio, inverted = true}
        end
        conditionLine(add, info)
    end
    if barn.food ~= nil and #barn.food.groups > 0 then
        header(T("anim_foodGroups"))
        for _, group in ipairs(barn.food.groups) do
            add(group.title, F.formatVolumeShort(group.level), group.level > 0 and "text" or "faint", group.share, "accent")
        end
    end
    local actions = {openAction(T("anim_actFeed"), "animals", "feed", barn.key)}
    if barn.herds[1] ~= nil then
        table.insert(actions, openAction(T("anim_actHerds"), "animals", "herds", barn.herds[1].key))
    end
    if barn.products[1] ~= nil then
        table.insert(actions, openAction(T("anim_actProducts"), "animals", "products", barn.products[1].key))
    end
    return {
        title = barn.name,
        sub = barn.typeTitle .. "  ·  " .. T("anim_placesUsed", barn.count, barn.capacity),
        image = barn.image,
        icon = "animal",
        badge = severityBadge(barn.worst),
        lines = lines,
        notes = issueNotes(barn, 5),
        actions = actions,
    }
end

function FOAnimals.detail(barn)
    return barnDetail(barn)
end

local function buildBarns(ctx)
    local barns = FOAnimals.getBarns()
    local filter = initFilter(ctx, BARN_FILTERS)
    local rows = {}
    local animals, places, healthSum, prodSum, prodCount, attention = 0, 0, 0, 0, 0, 0
    local lowest = nil
    for _, barn in ipairs(barns) do
        animals = animals + barn.count
        places = places + barn.capacity
        if barn.health ~= nil then
            healthSum = healthSum + barn.health * barn.count
        end
        if barn.productivity ~= nil and barn.count > 0 then
            prodSum = prodSum + barn.productivity * barn.count
            prodCount = prodCount + barn.count
        end
        if needsAttention(barn) then
            attention = attention + 1
        end
        if barn.food ~= nil and barn.food.days ~= nil and (lowest == nil or barn.food.days < lowest.food.days) then
            lowest = barn
        end
        if filter == "all" or needsAttention(barn) then
            table.insert(rows, {
                key = barn.key,
                icon = pictureIcon(barn.image, "animal"),
                cells = {
                    name = barn.name,
                    type = barn.typeTitle,
                    animals = {value = barn.fill, text = string.format("%d/%d", barn.count, barn.capacity),
                               color = barn.free == 0 and "warn" or "info"},
                    food = foodBar(barn),
                    water = waterCell(barn),
                    straw = strawCell(barn),
                    health = percentCell(barn.health),
                    prod = percentCell(barn.productivity),
                },
                sort = {name = F.lower(barn.name), type = barn.typeTitle, animals = barn.count,
                        food = barn.food ~= nil and barn.food.days or 9999,
                        water = barn.water ~= nil and (barn.water.automatic and 9999 or (barn.water.days or 9998)) or 10000,
                        straw = barn.straw ~= nil and (barn.straw.days or 9998) or 10000,
                        health = barn.health or 2, prod = barn.productivity or 2},
            })
        end
    end
    local health = animals > 0 and healthSum / animals or nil
    local productivity = prodCount > 0 and prodSum / prodCount or nil
    return {
        kpis = {
            {label = T("anim_kpiAnimals"), value = F.formatNumber(animals), sub = T("anim_kpiAnimalsSub", places, #barns),
             icon = "animal", color = "accent", progress = places > 0 and animals / places or 0},
            {label = T("anim_kpiLowestFood"), value = lowest ~= nil and FOAnimals.daysText(lowest.food.days) or "-",
             sub = lowest ~= nil and lowest.name or T("anim_kpiNoFoodUse"), icon = "wheat",
             color = lowest ~= nil and FOAnimals.daysColor(lowest.food.days) or "faint"},
            {label = T("anim_kpiHealth"), value = health ~= nil and F.formatPercent(health) or "-", sub = T("anim_kpiHealthSub"),
             icon = "heart", color = health ~= nil and F.levelColor(health) or "faint", progress = health or 0},
            {label = T("anim_kpiProductivity"), value = productivity ~= nil and F.formatPercent(productivity) or "-",
             sub = T("anim_kpiProductivitySub"), icon = "star", color = productivity ~= nil and F.levelColor(productivity) or "faint",
             progress = productivity or 0},
            {label = T("anim_kpiAttention"), value = tostring(attention), sub = T("anim_kpiAttentionSub"),
             icon = attention > 0 and "warn" or "check", color = attention > 0 and "warn" or "good"},
        },
        columns = {
            {key = "name", title = T("anim_colBuilding")},
            {key = "type", title = T("anim_colType"), w = 110},
            {key = "animals", title = T("anim_colAnimals"), w = 150, kind = "bar"},
            {key = "food", title = T("anim_colFood"), w = 150, kind = "bar"},
            {key = "water", title = T("anim_colWater"), w = 95, kind = "badge"},
            {key = "straw", title = T("anim_colStraw"), w = 95, kind = "badge"},
            {key = "health", title = T("anim_colHealth"), w = 75, align = "right"},
            {key = "prod", title = T("anim_colProd"), w = 75, align = "right"},
        },
        rows = rows,
        sort = {key = "name"},
        empty = #barns == 0 and T("anim_noBarns") or T("anim_noMatch"),
        summary = #barns == 0 and noBarnsSummary() or nil,
        detail = function(row) return barnDetail(FOAnimals.getBarn(row.key)) end,
        tabAction = filterAction(BARN_FILTERS, ctx.state),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- herds
---------------------------------------------------------------------------------------------------------------------

local function herdStatus(herd)
    if not herd.breeds then
        return {text = T("anim_statusNoBreeding"), color = "faint"}
    elseif not herd.ageOk then
        return {text = T("anim_statusYoung"), color = "info"}
    elseif not herd.healthOk then
        return {text = T("anim_statusHealthLow"), color = "warn"}
    elseif herd.monthsToBirth ~= nil then
        return {text = T("anim_statusYoungIn", FOAnimals.monthsText(herd.monthsToBirth)), color = "violet"}
    end
    return {text = T("anim_statusReady"), color = "good"}
end

local function reproBar(herd)
    if not herd.breeds then
        return {value = 0, text = "-", color = "faint"}
    end
    return {value = herd.progress, text = F.formatPercent(herd.progress), color = herd.canReproduce and "violet" or "faint"}
end

local function herdDetail(herd)
    if herd == nil then
        return nil
    end
    local barn = herd.barn
    local lines = {}
    local add = lineAdder(lines)
    add(T("anim_building"), barn.name)
    add(T("anim_animals"), F.formatNumber(herd.count))
    add(T("anim_age"), FOAnimals.ageText(herd.age))
    add(T("anim_health"), F.formatPercent(herd.health), F.levelColor(herd.health), herd.health, F.levelColor(herd.health))
    if herd.breeds then
        add(T("anim_reproduction"), F.formatPercent(herd.progress), herd.canReproduce and "violet" or "faint", herd.progress, "violet")
        local status = herdStatus(herd)
        add(T("anim_nextYoung"), status.text, status.color)
    else
        add(T("anim_reproduction"), T("anim_statusNoBreeding"), "faint")
    end
    if herd.value ~= nil then
        add(T("anim_value"), F.formatMoney(herd.value) .. "  (" .. T("anim_perAnimal", F.formatMoney(herd.price)) .. ")", "accent")
    end
    if herd.riding ~= nil then
        add(T("anim_riding"), F.formatPercent(herd.riding), F.levelColor(herd.riding), herd.riding, "info")
    end
    if herd.dirt ~= nil then
        add(T("anim_clean"), F.formatPercent(1 - herd.dirt), F.levelColor(1 - herd.dirt), 1 - herd.dirt, "info")
    end
    if herd.foodPerDay > 0 then
        add(T("anim_foodPerDay"), F.formatVolume(herd.foodPerDay))
    end
    if herd.waterPerDay > 0 then
        add(T("anim_waterPerDay"), F.formatVolume(herd.waterPerDay))
    end
    if herd.strawPerDay > 0 then
        add(T("anim_strawPerDay"), F.formatVolume(herd.strawPerDay))
    end
    for _, out in ipairs(herd.outputs) do
        add(T("anim_givesPerDay", F.getFillTypeTitle(out.fillTypeIndex)), F.formatVolume(out.perDay), "good")
    end
    local badge
    if herd.health < FOAnimals.HEALTH_WARN then
        badge = {text = T("anim_badgeHealthLow"), color = "bad"}
    elseif herd.breeds and herd.canReproduce and herd.progress > 0 then
        badge = {text = T("anim_badgeExpecting"), color = "violet"}
    else
        badge = {text = T("anim_badgeHealthy"), color = "good"}
    end
    local actions = {openAction(T("anim_actBuilding"), "animals", "barns", barn.key),
                     openAction(T("anim_actFeed"), "animals", "feed", barn.key)}
    if herd.breeds then
        table.insert(actions, openAction(T("anim_actBreeding"), "animals", "breeding", herd.key))
    end
    return {
        title = herd.name or herd.title,
        sub = (herd.name ~= nil and (herd.title .. "  ·  ") or "") .. barn.typeTitle .. "  ·  " .. barn.name,
        image = herd.image,
        icon = "animal",
        badge = badge,
        lines = lines,
        notes = T("anim_herdNote"),
        actions = actions,
    }
end

local function herdPasses(herd, filter)
    if filter == "lowHealth" then
        return herd.health < FOAnimals.HEALTH_WARN
    elseif filter == "expecting" then
        return herd.breeds == true and herd.canReproduce == true and herd.progress > 0
    end
    return true
end

local function buildHerds(ctx)
    local barns = FOAnimals.getBarns()
    local herds = barns.herds
    local filter = initFilter(ctx, HERD_FILTERS)
    local rows = {}
    local animals, healthSum, low, expecting, value, hasValue, young = 0, 0, 0, 0, 0, false, 0
    for _, herd in ipairs(herds) do
        animals = animals + herd.count
        healthSum = healthSum + herd.health * herd.count
        if herd.health < FOAnimals.HEALTH_WARN then
            low = low + 1
        end
        if herd.breeds and herd.canReproduce and herd.progress > 0 then
            expecting = expecting + herd.count
        end
        if herd.breeds and not herd.ageOk then
            young = young + herd.count
        end
        if herd.value ~= nil then
            value = value + herd.value
            hasValue = true
        end
        if herdPasses(herd, filter) then
            table.insert(rows, {
                key = herd.key,
                icon = pictureIcon(herd.image, "animal"),
                cells = {
                    barn = herd.barn.name,
                    animal = herd.name ~= nil and (herd.name .. " (" .. herd.title .. ")") or herd.title,
                    age = FOAnimals.ageText(herd.age),
                    count = F.formatNumber(herd.count),
                    health = {value = herd.health, text = F.formatPercent(herd.health), color = F.levelColor(herd.health)},
                    repro = reproBar(herd),
                    status = herdStatus(herd),
                },
                sort = {barn = F.lower(herd.barn.name), animal = F.lower(herd.title), age = herd.age, count = herd.count,
                        health = herd.health, repro = herd.breeds and herd.progress or -1, status = herd.monthsToBirth or 99},
            })
        end
    end
    local health = animals > 0 and healthSum / animals or nil
    return {
        kpis = {
            {label = T("anim_kpiGroups"), value = tostring(#herds), sub = T("anim_kpiGroupsSub", animals), icon = "animal",
             color = "accent"},
            {label = T("anim_kpiHealth"), value = health ~= nil and F.formatPercent(health) or "-", sub = T("anim_kpiHealthSub"),
             icon = "heart", color = health ~= nil and F.levelColor(health) or "faint", progress = health or 0},
            {label = T("anim_kpiLowHealth"), value = tostring(low), sub = T("anim_kpiLowHealthSub"), icon = "warn",
             color = low > 0 and "bad" or "good"},
            {label = T("anim_kpiExpecting"), value = F.formatNumber(expecting), sub = T("anim_kpiExpectingSub", young),
             icon = "plus", color = "violet"},
            {label = T("anim_kpiValue"), value = hasValue and F.formatMoney(value, true) or "-", sub = T("anim_kpiValueSub"),
             icon = "coins", color = hasValue and "accent" or "faint"},
        },
        columns = {
            {key = "barn", title = T("anim_colBuilding"), w = 170},
            {key = "animal", title = T("anim_colAnimal")},
            {key = "age", title = T("anim_colAge"), w = 95},
            {key = "count", title = T("anim_colCount"), w = 60, align = "right"},
            {key = "health", title = T("anim_colHealth"), w = 150, kind = "bar"},
            {key = "repro", title = T("anim_colRepro"), w = 150, kind = "bar"},
            {key = "status", title = T("anim_colStatus"), w = 150},
        },
        rows = rows,
        sort = {key = "barn"},
        empty = #barns == 0 and T("anim_noBarns") or (#herds == 0 and T("anim_noAnimals") or T("anim_noMatch")),
        summary = #barns == 0 and noBarnsSummary() or nil,
        detail = function(row) return herdDetail(FOAnimals.getHerd(row.key)) end,
        tabAction = filterAction(HERD_FILTERS, ctx.state),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- feed
---------------------------------------------------------------------------------------------------------------------

local function waterBar(barn)
    local water = barn.water
    if water == nil then
        return {value = 0, text = "-", color = "faint"}
    elseif water.automatic then
        return {value = 1, text = T("anim_auto"), color = "info"}
    elseif water.days == nil then
        return {value = water.ratio, text = F.formatPercent(water.ratio), color = "info"}
    elseif water.level < 1 then
        return {value = 0, text = T("anim_empty"), color = "bad"}
    end
    return {value = water.ratio, text = FOAnimals.daysText(water.days, true), color = FOAnimals.daysColor(water.days)}
end

local function feedDetail(barn)
    if barn == nil then
        return nil
    end
    local food, water, straw = barn.food, barn.water, barn.straw
    local lines = {}
    local add, header = lineAdder(lines), headerAdder(lines)
    local notes = {}
    if food ~= nil then
        add(T("anim_trough"), F.formatVolume(food.level), FOAnimals.daysColor(food.days), food.ratio, FOAnimals.daysColor(food.days))
        add(T("anim_lasts"), FOAnimals.daysText(food.days), FOAnimals.daysColor(food.days))
        add(T("anim_usedPerDay"), F.formatVolume(food.perDay))
        add(T("anim_usedPerMonth"), F.formatVolume(food.perMonth))
        if food.perDay > 0 then
            table.insert(notes, T("anim_feedFillNote", F.formatVolume(food.toFill), FOAnimals.daysText(food.fullDays)))
        else
            table.insert(notes, T("anim_feedNoAnimals"))
        end
        if food.hasRobot then
            table.insert(notes, T("anim_feedRobotNote"))
        end
    end
    if water ~= nil then
        if water.automatic then
            add(T("anim_water"), T("anim_waterAuto"), "info")
            add(T("anim_waterPerDay"), F.formatVolume(water.perDay))
            if water.costPerMonth ~= nil and water.costPerMonth > 0 then
                table.insert(notes, T("anim_waterCostNote", F.formatMoney(water.costPerMonth)))
            end
        else
            local color = water.level < 1 and water.perDay > 0 and "bad" or FOAnimals.daysColor(water.days)
            add(T("anim_water"), F.formatVolume(water.level), color, water.ratio, color)
            add(T("anim_waterPerDay"), F.formatVolume(water.perDay) .. "  ·  " .. FOAnimals.daysText(water.days), color)
        end
    end
    if straw ~= nil and (straw.needed or straw.level > 0) then
        local color = straw.needed and (straw.level < 1 and "warn" or FOAnimals.daysColor(straw.days)) or "faint"
        add(T("anim_straw"), F.formatVolume(straw.level), color, straw.ratio, color)
        add(T("anim_strawPerDay"), F.formatVolume(straw.perDay) .. "  ·  " .. FOAnimals.daysText(straw.days), color)
    end
    if food ~= nil and #food.groups > 0 then
        header(T("anim_foodGroups"))
        for _, group in ipairs(food.groups) do
            local label = group.title
            if group.weight ~= nil and not string.find(label, "%", 1, true) then
                label = T("anim_groupWeight", group.title, F.formatPercent(group.weight))
            end
            add(label, F.formatVolumeShort(group.level) .. "  ·  " .. F.formatPercent(group.share),
                group.level > 0 and "text" or "faint", group.share, "accent")
        end
    end
    return {
        title = barn.name,
        sub = barn.typeTitle .. "  ·  " .. T("anim_placesUsed", barn.count, barn.capacity),
        image = barn.image,
        icon = "wheat",
        badge = food ~= nil and food.days ~= nil and {text = FOAnimals.daysText(food.days), color = FOAnimals.daysColor(food.days)}
            or nil,
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {openAction(T("anim_actBuilding"), "animals", "barns", barn.key),
                   barn.herds[1] ~= nil and openAction(T("anim_actHerds"), "animals", "herds", barn.herds[1].key) or nil},
    }
end

local function buildFeed(ctx)
    local barns = FOAnimals.getBarns()
    local rows = {}
    local foodDay, foodMonth, waterDay, waterAuto, waterCost, strawDay = 0, 0, 0, 0, 0, 0
    local lowest = nil
    for _, barn in ipairs(barns) do
        local food, water, straw = barn.food, barn.water, barn.straw
        if food ~= nil then
            foodDay = foodDay + food.perDay
            foodMonth = foodMonth + food.perMonth
            if food.days ~= nil and (lowest == nil or food.days < lowest.food.days) then
                lowest = barn
            end
        end
        if water ~= nil then
            waterDay = waterDay + water.perDay
            if water.automatic then
                waterAuto = waterAuto + water.perDay
                waterCost = waterCost + (water.costPerMonth or 0)
            end
        end
        if straw ~= nil and straw.needed then
            strawDay = strawDay + straw.perDay
        end
        table.insert(rows, {
            key = barn.key,
            icon = pictureIcon(barn.image, "animal"),
            cells = {
                name = barn.name,
                type = barn.typeTitle,
                food = foodBar(barn),
                trough = food ~= nil and (F.formatNumber(food.level) .. " / " .. F.formatNumber(food.capacity)) or dash(),
                perDay = food ~= nil and F.formatVolumeShort(food.perDay) or dash(),
                perMonth = food ~= nil and F.formatVolumeShort(food.perMonth) or dash(),
                water = waterBar(barn),
                straw = strawCell(barn),
            },
            sort = {name = F.lower(barn.name), type = barn.typeTitle, food = food ~= nil and food.days or 9999,
                    trough = food ~= nil and food.level or -1, perDay = food ~= nil and food.perDay or -1,
                    perMonth = food ~= nil and food.perMonth or -1,
                    water = water ~= nil and (water.automatic and 9999 or (water.days or 9998)) or 10000,
                    straw = straw ~= nil and (straw.days or 9998) or 10000},
        })
    end
    return {
        kpis = {
            {label = T("anim_kpiFoodDay"), value = F.formatVolumeShort(foodDay), sub = T("anim_kpiFoodDaySub"), icon = "wheat",
             color = "accent"},
            {label = T("anim_kpiFoodMonth"), value = F.formatVolumeShort(foodMonth), sub = T("anim_kpiFoodMonthSub"),
             icon = "calendar", color = "info"},
            {label = T("anim_kpiLowestFood"), value = lowest ~= nil and FOAnimals.daysText(lowest.food.days) or "-",
             sub = lowest ~= nil and lowest.name or T("anim_kpiNoFoodUse"), icon = "clock",
             color = lowest ~= nil and FOAnimals.daysColor(lowest.food.days) or "faint"},
            {label = T("anim_kpiWaterDay"), value = F.formatVolumeShort(waterDay),
             sub = waterAuto > 0 and T("anim_kpiWaterAutoSub", F.formatMoney(waterCost)) or T("anim_kpiWaterSub"),
             icon = "drop", color = "info"},
            {label = T("anim_kpiStrawDay"), value = F.formatVolumeShort(strawDay), sub = T("anim_kpiStrawSub"), icon = "bale",
             color = strawDay > 0 and "accent" or "faint"},
        },
        columns = {
            {key = "name", title = T("anim_colBuilding")},
            {key = "type", title = T("anim_colType"), w = 100},
            {key = "food", title = T("anim_colFood"), w = 150, kind = "bar"},
            {key = "trough", title = T("anim_colTrough"), w = 130, align = "right"},
            {key = "perDay", title = T("anim_colPerDay"), w = 90, align = "right"},
            {key = "perMonth", title = T("anim_colPerMonth"), w = 95, align = "right"},
            {key = "water", title = T("anim_colWater"), w = 140, kind = "bar"},
            {key = "straw", title = T("anim_colStraw"), w = 90, kind = "badge"},
        },
        rows = rows,
        sort = {key = "food"},
        empty = T("anim_noBarns"),
        summary = #barns == 0 and noBarnsSummary() or nil,
        detail = function(row) return feedDetail(FOAnimals.getBarn(row.key)) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- products
---------------------------------------------------------------------------------------------------------------------

local function productState(product)
    if product.missingStore then
        return {text = T("anim_stateNoStore"), color = "faint"}
    elseif product.ratio >= 0.999 then
        return {text = T("anim_stateFull"), color = "bad"}
    elseif product.ratio > FOAnimals.TANK_WARN then
        return {text = T("anim_stateAlmostFull"), color = "warn"}
    elseif product.perDay <= 0 and product.perDayFull > 0 then
        return {text = T("anim_stateStopped"), color = "warn"}
    elseif product.level <= 0 then
        return {text = T("anim_stateEmpty"), color = "faint"}
    end
    return {text = T("anim_stateOk"), color = "good"}
end

local function productDetail(product)
    if product == nil then
        return nil
    end
    local barn = product.barn
    local lines = {}
    local add = lineAdder(lines)
    local color = F.levelColor(product.ratio, true)
    add(T("anim_building"), barn.name)
    if product.missingStore then
        add(T("anim_inStore"), F.formatVolume(product.level), "faint")
        add(T("anim_storage"), T("anim_stateNoStore"), "warn")
    else
        add(T("anim_inStore"), F.formatVolume(product.level), color, product.ratio, color)
        add(T("anim_storage"), F.formatVolume(product.capacity))
        add(T("anim_free"), F.formatVolume(product.free), product.ratio > FOAnimals.TANK_WARN and "warn" or "text")
    end
    add(T("anim_madePerDay"), F.formatVolume(product.perDay), product.perDay > 0 and "good" or "warn")
    if product.perDayFull > product.perDay + 0.5 then
        add(T("anim_madePerDayFull"), F.formatVolume(product.perDayFull), "dim")
    end
    add(T("anim_madePerMonth"), F.formatVolume(product.perDay * math.max(1, F.now().daysPerPeriod or 1)))
    if product.daysToFull ~= nil then
        add(T("anim_fullIn"), FOAnimals.daysText(product.daysToFull), FOAnimals.daysColor(product.daysToFull))
    end
    if barn.productivity ~= nil and (product.kind == "milk" or product.kind == "pallets") then
        add(T("anim_productivity"), F.formatPercent(barn.productivity), F.levelColor(barn.productivity), barn.productivity,
            F.levelColor(barn.productivity))
    end
    local value, price = productValue(product)
    if value ~= nil then
        add(T("anim_value"), F.formatMoney(value), "accent")
        local station = bestStation(product.fillTypeIndex)
        add(T("anim_bestPrice"), F.formatPrice(price) .. (station ~= nil and station.name ~= nil and ("  ·  " .. station.name) or ""))
    end
    local notes = {T("anim_productNote_" .. product.kind)}
    if product.missingStore then
        table.insert(notes, T("anim_issueNoStore", product.title))
    end
    if product.noStraw then
        table.insert(notes, T("anim_noStrawNoManure"))
    end
    if product.palletLimit then
        table.insert(notes, T("anim_issuePalletLimit"))
    end
    local actions = {openAction(T("anim_actBuilding"), "animals", "barns", barn.key)}
    if value ~= nil then
        table.insert(actions, openAction(T("anim_actPrices"), "market", "prices", product.fillTypeIndex))
    end
    return {
        title = product.title,
        sub = barn.name .. "  ·  " .. barn.typeTitle,
        image = product.icon,
        icon = product.kind == "pallets" and "box" or "drop",
        badge = productState(product),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = actions,
    }
end

local function buildProducts(ctx)
    local barns = FOAnimals.getBarns()
    local products = barns.products
    local filter = initFilter(ctx, PRODUCT_FILTERS)
    local rows = {}
    local milk, pallets, manure, full, total, hasValue = 0, 0, 0, 0, 0, false
    for _, product in ipairs(products) do
        if product.kind == "milk" then
            milk = milk + product.level
        elseif product.kind == "pallets" then
            pallets = pallets + product.level
        else
            manure = manure + product.level
        end
        local isFull = product.capacity > 0 and product.ratio > FOAnimals.TANK_WARN
        if isFull then
            full = full + 1
        end
        local value = productValue(product)
        if value ~= nil then
            total = total + value
            hasValue = true
        end
        if filter == "all" or isFull then
            table.insert(rows, {
                key = product.key,
                icon = productIcon(product),
                cells = {
                    product = product.title,
                    barn = product.barn.name,
                    level = product.missingStore and {value = 0, text = "-", color = "faint"}
                        or {value = product.ratio, text = F.formatPercent(product.ratio), color = F.levelColor(product.ratio, true)},
                    amount = product.missingStore and F.formatVolumeShort(product.level)
                        or (F.formatNumber(product.level) .. " / " .. F.formatVolumeShort(product.capacity)),
                    perDay = product.perDay > 0 and F.formatVolumeShort(product.perDay) or dash(),
                    value = value ~= nil and F.formatMoney(value) or dash(),
                    state = productState(product),
                },
                sort = {product = F.lower(product.title), barn = F.lower(product.barn.name), level = product.ratio,
                        amount = product.level, perDay = product.perDay, value = value or 0, state = -product.ratio},
            })
        end
    end
    return {
        kpis = {
            {label = T("anim_kpiMilk"), value = F.formatVolumeShort(milk), sub = T("anim_kpiMilkSub"), icon = "drop", color = "info"},
            {label = T("anim_kpiPallets"), value = F.formatVolumeShort(pallets), sub = T("anim_kpiPalletsSub"), icon = "box",
             color = "accent"},
            {label = T("anim_kpiManure"), value = F.formatVolumeShort(manure), sub = T("anim_kpiManureSub"), icon = "leaf",
             color = "lime"},
            {label = T("anim_kpiFull"), value = tostring(full), sub = T("anim_kpiFullSub"), icon = full > 0 and "warn" or "check",
             color = full > 0 and "warn" or "good"},
            {label = T("anim_kpiProductValue"), value = hasValue and F.formatMoney(total, true) or "-",
             sub = hasValue and T("anim_kpiProductValueSub") or T("anim_kpiNoPrices"), icon = "coins",
             color = hasValue and "accent" or "faint"},
        },
        columns = {
            {key = "product", title = T("anim_colProduct"), w = 150},
            {key = "barn", title = T("anim_colBuilding")},
            {key = "level", title = T("anim_colLevel"), w = 160, kind = "bar"},
            {key = "amount", title = T("anim_colAmount"), w = 150, align = "right"},
            {key = "perDay", title = T("anim_colPerDay"), w = 90, align = "right"},
            {key = "value", title = T("anim_colValue"), w = 100, align = "right"},
            {key = "state", title = T("anim_colState"), w = 130, kind = "badge"},
        },
        rows = rows,
        sort = {key = "level", desc = true},
        empty = #barns == 0 and T("anim_noBarns") or (#products == 0 and T("anim_noProducts") or T("anim_noMatch")),
        summary = #barns == 0 and noBarnsSummary() or nil,
        detail = function(row) return productDetail(FOAnimals.getProduct(row.key)) end,
        tabAction = filterAction(PRODUCT_FILTERS, ctx.state),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- breeding
---------------------------------------------------------------------------------------------------------------------

local function breedBadge(herd)
    if not herd.ageOk then
        return {text = T("anim_reqTooYoung"), color = "info"}
    elseif not herd.healthOk then
        return {text = T("anim_reqHealth"), color = "warn"}
    elseif herd.barn.free <= 0 then
        return {text = T("anim_reqNoRoom"), color = "bad"}
    elseif not herd.canReproduce then
        return {text = T("anim_reqNotReady"), color = "faint"}
    end
    return {text = T("anim_reqReady"), color = "good"}
end

local function breedDetail(herd)
    if herd == nil then
        return nil
    end
    local barn = herd.barn
    local lines = {}
    local add = lineAdder(lines)
    add(T("anim_building"), barn.name)
    add(T("anim_animals"), F.formatNumber(herd.count))
    add(T("anim_age"), FOAnimals.ageText(herd.age), herd.ageOk and "good" or "warn")
    add(T("anim_breedingAge"), T("anim_fromAge", FOAnimals.ageText(herd.minAge)))
    local healthColor = herd.healthOk and "good" or "warn"
    add(T("anim_health"), F.formatPercent(herd.health), healthColor, herd.health, healthColor)
    add(T("anim_healthNeeded"), T("anim_atLeast", F.formatPercent(herd.minHealth)))
    add(T("anim_reproduction"), F.formatPercent(herd.progress), herd.canReproduce and "violet" or "faint", herd.progress, "violet")
    if herd.duration ~= nil and herd.duration > 0 then
        add(T("anim_duration"), T("anim_monthsN", herd.duration))
    end
    add(T("anim_nextYoung"), herd.monthsToBirth ~= nil and FOAnimals.monthsText(herd.monthsToBirth) or "-",
        herd.monthsToBirth ~= nil and "violet" or "faint")
    local possible = math.min(herd.births or 0, barn.free)
    add(T("anim_expectedYoung"), herd.canReproduce and string.format("+%d", possible) or "-", herd.canReproduce and "good" or "faint")
    add(T("anim_freePlaces"), string.format("%d / %d", barn.free, barn.capacity), barn.free < (herd.births or 0) and "warn" or "text")
    local notes = {T("anim_breedingNote")}
    if herd.canReproduce and barn.free < (herd.births or 0) then
        table.insert(notes, T("anim_breedingCapped", barn.free))
    end
    if not herd.ageOk then
        table.insert(notes, T("anim_breedingTooYoung", FOAnimals.ageText(herd.minAge)))
    elseif not herd.healthOk then
        table.insert(notes, T("anim_breedingHealth", F.formatPercent(herd.minHealth)))
    end
    return {
        title = herd.name or herd.title,
        sub = barn.typeTitle .. "  ·  " .. barn.name,
        image = herd.image,
        icon = "animal",
        badge = breedBadge(herd),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {openAction(T("anim_actHerds"), "animals", "herds", herd.key),
                   openAction(T("anim_actBuilding"), "animals", "barns", barn.key)},
    }
end

local function breedPasses(herd, filter)
    local ready = herd.canReproduce and herd.barn.free > 0
    if filter == "ready" then
        return ready
    elseif filter == "notReady" then
        return not ready
    end
    return true
end

local function buildBreeding(ctx)
    local barns = FOAnimals.getBarns()
    local filter = initFilter(ctx, BREED_FILTERS)
    local rows = {}
    local groups, animals, nextMonth, notReady, soonest = 0, 0, 0, 0, nil
    local freeByBarn = {}
    local seenBarn = {}
    for _, herd in ipairs(barns.herds) do
        if herd.breeds then
            groups = groups + 1
            animals = animals + herd.count
            local barn = herd.barn
            if not seenBarn[barn.key] then
                seenBarn[barn.key] = true
                freeByBarn[barn.key] = barn.free
            end
            if herd.canReproduce and herd.monthsToBirth ~= nil then
                if herd.monthsToBirth <= 1 then
                    -- births of one building share its free places
                    local possible = math.min(herd.births or 0, freeByBarn[barn.key])
                    freeByBarn[barn.key] = freeByBarn[barn.key] - possible
                    nextMonth = nextMonth + possible
                end
                if soonest == nil or herd.monthsToBirth < soonest then
                    soonest = herd.monthsToBirth
                end
            end
            if not herd.canReproduce or barn.free <= 0 then
                notReady = notReady + 1
            end
            if breedPasses(herd, filter) then
                table.insert(rows, {
                    key = herd.key,
                    icon = pictureIcon(herd.image, "animal"),
                    cells = {
                        animal = herd.name ~= nil and (herd.name .. " (" .. herd.title .. ")") or herd.title,
                        barn = barn.name,
                        count = F.formatNumber(herd.count),
                        age = FOAnimals.ageText(herd.age),
                        progress = {value = herd.progress, text = F.formatPercent(herd.progress),
                                    color = herd.canReproduce and "violet" or "faint"},
                        next = herd.monthsToBirth ~= nil and {text = FOAnimals.monthsText(herd.monthsToBirth), color = "violet"} or dash(),
                        births = herd.canReproduce and string.format("+%d", math.min(herd.births or 0, barn.free)) or dash(),
                        req = breedBadge(herd),
                    },
                    sort = {animal = F.lower(herd.title), barn = F.lower(barn.name), count = herd.count, age = herd.age,
                            progress = herd.progress, next = herd.monthsToBirth or 99,
                            births = herd.canReproduce and math.min(herd.births or 0, barn.free) or -1,
                            req = herd.canReproduce and 0 or 1},
                })
            end
        end
    end
    local free = 0
    for key in pairs(seenBarn) do
        local barn = FOAnimals.getBarn(key)
        if barn ~= nil then
            free = free + barn.free
        end
    end
    return {
        kpis = {
            {label = T("anim_kpiBreedGroups"), value = tostring(groups), sub = T("anim_kpiGroupsSub", animals), icon = "animal",
             color = "accent"},
            {label = T("anim_kpiBirthsNext"), value = string.format("+%d", nextMonth), sub = T("anim_kpiBirthsNextSub"),
             icon = "plus", color = nextMonth > 0 and "violet" or "faint"},
            {label = T("anim_kpiSoonest"), value = soonest ~= nil and FOAnimals.monthsText(soonest) or "-",
             sub = T("anim_kpiSoonestSub"), icon = "clock", color = soonest ~= nil and "violet" or "faint"},
            {label = T("anim_kpiFree"), value = tostring(free), sub = T("anim_kpiFreeSub"), icon = "home",
             color = free > 0 and "good" or "warn"},
            {label = T("anim_kpiNotReady"), value = tostring(notReady), sub = T("anim_kpiNotReadySub"), icon = "info",
             color = notReady > 0 and "warn" or "good"},
        },
        columns = {
            {key = "animal", title = T("anim_colAnimal"), w = 160},
            {key = "barn", title = T("anim_colBuilding")},
            {key = "count", title = T("anim_colCount"), w = 60, align = "right"},
            {key = "age", title = T("anim_colAge"), w = 95},
            {key = "progress", title = T("anim_colProgress"), w = 150, kind = "bar"},
            {key = "next", title = T("anim_colNext"), w = 115},
            {key = "births", title = T("anim_colBirths"), w = 70, align = "right"},
            {key = "req", title = T("anim_colReq"), w = 140, kind = "badge"},
        },
        rows = rows,
        sort = {key = "next"},
        empty = #barns == 0 and T("anim_noBarns") or (groups == 0 and T("anim_noBreeding") or T("anim_noMatch")),
        summary = #barns == 0 and noBarnsSummary() or nil,
        detail = function(row) return breedDetail(FOAnimals.getHerd(row.key)) end,
        tabAction = filterAction(BREED_FILTERS, ctx.state),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- productivity
---------------------------------------------------------------------------------------------------------------------

local LIMIT_COLOR = {food = "warn", water = "bad", straw = "warn", manureFull = "warn", slurryFull = "warn", milkFull = "bad"}

-- one limit as text: "Eating: Hay and silage (80 %)", "No straw (-10 %)" ...
local function limitText(barn, limit)
    local kind = limit.kind
    if kind == "food" then
        local food = barn.limits.food
        if limit.factor <= 0.001 then
            return T("anim_limitNoFood")
        elseif food.parallel then
            return T("anim_limitFoodMissing", #food.missing)
        elseif food.eating ~= nil then
            return T("anim_limitFoodGroup", food.eating.title, F.formatPercent(limit.factor))
        end
        return T("anim_limitFood", F.formatPercent(limit.factor))
    elseif kind == "water" then
        if limit.factor <= 0.001 then
            return T("anim_limitNoWater")
        end
        return T("anim_limitWater", F.formatPercent(limit.factor))
    end
    return T("anim_limit_" .. kind)
end

local function limitBadge(barn)
    local limits = barn.limits
    if barn.count == 0 then
        return {text = T("anim_limitEmpty"), color = "faint"}
    elseif limits.main ~= nil then
        return {text = limitText(barn, limits.main), color = LIMIT_COLOR[limits.main.kind] or "warn"}
    elseif limits.rising then
        if limits.hoursToTarget ~= nil then
            return {text = T("anim_limitRising", F.formatHours(limits.hoursToTarget)), color = "info"}
        end
        return {text = T("anim_limitRisingShort"), color = "info"}
    end
    return {text = T("anim_limitNone"), color = "good"}
end

local function shownProductivity(barn)
    if FOAnimals.NO_PRODUCTIVITY[barn.typeName or ""] then
        return nil
    end
    return barn.productivity or barn.rawProductivity
end

local function productivityDetail(barn)
    if barn == nil then
        return nil
    end
    local limits = barn.limits
    local lines = {}
    local add, header = lineAdder(lines), headerAdder(lines)
    local prod = shownProductivity(barn)
    if prod ~= nil then
        add(T("anim_productivity"), F.formatPercent(prod), F.levelColor(prod), prod, F.levelColor(prod))
    else
        add(T("anim_productivity"), T("anim_prodNotShown"), "faint")
    end
    local targetText = F.formatPercent(limits.target)
    if limits.rising and limits.hoursToTarget ~= nil then
        targetText = targetText .. "  ·  " .. T("anim_inHours", F.formatHours(limits.hoursToTarget))
    end
    add(T("anim_target"), targetText, F.levelColor(limits.target))
    header(T("anim_whatLimits"))
    for _, limit in ipairs(limits.list) do
        local color = limit.loss > 0.001 and (LIMIT_COLOR[limit.kind] or "warn") or "good"
        local value = limit.loss > 0.001 and limitText(barn, limit) or T("anim_limitOk")
        add(T("anim_lim_" .. limit.kind), value, color)
    end
    local food = limits.food
    if food ~= nil and food.parallel and #food.missing > 0 then
        local names = {}
        for _, group in ipairs(food.missing) do
            table.insert(names, group.title)
        end
        add(T("anim_missingGroups"), table.concat(names, ", "), "warn")
    elseif food ~= nil and food.eating ~= nil and (food.eating.weight or 0) < food.best - 0.001 then
        local best
        for _, group in ipairs(barn.food.groups) do
            if (group.weight or 0) >= food.best - 0.001 then
                best = group
                break
            end
        end
        if best ~= nil then
            add(T("anim_betterFood"), T("anim_groupWeight", best.title, F.formatPercent(best.weight or 0)), "info")
        end
    end
    if limits.health ~= nil then
        add(T("anim_health"), F.formatPercent(limits.health), F.levelColor(limits.health), limits.health, F.levelColor(limits.health))
    end
    if limits.clean ~= nil then
        add(T("anim_clean"), F.formatPercent(limits.clean), F.levelColor(limits.clean), limits.clean, "info")
    end
    if #limits.extra > 0 then
        header(T("anim_atFull"))
        for _, extra in ipairs(limits.extra) do
            local value = T("anim_morePerMonth", F.formatVolume(extra.perMonth))
            if extra.value > 0.5 then
                value = value .. "  ·  " .. F.formatMoney(extra.value)
            end
            add(extra.product.title, value, "good")
        end
    end
    local notes = {T("anim_prodNote")}
    if FOAnimals.NO_PRODUCTIVITY[barn.typeName or ""] then
        table.insert(notes, T("anim_prodNoteNoShow"))
    end
    return {
        title = barn.name,
        sub = barn.typeTitle .. "  ·  " .. T("anim_placesUsed", barn.count, barn.capacity),
        image = barn.image,
        icon = "star",
        badge = limitBadge(barn),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {openAction(T("anim_actFeed"), "animals", "feed", barn.key),
                   openAction(T("anim_actPlanner"), "animals", "planner", barn.key),
                   openAction(T("anim_actBuilding"), "animals", "barns", barn.key)},
    }
end

local function buildProductivity(ctx)
    local barns = FOAnimals.getBarns()
    local filter = initFilter(ctx, BARN_FILTERS)
    local rows = {}
    local prodSum, prodCount, atFull, producing, held, extraValue = 0, 0, 0, 0, 0, 0
    local reasons = {}
    for _, barn in ipairs(barns) do
        local limits = barn.limits
        local prod = shownProductivity(barn)
        if prod ~= nil and barn.count > 0 then
            producing = producing + 1
            prodSum = prodSum + prod * barn.count
            prodCount = prodCount + barn.count
            if prod >= 0.99 then
                atFull = atFull + 1
            end
        end
        if barn.count > 0 and limits.main ~= nil then
            held = held + 1
            reasons[limits.main.kind] = (reasons[limits.main.kind] or 0) + 1
        end
        extraValue = extraValue + limits.extraValue
        local more = 0
        for _, extra in ipairs(limits.extra) do
            more = more + extra.perMonth
        end
        if filter == "all" or (barn.count > 0 and limits.main ~= nil) then
            table.insert(rows, {
                key = barn.key,
                icon = pictureIcon(barn.image, "animal"),
                cells = {
                    name = barn.name,
                    type = barn.typeTitle,
                    prod = prod ~= nil and {value = prod, text = F.formatPercent(prod), color = F.levelColor(prod)}
                        or {value = 0, text = "-", color = "faint"},
                    target = {text = F.formatPercent(limits.target), color = F.levelColor(limits.target)},
                    limit = limitBadge(barn),
                    extra = more > 0.5 and T("anim_morePerMonthShort", F.formatVolumeShort(more)) or dash(),
                    value = limits.extraValue > 0.5 and F.formatMoney(limits.extraValue) or dash(),
                },
                sort = {name = F.lower(barn.name), type = barn.typeTitle, prod = prod or -1, target = limits.target,
                        limit = limits.main ~= nil and limits.main.loss or -1, extra = more, value = limits.extraValue},
            })
        end
    end
    local top, topCount = nil, 0
    for kind, n in pairs(reasons) do
        if n > topCount or (n == topCount and top ~= nil and kind < top) then
            top, topCount = kind, n
        end
    end
    local avg = prodCount > 0 and prodSum / prodCount or nil
    return {
        kpis = {
            {label = T("anim_kpiProductivity"), value = avg ~= nil and F.formatPercent(avg) or "-", sub = T("anim_kpiProductivitySub"),
             icon = "star", color = avg ~= nil and F.levelColor(avg) or "faint", progress = avg or 0},
            {label = T("anim_kpiAtFull"), value = string.format("%d / %d", atFull, producing), sub = T("anim_kpiAtFullSub"),
             icon = "check", color = atFull == producing and "good" or "info"},
            {label = T("anim_kpiHeld"), value = tostring(held), sub = T("anim_kpiHeldSub"), icon = held > 0 and "warn" or "check",
             color = held > 0 and "warn" or "good"},
            {label = T("anim_kpiExtra"), value = extraValue > 0.5 and F.formatMoney(extraValue, true) or "-",
             sub = T("anim_kpiExtraSub"), icon = "coins", color = extraValue > 0.5 and "accent" or "faint"},
            {label = T("anim_kpiReason"), value = top ~= nil and T("anim_lim_" .. top) or "-",
             sub = top ~= nil and T("anim_kpiReasonSub", topCount) or T("anim_kpiReasonNone"), icon = "info",
             color = top ~= nil and (LIMIT_COLOR[top] or "warn") or "good"},
        },
        columns = {
            {key = "name", title = T("anim_colBuilding")},
            {key = "type", title = T("anim_colType"), w = 100},
            {key = "prod", title = T("anim_colProdNow"), w = 140, kind = "bar"},
            {key = "target", title = T("anim_colTarget"), w = 80, align = "right"},
            {key = "limit", title = T("anim_colLimit"), w = 200, kind = "badge"},
            {key = "extra", title = T("anim_colExtra"), w = 120, align = "right"},
            {key = "value", title = T("anim_colExtraValue"), w = 100, align = "right"},
        },
        rows = rows,
        sort = {key = "limit", desc = true},
        empty = #barns == 0 and T("anim_noBarns") or T("anim_noMatch"),
        summary = #barns == 0 and noBarnsSummary() or nil,
        detail = function(row) return productivityDetail(FOAnimals.getBarn(row.key)) end,
        tabAction = filterAction(BARN_FILTERS, ctx.state),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history (the server's daily snapshots, FOSnapshots)
---------------------------------------------------------------------------------------------------------------------

local HISTORY_MODES = {"table", "count", "health", "food"}

-- every building in the history (its newest name), by name
local function historyScopes(snaps)
    local list, seen = {}, {}
    for i = #snaps, 1, -1 do
        for _, barn in ipairs(snaps[i].barns) do
            if not seen[barn.key] then
                seen[barn.key] = true
                table.insert(list, {key = barn.key, name = barn.name})
            end
        end
    end
    F.sortBy(list, function(s) return F.lower(s.name) end)
    return list
end

-- one day for the farm (scope nil) or one building: count, births, health, lowest food days, productivity, kinds
local function historyPoint(snap, scope)
    local point = {snap = snap, count = 0, births = 0, kinds = {}, barns = {}}
    local healthSum, prodSum, prodCount = 0, 0, 0
    for _, barn in ipairs(snap.barns) do
        if scope == nil or barn.key == scope then
            table.insert(point.barns, barn)
            point.count = point.count + barn.count
            point.births = point.births + (barn.births or 0)
            healthSum = healthSum + (barn.health or 0) * barn.count
            if barn.productivity ~= nil and barn.count > 0 then
                prodSum = prodSum + barn.productivity * barn.count
                prodCount = prodCount + barn.count
            end
            if barn.food ~= nil and barn.count > 0 and (point.food == nil or barn.food < point.food) then
                point.food = barn.food
            end
            for _, kind in ipairs(barn.kinds) do
                local key = barn.key .. "/" .. tostring(kind.name)
                point.kinds[key] = (point.kinds[key] or 0) + kind.count
            end
        end
    end
    point.health = point.count > 0 and healthSum / point.count or nil
    point.productivity = prodCount > 0 and prodSum / prodCount or nil
    return point
end

-- against the day before: gained (births are counted by the game, the rest was bought or moved in) and lost (sold,
-- died or moved out), per building and kind
local function comparePoints(point, previous)
    point.gained, point.lost, point.change = 0, 0, nil
    if previous == nil then
        return
    end
    local keys = {}
    for key in pairs(point.kinds) do
        keys[key] = true
    end
    for key in pairs(previous.kinds) do
        keys[key] = true
    end
    for key in pairs(keys) do
        local delta = (point.kinds[key] or 0) - (previous.kinds[key] or 0)
        if delta > 0 then
            point.gained = point.gained + delta
        else
            point.lost = point.lost - delta
        end
    end
    point.bought = math.max(point.gained - point.births, 0)
    point.change = point.count - previous.count
end

local function signed(n)
    if n == nil then
        return dash()
    elseif n > 0 then
        return {text = "+" .. F.formatNumber(n), color = "good"}
    elseif n < 0 then
        return {text = "-" .. F.formatNumber(-n), color = "bad"}
    end
    return {text = "0", color = "dim"}
end

local function historyPoints(snaps, scope)
    local points, previous = {}, nil
    for _, snap in ipairs(snaps) do
        local point = historyPoint(snap, scope)
        comparePoints(point, previous)
        table.insert(points, point)
        previous = point
    end
    return points
end

local function scopeName(scopes, scope)
    for _, s in ipairs(scopes) do
        if s.key == scope then
            return s.name
        end
    end
    return T("anim_wholeFarm")
end

local function nextScope(scopes, scope)
    if scope == nil then
        return scopes[1] ~= nil and scopes[1].key or nil
    end
    for i, s in ipairs(scopes) do
        if s.key == scope then
            return scopes[i + 1] ~= nil and scopes[i + 1].key or nil
        end
    end
    return nil
end

local function historyDetail(point, scopes, scope)
    if point == nil then
        return nil
    end
    local snap = point.snap
    local lines = {}
    local add, header = lineAdder(lines), headerAdder(lines)
    add(T("anim_animals"), F.formatNumber(point.count))
    if point.change ~= nil then
        local c = signed(point.change)
        add(T("anim_histChange"), c.text, c.color)
        add(T("anim_histBirths"), "+" .. F.formatNumber(point.births), point.births > 0 and "violet" or "dim")
        add(T("anim_histBought"), "+" .. F.formatNumber(point.bought or 0), "dim")
        add(T("anim_histLost"), "-" .. F.formatNumber(point.lost or 0), (point.lost or 0) > 0 and "bad" or "dim")
    end
    if point.health ~= nil then
        add(T("anim_health"), F.formatPercent(point.health), F.levelColor(point.health), point.health, F.levelColor(point.health))
    end
    if point.food ~= nil then
        add(T("anim_histFood"), FOAnimals.daysText(point.food), FOAnimals.daysColor(point.food))
    end
    if point.productivity ~= nil then
        add(T("anim_productivity"), F.formatPercent(point.productivity), F.levelColor(point.productivity))
    end
    if scope == nil then
        header(T("anim_histBuildings"))
        for _, barn in ipairs(point.barns) do
            add(barn.name, T("anim_histBarnLine", F.formatNumber(barn.count), barn.health ~= nil and F.formatPercent(barn.health) or "-"))
        end
    elseif point.barns[1] ~= nil then
        header(T("anim_histKinds"))
        for _, kind in ipairs(point.barns[1].kinds) do
            local value = T("anim_histBarnLine", F.formatNumber(kind.count), kind.health ~= nil and F.formatPercent(kind.health) or "-")
            if (kind.births or 0) > 0 then
                value = value .. "  ·  +" .. F.formatNumber(kind.births)
            end
            add(FOAnimals.subTypeTitleByName(kind.name), value)
        end
    end
    local following = nextScope(scopes, scope)
    return {
        title = FOSnapshots.dayLabel(snap),
        sub = scopeName(scopes, scope),
        icon = "calendar",
        lines = lines,
        notes = T("anim_histNote"),
        actions = {
            {text = T("anim_histShow", scopeName(scopes, following)), run = function(_, c)
                c.state.scope = following
                return true
            end},
            {text = T("anim_histChart"), run = function(_, c)
                c.state.mode = 2
                return true
            end},
        },
    }
end

local function historyChart(points, mode, scopeTitle)
    local bars = {}
    for _, point in ipairs(FOSnapshots.last(points, 24)) do
        local bar = {label = FOSnapshots.chartLabel(point.snap)}
        if mode == "health" then
            bar.value = (point.health or 0) * 100
            bar.text = point.health ~= nil and F.formatNumber(point.health * 100, 0) or "-"
            bar.color = point.health ~= nil and F.levelColor(point.health) or "faint"
        elseif mode == "food" then
            bar.value = math.min(point.food or 0, 99)
            bar.text = point.food ~= nil and F.formatNumber(point.food, point.food < 10 and 1 or 0) or "-"
            bar.color = FOAnimals.daysColor(point.food)
        else
            bar.value = point.count
            bar.value2 = point.births
            bar.text = F.formatNumber(point.count)
            bar.color = "accent"
            bar.color2 = "violet"
        end
        table.insert(bars, bar)
    end
    local format
    if mode == "health" then
        format = function(v) return F.formatNumber(v, 0) .. " %" end
    elseif mode == "food" then
        format = function(v) return T("anim_daysShort", F.formatNumber(v, 0)) end
    else
        format = function(v) return F.formatNumber(v, 0) end
    end
    return {title = T("anim_histChartTitle_" .. mode, scopeTitle), legend = T("anim_histLegend_" .. mode), bars = bars, format = format}
end

local function buildHistory(ctx)
    local snaps = FOSnapshots.getAnimals()
    local scopes = historyScopes(snaps)
    local scope = ctx.state.scope
    if scope ~= nil and scopeName(scopes, scope) == T("anim_wholeFarm") then
        scope = nil
        ctx.state.scope = nil
    end
    ctx.state.mode = ctx.state.mode or 1
    if HISTORY_MODES[ctx.state.mode] == nil then
        ctx.state.mode = 1
    end
    local mode = HISTORY_MODES[ctx.state.mode]
    local points = historyPoints(snaps, scope)
    local rows, byKey = {}, {}
    local births, lost, bought = 0, 0, 0
    for i = #points, 1, -1 do
        local point = points[i]
        local key = "d" .. tostring(point.snap.seq or i)
        byKey[key] = point
        births = births + point.births
        lost = lost + (point.lost or 0)
        bought = bought + (point.bought or 0)
        table.insert(rows, {
            key = key,
            icon = "calendar",
            cells = {
                day = FOSnapshots.dayLabel(point.snap),
                animals = F.formatNumber(point.count),
                change = signed(point.change),
                births = point.births > 0 and {text = "+" .. F.formatNumber(point.births), color = "violet"} or dash(),
                lost = (point.lost or 0) > 0 and {text = "-" .. F.formatNumber(point.lost), color = "bad"} or dash(),
                health = point.health ~= nil and {value = point.health, text = F.formatPercent(point.health), color = F.levelColor(point.health)}
                    or {value = 0, text = "-", color = "faint"},
                food = point.food ~= nil and {text = FOAnimals.daysText(point.food, true), color = FOAnimals.daysColor(point.food)} or dash(),
                prod = percentCell(point.productivity),
            },
            sort = {day = point.snap.day, animals = point.count, change = point.change or 0, births = point.births,
                    lost = point.lost or 0, health = point.health or -1, food = point.food or 9999, prod = point.productivity or -1},
        })
    end
    local first, last = points[1], points[#points]
    local change = first ~= nil and last ~= nil and (last.count - first.count) or nil
    local healthChange = first ~= nil and last ~= nil and first.health ~= nil and last.health ~= nil and (last.health - first.health) or nil
    local scopeTitle = scopeName(scopes, scope)
    local view = {
        kpis = {
            {label = T("anim_kpiHistDays"), value = tostring(#points), sub = scopeTitle, icon = "calendar", color = "accent"},
            {label = T("anim_kpiHistChange"), value = change ~= nil and signed(change).text or "-",
             sub = first ~= nil and T("anim_kpiHistSince", FOSnapshots.dayLabel(first.snap)) or T("anim_kpiHistNone"),
             icon = (change or 0) >= 0 and "up" or "down", color = change ~= nil and signed(change).color or "faint"},
            {label = T("anim_kpiHistBirths"), value = "+" .. F.formatNumber(births), sub = T("anim_kpiHistBought", bought), icon = "plus",
             color = births > 0 and "violet" or "faint"},
            {label = T("anim_kpiHistLost"), value = "-" .. F.formatNumber(lost), sub = T("anim_kpiHistLostSub"), icon = "minus",
             color = lost > 0 and "warn" or "good"},
            {label = T("anim_kpiHealth"), value = last ~= nil and last.health ~= nil and F.formatPercent(last.health) or "-",
             sub = healthChange ~= nil and T("anim_kpiHistHealthSub", (healthChange >= 0 and "+" or "-") .. F.formatPercent(math.abs(healthChange)))
                 or T("anim_kpiHealthSub"),
             icon = "heart", color = last ~= nil and last.health ~= nil and F.levelColor(last.health) or "faint", progress = last ~= nil and last.health or 0},
        },
        columns = {
            {key = "day", title = T("anim_colDay")},
            {key = "animals", title = T("anim_colAnimals"), w = 80, align = "right"},
            {key = "change", title = T("anim_colChange"), w = 80, align = "right"},
            {key = "births", title = T("anim_colBirths"), w = 70, align = "right"},
            {key = "lost", title = T("anim_colLost"), w = 90, align = "right"},
            {key = "health", title = T("anim_colHealth"), w = 140, kind = "bar"},
            {key = "food", title = T("anim_colFoodLowest"), w = 110, align = "right"},
            {key = "prod", title = T("anim_colProd"), w = 80, align = "right"},
        },
        rows = rows,
        sort = {key = "day", desc = true},
        empty = T("anim_histEmpty"),
        summary = #points == 0 and {title = T("tab_animals_history"), sub = T("anim_histEmptyTitle"), icon = "calendar",
                                    notes = T("anim_histEmpty")} or nil,
        detail = function(row) return historyDetail(byKey[row.key], scopes, scope) end,
    }
    if mode ~= "table" and #points > 0 then
        view.main = "chart"
        view.chart = historyChart(points, mode, scopeTitle)
        view.detail = nil
        view.summary = {title = T("tab_animals_history"), sub = scopeTitle, icon = "calendar", notes = T("anim_histChartNote")}
    end
    view.tabAction = {text = T("anim_histView", T("anim_histMode_" .. mode)), run = function(c)
        c.state.mode = (c.state.mode or 1) % #HISTORY_MODES + 1
        return true
    end}
    return view
end

---------------------------------------------------------------------------------------------------------------------
-- planner (feed plan: the farm's stock per food group, mixed rations)
---------------------------------------------------------------------------------------------------------------------

local PLAN_SHORT_DAYS = 3
local PLAN_OK_DAYS = 14

local function planState(days)
    if days == nil then
        return {text = T("anim_planNoUse"), color = "faint"}
    elseif days < PLAN_SHORT_DAYS then
        return {text = T("anim_planShort"), color = "bad"}
    elseif days < PLAN_OK_DAYS then
        return {text = T("anim_planSoon"), color = "warn"}
    end
    return {text = T("anim_planOk"), color = "good"}
end

local function eatsText(plan)
    local barn = plan.barn
    local food = barn.limits ~= nil and barn.limits.food or nil
    if barn.food == nil or barn.food.perDay <= 0 then
        return dash()
    elseif food ~= nil and food.parallel then
        local have = #plan.groups - #food.missing
        return {text = T("anim_planGroupsOf", have, #plan.groups), color = #food.missing > 0 and "warn" or "text"}
    elseif food ~= nil and food.eating ~= nil then
        return food.eating.title
    end
    return {text = T("anim_limitNoFood"), color = "bad"}
end

-- serial feeding: the days of the group eaten now; parallel: the weakest group
local function keyGroup(plan)
    if plan.weakest ~= nil then
        return plan.weakest
    end
    for _, entry in ipairs(plan.groups) do
        if entry.eating then
            return entry
        end
    end
    return plan.groups[1]
end

local function mixText(plan)
    local mix = plan.mixes[1]
    if mix == nil then
        return dash()
    elseif mix.liters < 1 then
        return {text = T("anim_planNoMix"), color = "warn"}
    end
    return {text = T("anim_planMix", F.formatVolumeShort(mix.liters), mix.days ~= nil and FOAnimals.daysText(mix.days, true) or "-"),
            color = "accent"}
end

local function plannerDetail(plan)
    if plan == nil then
        return nil
    end
    local barn = plan.barn
    local lines = {}
    local add, header = lineAdder(lines), headerAdder(lines)
    add(T("anim_usedPerDay"), F.formatVolume(plan.perDay))
    add(T("anim_planAll"), FOAnimals.daysText(plan.total), FOAnimals.daysColor(plan.total))
    header(T("anim_planGroups"))
    for _, entry in ipairs(plan.groups) do
        local value = T("anim_planGroupLine", F.formatVolumeShort(entry.trough), F.formatVolumeShort(entry.stock),
            FOAnimals.daysText(entry.days, true))
        if entry.shared and entry.daysFarm ~= nil then
            value = value .. "  ·  " .. T("anim_planShared", FOAnimals.daysText(entry.daysFarm, true))
        end
        local label = entry.group.title
        if entry.eating then
            label = T("anim_planEating", label)
        end
        add(label, value, entry.days ~= nil and FOAnimals.daysColor(entry.days) or "faint")
    end
    if plan.balanceDays ~= nil and plan.balanceDays > 0 then
        local any = false
        for _, entry in ipairs(plan.groups) do
            if entry.toBalance > 0.5 then
                if not any then
                    header(T("anim_planBalance", FOAnimals.daysText(plan.balanceDays, true)))
                    any = true
                end
                add(entry.group.title, "+" .. F.formatVolume(entry.toBalance), "info")
            end
        end
    end
    local mix = plan.mixes[1]
    if mix ~= nil then
        header(T("anim_planMixFor", mix.title))
        for _, ing in ipairs(mix.ingredients) do
            local share = mix.liters > 0 and (ing.amount or 0) / mix.liters or 0
            add(ing.title, T("anim_planIngredient", F.formatVolume(ing.amount or 0), F.formatPercent(share),
                F.formatPercent(ing.min), F.formatPercent(ing.max)), ing == mix.short and "warn" or "text")
        end
        add(T("anim_planMakes"), T("anim_planMakesLine", F.formatVolume(mix.liters), FOAnimals.daysText(mix.days)), "accent")
    end
    local notes = {plan.weakest ~= nil and T("anim_planNoteParallel") or T("anim_planNoteSerial")}
    if mix ~= nil then
        table.insert(notes, mix.short ~= nil and T("anim_planNoteShort", mix.short.title) or T("anim_planNoteMix"))
    end
    return {
        title = barn.name,
        sub = barn.typeTitle .. "  ·  " .. T("anim_placesUsed", barn.count, barn.capacity),
        image = barn.image,
        icon = "wheat",
        badge = planState(plan.total),
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {openAction(T("anim_actFeed"), "animals", "feed", barn.key),
                   openAction(T("anim_actStorage"), "storage", "goods"),
                   openAction(T("anim_actForecast"), "storage", "forecast")},
    }
end

local function buildPlanner(ctx)
    local plans = FOAnimals.getFeedPlan()
    local rows = {}
    local shortest, short, outGroups = nil, 0, 0
    local mixable = {}      -- per ration: buildings share the farm's stock, so the most any of them can mix
    for _, plan in ipairs(plans) do
        local barn = plan.barn
        local group = keyGroup(plan)
        if plan.total ~= nil then
            if shortest == nil or plan.total < shortest.total then
                shortest = plan
            end
            if plan.total < PLAN_SHORT_DAYS then
                short = short + 1
            end
        end
        for _, entry in ipairs(plan.groups) do
            if entry.trough + entry.stock < 1 then
                outGroups = outGroups + 1
            end
        end
        for _, mix in ipairs(plan.mixes) do
            mixable[mix.fillTypeIndex] = math.max(mixable[mix.fillTypeIndex] or 0, mix.liters)
        end
        local trough = barn.food ~= nil and barn.food.days or nil
        table.insert(rows, {
            key = barn.key,
            icon = pictureIcon(barn.image, "animal"),
            cells = {
                name = barn.name,
                eats = eatsText(plan),
                trough = trough ~= nil and {text = FOAnimals.daysText(trough, true), color = FOAnimals.daysColor(trough)} or dash(),
                total = plan.total ~= nil and {value = F.clamp(plan.total / 30, 0, 1), text = FOAnimals.daysText(plan.total, true),
                                               color = FOAnimals.daysColor(plan.total)} or {value = 0, text = "-", color = "faint"},
                group = group ~= nil and group.days ~= nil and (group.group.title .. "  " .. FOAnimals.daysText(group.days, true)) or dash(),
                mix = mixText(plan),
                state = planState(plan.total),
            },
            sort = {name = F.lower(barn.name), trough = trough or 9999, total = plan.total or 9999,
                    group = group ~= nil and group.days or 9999, mix = plan.mixes[1] ~= nil and plan.mixes[1].liters or -1,
                    state = plan.total or 9999},
        })
    end
    local mixTotal = 0
    for _, liters in pairs(mixable) do
        mixTotal = mixTotal + liters
    end
    return {
        kpis = {
            {label = T("anim_kpiPlanShortest"), value = shortest ~= nil and FOAnimals.daysText(shortest.total) or "-",
             sub = shortest ~= nil and shortest.barn.name or T("anim_kpiNoFoodUse"), icon = "clock",
             color = shortest ~= nil and FOAnimals.daysColor(shortest.total) or "faint"},
            {label = T("anim_kpiPlanShort"), value = tostring(short), sub = T("anim_kpiPlanShortSub", PLAN_SHORT_DAYS),
             icon = short > 0 and "warn" or "check", color = short > 0 and "bad" or "good"},
            {label = T("anim_kpiPlanOut"), value = tostring(outGroups), sub = T("anim_kpiPlanOutSub"), icon = "wheat",
             color = outGroups > 0 and "warn" or "good"},
            {label = T("anim_kpiPlanMix"), value = mixTotal > 0.5 and F.formatVolumeShort(mixTotal) or "-", sub = T("anim_kpiPlanMixSub"),
             icon = "refresh", color = mixTotal > 0.5 and "accent" or "faint"},
            {label = T("anim_kpiPlanBuildings"), value = tostring(#plans), sub = T("anim_kpiPlanBuildingsSub"), icon = "animal"},
        },
        columns = {
            {key = "name", title = T("anim_colBuilding")},
            {key = "eats", title = T("anim_colEats"), w = 150},
            {key = "trough", title = T("anim_colTroughDays"), w = 80, align = "right"},
            {key = "total", title = T("anim_colWithStock"), w = 140, kind = "bar"},
            {key = "group", title = T("anim_colKeyGroup"), w = 160},
            {key = "mix", title = T("anim_colMix"), w = 140},
            {key = "state", title = T("anim_colState"), w = 100, kind = "badge"},
        },
        rows = rows,
        sort = {key = "total"},
        empty = T("anim_noBarns"),
        summary = #plans == 0 and noBarnsSummary() or nil,
        detail = function(row) return plannerDetail(FOAnimals.getFeedPlan().byKey[row.key]) end,
    }
end

FarmOps.registerModule({
    id = "animals",
    tabs = {
        {id = "barns", build = buildBarns},
        {id = "herds", build = buildHerds},
        {id = "feed", build = buildFeed},
        {id = "products", build = buildProducts},
        {id = "breeding", build = buildBreeding},
        {id = "productivity", build = buildProductivity},
        {id = "history", build = buildHistory},
        {id = "planner", build = buildPlanner},
    },
})
