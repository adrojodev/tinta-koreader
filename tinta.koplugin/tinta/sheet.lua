--[[
Sheets: white panels that slide over part of the screen from the top or the
bottom edge. The quick panel is a top sheet; pickers are bottom sheets.

Sheet is the base. It paints the panel, closes when you tap outside it or
swipe it back toward its edge, and leaves the rest of the screen visible.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local Sheet = InputContainer:extend{
    edge = "bottom",   -- "top" or "bottom"
    flash = false,     -- true: a full e-ink refresh when the sheet opens and closes
    content = nil,     -- widget shown inside the sheet (full screen width)
    on_close = nil,    -- called when the user dismisses the sheet
}

function Sheet:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        TintaSheetTap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        TintaSheetSwipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self:setContent(self.content)
end

function Sheet:setContent(content)
    self.content = content
    self[1] = content
    local size = content:getSize()
    local y = self.edge == "top" and 0 or (Screen:getHeight() - size.h)
    self.sheet_dimen = Geom:new{ x = 0, y = y, w = Screen:getWidth(), h = size.h }
end

--- Paint the white panel with its rounded end and thin edge.
-- `d` is where it sits; `edge` is the screen edge it is attached to.
function Sheet.paintShape(bb, d, edge)
    local r = S(20)
    local line = math.max(1, S(1))
    -- The rounded end: a black pill with a white one on top, shifted by one
    -- line, leaves a thin edge on the side that faces the rest of the screen.
    -- The straight part of the sheet is then a plain white rectangle.
    if edge == "top" then
        local y0 = d.y + d.h - 2 * r
        bb:paintRoundedRect(d.x, y0, d.w, 2 * r, ui.BLACK, r)
        bb:paintRoundedRect(d.x, y0 - line, d.w, 2 * r, ui.WHITE, r)
        bb:paintRect(d.x, d.y, d.w, d.h - r, ui.WHITE)
    else
        bb:paintRoundedRect(d.x, d.y, d.w, 2 * r, ui.BLACK, r)
        bb:paintRoundedRect(d.x, d.y + line, d.w, 2 * r, ui.WHITE, r)
        bb:paintRect(d.x, d.y + r, d.w, d.h - r, ui.WHITE)
    end
end

function Sheet:paintTo(bb, x, y)
    Sheet.paintShape(bb, self.sheet_dimen, self.edge)
    self.content:paintTo(bb, self.sheet_dimen.x, self.sheet_dimen.y)
end
ui.guardPaint(Sheet, "a sheet")

function Sheet:onShow()
    if self.flash then
        UIManager:setDirty(self, "full")
    else
        UIManager:setDirty(self, function() return "ui", self.sheet_dimen end)
    end
    return true
end

-- The motion sensor's "the device was turned" arrives at whatever is on top.
-- Tinta's screens cannot rotate the display themselves, so they hand it to
-- the book or file browser underneath, which can.
function Sheet:onSetRotationMode(mode)
    require("tinta/actions").event("SetRotationMode", mode)
    return true
end

function Sheet:repaint(mode, region)
    UIManager:setDirty(self, function() return mode or "ui", region or self.sheet_dimen end)
end

function Sheet:dismiss()
    if self.on_close then ui.try("closing a sheet", self.on_close) end
end

function Sheet:onTintaSheetTap(_, ges)
    if not ges.pos:intersectWith(self.sheet_dimen) then
        self:dismiss()
    end
    return true
end

function Sheet:onTintaSheetSwipe(_, ges)
    if (self.edge == "top" and ges.direction == "north")
        or (self.edge == "bottom" and ges.direction == "south") then
        self:dismiss()
    end
    return true
end

function Sheet:onCloseWidget()
    -- Whoever closed it (Tinta or KOReader), stop keeping track of it.
    local app = require("tinta/app")
    for i = #app.sheets, 1, -1 do
        if app.sheets[i] == self then table.remove(app.sheets, i) end
    end
    if self.flash then
        UIManager:setDirty(nil, "full")
    else
        UIManager:setDirty(nil, function() return "ui", self.sheet_dimen end)
    end
end

-- The small bar that hints a sheet can be swiped away.
local Grabber = Widget:extend{}

function Grabber:getSize()
    return Geom:new{ w = Screen:getWidth(), h = S(5) }
end

function Grabber:paintTo(bb, x, y)
    local w = S(54)
    ui.fillRounded(bb, x + math.floor((Screen:getWidth() - w) / 2), y, w, S(5), ui.BLACK, S(3))
end

function Sheet.grabber()
    return Grabber:new{}
end

-- ---------------------------------------------------------------------------
-- Picker: a bottom sheet with a title and a short list of choices.
-- ---------------------------------------------------------------------------
local Radio = Widget:extend{ on = false }

function Radio:getSize()
    return Geom:new{ w = S(24), h = S(24) }
end

function Radio:paintTo(bb, x, y)
    local d = S(24)
    bb:paintBorder(x, y, d, d, S(2), ui.BLACK, math.floor(d / 2))
    if self.on then
        local inner = d - 2 * S(6)
        ui.fillRounded(bb, x + S(6), y + S(6), inner, inner, ui.BLACK, math.floor(inner / 2))
    end
end

local Picker = {}

--[[
Picker.show{
    title = "Power button",
    subtitle = "What a short press does",
    options = { { text = "Sleep", value = "sleep" }, ... },
    selected = "sleep",
    on_pick = function(value) end,
    more = { text = "More actions", value_text = "All KOReader actions", callback = function() end },
    plain = false, -- true for a list of things to do rather than a choice (no radio marks)
}
]]
function Picker.show(spec)
    local app = require("tinta/app")
    local W = Screen:getWidth()
    local inner = W - 2 * S(ui.PAD)
    local sheet

    local column = VerticalGroup:new{ align = "left" }
    table.insert(column, VerticalSpan:new{ width = S(9) })
    table.insert(column, Sheet.grabber())
    table.insert(column, VerticalSpan:new{ width = S(14) })
    table.insert(column, HorizontalGroup:new{ ui.hspan(ui.PAD), ui.text(spec.title, "Bold", 21) })
    if spec.subtitle then
        local TextBoxWidget = require("ui/widget/textboxwidget")
        table.insert(column, VerticalSpan:new{ width = S(4) })
        table.insert(column, HorizontalGroup:new{
            ui.hspan(ui.PAD),
            TextBoxWidget:new{
                text = spec.subtitle,
                face = ui.face("Medium", 14),
                fgcolor = ui.TEXT2,
                width = inner,
                line_height = 0.25,
            },
        })
    end
    table.insert(column, VerticalSpan:new{ width = S(8) })

    for _, option in ipairs(spec.options) do
        local row = HorizontalGroup:new{
            ui.hspan(ui.PAD),
            ui.spread(inner, S(58), spec.plain
                and ui.text(option.text, "Medium", 19.5, { max_width = inner })
                or HorizontalGroup:new{
                    align = "center",
                    Radio:new{ on = option.value == spec.selected },
                    ui.hspan(16),
                    ui.text(option.text, "Medium", 19.5, { max_width = inner - S(40) }),
                }),
            ui.hspan(ui.PAD),
        }
        table.insert(column, ui.tappable(row, function()
            app.closeSheet(sheet)
            spec.on_pick(option.value)
        end))
    end

    if spec.more then
        local right = HorizontalGroup:new{ align = "center" }
        if spec.more.value_text then
            table.insert(right, ui.text(spec.more.value_text, "Medium", 15.5, { color = ui.TEXT2 }))
            table.insert(right, ui.hspan(6))
        end
        table.insert(right, ui.icon("right", 20))
        local row = HorizontalGroup:new{
            ui.hspan(ui.PAD),
            ui.spread(W - S(ui.PAD) - S(20), S(60), ui.text(spec.more.text, "Medium", 17.5), right),
            ui.hspan(20),
        }
        table.insert(column, ui.tappable(row, function()
            app.closeSheet(sheet)
            spec.more.callback()
        end))
    end
    table.insert(column, VerticalSpan:new{ width = S(14) })

    sheet = Sheet:new{
        edge = "bottom",
        content = column,
        on_close = function() app.closeSheet(sheet) end,
    }
    app.showSheet(sheet)
    return sheet
end

-- ---------------------------------------------------------------------------
-- SheetBox: draws the sheet shape around any content, for widgets that are
-- not Sheets themselves (KOReader's questions) but should look like one.
-- ---------------------------------------------------------------------------
local WidgetContainer = require("ui/widget/container/widgetcontainer")

local SheetBox = WidgetContainer:extend{}

function SheetBox:getSize()
    return self[1]:getSize()
end

function SheetBox:paintTo(bb, x, y)
    local size = self[1]:getSize()
    self.dimen = Geom:new{ x = x, y = y, w = size.w, h = size.h }
    Sheet.paintShape(bb, self.dimen, "bottom")
    self[1]:paintTo(bb, x, y)
end

-- KOReader's dialogs talk to their "movable" container now and then.
function SheetBox:resetEventState() end

function Sheet.box(content)
    return SheetBox:new{ content }
end

Sheet.Picker = Picker

return Sheet
