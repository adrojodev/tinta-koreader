--[[
Reading and changing the text and layout options of the open book.

Tinta does not keep its own copy of these. It reads KOReader's option list
(the same one behind KOReader's bottom menu), changes values through the same
events, and stores them in the same place, so the two menus always agree.
]]

local Event = require("ui/event")
local util = require("util")

local bookopts = {}

local function reader()
    return require("apps/reader/readerui").instance
end

--- True when the open book re-flows text (EPUB and friends, not PDF).
function bookopts.isReflowable()
    local ui = reader()
    return ui ~= nil and ui.rolling ~= nil
end

local option_index

--- KOReader's definition of one option, by name ("font_size", "line_spacing"...).
function bookopts.definition(name)
    if not option_index then
        option_index = {}
        local ok, CreOptions = pcall(require, "ui/data/creoptions")
        if ok then
            for _, group in ipairs(CreOptions) do
                for _, option in ipairs(group.options or {}) do
                    if option.name then option_index[option.name] = option end
                end
            end
        end
    end
    return option_index[name]
end

local function same(a, b)
    if type(a) == "table" and type(b) == "table" then
        if #a ~= #b then return false end
        for i = 1, #a do
            if a[i] ~= b[i] then return false end
        end
        return true
    end
    return a == b
end

--- Current value of an option for this book.
function bookopts.get(name)
    local ui = reader()
    if not ui or not ui.document or not ui.document.configurable then return nil end
    local value = ui.document.configurable[name]
    if value == nil then
        local option = bookopts.definition(name)
        value = option and option.default_value
    end
    return value
end

--- Change an option and let KOReader apply it to the page.
-- `event_arg` is what KOReader's event expects when it differs from the value.
function bookopts.set(name, value, event_arg)
    local ui = reader()
    local option = bookopts.definition(name)
    if not ui or not option then return false end
    ui:handleEvent(Event:new("ConfigChange", name, value))
    if option.event then
        local arg = event_arg
        if arg == nil then
            arg = value
            -- Choices may map to a different event argument (0/1 -> "page"/"scroll").
            if option.values and option.args then
                for i, candidate in ipairs(option.values) do
                    if same(candidate, value) then
                        arg = option.args[i]
                        break
                    end
                end
            end
        end
        ui:handleEvent(Event:new(option.event, arg))
    end
    return true
end

--- The choices KOReader offers for an option: { { text = , value = }, ... }.
function bookopts.choices(name)
    local option = bookopts.definition(name)
    local list = {}
    if not option or not option.values then return list end
    for i, value in ipairs(option.values) do
        local text = option.toggle and option.toggle[i]
        if not text and option.labels then text = tostring(option.labels[i]) end
        if not text then
            text = type(value) == "table" and table.concat(value, " / ") or tostring(value)
        end
        table.insert(list, { text = util.trim(tostring(text)), value = value })
    end
    return list
end

--- Text of the current choice ("good", "page"...), or the plain value.
function bookopts.label(name)
    local value = bookopts.get(name)
    for _, choice in ipairs(bookopts.choices(name)) do
        if same(choice.value, value) then return choice.text end
    end
    if type(value) == "table" then return table.concat(value, " / ") end
    if value == nil then return "" end
    return tostring(value)
end

--- KOReader's own name for the option ("Font Kerning").
function bookopts.title(name)
    local option = bookopts.definition(name)
    return option and (option.name_text or option.alt_name_text) or name
end

bookopts.same = same

-- ---------------------------------------------------------------------------
-- Fonts
-- ---------------------------------------------------------------------------

--- Name of the typeface the book is set in.
function bookopts.fontFace()
    local ui = reader()
    if ui and ui.font and ui.font.font_face then return ui.font.font_face end
    return nil
end

function bookopts.setFontFace(face)
    local ui = reader()
    if not ui then return false end
    ui:handleEvent(Event:new("SetFont", face))
    return true
end

--- Every typeface KOReader can use, as a list of names.
function bookopts.fontFaces()
    local ok, cre = pcall(function() return require("document/credocument"):engineInit() end)
    if not ok or not cre then return {} end
    local ok2, faces = pcall(cre.getFontFaces)
    if not ok2 or type(faces) ~= "table" then return {} end
    return faces
end

--- Typefaces picked recently, newest first (KOReader keeps this list).
function bookopts.recentFontFaces()
    local ui = reader()
    local list = ui and ui.font and ui.font.fonts_recently_selected
    if type(list) ~= "table" then
        list = G_reader_settings:readSetting("cre_fonts_recently_selected")
    end
    if type(list) ~= "table" then return {} end
    return list
end

--- A UI font face that draws text in the given book typeface, or nil.
function bookopts.uiFaceFor(face_name, px)
    local Device = require("device")
    local Font = require("ui/font")
    local tinta_ui = require("tinta/ui")
    local ok, result = pcall(function()
        local cre = require("document/credocument"):engineInit()
        local filename, index = cre.getFontFaceFilenameAndFaceIndex(face_name)
        if not filename then
            filename, index = cre.getFontFaceFilenameAndFaceIndex(face_name, nil, true)
        end
        if not filename then return nil end
        local scale = Device.screen:scaleBySize(1000) / 1000
        return Font:getFace(filename, (tinta_ui.S(px) - 0.4) / scale, index)
    end)
    if ok then return result end
    return nil
end

--- Save the current typeface and text options as the defaults for new books.
function bookopts.saveAsDefault(names)
    local ui = reader()
    if not ui then return false end
    local face = bookopts.fontFace()
    if face then G_reader_settings:saveSetting("cre_font", face) end
    for _, name in ipairs(names) do
        local value = bookopts.get(name)
        if value ~= nil then
            G_reader_settings:saveSetting("copt_" .. name, value)
        end
    end
    return true
end

return bookopts
