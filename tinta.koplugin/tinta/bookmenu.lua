--[[
The book menu: one bottom sheet with icon tabs, plus a thin bar at the top
with Home, the title, search and bookmark.

Font and Layout change the open book straight away; the sheet leaves the top
half of the page visible, so the page itself is the preview.

Every control here drives KOReader's own options (see bookopts.lua), so
nothing Tinta changes is hidden from KOReader's menus, and the other way round.
]]

local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Event = require("ui/event")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local Input = Device.input
local LeftContainer = require("ui/widget/container/leftcontainer")
local LineWidget = require("ui/widget/linewidget")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextWidget = require("ui/widget/textwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local bookopts = require("tinta/bookopts")
local Sheet = require("tinta/sheet")
local Slider = require("tinta/slider")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

-- The tab the menu opens on: where the reader left it during this run.
local last_tab = "navigate"

local TABS = {
    { id = "navigate", icon = "list", label = "Navigate" },
    { id = "font", icon = "type", label = "Font", reflow_only = true },
    { id = "layout", icon = "layout", label = "Layout", reflow_only = true },
    { id = "notes", icon = "pen", label = "Notes" },
    { id = "book", icon = "sliders", label = "Book" },
}

-- Text options saved by "Use as default".
local FONT_DEFAULTS = {
    "font_size", "font_base_weight", "line_spacing", "font_gamma",
    "font_hinting", "font_kerning", "word_spacing", "word_expansion",
}
local LAYOUT_DEFAULTS = {
    "h_page_margins", "t_page_margin", "b_page_margin", "sync_t_b_page_margins",
    "view_mode", "block_rendering_mode", "render_dpi", "embedded_css",
    "embedded_fonts", "smooth_scaling", "nightmode_images",
}

local function capitalise(text)
    return (tostring(text):gsub("^%l", string.upper))
end

local function number(value)
    if value == math.floor(value) then return string.format("%d", value) end
    return string.format("%.1f", value)
end

local BookMenu = Sheet:extend{
    edge = "bottom",
    flash = true,
    name = "tinta_bookmenu",
    tab = nil,
    view = nil, -- a sub-page inside a tab: "typography" or "more_layout"
}

function BookMenu:init()
    local app = require("tinta/app")
    self.reader = require("apps/reader/readerui").instance
    self.on_close = function() app.closeBookMenu() end
    self.tab = self.tab or last_tab
    if not self:tabAllowed(self.tab) then self.tab = "navigate" end
    self.content = self:buildContent()
    Sheet.init(self)
    self:buildTopBar()
    if Device:hasKeys() then
        self.key_events = {
            TintaNextPage = { { Input.group.PgFwd } },
            TintaPrevPage = { { Input.group.PgBack } },
            TintaCloseMenu = { { Input.group.Back } },
        }
    end
end

function BookMenu:tabAllowed(id)
    for _, tab in ipairs(TABS) do
        if tab.id == id then
            return not tab.reflow_only or bookopts.isReflowable()
        end
    end
    return false
end

-- ---------------------------------------------------------------------------
-- Building blocks
-- ---------------------------------------------------------------------------

function BookMenu:inner()
    return Screen:getWidth() - 2 * S(ui.PAD)
end

--- A row with a label on the left and, optionally, a value and chevron on the right.
function BookMenu:navRow(label, value, callback)
    local W = Screen:getWidth()
    local width = W - S(ui.PAD) - S(20)
    local right = HorizontalGroup:new{ align = "center" }
    local right_w = 0
    if value then
        local value_widget = ui.text(value, "Medium", 15, { color = ui.TEXT2, max_width = math.floor(width * 0.6) })
        right_w = value_widget:getSize().w + S(6)
        table.insert(right, value_widget)
        table.insert(right, ui.hspan(callback and 6 or 4))
    end
    if callback then
        table.insert(right, ui.icon("right", 20))
        right_w = right_w + S(20)
    end
    local row = HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(width, S(52), ui.text(label, "Medium", 17.5, { max_width = width - right_w - S(12) }), right),
        ui.hspan(20),
    }
    if not callback then return row end
    return ui.tappable(row, callback)
