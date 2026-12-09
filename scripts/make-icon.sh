#!/usr/bin/env bash
# Regenerates Resources/AppIcon.icns and docs/images/icon.png.
set -euo pipefail
cd "$(dirname "$0")/.."
iconset=$(swift scripts/make-icon.swift)
iconutil -c icns "$iconset" -o Resources/AppIcon.icns
echo "==> Resources/AppIcon.icns"
