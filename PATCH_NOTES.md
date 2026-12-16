<p align="center">
  <img src="https://raw.githubusercontent.com/DTM-Mods/.github/main/assets/patch-notes.jpg" alt="Patch notes" width="100%">
</p>

# Patch notes

## 1.3.5.0

- New: **drag the HUD panel** to any spot. Open Settings > HUD > HUD position and pick *Move with the mouse*, or just
  grab it whenever another mod shows the mouse cursor. Your spot is saved, and the panel never ends up off the screen.
- Changed: the panel's top right place is lower, so it no longer covers the game's own messages, and its background is
  less see-through.
- Changed: several new alerts with the same text pop up once instead of filling the screen; all of them are still under
  Home > Notifications.
- Fixed: places that hold only water, like automatic water tanks, no longer warn that they are almost full.

## 1.3.4.3

- Fixed: closing the window saves your settings (and the last tab) at once; it waited about 1.5 seconds before.
- Fixed: the **Home** badge in the side menu turns red when an unread notification is critical; it was always yellow.
- Fixed: a reminder's text is always cut at 120 characters, also where the game's own text functions are missing.
- Fixed: an on / off setting with no value is no longer saved as off, so it keeps its default.
- Removed the *Not used* state of **Storage > Forecast**, which could never show (every need listed is in use).

## 1.3.4.2

- Fixed: **Calendar > Weather** says *Harvest only* on a dry day with frost (only harvesting suits then); it said
  *Wait* before.
- Fixed: **Map > Machines** and the machines on the map no longer show big bags and machines borrowed for a
  contract as your own: the same machines as Machines > Fleet.
- Fixed: a module you hid in Settings > Menu and opened through a link no longer comes back in the side menu (and
  opens) the next time you open the window with *Remember the last tab* on; the window opens at Home instead.

## 1.3.4.1

Bug fixes (1.3.4.0 was never released on its own: its new features are below).

- **Withered and harvested fields** are free this year on every screen: the 5-year plan, suggestions, Demand,
  Forecast, Rotation, Calendar and Field work all take this year's planned crop for them. Before, some screens
  showed next year's crop for a harvested field, a withered field could read "Not planned" but get no suggestion, and
  Demand counted a withered crop as harvest.
- **You hear when the server refuses a change** (multiplayer): the change comes back to you marked refused and the
  window shows "not allowed"; before, nothing happened. The server also refuses plans for fields it doesn't know,
  years outside the plan and crops the game doesn't know.
- **Messages only report what really happened**: *Apply all* counts only the suggestions that went in, *Clear plan*
  says "empty" only when everything was cleared (and only touches your own fields), *Apply* on the *Why* card says
  what went in, and adding a pin to a full farm (40 pins) says so instead of "Pin added".