end

function BookMenu:switchRow(label, on, callback)
    local W = Screen:getWidth()
    local width = W - S(ui.PAD) - S(20)
    local row = HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(width, S(52), ui.text(label, "Medium", 17.5, { max_width = width - S(70) }),
            HorizontalGroup:new{ align = "center", ui.switch(on), ui.hspan(4) }),
        ui.hspan(20),
    }
    return ui.tappable(row, callback)
end

function BookMenu:divider()
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        LineWidget:new{
            dimen = Geom:new{ w = self:inner(), h = math.max(1, S(1)) },
            background = ui.LINE,
        },
    }
end

--- A round button beside a slider. `content` is a widget (an icon or a letter).
function BookMenu:stepButton(content, callback)
    return ui.tappable(ui.box(S(44), S(44), content, { radius = S(22) }), callback)
end

--[[
A labelled slider row for a numeric option: the slider for big moves, and a
minus and a plus button for small exact ones.

spec = {
    label = "Size",
    min = 12, max = 44,
    step = 1,                       -- what the slider snaps to
    fine = 0.5,                     -- what one press of minus / plus changes
    value = 20,
    text = function(v) return "20" end,
    apply = function(v) end,        -- called once, when the finger lifts
    letters = true,                 -- small A / large A instead of minus / plus
}
]]
function BookMenu:sliderRow(spec)
    local inner = self:inner()
    local label_w, value_w = S(96), S(70)
    local buttons_w = 2 * (S(44) + S(10))
    local slider_w = inner - label_w - value_w - buttons_w
    local fine = spec.fine or spec.step

    local function clamp(v)
        return math.max(spec.min, math.min(spec.max, v))
    end
    local function snap(v, to)
        return clamp(math.floor((v - spec.min) / to + 0.5) * to + spec.min)
    end
    local current = clamp(spec.value or spec.min)
    local value_widget = ui.text(spec.text(current), "SemiBold", 15)

    local slider
    slider = Slider:new{
        style = "line",
        width = slider_w,
        height = S(44),
        value = (current - spec.min) / (spec.max - spec.min),
        on_change = function(fraction, is_final)
            local v = snap(spec.min + fraction * (spec.max - spec.min), spec.step)
            if is_final then
                -- Re-flowing a book takes a moment, so it happens once, on release.
                self:applyAndReload(function() spec.apply(v) end)
            else
                value_widget:setText(spec.text(v))
                self:repaint("fast", Geom:new{
                    x = 0, y = slider.dimen.y - S(6), w = Screen:getWidth(), h = S(56),
                })
            end
        end,
    }

    local function nudge(direction)
        return function()
            -- From wherever the value is now, to the next exact fine step.
            local target = clamp(math.floor(current / fine + 0.5) * fine + direction * fine)
            if target == current then return end
            self:applyAndReload(function() spec.apply(target) end)
        end
    end
    local less = spec.letters and ui.text("A", "Bold", 13) or ui.icon("minus", 20)
    local more = spec.letters and ui.text("A", "Bold", 20) or ui.icon("plus", 20)

    return HorizontalGroup:new{
        align = "center",
        ui.hspan(ui.PAD),
        LeftContainer:new{
            dimen = Geom:new{ w = label_w, h = S(56) },
            ui.text(spec.label, "Medium", 17.5, { max_width = label_w }),
        },
        self:stepButton(less, nudge(-1)),
        ui.hspan(10),
        slider,
        ui.hspan(10),
        self:stepButton(more, nudge(1)),
        RightContainer:new{
            dimen = Geom:new{ w = value_w, h = S(56) },
            value_widget,
        },
    }
end

--- A row that shows one of KOReader's options and opens a picker for it.
function BookMenu:optionRow(name, label)
    local choices = bookopts.choices(name)
    return self:navRow(label or capitalise(bookopts.title(name)), capitalise(bookopts.label(name)), function()
        local options, selected = {}, nil
        local current = bookopts.get(name)
        for i, choice in ipairs(choices) do
            table.insert(options, { text = capitalise(choice.text), value = i })
            if bookopts.same(choice.value, current) then selected = i end
        end
        Sheet.Picker.show{
            title = label or capitalise(bookopts.title(name)),
            options = options,
            selected = selected,
            on_pick = function(i)
                self:applyAndReload(function() bookopts.set(name, choices[i].value) end)
            end,
        }
    end)
