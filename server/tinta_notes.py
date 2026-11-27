#!/usr/bin/env python3
"""Tinta notes: a small companion to a KOReader sync server that stores
highlights, notes and bookmarks, so they can follow you between devices.

KOReader's own sync server keeps one thing per book: where you are. This
keeps the book's annotations next to it. It has no accounts of its own:
every request carries the same two headers KOReader's progress sync uses
(x-auth-user, x-auth-key), and they are checked against the sync server.

    GET  /tinta/health                 -> {"state": "OK"}
    GET  /tinta/notes/<document>       -> {"notes": [...], "removed": {...}}
    PUT  /tinta/notes/<document>       body {"notes": [...], "removed": {...}}
                                       -> the merged result, same shape

<document> is the 32-character id KOReader's progress sync uses for a book.

It also speaks the "clippings" part of the CrossPoint Sync API, which is how
readers running CrossPoint firmware sync their highlights:

    GET  /api/v1/clippings/<document>?cursor=<n>&limit=<n>[&format=reader]
    PUT  /api/v1/clippings/<document>  body {"items": [...]}

Tinta on a KOReader device uses those two as well, to turn CrossPoint
clippings into KOReader highlights and back. Only that part of the CrossPoint
API is here: progress still goes through the KOReader sync server.

A PUT does not overwrite. It merges what the device sends with what is
stored: for each note the most recently changed copy wins, and a removal
wins over any copy that is not newer than it. The device then takes the
merged result as its new list. Two devices can therefore sync in any order.

Only the Python standard library is used. Settings come from the environment:

    TINTA_NOTES_PORT   port to listen on, 127.0.0.1 only   (default 17201)
    TINTA_NOTES_DIR    where to keep the files             (default /var/lib/tinta-notes)
    TINTA_KOSYNC_URL   the sync server to check logins with (default http://127.0.0.1:17200)
    TINTA_NOTES_AUTH   "off" accepts any login; for tests only
"""
import hashlib
import json
import os
import re
import tempfile
import threading
import time
import urllib.error
import urllib.parse
import urllib.request
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer

PORT = int(os.environ.get("TINTA_NOTES_PORT", "17201"))
DATA = os.environ.get("TINTA_NOTES_DIR", "/var/lib/tinta-notes")
KOSYNC = os.environ.get("TINTA_KOSYNC_URL", "http://127.0.0.1:17200").rstrip("/")
AUTH_OFF = os.environ.get("TINTA_NOTES_AUTH", "") == "off"

MAX_BODY = 5 * 1024 * 1024
MAX_NOTES = 20000
DOCUMENT = re.compile(r"^[0-9a-f]{32}$")
SAFE_USER = re.compile(r"^[A-Za-z0-9_.-]{1,64}$")

lock = threading.Lock()
logins = {}  # (user, key) -> time it was last confirmed


def login_ok(user, key):
    """True when the sync server accepts this user and key."""
    if not user or not key:
        return False
    if AUTH_OFF:
        return True
    now = time.time()
    if now - logins.get((user, key), 0) < 300:
        return True
    request = urllib.request.Request(
        KOSYNC + "/users/auth",
        headers={
            "Accept": "application/vnd.koreader.v1+json",
            "x-auth-user": user,
            "x-auth-key": key,
        },
    )
    try:
        with urllib.request.urlopen(request, timeout=8) as response:
            ok = response.status == 200
    except (urllib.error.URLError, OSError):
        ok = False
    if ok:
        logins[(user, key)] = now
    return ok


def path_for(user, document):
    folder = user if SAFE_USER.match(user) else hashlib.sha256(user.encode()).hexdigest()
    return os.path.join(DATA, folder, document + ".json")


def load(path):
    try:
        with open(path, encoding="utf-8") as handle:
            state = json.load(handle)
    except (OSError, ValueError):
        return {"notes": {}, "removed": {}}
    if not isinstance(state.get("notes"), dict) or not isinstance(state.get("removed"), dict):
        return {"notes": {}, "removed": {}}
    return state


def save(path, state):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    handle, temporary = tempfile.mkstemp(dir=os.path.dirname(path), suffix=".tmp")
    with os.fdopen(handle, "w", encoding="utf-8") as out:
        json.dump(state, out, ensure_ascii=False)
    os.replace(temporary, path)


# --- CrossPoint clippings -------------------------------------------------
# One file per book: {"revision": n, "items": {id: item}}. Every change gets
# the next revision number, and readers ask for "everything after revision n".
# A deleted clipping stays as {"id", "deleted": 1, ...} so that every device
# hears about it, and a deleted id is never brought back.

