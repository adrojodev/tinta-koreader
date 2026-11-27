--[[
Edge drags: down from the top edge (quick panel) and up from the bottom edge
(the book menu, while reading).

A finger on the screen reaches KOReader as a "touch", then a stream of "pan"
events while it moves, and when it lifts either a "swipe" (a quick flick) or
a "pan_release" (a slow drag).

Two things follow. KOReader opens its own menus on the very first pan, so the
pans of an edge drag have to be claimed as they arrive. And some screens (the
file browser's list) keep the pans to themselves, so a slow drag is measured
from the touch to the release instead. A tracker does that bookkeeping.
]]

local Device = require("device")
local store = require("tinta/store")
local ui = require("tinta/ui")
local Screen = Device.screen

local edges = {}

--[[
"top" or "bottom" when a touch at `pos` starts one of Tinta's edge drags.

KOReader listens for its menu swipes in two shapes: a band across the top (or
bottom) eighth of the screen, and a taller block in the middle half that
reaches down to one fifth. Tinta has to cover the same ground, or a swipe
that starts a little low lands on KOReader's menu.

Tinta takes the middle three quarters of the band and all of the taller
block. The corners of the band stay with KOReader's menus (see
edges.blockedCorner for switching those off).
]]
function edges.at(pos)
    local x = pos.x / Screen:getWidth()
    local y = pos.y / Screen:getHeight()
    local in_band_part = x >= 0.125 and x <= 0.875
    local in_block = x >= 0.25 and x <= 0.75
    if (y < 0.125 and in_band_part) or (y < 0.2 and in_block) then return "top" end
    if (y > 0.875 and in_band_part) or (y > 0.8 and in_block) then return "bottom" end
    return nil
end

--[[
True when a drag that started at `pos`, going in `direction`, would open one
of KOReader's menus from a corner, and the user has switched corner menus off.
Tinta then swallows the drag so KOReader's menu stays shut. It opens nothing
of its own there: the left and right edges are where light and warmth slides
live, and those keep working.
]]
function edges.blockedCorner(pos, direction)
    if store.get("corner_menus", true) ~= false then return false end
    local x = pos.x / Screen:getWidth()
    local y = pos.y / Screen:getHeight()
    if x >= 0.125 and x <= 0.875 then return false end
    return (y < 0.125 and direction == "south") or (y > 0.875 and direction == "north")
end

--- Where the finger first touched, worked out from a "pan" event.
function edges.startOf(ges)
    return { x = ges.pos.x - ges.relative.x, y = ges.pos.y - ges.relative.y }
end

--- True when `pos` is on the left or right edge strip (light and warmth slides).
function edges.onSide(pos)
    local W = Screen:getWidth()
    return pos.x < W * 0.125 or pos.x > W * 0.875
end

local function matches(edge, direction)
    return (edge == "top" and direction == "south") or (edge == "bottom" and direction == "north")
end

function edges.tracker()
    local tracker = { start = nil }

    --- Feed a "touch" event: remember where the finger came down.
    function tracker:touch(ges)
        self.start = { x = ges.pos.x, y = ges.pos.y }
    end

    --- Feed a "pan" event. Returns "top" or "bottom" when it belongs to an
    -- edge drag (the caller then decides whether to swallow it), else nil.
    function tracker:pan(ges)
        if not ges.relative then return nil end
        -- Where the finger first touched: current position minus the travel so far.
        local start = { x = ges.pos.x - ges.relative.x, y = ges.pos.y - ges.relative.y }
        local edge = edges.at(start)
        if matches(edge, ges.direction) then return edge end
        return nil
    end

    --- Feed a "swipe" event. Returns "top" or "bottom" for an edge swipe.
    function tracker:swipe(ges)
        self.start = nil
        local edge = edges.at(ges.pos) -- a swipe reports where it started
        if matches(edge, ges.direction) then return edge end
        return nil
    end

    --- Feed a "pan_release" event. Returns "top" or "bottom" when a slow
    -- drag began on that edge and travelled far enough, mostly straight.
    function tracker:release(ges)
        local start = self.start
        self.start = nil
        if not start or not ges or not ges.pos then return nil end
        local dx, dy = ges.pos.x - start.x, ges.pos.y - start.y
        if math.abs(dy) < ui.S(60) or math.abs(dy) < 2 * math.abs(dx) then return nil end
        local edge = edges.at(start)
        if matches(edge, dy > 0 and "south" or "north") then return edge end
        return nil
    end

    return tracker
end

return edges
