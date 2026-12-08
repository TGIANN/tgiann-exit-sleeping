tgiLib.VersionCheck('tgiann-lib', '5.0.0')

Sleep = {
    list = {}, ---@type table<CitizenId, SleepingData>
    loaded = false,
}

local upsertEvent = "tgiann-exit-sleeping:client:upsert"
local removeEvent = "tgiann-exit-sleeping:client:remove"

-- a sleeping ped being created (the skin is read in between): true, or "cancel" when the owner logged back in meanwhile
local pending = {} ---@type table<CitizenId, true|"cancel">
local snapshotSent = {} ---@type table<number, true> players that got the full list for their current character
local lastAction = {} ---@type table<number, number> GetGameTimer() of each player's last carry / vehicle action
local ACTION_COOLDOWN_MS = 500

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

-- Broadcasts the record to every client and persists it (database + framework position)
---@param rec SleepingData
function Sleep.upsert(rec)
    TriggerClientEvent(upsertEvent, -1, rec)
    SleepDb.save(rec)
    editable.updatePlayerPosition(rec.citizenId, rec.coords)
    DebugLog("upsert", rec.citizenId, rec.state)
end

---@param citizenId CitizenId
function Sleep.remove(citizenId)
    local rec = Sleep.list[citizenId]
    if not rec then return end
    Sleep.list[citizenId] = nil
    TriggerClientEvent(removeEvent, -1, citizenId)
    SleepDb.delete(citizenId)
    DebugLog("remove", citizenId)
end