end

--- A square-ish tile with an icon and a label, two to a row.
function BookMenu:tile(icon, label, callback, on)
    local width = math.floor((self:inner() - S(12)) / 2)
    local content = HorizontalGroup:new{
        align = "center",
        ui.icon(icon, 26, on),
        ui.hspan(14),
        ui.text(label, "Medium", 18, { color = on and ui.WHITE or ui.BLACK, max_width = width - S(76) }),
    }
    local box = ui.box(width, S(62), LeftContainer:new{
        dimen = Geom:new{ w = width - 2 * S(18), h = S(62) },
        content,
    }, { background = on and ui.BLACK or ui.FILL })
    return ui.tappable(box, callback)
end

function BookMenu:tileGrid(tiles)
    local column = VerticalGroup:new{ align = "left" }
    for i = 1, #tiles, 2 do
        local row = HorizontalGroup:new{ ui.hspan(ui.PAD), tiles[i] }
        if tiles[i + 1] then
            table.insert(row, ui.hspan(12))
            table.insert(row, tiles[i + 1])
        end
        table.insert(column, row)
        table.insert(column, VerticalSpan:new{ width = S(12) })
    end
    return column
end

function BookMenu:pill(content, width, callback)
    return ui.tappable(ui.box(width, S(40), content, { radius = S(20) }), callback)
end

--- "‹ Title" at the top of a sub-page.
function BookMenu:backHeader(title)
    local row = HorizontalGroup:new{
        ui.hspan(14),
        ui.spread(Screen:getWidth() - S(14) - S(ui.PAD), S(48), HorizontalGroup:new{
            align = "center",
            ui.icon("left", 24),
            ui.hspan(8),
            ui.text(title, "Bold", 18),
        }),
    }
    return ui.tappable(row, function()
        self.view = nil
        self:reload()
    end)
end

-- ---------------------------------------------------------------------------
-- Actions
-- ---------------------------------------------------------------------------

--- Send an event to the book.
function BookMenu:send(name, ...)
    return self.reader:handleEvent(Event:new(name, ...))
end

--- Close the menu, then open one of KOReader's own screens.
function BookMenu:leaveFor(name, ...)
    local args = { ... }
    require("tinta/app").closeBookMenu()
    self.reader:handleEvent(Event:new(name, unpack(args)))
end

--- Change something in the book, then redraw the menu with the new values.
function BookMenu:applyAndReload(fn)
    ui.try("changing a book setting", fn)
    self:reload()
end

function BookMenu:reload()
    if self.content and self.content.free then self.content:free() end
    self:setContent(self:buildContent())
    self:buildTopBar()
    -- Repaint the page as well as the menu: the sheet may have changed height.
    UIManager:setDirty("all", function() return "ui", self.dimen end)
end

-- ---------------------------------------------------------------------------
-- Tabs
-- ---------------------------------------------------------------------------

function BookMenu:position()
    local reader = self.reader
    local page = reader:getCurrentPage() or 1
    local total = reader.document:getPageCount() or 1
    return page, total
end

