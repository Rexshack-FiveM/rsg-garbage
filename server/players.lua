-- What is remembered about every collector: XP, statistics, achievements, the leaderboards and their prizes.
local core = exports['rsg-core']
local G = Garbage
local records, loading, saving = {}, {}, {} -- by server id, by server id, by citizenid
local STATS = { 'rounds', 'crew', 'loads', 'containers', 'cleaned', 'finds', 'rare', 'sold', 'sorted', 'perfect' }
local rareItem = {}
for _, f in ipairs(Config.Finds) do if f.rare then rareItem[f.item] = true end end

function G.fail(err) return { ok = false, err = err } end
function G.notify(src, key, kind, icon, ...) core:Notify(src, { description = L(key, ...), type = kind or 'info', icon = icon or 'briefcase' }) end

local function today() return tonumber(os.date('%Y%m%d')) end

---------------------------------------------------------------- levels
-- Level 1 starts at 0, and level n + 1 needs n times LevelXp more than level n.
function G.xpFor(level) return Config.LevelXp * level * (level - 1) // 2 end
function G.levelOf(xp)
    local level = math.floor((1 + math.sqrt(1 + 8 * xp / Config.LevelXp)) / 2)
    while G.xpFor(level + 1) <= xp do level = level + 1 end
    while level > 1 and G.xpFor(level) > xp do level = level - 1 end
    return level
end

function G.stat(rec, name)
    if name == 'level' then return G.levelOf(rec.xp) end
    if name == 'earned' then return rec.earned end
    return rec.stats[name] or 0
end

---------------------------------------------------------------- loading and saving
local function decode(text)
    local ok, t = pcall(json.decode, text or '')
    return ok and type(t) == 'table' and t or {}
end

-- The record of a player, or nil. Waits for the database the first time.
function G.player(src)
    while loading[src] do Wait(50) end
    if records[src] then return records[src] end
    local d = G.ready and core:GetPlayerData(src)
    if not d then return end
    local cid = d.citizenid
    loading[src] = true
    local ok, rec = pcall(function()
        while saving[cid] do Wait(50) end -- still being saved, for example after a quick relog
        local ci = d.charinfo or {}
        local name = ((ci.firstname or '') .. ' ' .. (ci.lastname or '')):sub(1, 60)
        local row = MySQL.single.await('SELECT xp, earned, stats, claimed FROM rsg_garbage_players WHERE citizenid = ?', { cid })
        local new = { cid = cid, name = name, xp = row and row.xp or 0, earned = row and row.earned or 0, stats = {}, claimed = {}, days = {} }
        local stats = decode(row and row.stats)
        for _, k in ipairs(STATS) do new.stats[k] = math.floor(tonumber(stats[k]) or 0) end
        for _, id in ipairs(decode(row and row.claimed)) do new.claimed[id] = true end
        return new
    end)
    loading[src] = nil
    if not ok then print(('^1[rsg-garbage] loading a player failed: %s^0'):format(tostring(rec))) return end
    if core:GetCitizenId(src) ~= cid then return end -- they left meanwhile, and the server id may be somebody else's
    records[src] = rec
    return rec
end

