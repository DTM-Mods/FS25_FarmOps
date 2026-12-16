# Storage (STOR)
The Storage module shows everything the farm holds: goods, storage places, bunker silos, pallets and bales, liquids,
the server's daily stock history and a forecast of when production inputs and animal feed run out. It only reads the
game; its alerts warn about full silos, bunker silos ready to open and stock about to run out.

## Module
- **STOR-001** Every tab of the module opens without an error and has its title, also when FarmOps runs in another
  language.
- **STOR-002** The module has the tabs Goods, Locations, Bunker silos, Objects, Tanks, History and Forecast, in this
  order.
- **STOR-003** The farm's stock counts silos (of a shared silo only the farm's own storage), silo extensions, the
  storages of production points, factories and animal buildings, bunker silos, object storages (sheds), loose pallets
  and big bags, and loose bales; nothing of another farm.
- **STOR-004** Shop previews are not counted, and bales kept inside a shed count once, in the shed.
- **STOR-005** A good's value is its amount x the best selling price the Market knows, else the game's price.

## Goods
- **STOR-010** Goods has one row per fill type the farm holds: amount, value, price per 1000 l, number of places and
  where it is (silos, productions, animal buildings, bunker silos, sheds, pallets, bales); the most valuable first.
- **STOR-011** The tiles show the total value, goods and places, the fill of all silos (with their number and capacity),
  pallets and bales, and bunker silos ready to open.
- **STOR-012** The card shows amount, value, price, the best selling point, the share in each kind of place and up to 4
  places by name ("N more" after); buttons open the first place, Objects (when there are pallets or bales of it) and
  Market > Prices.

## Locations
- **STOR-020** Locations has one row per storage place and bunker silo: kind, fill bar, free room, its top 3 goods and
  value; sheds count objects of their object capacity.
- **STOR-021** A place's fill bar turns red when one good fills 95 % of the room it may use, even when the place as a
  whole is emptier.
- **STOR-022** Extra 2 cycles the filter All / Silos / Productions / Animal buildings / Bunker silos & sheds.
- **STOR-023** The tiles show places (and silos), capacity, how much is used, silos at 95 % or more, and the value of
  all places whatever the filter.
- **STOR-024** The card shows used, amount, capacity, free room, value and the contents with their own fill bars; a
  production place has a button to its stock in Production, an animal building one to Animals.

## Bunker silos
- **STOR-030** A bunker silo is Filling, Fermenting, Ready to open, Open (being emptied) or Empty.
- **STOR-031** Each row shows state, amount, contents (what goes in while filling, what comes out after), compaction
  and fermentation with the time left.
- **STOR-032** Fermentation takes one in-game month; the time left is the share still to go of that month.
- **STOR-033** A filling bunker silo compacted to 100 % is shown as ready to close.
- **STOR-034** The tiles show bunker silos, ready to open, fermenting (and the next one ready), filling (and how many can
  be closed) and the amount and value in all of them.

## Objects
- **STOR-040** Objects has one row per kind and fill type: pallets, big bags, bales and objects stored in sheds, with
  count, amount, average per object, value and info.
- **STOR-041** For bales the info shows round and square bales, and how many are fermenting with their average
  progress.
- **STOR-042** The tiles show pallets, bales (and fermenting), objects in sheds, their value and the kinds of goods.

## Tanks
- **STOR-050** Tanks has one row per liquid and storage place (also an empty tank that has room for it) and one row
  per liquid for all liquid pallets (IBC tanks) together.
- **STOR-051** A good is a liquid when the game files it as liquid, else by name (milk, water, fuels, slurry, digestate,
  liquid fertilizer, herbicide, oils, juices, ...).
- **STOR-052** A tank's state is Empty, Full (100 %), Almost full (90 % or more) or OK; pallets show how many there are.
- **STOR-053** A liquid whose room is shared with other goods shows the place's whole capacity and says it is shared.
- **STOR-054** The tiles show the liquids stored, tanks and places, tanks almost full, empty tanks and their value.

## History
- **STOR-060** History reads the server's daily snapshot of everything the farm holds and its value (once per in-game
  day, the last 240 days kept), so it is the same for every player of the farm.
- **STOR-061** One row per good: now, on the first day, change, change on the last day, lowest to highest, and now
  against the highest; the biggest change first.
- **STOR-062** The tiles show days recorded, today's value and its change, the biggest rise and the biggest fall, and
  the goods seen.
- **STOR-063** Extra 2 switches between the table and a chart of the total value of the last 24 days; a good's card
  has a button that charts that good instead.
- **STOR-064** A good's card lists the last 7 days and a chart of the last 12.
- **STOR-065** Before the first snapshot the tab shows a card that says there are no snapshots yet.

## Forecast
- **STOR-070** Forecast lists what is used up right now: the inputs of switched-on recipes, the food group the animals
  eat now (every group by its share for all-at-once feeding), straw, and water of buildings without automatic water.
- **STOR-071** The stock of a need is everything the farm holds plus the food in the troughs.
- **STOR-072** A good several needs use is drained by all of them; a food group of several goods spreads its use over
  them by their stock.
- **STOR-073** Days left = stock / use per day, with the in-game date it runs out.
- **STOR-074** The state is Out (no stock), Runs out soon (below the alert limit), This week (below 7 days) or Enough;
  the soonest first. A need nothing uses right now is not listed.
- **STOR-075** The alert limit is the setting "storeOutDays" under Settings > Modules: 1, 2, 3, 5 or 7 days, default 3.
- **STOR-076** The tiles show the soonest to run out, how many run out soon, how many are out, and the needs of
  productions and of animals.
- **STOR-077** The card shows stock, use, the use shared with other needs, days, date, the goods of a group and who uses
  it; buttons open the good, Production > Chains and Animals > Feed planner.

## Alerts
- ~~**STOR-090**~~ Retired in 1.3.5.0, replaced by STOR-096 (a full water tank is nothing to act on).
- **STOR-091** A bunker silo that has finished fermenting raises a warning that it is ready to open.
- **STOR-092** A need that still has stock but runs out within the alert limit raises a warning; it opens Forecast.
- **STOR-093** A stock-out alert stays until the need lasts half a day longer than the limit, so it does not flicker.
- **STOR-094** At most 5 stock-out alerts show at a time, the soonest first; empty stock is left to the production and
  animal alerts.
- **STOR-095** Settings > Notifications > Storage switches these pop-ups off; the alerts still show in the window.
- **STOR-096** A silo or silo extension where one good fills 95 % raises a warning; it opens Locations at the place. A
  place that holds only water raises none.

## Shared data
- **STOR-100** Everything the farm holds per fill type is offered to the other modules (feed planner, production
  chains, crop plan demand).
