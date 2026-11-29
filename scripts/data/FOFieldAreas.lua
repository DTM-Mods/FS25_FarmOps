-- FOFieldAreas: the farm's own shaping of its fields, on top of the game's field list.
--   merges      own game fields farmed as one (e.g. two fields with a strip between): ONE field info in every module,
--               under the lead field's id (crop plan, field work, calendar and the map number use the lead)
--   exclusions  polygons drawn inside an own field (buildings, ponds, strips): their area comes off the field's area
--   own fields  polygons drawn on own farmland the game has no field for (e.g. a meadow): a field info of their own
--   notes       a shared note per field and an optional label (name + colour) the map can use
-- All of it is farm data shared through the server (FOShared kinds below). FOFields.getAll() hands every field info
-- to FOFieldAreas.postProcess(list), which applies the farm's entries and returns the list every module uses.
--
-- FOShared kinds (data = flat table; polygon corners as text chunks "x,z;x,z;..." in p1, p2 with n = their count):
--   areaMerge    {lead = fieldId, members = "12,13"}                    gid from the server
--   areaExclude  {field = fieldId, name, n, p1, p2}                      gid from the server
--   areaField    {name, n, p1, p2}                                       gid from the server, field info id "c<gid>"
--   areaNote     {field = fieldId | "c<gid>", note, label, color}        gid "n<fieldId>" (one per field)
-- The server (and single player) checks every put (validate): the farm owns every merged field / the field of an
-- exclusion / the farmland under every corner of an own field; polygons are simple (no crossing edges), 3..48
-- corners, inside the map; a field is in one merge only; notes only for the farm's own fields.
--
-- What postProcess adds to the field infos (only the farm's own fields change; other farms' fields stay as read):
--   every own info  areaGrossHa (the game's area), excludedHa, exclusions = {{gid, name, ha, fieldId}}, note,
--                   label, labelColor, areaNote (a short text for other modules, e.g. "merged: 12 + 13  ·  2 excluded
--                   areas, -0.40 ha"; nil when nothing applies)
--   merged lead     merged = true, mergeGid, members = {ids, lead first}, memberNames = "12 + 13",
--                   memberFarmlandIds = {ids}, cropsDiffer, leadName (its own name); name = "12+13"; areaHa,
--                   areaGrossHa and excludedHa are the sums of the members (each member's exclusions first)
--   member          removed from the list, gets mergedInto = lead id: FOFieldAreas.getMember(id),
--                   FOFieldAreas.resolveId(id) (lead id for a member, the id itself otherwise)
--   own drawn field isCustom = true, customGid, polygon = {{x, z}, ...}, field = nil, ownerFarmId = the farm,
--                   isOwn = true, number = 100000 + gid (sorts after the game's fields); ground state read with
--                   FOFields.readGround at a point inside the polygon, needs from FOFields.computeNeeds
--
-- Area maths, in world metres (x / z plane): a polygon's area by the shoelace formula; the game measures a field's
-- areaHa the same way (Field.lua:88, MathUtil.getPolygon2DSize of the field's polygon points). What exclusions take off
-- is the area of field ∩ (union of the field's exclusions), EXACT, by integrating along the boundary (Green's
-- theorem): the pieces of the field's edges inside an exclusion plus the pieces of each exclusion's edges inside the
-- field and outside the other exclusions. Exclusions that overlap or cross the field edge are clipped and counted
-- once. Only edges lying exactly on top of each other (collinear) can be off by that sliver. When a field has no
-- polygon points (some maps?) the drawn polygon's own area is used, unclipped.
--
-- Game functions used (dataS source as far as the stripped files show; "sure" = read in the source):
--   g_fieldManager:getFields(), field:getId() - as FOFields uses them
--   field:getPolygonPoints() (FieldManager.lua:138) or field.polygonPoints (Field.lua:35/83) - corner nodes - sure;
--   getWorldTranslation(node) (scriptBinding.xml) - sure
--   field.farmland.id (FieldManager.lua:163 field:setFarmland) - sure
--   g_farmlandManager:getFarmlandOwner(farmlandId) (FarmlandManager.lua:407, 0 = nobody) - sure
--   g_farmlandManager:getFarmlandIdAtWorldPosition(x, z) (FarmlandManager.lua:421, 0 = no farmland) - sure
--   g_currentMission.terrainSize - unverified (FOMap's fallback too); only a sanity bound for coordinates
--   utf8Strlen / utf8Substr (scriptBinding.xml; TextInputElement.lua:305 uses utf8Substr(text, 0, n)) - sure

FOFieldAreas = FOFieldAreas or {}
local A = FOFieldAreas

A.KIND_MERGE = "areaMerge"
A.KIND_EXCLUDE = "areaExclude"
A.KIND_FIELD = "areaField"
A.KIND_NOTE = "areaNote"
A.MAX_POINTS = 48
A.POINTS_PER_CHUNK = 24
A.MAX_CHUNKS = 4
A.MAX_MEMBERS = 8
A.MIN_EXCLUDE_SQM = 4
A.MIN_FIELD_SQM = 100
A.MAX_FIELD_HA = 500
A.MAX_NAME = 40
A.MAX_NOTE = 120
A.MAX_LABEL = 24
A.MIN_STEP = 0.5
A.CUSTOM_NUMBER = 100000
-- label colours (theme roles), first = default
A.COLORS = {"accent", "good", "info", "warn", "bad", "violet", "rose", "lime"}

-- caches: polygons of game fields (by field object, weak: a new map has new fields), decoded points, clipped areas
A.polygons = setmetatable({}, {__mode = "k"})
A.areaCache = setmetatable({}, {__mode = "k"})
A.decoded = {}
A.members = {}
A.status = {}

function A.reset()
    A.polygons = setmetatable({}, {__mode = "k"})
    A.areaCache = setmetatable({}, {__mode = "k"})
    A.decoded = {}
    A.members = {}
    A.status = {}
end

---------------------------------------------------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------------------------------------------------

function A.trim(text)
    text = tostring(text or "")
    return (string.gsub(string.gsub(text, "^%s+", ""), "%s+$", ""))
end

-- at most max characters (UTF-8 aware when the engine has it)
function A.cut(text, max)
    text = A.trim(text)
    if utf8Strlen ~= nil and utf8Substr ~= nil then
        if utf8Strlen(text) > max then
            return utf8Substr(text, 0, max)
        end
        return text
    end
    return string.sub(text, 1, max)
end

local function textLength(text)
    if utf8Strlen ~= nil then
        return utf8Strlen(text)
    end
    return string.len(text)
end

---------------------------------------------------------------------------------------------------------------------
-- Polygon maths (points = {{x, z}, ...}, world metres)
---------------------------------------------------------------------------------------------------------------------

function A.signedArea(points)
    local sum, n = 0, #points
    for i = 1, n do
        local a, b = points[i], points[i % n + 1]
        sum = sum + a[1] * b[2] - b[1] * a[2]
    end
    return sum / 2
end

function A.polygonArea(points)
    if points == nil or #points < 3 then
        return 0
    end
    return math.abs(A.signedArea(points))
end

-- point in polygon (even-odd rule)
function A.contains(points, x, z)
    if points == nil or x == nil or z == nil then
        return false
    end
    local n = #points
    if n < 3 then
        return false
    end
    if points.x0 ~= nil and (x < points.x0 or x > points.x1 or z < points.z0 or z > points.z1) then
        return false
    end
    local inside = false
    local j = n
    for i = 1, n do
        local xi, zi = points[i][1], points[i][2]
        local xj, zj = points[j][1], points[j][2]
        if (zi > z) ~= (zj > z) and x < (xj - xi) * (z - zi) / (zj - zi) + xi then
            inside = not inside
        end
        j = i
    end
    return inside
end

-- stores the bounding box on the point list (x0, x1, z0, z1; ipairs does not see them)
function A.withBounds(points)
    local x0, x1, z0, z1 = math.huge, -math.huge, math.huge, -math.huge
    for _, p in ipairs(points) do
        x0, x1 = math.min(x0, p[1]), math.max(x1, p[1])
        z0, z1 = math.min(z0, p[2]), math.max(z1, p[2])
    end
    points.x0, points.x1, points.z0, points.z1 = x0, x1, z0, z1
    return points
end

local function orientation(p, q, r)
    return (q[1] - p[1]) * (r[2] - p[2]) - (q[2] - p[2]) * (r[1] - p[1])
end

local function onSegment(p, q, r)
    return math.min(p[1], q[1]) <= r[1] and r[1] <= math.max(p[1], q[1])
        and math.min(p[2], q[2]) <= r[2] and r[2] <= math.max(p[2], q[2])
end

-- do segments a-b and c-d cross or touch?
local function segmentsMeet(a, b, c, d)
    local o1, o2 = orientation(a, b, c), orientation(a, b, d)
    local o3, o4 = orientation(c, d, a), orientation(c, d, b)
    if ((o1 > 0 and o2 < 0) or (o1 < 0 and o2 > 0)) and ((o3 > 0 and o4 < 0) or (o3 < 0 and o4 > 0)) then
        return true
    end
    return (o1 == 0 and onSegment(a, b, c)) or (o2 == 0 and onSegment(a, b, d))
        or (o3 == 0 and onSegment(c, d, a)) or (o4 == 0 and onSegment(c, d, b))
end

-- a simple polygon: no two edges that are not neighbours meet, and it has an area
function A.isSimple(points)
    local n = points ~= nil and #points or 0
    if n < 3 then
        return false
    end
    for i = 1, n do
        local a, b = points[i], points[i % n + 1]
        for j = i + 1, n do
            local neighbours = (i % n + 1 == j) or (j % n + 1 == i)
            if not neighbours and segmentsMeet(a, b, points[j], points[j % n + 1]) then
                return false
            end
        end
    end
    return A.polygonArea(points) > 0
end

-- can the open line of points get this next corner? (no crossing, not on top of the last one)
function A.canAddPoint(points, x, z)
    local n = #points
    if n == 0 then
        return true
    end
    local last = points[n]
    if math.abs(last[1] - x) < A.MIN_STEP and math.abs(last[2] - z) < A.MIN_STEP then
        return false
    end
    local p = {x, z}
    for k = 1, n - 2 do
        if segmentsMeet(points[k], points[k + 1], last, p) then
            return false
        end
    end
    return true
end

-- the centroid of the polygon (vertex average when it has no area)
function A.centroid(points)
    local area = A.signedArea(points)
    local n = #points
    if math.abs(area) < 1e-9 then
        local sx, sz = 0, 0
        for _, p in ipairs(points) do
            sx, sz = sx + p[1], sz + p[2]
        end
        return sx / math.max(n, 1), sz / math.max(n, 1)
    end
    local cx, cz = 0, 0
    for i = 1, n do
        local a, b = points[i], points[i % n + 1]
        local cross = a[1] * b[2] - b[1] * a[2]
        cx = cx + (a[1] + b[1]) * cross
        cz = cz + (a[2] + b[2]) * cross
    end
    return cx / (6 * area), cz / (6 * area)
end

-- a point inside the polygon (the centroid when it is inside, else the middle of the widest inside stretch on one of
-- a few east-west lines)
function A.insidePoint(points)
    local cx, cz = A.centroid(points)
    if A.contains(points, cx, cz) then
        return cx, cz
    end
    local z0, z1 = math.huge, -math.huge
    for _, p in ipairs(points) do
        z0, z1 = math.min(z0, p[2]), math.max(z1, p[2])
    end
    local n = #points
    local best, bx, bz = -1, cx, cz
    for k = 1, 9 do
        local z = z0 + (z1 - z0) * k / 10
        local xs = {}
        for i = 1, n do
            local a, b = points[i], points[i % n + 1]
            if (a[2] > z) ~= (b[2] > z) then
                table.insert(xs, a[1] + (z - a[2]) * (b[1] - a[1]) / (b[2] - a[2]))
            end
        end
        table.sort(xs)
        for i = 1, #xs - 1, 2 do
            if xs[i + 1] - xs[i] > best then
                best, bx, bz = xs[i + 1] - xs[i], (xs[i] + xs[i + 1]) / 2, z
            end
        end
    end
    return bx, bz
end

-- t (0 < t < 1) where segment a-b crosses segment c-d, or nil
local function crossingAt(ax, az, bx, bz, cx, cz, dx, dz)
    local rx, rz = bx - ax, bz - az
    local sx, sz = dx - cx, dz - cz
    local denom = rx * sz - rz * sx
    if denom == 0 then
        return nil
    end
    local qx, qz = cx - ax, cz - az
    local t = (qx * sz - qz * sx) / denom
    local u = (qx * rz - qz * rx) / denom
    if t > 0 and t < 1 and u >= 0 and u <= 1 then
        return t
    end
    return nil
end

local function counterClockwise(points)
    local copy = {}
    if A.signedArea(points) < 0 then
        for i = #points, 1, -1 do
            table.insert(copy, {points[i][1], points[i][2]})
        end
    else
        for _, p in ipairs(points) do
            table.insert(copy, {p[1], p[2]})
        end
    end
    return A.withBounds(copy)
end

local function boxesMeet(a, b)
    return a.x0 <= b.x1 and b.x0 <= a.x1 and a.z0 <= b.z1 and b.z0 <= a.z1
end

-- the area (m²) of base ∩ (cuts[1] ∪ cuts[2] ∪ ...), see the file header
function A.clippedArea(base, cuts)
    if base == nil or #base < 3 or cuts == nil or #cuts == 0 then
        return 0
    end
    local polys = {counterClockwise(base)}
    for _, cut in ipairs(cuts) do
        if #cut >= 3 then
            local p = counterClockwise(cut)
            if boxesMeet(polys[1], p) then
                table.insert(polys, p)
            end
        end
    end
    if #polys < 2 then
        return 0
    end
    local function insideCut(x, z, skip)
        for k = 2, #polys do
            if k ~= skip and A.contains(polys[k], x, z) then
                return true
            end
        end
        return false
    end
    local total = 0
    for pi, poly in ipairs(polys) do
        local n = #poly
        for i = 1, n do
            local a, b = poly[i], poly[i % n + 1]
            local ts = {0, 1}
            local ex0, ex1 = math.min(a[1], b[1]), math.max(a[1], b[1])
            local ez0, ez1 = math.min(a[2], b[2]), math.max(a[2], b[2])
            for qi, other in ipairs(polys) do
                if qi ~= pi and ex0 <= other.x1 and other.x0 <= ex1 and ez0 <= other.z1 and other.z0 <= ez1 then
                    local m = #other
                    for j = 1, m do
                        local c, d = other[j], other[j % m + 1]
                        local t = crossingAt(a[1], a[2], b[1], b[2], c[1], c[2], d[1], d[2])
                        if t ~= nil then
                            table.insert(ts, t)
                        end
                    end
                end
            end
            table.sort(ts)
            for k = 1, #ts - 1 do
                local t0, t1 = ts[k], ts[k + 1]
                if t1 > t0 then
                    local x0, z0 = a[1] + (b[1] - a[1]) * t0, a[2] + (b[2] - a[2]) * t0
                    local x1, z1 = a[1] + (b[1] - a[1]) * t1, a[2] + (b[2] - a[2]) * t1
                    local mx, mz = (x0 + x1) / 2, (z0 + z1) / 2
                    local keep
                    if pi == 1 then
                        keep = insideCut(mx, mz, nil)
                    else
                        keep = A.contains(polys[1], mx, mz) and not insideCut(mx, mz, pi)
                    end
                    if keep then
                        total = total + (x0 * z1 - x1 * z0) / 2
                    end
                end
            end
        end
    end
    return math.max(0, total)
end

---------------------------------------------------------------------------------------------------------------------
-- Points in FOShared data: "x,z;x,z;..." chunks p1, p2, ... (0.1 m), n = count
---------------------------------------------------------------------------------------------------------------------

function A.round(value)
    return math.floor(value * 10 + 0.5) / 10
end

local function numberText(value)
    local text = string.format("%.1f", A.round(value))
    text = string.gsub(text, "%.0$", "")
    if text == "-0" then
        text = "0"
    end
    return text
end

function A.encodePoints(points, data)
    data = data or {}
    data.n = #points
    local chunk, index = {}, 1
    for i, p in ipairs(points) do
        table.insert(chunk, numberText(p[1]) .. "," .. numberText(p[2]))
        if #chunk >= A.POINTS_PER_CHUNK or i == #points then
            data["p" .. index] = table.concat(chunk, ";")
            index = index + 1
            chunk = {}
        end
    end
    return data
end

-- the corners of an entry (cached, with bounds), nil when the data is broken
function A.decodePoints(data)
    if data == nil then
        return nil
    end
    local n = tonumber(data.n)
    if n == nil or n < 3 or n > A.MAX_POINTS then
        return nil
    end
    local parts = {}
    for index = 1, A.MAX_CHUNKS do
        local chunk = data["p" .. index]
        if chunk == nil then
            break
        end
        table.insert(parts, tostring(chunk))
    end
    local key = table.concat(parts, ";")
    local cached = A.decoded[key]
    if cached ~= nil then
        return #cached == n and cached or nil
    end
    local points = {}
    for pair in string.gmatch(key, "[^;]+") do
        local xs, zs = string.match(pair, "^%s*(%-?[%d%.]+),(%-?[%d%.]+)%s*$")
        local x, z = tonumber(xs), tonumber(zs)
        if x == nil or z == nil then
            return nil
        end
        table.insert(points, {x, z})
    end
    A.withBounds(points)
    A.decoded[key] = points
    if #points ~= n then
        return nil
    end
    return points
end

function A.copyPoints(points)
    local copy = {}
    for _, p in ipairs(points or {}) do
        table.insert(copy, {p[1], p[2]})
    end
    return copy
end

---------------------------------------------------------------------------------------------------------------------
-- Game fields and farmland
---------------------------------------------------------------------------------------------------------------------

local function gameFields()
    return g_fieldManager ~= nil and g_fieldManager.getFields ~= nil and g_fieldManager:getFields() or {}
end

local function fieldIdOf(field)
    if field == nil then
        return nil
    end
    if field.getId ~= nil then
        return field:getId()
    end
    return field.id
end
A.fieldIdOf = fieldIdOf

function A.gameField(id)
    id = tonumber(id)
    if id == nil then
        return nil
    end
    for _, field in ipairs(gameFields()) do
        if field ~= nil and fieldIdOf(field) == id then
            return field
        end
    end
    return nil
end

-- the corner points of a game field (read once), with bounds; {} when it has none
function A.fieldPolygon(field)
    if field == nil then
        return {}
    end
    local cached = A.polygons[field]
    if cached ~= nil then
        return cached
    end
    local nodes = (field.getPolygonPoints ~= nil and field:getPolygonPoints()) or field.polygonPoints or {}
    local points = {}
    if getWorldTranslation ~= nil then
        for _, node in ipairs(nodes) do
            local x, _, z = getWorldTranslation(node)
            if x ~= nil and z ~= nil then
                table.insert(points, {x, z})
            end
        end
    end
    if #points >= 3 then
        A.withBounds(points)
        A.polygons[field] = points
    end
    return points
end

function A.fieldOwner(field)
    local farmland = field ~= nil and field.farmland or nil
    if farmland == nil or farmland.id == nil or g_farmlandManager == nil or g_farmlandManager.getFarmlandOwner == nil then
        return nil
    end
    return g_farmlandManager:getFarmlandOwner(farmland.id)
end

function A.farmOwnsField(farmId, fieldId)
    local owner = A.fieldOwner(A.gameField(fieldId))
    return farmId ~= nil and farmId > 0 and owner ~= nil and owner == farmId
end

-- owner farm id and farmland id at a world position (0 = nobody / no farmland)
function A.ownerAt(x, z)
    if g_farmlandManager == nil or g_farmlandManager.getFarmlandIdAtWorldPosition == nil or x == nil then
        return 0, 0
    end
    local farmlandId = g_farmlandManager:getFarmlandIdAtWorldPosition(x, z) or 0
    if farmlandId == 0 or g_farmlandManager.getFarmlandOwner == nil then
        return 0, farmlandId
    end
    return g_farmlandManager:getFarmlandOwner(farmlandId) or 0, farmlandId
end

function A.farmOwnsPoint(farmId, x, z)
    local owner = A.ownerAt(x, z)
    return farmId ~= nil and farmId > 0 and owner == farmId
end

-- the game field whose outline holds the point
function A.gameFieldAt(x, z)
    for _, field in ipairs(gameFields()) do
        if field ~= nil and A.contains(A.fieldPolygon(field), x, z) then
            return field
        end
    end
    return nil
end

-- the farm's own game field or own drawn field id under a point (custom fields first, they may lie in a gap)
function A.ownFieldIdAt(farmId, x, z)
    for _, entry in ipairs(A.list(A.KIND_FIELD, farmId)) do
        if A.contains(A.decodePoints(entry), x, z) then
            return "c" .. tostring(entry.gid)
        end
    end
    local field = A.gameFieldAt(x, z)
    local id = fieldIdOf(field)
    if id ~= nil and A.farmOwnsField(farmId, id) then
        return id
    end
    return nil
end

---------------------------------------------------------------------------------------------------------------------
-- Entries
---------------------------------------------------------------------------------------------------------------------

function A.list(kind, farmId)
    if FOShared == nil or FOShared.list == nil then
        return {}
    end
    return FOShared.list(kind, farmId or FarmOps.getFarmId())
end

-- one entry as a copy with .gid (like FOShared.list), nil when there is none
function A.get(kind, gid, farmId)
    if FOShared == nil or FOShared.get == nil or gid == nil then
        return nil
    end
    local data = FOShared.get(kind, gid, farmId or FarmOps.getFarmId())
    if data == nil then
        return nil
    end
    local copy = {}
    for key, value in pairs(data) do
        copy[key] = value
    end
    copy.gid = tostring(gid)
    return copy
end

-- "12,13" -> {12, 13}; nil when not a list of different numbers
function A.parseIds(text)
    if text == nil then
        return nil
    end
    local ids, seen = {}, {}
    for part in string.gmatch(tostring(text), "[^,]+") do
        local id = tonumber(part)
        if id == nil or seen[id] then
            return nil
        end
        seen[id] = true
        table.insert(ids, id)
    end
    return ids
end

function A.noteGid(fieldId)
    return "n" .. tostring(fieldId)
end

-- the merge entry a game field is in (other than skipGid)
function A.mergeOf(fieldId, farmId, skipGid)
    for _, entry in ipairs(A.list(A.KIND_MERGE, farmId)) do
        if entry.gid ~= skipGid then
            for _, id in ipairs(A.parseIds(entry.members) or {}) do
                if id == fieldId then
                    return entry
                end
            end
        end
    end
    return nil
end

-- the lead id of a merged member (from the last postProcess), else the id itself
function A.resolveId(id)
    local member = A.members[id]
    if member ~= nil and member.mergedInto ~= nil then
        return member.mergedInto
    end
    return id
end

function A.getMember(id)
    return A.members[id]
end

-- does the farm own this field id: a game field (its farmland) or one of its own drawn fields ("c<gid>")
function A.farmOwnsFieldId(farmId, id)
    if type(id) == "number" then
        return A.farmOwnsField(farmId, id)
    elseif type(id) == "string" and string.sub(id, 1, 1) == "c" then
        return A.get(A.KIND_FIELD, string.sub(id, 2), farmId) ~= nil
    end
    local n = tonumber(id)
    return n ~= nil and A.farmOwnsField(farmId, n)
end

---------------------------------------------------------------------------------------------------------------------
-- Checks (the server's validate and the window's own check before sending use the same ones): ok, reason text key
---------------------------------------------------------------------------------------------------------------------

local function worldLimit()
    local size = g_currentMission ~= nil and g_currentMission.terrainSize or nil
    if type(size) ~= "number" or size <= 0 then
        size = 16384
    end
    return size / 2 + 50
end

function A.checkPolygon(points, minSqm)
    if points == nil or #points < 3 then
        return false, "area_errFewPoints"
    end
    if #points > A.MAX_POINTS then
        return false, "area_errManyPoints"
    end
    local limit = worldLimit()
    for _, p in ipairs(points) do
        local x, z = p[1], p[2]
        if type(x) ~= "number" or type(z) ~= "number" or x ~= x or z ~= z or math.abs(x) > limit or math.abs(z) > limit then
            return false, "area_errPoint"
        end
    end
    if not A.isSimple(points) then
        return false, "area_errCrossing"
    end
    if A.polygonArea(points) < (minSqm or 1) then
        return false, "area_errSmall"
    end
    return true
end

local function checkName(name)
    if name == nil then
        return true
    end
    return type(name) == "string" and textLength(name) <= A.MAX_NAME
end

function A.checkMerge(farmId, lead, ids, skipGid)
    if lead == nil or ids == nil or #ids < 2 then
        return false, "area_errFewFields"
    end
    if #ids > A.MAX_MEMBERS then
        return false, "area_errManyFields"
    end
    local hasLead = false
    for _, id in ipairs(ids) do
        if id == lead then
            hasLead = true
        end
        if not A.farmOwnsField(farmId, id) then
            return false, "area_errNotOwnField"
        end
        if A.mergeOf(id, farmId, skipGid) ~= nil then
            return false, "area_errAlreadyMerged"
        end
    end
    if not hasLead then
        return false, "area_errFewFields"
    end
    return true
end

-- does a drawn polygon cover any of the field? (no outline known: yes)
function A.overlapsField(field, points)
    local poly = A.fieldPolygon(field)
    if #poly < 3 then
        return true
    end
    return A.clippedArea(poly, {points}) > 0
end

function A.checkExclusion(farmId, fieldId, points, name)
    fieldId = tonumber(fieldId)
    if fieldId == nil or not A.farmOwnsField(farmId, fieldId) then
        return false, "area_errNotOwnField"
    end
    local ok, reason = A.checkPolygon(points, A.MIN_EXCLUDE_SQM)
    if not ok then
        return false, reason
    end
    if not A.overlapsField(A.gameField(fieldId), points) then
        return false, "area_errOutside"
    end
    if not checkName(name) then
        return false, "area_errName"
    end
    return true
end

function A.checkOwnField(farmId, points, name, skipGid)
    local ok, reason = A.checkPolygon(points, A.MIN_FIELD_SQM)
    if not ok then
        return false, reason
    end
    if A.polygonArea(points) > A.MAX_FIELD_HA * 10000 then
        return false, "area_errLarge"
    end
    for _, p in ipairs(points) do
        if not A.farmOwnsPoint(farmId, p[1], p[2]) then
            return false, "area_errNotOwnLand"
        end
    end
    local x, z = A.insidePoint(points)
    if not A.farmOwnsPoint(farmId, x, z) then
        return false, "area_errNotOwnLand"
    end
    if A.gameFieldAt(x, z) ~= nil then
        return false, "area_errIsField"
    end
    -- own fields must not overlap each other (their areas would count twice)
    for _, entry in ipairs(A.list(A.KIND_FIELD, farmId)) do
        local other = entry.gid ~= skipGid and A.decodePoints(entry) or nil
        if other ~= nil and A.clippedArea(other, {points}) > 1 then
            return false, "area_errOverlapsOwn"
        end
    end
    if name == nil or A.trim(name) == "" or not checkName(name) then
        return false, "area_errName"
    end
    return true
end

function A.checkNote(farmId, fieldId, data, gid)
    if fieldId == nil or not A.farmOwnsFieldId(farmId, fieldId) then
        return false, "area_errNotOwnField"
    end
    if gid ~= nil and gid ~= A.noteGid(fieldId) then
        return false, "area_errNotOwnField"
    end
    local note, label, color = data.note, data.label, data.color
    if note ~= nil and (type(note) ~= "string" or textLength(note) > A.MAX_NOTE) then
        return false, "area_errName"
    end
    if label ~= nil and (type(label) ~= "string" or textLength(label) > A.MAX_LABEL) then
        return false, "area_errName"
    end
    if color ~= nil and color ~= "" then
        local known = false
        for _, role in ipairs(A.COLORS) do
            if role == color then
                known = true
            end
        end
        if not known then
            return false, "area_errName"
        end
    end
    return true
end

-- the server side checks (FOShared runs them before it applies a put)
if FOShared ~= nil and FOShared.registerKind ~= nil then
    FOShared.registerKind(A.KIND_MERGE, {max = 40, validate = function(record, data)
        local ids = A.parseIds(data.members)
        return (A.checkMerge(record.farmId, tonumber(data.lead), ids, record.gid))
    end})
    FOShared.registerKind(A.KIND_EXCLUDE, {max = 120, validate = function(record, data)
        return (A.checkExclusion(record.farmId, data.field, A.decodePoints(data), data.name))
    end})
    FOShared.registerKind(A.KIND_FIELD, {max = 40, validate = function(record, data)
        return (A.checkOwnField(record.farmId, A.decodePoints(data), data.name, record.gid))
    end})
    FOShared.registerKind(A.KIND_NOTE, {max = 250, validate = function(record, data)
        return (A.checkNote(record.farmId, data.field, data, record.gid))
    end})
end

---------------------------------------------------------------------------------------------------------------------
-- Changing (from the window): ok, reason text key. In multiplayer ok means "sent"; the server checks again.
---------------------------------------------------------------------------------------------------------------------

local function send(kind, gid, data)
    if FOShared == nil or FOShared.put == nil then
        return false, "ui_notAllowed"
    end
    if FOShared.put(kind, gid, data) then
        return true
    end
    return false, "ui_notAllowed"
end

function A.addMerge(ids, gid)
    local farmId = FarmOps.getFarmId()
    local lead = ids ~= nil and ids[1] or nil
    local ok, reason = A.checkMerge(farmId, lead, ids, gid)
    if not ok then
        return false, reason
    end
    local parts = {}
    for _, id in ipairs(ids) do
        table.insert(parts, tostring(id))
    end
    return send(A.KIND_MERGE, gid, {lead = lead, members = table.concat(parts, ",")})
end

function A.removeEntry(kind, gid)
    if FOShared == nil or FOShared.remove == nil or gid == nil then
        return false, "ui_notAllowed"
    end
    if FOShared.remove(kind, gid) then
        return true
    end
    return false, "ui_notAllowed"
end

function A.addExclusion(fieldId, points, name)
    local farmId = FarmOps.getFarmId()
    name = A.cut(name, A.MAX_NAME)
    local ok, reason = A.checkExclusion(farmId, fieldId, points, name)
    if not ok then
        return false, reason
    end
    return send(A.KIND_EXCLUDE, nil, A.encodePoints(points, {field = tonumber(fieldId), name = name}))
end

function A.addOwnField(points, name)
    local farmId = FarmOps.getFarmId()
    name = A.cut(name, A.MAX_NAME)
    local ok, reason = A.checkOwnField(farmId, points, name)
    if not ok then
        return false, reason
    end
    return send(A.KIND_FIELD, nil, A.encodePoints(points, {name = name}))
end

-- a new name for an exclusion or own field (the whole entry is sent again)
function A.rename(kind, gid, name)
    local entry = A.get(kind, gid)
    if entry == nil then
        return false, "ui_notAllowed"
    end
    local data = {}
    for key, value in pairs(entry) do
        if key ~= "gid" then
            data[key] = value
        end
    end
    data.name = A.cut(name, A.MAX_NAME)
    if data.name == "" then
        return false, "area_errName"
    end
    return send(kind, gid, data)
end

-- note / label / colour of a field (nil = keep); everything empty removes the entry
function A.setNote(fieldId, changes)
    local farmId = FarmOps.getFarmId()
    local gid = A.noteGid(fieldId)
    local old = A.get(A.KIND_NOTE, gid) or {}
    local data = {field = fieldId, note = old.note or "", label = old.label or "", color = old.color or ""}
    if changes.note ~= nil then
        data.note = A.cut(changes.note, A.MAX_NOTE)
    end
    if changes.label ~= nil then
        data.label = A.cut(changes.label, A.MAX_LABEL)
    end
    if changes.color ~= nil then
        data.color = changes.color
    end
    if data.note == "" and data.label == "" and (data.color == "" or data.color == A.COLORS[1]) then
        if old.field ~= nil then
            return A.removeEntry(A.KIND_NOTE, gid)
        end
        return true
    end
    local ok, reason = A.checkNote(farmId, fieldId, data, gid)
    if not ok then
        return false, reason
    end
    return send(A.KIND_NOTE, gid, data)
end

-- an own drawn field goes, and its note with it
function A.removeOwnField(gid)
    local ok, reason = A.removeEntry(A.KIND_FIELD, gid)
    local noteGid = A.noteGid("c" .. tostring(gid))
    if ok and A.get(A.KIND_NOTE, noteGid) ~= nil then
        A.removeEntry(A.KIND_NOTE, noteGid)
    end
    return ok, reason
end

---------------------------------------------------------------------------------------------------------------------
-- postProcess: the farm's entries applied to the field list (called by FOFields.getAll, see the file header)
---------------------------------------------------------------------------------------------------------------------

-- the area (m²) the exclusions take off a field: union, clipped to the field; and each one's own share (cached)
local function excludedArea(field, cuts)
    local poly = A.fieldPolygon(field)
    local keys = {}
    for _, cut in ipairs(cuts) do
        table.insert(keys, tostring(cut.entry.gid) .. "=" .. tostring(cut.entry.p1) .. tostring(cut.entry.p2))
    end
    local signature = table.concat(keys, "|")
    local byField = field ~= nil and A.areaCache[field] or nil
    if byField ~= nil and byField.signature == signature then
        return byField.total, byField.each
    end
    local total, each = 0, {}
    if #poly >= 3 then
        local all = {}
        for i, cut in ipairs(cuts) do
            table.insert(all, cut.points)
            each[i] = A.clippedArea(poly, {cut.points})
        end
        total = A.clippedArea(poly, all)
    else
        for i, cut in ipairs(cuts) do
            each[i] = A.polygonArea(cut.points)
            total = total + each[i]
        end
    end
    if field ~= nil then
        A.areaCache[field] = {signature = signature, total = total, each = each}
    end
    return total, each
end

local function applyExclusions(byId, farmId)
    local byField = {}
    local order = {}
    for _, entry in ipairs(A.list(A.KIND_EXCLUDE, farmId)) do
        local fieldId = tonumber(entry.field)
        local info = fieldId ~= nil and byId[fieldId] or nil
        local points = A.decodePoints(entry)
        local status = {active = false, fieldId = fieldId, points = points}
        if points == nil then
            status.reason = "area_reasonBroken"
        elseif info == nil then
            status.reason = "area_reasonNoField"
        elseif not info.isOwn then
            status.reason = "area_reasonNotOwn"
        else
            if byField[fieldId] == nil then
                byField[fieldId] = {}
                table.insert(order, fieldId)
            end
            table.insert(byField[fieldId], {entry = entry, points = points, status = status})
            status.active = true
        end
        A.status["x" .. tostring(entry.gid)] = status
    end
    for _, fieldId in ipairs(order) do
        local info = byId[fieldId]
        local cuts = byField[fieldId]
        local total, each = excludedArea(info.field, cuts)
        local gross = info.areaHa or 0
        local excluded = math.min(total / 10000, gross)
        info.excludedHa = excluded
        info.areaHa = math.max(0, gross - excluded)
        info.exclusions = {}
        for i, cut in ipairs(cuts) do
            local ha = (each[i] or 0) / 10000
            cut.status.ha = ha
            if ha <= 0 then
                cut.status.active = false
                cut.status.reason = "area_reasonOutside"
            else
                table.insert(info.exclusions, {gid = cut.entry.gid, name = cut.entry.name, ha = ha, fieldId = fieldId})
            end
        end
    end
end

-- merges: members join their lead; returns {[memberId] = true} of the removed ones
local function applyMerges(byId, farmId)
    local removed = {}
    for _, entry in ipairs(A.list(A.KIND_MERGE, farmId)) do
        local lead = tonumber(entry.lead)
        local ids = A.parseIds(entry.members) or {}
        local leadInfo = lead ~= nil and byId[lead] or nil
        local status = {active = false, lead = lead, ids = ids, skipped = {}}
        if leadInfo == nil then
            status.reason = "area_reasonNoField"
        elseif not leadInfo.isOwn then
            status.reason = "area_reasonLeadNotOwn"
        elseif leadInfo.merged or removed[lead] then
            status.reason = "area_reasonTwice"
        else
            local group = {leadInfo}
            for _, id in ipairs(ids) do
                local info = byId[id]
                if id ~= lead then
                    if info ~= nil and info.isOwn and not info.merged and not removed[id] then
                        table.insert(group, info)
                    else
                        table.insert(status.skipped, id)
                    end
                end
            end
            if #group < 2 then
                status.reason = "area_reasonFewOwn"
            else
                local area, gross, excluded = 0, 0, 0
                local names, farmlands, exclusions = {}, {}, {}
                local leadCrop = leadInfo.crop ~= nil and leadInfo.crop.index or 0
                leadInfo.leadName = leadInfo.name
                leadInfo.members = {}
                for i, info in ipairs(group) do
                    table.insert(leadInfo.members, info.id)
                    area = area + (info.areaHa or 0)
                    gross = gross + (info.areaGrossHa or info.areaHa or 0)
                    excluded = excluded + (info.excludedHa or 0)
                    table.insert(names, {name = info.leadName or info.name, number = info.number or 0})
                    if info.farmlandId ~= nil then
                        table.insert(farmlands, info.farmlandId)
                    end
                    for _, ex in ipairs(info.exclusions or {}) do
                        table.insert(exclusions, ex)
                    end
                    if (info.crop ~= nil and info.crop.index or 0) ~= leadCrop then
                        leadInfo.cropsDiffer = true
                    end
                    if i > 1 then
                        info.mergedInto = lead
                        removed[info.id] = true
                        A.members[info.id] = info
                        if leadInfo.mission == nil and info.mission ~= nil then
                            leadInfo.mission = info.mission
                        end
                    end
                end
                FarmOps.sortBy(names, function(n) return n.number end)
                local plain = {}
                for _, n in ipairs(names) do
                    table.insert(plain, tostring(n.name))
                end
                leadInfo.merged = true
                leadInfo.mergeGid = entry.gid
                leadInfo.name = table.concat(plain, "+")
                leadInfo.memberNames = table.concat(plain, " + ")
                leadInfo.memberFarmlandIds = farmlands
                leadInfo.areaHa = area
                leadInfo.areaGrossHa = gross
                leadInfo.excludedHa = excluded
                leadInfo.exclusions = exclusions
                status.active = true
            end
        end
        A.status["m" .. tostring(entry.gid)] = status
    end
    return removed
end

-- a field info for an own drawn field, read like FOFields reads the game's fields
function A.customInfo(entry, points, farmId)
    local x, z = A.insidePoint(points)
    local gidNumber = tonumber(entry.gid) or 0
    local info = {id = "c" .. tostring(entry.gid), name = tostring(entry.name or "?"), number = A.CUSTOM_NUMBER + gidNumber,
                  areaHa = A.polygonArea(points) / 10000, x = x, z = z, ownerFarmId = farmId, isOwn = true,
                  isCustom = true, customGid = entry.gid, polygon = points, excludedHa = 0, exclusions = {}}
    info.areaGrossHa = info.areaHa
    local _, farmlandId = A.ownerAt(x, z)
    if farmlandId ~= nil and farmlandId > 0 then
        info.farmlandId = farmlandId
    end
    if FOFields ~= nil and FOFields.readGround ~= nil then
        FOFields.readGround(x, z, info)
    end
    if FOPF ~= nil and FOPF.isActive ~= nil and FOPF.readAt ~= nil and FOPF.isActive() then
        info.pf = FOPF.readAt(x, z, info.crop ~= nil and info.crop.name or nil)
    end
    info.needs = FOFields ~= nil and FOFields.computeNeeds ~= nil and FOFields.computeNeeds(info) or {}
    info.topNeed = info.needs[1]
    return info
end

local function applyOwnFields(list, farmId)
    for _, entry in ipairs(A.list(A.KIND_FIELD, farmId)) do
        local points = A.decodePoints(entry)
        local status = {active = false, points = points}
        if points == nil then
            status.reason = "area_reasonBroken"
        else
            local owned = true
            for _, p in ipairs(points) do
                if not A.farmOwnsPoint(farmId, p[1], p[2]) then
                    owned = false
                end
            end
            if not owned then
                status.reason = "area_reasonLandNotOwn"
            else
                table.insert(list, A.customInfo(entry, points, farmId))
                status.active = true
            end
        end
        A.status["c" .. tostring(entry.gid)] = status
    end
end

local function applyNotes(byId, farmId)
    local fromMember = {}
    for _, entry in ipairs(A.list(A.KIND_NOTE, farmId)) do
        local id = entry.field
        local info = byId[id]
        if info == nil and A.members[id] ~= nil then
            -- a merged member's note shows on its lead when the lead has none
            info = byId[A.members[id].mergedInto]
            if info ~= nil then
                table.insert(fromMember, {info = info, entry = entry})
            end
        elseif info ~= nil and info.isOwn then
            info.note = entry.note ~= "" and entry.note or nil
            info.label = entry.label ~= "" and entry.label or nil
            info.labelColor = entry.color ~= "" and entry.color or nil
            info.noteSet = true
        end
    end
    for _, item in ipairs(fromMember) do
        local info, entry = item.info, item.entry
        if not info.noteSet then
            info.note = info.note or (entry.note ~= "" and entry.note or nil)
            info.label = info.label or (entry.label ~= "" and entry.label or nil)
            info.labelColor = info.labelColor or (entry.color ~= "" and entry.color or nil)
        end
    end
end

-- the short text other modules may show ("merged: 12 + 13  ·  2 excluded areas, -0.40 ha")
function A.describe(info)
    local parts = {}
    if info.merged and info.memberNames ~= nil then
        table.insert(parts, FarmOps.text("area_noteMerged", info.memberNames))
    end
    local count = #(info.exclusions or {})
    if count > 0 then
        local minus = "-" .. FarmOps.formatArea(info.excludedHa or 0, 2)
        if count == 1 then
            table.insert(parts, FarmOps.text("area_noteExcludedOne", minus))
        else
            table.insert(parts, FarmOps.text("area_noteExcluded", count, minus))
        end
    end
    if info.isCustom then
        table.insert(parts, FarmOps.text("area_noteCustom"))
    end
    if #parts == 0 then
        return nil
    end
    return table.concat(parts, "  ·  ")
end

function A.postProcess(list)
    A.members = {}
    A.status = {}
    if list == nil or FOShared == nil or FOShared.list == nil then
        return list
    end
    local farmId = FarmOps.getFarmId()
    if farmId == nil or farmId <= 0 then
        return list
    end
    local byId = {}
    for _, info in ipairs(list) do
        if info.id ~= nil then
            byId[info.id] = info
        end
        if info.isOwn then
            info.areaGrossHa = info.areaHa or 0
            info.excludedHa = 0
            info.exclusions = {}
        end
    end
    applyExclusions(byId, farmId)
    local removed = applyMerges(byId, farmId)
    local out = {}
    for _, info in ipairs(list) do
        if info.id == nil or not removed[info.id] then
            table.insert(out, info)
        end
    end
    applyOwnFields(out, farmId)
    for _, info in ipairs(out) do
        if info.id ~= nil then
            byId[info.id] = info
        end
    end
    applyNotes(byId, farmId)
    for _, info in ipairs(out) do
        if info.isOwn then
            info.areaNote = A.describe(info)
        end
    end
    return out
end

-- the status of an entry from the last postProcess: {active, reason, ...}; key "m"/"x"/"c" .. gid
function A.getStatus(key)
    if FOFields ~= nil and FOFields.getAll ~= nil then
        FOFields.getAll()
    end
    return A.status[key]
end
