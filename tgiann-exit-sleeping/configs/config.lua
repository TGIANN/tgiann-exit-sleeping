tgiLibExports = exports["tgiann-lib"]
config = tgiLibExports:getConfig()

config.debug = false

config.playerLoaded = "auto"  -- "auto": framework player loaded event | "export": call exports["tgiann-exit-sleeping"]:PlayerLoaded() from your spawn/multichar script after the final spawn
config.sleepingDay = 3        -- Sleeping peds are only shown for players who logged out within the last X days
config.pedSpawnDist = 25.0    -- Sleeping peds spawn/despawn around the player at this distance
config.hideInMotel = true     -- Sleeping peds are hidden while the player is inside a tgiann-motel room (uses the motel hooks)
config.interactDist = 2.5     -- Interaction (third eye) distance
config.maxActionDist = 6.0    -- Server-side max distance for carry/vehicle actions (anti-abuse)
config.dropKey = "X"           -- Key that puts a carried sleeping ped down (players can change it in the GTA key settings)
config.trackIntervalMs = 5000 -- How often the server updates the location of moving sleeping peds (carried/in vehicle), in ms

config.testCommand = {        -- Admin command that toggles your own sleeping ped, used to test the script
    name = "exitsleeptest",
    restricted = "group.admin", -- ace permission, false to allow everyone
}

config.sleepAnimations = { -- A random animation from this list is picked for every sleeping ped
    {
        dict = "amb@world_human_bum_slumped@male@laying_on_left_side@idle_a",
        anim = "idle_b",
        flags = 1,
    },
}

config.carryAnimation = {
    carrier = { dict = "missfinale_c2mcs_1", anim = "fin_c2_mcs_1_camman", flags = 49 }, -- Animation of the player who carries the sleeping ped
    carried = { dict = "nm", anim = "firemans_carry", flags = 33 },                      -- Animation of the carried sleeping ped
    attach = { bone = 0, offset = vec3(0.20, 0.15, 0.63), rot = vec3(0.5, 0.5, 5.0) },   -- Attach offset of the carried ped
}

config.langs = {}
