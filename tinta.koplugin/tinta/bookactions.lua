--[[ What a long press on a book offers, in Library and in Files. ]]

local lfs = require("libs/libkoreader-lfs")
local data = require("tinta/data")
local ui = require("tinta/ui")

local bookactions = {}

--- Mark a book as finished ("complete") or as being read ("reading").
local function setStatus(file, status)
    local DocSettings = require("docsettings")
    local settings = DocSettings:open(file)
    local summary = settings:readSetting("summary") or {}
    summary.status = status
    summary.modified = os.date("%Y-%m-%d", os.time())
    settings:saveSetting("summary", summary)
    settings:flush()
    local ok, BookList = pcall(require, "ui/widget/booklist")
    if ok and BookList.setBookInfoCacheProperty then
        pcall(BookList.setBookInfoCacheProperty, file, "status", status)
    end
end

--- Show the sheet for `file`. `on_change` runs after anything that alters the list.
function bookactions.show(file, on_change)
    local app = require("tinta/app")
    local Picker = require("tinta/sheet").Picker
    local book = data.book(file)
    local finished = book.status == "complete"
    local browser = require("apps/filemanager/filemanager").instance

    local options = { { text = "Open", value = "open" } }
    if browser and browser.bookinfo then
        table.insert(options, { text = "About this book", value = "info" })
    end
    table.insert(options, {
        text = finished and "Mark as still reading" or "Mark as finished",
        value = "status",
    })
    if browser then
        table.insert(options, { text = "Delete", value = "delete" })
    end

    Picker.show{
        title = book.title,
        subtitle = book.authors,
        plain = true,
        options = options,
        on_pick = function(choice)
            if choice == "open" then
                app.openBook(file)
            elseif choice == "info" then
                ui.try("showing book information", browser.bookinfo.show, browser.bookinfo, file)
            elseif choice == "status" then
                ui.try("changing the book's status", setStatus, file, finished and "reading" or "complete")
                data.forgetLibrary()
                if on_change then on_change() end
            elseif choice == "delete" then
                ui.try("deleting a book", browser.showDeleteFileDialog, browser, file, function()
                    data.forgetLibrary()
                    if on_change then on_change() end
                end)
            end
        end,
    }
end

--- For files that are not books: only Delete.
function bookactions.showForFile(file, on_change)
    local Picker = require("tinta/sheet").Picker
    local browser = require("apps/filemanager/filemanager").instance
    if not browser then return end
    Picker.show{
        title = file:match("([^/]+)$") or file,
        plain = true,
        options = { { text = "Delete", value = "delete" } },
        on_pick = function()
            ui.try("deleting a file", browser.showDeleteFileDialog, browser, file, function()
                data.forgetLibrary()
                if on_change then on_change() end
            end)
        end,
    }
end

bookactions.exists = function(path)
    return lfs.attributes(path, "mode") ~= nil
end

return bookactions
