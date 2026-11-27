--[[
Transfer & sync: the wireless and sync features KOReader spreads over
several menus, on one page. Rows only appear when the feature is available.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local actions = require("tinta/actions")
local app = require("tinta/app")
local data = require("tinta/data")
local ListScreen = require("tinta/listscreen")

local transfer = {}

-- Run a KOReader action that opens its own screen or dialog.
local function open(list)
    return function()
        actions.run(list)
    end
end

function transfer.new()
    return ListScreen:new{
        title = "Transfer & sync",
        build = function()
            local items = {}
            local function add(item) table.insert(items, item) end
            local in_reader = actions.inReader()

            if Device:hasWifiToggle() then
                add{ group = "Wireless" }
                add{
                    label = "Wi-Fi",
                    switch = data.wifiOn(),
                    callback = function(screen)
                        actions.run({ toggle_wifi = true })
                        -- Connecting takes a moment; show the new state once it settles.
                        UIManager:scheduleIn(3, function()
                            if app.screens[#app.screens] == screen then screen:refresh() end
                        end)
                    end,
                }
            end

            local sources = {}
            if actions.exists("calibre_start_connection") then
                table.insert(sources, { label = "Calibre", value = "Connect wirelessly",
                    callback = open({ calibre_start_connection = true }) })
            end
            if actions.exists("opds_show_catalog") and not in_reader then
                table.insert(sources, { label = "OPDS catalogs", value = "Browse and download",
                    callback = open({ opds_show_catalog = true }) })
            end
            if actions.exists("wallabag_download") then
                table.insert(sources, { label = "Wallabag", value = "Fetch articles",
                    callback = open({ wallabag_download = true }) })
            end
            if Device:canToggleMassStorage() then
                table.insert(sources, { label = "USB cable", value = "Connect to a computer",
                    callback = open({ start_usbms = true }) })
            end
            if #sources > 0 then
                add{ group = "Get books" }
                for _, item in ipairs(sources) do add(item) end
            end

            local sync = {}
            local sync_action = actions.exists("kosync_sync_now") and "kosync_sync_now"
                or (actions.exists("kosync_push_progress") and "kosync_push_progress")
            if sync_action then
                if in_reader then
                    table.insert(sync, { label = "Reading progress", value = "Sync this book now",
                        callback = open({ [sync_action] = true }) })
                else
                    table.insert(sync, { label = "Reading progress", value = "Open a book to sync it" })
                end
            end
            if in_reader and require("tinta/notesync").available(require("apps/reader/readerui").instance) then
                table.insert(sync, { label = "Highlights and notes", value = "Sync this book now",
                    callback = function()
                        require("tinta/app").closeAll()
                        require("tinta/notesync").syncNow(require("apps/reader/readerui").instance)
                    end })
            end
            if actions.exists("stats_sync") then
                table.insert(sync, { label = "Reading statistics", value = "Sync now",
                    callback = open({ stats_sync = true }) })
            end
            if #sync > 0 then
                add{ group = "Sync" }
                for _, item in ipairs(sync) do add(item) end
            end

            if #items == 0 then
                add{ label = "Nothing to set up on this device" }
            end
            return items
        end,
    }
end

return transfer
