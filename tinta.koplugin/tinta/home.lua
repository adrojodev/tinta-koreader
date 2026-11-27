--[[
Home: the hub. A continue-reading block, a shelf of recent books and five
rows. Shown on top of KOReader's file browser.
]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local RenderImage = require("ui/renderimage")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local datetime = require("datetime")
local app = require("tinta/app")
local Cover = require("tinta/cover")
local data = require("tinta/data")
local edges = require("tinta/edges")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

-- ---------------------------------------------------------------------------

local Home = InputContainer:extend{
    covers_fullscreen = true,
    name = "tinta_home",
}

function Home:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        TintaSwipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        TintaPan = { GestureRange:new{ ges = "pan", range = self.dimen } },
        TintaPanRelease = { GestureRange:new{ ges = "pan_release", range = self.dimen } },
        TintaTouch = { GestureRange:new{ ges = "touch", range = self.dimen } },
    }
    self.edges = edges.tracker()
    self:build()
    self.tick = function()
        self:updateStatusBar()
        self:scheduleTick()
    end
    self:scheduleTick()
end

function Home:scheduleTick()
    UIManager:scheduleIn(61 - tonumber(os.date("%S")), self.tick)
end

function Home:statusBar()
    local W = Screen:getWidth()
    local clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
    local left = ui.text(os.date("%a %d %b") .. " · " .. clock, "SemiBold", 14.5)
    local right = HorizontalGroup:new{ align = "center" }
    if data.wifiOn() then
        table.insert(right, ui.icon("wifi", 20))
        table.insert(right, ui.hspan(10))
    end
    table.insert(right, ui.battery())
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(W - 2 * S(ui.PAD), S(42), left, right),
    }
end

function Home:updateStatusBar()
    if not self.column then return end
    if self.column[1].free then self.column[1]:free() end
    self.column[1] = self:statusBar()
    self.column:resetLayout()
    UIManager:setDirty(self, function()
        return "ui", Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = S(42) }
    end)
end

--- The continue-reading block.
function Home:hero(book)
    local W = Screen:getWidth()
    local inner = W - 2 * S(ui.PAD)
    local cover_w, cover_h = S(140), S(210)
    local gap = S(22)
    local text_w = inner - cover_w - gap

    local cover = Cover:new{
        width = cover_w, height = cover_h,
        image = data.cover(book.file, cover_w, cover_h),
    }
    table.insert(self.covers, cover)

    local label = ui.text("CONTINUE READING", "Bold", 12.5, { color = ui.TEXT2 })
    local title_face = ui.face("Bold", 26)
    local title = TextBoxWidget:new{
        text = book.title,
        face = title_face,
        width = text_w,
        line_height = 0.14,
        height_overflow_show_ellipsis = true,
    }
    -- Keep long titles to three lines.
    local max_title_h = title:getLineHeight() * 3
    if title:getSize().h > max_title_h then
        title:free()
        title = TextBoxWidget:new{
            text = book.title,
            face = title_face,
            width = text_w,
            line_height = 0.14,
            height = max_title_h,
            height_overflow_show_ellipsis = true,
        }
    end

    local meta = VerticalGroup:new{ align = "left", label, VerticalSpan:new{ width = S(8) }, title }
    if book.authors then
        table.insert(meta, VerticalSpan:new{ width = S(6) })
        table.insert(meta, ui.text(book.authors, "Regular", 17, { max_width = text_w }))
    end

    -- Progress line and bar sit at the bottom of the block.
    local percent = book.percent or 0
    local left = HorizontalGroup:new{ align = "center" }
    table.insert(left, ui.text(math.floor(percent * 100 + 0.5) .. "%", "Bold", 14.5))
    if book.pages and book.pages > 0 then
        local page = math.max(1, math.floor(percent * book.pages + 0.5))
        table.insert(left, ui.text(" · page " .. page .. " of " .. book.pages, "Medium", 14.5))
    elseif not book.opened then
        left = ui.text("Not started", "Medium", 14.5)
    end
    local right
    if book.status == "complete" then
        right = ui.text("Finished", "Medium", 14.5)
    end
    local stats = ui.spread(text_w, S(20), left, right)
    local bar = ui.bar(text_w, S(6), percent)

    local used = meta:getSize().h + stats:getSize().h + S(8) + bar:getSize().h
    table.insert(meta, VerticalSpan:new{ width = math.max(S(8), cover_h - used) })
    table.insert(meta, stats)
    table.insert(meta, VerticalSpan:new{ width = S(8) })
    table.insert(meta, bar)
    meta:resetLayout() -- its size was measured above, before these were added

    local block = HorizontalGroup:new{
        align = "top",
        ui.hspan(ui.PAD),
        cover,
        HorizontalGroup:new{ ui.hspan(22) },
        meta,
    }
    local framed = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = S(8) },
        block,
        VerticalSpan:new{ width = S(22) },
    }
    return ui.tappable(framed, function() app.openBook(book.file) end)
