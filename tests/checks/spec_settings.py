# Settings (docs/specs/settings.md): storage of the player's settings, the Settings module and its tabs (Look, HUD,
# Notifications, Menu, Data, Game, Integrations, Modules). Runs inside tests/test_offline.py (globals: lua, check,
# lua_texts, scripts, to_tree, root_el, LANGUAGE_FILES, ROOT, ...). The language list is made when the scripts load,
# from the translation files there are: that part, and leaving the savegame, run in a second, fresh Lua state.


def _spec_settings():
    import lupa.lua51 as _lua51

    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    def T(key, *args):
        return lua.eval("FarmOps.text")(key, *args)

    def fresh(fake_xml):
        state = _lua51.LuaRuntime(unpack_returned_tuples=True)
        sg = state.globals()

        def conv(value):
            if isinstance(value, dict):
                return state.table_from({k: conv(v) for k, v in value.items() if v is not None})
            return value

        sg.TEXTS = conv(lua_texts)
        sg.FAKE_GUI_TREE = lua_tree(state)
        sg.FAKE_XML = state.table()
        load = state.eval("function(src, name) local f, err = loadstring(src, '@' .. name) if f == nil then error(err) end f() end")
        fakes = [ROOT / "tests" / "fakegame.lua"] + sorted((ROOT / "tests" / "fake").glob("*.lua"))
        for path in fakes + [None] + [ROOT / r for r in scripts]:
            if path is None:
                # the translation files of this test (after the fakes, which have small ones of their own)
                for name, data in fake_xml.items():
                    sg.FAKE_XML[name] = conv(data)
                continue
            load(path.read_text(encoding="utf-8"), str(path.relative_to(ROOT)))
        state.execute("""
            for _, l in ipairs(modListeners) do l:loadMap("test") end
            Mission00.loadMission00Finished()
        """)
        return state

    def lua_tree(state):
        def conv(value):
            if isinstance(value, dict):
                return state.table_from({k: conv(v) for k, v in value.items() if v is not None})
            if isinstance(value, list):
                return state.table_from([conv(v) for v in value])
            return value
        return conv(to_tree(root_el))

    errors_before = len(lua.eval("errors"))
    lua.execute("""
        SPEC = {}
        function SPEC.row(view, key)
            for _, row in ipairs(view.rows or {}) do if row.key == key then return row end end
        end
        function SPEC.keys(rows, prefix)
            local out = {}
            for _, row in ipairs(rows) do
                if prefix == nil or string.sub(tostring(row.key), 1, #prefix) == prefix then out[#out + 1] = tostring(row.key) end
            end
            return table.concat(out, " ")
        end
        function SPEC.kpis(view)
            local out = {}
            for _, k in ipairs(view.kpis or {}) do out[#out + 1] = tostring(k.label) .. "=" .. tostring(k.value) .. "/" .. tostring(k.sub) end
            return table.concat(out, "|")
        end
        function SPEC.action(detail, text)
            for i, a in ipairs(detail.actions or {}) do if a.text == text then return a, i end end
        end
        SPEC.saved = {}
        for k, v in pairs(FarmOps.settings) do SPEC.saved[k] = v end
        SPEC.savedHidden = {}
        for k, v in pairs(FarmOps.settings.hiddenModules or {}) do SPEC.savedHidden[k] = v end
    """)

    # --- storage --------------------------------------------------------------------------------------------------
    store = ev("""
        local out = {path = FOSettings.getPath()}
        local sent, broad = #sentToServer, #broadcasted
        FOSettings.set("hudPosition", "topLeft")
        FOSettings.step("theme", 1)
        FOSettings.save()
        out.net = (#sentToServer - sent) .. "/" .. (#broadcasted - broad)
        out.written = files[out.path] ~= nil and files[out.path]["farmOps.settings.hudPosition"] == "topLeft"
        out.notInSavegame = string.find(out.path, g_currentMission.missionInfo.savegameDirectory, 1, true) == nil
        FOSettings.set("hudPosition", "topRight")
        FOSettings.set("theme", "violet")
        FOSettings.save()
        return out
    """)
    check(store.path == "profile/modSettings/FS25_FarmOps/settings.xml" and store.net == "0/0" and store.written is True
          and store.notInSavegame is True,
          "SET-001 settings are kept on the player's PC in modSettings/FS25_FarmOps/settings.xml; nothing is sent to the server",
          str(dict(store)))

    loaded = ev("""
        local path = FOSettings.getPath()
        local saved = files[path]
        files[path] = nil
        local s = FOSettings.load()
        local defaults = true
        for _, def in ipairs(FOSettings.DEFS) do
            if s[def.key] ~= def.default then defaults = false end
        end
        local out = tostring(defaults) .. tostring(next(s.hiddenModules) == nil) .. "/" .. s.lastModule
        files[path] = {["farmOps.settings.theme"] = "noSuchTheme", ["farmOps.settings.hudScale"] = "1.25",
                       ["farmOps.settings.refresh"] = "7", ["farmOps.settings.notify"] = "false",
                       ["farmOps.settings.accent"] = "sky"}
        s = FOSettings.load()
        out = out .. "/" .. s.theme .. "," .. tostring(s.hudScale) .. "," .. tostring(s.refresh) .. "," .. tostring(s.notify) .. ","
            .. s.accent .. "," .. tostring(s.hudEnabled) .. "," .. s.hudPosition
        files[path] = saved
        FOSettings.load()
        return out
    """)
    check(loaded == "truetrue/home/violet,1.25,3,false,sky,true,topRight",
          "SET-002 settings are read when a savegame loads; a missing file or value, or one no longer a choice, gives the default",
          loaded)

    timing = ev("""
        local save = FOSettings.save
        local n = 0
        FOSettings.save = function(...) n = n + 1 return save(...) end
        FOSettings.update(5000)
        local steps = {n}
        FOSettings.set("hudScale", 1.1)
        FOSettings.update(1000)
        FOSettings.set("hudScale", 1.0)
        FOSettings.update(1000)
        steps[#steps + 1] = n
        FOSettings.update(499)
        steps[#steps + 1] = n
        FOSettings.update(1)
        steps[#steps + 1] = n
        FOSettings.update(5000)
        steps[#steps + 1] = n
        -- closing the window writes them at once (the last tab too), and nothing is left to write a moment later
        FOScreen.open("settings", "look")
        FOSettings.set("hudScale", 1.1)
        FOScreen.instance:close()
        steps[#steps + 1] = n
        local path = FOSettings.getPath()
        steps[#steps + 1] = tostring(files[path] ~= nil and files[path]["farmOps.last#module"] == "settings")
        FOSettings.update(5000)
        steps[#steps + 1] = n
        FOSettings.set("hudScale", 1.0)
        FOSettings.update(5000)
        FOSettings.save = save
        return table.concat(steps, ",")
    """)
    check(timing == "0,0,0,1,1,2,true,2",
          "SET-094 a change is written about 1.5 seconds after the last click; closing the window writes the settings at once",
          timing)

    unset = ev("""
        -- a setting with no value (an on / off one that is on by default): not written, so it reads back as on
        local path = FOSettings.getPath()
        local def = FOSettings.byKey.hudEnabled
        local before = FarmOps.settings.hudEnabled
        FarmOps.settings.hudEnabled = nil
        FOSettings.save()
        local stored = files[path]["farmOps.settings.hudEnabled"]
        local s = FOSettings.load()
        local out = tostring(def.default) .. "/" .. tostring(stored) .. "/" .. tostring(s.hudEnabled)
        FarmOps.settings.hudEnabled = before
        FOSettings.save()
        return out
    """)
    check(unset == "true/nil/true",
          "SET-095 a setting with no value is not written, so it reads back as its default (not as off)", unset)

    at_once = ev("""
        local out = {}
        local accent = FarmOps.palette.accent[1]
        FOSettings.set("theme", "ocean")
        out.theme = FarmOps.palette.accent[1] ~= accent
        FOSettings.set("theme", "violet")
        local function hudX()
            local xs = {}
            local render = Overlay.render
            Overlay.render = function(self) xs[#xs + 1] = self.x end
            FOHud.draw()
            Overlay.render = render
            return xs[1]
        end
        if FOScreen.getIsOpen() then FOScreen.instance:close() end
        FOSettings.set("hudPosition", "topRight")
        local right = hudX()
        FOSettings.set("hudPosition", "topLeft")
        out.hud = right ~= nil and right > 0.5 and math.abs(hudX() - 0.012) < 1e-9
        FOSettings.set("hudPosition", "topRight")
        local before = #notifications
        FOSettings.set("notifyFields", false)
        FONotify.push({key = "spec.set005", severity = 2, category = "fields", title = "Off"}, false)
        FOSettings.set("notifyFields", true)
        FONotify.push({key = "spec.set005b", severity = 2, category = "fields", title = "On"}, false)
        out.notify = #notifications - before
        table.remove(FONotify.list, 1)
        table.remove(FONotify.list, 1)
        return out
    """)
    check(at_once.theme is True and at_once.hud is True and at_once.notify == 1,
          "SET-005 a change takes effect at once (colors, HUD, notifications), without reopening anything", str(dict(at_once)))

    # --- the module -----------------------------------------------------------------------------------------------
    module = ev("""
        local m = FarmOps.getModule("settings")
        local tabs, titles = {}, {}
        for _, tab in ipairs(m.tabs) do
            tabs[#tabs + 1] = tab.id
            titles[#titles + 1] = FarmOps.tabTitle(m, tab)
        end
        local visible = FarmOps.getVisibleModules()
        local last = 0
        for i, mod in ipairs(visible) do
            for _, id in ipairs(FarmOps.MODULE_ORDER) do if mod.id == id then last = i end end
        end
        local saved = FarmOps.settings.hiddenModules
        FarmOps.settings.hiddenModules = {settings = true}
        local stillThere = false
        for _, mod in ipairs(FarmOps.getVisibleModules()) do if mod.id == "settings" then stillThere = true end end
        FarmOps.settings.hiddenModules = saved
        return table.concat(tabs, " ") .. "|" .. table.concat(titles, ",") .. "|" .. tostring(visible[last].id == "settings")
            .. tostring(FarmOps.MODULE_ORDER[#FarmOps.MODULE_ORDER] == "settings") .. tostring(m.noFarmNeeded) .. tostring(stillThere)
    """)
    check(module == "look hud notify menu data game integrations modules|Look,HUD,Notifications,Menu,Data,Game,Integrations,Modules|truetruetruetrue",
          "SET-010 Settings is the last module, with the tabs Look, HUD, Notifications, Menu, Data, Game, Integrations, Modules; "
          "it works without a farm and can't be hidden", module)

    rows = ev("""
        FOScreen.open("settings", "look")
        local v = FOScreen.instance.view
        local function cells(key)
            local r = SPEC.row(v, key)
            return r.cells.name .. "=" .. r.cells.value.text .. ":" .. r.cells.value.color .. "/" .. r.cells.state.text .. ":" .. r.cells.state.color
        end
        local out = {a = cells("rememberTab") .. "|" .. cells("theme")}
        FOSettings.set("rememberTab", false)
        FOSettings.set("theme", "night")
        FOScreen.open("settings", "look")
        v = FOScreen.instance.view
        out.b = cells("rememberTab") .. "|" .. cells("theme")
        FOSettings.set("rememberTab", true)
        FOSettings.set("theme", "violet")
        return out
    """)
    on, off, changed, default = T("ui_on"), T("ui_off"), T("set_changed"), T("set_default")
    violet, night = T("theme_violet"), T("theme_night")
    check(rows.a == f"{T('set_rememberTab')}={on}:good/{default}:faint|{T('set_theme')}={violet}:accent/{default}:faint"
          and rows.b == f"{T('set_rememberTab')}={off}:faint/{changed}:accent|{T('set_theme')}={night}:accent/{changed}:accent",
          "SET-011 a setting's row: its name, its value as a badge (on green, off gray, a choice in the accent color), "
          "Changed or Default", f"{rows.a} || {rows.b}")

    card = ev("""
        local s = FOScreen.instance
        FOSettings.set("theme", "harvest")
        FOScreen.open("settings", "look", "theme")
        local d = s.detail
        local out = {}
        out.top = d.lines[1].label .. "=" .. d.lines[1].value .. "|" .. d.lines[2].label .. "=" .. d.lines[2].value .. "|" .. d.lines[3].label
            .. tostring(d.lines[3].header)
        local marked = {}
        for i = 4, #d.lines do
            if d.lines[i].value == FarmOps.text("set_selected") then marked[#marked + 1] = d.lines[i].label .. ":" .. d.lines[i].color end
        end
        out.marked = table.concat(marked, ",") .. "/" .. #d.lines
        out.notes = d.notes == FarmOps.text("set_theme_desc")
        FOSettings.set("theme", "violet")
        return out
    """)
    check(card.top == f"{T('set_current')}={T('theme_harvest')}|{T('set_defaultValue')}={violet}|{T('set_choices', 10)}true"
          and card.marked == f"{T('theme_harvest')}:accent/13" and card.notes is True,
          "SET-012 a setting's card: current and default value, the choices with the current one marked, what it does",
          str(dict(card)))

    buttons = ev("""
        local s = FOScreen.instance
        local out = {}
        FOScreen.open("settings", "look", "rememberTab")
        local function texts() local t = {} for _, a in ipairs(s.detail.actions) do t[#t + 1] = a.text .. (a.enabled == false and "(off)" or "") end return table.concat(t, ",") end
        out.boolOn = texts()
        s:onClickOk()
        out.boolOff = texts() .. "=" .. tostring(FarmOps.settings.rememberTab)
        s:onClickActivate()
        out.reset = texts() .. "=" .. tostring(FarmOps.settings.rememberTab)
        FOSettings.set("theme", "classic")
        FOScreen.open("settings", "look", "theme")
        out.choice = texts()
        s:onClickOk()
        out.wrapNext = FarmOps.settings.theme
        s:onClickActivate()
        out.wrapPrev = FarmOps.settings.theme
        s:onClickActivate()
        out.prev = FarmOps.settings.theme
        s:onClickExtra1()
        out.default = FarmOps.settings.theme .. "/" .. texts()
        return out
    """)
    sw_on, sw_off, nxt, prv, rst = T("set_switchOn"), T("set_switchOff"), T("set_next"), T("set_previous"), T("set_reset")
    check(buttons.boolOn == f"{sw_off},{rst}(off)" and buttons.boolOff == f"{sw_on},{rst}=false" and buttons.choice == f"{nxt},{prv},{rst}"
          and buttons.wrapNext == "violet" and buttons.wrapPrev == "classic" and buttons.prev == "meadow",
          "SET-013 an on / off setting has Switch on or Switch off; a choice has Next and Previous, which wrap around at the ends",
          str(dict(buttons)))
    check(buttons.boolOn.endswith(f"{rst}(off)") and buttons.reset == f"{sw_off},{rst}(off)=true" and buttons.default == f"violet/{nxt},{prv},{rst}(off)",
          "SET-014 every setting has Back to default, grayed out while the setting is at its default", str(dict(buttons)))

    summaries = ev("""
        local s = FOScreen.instance
        local out = {}
        for _, tab in ipairs({"look", "hud", "notify", "menu", "data", "game", "integrations", "modules"}) do
            FOScreen.open("settings", tab)
            local sum = s.view.summary
            out[#out + 1] = tostring(sum ~= nil and sum.title == FarmOps.text("setgroup_" .. tab) and sum.notes == FarmOps.text("setgroup_" .. tab .. "_desc"))
        end
        return table.concat(out, ",")
    """)
    check(summaries == ",".join(["true"] * 8), "SET-015 with no row selected, the side card says what the tab is for", summaries)

    # --- look -----------------------------------------------------------------------------------------------------
    look = ev("""
        local function choices(key)
            local out = {}
            for _, c in ipairs(FOSettings.byKey[key].choices) do out[#out + 1] = tostring(c) end
            return table.concat(out, " ") .. "/" .. tostring(FOSettings.byKey[key].default)
        end
        return {theme = choices("theme"), accent = choices("accent"), refresh = choices("refresh"),
                refreshShow = FOSettings.byKey.refresh.show(3), accentTheme = FOSettings.byKey.accent.show("theme"),
                remember = tostring(FOSettings.byKey.rememberTab.default)}
    """)
    check(look.theme == "violet field night crimson ocean sunset harvest slate meadow classic/violet",
          "SET-020 Theme: one of the 10 themes, default Violet", look.theme)
    check(look.accent == "theme gold straw sage sky coral lime violet/theme" and look.accentTheme == T("accent_theme")
          and "theme" in look.accentTheme.lower(),
          "SET-021 Accent color: From the theme (default), Gold, Straw, Sage, Sky, Coral, Lime or Violet", f"{look.accent} {look.accentTheme}")

    remember = ev("""
        local s = FOScreen.instance
        local out = {}
        FarmOps.settings.rememberTab = true
        FOScreen.open("fields", "soil")
        s:close()
        FOScreen.open()
        out.on = s.module.id .. "/" .. s.tab.id
        s:close()
        FOSettings.save()
        FarmOps.settings.lastModule, FarmOps.settings.lastTab = "home", {}
        FOSettings.load()
        out.restart = FarmOps.settings.lastModule .. "/" .. tostring(FarmOps.settings.lastTab.fields)
        FOScreen.open()
        out.restartOpen = s.module.id .. "/" .. s.tab.id
        s:close()
        FarmOps.settings.rememberTab = false
        FOScreen.open()
        out.off = s.module.id .. "/" .. s.tab.id
        s:close()
        FarmOps.settings.rememberTab = true
        return out
    """)
    check(look.remember == "true" and remember.on == "fields/soil" and remember.restart == "fields/soil"
          and remember.restartOpen == "fields/soil" and remember.off == "home/overview",
          "SET-022 Remember the last tab (default on) opens at the last module and tab, also after a restart; off: Home's first tab",
          str(dict(remember)))

    refresh = ev("""
        local s = FOScreen.instance
        FarmOps.settings.refresh = 10
        FOScreen.open("fields", "list")
        local a = s.refreshTimer
        FarmOps.settings.refresh = 3
        s:rebuild(true)
        local b = s.refreshTimer
        s:close()
        return a .. "/" .. b
    """)
    check(look.refresh == "2 3 5 10/3" and look.refreshShow == T("ui_seconds", 3) and refresh == "10000/3000",
          "SET-023 Refresh: 2, 3 (default), 5 or 10 seconds between two reads of an open tab", f"{look.refresh} {refresh}")

    # the language list comes from the translation files FarmOps has (a fresh game where they exist)
    lang_xml = {}
    for code, values in LANGUAGE_FILES.items():
        items = list(values.items()) if code == "de" else list(values.items())[:3]
        for i, (k, v) in enumerate(items):
            lang_xml.setdefault(f"mods/FS25_FarmOps/translations/translation_{code}.xml", {})[f"l10n.texts.text({i})#name"] = k
            lang_xml[f"mods/FS25_FarmOps/translations/translation_{code}.xml"][f"l10n.texts.text({i})#text"] = v
    other = fresh(lang_xml)
    langs = other.eval("""(function()
        local out = {}
        local def = FOSettings.byKey.language
        out.choices = table.concat(def.choices, " ")
        out.default = def.default .. "/" .. def.show("game")
        out.languageTexts = FarmOps.languageTexts == nil
        local s = FOScreen.instance
        FOScreen.open("settings", "look", "language")
        local look = s.view.kpis[5]
        out.tile = look.label == FarmOps.text("set_language") and look.value == def.show("game")
            and look.sub == FarmOps.text("set_kpiLanguageSub", #def.choices - 1)
        out.cardLines = #s.detail.lines
        local homeEn = FarmOps.moduleTitle(FarmOps.getModule("home"))
        local gameText = g_i18n:getText("fo_module_home")
        s:onClickOk()   -- Next: English
        s:onClickOk()   -- Next: German
        out.language = FarmOps.settings.language
        out.where = s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.row and s.row.key)
        local homeCell
        for i, m in ipairs(s.modules) do if m.id == "home" then homeCell = s.moduleList.cells[i] end end
        out.menu = homeCell.foEls.navLabel.text
        out.homeEn = homeEn
        out.tab = s.tabText1.text
        out.gameText = g_i18n:getText("fo_module_home") == gameText
        -- leaving the savegame writes the settings at once
        FOSettings.set("theme", "ocean")
        for _, l in ipairs(modListeners) do l:deleteMap() end
        out.leaving = files[FOSettings.getPath()]["farmOps.settings.theme"]
        out.errors = #errors
        return out
    end)()""")
    want = " ".join(["game"] + [c for c in ["en", "de", "fr", "es", "it", "pl", "cz", "nl", "pt", "br", "ru", "uk", "hu", "ro", "tr",
                                             "da", "sv", "no", "fi", "jp", "kr", "cs", "ct", "ea", "fc", "id", "vi"] if c in LANGUAGE_FILES])
    de = LANGUAGE_FILES.get("de", {})
    check(langs.choices == want and len(want.split()) == 28 and langs.default == f"game/{T('set_languageGame')}"
          and langs.languageTexts is True and langs.gameText is True,
          "SET-024 Language: Game language (default) or any language FarmOps has a text file for; it changes FarmOps's own texts only",
          f"{langs.choices} | {langs.default}")
    check(langs.language == "de" and langs.where == "settings/look/language" and langs.menu == de.get("fo_module_home")
          and langs.menu != langs.homeEn and langs.tab == de.get("fo_tab_settings_look"),
          "SET-025 a new language applies at once: the side menu and tabs switch, the window stays on Settings > Look > Language",
          f"{langs.language} {langs.where} {langs.menu} {langs.tab}")
    check(langs.cardLines == 13, "SET-012 the card lists as many choices as fit in 13 lines", str(langs.cardLines))
    check(langs.leaving == "ocean" and langs.errors == 0, "SET-094 the settings are written when leaving the savegame",
          f"{langs.leaving} {langs.errors}")

    tiles = ev("""
        FOScreen.open("settings", "look")
        local v = FOScreen.instance.view
        local k = v.kpis
        return k[1].label == FarmOps.text("set_theme") and k[1].value == FOSettings.showValue("theme")
            and k[2].label == FarmOps.text("set_accent") and k[2].value == FOSettings.showValue("accent")
            and k[3].label == FarmOps.text("set_refresh") and k[3].value == FOSettings.showValue("refresh")
            and k[4].label == FarmOps.text("set_rememberTab") and k[4].value == FarmOps.text("ui_on")
            and k[5].label == FarmOps.text("set_language") and k[5].value == FOSettings.showValue("language")
            and k[5].sub == FarmOps.text("set_kpiLanguageSub", #FOSettings.byKey.language.choices - 1)
    """)
    check(tiles is True and langs.tile is True,
          "SET-026 the Look tiles: theme, accent, refresh, Remember the last tab and the language (with the number offered)",
          f"{tiles} {langs.tile}")

    # --- HUD ------------------------------------------------------------------------------------------------------
    hud = ev("""
        FOScreen.open("settings", "hud")
        local v = FOScreen.instance.view
        local defs = {}
        for _, row in ipairs(v.rows) do
            local def = FOSettings.byKey[row.key]
            defs[#defs + 1] = row.key .. "=" .. tostring(def.default)
        end
        table.sort(defs)
        local out = {rows = table.concat(defs, " ")}
        -- HUD on: off draws nothing; HUD in menus: drawn while a menu is open
        local function drawn()
            local n = 0
            local render = Overlay.render
            Overlay.render = function() n = n + 1 end
            FOHud.draw()
            Overlay.render = render
            return n
        end
        FOScreen.instance:close()
        local s = FarmOps.settings
        s.hudEnabled = false
        local off = drawn()
        s.hudEnabled = true
        local on = drawn()
        FOScreen.open("settings", "hud")
        local menu = drawn()
        s.hudInMenus = true
        local inMenus = drawn()
        s.hudInMenus = false
        FOScreen.instance:close()
        out.draw = off .. "/" .. tostring(on > 0) .. "/" .. menu .. "/" .. tostring(inMenus > 0)
        -- the tiles
        s.hudMoney = false
        FOScreen.open("settings", "hud")
        out.kpis = SPEC.kpis(FOScreen.instance.view)
        s.hudMoney = true
        FOScreen.instance:close()
        return out
    """)
    check(hud.rows == "hudAlerts=true hudEnabled=true hudField=true hudInMenus=false hudMoney=true hudPosition=topRight hudScale=1 "
          "hudxMachine=true hudxNearestJob=true" and hud.draw == "0/true/0/true",
          "SET-032 HUD settings: HUD on, Position, Size, Field, Money, Alerts, Machine, Next job (on), HUD in menus (off)",
          f"{hud.rows} {hud.draw}")
    move = ev("""
        local s = FarmOps.settings
        local request, calls = FOHud.requestMove, 0
        FOHud.requestMove = function() calls = calls + 1 end
        local function card(key)
            FOScreen.open("settings", "hud")
            local view = FOScreen.instance.view
            local actions
            for _, row in ipairs(view.rows) do if row.key == key then actions = view.detail(row).actions end end
            FOScreen.instance:close()
            local names = {}
            for i, a in ipairs(actions) do names[i] = a.text .. "=" .. tostring(a.enabled ~= false) end
            return table.concat(names, "|"), actions
        end
        s.hudEnabled = true
        local on, actions = card("hudPosition")
        actions[2].run()
        s.hudEnabled = false
        local off = card("hudPosition")
        s.hudEnabled = true
        FOHud.requestMove = request
        return {on = on, off = off, calls = calls, scale = (card("hudScale"))}
    """)
    mv, nx, pv, rs = T("set_hudMove"), T("set_next"), T("set_previous"), T("set_reset")
    check(move.on == f"{nx}=true|{mv}=true|{rs}=false" and move.off == f"{nx}=true|{mv}=false|{rs}=false" and move.calls == 1
          and move.scale == f"{nx}=true|{pv}=true|{rs}=false",
          "SET-033 the Position's card has Move with the mouse in place of Previous, off while the HUD is off", str(dict(move)))
    k = hud.kpis.split("|")
    check(len(k) == 5 and k[0].startswith(f"{T('set_kpiHud')}={T('ui_on')}/") and k[1].startswith(f"{T('set_hudPosition')}={T('hudPos_topRight')}/")
          and k[2].startswith(f"{T('set_hudScale')}=100 %/") and k[3].startswith(f"{T('set_kpiParts')}={T('set_kpiOf', 2, 3)}/")
          and k[4].startswith(f"{T('set_kpiInMenus')}={T('ui_off')}/"),
          "SET-031 the HUD tiles: on or off, position, size, how many of field, money and alerts are shown, HUD in menus", hud.kpis)

    # --- notifications --------------------------------------------------------------------------------------------
    notify = ev("""
        local s = FOScreen.instance
        FOScreen.open("settings", "notify")
        local v = s.view
        local out = {}
        local keys, defaults = {}, true
        for _, row in ipairs(v.rows) do
            keys[#keys + 1] = row.key
            if FOSettings.byKey[row.key].default ~= true then defaults = false end
        end
        table.sort(keys)
        out.rows = table.concat(keys, " ") .. "/" .. tostring(defaults)
        out.kpisOn = SPEC.kpis(v)
        -- the main switch off: no pop-up, the category rows dimmed, their cards say why
        FarmOps.settings.notify = false
        FOScreen.open("settings", "notify", "notifyFields")
        local row = SPEC.row(s.view, "notifyFields")
        local master = SPEC.row(s.view, "notify")
        out.dim = tostring(row.dim) .. tostring(master.dim)
        out.note = string.find(s.detail.notes, FarmOps.text("set_notifyMasterOff"), 1, true) ~= nil
        local listBefore, popBefore = #FONotify.list, #notifications
        FONotify.push({key = "spec.master", severity = 3, category = "fields", title = "Master off"}, false)
        out.masterOff = (#FONotify.list - listBefore) .. "/" .. (#notifications - popBefore)
        out.kpisOff = SPEC.kpis(s.view)
        FarmOps.settings.notify = true
        -- a category off: no pop-up, still in the center
        FarmOps.settings.notifyAnimals = false
        listBefore, popBefore = #FONotify.list, #notifications
        FONotify.push({key = "spec.cat", severity = 2, category = "animals", title = "Category off"}, false)
        FONotify.push({key = "spec.cat2", severity = 2, category = "storage", title = "Category on"}, false)
        out.category = (#FONotify.list - listBefore) .. "/" .. (#notifications - popBefore)
        FOScreen.open("settings", "notify")
        out.kpisCat = SPEC.kpis(s.view)
        FarmOps.settings.notifyAnimals = true
        -- a module's own category: setting notify<Category>
        FarmOps.settings.notifyZzspec = false
        popBefore = #notifications
        FONotify.push({key = "spec.mod", severity = 2, category = "zzspec", title = "Module category"}, false)
        out.moduleCategory = #notifications - popBefore
        FarmOps.settings.notifyZzspec = nil
        for i = 1, 4 do table.remove(FONotify.list, 1) end
        s:close()
        return out
    """)
    check(notify.rows == "notify notifyAnimals notifyContracts notifyFields notifyGoals notifyMachines notifyMarket notifyProduction "
          "notifyReminders notifyStorage notifyWeather/true" and notify.moduleCategory == 0,
          "SET-040 Pop-up notifications and one switch per category (Fields ... Weather), all on by default; a module's own "
          "category has its own switch", f"{notify.rows} {notify.moduleCategory}")
    check(notify.dim == "truefalse" and notify.note is True and notify.masterOff == "1/0",
          "SET-041 with the main switch off nothing pops up; the category switches are dimmed and their cards say why",
          f"{notify.dim} {notify.note} {notify.masterOff}")
    check(notify.category == "2/1", "SET-042 a switch only stops pop-ups: the notifications still go into the center", notify.category)
    k_on, k_off, k_cat = notify.kpisOn.split("|"), notify.kpisOff.split("|"), notify.kpisCat.split("|")
    unread_all = lua.eval("FONotify.getUnreadCount()")
    check(len(k_on) == 4 and k_on[0].startswith(f"{T('set_kpiPopups')}={T('ui_on')}/") and k_off[0].startswith(f"{T('set_kpiPopups')}={T('ui_off')}/")
          and k_on[1].startswith(f"{T('set_kpiCategories')}={T('set_kpiOf', 10, 10)}/")
          and k_cat[1].startswith(f"{T('set_kpiCategories')}={T('set_kpiOf', 9, 10)}/")
          and k_on[2].split("=")[0] == T("set_kpiUnread") and k_on[3].split("=")[0] == T("set_kpiNotifications")
          and k_cat[3].startswith(f"{T('set_kpiNotifications')}={len(lua.eval('FONotify.list')) + 3}/"),
          "SET-043 the tiles: the main switch, how many categories are on, the unread and all kept notifications",
          f"{notify.kpisOn} || {notify.kpisCat} {unread_all}")

    # --- menu -----------------------------------------------------------------------------------------------------
    menu = ev("""
        local s = FOScreen.instance
        FarmOps.settings.hiddenModules = {}
        FOScreen.open("settings", "menu")
        local v = s.view
        local out = {}
        local ids = {}
        for _, m in ipairs(FarmOps.modules) do ids[#ids + 1] = m.id end
        out.rows = SPEC.keys(v.rows) == table.concat(ids, " ")
        local market = SPEC.row(v, "market")
        local tabs = {}
        for _, tab in ipairs(FarmOps.getModule("market").tabs) do tabs[#tabs + 1] = FarmOps.tabTitle(FarmOps.getModule("market"), tab) end
        out.marketRow = market.cells.tabs == table.concat(tabs, ", ") and market.cells.state.text == FarmOps.text("set_moduleShown")
        out.fixed = SPEC.row(v, "home").cells.state.text .. "," .. SPEC.row(v, "settings").cells.state.text
        out.tilesShown = SPEC.kpis(v)
        out.extra2Shown = tostring(v.tabAction ~= nil)
        -- Hide on the Market card
        FOScreen.open("settings", "menu", "market")
        local hide = SPEC.action(s.detail, FarmOps.text("set_moduleHide"))
        out.hideOpen = tostring(SPEC.action(s.detail, FarmOps.text("ui_open")) ~= nil)
        s:onClickOk()
        local inMenu = false
        for _, m in ipairs(s.modules) do if m.id == "market" then inMenu = true end end
        out.hidden = tostring(hide ~= nil) .. tostring(inMenu) .. tostring(FarmOps.settings.hiddenModules.market) .. SPEC.row(s.view, "market").cells.state.text
            .. tostring(SPEC.row(s.view, "market").dim) .. s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.row.key)
        out.hiddenOpen = tostring(SPEC.action(s.detail, FarmOps.text("ui_open")) ~= nil) .. "/" .. s.detail.actions[1].text
        -- kept with the settings
        FOSettings.save()
        FarmOps.settings.hiddenModules = {}
        FOSettings.load()
        out.kept = tostring(FarmOps.settings.hiddenModules.market)
        FOScreen.open("settings", "menu")
        out.tilesHidden = SPEC.kpis(s.view)
        out.extra2 = s.view.tabAction ~= nil and s.view.tabAction.text or "none"
        -- Show all
        FarmOps.settings.hiddenModules.calendar = true
        s:rebuild(false)
        s:onClickExtra2()
        out.showAll = tostring(next(FarmOps.settings.hiddenModules) == nil) .. "/" .. #s.modules .. "/" .. tostring(s.view.tabAction == nil)
        -- Home and Settings: Hide grayed out
        FOScreen.open("settings", "menu", "home")
        local a = s.detail.actions[1]
        out.homeHide = a.text .. tostring(a.enabled)
        FOScreen.open("settings", "menu", "settings")
        a = s.detail.actions[1]
        out.settingsHide = a.text .. tostring(a.enabled) .. "/" .. #s.detail.actions
        s:onClickOk()
        out.settingsStill = s.module.id
        -- Open on a shown module's card
        FOScreen.open("settings", "menu", "storage")
        s:onClickActivate()
        out.open = s.module.id
        s:close()
        return out
    """)
    shown_txt, hidden_txt, always = T("set_moduleShown"), T("set_moduleHidden"), T("set_moduleAlways")
    check(menu.rows is True and menu.marketRow is True and menu.fixed == f"{always},{always}",
          "SET-050 Menu lists every module with its tabs and its state: Shown, Hidden, or Always for Home and Settings",
          str(dict(menu)))
    check(menu.hidden == f"truefalsetrue{hidden_txt}truesettings/menu/market" and menu.kept == "true",
          "SET-051 Hide on a module's card takes it out of the side menu at once; the choice is kept with the settings",
          f"{menu.hidden} {menu.kept}")
    check(menu.homeHide == T("set_moduleHide") + "false" and menu.settingsHide.startswith(T("set_moduleHide") + "false/")
          and menu.settingsStill == "settings",
          "SET-052 Home and Settings can't be hidden: their Hide button is grayed out", f"{menu.homeHide} {menu.settingsHide}")
    check(menu.hideOpen == "true" and menu.open == "storage" and menu.hiddenOpen == "false/" + T("set_moduleShow"),
          "SET-053 Open on a shown module's card goes to that module (a hidden one has Show instead)",
          f"{menu.hideOpen} {menu.open} {menu.hiddenOpen}")
    check(menu.extra2Shown == "false" and menu.extra2 == T("set_showAll") == "Show all modules" and menu.showAll.startswith("true/")
          and menu.showAll.endswith("/true"),
          "SET-054 Extra 2 'Show all modules', offered only while a module is hidden, shows every module again",
          f"{menu.extra2Shown} {menu.extra2} {menu.showAll}")
    n_modules = len(lua.eval("FarmOps.modules"))
    n_tabs = lua.eval("(function() local n = 0 for _, m in ipairs(FarmOps.modules) do n = n + #m.tabs end return n end)()")
    ts, th = menu.tilesShown.split("|"), menu.tilesHidden.split("|")
    check(ts[0] == f"{T('set_kpiModules')}={n_modules}/{T('set_kpiModulesSub', n_tabs)}" and ts[1].startswith(f"{T('set_kpiShown')}={n_modules}/")
          and ts[2].startswith(f"{T('set_kpiHidden')}=0/") and th[1].startswith(f"{T('set_kpiShown')}={n_modules - 1}/")
          and th[2].startswith(f"{T('set_kpiHidden')}=1/"),
          "SET-055 the Menu tiles: the number of modules (and tabs), how many are shown and how many hidden",
          f"{menu.tilesShown} || {menu.tilesHidden}")

    # --- data -----------------------------------------------------------------------------------------------------
    pf = ev("""
        local a = FOPF.isActive()
        FarmOps.settings.usePrecisionFarming = false
        local b = FOPF.isActive()
        FarmOps.settings.usePrecisionFarming = true
        return tostring(FS25_precisionFarming ~= nil) .. tostring(a) .. tostring(b) .. tostring(FOSettings.byKey.usePrecisionFarming.default)
    """)
    check(pf == "truetruefalsetrue", "SET-060 Use Precision Farming (default on): off ignores PF's soil data even while the DLC runs", pf)

    debug = ev("""
        local n = #logs
        FarmOps.settings.debug = false
        FarmOps.debug("spec %d", 1)
        local a = #logs - n
        FarmOps.settings.debug = true
        FarmOps.debug("spec %d", 2)
        FarmOps.settings.debug = false
        return a .. "/" .. tostring(logs[#logs]) .. "/" .. tostring(FOSettings.byKey.debug.default)
    """)
    check(debug == "0/[FarmOps] (debug) spec 2/false", "SET-062 Debug (default off) writes extra '(debug)' lines to log.txt", debug)

    data = ev("""
        local s = FOScreen.instance
        FOScreen.open("settings", "data")
        local v = s.view
        local out = {}
        out.diag = SPEC.keys(v.rows, "diag_")
        local function value(id) return SPEC.row(v, "diag_" .. id).cells.value.text end
        local own, all = #FOFields.getOwn(true), #FOFields.getAll()
        local unread = FONotify.getUnreadCount()
        local plans, tasks, pins, other = 0, 0, 0, 0
        for _, r in ipairs(FOShared.allRecords()) do
            if r.kind == "plan" then plans = plans + 1 elseif r.kind == "task" then tasks = tasks + 1 elseif r.kind == "pin" then pins = pins + 1 else other = other + 1 end
        end
        out.vals = value("version") == FarmOps.VERSION and value("mode") == FarmOps.text("set_modeSingle")
            and value("savegame") == FarmOps.getSavegameKey() and value("pf") == FarmOps.text("set_active")
            and value("fields") == FarmOps.text("set_diagFieldsValue", all, own) and value("crops") == tostring(#FOCrops.getAll())
            and value("notifications") == FarmOps.text("set_diagNotificationsValue", #FONotify.list, unread)
            and value("shared") == tostring(plans + tasks + pins + other)
        FOScreen.open("settings", "data", "diag_savegame")
        out.settingsFile = s.detail.lines[1].value == FOSettings.getPath()
        FOScreen.open("settings", "data", "diag_crops")
        out.plantable = s.detail.lines[1].value == tostring(#FOCrops.getPlantable())
        FOScreen.open("settings", "data", "diag_shared")
        local l = s.detail.lines
        out.shared = l[1].value .. "," .. l[2].value .. "," .. l[3].value .. "," .. l[4].value == plans .. "," .. tasks .. "," .. pins .. "," .. other
        FOScreen.open("settings", "data", "diag_mode")
        out.modeLines = s.detail.lines[1].value .. "," .. s.detail.lines[2].value .. "," .. s.detail.lines[3].value
        out.kpis = SPEC.kpis(s.view)
        -- host and client
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        FOScreen.open("settings", "data")
        v = s.view
        out.host = value("mode")
        local isServer = g_currentMission.getIsServer
        g_currentMission.getIsServer = function() return false end
        s:rebuild(false)
        v = s.view
        out.client = SPEC.row(v, "diag_mode").cells.value.text
        g_currentMission.getIsServer = isServer
        g_currentMission.missionDynamicInfo.isMultiplayer = false
        s:close()
        return out
    """)
    check(data.diag == "diag_version diag_mode diag_savegame diag_pf diag_fields diag_crops diag_notifications diag_shared"
          and data.vals is True and data.settingsFile is True and data.plantable is True and data.shared is True
          and data.modeLines == f"{T('ui_yes')},{T('ui_yes')},1" and data.host == T("set_modeHost") and data.client == T("set_modeClient"),
          "SET-063 read-only rows: version, mode, savegame and settings file, PF, fields, crops, notifications, shared data",
          str(dict(data)))

    clear = ev("""
        local s = FOScreen.instance
        local saved = FONotify.list
        local show = YesNoDialog.show
        YesNoDialog.show = function(callback, target, text, title) SPEC.asked = text callback(target, SPEC.answer) end
        local out = {}
        FONotify.list = {{key = "a", title = "A", read = false}, {key = "b", title = "B", read = false}, {key = "c", title = "C", read = true}}
        FOScreen.open("settings", "data", "diag_notifications")
        local d = s.detail
        out.actions = d.actions[1].text .. "," .. d.actions[2].text
        -- Mark all read
        s:onClickActivate()
        out.read = FONotify.getUnreadCount() .. "/" .. #FONotify.list
        -- Clear notifications: asks first; No keeps them, Yes clears and says so
        SPEC.answer = false
        s:onClickOk()
        out.no = #FONotify.list .. "/" .. tostring(SPEC.asked == FarmOps.text("set_clearConfirm", 3))
        SPEC.answer = true
        FOScreen.open("settings", "data", "diag_notifications")
        s:onClickOk()
        out.yes = #FONotify.list .. "/" .. s.toastText.text
        -- Extra 2 does the same; with nothing to clear it says so
        FONotify.list = {{key = "x", title = "X", read = false}}
        s:rebuild(false)
        out.extra2Text = s.extra2Button.text
        SPEC.asked = nil
        s:onClickExtra2()
        out.extra2 = #FONotify.list .. "/" .. tostring(SPEC.asked ~= nil)
        SPEC.asked = nil
        s:onClickExtra2()
        out.empty = s.toastText.text .. "/" .. tostring(SPEC.asked == nil)
        YesNoDialog.show = show
        FONotify.list = saved
        s:close()
        return out
    """)
    check(clear.actions == f"{T('set_clearNotifications')},{T('set_markRead')}" and clear.read == "0/3" and clear.no == "3/true"
          and clear.yes == f"0/{T('set_cleared')}",
          "SET-064 the notifications card has Clear notifications (asks first, then says it is done) and Mark all read",
          str(dict(clear)))
    check(clear.extra2Text == T("set_clearNotifications") and clear.extra2 == "0/true"
          and clear.empty == f"{T('set_noNotifications')}/true" and T("set_noNotifications") == "There are no notifications.",
          "SET-065 Extra 2 clears the notification center after a Yes; with nothing to clear it says there are no notifications",
          str(dict(clear)))
    kd = data.kpis.split("|")
    check(len(kd) == 5 and kd[0].startswith(f"{T('set_diag_version')}={lua.eval('FarmOps.VERSION')}/")
          and kd[1].startswith(f"{T('set_diag_mode')}={T('set_modeSingle')}/") and kd[2].startswith(f"{T('set_diag_pf')}={T('set_active')}/")
          and kd[3].split("=")[0] == T("set_kpiNotifications") and kd[4].split("=")[0] == T("set_diag_shared"),
          "SET-066 the Data tiles: version, mode, Precision Farming, notifications and shared records", data.kpis)

    # --- game -----------------------------------------------------------------------------------------------------
    game = ev("""
        local s = FOScreen.instance
        local info = g_currentMission.missionInfo
        local saved = {}
        for k, v in pairs(info) do saved[k] = v end
        local more = {fruitDestruction = true, isSnowEnabled = false, fuelUsage = 2, dirtInterval = 3, helperBuyFuel = true,
                      helperBuySeeds = false, helperBuyFertilizer = true, helperSlurrySource = 2, helperManureSource = 1,
                      trafficEnabled = true, stopAndGoBraking = false, trailerFillLimit = true, automaticMotorStartEnabled = true,
                      timeScale = 5}
        for k, v in pairs(more) do info[k] = v end
        FOScreen.open("settings", "game")
        local out = {}
        out.all = SPEC.keys(s.view.rows)
        out.kpis = SPEC.kpis(s.view)
        local note = true
        for _, row in ipairs(s.view.rows) do
            local d = s.view.detail(row, s.ctx)
            local tail = FarmOps.text("set_gameChangeNote")
            if string.sub(d.notes, -#tail) ~= tail then note = false end
        end
        out.note = note
        out.vals = SPEC.row(s.view, "game_economicDifficulty").cells.value.text .. "," .. SPEC.row(s.view, "game_helperSlurrySource").cells.value.text
            .. "," .. SPEC.row(s.view, "game_timeScale").cells.value.text .. "," .. SPEC.row(s.view, "game_limeRequired").cells.value.text
        for k in pairs(more) do info[k] = nil end
        info.weedsEnabled = nil
        s:rebuild(false)
        out.some = SPEC.keys(s.view.rows)
        for k, v in pairs(saved) do info[k] = v end
        s:close()
        return out
    """)
    ids = ("economicDifficulty growthMode daysPerPeriod timeScale plowingRequiredEnabled limeRequired weedsEnabled stonesEnabled "
           "fruitDestruction isSnowEnabled fuelUsage dirtInterval helperBuyFuel helperBuySeeds helperBuyFertilizer helperSlurrySource "
           "helperManureSource trafficEnabled stopAndGoBraking trailerFillLimit automaticMotorStartEnabled").split()
    check(game.all == " ".join("game_" + i for i in ids)
          and game.vals == f"{T('set_diff_2')},{T('set_source_buy')},{T('set_timeScaleValue', '5')},{T('ui_on')}",
          "SET-070 Game lists the savegame's game settings, read-only, from economic difficulty to automatic motor start",
          f"{game.all} | {game.vals}")
    check(game.some == " ".join("game_" + i for i in ids[:6] + ids[7:8]) and game.note is True,
          "SET-071 a value the game doesn't provide is left out; every card says it is changed in the game's own settings",
          f"{game.some} {game.note}")
    kg = game.kpis.split("|")
    check(len(kg) == 4 and kg[0].startswith(f"{T('set_game_economicDifficulty')}={T('set_diff_2')}/")
          and kg[1].startswith(f"{T('set_game_growthMode')}={T('set_growth_1')}/")
          and kg[2] == f"{T('set_game_timeScale')}={T('set_timeScaleValue', '5')}/{T('set_kpiTimeSub', '3')}"
          and kg[3].startswith(f"{T('set_kpiRules')}={T('set_kpiOf', 4, 4)}/"),
          "SET-072 the Game tiles: difficulty, growth mode, time scale (with days per month), how many of plowing, lime, weeds, "
          "stones are on", game.kpis)

    # --- integrations ---------------------------------------------------------------------------------------------
    integ = ev("""
        local s = FOScreen.instance
        FOData.invalidate()
        FOScreen.open("settings", "integrations")
        local v = s.view
        local out = {}
        local known = FOIntegrations.getKnown()
        local want = {}
        for _, k in ipairs(known) do want[#want + 1] = "int_" .. k.id end
        local got = {}
        for _, row in ipairs(v.rows) do if string.sub(row.key, 1, 4) == "int_" and row.key ~= "int_map" then got[#got + 1] = row.key end end
        table.sort(want); table.sort(got)
        out.known = table.concat(want, " ") == table.concat(got, " ")
        local states = true
        for _, k in ipairs(known) do
            local row = SPEC.row(v, "int_" .. k.id)
            local value = k.active and FarmOps.text("set_active") or FarmOps.text("set_notActive")
            local state = k.active and (k.uses and FarmOps.text("set_intUsed") or FarmOps.text("set_intDetected")) or "-"
            if row.cells.value.text ~= value or row.cells.state.text ~= state then states = false end
        end
        out.states = states
        local map = FOIntegrations.getMap()
        out.map = SPEC.row(v, "int_map") ~= nil and SPEC.row(v, "int_map").cells.value.text == map.title
        local others, versions = 0, true
        local knownMods = {}
        for _, k in ipairs(FOIntegrations.KNOWN) do knownMods[k.mod] = true end
        local wantOthers = 0
        for _, m in ipairs(FOIntegrations.getMods()) do
            if not knownMods[m.name] and not m.isMap then
                wantOthers = wantOthers + 1
                local row = SPEC.row(v, "mod_" .. m.name)
                if row == nil then versions = false
                elseif row.cells.value.text ~= (m.version ~= nil and tostring(m.version) or "-") then versions = false end
            end
        end
        out.others = wantOthers > 0 and #v.rows == #known + 1 + wantOthers and versions
        out.kpis = SPEC.kpis(v)
        local mods, dlcs = FOIntegrations.counts()
        local active = 0
        for _, k in ipairs(known) do if k.active then active = active + 1 end end
        out.kpisWant = FarmOps.text("set_kpiMods") .. "=" .. mods .. "|" .. FarmOps.text("set_kpiDlcs") .. "=" .. dlcs .. "|"
            .. FarmOps.text("set_kpiKnown") .. "=" .. FarmOps.text("set_kpiOf", active, #known) .. "|" .. FarmOps.text("set_intMap") .. "="
        -- the PF card opens Settings > Data > Use Precision Farming; the ELS card opens Economy > Loan
        FOScreen.open("settings", "integrations", "int_pf")
        s:onClickOk()
        out.pf = s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.row and s.row.key)
        FOScreen.open("settings", "integrations", "int_els")
        s:onClickOk()
        out.els = s.module.id .. "/" .. s.tab.id
        s:close()
        return out
    """)
    check(integ.known is True and integ.states is True and integ.map is True and integ.others is True,
          "SET-080 Integrations lists the known mods and DLCs (active or not, used or not), the map and every other active mod "
          "with its version", str(dict(integ)))
    check(integ.pf == "settings/data/usePrecisionFarming" and integ.els == "economy/loan",
          "SET-081 the Precision Farming card opens Settings > Data > Use Precision Farming; Enhanced Loan System opens Economy > Loan",
          f"{integ.pf} {integ.els}")
    ki, kw = integ.kpis.split("|"), integ.kpisWant.split("|")
    check(len(ki) == 4 and all(ki[i].startswith(kw[i] + ("/" if i < 3 else "")) for i in range(4)),
          "SET-082 the Integrations tiles: the number of mods, of DLCs, how many known mods are active, and the map",
          f"{integ.kpis} || {integ.kpisWant}")

    # --- modules --------------------------------------------------------------------------------------------------
    mods = ev("""
        local s = FOScreen.instance
        FOScreen.open("settings", "modules")
        local v = s.view
        local out = {}
        -- the expected rows: a heading per module (side menu order), then its settings
        local own = {look = true, hud = true, notify = true, menu = true, data = true, game = true, integrations = true, modules = true}
        local want, total, groups = {}, 0, 0
        for _, m in ipairs(FarmOps.modules) do
            local defs = {}
            if not own[m.id] then
                for _, def in ipairs(FOSettings.DEFS) do if def.group == m.id then defs[#defs + 1] = def.key end end
            end
            if #defs > 0 then
                groups = groups + 1
                want[#want + 1] = "mod_" .. m.id
                for _, key in ipairs(defs) do want[#want + 1] = key total = total + 1 end
            end
        end
        out.rows = SPEC.keys(s.rows) == table.concat(want, " ") and groups > 1
        local sortable = false
        for _, col in ipairs(v.columns) do if col.sort ~= false then sortable = true end end
        out.noSort = not sortable
        local before = SPEC.keys(s.rows)
        s["onClickHeader1"](s)
        out.clickKeeps = SPEC.keys(s.rows) == before
        -- a heading's card: that module's settings with their values, and Open
        local first = s.rows[1]
        local module = FarmOps.getModule(string.sub(first.key, 5))
        FOScreen.open("settings", "modules", first.key)
        local d = s.detail
        local lines = true
        local n = 0
        for _, def in ipairs(FOSettings.DEFS) do
            if def.group == module.id then
                n = n + 1
                local line = d.lines[n]
                if n <= 13 and (line == nil or line.label ~= FarmOps.text("set_" .. def.key)) then lines = false end
            end
        end
        out.card = lines and d.title == FarmOps.moduleTitle(module) and d.actions[1].text == FarmOps.text("ui_open")
        s:onClickOk()
        out.open = s.module.id == module.id
        -- the tiles: settings, modules with settings, changed
        local key
        for _, def in ipairs(FOSettings.DEFS) do if def.group == module.id and def.kind == "bool" and key == nil then key = def.key end end
        FOScreen.open("settings", "modules")
        local k1 = SPEC.kpis(s.view)
        FOSettings.step(key, 1)
        s:rebuild(false)
        local k2 = SPEC.kpis(s.view)
        FOSettings.step(key, 1)
        out.kpis = k1 .. "||" .. k2
        out.want = total .. "," .. groups
        s:close()
        return out
    """)
    check(mods.rows is True and mods.noSort is True and mods.clickKeeps is True,
          "SET-090 Modules lists every setting another module adds under a heading row per module in side menu order; "
          "its headings don't sort", str(dict(mods)))
    check(mods.card is True and mods.open is True,
          "SET-091 a module heading's card lists that module's settings with their values and has Open", str(dict(mods)))
    total, groups = mods.want.split(",")
    k1, k2 = mods.kpis.split("||")
    a1, a2 = k1.split("|"), k2.split("|")
    check(len(a1) == 3 and a1[0].startswith(f"{T('set_kpiModSettings')}={total}/") and a1[1].startswith(f"{T('set_kpiModGroups')}={groups}/")
          and a1[2].split("=")[0] == T("set_kpiChanged") and int(a2[2].split("=")[1].split("/")[0]) == int(a1[2].split("=")[1].split("/")[0]) + 1,
          "SET-093 the Modules tiles: the number of module settings, of modules with settings and of changed settings", mods.kpis)

    # --- restore the player's settings ----------------------------------------------------------------------------
    lua.execute("""
        if FOScreen.getIsOpen() then FOScreen.instance:close() end
        for k in pairs(FarmOps.settings) do FarmOps.settings[k] = nil end
        for k, v in pairs(SPEC.saved) do FarmOps.settings[k] = v end
        FarmOps.settings.hiddenModules = SPEC.savedHidden
        FarmOps.buildPalette()
        FOSettings.save()
        FOData.invalidate()
        SPEC = nil
    """)
    caused = list(lua.eval("errors").values())[errors_before:]
    check(not caused, "the settings checks cause no errors", " | ".join(caused)[:300])


_spec_settings()
