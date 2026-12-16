<p align="center">
  <a href="https://github.com/DTM-Mods"><img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/dtm-header.jpg" alt="DTM Mods by PropaineX & Fennell" width="100%"></a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/icons/FS25_FarmOps.png" alt="FarmOps icon" width="128">
</p>

<h1 align="center">FarmOps</h1>

<p align="center">
  <img src="https://img.shields.io/badge/Farming%20Simulator-25-2E6B4F" alt="Farming Simulator 25">
  <a href="https://github.com/DTM-Mods/FS25_FarmOps/releases/latest"><img src="https://img.shields.io/github/v/release/DTM-Mods/FS25_FarmOps?label=version&color=D9A441" alt="Latest version"></a>
  <a href="https://github.com/DTM-Mods"><img src="https://img.shields.io/badge/DTM-Mods-143326" alt="DTM Mods"></a>
</p>

<p align="center">
  <b>One window for running the whole farm: what to do next, where, and whether it pays.</b><br>
  <sub>by Fennell</sub>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/features.jpg" alt="Features" width="100%">
</p>

Press **Alt+C** and FarmOps opens over the game: seventeen modules down the side, each with its own tabs, summary
tiles on top, a sortable list and a details card with buttons. It reads your savegame as it is right now (fields,
crops, animals, productions, storage, machines, contracts, money, prices) and turns it into a to-do list.

<p align="center">
  <img src="previews/shots/fields_list.png" alt="Mock-up of the Fields module: own fields with crop, growth, state, fertilizer and what each needs, and the details card of field 1" width="100%">
  <sub>Drawn from FarmOps's real screen code with a test savegame, not an in-game screenshot (crop icons and shop
  pictures show as "img"). Every tab is in <a href="previews/shots/">previews/shots/</a>.</sub>
</p>

### Modules

| Module | Tabs |
|---|---|
| Home | Overview (the farm at a glance, what needs you now), To do (everything waiting, from every module), Notifications, Activity, Statistics (the farm over time), Goals (shared by the farm), Search (fields, machines, goods, contracts, players ... in one box) |
| Map | The game's map with crop, growth, soil and farmland layers (wheel zooms, drag moves, click a field), your machines, shared map pins, Areas (merge fields, cut out areas, draw your own fields, notes), Objects (buildings, selling points, productions). The legend also switches overlays, filters fields and has a measure tool; Precision Farming layers and soil sampling |
| Calendar | Crop calendar (sowing and harvest months of every crop), My fields over the year, This month, Year (the next 12 months: sowings, harvests, contracts, births, best month to sell), Reminders (shared), Weather (forecast with spraying and harvest windows) |
| Fields | All fields (crop, growth, fertilizer, lime, weeds, stones, what each needs), Soil (with Precision Farming: soil type, pH, nitrogen), History, Farmlands (buy and sell land), Analysis (what each harvest brought per hectare) |
| Field work | Work list (every job, most urgent first, and why), By work, Schedule (the next 12 months), Treatment plan (shared: planned / done / skipped, who and when), Done work, Rules (your own thresholds), Inputs (seed, fertilizer, lime and herbicide needed against stock) |
| Crop plan | 5-year plan per field, Rotation advice, Demand (what animals and productions use against stock and harvest), Forecast (yield and income), Suggestions (with cover crops), Calendar, Why (the reasons step by step), Settings (crops the farm leaves out) |
| Animals | Barns, Herds, Feed (days left), Products, Breeding, Productivity (what holds it back), History (daily), Feed planner (mixed rations from your stock) |
| Production | Productions, Recipes (switch them on and off), Stock, Profit per hour, Chains (where every input comes from), Analysis (daily) |
| Storage | Every good on the farm, by location, bunker silos, pallets and bales, Tanks, History (daily), Forecast (when feed and inputs run out) |
| Machines | Fleet, Availability (free machines and the best set for each kind of job), Location (distance, GPS target, get in), Needs attention, Service (repair and repaint), Helpers, History (hours, repairs, value), Costs |
| Contracts | Available (accept), Best per hour (expected profit per hour), Active, Finished, Profit, Board (contracts per farm, admins set the limit) |
| Economy | Overview (with a 12-month cash-flow forecast), Income, Expenses, History (month by month), Profitability (per area), Budget (monthly limits, shared), Loan, Farm value |
| Market | Best prices and where to sell, the value of your stock, Sell advisor (where and when), selling points, price history, Comparison, special demands |
| Advisor | Overview, Crop margins (seed, fertilizer, lime, herbicide and fuel per ha against yield x price; the crop suggestions rank by it), Land deals (farmland for sale ranked by payback), Loan (repay or borrow, keeping a cash buffer), Price alerts (the farm's target prices, a notification when one is reached) |
| Reports | Briefing (each in-game morning: yesterday's money, harvests, animals, machines; today's weather, jobs, reminders, contracts), Year review (against last year), Farm health (a score from 0 to 100 with tips), Field map (fields by yield, profit or idle days), Field ranking |
| Multiplayer | Players, Farms, a shared Task board, Activity, Roles (farm permissions), Admin (server overview for admins) |
| Settings | Look (10 themes, accent colors, language), HUD, Notifications, Menu (hide modules), Data, Game (the savegame's settings), Integrations (known mods and DLCs), Modules (every module's own settings) |

**HUD**: a small panel with your balance, the most urgent alert and, while you stand on a field, its crop, growth,
what it needs and the Precision Farming soil data; what the machine you drive is doing (spraying at which rate,
harvesting into which tank) and the nearest field that needs work. Size and content are set in Settings, and you can drag
the panel to any spot (Settings > HUD > HUD position > Move with the mouse).

**Notifications**: when something needs you (a field is ready, a barn runs out of food, a production lacks inputs, a
machine is badly damaged), FarmOps shows the game's own notification once and keeps it in Home > Notifications.
Each area can be switched off in Settings.

**Languages**: all 27 languages of the game. FarmOps follows the game's language, or Settings > Look > Language
picks another one for FarmOps alone. The translations are new: corrections are welcome as an issue or pull
request (texts in `tools/l10n/i18n/<language>/`).

**Changes go through the game**: repairing, accepting a contract, buying land or switching a recipe uses the game's
own functions and prices, and always asks first.

### Multiplayer

Supported. The window runs on each player's PC. The crop plan, the task board, map pins, the treatment plan,
reminders, goals, budgets and field areas belong to the farm: the server saves them with the savegame (`farmOps.xml`)
and only that farm's players (or an admin) can change them. The server also keeps daily logs for every farm (money,
harvests, machines, animals, productions, stock; `farmOpsLogs.xml`) and sends them to the farm's players, so everybody
sees the same history. Each player's settings, notifications and price history stay on their own PC
(`modSettings/FS25_FarmOps/`).

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/installation.jpg" alt="Installation" width="100%">
</p>

