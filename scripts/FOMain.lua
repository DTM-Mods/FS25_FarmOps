-- FOMain: start-up. Loads last (modDesc order), after every module has registered.
--   - the FarmOps key (action FARMOPS_MENU, Alt+C by default) on foot and in vehicles: opens / closes the window
--   - the mod event listener: loadMap / update / draw / deleteMap
--   - savegame: the server writes the shared farm data (FOShared) when the game saves (ItemSystem.save)
--   - console: farmOpsInfo (what FarmOps sees in this savegame, for bug reports)

FOMain = {}
FOMain.ACTION = "FARMOPS_MENU"
FOMain.actionTargets = {}
FOMain.HISTORY_SAVE_INTERVAL = 600000

---------------------------------------------------------------------------------------------------------------------
-- Hotkey
---------------------------------------------------------------------------------------------------------------------

function FOMain.onAction()
    if FOScreen == nil or not FOScreen.toggle() then
        if InfoDialog ~= nil and InfoDialog.show ~= nil then
            InfoDialog.show(FarmOps.text("ui_noScreen"))
        end
    end
end

-- the game calls this for every input context (on foot, in a vehicle)
function FOMain.onRegisterGlobalPlayerActionEvents(inputComponent, contextName)
    local action = InputAction ~= nil and InputAction[FOMain.ACTION] or nil
    if action == nil or g_inputBinding == nil then
        return
    end
    local key = contextName or "default"
    local target = FOMain.actionTargets[key] or {}
    FOMain.actionTargets[key] = target
    local _, eventId = g_inputBinding:registerActionEvent(action, target, FOMain.onAction, false, true, false, true)
    if eventId ~= nil then
        g_inputBinding:setActionEventTextVisibility(eventId, false)
    end
end

if PlayerInputComponent ~= nil and PlayerInputComponent.registerGlobalPlayerActionEvents ~= nil then
    PlayerInputComponent.registerGlobalPlayerActionEvents = Utils.appendedFunction(
        PlayerInputComponent.registerGlobalPlayerActionEvents, FOMain.onRegisterGlobalPlayerActionEvents)
end

---------------------------------------------------------------------------------------------------------------------
-- Listener
---------------------------------------------------------------------------------------------------------------------

FOListener = {}

