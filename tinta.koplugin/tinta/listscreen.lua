--[[
ListScreen: a full-screen page of rows under a title, used for Settings and
Transfer & sync. Every row is "label · value · chevron" or "label · switch".

items = {
    { group = "Buttons" },
    { label = "Power button", value = "Sleep", callback = function(screen) end },
    { label = "Start on Home", switch = true, callback = function(screen) end },
}
]]

local Blitbuffer = require("ffi/blitbuffer")
local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local GestureRange = require("ui/gesturerange")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local Input = Device.input
local InputContainer = require("ui/widget/container/inputcontainer")
local LineWidget = require("ui/widget/linewidget")
local OverlapGroup = require("ui/widget/overlapgroup")
local TextWidget = require("ui/widget/textwidget")
local BottomContainer = require("ui/widget/container/bottomcontainer")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local datetime = require("datetime")
local edges = require("tinta/edges")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local ListScreen = InputContainer:extend{
    covers_fullscreen = true,
    title = "",
    build = nil,  -- function(screen) -> items
    header = nil, -- optional function(screen) -> widget shown under the title
    page = 1,
}

--[[ Rows may also carry:
    label_face = function() -> face   draw the label in this typeface
    highlight = true                  soft background behind the row
    checked = true                    a check mark instead of the chevron
    indent = 22                       push the label right (design pixels)
    bold = true                       heavier label
    plain = true                      no chevron, even though the row can be tapped
    focus = true                      open the list on the page holding this row
    icon = "folder"                   an icon before the label
    hold_callback = function(screen)  what a long press does
    widget = function(screen)         draw the whole row yourself (with `height`,
    height = 74                       its height in design pixels)

The screen itself may carry `actions = { { icon = , callback = } }`, shown as
icons at the right of the title.
]]

function ListScreen:init()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    self.ges_events = {
        TintaSwipe = { GestureRange:new{ ges = "swipe", range = self.dimen } },
        TintaPan = { GestureRange:new{ ges = "pan", range = self.dimen } },
        TintaPanRelease = { GestureRange:new{ ges = "pan_release", range = self.dimen } },
        TintaTouch = { GestureRange:new{ ges = "touch", range = self.dimen } },
    }
    self.edges = edges.tracker()
    if Device:hasKeys() then
        self.key_events = {
            TintaNextPage = { { Input.group.PgFwd } },
            TintaPrevPage = { { Input.group.PgBack } },
            TintaBack = { { Input.group.Back } },
        }
    end
    self:layout()
end

function ListScreen:statusBar()
    local W = Screen:getWidth()
    local clock = datetime.secondsToHour(os.time(), G_reader_settings:isTrue("twelve_hour_clock"))
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(W - 2 * S(ui.PAD), S(42), ui.text(clock, "SemiBold", 14.5), ui.battery()),
    }
end

function ListScreen:titleBar()
    local W = Screen:getWidth()
    local back = ui.tappable(HorizontalGroup:new{
        align = "center",
        ui.hspan(14), ui.icon("left", 26), ui.hspan(10),
    }, function() self:back() end)
    local right
    local right_w = 0
    if self.actions and #self.actions > 0 then
        right = HorizontalGroup:new{ align = "center" }
        for _, action in ipairs(self.actions) do
            table.insert(right, ui.tappable(HorizontalGroup:new{
                align = "center",
                ui.hspan(10), ui.icon(action.icon, 26), ui.hspan(10),
            }, function() action.callback(self) end))
            right_w = right_w + S(46)
        end
        table.insert(right, ui.hspan(14))
    end
    local left = HorizontalGroup:new{
        align = "center",
        back,
        ui.text(self.title, "Bold", 25, { max_width = W - S(120) - right_w }),
    }
    return ui.spread(W, S(62), left, right)
end

function ListScreen:groupHeader(text)
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(Screen:getWidth() - 2 * S(ui.PAD), S(44),
            VerticalGroup:new{
                align = "left",
                VerticalSpan:new{ width = S(10) },
                ui.text(text:upper(), "Bold", 12.5, { color = ui.TEXT2 }),
            }),
    }
end

