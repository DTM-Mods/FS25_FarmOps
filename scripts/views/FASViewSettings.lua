-- FASViewSettings: the Settings module (this player's own settings, FASSettings; nothing goes over the network).
--   look    theme, accent colour, remember the last tab, refresh interval
--   hud     the small HUD: on/off, corner, size, what it shows
--   notify  pop-up notifications: the main switch and one per category
--   menu    which modules the side menu shows (Home and Settings always stay)
--   data    Precision Farming and debug settings, plus what FarmAssist sees (version, savegame, counts); clear the
--           notification centre
-- One row per entry of FASSettings.DEFS with that group; Next / Previous (Toggle for on/off) step through its choices.
-- Works without a farm (module flag noFarmNeeded).

local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local GROUP_ICON = {look = "eye", hud = "info", notify = "bell", menu = "home", data = "box"}
local FIXED_MODULES = {home = true, settings = true}

local function defsOf(group)
    local list = {}
    for i, def in ipairs(FASSettings.DEFS) do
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
    return not sameValue(FASSettings.get(def.key), def.default)
end

-- a category switch does nothing while the main notification switch is off
local function isInactive(def)
    return def.group == "notify" and def.key ~= "notify" and FASSettings.get("notify") == false
end

local function settingIcon(def, value)
    if def.kind == "bool" then
        return value and "check" or "cross", value and "good" or "faint"
    end
    return GROUP_ICON[def.group] or "gear", "accent"
end

local function settingRow(item)
    local def = item.def
    local value = FASSettings.get(def.key)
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
    return {text = text, run = function()
        FASSettings.step(def.key, step)
        return true
    end}
end

local function settingDetail(def)
    if def == nil then
        return nil
    end
    local value = FASSettings.get(def.key)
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
    table.insert(actions, {text = T("set_reset"), enabled = isChanged(def), run = function()
        FASSettings.set(def.key, def.default)
        return true
    end})
    local icon, iconColor = settingIcon(def, value)
    return {
        title = T("set_" .. def.key),
        sub = T("setgroup_" .. def.group),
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
        detail = function(row) return settingDetail(FASSettings.byKey[row.key]) end,
        live = false,
    }
end

local function onOff(key)
    local on = FASSettings.get(key) == true
    return on and T("ui_on") or T("ui_off"), on and "good" or "faint"
end

---------------------------------------------------------------------------------------------------------------------
-- look, hud, notify
---------------------------------------------------------------------------------------------------------------------

local function buildLook(ctx)
    local remember, rememberColor = onOff("rememberTab")
    return buildGroup("look", {
        {label = T("set_theme"), value = FASSettings.showValue("theme"), sub = T("set_kpiThemeSub"), color = "accent", icon = "eye"},
        {label = T("set_accent"), value = FASSettings.showValue("accent"), sub = T("set_kpiAccentSub"), color = "accent", icon = "star"},
        {label = T("set_refresh"), value = FASSettings.showValue("refresh"), sub = T("set_kpiRefreshSub"), icon = "refresh"},
        {label = T("set_rememberTab"), value = remember, sub = T("set_kpiRememberSub"), color = rememberColor, icon = "pin"},
    })
end

local function buildHud(ctx)
    local hud, hudColor = onOff("hudEnabled")
    local parts, on = {"hudField", "hudMoney", "hudAlerts"}, 0
    for _, key in ipairs(parts) do
        if FASSettings.get(key) == true then
            on = on + 1
        end
    end
    local menus, menusColor = onOff("hudInMenus")
    return buildGroup("hud", {
        {label = T("set_kpiHud"), value = hud, sub = T("set_kpiHudSub"), color = hudColor, icon = "eye"},
        {label = T("set_hudPosition"), value = FASSettings.showValue("hudPosition"), sub = T("set_kpiPositionSub"), icon = "map"},
        {label = T("set_hudScale"), value = FASSettings.showValue("hudScale"), sub = T("set_kpiScaleSub"), icon = "search"},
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
            if FASSettings.get(item.def.key) == true then
                on = on + 1
            end
        end
    end
    local list = FASNotify ~= nil and FASNotify.list or {}
    local unread = FASNotify ~= nil and FASNotify.getUnreadCount() or 0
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
    FASSettings.setModuleHidden(id, hidden)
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
                    FASSettings.setModuleHidden(module.id, false)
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
-- data (settings + what FarmAssist sees)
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
    local plans, tasks, pins = 0, 0, 0
    if FASShared ~= nil and FASShared.allRecords ~= nil then
        for _, record in ipairs(FASShared.allRecords()) do
            if record.kind == "plan" then
                plans = plans + 1
            elseif record.kind == "task" then
                tasks = tasks + 1
            elseif record.kind == "pin" then
                pins = pins + 1
            end
        end
    end
    return plans + tasks + pins, plans, tasks, pins
end

local function clearNotifications(ctx)
    local list = FASNotify ~= nil and FASNotify.list or {}
    if #list == 0 then
        ctx.toast(T("set_noNotifications"), "info")
        return false
    end
    ctx.confirm(T("set_clearConfirm", #list), function()
        FASNotify.clear()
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
    add("savegame", F.getSavegameKey(), "info", {{label = T("set_diagSettingsFile"), value = FASSettings.getPath()}})
    local pf = FASPF ~= nil and FASPF.isActive() or false
    add("pf", pf and T("set_active") or T("set_notActive"), pf and "good" or "faint",
        {{label = T("set_usePrecisionFarming"), value = FASSettings.showValue("usePrecisionFarming")}})
    local fields = FASFields ~= nil and FASFields.getAll() or {}
    local own = FASFields ~= nil and FASFields.getOwn() or {}
    add("fields", T("set_diagFieldsValue", #fields, #own), "info")
    local crops = FASCrops ~= nil and FASCrops.getAll() or {}
    local plantable = FASCrops ~= nil and FASCrops.getPlantable ~= nil and FASCrops.getPlantable() or {}
    add("crops", tostring(#crops), "info", {{label = T("set_diagPlantable"), value = tostring(#plantable)}})
    local notes = FASNotify ~= nil and FASNotify.list or {}
    local unread = FASNotify ~= nil and FASNotify.getUnreadCount() or 0
    add("notifications", T("set_diagNotificationsValue", #notes, unread), unread > 0 and "warn" or "info",
        {{label = T("set_kpiUnread"), value = tostring(unread)}},
        {{text = T("set_clearNotifications"), enabled = #notes > 0, run = function(_, c) return clearNotifications(c) end},
         {text = T("set_markRead"), enabled = unread > 0, run = function()
            FASNotify.markAllRead()
            return true
         end}})
    local total, plans, tasks, pins = sharedCounts()
    add("shared", tostring(total), "info", {{label = T("set_diagPlans"), value = tostring(plans)},
        {label = T("set_diagTasks"), value = tostring(tasks)}, {label = T("set_diagPins"), value = tostring(pins)}})
    return list
end

local function buildData(ctx)
    local rows = {}
    for _, item in ipairs(defsOf("data")) do
        table.insert(rows, settingRow(item))
    end
    local diag = diagnostics()
    local byKey = {}
    local base = #FASSettings.DEFS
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
    local notes = FASNotify ~= nil and FASNotify.list or {}
    local total = sharedCounts()
    local pf = FASPF ~= nil and FASPF.isActive() or false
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
                return settingDetail(FASSettings.byKey[row.key])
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

FarmAssist.registerModule({
    id = "settings",
    noFarmNeeded = true,
    tabs = {
        {id = "look", build = buildLook},
        {id = "hud", build = buildHud},
        {id = "notify", build = buildNotify},
        {id = "menu", build = buildMenu},
        {id = "data", build = buildData},
    },
})
