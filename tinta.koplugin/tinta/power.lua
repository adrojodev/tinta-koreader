--[[
The power button: a tap, a double tap and a hold can each do something
different, chosen in Tinta's settings.

How the three are told apart:
  * hold        the key is down for 0.7 s or more when it is let go
  * double tap  a second short press ends within 0.45 s of the first
  * tap         a short press with no second one

When a double tap is set, a single tap has to wait those 0.45 s before it
acts, to see whether a second press follows. With no double tap set there is
no wait.

Left alone:
  * waking the device (any press while it sleeps)
  * KOReader's "hold for two seconds to power off"
  * everything, when all three are at their defaults (tap sleeps, double tap
    does nothing, hold sleeps): KOReader's own handlers run untouched.
]]

local Device = require("device")
local UIManager = require("ui/uimanager")
local logger = require("logger")
local time = require("ui/time")
local actions = require("tinta/actions")
local store = require("tinta/store")

local power = {}

local HOLD_MS = 700
local DOUBLE_TAP_SECONDS = 0.45

power.DEFAULTS = {
    power_press = "sleep",
    power_double = "nothing",
    power_hold = "sleep",
}

local function hasActions(list)
    if type(list) ~= "table" then return false end
    for key in pairs(list) do
        if key ~= "settings" then return true end
    end
    return false
end
power.hasActions = hasActions

--- What one of the three presses does: "sleep", "nothing", or a table of KOReader actions.
function power.choice(key)
    local value = store.get(key)
    if hasActions(value) then return value end
    if value == "sleep" or value == "nothing" then return value end
    return power.DEFAULTS[key]
end

function power.isCustomised()
    for key, default in pairs(power.DEFAULTS) do
        if power.choice(key) ~= default then return true end
    end
    return false
end

-- Our wrappers around KOReader's handlers, to recognise them later.
local wrapped_press, wrapped_release

--- Put Tinta's handling around KOReader's power-key handlers (safe to call again).
function power.install()
    local handlers = UIManager.event_handlers
    if not handlers or not handlers.PowerPress or not handlers.PowerRelease then return false end
    if handlers.PowerPress == wrapped_press and handlers.PowerRelease == wrapped_release then
        return true -- already in place
    end
    local original_press, original_release = handlers.PowerPress, handlers.PowerRelease
    local pressed_at
    local waiting_tap -- the single tap that is waiting to see if a second press follows

    local function sleep()
        return original_release()
    end

    local function run(choice)
        if choice == "sleep" then return sleep() end
        if choice == "nothing" then return end
        if not actions.run(choice) then
            logger.warn("Tinta: power button action failed, sleeping instead")
            return sleep()
        end
    end

    local function forgetWaitingTap()
        if waiting_tap then
            UIManager:unschedule(waiting_tap)
            waiting_tap = nil
        end
    end

    wrapped_press = function(...)
        pressed_at = time.now()
        return original_press(...) -- starts KOReader's two-second power-off timer
    end
    handlers.PowerPress = wrapped_press

    wrapped_release = function(...)
        local held_ms = pressed_at and time.to_ms(time.now() - pressed_at) or 0
        pressed_at = nil
        if Device.screen_saver_mode           -- asleep: this press is waking the device
            or UIManager._entered_poweroff_stage
            or not power.isCustomised() then
            forgetWaitingTap()
            return original_release(...)
        end
        -- Let go before two seconds: no power-off.
        UIManager:unschedule(UIManager.poweroff_action)

        if held_ms >= HOLD_MS then
            forgetWaitingTap()
            return run(power.choice("power_hold"))
        end

        local double = power.choice("power_double")
        if double ~= "nothing" then
            if waiting_tap then
                forgetWaitingTap()
                return run(double)
            end
            waiting_tap = function()
                waiting_tap = nil
                run(power.choice("power_press"))
            end
            UIManager:scheduleIn(DOUBLE_TAP_SECONDS, waiting_tap)
            return
        end
        return run(power.choice("power_press"))
    end
    handlers.PowerRelease = wrapped_release
    return true
end

return power
