-- "Sync now" when the server has nothing saved for the book: offer a first save.
-- The server is simulated: the sync plugin's network call is replaced by a stub.
local app = require("tinta/app")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local actions = require("tinta/actions")
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local answer, pushed, passed_on = {}, 0, 0

T.wait(4)
T.step(function() T.tap(700, 300) end)
T.wait(6)
T.step(function()
    local reader = ReaderUI.instance
    check("book is open", reader ~= nil)
    check("the sync plugin is there", reader.kosync ~= nil)
    local Client = require("KOSyncClient")
    check("Tinta hooked the sync client", Client.tinta_get_progress ~= nil)
    -- a pretend account and a pretend server
    reader.kosync.settings.username = "tester"
    reader.kosync.settings.userkey = "key"
    Client.tinta_get_progress = function(client, username, password, document, callback)
        callback(true, answer)
    end
    reader.kosync.updateProgress = function() pushed = pushed + 1 end
    -- the server has nothing for this book
    answer = {}
    actions.run({ kosync_pull_progress = true })
end)
T.shot("90-first-save")
T.step(function()
    check("empty server: Tinta asks about a first save", #app.sheets == 1)
    check("tapping Save my place", T.tapText("Save my place"))
end)
T.step(function()
    check("Save my place pushes the progress", pushed == 1)
    check("the sheet is gone", #app.sheets == 0)
    actions.run({ kosync_pull_progress = true })
end)
T.step(function() check("asking again: Not now", T.tapText("Not now")) end)
T.step(function()
    check("Not now pushes nothing", pushed == 1 and #app.sheets == 0)
    -- automatic sync must stay silent
    ReaderUI.instance.kosync.pull_timestamp = 0
    ReaderUI.instance.kosync:getProgress(true, false)
end)
T.step(function()
    check("automatic sync with an empty server asks nothing", #app.sheets == 0)
    -- the server does have a position: the plugin handles it as before
    local kosync = ReaderUI.instance.kosync
    answer = { percentage = kosync:getLastPercent(), progress = kosync:getLastProgress(),
               device = "Other", device_id = "x", timestamp = os.time() }
    actions.run({ kosync_pull_progress = true })
end)
T.shot("91-already-synced")
T.step(function()
    check("server has a position: Tinta does not step in", #app.sheets == 0)
    -- a failed request is passed on too
    answer = nil
    local Client = require("KOSyncClient")
    Client.tinta_get_progress = function(client, u, p, d, callback) callback(false, nil) end
    actions.run({ kosync_pull_progress = true })
end)
T.step(function() check("failed request: Tinta does not step in", #app.sheets == 0) T.tap(600, 900) end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
