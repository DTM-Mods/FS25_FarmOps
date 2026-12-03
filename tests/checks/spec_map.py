# Map module, part 1 (docs/specs/map.md MAP-004 to MAP-125): the map panel (zoom, view), the field layers and their
# legends, tiles and list, the field card, the legend pages with the overlay switches and the field filter, the
# measure tool and the Precision Farming layers of the Soil tab. Part 2 (spec_map_tabs.py) has Machines, Pins, Areas
# and Objects. Runs inside tests/test_offline.py with its globals (lua, check, ...). What the map draws is recorded by
# wrapping renderText / setTextColor while FOMap.draw runs. Every change (settings, zoom, filter, fakes) is undone.


def _spec_map():
    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    T = lambda key, *a: lua.eval("FarmOps.text")(key, *a)
    FARM2 = lua.eval("farms[2].name")  # the other farm of the fake savegame

    lua.execute(r"""
        SPM = {}
        SPM.L = FOMapLayers
        -- the settings this file changes, restored at its end
        -- (a missing value counts as the default: FOSettings.save writes a missing switch as off)
        SPM.savedSettings = {}
        local function keep(key)
            local v = FarmOps.settings[key]
            if v == nil then v = FOSettings.byKey[key].default end
            SPM.savedSettings[key] = v
        end
        for _, t in ipairs(FOMapLayers.TOGGLES) do keep(t.key) end
        keep("mapFieldFilter")
        keep("usePrecisionFarming")
        function SPM.restoreSettings()
            for _, t in ipairs(FOMapLayers.TOGGLES) do FarmOps.settings[t.key] = SPM.savedSettings[t.key] end
            FarmOps.settings.mapFieldFilter = SPM.savedSettings.mapFieldFilter
            FarmOps.settings.usePrecisionFarming = SPM.savedSettings.usePrecisionFarming
            FOMapLayers.filterCrop = nil
            FOMapLayers.legendPage = "legend"
            FOMapLayers.measure = {active = false, points = {}}
            FOMap.resetView()
            FOData.invalidate()
        end
        function SPM.screen() return FOScreen.instance end
        function SPM.open(tab, rowKey)
            FOData.invalidate()
            FOScreen.open("map", tab, rowKey)
            return FOScreen.instance.view
        end
        function SPM.state()
            local s = FOScreen.instance
            return s:getTabState(s.module, s.tab)
        end
        function SPM.row(view, key)
            for _, row in ipairs(view.rows or {}) do
                if row.key == key then return row end
            end
        end
        function SPM.keys(view)
            local out = {}
            for _, row in ipairs(view.rows or {}) do out[#out + 1] = tostring(row.key) end
            return table.concat(out, " ")
        end
        function SPM.ids(list)
            local out = {}
            for _, info in ipairs(list) do out[#out + 1] = tostring(info.id) end
            return table.concat(out, " ")
        end
        function SPM.texts(items, from)
            local out = {}
            for i = from or 1, #(items or {}) do out[#out + 1] = tostring(items[i].text) end
            return table.concat(out, "|")
        end
        function SPM.kpis(view)
            local out = {}
            for _, k in ipairs(view.kpis or {}) do out[#out + 1] = tostring(k.label) .. "=" .. tostring(k.value) end
            return table.concat(out, "#")
        end
        function SPM.run(action, row)
            local s = FOScreen.instance
            action.run(row, s.ctx)
            local state = s:getTabState(s.module, s.tab)
            return s.module.id .. "/" .. s.tab.id .. "/" .. tostring(state.selectedKey)
        end
        function SPM.labels(lines)
            local out = {}
            for _, l in ipairs(lines or {}) do out[#out + 1] = tostring(l.label) end
            return table.concat(out, "|")
        end
        -- draws the map panel of the current view; returns what renderText drew {text, r, g, b}
        function SPM.draw(selectedRow)
            local s = FOScreen.instance
            local keepRow = s.row
            s.row = selectedRow
            local drawn, color = {}, {1, 1, 1, 1}
            local rt, stc = renderText, setTextColor
            setTextColor = function(r, g, b, a) color = {r, g, b, a} end
            renderText = function(x, y, size, text) drawn[#drawn + 1] = {text = tostring(text), r = color[1], g = color[2], b = color[3]} end
            FOMap.draw(s, s.mapArea, s.view.map)
            renderText, setTextColor = rt, stc
            s.row = keepRow
            return drawn
        end
        function SPM.drewText(drawn, text)
            for _, d in ipairs(drawn) do if d.text == text then return true end end
            return false
        end
        -- the drawn label (not its black shadow) with this text in this theme role
        function SPM.drewIn(drawn, text, role)
            local r, g, b = FarmOps.getColor(role)
            for _, d in ipairs(drawn) do
                if d.text == text and math.abs(d.r - r) < 1e-6 and math.abs(d.g - g) < 1e-6 and math.abs(d.b - b) < 1e-6 then
                    return true
                end
            end
            return false
        end
        function SPM.page(page)
            FOMapLayers.legendPage = page
        end
    """)
    lua.execute("SPM.restoreSettings(); FarmOps.settings.mapFieldFilter = 'all'")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-004 / 006 / 007 zoom and view
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local out = {}
        out.zooms = table.concat(FOMap.ZOOMS, ",")
        FOMap.resetView()
        FOMap.zoomBy(-1)
        out.minIndex = FOMap.zoomIndex
        for _ = 1, 12 do FOMap.zoomBy(1, 300, 200) end
        out.maxText = FOMap.getZoomText()
        FOMap.centerX, FOMap.centerZ = 400, -300
        for _ = 1, 12 do FOMap.zoomBy(-1, 400, -300) end
        out.backCenter = FOMap.centerX .. "," .. FOMap.centerZ
        -- zoom 1: the whole terrain fits the map's height, centered
        local view = SPM.open("crops")
        local s = SPM.screen()
        local area = s.mapArea
        local _, zTop = FOMap.toWorld(area, area.absPosition[1], area.absPosition[2] + area.absSize[2])
        local _, zBottom = FOMap.toWorld(area, area.absPosition[1], area.absPosition[2])
        local xMid = FOMap.toWorld(area, area.absPosition[1] + area.absSize[1] / 2, area.absPosition[2])
        out.window = string.format("%.0f,%.0f,%.0f", zTop, zBottom, xMid)
        out.world = FOMap.getWorldSize()
        -- the buttons and the Zoom tile
        s:onClickZoomIn()
        s:rebuild(false)
        local k = s.view.kpis[#s.view.kpis]
        out.tileIn = tostring(k.label) .. "=" .. tostring(k.value)
        s.zoomShown = nil
        s:update(1)
        out.zoomTextIn = s.zoomText.text
        s:onClickZoomIn()
        s:onClickZoomOut()
        out.afterOut = FOMap.getZoomText()
        s:onClickZoomIn()
        s:onClickZoomIn()
        FOMap.centerX = 200
        s:onClickZoomReset()
        out.afterReset = FOMap.zoomIndex .. "|" .. FOMap.centerX .. "," .. FOMap.centerZ
        -- picking a row while zoomed in centers the map on it; at zoom 1 nothing moves
        view = SPM.open("crops")
        local row = SPM.row(view, 1)
        local info = FOFields.byId(1)
        s:setRow(row)
        out.zoom1 = FOMap.centerX .. "," .. FOMap.centerZ
        FOMap.zoomIndex = 3
        FOMap.centerX, FOMap.centerZ = 0, 0
        s:selectRowKey(1)
        out.centered = string.format("%.0f,%.0f", FOMap.centerX, FOMap.centerZ)
        out.want = string.format("%.0f,%.0f", info.x, info.z)
        FOMap.resetView()
        return out
    """)
    check(out.zooms == "1,1.5,2,3,4,6,8,12" and out.minIndex == 1 and out.maxText == "12x",
          "MAP-004 the zoom steps are 1, 1.5, 2, 3, 4, 6, 8 and 12 times", f"{out.zooms} {out.minIndex} {out.maxText}")
    half = out.world / 2
    check(out.backCenter == "0,0" and out.window == f"{-half:.0f},{half:.0f},0",
          "MAP-004 zoom 1 shows the whole map, centered", f"{out.backCenter} {out.window}")
    check(out.tileIn == T("map_kpiZoom") + "=1.5x" and out.zoomTextIn == T("map_zoom", "1.5x"),
          "MAP-006 the zoom-in button zooms; the Zoom tile shows the zoom now", f"{out.tileIn} {out.zoomTextIn}")
    check(out.afterOut == "1.5x" and out.afterReset == "1|0,0", "MAP-006 buttons zoom out and reset the view",
          f"{out.afterOut} {out.afterReset}")
    check(out.zoom1 == "0,0" and out.centered == out.want, "MAP-007 picking a row while zoomed in centers the map on it",
          f"{out.zoom1} {out.centered} vs {out.want}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-021 to MAP-026 the field layers
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local out = {}
        SPM.page("legend")
        local view = SPM.open("crops")
        local legend = view.map.legend
        local gen = FOMap.getGenerator()
        local present = {}
        for _, info in ipairs(FOFields.getAll()) do if info.crop ~= nil then present[info.crop.index] = true end end
        local want, all, colorsOk = {}, {}, true
        for _, ct in ipairs(gen.displayCropTypes) do
            all[#all + 1] = ct.description
            if present[ct.fruitTypeIndex] then want[#want + 1] = ct.description end
        end
        out.legend = SPM.texts(legend, 2)
        out.want = table.concat(want, "|")
        out.allCount = #all
        for i = 2, #legend do
            local c = legend[i].color
            local ref = gen.displayCropTypes[1].colors[false]
            if type(c) ~= "table" or math.abs(c[1] - ref[1]) > 1e-6 then colorsOk = false end
        end
        out.colorsOk = colorsOk
        -- MAP-022 clicking an entry hides it (and the layer is made without it), clicking again shows it
        local s = SPM.screen()
        local key = FOMap.legendFor("crops", {})[1].key
        s:onClickLegend2()
        local state = SPM.state()
        out.hidden = tostring(state.filter[key])
        out.off = tostring(s.view.map.legend[2].off)
        local faint = {FarmOps.getColor("faint")}
        local tc = s.legText2.textColor
        out.dimmed = tc ~= nil and math.abs(tc[1] - faint[1]) < 1e-6 and math.abs(tc[2] - faint[2]) < 1e-6
        local seen
        local gen2 = gen.generateFruitTypeOverlay
        gen.generateFruitTypeOverlay = function(self, cb, crops) seen = crops return gen2(self, cb, crops) end
        FOMap.busy, FOMap.overlayKey = false, nil
        FOMap.requestLayer("crops", state.filter)
        out.layerHides = seen ~= nil and seen[key] == false
        s:onClickLegend2()
        out.shown = tostring(state.filter[key]) .. "|" .. tostring(s.view.map.legend[2].off)
        FOMap.busy, FOMap.overlayKey = false, nil
        FOMap.requestLayer("crops", state.filter)
        out.layerShows = seen ~= nil and seen[key] == true
        gen.generateFruitTypeOverlay = nil
        -- MAP-023 the farmlands legend
        view = SPM.open("farmlands")
        out.farmlands = SPM.texts(view.map.legend, 2)
        local c1 = farms[1]:getColor()
        local lc = view.map.legend[2].color
        out.farmColor = type(lc) == "table" and lc[1] == c1[1] and lc[2] == c1[2] and lc[3] == c1[3]
        return out
    """)
    check(out.legend == out.want and out.allCount > len(out.want.split("|")) and out.colorsOk,
          "MAP-021 the Crops legend lists only crops growing on some field, in the layer's colors", f"{out.legend} vs {out.want}")
    check(out.hidden == "false" and out.off == "true" and out.dimmed and out.layerHides,
          "MAP-022 clicking a legend entry hides that crop on the map; the entry is dimmed", f"{out.hidden} {out.off} {out.dimmed}")
    check(out.shown == "nil|false" and out.layerShows, "MAP-022 clicking it again shows it", out.shown)
    check(out.farmlands == "Green Acres  (" + T("fld_ownerYou") + ")|" + FARM2 + "|" + T("ui_forSale") and out.farmColor,
          "MAP-023 the Farmlands legend lists every farm in its color, yours marked, and land for sale", out.farmlands)

    out = ev(r"""
        local out = {}
        local T, F = FarmOps.text, FarmOps
        local function rowsOk(view)
            for _, row in ipairs(view.rows) do
                local info = FOFields.byId(row.fieldId)
                if row.cells.field ~= FOFields.displayName(info) or row.cells.crop ~= (info.crop and info.crop.title or "-")
                    or row.cells.state ~= info.growthText then return false end
            end
            return true
        end
        FOMapLayers.setFilter("all")
        local view = SPM.open("crops")
        out.all = SPM.keys(view)
        out.wantAll = SPM.ids(FOFields.getAll())
        out.cellsOk = rowsOk(view)
        FOMapLayers.setFilter("own")
        view = SPM.open("growth")
        out.own = SPM.keys(view)
        out.wantOwn = SPM.ids(FOFields.getOwn(true))
        view = SPM.open("farmlands")
        out.ownFarmlands = SPM.keys(view)
        FOMapLayers.setFilter("all")
        -- MAP-025 the tiles of each layer, then fields shown and zoom
        local own = FOFields.getOwn()
        local crops, area = {}, {}
        local ready, growing, empty, lime, weeds, fert = 0, 0, 0, 0, 0, 0
        for _, i in ipairs(own) do
            if i.crop ~= nil then
                crops[i.crop.title] = true
                area[i.crop.title] = (area[i.crop.title] or 0) + i.areaHa
            end
            if i.growthKind == "ready" or i.growthKind == "prepare" then ready = ready + 1
            elseif i.growthKind == "growing" then growing = growing + 1
            elseif i.crop == nil then empty = empty + 1 end
            if i.needsLime then lime = lime + 1 end
            if i.hasWeeds then weeds = weeds + 1 end
            if i.spray < i.sprayMax then fert = fert + 1 end
        end
        local top, topHa = nil, 0
        for t, ha in pairs(area) do if ha > topHa then top, topHa = t, ha end end
        local ownHa, forSale = 0, 0
        for _, i in ipairs(FOFields.getAll()) do
            if i.isOwn then ownHa = ownHa + i.areaHa end
            if (i.ownerFarmId or 0) == 0 then forSale = forSale + 1 end
        end
        local n = #FOFields.getAll()
        local tail = "#" .. T("map_kpiShown") .. "=" .. n .. "#" .. T("map_kpiZoom") .. "=1x"
        out.crops = SPM.kpis(SPM.open("crops"))
        out.wantCrops = T("map_kpiCrops") .. "=" .. F.count(crops) .. "#" .. T("map_kpiTopCrop") .. "=" .. top .. tail
        out.growth = SPM.kpis(SPM.open("growth"))
        out.wantGrowth = T("fld_kpiReady") .. "=" .. ready .. "#" .. T("fld_kpiGrowing") .. "=" .. growing .. "#"
            .. T("map_kpiEmpty") .. "=" .. empty .. tail
        out.soil = SPM.kpis(SPM.open("soil"))
        out.wantSoil = T("fld_kpiLime") .. "=" .. lime .. "#" .. T("fld_kpiWeeds") .. "=" .. weeds .. "#" .. T("map_kpiFert") .. "=" .. fert .. tail
        out.farmlands = SPM.kpis(SPM.open("farmlands"))
        out.wantFarmlands = T("fld_kpiOwned") .. "=" .. F.formatArea(ownHa, 1) .. "#" .. T("fld_kpiForSale") .. "=" .. forSale .. tail
        out.shownSub = SPM.open("crops").kpis[3].sub == FOMapLayers.filterText("all")
        -- MAP-026 the field under a click
        local meadow
        for _, i in ipairs(FOFields.getAll()) do if i.isCustom then meadow = i end end
        local function at(x, z) local i = FOMap.fieldAt(x, z) return i ~= nil and tostring(i.id) or "nil" end
        out.pick = at(250, 150) .. " " .. at(-300, -100) .. " " .. at(150, -100) .. " " .. at(-200, -100) .. " " .. at(-250, 100)
            .. " " .. at(0, 900)
        out.wantPick = tostring(meadow.id) .. " 2 4 2 3 nil"
        -- 150 m: a point 149 m from field 3's center picks it, 151 m doesn't
        out.near = at(-150, 100 - 149) .. "|" .. at(-150 - 151, 100)
        local view2 = SPM.open("crops")
        out.viewPick = tostring(view2.map.pick(-300, -100))
        return out
    """)
    check(out.all == out.wantAll and out.cellsOk, "MAP-024 the list shows the fields the filter lets through with field, crop "
          "and state", f"{out.all} vs {out.wantAll}")
    check(out.own == out.wantOwn and out.ownFarmlands == out.wantOwn, "MAP-024 the filter own fields leaves the others out of "
          "the list, on every layer", f"{out.own} {out.ownFarmlands} vs {out.wantOwn}")
    check(out.crops == out.wantCrops and out.shownSub, "MAP-025 Crops tiles: number of crops, biggest crop by area, fields shown, "
          "zoom", f"{out.crops} vs {out.wantCrops}")
    check(out.growth == out.wantGrowth, "MAP-025 Growth tiles: fields ready, growing, empty", f"{out.growth} vs {out.wantGrowth}")
    check(out.soil == out.wantSoil, "MAP-025 Soil tiles: fields needing lime, weeds, fertilizer", f"{out.soil} vs {out.wantSoil}")
    check(out.farmlands == out.wantFarmlands, "MAP-025 Farmlands tiles: owned area, land for sale",
          f"{out.farmlands} vs {out.wantFarmlands}")
    check(out.pick == out.wantPick and out.viewPick == "2",
          "MAP-026 a click selects an own drawn field by its outline, else the field of the farmland there, else the nearest "
          "field center", f"{out.pick} vs {out.wantPick}")
    check(out.near == "3|nil", "MAP-026 the nearest field center counts within 150 m", out.near)

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-040 / 042 / 043 / 044 the field card
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        local view = SPM.open("crops")
        local s = SPM.screen()
        local row = SPM.row(view, 2)
        local card = view.detail(row, s.ctx)
        local fd = FOFields.detail(FOFields.byId(2), s.ctx)
        out.same = SPM.labels(card.lines) == SPM.labels(fd.lines) and card.title == fd.title and card.notes == fd.notes
        out.own = SPM.texts(card.actions)
        out.plan = SPM.run(card.actions[2], row)
        view = SPM.open("crops")
        out.details = SPM.run(card.actions[3], row)
        -- not farmed
        FOFields.setNotFarmed(FOFields.byId(2), true)
        view = SPM.open("crops")
        card = view.detail(SPM.row(view, 2), s.ctx)
        out.notFarmed = SPM.texts(card.actions)
        FOFields.setNotFarmed(FOFields.byId(2), false)
        -- a field nobody owns
        view = SPM.open("crops")
        local r8 = SPM.row(view, 8)
        card = view.detail(r8, s.ctx)
        out.sale = SPM.texts(card.actions)
        out.wantSale = T("map_teleport") .. "|" .. T("map_buyFor", F.formatMoney(fields[8].farmland.price))
        out.buy = SPM.run(card.actions[2], r8)
        -- another farm's field: only Teleport
        view = SPM.open("crops")
        out.other = SPM.texts(view.detail(SPM.row(view, 7), s.ctx).actions)
        return out
    """)
    check(out.same, "MAP-040 the map's field card shows the field's details as in the Fields module")
    check(out.own == "|".join([T("map_teleport"), T("fld_planCrop"), T("ui_details")]),
          "MAP-040, MAP-042 an own field's card: Teleport, Plan crop, Details", out.own)
    check(out.plan == "plan/plan/2" and out.details == "fields/list/2",
          "MAP-042 Plan crop opens the Crop plan at the field, Details Fields > Field list", f"{out.plan} {out.details}")
    check(out.notFarmed == "|".join([T("map_teleport"), T("fld_farmAgain"), T("ui_details")]),
          "MAP-043 a field marked not farmed offers Farm it again and Details", out.notFarmed)
    check(out.sale == out.wantSale and out.buy == "fields/farmlands/8",
          "MAP-044 a field nobody owns offers Buy for its price, which opens Fields > Farmlands at that field",
          f"{out.sale} {out.buy}")
    check(out.other == T("map_teleport"), "MAP-044 another farm's field offers no Buy", out.other)
    lua.execute("FOScreen.open('map', 'crops')")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-060 to MAP-069 legend pages and overlays
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T = FarmOps.text
        local out = {}
        local function cycle(tab, prepare)
            SPM.page("legend")
            SPM.open(tab)
            if prepare then prepare() end
            local s = SPM.screen()
            s:rebuild(false)
            local seen = {}
            for _ = 1, 3 do
                local legend = s.view.map.legend
                seen[#seen + 1] = FOMapLayers.legendPage .. ":" .. legend[1].text .. ":" .. tostring(s.view.map.legendTitle)
                s:onClickLegend1()
            end
            seen[#seen + 1] = FOMapLayers.legendPage
            return table.concat(seen, "#")
        end
        local function want(legendTitle)
            return "legend:" .. T("map_pageNext", T("map_page_overlays")) .. ":" .. legendTitle .. "#overlays:"
                .. T("map_pageNext", T("map_page_filter")) .. ":" .. T("map_overlaysTitle") .. "#filter:"
                .. T("map_pageNext", T("map_page_legend")) .. ":" .. T("map_filterTitle") .. "#legend"
        end
        out.bad = {}
        for _, tab in ipairs({"crops", "growth", "soil", "farmlands"}) do
            local got = cycle(tab)
            if got ~= want(T("map_legend_" .. tab)) then out.bad[#out.bad + 1] = tab .. ": " .. got end
        end
        if cycle("machines") ~= want(T("ui_legend")) then out.bad[#out.bad + 1] = "machines" end
        if cycle("pins") ~= want(T("map_pinsTitle")) then out.bad[#out.bad + 1] = "pins" end
        local got = cycle("objects", function() SPM.state().view = "map" end)
        if got ~= want(T("map_objectsLegend")) then out.bad[#out.bad + 1] = "objects: " .. got end
        SPM.open("objects")
        SPM.state().view = "list"
        out.bad = table.concat(out.bad, " | ")
        SPM.page("legend")
        return out
    """)
    check(out.bad == "", "MAP-060 the legend of every map tab has three pages, legend, overlays and field filter; its first "
          "entry goes to the next page", out.bad)

    out = ev(r"""
        local T = FarmOps.text
        local out = {}
        local ids, defaults = {}, {}
        for _, t in ipairs(FOMapLayers.TOGGLES) do
            ids[#ids + 1] = t.id
            defaults[#defaults + 1] = t.id .. "=" .. tostring(FOSettings.byKey[t.key].default)
        end
        out.ids = table.concat(ids, ",")
        out.defaults = table.concat(defaults, ",")
        -- a new player's settings: every switch at its default
        local fresh = {}
        local defaults = FOSettings.defaults()
        for _, t in ipairs(FOMapLayers.TOGGLES) do
            FarmOps.settings[t.key] = defaults[t.key]
            fresh[#fresh + 1] = t.id .. "=" .. tostring(FOMapLayers.isOn(t.id))
        end
        out.fresh = table.concat(fresh, ",")
        SPM.page("overlays")
        local view = SPM.open("crops")
        local items = view.map.legend
        local texts, offs = {}, {}
        for i = 2, 10 do texts[#texts + 1] = items[i].text offs[#offs + 1] = tostring(items[i].off) end
        out.texts = table.concat(texts, "|")
        out.offs = table.concat(offs, ",")
        out.measure = items[11].text
        -- MAP-062 a switch is the player's own setting, kept between sessions; so is the filter
        local s = SPM.screen()
        s:onClickLegend4()   -- field areas
        out.areasOn = tostring(FOMapLayers.isOn("areas")) .. "|" .. tostring(FarmOps.settings.mapShowAreas)
        FOMapLayers.setFilter("own")
        FOSettings.save()
        FarmOps.settings = nil
        FOSettings.load()
        out.kept = tostring(FOMapLayers.isOn("areas")) .. "|" .. tostring(FOMapLayers.getFilter())
        SPM.open("crops")
        s:onClickLegend4()
        out.areasOff = tostring(FOMapLayers.isOn("areas"))
        FOMapLayers.setFilter("all")
        FOSettings.save()
        -- MAP-063 a switch the tab decides itself is left off its overlay page
        local function has(tab, id, prepare)
            SPM.page("overlays")
            SPM.open(tab)
            if prepare then prepare() SPM.screen():rebuild(false) end
            for _, item in ipairs(SPM.screen().view.map.legend) do
                if item.text == T("map_ov_" .. id) then return true end
            end
            return false
        end
        out.forced = tostring(has("machines", "machines")) .. tostring(has("pins", "pins"))
            .. tostring(has("objects", "buildings", function() SPM.state().view = "map" end))
        out.notForced = tostring(has("machines", "pins")) .. tostring(has("pins", "machines"))
            .. tostring(has("objects", "pins")) .. tostring(has("crops", "machines"))
        SPM.state().view = "list"
        SPM.page("legend")
        return out
    """)
    check(out.ids == "borders,numbers,areas,ownership,buildings,machines,pins,attention,active"
          and out.defaults == "borders=true,numbers=true,areas=false,ownership=false,buildings=true,machines=false,pins=true,"
                              "attention=true,active=true"
          and out.fresh == out.defaults,
          "MAP-061 the overlays page switches field borders (on), numbers (on), areas (off), ownership (off), buildings (on), "
          "machines (off), pins (on), needs attention (on) and work going on now (on)", f"{out.ids} {out.defaults} {out.fresh}")
    want_texts = "|".join(T("map_ov_" + i) for i in out.ids.split(","))
    check(out.texts == want_texts and out.offs == "false,false,true,true,false,true,false,false,false"
          and out.measure == T("map_measureOff"),
          "MAP-061 the overlays page lists the switches with their state, then Measure", f"{out.texts} {out.offs}")
    check(out.areasOn == "true|true" and out.kept == "true|own" and out.areasOff == "false",
          "MAP-062 the switches and the filter are the player's own settings, kept between sessions",
          f"{out.areasOn} {out.kept} {out.areasOff}")
    check(out.forced == "falsefalsefalse" and out.notForced == "truetruetruetrue",
          "MAP-063 a switch the tab decides itself is left off its overlays page (Machines: machines, Pins: pins, Objects: "
          "buildings)", f"{out.forced} {out.notForced}")

    # MAP-066 needs attention; MAP-068 field areas and labels (what the map draws)
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        local U = FOMapLayers.urgentNeed
        out.threshold = FOMapLayers.URGENT
        out.t59 = U({isOwn = true, topNeed = {key = "lime", priority = 59}}) == nil
        out.t60 = U({isOwn = true, topNeed = {key = "weed", priority = 60}}) ~= nil
        out.other = U({isOwn = false, topNeed = {key = "weed", priority = 90}}) == nil
        FOMapLayers.setFilter("all")
        SPM.page("legend")
        local view = SPM.open("crops")
        local f2 = FOFields.byId(2)
        local need = FOMapLayers.urgentNeed(f2)
        out.need2 = need ~= nil and need.key or "-"
        local needText = FOFields.needText(need)
        local urgentTexts = {}
        for _, i in ipairs(FOFields.getOwn()) do
            local n = FOMapLayers.urgentNeed(i)
            if n ~= nil then urgentTexts[FOFields.needText(n)] = true end
        end
        -- zoom 1, nothing selected: no job names
        FOMap.resetView()
        local drawn = SPM.draw(nil)
        local any = false
        for text in pairs(urgentTexts) do if SPM.drewText(drawn, text) then any = true end end
        out.zoom1 = any
        -- selected: its job is named
        out.selected = SPM.drewText(SPM.draw(SPM.row(view, 2)), needText)
        -- from zoom 3
        FOMap.zoomIndex = 4
        FOMap.centerX, FOMap.centerZ = f2.x, f2.z
        out.zoom3 = SPM.drewText(SPM.draw(nil), needText)
        FarmOps.settings.mapShowAttention = false
        SPM.open("crops")
        out.off = SPM.drewText(SPM.draw(nil), needText)
        FarmOps.settings.mapShowAttention = true
        FOMap.resetView()
        -- MAP-068 field areas under the numbers; the label of field 3 under its number in its color
        view = SPM.open("crops")
        local area2 = F.formatArea(f2.areaHa, 1)
        out.areasDefault = SPM.drewText(SPM.draw(nil), area2)
        FarmOps.settings.mapShowAreas = true
        view = SPM.open("crops")
        drawn = SPM.draw(nil)
        out.areasOn = SPM.drewText(drawn, area2)
        local f3 = FOFields.byId(3)
        out.label3 = tostring(f3.label) .. "|" .. tostring(f3.labelColor)
        out.labelDrawn = SPM.drewIn(drawn, f3.label, f3.labelColor)
        out.numberDrawn = SPM.drewIn(drawn, f3.name, f3.labelColor)
        -- every field number shown gets its area (other farms' fields too: the filter shows them)
        local missing = {}
        for _, i in ipairs(FOFields.getOwn(true)) do
            if not SPM.drewText(drawn, F.formatArea(i.areaHa, 1)) then missing[#missing + 1] = tostring(i.id) end
        end
        out.missing = table.concat(missing, ",")
        FarmOps.settings.mapShowAreas = false
        FarmOps.settings.mapShowNumbers = false
        SPM.open("crops")
        out.noNumbers = SPM.drewText(SPM.draw(nil), area2)
        FarmOps.settings.mapShowNumbers = true
        return out
    """)
    check(out.threshold == 60 and out.t59 and out.t60 and out.other,
          "MAP-066 needs attention marks own fields whose most urgent job has priority 60 or more",
          f"{out.threshold} {out.t59} {out.t60} {out.other}")
    check(not out.zoom1 and out.selected and out.zoom3 and not out.off,
          "MAP-066 the job is named from zoom 3 or when the field is selected (and only with the overlay on)",
          f"zoom1={out.zoom1} selected={out.selected} zoom3={out.zoom3} off={out.off}")
    check(not out.areasDefault and out.areasOn and out.missing == "" and not out.noNumbers,
          "MAP-068 field areas shows the area under every field number shown (every own field at zoom 1)", f"{out.areasOn} missing={out.missing}")
    check(out.label3 == "Big field|info" and out.labelDrawn and out.numberDrawn,
          "MAP-068 a field's label from Areas shows under its number in the label's color", f"{out.label3} {out.labelDrawn}")

    # MAP-067 work going on now
    out = ev(r"""
        local out = {}
        local M = fakeMachines
        local function active()
            FOData.invalidate("map.activeWork")
            local byField = FOMapLayers.getActiveWork().byField
            local ids = {}
            for id, e in pairs(byField) do ids[#ids + 1] = tostring(id) .. (e.ai and "ai" or "") end
            table.sort(ids)
            return table.concat(ids, ",")
        end
        -- the combine on field 1 runs with a helper; the player's tractor on field 2 pulls a cultivator that does nothing
        -- (the game's Vehicle:getChildVehicles lists a machine and its implements; the fake tractor gets it here)
        M.fendt.getChildVehicles = function() return {M.fendt, M.karat} end
        out.base = active()
        M.karat.getIsTurnedOn = function() return true end
        out.turnedOn = active()
        M.karat.getIsTurnedOn = nil
        M.karat.getIsLowered = function() return true end
        M.fendt.getLastSpeed = function() return 0 end
        out.loweredStill = active()
        M.fendt.getLastSpeed = function() return 6 end
        out.loweredMoving = active()
        -- nobody drives it: no work
        M.fendt.spec_enterable.isControlled = false
        out.parked = active()
        M.fendt.spec_enterable.isControlled = true
        M.karat.getIsLowered = nil
        M.fendt.getLastSpeed = nil
        M.fendt.getChildVehicles = nil
        out.restored = active()
        return out
    """)
    check(out.base == "1ai", "MAP-067 work going on now: a helper working on an own field (not another farm's helper)", out.base)
    check(out.turnedOn == "1ai,2" and out.loweredMoving == "1ai,2" and out.loweredStill == "1ai" and out.parked == "1ai"
          and out.restored == "1ai",
          "MAP-067 a player driving with an implement turned on, or lowered while moving, marks the field",
          f"{out.turnedOn} {out.loweredStill} {out.loweredMoving} {out.parked}")

    # MAP-069 at most 18 legend entries
    out = ev(r"""
        local legendFor = FOMap.legendFor
        FOMap.legendFor = function()
            local list = {}
            for i = 1, 30 do list[i] = {key = i, text = "entry " .. i, color = {1, 1, 1}} end
            return list
        end
        SPM.page("legend")
        local view = SPM.open("crops")
        FOMap.legendFor = legendFor
        local n = #view.map.legend
        SPM.open("crops")
        return {n = n, last = view.map.legend[n].text}
    """)
    check(out.n == 18 and out.last == "entry 17", "MAP-069 the legend shows at most 18 entries", f"{out.n} {out.last}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-080 to MAP-084 the field filter
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T = FarmOps.text
        local L = FOMapLayers
        local out = {}
        L.setFilter("all")
        L.filterCrop = nil
        SPM.page("filter")
        local view = SPM.open("crops")
        local choices = L.cropChoices()
        local titles = {}
        for _, c in ipairs(choices) do titles[#titles + 1] = c.title end
        out.choices = table.concat(titles, ",")
        local present = {}
        for _, i in ipairs(FOFields.getAll()) do if i.crop ~= nil then present[i.crop.title] = true end end
        local sorted = {}
        for t in pairs(present) do sorted[#sorted + 1] = t end
        table.sort(sorted, function(a, b) return string.lower(a) < string.lower(b) end)
        out.wantChoices = table.concat(sorted, ",")
        local want = {}
        for _, f in ipairs(L.FILTERS) do
            local crop = f == "crop" and choices[1].name or nil
            local n = 0
            for _, i in ipairs(FOFields.getAll()) do if L.matches(i, f, crop) then n = n + 1 end end
            want[#want + 1] = T("map_filterCount", L.filterText(f, crop), n)
        end
        out.filterItems = SPM.texts(view.map.legend, 2)
        out.wantFilterItems = table.concat(want, "|") .. "|" .. T("map_filterHint")
        local nOwn, nWork = 0, 0
        for _, i in ipairs(FOFields.getAll()) do
            if i.isOwn then nOwn = nOwn + 1 end
            if i.isOwn and #i.needs > 0 then nWork = nWork + 1 end
        end
        out.counts = nOwn .. "|" .. nWork
        -- choosing one crop, then again: the next crop by name
        local s = SPM.screen()
        s:onClickLegend5()
        out.first = tostring(L.getFilter()) .. ":" .. tostring(select(2, L.getFilter()))
        s:onClickLegend5()
        out.second = tostring(select(2, L.getFilter()))
        out.wantFirst = "crop:" .. choices[1].name
        out.wantSecond = choices[2].name
        -- the crop filter's rows: only fields with that crop
        view = SPM.open("crops")
        local ok = #view.rows > 0
        for _, row in ipairs(view.rows) do
            local i = FOFields.byId(row.fieldId)
            if i.crop == nil or i.crop.name ~= choices[2].name then ok = false end
        end
        out.cropRows = ok
        -- no field with a crop: the filter shows all fields
        local getAll = FOFields.getAll
        local bare = {}
        for _, i in ipairs(getAll()) do local c = {} for k, v in pairs(i) do c[k] = v end c.crop = nil bare[#bare + 1] = c end
        FOFields.getAll = function() return bare end
        out.noCrop = tostring(L.getFilter())
        FOFields.getAll = getAll
        L.setFilter("all")
        L.filterCrop = nil
        -- MAP-081 the filter on every map tab: list, labels and marks
        L.setFilter("own")
        local ownIds = SPM.ids(FOFields.getOwn(true))
        local lists = {}
        for _, tab in ipairs({"crops", "growth", "soil", "farmlands", "machines", "pins"}) do
            SPM.page("legend")
            local v = SPM.open(tab)
            lists[#lists + 1] = tab .. "=" .. (SPM.ids(v.map.fieldList) == ownIds and "ok" or SPM.ids(v.map.fieldList))
                .. (v.map.veil and "v" or "") .. (v.map.labelsAll and "l" or "")
        end
        SPM.open("objects")
        SPM.state().view = "map"
        local vo = SPM.open("objects")
        lists[#lists + 1] = "objects=" .. (SPM.ids(vo.map.fieldList) == ownIds and "ok" or "?") .. (vo.map.veil and "v" or "")
        SPM.state().view = "list"
        out.lists = table.concat(lists, ",")
        -- the drawn labels leave the other fields out (zoom 2 at field 7: other farms' numbers show there)
        -- (opening a tab while zoomed in centers on its first row: zoom after opening)
        SPM.page("legend")
        SPM.open("crops")
        FOMap.zoomIndex = 3
        FOMap.centerX, FOMap.centerZ = 450, -300
        out.drawsOther = SPM.drewText(SPM.draw(nil), "7")
        L.setFilter("all")
        FOMap.resetView()
        SPM.open("crops")
        FOMap.zoomIndex = 3
        FOMap.centerX, FOMap.centerZ = 450, -300
        out.allDrawsOther = SPM.drewText(SPM.draw(nil), "7")
        FOMap.resetView()
        -- MAP-084 no field passes the filter: the card says so and names the filter
        L.setFilter("own")
        local others = {}
        for _, i in ipairs(getAll()) do if not i.isOwn then others[#others + 1] = i end end
        FOFields.getAll = function() return others end
        local v = SPM.open("crops")
        FOFields.getAll = getAll
        out.none = #v.rows .. "|" .. tostring(v.summary.title) .. "|" .. tostring(v.summary.sub)
        out.wantNone = "0|" .. T("map_noFields") .. "|" .. L.filterText("own")
        L.setFilter("all")
        SPM.page("legend")
        FOData.invalidate()
        return out
    """)
    check(out.filterItems == out.wantFilterItems, "MAP-080 the filter offers all fields, own fields, own fields needing work and one crop, "
          "each with its number of fields", f"{out.filterItems} vs {out.wantFilterItems}")
    check(out.choices == out.wantChoices and out.first == out.wantFirst and out.second == out.wantSecond and out.cropRows,
          "MAP-082 the crops are those growing on some field, by name; choosing one crop again steps to the next",
          f"{out.choices} {out.first} {out.second}")
    check(out.noCrop == "all", "MAP-082 when no field has a crop the filter shows all fields", out.noCrop)
    check(out.lists == "crops=okvl,growth=okvl,soil=okvl,farmlands=okvl,machines=okvl,pins=okvl,objects=okv",
          "MAP-081 the filter works on every map tab: the fields it leaves out are not in the list, labels or marks", out.lists)
    check(not out.drawsOther and out.allDrawsOther,
          "MAP-081 another farm's field number is not drawn while the filter shows own fields only",
          f"{out.drawsOther} {out.allDrawsOther}")
    check(out.none == out.wantNone, "MAP-084 when no field passes the filter, the card says so and names the filter", out.none)

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-100 to MAP-102 the measure tool
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local L = FOMapLayers
        local out = {}
        L.measure = {active = false, points = {}}
        SPM.page("overlays")
        local view = SPM.open("crops")
        local s = SPM.screen()
        out.noClick = view.map.onClick == nil
        s:onClickLegend11()   -- Measure
        out.active = tostring(L.measure.active)
        out.status = tostring(s.view.status)
        out.label = s.view.map.legend[11].text
        -- a map click adds a point instead of selecting a field
        local state = SPM.state()
        s:selectRowKey(1)
        local area = s.mapArea
        local sx, sy = FOMap.toScreen(area, -300, -100)
        FOMap.pick(s, area, sx, sy)
        out.points = #L.measure.points
        out.selected = tostring(state.selectedKey)
        L.measure.points = {}
        L.measureAdd(0, 0)
        L.measureAdd(100, 0)
        out.two = tostring(L.measureText())
        out.wantTwo = F.formatDistance(100)
        L.measureAdd(100, 100)
        out.three = tostring(L.measureText())
        out.wantThree = F.formatDistance(200) .. "  ·  " .. F.formatArea(0.5, 2)
        s:rebuild(false)
        local legend = s.view.map.legend
        out.text = legend[12].text
        out.undoClear = legend[13].text .. "|" .. legend[14].text
        s:onClickLegend13()   -- Undo
        out.afterUndo = #L.measure.points .. "|" .. L.measure.points[2][1]
        s:onClickLegend14()   -- Clear
        out.afterClear = #L.measure.points
        for i = 1, 65 do L.measureAdd(i, i * 2) end
        out.max = #L.measure.points .. "|" .. L.MAX_MEASURE
        L.measure = {active = false, points = {}}
        -- selecting again once it is off
        s:rebuild(false)
        FOMap.pick(s, area, sx, sy)
        out.selectAgain = tostring(state.selectedKey)
        SPM.page("legend")
        return out
    """)
    check(out.noClick and out.active == "true" and out.status == T("map_measureStatus") and out.label == T("map_measureOn"),
          "MAP-100 Measure, on the overlays page, switches measuring on; the status line says so", f"{out.active} {out.status}")
    check(out.points == 1 and out.selected == "1" and out.selectAgain == "2",
          "MAP-100 while measuring every map click adds a point instead of selecting", f"{out.points} {out.selected} {out.selectAgain}")
    check(out.two == out.wantTwo and out.three == out.wantThree and out.text == out.wantThree,
          "MAP-101 the measure shows the length of the line and, from 3 points, the area inside it", f"{out.two} {out.three}")
    check(out.undoClear == T("map_measureUndo") + "|" + T("map_measureClear") and out.afterUndo == "2|100" and out.afterClear == 0
          and out.max == "60|60", "MAP-102 Undo removes the last point, Clear removes all; at most 60 points",
          f"{out.afterUndo} {out.afterClear} {out.max}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-120 to MAP-125 Soil and Precision Farming
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        SPM.page("legend")
        SPM.open("soil")
        local state = SPM.state()
        state.soilLayer = nil
        local s = SPM.screen()
        s:rebuild(false)
        local seq = {}
        for _ = 1, 6 do
            seq[#seq + 1] = (state.soilLayer or "game") .. ":" .. tostring(s.view.map.pfLayer) .. ":" .. s.view.map.layer
            s:onClickExtra2()
        end
        out.seq = table.concat(seq, ",")
        out.back = tostring(state.soilLayer)
        out.action = s.view.tabAction.text
        -- MAP-122 the tiles of each layer (own fields)
        local own = FOFields.getOwn()
        local function tiles(sub)
            state.soilLayer = sub
            FOData.invalidate()
            s:rebuild(false)
            return SPM.kpis(s.view)
        end
        local phSum, phN, phLow, nSum, nN, nLow, soilHa, soils = 0, 0, 0, 0, 0, 0, {}, 0
        for _, i in ipairs(own) do
            local pf = i.pf
            if pf ~= nil and pf.ph ~= nil then
                phSum, phN = phSum + pf.ph, phN + 1
                if pf.ph < pf.phOptimal - 0.2 then phLow = phLow + 1 end
            end
            if pf ~= nil and pf.nitrogen ~= nil then
                nSum, nN = nSum + pf.nitrogen, nN + 1
                if pf.nitrogen < pf.nitrogenTarget then nLow = nLow + 1 end
            end
            if pf ~= nil and pf.soilName ~= nil then
                if soilHa[pf.soilName] == nil then soils = soils + 1 end
                soilHa[pf.soilName] = (soilHa[pf.soilName] or 0) + i.areaHa
            end
        end
        local tail = "#" .. T("map_kpiShown") .. "=" .. #FOMapLayers.filteredFields() .. "#" .. T("map_kpiZoom") .. "=1x"
        out.ph = tiles("ph")
        out.wantPh = T("map_kpiPhAvg") .. "=" .. string.format("%.1f", phSum / phN) .. "#" .. T("map_kpiPhLow") .. "=" .. phLow .. tail
        out.n = tiles("nitrogen")
        out.wantN = T("map_kpiNAvg") .. "=" .. T("map_kgN", tostring(math.floor(nSum / nN + 0.5))) .. "#" .. T("map_kpiNLow") .. "=" .. nLow .. tail
        local top, topHa = nil, 0
        for name, ha in pairs(soilHa) do if ha > topHa then top, topHa = name, ha end end
        out.soil = tiles("soilType")
        out.wantSoil = T("map_kpiMainSoil") .. "=" .. top .. "#" .. T("map_kpiSoilTypes") .. "=" .. soils .. tail
        local ySum, yN, best, bestY = 0, 0, nil, 0
        for _, i in ipairs(own) do
            local y = FOPF.farmlandYield(i.farmlandId)
            if y ~= nil then
                ySum, yN = ySum + y, yN + 1
                if y > bestY then best, bestY = i, y end
            end
        end
        out.yieldTiles = tiles("yield")
        out.wantYield = T("map_kpiYieldAvg") .. "=" .. F.formatPercent(ySum / yN) .. "#" .. T("map_kpiYieldBest") .. "="
            .. FOFields.displayName(best) .. tail
        out.yieldSub = s.view.kpis[2].sub == F.formatPercent(bestY)
        local done, none, cost = 0, 0, 0
        for _, i in ipairs(own) do
            local st = FOPF.sampleState(i)
            if st ~= nil and st.sampled + st.lab >= 0.95 then done = done + 1
            elseif st ~= nil then none = none + 1 cost = cost + (FOPF.soilTest(i).price or 0) end
        end
        out.samples = tiles("samples")
        out.wantSamples = T("map_kpiSampled") .. "=" .. done .. "#" .. T("map_kpiUnsampled") .. "=" .. none .. "#"
            .. T("map_kpiSampleCost") .. "=" .. (cost > 0 and F.formatMoney(cost) or "-") .. tail
        out.sampleMix = done .. "|" .. none
        -- MAP-123 the legend bands
        local function legend(sub)
            state.soilLayer = sub
            s:rebuild(false)
            return SPM.texts(s.view.map.legend, 2)
        end
        out.legendPh = legend("ph")
        out.legendN = legend("nitrogen")
        out.legendYield = legend("yield")
        out.legendSamples = legend("samples")
        -- MAP-125 the card on a PF layer
        state.soilLayer = "ph"
        s:rebuild(false)
        local view = s.view
        local own2 = view.detail(SPM.row(view, 2), s.ctx)
        out.ownCard = SPM.labels(own2.lines)
        local other = view.detail(SPM.row(view, 7), s.ctx)
        out.otherCard = SPM.labels(other.lines)
        local f2 = FOFields.byId(2)
        out.phValue = own2.lines[3].value == T("map_pfPhValue", f2.pf.ph, f2.pf.phOptimal)
        out.nValue = own2.lines[4].value == T("map_pfNValue", math.floor(f2.pf.nitrogen + 0.5), math.floor(f2.pf.nitrogenTarget + 0.5))
        local test = FOPF.soilTest(f2)
        out.price = own2.lines[7].value == T("map_pfTestPriceValue", F.formatMoney(test.price), test.samples)
        -- MAP-121 without Precision Farming: the tile, the legend and the card say it is off
        FarmOps.settings.usePrecisionFarming = false
        FOData.invalidate()
        s:rebuild(false)
        local k = s.view.kpis[1]
        out.offTile = tostring(k.label) .. "=" .. tostring(k.value)
        out.offLegend = s.view.map.legend[2].text
        out.offCard = tostring(s.view.summary.title) .. "|" .. tostring(s.view.summary.notes)
        out.offStatus = s.view.status
        FarmOps.settings.usePrecisionFarming = SPM.savedSettings.usePrecisionFarming
        state.soilLayer = nil
        FOData.invalidate()
        return out
    """)
    check(out.seq == "game:nil:soil,ph:ph:none,nitrogen:nitrogen:none,soilType:soilType:none,yield:yield:none,samples:samples:none"
          and out.back == "game" and out.action == T("map_soilShow", T("map_soil_ph")),
          "MAP-120 on Soil, Extra 2 cycles the layer: the game's soil layer, pH, nitrogen, soil type, yield potential and soil "
          "samples", f"{out.seq} {out.back}")
    check(out.ph == out.wantPh, "MAP-122 pH tiles: average and fields more than 0.2 under their optimum", f"{out.ph} vs {out.wantPh}")
    check(out.n == out.wantN, "MAP-122 nitrogen tiles: average and fields under target", f"{out.n} vs {out.wantN}")
    check(out.soil == out.wantSoil, "MAP-122 soil type tiles: main soil type by area and number of types", f"{out.soil} vs {out.wantSoil}")
    check(out.yieldTiles == out.wantYield and out.yieldSub, "MAP-122 yield tiles: average and best yield potential",
          f"{out.yieldTiles} vs {out.wantYield}")
    check(out.samples == out.wantSamples and out.sampleMix != "0|0",
          "MAP-122 sample tiles: sampled fields, unsampled fields and the cost to sample them", f"{out.samples} vs {out.wantSamples}")
    kg = lambda b: T("map_kgN", b)
    check(out.legendPh == "pH < 5.5|pH 5.5 - 6.0|pH 6.0 - 6.5|pH 6.5 - 7.0|pH > 7.2|" + T("map_pfNeedsSample"),
          "MAP-123 the pH legend runs from under 5.5 to over 7.2", out.legendPh)
    check(out.legendN == "|".join(kg(b) for b in ["< 40", "40 - 80", "80 - 120", "120 - 160", "160 - 220", "> 220"])
          + "|" + T("map_pfNeedsSample"), "MAP-123 the nitrogen legend runs from under 40 to over 220 kg", out.legendN)
    check(out.legendYield.startswith("< 85 %|85 - 95 %|95 - 105 %|105 - 115 %|> 115 %"),
          "MAP-123 the yield legend runs from under 85 % to over 115 %", out.legendYield)
    check(out.legendSamples == "|".join(T(k) for k in ["map_samplesNone", "map_samplesOld", "map_samplesLegendFew",
                                                        "map_samplesLegendFresh", "map_samplesLab"]),
          "MAP-123 the samples legend: none, old, few, fresh and in the lab", out.legendSamples)
    check(out.ownCard == "|".join(T(k) for k in ["fld_crop", "map_pfSoilType", "map_pfPh", "map_pfN", "map_pfYield",
                                                  "map_pfSamples", "map_pfTestPrice"]) and out.phValue and out.nValue and out.price,
          "MAP-125 the PF card of an own field: crop, soil type, pH against the optimum, nitrogen against the target, yield "
          "potential, sample state and sampling price", out.ownCard)
    check(out.otherCard == "|".join(T(k) for k in ["fld_crop", "map_pfSoilType", "map_pfYield"]),
          "MAP-125 another farm's field: no pH, nitrogen, samples or price", out.otherCard)
    check(out.offTile == T("map_kpiPf") + "=" + T("ui_off") and out.offLegend == T("map_pfOff")
          and out.offCard == T("map_pfOffTitle") + "|" + T("map_pfOff") and out.offStatus == T("map_pfOff"),
          "MAP-121 without Precision Farming its layers say it is off, in the tile, the legend and the card",
          f"{out.offTile} {out.offLegend} {out.offCard}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-003 / MAP-005 the mouse; MAP-041 teleport
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local out = {}
        local B = Input
        SPM.page("legend")
        local view = SPM.open("crops")
        local s = SPM.screen()
        local area = s.mapArea
        FOMap.resetView()
        -- the wheel zooms at the mouse: the point under it stays where it is
        local sx, sy = FOMap.toScreen(area, -300, -100)
        FOMap.mouseEvent(s, area, sx, sy, true, false, B.MOUSE_BUTTON_WHEEL_UP)
        FOMap.mouseEvent(s, area, sx, sy, true, false, B.MOUSE_BUTTON_WHEEL_UP)
        local wx, wz = FOMap.toWorld(area, sx, sy)
        out.wheelIn = FOMap.getZoomText() .. string.format("|%.1f,%.1f", wx, wz)
        FOMap.mouseEvent(s, area, sx, sy, true, false, B.MOUSE_BUTTON_WHEEL_DOWN)
        wx, wz = FOMap.toWorld(area, sx, sy)
        out.wheelOut = FOMap.getZoomText() .. string.format("|%.1f,%.1f", wx, wz)
        -- outside the map panel the wheel does nothing
        local used = FOMap.mouseEvent(s, area, area.absPosition[1] - 0.05, sy, true, false, B.MOUSE_BUTTON_WHEEL_UP)
        out.outside = tostring(used) .. "|" .. FOMap.getZoomText()
        -- dragging moves the map and selects nothing
        s:selectRowKey(1)
        local state = SPM.state()
        local cx, cz = FOMap.centerX, FOMap.centerZ
        local ax, ay = area.absPosition[1] + area.absSize[1] / 2, area.absPosition[2] + area.absSize[2] / 2
        FOMap.mouseEvent(s, area, ax, ay, true, false, B.MOUSE_BUTTON_LEFT)
        FOMap.mouseEvent(s, area, ax + 0.05, ay, false, false, B.MOUSE_BUTTON_LEFT)
        out.dragged = FOMap.centerX < cx and math.abs(FOMap.centerZ - cz) < 1e-6
        FOMap.mouseEvent(s, area, ax + 0.05, ay, false, true, B.MOUSE_BUTTON_LEFT)
        out.dragSelected = tostring(state.selectedKey)
        -- dragging far: the map's center stays on the map
        FOMap.mouseEvent(s, area, ax, ay, true, false, B.MOUSE_BUTTON_LEFT)
        FOMap.mouseEvent(s, area, ax + 5, ay - 5, false, false, B.MOUSE_BUTTON_LEFT)
        FOMap.mouseEvent(s, area, ax + 5, ay - 5, false, true, B.MOUSE_BUTTON_LEFT)
        local half = FOMap.getWorldSize() / 2
        out.clamped = string.format("%.0f,%.0f", FOMap.centerX, FOMap.centerZ)
        out.wantClamped = string.format("%.0f,%.0f", -half, -half)
        -- a click without dragging selects what is under the mouse
        FOMap.resetView()
        sx, sy = FOMap.toScreen(area, -300, -100)
        FOMap.mouseEvent(s, area, sx, sy, true, false, B.MOUSE_BUTTON_LEFT)
        FOMap.mouseEvent(s, area, sx, sy, false, true, B.MOUSE_BUTTON_LEFT)
        out.clickSelected = tostring(state.selectedKey)
        -- MAP-041 teleport: the field's teleport point, else its center; the window closes; in a vehicle: get out first
        local player = g_localPlayer
        local got
        player.teleportTo = function(_, x, y, z) got = string.format("%.0f,%.0f", x, z) end
        local info = FOFields.byId(2)
        view = SPM.open("crops")
        local card = view.detail(SPM.row(view, 2), s.ctx)
        card.actions[1].run(nil, s.ctx)
        out.center = tostring(got) .. "|" .. tostring(FOScreen.getIsOpen())
        out.wantCenter = string.format("%.0f,%.0f", info.x, info.z)
        info.field.teleportNode = {x = -320, z = -140}
        view = SPM.open("crops")
        got = nil
        card = view.detail(SPM.row(view, 2), s.ctx)
        card.actions[1].run(nil, s.ctx)
        out.point = tostring(got)
        info.field.teleportNode = nil
        view = SPM.open("crops")
        got = nil
        local toasts = {}
        local toast = s.ctx.toast
        s.ctx.toast = function(text) toasts[#toasts + 1] = text end
        local getVehicle = player.getCurrentVehicle
        player.getCurrentVehicle = function() return fakeMachines.fendt end
        card = view.detail(SPM.row(view, 2), s.ctx)
        card.actions[1].run(nil, s.ctx)
        player.getCurrentVehicle = getVehicle
        s.ctx.toast = toast
        player.teleportTo = nil
        out.vehicle = tostring(got) .. "|" .. tostring(toasts[1]) .. "|" .. tostring(FOScreen.getIsOpen())
        out.wantVehicle = "nil|" .. FarmOps.text("map_teleportInVehicle") .. "|true"
        FOMap.resetView()
        return out
    """)
    check(out.wheelIn == "2x|-300.0,-100.0" and out.wheelOut == "1.5x|-300.0,-100.0",
          "MAP-003 the mouse wheel zooms in and out at the mouse, keeping the point under the mouse in place",
          f"{out.wheelIn} {out.wheelOut}")
    check(out.outside == "false|1.5x", "MAP-003 the wheel outside the map panel does nothing", out.outside)
    check(out.dragged and out.dragSelected == "1", "MAP-005 dragging with the left mouse button moves the map and selects "
          "nothing", f"{out.dragged} {out.dragSelected}")
    check(out.clamped == out.wantClamped, "MAP-005 dragging never moves the map's center past the map's edge",
          f"{out.clamped} vs {out.wantClamped}")
    check(out.clickSelected == "2", "MAP-005 a click without dragging selects what is under the mouse", out.clickSelected)
    check(out.center == out.wantCenter + "|false",
          "MAP-041 Teleport puts the player on the field's center and closes the window", f"{out.center} vs {out.wantCenter}")
    check(out.point == "-320,-140", "MAP-041 Teleport uses the field's teleport point when it has one", out.point)
    check(out.vehicle == out.wantVehicle, "MAP-041 in a vehicle Teleport says to get out first", out.vehicle)

    lua.execute("SPM.restoreSettings(); FOSettings.save(); FOScreen.open('map', 'crops'); SPM = nil")



# a Lua error here must not stop the other check files: it fails this file's run instead
try:
    _spec_map()
except Exception as error:  # noqa: BLE001
    check(False, "spec_map.py runs to the end", str(error).splitlines()[0][:300])
