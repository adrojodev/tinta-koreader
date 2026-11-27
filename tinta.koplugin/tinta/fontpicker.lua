--[[
The font previewer: every typeface drawn in its own letters, under a card
that shows a passage from the current page set in the one you tap.

Tapping a row only changes the preview. "Use this font" applies it to the
book, which is the slow step (the whole book is laid out again).
]]

local Device = require("device")
local FrameContainer = require("ui/widget/container/framecontainer")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local LineWidget = require("ui/widget/linewidget")
local TextBoxWidget = require("ui/widget/textboxwidget")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local bookopts = require("tinta/bookopts")
local ListScreen = require("tinta/listscreen")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local fontpicker = {}

local FALLBACK_SAMPLE = "The quick brown fox jumps over the lazy dog, and then stops to read "
    .. "for a while. Reading is mostly a matter of rhythm: the eye moves, rests, and moves again."

--- A few lines of text from the page being read.
local function sampleText()
    local reader = require("apps/reader/readerui").instance
    local text
    if reader and reader.rolling then
        local ok, result = pcall(function()
            return reader.document:getTextFromPositions(
                { x = 0, y = 0 },
                { x = Screen:getWidth(), y = Screen:getHeight() },
                true)
        end)
        if ok and result and type(result.text) == "string" then text = result.text end
    end
    if not text or #text < 60 then return FALLBACK_SAMPLE end
    text = text:gsub("%s+", " "):gsub("^ ", "")
    if #text > 420 then
        -- Cut at a space, without splitting a multi-byte character.
        local cut = text:sub(1, 420):match("^(.*) ") or text:sub(1, 420)
        text = cut
    end
    return text
end

local function previewCard(face_name, sample, is_current, on_use)
    local W = Screen:getWidth()
    local inner = W - 2 * S(ui.PAD)
    local text_w = inner - 2 * S(22)
    local face = bookopts.uiFaceFor(face_name, 21) or ui.face("Regular", 21)

    local function passage(height)
        return TextBoxWidget:new{
            text = sample,
            face = face,
            width = text_w,
            line_height = 0.42,
            bgcolor = ui.FILL, -- same as the card it sits on
            height = height,
            height_overflow_show_ellipsis = height ~= nil,
        }
    end
    -- Always four lines tall, so the list below does not move between fonts.
    local probe = passage(nil)
    local four_lines = probe:getLineHeight() * 4
    probe:free()
    local text = passage(four_lines)

    local action
    if is_current then
        action = ui.text("In use", "SemiBold", 14.5, { color = ui.TEXT2 })
    else
        action = ui.tappable(
            ui.box(S(158), S(40), ui.text("Use this font", "SemiBold", 15, { color = ui.WHITE }),
                { background = ui.BLACK, radius = S(20) }),
            on_use)
    end

    local card = FrameContainer:new{
        background = ui.FILL,
        bordersize = 0,
        margin = 0,
        radius = S(16),
        padding = 0,
        padding_left = S(22),
        padding_right = S(22),
        padding_top = S(18),
        padding_bottom = S(12),
        VerticalGroup:new{
            align = "left",
            text,
            VerticalSpan:new{ width = S(14) },
            LineWidget:new{ dimen = Geom:new{ w = text_w, h = math.max(1, S(1)) }, background = ui.LINE },
            ui.spread(text_w, S(52),
                ui.text(face_name, "SemiBold", 15, { max_width = text_w - S(170) }),
                action),
        },
    }
    return VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = S(4) },
        HorizontalGroup:new{ ui.hspan(ui.PAD), card },
        VerticalSpan:new{ width = S(4) },
    }
end

--- Open the previewer. on_use(face_name) is called when a font is chosen.
function fontpicker.show(on_use)
    local app = require("tinta/app")
    local current = bookopts.fontFace()
    local previewing = current
    local sample = sampleText()
    local screen

    local function row(name)
        return {
            label = name,
            label_face = function() return bookopts.uiFaceFor(name, 24) end,
            highlight = name == previewing,
            checked = name == current,
            callback = function(s)
                if previewing == name then return end
                previewing = name
                s:refresh()
            end,
        }
    end

    screen = ListScreen:new{
        title = "Typeface",
        header = function()
            return previewCard(previewing or "", sample, previewing == current, function()
                app.popScreen(screen)
                on_use(previewing)
            end)
        end,
        build = function()
            local items = {}
            local seen = {}
            local recents = {}
            if current then
                table.insert(recents, current)
                seen[current] = true
            end
            for _, name in ipairs(bookopts.recentFontFaces()) do
                if #recents >= 3 then break end
                if not seen[name] then
                    table.insert(recents, name)
                    seen[name] = true
                end
            end
            if #recents > 0 then
                table.insert(items, { group = "Recent" })
                for _, name in ipairs(recents) do table.insert(items, row(name)) end
            end
            local all = {}
            for _, name in ipairs(bookopts.fontFaces()) do table.insert(all, name) end
            table.sort(all, function(a, b) return a:lower() < b:lower() end)
            if #all > 0 then
                table.insert(items, { group = "All fonts" })
                for _, name in ipairs(all) do table.insert(items, row(name)) end
            end
            return items
        end,
    }
    app.pushScreen(screen)
    return screen
end

return fontpicker
