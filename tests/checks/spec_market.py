# Spec checks of docs/specs/market.md (MKT): Prices, Deals, Sell advisor, Selling points, Price history, Comparison,
# Special demands and the market alerts. Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g,
# ROOT). Every block puts back what it changes (SpecMkt.restore).

lua.execute(r"""
SpecMkt = {}
local S = SpecMkt
S.T = function(key, ...) return FarmOps.text(key, ...) end
S.ft = function(name) return g_fillTypeManager:getFillTypeIndexByName(name) end
S.undo = {}

function S.ctx(state)
    local c = {state = state or {}, now = FarmOps.now(), farmId = FarmOps.getFarmId(), opened = {}, toasts = {}}
    c.open = function(m, t, k) table.insert(c.opened, {m, t, k}) end
    c.toast = function(text, color) table.insert(c.toasts, {text, color}) end
    c.confirm = function(text, fn) fn() end
    c.askText = function(prompt, default, fn) fn(c.answer) end
    c.refresh = function() end
    return c
end
function S.build(tabId, state)
    FOData.invalidate()
    for _, tab in ipairs(FarmOps.getModule("market").tabs) do
        if tab.id == tabId then
            local c = S.ctx(state)
            return tab.build(c), c
        end
    end
end
function S.rows(view)
    local byKey, n = {}, 0
    for _, row in ipairs(view.rows or {}) do byKey[row.key] = row; n = n + 1 end
    return byKey, n
end
function S.text(v) if type(v) == "table" then return v.text end return v end
function S.line(detail, label)
    for _, line in ipairs(detail.lines or {}) do if line.label == label then return line end end
end
function S.set(t, k, v)
    local old = t[k]
    table.insert(S.undo, function() t[k] = old end)
    t[k] = v
end
function S.later(fn) table.insert(S.undo, fn) end
function S.restore()
    for i = #S.undo, 1, -1 do S.undo[i]() end
    S.undo = {}
    FOData.invalidate()
end
function S.near(a, b, eps) return a ~= nil and b ~= nil and math.abs(a - b) <= (eps or 1e-9) end
function S.signed(fraction, decimals)
    local text = FarmOps.formatPercent(math.abs(fraction), decimals or 1)
    if fraction > 0.0005 then return "+" .. text elseif fraction < -0.0005 then return "-" .. text end
    return text
end
function S.station(name)
    for _, st in ipairs(FAKE_STATIONS) do if st.stationName == name then return st end end
end
function S.stock(totals)
    S.set(FOStorage, "getTotals", function() return totals end)
    FOData.invalidate()
end
-- the selling points that count (the fake's own data)
function S.usable()
    local list = {}
    for _, st in ipairs(FAKE_STATIONS) do
        local p = st.owningPlaceable
        if st.isSellingPoint and not st.hideFromPricesMenu and p.spec_productionPoint == nil and p.spec_husbandry == nil
            and (p.ownerFarmId == 0 or p.ownerFarmId == 1) then
            list[#list + 1] = st
        end
    end
    return list
end
-- extra selling points for a moment (all buy WHEAT a little cheaper than the others)
function S.addStations(n, goods)
    local system = g_currentMission.storageSystem
    for i = 1, n do
        local p = {name = "Extra " .. i, rootNode = {x = 100 * i, z = 0}, ownerFarmId = 0, uniqueId = "extraStation" .. i}
        function p:getName() return self.name end
        function p:getOwnerFarmId() return self.ownerFarmId end
        function p:getUniqueId() return self.uniqueId end
        local st = {owningPlaceable = p, isSellingPoint = true, acceptedFillTypes = {}, priceList = {}, stationName = p.name}
        st.acceptedFillTypes[S.ft("WHEAT")] = true
        st.priceList[S.ft("WHEAT")] = 0.30 + i * 0.001
        for _, name in ipairs(goods or {}) do
            st.acceptedFillTypes[S.ft(name)] = true
            st.priceList[S.ft(name)] = 0.2
        end
        function st:getName() return self.stationName end
        function st:getEffectiveFillTypePrice(ft) return self.priceList[ft] or 0 end
        table.insert(system.unloadingStations, st)
    end
    S.later(function() for i = 1, n do table.remove(system.unloadingStations) end end)
    FOData.invalidate()
end
-- a demand of the fake economy, by fill type name
function S.demand(name)
    for _, d in ipairs(g_currentMission.economyManager.greatDemands) do
        if d.fillTypeIndex == S.ft(name) and d.isValid then return d end
    end
end
""")


def spec_mkt(body):
    res = lua.eval("(function()\nlocal S = SpecMkt\nlocal T = S.T\nlocal R = {}\n"
                   "local function ok(msg, cond, detail) R[#R + 1] = {msg, cond and true or false, tostring(detail)} end\n"
                   + body + "\nS.restore()\nreturn R\nend)()")
    for i in range(len(res)):
        r = res[i + 1]
        check(r[2], r[1], r[3])


# ---------------------------------------------------------------------------------------------------------------------
# Prices
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local best, count = {}, {}
for _, st in ipairs(S.usable()) do
    for ft, price in pairs(st.priceList) do
        if price > 0 then
            count[ft] = (count[ft] or 0) + 1
            if best[ft] == nil or price > best[ft].price then best[ft] = {price = price, name = st.stationName} end
        end
    end
