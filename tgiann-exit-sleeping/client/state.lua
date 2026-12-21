--- What this client knows about the sleeping peds, shared by carry.lua, ped.lua and main.lua
client = {
    records = {} --[[@as table<integer, SleepingClientRecord>]],
    moving = {} --[[@as table<integer, SleepingClientRecord>]], -- carried or in a vehicle: few, checked every pass
    spawned = {} --[[@as table<integer, SleepingClientRecord>]], -- records with a ped on this client
    vehicleSleepers = {} --[[@as table<number, table<integer, true>>]], -- vehicle netId -> record ids sitting in it
}
