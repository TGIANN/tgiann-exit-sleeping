tgiLib.VersionCheck('tgiann-lib', '5.0.0')

-- Every sleeping ped is a record. Clients only ever see a record's numeric id (given out on this start), never the
-- citizen id: on ESX that is the player's Rockstar license. The skin is sent on request, to players near the ped.
---@type SleepApi
Sleep = {
    byId = {} --[[@as table<integer, SleepingData>]],
    byCid = {} --[[@as table<CitizenId, SleepingData>]],
    moving = {} --[[@as table<SleepingData, true>]], -- carried or in a vehicle, followed by server/tracking.lua
    loaded = false,
}

-- kept in step by Sleep.setState / Sleep.remove only
--- carrier server id -> record
---@type table<number, SleepingData>
local carriedBy = {}
--- vehicle net id -> seat -> record
---@type table<number, table<integer, SleepingData>>
local inVehicle = {}
local nextId = 0

local addEvent = "tgiann-exit-sleeping:client:add"
local stateEvent = "tgiann-exit-sleeping:client:state"
local removeEvent = "tgiann-exit-sleeping:client:remove"

-- a sleeping ped being created (the skin is read in between): true, or "cancel" when the owner logged back in meanwhile
---@type table<CitizenId, true|"cancel">
local pending = {}
--- players that got the full list for their current character
---@type table<number, true>
local snapshotSent = {}
--- GetGameTimer() of each player's last carry / vehicle action
---@type table<number, number>
local lastAction = {}
---@type table<number, { start: number, count: number }>
local skinRequests = {}
local ACTION_COOLDOWN_MS = 500
local CARRY_AGAIN_MS = 1500 -- a record that just changed state cannot be picked up yet (start / stop spam)
local CARRY_MAX_SPEED = 15.0 -- m/s; a carrier faster than this since the last check teleported or drove
--- the list for loading players, built again after a change
---@type SleepingPublic[]|nil
local listCache = nil
local SKIN_WINDOW_MS, SKIN_PER_WINDOW = 2000, 25
local SKIN_RANGE = config.pedSpawnDist + 15.0

---@param src number
---@return boolean
local function onCooldown(src)
    local now = GetGameTimer()
    if lastAction[src] and now - lastAction[src] < ACTION_COOLDOWN_MS then return true end
    lastAction[src] = now
    return false
end

---@param src number
---@return CitizenId|nil
local function getPlayerCitizenId(src)
    local player = tgiLib.getPlayer(src)
    if not player then return end
    return player:getCid()
end

---@param entity number
---@return SleepingCoords
function Sleep.entityCoords(entity)
    local coords = GetEntityCoords(entity)
    return { x = coords.x, y = coords.y, z = coords.z, w = GetEntityHeading(entity) }
end

---@param src number
---@return number|nil
local function playerPed(src)
    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    return ped
end

---What a client knows about a record
---@param rec SleepingData
---@return SleepingPublic
local function publicRecord(rec)
    return {
        id = rec.id,
        model = rec.skin.model,
        animIndex = rec.animIndex,
        coords = rec.coords,
        state = rec.state,
        carrier = rec.carrier,
        vehicle = rec.vehicle,
    }
end

---@param rec SleepingData
---@return SleepingDelta
local function stateDelta(rec)
    return { id = rec.id, state = rec.state, carrier = rec.carrier, vehicle = rec.vehicle, coords = rec.coords }
end

---@param rec SleepingData
local function unlink(rec)
    if rec.state == "carried" and carriedBy[rec.carrier] == rec then
        carriedBy[rec.carrier] = nil
    elseif rec.state == "vehicle" then
        local seats = inVehicle[rec.vehicle.netId]
        if seats and seats[rec.vehicle.seat] == rec then
            seats[rec.vehicle.seat] = nil
            if not next(seats) then inVehicle[rec.vehicle.netId] = nil end
        end
    end
    Sleep.moving[rec] = nil
end

---@param rec SleepingData
local function link(rec)
    if rec.state == "carried" then
        carriedBy[rec.carrier] = rec
        Sleep.moving[rec] = true
    elseif rec.state == "vehicle" then
        inVehicle[rec.vehicle.netId] = inVehicle[rec.vehicle.netId] or {}
        inVehicle[rec.vehicle.netId][rec.vehicle.seat] = rec
        Sleep.moving[rec] = true
    end
end

-- The saved position follows the ped: the owner logs back in where it is
---@param rec SleepingData
function Sleep.saveCoords(rec)
    SleepDb.saveCoords(rec)
    editable.updatePlayerPosition(rec.citizenId, rec.coords)
end

