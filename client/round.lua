-- A round: the containers on the map, carrying loads to the truck, cleaning, tipping and the conveyor belt.
Round = {}
local state          -- the round as the server sees it, or nil
local blips = {}     -- [stop] = blip; 'depot' for the way back
local boxes = {}     -- [stop] = { pos, ent, own }: the container at a stop, once it was looked for
local routeTo        -- the blip the route line goes to
local carrying       -- { obj, box }: what is in the player's hands
local acting = false -- one thing at a time
local panelOn = false
local BAG, BAGWALK, BOX = 'missfbi4prepp1', 'missfbi4prepp1_garbageman', 'anim@heists@box_carry@'

local function truckOf()
    local net = state and state.truck
    if net and NetworkDoesNetworkIdExist(net) then
        local veh = NetworkGetEntityFromNetworkId(net)
        if veh ~= 0 and DoesEntityExist(veh) then return veh end
    end
end

local function placeOf(stop) return Config.Places[state.route][stop.place] end

---------------------------------------------------------------- the panel on the screen
local function panel()
    if not state or IsPauseMenuActive() then
        if panelOn then SendNUIMessage({ action = 'round' }) panelOn = false end
        return
    end
    panelOn = true
    local stage = state.stage
    if stage == 'collect' and state.carry then stage = 'carry' elseif stage == 'sort' and state.sort ~= 'open' then stage = 'wait' end
    SendNUIMessage({ action = 'round', data = { position = Config.PanelPosition, done = state.done, total = state.total, crew = state.crew,
        text = { title = L('route_' .. state.route), status = L('stage_' .. stage), containers = L('containers'), crew = L('tab_crew') } } })
end

CreateThread(function()
    local paused = false
    while true do
        Wait(500)
        if state and IsPauseMenuActive() ~= paused then
            paused = not paused
            panel()
        end
    end
end)

---------------------------------------------------------------- map
local function dropBlip(key)
    if blips[key] and DoesBlipExist(blips[key]) then RemoveBlip(blips[key]) end
    if routeTo == blips[key] then routeTo = nil end
    blips[key] = nil
end

local function addBlip(key, pos, sprite, colour, name)
    local b = AddBlipForCoord(pos.x, pos.y, pos.z)
    SetBlipSprite(b, sprite)
    SetBlipColour(b, colour)
    SetBlipScale(b, 0.75)
    Client.nameBlip(b, name)
    blips[key] = b
end

local function drawBlips()
    local want = {}
    if state and state.stage == 'collect' then
        for _, s in ipairs(state.stops) do if not s.done then want[s.id] = s end end
    end
    if state and state.stage == 'return' then want.depot = true end
    for key in pairs(blips) do if not want[key] then dropBlip(key) end end
    for key, s in pairs(want) do
        if not blips[key] then
            if key == 'depot' then addBlip(key, Config.Depot.drop, 1, 5, 'blip_tip') else addBlip(key, placeOf(s), 1, 46, 'blip_container') end
        end
    end
end

-- The route line goes to the nearest container, or back to the depot.
local function drawRoute(pos)
    local best, gap
    for key, b in pairs(blips) do
        local at = GetBlipCoords(b)
        local d = #(vector2(pos.x, pos.y) - vector2(at.x, at.y)) - (b == routeTo and 60.0 or 0.0) -- stays where it is unless another is clearly nearer
        if not gap or d < gap then best, gap = b, d end
    end
    if best == routeTo then return end
    if routeTo and DoesBlipExist(routeTo) then SetBlipRoute(routeTo, false) end
    routeTo = best
    if best then
        SetBlipRoute(best, true)
        SetBlipRouteColour(best, 46)
    end
end

---------------------------------------------------------------- containers
local function dropBox(id)
    local b = boxes[id]
    if b and b.own and DoesEntityExist(b.ent) then DeleteEntity(b.ent) end
    boxes[id] = nil
end

