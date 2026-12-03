# Machines (MACH)
The Machines module shows the farm's own machines: the fleet, what is free for work, where everything is, what needs
attention, repairs and repaints, the running AI helpers, the server's fleet log and the costs. Repairs, repaints and
stopping a helper go through the game's own events and only after the player said Yes.

## Module
- **MACH-001** Every tab of the module opens without an error and has its title, also when FarmOps runs in another
  language.
- **MACH-002** The module has the tabs Fleet, Availability, Location, Attention, Service, Helpers, History and Costs, in
  this order.
- **MACH-003** Only the farm's own machines are listed: no pallets, no big bags, no vehicles borrowed for a contract,
  no shop previews.
- **MACH-004** Damage, wear and dirt are red from 60 %, orange from 30 %, else green; fuel the other way round.
- **MACH-005** A machine's status is Helper working, In use, On <the machine it hangs on>, Leased or Parked.

## Fleet
- **MACH-010** Fleet has one row per machine: name, category, damage, fuel, operating hours, value ("Leased" for leased
  machines) and status; sorted by category.
- **MACH-011** The tiles show machines (vehicles and implements), the fleet value, machines working, machines that
  need attention and the daily costs.
- **MACH-012** Extra 2 cycles the filter All / Vehicles / Implements / Working / Leased.
- **MACH-013** The card shows status (and who drives it), category, damage, wear, dirt, fuel, hours, age, value and
  upkeep or leasing, repair and repaint prices and where it could be serviced, what it hangs on or carries, and what it
  needs; buttons Repair, Show on map, Get in.

## Availability
- **MACH-020** A machine is Helper (an AI helper drives it or the machine it hangs on), else Driven (someone drives it
  or the machine it hangs on), else Too damaged (60 % or more), else Hitched (hangs on another machine), else Free.
- **MACH-021** Each row shows role, availability, what it is doing (helper and job, who drives it, what it hangs on),
  place and fuel.
- **MACH-022** The tiles show free tractors (and the strongest one's hp), free implements, machines working, machines
  too damaged and all machines.
- **MACH-023** Extra 2 switches to Work: per kind of field work the farm's best machine set (implement + a free tractor
  strong enough), its rate in ha/h, and the area and hours of the field jobs waiting for it.
- **MACH-024** Sets are ordered ready first, then tractor too weak, damaged, in use, missing a machine; within that the
  fastest first.
- **MACH-025** A set's state is Ready, In use, Tractor too weak, Damaged, No machine, No tractor or No combine.
- **MACH-026** The rate in ha/h is working width (m) x working speed (km/h) x the setting "machJobEfficiency" (60 to
  90 %, default 80 %) / 10.
- **MACH-027** A tile shows how many kinds of waiting work the farm has a machine set for.
- **MACH-028** The card shows width and speed, power or the power needed, fuel per hour (measured by the server's fleet
  log when there is enough, else estimated), damage and fuel; buttons Get in, Show on map, Map target.
- **MACH-029** A kind of work's card (Work view) shows the best set, its state, its working width, speed and rate and
  the power it needs against the tractor's; then the waiting fields with their area and hours, and every set the farm
  has with its state (at most 13 lines). It offers Field work, and Get in and Show on map for the best set's machine
  when the farm has a set.

## Location
- **MACH-040** A machine's place is Field N (standing on field ground), At <workshop>, At <own building within 60 m>,
  Next to field N, Farmland N or Open country; an implement is where its tractor is.
- **MACH-041** Each row shows the distance and compass direction from the player and marks the machine that is the map
  target; the nearest first.
- **MACH-042** Extra 2 cycles the filter All / Vehicles / On a field / Away from the yard.
- **MACH-043** The tiles show machines on a field, at the yard, away, the nearest one and the current map target.
- **MACH-044** Map target sets the machine's map marker (an implement without one: its tractor's) as the game's map
  target; pressed again it removes it.
- **MACH-045** Get in closes the window and puts the player in the machine (or the tractor it hangs on); a machine
  someone else drives is refused with a message.
- **MACH-046** Show on map opens Map > Machines at the machine.

## Attention
- **MACH-060** Attention lists machines with damage over 30 %, fuel under 15 % (vehicles with a tank) or dirt over 70 %,
  with the reasons; the worst first.
- **MACH-061** The tiles show machines that need something, damaged ones, low on fuel, dirty ones and the repair cost of
  the damaged ones.

## Service
- **MACH-070** Service lists every machine that can take damage or wear: damage, wear, where it could be serviced, the
  repair and repaint price and their total; the most expensive first.
- **MACH-071** A machine can only be repaired or repainted while it (or the machine it hangs on) stands at a workshop
  or the dealer, unless Settings > Data > Repair from anywhere is on.
- **MACH-072** A machine counts as at a workshop when the workshop's own area lists it, or within 25 m of the
  workshop's trigger.
