--[[
Shared drawing helpers for Tinta: sizes, fonts, colours, icons and the few
small widgets every screen uses.

All sizes are written in "design pixels": the mockups are 632 px wide, so
ui.S(24) is 24 mockup pixels scaled to whatever the real screen is.
]]

local Blitbuffer = require("ffi/blitbuffer")
local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Font = require("ui/font")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local ImageWidget = require("ui/widget/imagewidget")
local InputContainer = require("ui/widget/container/inputcontainer")
local LeftContainer = require("ui/widget/container/leftcontainer")
local OverlapGroup = require("ui/widget/overlapgroup")
local RightContainer = require("ui/widget/container/rightcontainer")
local TextWidget = require("ui/widget/textwidget")
local Widget = require("ui/widget/widget")
local Screen = Device.screen

local ui = {}

-- Folder of the plugin, e.g. "plugins/tinta.koplugin".
ui.dir = debug.getinfo(1, "S").source:sub(2):match("^(.*)/tinta/ui%.lua$") or "plugins/tinta.koplugin"

ui.BLACK = Blitbuffer.COLOR_BLACK
ui.WHITE = Blitbuffer.COLOR_WHITE
ui.FILL = Blitbuffer.gray(0.08)   -- soft fill behind tiles, chips and buttons
ui.TRACK = Blitbuffer.gray(0.17)  -- slider and progress tracks
ui.LINE = Blitbuffer.gray(0.28)   -- hairline dividers
ui.EDGE = Blitbuffer.gray(0.45)   -- hairline around covers
ui.TEXT2 = Blitbuffer.gray(0.74)  -- secondary text

ui.PAD = 24  -- side margin of every screen, in design pixels

--[[
Tinta must never take KOReader down with it. ui.try() runs a function and,
if it fails, writes the error to KOReader's log instead of crashing.
]]
function ui.try(what, fn, ...)
    local ok, err = xpcall(fn, debug.traceback, ...)
    if not ok then
        require("logger").err("Tinta:", what, "failed:", err)
    end
    return ok, err
end

--- Make a screen close itself, rather than crash KOReader, if drawing it fails.
function ui.guardPaint(class, what)
    local paint = class.paintTo
    class.paintTo = function(self, bb, x, y)
        local ok = ui.try("drawing " .. what, paint, self, bb, x, y)
        if not ok and not self.tinta_closing then
            self.tinta_closing = true
            local UIManager = require("ui/uimanager")
            UIManager:nextTick(function() UIManager:close(self) end)
        end
    end
end

--- Design pixels to device pixels.
function ui.S(px)
    return math.floor(px * math.min(Screen:getWidth(), Screen:getHeight()) / 632 + 0.5)
end

function ui.W() return Screen:getWidth() end
function ui.H() return Screen:getHeight() end
function ui.isLandscape() return Screen:getWidth() > Screen:getHeight() end

local FONT_FILES = {
    Regular = "DMSans-Regular.ttf",
    Medium = "DMSans-Medium.ttf",
    SemiBold = "DMSans-SemiBold.ttf",
    Bold = "DMSans-Bold.ttf",
}

--- A DM Sans face whose glyphs are exactly `px` design pixels tall.
function ui.face(weight, px)
    local target = ui.S(px)
    -- Font:getFace() scales whatever we pass by the screen size; undo that so
    -- we end up at the pixel size we asked for.
    local scale = Screen:scaleBySize(1000) / 1000
    local size = (target - 0.4) / scale
    local file = FONT_FILES[weight] or FONT_FILES.Regular
    local face = Font:getFace("../" .. ui.dir .. "/fonts/" .. file, size)
    if not face then
        local heavy = weight == "Bold" or weight == "SemiBold"
        face = Font:getFace(heavy and "tfont" or "cfont", size)
    end
    return face
end

--- One line of text. opts: color, max_width (device pixels; longer text gets an ellipsis).
function ui.text(str, weight, px, opts)
    opts = opts or {}
    return TextWidget:new{
        text = str,
        face = ui.face(weight, px),
        fgcolor = opts.color or ui.BLACK,
        max_width = opts.max_width,
    }
end

--- An icon from the plugin's icons folder, `px` design pixels square.
function ui.icon(name, px, white)
    local s = ui.S(px)
    return ImageWidget:new{
        file = ui.dir .. "/icons/" .. name .. (white and "-w" or "") .. ".svg",
        width = s,
        height = s,
        alpha = true,
        is_icon = true,
        original_in_nightmode = false,
    }
end

function ui.hspan(px) return HorizontalSpan:new{ width = ui.S(px) } end

--- Fill a rounded rectangle with either a grey or an RGB colour.
function ui.fillRounded(bb, x, y, w, h, color, r)
    if w <= 0 or h <= 0 then return end
    r = math.min(r or 0, math.floor(w / 2), math.floor(h / 2))
    if Blitbuffer.isColor8(color) then
        bb:paintRoundedRect(x, y, w, h, color, r)
    else
        bb:paintRoundedRectRGB32(x, y, w, h, color, r)
    end
end

--- A box with a child on the left and another on the right, both vertically centred.
function ui.spread(width, height, left, right)
    local dimen = Geom:new{ w = width, h = height }
    local group = OverlapGroup:new{ dimen = dimen:copy() }
    if left then
        table.insert(group, LeftContainer:new{ dimen = dimen:copy(), left })
    end
    if right then
        table.insert(group, RightContainer:new{ dimen = dimen:copy(), right })
    end
    return group
