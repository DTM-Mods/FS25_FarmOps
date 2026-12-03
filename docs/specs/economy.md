# Economy (ECO)
The Economy module shows the farm's money: the balance and a 12-month cash-flow forecast, income and costs per category,
month-by-month history, profitability per farm area, monthly budgets per cost category, loans and what the farm owns.
It reads the game's finance statistics and FarmOps's money log and never changes money itself.

## Overview
- **ECO-001** Overview charts the balance of each recorded day (the last 23, recorded on this PC) and today's balance.
- **ECO-002** The tiles show the balance (with the change since the day started, or today's result), today's income
  and costs against yesterday's, the loan with what the game still lends, and the net worth with the assets.
- **ECO-003** Net worth = balance + assets - every loan (the game's and the Enhanced Loan System's).
- **ECO-004** The summary lists today's income, costs and result, the assets per group, the loan, the net worth and
  the change since the first recorded day.
- **ECO-005** Extra 2 switches between the balance chart and the cash-flow forecast.
- **ECO-006** The game then shows its own Finances page (ECO-007). [manual]
- **ECO-007** "Game finances" (on the Overview summary, an income or cost card and the game loan's card) closes the
  FarmOps window, opens the game's menu and asks it for its Finances page. When the game has no such page the button is
  grayed out, and pressing it anyway says the game's finances page can't be opened from here.

## Cash-flow forecast
- **ECO-020** The forecast charts the balance at the end of each of the next 12 in-game months, after up to 12 recorded
  months worked back from today's balance, and is marked as an estimate.
- **ECO-021** Each own field with a sellable crop adds its expected harvest (liters x today's best price x the game's
  seasonal factor of the harvest month against this month's) in its next harvest month.
- **ECO-022** An empty field adds its planned crop, sown in the crop's next sowing month, when it is harvested within
  the 12 months.
- **ECO-023** Crops that regrow, grass, cover crops and crops nobody buys add no harvest.
- **ECO-024** Every month adds the money log's average income of animals and productions over the last 3 months.
- **ECO-025** Every month subtracts machine upkeep and leasing, building upkeep, production running costs, loan
  interest and the money log's other running costs; contracts and buying or selling machines, land or buildings are
  not counted.
- **ECO-026** In the current month the monthly income and costs count only the part of the month still to come (a
  harvest due this month counts in full).
- **ECO-027** The lowest month is marked; the tiles show the balance in 12 months, the lowest point, the harvest
  income, the monthly costs and the monthly income.

## Income and expenses
- **ECO-040** Income lists every income category of the game's finance statistics for today and the days the game
  keeps (up to 4 back), with total and share; biggest total first.
- **ECO-041** Expenses lists the cost categories the same way.
- **ECO-042** Extra 2 switches days, then months (the last 5 in-game months of the money log), then years (up to 5),
  then days again.
- **ECO-043** Categories without money in the current period are dimmed; in the month and year views categories
  without any money are left out.
- **ECO-044** The card shows the category per period with its share of that period, the total, the average per
  day / month / year, the share of all, and in the month and year views the 4 newest money log entries.
- **ECO-045** A day's income of 0.5 or less, or cost of -0.5 or more (a rounding rest), counts as no money in its
  category.

## History
- **ECO-060** History shows income, costs and result month by month from the money log: a chart of the last 24
  months, or (Extra 2) a table, newest first.
- **ECO-061** The table shows the margin (result / income) and the change against the month before.
- **ECO-062** The tiles show this month so far (with how much of it has passed), the average of the finished months,
  the best and worst finished month and everything recorded.
- **ECO-063** The month card shows the result per farm area; a partly recorded month is marked as partial.

## Profitability
- **ECO-080** Profitability lists income, costs, result, margin and share of costs per farm area (fields, animals,
  productions, contracts, machines, other, investments) from the money log.
- **ECO-081** Extra 2 switches the scope: this month, this year, everything recorded.
- **ECO-082** The operating result and the best and worst area leave investments out; the status line shows the
  investments.
- **ECO-083** The area card shows up to 4 goods sold, the area's categories and a chart of its result in the last 12
  recorded months.

## Budget
- **ECO-100** Budget lists 14 cost categories (fuel, seeds, fertilizer, wages, running costs, leasing, animals,
  production, maintenance, machines, construction, land, interest, other) with limit, spent this in-game month, used
  share, projection, last month and state.
- **ECO-101** Every expense counts for the category of its finance statistic, any other expense for "other";
  repaying the loan is not an expense.
- **ECO-102** The state is "no limit", "ok", "near" (80 % of the limit or more) or "over" (100 % or more).
- **ECO-103** The projection = spent / share of the month passed, shown from 5 % of the month on.
- **ECO-104** Any player of the farm sets a limit per category and in-game month by typing an amount ("12,500",
  "12.5k", "1,2m"); an empty answer removes the limit and a bad amount is refused with a message.
- **ECO-105** Suggest sets a round limit about 10 % above the average of the last 3 months (else of last month).
- **ECO-106** Limits are shared by the farm's players and saved with the savegame; the server accepts only known
  categories and amounts above 0 and below 1e12.
- **ECO-107** A category near or over its limit raises an alert (warning near, critical over) once per month and
  state, which opens Economy > Budget.
- **ECO-108** Budget alerts pop up only with the setting notifyEconomy on.
- **ECO-109** Extra 2 filters all categories or only the ones with a limit.

## Loan
- **ECO-120** Loan lists the game's loan (amount, share of the maximum, interest of the days the game keeps, what it
  still lends) and each Enhanced Loan System loan (rest, rate, months left or paid off).
- **ECO-121** With the Enhanced Loan System running, the game's credit line shows no "available" figure.
- **ECO-122** The tiles show the total loan, the credit left, today's interest, the interest of the kept days and the
  debt share of balance + assets.
- **ECO-123** The loan is shown only: taking or repaying it happens on the game's Finances page, which the game
  loan's card opens (ECO-007). [manual]
- **ECO-124** An Enhanced Loan System loan's card shows what was borrowed, what is still owed (with a bar of the share
  paid back), the rate, the months left and Running or Paid off; for a running loan also a year's interest on what is
  still owed.

## Assets
- **ECO-140** Assets lists what the farm owns: its own machines at their sell price (not leased or contract vehicles,
  not pallets), its farmland at its price, its buildings at their sell value and its stock at the best price.
- **ECO-141** Goods nobody buys add no stock value.
- **ECO-142** Extra 2 filters all, machines, land, buildings, stock.
- **ECO-143** The tiles show the net worth (with balance and loans) and the value and count of each group.
- **ECO-144** The card shows value and share of assets, and per group the bought price and value kept, age, upkeep,
  area and price per ha, or amount, best price and where to sell; its actions open the matching module.
