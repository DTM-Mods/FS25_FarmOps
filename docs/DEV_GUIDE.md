# FarmAssist developer guide

FS25 script mod (Lua 5.1). One window (`Alt+C`) with 15 modules in a side menu; each module has tabs; each tab is a
Lua function that returns a **view model**; the generic screen (`scripts/gui/FASScreen.lua`) draws it. Nothing in the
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
- Every text the player sees comes from `FarmAssist.text(key, ...)` (local `T`), defined in `tools/l10n/<area>.py`
  in English and German. Text keys of one area start with that area's prefix (e.g. `anim_`, `prod_`).

## Files

| Path | What |
|------|------|
| `scripts/FarmAssist.lua` | core: `FarmAssist.text`, formatters, colours, `registerModule`, helpers (read it) |
| `scripts/data/FASData.lua` | cache `FASData.cached(name, ttlMs, fn)`, alert registry, placeable/vehicle helpers |
| `scripts/data/FAS<Domain>.lua` | readers of one domain (fields, animals, ...) and that domain's alert source |
| `scripts/views/FASView<Module>.lua` | one module: its tabs' build functions, `FarmAssist.registerModule{...}` |
| `scripts/gui/FASScreen.lua` | the window; its header documents the view model |
| `tools/l10n/<area>.py` | `TEXTS = {"key": ("English", "Deutsch")}`; `python tools/make_l10n.py` writes `translations/` |
| `tests/fakegame.lua` | the fake game for the offline tests (shared; don't edit, add your own fakes instead) |
| `tests/fake/<area>.lua` | your domain's fake game objects (loaded after fakegame.lua) |
| `tests/test_offline.py` | builds every tab of every module through the fake window; `python tests/test_offline.py` |

Load order is `modDesc.xml` `<extraSourceFiles>` (already lists every file). Data files load before views.

## Modules and tab ids (fixed; other modules link to them)

| Module | Tabs |
|--------|------|
| home | overview, todo, notifications, activity |
| map | crops, growth, soil, farmlands, machines, pins |
| calendar | crops, fields, month |
| fields | list, soil, history, farmlands |
| work | list, bytype, schedule |
| plan | plan, rotation, demand, forecast, suggest |
| animals | barns, herds, feed, products, breeding |
| production | plants, recipes, stock, profit |
| storage | goods, locations, bunkers, objects |
| machines | fleet, attention, service, helpers, costs |
| contracts | available, active, finished, profit |
| economy | overview, income, expenses, loan, assets |
| market | prices, deals, stations, history, demands |
| multiplayer | players, farms, tasks, activity |
| settings | look, hud, notify, menu, data |

Titles: text keys `module_<id>` (in `tools/l10n/core.py`, done) and `tab_<module>_<tab>` (your area's file, except
home/map/calendar/fields/work/plan which are in core.py).

## A module

```lua
local T = function(key, ...) return FarmAssist.text(key, ...) end
local F = FarmAssist

local function buildBarns(ctx)
    local rows = {}
    for _, barn in ipairs(FASAnimals.getBarns()) do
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

FarmAssist.registerModule({id = "animals", tabs = {{id = "barns", build = buildBarns}, ...}})
```

`scripts/views/FASViewFields.lua` is a complete example (KPIs, bars, badges, filter button, details, actions,
navigation to other modules). Copy its style.

### View model (full reference: header of `scripts/gui/FASScreen.lua`)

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

`ctx.state` (a table kept per tab while the game runs: filters, ...), `ctx.farmId`, `ctx.now` (`FarmAssist.now()`),
`ctx.open(moduleId, tabId, rowKey)` (navigate), `ctx.toast(text, color)`, `ctx.confirm(text, fn)` (Yes/No dialog,
fn runs on Yes; return true from fn to rebuild), `ctx.askText(prompt, default, fn(text))`, `ctx.refresh()`.

### Colours (roles) and icons

Roles: `text dim faint accent onAccent good warn bad info panel panel2 line bg` (+ `violet rose lime`), or
`FarmAssist.levelColor(0..1, invert)` (bad → warn → good). Sheet cells (`FASLayout.CELLS`):
`home map calendar field work plan animal factory silo tractor contract coins market people gear logo bell check cross
warn info up down chevron back plus minus pin user clock sun cloud rain drop leaf wheat star search sort eye lock fuel
heart bolt box bale truck refresh snow wrench flag link round circle dot`.

### Helpers (FarmAssist.*)

`formatMoney(v)`, `formatSignedMoney(v)`, `formatNumber(v, dec)`, `formatArea(ha, dec)`, `formatVolume(l)`,
`formatVolumeShort(l)`, `formatPercent(0..1)`, `formatHours(h)`, `formatPrice(perLiter)` (per 1000 l),
`formatDistance(m)`, `formatTemperature(c)`, `now()` → `{year, period (1 = March), day, daysPerPeriod, hour,
minute, monotonicDay}`, `periodName(p, short)`, `formatNow()`, `getFarmId()`, `getFarm()`, `getBalance()`,
`hasFarm()`, `isServer()`, `isMultiplayer()`, `isMasterUser()`, `getPlayerPosition()`, `distance()`,
`sortBy(list, keyFn, desc)`, `clamp`, `round`, `lower`, `getStoreImage(xmlFilename)`, `getFillTypeIcon(index)`,
`getFillTypeTitle(index)`, `getFillTypeName(index)`. FASData: `getOwnPlaceablesWith("spec_x")`,
`getPlaceableName(p)`, `getPlaceablePosition(p)`, `getPlaceableKey(p)`, `getVehicles()`.

## Data readers

One file per domain, a global table `FAS<Domain>`, every reader cached:

```lua
function FASAnimals.getBarns()
    return FASData.cached("animals.barns", 3000, function()
        local list = {}
        for _, placeable in ipairs(FASData.getOwnPlaceablesWith("spec_husbandryAnimals")) do ... end
        return list
    end)
end
```

Read every game field defensively (`x ~= nil and x.y ~= nil`, `obj.method ~= nil and obj:method()`). Comment in the
file header which game functions/fields are used and how sure you are (game source line, or "unverified").

### Alerts

```lua
FASData.registerAlertSource("animals", function()
    return {{key = "anim_food_" .. barn.key, severity = FASData.SEVERITY_WARN, module = "animals", tab = "feed",
             rowKey = barn.key, title = T("anim_alertFood", barn.name), text = T("anim_alertFoodText", ...), icon = "animal"}}
end)
```

The source id is the notification category: the setting `notify<Id>` (notifyAnimals, notifyProduction,
notifyStorage, notifyMachines, notifyContracts, notifyMarket, notifyFields) switches its pop-ups off. Severity 2+
becomes a notification and a badge in the side menu; keep alerts few and real (a key must stay stable while the
problem lasts).

## Shared interfaces between domains (implement yours exactly; use others' with nil checks)

| Function | Owner | Returns |
|----------|-------|---------|
| `FASMarket.getBestPrice(fillTypeIndex)` | market | best price per liter at any selling point (nil when none) |
| `FASMarket.getBestPrices()` | market | `{[fillTypeIndex] = pricePerLiter}` for every fill type sold anywhere |
| `FASMarket.getBestStation(fillTypeIndex)` | market | `{name, price, station}` or nil |
| `FASStorage.getTotals()` | storage | `{[fillTypeIndex] = liters}` stored by the farm (silos, productions, animals, pallets, bales) |
| `FASAnimals.getDemand()` | animals | `{{fillTypeIndex = i or nil, title, litersPerMonth}, ...}` feed/straw/water the farm's animals use |
| `FASProduction.getDemand()` | production | `{{fillTypeIndex, title, litersPerMonth}, ...}` inputs of the running productions |
| `FASPlayers.countOnline()` | multiplayer | number of players online (1 in single player) |
| `FASFleet.getAll()` | machines | list of own vehicles `{key ("v"..uniqueId, as the Map uses), vehicle, name, image, category, damage, wear, dirt, fuel, value, upkeep, isLeased, isAI / isAIActive, status, attachedTo, x, z, ...}` |
| `FASContracts.getActive()` | contracts | the farm's running contracts `{key, title, fieldId, fieldName, reward, progress, minutesLeft, location, leased, vehicleCosts, ...}` |
| `FASEconomy.getSummary()` | economy | `{balance, loan, incomeToday, expensesToday, ...}` |

Existing: `FASFields` (`getAll`, `getOwn`, `byId`, `displayName`, `detail(info)`), `FASCrops` (`getAll`, `byIndex`,
`byName`, `getPlantable`, `getHarvest`, `rangeText`, `bestPrice`), `FASShared` (crop plan, tasks, pins; see file),
`FASHistory` (`getPrices(fillTypeIndex)`, `getTrend(fillTypeIndex, days)`, `activity`, `money`), `FASPF`, `FASSettings`.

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
Then `python tools/make_l10n.py --check` must list no missing text.
