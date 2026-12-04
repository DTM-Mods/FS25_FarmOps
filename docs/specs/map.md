# Map (MAP)
The farm's map inside the FarmOps window: the game's map picture with the game's own crop, growth, soil and farmland
layers, Precision Farming layers, overlays, a field filter and a measure tool, plus tabs for machines, shared pins,
the farm's field areas and the buildings of the map.

## Map panel
- **MAP-001** The Map module has the tabs Crops, Growth, Soil, Farmlands, Machines, Pins, Areas and Objects.
- **MAP-002** The map shows the game's own map picture with north up, and the tab's data drawn on top of it.
  [manual]
- **MAP-003** The mouse wheel over the map zooms in and out at the mouse, keeping the point under the mouse in place.
- **MAP-004** The zoom steps are 1, 1.5, 2, 3, 4, 6, 8 and 12 times; zoom 1 shows the whole map, centered.
- **MAP-005** Dragging with the left mouse button moves the map (its center never leaves the map) and selects
  nothing; a click without dragging selects what is under the mouse.
- **MAP-006** Buttons zoom in, zoom out and reset the view; a Zoom tile shows the zoom now.
- **MAP-007** Picking a row in the list while zoomed in centers the map on it.
- **MAP-008** The map shows a scale bar with a round length, a north arrow, the player's position and "loading"
  while a layer is being made. [manual]

## Field layers
- **MAP-020** Crops, Growth, Soil and Farmlands color the map with the game's own layer, the one the game's map
  screen uses, in the game's color-blind colors when that is on. [manual]
- **MAP-021** The legend lists the layer's entries with their colors; Crops lists only crops that grow on some
  field of the map.
- **MAP-022** Clicking a legend entry hides that crop or state on the map, clicking again shows it; hidden entries
  are dimmed.
- **MAP-023** The Farmlands legend lists every farm in its color, yours marked, and land for sale.
- **MAP-024** The list shows the fields the field filter lets through, on every layer, with field, crop and state.
- **MAP-025** The tiles per layer: Crops the number of crops and the biggest crop by area, Growth fields ready,
  growing and empty, Soil fields needing lime, weeds or fertilizer, Farmlands owned area and land for sale; then
  fields shown and zoom.
- **MAP-026** Clicking the map selects the field there: an own drawn field by its outline, else the field of the
  farmland there, else the nearest field center within 150 m.

## Field card
- **MAP-040** The field card shows the field's details as in the Fields module, with map actions.
- **MAP-041** Teleport puts the player on the field (its teleport point, else its center) and closes the window;
  in a vehicle it says to get out first.
- **MAP-042** An own field's card offers Plan crop (Crop plan at that field) and Details (Fields > Field list).
- **MAP-043** A field marked not farmed offers Farm it again and Details.
- **MAP-044** A field nobody owns offers Buy for its price, which opens Fields > Farmlands at that field.
- **MAP-045** The selected field is outlined with a dotted line in the accent color (every part of a merged
  field) and its number is drawn larger. [manual]

## Overlays and legend pages
- **MAP-060** The legend of every map tab but Areas (and Objects while it shows the list, which has no map) has
  three pages, legend, overlays and field filter; its first entry goes to the next page.
- **MAP-061** The overlays page switches field borders (on), field numbers (on), field areas (off), ownership
  (off), buildings (on), machines (off), pins (on), needs attention (on) and work going on now (on).
- **MAP-062** The switches and the filter are the player's own settings, kept between sessions.
- **MAP-063** A switch the tab decides itself is left off the overlays page (Machines: machines, Pins: pins,
  Objects: buildings).
- **MAP-064** Field borders are dotted; other farms' fields get borders and numbers only when the filter shows
  them or from zoom 2. [manual]
- **MAP-065** The ownership overlay tints own land green, other farms' land in their color and land for sale in
  the accent color; not on the Farmlands layer. [manual]
- **MAP-066** Needs attention marks own fields whose most urgent job has priority 60 or more, and names the job
  from zoom 3 or when selected.
- **MAP-067** Work going on now marks fields where an own machine works: a helper, or a player driving with an
  implement turned on, or lowered while moving.
- **MAP-068** Field areas shows the area under every field number shown; a field's label from Areas shows under
  its number in the label's color.
- **MAP-069** The legend shows at most 18 entries.

## Field filter
- **MAP-080** The filter offers all fields, own fields, own fields needing work and one crop, each with its number
  of fields.
- **MAP-081** The filter works on every map tab but Areas: the list, labels and marks leave the other fields out.
- **MAP-082** Choosing one crop again steps to the next crop; the crops are those growing on some field, by name.
  When no field has a crop the filter shows all fields.
- **MAP-083** When the filter is not "all fields", the land of the fields it leaves out is darkened. [manual]
- **MAP-084** When no field passes the filter, the card says so and names the filter.

## Measure tool
- **MAP-100** Measure, on the overlays page, makes every map click add a point instead of selecting; the status
  line says so.
- **MAP-101** The measure shows the length of the line and, from 3 points, the area inside it.
- **MAP-102** Undo removes the last point, Clear removes all; at most 60 points.
- **MAP-103** The measured line is drawn with its points and labeled with length and area. [manual]

## Soil and Precision Farming
- **MAP-120** On Soil, Extra 2 cycles the layer: the game's soil layer, pH, nitrogen, soil type, yield potential and
  soil samples.
