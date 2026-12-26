#!/bin/bash
# Rebuilds AppIcon.icns and preview.png from icon.svg
set -euo pipefail
cd "$(dirname "$0")"; mkdir -p AppIcon.iconset
swift icon.swift icon.svg AppIcon.iconset preview.png
iconutil -c icns AppIcon.iconset -o AppIcon.icns; rm -r AppIcon.iconset