- **Machines > Service: Repair all** shows what it will really repair and charge (machines away from a workshop
  aren't counted); no button when nothing can be repaired right now.
- **Contracts > Finished and Profit** keep their history after a restart (on this PC, the newest 200).
- Task and pin texts are cut by characters, never in the middle of one (non-Latin languages).
- Settings > Integrations no longer labels mods with the name of their mod group.
- English texts are American English everywhere (color, center, corn, ...).

### 1.3.4.0 (never released on its own)

- **Home > Getting started** (new tab): short guides in the order a new farm needs them, from finding your way around
  the window to setting up and checking the crop plan, field work, money and playing together. Each guide says what a
  screen is for, and *Open* (Enter) takes you there. Asked by a player.
- **Crop plan > Demand answers "did the plan give enough hectares?"**
  - *Extra 2* switches the year, like the 5-year plan: the first year counts your stock and the crops growing now,
    later years only the planned harvest.
  - A new *Area plan / need* column: the hectares planned for a good against the hectares it needs, worked out with
    the crop that gives the most per hectare and your fields' average yield.
  - Tiles: *Plan covers* (goods covered / goods your fields can grow), *Hectares planned* and *Not from fields*.
  - Water, diesel, flour and the like are marked *not a field crop* and listed last; they no longer count as "not
    covered", since no plan can grow them. A crop you left out of the suggestions still counts as a field crop.
- **Tables are centered**: the text in every table's cells is now centered under its heading, like the headings
  (1.3.3.2 centered only the headings).
- The version in the window's corner showed 1.3.3.0 in 1.3.3.1 and 1.3.3.2; it shows the real version again.
- For modders: FarmOps now has written specs (`docs/specs/`, about 1,100 numbered requirements) and its tests name
  the requirements they check.

### Also in this build (the 1.3.3.2 test build)

- **Calendar > My fields explains its letters**: the side card (and the panel when no field is selected) now says what
  S, H and the blue S H cells mean, and which cell is this month. The *Legend* tile shows the letters of your language
  (it showed S · H in every language before). Asked by a player.
- **Table headings are centered** over their columns on every tab.
- English: **"cover crop\1" is now "cover crop"** (the US term), e.g. *Prefer cover crops* in Crop plan > Settings.

## 1.3.3.2

- **Calendar > My fields explains its letters**: the side card (and the panel when no field is selected) now says what
  S, H and the blue S H cells mean, and which cell is this month. The *Legend* tile shows the letters of your language
  (it showed S · H in every language before). Asked by a player.
- **Table headings are centered** over their columns on every tab.
- English: **"cover crop\1" is now "cover crop"** (the US term), e.g. *Prefer cover crops* in Crop plan > Settings.

## 1.3.3.1

- **The plan's first year shows what grows**: a field with a crop in the ground and nothing planned for this year
  now reads "Poppy (growing)" in the 5-year plan and the calendar instead of "Not planned", and the *Not planned*
  tile counts only fields that really have nothing this year. Suggestions start the year after a growing crop, so
  the first year looked empty even after applying them.
- **Apply says what it did**: *Apply* puts only the selected suggestion into the plan; it now tells you which field,
  year and crop went in, and how many suggestions *Apply all* would still take. *Apply all* says how many it added.
- **Clear plan** (Crop plan > Settings, Extra 2): takes every planned crop from this year on out of the plan, for a
  fresh start before *Apply all*. Settings and left-out crops stay.
- The card of a suggestion no longer warns about "the suggestion for the year before" when the year before is the
  crop growing now.
- Reported by a player trying the plan ahead on their farm.

## 1.3.3.0

- **Crop share limit** (Crop plan > Settings, default 35 %, choices off / 20 to 60 %): a crop picked for its margin
  may cover at most this share of the farm's land in a year. Where it would go over, the field gets its next best
  crop instead, so the suggestions no longer put the same high-margin crop on half the farm. Bigger fields choose
  first. Crops already planned or growing and crops grown for the farm's own needs count towards the share, but are
  never moved. A crop's first field may go over it on its own (one big field), and when no crop fits the limit the
  best one stays. In Suggestions such a field reads "Spread (share limit)", its card says which crop would have
  earned more, and a tile counts them.
- **Needs reserve** (Crop plan > Settings, default 10 %, 0 to 30 %): the farm's own needs are planned at their yearly
  use plus this reserve, as a buffer for a weak harvest or a bigger herd.
- Suggested by a player comparing FarmOps's plan with another farm manager mod. Both settings are your own (this PC);
  set the share limit to Off for the old behavior.

## 1.3.2.0

- **Crop plan > Suggestions plans ahead**: it now proposes a crop for every open year of every field, up to the years
  you plan (Settings: 2 to 5), so *Apply all* fills the whole plan in one go. Each year's rotation follows the
  proposal for the year before.
- **The farm's own needs first**: what your animals and productions use in a year (Crop plan > Demand), less what is
  in stock and what is already planned or growing, is planted first, always on the field that suits that crop best.
  The other fields get the crop with the best margin per hectare. The "Grown for" column says which it is, and the
  "Farm's own needs" tile shows how many needs are covered every year. Setting: Crop plan > Settings > *Plan for the
  farm's own needs* (on by default).
- **Production > Analysis: Stopped while on**: how much of the time a recipe was switched on it stood still (no
  inputs, or no room for its products). A tile for all recipes, a column per recipe and a line on the recipe's card.
  Counted from the server's daily production records, so past days count too. Suggested by a player.
- Fix: a Crop plan setting switched off could read as its default (no effect on the existing settings, whose default
  is off).

## 1.3.1.0

- **Not farmed fields**: an own field can be marked "Not farmed" (Fields > Field list, its third button), for land
  that only carries buildings or productions. It drops out of the crop plan and its suggestions ("Apply all" no longer
  plans it), field work and planned jobs, field alerts, the HUD's job finder and needs, the calendar, forecasts,
  reports and the farm's hectare totals. It stays in the Field list (dimmed, new filter "Not farmed"), on the map and
  in Areas, and "Farm it again" (field list or map card) brings it back. Shared through the server, so every player of
  the farm sees it. Asked for by a player on Whitcombe.

## 1.3.0.1

- The bottom bar works in the game: the Close button shows its text (it asked for a text key from before the rename)
  and the R button (Extra 2) is back. FS25 has no "buttonExtra2" button style, so the game drew a white bar there;
  the button now uses Extra 1's style with the Extra 2 key. The tests now refuse unknown game styles and missing
  `$l10n_` texts in the window.

## 1.3.0.0

Two new modules, 115 tabs in all.

- **Advisor**: Crop margins per hectare (expected yield from your own harvests or the crop's base yield, at the best
  price now, the recorded average or the best month; minus seed, fertilizer, lime, herbicide, fuel and optionally the
  helper wage), Land deals (farmland for sale ranked by payback years, with Precision Farming yield potential), Loan
  (what to repay while keeping a cash buffer above the forecast's lowest point, and whether borrowing pays), Price
  alerts (target prices shared by the farm; a notification once a day when one is reached; set one from Market >
  Prices). Everything is marked as an estimate and says how it is made.
- **Reports**: Briefing (each in-game morning at a set hour: yesterday's result, harvests, births and losses,
  production, machines; today's weather windows, reminders, field jobs, contracts, stock running out, price alerts),
  Year review (money, harvests, animals, productions, machines and contracts against the year before, with a chart),
  Farm health (a 0 to 100 score from fields, animals, machines, storage and finances, with tips worth points and a
  daily trend recorded by the server), Field map (own fields colored by yield against the base yield, profit per ha
  or days since the last work), Field ranking (fields by average profit per ha).
- Crop plan > Suggestions ranks crops by margin per hectare.
- Home > Overview shows the farm health; summary tiles that point somewhere open their tab when clicked.
- Charts with few bars use the full width; card notes and small charts sit right below the card's lines.
- The weather forecast asks the game in its own order (day, then time of day).

## 1.2.0.0

- FarmOps in all 27 languages of the game: besides English and German now French, French (Canada), Spanish,
  Spanish (Latin America), Italian, Portuguese, Portuguese (Brazil), Dutch, Polish, Czech, Hungarian, Romanian,
  Turkish, Russian, Ukrainian, Danish, Finnish, Norwegian, Swedish, Japanese, Korean, Chinese (Simplified),
  Chinese (Traditional), Indonesian and Vietnamese. The translations are new: corrections are welcome on GitHub.
- Settings > Look > Language offers every one of them, for FarmOps alone.

## 1.1.0.0

The big feature round: 39 new tabs, 105 in all.

- Home: Statistics (the farm now and N days ago, the game's farm statistics), Goals (shared by the farm, progress from
  live data), Search (one box over fields, machines, goods, buildings, contracts, players, crops, reminders, tasks).
- Map: Areas (merge fields, cut out areas, draw your own fields, notes and labels) and Objects (buildings, selling
  points, productions, animal buildings; set the GPS target). The legend has two more pages: overlay switches (borders,
  numbers, ownership, machines, pins, needs attention, active work, measure tool) and a field filter. Precision Farming
  layers (pH, nitrogen, soil type, yield potential, samples) and ordering soil sampling.
- Calendar: Year (the next 12 months: sowings, harvests, contracts ending, births, best month to sell), Reminders
  (shared, once or every year), Weather (forecast, spraying and harvest windows, alert when rain comes while fields are
  ready).
- Fields: Analysis (what each harvest brought per hectare against the crop's base yield, best and worst field).
- Field work: Treatment plan (shared: planned / done / skipped, who and in which month), Done work, Rules (your own
  thresholds for which jobs show), Inputs (seed, fertilizer, lime and herbicide needed against stock, cost of the rest);
  the work time of each job with the farm's own machines.
- Crop plan: Calendar, Why (the rotation verdict and the suggestion step by step), Settings (years to plan, rotation
  strictness, cover crop\1, crops the farm leaves out).
- Animals: Productivity (what holds it back, what 100 % would add), History (daily snapshots), Feed planner (how long
  each food group lasts, mixed rations from the stock).
- Production: Chains (where every input comes from on the farm, inputs nothing makes), Analysis (made, used, profit
  per day).
- Storage: Tanks, History (stock per good per day), Forecast (when production inputs and feed run out, alert).
- Machines: Availability (which machines are free; the best machine set for each kind of field work and the hours the
  waiting jobs need), Location (by place, distance and direction, GPS target, get in), History (hours, repairs, value).
- Contracts: Best per hour (contracts by expected profit per hour), Board (contracts per farm; admins set the limit and
  ask for a new contract).
- Economy: History (month by month), Profitability (per area: fields, animals, productions, contracts, machines),
  Budget (monthly limits per cost category, alerts at 80 % and 100 %), a 12-month cash-flow forecast on the overview.
- Market: Sell advisor (best place now, best month, the gain from waiting), Comparison (several goods side by side).
- Multiplayer: Roles (every member and their farm permissions), Admin (what the server runs, for admins).
- Settings: Game (the savegame's game settings), Integrations (known mods and DLCs), Modules (every module's settings),
  FarmOps's own language.
- HUD: what the machine you drive is doing (spraying at which rate, harvesting into which tank) and the nearest field
  job with its distance and direction.
- Server logs: the server records money, harvests, machines, animals, productions and stock for each farm and sends
  them to the farm's players (`farmOpsLogs.xml` in the savegame).
- The window refreshes the summary tiles, charts and details without losing the list position.

## 1.0.0.0

First version.

- One window (Alt+C) with 15 modules and 66 tabs: Home, Map, Calendar, Fields, Field work, Crop plan, Animals,
  Production, Storage, Machines, Contracts, Economy, Market, Multiplayer, Settings.
- Map with the game's own crop, growth, soil and farmland layers; zoom with the mouse wheel or the buttons, drag to
  move, click a field for its card (teleport, plan the crop, buy or sell the land). Shared map pins.
- Field work list with the reason for every job; 5-year crop plan shared by the farm, with rotation advice, demand,
  forecast and suggestions; crop calendar from each crop's growth.
- HUD with balance, the most urgent alert and the field you stand on (with Precision Farming soil data).
- Notifications for what needs you, collected in Home > Notifications.
- 10 themes (default: Violet, black and purple) and 7 accent colors.
- Multiplayer: crop plan, task board and pins saved by the server, changed only by the farm's own players.
- English and German.
