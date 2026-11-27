-- Emulator-only test driver (never installed on the Kobo).
-- Runs the Lua script named by $TINTA_TEST a moment after KOReader starts.
local script = os.getenv("TINTA_TEST")
if not script then return end

local UIManager = require("ui/uimanager")
local Device = require("device")

local shots_dir = os.getenv("TINTA_SHOTS") or "/tmp"

-- Mirror the Kobo's setting: KOReader's menus open by swipe only, not by tap.
if G_reader_settings then G_reader_settings:saveSetting("activate_menu", "swipe") end

-- The emulator has no power key. Give it stand-in handlers, so Tinta's
-- power-button hook has something to wrap and tests can "press" it.
_G.FAKE_POWER = { slept = 0 }
UIManager.event_handlers = UIManager.event_handlers or {}
UIManager.event_handlers.PowerPress = function() end
UIManager.event_handlers.PowerRelease = function() _G.FAKE_POWER.slept = _G.FAKE_POWER.slept + 1 end
UIManager.poweroff_action = UIManager.poweroff_action or function() end

-- Globals for test scripts.
_G.T = {
    -- Queue of steps: each runs, the UI repaints, then the next runs.
    steps = {},
    step = function(fn) table.insert(_G.T.steps, fn) end,
    shot = function(name)
        table.insert(_G.T.steps, function()
            UIManager:forceRePaint()
            Device.screen:shot(shots_dir .. "/" .. name .. ".png")
            io.stderr:write("SHOT " .. name .. "\n")
        end)
    end,
    -- Tap the innermost tappable thing on the top screen that shows `text`.
    tapText = function(text)
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        local function contains(w, depth)
            if type(w) ~= "table" or depth > 40 then return false end
            if rawget(w, "text") == text then return true end
            for _, child in ipairs(w) do
                if contains(child, depth + 1) then return true end
            end
            return false
        end
        local found
        local function walk(w, depth)
            if type(w) ~= "table" or depth > 40 or found then return end
            for _, child in ipairs(w) do walk(child, depth + 1) end
            if not found and w.ges_events and w.ges_events.TintaTap and w.dimen and contains(w, 0) then
                found = w
            end
        end
        walk(top, 0)
        if not found then
            io.stderr:write("tapText: nothing shows '" .. text .. "'\n")
            return false
        end
        _G.T.tap(found.dimen.x + math.floor(found.dimen.w / 2), found.dimen.y + math.floor(found.dimen.h / 2))
        return true
    end,
    -- Tap the nth tappable thing on the top screen that shows the icon `name`.
    tapIcon = function(name, nth)
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        local suffix = "/" .. name .. ".svg"
        local function contains(w, depth)
            if type(w) ~= "table" or depth > 40 then return false end
            local file = rawget(w, "file")
            if type(file) == "string" and file:sub(-#suffix) == suffix then return true end
            for _, child in ipairs(w) do
                if contains(child, depth + 1) then return true end
            end
            return false
        end
        local found = {}
        local function walk(w, depth)
            if type(w) ~= "table" or depth > 40 then return false end
            local inner = false
            for _, child in ipairs(w) do
                if walk(child, depth + 1) then inner = true end
            end
            if not inner and w.ges_events and w.ges_events.TintaTap and w.dimen and contains(w, 0) then
                table.insert(found, w)
                return true
            end
            return inner
        end
        walk(top, 0)
        local target = found[nth or 1]
        if not target then
            io.stderr:write("tapIcon: no " .. name .. " #" .. tostring(nth or 1) .. "\n")
            return false
        end
        _G.T.tap(target.dimen.x + math.floor(target.dimen.w / 2), target.dimen.y + math.floor(target.dimen.h / 2))
        return true
    end,
    -- Tap one of KOReader's own buttons (in a dialog) by its label.
    tapKO = function(text)
        local top = UIManager._window_stack[#UIManager._window_stack].widget
        local found
        local function walk(w, depth)
            if type(w) ~= "table" or depth > 40 or found then return end
            if rawget(w, "text") == text and w.callback and w.dimen and w.frame then found = w return end
            for _, child in ipairs(w) do walk(child, depth + 1) end
            -- dialogs keep their content in named fields too
            for _, key in ipairs({ "movable", "button_table", "container", "dialog_frame" }) do
                local child = rawget(w, key)
                if type(child) == "table" then walk(child, depth + 1) end
            end
        end
        walk(top, 0)
        if not found then return false end
        _G.T.tap(found.dimen.x + math.floor(found.dimen.w / 2), found.dimen.y + math.floor(found.dimen.h / 2))
        return true
    end,
    wait = function(seconds)
        for _ = 1, math.ceil(seconds / 0.6) do
            table.insert(_G.T.steps, function() end)
        end
    end,
    tap = function(x, y)
        local Geom = require("ui/geometry")
        local Event = require("ui/event")
        local time = require("ui/time")
        UIManager:sendEvent(Event:new("Gesture", {
            ges = "tap", pos = Geom:new{ x = x, y = y, w = 0, h = 0 }, time = time.now(),
        }))
    end,
    -- A real finger drag: touch down, move, lift, fed through KOReader's own
    -- gesture detector, so "pan" events arrive before the final "swipe" just
    -- as they do on the device. duration_ms under ~900 ends as a swipe.
    drag = function(x0, y0, x1, y1, duration_ms)
        local Event = require("ui/event")
        local time = require("ui/time")
        local input = Device.input
        local detector = input.gesture_detector
        duration_ms = duration_ms or 200
        local t0 = time.now()
        local tev = { id = 77, slot = 0, x = x0, y = y0, timev = t0 }
        local seen = {}
        local function feed()
            for _, ges in ipairs(detector:feedEvent({ tev }) or {}) do
                table.insert(seen, ges.ges)
                input:gestureAdjustHook(ges)
                UIManager:sendEvent(Event:new("Gesture", detector:adjustGesCoordinate(ges)))
            end
        end
        feed()
        local steps = 14
        for i = 1, steps do
            tev.x = math.floor(x0 + (x1 - x0) * i / steps)
            tev.y = math.floor(y0 + (y1 - y0) * i / steps)
            tev.timev = t0 + time.ms(duration_ms * i / steps)
            feed()
        end
        tev.id = -1
        tev.timev = t0 + time.ms(duration_ms + 5)
        feed()
        return table.concat(seen, ",")
    end,
    -- A finger that goes down and stays (for long presses). Lift it with fingerUp.
    fingerDown = function(x, y)
        local Event = require("ui/event")
        local time = require("ui/time")
        local input = Device.input
        local detector = input.gesture_detector
        local tev = { id = 78, slot = 0, x = x, y = y, timev = time.now() }
        _G.T.finger = tev
        for _, ges in ipairs(detector:feedEvent({ tev }) or {}) do
            input:gestureAdjustHook(ges)
            UIManager:sendEvent(Event:new("Gesture", detector:adjustGesCoordinate(ges)))
        end
    end,
    -- Move the held finger to (x, y) and lift it.
    fingerUp = function(x, y)
        local Event = require("ui/event")
        local time = require("ui/time")
        local input = Device.input
        local detector = input.gesture_detector
        local tev = _G.T.finger
        local x0, y0 = tev.x, tev.y
        local function feed()
            for _, ges in ipairs(detector:feedEvent({ tev }) or {}) do
                input:gestureAdjustHook(ges)
                UIManager:sendEvent(Event:new("Gesture", detector:adjustGesCoordinate(ges)))
            end
        end
        for i = 1, 8 do
            tev.x = math.floor(x0 + (x - x0) * i / 8)
            tev.y = math.floor(y0 + (y - y0) * i / 8)
            tev.timev = time.now()
            feed()
        end
        tev.id = -1
        tev.timev = time.now()
        feed()
        _G.T.finger = nil
    end,
    swipe = function(x, y, direction, distance)
        local Geom = require("ui/geometry")
        local Event = require("ui/event")
        local time = require("ui/time")
        UIManager:sendEvent(Event:new("Gesture", {
            ges = "swipe", pos = Geom:new{ x = x, y = y, w = 0, h = 0 },
            direction = direction, distance = distance or 300, time = time.now(),
        }))
    end,
}

local function run()
    local i = 0
    local function nextStep()
        i = i + 1
        local fn = _G.T.steps[i]
        if not fn then
            io.stderr:write("TEST DONE\n")
            UIManager:quit()
            return
        end
        local ok, err = xpcall(fn, debug.traceback)
        if not ok then
            io.stderr:write("TEST ERROR in step " .. i .. ": " .. tostring(err) .. "\n")
            UIManager:quit()
            return
        end
        UIManager:scheduleIn(0.6, nextStep)
    end
    nextStep()
end

UIManager:scheduleIn(2.5, function()
    local ok, err = xpcall(dofile, debug.traceback, script)
    if not ok then
        io.stderr:write("TEST LOAD ERROR: " .. tostring(err) .. "\n")
        UIManager:quit()
        return
    end
    run()
end)
