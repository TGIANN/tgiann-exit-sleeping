editable = {}

-- Returns the saved look of a logged out player (tgiann-lib reads it from the clothing script or the framework).
-- Return nil to skip creating a sleeping ped.
---@param citizenId CitizenId
---@return SleepingSkin|nil
function editable.getPlayerSkin(citizenId)
    return tgiLib.GetCharacterAppearance(citizenId)
end

-- Updates the player's saved position so they log back in where their sleeping ped ended up
---@param citizenId CitizenId
---@param coords SleepingCoords
function editable.updatePlayerPosition(citizenId, coords)
    if config.framework == "esx" then
        MySQL.update('UPDATE `users` SET `position` = ? WHERE `identifier` = ?', { json.encode({ x = coords.x, y = coords.y, z = coords.z, heading = coords.w }), citizenId })
    else
        MySQL.update('UPDATE `players` SET `position` = ? WHERE `citizenid` = ?', { json.encode({ x = coords.x, y = coords.y, z = coords.z, w = coords.w }), citizenId })
    end
end

-- Return false to block creating a sleeping ped (e.g. player logged out inside an apartment/instance)
---@param src number
---@param citizenId CitizenId
---@param coords SleepingCoords
---@return boolean
---@diagnostic disable-next-line: unused-local
function editable.canCreateSleeping(src, citizenId, coords)
    return true
end

-- Events that create the sleeping ped. playerDropped covers disconnects; the framework
-- logout event covers multichar "back to character select". If your multichar fires a
-- custom logout event, add it here and call Sleep.onPlayerLeft(src) inside it.
AddEventHandler("playerDropped", function()
    Sleep.onPlayerLeft(source)
end)

if config.framework == "esx" then
    AddEventHandler("esx:playerLogout", function(src)
        Sleep.onPlayerLeft(src)
    end)
else
    AddEventHandler("QBCore:Server:OnPlayerUnload", function(src)
        Sleep.onPlayerLeft(src)
    end)
end
