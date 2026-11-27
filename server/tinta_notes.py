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
        if kind != "notes":
            return self.reply(404, {"message": "Not found"})
        user = self.allowed()
        if not user:
            return
        with lock:
            state = load(path_for(user, document))
        self.reply(200, public(state))

    def do_PUT(self):
        kind, document = self.route()
        if kind != "notes":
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
        path = path_for(user, document)
        with lock:
            state = merge(load(path), incoming)
            save(path, state)
        self.reply(200, public(state))


if __name__ == "__main__":
    os.makedirs(DATA, exist_ok=True)
    ThreadingHTTPServer(("127.0.0.1", PORT), Handler).serve_forever()