end

function Home:emptyHero()
    local W = Screen:getWidth()
    local inner = W - 2 * S(ui.PAD)
    local box = ui.box(inner, S(150), VerticalGroup:new{
        align = "center",
        ui.text("No book open yet", "Bold", 22),
        VerticalSpan:new{ width = S(6) },
        ui.text("Open your library to start reading", "Regular", 16, { color = ui.TEXT2 }),
    })
    return ui.tappable(VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = S(8) },
        HorizontalGroup:new{ ui.hspan(ui.PAD), box },
        VerticalSpan:new{ width = S(22) },
    }, function() app.showLibrary() end)
end

function Home:divider()
    local W = Screen:getWidth()
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        LineWidget:new{
            dimen = Geom:new{ w = W - 2 * S(ui.PAD), h = math.max(1, S(1)) },
            background = ui.LINE,
        },
    }
end

function Home:shelfHeader()
    local W = Screen:getWidth()
    local all = ui.tappable(HorizontalGroup:new{
        align = "center",
        ui.text("All books", "SemiBold", 14.5),
        ui.hspan(2),
        ui.icon("right", 18),
    }, function() app.showLibrary() end)
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(W - 2 * S(ui.PAD), S(44), ui.text("RECENT", "Bold", 12.5, { color = ui.TEXT2 }), all),
    }
end

function Home:shelf(books)
    local W = Screen:getWidth()
    local inner = W - 2 * S(ui.PAD)
    local slots = 5
    local gap = S(18)
    local cover_w = math.floor((inner - (slots - 1) * gap) / slots)
    local cover_h = math.floor(cover_w * 3 / 2)
    local row = HorizontalGroup:new{ align = "top", ui.hspan(ui.PAD) }
    for i, book in ipairs(books) do
        if i > 1 then table.insert(row, HorizontalGroup:new{ ui.hspan(18) }) end
        local cover = Cover:new{
            width = cover_w, height = cover_h,
            -- Same cache size as the big cover, so one extraction serves both.
            image = data.cover(book.file, S(140), S(210)),
        }
        table.insert(self.covers, cover)
        local item = VerticalGroup:new{
            align = "left",
            cover,
            VerticalSpan:new{ width = S(8) },
            ui.bar(cover_w, S(4), book.percent or 0),
        }
        table.insert(row, ui.tappable(item, function() app.openBook(book.file) end))
    end
    return row
end

--- One menu row: icon, label, optional value, chevron.
function Home:row(icon, label, value, callback)
    local W = Screen:getWidth()
    local left = HorizontalGroup:new{
        align = "center",
        ui.icon(icon, 26),
        ui.hspan(16),
        ui.text(label, "Medium", 20),
    }
    local right = HorizontalGroup:new{ align = "center" }
    if value then
        table.insert(right, ui.text(value, "Medium", 15.5, { color = ui.TEXT2 }))
        table.insert(right, ui.hspan(6))
    end
    table.insert(right, ui.icon("right", 20))
    return ui.tappable(HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(W - S(ui.PAD) - S(20), S(60), left, right),
        ui.hspan(20),
    }, callback)
end

function Home:rowDivider()
    local W = Screen:getWidth()
    return HorizontalGroup:new{
        ui.hspan(66),
        LineWidget:new{
            dimen = Geom:new{ w = W - S(66) - S(ui.PAD), h = math.max(1, S(1)) },
            background = ui.LINE,
        },
    }
end

