-- Real finger drags (pan events, then swipe or pan_release), as on the device.
local app = require("tinta/app")
local ReaderUI = require("apps/reader/readerui")
local FileManager = require("apps/filemanager/filemanager")
local W, H = 1264, 1680
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local function koMenuOpen()
    local ui = ReaderUI.instance or FileManager.instance
    return ui and ui.menu and ui.menu.menu_container ~= nil
end
local function koConfigOpen()
    local ui = ReaderUI.instance
    return ui and ui.config and ui.config.config_dialog ~= nil
end
local function closeKoMenus()
    local ui = ReaderUI.instance or FileManager.instance
    if ui and ui.menu and ui.menu.menu_container then
        if ui.menu.onCloseReaderMenu then ui.menu:onCloseReaderMenu() else ui.menu:onCloseFileManagerMenu() end
    end
    if ui and ui.config and ui.config.config_dialog then ui.config:onCloseConfigMenu() end
end
local page_before

T.wait(4)
-- On Home
T.step(function() io.stderr:write("gestures: " .. T.drag(W/2, 40, W/2, 520, 200) .. "\n") end)
T.step(function() check("Home: fast drag down opens the panel", app.panel ~= nil) app.closePanel() end)
T.step(function() T.drag(W/2, 40, W/2, 520, 1300) end)
T.step(function() check("Home: slow drag down opens the panel", app.panel ~= nil) app.closePanel() end)

-- The light slide on the left edge still works while Home is showing
T.step(function()
    local powerd = require("device"):getPowerDevice()
    powerd:setIntensity(math.floor(powerd.fl_max / 2))
    local before = powerd:frontlightIntensity()
    T.drag(50, 1300, 50, 500, 200)
    check("Home: left-edge slide up raises the light", powerd:frontlightIntensity() > before)
    check("Home: left-edge slide leaves Home in place", app.home ~= nil and app.panel == nil)
end)
-- In a book
T.step(function() T.tap(700, 300) end)
T.wait(6)
T.step(function() check("book is open", ReaderUI.instance ~= nil) end)
T.step(function() io.stderr:write("gestures: " .. T.drag(W/2, 40, W/2, 520, 200) .. "\n") end)
T.shot("60-book-fast-drag-down")
T.step(function()
    check("book: fast drag down opens the panel", app.panel ~= nil)
    check("book: fast drag down does NOT open KOReader's menu", not koMenuOpen())
    app.closePanel() closeKoMenus()
end)
T.step(function() io.stderr:write("gestures: " .. T.drag(W/2, 40, W/2, 520, 1300) .. "\n") end)
T.step(function()
    check("book: slow drag down opens the panel", app.panel ~= nil)
    check("book: slow drag down does NOT open KOReader's menu", not koMenuOpen())
    app.closePanel() closeKoMenus()
end)
-- A swipe that starts a little lower, in the middle: KOReader listens down to
-- one fifth of the screen there, so Tinta has to as well.
T.step(function() T.drag(W/2, H * 0.16, W/2, H * 0.16 + 480, 200) end)
T.step(function()
    check("book: drag down starting lower in the middle opens the panel", app.panel ~= nil)
    check("book: ...and not KOReader's menu", not koMenuOpen())
    app.closePanel() closeKoMenus()
end)
T.step(function() T.drag(W/2, H * 0.84, W/2, H * 0.84 - 480, 200) end)
T.step(function()
    check("book: drag up starting higher in the middle opens the book menu", app.bookmenu ~= nil)
    check("book: ...and not KOReader's text menu", not koConfigOpen())
    app.closeBookMenu() closeKoMenus()
end)
-- ordinary reading gestures must be untouched
T.step(function() page_before = ReaderUI.instance:getCurrentPage() T.drag(W*0.8, H/2, W*0.3, H/2, 180) end)
T.step(function() check("book: sideways swipe still turns the page", ReaderUI.instance:getCurrentPage() ~= page_before) end)
T.step(function() T.drag(W/2, H*0.4, W/2, H*0.7, 200) end)
T.step(function() check("book: drag in the middle opens nothing", app.panel == nil and not koMenuOpen() and ReaderUI.instance ~= nil) end)
T.step(function() T.drag(60, 40, 60, 520, 200) end)
T.step(function()
    check("book: drag down in the top-left corner still opens KOReader's menu", koMenuOpen() and app.panel == nil)
    closeKoMenus()
end)
-- With the corner switch off, KOReader's menu stays shut in the corners
T.step(function() require("tinta/store").set("corner_menus", false) T.drag(60, 40, 60, 520, 200) end)
T.step(function()
    check("corner switch off: a corner drag does not open KOReader's menu", not koMenuOpen())
    check("corner switch off: ...and Tinta opens nothing there either", app.panel == nil and app.bookmenu == nil)
    closeKoMenus()
end)
T.step(function() T.drag(W/2, 40, W/2, 520, 200) end)
T.step(function()
    check("corner switch off: the middle still opens the panel", app.panel ~= nil)
    app.closePanel()
    require("tinta/store").set("corner_menus", nil)
end)
-- bottom edge: the book menu while reading
T.step(function() io.stderr:write("gestures: " .. T.drag(W/2, H - 40, W/2, H - 520, 200) .. "\n") end)
T.shot("61-after-fast-drag-up")
T.step(function()
    check("book: fast drag up opens the book menu", app.bookmenu ~= nil)
    check("book: fast drag up does NOT open KOReader's text menu", not koConfigOpen())
    check("book: fast drag up does not leave the book", ReaderUI.instance ~= nil and app.home == nil)
end)
-- dragging the menu down closes it
T.step(function()
    local top = app.bookmenu.sheet_dimen.y
    T.drag(W/2, top + 40, W/2, top + 500, 200)
end)
T.step(function() check("book: dragging the menu down closes it", app.bookmenu == nil) end)
T.step(function() T.drag(W/2, H - 40, W/2, H - 520, 1300) end)
T.step(function()
    check("book: slow drag up opens the book menu", app.bookmenu ~= nil)
    app.closeBookMenu()
end)
-- Home from the quick panel
T.step(function() T.drag(W/2, 40, W/2, 520, 200) end)
T.step(function() check("book: Home tile in the quick panel", T.tapText("Home")) end)
T.wait(3)
T.step(function() check("the Home tile goes Home", app.home ~= nil and ReaderUI.instance == nil) end)

