--[[
Quick panel: swipe down from the top edge. Brightness and warmth sliders,
eight tiles, and (for now) shortcuts to KOReader's own menus.
]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local InputContainer = require("ui/widget/container/inputcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local datetime = require("datetime")
local time = require("ui/time")
local actions = require("tinta/actions")
local app = require("tinta/app")
local data = require("tinta/data")
local Sheet = require("tinta/sheet")
local Slider = require("tinta/slider")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

-- ---------------------------------------------------------------------------

local Panel = Sheet:extend{
    edge = "top",
    flash = true,
    name = "tinta_panel",
}

function Panel:init()
    self.on_close = function() app.closePanel() end
    self.content = self:buildContent()
    Sheet.init(self)
end

local function percentText(value)
    return math.floor(value * 100 + 0.5) .. "%"
end

function Panel:sliders(inner)
    local rows = {}
    if not Device:hasFrontlight() then return rows end
    local powerd = Device:getPowerDevice()

    local span = powerd.fl_max - powerd.fl_min
    local brightness = Slider:new{
        width = inner, height = S(46),
        label = "Brightness", icon = "sun",
        value = powerd:isFrontlightOn() and (powerd:frontlightIntensity() - powerd.fl_min) / span or 0,
        value_text = function(value)
            if value <= 0 then return "Off" end
            return percentText(value)
        end,
        on_change = function(value, is_final)
            local level = math.floor(powerd.fl_min + value * span + 0.5)
            powerd:setIntensity(level)
            self:repaint(is_final and "ui" or "fast", self.brightness.dimen)
        end,
    }
    self.brightness = brightness
    table.insert(rows, brightness)

    if Device:hasNaturalLight() then
        -- Warmth is always 0-100 when talking to KOReader, whatever range the
        -- device's own light uses (the Libra Colour's is 0-10).
        local colour = Screen:isColorEnabled() and not Screen.night_mode
        local warmth = Slider:new{
            width = inner, height = S(46),
            label = "Warmth", icon = "flame",
            fill = colour and Blitbuffer.colorFromString("#E9B45F") or Blitbuffer.gray(0.32),
            light_on_fill = false,
            value = math.max(0, math.min(1, (powerd:frontlightWarmth() or 0) / 100)),
            value_text = percentText,
            on_change = function(value, is_final)
                powerd:setWarmth(math.floor(value * 100 + 0.5))
                self:repaint(is_final and "ui" or "fast", self.warmth.dimen)
            end,
        }
        self.warmth = warmth
        table.insert(rows, warmth)
    end
    return rows
end

--- The tiles shown, in order. Each: icon, label, on (highlighted), run.
function Panel:tileList()
    local in_reader = actions.inReader()
    local tiles = {}
    local function add(tile) table.insert(tiles, tile) end

    -- Home first; it is highlighted while Home is the screen behind the panel.
    add{ icon = "home", label = "Home", on = app.home ~= nil and #app.screens == 0,
         callback = function() app.showHome() end }
    if Device:hasWifiToggle() then
        add{ icon = "wifi", label = "Wi-Fi", on = data.wifiOn(), run = { toggle_wifi = true } }
    end
    add{ icon = "moon", label = "Dark mode", on = G_reader_settings:isTrue("night_mode"), run = { night_mode = true } }
    if Device:hasGSensor() then
        -- "On" means the screen really follows the device: the motion sensor
        -- is listened to, and KOReader's orientation lock (which only allows
        -- upside-down flips) is off.
        local listening = not G_reader_settings:isTrue("input_ignore_gsensor")
        local locked = G_reader_settings:isTrue("input_lock_gsensor")
        local on = listening and not locked
        add{ icon = "autorot", label = "Auto-rotate", on = on, callback = function()
            local turn_on = not on
            G_reader_settings:saveSetting("input_ignore_gsensor", not turn_on)
            Device:toggleGSensor(turn_on)
            if turn_on then
                G_reader_settings:saveSetting("input_lock_gsensor", false)
                Device:lockGSensor(false)
            end
            require("tinta/toast").show(turn_on and "Auto-rotate is on" or "Auto-rotate is off")
        end }
    end
    add{ icon = "rotate", label = "Rotate", run = { iterate_rotation = true } }
    add{ icon = "sparkles", label = "Refresh", run = { full_refresh = true } }
    if in_reader and actions.exists("kosync_sync_now") then
        add{ icon = "sync", label = "Sync now", run = { kosync_sync_now = true } }
    elseif in_reader and actions.exists("kosync_push_progress") then
        add{ icon = "sync", label = "Sync now", run = { kosync_push_progress = true } }
    else
        add{ icon = "list", label = "History", run = { history = true } }
    end
    add{ icon = "sliders", label = "Settings", callback = function() app.showSettings() end }
    return tiles
