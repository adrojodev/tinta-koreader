#!/usr/bin/env python3
"""Tests for tinta_notes.py. Starts the service on a spare port with logins
switched off and an empty folder, and talks to it over HTTP.

    python3 server/test_tinta_notes.py

The clippings part plays the role of a CrossPoint reader: it follows the same
steps, and refuses the same answers, as the firmware's ClippingSync.
"""
import json
import os
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request

PORT = 17298
BASE = "http://127.0.0.1:%d" % PORT
HERE = os.path.dirname(os.path.abspath(__file__))
failed = 0


def check(name, ok):
    global failed
    failed += 0 if ok else 1
    print(("PASS " if ok else "FAIL ") + name)


def call(method, path, body=None, auth=True):
    request = urllib.request.Request(
        BASE + path, method=method, data=json.dumps(body).encode() if body is not None else None)
    if auth:
        request.add_header("x-auth-user", "tester")
        request.add_header("x-auth-key", "key")
    try:
        with urllib.request.urlopen(request, timeout=5) as response:
            return response.status, json.loads(response.read())
    except urllib.error.HTTPError as error:
        return error.code, None


def notes_tests():
    doc = "/tinta/notes/" + "a" * 32
    check("health", call("GET", "/tinta/health", auth=False) == (200, {"state": "OK"}))
    check("no login is refused", call("GET", doc, auth=False)[0] == 401)
    check("bad document id is refused", call("GET", "/tinta/notes/xyz")[0] == 404)
    check("empty at first", call("GET", doc)[1] == {"notes": [], "removed": {}})
    a = {"id": "A", "updated": "2026-01-01 10:00:00", "text": "one"}
    b = {"id": "B", "updated": "2026-01-01 11:00:00", "text": "two"}
    ids = lambda r: sorted(n["id"] for n in r["notes"])
    find = lambda r, i: [n for n in r["notes"] if n["id"] == i][0]
    _, r = call("PUT", doc, {"notes": [a]})
    check("device 1 sends A", ids(r) == ["A"])
    _, r = call("PUT", doc, {"notes": [b]})
    check("device 2 sends B and gets both", ids(r) == ["A", "B"])
    a2 = dict(a, updated="2026-01-02 09:00:00", color="green")
    _, r = call("PUT", doc, {"notes": [a2, b]})
    check("newer copy wins", find(r, "A").get("color") == "green")
    _, r = call("PUT", doc, {"notes": [a, b]})
    check("older copy does not undo it", find(r, "A").get("color") == "green")
    _, r = call("PUT", doc, {"notes": [b], "removed": {"A": "2026-01-03 00:00:00"}})
    check("removal removes", ids(r) == ["B"] and "A" in r["removed"])
    _, r = call("PUT", doc, {"notes": [a2, b]})
    check("a stale copy does not bring it back", ids(r) == ["B"])
    a3 = dict(a, updated="2026-01-04 00:00:00")
    _, r = call("PUT", doc, {"notes": [a3, b]})
    check("a later edit does bring it back", ids(r) == ["A", "B"] and "A" not in r["removed"])
    check("stored between requests", len(call("GET", doc)[1]["notes"]) == 2)


# --- a CrossPoint reader, as far as the server can tell -----------------------

def is_uint(value, bits):
    return isinstance(value, int) and not isinstance(value, bool) and 0 <= value < 2 ** bits


def firmware_decode(item):
    """The checks ClippingSync.cpp's decode() makes. Returns None if it would refuse."""
    cid = item.get("id")
    if not isinstance(cid, str) or not 0 < len(cid) < 65 or any(not "!" <= c <= "~" for c in cid):
        return None
    if not is_uint(item.get("deleted"), 32) or item["deleted"] > 1:
        return None
    if item["deleted"] == 1:
        return {"id": cid, "deleted": True}
    if not is_uint(item.get("revision"), 64):
        return None
    for name in ("spine", "start_page", "end_page", "pages", "start_word", "end_word", "words"):
        if not is_uint(item.get(name), 16):
            return None
    if not is_uint(item.get("created_at"), 32) or not is_uint(item.get("layout_signature"), 32):
        return None
    if item.get("para") is not None and not is_uint(item["para"], 16):
        return None
    text = item.get("text")
    if not isinstance(text, str) or not text or len(text.encode()) > 4096 or "\0" in text:
        return None
    if item.get("start_offset") is not None or item.get("end_offset") is not None:
        if not is_uint(item.get("start_offset"), 32) or not is_uint(item.get("end_offset"), 32):
            return None
        if item["start_offset"] >= item["end_offset"]:
            return None
    return {"id": cid, "deleted": False, "text": text, "revision": item["revision"]}


