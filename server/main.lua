-- Crews, rounds, the conveyor belt and the scrap shop. The server draws the containers, counts every load, checks where people and
-- the truck are, scores the sorting and pays. Settings are in settings.lua, progress and leaderboards in players.lua.
local core = exports['rsg-core']
local G = Garbage
local fail, notify = G.fail, G.notify
local crews, crewOf, invites = {}, {}, {}   -- [id] = crew, [src] = crew, [src] = { crew, at }
local busy, startedAt, recent, trail = {}, {}, {}, {} -- by player, cleared on logout: Enhanced reuses server IDs
local nextCrew, nextRound = 0, 0

local depot = vector3(Config.Depot.npc.x, Config.Depot.npc.y, Config.Depot.npc.z + 1.0)
local findOf = {}
for _, f in ipairs(Config.Finds) do findOf[f.item] = f end

---------------------------------------------------------------- helpers
local function flat(a, b) return #(vector2(a.x, a.y) - vector2(b.x, b.y)) end

local function posOf(src)
    local ped = GetPlayerPed(src)
    if ped and ped ~= 0 then return GetEntityCoords(ped), ped end
end

local function atDepot(src, range)
    local pos = posOf(src)
    return pos ~= nil and #(pos - depot) <= (range or Config.Distance + 3.0)
end

local function working(src)
    local job = core:GetJob(src)
    return type(job) == 'table' and job.name == Config.Job
end

local function nameOf(src)
    local d = core:GetPlayerData(src)
    local ci = d and d.charinfo or {}
    return ((ci.firstname or '?') .. ' ' .. (ci.lastname or '')):sub(1, 60)
end

local function flag(src, what, details, weight)
    if GetResourceState('rsg-anticheat') == 'started' then exports['rsg-anticheat']:Flag(src, what, details, weight) end
end

-- Honest work: in its own thread, so the job never waits for rsg-reputation.
local function addReputation(src, points)
    Employment.Work(src, Config.Job, points) -- counts for the weekly job report of rsg-jobcentre
    local track = Config.Reputation and Config.Reputation.track
    if not track or (points or 0) <= 0 or GetResourceState('rsg-reputation') ~= 'started' then return end
    CreateThread(function()
        local ok, err = pcall(function() exports['rsg-reputation']:Add(src, track, points, 'job_garbage') end)
        if not ok then print(('^1[rsg-garbage] reputation failed: %s^0'):format(err)) end
    end)
end

local function weighted(list)
    local sum = 0
    for _, x in ipairs(list) do sum = sum + x.chance end
    local n = math.random() * sum
    for i, x in ipairs(list) do
        n = n - x.chance
        if n < 0 then return x, i end
    end
    return list[1], 1
end

local function remove(ent) if ent and DoesEntityExist(ent) then DeleteEntity(ent) end end

---------------------------------------------------------------- crews
local function tellCrew(crew, key, kind, icon, ...)
    for _, m in ipairs(crew.members) do notify(m, key, kind, icon, ...) end
end

