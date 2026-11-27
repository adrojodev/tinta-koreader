--[[
Messages as toasts.

KOReader shows short notices ("Wi-Fi enabled", "Saved") as boxes in the
middle of the screen, and a second notice lands on top of the first. With
Tinta they sit near the top of the screen instead, one at a time: a new
notice replaces the one before it.

Long texts, and notices that wait for an answer, are left where they were.
]]

local CenterContainer = require("ui/widget/container/centercontainer")
local Geom = require("ui/geometry")
local Device = require("device")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local store = require("tinta/store")
local ui = require("tinta/ui")
local Screen = Device.screen

local toast = {
    current = nil,      -- the message on screen, if any
    notification = nil, -- the small notification on screen, if any
}

local installed = false

local function enabled()
    return store.get("toasts", true)
end

local installNotifications -- defined further down

function toast.install()
    if installed then return end
    installed = true
    local InfoMessage = require("ui/widget/infomessage")

    local original_init = InfoMessage.init
    InfoMessage.init = function(self)
        local on = enabled()
        if on and not self.face and not self.monospace_font then
            self.face = ui.face("Medium", 19)
        end
        original_init(self)
        if not on or self.height or not self.movable then return end
        -- Tall messages (help texts) read better where they were.
        if self.movable:getSize().h > Screen:getHeight() * 0.4 then return end
        -- Near the top, just under where the clock and battery sit.
        self[1] = VerticalGroup:new{
            align = "center",
            VerticalSpan:new{ width = ui.S(46) },
            CenterContainer:new{
                dimen = Geom:new{ w = Screen:getWidth(), h = self.movable:getSize().h },
                self.movable,
            },
        }
    end

    local original_show = InfoMessage.onShow
    InfoMessage.onShow = function(self)
        if enabled() then
            local previous = toast.current
            -- Replace a plain notice; leave alone anything that reports back
            -- to the code that showed it.
            if previous and previous ~= self and previous.dismissable and not previous.dismiss_callback then
                UIManager:close(previous)
            end
            toast.current = self
            -- A small notification still on screen makes way too.
            if toast.notification then UIManager:close(toast.notification) end
        end
        return original_show(self)
    end

    local original_close = InfoMessage.onCloseWidget
    InfoMessage.onCloseWidget = function(self)
        if toast.current == self then toast.current = nil end
        return original_close(self)
    end

    ui.try("restyling notifications", installNotifications)
end

--[[
KOReader has a second, smaller kind of notice ("Orientation unlocked",
"Frontlight 40%"): a plain square-cornered strip at the top. Give it the same
look and place as the toasts above, and the same one-at-a-time behaviour.
]]
function installNotifications()
    local FrameContainer = require("ui/widget/container/framecontainer")
    local HorizontalGroup = require("ui/widget/horizontalgroup")
    local HorizontalSpan = require("ui/widget/horizontalspan")
    local IconWidget = require("ui/widget/iconwidget")
    local Notification = require("ui/widget/notification")
    local Size = require("ui/size")
    local TextWidget = require("ui/widget/textwidget")
    local Blitbuffer = require("ffi/blitbuffer")

    local original_init = Notification.init
    Notification.init = function(self)
        original_init(self)
        if not enabled() then return end
        if self.frame and self.frame.free then self.frame:free() end
        self.frame = FrameContainer:new{
            background = Blitbuffer.COLOR_WHITE,
            radius = Size.radius.window,
            HorizontalGroup:new{
                align = "center",
                IconWidget:new{ icon = "notice-info", alpha = true },
                HorizontalSpan:new{ width = Size.span.horizontal_default },
                TextWidget:new{
                    text = self.text,
                    face = ui.face("Medium", 19),
                    max_width = math.floor(Screen:getWidth() * 2 / 3),
                },
            },
        }
        self[1] = VerticalGroup:new{
            align = "center",
            VerticalSpan:new{ width = ui.S(46) },
            CenterContainer:new{
                dimen = Geom:new{ w = Screen:getWidth(), h = self.frame:getSize().h },
                self.frame,
            },
        }
        -- One notice at a time, whichever kind it is.
        if toast.notification and toast.notification ~= self then
            UIManager:close(toast.notification)
        end
        local message = toast.current
        if message and message.dismissable and not message.dismiss_callback then
            UIManager:close(message)
        end
        toast.notification = self
    end

    local original_close = Notification.onCloseWidget
    Notification.onCloseWidget = function(self)
        if toast.notification == self then toast.notification = nil end
        return original_close(self)
    end
end

--- Show a short notice from Tinta itself.
function toast.show(text, seconds)
    local InfoMessage = require("ui/widget/infomessage")
    UIManager:show(InfoMessage:new{
        text = text,
        timeout = seconds or 2,
        show_icon = false,
    })
end

return toast
