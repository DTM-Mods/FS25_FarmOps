# Storage module (docs/specs/storage.md, STOR-003 to STOR-100): what FOStorage reads from the fake savegame
# (tests/fake/storage.lua, tests/fake/production.lua, tests/fake/animals.lua) and what the seven tabs, their cards,
# tiles and alerts make of it. Runs inside tests/test_offline.py with its globals (lua, check, ...). Every change to the
# fakes is undone before the next check.

lua.execute("""
SPST = {}
function SPST.view(moduleId, tabId)
    FOData.invalidate()
    FOScreen.open(moduleId, tabId)
    return FOScreen.instance.view
end
function SPST.row(view, key)
    for _, row in ipairs(view.rows or {}) do
        if row.key == key then return row end
    end
end
function SPST.detail(view, key)
    return view.detail(SPST.row(view, key), FOScreen.instance.ctx)
end
-- runs a card's action and returns where the window went
function SPST.run(action, row)
    local s = FOScreen.instance
    local ok, again = action.run(row, s.ctx)
    local state = s:getTabState(s.module, s.tab)
    return s.module.id .. "/" .. s.tab.id .. "/" .. tostring(state.selectedKey), again
end
function SPST.extra2()
    FOScreen.instance:onClickExtra2()
    return FOScreen.instance.view
end
function SPST.color(c)
    if type(c) == "table" then
        local p = {}
        for i = 1, 4 do p[i] = c[i] ~= nil and string.format("%.3f", c[i]) or "" end
        return table.concat(p, ",")
    end
    return tostring(c)
end
function SPST.placeable(uid)
    for _, p in ipairs(g_currentMission.placeableSystem.placeables) do
        if p.uniqueId == uid then return p end
    end
end
function SPST.ft(name) return g_fillTypeManager:getFillTypeIndexByName(name) end
function SPST.storage(levels, capacities, capacity, owner)
    local s = {fillLevels = {}, capacities = {}, capacity = capacity, ownerFarmId = owner}
    for name, level in pairs(levels) do s.fillLevels[SPST.ft(name)] = level end
    for name, cap in pairs(capacities or {}) do s.capacities[SPST.ft(name)] = cap end
    function s:getFillLevel(i) return self.fillLevels[i] or 0 end
    function s:getFillLevels() return self.fillLevels end
    function s:getCapacity(i) return self.capacities[i] or self.capacity end
    function s:getOwnerFarmId() return self.ownerFarmId end
    return s
end
-- a placeable added for one check (SPST.removeAdded() takes them away again)
SPST.added = {}
function SPST.addPlaceable(uid, name, owner)
    local p = {uniqueId = uid, name = name, ownerFarmId = owner, rootNode = {x = 0, z = 0}, configFileName = "x/" .. uid .. ".xml"}
    function p:getName() return self.name end
    function p:getOwnerFarmId() return self.ownerFarmId end
    function p:getUniqueId() return self.uniqueId end
    table.insert(g_currentMission.placeableSystem.placeables, p)
    SPST.added[p] = true
    return p
end
function SPST.removeAdded()
    local list = g_currentMission.placeableSystem.placeables
    for i = #list, 1, -1 do
        if SPST.added[list[i]] then table.remove(list, i) end
    end
    SPST.added = {}
    FOData.invalidate()
end
function SPST.good(name)
    FOData.invalidate()
    return FOStorage.goodByKey(tostring(SPST.ft(name)))
end
""")

T = lambda key, *a: lua.eval("FarmOps.text")(key, *a)

# ---------------------------------------------------------------------------------------------------------------------
# STOR-003 / 004 / 005: what counts and what it is worth
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    FOData.invalidate()
    local data = FOStorage.collect()
    local kinds, names = {}, {}
    for _, l in ipairs(data.locations) do kinds[l.kind] = true names[l.name] = l end
    out.kinds = (kinds.silo and "silo," or "") .. (kinds.extension and "extension," or "") .. (kinds.production and "production," or "")
        .. (kinds.animals and "animals," or "") .. (kinds.shed and "shed" or "")
    out.bunkers = #data.bunkers
    out.farm2Silo = names[SPST.placeable("fake_silo_farm2"):getName()] ~= nil
    local village = names["Village Silo"]
    out.villageFert = village ~= nil and (village.goods[SPST.ft("FERTILIZER")] or 0) or -1
    out.villageLime = village ~= nil and (village.goods[SPST.ft("LIME")] or 0) or -1
    out.villageCap = village ~= nil and village.capacity or -1
    local egg = data.goodByKey[tostring(SPST.ft("EGG"))]
    out.eggPallets = egg ~= nil and egg.sources.pallets or 0
    local straw = data.goodByKey[tostring(SPST.ft("STRAW"))]
    out.strawBales = straw ~= nil and straw.sources.bales or 0
    local hay = data.goodByKey[tostring(SPST.ft("HAY"))]
    out.haySheds = hay ~= nil and hay.sources.sheds or 0
    out.seedsPallets = data.goodByKey[tostring(SPST.ft("SEEDS"))] ~= nil and data.goodByKey[tostring(SPST.ft("SEEDS"))].sources.pallets or 0
    out.wheat = data.totals[SPST.ft("WHEAT")]
    out.bread = data.totals[SPST.ft("BREAD")] or 0
    -- another farm's silo gets fuller: farm 1 holds the same
    local n = SPST.placeable("fake_silo_farm2").spec_silo.storages[1]
    n.fillLevels[SPST.ft("WHEAT")] = 150000
    FOData.invalidate()
    out.wheatAfterFarm2 = FOStorage.collect().totals[SPST.ft("WHEAT")]
    n.fillLevels[SPST.ft("WHEAT")] = 99999
    -- the same silo when it is farm 1's: it counts
    SPST.placeable("fake_silo_farm2").ownerFarmId = 1
    n.ownerFarmId = 1
    FOData.invalidate()
    out.wheatOwned = FOStorage.collect().totals[SPST.ft("WHEAT")]
    SPST.placeable("fake_silo_farm2").ownerFarmId = 2
    n.ownerFarmId = 2
    -- farm 2's own view of the shared village silo: its lime, not farm 1's fertilizer
    FOData.invalidate()
    local two = FOStorage.collect(2)
    local v2
    for _, l in ipairs(two.locations) do if l.name == "Village Silo" then v2 = l end end
    out.farm2Lime = v2 ~= nil and (v2.goods[SPST.ft("LIME")] or 0) or -1
    out.farm2Fert = v2 ~= nil and (v2.goods[SPST.ft("FERTILIZER")] or 0) or -1
    out.farm2Bread = two.totals[SPST.ft("BREAD")] or 0
    -- a factory and a multi bunker silo (no fake has them): both count
    local factory = SPST.addPlaceable("spst_factory", "Test Factory", 1)
    factory.spec_factory = {storage = SPST.storage({FLOUR = 700}, {FLOUR = 1000}, nil, 1)}
    local multi = SPST.addPlaceable("spst_multi", "Test Bunkers", 1)
    multi.spec_multiBunkerSilo = {bunkerSilos = {
        {state = BunkerSilo.STATE_FILL, fillLevel = 100, compactedPercent = 10, fermentingPercent = 0,
         inputFillType = SPST.ft("CHAFF"), outputFillType = SPST.ft("SILAGE")},
        {state = BunkerSilo.STATE_FILL, fillLevel = 200, compactedPercent = 10, fermentingPercent = 0,
         inputFillType = SPST.ft("CHAFF"), outputFillType = SPST.ft("SILAGE")}}}
    FOData.invalidate()
    local d = FOStorage.collect()
    local f = d.locationByKey["fspst_factory"]
    out.factory = f ~= nil and f.kind == "factory" and f.goods[SPST.ft("FLOUR")] == 700
    out.multi = d.bunkerByKey["bspst_multi_1"] ~= nil and d.bunkerByKey["bspst_multi_2"] ~= nil
    SPST.removeAdded()
    -- STOR-004: the shop's preview pallet and a bale kept hidden in a shed
    local wool = SPST.good("WOOL").liters
    local preview
    for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
        if v.propertyState == VehiclePropertyState.SHOP_CONFIG then preview = v end
    end
    preview.propertyState = VehiclePropertyState.OWNED
    out.woolPreview = wool
    out.woolOwned = SPST.good("WOOL").liters
    preview.propertyState = VehiclePropertyState.SHOP_CONFIG
    local hidden
    for item in pairs(g_currentMission.itemSystem.itemsToSave) do
        if item.needsSaving == false then hidden = item end
    end
    FOData.invalidate()
    out.silageBales = FOStorage.groupByKey("bale_" .. SPST.ft("SILAGE")).count
    hidden.needsSaving = true
    FOData.invalidate()
    out.silageBalesShown = FOStorage.groupByKey("bale_" .. SPST.ft("SILAGE")).count
    hidden.needsSaving = false
    -- a bale hidden by the engine (getVisibility) is skipped the same way
    local visible = getVisibility
    getVisibility = function(node) return node ~= SPST.firstBaleNode end
    for item in pairs(g_currentMission.itemSystem.itemsToSave) do
        if item.fillType == SPST.ft("HAY") then SPST.firstBaleNode = item.nodeId end
    end
    FOData.invalidate()
    out.hayBalesInvisible = FOStorage.groupByKey("bale_" .. SPST.ft("HAY")) == nil
    getVisibility = visible
    -- STOR-005: the Market's best price, else the game's price
    local best = FOMarket.getBestPrice
    FOMarket.getBestPrice = function(ft) if ft == SPST.ft("WHEAT") then return 2 end return nil end
    local g = SPST.good("WHEAT")
    out.marketValue = g.value
    out.marketPrice = g.price
    out.wheatLiters = g.liters
    local economy = g_currentMission.economyManager
    local gamePrice = economy ~= nil and economy.getPricePerLiter ~= nil and economy:getPricePerLiter(SPST.ft("WHEAT")) or nil
    if type(gamePrice) ~= "number" or gamePrice <= 0 then gamePrice = WHEAT.fillType.pricePerLiter end
    FOMarket.getBestPrice = function() return nil end
    g = SPST.good("WHEAT")
    out.gamePrice = g.price
    out.gameExpected = gamePrice
    out.gameValue = g.value
    FOMarket.getBestPrice = best
    FOData.invalidate()
    return out
