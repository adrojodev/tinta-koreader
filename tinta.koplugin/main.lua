--[[
Tinta: a simple home screen, quick panel, book menu and settings layer for KOReader.

This file only wires things up:
  * swipe down from the top edge       -> quick panel
  * swipe up from the bottom edge      -> book menu (while reading)
  * tap in the middle of a page        -> book menu
  * the power key                      -> whatever the user picked in Settings
  * Home appears when KOReader starts and when a book is closed

The screens themselves live in the tinta/ folder.
]]

local Device = require("device")
local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local InputContainer = require("ui/widget/container/inputcontainer")
local WidgetContainer = require("ui/widget/container/widgetcontainer")
local _ = require("gettext")

local actions = require("tinta/actions")
local app = require("tinta/app")
local edges = require("tinta/edges")
local store = require("tinta/store")
local tinta_ui = require("tinta/ui")

local Tinta = WidgetContainer:extend{
    name = "tinta",
    is_doc_only = false,
}

-- Things done once per KOReader run, not once per book.
local session_started = false
local home_shown_this_run = false

function Tinta:onDispatcherRegisterActions()
    Dispatcher:registerAction("tinta_home",
        { category = "none", event = "TintaHome", title = _("Tinta: go Home"), general = true })
    Dispatcher:registerAction("tinta_panel",
        { category = "none", event = "TintaPanel", title = _("Tinta: quick panel"), general = true })
    Dispatcher:registerAction("tinta_book_menu",
        { category = "none", event = "TintaBookMenu", title = _("Tinta: book menu"), reader = true, separator = true })
end

function Tinta:init()
    self:onDispatcherRegisterActions()
    if not session_started then
        session_started = true
        local restyled = require("tinta/skin").install()
        require("tinta/toast").install()
        -- The file browser built its list before the look was applied; build
        -- it once more so it matches.
        if restyled and self:inFileBrowser() then
            local browser = self.ui
            UIManager:nextTick(function()
                if require("apps/filemanager/filemanager").instance == browser then
                    tinta_ui.try("rebuilding the file browser", browser.reinit, browser)
                end
            end)
        end
    end
    require("tinta/power").install()
    if Device:isTouchDevice() then
        self:registerSwipes()
    end
    if self.ui.menu and self.ui.menu.registerToMainMenu then
        self.ui.menu:registerToMainMenu(self)
    end
    if self:inFileBrowser() then
        self:maybeShowHome()
    end
end

function Tinta:inFileBrowser()
    return self.ui.document == nil
end

--- Put Home on top of the file browser when it has just been created.
function Tinta:maybeShowHome()
    local wanted = app.pending_home or store.get("home_auto", true)
    app.pending_home = false
    if not wanted then return end

    -- Safety net. Before the first Home of a run, leave a marker on disk and
    -- remove it once Home is on screen. If the marker is still there at the
    -- next start, Home did not survive last time: skip it, so that a problem
    -- in Tinta can never keep KOReader from starting.
    local first = not home_shown_this_run
    if first and store.get("home_starting") then
        store.set("home_starting", nil)
        home_shown_this_run = true
        UIManager:scheduleIn(1, function()
            require("tinta/toast").show(
                "Tinta's Home did not open properly last time, so it was skipped.\nSwipe up from the bottom edge to try again.", 6)
        end)
        return
    end

    local ui = self.ui
    UIManager:nextTick(function()
        local FileManager = require("apps/filemanager/filemanager")
        local ReaderUI = require("apps/reader/readerui")
        if FileManager.instance ~= ui or ReaderUI.instance then return end
        if first then
            home_shown_this_run = true
            store.set("home_starting", true)
            UIManager:scheduleIn(3, function() store.set("home_starting", nil) end)
        end
        app.showHome()
    end)
end

