# FarmOps developer guide

FS25 script mod (Lua 5.1). One window (`Alt+C`) with 17 modules in a side menu; each module has tabs; each tab is a
Lua function that returns a **view model**; the generic screen (`scripts/gui/FOScreen.lua`) draws it. Nothing in the
screen knows about the game's data.

## Rules (all code)

- Lua **5.1** only (no `goto`, `//`, bit operators). **No `pcall` / `xpcall`** (GIANTS' ModHub check refuses them):
  check every game value for `nil` instead. Lines at most 200 characters.
- **Own code and own wording.** `FS25_FarmAssistent` (another author's mod, all rights reserved) may be read only to
  learn which game functions exist. Never copy its code, structure, texts or names.
- Never change game state except through the game's own events/functions (repair, buy, start a job, ...), and only
  after the player confirmed (`ctx.confirm`). Read-only is the default.
- Multiplayer: the window runs on every player's PC. Data reads must work on a client (no server-only fields
  without a fallback). Changes to the game go through the game's events (`g_client:getServerConnection():sendEvent(...)`).
- Every text the player sees comes from `FarmOps.text(key, ...)` (local `T`), defined in `tools/l10n/<area>.py`
  in English and German (the other 25 languages: `tools/l10n/i18n/<lang>/`, see below). Text keys of one area start with that area's prefix (e.g. `anim_`, `prod_`).

## Files

| Path | What |
|------|------|
| `scripts/FarmOps.lua` | core: `FarmOps.text`, formatters, colors, `registerModule`, helpers (read it) |
| `scripts/data/FOData.lua` | cache `FOData.cached(name, ttlMs, fn)`, alert registry, placeable/vehicle helpers |
| `scripts/data/FAS<Domain>.lua` | readers of one domain (fields, animals, ...) and that domain's alert source |
| `scripts/views/FOView<Module>.lua` | one module: its tabs' build functions, `FarmOps.registerModule{...}` |
| `scripts/gui/FOScreen.lua` | the window; its header documents the view model |
| `tools/l10n/<area>.py` | `TEXTS = {"key": ("English", "Deutsch")}`; `python tools/make_l10n.py` writes `translations/` |
| `tools/l10n/i18n/<lang>/<area>.py` | the other languages: `{"key": ("text", "the English it was made from")}`, made by `tools/l10n_sheets.py import` |
| `tools/l10n/desc/<lang>.txt` | the mod description per language; `make_l10n.py` writes them into `modDesc.xml` |
| `tests/fakegame.lua` | the fake game for the offline tests (shared; don't edit, add your own fakes instead) |
| `tests/fake/<area>.lua` | your domain's fake game objects (loaded after fakegame.lua) |
| `tests/test_offline.py` | builds every tab of every module through the fake window; `python tests/test_offline.py` |

Load order is `modDesc.xml` `<extraSourceFiles>` (already lists every file). Data files load before views.

## Modules and tab ids (fixed; other modules link to them)

| Module | Tabs |
|--------|------|
| home | overview, todo, notifications, activity, statistics, goals, search |
| map | crops, growth, soil, farmlands, machines, pins, areas (FOViewAreas, added with `FarmOps.addTab`), objects |
| calendar | crops, fields, month, year, schedule, weather |
| fields | list, soil, history, farmlands, analysis |
| work | list, bytype, schedule, plan, history, rules, inputs |
| plan | plan, rotation, demand, forecast, suggest, calendar, why, settings |
| animals | barns, herds, feed, products, breeding, productivity, history, planner |
| production | plants, recipes, stock, profit, chains, analysis |
| storage | goods, locations, bunkers, objects, tanks, history, forecast |
| machines | fleet, availability, location, attention, service, helpers, history, costs |
| contracts | available, ranking, active, finished, profit, admin |
| economy | overview, income, expenses, history, profitability, budget, loan, assets |
| market | prices, deals, advisor, stations, history, comparison, demands |
| advisor | overview, margins, land, loan, alerts |
| reports | briefing, review, health, fieldmap, ranking |
| multiplayer | players, farms, tasks, activity, roles, admin |
| settings | look, hud, notify, menu, data, game, integrations, modules |

Full modules (8 tabs): map, plan, animals, machines, economy, settings. A new tab there replaces nothing: split the
module's content or ask first.

Titles: text keys `module_<id>` (in `tools/l10n/core.py`, done) and `tab_<module>_<tab>` (your area's file, except
home/map/calendar/fields/work/plan which are in core.py).

## A module

```lua
local T = function(key, ...) return FarmOps.text(key, ...) end
local F = FarmOps

local function buildBarns(ctx)
    local rows = {}
    for _, barn in ipairs(FOAnimals.getBarns()) do
        table.insert(rows, {key = barn.key, icon = "animal", cells = {name = barn.name, count = tostring(barn.count)},
                            sort = {count = barn.count}})
    end
    return {
        kpis = {{label = T("anim_kpiAnimals"), value = "12", sub = T("anim_kpiAnimalsSub"), icon = "animal"}},
        columns = {{key = "name", title = T("anim_colName")}, {key = "count", title = T("anim_colCount"), w = 90, align = "right"}},
        rows = rows,
        sort = {key = "name"},
        empty = T("anim_noBarns"),
        detail = function(row, c) return {title = ..., lines = {...}, actions = {...}} end,
    }
end

FarmOps.registerModule({id = "animals", tabs = {{id = "barns", build = buildBarns}, ...}})
```

`scripts/views/FOViewFields.lua` is a complete example (KPIs, bars, badges, filter button, details, actions,
navigation to other modules). Copy its style.

### View model (full reference: header of `scripts/gui/FOScreen.lua`)

- `kpis`: up to 5 tiles `{label, value, sub, color, icon, progress}`. Always give 3-5.
- `columns`: `{key, title, w (px, nil = share the rest), align, kind}`; kind `text` (default), `bar`
  (cell `{value = 0..1, text, color}`), `badge` (cell `{text, color}`), `months` (cell `{[1..12] = {color, alpha, text}}`).
  Limits per row: 8 text, 2 bar, 2 badge, 1 months column. Table width is about 900 px.
- `rows`: `{key (unique!), icon, iconColor, cells = {[colKey] = value}, sort = {[colKey] = number|string}, dim}`.
  `icon` is a sheet cell name (below) or `{file = "path.dds", cell = "fallback"}` (shop image, fill type icon).
- `sort = {key, desc}`: default order; the player can click any header.
- `detail(row, ctx)` returns `{title, sub, image, icon, iconColor, badge = {text, color}, lines = {{label, value, color,
  bar = 0..1, barColor, header = bool}} (13 max), notes = "text" (5 lines), chart = {title, bars = {{value, label, color}}}
  (12 max, instead of notes), actions = {{text, run = function(row, ctx) ... end, enabled}} (3 max)}`.
  The first action is also Enter, the second Space, the third X (game buttons at the bottom).
- `summary`: a detail shown when there are no rows.
- `main = "chart"` with `chart = {title, legend, bars = {{value, value2, label, color, color2, text, current}}, format}`
  draws a bar chart (24 bars max, two series) instead of the table.
- `tabAction = {text, run = function(ctx) ... return true end}`: the Extra 2 button (e.g. cycle a filter in `ctx.state`).
- `live = false`: don't rebuild every few seconds.
- An action's `run` returns `true` to rebuild the view. Long work: none (it runs in the frame).

### ctx

`ctx.state` (a table kept per tab while the game runs: filters, ...), `ctx.farmId`, `ctx.now` (`FarmOps.now()`),
`ctx.open(moduleId, tabId, rowKey)` (navigate), `ctx.toast(text, color)`, `ctx.confirm(text, fn)` (Yes/No dialog,
fn runs on Yes; return true from fn to rebuild), `ctx.askText(prompt, default, fn(text))`, `ctx.refresh()`.

### Colors (roles) and icons

Roles: `text dim faint accent onAccent good warn bad info panel panel2 line bg` (+ `violet rose lime`), or
`FarmOps.levelColor(0..1, invert)` (bad → warn → good). Sheet cells (`FOLayout.CELLS`):
`home map calendar field work plan animal factory silo tractor contract coins market people gear logo bell check cross
warn info up down chevron back plus minus pin user clock sun cloud rain drop leaf wheat star search sort eye lock fuel
heart bolt box bale truck refresh snow wrench flag link round circle dot`.

### Helpers (FarmOps.*)

`formatMoney(v)`, `formatSignedMoney(v)`, `formatNumber(v, dec)`, `formatArea(ha, dec)`, `formatVolume(l)`,
`formatVolumeShort(l)`, `formatPercent(0..1)`, `formatHours(h)`, `formatPrice(perLiter)` (per 1000 l),
`formatDistance(m)`, `formatTemperature(c)`, `now()` → `{year, period (1 = March), day, daysPerPeriod, hour,
minute, monotonicDay}`, `periodName(p, short)`, `formatNow()`, `getFarmId()`, `getFarm()`, `getBalance()`,
`hasFarm()`, `isServer()`, `isMultiplayer()`, `isMasterUser()`, `getPlayerPosition()`, `distance()`,
`sortBy(list, keyFn, desc)`, `clamp`, `round`, `lower`, `getStoreImage(xmlFilename)`, `getFillTypeIcon(index)`,
`getFillTypeTitle(index)`, `getFillTypeName(index)`. FOData: `getOwnPlaceablesWith("spec_x")`,
`getPlaceableName(p)`, `getPlaceablePosition(p)`, `getPlaceableKey(p)`, `getVehicles()`.

## Data readers

One file per domain, a global table `FAS<Domain>`, every reader cached:

```lua
function FOAnimals.getBarns()
    return FOData.cached("animals.barns", 3000, function()
        local list = {}
        for _, placeable in ipairs(FOData.getOwnPlaceablesWith("spec_husbandryAnimals")) do ... end
        return list
    end)
end
```

Read every game field defensively (`x ~= nil and x.y ~= nil`, `obj.method ~= nil and obj:method()`). Comment in the
file header which game functions/fields are used and how sure you are (game source line, or "unverified").

### Alerts

```lua
FOData.registerAlertSource("animals", function()
    return {{key = "anim_food_" .. barn.key, severity = FOData.SEVERITY_WARN, module = "animals", tab = "feed",
             rowKey = barn.key, title = T("anim_alertFood", barn.name), text = T("anim_alertFoodText", ...), icon = "animal"}}
end)
```

The source id is the notification category: the setting `notify<Id>` (notifyAnimals, notifyProduction,
notifyStorage, notifyMachines, notifyContracts, notifyMarket, notifyFields) switches its pop-ups off. Severity 2+
becomes a notification and a badge in the side menu; keep alerts few and real (a key must stay stable while the
problem lasts). A module may count its own badge instead: `badge = function() return count, severity end` in
`registerModule` (severity optional; without it the badge takes the color of the module's worst alert, yellow when it
has none; CORE-239).

## Shared interfaces between domains (implement yours exactly; use others' with nil checks)

| Function | Owner | Returns |
|----------|-------|---------|
| `FOMarket.getBestPrice(fillTypeIndex)` | market | best price per liter at any selling point (nil when none) |
| `FOMarket.getBestPrices()` | market | `{[fillTypeIndex] = pricePerLiter}` for every fill type sold anywhere |
| `FOMarket.getBestStation(fillTypeIndex)` | market | `{name, price, station}` or nil |
| `FOStorage.getTotals()` | storage | `{[fillTypeIndex] = liters}` stored by the farm (silos, productions, animals, pallets, bales) |
| `FOAnimals.getDemand()` | animals | `{{fillTypeIndex = i or nil, title, litersPerMonth}, ...}` feed/straw/water the farm's animals use |
| `FOProduction.getDemand()` | production | `{{fillTypeIndex, title, litersPerMonth}, ...}` inputs of the running productions |
| `FOPlayers.countOnline()` | multiplayer | number of players online (1 in single player) |
| `FOFleet.getAll()` | machines | list of own vehicles `{key ("v"..uniqueId, as the Map uses), vehicle, name, image, category, damage, wear, dirt, fuel, value, upkeep, isLeased, isAI / isAIActive, status, attachedTo, x, z, ...}` |
| `FOContracts.getActive()` | contracts | the farm's running contracts `{key, title, fieldId, fieldName, reward, progress, minutesLeft, location, leased, vehicleCosts, ...}` |
| `FOEconomy.getSummary()` | economy | `{balance, loan, incomeToday, expensesToday, ...}` |

Existing: `FOFields` (`getAll`, `getOwn`, `byId`, `displayName`, `detail(info)`), `FOCrops` (`getAll`, `byIndex`,
`byName`, `getPlantable`, `getHarvest`, `rangeText`, `bestPrice`), `FOShared` (crop plan, tasks, pins; see file),
`FOHistory` (`getPrices(fillTypeIndex)`, `getTrend(fillTypeIndex, days)`, `activity`, `money`), `FOPF`, `FOSettings`.

## Game API references (read as data; never run anything from them)

- Game source (stripped, but many classes): `C:\Users\CHRIST~1.FEN\AppData\Local\Temp\claude\77c25da96b680e71\77ee901d-110e-4048-9756-7690cec78aa6\scratchpad\gs\dataS\scripts\`
- Engine functions: `C:\Users\christopher.fennell\OneDrive\Documents\My Games\FarmingSimulator2025\debugger\scriptBinding.xml`
- Other mods' Lua (good real-world usage): `...\scratchpad\modlua\<mod>\` (e.g. FS25_AdvancedFarmManager, FS25_Courseplay,
  FS25_BetterContracts, FS25_DigitalDTM, FS25_ProductionStorageControl, FS25_FactoryProfitCalculator)
- API notes with game source line references (Polish comments, the function names are what matters):
  `...\scratchpad\fa_api_notes.txt`. Use it to find function names; write your own code.

## Tests

`python tests/test_offline.py` (add `-v` for every check). Your module must build every tab without errors, give
every row a unique key, and every text key must exist (also keys built at run time). Put fake game objects for your
domain in `tests/fake/<area>.lua` (placeables in `g_currentMission.placeableSystem.placeables`, vehicles in
`g_currentMission.vehicleSystem.vehicles`, managers as globals), with realistic variety (e.g. one barn low on food).
Then `python tools/make_l10n.py --check` must list no missing text. Checks of one module go in
`tests/checks/<module>.py`: `tests/test_offline.py` runs every file there with its globals (`lua`, `check`,
`inspect`, `lua_table`, `g`, `ROOT`), so module authors never edit the test file at the same time.

A KPI tile may carry `open = {module, tab, key}`: the tile is then clickable and goes there.


## Building blocks added in the parity round

The mod is **FarmOps** (was Farm Assist): Lua tables `FarmOps` / `FO<Name>`, text keys `fo_<key>`, files `scripts/FO*.lua`.

- **Tabs from another file**: `FarmOps.addTab(moduleId, {id = "analysis", build = fn}, "afterTabId")`. A module shows
  at most **8 tabs** (window limit); the title text is `tab_<module>_<tab>`. Existing tab ids never change (links).
- **A module's own settings**: `FOSettings.register({key = "workFertThreshold", kind = "choice", default = 2,
  choices = {1, 2, 3}, group = "<moduleId>", show = fn})` when the script loads; `FOSettings.get(key)`. Texts
  `set_<key>` and `set_<key>_desc`. Settings > Modules lists every setting whose group is a module id.
- **Farm data shared through the server** (like the crop plan): `FOShared.registerKind(kind, {max = 200,
  validate = function(record, data, senderFarmId, isAdmin) return true end})` when the script loads, then
  `FOShared.put(kind, gid or nil, data)`, `FOShared.remove(kind, gid)`, `FOShared.get(kind, gid)`,
  `FOShared.list(kind)` (copies with `.gid`). `data` is a flat table of strings / numbers / booleans. Saved with the
  savegame, sent to joining players, only the farm's players (or an admin) can change it. `put` returns false when
  refused locally; in multiplayer the change shows after the server echoes it (rebuild a moment later).
- **Logs the server keeps** (history that is complete even while no player was online):
  `FOServerLog.register(name, {max = 2000})`; on the server / in single player `FOServerLog.append(name, farmId,
  entry)` (entry = flat table; gets `.seq` and `.day`); `FOServerLog.addDailySampler(name, function(farmId) return
  entry end)` runs once per in-game day for every farm - it must read THAT farm's data (pass farmId to the readers,
  never `FarmOps.getFarmId()`); anywhere `FOServerLog.get(name, farmId)` (a client gets what it has and fetches newer
  entries in the background; the view simply shows what is there).
- **Game hooks**: `Utils.appendedFunction` / `prependedFunction` / `overwrittenFunction` on a game class, in your own
  file, at load time, with nil checks (`if Class ~= nil and Class.fn ~= nil then`). Never change the original's
  arguments or results; never let an error out of your part (check every value). Server-only work checks
  `FarmOps.isServer() or not FarmOps.isMultiplayer()`.
- **Map tools**: a map view may set `map.onClick = function(x, z, ctx) ... end` (gets every click instead of `pick`;
  return true to rebuild or a row key to select) and `map.shapes = {{points = {{x, z}, ...}, color = role,
  closed = bool, label = text, vertices = bool}}` (dotted outlines drawn over the map).
- **Field areas**: `FOFieldAreas.postProcess(list)` (if defined) gets every field info after reading and returns the
  list to use: merge fields, subtract excluded areas, add own drawn fields.
- **Own language**: `FarmOps.languageTexts = {["fo_key"] = "text", ...}` makes `FarmOps.text` use those texts first.
- `FarmOps.guard(name, fn, ...)` runs fn and catches an error (logged); use it around anything risky in hooks.

## Who owns which files in the parity round

| Area | Files (create / edit only these) |
|------|-----------|
| Economy + Market | `data/FOEconomy.lua`, `data/FOMarket.lua`, `data/FOMoneyLog.lua`, `views/FOViewEconomy.lua`, `views/FOViewMarket.lua`, `tools/l10n/economy.py`, `market.py`, `tests/fake/economy.lua`, `market.lua` |
| Fields + Field work + Crop plan | `data/FOFields.lua`, `data/FOCrops.lua`, `data/FOHarvestLog.lua`, `data/FOTreatments.lua`, `views/FOViewFields.lua`, `FOViewWork.lua`, `FOViewPlan.lua`, `tools/l10n/fields.py`, `work.py`, `plan.py`, `tests/fake/fields.lua` |
| Map + Precision Farming + HUD | `gui/FOMap.lua`, `views/FOViewMap.lua`, `data/FOPF.lua`, `data/FOMapLayers.lua`, `FOHud.lua`, `tools/l10n/map.py`, `hud.py`, `tests/fake/map.lua` |
| Field areas | `data/FOFieldAreas.lua`, `views/FOViewAreas.lua`, `tools/l10n/areas.py`, `tests/fake/areas.lua` |
| Animals + Production + Storage | `data/FOAnimals.lua`, `FOProduction.lua`, `FOStorage.lua`, `FOSnapshots.lua`, their views, `tools/l10n/animals.py`, `production.py`, `storage.py`, their fakes |
| Machines + Contracts | `data/FOFleet.lua`, `FOContracts.lua`, `FOFleetLog.lua`, their views, `tools/l10n/machines.py`, `contracts.py`, their fakes |
| Home + Calendar + Multiplayer + Settings | `views/FOViewHome.lua`, `FOViewCalendar.lua`, `FOViewMultiplayer.lua`, `FOViewSettings.lua`, `data/FOPlayers.lua`, `FOReminders.lua`, `FOIntegrations.lua`, `tools/l10n/home.py`, `calendar.py`, `multiplayer.py`, `settings.py`, their fakes |

Everything else (core, screen, shared store, server log, events, settings core, history, notify, layout, fakegame,
tests runner, core.py texts) is the lead's: ask in your report instead of editing.