Download `FS25_FarmOps.zip` from the [latest release](https://github.com/DTM-Mods/FS25_FarmOps/releases/latest)
and put it in `Documents/My Games/FarmingSimulator2025/mods` without unzipping or renaming it. In multiplayer the server
and every player need the same zip. Change the key under Settings > Controls ("FarmOps").

See [PATCH_NOTES.md](PATCH_NOTES.md) for what changed in each version.

<details>
<summary><b>For developers</b></summary>

`docs/DEV_GUIDE.md` explains the structure: one generic screen (`scripts/gui/FOScreen.lua`) draws view models that
each module's tabs return (`scripts/views/`), from readers in `scripts/data/`.

- Texts: English and German in `tools/l10n/<area>.py`; the other 25 languages in `tools/l10n/i18n/<lang>/<area>.py`
  (`python tools/l10n_sheets.py status` lists what is missing or older than the English; `export` / `import`
  move translation sheets in and out); the mod description of each language in `tools/l10n/desc/<lang>.txt`.
- Generated, edit the generators: `tools/make_gui.py` (window XML + `scripts/gui/FOLayout.lua`), `tools/make_textures.py`
  (`gui/farmOps_ui.dds`), `tools/make_l10n.py` (`translations/` from `tools/l10n/*.py`), `tools/make_icon.py`.
- Tests: `python tests/test_offline.py` (Lua 5.1 via `lupa`, a fake game and a fake GUI built from the real XML;
  `--shots` draws every tab to `previews/shots/`).
- Build: `python tools/build_zip.py` (writes `dist/FS25_FarmOps.zip` and checks it).
- Console: `farmOpsInfo` prints what FarmOps sees in the savegame.

</details>

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/license.jpg" alt="License" width="100%">
</p>

MIT, see [LICENSE](LICENSE).

---

<p align="center">
  <a href="https://github.com/DTM-Mods"><img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/dtm-intro.gif" alt="DTM Mods by PropaineX & Fennell" width="420"></a><br>
  <sub>Part of <a href="https://github.com/DTM-Mods">DTM Mods</a> (Designed To Manage) by PropaineX & Fennell</sub><br><br>
  <a href="https://ko-fi.com/dtmmods"><img src="https://img.shields.io/badge/Ko--fi-support%20DTM%20Mods-1F4D3A?logo=kofi&logoColor=F4F1E8" alt="Support DTM Mods on Ko-fi"></a>
  <a href="https://www.paypal.com/donate/?business=dtmmods%40gmail.com&amp;no_recurring=0&amp;item_name=DTM+Mods&amp;currency_code=USD"><img src="https://img.shields.io/badge/PayPal-donate-1F4D3A?logo=paypal&logoColor=F4F1E8" alt="Donate to DTM Mods with PayPal"></a><br>
  <a href="https://www.youtube.com/@DTMMods"><img src="https://img.shields.io/badge/YouTube-videos-1F4D3A?logo=youtube&logoColor=F4F1E8" alt="DTM Mods on YouTube"></a>
  <a href="https://dtmmods.itch.io"><img src="https://img.shields.io/badge/itch.io-our%20mods-1F4D3A?logo=itchdotio&logoColor=F4F1E8" alt="DTM Mods on itch.io"></a>
  <a href="https://www.kingmods.net/en/profile/dtmmods"><img src="https://img.shields.io/badge/KingMods-our%20mods-1F4D3A" alt="DTM Mods on KingMods"></a>
</p>
