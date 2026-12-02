# FarmOps specs

What FarmOps must do, as numbered requirements, one file per area. The offline tests (`tests/`) name the IDs they
check; `python ..\.github\ci\spec_coverage.py` from the mod folder lists the requirements no test covers, and the
CI build runs it (`spec-check` in `.github/workflows/build.yml`). The format and the way of working are described in
DTM-Mods/.github `ci/README.md`, section Specs.

**Working this way:** a request or a bug becomes a new or changed requirement first (a new number for new behavior),
then the code and a test that names the ID. Something only the game can show is `[manual]`; something agreed but not
built is `[todo]`. Never reuse a number or delete a requirement: strike it through and say what replaced it.

| File | Prefix | Area |
|------|--------|------|
| [core.md](core.md) | CORE | The window, tables, buttons, themes, languages, HUD, notifications, shared farm data, history, build rules |
| [settings.md](settings.md) | SET | Settings module |
| [home.md](home.md) | HOME | Home: overview, getting started, to do, notifications, activity, statistics, goals, search |
| [map.md](map.md) | MAP | Map: the map panel, layers, field card, pins, areas, objects |
| [calendar.md](calendar.md) | CAL | Calendar: crop calendar, my fields, this month, year, reminders, weather |
| [fields.md](fields.md) | FLD | Fields: field list and card, soil, history, farmlands, analysis, Not farmed |
| [work.md](work.md) | WORK | Field work: work list, schedule, treatment plan, done work, rules, inputs |
| [plan.md](plan.md) | PLAN | Crop plan: 5-year plan, rotation, demand, forecast, suggestions, calendar, why, settings |
| [animals.md](animals.md) | ANIM | Animals |
| [production.md](production.md) | PROD | Production, incl. Analysis |
| [storage.md](storage.md) | STOR | Storage |
| [machines.md](machines.md) | MACH | Machines, incl. repair and repaint |
| [contracts.md](contracts.md) | CON | Contracts |
| [economy.md](economy.md) | ECO | Economy |
| [market.md](market.md) | MKT | Market |
| [advisor.md](advisor.md) | ADV | Advisor: margins, land, loan, price alerts |
| [reports.md](reports.md) | REP | Reports: briefing, year review, farm health, field map, field ranking |
| [multiplayer.md](multiplayer.md) | MP | Multiplayer module |
