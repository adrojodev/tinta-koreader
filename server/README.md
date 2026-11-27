# Tinta notes

KOReader's sync server stores one thing per book: your reading position. This is a small service that runs next to **your own** sync server and stores the book's highlights, notes and bookmarks as well, so Tinta can keep them the same on every device.

It is one Python file with no dependencies. It has no accounts of its own: each request carries your sync login, and the service asks the sync server whether it is right.

It also lets readers running CrossPoint firmware (Xteink, BOOX Picco and others) sync their highlights, which they call clippings, by speaking that one part of the CrossPoint Sync protocol. Tinta then turns clippings into KOReader highlights and back.

You need this only if you want notes sync. Without it Tinta works as before, and the "Sync notes" tile says the server has no notes service.

It cannot be added to the public server (`sync.koreader.rocks`). You need a sync server you run yourself, for example the [koreader/kosync](https://hub.docker.com/r/koreader/kosync) container, behind a web server such as nginx.

## Install

These steps assume a Linux server with systemd, Python 3.8 or newer, nginx in front, and the sync server listening on `127.0.0.1:17200`. Change the addresses in `tinta-notes.service` if yours differ.

```sh
sudo mkdir -p /opt/tinta-notes
sudo cp tinta_notes.py /opt/tinta-notes/
sudo cp tinta-notes.service /etc/systemd/system/
sudo systemctl daemon-reload
sudo systemctl enable --now tinta-notes
curl http://127.0.0.1:17201/tinta/health      # {"state": "OK"}
```

Then let the web server pass `/tinta/` to it. In nginx, inside the `server { ... }` block that already serves your sync server, add:

```nginx
location /tinta/ {
    proxy_pass http://127.0.0.1:17201;
    client_max_body_size 6m;
}

# only if you have a reader running CrossPoint firmware
location /api/v1/clippings/ {
    proxy_pass http://127.0.0.1:17201;
}
```

Check and reload:

```sh
sudo nginx -t && sudo systemctl reload nginx
curl https://your-sync-server.example/tinta/health
```

On the Kobo there is nothing to set up. Tinta uses the server address and login of KOReader's progress sync.

## With a CrossPoint reader

In the reader's **Settings › CrossPoint Sync**: the same server address and login as KOReader, document matching **Binary**, and **Sync Clippings** on. The reader checks that `/api/v1/clippings/...` answers as sync version 2 before it sends anything.

This service implements only the clippings endpoints of the CrossPoint Sync API. Progress keeps going through the KOReader sync server, so leave the reader's server type on KOSync. If you want CrossPoint's bookmarks, reading stats or companion app, run the full [crosspoint-sync](https://github.com/crosspoint-reader/crosspoint-sync) server instead.

## What is stored

One JSON file per book and user, under `/var/lib/tinta-notes/<user>/<book id>.json` (with the unit file here, systemd keeps it in `/var/lib/private/tinta-notes`). The book id is the same 32-character id progress sync uses. Each file holds the notes and a list of which notes were deleted and when. Clippings are in a second file beside it, `<book id>.clips.json`. Back it up by copying the folder.

## How merging works

A device sends its whole list for the book, and the ids of notes deleted on it since its last sync. The service merges that with what it has: for each note the most recently changed copy wins, and a deletion wins over any copy that was not changed after it. It answers with the merged list, and the device makes its own list match.

So two devices can sync in any order. The times come from each device's clock; if one device's clock is badly wrong, "most recent" can be wrong for a note changed on both.

## Remove

```sh
sudo systemctl disable --now tinta-notes
sudo rm -r /etc/systemd/system/tinta-notes.service /opt/tinta-notes
```

Take the `location /tinta/` block out of nginx and reload it. The notes on your devices stay where they are.
