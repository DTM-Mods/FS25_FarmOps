# Window checks that belong to no single module (run inside tests/test_offline.py with its globals).

# a summary tile with `open` is clickable: Home > Overview's farm health tile goes to Reports > Health
clicked = lua.eval("""(function()
    FOScreen.open("home", "overview")
    local screen = FOScreen.instance
    local target
    for i = 1, FOLayout.GEO.kpi.count do
        local open = screen.kpiTargets ~= nil and screen.kpiTargets[i] or nil
        if open ~= nil and open.module == "reports" then
            target = i
        end
    end
    if target == nil then
        return "no tile opens reports"
    end
    if screen["kpiButton" .. target] == nil or screen["kpiButton" .. target].visible == false then
        return "the tile's button is hidden"
    end
    screen["onClickKpi" .. target](screen)
    return tostring(screen.module and screen.module.id) .. "/" .. tostring(screen.tab and screen.tab.id)
end)()""")
check(clicked == "reports/health", "HOME-015, CORE-051 a summary tile with open goes to its tab", str(clicked))