end

function Panel:tile(spec, width)
    local on = spec.on and true or false
    local content = VerticalGroup:new{
        align = "center",
        ui.icon(spec.icon, 26, on),
        VerticalSpan:new{ width = S(7) },
        ui.text(spec.label, "SemiBold", 13.5, { color = on and ui.WHITE or ui.BLACK }),
    }
    local box = ui.box(width, S(84), content, { background = on and ui.BLACK or ui.FILL })
    return ui.tappable(box, function()
        -- Close first, so whatever the action shows is not hidden behind the panel.
        app.closePanel()
        if spec.callback then
            spec.callback()
        else
            actions.run(spec.run)
        end
    end)
end

function Panel:pill(label, width, callback)
    return ui.tappable(ui.box(width, S(46), ui.text(label, "SemiBold", 16), { radius = S(23) }), callback)
end

function Panel:showPowerMenu()
    app.closePanel()
    local options = {}
    if Device:canSuspend() then table.insert(options, { text = "Sleep", value = { suspend = true } }) end
    if Device:canRestart() then table.insert(options, { text = "Restart KOReader", value = { restart = true } }) end
    if Device:canPowerOff() then table.insert(options, { text = "Power off", value = { poweroff = true } }) end
    table.insert(options, {
        text = Device:isKobo() and "Exit to Kobo" or "Exit KOReader",
        value = { exit = true },
    })
    Sheet.Picker.show{
        title = "Power",
        plain = true,
        options = options,
        on_pick = function(run) actions.run(run) end,
    }
end

function Panel:buildContent()
    local W = Screen:getWidth()
    local inner = W - 2 * S(ui.PAD)
    local column = VerticalGroup:new{ align = "left" }

    -- Date and time on the left; battery and the power menu on the right.
    local clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
    local power = ui.tappable(HorizontalGroup:new{
        ui.hspan(14), ui.icon("power", 26), ui.hspan(2),
    }, function() self:showPowerMenu() end)
    table.insert(column, HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(inner, S(54),
            ui.text(os.date("%a %d %b") .. " · " .. clock, "SemiBold", 16),
            HorizontalGroup:new{ align = "center", ui.battery(16), power }),
    })

    for _, slider in ipairs(self:sliders(inner)) do
        table.insert(column, HorizontalGroup:new{ ui.hspan(ui.PAD), slider })
        table.insert(column, VerticalSpan:new{ width = S(12) })
    end
    table.insert(column, VerticalSpan:new{ width = S(4) })

    -- Tiles: four to a row, or all eight in one row when the screen is wide.
    local tiles = self:tileList()
    local per_row = ui.isLandscape() and 8 or 4
    local gap = S(12)
    local tile_w = math.floor((inner - (per_row - 1) * gap) / per_row)
    local row
    for i, spec in ipairs(tiles) do
        if (i - 1) % per_row == 0 then
            row = HorizontalGroup:new{ ui.hspan(ui.PAD) }
            table.insert(column, row)
            table.insert(column, VerticalSpan:new{ width = gap })
        else
            table.insert(row, ui.hspan(12))
        end
        table.insert(row, self:tile(spec, tile_w))
    end

    -- Tinta's book menu, and KOReader's own menu for everything else.
    local pills = HorizontalGroup:new{ ui.hspan(ui.PAD) }
    if actions.inReader() then
        local pill_w = math.floor((inner - gap) / 2)
        table.insert(pills, self:pill("Book menu", pill_w, function() app.showBookMenu() end))
        table.insert(pills, ui.hspan(12))
        table.insert(pills, self:pill("KOReader menu", pill_w, function() app.showClassicMenu() end))
    else
        table.insert(pills, self:pill("KOReader menu", inner, function() app.showClassicMenu() end))
    end
    table.insert(column, VerticalSpan:new{ width = S(2) })
    table.insert(column, pills)

    table.insert(column, VerticalSpan:new{ width = S(16) })
    table.insert(column, Sheet.grabber())
    table.insert(column, VerticalSpan:new{ width = S(12) })
    return column
end

function Panel:onScreenResize()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self:setContent(self:buildContent())
    UIManager:setDirty("all", "ui")
end

function Panel:onCloseWidget()
    Sheet.onCloseWidget(self)
    if app.panel == self then app.panel = nil end
end

return Panel
