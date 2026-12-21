fx_version "cerulean"
games { "gta5", "gta5enhanced" }
lua54 "yes"
author "TGIANN <tgiann.com>"
description "When players log out, a ped version of their character stays sleeping at their last location. Other players can carry the sleeping ped or put it into a vehicle, and the owner logs back in at the ped's final location."
version "2.0.1"

dependencies {
    "ox_lib",
    "tgiann-lib",
}

escrow_ignore {
    "*.lua",
    "**/*.lua",
}

shared_scripts {
    "@ox_lib/init.lua",
    "@tgiann-lib/init.lua",
    "@tgiann-lib/lib/resources.lua",
    "configs/*.lua",
    "languages/*.lua",
    "@tgiann-lib/lib/lang.lua",
    "shared/*.lua",
}

client_scripts {
    "@tgiann-lib/lib/events.lua",
    -- in this order: each file imports from the ones above it
    "client/state.lua",
    "client/carry.lua",
    "client/editable.lua",
    "client/ped.lua",
    "client/main.lua",
}

server_scripts {
    "@oxmysql/lib/MySQL.lua",
    "@tgiann-lib/server/databaseCreator/main.lua",
    -- in this order: each file imports from the ones above it
    "server/database.lua",
    "server/editable.lua",
    "server/tracking.lua",
    "server/main.lua",
}
