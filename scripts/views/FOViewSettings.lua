-- FOViewSettings: the Settings module (this player's own settings, FOSettings; nothing goes over the network).
--   look          theme, accent color, remember the last tab, refresh interval, FarmOps's language
--   hud           the small HUD: on/off, corner, size, what it shows
--   notify        pop-up notifications: the main switch and one per category
--   menu          which modules the side menu shows (Home and Settings always stay)
--   data          Precision Farming and debug settings, plus what FarmOps sees (version, savegame, counts); clear the
--                 notification center
--   game          the savegame's own game settings, read-only (difficulty, growth, plowing / lime / weeds / stones, fuel,
--                 what helpers buy, time scale, ...)
--   integrations  which known mods / DLCs and which map are active (FOIntegrations) and what FarmOps does with each
--   modules       every setting other modules registered (FOSettings.register with group = a module id), grouped under
--                 the module's title
-- One row per entry of FOSettings.DEFS with that group; Next / Previous (Toggle for on/off) step through its choices;
-- a def's onChange(value) runs after a change made here. Works without a farm (module flag noFarmNeeded).
--
-- Language: "game" (the game's language, default) or a language FarmOps has a file for (translations/translation_<code>.xml
-- in the mod folder, read with XMLFile.load into FarmOps.languageTexts); applied when the settings load and on change.
-- Game API (VS = game source, SG = seen in a real savegame, MOD = other mods, UNV = unverified):
--   XMLFile.load(name, path), xml:getString(key), xml:delete(), fileExists(path)   VS (FruitTypeDesc.lua:226 per API notes)
--   missionInfo.economicDifficulty (1..3) VS AbstractMission.lua:643; growthMode (1 = seasonal) VS SowingMachine.lua:861,
--     MOD CropIsReadyAlert; plowingRequiredEnabled VS FieldManager.lua:255; limeRequired, stonesEnabled, weedsEnabled,
--     fruitDestruction (Wheels.lua:860), fuelUsage 1..3 VS Motorized.lua:2183, dirtInterval 1..4 VS Washable.lua:712,
--     helperBuyFuel VS Motorized.lua:2212, helperBuySeeds / helperBuyFertilizer VS Sprayer.lua:478, helperSlurrySource /
--     helperManureSource (1 = off, more = the helper refills) VS Sprayer.lua:478; isSnowEnabled, trafficEnabled,
--     stopAndGoBraking, trailerFillLimit, automaticMotorStartEnabled, plannedDaysPerPeriod, timeScale SG careerSavegame.xml
--   g_currentMission:getEffectiveTimeScale() VS BaleManager.lua:276; environment.daysPerPeriod VS BunkerSilo.lua:307
--   On a multiplayer client these are the values the server sent (the game syncs its savegame settings: UNV).

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local GROUP_ICON = {look = "eye", hud = "info", notify = "bell", menu = "home", data = "box", game = "gear", integrations = "link",
                    modules = "plan"}
local OWN_GROUPS = {look = true, hud = true, notify = true, menu = true, data = true, game = true, integrations = true, modules = true}
local FIXED_MODULES = {home = true, settings = true}

local function shorten(text, max)
    text = tostring(text or "")
    local length = utf8Strlen ~= nil and utf8Strlen(text) or string.len(text)
    if length <= max then
        return text
    end
    if utf8Substr ~= nil then
        return utf8Substr(text, 0, max - 3) .. "..."
    end
    return string.sub(text, 1, max - 3) .. "..."
end

---------------------------------------------------------------------------------------------------------------------
-- Language (FarmOps's own texts in another language than the game's)
---------------------------------------------------------------------------------------------------------------------

-- the languages the game has (codes of its translation files); a choice only when FarmOps has that file
local LANGUAGE_CODES = {"en", "de", "fr", "es", "it", "pl", "cz", "nl", "pt", "br", "ru", "uk", "hu", "ro", "tr", "da", "sv",
                        "no", "fi", "jp", "kr", "cs", "ct", "ea", "fc", "id", "vi"}

local function languagePath(code)
    return F.MOD_DIR .. "translations/translation_" .. code .. ".xml"
end

local LANGUAGE_CHOICES = {"game"}
if fileExists ~= nil and F.MOD_DIR ~= nil then
    for _, code in ipairs(LANGUAGE_CODES) do
        if fileExists(languagePath(code)) then
            table.insert(LANGUAGE_CHOICES, code)
        end
    end
end

-- {["fo_key"] = text} of a translation file, or nil
local function loadLanguage(code)
    local path = languagePath(code)
    if XMLFile == nil or XMLFile.load == nil or fileExists == nil or not fileExists(path) then
        return nil
    end
    local xml = XMLFile.load("foLanguage", path)
    if xml == nil then
        return nil
    end
    local texts, count = {}, 0
    while count < 20000 do
        local base = string.format("l10n.texts.text(%d)", count)
        local name = xml:getString(base .. "#name")
        if name == nil then
            break
        end
        texts[name] = xml:getString(base .. "#text") or ""
        count = count + 1
    end
    xml:delete()
    return count > 0 and texts or nil
end