ITEM_ID = re.compile(r"^[\x21-\x7e]{1,64}$")
MAX_CLIP_TEXT = 4096
MAX_CLIP_BATCH = 50
UINT_FIELDS = (  # name, default when left out (None: required)
    ("spine", None), ("start_page", 0), ("end_page", 0), ("pages", 1),
    ("start_word", 0), ("end_word", 0), ("words", 0), ("created_at", 0),
    ("layout_signature", 0),
)


def clips_path(user, document):
    return path_for(user, document)[:-len(".json")] + ".clips.json"


def load_clips(path):
    try:
        with open(path, encoding="utf-8") as handle:
            state = json.load(handle)
    except (OSError, ValueError):
        return {"revision": 0, "items": {}}
    if not isinstance(state.get("items"), dict) or not isinstance(state.get("revision"), int):
        return {"revision": 0, "items": {}}
    return state


def is_uint(value):
    return isinstance(value, int) and not isinstance(value, bool) and 0 <= value <= 0xFFFFFFFF


def read_clip(raw):
    """Check one uploaded clipping. Returns a clean item, or None if it is not valid."""
    if not isinstance(raw, dict) or not isinstance(raw.get("id"), str) or not ITEM_ID.match(raw["id"]):
        return None
    if raw.get("deleted") in (1, True):
        return {"id": raw["id"], "deleted": 1}
    item = {"id": raw["id"], "deleted": 0}
    for name, default in UINT_FIELDS:
        value = raw.get(name, default)
        if not is_uint(value):
            return None
        item[name] = value
    for name in ("para", "start_offset", "end_offset"):
        value = raw.get(name)
        if value is not None and not is_uint(value):
            return None
        item[name] = value
    if (item["start_offset"] is None) != (item["end_offset"] is None):
        return None
    if item["start_offset"] is not None and item["end_offset"] <= item["start_offset"]:
        return None
    text = raw.get("text")
    if not isinstance(text, str) or not text or len(text.encode("utf-8")) > MAX_CLIP_TEXT:
        return None
    item["text"] = text
    item["chapter"] = raw["chapter"][:64] if isinstance(raw.get("chapter"), str) else ""
    if "note" in raw:
        note = raw["note"]
        item["note"] = note if isinstance(note, str) and len(note.encode("utf-8")) <= 4096 else None
    if "color" in raw:
        item["color"] = raw["color"][:32] if isinstance(raw["color"], str) else None
    return item


def put_clips(state, items, now):
    for item in items:
        previous = state["items"].get(item["id"])
        if item["deleted"]:
            if previous is not None and previous.get("deleted"):
                continue
            stored = {"id": item["id"], "deleted": 1}
        else:
            if previous is not None and previous.get("deleted"):
                continue  # a deleted clipping does not come back
            stored = dict(item)
            if previous is not None:
                # note and colour are kept when an update leaves them out
                stored.setdefault("note", previous.get("note"))
                stored.setdefault("color", previous.get("color"))
                if not stored["created_at"]:
                    stored["created_at"] = previous.get("created_at", 0)
                same = all(stored.get(k) == previous.get(k) for k in stored)
                if same:
                    continue
            stored.setdefault("note", None)
            stored.setdefault("color", None)
            if not stored["created_at"]:
                stored["created_at"] = now
        state["revision"] += 1
        stored["revision"] = state["revision"]
        stored["updated_at"] = now
        state["items"][item["id"]] = stored


def list_clips(state, cursor, limit, for_reader):
    rows = sorted((i for i in state["items"].values() if i["revision"] > cursor),
                  key=lambda i: i["revision"])
    more = len(rows) > limit
    rows = rows[:limit]
    items = []
    for row in rows:
        if row.get("deleted"):
            out = {"id": row["id"], "revision": row["revision"], "deleted": 1,
                   "updated_at": row["updated_at"]}
        else:
            out = {k: v for k, v in row.items() if not (for_reader and k in ("note", "color"))}
        items.append(out)
    return {
        "sync_version": 2,
        "cursor": rows[-1]["revision"] if rows else cursor,
        "until": rows[-1]["updated_at"] if more else int(time.time()),
        "more": more,
        "items": items,
    }


def changed_at(note):
    return str(note.get("updated") or "")


