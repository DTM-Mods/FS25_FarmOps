# Calendar > My fields explains its strip (asked by a player, 1.3.3.2): the legend on the side card and the summary,
# with this language's letters; the Legend tile shows the same letters as the cells. Runs inside tests/test_offline.py.

out = lua.eval("""(function()
    local T = FarmOps.text
    FOScreen.open("calendar", "fields")
    local s = FOScreen.instance
    local view = s.view
    local d = view.detail(view.rows[1], s.ctx)
    local sow, harvest = T("cal_letterSow"), T("cal_letterHarvest")
    return {legend = T("cal_legendFields", sow, harvest, sow, harvest), summary = view.summary and view.summary.notes or "",
            card = d and d.notes or "", tile = view.kpis[2].value, letters = sow .. "  ·  " .. harvest}
end)()""")
check(out.summary == out.legend, "CAL-023 My fields: the summary explains the strip", out.summary)
check(out.card.endswith(out.legend), "CAL-024 My fields: a field's card ends with the legend", out.card[-120:])
check(out.tile == out.letters, "CAL-025 Calendar: the Legend tile shows this language's letters", out.tile)
