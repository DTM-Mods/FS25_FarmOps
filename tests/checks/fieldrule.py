# One rule for "has a crop this year" (FLD-016): a harvested or withered field is free this year and takes this year's
# planned crop; every screen agrees (1.3.4.1, the screens disagreed before). Runs inside tests/test_offline.py.

out = lua.eval("""(function()
    local now = FarmOps.now()
    local out = {}
    -- two own fields with a crop: one withered, one harvested (the readers' cache is changed in place, then rebuilt)
    local fields = {}
    for _, info in ipairs(FOFields.getOwn()) do
        if info.crop ~= nil and #fields < 2 then table.insert(fields, info) end
    end
    if #fields < 2 then return {skip = true} end
    local saved = {}
    for farmId, f in pairs(FOShared.plans) do
        saved[farmId] = {}
        for id, years in pairs(f) do saved[farmId][id] = {}; for y, c in pairs(years) do saved[farmId][id][y] = c end end
    end
    -- this year's plan for both: a crop that differs from next year's (a plan change reloads the field cache, so the
    -- fields are marked withered / harvested afterwards, on the reloaded entries)
    local list = FOCrops.getPlantable()
    local thisCrop, nextCrop = list[1], list[2]
    local ids = {fields[1].id, fields[2].id}
    for _, id in ipairs(ids) do
        FOShared.request({kind = "plan", fieldId = id, year = now.year, crop = thisCrop.name})
        FOShared.request({kind = "plan", fieldId = id, year = now.year + 1, crop = nextCrop.name})
    end
    fields = {FOFields.byId(ids[1]), FOFields.byId(ids[2])}
    local kinds = {fields[1].growthKind, fields[2].growthKind}
    fields[1].growthKind, fields[2].growthKind = "withered", "harvested"
    out.free = 0
    for _, info in ipairs(fields) do
        if not FOFields.growsNow(info) and FOFields.nextCropYear(info) == now.year then out.free = out.free + 1 end
    end
    -- Calendar > My fields: planned next = this year's crop
    FOScreen.open("calendar", "fields")
    out.calNext = 0
    for _, row in ipairs(FOScreen.instance.view.rows) do
        for _, info in ipairs(fields) do
            if row.key == info.id and type(row.cells.next) == "table" and row.cells.next.text == thisCrop.title then
                out.calNext = out.calNext + 1
            end
        end
    end
    -- Crop plan > Rotation: next = this year's plan
    FOScreen.open("plan", "rotation")
    out.rotNext, out.rotRows = 0, 0
    for _, row in ipairs(FOScreen.instance.view.rows) do
        for _, info in ipairs(fields) do
            if row.key == info.id then
                out.rotRows = out.rotRows + 1
                -- the sequence ends: ... » this year's plan » next year's plan
                local seq = type(row.cells.sequence) == "table" and row.cells.sequence.text or row.cells.sequence
                if type(seq) == "string" and string.find(seq, thisCrop.title .. "  »  " .. nextCrop.title, 1, true) then
                    out.rotNext = out.rotNext + 1
                end
            end
        end
    end
    -- Field work > Inputs / treatments: the next sowing is this year's crop
    out.treat = 0
    for _, info in ipairs(fields) do
        local c = FOTreatments.nextSowing(info)
        if c ~= nil and (c == thisCrop or c.name == thisCrop.name or c == thisCrop.name) then out.treat = out.treat + 1 end
    end
    -- the 5-year plan does not show a withered or harvested crop as growing in the current year
    FOScreen.open("plan", "plan")
    FOScreen.instance.ctx.state.yearIndex = 1
    FOScreen.instance:rebuild(false)
    out.planY1 = 0
    for _, row in ipairs(FOScreen.instance.view.rows) do
        for _, info in ipairs(fields) do
            if row.key == info.id and row.cells.y1 ~= nil and row.cells.y1.text == thisCrop.title then out.planY1 = out.planY1 + 1 end
        end
    end
    fields[1].growthKind, fields[2].growthKind = kinds[1], kinds[2]
    FOShared.plans = saved
    FOData.invalidate()
    return out
end)()""")
if not out.skip:
    check(out.free == 2, "FLD-016 a withered and a harvested field are free this year and take this year's plan", str(out.free))
    check(out.calNext == 2, "CAL-027 My fields: planned next of a withered or harvested field is this year's plan", str(out.calNext))
    check(out.rotNext == out.rotRows and out.rotRows == 2, "PLAN-046 Rotation: next of a withered or harvested field is this year's plan",
          f"{out.rotNext}/{out.rotRows}")
    check(out.treat == 2, "FLD-016 Field work: the next sowing of a withered or harvested field is this year's plan", str(out.treat))
    check(out.planY1 == 2, "PLAN-023, FLD-016 the 5-year plan shows this year's plan, not the withered or harvested crop", str(out.planY1))
