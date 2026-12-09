#!/usr/bin/env bash
# TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
# Regenerates the README screenshots from the real UI (rendered offscreen at 2x).
# Usage: INTERNAL=disk0 EXTERNAL=disk4 ./scripts/make-screenshots.sh
set -euo pipefail
cd "$(dirname "$0")/.."
INTERNAL="${INTERNAL:-disk0}"
EXTERNAL="${EXTERNAL:-disk4}"
APP=dist/TrueDrive.app/Contents/MacOS/TrueDrive
[ -x "$APP" ] || ./scripts/build-app.sh
RAW=.build/shots; OUT=docs/images
mkdir -p "$RAW" "$OUT"

shot() { local name=$1; shift; "$APP" --snapshot "$RAW/$name.png" "$@"; }
shot hero        --drive "$INTERNAL"
shot fakecheck   --drive "$EXTERNAL" --tool fakeCheck --demo
shot speed       --drive "$EXTERNAL" --tool speed --demo --dark
shot scan        --drive "$EXTERNAL" --tool scan --demo
shot erase       --drive "$EXTERNAL" --erase
shot newdevice   --drive "$EXTERNAL" --toast --dark
shot settings    --drive "$INTERNAL" --settings
shot compact-l   --drive "$INTERNAL" --compact
shot compact-d   --drive "$EXTERNAL" --compact --dark --tool speed --demo

F="swift scripts/frame-screenshot.swift"
$F frame "$RAW/hero.png"      "$OUT/hero.png"
$F frame "$RAW/fakecheck.png" "$OUT/fake-check.png"
$F frame "$RAW/speed.png"     "$OUT/speed-test.png" dark
$F frame "$RAW/scan.png"      "$OUT/surface-scan.png"
$F frame "$RAW/erase.png"     "$OUT/erase.png"
$F frame "$RAW/newdevice.png" "$OUT/new-device.png" dark
$F frame "$RAW/settings.png"  "$OUT/settings.png"
# Two compact windows on a canvas the same size as a framed full-mode shot.
$F pair "$RAW/compact-l.png" "$RAW/compact-d.png" "$OUT/compact.png" 972 692 light dark
echo "==> $OUT"
