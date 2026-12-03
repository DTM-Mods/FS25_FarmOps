# Crop plan (PLAN)
The Crop plan module plans a crop for every own field for up to five years, judges each choice by crop rotation,
compares the plan with what the farm's animals and productions need, and suggests a plan for every open year (the
farm's own needs first, then the best margin). The plan and the crops the farm leaves out are shared by the whole farm
in multiplayer; the module's settings are each player's own.

<!--
Code: scripts/views/FOViewPlan.lua (tabs, suggestions, plan ahead), scripts/data/FOCrops.lua (plantable crops,
rotation rules, cover crops, left-out crops), scripts/FOShared.lua (the shared plan: kind "plan"; left-out crops:
kind "planSkip"). History: PATCH_NOTES.md 1.3.1.0 to 1.3.3.2.
"Own fields" below means the fields the farm owns that are not marked "Not farmed".
-->

## The plan and its years
- **PLAN-001** The plan holds at most one crop per field and year; it belongs to the farm, and every player of the
  farm sees and edits the same plan.
- **PLAN-002** The plan's tabs show the current year and the years after it, as many as the setting "Years to plan".
- **PLAN-003** Only fields the farm owns can be planned; a change for a field of another farm is refused.
- **PLAN-004** A player can only change the plan of their own farm; an admin may change any farm's plan, still only
  on fields that farm owns.
- **PLAN-005** The server (or single player) saves the plan with the savegame, and it is the same after the savegame
  is loaded again.
- **PLAN-006** In multiplayer a change made on a client goes to the server, which checks it and sends it to every
  player.
- **PLAN-007** A player who joins gets the farm's current plan and left-out crops.
- **PLAN-008** A change the game refuses shows "Not allowed"; a change sent from a multiplayer client shows "Sent".
- **PLAN-009** Fields marked "Not farmed" are left out of every Crop plan tab and of the suggestions.
- **PLAN-010** "Farm it again" brings a field back into the crop plan.
- **PLAN-011** The 5-year plan, Demand, Calendar and Why have a year button on Extra 2 ("Year: N") that steps to the
  next planned year and after the last one back to the current year; the "Editing" tile shows the selected year.
- **PLAN-012** When "Years to plan" drops below the selected year, the tabs go back to the current year.
- **PLAN-013** On a dedicated server the plan survives a server restart. [manual]

## 5-year plan
- **PLAN-020** One row per own field: field, area, the crop on it now, and one column per planned year, the current
  year first.
- **PLAN-021** The selected year's column heading is marked with "»".
- **PLAN-022** A planned crop shows its name, red when its rotation verdict is Poor and orange when Fair.
- **PLAN-023** In the current year a field with a crop in the ground (not harvested, withered or empty) and nothing
  planned shows that crop's name dimmed, and "<crop> (growing)" on its card.
- **PLAN-024** A year with nothing planned (and nothing growing) shows "-" in the table and "Not planned" on the card.
- **PLAN-025** Tiles: the selected year, Planned fields (count, hectares and a progress bar), Not planned, and the
  rotation strictness.
- **PLAN-026** "Not planned" counts only fields that have neither a planned crop nor, in the current year, a growing
  crop.
- **PLAN-027** The field card lists every year with its crop and rotation badge (Good, OK, Fair, Poor).
- **PLAN-028** With a crop planned in the selected year the card shows the expected harvest (base yield x area x the
  field's yield factor), its value at the best price, the sowing months and the rotation reason.
- **PLAN-029** With nothing planned in the selected year the card explains how to pick a crop.
- **PLAN-030** "< Crop" and "Crop >" step the selected year's crop through every plantable crop (cover crops
  included) in title order, with "nothing planned" between the last crop and the first.
- **PLAN-031** "Clear" takes the selected year's crop out of the plan; it is grayed out when nothing is planned.
- **PLAN-032** Plantable crops are the crops with at least one sowing month that show on the map, without permanent
  crops (grapes, olives, poplar).

## Rotation
- **PLAN-040** One row per own field: the crop sequence (last harvest, the crop now, a different crop planned for
  this year, a suggested cover crop in brackets, the next planned crop and the one after), the verdict badge and the
  advice.
