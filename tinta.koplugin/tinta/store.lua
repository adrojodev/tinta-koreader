--[[ Tinta's own settings, kept in settings/tinta.lua next to KOReader's. ]]

local DataStorage = require("datastorage")
local LuaSettings = require("luasettings")

local store = {}

local settings

local function open()
    if not settings then
        settings = LuaSettings:open(DataStorage:getSettingsDir() .. "/tinta.lua")
    end
    return settings
end

function store.get(key, default)
    local value = open():readSetting(key)
    if value == nil then return default end
    return value
end

function store.set(key, value)
    local s = open()
    if value == nil then
        s:delSetting(key)
    else
        s:saveSetting(key, value)
    end
    s:flush()
end

--- The raw table, for code (like KOReader's action menu) that edits a key in place.
function store.table()
    return open().data
end

function store.flush()
    open():flush()
end

return store