---The one place a record changes state: indexes, clients and (when it moved) the database follow
---@param rec SleepingData
---@param state SleepingState
---@param opts? { carrier?: number, vehicle?: SleepingVehicle, vehicleEntity?: number, coords?: SleepingCoords }
function Sleep.setState(rec, state, opts)
    opts = opts or {}
    unlink(rec)
    rec.state = state
    rec.carrier = opts.carrier
    rec.vehicle = opts.vehicle
    rec.vehicleEntity = opts.vehicleEntity
    rec.bucket = opts.carrier and GetPlayerRoutingBucket(opts.carrier)
        or opts.vehicleEntity and GetEntityRoutingBucket(opts.vehicleEntity) or nil
    rec.stateAt = GetGameTimer()
    rec.trackedAt = rec.stateAt
    if opts.coords then rec.coords = opts.coords end
    link(rec)
    listCache = nil
    TriggerClientEvent(stateEvent, -1, stateDelta(rec))
    if opts.coords then Sleep.saveCoords(rec) end
    SleepTracking.refresh()
    DebugLog("state", rec.id, state)
end

-- A new record lying on the ground
---@param citizenId CitizenId
---@param skin SleepingSkin
---@param animIndex number
---@param coords SleepingCoords
---@return SleepingData
local function addRecord(citizenId, skin, animIndex, coords)
    nextId += 1
    ---@type SleepingData
    local rec = { id = nextId, citizenId = citizenId, skin = skin, animIndex = animIndex, coords = coords, state = "ground" }
    Sleep.byId[rec.id] = rec
    Sleep.byCid[citizenId] = rec
    listCache = nil
    return rec
end

---@param rec SleepingData
function Sleep.remove(rec)
    if Sleep.byId[rec.id] ~= rec then return end
    unlink(rec)
    Sleep.byId[rec.id] = nil
    Sleep.byCid[rec.citizenId] = nil
    listCache = nil
    TriggerClientEvent(removeEvent, -1, rec.id)
    SleepDb.delete(rec.citizenId)
    SleepTracking.refresh()
    DebugLog("remove", rec.id)
end

