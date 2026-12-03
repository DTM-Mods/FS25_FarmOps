# Spec checks of Crop plan (docs/specs/plan.md): ranking the crops, plan ahead (the farm's own needs, the crop share
# limit), the Suggestions, Calendar and Why tabs, the settings, left-out crops and Clear plan. Runs inside
# tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT). Plan ahead's rules are checked on made-up
# fields (FOFields.getOwn and FOViewPlan.suggest stubbed for those checks only); the tabs on the fake farm.

lua.execute(r"""
SPS = {}
function SPS.copyPlans()
    local saved = {}
    for farmId, fields in pairs(FOShared.plans) do
        saved[farmId] = {}
        for fieldId, years in pairs(fields) do
            saved[farmId][fieldId] = {}
            for y, c in pairs(years) do saved[farmId][fieldId][y] = c end
        end
    end
    return saved
end
function SPS.restorePlans(saved) FOShared.plans = saved; FOData.invalidate() end
function SPS.plan(fieldId, year, crop)
    FOShared.plans[1] = FOShared.plans[1] or {}
    FOShared.plans[1][fieldId] = FOShared.plans[1][fieldId] or {}
    FOShared.plans[1][fieldId][year] = crop
    FOData.invalidate()
end
function SPS.emptyPlan()
    local y = FarmOps.now().year
    for _, years in pairs(FOShared.plans[1] or {}) do
        for year in pairs(years) do if year >= y then years[year] = nil end end
    end
    FOData.invalidate()
end
function SPS.set(values)
    local old = {}
    for k, v in pairs(values) do old[k] = {v = FarmOps.settings[k]}; FarmOps.settings[k] = v end
    FOData.invalidate()
    return old
end
function SPS.unset(old)
    for k, o in pairs(old) do FarmOps.settings[k] = o.v end
    FOData.invalidate()
end
function SPS.open(tab, yearIndex)
    FOScreen.open("plan", tab)
    local s = FOScreen.instance
    if yearIndex ~= nil then s.ctx.state.yearIndex = yearIndex end
    s:rebuild(false)
    return s
end
function SPS.row(s, key)
    for _, r in ipairs(s.view.rows or {}) do if tostring(r.key) == tostring(key) then return r end end
end
function SPS.detail(s, key)
    local r = SPS.row(s, key)
    return r ~= nil and s.view.detail(r, s.ctx) or nil
end
function SPS.ctx(state)
    local c = {state = state or {}, toasts = {}}
    c.toast = function(text, color) table.insert(c.toasts, {text = text, color = color}) end
    c.open = function(m, t, k) c.opened = {m, t, tostring(k)} end
    c.confirm = function(text, yes) c.confirmed = text; yes() end
    return c
end
function SPS.line(detail, label)
    for _, l in ipairs(detail.lines or {}) do if l.label == label then return l end end
end
function SPS.has(text, part) return string.find(text or "", part, 1, true) ~= nil end

-- made-up fields and rankings for plan ahead: SPS.fake({{id, ha, number}, ...}, {[id] = {{"WHEAT", value}, ...}})
function SPS.fake(fields, cands, needs, stock)
    SPS.saved = {getOwn = FOFields.getOwn, suggest = FOViewPlan.suggest, a = FOAnimals.getDemand, p = FOProduction.getDemand,
                 s = FOStorage.getTotals, plans = SPS.copyPlans()}
    local infos = {}
    for _, f in ipairs(fields) do
        infos[#infos + 1] = {id = f[1], areaHa = f[2], number = f[3] or f[1], yieldFactor = 1, growthKind = "empty", isOwn = true}
    end
    FOFields.getOwn = function() return infos end
    FOViewPlan.suggest = function(info, year, extra)
        local list = {}
        for _, c in ipairs(cands[info.id] or {}) do
            local crop = FOCrops.byName(c[1])
            list[#list + 1] = {crop = crop, value = c[2], score = 0, reason = c[3] or "ok", weighted = c[2],
                               verdict = {score = 0, reason = "rot_neutral", steps = {}}}
        end
        table.sort(list, function(a, b) return a.weighted > b.weighted end)
        local best
        for _, c in ipairs(list) do if best == nil and c.reason == "ok" then best = c end end
        return best and best.crop, best and best.value or 0, list, "margin"
    end
    FOAnimals.getDemand = function() return needs or {} end
    FOProduction.getDemand = function() return {} end
    FOStorage.getTotals = function() return stock or {} end
    FOShared.plans = {}
    FOData.invalidate()
end
function SPS.unfake()
    local s = SPS.saved
    FOFields.getOwn, FOViewPlan.suggest, FOAnimals.getDemand, FOProduction.getDemand, FOStorage.getTotals = s.getOwn, s.suggest, s.a, s.p, s.s
    FOShared.plans = s.plans
    FOData.invalidate()
end
function SPS.need(name, perYear) return {title = name, fillTypeIndex = FOCrops.byName(name) and FOCrops.byName(name).fillTypeIndex
    or g_fillTypeManager:getFillTypeIndexByName(name), litersPerMonth = perYear / 12} end
function SPS.ft(name) return FOCrops.byName(name).fillTypeIndex end
-- planAhead's proposals as "field:year:crop:reason" (sorted), its covered needs and its needs
function SPS.ahead(settings)
    local old = SPS.set(settings or {})
    local plan = FOViewPlan.planAhead()
    SPS.unset(old)
    local list = {}
    for _, p in ipairs(plan.proposals) do
        list[#list + 1] = tostring(p.info.id) .. ":" .. (p.year - FarmOps.now().year) .. ":" .. p.crop.name .. ":" .. p.reason
            .. (p.limited ~= nil and (":" .. p.limited.crop.name .. ":" .. string.format("%.2f", p.limited.share)) or "")
    end
    table.sort(list)
    return {list = table.concat(list, " "), covered = plan.covered, needs = plan.needs}
end
""")

T = lambda key, *args: lua.eval("FarmOps.text")(key, *args)
NOW = lua.eval("FarmOps.now().year")

