# Field work (WORK)
The Field work module turns what the own fields need into jobs, most urgent first, with the reason for each and the
time it takes with the farm's own machines. The farm shares a treatment plan (who does what in which month), and the
module shows the work done, the player's own rules for which jobs show, and the seed, fertilizer, lime and herbicide
the coming work takes.

## Tabs
- **WORK-001** The module has seven tabs in this order: Work list, By work, Schedule, Treatment plan, Done work, Rules,
  Inputs.
- **WORK-002** Every tab opens without an error, and its rows and cards build, in every language the mod speaks.

## Jobs
- **WORK-010** A job is one kind of work one own farmed field needs now; "Not farmed" fields have none.
- **WORK-011** A crop ready to harvest needs Harvest (grass: Mow), one that needs topping Topping, a withered one
  Clear, a harvested one Cultivate.
- **WORK-012** A growing crop needs Weed while it has weeds and is under 60 % grown, Fertilize while its fertilizer
  level is under the rule's level and it is under the rule's growth, Roll while the ground needs rolling and it is
  under 35 % grown.
- **WORK-013** A bare field needs Sow <crop> when the plan has a crop for this year that can be sown this month, Sow
  when nothing is planned, and Cultivate when the ground isn't prepared yet.
- **WORK-014** Lime when the soil needs lime (not while the crop is ready); Plow when the savegame asks for plowing and
  the field is bare, harvested or withered; Collect stones while there are stones and the field is bare or the crop is
  under 30 % grown.
- **WORK-015** Each job is Urgent, Soon or Later: harvest, topping and sowing a planned crop on prepared ground are
  urgent; weeding, clearing, fertilizing and sowing a planned crop on unprepared ground are soon; the rest is later.
- **WORK-016** Every job has a reason ("why"); when one of the player's rules changed the advice, the reason says so.
- **WORK-017** The module's side menu badge counts the urgent jobs that aren't done.
- **WORK-018** In the last month a planned crop can be sown on a bare field, a warning opens the Work list at that
  sowing job.

## Work list
- **WORK-020** One row per job, most urgent first: urgency, work, field, crop, area, time, plan status and reason;
  done jobs are dimmed, skipped jobs are left out.
- **WORK-021** Extra 2 filters: All work, Harvest (harvest, mow, topping), Sowing, Crop care (fertilize, lime, weed,
  roll), Soil work (cultivate, plow, stones, clear).
- **WORK-022** Tiles: jobs, urgent jobs, hectares to harvest, fields to sow, and the hours the listed jobs that aren't
  done take.
- **WORK-023** A job's card is the field card titled "<work> · <field>", with the time needed and the plan status on
  top and the reason in its notes.
- **WORK-024** The card's buttons: Mark done (Reopen when done), Plan it (Treatment plan at the job), Show on map.
- **WORK-025** Mark done marks the job done in the farm's treatment plan; Reopen takes that mark away.

## Work time
- **WORK-030** A job's time is worked out with the farm's best fitting machine set (implement with a tractor, or a
  combine), from the machines' working width and speed.
- **WORK-031** Seeders without the job's seed and headers for other crops are left out.
- **WORK-032** Without a fitting machine the time shows "-" and the card says which kind of machine is missing.
- **WORK-033** The card marks the time in the warning color when the machine set isn't free now.
- **WORK-034** The working widths and speeds read from the farm's machines are right in the game. [manual]
- **WORK-035** A sprayer counts as a machine for fertilizing when it takes a fertilizer (fertilizer, liquid
  fertilizer, manure, slurry or digestate), for liming when it takes lime and for weeding when it takes herbicide; a
  sprayer whose fill types can't be read counts for all three.

## By work
- **WORK-040** One row per kind of work: its most urgent job's urgency, fields, hectares, hours ("-" when no job has
  an estimate) and up to six field names.
- **WORK-041** Tiles: kinds of work, the hours of all jobs, own machines that can do field work.
- **WORK-042** A kind's card lists its fields (up to 13) with crop, area and hours; Show these jobs opens the Work
  list filtered to that kind's group.

## Schedule
- **WORK-050** One row per month for the next 12 months, starting with this month.
- **WORK-051** Harvests: a field with a growing or ready crop shows in the crop's first harvest month from now, with
  the hectares per month.
