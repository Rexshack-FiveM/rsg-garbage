Config = {}

Config.Job = 'garbage'       -- job name in rsg-core Config.Jobs
Config.Grade = 0             -- grade a new collector gets
Config.Ace = 'rsg.admin'     -- who may use the admin panel

Config.Distance = 3.0        -- metres from the depot worker to open the panel or sort
Config.UseTarget = true      -- rsg-target on the depot worker; without it a marker and the E key are used
Config.Npc = { Model = 's_m_y_garbage', Scenario = 'WORLD_HUMAN_CLIPBOARD', Range = 40.0 } -- false for an invisible spot
Config.Blip = { sprite = 318, colour = 25, scale = 0.8 } -- depot blip (false for none)
Config.AdminCommand = 'garbageadmin' -- opens the admin panel (false for none)
Config.JoinCommand = 'garbagejoin'   -- accepts the last crew invitation (false for none)
Config.QuitCommand = 'garbagequit'   -- leaves the crew and its round, anywhere (false for none)

Config.Truck = { model = 'trash', plate = 'BINS', fuel = 100 } -- plate: up to 4 letters, a number is added. The model must have 4 seats for a full crew

---------------------------------------------------------------- settings staff can change in the game
-- These are the starting values. What staff change in the admin panel is kept in the database and wins over this file.
Config.OpenHiring = true     -- anyone may sign up at the depot; false: only staff or a boss can give the job
Config.CrewMax = 4           -- players in one crew (1 to 4)
Config.CrewShare = false     -- false: every member gets the full pay. true: the pay is divided
Config.XpRate = 100          -- percent
Config.LootChance = 18       -- percent, for every load thrown in
Config.DirtyChance = 35      -- percent of containers that can be cleaned
Config.SortSeconds = 45      -- time at the conveyor belt
Config.PrizesOn = true       -- pay the top three of every day and month

-- The routes, in the order of the panel. level: what the crew leader needs. stops: containers for one player. extra: more for every other member.
-- pay: dollars for each container before sorting. xp: for finishing the round. near: the containers of one round lie close together.
-- The places are in shared/locations.lua. A new route needs a route_<id> text in every locale.
Config.Routes = {
    { id = 'south',   level = 1,  stops = 6,  extra = 2, pay = 34, xp = 60,  near = true },
    { id = 'mirror',  level = 2,  stops = 7,  extra = 2, pay = 36, xp = 80,  near = true },
    { id = 'housing', level = 3,  stops = 8,  extra = 2, pay = 36, xp = 95,  near = true },
    { id = 'beach',   level = 5,  stops = 8,  extra = 2, pay = 39, xp = 110, near = true },
    { id = 'centre',  level = 7,  stops = 9,  extra = 3, pay = 41, xp = 135, near = true },
    { id = 'hills',   level = 10, stops = 9,  extra = 3, pay = 46, xp = 160, near = true },
    { id = 'desert',  level = 13, stops = 9,  extra = 3, pay = 58, xp = 200, near = true },
    { id = 'city',    level = 17, stops = 12, extra = 3, pay = 54, xp = 260 },
}

---------------------------------------------------------------- collecting
Config.Loads = { 2, 4 }        -- loads in one container (min, max)
Config.MinLoads = 3            -- loads a crew member has to throw in to be paid (never for a player alone)
Config.Search = 22.0           -- metres around a place in which a dumpster or bin of the map is used
Config.TruckRange = 90.0       -- the truck has to be this close to the container
Config.Containers = {          -- models of the map that count as a container
    'prop_dumpster_01a', 'prop_dumpster_02a', 'prop_dumpster_02b', 'prop_dumpster_3a', 'prop_dumpster_4a', 'prop_dumpster_4b',
    'prop_bin_07a', 'prop_bin_07b', 'prop_bin_07c', 'prop_bin_07d', 'prop_bin_08a', 'prop_bin_14a', 'prop_bin_14b', 'prop_cs_bin_02', 'prop_cs_bin_03',
}
Config.Placed = 'prop_dumpster_02a' -- put there when the map has none
Config.PlacedHome = 'prop_bin_14a'  -- the same for the housing round
-- What a load looks like. chance is a weight. carry: 'bag' or 'box'.
Config.Kinds = {
    { prop = 'p_binbag_01_s',     carry = 'bag', chance = 65 },
    { prop = 'prop_beer_box_01',  carry = 'box', chance = 15 }, -- bottles
    { prop = 'prop_cs_cardbox_01', carry = 'box', chance = 20 },
}

Config.Clean = { seconds = 15 } -- time to wipe a dirty container

---------------------------------------------------------------- the conveyor belt
-- The pay of the round is multiplied by something between low (nothing right) and high (everything right).
Config.Sort = {
    items = 16,       -- pieces on the belt for each player
    low = 0.6,
    high = 1.2,
    open = 300,       -- seconds the crew has to begin sorting
    wait = 90,        -- seconds the others have once the first member is done
}

Config.PayTo = 'cash'  -- 'cash' or 'bank'
Config.Xp = { load = 3, container = 8, clean = 15, sort = 2 } -- sort: for every piece in the right bin
Config.LevelXp = 250   -- level 2 needs this, and every further level this much more than the one before (250, 500, 750, ...)

