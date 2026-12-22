-- The depot worker, the panel, the admin panel and everything that uses the mouse. The server decides everything; this only asks.
Client = { mode = nil } -- mode: 'panel', 'admin', 'sort' or 'clean' while the page has the mouse
local player = GetResourceState('rsg-core') == 'started' and exports['rsg-core']:GetPlayerData() or nil
local labels = LocaleTable()
local depot = vector3(Config.Depot.npc.x, Config.Depot.npc.y, Config.Depot.npc.z + 1.0)
local npc, zone
local opening, typing, waiting = false, false, nil

AddEventHandler('rsg-core:client:dataChanged', function(data)
    player = data
    if not data then Client.close() end
end)

function Client.notify(key, kind, ...) exports['rsg-core']:Notify({ description = L(key, ...), type = kind or 'info', icon = 'briefcase' }) end
function Client.help(key)
    BeginTextCommandDisplayHelp('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandDisplayHelp(0, false, true, -1)
end
function Client.call(name, ...)
    local res = Callback.await(name, ...)
    if not res or not res.ok then Client.notify(res and res.err or 'err_generic', 'error') return end
    return res
end
function Client.model(model)
    if not IsModelInCdimage(model) then return false end
    RequestModel(model)
    local tries = 0
    while not HasModelLoaded(model) and tries < 100 do Wait(20) tries = tries + 1 end
    return HasModelLoaded(model)
end
function Client.nameBlip(blip, key)
    BeginTextCommandSetBlipName('STRING')
    AddTextComponentSubstringPlayerName(L(key))
    EndTextCommandSetBlipName(blip)
end

local function hired() return player ~= nil and type(player.jobs) == 'table' and player.jobs[Config.Job] ~= nil end
local function useTarget() return Config.UseTarget and GetResourceState('rsg-target') == 'started' end

---------------------------------------------------------------- the page and the mouse
-- Keeps push-to-talk working while the page has the mouse: the game ignores every other control meanwhile.
local function hold(mode)
    Client.mode = mode
    SetNuiFocus(true, true)
    SetNuiFocusKeepInput(true)
    CreateThread(function()
        while Client.mode == mode do
            DisableAllControlActions(0)
            EnableControlAction(0, 249, true)
            if IsEntityDead(PlayerPedId()) then Client.close() end
            Wait(0)
        end
    end)
end

function Client.close()
    if not Client.mode then return end
    Client.mode, typing = nil, false
    SetNuiFocusKeepInput(false)
    SetNuiFocus(false, false)
    SendNUIMessage({ action = 'hide' })
    if waiting then waiting:resolve(false) waiting = nil end
end

local function canOpen()
    local ped = PlayerPedId()
    return not opening and not Client.mode and not IsEntityDead(ped) and not IsPedInAnyVehicle(ped, false) and not IsPauseMenuActive()
end

local function openPage(name, mode)
    if not canOpen() then return end
    opening = true
    local res = Client.call(name)
    opening = false
    if not res or Client.mode then return end
    hold(mode)
    SendNUIMessage({ action = 'show', view = mode, labels = labels, data = res })
end

-- Runs one of the two mouse games and waits for what the player did: false when it was broken off.
function Client.game(mode, data)
    if not canOpen() then return false end
    waiting = promise.new()
    local p = waiting
    hold(mode)
    SendNUIMessage({ action = 'show', view = mode, labels = labels, data = data })
    return Citizen.Await(p)
end

local allowed = {
    panel = { panel = true, hire = true, invite = true, join = true, leave = true, kick = true, start = true, claim = true, sell = true, board = true },
    admin = { adminSet = true },
}
RegisterNUICallback('rpc', function(data, cb)
    if type(data) ~= 'table' or not allowed[Client.mode] or not allowed[Client.mode][data.name] then return cb({ ok = false, err = 'err_generic' }) end
    local res = Callback.await(data.name, type(data.data) == 'table' and data.data or {}) or { ok = false, err = 'err_generic' }
    cb(res)
    if res.started then Client.close() end
end)
RegisterNUICallback('close', function(_, cb) cb({}) Client.close() end)
RegisterNUICallback('gameDone', function(data, cb)
    cb({})
    if not waiting then return end
    local p = waiting
    waiting = nil
    p:resolve(type(data) == 'table' and data or false)
end)
-- While a text box has the cursor the game gets no keys, so typing digits cannot use the hotbar.
RegisterNUICallback('typing', function(data, cb)
    cb({})
    typing = data and data.on == true
    if Client.mode then SetNuiFocusKeepInput(not typing) end
end)

RegisterNetEvent('rsg-garbage:client:refresh', function()
    if Client.mode ~= 'panel' or typing then return end
    local res = Callback.await('panel')
    if Client.mode ~= 'panel' then return end
    if res and res.ok then SendNUIMessage({ action = 'data', data = res }) end
end)

---------------------------------------------------------------- the depot worker
local function openPanel() CreateThread(function() openPage('panel', 'panel') end) end
local function sort() CreateThread(function() Round.sort() end) end

local function options()
    local dist = Config.Distance
    return {
        { name = 'garbage_sort', label = L('target_sort'), icon = 'fa-solid fa-recycle', distance = dist, canInteract = function() return Round.canSort() end, onSelect = sort },
        { name = 'garbage_open', label = L('target_open'), icon = 'fa-solid fa-trash', distance = dist, onSelect = openPanel },
    }
end

local function removeZone()
    if zone and GetResourceState('rsg-target') == 'started' then exports['rsg-target']:removeZone(zone) end
    zone = nil
end

-- An invisible spot, for Config.Npc = false or when the worker cannot be made.
local function addZone()
    if zone or not useTarget() then return end
    zone = exports['rsg-target']:addSphereZone({ coords = depot, radius = 1.3, name = 'rsg-garbage:depot', options = options() })
end

local function removeNpc()
    local n = npc
    if not n then return end
    npc = nil
    if n.target and GetResourceState('rsg-target') == 'started' then exports['rsg-target']:removeLocalEntity(n.ped, { 'garbage_sort', 'garbage_open' }) end
    if DoesEntityExist(n.ped) then DeleteEntity(n.ped) end
end

local function makeNpc()
    local model, s = joaat(Config.Npc.Model), Config.Depot.npc
    if not Client.model(model) then return end
    local ped = CreatePed(26, model, s.x, s.y, s.z, s.w, false, false)
    SetModelAsNoLongerNeeded(model)
    if ped == 0 then return end
    SetEntityAsMissionEntity(ped, true, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    SetEntityInvincible(ped, true)
    SetPedCanRagdoll(ped, false)
    FreezeEntityPosition(ped, true)
    if Config.Npc.Scenario then TaskStartScenarioInPlace(ped, Config.Npc.Scenario, 0, true) end
    npc = { ped = ped }
end

CreateThread(function()
    while true do
        if not Config.Npc then
            addZone()
        else
            local close = #(GetEntityCoords(PlayerPedId()) - depot) < Config.Npc.Range
            if npc and (not close or not DoesEntityExist(npc.ped)) then removeNpc() end
            if close and not npc then makeNpc() end
            if npc then
                removeZone()
                if not npc.target and useTarget() then
                    npc.target = true
                    exports['rsg-target']:addLocalEntity(npc.ped, options())
                end
            elseif close then
                addZone()
            end
        end
        Wait(1000)
    end
end)
-- A restarted rsg-target has forgotten everything; the loop above adds it again.
AddEventHandler('onClientResourceStart', function(res)
    if res ~= 'rsg-target' then return end
    zone = nil
    if npc then npc.target = nil end
end)

---------------------------------------------------------------- map icon, and the marker used without rsg-target
CreateThread(function()
    if Config.Blip then
        local b = AddBlipForCoord(depot.x, depot.y, depot.z)
        SetBlipSprite(b, Config.Blip.sprite)
        SetBlipColour(b, Config.Blip.colour)
        SetBlipScale(b, Config.Blip.scale)
        SetBlipAsShortRange(b, true)
        Client.nameBlip(b, 'blip_depot')
    end
    while true do
        local wait, ped = 1000, PlayerPedId()
        if not useTarget() and not Client.mode then
            local gap = #(GetEntityCoords(ped) - depot)
            if gap < 20.0 and not IsPedInAnyVehicle(ped, false) then
                wait = 0
                DrawMarker(1, depot.x, depot.y, depot.z - 1.0, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 1.2, 1.2, 0.6, 45, 212, 191, 140, false, false, 2, false, nil, nil, false)
                if gap < Config.Distance then
                    Client.help(Round.canSort() and 'prompt_sort' or hired() and 'prompt_open' or 'prompt_hire')
                    if IsControlJustPressed(0, 38) then if Round.canSort() then sort() else openPanel() end end
                end
            end
        end
        Wait(wait)
    end
end)

---------------------------------------------------------------- commands
if Config.AdminCommand then RegisterCommand(Config.AdminCommand, function() openPage('adminOpen', 'admin') end, false) end
if Config.JoinCommand then RegisterCommand(Config.JoinCommand, function() Client.call('join') end, false) end
if Config.QuitCommand then RegisterCommand(Config.QuitCommand, function() Client.call('leave') end, false) end

AddEventHandler('onResourceStop', function(res)
    if res ~= GetCurrentResourceName() then return end
    Client.close()
    removeNpc()
    removeZone()
end)