end)()""")
check(out.kinds == "silo,extension,production,animals,shed" and out.bunkers == 3,
      "STOR-003 the stock counts silos, extensions, productions, animal buildings, sheds and bunker silos", f"{out.kinds} {out.bunkers}")
check(out.eggPallets == 2650 and out.seedsPallets == 1000 and out.strawBales == 16000 and out.haySheds == 48000,
      "STOR-003 loose pallets, big bags, bales and objects in sheds count",
      f"{out.eggPallets} {out.seedsPallets} {out.strawBales} {out.haySheds}")
check(not out.farm2Silo and out.villageFert == 3000 and out.villageLime == 0 and out.villageCap == 40000,
      "STOR-003 of a shared silo only the farm's own storage counts", f"{out.farm2Silo} {out.villageFert} {out.villageLime} {out.villageCap}")
check(out.wheatAfterFarm2 == out.wheat and out.wheatOwned == out.wheat + 99999,
      "STOR-003 nothing of another farm counts (its silo only once it is the farm's)",
      f"{out.wheat} {out.wheatAfterFarm2} {out.wheatOwned}")
check(out.farm2Lime == 9000 and out.farm2Fert == 0 and out.bread == 5600 and out.farm2Bread == 600,
      "STOR-003 another farm sees its own storage of the shared silo and its own pallets",
      f"{out.farm2Lime} {out.farm2Fert} {out.bread} {out.farm2Bread}")
check(out.factory and out.multi, "STOR-003 factories and every bunker of a multi bunker silo count", f"{out.factory} {out.multi}")
check(out.woolPreview == 5000 and out.woolOwned == 6000, "STOR-004 the shop's preview pallet is not counted",
      f"{out.woolPreview} {out.woolOwned}")
check(out.silageBales == 3 and out.silageBalesShown == 4 and out.hayBalesInvisible,
      "STOR-004 a bale kept inside a shed is not counted again as a loose bale",
      f"{out.silageBales} {out.silageBalesShown} {out.hayBalesInvisible}")
check(out.marketPrice == 2 and abs(out.marketValue - out.wheatLiters * 2) < 0.01,
      "STOR-005 a good's value is its amount x the Market's best price", f"{out.marketPrice} {out.marketValue}")
check(abs(out.gamePrice - out.gameExpected) < 1e-9 and abs(out.gameValue - out.wheatLiters * out.gameExpected) < 0.01,
      "STOR-005 without a Market price the game's price is used", f"{out.gamePrice} vs {out.gameExpected}")

# ---------------------------------------------------------------------------------------------------------------------
# Goods (STOR-010 to STOR-012)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local view = SPST.view("storage", "goods")
    local data = FOStorage.collect()
    out.rows = #view.rows
    out.goods = #data.goods
    out.sortKey = view.sort.key
    out.sortDesc = view.sort.desc == true
    local ordered = true
    for i = 2, #data.goods do
        if data.goods[i].value > data.goods[i - 1].value then ordered = false end
    end
    out.ordered = ordered and view.rows[1].key == data.goods[1].key
    local wheat = SPST.row(view, tostring(SPST.ft("WHEAT")))
    local g = FOStorage.goodByKey(tostring(SPST.ft("WHEAT")))
    out.wheatCells = wheat.cells.liters == FarmOps.formatVolumeShort(g.liters) and wheat.cells.value.text == FarmOps.formatMoney(g.value)
        and wheat.cells.price == FarmOps.formatMoney(g.price * 1000) and wheat.cells.places == "3"
    out.where = wheat.cells.where.text
    out.whereWant = FarmOps.text("store_src_silos") .. " " .. FarmOps.formatVolumeShort(g.sources.silos)
        .. "  ·  " .. FarmOps.text("store_src_productions") .. " " .. FarmOps.formatVolumeShort(g.sources.productions)
    local straw = SPST.row(view, tostring(SPST.ft("STRAW")))
    out.strawWhere = straw.cells.where.text
    -- tiles
    local total = 0
    for _, good in ipairs(data.goods) do total = total + good.value end
    out.k1 = view.kpis[1].value == FarmOps.formatMoney(total)
    out.k2 = view.kpis[2].value .. "|" .. view.kpis[2].sub
    out.k2want = tostring(#data.goods) .. "|" .. FarmOps.text("store_kpiGoodsSub", #data.locations + #data.bunkers)
    out.k3 = view.kpis[3].value .. "|" .. view.kpis[3].sub
    out.k3want = FarmOps.formatPercent(259200 / 400000) .. "|" .. FarmOps.text("store_kpiSilosSub", 5, FarmOps.formatVolumeShort(400000))
    out.k4 = view.kpis[4].value .. "|" .. view.kpis[4].sub
    out.k4want = "17|" .. FarmOps.text("store_kpiObjectsSub", 9, 8)
    out.k5 = view.kpis[5].value .. "|" .. view.kpis[5].sub
    out.k5want = "1|" .. FarmOps.text("store_kpiReadySub", 3)
    -- the card of wheat
    local d = SPST.detail(view, tostring(SPST.ft("WHEAT")))
    local labels = {}
    for _, line in ipairs(d.lines) do labels[#labels + 1] = line.label .. "=" .. tostring(line.value) end
    out.lines = table.concat(labels, ";")
    out.amount = FarmOps.text("store_amount") .. "=" .. FarmOps.formatVolume(g.liters)
    out.value = FarmOps.text("store_value") .. "=" .. FarmOps.formatMoney(g.value)
    out.price = FarmOps.text("store_price") .. "=" .. FarmOps.formatPrice(g.price)
    local station = FOMarket.getBestStation(g.fillTypeIndex)
    out.best = station ~= nil and (FarmOps.text("store_bestAt") .. "=" .. tostring(station.name)) or "none"
    local shares = 0
    for _, line in ipairs(d.lines) do
        if line.label == FarmOps.text("store_src_silos") and math.abs(line.bar - g.sources.silos / g.liters) < 1e-6 then shares = shares + 1 end
        if line.label == FarmOps.text("store_src_productions") and math.abs(line.bar - g.sources.productions / g.liters) < 1e-6 then shares = shares + 1 end
    end
    out.shares = shares
    out.notes = d.notes
    out.notesWant = g.where[1].name .. ": " .. FarmOps.formatVolume(g.where[1].liters)
    out.actions = #d.actions
    out.go1 = SPST.run(d.actions[1], wheat)
    out.go1want = "storage/" .. g.where[1].tab .. "/" .. g.where[1].key
    view = SPST.view("storage", "goods")
    out.goLast = SPST.run(d.actions[#d.actions], wheat)
    -- straw (bales): a button to Objects
    view = SPST.view("storage", "goods")
    local ds = SPST.detail(view, tostring(SPST.ft("STRAW")))
    out.strawActions = #ds.actions
    out.strawGo = SPST.run(ds.actions[2], SPST.row(view, tostring(SPST.ft("STRAW"))))
    -- a good in more than 4 places: 4 by name, then "N more"
    for i = 1, 4 do
        SPST.addPlaceable("spst_more" .. i, "More " .. i, 1).spec_silo = {storages = {SPST.storage({WHEAT = 1000 * i}, nil, 50000, 1)}}
    end
    view = SPST.view("storage", "goods")
    local dm = SPST.detail(view, tostring(SPST.ft("WHEAT")))
    local lines = {}
    for line in string.gmatch(dm.notes, "[^\\n]+") do lines[#lines + 1] = line end
    out.moreLines = #lines
    out.moreLast = lines[#lines]
    out.moreWant = FarmOps.text("store_morePlaces", 3)
    SPST.removeAdded()
    return out
end)()""")
check(out.rows == out.goods and out.goods == 24, "STOR-010 Goods has one row per fill type the farm holds", f"{out.rows} {out.goods}")
check(out.sortKey == "value" and out.sortDesc and out.ordered, "STOR-010 Goods: the most valuable first",
      f"{out.sortKey} {out.sortDesc} {out.ordered}")
check(out.wheatCells, "STOR-010 a good's row shows amount, value, price per 1000 l and places")
check(out.where == out.whereWant, "STOR-010 a good's row says where it is", f"{out.where!r} vs {out.whereWant!r}")
check(out.strawWhere.endswith(T("store_src_bales") + " " + lua.eval("FarmOps.formatVolumeShort(16000)")),
      "STOR-010 bales count as a place kind in Where", out.strawWhere)
check(out.k1, "STOR-011 the first tile is the total value of the goods")
check(out.k2 == out.k2want, "STOR-011 the goods tile counts goods and places", f"{out.k2} vs {out.k2want}")
check(out.k3 == out.k3want, "STOR-011 the silos tile shows the fill of all silos with their number and capacity", f"{out.k3} vs {out.k3want}")
check(out.k4 == out.k4want, "STOR-011 the objects tile counts pallets and bales", f"{out.k4} vs {out.k4want}")
check(out.k5 == out.k5want, "STOR-011 the last tile counts bunker silos ready to open", f"{out.k5} vs {out.k5want}")
lines = out.lines.split(";")
check(out.amount in lines and out.value in lines and out.price in lines and (out.best == "none" or out.best in lines),
      "STOR-012 the good's card shows amount, value, price and the best selling point", out.lines)
check(out.best != "none", "STOR-012 the fakes know a best selling point for wheat")
check(out.shares == 2, "STOR-012 the card shows the share in each kind of place", str(out.shares))
check(out.notes.split("\n")[0] == out.notesWant and len(out.notes.split("\n")) == 3, "STOR-012 the card names the places",
      out.notes)
check(out.moreLines == 5 and out.moreLast == out.moreWant, "STOR-012 up to 4 places by name, then N more",
      f"{out.moreLines} {out.moreLast!r}")
check(out.actions == 2 and out.go1 == out.go1want and out.goLast.startswith("market/prices"),
      "STOR-012 the card's buttons open the first place and Market > Prices", f"{out.actions} {out.go1} {out.goLast}")
check(out.strawActions == 3 and out.strawGo.startswith("storage/objects"),
      "STOR-012 a good with pallets or bales also has a button to Objects", f"{out.strawActions} {out.strawGo}")

