--[[
Cover: a book cover cropped to fill a fixed box, with a hairline edge.
Without an image it is a soft box showing the book's title (or a book icon).
]]

local Device = require("device")
local Geom = require("ui/geometry")
local RenderImage = require("ui/renderimage")
local TextBoxWidget = require("ui/widget/textboxwidget")
local Widget = require("ui/widget/widget")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local Cover = Widget:extend{
    width = 0,
    height = 0,
    image = nil, -- Blitbuffer from the cover cache; this widget frees it
    title = nil, -- shown when there is no image
}

function Cover:init()
    if not self.image then return end
    local iw, ih = self.image:getWidth(), self.image:getHeight()
    local scale = math.max(self.width / iw, self.height / ih)
    local sw, sh = math.ceil(iw * scale), math.ceil(ih * scale)
    if sw ~= iw or sh ~= ih then
        self.image = RenderImage:scaleBlitBuffer(self.image, sw, sh, true)
    end
end

function Cover:getSize()
    return Geom:new{ w = self.width, h = self.height }
end

function Cover:paintTo(bb, x, y)
    local w, h = self.width, self.height
    if self.image then
        local ox = math.floor((self.image:getWidth() - w) / 2)
        local oy = math.floor((self.image:getHeight() - h) / 2)
        bb:blitFrom(self.image, x, y, ox, oy, w, h)
        -- Dark mode inverts the whole screen; invert the cover first so it
        -- comes out looking normal.
        if Screen.night_mode then bb:invertRect(x, y, w, h) end
    else
        bb:paintRect(x, y, w, h, ui.FILL)
        if self.title and self.title ~= "" then
            local pad = S(8)
            local text = TextBoxWidget:new{
                text = self.title,
                face = ui.face("SemiBold", 12.5),
                width = w - 2 * pad,
                height = h - 2 * pad,
                height_overflow_show_ellipsis = true,
                bgcolor = ui.FILL,
                alignment = "center",
            }
            text:paintTo(bb, x + pad, y + pad)
            text:free()
        else
            local icon = ui.icon("book", 28)
            local size = icon:getSize()
            icon:paintTo(bb, x + math.floor((w - size.w) / 2), y + math.floor((h - size.h) / 2))
            icon:free()
        end
    end
    bb:paintBorder(x, y, w, h, math.max(1, S(1)), ui.EDGE)
end

function Cover:free()
    if self.image then
        self.image:free()
        self.image = nil
    end
end

return Cover