-- The dumpster or bin of the map nearest to the place, or one put there. Placed ones are seen by this player only; everybody in the
-- crew puts the same one at the same spot.
local function findBox(stop)
    local place = placeOf(stop)
    local at, best, gap = vector3(place.x, place.y, place.z), nil, nil
    for _, name in ipairs(Config.Containers) do
        local ent = GetClosestObjectOfType(at.x, at.y, at.z, Config.Search, joaat(name), false, false, false)
        if ent ~= 0 then
            local pos = GetEntityCoords(ent)
            local d = #(pos - at)
            if d <= Config.Search and math.abs(pos.z - at.z) < 6.0 and (not gap or d < gap) then best, gap = { pos = pos, ent = ent }, d end
        end
    end
    if best then boxes[stop.id] = best return end
    local id, model = state.id, joaat(state.route == 'housing' and Config.PlacedHome or Config.Placed)
    local beside, safe = GetSafeCoordForPed(at.x, at.y, at.z, true, 16) -- a place in the road moves to the pavement
    if place.w == 0.0 and beside and #(safe - at) < Config.Search then at = safe end
    if not Client.model(model) or not state or state.id ~= id or boxes[stop.id] then return end
    local o = CreateObject(model, at.x, at.y, at.z, false, false, false)
    SetModelAsNoLongerNeeded(model)
    if o == 0 then return end
    SetEntityHeading(o, place.w)
    PlaceObjectOnGroundProperly(o)
    FreezeEntityPosition(o, true)
    boxes[stop.id] = { pos = GetEntityCoords(o), ent = o, own = true }
end

---------------------------------------------------------------- carrying
local function loadAnim(dict)
    RequestAnimDict(dict)
    local tries = 0
    while not HasAnimDictLoaded(dict) and tries < 100 do Wait(20) tries = tries + 1 end
    return HasAnimDictLoaded(dict)
end

local function letGo(ped)
    local c = carrying
    if not c then return end
    carrying = nil
    if DoesEntityExist(c.obj) then DeleteEntity(c.obj) end
    if c.box then StopAnimTask(ped, BOX, 'idle', 2.0)
    else
        ResetPedMovementClipset(ped, 0.25)
        ResetPedWeaponMovementClipset(ped)
    end
end

-- Waits until the animation has got this far, or has taken too long.
local function animTo(ped, name, part)
    local limit = GetGameTimer() + 3000
    Wait(100)
    while GetGameTimer() < limit and IsEntityPlayingAnim(ped, BAG, name, 3) and GetEntityAnimCurrentTime(ped, BAG, name) < part do Wait(0) end
end

-- The bag animations and the way of walking are the ones of the game's own garbage men.
local function hold(kind)
    local def, ped = Config.Kinds[kind], PlayerPedId()
    local model, box = joaat(def.prop), def.carry == 'box'
    if not Client.model(model) or not loadAnim(box and BOX or BAG) then return end
    local pos = GetEntityCoords(ped)
    if not box then
        TaskPlayAnim(ped, BAG, '_bag_pickup_garbage_man', 8.0, -8.0, -1, 0, 0.0, false, false, false)
        animTo(ped, '_bag_pickup_garbage_man', 0.333)
    end
    local o = CreateObject(model, pos.x, pos.y, pos.z - 5.0, true, true, false)
    SetModelAsNoLongerNeeded(model)
    if o == 0 then return end
    SetEntityCollision(o, false, false)
    if box then
        AttachEntityToEntity(o, ped, GetPedBoneIndex(ped, 60309), 0.025, 0.08, 0.255, -145.0, 290.0, 0.0, true, true, false, false, 2, true)
        TaskPlayAnim(ped, BOX, 'idle', 6.0, -6.0, -1, 49, 0.0, false, false, false)
    else
        AttachEntityToEntity(o, ped, GetPedBoneIndex(ped, 28422), 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, true, true, false, false, 2, true)
        RequestAnimSet(BAGWALK)
        local tries = 0
        while not HasAnimSetLoaded(BAGWALK) and tries < 50 do Wait(20) tries = tries + 1 end
        if HasAnimSetLoaded(BAGWALK) then
            SetPedMovementClipset(ped, BAGWALK, 0.25)
            SetPedWeaponMovementClipset(ped, BAGWALK)
        end
    end
    carrying = { obj = o, box = box }
end

local function grab(stop, at)
    acting = true
    local ped = PlayerPedId()
    TaskTurnPedToFaceCoord(ped, at.x, at.y, at.z, 500)
    local res = Client.call('grab', state.id, stop.id)
    if res then hold(res.kind) end
    if not state or not state.carry then letGo(PlayerPedId()) end -- the round ended meanwhile
    acting = false
end

