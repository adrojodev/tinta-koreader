--[[
Highlights, the Tinta way.

Two sheets replace KOReader's button grids:

  * after selecting text: what to do with it (highlight, note, copy,
    dictionary, Wikipedia, translate, search...). The list comes from
    KOReader itself, so anything a plugin adds shows up too.

  * after tapping a highlight: change its colour and style right there (no
    dialog inside a dialog), add or edit its note, move its ends, delete it.

Both appear at the bottom of the screen, or at the top when the text they are
about is in the lower half, so they never cover it.

The work is still done by KOReader's own highlight code; these are new faces
for it.
]]

local Device = require("device")
local Geom = require("ui/geometry")
local HorizontalGroup = require("ui/widget/horizontalgroup")
local HorizontalSpan = require("ui/widget/horizontalspan")
local LeftContainer = require("ui/widget/container/leftcontainer")
local TextBoxWidget = require("ui/widget/textboxwidget")
local UIManager = require("ui/uimanager")
local VerticalGroup = require("ui/widget/verticalgroup")
local VerticalSpan = require("ui/widget/verticalspan")
local Widget = require("ui/widget/widget")
local ffiUtil = require("ffi/util")
local util = require("util")
local Sheet = require("tinta/sheet")
local ui = require("tinta/ui")
local Screen = Device.screen

local S = ui.S

local highlights = {}

-- Icons for the actions KOReader offers on selected text, by its own keys.
local ACTION_ICONS = {
    ["01_select"] = "select",
    ["02_highlight"] = "pen",
    ["03_copy"] = "copy",
    ["04_add_note"] = "note",
    ["05_wikipedia"] = "globe",
    ["06_dictionary"] = "book",
    ["07_translate"] = "translate",
    ["12_search"] = "search",
}

local function inner()
    return Screen:getWidth() - 2 * S(ui.PAD)
end

--- A tile with an icon and a label, two to a row.
local function tile(icon, label, callback, opts)
    opts = opts or {}
    local width = math.floor((inner() - S(12)) / 2)
    local color = opts.disabled and ui.TEXT2 or ui.BLACK
    local content = HorizontalGroup:new{ align = "center" }
    if icon then
        table.insert(content, ui.icon(icon, 24))
        table.insert(content, ui.hspan(14))
    end
    table.insert(content, ui.text(label, "Medium", 18, { color = color, max_width = width - S(icon and 76 or 36) }))
    local box = ui.box(width, S(60), LeftContainer:new{
        dimen = Geom:new{ w = width - 2 * S(18), h = S(60) },
        content,
    })
    if opts.disabled or not callback then return box end
    return ui.tappable(box, callback, opts.hold_callback)
end

local function tileGrid(tiles)
    local column = VerticalGroup:new{ align = "left" }
    for i = 1, #tiles, 2 do
        local row = HorizontalGroup:new{ ui.hspan(ui.PAD), tiles[i] }
        if tiles[i + 1] then
            table.insert(row, ui.hspan(12))
            table.insert(row, tiles[i + 1])
        end
        table.insert(column, row)
        if i + 2 <= #tiles then table.insert(column, VerticalSpan:new{ width = S(12) }) end
    end
    return column
end

--- Top of the screen when the text is in the lower half, else the bottom.
local function edgeFor(boxes)
    local lowest
    for _, box in ipairs(boxes or {}) do
        local bottom = (box.y or 0) + (box.h or 0)
        if not lowest or bottom > lowest then lowest = bottom end
    end
    if lowest and lowest > Screen:getHeight() * 0.5 then return "top" end
    return "bottom"
end

local function boxesOfSelection(reader_highlight)
    local selected = reader_highlight.selected_text
    return selected and (selected.sboxes or selected.pboxes) or nil
end

local function boxesOfHighlight(reader_highlight, index)
    local boxes = {}
    local visible = reader_highlight.view and reader_highlight.view.highlight
        and reader_highlight.view.highlight.visible_boxes
    for _, entry in ipairs(visible or {}) do
        if entry.index == index and entry.rect then table.insert(boxes, entry.rect) end
    end
    return boxes
end

-- ---------------------------------------------------------------------------
-- Selected text
-- ---------------------------------------------------------------------------

