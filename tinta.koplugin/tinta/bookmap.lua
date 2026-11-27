--[[
Book map: the shape of the book at a glance.

At the top, one bar for the whole book with a mark where you are. Below it,
one row per chapter: its name, its pages, and a bar whose length shows how
long the chapter is next to the others. The part you have read is filled in,
notches show its sections, and dots mark pages with highlights or bookmarks.
Tap a chapter to go to it.
]]

local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local ListScreen = require("tinta/listscreen")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local bookmap = {}

--[[
MapBar: a bar standing for a run of pages.

  first, last     the pages it covers
  current         the page being read (filled up to it; marked if inside)
  notches         pages where a section starts
  marks           pages that carry a highlight or a bookmark
]]
local MapBar = Widget:extend{
    width = 0,
    first = 1,
    last = 1,
    current = 1,
    notches = nil,
    marks = nil,
    thick = 10,
}

function MapBar:getSize()
    return Geom:new{ w = self.width, h = S(self.thick) + S(12) }
end

function MapBar:xOf(page)
    local span = math.max(1, self.last - self.first + 1)
    return math.floor(self.width * (page - self.first) / span + 0.5)
end

function MapBar:paintTo(bb, x, y)
    local h = S(self.thick)
    local r = math.floor(h / 2)
    ui.fillRounded(bb, x, y, self.width, h, ui.TRACK, r)
    -- Read so far.
    if self.current > self.last then
        ui.fillRounded(bb, x, y, self.width, h, ui.BLACK, r)
    elseif self.current > self.first then
        local w = math.max(h, self:xOf(self.current))
        ui.fillRounded(bb, x, y, w, h, ui.BLACK, r)
    end
    -- Sections: thin white notches.
    for _, page in ipairs(self.notches or {}) do
        if page > self.first and page <= self.last then
            bb:paintRect(x + self:xOf(page), y, math.max(1, S(1)), h, ui.WHITE)
        end
    end
    -- Highlights and bookmarks: dots under the bar.
    local dot = S(5)
    for page in pairs(self.marks or {}) do
        if page >= self.first and page <= self.last then
            local cx = x + math.min(self.width - dot, math.max(0, self:xOf(page) - math.floor(dot / 2)))
            ui.fillRounded(bb, cx, y + h + S(4), dot, dot, ui.BLACK, math.floor(dot / 2))
        end
    end
    -- You are here.
    if self.current >= self.first and self.current <= self.last then
        local cx = x + math.min(self.width - S(3), math.max(0, self:xOf(self.current)))
        bb:paintRect(cx, y - S(3), S(3), h + S(6), ui.BLACK)
    end
end

--- The top-level chapters, with the pages each one covers.
local function chapters(toc, total)
    local top = math.huge
    for _, entry in ipairs(toc) do
        top = math.min(top, tonumber(entry.depth) or 1)
    end
    local list = {}
    for _, entry in ipairs(toc) do
        local page = tonumber(entry.page)
        if page then
            if (tonumber(entry.depth) or 1) == top then
                table.insert(list, { title = entry.title, first = page, notches = {}, entry = entry })
            elseif list[#list] then
                table.insert(list[#list].notches, page)
            end
        end
    end
    for i, chapter in ipairs(list) do
        local next_chapter = list[i + 1]
        chapter.last = math.max(chapter.first, (next_chapter and next_chapter.first - 1) or total)
        chapter.length = chapter.last - chapter.first + 1
    end
    return list
end

--- Show the map. Returns false when the book has no table of contents.
function bookmap.show()
    local app = require("tinta/app")
    local reader = require("apps/reader/readerui").instance
    if not reader or not reader.toc then return false end
    reader.toc:fillToc()
    local toc = reader.toc.toc
    if type(toc) ~= "table" or #toc == 0 then return false end

    local total = reader.document:getPageCount() or 1
    local current = reader:getCurrentPage() or 1
    local list = chapters(toc, total)
    if #list == 0 then return false end

    local marks = {}
    local annotations = reader.annotation and reader.annotation.annotations
    for _, item in ipairs(annotations or {}) do
        local page = tonumber(item.pageno)
        if page then marks[page] = true end
    end
    local longest = 1
    for _, chapter in ipairs(list) do longest = math.max(longest, chapter.length) end

    local screen
    screen = ListScreen:new{
        title = "Book map",
        header = function()
            local inner = Screen:getWidth() - 2 * S(ui.PAD)
            local percent = math.floor((total > 1 and (current - 1) / (total - 1) or 0) * 100 + 0.5)
            local starts = {}
            for _, chapter in ipairs(list) do table.insert(starts, chapter.first) end
            return VerticalGroup:new{
                align = "left",
                HorizontalGroup:new{
                    ui.hspan(ui.PAD),
                    ui.spread(inner, S(28),
                        ui.text("Page " .. current .. " of " .. total, "Medium", 15.5, { color = ui.TEXT2 }),
                        ui.text(percent .. "%", "Bold", 15.5)),
                },
                VerticalSpan:new{ width = S(6) },
                HorizontalGroup:new{
                    ui.hspan(ui.PAD),
                    MapBar:new{
                        width = inner, first = 1, last = total, current = current,
                        notches = starts, marks = marks, thick = 14,
                    },
                },
                VerticalSpan:new{ width = S(10) },
            }
        end,
        build = function()
            local items = {}
            local inner = Screen:getWidth() - 2 * S(ui.PAD)
            for _, chapter in ipairs(list) do
                local here = current >= chapter.first and current <= chapter.last
                table.insert(items, {
                    height = 78,
                    focus = here,
                    widget = function()
                        local pages = chapter.length == 1 and "1 page" or (chapter.length .. " pages")
                        local detail = ui.text(pages, "Medium", 14, { color = ui.TEXT2 })
                        local title = ui.text(tostring(chapter.title or ""):gsub("%s+", " "),
                            here and "Bold" or "Medium", 18,
                            { max_width = inner - detail:getSize().w - S(16) })
                        -- The longest chapter spans the full width; the others in proportion.
                        local bar_w = math.max(S(28), math.floor(inner * chapter.length / longest))
                        return VerticalGroup:new{
                            align = "left",
                            VerticalSpan:new{ width = S(12) },
                            HorizontalGroup:new{ ui.hspan(ui.PAD), ui.spread(inner, S(28), title, detail) },
                            VerticalSpan:new{ width = S(8) },
                            HorizontalGroup:new{
                                ui.hspan(ui.PAD),
                                MapBar:new{
                                    width = bar_w, first = chapter.first, last = chapter.last,
                                    current = current, notches = chapter.notches, marks = marks,
                                },
                            },
                            VerticalSpan:new{ width = S(8) },
                        }
                    end,
                    callback = function()
                        app.popScreen(screen)
                        if reader.link then reader.link:addCurrentLocationToStack() end
                        local entry = chapter.entry
                        if entry.xpointer then
                            reader:handleEvent(Event:new("GotoXPointer", entry.xpointer, entry.xpointer))
                        else
                            reader:handleEvent(Event:new("GotoPage", chapter.first))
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

return bookmap
