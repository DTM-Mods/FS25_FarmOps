# Animals (ANIM)
The Animals module shows the farm's animal buildings: their animals, food, water, straw, products, breeding,
productivity, daily history and a feed plan. It only reads the game; its alerts warn before animals go hungry or a
store runs full.

## Module
- **ANIM-001** Every tab of the module opens without an error and has its title, also when FarmOps runs in another
  language.
- **ANIM-002** The module has the tabs Barns, Herds, Feed, Products, Breeding, Productivity, History and Feed planner,
  in this order.
- **ANIM-003** Only animal buildings of the player's own farm are shown; other farms' buildings never appear.
- **ANIM-004** Food, water and straw last "days" = what is there / what the building uses per in-game day, where the
  use per day is the building's own liters per hour x the game's time factor x 24 and the use per month is the use per
  day x the days per month.
- **ANIM-005** Days are colored red below half a day, orange below 2 days and green above; a stock nothing uses is
  gray and says "not in use".
- **ANIM-006** When the farm has no animal building, every tab but History shows a card that says so instead of an
  empty table (History reads the snapshots: see ANIM-086).
- **ANIM-007** The values on a multiplayer client match what the server shows (pallet goods included). [manual]

## Barns
- **ANIM-010** Barns has one row per building: name, type, animals of places (bar), food in days, water, straw,
  health and productivity.
- **ANIM-011** Water shows "Automatic" for a building with automatic water and a red "Empty" when its tank is empty.
- **ANIM-012** Straw is gray for a building that does not need straw, and an orange "Empty" when it needs straw and has
  none.
- **ANIM-013** The tiles show the animals against the places (and the number of buildings), the building whose food
  runs out first, the
  average health and productivity (weighted by head count) and how many buildings need attention.
- **ANIM-014** A building needs attention when it has at least one warning or critical problem (see Alerts).
- **ANIM-015** Extra 2 switches the list between All and Needs attention.
- **ANIM-016** The card lists animals of places, health, food left, every condition the game's own animal screen
  lists, the food groups with their level, and up to 5 notes on what needs doing ("all fine" when nothing does);
  its badge says Fine, Attention or Critical.
- **ANIM-017** The card's buttons open Feed at the building, Herds at its first group and Products at its first
  product.

## Herds
- **ANIM-030** Herds has one row per animal group: building, animal (its name and kind when it has a name), age, count,
  health bar, reproduction bar and status.
- **ANIM-031** The status says, in this order: no young (kind does not breed), too young, health too low, young in N
  months (or next month), else ready.
- **ANIM-032** A group below 50 % health counts as low health.
- **ANIM-033** The tiles show groups and animals, average health, groups below 50 %, animals expecting young (and how
  many are still too young) and the herds' value at the game's sell price.
- **ANIM-034** Extra 2 cycles the filter All / Low health / Expecting young; expecting = a breeding kind that can have
  young and has some progress.
- **ANIM-035** The card shows building, count, age, health, reproduction, next young, value (and per animal), riding
  and cleanliness for horses, food / water / straw per day and the products per day; buttons Building, Feed and, for
  breeding kinds, Breeding.

## Feed
- **ANIM-040** Feed has one row per building: food in days, trough level of capacity, use per day and per month, water
  and straw; the shortest food comes first.
- **ANIM-041** The tiles show food per day and per month for the farm, the building whose food runs out first, water
  per day (with the monthly cost of automatic water) and straw per day of the buildings that need straw.
- **ANIM-042** The card shows the trough, how long it lasts, use per day and month, how much fills the trough and how
  long a full trough lasts, water (automatic with its cost, or level and days), straw, and the food groups with their
  production weight and share.

## Products
- **ANIM-050** Products has one row per product store (milk, pallet goods such as eggs or wool, manure, slurry): level
  against storage, amount of capacity, made per day, value and state; the fullest store comes first.
- **ANIM-051** The state is: no storage, Full (100 %), Almost full (above 90 %), Stopped (makes nothing now but would at
  full productivity), Empty, else OK.
- **ANIM-052** The value is the amount x the best selling price the Market knows; without a price it shows "-".
- **ANIM-053** The tiles show milk, pallet goods, manure and slurry stored, how many stores are above 90 %, and the
  products' total value.
- **ANIM-054** Extra 2 switches the list between All and Almost full.
- **ANIM-055** The card shows level, storage, free room, made per day (and at full productivity), per month, full in,
  productivity, value and the best price with its selling point; the Prices button opens Market > Prices for that good.

