--[[
Clippings: highlights shared with readers that run CrossPoint firmware.

CrossPoint readers (Xteink, BOOX Picco and others) call a highlight a
"clipping" and sync them through the "clippings" part of the CrossPoint Sync
API. A clipping says where it is in CrossPoint's own terms (chapter file,
page and word on that device's layout), which mean nothing to KOReader, and
KOReader's positions mean nothing to CrossPoint. What both understand is the
chapter file and the quoted text.

So this does the translating, on the KOReader side:

  - a clipping from the server becomes a real highlight here, by finding its
    text in the chapter it names;
  - a highlight made here goes up as a clipping, with its chapter, its text,
    and where that text starts and ends counted in characters of the chapter
    file. That count is the one position CrossPoint keeps that does not
    depend on its screen, so the reader can paint the highlight on the right
    words (see `offsets` below);
  - deleting on either side deletes on the other.

It runs as the first step of a notes sync (notesync.lua), and does nothing
if the server has no clippings API or the book is not an EPUB-like document.
]]

local logger = require("logger")

local clipsync = {}

local BATCH = 50          -- most clippings the server takes in one request
local TEXT_MAX = 4096     -- bytes of quoted text a CrossPoint reader keeps
local PROBE = 48          -- characters of a quote we search for

local function utf8Cut(text, max_bytes)
    if #text <= max_bytes then return text end
    local cut = max_bytes
    -- do not end in the middle of a character
    while cut > 0 and text:byte(cut + 1) and text:byte(cut + 1) >= 0x80 and text:byte(cut + 1) < 0xC0 do
        cut = cut - 1
    end
    return text:sub(1, cut)
end

local function timeOf(datetime)
    local y, m, d, H, M, S = tostring(datetime):match("^(%d+)-(%d+)-(%d+) (%d+):(%d+):(%d+)")
    if not y then return nil end
    return os.time{ year = tonumber(y), month = tonumber(m), day = tonumber(d),
        hour = tonumber(H), min = tonumber(M), sec = tonumber(S) }
end

--- The id a highlight has as a clipping. A clipping that came from the server
-- keeps the id it came with; one made here gets CrossPoint's usual kind:
-- the first 16 hex digits of SHA-256(creation time .. text).
function clipsync.idOf(item)
    if type(item.tinta_clip) == "string" and item.tinta_clip ~= "" then return item.tinta_clip end
    local created = timeOf(item.datetime)
    if not created or type(item.text) ~= "string" or item.text == "" then return nil end
    local ok, digest = pcall(function() return require("ffi/sha2").sha256(tostring(created) .. item.text) end)
    if not ok or type(digest) ~= "string" then return nil end
    return digest:sub(1, 16)
end

local function isHighlight(item)
    return item.drawer and type(item.pos0) == "string" and type(item.pos1) == "string"
        and type(item.text) == "string" and item.text ~= ""
end

local function fragmentOf(xp)
    return tonumber(tostring(xp):match("^/body/DocFragment%[(%d+)%]"))
end

-- --- positions a CrossPoint reader understands ------------------------------
--
-- CrossPoint numbers every character of a chapter: the count of characters of
-- text inside <body> of the chapter's file, as written in the file (line
-- breaks and indentation between tags included), leaving out <head>, <style>,
-- <script>, <title> and <rp>. A clipping's start_offset / end_offset are such
-- numbers, and the reader paints every word that falls between them.
--
-- To get them for a highlight we read the same file out of the EPUB, make the
-- same text, and find the highlight's words in it.

local HIDDEN = { head = true, style = true, script = true, title = true, rp = true }

local function decode(text)
    if not text:find("&", 1, true) then return text end
    local ok, out = pcall(require("util").htmlEntitiesToUtf8, text)
    return ok and type(out) == "string" and out or text
end