end

--- A soft-filled rounded box of a fixed size with its child centred.
function ui.box(width, height, child, opts)
    opts = opts or {}
    return FrameContainer:new{
        width = width,
        height = height,
        background = opts.background or ui.FILL,
        bordersize = 0,
        padding = 0,
        margin = 0,
        radius = opts.radius or ui.S(16),
        CenterContainer:new{
            dimen = Geom:new{ w = width, h = height },
            child,
        },
    }
end

-- ---------------------------------------------------------------------------
-- Tappable: wraps any widget and calls `callback` when it is tapped.
-- ---------------------------------------------------------------------------
local Tappable = InputContainer:extend{
    callback = nil,
    hold_callback = nil,
}

function Tappable:init()
    local size = self[1]:getSize()
    self.dimen = Geom:new{ x = 0, y = 0, w = size.w, h = size.h }
    self.ges_events = {}
    if self.callback then
        self.ges_events.TintaTap = { GestureRange:new{ ges = "tap", range = self.dimen } }
    end
    if self.hold_callback then
        self.ges_events.TintaHold = { GestureRange:new{ ges = "hold", range = self.dimen } }
    end
end

function Tappable:onTintaTap()
    if self.callback then ui.try("a tap", self.callback) end
    return true
end

function Tappable:onTintaHold()
    if self.hold_callback then ui.try("a long press", self.hold_callback) end
    return true
end

function ui.tappable(widget, callback, hold_callback)
    return Tappable:new{ widget, callback = callback, hold_callback = hold_callback }
end

-- ---------------------------------------------------------------------------
-- Bar: a thin rounded progress bar.
-- ---------------------------------------------------------------------------
local Bar = Widget:extend{
    width = 0,
    height = 0,
    fraction = 0,
}

function Bar:getSize()
    return Geom:new{ w = self.width, h = self.height }
end

function Bar:paintTo(bb, x, y)
    local r = math.floor(self.height / 2)
    ui.fillRounded(bb, x, y, self.width, self.height, ui.TRACK, r)
    local fraction = math.max(0, math.min(1, self.fraction or 0))
    if fraction > 0 then
        local w = math.max(self.height, math.floor(self.width * fraction + 0.5))
        ui.fillRounded(bb, x, y, w, self.height, ui.BLACK, r)
    end
end

-- ---------------------------------------------------------------------------
-- Fill: a plain rounded rectangle, for backgrounds.
-- ---------------------------------------------------------------------------
local Fill = Widget:extend{ width = 0, height = 0, color = nil, radius = 0 }

function Fill:getSize()
    return Geom:new{ w = self.width, h = self.height }
end

function Fill:paintTo(bb, x, y)
    ui.fillRounded(bb, x, y, self.width, self.height, self.color, self.radius)
end

function ui.fill(width, height, color, radius)
    return Fill:new{ width = width, height = height, color = color or ui.FILL, radius = radius or 0 }
end

function ui.bar(width, height, fraction)
    return Bar:new{ width = width, height = height, fraction = fraction }
end

-- ---------------------------------------------------------------------------
-- Battery glyph.
-- ---------------------------------------------------------------------------
local Battery = Widget:extend{
    level = 100,
}

function Battery:getSize()
    return Geom:new{ w = ui.S(33), h = ui.S(15) }
end

function Battery:paintTo(bb, x, y)
    local w, h, b = ui.S(30), ui.S(15), ui.S(2)
    bb:paintBorder(x, y, w, h, b, ui.BLACK, ui.S(4))
    bb:paintRect(x + w, y + math.floor(h / 2) - ui.S(3), ui.S(3), ui.S(6), ui.BLACK)
    local inner = w - 2 * b - 2 * ui.S(1)
    local fill = math.floor(inner * math.max(0, math.min(100, self.level)) / 100 + 0.5)
    if fill > 0 then
        bb:paintRect(x + b + ui.S(1), y + b + ui.S(1), fill, h - 2 * b - 2 * ui.S(1), ui.BLACK)
    end
end

--- "82% [battery]" as one widget.
function ui.battery(text_px)
    local powerd = Device:getPowerDevice()
    local level = powerd:getCapacity() or 0
    return HorizontalGroup:new{
        align = "center",
        ui.text(level .. "%", "SemiBold", text_px or 14.5),
        ui.hspan(8),
        Battery:new{ level = level },
    }
end

-- ---------------------------------------------------------------------------
-- Switch: the on/off pill at the right of a settings row.
-- ---------------------------------------------------------------------------
local Switch = Widget:extend{
    on = false,
}

function Switch:getSize()
    return Geom:new{ w = ui.S(50), h = ui.S(28) }
end

function Switch:paintTo(bb, x, y)
    local w, h = ui.S(50), ui.S(28)
    ui.fillRounded(bb, x, y, w, h, self.on and ui.BLACK or Blitbuffer.gray(0.23), math.floor(h / 2))
    local knob = ui.S(22)
    local kx = self.on and (x + w - knob - ui.S(3)) or (x + ui.S(3))
    ui.fillRounded(bb, kx, y + ui.S(3), knob, knob, ui.WHITE, math.floor(knob / 2))
end

function ui.switch(on)
    return Switch:new{ on = on and true or false }
end

return ui
