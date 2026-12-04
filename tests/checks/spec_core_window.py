# The FarmOps window (docs/specs/core.md: opening, top bar, side menu and tabs, refresh, tiles, table, sorting, side
# card, bottom bar, messages, dialogs, errors). Runs inside tests/test_offline.py (globals: lua, check, gui, ...).
# A test module "zzspec" whose tabs show view models set here is added for this file and removed at its end, so the
# window is checked with known rows, tiles and cards.


def _spec_core_window():
    def ev(code):
        return lua.eval("(function() " + code + " end)()")

    def T(key, *args):
        if args:
            return lua.eval("FarmOps.text")(key, *args)
        return lua.eval("FarmOps.text")(key)

    errors_before = len(lua.eval("errors"))
    lua.execute("""
        SPEC = {builds = 0, runs = 0}
        TEXTS["fo_module_zzspec"] = "Spec"
        TEXTS["fo_tab_zzspec_a"] = "Spec A"
        TEXTS["fo_tab_zzspec_b"] = "Spec B"
        TEXTS["fo_tab_zzspec_c"] = "Spec C"
        function SPEC.rows(n)
            local rows = {}
            for i = 1, n do
                rows[i] = {key = "r" .. i, cells = {name = "Row " .. i}, detail = {title = "Card r" .. i}}
            end
            return rows
        end
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(5)} end
        SPEC.viewB = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(6)} end
        FarmOps.registerModule({id = "zzspec", tabs = {
            {id = "a", build = function(ctx) SPEC.builds = SPEC.builds + 1; SPEC.ctx = ctx; return SPEC.viewA(ctx) end},
            {id = "b", build = function(ctx) return SPEC.viewB(ctx) end},
            {id = "c", build = function(ctx) return {rows = {}} end},
        }})
        -- an element's color (state nil) is role at alpha
        function SPEC.isColor(c, role, alpha)
            if c == nil then return false end
            local r, g, b, a = FarmOps.getColor(role, alpha)
            return math.abs(c[1] - r) < 1e-6 and math.abs(c[2] - g) < 1e-6 and math.abs(c[3] - b) < 1e-6
                and math.abs((c[4] or 1) - a) < 1e-6
        end
        function SPEC.img(el, role, alpha) return el ~= nil and SPEC.isColor(el.imageColors and el.imageColors[0], role, alpha) end
        function SPEC.txt(el, role, alpha) return el ~= nil and SPEC.isColor(el.textColor, role, alpha) end
        function SPEC.vis(el) return el ~= nil and el.visible ~= false end
        function SPEC.keys(rows)
            local out = {}
            for _, row in ipairs(rows) do out[#out + 1] = tostring(row.key) end
            return table.concat(out, " ")
        end
        -- the layout index of a column key (the header buttons are numbered by it)
        function SPEC.headOf(key)
            for i, item in ipairs(FOScreen.instance.layout or {}) do
                if item.col.key == key then return i end
            end
        end
    """)

    # --- opening and closing -------------------------------------------------------------------------------------
    closed = ev("""
        local s = FOScreen.instance
        FOScreen.open("home", "overview"); s:onClickBack()
        local a = FOScreen.getIsOpen()
        FOScreen.open("home", "overview"); s:onClickClose()
        return tostring(a) .. "," .. tostring(FOScreen.getIsOpen())
    """)
    by_id = {e.get("id"): e for e in gui.iter() if e.get("id")}
    close_btn, back_btn = by_id.get("closeButton"), by_id.get("backButton")
    check(closed == "false,false" and close_btn is not None and close_btn.get("onClick") == "onClickClose"
          and float(close_btn.get("position").split()[0].replace("px", "")) > 1700
          and back_btn is not None and back_btn.get("profile") == "buttonBack" and back_btn.get("onClick") == "onClickBack"
          and back_btn.get("text") == "$l10n_fo_ui_close",
          "CORE-002 Esc (the game's Back button, 'Close' in the bottom bar) and the close button at the top right close the window",
          str(closed))

    shown = ev("""
        local inst = FOScreen.instance
        FOScreen.instance = nil
        local n = #logs
        FOMain.onAction()
        FOScreen.instance = inst
        return #logs > n and logs[#logs] or ""
    """)
    check(shown == "InfoDialog: " + T("ui_noScreen") and "could not be loaded" in T("ui_noScreen") and "log.txt" in T("ui_noScreen"),
          "CORE-004 without the window the key shows 'The FarmOps window could not be loaded (details in log.txt)'", shown)

    link = ev("""
        FOScreen.open("zzspec", "b", "r3")
        local s = FOScreen.instance
        local a = s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.row and s.row.key)
        s.ctx.open("zzspec", "a", "r4")
        return a .. " " .. s.module.id .. "/" .. s.tab.id .. "/" .. tostring(s.row and s.row.key) .. " " .. tostring(s.detail and s.detail.title)
    """)
    check(link == "zzspec/b/r3 zzspec/a/r4 Card r4", "CORE-005 a link opens the window at its module, tab and row (and shows its card)", link)

    foot = ev("""local s = FOScreen.instance return s.versionText.text .. "|" .. s.hotkeyText.text""")
    check(foot == f"FarmOps {lua.eval('FarmOps.VERSION')}|{T('ui_hotkeyHint')}" and "Alt+C opens" in foot and "Esc closes" in foot,
          "CORE-006 the foot shows 'FarmOps <version>' and 'Alt+C opens · Esc closes'", foot)

    # --- top bar --------------------------------------------------------------------------------------------------
    clock = ev("""
        local s = FOScreen.instance
        local env = g_currentMission.environment
        local savedTime, savedDays = env.dayTime, env.daysPerPeriod
        s:updateTopBar()
        local a = s.dateText.text
        env.dayTime = env.dayTime + 60000
        s.clockTimer = 1000
        s:update(999)
        local b = s.dateText.text
        s:update(1)
        local c = s.dateText.text
        env.daysPerPeriod = 1
        s:updateTopBar()
        local d = s.dateText.text
        env.dayTime, env.daysPerPeriod = savedTime, savedDays
        s:updateTopBar()
        return {a = a, b = b, c = c, d = d, month = FarmOps.periodName(env.currentPeriod), day = FarmOps.text("ui_dayOf", 2, 3)}
    """)
    check(clock.month in clock.a and clock.day in clock.a and "08:25" in clock.a and clock.b == clock.a and "08:26" in clock.c
          and clock.month in clock.d and clock.day not in clock.d and "Day" not in clock.d,
          "CORE-010 the top bar shows the month, the day of the month (only with more than one day) and the clock, every second",
          f"{clock.a} | {clock.b} | {clock.c} | {clock.d}")

    weather = ev("""
        local s = FOScreen.instance
        local w = g_currentMission.environment.weather
        local temp, rain = w.getCurrentTemperature, w.getIsRaining
        local out = {}
        s:updateTopBar()
        out.money = s.moneyText.text == FarmOps.formatMoney(farms[1]:getBalance()) and s.moneyText.text == g_i18n:formatMoney(farms[1]:getBalance())
        out.sun = s.weatherText.text .. "/" .. tostring(s.weatherIcon.foIcon) .. "/" .. tostring(SPEC.vis(s.weatherIcon))
        w.getIsRaining = function() return true end
        s:updateTopBar()
        out.rain = s.weatherIcon.foIcon
        w.getIsRaining = rain
        w.getCurrentTemperature = function() return -3.2 end
        s:updateTopBar()
        out.snow = s.weatherText.text .. "/" .. tostring(s.weatherIcon.foIcon)
        w.getCurrentTemperature = temp
        local gs, GS = g_gameSettings, GameSettings
        GameSettings = {SETTING = {USE_FAHRENHEIT = "useF"}}
        g_gameSettings = {getValue = function(_, key) return key == "useF" end}
        s:updateTopBar()
        out.fahrenheit = s.weatherText.text
        g_gameSettings, GameSettings = gs, GS
        g_currentMission.environment.weather = nil
        s:updateTopBar()
        out.none = s.weatherText.text .. "/" .. tostring(SPEC.vis(s.weatherIcon))
        g_currentMission.environment.weather = w
        s:updateTopBar()
        return out
    """)
    check(weather.money is True and weather.sun == "18 °C/sun/true" and weather.rain == "rain" and weather.snow == "-3 °C/snow"
          and weather.fahrenheit == "65 °F" and weather.none == "/false",
          "CORE-011 the top bar shows the balance and the temperature (°C or °F) with a sun, rain or snow icon; none without weather",
          f"{weather.money} {weather.sun} {weather.rain} {weather.snow} {weather.fahrenheit} {weather.none}")

    farm = ev("""
        local s = FOScreen.instance
        local out = {}
        s:updateTopBar()
        out.name = s.farmName.text
        out.color = SPEC.img(s.farmColor, FOPlayers.getFarmColor(farms[1]))
        out.sub = s.farmSub.text == FarmOps.text("ui_yearSeason", 2, FarmOps.seasonName(6))
        out.sp = s.farmSub2.text
        g_currentMission.missionDynamicInfo.isMultiplayer = true
        s:updateTopBar()
        out.mp = s.farmSub2.text == FarmOps.text("ui_playersOnline", FOPlayers.countOnline())
        g_currentMission.missionDynamicInfo.isMultiplayer = false
        local getFarmId = g_currentMission.getFarmId
        g_currentMission.getFarmId = function() return 0 end
        s:updateTopBar()
        out.none = s.farmName.text
        g_currentMission.getFarmId = getFarmId
        s:updateTopBar()
        return out
    """)
    check(farm.name == "Green Acres" and farm.color is True and farm.sub is True and farm.sp == "" and farm.mp is True
          and farm.none == T("ui_noFarmShort") == "No farm",
          "CORE-012 the farm card shows name, color, year and season, players online in multiplayer; 'No farm' without one",
          f"{farm.name} {farm.color} {farm.sub} {farm.sp!r} {farm.mp} {farm.none}")

    bell = ev("""
        local s = FOScreen.instance
        local saved = FONotify.list
        local function fill(unread, read)
            FONotify.list = {}
            for i = 1, unread do FONotify.list[#FONotify.list + 1] = {key = "u" .. i, title = "t", read = false} end
            for i = 1, read do FONotify.list[#FONotify.list + 1] = {key = "x" .. i, title = "t", read = true} end
            s:updateTopBar()
            return (SPEC.vis(s.bellCount) and SPEC.vis(s.bellBadge)) and s.bellCount.text or "hidden"
        end
        local out = fill(12, 0) .. "," .. fill(10, 0) .. "," .. fill(9, 0) .. "," .. fill(3, 2) .. "," .. fill(0, 4)
        FONotify.list = saved
        s:updateTopBar()
        s:onClickBell()
        return out .. "," .. s.module.id .. "/" .. s.tab.id
    """)
    check(bell == "9+,9+,9,3,hidden,home/notifications",
          "CORE-013 the bell shows the unread count (9+ above nine) and opens Home > Notifications", bell)

    # --- side menu ------------------------------------------------------------------------------------------------
    menu = ev("""
        local s = FOScreen.instance
        local saved = FarmOps.settings.hiddenModules
        local function has(list, id)
            for _, m in ipairs(list) do if m.id == id then return true end end
            return false
        end
        FarmOps.settings.hiddenModules = {map = true, home = true, settings = true}
        local visible = FarmOps.getVisibleModules()
        s:reloadModules()
        local out = {hiddenOut = not has(visible, "map") and not has(s.modules, "map"),
                     fixedIn = has(visible, "home") and has(visible, "settings") and has(s.modules, "settings"),
                     listed = s.moduleList.count == #s.modules}
        -- a link to the hidden module opens it and shows it in the menu until the window closes
        FOScreen.open("map", "crops")
        out.linked = s.module.id == "map" and has(s.modules, "map") and s.moduleList.count == #s.modules
        s:close()
        -- Remember the last tab on: the hidden module isn't opened again, and stays out of the menu
        local remember = FarmOps.settings.rememberTab
        FarmOps.settings.rememberTab = true
        FOScreen.open()
        out.afterClose = not has(s.modules, "map")
        out.reopened = s.module.id .. "/" .. tostring(s.moduleList.count == #s.modules)
        s:close()
        FarmOps.settings.rememberTab = remember
        FarmOps.settings.hiddenModules = saved
        s:reloadModules()
        return out
    """)
    check(menu.hiddenOut is True and menu.fixedIn is True and menu.listed is True,
          "CORE-022 hidden modules are left out of the side menu; Home and Settings always stay", str(dict(menu)))
    check(menu.linked is True and menu.afterClose is True and menu.reopened == "home/true",
          "CORE-023 a link to a hidden module opens it and shows it in the menu until the window closes; with Remember "
          "the last tab on, the next window opens Home without it", str(dict(menu)))

    badges = ev("""
        local s = FOScreen.instance
        SPEC.alerts = {}
        FOData.registerAlertSource("zzspec", function() return SPEC.alerts end)
        local function alerts(warn, crit, info)
            SPEC.alerts = {}
            for i = 1, warn do SPEC.alerts[#SPEC.alerts + 1] = {key = "w" .. i, severity = 2, module = "zzspec", title = "w"} end
            for i = 1, crit do SPEC.alerts[#SPEC.alerts + 1] = {key = "c" .. i, severity = 3, module = "zzspec", title = "c"} end
            for i = 1, info do SPEC.alerts[#SPEC.alerts + 1] = {key = "i" .. i, severity = 1, module = "zzspec", title = "i"} end
        end
        local function badge(id)
            FOData.invalidate()
            s:reloadModules()
            for i, m in ipairs(s.modules) do
                if m.id == id then
                    local els = s.moduleList.cells[i].foEls
                    if not SPEC.vis(els.navBadge) then return "hidden" end
                    local color = SPEC.img(els.navBadgeBg, "bad") and "red" or (SPEC.img(els.navBadgeBg, "warn") and "yellow" or "?")
                    return els.navBadge.text .. ":" .. color
                end
            end
            return "missing"
        end
        local out = {}
        FOScreen.open("zzspec", "a")
        alerts(2, 0, 1); out.warn = badge("zzspec")
        alerts(2, 1, 1); out.crit = badge("zzspec")
        alerts(120, 0, 0); out.many = badge("zzspec")
        alerts(0, 0, 3); out.info = badge("zzspec")
        -- Home counts its own badge: the unread notifications
        local saved = FONotify.list
        FONotify.list = {{key = "a", read = false}, {key = "b", read = false}, {key = "c", read = true}, {key = "d", read = false}}
        out.home = badge("home")
        -- CORE-239: red when an unread notification is critical (a read critical one doesn't count)
        FONotify.list = {{key = "a", severity = 2, read = false}, {key = "b", severity = 3, read = true}}
        out.homeWarn = badge("home")
        FONotify.list = {{key = "a", severity = 2, read = false}, {key = "b", severity = 3, read = false}}
        out.homeCrit = badge("home")
        -- a module's own count with its own severity; without one it takes its worst alert's color
        local own = FarmOps.getModule("zzspec")
        own.badge = function() return 4, FOData.SEVERITY_CRITICAL end
        alerts(1, 0, 0)
        out.ownCrit = badge("zzspec")
        own.badge = function() return 4 end
        out.ownPlain = badge("zzspec")
        alerts(1, 1, 0)
        out.ownAlertCrit = badge("zzspec")
        own.badge = nil
        FONotify.list = saved
        -- a module's own count that fails: its alert count is shown
        local module = FarmOps.getModule("zzspec")
        module.badge = function() error("spec badge broke") end
        alerts(2, 0, 0)
        SPEC.logsBefore = #logs
        out.broken = badge("zzspec")
        module.badge = nil
        out.log = false
        for i = SPEC.logsBefore + 1, #logs do
            if string.find(logs[i], "[FarmOps] ERROR in badge zzspec: ", 1, true) == 1 and string.find(logs[i], "spec badge broke", 1, true) then
                out.log = true
            end
        end
        SPEC.alerts = {}
        return out
    """)
    check(badges.warn == "2:yellow" and badges.crit == "3:red" and badges.many == "99+:yellow" and badges.info == "hidden",
          "CORE-024 a module's badge counts its warning and critical alerts (99+), yellow for warning and red for critical",
          f"{badges.warn} {badges.crit} {badges.many} {badges.info}")
    check(badges.home.startswith("3:"), "CORE-024 Home counts its own badge: the unread notifications", badges.home)
    check(badges.homeWarn == "1:yellow" and badges.homeCrit == "2:red",
          "CORE-239 Home's badge is red when an unread notification is critical, else yellow",
          f"{badges.homeWarn} {badges.homeCrit}")
    check(badges.ownCrit == "4:red" and badges.ownPlain == "4:yellow" and badges.ownAlertCrit == "4:red",
          "CORE-239 a module's own badge may give its color; without one it takes the color of the module's worst alert",
          f"{badges.ownCrit} {badges.ownPlain} {badges.ownAlertCrit}")
    check(badges.broken == "2:yellow", "CORE-111 when a module's own badge count fails, its alert count is shown", badges.broken)
    check(badges.log is True, "CORE-112 a caught error in a badge writes '[FarmOps] ERROR in badge <module>: <message>' to the log")

    tabs = ev("""
        local s = FOScreen.instance
        FOScreen.open("zzspec", "a")
        local out = {}
        out.shown = tostring(SPEC.vis(s.tabBg1)) .. tostring(SPEC.vis(s.tabBg3)) .. tostring(SPEC.vis(s.tabBg4)) .. tostring(SPEC.vis(s.tabBg8))
        out.active = SPEC.img(s.tabBg1, "accent", 1) and SPEC.txt(s.tabText1, "onAccent") and SPEC.img(s.tabBg2, "panel", 0.75)
            and SPEC.txt(s.tabText2, "dim")
        out.texts = s.tabText1.text .. "|" .. s.tabText2.text
        s:onClickTab2()
        out.clicked = s.tab.id .. tostring(SPEC.img(s.tabBg2, "accent", 1))
        FOScreen.open("map", "crops")
        out.eight = #FarmOps.getModule("map").tabs == 8 and SPEC.vis(s.tabBg8) and s.tabBg9 == nil and FOLayout.GEO.tabs.count == 8
        return out
    """)
    check(tabs.shown == "truetruefalsefalse" and tabs.active is True and tabs.texts == "Spec A|Spec B" and tabs.clicked == "btrue"
          and tabs.eight is True,
          "CORE-025 the tab bar shows the module's tabs (at most 8), the open one in the accent color; a click opens a tab",
          str(dict(tabs)))

    nofarm = ev("""
        local s = FOScreen.instance
        local getFarmId = g_currentMission.getFarmId
        g_currentMission.getFarmId = function() return 0 end
        FOData.invalidate()
        FOScreen.open("fields", "list")
        local a = tostring(s.view.empty) .. "|" .. #s.view.rows
        FOScreen.open("settings", "look")
        local b = #s.view.rows
        g_currentMission.getFarmId = getFarmId
        FOData.invalidate()
        return {a = a, b = b}
    """)
    check(nofarm.a == T("ui_noFarm") + "|0" and T("ui_noFarm") == "Join a farm to see its data here." and nofarm.b > 0,
          "CORE-029 a player without a farm sees 'Join a farm to see its data here.'; Settings works without a farm",
          f"{nofarm.a} {nofarm.b}")

    kept = ev("""
        local s = FOScreen.instance
        s.tabStates["zzspec/a"] = nil
        SPEC.viewA = function()
            return {columns = {{key = "name", title = "Name"}, {key = "n", title = "N"}}, rows = (function()
                local rows = SPEC.rows(5)
                for i, row in ipairs(rows) do row.cells.n = tostring(10 - i) end
                return rows end)()}
        end
        FOScreen.open("zzspec", "a")
        s["onClickHeader" .. SPEC.headOf("n")](s)
        for i, row in ipairs(s.rows) do if row.key == "r2" then s.itemList:setSelectedItem(1, i) end end
        SPEC.ctx.state.filter = "only wheat"
        s:close()
        FOScreen.open("zzspec", "b")
        s:close()
        FOScreen.open("zzspec", "a")
        local state = s.tabStates["zzspec/a"]
        return tostring(state.sortKey) .. "/" .. tostring(state.sortDesc) .. "/" .. tostring(s.row and s.row.key) .. "/"
            .. tostring(SPEC.ctx.state.filter) .. "/" .. SPEC.keys(s.rows)
    """)
    check(kept == "n/false/r2/only wheat/r5 r4 r3 r2 r1",
          "CORE-030 a tab keeps its filters, sort order and selected row when the window is closed and opened again", kept)

    # --- refresh --------------------------------------------------------------------------------------------------
    refresh = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(3)} end
        FarmOps.settings.refresh = 5
        FOScreen.open("zzspec", "a")
        SPEC.builds = 0
        s:update(4900)
        local a = SPEC.builds
        s:update(200)
        local b = SPEC.builds
        FarmOps.settings.refresh = 3
        FOScreen.open("zzspec", "a")
        SPEC.builds = 0
        s:update(2900)
        local c = SPEC.builds
        s:update(200)
        c = c .. SPEC.builds
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(3), live = false} end
        FOScreen.open("zzspec", "a")
        SPEC.builds = 0
        s:update(20000)
        local d = SPEC.builds
        FOScreen.open("settings", "look")
        local e = tostring(s.view.live)
        return a .. b .. c .. d .. e
    """)
    check(refresh == "01010false",
          "CORE-040 an open tab reads the game again every Refresh seconds; tabs the player edits are only built after an action",
          refresh)

    same = ev("""
        local s = FOScreen.instance
        SPEC.n = 4
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(SPEC.n),
                                        kpis = {{label = "Rows", value = tostring(SPEC.n)}}} end
        FOScreen.open("zzspec", "a", "r3")
        local reloads, kpis, details = 0, 0, 0
        local list = s.itemList
        list.reloadData = function(self) reloads = reloads + 1 return getmetatable(self).__index.reloadData(self) end
        s.renderKpis = function(self, k) kpis = kpis + 1 return FOScreen.renderKpis(self, k) end
        s.renderDetail = function(self, d) details = details + 1 return FOScreen.renderDetail(self, d) end
        s:rebuild(true)
        local a = reloads .. kpis .. details .. tostring(s.row and s.row.key)
        SPEC.n = 5
        s:rebuild(true)
        local b = reloads .. tostring(s.row and s.row.key)
        list.reloadData, s.renderKpis, s.renderDetail = nil, nil, nil
        return a .. "|" .. b
    """)
    check(same == "011r3|1r3",
          "CORE-041 a refresh that changes nothing keeps the list (scroll, selected row); tiles and card are drawn again", same)

    status = ev("""
        local s = FOScreen.instance
        local clock = FarmOps.formatClock(FarmOps.now())
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(5)} end
        FOScreen.open("zzspec", "a")
        local a = s.statusText.text == FarmOps.text("ui_rowsUpdated", 5, clock)
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(5), status = "Own status"} end
        s:rebuild(false)
        local b = s.statusText.text
        return tostring(a) .. "|" .. b
    """)
    check(status == "true|Own status",
          "CORE-042 the status line says how many rows there are and when they were read, unless the tab sets its own", status)

    # --- tiles ----------------------------------------------------------------------------------------------------
    tiles = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(2), kpis = {
            {label = "L1", value = "V1", sub = "S1", color = "good", icon = "eye", progress = 0.5},
            {label = "L2", value = "V2", sub = "S2"},
            {label = "L3", value = "V3"}, {label = "L4", value = "V4"}, {label = "L5", value = "V5"}, {label = "L6", value = "V6"}}} end
        FOScreen.open("zzspec", "a")
        local out = {}
        out.five = SPEC.vis(s.kpiBg5) and s.kpiBg6 == nil and FOLayout.GEO.kpi.count == 5
        out.first = s.kpiLabel1.text .. s.kpiValue1.text .. s.kpiSub1.text
        out.bar = SPEC.img(s.kpiBar1, "good") and SPEC.img(s.kpiBar2, "accent")
        out.icon = tostring(s.kpiIcon1.foIcon) .. tostring(SPEC.vis(s.kpiIcon1)) .. tostring(SPEC.vis(s.kpiIcon2))
        out.progress = SPEC.vis(s.kpiTrack1) and SPEC.vis(s.kpiFill1) and math.abs(s.kpiFill1.size[1] - s:px(130)) < 1e-9
            and not SPEC.vis(s.kpiTrack2) and not SPEC.vis(s.kpiFill2)
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(2), kpis = {{label = "Only"}}} end
        s:rebuild(false)
        out.fewer = SPEC.vis(s.kpiBg1) and not SPEC.vis(s.kpiBg2) and not SPEC.vis(s.kpiLabel5)
        return out
    """)
    check(tiles.five is True and tiles.first == "L1V1S1" and tiles.bar is True and tiles.icon == "eyetruefalse"
          and tiles.progress is True and tiles.fewer is True,
          "CORE-050 up to 5 tiles with label, value, sub-line and colored bar, an icon and a progress bar when given",
          str(dict(tiles)))

    # --- table ----------------------------------------------------------------------------------------------------
    table = ev("""
        local s = FOScreen.instance
        local function kinds(cols)
            local out = {}
            for _, item in ipairs(s:layoutColumns(cols)) do out[#out + 1] = item.kind .. item.slot end
            return table.concat(out, " ")
        end
        local cols = {}
        for i = 1, 10 do cols[i] = {key = "c" .. i, title = "C" .. i} end
        local a = kinds(cols)
        local b = kinds({{key = "b1", kind = "bar"}, {key = "b2", kind = "bar"}, {key = "b3", kind = "bar"},
                         {key = "g1", kind = "badge"}, {key = "g2", kind = "badge"}, {key = "g3", kind = "badge"},
                         {key = "m1", kind = "months"}, {key = "m2", kind = "months"}, {key = "t1"}})
        local heads = s.head10 ~= nil and s.head11 == nil and FOLayout.GEO.table.headers == 10
        return a .. "|" .. b .. "|" .. tostring(heads)
    """)
    check(table == "text1 text2 text3 text4 text5 text6 text7 text8|bar1 bar2 badge1 badge2 months1 text1|true",
          "CORE-060 up to 10 columns; a row draws at most 8 text, 2 bar, 2 badge and 1 month column", table)

    empty = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = {}, empty = "No fields yet"} end
        FOScreen.open("zzspec", "a")
        local a = tostring(SPEC.vis(s.emptyText)) .. "/" .. s.emptyText.text
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = {}} end
        s:rebuild(false)
        local b = s.emptyText.text
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(2)} end
        s:rebuild(false)
        return a .. "|" .. b .. "|" .. tostring(SPEC.vis(s.emptyText))
    """)
    check(empty == f"true/No fields yet|{T('ui_empty')}|false",
          "CORE-062 a tab without rows shows its own empty text (or a general one) in place of the table", empty)

    dim = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function()
            local rows = SPEC.rows(2)
            rows[2].dim = true
            return {columns = {{key = "name", title = "Name"}}, rows = rows}
        end
        FOScreen.open("zzspec", "a")
        local c1, c2 = s.itemList.cells[1].foEls.rowC1, s.itemList.cells[2].foEls.rowC1
        return tostring(SPEC.txt(c1, "text")) .. tostring(SPEC.txt(c2, "faint")) .. "|" .. c1.text .. "|" .. c2.text
    """)
    check(dim == "truetrue|Row 1|Row 2", "CORE-063 rows marked dimmed draw their text in the faint color", dim)

    select = ev("""
        local s = FOScreen.instance
        SPEC.viewB = function()
            return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(6),
                    detail = function(row) return {title = "Card " .. row.key} end}
        end
        s.tabStates["zzspec/b"] = nil
        FOScreen.open("zzspec", "b")
        local a = s.row.key .. ":" .. tostring(s.detail and s.detail.title)
        s.itemList:setSelectedItem(1, 3)
        FOScreen.open("zzspec", "a")
        FOScreen.open("zzspec", "b")
        local b = s.row.key .. ":" .. tostring(s.detail and s.detail.title)
        FOScreen.open("zzspec", "b", "r5")
        local c = s.row.key .. ":" .. tostring(s.detail and s.detail.title)
        return a .. " " .. b .. " " .. c
    """)
    check(select == "r1:Card r1 r3:Card r3 r5:Card r5",
          "CORE-064 a tab selects the linked row, else the row selected before, else the first, and shows its card", select)

    # --- sorting --------------------------------------------------------------------------------------------------
    sort = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function()
            local data = {{"Banana", "10", nil, "a", "x"}, {"apple", "9", "b", "b", "x"}, {"cherry", "100", "a", "b", "x"},
                          {"Apple pie", "1", nil, "c", "x"}}
            local rows = {}
            for i, d in ipairs(data) do
                rows[i] = {key = "k" .. i, cells = {name = d[1], n = d[2], e = d[3], d = d[4], fixed = d[5]}}
            end
            return {columns = {{key = "name", title = "Name"}, {key = "n", title = "N"}, {key = "e", title = "E"},
                               {key = "d", title = "D", desc = true}, {key = "fixed", title = "F", sort = false}},
                    rows = rows, sort = {key = "n"}}
        end
        s.tabStates["zzspec/a"] = nil
        FOScreen.open("zzspec", "a")
        local out = {}
        local function arrow() return SPEC.vis(s.sortIcon) and s.sortIcon.foIcon or "none" end
        out.default = SPEC.keys(s.rows) .. ":" .. arrow()
        local function click(key) s["onClickHeader" .. SPEC.headOf(key)](s) return SPEC.keys(s.rows) .. ":" .. arrow() end
        out.name = click("name")
        out.nameAgain = click("name")
        out.n = click("n")
        out.e = click("e")
        out.eDesc = click("e")
        out.d = click("d")
        out.fixed = click("fixed")
        out.fixedButton = tostring(SPEC.vis(s["headButton" .. SPEC.headOf("fixed")]))
        return out
    """)
    check(sort.default == "k4 k2 k1 k3:up", "CORE-073 a tab opens in its own default order until the player sorts it", sort.default)
    check(sort.name == "k2 k4 k1 k3:up" and sort.nameAgain == "k3 k1 k4 k2:down",
          "CORE-070 clicking a heading sorts by that column ascending; clicking it again reverses the order",
          f"{sort.name} {sort.nameAgain}")
    check(sort.d == "k4 k2 k3 k1:down", "CORE-070 a column with its own first direction sorts that way first (descending)", sort.d)
    check(sort.name.endswith(":up") and sort.nameAgain.endswith(":down") and sort.d.endswith(":down"),
          "CORE-071 an arrow after the sorted heading: up for ascending, down for descending", f"{sort.name} {sort.nameAgain} {sort.d}")
    check(sort.n == "k4 k2 k1 k3:up" and sort.name.startswith("k2 k4") and sort.e == "k3 k2 k1 k4:up" and sort.eDesc == "k2 k3 k1 k4:down",
          "CORE-072 numbers sort by value, text without regard to case, empty cells last, ties keep the tab's order",
          f"{sort.n} {sort.name} {sort.e} {sort.eDesc}")
    check(sort.fixed == sort.d and sort.fixedButton == "false",
          "CORE-073 a column marked not sortable ignores clicks (no heading button)", f"{sort.fixed} {sort.fixedButton}")

    # --- side card ------------------------------------------------------------------------------------------------
    card = ev("""
        local s = FOScreen.instance
        SPEC.runs = 0
        local lines = {}
        for i = 1, 15 do lines[i] = {label = "L" .. i, value = "V" .. i} end
        lines[2].bar = 0.5
        lines[3].header = true
        local bars = {}
        for i = 1, 15 do bars[i] = {value = i, label = "b" .. i} end
        SPEC.viewA = function()
            local rows = SPEC.rows(4)
            rows[1].detail = {title = "Title", sub = "Sub", image = "store/tractor.dds", badge = {text = "OK", color = "good"},
                              lines = lines, notes = "Some notes",
                              actions = {{text = "First", run = function() SPEC.runs = SPEC.runs + 1 end},
                                         {text = "Second", run = function() SPEC.runs = SPEC.runs + 10 end},
                                         {text = "Off", enabled = false, run = function() SPEC.runs = SPEC.runs + 100 end},
                                         {text = "Fourth"}}}
            rows[2].detail = {title = "T2", icon = "eye", badge = {text = "A much longer badge text", color = "bad"},
                              chart = {title = "Chart", bars = bars}}
            return {columns = {{key = "name", title = "Name"}}, rows = rows}
        end
        FOScreen.open("zzspec", "a", "r1")
        local out = {}
        out.head = s.detailTitle.text .. "|" .. s.detailSub.text
        out.picture = SPEC.vis(s.detailPicture) and s.detailPicture.imageFilename == "store/tractor.dds" and not SPEC.vis(s.detailIcon)
        out.badge = s.detailBadge.text .. tostring(SPEC.txt(s.detailBadge, "good")) .. tostring(SPEC.img(s.detailBadgeBg, "good", 0.2))
        local shortW = s.detailBadgeBg.size[1]
        out.lines = SPEC.vis(s.lineLabel13) and s.lineLabel13.text == "L13" and s.lineLabel14 == nil and FOLayout.GEO.detail.rows == 13
        out.bar = SPEC.vis(s.lineTrack2) and SPEC.vis(s.lineFill2) and not SPEC.vis(s.lineTrack1)
        out.header = SPEC.txt(s.lineLabel3, "accent") and SPEC.txt(s.lineLabel1, "dim")
        out.notes = tostring(SPEC.vis(s.detailNotes)) .. s.detailNotes.text .. tostring(SPEC.vis(s.miniTitle))
        out.actions = SPEC.vis(s.actionBg3) and s.actionBg4 == nil and FOLayout.GEO.actions.count == 3
        out.primary = SPEC.img(s.actionBg1, "accent", 1) and SPEC.txt(s.actionText1, "onAccent") and SPEC.img(s.actionBg2, "panel2", 1)
        out.disabled = SPEC.img(s.actionBg3, "line", 0.5) and SPEC.txt(s.actionText3, "faint")
        s:onClickAction3()
        s:onClickAction1()
        s:onClickAction2()
        out.runs = SPEC.runs
        FOScreen.open("zzspec", "a", "r2")
        out.icon = tostring(s.detailIcon.foIcon) .. tostring(SPEC.vis(s.detailIcon)) .. tostring(SPEC.vis(s.detailPicture))
        out.wider = s.detailBadgeBg.size[1] > shortW + 1e-6
        out.chart = tostring(SPEC.vis(s.miniTitle)) .. s.miniLabel1.text .. "," .. s.miniLabel12.text .. tostring(s.miniBar13 == nil)
            .. tostring(not SPEC.vis(s.detailNotes))
        return out
    """)
    check(card.head == "Title|Sub" and card.picture is True and card.icon == "eyetruefalse" and card.badge == "OKtruetrue"
          and card.wider is True,
          "CORE-080 the card shows title, sub-line, the row's picture or an icon, and a colored badge sized to its text",
          str(dict(card)))
    check(card.lines is True and card.bar is True and card.header is True,
          "CORE-081 up to 13 label / value lines; a line can have a bar; heading lines in the accent color", str(dict(card)))
    check(card.notes == "trueSome notesfalse" and card.chart == "trueb4,b15truetrue",
          "CORE-082 below the lines: notes, or a bar chart of up to 12 bars (the newest)", f"{card.notes} {card.chart}")
    check(card.actions is True and card.primary is True and card.disabled is True and card.runs == 11,
          "CORE-084 up to 3 action buttons; the first highlighted, a disabled one grayed out and does nothing",
          f"{card.actions} {card.primary} {card.disabled} {card.runs}")

    summary = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = {}, summary = {title = "About this tab"}} end
        FOScreen.open("zzspec", "a")
        local a = s.detailTitle.text .. tostring(SPEC.vis(s.detailTitle)) .. tostring(SPEC.vis(s.detailEmpty))
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = {}} end
        s:rebuild(false)
        local b = tostring(SPEC.vis(s.detailEmpty)) .. s.detailEmpty.text .. tostring(SPEC.vis(s.detailTitle))
        return a .. "|" .. b
    """)
    check(summary == f"About this tabtruefalse|true{T('ui_selectRow')}false" and T("ui_selectRow") == "Select a row to see its details.",
          "CORE-083 with no row selected: the tab's summary card, or 'Select a row to see its details.'", summary)

    # --- bottom bar -----------------------------------------------------------------------------------------------
    bottom = ev("""
        local s = FOScreen.instance
        SPEC.runs = 0
        SPEC.viewA = function()
            local rows = SPEC.rows(2)
            rows[1].detail = {title = "A", actions = {{text = "Do", run = function() SPEC.runs = SPEC.runs + 1 end},
                                                      {text = "Off", enabled = false, run = function() SPEC.runs = SPEC.runs + 100 end},
                                                      {text = "Third", run = function() SPEC.runs = SPEC.runs + 10 end}}}
            rows[2].detail = {title = "B", actions = {{text = "Only"}}}
            return {columns = {{key = "name", title = "Name"}}, rows = rows,
                    tabAction = (not SPEC.noTabAction) and {text = "Filter: all", run = function() SPEC.runs = SPEC.runs + 1000 end} or nil}
        end
        SPEC.noTabAction = false
        FOScreen.open("zzspec", "a", "r1")
        local out = {}
        out.first = tostring(SPEC.vis(s.okButton)) .. s.okButton.text .. tostring(SPEC.vis(s.activateButton))
            .. tostring(SPEC.vis(s.extra1Button)) .. s.extra1Button.text
        s:onClickOk(); s:onClickActivate(); s:onClickExtra1()
        out.runs = SPEC.runs
        out.extra2 = tostring(SPEC.vis(s.extra2Button)) .. s.extra2Button.text
        s:onClickExtra2()
        out.runs2 = SPEC.runs
        FOScreen.open("zzspec", "a", "r2")
        out.second = tostring(SPEC.vis(s.okButton)) .. s.okButton.text .. tostring(SPEC.vis(s.activateButton)) .. tostring(SPEC.vis(s.extra1Button))
        SPEC.noTabAction = true
        s:rebuild(false)
        out.noExtra2 = tostring(SPEC.vis(s.extra2Button))
        return out
    """)
    check(bottom.first == "trueDofalsetrueThird" and bottom.runs == 11 and bottom.second == "trueOnlyfalsefalse",
          "CORE-090 the card's actions are on OK, Activate and Extra 1; a missing or disabled one is hidden", str(dict(bottom)))
    check(bottom.extra2 == "trueFilter: all" and bottom.runs2 == 1011 and bottom.noExtra2 == "false",
          "CORE-091 the tab's own action is on Extra 2 with the tab's text, hidden when the tab has none", str(dict(bottom)))

    again = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function()
            local rows = SPEC.rows(1)
            rows[1].detail = {title = "A", actions = {{text = "Change", run = function() return true end},
                                                      {text = "Look", run = function() return false end}}}
            return {columns = {{key = "name", title = "Name"}}, rows = rows}
        end
        FOScreen.open("zzspec", "a", "r1")
        SPEC.builds = 0
        FOData.cache.zzspec = {time = g_time, value = 1}
        s:onClickActivate()
        local a = SPEC.builds .. tostring(FOData.cache.zzspec ~= nil)
        s:onClickOk()
        return a .. "|" .. SPEC.builds .. tostring(FOData.cache.zzspec ~= nil)
    """)
    check(again == "0true|1false", "CORE-093 after an action that changed something the tab is built again from fresh game data", again)

    # --- messages and dialogs -------------------------------------------------------------------------------------
    toast = ev("""
        local s = FOScreen.instance
        SPEC.viewA = function() return {columns = {{key = "name", title = "Name"}}, rows = SPEC.rows(1)} end
        FOScreen.open("zzspec", "a")
        s.ctx.toast("Saved", "good")
        local a = tostring(SPEC.vis(s.toastText)) .. s.toastText.text .. tostring(SPEC.img(s.toastBar, "good")) .. tostring(SPEC.vis(s.toastBar))
        g_time = g_time + 3400
        s:update(1)
        local b = tostring(SPEC.vis(s.toastText))
        g_time = g_time + 200
        s:update(1)
        return a .. "|" .. b .. "|" .. tostring(SPEC.vis(s.toastText)) .. tostring(SPEC.vis(s.toastBg)) .. "|" .. FOScreen.TOAST_TIME
    """)
    check(toast == "trueSavedtruetrue|true|falsefalse|3500",
          "CORE-100 a short message with a colored bar appears at the bottom and goes away after 3.5 seconds", toast)

    dialog = ev("""
        local s = FOScreen.instance
        local show = YesNoDialog.show
        YesNoDialog.show = function(callback, target, text, title)
            SPEC.dialog = text .. "|" .. tostring(title)
            callback(target, SPEC.answer)
        end
        FOScreen.open("zzspec", "a")
        SPEC.runs, SPEC.builds = 0, 0
        SPEC.answer = false
        s.ctx.confirm("Delete it?", function() SPEC.runs = SPEC.runs + 1 return true end)
        local a = SPEC.dialog .. "|" .. SPEC.runs .. SPEC.builds
        SPEC.answer = true
        s.ctx.confirm("Delete it?", function() SPEC.runs = SPEC.runs + 1 return true end)
        YesNoDialog.show = show
        return a .. "|" .. SPEC.runs .. SPEC.builds
    """)
    check(dialog == "Delete it?|FarmOps|00|11",
          "CORE-240 an action that asks first asks in a Yes / No dialog titled FarmOps; only Yes does it, and the tab is built again", dialog)

    text_in = ev("""
        local s = FOScreen.instance
        local show = TextInputDialog.show
        TextInputDialog.show = function(callback, target, default, prompt, title, maxChars, okText)
            SPEC.input = tostring(default) .. "|" .. tostring(prompt) .. "|" .. tostring(maxChars)
            callback(target, "Typed", SPEC.ok)
        end
        FOScreen.open("zzspec", "a")
        SPEC.got = "none"
        SPEC.ok = false
        s.ctx.askText("Name", "Old name", function(text) SPEC.got = text end)
        local a = SPEC.input .. "|" .. SPEC.got
        SPEC.ok = true
        s.ctx.askText("Name", "Old name", function(text) SPEC.got = text end)
        TextInputDialog.show = show
        return a .. "|" .. SPEC.got
    """)
    check(text_in == "Old name|Name|120|none|Typed",
          "CORE-102 a text dialog asks for names and notes (up to 120 characters); Cancel changes nothing", text_in)

    # --- errors ---------------------------------------------------------------------------------------------------
    errs = ev("""
        local s = FOScreen.instance
        local out = {}
        local first = #logs
        SPEC.viewA = function() error("spec tab boom") end
        FOScreen.open("zzspec", "a")
        out.tab = tostring(s.view.empty)
        FOScreen.open("zzspec", "b")
        out.other = #s.view.rows
        FOScreen.open("home", "overview")
        out.home = #s.view.rows
        SPEC.viewB = function()
            local rows = SPEC.rows(2)
            for _, row in ipairs(rows) do row.detail = nil end
            return {columns = {{key = "name", title = "Name"}}, rows = rows, detail = function(row) error("spec card boom") end}
        end
        FOScreen.open("zzspec", "b", "r1")
        out.card = tostring(s.detailTitle.text)
        SPEC.viewB = function()
            local rows = SPEC.rows(1)
            rows[1].detail = {title = "A", actions = {{text = "Break", run = function() error("spec action boom") end}}}
            return {columns = {{key = "name", title = "Name"}}, rows = rows}
        end
        FOScreen.open("zzspec", "b", "r1")
        s:onClickOk()
        out.action = s.toastText.text .. tostring(SPEC.img(s.toastBar, "bad")) .. tostring(SPEC.vis(s.toastText))
        local found = {}
        for i = first + 1, #logs do
            for _, where in ipairs({"zzspec/a", "detail b", "action Break"}) do
                if string.find(logs[i], "[FarmOps] ERROR in " .. where .. ": ", 1, true) == 1 then found[#found + 1] = where end
            end
        end
        out.logs = table.concat(found, ",")
        return out
    """)
    check(errs.tab.startswith(T("ui_tabError", "")) and "spec tab boom" in errs.tab and errs.other == 6 and errs.home > 0
          and T("ui_tabError", "x") == "This tab hit an error: x",
          "CORE-110 an error while building a tab shows 'This tab hit an error: <message>'; other tabs keep working",
          f"{errs.tab} {errs.other} {errs.home}")
    check(errs.card == T("ui_error") == "Something went wrong (details in log.txt)" and errs.action == T("ui_error") + "truetrue",
          "CORE-111 an error in a card shows a card 'Something went wrong (details in log.txt)'; in an action a red message",
          f"{errs.card} {errs.action}")
    check(errs.logs == "zzspec/a,detail b,action Break",
          "CORE-112 every caught error writes '[FarmOps] ERROR in <where>: <message>' (tab, card, action) to log.txt", errs.logs)

    # --- clean up: the test module, its texts, alert source and states; the errors caused on purpose ---------------
    lua.execute("""
        local s = FOScreen.instance
        if FOScreen.getIsOpen() then s:close() end
        FarmOps.moduleById.zzspec = nil
        for i = #FarmOps.modules, 1, -1 do
            if FarmOps.modules[i].id == "zzspec" then table.remove(FarmOps.modules, i) end
        end
        for i = #FOData.alertSources, 1, -1 do
            if FOData.alertSources[i].id == "zzspec" then table.remove(FOData.alertSources, i) end
        end
        for _, key in ipairs({"fo_module_zzspec", "fo_tab_zzspec_a", "fo_tab_zzspec_b", "fo_tab_zzspec_c"}) do TEXTS[key] = nil end
        for _, id in ipairs({"a", "b", "c"}) do s.tabStates["zzspec/" .. id] = nil end
        FarmOps.settings.lastModule = "home"
        FarmOps.settings.lastTab.zzspec = nil
        FarmOps.settings.refresh = 3
        FOData.cache.zzspec = nil
        FOData.invalidate()
        SPEC = nil
    """)
    caused = list(lua.eval("errors").values())[errors_before:]
    lua.execute(f"for i = #errors, {errors_before} + 1, -1 do table.remove(errors, i) end")
    check(all("spec " in e and "boom" in e or "spec badge broke" in e for e in caused),
          "the window checks cause only their own errors", " | ".join(caused)[:300])


_spec_core_window()
