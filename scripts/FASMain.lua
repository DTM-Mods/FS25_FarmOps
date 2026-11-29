-- FASMain: start-up. Loads last (modDesc order), after every module has registered.
--   - the FarmAssist key (action FAS_MENU, Alt+C by default) on foot and in vehicles: opens / closes the window
--   - the mod event listener: loadMap / update / draw / deleteMap
--   - savegame: the server writes the shared farm data (FASShared) when the game saves (ItemSystem.save)
--   - console: fasInfo (what FarmAssist sees in this savegame, for bug reports)

FASMain = {}
FASMain.ACTION = "FAS_MENU"
FASMain.actionTargets = {}
FASMain.HISTORY_SAVE_INTERVAL = 600000

---------------------------------------------------------------------------------------------------------------------
-- Hotkey
---------------------------------------------------------------------------------------------------------------------

function FASMain.onAction()
    if FASScreen == nil or not FASScreen.toggle() then
        if InfoDialog ~= nil and InfoDialog.show ~= nil then
            InfoDialog.show(FarmAssist.text("ui_noScreen"))
        end
    end
end

-- the game calls this for every input context (on foot, in a vehicle)
function FASMain.onRegisterGlobalPlayerActionEvents(inputComponent, contextName)
    local action = InputAction ~= nil and InputAction[FASMain.ACTION] or nil
    if action == nil or g_inputBinding == nil then
        return
    end
    local key = contextName or "default"
    local target = FASMain.actionTargets[key] or {}
    FASMain.actionTargets[key] = target
    local _, eventId = g_inputBinding:registerActionEvent(action, target, FASMain.onAction, false, true, false, true)
    if eventId ~= nil then
        g_inputBinding:setActionEventTextVisibility(eventId, false)
    end
end

if PlayerInputComponent ~= nil and PlayerInputComponent.registerGlobalPlayerActionEvents ~= nil then
    PlayerInputComponent.registerGlobalPlayerActionEvents = Utils.appendedFunction(
        PlayerInputComponent.registerGlobalPlayerActionEvents, FASMain.onRegisterGlobalPlayerActionEvents)
end

---------------------------------------------------------------------------------------------------------------------
-- Listener
---------------------------------------------------------------------------------------------------------------------

FASListener = {}

function FASListener:loadMap(name)
    FASSettings.load()
    FASCrops.reset()
    FASFields.reset()
    FASPF.reset()
    FASData.invalidate()
    FASShared.reset()
    FASNotify.reset()
    FASHud.reset()
    if FASPlayers ~= nil and FASPlayers.reset ~= nil then
        FASPlayers.reset()
    end
    if FarmAssist.isServer() or not FarmAssist.isMultiplayer() then
        FASShared.load()
    end
    if g_dedicatedServer == nil then
        FASHistory.load()
    end
    FASMain.historyTimer = FASMain.HISTORY_SAVE_INTERVAL
    FarmAssist.isLoaded = true
    if addConsoleCommand ~= nil then
        addConsoleCommand("fasInfo", "FarmAssist: what the mod sees in this savegame", "consoleInfo", FASMain)
    end
    FarmAssist.log("v%s loaded: %d modules, server %s, multiplayer %s, settings %s", FarmAssist.VERSION,
        #FarmAssist.modules, tostring(FarmAssist.isServer()), tostring(FarmAssist.isMultiplayer()), FASSettings.getPath())
end

function FASListener:update(dt)
    if not FarmAssist.isLoaded then
        return
    end
    FASSettings.update(dt)
    FASHistory.update(dt)
    FASNotify.update(dt)
    FASHud.update(dt)
    if FASPlayers ~= nil and FASPlayers.update ~= nil then
        FASPlayers.update(dt)
    end
    -- clients keep their own history; write it now and then (the server also writes it when the game saves)
    FASMain.historyTimer = (FASMain.historyTimer or 0) - dt
    if FASMain.historyTimer <= 0 then
        FASMain.historyTimer = FASMain.HISTORY_SAVE_INTERVAL
        if g_dedicatedServer == nil then
            FASHistory.save()
        end
    end
end

function FASListener:draw()
    if FarmAssist.isLoaded then
        FASHud.draw()
    end
end

function FASListener:deleteMap()
    if not FarmAssist.isLoaded then
        return
    end
    FASSettings.save()
    if g_dedicatedServer == nil then
        FASHistory.save()
    end
    if FASMap ~= nil then
        FASMap.reset()
    end
    FASHud.delete()
    FASData.invalidate()
    FASCrops.reset()
    FASFields.reset()
    if removeConsoleCommand ~= nil then
        removeConsoleCommand("fasInfo")
    end
    FarmAssist.isLoaded = false
end

addModEventListener(FASListener)

---------------------------------------------------------------------------------------------------------------------
-- Savegame
---------------------------------------------------------------------------------------------------------------------

if ItemSystem ~= nil and ItemSystem.save ~= nil then
    ItemSystem.save = Utils.prependedFunction(ItemSystem.save, function(...)
        if FarmAssist.isLoaded then
            if FarmAssist.isServer() or not FarmAssist.isMultiplayer() then
                FASShared.save()
            end
            if g_dedicatedServer == nil then
                FASHistory.save()
            end
        end
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Console
---------------------------------------------------------------------------------------------------------------------

function FASMain:consoleInfo()
    local lines = {}
    local function add(fmt, ...)
        table.insert(lines, string.format(fmt, ...))
    end
    add("FarmAssist %s  farm %d  server %s  multiplayer %s", FarmAssist.VERSION, FarmAssist.getFarmId(),
        tostring(FarmAssist.isServer()), tostring(FarmAssist.isMultiplayer()))
    local fields = FASFields.getAll()
    add("fields %d (own %d), crops %d, plantable %d", #fields, #FASFields.getOwn(), #FASCrops.getAll(),
        #FASCrops.getPlantable())
    local own = FASFields.getOwn()[1]
    if own ~= nil then
        add("first own field %s: %s %s, ground %s, spray %d/%d, lime %d, plow %d, weeds %d, stones %d", own.name,
            own.crop ~= nil and own.crop.name or "-", tostring(own.growthText), tostring(own.groundType), own.spray or 0,
            own.sprayMax or 0, own.limeLevel or 0, own.plowLevel or 0, own.weedState or 0, own.stoneLevel or 0)
    end
    add("precision farming %s", tostring(FASPF.isActive()))
    local map = g_currentMission ~= nil and g_currentMission.hud ~= nil and g_currentMission.hud.getIngameMap ~= nil
        and g_currentMission.hud:getIngameMap() or nil
    add("map picture %s, world size %s", tostring(map ~= nil and map.mapOverlay ~= nil and map.mapOverlay.filename),
        tostring(FASMap ~= nil and FASMap.getWorldSize()))
    add("alerts %d, notifications %d, shared records %d", #FASData.getAlerts(), #FASNotify.list, #FASShared.allRecords())
    for _, module in ipairs(FarmAssist.modules) do
        add("module %s: %d tabs", module.id, #module.tabs)
    end
    for _, line in ipairs(lines) do
        FarmAssist.log(line)
    end
    return table.concat(lines, "\n")
end
