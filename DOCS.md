# rsg-garbage documentation

> **For FiveM for GTA V Enhanced only.**

## Overview
A garbage collection job for crews of one to four. The server draws the containers, counts every load, checks positions, scores the sorting and pays. The client shows the map, the loads and the two mouse games.

## Requirements
rsg-core 2.13.0 or newer (job `garbage`, Discord channel `garbage`), oxmysql. Optional: rsg-target (without it a marker and the E key are used), rsg-inventory (finds and the scrap shop), rsg-fuel, rsg-economy, rsg-anticheat, rsg-reputation.

## A round
| Stage | What happens |
|---|---|
| `collect` | The containers of the round are marked. Each holds `Loads` loads, and several people can work on one |
| `return` | Every container is empty. Dirty ones can still be cleaned. The truck goes back to the depot |
| `sort` | The load is tipped and the truck leaves. Every member who shares in the pay sorts their own `Sort.items` pieces |

- The leader starts the round, and the leader's level decides which routes are open. The whole crew has to be within `StartRange` of the depot and working this job.
- A crew of more than one gets `extra` more containers for every other member. When somebody leaves, up to that many untouched containers are taken off again. When the leader leaves, the next member leads.
- Two crews never get the same container, and the places a leader had lately are skipped until the route has no others.
- A load that is dropped (getting into a vehicle, knocked out, leaving, or `CarryTimeout`) is back in its container.
- A round ends without pay when the truck is gone or wrecked, everybody is knocked out, nothing happens for `IdleSeconds`, or after `RoundTimeout`.
- A round is not kept after a restart.

## Containers
Every place is one the game itself uses (see `shared/locations.lua`). The client looks for the nearest dumpster or bin of the map within `Search` metres of it. When there is none, a container is put there, seen only by the crew.

## Pay
- `pay` per container, times the quality of the sorting: `Sort.low` (0.6) with nothing right, `Sort.high` (1.2) with everything right. The crew gets the average of those who sorted.
- Every member gets the full amount, or an equal part with `CrewShare = true`. A member of a crew has to throw in at least `MinLoads` loads.
- The crew has `Sort.open` seconds to begin sorting, and `Sort.wait` seconds once the first member is done. Whoever did not sort by then is still paid. If nobody sorts, the lowest quality counts.
- rsg-economy's fare multiplier is applied. Ledger reasons: `job:garbage` (rounds, achievements, prizes) and `job:garbage_scrap` (scrap shop). The wage per payday is set in rsg-economy `Config.Payroll.Wages.garbage`.
- With the default settings a perfect round pays $244 alone on the first route and $777 on the last one.

## Levels and XP
`Xp`: 3 per load, 8 per emptied container (for everybody who worked on it), 15 per cleaned container, 2 per piece sorted right, plus `xp` of the route. Level 2 needs `LevelXp` (250), and every further level 250 more than the one before. There is no highest level.

## Finds and the scrap shop
Every load has a `LootChance` of a find, drawn on the server by `chance` (a weight).

| Item | Weight | Price |
|---|---|---|
| `scrap` (from rsg-inventory) | 250 g | $2 |
| `plastic_bottle` | 25 g | $1 |
| `drink_can` | 15 g | $1 |
| `glass_bottle` | 350 g | $2 |
| `copper_wire` | 200 g | $8 |
| `broken_phone` | 180 g | $18 |
| `old_electronics` | 600 g | $22 |
| `car_battery` | 14 kg | $40 |
| `old_watch` | 80 g | $75 |
| `silver_chain` | 30 g | $95 |
| `lost_ring` | 6 g | $220 |

Missing items are added to rsg-inventory on start; items that exist are never changed. They show a category icon until you put a `<item>.webp` in `rsg-inventory/html/images`.