- ~~**WORK-052**~~ Retired in 1.3.4.1, replaced by WORK-056 (a harvested field took next year's plan).
- **WORK-056** Sowings: the crop planned next (FLD-016) shows in its first sowing month from now.
- **WORK-053** Planned treatments with a month show in that month.
- **WORK-054** Tiles: the month and day, harvests this month with hectares, sowings this month, planned treatments
  this month, harvests and sowings next month.
- **WORK-055** A month's card lists its fields with the work (up to 13 lines, "nothing due" when empty) and opens Crop
  plan or the Treatment plan.

## Treatment plan
- **WORK-060** The plan belongs to the farm and is shared through the server: every player of the farm sees the same.
- **WORK-061** The server takes plan entries only for the farm's own fields, known kinds of work, a status of planned,
  done or skipped, an assignee of up to 60 characters and a month of 0 to 12.
- **WORK-062** Rows: every job of the fields now (skipped ones too), plus entries that still count (planned, done or
  skipped, see WORK-067) whose need is gone, marked "no longer needed".
- **WORK-063** The card's first button moves the status on: Open, Planned, Done, Skipped, Open again; Open deletes
  the entry.
- **WORK-064** A job set to Planned without a month gets this month.
- **WORK-065** The month button goes none, this month, then up to 5 months ahead, then none, and makes the job
  planned; it is off for done and skipped jobs.
- **WORK-066** Assign asks for a name (cut to 40 characters) and makes the job planned; it is off for done and skipped
  jobs.
- **WORK-067** Planned lasts until changed, Done counts for one in-game month and Skipped for the rest of the in-game
  year; after that a need on the field is a new, open job.
- **WORK-068** A planned job whose month is over shows its month in red, counts as overdue, and raises an alert:
  a warning for the player it is assigned to, a note for everyone else; it opens the Treatment plan at the job.
- **WORK-069** Extra 2 filters: All, Open, Planned, Done, Skipped. Tiles: open, planned, done, skipped and overdue.
- **WORK-070** A job's card shows status, assignee, month, who changed it last and when, urgency and time (or "no
  longer needed"), crop and area.
- **WORK-071** A farm keeps up to 300 plan entries; near the limit the oldest done and expired skipped entries go
  first.
- **WORK-072** A change a client sends says "sent"; a refused change says "not allowed".

## Done work
- **WORK-080** One row per done job of the plan (with who did it) and per event this PC recorded on the own fields
  (sown, harvested, fertilized, limed, plowed, cleared); newest first.
- **WORK-081** Extra 2 filters: All, From the plan, Recorded. Tiles: done this month, done this year, from the plan,
  recorded.
- **WORK-082** A row's card shows when, work, source, who, assignee and area, with Details (Fields > History at the
  field).
- **WORK-083** A done job from the plan has Undo on its card, which asks first and takes the entry out of the plan.

## Rules
- **WORK-090** The rules are the player's own settings (per PC, also in Settings > Modules): Fertilize (below level 1,
  2 or 3, or below full; default full), Fertilize until growth (50, 75, 90 or 100 %; default 90 %), Harvest priority
  (First, Normal, Late; default Normal), Show weeding, liming, rolling, plowing and cultivating (default on), Ignore
  stones (default off), Fertilizer for planning (solid, liquid, slurry; default solid).
- **WORK-091** Each row shows the rule's value and whether it is changed or at its default.
- **WORK-092** A rule's card shows the current and default value and every choice with the selected one; Next and
  Previous (On / Off for a switch) change it, Reset goes back to the default (off when at the default).
- **WORK-093** A changed rule applies to the jobs at once.
- **WORK-094** A Show rule switched off hides that kind of job; Ignore stones hides stone collecting.
- **WORK-095** Harvest priority First makes harvests more urgent, Late less urgent (Soon instead of Urgent).
- **WORK-096** Tiles: rules changed, the fertilize rule, the harvest priority, kinds of job hidden.

## Inputs
- **WORK-100** Per field: seed for the next planned crop, fertilizer up to the Fertilize rule's level for it plus the
  levels missing now when the field needs fertilizer, lime where it needs lime, herbicide where it needs weeding.
- **WORK-101** The next planned crop is this year's for a bare, harvested or withered field (next year's when this year
  has none), and next year's for a field where a crop grows; a regrowing crop that already grows needs no seed.
- **WORK-102** Seed is what an own seeder for that crop uses, else the game's seeds.
- **WORK-103** Fertilizer is counted as the rule Fertilizer for planning says (solid, liquid or slurry).
- **WORK-104** Rates per hectare come from the game's spray types, else from estimates; a tile says which.
- **WORK-105** Totals (Extra 2 switches to Per field): per good the need, stock, missing amount, price and cost of the
  missing amount, the most expensive first.
- **WORK-106** Per field: next crop, seed, fertilizer (with passes), lime, herbicide and cost.
- **WORK-107** Prices are the game's cost per liter, else the good's base price.
- **WORK-108** Tiles: the cost of buying what is missing, goods short (of all), seed and fertilizer needed, where the
  rates come from.
- **WORK-109** A good's card shows need, stock (a bar against the need), missing, price, cost and the fields that use
  it, with a button to Storage.