# ---------------------------------------------------------------------------------------------------------------------
# Locations (STOR-020 to STOR-024)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local view = SPST.view("storage", "locations")
    -- back to the filter "all"
    for _ = 1, 5 do
        if FOScreen.instance:getTabState(FOScreen.instance.module, FOScreen.instance.tab).filter == 1 then break end
        view = SPST.extra2()
    end
    local data = FOStorage.collect()
    out.rows = #view.rows
    out.places = #data.locations + #data.bunkers
    local shed = SPST.row(view, "ofake_shed")
    out.shedFill = shed.cells.fill.text
    out.shedFillWant = FarmOps.text("store_objectsOf", 16, 250)
    out.shedFree = shed.cells.free
    local silo = SPST.row(view, "sfake_silo1")
    local l = FOStorage.locationByKey("sfake_silo1")
    out.siloFree = silo.cells.free == FarmOps.formatVolumeShort(l.capacity - l.used)
    out.siloTop = silo.cells.top
    out.siloTopWant = l.list[1].title .. " " .. FarmOps.formatVolumeShort(l.list[1].liters) .. ", " .. l.list[2].title .. " "
        .. FarmOps.formatVolumeShort(l.list[2].liters) .. ", " .. l.list[3].title .. " " .. FarmOps.formatVolumeShort(l.list[3].liters)
    out.siloValue = silo.cells.value == FarmOps.formatMoney(l.value)
    out.siloKind = silo.cells.kind.text == FarmOps.text("store_kind_silo")
    out.siloBar = math.abs(silo.cells.fill.value - l.fraction) < 1e-9
    local barn = SPST.row(view, "ahusbandry001")
    out.barnTop = barn.cells.top
    out.bunkerRow = SPST.row(view, "bfake_bunker1") ~= nil
    -- STOR-021: the sugar mill is 45 % full, but one good fills its own room
    local mill = FOStorage.locationByKey("pfake_sugarmill")
    local row = SPST.row(view, "pfake_sugarmill")
    out.millFraction = mill.fraction
    out.millFullest = mill.fullest
    out.millColor = SPST.color(row.cells.fill.color)
    out.red = SPST.color(FarmOps.levelColor(1, true))
    out.plain = SPST.color(FarmOps.levelColor(mill.fraction, true))
    local small = SPST.row(view, "sfake_silo2")
    out.smallColor = SPST.color(small.cells.fill.color)
    out.smallPlain = SPST.color(FarmOps.levelColor(FOStorage.locationByKey("sfake_silo2").fraction, true))
    -- STOR-023: tiles
    local allUsed, allCap, value = 0, 0, 0
    for _, loc in ipairs(data.locations) do
        value = value + loc.value
        if loc.unit == "l" then allUsed = allUsed + loc.used allCap = allCap + loc.capacity end
    end
    for _, b in ipairs(data.bunkers) do value = value + b.value end
    out.k1 = view.kpis[1].value .. "|" .. view.kpis[1].sub
    out.k1want = tostring(out.places) .. "|" .. FarmOps.text("store_kpiPlacesSub", 5)
    out.k2 = view.kpis[2].value == FarmOps.formatVolumeShort(allCap)
    out.k3 = view.kpis[3].value == FarmOps.formatPercent(allUsed / allCap)
    out.k4 = view.kpis[4].value
    out.k5 = view.kpis[5].value
    out.k5want = FarmOps.formatMoney(value)
    -- STOR-022: Extra 2 cycles the filter
    local counts, texts = {}, {}
    for i = 1, 5 do
        view = SPST.extra2()
        counts[i] = #view.rows
        texts[i] = view.tabAction.text
        if i == 1 then out.siloFilterValue = view.kpis[5].value end
    end
    out.counts = table.concat(counts, ",")
    out.texts = table.concat(texts, "|")
    out.textsWant = FarmOps.text("ui_filter", FarmOps.text("store_filter_silos")) .. "|"
        .. FarmOps.text("ui_filter", FarmOps.text("store_filter_productions")) .. "|"
        .. FarmOps.text("ui_filter", FarmOps.text("store_filter_animals")) .. "|"
        .. FarmOps.text("ui_filter", FarmOps.text("store_filter_other")) .. "|"
        .. FarmOps.text("ui_filter", FarmOps.text("store_filter_all"))
    -- STOR-024: cards
    view = SPST.view("storage", "locations")
    local d = SPST.detail(view, "afake_dairy")
    local lab = {}
    for _, line in ipairs(d.lines) do lab[#lab + 1] = line.label end
    out.labels = table.concat(lab, "|")
    local dairy = FOStorage.locationByKey("afake_dairy")
    out.labelsWant = table.concat({FarmOps.text("store_used"), FarmOps.text("store_amount"), FarmOps.text("store_capacity"),
        FarmOps.text("store_free"), FarmOps.text("store_value"), FarmOps.text("store_contents")}, "|")
    local milkBar
    for _, line in ipairs(d.lines) do
        if line.label == FarmOps.getFillTypeTitle(SPST.ft("MILK")) then milkBar = line.bar end
    end
    out.milkBar = milkBar
    out.dairyGo = SPST.run(d.actions[#d.actions], SPST.row(view, "afake_dairy"))
    view = SPST.view("storage", "locations")
    local dp = SPST.detail(view, "pfake_bakery")
    out.bakeryGo = SPST.run(dp.actions[#dp.actions], SPST.row(view, "pfake_bakery"))
    view = SPST.view("storage", "locations")
    local dsilo = SPST.detail(view, "sfake_silo1")
    out.siloActions = #dsilo.actions
    out.siloNote = dsilo.notes == FarmOps.text("store_noteFull")
    return out
end)()""")
check(out.rows == out.places and out.places == 15, "STOR-020 Locations has one row per storage place and bunker silo",
      f"{out.rows} {out.places}")
check(out.siloKind and out.siloBar and out.siloFree and out.siloValue, "STOR-020 a place's row shows kind, fill bar, free room and value")
check(out.siloTop == out.siloTopWant, "STOR-020 a place's row shows its top 3 goods", f"{out.siloTop!r}")
check(out.barnTop.endswith(", +2"), "STOR-020 more than 3 goods: the rest is counted", out.barnTop)
check(out.shedFill == out.shedFillWant and out.shedFree == "234", "STOR-020 a shed counts objects of its object capacity",
      f"{out.shedFill} {out.shedFree}")
check(out.bunkerRow, "STOR-020 bunker silos are listed in Locations")
check(out.millFullest >= 0.95 and out.millFraction < 0.5 and out.millColor == out.red and out.millColor != out.plain,
      "STOR-021 a place's bar is red when one good fills 95 % of its room, the place itself emptier",
      f"{out.millFraction} {out.millFullest} {out.millColor} {out.plain}")
check(out.smallColor == out.smallPlain and out.smallColor != out.red, "STOR-021 other places get the color of their fill",
      out.smallColor)
check(out.counts == "5,3,3,4,15" and out.texts == out.textsWant,
      "STOR-022 Extra 2 cycles All / Silos / Productions / Animal buildings / Bunker silos & sheds", f"{out.counts} {out.texts}")
check(out.k1 == out.k1want and out.k2 and out.k3, "STOR-023 tiles: places with silos, capacity and how much is used",
      f"{out.k1} {out.k2} {out.k3}")
check(out.k4 == "1", "STOR-023 the tile counts the silos at 95 % or more (not other places)", out.k4)
check(out.k5 == out.k5want and out.siloFilterValue == out.k5want, "STOR-023 the value tile counts all places whatever the filter",
      f"{out.k5} {out.siloFilterValue}")
check(out.labels.startswith(out.labelsWant), "STOR-024 the place's card shows used, amount, capacity, free, value and contents",
      out.labels)
check(out.milkBar is not None and abs(out.milkBar - 0.6) < 1e-9, "STOR-024 the contents have their own fill bars", str(out.milkBar))
check(out.dairyGo.startswith("animals/barns"), "STOR-024 an animal building's card opens Animals", out.dairyGo)
check(out.bakeryGo.startswith("production/stock/"), "STOR-024 a production place's card opens its stock in Production", out.bakeryGo)
check(out.siloActions == 1, "STOR-024 a silo's card has no Production or Animals button", str(out.siloActions))

# ---------------------------------------------------------------------------------------------------------------------
# Bunker silos (STOR-030 to STOR-034)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local data = FOStorage.collect()
    local states = {}
    for _, b in ipairs(data.bunkers) do states[#states + 1] = b.key .. "=" .. b.state end
    out.states = table.concat(states, ",")
    -- open (being emptied) and empty
    local p = SPST.addPlaceable("spst_bunker", "Test Bunker", 1)
    local silo = {state = BunkerSilo.STATE_DRAIN, fillLevel = 5000, compactedPercent = 100, fermentingPercent = 1,
                  inputFillType = SPST.ft("CHAFF"), outputFillType = SPST.ft("SILAGE")}
    p.spec_bunkerSilo = {bunkerSilo = silo}
    FOData.invalidate()
    out.drain = FOStorage.bunkerByKey("bspst_bunker").state
    silo.fillLevel = 0
    FOData.invalidate()
    out.drainEmpty = FOStorage.bunkerByKey("bspst_bunker").state
    silo.state = BunkerSilo.STATE_FILL
    FOData.invalidate()
    out.fillEmpty = FOStorage.bunkerByKey("bspst_bunker").state
    SPST.removeAdded()
    -- rows
    local view = SPST.view("storage", "bunkers")
    local filling = SPST.row(view, "bfake_bunker3")
    local ready = SPST.row(view, "bfake_bunker1")
    local ferm = SPST.row(view, "bfake_bunker2")
    out.fillingRow = filling.cells.state.text .. "|" .. filling.cells.amount .. "|" .. tostring(filling.cells.product) .. "|"
        .. filling.cells.compaction.text
    out.fillingWant = FarmOps.text("store_state_filling") .. "|" .. FarmOps.formatVolumeShort(60000) .. "|"
        .. FarmOps.getFillTypeTitle(SPST.ft("CHAFF")) .. "|" .. FarmOps.formatPercent(0.64)
    out.readyProduct = ready.cells.product
    out.silage = FarmOps.getFillTypeTitle(SPST.ft("SILAGE"))
    out.fermText = ferm.cells.fermentation.text
    out.fermWant = FarmOps.formatPercent(0.4) .. "  ·  " .. FarmOps.formatHours(43.2)
    out.fermValue = ferm.cells.fermentation.value
    -- STOR-032: one in-game month
    local b2 = FOStorage.bunkerByKey("bfake_bunker2")
    out.hoursLeft = b2.hoursLeft
    local env = g_currentMission.environment
    local dpp = env.daysPerPeriod
    env.daysPerPeriod = 1
    FOData.invalidate()
    out.hoursLeft1 = FOStorage.bunkerByKey("bfake_bunker2").hoursLeft
    env.daysPerPeriod = dpp
    -- STOR-034 tiles
    view = SPST.view("storage", "bunkers")
    local k = {}
    for i = 1, 5 do k[i] = view.kpis[i].value .. "|" .. tostring(view.kpis[i].sub) end
    out.kpis = table.concat(k, ";")
    local value = 0
    for _, b in ipairs(FOStorage.getBunkers()) do value = value + b.value end
    out.kpisWant = table.concat({"3|" .. FarmOps.text("store_kpiBunkersSub"), "1|" .. FarmOps.text("store_kpiReadyOpen"),
        "1|" .. FarmOps.text("store_kpiNextReady", FarmOps.formatHours(43.2)), "1|" .. FarmOps.text("store_kpiCanClose", 0),
        FarmOps.formatVolumeShort(390000) .. "|" .. FarmOps.formatMoney(value)}, ";")
    -- STOR-033: compacted to 100 % while filling
    local s3 = SPST.placeable("fake_bunker3").spec_bunkerSilo.bunkerSilo
    s3.compactedPercent = 100
    view = SPST.view("storage", "bunkers")
    local b3 = FOStorage.bunkerByKey("bfake_bunker3")
    out.canClose = b3.canClose
    out.closeNote = SPST.detail(view, "bfake_bunker3").notes == FarmOps.text("store_note_canClose")
    out.closeTile = view.kpis[4].sub == FarmOps.text("store_kpiCanClose", 1)
    s3.compactedPercent = 64
    FOData.invalidate()
    out.notClose = FOStorage.bunkerByKey("bfake_bunker3").canClose
    view = SPST.view("storage", "bunkers")
    out.fillNote = SPST.detail(view, "bfake_bunker3").notes == FarmOps.text("store_note_filling")
    return out
end)()""")
check(out.states == "bfake_bunker1=ready,bfake_bunker2=fermenting,bfake_bunker3=filling" and out.drain == "emptying"
      and out.drainEmpty == "empty" and out.fillEmpty == "empty",
      "STOR-030 a bunker silo is filling, fermenting, ready to open, open or empty",
      f"{out.states} {out.drain} {out.drainEmpty} {out.fillEmpty}")
check(out.fillingRow == out.fillingWant, "STOR-031 a filling bunker silo's row: state, amount, what goes in, compaction",
      f"{out.fillingRow} vs {out.fillingWant}")
check(out.readyProduct == out.silage, "STOR-031 after filling the row shows what comes out", str(out.readyProduct))
check(out.fermText == out.fermWant and abs(out.fermValue - 0.4) < 1e-9, "STOR-031 fermentation with the time left",
      f"{out.fermText} vs {out.fermWant}")
check(abs(out.hoursLeft - 43.2) < 1e-6 and abs(out.hoursLeft1 - 14.4) < 1e-6,
      "STOR-032 fermentation takes one in-game month: the share still to go of that month",
      f"{out.hoursLeft} {out.hoursLeft1}")
check(out.canClose and out.closeNote and out.closeTile and not out.notClose and out.fillNote,
      "STOR-033 a filling bunker silo compacted to 100 % is shown as ready to close",
      f"{out.canClose} {out.closeNote} {out.closeTile} {out.notClose}")
check(out.kpis == out.kpisWant, "STOR-034 tiles: bunker silos, ready, fermenting and next, filling and closable, amount and value",
      f"{out.kpis} vs {out.kpisWant}")

# ---------------------------------------------------------------------------------------------------------------------
# Objects (STOR-040 to STOR-042)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local view = SPST.view("storage", "objects")
    local data = FOStorage.collect()
    out.rows = #view.rows
    out.groups = #data.groups
    local kinds = {}
    for _, g in ipairs(data.groups) do kinds[g.kind] = true end
    out.kinds = (kinds.pallet and "pallet," or "") .. (kinds.bigbag and "bigbag," or "") .. (kinds.bale and "bale," or "")
        .. (kinds.stored and "stored" or "")
    local egg = SPST.row(view, "pallet_" .. SPST.ft("EGG"))
    out.egg = egg.cells.count .. "|" .. egg.cells.liters .. "|" .. egg.cells.average .. "|" .. egg.cells.value.text
    local ge = FOStorage.groupByKey("pallet_" .. SPST.ft("EGG"))
    out.eggWant = "3|" .. FarmOps.formatVolumeShort(2650) .. "|" .. FarmOps.formatVolumeShort(2650 / 3) .. "|" .. FarmOps.formatMoney(ge.value)
    out.eggInfo = egg.cells.info.text
    local silage = SPST.row(view, "bale_" .. SPST.ft("SILAGE"))
    out.silageInfo = silage.cells.info.text
    out.silageWant = FarmOps.text("store_infoBales", 3, 0) .. "  ·  " .. FarmOps.text("store_infoFermenting", 2, FarmOps.formatPercent(0.625))
    local straw = SPST.row(view, "bale_" .. SPST.ft("STRAW"))
    out.strawInfo = straw.cells.info.text
    out.strawWant = FarmOps.text("store_infoBales", 0, 4)
    local value, kindsFt = 0, {}
    for _, g in ipairs(data.groups) do value = value + g.value kindsFt[g.fillTypeIndex] = true end
    local k = {}
    for i = 1, 5 do k[i] = view.kpis[i].value .. "|" .. tostring(view.kpis[i].sub) end
    out.kpis = table.concat(k, ";")
    out.kpisWant = table.concat({"9|" .. FarmOps.formatVolumeShort(2650 + 1000 + 600 + 1000 + 1750 + 400),
        "8|" .. FarmOps.text("store_kpiBalesSub", 2), "16|" .. FarmOps.text("store_kpiStoredSub"),
        FarmOps.formatMoney(value) .. "|" .. FarmOps.text("store_kpiValueSub"),
        tostring(FarmOps.count(kindsFt)) .. "|" .. FarmOps.text("store_kpiKindsSub")}, ";")
    return out
end)()""")
check(out.rows == out.groups == 11 and out.kinds == "pallet,bigbag,bale,stored",
      "STOR-040 Objects has one row per kind and fill type: pallets, big bags, bales, stored in sheds", f"{out.rows} {out.kinds}")
check(out.egg == out.eggWant and out.eggInfo == "-", "STOR-040 a row shows count, amount, average per object and value",
      f"{out.egg} vs {out.eggWant}")
check(out.silageInfo == out.silageWant and out.strawInfo == out.strawWant,
      "STOR-041 bales: round and square, fermenting with their average progress", f"{out.silageInfo!r} {out.strawInfo!r}")
check(out.kpis == out.kpisWant, "STOR-042 tiles: pallets, bales and fermenting, objects in sheds, value, kinds of goods",
      f"{out.kpis} vs {out.kpisWant}")

# ---------------------------------------------------------------------------------------------------------------------
# Tanks (STOR-050 to STOR-054)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local view = SPST.view("storage", "tanks")
    local keys = {}
    for _, row in ipairs(view.rows) do keys[row.key] = row end
    out.rows = #view.rows
    out.emptyTank = keys["ahusbandry003/" .. SPST.ft("WATER")] ~= nil
    out.diesel = keys["sfake_dieseltank/" .. SPST.ft("DIESEL")] ~= nil
    out.noGrain = keys["sfake_silo1/" .. SPST.ft("WHEAT")] == nil
    local pal = keys["pal/pallet_" .. SPST.ft("LIQUIDFERTILIZER")]
    out.pallets = pal ~= nil and pal.cells.state.text or "-"
    out.palletsWant = FarmOps.text("store_tankOnPallets", 2)
    out.palletLevel = pal ~= nil and pal.cells.level.text or "-"
    out.palletLevelWant = FarmOps.formatVolumeShort(1750)
    -- STOR-051: liquid or not
    local L = FOStorage.isLiquid
    out.byName = tostring(L(SPST.ft("MILK"))) .. tostring(L(SPST.ft("WATER"))) .. tostring(L(SPST.ft("DIESEL")))
        .. tostring(L(SPST.ft("LIQUIDMANURE"))) .. tostring(L(SPST.ft("LIQUIDFERTILIZER"))) .. tostring(L(SPST.ft("HERBICIDE")))
    out.notLiquid = tostring(L(SPST.ft("WHEAT"))) .. tostring(L(SPST.ft("STRAW"))) .. tostring(L(nil))
    local cat = g_fillTypeManager.getIsFillTypeInCategory
    g_fillTypeManager.getIsFillTypeInCategory = function(_, i, c) return c == "LIQUID" and i == SPST.ft("WHEAT") end
    out.byCategory = L(SPST.ft("WHEAT"))
    g_fillTypeManager.getIsFillTypeInCategory = cat
    local wheatType = fillTypes[SPST.ft("WHEAT")]
    local names = {}
    for _, name in ipairs({"GOATMILK", "DIGESTATE", "SUNFLOWER_OIL", "GRAPEJUICE", "APPLEJUICE", "HEMP_OIL", "SHEEPMILK"}) do
        wheatType.name = name
        names[#names + 1] = tostring(L(wheatType.index))
    end
    wheatType.name = "WHEAT"
    out.names = table.concat(names, ",")
    -- STOR-052: states
    local function stateOf(key)
        for _, row in ipairs(SPST.view("storage", "tanks").rows) do
            if row.key == key then return row.cells.state.text end
        end
    end
    out.empty = stateOf("ahusbandry003/" .. SPST.ft("WATER")) == FarmOps.text("store_tankEmpty")
    out.almost = stateOf("ahusbandry001/" .. SPST.ft("MILK")) == FarmOps.text("store_tankAlmostFull")
    out.ok = stateOf("afake_dairy/" .. SPST.ft("MILK")) == FarmOps.text("store_tankOk")
    local diesel = SPST.placeable("fake_dieseltank").spec_silo.storages[1]
    diesel.fillLevels[SPST.ft("DIESEL")] = 10000
    out.full = stateOf("sfake_dieseltank/" .. SPST.ft("DIESEL")) == FarmOps.text("store_tankFull")
    diesel.fillLevels[SPST.ft("DIESEL")] = 9000
    out.ninety = stateOf("sfake_dieseltank/" .. SPST.ft("DIESEL")) == FarmOps.text("store_tankAlmostFull")
    diesel.fillLevels[SPST.ft("DIESEL")] = 8900
    out.belowNinety = stateOf("sfake_dieseltank/" .. SPST.ft("DIESEL")) == FarmOps.text("store_tankOk")
    diesel.fillLevels[SPST.ft("DIESEL")] = 4200
    -- STOR-053: a liquid in a silo whose room is shared
    SPST.addPlaceable("spst_shared", "Shared Tank", 1).spec_silo = {storages = {SPST.storage({WATER = 5000, WHEAT = 15000}, nil, 50000, 1)}}
    view = SPST.view("storage", "tanks")
    local tank = FOStorage.getTanks().byKey["sspst_shared/" .. SPST.ft("WATER")]
    out.sharedCap = tank ~= nil and tank.capacity or -1
    out.sharedFlag = tank ~= nil and tank.shared == true
    local d = SPST.detail(view, "sspst_shared/" .. SPST.ft("WATER"))
    out.sharedNote = d ~= nil and string.find(d.notes, FarmOps.text("store_tankShared"), 1, true) ~= nil
    local dd = SPST.detail(view, "sfake_dieseltank/" .. SPST.ft("DIESEL"))
    out.ownNote = dd.notes == FarmOps.text("store_tankNote")
    SPST.removeAdded()
    -- STOR-054: tiles
    view = SPST.view("storage", "tanks")
    local tanks = FOStorage.getTanks()
    local liters, value, places = 0, 0, {}
    for _, t in ipairs(tanks) do liters = liters + t.level value = value + t.value places[t.name] = true end
    local k = {}
    for i = 1, 5 do k[i] = view.kpis[i].value .. "|" .. tostring(view.kpis[i].sub) end
    out.kpis = table.concat(k, ";")
    out.kpisWant = table.concat({FarmOps.formatVolumeShort(liters) .. "|" .. FarmOps.text("store_kpiLiquidsSub"),
        tostring(#tanks) .. "|" .. FarmOps.text("store_kpiTanksSub", FarmOps.count(places)),
        "1|" .. FarmOps.text("store_kpiNearlyFullSub", FarmOps.formatPercent(0.9)),
        "1|" .. FarmOps.text("store_kpiTanksEmptySub"), FarmOps.formatMoney(value) .. "|" .. FarmOps.text("store_kpiValueSub")}, ";")
    out.tankCount = #tanks
    return out
end)()""")
check(out.rows == 11 and out.diesel and out.noGrain, "STOR-050 Tanks has one row per liquid and storage place", f"{out.rows}")
check(out.emptyTank, "STOR-050 an empty tank with room for the liquid is listed")
check(out.pallets == out.palletsWant and out.palletLevel == out.palletLevelWant,
      "STOR-050 one row per liquid for all liquid pallets together", f"{out.pallets} {out.palletLevel}")
check(out.byName == "truetruetruetruetruetrue" and out.notLiquid == "falsefalsefalse",
      "STOR-051 milk, water, fuels, slurry, liquid fertilizer and herbicide are liquids by name; grain and straw are not",
      f"{out.byName} {out.notLiquid}")
check(out.byCategory, "STOR-051 a good the game files as liquid is a liquid")
check(out.names == "true,true,true,true,true,true,true", "STOR-051 milks, digestate, oils and juices are liquids by name", out.names)
check(out.empty and out.full and out.almost and out.ninety and out.belowNinety and out.ok,
      "STOR-052 a tank is Empty, Full (100 %), Almost full (90 % or more) or OK",
      f"{out.empty} {out.full} {out.almost} {out.ninety} {out.belowNinety} {out.ok}")
check(out.sharedCap == 50000 and out.sharedFlag and out.sharedNote and out.ownNote,
      "STOR-053 a liquid in a shared room shows the place's whole capacity and says it is shared",
      f"{out.sharedCap} {out.sharedFlag} {out.sharedNote} {out.ownNote}")
check(out.kpis == out.kpisWant, "STOR-054 tiles: liquids, tanks and places, almost full, empty, value", f"{out.kpis} vs {out.kpisWant}")

# ---------------------------------------------------------------------------------------------------------------------
# History (STOR-060 to STOR-065)
# ---------------------------------------------------------------------------------------------------------------------

out = lua.eval("""(function()
    local out = {}
    local name = FOSnapshots.STORAGE
    out.max = FOServerLog.logs ~= nil and FOServerLog.logs[name] ~= nil and FOServerLog.logs[name].max or FOSnapshots.MAX_DAYS
    out.maxDays = FOSnapshots.MAX_DAYS
    local before = #FOServerLog.get(name, 1)
    out.before = before
    -- the server's daily sampler writes one snapshot per farm and day
    local saved = {}
    for i, e in ipairs(FOServerLog.get(name, 1)) do saved[i] = e end
    local lastDay = FOServerLog.lastDay
    local today = FarmOps.now().monotonicDay
    -- a new in-game day: one snapshot; the same day again: none
    FOServerLog.lastDay = today - 1
    FOServerLog.update(1)
    out.afterFirst = #FOServerLog.get(name, 1)
    FOServerLog.update(1)
    out.afterSecond = #FOServerLog.get(name, 1)
    -- the savegame loaded again the same day (today's snapshot is there): none
    FOServerLog.lastDay = nil
    FOServerLog.update(1)
    out.afterReload = #FOServerLog.get(name, 1)
    -- the newest snapshot is what the farm holds now, with its value
    local newest = FOServerLog.get(name, 1)[out.afterSecond]
    FOData.invalidate()
    local g = FOStorage.goodByKey(tostring(SPST.ft("WHEAT")))
    out.newestWheat = newest["g|WHEAT"]
    out.wheatNow = FarmOps.round(g.liters, 0)
    local total = 0
    for _, good in ipairs(FOStorage.getGoods()) do total = total + good.value end
    out.newestValue = newest.v
    out.valueNow = FarmOps.round(total, 0)
    -- 250 more days: only the newest 240 stay
    for i = 1, 250 do
        FOServerLog.append(name, 1, {day = 1000 + i, ["g|WHEAT"] = i, v = i})
    end
    local kept = FOServerLog.get(name, 1)
    out.kept = #kept
    out.keptNewest = kept[#kept]["g|WHEAT"]
    -- put the log back as it was
    local list = FOServerLog.get(name, 1)
    for i = #list, 1, -1 do list[i] = nil end
    for i, e in ipairs(saved) do list[i] = e end
    out.restored = #FOServerLog.get(name, 1)
    FOServerLog.lastDay = lastDay
    FOData.invalidate()
    return out
end)()""")
check(out.maxDays == 240 and out.kept == 240 and out.keptNewest == 250,
      "STOR-060 the server keeps the last 240 daily snapshots", f"{out.maxDays} {out.kept} {out.keptNewest}")
check(out.afterFirst == out.before + 1 and out.afterSecond == out.afterFirst and out.afterReload == out.afterFirst,
      "STOR-060 the snapshot is taken once per in-game day", f"{out.before} {out.afterFirst} {out.afterSecond}")
check(out.newestWheat == out.wheatNow and out.newestValue == out.valueNow,
      "STOR-060 a snapshot holds everything the farm holds and its value", f"{out.newestWheat} {out.newestValue}")
check(out.restored == out.before, "the storage history is back as the fakes made it", f"{out.restored} {out.before}")

out = lua.eval("""(function()
    local out = {}
    local snaps = FOSnapshots.getStorage()
    out.snaps = #snaps
    local view = SPST.view("storage", "history")
    if FOScreen.instance:getTabState(FOScreen.instance.module, FOScreen.instance.tab).chart ~= nil then
        view = SPST.extra2()
    end
    out.rows = #view.rows
    out.sortKey = view.sort.key
    out.sortDesc = view.sort.desc == true
    local wheat = SPST.row(view, "WHEAT")
    local first, last = snaps[1].goods.WHEAT or 0, snaps[#snaps].goods.WHEAT or 0
    local prev = snaps[#snaps - 1].goods.WHEAT or 0
    out.wheat = wheat.cells.now .. "|" .. wheat.cells.start.text .. "|" .. wheat.cells.change.text .. "|" .. wheat.cells.day.text
    -- the change on the last day: + or - with the amount, "0" without a change
    local day = last - prev
    local dayText = day > 0.5 and ("+" .. FarmOps.formatVolumeShort(day)) or (day < -0.5 and ("-" .. FarmOps.formatVolumeShort(-day)) or "0")
    out.wheatWant = FarmOps.formatVolumeShort(last) .. "|" .. FarmOps.formatVolumeShort(first) .. "|+"
        .. FarmOps.formatVolumeShort(last - first) .. "|" .. dayText
    out.wheatChange = last - first
    out.wheatSort = wheat.sort.change
    local barley = SPST.row(view, "BARLEY")
    out.barleyChange = barley.cells.change.text
    out.barleyColor = barley.cells.change.color
    out.barleySort = barley.sort.change
    local lo, hi
    for _, s in ipairs(snaps) do
        local v = s.goods.BARLEY or 0
        lo = lo == nil and v or math.min(lo, v)
        hi = hi == nil and v or math.max(hi, v)
    end
    out.barleyRange = barley.cells.range.text == FarmOps.formatVolumeShort(lo) .. " - " .. FarmOps.formatVolumeShort(hi)
    local bl = snaps[#snaps].goods.BARLEY or 0
    out.barleyLevel = math.abs(barley.cells.level.value - bl / hi) < 1e-9
    -- tiles
    local names = {}
    for _, s in ipairs(snaps) do for n in pairs(s.goods) do names[n] = true end end
    local k = {}
    for i = 1, 5 do k[i] = view.kpis[i].value .. "|" .. tostring(view.kpis[i].sub) end
    out.kpis = table.concat(k, ";")
    out.kpisWant = table.concat({tostring(#snaps) .. "|" .. FarmOps.text("store_kpiHistSince", FOSnapshots.dayLabel(snaps[1])),
        FarmOps.formatMoney(snaps[#snaps].value, true) .. "|" .. FarmOps.text("store_kpiHistValueSub",
            FarmOps.formatSignedMoney(snaps[#snaps].value - snaps[1].value)),
        "+" .. FarmOps.formatVolumeShort(out.wheatChange) .. "|" .. FarmOps.getFillTypeTitle(SPST.ft("WHEAT")),
        "-" .. FarmOps.formatVolumeShort(29 * 1800) .. "|" .. FarmOps.getFillTypeTitle(SPST.ft("BARLEY")),
        tostring(FarmOps.count(names)) .. "|" .. FarmOps.text("store_kpiHistGoodsSub")}, ";")
    -- STOR-064: a good's card
    local d = SPST.detail(view, "WHEAT")
    local days = 0
    for _, line in ipairs(d.lines) do
        for i = #snaps - 6, #snaps do
            if line.label == FOSnapshots.dayLabel(snaps[i]) then days = days + 1 end
        end
    end
    out.cardDays = days
    out.cardFirstDay = d.lines[7].label == FOSnapshots.dayLabel(snaps[#snaps])
    out.cardBars = d.chart ~= nil and #d.chart.bars or 0
    out.cardBarLast = d.chart ~= nil and d.chart.bars[#d.chart.bars].value == last
    -- STOR-063: Extra 2 = chart of the total value of the last 24 days, again = the table
    view = SPST.extra2()
    out.main = view.main
    out.bars = view.chart ~= nil and #view.chart.bars or 0
    out.barLast = view.chart ~= nil and view.chart.bars[#view.chart.bars].value == snaps[#snaps].value
    out.barFirst = view.chart ~= nil and view.chart.bars[1].value == snaps[#snaps - 23].value and snaps[#snaps - 23].value ~= snaps[#snaps - 24].value
    out.chartTitle = view.chart ~= nil and view.chart.title == FarmOps.text("store_histChartValue")
    view = SPST.extra2()
    out.backToTable = view.main ~= "chart" and #view.rows == out.rows
    -- the card's button charts that good
    view = SPST.view("storage", "history")
    d = SPST.detail(view, "WHEAT")
    local _, again = SPST.run(d.actions[1], SPST.row(view, "WHEAT"))
    FOScreen.instance:rebuild(true)
    view = FOScreen.instance.view
    out.goodChart = view.main == "chart" and view.chart.title == FarmOps.text("store_histChartGood", FarmOps.getFillTypeTitle(SPST.ft("WHEAT")))
    out.goodBar = view.chart.bars[#view.chart.bars].value == last
    view = SPST.extra2()
    -- STOR-065: before the first snapshot
    local get = FOSnapshots.getStorage
    FOSnapshots.getStorage = function() return {} end
    view = SPST.view("storage", "history")
    out.emptySummary = view.summary ~= nil and view.summary.notes == FarmOps.text("store_histEmpty") and #view.rows == 0
    FOSnapshots.getStorage = get
    view = SPST.view("storage", "history")
    out.noSummary = view.summary == nil
    return out
end)()""")
check(out.snaps >= 25 and out.rows > 0, "the fakes have 30 days of storage history", f"{out.snaps} {out.rows}")
check(out.wheat == out.wheatWant, "STOR-061 a good's row: now, first day, change, change on the last day",
      f"{out.wheat} vs {out.wheatWant}")
check(out.barleyRange and out.barleyLevel and out.barleyChange.startswith("-") and out.barleyColor == "bad",
      "STOR-061 lowest to highest and now against the highest; a fall is red", f"{out.barleyChange} {out.barleyColor}")
check(out.sortKey == "change" and out.sortDesc and out.wheatSort == abs(out.wheatChange) and out.barleySort > 0,
      "STOR-061 the biggest change first (rises and falls alike)", f"{out.sortKey} {out.sortDesc} {out.wheatSort} {out.barleySort}")
check(out.kpis == out.kpisWant, "STOR-062 tiles: days, today's value and change, biggest rise and fall, goods seen",
      f"{out.kpis} vs {out.kpisWant}")
check(out.main == "chart" and out.bars == 24 and out.barLast and out.barFirst and out.chartTitle and out.backToTable,
      "STOR-063 Extra 2 switches between the table and a chart of the total value of the last 24 days",
      f"{out.main} {out.bars} {out.barLast} {out.barFirst} {out.backToTable}")
check(out.goodChart and out.goodBar, "STOR-063 a good's card has a button that charts that good", f"{out.goodChart} {out.goodBar}")
check(out.cardDays == 7 and out.cardFirstDay and out.cardBars == 12 and out.cardBarLast,
      "STOR-064 a good's card lists the last 7 days and a chart of the last 12", f"{out.cardDays} {out.cardBars}")
check(out.emptySummary and out.noSummary, "STOR-065 before the first snapshot the tab says there are no snapshots yet",
      f"{out.emptySummary} {out.noSummary}")

# ---------------------------------------------------------------------------------------------------------------------
# Forecast (STOR-070 to STOR-077) and alerts (STOR-091 to STOR-096)
# ---------------------------------------------------------------------------------------------------------------------

# the forecast from known recipes and barns (FOProduction.getRecipes and FOAnimals.getBarns stubbed for this check)
lua.execute("""
SPST.saved = {recipes = FOProduction.getRecipes, barns = FOAnimals.getBarns, troughs = FOAnimals.getTroughLevels,
              stockOut = FOStorage.getStockOut}
-- the stubs answer only inside FOStorage.getStockOut; the other modules (and their alerts) still see the fakes
function SPST.stubForecast(recipes, barns, troughs)
    local saved = SPST.saved
    FOStorage.getStockOut = function(...)
        SPST.inside = true
        local list = saved.stockOut(...)
        SPST.inside = false
        return list
    end
    FOProduction.getRecipes = function(...) if SPST.inside then return recipes end return saved.recipes(...) end
    FOAnimals.getBarns = function(...) if SPST.inside then return barns end return saved.barns(...) end
    FOAnimals.getTroughLevels = function(...) if SPST.inside then return troughs or {} end return saved.troughs(...) end
    FOData.invalidate()
end
function SPST.unstubForecast()
    FOProduction.getRecipes = SPST.saved.recipes
    FOAnimals.getBarns = SPST.saved.barns
    FOAnimals.getTroughLevels = SPST.saved.troughs
    FOStorage.getStockOut = SPST.saved.stockOut
    SPST.inside = false
    FOData.invalidate()
end
function SPST.input(name, perMonth)
    return {fillTypeIndex = SPST.ft(name), title = FarmOps.getFillTypeTitle(SPST.ft(name)), perMonth = perMonth}
end
function SPST.group(names, title, eatWeight)
    local list = {}
    for _, n in ipairs(names) do list[#list + 1] = SPST.ft(n) end
    return {fillTypes = list, title = title, fillTypeIndex = #list == 1 and list[1] or nil, eatWeight = eatWeight}
end
""")

out = lua.eval("""(function()
    local out = {}
    local dpp = math.max(1, FarmOps.now().daysPerPeriod)
    local totals = FOStorage.getTotals()
    local recipes = {
        {enabled = true, share = 1, plant = {name = "Mill A"}, inputs = {SPST.input("WHEAT", 300 * dpp)}},
        {enabled = false, share = 1, plant = {name = "Mill Off"}, inputs = {SPST.input("SUGAR", 999 * dpp)}},
        {enabled = true, share = 0.5, plant = {name = "Mill B"}, inputs = {SPST.input("WHEAT", 200 * dpp), SPST.input("WATER", 0)}},
    }
    local barns = {
        -- eats one group after the other: the first group (soybeans) is empty, so it eats the second (wheat + barley)
        {name = "Barn Seq", typeTitle = "Pigs", food = {perDay = 90, fillLevels = {[SPST.ft("BARLEY")] = 500},
            groups = {SPST.group({"SOYBEAN"}, "Protein"), SPST.group({"WHEAT", "BARLEY"}, "Grain")}},
         straw = {needed = true, fillTypeIndex = SPST.ft("STRAW"), perDay = 40},
         water = {automatic = false, fillTypeIndex = SPST.ft("WATER"), perDay = 25}},
        -- eats all groups at once, by their share
        {name = "Barn Par", typeTitle = "Cows", food = {perDay = 100, fillLevels = {},
            groups = {SPST.group({"HAY"}, "Hay", 3), SPST.group({"SILAGE"}, "Silage", 2), parallel = true}},
         straw = {needed = false, fillTypeIndex = SPST.ft("STRAW"), perDay = 99},
         water = {automatic = true, fillTypeIndex = SPST.ft("WATER"), perDay = 99}},
    }
    -- the soybeans are gone (the barn eats the next group), barley has 500 l in the trough
    local small = SPST.placeable("fake_silo2").spec_silo.storages[1]
    local soy = small.fillLevels[SPST.ft("SOYBEAN")]
    small.fillLevels[SPST.ft("SOYBEAN")] = 0
    SPST.stubForecast(recipes, barns, {[SPST.ft("BARLEY")] = 500})
    totals = FOStorage.getTotals()
    local list = FOStorage.getStockOut()
    local keys = {}
    for _, e in ipairs(list) do keys[#keys + 1] = e.key end
    table.sort(keys)
    out.keylist = table.concat(keys, ",")
    local w, b = SPST.ft("WHEAT"), SPST.ft("BARLEY")
    local wb = w < b and (w .. "+" .. b) or (b .. "+" .. w)
    out.keysWant = {tostring(w), tostring(SPST.ft("STRAW")), tostring(SPST.ft("WATER")), wb, tostring(SPST.ft("HAY")), tostring(SPST.ft("SILAGE"))}
    table.sort(out.keysWant)
    out.keysWant = table.concat(out.keysWant, ",")
    local wheat = list.byKey[tostring(w)]
    local grain = list.byKey[wb]
    out.wheatPerDay = wheat.perDay
    out.wheatUsers = table.concat(wheat.users, ",")
    out.wheatStock = wheat.stock
    out.totalsWheat = totals[w]
    out.grainStock = grain.stock
    out.grainWant = totals[w] + totals[b] + 500
    out.grainPerDay = grain.perDay
    local hay, silage = list.byKey[tostring(SPST.ft("HAY"))], list.byKey[tostring(SPST.ft("SILAGE"))]
    out.parallel = hay ~= nil and silage ~= nil and (hay.perDay .. "+" .. silage.perDay) or "-"
    out.water = list.byKey[tostring(SPST.ft("WATER"))].perDay
    out.straw = list.byKey[tostring(SPST.ft("STRAW"))].perDay
    -- STOR-072: wheat is drained by the mills and by the grain group (by stock)
    local wStock, bStock = totals[w], totals[b] + 500
    out.wheatDrain = wheat.drain
    out.wheatDrainWant = 400 + 90 * wStock / (wStock + bStock)
    out.wheatShared = wheat.shared
    out.grainDrain = grain.drain
    out.grainDrainWant = (400 + 90 * wStock / (wStock + bStock)) + 90 * bStock / (wStock + bStock)
    -- STOR-073: days and date
    out.wheatDays = wheat.days
    out.wheatDaysWant = wheat.stock / wheat.drain
    local date = FOStorage.dayFromNow(wheat.days)
    out.date = wheat.date.period == date.period and wheat.date.day == date.day
    small.fillLevels[SPST.ft("SOYBEAN")] = soy
    SPST.unstubForecast()
    -- dayFromNow by hand: now is period 6, day 2 of 3
    local env = g_currentMission.environment
    local d1 = FOStorage.dayFromNow(2.5)
    local d2 = FOStorage.dayFromNow(0.4)
    local d3 = FOStorage.dayFromNow(22)
    out.dates = d1.period .. "/" .. d1.day .. "," .. d2.period .. "/" .. d2.day .. "," .. d3.period .. "/" .. d3.day
    out.dateText = FOStorage.dateText(d1)
    out.dateTextWant = FarmOps.text("store_dateDay", FarmOps.periodName(7), 1)
    return out
end)()""")
check(out.keylist == out.keysWant, "STOR-070 the forecast lists the inputs of switched-on recipes, the food group eaten now, "
      "every group of all-at-once feeding, straw and water without automatic water", f"{out.keylist} vs {out.keysWant}")
check(abs(out.wheatPerDay - 400) < 1e-6 and out.wheatUsers == "Mill A,Mill B",
      "STOR-070 a recipe's use counts by its share; a switched-off recipe and an unused input are left out",
      f"{out.wheatPerDay} {out.wheatUsers}")
check(abs(out.grainPerDay - 90) < 1e-6 and out.parallel == "60+40" and out.water == 25 and out.straw == 40,
      "STOR-070 animal food, straw and water per day", f"{out.grainPerDay} {out.parallel} {out.water} {out.straw}")
check(out.wheatStock == out.totalsWheat and out.grainStock == out.grainWant,
      "STOR-071 the stock of a need is what the farm holds plus the food in the troughs",
      f"{out.wheatStock} {out.totalsWheat} {out.grainStock} {out.grainWant}")
check(abs(out.wheatDrain - out.wheatDrainWant) < 1e-6 and out.wheatShared and abs(out.grainDrain - out.grainDrainWant) < 1e-6,
      "STOR-072 a good several needs use is drained by all; a food group spreads its use by stock",
      f"{out.wheatDrain} vs {out.wheatDrainWant}, {out.grainDrain} vs {out.grainDrainWant}")
check(abs(out.wheatDays - out.wheatDaysWant) < 1e-9 and out.date, "STOR-073 days left = stock / use per day, with its date",
      f"{out.wheatDays} {out.wheatDaysWant}")
check(out.dates == "7/1,6/2,1/3" and out.dateText == out.dateTextWant, "STOR-073 the in-game date it runs out",
      f"{out.dates} {out.dateText!r}")

out = lua.eval("""(function()
    local out = {}
    local limit = FOStorage.outDays()
    out.limit = limit
    local function barn(name, ft, perDay, trough)
        return {name = name, typeTitle = "Cows", food = {perDay = perDay, fillLevels = trough or {}, groups = {SPST.group({ft}, ft)}}}
    end
    -- stock: diesel 4200, fertilizer 3000, seeds 1000, flour 14500, sugar 20000, egg 2650 (all farm 1's)
    local barns = {
        barn("Out", "LIME", 10),                   -- no stock: Out
        barn("Soon", "DIESEL", 4200 / 2),          -- 2 days: runs out soon (limit 3)
        barn("Week", "FERTILIZER", 3000 / 5),      -- 5 days: this week
        barn("Enough", "SUGAR", 20000 / 30),       -- 30 days: enough
    }
    SPST.stubForecast({}, barns, {})
    local view = SPST.view("storage", "forecast")
    local states = {}
    for _, row in ipairs(view.rows) do states[#states + 1] = row.cells.good .. "=" .. row.cells.state.text end
    out.states = table.concat(states, ",")
    local T = FarmOps.text
    out.statesWant = table.concat({"Lime=" .. T("store_outNow"), "Diesel=" .. T("store_outSoon"), "Fertilizer=" .. T("store_outWeek"),
        "Sugar=" .. T("store_outOk")}, ",")
    out.sortKey = view.sort.key
    -- tiles
    local k = {}
    for i = 1, 5 do k[i] = view.kpis[i].value .. "|" .. tostring(view.kpis[i].sub) end
    out.kpis = table.concat(k, ";")
    out.kpisWant = table.concat({FOStorage.daysText(2) .. "|Diesel", "1|" .. T("store_kpiOutSoonSub", tostring(limit)),
        "1|" .. T("store_kpiOutNowSub"), "0|" .. T("store_kpiOutProdSub"), "4|" .. T("store_kpiOutFeedSub")}, ";")
    -- STOR-092 / 094: the alerts (Out is left out, Week and Enough are not alerts)
    local alerts = {}
    for _, a in ipairs(FOData.getAlerts()) do
        if string.sub(a.key, 1, 10) == "store_out_" then alerts[#alerts + 1] = a.key .. ">" .. a.module .. "/" .. a.tab .. "/" .. a.rowKey end
    end
    out.alerts = table.concat(alerts, ",")
    out.alertsWant = "store_out_" .. SPST.ft("DIESEL") .. ">storage/forecast/" .. SPST.ft("DIESEL")
    -- STOR-075: a limit of 7 days makes Fertilizer (5 days) run out soon
    local setting = FarmOps.settings.storeOutDays
    FarmOps.settings.storeOutDays = 7
    view = SPST.view("storage", "forecast")
    out.limit7 = view.rows[3].cells.state.text == T("store_outSoon")
    FarmOps.settings.storeOutDays = setting
    -- STOR-077: the card
    local recipes = {{enabled = true, share = 1, plant = {name = "Diesel Plant"}, inputs = {SPST.input("DIESEL", 300 * math.max(1, FarmOps.now().daysPerPeriod))}}}
    local multi = {name = "Mixed", typeTitle = "Pigs", food = {perDay = 50, fillLevels = {}, groups = {SPST.group({"FLOUR", "SUGAR"}, "Mix")}}}
    table.insert(barns, multi)
    SPST.stubForecast(recipes, barns, {})
    view = SPST.view("storage", "forecast")
    local key = tostring(SPST.ft("DIESEL"))
    local d = SPST.detail(view, key)
    local labels = {}
    for _, line in ipairs(d.lines) do labels[#labels + 1] = line.label end
    out.labels = table.concat(labels, "|")
    out.labelsWant = table.concat({T("store_outStock"), T("store_outUse"), T("store_outDays"), T("store_outDate"),
        T("store_outUsers"), "Diesel Plant", "Soon"}, "|")
    -- the recipe and the barn use diesel: one need with both uses
    out.dieselUse = d.lines[2].value == T("store_perDay", FarmOps.formatVolume(300 + 2100))
    -- sugar: its own need and part of the Mix group, so it shows the use shared with the other need
    local ds = SPST.detail(view, tostring(SPST.ft("SUGAR")))
    out.sugarShared = ds.lines[3].label == T("store_outShared")
    out.goGood = SPST.run(d.actions[1], SPST.row(view, key))
    view = SPST.view("storage", "forecast")
    d = SPST.detail(view, key)
    out.goChains = SPST.run(d.actions[2], SPST.row(view, key))
    view = SPST.view("storage", "forecast")
    d = SPST.detail(view, key)
    out.goPlanner = SPST.run(d.actions[3], SPST.row(view, key))
    view = SPST.view("storage", "forecast")
    local f, s = SPST.ft("FLOUR"), SPST.ft("SUGAR")
    local mixKey = f < s and (f .. "+" .. s) or (s .. "+" .. f)
    local dm = SPST.detail(view, mixKey)
    local goods = {}
    for _, line in ipairs(dm.lines) do goods[#goods + 1] = line.label end
    out.mixLines = table.concat(goods, "|")
    out.mixActions = #dm.actions
    SPST.unstubForecast()
    return out
end)()""")
check(out.states == out.statesWant and out.sortKey == "days",
      "STOR-074 the state is Out, Runs out soon, This week or Enough; the soonest first", f"{out.states} vs {out.statesWant}")
check(out.limit == 3, "STOR-075 the alert limit is 3 days by default", str(out.limit))
check(out.limit7, "STOR-075 the setting storeOutDays is the limit of Runs out soon")
check(out.kpis == out.kpisWant, "STOR-076 tiles: soonest to run out, soon, out, needs of productions and of animals",
      f"{out.kpis} vs {out.kpisWant}")
check(out.alerts == out.alertsWant, "STOR-092, STOR-094 a need with stock that runs out within the limit is a warning that opens "
      "Forecast; an empty one is not", f"{out.alerts} vs {out.alertsWant}")
check(out.labels == out.labelsWant and out.dieselUse, "STOR-077 the card shows stock, use, days, date and who uses it",
      f"{out.labels} vs {out.labelsWant}")
check(out.sugarShared, "STOR-072, STOR-077 a good another need also drains shows the use shared with other needs")
check(out.goGood.startswith("storage/goods/") and out.goChains.startswith("production/chains")
      and out.goPlanner.startswith("animals/planner"),
      "STOR-077 the card's buttons open the good, Production > Chains and Animals > Feed planner",
      f"{out.goGood} {out.goChains} {out.goPlanner}")
check("Flour" in out.mixLines.split("|") and "Sugar" in out.mixLines.split("|") and out.mixActions == 1,
      "STOR-077 a group's card lists its goods (and has no single good to open)", f"{out.mixLines} {out.mixActions}")

# the state of a need nobody uses now
out = lua.eval("""(function()
    SPST.stubForecast({}, {{name = "Idle", typeTitle = "Cows", food = {perDay = 0, fillLevels = {}, groups = {SPST.group({"HAY"}, "Hay")}},
                            straw = {needed = true, fillTypeIndex = SPST.ft("STRAW"), perDay = 0}}}, {})
    local list = FOStorage.getStockOut()
    local view = SPST.view("storage", "forecast")
    SPST.unstubForecast()
    return tostring(#list) .. "|" .. tostring(#view.rows)
end)()""")
check(out == "0|0", "STOR-070 nothing in use: nothing listed", out)

out = lua.eval("""(function()
    local out = {}
    local function barn(name, ft, perDay)
        return {name = name, typeTitle = "Cows", food = {perDay = perDay, fillLevels = {}, groups = {SPST.group({ft}, ft)}}}
    end
    local function outAlerts()
        local list = {}
        FOData.invalidate()
        for _, a in ipairs(FOData.getAlerts()) do
            if string.sub(a.key, 1, 10) == "store_out_" then list[#list + 1] = a.title end
        end
        return list
    end
    FOStorage.outActive = {}
    -- 3.3 days: above the limit of 3, not yet on
    SPST.stubForecast({}, {barn("A", "DIESEL", 4200 / 3.3)}, {})
    out.above = #outAlerts()
    -- 2.9 days: on; then 3.3 days: still on (half a day of hysteresis); 3.6 days: off
    SPST.stubForecast({}, {barn("A", "DIESEL", 4200 / 2.9)}, {})
    out.below = #outAlerts()
    SPST.stubForecast({}, {barn("A", "DIESEL", 4200 / 3.3)}, {})
    out.stays = #outAlerts()
    SPST.stubForecast({}, {barn("A", "DIESEL", 4200 / 3.6)}, {})
    out.off = #outAlerts()
    -- seven needs below the limit: the soonest five
    local barns = {}
    local goods = {"DIESEL", "FERTILIZER", "SEEDS", "FLOUR", "SUGAR", "EGG", "WOOL"}
    local totals = FOStorage.getTotals()
    for i, name in ipairs(goods) do
        barns[i] = barn(name, name, totals[SPST.ft(name)] / (0.2 + 0.3 * i))
    end
    SPST.stubForecast({}, barns, {})
    local titles = outAlerts()
    out.count = #titles
    local want = {}
    for i = 1, 5 do want[i] = FarmOps.text("store_alertOut", FarmOps.getFillTypeTitle(SPST.ft(goods[i]))) end
    out.titles = table.concat(titles, "|")
    out.titlesWant = table.concat(want, "|")
    SPST.unstubForecast()
    FOStorage.outActive = {}
    FOData.invalidate()
    return out
end)()""")
check(out.above == 0 and out.below == 1 and out.stays == 1 and out.off == 0,
      "STOR-093 a stock-out alert stays until the need lasts half a day longer than the limit",
      f"{out.above} {out.below} {out.stays} {out.off}")
check(out.count == 5 and out.titles == out.titlesWant, "STOR-094 at most 5 stock-out alerts, the soonest first",
      f"{out.count} {out.titles}")

out = lua.eval("""(function()
    local out = {}
    FOData.invalidate()
    local alerts = {}
    for _, a in ipairs(FOData.getAlerts()) do
        if a.module == "storage" then alerts[a.key] = a end
    end
    local full = alerts["store_full_sfake_silo1"]
    out.full = full ~= nil and full.severity == FOData.SEVERITY_WARN and full.tab == "locations" and full.rowKey == "sfake_silo1"
    out.barnNoAlert = alerts["store_full_ahusbandry001"] == nil and alerts["store_full_pfake_sugarmill"] == nil
    out.smallNoAlert = alerts["store_full_sfake_silo2"] == nil
    -- a silo extension where wheat fills 96 %
    local ext = SPST.placeable("fake_ext1").spec_siloExtension.storage
    ext.fillLevels[SPST.ft("WHEAT")] = 86000
    FOData.invalidate()
    local extAlert
    for _, a in ipairs(FOData.getAlerts()) do if a.key == "store_full_efake_ext1" then extAlert = a end end
    out.ext = extAlert ~= nil
    -- only water in it: no warning; water beside another good: the warning stays
    local saved = {}
    for ft, level in pairs(ext.fillLevels) do saved[ft] = level end
    local caps = ext.capacities
    local water = SPST.ft("WATER")
    local function waterAlert(wheat)
        for ft in pairs(saved) do ext.fillLevels[ft] = 0 end
        ext.fillLevels[SPST.ft("WHEAT")] = wheat
        ext.fillLevels[water] = 5000
        ext.capacities = setmetatable({[water] = 5000}, {__index = caps})
        FOData.invalidate()
        local full = FOStorage.collect().locations
        for _, l in ipairs(full) do if l.key == "efake_ext1" then out.waterShare = l.fullest end end
        for _, a in ipairs(FOData.getAlerts()) do if a.key == "store_full_efake_ext1" then return true end end
        return false
    end
    out.waterOnly = waterAlert(0)
    out.waterAndWheat = waterAlert(100)
    ext.capacities = caps
    ext.fillLevels[water] = nil
    for ft, level in pairs(saved) do ext.fillLevels[ft] = level end
    ext.fillLevels[SPST.ft("WHEAT")] = 30000
    FOData.invalidate()
    local ready = alerts["store_ready_bfake_bunker1"]
    out.ready = ready ~= nil and ready.severity == FOData.SEVERITY_WARN and ready.tab == "bunkers" and ready.rowKey == "bfake_bunker1"
        and ready.title == FarmOps.text("store_alertReady", "Bunker Silo North")
    out.fermentingNoAlert = alerts["store_ready_bfake_bunker2"] == nil and alerts["store_ready_bfake_bunker3"] == nil
    -- STOR-095: the pop-up follows Settings > Notifications > Storage; the alert stays in the window
    local before = #notifications
    local listBefore = #FONotify.list
    local setting = FarmOps.settings.notifyStorage
    FarmOps.settings.notifyStorage = false
    FONotify.push(full, false)
    out.offPopups = #notifications - before
    out.offList = #FONotify.list - listBefore
    FOData.invalidate()
    local still = false
    for _, a in ipairs(FOData.getAlerts()) do if a.key == full.key then still = true end end
    out.stillInWindow = still
    FarmOps.settings.notifyStorage = true
    FONotify.push(full, false)
    out.onPopups = #notifications - before
    FarmOps.settings.notifyStorage = setting
    table.remove(FONotify.list, 1)
    table.remove(FONotify.list, 1)
    for i = #notifications, before + 1, -1 do table.remove(notifications, i) end
    out.category = full.category
    return out
end)()""")
check(out.full and out.barnNoAlert and out.smallNoAlert,
      "STOR-096 a silo where one good fills 95 % raises a warning that opens Locations at the place (not other places)",
      f"{out.full} {out.barnNoAlert} {out.smallNoAlert}")
check(out.ext, "STOR-096 a silo extension where one good fills 95 % raises the warning")
check(out.waterShare == 1 and out.waterOnly is False and out.waterAndWheat is True,
      "STOR-096 a full place that holds only water raises no warning; water beside another good does",
      f"{out.waterShare} {out.waterOnly} {out.waterAndWheat}")
check(out.ready and out.fermentingNoAlert, "STOR-091 a fermented bunker silo raises a warning that it is ready to open",
      f"{out.ready} {out.fermentingNoAlert}")
check(out.category == "storage" and out.offPopups == 0 and out.offList == 1 and out.stillInWindow and out.onPopups == 1,
      "STOR-095 Settings > Notifications > Storage switches the pop-ups off; the alerts still show",
      f"{out.category} {out.offPopups} {out.offList} {out.stillInWindow} {out.onPopups}")

# STOR-075: the setting itself, under Settings > Modules
out = lua.eval("""(function()
    local def = FOSettings.byKey.storeOutDays
    local view = SPST.view("settings", "modules")
    local shown = false
    for _, row in ipairs(view.rows) do if row.key == "storeOutDays" then shown = true end end
    return def.kind .. "|" .. table.concat(def.choices, ",") .. "|" .. tostring(def.default) .. "|" .. def.group .. "|" .. tostring(shown)
end)()""")
check(out == "choice|1,2,3,5,7|3|storage|true", "STOR-075 the setting storeOutDays: 1, 2, 3, 5 or 7 days, default 3, under Settings > Modules", out)

# STOR-100: the other modules read the same totals
out = lua.eval("""(function()
    FOData.invalidate()
    local totals = FOStorage.getTotals()
    local same = true
    for _, g in ipairs(FOStorage.getGoods()) do
        if totals[g.fillTypeIndex] ~= g.liters then same = false end
    end
    local market = FOMarket.getStock()
    local mSame = true
    for ft, l in pairs(totals) do if market[ft] ~= l then mSame = false end end
    -- a change in a silo reaches the Market and the stock-out forecast
    local silo = SPST.placeable("fake_silo1").spec_silo.storages[1]
    silo.fillLevels[SPST.ft("WHEAT")] = silo.fillLevels[SPST.ft("WHEAT")] + 1000
    FOData.invalidate()
    local after = FOMarket.getStock()[SPST.ft("WHEAT")] - totals[SPST.ft("WHEAT")]
    local forecast = FOStorage.getStockOut().byKey[tostring(SPST.ft("WHEAT"))]
    silo.fillLevels[SPST.ft("WHEAT")] = silo.fillLevels[SPST.ft("WHEAT")] - 1000
    FOData.invalidate()
    return tostring(same) .. "|" .. tostring(mSame) .. "|" .. tostring(after) .. "|" .. tostring(forecast ~= nil)
end)()""")
check(out == "true|true|1000|true", "STOR-100 everything the farm holds per fill type is offered to the other modules", out)

# STOR-061 on three known days: a good that rose, then fell on the last day; a good that only shows up later
out = lua.eval("""(function()
    local T = FarmOps.text
    local get = FOSnapshots.getStorage
    local function snap(day, value, goods)
        return {period = 6, dayInPeriod = day, daysPerPeriod = 3, year = 2, value = value, goods = goods}
    end
    FOSnapshots.getStorage = function()
        return {snap(1, 1000, {WHEAT = 100}), snap(2, 3000, {WHEAT = 300, BARLEY = 20000}), snap(3, 2500, {WHEAT = 250, BARLEY = 20000})}
    end
    local view = SPST.view("storage", "history")
    local w = SPST.row(view, "WHEAT")
    local b = SPST.row(view, "BARLEY")
    local F = FarmOps
    local out = table.concat({w.cells.now, w.cells.start.text, w.cells.change.text, w.cells.change.color, w.cells.day.text,
        w.cells.day.color, w.cells.range.text, w.cells.level.text, b.cells.start.text, b.cells.change.text, b.cells.day.text}, "|")
    local want = table.concat({F.formatVolumeShort(250), F.formatVolumeShort(100), "+" .. F.formatVolumeShort(150), "good",
        "-" .. F.formatVolumeShort(50), "bad", F.formatVolumeShort(100) .. " - " .. F.formatVolumeShort(300),
        F.formatPercent(250 / 300), F.formatVolumeShort(0), "+" .. F.formatVolumeShort(20000), "0"}, "|")
    local order = view.rows[1].sort.change .. "," .. SPST.row(view, "WHEAT").sort.change
    FOSnapshots.getStorage = get
    FOData.invalidate()
    return {got = out, want = want, order = order}
end)()""")
check(out.got == out.want, "STOR-061 a good's row: now, first day, change, change on the last day, lowest to highest, "
      "now against the highest", f"{out.got} vs {out.want}")