## Achievements and leaderboards
- 18 achievements (`Config.Achievements`), each paid into the bank once when it is claimed. A new one needs an `ach_<id>` text in every locale.
- Leaderboards count XP and round earnings of today, this calendar month and all time, and are refreshed every 30 seconds at most.
- `Config.Prizes` go to the three with the most XP of every finished day and month, from `minXp`. Winners are picked at midnight (server time) or on the next start, and paid when they are online.

## Admin panel
`/garbageadmin` (permission `Config.Ace`) changes hiring, prizes, shared pay, crew size, XP rate, find chance, dirty containers, sorting time, and for every route whether it is open, its level, containers and pay. Changes are saved in the database, win over the config file and need no restart. A value set back to the one in the config is removed from the database.

## Configuration
`shared/config.lua` explains every option next to it. The main groups:
| Option | Purpose |
|---|---|
| `Job`, `Grade`, `Ace` | Job name in rsg-core, grade for new collectors, permission for the admin panel |
| `Distance`, `UseTarget`, `Npc`, `Blip`, `AdminCommand`, `JoinCommand`, `QuitCommand` | The depot worker, map icon and commands |
| `Truck` | Model, plate letters and fuel. The model needs 4 seats for a full crew |
| `Routes`, `Loads`, `MinLoads`, `Search`, `TruckRange`, `Containers`, `Placed`, `PlacedHome`, `Kinds` | The routes and collecting |
| `Clean`, `Sort`, `Xp`, `LevelXp`, `PayTo` | Cleaning, sorting, XP and the account |
| `Finds`, `Achievements`, `Prizes`, `BoardRows`, `KeepDays` | See above |
| `Reputation` | Reputation points: `round` (3), `sorted` (1) |
| `DropRadius`, `InviteSeconds`, `StartCooldown`, `StartRange`, `CarryTimeout`, `RoundTimeout`, `IdleSeconds`, `MaxSpeed` | Timers and limits |
| `PanelPosition` | `right`, `left`, `top-left` or `top` |

`shared/locations.lua` holds `Config.Depot` and `Config.Places`. A new route needs a list there and a `route_<id>` text in every locale.

## Commands
`/garbagejoin` accepts the last invitation, `/garbagequit` leaves the crew, `/garbageadmin` opens the settings.

## Exports
Client: `IsOnRound()`. Server: `IsOnRound(src)`, `GetCollectors()` (server ids of everyone on a round), `GetLevel(src)`, `GetStats(src)`.

## Database
`rsg_garbage_players` (XP, earnings, statistics, claimed achievements), `rsg_garbage_days` (scores per day), `rsg_garbage_prizes` (winners and whether they were paid), `rsg_garbage_settings` (changed settings). Progress is saved every minute and on logout. A deleted character is removed.

## Security
Position, job, crew and stage are checked on the server for every step. The client sends no positions or amounts, only which container it means and its answers at the belt. A load, a round, an achievement and a prize are closed before they are paid. Getting from one container to another faster than `MaxSpeed` and sorting faster than a person can are refused and reported to rsg-anticheat (`garbage_speed`, `garbage_sort`). The server cannot see what was wiped or the bins of the map, so it checks the time and the place instead; cleaning gives XP only.

## Notes
- Check in game: the parking spaces and the tipping marker at the depot, the place behind the truck where loads are thrown in, how boxes and bottles sit in the hands, and containers put down where the map has none.
- Languages: en, de, el, es, fr, ja, nl, pl, pt-br, ro.

## Discord log
Uses the shared webhook system of rsg-core, channel `garbage`. Set `set rsg_webhook_garbage "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Events: `hire`, `round`, `achievement`, `prize`, `sale`, `setting` (`Config.LogHire`, `LogRound`, `LogClaims`, `LogClaims`, `LogSales`, `LogAdmin`). Use `/webhooktest garbage` to check it.

## 1.0.2: fixes

- Unused code removed.

## 1.1.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## Support
https://buymeacoffee.com/rexshack · https://rexshack.tebex.store
