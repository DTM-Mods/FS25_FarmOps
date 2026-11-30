-- FOViewMarket: the Market module.
--   prices    every good sold somewhere: best price per 1000 l, where, trend of the recorded prices, versus the base
--             price; details with the other offers and the game's price curve over the year
--   deals       what the farm holds (FOStorage) at the best price: value, where to sell, how far
--   advisor     where and when to sell each good the farm holds: the best selling point now, the best month by the
--               game's seasonal price curve, the expected gain from waiting and a plain recommendation
--   stations    the selling points: goods they take, what they pay the most for, distance, your stock's value there
--   history     chart of the best price per day of one good (FOHistory, recorded on this PC); Extra 2 picks the good
--   comparison  the recorded prices of several goods side by side (change, range, a 12-step strip of the history);
--               Extra 2 picks the group: in stock (default), crops, other goods, biggest movers
--   demands     the game's special demands: station, good, price factor, start and end
-- Data: FOMarket (scripts/data/FOMarket.lua), FOHistory, FOStorage (through FOMarket.getStock).

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local PRICE_FILTERS = {"all", "stock", "rising", "falling"}
local TREND_DAYS = 6

local function goodIcon(good)
    local icon = good ~= nil and good.icon or nil
    if icon ~= nil then
        return {file = icon, cell = "market"}
    end
    return "market"
end

local function signedPercent(fraction, decimals)
    local text = F.formatPercent(math.abs(fraction), decimals or 1)
    if fraction > 0.0005 then
        return "+" .. text
    elseif fraction < -0.0005 then
        return "-" .. text
    end
    return text
end

local function trendBadge(trend)
    if trend == nil then
        return {text = T("mkt_noTrend"), color = "faint"}
    end
    local color = trend > 0.005 and "good" or (trend < -0.005 and "bad" or "dim")
    return {text = signedPercent(trend), color = color}
end

local function vsBase(good)
    if good == nil or good.base == nil or good.base <= 0 then
        return nil
    end
    return good.best / good.base - 1
end

local function vsBaseBadge(good)
    local v = vsBase(good)
    if v == nil then
        return {text = "-", color = "faint"}
    end
    return {text = signedPercent(v, 0), color = v > 0.02 and "good" or (v < -0.02 and "warn" or "dim")}
end

-- "in 5 h" / "in 2 d 3 h" / "now"
local function inHours(hours)
    if hours <= 0 then
        return T("ui_now")
    end
    local h = math.floor(hours + 0.5)
    if h < 24 then
        return T("mkt_inHours", math.max(h, 1))
    end
    return T("mkt_inDays", math.floor(h / 24), h % 24)
end

local function hoursLeft(hours)
    local h = math.max(math.floor(hours + 0.5), 0)
    if h < 24 then
        return T("mkt_hoursLeft", h)
    end
    return T("mkt_daysLeft", math.floor(h / 24), h % 24)
end

local function playerDistance(info)
    if info == nil or info.x == nil then
        return nil
    end
    local px, pz = F.getPlayerPosition()
    return F.distance(px, pz, info.x, info.z)
end

-- the game's map target (GPS flag) on a selling point; toggle = the second press takes it off again (Selling points
-- tab, where the list marks the target so the button text follows); elsewhere it only sets it
local function targetAction(info, toggle)
    if info == nil then
        return nil
    end
    local isTarget = toggle and FOMarket.isTarget(info)
    return {text = isTarget and T("mkt_clearTarget") or T("mkt_setTarget"), enabled = FOMarket.canSetTarget(info),
            run = function(_, c)
                local ok, set = FOMarket.setTarget(info, toggle)
                if ok then
                    c.toast(set and T("mkt_targetSet", info.name) or T("mkt_targetCleared"), "good")
                else
                    c.toast(T("mkt_noTarget"), "bad")
                end
                return toggle == true
            end}
end

-- chart views have no rows: a hidden column whose title changes with the chart makes the window redraw it
-- (FOScreen skips redrawing when the rows and columns did not change)
local function chartColumns(...)
    local parts = {}
    for _, v in ipairs({...}) do
        table.insert(parts, tostring(v))
    end
    return {{key = "chart", title = table.concat(parts, ":")}}
end

local function stockOf(stock, fillTypeIndex)
    return tonumber(stock[fillTypeIndex]) or 0
end

local function demandFactorText(factor)
    return signedPercent((factor or 1) - 1, 0)
end

---------------------------------------------------------------------------------------------------------------------
-- prices
---------------------------------------------------------------------------------------------------------------------

