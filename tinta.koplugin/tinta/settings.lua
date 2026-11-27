--[[
Tinta's settings page: the power button, reading, Home and messages.
KOReader's own menu stays one row away for everything else.
]]

local CenterContainer = require("ui/widget/container/centercontainer")
local Device = require("device")
local Dispatcher = require("dispatcher")
local UIManager = require("ui/uimanager")
local actions = require("tinta/actions")
local app = require("tinta/app")
local ListScreen = require("tinta/listscreen")
local Picker = require("tinta/sheet").Picker
local power = require("tinta/power")
local store = require("tinta/store")
local Screen = Device.screen

local settings = {}

-- The three things the power button can tell apart.
local POWER_SLOTS = {
    { key = "power_press", label = "Tap",
      subtitle = "What one short press does." },
    { key = "power_double", label = "Double tap",
      subtitle = "Two quick presses. While this is set, a single tap waits a moment to see whether a second one follows." },
    { key = "power_hold", label = "Hold",
      subtitle = "Press for about a second, then let go. Holding for two seconds still turns the device off." },
}

-- The short list offered for each. `run` is a KOReader action table.
local POWER_CHOICES = {
    { text = "Sleep", id = "sleep" },
    { text = "Nothing", id = "nothing" },
    { text = "Open the quick panel", id = "panel", run = { tinta_panel = true } },
    { text = "Go Home", id = "home", run = { tinta_home = true } },
    { text = "Open the book menu", id = "bookmenu", run = { tinta_book_menu = true } },
    { text = "Turn the light on or off", id = "light", run = { toggle_frontlight = true } },
    { text = "Dark mode", id = "dark", run = { night_mode = true } },
    { text = "Next page", id = "next", run = { page_jmp = 1 } },
    { text = "Refresh the screen", id = "refresh", run = { full_refresh = true } },
    { text = "Bookmark this page", id = "bookmark", run = { toggle_bookmark = true } },
}

local function sameActions(a, b)
    if type(a) ~= "table" or type(b) ~= "table" then return false end
    for k, v in pairs(a) do
        if k ~= "settings" and b[k] ~= v then return false end
    end
    for k, v in pairs(b) do
        if k ~= "settings" and a[k] ~= v then return false end
    end
    return true
end

--- Which choice a slot is set to: an id from the list, or "custom".
local function currentChoice(key)
    local value = power.choice(key)
    if type(value) == "string" then return value end
    for _, choice in ipairs(POWER_CHOICES) do
        if choice.run and sameActions(choice.run, value) then return choice.id end
    end
    return "custom"
end

function settings.powerText(key)
    local id = currentChoice(key)
    if id == "custom" then
        return actions.title(store.get(key)) or "Custom"
    end
    for _, choice in ipairs(POWER_CHOICES) do
        if choice.id == id then return choice.text end
    end
end

--- KOReader's full action list, as a checklist: tick one or several.
local function showAllActions(key, on_done)
    local TouchMenu = require("ui/widget/touchmenu")
    local raw = store.table()
    if type(raw[key]) ~= "table" then raw[key] = {} end
    local items = {}
    Dispatcher:addSubMenu({}, items, raw, key)
    items.icon = "appbar.settings"

    local container = CenterContainer:new{
        covers_header = true,
        ignore = "height",
        dimen = Screen:getSize(),
    }
    local menu = TouchMenu:new{
        width = Screen:getWidth(),
        tab_item_table = { items },
        show_parent = container,
    }
    menu.close_callback = function()
        UIManager:close(container)
        if not power.hasActions(raw[key]) then raw[key] = nil end
        store.flush()
        on_done()
    end
    container[1] = menu
    UIManager:show(container)
end

local function pickPower(slot, screen)
    local options = {}
    local selected = currentChoice(slot.key)
    if selected == "custom" then
        table.insert(options, {
            text = "Custom: " .. (actions.title(store.get(slot.key)) or ""),
            value = "custom",
        })
    end
    for _, choice in ipairs(POWER_CHOICES) do
        table.insert(options, { text = choice.text, value = choice.id })
    end
    Picker.show{
        title = "Power button · " .. slot.label:lower(),
        subtitle = slot.subtitle,
        options = options,
        selected = selected,
        on_pick = function(id)
            if id == "sleep" or id == "nothing" then
                -- Store nothing when it is simply the default for this press.
                store.set(slot.key, id ~= power.DEFAULTS[slot.key] and id or nil)
            elseif id ~= "custom" then
                for _, choice in ipairs(POWER_CHOICES) do
                    if choice.id == id then store.set(slot.key, choice.run) end
                end
            end
            screen:refresh()
        end,
        more = {
            text = "More actions",
            value_text = "All KOReader actions",
            callback = function()
                showAllActions(slot.key, function() screen:refresh() end)
            end,
        },
    }
end

-- ---------------------------------------------------------------------------
-- Sleep screen: what the device shows while it sleeps. These are KOReader's
-- own settings; Tinta only gives them a plainer front.
-- ---------------------------------------------------------------------------
local SLEEP_CHOICES = {
    { text = "The cover of the book I'm reading", value = "cover" },
    { text = "An image I choose", value = "document_cover" },
    { text = "A random image from a folder", value = "random_image" },
    { text = "My reading progress", value = "readingprogress" },
    { text = "The book's status page", value = "bookstatus" },
    { text = "Leave the page as it is", value = "disable" },
}
local IMAGE_TYPES = { jpg = true, jpeg = true, png = true, bmp = true, gif = true, webp = true, svg = true }

local function fileName(path)
    return path and path:match("([^/]+)$") or nil
