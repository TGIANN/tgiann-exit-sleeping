-- Ground records sit in square cells as big as the spawn distance: a pass only looks at the 3 x 3 cells around the
-- player, so thousands of sleepers elsewhere (or bunched in one district) cost nothing.
local CELL = config.pedSpawnDist
---@type table<integer, table<integer, SleepingClientRecord>>
local cells = {}
-- a ped that lost its seat or its carrier (a player took the seat, the model has no such seat) is made again this late
local RESPAWN_MS = 5000

local loopRunning = false
local ensureLoop

---@param x number
---@param y number
---@return integer
local function cellKey(x, y)
    return math.floor(x / CELL) * 65536 + math.floor(y / CELL)
end

---@param rec SleepingClientRecord
local function place(rec)
    local data = rec.data
    if data.state == "ground" then
        local key = cellKey(data.coords.x, data.coords.y)
        cells[key] = cells[key] or {}
        cells[key][data.id] = rec
        rec.cell = key
    else
        client.moving[data.id] = rec
        if data.state == "vehicle" then
            local netId = data.vehicle.netId
            client.vehicleSleepers[netId] = client.vehicleSleepers[netId] or {}
            client.vehicleSleepers[netId][data.id] = true
        end
    end
end

---@param rec SleepingClientRecord
local function unplace(rec)
    local data = rec.data
    if rec.cell then
        local cell = cells[rec.cell]
        cell[data.id] = nil
        if not next(cell) then cells[rec.cell] = nil end
        rec.cell = nil
    end
    client.moving[data.id] = nil
    if data.state == "vehicle" then
        local sleepers = client.vehicleSleepers[data.vehicle.netId]
        if sleepers then
            sleepers[data.id] = nil
            if not next(sleepers) then client.vehicleSleepers[data.vehicle.netId] = nil end
        end
    end
end

---@param id integer
local function removeRecord(id)
    local rec = client.records[id]
    if not rec then return end
    unplace(rec)
    pedUtil.delete(rec)
    client.records[id] = nil
    carry.evaluate(id, nil)
end

---@param data SleepingPublic
local function addRecord(data)
    removeRecord(data.id)
    local rec = { data = data, gen = 0 }
    client.records[data.id] = rec
    place(rec)
    carry.evaluate(data.id, data)
    ensureLoop()
end

---@param a SleepingPublic|SleepingDelta
---@param b SleepingPublic|SleepingDelta
---@return boolean
local function sameState(a, b)
    if a.state ~= b.state or a.carrier ~= b.carrier then return false end
    if (a.vehicle == nil) ~= (b.vehicle == nil) then return false end
    if a.vehicle and (a.vehicle.netId ~= b.vehicle.netId or a.vehicle.seat ~= b.vehicle.seat) then return false end
    local ca, cb = a.coords, b.coords
    return ca.x == cb.x and ca.y == cb.y and ca.z == cb.z and ca.w == cb.w
end

-- A state change of a known record; one sent before the list arrived is dropped, the list carries it
---@param delta SleepingDelta|SleepingPublic
local function applyState(delta)
    local rec = client.records[delta.id]
    if not rec or sameState(rec.data, delta) then return end
    -- one spawn path for every state: the ped is made again in the new state by the pass
    pedUtil.delete(rec)
    unplace(rec)
    rec.data.state = delta.state
    rec.data.carrier = delta.carrier
    rec.data.vehicle = delta.vehicle
    rec.data.coords = delta.coords
    rec.gen += 1 -- a spawn waiting for its model gives up
    rec.broken = nil
    rec.retryAt = nil
    place(rec)
    carry.evaluate(delta.id, rec.data)
    ensureLoop()
end

RegisterNetEvent("tgiann-exit-sleeping:client:add",
    ---@param data SleepingPublic
    function(data)
        if type(source) ~= "number" then return end
        addRecord(data)
    end)

RegisterNetEvent("tgiann-exit-sleeping:client:state",
    ---@param delta SleepingDelta
    function(delta)
        if type(source) ~= "number" then return end
        applyState(delta)
    end)

RegisterNetEvent("tgiann-exit-sleeping:client:remove",
    ---@param id integer
    function(id)
        if type(source) ~= "number" then return end
        removeRecord(id)
    end)

