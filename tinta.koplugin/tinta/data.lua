--[[ Everything the Home screen needs to know about books and the device. ]]

local DataStorage = require("datastorage")
local Device = require("device")
local DocumentRegistry = require("document/documentregistry")
local lfs = require("libs/libkoreader-lfs")
local logger = require("logger")
local util = require("util")
local store = require("tinta/store")

local data = {}

-- The cover cache belongs to the Cover Browser plugin. It may be switched off.
local function coverCache()
    local ok, manager = pcall(require, "bookinfomanager")
    if ok and type(manager) == "table" then return manager end
    return nil
end

local function exists(file)
    return file and lfs.attributes(file, "mode") == "file"
end

--- Title, author, progress and page counts for one book file.
function data.book(file)
    local book = { file = file }
    local _, filename = util.splitFilePathName(file)
    book.title = (util.splitFileNameSuffix(filename))

    local manager = coverCache()
    if manager then
        local ok, info = pcall(manager.getBookInfo, manager, file, false)
        if ok and info then
            if info.title and info.title ~= "" then book.title = info.title end
            if info.authors and info.authors ~= "" then
                book.authors = info.authors:gsub("\n", ", ")
            end
        end
    end

    local ok, BookList = pcall(require, "ui/widget/booklist")
    if ok then
        local ok2, info = pcall(BookList.getBookInfo, file)
        if ok2 and info and info.been_opened then
            book.opened = true
            book.status = info.status
            book.percent = info.percent_finished
            book.pages = info.pages
        end
    end
    if book.status == "complete" then book.percent = 1 end
    return book
end

--- The book that was read last, or nil.
function data.currentBook()
    local file = G_reader_settings:readSetting("lastfile")
    if not exists(file) then
        -- Fall back to the newest history entry that still exists.
        local history = require("readhistory").hist or {}
        file = nil
        for _, item in ipairs(history) do
            if exists(item.file) then
                file = item.file
                break
            end
        end
    end
    if not file then return nil end
    return data.book(file)
end

--- Up to `count` recently read books, newest first, leaving out `skip_file`.
function data.recentBooks(count, skip_file)
    local books = {}
    local history = require("readhistory").hist or {}
    for _, item in ipairs(history) do
        if #books >= count then break end
        if item.file ~= skip_file and exists(item.file) then
            table.insert(books, data.book(item.file))
        end
    end
    return books
end

--[[
Covers.

data.cover(file, w, h) returns a cover image (a Blitbuffer the caller owns
and must free) or nil. When the cache has no cover of that size yet, the file is
added to a queue; data.fetchMissingCovers(done) then extracts them in the
background and calls `done` once they are ready.
]]
local wanted = {}
local asked = {} -- files already sent for extraction during this run

function data.cover(file, max_w, max_h)
    local manager = coverCache()
    if not manager or not exists(file) then return nil end
    local specs = { max_cover_w = max_w, max_cover_h = max_h }
    local ok, info = pcall(manager.getBookInfo, manager, file, true)
    if not ok then return nil end
    if info and info.ignore_cover then
        return nil
    end
    local stale = not info or info.cover_fetched ~= "Y"
    if not stale and info.has_cover then
        local ok2, invalid = pcall(manager.isCachedCoverInvalid, info, specs)
        stale = ok2 and invalid
    end
    if stale then
        local tried = info and info.in_progress or 0
        if tried < 3 and not asked[file] and DocumentRegistry:hasProvider(file) then
            asked[file] = true
            table.insert(wanted, { filepath = file, cover_specs = specs })
        end
    end
    if info and info.has_cover and info.cover_bb then
        return info.cover_bb
    end
    return nil
end

function data.fetchMissingCovers(done)
    local manager = coverCache()
    if not manager or #wanted == 0 then
        wanted = {}
        return false
    end
    local files = wanted
    wanted = {}
    local ok, err = pcall(manager.extractInBackground, manager, files)
    if not ok then
        logger.warn("Tinta: cover extraction failed:", err)
        return false
    end
    local UIManager = require("ui/uimanager")
    local checks = 0
    local function poll()
        checks = checks + 1
        if manager:isExtractingInBackground() and checks < 120 then
            UIManager:scheduleIn(0.5, poll)
        else
            done()
        end
    end
    UIManager:scheduleIn(0.5, poll)
    return true
end

--- Folder that "Library" opens.
function data.libraryDir()
    local dir = store.get("library_dir") or G_reader_settings:readSetting("home_dir")
    if dir and lfs.attributes(dir, "mode") == "directory" then return dir end
    local last = G_reader_settings:readSetting("lastfile")
    if last then
        local folder = util.splitFilePathName(last)
        folder = folder:gsub("/$", "")
        if lfs.attributes(folder, "mode") == "directory" then return folder end
    end
    return Device.home_dir or lfs.currentdir()
end

--- Top folder that "Files" opens.
function data.filesDir()
    local dir = Device.home_dir
    if dir and lfs.attributes(dir, "mode") == "directory" then return dir end
    return data.libraryDir()
end

local book_count = { dir = nil, count = nil, at = 0 }

