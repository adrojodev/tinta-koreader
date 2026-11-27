--[[
The one place that knows which Tinta screens are open and how to move
between them: Home, the quick panel, and list screens such as Settings.
]]

local UIManager = require("ui/uimanager")
local actions = require("tinta/actions")
local data = require("tinta/data")

local app = {
    home = nil,          -- the Home screen while it is showing
    panel = nil,         -- the quick panel while it is showing
    bookmenu = nil,      -- the book menu while it is showing
    screens = {},        -- list screens, bottom to top
    sheets = {},         -- picker sheets
    pending_home = false -- set when a book is being closed in order to go Home
}

local function readerOpen()
    return require("apps/reader/readerui").instance ~= nil
end

--- True when one of Tinta's own screens is the top-most thing on screen.
function app.onTop()
    return app.home ~= nil or app.panel ~= nil or app.bookmenu ~= nil
        or #app.screens > 0 or #app.sheets > 0
end

function app.closeBookMenu()
    if app.bookmenu then
        UIManager:close(app.bookmenu)
        app.bookmenu = nil
    end
end

--- Open the book menu over the book being read (optionally on a given tab).
function app.showBookMenu(tab)
    if not readerOpen() then return false end
    app.closePanel()
    if app.bookmenu then return true end
    local BookMenu = require("tinta/bookmenu")
    local ok, menu = require("tinta/ui").try("building the book menu", BookMenu.new, BookMenu, { tab = tab })
    if not ok then return false end
    app.bookmenu = menu
    UIManager:show(menu)
    return true
end

function app.closePanel()
    if app.panel then
        UIManager:close(app.panel)
        app.panel = nil
    end
end

--- Close sheets, the panel and list screens, leaving Home (if any) in place.
function app.closeOverlays()
    for i = #app.sheets, 1, -1 do
        UIManager:close(app.sheets[i])
    end
    app.sheets = {}
    app.closePanel()
    for i = #app.screens, 1, -1 do
        UIManager:close(app.screens[i])
    end
    app.screens = {}
    app.closeBookMenu()
end

function app.closeAll()
    app.closeOverlays()
    if app.home then
        UIManager:close(app.home)
        app.home = nil
    end
end

function app.showHome()
    app.closeOverlays()
    if readerOpen() then
        -- Closing the book brings up the file browser; Tinta's file-browser
        -- side then puts Home on top of it (see main.lua).
        app.pending_home = true
        require("apps/reader/readerui").instance:onHome()
        return
    end
    if app.home then return end
    local Home = require("tinta/home")
    local ok, home = require("tinta/ui").try("building Home", Home.new, Home, {})
    if not ok then return false end
    app.home = home
    UIManager:show(app.home)
    return true
end

function app.togglePanel()
    if app.panel then
        app.closePanel()
        return
    end
    app.closeBookMenu()
    local Panel = require("tinta/panel")
    app.panel = Panel:new{}
    UIManager:show(app.panel)
end

function app.pushScreen(screen)
    table.insert(app.screens, screen)
    UIManager:show(screen)
end

function app.popScreen(screen)
    for i = #app.screens, 1, -1 do
        if app.screens[i] == screen then
            table.remove(app.screens, i)
            break
        end
    end
    UIManager:close(screen)
end

function app.showSheet(sheet)
    table.insert(app.sheets, sheet)
    UIManager:show(sheet)
end

function app.closeSheet(sheet)
    for i = #app.sheets, 1, -1 do
        if app.sheets[i] == sheet then
            table.remove(app.sheets, i)
            break
        end
    end
    UIManager:close(sheet)
end

function app.showSettings()
    app.closePanel()
    app.pushScreen(require("tinta/settings").new())
end

function app.showTransfer()
    app.closePanel()
    app.pushScreen(require("tinta/transfer").new())
end

--- The screen was rotated: lay every open Tinta screen out again.
function app.relayout()
    if app.home then app.home:refresh() end
    for _, screen in ipairs(app.screens) do screen:refresh() end
    for i = #app.sheets, 1, -1 do
        UIManager:close(app.sheets[i])
    end
    app.sheets = {}
    if app.panel then app.panel:onScreenResize() end
    if app.bookmenu then app.bookmenu:onScreenResize() end
    if app.onTop() then UIManager:setDirty("all", "full") end
end

function app.openBook(file)
    data.forgetLibrary() -- its progress is about to change
    app.closeAll()
    require("apps/reader/readerui"):showReader(file)
end

--- Show the file browser at `dir` (used by Library and Files on Home).
function app.browse(dir)
    app.closeAll()
    local FileManager = require("apps/filemanager/filemanager")
    local fm = FileManager.instance
    if fm and fm.file_chooser and dir then
        fm.file_chooser:changeToPath(dir)
    end
end

function app.showLibrary()
    app.closeOverlays()
    app.pushScreen(require("tinta/library").new())
end

function app.showFiles()
    app.closeOverlays()
    app.pushScreen(require("tinta/files").new())
end

--- KOReader's own file browser, for whatever Tinta's screens do not cover.
function app.showKOReaderBrowser()
    app.browse(data.libraryDir())
end

--- KOReader's own menus, kept reachable while Tinta grows.
function app.showClassicMenu()
    app.closePanel()
    local base = actions.base()
    if base and base.menu then
        base.menu:onShowMenu()
    end
end

function app.showClassicTextMenu()
    app.closePanel()
    local base = actions.base()
    if base and base.config then
        base.config:onShowConfigMenu()
    end
end

return app
