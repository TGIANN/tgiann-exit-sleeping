SleepDb = {}

-- Only persistent fields go to the database; runtime states (carried/vehicle) always restart as "ground"
---@param rec SleepingData
---@return { skin: SleepingSkin, animIndex: number, coords: SleepingCoords }
local function dbData(rec)
    return {
        skin = rec.skin,
        animIndex = rec.animIndex,
        coords = rec.coords,
    }
end

-- Writes of one character run one after another: separate pool connections could land them out of order (a create
-- after the wake-up delete, an older position after a newer one)
---@type table<CitizenId, { [1]: string, [2]: table }[]>
local queues = {}

---@param citizenId CitizenId
---@param query string
---@param params table
local function write(citizenId, query, params)
    local queue = queues[citizenId]
    if queue then
        queue[#queue + 1] = { query, params }
        return
    end
    queue = { { query, params } }
    queues[citizenId] = queue
    CreateThread(function()
        local i = 1
        while queue[i] do
            local ok, err = pcall(MySQL.update.await, queue[i][1], queue[i][2])
            if not ok then lib.print.error(("saving sleeping player %s: %s"):format(citizenId, err)) end
            i += 1
        end
        queues[citizenId] = nil
    end)
end

-- A new sleeping ped; a row left from before (one that did not load) is replaced
---@param rec SleepingData
function SleepDb.save(rec)
    write(rec.citizenId, 'INSERT INTO `tgiann_exit_sleeping` (citizenid, data, unixTime) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE `data` = VALUES(`data`), `unixTime` = VALUES(`unixTime`)', {
        rec.citizenId, json.encode(dbData(rec)), os.time()
    })
end

-- A moved ped. An UPDATE, so a move that reaches the database after the owner woke up never brings the row back
---@param rec SleepingData
function SleepDb.saveCoords(rec)
    write(rec.citizenId, 'UPDATE `tgiann_exit_sleeping` SET `data` = ? WHERE `citizenid` = ?', { json.encode(dbData(rec)), rec.citizenId })
end

---@param citizenId CitizenId
function SleepDb.delete(citizenId)
    write(citizenId, 'DELETE FROM `tgiann_exit_sleeping` WHERE `citizenid` = ?', { citizenId })
end

-- 1.x kept the whole record in a `sleepData` column, in another shape and without a primary key. The creator cannot
-- convert that table, so it is renamed to _v1 first, the creator makes the 2.x table, and the rows still in use are
-- copied over in the new shape. A _v1 table left by an interrupted start is picked up again on the next one.
local V1 = "tgiann_exit_sleeping_v1"

---@param name string
---@return boolean
local function tableExists(name)
    return MySQL.scalar.await("SELECT 1 FROM `information_schema`.`TABLES` WHERE `TABLE_SCHEMA` = DATABASE() AND `TABLE_NAME` = ? LIMIT 1", { name }) ~= nil
end

local function moveV1Table()
    local isV1 = MySQL.scalar.await("SELECT 1 FROM `information_schema`.`COLUMNS` WHERE `TABLE_SCHEMA` = DATABASE() AND `TABLE_NAME` = 'tgiann_exit_sleeping' AND `COLUMN_NAME` = 'sleepData' LIMIT 1")
    if not isV1 then return end
    if not config.autoCreateDatabase then
        error("tgiann_exit_sleeping is still the 1.x table: drop it and import sql_main.sql (README: Updating from 1.x)")
    end
    if tableExists(V1) then
        error(("tgiann_exit_sleeping is the 1.x table and %s exists too: drop the one you do not need"):format(V1))
    end
    if not tostring(MySQL.scalar.await("SELECT VERSION()")):find("MariaDB", 1, true) then
        error("the 1.x table can only be converted on MariaDB: drop tgiann_exit_sleeping and import sql_main.sql")
    end
    MySQL.query.await(("RENAME TABLE `tgiann_exit_sleeping` TO `%s`"):format(V1))
end

local function copyV1Rows()
    if not tableExists(V1) or not tableExists("tgiann_exit_sleeping") then return end
    -- newest first: the 1.x table could hold several rows of one character, INSERT IGNORE keeps the first
    local rows = MySQL.query.await(("SELECT `citizenid`, `sleepData`, `unixTime` FROM `%s` WHERE `citizenid` IS NOT NULL AND `unixTime` >= ? ORDER BY `unixTime` DESC"):format(V1), { os.time() - config.sleepingDay * 86400 }) or {}
    ---@type (string|integer)[][]
    local params = {}
    for i = 1, #rows do
        local ok, old = pcall(json.decode, rows[i].sleepData)
        if ok and type(old) == "table" and type(old.skinData) == "table" and type(old.playerCoords) == "table" then
            local animIndex = config.sleepAnimations[old.animationIndex] and old.animationIndex or 1
            params[#params + 1] = { rows[i].citizenid, json.encode({ skin = old.skinData, animIndex = animIndex, coords = old.playerCoords }), rows[i].unixTime }
        end
    end
    if #params > 0 then
        MySQL.prepare.await("INSERT IGNORE INTO `tgiann_exit_sleeping` (`citizenid`, `data`, `unixTime`) VALUES (?, ?, ?)", params)
    end
    MySQL.query.await(("DROP TABLE `%s`"):format(V1))
    lib.print.info(("1.x table converted, %d sleeping player(s) kept"):format(#params))
end

---@param name string
---@param fn function
---@return boolean
local function step(name, fn)
    local ok, err = pcall(fn)
    if not ok then lib.print.error(("%s: %s"):format(name, err)) end
    return ok
end

-- every step is guarded: the list is always marked loaded, or every loading player would wait for it forever
MySQL.ready(function()
    local rows = {}
    if step("1.x table", moveV1Table) then
        step("table creator", function() CreateDatabaseTable("sql_main.sql") end)
        step("1.x rows", copyV1Rows)
        step("loading sleeping players", function()
            MySQL.query.await('DELETE FROM `tgiann_exit_sleeping` WHERE `unixTime` < ?', { os.time() - config.sleepingDay * 86400 })
            rows = MySQL.query.await('SELECT `citizenid`, `data` FROM `tgiann_exit_sleeping`') or {}
        end)
    end
    Sleep.loadFromDb(rows)
end)