--- Number of books under the library folder (cached for a minute).
function data.bookCount()
    local dir = data.libraryDir()
    local now = os.time()
    if book_count.dir == dir and now - book_count.at < 60 then
        return book_count.count
    end
    local count = 0
    local ok = pcall(util.findFiles, dir, function(path)
        if DocumentRegistry:hasProvider(path) then count = count + 1 end
    end, true, 5000)
    book_count = { dir = dir, count = ok and count or nil, at = now }
    return book_count.count
end

-- ---------------------------------------------------------------------------
-- The library: every book under the library folder.
-- ---------------------------------------------------------------------------
local library = {}

--- Forget what was scanned (after a book was read, deleted or re-marked).
function data.forgetLibrary()
    library = {}
    book_count = { dir = nil, count = nil, at = 0 }
end

--- Every book in the library folder, with title, author and progress.
function data.libraryBooks()
    local dir = data.libraryDir()
    if library.dir == dir and library.books and os.time() - library.at < 120 then
        return library.books
    end
    local files = {}
    pcall(util.findFiles, dir, function(path)
        if not path:find("/%.") and DocumentRegistry:hasProvider(path) then
            table.insert(files, path)
        end
    end, true, 5000)
    local read_at = {}
    for _, item in ipairs(require("readhistory").hist or {}) do
        read_at[item.file] = item.time
    end
    local books = {}
    for _, file in ipairs(files) do
        local book = data.book(file)
        book.read_at = read_at[file]
        book.added_at = lfs.attributes(file, "modification") or 0
        table.insert(books, book)
    end
    library = { dir = dir, books = books, at = os.time() }
    return books
end

--- A sorted copy of `books`: "recent", "title" or "author".
function data.sortBooks(books, order)
    local sorted = {}
    for i, book in ipairs(books) do sorted[i] = book end
    local function title(book) return (book.title or ""):lower() end
    if order == "title" then
        table.sort(sorted, function(a, b) return title(a) < title(b) end)
    elseif order == "author" then
        table.sort(sorted, function(a, b)
            local x, y = (a.authors or "\255"):lower(), (b.authors or "\255"):lower()
            if x ~= y then return x < y end
            return title(a) < title(b)
        end)
    else
        -- Books being read first, most recent first; then the rest, newest file first.
        table.sort(sorted, function(a, b)
            if a.read_at and b.read_at then return a.read_at > b.read_at end
            if a.read_at or b.read_at then return a.read_at ~= nil end
            if a.added_at ~= b.added_at then return a.added_at > b.added_at end
            return title(a) < title(b)
        end)
    end
    return sorted
end

--- What is in a folder: sub-folders first, then the books KOReader can open
-- (or, with `accept`, the files that function says yes to).
function data.folder(path, accept)
    local folders, files = {}, {}
    local ok = pcall(function()
        for name in lfs.dir(path) do
            if name:sub(1, 1) ~= "." and not name:match("%.sdr$") then
                local full = path .. "/" .. name
                local attr = lfs.attributes(full)
                if attr and attr.mode == "directory" then
                    table.insert(folders, { name = name, path = full, is_dir = true })
                elseif attr and attr.mode == "file"
                    and ((accept and accept(name)) or (not accept and DocumentRegistry:hasProvider(full))) then
                    table.insert(files, { name = name, path = full, size = attr.size })
                end
            end
        end
    end)
    if not ok then return {} end
    local function by_name(a, b) return a.name:lower() < b.name:lower() end
    table.sort(folders, by_name)
    table.sort(files, by_name)
    for _, file in ipairs(files) do table.insert(folders, file) end
    return folders
end

--- Free space on the device as text ("27 GB free"), or nil.
function data.freeSpace()
    local ok, usage = pcall(util.diskUsage, data.filesDir())
    if not ok or not usage or not usage.available then return nil end
    local gb = usage.available / 1024 / 1024 / 1024
    if gb >= 10 then
        return string.format("%d GB free", math.floor(gb + 0.5))
    elseif gb >= 1 then
        return string.format("%.1f GB free", gb)
    end
    return string.format("%d MB free", math.floor(usage.available / 1024 / 1024 + 0.5))
end

--- Seconds read today according to the Statistics plugin, or nil.
function data.secondsReadToday()
    local path = DataStorage:getSettingsDir() .. "/statistics.sqlite3"
    if lfs.attributes(path, "mode") ~= "file" then return nil end
    local ok, seconds = pcall(function()
        local SQ3 = require("lua-ljsqlite3/init")
        local conn = SQ3.open(path, "ro")
        local midnight = os.date("*t")
        midnight.hour, midnight.min, midnight.sec = 0, 0, 0
        local value = conn:rowexec(string.format(
            "SELECT sum(duration) FROM page_stat WHERE start_time >= %d;", os.time(midnight)))
        conn:close()
        return tonumber(value) or 0
    end)
    if ok then return seconds end
    return nil
end

function data.readTodayText()
    local seconds = data.secondsReadToday()
    if not seconds then return nil end
    local minutes = math.floor(seconds / 60 + 0.5)
    if minutes < 1 then return "Nothing yet today" end
    if minutes < 60 then return minutes .. " min today" end
    return string.format("%d h %02d min today", math.floor(minutes / 60), minutes % 60)
end

function data.wifiOn()
    local ok, NetworkMgr = pcall(require, "ui/network/manager")
    if not ok then return false end
    local ok2, on = pcall(NetworkMgr.isWifiOn, NetworkMgr)
    return ok2 and on or false
end

return data
