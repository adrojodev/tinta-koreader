-- Open every book in the test folder once and move through it, so Home has
-- reading history to show. Run this first on a fresh emulator.
local ReaderUI = require("apps/reader/readerui")
local Event = require("ui/event")
local lfs = require("libs/libkoreader-lfs")
local app = require("tinta/app")
local dir = (os.getenv("TINTA_BOOKS") or "/home/pi/tinta-emu/books") .. "/"
local books = {}
for name in lfs.dir(dir) do
    if name:match("%.epub$") then table.insert(books, name) end
end
table.sort(books)
for i, name in ipairs(books) do
    T.step(function() ReaderUI:showReader(dir .. name) end)
    T.wait(6)
    T.step(function()
        if ReaderUI.instance then
            ReaderUI.instance:handleEvent(Event:new("GotoPercent", (i * 13) % 70))
        end
    end)
    T.wait(1.5)
end
T.step(function() app.showHome() end)
T.wait(4)
T.shot("seed-home")