end
local goods = 0
for _ in pairs(best) do goods = goods + 1 end
local view = S.build("prices")
local rows, n = S.rows(view)
local wheat = S.ft("WHEAT")
local w = rows[wheat]
local stock = FOStorage.getTotals()
local bad = {}
for ft, b in pairs(best) do
    local r = rows[ft]
    if r == nil or r.cells.price.text ~= FarmOps.formatPrice(b.price) or r.cells.station ~= b.name or r.cells.stations ~= tostring(count[ft]) then
        bad[#bad + 1] = FarmOps.getFillTypeName(ft)
    end
end
ok("MKT-001 every good some selling point buys: best price, where, number of selling points", n == goods and #bad == 0, table.concat(bad, ","))
local trend = FOHistory.getTrend(wheat, 6)
local base = FOMarket.getBasePrice(wheat)
ok("MKT-001 the trend over 6 recorded days, against the base price and the stock", trend ~= nil and w.cells.trend.text == S.signed(trend)
   and w.cells.base.text == S.signed(best[wheat].price / base - 1, 0) and S.text(w.cells.stock) == FarmOps.formatVolumeShort(stock[wheat]))
local names = {}
for _, info in ipairs(FOMarket.getStations()) do names[#names + 1] = info.name end
ok("MKT-002 selling points: the map's stations; productions, hidden ones and other farms' are left out",
   table.concat(names, ",") == "Biogas Plant,Farmers Market,Grain Elevator,Harbour,Sawmill,Sugar Factory", table.concat(names, ","))
S.set(S.station("Neighbour's Shop").owningPlaceable, "ownerFarmId", 1)
S.set(S.station("Sawmill").owningPlaceable, "spec_husbandry", {})
FOData.invalidate()
local own, saw = nil, false
for _, info in ipairs(FOMarket.getStations()) do
    if info.name == "Neighbour's Shop" then own = info end
    if info.name == "Sawmill" then saw = true end
end
ok("MKT-002 the farm's own selling point counts", own ~= nil and own.own == true)
ok("MKT-002 an animal pen is left out", not saw)
""")

spec_mkt(r"""
-- sugar beet's recorded price rises over the last days
local now = FarmOps.now()
local rise = {}
for i = 1, 8 do rise[i] = {day = now.monotonicDay - 9 + i, period = now.period, price = 0.10 + i * 0.002} end
S.set(FOHistory.prices, "SUGARBEET", rise)
local state = {}
local function trendOf(ft) return FOHistory.getTrend(ft, 6) end
local counts, okRows = {}, true
for i = 1, 4 do
    local view, c = S.build("prices", state)
    counts[i] = #view.rows
    for _, row in ipairs(view.rows) do
        local t = trendOf(row.key)
        local liters = FOStorage.getTotals()[row.key] or 0
        if (i == 2 and liters <= 0) or (i == 3 and not (t ~= nil and t > 0.005)) or (i == 4 and not (t ~= nil and t < -0.005)) then okRows = false end
    end
    view.tabAction.run(c)
end
local rising, falling, all, above, stockN = 0, 0, 0, 0, 0
for ft, good in pairs(FOMarket.getGoods()) do
    all = all + 1
    local t = trendOf(ft)
    if t ~= nil and t > 0.005 then rising = rising + 1 elseif t ~= nil and t < -0.005 then falling = falling + 1 end
    if good.best / FOMarket.getBasePrice(ft) - 1 > 0.02 then above = above + 1 end
    if (FOStorage.getTotals()[ft] or 0) > 0 then stockN = stockN + 1 end
end
ok("MKT-003 Extra 2 filters all, in stock, rising (over +0.5 %), falling (under -0.5 %)", okRows and counts[1] == all
   and counts[2] == stockN and counts[3] == rising and counts[4] == falling and state.filter == 1 and rising > 0 and falling > 0,
   table.concat(counts, ","))
local k = S.build("prices").kpis
ok("MKT-004 the tiles: goods and selling points, rising, falling, above base (over 2 %), special demands running",
   k[1].value == tostring(all) and k[1].sub == T("mkt_kpiGoodsSub", 6) and k[2].value == tostring(rising) and k[3].value == tostring(falling)
   and k[4].value == tostring(above) and k[5].value == "1", k[4].value)
-- near the limits: +1 % and -1 % over 6 days count, +0.4 % and -0.4 % don't
local function flat(name, change)
    local l = {}
    for i = 1, 7 do l[i] = {day = now.monotonicDay - 8 + i, period = now.period, price = i == 7 and 0.2 * (1 + change) or 0.2} end
    S.set(FOHistory.prices, name, l)
end
flat("SUGARBEET", 0.01)
flat("CANOLA", 0.004)
flat("SOYBEAN", -0.01)
flat("BARLEY", -0.004)
local function keys(filter)
    local set = {}
    for _, row in ipairs(S.build("prices", {filter = filter}).rows) do set[row.key] = true end
    return set
end
local up, down = keys(3), keys(4)
ok("MKT-003 rising starts above +0.5 %, falling below -0.5 %", up[S.ft("SUGARBEET")] and not up[S.ft("CANOLA")]
   and down[S.ft("SOYBEAN")] and not down[S.ft("BARLEY")] and not up[S.ft("SOYBEAN")] and not down[S.ft("SUGARBEET")])
""")

spec_mkt(r"""
S.addStations(3)
local wheat = S.ft("WHEAT")
local view = S.build("prices")
local good = FOMarket.getGoods()[wheat]
local d = view.detail({key = wheat})
local offers = {}
for i = 2, 5 do offers[#offers + 1] = d.lines[i].label end
ok("MKT-005 up to 4 offers, best first, and the lowest", #good.offers == 5
   and table.concat(offers, ",") == "Grain Elevator,Harbour,Extra 3,Extra 2"
   and S.line(d, T("mkt_lowest", "Extra 1")).value == FarmOps.formatPrice(0.301), table.concat(offers, ","))
local base = FOMarket.getBasePrice(wheat)
local stats = FOMarket.getHistoryStats(wheat)
ok("MKT-005 the base price and the difference", S.line(d, T("mkt_basePrice")).value == FarmOps.formatPrice(base)
   and S.line(d, T("mkt_vsBase")).value == S.signed(good.best / base - 1))
ok("MKT-005 the trend and the recorded range", S.line(d, T("mkt_trend", 6)).value == S.signed(FOHistory.getTrend(wheat, 6))
   and S.line(d, T("mkt_recordedRange", stats.n)).value == FarmOps.formatPrice(stats.min) .. "  –  " .. FarmOps.formatPrice(stats.max))
local liters = FOStorage.getTotals()[wheat]
ok("MKT-005 the stock value and the running demands", S.line(d, T("mkt_inStock")).value == FarmOps.formatVolumeShort(liters) .. "  ·  "
   .. FarmOps.formatMoney(liters * good.best) and S.line(d, T("mkt_demandAt", "Grain Elevator")).value == "+20 %")
local now = FarmOps.now()
local factors = g_fillTypeManager:getFillTypeByIndex(wheat).economy.factors
local bestMonth = 1
for p = 1, 12 do if factors[p] > factors[bestMonth] then bestMonth = p end end
local bars = d.chart ~= nil and d.chart.bars or {}
ok("MKT-005 the game's seasonal price curve with this month and the best month marked", #bars == 12
   and bars[now.period].color == "accent" and bars[bestMonth].color == "good" and S.near(bars[bestMonth].value, factors[bestMonth] * base * 1000, 1e-6))
""")

# ---------------------------------------------------------------------------------------------------------------------
# Deals
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local goods = FOMarket.getGoods()
local totals = FOStorage.getTotals()
local held, total, base, noBuyer, top, topTitle, demand = 0, 0, 0, 0, 0, nil, 0
for ft, liters in pairs(totals) do
    if liters >= 1 then
        held = held + 1
        local g = goods[ft]
        if g == nil then noBuyer = noBuyer + 1 else
            total = total + liters * g.best
            base = base + liters * (g.base > 0 and g.base or g.best)
            if liters * g.best > top then top, topTitle = liters * g.best, g.title end
        end
    end
end
local wheat, hay = S.ft("WHEAT"), S.ft("HAY")
demand = totals[wheat] * goods[wheat].best
local view = S.build("deals")
local rows, n = S.rows(view)
local w = rows[wheat]
local px, pz = FarmOps.getPlayerPosition()
local ge = S.station("Grain Elevator").owningPlaceable.rootNode
ok("MKT-020 every good the farm holds: amount, best price, value, share, best selling point, distance", n == held
   and w.cells.amount == FarmOps.formatVolumeShort(totals[wheat]) and w.cells.price == FarmOps.formatPrice(goods[wheat].best)
   and w.cells.value.text == FarmOps.formatMoney(demand) and w.cells.share.text == FarmOps.formatPercent(demand / total)
   and w.cells.station == "Grain Elevator" and w.cells.distance == FarmOps.formatDistance(FarmOps.distance(px, pz, ge.x, ge.z)), n)
local h = rows[hay]
ok("MKT-021 a good nobody buys: no buyer, dimmed", h ~= nil and h.dim == true and h.cells.value.text == T("mkt_noBuyerShort")
   and S.text(h.cells.price) == "-")
local k = view.kpis
ok("MKT-021 and it adds no value", k[1].value == FarmOps.formatMoney(total, true))
ok("MKT-022 the tiles: stock value, goods held and without buyer, the top good", k[2].value == tostring(held)
   and k[2].sub == T("mkt_kpiNoBuyer", noBuyer) and k[3].value == FarmOps.formatMoney(top, true) and k[3].sub == topTitle)
ok("MKT-022 the gain against base prices and the value under a running demand", k[4].value == FarmOps.formatSignedMoney(total - base)
   and k[5].value == FarmOps.formatMoney(demand, true), k[4].value)
S.addStations(10)
view = S.build("deals")
local d = view.detail({key = wheat})
local g = FOMarket.getGoods()[wheat]
local points = 0
for _, line in ipairs(d.lines) do if line.bar ~= nil then points = points + 1 end end
ok("MKT-023 the card lists up to 9 selling points with value, price and distance", #g.offers == 12 and points == 9
   and d.lines[2].value == FarmOps.formatMoney(totals[wheat] * g.best) .. "  ·  " .. FarmOps.formatPrice(g.best) .. "  ·  "
   .. FarmOps.formatDistance(FarmOps.distance(px, pz, ge.x, ge.z)), points)
ok("MKT-023 the value at base price and the gain of the best over the worst point",
   S.line(d, T("mkt_atBase")).value == FarmOps.formatMoney(totals[wheat] * g.base)
   and S.line(d, T("mkt_bestVsWorst")).value == FarmOps.formatSignedMoney(totals[wheat] * (g.best - g.low)))
""")

# ---------------------------------------------------------------------------------------------------------------------
# Sell advisor
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local now = FarmOps.now()
local function expect(name, normal)
    local f = g_fillTypeManager:getFillTypeByIndex(S.ft(name)).economy.factors
    local bestP, bestF, wait = now.period, f[now.period], 0
    for i = 1, 11 do
        local p = (now.period - 1 + i) % 12 + 1
        if f[p] > bestF + 0.0001 then bestP, bestF, wait = p, f[p], i end
    end
    return bestP, wait, normal * bestF / f[now.period]
end
local corn = S.ft("MAIZE")
local good = FOMarket.getGoods()[corn]
local a = FOMarket.getAdvice(corn, 1000)
local p, wait, expected = expect("MAIZE", good.best)
ok("MKT-041 the best month of the next 11 by the game's seasonal factor", a.bestPeriod == p and a.wait == wait and wait > 0, a.bestPeriod)
ok("MKT-041 expected price and the gain from waiting", S.near(a.expected, expected) and S.near(a.gain, 1000 * (expected - good.best), 1e-6), a.gain)
ok("MKT-045 waiting pays when the best month is 5 % or more above today: wait", a.advice == "wait")
local wheat = S.ft("WHEAT")
local w = FOMarket.getAdvice(wheat, 1000)
local normal = math.max(S.station("Grain Elevator").priceList[wheat] / 1.2, S.station("Harbour").priceList[wheat])
local _, _, wexp = expect("WHEAT", normal)
ok("MKT-042 while a special demand runs the curve applies to the normal price", S.near(w.normal, normal) and S.near(w.expected, wexp)
   and w.demand ~= nil, w.normal)
ok("MKT-043 a running demand does not win when waiting for the best month pays", w.advice == "wait", w.advice)
-- sugar beet: 3 % more later
local beet = S.ft("SUGARBEET")
ok("MKT-047 between 2 and 5 %: hold", FOMarket.getAdvice(beet, 1000).advice == "hold")
local running = S.demand("WHEAT")
S.set(running, "fillTypeIndex", beet)
FOData.invalidate()
ok("MKT-043 a running demand gives sell at the demand", FOMarket.getAdvice(beet, 1000).advice == "demand")
S.restore()
local planned = S.demand("CANOLA")
S.set(planned, "fillTypeIndex", beet)
FOData.invalidate()
local adv = FOMarket.getAdvice(beet, 1000)
ok("MKT-044 a planned demand within 48 hours with +5 % or more: wait for the demand", adv.advice == "waitDemand"
   and adv.planned.startsIn <= 48, adv.advice)
local start = planned.demandStart
S.set(planned, "demandStart", {day = FarmOps.now().monotonicDay + 2, hour = 10})
FOData.invalidate()
ok("MKT-044 not when it starts later than 48 hours", FOMarket.getAdvice(beet, 1000).advice == "hold")
S.set(planned, "demandStart", start)
S.set(planned, "demandMultiplier", 1.04)
FOData.invalidate()
ok("MKT-044 not under +5 %", FOMarket.getAdvice(beet, 1000).advice == "hold")
S.restore()
-- curves of soybeans: the best month now, under 2 %, just under / over 5 %
local soy = S.ft("SOYBEAN")
ok("MKT-047 the best month now: sell", FOMarket.getAdvice(soy, 1000).advice == "sell" and FOMarket.getAdvice(soy, 1000).wait == 0)
local economy = g_fillTypeManager:getFillTypeByIndex(soy).economy
local function curve(later)
    local f = {}
    for i = 1, 12 do f[i] = 1 end
    f[now.period % 12 + 1] = later
    S.set(economy, "factors", f)
    FOData.invalidate()
    return FOMarket.getAdvice(soy, 1000).advice
end
ok("MKT-047 a gain under 2 %: sell", curve(1.019) == "sell")
ok("MKT-047 2 % up to 5 %: hold", curve(1.021) == "hold" and curve(1.049) == "hold")
ok("MKT-045 5 % or more: wait", curve(1.051) == "wait")
S.restore()
ok("MKT-047 no seasonal curve: flat", FOMarket.getSeason(S.ft("SILAGE")) == nil and FOMarket.getAdvice(S.ft("SILAGE"), 1000).advice == "flat")
ok("MKT-047 a good nobody buys: no buyer", FOMarket.getAdvice(S.ft("HAY"), 1000).advice == "nobuyer")
-- the price is at its recorded peak
local function history(prices)
    local list = {}
    for i, price in ipairs(prices) do list[i] = {day = now.monotonicDay - #prices - 1 + i, period = now.period, price = price} end
    S.set(FOHistory.prices, "SUGARBEET", list)
    FOData.invalidate()
    return FOMarket.getAdvice(beet, 1000).advice
end
ok("MKT-046 peak: today's best price is the highest of 5 or more recorded days that moved 3 % or more",
   history({0.110, 0.115, 0.120, 0.118, 0.125}) == "peak")
ok("MKT-046 not with fewer than 5 days", history({0.110, 0.115, 0.120, 0.125}) == "hold")
ok("MKT-046 not when the prices moved under 3 %", history({0.128, 0.129, 0.130, 0.129, 0.130}) == "hold")
ok("MKT-046 not below the recorded best", history({0.110, 0.115, 0.140, 0.118, 0.125}) == "hold")
""")

spec_mkt(r"""
local view = S.build("advisor")
local keys = {}
for _, c in ipairs(view.columns) do keys[#keys + 1] = c.key end
local rows, n = S.rows(view)
local held = 0
for _, liters in pairs(FOStorage.getTotals()) do if liters >= 1 then held = held + 1 end end
local corn = S.ft("MAIZE")
local a = FOMarket.getAdvice(corn, FOStorage.getTotals()[corn])
local m = rows[corn]
ok("MKT-040 every good the farm holds: amount, best price, where, value, best month, gain and advice", n == held
   and table.concat(keys, ",") == "good,amount,price,station,value,month,gain,advice")
ok("MKT-040 the cells of a good", m.cells.price.text == FarmOps.formatPrice(a.best) and m.cells.value == FarmOps.formatMoney(a.value)
   and m.cells.month.text == FarmOps.periodName(a.bestPeriod, true) .. "  " .. S.signed(a.factorBest / a.factorNow - 1, 0)
   and m.cells.gain.text == FarmOps.formatSignedMoney(a.gain) and m.cells.advice.text == T("mkt_adv_wait"), m.cells.month.text)
local value, sellN, sellV, waitN, waitG, bestWait, noBuyer = 0, 0, 0, 0, 0, nil, 0
for _, x in ipairs(FOMarket.getAdvisor()) do
    if x.good ~= nil then value = value + x.value else noBuyer = noBuyer + 1 end
    if x.advice == "demand" or x.advice == "peak" or x.advice == "sell" then sellN = sellN + 1; sellV = sellV + x.value
    elseif x.advice == "wait" then
        waitN = waitN + 1; waitG = waitG + math.max(x.gain, 0)
        if bestWait == nil or x.gain > bestWait.gain then bestWait = x end
    end
end
local k = view.kpis
ok("MKT-048 the tiles: stock value, goods to sell now, goods to wait for and their gain, best gain, no buyer",
   k[1].value == FarmOps.formatMoney(value, true) and k[2].value == tostring(sellN) and k[2].sub == T("mkt_kpiAdvSellSub", FarmOps.formatMoney(sellV, true))
   and k[3].value == tostring(waitN) and k[3].sub == T("mkt_kpiAdvWaitSub", FarmOps.formatSignedMoney(waitG))
   and k[4].value == FarmOps.formatSignedMoney(bestWait.gain) and k[5].value == tostring(noBuyer) and sellN > 0 and noBuyer > 0, k[2].value)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Selling points
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local view = S.build("stations")
local rows, n = S.rows(view)
local goods = FOMarket.getGoods()
local totals = FOStorage.getTotals()
local px, pz = FarmOps.getPlayerPosition()
local bad = {}
for _, st in ipairs(S.usable()) do
    local key = st.owningPlaceable.uniqueId
    local r = rows[key]
    local value, bestFor, count = 0, {}, 0
    for ft, price in pairs(st.priceList) do
        count = count + 1
        value = value + (totals[ft] or 0) * price
        if goods[ft].bestInfo.station == st then bestFor[#bestFor + 1] = goods[ft].title end
    end
    table.sort(bestFor)
    local shown = {}
    for i = 1, math.min(2, #bestFor) do shown[i] = bestFor[i] end
    if #bestFor > 2 then shown[#shown + 1] = "+" .. (#bestFor - 2) end
    local x = st.owningPlaceable.rootNode
    if r == nil or r.cells.goods ~= tostring(count) or S.text(r.cells.best) ~= (#shown > 0 and table.concat(shown, ", ") or "-")
        or r.cells.distance ~= FarmOps.formatDistance(FarmOps.distance(px, pz, x.x, x.z))
        or S.text(r.cells.value) ~= (value > 0 and FarmOps.formatMoney(value) or "-") then
        bad[#bad + 1] = st.stationName
    end
end
ok("MKT-060 every selling point: goods it takes, goods it pays most for, distance, the stock's value there", n == 6 and #bad == 0,
   table.concat(bad, ","))
ok("MKT-060 nearest first", view.sort.key == "distance" and not view.sort.desc)
-- an own selling point that takes 14 goods
local names = {"BARLEY", "CANOLA", "MAIZE", "SOYBEAN", "SUGARBEET", "MILK", "EGG", "WOOL", "FLOUR", "BREAD", "SUGAR", "SILAGE", "MANURE"}
S.addStations(1, names)
local system = g_currentMission.storageSystem
local extra = system.unloadingStations[#system.unloadingStations]
extra.owningPlaceable.ownerFarmId = 1
FOData.invalidate()
view = S.build("stations")
local d = view.detail({key = "extraStation1"})
local priced = 0
for _, line in ipairs(d.lines) do if line.bar ~= nil then priced = priced + 1 end end
ok("MKT-061 the card lists up to 12 goods with price and stock value", priced == 12 and d.lines[13] ~= nil
   and d.lines[13].label == T("mkt_moreGoods", 2), priced)
ok("MKT-061 the farm's own selling points are marked", d.badge ~= nil and d.badge.text == T("mkt_own")
   and view.detail({key = S.station("Harbour").owningPlaceable.uniqueId}).badge == nil)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Price history
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local wheat = S.ft("WHEAT")
local now = FarmOps.now()
local list = {}
for i = 1, 10 do list[i] = {day = FOHistory.prices.WHEAT[1].day - 11 + i, period = 1, price = 0.40} end
for _, e in ipairs(FOHistory.prices.WHEAT) do list[#list + 1] = e end
S.set(FOHistory.prices, "WHEAT", list)
local past = {}
for _, e in ipairs(list) do if e.day < now.monotonicDay then past[#past + 1] = e end end
local view = S.build("history", {fillType = wheat})
local bars = view.chart.bars
local good = FOMarket.getGoods()[wheat]
local same = #bars == 24
for i = 1, 23 do if not S.near(bars[i].value, past[#past - 23 + i].price * 1000, 1e-6) then same = false end end
ok("MKT-080 the best price per recorded day (the last 23) and today", #past > 23 and same and bars[24].label == T("mkt_today")
   and S.near(bars[24].value, good.best * 1000, 1e-6), #bars)
local min, max, sum = good.best, good.best, good.best
for i = #past - 22, #past do
    min = math.min(min, past[i].price); max = math.max(max, past[i].price); sum = sum + past[i].price
end
local k = view.kpis
ok("MKT-082 the tiles: today's best, highest, lowest and average of the recorded days and today, the 6-day trend",
   k[1].value == FarmOps.formatPrice(good.best) and k[2].value == FarmOps.formatPrice(max) and k[3].value == FarmOps.formatPrice(min)
   and k[4].value == FarmOps.formatPrice(sum / 24) and k[5].value == S.signed(FOHistory.getTrend(wheat, 6)), k[4].value)
S.restore()
-- the goods Extra 2 steps through
local goods = FOMarket.getGoods()
local held = {}
for ft, liters in pairs(FOStorage.getTotals()) do
    if goods[ft] ~= nil and liters > 0 then held[#held + 1] = {ft = ft, v = liters * goods[ft].best} end
end
table.sort(held, function(a, b) return a.v > b.v end)
local state = {}
local seq = {}
for i = 1, 13 do
    local v, c = S.build("history", state)
    seq[#seq + 1] = state.fillType
    v.tabAction.run(c)
end
local order = true
for i = 1, 12 do if seq[i] ~= held[i].ft then order = false end end
ok("MKT-081 Extra 2 steps through the goods the farm holds, most valuable first, 12 at most", #held > 12 and order and seq[13] == held[1].ft,
   #held)
local v = S.build("history", {selectedKey = S.ft("SUGAR")})
ok("MKT-081 a link from another tab picks its good", v.chart.title == T("mkt_historyTitle", goods[S.ft("SUGAR")].title), v.chart.title)
S.stock({})
local bestPaid, bestFt = 0, nil
for ft, g in pairs(FOMarket.getGoods()) do if g.best > bestPaid then bestPaid, bestFt = g.best, ft end end
local s2 = {}
S.build("history", s2)
ok("MKT-081 without stock: the best paid goods", s2.fillType == bestFt, s2.fillType)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Comparison
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local goods = FOMarket.getGoods()
local view = S.build("comparison")
local keys = {}
for _, c in ipairs(view.columns) do keys[#keys + 1] = c.key end
local held = 0
for ft, liters in pairs(FOStorage.getTotals()) do if goods[ft] ~= nil and liters > 0 then held = held + 1 end end
local wheat = S.ft("WHEAT")
local series = FOMarket.getSeries(wheat)
local w = S.rows(view)[wheat]
local strip = w.cells.strip
ok("MKT-100 the goods side by side: best price, 7 days, since the first record, range, against the average, a 12-cell strip",
   table.concat(keys, ",") == "good,price,change7,changeAll,range,avg,strip" and #view.rows == held
   and w.cells.change7.text == S.signed(series.change7) and w.cells.changeAll.text == S.signed(series.changeAll)
   and w.cells.range.text == FarmOps.formatPercent(series.position) and w.cells.avg.text == S.signed(series.now / series.avg - 1))
ok("MKT-100 the strip has 12 cells, today last", strip[12] ~= nil and strip[12].alpha == 1 and strip[11].alpha == 0.75 and strip[1] ~= nil)
-- many goods: 30 at most
S.addStations(1)
local system = g_currentMission.storageSystem
local all = system.unloadingStations[#system.unloadingStations]
local kinds = 0
for _, f in ipairs(g_fillTypeManager:getFillTypes()) do
    all.acceptedFillTypes[f.index] = true
    all.priceList[f.index] = all.priceList[f.index] or 0.2
    kinds = kinds + 1
end
-- (no crops known: every good is an "other good")
S.set(FOCrops, "getAll", function() return {} end)
FOData.invalidate()
local other = S.build("comparison", {group = 3})
local sold = 0
for _ in pairs(FOMarket.getGoods()) do sold = sold + 1 end
ok("MKT-100 up to 30 goods", sold > 30 and #other.rows == 30, sold .. " " .. #other.rows)
S.restore()
-- groups
local state = {}
local subs = {}
for i = 1, 4 do
    local v, c = S.build("comparison", state)
    subs[#subs + 1] = v.kpis[1].sub
    v.tabAction.run(c)
end
local crops = {}
for _, crop in ipairs(FOCrops.getAll()) do if crop.fillTypeIndex ~= nil then crops[crop.fillTypeIndex] = true end end
local cv = S.build("comparison", {group = 2})
local cropsOk = #cv.rows > 0
for _, row in ipairs(cv.rows) do if not crops[row.key] then cropsOk = false end end
local ov = S.build("comparison", {group = 3})
for _, row in ipairs(ov.rows) do if crops[row.key] then cropsOk = false end end
local mv = S.build("comparison", {group = 4})
local biggest, bigFt = -1, nil
for ft in pairs(goods) do
    local s = FOMarket.getSeries(ft)
    if s ~= nil and s.changeAll ~= nil and math.abs(s.changeAll) > biggest then biggest, bigFt = math.abs(s.changeAll), ft end
end
ok("MKT-101 Extra 2 picks in stock (default), crops, other goods, biggest movers", subs[1] == T("mkt_cmp_group_stock")
   and subs[2] == T("mkt_cmp_group_crops") and subs[3] == T("mkt_cmp_group_other") and subs[4] == T("mkt_cmp_group_movers") and state.group == 1)
ok("MKT-101 crops and other goods", cropsOk and #ov.rows > 0)
ok("MKT-101 biggest movers: the largest change since the first record", mv.rows[1] ~= nil and mv.rows[1].key == bigFt, mv.rows[1] and mv.rows[1].key)
local riser, faller, peaks, days = nil, nil, 0, 0
for _, row in ipairs(view.rows) do
    local s = FOMarket.getSeries(row.key)
    days = math.max(days, s.n)
    if s.changeAll ~= nil and s.changeAll > 0.0005 and (riser == nil or s.changeAll > riser.c) then riser = {c = s.changeAll, t = goods[row.key].title} end
    if s.changeAll ~= nil and s.changeAll < -0.0005 and (faller == nil or s.changeAll < faller.c) then faller = {c = s.changeAll, t = goods[row.key].title} end
    if s.position ~= nil and s.position >= 0.999 then peaks = peaks + 1 end
end
local k = view.kpis
ok("MKT-102 the tiles: goods, top riser, top faller, goods at their recorded peak, days recorded", k[1].value == tostring(held)
   and riser ~= nil and k[2].value == S.signed(riser.c) and k[2].sub == riser.t and faller ~= nil and k[3].sub == faller.t
   and k[4].value == tostring(peaks) and k[5].value == tostring(days) and peaks > 0, k[4].value)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Special demands
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local view = S.build("demands")
local keys = {}
for _, c in ipairs(view.columns) do keys[#keys + 1] = c.key end
local rows, n = S.rows(view)
local list = FOMarket.getDemands()
local totals = FOStorage.getTotals()
local wheat = FOMarket.getDemands()[1]
local r = rows[wheat.key]
ok("MKT-120 the running and planned special demands (not the ended or invalid ones)", n == 3 and list[1].running and not list[2].running
   and not list[3].running and list[2].fillTypeIndex == S.ft("CANOLA"), n)
ok("MKT-120 good, selling point, price factor, state, start, end and stock",
   table.concat(keys, ",") == "good,station,factor,state,start,ends,stock" and r.cells.station == "Grain Elevator"
   and r.cells.factor.text == "+20 %" and r.cells.state.text == T("mkt_running") and r.cells.start == T("mkt_started")
   and r.cells.stock.text == FarmOps.formatVolumeShort(totals[S.ft("WHEAT")]))
ok("MKT-120 running ones first", view.sort.key == "state" and r.sort.state == 0 and rows[list[2].key].sort.state == 1)
local env = g_currentMission.environment
local nowH = env.currentMonotonicDay * 24 + env.dayTime / 3600000
local d = S.demand("WHEAT")
ok("MKT-121 a running demand ends at its start plus its duration", S.near(wheat.endsIn, d.demandStart.day * 24 + d.demandStart.hour + 18 - nowH, 1e-6))
S.set(d, "demandStart", {day = env.currentMonotonicDay - 2, hour = 5})
FOData.invalidate()
ok("MKT-121 once that is past, the duration is taken as what is left (an estimate)", S.near(FOMarket.getDemands()[1].endsIn, 18, 1e-6))
S.restore()
local k = view.kpis
local planned = list[2]
local value = totals[S.ft("WHEAT")] * wheat.price
ok("MKT-122 the tiles: running, planned with the next start, best factor, stock value under a running demand", k[1].value == "1"
   and k[2].value == "2" and string.find(k[2].sub, planned.title, 1, true) ~= nil and k[3].value == "+30 %" and k[3].sub == planned.title
   and k[4].value == FarmOps.formatMoney(value, true), k[2].sub)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Alerts
# ---------------------------------------------------------------------------------------------------------------------

spec_mkt(r"""
local function alerts()
    FOData.invalidate()
    local list = {}
    for _, a in ipairs(FOData.getAlerts()) do if a.category == "market" then list[#list + 1] = a end end
    return list
end
local function byPrefix(list, prefix)
    local out = {}
    for _, a in ipairs(list) do if string.sub(a.key, 1, #prefix) == prefix then out[#out + 1] = a end end
    return out
end
local wheatDemand = FOMarket.getDemands()[1]
local list = alerts()
local dem = byPrefix(list, "mkt_demand_")
ok("MKT-140 a running demand for a good the farm holds raises an alert that opens Market > Special demands", #dem == 1
   and dem[1].key == "mkt_demand_" .. wheatDemand.key and dem[1].tab == "demands" and dem[1].rowKey == wheatDemand.key and dem[1].module == "market")
local peaks = byPrefix(list, "mkt_peak_")
local wheatPeak = false
for _, a in ipairs(peaks) do if a.key == "mkt_peak_WHEAT" then wheatPeak = true end end
local stats = FOMarket.getHistoryStats(S.ft("WHEAT"))
ok("MKT-141 no peak alert for a good with a demand alert", not wheatPeak and FOMarket.getGoods()[S.ft("WHEAT")].best >= stats.max)
ok("MKT-141 a held good at its best recorded price raises a peak alert that opens Market > Deals", #peaks >= 1 and peaks[1].tab == "deals"
   and peaks[1].key == "mkt_peak_BARLEY" and peaks[1].rowKey == S.ft("BARLEY"))
-- three running demands: two alerts, the most valuable first
S.set(S.demand("CANOLA"), "isRunning", true)
S.set(S.demand("MILK"), "isRunning", true)
dem = byPrefix(alerts(), "mkt_demand_")
local values = {}
for _, d in ipairs(FOMarket.getDemands()) do values[d.key] = (FOStorage.getTotals()[d.fillTypeIndex] or 0) * d.price end
ok("MKT-140 two at most, most valuable first", #dem == 2 and values[string.sub(dem[1].key, 12)] >= values[string.sub(dem[2].key, 12)], #dem)
S.restore()
-- worth less than 2,000
local totals = {}
for ft, l in pairs(FOStorage.getTotals()) do totals[ft] = l end
totals[S.ft("WHEAT")] = 1999 / FOMarket.getDemands()[1].price
S.stock(totals)
ok("MKT-140 stock worth under 2,000 raises none", #byPrefix(alerts(), "mkt_demand_") == 0)
S.restore()
-- peaks: 5 days, 3 %, 2 at most
local now = FarmOps.now()
local function history(name, prices)
    local l = {}
    for i, price in ipairs(prices) do l[i] = {day = now.monotonicDay - #prices - 1 + i, period = now.period, price = price} end
    S.set(FOHistory.prices, name, l)
end
history("CANOLA", {0.80, 0.82, 0.84, 0.83, 0.85})
history("MAIZE", {0.38, 0.39, 0.40, 0.39, 0.41})
history("SOYBEAN", {0.76, 0.78, 0.80, 0.79, 0.81})
peaks = byPrefix(alerts(), "mkt_peak_")
local v = {}
for _, a in ipairs(peaks) do
    local ft = S.ft(string.sub(a.key, 10))
    v[#v + 1] = FOStorage.getTotals()[ft] * FOMarket.getGoods()[ft].best
end
ok("MKT-141 two peak alerts at most, most valuable first", #peaks == 2 and v[1] >= v[2], #peaks)
S.restore()
history("BARLEY", {0.37, 0.38, 0.39, 0.40})
ok("MKT-141 not with fewer than 5 recorded days", #byPrefix(alerts(), "mkt_peak_") == 0)
S.restore()
history("BARLEY", {0.395, 0.397, 0.400, 0.398, 0.399})
ok("MKT-141 not when the prices moved under 3 %", #byPrefix(alerts(), "mkt_peak_") == 0)
S.restore()
local alert = alerts()[1]
local function pops(value)
    local before = #notifications
    S.set(FarmOps.settings, "notifyMarket", value)
    FONotify.push(alert, false)
    table.remove(FONotify.list, 1)
    local n = #notifications - before
    while #notifications > before do table.remove(notifications) end
    return n
end
ok("MKT-142 market alerts pop up only with notifyMarket on", alert ~= nil and pops(false) == 0 and pops(true) == 1)
""")
