# Spec checks of docs/specs/animals.md (ANIM): the Animals module's tabs, cards, filters, alerts and the feed demand.
# Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT). Every block changes the fake
# animals (tests/fake/animals.lua) only for its own checks and puts them back (SpecAnim.restore).

lua.execute(r"""
SpecAnim = {}
local S = SpecAnim
S.T = function(key, ...) return FarmOps.text(key, ...) end
S.ft = function(name) return g_fillTypeManager:getFillTypeIndexByName(name) end
S.undo = {}

-- a tab's ctx that records what the view asks for
function S.ctx(state)
    local c = {state = state or {}, now = FarmOps.now(), farmId = FarmOps.getFarmId(), opened = {}, toasts = {}}
    c.open = function(m, t, k) table.insert(c.opened, {m, t, k}) end
    c.toast = function(text, color) table.insert(c.toasts, {text, color}) end
    c.confirm = function(text, fn) c.confirmed = text; fn() end
    c.askText = function(prompt, default, fn) c.asked = {prompt, default}; fn(c.answer) end
    c.refresh = function() end
    return c
end

-- builds a tab of the module directly (no window): view, ctx
function S.build(tabId, state)
    FOData.invalidate()
    for _, tab in ipairs(FarmOps.getModule("animals").tabs) do
        if tab.id == tabId then
            local c = S.ctx(state)
            return tab.build(c), c
        end
    end
end

function S.rows(view)
    local byKey, n = {}, 0
    for _, row in ipairs(view.rows or {}) do
        byKey[row.key] = row
        n = n + 1
    end
    return byKey, n
end

function S.text(v)
    if type(v) == "table" then return v.text end
    return v
end

function S.line(detail, label)
    for _, line in ipairs(detail.lines or {}) do
        if line.label == label then return line end
    end
    return nil
end

function S.p(name)
    for _, p in ipairs(g_currentMission.placeableSystem.placeables) do
        if p.nameCustom == name and p.spec_husbandryAnimals ~= nil then return p end
    end
end

function S.key(name) return S.p(name).uniqueId end

-- changes that the next restore() puts back
function S.set(t, k, v)
    local old = t[k]
    table.insert(S.undo, function() t[k] = old end)
    t[k] = v
end
function S.later(fn) table.insert(S.undo, fn) end
function S.restore()
    for i = #S.undo, 1, -1 do S.undo[i]() end
    S.undo = {}
    FOData.invalidate()
end
function S.addCluster(name, c)
    local p = S.p(name)
    table.insert(p.clusters, c)
    S.later(function()
        for i, x in ipairs(p.clusters) do
            if x == c then table.remove(p.clusters, i) break end
        end
    end)
    return p.uniqueId .. "/" .. tostring(c.id)
end

-- farm 1's husbandries (the fake's own objects)
function S.own()
    local list = {}
    for _, p in ipairs(g_currentMission.placeableSystem.placeables) do
        if p.spec_husbandryAnimals ~= nil and p.ownerFarmId == 1 then table.insert(list, p) end
    end
    return list
end
function S.perDay(lph) return lph * g_currentMission.environment.timeAdjustment * 24 end
function S.days() return g_currentMission.environment.daysPerPeriod end
function S.near(a, b, eps) return a ~= nil and b ~= nil and math.abs(a - b) <= (eps or 1e-6) end
""")


def spec_anim(body):
    res = lua.eval("(function()\nlocal S = SpecAnim\nlocal T = S.T\nlocal R = {}\n"
                   "local function ok(msg, cond, detail) R[#R + 1] = {msg, cond and true or false, tostring(detail)} end\n"
                   + body + "\nS.restore()\nreturn R\nend)()")
    for i in range(len(res)):
        r = res[i + 1]
        check(r[2], r[1], r[3])


