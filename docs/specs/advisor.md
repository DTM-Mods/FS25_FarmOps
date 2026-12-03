# Advisor (ADV)
The Advisor module gives money advice: the margin per hectare of every crop the farm can grow, farmland for sale
ranked by payback, what to do with the loan, and price alerts shared by the farm. Every figure is an estimate and the
cards say how it is made.

## Overview
- **ADV-001** Overview lists the three crops with the best margin per ha, the best farmland deal, the loan advice and
  every price alert at its target; each row opens its tab.
- **ADV-002** Without land that pays back, or without a reached price alert, a dimmed row says so.
- **ADV-003** A row's card is the card of its tab with "Open <tab>" as the first action (3 actions at most).

## Crop margins
- **ADV-010** Crop margins lists every crop the farm can sow (no cover crop, only crops with a yield): yield, price,
  revenue, costs, margin per ha, margin per hour of work and hours per ha; best margin first.
- **ADV-011** Revenue per ha = expected yield x price.
- **ADV-012** The expected yield is the farm's own recorded average (the server's harvest log against the base yield,
  area weighted) x the crop's base yield.
- **ADV-013** A crop without recorded harvests uses its base yield.
- **ADV-014** Costs per ha = seed + fertilizer + lime + herbicide + fuel + helper wage.
- **ADV-015** Margin per ha = revenue - costs.
- **ADV-016** Regrowing crops have no seed costs.
- **ADV-017** Lime counts only for crops that use up lime, spread over the harvests one liming lasts; herbicide is one
  pass when weeds are on; fertilizer follows the player's passes.
- **ADV-018** Fuel = work hours (the farm's best machine set per job, else a default ha per hour) x liters per hour
  (the fixed setting advFuelPerHour when set, else the machine set's own, else 20) x the diesel price.
- **ADV-019** The helper wage is not counted by default; the setting advCountWage adds hours x the helper wage.
- **ADV-020** The price basis is the best price now (default, setting advPriceBasis), the average of the prices
  recorded on this PC, or the best month ahead by the game's seasonal factors.
- **ADV-021** A crop without recorded prices falls back to the best price now, and the card says so.
- **ADV-022** Extra 2 switches the price basis: best now, average, best month.
- **ADV-023** Crops the farm leaves out of suggestions are dimmed and never count as best crops.
- **ADV-024** The card marks the margin as an estimate and shows how each cost is made.
- **ADV-025** The Crop plan and Reports get the same margin and costs as this tab; an unknown crop gives none.

## Land deals
- **ADV-030** Land deals lists every farmland for sale (no owner, a price, shown on the game's farmland screen): area,
  field area, price, price per ha, margin per year, payback and distance to the nearest own field.
- **ADV-031** Margin per year = (best crop's revenue x Precision Farming yield potential (1 without it) - its costs)
  x field area; payback = price / margin per year.
- **ADV-032** Land is ranked by payback, shortest first.
- **ADV-033** Land without a field, or without a positive margin, has no payback and comes last.
- **ADV-034** With Precision Farming running a column shows the land's yield potential.
- **ADV-035** Buy opens Fields > Farmlands with the land's field selected (the existing buy flow).
- **ADV-036** Land without a field can't be bought from here.
- **ADV-037** Other modules get the best deal (the first land with a payback).

## Loan
- **ADV-040** Loan shows the loan (the game's and the Enhanced Loan System's), the yearly rate, interest per day,
  month and year, credit left, balance, the forecast's lowest balance, the safety buffer, what to repay or the
  shortfall, the return of the best land deal and crop, and the advice.
- **ADV-041** The rate is the Enhanced Loan System's (weighted by rest) when its loans run; else the interest the game
  charged in the last whole days / loan x days per in-game year (12 x days per month); else an assumed 5 %, marked so.
- **ADV-042** Interest per year = rate x loan; per month = per year / 12; per day = per year / days per year.
- **ADV-043** The buffer is the setting advLoanSafety (0, 0.5, 1, 2 or 3 months, default 1) x the forecast's monthly
  running costs.
- **ADV-044** Repay what keeps the forecast's lowest balance above the buffer, at most the loan, rounded down to steps
  of 5,000.
- **ADV-045** When the lowest balance falls below the buffer: borrow the shortfall rounded up to 5,000, at most what
  the game still lends.
- **ADV-046** When the game lends no more and the buffer is not kept, the advice is "money gets tight".
- **ADV-047** The advice is borrow, tight, repay, keep (a loan and nothing to change) or none (no loan).
- **ADV-048** Borrowing pays when the best return (the best land deal per year or the best crop's margin on its costs)
  beats the rate.
- **ADV-049** Each row's card explains that figure; the balance, lowest balance and buffer rows chart the forecast.
- **ADV-050** The card's first button, "Game finances", opens the game's Finances page as in Economy (ECO-007), where
  the loan is taken or repaid; the other two open Economy > Loan and Advisor > Land deals.

## Price alerts
- **ADV-060** Price alerts lists the farm's alerts: good, direction, target per 1000 l, best price now, where, gap,
  state (reached, % to go, no buyer) and when it last fired; reached ones first.
- **ADV-061** An alert is reached when the best price is at or above the target ("above") or at or below it
  ("below").
- **ADV-062** Add alert opens a list of every good someone buys; Add above / Add below ask for the target (default
  10 % above / below today's price), add it and go back to the alerts.
- **ADV-063** The card changes the target, flips the direction or deletes the alert (after a Yes).
- **ADV-064** A changed target or direction may fire again the same day.
- **ADV-065** A target is typed as an amount ("480", "12,500", "1.2k"); 0, less or 1,000,000 and more is refused with
  a message.
- **ADV-066** Alerts are shared by the farm's players and saved with the savegame, 40 per farm at most.
- **ADV-067** The server refuses an alert for an unknown good, a target outside 0 to 1,000,000, a direction that is not
  yes or no, or a malformed name.
- **ADV-068** The server (in single player the game) checks every farm's alerts every 10 seconds and notes the day and
  price of a reached alert, once per alert and in-game day.
- **ADV-069** A reached alert is an alert of the category priceAlerts with a key per day, so it pops up at most once a
  day per alert.
- **ADV-070** The setting notifyPriceAlerts (default on) switches the price alert pop-ups.

## Other modules and settings
- **ADV-080** Crop plan suggestions rank crops by the Advisor's margin per ha, and the reason names the margin.
- **ADV-081** Settings > Modules has the Advisor's settings: price basis, count the helper wage, fuel per hour, loan
  safety buffer, price alert pop-ups.
- **ADV-082** Every Advisor tab shows rows on a farm with data.
