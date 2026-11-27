-- Settings, the power-button picker, toasts, transfer, slider edge cases.
local app = require("tinta/app")
local store = require("tinta/store")
local UIManager = require("ui/uimanager")
local Device = require("device")
local function log(...) io.stderr:write("LOG " .. table.concat({...}, " ") .. "\n") end

local power = require("tinta/power")
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local handlers = UIManager.event_handlers
local function tapKey() handlers.PowerPress() handlers.PowerRelease() end
local function night() return G_reader_settings:isTrue("night_mode") end
local function light() return Device:getPowerDevice():isFrontlightOn() end
local function reset()
    store.set("power_press", nil) store.set("power_double", nil) store.set("power_hold", nil)
    app.closeOverlays()
end
local mark = {}

T.wait(3)
-- the picker writes what you choose
T.step(function() reset() store.set("tap_menu", nil) app.showSettings() end)
T.shot("20-settings")
T.step(function() check("opening the Tap picker", T.tapText("Tap")) end)
T.shot("21-picker-tap")
T.step(function() check("choosing an action", T.tapText("Turn the light on or off")) end)
T.step(function()
    local v = store.get("power_press")
    check("Tap is stored as the light action", type(v) == "table" and v.toggle_frontlight == true)
    check("opening the Double tap picker", T.tapText("Double tap"))
end)
T.shot("22-picker-double")
T.step(function() check("choosing Dark mode", T.tapText("Dark mode")) end)
T.step(function()
    local v = store.get("power_double")
    check("Double tap is stored as dark mode", type(v) == "table" and v.night_mode == true)
    check("opening the Hold picker", T.tapText("Hold"))
end)
T.shot("23-picker-hold")
T.step(function() check("choosing Nothing for Hold", T.tapText("Nothing")) end)
T.shot("24-settings-after")
T.step(function() check("Hold is stored as nothing", store.get("power_hold") == "nothing") end)

-- A. everything at its default: KOReader's own handler runs
T.step(function()
    reset()
    mark.slept = FAKE_POWER.slept
    tapKey()
    check("defaults: a tap sleeps", FAKE_POWER.slept == mark.slept + 1)
end)
-- B. tap set, no double tap: acts at once
T.step(function()
    reset() store.set("power_press", { tinta_panel = true })
    mark.slept = FAKE_POWER.slept
    tapKey()
    check("tap only: acts immediately", app.panel ~= nil)
    check("tap only: does not sleep", FAKE_POWER.slept == mark.slept)
    app.closePanel()
    handlers.PowerPress()
end)
T.wait(1.0)
T.step(function()
    handlers.PowerRelease()
    check("tap only: holding still sleeps", FAKE_POWER.slept == mark.slept + 1)
end)
-- C. tap and double tap both set
T.step(function()
    reset() store.set("power_press", { tinta_panel = true }) store.set("power_double", { night_mode = true })
    mark.slept, mark.night = FAKE_POWER.slept, night()
    tapKey()
    check("with double tap set: a single tap waits", app.panel == nil)
end)
T.step(function()
    check("with double tap set: the single tap then acts", app.panel ~= nil)
    check("with double tap set: single tap is not a double tap", night() == mark.night)
    app.closePanel()
    tapKey() tapKey()
    check("two quick presses run the double-tap action", night() ~= mark.night)
end)
T.step(function()
    check("two quick presses do not also run the tap action", app.panel == nil)
    check("no sleep during any of this", FAKE_POWER.slept == mark.slept)
    require("tinta/actions").run({ night_mode = true }) -- back to how it was
end)
-- D. hold set
T.step(function()
    reset() store.set("power_hold", { toggle_frontlight = true })
    mark.slept, mark.light = FAKE_POWER.slept, light()
    handlers.PowerPress()
end)
T.wait(1.0)
T.step(function()
    handlers.PowerRelease()
    check("hold: runs the hold action", light() ~= mark.light)
    check("hold: does not sleep", FAKE_POWER.slept == mark.slept)
    tapKey()
    check("hold set, tap default: a tap still sleeps", FAKE_POWER.slept == mark.slept + 1)
    require("tinta/actions").run({ toggle_frontlight = true })
end)
-- E. tap left at Sleep, double tap set
T.step(function()
    reset() store.set("power_double", { night_mode = true })
    mark.slept, mark.night = FAKE_POWER.slept, night()
    tapKey()
    check("sleep on tap waits for a possible second press", FAKE_POWER.slept == mark.slept)
end)
T.step(function()
    check("then sleeps", FAKE_POWER.slept == mark.slept + 1)
    tapKey() tapKey()
    check("double tap runs instead of sleeping", night() ~= mark.night and FAKE_POWER.slept == mark.slept + 1)
    require("tinta/actions").run({ night_mode = true })
end)
-- F. tap set to Nothing
T.step(function()
    reset() store.set("power_press", "nothing")
    mark.slept = FAKE_POWER.slept
    tapKey()
    check("tap set to Nothing does nothing", FAKE_POWER.slept == mark.slept and app.panel == nil)
    reset()
    app.showSettings()
end)
-- toggle a switch by tapping it
T.step(function() T.tapText("Open Home when a book closes") end)
T.shot("22-settings-toggled")
T.step(function() log("home_auto =", tostring(store.get("home_auto", true))) store.set("home_auto", true) end)
-- two notices in a row: only the second should remain, at the bottom
T.step(function()
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{ text = "First notice" })
    UIManager:show(InfoMessage:new{ text = "Wi-Fi is now on" })
end)
T.shot("27-toast")
T.step(function() T.tap(600, 300) end)            -- tap anywhere dismisses it
T.step(function() app.closeOverlays() app.showTransfer() end)
T.shot("24-transfer")
-- Warmth, on a light that goes 0-10 natively like the Libra Colour's
T.step(function()
    app.closeOverlays()
    local powerd = Device:getPowerDevice()
    powerd.fl_warmth_max = 10
    powerd.warmth_scale = 10
    powerd:setWarmth(80)
    app.togglePanel()
end)
T.shot("25a-panel-warmth-80")
T.step(function()
    local powerd = Device:getPowerDevice()
    local slider = app.panel.warmth
    check("warmth slider shows 80% for a warmth of 80", math.abs(slider.value - 0.8) < 0.01)
    T.tap(slider.dimen.x + slider.dimen.w - 2, slider.dimen.y + slider.dimen.h / 2)
end)
T.step(function()
    local powerd = Device:getPowerDevice()
    io.stderr:write("warmth after tapping the far right: " .. tostring(powerd:frontlightWarmth()) .. "\n")
    check("slider at 100% sets warmth to 100", powerd:frontlightWarmth() == 100)
    local slider = app.panel.warmth
    T.tap(slider.dimen.x + slider.dimen.w * 0.5, slider.dimen.y + slider.dimen.h / 2)
end)
T.step(function()
    local powerd = Device:getPowerDevice()
    check("slider at 50% sets warmth to 50", powerd:frontlightWarmth() == 50)
    powerd.fl_warmth_max = 100
    powerd.warmth_scale = 1
end)
T.step(function()
    app.closeOverlays()
    local powerd = Device:getPowerDevice()
    powerd:setIntensity(math.floor(powerd.fl_max * 0.12))
    powerd:setWarmth(20)
    app.togglePanel()
end)
T.shot("25-panel-low")
-- tap the brightness slider at 80%
T.step(function() T.tap(48 + math.floor(1168 * 0.8), 154) end)
T.shot("26-panel-tapped")
T.step(function() log("intensity:", tostring(Device:getPowerDevice():frontlightIntensity())) app.closePanel() end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