--[[
Edge drags in a book and in the file browser.

KOReader opens its own menus on the first movement of a drag from the top or
bottom edge, so Tinta claims those movements as they happen and acts when the
finger lifts. Only the middle three quarters of each edge count; the corners
and the left and right edges stay with KOReader (its menus, light, warmth).
]]
function Tinta:registerSwipes()
    local swipe_overrides, pan_overrides, release_overrides
    -- Whoever holds KOReader's own menu gestures is where ours must go, or
    -- "overrides" has nothing to override. In a book that is the reader
    -- itself; in the file browser it is the browser's menu module, which
    -- sees gestures before the browser does.
    local owner = self.ui
    if self:inFileBrowser() then
        if self.ui.menu and self.ui.menu.registerTouchZones then owner = self.ui.menu end
        swipe_overrides = { "filemanager_ext_swipe", "filemanager_swipe" }
        pan_overrides = {}
        release_overrides = {}
    else
        swipe_overrides = {
            "readermenu_ext_swipe", "readermenu_swipe",
            "readerconfigmenu_ext_swipe", "readerconfigmenu_swipe",
            "rolling_swipe", "paging_swipe",
        }
        pan_overrides = {
            "readermenu_ext_pan", "readermenu_pan",
            "readerconfigmenu_ext_pan", "readerconfigmenu_pan",
            "rolling_pan", "paging_pan",
        }
        release_overrides = { "rolling_pan_release", "paging_pan_release" }
    end

    local tracker = edges.tracker()
    local whole_screen = { ratio_x = 0, ratio_y = 0, ratio_w = 1, ratio_h = 1 }

    local reading = not self:inFileBrowser()

    -- Top edge: the quick panel, everywhere. Bottom edge: the book menu, and
    -- only while reading; in the file browser Tinta leaves that drag alone.
    local function claims(edge)
        return edge == "top" or (edge == "bottom" and reading)
    end

    local function act(edge)
        if not claims(edge) then return false end
        if edge == "top" then
            if not app.panel then tinta_ui.try("opening the quick panel", app.togglePanel) end
        else
            tinta_ui.try("opening the book menu", app.showBookMenu)
        end
        return true
    end

    if not self:inFileBrowser() then
        self:registerBookMenuTap()
    end

    owner:registerTouchZones({
        {
            id = "tinta_edge_touch",
            ges = "touch",
            screen_zone = whole_screen,
            handler = function(ges) tracker:touch(ges) end, -- only takes note; never claims it
        },
        {
            id = "tinta_edge_pan",
            ges = "pan",
            screen_zone = whole_screen,
            overrides = pan_overrides,
            handler = function(ges)
                if claims(tracker:pan(ges)) then return true end
                return ges.relative ~= nil and edges.blockedCorner(edges.startOf(ges), ges.direction)
            end,
        },
        {
            id = "tinta_edge_swipe",
            ges = "swipe",
            screen_zone = whole_screen,
            overrides = swipe_overrides,
            handler = function(ges)
                if act(tracker:swipe(ges)) then return true end
                if edges.blockedCorner(ges.pos, ges.direction) then
                    -- Keep KOReader's menu shut, but let a light or warmth
                    -- slide that starts in the corner still do its job.
                    if owner ~= self.ui then
                        actions.towardBase(InputContainer.onGesture, self.ui, ges)
                    end
                    return true
                end
            end,
        },
        {
            id = "tinta_edge_pan_release",
            ges = "pan_release",
            screen_zone = whole_screen,
            overrides = release_overrides,
            handler = function(ges) return act(tracker:release(ges)) end,
        },
    })

    -- In a book, the user's own slides along the left and right edges (light,
    -- warmth) are looked at before Tinta's swipe handling.
    if reading and self.ui.touch_zone_dg then
        for _, id in ipairs({
            "one_finger_swipe_left_edge_down", "one_finger_swipe_left_edge_up",
            "one_finger_swipe_right_edge_down", "one_finger_swipe_right_edge_up",
        }) do
            self.ui.touch_zone_dg:addNodeDep("tinta_edge_swipe", id)
        end
        self.ui:registerTouchZones({}) -- recompute the order
    end
end