local function showSelectionSheet(reader_highlight, index)
    local app = require("tinta/app")
    local sheet
    local tiles = {}
    for key, make in ffiUtil.orderedPairs(reader_highlight._highlight_buttons) do
        local button = make(reader_highlight, index)
        if button and (not button.show_in_highlight_dialog_func or button.show_in_highlight_dialog_func()) then
            local disabled = button.enabled == false
            table.insert(tiles, tile(ACTION_ICONS[key], tostring(button.text or ""), function()
                -- KOReader's own callback; it closes this sheet through onClose().
                button.callback()
            end, { disabled = disabled, hold_callback = button.hold_callback }))
        end
    end
    if #tiles == 0 then return false end

    local column = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = S(18) },
        tileGrid(tiles),
        VerticalSpan:new{ width = S(18) },
    }
    sheet = Sheet:new{
        edge = edgeFor(index and boxesOfHighlight(reader_highlight, index) or boxesOfSelection(reader_highlight)),
        flash = true,
        content = column,
        on_close = function()
            app.closeSheet(sheet)
            if reader_highlight.highlight_dialog == sheet then reader_highlight.highlight_dialog = nil end
            if reader_highlight.hold_pos then reader_highlight:clear() end
        end,
    }
    -- KOReader closes "its dialog" when an action is done; let that be this sheet.
    reader_highlight.highlight_dialog = sheet
    app.showSheet(sheet)
    return true
end

-- ---------------------------------------------------------------------------
-- Colour swatches and style chips
-- ---------------------------------------------------------------------------

local Swatch = Widget:extend{ size = 0, color = nil, on = false }

function Swatch:getSize()
    return Geom:new{ w = self.size, h = self.size }
end

function Swatch:paintTo(bb, x, y)
    local d = self.size
    local r = math.floor(d / 2)
    if self.on then
        -- A black ring with a white gap marks the colour in use.
        ui.fillRounded(bb, x, y, d, d, ui.BLACK, r)
        ui.fillRounded(bb, x + S(3), y + S(3), d - 2 * S(3), d - 2 * S(3), ui.WHITE, r)
        ui.fillRounded(bb, x + S(6), y + S(6), d - 2 * S(6), d - 2 * S(6), self.color, r)
    else
        ui.fillRounded(bb, x, y, d, d, self.color, r)
        bb:paintBorder(x, y, d, d, math.max(1, S(1)), ui.EDGE, r)
    end
end

local function swatchRow(reader_highlight, current, on_pick, disabled)
    local colors = reader_highlight.highlight_colors or {}
    local size = S(44)
    local gap = #colors > 1 and math.floor((inner() - #colors * size) / (#colors - 1)) or 0
    gap = math.max(S(6), math.min(gap, S(26)))
    local row = HorizontalGroup:new{ align = "center", ui.hspan(ui.PAD) }
    for i, entry in ipairs(colors) do
        local id = entry[2]
        if i > 1 then table.insert(row, HorizontalSpan:new{ width = gap }) end
        local swatch = Swatch:new{
            size = size,
            color = reader_highlight:getHighlightColor(id),
            on = id == current,
        }
        if disabled then
            table.insert(row, swatch)
        else
            table.insert(row, ui.tappable(swatch, function() on_pick(id) end))
        end
    end
    return row
end

local STYLES = {
    { "Lighten", "lighten" },
    { "Underline", "underscore" },
    { "Strike out", "strikeout" },
    { "Invert", "invert" },
}

