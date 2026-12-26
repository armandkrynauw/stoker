#!/bin/bash
# Builds Stoker.app and puts it in /Applications. Pass a folder to put it somewhere else.
set -euo pipefail
cd "$(dirname "$0")/.."
to="${1:-/Applications}/Stoker.app"
./scripts/bundle.sh
mkdir -p "$to"
rsync -a --delete .build/Stoker.app/ "$to/"
echo "Installed $to"
