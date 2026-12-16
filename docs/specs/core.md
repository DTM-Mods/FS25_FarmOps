# Window and shared core (CORE)
Everything the modules share: the FarmOps window (hotkey, side menu, tabs, tiles, table, side card, bottom buttons,
messages), error handling, themes and languages, the HUD, notifications, the farm data the server shares and saves,
the history each PC keeps, the console command and the rules every build must pass.

## Opening the window
- **CORE-001** Alt+C (input action FARMOPS_MENU) opens the FarmOps window, on foot and in a vehicle.
- **CORE-002** Esc, the close button at the top right and Close in the bottom bar close the window.
- **CORE-003** The key is listed as "FarmOps" in the game's Controls menu and can be bound to another key there; it
  adds no line to the game's on-screen key help. [manual]
- **CORE-004** When the window could not be loaded, the key shows "The FarmOps window could not be loaded (details in
  log.txt)" instead.
- **CORE-005** A link (a notification, a tile, a button in another module) opens the window at that module, tab and
  row.
- **CORE-006** The window's foot shows "FarmOps <version>" and the hint "Alt+C opens · Esc closes".
- **CORE-007** The game passes Alt+C to FarmOps while the window is open, so it closes it (CORE-008). [manual]
- **CORE-008** The FarmOps key closes the window when it is open and opens it otherwise.
- **CORE-009** modDesc.xml declares the action FARMOPS_MENU for on foot and in vehicles, bound by default to left Alt
  + C on keyboard and mouse, and the mod supports multiplayer.

## Top bar
- **CORE-010** The top bar shows the in-game month, the day of the month when a month has more than one day, and the
  clock, updated every second.
- **CORE-011** It shows the farm's balance and the temperature now in the game's unit (°C or °F) with a sun, rain or
  snow icon; without weather data the temperature is left out.
- **CORE-012** The farm card shows the farm's name and color, the year and season, and in multiplayer the number of
  players online; a player without a farm sees "No farm".
- **CORE-013** The bell shows the number of unread notifications (9+ above nine) and opens Home > Notifications when
  clicked.

## Side menu and tabs
- **CORE-020** FarmOps has 17 modules, in this order in the side menu: Home, Map, Calendar, Fields, Field work, Crop
  plan, Animals, Production, Storage, Machines, Contracts, Economy, Market, Advisor, Reports, Multiplayer, Settings.
- **CORE-021** Every module and every tab has a title text; the title line above the table reads "<module> · <tab>".
- **CORE-022** Modules hidden in Settings > Menu are left out of the side menu; Home and Settings are always there.
- **CORE-023** A link to a hidden module still opens it; it then shows in the side menu until the window closes. With
  Remember the last tab on (SET-022), the next window doesn't open it again: a last module that is hidden by then
  opens Home instead, and the side menu stays without it.
- **CORE-024** A module's badge in the side menu counts its warning and critical alerts (99+ above 99), colored by
  the worst one (yellow for warning, red for critical); a module may count its own badge instead (Home: unread
  notifications).
- **CORE-239** A module that counts its own badge may also give its color: Home's badge is red when an unread
  notification is critical; otherwise the badge takes the color of the module's worst alert, yellow when it has none.
- **CORE-025** The tab bar shows the module's tabs (at most 8), the open one in the accent color; clicking a tab opens
  it.
- **CORE-026** The game's previous / next page keys reach the window's tab bar (CORE-031). [manual]
- **CORE-027** Every tab of every module builds without an error on the test farm.
- **CORE-028** Every row of a tab has its own key, and every cell fits its column's kind (text, bar, badge, months).
- **CORE-029** A player without a farm (spectator) sees "Join a farm to see its data here." in the tabs; the Settings
  module works without a farm.
- **CORE-030** Each tab keeps its own filters, sort order and selected row while the game runs, also when the window
  is closed and opened again.
