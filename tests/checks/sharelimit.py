# Checks of the crop share limit and the needs reserve (1.3.3.0) in Crop plan > Suggestions (FOViewPlan.planAhead).
# Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

def plan_with(share, reserve, needs=True):
    lua.execute(f"FarmOps.settings.planMaxShare = {share}; FarmOps.settings.planReserve = {reserve}; "
                f"FarmOps.settings.planForNeeds = {'true' if needs else 'false'}; FOData.invalidate()")
    return lua.eval("FOViewPlan.planAhead()")


# per year: land of each crop (planned / growing + proposals), how many fields each crop got by margin, and the base
# (planned, growing, needs) it had before; a crop over the limit with two or more margin fields, or with one on top of
# a base, broke it (a crop's first field may go over on its own)
OVER = """(function(plan, cap)
    local now = FarmOps.now()
    local fields = FOFields.getOwn()
    local total = 0
    for _, info in ipairs(fields) do total = total + info.areaHa end
    local over = 0
    for year = now.year, now.year + plan.years - 1 do
        local base, byMargin, land = {}, {}, {}
        for _, info in ipairs(fields) do
            local name = FOShared.getPlannedCrop(info.id, year)
            local fixed = name ~= nil and FOCrops.byName(name) or nil
            if fixed == nil and year == now.year and info.crop ~= nil and info.growthKind ~= "harvested"
                and info.growthKind ~= "withered" and info.growthKind ~= "empty" then
                fixed = info.crop
            end
            if fixed ~= nil then
                base[fixed.index] = (base[fixed.index] or 0) + info.areaHa
            end
        end
        for _, p in ipairs(plan.proposals) do
            if p.year == year then
                local i = p.crop.index
                if p.reason == "need" then
                    base[i] = (base[i] or 0) + p.info.areaHa
                else
                    land[i] = (land[i] or 0) + p.info.areaHa
                    byMargin[i] = (byMargin[i] or 0) + 1
                end
            end
        end
        for i, n in pairs(byMargin) do
            local share = ((base[i] or 0) + land[i]) / total
            if share > cap + 1e-9 and (n >= 2 or (base[i] or 0) > 0) then
                over = over + 1
            end
        end
    end
    return {over = over, total = total}
end)"""

off = plan_with(0, 0)
off_share = sum(1 for i in range(len(off.proposals)) if off.proposals[i + 1].reason == "share")
check(off.maxShare is None and off_share == 0, "PLAN-187 share limit off: no proposal is moved", str(off_share))

# (the check below bites: without the limit the fakes' plan puts one crop on more than 20 % of the land)
check(lua.eval(OVER)(off, 0.2).over > 0, "without a share limit some crop goes over 20 % (the check can fail)")

for cap in (35, 20):
    plan = plan_with(cap, 10)
    props = [plan.proposals[i + 1] for i in range(len(plan.proposals))]
    check(len(props) == len(off.proposals), f"PLAN-188 share limit {cap} %: still one proposal per open year",
          f"{len(props)} vs {len(off.proposals)}")
    moved = [p for p in props if p.reason == "share"]
    if cap == 20:
        check(len(moved) > 0, "PLAN-183 share limit 20 %: some proposals move to another crop", str(len(moved)))
    bad = [p for p in moved if p.limited is None or p.limited.crop == p.crop or p.limited.share <= cap / 100]
    check(not bad, f"PLAN-189 share limit {cap} %: a moved proposal names the better crop and its share over the limit",
          str(len(bad)))
    res = lua.eval(OVER)(plan, cap / 100)
    # (when no crop fits a field the best one stays: the fakes always have one that fits)
    check(res.over == 0, f"PLAN-180 share limit {cap} %: no crop picked by margin goes over the limit", str(res.over))

# the needs reserve: a bigger reserve never plans fewer fields for the farm's needs
small = plan_with(0, 0)
big = plan_with(0, 30)
n_small = sum(1 for i in range(len(small.proposals)) if small.proposals[i + 1].reason == "need")
n_big = sum(1 for i in range(len(big.proposals)) if big.proposals[i + 1].reason == "need")
check(n_big >= n_small and abs(big.reserve - 0.3) < 1e-9, "PLAN-168 a bigger needs reserve plans at least as many need fields",
      f"{n_small} -> {n_big}")

# the settings: two new rows, Off shows as Off, the tiles
lua.execute("FarmOps.settings.planMaxShare = 35; FarmOps.settings.planReserve = 10; FarmOps.settings.planForNeeds = true; "
            "FOData.invalidate()")
rows = lua.eval("""(function()
    FOScreen.open("plan", "settings")
    local keys = {}
    for _, row in ipairs(FOScreen.instance.view.rows or {}) do keys[row.key] = true end
    return (keys.s_planMaxShare and 1 or 0) + (keys.s_planReserve and 1 or 0)
end)()""")
check(rows == 2, "PLAN-260 Crop plan > Settings lists the share limit and the reserve", str(rows))
shown = lua.eval("""(function()
    FarmOps.settings.planMaxShare = 0
    local a = FOSettings.showValue("planMaxShare")
    FarmOps.settings.planMaxShare = 35
    return a .. "|" .. FOSettings.showValue("planMaxShare") .. "|" .. FOSettings.showValue("planReserve")
end)()""")
check(shown == lua.eval('FarmOps.text("ui_off")') + "|35 %|10 %", "PLAN-264 share limit Off / 35 %, reserve 10 %", shown)
tile = lua.eval("""(function()
    FOScreen.open("plan", "suggest")
    local kpis = FOScreen.instance.view.kpis or {}
    return kpis[5] and kpis[5].label or ""
end)()""")
check(tile == lua.eval('FarmOps.text("set_planMaxShare")'), "PLAN-203 Suggestions shows the share limit tile", tile)
lua.execute("FOData.invalidate()")
