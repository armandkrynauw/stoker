#!/bin/bash
# Proves the updater on real, signed apps: an old copy finds a newer release on the fake GitHub, refuses a bad one,
# takes a good one and keeps running as the new version. Uses a folder of its own and never the installed app.
set -euo pipefail
cd "$(dirname "$0")/.."
t="$(mktemp -d)"; export STOKER_HOME="$t/home" STOKER_API=http://localhost:4778 STOKER_TOKEN=good PORT=4778 RELEASE_DIR="$t/release"
stop() { kill ${helper:-} ${web:-} 2>/dev/null || true; wait 2>/dev/null || true; rm -rf "$t"; }
trap stop EXIT
mkdir -p "$t/apps" "$t/release"
app() { # $1: where, $2: version
  mkdir -p "$1"; ditto .build/Stoker.app "$1/Stoker.app"
  plutil -replace CFBundleShortVersionString -string "$2" "$1/Stoker.app/Contents/Info.plist"
  codesign -s "$3" -f --entitlements scripts/stoker.entitlements "$1/Stoker.app" 2>/dev/null
}
release() { ditto -c -k --keepParent "$1/Stoker.app" "$t/release/Stoker.zip"; echo "$2" > "$t/release/version"; }
says() { plutil -extract "$1" raw -o - "$STOKER_HOME/state.json" 2>/dev/null || true; }
until_is() { for _ in $(seq 60); do [ "$(says "$1")" = "$2" ] && return; sleep 0.5; done; echo "FAILED: $1 is '$(says "$1")', not '$2'. $(says update.why)" >&2; exit 1; }
order() { echo "{\"verb\":\"$1\",\"name\":\"\"}" > "$STOKER_HOME/orders/$RANDOM.json"; }
who="$(security find-identity -v -p codesigning | awk 'NR==1 {print $2}')"
app "$t/apps" 0.0.1 "$who"; app "$t/good" 0.0.2 "$who"; app "$t/forged" 0.0.3 -
release "$t/forged" 0.0.3
bun tests/github.ts >/dev/null & web=$!
run() { "$t/apps/Stoker.app/Contents/MacOS/stoker" helper & helper=$!; }
run
until_is version 0.0.1
until_is update.offer Failed; echo "refused a forged app: $(says update.why)"
release "$t/good" 0.0.2; order LookForUpdate
until_is update.version 0.0.2; until_is update.offer Ready; echo "offered 0.0.2"
order InstallUpdate; wait "$helper"; echo "the helper stopped to start again"
[ "$("$t/apps/Stoker.app/Contents/MacOS/stoker" version)" = 0.0.2 ]
run
until_is version 0.0.2; until_is update.offer Nothing; echo "runs as 0.0.2"
