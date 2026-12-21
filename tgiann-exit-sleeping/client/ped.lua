pedUtil = {}

---@param rec SleepingClientRecord
local function addCarryTarget(rec)
    tgiLib.AddTargetLocalEntity(rec.ped, {
        {
            label = t("CARRY"),
            name = "tgiann-exit-sleeping:carry",
            icon = "fa-solid fa-up-down-left-right",
            distance = config.interactDist,
            canInteract = function()
                return not carry.active and editable.canCarry()
            end,
            onSelect = function()
                TriggerServerEvent("tgiann-exit-sleeping:server:startCarry", rec.data.id)
            end,
        },
    })
end

---@param rec SleepingClientRecord
function pedUtil.refreshCollision(rec)
    if rec.data.state ~= "ground" then return end
    if not rec.ped or not DoesEntityExist(rec.ped) then return end
    SetEntityCollision(rec.ped, cache.vehicle == nil, true)
end

local LOOK_RETRY_MS = 3000
local LOOK_IN_FLIGHT = 8   -- skins asked at once; the rest wait for the next pass
local MODEL_TIMEOUT_MS = 5000
local MODEL_RETRY_MS = 10000
local lookInFlight = 0

-- Asks the server for the look of a spawned ped once; no answer (too many asks, too far, gone) is asked again later
---@param rec SleepingClientRecord
function pedUtil.requestLook(rec)
    if rec.look or rec.lookLoading or lookInFlight >= LOOK_IN_FLIGHT then return end
    if rec.lookRetryAt and GetGameTimer() < rec.lookRetryAt then return end
    rec.lookLoading = true
    lookInFlight += 1
    lib.callback("tgiann-exit-sleeping:getSkin", false,
        ---@param look SleepingSkin|false
        function(look)
            lookInFlight -= 1
            rec.lookLoading = nil
            if type(look) ~= "table" then
                rec.lookRetryAt = GetGameTimer() + LOOK_RETRY_MS
                return
            end
            rec.look = look
            if rec.ped and DoesEntityExist(rec.ped) then editable.applyPedClothing(rec.ped, look) end
        end, rec.data.id)
end

-- Spawns the record's LOCAL ped in its current state. Peds are never networked;
-- every client renders its own copy, so nothing can desync or leak on the server.
--- `parentEntity`: carrier ped or vehicle, depending on state
---@param rec SleepingClientRecord
---@param parentEntity? number
function pedUtil.spawn(rec, parentEntity)
    local data = rec.data
    local gen = rec.gen
    local model = data.model or joaat("mp_m_freemode_01")

    local ok = pcall(lib.requestModel, model, MODEL_TIMEOUT_MS)
    if not ok then
        if IsModelInCdimage(model) then
            rec.retryAt = GetGameTimer() + MODEL_RETRY_MS -- slow to stream, try again later
        else
            rec.broken = true
        end
        return DebugLog("ped model did not load", model, data.id)
    end
    -- removed, replaced or moved to another state while the model loaded (out of range: the pass deletes it)
    if client.records[data.id] ~= rec or rec.gen ~= gen or rec.ped then return SetModelAsNoLongerNeeded(model) end

    local coords = data.coords
    local ped = CreatePed(4, model, coords.x, coords.y, coords.z - 1.0, coords.w or 0.0, false, false)
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end

    -- in the spawned set at once: the pass removes it when it is no longer wanted, also during the anim load below
    rec.ped = ped
    client.spawned[data.id] = rec
    SetEntityAsMissionEntity(ped, true, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    if rec.look then
        editable.applyPedClothing(ped, rec.look)
    else
        pedUtil.requestLook(rec)
    end

    if data.state == "ground" then
        FreezeEntityPosition(ped, true)
        local anim = config.sleepAnimations[data.animIndex] or config.sleepAnimations[1]
        lib.playAnim(ped, anim.dict, anim.anim, 8.0, -8.0, -1, anim.flags)
        if rec.ped ~= ped then return end -- deleted while the anim loaded
        addCarryTarget(rec)
    elseif data.state == "carried" and parentEntity then
        local attach = config.carryAnimation.attach
        AttachEntityToEntity(ped, parentEntity, attach.bone, attach.offset.x, attach.offset.y, attach.offset.z, attach.rot.x, attach.rot.y, attach.rot.z, false, false, false, false, 2, false)
        local anim = config.carryAnimation.carried
        lib.playAnim(ped, anim.dict, anim.anim, 8.0, -8.0, -1, anim.flags)
        if rec.ped ~= ped then return end
    elseif data.state == "vehicle" and parentEntity then
        SetPedIntoVehicle(ped, parentEntity, data.vehicle.seat)
    end

    pedUtil.refreshCollision(rec)
    editable.onPedSpawned(ped, data)
    DebugLog("spawned ped", data.id, data.state)
end

---@param rec SleepingClientRecord
function pedUtil.delete(rec)
    if not rec.ped then return end
    -- always unregister the target, even if the entity already died (handles get reused)
    tgiLib.RemoveTargetLocalEntity(rec.ped, "tgiann-exit-sleeping:carry")
    if DoesEntityExist(rec.ped) then DeleteEntity(rec.ped) end
    rec.ped = nil
    client.spawned[rec.data.id] = nil
end
