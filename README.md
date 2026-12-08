# TGIANN Exit Sleeping

When a player logs out, their character stays in the world, sleeping on the ground where they left. Other players can
carry the sleeping character or put it into a vehicle, and the owner logs back in where it ended up. Works with ESX,
QBCore and Qbox.

Licensed under the [GPL-3.0](LICENSE). Free to use, change and share, also on paid servers.

Get it free on [tgiann.com](https://www.tgiann.com/package/fivem-exit-sleeping); it reaches your [Cfx.re Portal](https://portal.cfx.re) as an asset.

[Watch the video](https://youtu.be/NTWIxXz9OKc)

## Features

- **Sleeping characters:** every player who logs out (disconnect or back to character select) is shown sleeping at their
  last location, with their clothes, in a random pose from the config.
- **Carry:** players carry a sleeping character with the third eye, put it into a vehicle seat and take it out again.
  `X` puts it down (players can change the key in the GTA key settings). The server checks the distance of every
  action, and a carried character is put down when the carrier gets into a vehicle or teleports.
- **Last location follows:** a carried or driven character is tracked, and its owner logs back in where it was left.
- **Logout time filter:** only players who logged out within the last 3 days are shown (configurable).
- **Light on the network:** sleeping peds are local to each player and spawn only near them. The server sends the list
  once, without clothes, and then only what changes; clothes are loaded for the characters near you. Players never
  receive another player's identifier or license.
- **Clothing scripts:** tgiann-clothing, illenium-appearance, crm-appearance, rcore_clothing and qb-clothing, picked on
  their own.
- **tgiann-motel:** sleeping characters are hidden while you are inside a motel room.
- English and Turkish.

## Requirements

- OneSync.
- ESX, QBCore or Qbox.
- [ox_lib](https://github.com/overextended/ox_lib) and [oxmysql](https://github.com/overextended/oxmysql).
- [tgiann-lib](https://github.com/TGIANN/tgiann-lib) (free and open source, LGPL-3.0).
- ox_target or qb-target.

## Installation

1. Download `tgiann-exit-sleeping.zip` from the [latest release](../../releases/latest) and put `tgiann-exit-sleeping`
   in your resources folder.
2. Add to `server.cfg`, after its dependencies:

   ```cfg
   ensure ox_lib
   ensure oxmysql
   ensure tgiann-lib
   ensure tgiann-exit-sleeping
   ```

3. The table is created on the first start. If you turned `autoCreateDatabase` off in tgiann-lib, import
   `tgiann-exit-sleeping/sql_main.sql` yourself.

Settings are in `tgiann-exit-sleeping/configs/config.lua`. To test, use `/exitsleeptest` (admins): your own sleeping
character appears next to you, use it again to remove it.

If your multicharacter script spawns the player after the framework's loaded event, set `config.playerLoaded = "export"`
and call `exports["tgiann-exit-sleeping"]:PlayerLoaded()` after the final spawn.

## Updating from 1.x

Version 2 stores sleeping players in a new format. On the first start the old table is converted on its own: players
who logged out within `config.sleepingDay` days stay sleeping, older rows are removed. With `autoCreateDatabase` off,
drop the old `tgiann_exit_sleeping` table and import `sql_main.sql` instead. tgiann-core is replaced by tgiann-lib.

## Contributing

Issues and pull requests are welcome: see [CONTRIBUTING.md](CONTRIBUTING.md).

## License

Code: [GPL-3.0](LICENSE). You may use, change and share it, also on paid servers; a version you share must stay open
source under the same license.
