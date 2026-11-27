-- Notes sync: highlights, notes and bookmarks through the Tinta notes service.
-- Needs server/tinta_notes.py running on the test machine, with an empty
-- folder for each run (see docs/testing.md):
--   TINTA_NOTES_PORT=17299 TINTA_NOTES_AUTH=off TINTA_NOTES_DIR=/tmp/tinta-notes-test python3 tinta_notes.py
local app = require("tinta/app")
local ReaderUI = require("apps/reader/readerui")
local actions = require("tinta/actions")
local notesync = require("tinta/notesync")
local SERVER = "http://127.0.0.1:17299"
local pass, fail = 0, 0
local function check(name, ok)
    if ok then pass = pass + 1 else fail = fail + 1 end
    io.stderr:write((ok and "PASS " or "FAIL ") .. name .. "\n")
end
local reader, list, target, result
local function find(pred)
    for _, item in ipairs(list) do if pred(item) then return item end end
end
local function server(method, body)
    return notesync.request(method, target.url, { ["x-auth-user"] = "tester", ["x-auth-key"] = "key" },
        body and require("json").encode(body))
end

T.wait(4)
T.step(function() T.tap(700, 300) end)
T.wait(6)
T.step(function()
    reader = ReaderUI.instance
    check("book is open", reader ~= nil and reader.kosync ~= nil)
    list = reader.annotation.annotations
    while #list > 0 do table.remove(list) end
    reader.doc_settings:delSetting("tinta_synced_notes")
    reader.doc_settings:delSetting("tinta_removed_notes")
    local s = reader.kosync.settings
    s.username, s.userkey, s.custom_server = nil, nil, nil
    check("not logged in: notes sync is not offered", not notesync.available(reader))
    s.username, s.userkey = "tester", "key"
    check("public server: notes sync is not offered", not notesync.available(reader))
    s.custom_server = SERVER .. "/nothing"
    check("a server without the service says so", notesync.run(reader).why == "no_service")
    s.custom_server = SERVER
    target = notesync.target(reader)
    check("own server: notes sync is offered", target ~= nil)
    io.stderr:write("URL " .. tostring(target and target.url) .. "\n")
    server("PUT", { removed = { zzz = "2000-01-01 00:00:00" } }) -- reachable?
    -- a highlight and a page bookmark, as KOReader would store them
    local page = reader:getCurrentPage()
    local doc = reader.document
    reader.annotation:addItem{ datetime = "2026-01-01 10:00:00", drawer = "lighten", color = "yellow",
        text = "first highlight", page = doc:getPageXPointer(page), pos0 = doc:getPageXPointer(page),
        pos1 = doc:getPageXPointer(page + 1) }
    reader.annotation:addItem{ datetime = "2026-01-01 11:00:00", text = "a bookmark",
        page = doc:getPageXPointer(page + 1) }
    result = notesync.run(reader)
    check("first sync works", result.ok)
    check("first sync sends both", result.ok and result.sent == 2 and result.added == 0)
    local code, stored = server("GET")
    check("the server has both", code == 200 and #stored.notes == 2)
    result = notesync.run(reader)
    check("syncing again changes nothing", result.ok and result.sent == 0 and #list == 2)
    check("and has nothing to say", notesync.describe(result, false) == nil)

    -- another device: adds a note, recolours the highlight, deletes the bookmark
    local hl
    for _, n in ipairs(stored.notes) do if n.id == "2026-01-01 10:00:00" then hl = n end end
    hl.updated = "2026-02-01 09:00:00"
    hl.data.datetime_updated = hl.updated
    hl.data.color = "green"
    hl.data.note = "from the other device"
    local xp = doc:getPageXPointer(page + 2)
    server("PUT", {
        notes = { hl,
            { id = "2026-01-05 10:00:00", updated = "2026-01-05 10:00:00", kind = "rolling",
              data = { datetime = "2026-01-05 10:00:00", drawer = "underscore", color = "red",
                       text = "made elsewhere", page = xp, pos0 = xp, pos1 = doc:getPageXPointer(page + 3) } },
            { id = "2026-01-06 10:00:00", updated = "2026-01-06 10:00:00", kind = "rolling",
              data = { datetime = "2026-01-06 10:00:00", drawer = "lighten",
                       text = "from another edition", page = "/body/NoSuchThing[99]/p[1]/text().0",
                       pos0 = "/body/NoSuchThing[99]/p[1]/text().0", pos1 = "/body/NoSuchThing[99]/p[1]/text().5" } },
            { id = "2026-01-07 10:00:00", updated = "2026-01-07 10:00:00", kind = "paging",
              data = { datetime = "2026-01-07 10:00:00", drawer = "lighten", text = "pdf", page = 3 } },
        },
        removed = { ["2026-01-01 11:00:00|bookmark"] = "2026-02-01 10:00:00" },
    })
    result = notesync.run(reader)
    io.stderr:write("TEXT " .. tostring(notesync.describe(result, true)) .. "\n")
    check("second sync works", result.ok)
    check("the new note arrives", result.added == 1 and find(function(i) return i.text == "made elsewhere" end) ~= nil)
    local mine = find(function(i) return i.datetime == "2026-01-01 10:00:00" end)
    check("the highlight takes the other device's colour and note",
        result.updated == 1 and mine and mine.color == "green" and mine.note == "from the other device")
    check("the bookmark deleted there is deleted here",
        result.removed == 1 and not find(function(i) return i.text == "a bookmark" end))
    check("notes that do not fit this book are left out", #list == 2 and result.skipped == 1)
    local arrived = find(function(i) return i.text == "made elsewhere" end)
    check("arrived notes get this device's page numbers", arrived and type(arrived.pageno) == "number")
    check("the list stays in page order", list[1].datetime == "2026-01-01 10:00:00")

    -- delete one here: the server must hear about it
    for index, item in ipairs(list) do
        if item.text == "made elsewhere" then table.remove(list, index) break end
    end
    result = notesync.run(reader)
    local _, after = server("GET")
    local still
    for _, n in ipairs(after.notes) do if n.id == "2026-01-05 10:00:00" then still = true end end
    check("a note deleted here is removed on the server",
        result.ok and result.sent == 1 and not still and after.removed["2026-01-05 10:00:00"] ~= nil)
    check("and stays deleted here", #list == 1)
    check("notes for the other kind of book are kept on the server", (function()
        for _, n in ipairs(after.notes) do if n.kind == "paging" then return true end end
    end)())

    -- a failed request keeps the deletion for next time
    table.remove(list, 1)
    local real = notesync.request
    notesync.request = function() return nil end
    result = notesync.run(reader)
    check("no network: says so", not result.ok and result.why == "network")
    notesync.request = real
    result = notesync.run(reader)
    local _, final = server("GET")
    check("the deletion goes through at the next sync",
        result.ok and final.removed["2026-01-01 10:00:00"] ~= nil)

    -- the tile
    reader.annotation:addItem{ datetime = "2026-03-01 10:00:00", text = "tile bookmark",
        page = doc:getPageXPointer(page) }
    notesync.last_result = nil
    app.showBookMenu("notes")
end)
T.shot("95-notes-tab")
T.step(function() check("the Notes tab has a Sync notes tile", T.tapText("Sync notes")) end)
T.wait(1)
T.shot("96-notes-synced")
T.step(function()
    check("the tile syncs", notesync.last_result and notesync.last_result.ok and notesync.last_result.sent == 1)
    check("the book menu closed", app.bookmenu == nil)
    -- the row in Transfer & sync
    notesync.last_result = nil
    app.showTransfer()
end)
T.shot("96b-transfer")
T.step(function() check("Transfer & sync has a notes row", T.tapText("Highlights and notes")) end)
T.wait(1)
T.step(function()
    check("the row syncs and leaves the screen",
        notesync.last_result and notesync.last_result.ok and #app.screens == 0)
end)
T.wait(11) -- a sync straight after another is skipped on purpose
T.step(function()
    -- Sync now takes the notes along
    local Client = require("KOSyncClient")
    local kosync = reader.kosync
    Client.tinta_get_progress = function(client, u, p, d, callback)
        callback(true, { percentage = kosync:getLastPercent(), progress = kosync:getLastProgress(),
            device = "Other", device_id = "x", timestamp = os.time() })
    end
    reader.annotation:addItem{ datetime = "2026-03-02 10:00:00", text = "second bookmark",
        page = reader.document:getPageXPointer(reader:getCurrentPage() + 1) }
    notesync.last_result = nil
    actions.run({ kosync_pull_progress = true })
end)
T.wait(4)
T.shot("97-sync-now")
T.step(function()
    check("Sync now syncs the notes as well",
        notesync.last_result and notesync.last_result.ok and notesync.last_result.sent == 1)
    while #list > 0 do table.remove(list) end
    reader.doc_settings:delSetting("tinta_synced_notes")
    -- leave no pretend account behind for the other tests
    local s = reader.kosync.settings
    s.username, s.userkey, s.custom_server = nil, nil, nil
    T.tap(600, 900)
end)
T.step(function() io.stderr:write(string.format("RESULT %d passed, %d failed\n", pass, fail)) end)
