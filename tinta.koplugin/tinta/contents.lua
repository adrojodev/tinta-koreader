--[[
Contents: the book's table of contents as a plain Tinta list.

Every chapter is a row, sub-chapters are indented, the page number sits on
the right, and the chapter you are in is marked. The list opens on the page
that holds the current chapter.
]]

local Event = require("ui/event")
local ListScreen = require("tinta/listscreen")

local contents = {}

--- Show the list. Returns false when the book has no table of contents.
function contents.show()
    local app = require("tinta/app")
    local reader = require("apps/reader/readerui").instance
    if not reader or not reader.toc then return false end
    reader.toc:fillToc()
    local toc = reader.toc.toc
    if type(toc) ~= "table" or #toc == 0 then return false end
    local current = reader.toc:getTocIndexByPage(reader:getCurrentPage())

    local screen
    screen = ListScreen:new{
        title = "Contents",
        build = function()
            local items = {}
            for i, entry in ipairs(toc) do
                local depth = math.max(1, tonumber(entry.depth) or 1)
                local here = i == current
                table.insert(items, {
                    label = tostring(entry.title or ""):gsub("%s+", " "),
                    value = entry.page and tostring(entry.page) or nil,
                    indent = math.min(depth - 1, 4) * 22,
                    bold = here,
                    highlight = here,
                    focus = here,
                    plain = true,
                    callback = function()
                        app.popScreen(screen)
                        if reader.link then reader.link:addCurrentLocationToStack() end
                        if entry.xpointer then
                            reader:handleEvent(Event:new("GotoXPointer", entry.xpointer, entry.xpointer))
                        else
                            reader:handleEvent(Event:new("GotoPage", entry.page))
                        end
                    end,
                })
            end
            return items
        end,
    }
    app.pushScreen(screen)
    return true
end

return contents
