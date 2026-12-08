---@alias CitizenId string
---@alias SleepingState "ground"|"carried"|"vehicle"

---@class SleepingSkin
---@field model number|string ped model
---@field skin table clothing script skin data

---@class SleepingCoords
---@field x number
---@field y number
---@field z number
---@field w number heading

---@class SleepingVehicle
---@field netId number vehicle network id
---@field seat number seat index the ped sits in

---@class SleepingData
---@field citizenId CitizenId
---@field skin SleepingSkin
---@field animIndex number index into config.sleepAnimations, same pose on every client
---@field coords SleepingCoords last known location, used for spawn + login position
---@field state SleepingState
---@field carrier? number carrier player server id (state "carried")
---@field vehicle? SleepingVehicle (state "vehicle")

---@class SleepingClientRecord
---@field data SleepingData
---@field ped? number local ped handle
---@field broken? boolean spawn failed (invalid model), record is skipped
