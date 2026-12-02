-- FOViewAreas: the Map tab "Areas" (data: FOFieldAreas). Merged fields, excluded areas, own drawn fields and the
-- fields' notes and labels, on the map.
--   overview   every own field and every entry: excluded areas red, merged fields violet outlines, own fields in their
--              label colour. Click the map (or a legend entry) to select one; its card has the actions. The first
--              three legend entries start a tool.
--   tools      exclude / own field: click the corners on the map; Finish (Enter), Undo (Space), Cancel (X). The first
--              corner of an excluded area picks the field. Merge: click own fields to add or remove them; the first is
--              the lead (its crop plan and work list are used).
-- Map API used (docs/DEV_GUIDE.md "Map tools"): view.map = {layer, fields, legend, legendTitle, pick, onClick, shapes}.
-- The selected entry's shapes are recoloured when its card is built (detail runs on every selection).

local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps
local A = FOFieldAreas

local TOOL_ICON = {merge = "link", exclude = "minus", own = "plus"}
local TOOL_COLOR = {merge = "violet", exclude = "bad", own = "good"}
local MAX_LINES = 13

local function legendSlots()
    local geo = FOLayout ~= nil and FOLayout.GEO or nil
    if geo ~= nil and geo.map ~= nil and geo.map.legend ~= nil then
        return geo.map.legend
    end
    return 18
end

local function fieldKey(id)
    return "f" .. tostring(id)
end

local function toastResult(c, ok, why, doneKey)
    if ok then
        c.toast(F.isMultiplayer() and T("ui_sent") or T(doneKey), "good")
    else
        c.toast(T(why or "ui_notAllowed"), "bad")
    end
end

local function colorName(role)
    return T("area_color_" .. tostring(role or A.COLORS[1]))
end