local function applyLanguage(code)
    code = code or FOSettings.get("language") or "game"
    if code == "game" then
        F.languageTexts = nil
        return true
    end
    local texts = loadLanguage(code)
    F.languageTexts = texts
    if texts == nil then
        F.log("language %s: no texts found", tostring(code))
        return false
    end
    return true
end

FOSettings.register({key = "language", kind = "choice", default = "game", choices = LANGUAGE_CHOICES, group = "look",
    show = function(v) return v == "game" and T("set_languageGame") or T("set_lang_" .. v) end,
    onChange = function(v) applyLanguage(v) end})

-- the notification categories of the reminders, goals and weather alerts (FOReminders, Calendar)
FOSettings.register({key = "notifyReminders", kind = "bool", default = true, group = "notify"})
FOSettings.register({key = "notifyGoals", kind = "bool", default = true, group = "notify"})
FOSettings.register({key = "notifyWeather", kind = "bool", default = true, group = "notify"})

-- the language is applied by FOSettings itself (onChange runs on load and on every change)

-- the title of a settings group: our own groups, else the module's title
local function groupTitle(group)
    if not OWN_GROUPS[group] and F.getModule(group) ~= nil then
        return F.moduleTitle(F.getModule(group))
    end
    return T("setgroup_" .. tostring(group))
end

local function defsOf(group)
    local list = {}
    for i, def in ipairs(FOSettings.DEFS) do
        if def.group == group then
            table.insert(list, {def = def, order = i})
        end
    end
    return list
end

-- how a value of a setting reads (any value, not only the current one)
local function showChoice(def, value)
    if def.kind == "bool" then
        return value and T("ui_on") or T("ui_off")
    end
    if def.show ~= nil and value ~= nil then
        return def.show(value)
    end
    return tostring(value)
end

local function sameValue(a, b)
    if type(a) == "number" and type(b) == "number" then
        return math.abs(a - b) < 0.001
    end
    return a == b
end

local function valueBadge(def, value)
    if def.kind == "bool" then
        return {text = showChoice(def, value), color = value and "good" or "faint"}
    end
    return {text = showChoice(def, value), color = "accent"}
end

local function isChanged(def)
    return not sameValue(FOSettings.get(def.key), def.default)
end

-- a category switch does nothing while the main notification switch is off
local function isInactive(def)
    return def.group == "notify" and def.key ~= "notify" and FOSettings.get("notify") == false
end

local function settingIcon(def, value)
    if def.kind == "bool" then
        return value and "check" or "cross", value and "good" or "faint"
    end
    local module = not OWN_GROUPS[def.group] and F.getModule(def.group) or nil
    return GROUP_ICON[def.group] or (module ~= nil and module.icon) or "gear", "accent"
end

-- a change made here: the def's own reaction (language, ...); the side menu follows a new language
local function afterChange(def, ctx)
    if def.key == "language" and ctx ~= nil and ctx.screen ~= nil and ctx.screen.reloadModules ~= nil then
        ctx.screen:reloadModules()
        ctx.open("settings", "look", def.key)
    end
end

local function settingRow(item)
    local def = item.def
    local value = FOSettings.get(def.key)
    local icon, iconColor = settingIcon(def, value)
    local changed = isChanged(def)
    return {
        key = def.key,
        icon = icon,
        iconColor = iconColor,
        dim = isInactive(def),
        cells = {
            name = T("set_" .. def.key),
            value = valueBadge(def, value),
            state = changed and {text = T("set_changed"), color = "accent"} or {text = T("set_default"), color = "faint"},
        },
        sort = {name = item.order, value = showChoice(def, value), state = changed and 0 or 1},
    }
end

local function stepAction(def, step, text)
    return {text = text, run = function(_, c)
        FOSettings.step(def.key, step)
        afterChange(def, c)
        return true
    end}
end