function ListScreen:row(item)
    if item.widget then
        local custom = item.widget(self)
        if not item.callback and not item.hold_callback then return custom end
        return ui.tappable(custom,
            item.callback and function() item.callback(self) end,
            item.hold_callback and function() item.hold_callback(self) end)
    end
    local W = Screen:getWidth()
    local width = W - S(ui.PAD) - S(20)
    local right = HorizontalGroup:new{ align = "center" }
    local right_w = S(26)
    if item.switch ~= nil then
        table.insert(right, ui.switch(item.switch))
        table.insert(right, ui.hspan(4))
        right_w = S(64)
    else
        if item.value then
            local value = ui.text(item.value, "Medium", 15.5, {
                color = ui.TEXT2, max_width = math.floor(width * 0.52),
            })
            right_w = right_w + value:getSize().w + S(6)
            table.insert(right, value)
            table.insert(right, ui.hspan(item.callback and 6 or 4))
        end
        if item.checked then
            table.insert(right, ui.icon("check", 24))
            table.insert(right, ui.hspan(4))
            right_w = right_w + S(8)
        elseif item.callback and not item.label_face and not item.plain then
            table.insert(right, ui.icon("right", 20))
        end
    end
    local indent = S(item.indent or 0)
    local icon_w = item.icon and (S(26) + S(16)) or 0
    local label_w = width - right_w - S(12) - indent - icon_w
    local label
    local face = item.label_face and item.label_face()
    if face then
        label = TextWidget:new{ text = item.label, face = face, max_width = label_w }
    else
        label = ui.text(item.label, item.bold and "Bold" or "Medium", 20, { max_width = label_w })
    end
    if indent > 0 then
        label = HorizontalGroup:new{ ui.hspan(item.indent), label }
    end
    if item.icon then
        label = HorizontalGroup:new{ align = "center", ui.icon(item.icon, 26), ui.hspan(16), label }
    end
    local row = HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.spread(width, S(60), label, right),
        ui.hspan(20),
    }
    if item.highlight then
        local CenterContainer = require("ui/widget/container/centercontainer")
        row = OverlapGroup:new{
            dimen = Geom:new{ w = W, h = S(60) },
            CenterContainer:new{
                dimen = Geom:new{ w = W, h = S(60) },
                ui.fill(W - 2 * S(12), S(54), ui.FILL, S(14)),
            },
            row,
        }
    end
    if not item.callback and not item.hold_callback then return row end
    return ui.tappable(row,
        item.callback and function() item.callback(self) end,
        item.hold_callback and function() item.hold_callback(self) end)
end

function ListScreen:rowDivider()
    local W = Screen:getWidth()
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        LineWidget:new{
            dimen = Geom:new{ w = W - 2 * S(ui.PAD), h = math.max(1, S(1)) },
            background = ui.LINE,
        },
    }
end

