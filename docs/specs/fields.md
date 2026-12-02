# Fields (FLD)
The Fields module lists the farm's fields and everything known about each: crop, growth, soil, what happened on it,
the land of the map with owners and prices, and what each harvest brought. An own field can be marked "Not farmed" to
keep it out of planning, work and totals.

## Tabs
- **FLD-001** The module has five tabs in this order: All fields, Soil, History, Farmlands, Analysis.
- **FLD-002** Every tab opens without an error, and its rows and cards build, in every language the mod speaks.

## Field state
- **FLD-010** Every field of the map is known with its name, number, area, farmland and owner; a field is own when
  the player's farm owns its farmland.
- **FLD-011** A field's state is read at its label point: crop, growth (empty, growing x/y, ready, needs topping,
  harvested, withered, regrowing), ground (plowed, cultivated, seedbed), fertilizer level, lime, plowing, rolling,
  weeds, stones and yield factor.
- **FLD-012** The state is right on a multiplayer client too, not only on the server. [manual]
- **FLD-013** Lime, plowing, weeds and stones only count when the savegame has them switched on.
- **FLD-014** A field goes by the farm's own label when it has one, an own drawn field by its name, any other by
  "Field <name>".
- **FLD-016** A field has a crop this year while one is in the ground (growing, ready or to be topped). A
  harvested or withered field, and a bare one, is free this year: its next crop is this year's planned crop, else
  next year's. Every screen uses this one rule (5-year plan, suggestions, demand, forecast, rotation, calendar,
  field work, inputs).
- **FLD-015** The tabs follow changes on the fields within a few seconds.

## Field card
- **FLD-020** A field's card shows crop, area note (merged fields, cut-out areas), growth (a bar while growing),
  fertilizer level, lime, plowing, weeds, stones, rolling when needed, expected yield and its value, yield factor, the
  crop planned this year and next, and Precision Farming soil type, pH and nitrogen when known; at most 13 lines.
- **FLD-021** Its notes give the farm's note on the field, then up to three needs with the reason for each, "nothing
  to do" when there are none, and the owner for a field of another farm.
- **FLD-022** Its buttons: Show on map (Map > Crops at the field); on an own farmed field also Plan crop (Crop plan at
  the field) and Field work (the work list at the field's most urgent job).

## All fields
- **FLD-030** One row per own field, "Not farmed" ones included, sorted by number: crop, growth bar (percent while
  growing, full when ready), state, area, fertilizer level and the first two needs ("+N" for more).
- **FLD-031** Extra 2 filters: All, Needs work, Ready (ready or needs topping), Empty, Not farmed.
- **FLD-032** Tiles: farmed fields with their hectares (and how many are not farmed), fields ready with hectares,
  growing fields of all, fields needing work, average fertilizer level.
- **FLD-033** "Not farmed" fields don't count in the hectares, ready, growing or fertilizer tiles.
- **FLD-034** Without own fields the list says so; when the filter hides every field it says nothing matches.

## Not farmed
- **FLD-040** In All fields the card of a farmed own field offers Not farmed as its third button (in place of Field
  work).
- **FLD-041** Marking an own field as not farmed is accepted.
- **FLD-042** A not farmed field has no needs.
- **FLD-043** The farm's farmed fields leave it out (calendar, forecasts, reports, hectare totals), while the field
  list, the map and Areas keep it.
- **FLD-044** Field work has no jobs for it.
- **FLD-045** The crop plan leaves it out.
- **FLD-046** It raises no field alerts (ready, withered, last month to sow, low yield, late treatments).
- **FLD-047** All fields still shows it, dimmed.
- **FLD-048** Its state in All fields reads "Not farmed".
- **FLD-049** Its card offers Farm it again (also on the map card).
- **FLD-050** Farm it again makes it a farmed field again: it is back in the crop plan, field work and totals.
- **FLD-051** The filter Not farmed lists only the not farmed fields.
- **FLD-052** The mark belongs to the farm and is shared through the server: every player of the farm sees it.
- **FLD-053** The server refuses to mark a field the farm doesn't own.

## Soil
- **FLD-060** One row per own farmed field: lime (needs lime or OK), fertilizer level, weeds, stones.
- **FLD-061** With Precision Farming running (and not switched off in FarmOps' settings) the tab adds soil type, pH (a
  bar against the soil's best pH, low when more than 0.2 under it) and nitrogen in kg/ha (a bar against the crop's
  target).
- **FLD-062** Tiles: fields that need lime, with weeds and with stones (of all); with Precision Farming fields with low
  pH and low nitrogen, without it a tile saying Precision Farming is off.
- **FLD-063** Soil type, pH and nitrogen match Precision Farming's own maps for the field. [manual]

## History
- **FLD-070** One row per own farmed field: crop, the last event and when, how many harvests and events; newest
  first.
- **FLD-071** This PC records sowing, harvest, fertilizing, liming and plowing on the fields while the game runs, and
  keeps the record across sessions.
- **FLD-072** A field's card lists up to 13 events, newest first; its button opens the field in All fields.
- **FLD-073** A tile counts all recorded events.

## Farmlands
- **FLD-080** One row per field of the map: owner (You, For sale or the farm's name), area, price, price per hectare
  and crop; other farms' land is dimmed.
- **FLD-081** Tiles: own hectares, fields for sale, the cheapest price per hectare, the farm's balance.
- **FLD-082** The card of land for sale offers Buy and Show on map (Map > Farmlands at the field).
- **FLD-083** Buy refuses when the farm hasn't the money, asks first with the price, then sends the purchase to the
  server.
- **FLD-084** The card of own land offers Sell land (in multiplayer only for a player logged in as server admin) and
  Show on map; selling asks first with the price.
- **FLD-085** A purchase or sale changes the land's owner and books the game's price. [manual]

## Analysis
- **FLD-090** One row per own farmed field: the last harvest (year and crop), liters, liters per hectare, percent of
  the crop's base yield, the average percent over all seasons and the number of seasons.
- **FLD-091** The server records every harvest on the farm's fields (combines, forage harvesters, forage wagons,
  balers), also while no player of the farm is online; every player of the farm sees the same records. [manual]
- **FLD-092** Extra 2 filters: All fields, With records.
- **FLD-093** Tiles: liters harvested this year, the average against the base yield, the best and the worst field,
  the seasons recorded and how many fields have records.
- **FLD-094** A field's card lists up to 7 seasons, the average yield and its percent of the base, the total, the base
  yield of the last crop and its by-products (straw), with a chart of up to 12 seasons (oldest left).
- **FLD-095** A field's card offers Details (All fields), Plan crop and Show on map.

## Alerts
- **FLD-100** A field ready to harvest is a warning that opens Field work at its harvest (or mowing) job.
- **FLD-101** A withered field is a warning that opens All fields at it.
- **FLD-102** A harvest this year below 70 % of the crop's base yield is a note (no pop-up) that opens Analysis at the
  field; only when the machines measured the harvested area.
