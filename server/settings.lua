-- Settings that staff change in the admin panel. They start with the values of shared/config.lua; what was changed is in the database.
Garbage = { set = {}, ready = false }
local defs, order = {}, {}

local function define(key, value, min, max, bool)
    if type(value) == 'boolean' then value, bool, min, max = value and 1 or 0, true, 0, 1 end
    defs[key] = { default = math.floor(value), min = min, max = max, bool = bool }
    order[#order + 1] = key
    Garbage.set[key] = defs[key].default
end

define('hiring', Config.OpenHiring)
define('prizes', Config.PrizesOn)
define('share', Config.CrewShare)
define('crewMax', Config.CrewMax, 1, 4)
define('xpRate', Config.XpRate, 0, 1000)
define('lootChance', Config.LootChance, 0, 100)
define('dirtyChance', Config.DirtyChance, 0, 100)
define('sortSeconds', Config.SortSeconds, 20, 180)

Garbage.routes = {}
for _, r in ipairs(Config.Routes) do
    Garbage.routes[r.id] = r
    define('on:' .. r.id, true)
    define('level:' .. r.id, r.level, 1, 1000)
    define('stops:' .. r.id, r.stops, 1, 30)
    define('pay:' .. r.id, r.pay, 0, 10000)
end

function Garbage.on(key) return Garbage.set[key] == 1 end

function Garbage.loadSettings()
    for _, row in ipairs(MySQL.query.await('SELECT name, value FROM rsg_garbage_settings') or {}) do
        local d = defs[row.name]
        if d then Garbage.set[row.name] = math.max(d.min, math.min(d.max, math.floor(tonumber(row.value) or d.default))) end
    end
end

-- { general = { { key, value, min, max, bool } }, routes = { { id, on, level, stops, pay } } }
function Garbage.settingsView()
    local general, routes = {}, {}
    for _, key in ipairs(order) do
        if not key:find(':', 1, true) then
            local d = defs[key]
            general[#general + 1] = { key = key, value = Garbage.set[key], min = d.min, max = d.max, bool = d.bool or false, changed = Garbage.set[key] ~= d.default }
        end
    end
    for i, r in ipairs(Config.Routes) do
        routes[i] = { id = r.id }
        for _, k in ipairs({ 'on', 'level', 'stops', 'pay' }) do routes[i][k] = Garbage.set[k .. ':' .. r.id] end
    end
    return { ok = true, general = general, routes = routes }
end

local function staff(src) return IsPlayerAceAllowed(src, Config.Ace) end

Callback.register('adminOpen', function(src)
    if not Garbage.ready or not staff(src) then return { ok = false, err = 'err_access' } end
    return Garbage.settingsView()
end)

Callback.register('adminSet', function(src, data)
    if not Garbage.ready or not staff(src) then return { ok = false, err = 'err_access' } end
    local key = type(data) == 'table' and data.key
    local d = type(key) == 'string' and defs[key]
    local value = d and math.tointeger(tonumber(data.value))
    if not value or value < d.min or value > d.max then return { ok = false, err = 'err_value' } end
    local old = Garbage.set[key]
    if value ~= old then
        if value == d.default then MySQL.query.await('DELETE FROM rsg_garbage_settings WHERE name = ?', { key })
        else MySQL.query.await('INSERT INTO rsg_garbage_settings (name, value) VALUES (?, ?) ON DUPLICATE KEY UPDATE value = VALUES(value)', { key, value }) end
        Garbage.set[key] = value
        if Config.LogAdmin then
            exports['rsg-core']:Log('garbage', 'setting', { src = src, title = 'Garbage job setting changed', level = 'admin', fields = {
                { name = 'Setting', value = key }, { name = 'From', value = tostring(old) }, { name = 'To', value = tostring(value) } } })
        end
    end
    local out = Garbage.settingsView()
    out.msg = L('saved')
    return out
end)