function BookMenu:navigateTab()
    local reader = self.reader
    local inner = self:inner()
    local column = VerticalGroup:new{ align = "left" }
    local page, total = self:position()
    local fraction = total > 1 and (page - 1) / (total - 1) or 0

    local info_left = ui.text("", "Medium", 14.5, { color = ui.TEXT2, max_width = inner - S(70) })
    local info_right = ui.text("", "Bold", 14.5)
    local function describe(at_page)
        local text = "Page " .. at_page .. " of " .. total
        if at_page == page and reader.toc then
            local ok, left = pcall(reader.toc.getChapterPagesLeft, reader.toc, page)
            if ok and left and left > 0 then
                text = text .. " · " .. left .. (left == 1 and " page" or " pages") .. " left in chapter"
            end
        end
        info_left:setText(text)
        info_right:setText(math.floor((total > 1 and (at_page - 1) / (total - 1) or 0) * 100 + 0.5) .. "%")
    end
    describe(page)

    local slider_w = inner - 2 * (S(44) + S(10))
    local slider
    slider = Slider:new{
        style = "line",
        width = slider_w,
        height = S(44),
        value = fraction,
        on_change = function(value, is_final)
            local target = math.floor(1 + value * (total - 1) + 0.5)
            if is_final then
                self:applyAndReload(function()
                    if reader.link then reader.link:addCurrentLocationToStack() end
                    self:send("GotoPage", target)
                end)
            else
                describe(target)
                self:repaint("fast", Geom:new{
                    x = 0, y = slider.dimen.y, w = Screen:getWidth(), h = S(44) + S(26),
                })
            end
        end,
    }
    local function turn(delta)
        return function()
            self:applyAndReload(function() self:send("GotoViewRel", delta) end)
        end
    end
    table.insert(column, VerticalSpan:new{ width = S(12) })
    table.insert(column, HorizontalGroup:new{
        align = "center",
        ui.hspan(ui.PAD),
        self:stepButton(ui.icon("left", 20), turn(-1)),
        ui.hspan(10),
        slider,
        ui.hspan(10),
        self:stepButton(ui.icon("right", 20), turn(1)),
    })
    table.insert(column, VerticalSpan:new{ width = S(4) })
    table.insert(column, HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(inner, S(24), info_left, info_right),
    })
    table.insert(column, VerticalSpan:new{ width = S(14) })

    -- Previous chapter, back to where I was, next chapter.
    local has_back = reader.link and reader.link.location_stack and #reader.link.location_stack > 0
    local side_w = has_back and math.floor((inner - 2 * S(10)) * 0.3) or math.floor((inner - S(10)) / 2)
    local middle_w = inner - 2 * side_w - 2 * S(10)
    local function chapter(label, icon_first, icon, event)
        local content = HorizontalGroup:new{ align = "center" }
        if icon_first then
            table.insert(content, ui.icon(icon, 18))
            table.insert(content, ui.hspan(6))
        end
        table.insert(content, ui.text(label, "SemiBold", 15))
        if not icon_first then
            table.insert(content, ui.hspan(6))
            table.insert(content, ui.icon(icon, 18))
        end
        return self:pill(content, side_w, function()
            self:applyAndReload(function()
                if reader.link then reader.link:addCurrentLocationToStack() end
                self:send(event)
            end)
        end)
    end
    local buttons = HorizontalGroup:new{
        ui.hspan(ui.PAD),
        chapter(has_back and "Chapter" or "Previous chapter", true, "left", "GotoPrevChapter"),
        ui.hspan(10),
    }
    if has_back then
        -- Only once you have jumped somewhere: a way back to the page you left.
        table.insert(buttons, self:pill(HorizontalGroup:new{
            align = "center",
            ui.icon("undo", 18), ui.hspan(6), ui.text("Back to where I was", "SemiBold", 15),
        }, middle_w, function()
            self:applyAndReload(function() self:send("GoBackLink", true) end)
        end))
        table.insert(buttons, ui.hspan(10))
    end
    table.insert(buttons, chapter(has_back and "Chapter" or "Next chapter", false, "right", "GotoNextChapter"))
    table.insert(column, buttons)
    table.insert(column, VerticalSpan:new{ width = S(14) })

    table.insert(column, self:tileGrid({
        self:tile("list", "Contents", function() self:leaveFor("ShowToc") end),
        self:tile("search", "Search in book", function() self:leaveFor("ShowFulltextSearchInput") end),
        self:tile("goto", "Go to page or %", function() self:leaveFor("ShowGotoDialog") end),
        self:tile("map", "Book map", function() self:leaveFor("ShowBookMap") end),
    }))
    return column
end