--- The text CrossPoint counts in one chapter file.
function clipsync.bodyText(raw)
    raw = raw:gsub("\r\n", "\n"):gsub("\r", "\n")   -- as an XML parser hands it over
    local out, inside, hidden, pos = {}, false, 0, 1
    local function text(chunk)
        if inside and hidden == 0 and chunk ~= "" then table.insert(out, decode(chunk)) end
    end
    while true do
        local lt = raw:find("<", pos, true)
        if not lt then text(raw:sub(pos)) break end
        text(raw:sub(pos, lt - 1))
        if raw:sub(lt, lt + 3) == "<!--" then
            local stop = select(2, raw:find("-->", lt + 4, true))
            if not stop then break end
            pos = stop + 1
        elseif raw:sub(lt, lt + 8) == "<![CDATA[" then
            local start, stop = raw:find("]]>", lt + 9, true)
            if not start then break end
            if inside and hidden == 0 then table.insert(out, raw:sub(lt + 9, start - 1)) end
            pos = stop + 1
        else
            local gt = raw:find(">", lt + 1, true)
            if not gt then break end
            local closing, name = raw:match("^<(/?)([%w:_%-]+)", lt)
            if name then
                name = name:lower()
                local empty = raw:sub(gt - 1, gt - 1) == "/"
                if name == "body" then
                    inside = closing == ""
                elseif inside and not empty then
                    if closing == "/" then
                        if hidden > 0 then hidden = hidden - 1 end
                    elseif hidden > 0 or HIDDEN[name] then
                        hidden = hidden + 1
                    end
                end
            end
            pos = gt + 1
        end
    end
    return table.concat(out)
end

local function countChars(text)
    return select(2, text:gsub("[^\128-\191]", ""))
end

-- The files of the book in reading order, as paths inside the EPUB.
local function spineFiles(doc)
    local container = doc:getDocumentFileContent("META-INF/container.xml")
    local opf_path = container and container:match('full%-path%s*=%s*["\']([^"\']+)')
    local opf = opf_path and doc:getDocumentFileContent(opf_path)
    if not opf then return nil end
    local dir = opf_path:match("^(.*/)") or ""
    local hrefs = {}
    for tag in opf:gmatch("<[%w:]*item%s[^>]*>") do
        local id = tag:match('%sid%s*=%s*["\']([^"\']+)')
        local href = tag:match('%shref%s*=%s*["\']([^"\']+)')
        if id and href then hrefs[id] = href end
    end
    local files = {}
    for tag in opf:gmatch("<[%w:]*itemref%s[^>]*>") do
        local idref = tag:match('%sidref%s*=%s*["\']([^"\']+)')
        local href = idref and hrefs[idref]
        if not href then return nil end
        href = decode(href):gsub("#.*$", ""):gsub("%%(%x%x)", function(hex) return string.char(tonumber(hex, 16)) end)
        local path = dir .. href
        local again = 1
        while again > 0 do path, again = path:gsub("[^/]+/%.%./", "", 1) end
        table.insert(files, (path:gsub("^%./", "")))
    end
    return files
end

local function quoted(word)
    return (word:gsub("[%^%$%(%)%%%.%[%]%*%+%-%?]", "%%%0"))
end

