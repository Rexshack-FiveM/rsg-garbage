# rsg-garbage

> **For FiveM for GTA V Enhanced only.** Not tested on a live server.

A garbage collection job for one to four players. Crews drive a garbage truck along a route, empty containers by hand, clean the dirty ones, and sort the load on a conveyor belt at the depot. The better the sorting, the better the pay.

1. Go to the **garbage depot** in south Los Santos (bin icon on the map), talk to the worker and sign up. This makes garbage collector your working job; switch between jobs with `/jobs`.
2. Working together? Open the **Crew** tab and invite up to three players by their ID. They accept in the panel or with `/garbagejoin`. They need this job too.
3. Pick a **route**. Eight of them unlock by level, from South Los Santos to a round across the whole city, with a housing round at level 3. The truck appears at the depot.
4. The containers are marked on your map, in any order you like. Press **E** at one to take out a bag, a box or a crate of bottles, and **E** at the back of the truck to throw it in. Now and then you find something worth keeping.
5. Some containers are **dirty**: an orange marker shows them once they are empty. Clean one by holding the left mouse button and wiping, for extra XP.
6. Drive the truck back, stop at the marker and press **E** to tip the load.
7. **Sort** it with the depot worker: general waste, paper or metal, with the mouse or the arrow keys. Then everybody is paid.
8. Sell finds in the **Scrap shop** tab, claim **achievements** and see the **leaderboard** of the day, the month and all time. The top three of every day and month win money.

`/garbagequit` leaves the crew, and ends the round when nobody is left.

## Install
1. Requires rsg-core 2.13.0 or newer (it adds the `garbage` job) and oxmysql. rsg-target, rsg-inventory, rsg-fuel, rsg-economy (1.2.8 adds the wage), rsg-reputation (1.2.6 adds the text) and rsg-anticheat are used when they run. Add `ensure rsg-garbage` to server.cfg after rsg-core and rsg-inventory.
2. The tables are created on start; `sql/rsg-garbage.sql` can also be imported by hand. The items players find are added to rsg-inventory on start.
3. If you keep your own rsg-core config, add this to `Config.Jobs`: `garbage = { label = 'Garbage Collector', grades = { [0] = 'Collector' } },`

Settings: `shared/config.lua` and `shared/locations.lua`. The most used ones can be changed in the game with `/garbageadmin` (permission `rsg.admin`). Language: `setr rsg_locale "en"` (en, de, el, es, fr, ja, nl, pl, pt-br, ro).

See DOCS.md for details.

## Discord log
Uses the shared webhook system of rsg-core, channel `garbage`. Set `set rsg_webhook_garbage "https://discord.com/api/webhooks/..."` (or the default `set rsg_webhook`) in server.cfg. Nothing is sent until a webhook is set.
Logged: new collectors (`Config.LogHire`), every paid round (`Config.LogRound`), achievements and leaderboard prizes (`Config.LogClaims`), changed settings (`Config.LogAdmin`) and, off by default, sales at the scrap shop (`Config.LogSales`).

## Reputation
Every finished round gives 3 points, and 1 extra when at least 90% was sorted right. This is honest work, so it raises the Citizen reputation when rsg-reputation is running. Change it with `Config.Reputation`.

## 1.0.2: fixes

- Unused code removed.

## 1.1.0: job centre
With rsg-jobcentre running, signing up sends an application, and finished work counts for the weekly job report. Without it everything works as before. Requires rsg-core 2.16.0.

## Support
- https://buymeacoffee.com/rexshack
- https://rexshack.tebex.store
