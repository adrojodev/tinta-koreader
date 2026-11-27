-- Clippings: highlights shared with CrossPoint readers, through the notes service.
-- Needs server/tinta_notes.py running as for t-notes.lua (see docs/testing.md).
--
-- The clippings are made from the open book's own text, so any EPUB works.
-- If tests/clips-extra.json exists next to this script, the clippings in it
-- (taken from a real CrossPoint reader) are tried against their books too:
--   [ { "book": "/path/on/this/machine.epub", "items": [ {clipping}, ... ] }, ... ]
local app = require("tinta/app")
local ReaderUI = require("apps/reader/readerui")
local notesync = require("tinta/notesync")
local clipsync = require("tinta/clipsync")
local json = require("json")
local SERVER = "http://127.0.0.1:17299"
local AUTH = { ["x-auth-user"] = "tester", ["x-auth-key"] = "key" }
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local function flat(text) return (text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")) end

local reader, list, target, url, first_book
-- Empty the book's list the blunt way, and tell the page about it.
local function clearList()
    while #list > 0 do table.remove(list) end
    reader.view:resetHighlightBoxesCache()
end
local function prepare()
    reader = ReaderUI.instance
    list = reader.annotation.annotations
    clearList()
    for _, key in ipairs{ "tinta_synced_notes", "tinta_removed_notes", "tinta_synced_clips", "tinta_unplaced_clips" } do
        reader.doc_settings:delSetting(key)
    end
    local s = reader.kosync.settings
    s.username, s.userkey, s.custom_server = "tester", "key", SERVER
    target = notesync.target(reader)
    url = SERVER .. "/api/v1/clippings/" .. target.digest
end
local function remote()
    local _, answer = notesync.request("GET", url .. "?cursor=0&limit=100", AUTH)
    local items = {}
    for _, item in ipairs(answer.items) do items[item.id] = item end
    return items
end
local function put(items) return notesync.request("PUT", url, AUTH, json.encode({ items = items })) end
local function find(pred)
    for _, item in ipairs(list) do if pred(item) then return item end end
end
local function words(xp, count)
    local doc = reader.document
    local start = doc:getNextVisibleWordStart(xp)
    local stop = start
    for _ = 1, count do stop = doc:getNextVisibleWordEnd(stop) end
    return start, stop, doc:getTextFromXPointers(start, stop)
end

T.wait(4)
T.step(function() T.tap(700, 300) end)
T.wait(6)
T.step(function()
    check("book is open", ReaderUI.instance ~= nil and ReaderUI.instance.kosync ~= nil)
    prepare()
    first_book = reader.document.file
    local doc = reader.document
    local page = reader:getCurrentPage()
    local fragment = tonumber(doc:getPageXPointer(page):match("DocFragment%[(%d+)%]"))

    -- three clippings as a CrossPoint reader would send them: a short one,
    -- a long one, and one whose text is not in this book
    local _, _, short = words(doc:getPageXPointer(page), 6)
    local _, _, long = words(doc:getPageXPointer(page + 1), 70)
    local function clip(id, text, more)
        local item = { id = id, spine = fragment - 1, start_page = 1, end_page = 1, pages = 20,
            start_word = 3, end_word = 9, words = 200, chapter = "A chapter", text = flat(text),
            created_at = 1795283270, layout_signature = 643916082 }
        for k, v in pairs(more or {}) do item[k] = v end
        return item
    end
    local code = put{
        clip("aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", short),
        clip("bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb", long, { spine = tonumber(doc:getPageXPointer(page + 1):match("DocFragment%[(%d+)%]")) - 1 }),
        clip("cccccccccccccccccccccccccccccccc", "zebra quantum marmalade never written in this book at all"),
    }
    check("the server takes clippings", code == 200)

    local result = notesync.run(reader)
    io.stderr:write("TEXT " .. tostring(notesync.describe(result, true)) .. "\n")
    check("sync works", result.ok and result.clips and result.clips.ok)
    check("two clippings become highlights, one cannot be placed",
        result.clips.added == 2 and result.clips.unplaced == 1 and #list == 2)
    local a = find(function(i) return i.tinta_clip == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" end)
    local b = find(function(i) return i.tinta_clip == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" end)
    check("the short one covers exactly its text",
        a and flat(doc:getTextFromXPointers(a.pos0, a.pos1)) == flat(short))
    check("the long one covers exactly its text",
        b and flat(doc:getTextFromXPointers(b.pos0, b.pos1)) == flat(long))
    local made = os.date("%Y-%m-%d %H:%M:%S", 1795283270)
    check("they are real highlights, dated when they were made",
        a and b and a.drawer and a.pageno and (a.datetime == made or b.datetime == made))
    check("made in the same second, they still get different times", a and b and a.datetime ~= b.datetime)
    check("the sentence about it counts them as received", notesync.describe(result, true):find("2 received", 1, true) ~= nil)

    result = notesync.run(reader)
    check("syncing again changes nothing",
        result.ok and result.sent == 0 and result.added == 0 and #list == 2 and result.clips.unplaced == 1)

    -- a highlight made here goes up as a clipping
    local pos0, pos1, text = words(doc:getPageXPointer(page + 2), 9)
    reader.annotation:addItem{ datetime = "2026-05-01 12:00:00", drawer = "lighten", color = "green",
        text = text, note = "my note", chapter = "Somewhere", page = pos0, pos0 = pos0, pos1 = pos1 }
    result = notesync.run(reader)
    local mine = find(function(i) return i.datetime == "2026-05-01 12:00:00" end)
    local up = remote()[mine.tinta_clip or ""]
    check("a highlight made here is sent as a clipping", result.ok and up ~= nil and up.deleted == 0)
    check("with its text, chapter file, note and time",
        up and up.text == text and up.spine == tonumber(pos0:match("DocFragment%[(%d+)%]")) - 1
        and up.note == "my note" and up.created_at == os.time{ year = 2026, month = 5, day = 1, hour = 12 })
    check("with page hints a CrossPoint reader accepts",
        up and up.pages >= 1 and up.start_page < up.pages and up.end_page >= up.start_page
        and up.layout_signature == 0 and #mine.tinta_clip == 16)
    check("and with its place in the chapter file, in characters",
        up and type(up.start_offset) == "number" and type(up.end_offset) == "number"
        and up.end_offset - up.start_offset >= select(2, text:gsub("[^\128-\191]", "")))

    -- one that went up without a place (as Tinta 0.10.0 sent them) gets one
    local bare = {}
    for k, v in pairs(up) do bare[k] = v end
    bare.id, bare.start_offset, bare.end_offset, bare.revision, bare.updated_at = "0123456789abcdef", nil, nil, nil, nil
    put{ bare }
    local saved = mine.tinta_clip
    mine.tinta_clip = "0123456789abcdef"
    put{ { id = saved, deleted = 1 } }
    reader.doc_settings:saveSetting("tinta_synced_clips", { ["0123456789abcdef"] = true })
    result = notesync.run(reader)
    local fixed = remote()["0123456789abcdef"]
    check("a clipping of ours without a place is given one",
        result.ok and fixed and fixed.start_offset == up.start_offset and fixed.end_offset == up.end_offset)

    -- a note dated by a clock that runs ahead can still be deleted
    local f0, f1, ftext = words(doc:getPageXPointer(page + 3), 5)
    local ahead = os.date("%Y-%m-%d %H:%M:%S", os.time() + 3 * 3600)
    reader.annotation:addItem{ datetime = ahead, drawer = "lighten", text = ftext, page = f0, pos0 = f0, pos1 = f1 }
    notesync.run(reader)
    for index, item in ipairs(list) do
        if item.datetime == ahead then table.remove(list, index) break end
    end
    notesync.run(reader)
    result = notesync.run(reader)
    check("a deleted highlight dated in the future stays deleted",
        result.ok and not find(function(i) return i.datetime == ahead end))

    -- deleted on the CrossPoint reader
    put{ { id = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa", deleted = 1 } }
    result = notesync.run(reader)
    check("a clipping deleted there is deleted here",
        result.ok and result.removed == 1 and not find(function(i) return i.tinta_clip == "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" end))

    -- deleted here
    for index, item in ipairs(list) do
        if item.tinta_clip == "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb" then table.remove(list, index) break end
    end
    result = notesync.run(reader)
    check("a highlight deleted here is deleted as a clipping",
        result.ok and remote()["bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb"].deleted == 1 and #list == 1)
    result = notesync.run(reader)
    check("and nothing comes back", result.ok and #list == 1 and result.added == 0)
    mine = list[1]

    -- a second KOReader device gets the highlight through notes sync, not twice
    local _, notes = notesync.request("GET", target.url, AUTH)
    local count = 0
    for _, note in ipairs(notes.notes) do
        if note.data.datetime == "2026-05-01 12:00:00" and type(note.data.tinta_clip) == "string" then count = count + 1 end
    end
    check("the highlight is in notes sync once, with its clipping id", count == 1)
    clearList()
end)
T.shot("98-clips")

-- clippings from a real CrossPoint reader, if provided
local extra
do
    local dir = (os.getenv("TINTA_TEST") or ""):match("^(.*)/[^/]*$") or "."
    local file = io.open(dir .. "/clips-extra.json")
    if file then
        local ok, data = pcall(json.decode, file:read("*a"))
        file:close()
        if ok and type(data) == "table" then extra = data end
    end
end
for _, entry in ipairs(extra or {}) do
    T.step(function() app.openBook(entry.book) end)
    T.wait(9)
    T.step(function()
        local name = entry.book:match("([^/]*)$"):sub(1, 24)
        if not ReaderUI.instance or ReaderUI.instance.document.file ~= entry.book then
            check(name .. ": book opens", false)
            return
        end
        if entry.book == first_book then
            io.stderr:write("SKIP " .. name .. ": it is the book the first part used\n")
            reader = ReaderUI.instance
            list = reader.annotation.annotations
            return
        end
        prepare()
        put(entry.items)
        local result = notesync.run(reader)
        check(name .. ": every real clipping is placed",
            result.ok and result.clips.ok and result.clips.added == #entry.items and result.clips.unplaced == 0)
        for _, clip in ipairs(entry.items) do
            local item = find(function(i) return i.tinta_clip == clip.id end)
            local got = item and flat(reader.document:getTextFromXPointers(item.pos0, item.pos1))
            local same = got == flat(clip.text)
            check(name .. ": \"" .. clip.text:sub(1, 28) .. "…\" covers its text", same)
            if item and not same then io.stderr:write("  GOT  " .. tostring(got) .. "\n  WANT " .. flat(clip.text) .. "\n") end
            -- the reader's own numbers are the answer sheet for ours
            if item and clip.start_offset then
                local start, stop = clipsync.offsets(reader, item, {})
                check(name .. ": and we count its place as the reader did",
                    start == clip.start_offset and stop == clip.end_offset)
                if start ~= clip.start_offset then
                    io.stderr:write("  GOT  " .. tostring(start) .. " " .. tostring(stop) .. "  WANT "
                        .. clip.start_offset .. " " .. clip.end_offset .. "\n")
                end
            end
        end
        if #list > 0 then reader:handleEvent(require("ui/event"):new("GotoXPointer", list[1].pos0)) end
    end)
    T.wait(1)
    T.shot("99-real-" .. entry.book:match("([^/]*)$"):sub(1, 6):gsub("%W", ""))
    T.step(clearList)
end
if extra then
    -- back to the book the test started with, so the next run starts the same
    T.step(function() app.openBook(first_book) end)
    T.wait(9)
end

T.step(function()
    local s = ReaderUI.instance.kosync.settings
    s.username, s.userkey, s.custom_server = nil, nil, nil
    T.tap(600, 900)
end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