# ---------------------------------------------------------------------------------------------------------------------
# Ranking the crops of a field (the fake farm, the Advisor's margins)
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now().year
    SPS.emptyPlan()
    local f1 = FOFields.byId(1)
    local out = {}
    local function names(cands, field)
        local t = {}
        for _, c in ipairs(cands) do t[#t + 1] = c.crop.name .. "=" .. tostring(c[field]) end
        return table.concat(t, ",")
    end
    local best, value, cands = FOViewPlan.suggest(f1, now + 1)
    out.reasons = names(cands, "reason")
    out.best = best.name
    out.first = cands[1].crop.name
    local sorted = true
    for i = 2, #cands do if (cands[i].weighted or -1e12) > (cands[i - 1].weighted or -1e12) then sorted = false end end
    out.sorted = sorted
    -- a crop without a yield
    local corn = FOCrops.byName("MAIZE")
    local lps = corn.literPerSqm
    corn.literPerSqm = 0
    FOData.invalidate()
    local _, _, c2 = FOViewPlan.suggest(f1, now + 2)
    for _, c in ipairs(c2) do if c.crop == corn then out.cornNoYield = c.reason end end
    corn.literPerSqm = lps
    FOData.invalidate()
    -- strictness: which verdicts may be suggested
    out.strict = {}
    for _, st in ipairs({"relaxed", "normal", "strict"}) do
        local old = SPS.set({planRotation = st})
        local _, _, cs = FOViewPlan.suggest(f1, now + 1)
        local t = {}
        for _, c in ipairs(cs) do
            if c.crop.name == "WHEAT" or c.crop.name == "BARLEY" then t[#t + 1] = c.crop.name .. "=" .. c.score .. ":" .. c.reason end
        end
        table.sort(t)
        out.strict[st] = table.concat(t, ",")
        SPS.unset(old)
    end
    -- the weighting: value + |value| x weight x verdict, a negative margin included
    local margin = FOAdvisor.getCropMargin
    FOAdvisor.getCropMargin = function(name)
        local m = margin(name)
        if name == "GRASS" and m ~= nil then m.marginPerHa = -1000 end
        return m
    end
    FOData.invalidate()
    -- soybeans the year before: a crop after a legume has a verdict (grass +2 with its negative margin)
    SPS.plan(1, now + 1, "SOYBEAN")
    out.weights = {}
    for _, st in ipairs({"relaxed", "normal", "strict"}) do
        local w = ({relaxed = 0.04, normal = 0.08, strict = 0.15})[st]
        local old = SPS.set({planRotation = st})
        local ok, n, neg = 0, 0, false
        for _, info in ipairs(FOFields.getOwn()) do
            for _, y in ipairs({now + 1, now + 2}) do
                local _, _, cs = FOViewPlan.suggest(info, y)
                for _, c in ipairs(cs) do
                    if c.reason == "ok" then
                        n = n + 1
                        if math.abs(c.weighted - (c.value + math.abs(c.value) * w * c.score)) < 1e-6 then ok = ok + 1 end
                        if c.value < 0 and c.score ~= 0 then neg = true end
                    end
                end
            end
        end
        out.weights[st] = ok .. "/" .. n .. ":" .. tostring(neg)
        SPS.unset(old)
    end
    FOAdvisor.getCropMargin = margin
    FOData.invalidate()
    SPS.restorePlans(saved)
    return out
end)()""")
check("OILSEEDRADISH" not in r.reasons and "SUGARBEET=skipped" in r.reasons and r.cornNoYield == "noYield" and r.best != "SUGARBEET",
      "PLAN-120 cover crops, crops without a yield and left-out crops are never suggested", f"{r.reasons} {r.cornNoYield}")
check(r.strict.relaxed == "BARLEY=-1:ok,WHEAT=-1:ok" and r.strict.normal == "BARLEY=-1:ok,WHEAT=-2:rotation"
      and r.strict.strict == "BARLEY=-2:rotation,WHEAT=-2:rotation",
      "PLAN-121 Relaxed allows any verdict, Normal no Poor, Strict OK or better",
      f"{r.strict.relaxed} | {r.strict.normal} | {r.strict.strict}")
for st in ["relaxed", "normal", "strict"]:
    ok, _, neg = str(r.weights[st]).partition(":")
    a, b = ok.split("/")
    check(a == b and int(b) > 0 and neg == "true", f"PLAN-123 {st}: ranked by value + |value| x weight x verdict, a negative margin too",
          str(r.weights[st]))
check(r.sorted and r.first == r.best, "PLAN-124 the crop ranked first is the field's best crop", f"{r.first} {r.best}")

# PLAN-144: each year the farm's own needs first, then the margin (the fake farm)
r = lua.eval(r"""(function()
    local old = SPS.set({planForNeeds = true, planMaxShare = 0})
    local plan = FOViewPlan.planAhead()
    SPS.unset(old)
    local byYear, bad, needs = {}, 0, 0
    for _, p in ipairs(plan.proposals) do
        byYear[p.year] = byYear[p.year] or {seenMargin = false}
        if p.reason == "need" then
            needs = needs + 1
            if byYear[p.year].seenMargin then bad = bad + 1 end
        else
            byYear[p.year].seenMargin = true
        end
    end
    return {bad = bad, needs = needs}
end)()""")
check(r.needs > 0 and r.bad == 0, "PLAN-144 in each year the needs are served first, then the other open fields by margin", f"{r.needs} {r.bad}")

# ---------------------------------------------------------------------------------------------------------------------
# Plan ahead: the farm's own needs (made-up fields of 10 ha: 100,000 l of wheat each)
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local now = FarmOps.now().year
    local out = {}
    local W = {{"WHEAT", 500}, {"MAIZE", 400}}
    -- PLAN-161: only needs with a use and a fill type a not-left-out crop gives
    SPS.fake({{901, 10}}, {[901] = W}, {SPS.need("WHEAT", 50000), SPS.need("BARLEY", 0), SPS.need("SUGARBEET", 50000), SPS.need("WATER", 50000)})
    out.count = SPS.ahead({planForNeeds = true, planYears = 2}).needs
    SPS.unfake()
    -- PLAN-162: the target is the use x (1 + reserve); both fields planned (no open field), 100,000 l of wheat a year
    local function fixed(perYear, stock, plans)
        SPS.fake({{901, 10}, {902, 10}}, {}, {SPS.need("WHEAT", perYear)}, stock)
        for _, p in ipairs(plans) do SPS.plan(p[1], now + p[2], p[3]) end
    end
    local plain = {{901, 0, "WHEAT"}, {901, 1, "WHEAT"}, {902, 0, "MAIZE"}, {902, 1, "MAIZE"}}
    fixed(95000, {}, plain)
    out.res0 = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0}).covered
    out.res10 = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 10, planMaxShare = 0}).covered
    SPS.unfake()
    -- PLAN-163: the stock helps the current year only
    local twice = {{901, 0, "WHEAT"}, {901, 1, "WHEAT"}, {902, 0, "MAIZE"}, {902, 1, "WHEAT"}}
    fixed(105000, {}, twice)
    out.noStock = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0}).covered
    SPS.unfake()
    fixed(105000, {[SPS.ft("WHEAT")] = 10000}, twice)
    out.stock = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0}).covered
    SPS.unfake()
    local later = {{901, 0, "WHEAT"}, {901, 1, "MAIZE"}, {902, 0, "MAIZE"}, {902, 1, "MAIZE"}}
    fixed(90000, {[SPS.ft("WHEAT")] = 500000}, later)
    out.stockLater = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0}).covered
    SPS.unfake()
    -- PLAN-169: covered only when every planned year reaches the target (the second year short)
    fixed(95000, {}, later)
    out.oneYear = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0}).covered
    SPS.unfake()
    -- PLAN-163, PLAN-166: proposals for a need count; a need gets fields until it is met
    SPS.fake({{901, 10}, {902, 10}}, {[901] = W, [902] = W}, {SPS.need("WHEAT", 90000)})
    SPS.plan(901, now, "WHEAT"); SPS.plan(902, now, "MAIZE")
    out.served = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0})
    SPS.unfake()
    SPS.fake({{901, 10}, {902, 10}, {903, 10}}, {[901] = W, [902] = W, [903] = W}, {SPS.need("WHEAT", 150000)})
    out.served2 = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0})
    SPS.unfake()
    -- PLAN-164: the least covered need first (barley is half covered by field 902, wheat not at all); field 901 ranks
    -- barley above wheat
    SPS.fake({{901, 10}, {902, 5}}, {[901] = {{"BARLEY", 900}, {"WHEAT", 500}}}, {SPS.need("BARLEY", 100000), SPS.need("WHEAT", 100000)})
    SPS.plan(902, now, "BARLEY"); SPS.plan(901, now + 1, "MAIZE"); SPS.plan(902, now + 1, "MAIZE")
    out.least = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0})
    SPS.unfake()
    -- PLAN-165: the field whose best crop for the need ranks highest, with that crop
    SPS.fake({{901, 10}, {903, 10}}, {[901] = {{"WHEAT", 500}, {"CANOLA", 300}}, [903] = {{"MAIZE", 2000}, {"WHEAT", 900}}},
             {SPS.need("WHEAT", 50000)})
    SPS.plan(901, now + 1, "CANOLA"); SPS.plan(903, now + 1, "CANOLA")
    out.bestField = SPS.ahead({planForNeeds = true, planYears = 2, planReserve = 0, planMaxShare = 0})
    SPS.unfake()
    return out
end)()""")
check(r.count == 1, "PLAN-161 only needs with a use and a fill type a crop the farm grows gives count", str(r.count))
check(r.res0 == 1 and r.res10 == 0, "PLAN-162 a need's target is its yearly use x (1 + the needs reserve)", f"{r.res0} {r.res10}")
check(r.noStock == 0 and r.stock == 1 and r.stockLater == 0, "PLAN-163 the stock counts in the current year only",
      f"{r.noStock} {r.stock} {r.stockLater}")
