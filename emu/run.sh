#!/bin/sh
# Runs one test script in a headless KOReader emulator on another machine
# (any Linux box you can ssh to, e.g. a Raspberry Pi) and copies the
# screenshots back to emu/shots/.
#
#   TINTA_HOST=pi@raspberrypi.local emu/run.sh t-drag.lua
#
# See docs/testing.md for the one-time setup of that machine.
set -e
HOST="${TINTA_HOST:?set TINTA_HOST to user@machine}"
BASE="${TINTA_BASE:-/home/pi/tinta-emu}"
HERE="$(cd "$(dirname "$0")" && pwd)"
ROOT="$(dirname "$HERE")"
TEST="$1"
KR="$BASE/kr/lib/koreader"

rsync -a --delete "$ROOT/tinta.koplugin/" "$HOST:$KR/plugins/tinta.koplugin/"
rsync -a "$HERE/2-tinta-test.lua" "$HOST:$KR/patches/"
rsync -a "$HERE/"t-*.lua "$HOST:$BASE/tests/"

ssh -o BatchMode=yes "$HOST" "rm -f $BASE/shots/*.png; cd $KR && \
  SDL_VIDEODRIVER=dummy EMULATE_READER_W=1264 EMULATE_READER_H=1680 EMULATE_READER_DPI=300 \
  TINTA_TEST=$BASE/tests/$TEST TINTA_SHOTS=$BASE/shots \
  timeout ${TIMEOUT:-240} ./luajit reader.lua '$BASE/books' 2>&1 | grep -E 'PASS|FAIL|RESULT|TEST|Tinta:' | tail -${LINES_OUT:-60}"

mkdir -p "$HERE/shots"
rsync -a "$HOST:$BASE/shots/" "$HERE/shots/"