--- Chips for the current and recently used typefaces, each in its own letters.
function BookMenu:fontChips()
    local inner = self:inner()
    local current = bookopts.fontFace()
    local names = {}
    if current then table.insert(names, current) end
    for _, name in ipairs(bookopts.recentFontFaces()) do
        if #names >= 4 then break end
        if name ~= current then table.insert(names, name) end
    end

    local all = ui.box(S(124), S(54), HorizontalGroup:new{
        align = "center",
        ui.text("All fonts", "SemiBold", 16),
        ui.hspan(4),
        ui.icon("right", 18),
    }, { radius = S(14) })
    local room = inner - S(124)

    local row = HorizontalGroup:new{ align = "center", ui.hspan(ui.PAD) }
    for _, name in ipairs(names) do
        local on = name == current
        local face = bookopts.uiFaceFor(name, 21) or ui.face("Medium", 19)
        local label = TextWidget:new{
            text = name,
            face = face,
            fgcolor = on and ui.WHITE or ui.BLACK,
            max_width = S(190),
        }
        local chip_w = label:getSize().w + 2 * S(18)
        if chip_w + S(10) > room then
            label:free()
            break
        end
        room = room - chip_w - S(10)
        local chip = ui.box(chip_w, S(54), label, { background = on and ui.BLACK or ui.FILL, radius = S(14) })
        table.insert(row, ui.tappable(chip, function()
            if on then return end
            self:applyAndReload(function() bookopts.setFontFace(name) end)
        end))
        table.insert(row, ui.hspan(10))
    end
    table.insert(row, ui.tappable(all, function() self:showFontPicker() end))
    return row
end

function BookMenu:showFontPicker()
    require("tinta/fontpicker").show(function(face)
        self:applyAndReload(function() bookopts.setFontFace(face) end)
    end)
end

function BookMenu:defaultFooter(names, what)
    local inner = self:inner()
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(inner, S(44),
            ui.text("Changes apply to this book", "Medium", 14.5, { color = ui.TEXT2 }),
            self:pill(ui.text("Use as default", "SemiBold", 15), S(150), function()
                bookopts.saveAsDefault(names)
                require("tinta/toast").show(
                    "Saved. Books you open for the first time will use " .. what .. ".", 3)
            end)),
    }
end

function BookMenu:fontTab()
    local column = VerticalGroup:new{ align = "left" }
    if self.view == "typography" then
        table.insert(column, self:backHeader("More typography"))
        local names = { "font_gamma", "font_kerning", "font_hinting", "word_spacing", "word_expansion" }
        local labels = { font_gamma = "Contrast", font_kerning = "Kerning", font_hinting = "Hinting",
                         word_spacing = "Word spacing", word_expansion = "Word expansion" }
        for i, name in ipairs(names) do
            if i > 1 then table.insert(column, self:divider()) end
            table.insert(column, self:optionRow(name, labels[name]))
        end
        return column
    end

    table.insert(column, VerticalSpan:new{ width = S(14) })
    table.insert(column, self:fontChips())
    table.insert(column, VerticalSpan:new{ width = S(8) })

    table.insert(column, self:sliderRow{
        label = "Size", min = 12, max = 44, step = 1, fine = 0.5, letters = true,
        value = bookopts.get("font_size") or 22,
        text = number,
        apply = function(v) bookopts.set("font_size", v) end,
    })
    table.insert(column, self:sliderRow{
        label = "Weight", min = -1, max = 3, step = 0.5, fine = 0.25,
        value = bookopts.get("font_base_weight") or 0,
        text = function(v)
            if v == 0 then return "Regular" end
            return string.format("%+g", v)
        end,
        apply = function(v) bookopts.set("font_base_weight", v) end,
    })
    table.insert(column, self:sliderRow{
        label = "Line space", min = 60, max = 180, step = 5, fine = 1,
        value = bookopts.get("line_spacing") or 100,
        text = function(v) return number(v) .. "%" end,
        apply = function(v) bookopts.set("line_spacing", v) end,
    })
    table.insert(column, self:navRow("More typography", "Contrast · kerning · word spacing", function()
        self.view = "typography"
        self:reload()
    end))
    table.insert(column, self:defaultFooter(FONT_DEFAULTS, "this typeface and these text settings"))
    return column
end

local ROTATIONS = {
    { text = "Portrait", value = 0 },
    { text = "Landscape, turned right", value = 1 },
    { text = "Portrait, upside down", value = 2 },
    { text = "Landscape, turned left", value = 3 },
}

