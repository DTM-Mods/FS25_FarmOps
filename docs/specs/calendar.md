# Calendar (CAL)
The Calendar module shows the farm's year month by month: when each crop can be sown and harvested, what the own
fields do over the year, what this month and the next twelve hold, the farm's shared reminders and the game's weather
forecast. Months run from March to February, as the game counts them.

## Tabs
- **CAL-001** The module has six tabs in this order: Crop calendar, My fields, This month, Year, Reminders, Weather.
- **CAL-002** Every tab opens without an error, and its rows and cards build, in every language the mod speaks.

## Crop calendar
- **CAL-010** The tab lists every crop that can be sown on the map (permanent crops and crops hidden from the map left
  out), one row each, sorted by name.
- **CAL-011** Each row has a 12-month strip: S (green) in sowing months, H in harvest months, S H (blue) in a month
  that is both; an empty month shows the month's initial.
- **CAL-012** The cell of the current month is highlighted in every strip.
- **CAL-013** Sowing months are the game's own; harvest months are worked out from the crop's growth after a sowing
  in each of its sowing months.
- **CAL-014** The letters are this language's (English S and H, German S and E).
- **CAL-015** Each row shows the sowing months as a range and the value per hectare (expected yield x best price),
  "-" when unknown.
- **CAL-016** Tiles: this month and its season, how many crops can be sown now, how many can be harvested now, and
  the legend letters.
- **CAL-017** A crop's card shows sowing and harvest months, growth stages, yield, price per 1000 l, value and seed
  per hectare, whether it regrows, its rotation group and the own fields it grows on, with a "sow now" or "harvest
  now" badge.
- **CAL-018** The crop card's button Plan it opens Crop plan > Plan.

## My fields
- **CAL-020** One row per own farmed field, sorted by number: the crop now, a month strip and the crop planned next;
  "Not farmed" fields are left out.
- ~~**CAL-021**~~ Retired in 1.3.4.1, replaced by CAL-026 (a withered crop still showed its harvest months).
- **CAL-026** The strip shows H in the harvest months of the crop in the ground (none once it is harvested or
  withered, FLD-016) and S in the sowing months of the crop planned next.
