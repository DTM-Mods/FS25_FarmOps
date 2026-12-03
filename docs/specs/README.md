# FarmOps specs

What FarmOps must do, as numbered requirements, one file per area. The offline tests (`tests/`) name the IDs they
check; `python ..\.github\ci\spec_coverage.py` from the mod folder lists the requirements no test covers, and the
CI build runs it (`spec-check` in `.github/workflows/build.yml`). The format and the way of working are described in
DTM-Mods/.github `ci/README.md`, section Specs.

**Working this way:** a request or a bug becomes a new or changed requirement first (a new number for new behavior),
then the code and a test that names the ID. Something only the game can show is `[manual]`; something agreed but not
built is `[todo]`. Never reuse a number or delete a requirement: strike it through and say what replaced it.

| File | Area | IDs |
|------|------|-----|
| [core.md](core.md) | The window, tables, buttons, themes, languages, HUD, notifications, shared farm data, history, build rules | `CORE-` |
| [settings.md](settings.md) | Settings module | `SET-` |
| [home.md](home.md) | Home: overview, getting started, to do, notifications, activity, statistics, goals, search | `HOME-` |
| [map.md](map.md) | Map: the map panel, layers, field card, pins, areas, objects | `MAP-` |
| [calendar.md](calendar.md) | Calendar: crop calendar, my fields, this month, year, reminders, weather | `CAL-` |
| [fields.md](fields.md) | Fields: field list and card, soil, history, farmlands, analysis, Not farmed | `FLD-` |
| [work.md](work.md) | Field work: work list, schedule, treatment plan, done work, rules, inputs | `WORK-` |
| [plan.md](plan.md) | Crop plan: 5-year plan, rotation, demand, forecast, suggestions, calendar, why, settings | `PLAN-` |
| [animals.md](animals.md) | Animals | `ANIM-` |
| [production.md](production.md) | Production, incl. Analysis | `PROD-` |
| [storage.md](storage.md) | Storage | `STOR-` |
| [machines.md](machines.md) | Machines, incl. repair and repaint | `MACH-` |
| [contracts.md](contracts.md) | Contracts | `CON-` |
| [economy.md](economy.md) | Economy | `ECO-` |
| [market.md](market.md) | Market | `MKT-` |
| [advisor.md](advisor.md) | Advisor: margins, land, loan, price alerts | `ADV-` |
| [reports.md](reports.md) | Reports: briefing, year review, farm health, field map, field ranking | `REP-` |
| [multiplayer.md](multiplayer.md) | Multiplayer module | `MP-` |

Tags at the end of a requirement: `[manual]` only checkable in the game (no test needed), `[todo]` planned, not built.

Written in American English, like everything the player reads (color, center, plow; cover crop, not `catch crop`):
the spec check reports British spellings and terms.