# ---------------------------------------------------------------------------------------------------------------------
# Module
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local names = {}
for _, b in ipairs(FOAnimals.getBarns()) do names[#names + 1] = b.name end
table.sort(names)
ok("ANIM-003 only the own farm's animal buildings are read",
   table.concat(names, ",") == "Chicken Coop,Cow Barn,Pig Barn,Sheep Pasture", table.concat(names, ","))
local view = S.build("barns")
local rows, n = S.rows(view)
local neighbor
for _, p in ipairs(g_currentMission.placeableSystem.placeables) do
    if p.nameCustom == "Neighbour Barn" then neighbor = p.uniqueId end
end
ok("ANIM-003 the Barns tab has no row of another farm's building", n == 4 and rows[neighbor] == nil, n)
local alien = false
for _, a in ipairs(FOData.getAlerts()) do
    if a.category == "animals" and string.find(a.key, neighbor, 1, true) then alien = true end
end
ok("ANIM-003 another farm's empty trough raises no alert", not alien)
""")

spec_anim(r"""
-- food, water and straw days: what is there / (liters per hour x time factor x 24); per month = per day x days per month
local bad = {}
for _, p in ipairs(S.own()) do
    local barn = FOAnimals.getBarn(p.uniqueId)
    local perDay = S.perDay(p.spec_husbandryFood.litersPerHour)
    if not (S.near(barn.food.perDay, perDay) and S.near(barn.food.days, p:getTotalFood() / perDay)
            and S.near(barn.food.perMonth, perDay * S.days())) then
        bad[#bad + 1] = p.nameCustom .. " food"
    end
    local w = p.spec_husbandryWater
    if w ~= nil then
        local wd = S.perDay(w.litersPerHour)
        local wantDays = not w.automaticWaterSupply and wd > 0 and p:getHusbandryFillLevel(w.fillType) / wd or nil
        if not (S.near(barn.water.perDay, wd) and S.near(barn.water.perMonth, wd * S.days())
                and (wantDays == nil and barn.water.days == nil or S.near(barn.water.days, wantDays))) then
            bad[#bad + 1] = p.nameCustom .. " water"
        end
    end
    local st = p.spec_husbandryStraw
    if st ~= nil then
        local sd = S.perDay(st.inputLitersPerHour)
        if not (S.near(barn.straw.perDay, sd) and S.near(barn.straw.days, p:getHusbandryFillLevel(st.inputFillType) / sd)) then
            bad[#bad + 1] = p.nameCustom .. " straw"
        end
    end
end
ok("ANIM-004 days = stock / (liters per hour x time factor x 24), per month = per day x days per month", #bad == 0,
   table.concat(bad, ", "))
""")

spec_anim(r"""
ok("ANIM-005 under half a day is red", FOAnimals.daysColor(0.49) == "bad", FOAnimals.daysColor(0.49))
ok("ANIM-005 half a day up to 2 days is orange", FOAnimals.daysColor(0.5) == "warn" and FOAnimals.daysColor(1.99) == "warn")
ok("ANIM-005 2 days and more is green", FOAnimals.daysColor(2) == "good" and FOAnimals.daysColor(40) == "good")
ok("ANIM-005 a stock nothing uses is gray and says not in use",
   FOAnimals.daysColor(nil) == "faint" and FOAnimals.daysText(nil) == T("anim_notUsed"))
-- the food cell of every barn uses the same colors
local view = S.build("barns")
local bad = {}
for _, row in ipairs(view.rows) do
    local days = FOAnimals.getBarn(row.key).food.days
    local want = days < 0.5 and "bad" or (days < 2 and "warn" or "good")
    if row.cells.food.color ~= want then bad[#bad + 1] = row.cells.name end
end
-- a barn with 1 day of food is orange in the list
local cow = S.p("Cow Barn")
local perDay = S.perDay(cow.spec_husbandryFood.litersPerHour)
for ft in pairs(cow.spec_husbandryFood.fillLevels) do S.set(cow.spec_husbandryFood.fillLevels, ft, 0) end
cow.spec_husbandryFood.fillLevels[S.ft("FORAGE")] = perDay
view = S.build("barns")
local rows = S.rows(view)
ok("ANIM-005 the Barns list colors food days the same way", #bad == 0 and rows[cow.uniqueId].cells.food.color == "warn",
   table.concat(bad, ",") .. " " .. tostring(rows[cow.uniqueId].cells.food.color))
""")

spec_anim(r"""
for _, p in ipairs(S.own()) do S.set(p, "ownerFarmId", 9) end
local bad = {}
for _, tab in ipairs({"barns", "herds", "feed", "products", "breeding", "productivity", "planner"}) do
    local view = S.build(tab)
    local s = view.summary
    if s == nil or s.sub ~= T("anim_noBarnsTitle") or s.notes ~= T("anim_noBarns") or #view.rows > 0 then
        bad[#bad + 1] = tab
    end
end
ok("ANIM-006 without an animal building every tab but History shows the no-buildings card", #bad == 0, table.concat(bad, ","))
""")

# ---------------------------------------------------------------------------------------------------------------------
# Barns
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local view = S.build("barns")
local keys = {}
for _, c in ipairs(view.columns) do keys[#keys + 1] = c.key end
local rows, n = S.rows(view)
local cow = rows[S.key("Cow Barn")]
ok("ANIM-010 Barns: name, type, animals of places, food, water, straw, health, productivity",
   table.concat(keys, ",") == "name,type,animals,food,water,straw,health,prod" and n == 4, table.concat(keys, ","))
ok("ANIM-010 the animals bar is animals / places", cow.cells.animals.text == "63/80" and S.near(cow.cells.animals.value, 63 / 80)
   and cow.cells.type == T("anim_type_cow") and cow.cells.name == "Cow Barn", cow.cells.animals.text)
ok("ANIM-011 automatic water shows Automatic", S.text(rows[S.key("Sheep Pasture")].cells.water) == T("anim_auto"))
local pigWater = rows[S.key("Pig Barn")].cells.water
ok("ANIM-011 an empty water tank shows a red Empty", pigWater.text == T("anim_empty") and pigWater.color == "bad", pigWater.text)
local pigStraw = rows[S.key("Pig Barn")].cells.straw
ok("ANIM-012 needed straw with none left is an orange Empty", pigStraw.text == T("anim_empty") and pigStraw.color == "warn")
-- a building with straw its animals don't need (chickens use no straw)
local coop = S.p("Chicken Coop")
S.set(coop, "spec_husbandryStraw", {inputFillType = S.ft("STRAW"), outputFillType = S.ft("MANURE"), inputLitersPerHour = 0,
    outputLitersPerHour = 0, isManureActive = false})
S.set(coop.store, S.ft("STRAW"), {level = 500, capacity = 1000})
rows = S.rows(S.build("barns"))
local straw = rows[coop.uniqueId].cells.straw
ok("ANIM-012 straw a building doesn't need is gray", straw.color == "faint" and straw.text == FarmOps.formatVolumeShort(500),
   tostring(straw.text) .. " " .. tostring(straw.color))
""")

spec_anim(r"""
local view = S.build("barns")
local animals, places, healthSum, prodSum, prodN, lowDays, lowName = 0, 0, 0, 0, 0, nil, nil
for _, p in ipairs(S.own()) do
    animals = animals + p:getNumOfAnimals()
    places = places + p:getMaxNumOfAnimals()
    for _, c in ipairs(p.clusters) do healthSum = healthSum + c.health / 100 * c.numAnimals end
    local typeName = p.spec_husbandryAnimals.animalType.name
    if typeName ~= "PIG" and typeName ~= "HORSE" then
        local prod = p:getGlobalProductionFactor() * p:getProductionFactor()
        prodSum = prodSum + prod * p:getNumOfAnimals()
        prodN = prodN + p:getNumOfAnimals()
    end
    local days = p:getTotalFood() / S.perDay(p.spec_husbandryFood.litersPerHour)
    if lowDays == nil or days < lowDays then lowDays, lowName = days, p.nameCustom end
end
local k = view.kpis
ok("ANIM-013 the animals tile: animals against places and buildings", k[1].value == FarmOps.formatNumber(animals)
   and k[1].sub == T("anim_kpiAnimalsSub", places, 4), k[1].value .. " / " .. k[1].sub)
ok("ANIM-013 the food tile names the building whose food runs out first",
   k[2].sub == lowName and k[2].value == FOAnimals.daysText(lowDays), tostring(k[2].sub))
ok("ANIM-013 average health weighted by head count", k[3].value == FarmOps.formatPercent(healthSum / animals), k[3].value)
ok("ANIM-013 average productivity weighted by head count (buildings that show one)",
   k[4].value == FarmOps.formatPercent(prodSum / prodN), k[4].value)
-- needs attention: food under 2 days, water empty, straw empty, a group under half health or a store above 90 %
local want = 0
for _, p in ipairs(S.own()) do
    local need = p:getTotalFood() / S.perDay(p.spec_husbandryFood.litersPerHour) < 2
    local w = p.spec_husbandryWater
    if w ~= nil and not w.automaticWaterSupply and p:getHusbandryFillLevel(w.fillType) < 1 then need = true end
    if p.spec_husbandryStraw ~= nil and p:getHusbandryFillLevel(S.ft("STRAW")) < 1 then need = true end
    for _, c in ipairs(p.clusters) do if c.health < 50 then need = true end end
    for ft, s in pairs(p.store) do if s.capacity > 0 and s.level / s.capacity > 0.9 then need = true end end
    for ft, cap in pairs(p.spec_husbandryPallets ~= nil and p.spec_husbandryPallets.capacities or {}) do
        if cap > 0 and p.spec_husbandryPallets.fillLevels[ft] / cap > 0.9 then need = true end
    end
    if need then want = want + 1 end
end
ok("ANIM-013 the attention tile counts the buildings that need attention", k[5].value == tostring(want), k[5].value .. " vs " .. want)
""")

spec_anim(r"""
-- the coop full of hens that could breed: only an info note (no room), no warning
local coop = S.p("Chicken Coop")
S.set(coop.spec_husbandryAnimals, "maxNumAnimals", 200)
local barn = FOAnimals.getBarn(coop.uniqueId)
local info = false
for _, i in ipairs(barn.issues) do if i.kind == "noRoom" and i.severity == FOData.SEVERITY_INFO then info = true end end
local view, c = S.build("barns", {filter = 2})
local rows = S.rows(view)
ok("ANIM-014 needs attention = a warning or critical problem: cow (sick group), pig (water), sheep (wool full)",
   rows[S.key("Cow Barn")] ~= nil and rows[S.key("Pig Barn")] ~= nil and rows[S.key("Sheep Pasture")] ~= nil, #view.rows)
ok("ANIM-014 a building with only an info note does not need attention", info and rows[coop.uniqueId] == nil)
S.restore()
local state = {}
view, c = S.build("barns", state)
local n1 = #view.rows
view.tabAction.run(c)
local f2 = state.filter
view = S.build("barns", state)
local n2 = #view.rows
view.tabAction.run(c)
ok("ANIM-015 Extra 2 switches Barns between All and Needs attention", n1 == 4 and f2 == 2 and n2 == 3 and state.filter == 1,
   n1 .. "/" .. n2 .. "/" .. tostring(state.filter))
ok("ANIM-015 the button names the filter", S.build("barns", {filter = 2}).tabAction.text == T("ui_filter", T("anim_filter_attention")))
""")

spec_anim(r"""
local cowKey = S.key("Cow Barn")
local cow = FOAnimals.getBarn(cowKey)
local d = FOAnimals.detail(cow)
ok("ANIM-016 the card lists animals of places", S.line(d, T("anim_animals")) ~= nil and S.line(d, T("anim_animals")).value == "63 / 80")
ok("ANIM-016 the card lists health and food left", S.line(d, T("anim_health")) ~= nil
   and S.line(d, T("anim_foodLeft")).value == FOAnimals.daysText(cow.food.days))
local missing = {}
for _, info in ipairs(S.p("Cow Barn"):getConditionInfos()) do
    if S.line(d, info.title) == nil then missing[#missing + 1] = info.title end
end
ok("ANIM-016 every condition of the game's animal screen is listed", #missing == 0, table.concat(missing, ","))
local groupsOk = S.line(d, T("anim_foodGroups")) ~= nil and S.line(d, "Total mixed ration") ~= nil and S.line(d, "Hay and silage") ~= nil
   and S.line(d, "Grass") ~= nil
ok("ANIM-016 the food groups with their level", groupsOk and S.line(d, "Hay and silage").value == FarmOps.formatVolumeShort(2700))
local notes = {}
for _, i in ipairs(cow.issues) do notes[#notes + 1] = "- " .. i.text end
ok("ANIM-016 the notes say what needs doing", d.notes == table.concat(notes, "\n") and #notes > 0, d.notes)
ok("ANIM-016 all fine when nothing needs doing", FOAnimals.detail(FOAnimals.getBarn(S.key("Chicken Coop"))).notes == T("anim_allFine"))
ok("ANIM-016 the badge: Attention / Critical / Fine",
   d.badge.text == T("anim_badgeAttention") and FOAnimals.detail(FOAnimals.getBarn(S.key("Pig Barn"))).badge.text == T("anim_badgeCritical")
   and FOAnimals.detail(FOAnimals.getBarn(S.key("Chicken Coop"))).badge.text == T("anim_badgeFine"))
-- at most 5 notes
local many = {}
for i = 1, 7 do many[i] = {severity = 2, text = "note " .. i} end
cow.issues = many
local capped = FOAnimals.detail(cow).notes
local count = select(2, string.gsub(capped, "%- note", ""))
ok("ANIM-016 up to 5 notes", count == 5, count)
FOData.invalidate()
cow = FOAnimals.getBarn(cowKey)
d = FOAnimals.detail(cow)
local c = S.ctx()
for _, a in ipairs(d.actions) do a.run(nil, c) end
local o = c.opened
ok("ANIM-017 the card opens Feed at the building, Herds at its first group, Products at its first product",
   #o == 3 and o[1][2] == "feed" and o[1][3] == cowKey and o[2][2] == "herds" and o[2][3] == cow.herds[1].key
   and o[3][2] == "products" and o[3][3] == cow.products[1].key and o[1][1] == "animals", #o)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Herds
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cowP = S.p("Cow Barn")
local first = cowP.clusters[1]
S.set(first, "getName", function() return "Bella" end)
local horse = S.addCluster("Sheep Pasture", {id = 901, subTypeIndex = 5, numAnimals = 1, age = 60, health = 90, reproduction = 0,
    getRidingFactor = function() return 0.7 end, getDirtFactor = function() return 0.2 end})
local ready = S.addCluster("Sheep Pasture", {id = 902, subTypeIndex = 1, numAnimals = 2, age = 30, health = 90, reproduction = 10,
    getCanReproduce = function() return false end})
local youngSick = S.addCluster("Sheep Pasture", {id = 903, subTypeIndex = 1, numAnimals = 2, age = 5, health = 20, reproduction = 0})
local h50 = S.addCluster("Sheep Pasture", {id = 904, subTypeIndex = 3, numAnimals = 1, age = 24, health = 50, reproduction = 0})
local h49 = S.addCluster("Sheep Pasture", {id = 905, subTypeIndex = 3, numAnimals = 1, age = 24, health = 49, reproduction = 0})
local view = S.build("herds")
local keys = {}
for _, col in ipairs(view.columns) do keys[#keys + 1] = col.key .. (col.kind and (":" .. col.kind) or "") end
local rows, n = S.rows(view)
local clusters = 0
for _, p in ipairs(S.own()) do clusters = clusters + #p.clusters end
ok("ANIM-030 Herds: one row per group with building, animal, age, count, health bar, reproduction bar, status",
   table.concat(keys, ",") == "barn,animal,age,count,health:bar,repro:bar,status" and n == clusters, table.concat(keys, ",") .. " " .. n)
local bella = rows[cowP.uniqueId .. "/" .. first.id]
ok("ANIM-030 a group with a name shows the name and the kind", bella.cells.animal == "Bella (Holstein)"
   and bella.cells.count == "45" and bella.cells.age == FOAnimals.ageText(40) and bella.cells.barn == "Cow Barn", bella.cells.animal)
local function status(key) return S.text(rows[key].cells.status) end
local pig = S.p("Pig Barn")
ok("ANIM-031 a kind that doesn't breed: no young", status(horse) == T("anim_statusNoBreeding"))
ok("ANIM-031 too young", status(cowP.uniqueId .. "/" .. cowP.clusters[2].id) == T("anim_statusYoung"))
ok("ANIM-031 too young comes before health too low", status(youngSick) == T("anim_statusYoung"))
ok("ANIM-031 health too low", status(cowP.uniqueId .. "/" .. cowP.clusters[3].id) == T("anim_statusHealthLow"))
ok("ANIM-031 young in N months (progress 60 % of 10 months: 4)",
   status(cowP.uniqueId .. "/" .. first.id) == T("anim_statusYoungIn", T("ui_inMonths", 4)), status(cowP.uniqueId .. "/" .. first.id))
ok("ANIM-031 young next month (progress 80 % of 4 months)",
   status(pig.uniqueId .. "/" .. pig.clusters[1].id) == T("anim_statusYoungIn", T("ui_nextMonth")))
ok("ANIM-031 else ready", status(ready) == T("anim_statusReady"), status(ready))
local lowView = S.build("herds", {filter = 2})
local low = S.rows(lowView)
ok("ANIM-032 a group below 50 % health counts as low health", low[h49] ~= nil and low[youngSick] ~= nil
   and low[cowP.uniqueId .. "/" .. cowP.clusters[3].id] ~= nil)
ok("ANIM-032 a group at 50 % is not low", low[h50] == nil and #lowView.rows == 3, #lowView.rows)
-- the card
local herd = FOAnimals.getHerd(cowP.uniqueId .. "/" .. first.id)
local d = view.detail({key = herd.key})
local labels = {"anim_building", "anim_animals", "anim_age", "anim_health", "anim_reproduction", "anim_nextYoung", "anim_value",
                "anim_foodPerDay", "anim_waterPerDay", "anim_strawPerDay"}
local miss = {}
for _, l in ipairs(labels) do if S.line(d, T(l)) == nil then miss[#miss + 1] = l end end
local price = first:getSellPrice()
local value = S.line(d, T("anim_value"))
ok("ANIM-035 the herd card shows building, count, age, health, reproduction, next young, value, food / water / straw per day",
   #miss == 0, table.concat(miss, ","))
ok("ANIM-035 the value and the value per animal", value ~= nil and value.value == FarmOps.formatMoney(price * 45) .. "  ("
   .. T("anim_perAnimal", FarmOps.formatMoney(price)) .. ")", value and value.value)
ok("ANIM-035 the products per day", S.line(d, T("anim_givesPerDay", "Milk")) ~= nil)
local c = S.ctx()
for _, a in ipairs(d.actions) do a.run(nil, c) end
ok("ANIM-035 buttons Building, Feed and Breeding for a breeding kind", #c.opened == 3 and c.opened[1][2] == "barns"
   and c.opened[2][2] == "feed" and c.opened[3][2] == "breeding" and c.opened[3][3] == herd.key, #c.opened)
local hd = view.detail({key = horse})
ok("ANIM-035 riding and cleanliness for horses", S.line(hd, T("anim_riding")) ~= nil and S.line(hd, T("anim_riding")).value == "70 %"
   and S.line(hd, T("anim_clean")) ~= nil and S.line(hd, T("anim_clean")).value == "80 %")
ok("ANIM-035 no Breeding button for a kind that doesn't breed", #hd.actions == 2, #hd.actions)
""")

spec_anim(r"""
-- the tiles, from the fake's own groups
local groups, animals, healthSum, low, expecting, young, value = 0, 0, 0, 0, 0, 0, 0
local sys = g_currentMission.animalSystem
for _, p in ipairs(S.own()) do
    for _, c in ipairs(p.clusters) do
        local st = sys:getSubTypeByIndex(c.subTypeIndex)
        groups = groups + 1
        animals = animals + c.numAnimals
        healthSum = healthSum + c.health / 100 * c.numAnimals
        if c.health < 50 then low = low + 1 end
        if st.supportsReproduction and c:getCanReproduce() and c.reproduction > 0 then expecting = expecting + c.numAnimals end
        if st.supportsReproduction and c.age < st.reproductionMinAgeMonth then young = young + c.numAnimals end
        value = value + c:getSellPrice() * c.numAnimals
    end
end
local k = S.build("herds").kpis
ok("ANIM-033 groups and animals", k[1].value == tostring(groups) and k[1].sub == T("anim_kpiGroupsSub", animals), k[1].value)
ok("ANIM-033 average health", k[2].value == FarmOps.formatPercent(healthSum / animals), k[2].value)
ok("ANIM-033 groups below 50 %", k[3].value == tostring(low), k[3].value)
ok("ANIM-033 animals expecting young and those still too young", k[4].value == FarmOps.formatNumber(expecting)
   and k[4].sub == T("anim_kpiExpectingSub", young), k[4].value .. " " .. k[4].sub)
ok("ANIM-033 the herds' value at the game's sell price", k[5].value == FarmOps.formatMoney(value, true), k[5].value)
-- Extra 2: All / Low health / Expecting young
local state = {}
local view, c = S.build("herds", state)
local seq = {state.filter}
for i = 1, 3 do view.tabAction.run(c); seq[#seq + 1] = state.filter end
local exp = S.build("herds", {filter = 3})
local okRows = #exp.rows > 0
for _, row in ipairs(exp.rows) do
    local h = FOAnimals.getHerd(row.key)
    if not (h.breeds and h.canReproduce and h.progress > 0) then okRows = false end
end
local count = 0
for _, row in ipairs(exp.rows) do count = count + FOAnimals.getHerd(row.key).count end
ok("ANIM-034 Extra 2 cycles All / Low health / Expecting young", table.concat(seq, ",") == "1,2,3,1", table.concat(seq, ","))
ok("ANIM-034 expecting = a breeding kind that can have young and has progress", okRows and count == expecting, count)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Feed
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local view = S.build("feed")
local keys = {}
for _, c in ipairs(view.columns) do keys[#keys + 1] = c.key end
local rows, n = S.rows(view)
local cow = S.p("Cow Barn")
local r = rows[cow.uniqueId]
local perDay = S.perDay(cow.spec_husbandryFood.litersPerHour)
ok("ANIM-040 Feed: one row per building with food days, trough, per day and month, water and straw",
   table.concat(keys, ",") == "name,type,food,trough,perDay,perMonth,water,straw" and n == 4, table.concat(keys, ","))
ok("ANIM-040 trough level of capacity, use per day and month", r.cells.trough == FarmOps.formatNumber(cow:getTotalFood()) .. " / "
   .. FarmOps.formatNumber(60000) and r.cells.perDay == FarmOps.formatVolumeShort(perDay)
   and r.cells.perMonth == FarmOps.formatVolumeShort(perDay * S.days()), r.cells.trough)
local sorted = true
for _, row in ipairs(view.rows) do
    if not S.near(row.sort.food, FOAnimals.getBarn(row.key).food.days) then sorted = false end
end
ok("ANIM-040 the shortest food comes first", view.sort.key == "food" and not view.sort.desc and sorted)
-- tiles
local foodDay, waterDay, autoCost, strawDay, lowName, lowDays = 0, 0, 0, 0, nil, nil
local waterPrice = g_fillTypeManager:getFillTypeByIndex(S.ft("WATER")).pricePerLiter
for _, p in ipairs(S.own()) do
    local fd = S.perDay(p.spec_husbandryFood.litersPerHour)
    foodDay = foodDay + fd
    local days = p:getTotalFood() / fd
    if lowDays == nil or days < lowDays then lowDays, lowName = days, p.nameCustom end
    local w = p.spec_husbandryWater
    if w ~= nil then
        waterDay = waterDay + S.perDay(w.litersPerHour)
        if w.automaticWaterSupply then autoCost = autoCost + S.perDay(w.litersPerHour) * S.days() * waterPrice end
    end
    if p.spec_husbandryStraw ~= nil and p.spec_husbandryStraw.inputLitersPerHour > 0 then
        strawDay = strawDay + S.perDay(p.spec_husbandryStraw.inputLitersPerHour)
    end
end
local k = view.kpis
ok("ANIM-041 food per day and per month for the farm", k[1].value == FarmOps.formatVolumeShort(foodDay)
   and k[2].value == FarmOps.formatVolumeShort(foodDay * S.days()), k[1].value)
ok("ANIM-041 the building whose food runs out first", k[3].sub == lowName, k[3].sub)
ok("ANIM-041 water per day with the monthly cost of automatic water", k[4].value == FarmOps.formatVolumeShort(waterDay)
   and autoCost > 0 and k[4].sub == T("anim_kpiWaterAutoSub", FarmOps.formatMoney(autoCost)), k[4].sub)
ok("ANIM-041 straw per day of the buildings that need straw", k[5].value == FarmOps.formatVolumeShort(strawDay), k[5].value)
-- the card
local d = view.detail({key = cow.uniqueId})
local barn = FOAnimals.getBarn(cow.uniqueId)
ok("ANIM-042 the card: trough, how long it lasts, use per day and month",
   S.line(d, T("anim_trough")).value == FarmOps.formatVolume(barn.food.level) and S.line(d, T("anim_lasts")).value == FOAnimals.daysText(barn.food.days)
   and S.line(d, T("anim_usedPerDay")).value == FarmOps.formatVolume(perDay) and S.line(d, T("anim_usedPerMonth")).value == FarmOps.formatVolume(perDay * S.days()))
ok("ANIM-042 how much fills the trough and how long a full trough lasts",
   string.find(d.notes, T("anim_feedFillNote", FarmOps.formatVolume(60000 - barn.food.level), FOAnimals.daysText(60000 / perDay)), 1, true) ~= nil, d.notes)
ok("ANIM-042 water level and straw with their days", S.line(d, T("anim_water")).value == FarmOps.formatVolume(8000)
   and S.line(d, T("anim_straw")).value == FarmOps.formatVolume(5000)
   and string.find(S.line(d, T("anim_strawPerDay")).value, FOAnimals.daysText(barn.straw.days), 1, true) ~= nil)
ok("ANIM-042 the food groups with production weight and share", S.line(d, T("anim_groupWeight", "Hay and silage", "80 %")) ~= nil
   and S.line(d, T("anim_groupWeight", "Hay and silage", "80 %")).value == FarmOps.formatVolumeShort(2700) .. "  ·  "
   .. FarmOps.formatPercent(2700 / barn.food.level))
local sd = view.detail({key = S.key("Sheep Pasture")})
local sheepWater = S.p("Sheep Pasture").spec_husbandryWater
ok("ANIM-042 automatic water with its cost", S.line(sd, T("anim_water")).value == T("anim_waterAuto")
   and string.find(sd.notes, T("anim_waterCostNote", FarmOps.formatMoney(S.perDay(sheepWater.litersPerHour) * S.days() * waterPrice)), 1, true) ~= nil,
   sd.notes)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Products
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cow, pig, coop, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Chicken Coop"), S.p("Sheep Pasture")
local milkKey = cow.uniqueId .. "/milk_" .. S.ft("MILK")
local manureKey = cow.uniqueId .. "/manure_" .. S.ft("MANURE")
local slurryKey = cow.uniqueId .. "/liquidManure_" .. S.ft("LIQUIDMANURE")
local woolKey = sheep.uniqueId .. "/pallets_" .. S.ft("WOOL")
local eggKey = coop.uniqueId .. "/pallets_" .. S.ft("EGG")
local pigManure = pig.uniqueId .. "/manure_" .. S.ft("MANURE")
local view = S.build("products")
local rows, n = S.rows(view)
ok("ANIM-050 one row per product store (milk, pallets, manure, slurry)", n == 7 and rows[milkKey] and rows[manureKey] and rows[slurryKey]
   and rows[woolKey] and rows[eggKey] and rows[pigManure] and rows[pig.uniqueId .. "/liquidManure_" .. S.ft("LIQUIDMANURE")], n)
local m = rows[milkKey]
ok("ANIM-050 level of storage and amount of capacity", S.near(m.cells.level.value, 0.95) and m.cells.amount == FarmOps.formatNumber(28500)
   .. " / " .. FarmOps.formatVolumeShort(30000), m.cells.amount)
local milkPerDay = S.perDay(cow.spec_husbandryMilk.litersPerHour[S.ft("MILK")]) * 0.85 * 0.9
ok("ANIM-050 made per day (at the productivity now)", m.cells.perDay == FarmOps.formatVolumeShort(milkPerDay), m.cells.perDay)
ok("ANIM-050 the fullest store comes first", view.sort.key == "level" and view.sort.desc == true)
local function st(key) return S.text(rows[key].cells.state) end
ok("ANIM-051 no storage", st(pigManure) == T("anim_stateNoStore"))
ok("ANIM-051 above 90 % is almost full", st(milkKey) == T("anim_stateAlmostFull") and st(woolKey) == T("anim_stateAlmostFull"))
ok("ANIM-051 else OK", st(eggKey) == T("anim_stateOk") and st(slurryKey) == T("anim_stateOk"))
ok("ANIM-052 the value is the amount x the Market's best price",
   S.text(m.cells.value) == FarmOps.formatMoney(28500 * FOMarket.getBestPrice(S.ft("MILK"))), S.text(m.cells.value))
-- full, stopped, empty, exactly 90 %
S.set(cow.store, S.ft("MILK"), {level = 30000, capacity = 30000})
S.set(cow.store, S.ft("STRAW"), {level = 0, capacity = 12000})
S.set(cow.store, S.ft("LIQUIDMANURE"), {level = 0, capacity = 200000})
S.set(sheep.spec_husbandryPallets.fillLevels, S.ft("WOOL"), 900)
local best = FOMarket.getBestPrice
S.set(FOMarket, "getBestPrice", function(ft) if ft == S.ft("MILK") then return nil end return best(ft) end)
rows = S.rows(S.build("products"))
ok("ANIM-051 100 % is full", st(milkKey) == T("anim_stateFull"), st(milkKey))
ok("ANIM-051 makes nothing now but would at full productivity: stopped", st(manureKey) == T("anim_stateStopped"), st(manureKey))
ok("ANIM-051 empty", st(slurryKey) == T("anim_stateEmpty"), st(slurryKey))
ok("ANIM-051 exactly 90 % is not almost full", st(woolKey) == T("anim_stateOk"), st(woolKey))
ok("ANIM-052 without a price the value shows -", S.text(rows[milkKey].cells.value) == "-")
""")

spec_anim(r"""
local view, c = S.build("products")
local milk, pallets, manure, full, total = 0, 0, 0, 0, 0
for _, p in ipairs(FOAnimals.getProducts()) do
    if p.kind == "milk" then milk = milk + p.level elseif p.kind == "pallets" then pallets = pallets + p.level else manure = manure + p.level end
    if p.capacity > 0 and p.level / p.capacity > 0.9 then full = full + 1 end
    total = total + p.level * (FOMarket.getBestPrice(p.fillTypeIndex) or 0)
end
local k = view.kpis
ok("ANIM-053 the tiles: milk, pallet goods, manure and slurry stored", k[1].value == FarmOps.formatVolumeShort(milk)
   and k[2].value == FarmOps.formatVolumeShort(pallets) and k[3].value == FarmOps.formatVolumeShort(manure) and manure == 102000, k[3].value)
ok("ANIM-053 stores above 90 % and the total value", k[4].value == tostring(full) and full == 2
   and k[5].value == FarmOps.formatMoney(total, true), k[4].value .. " " .. k[5].value)
local state = {}
view, c = S.build("products", state)
view.tabAction.run(c)
local almost = S.build("products", state)
local f2 = state.filter
almost.tabAction.run(c)
ok("ANIM-054 Extra 2 switches Products between All and Almost full", f2 == 2 and #almost.rows == 2 and state.filter == 1, #almost.rows)
-- the card of the milk
local cow = S.p("Cow Barn")
local product = FOAnimals.getProduct(cow.uniqueId .. "/milk_" .. S.ft("MILK"))
local d = view.detail({key = product.key})
local price = FOMarket.getBestPrice(S.ft("MILK"))
local lines = {S.line(d, T("anim_inStore")), S.line(d, T("anim_storage")), S.line(d, T("anim_free")), S.line(d, T("anim_madePerDay")),
               S.line(d, T("anim_madePerDayFull")), S.line(d, T("anim_madePerMonth")), S.line(d, T("anim_fullIn")),
               S.line(d, T("anim_productivity")), S.line(d, T("anim_value")), S.line(d, T("anim_bestPrice"))}
local all = true
for i = 1, 10 do if lines[i] == nil then all = false end end
ok("ANIM-055 the card: level, storage, free, per day (and at full), per month, full in, productivity, value, best price", all)
ok("ANIM-055 the numbers of the card", all and lines[3].value == FarmOps.formatVolume(1500)
   and lines[4].value == FarmOps.formatVolume(product.perDay) and lines[5].value == FarmOps.formatVolume(product.perDayFull)
   and lines[6].value == FarmOps.formatVolume(product.perDay * S.days()) and lines[7].value == FOAnimals.daysText(1500 / product.perDay)
   and lines[9].value == FarmOps.formatMoney(28500 * price)
   and lines[10].value == FarmOps.formatPrice(price) .. "  ·  " .. FOMarket.getBestStation(S.ft("MILK")).name)
local ctx = S.ctx()
d.actions[#d.actions].run(nil, ctx)
ok("ANIM-055 the Prices button opens Market > Prices for the good", ctx.opened[1] ~= nil and ctx.opened[1][1] == "market"
   and ctx.opened[1][2] == "prices" and ctx.opened[1][3] == S.ft("MILK") and d.actions[#d.actions].text == T("anim_actPrices"))
""")

# ---------------------------------------------------------------------------------------------------------------------
# Breeding
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cow, pig, coop, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Chicken Coop"), S.p("Sheep Pasture")
local horse = S.addCluster("Chicken Coop", {id = 911, subTypeIndex = 5, numAnimals = 1, age = 60, health = 90, reproduction = 0})
local notReady = S.addCluster("Chicken Coop", {id = 912, subTypeIndex = 1, numAnimals = 1, age = 30, health = 90, reproduction = 10,
    getCanReproduce = function() return false end})
local youngSick = S.addCluster("Chicken Coop", {id = 913, subTypeIndex = 1, numAnimals = 1, age = 5, health = 20, reproduction = 0})
local view = S.build("breeding")
local keys = {}
for _, col in ipairs(view.columns) do keys[#keys + 1] = col.key end
local rows, n = S.rows(view)
local breeding = 0
for _, p in ipairs(S.own()) do for _, c in ipairs(p.clusters) do if c.subTypeIndex ~= 5 then breeding = breeding + 1 end end end
ok("ANIM-060 Breeding lists only groups of kinds that have young", n == breeding and rows[horse] == nil, n)
ok("ANIM-060 animal, building, count, age, progress, next young, births, requirement",
   table.concat(keys, ",") == "animal,barn,count,age,progress,next,births,req", table.concat(keys, ","))
local function req(key) return rows[key].cells.req.text end
local function k(p, i) return p.uniqueId .. "/" .. p.clusters[i].id end
ok("ANIM-061 too young", req(k(cow, 2)) == T("anim_reqTooYoung"))
ok("ANIM-061 too young comes before health", req(youngSick) == T("anim_reqTooYoung"))
ok("ANIM-061 health too low", req(k(cow, 3)) == T("anim_reqHealth"))
ok("ANIM-061 not ready", req(notReady) == T("anim_reqNotReady"), req(notReady))
ok("ANIM-061 ready", req(k(cow, 1)) == T("anim_reqReady"))
ok("ANIM-062 one young per grown animal, at most the free places", S.text(rows[k(pig, 1)].cells.births) == "+20"
   and S.text(rows[k(cow, 1)].cells.births) == "+17" and S.text(rows[k(coop, 1)].cells.births) == "+" .. (300 - coop:getNumOfAnimals())
   and S.text(rows[k(sheep, 1)].cells.births) == "+5" and S.text(rows[k(cow, 2)].cells.births) == "-",
   S.text(rows[k(pig, 1)].cells.births) .. " " .. S.text(rows[k(cow, 1)].cells.births))
-- a full building: no room (before not ready); a sick animal in it still says health first
S.set(sheep.spec_husbandryAnimals, "maxNumAnimals", 35)
local sick = S.addCluster("Sheep Pasture", {id = 914, subTypeIndex = 3, numAnimals = 0, age = 24, health = 30, reproduction = 0})
rows = S.rows(S.build("breeding"))
ok("ANIM-061 no room when the building is full", req(k(sheep, 1)) == T("anim_reqNoRoom"), req(k(sheep, 1)))
ok("ANIM-061 health comes before no room", req(sick) == T("anim_reqHealth"))
""")

spec_anim(r"""
-- births next month share the free places of a building: a second group of sows in the pig barn gets none
local pig, coop = S.p("Pig Barn"), S.p("Chicken Coop")
local second = S.addCluster("Pig Barn", {id = 921, subTypeIndex = 2, numAnimals = 5, age = 20, health = 90, reproduction = 90})
local free = pig:getMaxNumOfAnimals() - pig:getNumOfAnimals()
local coopFree = coop:getMaxNumOfAnimals() - coop:getNumOfAnimals()
local want = math.min(30, free) + math.min(5, free - math.min(30, free)) + math.min(180, coopFree)
local view = S.build("breeding")
ok("ANIM-063 births next month never count more young than fit", view.kpis[2].value == "+" .. want,
   view.kpis[2].value .. " vs +" .. want)
S.restore()
-- Extra 2: All / Ready / Not ready
local state = {}
local c
view, c = S.build("breeding", state)
local all = #view.rows
view.tabAction.run(c)
local ready = S.build("breeding", state)
view.tabAction.run(c)
local notReady = S.build("breeding", state)
view.tabAction.run(c)
local readyOk = #ready.rows > 0
for _, row in ipairs(ready.rows) do
    local h = FOAnimals.getHerd(row.key)
    if not (h.canReproduce and h.barn.free > 0) then readyOk = false end
end
ok("ANIM-064 Extra 2 cycles All / Ready / Not ready", state.filter == 1 and #ready.rows + #notReady.rows == all, all)
ok("ANIM-064 ready = can have young and the building has room", readyOk and #ready.rows == 4, #ready.rows)
-- the card
local herd = FOAnimals.getHerd(pig.uniqueId .. "/" .. pig.clusters[1].id)
local d = view.detail({key = herd.key})
ok("ANIM-065 the card compares age with the breeding age", S.line(d, T("anim_age")).value == FOAnimals.ageText(20)
   and S.line(d, T("anim_breedingAge")).value == T("anim_fromAge", FOAnimals.ageText(6)))
ok("ANIM-065 and health with the needed health", S.line(d, T("anim_healthNeeded")).value == T("anim_atLeast", "60 %"))
ok("ANIM-065 duration, next young, expected young and free places", S.line(d, T("anim_duration")).value == T("anim_monthsN", 4)
   and S.line(d, T("anim_nextYoung")).value == T("ui_nextMonth") and S.line(d, T("anim_expectedYoung")).value == "+20"
   and S.line(d, T("anim_freePlaces")).value == "20 / 90")
ok("ANIM-065 a note when births are capped by free places", string.find(d.notes, T("anim_breedingCapped", 20), 1, true) ~= nil, d.notes)
S.set(S.p("Sheep Pasture").spec_husbandryAnimals, "maxNumAnimals", 100)
local sheep = S.p("Sheep Pasture")
local sd = S.build("breeding").detail({key = sheep.uniqueId .. "/" .. sheep.clusters[1].id})
ok("ANIM-065 no such note when there is room", string.find(sd.notes, T("anim_breedingCapped", 65), 1, true) == nil
   and S.line(sd, T("anim_expectedYoung")).value == "+25", sd.notes)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Productivity
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cow, pig, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Sheep Pasture")
local view = S.build("productivity")
local keys = {}
for _, col in ipairs(view.columns) do keys[#keys + 1] = col.key end
local rows, n = S.rows(view)
ok("ANIM-070 one row per building: productivity, target, what holds it back, product and value at 100 %",
   table.concat(keys, ",") == "name,type,prod,target,limit,extra,value" and n == 4, table.concat(keys, ","))
local cr = rows[cow.uniqueId]
local barn = FOAnimals.getBarn(cow.uniqueId)
local milk = barn.products[1]
local more = (milk.perDayFull - milk.perDay) * S.days()
ok("ANIM-070 the product 100 % would add per month and its value", cr.cells.extra == T("anim_morePerMonthShort", FarmOps.formatVolumeShort(more))
   and cr.cells.value == FarmOps.formatMoney(more * FOProduction.unitPrice(S.ft("MILK"))) and cr.cells.prod.text == FarmOps.formatPercent(0.85 * 0.9)
   and cr.cells.target.text == "100 %", tostring(cr.cells.extra) .. " " .. tostring(cr.cells.value) .. " " .. cr.cells.prod.text)
ok("ANIM-071 pigs show no productivity number", rows[pig.uniqueId].cells.prod.text == "-"
   and S.text(S.rows(S.build("barns"))[pig.uniqueId].cells.prod) == "-")
S.set(sheep.spec_husbandryAnimals, "animalType", g_currentMission.animalSystem:getTypeByIndex(4))
rows = S.rows(S.build("productivity"))
ok("ANIM-071 horses show no productivity number", rows[sheep.uniqueId].cells.prod.text == "-", rows[sheep.uniqueId].cells.prod.text)
""")

spec_anim(r"""
local cow, pig, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Sheep Pasture")
local function limit(p) return S.rows(S.build("productivity"))[p.uniqueId].cells.limit.text end
local food = cow.spec_husbandryFood.fillLevels
local ft = S.ft
-- climbing: target 100 %, now 76.5 %: 10 % an hour above the 25 % threshold
ok("ANIM-072 one still climbing says when it reaches its target",
   limit(cow) == T("anim_limitRising", FarmOps.formatHours((1 - 0.765) / 0.1)), limit(cow))
ok("ANIM-072 water short: no water", limit(pig) == T("anim_limitNoWater"), limit(pig))
local waterPerHour = S.perDay(pig.spec_husbandryWater.litersPerHour) / 24
S.set(pig.store, ft("WATER"), {level = waterPerHour / 2, capacity = 10000})
ok("ANIM-072 water short: the share of the hour's water", limit(pig) == T("anim_limitWater", "50 %"), limit(pig))
pig.store[ft("WATER")] = {level = 10000, capacity = 10000}
ok("ANIM-072 no straw", limit(pig) == T("anim_limit_straw"), limit(pig))
S.set(pig.spec_husbandryFood.fillLevels, ft("SOYBEAN"), 0)
ok("ANIM-072 food groups missing (all-at-once feeding)", limit(pig) == T("anim_limitFoodMissing", 1), limit(pig))
S.set(food, ft("FORAGE"), 0)
ok("ANIM-072 eating a lesser food group (with its weight)", limit(cow) == T("anim_limitFoodGroup", "Hay and silage", "80 %"), limit(cow))
S.set(food, ft("HAY"), 0)
S.set(food, ft("SILAGE"), 0)
ok("ANIM-072 no food", limit(cow) == T("anim_limitNoFood"), limit(cow))
S.restore()
S.set(cow.store, ft("MANURE"), {level = 50000, capacity = 50000})
ok("ANIM-072 manure store full", limit(cow) == T("anim_limit_manureFull"), limit(cow))
S.restore()
S.set(cow.store, ft("LIQUIDMANURE"), {level = 200000, capacity = 200000})
ok("ANIM-072 slurry tank full", limit(cow) == T("anim_limit_slurryFull"), limit(cow))
S.restore()
S.set(cow.store, ft("MILK"), {level = 30000, capacity = 30000})
ok("ANIM-072 milk tank full", limit(cow) == T("anim_limit_milkFull"), limit(cow))
S.restore()
S.set(sheep, "clusters", {})
ok("ANIM-072 a building without animals says so", limit(sheep) == T("anim_limitEmpty"), limit(sheep))
""")

spec_anim(r"""
local view, c = S.build("productivity")
local sum, n, atFull, producing, extra = 0, 0, 0, 0, 0
for _, p in ipairs(S.own()) do
    local typeName = p.spec_husbandryAnimals.animalType.name
    if typeName ~= "PIG" and typeName ~= "HORSE" and p:getNumOfAnimals() > 0 then
        local prod = p:getGlobalProductionFactor() * p:getProductionFactor()
        producing = producing + 1
        sum = sum + prod * p:getNumOfAnimals()
        n = n + p:getNumOfAnimals()
        if prod >= 0.99 then atFull = atFull + 1 end
    end
    for _, pr in ipairs(FOAnimals.getBarn(p.uniqueId).products) do
        if (pr.kind == "milk" or pr.kind == "pallets") and pr.perDayFull > pr.perDay + 0.01 then
            extra = extra + (pr.perDayFull - pr.perDay) * S.days() * FOProduction.unitPrice(pr.fillTypeIndex)
        end
    end
end
local k = view.kpis
ok("ANIM-073 average productivity", k[1].value == FarmOps.formatPercent(sum / n), k[1].value)
ok("ANIM-073 buildings at full of those producing", k[2].value == string.format("%d / %d", atFull, producing), k[2].value)
ok("ANIM-073 buildings held back (the pig barn: no water)", k[3].value == "1", k[3].value)
ok("ANIM-073 the value 100 % would add per month", extra > 0 and k[4].value == FarmOps.formatMoney(extra, true), k[4].value)
ok("ANIM-073 the most common reason", k[5].value == T("anim_lim_water") and k[5].sub == T("anim_kpiReasonSub", 1), k[5].value)
local state = {}
view, c = S.build("productivity", state)
view.tabAction.run(c)
local held = S.build("productivity", state)
ok("ANIM-074 Extra 2 switches to the held-back buildings", state.filter == 2 and #held.rows == 1
   and held.rows[1].key == S.key("Pig Barn"), #held.rows)
ok("ANIM-074 the biggest loss comes first", view.sort.key == "limit" and view.sort.desc == true
   and held.rows[1].sort.limit == FOAnimals.getBarn(S.key("Pig Barn")).limits.main.loss)
""")

spec_anim(r"""
local cow, pig = S.p("Cow Barn"), S.p("Pig Barn")
local view = S.build("productivity")
local d = view.detail({key = pig.uniqueId})
ok("ANIM-075 every limit as OK or what it costs", S.line(d, T("anim_whatLimits")) ~= nil
   and S.line(d, T("anim_lim_food")).value == T("anim_limitOk") and S.line(d, T("anim_lim_water")).value == T("anim_limitNoWater")
   and S.line(d, T("anim_lim_straw")).value == T("anim_limit_straw") and S.line(d, T("anim_lim_slurryFull")).value == T("anim_limitOk"))
local c = S.ctx()
for _, a in ipairs(d.actions) do a.run(nil, c) end
ok("ANIM-075 buttons Feed, Feed planner, Building", #c.opened == 3 and c.opened[1][2] == "feed" and c.opened[2][2] == "planner"
   and c.opened[3][2] == "barns" and c.opened[1][3] == pig.uniqueId)
S.set(pig.spec_husbandryFood.fillLevels, S.ft("SOYBEAN"), 0)
d = S.build("productivity").detail({key = pig.uniqueId})
ok("ANIM-075 the missing food groups", S.line(d, T("anim_missingGroups")) ~= nil and S.line(d, T("anim_missingGroups")).value == "Protein")
S.set(cow.spec_husbandryFood.fillLevels, S.ft("FORAGE"), 0)
for _, cl in ipairs(cow.clusters) do S.set(cl, "getDirtFactor", function() return 0.2 end) end
d = S.build("productivity").detail({key = cow.uniqueId})
ok("ANIM-075 the better food group to give", S.line(d, T("anim_betterFood")) ~= nil
   and S.line(d, T("anim_betterFood")).value == T("anim_groupWeight", "Total mixed ration", "100 %"))
ok("ANIM-075 health and cleanliness", S.line(d, T("anim_health")) ~= nil and S.line(d, T("anim_clean")) ~= nil
   and S.line(d, T("anim_clean")).value == "80 %")
local barn = FOAnimals.getBarn(cow.uniqueId)
local milk = barn.products[1]
local more = (milk.perDayFull - milk.perDay) * S.days()
ok("ANIM-075 what 100 % would add per product", S.line(d, T("anim_atFull")) ~= nil and S.line(d, "Milk") ~= nil
   and string.find(S.line(d, "Milk").value, T("anim_morePerMonth", FarmOps.formatVolume(more)), 1, true) == 1)
""")

# ---------------------------------------------------------------------------------------------------------------------
# History
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
ok("ANIM-080 the server keeps the last 240 days", FOServerLog.defs[FOSnapshots.ANIMALS].max == 240)
local sampled = false
for _, s in ipairs(FOServerLog.samplers) do
    if s.name == FOSnapshots.ANIMALS and s.fn == FOSnapshots.sampleAnimals then sampled = true end
end
ok("ANIM-080 the snapshot is a daily sampler of the server", sampled)
local entry = FOSnapshots.sampleAnimals(1)
local total = 0
for _, p in ipairs(S.own()) do total = total + p:getNumOfAnimals() end
ok("ANIM-080 a snapshot counts the farm's animals", entry ~= nil and entry.n == total, entry and entry.n)
for i = 1, 245 do FOServerLog.append(FOSnapshots.ANIMALS, 7, {n = i}) end
local kept = FOServerLog.get(FOSnapshots.ANIMALS, 7)
ok("ANIM-080 older snapshots than 240 days are dropped", #kept == 240 and kept[1].n == 6, #kept)
FOServerLog.logs[FOSnapshots.ANIMALS][7] = nil
local snaps = FOSnapshots.getAnimals()
local view = S.build("history")
ok("ANIM-080 History shows the server's snapshots", #view.rows == #snaps and #snaps > 0, #view.rows)
""")

spec_anim(r"""
-- three crafted days of two buildings: births, bought and lost
local function snap(seq, day, a, b)
    return {seq = seq, day = day, year = 2, period = 5, dayInPeriod = seq, daysPerPeriod = 3, barns = {a, b}}
end
local function barn(key, name, count, health, births, kinds)
    return {key = key, name = name, count = count, health = health, food = 4, productivity = 0.8, births = births, kinds = kinds}
end
local snaps = {
    snap(1, 40, barn("kA", "Alpha", 14, 0.9, 0, {{name = "COW_HOLSTEIN", count = 10, health = 0.9}, {name = "PIG_LANDRACE", count = 4, health = 0.9}}),
                barn("kB", "Beta", 5, 0.8, 0, {{name = "SHEEP_MERINO", count = 5, health = 0.8}})),
    snap(2, 41, barn("kA", "Alpha", 13, 0.85, 2, {{name = "COW_HOLSTEIN", count = 13, health = 0.85, births = 2}, {name = "PIG_LANDRACE", count = 0}}),
                barn("kB", "Beta", 5, 0.8, 0, {{name = "SHEEP_MERINO", count = 5, health = 0.8}})),
    snap(3, 42, barn("kA", "Alpha", 13, 0.7, 0, {{name = "COW_HOLSTEIN", count = 13, health = 0.7}}),
                barn("kB", "Beta", 2, 0.6, 0, {{name = "SHEEP_MERINO", count = 2, health = 0.6}})),
}
S.set(FOSnapshots, "getAnimals", function() return snaps end)
local view, c = S.build("history")
local r = view.rows
ok("ANIM-081 one row per day, newest first", #r == 3 and r[1].key == "d3" and r[3].key == "d1" and view.sort.key == "day"
   and view.sort.desc == true, #r)
ok("ANIM-081 animals, change, births, lost, health, lowest food, productivity", r[1].cells.animals == "15"
   and r[1].cells.change.text == "-3" and r[2].cells.change.text == "-1" and r[2].cells.births.text == "+2"
   and r[1].cells.lost.text == "-3" and r[1].cells.health.text == FarmOps.formatPercent((13 * 0.7 + 2 * 0.6) / 15)
   and r[1].cells.food.text == FOAnimals.daysText(4, true) and r[1].cells.prod.text == "80 %", r[1].cells.change.text)
local d2 = view.detail(r[2])
ok("ANIM-082 births are the game's, other gains are bought, drops per building and kind are lost",
   S.line(d2, T("anim_histBirths")).value == "+2" and S.line(d2, T("anim_histBought")).value == "+1"
   and S.line(d2, T("anim_histLost")).value == "-4", S.line(d2, T("anim_histBought")).value)
local k = view.kpis
ok("ANIM-083 the tiles: days, change since the first day, births and bought, lost, latest health and its change",
   k[1].value == "3" and k[2].value == "-4" and k[3].value == "+2" and k[3].sub == T("anim_kpiHistBought", 1) and k[4].value == "-7"
   and k[5].value == FarmOps.formatPercent((13 * 0.7 + 2 * 0.6) / 15)
   and k[5].sub == T("anim_kpiHistHealthSub", "-" .. FarmOps.formatPercent(math.abs((13 * 0.7 + 1.2) / 15 - (14 * 0.9 + 4) / 19))),
   k[2].value .. " " .. k[4].value .. " " .. k[5].sub)
-- the scope button: whole farm, Alpha, Beta, whole farm
local state = {}
local seq = {}
for i = 1, 3 do
    view, c = S.build("history", state)
    local d = view.detail(view.rows[1])
    seq[#seq + 1] = d.sub
    d.actions[1].run(nil, c)
end
ok("ANIM-084 the card cycles the scope: whole farm, each building by name, whole farm",
   seq[1] == T("anim_wholeFarm") and seq[2] == "Alpha" and seq[3] == "Beta" and state.scope == nil, table.concat(seq, ","))
state.scope = "kB"
view = S.build("history", state)
ok("ANIM-084 a building's scope counts only that building", view.rows[1].cells.animals == "2")
S.restore()
-- Extra 2: Table, Animals chart, Health chart, Food chart (the last 24 days)
state = {}
local modes, titles, bars = {}, {}, {}
for i = 1, 4 do
    view, c = S.build("history", state)
    modes[#modes + 1] = view.main or "table"
    if view.chart ~= nil then titles[#titles + 1] = view.chart.title; bars[#bars + 1] = #view.chart.bars end
    view.tabAction.run(c)
end
local points = #FOSnapshots.getAnimals()
view = S.build("history", {mode = 2})
local births = 0
for _, b in ipairs(view.chart.bars) do births = births + (b.value2 or 0) end
ok("ANIM-085 Extra 2 cycles Table, Animals, Health and Food chart", table.concat(modes, ",") == "table,chart,chart,chart"
   and state.mode == 1 and titles[1] == T("anim_histChartTitle_count", T("anim_wholeFarm"))
   and titles[2] == T("anim_histChartTitle_health", T("anim_wholeFarm")) and titles[3] == T("anim_histChartTitle_food", T("anim_wholeFarm")),
   table.concat(modes, ","))
ok("ANIM-085 the charts show the last 24 days", points > 24 and bars[1] == 24 and bars[2] == 24 and bars[3] == 24, bars[1])
ok("ANIM-085 the animals chart has the head count and the births", view.chart.bars[24].value == FOSnapshots.getAnimals()[points].total
   and births > 0, births)
S.set(FOSnapshots, "getAnimals", function() return {} end)
view = S.build("history")
ok("ANIM-086 before the first snapshot a card says there are none yet", view.summary ~= nil
   and view.summary.sub == T("anim_histEmptyTitle") and view.summary.notes == T("anim_histEmpty") and #view.rows == 0)
ok("ANIM-086 it says the server takes one every in-game day", string.find(string.lower(T("anim_histEmpty")), "every in-game day", 1, true) ~= nil)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Feed planner
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cow, pig, coop, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Chicken Coop"), S.p("Sheep Pasture")
local view = S.build("planner")
local keys = {}
for _, col in ipairs(view.columns) do keys[#keys + 1] = col.key end
local rows, n = S.rows(view)
ok("ANIM-090 one row per building: eats, trough days, days with stock, key group, mix, state",
   table.concat(keys, ",") == "name,eats,trough,total,group,mix,state" and n == 4, table.concat(keys, ","))
ok("ANIM-090 what the animals eat", S.text(rows[cow.uniqueId].cells.eats) == "Total mixed ration"
   and S.text(rows[pig.uniqueId].cells.eats) == T("anim_planGroupsOf", 4, 4))
-- the state by the days with stock: no farm stock, the cow trough set to 2.9 / 3.1 / 13.9 / 14.1 days
S.set(FOStorage, "getTotals", function() return {} end)
local perDay = S.perDay(cow.spec_husbandryFood.litersPerHour)
local states = {}
for _, days in ipairs({2.9, 3.1, 13.9, 14.1}) do
    for ft in pairs(cow.spec_husbandryFood.fillLevels) do S.set(cow.spec_husbandryFood.fillLevels, ft, 0) end
    cow.spec_husbandryFood.fillLevels[S.ft("FORAGE")] = days * perDay
    states[#states + 1] = S.text(S.rows(S.build("planner"))[cow.uniqueId].cells.state)
end
ok("ANIM-091 Short below 3 days, Soon below 14, else Enough", states[1] == T("anim_planShort") and states[2] == T("anim_planSoon")
   and states[3] == T("anim_planSoon") and states[4] == T("anim_planOk"), table.concat(states, ","))
S.restore()
S.set(sheep, "clusters", {})
S.set(sheep.spec_husbandryFood, "litersPerHour", 0)
rows = S.rows(S.build("planner"))
ok("ANIM-091 a building that eats nothing shows -", S.text(rows[sheep.uniqueId].cells.eats) == "-"
   and S.text(rows[sheep.uniqueId].cells.state) == T("anim_planNoUse"))
""")

spec_anim(r"""
local coop = S.p("Chicken Coop")
local plan = FOAnimals.getFeedPlan().byKey[coop.uniqueId]
local entry = plan.groups[1]
local totals = FOStorage.getTotals()
local grain = {S.ft("WHEAT"), S.ft("BARLEY"), S.ft("SOYBEAN")}
local stock, trough = 0, 0
for _, ft in ipairs(grain) do
    stock = stock + (totals[ft] or 0)
    for _, p in ipairs(S.own()) do trough = trough + (p.spec_husbandryFood.fillLevels[ft] or 0) end
end
local use = 0
for _, d in ipairs(FOAnimals.getDemand()) do
    local hit = false
    for _, ft in ipairs(d.fillTypes) do for _, g in ipairs(grain) do if ft == g then hit = true end end end
    if hit then use = use + d.litersPerMonth / S.days() end
end
local coopDay = S.perDay(coop.spec_husbandryFood.litersPerHour)
ok("ANIM-092 days with stock count the trough and the farm's stock",
   S.near(entry.days, (900 + stock) / coopDay, 1e-6), tostring(entry.days))
ok("ANIM-092 a food group several buildings eat shows how long it lasts for all", entry.shared == true
   and S.near(entry.daysFarm, (trough + stock) / use, 1e-6), tostring(entry.daysFarm))
local d = S.build("planner").detail({key = coop.uniqueId})
ok("ANIM-092 the card shows it", string.find(S.line(d, T("anim_planEating", "Grain")).value, T("anim_planShared", FOAnimals.daysText(entry.daysFarm, true)), 1, true) ~= nil)
-- all-at-once feeding: what to add so every group lasts as long as the best stocked one, at most 30 days
local pig = S.p("Pig Barn")
local base = S.ft("MAIZE")
local function balance(corn)
    S.set(FOStorage, "getTotals", function() return {[base] = corn} end)
    FOData.invalidate()
    return FOAnimals.getFeedPlan().byKey[pig.uniqueId]
end
local p1 = balance(3000)
local good1 = S.near(p1.balanceDays, 27, 1e-6)
for _, e in ipairs(p1.groups) do
    if not S.near(e.toBalance, math.max(27 * e.perDay - (e.trough + e.stock), 0), 1e-6) then good1 = false end
end
ok("ANIM-093 what to add so every group lasts as long as the best stocked one", good1 and p1.groups[2].toBalance > 0, p1.balanceDays)
local p2 = balance(30000)
local good2 = p2.balanceDays == 30 and S.near(p2.groups[2].toBalance, 30 * p2.groups[2].perDay - 3000, 1e-6)
ok("ANIM-093 at most 30 days", good2, p2.balanceDays)
d = S.build("planner").detail({key = pig.uniqueId})
local added
for _, line in ipairs(d.lines) do
    if line.label == "Grain" and string.sub(line.value, 1, 1) == "+" then added = line.value end
end
ok("ANIM-093 the card lists what to add", S.line(d, T("anim_planBalance", FOAnimals.daysText(30, true))) ~= nil
   and added == "+" .. FarmOps.formatVolume(p2.groups[2].toBalance), added)
""")

spec_anim(r"""
-- the mixer: as much as the stock allows within the minimum and maximum shares
local L, amounts = FOAnimals.solveMix({{min = 0.2, max = 0.4, ratio = 0.3, stock = 100}, {min = 0.4, max = 0.6, ratio = 0.5, stock = 1000},
    {min = 0.1, max = 0.3, ratio = 0.2, stock = 1000}})
ok("ANIM-094 the most the stock allows (hay 100 l at 20 % at least: 500 l)", S.near(L, 500, 0.01), L)
local within = S.near(amounts[1] + amounts[2] + amounts[3], L, 0.05) and amounts[1] <= 100.01 and amounts[1] >= 0.2 * L - 0.01
   and amounts[2] >= 0.4 * L - 0.01 and amounts[2] <= 0.6 * L + 0.01 and amounts[3] >= 0.1 * L - 0.01 and amounts[3] <= 0.3 * L + 0.01
ok("ANIM-094 every ingredient within its shares and its stock", within, table.concat({amounts[1], amounts[2], amounts[3]}, ","))
L = FOAnimals.solveMix({{min = 0.2, max = 0.4, stock = 5000}, {min = 0.4, max = 0.6, stock = 1000}, {min = 0, max = 0.3, stock = 100}})
-- hay at 40 % at most, all the silage (1000 l) and straw (100 l): m = 0.4 m + 1100 -> 1833 l
ok("ANIM-094 the maximum shares limit the mix", S.near(L, 1100 / 0.6, 0.05), L)
ok("ANIM-094 nothing when an ingredient the recipe needs is missing", FOAnimals.solveMix({{min = 0.2, max = 0.4, stock = 0},
    {min = 0.4, max = 0.6, stock = 1000}, {min = 0.1, max = 0.3, stock = 1000}}) == 0)
-- the cow barn's total mixed ration from the farm's stock
local cow = S.p("Cow Barn")
local totals = FOStorage.getTotals()
local hay, silage, straw = totals[S.ft("HAY")] or 0, totals[S.ft("SILAGE")] or 0, totals[S.ft("STRAW")] or 0
local lo, hi = 0, hay / 0.2
for _ = 1, 60 do
    local m = (lo + hi) / 2
    if math.min(hay, 0.4 * m) + math.min(silage, 0.6 * m) + math.min(straw, 0.3 * m) >= m and straw >= 0.1 * m and silage >= 0.4 * m then
        lo = m
    else
        hi = m
    end
end
local plan = FOAnimals.getFeedPlan().byKey[cow.uniqueId]
local mix = plan.mixes[1]
local trough = cow.spec_husbandryFood.fillLevels[S.ft("FORAGE")]
ok("ANIM-094 the card's ration: how much can be mixed", mix ~= nil and mix.fillTypeIndex == S.ft("FORAGE") and S.near(mix.liters, lo, 1),
   mix and mix.liters)
ok("ANIM-094 how long it lasts", mix ~= nil and S.near(mix.days, (mix.liters + (totals[S.ft("FORAGE")] or 0) + trough) / mix.perDay, 1e-6))
ok("ANIM-094 the ingredient that runs short is flagged (all the hay goes in)", mix ~= nil and mix.short ~= nil and mix.short.title == "Hay",
   mix and mix.short and mix.short.title)
local d = S.build("planner").detail({key = cow.uniqueId})
ok("ANIM-094 the card shows the mix", S.line(d, T("anim_planMixFor", mix.title)) ~= nil and S.line(d, "Hay").color == "warn"
   and S.line(d, T("anim_planMakes")).value == T("anim_planMakesLine", FarmOps.formatVolume(mix.liters), FOAnimals.daysText(mix.days))
   and string.find(d.notes, T("anim_planNoteShort", "Hay"), 1, true) ~= nil)
-- two buildings with the same ration: the tile counts it once
local real = FOAnimals.getFeedPlan
S.set(FOAnimals, "getFeedPlan", function(...)
    local list = real(...)
    local copy = {byKey = list.byKey}
    for _, p in ipairs(list) do table.insert(copy, p) end
    table.insert(copy, list.byKey[cow.uniqueId])
    return copy
end)
local view = S.build("planner")
ok("ANIM-095 the mixable tile counts each ration once", view.kpis[4].value == FarmOps.formatVolumeShort(mix.liters), view.kpis[4].value)
S.restore()
local c = S.ctx()
for _, a in ipairs(d.actions) do a.run(nil, c) end
ok("ANIM-096 the card opens Feed, Storage > Goods and Storage > Forecast", #c.opened == 3 and c.opened[1][1] == "animals"
   and c.opened[1][2] == "feed" and c.opened[2][1] == "storage" and c.opened[2][2] == "goods" and c.opened[3][2] == "forecast")
""")

# ---------------------------------------------------------------------------------------------------------------------
# Alerts
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cow, pig, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Sheep Pasture")
local function alerts()
    FOData.invalidate()
    local byKey = {}
    for _, a in ipairs(FOData.getAlerts()) do if a.category == "animals" then byKey[a.key] = a end end
    return byKey
end
local perDay = S.perDay(cow.spec_husbandryFood.litersPerHour)
local function cowFood(days)
    for ft in pairs(cow.spec_husbandryFood.fillLevels) do S.set(cow.spec_husbandryFood.fillLevels, ft, 0) end
    cow.spec_husbandryFood.fillLevels[S.ft("FORAGE")] = days * perDay
    return alerts()["anim_food_" .. cow.uniqueId]
end
local a = cowFood(1.9)
ok("ANIM-100 food under 2 days: a warning that opens Feed at the building", a ~= nil and a.severity == FOData.SEVERITY_WARN
   and a.module == "animals" and a.tab == "feed" and a.rowKey == cow.uniqueId)
a = cowFood(0.49)
ok("ANIM-100 under half a day: critical", a ~= nil and a.severity == FOData.SEVERITY_CRITICAL)
ok("ANIM-100 2 days and more: no alert", cowFood(2.0) == nil)
S.restore()
local all = alerts()
local w = all["anim_water_" .. pig.uniqueId]
ok("ANIM-101 an empty water tank animals use: critical", w ~= nil and w.severity == FOData.SEVERITY_CRITICAL)
ok("ANIM-101 automatic water raises none", all["anim_water_" .. sheep.uniqueId] == nil)
local s = all["anim_straw_" .. pig.uniqueId]
ok("ANIM-102 no straw where it is needed: a warning", s ~= nil and s.severity == FOData.SEVERITY_WARN)
S.set(pig.store, S.ft("WATER"), {level = 5000, capacity = 10000})
S.set(pig.store, S.ft("STRAW"), {level = 3000, capacity = 6000})
all = alerts()
ok("ANIM-101 water in the tank: no water alert", all["anim_water_" .. pig.uniqueId] == nil)
ok("ANIM-102 straw there: no straw alert", all["anim_straw_" .. pig.uniqueId] == nil)
S.restore()
-- health: one warning per building, opening the worst group
local worst = S.addCluster("Cow Barn", {id = 931, subTypeIndex = 1, numAnimals = 2, age = 30, health = 30, reproduction = 0})
all = alerts()
local n = 0
for key in pairs(all) do if string.find(key, "anim_health_", 1, true) then n = n + 1 end end
local h = all["anim_health_" .. cow.uniqueId]
ok("ANIM-103 groups below 50 % health: one warning per building that opens the worst group in Herds", n == 1 and h ~= nil
   and h.severity == FOData.SEVERITY_WARN and h.tab == "herds" and h.rowKey == worst and h.text == T("anim_alertHealthText", 2, "30 %"),
   h and h.rowKey)
S.restore()
-- stores
local milkKey = "anim_full_" .. cow.uniqueId .. "/milk_" .. S.ft("MILK")
local woolKey = "anim_full_" .. sheep.uniqueId .. "/pallets_" .. S.ft("WOOL")
all = alerts()
ok("ANIM-104 a store above 90 % raises a warning", all[milkKey] ~= nil and all[milkKey].severity == FOData.SEVERITY_WARN
   and all[woolKey] ~= nil and all[woolKey].tab == "products")
S.set(cow.store, S.ft("MILK"), {level = 30000, capacity = 30000})
S.set(sheep.spec_husbandryPallets.fillLevels, S.ft("WOOL"), 900)
all = alerts()
ok("ANIM-104 a full milk tank is critical", all[milkKey] ~= nil and all[milkKey].severity == FOData.SEVERITY_CRITICAL)
ok("ANIM-104 a store at 90 % raises none", all[woolKey] == nil)
""")

spec_anim(r"""
-- Settings > Notifications > Animals: the pop-up of an animals alert
local alert
for _, a in ipairs(FOData.getAlerts()) do if a.category == "animals" then alert = a break end end
local function pops(value)
    local before, listBefore = #notifications, #FONotify.list
    S.set(FarmOps.settings, "notifyAnimals", value)
    FONotify.push(alert, false)
    local n = #notifications - before
    while #notifications > before do table.remove(notifications) end
    table.remove(FONotify.list, 1)
    return n, #FONotify.list == listBefore
end
local off = pops(false)
local on = pops(true)
local still = false
for _, a in ipairs(FOData.getAlerts()) do if a.category == "animals" then still = true end end
ok("ANIM-105 notifyAnimals off: no pop-up; on: a pop-up", alert ~= nil and off == 0 and on == 1, tostring(off) .. "/" .. tostring(on))
ok("ANIM-105 the alerts still show in the window", still)
""")

# ---------------------------------------------------------------------------------------------------------------------
# Shared data
# ---------------------------------------------------------------------------------------------------------------------

spec_anim(r"""
local cow, pig, sheep = S.p("Cow Barn"), S.p("Pig Barn"), S.p("Sheep Pasture")
local byTitle = {}
for _, d in ipairs(FOAnimals.getDemand()) do byTitle[d.title] = d end
local days = S.days()
local water = (S.perDay(cow.spec_husbandryWater.litersPerHour) + S.perDay(pig.spec_husbandryWater.litersPerHour)) * days
local straw = (S.perDay(cow.spec_husbandryStraw.inputLitersPerHour) + S.perDay(pig.spec_husbandryStraw.inputLitersPerHour)) * days
local pigMonth = S.perDay(pig.spec_husbandryFood.litersPerHour) * days
ok("ANIM-110 water only of buildings without automatic water", byTitle["Water"] ~= nil and S.near(byTitle["Water"].litersPerMonth, water),
   byTitle["Water"] and byTitle["Water"].litersPerMonth)
ok("ANIM-110 straw", byTitle["Straw"] ~= nil and S.near(byTitle["Straw"].litersPerMonth, straw))
ok("ANIM-110 food per group: one-at-a-time feeding all on the best group",
   S.near(byTitle["Forage"].litersPerMonth, S.perDay(cow.spec_husbandryFood.litersPerHour) * days) and byTitle["Hay"] == nil)
ok("ANIM-110 food per group: all-at-once feeding by the eat weights", S.near(byTitle["Maize"].litersPerMonth, pigMonth * 0.5)
   and S.near(byTitle[T("anim_demandGroup", "Grain", T("anim_type_pig"))].litersPerMonth, pigMonth * 0.25))
-- eat weights that differ from the production weights: the eat weights count
local groups = g_currentMission.animalFoodSystem:getAnimalFood(AnimalType.PIG).groups
S.set(groups[1], "eatWeight", 0.7)
FOData.invalidate()
byTitle = {}
for _, d in ipairs(FOAnimals.getDemand()) do byTitle[d.title] = d end
ok("ANIM-110 all-at-once feeding is spread by the eat weights, not the production weights",
   S.near(byTitle["Maize"].litersPerMonth, pigMonth * 0.7 / 1.2), byTitle["Maize"].litersPerMonth)
""")