class Reader:
    """Holds clippings the way the firmware does, and syncs them the same way."""

    def __init__(self, url):
        self.url = url
        self.clips = {}      # id -> {"item": ..., "pending": bool, "revision": n}
        self.deleted = []    # ids deleted here, not yet sent

    def add(self, cid, text, **more):
        item = {"id": cid, "spine": 3, "start_page": 1, "end_page": 1, "pages": 10, "start_word": 2,
                "end_word": 9, "words": 80, "chapter": "One", "text": text,
                "created_at": 1795283270, "layout_signature": 643916082}
        item.update(more)
        self.clips[cid] = {"item": item, "pending": True, "revision": 0}

    def remove(self, cid):
        del self.clips[cid]
        self.deleted.append(cid)

    def sync(self):
        status, doc = call("GET", self.url + "?cursor=0&limit=1&format=reader")
        if status != 200 or doc.get("sync_version") != 2:
            return "no compatible server"
        for cid in self.deleted:
            status, doc = call("PUT", self.url, {"items": [{"id": cid, "deleted": 1}]})
            if status != 200 or doc.get("accepted") != 1:
                return "deletion not acknowledged"
        self.deleted = []
        for clip in self.clips.values():
            if clip["pending"]:
                status, doc = call("PUT", self.url, {"items": [clip["item"]]})
                if status != 200 or doc.get("accepted") != 1:
                    return "upload not acknowledged"
                clip["pending"] = False
        cursor = 0
        while True:
            status, doc = call("GET", self.url + "?limit=1&format=reader&cursor=%d" % cursor)
            if status != 200:
                return "download failed"
            if not is_uint(doc.get("cursor"), 64) or not isinstance(doc.get("more"), bool) \
                    or not isinstance(doc.get("items"), list):
                return "bad page"
            nxt, items = doc["cursor"], doc["items"]
            if len(items) > 1 or nxt < cursor or (items and nxt <= cursor) or (doc["more"] and not items):
                return "invalid pagination"
            for item in items:
                got = firmware_decode(item)
                if got is None:
                    return "invalid remote clipping: %r" % item
                if got["deleted"]:
                    self.clips.pop(got["id"], None)
                elif got["id"] not in self.clips or self.clips[got["id"]]["revision"] != got["revision"]:
                    self.clips[got["id"]] = {"item": item, "pending": False, "revision": got["revision"]}
            cursor = nxt
            if not doc["more"]:
                return "ok"


def clippings_tests():
    url = "/api/v1/clippings/" + "b" * 32
    check("clippings: no login is refused", call("GET", url, auth=False)[0] == 401)
    status, doc = call("GET", url + "?cursor=0&limit=1&format=reader")
    check("clippings: an empty book answers as sync version 2",
          status == 200 and doc["sync_version"] == 2 and doc["items"] == [] and doc["more"] is False)

    one, two = Reader(url), Reader(url)
    one.add("0123456789abcdef0123456789abcdef", "—Comprendo —dijo Robertson—", start_offset=6311, end_offset=6369)
    one.add("11111111111111111111111111111111", "second quote", para=4)
    check("reader 1 uploads two clippings", one.sync() == "ok" and len(one.clips) == 2)
    check("reader 2 downloads both", two.sync() == "ok" and len(two.clips) == 2)
    check("the text survives", two.clips["0123456789abcdef0123456789abcdef"]["item"]["text"]
          == "—Comprendo —dijo Robertson—")
    check("readers are not sent notes or colours",
          "note" not in two.clips["11111111111111111111111111111111"]["item"])

    # a KOReader device adds one with a note, the way Tinta sends it
    status, doc = call("PUT", url, {"items": [{
        "id": "feedfacefeedface", "spine": 5, "start_page": 2, "end_page": 2, "pages": 14,
        "chapter": "Five", "text": "from the Kobo", "note": "my note", "created_at": 1795300000}]})
    check("a KOReader device can add one without layout details", status == 200 and doc["accepted"] == 1)
    check("reader 1 receives it in a form the firmware accepts",
          one.sync() == "ok" and "feedfacefeedface" in one.clips)
    status, doc = call("GET", url + "?cursor=0&limit=100")
    kobo = [i for i in doc["items"] if i["id"] == "feedfacefeedface"][0]
    check("other clients do get the note", kobo.get("note") == "my note" and len(doc["items"]) == 3)

    two.remove("11111111111111111111111111111111")
    check("reader 2 deletes one", two.sync() == "ok" and len(two.clips) == 2)
    check("reader 1 loses it at its next sync",
          one.sync() == "ok" and "11111111111111111111111111111111" not in one.clips)
    one.add("11111111111111111111111111111111", "second quote")
    one.sync()
    status, doc = call("GET", url + "?cursor=0&limit=100")
    gone = [i for i in doc["items"] if i["id"] == "11111111111111111111111111111111"][0]
    check("a deleted clipping cannot be uploaded back", gone["deleted"] == 1)

    before = call("GET", url + "?cursor=0&limit=100")[1]["cursor"]
    one.clips["0123456789abcdef0123456789abcdef"]["pending"] = True
    one.sync()
    check("uploading an unchanged clipping changes nothing",
          call("GET", url + "?cursor=0&limit=100")[1]["cursor"] == before)

    bad = [
        {"items": []},
        {"items": [{"id": "has space", "spine": 1, "text": "x"}]},
        {"items": [{"id": "ok", "text": "no spine"}]},
        {"items": [{"id": "ok", "spine": 1, "text": ""}]},
        {"items": [{"id": "ok", "spine": 1, "text": "x", "start_offset": 5}]},
        {"items": [{"id": "ok", "spine": 1, "text": "x" * 5000}]},
        {"items": [{"id": "ok", "spine": -1, "text": "x"}]},
    ]
    check("malformed uploads are refused", all(call("PUT", url, body)[0] == 403 for body in bad))
    check("and store nothing", call("GET", url + "?cursor=0&limit=100")[1]["cursor"] == before)


if __name__ == "__main__":
    folder = tempfile.mkdtemp()
    env = dict(os.environ, TINTA_NOTES_PORT=str(PORT), TINTA_NOTES_DIR=folder, TINTA_NOTES_AUTH="off")
    server = subprocess.Popen([sys.executable, os.path.join(HERE, "tinta_notes.py")], env=env)
    try:
        for _ in range(50):
            try:
                urllib.request.urlopen(BASE + "/tinta/health", timeout=1)
                break
            except OSError:
                time.sleep(0.1)
        notes_tests()
        clippings_tests()
    finally:
        server.terminate()
    print("RESULT %s" % ("all passed" if not failed else "%d failed" % failed))
    sys.exit(1 if failed else 0)