- ~~**CAL-022**~~ Retired in 1.3.4.1, replaced by CAL-027 (a harvested field showed next year's plan).
- **CAL-027** Planned next follows FLD-016 (this year's plan for a bare, harvested or withered field, next year's
  while a crop is in the ground), and "not planned" when the plan has none.
- **CAL-023** My fields: the summary (no field selected) explains the strip: S, H, the blue S H cells and the bright
  cell for this month, with this language's letters.
- **CAL-024** My fields: a field's card is the field card of the Fields module and ends with the same legend.
- **CAL-025** The Legend tile shows this language's letters, the same as the cells.

## This month
- **CAL-030** The tab lists the crops that can be sown this month, the crops that can be harvested this month, the
  own fields whose most urgent job is due (Soon or Urgent) and the farm's active contracts.
- **CAL-031** Sorted by kind: due fields first, then sowing, harvest, contracts.
- **CAL-032** A crop that can't be sown next month is marked "last month to sow".
- **CAL-033** Tiles: the month with the days left in it, crops to sow, crops to harvest, fields due.
- **CAL-034** A crop row opens the crop card, a field row the field card, a contract row a card whose button opens
  Contracts > Active.
- **CAL-035** A month with nothing in it says so.

## Year
- **CAL-040** One row per month for the next 12 months, starting with this month (highlighted), each with its in-game
  year.
- **CAL-041** Sowings: the crop planned for that month's year on each own field shows in each of its sowing months,
  grouped by crop with the fields and hectares.
- **CAL-042** Harvests: a field with a growing crop shows once, in the next harvest month of its crop; a field ready
  to harvest (or to top) shows in this month; harvested and withered crops don't show.
- **CAL-043** Planned harvests: a field without a growing crop shows the harvest of the crop planned next, in the
  first harvest month after its next sowing month, if that falls within the 12 months.
- **CAL-044** Contracts: an active contract shows in the month its time runs out, if that is within 12 months.
- **CAL-045** Births: a herd expecting young shows them in the month they come (1 to 11 months ahead).
- **CAL-046** Best month to sell: every good in stock shows in the month of the next 12 with the highest seasonal
  price, with the gain over today's price, or "sell now" when no month is better.
- **CAL-047** Reminders that are not done show in their month.
- **CAL-048** Tiles: this month, fields to sow, fields to harvest, expected births and reminders in the 12 months.
- **CAL-049** A month's card lists its sowings, harvests, planned harvests, sales, contracts, births and reminders
  (up to 13 lines), with buttons to Crop plan, Market, and Reminders or Animals when the month holds those.

## Reminders
- **CAL-050** Reminders belong to the farm and are shared through the server: every player of the farm sees the same
  list.
- **CAL-051** The first row, New reminder, has a card with the date the next reminder gets (starting today), its link,
  the open reminders and the room used (of 60).
- **CAL-052** Next date moves the new reminder's date on by a quarter of a month's days (rounded down, at least one
  day), into the next month after its last day.
- **CAL-053** Extra 2 switches the link: none, the own field the player stands on, then the modules Fields, Field
  work, Crop plan, Animals, Production, Storage, Machines, Contracts, Economy and Market.
- **CAL-054** Add once asks for the text and adds a reminder for the next time the date comes (this year, or next
  year when the day has passed); Add every year adds one that comes back every year.
- **CAL-055** A reminder without text is refused with a warning; a longer text is cut at 120 characters; a farm has
  at most 60 reminders.
- **CAL-056** A reminder is Upcoming before its day, Due on its day, Overdue after it until done, and Done once
  marked; a yearly one is due or overdue until the end of its month, then waits for next year, and is done for one
  year at a time.
- **CAL-057** The list shows date, text, link, when ("in 3 days", "today", "2 days late") and state; overdue first,
  then due, upcoming and done, nearest first.
- **CAL-058** A reminder's card offers Done or Undo, Open <link> when it is linked (a field opens Fields > All fields
  at that field, a module opens the module), A month later when it isn't, and Delete, which asks first.
- **CAL-059** A month later moves a reminder one month on and opens it again.
- **CAL-060** A due or overdue reminder is an alert; it opens Reminders at that reminder.
- **CAL-061** Tiles: open, due, done (with progress) and linked reminders.

## Weather
- **CAL-070** Rows: now, in 3, 6, 9, 12 and 18 hours, then tomorrow and 2 to 6 days ahead.
- **CAL-071** Each row shows the weather, the temperature (low / high for days), the wind in m/s, a work window badge
  and the work that suits.
- **CAL-072** Spraying suits when it is dry, without frost and the wind is no stronger than the setting "Most wind for
  spraying" (3, 4, 5, 6 or 8 m/s, default 5).
- **CAL-073** Harvesting suits when it is dry; field work suits without snow, hail, storm and frost.
- ~~**CAL-074**~~ Retired in 1.3.4.2, replaced by CAL-080 (a dry day with frost, when only harvesting suits, said
  Wait).
- **CAL-075** Rain falling now counts as rain whatever weather type the game reports.
- **CAL-076** Tiles: the weather now with its temperature, the next rain within 24 hours, days that suit spraying and
  days that suit harvesting (of 6), and own fields ready to harvest.
- **CAL-077** Rain within 1 to 6 hours while own fields are ready to harvest is a warning naming up to four of the
  fields; none while it is already wet, none with the setting "Warn of rain at harvest" off (default on).
- **CAL-078** A forecast card's button opens Field work.
- **CAL-079** The weather, temperatures and wind match the game's own forecast and wind. [manual]
- **CAL-080** The window badge says All work (all three suit), No spraying (harvesting and field work), Field work
  only (field work, no harvesting), Harvest only (harvesting, no field work: a dry day with frost; in the warning
  color, like Field work only) or Wait (nothing suits, in the bad color), and "unknown" when the weather is unknown.