-- Records the client already has keep their ped and look when nothing changed (a character switch)
---@param list SleepingPublic[]
local function applyList(list)
    ---@type table<integer, boolean>
    local keep = {}
    for i = 1, #list do keep[list[i].id] = true end
    for id in pairs(client.records) do
        if not keep[id] then removeRecord(id) end
    end
    for i = 1, #list do
        if client.records[list[i].id] then applyState(list[i]) else addRecord(list[i]) end
    end
    DebugLog("synced full list", #list)
end

local SYNC_TRIES, SYNC_RETRY_MS = 5, 2000

-- The callback form runs inside the response event, so the list is applied before any event the server sent after it
---@param tries? integer
local function syncFull(tries)
    tries = tries or 0
    lib.callback("tgiann-exit-sleeping:getSleepingList", false,
        ---@param list SleepingPublic[]|false
        function(list)
            if list == false then -- the server has no character for us yet
                if tries < SYNC_TRIES then SetTimeout(SYNC_RETRY_MS, function() syncFull(tries + 1) end) end
                return
            end
            if type(list) == "table" then applyList(list) end
        end)
end

if config.playerLoaded == "auto" then
    OnPlayerLoaded(function() syncFull() end)
end

exports("PlayerLoaded", function() syncFull() end)

-- Resolves where the record's ped should currently be and which entity it depends on.
-- Returns nil when the ped cannot be rendered on this client (carrier/vehicle not streamed in).
--- Where the ped belongs (`anchor`) and the carrier ped or vehicle it hangs on (`parentEntity`).
---@param rec SleepingClientRecord
---@return vector3|nil, number|nil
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

-- Spawns, fixes and removes the peds of the records near this player: ground ones in the cells around, every moving
-- one, and every one that has a ped. Runs only while there are records.
local function pass()
    local myCoords = GetEntityCoords(cache.ped)
    local canRender = editable.canRenderPeds()
    local now = GetGameTimer()

    ---@type table<integer, SleepingClientRecord>
    local candidates = {}
    if canRender then
        for dx = -1, 1 do
            for dy = -1, 1 do
                local cell = cells[cellKey(myCoords.x + dx * CELL, myCoords.y + dy * CELL)]
                if cell then
                    for id, rec in pairs(cell) do candidates[id] = rec end
                end
            end
        end
        for id, rec in pairs(client.moving) do candidates[id] = rec end
    end
    for id, rec in pairs(client.spawned) do candidates[id] = rec end

    -- spawning yields (model, anim dict) and records may change meanwhile, so spawn after the walk
    ---@type { rec: SleepingClientRecord, parent?: number }[]
    local toSpawn = {}
    for _, rec in pairs(candidates) do
        local anchor, parentEntity = resolveRecord(rec)
        local shouldExist = canRender and anchor ~= nil and not rec.broken and #(anchor - myCoords) < config.pedSpawnDist
        local pedExists = rec.ped ~= nil and DoesEntityExist(rec.ped)

        if shouldExist and (not pedExists or not isPedStateValid(rec, parentEntity)) then
            if pedExists then
                pedUtil.delete(rec)
                rec.retryAt = now + RESPAWN_MS
            elseif rec.ped then
                pedUtil.delete(rec) -- removed by something else
            end
            if not rec.retryAt or now >= rec.retryAt then
                toSpawn[#toSpawn + 1] = { rec = rec, parent = parentEntity }
            end
        elseif rec.ped and not shouldExist then
            pedUtil.delete(rec)
        elseif pedExists and not rec.look then
            pedUtil.requestLook(rec)
        end
    end
    for i = 1, #toSpawn do
        local rec = toSpawn[i].rec
        if client.records[rec.data.id] == rec and not rec.ped then
            local ok, err = pcall(pedUtil.spawn, rec, toSpawn[i].parent)
            if not ok then
                rec.broken = true
                pedUtil.delete(rec)
                lib.print.error(("could not spawn sleeping ped %s: %s"):format(rec.data.id, err))
            end
        end
    end
end

function ensureLoop()
    if loopRunning then return end
    loopRunning = true
    CreateThread(function()
        while next(client.records) do
            Wait(500)
            pass()
        end
        loopRunning = false
    end)
end

-- entering/leaving a vehicle flips collision on every already-rendered ground ped;
-- peds streaming in afterwards get the right state from pedUtil.spawn
lib.onCache("vehicle", function()
    for _, rec in pairs(client.spawned) do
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
