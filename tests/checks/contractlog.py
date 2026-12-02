# Checks of the contract log kept on this PC (1.3.4.1, bug: Contracts > Finished and Profit lost every contract the game
# had dropped after a restart): FOContracts' log of finished contracts goes into FOHistory's file, is read back when the
# savegame loads, stays at most FOContracts.MAX_LOG entries and never lists a contract twice. Runs inside
# tests/test_offline.py.

out = lua.eval("""(function()
    local out = {}
    local missions = g_missionManager.missions
    local saved = {}
    for i, m in ipairs(missions) do saved[i] = m end
    local weed = fakeContracts.weed
    local weedState = {status = weed.status, finishState = weed.finishState, completion = weed.completion}
    local function keys(list)
        local seen, dup, n = {}, false, 0
        for _, c in ipairs(list) do
            if seen[c.key] then dup = true end
            seen[c.key] = true
            n = n + 1
        end
        return seen, dup, n
    end
    local function look()
        FOData.invalidate()
        FOContracts.getAll()
        return FOContracts.getFinished()
    end
    local function total()
        local sum = 0
        for _, s in ipairs(FOContracts.getStats()) do sum = sum + s.total end
        return sum
    end
    -- a fresh session: an empty history, then the game's own finished contracts
    FOHistory.load()
    FOContracts.resetLog()
    local before = look()
    out.liveFinished = #before
    -- the running weeding contract ends with success, then the game drops it
    weed.status = MissionStatus.FINISHED
    weed.finishState = MissionFinishState.SUCCESS
    weed.completion = 1
    look()
    local weedKey = "c" .. weed:getUniqueId()
    out.weedKey = weedKey
    local kept = {}
    for _, m in ipairs(missions) do if m ~= weed then table.insert(kept, m) end end
    g_missionManager.missions = kept
    local list = look()
    local seen
    seen, out.dupSession, out.countSession = keys(list)
    out.weedLogged = seen[weedKey] == true and FOContracts.log[weedKey] ~= nil and FOContracts.log[weedKey].recorded == true
    out.weedResult = FOContracts.log[weedKey] ~= nil and FOContracts.log[weedKey].result or "-"
    out.totalSession = total()
    local order = {}
    for i, c in ipairs(list) do order[i] = c.key end
    out.orderSession = table.concat(order, ",")

    -- restart: save and read back
    FOHistory.save()
    FOHistory.load()
    out.logAfterLoad = #FOContracts.logOrder
    list = look()
    seen, out.dupLoad, out.countLoad = keys(list)
    out.weedLoaded = seen[weedKey] == true
    out.weedLoadedResult = FOContracts.log[weedKey] ~= nil and FOContracts.log[weedKey].result or "-"
    out.weedEnded = FOContracts.log[weedKey] ~= nil and FOContracts.log[weedKey].ended ~= nil
    out.totalLoad = total()
    order = {}
    for i, c in ipairs(list) do order[i] = c.key end
    out.orderLoad = table.concat(order, ",")
    -- the game's own finished contracts are read again and matched to their log entries
    local liveKeys = 0
    for _, c in ipairs(list) do if not c.recorded then liveKeys = liveKeys + 1 end end
    out.liveAfterLoad = liveKeys

    -- a client's keys change after a restart: the same finished contract under another key is still one entry
    local harvest
    for _, m in ipairs(kept) do
        if m.type.name == "harvest" and m.status == MissionStatus.FINISHED then harvest = m end
    end
    local harvestId = harvest.uniqueId
    harvest.uniqueId = "moved" .. harvestId
    FOHistory.save()
    FOHistory.load()
    list = look()
    seen, out.dupMoved, out.countMoved = keys(list)
    out.movedAdopted = seen["c" .. harvest.uniqueId] == true and not seen["c" .. harvestId]

    -- a new contract gets the key of a logged one: both stay, the old one under its own key
    FOHistory.save()
    FOHistory.load()
    local newer = setmetatable({}, {__index = weed})
    newer.status = MissionStatus.RUNNING
    newer.finishState = MissionFinishState.NONE
    newer.completion = 0.1
    newer.uniqueId = weed.uniqueId
    table.insert(kept, newer)
    list = look()
    seen, out.dupReuse, out.countReuse = keys(list)
    local active = false
    for _, c in ipairs(FOContracts.getActive()) do if c.key == weedKey then active = true end end
    out.reuseActive = active
    out.reuseOldKept = out.countReuse == out.countMoved and not seen[weedKey]
    harvest.uniqueId = harvestId
    for i = #kept, 1, -1 do if kept[i] == newer then table.remove(kept, i) end end
    FOHistory.save()
    FOHistory.load()
    look()

    -- the cap: far more finished contracts than MAX_LOG; the oldest the game no longer knows go
    local extra = FOContracts.MAX_LOG + 50
    for i = 1, extra do
        FOContracts.endedCount = FOContracts.endedCount + 1
        local key = "cold" .. i
        FOContracts.log[key] = {key = key, typeName = "plow", title = "Plowing", fieldId = 8, fieldName = "8", reward = 1000 + i,
            vehicleCosts = 0, progress = 1, state = "finished", result = "success", farmId = 1, gone = true,
            ended = "x", endedSeq = FOContracts.endedCount}
        table.insert(FOContracts.logOrder, key)
    end
    FOHistory.save()
    local file = files[FOHistory.getPath()]
    local written = 0
    while file[string.format("history.contracts.c(%d)#key", written)] ~= nil do written = written + 1 end
    out.written = written
    FOHistory.load()
    list = look()
    seen, out.dupCap, out.countCap = keys(list)
    out.newestKept = seen["cold" .. extra] == true
    out.oldestDropped = not seen["cold1"]
    local live = 0
    for _, c in ipairs(list) do if not c.recorded then live = live + 1 end end
    out.liveCap = live

    -- back to the fakes as they were
    weed.status, weed.finishState, weed.completion = weedState.status, weedState.finishState, weedState.completion
    g_missionManager.missions = saved
    FOContracts.resetLog()
    FOHistory.save()
    FOData.invalidate()
    return out
end)()""")

