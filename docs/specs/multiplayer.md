# Multiplayer (MP)
Who plays on this savegame and for which farm, the farm's shared task board, who joined and left, what each member
may do on their farm, and for server admins what the server runs. Everything is read on the player's own PC, so it
works on clients of a dedicated server; only the task board is changed, through the server.

## Module
- **MP-001** The Multiplayer module has the tabs Players, Farms, Task board, Activity, Roles and Admin.
- **MP-002** Every tab but the Task board also works for a player without a farm (spectator).
- **MP-003** On a client of a dedicated server the tabs show the same players, farms and positions as on the host.
  [manual]

## Players
- **MP-010** Players lists everybody online: you first, marked as you, then the others by name. The dedicated
  server's own user is not listed.
- **MP-011** Each player shows their farm (in the farm's colour, Spectator without a farm), their role (Admin or
  Farm manager, only in multiplayer), the vehicle they drive or "on foot", and their distance from you.
- **MP-012** In single player the list shows only you and the online count is 1.
- **MP-013** The tiles show players online, players on your farm, admins (only in multiplayer), players driving and
  farms being played.
- **MP-014** A player's card shows farm, role, vehicle and distance; for players of your farm also their open tasks.
  Actions: Show farm, and Show tasks when they have open tasks.

## Farms
- **MP-020** Farms lists every farm except the spectator farm, your farm first, with its colour, players online,
  fields, field area, machines and balance (red when negative).
- **MP-021** Machines count the farm's vehicles and implements, without pallets, big bags and shop previews; their
  value is what they sell for.
- **MP-022** The tiles show the farms, players online, the land all farms own, your share of it and your balance.
- **MP-023** A farm's card shows players online, fields, area, share of the owned land, machines, machine value,
  balance and loan. Actions: Show players, and Fields > Field list for your farm or Fields > Farmlands for others.

## Task board
- **MP-030** The task board belongs to the farm: every player of the farm sees the same tasks, kept by the server
  with the savegame.
- **MP-031** Add task asks for a text; an empty text is refused, and a full board (60 tasks) says so.
- **MP-032** When the player stands on an own field, the board's card also offers Add for that field; the task then
  names the field.
- **MP-033** A new task is open and records who wrote it and the day.
- **MP-034** Each task shows its text, field, who it is assigned to (Nobody, Me or a name), author and state; open
  tasks come first, newest first within each state.
- **MP-035** Extra 2 cycles the filter: open, done, all. It starts with open.
- **MP-036** When there are tasks, the first row is Add a task, whose card is the board with its Add buttons.
- **MP-037** A task's card shows state, field, assignee, author, when it was made (today, yesterday, N days ago)
  and when it is due (in N days, overdue).
- **MP-038** A task's card offers Done (Undo for a done task), Assign to me (Unassign when it is yours) and Delete,
  which asks first.
- **MP-039** On a client a change says it was sent; a refused change says it is not allowed.
- **MP-040** The tiles show open tasks, tasks assigned to me, unassigned open tasks and done tasks of all.

## Activity
- **MP-050** Activity lists who was online when the savegame loaded, who joined, who left and who changed farm, and
  the farm's activity log, newest first.
- **MP-051** The session events are recorded on this PC since it loaded the savegame; players seen in the first
  20 seconds count as already online, not as joined.
- **MP-052** At most 100 session events are kept; a new savegame starts a new list.
- **MP-053** Extra 2 cycles the filter: all, players, farm log.
- **MP-054** The tiles show players online, joined, left, farm log entries and the time the list starts.
- **MP-055** A session event's card shows name and farm, and Show player while that player is online; a farm log
  entry's card opens the module it points at.

## Roles
- **MP-070** Roles lists every member of every farm the game knows, also offline ones with when they were last seen,
  and every player online who is on no farm's list.
- **MP-071** Each member shows their farm, role (Farm manager, Worker, Spectator), how many farm permissions they
  have with the main ones named, and online or last seen; offline members are dimmed.
- **MP-072** Roles only shows: nothing can be changed here.
- **MP-073** Extra 2 switches between your farm and all farms; a player without a farm always sees all farms.
- **MP-074** Your own permissions come from the game when the farm's list has none for you.
- **MP-075** A member's card lists each permission as yes or no (as many as fit, then "N more") and names the
  denied ones, or says they may do everything, or that the permissions are unknown.
- **MP-076** The tiles show your farm's members, managers, members online, your role and your permissions.

## Admin
- **MP-090** Admin is only for server admins (the game's admin login) and in single player; other players see a
  locked notice that says how to get access.
- **MP-091** Admin shows, when the game gives them: players online of the server's slots, server name, mode
  (single player, host, client), game time, time speed, savegame (slot, created, saved), autosave, play time, map,
  mods and DLCs, farms with their fields and area, traffic, game and FarmOps version and the amount of FarmOps's
  shared data.
- **MP-092** Admin only shows: nothing can be changed here, and the server password is never read.
- **MP-093** A row's card explains the value; rows about players, mods and farms open their tab.
- **MP-094** The tiles show players online, time speed, mods with DLCs, and farms.