- **MAP-121** Without Precision Farming its layers say it is off, in the tile, the legend and the card.
- **MAP-122** The tiles of a Precision Farming layer cover the own fields: pH average and fields more than 0.2 under
  their optimum; nitrogen average and fields under target; main soil type by area and number of types; average
  and best yield potential; sampled fields, unsampled fields and the cost to sample them.
- **MAP-123** The legend shows the layer's bands: pH from under 5.5 to over 7.2, nitrogen from under 40 to over
  220 kg, yield from under 85 % to over 115 %, samples none, old, few, fresh and in the lab.
- **MAP-124** pH and nitrogen are colored only where a soil sample was analyzed. [manual]
- **MAP-125** The Precision Farming card shows crop, soil type, yield potential and, for own fields only, pH against
  the optimum, nitrogen against the target, sample state and sampling price.
- **MAP-126** Order soil samples asks first with the field, number of samples and price, then orders them through
  Precision Farming and draws the layers again. [manual]
- **MAP-127** A field's sample state is the share of each state over a grid of points inside the field: 13 x 13
  over its bounds, 9 x 9 over each part of a merged field; without an outline, its center.

## Machines
- ~~**MAP-140**~~ Retired in 1.3.4.2, replaced by MAP-144 (big bags and machines borrowed for a contract were
  listed as the farm's machines).
- **MAP-141** On the map a helper is green, a driven machine blue, a parked one gray; the selected machine is bigger
  and named. [manual]
- **MAP-142** Clicking near a machine selects it; the reach gets smaller when zoomed in.
- **MAP-143** A machine's card shows state, distance and damage, and Details opens Machines > Fleet.
- **MAP-144** Machines lists the farm's own machines as Machines > Fleet counts them (MACH-003: no pallets, no big
  bags, no vehicles borrowed for a contract, no shop previews), without attached implements and other farms'
  machines, with name, state (helper, driven, parked) and distance, nearest first; the map draws the same machines
  (also with the machines overlay on other tabs).

## Pins
- **MAP-160** Pins belong to the farm: every player of the farm sees the same pins, kept by the server.
- **MAP-161** Add pin (Extra 2 or the card) asks for a name and puts the pin at the player's position; without a
  position it says so. It says "Pin added" only when the request was taken; when the player may not change the
  farm's pins it says only the farm's own players can.
- ~~**MAP-162**~~ Retired in 1.3.4.1, replaced by MAP-166 (on a full farm the pin was dropped but "Pin added" shown).
- **MAP-166** A farm has at most 40 pins. On a full farm Add pin says the farm has all 40 pins and to delete one,
  and sends nothing: checked before the name is asked and again before the pin is sent.
- **MAP-163** Each pin shows its name, the field it is in and its distance, sorted by name.
- **MAP-164** A pin's card shows distance and position and offers Rename, Color (the next of 7 colors) and Delete
  (asks first).
- **MAP-165** With the pins overlay on, the farm's pins show on the other map tabs too, in their color with their
  name. [manual]

## Areas
- **MAP-180** Areas lists every own field (also those not farmed), every excluded area and the entries that no
  longer apply, and outlines them on the map: merged fields violet, excluded areas red, own drawn fields in their
  label color.
- **MAP-181** The first three legend entries start a tool: merge fields, exclude an area, draw an own field.
- **MAP-182** Drawing a shape: every map click adds a corner (at most 48); Finish needs 3 corners, Undo removes the
  last, Cancel stops. Crossing edges are refused.
- **MAP-183** The first corner of an excluded area must be inside an own field and picks it; every corner of an own
  field must be on own farmland.
- **MAP-184** Merging: clicking an own field adds or removes it (at most 8), the first is the lead; a field can be in
  one merge only.
- **MAP-185** Finish asks for a name (a default is offered); the change is shared with the farm and the server
  checks it.
- **MAP-186** A field's card shows used and excluded area, merge members and lead, crop, label and exclusions, and
  offers note and label, merge and exclude (own drawn fields: rename and delete).
- **MAP-187** A field can have a note, a label and a label color (one of 8); the label shows on the map.
- **MAP-188** An entry that no longer applies (e.g. the field was sold) is dimmed with the reason, and its card can
  delete it.
- **MAP-189** An own field must cover at least 100 m² and an excluded area at least 4 m²; a smaller shape is
  refused as too small.
- **MAP-190** Rename (an own drawn field or an excluded area) asks for the name with the old one offered; the name is
  trimmed and cut at 40 characters and the card says Saved. An empty name is refused with the message "That name or
  text is too long." and the old name stays.

## Objects
- **MAP-200** Objects lists the farm's own buildings and every selling point, production, animal building, workshop
  and shop of the map, whoever owns them, and the map's own storages; fences are left out.
- **MAP-201** Each object shows its name, kind, owner (you, another farm, the map) and distance, nearest first.
- **MAP-202** Extra 2 switches between the list and the map.
- **MAP-203** The tiles show objects, selling points, own buildings and the nearest selling point with distance and
  compass direction.
- **MAP-204** An object's card shows kind, owner, distance with direction, position, animals of an animal building
  and the 6 best prices of a selling point.
- **MAP-205** "Set map target" makes the object's map marker the game's map target (GPS) and says so; on the object
  that is already the target the button reads "Remove map target" and takes the target off. An object without a map
  marker can't be a target (the button is grayed out).
- **MAP-206** Show on map switches to the map and centers on the object, zoomed in to at least 4 times.
- **MAP-207** Own objects with a module of their own, and selling points, offer to open that module.
- **MAP-208** With the buildings overlay on, the objects show as markers on the other map tabs; names from zoom 4
  (own from zoom 3) or when selected. [manual]