local function throw(truck)
    acting = true
    local ped = PlayerPedId()
    local id, box = state.id, carrying ~= nil and carrying.box
    TaskAchieveHeading(ped, GetEntityHeading(truck), 500)
    Wait(500)
    if box then
        TaskPlayAnim(ped, BOX, 'idle', 6.0, -6.0, -1, 49, 0.0, false, false, false)
    elseif carrying then
        TaskPlayAnim(ped, BAG, '_bag_throw_garbage_man', 8.0, -8.0, -1, 0, 0.0, false, false, false)
        animTo(ped, '_bag_throw_garbage_man', 0.391)
    end
    if not state or state.id ~= id then letGo(ped) acting = false return end
    if Client.call('throw', id) then
        letGo(ped)
        PlaySoundFrontend(-1, 'PICK_UP', 'HUD_FRONTEND_DEFAULT_SOUNDSET', true)
    else
        Wait(800)
    end
    acting = false
end

local function clean(stop)
    acting = true
    local id = state.id
    local res = Client.call('cleanStart', id, stop.id)
    if res then
        local ped, dict = PlayerPedId(), 'timetable@floyd@clean_kitchen@base'
        if loadAnim(dict) then TaskPlayAnim(ped, dict, 'base', 4.0, -4.0, -1, 1, 0.0, false, false, false) end
        local out = Client.game('clean', { seconds = res.seconds })
        Client.close()
        StopAnimTask(PlayerPedId(), dict, 'base', 2.0)
        local done = Callback.await('cleanDone', id, stop.id, out and out.clean == true or false)
        if done and done.clean then Client.notify('cleaned', 'success', done.xp or 0) else Client.notify('clean_failed', 'warn') end
    end
    acting = false
end

---------------------------------------------------------------- sorting
function Round.canSort() return state ~= nil and state.stage == 'sort' and state.sort == 'open' end

function Round.sort()
    if acting or Client.mode or not Round.canSort() then return end
    acting = true
    local id = state.id
    local res = Client.call('sortStart', id)
    if res then
        local out = Client.game('sort', { items = res.items, seconds = res.seconds })
        local answers = out and type(out.answers) == 'table' and out.answers or {}
        local done = Callback.await('sortDone', id, answers)
        Client.close()
        if done and done.ok then Client.notify('sorted', 'success', done.right, done.total) end
    end
    acting = false
end

---------------------------------------------------------------- the loops of a round
local function marker(at, z, r, g, b) DrawMarker(2, at.x, at.y, at.z + z, 0.0, 0.0, 0.0, 180.0, 0.0, 0.0, 0.4, 0.4, 0.35, r, g, b, 210, true, true, 2, false, nil, nil, false) end

