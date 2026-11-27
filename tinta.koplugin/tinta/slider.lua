--[[
Slider: tap or drag to set a value between 0 and 1.

Two looks:
  "pill"  a fat rounded bar with its label and value inside (quick panel)
  "line"  a thin track with a round knob (book menu)
]]

local Blitbuffer = require("ffi/blitbuffer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local InputContainer = require("ui/widget/container/inputcontainer")
local time = require("ui/time")
local ui = require("tinta/ui")

local S = ui.S

local Slider = InputContainer:extend{
    style = "pill",
    width = 0,
    height = 0,
    value = 0,            -- 0..1
    label = "",           -- pill only
    icon = nil,           -- pill only
    fill = nil,           -- pill only: colour of the filled part
    light_on_fill = true, -- pill only: white label on the filled part (for dark fills)
    value_text = nil,     -- pill only: function(value) -> string
    on_change = nil,      -- function(value, is_final)
}

function Slider:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = self.width, h = self.height }
    self.ges_events = {
        TintaSliderTap = { GestureRange:new{ ges = "tap", range = self.dimen } },
        TintaSliderPan = { GestureRange:new{ ges = "pan", range = self.dimen } },
        TintaSliderPanRelease = { GestureRange:new{ ges = "pan_release", range = self.dimen } },
        TintaSliderSwipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
    }
    self.last_paint = 0
    if self.style ~= "pill" then return end
    self.fill = self.fill or ui.BLACK
    -- Two sets of label widgets: dark for the empty part, and the set used on
    -- the filled part (white on a dark fill, dark on a light one).
    self.dark = {
        icon = ui.icon(self.icon, 20),
        label = ui.text(self.label, "SemiBold", 16),
    }
    if self.light_on_fill then
        self.over = {
            icon = ui.icon(self.icon, 20, true),
            label = ui.text(self.label, "SemiBold", 16, { color = ui.WHITE }),
        }
    else
        self.over = self.dark
    end
end

function Slider:getSize()
    return Geom:new{ w = self.width, h = self.height }
end

-- The knob of a "line" slider needs room at both ends of the track.
function Slider:knobSize()
    return S(22)
end

-- Paint the whole pill in one look: `color` background, label, value.
function Slider:paintLook(bb, x, y, color, set, value_color)
    local w, h = self.width, self.height
    ui.fillRounded(bb, x, y, w, h, color, math.floor(h / 2))
    local icon_size = set.icon:getSize()
    local label_size = set.label:getSize()
    local left = x + S(16)
    set.icon:paintTo(bb, left, y + math.floor((h - icon_size.h) / 2))
    set.label:paintTo(bb, left + icon_size.w + S(10), y + math.floor((h - label_size.h) / 2))
    local value = ui.text(self.value_text and self.value_text(self.value) or "", "Bold", 15, { color = value_color })
    local value_size = value:getSize()
    value:paintTo(bb, x + w - S(18) - value_size.w, y + math.floor((h - value_size.h) / 2))
    value:free()
end

function Slider:paintPill(bb, x, y)
    local w, h = self.width, self.height
    self:paintLook(bb, x, y, ui.FILL, self.dark, ui.BLACK)
    local fill_w = math.floor(w * self.value + 0.5)
    if fill_w > 0 then
        -- Paint the "filled" look off-screen, then copy only its left part.
        local layer = Blitbuffer.new(w, h, bb:getType())
        layer:paintRect(0, 0, w, h, ui.WHITE)
        self:paintLook(layer, 0, 0, self.fill, self.over, self.light_on_fill and ui.WHITE or ui.BLACK)
        bb:blitFrom(layer, x, y, 0, 0, fill_w, h)
        layer:free()
    end
end

function Slider:paintLine(bb, x, y)
    local w, h = self.width, self.height
    local knob = self:knobSize()
    local track_h = S(6)
    local track_y = y + math.floor((h - track_h) / 2)
    local travel = w - knob
    local knob_x = x + math.floor(travel * self.value + 0.5)
    ui.fillRounded(bb, x, track_y, w, track_h, ui.TRACK, math.floor(track_h / 2))
    ui.fillRounded(bb, x, track_y, knob_x - x + math.floor(knob / 2), track_h, ui.BLACK, math.floor(track_h / 2))
    ui.fillRounded(bb, knob_x, y + math.floor((h - knob) / 2), knob, knob, ui.BLACK, math.floor(knob / 2))
end

function Slider:paintTo(bb, x, y)
    self.dimen.x, self.dimen.y = x, y
    if self.style == "pill" then
        self:paintPill(bb, x, y)
    else
        self:paintLine(bb, x, y)
    end
end

function Slider:valueAt(px)
    local value
    if self.style == "pill" then
        value = (px - self.dimen.x) / self.width
    else
        local knob = self:knobSize()
        value = (px - self.dimen.x - knob / 2) / (self.width - knob)
    end
    return math.max(0, math.min(1, value))
end

function Slider:setFromX(px, is_final)
    self.value = self:valueAt(px)
    if self.on_change then ui.try("moving a slider", self.on_change, self.value, is_final) end
end

function Slider:onTintaSliderTap(_, ges)
    self:setFromX(ges.pos.x, true)
    return true
end

function Slider:onTintaSliderPan(_, ges)
    self.panning = true
    -- Dragging sends a stream of events; the screen cannot keep up with all of them.
    local now = time.now()
    if time.to_ms(now - self.last_paint) < 150 then
        self.pending_x = ges.pos.x
        return true
    end
    self.last_paint = now
    self.pending_x = nil
    self:setFromX(ges.pos.x, false)
    return true
end

function Slider:onTintaSliderPanRelease(_, ges)
    self.panning = false
    self:setFromX(ges.pos.x, true)
    return true
end

function Slider:onTintaSliderSwipe(_, ges)
    if self.panning then
        -- The drag already moved the slider; settle on the last position seen.
        self.panning = false
        if self.pending_x then
            self:setFromX(self.pending_x, true)
        elseif self.on_change then
            ui.try("moving a slider", self.on_change, self.value, true)
        end
        return true
    end
    local dx = 0
    if ges.direction:find("east") then dx = ges.distance end
    if ges.direction:find("west") then dx = -ges.distance end
    if dx == 0 then return false end
    self:setFromX(ges.pos.x + dx, true)
    return true
end

function Slider:free()
    for _, set in ipairs({ self.dark, self.over }) do
        if set then
            set.icon:free()
            set.label:free()
        end
    end
end

return Slider