local function settingDetail(def)
    if def == nil then
        return nil
    end
    local value = FOSettings.get(def.key)
    local lines = {
        {label = T("set_current"), value = showChoice(def, value), color = valueBadge(def, value).color},
        {label = T("set_defaultValue"), value = showChoice(def, def.default), color = "dim"},
    }
    if def.kind ~= "bool" and def.choices ~= nil then
        table.insert(lines, {label = T("set_choices", #def.choices), value = "", header = true})
        for i, choice in ipairs(def.choices) do
            if #lines >= 13 then
                break
            end
            local selected = sameValue(choice, value)
            table.insert(lines, {label = showChoice(def, choice), value = selected and T("set_selected") or "",
                color = selected and "accent" or "faint"})
        end
    end
    local notes = T("set_" .. def.key .. "_desc")
    if isInactive(def) then
        notes = notes .. "\n" .. T("set_notifyMasterOff")
    end
    local actions
    if def.kind == "bool" then
        actions = {stepAction(def, 1, value and T("set_switchOff") or T("set_switchOn"))}
    else
        actions = {stepAction(def, 1, T("set_next")), stepAction(def, -1, T("set_previous"))}
    end
    if def.key == "hudPosition" then
        -- the card has three buttons: this one takes the place of Previous (Next goes round)
        table.remove(actions)
        table.insert(actions, {text = T("set_hudMove"), enabled = FOSettings.get("hudEnabled") ~= false, run = function()
            FOHud.requestMove()
        end})
    end
    table.insert(actions, {text = T("set_reset"), enabled = isChanged(def), run = function(_, c)
        FOSettings.set(def.key, def.default)
        afterChange(def, c)
        return true
    end})
    local icon, iconColor = settingIcon(def, value)
    return {
        title = T("set_" .. def.key),
        sub = groupTitle(def.group),
        icon = icon,
        iconColor = iconColor,
        badge = valueBadge(def, value),
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local SETTING_COLUMNS = function()
    return {
        {key = "name", title = T("set_colSetting")},
        {key = "value", title = T("set_colValue"), w = 260, kind = "badge"},
        {key = "state", title = T("set_colState"), w = 140},
    }
end

local function groupSummary(group, text)
    return {title = T("setgroup_" .. group), icon = GROUP_ICON[group] or "gear", notes = text or T("setgroup_" .. group .. "_desc")}
end

-- a settings tab for one group, with its own KPI tiles
local function buildGroup(group, kpis)
    local rows = {}
    for _, item in ipairs(defsOf(group)) do
        table.insert(rows, settingRow(item))
    end
    return {
        kpis = kpis,
        columns = SETTING_COLUMNS(),
        rows = rows,
        sort = {key = "name"},
        empty = T("set_noSettings"),
        summary = groupSummary(group),
        detail = function(row) return settingDetail(FOSettings.byKey[row.key]) end,
        live = false,
    }
end

local function onOff(key)
    local on = FOSettings.get(key) == true
    return on and T("ui_on") or T("ui_off"), on and "good" or "faint"
end

---------------------------------------------------------------------------------------------------------------------
-- look, hud, notify
---------------------------------------------------------------------------------------------------------------------

local function buildLook(ctx)
    local remember, rememberColor = onOff("rememberTab")
    return buildGroup("look", {
        {label = T("set_theme"), value = FOSettings.showValue("theme"), sub = T("set_kpiThemeSub"), color = "accent", icon = "eye"},
        {label = T("set_accent"), value = FOSettings.showValue("accent"), sub = T("set_kpiAccentSub"), color = "accent", icon = "star"},
        {label = T("set_refresh"), value = FOSettings.showValue("refresh"), sub = T("set_kpiRefreshSub"), icon = "refresh"},
        {label = T("set_rememberTab"), value = remember, sub = T("set_kpiRememberSub"), color = rememberColor, icon = "pin"},
        {label = T("set_language"), value = FOSettings.showValue("language"), sub = T("set_kpiLanguageSub", #LANGUAGE_CHOICES - 1),
         color = "info", icon = "info"},
    })
end

local function buildHud(ctx)
    local hud, hudColor = onOff("hudEnabled")
    local parts, on = {"hudField", "hudMoney", "hudAlerts"}, 0
    for _, key in ipairs(parts) do
        if FOSettings.get(key) == true then
            on = on + 1
        end
    end
    local menus, menusColor = onOff("hudInMenus")
    return buildGroup("hud", {
        {label = T("set_kpiHud"), value = hud, sub = T("set_kpiHudSub"), color = hudColor, icon = "eye"},
        {label = T("set_hudPosition"), value = FOSettings.showValue("hudPosition"), sub = T("set_kpiPositionSub"), icon = "map"},
        {label = T("set_hudScale"), value = FOSettings.showValue("hudScale"), sub = T("set_kpiScaleSub"), icon = "search"},
        {label = T("set_kpiParts"), value = T("set_kpiOf", on, #parts), sub = T("set_kpiPartsSub"), color = "info", icon = "info",
         progress = on / #parts},
        {label = T("set_kpiInMenus"), value = menus, sub = T("set_kpiInMenusSub"), color = menusColor, icon = "gear"},
    })
end

local function buildNotify(ctx)
    local master, masterColor = onOff("notify")
    local total, on = 0, 0
    for _, item in ipairs(defsOf("notify")) do
        if item.def.key ~= "notify" then
            total = total + 1
            if FOSettings.get(item.def.key) == true then
                on = on + 1
            end
        end
    end
    local list = FONotify ~= nil and FONotify.list or {}
    local unread = FONotify ~= nil and FONotify.getUnreadCount() or 0
    return buildGroup("notify", {
        {label = T("set_kpiPopups"), value = master, sub = T("set_kpiPopupsSub"), color = masterColor, icon = "bell"},
        {label = T("set_kpiCategories"), value = T("set_kpiOf", on, total), sub = T("set_kpiCategoriesSub"), color = "info",
         icon = "check", progress = total > 0 and on / total or 0},
        {label = T("set_kpiUnread"), value = tostring(unread), sub = T("set_kpiUnreadSub"), color = unread > 0 and "warn" or "faint",
         icon = "warn"},
        {label = T("set_kpiNotifications"), value = tostring(#list), sub = T("set_kpiNotificationsSub"), icon = "clock"},
    })
end

---------------------------------------------------------------------------------------------------------------------
-- menu
---------------------------------------------------------------------------------------------------------------------

local function isHidden(id)
    local settings = F.settings
    return not FIXED_MODULES[id] and settings ~= nil and settings.hiddenModules ~= nil and settings.hiddenModules[id] == true
end

-- hides / shows a module and brings the side menu up to date (Settings stays selected)
local function setHidden(ctx, id, hidden)
    FOSettings.setModuleHidden(id, hidden)
    local screen = ctx.screen
    if screen ~= nil and screen.reloadModules ~= nil then
        screen:reloadModules()
    end
    ctx.open("settings", "menu", id)
    return true
end

local function tabList(module)
    local names = {}
    for _, tab in ipairs(module.tabs or {}) do
        table.insert(names, F.tabTitle(module, tab))
    end
    return names
end

local function moduleBadge(module)
    if FIXED_MODULES[module.id] then
        return {text = T("set_moduleAlways"), color = "info"}
    elseif isHidden(module.id) then
        return {text = T("set_moduleHidden"), color = "faint"}
    end
    return {text = T("set_moduleShown"), color = "good"}
end

local function moduleDetail(module)
    if module == nil then
        return nil
    end
    local hidden = isHidden(module.id)
    local lines = {{label = T("set_colState"), value = moduleBadge(module).text, color = moduleBadge(module).color}}
    for i, name in ipairs(tabList(module)) do
        if #lines >= 13 then
            break
        end
        table.insert(lines, {label = T("set_tabN", i), value = name})
    end
    local actions = {}
    if FIXED_MODULES[module.id] then
        table.insert(actions, {text = T("set_moduleHide"), enabled = false, run = function() return false end})
    else
        table.insert(actions, {text = hidden and T("set_moduleShow") or T("set_moduleHide"), run = function(_, c)
            return setHidden(c, module.id, not hidden)
        end})
    end
    if not hidden and module.id ~= "settings" then
        table.insert(actions, {text = T("ui_open"), run = function(_, c) c.open(module.id) end})
    end
    return {
        title = F.moduleTitle(module),
        sub = T("set_moduleTabs", #(module.tabs or {})),
        icon = module.icon or "info",
        iconColor = hidden and "faint" or "accent",
        badge = moduleBadge(module),
        lines = lines,
        notes = FIXED_MODULES[module.id] and T("set_moduleFixedNote") or T("set_moduleNote"),
        actions = actions,
    }
end

local function buildMenu(ctx)
    local rows = {}
    local shown, hidden, tabs = 0, 0, 0
    for i, module in ipairs(F.modules) do
        local isOff = isHidden(module.id)
        if isOff then
            hidden = hidden + 1
        else
            shown = shown + 1
        end
        tabs = tabs + #(module.tabs or {})
        table.insert(rows, {
            key = module.id,
            icon = module.icon or "info",
            iconColor = isOff and "faint" or "accent",
            dim = isOff,
            cells = {
                name = F.moduleTitle(module),
                tabs = table.concat(tabList(module), ", "),
                state = moduleBadge(module),
            },
            sort = {name = i, tabs = #(module.tabs or {}), state = isOff and 1 or 0},
        })
    end
    local view = {
        kpis = {
            {label = T("set_kpiModules"), value = tostring(#F.modules), sub = T("set_kpiModulesSub", tabs), icon = "home"},
            {label = T("set_kpiShown"), value = tostring(shown), sub = T("set_kpiShownSub"), color = "good", icon = "eye",
             progress = #F.modules > 0 and shown / #F.modules or 0},
            {label = T("set_kpiHidden"), value = tostring(hidden), sub = T("set_kpiHiddenSub"), color = hidden > 0 and "warn" or "faint",
             icon = "lock"},
        },
        columns = {
            {key = "name", title = T("set_colModule"), w = 200},
            {key = "tabs", title = T("set_colTabs")},
            {key = "state", title = T("set_colState"), w = 150, kind = "badge"},
        },
        rows = rows,
        sort = {key = "name"},
        empty = T("set_noModules"),
        summary = groupSummary("menu"),
        detail = function(row) return moduleDetail(F.getModule(row.key)) end,
        live = false,
    }
    if hidden > 0 then
        view.tabAction = {text = T("set_showAll"), run = function(c)
            for _, module in ipairs(F.modules) do
                if isHidden(module.id) then
                    FOSettings.setModuleHidden(module.id, false)
                end
            end
            if c.screen ~= nil and c.screen.reloadModules ~= nil then
                c.screen:reloadModules()
            end
            c.open("settings", "menu")
            return true
        end}
    end
    return view
end

---------------------------------------------------------------------------------------------------------------------
-- data (settings + what FarmOps sees)
---------------------------------------------------------------------------------------------------------------------

local function gameMode()
    if not F.isMultiplayer() then
        return T("set_modeSingle")
    elseif F.isServer() then
        return T("set_modeHost")
    end
    return T("set_modeClient")
end

local function sharedCounts()
    local plans, tasks, pins, other = 0, 0, 0, 0
    if FOShared ~= nil and FOShared.allRecords ~= nil then
        for _, record in ipairs(FOShared.allRecords()) do
            if record.kind == "plan" then
                plans = plans + 1
            elseif record.kind == "task" then
                tasks = tasks + 1
            elseif record.kind == "pin" then
                pins = pins + 1
            else
                other = other + 1
            end
        end
    end
    return plans + tasks + pins + other, plans, tasks, pins, other
end

local function clearNotifications(ctx)
    local list = FONotify ~= nil and FONotify.list or {}
    if #list == 0 then
        ctx.toast(T("set_noNotifications"), "info")
        return false
    end
    ctx.confirm(T("set_clearConfirm", #list), function()
        FONotify.clear()
        ctx.toast(T("set_cleared"), "good")
        return true
    end)
    return false
end

-- the read-only rows: {id, value, color, lines, actions}
local function diagnostics()
    local list = {}
    local function add(id, value, color, lines, actions)
        table.insert(list, {id = id, value = value, color = color or "info", lines = lines or {}, actions = actions})
    end
    add("version", F.VERSION, "accent", {{label = T("set_diagMode"), value = gameMode()},
        {label = T("set_diagModules"), value = tostring(#F.modules)}})
    add("mode", gameMode(), "info", {{label = T("set_diagServer"), value = F.isServer() and T("ui_yes") or T("ui_no")},
        {label = T("set_diagAdmin"), value = F.isMasterUser() and T("ui_yes") or T("ui_no")},
        {label = T("set_diagFarm"), value = F.hasFarm() and tostring(F.getFarmId()) or T("ui_noFarmShort")}})
    add("savegame", F.getSavegameKey(), "info", {{label = T("set_diagSettingsFile"), value = FOSettings.getPath()}})
    local pf = FOPF ~= nil and FOPF.isActive() or false
    add("pf", pf and T("set_active") or T("set_notActive"), pf and "good" or "faint",
        {{label = T("set_usePrecisionFarming"), value = FOSettings.showValue("usePrecisionFarming")}})
    local fields = FOFields ~= nil and FOFields.getAll() or {}
    local own = FOFields ~= nil and FOFields.getOwn(true) or {}
    add("fields", T("set_diagFieldsValue", #fields, #own), "info")
    local crops = FOCrops ~= nil and FOCrops.getAll() or {}
    local plantable = FOCrops ~= nil and FOCrops.getPlantable ~= nil and FOCrops.getPlantable() or {}
    add("crops", tostring(#crops), "info", {{label = T("set_diagPlantable"), value = tostring(#plantable)}})
    local notes = FONotify ~= nil and FONotify.list or {}
    local unread = FONotify ~= nil and FONotify.getUnreadCount() or 0
    add("notifications", T("set_diagNotificationsValue", #notes, unread), unread > 0 and "warn" or "info",
        {{label = T("set_kpiUnread"), value = tostring(unread)}},
        {{text = T("set_clearNotifications"), enabled = #notes > 0, run = function(_, c) return clearNotifications(c) end},
         {text = T("set_markRead"), enabled = unread > 0, run = function()
            FONotify.markAllRead()
            return true
         end}})
    local total, plans, tasks, pins, other = sharedCounts()
    add("shared", tostring(total), "info", {{label = T("set_diagPlans"), value = tostring(plans)},
        {label = T("set_diagTasks"), value = tostring(tasks)}, {label = T("set_diagPins"), value = tostring(pins)},
        {label = T("set_diagOther"), value = tostring(other)}})
    return list
end

local function buildData(ctx)
    local rows = {}
    for _, item in ipairs(defsOf("data")) do
        table.insert(rows, settingRow(item))
    end
    local diag = diagnostics()
    local byKey = {}
    local base = #FOSettings.DEFS
    for i, d in ipairs(diag) do
        local key = "diag_" .. d.id
        byKey[key] = d
        table.insert(rows, {
            key = key,
            icon = "info",
            iconColor = "dim",
            cells = {
                name = T("set_diag_" .. d.id),
                value = {text = d.value, color = d.color},
                state = {text = T("set_readOnly"), color = "faint"},
            },
            sort = {name = base + i, value = d.value, state = 2},
        })
    end
    local notes = FONotify ~= nil and FONotify.list or {}
    local total = sharedCounts()
    local pf = FOPF ~= nil and FOPF.isActive() or false
    return {
        kpis = {
            {label = T("set_diag_version"), value = F.VERSION, sub = T("set_kpiVersionSub"), color = "accent", icon = "logo"},
            {label = T("set_diag_mode"), value = gameMode(), sub = T("set_kpiModeSub"), icon = "people"},
            {label = T("set_diag_pf"), value = pf and T("set_active") or T("set_notActive"), sub = T("set_kpiPfSub"),
             color = pf and "good" or "faint", icon = "leaf"},
            {label = T("set_kpiNotifications"), value = tostring(#notes), sub = T("set_kpiNotificationsSub"), icon = "bell"},
            {label = T("set_diag_shared"), value = tostring(total), sub = T("set_kpiSharedSub"), icon = "link"},
        },
        columns = SETTING_COLUMNS(),
        rows = rows,
        sort = {key = "name"},
        summary = groupSummary("data"),
        detail = function(row)
            local d = byKey[row.key]
            if d == nil then
                return settingDetail(FOSettings.byKey[row.key])
            end
            return {
                title = T("set_diag_" .. d.id),
                sub = T("set_diagSub"),
                icon = "info",
                badge = {text = d.value, color = d.color},
                lines = d.lines,
                notes = T("set_diag_" .. d.id .. "_desc"),
                actions = d.actions,
            }
        end,
        tabAction = {text = T("set_clearNotifications"), run = function(c) return clearNotifications(c) end},
    }
end

---------------------------------------------------------------------------------------------------------------------
-- game (the savegame's game settings, read-only)
---------------------------------------------------------------------------------------------------------------------

local function missionInfo()
    return g_currentMission ~= nil and g_currentMission.missionInfo or {}
end

local function boolValue(v)
    if v == nil then
        return nil
    end
    local on = v == true or v == "true"
    return on and T("ui_on") or T("ui_off"), on and "good" or "faint"
end

-- a number setting with texts set_<prefix>_<n> for the values it can have (else the number)
local function levelValue(v, prefix, maxKnown)
    local n = tonumber(v)
    if n == nil then
        return nil
    end
    if n >= 1 and n <= maxKnown and n == math.floor(n) then
        return T(prefix .. n), "accent"
    end
    return tostring(v), "accent"
end

local DIFFICULTY_NAMES = {EASY = 1, NORMAL = 2, HARD = 3}

-- the rows: {id, read = function(info) -> text, color}
local GAME_ROWS = {
    {id = "economicDifficulty", read = function(info)
        local v = info.economicDifficulty
        if type(v) == "string" then
            v = DIFFICULTY_NAMES[string.upper(v)] or v
        end
        return levelValue(v, "set_diff_", 3)
    end},
    {id = "growthMode", read = function(info) return levelValue(info.growthMode, "set_growth_", 3) end},
    {id = "daysPerPeriod", read = function(info)
        local env = F.getEnvironment()
        local d = env ~= nil and env.daysPerPeriod or info.plannedDaysPerPeriod
        return d ~= nil and tostring(d) or nil, "accent"
    end},
    {id = "timeScale", read = function(info)
        local scale
        if g_currentMission ~= nil and g_currentMission.getEffectiveTimeScale ~= nil then
            scale = tonumber(g_currentMission:getEffectiveTimeScale())
        end
        scale = scale or tonumber(info.timeScale)
        if scale == nil then
            return nil
        end
        return T("set_timeScaleValue", F.formatNumber(scale, scale < 1 and 1 or 0)), "accent"
    end},
    {id = "plowingRequiredEnabled", read = function(info) return boolValue(info.plowingRequiredEnabled) end},
    {id = "limeRequired", read = function(info) return boolValue(info.limeRequired) end},
    {id = "weedsEnabled", read = function(info) return boolValue(info.weedsEnabled) end},
    {id = "stonesEnabled", read = function(info) return boolValue(info.stonesEnabled) end},
    {id = "fruitDestruction", read = function(info) return boolValue(info.fruitDestruction) end},
    {id = "isSnowEnabled", read = function(info) return boolValue(info.isSnowEnabled) end},
    {id = "fuelUsage", read = function(info) return levelValue(info.fuelUsage, "set_level_", 3) end},
    {id = "dirtInterval", read = function(info) return levelValue(info.dirtInterval, "set_dirt_", 4) end},
    {id = "helperBuyFuel", read = function(info) return boolValue(info.helperBuyFuel) end},
    {id = "helperBuySeeds", read = function(info) return boolValue(info.helperBuySeeds) end},
    {id = "helperBuyFertilizer", read = function(info) return boolValue(info.helperBuyFertilizer) end},
    {id = "helperSlurrySource", read = function(info)
        local n = tonumber(info.helperSlurrySource)
        return n ~= nil and T(n <= 1 and "set_source_off" or (n == 2 and "set_source_buy" or "set_source_storage")) or nil, "accent"
    end},
    {id = "helperManureSource", read = function(info)
        local n = tonumber(info.helperManureSource)
        return n ~= nil and T(n <= 1 and "set_source_off" or (n == 2 and "set_source_buy" or "set_source_storage")) or nil, "accent"
    end},
    {id = "trafficEnabled", read = function(info) return boolValue(info.trafficEnabled) end},
    {id = "stopAndGoBraking", read = function(info) return boolValue(info.stopAndGoBraking) end},
    {id = "trailerFillLimit", read = function(info) return boolValue(info.trailerFillLimit) end},
    {id = "automaticMotorStartEnabled", read = function(info) return boolValue(info.automaticMotorStartEnabled) end},
}

local function gameValues()
    local info = missionInfo()
    local list = {}
    for i, row in ipairs(GAME_ROWS) do
        local text, color = row.read(info)
        if text ~= nil then
            table.insert(list, {id = row.id, text = text, color = color or "accent", order = i})
        end
    end
    return list
end

local function buildGame(ctx)
    local rows, byKey = {}, {}
    local values = {}
    for _, v in ipairs(gameValues()) do
        values[v.id] = v
        local key = "game_" .. v.id
        byKey[key] = v
        table.insert(rows, {
            key = key,
            icon = GROUP_ICON.game,
            iconColor = v.color == "faint" and "faint" or "accent",
            cells = {name = T("set_game_" .. v.id), value = {text = v.text, color = v.color}, state = {text = T("set_readOnly"), color = "faint"}},
            sort = {name = v.order, value = v.text, state = 0},
        })
    end
    local rules, on = 0, 0
    for _, id in ipairs({"plowingRequiredEnabled", "limeRequired", "weedsEnabled", "stonesEnabled"}) do
        if values[id] ~= nil then
            rules = rules + 1
            if values[id].color == "good" then
                on = on + 1
            end
        end
    end
    local function kpiValue(id)
        return values[id] ~= nil and values[id].text or "-"
    end
    return {
        live = false,
        kpis = {
            {label = T("set_game_economicDifficulty"), value = kpiValue("economicDifficulty"), sub = T("set_kpiDifficultySub"), color = "accent",
             icon = "coins"},
            {label = T("set_game_growthMode"), value = kpiValue("growthMode"), sub = T("set_kpiGrowthSub"), color = "good", icon = "leaf"},
            {label = T("set_game_timeScale"), value = kpiValue("timeScale"), sub = T("set_kpiTimeSub", kpiValue("daysPerPeriod")), icon = "clock"},
            {label = T("set_kpiRules"), value = T("set_kpiOf", on, rules), sub = T("set_kpiRulesSub"), color = "info", icon = "field",
             progress = rules > 0 and on / rules or 0},
        },
        columns = SETTING_COLUMNS(),
        rows = rows,
        sort = {key = "name"},
        empty = T("set_noGameSettings"),
        summary = groupSummary("game"),
        detail = function(row)
            local v = byKey[row.key]
            if v == nil then
                return nil
            end
            return {title = T("set_game_" .. v.id), sub = T("setgroup_game"), icon = GROUP_ICON.game, badge = {text = v.text, color = v.color},
                    lines = {{label = T("set_current"), value = v.text, color = v.color}, {label = T("set_colState"), value = T("set_readOnly")}},
                    notes = T("set_game_" .. v.id .. "_desc") .. "\n" .. T("set_gameChangeNote")}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- integrations (other mods, DLCs, the map)
---------------------------------------------------------------------------------------------------------------------

local function buildIntegrations(ctx)
    local rows, byKey = {}, {}
    local known = FOIntegrations.getKnown()
    local activeKnown = 0
    for _, k in ipairs(known) do
        if k.active then
            activeKnown = activeKnown + 1
        end
        local key = "int_" .. k.id
        byKey[key] = {kind = "known", entry = k}
        table.insert(rows, {
            key = key,
            icon = k.active and "link" or "dot",
            iconColor = k.active and (k.uses and "good" or "accent") or "faint",
            dim = not k.active,
            -- SET-083: the title only, never the modder or the mod group
            cells = {name = k.title,
                     value = k.active and {text = T("set_active"), color = "good"} or {text = T("set_notActive"), color = "faint"},
                     state = k.active and (k.uses and {text = T("set_intUsed"), color = "good"} or {text = T("set_intDetected"), color = "info"})
                         or {text = "-", color = "faint"}},
            sort = {name = (k.active and 0 or 1) * 1000 + k.order, value = k.active and 0 or 1, state = k.uses and 0 or 1},
        })
    end
    local map = FOIntegrations.getMap()
    byKey.int_map = {kind = "map", map = map}
    table.insert(rows, {key = "int_map", icon = "map", iconColor = "accent",
        cells = {name = T("set_intMap"), value = {text = shorten(map.title, 30), color = "accent"}, state = map.modName ~= nil and T("set_intMapMod")
            or {text = T("set_intMapBase"), color = "dim"}},
        sort = {name = -1, value = 0, state = 0}})
    local knownMods = {}
    for _, k in ipairs(FOIntegrations.KNOWN) do
        knownMods[k.mod] = true
    end
    local mods, dlcs = 0, 0
    for i, m in ipairs(FOIntegrations.getMods()) do
        if m.isDlc then
            dlcs = dlcs + 1
        else
            mods = mods + 1
        end
        if not knownMods[m.name] and not m.isMap then
            local key = "mod_" .. m.name
            byKey[key] = {kind = "mod", mod = m}
            table.insert(rows, {key = key, icon = m.isDlc and "star" or "box", iconColor = m.isDlc and "violet" or "dim",
                cells = {name = shorten(m.title, 40), value = m.version ~= nil and {text = tostring(m.version), color = "dim"} or {text = "-", color = "faint"},
                         state = m.isDlc and {text = T("set_intDlc"), color = "violet"} or {text = T("set_intMod"), color = "faint"}},
                sort = {name = 10000 + (m.isDlc and 0 or 5000) + i, value = 2, state = 2}})
        end
    end
    return {
        live = false,
        kpis = {
            {label = T("set_kpiMods"), value = tostring(mods), sub = T("set_kpiModsSub"), icon = "box"},
            {label = T("set_kpiDlcs"), value = tostring(dlcs), sub = T("set_kpiDlcsSub"), color = "violet", icon = "star"},
            {label = T("set_kpiKnown"), value = T("set_kpiOf", activeKnown, #known), sub = T("set_kpiKnownSub"), color = "good", icon = "link",
             progress = #known > 0 and activeKnown / #known or 0},
            {label = T("set_intMap"), value = shorten(map.title, 18), sub = map.modName ~= nil and T("set_intMapMod") or T("set_intMapBase"),
             color = "accent", icon = "map"},
        },
        columns = {
            {key = "name", title = T("set_colMod")},
            {key = "value", title = T("set_colState"), w = 200, kind = "badge"},
            {key = "state", title = T("set_colFarmOps"), w = 200},
        },
        rows = rows,
        sort = {key = "name"},
        empty = T("set_noMods"),
        summary = groupSummary("integrations"),
        detail = function(row)
            local item = byKey[row.key]
            if item == nil then
                return nil
            elseif item.kind == "known" then
                local k = item.entry
                local lines = {{label = T("set_intFile"), value = k.mod}, {label = T("set_colState"), value = k.active and T("set_active") or T("set_notActive"),
                    color = k.active and "good" or "faint"}}
                if k.version ~= nil then
                    table.insert(lines, {label = T("set_intVersion"), value = tostring(k.version)})
                end
                local actions = {}
                if k.id == "pf" then
                    table.insert(actions, {text = T("set_usePrecisionFarming"), run = function(_, c) c.open("settings", "data", "usePrecisionFarming") end})
                elseif k.id == "els" then
                    table.insert(actions, {text = T("module_economy"), run = function(_, c) c.open("economy", "loan") end})
                end
                return {title = k.title, sub = T("set_intSub"), icon = "link", iconColor = k.active and "good" or "faint",
                        badge = k.active and {text = T("set_active"), color = "good"} or {text = T("set_notActive"), color = "faint"},
                        lines = lines, notes = T("int_" .. k.id .. "_does"), actions = actions}
            elseif item.kind == "map" then
                local m = item.map
                return {title = m.title, sub = T("set_intMap"), icon = "map", lines = {{label = T("set_intMapId"), value = tostring(m.mapId or "-")},
                        {label = T("set_intFile"), value = m.modName or T("set_intMapBase")}}, notes = T("set_intMapNote")}
            end
            local m = item.mod
            return {title = m.title, sub = m.isDlc and T("set_intDlc") or T("set_intMod"), icon = m.isDlc and "star" or "box",
                    lines = {{label = T("set_intFile"), value = m.name}, {label = T("set_intVersion"), value = tostring(m.version or "-")}},
                    notes = T("set_intOtherNote")}
        end,
    }
end

---------------------------------------------------------------------------------------------------------------------
-- modules (the settings other modules registered)
---------------------------------------------------------------------------------------------------------------------

local function moduleSettings()
    local groups = {}
    for gi, module in ipairs(F.modules) do
        local defs = {}
        if not OWN_GROUPS[module.id] then
            for i, def in ipairs(FOSettings.DEFS) do
                if def.group == module.id then
                    table.insert(defs, {def = def, order = i})
                end
            end
        end
        if #defs > 0 then
            table.insert(groups, {module = module, defs = defs, index = gi})
        end
    end
    return groups
end

local function buildModules(ctx)
    local rows, headers = {}, {}
    local total, changed = 0, 0
    local groups = moduleSettings()
    for _, g in ipairs(groups) do
        local key = "mod_" .. g.module.id
        headers[key] = g
        table.insert(rows, {key = key, icon = g.module.icon or "info", iconColor = "accent",
            cells = {name = {text = F.moduleTitle(g.module), color = "accent"}, value = {text = T("set_modCount", #g.defs), color = "info"},
                     state = ""},
            sort = {name = g.index * 1000, value = g.index * 1000, state = g.index * 1000}})
        for _, item in ipairs(g.defs) do
            total = total + 1
            if isChanged(item.def) then
                changed = changed + 1
            end
            local row = settingRow(item)
            row.cells.name = "    " .. row.cells.name
            row.sort = {name = g.index * 1000 + item.order, value = g.index * 1000 + item.order, state = g.index * 1000 + item.order}
            table.insert(rows, row)
        end
    end
    local columns = SETTING_COLUMNS()
    for _, col in ipairs(columns) do
        col.sort = false
    end
    return {
        live = false,
        kpis = {
            {label = T("set_kpiModSettings"), value = tostring(total), sub = T("set_kpiModSettingsSub"), icon = "plan"},
            {label = T("set_kpiModGroups"), value = tostring(#groups), sub = T("set_kpiModGroupsSub"), color = "info", icon = "home"},
            {label = T("set_kpiChanged"), value = tostring(changed), sub = T("set_kpiChangedSub"), color = changed > 0 and "accent" or "faint",
             icon = "gear"},
        },
        columns = columns,
        rows = rows,
        sort = {key = "name"},
        empty = T("set_noModuleSettings"),
        summary = groupSummary("modules"),
        detail = function(row)
            local g = headers[row.key]
            if g == nil then
                return settingDetail(FOSettings.byKey[row.key])
            end
            local lines = {}
            for _, item in ipairs(g.defs) do
                if #lines < 13 then
                    table.insert(lines, {label = T("set_" .. item.def.key), value = showChoice(item.def, FOSettings.get(item.def.key)),
                        color = valueBadge(item.def, FOSettings.get(item.def.key)).color})
                end
            end
            return {title = F.moduleTitle(g.module), sub = T("set_modCount", #g.defs), icon = g.module.icon or "info", lines = lines,
                    notes = T("setgroup_modules_desc"), actions = {{text = T("ui_open"), run = function(_, c) c.open(g.module.id) end}}}
        end,
    }
end

FarmOps.registerModule({
    id = "settings",
    noFarmNeeded = true,
    tabs = {
        {id = "look", build = buildLook},
        {id = "hud", build = buildHud},
        {id = "notify", build = buildNotify},
        {id = "menu", build = buildMenu},
        {id = "data", build = buildData},
        {id = "game", build = buildGame},
        {id = "integrations", build = buildIntegrations},
        {id = "modules", build = buildModules},
    },
})