---@param rows { citizenid: string, data: string }[]
function Sleep.loadFromDb(rows)
    for i = 1, #rows do
        local ok, data = pcall(json.decode, rows[i].data)
        if ok and type(data) == "table" and type(data.coords) == "table" and type(data.skin) == "table" then
            addRecord(rows[i].citizenid, data.skin, config.sleepAnimations[data.animIndex] and data.animIndex or 1, data.coords)
        end
    end
    Sleep.loaded = true
    DebugLog("loaded records", #rows)
end

---@param src number
local function createSleeping(src)
    local ped = playerPed(src)
    if not ped then return end

    local citizenId = getPlayerCitizenId(src)
    if not citizenId or Sleep.byCid[citizenId] or pending[citizenId] then return end

    -- read coords before any yield, the player entity is removed shortly after the drop
    local coords = Sleep.entityCoords(ped)
    if not editable.canCreateSleeping(src, citizenId, coords) then return end

    pending[citizenId] = true
    local ok, skin = pcall(editable.getPlayerSkin, citizenId)
    local cancelled = pending[citizenId] == "cancel"
    pending[citizenId] = nil
    if not ok then return lib.print.error(("could not read the skin of %s: %s"):format(citizenId, skin)) end
    if cancelled or Sleep.byCid[citizenId] then return end
    if not skin then return DebugLog("no skin found", citizenId) end

    local rec = addRecord(citizenId, skin, math.random(1, #config.sleepAnimations), coords)
    TriggerClientEvent(addEvent, -1, publicRecord(rec))
    SleepDb.save(rec)
    editable.updatePlayerPosition(citizenId, coords)
end

-- Where a carried ped is now: the carrier's spot, or nil when the carrier changed routing bucket (an interior instance)
-- or moved faster than walking since the ped was last placed (teleported, drove off). Every place that sets a carried
-- ped's final position asks this, not only the tracking pass.
---@param rec SleepingData
---@return SleepingCoords|nil
function Sleep.carrierSpot(rec)
    local ped = playerPed(rec.carrier)
    if not ped or GetPlayerRoutingBucket(rec.carrier) ~= rec.bucket then return end
    local coords = GetEntityCoords(ped)
    local reach = CARRY_MAX_SPEED * (GetGameTimer() - rec.trackedAt) / 1000 + config.maxActionDist + 2.0
    if #(coords - vector3(rec.coords.x, rec.coords.y, rec.coords.z)) > reach then return end
    return { x = coords.x, y = coords.y, z = coords.z, w = GetEntityHeading(ped) }
end

-- Creates the sleeping ped for a leaving player; wired to events in server/editable.lua
---@param src number
function Sleep.onPlayerLeft(src)
    snapshotSent[src] = nil
    lastAction[src] = nil
    skinRequests[src] = nil
    -- if the leaver was carrying someone, drop that ped where the leaver stood (or where it was last seen)
    local carried = carriedBy[src]
    if carried then Sleep.setState(carried, "ground", { coords = Sleep.carrierSpot(carried) }) end

    createSleeping(src)
end

-- Player logged out as a sleeping ped inside a vehicle; put them back into the same seat.
-- Server-authoritative: retries until the warp sticks (client may still be streaming the vehicle in).
---@param src number
---@param info SleepingVehicle
local function warpPlayerIntoVehicle(src, info)
    CreateThread(function()
        local nextWarp = 0
        local ok = pcall(lib.waitFor, function()
            local ped = playerPed(src)
            if not ped then return true end -- player left

            local veh = NetworkGetEntityFromNetworkId(info.netId)
            if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return true end

            local seatPed = GetPedInVehicleSeat(veh, info.seat)
            if seatPed == ped then return true end -- warp confirmed
            if seatPed ~= 0 then return true end   -- someone else took the seat

            local now = GetGameTimer()
            if now >= nextWarp then
                nextWarp = now + 500
                SetPedIntoVehicle(ped, veh, info.seat)
            end
        end, "wake vehicle warp timed out", 15000)
        if not ok then DebugLog("wake vehicle warp timed out", src) end
    end)
end

-- Player logged out while being carried; teleport them to the carrier's live position.
-- Retries because the framework spawn may reposition the player after our teleport.
---@param src number
---@param carrierSrc number
local function warpPlayerToCarrier(src, carrierSrc)
    CreateThread(function()
        local nextWarp = 0
        local ok = pcall(lib.waitFor, function()
            local ped = playerPed(src)
            if not ped then return true end -- player left

            local carrierPed = playerPed(carrierSrc)
            if not carrierPed then return true end -- carrier left

            local target = GetEntityCoords(carrierPed)
            if #(GetEntityCoords(ped) - target) < 10.0 then return true end -- close enough, teleport confirmed

            local now = GetGameTimer()
            if now >= nextWarp then
                nextWarp = now + 500
                SetEntityCoords(ped, target.x, target.y, target.z, false, false, false, false)
            end
        end, "carrier warp timed out", 15000)
        if not ok then DebugLog("carrier warp timed out", src) end
    end)
end

-- The list for a loading player, once per character; also wakes up (removes) their own sleeping ped.
-- Vehicle state: warp back into the seat. Carried state: teleport to the carrier.
lib.callback.register("tgiann-exit-sleeping:getSleepingList",
    ---@param source number
    function(source)
        while not Sleep.loaded do Wait(100) end
        local citizenId = getPlayerCitizenId(source)
        if not citizenId then return false end -- no character loaded yet, the client asks again
        if pending[citizenId] then pending[citizenId] = "cancel" end
        local own = Sleep.byCid[citizenId]
        if own then
            local wakeVehicle = own.state == "vehicle" and own.vehicle or nil
            local wakeCarrier = own.state == "carried" and own.carrier or nil
            Sleep.remove(own)
            if wakeVehicle then warpPlayerIntoVehicle(source, wakeVehicle) end
            if wakeCarrier then warpPlayerToCarrier(source, wakeCarrier) end
        end
        -- later changes reach the client as add / state / remove events
        if snapshotSent[source] then return end
        snapshotSent[source] = true
        if not listCache then
            listCache = {}
            for _, rec in pairs(Sleep.byId) do listCache[#listCache + 1] = publicRecord(rec) end
        end
        return listCache
    end)

---Where the record's ped is now (a carried or seated ped moves with its carrier or vehicle)
---@param rec SleepingData
---@return vector3
local function liveCoords(rec)
    if rec.state == "carried" then
        local ped = playerPed(rec.carrier)
        if ped then return GetEntityCoords(ped) end
    elseif rec.state == "vehicle" and rec.vehicleEntity and DoesEntityExist(rec.vehicleEntity) then
        return GetEntityCoords(rec.vehicleEntity)
    end
    return vector3(rec.coords.x, rec.coords.y, rec.coords.z)
end

-- The look of one sleeping ped, for a player near it; false = ask again later (too many requests or too far)
lib.callback.register("tgiann-exit-sleeping:getSkin",
    ---@param source number
    ---@param id any
    function(source, id)
        local rec = math.type(id) == "integer" and Sleep.byId[id]
        if not rec then return end
        local ped = playerPed(source)
        if not ped or #(GetEntityCoords(ped) - liveCoords(rec)) > SKIN_RANGE then return false end

        local now, window = GetGameTimer(), skinRequests[source]
        if not window or now - window.start > SKIN_WINDOW_MS then
            window = { start = now, count = 0 }
            skinRequests[source] = window
        end
        window.count += 1
        if window.count > SKIN_PER_WINDOW then return false end
        return rec.skin
    end)

RegisterNetEvent("tgiann-exit-sleeping:server:startCarry",
    ---@param id any
    function(id)
        local src = source
        if math.type(id) ~= "integer" or onCooldown(src) then return end
        local rec = Sleep.byId[id]
        if not rec or rec.state ~= "ground" or carriedBy[src] then return end
        if rec.stateAt and GetGameTimer() - rec.stateAt < CARRY_AGAIN_MS then return end

        local ped = playerPed(src)
        if not ped or GetVehiclePedIsIn(ped, false) ~= 0 then return end
        if #(GetEntityCoords(ped) - vector3(rec.coords.x, rec.coords.y, rec.coords.z)) > config.maxActionDist then return end

        Sleep.setState(rec, "carried", { carrier = src })
    end)

RegisterNetEvent("tgiann-exit-sleeping:server:stopCarry", function()
    local src = source
    local rec = carriedBy[src]
    if not rec then return end
    Sleep.setState(rec, "ground", { coords = Sleep.carrierSpot(rec) })
end)

RegisterNetEvent("tgiann-exit-sleeping:server:putInVehicle",
    ---@param vehNetId any
    ---@param seat any
    function(vehNetId, seat)
        local src = source
        if math.type(vehNetId) ~= "integer" or math.type(seat) ~= "integer" or seat < 0 or seat > 15 then return end
        if onCooldown(src) then return end

        local rec = carriedBy[src]
        if not rec then return end

        local veh = NetworkGetEntityFromNetworkId(vehNetId)
        if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return end
        if GetEntityRoutingBucket(veh) ~= rec.bucket then return end

        local ped = playerPed(src)
        if not ped or GetVehiclePedIsIn(ped, false) ~= 0 or not Sleep.carrierSpot(rec) then return end
        if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > config.maxActionDist + 2.0 then return end

        -- sleeping peds are client-local: the server only knows the seats it gave out itself
        if GetPedInVehicleSeat(veh, seat) ~= 0 then return end
        if inVehicle[vehNetId] and inVehicle[vehNetId][seat] then return end

        Sleep.setState(rec, "vehicle", {
            vehicle = { netId = vehNetId, seat = seat },
            vehicleEntity = veh,
            coords = Sleep.entityCoords(veh),
        })
    end)

RegisterNetEvent("tgiann-exit-sleeping:server:takeOut",
    ---@param vehNetId any
    function(vehNetId)
        local src = source
        if math.type(vehNetId) ~= "integer" or onCooldown(src) then return end
        if carriedBy[src] then return end

        local seats = inVehicle[vehNetId]
        local _, rec = next(seats or {})
        if not rec then return end

        local ped = playerPed(src)
        if not ped or GetPlayerRoutingBucket(src) ~= rec.bucket then return end

        -- a vehicle that is gone (or a net id given to another vehicle) leaves the ped to the tracking pass
        local veh = NetworkGetEntityFromNetworkId(vehNetId)
        if not veh or veh == 0 or veh ~= rec.vehicleEntity or not DoesEntityExist(veh) then return end
        if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > config.maxActionDist + 2.0 then return end

        -- taking out starts carrying directly
        Sleep.setState(rec, "carried", { carrier = src, coords = Sleep.entityCoords(veh) })
    end)

-- A deleted vehicle puts its sleepers on the ground where it was, without waiting for the tracking pass
AddEventHandler("entityRemoved", function(entity)
    if GetEntityType(entity) ~= 2 then return end
    local seats = inVehicle[NetworkGetNetworkIdFromEntity(entity)]
    if not seats then return end
    local coords = Sleep.entityCoords(entity)
    if coords.x == 0.0 and coords.y == 0.0 then coords = nil end -- no position any more: where it was last tracked
    ---@type SleepingData[]
    local list = {}
    for _, rec in pairs(seats) do
        if rec.vehicleEntity == entity then list[#list + 1] = rec end
    end
    for i = 1, #list do Sleep.setState(list[i], "ground", { coords = coords }) end
end)

lib.addCommand(config.testCommand.name, {
    help = "Toggle your own sleeping ped (test)",
    restricted = config.testCommand.restricted,
}, function(source)
    local citizenId = getPlayerCitizenId(source)
    if not citizenId then return end
    local own = Sleep.byCid[citizenId]
    if own then return Sleep.remove(own) end
    createSleeping(source)
end)

---@alias SleepApi typeof Sleep