-- What the crew sees on the screen during a round.
local function send(crew, only)
    local r = crew.round
    local stops, names = {}, {}
    if r then
        for i, s in pairs(r.stops) do
            if not s.done or s.dirty then stops[#stops + 1] = { id = i, place = s.place, left = s.left, done = s.done, dirty = s.done and s.dirty and not s.cleaner } end
        end
    end
    for i, m in ipairs(crew.members) do names[i] = nameOf(m) end
    for _, m in ipairs(only and { only } or crew.members) do
        local mine = r and r.sort[m]
        TriggerClientEvent('rsg-garbage:client:round', m, r and {
            id = r.id, stage = r.stage, route = r.route, truck = r.net, stops = stops, done = r.done, total = r.total, crew = names,
            carry = r.carry[m] and r.carry[m].kind or nil, sort = mine and (mine.score and 'done' or 'open') or nil,
        } or false)
    end
end

-- The panel of every member at the depot asks again.
local function refresh(crew) for _, m in ipairs(crew.members) do TriggerClientEvent('rsg-garbage:client:refresh', m) end end

local function crewFor(src)
    if crewOf[src] then return crewOf[src] end
    nextCrew = nextCrew + 1
    local crew = { id = nextCrew, leader = src, members = { src } }
    crews[crew.id], crewOf[src] = crew, crew
    return crew
end

local function endRound(crew, reason)
    local r = crew.round
    if not r then return end
    crew.round = nil
    send(crew)
    if reason then tellCrew(crew, reason, 'warn') end
    SetTimeout(6000, function() remove(r.truck) end)
    refresh(crew)
end

-- A load that was picked up goes back into its container.
local function putBack(crew, src)
    local r = crew.round
    local c = r and r.carry[src]
    if not c then return false end
    r.carry[src] = nil
    local s = r.stops[c.stop]
    s.left, s.out = s.left + 1, s.out - 1
    return true
end

local function checkDone(crew)
    local r = crew.round
    if r and r.stage == 'collect' and r.done >= r.total then
        r.stage = 'return'
        tellCrew(crew, 'all_done', 'success')
    end
end

local settleRound -- below

local function leave(src, reason, silent)
    invites[src] = nil
    local crew = crewOf[src]
    if not crew then return end
    crewOf[src] = nil
    putBack(crew, src)
    for i, m in ipairs(crew.members) do if m == src then table.remove(crew.members, i) break end end
    if not silent then
        TriggerClientEvent('rsg-garbage:client:round', src, false)
        TriggerClientEvent('rsg-garbage:client:refresh', src)
        if reason then notify(src, reason, 'warn') end
    end
    if #crew.members == 0 then
        endRound(crew)
        crews[crew.id] = nil
        return
    end
    if crew.leader == src then
        crew.leader = crew.members[1]
        notify(crew.leader, 'crew_leader', 'info')
    end
    tellCrew(crew, 'crew_left', 'info', nil, nameOf(src))
    local r = crew.round
    if r then
        r.sort[src] = nil
        for _, s in pairs(r.stops) do if s.cleaner == src then s.cleaner, s.dirty = nil, false end end
        if r.stage == 'collect' then -- fewer hands, fewer containers: only ones nobody has touched
            local cut = Garbage.routes[r.route].extra
            for i, s in pairs(r.stops) do
                if cut > 0 and r.total > r.done + 1 and s.left == s.loads and s.out == 0 and not s.done then
                    r.stops[i] = nil -- clearing a field while going through the table is allowed
                    r.total, cut = r.total - 1, cut - 1
                end
            end
            checkDone(crew)
        end
        local waiting = r.stage ~= 'sort' -- everybody else is done sorting: no need to wait for the time to run out
        for _, s in pairs(r.sort) do if not s.score then waiting = true end end
        if waiting then send(crew) else settleRound(crew) end
    end
    refresh(crew)
end

---------------------------------------------------------------- the panel
local function shopView(src)
    local out, inv = {}, GetResourceState('rsg-inventory') == 'started'
    for i, f in ipairs(Config.Finds) do
        local def = inv and exports['rsg-inventory']:Items(f.item) or nil
        out[i] = { item = f.item, label = def and def.label or f.def and f.def.label or f.item, price = f.price, count = inv and exports['rsg-inventory']:GetItemCount(src, f.item) or 0 }
    end
    return out
end

function G.view(src, msg)
    local rec = G.player(src)
    if not rec then return fail('err_generic') end
    local level, crew, inv = G.levelOf(rec.xp), crewOf[src], invites[src]
    local out = { ok = true, msg = msg, name = rec.name, level = level, xp = rec.xp - G.xpFor(level), next = G.xpFor(level + 1) - G.xpFor(level),
        hired = core:HasJob(src, Config.Job) == true, working = working(src), hiring = G.on('hiring'), crewMax = G.set.crewMax, share = G.on('share'),
        routes = {}, members = {}, earned = rec.earned, stats = rec.stats, achievements = G.achievements(rec), shop = shopView(src),
        leader = not crew or crew.leader == src, round = crew ~= nil and crew.round ~= nil,
        invite = inv and crews[inv.crew.id] and os.time() - inv.at <= Config.InviteSeconds and nameOf(inv.crew.leader) or nil }
    local size = crew and #crew.members or 1
    for _, r in ipairs(Config.Routes) do
        if G.on('on:' .. r.id) then
            local stops = math.min(G.set['stops:' .. r.id] + r.extra * (size - 1), #Config.Places[r.id])
            out.routes[#out.routes + 1] = { id = r.id, level = G.set['level:' .. r.id], stops = stops, xp = r.xp,
                pay = math.floor(Economy.Price('fare', math.floor(stops * G.set['pay:' .. r.id] * Config.Sort.high))) }
        end
    end
    for i, m in ipairs(crew and crew.members or { src }) do out.members[i] = { id = m, name = nameOf(m), leader = not crew or crew.leader == m, me = m == src } end
    return out
end

-- One request at a time for each player, and an error never leaves the player stuck. far: also away from the depot.
local function action(name, fn, far)
    Callback.register(name, function(src, data)
        if busy[src] then return fail('err_wait') end
        if not G.ready or not core:GetPlayerData(src) then return fail('err_generic') end
        if core:IsDead(src) then return fail('err_generic') end
        if not far and not atDepot(src) then return fail('err_far') end
        busy[src] = true
        local ok, res = pcall(fn, src, type(data) == 'table' and data or {})
        busy[src] = nil
        if not ok then print(('^1[rsg-garbage] %s failed: %s^0'):format(name, res)) return fail('err_generic') end
        return res
    end)
end

action('panel', function(src) return G.view(src) end)
action('board', function(src, data) return G.board(src, data.period, data.by) end)

action('hire', function(src)
    if not G.on('hiring') then return fail('err_closed') end
    if core:HasJob(src, Config.Job) then return fail('err_switch') end
    if Employment.Apply(src, Config.Job) then return G.view(src) end -- rsg-jobcentre decides who gets the job
    if core:JobLimitReached(src, Config.Job) then return fail('err_limit') end
    if not core:SetJob(src, Config.Job, Config.Grade) then return fail('err_generic') end
    if Config.LogHire then core:Log('garbage', 'hire', { src = src, title = 'Hired as a garbage collector', level = 'info' }) end
    return G.view(src, L('hired'))
end)

action('claim', function(src, data)
    local err = G.claim(src, data.id)
    if err then return fail(err) end
    return G.view(src, L('claimed'))
end)

---------------------------------------------------------------- crew requests
action('invite', function(src, data)
    local target = math.tointeger(tonumber(data.player))
    if not working(src) then return fail('err_job') end
    local crew = crewFor(src)
    if crew.leader ~= src then return fail('err_leader') end
    if crew.round then return fail('err_round') end
    if #crew.members >= G.set.crewMax then return fail('err_crew_full') end
    if not target or target == src or not core:GetPlayerData(target) then return fail('err_nobody') end
    if not working(target) then return fail('err_their_job') end
    if crewOf[target] and #crewOf[target].members > 1 or crewOf[target] and crewOf[target].round then return fail('err_in_crew') end
    if invites[target] and os.time() - invites[target].at < 10 then return fail('err_wait') end
    invites[target] = { crew = crew, at = os.time() }
    notify(target, 'crew_invited', 'info', 'bell', nameOf(src), Config.JoinCommand or '-')
    TriggerClientEvent('rsg-garbage:client:refresh', target)
    return G.view(src, L('invite_sent', nameOf(target)))
end)

action('join', function(src)
    local inv = invites[src]
    invites[src] = nil
    if not inv or crews[inv.crew.id] ~= inv.crew or os.time() - inv.at > Config.InviteSeconds then return fail('err_no_invite') end
    if not working(src) then return fail('err_job') end
    if inv.crew.round then return fail('err_round') end
    if #inv.crew.members >= G.set.crewMax then return fail('err_crew_full') end
    if crewOf[src] == inv.crew then return fail('err_generic') end
    if crewOf[src] then
        if crewOf[src].round then return fail('err_round') end
        leave(src)
    end
    inv.crew.members[#inv.crew.members + 1] = src
    crewOf[src] = inv.crew
    tellCrew(inv.crew, 'crew_joined', 'success', nil, nameOf(src))
    refresh(inv.crew)
    return atDepot(src) and G.view(src) or { ok = true }
end, true)

Callback.register('leave', function(src)
    if not crewOf[src] then return fail('err_no_crew') end
    leave(src, 'crew_you_left')
    return atDepot(src) and G.view(src) or { ok = true }
end)

action('kick', function(src, data)
    local crew, target = crewOf[src], math.tointeger(tonumber(data.player))
    if not crew or crew.leader ~= src or not target or target == src or crewOf[target] ~= crew then return fail('err_generic') end
    if crew.round then return fail('err_round') end
    leave(target, 'crew_kicked')
    return G.view(src)
end)

---------------------------------------------------------------- starting a round
local function shuffle(t)
    for i = #t, 2, -1 do
        local j = math.random(i)
        t[i], t[j] = t[j], t[i]
    end
end

local function placeKey(route, i)
    local p = Config.Places[route][i]
    return ('%.0f:%.0f'):format(p.x, p.y) -- the city round shares places with other routes
end

-- Draws the containers: never one another crew is sent to, and ones this leader had lately only when the rest is not enough.
local function draw(src, route, count)
    local places, taken, old = Config.Places[route.id], {}, recent[src] or {}
    for _, crew in pairs(crews) do
        if crew.round then for _, s in pairs(crew.round.stops) do taken[placeKey(crew.round.route, s.place)] = true end end
    end
    local fresh, used = {}, {}
    for i in ipairs(places) do
        local key = placeKey(route.id, i)
        if not taken[key] then
            local list = old[key] and used or fresh
            list[#list + 1] = i
        end
    end
    shuffle(fresh)
    shuffle(used)
    if route.near and #fresh > 0 then -- around a random place, with some luck in it so rounds differ
        local anchor, rank = places[fresh[1]], {}
        for _, i in ipairs(fresh) do rank[i] = flat(anchor, places[i]) * (0.7 + math.random() * 0.6) end
        table.sort(fresh, function(a, b) return rank[a] < rank[b] end)
    end
    local out = {}
    for _, list in ipairs({ fresh, used }) do
        for _, i in ipairs(list) do if #out < count then out[#out + 1] = i end end
    end
    if #fresh < count then old = {} end -- all of them were used; start over
    for _, i in ipairs(out) do old[placeKey(route.id, i)] = true end
    recent[src] = old
    return out
end

local function makeTruck(at)
    local veh = CreateVehicleServerSetter(joaat(Config.Truck.model), 'automobile', at.x, at.y, at.z, at.w)
    local tries = 0
    while (not veh or veh == 0 or not DoesEntityExist(veh)) and tries < 40 do Wait(50) tries = tries + 1 end
    if veh and veh ~= 0 and DoesEntityExist(veh) then return veh end
end

local reserved = {} -- bays in use by a truck that is being made
local function freeBay()
    local vehicles = GetAllVehicles()
    for i, bay in ipairs(Config.Depot.bays) do
        local clear = not reserved[i]
        for _, v in ipairs(vehicles) do
            if clear and flat(GetEntityCoords(v), bay) < 5.0 then clear = false end
        end
        if clear then return i, bay end
    end
end

action('start', function(src, data)
    local route = type(data.route) == 'string' and G.routes[data.route]
    if not route or not G.on('on:' .. route.id) then return fail('err_generic') end
    if not working(src) then return fail(core:HasJob(src, Config.Job) and 'err_switch' or 'err_job') end
    local crew, now = crewFor(src), os.time()
    if crew.leader ~= src then return fail('err_leader') end
    if crew.round or crew.starting then return fail('err_round') end
    local rec = G.player(src)
    if not rec or G.levelOf(rec.xp) < G.set['level:' .. route.id] then return fail('err_level') end
    if startedAt[src] and now - startedAt[src] < Config.StartCooldown then return fail('err_cooldown') end
    for _, m in ipairs(crew.members) do
        if not atDepot(m, Config.StartRange) or core:IsDead(m) or not working(m) then return fail('err_crew_far') end
    end
    local index, bay = freeBay()
    if not index then return fail('err_bays') end
    local places = draw(src, route, math.min(30, G.set['stops:' .. route.id] + route.extra * (#crew.members - 1)))
    if #places == 0 then return fail('err_no_places') end
    crew.starting, reserved[index] = true, true
    local ok, truck = pcall(makeTruck, bay)
    crew.starting, reserved[index] = nil, nil
    if not ok or not truck then return fail('err_generic') end
    -- People may have left while the truck was being made.
    if crewOf[src] ~= crew or crew.leader ~= src then remove(truck) return fail('err_generic') end
    SetVehicleNumberPlateText(truck, ('%s%04d'):format(Config.Truck.plate:sub(1, 4), math.random(0, 9999)))
    SetVehicleDoorsLocked(truck, 1)
    if GetResourceState('rsg-fuel') == 'started' then exports['rsg-fuel']:SetFuel(truck, Config.Truck.fuel)
    else Entity(truck).state:set('fuel', Config.Truck.fuel, true) end
    startedAt[src] = now
    nextRound = nextRound + 1
    local r = { id = nextRound, route = route.id, stage = 'collect', truck = truck, net = NetworkGetNetworkIdFromEntity(truck), at = now, seen = now,
        stops = {}, total = #places, done = 0, carry = {}, loads = {}, acted = {}, sort = {}, size = #crew.members, pay = G.set['pay:' .. route.id] }
    for i, place in ipairs(places) do
        local n = math.random(Config.Loads[1], Config.Loads[2])
        r.stops[i] = { place = place, loads = n, left = n, out = 0, by = {}, dirty = math.random(100) <= G.set.dirtyChance }
    end
    crew.round = r
    for _, m in ipairs(crew.members) do
        trail[m] = nil
        invites[m] = nil
    end
    send(crew)
    tellCrew(crew, 'round_started', 'success', nil, #places)
    return { ok = true, started = true }
end)

---------------------------------------------------------------- collecting
-- The crew and round the client talks about, when the player is fit to work on it.
local function roundOf(src, id)
    local crew = crewOf[src]
    local r = crew and crew.round
    if not r or r.id ~= id or core:IsDead(src) or not working(src) or not DoesEntityExist(r.truck) then return end
    local pos, ped = posOf(src)
    if not pos then return end
    return crew, r, pos, GetVehiclePedIsIn(ped, false)
end

local function stopAt(r, i, pos)
    local s = math.type(i) == 'integer' and r.stops[i]
    if s and flat(pos, Config.Places[r.route][s.place]) <= Config.Search + 6.0 then return s end
end

-- Not two things in the same moment.
local function hurried(r, src, gap)
    local now = GetGameTimer()
    if r.acted[src] and now - r.acted[src] < gap then return true end
    r.acted[src] = now
    return false
end

Callback.register('grab', function(src, id, i)
    local crew, r, pos, veh = roundOf(src, id)
    if not crew or r.stage ~= 'collect' or veh ~= 0 or r.carry[src] then return fail('err_generic') end
    local s = stopAt(r, i, pos)
    if not s or s.left < 1 then return fail('err_empty') end
    if flat(GetEntityCoords(r.truck), pos) > Config.TruckRange + 10.0 then return fail('err_truck_far') end
    if hurried(r, src, 700) then return fail('err_wait') end
    -- Far from the last container in no time at all?
    local last, now = trail[src], GetGameTimer()
    if last and flat(last.pos, pos) > Config.MaxSpeed * ((now - last.at) / 1000 + 1.0) then
        flag(src, 'garbage_speed', ('%dm in %ds'):format(math.floor(flat(last.pos, pos)), (now - last.at) // 1000), 4)
        return fail('err_generic')
    end
    trail[src] = { pos = pos, at = now }
    local _, kind = weighted(Config.Kinds)
    s.left, s.out = s.left - 1, s.out + 1
    r.carry[src] = { stop = i, kind = kind, at = os.time() }
    r.seen = os.time()
    send(crew)
    return { ok = true, kind = kind }
end)

local function rollFind(src, add)
    if math.random(100) > G.set.lootChance or GetResourceState('rsg-inventory') ~= 'started' then return end
    local f = weighted(Config.Finds)
    local def = exports['rsg-inventory']:Items(f.item)
    if not def then return end
    if not exports['rsg-inventory']:AddItem(src, f.item, 1) then return notify(src, 'find_full', 'warn', nil, def.label) end
    add.finds = 1
    if f.rare then add.rare = 1 end
    notify(src, 'find', 'success', f.rare and 'star' or nil, def.label)
end

Callback.register('throw', function(src, id)
    local crew, r, pos, veh = roundOf(src, id)
    local c = r and r.carry[src]
    if not c or veh ~= 0 or r.stage ~= 'collect' then return fail('err_generic') end
    if flat(GetEntityCoords(r.truck), pos) > 11.0 then return fail('err_truck_far') end -- its back is 5.6 m from the middle
    if hurried(r, src, 700) then return fail('err_wait') end
    r.carry[src] = nil -- first, so one load never counts twice
    local s = r.stops[c.stop]
    s.out, s.by[src] = s.out - 1, true
    r.loads[src] = (r.loads[src] or 0) + 1
    r.seen = os.time()
    if s.left == 0 and s.out == 0 and not s.done then
        s.done = true
        r.done = r.done + 1
        for _, m in ipairs(crew.members) do if s.by[m] then G.gain(m, { containers = 1 }, Config.Xp.container) end end
        if s.dirty then tellCrew(crew, 'dirty', 'info') end
        checkDone(crew)
    end
    local add = { loads = 1 }
    rollFind(src, add)
    G.gain(src, add, Config.Xp.load)
    if crew.round == r then send(crew) end
    return { ok = true }
end)

---------------------------------------------------------------- cleaning
Callback.register('cleanStart', function(src, id, i)
    local crew, r, pos, veh = roundOf(src, id)
    local s = crew and veh == 0 and (r.stage == 'collect' or r.stage == 'return') and not r.carry[src] and stopAt(r, i, pos)
    if not s or not s.done or not s.dirty or s.cleaner then return fail('err_generic') end
    s.cleaner, s.since = src, GetGameTimer()
    r.seen = os.time()
    send(crew)
    return { ok = true, seconds = Config.Clean.seconds }
end)

-- One try for each container, whether it worked or not.
Callback.register('cleanDone', function(src, id, i, clean)
    local crew = crewOf[src]
    local r = crew and crew.round
    local s = r and r.id == id and math.type(i) == 'integer' and r.stops[i]
    if not s or s.cleaner ~= src or not s.dirty then return fail('err_generic') end
    s.cleaner, s.dirty = nil, false
    send(crew)
    local pos, took = posOf(src), (GetGameTimer() - s.since) / 1000
    if clean ~= true or not pos or not stopAt(r, i, pos) or took < 2.5 or took > Config.Clean.seconds + 4 then return { ok = true, clean = false } end
    return { ok = true, clean = true, xp = G.gain(src, { cleaned = 1 }, Config.Xp.clean) }
end)

---------------------------------------------------------------- tipping and sorting
local KINDS = { waste = { 'food', 'cup', 'sponge', 'toy' }, paper = { 'newspaper', 'carton', 'letter', 'book' }, metal = { 'can', 'tin', 'pipe', 'key' } }
local BINS = { 'waste', 'paper', 'metal' }

-- Every kind comes up about as often as the others, in random order.
local function batch(n)
    local out = {}
    for i = 1, n do
        local bin = BINS[(i - 1) % 3 + 1]
        out[i] = { bin = bin, item = KINDS[bin][math.random(#KINDS[bin])] }
    end
    shuffle(out)
    return out
end

-- Who worked enough to share in the pay.
local function earned(crew, r, src) return #crew.members == 1 or (r.loads[src] or 0) >= math.min(Config.MinLoads, r.total) end

Callback.register('tip', function(src, id)
    local crew, r, _, veh = roundOf(src, id)
    if not crew or r.stage ~= 'return' or veh ~= r.truck or GetPedInVehicleSeat(r.truck, -1) ~= GetPlayerPed(src) then return fail('err_generic') end
    if flat(GetEntityCoords(r.truck), Config.Depot.drop) > Config.DropRadius + 5.0 then return fail('err_far') end
    r.stage, r.seen, r.sortUntil = 'sort', os.time(), os.time() + Config.Sort.open
    for _, m in ipairs(crew.members) do
        if earned(crew, r, m) then
            r.sort[m] = { items = batch(Config.Sort.items) }
            notify(m, 'sort_now', 'info')
        else
            notify(m, 'no_share', 'warn', nil, Config.MinLoads)
        end
    end
    send(crew)
    SetTimeout(9000, function() remove(r.truck) end) -- time to get out
    if not next(r.sort) then settleRound(crew) end
    return { ok = true }
end)

local function sorting(src, id)
    local crew = crewOf[src]
    local r = crew and crew.round
    if r and r.id == id and r.stage == 'sort' and r.sort[src] and not r.sort[src].score then return crew, r, r.sort[src] end
end

Callback.register('sortStart', function(src, id)
    local crew, _, mine = sorting(src, id)
    if not crew or mine.since then return fail('err_generic') end
    if core:IsDead(src) or not atDepot(src) then return fail('err_far') end
    mine.since, mine.seconds = GetGameTimer(), G.set.sortSeconds
    local items = {}
    for i, x in ipairs(mine.items) do items[i] = x.item end
    return { ok = true, items = items, seconds = mine.seconds }
end)

-- answers: the bin for every piece, in order; anything else counts as missed.
Callback.register('sortDone', function(src, id, answers)
    local crew, r, mine = sorting(src, id)
    if not crew or not mine.since or type(answers) ~= 'table' then return fail('err_generic') end
    local took, given, right = (GetGameTimer() - mine.since) / 1000, 0, 0
    for i, x in ipairs(mine.items) do
        local a = answers[i]
        if a == 'waste' or a == 'paper' or a == 'metal' then given = given + 1 end
        if a == x.bin then right = right + 1 end
    end
    if took > mine.seconds + 12 then
        right = 0
    elseif took < given * 0.25 then
        right = 0
        flag(src, 'garbage_sort', ('%d pieces in %.1fs'):format(given, took), 3)
    end
    mine.score = right / #mine.items
    r.sortUntil = math.min(r.sortUntil, os.time() + Config.Sort.wait)
    G.gain(src, { sorted = right, perfect = right == #mine.items and 1 or 0 }, right * Config.Xp.sort)
    local open = false
    if crew.round ~= r then return { ok = true, right = right, total = #mine.items } end
    for _, s in pairs(r.sort) do if not s.score then open = true end end
    if open then send(crew) else settleRound(crew) end
    return { ok = true, right = right, total = #mine.items }
end)

-- Pays everybody who shares in the round. The quality is the average of those who sorted; nobody sorting is the lowest quality.
settleRound = function(crew)
    local r = crew.round
    if not r then return end
    crew.round = nil -- first, so one round is never paid twice
    local sum, n, sharing = 0, 0, {}
    for m, s in pairs(r.sort) do
        sharing[#sharing + 1] = m
        if s.score then sum, n = sum + s.score, n + 1 end
    end
    local quality = n > 0 and sum / n or 0
    local gross = r.done * r.pay * (Config.Sort.low + (Config.Sort.high - Config.Sort.low) * quality)
    if G.on('share') then gross = gross / math.max(1, #sharing) end
    local pay = math.floor(Economy.Price('fare', math.floor(gross)))
    local route, rep = G.routes[r.route], Config.Reputation
    send(crew)
    for _, m in ipairs(sharing) do
        local paid = pay > 0 and core:AddMoney(m, Config.PayTo, pay, 'job:garbage') and pay or 0
        if pay > 0 and paid == 0 then notify(m, 'err_generic', 'error')
        else notify(m, 'paid', 'success', 'money', paid, math.floor(quality * 100 + 0.5)) end
        G.gain(m, { rounds = 1, crew = r.size > 1 and 1 or 0 }, route.xp, paid)
        addReputation(m, rep and rep.round + (quality >= 0.9 and rep.sorted or 0) or 1)
        if Config.LogRound then
            core:Log('garbage', 'round', { src = m, title = 'Garbage round finished', level = 'success', fields = {
                { name = 'Route', value = r.route }, { name = 'Containers', value = tostring(r.done) }, { name = 'Crew', value = tostring(r.size) },
                { name = 'Sorting', value = math.floor(quality * 100 + 0.5) .. '%' }, { name = 'Paid', value = '$' .. paid }, { name = 'Minutes', value = tostring((os.time() - r.at) // 60) } } })
        end
    end
    refresh(crew)
end

---------------------------------------------------------------- the scrap shop
-- data.item: one kind, or everything the shop buys.
action('sell', function(src, data)
    if GetResourceState('rsg-inventory') ~= 'started' then return fail('err_generic') end
    if not working(src) then return fail('err_job') end
    local list = {}
    if data.item == nil then
        for _, f in ipairs(Config.Finds) do list[#list + 1] = f end
    else
        list[1] = type(data.item) == 'string' and findOf[data.item] or nil
    end
    local taken, count, base = {}, 0, 0
    for _, f in ipairs(list) do
        local n = exports['rsg-inventory']:GetItemCount(src, f.item)
        if n > 0 and exports['rsg-inventory']:RemoveItem(src, f.item, n) then
            taken[#taken + 1] = { f.item, n }
            count, base = count + n, base + n * f.price
        end
    end
    if count == 0 then return fail('err_nothing') end
    local sum = math.floor(Economy.Price('fare', base))
    if sum < 1 or not core:AddMoney(src, Config.PayTo, sum, 'job:garbage_scrap') then
        for _, t in ipairs(taken) do exports['rsg-inventory']:AddItem(src, t[1], t[2]) end
        return fail('err_generic')
    end
    G.gain(src, { sold = count })
    if Config.LogSales then core:Log('garbage', 'sale', { src = src, title = 'Finds sold', level = 'success', fields = { { name = 'Items', value = tostring(count) }, { name = 'Paid', value = '$' .. sum } } }) end
    return G.view(src, L('sold', count, sum))
end)

---------------------------------------------------------------- once a second
local function tick(crew, now)
    local r = crew.round
    for _, m in ipairs({ table.unpack(crew.members) }) do
        if not working(m) then leave(m, 'end_job') end
    end
    if not r or crew.round ~= r then return end
    if r.stage == 'sort' then
        if now >= r.sortUntil then settleRound(crew) end
        return
    end
    if not DoesEntityExist(r.truck) then return endRound(crew, 'end_truck') end
    local alive, changed = false, false
    for _, m in ipairs(crew.members) do
        local dead = core:IsDead(m)
        if not dead then alive = true end
        local c = r.carry[m]
        if c then
            local _, ped = posOf(m)
            if dead or now - c.at > Config.CarryTimeout or not ped or GetVehiclePedIsIn(ped, false) ~= 0 then changed = putBack(crew, m) or changed end
        end
    end
    if changed then send(crew) end
    if not alive then return endRound(crew, 'end_dead') end
    local driver = GetPedInVehicleSeat(r.truck, -1)
    if driver and driver ~= 0 then r.seen, r.driven = now, true end
    -- Engine health is only trusted once somebody's game has reported it, so not before the first drive.
    if r.driven and GetVehicleEngineHealth(r.truck) <= 0 then return endRound(crew, 'end_truck') end
    if now - r.seen > Config.IdleSeconds then return endRound(crew, 'end_idle') end
    if now - r.at > Config.RoundTimeout then return endRound(crew, 'end_time') end
    for _, s in pairs(r.stops) do -- somebody whose game stopped answering while cleaning
        if s.cleaner and GetGameTimer() - s.since > (Config.Clean.seconds + 15) * 1000 then s.cleaner, s.dirty = nil, false end
    end
end

CreateThread(function()
    while true do
        Wait(1000)
        local now, list = os.time(), {}
        for _, crew in pairs(crews) do list[#list + 1] = crew end -- a crew can end inside tick
        for _, crew in ipairs(list) do
            local ok, err = pcall(tick, crew, now)
            if not ok then print(('^1[rsg-garbage] %s^0'):format(err)) end
        end
    end
end)

AddEventHandler('rsg-core:server:jobChanged', function(src, job)
    if crewOf[src] and (not job or job.name ~= Config.Job) then leave(src, 'end_job') end
end)

local function gone(src)
    if crewOf[src] then TriggerClientEvent('rsg-garbage:client:round', src, false) end -- also at the character screen, where the player stays connected
    leave(src, nil, true)
    G.forget(src)
    busy[src], startedAt[src], recent[src], trail[src] = nil, nil, nil, nil
end
AddEventHandler('rsg-core:server:playerUnloaded', gone)
AddEventHandler('playerDropped', function() gone(source) end)
AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    for _, crew in pairs(crews) do if crew.round then remove(crew.round.truck) end end
end)

exports('IsOnRound', function(src) local crew = crewOf[tonumber(src)] return crew ~= nil and crew.round ~= nil end)
exports('GetCollectors', function()
    local out = {}
    for src, crew in pairs(crewOf) do if crew.round then out[#out + 1] = src end end
    return out
end)