def merge(state, incoming):
    """Fold what a device sent into what is stored. Returns the stored state."""
    notes, removed = state["notes"], state["removed"]
    sent_removed = incoming.get("removed")
    if isinstance(sent_removed, dict):
        for note_id, when in sent_removed.items():
            when = str(when)
            if when > removed.get(str(note_id), ""):
                removed[str(note_id)] = when
    sent_notes = incoming.get("notes")
    if isinstance(sent_notes, list):
        for note in sent_notes[:MAX_NOTES]:
            if not isinstance(note, dict) or not note.get("id"):
                continue
            note_id = str(note["id"])
            current = notes.get(note_id)
            if current is None or changed_at(note) > changed_at(current):
                notes[note_id] = note
    for note_id, when in list(removed.items()):
        note = notes.get(note_id)
        if note is None:
            continue
        if changed_at(note) <= when:
            del notes[note_id]      # removed after its last change: stays removed
        else:
            del removed[note_id]    # changed after it was removed: it is back
    return state


def public(state):
    return {"notes": list(state["notes"].values()), "removed": state["removed"]}


class Handler(BaseHTTPRequestHandler):
    server_version = "TintaNotes/1"

    def log_message(self, *args):
        pass

    def reply(self, status, body):
        data = json.dumps(body, ensure_ascii=False).encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "application/json; charset=utf-8")
        self.send_header("Content-Length", str(len(data)))
        self.end_headers()
        self.wfile.write(data)

    def route(self):
        path = self.path.split("?", 1)[0]
        match = re.match(r"^/api/v1/clippings/([^/]+)$", path)
        if match:
            return ("clips", match.group(1)) if DOCUMENT.match(match.group(1)) else (None, None)
        if path.startswith("/tinta/"):
            path = path[len("/tinta"):]
        if path == "/health":
            return "health", None
        match = re.match(r"^/notes/([^/]+)$", path)
        if match and DOCUMENT.match(match.group(1)):
            return "notes", match.group(1)
        return None, None

    def allowed(self):
        user = self.headers.get("x-auth-user", "")
        if login_ok(user, self.headers.get("x-auth-key", "")):
            return user
        self.reply(401, {"message": "Unauthorized"})
        return None

    def do_GET(self):
        kind, document = self.route()
        if kind == "health":
            return self.reply(200, {"state": "OK"})
        if kind not in ("notes", "clips"):
            return self.reply(404, {"message": "Not found"})
        user = self.allowed()
        if not user:
            return
        if kind == "clips":
            query = urllib.parse.parse_qs(self.path.partition("?")[2])
            try:
                cursor = int(query.get("cursor", ["0"])[0])
                limit = max(1, min(100, int(query.get("limit", ["50"])[0])))
            except ValueError:
                return self.reply(403, {"code": 2003, "message": "Invalid cursor"})
            if cursor < 0:
                return self.reply(403, {"code": 2003, "message": "Invalid cursor"})
            with lock:
                state = load_clips(clips_path(user, document))
            answer = list_clips(state, cursor, limit, query.get("format", [""])[0] == "reader")
            answer["document"] = document
            return self.reply(200, answer)
        with lock:
            state = load(path_for(user, document))
        self.reply(200, public(state))

    def do_PUT(self):
        kind, document = self.route()
        if kind not in ("notes", "clips"):
            return self.reply(404, {"message": "Not found"})
        user = self.allowed()
        if not user:
            return
        try:
            length = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            length = -1
        if length < 0 or length > MAX_BODY:
            return self.reply(413, {"message": "Too large"})
        try:
            incoming = json.loads(self.rfile.read(length).decode("utf-8"))
        except (ValueError, UnicodeDecodeError):
            return self.reply(400, {"message": "Not JSON"})
        if not isinstance(incoming, dict):
            return self.reply(400, {"message": "Expected an object"})
        if kind == "clips":
            raw = incoming.get("items")
            if not isinstance(raw, list) or not raw or len(raw) > MAX_CLIP_BATCH:
                return self.reply(403, {"code": 2003, "message": "Invalid request"})
            items = [read_clip(one) for one in raw]
            if None in items:
                return self.reply(403, {"code": 2003, "message": "Invalid request"})
            now = int(time.time())
            path = clips_path(user, document)
            with lock:
                state = load_clips(path)
                put_clips(state, items, now)
                save(path, state)
            return self.reply(200, {"until": now, "accepted": len(items)})
        path = path_for(user, document)
        with lock:
            state = merge(load(path), incoming)
            save(path, state)
        self.reply(200, public(state))


if __name__ == "__main__":
    os.makedirs(DATA, exist_ok=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