## Breeding
- **ANIM-060** Breeding lists only groups of kinds that have young: animal, building, count, age, progress, next young,
  expected births and a requirement badge.
- **ANIM-061** The badge says, in this order: too young, health too low, no room (building full), not ready, ready.
- **ANIM-062** Expected births are one young per grown animal, at most the building's free places.
- **ANIM-063** The "births next month" tile shares each building's free places among its groups, so it never counts
  more young than fit.
- **ANIM-064** Extra 2 cycles the filter All / Ready (can have young and the building has room) / Not ready.
- **ANIM-065** The card compares age with the breeding age and health with the needed health, shows duration, next
  young, expected young and free places, and notes when births are capped by free places.

## Productivity
- **ANIM-070** Productivity has one row per building: productivity now, its target, what holds it back, the product
  it would add per month at 100 % and that amount's value.
- **ANIM-071** Horses and pigs show no productivity number, as in the game.
- **ANIM-072** What holds it back is named: no food, food groups missing (all-at-once feeding), eating a lesser food
  group (with its weight), water short, no straw, manure store full, slurry tank full or milk tank full; a building
  without animals says so, one still climbing says when it reaches its target.
- **ANIM-073** The tiles show average productivity, buildings at full of those producing, buildings held back, the value
  100 % would add per month and the most common reason.
- **ANIM-074** Extra 2 switches the list between All and Needs attention (held back); the biggest loss comes first.
- **ANIM-075** The card shows every limit as OK or what it costs, the missing food groups or the better food group to
  give, health, cleanliness and what 100 % would add per product; buttons Feed, Feed planner, Building.

## History
- **ANIM-080** History reads the server's daily snapshots (once per in-game day, the last 240 days kept), so it is the
  same for every player of the farm and complete while nobody was online.
- **ANIM-081** One row per day, newest first: animals, change against the day before, births, lost, health, lowest
  food in days and productivity.
- **ANIM-082** Births are the game's own; other gains count as bought or moved in; drops per building and kind count as
  lost (sold, died or moved out).
- **ANIM-083** The tiles show days recorded, the change since the first day, births (and bought), lost, and the latest
  health with its change.
- **ANIM-084** A button on the card cycles the scope: whole farm, then each building by name, then the whole farm again.
- **ANIM-085** Extra 2 cycles Table, Animals chart (head count and births), Health chart and Food chart, of the last 24
  days.
- **ANIM-086** Before the first snapshot the tab shows a card that says there are no snapshots yet and the server takes
  one every in-game day.

## Feed planner
- **ANIM-090** The planner has one row per building: what the animals eat, trough days, days with the farm's stock,
  the key food group, the mixed ration that can be made and a state.
- **ANIM-091** The state is Short below 3 days, Soon below 14 days, else Enough; a building that eats nothing shows "-".
- **ANIM-092** Days with stock count the trough and everything the farm holds; a food group several buildings eat also
  shows how long it lasts for all of them.
- **ANIM-093** For all-at-once feeding the card says what to add so every group lasts as long as the best stocked one
  (at most 30 days).
- **ANIM-094** For a mixed ration (TMR) the card shows how much can be mixed from the stock within the recipe's minimum
  and maximum shares, how long it lasts, and flags the ingredient that runs short.
- **ANIM-095** The mixable tile counts each ration once (the most any building can mix), not once per building.
- **ANIM-096** The card's buttons open Feed, Storage > Goods and Storage > Forecast.
- **ANIM-097** The feeding order the planner assumes (the first group that has food; all groups at once for parallel
  feeding) matches what the animals really eat in FS25. [manual]

## Alerts
- **ANIM-100** A building with animals whose food lasts under 2 days raises a warning, under half a day a critical
  alert; it opens Feed at the building.
- **ANIM-101** An empty water tank (no automatic water) that animals use raises a critical alert.
- **ANIM-102** No straw in a building that needs straw raises a warning.
- **ANIM-103** Groups below 50 % health raise one warning per building, which opens the worst group in Herds.
- **ANIM-104** A product store above 90 % raises a warning; a full milk tank (which stops the milk) is critical.
- **ANIM-105** Settings > Notifications > Animals switches these pop-ups off; the alerts still show in the window.

## Shared data
- **ANIM-110** The farm's feed need per month (per food group, straw, and water only of buildings without automatic
  water) is offered to the other modules (crop plan demand, storage forecast, production chains).
