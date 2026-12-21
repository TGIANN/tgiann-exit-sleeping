-- Follows moving sleeping peds (carried or inside a vehicle) so the owner's saved position always matches where the
-- ped is: the player logs back in at the vehicle's final location, not where the ped was put into it. Runs only while
-- something moves, and only saves: clients follow the carrier or the vehicle themselves.
SleepTracking = {}

---@type number|nil
local interval

---@param rec SleepingData
---@param coords SleepingCoords
local function follow(rec, coords)
    if #(vector3(coords.x, coords.y, coords.z) - vector3(rec.coords.x, rec.coords.y, rec.coords.z)) <= 1.0 then return end
    rec.coords = coords
    Sleep.saveCoords(rec)
end

---@param rec SleepingData
local function trackVehicle(rec)
    local veh = NetworkGetEntityFromNetworkId(rec.vehicle.netId)
    -- deleted, its net id now belongs to another vehicle, or moved to another routing bucket: back to the ground
    -- where it was last seen
    if not veh or veh == 0 or veh ~= rec.vehicleEntity or not DoesEntityExist(veh) or GetEntityRoutingBucket(veh) ~= rec.bucket then
        return Sleep.setState(rec, "ground")
    end
    -- a player sits in its seat (the server only knows the seats it gave out itself)
    if GetPedInVehicleSeat(veh, rec.vehicle.seat) ~= 0 then return Sleep.setState(rec, "ground") end
    follow(rec, Sleep.entityCoords(veh))
end

---@param rec SleepingData
local function trackCarried(rec)
    local spot = Sleep.carrierSpot(rec)
    if not spot then return Sleep.setState(rec, "ground") end
    -- the carrier got into a vehicle: the ped is put down where they got in
    if GetVehiclePedIsIn(GetPlayerPed(rec.carrier), false) ~= 0 then return Sleep.setState(rec, "ground", { coords = spot }) end
    rec.trackedAt = GetGameTimer()
    follow(rec, spot)
end

local function pass()
    -- setState changes Sleep.moving, so walk a copy
    ---@type SleepingData[]
    local list = {}
    for rec in pairs(Sleep.moving) do list[#list + 1] = rec end
    for i = 1, #list do
        local rec = list[i]
        if Sleep.moving[rec] then -- not dropped earlier in this pass
            -- one failing record must not stop the interval for good
            local ok, err = pcall(rec.state == "vehicle" and trackVehicle or trackCarried, rec)
            if not ok then lib.print.error(("tracking sleeping ped %s: %s"):format(rec.id, err)) end
        end
    end
end

-- Starts the pass with the first moving ped and stops it with the last
function SleepTracking.refresh()
    if next(Sleep.moving) then
        if not interval then interval = SetInterval(pass, config.trackIntervalMs) end
    elseif interval then
        ClearInterval(interval)
        interval = nil
    end
end
