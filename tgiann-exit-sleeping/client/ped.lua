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
                TriggerServerEvent("tgiann-exit-sleeping:server:startCarry", rec.data.citizenId)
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

-- Spawns the record's LOCAL ped in its current state. Peds are never networked;
-- every client renders its own copy, so nothing can desync or leak on the server.
---@param rec SleepingClientRecord
---@param parentEntity? number carrier ped or vehicle, depending on state
function pedUtil.spawn(rec, parentEntity)
    local data = rec.data
    local model = data.skin and data.skin.model or joaat("mp_m_freemode_01")

    local ok = pcall(lib.requestModel, model)
    if not ok then
        rec.broken = true
        return DebugLog("invalid ped model", model, data.citizenId)
    end
    -- removed or replaced while the model loaded
    if client.records[data.citizenId] ~= rec or rec.data ~= data then return SetModelAsNoLongerNeeded(model) end

    local coords = data.coords
    local ped = CreatePed(4, model, coords.x, coords.y, coords.z - 1.0, coords.w or 0.0, false, false)
    SetModelAsNoLongerNeeded(model)
    if not ped or ped == 0 or not DoesEntityExist(ped) then return end

    rec.ped = ped
    SetEntityAsMissionEntity(ped, true, true)
    SetEntityInvincible(ped, true)
    SetBlockingOfNonTemporaryEvents(ped, true)
    editable.applyPedClothing(ped, data.skin)

    if data.state == "ground" then
        FreezeEntityPosition(ped, true)
        local anim = config.sleepAnimations[data.animIndex] or config.sleepAnimations[1]
        lib.playAnim(ped, anim.dict, anim.anim, 8.0, -8.0, -1, anim.flags)
        addCarryTarget(rec)
    elseif data.state == "carried" and parentEntity then
        local attach = config.carryAnimation.attach
        AttachEntityToEntity(ped, parentEntity, attach.bone, attach.offset.x, attach.offset.y, attach.offset.z, attach.rot.x, attach.rot.y, attach.rot.z, false, false, false, false, 2, false)
        local anim = config.carryAnimation.carried
        lib.playAnim(ped, anim.dict, anim.anim, 8.0, -8.0, -1, anim.flags)
    elseif data.state == "vehicle" and parentEntity then
        SetPedIntoVehicle(ped, parentEntity, data.vehicle.seat)
    end

    pedUtil.refreshCollision(rec)
    editable.onPedSpawned(ped, data)
    DebugLog("spawned ped", data.citizenId, data.state)
end

---@param rec SleepingClientRecord
function pedUtil.delete(rec)
    if not rec.ped then return end
    -- always unregister the target, even if the entity already died (handles get reused)
    tgiLib.RemoveTargetLocalEntity(rec.ped, "tgiann-exit-sleeping:carry")
    if DoesEntityExist(rec.ped) then DeleteEntity(rec.ped) end
    rec.ped = nil
end
