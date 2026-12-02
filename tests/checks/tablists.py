# Each module has the tabs its spec lists, in that order (docs/specs/<area>.md, the "<module> has the tabs ..."
# requirements). Runs inside tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

TABS = {
    "HOME-001": ("home", ["overview", "start", "todo", "notifications", "activity", "statistics", "goals", "search"]),
    "MAP-001": ("map", ["crops", "growth", "soil", "farmlands", "machines", "pins", "areas", "objects"]),
    "CAL-001": ("calendar", ["crops", "fields", "month", "year", "schedule", "weather"]),
    "FLD-001": ("fields", ["list", "soil", "history", "farmlands", "analysis"]),
    "WORK-001": ("work", ["list", "bytype", "schedule", "plan", "history", "rules", "inputs"]),
    "ANIM-002": ("animals", ["barns", "herds", "feed", "products", "breeding", "productivity", "history", "planner"]),
    "PROD-002": ("production", ["plants", "recipes", "stock", "profit", "chains", "analysis"]),
    "STOR-002": ("storage", ["goods", "locations", "bunkers", "objects", "tanks", "history", "forecast"]),
    "MACH-002": ("machines", ["fleet", "availability", "location", "attention", "service", "helpers", "history", "costs"]),
    "MP-001": ("multiplayer", ["players", "farms", "tasks", "activity", "roles", "admin"]),
}

tab_ids = lua.eval("""(function(id)
    local m = FarmOps.getModule(id)
    local out = {}
    for _, tab in ipairs(m and m.tabs or {}) do table.insert(out, tab.id) end
    return table.concat(out, " ")
end)""")
for req, (module, wanted) in TABS.items():
    got = tab_ids(module)
    check(got == " ".join(wanted), f"{req} {module} has its tabs in the spec's order", got)