- **CORE-031** Previous / next page go to the previous / next tab of the module, wrapping around at the ends; in a
  module with one tab they do nothing.

## Refresh
- **CORE-040** An open tab reads the game again every few seconds (Settings > Look > Refresh, default 3 s); tabs that
  list what the player edits (settings, lists with typed entries) are only built again after an action.
- **CORE-041** A refresh that changes nothing in the list keeps its scroll position and selected row; the tiles, the
  chart and the side card are still drawn again.
- **CORE-042** The status line under the table says how many rows there are and when they were read, unless the tab
  sets its own status text.

## Summary tiles
- **CORE-050** A tab shows up to 5 summary tiles, each with a label, a value, a sub-line, a colored bar, and an icon
  and a progress bar when the tab gives them.
- **CORE-051** A tile that points to a tab is clickable and opens that tab (and row).

## Table
- **CORE-060** The table shows up to 10 columns of text, bars, badges or a 12-month strip; a row draws at most 8 text,
  2 bar, 2 badge and 1 month column, further columns of a kind are left out.
- ~~**CORE-061**~~ Retired in 1.3.4.0, replaced by CORE-065 (the cells are centered too).
- **CORE-062** A tab without rows shows its own empty text (or a general one) in place of the table.
- **CORE-063** Rows the tab marks as dimmed draw their text in the faint color.
- **CORE-064** When a tab opens, the row a link asked for, else the row selected before, else the first row is
  selected and its card shown.
- **CORE-065** Headings and the text in the cells are centered in their columns, on every table (user's pick,
  1.3.4.0); bars, badges and month strips fill their column.

## Sorting
- **CORE-070** Clicking a heading sorts the table by that column (ascending, or the column's own first direction);
  clicking the same heading again reverses the order.
- **CORE-071** An arrow after the sorted column's heading shows the direction: up for ascending, down for descending.
- **CORE-072** Numbers sort by value and text without regard to case; empty cells go last; rows with the same value
  keep the tab's order.
- **CORE-073** A tab opens in its own default order until the player sorts it; columns the tab marks as not sortable
  ignore clicks.

## Side card
- **CORE-080** The side card of the selected row shows a title, a sub-line, the row's picture (shop image, fill type
  icon) or an icon, and a colored badge sized to its text.
- **CORE-081** It shows up to 13 label / value lines; a line can have a small bar, and heading lines are drawn in the
  accent color.
- **CORE-082** Below the lines it shows notes or a small bar chart (up to 12 bars, the newest when there are more).
- **CORE-083** With no row selected it shows the tab's summary card, or "Select a row to see its details." when the
  tab has none.
- **CORE-084** The card has up to 3 action buttons; the first is highlighted, a disabled one is grayed out and does
  nothing when clicked.

## Bottom bar and actions
- **CORE-090** The bottom bar puts the card's actions on the game's buttons: the first on Enter (OK), the second on
  Space (Activate), the third on X (Extra 1); a button is hidden while its action is missing or disabled.
- **CORE-091** A tab's own action (a filter, a mode, Clear, ...) is on Extra 2 (R) with the tab's text, and hidden when
  the tab has none.
- **CORE-092** Extra 2 (R) runs the tab's action in the game. [manual]
- **CORE-093** After an action that changed something, the tab is built again from fresh game data.
- **CORE-094** The window uses only button and list styles the game has (no white bars from a missing style), and
  every text the window file names exists.

## Messages and dialogs
- **CORE-100** A short message appears at the bottom of the window with a colored bar and goes away after 3.5 seconds.
- ~~**CORE-101**~~ Retired in 1.3.4.3, replaced by CORE-240 (not every change asks first: each module's requirements
  say which actions do).
- **CORE-240** An action that asks first (each module's requirements say which, for example buying or selling a field,
  repairs, Clear) asks in a Yes / No dialog titled FarmOps; only Yes does it, and the tab is built again afterwards.
