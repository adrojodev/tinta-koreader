--[[
Notes sync: highlights, notes and bookmarks that follow you between devices.

KOReader's progress sync keeps one thing per book on the server: where you
are. This sends the book's annotations to the same server too, and takes back
whatever your other devices added, changed or removed.

It needs the small "Tinta notes" service running next to your own sync server
(see server/ in Tinta's repository). The public KOReader sync server does not
have it, and then this stays out of the way.

It uses the login of KOReader's sync plugin and the same id for the book, so
there is nothing more to set up on the device.

How two devices agree:
  - every annotation has an id (the moment it was made) and a time it was last
    changed. The server keeps the most recently changed copy of each.
  - a device remembers which ids it had at its last sync. One that is gone
    since then was deleted here, and is reported as removed.
  - the server answers with the merged list, and the device makes its own list
    match it.
]]

local logger = require("logger")
local ui = require("tinta/ui")

local notesync = {}

-- Fields of a KOReader annotation that are worth sending. Page numbers are
-- left out: they depend on the font and screen, so each device works out its own.
local FIELDS = { "datetime", "datetime_updated", "drawer", "color", "text", "text_edited",
    "note", "chapter", "page", "pos0", "pos1", "pboxes", "ext", "tinta_clip" }

local function now()
    return os.date("%Y-%m-%d %H:%M:%S")
end

local function noteId(item)
    -- A page bookmark and a highlight made in the same second stay apart.
    return tostring(item.datetime) .. (item.drawer and "" or "|bookmark")
end

local function changedAt(item)
    return item.datetime_updated or item.datetime or ""
end

-- "ext" (a PDF highlight over several pages) is keyed by page number, which
-- JSON cannot carry: the keys travel as text.
local function keysToText(t)
    local out = {}
    for k, v in pairs(t) do out[tostring(k)] = v end
    return out
end
local function keysToNumbers(t)
    local out = {}
    for k, v in pairs(t) do out[tonumber(k) or k] = v end
    return out
end

local function pack(item, kind)
    local data = {}
    for _, field in ipairs(FIELDS) do data[field] = item[field] end
    if type(data.ext) == "table" then data.ext = keysToText(data.ext) end
    return { id = noteId(item), updated = changedAt(item), kind = kind, data = data }
end

local function unpackNote(note)
    local item = {}
    for _, field in ipairs(FIELDS) do item[field] = note.data[field] end
    if type(item.ext) == "table" then item.ext = keysToNumbers(item.ext) end
    return item
end

--- One request to the server. Returns the HTTP status and the decoded answer.
-- (A field, so tests can stand in for the network.)
function notesync.request(method, url, headers, body)
    local http = require("socket.http")
    local ltn12 = require("ltn12")
    local socket = require("socket")
    local socketutil = require("socketutil")
    local sink = {}
    local given = headers or {}
    headers = { ["Accept"] = "application/json" }
    for name, value in pairs(given) do headers[name] = value end
    local request = { url = url, method = method, headers = headers, sink = ltn12.sink.table(sink) }
    if body then
        headers["Content-Type"] = "application/json"
        headers["Content-Length"] = tostring(#body)
        request.source = ltn12.source.string(body)
    end
    socketutil:set_timeout(10, 30)
    local ok, code = pcall(function() return socket.skip(1, http.request(request)) end)
    socketutil:reset_timeout()
    if not ok or type(code) ~= "number" then
        return nil, nil
    end
    local decoded
    local text = table.concat(sink)
    if text ~= "" then
        local good, value = pcall(require("json").decode, text)
        if good and type(value) == "table" then decoded = value end
    end
    return code, decoded
end

--- Where notes go for this book, or nil and the reason there is nowhere.
function notesync.target(reader)
    local kosync = reader and reader.kosync
    if not kosync or type(kosync.settings) ~= "table" then return nil, "no_plugin" end
    local settings = kosync.settings
    if not settings.username or not settings.userkey then return nil, "no_login" end
    local server = settings.custom_server
    if type(server) ~= "string" or not server:match("^https?://.") then return nil, "no_server" end
    local ok, digest = pcall(kosync.getDocumentDigest, kosync)
    if not ok or type(digest) ~= "string" or digest == "" then return nil, "no_id" end
    return {
        url = server:gsub("/+$", "") .. "/tinta/notes/" .. digest,
        server = server,
        digest = digest,
        headers = { ["x-auth-user"] = settings.username, ["x-auth-key"] = settings.userkey },
    }
end

--- True when notes could be synced for this book (login and own server set).
function notesync.available(reader)
    return notesync.target(reader) ~= nil
end

local function kindOf(reader)
    return reader.rolling and "rolling" or "paging"
end

-- After highlights were added or taken away behind KOReader's back.
local function refresh(reader)
    reader.annotation:sortItems(reader.annotation.annotations)
    reader.annotation:updatePageNumbers(true)
    if reader.view and reader.view.resetHighlightBoxesCache then
        pcall(reader.view.resetHighlightBoxesCache, reader.view)
    end
    -- the folded corner of a bookmarked page
    if reader.bookmark and reader.rolling and reader.bookmark.onPosUpdate then
        pcall(reader.bookmark.onPosUpdate, reader.bookmark)
    elseif reader.bookmark and reader.bookmark.onPageUpdate and reader.getCurrentPage then
        pcall(reader.bookmark.onPageUpdate, reader.bookmark, reader:getCurrentPage())
    end
    if reader.view and reader.view.footer and reader.view.footer.maybeUpdateFooter then
        pcall(reader.view.footer.maybeUpdateFooter, reader.view.footer)
    end
    require("ui/uimanager"):setDirty(reader.dialog or reader, "ui")
end

-- Make the book's list match what the server answered. Returns what changed.
local function apply(reader, answer, kind)
    local annotation = reader.annotation
    local list = annotation.annotations
    local added, updated, removed, skipped = 0, 0, 0, 0

    local mine = {}
    for _, item in ipairs(list) do mine[noteId(item)] = item end

    local theirs = {}
    for _, note in ipairs(type(answer.notes) == "table" and answer.notes or {}) do
        if type(note) == "table" and note.id and type(note.data) == "table" and note.kind == kind then
            theirs[tostring(note.id)] = note
        end
    end

    -- removed on another device
    if type(answer.removed) == "table" then
        for index = #list, 1, -1 do
            local id = noteId(list[index])
            if answer.removed[id] and not theirs[id] then
                table.remove(list, index)
                mine[id] = nil
                removed = removed + 1
            end
        end
    end

    for id, note in pairs(theirs) do
        local item = unpackNote(note)
        local here = mine[id]
        local usable = item.datetime and item.page ~= nil
        if usable and kind == "rolling" then
            usable = type(item.page) == "string" and reader.document:isXPointerInDocument(item.page)
                and (not item.pos1 or reader.document:isXPointerInDocument(item.pos1))
        elseif usable then
            usable = type(item.page) == "number"
        end
        if not usable then
            if not here then skipped = skipped + 1 end
        elseif not here then
            annotation:addItem(item)
            added = added + 1
        elseif tostring(note.updated or "") > changedAt(here) then
            -- the same table stays in the list, so nothing holding it goes stale
            for _, field in ipairs(FIELDS) do here[field] = item[field] end
            updated = updated + 1
        end
    end

    if added + updated + removed > 0 then refresh(reader) end
    return { added = added, updated = updated, removed = removed, skipped = skipped }
end

--- Sync the open book's notes now. Returns a result table:
--   { ok = true, sent, added, updated, removed, skipped }  or  { ok = false, why = ... }
function notesync.run(reader)
    local target, why = notesync.target(reader)
    if not target then return { ok = false, why = why } end
    if not reader.annotation or type(reader.annotation.annotations) ~= "table" then
        return { ok = false, why = "no_plugin" }
    end
    local kind = kindOf(reader)
    local settings = reader.doc_settings
    local list = reader.annotation.annotations

    -- First trade highlights with readers that keep them as "clippings"
    -- (CrossPoint firmware). What that adds or removes here then travels on
    -- to other KOReader devices with the notes below.
    local clips = { ok = false }
    if kind == "rolling" then
        local fine, outcome = pcall(require("tinta/clipsync").run, reader, target, notesync.request)
        if fine and type(outcome) == "table" then
            clips = outcome
        else
            logger.warn("Tinta: clippings sync failed:", outcome)
        end
        if clips.ok and clips.added + clips.removed > 0 then refresh(reader) end
    end

    -- what this device had at its last sync, to tell "deleted here" from "new there"
    local known = settings:readSetting("tinta_synced_notes")
    local pending = settings:readSetting("tinta_removed_notes") or {}
    local notes, have, sent = {}, {}, 0
    for _, item in ipairs(list) do
        if item.datetime then
            local id = noteId(item)
            have[id] = true
            table.insert(notes, pack(item, kind))
            if type(known) ~= "table" or known[id] ~= changedAt(item) then sent = sent + 1 end
        end
    end
    local stamp = now()
    for id in pairs(pending) do
        if not have[id] then sent = sent + 1 end
    end
    if type(known) == "table" then
        for id in pairs(known) do
            if not have[id] and not pending[id] then
                -- "Removed now", but never earlier than the copy that was
                -- removed: a note can carry a time from a clock that runs
                -- ahead, and the removal must still win over it.
                local was = type(known[id]) == "string" and known[id] or ""
                pending[id] = was > stamp and was or stamp
                sent = sent + 1
            end
        end
    end
    -- kept until the server has them, in case this request fails
    if next(pending) then
        settings:saveSetting("tinta_removed_notes", pending)
    else
        settings:delSetting("tinta_removed_notes")
    end

    local body = { notes = notes }
    if next(pending) then body.removed = pending end
    local good, encoded = pcall(require("json").encode, body)
    if not good or type(encoded) ~= "string" then
        logger.warn("Tinta: could not encode notes:", encoded)
        return { ok = false, why = "encode" }
    end

    local code, answer = notesync.request("PUT", target.url, target.headers, encoded)
    if code == 404 then return { ok = false, why = "no_service" } end
    if code == 401 or code == 403 then return { ok = false, why = "login" } end
    if code ~= 200 or type(answer) ~= "table" then
        logger.warn("Tinta: notes sync failed, status", code)
        return { ok = false, why = code and "server" or "network" }
    end

    local result = apply(reader, answer, kind)
    local synced = {}
    for _, item in ipairs(list) do
        if item.datetime then synced[noteId(item)] = changedAt(item) end
    end
    settings:saveSetting("tinta_synced_notes", synced)
    settings:delSetting("tinta_removed_notes")
    result.ok = true
    if clips.ok then
        -- what the clippings step brought in is passed on above, not news from here
        -- (and what went up as a clipping is already counted as a note)
        result.sent = math.max(0, sent - clips.added - clips.removed)
        result.added = result.added + clips.added
        result.removed = result.removed + clips.removed
        result.skipped = result.skipped + clips.unplaced
        result.clips = clips
    else
        result.sent = sent
    end
    return result
end

local function plural(n, one, many)
    return n .. " " .. (n == 1 and one or many)
end

--- A short sentence for a result, or nil when there is nothing worth saying.
function notesync.describe(result, always)
    if not result.ok then
        local reasons = {
            no_plugin = "Notes sync needs KOReader's progress sync plugin.",
            no_login = "Log in to progress sync first, then notes can sync too.",
            no_server = "Notes sync needs your own sync server. The public one cannot store notes.",
            no_id = "This book has no sync id yet. Sync its progress once first.",
            no_service = "Your sync server does not have Tinta notes set up.",
            login = "The sync server did not accept your login.",
            network = "Could not reach the sync server.",
            server = "The sync server could not save your notes.",
            encode = "Could not prepare the notes for sending.",
        }
        return reasons[result.why] or "Notes sync did not work."
    end
    local parts = {}
    if result.sent > 0 then table.insert(parts, plural(result.sent, "change sent", "changes sent")) end
    local got = result.added + result.updated
    if got > 0 then table.insert(parts, got .. " received") end
    if result.removed > 0 then table.insert(parts, result.removed .. " removed") end
    if #parts == 0 then
        if result.skipped > 0 then
            return "Notes synced. " .. plural(result.skipped, "note does", "notes do") .. " not fit this copy of the book."
        end
        return always and "Notes are up to date" or nil
    end
    return "Notes synced · " .. table.concat(parts, " · ")
end

local last_run = 0

--- Sync because the user asked for it (the Sync notes tile): always says how it went.
function notesync.syncNow(reader)
    local target, why = notesync.target(reader)
    if not target then
        require("tinta/toast").show(notesync.describe({ ok = false, why = why }), 4)
        return
    end
    local go = function()
        last_run = os.time()
        local result = notesync.run(reader)
        notesync.last_result = result
        require("tinta/toast").show(notesync.describe(result, true), result.ok and 3 or 4)
    end
    local NetworkMgr = require("ui/network/manager")
    if NetworkMgr.runWhenOnline then
        NetworkMgr:runWhenOnline(function() ui.try("syncing notes", go) end)
    else
        ui.try("syncing notes", go)
    end
end

--- Sync alongside a progress sync the user started. Quiet unless something
-- changed, and silent when the server has no notes service.
function notesync.alongside(reader)
    if not notesync.available(reader) then return end
    local UIManager = require("ui/uimanager")
    local app = require("tinta/app")
    local tries = 0
    local function go()
        if require("apps/reader/readerui").instance ~= reader then return end
        -- The progress sync may be asking something (a first save, which way
        -- to jump). Wait for the answer rather than talk over the question.
        tries = tries + 1
        if #app.sheets > 0 and tries < 30 then
            UIManager:scheduleIn(2, function() ui.try("syncing notes", go) end)
            return
        end
        if os.time() - last_run < 10 then return end
        local NetworkMgr = require("ui/network/manager")
        if NetworkMgr.isOnline and not NetworkMgr:isOnline() then return end
        last_run = os.time()
        local result = notesync.run(reader)
        notesync.last_result = result
        if not result.ok and (result.why == "no_service" or result.why == "network") then return end
        local text = notesync.describe(result, false)
        if text then require("tinta/toast").show(text, 3) end
    end
    -- after the progress sync has had its say
    UIManager:scheduleIn(1.5, function() ui.try("syncing notes", go) end)
end

return notesync