--- Where a highlight starts and ends, as CrossPoint counts. `cache` is kept
-- for one sync, so each chapter file is read once. Returns two numbers, or nil.
function clipsync.offsets(reader, item, cache)
    local doc = reader.document
    local fragment = fragmentOf(item.pos0)
    if not fragment or fragmentOf(item.pos1) ~= fragment then return nil end
    if cache.files == nil then
        local ok, files = pcall(spineFiles, doc)
        cache.files = ok and files or false
    end
    local file = cache.files and cache.files[fragment]
    if not file then return nil end
    cache.text = cache.text or {}
    if cache.text[fragment] == nil then
        local ok, raw = pcall(doc.getDocumentFileContent, doc, file)
        -- a no-break space is one character either way; as a plain space it is found like one
        cache.text[fragment] = ok and type(raw) == "string" and clipsync.bodyText(raw):gsub("\194\160", " ") or false
    end
    local body = cache.text[fragment]
    if not body or body == "" then return nil end

    local want = item.text:gsub("\194\160", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local words = {}
    for word in want:gmatch("%S+") do table.insert(words, quoted(word)) end
    if #words == 0 then return nil end
    -- the first and last few words, with any run of white space between them
    local head = table.concat(words, "%s+", 1, math.min(#words, 6))
    local tail = table.concat(words, "%s+", math.max(1, #words - 5), #words)

    -- about how far into the chapter it should be, to choose between repeats
    local expected
    pcall(function()
        local first = doc:getPosFromXPointer("/body/DocFragment[" .. fragment .. "]/body")
        local after = "/body/DocFragment[" .. (fragment + 1) .. "]/body"
        local last = doc:isXPointerInDocument(after) and doc:getPosFromXPointer(after) or doc.info.doc_height
        expected = (doc:getPosFromXPointer(item.pos0) - first) / math.max(1, last - first)
    end)

    local best, best_distance
    local from = 1
    for _ = 1, 50 do
        local s0 = body:find(head, from)
        if not s0 then break end
        local search_from = s0
        for _ = 1, 20 do
            local t0, t1 = body:find(tail, search_from)
            if not t0 or t0 - s0 > #want * 3 + 200 then break end
            if body:sub(s0, t1):gsub("%s+", " ") == want then
                local distance = expected and math.abs(s0 / #body - expected) or 0
                if not best or distance < best_distance then
                    best, best_distance = { s0, t1 }, distance
                end
                break
            end
            search_from = t0 + 1
        end
        from = s0 + 1
    end
    if not best then return nil end
    local start = countChars(body:sub(1, best[1] - 1))
    return start, start + countChars(body:sub(best[1], best[2]))
end

-- A highlight made here, in the shape the clippings API takes.
local function toClip(reader, item, id, cache)
    local doc = reader.document
    local fragment = fragmentOf(item.pos0)
    if not fragment then return nil end
    local start_page, end_page, pages = 0, 0, 1
    pcall(function()
        local first = doc:getPageFromXPointer("/body/DocFragment[" .. fragment .. "]/body")
        local after = "/body/DocFragment[" .. (fragment + 1) .. "]/body"
        local last = doc:isXPointerInDocument(after) and doc:getPageFromXPointer(after) or (doc:getPageCount() + 1)
        pages = math.max(1, last - first)
        start_page = math.max(0, math.min(pages - 1, doc:getPageFromXPointer(item.pos0) - first))
        end_page = math.max(start_page, math.min(pages - 1, doc:getPageFromXPointer(item.pos1) - first))
    end)
    local clip = {
        id = id,
        spine = fragment - 1,
        start_page = math.min(start_page, 65535),
        end_page = math.min(end_page, 65535),
        pages = math.min(pages, 65535),
        start_word = 0, end_word = 0, words = 0,
        chapter = utf8Cut(type(item.chapter) == "string" and item.chapter or "", 47),
        text = utf8Cut(item.text, TEXT_MAX),
        created_at = timeOf(item.datetime) or os.time(),
        layout_signature = 0,
    }
    -- Only the whole text can be placed: a cut-off one would end in the wrong spot.
    if clip.text == item.text then
        local ok, start, stop = pcall(clipsync.offsets, reader, item, cache)
        if ok and start and stop and stop > start then
            clip.start_offset, clip.end_offset = start, stop
        end
    end
    if type(item.note) == "string" and item.note ~= "" and #item.note <= 4096 then clip.note = item.note end
    if type(item.color) == "string" then clip.color = item.color end
    return clip
end

-- Pieces of a quote to search for, longest first: a whole short quote, or
-- its first (or last) few words.
local function probes(text, from_end)
    text = text:gsub("%s+", " "):gsub("^ ", ""):gsub(" $", "")
    local util = require("util")
    local chars = util.splitToChars(text)
    local list, seen = {}, {}
    for _, size in ipairs{ PROBE, 24, 12 } do
        local piece
        if #chars <= size then
            piece = text
        elseif from_end then
            piece = table.concat(chars, "", #chars - size + 1):gsub("^%S*%s+", "")
        else
            piece = table.concat(chars, "", 1, size):gsub("%s+%S*$", "")
        end
        if piece ~= "" and not seen[piece] then
            seen[piece] = true
            table.insert(list, { text = piece, whole = piece == text })
        end
    end
    return list
end

local function search(doc, piece)
    local ok, hits = pcall(doc.findAllText, doc, piece, false, 0, 200, false)
    if ok and type(hits) == "table" then return hits end
    return {}
end

local function flat(text)
    return (tostring(text):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end

--- Find a clipping's text in the open book. Returns start and end xpointers.
--
-- The book can only be searched for short pieces of plain text, and a piece
-- that crosses a change of style (italics, small capitals) is not found. So:
-- look for the first words; failing that, look for words a little further in
-- and step back; then find the end the same way from the other side. A match
-- is accepted when the text between the two points reads the same as the
-- clipping.
function clipsync.locate(reader, clip)
    local doc = reader.document
    local fragment = (tonumber(clip.spine) or -1) + 1
    local want = flat(clip.text)
    local words = {}
    for word in want:gmatch("%S+") do table.insert(words, word) end
    if #words == 0 then return nil end

    local function pick(hits)
        local mine = {}
        for _, hit in ipairs(hits) do
            if hit.start and hit["end"] and fragmentOf(hit.start) == fragment then table.insert(mine, hit) end
        end
        if #mine > 0 then return mine end
        -- The chapter numbering can differ between readers. A piece of text
        -- that appears exactly once in the whole book is still a safe match.
        if #hits == 1 and hits[1].start and hits[1]["end"] then return hits end
        return {}
    end
    local function reads(pos0, pos1)
        if not pos0 or not pos1 or doc:compareXPointers(pos0, pos1) ~= 1 then return false end
        local ok, text = pcall(doc.getTextFromXPointers, doc, pos0, pos1)
        return ok and type(text) == "string" and flat(text) == want
    end
    local function step(xp, times, fn)
        for _ = 1, times do
            local ok, nxt = pcall(fn, doc, xp)
            if not ok or not nxt then return nil end
            xp = nxt
        end
        return xp
    end

    -- places the clipping may begin, most likely first
    local starts = {}
    for _, head in ipairs(probes(want, false)) do
        for _, hit in ipairs(pick(search(doc, head.text))) do
            if head.whole and reads(hit.start, hit["end"]) then return hit.start, hit["end"] end
            table.insert(starts, hit.start)
        end
        if #starts > 0 then break end
    end
    if #starts == 0 then
        -- the first words are not searchable: find later ones and walk back
        for skip = 1, math.min(#words - 1, 12) do
            local piece = table.concat(words, " ", skip + 1, math.min(#words, skip + 4))
            if #piece >= 8 then
                for _, hit in ipairs(pick(search(doc, piece))) do
                    local back = step(hit.start, skip, doc.getPrevVisibleWordStart)
                    if back then table.insert(starts, back) end
                end
                if #starts > 0 then break end
            end
        end
    end
    if #starts == 0 then return nil end

    -- places it may end
    local ends = {}
    for _, tail in ipairs(probes(want, true)) do
        for _, hit in ipairs(pick(search(doc, tail.text))) do table.insert(ends, hit["end"]) end
        if #ends > 0 then break end
    end

    local tries = 0
    for _, pos0 in ipairs(starts) do
        for _, pos1 in ipairs(ends) do
            tries = tries + 1
            if tries > 40 then break end
            if reads(pos0, pos1) then return pos0, pos1 end
        end
        -- or count the words forward from the beginning
        local counted = step(pos0, #words, doc.getNextVisibleWordEnd)
        if reads(pos0, counted) then return pos0, counted end
    end

    -- Nothing reads exactly the same (the two readers can differ in a soft
    -- hyphen or a special space). A beginning and an end that were both found
    -- by search, in the right order, are still the passage.
    for _, pos0 in ipairs(starts) do
        for _, pos1 in ipairs(ends) do
            if doc:compareXPointers(pos0, pos1) == 1 then
                local ok, text = pcall(doc.getTextFromXPointers, doc, pos0, pos1)
                -- but not if it is clearly some other stretch of the chapter
                if ok and type(text) == "string" and math.abs(#flat(text) - #want) <= math.max(8, #want * 0.05) then
                    return pos0, pos1
                end
            end
        end
    end
    return nil
end

local function fetchAll(request, url, headers)
    local items, cursor = {}, 0
    for _ = 1, 200 do
        local code, answer = request("GET", url .. "?limit=100&cursor=" .. cursor, headers)
        if code == 404 then return nil, "no_service" end
        if code ~= 200 or type(answer) ~= "table" then return nil, code and "server" or "network" end
        if answer.sync_version ~= 2 or type(answer.items) ~= "table" then return nil, "no_service" end
        for _, item in ipairs(answer.items) do
            if type(item) == "table" and type(item.id) == "string" then items[item.id] = item end
        end
        if not answer.more then return items end
        if type(answer.cursor) ~= "number" or answer.cursor <= cursor then return nil, "server" end
        cursor = answer.cursor
    end
    return nil, "server"
end

local function send(request, url, headers, list)
    for first = 1, #list, BATCH do
        local items = {}
        for index = first, math.min(first + BATCH - 1, #list) do table.insert(items, list[index]) end
        local code = request("PUT", url, headers, require("json").encode({ items = items }))
        if code ~= 200 then return false end
    end
    return true
end

--- Bring the open book's highlights and the server's clippings in line.
-- `target` comes from notesync.target. Returns
--   { ok = true, added, removed, sent, unplaced }  or  { ok = false, why }
function clipsync.run(reader, target, request)
    if not reader.rolling then return { ok = false, why = "not_reflowable" } end
    local url = target.server:gsub("/+$", "") .. "/api/v1/clippings/" .. target.digest
    local remote, why = fetchAll(request, url, target.headers)
    if not remote then return { ok = false, why = why } end

    local settings = reader.doc_settings
    local annotation = reader.annotation
    local list = annotation.annotations
    local known = settings:readSetting("tinta_synced_clips") or {}
    local unplaced = settings:readSetting("tinta_unplaced_clips") or {}
    local added, removed, sent, lost = 0, 0, 0, 0

    -- what is here
    local mine = {}
    for _, item in ipairs(list) do
        if isHighlight(item) then
            local id = clipsync.idOf(item)
            if id then mine[id] = item end
        end
    end

    -- deleted on another reader: delete here
    for index = #list, 1, -1 do
        local item = list[index]
        local id = isHighlight(item) and clipsync.idOf(item)
        if id and remote[id] and remote[id].deleted == 1 then
            table.remove(list, index)
            mine[id] = nil
            removed = removed + 1
        end
    end

    local upload = {}
    local taken = {}
    for _, item in ipairs(list) do if item.datetime then taken[item.datetime] = true end end

    for id, clip in pairs(remote) do
        if clip.deleted ~= 1 and not mine[id] then
            if known[id] then
                -- it was here at the last sync and is gone: deleted here
                table.insert(upload, { id = id, deleted = 1 })
                sent = sent + 1
            elseif type(clip.text) == "string" and clip.text ~= "" and unplaced[id] ~= clip.revision then
                local pos0, pos1 = clipsync.locate(reader, clip)
                if pos0 and pos1 then
                    -- its creation time is the highlight's id for notes sync: keep it unique
                    local created = tonumber(clip.created_at) or os.time()
                    local datetime = os.date("%Y-%m-%d %H:%M:%S", created)
                    while taken[datetime] do
                        created = created + 1
                        datetime = os.date("%Y-%m-%d %H:%M:%S", created)
                    end
                    taken[datetime] = true
                    local highlight = reader.view and reader.view.highlight or {}
                    local item = {
                        datetime = datetime,
                        drawer = highlight.saved_drawer or "lighten",
                        color = type(clip.color) == "string" and clip.color or highlight.saved_color or "yellow",
                        text = clip.text,
                        note = type(clip.note) == "string" and clip.note ~= "" and clip.note or nil,
                        chapter = type(clip.chapter) == "string" and clip.chapter ~= "" and clip.chapter or nil,
                        page = pos0, pos0 = pos0, pos1 = pos1,
                        tinta_clip = id,
                    }
                    if not item.chapter and reader.toc then
                        local ok, title = pcall(reader.toc.getTocTitleByPage, reader.toc, pos0)
                        if ok and title ~= "" then item.chapter = title end
                    end
                    annotation:addItem(item)
                    mine[id] = item
                    added = added + 1
                else
                    logger.info("Tinta: could not find the text of clipping", id)
                    unplaced[id] = clip.revision or true
                    lost = lost + 1
                end
            elseif unplaced[id] then
                lost = lost + 1
            end
        end
    end

    -- made here: send up
    local cache = {}
    for id, item in pairs(mine) do
        local there = remote[id]
        if not there then
            local clip = toClip(reader, item, id, cache)
            if clip then
                table.insert(upload, clip)
                item.tinta_clip = id   -- the id stays even if the text is edited later
                sent = sent + 1
            end
        elseif there.layout_signature == 0 and type(there.start_offset) ~= "number" then
            -- one of ours that went up without a position (an earlier Tinta,
            -- or the text was not found then): try to give it one now
            local clip = toClip(reader, item, id, cache)
            if clip and clip.start_offset then table.insert(upload, clip) end
        end
    end

    if #upload > 0 and not send(request, url, target.headers, upload) then
        return { ok = false, why = "server" }
    end

    local synced = {}
    for id in pairs(mine) do synced[id] = true end
    settings:saveSetting("tinta_synced_clips", synced)
    if next(unplaced) then
        settings:saveSetting("tinta_unplaced_clips", unplaced)
    else
        settings:delSetting("tinta_unplaced_clips")
    end
    return { ok = true, added = added, removed = removed, sent = sent, unplaced = lost }
end

return clipsync