- **CORE-102** Where the player types a name or note, a text dialog asks for it (up to 120 characters); Cancel changes
  nothing.

## Errors
- **CORE-110** An error while building a tab doesn't break the window: the tab shows "This tab hit an error:
  <message>" and every other tab keeps working.
- **CORE-111** An error in a card shows a card titled "Something went wrong (details in log.txt)"; an error in an
  action shows that text as a red message; when a module's own badge count fails, its alert count is shown.
- **CORE-112** Every caught error writes "[FarmOps] ERROR in <where>: <message>" to log.txt, where is the module/tab,
  action, card or badge.

## Themes and colors
- **CORE-120** There are 10 themes: Violet (black and purple, the default), Field, Night, Crimson, Ocean, Sunset,
  Harvest, Slate, Meadow (light) and Classic.
- **CORE-121** An accent color can replace the theme's: Gold, Straw, Sage, Sky, Coral, Lime or Violet; text on the
  accent is dark on a light accent and light on a dark one.
- **CORE-122** The status colors (good green, warning yellow, bad red, info blue) are the same in every theme.
- **CORE-123** A new theme or accent recolors the open window, its lists and the HUD at once.
- **CORE-124** The window and HUD show the theme's colors as designed (the game's GUI takes linear colors). [manual]

## Languages and formats
- **CORE-130** FarmOps has its texts in all 27 languages of the game (en, de, fr, fc, es, ea, it, pt, br, nl, pl, cz,
  hu, ro, tr, ru, uk, da, fi, no, sv, jp, kr, cs, ct, id, vi); every language file has every text key.
- **CORE-131** Every text key the scripts ask for exists, also keys built at run time, and no text is empty; a missing
  text would show its key instead of breaking the tab.
- **CORE-132** Every translation takes the same placeholders as the English text, so every tab builds in every
  language.
- **CORE-133** By default FarmOps follows the game's language; Settings > Look > Language can set another one for
  FarmOps alone.
- **CORE-134** Money, numbers, areas, volumes, distances, temperatures and month names use the game's own formats and
  units (currency, ha or ac, °C or °F).
- **CORE-135** Chinese, Japanese and Korean texts are readable when FarmOps's language differs from the game's Latin
  language. [manual]

## HUD
- **CORE-140** While playing, a small FarmOps panel is on the screen with "FARMOPS" and the number of new
  notifications (the clock when there are none); Settings > HUD switches it off.