- ~~**PLAN-041**~~ Retired in 1.3.4.1, replaced by PLAN-046 (a harvested field took next year's plan).
- **PLAN-046** The "next" crop follows FLD-016: next year's plan while a crop is in the ground, this year's for a
  harvested, withered or bare field.
- **PLAN-042** A field without a next crop planned shows "Not planned" and asks to plan the next crop.
- **PLAN-043** Tiles: Good rotations (verdict above OK), To rethink (below OK), Cover crops (gaps a cover crop fits,
  or "switched off"), and the rotation strictness.
- **PLAN-044** The list starts with the worst verdict; fields without a next crop come last.
- **PLAN-045** The card has "Edit plan" (5-year plan on that field) and "Why" (Why tab on that field).

## Rotation rules
- **PLAN-060** A verdict is a score from -2 to 2, shown as Poor (-2), Fair (-1), OK (0) or Good (1 and 2).
- **PLAN-061** The crop before a year is the plan (or a suggestion) for the year before; without one, the crop on
  the field now; without one, the last harvested crop (the field history, else the server's harvest log).
- **PLAN-062** For the current year, when the crop growing now is the planned one (or nothing is planned), the crop
  before is the last harvest before this year.
- **PLAN-063** The same crop again is Poor, except grass and regrowing crops, which are OK to keep.
- **PLAN-064** Another crop after a legume is Good (+2); after grass, and a cereal after a root crop or an oilseed,
  are Good (+1).
- **PLAN-065** Cereal after cereal and corn after corn are Fair; root crop after root crop is Poor.
- **PLAN-066** Any other pair, or an unknown crop before, is OK.
- **PLAN-067** With a cover crop between two main crops the rule compares the main crop before it, and the verdict
  rises one step (at most Good +2); with no main crop known before the cover crop the verdict is Good (+1).
- **PLAN-068** Strictness Strict turns Fair into Poor; Relaxed turns Poor into Fair; Normal keeps the rule.
- **PLAN-069** With "Prefer cover crops" on, a cover crop is suggested where the field lies free for two months or
  more between the last harvest month of the crop before and the first sowing month of the next crop.
- **PLAN-070** A suggested cover crop must be sowable in that gap at least two months before the next crop's
  sowing; the verdict then counts it as the crop in between.
- **PLAN-071** The crop groups and rules are FarmOps's own rules of thumb, not game rules, and the texts say so.

## Demand
- **PLAN-080** One row per good the farm's animals and productions use: the need per year (monthly use x 12), the
  stock, the planned harvest, the area planned / needed, a coverage bar and who uses it (Animals, Productions).
- **PLAN-081** A feed group of several fill types counts the stock, harvest and area of every one of them.
- ~~**PLAN-082**~~ Retired in 1.3.4.1, replaced by PLAN-096 (a withered crop still counted as harvest).
- **PLAN-096** The planned harvest of the current year is the crop in the ground (FLD-016), or the plan on a field
  that is bare, harvested or withered; in later years it is the plan only.
- **PLAN-083** Stock counts only in the current year; in later years a good from the fields is covered by the
  planned harvest alone (its stock shows faint on the card).
- **PLAN-084** A good comes "from the fields" when a plantable crop that is not a cover crop and has a yield gives it;
  the crop with the most liters per hectare stands for it, a crop the farm did not leave out before one it did.
- **PLAN-094** A crop left out of the suggestions still makes its good one from the fields (the player may plan it by
  hand); the card then says the crop is left out.
- **PLAN-095** Extra 2 switches the year, through the years planned.
- **PLAN-085** Area needed = (need per year less the stock in the current year) / (that crop's liters per hectare x
  the own fields' average yield factor, weighted by area, at least 10 %).
- **PLAN-086** Area planned is the area of own fields whose crop in that year gives the good; it is green when it
  reaches the area needed and orange below.
- **PLAN-087** A good no field crop gives (water, diesel, ...) is dimmed, reads "not a field crop", and its coverage
  is the stock against a year's need in every year.
- **PLAN-088** Tiles: the selected year, Goods needed, Plan covers (goods covered / goods from the fields, "-" when
  there are none), Hectares planned / needed, and Not from fields.
- **PLAN-089** "Plan covers" counts goods from the fields whose stock (current year) plus planned harvest reaches a
  year's need, without the needs reserve.
- **PLAN-090** The list starts with goods from the fields, the least planned area against the area needed on top;
  goods not from the fields come last.
- **PLAN-091** The card shows the need per year and per month, stock, the best crop and its yield per hectare, the
  planned harvest, area planned and needed, the target with the needs reserve (when it is above 0), what is missing
  and the coverage, with a Covered or Short badge.
- **PLAN-092** The card of a good from the fields has buttons to Suggestions and the 5-year plan.
- **PLAN-093** A farm whose animals and productions need nothing sees a message saying so.

## Forecast
- **PLAN-100** One row per own field with something to count this year: the growing crop ("Growing"), or this
  year's plan ("Planned") when nothing grows or the crop is harvested or withered.
- **PLAN-101** Crops without a yield and fields with nothing growing or planned get no row; the Not planned tile
  counts those fields.
- **PLAN-102** A field's value is its expected harvest x the best price, less the seed for a planned crop.
- **PLAN-103** Tiles: expected income, area counted, income per hectare, the best crop by value, and Not planned.
- **PLAN-104** The list starts with the highest value.

## Suggestions: ranking the crops of a field
- **PLAN-120** Cover crops, crops without a yield and crops the farm left out are never suggested.
- **PLAN-121** Strictness sets which verdicts a suggestion may have: Relaxed any, Normal no Poor, Strict OK or
  better.
- **PLAN-122** A crop's value per hectare is the Advisor's margin per hectare when the Advisor has one for the crop,
  else the expected liters per hectare at the field's yield factor x the best price.
- **PLAN-123** Crops are ranked by value + |value| x weight x verdict, the weight 4 % (Relaxed), 8 % (Normal) or
  15 % (Strict), so the rotation moves even a negative margin by a share of its size.
- **PLAN-124** The crop ranked first is the field's best crop for that year.

## Suggestions: plan ahead
- **PLAN-140** Suggestions propose a crop for every open year of every own field, up to the years to plan.
- **PLAN-141** A year is open when nothing is planned for it; there is one proposal per field and open year and none
  for a planned year.
- ~~**PLAN-142**~~ Retired in 1.3.4.1, replaced by PLAN-146 (a withered field was not open this year).
- **PLAN-146** A field with a crop in the ground (FLD-016) is open from next year on; a bare, harvested or withered
  field is open this year.
- **PLAN-143** The years are proposed in order, and each year's rotation counts the proposals of the year before as
  if they were planned.
- **PLAN-144** In each year the farm's own needs are served first, then every other open field gets a crop by
  margin (or value).
- **PLAN-145** A crop the farm left out is never proposed.

## Suggestions: the farm's own needs
- **PLAN-160** With "Plan for the farm's own needs" on (the default) the goods the animals and productions use that a
  field crop can give are planned first, every year.
- **PLAN-161** Only needs with a use above 0 and at least one fill type a not-left-out crop gives count.
- **PLAN-162** A need's target per year is its yearly use x (1 + the needs reserve).
- **PLAN-163** A need is supplied by the stock (current year only), the expected harvest of what is planned or
  growing that year, and the proposals made for it so far.
- **PLAN-164** The least covered need (the largest missing share of its target) is served next.
- **PLAN-165** A need gets the open field whose best ranked crop for that need ranks highest, and that crop, which
  gives the need's fill type.
- **PLAN-166** A field serves one need at most; needs are served until each reaches its target or no open field can
  grow it.
- **PLAN-167** With the setting off no proposal is made for needs, and every open year still gets a proposal by
  margin.
- **PLAN-168** A bigger needs reserve never plans fewer fields for the needs.
- **PLAN-169** A need counts as covered when it reaches its target in every planned year.

## Suggestions: crop share limit
- **PLAN-180** With a crop share limit a crop picked by margin may cover at most that share of the own fields' area
  in a year.
- **PLAN-181** A crop's land in a year counts its planned and growing fields, the proposals for needs and the
  proposals already made that year.
- **PLAN-182** Proposals for the farm's needs and planned or growing crops count towards the limit but are never
  moved.
- **PLAN-183** A field whose best crop would go over gets its next best crop that keeps within the limit, and reads
  "Spread (share limit)".
- **PLAN-184** With the limit on, bigger fields choose first (same size: the lower field number).
- **PLAN-185** A crop's first field in a year may go over the limit on its own.
- **PLAN-186** When no crop keeps within the limit the field keeps its best crop.
- **PLAN-187** With the limit Off no proposal is moved.
- **PLAN-188** With the limit on there is still one proposal per open year.
- **PLAN-189** A moved proposal's card names the crop that would have earned more and the share it would have
  reached.

## Suggestions tab
- **PLAN-200** One row per proposal: field, year, suggested crop, what it is grown for ("Own use: <good>", "Best
  margin" or "Best value", "Spread (share limit)"), value per hectare, value for the field, rotation badge.
- **PLAN-201** The columns and the How tile say margin when the Advisor's margins rank the crops, else value.
- **PLAN-202** The list is sorted by field, then year.
- **PLAN-203** Tiles: Suggestions (count, years ahead), Farm's own needs (needs covered every year / needs, "-" when
  off or none; opens Demand), How, Left out (count), and Crop share limit (its value and how many proposals moved;
  opens Settings).
- **PLAN-204** A card for a need names the good, who uses it, about how much this field gives of the yearly need, and
  the reserve when there is one.
- **PLAN-205** A card also gives the rotation reason and, when one fits, a cover crop tip with its sowing month.
- **PLAN-206** A card says the proposal builds on the suggestion for the year before when that year is neither
  planned nor the field's first open year.
- **PLAN-207** Apply (the card's first button) puts only that proposal into the plan.
- **PLAN-208** Apply says which field, year and crop went into the plan, and how many more Apply all would take.
- **PLAN-209** The card also has Why and Edit plan.
- **PLAN-210** Apply all (Extra 2, only when there are proposals) asks to confirm with the count, then puts every
  proposal into the plan.
- ~~**PLAN-211**~~ Retired in 1.3.4.1, replaced by PLAN-213 (it counted refused suggestions too).
- **PLAN-213** Apply all says how many suggestions went into the plan, counting only those the farm may plan (a
  warning color when some were refused, "Not allowed" when none); a client says "Sent to the server" and hears
  about each refusal from the server (CORE-192).
- **PLAN-212** With nothing to suggest the tab says every field is planned.

## Calendar
- **PLAN-220** One row per own field for the selected year: the planned crop (or "<crop> (growing)" in the current
  year, or "Not planned", dimmed), a 12-month strip from March to February, and the harvest months.
- **PLAN-221** The strip marks S for the planned crop's sowing months, H for its harvest months, "S H" for both, N
  for the harvest of the crop growing now (current year) and C for a suggested cover crop's sowing months.
- **PLAN-222** In the current year this month's cell is highlighted.
- **PLAN-223** Harvest months are worked out from the crop's growth data from every sowing month (regrowing crops
  also from their cut state); "-" when the game data doesn't tell.
- **PLAN-224** Tiles: the selected year, Planned (of all fields), Sow now (planned crops whose sowing month it is, in
  the current year) and Cover crops.
- **PLAN-225** The card shows the crop now and its growth, its harvest months (current year), the planned crop with
  sowing and harvest months, the next sowing (current year), the rotation and a cover crop; with Edit plan and Why.
- **PLAN-226** The strip's letters and colors are readable in every theme. [manual]

## Why
- **PLAN-240** One row per own field for the selected year: the crop before, the planned (or growing) crop, its
  verdict, the suggested crop and the rule.
- **PLAN-241** A field with a crop growing in the current year gets no suggestion for that year, and the card says
  the crop grows already.
- **PLAN-242** The card shows the crop before and where it comes from (growing now, planned, last harvest), the crop
  judged, the rule, the strictness and the verdict.
- **PLAN-243** The card lists the three best crops with their value per hectare and verdict, the crops left out and
  the crops the rotation rules out, at most 13 lines.
- **PLAN-244** The card explains in plain words the rotation steps, the verdict, what ranked the crops (margin or
  value per hectare) and a better crop or the suggestion.
- **PLAN-245** Apply on the card puts the suggestion into the plan; it is grayed out without a suggestion or when the
  plan has that crop already.
- **PLAN-247** Apply on the card says which field, year and crop went into the plan, like Apply in Suggestions.
- **PLAN-246** Tiles: the selected year, To rethink (planned crops below OK; in the current year also a growing crop
  below OK), Better crop possible (the plan differs from the suggestion) and the rotation strictness.

## Settings
- **PLAN-260** The tab lists the module's settings with their value and whether they are changed; a setting's card
  steps through its choices.
- **PLAN-261** The settings are each player's own (this PC), not the farm's.
- **PLAN-262** Choices and defaults: Years to plan 2 to 5 (default 5), Rotation strictness Relaxed / Normal / Strict
  (default Normal), Prefer cover crops (default off), Plan for the farm's own needs (default on).
- **PLAN-263** Needs reserve: 0 to 30 % in steps of 5, default 10 %.
- **PLAN-264** Crop share limit: Off, 20, 25, 30, 35, 40, 50 or 60 %, default 35 %; Off reads "Off".
- **PLAN-265** A setting switched off stays off and is not read as its default.
- **PLAN-266** Tiles: Years to plan, strictness, crop share limit, own needs (On with the reserve, or Off) and Left
  out.

## Left-out crops
- **PLAN-280** Below the settings, one row per plantable crop that is not a cover crop: "Suggest <crop>", Suggested
  or Left out, and that it is a farm setting.
- **PLAN-281** "Leave out" and "Suggest again" on the crop's card switch it; the choice is the farm's and every
  player of the farm sees it.
- **PLAN-282** The card of a left-out crop shows who left it out.
- **PLAN-283** A left-out crop can still be planned by hand.

## Clear plan
- **PLAN-300** Settings has "Clear plan" on Extra 2 while something is planned from this year on; without that there
  is no button.
- ~~**PLAN-301**~~ Retired in 1.3.4.1, replaced by PLAN-304 (it also tried fields the farm no longer owns).
- **PLAN-304** Clear plan asks to confirm with the number of planned crops on the farm's own fields, then takes
  every crop planned on them from this year on out of the plan.
- **PLAN-302** Clear plan keeps earlier years, the settings and the left-out crops.
- ~~**PLAN-303**~~ Retired in 1.3.4.1, replaced by PLAN-305 (it said "empty" when only some changes were accepted).
- **PLAN-305** Clear plan says the plan is empty again only when every change was accepted, "Not allowed" otherwise;
  a client says "Sent to the server".
