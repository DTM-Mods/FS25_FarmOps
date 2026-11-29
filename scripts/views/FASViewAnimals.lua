-- FASViewAnimals: the Animals module.
--   barns      every own animal building: animals and places, food left in days, water, straw, health, productivity;
--              details with every condition the game knows, the food groups and what to do
--   herds      every animal group: building, kind, age, count, health, reproduction progress
--   feed       food, water and straw of each building in days, what they use per day and month, the food groups
--   products   milk, pallets (eggs, wool, ...), manure and slurry: level against storage, made per day, value
--   breeding   groups that can have young: progress, next births, whether age, health and free places allow it
-- Data: FASAnimals (scripts/data/FASAnimals.lua); prices from FASMarket when that module is there.

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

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
    if severity >= FASData.SEVERITY_CRITICAL then
        return {text = T("anim_badgeCritical"), color = "bad"}
    elseif severity >= FASData.SEVERITY_WARN then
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
    return barn.worst >= FASData.SEVERITY_WARN
end

local function noBarnsSummary()
    return {title = T("module_animals"), sub = T("anim_noBarnsTitle"), icon = "animal", notes = T("anim_noBarns")}
end

local function bestPrice(fillTypeIndex)
    if FASMarket ~= nil and FASMarket.getBestPrice ~= nil and fillTypeIndex ~= nil then
        return FASMarket.getBestPrice(fillTypeIndex)
    end
    return nil
end

local function bestStation(fillTypeIndex)
    if FASMarket ~= nil and FASMarket.getBestStation ~= nil and fillTypeIndex ~= nil then
        return FASMarket.getBestStation(fillTypeIndex)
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
    return {value = food.ratio, text = FASAnimals.daysText(food.days, true), color = FASAnimals.daysColor(food.days)}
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
    return {text = FASAnimals.daysText(water.days, true), color = FASAnimals.daysColor(water.days)}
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
    return {text = FASAnimals.daysText(straw.days, true), color = FASAnimals.daysColor(straw.days)}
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
        add(T("anim_foodLeft"), FASAnimals.daysText(food.days), FASAnimals.daysColor(food.days), food.ratio,
            FASAnimals.daysColor(food.days))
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

function FASAnimals.detail(barn)
    return barnDetail(barn)
end

local function buildBarns(ctx)
    local barns = FASAnimals.getBarns()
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
            {label = T("anim_kpiLowestFood"), value = lowest ~= nil and FASAnimals.daysText(lowest.food.days) or "-",
             sub = lowest ~= nil and lowest.name or T("anim_kpiNoFoodUse"), icon = "wheat",
             color = lowest ~= nil and FASAnimals.daysColor(lowest.food.days) or "faint"},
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
        detail = function(row) return barnDetail(FASAnimals.getBarn(row.key)) end,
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
        return {text = T("anim_statusYoungIn", FASAnimals.monthsText(herd.monthsToBirth)), color = "violet"}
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
    add(T("anim_age"), FASAnimals.ageText(herd.age))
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
    if herd.health < FASAnimals.HEALTH_WARN then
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
        return herd.health < FASAnimals.HEALTH_WARN
    elseif filter == "expecting" then
        return herd.breeds == true and herd.canReproduce == true and herd.progress > 0
    end
    return true
end

local function buildHerds(ctx)
    local barns = FASAnimals.getBarns()
    local herds = barns.herds
    local filter = initFilter(ctx, HERD_FILTERS)
    local rows = {}
    local animals, healthSum, low, expecting, value, hasValue, young = 0, 0, 0, 0, 0, false, 0
    for _, herd in ipairs(herds) do
        animals = animals + herd.count
        healthSum = healthSum + herd.health * herd.count
        if herd.health < FASAnimals.HEALTH_WARN then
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
                    age = FASAnimals.ageText(herd.age),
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
        detail = function(row) return herdDetail(FASAnimals.getHerd(row.key)) end,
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
    return {value = water.ratio, text = FASAnimals.daysText(water.days, true), color = FASAnimals.daysColor(water.days)}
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
        add(T("anim_trough"), F.formatVolume(food.level), FASAnimals.daysColor(food.days), food.ratio, FASAnimals.daysColor(food.days))
        add(T("anim_lasts"), FASAnimals.daysText(food.days), FASAnimals.daysColor(food.days))
        add(T("anim_usedPerDay"), F.formatVolume(food.perDay))
        add(T("anim_usedPerMonth"), F.formatVolume(food.perMonth))
        if food.perDay > 0 then
            table.insert(notes, T("anim_feedFillNote", F.formatVolume(food.toFill), FASAnimals.daysText(food.fullDays)))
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
            local color = water.level < 1 and water.perDay > 0 and "bad" or FASAnimals.daysColor(water.days)
            add(T("anim_water"), F.formatVolume(water.level), color, water.ratio, color)
            add(T("anim_waterPerDay"), F.formatVolume(water.perDay) .. "  ·  " .. FASAnimals.daysText(water.days), color)
        end
    end
    if straw ~= nil and (straw.needed or straw.level > 0) then
        local color = straw.needed and (straw.level < 1 and "warn" or FASAnimals.daysColor(straw.days)) or "faint"
        add(T("anim_straw"), F.formatVolume(straw.level), color, straw.ratio, color)
        add(T("anim_strawPerDay"), F.formatVolume(straw.perDay) .. "  ·  " .. FASAnimals.daysText(straw.days), color)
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
        badge = food ~= nil and food.days ~= nil and {text = FASAnimals.daysText(food.days), color = FASAnimals.daysColor(food.days)}
            or nil,
        lines = lines,
        notes = table.concat(notes, "\n"),
        actions = {openAction(T("anim_actBuilding"), "animals", "barns", barn.key),
                   barn.herds[1] ~= nil and openAction(T("anim_actHerds"), "animals", "herds", barn.herds[1].key) or nil},
    }
