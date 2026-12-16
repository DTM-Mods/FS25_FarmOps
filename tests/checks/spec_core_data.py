# Window and shared core (docs/specs/core.md) beyond the window: themes, languages and formats, the HUD, notifications,
# the farm's shared data, server logs, the history on this PC, the console and log, the build. Runs inside
# tests/test_offline.py (globals: lua, check, lua_texts, scripts, to_tree, root_el, LANGUAGE_FILES, ROOT, ...).
# What changes the session for good (leaving and loading a savegame) runs in a second, fresh Lua state.


def _spec_core_data():
    import hashlib
    import pathlib
    import re
    import subprocess
    import sys as _sys
    import tempfile
    import zipfile

    import lupa.lua51 as _lua51

    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    def T(key, *args):
        return lua.eval("FarmOps.text")(key, *args)

    # a second game: the fakes and the real scripts in modDesc order, the savegame loaded
    def fresh():
        state = _lua51.LuaRuntime(unpack_returned_tuples=True)
        sg = state.globals()

        def conv(value):
            if isinstance(value, dict):
                return state.table_from({k: conv(v) for k, v in value.items() if v is not None})
            if isinstance(value, list):
                return state.table_from([conv(v) for v in value])
            return value

        sg.TEXTS = conv(lua_texts)
        sg.FAKE_GUI_TREE = conv(to_tree(root_el))
        sg.FAKE_XML = state.table()
        load = state.eval("function(src, name) local f, err = loadstring(src, '@' .. name) if f == nil then error(err) end f() end")
        files = [ROOT / "tests" / "fakegame.lua"] + sorted((ROOT / "tests" / "fake").glob("*.lua")) + [ROOT / r for r in scripts]
        for path in files:
            load(path.read_text(encoding="utf-8"), str(path.relative_to(ROOT)))
        state.execute("""
            for _, l in ipairs(modListeners) do l:loadMap("test") end
            Mission00.loadMission00Finished()
        """)
        return state

    errors_before = len(lua.eval("errors"))
    lua.execute("""
        SPEC = {}
        function SPEC.same(c, d)
            return c ~= nil and d ~= nil and math.abs(c[1] - d[1]) < 1e-6 and math.abs(c[2] - d[2]) < 1e-6
                and math.abs(c[3] - d[3]) < 1e-6 and math.abs((c[4] or 1) - (d[4] or 1)) < 1e-6
        end
        function SPEC.color(role, alpha) return {FarmOps.getColor(role, alpha)} end
        -- record what the HUD draws: texts with their color, rectangles with position and size
        function SPEC.capture(fn)
            local out = {texts = {}, rects = {}}
            local rt, stc, render = renderText, setTextColor, Overlay.render
            local color
            setTextColor = function(r, g, b, a) color = {r, g, b, a} end
            renderText = function(x, y, size, text) out.texts[#out.texts + 1] = {text = text, color = color, x = x, y = y, size = size} end
            Overlay.render = function(self) out.rects[#out.rects + 1] = {x = self.x, y = self.y, w = self.w, h = self.h, color = self.color} end
            fn()
            renderText, setTextColor, Overlay.render = rt, stc, render
            return out
        end
        function SPEC.find(lines, kind, text)
            for _, line in ipairs(lines) do
                if line.kind == kind and (text == nil or line.text == text or line.label == text) then return line end
            end
        end
    """)

    # --- themes ---------------------------------------------------------------------------------------------------
    themes = ev("""
        local out = {order = table.concat(FarmOps.THEME_ORDER, " "), default = FarmOps.DEFAULT_THEME .. "/" .. FOSettings.byKey.theme.default}
        local names = {}
        for _, id in ipairs(FarmOps.THEME_ORDER) do names[#names + 1] = FarmOps.text("theme_" .. id) end
        out.names = table.concat(names, ",")
        local function lum(hex) local r, g, b = FarmOps.hexToRgb(hex) return 0.2126 * r + 0.7152 * g + 0.0722 * b end
        local light = {}
        for _, id in ipairs(FarmOps.THEME_ORDER) do
            local t = FarmOps.THEMES[id]
            if lum(t.bg) > lum(t.text) then light[#light + 1] = id end
        end
        out.light = table.concat(light, " ")
        out.violet = FarmOps.THEMES.violet.accent .. "/" .. tostring(lum(FarmOps.THEMES.violet.bg) < 0.05)
        return out
    """)
    check(themes.order == "violet field night crimson ocean sunset harvest slate meadow classic" and themes.default == "violet/violet"
          and [n.split(" (")[0] for n in themes.names.split(",")] == "Violet Field Night Crimson Ocean Sunset Harvest Slate Meadow Classic".split()
          and themes.names.split(",")[0] == "Violet (black and purple)" and themes.names.split(",")[8] == "Meadow (light)"
          and themes.light == "meadow"
          and themes.violet == "#B81EFF/true",
          "CORE-120 10 themes: Violet (black and purple, the default), Field, Night, Crimson, Ocean, Sunset, Harvest, Slate, "
          "Meadow (light), Classic", str(dict(themes)))

    accents = ev("""
        local saved = FarmOps.settings.accent
        local out = {order = table.concat(FarmOps.ACCENT_ORDER, " ")}
        local names = {}
        for _, id in ipairs(FarmOps.ACCENT_ORDER) do names[#names + 1] = FarmOps.text("accent_" .. id) end
        out.names = table.concat(names, ",")
        local function hex(c) return {FarmOps.hexToRgb(c)} end
        local ok = true
        for _, id in ipairs(FarmOps.ACCENT_ORDER) do
            if id ~= "theme" then
                FarmOps.settings.accent = id
                local p = FarmOps.buildPalette()
                local r, g, b = unpack(p.accent)
                local light = 0.2126 * r + 0.7152 * g + 0.0722 * b > 0.45
                if not SPEC.same(p.accent, hex(FarmOps.ACCENTS[id])) or not SPEC.same(p.onAccent, hex(light and "#10201A" or "#F4F1E8")) then
                    ok = false
                end
            end
        end
        out.ok = ok
        -- a dark accent gets light text
        FarmOps.ACCENTS.zzdark = "#202040"
        FarmOps.settings.accent = "zzdark"
        out.dark = SPEC.same(FarmOps.buildPalette().onAccent, hex("#F4F1E8"))
        FarmOps.settings.accent = "gold"
        out.light = SPEC.same(FarmOps.buildPalette().onAccent, hex("#10201A"))
        FarmOps.ACCENTS.zzdark = nil
        -- "From the theme": the theme's own accent
        FarmOps.settings.accent = "theme"
        out.theme = SPEC.same(FarmOps.buildPalette().accent, hex(FarmOps.THEMES[FarmOps.settings.theme].accent))
        FarmOps.settings.accent = saved
        FarmOps.buildPalette()
        return out
    """)
    check(accents.order == "theme gold straw sage sky coral lime violet" and accents.ok is True and accents.dark is True
          and accents.light is True and accents.theme is True
          and accents.names.split(",")[1:] == ["Gold", "Straw", "Sage", "Sky", "Coral", "Lime", "Violet"],
          "CORE-121 an accent (Gold, Straw, Sage, Sky, Coral, Lime, Violet) replaces the theme's; dark text on a light accent, "
          "light on a dark one", str(dict(accents)))

    status = ev("""
        local saved = FarmOps.settings.theme
        local same = true
        for _, id in ipairs(FarmOps.THEME_ORDER) do
            FarmOps.settings.theme = id
            local p = FarmOps.buildPalette()
            for _, role in ipairs({"good", "warn", "bad", "info"}) do
                if not SPEC.same(p[role], {FarmOps.hexToRgb(FarmOps.STATUS_COLORS[role])}) then same = false end
            end
        end
        FarmOps.settings.theme = saved
        FarmOps.buildPalette()
        local function rgb(role) return {FarmOps.hexToRgb(FarmOps.STATUS_COLORS[role])} end
        local g, w, b, i = rgb("good"), rgb("warn"), rgb("bad"), rgb("info")
        local hues = g[2] > g[1] and g[2] > g[3] and w[1] > w[3] and w[2] > w[3] and b[1] > b[2] and b[1] > b[3]
            and i[3] > i[1] and i[3] > i[2]
        return tostring(same) .. tostring(hues)
    """)
    check(status == "truetrue", "CORE-122 the status colors (good green, warning yellow, bad red, info blue) are the same in every theme",
          status)

    recolor = ev("""
        local s = FOScreen.instance
        FOScreen.open("fields", "list")
        local roleId = "logoTile"
        FOSettings.set("theme", "ocean")
        local stale = s.paintedVersion ~= FarmOps.paletteVersion
        s:update(1)
        local role = FOLayout.ROLES[roleId]
        local window = s.paintedVersion == FarmOps.paletteVersion and role[2] == "accent" and SPEC.same(s[roleId].imageColors[0], SPEC.color("accent", role[3]))
            and SPEC.same(s.brandText.textColor, SPEC.color("accent"))
        local cell = s.itemList.cells[1]
        local list = cell ~= nil and SPEC.same(cell.foEls.rowBg.imageColors[0], SPEC.color("row", 0.55))
            and cell.foPaintedVersion == FarmOps.paletteVersion
        s:close()
        local hud = SPEC.capture(function() FOHud.draw() end)
        local brand
        for _, t in ipairs(hud.texts) do if t.text == FarmOps.text("ui_brand") then brand = t end end
        local hudOk = brand ~= nil and SPEC.same(brand.color, SPEC.color("accent"))
            and SPEC.same(SPEC.color("accent"), {FarmOps.getColor("#22C6D6")})
        FOSettings.set("theme", "violet")
        return tostring(stale) .. tostring(window) .. tostring(list) .. tostring(hudOk) .. "/" .. tostring(roleId)
    """)
    check(recolor.startswith("truetruetruetrue"),
          "CORE-123 a new theme recolors the open window, its lists and the HUD at once", recolor)

    # --- languages and formats ------------------------------------------------------------------------------------
    de = LANGUAGE_FILES.get("de", {})
    differs = [k for k, v in de.items() if k in lua_texts and lua_texts[k] != v and "%" not in v][:3]
    entries = {}
    for i, (k, v) in enumerate(de.items()):
        entries[f"l10n.texts.text({i})#name"] = k
        entries[f"l10n.texts.text({i})#text"] = v
    lua.globals().FO_SPEC_DE = lua.table_from(entries)
    lua.globals().FO_SPEC_KEYS = lua.table_from([k[3:] for k in differs])
    lang = ev("""
        local path = FarmOps.MOD_DIR .. "translations/translation_de.xml"
        local before = FAKE_XML[path]
        FAKE_XML[path] = FO_SPEC_DE
        local out = {default = FOSettings.byKey.language.default .. "/" .. tostring(FarmOps.languageTexts == nil)}
        local key = FO_SPEC_KEYS[1]
        out.english = FarmOps.text(key)
        FOSettings.set("language", "de")
        out.german = FarmOps.text(key)
        out.game = g_i18n:getText("fo_" .. key)
        FOSettings.set("language", "game")
        out.back = FarmOps.text(key)
        FAKE_XML[path] = before
        FO_SPEC_DE, FO_SPEC_KEYS = nil, nil
        return out
    """)
    key = differs[0][3:] if differs else "?"
    check(bool(differs) and lang.default == "game/true" and lang.english == lua_texts["fo_" + key] and lang.german == de["fo_" + key]
          and lang.game == lua_texts["fo_" + key] and lang.back == lang.english,
          "CORE-133 FarmOps follows the game's language by default; Settings > Look > Language sets another one for FarmOps alone",
          str(dict(lang)))

    formats = ev("""
        local saved = {}
        for _, name in ipairs({"formatMoney", "formatArea", "formatVolume", "formatDistance", "formatPeriod", "formatNumber"}) do
            saved[name] = g_i18n[name]
        end
        g_i18n.formatMoney = function(_, v) return "M(" .. v .. ")" end
        g_i18n.formatArea = function(_, v) return "A(" .. v .. ")" end
        g_i18n.formatVolume = function(_, v) return "V(" .. v .. ")" end
        g_i18n.formatDistance = function(_, v) return "D(" .. v .. ")" end
        g_i18n.formatPeriod = function(_, p, short) return "P(" .. p .. tostring(short) .. ")" end
        g_i18n.formatNumber = function(_, v, d) return "N(" .. v .. "," .. d .. ")" end
        local out = table.concat({FarmOps.formatMoney(1200), FarmOps.formatArea(2.5), FarmOps.formatVolume(300),
            FarmOps.formatDistance(40), FarmOps.periodName(1), FarmOps.periodName(14, true), FarmOps.formatNumber(7, 1)}, " ")
        for name, fn in pairs(saved) do g_i18n[name] = fn end
        local gs, GS = g_gameSettings, GameSettings
        out = out .. " " .. FarmOps.formatTemperature(20)
        GameSettings = {SETTING = {USE_FAHRENHEIT = "useF"}}
        g_gameSettings = {getValue = function(_, key) return key == "useF" end}
        out = out .. " " .. FarmOps.formatTemperature(20)
        g_gameSettings, GameSettings = gs, GS
        return out
    """)
    check(formats == "M(1200) A(2.5) V(300) D(40) P(1false) P(2true) N(7,1) 20 °C 68 °F",
          "CORE-134 money, numbers, areas, volumes, distances, months and temperatures use the game's formats and units", formats)

    # --- HUD ------------------------------------------------------------------------------------------------------
    hudpos = ev("""
        if FOScreen.getIsOpen() then FOScreen.instance:close() end
        local s = FarmOps.settings
        local saved = {s.hudPosition, s.hudScale}
        local out = {}
        local function box(pos, scale)
            s.hudPosition, s.hudScale = pos, scale
            local r = SPEC.capture(function() FOHud.draw() end).rects[1]
            return r
        end
        local tr = box("topRight", 1.0)
        local tl = box("topLeft", 1.0)
        local cr = box("centerRight", 1.0)
        local cl = box("centerLeft", 1.0)
        local close = function(a, b) return math.abs(a - b) < 1e-6 end
        out.topRight = close(tr.x + tr.w, 0.988) and close(tr.y + tr.h, 0.76)
        out.topLeft = close(tl.x, 0.012) and close(tl.y + tl.h, 0.70)
        out.centerRight = close(cr.x + cr.w, 0.988) and close(cr.y + cr.h / 2, 0.5)
        out.centerLeft = close(cl.x, 0.012) and close(cl.y + cl.h / 2, 0.5)
        local small, big = box("topRight", 0.8), box("topRight", 1.4)
        out.alpha = tr.color[4]
        out.scale = close(big.w / small.w, 1.75) and close(big.h / small.h, 1.75)
        out.default = FOSettings.byKey.hudPosition.default .. "/" .. FOSettings.byKey.hudScale.default
        local choices = {}
        for _, v in ipairs(FOSettings.byKey.hudPosition.choices) do choices[#choices + 1] = v end
        out.positions = table.concat(choices, " ")
        choices = {}
        for _, v in ipairs(FOSettings.byKey.hudScale.choices) do choices[#choices + 1] = FOSettings.byKey.hudScale.show(v) end
        out.sizes = table.concat(choices, ",")
        s.hudPosition, s.hudScale = saved[1], saved[2]
        return out
    """)
    check(hudpos.topRight is True and hudpos.topLeft is True and hudpos.centerRight is True and hudpos.centerLeft is True
          and hudpos.scale is True and hudpos.default == "topRight/1" and hudpos.positions == "topRight topLeft centerRight centerLeft custom"
          and hudpos.sizes == "80 %,90 %,100 %,110 %,125 %,140 %",
          "CORE-151 the HUD sits top right (default, below the game's messages), top left, center right, center left or at "
          "the own spot, at 80 to 140 % size", str(dict(hudpos)))
    check(abs(hudpos.alpha - 0.92) < 1e-6, "CORE-156 the panel's background is 92 % opaque", str(hudpos.alpha))

    drag = ev("""
        local s = FarmOps.settings
        local savedInput, savedPos, savedFns = Input, s.hudPosition, {}
        local B = {MOUSE_BUTTON_LEFT = 1, MOUSE_BUTTON_RIGHT = 3}
        Input = B
        local ib = g_inputBinding
        local cursor, contexts = false, {}
        for _, k in ipairs({"getShowMouseCursor", "setShowMouseCursor", "setContext", "revertContext", "registerActionEvent"}) do
            savedFns[k] = ib[k] or false
        end
        local back
        ib.getShowMouseCursor = function() return cursor end
        ib.setShowMouseCursor = function(_, v) cursor = v end
        ib.setContext = function(_, name) contexts[#contexts + 1] = name end
        ib.revertContext = function() contexts[#contexts] = nil end
        ib.registerActionEvent = function(_, action, target, fn) back = {action = action, run = function() fn(target) end} return true, 1 end
        local close = function(a, b) return math.abs(a - b) < 1e-6 end
        local function draw() return SPEC.capture(function() FOHud.draw() end) end
        local function mouse(x, y, down, up, button) FOListener:mouseEvent(x, y, down == true, up == true, button or 0) end
        local out = {}
        s.hudPosition, s.hudX, s.hudTop = "topRight", nil, nil
        FOHud.reset()
        draw()
        local p = FOHud.panel
        local function dragBy(dx, dy)
            local px, py = p.x + p.w / 2, p.top - 0.01
            mouse(px, py, true, false, B.MOUSE_BUTTON_LEFT)
            mouse(px + dx / 2, py + dy / 2)
            mouse(px + dx, py + dy)
            mouse(px + dx, py + dy, false, true, B.MOUSE_BUTTON_LEFT)
            mouse(0.5, 0.5)     -- the released panel stays
        end
        -- no cursor: nothing moves
        dragBy(-0.3, -0.1)
        out.noCursor = s.hudPosition
        cursor = true
        -- a menu is open: nothing moves
        g_gui.open = {}
        dragBy(-0.3, -0.1)
        g_gui.open = nil
        out.inMenu = s.hudPosition
        -- beside the panel, and a click without moving
        mouse(p.x - 0.01, p.top - 0.01, true, false, B.MOUSE_BUTTON_LEFT)
        mouse(0.4, 0.4)
        mouse(0.4, 0.4, false, true, B.MOUSE_BUTTON_LEFT)
        mouse(p.x + 0.01, p.top + 0.01, true, false, B.MOUSE_BUTTON_LEFT)
        mouse(0.4, 0.4)
        mouse(0.4, 0.4, false, true, B.MOUSE_BUTTON_LEFT)
        out.beside = s.hudPosition
        dragBy(0, 0)
        out.click = s.hudPosition
        dragBy(-0.3, -0.1)
        local r = draw().rects[1]
        out.dragged = s.hudPosition == "custom" and close(r.x, p.x - 0.3) and close(r.y + r.h, p.top - 0.1)
        out.dragInfo = s.hudPosition .. " " .. r.x .. " " .. (r.y + r.h) .. " from " .. p.x .. " " .. p.top
        -- a hidden panel can't be grabbed
        s.hudEnabled = false
        draw()
        out.hidden = FOHud.panel == nil
        s.hudEnabled = true
        -- saved and read again
        local path = FOSettings.getPath()
        local file = files[path]
        local x, top = s.hudX, s.hudTop
        FOSettings.save()
        s = FOSettings.load()
        out.saved = s.hudPosition == "custom" and s.hudX ~= nil and close(s.hudX, x) and close(s.hudTop, top)
        s.hudX, s.hudTop = nil, nil
        r = draw().rects[1]
        out.noValues = close(r.x + r.w, 0.988) and close(r.y + r.h, 0.76)
        -- always whole on the screen
        local function at(px, ptop)
            s.hudX, s.hudTop = px, ptop
            local q = draw().rects[1]
            return q.x > -1e-6 and q.x + q.w < 1 + 1e-6 and q.y > -1e-6 and q.y + q.h < 1 + 1e-6, q
        end
        local ok1, q1 = at(-0.2, 1.4)
        local ok2, q2 = at(1.5, -0.3)
        s.hudScale = 1.4
        local ok3 = at(0.95, 0.02)
        s.hudScale = 1
        out.inside = ok1 and ok2 and ok3 and close(q1.x, 0) and close(q1.y + q1.h, 1) and close(q2.x + q2.w, 1) and close(q2.y, 0)
        -- dragged past the edge: the saved spot is the one on the screen
        s.hudX, s.hudTop = 0.5, 0.6
        draw()
        p = FOHud.panel
        dragBy(0.9, 0.9)
        out.edge = close(s.hudX, 1 - p.w) and close(s.hudTop, 1)
        -- moving from the settings
        cursor = false
        FOScreen.open("settings", "hud")
        FOHud.requestMove()
        out.closes = not FOScreen.getIsOpen() and FOHud.movePending
        g_gui.open = {}
        FOHud.update(1)
        out.waits = not FOHud.moving and #contexts == 0
        g_gui.open = nil
        FOHud.update(1)
        local hint
        local function hasHint()
            for _, t in ipairs(draw().texts) do if t.text == FarmOps.text("hudx_moveHint") then return true end end
            return false
        end
        out.starts = FOHud.moving and cursor and #contexts == 1 and back.action == InputAction.MENU_BACK and hasHint()
        FOHud.update(1)
        out.once = #contexts == 1
        local function ended() return not FOHud.moving and not cursor and #contexts == 0 and not hasHint() end
        back.run()
        out.esc = ended()
        local function again() FOHud.requestMove() FOHud.update(1) draw() return FOHud.moving end
        out.right = again()
        mouse(0.5, 0.5, true, false, B.MOUSE_BUTTON_RIGHT)
        out.right = out.right and ended()
        out.menu = again()
        g_gui.open = {}
        FOHud.update(1)
        g_gui.open = nil
        out.menu = out.menu and ended()
        out.quit = again()
        FOHud.delete()
        out.quit = out.quit and ended()
        -- a right click with another mod's cursor leaves that cursor alone
        cursor = true
        draw()
        mouse(0.5, 0.5, true, false, B.MOUSE_BUTTON_RIGHT)
        out.othersCursor = cursor and #contexts == 0
        for k, v in pairs(savedFns) do ib[k] = v or nil end
        Input = savedInput
        files[path] = file
        s.hudX, s.hudTop = nil, nil
        FOSettings.set("hudPosition", savedPos)
        FOSettings.dirty = false
        FOHud.reset()
        return out
    """)
    info = str(dict(drag))
    check(drag.dragged is True, "CORE-152 the player drags the panel with the mouse; that makes the position the own spot", info)
    check(drag.noCursor == "topRight" and drag.inMenu == "topRight" and drag.hidden is True,
          "CORE-152 nothing is dragged without a mouse cursor, in a menu or while the panel is hidden", info)
    check(drag.beside == "topRight" and drag.click == "topRight",
          "CORE-152 a click without moving and a press beside the panel change nothing", info)
    check(drag.saved is True and drag.noValues is True,
          "CORE-153 the own spot is saved and read again; without saved values it is top right", info)
    check(drag.inside is True and drag.edge is True, "CORE-154 the panel always stays whole on the screen", info)
    check(drag.closes is True and drag.waits is True and drag.starts is True and drag.once is True,
          "CORE-155 moving starts once the window has closed: cursor, own controls, and the panel says how to finish", info)
    check(drag.esc is True and drag.right is True and drag.menu is True and drag.quit is True and drag.othersCursor is True,
          "CORE-155 Esc, a right click, a menu or leaving the savegame ends moving and gives the controls back", info)

    alerts = ev("""
        local getAlerts = FOData.getAlerts
        local settings = FarmOps.settings
        SPEC.alerts = {{key = "c", severity = 3, title = "Barn on fire"}, {key = "w1", severity = 2, title = "Low fuel"},
                       {key = "w2", severity = 2, title = "Silo full"}, {key = "i", severity = 1, title = "Info only"}}
        FOData.getAlerts = function() return SPEC.alerts end
        local lines = FOHud.collectLines(settings)
        local out = {}
        local balance = SPEC.find(lines, "pair", FarmOps.text("hud_balance"))
        out.balance = balance ~= nil and balance.value == FarmOps.formatMoney(FarmOps.getBalance())
        local alert = SPEC.find(lines, "alert")
        out.alert = alert ~= nil and alert.text .. "/" .. alert.color or "none"
        out.more = SPEC.find(lines, "small", FarmOps.text("hud_moreAlerts", 2)) ~= nil
        SPEC.alerts = {{key = "w1", severity = 2, title = "Low fuel"}}
        lines = FOHud.collectLines(settings)
        out.one = (SPEC.find(lines, "alert") or {}).color .. tostring(SPEC.find(lines, "small", FarmOps.text("hud_moreAlerts", 0)) == nil)
        SPEC.alerts = {{key = "i", severity = 1, title = "Info only"}}
        lines = FOHud.collectLines(settings)
        local good = SPEC.find(lines, "small", FarmOps.text("hud_allGood"))
        out.none = good ~= nil and good.color == "good" and SPEC.find(lines, "alert") == nil
        FOData.getAlerts = getAlerts
        return out
    """)
    check(alerts.balance is True and alerts.alert == "Barn on fire/bad" and alerts.more is True and alerts.one == "warntrue"
          and alerts.none is True and T("hud_allGood") == "Nothing urgent" and T("hud_moreAlerts", 2) == "+ 2 more",
          "CORE-143 the HUD shows the balance and the most urgent alert in its color with '+ n more', or 'Nothing urgent'",
          str(dict(alerts)))

    field = ev("""
        local settings = FarmOps.settings
        local x, z = FarmOps.getPlayerPosition()
        local point = FOFields.at(x, z)
        local out = {own = point ~= nil and point.field.isOwn == true}
        local computeNeeds = FOFields.computeNeeds
        FOFields.computeNeeds = function()
            return {{key = "weed"}, {key = "fertilize"}, {key = "lime"}, {key = "plow"}, {key = "roll"}}
        end
        FOHud.field = point
        local lines = FOHud.collectLines(settings)
        out.needs = SPEC.find(lines, "small", FarmOps.text("hud_needs", FarmOps.text("work_weed") .. ", " .. FarmOps.text("work_fertilize")
            .. ", " .. FarmOps.text("work_lime"))) ~= nil
        local fert = SPEC.find(lines, "pair", FarmOps.text("hud_fertilizer"))
        out.fert = fert ~= nil and fert.value or "none"
        out.fertWant = string.format("%d / %d", point.spray or 0, point.sprayMax or 0)
        local pfText = FOPF.describe(point.pf)
        out.pf = pfText ~= nil and SPEC.find(lines, "small", pfText) ~= nil
        FOFields.computeNeeds = function() return {} end
        lines = FOHud.collectLines(settings)
        out.noNeeds = SPEC.find(lines, "small", FarmOps.text("hud_noNeeds")) ~= nil
        -- a Not farmed field says so instead of its needs
        FOFields.computeNeeds = computeNeeds
        local info = {}
        for k, v in pairs(point.field) do info[k] = v end
        info.notFarmed = true
        local copy = {}
        for k, v in pairs(point) do copy[k] = v end
        copy.field = info
        FOHud.field = copy
        lines = FOHud.collectLines(settings)
        out.notFarmed = SPEC.find(lines, "small", FarmOps.text("fld_notFarmed")) ~= nil and SPEC.find(lines, "pair", FarmOps.text("hud_fertilizer")) == nil
        -- without Precision Farming (the setting off) there is no soil line
        settings.usePrecisionFarming = false
        FOPF.sampleCache = {}
        local noPf = FOFields.at(x, z)
        settings.usePrecisionFarming = true
        FOPF.sampleCache = {}
        out.noPf = noPf.pf == nil or FOPF.describe(noPf.pf) == nil
        FOHud.field = nil
        return out
    """)
    check(field.own is True and field.needs is True and field.fert == field.fertWant and field.pf is True and field.noNeeds is True
          and field.notFarmed is True and field.noPf is True,
          "CORE-145 an own field adds up to 3 needs (or none), the fertilizer level and PF soil data; Not farmed says so",
          str(dict(field)))

    machine = ev("""
        local settings = FarmOps.settings
        local function fills(v, units)
            v.getFillUnits = function() return units end
            v.getFillUnitFillLevel = function(_, i) return units[i] and units[i].level end
            v.getFillUnitCapacity = function(_, i) return units[i] and units[i].cap end
            v.getFillUnitFillType = function(_, i) return units[i] and units[i].ft end
        end
        local root, sprayer, seeder, trailer = {}, {}, {}, {}
        SPEC.speed, SPEC.ai, SPEC.sprayOn = 12, false, true
        root.getFullName = function() return "Spec Tractor 7" end
        root.getRootVehicle = function() return root end
        root.getChildVehicles = function() return {root, sprayer, seeder, trailer} end
        root.getLastSpeed = function() return SPEC.speed end
        root.getIsAIActive = function() return SPEC.ai end
        sprayer.getFullName = function() return "Spec Sprayer" end
        sprayer.getIsTurnedOn = function() return SPEC.sprayOn end
        sprayer.spec_sprayer = {usageScale = {default = 1}}
        sprayer.getSprayerFillUnitIndex = function() return 1 end
        local water = g_fillTypeManager:getFillTypeIndexByName("WATER")
        local fert = g_fillTypeManager:getFillTypeIndexByName("FERTILIZER")
        fills(sprayer, {{level = 1500, cap = 3000, ft = water}})
        seeder.getFullName = function() return "Spec Seeder" end
        seeder.spec_sowingMachine = {seeds = {WHEAT.index}, currentSeed = 1, fillUnitIndex = 1}
        seeder.spec_sprayer = {usageScale = {default = 1}}
        seeder.getSprayerFillUnitIndex = function() return 2 end
        fills(seeder, {{level = 800, cap = 1000, ft = g_fillTypeManager:getFillTypeIndexByName("SEEDS")}, {level = 200, cap = 500, ft = fert}})
        trailer.getFullName = function() return "Spec Trailer" end
        trailer.spec_trailer = {}
        fills(trailer, {{level = 100, cap = 1000, ft = water}})
        local savedSpray = g_sprayTypeManager
        g_sprayTypeManager = {getSprayTypeByFillTypeIndex = function(_, ft) return {litersPerSecond = 0.0025} end}
        local getVehicle = g_localPlayer.getCurrentVehicle
        g_localPlayer.getCurrentVehicle = function() return root end
        local function lines()
            FOHud.machine = FOHud.readMachine()
            return FOHud.collectLines(settings)
        end
        local out = {}
        local l = lines()
        out.title = SPEC.find(l, "title", "Spec Tractor 7") ~= nil
        local status = SPEC.find(l, "pair", FarmOps.text("hudx_status"))
        out.working = status ~= nil and status.value == FarmOps.text("hudx_kind_spray") .. "  ·  " .. FarmOps.text("hudx_speed", 12)
        local spray = SPEC.find(l, "pair", FarmOps.getFillTypeTitle(water))
        out.spray = spray ~= nil and spray.value == FarmOps.text("hudx_rate", FarmOps.formatNumber(90, 0)) .. "  ·  "
            .. FarmOps.formatPercent(0.5) .. "  ·  " .. FarmOps.formatVolumeShort(1500)
        out.sow = SPEC.find(l, "pair", FarmOps.text("hudx_sowing", WHEAT.fillType.title)) ~= nil
        out.fert = SPEC.find(l, "small", FarmOps.text("hudx_withFertilizer", FarmOps.getFillTypeTitle(fert))) ~= nil
        out.attached = SPEC.find(l, "small", FOHud.shorten(FarmOps.text("hudx_attached", "Spec Sprayer, Spec Seeder, Spec Trailer"), 46)) ~= nil
            and string.find(FarmOps.text("hudx_attached", "Spec Sprayer"), "Spec Sprayer", 1, true) ~= nil
        local pairs_ = 0
        for _, line in ipairs(l) do
            if line.kind == "pair" and (line.label == FarmOps.getFillTypeTitle(water) or line.label == FarmOps.text("hudx_sowing", WHEAT.fillType.title)) then
                pairs_ = pairs_ + 1
            end
        end
        out.two = pairs_ == 2
        SPEC.sprayOn, SPEC.ai = false, true
        l = lines()
        out.helper = (SPEC.find(l, "pair", FarmOps.text("hudx_status")) or {}).value == FarmOps.text("hudx_helper") .. "  ·  " .. FarmOps.text("hudx_speed", 12)
        SPEC.ai = false
        l = lines()
        out.driving = (SPEC.find(l, "pair", FarmOps.text("hudx_status")) or {}).value == FarmOps.text("hudx_driving") .. "  ·  " .. FarmOps.text("hudx_speed", 12)
        SPEC.speed = 0
        l = lines()
        out.stopped = (SPEC.find(l, "pair", FarmOps.text("hudx_status")) or {}).value == FarmOps.text("hudx_stopped")
        g_localPlayer.getCurrentVehicle = getVehicle
        g_sprayTypeManager = savedSpray
        FOHud.machine = nil
        return out
    """)
    check(all(machine[k] is True for k in ("title", "working", "spray", "sow", "fert", "attached", "two", "helper", "driving", "stopped")),
          "CORE-146 in a vehicle the HUD shows the machine: name, what it does (work, helper, driving with speed, stopped), "
          "product, rate and fill of up to 2 implements, a seeder's fertilizer, the attached implements", str(dict(machine)))

    job = ev("""
        local x, z = FarmOps.getPlayerPosition()
        local job = FOHud.findJob(x, z)
        local out = {found = job ~= nil}
        if job == nil then return out end
        local nearest = true
        for _, info in ipairs(FOFields.getOwn()) do
            local d = FarmOps.distance(x, z, info.x, info.z)
            if FOMapLayers.urgentNeed(info) ~= nil and d < job.distance - 1e-6 then nearest = false end
        end
        out.nearest = nearest and FOMapLayers.urgentNeed(job.info) ~= nil
        local far = FOHud.findJob(x + 5000, z + 5000)
        out.notHere = far ~= nil and far.distance > 1000
        local settings = FarmOps.settings
        FOHud.job = job
        local other
        for _, info in ipairs(FOFields.getAll()) do if info.id ~= job.info.id then other = info end end
        FOHud.field = {field = other}
        local line = SPEC.find(FOHud.collectLines(settings), "pair", FarmOps.text("hudx_nextJob"))
        out.away = line ~= nil and line.value == FOFields.displayName(job.info) .. "  ·  " .. FarmOps.formatDistance(job.distance) .. " " .. job.direction
        FOHud.field = {field = job.info}
        line = SPEC.find(FOHud.collectLines(settings), "pair", FarmOps.text("hudx_nextJob"))
        out.here = line ~= nil and line.value == FOFields.displayName(job.info) .. "  ·  " .. FarmOps.text("hudx_here")
        FOHud.job, FOHud.field = nil, nil
        return out
    """)
    check(job.found is True and job.nearest is True and job.away is True and job.here is True and job.notHere is True,
          "CORE-147 the HUD names the nearest own field that needs work now, with distance and direction, or 'here'", str(dict(job)))

    switches = ev("""
        local s = FarmOps.settings
        local saved = {}
        local keys = {"hudField", "hudMoney", "hudAlerts", "hudxMachine", "hudxNearestJob"}
        for _, k in ipairs(keys) do saved[k] = s[k] end
        local out = {}
        local defaults = {}
        for _, k in ipairs(keys) do defaults[#defaults + 1] = tostring(FOSettings.byKey[k].default) .. FOSettings.byKey[k].group end
        out.defaults = table.concat(defaults, ",")
        FOHud.reset(); FOHud.update(1)
        out.allOn = FOHud.field ~= nil and FOHud.job ~= nil
        s.hudMoney = false
        local l = FOHud.collectLines(s)
        out.money = SPEC.find(l, "pair", FarmOps.text("hud_balance")) == nil and (SPEC.find(l, "alert") ~= nil or SPEC.find(l, "small", FarmOps.text("hud_allGood")) ~= nil)
        s.hudMoney, s.hudAlerts = true, false
        l = FOHud.collectLines(s)
        out.alerts = SPEC.find(l, "alert") == nil and SPEC.find(l, "small", FarmOps.text("hud_allGood")) == nil and SPEC.find(l, "pair", FarmOps.text("hud_balance")) ~= nil
        s.hudAlerts, s.hudField, s.hudxNearestJob = true, false, false
        FOHud.reset(); FOHud.update(1)
        out.field = FOHud.field == nil and FOHud.job == nil
        s.hudField, s.hudxNearestJob = true, true
        local getVehicle = g_localPlayer.getCurrentVehicle
        local v = {getFullName = function() return "V" end}
        g_localPlayer.getCurrentVehicle = function() return v end
        FOHud.reset(); FOHud.update(1)
        local withMachine = FOHud.machine ~= nil
        s.hudxMachine = false
        FOHud.reset(); FOHud.update(1)
        out.machine = withMachine and FOHud.machine == nil
        g_localPlayer.getCurrentVehicle = getVehicle
        for _, k in ipairs(keys) do s[k] = saved[k] end
        FOHud.reset()
        return out
    """)
    check(switches.defaults == "truehud,truehud,truehud,truehud,truehud" and switches.allOn is True and switches.money is True
          and switches.alerts is True and switches.field is True and switches.machine is True,
          "CORE-148 balance, alerts, field, machine and next job each have their own switch in Settings > HUD", str(dict(switches)))

    timing = ev("""
        local counts = {field = 0, machine = 0, job = 0}
        local at, read, find = FOFields.at, FOHud.readMachine, FOHud.findJob
        FOFields.at = function(...) counts.field = counts.field + 1 return at(...) end
        FOHud.readMachine = function(...) counts.machine = counts.machine + 1 return read(...) end
        FOHud.findJob = function(...) counts.job = counts.job + 1 return find(...) end
        local function c() return counts.field .. counts.machine .. counts.job end
        FOHud.reset()
        local steps = {}
        for _, dt in ipairs({1, 499, 1, 500, 1000}) do
            FOHud.update(dt)
            steps[#steps + 1] = c()
        end
        -- a dedicated server reads and draws nothing
        g_dedicatedServer = {}
        FOHud.update(5000)
        rendered = {}
        local drawn = SPEC.capture(function() FOHud.draw() end)
        g_dedicatedServer = nil
        steps[#steps + 1] = c() .. "/" .. #drawn.texts .. #drawn.rects
        FOFields.at, FOHud.readMachine, FOHud.findJob = at, read, find
        FOHud.reset()
        return table.concat(steps, " ") .. " " .. FOHud.FIELD_INTERVAL .. "," .. FOHud.MACHINE_INTERVAL .. "," .. FOHud.JOB_INTERVAL
    """)
    check(timing == "111 111 121 231 342 342/00 1000,500,2000",
          "CORE-149 the HUD reads the field every second, the machine twice a second, the next job every 2 seconds; "
          "a dedicated server draws none", timing)

    # --- notifications --------------------------------------------------------------------------------------------
    notify = ev("""
        local getAlerts = FOData.getAlerts
        local saved = {list = FONotify.list, seen = FONotify.seen, active = FONotify.active, first = FONotify.first, timer = FONotify.timer}
        local env = g_currentMission.environment
        local day = env.currentMonotonicDay
        SPEC.alerts = {}
        FOData.getAlerts = function() return SPEC.alerts end
        local A = {key = "spec.a", severity = 2, category = "fields", title = "Field 3 needs lime", module = "fields", tab = "list", rowKey = 3}
        local out = {}
        local function popups() return #notifications end
        FONotify.reset()
        local p0 = popups()
        SPEC.alerts = {A}
        FONotify.check()
        out.quiet = #FONotify.list .. "/" .. (popups() - p0)
        FONotify.check()
        out.still = #FONotify.list .. "/" .. (popups() - p0)
        SPEC.alerts = {}
        FONotify.check()
        SPEC.alerts = {A}
        FONotify.check()
        out.sameDay = #FONotify.list .. "/" .. (popups() - p0)
        env.currentMonotonicDay = day + 1
        FONotify.check()
        out.nextDayStill = #FONotify.list .. "/" .. (popups() - p0)
        SPEC.alerts = {}
        FONotify.check()
        SPEC.alerts = {A}
        FONotify.check()
        out.back = #FONotify.list .. "/" .. (popups() - p0) .. "/" .. tostring(notifications[#notifications])
        local e = FONotify.list[1]
        out.entry = tostring(e.read) .. "/" .. tostring(e.module) .. "/" .. tostring(e.tab) .. "/" .. tostring(e.rowKey) .. "/"
            .. tostring(type(e.stamp) == "table" and e.stamp.monotonicDay == day + 1)
        env.currentMonotonicDay = day
        -- same title twice in one check, and another one
        FONotify.reset()
        FONotify.first = false
        p0 = popups()
        SPEC.alerts = {{key = "s1", severity = 2, category = "storage", title = "Silo full"}, {key = "s2", severity = 2, category = "storage", title = "Silo full"},
                       {key = "s3", severity = 2, category = "storage", title = "Barn full"}}
        FONotify.check()
        out.sameTitle = #FONotify.list .. "/" .. (popups() - p0)
        -- the 100 newest
        FONotify.list = {}
        for i = 1, 105 do FONotify.push({key = "n" .. i, severity = 2, category = "fields", title = "N" .. i}, true) end
        out.max = #FONotify.list .. "/" .. FONotify.list[1].title .. "/" .. FONotify.list[100].title .. "/" .. FONotify.MAX
        -- no farm: no notifications; a dedicated server makes none
        p0 = popups()
        FONotify.reset()
        FONotify.first = false
        local getFarmId = g_currentMission.getFarmId
        g_currentMission.getFarmId = function() return 0 end
        FONotify.check()
        g_currentMission.getFarmId = getFarmId
        out.noFarm = #FONotify.list .. "/" .. (popups() - p0)
        local check = FONotify.check
        local checks = 0
        FONotify.check = function() checks = checks + 1 end
        g_dedicatedServer = {}
        FONotify.timer = 0
        FONotify.update(20000)
        g_dedicatedServer = nil
        FONotify.timer = 0
        FONotify.update(1)
        out.dedicated = checks .. "/" .. FONotify.CHECK_INTERVAL
        FONotify.check = check
        FOData.getAlerts = getAlerts
        for k, v in pairs(saved) do FONotify[k] = v end
        return out
    """)
    check(notify.quiet == "1/0", "CORE-162 alerts that exist when the savegame loads go into the center quietly", notify.quiet)
    check(notify.still == "1/0" and notify.sameDay == "1/0" and notify.nextDayStill == "1/0"
          and notify.back == "2/1/" + T("ui_brand") + ": Field 3 needs lime",
          "CORE-163 the same alert pops up at most once per in-game day, and again only after it went away",
          f"{notify.still} {notify.sameDay} {notify.nextDayStill} {notify.back}")
    check(notify.sameTitle == "3/2", "CORE-167 new alerts with the same title pop up once; each goes into the center", notify.sameTitle)
    check(notify.entry == "false/fields/list/3/true" and notify.max == "100/N105/N6/100",
          "CORE-164 the center keeps the 100 newest notifications with their time, read or unread, and a link to the tab and row",
          f"{notify.entry} {notify.max}")
    check(notify.noFarm == "0/0" and notify.dedicated == "1/10000",
          "CORE-166 a player without a farm gets no notifications; a dedicated server makes none",
          f"{notify.noFarm} {notify.dedicated}")

    # --- shared farm data -----------------------------------------------------------------------------------------
    shared = ev("""
        local out = {}
        FOShared.registerKind("zzspecNote", {max = 5})
        FOShared.put("zzspecNote", "a", {text = "farm one's note"}, 1)
        local tasks = #FOShared.getTasks(1)
        FOShared.request({kind = "task", op = "add", farmId = 1, text = "Spec shared task", author = "Player One"})
        local id = FOShared.getTasks(1)[#FOShared.getTasks(1)].id
        out.now = (#FOShared.getTasks(1) - tasks) .. "/" .. #sentToServer
        local getFarmId = g_currentMission.getFarmId
        local seen = {}
        for _, farmId in ipairs({1, 1, 2}) do
            g_currentMission.getFarmId = function() return farmId end
            local has = false
            for _, t in ipairs(FOShared.getTasks()) do if t.id == id then has = true end end
            seen[#seen + 1] = tostring(has) .. tostring(FOShared.get("zzspecNote", "a") ~= nil)
        end
        g_currentMission.getFarmId = getFarmId
        out.seen = table.concat(seen, " ")
        -- a client: the change goes to the server and shows once the server sends it back
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        local isServer = g_currentMission.getIsServer
        g_currentMission.getIsServer = function() return false end
        local sent = #sentToServer
        local before = #FOShared.getTasks(1)
        FOShared.request({kind = "task", op = "add", farmId = 1, text = "From this client"})
        out.client = (#sentToServer - sent) .. "/" .. (#FOShared.getTasks(1) - before)
        local event = sentToServer[#sentToServer]
        g_currentMission.getIsServer = isServer
        event.record.id = 9001
        streamReset()
        event:writeStream(1, {})
        local echo = FOSharedEvent.emptyNew()
        echo:readStream(1, {getIsServer = function() return true end})
        out.echo = #FOShared.getTasks(1) - before
        g_currentMission.missionDynamicInfo.isMultiplayer = false
        FOShared.request({kind = "task", op = "delete", farmId = 1, id = 9001})
        FOShared.request({kind = "task", op = "delete", farmId = 1, id = id})
        FOShared.remove("zzspecNote", "a", 1)
        FOShared.kinds.zzspecNote = nil
        FOShared.store.zzspecNote = nil
        return out
    """)
    check(shared.seen == "truetrue truetrue falsefalse",
          "CORE-180 the farm's shared data (tasks, kinds of the modules) belongs to the farm: its players see the same, "
          "another farm doesn't", shared.seen)
    check(shared.now.startswith("1/") and shared.client == "1/0" and shared.echo == 1,
          "CORE-183 in single player a change applies at once; a client's change goes to the server and shows once it comes back",
          f"{shared.now} {shared.client} {shared.echo}")

    first_format = ev("""
        FOShared.save()
        local path = FOShared.getSavePath()
        local current = files[path]
        files[path] = {
            ["farmOps.records.record(0)#kind"] = "task", ["farmOps.records.record(0)#op"] = "add",
            ["farmOps.records.record(0)#farmId"] = "1", ["farmOps.records.record(0)#id"] = "77",
            ["farmOps.records.record(0)#text"] = "Task from 1.0.0.0", ["farmOps.records.record(0)#done"] = "true",
            ["farmOps.records.record(1)#kind"] = "plan", ["farmOps.records.record(1)#op"] = "set",
            ["farmOps.records.record(1)#farmId"] = "1", ["farmOps.records.record(1)#fieldId"] = "3",
            ["farmOps.records.record(1)#year"] = "4", ["farmOps.records.record(1)#crop"] = "CANOLA",
            ["farmOps#nextId"] = 80,
        }
        FOShared.load()
        local task = FOShared.getTasks(1)[1]
        local out = tostring(task and task.id) .. "/" .. tostring(task and task.text) .. "/" .. tostring(task and task.done) .. "/"
            .. tostring(FOShared.getPlannedCrop(3, 4, 1)) .. "/" .. FOShared.nextId
        files[path] = current
        FOShared.load()
        return out
    """)
    check(first_format == "77/Task from 1.0.0.0/true/CANOLA/80",
          "CORE-182 a farmOps.xml in the first format (FarmOps 1.0.0.0) still loads", first_format)

    # --- server logs ----------------------------------------------------------------------------------------------
    logs200 = ev("""
        local users = g_currentMission.userManager.users
        g_currentMission.userManager.users = {users[1]}
        FOServerLog.addDailySampler("zzspecDaily", function(farmId) return {farm = farmId} end)
        FOServerLog.lastDay = nil
        FOServerLog.update(1)
        local b = FOServerLog.get("zzspecDaily", 2)
        local out = #b .. "/" .. tostring(b[1] and b[1].farm)
        FOServerLog.save()
        local path = FOServerLog.getSavePath()
        out = out .. "/" .. tostring(path == g_currentMission.missionInfo.savegameDirectory .. "/farmOpsLogs.xml")
        local found = false
        for k, v in pairs(files[path] or {}) do if v == "zzspecDaily" then found = true end end
        out = out .. "/" .. tostring(found)
        for i = #FOServerLog.samplers, 1, -1 do
            if FOServerLog.samplers[i].name == "zzspecDaily" then table.remove(FOServerLog.samplers, i) end
        end
        FOServerLog.logs.zzspecDaily = nil
        FOServerLog.defs.zzspecDaily = nil
        g_currentMission.userManager.users = users
        return out
    """)
    check(logs200 == "1/2/true/true",
          "CORE-200 the server keeps logs per farm, also for a farm none of whose players is online, saved as farmOpsLogs.xml",
          logs200)

    # --- history on this PC ---------------------------------------------------------------------------------------
    hist = ev("""
        local out = {}
        out.path = FOHistory.getPath()
        local info = g_currentMission.missionDynamicInfo
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        local isServer = g_currentMission.getIsServer
        g_currentMission.getIsServer = function() return false end
        info.serverName = "Spec Server!"
        out.client = FarmOps.getSavegameKey()
        info.serverName = nil
        g_currentMission.getIsServer = isServer
        g_currentMission.missionDynamicInfo.isMultiplayer = false
        local sent, broad = #sentToServer, #broadcasted
        FOHistory.sampleFields()
        FOHistory.sampleDay()
        FOHistory.save()
        out.net = (#sentToServer - sent) .. "/" .. (#broadcasted - broad)
        return out
    """)
    check(hist.path == "profile/modSettings/FS25_FarmOps/history/sg1_FS25_Test_SampleMap.xml"
          and hist.client == "mp_Spec_Server__FS25_Test_SampleMap" and hist.net == "0/0",
          "CORE-210 each PC keeps its history in modSettings/FS25_FarmOps/history/<savegame>.xml (slot and map, on a client "
          "server and map); nothing goes over the network", str(dict(hist)))

    daily = ev("""
        local env = g_currentMission.environment
        local day = env.currentMonotonicDay
        local saved = {prices = FOHistory.prices, money = FOHistory.money, lastDay = FOHistory.lastDay}
        FOHistory.prices, FOHistory.money, FOHistory.lastDay = {}, {}, nil
        FOHistory.sampleDay()
        FOHistory.sampleDay()
        local goods, oneDay = 0, true
        for _, list in pairs(FOHistory.prices) do
            goods = goods + 1
            if #list ~= 1 then oneDay = false end
        end
        local best = 0
        for index, price in pairs(FOMarket.getBestPrices()) do
            if FarmOps.getFillTypeName(index) ~= nil and price ~= nil and price > 0 then best = best + 1 end
        end
        local out = goods .. "/" .. best .. "/" .. tostring(oneDay) .. "/" .. #FOHistory.money
        for i = 1, 80 do
            env.currentMonotonicDay = day + i
            FOHistory.sampleDay()
        end
        local longest = 0
        for _, list in pairs(FOHistory.prices) do longest = math.max(longest, #list) end
        out = out .. "/" .. longest .. "/" .. #FOHistory.money .. "/" .. FOHistory.money[#FOHistory.money].day - day
            .. "/" .. tostring(FOHistory.money[#FOHistory.money].balance == FarmOps.getBalance())
        env.currentMonotonicDay = day
        for k, v in pairs(saved) do FOHistory[k] = v end
        return out
    """)
    parts = daily.split("/")
    check(len(parts) == 8 and int(parts[0]) > 0 and parts[0] == parts[1] and parts[2:] == ["true", "1", "36", "72", "80", "true"],
          "CORE-211 once per in-game day the best price of every good (last 36 days) and the balance (last 72 days)", daily)

    saves = ev("""
        local save = FOHistory.save
        local n = 0
        FOHistory.save = function(...) n = n + 1 return save(...) end
        ItemSystem.save()
        local a = n
        FOMain.historyTimer = 1
        FOListener:update(2)
        local b = n
        FOHistory.save = save
        return a .. "/" .. b .. "/" .. FOMain.HISTORY_SAVE_INTERVAL
    """)
    check(saves == "1/2/600000", "CORE-214 the history is written when the game saves and every 10 minutes", saves)

    # --- console and log ------------------------------------------------------------------------------------------
    version = lua.eval("FarmOps.VERSION")
    line = [x for x in lua.eval("logs").values() if str(x).startswith(f"[FarmOps] v{version} loaded:")]
    check(len(line) >= 1 and re.fullmatch(rf"\[FarmOps\] v{re.escape(version)} loaded: 17 modules, server true, multiplayer false, "
                                          r"settings profile/modSettings/FS25_FarmOps/settings\.xml", line[0]) is not None,
          "CORE-220 log.txt gets '[FarmOps] v<version> loaded: <n> modules, server ..., multiplayer ..., settings <path>'",
          str(line[:1]))

    info = ev("""
        local text = FOMain:consoleInfo()
        local function has(s) return string.find(text, s, 1, true) ~= nil end
        local out = {}
        out.head = has(string.format("FarmOps %s  farm %d  server true  multiplayer false", FarmOps.VERSION, FarmOps.getFarmId()))
        out.fields = has(string.format("fields %d (own %d, not farmed %d), crops %d, plantable %d", #FOFields.getAll(), #FOFields.getOwn(),
            #FOFields.getOwn(true) - #FOFields.getOwn(), #FOCrops.getAll(), #FOCrops.getPlantable()))
        out.pf = has("precision farming " .. tostring(FOPF.isActive()))
        out.map = has("map picture maps/overview.dds, world size " .. tostring(FOMap.getWorldSize()))
        out.counts = has(string.format("alerts %d, notifications %d, shared records %d", #FOData.getAlerts(), #FONotify.list, #FOShared.allRecords()))
        local modules = true
        for _, m in ipairs(FarmOps.modules) do
            if not has(string.format("module %s: %d tabs", m.id, #m.tabs)) then modules = false end
        end
        out.modules = modules
        local cmd = consoleCommands.farmOpsInfo
        out.command = cmd ~= nil and cmd.target == FOMain and cmd.fn == "consoleInfo"
        return out
    """)
    check(all(info[k] is True for k in ("head", "fields", "pf", "map", "counts", "modules")),
          "CORE-221 farmOpsInfo prints version, farm, server, multiplayer, fields, crops, PF, map picture and size, alerts, "
          "notifications, shared records and every module with its tabs", str(dict(info)))

    # leaving and loading a savegame, in a second game
    other = fresh()
    left = other.eval("""(function()
        local out = {}
        out.loaded = consoleCommands.farmOpsInfo ~= nil
        FOHistory.addActivity("Spec activity before leaving", "info")
        local path = FOHistory.getPath()
        for _, l in ipairs(modListeners) do l:deleteMap() end
        out.removed = consoleCommands.farmOpsInfo == nil
        local written = false
        for k, v in pairs(files[path] or {}) do if v == "Spec activity before leaving" then written = true end end
        out.written = written
        FOHistory.reset()
        for _, l in ipairs(modListeners) do l:loadMap("test") end
        out.back = consoleCommands.farmOpsInfo ~= nil
        out.read = FOHistory.activity[1] ~= nil and FOHistory.activity[1].text == "Spec activity before leaving"
        out.errors = #errors
        return out
    end)()""")
    check(left.loaded is True and left.removed is True and left.back is True,
          "CORE-222 farmOpsInfo exists while a savegame is loaded and is removed when leaving it", str(dict(left)))
    check(left.written is True and left.read is True and left.errors == 0,
          "CORE-214 the history is written when leaving the savegame and read again when it loads", str(dict(left)))

    # --- build rules ----------------------------------------------------------------------------------------------
    source_lua = sorted(p for p in (ROOT / "scripts").rglob("*.lua"))
    big = [p.name for p in source_lua if p.stat().st_size > 512 * 1024]
    with tempfile.TemporaryDirectory() as tmp:
        out_zip = pathlib.Path(tmp) / "FS25_FarmOps.zip"
        run = subprocess.run([_sys.executable, str(ROOT / "tools" / "build_zip.py"), str(out_zip)], capture_output=True, text=True)
        check(run.returncode == 0 and out_zip.exists(), "CORE-230 tools/build_zip.py builds the zip", (run.stderr or run.stdout)[-300:])
        if out_zip.exists():
            with zipfile.ZipFile(out_zip) as zf:
                names = zf.namelist()
                datas = {n: zf.read(n) for n in names}
            want = {"modDesc.xml", "icon_FarmOps.dds", "gui/FarmOpsScreen.xml", "gui/farmOps_ui.dds"}
            want |= {p.relative_to(ROOT).as_posix() for p in source_lua}
            want |= {p.relative_to(ROOT).as_posix() for p in (ROOT / "translations").glob("*.xml")}
            check(set(names) == want and len(names) == len(want),
                  "CORE-230 the zip holds modDesc.xml, the icon, the window file and its texture, the scripts and the translations; "
                  "nothing else", str(sorted(set(names) ^ want))[:300])
            check(len(names) <= 128, "CORE-232 the zip holds at most 128 files", str(len(names)))
            lua_sizes = [len(d) for n, d in datas.items() if n.endswith(".lua")]
            check(not big and lua_sizes and max(lua_sizes) <= 512 * 1024, "CORE-233 no Lua file is bigger than 0.5 MB",
                  f"{big} {max(lua_sizes) if lua_sizes else 0}")
            bad_type = [n for n in names if not n.endswith((".xml", ".lua", ".dds"))]
            bad_path = [n for n in names if "\\" in n]
            bad_hash = [n for n, d in datas.items() if hashlib.sha256(d).digest() != hashlib.sha256((ROOT / n).read_bytes()).digest()]
            check(not bad_type and not bad_path and not bad_hash,
                  "CORE-234 the zip holds only .xml, .lua and .dds files, with forward-slash paths and the source's SHA-256",
                  f"{bad_type} {bad_path} {bad_hash}"[:300])

    lua.execute("SPEC = nil")
    caused = list(lua.eval("errors").values())[errors_before:]
    check(not caused, "the core data checks cause no errors", " | ".join(caused)[:300])


_spec_core_data()