check(r.oneYear == 0 and r.res0 == 1, "PLAN-169 a need is covered when it reaches its target in every planned year", f"{r.oneYear}")
check(r.served.list == "901:1:WHEAT:need 902:1:WHEAT:margin" and r.served.covered == 1,
      "PLAN-163 proposals made for a need count: one field meets it, the other goes by margin", r.served.list)
check(r.served2.list == "901:0:WHEAT:need 901:1:WHEAT:need 902:0:WHEAT:need 902:1:WHEAT:need 903:0:WHEAT:margin 903:1:WHEAT:margin",
      "PLAN-166 a need gets fields until it reaches its target", r.served2.list)
check(r.least.list == "901:0:WHEAT:need" and r.least.covered == 0, "PLAN-164 the least covered need is served next", r.least.list)
check(r.least.list.count("need") == 1, "PLAN-166 a field serves one need at most (the other need stays short)", r.least.list)
check(r.bestField.list == "901:0:WHEAT:margin 903:0:WHEAT:need",
      "PLAN-165 a need gets the field whose best crop for it ranks highest, and that crop", r.bestField.list)

# ---------------------------------------------------------------------------------------------------------------------
# Plan ahead: the crop share limit (made-up fields, needs off unless said)
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local now = FarmOps.now().year
    local out = {}
    local W = {{"WHEAT", 500}, {"MAIZE", 400}, {"CANOLA", 300}}
    local function run(fields, cands, plans, settings, needs)
        SPS.fake(fields, cands, needs)
        for _, p in ipairs(plans) do SPS.plan(p[1], now, p[2]) end
        local s = {planForNeeds = needs ~= nil, planYears = 2, planReserve = 0, planMaxShare = 35}
        for k, v in pairs(settings or {}) do s[k] = v end
        local res = SPS.ahead(s)
        SPS.unfake()
        -- this year only
        local this = {}
        for item in string.gmatch(res.list, "%S+") do if string.find(item, "^%d+:0:") then this[#this + 1] = item end end
        return table.concat(this, " ")
    end
    -- PLAN-185: a crop's first field may go over the limit on its own (30 of 50 ha)
    out.first = run({{901, 30}, {902, 10}, {903, 10}}, {[901] = W}, {{902, "CANOLA"}, {903, "CANOLA"}})
    -- PLAN-181: planned land counts (wheat planned on 10 of 50 ha: another 10 ha would make 40 %)
    out.planned = run({{901, 10}, {902, 10}, {903, 30}}, {[901] = W}, {{902, "WHEAT"}, {903, "CANOLA"}})
    -- PLAN-184: bigger fields choose first (field 903 comes first in the list but is smaller)
    out.bigger = run({{903, 10, 1}, {901, 20, 2}, {902, 20, 3}}, {[903] = W, [901] = W}, {{902, "CANOLA"}})
    -- PLAN-184: same size, the lower field number first
    out.number = run({{905, 10, 5}, {903, 10, 3}, {902, 20, 9}}, {[905] = W, [903] = W}, {{902, "CANOLA"}})
    -- PLAN-186: no crop keeps within the limit: the best one stays
    out.none = run({{901, 10}, {902, 10}, {903, 10}, {904, 10}}, {[901] = W},
                   {{902, "WHEAT"}, {903, "MAIZE"}, {904, "CANOLA"}})
    -- PLAN-181, PLAN-182: proposals for needs count but are never moved (20 % limit, wheat for the needs on 40 %)
    out.needs = run({{901, 10}, {903, 10}, {905, 10}, {906, 10}, {902, 10}},
                    {[901] = W, [903] = W, [905] = W, [906] = W}, {{902, "CANOLA"}},
                    {planMaxShare = 20}, {SPS.need("WHEAT", 200000)})
    return out
end)()""")
check(r.first == "901:0:WHEAT:margin", "PLAN-185 a crop's first field in a year may go over the limit on its own", r.first)
check(r.planned == "901:0:MAIZE:share:WHEAT:0.40", "PLAN-181 a crop's land counts its planned fields; over the limit the next best crop",
      r.planned)
check(r.bigger == "901:0:WHEAT:margin 903:0:MAIZE:share:WHEAT:0.60", "PLAN-184 with the limit on, bigger fields choose first", r.bigger)
check(r.number == "903:0:WHEAT:margin 905:0:MAIZE:share:WHEAT:0.50", "PLAN-184 same size: the lower field number chooses first", r.number)
check(r.none == "901:0:WHEAT:margin", "PLAN-186 when no crop keeps within the limit the field keeps its best crop", r.none)
check(r.needs == "901:0:WHEAT:need 903:0:WHEAT:need 905:0:MAIZE:share:WHEAT:0.60 906:0:WHEAT:margin",
      "PLAN-181, PLAN-182 proposals for the needs count towards the limit and are never moved", r.needs)

# ---------------------------------------------------------------------------------------------------------------------
# Suggestions tab
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now().year
    SPS.emptyPlan()
    local old = SPS.set({planForNeeds = true, planReserve = 10, planCatchCrops = true, planMaxShare = 0})
    local out = {}
    local s = SPS.open("suggest")
    local cols = s.view.columns
    out.margin = cols[5].title .. "|" .. cols[6].title .. "|" .. s.view.kpis[3].value
    -- the order on the screen: field, then year
    local seq, sorted = {}, true
    for i, row in ipairs(s.rows) do
        local info = FOFields.byId(tonumber(string.match(row.key, "^(.-)_")) or string.match(row.key, "^(.-)_"))
        seq[i] = {n = info.number, y = tonumber(string.match(row.key, "_(%d+)$"))}
        if i > 1 and (seq[i].n < seq[i - 1].n or (seq[i].n == seq[i - 1].n and seq[i].y < seq[i - 1].y)) then sorted = false end
    end
    out.sorted, out.rows = sorted, #s.rows
    -- cards
    local plan = FOViewPlan.planAhead()
    out.need, out.tip, out.ahead, out.firstNoAhead, out.reason = "", "", "", "", ""
    for _, p in ipairs(plan.proposals) do
        local d = SPS.detail(s, p.key)
        if p.reason == "need" and out.need == "" then
            local sources = {}
            for src in pairs(p.need.sources) do sources[#sources + 1] = FarmOps.text("pln_src_" .. src) end
            table.sort(sources)
            local want = FarmOps.text("pln_needNote", p.need.title, table.concat(sources, ", "), FarmOps.formatVolumeShort(p.liters),
                FarmOps.formatVolumeShort(p.need.perYear))
            out.need = tostring(SPS.has(d.notes, want)) .. tostring(SPS.has(d.notes, FarmOps.text("pln_reserveNote", 10)))
            local o = SPS.set({planReserve = 0})
            local s0 = SPS.open("suggest")
            local d0 = SPS.detail(s0, p.key)
            out.need = out.need .. tostring(d0 ~= nil and not SPS.has(d0.notes, FarmOps.text("pln_reserveNote", 0)) and not SPS.has(d0.notes, "%"))
            SPS.unset(o)
            s = SPS.open("suggest")
        end
        if out.reason == "" then
            out.reason = tostring(SPS.has(d.notes, FarmOps.text(p.verdict.reason)))
        end
        if p.verdict.catchSuggested ~= nil and out.tip == "" then
            out.tip = tostring(SPS.has(d.notes, FarmOps.text("pln_catchTip", p.verdict.catchSuggested.title, FarmOps.periodName(p.verdict.sowPeriod))))
        end
        local first = FOFields.nextCropYear(p.info)
        if p.year > first and out.ahead == "" then
            out.ahead = tostring(SPS.has(d.notes, FarmOps.text("pln_aheadNote")))
        end
        if p.year == first and out.firstNoAhead == "" then
            out.firstNoAhead = tostring(not SPS.has(d.notes, FarmOps.text("pln_aheadNote")))
        end
    end
    -- a year after a planned one: no "builds on" note
    local f2 = FOFields.byId(2)
    SPS.plan(2, now + 1, "WHEAT")
    s = SPS.open("suggest")
    local d = SPS.detail(s, "2_" .. (now + 2))
    out.afterPlanned = tostring(d ~= nil and not SPS.has(d.notes, FarmOps.text("pln_aheadNote")))
    -- Why and Edit plan on the card
    local c = SPS.ctx()
    d.actions[2].run(nil, c); out.why = d.actions[2].text .. ">" .. table.concat(c.opened, "/")
    d.actions[3].run(nil, c); out.edit = d.actions[3].text .. ">" .. table.concat(c.opened, "/")
    -- without the Advisor's margins: value
    local margin = FOAdvisor.getCropMargin
    FOAdvisor.getCropMargin = nil
    FOData.invalidate()
    s = SPS.open("suggest")
    cols = s.view.columns
    out.value = cols[5].title .. "|" .. cols[6].title .. "|" .. s.view.kpis[3].value
    local reasons = {}
    for _, row in ipairs(s.view.rows) do reasons[row.cells.reason.text] = true end
    out.valueReason = reasons[FarmOps.text("pln_forValue")] == true and reasons[FarmOps.text("pln_forMargin")] == nil
    FOAdvisor.getCropMargin = margin
    FOData.invalidate()
    -- nothing to suggest
    local ahead = FOViewPlan.planAhead
    FOViewPlan.planAhead = function() return {proposals = {}, needs = 0, covered = 0, years = 5} end
    s = SPS.open("suggest")
    out.empty = #s.view.rows .. "|" .. tostring(s.view.empty) .. "|" .. tostring(s.view.tabAction)
    FOViewPlan.planAhead = ahead
    SPS.unset(old)
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.margin == f"{T('adv_planColMarginHa')}|{T('adv_planColMargin')}|{T('adv_planHowMargin')}" and
      r.value == f"{T('pln_colValuePerHa')}|{T('pln_colValue')}|{T('pln_kpiHowValue')}" and r.valueReason,
      "PLAN-201 the columns and the How tile say margin with the Advisor's margins, else value", f"{r.margin} / {r.value}")
check(r.sorted and r.rows > 0, "PLAN-202 the list is sorted by field, then year", str(r.rows))
check(r.need == "truetruetrue", "PLAN-204 a card for a need names the good, who uses it, how much this field gives, and the reserve", r.need)
check(r.reason == "true" and r.tip == "true", "PLAN-205 a card gives the rotation reason and a cover crop tip with its sowing month",
      f"{r.reason} {r.tip}")
check(r.ahead == "true" and r.firstNoAhead == "true" and r.afterPlanned == "true",
      "PLAN-206 a card says it builds on the year before only when that year is neither planned nor the first open one",
      f"{r.ahead} {r.firstNoAhead} {r.afterPlanned}")
check(r.why == f"{T('tab_plan_why')}>plan/why/2" and r.edit == f"{T('pln_editPlan')}>plan/plan/2", "PLAN-209 the card also has Why and Edit plan",
      f"{r.why} {r.edit}")
check(r.empty == f"0|{T('pln_allPlanned')}|nil", "PLAN-212 with nothing to suggest the tab says every field is planned (no Apply all)",
      str(r.empty))

# ---------------------------------------------------------------------------------------------------------------------
# Calendar
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now()
    SPS.emptyPlan()
    local old = SPS.set({planCatchCrops = true})
    -- field 3: barley grows, soybeans planned this year (a cover crop fits after the barley); field 6: grass planned;
    -- field 2: canola planned this year (sown now, in August)
    SPS.plan(3, now.year, "SOYBEAN"); SPS.plan(6, now.year, "GRASS"); SPS.plan(2, now.year, "CANOLA")
    SPS.plan(1, now.year + 1, "OILSEEDRADISH")
    local s = SPS.open("calendar", 1)
    local function strip(row)
        local t = {}
        for p = 1, 12 do t[p] = tostring(row.cells.months[p].text) end
        return table.concat(t, ",")
    end
    local out = {}
    local r3 = SPS.row(s, 3)
    out.strip3 = strip(r3)
    out.strip6 = strip(SPS.row(s, 6))
    out.now3 = r3.cells.months[now.period].alpha
    out.nowEmpty = SPS.row(s, 1).cells.months[now.period].alpha .. ":" .. tostring(SPS.row(s, 1).cells.months[now.period].textColor)
    out.harvest3 = r3.cells.harvest.text == FOCrops.rangeText({[7] = true, [8] = true, [9] = true})
    local k = s.view.kpis
    local planned, sowNow = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = FOCrops.byName(FOShared.getPlannedCrop(info.id, now.year) or "")
        if crop ~= nil then
            planned = planned + 1
            if crop.sow[now.period] then sowNow = sowNow + 1 end
        end
    end
    out.tiles = k[1].value == FarmOps.text("ui_year", now.year) and k[2].value == tostring(planned) and k[2].sub == FarmOps.text("pln_kpiOf", #s.view.rows)
        and k[3].value == tostring(sowNow) and sowNow == 2 and k[4].value == "1" and k[4].sub == FarmOps.text("pln_kpiCatchSub")
    -- the card
    local d = SPS.detail(s, 3)
    local soy, barley = FOCrops.byName("SOYBEAN"), FOCrops.byName("BARLEY")
    local info = FOFields.byId(3)
    local L = function(key) local l = SPS.line(d, FarmOps.text(key)) return l and l.value or "?" end
    out.card = {L("pln_colNow") == barley.title .. "  ·  " .. (info.growthText or ""),
                L("pln_harvestNow") == FOCrops.rangeText(FOCrops.getHarvest(barley)),
                L("pln_colPlanned") == soy.title, L("pln_sowMonths") == FOCrops.rangeText(soy.sow),
                L("pln_colHarvestMonths") == FOCrops.rangeText(FOCrops.getHarvest(soy)),
                L("pln_nextSowing") == FarmOps.text("ui_inMonths", FOCrops.monthsUntil(soy.sow, now.period)),
                SPS.has(L("pln_colRotation"), FarmOps.text("pln_good")),
                L("pln_colCatch") == "Oilseed Radish  ·  " .. FOCrops.rangeText(FOCrops.byName("OILSEEDRADISH").sow)}
    for i, v in ipairs(out.card) do out.card[i] = tostring(v) end
    out.card = table.concat(out.card, ",")
    local c = SPS.ctx()
    d.actions[1].run(nil, c); out.edit = d.actions[1].text .. ">" .. table.concat(c.opened, "/")
    d.actions[2].run(nil, c); out.why = d.actions[2].text .. ">" .. table.concat(c.opened, "/")
    -- next year: no highlight, no growing crop, no sowing now; a cover crop planned has no harvest months
    s = SPS.open("calendar", 2)
    local r3b = SPS.row(s, 4)
    out.next = r3b.cells.months[now.period].alpha .. ":" .. tostring(r3b.cells.months[now.period].textColor) .. ":" .. s.view.kpis[3].value
    out.radish = SPS.row(s, 1).cells.harvest.text .. "|" .. FOCrops.rangeText(FOCrops.getHarvest(FOCrops.byName("OILSEEDRADISH")))
    local d2 = SPS.detail(s, 1)
    out.radishCard = (SPS.line(d2, FarmOps.text("pln_colHarvestMonths")) or {}).value
    out.noNowLines = SPS.line(d2, FarmOps.text("pln_harvestNow")) == nil and SPS.line(d2, FarmOps.text("pln_nextSowing")) == nil
    SPS.unset(old)
    SPS.restorePlans(saved)
    return out
end)()""")
S, H, N, C = T("cal_letterSow"), T("cal_letterHarvest"), T("pln_letterNow"), T("pln_letterCatch")
# soybeans: sown Mar - May (1-3), harvested Sep - Nov (7-9); barley (growing) harvested May - Jun (3, 4); the cover crop
# sown Jul - Sep (5-7)
check(r.strip3 == ",".join([S, S, S, N, C, C, H, H, H, "D", "J", "F"]),
      "PLAN-221 the strip: S sowing, H harvest, N the harvest of the crop growing now, C the cover crop's sowing", str(r.strip3))
