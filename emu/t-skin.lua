-- The redesigned screens: Library, Files, Contents, Book map, highlight sheets,
-- the dictionary window and the USB question.
local app = require("tinta/app")
local ReaderUI = require("apps/reader/readerui")
local UIManager = require("ui/uimanager")
local Event = require("ui/event")
local W, H = 1264, 1680
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local function closeTop() UIManager:sendEvent(Event:new("Close")) end
local before = {}
-- Tap the middle of the newest highlight, wherever it is on this page.
local function tapHighlight()
    local reader = ReaderUI.instance
    local newest = #reader.annotation.annotations
    local boxes = reader.view.highlight.visible_boxes or {}
    for _, entry in ipairs(boxes) do
        if entry.index == newest and entry.rect then
            T.tap(entry.rect.x + entry.rect.w / 2, entry.rect.y + entry.rect.h / 2)
            return true
        end
    end
    io.stderr:write("tapHighlight: the highlight is not on screen\n")
    return false
end

T.wait(4)
-- Library
T.step(function() require("tinta/store").set("tap_menu", nil) check("opening Library from Home", T.tapText("Library")) end)
T.wait(3)
T.shot("L1-library")
T.step(function()
    check("Library is a Tinta screen", #app.screens == 1 and app.screens[1].title == "Library")
    check("switching to Title order", T.tapText("Title"))
end)
T.wait(1)
T.shot("L2-library-title")
T.step(function() check("the Title tab is selected", app.screens[1].tab == "title") T.tapText("Recent") end)
-- Files
T.step(function() app.closeOverlays() check("opening Files from Home", T.tapText("Files")) end)
T.wait(1)
T.shot("L3-files")
T.step(function()
    check("Files is a Tinta screen", #app.screens == 1)
    before.path = app.screens[1].path
    check("opening a folder", T.tapText("tinta-emu"))
end)
T.step(function() check("the folder opened", app.screens[1].path ~= before.path) T.tapText("books") end)
T.wait(1)
T.shot("L4-files-books")
T.step(function() app.screens[1]:back() end)
T.step(function() check("back goes up one folder", app.screens[1] and app.screens[1].path:match("tinta%-emu$") ~= nil) app.closeOverlays() end)
-- into a book
T.step(function() T.tap(700, 300) end)
T.wait(6)
T.step(function() ReaderUI.instance:handleEvent(Event:new("ShowToc")) end)
T.wait(1)
T.step(function() check("Contents is Tinta's list", #app.screens == 1) app.closeOverlays() end)
-- book map
T.step(function() ReaderUI.instance:handleEvent(Event:new("ShowBookMap")) end)
T.wait(1)
T.shot("L5-bookmap")
T.step(function()
    check("the Book map is a Tinta screen", #app.screens == 1 and app.screens[1].title == "Book map")
    before.page = ReaderUI.instance:getCurrentPage()
    check("tapping a chapter in the map", T.tapText("Part 4: From Cornell to Caltech, with a Touch of Brazil"))
end)
T.wait(2)
T.step(function()
    check("the map took us to that chapter", #app.screens == 0 and ReaderUI.instance:getCurrentPage() ~= before.page)
    ReaderUI.instance:handleEvent(Event:new("GotoPage", before.page))
end)
T.wait(1)
-- dictionary
T.step(function()
    ReaderUI.instance.dictionary:showDict("plutonium", {
        { dict = "Oxford Dictionary of English", word = "plutonium",
          definition = "plutonium /pluːˈtəʊnɪəm/\nnoun [mass noun]\nthe chemical element of atomic number 94, a dense silvery radioactive metal of the actinide series, used as a fuel in nuclear reactors and as an explosive in nuclear fission weapons.\n\nORIGIN 1940s: from Pluto, on the pattern of neptunium (Pluto being the next planet beyond Neptune)." },
        { dict = "Second dictionary", word = "plutonium", definition = "A radioactive metallic element." },
    })
end)
T.wait(1)
T.shot("L6-dictionary")
T.step(function() closeTop() end)
T.wait(1)
-- select text: the selection sheet
T.step(function() T.fingerDown(480, 700) end)
T.wait(1.5)
T.step(function() T.fingerUp(760, 700) end)
T.wait(1)
T.shot("L7-selection-sheet")
T.step(function()
    check("selecting text shows Tinta's sheet", #app.sheets == 1)
    check("tapping Highlight", T.tapText("Highlight"))
end)
T.wait(1)
T.step(function()
    local n = #ReaderUI.instance.annotation.annotations
    check("the text is highlighted and the sheet is gone", n >= 1 and #app.sheets == 0)
    before.count = n
end)
-- tap the highlight: the edit sheet
T.step(function() tapHighlight() end)
T.wait(1)
T.shot("L8-highlight-sheet")
T.step(function()
    check("tapping a highlight shows Tinta's sheet, not the book menu", #app.sheets == 1 and app.bookmenu == nil)
    local item = ReaderUI.instance.annotation.annotations[before.count]
    before.color, before.drawer = item.color, item.drawer
    -- the fourth swatch
    local swatches = {}
    local function walk(w, d)
        if type(w) ~= "table" or d > 40 then return end
        if rawget(w, "ges_events") and w.ges_events.TintaTap and w[1] and rawget(w[1], "color") then table.insert(swatches, w) end
        for _, c in ipairs(w) do walk(c, d + 1) end
    end
    walk(app.sheets[1], 0)
    io.stderr:write(#swatches .. " colour swatches\n")
    local s = swatches[4]
    if s then T.tap(s.dimen.x + s.dimen.w / 2, s.dimen.y + s.dimen.h / 2) end
end)
T.wait(1)
T.step(function()
    local item = ReaderUI.instance.annotation.annotations[before.count]
    io.stderr:write("colour " .. tostring(before.color) .. " -> " .. tostring(item.color) .. "\n")
    check("tapping a swatch changes the colour, sheet stays open", item.color ~= before.color and #app.sheets == 1)
    check("tapping the Underline style", T.tapText("Underline"))
end)
T.wait(1)
T.shot("L9-highlight-sheet-changed")
T.step(function()
    local item = ReaderUI.instance.annotation.annotations[before.count]
    check("the style changed", item.drawer == "underscore")
    check("opening the note editor", T.tapText("Add a note"))
end)
T.wait(1.5)
T.shot("L10-note")
T.step(function()
    -- close KOReader's note editor (whatever is above the book)
    while #UIManager._window_stack > 1 do
        UIManager:close(UIManager._window_stack[#UIManager._window_stack].widget)
    end
end)
T.wait(1)
T.step(function() app.closeOverlays() tapHighlight() end)
T.wait(1)
T.step(function() check("deleting the highlight", T.tapText("Delete")) end)
T.wait(1)
T.step(function() check("the highlight is gone", #ReaderUI.instance.annotation.annotations == before.count - 1) end)
-- the USB question
T.step(function()
    app.closeOverlays()
    local ConfirmBox = require("ui/widget/confirmbox")
    before.shared, before.cancelled = false, false
    UIManager:show(ConfirmBox:new{
        text = "Share storage via USB?",
        ok_text = "Share",
        ok_callback = function() before.shared = true end,
        cancel_callback = function() before.cancelled = true end,
    })
end)
T.wait(1)
T.shot("L11-usb")
T.step(function() check("tapping Share", T.tapText("Share")) end)
T.step(function()
    check("Share runs the same action as before", before.shared and not before.cancelled)
    local ConfirmBox = require("ui/widget/confirmbox")
    UIManager:show(ConfirmBox:new{
        text = "Share storage via USB?", ok_text = "Share",
        ok_callback = function() end, cancel_callback = function() before.cancelled = true end,
    })
end)
T.step(function() T.tap(W / 2, 300) end)
T.step(function() check("tapping outside cancels", before.cancelled) end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
