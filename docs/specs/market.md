# Market (MKT)
The Market module shows where the farm's goods sell best: prices at every selling point, what the farm's stock is
worth, when and where to sell each good, the price history recorded on this PC and the game's special demands.
Prices are per 1000 l; the trend and history come from the prices this PC recorded.

## Prices
- **MKT-001** Prices lists every good some selling point buys: best price, where, number of selling points, trend over
  6 recorded days, against the base price, and the farm's stock.
- **MKT-002** Selling points are the map's selling stations and the farm's own; productions, animal pens, stations the
  game hides from its prices page and stations of other farms are left out.
- **MKT-003** Extra 2 filters: all, in stock, rising (over +0.5 % in 6 days), falling (under -0.5 %).
- **MKT-004** The tiles show the goods (and selling points), rising, falling, above base price (over 2 %) and the
  special demands running.
- **MKT-005** The card shows up to 4 offers and the lowest, the base price and the difference, the trend, the
  recorded range, the stock value, running demands and the game's seasonal price curve (this month and the best
  month marked).
- **MKT-006** With the Advisor the card has a "Price alert" action that opens Advisor > Price alerts with the good
  picked; the card keeps at most 3 actions.
- **MKT-007** "Set map target" makes the best selling point's map marker the game's map target (GPS flag) and says so;
  pressed again it sets it again (only Selling points toggles). Without a map marker the button is grayed out.

## Deals
- **MKT-020** Deals lists every good the farm holds (1 l or more): amount, best price, value, share of the total value,
  best selling point and its distance from the player.
- **MKT-021** A good nobody buys shows "no buyer", is dimmed and adds no value.
- **MKT-022** The tiles show the stock value, the goods held (and how many have no buyer), the top good, the gain
  against base prices and the value under a running special demand.
- **MKT-023** The card lists up to 9 selling points with value, price and distance, the value at base price and the
  gain of the best over the worst point.

## Sell advisor
- **MKT-040** Sell advisor lists every good the farm holds with amount, best price, where, value now, best month
  ahead, gain from waiting and an advice.
- **MKT-041** The best month is the month of the next 11 with the highest seasonal factor of the game; expected price
  = normal best price x best factor / this month's factor; gain = amount x (expected - best price now).
- **MKT-042** While a special demand runs, the seasonal curve is applied to the normal price (the demand's boost
  taken out).
- **MKT-043** A running special demand for the good gives "sell at the demand", unless waiting for the best month
  pays.
- **MKT-044** A planned special demand starting within 48 game hours with at least +5 % gives "wait for the demand",
  unless waiting for the best month pays.
- **MKT-045** Waiting pays when the best month is at least 5 % above today's best price: "wait".
- **MKT-046** "Peak" when today's best price is the highest recorded (5 or more recorded days, the prices moved at
  least 3 %).
- **MKT-047** No seasonal curve gives "flat"; the best month now or a gain under 2 % gives "sell"; between 2 and 5 %
  gives "hold"; a good nobody buys gives "no buyer".
- **MKT-048** The tiles show the stock value, the goods to sell now, the goods to wait for and their gain, the best
  gain from waiting and the goods without a buyer.

## Selling points
- **MKT-060** Selling points lists every selling point: goods it takes, goods it pays the most for, distance from the
  player and the value of the farm's stock there; nearest first.
- **MKT-061** The card lists up to 12 goods with price and stock value; the farm's own selling points are marked.
- **MKT-062** "Set map target" / "Remove map target" toggles the game's map target on the selling point, and the list
  marks the current target (a flag icon, "<name> · map target" in the accent color).

## Price history
- **MKT-080** Price history charts the best price of one good per recorded day (the last 23, recorded on this PC) and
  today.
- **MKT-081** Extra 2 steps through the goods the farm holds (most valuable first; without stock the best paid goods),
  12 at most; a link from another tab picks its good.
- **MKT-082** The tiles show today's best price, the highest, lowest and average of the recorded days and today, and
  the 6-day trend.

## Comparison
- **MKT-100** Comparison lists up to 30 goods side by side: best price, change over 7 days, change since the first
  record, place in the recorded range, against the average and a 12-cell strip of the history (today last).
- **MKT-101** Extra 2 picks the group: in stock (default), crops, other goods, biggest movers (largest change since
  the first record).
- **MKT-102** The tiles show the goods, the top riser, the top faller, the goods at their recorded peak and the days
  recorded.

## Special demands
- **MKT-120** Special demands lists the game's running and planned special demands: good, selling point, price
  factor, state, start, end and the farm's stock; running ones first.
- **MKT-121** The end of a running demand is its start plus its duration; once that has passed, the duration is taken
  as what is left (an estimate).
- **MKT-122** The tiles show the running demands, the planned ones (with the next start), the best factor and the
  stock value under a running demand.

## Alerts
- **MKT-140** A running special demand for a good the farm holds worth 2,000 or more raises an alert (2 at most, most
  valuable first) that opens Market > Special demands.
- **MKT-141** A held good worth 2,000 or more at its best recorded price (5 or more recorded days, prices moved at
  least 3 %) raises a "peak" alert (2 at most) that opens Market > Deals, unless it already has a demand alert.
- **MKT-142** Market alerts pop up only with the setting notifyMarket on.