check(r.strip6 == ",".join([f"{S} {H}"] * 7 + [H] * 5), "PLAN-221 S H where a month is both", str(r.strip6))
check(r.now3 == 1 and r.nowEmpty == "0.25:text" and str(r.next).startswith("0.45:faint"),
      "PLAN-222 this month's cell is highlighted in the current year only", f"{r.now3} {r.nowEmpty} {r.next}")
check(r.harvest3 and r.radish == "-|-" and r.radishCard in ("-", T("ui_unknown")),
      "PLAN-223 harvest months from the crop's growth data; - when the game data doesn't tell", f"{r.harvest3} {r.radish} {r.radishCard}")
check(r.tiles and str(r.next).endswith(":0"), "PLAN-224 tiles: the year, Planned (of all fields), Sow now (current year), Cover crops",
      f"{r.tiles} {r.next}")
check(r.card == ",".join(["true"] * 8) and r.noNowLines, "PLAN-225 the card: crop now and growth, its harvest, the planned crop's months, next sowing, rotation, cover crop",
      f"{r.card} {r.noNowLines}")
check(r.edit == f"{T('pln_editPlan')}>plan/plan/3" and r.why == f"{T('tab_plan_why')}>plan/why/3", "PLAN-225 with Edit plan and Why",
      f"{r.edit} {r.why}")

