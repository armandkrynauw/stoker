#!/bin/bash
# Installs the Blood compiler that workspace.blood names, and checks it against a known checksum.
set -euo pipefail
version=0.0.26
sum=d057a989731a975d68da322a5cee546b72dff5a0553ae9a7df0bf3cdbe2bf028
to="$HOME/.blood/toolchains/v$version"
[ -x "$to/blood" ] && exit 0
new="$(mktemp -d)"; trap 'rm -rf "$new"' EXIT
curl -fsSL --retry 3 -o "$new/blood.tar.gz" "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-macos-arm64.tar.gz"
echo "$sum  $new/blood.tar.gz" | shasum -a 256 -c - >/dev/null
mkdir -p "$to" "$HOME/.blood/bin"
tar -xzf "$new/blood.tar.gz" -C "$to"
ln -sfn "toolchains/v$version" "$HOME/.blood/default"
ln -sf ../default/blood "$HOME/.blood/bin/blood"
