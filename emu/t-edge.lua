-- Rotation, a long title without a cover, and the shortcuts to KOReader's menus.
local app = require("tinta/app")
local actions = require("tinta/actions")
local data = require("tinta/data")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local function log(...) io.stderr:write("LOG " .. table.concat({...}, " ") .. "\n") end
local W, H = 1264, 1680

T.wait(3)
T.step(function() actions.run({ iterate_rotation = true }) end)
T.wait(1)
T.shot("40-home-landscape")
T.step(function() app.showSettings() end)
T.shot("41-settings-landscape")
T.step(function() app.closeOverlays() actions.event("SetRotationMode", 0) end)
T.wait(1)
T.shot("42-home-portrait-again")
-- a long title and no cover
T.step(function()
    local real = data.currentBook
    data.currentBook = function()
        local b = real()
        b.title = "El enemigo conoce el sistema: manipulación de ideas, personas e influencias después de la economía de la atención"
        b.authors = "Marta Peirano"
        b.file = "/nonexistent/none.epub"
        b.percent = 0.046
        b.pages = 431
        return b
    end
    app.home:refresh()
    data.currentBook = real
end)
T.shot("43-home-long-title")
-- into the book; panel; "Book menu"
T.step(function() app.home:refresh() T.tap(700, 300) end)
T.wait(5)
T.step(function() T.swipe(W / 2, 60, "south") end)
T.step(function() T.tap(330, 782) end)             -- "Book menu" pill
T.shot("44-koreader-book-menu")
T.step(function() UIManager:sendEvent(Event:new("Close")) end)
T.step(function() T.swipe(W / 2, 60, "south") end)
T.step(function() T.tap(940, 782) end)             -- "Text & layout" pill
T.shot("45-koreader-text-menu")
T.step(function() UIManager:sendEvent(Event:new("CloseConfigMenu")) end)
T.step(function() T.swipe(W / 2, 60, "south") end)
T.step(function() T.tap(1186, 54) end)             -- power icon
T.shot("46-power-menu")
T.step(function() log("panel:", tostring(app.panel ~= nil), "home:", tostring(app.home ~= nil)) end)
