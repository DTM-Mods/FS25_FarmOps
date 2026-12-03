# Home (HOME)
The first module of the FarmOps window: the farm at a glance, one to-do list over every module, the notification
center, the activity log, the farm's numbers over time, the farm's own goals and one search over everything.

## Module
- **HOME-001** Home has the tabs Overview, Getting started, To do, Notifications, Activity, Statistics, Goals and Search.
- **HOME-002** Home's entry in the side menu shows the number of unread notifications as its badge.

## Overview
- **HOME-010** The balance tile shows the farm's money and, when the Economy module knows today's income and
  expenses, today's net change.
- **HOME-011** The fields tile shows the number of own fields, their area and how many are ready to harvest or to
  prepare.
- **HOME-012** The animals tile shows all animals and the number of animal buildings; the machines tile shows the
  number of machines and how many have a helper working.
- **HOME-013** When Reports has a farm health score, the last tile is Farm health: the score out of 100, the trend
  over 7 days and the number of warnings. Without a score the last tile counts the warnings.
- **HOME-014** The Overview shows at most 5 tiles.
- **HOME-015** Clicking the Farm health tile opens Reports > Health.
- **HOME-016** The list shows the alerts of every module (at most 40), most severe first, with priority, module,
  title and details.
- **HOME-017** An alert's card shows its text and module and has Go there, which opens the alert's module and tab
  at its row.
- **HOME-018** With nothing selected, the side card shows the farm: name, date, year and season, balance, loan,
  fields and area, today's income and expenses, whether Precision Farming is on, and buttons to Field work and the
  Crop plan.

## To do
- **HOME-020** To do lists every alert of every module and the 25 most urgent field jobs from Field work.
- **HOME-021** A field job is left out when an alert already points at the same field job (its Field work row).
- **HOME-022** Field jobs of priority 80 or more count as warnings, the others as info; the list is sorted most
  urgent first.
- **HOME-023** Extra 2 cycles the filter: all, fields, animals, production, storage, machines, contracts, market.
- **HOME-024** The tiles count all items and the items of Fields, Animals, Machines and Production, whatever the
  filter; a count above 0 shows in the warning color.
- **HOME-025** A row's card has Go there, which opens the item's module and tab at its row (field jobs: Field work).

## Notifications
- **HOME-030** Notifications lists every notification with its time, priority, title and New or Read.
- **HOME-031** Opening the tab marks every notification as read, which clears the side menu badge; the rows that
  were unread still say New until the tab is opened again.
- **HOME-032** The tiles show the number of notifications and how many were unread.
- **HOME-033** Extra 2 (Clear) asks first, then empties the list; it is only offered when there are notifications.
- **HOME-034** A notification's card shows its text and has Go there when it points at a module.

## Activity
- **HOME-040** Activity lists the farm's activity log (sowings, harvests and more) with time and text, newest first.
- **HOME-041** An entry's card has Go there when the entry points at a module, and says the log is kept on this PC
  for this savegame.

## Statistics
- **HOME-050** Statistics has three kinds of rows: Farm (balance, loan, fields, area, animals, machines, machine
  value), Game (the game's own farm statistics, only those the game gives) and Server log (one row per other log
  FarmOps keeps on the server).
- **HOME-051** Extra 2 cycles the comparison: over 7 days, over 30 days, since the start.
- **HOME-052** The server records every farm's numbers once per in-game day, also while nobody of that farm is online.
- **HOME-053** A Farm row compares now with the newest daily record on or before the start of the comparison; when
  the records are shorter than that, it compares with the first record and says "since the start".
- **HOME-054** A rise shows as good and a fall as bad; for the loan the other way round. A change under 0.005 shows
  as ±0.
- **HOME-055** Without any daily record a Farm row says there is no log yet, and its card says the history starts
  with the next in-game day.
- **HOME-056** Game rows with a daily history (play time, distance, worked hectares, contracts) compare with the
  records; the others show this session's change when the game gives one.
- **HOME-057** Distances show in km, or in miles when the game is set to miles.
- **HOME-058** A Server log row shows its entries in all and in the comparison window; the money log adds up the
  amounts and the harvest log the liters without by-products. Its card opens the module of a known log.
- **HOME-059** A Farm row's card shows now, the compared value, the change, the days recorded and a chart of the
  last 12 records.
- **HOME-060** The farm's own daily record is not listed as a Server log row.
- **HOME-061** The tiles show balance with its change, field area and fields, animals, machines with their value,
  and play time with the days recorded.

## Goals
- **HOME-070** Goals belong to the farm: every player of the farm sees the same goals, kept by the server.
- **HOME-071** A goal can be: balance, net worth, field area, number of fields, animals, machines, free of debt,
  harvest of a crop (liters) or a good in storage (liters).
- **HOME-072** The first row, New goal, has a card to pick the kind (Next kind), the crop or good for harvest and
  storage goals (Next crop, only with more than one), and Add.
- **HOME-073** Add asks for the target with a suggestion a bit above the value now. Amounts like 1.5m, 250k or
  1,500,000 are accepted; a missing or non-positive number is refused with a message.
- **HOME-074** A free-of-debt goal asks for no target; its progress counts from the loan when it was set.
- **HOME-075** A farm has at most 30 goals; the New goal card shows how many are used.
- **HOME-076** Each goal shows progress from live data (bar), the value now, the target and its state: Reached,
  Open or No data. The list is sorted by state, open goals first.
- **HOME-077** When a goal reaches its target, the day is recorded once for everybody and an alert "goal reached"
  appears for that day and the next.
- **HOME-078** A goal's card shows kind, now, target, progress, what is left, who set it, since when and the day it
  was reached; actions Change target (not for free of debt), Open (the module of the goal's kind) and Delete
  (asks first).
- **HOME-079** Changing a goal's target clears its reached day.
- **HOME-080** The tiles show open goals, reached goals of all, and the open goal closest to its target.

## Search
- **HOME-090** Search asks for a text (Extra 2 or the card's Search button) and finds every name that contains it,
  in any case.
- **HOME-091** It searches fields (name, crop, owner), machines, goods in storage, animal buildings, productions,
  contracts, players online, crops that can be sown, reminders, tasks and goals.
- **HOME-092** Contracts of other farms are not found; available contracts and the farm's own are.
- **HOME-093** At most 200 matches are listed; the tile says when the limit is reached.
- **HOME-094** Each match shows its kind, name and a detail; its card's Open goes to the row in its module (another
  farm's field: Fields > Farmlands).
- **HOME-095** Without a search text the tab explains what it does; without a match it says nothing was found for
  the text.

## Getting started
- **HOME-100** Getting started is the second Home tab, right after Overview.
- **HOME-101** It lists short guides in the order a new farm needs them, numbered, starting with finding your way
  around the window.
- **HOME-102** Each guide shows its topic, where it is (module > tab) and what it is for; its card explains it in a
  few sentences.
- **HOME-103** Open (Enter) on a guide's card goes to the screen the guide is about; every guide's screen exists.
- **HOME-104** The guides cover: the window, settings, fields, setting up the crop plan, suggestions, the 5-year plan,
  the rotation verdict, whether the plan gives enough hectares (Demand), field work, the calendar, money, alerts and
  the HUD, and playing together.
- **HOME-105** Without a selected guide the side card says to go through the guides from the top.