--- Split the items into pages that fit under the title.
function ListScreen:paginate(items, available)
    local pages = { {} }
    local used = 0
    local i = 1
    while i <= #items do
        local item = items[i]
        local h = item.group and S(44) or (S(item.height or 60) + S(1))
        -- Never leave a group heading alone at the bottom of a page.
        local needed = h
        if item.group and items[i + 1] then needed = needed + S(61) end
        if used + needed > available and #pages[#pages] > 0 then
            table.insert(pages, {})
            used = 0
        end
        table.insert(pages[#pages], item)
        used = used + h
        i = i + 1
    end
    return pages
end

function ListScreen:pager(count)
    local W = Screen:getWidth()
    local function arrow(icon, enabled, callback)
        local widget = HorizontalGroup:new{
            align = "center",
            ui.hspan(20), ui.icon(icon, 20), ui.hspan(20),
        }
        if not enabled then return HorizontalGroup:new{ ui.hspan(60) } end
        return ui.tappable(widget, callback)
    end
    local middle = HorizontalGroup:new{
        align = "center",
        arrow("left", self.page > 1, function() self:turn(-1) end),
        ui.text(self.page .. " / " .. count, "SemiBold", 15),
        arrow("right", self.page < count, function() self:turn(1) end),
    }
    local CenterContainer = require("ui/widget/container/centercontainer")
    return VerticalGroup:new{
        align = "left",
        LineWidget:new{ dimen = Geom:new{ w = W, h = math.max(1, S(1)) }, background = ui.LINE },
        CenterContainer:new{ dimen = Geom:new{ w = W, h = S(52) }, middle },
    }
end

function ListScreen:layout()
    if self[1] then self[1]:free() end
    local W, H = Screen:getWidth(), Screen:getHeight()
    local items = self.build and self.build(self) or {}

    local header = VerticalGroup:new{ align = "left", self:statusBar(), self:titleBar() }
    if self.header then
        local ok, extra = ui.try("building a list header", self.header, self)
        if ok and extra then table.insert(header, extra) end
    end
    local header_h = header:getSize().h
    local pages = self:paginate(items, H - header_h - S(8))
    if #pages > 1 then
        pages = self:paginate(items, H - header_h - S(53) - S(8))
    end
    self.page_count = #pages
    -- The first time, start on the page that holds the row marked `focus`.
    if not self.focus_done then
        self.focus_done = true
        for index, page_items in ipairs(pages) do
            for _, item in ipairs(page_items) do
                if item.focus then self.page = index end
            end
        end
    end
    self.page = math.max(1, math.min(self.page, #pages))

    local column = VerticalGroup:new{ align = "left", header }
    local previous_was_row = false
    for _, item in ipairs(pages[self.page]) do
        if item.group then
            table.insert(column, self:groupHeader(item.group))
            previous_was_row = false
        else
            if previous_was_row then table.insert(column, self:rowDivider()) end
            table.insert(column, self:row(item))
            previous_was_row = true
        end
    end

    local body = OverlapGroup:new{
        dimen = Geom:new{ w = W, h = H },
        column,
    }
    if #pages > 1 then
        table.insert(body, BottomContainer:new{
            dimen = Geom:new{ w = W, h = H },
            self:pager(#pages),
        })
    end

    self[1] = FrameContainer:new{
        width = W,
        height = H,
        background = Blitbuffer.COLOR_WHITE,
        bordersize = 0,
        padding = 0,
        margin = 0,
        body,
    }
end

--- Rebuild the rows (after a setting changed) and repaint.
function ListScreen:refresh()
    self.dimen = Geom:new{ x = 0, y = 0, w = Screen:getWidth(), h = Screen:getHeight() }
    for _, event in pairs(self.ges_events) do event[1].range = self.dimen end
    self:layout()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
end

function ListScreen:turn(delta)
    local target = self.page + delta
    if target < 1 or target > (self.page_count or 1) then return end
    self.page = target
    self:refresh()
end

function ListScreen:back()
    require("tinta/app").popScreen(self)
end

function ListScreen:onShow()
    UIManager:setDirty(self, function() return "ui", self.dimen end)
    return true
end

function ListScreen:edgeAction(edge)
    local app = require("tinta/app")
    if edge == "top" and not app.panel then
        app.togglePanel()
    end
end

function ListScreen:onTintaSwipe(_, ges)
    ui.try("a swipe", function()
        local edge = self.edges:swipe(ges)
        if edge then
            self:edgeAction(edge)
        elseif ges.direction == "east" then
            self:back()
        end
    end)
    return true
end

function ListScreen:onTintaTouch(_, ges)
    self.edges:touch(ges)
    return false
end

function ListScreen:onTintaPan(_, ges)
    self.edges:pan(ges)
    return true
end

function ListScreen:onTintaPanRelease(_, ges)
    ui.try("a drag", function() self:edgeAction(self.edges:release(ges)) end)
    return true
end

function ListScreen:onTintaNextPage() self:turn(1) return true end
function ListScreen:onTintaPrevPage() self:turn(-1) return true end
function ListScreen:onTintaBack() self:back() return true end

-- See Sheet:onSetRotationMode: hand the motion sensor's signal to the file
-- browser (or book) underneath, which does the rotating.
function ListScreen:onSetRotationMode(mode)
    require("tinta/actions").event("SetRotationMode", mode)
    return true
end

function ListScreen:onScreenResize()
    self:refresh()
end

function ListScreen:onCloseWidget()
    UIManager:setDirty(nil, function() return "ui", self.dimen, true end)
end

function ListScreen:paintTo(bb, x, y)
    InputContainer.paintTo(self, bb, x, y)
end
ui.guardPaint(ListScreen, "a list screen")

return ListScreen
