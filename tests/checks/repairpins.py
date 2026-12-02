# Checks of two 1.3.4.1 fixes: Machines > Service "Repair all" offers only what it will repair (machines away from a
# workshop left out of the button's total), and Map > Pins refuses a 41st pin before sending instead of saying
# "Pin added". Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

rep = lua.eval("""(function()
    local T, F = FarmOps.text, FarmOps
    local out = {}
    local deere = fakeMachines.deere
    local function serviceView()
        FOData.invalidate()
        FOScreen.open("machines", "service")
        return FOScreen.instance
    end
    local function sums()
        local all, ok, n = 0, 0, 0
        for _, e in ipairs(FOFleet.getAll()) do
            local p = e.vehicle.getRepairPrice ~= nil and e.vehicle:getRepairPrice() or 0
            if p >= 1 then
                all = all + p
                if FOFleet.canService(e.vehicle) then ok = ok + p; n = n + 1 end
            end
        end
        return all, ok, n
    end
    FarmOps.settings.serviceAnywhere = false

    -- only the machine at the workshop counts
    local s = serviceView()
    local all, ok, n = sums()
    out.all, out.ok, out.n = all, ok, n
    out.text = s.view.tabAction and s.view.tabAction.text or ""
    out.want = T("mach_repairAll", F.formatMoney(ok))
    local confirmFn, toastFn = s.ctx.confirm, s.ctx.toast
    local sentBefore = #sentToServer
    s.ctx.confirm = function(text, yes) out.confirm = text; yes() end
    s.ctx.toast = function(text) out.toast = text end
    s.view.tabAction.run(s.ctx)
    out.wantConfirm = T("mach_confirmRepairAll", n, F.formatMoney(ok))
    out.sent = #sentToServer - sentBefore
    while #sentToServer > sentBefore do table.remove(sentToServer) end

    -- the machine leaves the workshop after the tab was drawn: Repair all says how many are away
    deere.rootNode.x = 999
    FOData.invalidate()
    out.awayToast = ""
    s.ctx.toast = function(text) out.awayToast = text end
    s.view.tabAction.run(s.ctx)
    local away = 0
    for _, e in ipairs(FOFleet.getAll()) do
        if (e.vehicle.getRepairPrice ~= nil and e.vehicle:getRepairPrice() or 0) >= 1 then away = away + 1 end
    end
    out.wantAway = T("mach_noneAtWorkshop", away)
    s.ctx.confirm, s.ctx.toast = confirmFn, toastFn

    -- nothing at a workshop: no button
    s = serviceView()
    out.noButton = s.view.tabAction == nil
    deere.rootNode.x = 20

    -- repair from anywhere: every damaged machine
    FarmOps.settings.serviceAnywhere = true
    s = serviceView()
    out.anyText = s.view.tabAction and s.view.tabAction.text or ""
    out.anyWant = T("mach_repairAll", F.formatMoney(all))
    FarmOps.settings.serviceAnywhere = false
    FOData.invalidate()
    return out
end)()""")
check(rep.n >= 1 and rep.ok < rep.all, "the fakes have damaged machines both at and away from a workshop",
      f"{rep.n} {rep.ok} {rep.all}")
check(rep.text == rep.want, "MACH-078 the Repair all button's total leaves out machines away from a workshop",
      f"{rep.text} vs {rep.want}")
check(rep.confirm == rep.wantConfirm, "MACH-078 Repair all asks with the same number and total as the button",
      f"{rep.confirm} vs {rep.wantConfirm}")
check(rep.sent == rep.n, "MACH-078 Repair all sends one repair per serviceable machine", f"{rep.sent} vs {rep.n}")
check(rep.awayToast == rep.wantAway, "MACH-078 none serviceable any more: Repair all says how many are away",
      f"{rep.awayToast} vs {rep.wantAway}")
check(rep.noButton, "MACH-078 no Repair all button while no damaged machine may be serviced")
check(rep.anyText == rep.anyWant, "MACH-078, MACH-071 repair from anywhere: the button counts every damaged machine",
      f"{rep.anyText} vs {rep.anyWant}")

pins = lua.eval("""(function()
    local T = FarmOps.text
    local farmId = FarmOps.getFarmId()
    local saved = FOShared.pins[farmId]
    local out = {}
    local function fill(n)
        local list = {}
        for i = 1, n do list[i] = {id = 9000 + i, x = i, z = i, text = "P" .. i, color = "info"} end
        FOShared.pins[farmId] = list
    end
    local function pinsView()
        FOData.invalidate()
        FOScreen.open("map", "pins")
        local s = FOScreen.instance
        s.ctx.toast = function(text) out.toast = text end
        s.ctx.askText = function(_, _, fn) out.asked = true; out.fn = fn end
        return s
    end
    local sentBefore = #sentToServer

    -- full: refused before the name is asked, nothing sent
    fill(FOShared.MAX_PINS)
    local s = pinsView()
    out.toast, out.asked = "", false
    s.view.tabAction.run(s.ctx)
    out.fullToast, out.fullAsked = out.toast, out.asked
    out.fullCount = #FOShared.getPins()

    -- full while the name was asked
    fill(FOShared.MAX_PINS - 1)
    s = pinsView()
    out.toast, out.asked, out.fn = "", false, nil
    s.view.tabAction.run(s.ctx)
    out.lateAsked = out.asked
    table.insert(FOShared.pins[farmId], {id = 9999, x = 0, z = 0, text = "late", color = "info"})
    if out.fn ~= nil then out.fn("too many") end
    out.lateToast = out.toast
    out.lateCount = #FOShared.getPins()

    -- room: added
    fill(0)
    s = pinsView()
    out.toast, out.fn = "", nil
    s.view.tabAction.run(s.ctx)
    if out.fn ~= nil then out.fn("new pin") end
    out.addToast = out.toast
    out.addCount = #FOShared.getPins()

    -- the request is refused: no "Pin added"
    fill(0)
    s = pinsView()
    out.toast, out.fn = "", nil
    local requestFn = FOShared.request
    FOShared.request = function() return false end
    s.view.tabAction.run(s.ctx)
    if out.fn ~= nil then out.fn("refused") end
    FOShared.request = requestFn
    out.refusedToast = out.toast

    out.sent = #sentToServer - sentBefore
    while #sentToServer > sentBefore do table.remove(sentToServer) end
    out.fn = nil
    FOShared.pins[farmId] = saved
    FOData.invalidate()
    return out
end)()""")
full_text = lua.eval('FarmOps.text("map_pinsFull", FOShared.MAX_PINS)')
check(lua.eval("FOShared.MAX_PINS") == 40, "MAP-166 a farm has at most 40 pins")
check(pins.fullToast == full_text and not pins.fullAsked and pins.fullCount == 40,
      "MAP-166 on a full farm Add pin says so before asking for a name and adds nothing",
      f"{pins.fullToast} asked={pins.fullAsked} {pins.fullCount}")
check(pins.lateAsked and pins.lateToast == full_text and pins.lateCount == 40,
      "MAP-166 a farm that filled up while the name was asked: refused before sending",
      f"{pins.lateToast} {pins.lateCount}")
check(pins.addToast == lua.eval('FarmOps.text("map_pinAdded")') and pins.addCount == 1,
      "MAP-161 with room Add pin adds the pin and says Pin added", f"{pins.addToast} {pins.addCount}")
check(pins.refusedToast == lua.eval('FarmOps.text("ui_notAllowed")'),
      "MAP-161 a refused request says only the farm's players can change it, not Pin added", pins.refusedToast)
check(pins.sent == 0, "MAP-166 single player: nothing goes to the server", str(pins.sent))
