-- "More actions" list, landscape, dark mode, and the KOReader menu shortcuts.
local app = require("tinta/app")
local actions = require("tinta/actions")
local store = require("tinta/store")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local function log(...) io.stderr:write("LOG " .. table.concat({...}, " ") .. "\n") end

T.wait(3)
T.step(function() store.set("power_press", nil) app.showSettings() end)
T.step(function() T.tap(400, 356) end)             -- Power button
T.step(function() T.tap(400, 1590) end)            -- More actions
T.shot("30-more-actions")
T.step(function() UIManager:sendEvent(Event:new("Close")) end)
T.shot("31-after-more")
T.step(function() app.closeOverlays() end)
-- landscape
T.step(function() actions.run({ iterate_rotation = true }) end)
T.wait(1)
T.shot("32-home-landscape")
T.step(function() app.togglePanel() end)
T.shot("33-panel-landscape")
T.step(function() app.closePanel() actions.event("SetRotationMode", 0) end)
T.wait(1)
-- dark mode
T.step(function() actions.run({ night_mode = true }) end)
T.wait(1)
T.shot("34-home-dark")
T.step(function() actions.run({ night_mode = true }) end)
-- Library closes Home and shows the file browser
T.step(function() app.showKOReaderBrowser() end)
T.shot("35-library")
-- back Home with the edge swipe, from the file browser
T.step(function() T.swipe(632, 1620, "north") end)
T.wait(1)
T.shot("36-home-from-browser")
T.step(function() log("home showing:", tostring(app.home ~= nil)) end)
