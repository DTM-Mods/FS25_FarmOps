# Production (PROD)
The Production module shows the farm's production points: their recipes, storage, what they cost and earn, where
their inputs come from and where their products go, and the server's daily record of what really ran. It switches
recipes and output modes only through the game's own events, after the player said Yes.

## Module
- **PROD-001** Every tab of the module opens without an error and has its title, also when FarmOps runs in another
  language.
- **PROD-002** The module has the tabs Plants, Recipes, Stock, Profit, Chains and Analysis, in this order.
- **PROD-003** Only production points of the player's own farm are shown.
- **PROD-004** Money values are estimates at today's prices: each good at the best selling price the Market knows,
  else the game's price, else its base price; inputs are valued at what they would sell for.
- **PROD-005** Rates per in-game hour are the recipe's cycles per month / the in-game hours of a month.
- **PROD-006** Recipes switched on at a point that shares its throughput split the cycles equally between them.

## Plants
- **PROD-010** Plants has one row per production point: status, recipes on of all, which recipes are on, the state of
  its inputs and its output mode (or "Mixed"); points with nothing switched on are dimmed.
- **PROD-011** A point's status is Waiting for inputs when a recipe waits for inputs, else Output full when a recipe
  has no room for its products or a kept product that a switched-on recipe makes is full, else Running when a recipe
  is on, else Off; the list is sorted in that order.
- **PROD-012** The Inputs column names the missing inputs, else the inputs that last less than 24 in-game hours, else
  says OK.
- **PROD-013** The tiles show points (and recipes on), recipes running of those on, points waiting for inputs, points
  with a full output and the profit per hour right now.
- **PROD-014** Extra 2 cycles the filter All / Needs attention / Switched on / Switched off.
- **PROD-015** The card lists the recipes with their status (7 at most, then "N more"), storage fill, output mode,
  costs and profit per hour and notes on what is missing, full or low; buttons Recipes and Stock.

## Recipes
- **PROD-020** Recipes has one row per recipe: plant, status, cycles per hour, inputs » outputs, running costs and
  profit per hour; recipes that are off are dimmed.
- **PROD-021** A recipe's profit per hour is at full speed: output value - input value - running costs.
- **PROD-022** The profit-now tile counts running recipes at their share of the cycles minus their costs, and recipes
  that are on but waiting only with their running costs (the game charges them).
- **PROD-023** Switch on / off asks Yes / No with the recipe and plant name, then sends the game's own event and says
  it was switched.
- **PROD-024** Only the owning farm's players with the farm right "manage productions" can switch a recipe or change an
  output mode; for others the button is disabled and an attempt says it cannot be changed.
- **PROD-025** A switched recipe or output mode reaches the server and every other player. [manual]
- **PROD-026** The card lists inputs per hour with the stock (orange when it is not enough) and outputs per hour with
  their mode, and notes a missing input, a full output or a shared speed.

## Stock
- **PROD-030** Stock has one row per good in each point's storage: role (input, product or both), level bar, time and
  output mode.
- **PROD-031** The time says how long an input lasts at today's use (empty now in red, orange under 24 h) or when a
  product is full (full now in red, orange under 24 h).
- **PROD-032** A kept product counts as full at 99 % of its capacity; products sold directly or distributed never count
  as full.
- **PROD-033** The tiles show the amount stored, the products' value, low inputs, products above 90 % that are kept,
  and the fill of all storage.
- **PROD-034** A product's card has a button that sets the next output mode (Store, Sell directly, Distribute, then
  Store again) after a Yes / No.
- **PROD-035** Setting a product back to Store works in the game. [manual]

## Profit
- **PROD-040** Profit ranks every recipe by profit per hour at full speed; the bar is relative to the biggest profit or
  loss.
- **PROD-041** The tiles show the best recipe, the profit now, recipes that are on and lose money, the best recipe that
  is off, and the number of recipes.
- **PROD-042** Extra 2 switches between the table and a chart of the top 24 (red: loss, green: on, gray: off).

## Chains
- **PROD-050** Chains has one row per input and product of each point: where it comes from (inputs) or where it goes
  (products), up to three names then "+N", and a chain state.
- **PROD-051** An input comes from own fields whose crop or by-product is the good (straw from cereals, hay, grass and
  silage from grassland, silage and chaff from corn and grassland), animal products, other production points, bunker
  silos, or stock elsewhere on the farm.
- **PROD-052** A product goes to other points' recipes, animal buildings that eat it or bed on it, its output mode and
  the best selling point.
- **PROD-053** An input is Made on the farm, From stock only or Not made on the farm; a product is Used on the farm or
  For sale.
- **PROD-054** Extra 2 cycles the filter All / Inputs / Products / Not made here.
- **PROD-055** The tiles show inputs, inputs made on the farm, inputs not made here, products and the share of products
  used on the farm.
- **PROD-056** The card's buttons open the plant, Storage > Goods and Storage > Forecast for the good.

## Analysis
- **PROD-060** Analysis reads the server's daily production records (counted on the server every 10 s from each
  recipe's status and rates, the last 240 days kept), so past days count and every player of the farm sees the same.
- **PROD-061** One row per recipe: running hours per day (bar: share of the time since it first appeared), stopped
  while on, made and used per day, profit per day and trend; the most profitable first.
- **PROD-062** Stopped while on = (time switched on - time running) / time switched on; a recipe never switched on shows
  "never on".
- **PROD-063** Stopped while on is red from 20 %, orange from 5 %, else green.
- **PROD-064** Every recipe row shows its Stopped while on.
- **PROD-065** A tile shows Stopped while on for all recipes together, with the running share of all time as its second
  line.
- **PROD-066** The trend compares the newer half of a recipe's days with the older half (from 4 days on): up or down
  beyond 10 %, else flat; fewer days say "new".
- **PROD-067** The card shows days recorded, running, stopped while on (hours per day and share), profit, outputs and
  inputs per day and a chart of the last 12 days' profit.
- **PROD-068** Extra 2 cycles Table, Value and costs chart and Profit chart, of the last 24 days.
- **PROD-069** Before the first record the tab shows a card that says nothing is counted yet and that the server
  writes it down once a day.

## Alerts
- **PROD-080** A point with a recipe waiting for inputs raises one warning that names the recipes and the missing
  inputs; it opens Plants at the point.
- **PROD-081** A point with a full output raises one warning that names the full products; it opens Stock at the first.
- **PROD-082** Settings > Notifications > Production switches these pop-ups off; the alerts still show in the window.

## Shared data
- **PROD-090** What the switched-on recipes use per in-game month (at their share of the cycles) is offered to the
  other modules (crop plan demand, storage forecast).