# ---------------------------------------------------------------------------------------------------------------------
# Why
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now()
    SPS.emptyPlan()
    local out = {}
    -- the current year: every own field has a crop growing
    local s = SPS.open("why", 1)
    local r1 = SPS.row(s, 1)
    local f1 = FOFields.byId(1)
    local v = FOViewPlan.verdict(f1, now.year, f1.crop)
    out.row1 = {r1.cells.field == FOFields.displayName(f1), r1.cells.before == v.previous.title, r1.cells.planned.text == f1.crop.title,
                r1.cells.verdict.text == FarmOps.text(v.score <= -2 and "pln_poor" or (v.score < 0 and "pln_fair" or (v.score >= 1 and "pln_good" or "pln_ok"))),
                r1.cells.best.text == "-", r1.cells.reason.text == FarmOps.text(v.reason)}
    for i, x in ipairs(out.row1) do out.row1[i] = tostring(x) end
    out.row1 = table.concat(out.row1, ",")
    out.rows = #s.view.rows == #FOFields.getOwn()
    local d = SPS.detail(s, 1)
    out.growNote = SPS.has(d.notes, FarmOps.text("pln_stepGrowing", f1.crop.title))
    out.growApply = d.actions[1].enabled == false
    out.growLabel = d.lines[2].label == FarmOps.text("pln_colNow")
    -- next year, nothing planned on field 1 (wheat grows: wheat again is ruled out)
    s = SPS.open("why", 2)
    d = SPS.detail(s, 1)
    local best, value, cands = FOViewPlan.suggest(f1, now.year + 1)
    v = FOViewPlan.verdict(f1, now.year + 1, best)
    out.lines = {}
    for _, l in ipairs(d.lines) do out.lines[#out.lines + 1] = l.label .. "=" .. tostring(l.value) end
    out.nLines = #d.lines
    out.before = d.lines[1].label == FarmOps.text("pln_whyBefore") and d.lines[1].value == v.previous.title .. "  (" .. FarmOps.text("pln_source_now") .. ")"
    out.judged = SPS.line(d, FarmOps.text("pln_colSuggestion")).value == best.title
        and SPS.line(d, FarmOps.text("pln_whyRule")).value == FarmOps.text(v.reason)
        and SPS.line(d, FarmOps.text("pln_whyStrictness")).value == FarmOps.text("pln_strict_normal")
        and SPS.line(d, FarmOps.text("pln_whyVerdict")) ~= nil
    -- the three best crops
    local top, shown = {}, 0
    for _, c in ipairs(cands) do
        if c.reason == "ok" and shown < 3 then
            shown = shown + 1
            local badge = c.score <= -2 and "pln_poor" or (c.score < 0 and "pln_fair" or (c.score >= 1 and "pln_good" or "pln_ok"))
            top[#top + 1] = shown .. ". " .. c.crop.title .. "=" .. FarmOps.text("ui_perHa", FarmOps.formatMoney(c.value)) .. "  ·  " .. FarmOps.text(badge)
        end
    end
    local listed = {}
    for _, l in ipairs(d.lines) do if string.find(l.label, "^%d%. ") then listed[#listed + 1] = l.label .. "=" .. l.value end end
    out.top = table.concat(listed, "|") == table.concat(top, "|") and #listed == 3
    out.leftOut = (SPS.line(d, FarmOps.text("pln_whyLeftOut")) or {}).value
    out.ruledOut = (SPS.line(d, FarmOps.text("pln_whyRotationOut")) or {}).value
    -- Apply puts the suggestion into the plan; then it is grayed out
    out.applyOn = d.actions[1].enabled ~= false
    d.actions[1].run(nil, SPS.ctx())
    out.applied = FOShared.getPlannedCrop(1, now.year + 1) == best.name
    s = SPS.open("why", 2)
    out.applyOff = SPS.detail(s, 1).actions[1].enabled == false
    -- tiles: To rethink (planned below OK), Better crop possible (the plan differs from the suggestion)
    SPS.plan(2, now.year + 1, "CANOLA")   -- canola again: Poor
    SPS.plan(3, now.year + 1, "WHEAT")    -- after barley: Fair
    s = SPS.open("why", 2)
    local poor, differ = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = FOCrops.byName(FOShared.getPlannedCrop(info.id, now.year + 1) or "")
        if crop ~= nil then
            local b = FOViewPlan.suggest(info, now.year + 1)
            if FOViewPlan.verdict(info, now.year + 1, crop).score < 0 then poor = poor + 1 end
            if b ~= nil and b.index ~= crop.index then differ = differ + 1 end
        end
    end
    local k = s.view.kpis
    out.tiles = tostring(k[1].value == FarmOps.text("ui_year", now.year + 1)) .. tostring(k[2].value == tostring(poor))
        .. tostring(k[3].value == tostring(differ)) .. tostring(k[4].value == FarmOps.text("pln_strict_normal"))
    out.poor, out.differ = poor, differ
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.rows and r.row1 == ",".join(["true"] * 6), "PLAN-240 one row per own field: the crop before, the crop, its verdict, the suggestion, the rule",
      str(r.row1))
check(r.growNote and r.growApply and r.growLabel, "PLAN-241 a field with a crop growing this year gets no suggestion; the card says it grows already",
      f"{r.growNote} {r.growApply} {r.growLabel}")
check(r.before and r.judged, "PLAN-242 the card: the crop before and where it comes from, the crop judged, the rule, the strictness, the verdict",
      " | ".join(r.lines.values()))
check(r.top and "Sugar Beet" in str(r.leftOut) and "Wheat" in str(r.ruledOut) and r.nLines <= 13,
      "PLAN-243 the card lists the three best crops, the crops left out and those the rotation rules out (13 lines at most)",
      f"{r.top} {r.leftOut} {r.ruledOut} {r.nLines}")
check(r.applyOn and r.applied and r.applyOff, "PLAN-245 Apply puts the suggestion into the plan; grayed out when the plan has it",
      f"{r.applyOn} {r.applied} {r.applyOff}")
check(r.poor >= 2 and r.differ >= 2 and r.tiles == "truetruetruetrue",
      "PLAN-246 tiles: the year, To rethink, Better crop possible, the strictness", f"{r.poor} {r.differ} {r.tiles}")

# ---------------------------------------------------------------------------------------------------------------------
# Settings, left-out crops, Clear plan
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local D = FOSettings.byKey
    local function choices(key) return table.concat(D[key].choices, ",") .. "=" .. tostring(D[key].default) .. ":" .. D[key].kind end
    local out = {years = choices("planYears"), rotation = choices("planRotation"), reserve = choices("planReserve"),
                 catch = tostring(D.planCatchCrops.default) .. ":" .. D.planCatchCrops.kind,
                 needs = tostring(D.planForNeeds.default) .. ":" .. D.planForNeeds.kind}
    out.group = true
    for _, key in ipairs(FOViewPlan.SETTING_KEYS) do if D[key].group ~= "plan" then out.group = false end end
    -- the settings are this PC's: a change touches no farm data
    local n = #FOShared.allRecords()
    local old = SPS.set({})
    FOSettings.set("planYears", 3)
    FOSettings.set("planRotation", "strict")
    out.ownPC = #FOShared.allRecords() == n and FarmOps.settings.planYears == 3 and SPS.has(FOSettings.getPath(), "modSettings")
    FOSettings.set("planYears", 5)
    FOSettings.set("planRotation", "normal")
    -- a setting switched off stays off
    local o = SPS.set({planForNeeds = false})
    out.offNeeds = FOViewPlan.planAhead().needs
    local s = SPS.open("settings")
    out.offTile = s.view.kpis[4].value .. "|" .. s.view.kpis[4].sub
    SPS.unset(o)
    s = SPS.open("settings")
    local k = s.view.kpis
    local skipped = 0
    for _, c in ipairs(FOCrops.getPlantable()) do if FOCrops.isSkipped(c) then skipped = skipped + 1 end end
    out.tiles = tostring(k[1].value == FarmOps.text("pln_yearsN", 5)) .. tostring(k[2].value == FarmOps.text("pln_strict_normal"))
        .. tostring(k[3].value == FOSettings.showValue("planMaxShare")) .. tostring(k[4].value == FarmOps.text("ui_on"))
        .. tostring(k[4].sub == FarmOps.text("pln_kpiReserveSub", 10)) .. tostring(k[5].value == tostring(skipped))
    out.onNeeds = FOViewPlan.planAhead().needs
    out.notes = s.view.summary.notes
    -- left-out crops: one row per plantable crop that is not a cover crop, after the settings
    local crops, ok, lastSetting, firstCrop = 0, 0, 0, nil
    for i, row in ipairs(s.rows) do
        if string.sub(row.key, 1, 2) == "c_" then
            crops = crops + 1
            firstCrop = firstCrop or i
            local crop = FOCrops.byName(string.sub(row.key, 3))
            local off = FOCrops.isSkipped(crop)
            if row.cells.name == FarmOps.text("pln_suggestCrop", crop.title) and not crop.isCatchCrop
                and row.cells.value.text == FarmOps.text(off and "pln_leftOut" or "pln_suggested")
                and row.cells.state.text == FarmOps.text("pln_farmSetting") then
                ok = ok + 1
            end
        else
            lastSetting = i
        end
    end
    local want = 0
    for _, c in ipairs(FOCrops.getPlantable()) do if not c.isCatchCrop then want = want + 1 end end
    out.crops = crops .. "/" .. ok .. "/" .. want .. ":" .. tostring(firstCrop ~= nil and lastSetting < firstCrop)
    -- Leave out / Suggest again (the farm's choice, shared), who left it out
    local d = SPS.detail(s, "c_WHEAT")
    out.leaveText = d.actions[1].text
    d.actions[1].run(nil, SPS.ctx())
    local wheat = FOCrops.byName("WHEAT")
    out.left = FOCrops.isSkipped(wheat) and FOShared.get(FOCrops.SKIP_KIND, "WHEAT", 1) ~= nil
    s = SPS.open("settings")
    d = SPS.detail(s, "c_WHEAT")
    out.by = (SPS.line(d, FarmOps.text("pln_leftOutBy")) or {}).value
    out.againText = d.actions[1].text
    d.actions[1].run(nil, SPS.ctx())
    out.back = not FOCrops.isSkipped(wheat)
    s = SPS.open("settings")
    out.noBy = SPS.line(SPS.detail(s, "c_WHEAT"), FarmOps.text("pln_leftOutBy")) == nil
    SPS.unset(old)
    return out
end)()""")
check(r.ownPC and r.group and "(this PC)" in str(r.notes), "PLAN-261 the settings are each player's own (this PC), not the farm's",
      f"{r.ownPC} {r.group}")
check(r.years == "2,3,4,5=5:choice" and r.rotation == "relaxed,normal,strict=normal:choice" and r.catch == "false:bool" and r.needs == "true:bool",
      "PLAN-262 Years to plan 2-5 (5), strictness (Normal), Prefer cover crops (off), own needs (on)",
      f"{r.years} {r.rotation} {r.catch} {r.needs}")
check(r.reserve == "0,5,10,15,20,25,30=10:choice", "PLAN-263 Needs reserve 0 to 30 % in steps of 5, default 10 %", r.reserve)
check(r.offNeeds == 0 and r.onNeeds > 0 and r.offTile == f"{T('ui_off')}|{T('pln_kpiForNeedsSub')}",
      "PLAN-265 a setting switched off stays off (not read as its default)", f"{r.offNeeds} {r.onNeeds} {r.offTile}")
check(r.tiles == "true" * 6, "PLAN-266 tiles: Years to plan, strictness, share limit, own needs (On with the reserve, or Off), Left out", r.tiles)
c_n, c_ok, rest = str(r.crops).split("/")
c_want, c_after = rest.split(":")
check(c_n == c_ok == c_want and c_after == "true", "PLAN-280 below the settings one row per plantable crop that is not a cover crop", r.crops)
check(r.leaveText == T("pln_leaveOut") and r.left and r.againText == T("pln_suggestAgain") and r.back,
      "PLAN-281 Leave out and Suggest again switch the crop for the whole farm (a shared farm entry)", f"{r.left} {r.back}")
check(r.by == "Player One" and r.noBy, "PLAN-282 the card of a left-out crop shows who left it out", str(r.by))

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now().year
    SPS.emptyPlan()
    local out = {}
    -- a left-out crop can still be planned by hand
    local beet = FOCrops.byName("SUGARBEET")
    out.beetSkipped = FOCrops.isSkipped(beet)
    out.byHand = FOShared.request({kind = "plan", fieldId = 6, year = now + 2, crop = "SUGARBEET"}) and FOShared.getPlannedCrop(6, now + 2) == "SUGARBEET"
    -- Clear plan keeps earlier years, the settings and the left-out crops
    SPS.plan(1, now - 1, "BARLEY")
    SPS.plan(2, now + 1, "WHEAT")
    local years = FarmOps.settings.planYears
    FOScreen.open("plan", "settings")
    local s = FOScreen.instance
    local c = SPS.ctx(s.ctx.state)
    s.view.tabAction.run(c)
    out.confirm = c.confirmed
    out.cleared = FOShared.getPlannedCrop(2, now + 1) == nil and FOShared.getPlannedCrop(6, now + 2) == nil
    out.kept = FOShared.getPlannedCrop(1, now - 1) == "BARLEY" and FarmOps.settings.planYears == years and FOCrops.isSkipped(beet)
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.beetSkipped and r.byHand, "PLAN-283 a left-out crop can still be planned by hand", f"{r.beetSkipped} {r.byHand}")
check(r.confirm == T("pln_clearAllConfirm", 2) and r.cleared and r.kept, "PLAN-302 Clear plan keeps earlier years, the settings and the left-out crops",
      f"{r.confirm} {r.cleared} {r.kept}")
lua.execute("FOData.invalidate()")

# ---------------------------------------------------------------------------------------------------------------------
# Suggestions tab: the rows, the tiles, Apply and Apply all (what they say)
# ---------------------------------------------------------------------------------------------------------------------

lua.execute(r"""
-- a multiplayer client for fn (restored after)
function SPS.asClient(fn)
    local mission = g_currentMission
    local isServer = mission.getIsServer
    mission.missionDynamicInfo.isMultiplayer = true
    mission.getIsServer = function() return false end
    sentToServer = {}
    local out = fn()
    mission.getIsServer = isServer
    mission.missionDynamicInfo.isMultiplayer = false
    sentToServer = {}
    return out
end
-- FOShared.request refusing the plan changes of some fields (restored after)
function SPS.refusing(fieldIds, fn)
    local request = FOShared.request
    FOShared.request = function(rec)
        if rec.kind == "plan" and fieldIds[rec.fieldId] then return false end
        return request(rec)
    end
    local out = fn()
    FOShared.request = request
    return out
end
""")

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    SPS.emptyPlan()
    local old = SPS.set({planForNeeds = true, planReserve = 10, planMaxShare = 20})
    local s = SPS.open("suggest")
    local plan = FOViewPlan.planAhead()
    local byKey, limited = {}, 0
    for _, p in ipairs(plan.proposals) do byKey[p.key] = p; if p.limited ~= nil then limited = limited + 1 end end
    local ok, reasons = 0, {}
    for _, row in ipairs(s.view.rows) do
        local p = byKey[row.key]
        local c = row.cells
        local reason = p.reason == "need" and FarmOps.text("pln_forNeed", p.need.title)
            or (p.reason == "share" and FarmOps.text("pln_forShare") or FarmOps.text("pln_forMargin"))
        local badge = p.score <= -2 and "pln_poor" or (p.score < 0 and "pln_fair" or (p.score >= 1 and "pln_good" or "pln_ok"))
        if c.field == FOFields.displayName(p.info) and c.year == FarmOps.text("ui_yearShort", p.year) and c.crop.text == p.crop.title
            and c.reason.text == reason and c.perHa == FarmOps.formatMoney(p.perHa) and c.total.text == FarmOps.formatMoney(p.perHa * p.info.areaHa)
            and c.rotation.text == FarmOps.text(badge) then
            ok = ok + 1
        end
        reasons[p.reason] = true
    end
    local out = {rows = #s.view.rows, props = #plan.proposals, ok = ok, need = reasons.need == true, margin = reasons.margin == true,
                 share = reasons.share == true}
    -- the tiles
    local skipped = 0
    for _, c in ipairs(FOCrops.getPlantable()) do if FOCrops.isSkipped(c) then skipped = skipped + 1 end end
    local k = s.view.kpis
    out.tiles = {k[1].value == tostring(#plan.proposals), k[1].sub == FarmOps.text("pln_kpiAheadSub", plan.years),
                 k[2].value == plan.covered .. " / " .. plan.needs, k[2].open.module .. "/" .. k[2].open.tab == "plan/demand",
                 k[3].value == FarmOps.text("adv_planHowMargin"), k[4].value == tostring(skipped),
                 k[5].value == FOSettings.showValue("planMaxShare"), k[5].sub == FarmOps.text("pln_kpiShareSub", limited),
                 k[5].open.module .. "/" .. k[5].open.tab == "plan/settings", limited > 0}
    for i, v in ipairs(out.tiles) do out.tiles[i] = tostring(v) end
    out.tiles = table.concat(out.tiles, ",")
    SPS.set({planForNeeds = false})
    s = SPS.open("suggest")
    out.needsOff = s.view.kpis[2].value .. "|" .. s.view.kpis[2].sub
    SPS.set({planForNeeds = true, planMaxShare = 0})
    s = SPS.open("suggest")
    out.shareOff = s.view.kpis[5].value .. "|" .. s.view.kpis[5].sub
    SPS.unset(old)
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.rows == r.props and r.ok == r.rows and r.need and r.margin and r.share,
      "PLAN-200 one row per proposal: field, year, crop, what it is grown for (own use, best margin, spread), value per ha and for the field, badge",
      f"{r.ok}/{r.rows}/{r.props} {r.need} {r.margin} {r.share}")
check(r.tiles == ",".join(["true"] * 10) and r.needsOff == f"-|{T('pln_kpiNeedsOff')}" and r.shareOff == f"{T('ui_off')}|{T('pln_kpiShareOff')}",
      "PLAN-203 tiles: Suggestions, Farm's own needs (opens Demand), How, Left out, Crop share limit (moved; opens Settings)",
      f"{r.tiles} {r.needsOff} {r.shareOff}")

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    SPS.emptyPlan()
    local old = SPS.set({planMaxShare = 0})
    local out = {}
    -- Apply on a card: which field, year and crop, and how many more Apply all would take
    local s = SPS.open("suggest")
    local row = s.view.rows[1]
    local p
    for _, x in ipairs(FOViewPlan.planAhead().proposals) do if x.key == row.key then p = x end end
    local c = SPS.ctx()
    s.view.detail(row, s.ctx).actions[1].run(nil, c)
    out.applied = c.toasts[1].text == FarmOps.text("pln_applied", FOFields.displayName(p.info), FarmOps.text("ui_year", p.year), p.crop.title)
        .. "  ·  " .. FarmOps.text("pln_appliedMore", #s.view.rows - 1) and c.toasts[1].color == "good"
        and FOShared.getPlannedCrop(p.info.id, p.year) == p.crop.name
    -- Apply all: confirm with the count, then how many went in
    SPS.emptyPlan()
    s = SPS.open("suggest")
    local n = #s.view.rows
    c = SPS.ctx()
    s.view.tabAction.run(c)
    out.all = c.confirmed == FarmOps.text("pln_applyAllConfirm", n) and c.toasts[#c.toasts].text == FarmOps.text("pln_appliedAll", n)
        and c.toasts[#c.toasts].color == "good"
    -- some refused: only the accepted ones count, in the warning color
    SPS.emptyPlan()
    s = SPS.open("suggest")
    local refused, fields = 0, {}
    local first = s.view.rows[1]
    local firstField
    for _, x in ipairs(FOViewPlan.planAhead().proposals) do if x.key == first.key then firstField = x.info.id end end
    fields[firstField] = true
    for _, x in ipairs(FOViewPlan.planAhead().proposals) do if x.info.id == firstField then refused = refused + 1 end end
    c = SPS.ctx()
    SPS.refusing(fields, function() s.view.tabAction.run(c) end)
    out.some = c.toasts[#c.toasts].text == FarmOps.text("pln_appliedAll", n - refused) and c.toasts[#c.toasts].color == "warn"
        and refused > 0 and refused < n
    -- all refused: Not allowed
    SPS.emptyPlan()
    s = SPS.open("suggest")
    local every = {}
    for _, info in ipairs(FOFields.getOwn()) do every[info.id] = true end
    c = SPS.ctx()
    SPS.refusing(every, function() s.view.tabAction.run(c) end)
    out.none = c.toasts[#c.toasts].text == FarmOps.text("ui_notAllowed") and c.toasts[#c.toasts].color == "bad"
    -- a client: Sent to the server
    SPS.emptyPlan()
    s = SPS.open("suggest")
    c = SPS.ctx()
    out.sent = SPS.asClient(function()
        s.view.tabAction.run(c)
        return #sentToServer
    end)
    out.client = c.toasts[#c.toasts].text == FarmOps.text("ui_sent") and out.sent == n
    SPS.unset(old)
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.applied, "PLAN-208 Apply says which field, year and crop went into the plan, and how many more Apply all would take", str(r.applied))
check(r.all, "PLAN-210 Apply all asks to confirm with the count, then puts every proposal into the plan", str(r.all))
check(r.some and r.none and r.client,
      "PLAN-213 Apply all counts only accepted suggestions (warning color when some were refused, Not allowed when none); a client says Sent",
      f"{r.some} {r.none} {r.client} {r.sent}")

# ---------------------------------------------------------------------------------------------------------------------
# Settings tab rows, Clear plan's messages, the Why tiles in the current year
# ---------------------------------------------------------------------------------------------------------------------

r = lua.eval(r"""(function()
    local out = {}
    local old = SPS.set({})
    local s = SPS.open("settings")
    local function rowsText()
        local t = {}
        for i, key in ipairs(FOViewPlan.SETTING_KEYS) do
            local row = s.view.rows[i]
            t[#t + 1] = row.key .. "=" .. row.cells.value.text .. ":" .. row.cells.state.text
        end
        return table.concat(t, "|")
    end
    local want = {}
    for _, key in ipairs(FOViewPlan.SETTING_KEYS) do
        want[#want + 1] = "s_" .. key .. "=" .. FOSettings.showValue(key) .. ":" .. FarmOps.text("wrk_setDefault")
    end
    out.defaults = rowsText() == table.concat(want, "|")
    -- the card steps the share limit through its choices; the row then says changed
    local seq = {FOSettings.get("planMaxShare")}
    for i = 1, 2 do
        local d = s.view.detail(SPS.row(s, "s_planMaxShare"), s.ctx)
        d.actions[1].run(nil, SPS.ctx())
        seq[#seq + 1] = FOSettings.get("planMaxShare")
        s = SPS.open("settings")
    end
    out.seq = table.concat(seq, ",")
    out.changed = SPS.row(s, "s_planMaxShare").cells.state.text == FarmOps.text("wrk_setChanged")
    local d = FOSettings.byKey.planMaxShare
    out.choices = table.concat(d.choices, ",") .. "=" .. tostring(d.default)
    FOSettings.set("planMaxShare", 0)
    out.offText = FOSettings.showValue("planMaxShare")
    FOSettings.set("planMaxShare", 35)
    FOSettings.set("planMaxShare", 60)
    out.sixty = FOSettings.showValue("planMaxShare")
    FOSettings.set("planMaxShare", 35)
    SPS.unset(old)
    return out
end)()""")
check(r.defaults and r.seq == "35,40,50" and r.changed,
      "PLAN-260 the settings rows show each value and whether it is changed; a setting's card steps through its choices",
      f"{r.defaults} {r.seq} {r.changed}")
check(r.choices == "0,20,25,30,35,40,50,60=35" and r.offText == T("ui_off") and r.sixty == "60 %",
      "PLAN-264 Crop share limit: Off, 20, 25, 30, 35, 40, 50 or 60 %, default 35 %; Off reads Off", f"{r.choices} {r.offText} {r.sixty}")

r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now().year
    SPS.emptyPlan()
    local out = {}
    -- a plan entry on a field the farm doesn't own is not counted (and not touched)
    SPS.plan(1, now, "WHEAT"); SPS.plan(2, now + 1, "BARLEY"); SPS.plan(3, now + 2, "CANOLA"); SPS.plan(7, now + 1, "WHEAT")
    local s = SPS.open("settings")
    local c = SPS.ctx()
    s.view.tabAction.run(c)
    out.confirm = c.confirmed == FarmOps.text("pln_clearAllConfirm", 3)
    out.cleared = c.toasts[1].text == FarmOps.text("pln_clearedAll") and FOShared.getPlannedCrop(1, now) == nil
        and FOShared.plans[1][7][now + 1] == "WHEAT"
    -- one change refused: Not allowed
    SPS.plan(1, now, "WHEAT"); SPS.plan(2, now + 1, "BARLEY")
    s = SPS.open("settings")
    c = SPS.ctx()
    SPS.refusing({[2] = true}, function() s.view.tabAction.run(c) end)
    out.refused = c.toasts[#c.toasts].text == FarmOps.text("ui_notAllowed") and c.toasts[#c.toasts].color == "bad"
        and FOShared.getPlannedCrop(1, now) == nil
    -- a client: Sent to the server
    SPS.plan(3, now + 1, "WHEAT")
    s = SPS.open("settings")
    c = SPS.ctx()
    SPS.asClient(function() s.view.tabAction.run(c) end)
    out.client = c.toasts[#c.toasts].text == FarmOps.text("ui_sent")
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.confirm and r.cleared, "PLAN-304 Clear plan confirms with the number of crops planned on the farm's own fields and clears them",
      f"{r.confirm} {r.cleared}")
check(r.cleared and r.refused and r.client, "PLAN-305 Clear plan says empty only when every change was taken, Not allowed otherwise; a client says Sent",
      f"{r.cleared} {r.refused} {r.client}")

# PLAN-246: in the current year a growing crop below OK counts as To rethink (field 4: sugar beet after sugar beet)
r = lua.eval(r"""(function()
    local saved = SPS.copyPlans()
    local now = FarmOps.now().year
    SPS.emptyPlan()
    local s = SPS.open("why", 1)
    local poor, growingPoor = 0, 0
    for _, info in ipairs(FOFields.getOwn()) do
        local crop = FOCrops.byName(FOShared.getPlannedCrop(info.id, now) or "") or info.crop
        if crop ~= nil and FOViewPlan.verdict(info, now, crop).score < 0 then
            poor = poor + 1
            if FOShared.getPlannedCrop(info.id, now) == nil then growingPoor = growingPoor + 1 end
        end
    end
    local out = {tile = s.view.kpis[2].value, poor = poor, growingPoor = growingPoor,
                 f4 = FOViewPlan.verdict(FOFields.byId(4), now, FOFields.byId(4).crop).score}
    SPS.restorePlans(saved)
    return out
end)()""")
check(r.growingPoor > 0 and r.f4 < 0 and r.tile == str(r.poor),
      "PLAN-246 To rethink counts planned crops below OK and, in the current year, growing crops below OK", f"{r.tile} {r.poor} {r.growingPoor}")
lua.execute("FOData.invalidate()")