--[[
A tap in the middle of the page opens the book menu.

It sits in front of KOReader's page-turn taps, but behind taps on links and
on highlights, so those keep working in the middle of the page.
]]
function Tinta:registerBookMenuTap()
    local id = "tinta_book_menu_tap"
    self.ui:registerTouchZones({
        {
            id = id,
            ges = "tap",
            screen_zone = { ratio_x = 1 / 3, ratio_y = 0.125, ratio_w = 1 / 3, ratio_h = 0.75 },
            overrides = { "tap_forward", "tap_backward" },
            handler = function()
                if not store.get("tap_menu", true) then return false end
                local ok, shown = tinta_ui.try("opening the book menu", app.showBookMenu)
                return ok and shown or false
            end,
        },
    })
    local graph = self.ui.touch_zone_dg
    if graph then
        graph:addNodeDep(id, "tap_link")
        graph:addNodeDep(id, "readerhighlight_tap")
        self.ui:registerTouchZones({}) -- recompute the order
    end
end

function Tinta:onTintaBookMenu()
    tinta_ui.try("opening the book menu", app.showBookMenu)
    return true
end

-- KOReader rotates the screen right after this event; Tinta's own screens
-- then need laying out again for the new shape.
function Tinta:onSetRotationMode()
    UIManager:nextTick(function() tinta_ui.try("re-laying out after rotation", app.relayout) end)
end

--[[
The dictionary window's buttons. KOReader builds two ruled rows:
previous / Highlight / next, then Wikipedia / Search / Close. It asks its
plugins for changes just before drawing them, so Tinta turns them into one
row of actions: previous, Highlight, Wikipedia, Search, next. Close goes;
the window already closes from its corner or with a tap outside.
(Wikipedia results have their own set of buttons and are left as they are.)
]]
function Tinta:onDictButtonsReady(window, buttons)
    if not require("tinta/skin").enabled() then return end
    if type(buttons) ~= "table" or (window and window.is_wiki) then return end
    local by_id, others = {}, {}
    for _, row in ipairs(buttons) do
        local kept = {}
        for _, button in ipairs(row) do
            if button.id and by_id[button.id] == nil
                and (button.id == "prev_dict" or button.id == "next_dict" or button.id == "highlight"
                     or button.id == "wikipedia" or button.id == "search" or button.id == "close") then
                by_id[button.id] = button
            else
                table.insert(kept, button)
            end
        end
        if #kept > 0 then table.insert(others, kept) end
    end
    if not (by_id.prev_dict and by_id.next_dict and by_id.highlight and by_id.wikipedia and by_id.search) then
        return -- not the layout we know; leave it alone
    end
    for i = #buttons, 1, -1 do buttons[i] = nil end
    for _, row in ipairs(others) do table.insert(buttons, row) end
    table.insert(buttons, {
        by_id.prev_dict, by_id.highlight, by_id.wikipedia, by_id.search, by_id.next_dict,
    })
    -- No return value: other plugins get to add their buttons too.
end

function Tinta:onTintaHome()
    tinta_ui.try("going Home", app.showHome)
    return true
end

function Tinta:onTintaPanel()
    tinta_ui.try("opening the quick panel", app.togglePanel)
    return true
end

-- A book has opened: none of Tinta's screens should linger underneath it.
function Tinta:onReaderReady()
    tinta_ui.try("closing Tinta's screens", app.closeAll)
    -- Every plugin of this book exists by now, the sync plugin included.
    tinta_ui.try("hooking progress sync", require("tinta/sync").install, self.ui)
end

--- An entry in KOReader's own menu, so Tinta is reachable from there too.
function Tinta:addToMainMenu(menu_items)
    menu_items.tinta = {
        text = _("Tinta"),
        sorting_hint = "more_tools",
        sub_item_table = {
            {
                text = _("Go Home"),
                callback = function(touchmenu_instance)
                    if touchmenu_instance then touchmenu_instance:closeMenu() end
                    app.showHome()
                end,
            },
            {
                text = _("Tinta settings"),
                callback = function(touchmenu_instance)
                    if touchmenu_instance then touchmenu_instance:closeMenu() end
                    app.showSettings()
                end,
            },
            {
                text = _("Open Home when a book closes"),
                checked_func = function() return store.get("home_auto", true) end,
                callback = function() store.set("home_auto", not store.get("home_auto", true)) end,
            },
        },
    }
end

return Tinta
