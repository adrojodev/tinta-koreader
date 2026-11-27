--[[
Running KOReader actions from Tinta's screens.

KOReader delivers actions to whatever widget is on top. Tinta's own screens
sit on top of the book or the file browser, so actions started from them are
handed straight to the book / file browser underneath instead.
]]

local Dispatcher = require("dispatcher")
local Event = require("ui/event")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local _ = require("gettext")

local actions = {}

--- The book that is open, or else the file browser.
function actions.base()
    local ReaderUI = require("apps/reader/readerui")
    if ReaderUI.instance then return ReaderUI.instance end
    local FileManager = require("apps/filemanager/filemanager")
    return FileManager.instance
end

function actions.inReader()
    return require("apps/reader/readerui").instance ~= nil
end

--- Send one event to the book / file browser.
function actions.event(name, ...)
    local base = actions.base()
    if not base then return false end
    return base:handleEvent(Event:new(name, ...))
end

--- Call fn(...) with every event KOReader sends meanwhile delivered to the
-- book / file browser instead of to whatever is on top.
function actions.towardBase(fn, ...)
    local base = actions.base()
    if not base then return false end
    local original = UIManager.sendEvent
    UIManager.sendEvent = function(_, event)
        return base:handleEvent(event)
    end
    local ok, err = pcall(fn, ...)
    UIManager.sendEvent = original
    if not ok then
        logger.warn("Tinta: action failed:", err)
    end
    return ok
end

--- Run a KOReader action table such as { toggle_wifi = true }.
function actions.run(list)
    if type(list) ~= "table" or next(list) == nil then return false end
    return actions.towardBase(Dispatcher.execute, Dispatcher, list)
end

--- A short name for an action table: the action's title, or "3 actions".
function actions.title(list)
    if type(list) ~= "table" then return nil end
    Dispatcher:init()
    local ok, text = pcall(Dispatcher.menuTextFunc, Dispatcher, list)
    if ok then return text end
    return nil
end

--- True when KOReader (or a plugin) provides the named action.
function actions.exists(name)
    Dispatcher:init()
    local ok, text = pcall(Dispatcher.getNameFromItem, Dispatcher, name, nil, true)
    return ok and text ~= nil and text ~= _("Unknown item")
end

return actions