- ~~**CORE-141**~~ Retired in 1.3.5.0, replaced by CORE-151 (the top right place covered the game's own messages).
- **CORE-142** It is hidden while a game menu or the FarmOps window is open (unless HUD in menus is on) and while the
  game's own HUD is hidden: the game reports these as in CORE-150. [manual]
- **CORE-143** It shows the farm's balance, and the most urgent warning or critical alert in its color with "+ n more",
  or "Nothing urgent".
- **CORE-144** It shows the field the player or their vehicle is on: name, size, the owner when it isn't the farm's,
  the crop and growth state, and a growth bar while the crop grows.
- **CORE-145** For an own field it adds up to 3 things the field needs (or that it needs nothing), the fertilizer level
  and the Precision Farming soil data when PF runs; a Not farmed field says so instead.
- **CORE-146** In a vehicle it shows the machine: name, what it does (the kind of work, a helper, driving with the
  speed, stopped), the product, spray rate and fill level of up to 2 implements, a seeder's fertilizer and the
  attached implements.
- **CORE-147** It names the nearest own field that needs work now with its distance and direction, or "here" when the
  player is on it.
- **CORE-148** Each part (balance, alerts, field, machine, next job) has its own switch in Settings > HUD.
- **CORE-149** The HUD reads the field every second, the machine twice a second and the next job every 2 seconds; a
  dedicated server draws none.
- **CORE-150** Nothing of the HUD is drawn while HUD on is off, while the game says a menu or dialog is open (unless
  HUD in menus is on) or while the game's own HUD is hidden.
- **CORE-151** It sits top right (default; its top edge at 76 % of the screen height, below the game's list of up to 5
  messages), top left, center right, center left or at the player's own spot, at 80 to 140 % size.
- **CORE-152** While the mouse cursor shows and no menu is open, the player drags the panel with the left mouse button;
  that makes the position the player's own spot. A click without moving changes nothing, and a press beside the panel
  drags nothing.
- **CORE-153** The own spot (left and top edge as shares of the screen) is saved with the player's settings and is there
  again after loading; an own spot without saved values sits top right.
- **CORE-154** The panel always stays whole on the screen: a spot past an edge, also after a change of size, content or
  screen, is moved in.
- **CORE-155** Moving from the settings (SET-033) starts once the window has closed: the mouse cursor shows, the player's
  other controls rest and the panel says how to finish. Esc, a right click, a menu opening or leaving the savegame ends
  it and gives the controls back.
- **CORE-156** The panel's background is 92 % opaque, so the game behind it does not disturb reading.
- **CORE-157** In the running game the panel follows the mouse, also with the cursor another mod shows (AutoDrive,
  Courseplay), and the camera stands still while moving it from the settings. [manual]

## Notifications
- **CORE-160** Every 10 seconds the farm's warning and critical alerts are compared with the ones seen before; each new
  one goes into the notification center (Home > Notifications, the bell, the HUD).
- **CORE-161** A new alert also pops up as the game's own notification "FarmOps: <title>" (the critical style for
  critical alerts) when the main switch and its category's switch in Settings > Notifications are on.
- **CORE-162** Alerts that exist when the savegame loads go into the center quietly, without pop-ups.
- **CORE-163** The same alert pops up at most once per in-game day, and again only after it went away.
- **CORE-164** The center keeps the 100 newest notifications with their time, read or unread, and a link to the tab
  and row of the problem.
- **CORE-165** The center is kept per savegame on this PC (modSettings/FS25_FarmOps/notifications/<savegame>.xml) and
  is there again after quitting and loading.
- **CORE-166** A player without a farm gets no notifications; a dedicated server makes none.
- **CORE-167** New alerts with the same title in one check pop up once; each still goes into the center.

## Shared farm data
- **CORE-180** The crop plan, the task board, the map pins and the data modules share (Not farmed fields, price alerts,
  reminders, goals, ...) belong to the farm: every player of the farm sees the same.
- **CORE-181** The server (or the single player) saves them as farmOps.xml in the savegame folder whenever the game
  saves, and loads them with the savegame.
- **CORE-182** A farmOps.xml in the first format (FarmOps 1.0.0.0) still loads.
- **CORE-183** In single player and on the server a change applies at once; a client's change goes to the server and
  shows once the server sends it back.
- ~~**CORE-184**~~ Retired in 1.3.4.1, replaced by CORE-192 (the player now hears about a refusal).
- **CORE-192** The server takes a change only from a player of that farm or an admin. A refused change is logged
  ("refused a change from user ..."), goes to no other player, and comes back to the player who sent it marked as
  refused: their game changes nothing and, with the window open, shows the not-allowed message.