-- In the file browser
T.step(function() app.showKOReaderBrowser() end)
T.step(function() T.drag(W/2, 40, W/2, 520, 200) end)
T.step(function()
    check("browser: fast drag down opens the panel", app.panel ~= nil)
    check("browser: fast drag down does NOT open KOReader's menu", not koMenuOpen())
    app.closePanel() closeKoMenus()
end)
T.step(function() T.drag(W/2, 40, W/2, 520, 1300) end)
T.step(function() check("browser: slow drag down opens the panel", app.panel ~= nil) app.closePanel() closeKoMenus() end)
T.step(function() T.drag(W/2, H * 0.16, W/2, H * 0.16 + 480, 200) end)
T.step(function()
    check("browser: drag down starting lower in the middle opens the panel", app.panel ~= nil)
    check("browser: ...and not KOReader's menu", not koMenuOpen())
    app.closePanel() closeKoMenus()
end)
T.step(function() T.drag(W/2, H - 40, W/2, H - 520, 200) end)
T.wait(1)
T.step(function() check("browser: drag up from the bottom does nothing", app.home == nil and app.bookmenu == nil and app.panel == nil) end)
T.step(function() T.drag(W/2, 40, W/2, 520, 200) end)
T.step(function() check("browser: Home tile in the quick panel", T.tapText("Home")) end)
T.wait(1)
T.step(function() check("browser: the Home tile goes Home", app.home ~= nil) end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
