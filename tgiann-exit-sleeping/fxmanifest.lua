fx_version "cerulean"
games { "gta5", "gta5enhanced" }
lua54 "yes"
author "TGIANN <tgiann.com>"
description "When players log out, a ped version of their character stays sleeping at their last location. Other players can carry the sleeping ped or put it into a vehicle, and the owner logs back in at the ped's final location."
version "2.0.0"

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
    "client/**/*.lua",
}

server_scripts {
    "@oxmysql/lib/MySQL.lua",
    "@tgiann-lib/server/databaseCreator/main.lua",
    "server/*.lua",
}
