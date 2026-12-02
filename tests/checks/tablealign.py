# Table text is centered: headings and the text in the cells (CORE-065, user's pick in 1.3.4.0). Runs inside
# tests/test_offline.py (globals: lua, check, inspect, lua_table, g, ROOT).

out = lua.eval("""(function()
    local out = {heads = 0, headsCentered = 0, cells = 0, cellsCentered = 0}
    -- Crop plan > Demand has left- and right-aligned columns of its own
    FOScreen.open("plan", "demand")
    local s = FOScreen.instance
    for i, item in ipairs(s.layout or {}) do
        local head = s["head" .. i]
        if head ~= nil then
            out.heads = out.heads + 1
            if head.textAlignment == RenderText.ALIGN_CENTER then out.headsCentered = out.headsCentered + 1 end
        end
    end
    -- a row laid out with stand-in text elements that start left-aligned
    local function el() return {textAlignment = RenderText.ALIGN_LEFT, setSize = function() end, setPosition = function() end} end
    local els = {}
    for i = 1, 8 do els["rowC" .. i] = el() end
    for i = 1, 2 do els["rowB" .. i .. "Bg"] = el(); els["rowB" .. i .. "Text"] = el() end
    for i = 1, 2 do els["rowG" .. i .. "Bg"] = el(); els["rowG" .. i .. "Text"] = el() end
    s:applyRowLayout({}, els)
    for _, item in ipairs(s.layout or {}) do
        if item.kind == "text" then
            out.cells = out.cells + 1
            if els["rowC" .. item.slot].textAlignment == RenderText.ALIGN_CENTER then out.cellsCentered = out.cellsCentered + 1 end
        end
    end
    return out
end)()""")
check(out.heads > 0 and out.headsCentered == out.heads, "CORE-065 table headings are centered", f"{out.headsCentered}/{out.heads}")
check(out.cells > 0 and out.cellsCentered == out.cells, "CORE-065 the text in the table's cells is centered, also in right-aligned columns",
      f"{out.cellsCentered}/{out.cells}")