function BookMenu:layoutTab()
    local column = VerticalGroup:new{ align = "left" }
    if self.view == "more_layout" then
        table.insert(column, self:backHeader("More layout"))
        local rows = {
            { "embedded_css", "Publisher styles" },
            { "embedded_fonts", "Publisher fonts" },
            { "block_rendering_mode", "Render mode" },
            { "render_dpi", "Image and CSS zoom" },
            { "smooth_scaling", "Image scaling" },
            { "nightmode_images", "Images in dark mode" },
        }
        for i, row in ipairs(rows) do
            if i > 1 then table.insert(column, self:divider()) end
            table.insert(column, self:optionRow(row[1], row[2]))
        end
        return column
    end

    table.insert(column, VerticalSpan:new{ width = S(8) })
    local sides = bookopts.get("h_page_margins")
    local side = type(sides) == "table" and sides[1] or 10
    table.insert(column, self:sliderRow{
        label = "Sides", min = 0, max = 100, step = 5, fine = 1,
        value = side, text = number,
        apply = function(v) bookopts.set("h_page_margins", { v, v }) end,
    })
    table.insert(column, self:sliderRow{
        label = "Top", min = 0, max = 100, step = 5, fine = 1,
        value = bookopts.get("t_page_margin") or 15, text = number,
        apply = function(v) bookopts.set("t_page_margin", v) end,
    })
    table.insert(column, self:sliderRow{
        label = "Bottom", min = 0, max = 100, step = 5, fine = 1,
        value = bookopts.get("b_page_margin") or 15, text = number,
        apply = function(v) bookopts.set("b_page_margin", v) end,
    })

    local rotation = Screen:getRotationMode()
    local rotation_text = "Portrait"
    for _, choice in ipairs(ROTATIONS) do
        if choice.value == rotation then rotation_text = choice.text end
    end
    table.insert(column, self:navRow("Orientation", rotation_text, function()
        Sheet.Picker.show{
            title = "Orientation",
            options = ROTATIONS,
            selected = rotation,
            on_pick = function(mode)
                if mode ~= Screen:getRotationMode() then self:send("SetRotationMode", mode) end
            end,
        }
    end))
    table.insert(column, self:divider())
    table.insert(column, self:optionRow("view_mode", "Page turning"))
    table.insert(column, self:divider())
    table.insert(column, self:navRow("More layout", "Publisher styles · images", function()
        self.view = "more_layout"
        self:reload()
    end))
    return column
end

function BookMenu:notesTab()
    local reader = self.reader
    local column = VerticalGroup:new{ align = "left" }
    local bookmarked = false
    if reader.bookmark then
        local ok, result = pcall(reader.bookmark.isPageBookmarked, reader.bookmark)
        bookmarked = ok and result and true or false
    end
    local count = 0
    if reader.annotation and reader.annotation.getNumberOfAnnotations then
        local ok, n = pcall(reader.annotation.getNumberOfAnnotations, reader.annotation)
        if ok and tonumber(n) then count = n end
    end

    table.insert(column, VerticalSpan:new{ width = S(14) })
    local tiles = {
        self:tile("bookmark", bookmarked and "Bookmarked" or "Bookmark this page", function()
            self:applyAndReload(function() self:send("ToggleBookmark") end)
        end, bookmarked),
        self:tile("list", count > 0 and ("Notes (" .. count .. ")") or "Notes and bookmarks", function()
            self:leaveFor("ShowBookmark")
        end),
    }
    if require("tinta/actions").exists("export_current_notes") then
        table.insert(tiles, self:tile("send", "Export notes", function() self:leaveFor("ExportCurrentNotes") end))
    end
    if require("tinta/notesync").available(reader) then
        table.insert(tiles, self:tile("sync", "Sync notes", function()
            require("tinta/app").closeBookMenu()
            require("tinta/notesync").syncNow(reader)
        end))
    end
    table.insert(tiles, self:tile("book", "Dictionary", function() self:leaveFor("ShowDictionaryLookup") end))
    table.insert(column, self:tileGrid(tiles))
    table.insert(column, VerticalSpan:new{ width = S(6) })
    table.insert(column, HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.text("Hold a word on the page to highlight it or look it up.", "Medium", 14.5,
            { color = ui.TEXT2, max_width = self:inner() }),
    })
    return column
