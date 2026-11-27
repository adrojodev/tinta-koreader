--[[
Tinta's look for KOReader's own screens.

Tinta builds a few screens itself (Home, the quick panel, the book menu).
Everything else is still KOReader's: the table of contents, the book map,
the dictionary window, the highlight menus, confirmation questions, the
classic menus. This file does not rebuild those. It changes the handful of
shared ingredients they are all made of, so they pick up Tinta's look:

  * the interface typeface (DM Sans instead of Noto Sans)
  * window corners and outlines (rounder, thinner)
  * button grids (soft grey buttons with gaps instead of ruled lines)
  * confirmation questions (a Tinta sheet at the bottom)

A few screens are replaced outright by Tinta's own, from here: Contents, the
book map, and the highlight menus. The dictionary window is kept but moved
and widened.

It can be switched off in Tinta's settings; KOReader then looks stock again
after a restart.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local store = require("tinta/store")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local skin = {}

local installed = false

function skin.enabled()
    return store.get("skin", true) ~= false
end

-- Interface text: DM Sans. KOReader names its fonts by role ("cfont" for
-- content, "tfont" for titles...) and looks the file up each time, so
-- pointing the roles at other files restyles every screen built afterwards.
local function fonts()
    local Font = require("ui/font")
    local folder = "../" .. ui.dir .. "/fonts/"
    local regular = folder .. "DMSans-Medium.ttf"
    local bold = folder .. "DMSans-SemiBold.ttf"
    -- Make sure the files load before committing to them.
    if not Font:getFace(regular, 20) or not Font:getFace(bold, 20) then return false end
    for role, file in pairs(Font.fontmap) do
        if file == "NotoSans-Regular.ttf" then
            Font.fontmap[role] = regular
        elseif file == "NotoSans-Bold.ttf" then
            Font.fontmap[role] = bold
        end
    end
    -- So that "bold" text uses the real heavier file rather than a smeared one.
    Font.bold_font_variant[regular] = bold
    Font.regular_font_variant[bold] = regular
    return true
end

-- Windows: rounder corners, a hairline instead of a thick outline.
local function sizes()
    local Size = require("ui/size")
    Size.radius.window = S(14)
    Size.radius.button = S(11)
    Size.border.window = math.max(1, S(1))
end

-- Button grids (dictionary, highlight menu, questions, input dialogs...):
-- each button a soft grey block with rounded corners, with gaps between
-- them where KOReader draws ruled lines.
local function buttons()
    local ButtonTable = require("ui/widget/buttontable")
    local Geom = require("ui/geometry")
    local LineWidget = require("ui/widget/linewidget")
    local VerticalSpan = require("ui/widget/verticalspan")
    local gap = S(8)

    ButtonTable.sep_width = gap

    -- Between rows: a gap, not a line.
    function ButtonTable:addVerticalSeparator()
        table.insert(self.container, VerticalSpan:new{ width = gap })
    end
    -- KOReader pads above and below every row; the gap is enough.
    function ButtonTable:addVerticalSpan() end

    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local margin = S(6)

    local original_init = ButtonTable.init
    function ButtonTable:init()
        -- Leave a little room around the grid, inside whatever width we were given.
        local first_pass = not self.tinta_width
        if first_pass then
            self.width = self.width or math.floor(math.min(Screen:getWidth(), Screen:getHeight()) * 0.9)
            self.tinta_width = self.width
            self.width = self.width - 2 * margin
        end
        original_init(self)
        if self.tinta_done then return end -- KOReader re-ran init from inside itself
        self.tinta_done = true

        for _, row in ipairs(self.buttons_layout or {}) do
            for _, button in ipairs(row) do
                local frame = button.frame
                if frame then
                    -- Only buttons left at the default (white); a caller that
                    -- chose a colour, such as a highlight swatch, keeps it.
                    -- (rawequal: comparing colour values with == can raise.)
                    if rawequal(rawget(button, "background"), nil) then
                        frame.background = ui.FILL
                    end
                    frame.radius = S(12)
                end
            end
        end
        -- The lines between buttons in a row become white, i.e. gaps.
        for _, row in ipairs(self.container or {}) do
            for _, child in ipairs(row) do
                if getmetatable(child) and getmetatable(child).__index == LineWidget then
                    child.background = Blitbuffer.COLOR_WHITE
                end
            end
        end
        table.insert(self.container, 1, VerticalSpan:new{ width = margin })
        table.insert(self.container, VerticalSpan:new{ width = margin })
        self.container:resetLayout()
        self[1] = HorizontalGroup:new{
            HorizontalSpan:new{ width = margin },
            self.container,
            HorizontalSpan:new{ width = margin },
        }
    end

    -- A table that is built again later starts from a clean slate.
    local original_free = ButtonTable.free
    function ButtonTable:free()
        self.tinta_done = nil
        if original_free then return original_free(self) end
    end
end

-- Questions ("Share storage via USB?", "Delete this file?"): a Tinta sheet at
-- the bottom with the question and two clear buttons, instead of a box in
-- the middle of the screen. The answers call the same code as before.
local function questions()
    local BottomContainer = require("ui/widget/container/bottomcontainer")
    local ConfirmBox = require("ui/widget/confirmbox")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local Sheet = require("tinta/sheet")
    local TextBoxWidget = require("ui/widget/textboxwidget")
    local UIManager = require("ui/uimanager")
    local VerticalGroup = require("ui/widget/verticalgroup")
    local VerticalSpan = require("ui/widget/verticalspan")

    local function restyle(self)
        local W = Screen:getWidth()
        local inner = W - 2 * S(ui.PAD)
        local question = tostring(self.text or "")
        local short = #question <= 70 and not question:find("\n")
        local text = TextBoxWidget:new{
            text = question,
            face = short and ui.face("Bold", 21) or ui.face("Medium", 18),
            width = inner,
            line_height = 0.3,
        }
        -- Long texts (release notes and the like) keep KOReader's own window.
        if text:getSize().h > Screen:getHeight() * 0.5 then
            text:free()
            return
        end

        local gap = S(12)
        local function button(label, width, primary, callback)
            return ui.tappable(ui.box(width, S(52),
                ui.text(tostring(label or ""), "SemiBold", 17,
                    { color = primary and ui.WHITE or ui.BLACK, max_width = width - S(24) }),
                { background = primary and ui.BLACK or ui.FILL, radius = S(26) }), callback)
        end
        local function row(specs)
            local width = math.floor((inner - (#specs - 1) * gap) / #specs)
            local line = HorizontalGroup:new{ ui.hspan(ui.PAD) }
            for i, spec in ipairs(specs) do
                if i > 1 then table.insert(line, ui.hspan(12)) end
                table.insert(line, button(spec.text, width, spec.primary, spec.callback))
            end
            return line
        end

        local main = {
            { text = self.cancel_text, callback = function()
                self.cancel_callback()
                UIManager:close(self)
            end },
        }
        if not self.no_ok_button then
            table.insert(main, { text = self.ok_text, primary = true, callback = function()
                self.ok_callback()
                if self.keep_dialog_open then return end
                UIManager:close(self)
            end })
        end
        local extra = {}
        for _, buttons_row in ipairs(self.other_buttons or {}) do
            local specs = {}
            for _, spec in ipairs(buttons_row) do
                table.insert(specs, { text = spec.text, callback = function()
                    if spec.callback then spec.callback() end
                    if self.keep_dialog_open then return end
                    UIManager:close(self)
                end })
            end
            table.insert(extra, row(specs))
        end

        local column = VerticalGroup:new{
            align = "left",
            VerticalSpan:new{ width = S(26) },
            HorizontalGroup:new{ ui.hspan(ui.PAD), text },
            VerticalSpan:new{ width = S(22) },
        }
        local rows = {}
        if self.other_buttons_first then
            for _, line in ipairs(extra) do table.insert(rows, line) end
            table.insert(rows, row(main))
        else
            table.insert(rows, row(main))
            for _, line in ipairs(extra) do table.insert(rows, line) end
        end
        for i, line in ipairs(rows) do
            if i > 1 then table.insert(column, VerticalSpan:new{ width = gap }) end
            table.insert(column, line)
        end
        table.insert(column, VerticalSpan:new{ width = S(24) })

        if self[1] and self[1].free then self[1]:free() end
        self.movable = Sheet.box(column)
        self[1] = BottomContainer:new{ dimen = Screen:getSize(), self.movable }
    end

    local original_init = ConfirmBox.init
    function ConfirmBox:init()
        original_init(self)
        ui.try("styling a question", restyle, self)
    end
end

-- The dictionary and Wikipedia window: nearly full width, resting at the
-- bottom of the screen (at the top when the word is in the lower half), with
-- a quieter title. Inside it is still KOReader's window, with all it can do.
local function dictionary()
    local DictQuickLookup = require("ui/widget/dictquicklookup")
    local Geom = require("ui/geometry")
    local TitleBar = require("ui/widget/titlebar")
    local original_init = DictQuickLookup.init
    function DictQuickLookup:init()
        if not rawget(self, "width") then
            self.width = Screen:getWidth() - 2 * S(12)
        end
        -- The title bar is created inside; drop its ruled line for this window.
        local original_new = TitleBar.new
        TitleBar.new = function(class, options)
            if type(options) == "table" and options.show_parent == self then
                options.with_bottom_line = false
            end
            return original_new(class, options)
        end
        local ok, err = pcall(original_init, self)
        TitleBar.new = nil
        if not ok then error(err, 0) end

        if not self[1] or not self.region then return end
        local low = false
        for _, box in ipairs(self.word_boxes or {}) do
            if box.y and box.h and box.y + box.h > Screen:getHeight() * 0.5 then low = true end
        end
        local margin = S(12)
        self.region = Geom:new{
            x = 0, y = margin,
            w = Screen:getWidth(), h = Screen:getHeight() - 2 * margin,
        }
        self.align = low and "top" or "bottom"
        self[1].dimen = self.region
        self[1].align = self.align
    end
end

-- The book map opens as Tinta's own screen (see bookmap.lua).
local function bookMap()
    local ReaderThumbnail = require("apps/reader/modules/readerthumbnail")
    local original = ReaderThumbnail.onShowBookMap
    function ReaderThumbnail:onShowBookMap(overview_mode)
        if not overview_mode then
            local ok, shown = ui.try("showing the book map", require("tinta/bookmap").show)
            if ok and shown then return true end
        end
        return original(self, overview_mode)
    end
end

-- The table of contents opens as Tinta's own list (see contents.lua).
local function tableOfContents()
    local ReaderToc = require("apps/reader/modules/readertoc")
    local original = ReaderToc.onShowToc
    function ReaderToc:onShowToc()
        local ok, shown = ui.try("showing Contents", require("tinta/contents").show)
        if ok and shown then return true end
        return original(self)
    end
end

--- Apply the look. Returns true the first time it is applied in this run.
function skin.install()
    if installed or not skin.enabled() then return false end
    installed = true
    local steps = {
        { "fonts", fonts },
        { "window sizes", sizes },
        { "buttons", buttons },
        { "questions", questions },
        { "the table of contents", tableOfContents },
        { "the dictionary window", dictionary },
        { "the highlight menus", function() require("tinta/highlights").install() end },
        { "the book map", bookMap },
    }
    for _, step in ipairs(steps) do
        ui.try("applying Tinta's look to " .. step[1], step[2])
    end
    return true
end

return skin
