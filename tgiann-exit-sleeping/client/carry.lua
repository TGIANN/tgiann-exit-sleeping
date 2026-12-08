carry = {
    active = false,
    citizenId = nil, ---@type CitizenId|nil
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

---@param citizenId CitizenId
local function startSession(citizenId)
    if carry.active then return end
    carry.active = true
    carry.citizenId = citizenId
    carry.waitingServer = false

    local anim = config.carryAnimation.carrier
    lib.playAnim(cache.ped, anim.dict, anim.anim, 8.0, -8.0, -1, anim.flags)
    tgiLibExports:OpenKeyHelpMenu({ { icon = "xKey", label = t("STOP_CARRYING") } })

    CreateThread(function()
        while carry.active do
            Wait(0)
            if not carry.waitingServer and (IsControlJustReleased(0, 73) or cache.vehicle) then -- X or entered a vehicle
                carry.waitingServer = true
                TriggerServerEvent("tgiann-exit-sleeping:server:stopCarry")
            end
        end
    end)
end

local function endSession()
    if not carry.active then return end
    carry.active = false
    carry.citizenId = nil
    carry.waitingServer = false
    ClearPedTasks(cache.ped)
    tgiLibExports:CloseKeyHelpMenu()
end

-- Called from the sync handlers; the server record is the single source of truth
-- for whether this client's carry session should be running
---@param citizenId CitizenId
---@param data? SleepingData nil when the record was removed
function carry.evaluate(citizenId, data)
    local carriedByMe = data and data.state == "carried" and data.carrier == cache.serverId
    if carry.active and carry.citizenId == citizenId and not carriedByMe then
        endSession()
    end
    if carriedByMe and not carry.active then
        startSession(citizenId)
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
