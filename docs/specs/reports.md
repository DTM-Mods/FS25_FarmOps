# Reports (REP)
The Reports module sums up the farm: a morning briefing each in-game day, the year in review against the year before,
a farm health score with tips, a map of the fields colored by results and a ranking of the fields by profit. It only
reads; worked-out money and scores are estimates and the tabs say so.

## Briefing
- **REP-001** Briefing shows the briefing of today and of the 7 days before; Extra 2 steps one day back, and after 7
  days back to today. There is none for a day ahead or further back.
- **REP-002** The "yesterday" part comes from the server's logs: the money result (income, costs, investments),
  harvests per crop, animal births and losses, production made and its profit, machine repairs and repaints, and
  machines whose damage crossed the alert limit.
- **REP-003** The "today" part comes from the live readers: the weather, reminders due (4 at most), field jobs (the
  count and the top 3), contracts ending within 24 game hours (3 at most), goods running out (3 at most) and price
  alerts reached (4 at most).
- **REP-004** A day without anything from yesterday shows a "quiet" line; an earlier day this PC did not keep shows
  only its yesterday part and says so.
- **REP-005** The headline joins yesterday's result, the field jobs, reminders, reached price alerts and the weather;
  a day without any of them is a quiet day.
- **REP-006** The weather line tells when rain comes and the spraying and harvest windows of the day.
- **REP-007** At the hour of the setting repBriefingHour (4 to 10 or 12, default 6) the day's briefing goes out once as
  one notification (category briefing) when the setting notifyBriefing is on.
- **REP-008** At that hour the day's "today" part is kept on this PC for 8 days (also with notifyBriefing off) and
  survives a save and load.
- **REP-009** On a multiplayer client the briefing waits 8 seconds for the server's newest log entries before it goes
  out; single player and the server send it at once.
- **REP-010** The tiles show yesterday's result, the harvest, today's field jobs, the weather and the day (when it was
  sent, or "logs only").

## Year review
- **REP-020** Year review compares one in-game year with the year before: money (income, costs, result, best and
  worst month), harvests (8 crops at most, best and worst field by yield), animals (head at start and end, births,
  losses), productions (made, profit), machines (hours, repairs, fleet value) and contracts (paid, earnings).
- **REP-021** Extra 2 picks the year: every year the logs know, newest first; the current year is always there.
- **REP-022** Changes are colored good or bad; for costs, losses and repairs a rise is bad.
- **REP-023** A running year is labeled "so far", and its money card compares it with the year before up to the same
  month.
- **REP-024** "Result by month" charts the monthly result of both years.

## Farm health
- **REP-040** Farm health is a score from 0 to 100 made of five parts weighted fields 30, animals 20, machines 15,
  storage 15, finances 20; a part the farm doesn't have is left out and the others count more.
- **REP-041** Fields: the share of the own field area without an urgent job (lime, fertilizer, weeds, a withered crop,
  a ripe crop in the last month of its harvest window).
- **REP-042** Animals: per building, productivity 50 %, food for 7 days or more 30 %, water for 3 days or more 20 %
  (what a building doesn't tell is left out and the rest counts more); every building counts the same.
- **REP-043** Machines: per machine, damage 70 % (full up to 10 % damage, nothing from 60 %) and fuel 30 % (full from
  20 % fuel); a machine without a motor counts its damage only.
- **REP-044** Storage: 100 minus 25 per good that is out, 20 per good running out within the stock-out setting, 8 per
  good running out within a week, 15 per full silo and 5 per nearly full one.
- **REP-045** Finances: cash buffer 60 % (3 months of running costs = full, at most 25 when the forecast dips below
  zero) and result trend 40 % (the last 3 finished months' operating result, investments left out, against the
  larger of their income and their costs: -20 % = 0, 0 = 50, +20 % = 100).
- **REP-046** Every part lists the reasons for its score.
- **REP-047** Tips say what to do and how many points the total would rise (the part's gain x the part's share); only
  tips worth 1 point or more, 15 at most, most points first; each opens its module.
- **REP-048** The server records every farm's score once a day.
- **REP-049** Extra 2 switches to the trend chart (24 bars at most: the newest daily scores and, while today has no
  score yet, now); a tile shows the change against the newest score from 7 or more days ago.
- **REP-050** Home > Overview shows a Farm health tile ("n / 100") and keeps at most 5 tiles.

## Field map
- **REP-060** Field map colors the own fields on the map by one metric: yield of the last harvest against the base
  yield, profit per ha of the last harvest, or days since the last field work; Extra 2 switches the metric.
- **REP-061** The legend shows the ranges with the number of fields in each: yield under 70 %, 70-90 %, 90-110 %,
  over 110 %; profit loss, then thirds of the best profit; days up to 1 month, 1 to 3, 3 to 6, over 6 months; and no
  data.
- **REP-062** A field picked on the map selects its row; its card outlines the field in the accent color and the
  other fields keep their metric colors.
- **REP-063** The field card shows the last harvest (yield, against base, value, costs and profit per ha), the average
  profit and the last field work.
- **REP-064** The last field work is the newest of this PC's field history, the farm's treatment plan and the server's
  harvest log.
- **REP-065** The tiles show the metric, the average, the best and worst field and the fields with data.

## Field ranking
- **REP-080** Field ranking lists the own fields by average profit per ha over the recorded seasons, best first;
  fields without records come last, dimmed.
- **REP-081** A season's profit per ha = harvest per ha x today's best price (plus by-products) - input costs per ha.
- **REP-082** The input costs are the Advisor's when it has them; otherwise an own estimate: seed for one sowing (none
  for regrowing crops and grass), 2 fertilizer passes, 1 herbicide pass and lime every 3 years at the game's buying
  prices.
- **REP-083** The yield trend is the last harvest's yield against the base minus the average of the harvests before.
- **REP-084** The best crop is the crop with the best average profit on that field.
- **REP-085** The tiles show the best and worst field, the farm average, the seasons recorded and where the costs come
  from.

## With and without the Advisor
- **REP-100** Every Reports tab works with the Advisor module and without it.
- **REP-101** The briefing lists the Advisor's reached price alerts when it has them.
