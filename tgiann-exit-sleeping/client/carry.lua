carry = {
    active = false,
    id = nil --[[@as integer|nil]], -- the record being carried
    waitingServer = false,
}

---@param vehicle number
---@return number|nil
local function getFreeSeat(vehicle)
    local seats = GetVehicleModelNumberOfSeats(GetEntityModel(vehicle))
    for i = 0, seats - 2 do -- passenger seats only, the driver seat stays usable
        if IsVehicleSeatFree(vehicle, i) then return i end
    end
end

local HINTS = "carry"
local DROP_BIND = "exitsleep_drop"

local function drop()
    if not carry.active or carry.waitingServer then return end
    carry.waitingServer = true
    TriggerServerEvent("tgiann-exit-sleeping:server:stopCarry")
end

-- on only while carrying
local dropBind = lib.addKeybind({
    name = DROP_BIND,
    description = t("STOP_CARRYING"),
    defaultKey = config.dropKey,
    disabled = true,
    onReleased = drop,
})

---@param id integer
local function startSession(id)
    if carry.active then return end
    carry.active = true
    carry.id = id
    carry.waitingServer = false

    local anim = config.carryAnimation.carrier
    lib.playAnim(cache.ped, anim.dict, anim.anim, 8.0, -8.0, -1, anim.flags)
    dropBind:disable(false)
    tgiLibExports:SetKeyHints(HINTS, {
        { keys = { tgiLib.GetKeybindGlyph(DROP_BIND, config.dropKey) }, label = t("STOP_CARRYING") },
    })
end

-- getting into a vehicle while carrying drops the ped (the server does it too)
lib.onCache("vehicle", function(vehicle)
    if vehicle then drop() end
end)

local function endSession()
    if not carry.active then return end
    carry.active = false
    carry.id = nil
    carry.waitingServer = false
    ClearPedTasks(cache.ped)
    dropBind:disable(true)
    tgiLibExports:SetKeyHints(HINTS, false)
end

-- Called from the sync handlers; the server record is the single source of truth
-- for whether this client's carry session should be running
--- `data`: nil when the record was removed
---@param id integer
---@param data? SleepingPublic
function carry.evaluate(id, data)
    local carriedByMe = data and data.state == "carried" and data.carrier == cache.serverId
    if carry.active and carry.id == id and not carriedByMe then
        endSession()
    end
    if carriedByMe and not carry.active then
        startSession(id)
    end
end

function carry.cleanup()
    endSession()
end

CreateThread(function()
    tgiLib.AddGlobalVehicle({
        {
            label = t("PUT_IN_VEHICLE"),
            name = "tgiann-exit-sleeping:putInVehicle",
            icon = "fa-solid fa-right-to-bracket",
            distance = config.interactDist,
            canInteract = function(entity)
                return carry.active and NetworkGetEntityIsNetworked(entity) and getFreeSeat(entity) ~= nil
            end,
            onSelect = function(targetData)
                local seat = getFreeSeat(targetData.entity)
                if seat == nil then return end
                TriggerServerEvent("tgiann-exit-sleeping:server:putInVehicle", NetworkGetNetworkIdFromEntity(targetData.entity), seat)
            end,
        },
        {
            label = t("TAKE_OUT_VEHICLE"),
            name = "tgiann-exit-sleeping:takeOut",
            icon = "fa-solid fa-right-from-bracket",
            distance = config.interactDist,
            canInteract = function(entity)
                if carry.active or not NetworkGetEntityIsNetworked(entity) then return false end
                return client.vehicleSleepers[NetworkGetNetworkIdFromEntity(entity)] ~= nil
            end,
            onSelect = function(targetData)
                TriggerServerEvent("tgiann-exit-sleeping:server:takeOut", NetworkGetNetworkIdFromEntity(targetData.entity))
            end,
        },
    })
end)
