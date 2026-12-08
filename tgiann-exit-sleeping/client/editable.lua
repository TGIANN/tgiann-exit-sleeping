editable = {}

-- Dresses a sleeping ped with its saved look (tgiann-lib applies it through the clothing script or the framework)
---@param ped number
---@param look? SleepingSkin
function editable.applyPedClothing(ped, look)
    if not look then return end
    tgiLib.ApplyAppearance(ped, look)
end

-- Return false to hide the carry option (add your own checks: dead, cuffed, etc.)
---@return boolean
function editable.canCarry()
    return not cache.vehicle
end

-- Called after a sleeping ped is spawned on this client
---@param ped number
---@param data SleepingPublic
---@diagnostic disable-next-line: unused-local
function editable.onPedSpawned(ped, data) end

-- tgiann-motel: rooms are shells floating above the map, so sleeping peds are hidden while the player is inside one.
local inMotelRoom = false

local function registerMotelHooks()
    if not config.hideInMotel or not IsResourceStarted("tgiann-motel") then return end
    exports["tgiann-motel"]:RegisterHook("roomEntered", function() inMotelRoom = true end)
    exports["tgiann-motel"]:RegisterHook("roomExited", function() inMotelRoom = false end)
end

registerMotelHooks()
-- a motel restart drops its hooks and a stopped motel never sends roomExited
OnResourceStateChange("tgiann-motel", function(started)
    inMotelRoom = false
    if started then registerMotelHooks() end
end)

-- Return false to hide every sleeping ped on this client (already rendered ones are removed too)
---@return boolean
function editable.canRenderPeds()
    return not inMotelRoom
end