function FOListener:loadMap(name)
    FOSettings.load()
    FOCrops.reset()
    FOFields.reset()
    FOPF.reset()
    FOData.invalidate()
    FOShared.reset()
    FONotify.reset()
    FOHud.reset()
    if FOPlayers ~= nil and FOPlayers.reset ~= nil then
        FOPlayers.reset()
    end
    if FarmOps.isServer() or not FarmOps.isMultiplayer() then
        FOShared.load()
        FOServerLog.load()
    else
        FOServerLog.reset()
    end
    if g_dedicatedServer == nil then
        FOHistory.load()
        FONotify.load()
    end
    FOMain.historyTimer = FOMain.HISTORY_SAVE_INTERVAL
    FarmOps.isLoaded = true
    if addConsoleCommand ~= nil then
        addConsoleCommand("farmOpsInfo", "FarmOps: what the mod sees in this savegame", "consoleInfo", FOMain)
    end
    FarmOps.log("v%s loaded: %d modules, server %s, multiplayer %s, settings %s", FarmOps.VERSION,
        #FarmOps.modules, tostring(FarmOps.isServer()), tostring(FarmOps.isMultiplayer()), FOSettings.getPath())
end

function FOListener:update(dt)
    if not FarmOps.isLoaded then
        return
    end
    FOSettings.update(dt)
    FOHistory.update(dt)
    FONotify.update(dt)
    FOHud.update(dt)
    FOServerLog.update(dt)
    if FOPlayers ~= nil and FOPlayers.update ~= nil then
        FOPlayers.update(dt)
    end
    -- clients keep their own history; write it now and then (the server also writes it when the game saves)
    FOMain.historyTimer = (FOMain.historyTimer or 0) - dt
    if FOMain.historyTimer <= 0 then
        FOMain.historyTimer = FOMain.HISTORY_SAVE_INTERVAL
        if g_dedicatedServer == nil then
            FOHistory.save()
            FONotify.save()
        end
    end
end

function FOListener:mouseEvent(posX, posY, isDown, isUp, button)
    if FarmOps.isLoaded then
        FOHud.mouseEvent(posX, posY, isDown, isUp, button)
    end
end

function FOListener:draw()
    if FarmOps.isLoaded then
        FOHud.draw()
    end
end

function FOListener:deleteMap()
    if not FarmOps.isLoaded then
        return
    end
    FOSettings.save()
    if g_dedicatedServer == nil then
        FOHistory.save()
        FONotify.save()
    end
    if FOMap ~= nil then
        FOMap.reset()
    end
    FOHud.delete()
    FOData.invalidate()
    FOCrops.reset()
    FOFields.reset()
    if removeConsoleCommand ~= nil then
        removeConsoleCommand("farmOpsInfo")
    end
    FarmOps.isLoaded = false
end

addModEventListener(FOListener)

---------------------------------------------------------------------------------------------------------------------
-- Savegame
---------------------------------------------------------------------------------------------------------------------

if ItemSystem ~= nil and ItemSystem.save ~= nil then
    ItemSystem.save = Utils.prependedFunction(ItemSystem.save, function(...)
        if FarmOps.isLoaded then
            if FarmOps.isServer() or not FarmOps.isMultiplayer() then
                FOShared.save()
                FOServerLog.save()
            end
            if g_dedicatedServer == nil then
                FOHistory.save()
                FONotify.save()
            end
        end
    end)
end

---------------------------------------------------------------------------------------------------------------------
-- Console
---------------------------------------------------------------------------------------------------------------------

function FOMain:consoleInfo()
    local lines = {}
    local function add(fmt, ...)
        table.insert(lines, string.format(fmt, ...))
    end
    add("FarmOps %s  farm %d  server %s  multiplayer %s", FarmOps.VERSION, FarmOps.getFarmId(),
        tostring(FarmOps.isServer()), tostring(FarmOps.isMultiplayer()))
    local fields = FOFields.getAll()
    add("fields %d (own %d, not farmed %d), crops %d, plantable %d", #fields, #FOFields.getOwn(), #FOFields.getOwn(true) - #FOFields.getOwn(), #FOCrops.getAll(),
        #FOCrops.getPlantable())
    local own = FOFields.getOwn()[1]
    if own ~= nil then
        add("first own field %s: %s %s, ground %s, spray %d/%d, lime %d, plow %d, weeds %d, stones %d", own.name,
            own.crop ~= nil and own.crop.name or "-", tostring(own.growthText), tostring(own.groundType), own.spray or 0,
            own.sprayMax or 0, own.limeLevel or 0, own.plowLevel or 0, own.weedState or 0, own.stoneLevel or 0)
    end
    add("precision farming %s", tostring(FOPF.isActive()))
    local map = g_currentMission ~= nil and g_currentMission.hud ~= nil and g_currentMission.hud.getIngameMap ~= nil
        and g_currentMission.hud:getIngameMap() or nil
    add("map picture %s, world size %s", tostring(map ~= nil and map.mapOverlay ~= nil and map.mapOverlay.filename),
        tostring(FOMap ~= nil and FOMap.getWorldSize()))
    add("alerts %d, notifications %d, shared records %d", #FOData.getAlerts(), #FONotify.list, #FOShared.allRecords())
    for _, module in ipairs(FarmOps.modules) do
        add("module %s: %d tabs", module.id, #module.tabs)
    end
    for _, line in ipairs(lines) do
        FarmOps.log(line)
    end
    return table.concat(lines, "\n")
end
