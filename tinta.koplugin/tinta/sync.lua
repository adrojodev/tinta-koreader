--[[
Progress sync: offering a first save.

When you ask KOReader's sync plugin to pull your reading position and the
server has nothing for the book yet, the plugin only says "No progress found"
and stops. Tinta asks instead whether to save where you are now, so the book
has a position on the server from then on.

This only changes that one case, and only for a sync you started yourself
(Sync now, or pulling from the menu). Automatic syncing when a book opens or
closes is untouched, and so is everything the plugin does once the server
does have a position.

A sync you start yourself also takes the book's highlights and notes along,
when your server can store them: see notesync.lua.

How: the sync plugin fetches the position through its KOSyncClient, which
hands the server's answer to a callback. Tinta looks at that answer first.
]]

local logger = require("logger")
local ui = require("tinta/ui")

local sync = {}

-- True while the sync plugin is starting a pull the user asked for.
local user_asked = false

local function offerFirstSave()
    local reader = require("apps/reader/readerui").instance
    if not reader or not reader.kosync then return end
    require("tinta/sheet").Picker.show{
        title = "Nothing saved for this book yet",
        subtitle = "The sync server has no reading position for this book. "
            .. "Save where you are now, so your other devices can pick it up?",
        plain = true,
        options = {
            { text = "Save my place", value = "save" },
            { text = "Not now", value = "skip" },
        },
        on_pick = function(choice)
            if choice ~= "save" then return end
            local kosync = reader.kosync
            ui.try("saving reading progress", kosync.updateProgress, kosync, true, true)
        end,
    }
end

--- Hook into the sync plugin of the open book (safe to call for every book).
function sync.install(reader)
    local kosync = reader and reader.kosync
    if not kosync or type(kosync.getProgress) ~= "function" then return false end

    -- Remember whether a pull was asked for by the user, at the moment it starts.
    if not rawget(kosync, "tinta_get_progress") then
        local original = kosync.getProgress
        kosync.tinta_get_progress = original
        kosync.getProgress = function(self, ensure_networking, interactive)
            user_asked = interactive and true or false
            local ok, err = pcall(original, self, ensure_networking, interactive)
            user_asked = false
            if not ok then error(err, 0) end
            if interactive then
                ui.try("syncing notes too", require("tinta/notesync").alongside, reader)
            end
        end
        -- A push the user asked for takes the notes along as well.
        local push = kosync.updateProgress
        if type(push) == "function" then
            kosync.updateProgress = function(self, ensure_networking, interactive, ...)
                local results = { push(self, ensure_networking, interactive, ...) }
                if interactive then
                    ui.try("syncing notes too", require("tinta/notesync").alongside, reader)
                end
                return unpack(results)
            end
        end
    end

    -- Look at the server's answer before the plugin does.
    local ok, Client = pcall(require, "KOSyncClient")
    if not ok or type(Client) ~= "table" or type(Client.get_progress) ~= "function" then
        logger.dbg("Tinta: no KOSyncClient to hook")
        return false
    end
    if not Client.tinta_get_progress then
        Client.tinta_get_progress = Client.get_progress
        Client.get_progress = function(client, username, password, document, callback)
            local asked = user_asked
            return Client.tinta_get_progress(client, username, password, document, function(got, body)
                -- A good answer with no position in it: the book was never saved.
                if asked and got and type(body) == "table" and not body.percentage then
                    ui.try("offering a first save", offerFirstSave)
                    return
                end
                return callback(got, body)
            end)
        end
    end
    return true
end

return sync