end

function BookMenu:bookTab()
    local app = require("tinta/app")
    local column = VerticalGroup:new{ align = "left" }
    local page, total = self:position()
    local percent = math.floor((total > 1 and (page - 1) / (total - 1) or 0) * 100 + 0.5)

    table.insert(column, VerticalSpan:new{ width = S(8) })
    table.insert(column, self:navRow("About this book", nil, function() self:leaveFor("ShowBookInfo") end))
    table.insert(column, self:divider())
    table.insert(column, self:navRow("Reading status", percent .. "% read", function() self:leaveFor("ShowBookStatus") end))
    table.insert(column, self:divider())
    if bookopts.isReflowable() then
        table.insert(column, self:navRow("Use these settings for new books", nil, function()
            local names = {}
            for _, name in ipairs(FONT_DEFAULTS) do table.insert(names, name) end
            for _, name in ipairs(LAYOUT_DEFAULTS) do table.insert(names, name) end
            bookopts.saveAsDefault(names)
            require("tinta/toast").show(
                "Saved. Books you open for the first time will use this book's text and layout.", 3)
        end))
        table.insert(column, self:divider())
    end
    table.insert(column, self:navRow("KOReader menu", "Everything else", function()
        app.closeBookMenu()
        app.showClassicMenu()
    end))
    table.insert(column, self:divider())
    table.insert(column, self:navRow(
        bookopts.isReflowable() and "KOReader text options" or "Page view options",
        "KOReader's own panel", function()
            app.closeBookMenu()
            app.showClassicTextMenu()
        end))
    return column
end

-- ---------------------------------------------------------------------------
-- Assembly
-- ---------------------------------------------------------------------------