- **MACH-073** The service column says At workshop, Anywhere (setting on) or Not at a workshop; away from a workshop the
  Repair and Repaint buttons are disabled, the card says repairs work at a workshop or the dealer, and a repair asked
  for anyway says to bring the machine there.
- **MACH-074** Repair and Repaint refuse when there is nothing to do or the farm cannot pay; else they ask Yes / No with
  the machine and the price, then send the game's own event.
- ~~**MACH-075**~~ Retired in 1.3.4.1, replaced by MACH-078 (the button's total counted machines away from a workshop).
- **MACH-078** Extra 2 "Repair all (total)" repairs the damaged machines that may be serviced now (MACH-071), after
  one Yes / No with their number and total price; the button's total is exactly that price (machines away from a
  workshop are left out), and without such a machine there is no button. Should none be serviceable any more when
  it is pressed, it says how many are away from a workshop.
- **MACH-076** A repair or repaint sent from the window is done and charged by the server, as at the workshop. [manual]
- **MACH-077** The tiles show the repair total (and machines over 10 % damage), the repaint total, both together and the
  farm's balance (red when it is below the repair total).

## Helpers
- **MACH-090** Helpers lists the farm's running AI helpers: helper, machine, job, field (and contract), since when and
  fuel.
- **MACH-091** "Since" is when the server's fleet log saw the job start, else when this PC first saw it.
- **MACH-092** The tiles show the farm's helpers, all helpers on the server, whether the helper limit is reached and the
  lowest fuel (with how many are low).
- **MACH-093** Stop helper needs the farm right "hire assistant" and a Yes / No, then stops the job like the helper
  button in the vehicle.
- **MACH-094** A stopped helper leaves the machine where it is, for every player. [manual]

## History
- **MACH-100** History reads the server's fleet log: per machine hours this month, logged hours, share of days used,
  repairs (count and cost), value and its change since first seen.
- **MACH-101** Sold or gone machines stay in the list, dimmed, with what they were sold for.
- **MACH-102** The tiles show fleet hours this month (and last month), helper hours, the average use, repairs of the
  last 12 months and the fleet value change.
- **MACH-103** Extra 2 cycles the table, a chart of hours per month (helper hours as the second bar) and a chart of the
  fleet value per month, over 24 months.
- **MACH-104** A machine's card shows first seen, hours, this and last month, days used, fuel, helper jobs, repairs,
  repaints, value then and now, the loss per month, when it was bought or sold, its newest events and a chart of hours
  per month; a machine not logged yet says so.

## Costs
- **MACH-120** Costs has one row per machine: cost per day (upkeep, or leasing for leased machines), lease per hour,
  value, age and hours; the most expensive first.
- **MACH-121** Extra 2 switches to totals per category: machines, value, upkeep, leasing and their share of the daily
  costs.
- **MACH-122** The tiles show the daily costs (and per month), upkeep, leasing (and leased machines), the fleet value and
  the average age (and all hours).
- **MACH-123** A category's card (totals per category) shows the category's daily costs first, then its machines by
  daily cost, the most expensive first (leased ones in the accent color), at most 13 lines, and notes the category's
  value.

## Alerts
- **MACH-130** A machine with damage over 60 % raises a warning with its repair price; it opens Service at the machine.
- **MACH-131** A vehicle with fuel under 10 % raises a warning; it opens Attention at the machine.
- **MACH-132** A leased vehicle not used for a whole in-game month raises a note (no pop-up) that leasing still costs
  money every day; it opens History.
- **MACH-133** Settings > Notifications > Machines switches these pop-ups off; the alerts still show in the window.

## Shared data
- **MACH-140** The fleet list is offered to the other modules with each machine's key "v" + the game's unique id, the
  same key the Map uses.

## Fleet log (server)
- **MACH-150** The server (or the single player) looks at every farm's own machines every 5 seconds. A machine that
  came is logged in the farm's fleet events as bought ("lease" when leased) with its price; one that left as sold
  ("return" when leased) with its value. The fleet events keep the newest 2,000 per farm.
- **MACH-151** Machines found in the first 60 seconds after loading, or already in the daily log, are the
  savegame's, not bought ones; a machine that leaves and comes back with the same configuration and operating hours
  (a vehicle reset) is neither sold nor bought.
- **MACH-152** The fuel a machine uses is the drop of its tank between two looks; refueling counts nothing, and
  neither does a drop of half the tank or more.
- **MACH-153** Once per in-game day the server writes a daily entry per machine (hours, damage, value, the fuel used
  since its last entry, leased) when its hours changed by 0.01 or more, its damage by 0.5 % or more, its value by more
  than 1 % or it used 0.5 l or more of fuel, else once a month; the daily log keeps the newest 8,000 per farm.