end

local function sleepType()
    return G_reader_settings:readSetting("screensaver_type") or "disable"
end

function settings.sleepText()
    local current = sleepType()
    if current == "document_cover" then
        local name = fileName(G_reader_settings:readSetting("screensaver_document_cover"))
        return name and ("Image: " .. name) or "An image I choose"
    elseif current == "random_image" then
        local name = fileName(G_reader_settings:readSetting("screensaver_dir"))
        return name and ("Random from " .. name) or "A random image"
    end
    for _, choice in ipairs(SLEEP_CHOICES) do
        if choice.value == current then return choice.text end
    end
    return current
end

--- Where to start looking for wallpapers: the current one's folder, or a "sleep" folder.
local function sleepStartFolder()
    local lfs = require("libs/libkoreader-lfs")
    local data = require("tinta/data")
    local image = G_reader_settings:readSetting("screensaver_document_cover")
    local folder = image and image:match("^(.*)/[^/]+$")
    if folder and lfs.attributes(folder, "mode") == "directory" then return folder end
    local dir = G_reader_settings:readSetting("screensaver_dir")
    if dir and lfs.attributes(dir, "mode") == "directory" then return dir end
    local guess = data.filesDir() .. "/sleep"
    if lfs.attributes(guess, "mode") == "directory" then return guess end
    return nil
end

local function chooseSleepImage(screen)
    app.pushScreen(require("tinta/files").new(sleepStartFolder(), {
        title = "Choose an image",
        extensions = IMAGE_TYPES,
        on_pick = function(path)
            G_reader_settings:saveSetting("screensaver_type", "document_cover")
            G_reader_settings:saveSetting("screensaver_document_cover", path)
            require("tinta/toast").show("Sleep screen image: " .. (fileName(path) or ""), 3)
            screen:refresh()
        end,
    }))
end

local function chooseSleepFolder(screen)
    app.pushScreen(require("tinta/files").new(sleepStartFolder(), {
        title = "Choose a folder",
        folder = true,
        on_pick = function(path)
            G_reader_settings:saveSetting("screensaver_type", "random_image")
            G_reader_settings:saveSetting("screensaver_dir", path)
            require("tinta/toast").show("Sleep screen: a random image from " .. (fileName(path) or ""), 3)
            screen:refresh()
        end,
    }))
end

local function pickSleep(screen)
    Picker.show{
        title = "Sleep screen",
        subtitle = "What the screen shows while the device sleeps.",
        options = SLEEP_CHOICES,
        selected = sleepType(),
        on_pick = function(value)
            if value == "document_cover" then
                chooseSleepImage(screen)
            elseif value == "random_image" then
                chooseSleepFolder(screen)
            else
                G_reader_settings:saveSetting("screensaver_type", value)
                screen:refresh()
            end
        end,
    }
end

function settings.new()
    return ListScreen:new{
        title = "Settings",
        build = function()
            local items = {}
            local function add(item) table.insert(items, item) end

            add{ group = "Power button" }
            for _, slot in ipairs(POWER_SLOTS) do
                add{
                    label = slot.label,
                    value = settings.powerText(slot.key),
                    callback = function(screen) pickPower(slot, screen) end,
                }
            end

            add{ group = "Sleep screen" }
            add{
                label = "Show",
                value = settings.sleepText(),
                callback = pickSleep,
            }
            if sleepType() == "document_cover" then
                add{ label = "Change the image", callback = chooseSleepImage }
            elseif sleepType() == "random_image" then
                add{ label = "Change the folder", callback = chooseSleepFolder }
            end

            if Device:hasKeys() then
                add{ group = "Page buttons" }
                add{
                    label = "Swap the two page buttons",
                    switch = G_reader_settings:isTrue("input_invert_page_turn_keys"),
                    callback = function(screen)
                        actions.run({ swap_page_turn_buttons = true })
                        screen:refresh()
                    end,
                }
            end

            add{ group = "Reading" }
            add{
                label = "Tap the middle of a page for the menu",
                switch = store.get("tap_menu", true),
                callback = function(screen)
                    store.set("tap_menu", not store.get("tap_menu", true))
                    screen:refresh()
                end,
            }

            add{ group = "Home" }
            add{
                label = "Open Home when a book closes",
                switch = store.get("home_auto", true),
                callback = function(screen)
                    store.set("home_auto", not store.get("home_auto", true))
                    screen:refresh()
                end,
            }

            add{ group = "Messages" }
            add{
                label = "Show messages as a toast at the top",
                switch = store.get("toasts", true),
                callback = function(screen)
                    store.set("toasts", not store.get("toasts", true))
                    screen:refresh()
                end,
            }

            add{ group = "Look" }
            add{
                label = "Tinta's look for KOReader's screens",
                switch = store.get("skin", true),
                callback = function(screen)
                    store.set("skin", not store.get("skin", true))
                    require("tinta/toast").show("This takes effect the next time KOReader starts.", 3)
                    screen:refresh()
                end,
            }

            add{ group = "KOReader" }
            add{
                label = "Corner swipes open KOReader's menus",
                switch = store.get("corner_menus", true),
                callback = function(screen)
                    store.set("corner_menus", not store.get("corner_menus", true))
                    screen:refresh()
                end,
            }
            add{
                label = "KOReader menu",
                value = "Everything else",
                callback = function() app.showClassicMenu() end,
            }
            add{
                label = "KOReader file browser",
                callback = function() app.showKOReaderBrowser() end,
            }
            add{ label = "Tinta", value = "Version " .. require("tinta/version") }
            return items
        end,
    }
end

return settings