local function save(rec)
    if not rec.dirty then return end
    rec.dirty = false
    saving[rec.cid] = (saving[rec.cid] or 0) + 1
    local days = rec.days
    rec.days = {}
    local claimed = {}
    for id in pairs(rec.claimed) do claimed[#claimed + 1] = id end
    local ok, err = pcall(function()
        MySQL.query.await('INSERT INTO rsg_garbage_players (citizenid, name, xp, earned, stats, claimed) VALUES (?, ?, ?, ?, ?, ?) ON DUPLICATE KEY UPDATE name = VALUES(name), xp = VALUES(xp), earned = VALUES(earned), stats = VALUES(stats), claimed = VALUES(claimed)',
            { rec.cid, rec.name, rec.xp, rec.earned, json.encode(rec.stats), json.encode(claimed) })
        for day, v in pairs(days) do
            MySQL.query.await('INSERT INTO rsg_garbage_days (day, citizenid, xp, earned) VALUES (?, ?, ?, ?) ON DUPLICATE KEY UPDATE xp = xp + VALUES(xp), earned = earned + VALUES(earned)',
                { day, rec.cid, v.xp, v.earned })
            days[day] = nil
        end
    end)
    saving[rec.cid] = saving[rec.cid] > 1 and saving[rec.cid] - 1 or nil
    if ok then return end
    print(('^1[rsg-garbage] saving %s failed: %s^0'):format(rec.cid, tostring(err)))
    rec.dirty = true
    for day, v in pairs(days) do -- for the next try, with what came in meanwhile
        local n = rec.days[day]
        if n then n.xp, n.earned = n.xp + v.xp, n.earned + v.earned else rec.days[day] = v end
    end
end
G.save = save

function G.saveAll()
    local list = {}
    for _, rec in pairs(records) do list[#list + 1] = rec end
    for _, rec in ipairs(list) do save(rec) end
end

function G.forget(src)
    local rec = records[src]
    records[src] = nil
    if rec then CreateThread(function() save(rec) end) end
end

---------------------------------------------------------------- progress
-- add: { statistic = how much }. xp is before the XP rate. earned is money from a round.
function G.gain(src, add, xp, earned)
    local rec = G.player(src)
    if not rec then return end
    local open, level = {}, G.levelOf(rec.xp)
    for i, a in ipairs(Config.Achievements) do open[i] = G.stat(rec, a.stat) < a.goal end
    for k, v in pairs(add or {}) do rec.stats[k] = (rec.stats[k] or 0) + v end
    xp, earned = math.floor((xp or 0) * G.set.xpRate / 100), earned or 0
    rec.xp, rec.earned = rec.xp + xp, rec.earned + earned
    if xp > 0 or earned > 0 then
        local day = today()
        local v = rec.days[day] or { xp = 0, earned = 0 }
        v.xp, v.earned = v.xp + xp, v.earned + earned
        rec.days[day] = v
    end
    rec.dirty = true
    local new = G.levelOf(rec.xp)
    if new > level then G.notify(src, 'level_up', 'success', 'star', new) end
    for i, a in ipairs(Config.Achievements) do
        if open[i] and G.stat(rec, a.stat) >= a.goal then G.notify(src, 'ach_ready', 'success', 'star', L('ach_' .. a.id)) end
    end
    return xp
end

function G.achievements(rec)
    local out = {}
    for i, a in ipairs(Config.Achievements) do
        out[i] = { id = a.id, stat = a.stat, goal = a.goal, value = math.min(a.goal, G.stat(rec, a.stat)), money = a.money, xp = a.xp, claimed = rec.claimed[a.id] or false }
    end
    return out
end

-- Returns an error key, or nil when it was paid.
function G.claim(src, id)
    local rec, a = G.player(src), nil
    for _, x in ipairs(Config.Achievements) do if x.id == id then a = x end end
    if not rec or not a or rec.claimed[id] or G.stat(rec, a.stat) < a.goal then return 'err_generic' end
    rec.claimed[id], rec.dirty = true, true -- first, so it is paid once
    if a.money > 0 and not core:AddMoney(src, 'bank', a.money, 'job:garbage') then
        rec.claimed[id] = nil
        return 'err_generic'
    end
    if a.xp > 0 then G.gain(src, nil, a.xp) end
    save(rec)
    if Config.LogClaims then
        core:Log('garbage', 'achievement', { src = src, title = 'Garbage achievement claimed', level = 'success', fields = { { name = 'Achievement', value = id }, { name = 'Paid', value = '$' .. a.money } } })
    end
end

function G.isRare(item) return rareItem[item] == true end

---------------------------------------------------------------- leaderboards
local boards = {} -- [period .. by] = { at, rows }: one query for everybody, kept for a while

local function range(period)
    local day = today()
    if period == 'day' then return day, day end
    return day // 100 * 100, day // 100 * 100 + 99
end

function G.board(src, period, by)
    local rec = G.player(src)
    if not rec or (period ~= 'day' and period ~= 'season' and period ~= 'all') or (by ~= 'xp' and by ~= 'earned') then return G.fail('err_generic') end
    local key, now = period .. by, os.time()
    local b = boards[key]
    if not b or now - b.at > 30 then
        save(rec)
        local rows
        if period == 'all' then
            rows = MySQL.query.await(('SELECT citizenid, name, %s AS value FROM rsg_garbage_players WHERE %s > 0 ORDER BY %s DESC, citizenid LIMIT ?'):format(by, by, by), { Config.BoardRows })
        else
            local from, to = range(period)
            rows = MySQL.query.await(('SELECT d.citizenid, p.name, SUM(d.%s) AS value FROM rsg_garbage_days d JOIN rsg_garbage_players p ON p.citizenid = d.citizenid WHERE d.day BETWEEN ? AND ? GROUP BY d.citizenid, p.name HAVING value > 0 ORDER BY value DESC, d.citizenid LIMIT ?'):format(by),
                { from, to, Config.BoardRows })
        end
        b = { at = now, rows = rows or {} }
        boards[key] = b
    end
    local out = {}
    for i, r in ipairs(b.rows) do out[i] = { name = r.name, value = math.floor(tonumber(r.value) or 0), me = r.citizenid == rec.cid } end
    return { ok = true, rows = out, prizes = G.on('prizes') and by == 'xp' and Config.Prizes[period] or nil }
end

---------------------------------------------------------------- prizes
-- Place 0 marks a period as settled, so its winners are picked once. period: 20261222 for a day, 202612 for a month.
local function settle(period, from, to, prizes)
    if MySQL.scalar.await('SELECT 1 FROM rsg_garbage_prizes WHERE period = ? AND place = 0', { period }) then return end
    if G.on('prizes') then
        local rows = MySQL.query.await('SELECT citizenid, SUM(xp) AS value FROM rsg_garbage_days WHERE day BETWEEN ? AND ? GROUP BY citizenid HAVING value >= ? ORDER BY value DESC, citizenid LIMIT ?',
            { from, to, Config.Prizes.minXp, #prizes }) or {}
        for place, r in ipairs(rows) do
            if prizes[place] > 0 then
                MySQL.query.await('INSERT IGNORE INTO rsg_garbage_prizes (period, place, citizenid, amount) VALUES (?, ?, ?, ?)', { period, place, r.citizenid, prizes[place] })
            end
        end
    end
    MySQL.query.await('INSERT IGNORE INTO rsg_garbage_prizes (period, place, paid) VALUES (?, 0, 1)', { period })
end

-- Pays what a player has won and not had yet.
local function payPrizes(src)
    local cid = core:GetCitizenId(src)
    if not cid then return end
    for _, r in ipairs(MySQL.query.await('SELECT period, place, amount FROM rsg_garbage_prizes WHERE citizenid = ? AND paid = 0', { cid }) or {}) do
        -- Marked first, so it is paid once.
        if MySQL.update.await('UPDATE rsg_garbage_prizes SET paid = 1 WHERE period = ? AND place = ? AND paid = 0', { r.period, r.place }) == 1 then
            if core:GetCitizenId(src) == cid and core:AddMoney(src, 'bank', r.amount, 'job:garbage') then
                G.notify(src, r.period > 999999 and 'prize_day' or 'prize_season', 'success', 'money', r.place, r.amount)
                if Config.LogClaims then
                    core:Log('garbage', 'prize', { src = src, title = 'Garbage leaderboard prize', level = 'success', fields = {
                        { name = 'Period', value = tostring(r.period) }, { name = 'Place', value = tostring(r.place) }, { name = 'Paid', value = '$' .. r.amount } } })
                end
            else
                MySQL.update.await('UPDATE rsg_garbage_prizes SET paid = 0 WHERE period = ? AND place = ?', { r.period, r.place })
            end
        end
    end
end

-- Every finished day and month that has scores and was not settled yet, also those from while the server was off.
function G.settleAll()
    G.saveAll()
    local day = today()
    local month = day // 100
    for _, r in ipairs(MySQL.query.await('SELECT DISTINCT day FROM rsg_garbage_days WHERE day < ? AND day NOT IN (SELECT period FROM rsg_garbage_prizes WHERE place = 0) ORDER BY day', { day }) or {}) do
        settle(r.day, r.day, r.day, Config.Prizes.day)
    end
    for _, r in ipairs(MySQL.query.await('SELECT DISTINCT day DIV 100 AS month FROM rsg_garbage_days WHERE day < ? AND day DIV 100 NOT IN (SELECT period FROM rsg_garbage_prizes WHERE place = 0) ORDER BY month', { month * 100 }) or {}) do
        settle(r.month, r.month * 100, r.month * 100 + 99, Config.Prizes.season)
    end
    -- Settled long ago: the scores can go. The prizes stay as the record of who was paid.
    MySQL.query.await('DELETE FROM rsg_garbage_days WHERE day < ?', { tonumber(os.date('%Y%m%d', os.time() - math.max(62, Config.KeepDays) * 86400)) })
    boards = {}
    for _, id in ipairs(GetPlayers()) do payPrizes(tonumber(id)) end
end

---------------------------------------------------------------- database, items and the clock
local function addItems()
    local tries = 0
    while GetResourceState('rsg-inventory') ~= 'started' and tries < 100 do Wait(200) tries = tries + 1 end
    if GetResourceState('rsg-inventory') ~= 'started' then return print('^3[rsg-garbage] rsg-inventory is not running: no finds until it is started and this resource is restarted^0') end
    Wait(1500)
    for _, f in ipairs(Config.Finds) do
        local ok, row = pcall(MySQL.scalar.await, 'SELECT name FROM rsg_items WHERE name = ?', { f.item })
        if ok and not row and f.def then
            local added, err = exports['rsg-inventory']:AddItemDefinition(f.item, f.def)
            if not added then print(('^1[rsg-garbage] item %s was not added: %s^0'):format(f.item, tostring(err))) end
        end
    end
end

CreateThread(function()
    for statement in (LoadResourceFile(GetCurrentResourceName(), 'sql/rsg-garbage.sql') or ''):gmatch('[^;]+') do
        if statement:find('%S') then MySQL.query.await(statement) end
    end
    G.loadSettings()
    G.ready = true
    CreateThread(addItems)
    local settled
    while true do
        local ok, err = pcall(function()
            if settled ~= today() then
                local day = today()
                G.settleAll()
                settled = day
            else
                G.saveAll()
            end
        end)
        if not ok then print(('^1[rsg-garbage] %s^0'):format(tostring(err))) end
        Wait(60000)
    end
end)

AddEventHandler('rsg-core:server:playerLoaded', function(src)
    if not G.ready then return end
    CreateThread(function()
        Wait(5000) -- after the loading screen
        payPrizes(src)
    end)
end)
AddEventHandler('rsg-core:server:characterDeleted', function(cid)
    for src, rec in pairs(records) do if rec.cid == cid then records[src] = nil break end end
    for _, t in ipairs({ 'players', 'days' }) do MySQL.update('DELETE FROM rsg_garbage_' .. t .. ' WHERE citizenid = ?', { cid }) end
    MySQL.update('DELETE FROM rsg_garbage_prizes WHERE citizenid = ? AND paid = 0', { cid })
end)

exports('GetLevel', function(src) local rec = G.player(tonumber(src)) return rec and G.levelOf(rec.xp) or nil end)
exports('GetStats', function(src)
    local rec = G.player(tonumber(src))
    if not rec then return nil end
    local out = { xp = rec.xp, earned = rec.earned, level = G.levelOf(rec.xp) }
    for k, v in pairs(rec.stats) do out[k] = v end
    return out
end)