function BookMenu:tabBar()
    local W = Screen:getWidth()
    local tabs = {}
    for _, tab in ipairs(TABS) do
        if self:tabAllowed(tab.id) then table.insert(tabs, tab) end
    end
    local tab_w = math.floor((W - 2 * S(12)) / #tabs)
    local row = HorizontalGroup:new{ ui.hspan(12) }
    for _, tab in ipairs(tabs) do
        local on = tab.id == self.tab
        local cell = VerticalGroup:new{
            align = "center",
            CenterContainer:new{
                dimen = Geom:new{ w = tab_w, h = S(62) },
                VerticalGroup:new{
                    align = "center",
                    ui.icon(tab.icon, 26),
                    VerticalSpan:new{ width = S(5) },
                    ui.text(tab.label, on and "Bold" or "SemiBold", 13.5, { color = on and ui.BLACK or ui.TEXT2 }),
                },
            },
            LineWidget:new{
                dimen = Geom:new{ w = tab_w - 2 * S(14), h = S(4) },
                background = on and ui.BLACK or ui.WHITE,
            },
        }
        table.insert(row, ui.tappable(cell, function()
            if self.tab == tab.id and not self.view then return end
            self.tab = tab.id
            self.view = nil
            last_tab = tab.id
            self:reload()
        end))
    end
    return VerticalGroup:new{
        align = "left",
        row,
        LineWidget:new{ dimen = Geom:new{ w = W, h = math.max(1, S(1)) }, background = ui.LINE },
    }
end

function BookMenu:buildContent()
    local column = VerticalGroup:new{ align = "left" }
    table.insert(column, VerticalSpan:new{ width = S(8) })
    table.insert(column, self:tabBar())

    local builders = {
        navigate = self.navigateTab, font = self.fontTab, layout = self.layoutTab,
        notes = self.notesTab, book = self.bookTab,
    }
    local ok, body = ui.try("building the " .. self.tab .. " tab", builders[self.tab], self)
    if not ok then
        body = VerticalGroup:new{
            align = "left",
            VerticalSpan:new{ width = S(20) },
            HorizontalGroup:new{ ui.hspan(ui.PAD), ui.text("This tab could not be shown.", "Medium", 17) },
        }
    end
    -- The sheet is as tall as the tab needs, no taller.
    table.insert(column, body)
    table.insert(column, VerticalSpan:new{ width = S(14) })
    return column
end

function BookMenu:buildTopBar()
    local app = require("tinta/app")
    local reader = self.reader
    local W = Screen:getWidth()
    local page = self:position()

    local home = ui.tappable(ui.box(S(104), S(40), HorizontalGroup:new{
        align = "center",
        ui.icon("home", 20), ui.hspan(8), ui.text("Home", "SemiBold", 15),
    }, { radius = S(20) }), function() app.showHome() end)

    local bookmarked = false
    if reader.bookmark then
        local ok, result = pcall(reader.bookmark.isPageBookmarked, reader.bookmark)
        bookmarked = ok and result and true or false
    end
    local function iconButton(icon, on, callback)
        local glyph = ui.icon(icon, 24, on)
        local box = ui.box(S(44), S(44), glyph, { background = on and ui.BLACK or ui.WHITE, radius = S(22) })
        return ui.tappable(box, callback)
    end
    local right = HorizontalGroup:new{
        align = "center",
        iconButton("search", false, function() self:leaveFor("ShowFulltextSearchInput") end),
        ui.hspan(6),
        iconButton("bookmark", bookmarked, function()
            self:applyAndReload(function() self:send("ToggleBookmark") end)
        end),
    }

    local title_w = W - S(12) - S(104) - S(14) - S(100) - S(12) - S(10)
    local title = reader.doc_props and reader.doc_props.display_title or ""
    local chapter = ""
    if reader.toc then
        local ok, text = pcall(reader.toc.getTocTitleByPage, reader.toc, page)
        if ok and text then chapter = text end
    end
    local titles = VerticalGroup:new{ align = "left", ui.text(title, "Bold", 16.5, { max_width = title_w }) }
    if chapter ~= "" then
        table.insert(titles, ui.text(chapter, "Medium", 13.5, { color = ui.TEXT2, max_width = title_w }))
    end

    if self.topbar and self.topbar.free then self.topbar:free() end
    self.topbar = HorizontalGroup:new{
        ui.hspan(12),
        ui.spread(W - 2 * S(12), S(64),
            HorizontalGroup:new{ align = "center", home, ui.hspan(14), titles },
            right),
    }
    self.topbar_dimen = Geom:new{ x = 0, y = 0, w = W, h = S(64) }
    self[2] = self.topbar
end

function BookMenu:paintTo(bb, x, y)
    local bar = self.topbar_dimen
    bb:paintRect(bar.x, bar.y, bar.w, bar.h, ui.WHITE)
    bb:paintRect(bar.x, bar.y + bar.h, bar.w, math.max(1, S(1)), ui.BLACK)
    self.topbar:paintTo(bb, bar.x, bar.y)
    Sheet.paintTo(self, bb, x, y)
end
ui.guardPaint(BookMenu, "the book menu")

function BookMenu:onShow()
    UIManager:setDirty(self, "full")
    return true
end

-- A tap on the bar at the top is not "outside"; only the page between is.
function BookMenu:onTintaSheetTap(_, ges)
    if ges.pos:intersectWith(self.topbar_dimen) then return true end
    return Sheet.onTintaSheetTap(self, _, ges)
end

-- The page buttons keep turning pages while the menu is open, which helps
-- when judging a font or margin change.
function BookMenu:turnPage(delta)
    self:applyAndReload(function() self:send("GotoViewRel", delta) end)
    return true
end

function BookMenu:onTintaNextPage() return self:turnPage(1) end
function BookMenu:onTintaPrevPage() return self:turnPage(-1) end

function BookMenu:onTintaCloseMenu()
    self:dismiss()
    return true
end

function BookMenu:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    for _, event in pairs(self.ges_events) do event[1].range = self.dimen end
    self:reload()
end

function BookMenu:onCloseWidget()
    UIManager:setDirty(nil, "full")
    local app = require("tinta/app")
    if app.bookmenu == self then app.bookmenu = nil end
end

return BookMenu