function Home:build()
    if self[1] then self[1]:free() end
    self:freeCovers()
    self.covers = {}
    local W, H = Screen:getWidth(), Screen:getHeight()

    local column = VerticalGroup:new{ align = "left" }
    table.insert(column, self:statusBar())
    table.insert(column, VerticalSpan:new{ width = S(6) })

    local book = data.currentBook()
    if book then
        table.insert(column, self:hero(book))
    else
        table.insert(column, self:emptyHero())
    end
    table.insert(column, self:divider())

    -- The shelf needs the height of a portrait screen.
    if not ui.isLandscape() then
        local recent = data.recentBooks(5, book and book.file)
        if #recent > 0 then
            table.insert(column, self:shelfHeader())
            table.insert(column, self:shelf(recent))
            table.insert(column, VerticalSpan:new{ width = S(14) })
        end
    end

    local count = data.bookCount()
    local rows = {
        { "library", "Library", count and (count .. (count == 1 and " book" or " books")), function() app.showLibrary() end },
        { "folder", "Files", data.freeSpace(), function() app.showFiles() end },
        { "stats", "Reading stats", data.readTodayText(), function() self:openStats() end },
        { "send", "Transfer & sync", data.wifiOn() and "Wi-Fi on" or "Wi-Fi off", function() app.showTransfer() end },
        { "sliders", "Settings", nil, function() app.showSettings() end },
    }
    for i, row in ipairs(rows) do
        if i > 1 then table.insert(column, self:rowDivider()) end
        table.insert(column, self:row(row[1], row[2], row[3], row[4]))
    end

    self.column = column
    self[1] = FrameContainer:new{
        width = W,
        height = H,
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        column,
    }

    -- Covers that were not cached yet arrive a moment later.
    data.fetchMissingCovers(function()
        if app.home == self then self:refresh() end
    end)
end

function Home:openStats()
    local actions = require("tinta/actions")
    if actions.exists("reading_progress") then
        actions.run({ reading_progress = true })
    else
        require("tinta/toast").show("Reading statistics are switched off")
    end
end

function Home:refresh()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    for _, event in pairs(self.ges_events) do event[1].range = self.dimen end
    local ok = ui.try("rebuilding Home", self.build, self)
    if not ok then
        app.home = nil
        UIManager:close(self)
        return
    end
    UIManager:setDirty(self, function() return "ui", self.dimen, true end)
end

function Home:onShow()
    -- A full refresh: Home usually follows a page of text, and covers need a clean screen.
    UIManager:setDirty(self, function() return "full", self.dimen, true end)
    return true
end

function Home:openPanel()
    if not app.panel then ui.try("opening the quick panel", app.togglePanel) end
end

function Home:onTintaSwipe(_, ges)
    if edges.onSide(ges.pos) then
        -- The light and warmth slides on the left and right edges belong to
        -- KOReader's gesture settings; hand the swipe to the file browser
        -- underneath, where they are registered.
        local browser = require("apps/filemanager/filemanager").instance
        if browser then
            require("tinta/actions").towardBase(InputContainer.onGesture, browser, ges)
        end
        return true
    end
    if self.edges:swipe(ges) == "top" then self:openPanel() end
    return true
end

function Home:onTintaTouch(_, ges)
    self.edges:touch(ges)
    return false
end

function Home:onTintaPan(_, ges)
    self.edges:pan(ges)
    return true
end

function Home:onTintaPanRelease(_, ges)
    if self.edges:release(ges) == "top" then self:openPanel() end
    return true
end

-- See Sheet:onSetRotationMode: hand the motion sensor's signal to the file
-- browser (or book) underneath, which does the rotating.
function Home:onSetRotationMode(mode)
    require("tinta/actions").event("SetRotationMode", mode)
    return true
end

function Home:onScreenResize()
    self:refresh()
end

-- The device woke up: the clock and battery have moved on.
function Home:onResume()
    self:refresh()
end

function Home:freeCovers()
    for _, cover in ipairs(self.covers or {}) do
        cover:free()
    end
    self.covers = nil
end

function Home:onCloseWidget()
    UIManager:unschedule(self.tick)
    self:freeCovers()
    if app.home == self then app.home = nil end
    UIManager:setDirty(nil, function() return "ui", self.dimen, true end)
end

function Home:paintTo(bb, x, y)
    InputContainer.paintTo(self, bb, x, y)
end
ui.guardPaint(Home, "Home")

return Home
