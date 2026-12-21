---@alias CitizenId string
---@alias SleepingState "ground"|"carried"|"vehicle"

---@class (exact) SleepingSkin
---@field model number|string ped model
---@field skin table clothing script skin data

---@class (exact) SleepingCoords
---@field x number
---@field y number
---@field z number
---@field w number heading

---@class (exact) SleepingVehicle
---@field netId number vehicle network id
---@field seat number seat index the ped sits in

--- server record
---@class (exact) SleepingData
---@field id integer given out on this start; the only key clients see
---@field citizenId CitizenId never sent to clients (the license on ESX)
---@field skin SleepingSkin
---@field animIndex number index into config.sleepAnimations, same pose on every client
---@field coords SleepingCoords last known location, used for spawn + login position
---@field state SleepingState
---@field carrier? number carrier player server id (state "carried")
---@field bucket? number routing bucket of the carrier or the vehicle when the state began
---@field stateAt? number GetGameTimer() of the last state change
---@field trackedAt? number GetGameTimer() when coords last matched the carrier
---@field vehicle? SleepingVehicle (state "vehicle")
---@field vehicleEntity? number server handle of that vehicle, catches a net id given to another vehicle

--- what a client knows about a record (the skin comes on request)
---@class (exact) SleepingPublic
---@field id integer
---@field model number|string
---@field animIndex number
---@field coords SleepingCoords
---@field state SleepingState
---@field carrier? number
---@field vehicle? SleepingVehicle

--- a state change
---@class (exact) SleepingDelta
---@field id integer
---@field state SleepingState
---@field carrier? number
---@field vehicle? SleepingVehicle
---@field coords SleepingCoords

---@class (exact) SleepingClientRecord
---@field data SleepingPublic
---@field ped? number local ped handle
---@field look? SleepingSkin the skin, once the server sent it
---@field lookLoading? boolean
---@field lookRetryAt? number GetGameTimer() before which the skin is not asked again
---@field cell? integer grid cell of a ground record
---@field gen integer bumped on every state change, a spawn started before it gives up
---@field retryAt? number GetGameTimer() before which the ped is not made again
---@field broken? boolean spawn failed (invalid model), record is skipped

--- the network events, sender and handler checked against these
--- (clients send anything: the server handlers keep their own checks)
---@event tgiann-exit-sleeping:client:add fun(data: SleepingPublic)
---@event tgiann-exit-sleeping:client:state fun(delta: SleepingDelta)
---@event tgiann-exit-sleeping:client:remove fun(id: integer)
---@event tgiann-exit-sleeping:server:startCarry fun(id: integer)
---@event tgiann-exit-sleeping:server:stopCarry fun()
---@event tgiann-exit-sleeping:server:putInVehicle fun(vehNetId: integer, seat: integer)
---@event tgiann-exit-sleeping:server:takeOut fun(vehNetId: integer)
