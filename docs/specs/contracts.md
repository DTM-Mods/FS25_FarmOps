# Contracts (CON)
The Contracts module shows the game's contracts as the farm sees them: what is on offer and what it pays, which ones
pay best per hour with the farm's own machines, the farm's running and finished contracts, and the contract board.
Accepting a contract uses the game's own start event; admins can change the contracts-per-farm limit.

## Available
- **CON-001** Available lists every contract on offer that no farm has taken: type, field, area, reward, cost of the
  borrowed vehicles, net and time left.
- **CON-002** Net is the reward minus the cost of the borrowed vehicles when the contract offers vehicles, else the
  reward.
- **CON-003** The list starts sorted by net, highest first.
- **CON-004** Extra 2 filters by contract type: all, then each type in turn (by name), then all again.
- **CON-005** The tiles show the number on offer, the best reward, the best net, the farm's running contracts against
  the game's per-farm limit (with "limit reached"), and how many offer borrowed vehicles.
- **CON-006** Time left reads "d h" or "h min", "expired" at 0 and "no deadline" without one; it is red under 1 game
  hour and orange under 6 game hours.
- **CON-007** The card shows reward, reward per ha, borrowing cost, net and number of borrowed vehicles, time left, the
  estimate with the farm's own machines, and the game's own contract details (13 lines at most).
- **CON-008** Accept (own machines) and Accept with borrowed vehicles ask for a Yes naming the contract, place and
  reward (and the borrowing cost), then send the game's own start event.
- **CON-009** Accepting is refused with a message when the player may not manage contracts, the contract is no longer
  free, the farm has reached its limit, or (borrowing) there is no room to spawn the vehicles.
- **CON-010** Show on map opens Map > Crops at the contract's field.

## Best per hour
- **CON-020** Best per hour lists the contracts on offer with the way to do them (own machines, own machines busy or
  too weak, borrowed, no estimate), hours, profit and profit per hour; best per hour first, no estimate last.
- **CON-021** A contract has an estimate only when it is field work the module recognizes (by its work area or type)
  and its field area is known.
- **CON-022** With own machines: profit = reward - fuel cost - helper wage x hours; the hours come from the farm's
  matching machine set.
- **CON-023** With borrowed vehicles: profit = reward - borrowing cost - helper wage x hours; the hours come from the
  widest borrowed machine at the job's usual speed and the field efficiency.
- **CON-024** Profit per hour = profit / hours (at least 0.05 h).
- **CON-025** The own machines are the chosen way when they are free, strong enough and pay at least as much per hour
  as borrowing; otherwise borrowing when the contract offers it.
- **CON-026** Extra 2 switches counting the helper wage on or off (setting conRankHelper, default on); a tile shows the
  wage per hour or "off".
- **CON-027** The card shows the own and the borrowed way side by side and offers the same Accept actions as
  Available.

## Active
- **CON-040** Active lists the farm's running contracts (also those still preparing) with progress, expected money
  (reward minus the borrowing cost when borrowed), time left and own or borrowed machines; soonest deadline first.
- **CON-041** The tiles show running contracts against the per-farm limit, the expected total, the average progress
  and the soonest deadline.
- **CON-042** A running contract with less than 6 game hours left and below 95 % done raises an alert that opens
  Contracts > Active; it is critical under 1 game hour.
- **CON-043** Contract alerts pop up only with the setting notifyContracts on.
- **CON-044** The card opens the contract's field on the map or in Fields > Farmlands.

## Finished
- ~~**CON-060**~~ Retired in 1.3.4.1, replaced by CON-066.
- **CON-066** Finished lists the farm's finished contracts the game still knows plus the ones in this PC's contract log
  (CON-065), last ended first, with result, money earned, end time and source (game or log); a contract is listed
  once.
- **CON-061** Earned is the game's total reward when it knows it, else the reward minus borrowing for a success,
  else 0.
- **CON-062** A contract that disappears while it was running counts as finished with an unknown result.
- **CON-063** The tiles count finished, successful and failed contracts (failed, timed out or canceled) and the money
  earned.
- ~~**CON-064**~~ Retired in 1.3.4.1, replaced by CON-065.
- **CON-065** The log of the farm's finished contracts is kept on this PC with its history (CORE-215), so Finished and
  Profit still list the contracts the game dropped after a restart: the newest 200 finished contracts; when there
  are more, the oldest the game no longer knows are dropped. A logged contract the game still knows, or that comes
  back under another key (same type, field, farm, result and reward), stays one entry.

## Profit
- **CON-080** Profit groups the finished contracts per contract type: count, successes, total earned, average per
  success and share of the total; highest total first.
- **CON-081** Extra 2 switches to a chart of the money of the last 24 finished contracts, oldest left, colored by
  result.
- **CON-082** The type card lists its last contracts with their money and shows them as a chart.
- **CON-083** The chart's amounts are short: whole under 1,000, one decimal and k from 1,000 (1.2k), whole k from
  10,000 (12k), one decimal and M from 1,000,000 (1.2M).

## Board
- **CON-100** The Board lists every contract type the game knows: offered, running (all farms), the farm's own,
  finished (successful / all), earned and its slots (instances / maximum).
- **CON-101** Every player can read the Board; only admins (anyone in single player) get its actions.
- **CON-102** On the server the Board shows the time until the game makes its next contract, "generating", or "board
  full" when the board holds the game's maximum; clients see that it is known on the server only.
- **CON-103** Admins raise or lower the contracts-per-farm limit by one, between 1 and 20, after a Yes.
- **CON-104** The limit is saved with the savegame and applied on every PC, so the game's own screens use it.
- **CON-105** Choosing the game's own value again, or Extra 2 "reset" (shown while a custom limit is set), gives back
  the game's own limit.
- **CON-106** In multiplayer the server refuses limit changes from players who are not admins and limits outside
  0 to 20.
- **CON-107** Admins can ask for a new contract now (not while the board is full); the server then makes the game's
  next contract at once. [manual]
- **CON-108** The Board counts the new contracts this PC saw appear and when the last one came.
- **CON-109** A raised limit lets the farm take more contracts in the game's own contract screen. [manual]
