# Limits and thresholds across modules that the area files only touched in passing: the activity log's size, the
# server logs' batches and the money log's sizes (docs/specs/core.md), the smallest drawn areas and the soil sample
# grid (map.md), the short amounts of the contracts chart (contracts.md) and the rounding rest of a day's finance
# statistics (economy.md). Runs inside tests/test_offline.py with its globals (lua, check, ...); every block puts back
# what it changes.


def _spec_limits():
    def run(code):
        return lua.eval("(function() " + code + " end)()")

    T = lambda key, *a: lua.eval("FarmOps.text")(key, *a)

    # CORE-213: the activity log keeps the 200 newest lines, newest first
    out = run(r"""
        local saved = FOHistory.activity
        FOHistory.activity = {}
        for i = 1, 205 do FOHistory.addActivity("spec line " .. i, "info") end
        local r = {n = #FOHistory.activity, first = FOHistory.activity[1].text,
                   last = FOHistory.activity[#FOHistory.activity].text}
        FOHistory.activity = saved
        return r
    """)
    check(out.n == 200 and out.first == "spec line 205" and out.last == "spec line 6",
          "CORE-213 the activity log keeps the 200 newest lines, newest first", f"{out.n} {out.first} {out.last}")

    # CORE-204: the server answers with at most 400 entries or about 48,000 characters; the next request gets the rest
    out = run(r"""
        local name = "specLimitBatch"
        FOServerLog.register(name, {max = 1000})
        for i = 1, 450 do FOServerLog.append(name, 1, {v = i}) end
        local a, moreA = FOServerLog.entriesAfter(name, 1, 0)
        local b, moreB = FOServerLog.entriesAfter(name, 1, a[#a].seq)
        FOServerLog.logs[name] = nil
        -- long texts: the batch stops once it holds 48,000 characters
        local long = string.rep("x", 1000)
        for i = 1, 60 do FOServerLog.append(name, 1, {t = long}) end
        local c, moreC = FOServerLog.entriesAfter(name, 1, 0)
        local bytes, before = 0, 0
        for i, e in ipairs(c) do
            local n = #FOServerLog.encodeEntry(e)
            bytes = bytes + n
            if i < #c then before = before + n end
        end
        FOServerLog.logs[name] = nil
        FOServerLog.defs[name] = nil
        return {a = #a, moreA = moreA, aLast = a[#a].v, b = #b, moreB = moreB, bFirst = b[1].v,
                c = #c, moreC = moreC, bytes = bytes, before = before}
    """)
    check(out.a == 400 and out.moreA and out.aLast == 400 and out.b == 50 and not out.moreB and out.bFirst == 401,
          "CORE-204 a request gets at most 400 entries; the next request picks up the rest",
          f"{out.a} {out.moreA} {out.aLast} | {out.b} {out.moreB} {out.bFirst}")
    check(out.c < 60 and out.moreC and out.before < 48000 <= out.bytes,
          "CORE-204 a request stops at about 48,000 characters of entries", f"{out.c} {out.moreC} {out.before} {out.bytes}")

    # CORE-205: the money log keeps 3,000 entries and 120 monthly summaries per farm (the newest)
    out = run(r"""
        local farm = 9
        for i = 1, 3005 do FOServerLog.append(FOMoneyLog.LOG, farm, {a = i, s = "other", y = 1, p = 1, d = 1, h = 1, n = 1}) end
        for i = 1, 125 do FOServerLog.append(FOMoneyLog.MONTHS, farm, {y = 1 + math.floor((i - 1) / 12), p = (i - 1) % 12 + 1}) end
        local raw, months = FOServerLog.get(FOMoneyLog.LOG, farm), FOServerLog.get(FOMoneyLog.MONTHS, farm)
        local r = {raw = #raw, rawFirst = raw[1].a, months = #months, monthsFirst = months[1].seq}
        FOServerLog.logs[FOMoneyLog.LOG][farm] = nil
        FOServerLog.logs[FOMoneyLog.MONTHS][farm] = nil
        return r
    """)
    check(out.raw == 3000 and out.rawFirst == 6, "CORE-205 the money log keeps the newest 3,000 entries per farm",
          f"{out.raw} {out.rawFirst}")
    check(out.months == 120 and out.monthsFirst == 6, "CORE-205 the money log keeps the newest 120 monthly summaries per farm",
          f"{out.months} {out.monthsFirst}")

    # MAP-189: the smallest shapes: an own field 100 m², an excluded area 4 m²
    out = run(r"""
        local A = FOFieldAreas
        local function square(x, z, side) return {{x, z}, {x + side, z}, {x + side, z + side}, {x, z + side}} end
        local _, fieldSmall = A.checkOwnField(1, square(300, 75, 9.9), "spec")
        local _, fieldBig = A.checkOwnField(1, square(300, 75, 10.1), "spec")
        local _, exclSmall = A.checkExclusion(1, 3, square(-125, 65, 1.9), "spec")
        local _, exclBig = A.checkExclusion(1, 3, square(-125, 65, 2.1), "spec")
        return {fieldSmall = tostring(fieldSmall), fieldBig = tostring(fieldBig), exclSmall = tostring(exclSmall),
                exclBig = tostring(exclBig)}
    """)
    check(out.fieldSmall == "area_errSmall" and out.fieldBig != "area_errSmall",
          "MAP-189 an own field needs at least 100 m²", f"{out.fieldSmall} {out.fieldBig}")
    check(out.exclSmall == "area_errSmall" and out.exclBig != "area_errSmall",
          "MAP-189 an excluded area needs at least 4 m²", f"{out.exclSmall} {out.exclBig}")
    check(T("area_errSmall") == "That area is too small.", "MAP-189 a smaller shape is refused as too small",
          T("area_errSmall"))

    # MAP-127: the sample state is counted over 13 x 13 points of the field's bounds, 9 x 9 per part of a merged field
    out = run(r"""
        if FOPF.get() == nil then return {pf = false} end
        local outlines = FOMapLayers.outlinesOf
        local square = {{0, 0}, {100, 0}, {100, 100}, {0, 100}}
        local triangle = {{0, 0}, {100, 0}, {100, 100}}
        local other = {{200, 0}, {300, 0}, {300, 100}, {200, 100}}
        local function count(polys, id)
            FOMapLayers.outlinesOf = function() return polys end
            FOPF.sampleCache[id] = nil
            local st = FOPF.sampleState({id = id, x = 50, z = 50})
            FOPF.sampleCache[id] = nil
            return st ~= nil and st.points or -1
        end
        local r = {pf = true, one = count({square}, "specLimits1"), tri = count({triangle}, "specLimits2"),
                   merged = count({square, other}, "specLimits3"), none = count({}, "specLimits4")}
        FOMapLayers.outlinesOf = outlines
        return r
    """)
    check(out.pf and out.one == 169 and out.merged == 162 and 0 < out.tri < 169 and out.none == 1,
          "MAP-127 sample state: 13 x 13 points in the field's bounds that are inside it, 9 x 9 per part of a merged "
          "field, else the field's center", f"{out.pf} {out.one} {out.merged} {out.tri} {out.none}")

    # CON-083: the contracts chart's short amounts
    out = run(r"""
        local view
        for _, tab in ipairs(FarmOps.getModule("contracts").tabs) do
            if tab.id == "profit" then
                local c = {state = {mode = 2}, now = FarmOps.now(), farmId = FarmOps.getFarmId(), refresh = function() end}
                FOData.invalidate()
                view = tab.build(c)
            end
        end
        if view == nil or view.chart == nil then return {ok = false} end
        local f = view.chart.format
        return {ok = true, s = table.concat({f(999.4), f(1234), f(9999), f(10000), f(12345), f(-12345), f(999999),
                                             f(1234567)}, "|")}
    """)
    check(out.ok and out.s == "999|1.2k|10.0k|10k|12k|-12k|1000k|1.2M",
          "CON-083 chart amounts: whole under 1,000, 1.2k from 1,000, 12k from 10,000, 1.2M from 1,000,000",
          f"{out.ok} {out.s}")

    # ECO-045: a day's rounding rest (income up to 0.5, costs down to -0.5) counts as no money
    out = run(r"""
        local hist = FarmOps.getFarm().stats.financesHistory
        table.insert(hist, 1, {harvestIncome = 3, missionIncome = 0.4, purchaseFuel = -3, purchaseSeeds = -0.4})
        FOData.invalidate()
        local function find(sign, name)
            for _, e in ipairs(FOEconomy.getCategories(sign)) do
                if e.name == name then return e.values[1] or 0 end
            end
            return 0
        end
        local r = {inc = find(1, "harvestIncome"), incRest = find(1, "missionIncome"), cost = find(-1, "purchaseFuel"),
                   costRest = find(-1, "purchaseSeeds")}
        table.remove(hist, 1)
        FOData.invalidate()
        return r
    """)
    check(out.inc == 3 and out.incRest == 0 and out.cost == -3 and out.costRest == 0,
          "ECO-045 a day's income of 0.5 or less and cost of -0.5 or more count as no money",
          f"{out.inc} {out.incRest} {out.cost} {out.costRest}")


_spec_limits()