local function loop(id)
    while state and state.id == id do
        local wait, ped, truck = 400, PlayerPedId(), truckOf()
        local pos, veh = GetEntityCoords(ped), GetVehiclePedIsIn(ped, false)
        drawRoute(pos)

        -- Containers are looked for once they are close enough to have loaded.
        for _, s in ipairs(state.stops) do
            local p = placeOf(s)
            local b, far = boxes[s.id], #(vector2(pos.x, pos.y) - vector2(p.x, p.y))
            if b and not DoesEntityExist(b.ent) and far > 150.0 then boxes[s.id] = nil
            elseif not b and far < 55.0 and HasCollisionLoadedAroundEntity(ped) then findBox(s) end
            if not state or state.id ~= id then return end
        end

        if carrying and (IsEntityDead(ped) or veh ~= 0 or not state.carry) and not acting then letGo(ped) end

        if veh == 0 and not IsEntityDead(ped) and not acting and not Client.mode then
            if carrying or state.carry then
                if truck then
                    local back = GetOffsetFromEntityInWorldCoords(truck, 0.0, -6.3, 0.0)
                    local gap = #(vector2(pos.x, pos.y) - vector2(back.x, back.y))
                    if gap < 60.0 then
                        wait = 0
                        marker(back, 1.0, 45, 212, 191)
                        if GetVehicleDoorAngleRatio(truck, 5) < 0.1 and gap < 15.0 then SetVehicleDoorOpen(truck, 5, false, false) end
                        DisableControlAction(0, 24, true)
                        DisableControlAction(0, 25, true)
                        DisableControlAction(0, 22, true)
                        if carrying and carrying.box and not IsEntityPlayingAnim(ped, BOX, 'idle', 3) then TaskPlayAnim(ped, BOX, 'idle', 6.0, -6.0, -1, 49, 0.0, false, false, false) end
                        if gap < 1.8 then
                            Client.help('help_throw')
                            if IsControlJustPressed(0, 38) then throw(truck) end
                        end
                    end
                end
            else
                local near, gap, box
                for _, s in ipairs(state.stops) do
                    local b = boxes[s.id]
                    if b and ((not s.done and s.left > 0 and state.stage == 'collect') or s.dirty) then
                        local d = #(pos - b.pos)
                        if d < 40.0 then
                            wait = 0
                            if s.dirty then marker(b.pos, 2.1, 251, 146, 60) else marker(b.pos, 2.1, 250, 204, 21) end
                            if not gap or d < gap then near, gap, box = s, d, b end
                        end
                    end
                end
                if near and gap < 2.6 then
                    Client.help(near.dirty and 'help_clean' or 'help_grab')
                    if IsControlJustPressed(0, 38) then if near.dirty then clean(near) else grab(near, box.pos) end end
                end
            end
        end

        -- Tipping the load at the depot.
        if state and state.stage == 'return' and truck and veh == truck and GetPedInVehicleSeat(truck, -1) == ped then
            local d = Config.Depot.drop
            local gap = #(vector2(pos.x, pos.y) - vector2(d.x, d.y))
            if gap < 80.0 then
                wait = 0
                DrawMarker(1, d.x, d.y, d.z - 0.5, 0.0, 0.0, 0.0, 0.0, 0.0, 0.0, 6.0, 6.0, 1.5, 45, 212, 191, 120, false, false, 2, false, nil, nil, false)
                if gap < Config.DropRadius then
                    if GetEntitySpeed(truck) < 2.0 then
                        Client.help('help_tip')
                        if IsControlJustPressed(0, 38) and not Client.call('tip', id) then Wait(1000) end
                    else
                        Client.help('help_slow')
                    end
                end
            end
        end
        Wait(wait)
    end
end

local function stop(truck)
    for key in pairs(blips) do dropBlip(key) end
    for id in pairs(boxes) do dropBox(id) end
    local ped = PlayerPedId()
    letGo(ped)
    if truck and IsPedInVehicle(ped, truck, false) then TaskLeaveVehicle(ped, truck, 0) end
end

RegisterNetEvent('rsg-garbage:client:round', function(new)
    local old, truck = state, truckOf()
    if not new or not old or new.id ~= old.id then
        if old then
            state = nil
            stop(truck)
        end
    elseif new.stage == 'sort' and old.stage ~= 'sort' and truck and IsPedInVehicle(PlayerPedId(), truck, false) then
        TaskLeaveVehicle(PlayerPedId(), truck, 0) -- the load is tipped and the truck goes away
    end
    state = new or nil
    if state then
        local open = {}
        for _, s in ipairs(state.stops) do open[s.id] = true end
        for id in pairs(boxes) do if not open[id] then dropBox(id) end end
        if not old or old.id ~= state.id then CreateThread(function() loop(new.id) end) end
    end
    drawBlips()
    panel()
end)

---------------------------------------------------------------- engine
-- The truck is made by the server and the game does not always start its engine by itself, so it is started here: when the driver
-- sits down, and when they accelerate with the engine off. An empty or wrecked truck stays off.
CreateThread(function()
    local tries = 0
    while true do
        local wait, veh = 500, truckOf()
        if veh and GetPedInVehicleSeat(veh, -1) == PlayerPedId() then
            wait = 200
            if GetVehicleDoorAngleRatio(veh, 5) > 0.1 then SetVehicleDoorShut(veh, 5, false) end
            if GetIsVehicleEngineRunning(veh) then
                tries = 15 -- started; from now on the driver may switch it off
            elseif tries < 15 or IsControlPressed(0, 71) then -- 71: accelerate
                tries = tries + 1
                local fuel = tonumber(Entity(veh).state.fuel)
                if not (fuel and fuel <= 0) and GetVehicleEngineHealth(veh) > 0 then
                    SetVehicleNeedsToBeHotwired(veh, false)
                    SetVehicleUndriveable(veh, false)
                    SetVehicleEngineOn(veh, true, false, false)
                end
            end
        else
            tries = 0
        end
        Wait(wait)
    end
end)

exports('IsOnRound', function() return state ~= nil end)

AddEventHandler('onResourceStop', function(res)
    if res == GetCurrentResourceName() then stop() end
end)
