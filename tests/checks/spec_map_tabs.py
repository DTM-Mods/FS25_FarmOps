# Map module, part 2 (docs/specs/map.md MAP-141 to MAP-207): the tabs Machines, Pins, Areas and Objects, with the fakes
# of tests/fake/machines.lua, areas.lua, map.lua, market.lua, animals.lua and storage.lua. Runs inside
# tests/test_offline.py with its globals (lua, check, ...). Everything added here (pins, area entries, placeables) is
# taken away again before the next check.


def _spec_map_tabs():
    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    T = lambda key, *a: lua.eval("FarmOps.text")(key, *a)
    FARM2 = lua.eval("farms[2].name")  # the other farm of the fake savegame

    lua.execute(r"""
        SPT = {}
        function SPT.screen() return FOScreen.instance end
        function SPT.open(tab, rowKey)
            FOData.invalidate()
            FOScreen.open("map", tab, rowKey)
            return FOScreen.instance.view
        end
        function SPT.state()
            local s = FOScreen.instance
            return s:getTabState(s.module, s.tab)
        end
        function SPT.row(view, key)
            for _, row in ipairs(view.rows or {}) do
                if row.key == key then return row end
            end
        end
        function SPT.keys(view)
            local out = {}
            for _, row in ipairs(view.rows or {}) do out[#out + 1] = tostring(row.key) end
            return table.concat(out, " ")
        end
        function SPT.texts(items, from)
            local out = {}
            for i = from or 1, #(items or {}) do out[#out + 1] = tostring(items[i].text) end
            return table.concat(out, "|")
        end
        function SPT.labels(lines)
            local out = {}
            for _, l in ipairs(lines or {}) do out[#out + 1] = tostring(l.label) end
            return table.concat(out, "|")
        end
        function SPT.line(lines, label)
            for _, l in ipairs(lines or {}) do if l.label == label then return l end end
        end
        function SPT.go()
            local s = FOScreen.instance
            local state = s:getTabState(s.module, s.tab)
            return s.module.id .. "/" .. s.tab.id .. "/" .. tostring(state.selectedKey)
        end
        -- toasts of the window's context, newest last
        SPT.toasts = {}
        function SPT.captureToasts()
            SPT.toasts = {}
            local s = FOScreen.instance
            SPT.toastFn = s.toast
            s.toast = function(self, text, color) SPT.toasts[#SPT.toasts + 1] = tostring(text) SPT.toastFn(self, text, color) end
        end
        function SPT.releaseToasts()
            if SPT.toastFn ~= nil then FOScreen.instance.toast = SPT.toastFn end
            SPT.toastFn = nil
        end
        function SPT.lastToast() return SPT.toasts[#SPT.toasts] end
        FOMapLayers.legendPage = "legend"
        FOMap.resetView()
    """)

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-144 / 142 / 143 Machines
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        local view = SPT.open("machines")
        local s = SPT.screen()
        local px, pz = F.getPlayerPosition()
        local want, bad = {}, {}
        for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
            if v.getOwnerFarmId ~= nil and v:getOwnerFarmId() == 1 and v.rootNode ~= nil and v.spec_pallet == nil
                and v.spec_bigBag == nil and v.propertyState ~= VehiclePropertyState.MISSION
                and (v.getAttacherVehicle == nil or v:getAttacherVehicle() == nil) then
                want[#want + 1] = "v" .. tostring(v:getUniqueId())
            end
        end
        -- the Fleet's machines (without the attached ones): the same list
        local fleet = {}
        for _, e in ipairs(FOFleet.getAll()) do
            if e.vehicle.getAttacherVehicle == nil or e.vehicle:getAttacherVehicle() == nil then
                fleet[#fleet + 1] = "v" .. tostring(e.vehicle:getUniqueId())
            end
        end
        table.sort(fleet)
        out.fleet = table.concat(fleet, ",")
        -- a big bag and a machine borrowed for a contract of the farm: not on the list, not drawn
        local bigBag, borrowed
        for _, v in ipairs(g_currentMission.vehicleSystem.vehicles) do
            if v.spec_bigBag ~= nil and v:getOwnerFarmId() == 1 then bigBag = v end
        end
        borrowed = fakeMachines.borrowed
        out.hasBigBag = bigBag ~= nil and borrowed ~= nil and borrowed:getOwnerFarmId() == 1
        out.leftOut = tostring(SPT.row(view, "v" .. tostring(bigBag and bigBag:getUniqueId())) ~= nil) .. tostring(SPT.row(view, "v" .. borrowed:getUniqueId()) ~= nil)
            .. tostring(FOMap.isMapMachine(bigBag, 1)) .. tostring(FOMap.isMapMachine(borrowed, 1))
            .. tostring(FOMap.isMapMachine(fakeMachines.deere, 1))
        table.sort(want)
        local got = {}
        for _, row in ipairs(view.rows) do
            got[#got + 1] = row.key
            local v = row.vehicle
            local x, _, z = getWorldTranslation(v.rootNode)
            local d = F.distance(px, pz, x, z)
            local ai = v.getIsAIActive ~= nil and v:getIsAIActive()
            local status = ai and T("map_helper") or ((v.getIsControlled ~= nil and v:getIsControlled()) and T("map_driven") or T("map_parked"))
            if row.cells.name ~= (v.getFullName ~= nil and v:getFullName() or "?") or row.cells.status.text ~= status or row.cells.distance ~= F.formatDistance(d)
                or math.abs(row.sort.distance - d) > 1e-6 then
                bad[#bad + 1] = row.key
            end
        end
        table.sort(got)
        out.got = table.concat(got, ",")
        out.want = table.concat(want, ",")
        out.bad = table.concat(bad, ",")
        out.sortKey = view.sort.key
        local M = fakeMachines
        local function has(v) return SPT.row(view, "v" .. v:getUniqueId()) ~= nil end
        out.left = tostring(has(M.karat)) .. tostring(has(M.convio)) .. tostring(has(M.spreader)) .. tostring(has(M.pallet))
            .. tostring(has(M["neigh" .. "bour"]))
        out.states = SPT.row(view, "vvehicle05").cells.status.text .. "|" .. SPT.row(view, "vvehicle01").cells.status.text .. "|"
            .. SPT.row(view, "vvehicle03").cells.status.text
        -- MAP-142 clicking near a machine: the reach is 60 m / zoom + 15 m
        local plow = M.plow.rootNode
        FOMap.resetView()
        out.zoom1 = tostring(view.map.pick(plow.x + 50, plow.z))
        out.zoom1far = tostring(view.map.pick(plow.x + 80, plow.z))
        FOMap.zoomIndex = #FOMap.ZOOMS
        out.zoom12 = tostring(view.map.pick(plow.x + 50, plow.z))
        out.zoom12near = tostring(view.map.pick(plow.x + 15, plow.z))
        FOMap.resetView()
        -- MAP-143 the card
        local row = SPT.row(view, "vvehicle03")
        local card = view.detail(row, s.ctx)
        local damage = M.deere:getDamageAmount()
        out.card = SPT.labels(card.lines) .. "#" .. card.lines[1].value .. "#" .. card.lines[2].value .. "#" .. card.lines[3].value
        out.wantCard = T("fld_colState") .. "|" .. T("map_colDistance") .. "|" .. T("map_damage") .. "#" .. T("map_parked") .. "#"
            .. row.cells.distance .. "#" .. F.formatPercent(damage)
        out.action = card.actions[1].text
        card.actions[1].run(row, s.ctx)
        out.go = SPT.go()
        return out
    """)
    check(out.got == out.want and out.got == out.fleet and out.bad == "" and out.sortKey == "distance",
          "MAP-144 Machines lists the Fleet's machines (no attached ones) with name, state and distance, nearest first",
          f"{out.got} vs {out.want} vs fleet {out.fleet} bad={out.bad}")
    check(out.left == "falsefalsefalsefalsefalse", "MAP-144 no attached implements, no pallets, no other farm's machines",
          out.left)
    check(out.hasBigBag is True and out.leftOut == "falsefalsefalsefalsetrue",
          "MAP-144 no big bags, no machines borrowed for a contract: not listed, not drawn on the map", out.leftOut)
    check(out.states == "|".join([T("map_helper"), T("map_driven"), T("map_parked")]),
          "MAP-144 the state: helper, driven or parked", out.states)
    check(out.zoom1 == "vvehicle13" and out.zoom1far == "nil" and out.zoom12 == "nil" and out.zoom12near == "vvehicle13",
          "MAP-142 clicking near a machine selects it; the reach gets smaller when zoomed in",
          f"{out.zoom1} {out.zoom1far} {out.zoom12} {out.zoom12near}")
    check(out.card == out.wantCard and out.action == T("ui_details") and out.go == "machines/fleet/vvehicle03",
          "MAP-143 a machine's card shows state, distance and damage, and Details opens Machines > Fleet",
          f"{out.card} vs {out.wantCard} {out.go}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-160 / 163 / 164 Pins
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local out = {}
        local saved1, saved2 = FOShared.pins[1], FOShared.pins[2]
        FOShared.pins[1], FOShared.pins[2] = {}, {}
        -- MAP-160 the farm's pins, kept by the server
        FOShared.request({kind = "pin", op = "add", x = -300, z = -100, text = "beta", color = "info"})
        FOShared.request({kind = "pin", op = "add", x = 450, z = -300, text = "Alpha", color = "lime"})
        FOShared.request({kind = "pin", op = "add", x = 0, z = 900, text = "", color = "accent"})
        out.farm1 = #FOShared.getPins(1)
        out.farm2 = #FOShared.getPins(2)
        FOShared.save()
        FOShared.pins = {}
        FOShared.load()
        out.loaded = #FOShared.getPins(1) .. "|" .. #FOShared.getPins(2)
        -- a client's pin goes to the server, which keeps it for the farm and sends it to every player
        local mp, isServer = g_currentMission.missionDynamicInfo.isMultiplayer, g_currentMission.getIsServer
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        g_currentMission.getIsServer = function() return false end
        local sent = #sentToServer
        FOShared.request({kind = "pin", op = "add", x = 1, z = 1, text = "client", color = "info"})
        local e = sentToServer[#sentToServer]
        out.client = (#sentToServer - sent) .. "|" .. tostring(e.record.kind) .. "|" .. #FOShared.getPins(1)
        while #sentToServer > sent do table.remove(sentToServer) end
        g_currentMission.getIsServer = function() return true end
        local b = #broadcasted
        streamReset()
        e:writeStream(1, {})
        local r = FOSharedEvent.emptyNew()
        r:readStream(1, {getIsServer = function() return false end, userId = 1})
        out.server = (#broadcasted - b) .. "|" .. #FOShared.getPins(1)
        while #broadcasted > b do table.remove(broadcasted) end
        -- a player of another farm can't add to farm 1's pins
        streamReset()
        e:writeStream(1, {})
        r = FOSharedEvent.emptyNew()
        r:readStream(1, {getIsServer = function() return false end, userId = 2, sendEvent = function() end})
        out.otherFarm = #FOShared.getPins(1)
        g_currentMission.missionDynamicInfo.isMultiplayer, g_currentMission.getIsServer = mp, isServer
        -- MAP-163 the list
        local view = SPT.open("pins")
        local s = SPT.screen()
        local px, pz = F.getPlayerPosition()
        local bad = {}
        for _, row in ipairs(view.rows) do
            local pin = row.pin
            local field = FOMap.fieldAt(pin.x, pin.z)
            local d = F.distance(px, pz, pin.x, pin.z)
            if row.cells.name ~= (pin.text ~= "" and pin.text or T("map_pinNoName"))
                or row.cells.field ~= (field ~= nil and FOFields.displayName(field) or "-")
                or row.cells.distance ~= F.formatDistance(d) or row.sort.name ~= string.lower(pin.text) then
                bad[#bad + 1] = row.key
            end
        end
        out.bad = table.concat(bad, ",")
        out.sortKey = view.sort.key
        local names = {}
        for _, row in ipairs(view.rows) do names[#names + 1] = row.cells.name .. "@" .. row.cells.field end
        out.names = table.concat(names, ",")
        -- MAP-164 the card
        local beta
        for _, row in ipairs(view.rows) do if row.pin.text == "beta" then beta = row end end
        local card = view.detail(beta, s.ctx)
        out.lines = SPT.labels(card.lines) .. "#" .. card.lines[1].value .. "#" .. card.lines[2].value
        out.wantLines = T("map_colDistance") .. "|" .. T("map_position") .. "#" .. beta.cells.distance .. "#-300 / -100"
        out.actions = SPT.texts(card.actions)
        local pinId = beta.pin.id
        local function pin(id)
            for _, p in ipairs(FOShared.getPins(1)) do if p.id == id then return p end end
        end
        dialogAnswers.text = "gamma"
        card.actions[1].run(beta, s.ctx)
        dialogAnswers.text = nil
        out.renamed = pin(pinId).text
        local colors = {}
        for _ = 1, 7 do
            view = SPT.open("pins")
            local row
            for _, r2 in ipairs(view.rows) do if r2.pin.id == pinId then row = r2 end end
            view.detail(row, s.ctx).actions[2].run(row, s.ctx)
            colors[#colors + 1] = pin(pinId).color
        end
        out.colors = table.concat(colors, ",")
        view = SPT.open("pins")
        local row
        for _, r2 in ipairs(view.rows) do if r2.pin.id == pinId then row = r2 end end
        local logBefore = #logs
        dialogAnswers.yes = false
        view.detail(row, s.ctx).actions[3].run(row, s.ctx)
        dialogAnswers.yes = nil
        out.kept = pin(pinId) ~= nil and string.find(logs[#logs] or "", "YesNoDialog", 1, true) ~= nil
        view.detail(row, s.ctx).actions[3].run(row, s.ctx)
        out.deleted = pin(pinId) == nil
        FOShared.pins[1], FOShared.pins[2] = saved1, saved2
        FOShared.save()
        FOData.invalidate()
        return out
    """)
    check(out.farm1 == 3 and out.farm2 == 0 and out.loaded == "3|0",
          "MAP-160 pins belong to the farm and are kept by the server (saved with the farm data)", f"{out.farm1} {out.farm2} {out.loaded}")
    check(out.client == "1|pin|3" and out.server == "1|4" and out.otherFarm == 4,
          "MAP-160 a player's pin goes to the server, which keeps it for the farm and sends it to every player; another "
          "farm's player can't add one", f"{out.client} {out.server} {out.otherFarm}")
    check(out.bad == "" and out.sortKey == "name", "MAP-163 each pin shows its name, the field it is in and its distance, "
          "sorted by name", f"bad={out.bad} {out.sortKey}")
    check(out.names.startswith("beta@" + T("ui_field", "2")) and ("Alpha@" + T("ui_field", "7")) in out.names
          and (T("map_pinNoName") + "@-") in out.names, "MAP-163 a pin's field is the field it lies in", out.names)
    check(out.lines == out.wantLines, "MAP-164 a pin's card shows distance and position", f"{out.lines} vs {out.wantLines}")
    check(out.actions == "|".join([T("map_rename"), T("map_color"), T("map_delete")]) and out.renamed == "gamma",
          "MAP-164 the card offers Rename, Color and Delete; Rename asks for the name", f"{out.actions} {out.renamed}")
    check(out.colors == "accent,good,warn,bad,violet,lime,info", "MAP-164 Color takes the next of 7 colors", out.colors)
    check(out.kept and out.deleted, "MAP-164 Delete asks first", f"{out.kept} {out.deleted}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-180 to MAP-188 Areas
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local A = FOFieldAreas
        local out = {}
        -- an own field drawn on land the farm has sold since (field 7's farmland is farm 2's): an entry that no longer
        -- applies; the server's check is skipped as for old data (like tests/fake/areas.lua does)
        FOShared.apply({kind = A.KIND_FIELD, op = "put", farmId = 1, gid = "901", d_name = "s:Lost meadow", d_n = "n:3",
                        d_p1 = "s:440,-340;460,-340;460,-320"})
        FOFields.setNotFarmed(FOFields.byId(2), true)
        local view = SPT.open("areas")
        local s = SPT.screen()
        local state = SPT.state()
        local want = {}
        for _, info in ipairs(FOFields.getOwn(true)) do want[#want + 1] = "f" .. tostring(info.id) end
        for _, e in ipairs(A.list(A.KIND_EXCLUDE)) do want[#want + 1] = "x" .. e.gid end
        want[#want + 1] = "o901"
        out.got = SPT.keys(view)
        out.want = table.concat(want, " ")
        out.notFarmedListed = SPT.row(view, "f2") ~= nil
        FOFields.setNotFarmed(FOFields.byId(2), false)
        -- the outlines: merged members violet, excluded areas red, own drawn fields in their label color
        local colors = {}
        for _, shape in ipairs(view.map.shapes) do colors[shape.key] = (colors[shape.key] or "") .. shape.base .. "," end
        local meadow
        for _, info in ipairs(FOFields.getOwn()) do if info.isCustom then meadow = info end end
        local barn
        for _, e in ipairs(A.list(A.KIND_EXCLUDE)) do if e.name == "Barn" then barn = e.gid end end
        out.shapes = tostring(colors.f4) .. "|" .. tostring(colors["x" .. tostring(barn)]) .. "|" .. tostring(colors["f" .. meadow.id])
            .. "|" .. tostring(colors.x900) .. "|" .. tostring(colors.o901)
        -- MAP-188 entries that no longer apply: dimmed, with the reason; their card deletes them
        local x900 = SPT.row(view, "x900")
        local o901 = SPT.row(view, "o901")
        out.dim = tostring(x900.dim) .. "|" .. tostring(o901.dim) .. "|" .. tostring(SPT.row(view, "f3").dim)
        out.reason = o901.cells.note
        out.wantReason = T("area_reasonLandNotOwn")
        local xcard = view.detail(x900, s.ctx)
        out.xState = SPT.line(xcard.lines, T("area_lineState")).value
        out.wantXState = T(A.getStatus("x900").reason or "area_reasonBroken")
        out.xDelete = xcard.actions[2].text
        local ocard = view.detail(o901, s.ctx)
        out.oCard = SPT.line(ocard.lines, T("area_lineState")).value .. "|" .. ocard.actions[1].text
        ocard.actions[1].run(o901, s.ctx)
        out.oGone = A.get(A.KIND_FIELD, "901") == nil
        local legendOff = false
        for _, item in ipairs(view.map.legend) do
            if item.text == T("area_legExclusion", "Old barn", "7") and item.off then legendOff = true end
        end
        out.legendOff = legendOff
        -- MAP-181 the first three legend entries start a tool
        view = SPT.open("areas")
        out.tools = SPT.texts(view.map.legend):sub(1, 400)
        local starts = {}
        for i, tool in ipairs({"merge", "exclude", "own"}) do
            SPT.open("areas")
            s["onClickLegend" .. i](s)
            starts[#starts + 1] = tostring(state.tool) .. ":" .. tostring(s.view.rows[1].key)
            state.tool = nil
        end
        out.starts = table.concat(starts, ",")
        return out
    """)
    check(out.got == out.want and out.notFarmedListed,
          "MAP-180 Areas lists every own field (also those not farmed), every excluded area and the entries that no longer apply",
          f"{out.got} vs {out.want}")
    check(out.shapes == "violet,violet,|bad,|good,|faint,|faint,",
          "MAP-180 the outlines: merged fields violet, excluded areas red, own drawn fields in their label color", out.shapes)
    check(out.dim == "true|true|nil" and out.reason == out.wantReason and out.xState == out.wantXState and out.legendOff,
          "MAP-188 an entry that no longer applies is dimmed with the reason", f"{out.dim} {out.reason} {out.xState}")
    check(out.xDelete == T("area_delete") and out.oCard == T("area_reasonLandNotOwn") + "|" + T("area_delete") and out.oGone,
          "MAP-188 its card can delete it", f"{out.xDelete} {out.oCard} {out.oGone}")
    check(out.tools.startswith("|".join([T("area_toolMerge"), T("area_toolExclude"), T("area_toolOwn")]) + "|")
          and out.starts == "merge:draw,exclude:draw,own:draw",
          "MAP-181 the first three legend entries start a tool: merge fields, exclude an area, draw an own field",
          f"{out.tools[:80]} {out.starts}")

    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local A = FOFieldAreas
        local out = {}
        SPT.open("areas")
        local s = SPT.screen()
        local state = SPT.state()
        SPT.captureToasts()
        local function click(x, z)
            local r = s.view.map.onClick(x, z, s.ctx)
            if r == true then FOData.invalidate() s:rebuild(true) end
            return r
        end
        local function card() return s.view.detail(s.view.rows[1], s.ctx) end
        -- MAP-182 drawing an own field on field 1's farmland, beside the field
        s:onClickLegend3()
        out.tool = tostring(state.tool)
        SPT.toasts = {}
        click(900, 900)
        out.notOwnLand = tostring(SPT.lastToast()) .. "|" .. #state.points
        click(-510, -300)
        click(-470, -240)
        out.twoFinish = tostring(card().actions[1].enabled) .. "|" .. card().actions[1].text
        click(-510, -240)
        out.threeFinish = tostring(card().actions[1].enabled) .. "|" .. #state.points
        -- a crossing edge is refused
        SPT.toasts = {}
        click(-470, -300)
        out.crossing = tostring(SPT.lastToast()) .. "|" .. #state.points
        -- Undo removes the last corner
        card().actions[2].run(nil, s.ctx)
        out.undo = #state.points .. "|" .. state.points[2][1]
        click(-510, -240)
        -- at most 48 corners
        local keep = state.points
        local many = {}
        for i = 1, A.MAX_POINTS do many[i] = {-515 + i * 0.01, -300 + i} end
        state.points = many
        SPT.toasts = {}
        click(-480, -260)
        out.max = A.MAX_POINTS .. "|" .. tostring(SPT.lastToast()) .. "|" .. #state.points
        state.points = keep
        -- MAP-185 Finish asks for a name (a default is offered); the farm's entry is checked by the server
        local asked = {}
        local show = TextInputDialog.show
        TextInputDialog.show = function(cb, target, default, prompt)
            asked[#asked + 1] = tostring(prompt) .. "|" .. tostring(default)
            return show(cb, target, default, prompt)
        end
        local before = #A.list(A.KIND_FIELD)
        dialogAnswers.text = "   "
        SPT.toasts = {}
        card().actions[1].run(nil, s.ctx)
        dialogAnswers.text = nil
        TextInputDialog.show = show
        out.asked = asked[1]
        out.wantAsked = T("area_askOwnName") .. "|" .. T("area_defaultOwn", before + 1)
        local list = A.list(A.KIND_FIELD)
        local added = list[#list]
        out.added = (#list - before) .. "|" .. tostring(added.name) .. "|" .. tostring(state.tool) .. "|" .. tostring(SPT.lastToast())
        out.wantAdded = "1|" .. T("area_defaultOwn", before + 1) .. "|nil|" .. T("area_addedOwn")
        out.farm2 = #A.list(A.KIND_FIELD, 2)
        A.removeOwnField(added.gid)
        out.removed = #A.list(A.KIND_FIELD) == before
        -- the server's check: an own field on another farm's land, an exclusion in another farm's field
        local function allowed(record) return FOShared.isAllowed(record, 1, false) end
        out.serverOwn = tostring(allowed({kind = A.KIND_FIELD, op = "put", farmId = 1, d_name = "s:x", d_n = "n:3",
            d_p1 = "s:440,-340;460,-340;460,-320"}))
        out.serverOk = tostring(allowed({kind = A.KIND_FIELD, op = "put", farmId = 1, d_name = "s:x", d_n = "n:3",
            d_p1 = "s:-510,-300;-470,-240;-510,-240"}))
        out.serverExclude = tostring(allowed({kind = A.KIND_EXCLUDE, op = "put", farmId = 1, d_field = "n:7", d_name = "s:x",
            d_n = "n:3", d_p1 = "s:470,-340;490,-340;490,-320"}))
        -- a client's change goes to the server
        local mp, isServer = g_currentMission.missionDynamicInfo.isMultiplayer, g_currentMission.getIsServer
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        g_currentMission.getIsServer = function() return false end
        local sent = #sentToServer
        A.addOwnField({{-510, -300}, {-470, -240}, {-510, -240}}, "client field")
        out.client = (#sentToServer - sent) .. "|" .. tostring(sentToServer[#sentToServer].record.kind) .. "|" .. #A.list(A.KIND_FIELD)
        while #sentToServer > sent do table.remove(sentToServer) end
        g_currentMission.missionDynamicInfo.isMultiplayer, g_currentMission.getIsServer = mp, isServer
        -- Cancel stops the tool
        SPT.open("areas")
        s:onClickLegend3()
        click(-510, -300)
        card().actions[3].run(nil, s.ctx)
        out.cancel = tostring(state.tool) .. "|" .. #(state.points or {})
        s:rebuild(false)
        -- MAP-183 the first corner of an excluded area picks an own field; every corner of an own field on own farmland
        SPT.open("areas")
        s:onClickLegend2()
        SPT.toasts = {}
        click(480, -330)
        out.exOther = tostring(SPT.lastToast()) .. "|" .. #state.points .. "|" .. tostring(state.fieldId)
        click(-270, -130)
        out.exPick = #state.points .. "|" .. tostring(state.fieldId)
        state.tool = nil
        state.points = {}
        state.fieldId = nil
        -- MAP-184 merging
        SPT.open("areas")
        s:onClickLegend1()
        click(-270, -130)
        click(-120, 70)
        out.members = table.concat(state.members, ",")
        out.lead = card().lines[1].label
        out.wantLead = F.text("ui_field", "2") .. "  (" .. T("area_lead") .. ")"
        click(-270, -130)
        out.removedMember = table.concat(state.members, ",")
        SPT.toasts = {}
        click(-20, -320)   -- field 4, already merged with 5
        out.already = tostring(SPT.lastToast()) .. "|" .. table.concat(state.members, ",")
        click(480, -330)   -- field 7, farm 2's
        out.notOwn = tostring(SPT.lastToast())
        state.members = {101, 102, 103, 104, 105, 106, 107, 108}
        click(330, 70)     -- field 6: a ninth
        out.full = A.MAX_MEMBERS .. "|" .. tostring(SPT.lastToast()) .. "|" .. #state.members
        state.tool, state.members = nil, {}
        SPT.releaseToasts()
        s:rebuild(false)
        return out
    """)
    check(out.tool == "own" and out.notOwnLand == T("area_errNotOwnLand") + "|0",
          "MAP-183 every corner of an own field must be on own farmland", out.notOwnLand)
    check(out.twoFinish == "false|" + T("area_finish") and out.threeFinish == "true|3",
          "MAP-182 every map click adds a corner; Finish needs 3 corners", f"{out.twoFinish} {out.threeFinish}")
    check(out.crossing == T("area_errCrossing") + "|3", "MAP-182 crossing edges are refused", out.crossing)
    check(out.undo == "2|-470", "MAP-182 Undo removes the last corner", out.undo)
    check(out.max == "48|" + T("area_errManyPoints") + "|48", "MAP-182 at most 48 corners", out.max)
    check(out.cancel == "nil|0", "MAP-182 Cancel stops", out.cancel)
    check(out.asked == out.wantAsked and out.added == out.wantAdded and out.removed,
          "MAP-185 Finish asks for a name (a default is offered) and adds the farm's entry",
          f"{out.asked} vs {out.wantAsked} | {out.added} vs {out.wantAdded}")
    check(out.farm2 == 0 and out.serverOwn == "false" and out.serverOk == "true" and out.serverExclude == "false",
          "MAP-185 the change is the farm's and the server checks it", f"{out.farm2} {out.serverOwn} {out.serverOk} {out.serverExclude}")
    check(out.client.startswith("1|areaField|"), "MAP-185 a client's change is shared through the server", out.client)
    check(out.exOther == T("area_clickOwnField") + "|0|nil" and out.exPick == "1|2",
          "MAP-183 the first corner of an excluded area must be inside an own field and picks it", f"{out.exOther} {out.exPick}")
    check(out.members == "2,3" and out.lead == out.wantLead and out.removedMember == "3",
          "MAP-184 clicking an own field adds or removes it; the first is the lead", f"{out.members} {out.lead} {out.removedMember}")
    check(out.already == T("area_errAlreadyMerged") + "|3" and out.notOwn == T("area_errNotOwnField"),
          "MAP-184 a field can be in one merge only; only own fields", f"{out.already} {out.notOwn}")
    check(out.full == "8|" + T("area_errManyFields") + "|8", "MAP-184 at most 8 fields", out.full)

    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local A = FOFieldAreas
        local out = {}
        local view = SPT.open("areas")
        local s = SPT.screen()
        local state = SPT.state()
        -- MAP-186 the cards
        local f3 = FOFields.byId(3)
        local c3 = view.detail(SPT.row(view, "f3"), s.ctx)
        out.c3 = SPT.labels(c3.lines)
        out.want3 = table.concat({T("area_lineGameArea"), T("area_lineExcluded"), T("area_lineUsedArea"), T("area_lineCrop"),
            T("area_lineLabel"), T("area_lineCut", "Barn")}, "|")
        out.values3 = c3.lines[2].value .. "|" .. c3.lines[3].value .. "|" .. c3.lines[5].value
        out.wantValues3 = "-" .. F.formatArea(f3.excludedHa, 2) .. "|" .. F.formatArea(f3.areaHa, 2) .. "|" .. f3.label
        out.actions3 = SPT.texts(c3.actions)
        local f4 = FOFields.byId(4)
        local c4 = view.detail(SPT.row(view, "f4"), s.ctx)
        out.members4 = SPT.line(c4.lines, T("area_lineMembers")).value .. "|" .. SPT.line(c4.lines, T("area_lineLead")).value
        out.wantMembers4 = tostring(f4.memberNames) .. "|" .. F.text("ui_field", f4.leadName)
        out.actions4 = c4.actions[2].text
        local meadow
        for _, info in ipairs(FOFields.getOwn()) do if info.isCustom then meadow = info end end
        local cm = view.detail(SPT.row(view, "f" .. meadow.id), s.ctx)
        out.actionsMeadow = SPT.texts(cm.actions)
        -- merge from a card starts the tool with the field as lead
        local r2 = SPT.row(view, "f2")
        view.detail(r2, s.ctx).actions[2].run(r2, s.ctx)
        out.mergeFrom = tostring(state.tool) .. "|" .. table.concat(state.members, ",")
        state.tool, state.members = nil, {}
        view = SPT.open("areas")
        r2 = SPT.row(view, "f2")
        view.detail(r2, s.ctx).actions[1].run(r2, s.ctx)
        out.excludeFrom = tostring(state.tool) .. "|" .. tostring(state.fieldId)
        state.tool, state.fieldId, state.points = nil, nil, {}
        -- MAP-187 note, label and a label color (one of 8)
        view = SPT.open("areas")
        local r3 = SPT.row(view, "f3")
        view.detail(r3, s.ctx).actions[3].run(r3, s.ctx)
        s:rebuild(true)
        local notes = view.detail(r3, s.ctx)
        local current = f3.labelColor
        local nextColor
        for i, c in ipairs(A.COLORS) do if c == current then nextColor = A.COLORS[i % #A.COLORS + 1] end end
        out.colors = table.concat(A.COLORS, ",")
        out.noteActions = SPT.texts(notes.actions)
        out.wantNoteActions = T("area_editNote") .. "|" .. T("area_editLabel") .. "|" .. T("area_colorButton", T("area_color_" .. nextColor))
        notes.actions[3].run(r3, s.ctx)
        FOData.invalidate()
        out.colored = tostring(FOFields.byId(3).labelColor) .. "|" .. nextColor
        local oldNote = f3.note
        dialogAnswers.text = "Spec note"
        notes.actions[1].run(r3, s.ctx)
        FOData.invalidate()
        out.note = tostring(FOFields.byId(3).note)
        dialogAnswers.text = oldNote
        notes.actions[1].run(r3, s.ctx)
        dialogAnswers.text = nil
        A.setNote(3, {color = current})
        FOData.invalidate()
        out.restored = tostring(FOFields.byId(3).labelColor) .. "|" .. tostring(FOFields.byId(3).note)
        out.wantRestored = tostring(current) .. "|" .. tostring(oldNote)
        out.badColor = tostring((A.checkNote(1, 3, {color = "plaid"})))
        out.goodColor = tostring((A.checkNote(1, 3, {color = "rose"})))
        state.notePage = nil
        return out
    """)
    check(out.c3 == out.want3 and out.values3 == out.wantValues3,
          "MAP-186 a field's card shows used and excluded area, crop, label and its exclusions", f"{out.c3} | {out.values3}")
    check(out.members4 == out.wantMembers4, "MAP-186 a merged field's card shows its members and lead", out.members4)
    check(out.actions3 == "|".join([T("area_excludeHere"), T("area_mergeWith"), T("area_noteAndLabel")])
          and out.actions4 == T("area_changeMerge"),
          "MAP-186 the card offers exclude, merge and note and label", f"{out.actions3} {out.actions4}")
    check(out.actionsMeadow == "|".join([T("area_rename"), T("area_delete"), T("area_noteAndLabel")]),
          "MAP-186 an own drawn field's card offers rename and delete", out.actionsMeadow)
    check(out.mergeFrom == "merge|2" and out.excludeFrom == "exclude|2",
          "MAP-186 merge and exclude from the card start the tool at the field", f"{out.mergeFrom} {out.excludeFrom}")
    check(out.colors == "accent,good,info,warn,bad,violet,rose,lime" and out.noteActions == out.wantNoteActions
          and out.colored.split("|")[0] == out.colored.split("|")[1],
          "MAP-187 a field has a note, a label and a label color (one of 8; the button takes the next)",
          f"{out.noteActions} {out.colored}")
    check(out.note == "Spec note" and out.restored == out.wantRestored, "MAP-187 the note is the farm's, set from the card",
          f"{out.note} {out.restored}")
    check(out.badColor == "false" and out.goodColor == "true", "MAP-187 only the 8 label colors are taken",
          f"{out.badColor} {out.goodColor}")

    # -----------------------------------------------------------------------------------------------------------------
    # MAP-200 to MAP-207 Objects
    # -----------------------------------------------------------------------------------------------------------------
    out = ev(r"""
        local T, F = FarmOps.text, FarmOps
        local L = FOMapLayers
        local out = {}
        local added = {}
        local function place(uid, owner, spec, x, z)
            local p = {uniqueId = uid, name = uid, ownerFarmId = owner, rootNode = {x = x or 100, z = z or 600}}
            p[spec] = {}
            function p:getName() return self.name end
            function p:getOwnerFarmId() return self.ownerFarmId end
            function p:getUniqueId() return self.uniqueId end
            table.insert(g_currentMission.placeableSystem.placeables, p)
            added[p] = true
            return p
        end
        place("spt_fence", 1, "spec_fence")
        place("spt_farmhouse2", 2, "spec_farmhouse")
        place("spt_factory2", 2, "spec_productionPoint")
        place("spt_workshop0", 0, "spec_workshop")
        place("spt_shop2", 2, "spec_buyingStation")
        place("spt_silo0", 0, "spec_silo")
        place("spt_silo2", 2, "spec_silo")
        place("spt_solar1", 1, "spec_solarPanels")
        local animals = place("spt_barn2", 2, "spec_husbandryAnimals", 120, 610)
        function animals:getNumOfAnimals() return 12 end
        function animals:getMaxNumOfAnimals() return 40 end
        FOData.invalidate()
        local view = SPT.open("objects")
        local s = SPT.screen()
        local function has(uid) return SPT.row(view, "o" .. uid) ~= nil end
        out.listed = tostring(has("spt_factory2")) .. tostring(has("spt_workshop0")) .. tostring(has("spt_shop2"))
            .. tostring(has("spt_silo0")) .. tostring(has("spt_barn2")) .. tostring(has("spt_solar1"))
        out.left = tostring(has("spt_fence")) .. tostring(has("spt_farmhouse2")) .. tostring(has("spt_silo2"))
        -- MAP-201 each row: name, kind, owner, distance; nearest first
        local px, pz = F.getPlayerPosition()
        local bad = {}
        local sell, own, nearest, nearestD = 0, 0, nil, nil
        for _, row in ipairs(view.rows) do
            local o = row.object
            local d = F.distance(px, pz, o.x, o.z)
            local owner = o.ownerFarmId == 0 and T("map_ownerMap") or (o.own and T("map_ownerYou") or F.getFarm(o.ownerFarmId).name)
            if row.cells.name ~= o.name or row.cells.kind.text ~= T("map_kind_" .. o.kind) or row.cells.owner ~= owner
                or row.cells.distance ~= F.formatDistance(d) or math.abs(row.sort.distance - d) > 1e-6 then
                bad[#bad + 1] = row.key
            end
            if o.kind == "sell" then
                sell = sell + 1
                if nearestD == nil or d < nearestD then nearest, nearestD = o, d end
            end
            if o.own then own = own + 1 end
        end
        out.bad = table.concat(bad, ",")
        out.sortKey = view.sort.key
        out.owners = SPT.row(view, "ospt_factory2").cells.owner .. "|" .. SPT.row(view, "ospt_silo0").cells.owner .. "|"
            .. SPT.row(view, "ospt_solar1").cells.owner
        -- MAP-203 tiles
        local k = view.kpis
        out.kpis = k[1].value .. "|" .. k[2].value .. "|" .. k[3].value .. "|" .. k[4].value .. "|" .. k[4].sub
        out.wantKpis = #view.rows .. "|" .. sell .. "|" .. own .. "|" .. nearest.name .. "|" .. F.formatDistance(nearestD) .. "  "
            .. L.direction(px, pz, nearest.x, nearest.z)
        -- compass directions: north is -z
        out.dirs = L.direction(0, 0, 0, -100) .. "," .. L.direction(0, 0, 100, 0) .. "," .. L.direction(0, 0, 0, 100) .. ","
            .. L.direction(0, 0, -100, 0) .. "," .. L.direction(0, 0, 70, -70)
        out.wantDirs = T("map_dirN") .. "," .. T("map_dirE") .. "," .. T("map_dirS") .. "," .. T("map_dirW") .. "," .. T("map_dirNE")
        -- MAP-204 the card: kind, owner, distance with direction, position; animals; the 6 best prices
        local rb = SPT.row(view, "ospt_barn2")
        local cb = view.detail(rb, s.ctx)
        out.barn = SPT.labels(cb.lines)
        out.wantBarn = table.concat({T("map_objKind"), T("map_objOwner"), T("map_colDistance"), T("map_position"), T("map_objAnimals")}, "|")
        out.barnValues = cb.lines[3].value .. "|" .. cb.lines[4].value .. "|" .. cb.lines[5].value
        out.wantBarnValues = F.formatDistance(F.distance(px, pz, 120, 610)) .. "  " .. L.direction(px, pz, 120, 610) .. "|120 / 610|12 / 40"
        local sellRow
        for _, row in ipairs(view.rows) do
            local st = row.object.station
            if sellRow == nil and row.object.kind == "sell" and st ~= nil then
                local n = 0
                for ft, ok in pairs(st.acceptedFillTypes) do if ok and st:getEffectiveFillTypePrice(ft) > 0 then n = n + 1 end end
                if n > 6 then sellRow = row end
            end
        end
        out.hasBigStation = sellRow ~= nil
        if sellRow ~= nil then
            local st = sellRow.object.station
            local prices = {}
            for ft, ok in pairs(st.acceptedFillTypes) do
                local p = st:getEffectiveFillTypePrice(ft)
                if ok and p > 0 then prices[#prices + 1] = p end
            end
            table.sort(prices, function(a, b) return a > b end)
            local cs = view.detail(sellRow, s.ctx)
            local header
            local shown = {}
            for i, l in ipairs(cs.lines) do
                if l.label == T("map_objBestPrices") then header = i end
                if header ~= nil and i > header then shown[#shown + 1] = l.value end
            end
            local want = {}
            for i = 1, 6 do want[i] = F.formatPrice(prices[i]) end
            out.prices = table.concat(shown, ",")
            out.wantPrices = table.concat(want, ",")
        end
        -- MAP-202 Extra 2 switches between the list and the map
        out.listMain = tostring(view.main) .. "|" .. view.tabAction.text
        s:onClickExtra2()
        out.mapMain = tostring(s.view.main) .. "|" .. s.view.tabAction.text .. "|" .. tostring(#s.view.map.markers)
        s:onClickExtra2()
        out.backMain = tostring(s.view.main)
        -- MAP-206 Show on map: the map, centered on the object, zoomed in to at least 4 times
        view = SPT.open("objects")
        local rf = SPT.row(view, "ospt_factory2")
        FOMap.resetView()
        local cf = view.detail(rf, s.ctx)
        cf.actions[2].run(rf, s.ctx)
        out.focus = SPT.state().view .. "|" .. FOMap.getZoomText() .. "|" .. FOMap.centerX .. "," .. FOMap.centerZ
        FOMap.zoomIndex = 7
        cf.actions[2].run(rf, s.ctx)
        out.keepZoom = FOMap.getZoomText()
        SPT.state().view = "list"
        FOMap.resetView()
        -- MAP-207 own objects with a module, and selling points, offer to open it
        view = SPT.open("objects")
        local function opens(uid)
            local row = SPT.row(view, "o" .. uid)
            local c = view.detail(row, s.ctx)
            return c.actions[3] ~= nil and c.actions[3].text or "-"
        end
        out.otherFactory = opens("spt_factory2")
        local ownProduction, ownSilo
        for _, row in ipairs(view.rows) do
            if row.object.own and row.object.kind == "production" and ownProduction == nil then ownProduction = row end
            if row.object.own and row.object.kind == "storage" and ownSilo == nil then ownSilo = row end
        end
        local cp = view.detail(ownProduction, s.ctx)
        out.ownProduction = cp.actions[3].text
        cp.actions[3].run(ownProduction, s.ctx)
        out.ownProductionGo = SPT.go()
        view = SPT.open("objects")
        local otherSell
        for _, row in ipairs(view.rows) do
            if row.object.kind == "sell" and not row.object.own and otherSell == nil then otherSell = row end
        end
        local cs = view.detail(otherSell, s.ctx)
        out.sell = cs.actions[3].text
        cs.actions[3].run(otherSell, s.ctx)
        out.sellGo = SPT.go()
        view = SPT.open("objects")
        out.solar = opens("spt_solar1")
        out.otherShop = opens("spt_shop2")
        -- the fakes again as they were
        local list = g_currentMission.placeableSystem.placeables
        for i = #list, 1, -1 do if added[list[i]] then table.remove(list, i) end end
        FOData.invalidate()
        return out
    """)
    check(out.listed == "truetruetruetruetruetrue",
          "MAP-200 Objects lists the farm's buildings and every selling point, production, animal building, workshop and shop "
          "whoever owns them, and the map's storages", out.listed)
    check(out.left == "falsefalsefalse", "MAP-200 fences, other farms' farmhouses and storages are left out", out.left)
    check(out.bad == "" and out.sortKey == "distance" and out.owners == FARM2 + "|" + T("map_ownerMap") + "|" + T("map_ownerYou"),
          "MAP-201 each object shows its name, kind, owner (you, another farm, the map) and distance, nearest first",
          f"bad={out.bad} {out.owners}")
    check(out.kpis == out.wantKpis, "MAP-203 tiles: objects, selling points, own buildings and the nearest selling point with "
          "distance and compass direction", f"{out.kpis} vs {out.wantKpis}")
    check(out.dirs == out.wantDirs, "MAP-203 the compass direction has north at -z", out.dirs)
    check(out.barn == out.wantBarn and out.barnValues == out.wantBarnValues,
          "MAP-204 an object's card shows kind, owner, distance with direction, position and the animals of an animal building",
          f"{out.barn} | {out.barnValues} vs {out.wantBarnValues}")
    check(out.hasBigStation and out.prices == out.wantPrices,
          "MAP-204 a selling point's card shows its 6 best prices", f"{out.prices} vs {out.wantPrices}")
    check(out.listMain == "nil|" + T("map_showMap") and out.mapMain.startswith("map|" + T("map_showList") + "|")
          and out.backMain == "nil", "MAP-202 Extra 2 switches between the list and the map", f"{out.listMain} {out.mapMain}")
    check(out.focus == "map|4x|100,600" and out.keepZoom == "8x",
          "MAP-206 Show on map switches to the map and centers on the object, zoomed in to at least 4 times",
          f"{out.focus} {out.keepZoom}")
    check(out.ownProduction == T("map_openModule", T("module_production")) and out.ownProductionGo.startswith("production/plants/")
          and out.sell == T("map_openModule", T("module_market")) and out.sellGo.startswith("market/stations/"),
          "MAP-207 own objects with a module of their own, and selling points, offer to open that module",
          f"{out.ownProduction} {out.ownProductionGo} {out.sell} {out.sellGo}")
    check(out.otherFactory == "-" and out.solar == "-" and out.otherShop == "-",
          "MAP-207 another farm's production and objects without a module offer none", f"{out.otherFactory} {out.solar} {out.otherShop}")

    lua.execute("FOMap.resetView(); FOData.invalidate(); FOScreen.open('map', 'crops'); SPT = nil")



# a Lua error here must not stop the other check files: it fails this file's run instead
try:
    _spec_map_tabs()
except Exception as error:  # noqa: BLE001
    check(False, "spec_map_tabs.py runs to the end", str(error).splitlines()[0][:300])