end

local function buildFeed(ctx)
    local barns = FASAnimals.getBarns()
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
            {label = T("anim_kpiLowestFood"), value = lowest ~= nil and FASAnimals.daysText(lowest.food.days) or "-",
             sub = lowest ~= nil and lowest.name or T("anim_kpiNoFoodUse"), icon = "clock",
             color = lowest ~= nil and FASAnimals.daysColor(lowest.food.days) or "faint"},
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
        detail = function(row) return feedDetail(FASAnimals.getBarn(row.key)) end,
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
    elseif product.ratio > FASAnimals.TANK_WARN then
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
        add(T("anim_free"), F.formatVolume(product.free), product.ratio > FASAnimals.TANK_WARN and "warn" or "text")
    end
    add(T("anim_madePerDay"), F.formatVolume(product.perDay), product.perDay > 0 and "good" or "warn")
    if product.perDayFull > product.perDay + 0.5 then
        add(T("anim_madePerDayFull"), F.formatVolume(product.perDayFull), "dim")
    end
    add(T("anim_madePerMonth"), F.formatVolume(product.perDay * math.max(1, F.now().daysPerPeriod or 1)))
    if product.daysToFull ~= nil then
        add(T("anim_fullIn"), FASAnimals.daysText(product.daysToFull), FASAnimals.daysColor(product.daysToFull))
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
    local barns = FASAnimals.getBarns()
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
        local isFull = product.capacity > 0 and product.ratio > FASAnimals.TANK_WARN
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
        detail = function(row) return productDetail(FASAnimals.getProduct(row.key)) end,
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
    add(T("anim_age"), FASAnimals.ageText(herd.age), herd.ageOk and "good" or "warn")
    add(T("anim_breedingAge"), T("anim_fromAge", FASAnimals.ageText(herd.minAge)))
    local healthColor = herd.healthOk and "good" or "warn"
    add(T("anim_health"), F.formatPercent(herd.health), healthColor, herd.health, healthColor)
    add(T("anim_healthNeeded"), T("anim_atLeast", F.formatPercent(herd.minHealth)))
    add(T("anim_reproduction"), F.formatPercent(herd.progress), herd.canReproduce and "violet" or "faint", herd.progress, "violet")
    if herd.duration ~= nil and herd.duration > 0 then
        add(T("anim_duration"), T("anim_monthsN", herd.duration))
    end
    add(T("anim_nextYoung"), herd.monthsToBirth ~= nil and FASAnimals.monthsText(herd.monthsToBirth) or "-",
        herd.monthsToBirth ~= nil and "violet" or "faint")
    local possible = math.min(herd.births or 0, barn.free)
    add(T("anim_expectedYoung"), herd.canReproduce and string.format("+%d", possible) or "-", herd.canReproduce and "good" or "faint")
    add(T("anim_freePlaces"), string.format("%d / %d", barn.free, barn.capacity), barn.free < (herd.births or 0) and "warn" or "text")
    local notes = {T("anim_breedingNote")}
    if herd.canReproduce and barn.free < (herd.births or 0) then
        table.insert(notes, T("anim_breedingCapped", barn.free))
    end
    if not herd.ageOk then
        table.insert(notes, T("anim_breedingTooYoung", FASAnimals.ageText(herd.minAge)))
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
    local barns = FASAnimals.getBarns()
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
                        age = FASAnimals.ageText(herd.age),
                        progress = {value = herd.progress, text = F.formatPercent(herd.progress),
                                    color = herd.canReproduce and "violet" or "faint"},
                        next = herd.monthsToBirth ~= nil and {text = FASAnimals.monthsText(herd.monthsToBirth), color = "violet"} or dash(),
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
        local barn = FASAnimals.getBarn(key)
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
            {label = T("anim_kpiSoonest"), value = soonest ~= nil and FASAnimals.monthsText(soonest) or "-",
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
        detail = function(row) return breedDetail(FASAnimals.getHerd(row.key)) end,
        tabAction = filterAction(BREED_FILTERS, ctx.state),
    }
end

FarmAssist.registerModule({
    id = "animals",
    tabs = {
        {id = "barns", build = buildBarns},
        {id = "herds", build = buildHerds},
        {id = "feed", build = buildFeed},
        {id = "products", build = buildProducts},
        {id = "breeding", build = buildBreeding},
    },
})