check(out.liveFinished == 2, "the fakes have two finished contracts of the farm the game still knows", str(out.liveFinished))
check(out.weedLogged and out.weedResult == "success",
      "CON-066 a finished contract the game dropped stays in Finished, from the log", f"{out.weedLogged} {out.weedResult}")
check(out.countSession == 3 and not out.dupSession, "CON-066 Finished lists the live and the logged contracts once each",
      str(out.countSession))
check(out.logAfterLoad == 3, "CON-065, CORE-215 the finished contracts are written to the history and read back",
      str(out.logAfterLoad))
check(out.weedLoaded and out.weedLoadedResult == "success" and out.weedEnded,
      "CON-065 a contract the game dropped is still in Finished after a restart", f"{out.weedLoaded} {out.weedLoadedResult}")
check(out.countLoad == out.countSession and not out.dupLoad and out.liveAfterLoad == 2,
      "CON-065, CON-066 after a restart the game's own finished contracts are not listed twice",
      f"{out.countLoad} vs {out.countSession}, live {out.liveAfterLoad}")
check(out.orderLoad == out.orderSession, "CON-066 the order in which they ended survives the restart",
      f"{out.orderLoad} vs {out.orderSession}")
check(abs(out.totalLoad - out.totalSession) < 0.01, "CON-065 Profit earns the same after a restart",
      f"{out.totalLoad} vs {out.totalSession}")
check(out.movedAdopted and out.countMoved == out.countLoad and not out.dupMoved,
      "CON-065 a logged contract that comes back under another key stays one entry", f"{out.countMoved}")
check(out.reuseActive and out.reuseOldKept and not out.dupReuse,
      "CON-065 a new contract with a logged contract's key is its own contract; the logged one stays",
      f"active {out.reuseActive}, {out.countReuse} vs {out.countMoved}")
max_log = lua.eval("FOContracts.MAX_LOG")
check(out.written == max_log, "CON-065 the history keeps at most the newest 200 finished contracts",
      f"{out.written} written, max {max_log}")
check(out.countCap == max_log and out.newestKept and out.oldestDropped and out.liveCap == 2 and not out.dupCap,
      "CON-065 over the cap the oldest contracts the game no longer knows are dropped, the game's own stay",
      f"{out.countCap}, newest {out.newestKept}, oldest dropped {out.oldestDropped}, live {out.liveCap}")
