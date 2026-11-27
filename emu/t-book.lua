-- The book menu: opening it, each tab, and that its controls really change the book.
local app = require("tinta/app")
local bookopts = require("tinta/bookopts")
local ReaderUI = require("apps/reader/readerui")
local W, H = 1264, 1680
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local function zoneIndex(id)
    for i, zone in ipairs(ReaderUI.instance._ordered_touch_zones) do
        if zone.def.id == id then return i end
    end
end
local before = {}

T.wait(4)
T.step(function() require("tinta/store").set("tap_menu", nil) T.tap(700, 300) end)
T.wait(6)
T.step(function()
    check("book is open", ReaderUI.instance ~= nil)
    local menu, link, hl, fwd = zoneIndex("tinta_book_menu_tap"), zoneIndex("tap_link"), zoneIndex("readerhighlight_tap"), zoneIndex("tap_forward")
    io.stderr:write(string.format("zone order: link=%s highlight=%s menu=%s forward=%s\n", tostring(link), tostring(hl), tostring(menu), tostring(fwd)))
    check("menu tap comes after link and highlight taps, before page turns",
        menu and link and hl and fwd and link < menu and hl < menu and menu < fwd)
end)
-- taps on the left and right still turn pages
T.step(function() before.page = ReaderUI.instance:getCurrentPage() T.tap(W - 100, H / 2) end)
T.step(function() check("tap on the right turns the page", ReaderUI.instance:getCurrentPage() == before.page + 1) T.tap(60, H / 2) end)
T.step(function() check("tap on the left goes back", ReaderUI.instance:getCurrentPage() == before.page) end)
-- tap in the middle
T.step(function() T.tap(W / 2, H / 2) end)
T.shot("70-navigate")
T.step(function()
    check("tap in the middle opens the book menu", app.bookmenu ~= nil)
    before.navigate_h = app.bookmenu.sheet_dimen.h
end)
-- next chapter, then back to where I was
T.step(function() before.page = ReaderUI.instance:getCurrentPage() check("tapping Next chapter", T.tapText("Next chapter")) end)
T.shot("70b-after-next-chapter")
T.step(function()
    io.stderr:write("page " .. before.page .. " -> " .. ReaderUI.instance:getCurrentPage() .. "\n")
    check("Next chapter moved forward", ReaderUI.instance:getCurrentPage() > before.page)
    check("tapping Back to where I was", T.tapText("Back to where I was"))
end)
T.step(function() check("back on the page I left", ReaderUI.instance:getCurrentPage() == before.page) end)
-- drag the progress bar
T.step(function()
    local slider
    local function walk(w, d)
        if type(w) ~= "table" or d > 40 or slider then return end
        if w.style == "line" and w.on_change then slider = w return end
        for _, c in ipairs(w) do walk(c, d + 1) end
    end
    walk(app.bookmenu, 0)
    local y = slider.dimen.y + slider.dimen.h / 2
    T.drag(slider.dimen.x + slider.dimen.w * 0.36, y, slider.dimen.x + slider.dimen.w * 0.6, y, 500)
end)
T.wait(1)
T.step(function()
    io.stderr:write("after scrub: page " .. ReaderUI.instance:getCurrentPage() .. "\n")
    check("dragging the progress bar moves through the book", ReaderUI.instance:getCurrentPage() > before.page + 50)
    T.tapText("Back to where I was")
end)
-- Font tab
T.step(function() check("tapping the Font tab", T.tapText("Font")) end)
T.shot("71-font")
T.step(function()
    check("Font tab is showing", app.bookmenu and app.bookmenu.tab == "font")
    before.size = bookopts.get("font_size")
    before.pages = ReaderUI.instance.document:getPageCount()
    before.face = bookopts.fontFace()
    io.stderr:write("font: " .. tostring(before.face) .. " size " .. tostring(before.size) .. " pages " .. before.pages .. "\n")
end)
-- drag the size slider to the right (real drag)
T.step(function()
    local row_y = app.bookmenu.sheet_dimen.y
    -- find the first line slider
    local slider
    local function walk(w, d)
        if type(w) ~= "table" or d > 40 or slider then return end
        if w.style == "line" and w.on_change then slider = w return end
        for _, c in ipairs(w) do walk(c, d + 1) end
    end
    walk(app.bookmenu, 0)
    before.slider = slider
    local y = slider.dimen.y + slider.dimen.h / 2
    T.drag(slider.dimen.x + slider.dimen.w * 0.3, y, slider.dimen.x + slider.dimen.w * 0.7, y, 500)
end)
T.wait(3)
T.shot("72-font-bigger")
T.step(function()
    local size, pages = bookopts.get("font_size"), ReaderUI.instance.document:getPageCount()
    io.stderr:write("after drag: size " .. tostring(size) .. " pages " .. pages .. "\n")
    check("dragging the size slider changes the font size", size ~= before.size)
    check("the book was laid out again", pages ~= before.pages)
    check("the menu is still open", app.bookmenu ~= nil)
end)
-- the small buttons beside the sliders change one fine step
T.step(function()
    before.line = bookopts.get("line_spacing")
    before.weight = bookopts.get("font_base_weight")
    before.size2 = bookopts.get("font_size")
    check("tapping + beside Line space", T.tapIcon("plus", 2))
end)
T.wait(2)
T.step(function()
    check("Line space went up by exactly 1", bookopts.get("line_spacing") == before.line + 1)
    check("tapping - beside Weight", T.tapIcon("minus", 1))
end)
T.wait(2)
T.step(function()
    check("Weight went down by exactly 0.25", bookopts.get("font_base_weight") == before.weight - 0.25)
    check("tapping the small A", T.tapText("A"))
end)
T.wait(2)
T.shot("72b-font-fine")
T.step(function()
    check("Size went down by exactly 0.5", bookopts.get("font_size") == before.size2 - 0.5)
    bookopts.set("line_spacing", before.line)
    bookopts.set("font_base_weight", before.weight)
    app.bookmenu:reload()
end)
T.wait(2)
-- More typography -> Kerning picker
T.step(function() check("opening More typography", T.tapText("More typography")) end)
T.shot("73-typography")
T.step(function() before.kerning = bookopts.get("font_kerning") check("opening Kerning", T.tapText("Kerning")) end)
T.shot("74-kerning-picker")
T.step(function() check("picking a kerning choice", T.tapText("Fast")) end)
T.wait(2)
T.step(function()
    io.stderr:write("kerning " .. tostring(before.kerning) .. " -> " .. tostring(bookopts.get("font_kerning")) .. "\n")
    check("kerning changed", bookopts.get("font_kerning") == 1)
    T.tapText("More typography")
end)
-- All fonts
T.step(function() check("opening All fonts", T.tapText("All fonts")) end)
T.wait(1)
T.shot("75-font-previewer")
T.step(function()
    local faces = bookopts.fontFaces()
    io.stderr:write(#faces .. " fonts available\n")
    for _, name in ipairs(faces) do
        if name ~= before.face and not before.other then before.other = name end
    end
    check("previewing another font: " .. tostring(before.other), T.tapText(before.other))
end)
T.shot("76-font-previewing")
T.step(function() check("Use this font", T.tapText("Use this font")) end)
T.wait(3)
T.shot("77-font-applied")
T.step(function()
    check("the book's typeface changed", bookopts.fontFace() == before.other)
    check("back on the book menu", app.bookmenu ~= nil and #app.screens == 0)
end)
-- Layout
T.step(function() T.tapText("Layout") end)
T.shot("78-layout")
T.step(function() before.view = bookopts.get("view_mode") check("opening Page turning", T.tapText("Page turning")) end)
T.shot("79-view-picker")
T.step(function() require("tinta/app").closeOverlays() end)
T.step(function() T.tap(W / 2, H / 2) end)
T.step(function() T.tapText("Layout") end)
T.step(function() T.tapText("More layout") end)
T.shot("80-more-layout")
T.step(function() app.bookmenu.view = nil app.bookmenu.tab = "notes" app.bookmenu:reload() end)
T.shot("81-notes")
T.step(function() before.notes_h = app.bookmenu.sheet_dimen.h end)
T.step(function() check("bookmarking the page", T.tapText("Bookmark this page")) end)
T.shot("82-notes-bookmarked")
T.step(function()
    local ui = ReaderUI.instance
    check("the page is bookmarked", ui.bookmark:isPageBookmarked() and true or false)
    T.tapText("Bookmarked")
end)
T.step(function() app.bookmenu.tab = "book" app.bookmenu:reload() end)
T.shot("83-book")
T.step(function()
    local h = app.bookmenu.sheet_dimen.h
    io.stderr:write("sheet height: navigate " .. before.navigate_h .. ", notes " .. tostring(before.notes_h) .. ", book " .. h .. "\n")
    check("the sheet is only as tall as each tab needs", before.notes_h < before.navigate_h)
end)
-- landscape
T.step(function() app.bookmenu.tab = "font" app.bookmenu:reload() ReaderUI.instance:handleEvent(require("ui/event"):new("SetRotationMode", 1)) end)
T.wait(3)
T.shot("84-font-landscape")
T.step(function() check("menu survives rotation", app.bookmenu ~= nil) ReaderUI.instance:handleEvent(require("ui/event"):new("SetRotationMode", 0)) end)
T.wait(3)
-- tap outside closes
T.step(function() T.tap(W / 2, 400) end)
T.step(function() check("tap on the page closes the menu", app.bookmenu == nil) end)
-- restore the book
T.step(function()
    bookopts.set("font_size", before.size)
    bookopts.set("font_kerning", before.kerning)
    bookopts.setFontFace(before.face)
end)
T.wait(3)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
