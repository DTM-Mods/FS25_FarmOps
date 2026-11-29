<p align="center">
  <a href="https://github.com/DTM-Mods"><img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/dtm-header.jpg" alt="DTM Mods by PropaineX & Fennell" width="100%"></a>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/icons/FS25_FarmAssist.png" alt="Farm Assist icon" width="128">
</p>

<h1 align="center">Farm Assist</h1>

<p align="center">
  <img src="https://img.shields.io/badge/Farming%20Simulator-25-2E6B4F" alt="Farming Simulator 25">
  <a href="https://github.com/DTM-Mods/FS25_FarmAssist/releases/latest"><img src="https://img.shields.io/github/v/release/DTM-Mods/FS25_FarmAssist?label=version&color=D9A441" alt="Latest version"></a>
  <a href="https://github.com/DTM-Mods"><img src="https://img.shields.io/badge/DTM-Mods-143326" alt="DTM Mods"></a>
</p>

<p align="center">
  <b>One window for running the whole farm: what to do next, where, and whether it pays.</b><br>
  <sub>by Fennell</sub>
</p>

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/features.jpg" alt="Features" width="100%">
</p>

Press **Alt+C** and Farm Assist opens over the game: fifteen modules down the side, each with its own tabs, summary
tiles on top, a sortable list and a details card with buttons. It reads your savegame as it is right now (fields,
crops, animals, productions, storage, machines, contracts, money, prices) and turns it into a to-do list.

<p align="center">
  <img src="previews/shots/fields_list.png" alt="Mock-up of the Fields module: own fields with crop, growth, state, fertilizer and what each needs, and the details card of field 1" width="100%">
  <sub>Drawn from Farm Assist's real screen code with a test savegame, not an in-game screenshot (crop icons and shop
  pictures show as "img"). Every tab is in <a href="previews/shots/">previews/shots/</a>.</sub>
</p>

### Modules

| Module | Tabs |
|---|---|
| Home | Overview (the farm at a glance, what needs you now), To do (everything waiting, from every module), Notifications, Activity |
| Map | The game's map with crop, growth, soil and farmland layers (wheel zooms, drag moves, click a field), your machines, shared map pins |
| Calendar | Crop calendar (sowing and harvest months of every crop), My fields over the year, This month |
| Fields | All fields (crop, growth, fertilizer, lime, weeds, stones, what each needs), Soil (with Precision Farming: soil type, pH, nitrogen), History, Farmlands (buy and sell land) |
| Field work | Work list (every job, most urgent first, and why), By work, Schedule (the next 12 months) |
| Crop plan | 5-year plan per field, Rotation advice, Demand (what animals and productions use against stock and harvest), Forecast (yield and income), Suggestions |
| Animals | Barns, Herds, Feed (days left), Products, Breeding |
| Production | Productions, Recipes (switch them on and off), Stock, Profit per hour |
| Storage | Every good on the farm, by location, bunker silos, pallets and bales |
| Machines | Fleet, Needs attention, Service (repair and repaint), Helpers, Costs |
| Contracts | Available (accept), Active, Finished, Profit |
| Economy | Overview, Income, Expenses, Loan, Farm value |
| Market | Best prices and where to sell, the value of your stock, selling points, price history, special demands |
| Multiplayer | Players, Farms, a shared Task board, Activity |
| Settings | Look (10 themes, accent colours), HUD, Notifications, Menu (hide modules), Data |

**HUD**: a small panel with your balance, the most urgent alert and, while you stand on a field, its crop, growth,
what it needs and the Precision Farming soil data. Corner, size and content are set in Settings.

**Notifications**: when something needs you (a field is ready, a barn runs out of food, a production lacks inputs, a
machine is badly damaged), Farm Assist shows the game's own notification once and keeps it in Home > Notifications.
Each area can be switched off in Settings.

**Changes go through the game**: repairing, accepting a contract, buying land or switching a recipe uses the game's
own functions and prices, and always asks first.

### Multiplayer

Supported. The window runs on each player's PC. The crop plan, the task board and the map pins belong to the farm:
the server saves them with the savegame (`farmAssist.xml`) and only that farm's players (or an admin) can change them.
Each player's settings and history stay on their own PC (`modSettings/FS25_FarmAssist/`).

<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/installation.jpg" alt="Installation" width="100%">
</p>

Download `FS25_FarmAssist.zip` from the [latest release](https://github.com/DTM-Mods/FS25_FarmAssist/releases/latest)
and put it in `Documents/My Games/FarmingSimulator2025/mods` without unzipping or renaming it. In multiplayer the server
and every player need the same zip. Change the key under Settings > Controls ("Farm Assist").

See [PATCH_NOTES.md](PATCH_NOTES.md) for what changed in each version.

<details>
<summary><b>For developers</b></summary>

`docs/DEV_GUIDE.md` explains the structure: one generic screen (`scripts/gui/FASScreen.lua`) draws view models that
each module's tabs return (`scripts/views/`), from readers in `scripts/data/`.

- Generated, edit the generators: `tools/make_gui.py` (window XML + `scripts/gui/FASLayout.lua`), `tools/make_textures.py`
  (`gui/farmAssist_ui.dds`), `tools/make_l10n.py` (`translations/` from `tools/l10n/*.py`), `tools/make_icon.py`.
- Tests: `python tests/test_offline.py` (Lua 5.1 via `lupa`, a fake game and a fake GUI built from the real XML;
  `--shots` draws every tab to `previews/shots/`).
- Build: `python tools/build_zip.py` (writes `dist/FS25_FarmAssist.zip` and checks it).
- Console: `fasInfo` prints what Farm Assist sees in the savegame.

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