local function nextColor(role)
    for i, c in ipairs(A.COLORS) do
        if c == role then
            return A.COLORS[i % #A.COLORS + 1]
        end
    end
    return A.COLORS[2]
end

local function gameFieldName(id)
    local info = FOFields.byId(id) or A.getMember(id)
    if info ~= nil then
        return info.leadName or info.name
    end
    return tostring(id)
end

-- the area of one game field after its own exclusions (a merged lead: without its members)
local function ownArea(id)
    local member = A.getMember(id)
    if member ~= nil then
        return member.areaHa or 0, member
    end
    local info = FOFields.byId(id)
    if info == nil then
        return 0, nil
    end
    local ha = info.areaHa or 0
    if info.merged then
        for _, other in ipairs(info.members or {}) do
            local m = other ~= id and A.getMember(other) or nil
            if m ~= nil then
                ha = ha - (m.areaHa or 0)
            end
        end
    end
    return math.max(0, ha), info
end

---------------------------------------------------------------------------------------------------------------------
-- Tool state (ctx.state: tool, points, members, fieldId, mergeGid, notePage, legendPage)
---------------------------------------------------------------------------------------------------------------------

local function resetTool(state)
    state.tool = nil
    state.points = {}
    state.members = {}
    state.fieldId = nil
    state.mergeGid = nil
end

local function startTool(state, tool, fieldId, members, mergeGid)
    resetTool(state)
    state.tool = tool
    state.notePage = nil
    state.fieldId = fieldId
    state.mergeGid = mergeGid
    for _, id in ipairs(members or {}) do
        table.insert(state.members, id)
    end
    return true
end

local function finishDrawing(c)
    local state = c.state
    local tool, fieldId = state.tool, state.fieldId
    local points = A.copyPoints(state.points)
    local farmId = F.getFarmId()
    local ok, reason
    if tool == "exclude" then
        ok, reason = A.checkExclusion(farmId, fieldId, points, nil)
    else
        ok, reason = A.checkOwnField(farmId, points, "-")
    end
    if not ok then
        c.toast(T(reason or "ui_notAllowed"), "bad")
        return false
    end
    local kind = tool == "exclude" and A.KIND_EXCLUDE or A.KIND_FIELD
    local default = T(tool == "exclude" and "area_defaultExclusion" or "area_defaultOwn", #A.list(kind) + 1)
    c.askText(T(tool == "exclude" and "area_askExclusionName" or "area_askOwnName"), default, function(text)
        local name = A.trim(text)
        if name == "" then
            name = default
        end
        local done, why
        if tool == "exclude" then
            done, why = A.addExclusion(fieldId, points, name)
        else
            done, why = A.addOwnField(points, name)
        end
        if done then
            resetTool(c.state)
        end
        toastResult(c, done, why, tool == "exclude" and "area_addedExclusion" or "area_addedOwn")
        return true
    end)
    return false
end

local function finishMerge(c)
    local state = c.state
    local ok, why = A.addMerge(state.members, state.mergeGid)
    if ok then
        resetTool(state)
    end
    toastResult(c, ok, why, "area_addedMerge")
    return true
end

local function unmerge(c, gid, names)
    c.confirm(T("area_confirmUnmerge", names or "?"), function()
        local ok, why = A.removeEntry(A.KIND_MERGE, gid)
        if ok then
            resetTool(c.state)
        end
        toastResult(c, ok, why, "area_removed")
        return true
    end)
    return false
end

local function undoPoint(c)
    table.remove(c.state.points)
    return true
end

local function cancelTool(c)
    resetTool(c.state)
    return true
end

-- a click while drawing: one more corner (true = build again, "draw" = only the card)
local function drawClick(c, x, z)
    local state = c.state
    local farmId = F.getFarmId()
    local points = state.points
    if #points >= A.MAX_POINTS then
        c.toast(T("area_errManyPoints"), "warn")
        return "draw"
    end
    x, z = A.round(x), A.round(z)
    if state.tool == "exclude" and #points == 0 then
        local id = A.fieldIdOf(A.gameFieldAt(x, z))
        if id == nil or not A.farmOwnsField(farmId, id) then
            c.toast(T("area_clickOwnField"), "warn")
            return "draw"
        end
        local changed = state.fieldId ~= id
        state.fieldId = id
        table.insert(points, {x, z})
        return changed or "draw"
    end
    if state.tool == "own" and not A.farmOwnsPoint(farmId, x, z) then
        c.toast(T("area_errNotOwnLand"), "warn")
        return "draw"
    end
    if not A.canAddPoint(points, x, z) then
        c.toast(T("area_errCrossing"), "warn")
        return "draw"
    end
    table.insert(points, {x, z})
    return "draw"
end

local function mergeClick(c, x, z)
    local state = c.state
    local farmId = F.getFarmId()
    local id = A.fieldIdOf(A.gameFieldAt(x, z))
    if id == nil then
        c.toast(T("area_clickField"), "warn")
        return "draw"
    end
    for i, member in ipairs(state.members) do
        if member == id then
            table.remove(state.members, i)
            return true
        end
    end
    if not A.farmOwnsField(farmId, id) then
        c.toast(T("area_errNotOwnField"), "warn")
        return "draw"
    end
    if A.mergeOf(id, farmId, state.mergeGid) ~= nil then
        c.toast(T("area_errAlreadyMerged"), "warn")
        return "draw"
    end
    if #state.members >= A.MAX_MEMBERS then
        c.toast(T("area_errManyFields"), "warn")
        return "draw"
    end
    table.insert(state.members, id)
    return true
end

---------------------------------------------------------------------------------------------------------------------
-- Tool view
---------------------------------------------------------------------------------------------------------------------

local function outline(shapes, id, color)
    local poly = A.fieldPolygon(A.gameField(id))
    if #poly >= 3 then
        table.insert(shapes, {points = poly, color = color, closed = true, vertices = false})
    end
end

local function drawDetail(c)
    local state = c.state
    local tool = state.tool
    local points = state.points
    local lines = {}
    local function line(label, value, color)
        table.insert(lines, {label = label, value = value, color = color})
    end
    local field = state.fieldId ~= nil and A.gameField(state.fieldId) or nil
    if tool == "exclude" then
        line(T("area_lineField"), field ~= nil and F.text("ui_field", gameFieldName(state.fieldId)) or T("area_pickFieldFirst"),
            field ~= nil and "text" or "warn")
    else
        line(T("area_lineLand"), T("area_ownLandOnly"))
    end
    line(T("area_lineCorners"), string.format("%d / %d", #points, A.MAX_POINTS))
    if #points >= 3 then
        local sqm = A.polygonArea(points)
        line(T("area_lineDrawnArea"), F.formatArea(sqm / 10000, 2), "accent")
        if tool == "exclude" and field ~= nil then
            local poly = A.fieldPolygon(field)
            local cut = #poly >= 3 and A.clippedArea(poly, {points}) or sqm
            line(T("area_lineTakesOff"), "-" .. F.formatArea(cut / 10000, 2), "bad")
            local info = FOFields.byId(A.resolveId(state.fieldId))
            if info ~= nil then
                line(T("area_lineFieldAfter"), F.formatArea(math.max(0, (info.areaHa or 0) - cut / 10000), 2))
            end
        end
        if not A.isSimple(points) then
            line(T("area_lineWarning"), T("area_errCrossing"), "bad")
        end
    end
    return {
        title = T("area_tool_" .. tool),
        sub = T("area_drawSub"),
        icon = TOOL_ICON[tool], iconColor = TOOL_COLOR[tool],
        lines = lines,
        notes = T(tool == "exclude" and "area_helpDrawExclude" or "area_helpDrawOwn"),
        actions = {
            {text = T("area_finish"), enabled = #points >= 3, run = function(_, cc) return finishDrawing(cc) end},
            {text = T("area_undo"), enabled = #points > 0, run = function(_, cc) return undoPoint(cc) end},
            {text = T("ui_cancel"), run = function(_, cc) return cancelTool(cc) end},
        },
    }
end

local function mergeDetail(c)
    local state = c.state
    local lines = {}
    local total = 0
    local crops = {}
    for i, id in ipairs(state.members) do
        local ha, info = ownArea(id)
        total = total + ha
        local crop = info ~= nil and info.crop ~= nil and info.crop.title or T("area_noCrop")
        crops[crop] = true
        if #lines < MAX_LINES - 2 then
            table.insert(lines, {label = F.text("ui_field", gameFieldName(id)) .. (i == 1 and ("  (" .. T("area_lead") .. ")") or ""),
                                 value = F.formatArea(ha, 2) .. "  ·  " .. crop, color = i == 1 and "accent" or "text"})
        end
    end
    if #state.members == 0 then
        table.insert(lines, {label = T("area_lineFields"), value = T("area_clickFields"), color = "warn"})
    end
    table.insert(lines, {label = T("area_lineTotal"), value = F.formatArea(total, 2), color = "accent"})
    if F.count(crops) > 1 then
        table.insert(lines, {label = T("area_lineCrops"), value = T("area_cropsDiffer"), color = "warn"})
    end
    local actions = {
        {text = T(state.mergeGid ~= nil and "area_saveMerge" or "area_doMerge"), enabled = #state.members >= 2,
         run = function(_, cc) return finishMerge(cc) end},
    }
    if state.mergeGid ~= nil then
        local gid = state.mergeGid
        table.insert(actions, {text = T("area_unmerge"), run = function(_, cc) return unmerge(cc, gid, nil) end})
    end
    table.insert(actions, {text = T("ui_cancel"), run = function(_, cc) return cancelTool(cc) end})
    return {
        title = T("area_tool_merge"),
        sub = T("area_mergeSub"),
        icon = TOOL_ICON.merge, iconColor = TOOL_COLOR.merge,
        lines = lines,
        notes = T("area_helpMerge"),
        actions = actions,
    }
end

local function buildTool(ctx)
    local state = ctx.state
    local tool = state.tool
    state.points = state.points or {}
    state.members = state.members or {}
    local farmId = F.getFarmId()
    local shapes = {}
    local x, z
    local target = "-"
    if tool == "merge" then
        for _, entry in ipairs(A.list(A.KIND_MERGE)) do
            if entry.gid ~= state.mergeGid then
                for _, id in ipairs(A.parseIds(entry.members) or {}) do
                    outline(shapes, id, "faint")
                end
            end
        end
        for i, id in ipairs(state.members) do
            outline(shapes, id, i == 1 and "accent" or "info")
        end
        local first = state.members[1] ~= nil and FOFields.byId(A.resolveId(state.members[1])) or nil
        if first ~= nil then
            x, z = first.x, first.z
            target = F.text("ui_field", gameFieldName(state.members[1]))
        end
    else
        if tool == "exclude" and state.fieldId ~= nil then
            outline(shapes, state.fieldId, "info")
            for _, entry in ipairs(A.list(A.KIND_EXCLUDE)) do
                if tonumber(entry.field) == state.fieldId then
                    local points = A.decodePoints(entry)
                    if points ~= nil then
                        table.insert(shapes, {points = points, color = "bad", closed = true, vertices = false})
                    end
                end
            end
            local info = FOFields.byId(A.resolveId(state.fieldId))
            if info ~= nil then
                x, z = info.x, info.z
            end
            target = F.text("ui_field", gameFieldName(state.fieldId))
        elseif tool == "own" then
            for _, entry in ipairs(A.list(A.KIND_FIELD)) do
                local points = A.decodePoints(entry)
                if points ~= nil then
                    table.insert(shapes, {points = points, color = "good", closed = true, vertices = false})
                end
            end
            target = T("area_ownLand")
        end
        -- the line being drawn: the same table as the state, so a new corner shows without building again
        table.insert(shapes, {points = state.points, color = "accent", closed = true, vertices = true})
    end
    local legend = {}
    if tool == "merge" then
        table.insert(legend, {text = T(state.mergeGid ~= nil and "area_saveMerge" or "area_doMerge"), color = "good", icon = "check",
            run = function(c) return finishMerge(c) end})
    else
        table.insert(legend, {text = T("area_finish"), color = "good", icon = "check", run = function(c) return finishDrawing(c) end})
        table.insert(legend, {text = T("area_undo"), color = "warn", icon = "back", run = function(c) return undoPoint(c) end})
    end
    table.insert(legend, {text = T("ui_cancel"), color = "bad", icon = "cross", run = function(c) return cancelTool(c) end})
    table.insert(legend, {text = T(tool == "merge" and "area_legClickMerge" or "area_legClickCorner"), color = "dim", icon = "dot"})
    table.insert(legend, {text = T("area_legDrag"), color = "dim", icon = "dot"})
    if tool == "exclude" then
        table.insert(legend, {text = T("area_legField"), color = "info", icon = "round"})
        table.insert(legend, {text = T("area_legExisting"), color = "bad", icon = "round"})
    elseif tool == "own" then
        table.insert(legend, {text = T("area_legOwnLand"), color = "dim", icon = "round"})
    else
        table.insert(legend, {text = T("area_legOtherMerges"), color = "faint", icon = "round"})
    end
    return {
        main = "map",
        kpis = {
            {label = T("area_kpiTool"), value = T("area_tool_" .. tool), sub = T("area_kpiToolSub"), icon = TOOL_ICON[tool],
             color = TOOL_COLOR[tool]},
            {label = T(tool == "merge" and "area_kpiLead" or "area_kpiTarget"), value = target, sub = T("area_kpiTargetSub"), icon = "field"},
            {label = T("area_kpiKeys"), value = T("area_kpiKeysValue"), sub = T("area_kpiKeysSub"), icon = "info", color = "info"},
        },
        columns = {{key = "name", title = T("area_colName")}, {key = "kind", title = T("area_colKind"), kind = "badge", w = 150}},
        rows = {{key = "draw", x = x, z = z, icon = TOOL_ICON[tool],
                 iconColor = TOOL_COLOR[tool], cells = {name = T("area_tool_" .. tool), kind = {text = target, color = "info"}}}},
        sort = {key = "name"},
        map = {
            layer = tool == "own" and "farmlands" or "none",
            fields = "own",
            shapes = shapes,
            legend = legend,
            legendTitle = T("area_tool_" .. tool),
            onClick = function(x2, z2, c)
                if c == nil or c.state == nil or c.state.tool == nil then
                    return nil
                end
                if c.state.tool == "merge" then
                    return mergeClick(c, x2, z2)
                end
                return drawClick(c, x2, z2)
            end,
        },
        detail = function(_, c)
            if c.state.tool == "merge" then
                return mergeDetail(c)
            end
            return drawDetail(c)
        end,
        status = T("area_statusTool"),
    }
end

---------------------------------------------------------------------------------------------------------------------
-- Overview: cards
---------------------------------------------------------------------------------------------------------------------

local function kindOf(info)
    if info.isCustom then
        return T("area_kindOwn"), "good"
    elseif info.merged then
        return T("area_kindMerged"), "violet"
    elseif #(info.exclusions or {}) > 0 then
        return T("area_kindCut"), "bad"
    end
    return T("area_kindField"), "faint"
end

local function noteActions(info)
    local current = info.labelColor or A.COLORS[1]
    local name = FOFields.displayName(info)
    return {
        {text = T("area_editNote"), run = function(_, c)
            c.askText(T("area_askNote", name), info.note or "", function(text)
                local ok, why = A.setNote(info.id, {note = text})
                toastResult(c, ok, why, "area_saved")
                return true
            end)
            return false
        end},
        {text = T("area_editLabel"), run = function(_, c)
            c.askText(T("area_askLabel", name), info.label or "", function(text)
                local ok, why = A.setNote(info.id, {label = text})
                toastResult(c, ok, why, "area_saved")
                return true
            end)
            return false
        end},
        {text = T("area_colorButton", colorName(nextColor(current))), run = function(_, c)
            local ok, why = A.setNote(info.id, {color = nextColor(current)})
            toastResult(c, ok, why, "area_saved")
            return true
        end},
    }
end

local function fieldCard(row, c, info)
    local state = c.state
    local lines = {}
    local function line(label, value, color)
        if #lines < MAX_LINES then
            table.insert(lines, {label = label, value = value, color = color})
        end
    end
    local kind, color = kindOf(info)
    line(T(info.isCustom and "area_lineDrawnArea" or "area_lineGameArea"), F.formatArea(info.areaGrossHa or info.areaHa or 0, 2))
    if (info.excludedHa or 0) > 0 then
        line(T("area_lineExcluded"), "-" .. F.formatArea(info.excludedHa, 2), "bad")
    end
    line(T("area_lineUsedArea"), F.formatArea(info.areaHa or 0, 2), "accent")
    if info.merged then
        line(T("area_lineMembers"), info.memberNames or "-", "violet")
        line(T("area_lineLead"), F.text("ui_field", info.leadName or "?"))
        if info.cropsDiffer then
            line(T("area_lineCrops"), T("area_cropsDiffer"), "warn")
        end
    end
    line(T("area_lineCrop"), info.crop ~= nil and info.crop.title or (info.growthText or "-"))
    if info.label ~= nil then
        line(T("area_lineLabel"), info.label, info.labelColor or A.COLORS[1])
    elseif info.labelColor ~= nil then
        line(T("area_lineLabel"), colorName(info.labelColor), info.labelColor)
    end
    if info.isCustom and info.polygon ~= nil then
        line(T("area_lineCorners"), tostring(#info.polygon))
    end
    local exclusions = info.exclusions or {}
    local free = MAX_LINES - #lines
    local shown = #exclusions <= free and #exclusions or math.max(0, free - 1)
    for i = 1, shown do
        local ex = exclusions[i]
        line(T("area_lineCut", tostring(ex.name or "?")), "-" .. F.formatArea(ex.ha or 0, 2), "bad")
    end
    if shown < #exclusions then
        line(T("area_lineMore"), T("area_moreN", #exclusions - shown), "bad")
    end
    local notes
    if info.note ~= nil then
        notes = T("area_noteText", info.note)
    elseif info.isCustom then
        notes = T("area_helpOwnField")
    elseif info.merged then
        notes = T("area_helpMerged")
    else
        notes = T("area_helpField")
    end
    local actions
    if state.notePage == row.key then
        actions = noteActions(info)
    elseif info.isCustom then
        local gid = info.customGid
        actions = {
            {text = T("area_rename"), run = function(_, cc)
                cc.askText(T("area_askOwnName"), info.name, function(text)
                    local ok, why = A.rename(A.KIND_FIELD, gid, text)
                    toastResult(cc, ok, why, "area_saved")
                    return true
                end)
                return false
            end},
            {text = T("area_delete"), run = function(_, cc)
                cc.confirm(T("area_confirmDeleteOwn", info.name), function()
                    local ok, why = A.removeOwnField(gid)
                    toastResult(cc, ok, why, "area_removed")
                    return true
                end)
                return false
            end},
            {text = T("area_noteAndLabel"), run = function(_, cc) cc.state.notePage = row.key return true end},
        }
    else
        local mergeAction
        if info.merged then
            local members, gid = info.members, info.mergeGid
            mergeAction = {text = T("area_changeMerge"), run = function(_, cc) return startTool(cc.state, "merge", nil, members, gid) end}
        else
            mergeAction = {text = T("area_mergeWith"), run = function(_, cc) return startTool(cc.state, "merge", nil, {info.id}, nil) end}
        end
        actions = {
            {text = T("area_excludeHere"), run = function(_, cc)
                return startTool(cc.state, "exclude", not info.merged and info.id or nil, nil, nil)
            end},
            mergeAction,
            {text = T("area_noteAndLabel"), run = function(_, cc) cc.state.notePage = row.key return true end},
        }
    end
    return {
        title = FOFields.displayName(info),
        sub = info.areaNote or T("area_subPlain"),
        icon = info.merged and "link" or "field",
        iconColor = info.labelColor or (info.isCustom and "good" or nil),
        badge = {text = kind, color = color},
        lines = lines,
        notes = notes,
        actions = actions,
    }
end

local function exclusionCard(row, c, entry)
    local status = A.getStatus("x" .. tostring(entry.gid)) or {}
    local points = status.points or A.decodePoints(entry)
    local fieldId = tonumber(entry.field)
    local leadId = fieldId ~= nil and A.resolveId(fieldId) or nil
    local lines = {
        {label = T("area_lineField"), value = fieldId ~= nil and F.text("ui_field", gameFieldName(fieldId)) or "-"},
        {label = T("area_lineTakesOff"), value = "-" .. F.formatArea(status.ha or 0, 2), color = status.active and "bad" or "faint"},
        {label = T("area_lineDrawnArea"), value = F.formatArea(A.polygonArea(points) / 10000, 2)},
        {label = T("area_lineCorners"), value = tostring(points ~= nil and #points or 0)},
        {label = T("area_lineState"), value = status.active and T("area_active") or T(status.reason or "area_reasonBroken"),
         color = status.active and "good" or "warn"},
    }
    if leadId ~= nil and leadId ~= fieldId then
        table.insert(lines, 2, {label = T("area_lineMergedInto"), value = F.text("ui_field", gameFieldName(leadId)), color = "violet"})
    end
    local gid = entry.gid
    local name = tostring(entry.name or "?")
    return {
        title = name,
        sub = T("area_exclusionSub"),
        icon = "minus", iconColor = "bad",
        badge = {text = T("area_kindExclusion"), color = status.active and "bad" or "faint"},
        lines = lines,
        notes = T("area_helpExclusion"),
        actions = {
            {text = T("area_rename"), run = function(_, cc)
                cc.askText(T("area_askExclusionName"), name, function(text)
                    local ok, why = A.rename(A.KIND_EXCLUDE, gid, text)
                    toastResult(cc, ok, why, "area_saved")
                    return true
                end)
                return false
            end},
            {text = T("area_delete"), run = function(_, cc)
                cc.confirm(T("area_confirmDeleteExclusion", name), function()
                    local ok, why = A.removeEntry(A.KIND_EXCLUDE, gid)
                    toastResult(cc, ok, why, "area_removed")
                    return true
                end)
                return false
            end},
            {text = T("area_showField"), enabled = leadId ~= nil and FOFields.byId(leadId) ~= nil,
             run = function(_, cc) cc.open("map", "areas", fieldKey(leadId)) return false end},
        },
    }
end

-- an entry that does not apply (field sold, ...): why, and delete it
local function inactiveCard(row, c, entry, kind)
    local key = (kind == A.KIND_MERGE and "m" or "c") .. tostring(entry.gid)
    local status = A.getStatus(key) or {}
    local lines = {}
    local title
    if kind == A.KIND_MERGE then
        local names = {}
        for _, id in ipairs(A.parseIds(entry.members) or {}) do
            table.insert(names, gameFieldName(id))
        end
        title = T("area_legMerged", table.concat(names, "+"))
        table.insert(lines, {label = T("area_lineMembers"), value = table.concat(names, " + "), color = "violet"})
    else
        title = tostring(entry.name or "?")
        local points = A.decodePoints(entry)
        table.insert(lines, {label = T("area_lineDrawnArea"), value = F.formatArea(A.polygonArea(points) / 10000, 2)})
    end
    table.insert(lines, {label = T("area_lineState"), value = T(status.reason or "area_reasonBroken"), color = "warn"})
    local gid = entry.gid
    return {
        title = title,
        sub = T("area_inactiveSub"),
        icon = "warn", iconColor = "warn",
        badge = {text = T("area_inactive"), color = "faint"},
        lines = lines,
        notes = T("area_helpInactive"),
        actions = {
            {text = T(kind == A.KIND_MERGE and "area_unmerge" or "area_delete"), run = function(_, cc)
                cc.confirm(T("area_confirmDeleteEntry", title), function()
                    local ok, why
                    if kind == A.KIND_FIELD then
                        ok, why = A.removeOwnField(gid)
                    else
                        ok, why = A.removeEntry(kind, gid)
                    end
                    toastResult(cc, ok, why, "area_removed")
                    return true
                end)
                return false
            end},
        },
    }
end

---------------------------------------------------------------------------------------------------------------------
-- Overview
---------------------------------------------------------------------------------------------------------------------

local function toolLegend()
    return {
        {text = T("area_toolMerge"), color = TOOL_COLOR.merge, icon = TOOL_ICON.merge,
         run = function(c) return startTool(c.state, "merge") end},
        {text = T("area_toolExclude"), color = TOOL_COLOR.exclude, icon = TOOL_ICON.exclude,
         run = function(c) return startTool(c.state, "exclude") end},
        {text = T("area_toolOwn"), color = TOOL_COLOR.own, icon = TOOL_ICON.own,
         run = function(c) return startTool(c.state, "own") end},
    }
end

local function buildOverview(ctx)
    local state = ctx.state
    local farmId = F.getFarmId()
    local rows, shapes, entries, picks = {}, {}, {}, {}
    local cards = {}
    local mergeCount, memberCount, customCount, customHa, noteCount, usedHa, excludedHa = 0, 0, 0, 0, 0, 0, 0
    for _, info in ipairs(FOFields.getOwn(true)) do
        local key = fieldKey(info.id)
        local kind, color = kindOf(info)
        usedHa = usedHa + (info.areaHa or 0)
        excludedHa = excludedHa + (info.excludedHa or 0)
        table.insert(rows, {
            key = key, fieldId = info.id, x = info.x, z = info.z,
            icon = info.merged and "link" or "field", iconColor = info.labelColor or (info.isCustom and "good" or nil),
            cells = {name = FOFields.displayName(info), kind = {text = kind, color = color}, area = F.formatArea(info.areaHa or 0, 2),
                     note = info.note or info.areaNote or ""},
            sort = {name = info.number or 0, area = info.areaHa or 0},
        })
        cards[key] = {kind = "field", id = info.id}
        if info.merged then
            mergeCount = mergeCount + 1
            memberCount = memberCount + #(info.members or {})
            for _, id in ipairs(info.members or {}) do
                local poly = A.fieldPolygon(A.gameField(id))
                if #poly >= 3 then
                    table.insert(shapes, {key = key, base = "violet", points = poly, color = "violet", closed = true, vertices = false})
                end
            end
            table.insert(entries, {key = key, text = T("area_legMerged", info.name), color = "violet", icon = "link"})
        end
        if info.isCustom and info.polygon ~= nil then
            customCount = customCount + 1
            customHa = customHa + (info.areaHa or 0)
            local shape = {key = key, base = info.labelColor or "good", points = info.polygon, color = info.labelColor or "good",
                           closed = true, vertices = false}
            table.insert(shapes, shape)
            table.insert(picks, shape)
            table.insert(entries, {key = key, text = T("area_legOwn", info.name, F.formatArea(info.areaHa or 0, 1)),
                                   color = info.labelColor or "good", icon = "field"})
        end
        if info.note ~= nil or info.label ~= nil then
            noteCount = noteCount + 1
        end
    end
    local exclusionCount = 0
    local exclusionPicks = {}
    for _, entry in ipairs(A.list(A.KIND_EXCLUDE)) do
        local key = "x" .. tostring(entry.gid)
        local status = A.status[key] or {}
        local points = status.points or A.decodePoints(entry)
        local fieldId = tonumber(entry.field)
        local leadId = fieldId ~= nil and A.resolveId(fieldId) or nil
        local x, z
        if points ~= nil then
            x, z = A.insidePoint(points)
        end
        local name = tostring(entry.name or "?")
        local fieldName = fieldId ~= nil and gameFieldName(fieldId) or "-"
        if status.active then
            exclusionCount = exclusionCount + 1
        end
        table.insert(rows, {
            key = key, fieldId = leadId, x = x, z = z, icon = "minus", iconColor = status.active and "bad" or "faint",
            dim = not status.active,
            cells = {name = name, kind = {text = T("area_kindExclusion"), color = status.active and "bad" or "faint"},
                     area = "-" .. F.formatArea(status.ha or 0, 2), note = F.text("ui_field", fieldName)},
            sort = {name = A.CUSTOM_NUMBER * 2 + (tonumber(entry.gid) or 0), area = -(status.ha or 0)},
        })
        cards[key] = {kind = "exclusion", gid = entry.gid}
        if points ~= nil then
            local base = status.active and "bad" or "faint"
            local shape = {key = key, base = base, name = name, points = points, color = base, closed = true, vertices = false}
            table.insert(shapes, shape)
            table.insert(exclusionPicks, shape)
        end
        table.insert(entries, {key = key, text = T("area_legExclusion", name, fieldName), color = status.active and "bad" or "faint",
                               off = not status.active, icon = "minus"})
    end
    -- entries that do not apply now (their card says why)
    for _, kind in ipairs({A.KIND_MERGE, A.KIND_FIELD}) do
        for _, entry in ipairs(A.list(kind)) do
            local statusKey = (kind == A.KIND_MERGE and "m" or "c") .. tostring(entry.gid)
            local status = A.status[statusKey]
            if status == nil or not status.active then
                local key = (kind == A.KIND_MERGE and "m" or "o") .. tostring(entry.gid)
                local title = kind == A.KIND_MERGE and T("area_legMerged", tostring(entry.members or "?")) or tostring(entry.name or "?")
                table.insert(rows, {
                    key = key, icon = "warn", iconColor = "warn", dim = true,
                    cells = {name = title, kind = {text = T("area_inactive"), color = "faint"}, area = "-",
                             note = T(status ~= nil and status.reason or "area_reasonBroken")},
                    sort = {name = A.CUSTOM_NUMBER * 3 + (tonumber(entry.gid) or 0), area = 0},
                })
                cards[key] = {kind = "inactive", entryKind = kind, gid = entry.gid}
                local points = kind == A.KIND_FIELD and A.decodePoints(entry) or nil
                if points ~= nil then
                    table.insert(shapes, {key = key, base = "faint", points = points, color = "faint", closed = true, vertices = false})
                end
                table.insert(entries, {key = key, text = title, color = "faint", off = true, icon = "warn"})
            end
        end
    end
    -- the legend: the tools, then the entries (paged when they don't fit)
    local legend = toolLegend()
    local slots = legendSlots() - #legend
    local function addEntry(item)
        local key = item.key
        item.run = function(c)
            c.open("map", "areas", key)
            return false
        end
        table.insert(legend, item)
    end
    if #entries <= slots then
        for _, item in ipairs(entries) do
            addEntry(item)
        end
    else
        local per = math.max(1, slots - 1)
        local pages = math.ceil(#entries / per)
        local page = F.clamp(state.legendPage or 1, 1, pages)
        for i = (page - 1) * per + 1, math.min(page * per, #entries) do
            addEntry(entries[i])
        end
        table.insert(legend, {text = T("area_legMore", page, pages), color = "dim", icon = "chevron", run = function(c)
            c.state.legendPage = page % pages + 1
            return true
        end})
    end
    local function highlight(key)
        for _, shape in ipairs(shapes) do
            local selected = shape.key == key
            shape.color = selected and "accent" or shape.base
            shape.label = selected and shape.name or nil
        end
    end
    local view = {
        main = "map",
        kpis = {
            {label = T("area_kpiMerged"), value = tostring(mergeCount), sub = T("area_kpiMergedSub", memberCount), icon = "link", color = "violet"},
            {label = T("area_kpiExcluded"), value = "-" .. F.formatArea(excludedHa, 2), sub = T("area_kpiExcludedSub", exclusionCount),
             icon = "minus", color = "bad"},
            {label = T("area_kpiOwn"), value = tostring(customCount), sub = F.formatArea(customHa, 2), icon = "field", color = "good"},
            {label = T("area_kpiNotes"), value = tostring(noteCount), sub = T("area_kpiNotesSub"), icon = "info", color = "info"},
            {label = T("area_kpiUsed"), value = F.formatArea(usedHa, 1), sub = T("area_kpiUsedSub"), icon = "field", color = "accent"},
        },
        columns = {{key = "name", title = T("area_colName")}, {key = "kind", title = T("area_colKind"), kind = "badge", w = 150},
                   {key = "area", title = T("area_colArea"), w = 120, align = "right"}, {key = "note", title = T("area_colNote")}},
        rows = rows,
        sort = {key = "name"},
        empty = T("area_empty"),
        map = {
            layer = "none",
            fields = "own",
            shapes = shapes,
            legend = legend,
            legendTitle = T("area_legendTitle"),
            pick = function(x, z)
                for _, shape in ipairs(exclusionPicks) do
                    if A.contains(shape.points, x, z) then
                        return shape.key
                    end
                end
                for _, shape in ipairs(picks) do
                    if A.contains(shape.points, x, z) then
                        return shape.key
                    end
                end
                local id = A.ownFieldIdAt(farmId, x, z)
                if id ~= nil then
                    return fieldKey(A.resolveId(id))
                end
                return nil
            end,
        },
        detail = function(row, c)
            highlight(row.key)
            local card = cards[row.key]
            if card == nil then
                return nil
            end
            if card.kind == "field" then
                local info = FOFields.byId(card.id)
                return info ~= nil and fieldCard(row, c, info) or nil
            elseif card.kind == "exclusion" then
                local entry = A.get(A.KIND_EXCLUDE, card.gid)
                return entry ~= nil and exclusionCard(row, c, entry) or nil
            end
            local entry = A.get(card.entryKind, card.gid)
            return entry ~= nil and inactiveCard(row, c, entry, card.entryKind) or nil
        end,
        summary = {title = T("area_noneTitle"), icon = "map", notes = T("area_help"),
                   actions = {{text = T("area_toolOwn"), run = function(_, c) return startTool(c.state, "own") end}}},
        status = T("area_status"),
    }
    if state.notePage ~= nil then
        view.tabAction = {text = T("area_back"), run = function(c)
            c.state.notePage = nil
            return true
        end}
    end
    return view
end

local function build(ctx)
    if ctx.state.tool ~= nil then
        return buildTool(ctx)
    end
    return buildOverview(ctx)
end

FarmOps.addTab("map", {id = "areas", build = build}, "pins")