- ~~**CORE-185**~~ Retired in 1.3.4.1, replaced by CORE-193 (unknown fields, years and crops were let through).
- **CORE-193** A crop can only be planned on a field the server knows and the farm owns (an admin may plan for any
  farm, but only that farm's fields), for a year from last year up to the years a plan can hold
  (FOShared.PLAN_YEARS), and only a crop the game knows (or nothing, to clear it).
- **CORE-186** The server sends every change it accepts to every connected player.
- **CORE-194** Shared texts are cut by characters, never in the middle of a character (task and pin texts at 120
  characters; other kinds' texts at 480 bytes, at a character boundary).
- **CORE-187** A player who joins gets all shared data from the server.
- **CORE-188** A farm's players can add, change and remove entries; removing a module's entry can be refused by that
  module (e.g. entries that aren't the player's to remove).
- **CORE-189** Limits per farm: 60 tasks and 40 pins with texts of up to 120 characters; each other kind 200 entries
  unless it sets its own limit, and a kind refuses entries it finds invalid.
- **CORE-190** Values keep their type (number, yes / no, text) through the network and the savegame, and entry ids
  stay unique after a reload.
- **CORE-191** On a dedicated server, changes reach the other players of the farm and survive a server restart.
  [manual]

## Server logs
- **CORE-200** The server keeps logs per farm (money, harvests, daily snapshots, ...) also while none of the farm's
  players is online, saved as farmOpsLogs.xml in the savegame.
- **CORE-201** Each log keeps its newest entries up to its limit; texts with any characters come back unchanged.
- **CORE-202** Daily records are taken once per in-game day for every farm.
- **CORE-203** A player gets only their own farm's log entries (an admin any farm's); newer entries come from the
  server in the background, asked for at most every 15 seconds per log.
- **CORE-204** The server answers a request with at most 400 entries, or as many as make about 48,000 characters;
  the next request picks up the rest.
- **CORE-205** The money log keeps the newest 3,000 entries and the newest 120 monthly summaries per farm.

## History on this PC
- **CORE-210** Each PC keeps its own history of a savegame in modSettings/FS25_FarmOps/history/<savegame>.xml; nothing
  of it goes over the network. The savegame is told apart by save slot and map, on a client by server name and map.
- **CORE-211** Once per in-game day it records the best price of every good (the last 36 days) and the farm's balance
  (the last 72 days).
- **CORE-212** Every 20 seconds it compares the own fields with the last look and records sowing, harvest, clearing,
  fertilizing, liming and plowing (the 40 newest per field).
- **CORE-213** Sowings and harvests also go into the farm's activity log (the 200 newest), with a link to the field's
  history.
- **CORE-214** The history is written when the game saves, every 10 minutes and when leaving the savegame, and read
  again when it loads.
- **CORE-215** The history also keeps the farm's finished contracts (Contracts' log, CON-065: the newest 200), written
  and read with the rest of it.

## Console and log
- **CORE-220** When a savegame loads, log.txt gets "[FarmOps] v<version> loaded: <n> modules, server ..., multiplayer
  ..., settings <path>".
- **CORE-221** The console command farmOpsInfo prints what FarmOps sees: version, farm, server and multiplayer, fields
  (own, not farmed), crops, Precision Farming, the map picture and world size, alerts, notifications, shared records
  and every module with its number of tabs.
- **CORE-222** farmOpsInfo exists while a savegame is loaded and is removed when leaving it.
- **CORE-223** The version the window, farmOpsInfo and Settings > Data show is the version in modDesc.xml.

## Build rules
- **CORE-230** `tools/build_zip.py` builds dist/FS25_FarmOps.zip from modDesc.xml, the icon, the window file and its
  texture, the scripts and the translations; nothing else goes in.
- **CORE-231** Every script modDesc.xml loads exists and is in the zip, and scripts/ holds no script modDesc doesn't
  load.
- **CORE-232** The zip holds at most 128 files.
- **CORE-233** No Lua file is bigger than 0.5 MB.
- **CORE-234** The zip holds only .xml, .lua and .dds files; every entry has a forward-slash path and the same
  SHA-256 as its source file.
- **CORE-235** No script uses pcall or xpcall (GIANTS' ModHub refuses them).
- **CORE-236** Every script loads in Lua 5.1 (no goto) and no Lua line is longer than 200 characters.
- **CORE-237** Every description language in modDesc.xml has the changelog of the current version.
- **CORE-238** The ids of the window's elements are unique.
- **CORE-241** `tools/make_l10n.py` (run by the build and the offline tests) rewrites a translation file only when its
  text changes, through a temporary file it then moves into place, so a run at the same time never reads a half-written
  file.
