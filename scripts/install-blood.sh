#!/bin/bash
# Installs the Blood compiler that workspace.blood names, and checks it against a known checksum.
set -euo pipefail
version=0.0.23
sum=f211878a859e2c230a952092a10b07979783afc18d68ab321f4ea927c3e34355
to="$HOME/.blood/toolchains/v$version"
[ -x "$to/blood" ] && exit 0
new="$(mktemp -d)"; trap 'rm -rf "$new"' EXIT
curl -fsSL --retry 3 -o "$new/blood.tar.gz" "https://github.com/anomalyco/blood/releases/download/v$version/blood-$version-macos-arm64.tar.gz"
echo "$sum  $new/blood.tar.gz" | shasum -a 256 -c - >/dev/null
mkdir -p "$to" "$HOME/.blood/bin"
tar -xzf "$new/blood.tar.gz" -C "$to"
ln -sfn "toolchains/v$version" "$HOME/.blood/default"
ln -sf ../default/blood "$HOME/.blood/bin/blood"
