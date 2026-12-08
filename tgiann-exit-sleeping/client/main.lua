client = {
    records = {}, ---@type table<CitizenId, SleepingClientRecord>
    vehicleSleepers = {}, ---@type table<number, CitizenId> vehicle netId -> sleeping citizen id
    synced = false,
}

---@param data SleepingData
local function upsertRecord(data)
    local rec = client.records[data.citizenId]
    if rec then
        -- delete the current ped; the maintenance loop respawns it in the new state.
        -- one single spawn path for every state = no half-applied transitions
        pedUtil.delete(rec)
        if rec.data.state == "vehicle" then client.vehicleSleepers[rec.data.vehicle.netId] = nil end
        rec.data = data
        rec.broken = nil
    else
        rec = { data = data }
        client.records[data.citizenId] = rec
    end
    if data.state == "vehicle" then client.vehicleSleepers[data.vehicle.netId] = data.citizenId end
    carry.evaluate(data.citizenId, data)
end

---@param citizenId CitizenId
local function removeRecord(citizenId)
    local rec = client.records[citizenId]
    if not rec then return end
    pedUtil.delete(rec)
    if rec.data.state == "vehicle" then client.vehicleSleepers[rec.data.vehicle.netId] = nil end
    client.records[citizenId] = nil
    carry.evaluate(citizenId, nil)
end

RegisterNetEvent("tgiann-exit-sleeping:client:upsert", function(data)
    upsertRecord(data)
end)

RegisterNetEvent("tgiann-exit-sleeping:client:remove", function(citizenId)
    removeRecord(citizenId)
end)

local function syncFull()
    local list = lib.callback.await("tgiann-exit-sleeping:getSleepingList", false)
    if type(list) ~= "table" then return end
    for citizenId in pairs(client.records) do
        if not list[citizenId] then removeRecord(citizenId) end
    end
    for _, data in pairs(list) do upsertRecord(data) end
    client.synced = true
    DebugLog("synced full list")
end

if config.playerLoaded == "auto" then
    OnPlayerLoaded(syncFull)
end

exports("PlayerLoaded", syncFull)

-- Resolves where the record's ped should currently be and which entity it depends on.
-- Returns nil when the ped cannot be rendered on this client (carrier/vehicle not streamed in).
---@param rec SleepingClientRecord
---@return vector3|nil anchor, number|nil parentEntity
local function resolveRecord(rec)
    local data = rec.data
    if data.state == "ground" then
        return vector3(data.coords.x, data.coords.y, data.coords.z), nil
    elseif data.state == "carried" then
        local carrierPed
        if data.carrier == cache.serverId then
            carrierPed = cache.ped
        else
            local playerIdx = GetPlayerFromServerId(data.carrier)
            if playerIdx == -1 then return end
            carrierPed = GetPlayerPed(playerIdx)
        end
        if not carrierPed or carrierPed == 0 or not DoesEntityExist(carrierPed) then return end
        return GetEntityCoords(carrierPed), carrierPed
    else -- vehicle
        if not NetworkDoesEntityExistWithNetworkId(data.vehicle.netId) then return end
        local veh = NetworkGetEntityFromNetworkId(data.vehicle.netId)
        if not veh or veh == 0 or not DoesEntityExist(veh) then return end
        return GetEntityCoords(veh), veh
    end
end

-- Checks that an existing ped is still correctly bound to its parent
-- (attach can break on carrier model change, seats can be lost on vehicle repair scripts etc.)
---@param rec SleepingClientRecord
---@param parentEntity? number
---@return boolean
local function isPedStateValid(rec, parentEntity)
    local state = rec.data.state
    if state == "carried" then
        return parentEntity ~= nil and IsEntityAttachedToEntity(rec.ped, parentEntity)
    elseif state == "vehicle" then
        return parentEntity ~= nil and GetPedInVehicleSeat(parentEntity, rec.data.vehicle.seat) == rec.ped
    end
    return true
end

CreateThread(function()
    while true do
        Wait(500)
        local myCoords = GetEntityCoords(cache.ped)
        local canRender = editable.canRenderPeds()

        -- spawning yields (model, anim dict) and records may change meanwhile, so spawn after the walk
        local toSpawn = {}
        for _, rec in pairs(client.records) do
            local anchor, parentEntity = resolveRecord(rec)
            local shouldExist = canRender and anchor ~= nil and not rec.broken and #(anchor - myCoords) < config.pedSpawnDist
            local pedExists = rec.ped ~= nil and DoesEntityExist(rec.ped)

            if shouldExist and (not pedExists or not isPedStateValid(rec, parentEntity)) then
                pedUtil.delete(rec)
                toSpawn[#toSpawn + 1] = { rec = rec, parent = parentEntity }
            elseif rec.ped and not shouldExist then
                pedUtil.delete(rec)
            end
        end
        for i = 1, #toSpawn do
            local rec = toSpawn[i].rec
            if client.records[rec.data.citizenId] == rec then
                local ok, err = pcall(pedUtil.spawn, rec, toSpawn[i].parent)
                if not ok then
                    rec.broken = true
                    pedUtil.delete(rec)
                    lib.print.error(("could not spawn the sleeping ped of %s: %s"):format(rec.data.citizenId, err))
                end
            end
        end
    end
end)

-- entering/leaving a vehicle flips collision on every already-rendered ground ped;
-- peds streaming in afterwards get the right state from pedUtil.spawn
lib.onCache("vehicle", function()
    for _, rec in pairs(client.records) do
        pedUtil.refreshCollision(rec)
    end
end)

AddEventHandler("onResourceStop", function(resourceName)
    if resourceName ~= cache.resource then return end
    for _, rec in pairs(client.records) do
        pedUtil.delete(rec)
    end
    carry.cleanup()
end)