local function styleRow(current, on_pick)
    local gap = S(10)
    local chip_w = math.floor((inner() - (#STYLES - 1) * gap) / #STYLES)
    local row = HorizontalGroup:new{ ui.hspan(ui.PAD) }
    for i, style in ipairs(STYLES) do
        local on = style[2] == current
        if i > 1 then table.insert(row, ui.hspan(10)) end
        local chip = ui.box(chip_w, S(46),
            ui.text(style[1], "SemiBold", 15, { color = on and ui.WHITE or ui.BLACK }),
            { background = on and ui.BLACK or ui.FILL, radius = S(14) })
        table.insert(row, ui.tappable(chip, function() on_pick(style[2]) end))
    end
    return row
end

local function label(text)
    return HorizontalGroup:new{
        ui.hspan(ui.PAD),
        ui.text(text:upper(), "Bold", 12.5, { color = ui.TEXT2 }),
    }
end

-- KOReader applies a colour or a style inside a function that first asks
-- "which one?" with a dialog. Answer that question for it, so the change
-- goes through exactly the same code as before.
local function applyColor(reader_highlight, index, color)
    reader_highlight.showHighlightColorDialog = function(_, apply) apply(color) end
    local ok, err = pcall(reader_highlight.editHighlightColor, reader_highlight, index)
    reader_highlight.showHighlightColorDialog = nil
    if not ok then error(err, 0) end
end

local function applyStyle(reader_highlight, index, style)
    reader_highlight.showHighlightStyleDialog = function(_, apply) apply(style) end
    local ok, err = pcall(reader_highlight.editHighlightStyle, reader_highlight, index)
    reader_highlight.showHighlightStyleDialog = nil
    if not ok then error(err, 0) end
end

-- ---------------------------------------------------------------------------
-- An existing highlight
-- ---------------------------------------------------------------------------

local function showEditSheet(reader_highlight, index)
    local app = require("tinta/app")
    local annotations = reader_highlight.ui.annotation.annotations
    if not annotations[index] then return false end
    local sheet

    local function close()
        app.closeSheet(sheet)
    end

    local function build()
        local item = annotations[index]
        local width = inner()
        local column = VerticalGroup:new{ align = "left", VerticalSpan:new{ width = S(18) } }

        -- What is highlighted, and where.
        local quote = tostring(item.text or ""):gsub("%s+", " ")
        if #quote > 0 then
            local text = TextBoxWidget:new{
                text = "“" .. quote .. "”",
                face = ui.face("Medium", 16),
                width = width,
                line_height = 0.3,
            }
            local two_lines = text:getLineHeight() * 2
            if text:getSize().h > two_lines then
                text:free()
                text = TextBoxWidget:new{
                    text = "“" .. quote .. "”",
                    face = ui.face("Medium", 16),
                    width = width,
                    line_height = 0.3,
                    height = two_lines,
                    height_overflow_show_ellipsis = true,
                }
            end
            table.insert(column, HorizontalGroup:new{ ui.hspan(ui.PAD), text })
            table.insert(column, VerticalSpan:new{ width = S(4) })
        end
        local where = {}
        if item.pageno then table.insert(where, "Page " .. tostring(item.pageno)) end
        if item.chapter and item.chapter ~= "" then table.insert(where, tostring(item.chapter)) end
        if #where > 0 then
            table.insert(column, HorizontalGroup:new{
                ui.hspan(ui.PAD),
                ui.text(table.concat(where, " · "), "Medium", 13.5, { color = ui.TEXT2, max_width = width }),
            })
        end

        local function change(fn)
            return function(value)
                ui.try("changing a highlight", fn, reader_highlight, index, value)
                sheet:setContent(build())
                UIManager:setDirty("all", "ui")
            end
        end

        table.insert(column, VerticalSpan:new{ width = S(18) })
        table.insert(column, label("Colour"))
        table.insert(column, VerticalSpan:new{ width = S(10) })
        table.insert(column, swatchRow(reader_highlight, item.color or "yellow", change(applyColor), item.drawer == "invert"))

        table.insert(column, VerticalSpan:new{ width = S(18) })
        table.insert(column, label("Style"))
        table.insert(column, VerticalSpan:new{ width = S(10) })
        table.insert(column, styleRow(item.drawer or "lighten", change(applyStyle)))

        table.insert(column, VerticalSpan:new{ width = S(18) })
        local has_note = item.note and item.note ~= ""
        table.insert(column, tileGrid({
            tile("note", has_note and "Edit note" or "Add a note", function()
                close()
                reader_highlight:editNote(index)
            end),
            tile("trash", "Delete", function()
                close()
                reader_highlight:deleteHighlight(index)
            end),
            tile("copy", "More with this text", function()
                close()
                reader_highlight.selected_text = util.tableDeepCopy(item)
                reader_highlight:onShowHighlightMenu(index)
            end),
            tile("list", "Details", function()
                close()
                reader_highlight.ui.bookmark:showBookmarkDetails(index)
            end),
        }))

        -- Move where the highlight starts and ends, a word at a time.
        if not item.text_edited then
            local function step(icon, side, direction)
                return ui.tappable(ui.box(S(44), S(44), ui.icon(icon, 20), { radius = S(22) }), function()
                    ui.try("moving a highlight", reader_highlight.updateHighlight, reader_highlight,
                        index, side, direction, false)
                    sheet:setContent(build())
                    UIManager:setDirty("all", "ui")
                end)
            end
            local half = math.floor(width / 2)
            local function group(name, side)
                return LeftContainer:new{
                    dimen = Geom:new{ w = half, h = S(48) },
                    HorizontalGroup:new{
                        align = "center",
                        ui.text(name, "Medium", 16),
                        ui.hspan(14),
                        step("left", side, -1),
                        ui.hspan(10),
                        step("right", side, 1),
                    },
                }
            end
            table.insert(column, VerticalSpan:new{ width = S(16) })
            table.insert(column, HorizontalGroup:new{
                ui.hspan(ui.PAD), group("Start", 0), group("End", 1),
            })
        end
        table.insert(column, VerticalSpan:new{ width = S(18) })
        return column
    end

    sheet = Sheet:new{
        edge = edgeFor(boxesOfHighlight(reader_highlight, index)),
        flash = true,
        content = build(),
        on_close = close,
    }
    app.showSheet(sheet)
    return true
end

-- ---------------------------------------------------------------------------
-- Colour and style, when KOReader asks from elsewhere (e.g. its default settings)
-- ---------------------------------------------------------------------------

local function showColorSheet(reader_highlight, callback, current)
    local app = require("tinta/app")
    local sheet
    local column = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = S(20) },
        HorizontalGroup:new{ ui.hspan(ui.PAD), ui.text("Highlight colour", "Bold", 21) },
        VerticalSpan:new{ width = S(16) },
        swatchRow(reader_highlight, current, function(color)
            app.closeSheet(sheet)
            if color ~= current then callback(color) end
        end),
        VerticalSpan:new{ width = S(24) },
    }
    sheet = Sheet:new{ edge = "bottom", content = column, on_close = function() app.closeSheet(sheet) end }
    app.showSheet(sheet)
end

local function showStyleSheet(_, callback, current)
    local app = require("tinta/app")
    local sheet
    local column = VerticalGroup:new{
        align = "left",
        VerticalSpan:new{ width = S(20) },
        HorizontalGroup:new{ ui.hspan(ui.PAD), ui.text("Highlight style", "Bold", 21) },
        VerticalSpan:new{ width = S(16) },
        styleRow(current, function(style)
            app.closeSheet(sheet)
            if style ~= current then callback(style) end
        end),
        VerticalSpan:new{ width = S(24) },
    }
    sheet = Sheet:new{ edge = "bottom", content = column, on_close = function() app.closeSheet(sheet) end }
    app.showSheet(sheet)
end

--- Put Tinta's sheets in place of KOReader's highlight dialogs.
function highlights.install()
    local ReaderHighlight = require("apps/reader/modules/readerhighlight")

    local original_menu = ReaderHighlight.onShowHighlightMenu
    function ReaderHighlight:onShowHighlightMenu(index)
        if not self.selected_text then return end
        local ok, shown = ui.try("showing the highlight menu", showSelectionSheet, self, index)
        if ok and shown then return end
        return original_menu(self, index)
    end

    local original_dialog = ReaderHighlight.showHighlightDialog
    function ReaderHighlight:showHighlightDialog(index)
        local ok, shown = ui.try("showing a highlight", showEditSheet, self, index)
        if ok and shown then return end
        return original_dialog(self, index)
    end

    local original_color = ReaderHighlight.showHighlightColorDialog
    function ReaderHighlight:showHighlightColorDialog(callback, current)
        local ok = ui.try("showing highlight colours", showColorSheet, self, callback, current)
        if not ok then return original_color(self, callback, current) end
    end

    local original_style = ReaderHighlight.showHighlightStyleDialog
    function ReaderHighlight:showHighlightStyleDialog(callback, current)
        local ok = ui.try("showing highlight styles", showStyleSheet, self, callback, current)
        if not ok then return original_style(self, callback, current) end
    end
end

return highlights
