-- Tracks moving sleeping peds (carried or inside a vehicle) so the owner's
-- saved position always matches where the ped actually is. This is what makes
-- the player log back in at the vehicle's final location instead of the spot
-- where the ped was first put into the car.
CreateThread(function()
    while true do
        Wait(config.trackIntervalMs)

        for _, rec in pairs(Sleep.list) do
            if rec.state == "vehicle" then
                local veh = rec.vehicle and NetworkGetEntityFromNetworkId(rec.vehicle.netId)
                if veh and veh ~= 0 and DoesEntityExist(veh) and GetEntityType(veh) == 2 then
                    local coords = GetEntityCoords(veh)
                    local moved = #(coords - vector3(rec.coords.x, rec.coords.y, rec.coords.z))
                    if moved > 1.0 then
                        rec.coords = Sleep.entityCoords(veh)
                        SleepDb.save(rec)
                        editable.updatePlayerPosition(rec.citizenId, rec.coords)
                        DebugLog("vehicle track", rec.citizenId, moved)
                    end
                else
                    -- vehicle despawned/deleted, drop the ped back to the ground at its last known location
                    Sleep.toGround(rec)
                end
            elseif rec.state == "carried" then
                local carrierPed = rec.carrier and GetPlayerPed(rec.carrier)
                if carrierPed and carrierPed ~= 0 and DoesEntityExist(carrierPed) then
                    local coords = GetEntityCoords(carrierPed)
                    local moved = #(coords - vector3(rec.coords.x, rec.coords.y, rec.coords.z))
                    if moved > 1.0 then
                        rec.coords = Sleep.entityCoords(carrierPed)
                        SleepDb.save(rec)
                        editable.updatePlayerPosition(rec.citizenId, rec.coords)
                        DebugLog("carry track", rec.citizenId, moved)
                    end
                else
                    Sleep.toGround(rec)
                end
            end
        end
    end
end)
