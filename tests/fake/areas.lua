-- Fakes for the Field areas (scripts/data/FOFieldAreas.lua): the farm's merges, excluded areas, an own drawn field and
-- a note, put through FOShared like the window does. This file loads before the scripts, so the entries are added when
-- the mission has finished loading (after the listeners' loadMap, which resets the shared data).
-- fakegame.lua's fields: farm 1 owns fields 1-6, field 7 is farm 2's; each field's outline is a right triangle
-- (x - 50, z - 50), (x + 50, z - 50), (x + 50, z + 50) around its centre.

fakeAreas = {}

local function addAreaEntries()
    if FOShared == nil or FOFieldAreas == nil then
        return
    end
    local A = FOFieldAreas
    -- fields 4 and 5 farmed as one (4 leads)
    fakeAreas.merge = A.addMerge({4, 5})
    -- a barn inside field 3: a 20 x 20 m square (0.04 ha)
    fakeAreas.barn = A.addExclusion(3, {{-130, 60}, {-110, 60}, {-110, 80}, {-130, 80}}, "Barn")
    -- a strip across the southern edge of field 1: 60 x 20 m drawn, 60 x 10 m inside the field (0.06 ha)
    fakeAreas.strip = A.addExclusion(1, {{-480, -360}, {-420, -360}, {-420, -340}, {-480, -340}}, "Hedge strip")
    -- a meadow on field 6's farmland, beside the field (0.405 ha)
    fakeAreas.meadow = A.addOwnField({{240, 70}, {240, 160}, {330, 160}}, "Home meadow")
    -- a note and a label for field 3
    fakeAreas.note = A.setNote(3, {note = "Drain blocked at the north end", label = "Big field", color = "info"})
    -- an exclusion saved while field 7 was still ours (the server's check is skipped: it is old data): not applied
    FOShared.apply({kind = A.KIND_EXCLUDE, op = "put", farmId = 1, gid = "900", d_field = "n:7", d_name = "s:Old barn",
                    d_n = "n:3", d_p1 = "s:400,-340;420,-340;420,-320"})
    FOData.invalidate()
end

local baseFinished = Mission00.loadMission00Finished
Mission00.loadMission00Finished = function(...)
    if baseFinished ~= nil then
        baseFinished(...)
    end
    addAreaEntries()
end