---@param rows { citizenid: string, data: string }[]
function Sleep.loadFromDb(rows)
    for i = 1, #rows do
        local ok, data = pcall(json.decode, rows[i].data)
        if ok and type(data) == "table" and data.coords then
            data.citizenId = rows[i].citizenid
            data.state = "ground"
            data.carrier = nil
            data.vehicle = nil
            Sleep.list[data.citizenId] = data
        end
    end
    Sleep.loaded = true
    DebugLog("loaded records", #rows)
end

---@param src number
---@return SleepingData|nil
function Sleep.getCarriedBy(src)
    for _, rec in pairs(Sleep.list) do
        if rec.state == "carried" and rec.carrier == src then return rec end
    end
end

-- Drops the record back to the ground at the given (or last known) coords
---@param rec SleepingData
---@param coords? SleepingCoords
function Sleep.toGround(rec, coords)
    rec.state = "ground"
    rec.carrier = nil
    rec.vehicle = nil
    if coords then rec.coords = coords end
    Sleep.upsert(rec)
end

---@param src number
local function createSleeping(src)
    local playerPed = GetPlayerPed(src)
    if not playerPed or playerPed == 0 or not DoesEntityExist(playerPed) then return end

    local citizenId = getPlayerCitizenId(src)
    if not citizenId or Sleep.list[citizenId] or pending[citizenId] then return end

    -- read coords before any yield, the player entity is removed shortly after the drop
    local coords = Sleep.entityCoords(playerPed)
    if not editable.canCreateSleeping(src, citizenId, coords) then return end

    pending[citizenId] = true
    local ok, skin = pcall(editable.getPlayerSkin, citizenId)
    local cancelled = pending[citizenId] == "cancel"
    pending[citizenId] = nil
    if not ok then return lib.print.error(("could not read the skin of %s: %s"):format(citizenId, skin)) end
    if cancelled or Sleep.list[citizenId] then return end
    if not skin then return DebugLog("no skin found", citizenId) end

    ---@type SleepingData
    local rec = {
        citizenId = citizenId,
        skin = skin,
        animIndex = math.random(1, #config.sleepAnimations),
        coords = coords,
        state = "ground",
    }
    Sleep.list[citizenId] = rec
    Sleep.upsert(rec)
end

-- Creates the sleeping ped for a leaving player; wired to events in server/editable.lua
---@param src number
function Sleep.onPlayerLeft(src)
    snapshotSent[src] = nil
    lastAction[src] = nil
    -- if the leaver was carrying someone, drop that ped where the leaver stood
    local carriedRec = Sleep.getCarriedBy(src)
    if carriedRec then
        local ped = GetPlayerPed(src)
        local coords = ped and ped ~= 0 and DoesEntityExist(ped) and Sleep.entityCoords(ped) or nil
        Sleep.toGround(carriedRec, coords)
    end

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
            local ped = GetPlayerPed(src)
            if not ped or ped == 0 or not DoesEntityExist(ped) then return true end -- player left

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
            local ped = GetPlayerPed(src)
            if not ped or ped == 0 or not DoesEntityExist(ped) then return true end -- player left

            local carrierPed = GetPlayerPed(carrierSrc)
            if not carrierPed or carrierPed == 0 or not DoesEntityExist(carrierPed) then return true end -- carrier left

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

-- Full snapshot for a loading player; also wakes up (removes) their own sleeping ped.
-- Vehicle state: warp back into the seat. Carried state: teleport to the carrier.
lib.callback.register("tgiann-exit-sleeping:getSleepingList", function(source)
    while not Sleep.loaded do Wait(100) end
    local citizenId = getPlayerCitizenId(source)
    if not citizenId then return end -- no character loaded yet
    if pending[citizenId] then pending[citizenId] = "cancel" end
    local rec = Sleep.list[citizenId]
    local wakeVehicle = rec and rec.state == "vehicle" and rec.vehicle or nil
    local wakeCarrier = rec and rec.state == "carried" and rec.carrier or nil
    Sleep.remove(citizenId)
    if wakeVehicle then warpPlayerIntoVehicle(source, wakeVehicle) end
    if wakeCarrier then warpPlayerToCarrier(source, wakeCarrier) end
    -- once per character: later changes reach the client as upsert / remove events
    if snapshotSent[source] then return end
    snapshotSent[source] = true
    return Sleep.list
end)

RegisterNetEvent("tgiann-exit-sleeping:server:startCarry", function(citizenId)
    local src = source
    if onCooldown(src) then return end
    local rec = Sleep.list[citizenId]
    if not rec or rec.state ~= "ground" then return end
    if Sleep.getCarriedBy(src) then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    if #(GetEntityCoords(ped) - vector3(rec.coords.x, rec.coords.y, rec.coords.z)) > config.maxActionDist then return end

    rec.state = "carried"
    rec.carrier = src
    rec.vehicle = nil
    Sleep.upsert(rec)
end)

RegisterNetEvent("tgiann-exit-sleeping:server:stopCarry", function()
    local src = source
    local rec = Sleep.getCarriedBy(src)
    if not rec then return end

    local ped = GetPlayerPed(src)
    local coords = ped and ped ~= 0 and DoesEntityExist(ped) and Sleep.entityCoords(ped) or nil
    Sleep.toGround(rec, coords)
end)

RegisterNetEvent("tgiann-exit-sleeping:server:putInVehicle", function(vehNetId, seat)
    local src = source
    if math.type(vehNetId) ~= "integer" or math.type(seat) ~= "integer" or seat < 0 or seat > 15 then return end
    if onCooldown(src) then return end

    local rec = Sleep.getCarriedBy(src)
    if not rec then return end

    local veh = NetworkGetEntityFromNetworkId(vehNetId)
    if not veh or veh == 0 or not DoesEntityExist(veh) or GetEntityType(veh) ~= 2 then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end
    if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > config.maxActionDist + 2.0 then return end

    if GetPedInVehicleSeat(veh, seat) ~= 0 then return end
    for _, other in pairs(Sleep.list) do -- sleeping peds are client-local, the server can only see them in its own records
        if other ~= rec and other.state == "vehicle" and other.vehicle.netId == vehNetId and other.vehicle.seat == seat then return end
    end

    rec.state = "vehicle"
    rec.carrier = nil
    rec.vehicle = { netId = vehNetId, seat = seat }
    rec.coords = Sleep.entityCoords(veh)
    Sleep.upsert(rec)
end)

RegisterNetEvent("tgiann-exit-sleeping:server:takeOut", function(vehNetId)
    local src = source
    if math.type(vehNetId) ~= "integer" then return end
    if onCooldown(src) then return end
    if Sleep.getCarriedBy(src) then return end

    local rec
    for _, r in pairs(Sleep.list) do
        if r.state == "vehicle" and r.vehicle.netId == vehNetId then
            rec = r
            break
        end
    end
    if not rec then return end

    local ped = GetPlayerPed(src)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end

    -- a vehicle that is gone leaves the ped to the tracking loop, which puts it on the ground
    local veh = NetworkGetEntityFromNetworkId(vehNetId)
    if not veh or veh == 0 or not DoesEntityExist(veh) then return end
    if #(GetEntityCoords(ped) - GetEntityCoords(veh)) > config.maxActionDist + 2.0 then return end
    rec.coords = Sleep.entityCoords(veh)

    -- taking out starts carrying directly
    rec.state = "carried"
    rec.carrier = src
    rec.vehicle = nil
    Sleep.upsert(rec)
end)

lib.addCommand(config.testCommand.name, {
    help = "Toggle your own sleeping ped (test)",
    restricted = config.testCommand.restricted,
}, function(source)
    local citizenId = getPlayerCitizenId(source)
    if not citizenId then return end
    if Sleep.list[citizenId] then return Sleep.remove(citizenId) end
    createSleeping(source)
end)
