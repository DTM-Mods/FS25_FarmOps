# Settings (SET)
The Settings module: each player's own FarmOps settings (look, HUD, notifications, side menu, data), what FarmOps
sees of the savegame, the game's own settings and other mods, read-only, and the settings other modules add. Settings
are kept on the player's PC; nothing here goes over the network.

## Storage
- **SET-001** Settings belong to the player and are kept on their PC in modSettings/FS25_FarmOps/settings.xml; every
  player on a server can choose differently, and nothing is sent to the server.
- **SET-002** Settings are read when a savegame loads; a missing file or value, or a value that is no longer one of
  the choices, gives the default.
- ~~**SET-003**~~ Retired in 1.3.4.3, replaced by SET-094 (closing the window waited 1.5 seconds before writing).
- **SET-004** Every setting, numbers included, is the same after writing and reading it again.
- **SET-005** A change takes effect at once (window colors, HUD, language, notifications), without reopening anything.
- **SET-094** A change is written about 1.5 seconds after the last click; closing the window and leaving the savegame
  write the settings at once.
- **SET-095** A setting that has no value is not written, so reading the file again gives its default (an on / off
  setting that is on by default is not saved as off).

## The module
- **SET-010** Settings is the last module of the side menu, with the tabs Look, HUD, Notifications, Menu, Data, Game,
  Integrations and Modules; it works without a farm and can't be hidden.
- **SET-011** A settings tab lists its settings with their name, their value as a badge (on green, off gray, a choice
  in the accent color) and Changed or Default.
- **SET-012** A setting's card shows the current and the default value, the list of choices with the current one
  marked (as many as fit in 13 lines) and what the setting does.
- **SET-013** An on / off setting has one button, Switch on or Switch off; a setting with choices has Next and
  Previous, which wrap around at the ends (the Position: SET-033).
- **SET-014** Every setting has Back to default, which is grayed out while the setting is at its default.
- **SET-015** With no row selected, the side card says what the tab is for.

## Look
- **SET-020** Theme: one of the 10 themes, default Violet.
- **SET-021** Accent color: From the theme (default), Gold, Straw, Sage, Sky, Coral, Lime or Violet.
- **SET-022** Remember the last tab (default on): the window opens at the module and tab last used, also after
  restarting the game; when off it always opens at Home's first tab.
- **SET-023** Refresh: 2, 3 (default), 5 or 10 seconds between two reads of an open tab.
- **SET-024** Language: Game language (default) or any language FarmOps has a text file for; it changes FarmOps's own
  texts only.
- **SET-025** A new language applies at once: the side menu and the tabs switch, and the window stays on Settings >
  Look with Language selected.
- **SET-026** The tiles show the theme, the accent, the refresh time, Remember the last tab and the language (with the
  number of languages offered).

## HUD
- ~~**SET-030**~~ Retired in 1.3.5.0, replaced by SET-032 (the position can be the player's own spot).
- **SET-032** HUD settings: HUD on (default on); Position top right (default), top left, center right, center left or
  own spot; Size 80, 90, 100 (default), 110, 125 or 140 %; Field, Money, Alerts, Machine and Next job (each on by default); HUD
  in menus (default off).
- **SET-031** The tiles show HUD on or off, the position, the size, how many of field, money and alerts are shown, and
  HUD in menus.
- **SET-033** The Position's card has Move with the mouse in place of Previous (a card has three buttons), which closes the window and starts moving the panel
  (CORE-155); it is off while the HUD is off.

## Notifications
- **SET-040** Pop-up notifications (the main switch) and one switch per category: Fields, Animals, Production,
  Storage, Machines, Contracts, Market, Reminders, Goals and Weather; all on by default. Modules can add their own
  categories (they are listed under Modules).
- **SET-041** While the main switch is off, no notification pops up; the category switches are dimmed and their cards
  say that the main switch is off.
- **SET-042** A switch only stops pop-ups: the notifications still go into the notification center.
- **SET-043** The tiles show the main switch, how many categories are on, the unread and all kept notifications.

## Menu
- **SET-050** Menu lists every module with its tabs and its state: Shown, Hidden, or Always for Home and Settings.
- **SET-051** Hide / Show on a module's card takes it out of or puts it back into the side menu at once; the choice is
  kept with the settings.
- **SET-052** Home and Settings can't be hidden: their Hide button is grayed out.
- **SET-053** Open on a shown module's card goes to that module.
- **SET-054** Extra 2 "Show all modules", offered only while a module is hidden, shows every module again.
- **SET-055** The tiles show the number of modules (and of tabs), how many are shown and how many hidden.

## Data
- **SET-060** Use Precision Farming (default on): when off, FarmOps ignores the Precision Farming DLC's soil data even
  while the DLC runs.
- **SET-061** Repair from anywhere (default off): when off, Repair and Repaint in Machines work only at a workshop or
  the dealer; when on, anywhere at the game's price.
- **SET-062** Debug (default off): writes extra "(debug)" lines to log.txt.
- **SET-063** Read-only rows show the FarmOps version, the mode (single player, host or client; server, admin, farm),
  the savegame key and the settings file, whether Precision Farming is active, the number of fields (all, own) and
  crops (plantable), notifications (all, unread) and the farm's shared data (plans, tasks, pins, other).
- **SET-064** The notifications row's card has Clear notifications (asks first, then says it is done) and Mark all read.
- **SET-065** Extra 2 clears the notification center after a Yes; with nothing to clear it says there are no
  notifications.
- **SET-066** The tiles show the version, the mode, Precision Farming, the number of notifications and of shared
  records.

## Game
- **SET-070** Game lists the savegame's game settings, read-only: economic difficulty, growth mode, days per month,
  time scale, plowing, lime, weeds, stones, crop destruction, snow, fuel usage, dirt, helper buys fuel / seeds /
  fertilizer, helper slurry and manure source, traffic, stop and go braking, trailer fill limit and automatic motor
  start.
- **SET-071** A value the game doesn't provide is left out; every card says it is changed in the game's own settings.
- **SET-072** The tiles show the difficulty, the growth mode, the time scale (with the days per month) and how many of
  plowing, lime, weeds and stones are on.
- **SET-073** On a multiplayer client the values are the server's. [manual]

## Integrations
- **SET-080** Integrations lists the mods and DLCs FarmOps knows (active or not, and whether FarmOps uses them), the
  map (base game or a mod) and every other active mod and DLC with its version.
- **SET-083** Integrations names a mod by its title only: no text in the game names the modder or the mod group
  (ModHub's rule), also for the group's own mods.
- **SET-081** The Precision Farming card opens Settings > Data > Use Precision Farming; the Enhanced Loan System card
  opens Economy > Loan.
- **SET-082** The tiles show the number of mods, of DLCs, how many known mods are active and the map.

## Modules
- **SET-090** Modules lists every setting another module adds, under a heading row per module in side menu order;
  its headings don't sort.
- **SET-091** A module heading's card lists that module's settings with their values and has Open to go to the module.
- **SET-092** A module's setting starts at its default and works like the others (Next / Previous / Switch, Back to
  default, kept per player).
- **SET-093** The tiles show the number of module settings, of modules with settings and of changed settings.