-- the details of one good (also used by Deals)
local function goodDetail(good, stock)
    if good == nil then
        return nil
    end
    local now = F.now()
    local liters = stockOf(stock or FOMarket.getStock(), good.fillTypeIndex)
    local lines = {}
    local function line(label, value, color, bar, barColor, header)
        table.insert(lines, {label = label, value = value, color = color, bar = bar, barColor = barColor, header = header})
    end
    line(T("mkt_offers"), "", nil, nil, nil, true)
    for i = 1, math.min(4, #good.offers) do
        local offer = good.offers[i]
        line(offer.info.name, F.formatPrice(offer.price), i == 1 and "accent" or "text", good.best > 0 and offer.price / good.best or 0,
             i == 1 and "accent" or "info")
    end
    if #good.offers > 4 then
        line(T("mkt_lowest", good.lowInfo.name), F.formatPrice(good.low), "dim")
    end
    line(T("mkt_basePrice"), good.base > 0 and F.formatPrice(good.base) or "-", "dim")
    local v = vsBase(good)
    if v ~= nil then
        line(T("mkt_vsBase"), signedPercent(v), v >= 0 and "good" or "warn")
    end
    local trend = FOMarket.getTrend(good.fillTypeIndex, TREND_DAYS)
    line(T("mkt_trend", TREND_DAYS), trend ~= nil and signedPercent(trend) or T("ui_noData"),
         trend ~= nil and (trend >= 0 and "good" or "bad") or "faint")
    local stats = FOMarket.getHistoryStats(good.fillTypeIndex)
    if stats ~= nil then
        line(T("mkt_recordedRange", stats.n), F.formatPrice(stats.min) .. "  –  " .. F.formatPrice(stats.max), "info")
    end
    if liters > 0 then
        line(T("mkt_inStock"), F.formatVolumeShort(liters) .. "  ·  " .. F.formatMoney(liters * good.best), "accent")
    end
    for i, demand in ipairs(FOMarket.getRunningDemands(good.fillTypeIndex)) do
        if i <= 2 then
            line(T("mkt_demandAt", demand.stationName), demandFactorText(demand.factor), "accent")
        end
    end
    -- the game's price curve over the year (seasonal factors x base price)
    local chart
    local season = FOMarket.getSeason(good.fillTypeIndex)
    local bestMonth
    if season ~= nil and good.base > 0 then
        local bars = {}
        for period = 1, 12 do
            if bestMonth == nil or season[period] > season[bestMonth] then
                bestMonth = period
            end
        end
        for period = 1, 12 do
            table.insert(bars, {value = season[period] * good.base * 1000, label = F.periodName(period, true),
                                color = period == now.period and "accent" or (period == bestMonth and "good" or "info")})
        end
        chart = {title = T("mkt_seasonChart"), bars = bars}
    end
    local actions = {
        {text = T("mkt_showHistory"), run = function(_, c) c.open("market", "history", good.fillTypeIndex) end},
    }
    local target = targetAction(good.bestInfo)
    if target ~= nil then
        table.insert(actions, target)
    end
    table.insert(actions, {text = T("mkt_showStation"), run = function(_, c) c.open("market", "stations", good.bestInfo.key) end})
    return {
        title = good.title,
        sub = T("mkt_soldAt", good.count),
        image = good.icon,
        icon = "market",
        badge = {text = F.formatPrice(good.best), color = "accent"},
        lines = lines,
        chart = chart,
        notes = chart == nil and T("mkt_noSeason") or nil,
        actions = actions,
    }
end

local function passesPriceFilter(filter, good, liters, trend)
    if filter == "stock" then
        return liters > 0
    elseif filter == "rising" then
        return trend ~= nil and trend > 0.005
    elseif filter == "falling" then
        return trend ~= nil and trend < -0.005
    end
    return true
end

local function buildPrices(ctx)
    local goods = FOMarket.getGoods()
    local stock = FOMarket.getStock()
    local state = ctx.state
    state.filter = state.filter or 1
    local filter = PRICE_FILTERS[state.filter] or "all"
    local rows = {}
    local total, rising, falling, above = 0, 0, 0, 0
    for fillTypeIndex, good in pairs(goods) do
        total = total + 1
        local trend = FOMarket.getTrend(fillTypeIndex, TREND_DAYS)
        local liters = stockOf(stock, fillTypeIndex)
        if trend ~= nil and trend > 0.005 then
            rising = rising + 1
        elseif trend ~= nil and trend < -0.005 then
            falling = falling + 1
        end
        local v = vsBase(good)
        if v ~= nil and v > 0.02 then
            above = above + 1
        end
        if passesPriceFilter(filter, good, liters, trend) then
            table.insert(rows, {
                key = fillTypeIndex,
                icon = goodIcon(good),
                cells = {
                    good = good.title,
                    price = {text = F.formatPrice(good.best), color = "accent"},
                    station = good.bestInfo.name,
                    stations = tostring(good.count),
                    trend = trendBadge(trend),
                    base = vsBaseBadge(good),
                    stock = liters > 0 and F.formatVolumeShort(liters) or {text = "-", color = "faint"},
                },
                sort = {good = F.lower(good.title), price = good.best, station = F.lower(good.bestInfo.name), stations = good.count,
                        trend = trend or -99, base = v or -99, stock = liters},
            })
        end
    end
    local running = 0
    for _, demand in ipairs(FOMarket.getDemands()) do
        if demand.running then
            running = running + 1
        end
    end
    return {
        kpis = {
            {label = T("mkt_kpiGoods"), value = tostring(total), sub = T("mkt_kpiGoodsSub", #FOMarket.getStations()), icon = "market"},
            {label = T("mkt_kpiRising"), value = tostring(rising), sub = T("mkt_kpiTrendSub", TREND_DAYS), color = "good", icon = "up"},
            {label = T("mkt_kpiFalling"), value = tostring(falling), sub = T("mkt_kpiTrendSub", TREND_DAYS), color = "bad", icon = "down"},
            {label = T("mkt_kpiAbove"), value = tostring(above), sub = T("mkt_kpiAboveSub"), color = "info", icon = "star",
             progress = total > 0 and above / total or 0},
            {label = T("mkt_kpiDemands"), value = tostring(running), sub = T("mkt_kpiDemandsSub"),
             color = running > 0 and "accent" or "faint", icon = "flag"},
        },
        columns = {
            {key = "good", title = T("mkt_colGood")},
            {key = "price", title = T("mkt_colBest"), w = 120, align = "right"},
            {key = "station", title = T("mkt_colWhere"), w = 210},
            {key = "stations", title = T("mkt_colStations"), w = 70, align = "right"},
            {key = "trend", title = T("mkt_colTrend"), w = 100, kind = "badge"},
            {key = "base", title = T("mkt_colVsBase"), w = 100, kind = "badge"},
            {key = "stock", title = T("mkt_colStock"), w = 100, align = "right"},
        },
        rows = rows,
        sort = {key = "good"},
        empty = total == 0 and T("mkt_noStations") or T("mkt_noMatch"),
        detail = function(row)
            local detail = goodDetail(goods[row.key], stock)
            -- Advisor: a price alert for this good (Advisor > Price alerts with the good picked); 3 actions at most
            local name = F.getFillTypeName(row.key)
            if detail ~= nil and name ~= nil and FOAdvisor ~= nil and F.getModule("advisor") ~= nil then
                table.insert(detail.actions, 2, {text = T("adv_priceAlert"), run = function(_, c) c.open("advisor", "alerts", "good_" .. name) end})
                while #detail.actions > 3 do
                    table.remove(detail.actions)
                end
            end
            return detail
        end,
        tabAction = {text = T("ui_filter", T("mkt_filter_" .. filter)), run = function(c)
            c.state.filter = (c.state.filter or 1) % #PRICE_FILTERS + 1
            return true
        end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- deals
---------------------------------------------------------------------------------------------------------------------

local function dealDetail(fillTypeIndex, liters, good)
    local title = F.getFillTypeTitle(fillTypeIndex)
    if good == nil then
        return {title = title, sub = F.formatVolume(liters), image = F.getFillTypeIcon(fillTypeIndex), icon = "market",
                lines = {{label = T("mkt_colAmount"), value = F.formatVolume(liters)}}, notes = T("mkt_noBuyer"),
                actions = {{text = T("module_storage"), run = function(_, c) c.open("storage", "goods") end}}}
    end
    local px, pz = F.getPlayerPosition()
    local lines = {{label = T("mkt_stationsFor", F.formatVolumeShort(liters)), value = "", header = true}}
    for i = 1, math.min(9, #good.offers) do
        local offer = good.offers[i]
        local d = F.distance(px, pz, offer.info.x, offer.info.z)
        local value = F.formatMoney(liters * offer.price) .. "  ·  " .. F.formatPrice(offer.price)
        if d ~= nil then
            value = value .. "  ·  " .. F.formatDistance(d)
        end
        table.insert(lines, {label = offer.info.name, value = value, color = i == 1 and "accent" or "text",
                             bar = good.best > 0 and offer.price / good.best or 0, barColor = i == 1 and "accent" or "info"})
    end
    if good.base > 0 then
        table.insert(lines, {label = T("mkt_atBase"), value = F.formatMoney(liters * good.base), color = "dim"})
    end
    local extra = liters * (good.best - good.low)
    if #good.offers > 1 and extra > 0.5 then
        table.insert(lines, {label = T("mkt_bestVsWorst"), value = F.formatSignedMoney(extra), color = "good"})
    end
    local actions = {}
    local target = targetAction(good.bestInfo)
    if target ~= nil then
        table.insert(actions, target)
    end
    table.insert(actions, {text = T("mkt_showPrices"), run = function(_, c) c.open("market", "prices", fillTypeIndex) end})
    table.insert(actions, {text = T("module_storage"), run = function(_, c) c.open("storage", "goods") end})
    return {
        title = title,
        sub = F.formatVolume(liters),
        image = good.icon,
        icon = "market",
        badge = {text = F.formatMoney(liters * good.best, true), color = "accent"},
        lines = lines,
        actions = actions,
    }
end

local function buildDeals(ctx)
    local goods = FOMarket.getGoods()
    local stock = FOMarket.getStock()
    local px, pz = F.getPlayerPosition()
    local rows = {}
    local total, totalBase, count, noBuyer, demandValue = 0, 0, 0, 0, 0
    local top
    for fillTypeIndex, amount in pairs(stock) do
        local liters = tonumber(amount) or 0
        if liters >= 1 then
            count = count + 1
            local good = goods[fillTypeIndex]
            local value = good ~= nil and liters * good.best or 0
            if good == nil then
                noBuyer = noBuyer + 1
            else
                total = total + value
                totalBase = totalBase + liters * (good.base > 0 and good.base or good.best)
                if top == nil or value > top.value then
                    top = {title = good.title, value = value}
                end
                if #FOMarket.getRunningDemands(fillTypeIndex) > 0 then
                    demandValue = demandValue + value
                end
            end
            local d = good ~= nil and F.distance(px, pz, good.bestInfo.x, good.bestInfo.z) or nil
            table.insert(rows, {
                key = fillTypeIndex,
                icon = good ~= nil and goodIcon(good) or (F.getFillTypeIcon(fillTypeIndex) ~= nil
                    and {file = F.getFillTypeIcon(fillTypeIndex), cell = "silo"} or "silo"),
                dim = good == nil,
                cells = {
                    good = F.getFillTypeTitle(fillTypeIndex),
                    amount = F.formatVolumeShort(liters),
                    price = good ~= nil and F.formatPrice(good.best) or {text = "-", color = "faint"},
                    value = good ~= nil and {text = F.formatMoney(value), color = "accent"} or {text = T("mkt_noBuyerShort"), color = "faint"},
                    share = {value = 0, text = ""},
                    station = good ~= nil and good.bestInfo.name or {text = "-", color = "faint"},
                    distance = d ~= nil and F.formatDistance(d) or "-",
                },
                sort = {good = F.lower(F.getFillTypeTitle(fillTypeIndex)), amount = liters, price = good ~= nil and good.best or 0,
                        value = value, share = value, station = good ~= nil and F.lower(good.bestInfo.name) or "~", distance = d or 1e9},
                value = value,
            })
        end
    end
    for _, row in ipairs(rows) do
        local share = total > 0 and row.value / total or 0
        row.cells.share = {value = F.clamp(share, 0, 1), text = F.formatPercent(share), color = "accent"}
    end
    local premium = total - totalBase
    return {
        kpis = {
            {label = T("mkt_kpiStockValue"), value = F.formatMoney(total, true), sub = T("mkt_kpiStockValueSub"), color = "accent", icon = "coins"},
            {label = T("mkt_kpiStockGoods"), value = tostring(count),
             sub = noBuyer > 0 and T("mkt_kpiNoBuyer", noBuyer) or T("mkt_kpiAllSellable"), icon = "silo"},
            {label = T("mkt_kpiTop"), value = top ~= nil and F.formatMoney(top.value, true) or "-", sub = top ~= nil and top.title or T("ui_noData"),
             color = "good", icon = "star", progress = (top ~= nil and total > 0) and top.value / total or nil},
            {label = T("mkt_kpiPremium"), value = F.formatSignedMoney(premium), sub = T("mkt_kpiPremiumSub"),
             color = premium >= 0 and "good" or "warn", icon = "up"},
            {label = T("mkt_kpiDemandStock"), value = F.formatMoney(demandValue, true), sub = T("mkt_kpiDemandStockSub"),
             color = demandValue > 0 and "accent" or "faint", icon = "flag"},
        },
        columns = {
            {key = "good", title = T("mkt_colGood")},
            {key = "amount", title = T("mkt_colAmount"), w = 100, align = "right"},
            {key = "price", title = T("mkt_colBest"), w = 110, align = "right"},
            {key = "value", title = T("mkt_colValue"), w = 120, align = "right"},
            {key = "share", title = T("mkt_colShare"), w = 110, kind = "bar"},
            {key = "station", title = T("mkt_colWhere"), w = 190},
            {key = "distance", title = T("mkt_colDistance"), w = 90, align = "right"},
        },
        rows = rows,
        sort = {key = "value", desc = true},
        empty = FOMarket.hasStockReader() and T("mkt_noStock") or T("mkt_noStockReader"),
        detail = function(row) return dealDetail(row.key, stockOf(stock, row.key), goods[row.key]) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- stations
---------------------------------------------------------------------------------------------------------------------

local function stationDetail(info, goods, stock)
    if info == nil then
        return nil
    end
    local list = {}
    for fillTypeIndex, price in pairs(info.prices) do
        local good = goods[fillTypeIndex]
        local best = good ~= nil and good.best or price
        table.insert(list, {fillTypeIndex = fillTypeIndex, price = price, ratio = best > 0 and price / best or 0,
                            title = F.getFillTypeTitle(fillTypeIndex), liters = stockOf(stock, fillTypeIndex)})
    end
    FarmOps.sortBy(list, function(e) return e.liters * e.price + e.ratio end, true)
    local lines = {}
    for i = 1, math.min(12, #list) do
        local e = list[i]
        local value = F.formatPrice(e.price)
        if e.liters > 0 then
            value = value .. "  ·  " .. F.formatMoney(e.liters * e.price)
        end
        table.insert(lines, {label = e.title, value = value, color = e.ratio >= 0.999 and "good" or "text", bar = e.ratio,
                             barColor = e.ratio >= 0.999 and "good" or "info"})
    end
    if #list > 12 then
        table.insert(lines, {label = T("mkt_moreGoods", #list - 12), value = "", color = "faint"})
    end
    local d = playerDistance(info)
    local actions = {}
    local target = targetAction(info, true)
    if target ~= nil then
        table.insert(actions, target)
    end
    if list[1] ~= nil then
        local first = list[1]
        table.insert(actions, {text = T("mkt_pricesOf", first.title), run = function(_, c) c.open("market", "prices", first.fillTypeIndex) end})
    end
    return {
        title = info.name,
        sub = T("mkt_stationSub", info.count, d ~= nil and F.formatDistance(d) or "-"),
        icon = "market",
        badge = info.own and {text = T("mkt_own"), color = "good"} or nil,
        lines = lines,
        notes = T("mkt_stationNote"),
        actions = actions,
    }
end

local function buildStations(ctx)
    local stations = FOMarket.getStations()
    local goods = FOMarket.getGoods()
    local stock = FOMarket.getStock()
    local rows = {}
    local nearest, mostBest, bestForStock
    for _, info in ipairs(stations) do
        local bestFor = {}
        local stockValue = 0
        for fillTypeIndex, price in pairs(info.prices) do
            local good = goods[fillTypeIndex]
            if good ~= nil and good.bestInfo == info then
                table.insert(bestFor, good.title)
            end
            stockValue = stockValue + stockOf(stock, fillTypeIndex) * price
        end
        table.sort(bestFor)
        local names = {}
        for i = 1, math.min(2, #bestFor) do
            table.insert(names, bestFor[i])
        end
        if #bestFor > 2 then
            table.insert(names, "+" .. (#bestFor - 2))
        end
        local d = playerDistance(info)
        if d ~= nil and (nearest == nil or d < nearest.d) then
            nearest = {info = info, d = d}
        end
        if mostBest == nil or #bestFor > mostBest.n then
            mostBest = {info = info, n = #bestFor}
        end
        if stockValue > 0 and (bestForStock == nil or stockValue > bestForStock.value) then
            bestForStock = {info = info, value = stockValue}
        end
        local isTarget = FOMarket.isTarget(info)
        table.insert(rows, {
            key = info.key,
            icon = isTarget and "flag" or "market",
            iconColor = isTarget and "accent" or (info.own and "good" or nil),
            cells = {
                name = isTarget and {text = T("mkt_isTarget", info.name), color = "accent"} or info.name,
                goods = tostring(info.count),
                best = #names > 0 and table.concat(names, ", ") or {text = "-", color = "faint"},
                distance = d ~= nil and F.formatDistance(d) or "-",
                value = stockValue > 0 and {text = F.formatMoney(stockValue), color = "accent"} or {text = "-", color = "faint"},
            },
            sort = {name = F.lower(info.name), goods = info.count, best = #bestFor, distance = d or 1e9, value = stockValue},
        })
    end
    return {
        kpis = {
            {label = T("mkt_kpiStations"), value = tostring(#stations), sub = T("mkt_kpiStationsSub"), icon = "market"},
            {label = T("mkt_kpiNearest"), value = nearest ~= nil and F.formatDistance(nearest.d) or "-",
             sub = nearest ~= nil and nearest.info.name or T("ui_unknown"), color = "info", icon = "pin"},
            {label = T("mkt_kpiMostBest"), value = mostBest ~= nil and tostring(mostBest.n) or "-",
             sub = mostBest ~= nil and mostBest.info.name or T("ui_noData"), color = "good", icon = "star"},
            {label = T("mkt_kpiBestForStock"), value = bestForStock ~= nil and F.formatMoney(bestForStock.value, true) or "-",
             sub = bestForStock ~= nil and bestForStock.info.name or T("mkt_kpiNoStockHere"), color = "accent", icon = "coins"},
        },
        columns = {
            {key = "name", title = T("mkt_colStation")},
            {key = "goods", title = T("mkt_colGoods"), w = 80, align = "right"},
            {key = "best", title = T("mkt_colBestFor"), w = 280},
            {key = "distance", title = T("mkt_colDistance"), w = 110, align = "right"},
            {key = "value", title = T("mkt_colStockHere"), w = 150, align = "right"},
        },
        rows = rows,
        sort = {key = "distance"},
        empty = T("mkt_noStations"),
        detail = function(row) return stationDetail(FOMarket.getStationByKey(row.key), goods, stock) end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- history
---------------------------------------------------------------------------------------------------------------------

-- the goods the Extra 2 button steps through: what the farm holds (by value), else the best paid goods
local function historyCandidates(goods, stock)
    local list = {}
    for fillTypeIndex, amount in pairs(stock) do
        local good = goods[fillTypeIndex]
        local liters = tonumber(amount) or 0
        if good ~= nil and liters > 0 then
            table.insert(list, {fillTypeIndex = fillTypeIndex, order = liters * good.best})
        end
    end
    if #list == 0 then
        for fillTypeIndex, good in pairs(goods) do
            table.insert(list, {fillTypeIndex = fillTypeIndex, order = good.best})
        end
    end
    FarmOps.sortBy(list, function(e) return e.order end, true)
    local result = {}
    for i = 1, math.min(12, #list) do
        table.insert(result, list[i].fillTypeIndex)
    end
    return result
end

local function buildHistory(ctx)
    local goods = FOMarket.getGoods()
    local stock = FOMarket.getStock()
    local state = ctx.state
    local candidates = historyCandidates(goods, stock)
    -- a link from another tab (ctx.open(..., fillTypeIndex)) picks the good
    if state.selectedKey ~= nil and goods[state.selectedKey] ~= nil then
        state.fillType = state.selectedKey
    end
    state.selectedKey = nil
    if state.fillType ~= nil and goods[state.fillType] == nil then
        state.fillType = nil
    end
    state.fillType = state.fillType or candidates[1]
    local inList = false
    for _, fillTypeIndex in ipairs(candidates) do
        if fillTypeIndex == state.fillType then
            inList = true
        end
    end
    if state.fillType ~= nil and not inList then
        table.insert(candidates, 1, state.fillType)
    end
    local fillTypeIndex = state.fillType
    local good = fillTypeIndex ~= nil and goods[fillTypeIndex] or nil
    local tabAction
    if #candidates > 1 then
        tabAction = {text = T("mkt_goodPick", good ~= nil and good.title or "-"), run = function(c)
            local index = 1
            for i, ft in ipairs(candidates) do
                if ft == c.state.fillType then
                    index = i
                end
            end
            c.state.fillType = candidates[index % #candidates + 1]
            return true
        end}
    end
    if good == nil then
        return {
            main = "chart",
            kpis = {
                {label = T("mkt_kpiToday"), value = "-", sub = T("mkt_noStations"), icon = "market"},
                {label = T("mkt_kpiHighest"), value = "-", sub = T("ui_noData"), icon = "up"},
                {label = T("mkt_kpiLowest"), value = "-", sub = T("ui_noData"), icon = "down"},
            },
            chart = {title = T("mkt_historyTitleNone"), legend = T("mkt_historyLegendEmpty"), bars = {}},
            columns = chartColumns("history", "none"),
            rows = {},
            summary = {title = T("tab_market_history"), icon = "market", notes = T("mkt_noStations")},
            tabAction = tabAction,
        }
    end
    local today = ctx.now.monotonicDay
    local history = FOHistory ~= nil and FOHistory.getPrices ~= nil and FOHistory.getPrices(fillTypeIndex) or {}
    local past = {}
    for _, entry in ipairs(history) do
        if entry.day ~= nil and entry.day < today then
            table.insert(past, entry)
        end
    end
    local bars = {}
    local first = math.max(1, #past - 22)
    local lastPeriod
    local min, max, sum, n = good.best, good.best, good.best, 1
    for i = first, #past do
        local entry = past[i]
        local price = entry.price or 0
        local label = ""
        if entry.period ~= lastPeriod then
            label = F.periodName(entry.period or 1, true)
            lastPeriod = entry.period
        end
        table.insert(bars, {value = price * 1000, label = label, color = "info"})
        min, max, sum, n = math.min(min, price), math.max(max, price), sum + price, n + 1
    end
    table.insert(bars, {value = good.best * 1000, label = T("mkt_today"), color = "accent", text = F.formatPrice(good.best), current = true})
    local avg = sum / n
    local trend = FOMarket.getTrend(fillTypeIndex, TREND_DAYS)
    local liters = stockOf(stock, fillTypeIndex)
    local lines = {
        {label = T("mkt_bestNow"), value = F.formatPrice(good.best), color = "accent"},
        {label = T("mkt_where"), value = good.bestInfo.name, color = "info"},
        {label = T("mkt_highest"), value = F.formatPrice(max), color = "good"},
        {label = T("mkt_lowestRecorded"), value = F.formatPrice(min), color = "bad"},
        {label = T("mkt_average"), value = F.formatPrice(avg)},
        {label = T("mkt_trend", TREND_DAYS), value = trend ~= nil and signedPercent(trend) or T("ui_noData"),
         color = trend ~= nil and (trend >= 0 and "good" or "bad") or "faint"},
        {label = T("mkt_basePrice"), value = good.base > 0 and F.formatPrice(good.base) or "-", color = "dim"},
        {label = T("mkt_daysRecorded"), value = tostring(#past + 1)},
    }
    if liters > 0 then
        table.insert(lines, {label = T("mkt_inStock"), value = F.formatVolumeShort(liters) .. "  ·  " .. F.formatMoney(liters * good.best),
                             color = "accent"})
        table.insert(lines, {label = T("mkt_atAverage"), value = F.formatMoney(liters * avg), color = "dim"})
    end
    local actions = {
        {text = T("mkt_showPrices"), run = function(_, c) c.open("market", "prices", fillTypeIndex) end},
    }
    local target = targetAction(good.bestInfo)
    if target ~= nil then
        table.insert(actions, target)
    end
    local position = max > min and (good.best - min) / (max - min) or nil
    return {
        main = "chart",
        kpis = {
            {label = T("mkt_kpiToday"), value = F.formatPrice(good.best), sub = good.bestInfo.name, color = "accent", icon = "market",
             progress = position},
            {label = T("mkt_kpiHighest"), value = F.formatPrice(max), sub = T("mkt_kpiInDays", n), color = "good", icon = "up"},
            {label = T("mkt_kpiLowest"), value = F.formatPrice(min), sub = T("mkt_kpiInDays", n), color = "bad", icon = "down"},
            {label = T("mkt_kpiAverage"), value = F.formatPrice(avg),
             sub = avg > 0 and T("mkt_kpiVsAverage", signedPercent(good.best / avg - 1)) or "", color = "info", icon = "sort"},
            {label = T("mkt_kpiTrend", TREND_DAYS), value = trend ~= nil and signedPercent(trend) or "-",
             sub = trend ~= nil and T("mkt_kpiTrendSubShort") or T("mkt_kpiTrendNone"),
             color = trend ~= nil and (trend >= 0 and "good" or "bad") or "faint", icon = (trend or 0) >= 0 and "up" or "down"},
        },
        chart = {
            title = T("mkt_historyTitle", good.title),
            legend = #past > 0 and T("mkt_historyLegend") or T("mkt_historyLegendEmpty"),
            bars = bars,
            format = function(v) return F.formatMoney(v) end,
        },
        columns = chartColumns("history", fillTypeIndex, #bars, string.format("%.4f", good.best), good.bestInfo.key),
        rows = {},
        summary = {
            title = good.title,
            sub = T("mkt_historySub"),
            image = good.icon,
            icon = "market",
            badge = {text = F.formatPrice(good.best), color = "accent"},
            lines = lines,
            actions = actions,
        },
        tabAction = tabAction,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- demands
---------------------------------------------------------------------------------------------------------------------

local function demandDetail(demand, stock, goods)
    if demand == nil then
        return nil
    end
    local liters = stockOf(stock, demand.fillTypeIndex)
    local good = goods[demand.fillTypeIndex]
    local lines = {
        {label = T("mkt_colStation"), value = demand.stationName, color = "info"},
        {label = T("mkt_colFactor"), value = demandFactorText(demand.factor), color = "accent"},
        {label = T("mkt_colState"), value = demand.running and T("mkt_running") or T("mkt_planned"), color = demand.running and "good" or "info"},
        {label = T("mkt_colStart"), value = demand.running and T("mkt_started") or inHours(demand.startsIn)},
        {label = T("mkt_colEnd"), value = demand.running and hoursLeft(demand.endsIn) or inHours(demand.endsIn)},
        {label = T("mkt_duration"), value = T("mkt_hours", math.floor(demand.duration + 0.5))},
    }
    if demand.price ~= nil then
        table.insert(lines, {label = T("mkt_priceThere"), value = F.formatPrice(demand.price), color = "accent"})
    end
    if good ~= nil then
        table.insert(lines, {label = T("mkt_bestNow"), value = F.formatPrice(good.best) .. "  ·  " .. good.bestInfo.name})
    end
    if liters > 0 then
        local price = demand.price or (good ~= nil and good.best) or 0
        table.insert(lines, {label = T("mkt_inStock"), value = F.formatVolumeShort(liters) .. "  ·  " .. F.formatMoney(liters * price),
                             color = "accent"})
    end
    local actions = {}
    local target = targetAction(demand.info)
    if target ~= nil then
        table.insert(actions, target)
    end
    table.insert(actions, {text = T("mkt_showPrices"), run = function(_, c) c.open("market", "prices", demand.fillTypeIndex) end})
    return {
        title = demand.title,
        sub = demand.stationName,
        image = demand.icon,
        icon = "flag",
        badge = {text = demandFactorText(demand.factor), color = "accent"},
        lines = lines,
        notes = T("mkt_demandNote"),
        actions = actions,
    }
end

local function buildDemands(ctx)
    local demands = FOMarket.getDemands()
    local stock = FOMarket.getStock()
    local goods = FOMarket.getGoods()
    local rows = {}
    local running, planned, bestFactor, stockValue = 0, 0, nil, 0
    local nextStart
    for _, demand in ipairs(demands) do
        local liters = stockOf(stock, demand.fillTypeIndex)
        local price = demand.price or (goods[demand.fillTypeIndex] ~= nil and goods[demand.fillTypeIndex].best) or 0
        if demand.running then
            running = running + 1
            stockValue = stockValue + liters * price
        else
            planned = planned + 1
            if nextStart == nil or demand.startsIn < nextStart.startsIn then
                nextStart = demand
            end
        end
        if bestFactor == nil or demand.factor > bestFactor.factor then
            bestFactor = demand
        end
        table.insert(rows, {
            key = demand.key,
            icon = demand.icon ~= nil and {file = demand.icon, cell = "flag"} or "flag",
            dim = not demand.running,
            cells = {
                good = demand.title,
                station = demand.stationName,
                factor = {text = demandFactorText(demand.factor), color = "accent"},
                state = demand.running and {text = T("mkt_running"), color = "good"} or {text = T("mkt_planned"), color = "info"},
                start = demand.running and T("mkt_started") or inHours(demand.startsIn),
                ends = demand.running and hoursLeft(demand.endsIn) or inHours(demand.endsIn),
                stock = liters > 0 and {text = F.formatVolumeShort(liters), color = "accent"} or {text = "-", color = "faint"},
            },
            sort = {good = F.lower(demand.title), station = F.lower(demand.stationName), factor = demand.factor,
                    state = demand.running and 0 or 1, start = demand.startsIn, ends = demand.endsIn, stock = liters},
        })
    end
    return {
        kpis = {
            {label = T("mkt_kpiRunning"), value = tostring(running), sub = T("mkt_kpiRunningSub"), color = running > 0 and "good" or "faint",
             icon = "flag"},
            {label = T("mkt_kpiPlanned"), value = tostring(planned),
             sub = nextStart ~= nil and T("mkt_kpiNextStart", nextStart.title, inHours(nextStart.startsIn)) or T("mkt_kpiNothingPlanned"),
             color = "info", icon = "clock"},
            {label = T("mkt_kpiBestFactor"), value = bestFactor ~= nil and demandFactorText(bestFactor.factor) or "-",
             sub = bestFactor ~= nil and bestFactor.title or T("ui_noData"), color = "accent", icon = "star"},
            {label = T("mkt_kpiDemandStock"), value = F.formatMoney(stockValue, true), sub = T("mkt_kpiDemandStockSub"),
             color = stockValue > 0 and "accent" or "faint", icon = "coins"},
        },
        columns = {
            {key = "good", title = T("mkt_colGood")},
            {key = "station", title = T("mkt_colStation"), w = 200},
            {key = "factor", title = T("mkt_colFactor"), w = 90, kind = "badge"},
            {key = "state", title = T("mkt_colState"), w = 110, kind = "badge"},
            {key = "start", title = T("mkt_colStart"), w = 110, align = "right"},
            {key = "ends", title = T("mkt_colEnd"), w = 120, align = "right"},
            {key = "stock", title = T("mkt_colStock"), w = 90, align = "right"},
        },
        rows = rows,
        sort = {key = "state"},
        empty = T("mkt_noDemands"),
        detail = function(row)
            for _, demand in ipairs(demands) do
                if demand.key == row.key then
                    return demandDetail(demand, stock, goods)
                end
            end
            return nil
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- advisor
---------------------------------------------------------------------------------------------------------------------

local ADVICE_COLOR = {demand = "good", waitDemand = "info", wait = "warn", peak = "good", sell = "good", hold = "dim",
                      flat = "dim", nobuyer = "faint"}
local ADVICE_ORDER = {demand = 1, peak = 2, sell = 3, waitDemand = 4, wait = 5, hold = 6, flat = 7, nobuyer = 8}

-- the recommendation as a sentence
local function adviceText(a)
    if a.advice == "demand" then
        return T("mkt_adv_demandText", a.demand.stationName, demandFactorText(a.demand.factor))
    elseif a.advice == "waitDemand" then
        return T("mkt_adv_waitDemandText", inHours(a.planned.startsIn), a.planned.stationName, demandFactorText(a.planned.factor))
    elseif a.advice == "wait" then
        return T("mkt_adv_waitText", F.periodName(a.bestPeriod), signedPercent(a.gainShare))
    elseif a.advice == "peak" then
        return T("mkt_adv_peakText", a.stats ~= nil and a.stats.n or 0)
    elseif a.advice == "sell" then
        return T("mkt_adv_sellText")
    elseif a.advice == "hold" then
        return T("mkt_adv_holdText", signedPercent(a.gainShare or 0), F.periodName(a.bestPeriod or 1))
    elseif a.advice == "flat" then
        return T("mkt_adv_flatText")
    end
    return T("mkt_adv_nobuyerText")
end

local function adviceDetail(a)
    if a == nil then
        return nil
    end
    local now = F.now()
    local lines = {{label = T("mkt_colAmount"), value = F.formatVolume(a.liters)}}
    if a.good == nil then
        return {title = a.title, sub = adviceText(a), image = a.icon, icon = "market", lines = lines, notes = T("mkt_noBuyer"),
                actions = {{text = T("module_storage"), run = function(_, c) c.open("storage", "goods") end}}}
    end
    table.insert(lines, {label = T("mkt_bestNow"), value = F.formatPrice(a.best) .. "  ·  " .. a.bestInfo.name, color = "accent"})
    table.insert(lines, {label = T("mkt_adv_valueNow"), value = F.formatMoney(a.value), color = "accent"})
    if a.demand ~= nil then
        table.insert(lines, {label = T("mkt_demandAt", a.demand.stationName), value = demandFactorText(a.demand.factor) .. "  ·  "
            .. hoursLeft(a.demand.endsIn), color = "good"})
        table.insert(lines, {label = T("mkt_adv_normal"), value = F.formatPrice(a.normal), color = "dim"})
    end
    if a.planned ~= nil then
        table.insert(lines, {label = T("mkt_adv_plannedDemand", a.planned.stationName),
                             value = demandFactorText(a.planned.factor) .. "  ·  " .. inHours(a.planned.startsIn), color = "info"})
    end
    if a.season ~= nil then
        table.insert(lines, {label = T("mkt_adv_overYear"), value = "", header = true})
        table.insert(lines, {label = T("mkt_adv_factorNow", F.periodName(now.period)), value = string.format("x %.2f", a.factorNow)})
        table.insert(lines, {label = T("mkt_adv_bestMonth"), value = F.periodName(a.bestPeriod) .. string.format("  ·  x %.2f", a.factorBest),
                             color = a.wait > 0 and "good" or "dim"})
        if a.wait > 0 then
            table.insert(lines, {label = T("mkt_adv_expected", F.periodName(a.bestPeriod)), value = F.formatPrice(a.expected)})
            table.insert(lines, {label = T("mkt_adv_gainWaiting", a.wait), value = F.formatSignedMoney(a.gain) .. "  ·  " .. signedPercent(a.gainShare),
                                 color = a.gain > 0 and "good" or "bad"})
        end
    end
    if a.stats ~= nil then
        table.insert(lines, {label = T("mkt_recordedRange", a.stats.n), value = F.formatPrice(a.stats.min) .. "  –  " .. F.formatPrice(a.stats.max),
                             color = a.atPeak and "good" or "info"})
    end
    -- the price over the year (normal best price scaled by the game's curve), this month and the best one marked
    local chart
    if a.season ~= nil then
        local bars = {}
        for i = 0, 11 do
            local period = (now.period - 1 + i) % 12 + 1
            local price = a.normal * a.season[period] / a.factorNow
            table.insert(bars, {value = price * 1000, label = F.periodName(period, true),
                                color = i == 0 and "accent" or (period == a.bestPeriod and "good" or "info")})
        end
        chart = {title = T("mkt_adv_chart"), bars = bars}
    end
    local actions = {}
    local target = targetAction(a.demand ~= nil and a.demand.info or a.bestInfo)
    if target ~= nil then
        table.insert(actions, target)
    end
    table.insert(actions, {text = T("mkt_showHistory"), run = function(_, c) c.open("market", "history", a.fillTypeIndex) end})
    table.insert(actions, {text = T("mkt_showPrices"), run = function(_, c) c.open("market", "prices", a.fillTypeIndex) end})
    return {
        title = a.title,
        sub = adviceText(a),
        image = a.icon,
        icon = "market",
        badge = {text = T("mkt_adv_" .. a.advice), color = ADVICE_COLOR[a.advice]},
        lines = lines,
        chart = chart,
        notes = chart == nil and T("mkt_noSeason") or nil,
        actions = actions,
    }
end

local function buildAdvisor(ctx)
    local list = FOMarket.getAdvisor()
    local rows = {}
    local valueNow, sellNow, sellValue, waiting, waitGain, noBuyer = 0, 0, 0, 0, 0, 0
    local bestWait
    for _, a in ipairs(list) do
        local sellsNow = a.advice == "demand" or a.advice == "peak" or a.advice == "sell"
        if a.good ~= nil then
            valueNow = valueNow + a.value
        else
            noBuyer = noBuyer + 1
        end
        if sellsNow then
            sellNow = sellNow + 1
            sellValue = sellValue + a.value
        elseif a.advice == "wait" then
            waiting = waiting + 1
            waitGain = waitGain + math.max(a.gain or 0, 0)
            if bestWait == nil or (a.gain or 0) > (bestWait.gain or 0) then
                bestWait = a
            end
        end
        local monthCell = {text = "-", color = "faint"}
        if a.bestPeriod ~= nil then
            monthCell = a.wait > 0 and {text = F.periodName(a.bestPeriod, true) .. "  " .. signedPercent(a.factorBest / a.factorNow - 1, 0), color = "info"}
                or {text = T("mkt_adv_nowShort"), color = "good"}
        end
        local gainCell = {text = "-", color = "faint"}
        if a.gain ~= nil and a.wait ~= nil and a.wait > 0 then
            gainCell = {text = F.formatSignedMoney(a.gain), color = a.gain > 0 and "good" or "bad"}
        end
        table.insert(rows, {
            key = a.fillTypeIndex,
            icon = a.icon ~= nil and {file = a.icon, cell = "market"} or "market",
            dim = a.good == nil,
            cells = {
                good = a.title,
                amount = F.formatVolumeShort(a.liters),
                price = a.good ~= nil and {text = F.formatPrice(a.best), color = "accent"} or {text = "-", color = "faint"},
                station = a.good ~= nil and (a.demand ~= nil and a.demand.stationName or a.bestInfo.name) or {text = "-", color = "faint"},
                value = a.good ~= nil and F.formatMoney(a.value) or {text = T("mkt_noBuyerShort"), color = "faint"},
                month = monthCell,
                gain = gainCell,
                advice = {text = T("mkt_adv_" .. a.advice), color = ADVICE_COLOR[a.advice]},
            },
            sort = {good = F.lower(a.title), amount = a.liters, price = a.best or 0, station = a.good ~= nil and F.lower(a.bestInfo.name) or "~",
                    value = a.value or 0, month = a.wait or 99, gain = a.gain or -1e12, advice = ADVICE_ORDER[a.advice] or 9},
        })
    end
    return {
        kpis = {
            {label = T("mkt_kpiStockValue"), value = F.formatMoney(valueNow, true), sub = T("mkt_kpiStockValueSub"), color = "accent", icon = "coins"},
            {label = T("mkt_kpiAdvSell"), value = tostring(sellNow), sub = T("mkt_kpiAdvSellSub", F.formatMoney(sellValue, true)),
             color = sellNow > 0 and "good" or "faint", icon = "check"},
            {label = T("mkt_kpiAdvWait"), value = tostring(waiting), sub = T("mkt_kpiAdvWaitSub", F.formatSignedMoney(waitGain)),
             color = waiting > 0 and "warn" or "faint", icon = "clock"},
            {label = T("mkt_kpiAdvBest"), value = bestWait ~= nil and F.formatSignedMoney(bestWait.gain) or "-",
             sub = bestWait ~= nil and T("mkt_kpiAdvBestSub", bestWait.title, F.periodName(bestWait.bestPeriod)) or T("mkt_kpiAdvNoWait"),
             color = "info", icon = "calendar"},
            {label = T("mkt_kpiAdvNoBuyer"), value = tostring(noBuyer), sub = T("mkt_kpiAdvNoBuyerSub"), color = noBuyer > 0 and "warn" or "faint",
             icon = "warn"},
        },
        columns = {
            {key = "good", title = T("mkt_colGood")},
            {key = "amount", title = T("mkt_colAmount"), w = 80, align = "right"},
            {key = "price", title = T("mkt_colBest"), w = 100, align = "right"},
            {key = "station", title = T("mkt_colWhere"), w = 150},
            {key = "value", title = T("mkt_colValue"), w = 100, align = "right"},
            {key = "month", title = T("mkt_colBestMonth"), w = 95, align = "right"},
            {key = "gain", title = T("mkt_colGain"), w = 100, align = "right"},
            {key = "advice", title = T("mkt_colAdvice"), w = 115, kind = "badge"},
        },
        rows = rows,
        sort = {key = "value", desc = true},
        empty = FOMarket.hasStockReader() and T("mkt_noStock") or T("mkt_noStockReader"),
        status = T("mkt_advStatus"),
        detail = function(row)
            for _, a in ipairs(list) do
                if a.fillTypeIndex == row.key then
                    return adviceDetail(a)
                end
            end
            return nil
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- comparison
---------------------------------------------------------------------------------------------------------------------

local COMPARE_GROUPS = {"stock", "crops", "other", "movers"}
local COMPARE_MAX = 30
local STRIP = 12

-- the price history as 12 cells (oldest left, today right), each coloured by where it sits between min and max
local function priceStrip(series)
    local strip = {}
    local prices = series.prices
    local n = #prices
    local range = series.max - series.min
    local function cell(price, isToday)
        local level = range > 0 and (price - series.min) / range or 0.5
        return {color = F.levelColor(level), alpha = isToday and 1 or 0.75}
    end
    if n <= STRIP then
        for i = 1, n do
            strip[STRIP - n + i] = cell(prices[i].price, prices[i].today)
        end
    else
        -- 11 buckets of the past days (averaged) and today in the last cell
        local past = n - 1
        for b = 1, STRIP - 1 do
            local from = math.floor((b - 1) * past / (STRIP - 1)) + 1
            local to = math.max(from, math.floor(b * past / (STRIP - 1)))
            local sum = 0
            for i = from, to do
                sum = sum + prices[i].price
            end
            strip[b] = cell(sum / (to - from + 1), false)
        end
        strip[STRIP] = cell(prices[n].price, true)
    end
    return strip
end

local function changeBadge(change)
    if change == nil then
        return {text = T("mkt_noTrend"), color = "faint"}
    end
    return {text = signedPercent(change), color = change > 0.005 and "good" or (change < -0.005 and "bad" or "dim")}
end

-- the goods of a group: {fillTypeIndex, ...}
local function compareGoods(group, goods, stock)
    local list = {}
    local crops = {}
    if FOCrops ~= nil and FOCrops.getAll ~= nil then
        for _, crop in ipairs(FOCrops.getAll() or {}) do
            if crop.fillTypeIndex ~= nil then
                crops[crop.fillTypeIndex] = true
            end
        end
    end
    for fillTypeIndex, good in pairs(goods) do
        local liters = stockOf(stock, fillTypeIndex)
        local take = (group == "stock" and liters > 0) or (group == "crops" and crops[fillTypeIndex] == true)
            or (group == "other" and crops[fillTypeIndex] ~= true) or group == "movers"
        if take then
            table.insert(list, {fillTypeIndex = fillTypeIndex, order = liters * good.best})
        end
    end
    if group == "movers" then
        local movers = {}
        for _, e in ipairs(list) do
            local series = FOMarket.getSeries(e.fillTypeIndex)
            if series ~= nil and series.changeAll ~= nil then
                table.insert(movers, {fillTypeIndex = e.fillTypeIndex, order = math.abs(series.changeAll)})
            end
        end
        list = movers
    end
    FarmOps.sortBy(list, function(e) return e.order end, true)
    local result = {}
    for i = 1, math.min(COMPARE_MAX, #list) do
        table.insert(result, list[i].fillTypeIndex)
    end
    return result
end

local function compareDetail(fillTypeIndex, series, good, stock)
    local liters = stockOf(stock, fillTypeIndex)
    local lines = {
        {label = T("mkt_bestNow"), value = F.formatPrice(series.now) .. "  ·  " .. good.bestInfo.name, color = "accent"},
        {label = T("mkt_highest"), value = F.formatPrice(series.max), color = "good"},
        {label = T("mkt_lowestRecorded"), value = F.formatPrice(series.min), color = "bad"},
        {label = T("mkt_average"), value = F.formatPrice(series.avg)},
        {label = T("mkt_cmp_vsAverage"), value = series.avg > 0 and signedPercent(series.now / series.avg - 1) or "-",
         color = series.now >= series.avg and "good" or "bad"},
        {label = T("mkt_cmp_change7"), value = series.change7 ~= nil and signedPercent(series.change7) or T("ui_noData"),
         color = series.change7 ~= nil and (series.change7 >= 0 and "good" or "bad") or "faint"},
        {label = T("mkt_cmp_changeAll", math.max(series.span or 1, 1)), value = series.changeAll ~= nil and signedPercent(series.changeAll) or T("ui_noData"),
         color = series.changeAll ~= nil and (series.changeAll >= 0 and "good" or "bad") or "faint"},
    }
    if series.position ~= nil then
        table.insert(lines, {label = T("mkt_cmp_inRange"), value = F.formatPercent(series.position), bar = series.position,
                             barColor = F.levelColor(series.position)})
    end
    if liters > 0 then
        table.insert(lines, {label = T("mkt_inStock"), value = F.formatVolumeShort(liters) .. "  ·  " .. F.formatMoney(liters * series.now),
                             color = "accent"})
        local extra = liters * (series.max - series.now)
        if extra > 0.5 then
            table.insert(lines, {label = T("mkt_cmp_atHighest"), value = F.formatSignedMoney(extra), color = "dim"})
        end
    end
    local bars = {}
    local prices = series.prices
    local lastPeriod
    for i = math.max(1, #prices - 11), #prices do
        local entry = prices[i]
        local label = ""
        if entry.today then
            label = T("mkt_today")
        elseif entry.period ~= nil and entry.period ~= lastPeriod then
            label = F.periodName(entry.period, true)
        end
        lastPeriod = entry.period
        table.insert(bars, {value = entry.price * 1000, label = label, color = entry.today and "accent" or "info"})
    end
    return {
        title = good.title,
        sub = series.n > 1 and T("mkt_cmp_sub", series.n) or T("mkt_cmp_subToday"),
        image = good.icon,
        icon = "market",
        badge = changeBadge(series.changeAll),
        lines = lines,
        chart = #bars > 1 and {title = T("mkt_cmp_chart"), bars = bars} or nil,
        notes = #bars <= 1 and T("mkt_historyLegendEmpty") or nil,
        actions = {
            {text = T("mkt_showHistory"), run = function(_, c) c.open("market", "history", fillTypeIndex) end},
            {text = T("tab_market_advisor"), run = function(_, c) c.open("market", "advisor", fillTypeIndex) end},
            {text = T("mkt_showPrices"), run = function(_, c) c.open("market", "prices", fillTypeIndex) end},
        },
    }
end

local function buildComparison(ctx)
    local goods = FOMarket.getGoods()
    local stock = FOMarket.getStock()
    local state = ctx.state
    state.group = state.group or 1
    local group = COMPARE_GROUPS[state.group] or "stock"
    local rows = {}
    local riser, faller
    local peaks, days = 0, 0
    local seriesOf = {}
    for _, fillTypeIndex in ipairs(compareGoods(group, goods, stock)) do
        local good = goods[fillTypeIndex]
        local series = FOMarket.getSeries(fillTypeIndex)
        if good ~= nil and series ~= nil then
            seriesOf[fillTypeIndex] = series
            days = math.max(days, series.n)
            if series.changeAll ~= nil and series.changeAll > 0.0005 and (riser == nil or series.changeAll > riser.change) then
                riser = {title = good.title, change = series.changeAll}
            end
            if series.changeAll ~= nil and series.changeAll < -0.0005 and (faller == nil or series.changeAll < faller.change) then
                faller = {title = good.title, change = series.changeAll}
            end
            if series.position ~= nil and series.position >= 0.999 then
                peaks = peaks + 1
            end
            local vsAvg = series.avg > 0 and series.now / series.avg - 1 or nil
            table.insert(rows, {
                key = fillTypeIndex,
                icon = goodIcon(good),
                cells = {
                    good = good.title,
                    price = {text = F.formatPrice(series.now), color = "accent"},
                    change7 = changeBadge(series.change7),
                    changeAll = changeBadge(series.changeAll),
                    range = series.position ~= nil and {value = series.position, text = F.formatPercent(series.position),
                                                        color = F.levelColor(series.position)} or {value = 0, text = "-"},
                    avg = vsAvg ~= nil and series.n > 1 and {text = signedPercent(vsAvg), color = vsAvg >= 0 and "good" or "bad"}
                        or {text = "-", color = "faint"},
                    strip = priceStrip(series),
                },
                sort = {good = F.lower(good.title), price = series.now, change7 = series.change7 or -99, changeAll = series.changeAll or -99,
                        range = series.position or -1, avg = vsAvg or -99, strip = series.n},
            })
        end
    end
    return {
        kpis = {
            {label = T("mkt_kpiCmpGoods"), value = tostring(#rows), sub = T("mkt_cmp_group_" .. group), icon = "market"},
            {label = T("mkt_kpiCmpRiser"), value = riser ~= nil and signedPercent(riser.change) or "-",
             sub = riser ~= nil and riser.title or T("mkt_kpiCmpNoRise"), color = "good", icon = "up"},
            {label = T("mkt_kpiCmpFaller"), value = faller ~= nil and signedPercent(faller.change) or "-",
             sub = faller ~= nil and faller.title or T("mkt_kpiCmpNoFall"), color = "bad", icon = "down"},
            {label = T("mkt_kpiCmpPeaks"), value = tostring(peaks), sub = T("mkt_kpiCmpPeaksSub"), color = peaks > 0 and "good" or "faint",
             icon = "star"},
            {label = T("mkt_kpiCmpDays"), value = tostring(days), sub = T("mkt_kpiCmpDaysSub"), color = "info", icon = "calendar"},
        },
        columns = {
            {key = "good", title = T("mkt_colGood")},
            {key = "price", title = T("mkt_colBest"), w = 100, align = "right"},
            {key = "change7", title = T("mkt_colChange7"), w = 85, kind = "badge"},
            {key = "changeAll", title = T("mkt_colChangeAll"), w = 85, kind = "badge"},
            {key = "range", title = T("mkt_colRange"), w = 125, kind = "bar"},
            {key = "avg", title = T("mkt_colVsAvg"), w = 75, align = "right"},
            {key = "strip", title = T("mkt_colStrip"), w = 170, kind = "months"},
        },
        rows = rows,
        sort = {key = "changeAll", desc = true},
        empty = group == "stock" and (FOMarket.hasStockReader() and T("mkt_cmp_noStock") or T("mkt_noStockReader")) or T("mkt_noMatch"),
        status = T("mkt_cmp_status"),
        detail = function(row)
            local good = goods[row.key]
            local series = seriesOf[row.key]
            if good == nil or series == nil then
                return nil
            end
            return compareDetail(row.key, series, good, stock)
        end,
        tabAction = {text = T("mkt_cmp_groupButton", T("mkt_cmp_group_" .. group)), run = function(c)
            c.state.group = (c.state.group or 1) % #COMPARE_GROUPS + 1
            return true
        end},
    }
end

FarmOps.registerModule({
    id = "market",
    tabs = {
        {id = "prices", build = buildPrices},
        {id = "deals", build = buildDeals},
        {id = "advisor", build = buildAdvisor},
        {id = "stations", build = buildStations},
        {id = "history", build = buildHistory},
        {id = "comparison", build = buildComparison},
        {id = "demands", build = buildDemands},
    },
})
