# Settings > Integrations names mods by their title only, never the modder or the mod group (SET-083, ModHub's rule).
# Runs inside tests/test_offline.py.

out = lua.eval("""(function()
    local out = {rows = 0, plain = 0, cards = 0, plainCards = 0}
    -- every known mod counts as active here, so the group's own mods are listed too
    local getKnown = FOIntegrations.getKnown
    FOIntegrations.getKnown = function()
        local list = getKnown()
        for _, k in ipairs(list) do k.active = true end
        return list
    end
    FOScreen.open("settings", "integrations")
    local s = FOScreen.instance
    local titles = {}
    for _, k in ipairs(FOIntegrations.getKnown()) do titles["int_" .. k.id] = k.title end
    for _, row in ipairs(s.view.rows) do
        local title = titles[row.key]
        if title ~= nil then
            out.rows = out.rows + 1
            if row.cells.name == title then out.plain = out.plain + 1 end
            local d = s.view.detail(row, s.ctx)
            out.cards = out.cards + 1
            local clean = d.sub == FarmOps.text("set_intSub")
            -- (a mod's own file name or title may hold the group's name, e.g. FS25_DigitalDTM: that is the mod's name)
            for _, line in ipairs(d.lines or {}) do
                if string.find(tostring(line.label), "DTM", 1, true) then clean = false end
            end
            if clean then out.plainCards = out.plainCards + 1 end
        end
    end
    FOIntegrations.getKnown = getKnown
    return out
end)()""")
check(out.rows > 0 and out.plain == out.rows, "SET-083 Integrations lists each known mod by its title only", f"{out.plain}/{out.rows}")
check(out.cards > 0 and out.plainCards == out.cards, "SET-083 no Integrations card names the modder or the mod group",
      f"{out.plainCards}/{out.cards}")
