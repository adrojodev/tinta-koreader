--[[
Library: every book as a cover, in a grid you page through.

Three orders (Recent, Title, Author). Under each cover: how far you are, or
"Finished", or "New". Tap a cover to read; hold it for more.
]]

local Blitbuffer = require("ffi/blitbuffer")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Cover = require("tinta/cover")
local ListScreen = require("tinta/listscreen")
local data = require("tinta/data")
local store = require("tinta/store")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local TABS = {
    { id = "recent", label = "Recent" },
    { id = "title", label = "Title" },
    { id = "author", label = "Author" },
}

local Library = ListScreen:extend{
    title = "Library",
}

function Library:init()
    self.tab = store.get("library_tab", "recent")
    self.actions = {
        { icon = "search", callback = function()
            require("tinta/actions").run({ file_search = true })
        end },
    }
    ListScreen.init(self)
end

function Library:freeCovers()
    for _, cover in ipairs(self.covers or {}) do cover:free() end
    self.covers = {}
end

function Library:tabsRow()
    local W = Screen:getWidth()
    local tab_w = math.floor((W - 2 * S(ui.PAD)) / #TABS)
    local row = HorizontalGroup:new{ ui.hspan(ui.PAD) }
    for _, tab in ipairs(TABS) do
        local on = tab.id == self.tab
        local cell = VerticalGroup:new{
            align = "center",
            CenterContainer:new{
                dimen = Geom:new{ w = tab_w, h = S(44) },
                ui.text(tab.label, on and "Bold" or "Medium", 16.5, { color = on and ui.BLACK or ui.TEXT2 }),
            },
            LineWidget:new{
                dimen = Geom:new{ w = tab_w - 2 * S(18), h = S(4) },
                background = on and ui.BLACK or ui.WHITE,
            },
        }
        table.insert(row, ui.tappable(cell, function()
            if self.tab == tab.id then return end
            self.tab = tab.id
            store.set("library_tab", tab.id)
            self.page = 1
            self:refresh()
        end))
    end
    return VerticalGroup:new{
        align = "left",
        row,
        LineWidget:new{ dimen = Geom:new{ w = W, h = math.max(1, S(1)) }, background = ui.LINE },
    }
end

--- A small rounded label under a cover.
local function pill(text, dark)
    local label = ui.text(text, "Bold", 10.5, { color = dark and ui.WHITE or ui.BLACK })
    return ui.box(label:getSize().w + 2 * S(8), S(20), label,
        { background = dark and ui.BLACK or ui.FILL, radius = S(10) })
end

function Library:cell(book, cell_w, cover_h)
    local cover = Cover:new{
        width = cell_w, height = cover_h,
        image = data.cover(book.file, S(140), S(210)),
        title = book.title,
    }
    table.insert(self.covers, cover)

    local caption
    if book.status == "complete" then
        caption = pill("FINISHED", true)
    elseif book.opened and book.percent then
        local percent = math.floor(book.percent * 100 + 0.5)
        local number = ui.text(percent .. "%", "SemiBold", 12.5)
        caption = HorizontalGroup:new{
            align = "center",
            ui.bar(cell_w - number:getSize().w - S(8), S(4), book.percent),
            ui.hspan(8),
            number,
        }
    else
        caption = pill("NEW", false)
    end
    local cell = VerticalGroup:new{
        align = "left",
        cover,
        VerticalSpan:new{ width = S(6) },
        ui.spread(cell_w, S(22), caption),
    }
    return ui.tappable(cell,
        function() require("tinta/app").openBook(book.file) end,
        function()
            require("tinta/bookactions").show(book.file, function() self:refresh() end)
        end)
end

function Library:layout()
    if self[1] then self[1]:free() end
    self:freeCovers()
    local W, H = Screen:getWidth(), Screen:getHeight()
    local inner = W - 2 * S(ui.PAD)
    local books = data.sortBooks(data.libraryBooks(), self.tab)

    local header = VerticalGroup:new{ align = "left", self:statusBar(), self:titleBar(), self:tabsRow() }
    local header_h = header:getSize().h

    local columns = ui.isLandscape() and 7 or 5
    local gap = S(16)
    local cell_w = math.floor((inner - (columns - 1) * gap) / columns)
    local cover_h = math.floor(cell_w * 1.5)
    local row_h = cover_h + S(28) + S(12)
    local available = H - header_h - S(53) - S(16)
    local rows = math.max(1, math.floor(available / row_h))
    local per_page = rows * columns

    self.page_count = math.max(1, math.ceil(#books / per_page))
    self.page = math.max(1, math.min(self.page, self.page_count))

    local column = VerticalGroup:new{ align = "left", header, VerticalSpan:new{ width = S(16) } }
    if #books == 0 then
        table.insert(column, HorizontalGroup:new{
            ui.hspan(ui.PAD),
            ui.box(inner, S(140), VerticalGroup:new{
                align = "center",
                ui.text("No books here yet", "Bold", 21),
                VerticalSpan:new{ width = S(6) },
                ui.text("Copy books to the device and they will show up.", "Medium", 15.5, { color = ui.TEXT2 }),
            }),
        })
    else
        local first = (self.page - 1) * per_page + 1
        for r = 0, rows - 1 do
            local line = HorizontalGroup:new{ align = "top", ui.hspan(ui.PAD) }
            local any = false
            for c = 0, columns - 1 do
                local book = books[first + r * columns + c]
                if book then
                    if c > 0 then table.insert(line, ui.hspan(16)) end
                    table.insert(line, self:cell(book, cell_w, cover_h))
                    any = true
                end
            end
            if any then
                table.insert(column, line)
                table.insert(column, VerticalSpan:new{ width = S(12) })
            end
        end
    end

    local body = OverlapGroup:new{ dimen = Geom:new{ w = W, h = H }, column }
    if self.page_count > 1 then
        table.insert(body, BottomContainer:new{
            dimen = Geom:new{ w = W, h = H },
            self:pager(self.page_count),
        })
    end
    self[1] = FrameContainer:new{
        width = W, height = H,
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0, padding = 0, margin = 0,
        body,
    }

    -- Covers that were not cached yet arrive a moment later.
    data.fetchMissingCovers(function()
        local app = require("tinta/app")
        if app.screens[#app.screens] == self then self:refresh() end
    end)
end

function Library:refresh()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    for _, event in pairs(self.ges_events) do event[1].range = self.dimen end
    self:layout()
    -- Covers are images: ask for dithering.
    UIManager:setDirty(self, function() return "ui", self.dimen, true end)
end

function Library:onCloseWidget()
    self:freeCovers()
    ListScreen.onCloseWidget(self)
end

local library = {}

function library.new()
    return Library:new{}
end

return library