---------------------------------------------------------------- finds
-- chance is a weight. price is what the scrap shop pays for one. Items that do not exist yet are added to rsg-inventory on start;
-- weights are in grams. Change an existing item in the rsg-admin item editor.
Config.Finds = {
    { item = 'scrap',          chance = 20, price = 2 }, -- comes with rsg-inventory
    { item = 'plastic_bottle', chance = 20, price = 1,   def = { label = 'Plastic bottle', weight = 25, stack = 50, category = 'material', description = 'Empty. The scrap shop pays a little for it.' } },
    { item = 'drink_can',      chance = 18, price = 1,   def = { label = 'Drinks can', weight = 15, stack = 50, category = 'material', description = 'Crushed aluminium.' } },
    { item = 'glass_bottle',   chance = 12, price = 2,   def = { label = 'Glass bottle', weight = 350, stack = 20, category = 'material', description = 'Empty, but in one piece.' } },
    { item = 'copper_wire',    chance = 10, price = 8,   def = { label = 'Copper wire', weight = 200, stack = 30, category = 'material', description = 'A small roll of old wire.' } },
    { item = 'broken_phone',   chance = 7,  price = 18,  def = { label = 'Broken phone', weight = 180, stack = 10, category = 'misc', description = 'The screen is gone.' } },
    { item = 'old_electronics', chance = 6, price = 22,  def = { label = 'Old electronics', weight = 600, stack = 10, category = 'misc', description = 'Circuit boards and cables.' } },
    { item = 'car_battery',    chance = 3,  price = 40,  def = { label = 'Car battery', weight = 14000, stack = 1, category = 'misc', description = 'Heavy, and full of lead.' } },
    { item = 'old_watch',      chance = 2,  price = 75,  rare = true, def = { label = 'Old watch', weight = 80, stack = 10, category = 'valuable', description = 'Still ticking.' } },
    { item = 'silver_chain',   chance = 1.5, price = 95, rare = true, def = { label = 'Silver chain', weight = 30, stack = 10, category = 'valuable', description = 'Somebody misses this.' } },
    { item = 'lost_ring',      chance = 0.5, price = 220, rare = true, def = { label = 'Lost ring', weight = 6, stack = 10, category = 'valuable', description = 'Gold, with an engraving.' } },
}

---------------------------------------------------------------- achievements
-- stat: rounds, crew (rounds with others), loads, containers, cleaned, finds, rare, sold, sorted, perfect, earned or level.
-- A new one needs an ach_<id> text in every locale.
Config.Achievements = {
    { id = 'first_round', stat = 'rounds',     goal = 1,      money = 50,   xp = 25 },
    { id = 'regular',     stat = 'rounds',     goal = 25,     money = 400,  xp = 200 },
    { id = 'veteran',     stat = 'rounds',     goal = 100,    money = 1500, xp = 750 },
    { id = 'teamwork',    stat = 'crew',       goal = 10,     money = 250,  xp = 150 },
    { id = 'warm_up',     stat = 'containers', goal = 25,     money = 75,   xp = 50 },
    { id = 'clean_street', stat = 'containers', goal = 250,   money = 500,  xp = 250 },
    { id = 'clean_city',  stat = 'containers', goal = 1000,   money = 1800, xp = 900 },
    { id = 'strong_arms', stat = 'loads',      goal = 1000,   money = 700,  xp = 350 },
    { id = 'spotless',    stat = 'cleaned',    goal = 20,     money = 200,  xp = 100 },
    { id = 'mirror_shine', stat = 'cleaned',   goal = 150,    money = 900,  xp = 450 },
    { id = 'sharp_eye',   stat = 'finds',      goal = 25,     money = 150,  xp = 75 },
    { id = 'treasure',    stat = 'rare',       goal = 5,      money = 500,  xp = 250 },
    { id = 'dealer',      stat = 'sold',       goal = 200,    money = 350,  xp = 150 },
    { id = 'sorter',      stat = 'sorted',     goal = 250,    money = 250,  xp = 125 },
    { id = 'recycler',    stat = 'sorted',     goal = 2000,   money = 1200, xp = 600 },
    { id = 'perfection',  stat = 'perfect',    goal = 10,     money = 600,  xp = 300 },
    { id = 'level_ten',   stat = 'level',      goal = 10,     money = 800,  xp = 0 },
    { id = 'big_earner',  stat = 'earned',     goal = 50000,  money = 2000, xp = 1000 },
}

-- The leaderboards count XP and earnings from rounds. Prizes go to the most XP, into the bank, as soon as the winner is online.
Config.Prizes = { day = { 250, 150, 75 }, season = { 2500, 1500, 750 }, minXp = 100 } -- first, second, third; a season is a calendar month
Config.BoardRows = 10
Config.KeepDays = 400        -- days the daily scores are kept

-- Reputation for honest work (needs rsg-reputation; its daily limits apply). false for none; 0 switches one part off.
Config.Reputation = { track = 'citizen', round = 3, sorted = 1 } -- sorted: extra when at least 90% was sorted right

---------------------------------------------------------------- timers and limits
Config.DropRadius = 14.0     -- stop the truck this close to the depot marker to tip the load
Config.InviteSeconds = 120   -- an invitation to a crew stays open this long
Config.StartCooldown = 60    -- seconds between the start of two rounds
Config.StartRange = 60.0     -- metres from the depot worker within which the whole crew has to be
Config.CarryTimeout = 240    -- seconds a load can be carried before it is back in the container
Config.RoundTimeout = 5400   -- seconds for one round
Config.IdleSeconds = 900     -- nothing collected and nobody driving for this long: the round ends
Config.MaxSpeed = 60.0       -- m/s; getting from one container to another faster than this is refused and reported to rsg-anticheat

Config.PanelPosition = 'right' -- the on-screen panel: 'right', 'left', 'top-left' or 'top'

-- Discord log (rsg-core webhook channel "garbage").
Config.LogHire = true
Config.LogRound = true       -- one entry for every member when a round is paid
Config.LogClaims = true      -- achievements and leaderboard prizes
Config.LogSales = false      -- finds sold at the scrap shop
Config.LogAdmin = true       -- settings changed in the admin panel
